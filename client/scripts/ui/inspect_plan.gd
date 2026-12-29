extends "res://scripts/ui/inspect_base.gd"
## Part of InspectView (inspect_view.gd): the columns from the newest snapshot (the wielded gun's mods as rows
## under it) and what a drop would do (plan): the item a drag carries, the gun a row stands for, the free hand,
## the hand targets of Hold in left / right hand, and whether an item goes along inside another one.


## What a drop of `data` on `target` would do: {do: "move" (drop: for Hands.move) | "take" (hand: a lying item) |
## "hold" (hand: a carried one into CDDA's main or off hand, Hands.hold; worn ones have no rows) | "none",
## item: ItemRef}. Onto the Hands column itself: the free hand (_free_hand); already in that hand: none. The
## off-hand item onto its own pocket is a put: CDDA takes it out of the hand (it lies in that pocket all along).
## F1: a carried gunmod onto the wielded gun's row (or one of its mods' rows): {do: "fit", item, gun} (`one` only:
## not in a drag of several; never a put into the gun's pockets).
func plan(data: Variant, target: Dictionary, one := true) -> Dictionary:
	var none := {"do": "none"}
	var it := _dragged(data)
	var col := InventoryModel.find_column(cols, str(target.get("column", "")))
	if it == null or col.is_empty():
		return none
	var kind: String = str(target.get("kind", ""))
	var key: Variant = target.get("key")
	if kind == "row":   # onto a container row: into it; anything else goes on to the column around it
		var r: Variant = target.get("row")
		var gun := _gun_of_row(r)
		if gun != null and it.carried and GunModFit.is_gunmod(it, hands.world.tables):
			return {"do": "fit", "item": it, "gun": gun} if one and gun.uid != it.uid else none
		var c: Variant = r.get("item") if r is Dictionary else null
		if c is ItemRef and r.get("is_container", false) and not r.get("pending", false) and (c as ItemRef).uid != it.uid:
			return {"do": "move", "item": it, "drop": {"kind": "container", "container": c}}
		return none
	if kind != "column" and kind != "group":
		return none
	match col["kind"]:
		"hands":
			var hand: String = key if kind == "group" and key is String and key in ["main", "off"] else _free_hand()
			if not it.carried:
				return {"do": "take", "item": it, "hand": hand}
			if kind != "group" and (it.is_wielded() or it.is_off_hand()):
				return none   # in a hand already: onto the column means nothing new
			if it.flags & (Snapshot.CARRIED_WIELDED if hand == "main" else Snapshot.CARRIED_OFFHAND):
				return none
			return {"do": "hold", "item": it, "hand": hand}
		"worn":
			var c: ItemRef = col["container"]
			var pocket: int = key if kind == "group" and key is int and key >= 0 else -1
			if c == null or c.uid == it.uid or (it.carried and it.parent == c.uid and (pocket < 0 or pocket == it.pocket)
					and not it.is_off_hand()):
				return none
			var d := {"kind": "container", "container": c}
			if pocket >= 0:
				d["pocket"] = pocket
			return {"do": "move", "item": it, "drop": d}
		"nearby":
			var sq: Variant = key if kind == "group" and key is Vector3i else col["square"]
			if not sq is Vector3i or (not it.carried and it.square == sq):
				return none
			return {"do": "move", "item": it, "drop": {"kind": "surface", "square": sq, "spot": Vector2(-1, -1)}}
	return none


# --- inside ---


## The item a drag carries, from the rows shown now; null when it is malformed, gone or in flight.
func _dragged(data: Variant) -> ItemRef:
	if not data is Dictionary or actions == null or hands == null:
		return null
	var u: Variant = (data as Dictionary).get("inspect_uid")
	var t: Variant = (data as Dictionary).get("type")
	if not u is int or not t is int:
		return null
	var row: Dictionary = _rows_by_uid.get(u, {})
	var it: ItemRef = row.get("item")
	if it == null or it.type != t or actions.pending(it.uid) != "":
		return null
	return it


## F1: the wielded gun a row stands for (its own row, or one of its mods' rows); null for any other row.
func _gun_of_row(r: Variant) -> ItemRef:
	if not r is Dictionary or hands == null:
		return null
	var it: Variant = (r as Dictionary).get("item")
	if r.has("mod_of"):
		it = (_rows_by_uid.get(r["mod_of"], {}) as Dictionary).get("item")
	if not it is ItemRef or not GunModFit.is_wielded_gun(it, hands.world.snapshot) or r.get("pending", false):
		return null
	return it


## "main" unless the main hand holds something and the off hand doesn't (CDDA refuses a full hand itself).
func _free_hand() -> String:
	var main := false
	var off := false
	for r in hands.picker.carried():
		main = main or r.is_wielded()
		off = off or r.is_off_hand()
	return "off" if main and not off else "main"


## A Hands target for item `it` (Hands.take).
func _target(it: ItemRef) -> Dictionary:
	return {"kind": "item", "node": null, "item": it, "square": it.square, "point": it.point, "dist": 0.0,
			"name": InventoryModel.clean(it.display_name(hands.world.tables))}


## `cols` from the newest snapshot, and the rows by uid.
func _fresh_cols() -> void:
	cols = []   # new ones: _view_changed keeps the old ones when nothing shown changed
	_rows_by_uid = {}
	if hands != null:
		cols = InventoryModel.columns(hands.picker, hands.world.tables, actions)
		_add_mod_rows()
	for col in cols:
		for g: Dictionary in col["groups"]:
			for r: Dictionary in g["rows"]:
				_rows_by_uid[r["uid"]] = r


## Whether the newest snapshot changes what the view shows: `cols` afresh, compared with what the last rebuild drew.
## When it doesn't, `cols` stay the ones the rows on screen were built from.
func _view_changed() -> bool:
	var old_cols := cols
	var old_rows := _rows_by_uid
	_fresh_cols()
	if _view_key() != _shown_key:
		return true
	cols = old_cols
	_rows_by_uid = old_rows
	return false


## What a rebuild draws from: `cols` (items as plain values), each listed row's tile and glow, and which hand the
## strip shows on the left. Two equal keys draw the same rows.
func _view_key() -> Array:
	var looks := {}
	for uid: int in _rows_by_uid:
		looks[uid] = [is_active(uid), tile_of(uid)]
	return [bool(main_on_left.call()) if main_on_left.is_valid() else false, _plain(cols), looks, offhand_blocked(),
			hand_tip("main"), hand_tip("off")]


## `hand`'s tip from tip_of ("main" / "off"), cleaned for a tooltip (one line, HandTip.MAX_CHARS); "" none.
func hand_tip(hand: String) -> String:
	var v: Variant = tip_of.call(hand) if tip_of.is_valid() else ""
	return InventoryModel.clean(v, 40) if v is String else ""


## `v` with every item (ItemRef) as an array of its fields, so two snapshots' rows compare by value.
static func _plain(v: Variant) -> Variant:
	if v is ItemRef:
		var r := v as ItemRef
		return [r.uid, r.type, r.square, r.carried, r.flags, r.parent, r.cargo, r.pocket, r.spot, r.point, r.size_m]
	if v is Dictionary:
		var d := {}
		for k: Variant in v:
			d[k] = _plain(v[k])
		return d
	if v is Array:
		var a := []
		for e: Variant in v:
			a.append(_plain(e))
		return a
	return v


## F1: the wielded gun's installed mods as rows under it (after what is inside it) in the hands column
## (InventoryModel.mod_rows; a uid already listed is left out).
func _add_mod_rows() -> void:
	var col := InventoryModel.find_column(cols, "hands")
	var listed := {}
	for g: Dictionary in col.get("groups", []):
		for r: Dictionary in g["rows"]:
			listed[r["uid"]] = true
	for g: Dictionary in col.get("groups", []):
		var rows: Array = g["rows"]
		for i in rows.size():
			var mods := InventoryModel.mod_rows(hands.world.snapshot, (rows[i] as Dictionary).get("item"),
					hands.world.tables, actions)
			if mods.is_empty():
				continue
			var at := i + 1
			while at < rows.size() and int(rows[at]["depth"]) > int(rows[i]["depth"]):
				at += 1
			for m: Dictionary in mods:
				if not listed.has(m["uid"]):
					listed[m["uid"]] = true
					rows.insert(at, m)
					at += 1
					col["rows"] = int(col["rows"]) + 1
			return   # one wielded gun


## Item `uid` is carried inside an item in `on_list` (at any depth): it goes along with that one.
func _inside_listed(uid: int, on_list: Dictionary) -> bool:
	if hands == null:
		return false
	var r := hands.picker.by_uid(uid)
	for i in InventoryModel.MAX_DEPTH + 1:
		if r == null or not r.carried or r.parent <= 0:
			return false
		if on_list.has(r.parent):
			return true
		r = hands.picker.by_uid(r.parent)
	return false


## Can the one selected item go into the hand on `side` (Hold in left / right hand)? Not when that hand holds it.
func _can_hold(side: String) -> bool:
	if selection.size() != 1 or hands == null:
		return false
	var uid: int = selection.keys()[0]
	return plan({"inspect_uid": uid, "type": selection[uid]}, _hand_target(side))["do"] in ["hold", "take"]


## The Hands group of the hand on `side` ("left" / "right").
func _hand_target(side: String) -> Dictionary:
	var left_main := bool(main_on_left.call()) if main_on_left.is_valid() else false
	return {"kind": "group", "column": "hands", "key": HudSettings.hand_for(side, left_main)}
