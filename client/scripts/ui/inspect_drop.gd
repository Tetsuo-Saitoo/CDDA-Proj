extends "res://scripts/ui/inspect_select.gd"
## Part of InspectView (inspect_view.gd): drag and drop (InspectSlot hands over), the bar's actions and moving
## several items one after another (a batch), Hold in left / right hand, fitting and taking off gun mods (F1),
## and CDDA's refusals (on the status line, under a hand, counted in a batch).


# --- drag and drop (InspectSlot hands over) ---


## What dragging a row carries, null when it can't be dragged (in flight).
func drag_data(row: Dictionary) -> Variant:
	_click_uid = -1   # a drag, not a click
	var it: Variant = row.get("item")
	if not it is ItemRef or row.get("pending", false) or actions == null or actions.pending((it as ItemRef).uid) != "":
		return null
	var uid := (it as ItemRef).uid
	var data := {"inspect_uid": uid, "type": (it as ItemRef).type}
	if selection.has(uid) and selection.size() > 1:   # the whole selection, in listing order
		var many := []
		for u: int in _ordered_selection():
			if many.size() < MAX_BATCH:
				many.append([u, selection[u]])
		data["inspect_many"] = many
	return data


## The little label that follows the mouse while dragging.
func drag_preview(row: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style(Color(0.15, 0.15, 0.2, 0.9), 4))
	var n := mini(selection.size(), MAX_BATCH) if selection.has(row.get("uid", -1)) else 1
	p.add_child(_label(str(row.get("name", "")) if n <= 1 else "%d items" % n, Color.WHITE))
	return p


func can_drop(data: Variant, target: Dictionary) -> bool:
	var many := _many(data)
	if many.is_empty():
		return plan(data, target)["do"] != "none"
	for d: Dictionary in many:
		if plan(d, target, false)["do"] != "none":
			return true
	return false


## Does the drop: returns the action started ("put", "drop", "take" or ""), as Hands.move / take; "batch" when
## several items start moving (move_many).
func drop(data: Variant, target: Dictionary) -> String:
	var many := _many(data)
	if not many.is_empty():
		return move_many(many, target)
	return _drop_one(data, target)


## What the bar's buttons do with the selection: "drop" (on your square), "into" (`arg`: a worn container's column
## id), "unload" (each into the inventory), "stop" (a running batch), "clear" (the selection). Returns "batch" when
## items start going, "stopped", "cleared" or "".
func act(what: String, arg := "") -> String:
	match what:
		"stop":
			stop_batch()
			return "stopped"
		"clear":
			clear_selection()
			return "cleared"
	var list := []
	for u: int in _ordered_selection():
		if list.size() < MAX_BATCH:
			list.append({"inspect_uid": u, "type": selection[u]})
	match what:
		"drop":
			return move_many(list, {"kind": "column", "column": "nearby"})
		"into":
			if InventoryModel.find_column(cols, arg).get("kind") != "worn":
				return ""
			return move_many(list, {"kind": "column", "column": arg})
		"unload":
			return move_many(list, {}, "unload")
	return ""


## Moves the items in `list` ({inspect_uid, type} each) to `target` one after another (see the top); op "unload"
## unloads each into the inventory instead. Replaces a batch still running. A batch stops when you move away
## (the square it started from), when the game stops running (on_game_state) and on stop_batch. Returns "batch"
## when started, "" when there is nothing to do.
func move_many(list: Array, target: Dictionary, op := "move") -> String:
	stop_batch()
	target = _pinned(target)
	var on_list := {}
	for d: Dictionary in list:
		on_list[d["inspect_uid"]] = true
	for d: Dictionary in list:   # what is inside an item moved goes along (an unload empties each one)
		if _batch.size() < MAX_BATCH and (op == "unload" or not _inside_listed(d["inspect_uid"], on_list)):
			_batch.append(d)
	_batch_op = op
	_batch_target = target.duplicate()
	_batch_at = hands.reach_square() if hands != null else null
	_batch_total = _batch.size()
	_batch_bad = 0
	_batch_why = ""
	_say("")
	if _batch_total == 0:
		return ""
	_run_batch()   # may finish at once (a backend that answers inside the call)
	return "batch"


## Items of the running batch not moved yet (the one moving now included); 0 when none runs.
func batch_left() -> int:
	return _batch.size() + (1 if _batch_now >= 0 else 0)


## Stops a running batch: the item moving now finishes, the rest stay where they are.
func stop_batch() -> void:
	_batch.clear()
	_batch_now = -1
	_batch_total = 0
	_update_head()


## LiveSession.state_changed: a batch never outlives its game (quit, death, another game).
func on_game_state(s: String) -> void:
	if s != "running" and _batch_total > 0:
		stop_batch()
		_say("Stopped: the game isn't running.")


## A drop on the nearby column means the square in reach now: the batch keeps that square, not wherever you are
## when its last item goes.
func _pinned(target: Dictionary) -> Dictionary:
	if str(target.get("kind", "")) != "column":
		return target
	var col := InventoryModel.find_column(cols, str(target.get("column", "")))
	var sq: Variant = hands.reach_square() if hands != null else null   # the nearby column's own square, as of now
	if col.get("kind") != "nearby" or not sq is Vector3i:
		return target
	return {"kind": "group", "column": col["id"], "key": sq}


## Moves one item (`data` as drag_data gives it); `one` false: an item of a batch (no fitting: one mod at a time).
func _drop_one(data: Variant, target: Dictionary, one := true) -> String:
	var p := plan(data, target, one)
	var it: ItemRef = p.get("item")
	match p["do"]:
		"fit":
			return fit(it, p["gun"])
		"move":
			_say("")
			_hold_for.erase(it.uid)
			var op := hands.move(HAND, it, p["drop"])
			if op == "" and status == "":
				_say(CANT)
			_redraw()
			return op
		"take":
			_say("")
			_to_hand(p["hand"], it.uid)
			var ok := hands.take(HAND, _target(it), p["hand"])
			if not ok and status == "":
				_say(CANT_TAKE)
			if not ok:
				_hand_why[p["hand"]] = status
			_redraw()
			return "take" if ok else ""
		"hold":
			_say("")
			_to_hand(p["hand"], it.uid)
			var held := hands.hold(HAND, it, p["hand"])
			if not held and status == "":
				_say(CANT)
			if not held:
				_hand_why[p["hand"]] = status
			_redraw()
			return "hold" if held else ""
	return ""


## F1: fits carried gunmod `it` onto the wielded gun `gun` (a drop on the gun's row): ItemActions.mod_add, CDDA's
## install (its questions as prompts, its odds and time). A "no" CDDA already gave (wielded_gun `fits`) is said here
## instead. "mod_add" when sent.
func fit(it: ItemRef, gun: ItemRef) -> String:
	var tables: IdTables = hands.world.tables if hands != null else null
	var snap: Snapshot = hands.world.snapshot if hands != null else null
	if it == null or gun == null or actions == null or tables == null:
		return ""
	var why := GunModFit.refusal(snap, it.uid, InventoryModel.clean(gun.display_name(tables)))
	if why != "":
		_say(why)
		return ""
	if not actions.mod_add(it, gun):
		_say(CANT_FIT)
		return ""
	_say(GunModFit.fitting_line(snap, it.uid, InventoryModel.clean(it.display_name(tables))))
	_redraw()
	return "mod_add"


## F1: takes the mod of row `uid` off the wielded gun (its "Take off" button or menu): ItemActions.mod_remove;
## CDDA's removal and time, the mod into the pack, else onto the ground. "mod_remove" when sent.
func take_off(uid: int) -> String:
	var r: Dictionary = _rows_by_uid.get(uid, {})
	var m: Variant = r.get("mod")
	var gun: Variant = (_rows_by_uid.get(r.get("mod_of", -1), {}) as Dictionary).get("item")
	if not m is Dictionary or not gun is ItemRef or actions == null:
		return ""
	if int((m as Dictionary).get("flags", 0)) & GunModFit.IRREMOVABLE:
		_say("The %s can't be taken off." % r["name"])
		return ""
	if not actions.mod_remove(uid, int(m["type"]), gun):
		_say(CANT_TAKE_OFF)
		return ""
	_say("Taking off the %s." % r["name"])
	_redraw()
	return "mod_remove"


func _on_refused(hand: String, target_: Dictionary, reason: String) -> void:
	if hand == HAND:
		var why := InventoryModel.clean(reason, MAX_STATUS)
		_say(why)
		var about: Variant = target_.get("item")
		if about is ItemRef and _hold_for.has((about as ItemRef).uid):   # a hold or take: under that hand too
			_hand_why[_hold_for[(about as ItemRef).uid]] = why
			_hold_for.erase((about as ItemRef).uid)
		var it: Variant = target_.get("item")
		if _batch_now >= 0 and it is ItemRef and (it as ItemRef).uid == _batch_now and not _batch_failed:
			_batch_failed = true
			_batch_bad += 1
			_batch_why = why
		_redraw()


## ItemActions refused an action the view sent without Hands (a batch's unload): the reason, counted. A gun mod's
## fit or take-off (F1): its reason on the status line.
func _on_action_refused(item: ItemRef, op: String, reason: String) -> void:
	if op in ["mod_add", "mod_remove"]:
		if visible:
			_say(InventoryModel.clean(reason, MAX_STATUS))
			_redraw()
		return
	if op != "unload" or _batch_op != "unload" or item == null or item.uid != _batch_now:
		return
	var why := InventoryModel.clean(reason, MAX_STATUS)
	_say(why)
	if not _batch_failed:
		_batch_failed = true
		_batch_bad += 1
		_batch_why = why
	_redraw()


## Unloads one item of a batch (`d`: {inspect_uid, type}) into the inventory. Returns "unload" when sent.
func _unload_one(d: Dictionary) -> String:
	_say("")
	var it := _dragged(d)
	if it == null or not actions.unload(it, "pack"):
		return ""
	return "unload"


## The items of a drag of several (drag_data's `inspect_many`) as {inspect_uid, type} each; [] for one item, or
## when it is malformed or too long.
static func _many(data: Variant) -> Array:
	if not data is Dictionary:
		return []
	var m: Variant = (data as Dictionary).get("inspect_many")
	if not m is Array or (m as Array).size() > MAX_BATCH:
		return []
	var out := []
	for e: Variant in m:
		if not (e is Array and (e as Array).size() == 2 and e[0] is int and e[1] is int):
			return []
		out.append({"inspect_uid": e[0], "type": e[1]})
	return out


## Sends the batch's next item once the one before has landed or was refused; called each frame while one runs.
func _run_batch() -> void:
	if hands == null or actions == null:
		stop_batch()
		return
	var at: Variant = hands.reach_square()
	if not (at is Vector3i and _batch_at is Vector3i and at == _batch_at):
		stop_batch()
		_say("Stopped: you moved away. The rest stay where they are.")
		return
	while _batch_now >= 0 or not _batch.is_empty():
		if _batch_now >= 0:
			if hands.busy(_batch_now):
				if Time.get_ticks_msec() - _batch_since < BATCH_STEP_MS:
					return
				if not _batch_failed:   # never answered (the game was left?): go on without it
					_batch_bad += 1
					_batch_why = "No answer for an item."
			_batch_now = -1
		if _batch.is_empty():
			break
		var d: Dictionary = _batch.pop_front()
		if _dirty or not visible:   # the moves before changed the rows
			_fresh_cols()
		_batch_now = d["inspect_uid"]
		_batch_since = Time.get_ticks_msec()
		_batch_failed = false
		var op := _unload_one(d) if _batch_op == "unload" else _drop_one(d, _batch_target, false)
		if op == "" and not _batch_failed:
			_batch_failed = true
			_batch_bad += 1
			_batch_why = status if status != "" else CANT   # nothing to do there (already in it)
		_update_head()
	if _batch_bad > 0:
		_say(InventoryModel.clean("%d of %d done. %s" % [_batch_total - _batch_bad, _batch_total, _batch_why],
				MAX_STATUS))
	_batch_total = 0
	_update_head()


## Hold in left / right hand: the one selected item into that hand, as a drop on it (CDDA's rules; a refusal shows
## under the hand). The action started ("hold", "take") or "".
func hold_in(side: String) -> String:
	if not _can_hold(side):
		return ""
	var uid: int = selection.keys()[0]
	return _drop_one({"inspect_uid": uid, "type": selection[uid]}, _hand_target(side))


## A hold or take of item `uid` into `hand` starts: that hand's old refusal goes; CDDA's refusal of this one (it
## comes later, by the item) is shown there.
func _to_hand(hand: String, uid: int) -> void:
	if _hold_for.size() >= MAX_HOLDS_SENT and not _hold_for.has(uid):
		_hold_for.clear()   # answers that never came (CDDA answers each, so not in play)
	_hold_for[uid] = hand
	_hand_why.erase(hand)
