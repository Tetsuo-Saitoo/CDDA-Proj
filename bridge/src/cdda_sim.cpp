#include "cdda_sim.h"

#include <algorithm>
#include <atomic>
#include <climits>
#include <cstdlib>
#include <cmath>
#include <cstdint>
#include <exception>
#include <iterator>
#include <optional>
#include <string>
#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3i.hpp>

#include "fp3d/bridge.h"
#include "fp3d/cheats.h"
#include "fp3d/events.h"
#include "fp3d/held.h"
#include "fp3d/id_tables.h"
#include "fp3d/test_range.h"
#include "fp3d/overmap_read.h"
#include "fp3d/vehicle_work.h"
#include "sim_session.h"

using godot::Array;
using godot::Dictionary;
using godot::String;
using godot::Variant;
using godot::Vector2;
using godot::Vector3i;

namespace
{

// Answers come from scripts: anything bigger than this is not a real answer.
constexpr size_t max_action_bytes = 64;
// Absolute squares stay far inside this (the overmap grid is much smaller).
constexpr int max_abs_coord = 1 << 26;
// The weather cheat's wind: CDDA counts it in mph, the client in m/s, up to about CDDA's max_cheat_wind.
constexpr double mps_per_mph = 0.44704;
constexpr double max_cheat_wind_mps = 45.0;

std::atomic<uint64_t> events_dropped{ 0 };

std::string to_std( const String &s )
{
    const godot::CharString cs = s.utf8();
    return std::string( cs.get_data(), static_cast<size_t>( cs.length() ) );
}

String to_godot( const std::string &s )
{
    return String::utf8( s.data(), static_cast<int64_t>( s.size() ) );
}

Vector3i to_vec( const fp3d::ui_point &p )
{
    return Vector3i( p.x, p.y, p.z );
}

Dictionary request_dict( const fp3d::ui_request &r )
{
    Dictionary d;
    d["id"] = static_cast<int64_t>( r.id );
    d["kind"] = String( fp3d::kind_name( r.kind ) );
    d["context"] = to_godot( r.context );
    d["title"] = to_godot( r.title );
    d["text"] = to_godot( r.text );
    Array entries;
    for( const fp3d::ui_entry &e : r.entries ) {
        Dictionary ed;
        ed["id"] = e.id;
        ed["label"] = to_godot( e.label );
        ed["enabled"] = e.enabled;
        ed["description"] = to_godot( e.description );
        entries.push_back( ed );
    }
    d["entries"] = entries;
    if( r.kind == fp3d::request_kind::menu ) {
        d["selected"] = r.selected;
    }
    godot::PackedStringArray actions;
    for( const std::string &a : r.actions ) {
        actions.push_back( to_godot( a ) );
    }
    d["actions"] = actions;
    d["allow_cancel"] = r.allow_cancel;
    d["max_len"] = r.max_len;
    if( r.kind == fp3d::request_kind::number ) {
        d["min"] = r.number_min;
        d["max"] = r.number_max;
        d["default"] = r.number_default;
    }
    d["mode"] = to_godot( r.mode );
    d["status"] = to_godot( r.status );
    d["origin"] = to_vec( r.origin );
    d["cursor"] = to_vec( r.cursor );
    d["range"] = r.range;
    d["allow_vertical"] = r.allow_vertical;
    Array candidates;
    for( const fp3d::ui_point &p : r.candidates ) {
        candidates.push_back( to_vec( p ) );
    }
    d["candidates"] = candidates;
    d["timed"] = r.timed;
    d["turn"] = static_cast<int64_t>( r.turn );
    d["paused"] = r.paused;
    d["pause_reason"] = to_godot( r.pause_reason );
    // Client-flown shots (fp3d/shot.h): a fire-mode target request's spread, and a shot request's rolled error.
    const auto positive = []( float v ) {
        return std::isfinite( v ) && v > 0.0f;
    };
    if( r.kind == fp3d::request_kind::target ) {
        if( positive( r.dispersion ) ) {
            d["dispersion"] = r.dispersion;
        }
        if( positive( r.dispersion_typical ) ) {
            d["dispersion_typical"] = r.dispersion_typical;
        }
        d["weapon_wielded"] = r.weapon_wielded;
        d["weapon_offhand"] = r.weapon_offhand;
        d["hand"] = to_godot( r.hand );
        d["gun_mode"] = to_godot( r.gun_mode );
        // The other held gun (fp3d/held.h): its mode, and while it can fire from this aim (FIRE_OTHER) its spread
        if( !r.other_hand.empty() ) {
            Dictionary other;
            other["hand"] = to_godot( r.other_hand );
            other["gun_mode"] = to_godot( r.other_gun_mode );
            if( positive( r.other_dispersion ) ) {
                other["dispersion"] = r.other_dispersion;
            }
            if( positive( r.other_dispersion_typical ) ) {
                other["dispersion_typical"] = r.other_dispersion_typical;
            }
            d["other"] = other;
        }
    } else if( r.kind == fp3d::request_kind::shot ) {
        d["shot_error"] = std::isfinite( r.shot_error ) ? r.shot_error : 0.0f;
        d["shot_angle"] = std::isfinite( r.shot_angle ) ? r.shot_angle : 0.0f;
        d["dispersion"] = std::isfinite( r.dispersion ) ? r.dispersion : 0.0f;
        if( !r.pellets.empty() ) {
            Array pellets;
            for( size_t i = 0; i < r.pellets.size() && i < fp3d::max_shot_pellets; i++ ) {
                pellets.push_back( std::isfinite( r.pellets[i] ) ? r.pellets[i] : 0.0f );
            }
            d["pellets"] = pellets;
        }
    }
    return d;
}

const char *event_kind_name( fp3d::event_kind k )
{
    static const char *const names[] = { "sound", "message", "attack", "damage", "projectile", "explosion",
                                         "death", "anim", "turn_end", "lightning", "item_result", "misfire",
                                         "work_result", "map_result"
                                       };
    static_assert( std::size( names ) == fp3d::event_kind_count, "a name for every event kind" );
    const size_t i = static_cast<size_t>( k );
    return i < std::size( names ) ? names[i] : "unknown";
}

Dictionary event_dict( const fp3d::event &e )
{
    Dictionary d;
    d["kind"] = String( event_kind_name( e.kind ) );
    d["turn"] = static_cast<int64_t>( e.turn );
    d["seq"] = static_cast<int64_t>( e.seq );
    d["uid"] = static_cast<int64_t>( e.uid );
    d["other"] = static_cast<int64_t>( e.other );
    d["pos"] = to_vec( e.pos );
    d["amount"] = e.amount;
    d["heard"] = e.heard;
    d["type"] = static_cast<int64_t>( e.type );
    d["detail"] = static_cast<int64_t>( e.detail );
    d["text"] = to_godot( e.text );
    Array path;
    for( const fp3d::ui_point &p : e.path ) {
        path.push_back( to_vec( p ) );
    }
    d["path"] = path;
    return d;
}

// Optional typed field: true if absent or of `type`; `out` gets it when present.
bool field( const Dictionary &d, const char *key, Variant::Type type, Variant &out )
{
    if( !d.has( key ) ) {
        return true;
    }
    out = d[key];
    return out.get_type() == type;
}

} // namespace

void CddaSim::_bind_methods()
{
    using godot::ClassDB;
    using godot::D_METHOD;
    ClassDB::bind_method( D_METHOD( "start", "data_dir", "user_dir", "world" ), &CddaSim::start );
    ClassDB::bind_method( D_METHOD( "start_new_game", "data_dir", "user_dir", "world", "fresh_world", "chargen", "world_setup" ),
                          &CddaSim::start_new_game, DEFVAL( false ) );
    ClassDB::bind_method( D_METHOD( "start_load", "data_dir", "user_dir", "world", "save" ), &CddaSim::start_load );
    ClassDB::bind_method( D_METHOD( "list_worlds", "user_dir" ), &CddaSim::list_worlds );
    ClassDB::bind_method( D_METHOD( "list_saves", "user_dir", "world" ), &CddaSim::list_saves );
    ClassDB::bind_method( D_METHOD( "delete_save", "user_dir", "world", "save", "delete_empty_world" ),
                          &CddaSim::delete_save );
    ClassDB::bind_method( D_METHOD( "stop" ), &CddaSim::stop );
    ClassDB::bind_method( D_METHOD( "get_state" ), &CddaSim::get_state );
    ClassDB::bind_method( D_METHOD( "get_error" ), &CddaSim::get_error );
    ClassDB::bind_method( D_METHOD( "get_boot_info" ), &CddaSim::get_boot_info );
    ClassDB::bind_method( D_METHOD( "get_request" ), &CddaSim::get_request );
    ClassDB::bind_method( D_METHOD( "answer", "answer" ), &CddaSim::answer );
    ClassDB::bind_method( D_METHOD( "queue_action", "action" ), &CddaSim::queue_action );
    ClassDB::bind_method( D_METHOD( "queue_action_at", "action", "square" ), &CddaSim::queue_action_at );
    ClassDB::bind_method( D_METHOD( "queue_item_action", "action" ), &CddaSim::queue_item_action );
    ClassDB::bind_method( D_METHOD( "use_stairs", "pos", "dir" ), &CddaSim::use_stairs );
    ClassDB::bind_method( D_METHOD( "clear_actions" ), &CddaSim::clear_actions );
    ClassDB::bind_method( D_METHOD( "get_queued_actions" ), &CddaSim::get_queued_actions );
    ClassDB::bind_method( D_METHOD( "get_snapshot_seq" ), &CddaSim::get_snapshot_seq );
    ClassDB::bind_method( D_METHOD( "get_snapshot_json", "z_below", "z_above" ), &CddaSim::get_snapshot_json );
    ClassDB::bind_method( D_METHOD( "get_snapshot_delta_json", "z_below", "z_above", "since" ),
                          &CddaSim::get_snapshot_delta_json );
    ClassDB::bind_method( D_METHOD( "get_id_tables_json" ), &CddaSim::get_id_tables_json );
    ClassDB::bind_method( D_METHOD( "drain_events" ), &CddaSim::drain_events );
    ClassDB::bind_method( D_METHOD( "get_events_dropped" ), &CddaSim::get_events_dropped );
    ClassDB::bind_method( D_METHOD( "get_clock" ), &CddaSim::get_clock );
    ClassDB::bind_method( D_METHOD( "set_real_time", "on" ), &CddaSim::set_real_time );
    ClassDB::bind_method( D_METHOD( "set_timescale", "scale" ), &CddaSim::set_timescale );
    ClassDB::bind_method( D_METHOD( "set_paused", "on" ), &CddaSim::set_paused );
    ClassDB::bind_method( D_METHOD( "interrupt" ), &CddaSim::interrupt );
    ClassDB::bind_method( D_METHOD( "save_game", "only_if_changed" ), &CddaSim::save_game, DEFVAL( false ) );
    ClassDB::bind_method( D_METHOD( "get_save_status" ), &CddaSim::get_save_status );
    ClassDB::bind_method( D_METHOD( "get_held" ), &CddaSim::get_held );
    ClassDB::bind_method( D_METHOD( "set_auto_pause", "on" ), &CddaSim::set_auto_pause );
    ClassDB::bind_method( D_METHOD( "set_cheat", "name", "on" ), &CddaSim::set_cheat );
    ClassDB::bind_method( D_METHOD( "set_cheats_allowed", "on" ), &CddaSim::set_cheats_allowed );
    ClassDB::bind_method( D_METHOD( "get_cheats" ), &CddaSim::get_cheats );
    ClassDB::bind_method( D_METHOD( "give_test_kit" ), &CddaSim::give_test_kit );
    ClassDB::bind_method( D_METHOD( "start_test_range", "data_dir", "user_dir" ), &CddaSim::start_test_range );
    ClassDB::bind_method( D_METHOD( "range_spawn_item", "itype", "count", "pos" ), &CddaSim::range_spawn_item );
    ClassDB::bind_method( D_METHOD( "range_spawn_monster", "id", "pos" ), &CddaSim::range_spawn_monster );
    ClassDB::bind_method( D_METHOD( "range_spawn_vehicle", "id", "pos", "facing" ), &CddaSim::range_spawn_vehicle );
    ClassDB::bind_method( D_METHOD( "range_teleport", "zone" ), &CddaSim::range_teleport );
    ClassDB::bind_method( D_METHOD( "range_rebuild_zone", "zone" ), &CddaSim::range_rebuild_zone );
    ClassDB::bind_method( D_METHOD( "range_set_time", "minute" ), &CddaSim::range_set_time );
    ClassDB::bind_method( D_METHOD( "range_advance", "minutes" ), &CddaSim::range_advance );
    ClassDB::bind_method( D_METHOD( "range_set_ai_frozen", "on" ), &CddaSim::range_set_ai_frozen );
    ClassDB::bind_method( D_METHOD( "range_heal" ), &CddaSim::range_heal );
    ClassDB::bind_method( D_METHOD( "get_range_info" ), &CddaSim::get_range_info );
    ClassDB::bind_method( D_METHOD( "cheat_teleport", "pos" ), &CddaSim::cheat_teleport );
    ClassDB::bind_method( D_METHOD( "cheat_set_weather", "id", "wind" ), &CddaSim::cheat_set_weather );
    ClassDB::bind_method( D_METHOD( "cheat_break_grabs" ), &CddaSim::cheat_break_grabs );
    ClassDB::bind_method( D_METHOD( "get_weather_types" ), &CddaSim::get_weather_types );
    ClassDB::bind_method( D_METHOD( "match_recipes", "container" ), &CddaSim::match_recipes );
    ClassDB::bind_method( D_METHOD( "query_character" ), &CddaSim::query_character );
    ClassDB::bind_method( D_METHOD( "query_vehicle_work", "d" ), &CddaSim::query_vehicle_work );
    ClassDB::bind_method( D_METHOD( "query_overmap", "d" ), &CddaSim::query_overmap );
    ClassDB::bind_method( D_METHOD( "queue_overmap", "d" ), &CddaSim::queue_overmap );
    ClassDB::bind_method( D_METHOD( "queue_vehicle_work", "d" ), &CddaSim::queue_vehicle_work );
    ClassDB::bind_method( D_METHOD( "take_query_result", "id" ), &CddaSim::take_query_result );
}

void CddaSim::stop_session()
{
    fp3d_session::unload();
}

String CddaSim::start( const String &data_dir, const String &user_dir, const String &world )
{
    try {
        return to_godot( fp3d_session::start( to_std( data_dir ), to_std( user_dir ), to_std( world ) ) );
    } catch( const std::exception &e ) {
        return to_godot( std::string( "start failed: " ) + e.what() );
    }
}

String CddaSim::start_new_game( const String &data_dir, const String &user_dir, const String &world,
                                bool fresh_world, bool chargen, bool world_setup )
{
    try {
        return to_godot( fp3d_session::start_new_game( to_std( data_dir ), to_std( user_dir ), to_std( world ),
                         fresh_world, chargen, world_setup ) );
    } catch( const std::exception &e ) {
        return to_godot( std::string( "start failed: " ) + e.what() );
    }
}

String CddaSim::start_load( const String &data_dir, const String &user_dir, const String &world,
                            const String &save )
{
    if( save.is_empty() ) {
        return "no save given";
    }
    try {
        return to_godot( fp3d_session::start( to_std( data_dir ), to_std( user_dir ), to_std( world ),
                                              to_std( save ) ) );
    } catch( const std::exception &e ) {
        return to_godot( std::string( "start failed: " ) + e.what() );
    }
}

namespace
{
godot::PackedStringArray to_names( const std::vector<std::string> &names, const std::string &why,
                                   const char *what )
{
    if( !why.empty() ) {
        godot::UtilityFunctions::push_error( String( "CddaSim." ) + what + ": " + to_godot( why ) );
    }
    godot::PackedStringArray out;
    for( const std::string &n : names ) {
        out.push_back( to_godot( n ) );
    }
    return out;
}
} // namespace

godot::PackedStringArray CddaSim::list_worlds( const String &user_dir ) const
{
    std::string why;
    try {
        return to_names( fp3d_session::list_worlds( to_std( user_dir ), why ), why, "list_worlds" );
    } catch( const std::exception &e ) {
        return to_names( {}, e.what(), "list_worlds" );
    }
}

String CddaSim::delete_save( const String &user_dir, const String &world, const String &save,
                             bool delete_empty_world )
{
    try {
        return to_godot( fp3d_session::delete_save( to_std( user_dir ), to_std( world ), to_std( save ),
                         delete_empty_world ) );
    } catch( const std::exception &e ) {
        return to_godot( std::string( "delete_save: " ) + e.what() );
    }
}

godot::PackedStringArray CddaSim::list_saves( const String &user_dir, const String &world ) const
{
    std::string why;
    try {
        return to_names( fp3d_session::list_saves( to_std( user_dir ), to_std( world ), why ), why,
                         "list_saves" );
    } catch( const std::exception &e ) {
        return to_names( {}, e.what(), "list_saves" );
    }
}

void CddaSim::stop()
{
    fp3d_session::stop();
}

String CddaSim::get_state() const
{
    return String( fp3d_session::state_name( fp3d_session::get_state() ) );
}

String CddaSim::get_error() const
{
    return to_godot( fp3d_session::error() );
}

Dictionary CddaSim::get_boot_info() const
{
    const fp3d::boot_progress p = fp3d::latest_boot_progress();
    Dictionary d;
    d["phase"] = to_godot( p.phase );
    d["seconds"] = p.seconds;
    d["phase_seconds"] = p.phase_seconds;
    d["errors"] = static_cast<int64_t>( std::min<uint64_t>( p.errors, INT64_MAX ) );
    d["last_error"] = to_godot( p.last_error );
    return d;
}

Dictionary CddaSim::get_request() const
{
    const std::optional<fp3d::ui_request> r = fp3d::wait_request( 0 );
    return r ? request_dict( *r ) : Dictionary();
}

bool CddaSim::answer( const Dictionary &d )
{
    fp3d::ui_answer a;
    Variant v;
    if( !d.has( "id" ) || !field( d, "id", Variant::INT, v ) || static_cast<int64_t>( v ) < 1 ) {
        return false;
    }
    a.id = static_cast<uint64_t>( static_cast<int64_t>( v ) );
    if( !field( d, "cancel", Variant::BOOL, v ) ) {
        return false;
    }
    a.cancel = d.has( "cancel" ) && static_cast<bool>( v );
    if( !field( d, "action", Variant::STRING, v ) ) {
        return false;
    }
    if( d.has( "action" ) ) {
        a.action = fp3d::sanitize_text( to_std( v ), max_action_bytes );
    }
    if( !field( d, "entry", Variant::INT, v ) ) {
        return false;
    }
    if( d.has( "entry" ) ) {
        a.entry = static_cast<int>( std::clamp<int64_t>( v, -1, INT_MAX ) );
    }
    if( !field( d, "text", Variant::STRING, v ) ) {
        return false;
    }
    if( d.has( "text" ) ) {
        // The sim caps it again by request kind (only chargen takes the larger cap).
        a.text = fp3d::sanitize_text( to_std( v ), fp3d::max_answer_json );
    }
    if( !field( d, "number", Variant::INT, v ) ) {
        return false;
    }
    if( d.has( "number" ) ) {
        // Any int64: the sim checks it against the request's range and asks again when it's outside.
        a.number = static_cast<int64_t>( v );
    }
    if( !field( d, "picks", Variant::ARRAY, v ) ) {
        return false;
    }
    if( d.has( "picks" ) ) {
        const Array picks = v;
        if( picks.size() > static_cast<int64_t>( fp3d::max_answer_picks ) ) {
            return false;
        }
        for( int64_t i = 0; i < picks.size(); ++i ) {
            if( picks[i].get_type() != Variant::ARRAY ) {
                return false;
            }
            const Array pair = picks[i];
            if( pair.size() != 2 || pair[0].get_type() != Variant::INT || pair[1].get_type() != Variant::INT ) {
                return false;
            }
            a.picks.emplace_back( static_cast<int>( std::clamp<int64_t>( pair[0], 0, INT_MAX ) ),
                                  static_cast<int>( std::clamp<int64_t>( pair[1], 0, INT_MAX ) ) );
        }
    }
    if( !field( d, "pos", Variant::VECTOR3I, v ) ) {
        return false;
    }
    if( d.has( "pos" ) ) {
        const Vector3i p = v;
        a.pos = fp3d::ui_point{ std::clamp( p.x, -max_abs_coord, max_abs_coord ),
                                std::clamp( p.y, -max_abs_coord, max_abs_coord ),
                                std::clamp( p.z, -max_abs_coord, max_abs_coord ) };
    }
    if( !field( d, "shot", Variant::DICTIONARY, v ) ) {
        return false;
    }
    if( d.has( "shot" ) ) {
        // {end: Vector3i, hit_uid: int, part: String, quality: float}, also each of `pellets`; the sim checks
        // them again.
        const auto point = []( const Dictionary & s, fp3d::pellet_answer & out ) {
            Variant e;
            Variant u;
            Variant p;
            Variant q;
            if( !s.has( "end" ) || !field( s, "end", Variant::VECTOR3I, e ) ||
                !field( s, "hit_uid", Variant::INT, u ) || !field( s, "part", Variant::STRING, p ) ||
                !field( s, "quality", Variant::FLOAT, q ) ) {
                return false;
            }
            const Vector3i end = e;
            out.end = fp3d::ui_point{ std::clamp( end.x, -max_abs_coord, max_abs_coord ),
                                      std::clamp( end.y, -max_abs_coord, max_abs_coord ),
                                      std::clamp( end.z, -max_abs_coord, max_abs_coord ) };
            out.hit_uid = s.has( "hit_uid" ) ? static_cast<uint64_t>( std::max<int64_t>( u, 0 ) ) : 0;
            out.part = s.has( "part" ) ? fp3d::sanitize_text( to_std( p ), 64 ) : std::string();
            const double quality = s.has( "quality" ) ? static_cast<double>( q ) : 0.3;
            if( !std::isfinite( quality ) ) {
                return false;
            }
            out.quality = static_cast<float>( std::clamp( quality, 0.0, 0.99 ) );
            return true;
        };
        const Dictionary s = v;
        fp3d::pellet_answer main;
        if( !point( s, main ) ) {
            return false;
        }
        fp3d::shot_answer sa;
        sa.end = main.end;
        sa.hit_uid = main.hit_uid;
        sa.part = std::move( main.part );
        sa.quality = main.quality;
        // `fly` (target answers): a bool; anything else counts as false.
        sa.fly = s.has( "fly" ) && s["fly"].get_type() == Variant::BOOL && static_cast<bool>( s["fly"] );
        // `pellets` (shot answers): an Array of at most max_shot_pellets Dictionaries, {} for a pellet not flown.
        Variant ps;
        if( !field( s, "pellets", Variant::ARRAY, ps ) ) {
            return false;
        }
        if( s.has( "pellets" ) ) {
            const Array arr = ps;
            if( arr.size() > static_cast<int64_t>( fp3d::max_shot_pellets ) ) {
                return false;
            }
            for( int64_t i = 0; i < arr.size(); i++ ) {
                if( arr[i].get_type() != Variant::DICTIONARY ) {
                    return false;
                }
                const Dictionary pd = arr[i];
                if( pd.is_empty() ) {
                    sa.pellets.emplace_back();
                    continue;
                }
                fp3d::pellet_answer pa;
                if( !point( pd, pa ) ) {
                    return false;
                }
                sa.pellets.emplace_back( std::move( pa ) );
            }
        }
        a.shot = sa;
    }
    fp3d::answer( std::move( a ) );
    return true;
}

bool CddaSim::queue_action( const String &action )
{
    const std::string s = fp3d::sanitize_text( to_std( action ), max_action_bytes );
    return !s.empty() && fp3d::queue_action( s );
}

// The fork checks the square's range here and, when the action runs, that CDDA allows it (next to the player).
bool CddaSim::queue_action_at( const String &action, const Vector3i &square )
{
    const std::string s = fp3d::sanitize_text( to_std( action ), max_action_bytes );
    return !s.empty() && fp3d::queue_action_at( s, fp3d::ui_point{ square.x, square.y, square.z } );
}

// One item, no menus (fp3d/item_hands.h, contracts/bridge_api.md). Every key is checked for type and range; a
// request with anything wrong or out of range is refused whole (false), as is one the queue has no room for.
bool CddaSim::queue_item_action( const Dictionary &d )
{
    fp3d::item_action a;
    Variant v;
    if( !d.has( "op" ) || !field( d, "op", Variant::STRING, v ) ) {
        return false;
    }
    const String op = v;
    if( op == "take" ) {
        a.op = fp3d::item_op::take;
    } else if( op == "put" ) {
        a.op = fp3d::item_op::put;
    } else if( op == "drop" ) {
        a.op = fp3d::item_op::drop;
    } else if( op == "unload" ) {
        a.op = fp3d::item_op::unload;
    } else if( op == "reload" ) {
        a.op = fp3d::item_op::reload;
    } else if( op == "clear" ) {
        a.op = fp3d::item_op::clear;
    } else if( op == "throw" ) {
        a.op = fp3d::item_op::throw_;
    } else if( op == "pour" ) {
        a.op = fp3d::item_op::pour;
    } else if( op == "place" ) {
        a.op = fp3d::item_op::place;
    } else if( op == "spot" ) {
        a.op = fp3d::item_op::spot;
    } else if( op == "hold" ) {
        a.op = fp3d::item_op::hold;
    } else if( op == "consume" ) {
        a.op = fp3d::item_op::consume;
    } else if( op == "cook" ) {
        a.op = fp3d::item_op::cook;
    } else if( op == "light" ) {
        a.op = fp3d::item_op::light;
    } else if( op == "extinguish" ) {
        a.op = fp3d::item_op::extinguish;
    } else if( op == "mod_add" ) {
        a.op = fp3d::item_op::mod_add;
    } else if( op == "mod_remove" ) {
        a.op = fp3d::item_op::mod_remove;
    } else if( op == "gun_mode" ) {
        a.op = fp3d::item_op::gun_mode;
    } else if( op == "use" ) {
        a.op = fp3d::item_op::use;
    } else {
        return false;
    }
    // gun_mode: the mode's id (required); only gun_mode has it. The sim checks it against the gun's modes.
    if( !field( d, "mode", Variant::STRING, v ) || d.has( "mode" ) != ( a.op == fp3d::item_op::gun_mode ) ) {
        return false;
    }
    if( d.has( "mode" ) ) {
        const String mode = v;
        // Characters first: a text longer than that in characters is longer still in bytes.
        if( mode.length() > static_cast<int64_t>( fp3d::max_gun_mode_id_bytes ) ) {
            return false;
        }
        a.mode = to_std( mode );
    }
    // use: optionally "menu" or one of the item's use ids; only use has it. The sim checks its letters again and
    // the id against the item's own uses.
    if( !field( d, "method", Variant::STRING, v ) || ( d.has( "method" ) && a.op != fp3d::item_op::use ) ) {
        return false;
    }
    if( d.has( "method" ) ) {
        const String method = v;
        if( method.length() > static_cast<int64_t>( fp3d::max_use_method_bytes ) ) {
            return false;
        }
        a.method = to_std( method );
    }
    // cook: the recipe (required) and the batch (1 if left out); only cook has them. The sim checks them again.
    if( !field( d, "recipe", Variant::STRING, v ) || d.has( "recipe" ) != ( a.op == fp3d::item_op::cook ) ) {
        return false;
    }
    if( d.has( "recipe" ) ) {
        a.recipe = to_std( v );
        if( a.recipe.empty() || a.recipe.size() > fp3d::max_cook_recipe_bytes ) {
            return false;
        }
    }
    if( !field( d, "batch", Variant::INT, v ) || ( d.has( "batch" ) && a.op != fp3d::item_op::cook ) ) {
        return false;
    }
    if( d.has( "batch" ) ) {
        const int64_t batch = v;
        if( batch < 1 || batch > fp3d::max_cook_batch ) {
            return false;
        }
        a.batch = static_cast<int>( batch );
    }
    // consume: optionally the body part first aid goes on; no other op has it. The sim checks the id's letters
    // again and that it is one of the avatar's own parts.
    if( !field( d, "part", Variant::STRING, v ) || ( d.has( "part" ) && a.op != fp3d::item_op::consume ) ) {
        return false;
    }
    if( d.has( "part" ) ) {
        a.part = to_std( v );
        if( a.part.empty() || a.part.size() > fp3d::max_item_part_bytes ) {
            return false;
        }
    }
    const auto ref = [&d]( const char *uid_key, const char *type_key, fp3d::item_ref & r ) {
        Variant u;
        Variant t;
        if( !d.has( uid_key ) || !d.has( type_key ) || !field( d, uid_key, Variant::INT, u ) ||
            !field( d, type_key, Variant::INT, t ) ) {
            return false;
        }
        const int64_t uid = u;
        const int64_t type = t;
        if( uid <= 0 || uid > static_cast<int64_t>( fp3d::max_item_uid ) || type <= 0 || type > INT32_MAX ) {
            return false;
        }
        r.uid = static_cast<uint64_t>( uid );
        r.type = static_cast<uint32_t>( type );
        return true;
    };
    // light: the firestarter may be left out (the sim picks a carried one). extinguish: never an item.
    const bool item_given = d.has( "item" ) || d.has( "type" );
    if( a.op == fp3d::item_op::extinguish ? item_given :
        ( a.op != fp3d::item_op::light || item_given ) && !ref( "item", "type", a.item ) ) {
        return false;
    }
    if( !field( d, "pos", Variant::VECTOR3I, v ) ) {
        return false;
    }
    if( d.has( "pos" ) ) {
        const Vector3i p = v;
        const auto out = []( int32_t c ) {
            return c < -max_abs_coord || c > max_abs_coord;
        };
        if( out( p.x ) || out( p.y ) || out( p.z ) ) {
            return false;
        }
        a.pos = fp3d::ui_point{ p.x, p.y, p.z };
    } else if( a.op == fp3d::item_op::take || a.op == fp3d::item_op::drop || a.op == fp3d::item_op::throw_ ||
               a.op == fp3d::item_op::place || a.op == fp3d::item_op::spot || a.op == fp3d::item_op::cook ||
               a.op == fp3d::item_op::light || a.op == fp3d::item_op::extinguish ) {
        return false;
    }
    // place: where the item comes to rest. Only place has it, and needs it.
    if( !field( d, "to", Variant::VECTOR3I, v ) || d.has( "to" ) != ( a.op == fp3d::item_op::place ) ) {
        return false;
    }
    if( d.has( "to" ) ) {
        const Vector3i p = v;
        const auto out = []( int32_t c ) {
            return c < -max_abs_coord || c > max_abs_coord;
        };
        if( out( p.x ) || out( p.y ) || out( p.z ) ) {
            return false;
        }
        a.to = fp3d::ui_point{ p.x, p.y, p.z };
    }
    // hold: a hand, never the pack. spot: its spot.
    if( a.op == fp3d::item_op::hold && !d.has( "hand" ) ) {
        return false;
    }
    if( a.op == fp3d::item_op::spot && !d.has( "spot" ) ) {
        return false;
    }
    // pour goes to exactly one place: a container (no pos) or a square (pos, no container and no pocket).
    if( a.op == fp3d::item_op::pour && ( d.has( "container" ) ? d.has( "pos" ) :
                                         !d.has( "pos" ) || d.has( "container_type" ) || d.has( "pocket" ) ) ) {
        return false;
    }
    if( !field( d, "hand", Variant::STRING, v ) ) {
        return false;
    }
    if( d.has( "hand" ) ) {
        const String hand = v;
        if( hand == "pack" ) {
            a.hand = fp3d::item_hand::pack;
        } else if( hand == "main" ) {
            a.hand = fp3d::item_hand::main;
        } else if( hand == "off" ) {
            a.hand = fp3d::item_hand::off;
        } else {
            return false;
        }
    }
    // take: out of a container lying on `pos` (L8), when one is named.
    if( a.op == fp3d::item_op::take && ( d.has( "container" ) || d.has( "container_type" ) ) &&
        !ref( "container", "container_type", a.container ) ) {
        return false;
    }
    if( ( a.op == fp3d::item_op::reload || a.op == fp3d::item_op::mod_add ||
          a.op == fp3d::item_op::mod_remove ) && !ref( "container", "container_type", a.container ) ) {
        return false;
    }
    // mod_add, optional: the vise the gun is clamped in (both keys or neither); no other op has it. The sim checks
    // that it is one and lies within reach.
    if( ( d.has( "vise" ) || d.has( "vise_type" ) ) &&
        ( a.op != fp3d::item_op::mod_add || !ref( "vise", "vise_type", a.vise ) ) ) {
        return false;
    }
    // drop, optional: into the vehicle's cargo space on the square (a bool); no other op has it. The sim refuses it
    // together with a spot, a pose or a shelf, and checks there is such a space within reach.
    if( !field( d, "cargo", Variant::BOOL, v ) || ( d.has( "cargo" ) && a.op != fp3d::item_op::drop ) ) {
        return false;
    }
    a.cargo = d.has( "cargo" ) && static_cast<bool>( v );
    if( a.op == fp3d::item_op::put || ( a.op == fp3d::item_op::pour && d.has( "container" ) ) ) {
        if( !ref( "container", "container_type", a.container ) || !field( d, "pocket", Variant::INT, v ) ) {
            return false;
        }
        if( d.has( "pocket" ) ) {
            const int64_t pocket = v;
            if( pocket < -1 || pocket > fp3d::max_item_pocket ) {
                return false;
            }
            a.pocket = static_cast<int>( pocket );
        }
    }
    if( !field( d, "spot", Variant::VECTOR2, v ) ) {
        return false;
    }
    if( d.has( "spot" ) ) {
        const Vector2 s = v;
        if( !std::isfinite( s.x ) || !std::isfinite( s.y ) || s.x < 0 || s.x > 1 || s.y < 0 || s.y > 1 ) {
            return false;
        }
        const auto permille = []( real_t f ) {
            return static_cast<uint16_t>( std::min<int>( fp3d::spot_scale - 1, static_cast<int>( f * fp3d::spot_scale ) ) );
        };
        a.has_spot = true;
        a.spot_x = permille( s.x );
        a.spot_y = permille( s.y );
    }
    // How the item lies on its spot: only next to a spot, for the ops that store one.
    Variant yaw;
    Variant side;
    if( !field( d, "yaw", Variant::INT, yaw ) || !field( d, "side", Variant::BOOL, side ) ) {
        return false;
    }
    if( d.has( "yaw" ) || d.has( "side" ) ) {
        const bool stores = a.op == fp3d::item_op::drop || a.op == fp3d::item_op::place ||
                            a.op == fp3d::item_op::spot;
        const int64_t deg = d.has( "yaw" ) ? static_cast<int64_t>( yaw ) : 0;
        if( !stores || !a.has_spot || deg < 0 || deg > fp3d::max_item_yaw ) {
            return false;
        }
        a.has_pose = true;
        a.yaw = static_cast<uint16_t>( deg );
        a.side = d.has( "side" ) && static_cast<bool>( side );
    }
    // Which furniture shelf it was put on (the client's numbering): only next to a spot, for the same ops.
    if( !field( d, "shelf", Variant::INT, v ) ) {
        return false;
    }
    if( d.has( "shelf" ) ) {
        const int64_t shelf = v;
        const bool stores = a.op == fp3d::item_op::drop || a.op == fp3d::item_op::place ||
                            a.op == fp3d::item_op::spot;
        if( !stores || !a.has_spot || shelf < 0 || shelf > fp3d::max_item_shelf ) {
            return false;
        }
        a.has_shelf = true;
        a.shelf = static_cast<uint8_t>( shelf );
    }
    // The client's number for this action: an `item_result` event answers it.
    if( !field( d, "tag", Variant::INT, v ) ) {
        return false;
    }
    if( d.has( "tag" ) ) {
        const int64_t tag = v;
        if( tag < 1 || tag > static_cast<int64_t>( fp3d::max_item_tag ) ) {
            return false;
        }
        a.tag = static_cast<uint32_t>( tag );
    }
    return fp3d::queue_item_action( a );
}

bool CddaSim::use_stairs( const Vector3i &pos, int64_t dir )
{
    if( dir != 1 && dir != -1 ) {
        return false;
    }
    fp3d::stairs_action a;
    a.pos = fp3d::ui_point{ pos.x, pos.y, pos.z };
    a.dir = static_cast<int>( dir );
    return fp3d::queue_stairs_action( a );   // checks the square's range and the queue
}

void CddaSim::clear_actions()
{
    fp3d::clear_actions();
}

int64_t CddaSim::get_queued_actions() const
{
    return static_cast<int64_t>( fp3d::queued_actions() );
}

int64_t CddaSim::get_snapshot_seq() const
{
    return static_cast<int64_t>( fp3d_session::snapshot_seq() );
}

String CddaSim::get_snapshot_json( int64_t z_below, int64_t z_above ) const
{
    try {
        uint64_t seq = 0;
        return to_godot( fp3d_session::snapshot_json( static_cast<int>( std::clamp<int64_t>( z_below, 0, 64 ) ),
                         static_cast<int>( std::clamp<int64_t>( z_above, 0, 64 ) ), seq ) );
    } catch( const std::exception &e ) {
        godot::UtilityFunctions::push_error( String( "CddaSim: snapshot JSON failed: " ) + e.what() );
        return String();
    }
}

String CddaSim::get_snapshot_delta_json( int64_t z_below, int64_t z_above, int64_t since ) const
{
    try {
        uint64_t seq = 0;
        // `since` comes from the client: anything below 1 means "nothing held"; the rest is only looked up.
        return to_godot( fp3d_session::snapshot_delta_json( static_cast<int>( std::clamp<int64_t>( z_below, 0, 64 ) ),
                         static_cast<int>( std::clamp<int64_t>( z_above, 0, 64 ) ),
                         since > 0 ? static_cast<uint64_t>( since ) : 0, seq ) );
    } catch( const std::exception &e ) {
        godot::UtilityFunctions::push_error( String( "CddaSim: snapshot JSON failed: " ) + e.what() );
        return String();
    }
}

String CddaSim::get_id_tables_json() const
{
    try {
        uint32_t generation = 0;
        return to_godot( fp3d_session::id_tables_json( generation ) );
    } catch( const std::exception &e ) {
        godot::UtilityFunctions::push_error( String( "CddaSim: id tables JSON failed: " ) + e.what() );
        return String();
    }
}

Array CddaSim::drain_events()
{
    std::vector<fp3d::event> evs;
    events_dropped += fp3d::drain_events( evs );
    Array out;
    for( const fp3d::event &e : evs ) {
        out.push_back( event_dict( e ) );
    }
    return out;
}

int64_t CddaSim::get_events_dropped() const
{
    return static_cast<int64_t>( events_dropped.load() );
}

Dictionary CddaSim::get_clock() const
{
    const fp3d::clock_state c = fp3d::get_clock();
    Dictionary d;
    d["real_time"] = c.mode == fp3d::clock_mode::real_time;
    d["timescale"] = c.timescale;
    d["paused"] = c.paused;
    d["auto_pause"] = c.auto_pause_hostiles;
    d["pause_reason"] = to_godot( c.pause_reason );
    return d;
}

void CddaSim::set_real_time( bool on )
{
    fp3d::set_clock_mode( on ? fp3d::clock_mode::real_time : fp3d::clock_mode::turn_based );
}

void CddaSim::set_timescale( double scale )
{
    fp3d::set_timescale( scale );
}

void CddaSim::set_paused( bool on )
{
    fp3d::set_paused( on );
}

void CddaSim::set_auto_pause( bool on )
{
    fp3d::set_auto_pause_hostiles( on );
}

bool CddaSim::interrupt()
{
    return fp3d::interrupt();
}

bool CddaSim::save_game( bool only_if_changed )
{
    // Only while a game runs: the sim takes it at the main loop.
    return fp3d_session::get_state() == fp3d_session::state::running && fp3d::request_save( only_if_changed );
}

// L9: what a container's contents can become (fp3d/cooking.h, contracts/bridge_api.md "Recipe queries"). Hostile
// input: every key is checked for type and range; anything wrong is refused whole (0) and nothing is posted.
int64_t CddaSim::match_recipes( const Dictionary &d )
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return 0;
    }
    Variant u;
    Variant t;
    Variant p;
    if( !d.has( "uid" ) || !d.has( "type" ) || !d.has( "pos" ) || !field( d, "uid", Variant::INT, u ) ||
        !field( d, "type", Variant::INT, t ) || !field( d, "pos", Variant::VECTOR3I, p ) ) {
        return 0;
    }
    const int64_t uid = u;
    const int64_t type = t;
    const Vector3i pos = p;
    if( uid <= 0 || uid > static_cast<int64_t>( fp3d::max_item_uid ) || type <= 0 || type > INT32_MAX ||
        pos.x < -max_abs_coord || pos.x > max_abs_coord || pos.y < -max_abs_coord || pos.y > max_abs_coord ||
        pos.z < -max_abs_coord || pos.z > max_abs_coord ) {
        return 0;
    }
    const fp3d::item_ref ref{ static_cast<uint64_t>( uid ), static_cast<uint32_t>( type ) };
    return static_cast<int64_t>( fp3d::post_recipe_query( ref, fp3d::ui_point{ pos.x, pos.y, pos.z } ) );
}

// G4: the character screen's data (fp3d/snapshot.h, contracts/bridge_api.md "Character queries"). One at a
// time; the bridge refuses a second while one is pending.
int64_t CddaSim::query_character()
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return 0;
    }
    return static_cast<int64_t>( fp3d::post_character_query() );
}

// C6: what can be done to a vehicle next to the player (fp3d/vehicle_work.h, contracts/vehicle_work.md). Hostile
// input: every key is checked for type and range; anything wrong is refused whole (0) and nothing is posted.
int64_t CddaSim::query_vehicle_work( const Dictionary &d )
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return 0;
    }
    Variant v;
    if( !d.has( "vehicle" ) || !field( d, "vehicle", Variant::INT, v ) ) {
        return 0;
    }
    const int64_t vehicle = v;
    int64_t part = -1;
    if( d.has( "part" ) ) {
        Variant p;
        if( !field( d, "part", Variant::INT, p ) ) {
            return 0;
        }
        part = p;
    }
    if( vehicle <= 0 || vehicle > static_cast<int64_t>( fp3d::max_item_uid ) || part < -1 ||
        part > fp3d::max_work_part_row ) {
        return 0;
    }
    fp3d::vehicle_work_ask ask;
    ask.vehicle = static_cast<uint64_t>( vehicle );
    ask.part = static_cast<int>( part );
    // The install list for a square: `install` [x, y], and optionally `vpart`, the type picked there.
    Variant square;
    Variant type;
    if( !field( d, "install", Variant::ARRAY, square ) || !field( d, "vpart", Variant::INT, type ) ) {
        return 0;
    }
    if( d.has( "install" ) ) {
        const Array mount = square;
        if( part != -1 || mount.size() != 2 || mount[0].get_type() != Variant::INT ||
            mount[1].get_type() != Variant::INT ) {
            return 0;
        }
        const int64_t x = mount[0];
        const int64_t y = mount[1];
        const int64_t vpart = d.has( "vpart" ) ? static_cast<int64_t>( type ) : 0;
        if( x < -fp3d::max_work_mount || x > fp3d::max_work_mount || y < -fp3d::max_work_mount ||
            y > fp3d::max_work_mount || ( d.has( "vpart" ) && vpart < 1 ) ||
            vpart > static_cast<int64_t>( fp3d::max_work_vpart ) ) {
            return 0;
        }
        ask.install = true;
        ask.mount_x = static_cast<int>( x );
        ask.mount_y = static_cast<int>( y );
        ask.vpart = static_cast<uint32_t>( vpart );
    } else if( d.has( "vpart" ) ) {
        return 0;
    }
    return static_cast<int64_t>( fp3d::post_vehicle_work_query( ask ) );
}

// G5: asks for one page of the overmap as the player knows it (fp3d/overmap_read.h, contracts/overmap.md).
// Hostile input: `origin` must be three ints, in range and on the page grid; anything wrong is refused whole and
// nothing is queued. The read itself changes nothing and creates no ground.
int64_t CddaSim::query_overmap( const Dictionary &d )
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return 0;
    }
    Variant o;
    Variant p;
    if( !d.has( "origin" ) || !field( d, "origin", Variant::ARRAY, o ) || !field( d, "path", Variant::BOOL, p ) ) {
        return 0;
    }
    const Array origin = o;
    if( origin.size() != 3 || origin[0].get_type() != Variant::INT || origin[1].get_type() != Variant::INT ||
        origin[2].get_type() != Variant::INT ) {
        return 0;
    }
    const int64_t x = origin[0];
    const int64_t y = origin[1];
    const int64_t z = origin[2];
    // Range first, so the narrowing below can't wrap.
    if( x < -fp3d::max_overmap_xy || x > fp3d::max_overmap_xy || y < -fp3d::max_overmap_xy ||
        y > fp3d::max_overmap_xy || z < -fp3d::max_overmap_z || z > fp3d::max_overmap_z ||
        !fp3d::overmap_origin_ok( static_cast<int>( x ), static_cast<int>( y ), static_cast<int>( z ) ) ) {
        return 0;
    }
    const fp3d::ui_point at{ static_cast<int>( x ), static_cast<int>( y ), static_cast<int>( z ) };
    return static_cast<int64_t>( fp3d::post_overmap_query( at, d.has( "path" ) && static_cast<bool>( p ) ) );
}

// G5: add, change or delete the note on a map cell (fp3d/overmap_read.h, contracts/overmap.md). Hostile input:
// every key is checked for type and range and the text for size; anything wrong is refused whole and nothing is
// queued. The fork checks it all again, and the cell's ground, when the command runs.
bool CddaSim::queue_overmap( const Dictionary &d )
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return false;
    }
    Variant c;
    Variant o;
    Variant te;
    Variant da;
    Variant ra;
    Variant t;
    if( !d.has( "cmd" ) || !d.has( "omt" ) || !field( d, "cmd", Variant::STRING, c ) ||
        !field( d, "omt", Variant::ARRAY, o ) || !field( d, "text", Variant::STRING, te ) ||
        !field( d, "danger", Variant::BOOL, da ) || !field( d, "radius", Variant::INT, ra ) ||
        !field( d, "tag", Variant::INT, t ) ) {
        return false;
    }
    const String cmd = c;
    const Array omt = o;
    if( ( cmd != "note" && cmd != "unnote" ) || omt.size() != 3 || omt[0].get_type() != Variant::INT ||
        omt[1].get_type() != Variant::INT || omt[2].get_type() != Variant::INT ) {
        return false;
    }
    const int64_t x = omt[0];
    const int64_t y = omt[1];
    const int64_t z = omt[2];
    const int64_t radius = d.has( "radius" ) ? static_cast<int64_t>( ra ) : 0;
    const int64_t tag = d.has( "tag" ) ? static_cast<int64_t>( t ) : 0;
    // Range first, so the narrowing below can't wrap.
    if( x < -fp3d::max_overmap_xy || x > fp3d::max_overmap_xy || y < -fp3d::max_overmap_xy ||
        y > fp3d::max_overmap_xy || z < -fp3d::max_overmap_z || z > fp3d::max_overmap_z || radius < 0 ||
        radius > fp3d::max_map_danger_radius || ( d.has( "tag" ) && ( tag < 1 ||
                tag > static_cast<int64_t>( fp3d::max_item_tag ) ) ) ) {
        return false;
    }
    fp3d::map_command m;
    m.cmd = cmd == "note" ? 'n' : 'u';
    m.omt = fp3d::ui_point{ static_cast<int>( x ), static_cast<int>( y ), static_cast<int>( z ) };
    if( d.has( "text" ) ) {
        // Characters first: a text longer than that in characters is longer still in bytes.
        const String text = te;
        if( text.length() > static_cast<int64_t>( fp3d::max_map_note_input_bytes ) ) {
            return false;
        }
        m.has_text = true;
        m.text = to_std( text );
    }
    m.danger = d.has( "danger" ) ? ( static_cast<bool>( da ) ? 1 : 0 ) : -1;
    m.radius = static_cast<int>( radius );
    m.tag = static_cast<uint32_t>( tag );
    return fp3d::queue_map_command( m );
}

// C6: start work on a vehicle part (fp3d/vehicle_work.h, contracts/vehicle_work.md). Hostile input: every key
// is checked for type and range; anything wrong is refused whole and nothing is queued. The sim checks the
// vehicle, the part and CDDA's own rules again when the action runs.
bool CddaSim::queue_vehicle_work( const Dictionary &d )
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return false;
    }
    Variant v;
    Variant p;
    Variant c;
    Variant ty;
    Variant mo;
    if( !d.has( "vehicle" ) || !d.has( "cmd" ) || !d.has( "vpart" ) || !d.has( "mount" ) ||
        !field( d, "vehicle", Variant::INT, v ) || !field( d, "part", Variant::INT, p ) ||
        !field( d, "cmd", Variant::STRING, c ) || !field( d, "vpart", Variant::INT, ty ) ||
        !field( d, "mount", Variant::ARRAY, mo ) ) {
        return false;
    }
    const int64_t vehicle = v;
    const String cmd = c;
    // Install names a square and a type and no part row; the others name a part by its row.
    const bool install = cmd == "i";
    if( install == d.has( "part" ) ) {
        return false;
    }
    const int64_t part = install ? -1 : static_cast<int64_t>( p );
    const int64_t vpart = ty;
    const Array mount = mo;
    if( mount.size() != 2 || mount[0].get_type() != Variant::INT || mount[1].get_type() != Variant::INT ) {
        return false;
    }
    const int64_t mount_x = mount[0];
    const int64_t mount_y = mount[1];
    if( vehicle <= 0 || vehicle > static_cast<int64_t>( fp3d::max_item_uid ) || ( !install && part < 0 ) ||
        part > fp3d::max_work_part_row ||
        ( cmd != "r" && cmd != "o" && cmd != "m" && cmd != "f" && !install ) || vpart < 1 ||
        vpart > static_cast<int64_t>( fp3d::max_work_vpart ) || mount_x < -fp3d::max_work_mount ||
        mount_x > fp3d::max_work_mount || mount_y < -fp3d::max_work_mount || mount_y > fp3d::max_work_mount ) {
        return false;
    }
    fp3d::vehicle_work_action a;
    a.vehicle = static_cast<uint64_t>( vehicle );
    a.part = static_cast<int>( part );
    a.vpart = static_cast<uint32_t>( vpart );
    a.mount_x = static_cast<int>( mount_x );
    a.mount_y = static_cast<int>( mount_y );
    a.cmd = install ? 'i' : cmd == "r" ? 'r' : cmd == "m" ? 'm' : cmd == "f" ? 'f' : 'o';
    Variant t;
    if( !field( d, "tag", Variant::INT, t ) ) {
        return false;
    }
    if( d.has( "tag" ) ) {
        const int64_t tag = t;
        if( tag < 1 || tag > static_cast<int64_t>( fp3d::max_item_tag ) ) {
            return false;
        }
        a.tag = static_cast<uint32_t>( tag );
    }
    return fp3d::queue_vehicle_work_action( a );
}

String CddaSim::take_query_result( int64_t id )
{
    if( id <= 0 ) {
        return String();
    }
    const std::optional<std::string> result = fp3d::take_query_result( static_cast<uint64_t>( id ) );
    return result ? to_godot( *result ) : String();
}

bool CddaSim::set_cheat( const String &name, bool on )
{
    // Hostile input: only the exact names in fp3d/cheats.h, and only while a game runs.
    if( name.length() > 32 || fp3d_session::get_state() != fp3d_session::state::running ) {
        return false;
    }
    const std::optional<fp3d::cheat> c = fp3d::cheat_from_name( to_std( name ) );
    return c && fp3d::request_cheat( *c, on );
}

void CddaSim::set_cheats_allowed( bool on )
{
    fp3d::set_cheats_allowed( on );
}

Dictionary CddaSim::get_cheats() const
{
    const fp3d::cheats_view v = fp3d::latest_cheats();
    Dictionary on;
    for( size_t i = 0; i < fp3d::cheat_count; i++ ) {
        on[String( fp3d::cheat_name( static_cast<fp3d::cheat>( i ) ) )] = ( v.on >> i & 1U ) != 0;
    }
    Dictionary d;
    d["seq"] = static_cast<int64_t>( std::min<uint64_t>( v.seq, INT64_MAX ) );
    d["kits_given"] = static_cast<int64_t>( std::min<uint64_t>( v.kits_given, INT64_MAX ) );
    d["cheats"] = on;
    d["allowed"] = fp3d::cheats_allowed();
    // The weather the sky is held at ("" = the game decides) and the wind in m/s (-1 = the game decides).
    d["weather"] = to_godot( v.weather );
    d["wind"] = v.wind < 0 ? -1.0 : v.wind * mps_per_mph;
    return d;
}

Array CddaSim::get_weather_types() const
{
    Array out;
    if( const std::shared_ptr<const fp3d::id_tables> t = fp3d::latest_id_tables() ) {
        for( const fp3d::weather_def &w : t->weathers ) {
            Dictionary d;
            d["id"] = to_godot( w.id );
            d["name"] = to_godot( w.name );
            out.push_back( d );
        }
    }
    return out;
}

bool CddaSim::give_test_kit()
{
    return fp3d_session::get_state() == fp3d_session::state::running && fp3d::request_test_kit();
}

String CddaSim::start_test_range( const String &data_dir, const String &user_dir )
{
    try {
        return to_godot( fp3d_session::start_test_range( to_std( data_dir ), to_std( user_dir ) ) );
    } catch( const std::exception &e ) {
        return to_godot( std::string( "start failed: " ) + e.what() );
    }
}

namespace
{
// The operation's id, 0 when refused (fp3d::request_range_op checks the rest; the game checks the operation).
int64_t queue_range( const fp3d::range_op &op )
{
    if( fp3d_session::get_state() != fp3d_session::state::running ) {
        return 0;
    }
    return static_cast<int64_t>( std::min<uint64_t>( fp3d::request_range_op( op ), INT64_MAX ) );
}

fp3d::ui_point range_square( const Vector3i &pos )
{
    return fp3d::ui_point{ pos.x, pos.y, pos.z };
}
} // namespace

int64_t CddaSim::range_spawn_item( int64_t itype, int64_t count, const Vector3i &pos )
{
    if( itype <= 0 || itype > UINT32_MAX ) {
        return 0;
    }
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::spawn_item;
    op.itype = static_cast<uint32_t>( itype );
    op.number = count;
    op.square = range_square( pos );
    return queue_range( op );
}

int64_t CddaSim::range_spawn_monster( const String &id, const Vector3i &pos )
{
    if( id.is_empty() || id.length() > static_cast<int64_t>( fp3d::max_monster_id ) ) {
        return 0;
    }
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::spawn_monster;
    op.monster = to_std( id );
    op.square = range_square( pos );
    return queue_range( op );
}

// The id's length and the facing's range are checked here; the sim checks both again, the id against the loaded
// vehicle prototypes and the squares the vehicle would stand on.
int64_t CddaSim::range_spawn_vehicle( const String &id, const Vector3i &pos, int64_t facing )
{
    if( id.is_empty() || id.length() > static_cast<int64_t>( fp3d::max_vehicle_proto_id ) || facing < 0 ||
        facing > 359 ) {
        return 0;
    }
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::spawn_vehicle;
    op.vehicle = to_std( id );
    op.square = range_square( pos );
    op.number = facing;
    return queue_range( op );
}

int64_t CddaSim::range_teleport( int64_t zone )
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::teleport;
    op.number = zone;
    return queue_range( op );
}

int64_t CddaSim::cheat_teleport( const Vector3i &pos )
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::point_teleport;
    op.square = range_square( pos );
    return queue_range( op );
}

int64_t CddaSim::cheat_set_weather( const String &id, double wind )
{
    // Hostile input: a short id of the characters weather ids are made of (the game looks it up among the loaded
    // types), a finite wind. Below 0 the game decides the wind; above max_cheat_wind_mps it is held at that.
    if( id.length() > static_cast<int64_t>( fp3d::max_weather_id ) || !std::isfinite( wind ) ) {
        return 0;
    }
    const std::string s = to_std( id );
    for( const char c : s ) {
        const bool ok = ( c >= 'a' && c <= 'z' ) || ( c >= 'A' && c <= 'Z' ) || ( c >= '0' && c <= '9' ) || c == '_' ||
                        c == '-';
        if( !ok ) {
            return 0;
        }
    }
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::weather;
    op.weather = s;
    op.wind = wind < 0.0 ? -1 : std::min( fp3d::max_cheat_wind, static_cast<int>( std::lround( std::min( wind,
                                          max_cheat_wind_mps ) / mps_per_mph ) ) );
    return queue_range( op );
}

int64_t CddaSim::cheat_break_grabs()
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::break_grabs;
    return queue_range( op );
}

int64_t CddaSim::range_rebuild_zone( int64_t zone )
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::rebuild_zone;
    op.number = zone;
    return queue_range( op );
}

int64_t CddaSim::range_set_time( int64_t minute )
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::time_of_day;
    op.number = minute;
    return queue_range( op );
}

int64_t CddaSim::range_advance( int64_t minutes )
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::advance;
    op.number = minutes;
    return queue_range( op );
}

int64_t CddaSim::range_set_ai_frozen( bool on )
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::ai_frozen;
    op.number = on ? 1 : 0;
    return queue_range( op );
}

int64_t CddaSim::range_heal()
{
    fp3d::range_op op;
    op.kind = fp3d::range_op_kind::heal;
    return queue_range( op );
}

Dictionary CddaSim::get_range_info() const
{
    const fp3d::range_info v = fp3d::latest_range_info();
    Array zones;
    for( const fp3d::range_zone_info &z : v.zones ) {
        Dictionary d;
        d["id"] = to_godot( z.id );
        d["name"] = to_godot( z.name );
        d["kind"] = to_godot( z.kind );
        d["built"] = z.built;
        zones.push_back( d );
    }
    Array results;
    for( const fp3d::range_op_result &r : fp3d::latest_range_results() ) {
        Dictionary d;
        d["id"] = static_cast<int64_t>( std::min<uint64_t>( r.id, INT64_MAX ) );
        d["error"] = to_godot( r.error );
        results.push_back( d );
    }
    Dictionary d;
    d["seq"] = static_cast<int64_t>( std::min<uint64_t>( v.seq, INT64_MAX ) );
    d["range"] = v.range;
    d["ai_frozen"] = v.ai_frozen;
    d["zones"] = zones;
    d["zone"] = v.zone;
    d["results"] = results;
    return d;
}

Dictionary CddaSim::get_save_status() const
{
    const fp3d::save_status s = fp3d::get_save_status();
    Dictionary d;
    d["pending"] = s.pending;
    d["done"] = static_cast<int64_t>( std::min<uint64_t>( s.done, INT64_MAX ) );
    d["ok"] = s.ok;
    return d;
}

namespace
{
Dictionary hand_dict( const fp3d::hand_view &h )
{
    Dictionary d;
    if( !h.held ) {
        return d;
    }
    d["uid"] = static_cast<int64_t>( h.uid );
    d["id"] = to_godot( h.id );
    d["name"] = to_godot( h.name );
    d["liquid"] = to_godot( h.liquid );
    d["ml"] = h.ml;
    d["capacity_ml"] = h.capacity_ml;
    return d;
}
} // namespace

Dictionary CddaSim::get_held() const
{
    const fp3d::held_view v = fp3d::latest_held();
    Dictionary d;
    d["seq"] = static_cast<int64_t>( std::min<uint64_t>( v.seq, INT64_MAX ) );
    d["turn"] = v.turn;
    d["main"] = hand_dict( v.main );
    d["off"] = hand_dict( v.off );
    d["activity"] = to_godot( v.activity );
    return d;
}
