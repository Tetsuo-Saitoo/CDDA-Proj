class_name IdTables
extends RefCounted
## What the ids in snapshots stand for (contracts/id_tables.md): terrain, furniture, trap, field and
## item definitions, read from the JSON form (the mock file, or CddaSim.get_id_tables_json() live).
##
## The input is hostile like a snapshot: every field the client reads is type-, range- and size-checked,
## and tables with any bad field are rejected whole ([member error] set, every table empty). A missing
## field takes its default; a present one must be valid (`mtype` and `vpart` may be missing: no monster names, vehicle
## parts drawn plain). Of `tables` only the lists read below are used; whoever reads more adds their checks here.
## An itype's `heal` is CDDA's heal use as HEAL_* bits (first aid; 0 for everything else); bits a newer bridge adds
## (within 16) are dropped, not failed.

const MAX_FILE_BYTES := 16 << 20          # the 0.I tables are ~2.7 MB
const MAX_ROWS := 65536                   # ter/furn/trap/field (CDDA has ~1.1k terrain)
const MAX_ITEMS := 1 << 17                # itype (~10k with core data; mods add more)
const MAX_ID := 128
const MAX_NAME := 256
const MAX_SYMBOL := 8
const MAX_COLOR := 48
const MAX_FLAGS := 256
const MAX_FLAG_LEN := 64
const MAX_GROUPS := 64
## Connect groups past this many get no bit (CDDA has ~36); they then join nothing.
const MAX_GROUP_BITS := 62
const TABLES := ["ter", "furn", "trap", "field", "itype", "mtype", "vpart"]
const MAX_POCKETS := 32               # per itype, the contract's cap
const MAX_MOD_LOCATION := 32          # a gunmod location id, bytes (gun modification; is_location)
const MAX_MOD_LOCATIONS := 16         # per gun, its mod_locations
const MAX_MOD_SLOTS := 16             # slots at one location
const POCKET_RIGID := 1               # itype pocket flags (contracts/id_tables.md)
const POCKET_WATERTIGHT := 2
const POCKET_AIRTIGHT := 4
const POCKET_HOLSTER := 8
const POCKET_OPEN := 16
const POCKET_SEALABLE := 32
const POCKET_AMMO_ONLY := 64
const POCKET_RESTRICTED := 128
const POCKET_FORBIDDEN := 256         # the player can't use it
const POCKET_FLAGS := 511
## An itype's `heal` bits (contracts/id_tables.md): what CDDA's heal use does to a body part.
const HEAL_BANDAGE := 1       # bandages a hurt part
const HEAL_DISINFECT := 2     # disinfects it
const HEAL_BLEED := 4         # stops bleeding
const HEAL_BITE := 8          # treats a bite
const HEAL_INFECTION := 16    # treats an infection
const HEAL_HP := 32           # gives hit points back
const HEAL_ALL := 63
## An itype's `main_use` (contracts/id_tables.md; click-to-use): what a hand's click on it does when not a weapon.
const MAIN_USE_NONE := 0
const MAIN_USE_CONSUME := 1   # CDDA eats, drinks or takes it
const MAIN_USE_READ := 2      # a book
const MAIN_USE_USE := 3       # one of its use actions
const MAX_USES := 32          # `uses` is capped here
## itype, explosives (user, 2026-12-28): its arming state (Def.arm), from CDDA's data in the fork.
const ARM_NONE := 0
const ARM_ARMS := 1           # a hold arms it (pulls the pin, lights the fuse)
const ARM_LIVE := 2           # armed: a click throws it
const MAX_USE_NAME := 24      # Def.use_name's length
## An itype's `phase` as CDDA has it for the type (not the item's state now: frozen water is "liquid").
const PHASES := ["solid", "liquid", "gas", "plasma"]


class Def:
	var id := ""
	var name := ""
	var symbol := ""
	var color := ""
	var looks_like := ""
	var move_cost := 0       # ter: 0 impassable; furn: a modifier, -1 impassable
	var coverage := 0
	var transparent := false
	var flags := {}          # flag name -> true (ter, furn, vpart)
	var groups := 0          # connect_groups as bits (see IdTables.group_bit)
	var connects_to := 0
	var rotates_to := 0
	var open := ""           # id of the open state (closed doors, windows)
	var close := ""          # id of the closed state
	var roof := ""           # ter: what is built on top of it
	## ter/furn: CDDA's examine action id ("fireplace", "water_source", an actor's type like "cardreader"); ""
	## when it has none, isn't sent (an older bridge) or isn't letters, digits and _.
	var examine := ""
	var category := ""       # itype
	var location := ""       # vpart: CDDA's mount location ("structure", "center", "on_roof", "under", ...); "" none
	var item := 0            # vpart: the itype index of its base item; 0 none (not sent, or not a valid itype row)
	var phase := ""          # itype: one of PHASES; "" when not sent (an older bridge), not set or unknown
	var gun_ammo := ""       # itype, guns: the first ammo type (9mm, 223, shot, arrow, ...)
	var gunmod_location := ""   # itype, gunmods: CDDA's location it goes on ("sights", "stock mount", ...); "" none
	var mod_locations: Array[Dictionary] = []   # itype, guns: [{location, slots}] (valid_mod_locations); [] none
	var weakpoints := {}     # mtype: CDDA weak point ids (head, eye, arm, leg, ...) -> true
	var gun := ""            # itype: the skill a gun uses (pistol, rifle, archery, ...), "" if not a gun
	var volume_ml := 0
	var weight_g := 0
	var size := 0           # mtype: CDDA's creature_size, 1 tiny .. 5 huge
	var species := {}       # mtype: species name -> true (HUMAN, ZOMBIE, MAMMAL, ...)
	var bodytype := ""      # mtype: CDDA's body type (human, dog, insect, ...), "" if the bridge doesn't say
	var heal := 0           # itype: CDDA's heal use as HEAL_* bits (bandages, disinfectant, ...); 0 none or not sent
	## itype, click-to-use (lead-combat): 1 for a weapon (a gun, or a CDDA weapon_category: it keeps striking); its
	## main use (MAIN_USE_*); how many CDDA use actions it has (0..MAX_USES). 0 each when not sent.
	var weapon := 0
	var main_use := 0
	var uses := 0
	## itype, click-to-use: its arming state (ARM_*), and what a click does in CDDA's words ("eat", "drink", "read",
	## "Turn on", "Pull pin"; "" when not sent or CDDA would show its menu). Fork text: clean it before showing it.
	var arm := 0
	var use_name := ""
	## itype: the type's own container pockets, the array index being the `pocket` for put/pour: each {name ("" when
	## not sent), volume_ml, max_weight_g, max_item_ml (-1 = only the volume), flags (POCKET_* bits)}. Empty when
	## the type holds nothing or the bridge doesn't send pockets. Filled while the tables load, never changed after
	## (meshing workers read Defs from other threads).
	var pockets: Array[Dictionary] = []

	func has(flag: String) -> bool:
		return flags.has(flag)


var error := ""
var generation := -1
var ter: Array[Def] = []
var furn: Array[Def] = []
var trap: Array[Def] = []
var field: Array[Def] = []
var itype: Array[Def] = []
var body_parts := PackedStringArray()   # body_part index -> id (tables.body_part), empty if missing
var move_modes := PackedStringArray()   # move_mode index -> id (tables.move_mode: walk, run, ...), empty if missing
var mtype: Array[Def] = []
var vpart: Array[Def] = []   # vehicle part types (index 0 is none)
var group_bits := {}     # connect group name -> bit index
## Some itype row has `pockets`: the bridge sends them, so a type without any holds nothing.
var has_pockets := false
## Some ter/furn row has `examine`: the bridge sends it, so "" means examining does nothing special there.
var has_examine := false
var _by_name := {}       # table -> {id -> index}
## Terrain ids built on top of a TREE (treetops) and of anything else (roofs).
var _treetops := {}
var _roofs := {}


func is_valid() -> bool:
	return error.is_empty()


static func load_file(path: String) -> IdTables:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return IdTables.new()._fail("cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())])
	if f.get_length() > MAX_FILE_BYTES:
		return IdTables.new()._fail("%s is %d bytes, cap is %d" % [path, f.get_length(), MAX_FILE_BYTES])
	return parse_text(f.get_as_text())


static func parse_text(text: String) -> IdTables:
	if text.length() > MAX_FILE_BYTES:
		return IdTables.new()._fail("id tables text is longer than %d" % MAX_FILE_BYTES)
	var json := JSON.new()
	if json.parse(text) != OK:
		return IdTables.new()._fail("JSON line %d: %s" % [json.get_error_line(), json.get_error_message()])
	return from_data(json.data)


static func from_data(data: Variant) -> IdTables:
	var t := IdTables.new()
	t._read(data)
	if not t.is_valid():
		t._clear()
	return t


## Definition by table name and index, or null.
func def_at(table: String, index: int) -> Def:
	var list: Array[Def] = _table(table)
	return list[index] if index >= 0 and index < list.size() else null


## Index of a CDDA id in a table, -1 if absent.
func index_of(table: String, id: String) -> int:
	return (_by_name.get(table, {}) as Dictionary).get(id, -1)


func def_named(table: String, id: String) -> Def:
	return def_at(table, index_of(table, id))


func group_bit(group: String) -> int:
	return 1 << group_bits[group] if group_bits.has(group) else 0


## True when the terrain id is what some TREE has on top of it.
func is_treetop(id: String) -> bool:
	return _treetops.has(id)


## True when the terrain id is a built roof: the `roof` of some indoor floor or wall, and not itself
## ground (t_soil's roof is t_dirt) or a floor (basement ceilings are floors of the level above).
func is_roof(id: String) -> bool:
	return _roofs.has(id)


func _table(table: String) -> Array[Def]:
	match table:
		"ter": return ter
		"furn": return furn
		"trap": return trap
		"field": return field
		"itype": return itype
		"mtype": return mtype
		"vpart": return vpart
	return []


func _fail(msg: String) -> IdTables:
	if error.is_empty():
		error = msg
	return self


func _clear() -> void:
	for t: String in TABLES:
		_table(t).clear()
	_by_name.clear()
	group_bits.clear()
	_treetops.clear()
	_roofs.clear()
	body_parts.clear()
	move_modes.clear()
	has_examine = false


func _read(data: Variant) -> void:
	if not data is Dictionary:
		_fail("top level is not an object")
		return
	var d: Dictionary = data
	generation = _int(d.get("generation"), 0, 0xFFFFFFFF, "generation")
	for t: String in TABLES:
		if (t == "mtype" or t == "vpart") and d.get(t) == null:
			continue   # older tables: monsters go unnamed, vehicle parts plain
		_read_table(t, d.get(t))
		if not is_valid():
			return
	_read_body_parts(d.get("tables"))
	move_modes = _id_list(d.get("tables"), "move_mode")
	_index_roofs()


func _read_body_parts(v: Variant) -> void:
	body_parts = _id_list(v, "body_part")


## tables.<name>: a list of ids; absent is fine (empty), anything else malformed fails the tables. Only while the
## tables load: meshing workers read IdTables from other threads.
func _id_list(v: Variant, name: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not v is Dictionary or not is_valid():
		return out
	var a: Variant = (v as Dictionary).get(name)
	if a == null:
		return out
	if not a is Array or (a as Array).size() > MAX_ROWS:
		_fail("tables.%s is not a list" % name)
		return out
	for i in (a as Array).size():
		out.append(_str(a[i], MAX_ID, "tables.%s[%d]" % [name, i]))
	return out


## The move_mode id at an index ("walk", "run", "crouch", "prone"; "" if unknown).
func move_mode_name(index: int) -> String:
	return move_modes[index] if index >= 0 and index < move_modes.size() else ""


## The body_part id at an index ("" if unknown).
func body_part_name(index: int) -> String:
	return body_parts[index] if index >= 0 and index < body_parts.size() else ""


func _read_table(table: String, v: Variant) -> void:
	if not v is Array:
		_fail("%s is not a list" % table)
		return
	var rows: Array = v
	var cap := MAX_ITEMS if table == "itype" else MAX_ROWS
	if rows.size() > cap:
		_fail("%s: %d rows, cap is %d" % [table, rows.size(), cap])
		return
	var list: Array[Def] = _table(table)
	var names := {}
	_by_name[table] = names
	for i in rows.size():
		var what := "%s[%d]" % [table, i]
		if not rows[i] is Dictionary:
			_fail(what + " is not an object")
			return
		var r: Dictionary = rows[i]
		var def := Def.new()
		def.id = _str(r.get("id"), MAX_ID, what + ".id")
		def.name = _str(r.get("name"), MAX_NAME, what + ".name")
		def.symbol = _str(r.get("symbol"), MAX_SYMBOL, what + ".symbol")
		def.color = _str(r.get("color"), MAX_COLOR, what + ".color")
		def.looks_like = _str(r.get("looks_like"), MAX_ID, what + ".looks_like")
		if table == "ter" or table == "furn":
			def.move_cost = _int(r.get("move_cost"), -1000, 1000, what + ".move_cost")
			def.coverage = _int(r.get("coverage"), 0, 1000, what + ".coverage")
			def.transparent = _bool(r.get("transparent"), what + ".transparent")
			def.flags = _flags(r.get("flags"), what + ".flags")
			def.groups = _groups(r.get("connect_groups"), what + ".connect_groups")
			def.connects_to = _groups(r.get("connects_to"), what + ".connects_to")
			def.rotates_to = _groups(r.get("rotates_to"), what + ".rotates_to")
			def.open = _str(r.get("open"), MAX_ID, what + ".open")
			def.close = _str(r.get("close"), MAX_ID, what + ".close")
			def.roof = _str(r.get("roof"), MAX_ID, what + ".roof")
			if r.has("examine"):
				has_examine = true
				var ex := _str(r.get("examine"), MAX_ID, what + ".examine")
				def.examine = ex if _is_word(ex) else ""
		elif table == "itype":
			def.category = _str(r.get("category"), MAX_FLAG_LEN, what + ".category")
			var phase := _str(r.get("phase"), MAX_FLAG_LEN, what + ".phase")
			def.phase = phase if phase in PHASES else ""
			if r.has("gun"):
				def.gun = _str(r.get("gun"), MAX_FLAG_LEN, what + ".gun")
			def.gun_ammo = _str(r.get("gun_ammo"), MAX_FLAG_LEN, what + ".gun_ammo")
			var gl: Variant = r.get("gunmod_location")
			if gl != null and not (gl is String and (gl as String).is_empty()):   # "": none, as when not sent
				def.gunmod_location = _location(gl, what + ".gunmod_location")
			if r.get("mod_locations") != null:
				def.mod_locations = _mod_locations(r["mod_locations"], what + ".mod_locations")
			def.volume_ml = _int(r.get("volume_ml"), 0, 1 << 40, what + ".volume_ml")
			def.weight_g = _int(r.get("weight_g"), 0, 1 << 40, what + ".weight_g")
			def.heal = _int(r.get("heal"), 0, 65535, what + ".heal") & HEAL_ALL
			def.weapon = _int(r.get("weapon"), 0, 1, what + ".weapon")
			def.main_use = _int(r.get("main_use"), MAIN_USE_NONE, MAIN_USE_USE, what + ".main_use")
			def.uses = _int(r.get("uses"), 0, MAX_USES, what + ".uses")
			def.arm = _int(r.get("arm"), ARM_NONE, ARM_LIVE, what + ".arm")
			def.use_name = _str(r.get("use_name"), MAX_USE_NAME, what + ".use_name")
			if r.has("pockets"):
				def.pockets = _pockets(r["pockets"], what + ".pockets")
				has_pockets = true
		elif table == "vpart":
			var loc := _str(r.get("location"), MAX_FLAG_LEN, what + ".location")
			def.location = loc if _is_word(loc) else ""
			def.flags = _flags(r.get("flags"), what + ".flags")
			def.item = _itype_index(r.get("item"))
		elif table == "mtype":
			def.size = _int(r.get("size"), 0, 5, what + ".size")
			def.species = _flags(r.get("species"), what + ".species")
			def.bodytype = _str(r.get("bodytype"), MAX_FLAG_LEN, what + ".bodytype")
			def.weakpoints = _flags(r.get("weakpoints"), what + ".weakpoints")
		if not is_valid():
			return
		if not def.id.is_empty():
			if names.has(def.id):
				_fail("%s: id %s appears twice" % [what, def.id])
				return
			names[def.id] = i
		list.append(def)


## An itype row (vpart.item, a part's base item): a whole number 0..itype rows - 1 (itype is read before vpart);
## anything else (missing, not a number, fractional, out of range) 0, never a failed table.
func _itype_index(v: Variant) -> int:
	if not (v is int or v is float):
		return 0
	var f := float(v)
	return int(f) if f == floorf(f) and f >= 0.0 and f < float(itype.size()) else 0


func _index_roofs() -> void:
	for def: Def in ter:
		if def.roof.is_empty():
			continue
		if def.has("TREE"):
			_treetops[def.roof] = true
		elif def.has("INDOORS") or def.has("WALL") or def.has("WINDOW") or def.has("DOOR"):
			_roofs[def.roof] = true
	for id: String in _roofs.keys():
		var r := def_named("ter", id)
		if r == null or r.has("INDOORS") or r.has("DIGGABLE") or r.has("WALL") or r.has("NO_FLOOR") \
				or r.has("GOES_DOWN") or _treetops.has(id):
			_roofs.erase(id)


## itype pockets: a list of at most MAX_POCKETS {name?, volume_ml, max_weight_g, max_item_ml?, flags}.
func _pockets(v: Variant, what: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_valid():
		return out
	if not v is Array or (v as Array).size() > MAX_POCKETS:
		_fail("%s: expected a list of at most %d" % [what, MAX_POCKETS])
		return out
	for i in (v as Array).size():
		var w := "%s[%d]" % [what, i]
		if not v[i] is Dictionary:
			_fail(w + " is not an object")
			return out
		var p: Dictionary = v[i]
		var pocket := {
			"name": _str(p.get("name"), MAX_NAME, w + ".name"),
			"volume_ml": _int(p.get("volume_ml"), 0, 1 << 40, w + ".volume_ml"),
			"max_weight_g": _int(p.get("max_weight_g"), 0, 1 << 40, w + ".max_weight_g"),
			"max_item_ml": _int(p["max_item_ml"], 0, 1 << 40, w + ".max_item_ml") if p.has("max_item_ml") else -1,
			"flags": _int(p.get("flags"), 0, POCKET_FLAGS, w + ".flags"),
		}
		if not is_valid():
			return []
		out.append(pocket)
	return out


func _int(v: Variant, lo: int, hi: int, what: String) -> int:
	if v == null or not is_valid():
		return 0
	if v is int and v >= lo and v <= hi:
		return v
	if v is float:
		var f: float = v
		if f == floorf(f) and f >= lo and f <= hi:   # false for NaN; infinities are out of range
			return int(f)
	_fail("%s: expected an integer in %d..%d" % [what, lo, hi])
	return 0


## Only ASCII letters, digits and _ (an id CDDA names an action by).
static func _is_word(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 65 and c <= 90) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


## A gunmod location id (gun modification): letters, digits, space, _ and -, 1..MAX_MOD_LOCATION bytes. The one
## check the tables, the snapshot (Snapshot.mods_from, slots_from) and GunMods use.
static func is_location(v: Variant) -> bool:
	if not v is String:
		return false
	var s: String = v
	if s.is_empty() or s.to_utf8_buffer().size() > MAX_MOD_LOCATION:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 65 and c <= 90) or (c >= 48 and c <= 57) or c == 95 or c == 32
				or c == 45):
			return false
	return true


func _location(v: Variant, what: String) -> String:
	if not is_valid():
		return ""
	if not is_location(v):
		_fail("%s: expected a gunmod location (letters, digits, space, _ and -, at most %d bytes)" % [what, MAX_MOD_LOCATION])
		return ""
	return v


## A gun's mod_locations: [[location id, slots 0..MAX_MOD_SLOTS], ...], each location once, at most MAX_MOD_LOCATIONS;
## strict like the other fields (a bad one fails the tables).
func _mod_locations(v: Variant, what: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_valid():
		return out
	if not v is Array or (v as Array).size() > MAX_MOD_LOCATIONS:
		_fail("%s: expected a list of at most %d" % [what, MAX_MOD_LOCATIONS])
		return out
	var seen := {}
	for i in (v as Array).size():
		var w := "%s[%d]" % [what, i]
		var e: Variant = v[i]
		if not e is Array or (e as Array).size() != 2 or not (e[1] is int or e[1] is float):
			_fail(w + ": expected [location, slots]")
			return []
		var loc := _location(e[0], w + "[0]")
		var n := _int(e[1], 0, MAX_MOD_SLOTS, w + "[1]")
		if not is_valid():
			return []
		if seen.has(loc):
			_fail("%s: %s appears twice" % [w, loc])
			return []
		seen[loc] = true
		out.append({"location": loc, "slots": n})
	return out


func _str(v: Variant, cap: int, what: String) -> String:
	if v == null or not is_valid():
		return ""
	if not v is String or (v as String).length() > cap:
		_fail("%s: expected a string of at most %d characters" % [what, cap])
		return ""
	return v


func _bool(v: Variant, what: String) -> bool:
	if v == null or not is_valid():
		return false
	if not v is bool:
		_fail(what + ": expected true or false")
		return false
	return v


func _flags(v: Variant, what: String) -> Dictionary:
	var out := {}
	if v == null or not is_valid():
		return out
	if not v is Array or (v as Array).size() > MAX_FLAGS:
		_fail("%s: expected a list of at most %d flags" % [what, MAX_FLAGS])
		return out
	for f: Variant in v:
		if not f is String or (f as String).length() > MAX_FLAG_LEN:
			_fail(what + ": bad flag")
			return out
		out[f] = true
	return out


func _groups(v: Variant, what: String) -> int:
	if v == null or not is_valid():
		return 0
	if not v is Array or (v as Array).size() > MAX_GROUPS:
		_fail("%s: expected a list of at most %d groups" % [what, MAX_GROUPS])
		return 0
	var bits := 0
	for g: Variant in v:
		if not g is String or (g as String).length() > MAX_FLAG_LEN:
			_fail(what + ": bad group")
			return 0
		if not group_bits.has(g) and group_bits.size() < MAX_GROUP_BITS:
			group_bits[g] = group_bits.size()
		if group_bits.has(g):
			bits |= 1 << group_bits[g]
	return bits
