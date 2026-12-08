class_name InspectView
extends Control
## Blocks E6 / L8: the Tab inspect view. A panel with one column per place items can be (InventoryModel: your
## hands, each worn container by pocket, loose on you, the ground in reach by square); drag a row onto another
## column, a pocket / square heading or a container row to move it. Every move is one or two one-item CDDA actions
## through the shared Hands ("inspect" is its hand id), so CDDA's rules decide and a refusal shows its reason in
## the status line. Rows of items in flight are greyed and can't be dragged. Rebuilt on ItemActions.changed and
## when main shows a new snapshot (refresh), at most once a frame. No screen size, OS cursor or global mouse
## position is used, so it works inside a SubViewport (VR panel). Item names are game data: plain Label text only,
## cleaned and capped by InventoryModel. Live item tiles: a row whose item has a live state (Snapshot.item_states)
## shows it behind its text (ItemTileView: fill, temperature, spoilage, grime), with the amount and a tooltip line.
##
## Keys: Tab (the `inspect` action) opens it (main.gd, when allowed) and closes it, as does Esc; while open it
## takes those keys before the game (_input). Opening shows the mouse cursor, closing puts the old mouse mode back.
##
## Selecting several rows: a click selects a row, Ctrl+click adds or removes one, Shift+click selects the rows of a
## column from the last clicked one; pressing a row's [ ] box and dragging over other rows sets them all as that
## box became (no modifier keys needed: VR pointers). Esc clears the selection before it closes the view. The
## selection is kept across rebuilds by uid and itype while the item is listed; opening the view starts empty.
## Dragging a selected row takes the whole selection: the items go one after another (each waits for the one
## before to land, so takes don't race for a hand), planned again from the newest rows when its turn comes; an
## item inside another one on the list goes along with it. The heading counts them; at the end the status line
## says how many couldn't go and the last reason. Closing the view doesn't stop it. A bar under the columns does
## the same for the selection by button (VR pointers too): drop on your square, into each worn container, unload
## each into the inventory, stop a batch, clear the selection; for one item also Hold in left / right hand.
##
## The hands are a strip above the columns, always in sight (the user, 2026-12-07): left and right hand (main or
## off by main_on_left), each a drop slot with what it holds and CDDA's last refusal for it. Active items (CDDA's
## item::active as the bridge sends it: lit, switched on, armed, running) glow yellow wherever their row is, and
## up to MAX_PINNED are listed again in an Active list right of the hands, acting on the same item.

signal opened
signal closed

const HAND := "inspect"          # the Hands id of moves started here
const COLUMN_W := 240.0
const INDENT := 14.0
const MAX_STATUS := 200
const PENDING := Color(1, 1, 1, 0.4)
const DIM := Color(0.65, 0.65, 0.7)
const BAD := Color(1.0, 0.5, 0.45)
const BOX := Color(0.7, 0.85, 1.0)   # container rows
const SELECTED := Color(0.25, 0.4, 0.7, 0.5)
const TICK_ON := "[x]"
const TICK_OFF := "[ ]"
const ROW_H := 32.0              # rows, [ ] boxes and bar buttons: tall enough for a VR laser pointer (lead-vr)
const MAX_BATCH := 256           # items one drag moves, and the most that can be selected
const MARQUEE_MIN_PX := 4.0      # a press on empty space that moves less is a click (selects none)
const BATCH_STEP_MS := 30000     # an item still busy after this is given up (ItemActions times out at 5 s)
const CANT := "You can't move that there now."
const CANT_TAKE := "You can't take that now."
const TAKE_OFF := "Take off"
const CANT_FIT := "You can't fit that now."
const CANT_TAKE_OFF := "You can't take that off now."
const ACTIVE := Color(1.0, 0.86, 0.3)   # an active item's name and glow (lit, switched on, armed, running)
const ACTIVE_AT := 7             # CDDA's item::active in a Snapshot.item_states state (an older bridge: not there)
const MAX_PINNED := 8            # active items listed again at the top (the rest: "... and N more")
const HAND_ROWS := 3             # rows a hand (or the Active list) shows before it scrolls
const PIN_ROW_H := 40.0          # a pinned row: its name and where it is
const HOLD := {"left": "Hold in left hand", "right": "Hold in right hand"}
const MAX_HOLDS_SENT := 32       # holds and takes waiting for CDDA's answer, remembered for a refusal's hand

var hands: Hands
var actions: ItemActions
## (set_to: int) -> int: sets the mouse mode when set_to >= 0 and returns the mode now. Not set: Input.mouse_mode
## (tests set a fake).
var mouse_hook := Callable()
## The columns shown (InventoryModel.columns, newest rebuild).
var cols: Array[Dictionary] = []
## The status line: the last refusal or local "can't".
var status := ""
## G2: what the character carries against what they can carry (CharacterData.carry, from the game's character
## sheet), as two bars in the top line; hidden while the sheet doesn't say.
var character: CharacterData:
	set(v):
		if character != null and character.changed.is_connected(_show_carry):
			character.changed.disconnect(_show_carry)
		character = v
		if character != null:
			character.changed.connect(_show_carry)
		_show_carry()
var _carry_box: HBoxContainer
## G2: the hotbar (main's): while the view is open, a hotbar key puts the one selected item's type in that slot.
var hotbar: Hotbar
## The rows picked to act on together: uid -> itype.
var selection := {}

var _prev_mouse: int = Input.MOUSE_MODE_VISIBLE
var _dirty := false
var _box: HBoxContainer
var _head: Label
var _status: Label
var _bar: HBoxContainer   # what to do with the selection
var _bar_drop: Button
var _into_box: HBoxContainer
var _bar_unload: Button
var close_button: Button
var _bar_stop: Button
var _bar_clear: Button
var _batch_op := "move"  # "move" (to _batch_target) or "unload"
var _row_slots := {}     # uid -> InspectSlot
var _col_slots := {}     # column id -> InspectSlot
var _group_slots := {}   # "column id|key" -> InspectSlot
var _ticks := {}         # uid -> the row's [ ] box
var _mod_buttons := {}   # uid -> a gun mod row's "Take off" button (F1)
var _col_scroll := {}    # column id -> its rows' ScrollContainer (a box drag only reaches rows in sight)
var _shown := {}         # uid -> selected as its row shows it now (only changed rows are restyled)
var _row_col := {}       # uid -> column id
var _col_uids := {}      # column id -> [uid, ...] in listing order
var _anchor := -1        # the row last clicked (Shift+click selects from it)
var _click_uid := -1     # a plain press on a selected row: only it stays selected when let go without a drag
var _paint := false      # a [ ] box was pressed and the button is still down
var _paint_on := false   # what the rows a drag passes become
var _paint_uid := -1     # the row the drag is on
var _row_press := false  # the press being handled was on an item row (row_input ran first): no box select
var _marquee := false    # a box select from empty space is going on
var _marquee_from := Vector2.ZERO   # where it started (global canvas position)
var _marquee_base := {}  # what was selected when it started with Ctrl (else nothing)
var _marquee_add := false
var _marquee_moved := false
var _marquee_box: Panel  # the box drawn while it goes on
var _menu: PopupMenu     # the right-click menu: the selection bar's actions
var _menu_buttons: Array[Button] = []
var menu_at := Vector2i.ZERO   # where the right-click menu last opened (screen position; the row clicked)
var _rows_by_uid := {}   # uid -> row of `cols`
var _batch: Array = []   # {inspect_uid, type} still to move, in order
var _batch_target := {}
var _batch_at: Variant = null   # the square the hands reached from when the batch started (moving away stops it)
var _batch_now := -1     # the item moving now
var _batch_since := 0    # when it was sent (ms)
var _batch_failed := false   # the item moving now was refused or couldn't be sent
var _batch_total := 0    # items in the batch; 0 = none running
var _batch_bad := 0
var _batch_why := ""
## True when the main hand is the left one (main's: HudSettings or, in VR, VrSettings): which hand the hands
## strip shows on the left and the Hold in left / right hand entries pick. Unset: right-handed.
var main_on_left := Callable()
var _hands_box: HBoxContainer   # fixed above the columns: the two hands, then the Active list
var _hand_why := {}      # "main" / "off" -> CDDA's last refusal of a hold or take into that hand, shown under it
var _hold_for := {}      # uid -> the hand a hold or take of it went to (its refusal shows there), MAX_HOLDS_SENT
var _pin_slots := {}     # uid -> its row in the Active list (the item's own row is in _row_slots)
var _pin_shown := {}     # uid -> selected as its pinned row shows it now
var _row_scroll := {}    # uid -> the ScrollContainer its row is in (a hand's list or its column's)
var _bar_hold := {}      # "left" / "right" -> the bar's Hold in ... hand button
var _sel_style := _style(SELECTED, 0)
var _no_style := StyleBoxEmpty.new()


func _init(h: Hands, a: ItemActions) -> void:
	name = "InspectView"
	hands = h
	actions = a
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP   # nothing behind it gets clicks while it is open
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 40
	panel.offset_top = 40
	panel.offset_right = -40
	panel.offset_bottom = -40
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.07, 0.09, 0.95), 12))
	add_child(panel)
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	_head = _label("", Color(1.0, 0.85, 0.3))
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_head)
	_carry_box = HBoxContainer.new()
	_carry_box.name = "Carry"
	_carry_box.add_theme_constant_override("separation", 8)
	_carry_box.visible = false
	top.add_child(_carry_box)
	close_button = _bar_button("Close", close, "Close (Tab)", top)   # for a pointer alone (the VR panel)
	_hands_box = HBoxContainer.new()   # the hands stay in sight however far a column is scrolled
	_hands_box.name = "HandsStrip"
	_hands_box.add_theme_constant_override("separation", 8)
	v.add_child(_hands_box)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED   # each column scrolls on its own
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(scroll)
	_box = HBoxContainer.new()
	_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_box)
	_bar = HBoxContainer.new()
	_bar.visible = false
	v.add_child(_bar)
	for side: String in ["left", "right"]:
		_bar_hold[side] = _bar_button(HOLD[side], hold_in.bind(side),
				"CDDA's rules decide (one-handed, not worn, a free hand); a refusal shows under that hand")
	_bar_drop = _bar_button("Drop here", act.bind("drop", ""), "Drop them all on your square")
	_into_box = HBoxContainer.new()   # "Into the ..." per worn container, made again on each rebuild
	_bar.add_child(_into_box)
	_bar_unload = _bar_button("Unload", act.bind("unload", ""), "Unload each one into your inventory")
	_bar_stop = _bar_button("Stop", act.bind("stop", ""), "Leave the rest where they are")
	_bar_clear = _bar_button("Clear", act.bind("clear", ""), "Select none (Esc)")
	_status = _label("", BAD)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	v.add_child(_status)
	_marquee_box = Panel.new()
	_marquee_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marquee_box.visible = false
	var ms := _style(Color(BOX, 0.12), 0)
	ms.border_color = BOX
	ms.set_border_width_all(1)
	_marquee_box.add_theme_stylebox_override("panel", ms)
	add_child(_marquee_box)
	_menu = PopupMenu.new()
	_menu.id_pressed.connect(menu_pick)
	add_child(_menu)
	if a != null:
		a.changed.connect(refresh)
		a.refused.connect(_on_action_refused)
	if h != null:
		h.refused.connect(_on_refused)


## Shows the view: mouse cursor on (the old mode is kept for close), a fresh build, no old status.
func open() -> void:
	if visible:
		return
	_prev_mouse = _mouse()
	_mouse(Input.MOUSE_MODE_VISIBLE)
	_say("")
	_hand_why.clear()
	_hold_for.clear()
	selection.clear()
	_anchor = -1
	visible = true
	rebuild()
	opened.emit()


## Hides the view and puts the mouse mode back.
func close() -> void:
	if not visible:
		return
	visible = false
	_marquee = false
	_marquee_box.visible = false
	_menu.hide()
	_mouse(_prev_mouse)
	closed.emit()


## Tab (the `inspect` action) opens the view (when `allowed`) or closes it; Esc or a ui_cancel action clears the
## selection, or closes it when there is none; Ctrl+A selects all (select_all). True when used.
func handle_key(event: InputEvent, allowed := true) -> bool:
	if InputActions.pressed(event, &"inspect"):
		if visible:
			close()
			return true
		if allowed:
			open()
			return true
		return false
	var k := event as InputEventKey
	if visible and k != null and k.pressed and not k.echo and (k.ctrl_pressed or k.meta_pressed) \
			and (k.physical_keycode == KEY_A or k.keycode == KEY_A):
		select_all()
		return true
	if visible and hotbar != null:
		for i in Hotbar.SLOTS:
			if InputActions.pressed(event, Hotbar.action(i)):
				_say(to_hotbar(i))
				return true
	var esc := k != null and k.pressed and not k.echo and k.physical_keycode == KEY_ESCAPE
	var cancel := event is InputEventAction and event.is_pressed() and (event as InputEventAction).action == &"ui_cancel"
	if visible and (esc or cancel):   # (ui_cancel: the VR panel's B / Y)
		if selection.is_empty():
			close()
		else:
			clear_selection()
		return true
	return false


func _input(event: InputEvent) -> void:
	if visible and handle_key(event):
		get_viewport().set_input_as_handled()


## Something changed (a snapshot, an action sent or judged): rebuilt on the next frame while open.
func refresh() -> void:
	_dirty = true


func _process(_delta: float) -> void:
	if _dirty and visible and not _paint and not (is_inside_tree() and get_viewport().gui_is_dragging()):
		rebuild()
	if _batch_total > 0:
		_run_batch()


## [[text, how full 0..1+], ...] for the top line: weight, then volume, each when the sheet has it.
static func carry_parts(c: Dictionary) -> Array:
	var out := []
	for k: Array in [["weight_g", "weight_max_g", "weight"], ["volume_ml", "volume_max_ml", "volume"]]:
		var cur := int(c.get(k[0], -1))
		var cap := int(c.get(k[1], -1))
		if cur < 0 or cap <= 0:
			continue
		var t := (InventoryModel.weight_text(cur) + " of " + InventoryModel.weight_text(cap) if k[2] == "weight"
				else InventoryModel.volume_text(cur) + " of " + InventoryModel.volume_text(cap))
		out.append([t, float(cur) / float(cap)])
	return out


func _show_carry() -> void:
	if _carry_box == null:
		return
	for c in _carry_box.get_children():
		_carry_box.remove_child(c)
		c.queue_free()
	var parts := carry_parts(character.carry) if character != null else []
	_carry_box.visible = not parts.is_empty()
	for p: Array in parts:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 1)
		v.custom_minimum_size.x = 130
		v.add_child(_label(p[0], DIM))
		v.add_child(_fill_bar(p[1]))
		_carry_box.add_child(v)
	_carry_box.tooltip_text = "What you carry, from the game. Past the weight limit you are slowed and tire faster."


## Builds the columns again from the newest snapshot (now).
func rebuild() -> void:
	_dirty = false
	_fresh_cols()
	for box: Control in [_box, _hands_box]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_row_slots.clear()
	_pin_slots.clear()
	_pin_shown.clear()
	_row_scroll.clear()
	_col_slots.clear()
	_group_slots.clear()
	_ticks.clear()
	_mod_buttons.clear()
	_col_scroll.clear()
	_shown.clear()
	_row_col.clear()
	_col_uids.clear()
	_paint = false
	for uid: int in selection.keys():   # gone, or another item under its uid now
		var it: Variant = (_rows_by_uid.get(uid, {}) as Dictionary).get("item")
		if not it is ItemRef or (it as ItemRef).type != selection[uid]:
			selection.erase(uid)
	for col in cols:
		if col["kind"] == "hands":
			_hands_box.add_child(_hands_ui(col))
		else:
			_box.add_child(_column_ui(col))
	var pins := _active_ui()   # after every row: it lists rows shown below
	if pins != null:
		_hands_box.add_child(pins)
	for b in _into_box.get_children():
		_into_box.remove_child(b)
		b.queue_free()
	for col in cols:
		if col["kind"] == "worn":
			_bar_button("Into the %s" % str(col["title"]).left(30), act.bind("into", col["id"]), "Put them all in it",
					_into_box)
	if not _row_col.has(_anchor):
		_anchor = -1
	_show_selection()


## The slot of item `uid`'s row, of a column, or of a group (pocket index / square), null if none shown.
func row_slot(uid: int) -> InspectSlot:
	return _row_slots.get(uid)


func column_slot(id: String) -> InspectSlot:
	return _col_slots.get(id)


func group_slot(id: String, key: Variant) -> InspectSlot:
	return _group_slots.get(_gkey(id, key))


## Item `uid`'s [ ] box, null if its row isn't shown.
func tick_box(uid: int) -> Label:
	return _ticks.get(uid)


## Live item tiles: item `uid`'s state from the newest snapshot (Snapshot.item_states) as an ItemTile, {} when the
## snapshot has none for it or it shows nothing. Its row gets an ItemTileView behind it and the amount.
func tile_of(uid: int) -> Dictionary:
	var w: WorldView = hands.world if hands != null else null
	return ItemTile.for_item(w.snapshot, w.tables, uid) if w != null else {}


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
			refresh()
			return op
		"take":
			_say("")
			_to_hand(p["hand"], it.uid)
			var ok := hands.take(HAND, _target(it), p["hand"])
			if not ok and status == "":
				_say(CANT_TAKE)
			if not ok:
				_hand_why[p["hand"]] = status
			refresh()
			return "take" if ok else ""
		"hold":
			_say("")
			_to_hand(p["hand"], it.uid)
			var held := hands.hold(HAND, it, p["hand"])
			if not held and status == "":
				_say(CANT)
			if not held:
				_hand_why[p["hand"]] = status
			refresh()
			return "hold" if held else ""
	return ""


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
	refresh()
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
	refresh()
	return "mod_remove"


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
		refresh()


## ItemActions refused an action the view sent without Hands (a batch's unload): the reason, counted. A gun mod's
## fit or take-off (F1): its reason on the status line.
func _on_action_refused(item: ItemRef, op: String, reason: String) -> void:
	if op in ["mod_add", "mod_remove"]:
		if visible:
			_say(InventoryModel.clean(reason, MAX_STATUS))
			refresh()
		return
	if op != "unload" or _batch_op != "unload" or item == null or item.uid != _batch_now:
		return
	var why := InventoryModel.clean(reason, MAX_STATUS)
	_say(why)
	if not _batch_failed:
		_batch_failed = true
		_batch_bad += 1
		_batch_why = why
	refresh()


## Unloads one item of a batch (`d`: {inspect_uid, type}) into the inventory. Returns "unload" when sent.
func _unload_one(d: Dictionary) -> String:
	_say("")
	var it := _dragged(d)
	if it == null or not actions.unload(it, "pack"):
		return ""
	return "unload"


## A button of the selection bar (or of `parent`) that calls `call` when pressed.
func _bar_button(text: String, call: Callable, tip: String, parent: Control = null) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = ROW_H
	b.pressed.connect(call)
	(parent if parent != null else _bar).add_child(b)
	return b


## `cols` from the newest snapshot, and the rows by uid.
func _fresh_cols() -> void:
	cols.clear()
	_rows_by_uid.clear()
	if hands != null:
		cols = InventoryModel.columns(hands.picker, hands.world.tables, actions)
		_add_mod_rows()
	for col in cols:
		for g: Dictionary in col["groups"]:
			for r: Dictionary in g["rows"]:
				_rows_by_uid[r["uid"]] = r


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


## The selected uids in listing order (the hands, then columns left to right, rows top down: _col_uids in the order
## built).
func _ordered_selection() -> Array:
	var out := []
	for id: String in _col_uids:
		for u: int in _col_uids[id]:
			if selection.has(u):
				out.append(u)
	return out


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


func _say(text: String) -> void:
	status = text
	_status.text = text
	_status.visible = text != ""


func _mouse(set_to := -1) -> int:
	if mouse_hook.is_valid():
		var m: Variant = mouse_hook.call(set_to)
		return m if m is int else Input.MOUSE_MODE_VISIBLE
	if set_to >= 0:
		Input.mouse_mode = set_to as Input.MouseMode
	return Input.mouse_mode


func _column_ui(col: Dictionary) -> InspectSlot:
	var id: String = col["id"]
	var slot := _slot({"kind": "column", "column": id})
	slot.custom_minimum_size = Vector2(COLUMN_W, 0)
	slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	slot.add_theme_stylebox_override("panel", _style(Color(0.12, 0.12, 0.15, 0.95), 6))
	_col_slots[id] = slot
	_col_uids[id] = []
	var v := VBoxContainer.new()
	slot.add_child(v)
	v.add_child(_label(col["title"], Color.WHITE))
	v.add_child(_label(_totals(col), DIM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(scroll)
	_col_scroll[id] = scroll
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	for g: Dictionary in col["groups"]:
		var gs := _slot({"kind": "group", "column": id, "key": g["key"]})
		var head := "%s   %s" % [g["title"], _totals(g)] if not (g["rows"] as Array).is_empty() else str(g["title"])
		var full := InventoryModel.fill(g)
		var hv := VBoxContainer.new()
		hv.add_theme_constant_override("separation", 1)
		hv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hv.add_child(_label(head, DIM))
		if full >= 0.0:   # a worn container's pocket: how full it is, as a thin bar under the heading
			hv.add_child(_fill_bar(full))
			gs.tooltip_text = _fill_tip(g)
		if (g["rows"] as Array).is_empty():
			# in the group's own slot: a drop on "(empty)" goes to that hand or pocket, not the column's (whose drop
			# picks the free hand: the main one when it is empty; a flare meant for the off hand went there: the
			# user, 2026-12-07)
			hv.add_child(_label("   (empty)", DIM))
		gs.add_child(hv)
		rows.add_child(gs)
		_group_slots[_gkey(id, g["key"])] = gs
		for r: Dictionary in g["rows"]:
			rows.add_child(_row_ui(id, r))
			_row_scroll[r["uid"]] = scroll
	if int(col["cut"]) > 0:
		rows.add_child(_label("... and %d more" % int(col["cut"]), DIM))
	return slot


## A pocket's fill bar: 0..1 of its width, red when full.
static func _fill_bar(full: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = "Fill"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.0
	bar.value = clampf(full, 0.0, 1.0)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE   # drops land on the group's slot under it
	var fg := StyleBoxFlat.new()
	fg.bg_color = BAD if full >= 1.0 else Color(0.45, 0.7, 0.45)
	bar.add_theme_stylebox_override("fill", fg)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.2, 0.2, 0.24)
	bar.add_theme_stylebox_override("background", bg)
	return bar


## "About 0.75 L of 1.00 L, 1.20 kg of 2.00 kg used."
static func _fill_tip(g: Dictionary) -> String:
	var parts := PackedStringArray()
	if int(g["max_ml"]) > 0:
		parts.append("%s of %s" % [InventoryModel.volume_text(g["used_ml"]), InventoryModel.volume_text(g["max_ml"])])
	if int(g["max_g"]) > 0:
		parts.append("%s of %s" % [InventoryModel.weight_text(g["weight_g"]), InventoryModel.weight_text(g["max_g"])])
	return ("About %s used. Counted from item types: a stack counts as one item, so this can read low."
			% ", ".join(parts))


## Item row `r` of column `col_id`. `where` set: its copy in the Active list (no [ ] box, no indent, where it is
## under its name); it acts on the same item. An active item's row glows (is_active).
func _row_ui(col_id: String, r: Dictionary, where := "", run := "") -> InspectSlot:
	var pinned := where != ""
	var slot := _slot({"kind": "row", "column": col_id, "row": r})
	slot.row = r
	var depth := 0 if pinned else clampi(int(r["depth"]), 0, InventoryModel.MAX_DEPTH)
	var uid: int = r["uid"]
	var lit := r.get("item") is ItemRef and is_active(uid)
	if lit:   # first of all: drawn behind the tile and the row
		slot.add_child(_glow())
	var tile := tile_of(uid)
	if not tile.is_empty():   # first: drawn behind the row
		slot.add_child(ItemTileView.new(tile, INDENT * depth, uid))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	slot.add_child(v)
	var line := HBoxContainer.new()
	v.add_child(line)
	if depth > 0:
		var pad := Control.new()
		pad.custom_minimum_size.x = INDENT * depth
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(pad)
	if r.get("item") is ItemRef and not pinned:
		var tick := _label(TICK_OFF, DIM)
		tick.custom_minimum_size = Vector2(ROW_H, ROW_H)
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tick.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tick.mouse_filter = Control.MOUSE_FILTER_STOP   # a press here selects; it never starts a move
		tick.tooltip_text = "Select; drag over more boxes to select them too"
		tick.gui_input.connect(tick_input.bind(uid, tick))
		line.add_child(tick)
		_ticks[uid] = tick
		var list_id := run if run != "" else col_id   # (a hand: its own list, Shift+click stays in it)
		_row_col[uid] = list_id
		if not _col_uids.has(list_id):
			_col_uids[list_id] = []
		(_col_uids[list_id] as Array).append(uid)
	var box: bool = r["is_container"]
	var name_label := _label(("+ " if box else "") + InventoryModel.row_name(r),
			ACTIVE if lit else BOX if box else Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(name_label)
	var amount: String = tile.get("amount", "")
	if amount != "":   # how much is in it, in the contents' colour (lightened to read on the dark panel)
		var a := _label(amount, (tile["liquid"] as Color).lerp(Color.WHITE, 0.45))
		a.name = "Amount"
		line.add_child(a)
	var mod: Variant = r.get("mod")
	if mod is Dictionary:   # F1: a mod on the wielded gun: "Take off" (none when CDDA can't take it off)
		if not int((mod as Dictionary).get("flags", 0)) & GunModFit.IRREMOVABLE:
			var b := Button.new()
			b.name = "TakeOff"
			b.text = TAKE_OFF
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(0, ROW_H)
			b.disabled = bool(r["pending"])
			b.tooltip_text = "Take the %s off the gun: it takes CDDA's time and goes in your pack (else on the ground)." \
					% r["name"]
			b.pressed.connect(take_off.bind(uid))
			line.add_child(b)
			_mod_buttons[uid] = b
	else:
		line.add_child(_label(InventoryModel.weight_text(r["weight_g"]), DIM))
	var note: String = where if pinned else r["note"]
	if note != "":
		var n := _label(note, DIM)
		n.add_theme_font_size_override("font_size", 12)
		v.add_child(n)
	slot.tooltip_text = "%s\n%s, %s%s" % [InventoryModel.row_name(r), InventoryModel.weight_text(r["weight_g"]),
			InventoryModel.volume_text(r["volume_ml"]), ("\n" + note) if note != "" else ""]
	if mod is Dictionary:
		slot.tooltip_text = "%s (on the gun you hold)\n%s" % [InventoryModel.row_name(r), note]
	if not tile.is_empty():
		slot.tooltip_text += "\n" + ItemTile.words(tile)
	if lit:
		slot.tooltip_text += "\nActive: lit, switched on or running."
	if r["pending"]:
		slot.modulate = PENDING
		slot.tooltip_text += "\n(moving)"
	if pinned:
		_pin_slots[uid] = slot
	else:
		_row_slots[uid] = slot
	return slot


## The yellow glow behind an active item's row.
static func _glow() -> Panel:
	var g := Panel.new()
	g.name = "Glow"
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := _style(Color(ACTIVE, 0.16), 0)
	s.border_color = Color(ACTIVE, 0.85)
	s.set_border_width_all(1)
	s.shadow_color = Color(ACTIVE, 0.35)
	s.shadow_size = 4
	g.add_theme_stylebox_override("panel", s)
	return g


## CDDA counts item `uid` active: lit, switched on, an armed timer, a running cooker (the bridge leaves out food
## that only warms or cools, corpses that will rise and drying items). False from a bridge too old to say.
func is_active(uid: int) -> bool:
	var w: WorldView = hands.world if hands != null else null
	var s: Variant = w.snapshot.item_states.get(uid) if w != null and w.snapshot != null else null
	return s is PackedInt32Array and (s as PackedInt32Array).size() > ACTIVE_AT and s[ACTIVE_AT] == 1


## The Hands column as a strip above the others, always in sight: the left hand, then the right (main or off by
## main_on_left), each the drop slot of that hand with what it holds (scrolling past HAND_ROWS rows) and CDDA's
## last refusal for it. The strip around them is the column's slot (a drop there: the free hand).
func _hands_ui(col: Dictionary) -> InspectSlot:
	var slot := _slot({"kind": "column", "column": "hands"})
	slot.name = "Hands"
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.add_theme_stylebox_override("panel", _style(Color(0.12, 0.12, 0.15, 0.95), 6))
	_col_slots["hands"] = slot
	_col_uids["hands"] = []
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(h)
	var left_main := bool(main_on_left.call()) if main_on_left.is_valid() else false
	for side: String in ["left", "right"]:
		var hand := HudSettings.hand_for(side, left_main)
		for g: Dictionary in col["groups"]:
			if str(g["key"]) == hand:
				h.add_child(_hand_ui(g, side))
	if int(col["cut"]) > 0:
		h.add_child(_label("... and %d more" % int(col["cut"]), DIM))
	return slot


## One hand of the strip (`g`: its group, `side`: "left" / "right").
func _hand_ui(g: Dictionary, side: String) -> InspectSlot:
	var hand := str(g["key"])
	var gs := _slot({"kind": "group", "column": "hands", "key": hand})
	gs.name = side.capitalize() + "Hand"
	gs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gs.custom_minimum_size.x = COLUMN_W
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gs.add_child(v)
	var list: Array = g["rows"]
	var head := "%s hand (%s)" % [side.capitalize(), hand]
	v.add_child(_label(head if list.is_empty() else "%s   %s" % [head, _totals(g)], Color.WHITE))
	if list.is_empty():
		v.add_child(_label("   (empty)", DIM))   # in the hand's own slot: a drop on it goes to this hand
	else:
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.mouse_filter = Control.MOUSE_FILTER_PASS
		sc.custom_minimum_size.y = mini(list.size(), HAND_ROWS) * (ROW_H + 4.0)
		v.add_child(sc)
		var rows := VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(rows)
		for r: Dictionary in list:   # a row that takes no drop passes it to this hand
			rows.add_child(_row_ui("hands", r, "", "hands:" + hand))
			_row_scroll[r["uid"]] = sc
	var why: String = _hand_why.get(hand, "")
	if why != "":
		var n := _label(why, BAD)
		n.name = "Refused"
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(n)
	_group_slots[_gkey("hands", hand)] = gs
	return gs


## The Active list, right of the hands: the active items (is_active) of the other columns, in listing order, at most
## MAX_PINNED, each again as a row acting on the same item (drag, select, right-click, hold); null when there are
## none. Their own rows glow where they are.
func _active_ui() -> Control:
	var list: Array = []
	var more := 0
	for col in cols:
		if col["kind"] == "hands":   # in sight already
			continue
		for g: Dictionary in col["groups"]:
			for r: Dictionary in g["rows"]:
				if not r.get("item") is ItemRef or r.has("mod_of") or not is_active(int(r["uid"])):
					continue
				if list.size() < MAX_PINNED:
					list.append([col, r])
				else:
					more += 1
	if list.is_empty():
		return null
	var p := PanelContainer.new()
	p.name = "Active"
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.custom_minimum_size.x = COLUMN_W
	p.add_theme_stylebox_override("panel", _style(Color(0.16, 0.14, 0.08, 0.95), 6))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	v.add_child(_label("Active (lit, on, running)", ACTIVE))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.mouse_filter = Control.MOUSE_FILTER_PASS
	sc.custom_minimum_size.y = mini(list.size(), HAND_ROWS) * PIN_ROW_H
	v.add_child(sc)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(rows)
	for e: Array in list:
		var col: Dictionary = e[0]
		rows.add_child(_row_ui(col["id"], e[1], "   in: " + str(col["title"])))
	if more > 0:
		v.add_child(_label("... and %d more" % more, DIM))
	return p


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


func _slot(target: Dictionary) -> InspectSlot:
	var s := InspectSlot.new()
	s.view = self
	s.target = target
	s.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return s


static func _totals(d: Dictionary) -> String:
	return "%s, %s" % [InventoryModel.weight_text(d["weight_g"]), InventoryModel.volume_text(d["volume_ml"])]


static func _gkey(id: String, key: Variant) -> String:
	return "%s|%s" % [id, key]


static func _label(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _style(bg: Color, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(4)
	s.set_content_margin_all(margin)
	return s
