class_name InspectView
extends "res://scripts/ui/inspect_rows.gd"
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
##
## The code is split by feature along an extends chain, each part calling only the parts below it:
## inspect_base.gd (constants, state, small builders) < inspect_plan.gd (the columns, what a drop would do) <
## inspect_select.gd (selecting several, the right-click menu, the heading) < inspect_drop.gd (drag and drop,
## batches, holds, gun mods, refusals) < inspect_rows.gd (building the columns, the hands strip, the Active
## list) < this file (opening, closing, the keys).

signal opened
signal closed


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
	_scrolls.clear()   # opened: each list from its top
	_scroll_keep = {}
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


func _process(_delta: float) -> void:
	if _dirty and visible and not _paint and not (is_inside_tree() and get_viewport().gui_is_dragging()):
		if _forced:
			rebuild()
		elif _view_changed():
			rebuild(false)   # its cols are the fresh ones
		else:
			_dirty = false   # a snapshot that changes nothing shown: no rebuild, each list stays as scrolled
	_scroll_step()
	if _batch_total > 0:
		_run_batch()
