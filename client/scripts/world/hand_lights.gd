class_name HandLights
extends Node3D
## A lit light in a hand (Snapshot.player_held_lights: CDDA's luminance of the item, and whether it burns), shown
## from that hand. A flashlight (an itype id with BEAM_WORD in it) is a beam (SpotLight3D) along where the hand
## points; anything else lit is a glow at the hand (OmniLight3D) that flickers when it burns (a flare, a torch).
## Visual only: CDDA's own radial light (LIGHT_x) decides what is lit and seen, and the light pass (WorldLighting)
## multiplies every pixel by its tile's light and vis afterwards, so where CDDA sees nothing the beam lights
## nothing. A beam or glow never reaches farther than CDDA's light of the same luminance (LightMap.light_range).
## At most one beam casts shadows, the main hand's first (`shadows`, WorldLighting's budget: none in VR while
## vr_shadow_lamps is 0); glows never do.
## Where each hand is: main.gd calls place(hand, xf) every frame (first person: the viewmodel; VR: the
## controller; other views: the body's hand, body_hand), null when that view shows no hand. top_level: the
## transforms given are global.

const BEAM_WORD := "flashlight"   # flashlight_on, heavy_flashlight_on, diving_flashlight_*_on, phone flashlights
const BEAM_ANGLE := 22.0          # the cone's half angle (degrees)
const BEAM_FALLOFF := 0.6         # distance falloff (Godot's attenuation; 1 = inverse square): a beam carries
const GLOW_FALLOFF := 1.0
const BEAM_COLOR := Color(1.0, 0.96, 0.86)
const GLOW_COLOR := Color(1.0, 0.86, 0.62)
const FLAME_COLOR := Color(1.0, 0.5, 0.32)   # a burning flare's red-orange
const FLICKER := 0.35             # a flame's energy wanders down by up to this share
const BODY_TILT := 0.2            # other views: the beam leaves the body's hand this far below level (radians)
const BEAM_FORWARD := 0.12        # the beam starts this far ahead of the hand (m), at the torch's head, so the
                                  # hand (its box, the VR hand model) doesn't shadow its own beam

var shadows := 1:
	set(v):
		shadows = clampi(v, 0, 1)
		_apply()
var enabled := true:
	set(v):
		enabled = v
		_apply()
var _beams: Array[SpotLight3D] = []
var _glows: Array[OmniLight3D] = []
var _plan: Array[Dictionary] = [{}, {}]   # by hand: {} none, else plan_of's entry
var _placed: Array[bool] = [false, false]
var _t := 0.0


func _init() -> void:
	name = "HandLights"
	top_level = true
	for h in 2:
		var b := SpotLight3D.new()
		b.name = "beam_%d" % h
		b.spot_angle = BEAM_ANGLE
		b.spot_angle_attenuation = 1.6
		b.spot_attenuation = BEAM_FALLOFF
		b.light_color = BEAM_COLOR
		b.light_specular = 0.3
		b.visible = false
		add_child(b)
		_beams.append(b)
		var g := OmniLight3D.new()
		g.name = "glow_%d" % h
		g.omni_attenuation = GLOW_FALLOFF
		g.light_specular = 0.25
		g.shadow_enabled = false
		g.visible = false
		add_child(g)
		_glows.append(g)


## What each hand shows for this snapshot, [main, off]: {} for nothing, else {kind ("beam" / "glow"), type (itype
## index), luminance, flame, range (m), energy}. Pure; thread-safe.
static func plan_of(snap: Snapshot, tables: IdTables) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{}, {}]
	if snap == null:
		return out
	for e: Dictionary in snap.player_held_lights:
		var hand: int = e["hand"]
		var type := held_type(snap, hand)
		if type <= 0:
			continue   # light from an empty hand: the snapshot disagrees with itself, show nothing
		var d: IdTables.Def = tables.def_at("itype", type) if tables != null else null
		var beam: bool = d != null and not e["flame"] and d.id.contains(BEAM_WORD)
		var lum := float(e["luminance"])
		out[hand] = {"kind": "beam" if beam else "glow", "type": type, "luminance": e["luminance"],
				"flame": e["flame"], "range": LightMap.light_range(lum),
				"energy": beam_energy(lum) if beam else LightMap.light_energy(lum)}
	return out


## The itype index in a hand (Snapshot.HAND_*): the carried item flagged so, else (main hand) player_wielded; 0 none.
static func held_type(snap: Snapshot, hand: int) -> int:
	var flag := Snapshot.CARRIED_WIELDED if hand == Snapshot.HAND_MAIN else Snapshot.CARRIED_OFFHAND
	for k in range(0, snap.carried.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if (snap.carried[k + 4] & flag) != 0:
			return int(snap.carried[k + 1])
	return snap.player_wielded if hand == Snapshot.HAND_MAIN else 0


## A beam's brightness for CDDA luminance: a phone's (8) faint, a flashlight's (300) bright, a heavy one's (650) more.
static func beam_energy(luminance: float) -> float:
	return clampf(sqrt(maxf(luminance, 0.0) / LightMap.LIGHT_LOW) / 1.5, 0.5, 8.0)


## A flame's energy share at time t (seconds): 1 - FLICKER .. 1, wandering several times a second.
static func flicker_at(t: float) -> float:
	var n := 0.5 * sin(t * 11.0) + 0.3 * sin(t * 17.3 + 1.3) + 0.2 * sin(t * 5.1 + 2.1)   # -1..1
	return 1.0 - FLICKER * (0.5 + 0.5 * n)


## The body's hand (other views): at the centre of that hand's box, facing the body's way, BODY_TILT down. Main hand: the
## right one, the left for a left-hander. null when the body has no such hand.
static func body_hand(body: PlayerBody, hand: int, left_handed: bool) -> Variant:
	if body == null or not body.is_inside_tree():
		return null
	var part := "hand_r" if (hand == Snapshot.HAND_MAIN) != left_handed else "hand_l"
	var n := body.get_node_or_null(part) as Node3D
	if n == null:
		return null
	var box := n.get_child(0) as Node3D if n.get_child_count() > 0 else null   # the hand's box, at its centre
	var at := box.global_position if box != null else n.global_transform * (PlayerBody.PARTS[part][0] as Vector3)
	var b := body.global_basis.orthonormalized() * Basis(Vector3.RIGHT, -BODY_TILT)
	return Transform3D(b, at)


## Shows what plan_of gave (a new snapshot).
func show_plan(plan: Array[Dictionary]) -> void:
	for h in 2:
		_plan[h] = plan[h] if h < plan.size() and plan[h] is Dictionary else {}
	_apply()


## Where hand `hand` (Snapshot.HAND_*) is now, global, its -Z the way it points; null: not shown in this view.
func place(hand: int, xf: Variant) -> void:
	if hand < 0 or hand > 1:
		return
	var ok := xf is Transform3D and (xf as Transform3D).is_finite()
	if ok:
		var t: Transform3D = xf
		var b := t.basis.orthonormalized()
		var at := t.origin - b.z * BEAM_FORWARD
		_beams[hand].transform = Transform3D(b, at)   # top_level at the origin: these are global
		_glows[hand].transform = Transform3D(b, t.origin)
	if ok != _placed[hand]:
		_placed[hand] = ok
		_apply()


## The light hand `hand` shows now (tests): the beam or glow when visible, else null.
func shown(hand: int) -> Light3D:
	if _beams[hand].visible:
		return _beams[hand]
	return _glows[hand] if _glows[hand].visible else null


func _process(delta: float) -> void:
	_t = fmod(_t + clampf(delta, 0.0, 1.0), 3600.0)
	for h in 2:
		var p := _plan[h]
		if _glows[h].visible and p.get("flame", false):
			_glows[h].light_energy = float(p["energy"]) * flicker_at(_t + h * 7.0)


func _apply() -> void:
	var shadow_left := shadows
	for h in 2:
		var p := _plan[h]
		var on := enabled and _placed[h] and not p.is_empty()
		var beam: bool = on and p["kind"] == "beam"
		var glow: bool = on and p["kind"] == "glow"
		_beams[h].visible = beam
		_glows[h].visible = glow
		if beam:
			_beams[h].spot_range = p["range"]
			_beams[h].light_energy = p["energy"]
			_beams[h].shadow_enabled = shadow_left > 0
			shadow_left = maxi(shadow_left - 1, 0)
		else:
			_beams[h].shadow_enabled = false
		if glow:
			_glows[h].omni_range = p["range"]
			_glows[h].light_energy = float(p["energy"]) * (flicker_at(_t + h * 7.0) if p["flame"] else 1.0)
			_glows[h].light_color = FLAME_COLOR if p["flame"] else GLOW_COLOR
