extends "res://scripts/ui/inspect_plan.gd"
## Part of InspectView (inspect_view.gd): selecting several rows (click, Ctrl / Shift+click, the [ ] boxes, a box
## from empty space, Ctrl+A), the right-click menu of the selection bar's actions, the heading that counts them,
## and a hotbar key putting the one selected item's type in its slot.


# --- selecting several ---


## A mouse event on item row `r` (InspectSlot). A left press: Ctrl+click adds or removes the row, Shift+click selects
## the rows of its column from the last clicked one, a click selects only it; on a row already selected that waits
## for the button to come up without a drag (dragging takes the selection along). A right press opens the menu of
## what to do with the selection (the row alone when it wasn't selected).
func row_input(r: Dictionary, event: InputEvent, from: Control = null) -> void:
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		_row_press = true   # (only the left button: a wheel turn here never reaches the view to clear it)
	var uid: int = r.get("uid", -1)
	if r.has("mod_of"):   # F1: a gun mod's row: its right-click menu is "Take off" (no selecting)
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			var ms: InspectSlot = _row_slots.get(uid)
			_popup_menu([_mod_buttons[uid]] if _mod_buttons.has(uid) else [],
					ms.get_screen_transform() * mb.position if ms != null and ms.is_inside_tree() else mb.global_position)
		return
	if not _row_col.has(uid):
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			if not selection.has(uid):
				select_only(uid)
			var s: Control = from if from != null else _row_slots.get(uid)
			show_menu(s.get_screen_transform() * mb.position if s != null and s.is_inside_tree() else mb.global_position)
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if not mb.pressed:
		if uid == _click_uid:
			select_only(uid)
		_click_uid = -1
		return
	_click_uid = -1
	if mb.ctrl_pressed or mb.meta_pressed:
		set_selected(uid, not selection.has(uid))
		_anchor = uid
	elif mb.shift_pressed and _anchor >= 0:
		select_run(_anchor, uid)
	elif selection.has(uid):
		_click_uid = uid
		_anchor = uid
	else:
		select_only(uid)


## A mouse event on row `uid`'s [ ] box (`box`): a left press ticks or unticks it, and until the button comes up the
## rows a drag passes are set the same way (paint_at).
func tick_input(event: InputEvent, uid: int, box: Control = null) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		_paint = false
		if mb.pressed and _row_col.has(uid):
			set_selected(uid, not selection.has(uid))
			_paint_on = selection.has(uid)
			_paint = true
			_paint_uid = uid
			_anchor = uid
		return
	var mm := event as InputEventMouseMotion
	if mm != null and _paint:
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_paint = false
		elif box != null and box.is_inside_tree():
			paint_at(box.get_global_transform() * mm.position)


## A [ ] box drag is at `point` (global canvas position): the row there, and in the same column the rows between it
## and the last one passed, are set as the press set its row.
func paint_at(point: Vector2) -> void:
	if not _paint:
		return
	for uid: int in _row_slots:
		var s: InspectSlot = _row_slots[uid]
		var sc: Control = _row_scroll.get(uid)
		if uid != _paint_uid and s.is_visible_in_tree() and s.get_global_rect().has_point(point) and sc != null 				and sc.get_global_rect().has_point(point):   # not a row scrolled out of sight under the title or bar
			if _row_col.get(uid) == _row_col.get(_paint_uid):
				_put_run(_paint_uid, uid, _paint_on)
			else:
				_put(uid, _paint_on)
			_paint_uid = uid
			_show_selection()
			return


## A mouse event that reached the view itself: every one does (the slots pass them on), after the row it was on
## handled it. A left press on empty space starts a box select; moving draws it; letting go ends it.
func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null:
		var on_row := _row_press
		_row_press = false
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			marquee_end()
		elif not on_row:
			marquee_begin(get_global_transform() * mb.position, mb.ctrl_pressed or mb.meta_pressed)
		return
	var mm := event as InputEventMouseMotion
	if mm != null and _marquee:
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			marquee_end()   # the button came up outside the view
		else:
			marquee_to(get_global_transform() * mm.position)


## A box select starts at `point` (global canvas position), from empty space. `add` (Ctrl): what is selected stays.
func marquee_begin(point: Vector2, add := false) -> void:
	_marquee = true
	_marquee_from = point
	_marquee_add = add
	_marquee_moved = false
	_marquee_base = selection.duplicate() if add else {}


## The box now reaches `point`: the rows it touches (the part of each in sight in its column) are the selection,
## with what was kept at the start. Nothing until it has moved MARQUEE_MIN_PX.
func marquee_to(point: Vector2) -> void:
	if not _marquee or not point.is_finite():
		return
	var box := Rect2(_marquee_from, point - _marquee_from).abs()
	if not _marquee_moved and maxf(box.size.x, box.size.y) < MARQUEE_MIN_PX:
		return
	_marquee_moved = true
	selection = _marquee_base.duplicate()
	for col_id: String in _col_uids:
		for uid: int in _col_uids[col_id]:   # listing order: the cap keeps the first ones
			var s: InspectSlot = _row_slots.get(uid)
			var sc: Control = _row_scroll.get(uid)
			if s == null or sc == null or not s.is_visible_in_tree():
				continue
			var seen := s.get_global_rect().intersection(sc.get_global_rect())
			if seen.has_area() and seen.intersects(box):
				_put(uid, true)
	_show_selection()
	var inv := get_global_transform().affine_inverse()
	_marquee_box.position = inv * box.position
	_marquee_box.size = inv.basis_xform(box.size)
	_marquee_box.visible = true


## The button came up: the box goes. A press that never moved was a click on empty space: it selects none
## (unless Ctrl was held).
func marquee_end() -> void:
	if not _marquee:
		return
	_marquee = false
	_marquee_box.visible = false
	if not _marquee_moved and not _marquee_add and not selection.is_empty():
		clear_selection()


## Ctrl+A: every row of the column the last clicked row is in; when those all are selected already (or no row was
## clicked), every row shown. At most MAX_BATCH, in listing order.
func select_all() -> void:
	var list: Array = _col_uids.get(_row_col.get(_anchor, ""), [])
	if list.is_empty() or list.all(func(u: int) -> bool: return selection.has(u)):
		list = []
		for id: String in _col_uids:
			list.append_array(_col_uids[id])
	for u: int in list:
		_put(u, true)
	_show_selection()


## The selection bar's buttons that apply now, in order: what the right-click menu lists. None without a selection.
func menu_buttons() -> Array[Button]:
	var out: Array[Button] = []
	if selection.is_empty():
		return out
	for side: String in ["left", "right"]:
		if _can_hold(side):
			out.append(_bar_hold[side])
	out.append(_bar_drop)
	for b in _into_box.get_children():
		if b is Button:
			out.append(b)
	out.append(_bar_unload)
	out.append(_bar_clear)
	return out


## Opens the right-click menu at `screen_at` (screen position): the bar's actions for the selection.
func show_menu(screen_at: Vector2) -> void:
	_popup_menu(menu_buttons(), screen_at)


## The right-click menu with `buttons`' texts at `screen_at`; picking one presses it (menu_pick).
func _popup_menu(buttons: Array, screen_at: Vector2) -> void:
	_menu_buttons.clear()
	for b: Variant in buttons:
		if b is Button:
			_menu_buttons.append(b)
	_menu.clear()
	for i in _menu_buttons.size():
		_menu.add_item(_menu_buttons[i].text, i)
	if _menu_buttons.is_empty() or not is_inside_tree() or not screen_at.is_finite():
		return
	menu_at = Vector2i(screen_at)
	_menu.position = menu_at
	_menu.popup()


## Entry `id` of the right-click menu was picked: its bar button's action (nothing if the bar changed since).
func menu_pick(id: int) -> void:
	if id >= 0 and id < _menu_buttons.size() and is_instance_valid(_menu_buttons[id]) \
			and not _menu_buttons[id].is_queued_for_deletion():
		_menu_buttons[id].pressed.emit()


## Only row `uid` is selected.
func select_only(uid: int) -> void:
	selection.clear()
	_put(uid, true)
	_anchor = uid
	_show_selection()


## Selects (`on`) or unselects row `uid`.
func set_selected(uid: int, on: bool) -> void:
	_put(uid, on)
	_show_selection()


## Only the rows from `a` to `b` are selected (listing order), when both are in one column; else only `b`.
func select_run(a: int, b: int) -> void:
	selection.clear()
	if _row_col.has(a) and _row_col.get(a) == _row_col.get(b):
		_put_run(a, b, true)
	else:
		_put(b, true)
		_anchor = b
	_show_selection()


func clear_selection() -> void:
	selection.clear()
	_show_selection()


## The selected uids in listing order (the hands, then columns left to right, rows top down: _col_uids in the order
## built).
func _ordered_selection() -> Array:
	var out := []
	for id: String in _col_uids:
		for u: int in _col_uids[id]:
			if selection.has(u):
				out.append(u)
	return out


## Adds or removes row `uid` (a shown row with an item) without redrawing.
func _put(uid: int, on: bool) -> void:
	var s: InspectSlot = _row_slots.get(uid)
	var it: Variant = s.row.get("item") if s != null else null
	if on and it is ItemRef:
		if not selection.has(uid) and selection.size() >= MAX_BATCH:
			_say("At most %d items at once." % MAX_BATCH)
			return
		selection[uid] = (it as ItemRef).type
	else:
		selection.erase(uid)


## _put on the rows from `a` to `b` in `b`'s column (listing order); only `b` when `a` isn't in it.
func _put_run(a: int, b: int, on: bool) -> void:
	var list: Array = _col_uids.get(_row_col.get(b, ""), [])
	var i := list.find(a)
	var j := list.find(b)
	if i < 0 or j < 0:
		_put(b, on)
		return
	for k in range(mini(i, j), maxi(i, j) + 1):
		_put(list[k], on)


## Shows the selection: highlighted rows, ticked boxes, the count in the heading.
func _show_selection() -> void:
	for uid: int in _row_slots:
		var on := selection.has(uid)
		if on == _shown.get(uid, false):   # each restyle relayouts: only the rows that changed
			continue
		_shown[uid] = on
		(_row_slots[uid] as InspectSlot).add_theme_stylebox_override("panel", _sel_style if on else _no_style)
		var t: Label = _ticks.get(uid)
		if t != null:
			t.text = TICK_ON if on else TICK_OFF
	for uid: int in _pin_slots:   # (at most MAX_PINNED; restyled only when changed, as above)
		var pin_on := selection.has(uid)
		if pin_on != _pin_shown.get(uid, false):
			_pin_shown[uid] = pin_on
			(_pin_slots[uid] as InspectSlot).add_theme_stylebox_override("panel", _sel_style if pin_on else _no_style)
	_update_head()


## The heading: what to do, how many are selected, a batch's progress.
func _update_head() -> void:
	var keys := InputActions.key_of(&"inspect")
	var text := ""
	if _batch_total > 0:
		text = "%s %d of %d...   " % ["Unloading" if _batch_op == "unload" else "Moving", _batch_total - _batch.size(),
				_batch_total]
	if selection.is_empty():
		text += ("Inventory: drag an item onto a column, a pocket, a square or a container. Several: Ctrl+click, "
				+ "Shift+click, Ctrl+A, drag over the [ ] boxes or a box from empty space.   %s or Esc closes") % keys
	else:
		text += ("Inventory: %d selected: drag one of them to move them all, pick below or right-click.   Esc "
				+ "clears the selection, %s closes") % [selection.size(), keys]
	_head.text = text
	var some := not selection.is_empty()
	for b: Control in [_bar_drop, _into_box, _bar_unload, _bar_clear]:
		b.visible = some
	for side: String in _bar_hold:
		(_bar_hold[side] as Control).visible = _can_hold(side)
	_bar_stop.visible = _batch_total > 0
	_bar.visible = some or _batch_total > 0


## G2: the one selected item's type into hotbar slot `i` (Hotbar.assign); returns the line to show.
func to_hotbar(i: int) -> String:
	if hotbar == null:
		return ""
	if selection.size() != 1:
		return "Select one item, then press a hotbar key (%s to %s)." % [Hotbar.key_name(0),
				Hotbar.key_name(Hotbar.SLOTS - 1)]
	var tables := hands.world.tables if hands != null and hands.world != null else null
	var d := tables.def_at("itype", int(selection.values()[0])) if tables != null else null
	return hotbar.assign(i, d.id) if d != null else "That item can't go on the hotbar."
