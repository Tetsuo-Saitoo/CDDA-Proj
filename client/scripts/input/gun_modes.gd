class_name GunModes
extends RefCounted
## Mouse slice 3, part 2 (the user, 2026-12-01): each held gun's fire mode, picked without CDDA's menu. While a gun's
## button aims, the wheel (gun_mode_next / gun_mode_prev) highlights the next or previous mode of that gun (the gun
## button pressed last) and MMB (gun_mode_pick) picks it: main.gd answers CDDA's target request with SET_MODE (the
## aimed gun) or SET_MODE_OTHER (the other held gun), the mode id in `text` (contracts/ui_requests.md "Off-hand guns
## and fire modes"). A small bubble by each gun shows its mode (GunModeBubble). The snapshot's mode lists come
## cleaned (Snapshot._read_gun); the target request's fields are checked here (hostile input). CDDA decides the rest:
## an id it no longer has changes nothing and its message says so.

const HANDS: Array[String] = ["main", "off"]

var _lit := {}   # hand -> the mode id the wheel highlights for that hand's gun


static func valid_hand(v: Variant) -> bool:
	return v is String and v in HANDS


## A mode id as the bridge sends it (Snapshot.is_mode_id: the snapshot's own check).
static func valid_id(v: Variant) -> bool:
	return Snapshot.is_mode_id(v)


## A target request's held guns and their current modes: {hand: mode id}, the aimed gun's (`hand`, `gun_mode`) and
## the other one's (`other` = {hand, gun_mode}), each only when well formed (the two hands differ).
static func request_modes(req: Dictionary) -> Dictionary:
	var out := {}
	var h: Variant = req.get("hand")
	if valid_hand(h) and valid_id(req.get("gun_mode")):
		out[h] = req["gun_mode"]
	var o: Variant = req.get("other")
	if o is Dictionary and valid_hand((o as Dictionary).get("hand")) and (o as Dictionary)["hand"] != h \
			and valid_id((o as Dictionary).get("gun_mode")):
		out[(o as Dictionary)["hand"]] = (o as Dictionary)["gun_mode"]
	return out


## The hand whose gun a target request aims ("main" / "off"), "" when it names none (a turret, a throw).
static func aimed_hand(req: Dictionary) -> String:
	var h: Variant = req.get("hand")
	return h if valid_hand(h) else ""


## The name of mode `id` among `modes` ([{id, name, ...}], Snapshot), "?" when it isn't there.
static func name_of(modes: Array, id: String) -> String:
	for m: Variant in modes:
		if m is Dictionary and (m as Dictionary).get("id") == id:
			return str((m as Dictionary).get("name", "?"))
	return "?"


static func index_of(modes: Array, id: String) -> int:
	for i in modes.size():
		if modes[i] is Dictionary and (modes[i] as Dictionary).get("id") == id:
			return i
	return -1


## The bubble's text for a gun: its mode's name; while the wheel highlights another, that one too and the key that
## picks it (`pick`: gun_mode_pick's, MMB by default).
static func label(modes: Array, current: String, lit_id: String, pick := "MMB") -> String:
	var now := name_of(modes, current)
	if lit_id != "" and lit_id != current:
		return "%s  > %s (%s)" % [now, name_of(modes, lit_id), pick]
	return now


## The wheel: highlights the mode `delta` steps (wrapping) from the one highlighted, else from `current` (neither in
## the list: the first mode, or the last going back), among `hand`'s gun's `modes`; returns its id ("" with no modes,
## nothing highlighted then).
func step(hand: String, modes: Array, current: String, delta: int) -> String:
	if not valid_hand(hand) or modes.is_empty():
		_lit.erase(hand)
		return ""
	var at := index_of(modes, str(_lit.get(hand, current)))
	if at < 0:
		at = index_of(modes, current)
	var next := posmod(at + delta, modes.size()) if at >= 0 else (0 if delta > 0 else modes.size() - 1)
	var id: Variant = (modes[next] as Dictionary).get("id") if modes[next] is Dictionary else null
	if not valid_id(id):
		_lit.erase(hand)
		return ""
	_lit[hand] = id
	return id


## The mode highlighted for `hand`'s gun, "" for none.
func lit(hand: String) -> String:
	return str(_lit.get(hand, ""))


## MMB: the highlighted id for `hand`'s gun, then nothing is highlighted ("" when none was).
func take(hand: String) -> String:
	var id := lit(hand)
	_lit.erase(hand)
	return id


func clear() -> void:
	_lit.clear()
