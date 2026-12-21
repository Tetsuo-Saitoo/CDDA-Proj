extends "res://scripts/ui/key_menu_base.gd"
## Part of KeyMenu (key_menu.gd): binding capture on the Keys page (a slot clicked or picked with the pad, then
## a key, mouse button, pad button or stick), every key and pad event while the menu is open (take), the pad
## working the pages, and saving the bindings.


## A pad event while nothing is being set: D-pad / left stick move the pick, A sets the picked slot, B / Back /
## Start close, X swaps the Cheats page in and out. On the Cheats page and the Options page the D-pad / stick and A
## go to its rows (up / down pick, left / right change, A presses or changes). Always used (nothing reaches the game).
func _pad_nav(event: InputEvent) -> bool:
	var step := Vector2i.ZERO
	var b := event as InputEventJoypadButton
	if b != null:
		if not b.pressed:
			return true
		match b.button_index:
			JOY_BUTTON_B, JOY_BUTTON_BACK, JOY_BUTTON_START:
				close()
				return true
			JOY_BUTTON_A:
				if showing_cheats():
					cheat_page.pad_press()
				elif showing_options():
					options.accept()
				elif cursor.x >= 0:
					start_capture(InputActions.ACTIONS[cursor.x][0], cursor.y)
				return true
			JOY_BUTTON_X:
				if cheats_allowed():
					show_cheats(not showing_cheats())
				return true
			JOY_BUTTON_DPAD_UP:
				step = Vector2i(0, -1)
			JOY_BUTTON_DPAD_DOWN:
				step = Vector2i(0, 1)
			JOY_BUTTON_DPAD_LEFT:
				step = Vector2i(-1, 0)
			JOY_BUTTON_DPAD_RIGHT:
				step = Vector2i(1, 0)
	var m := event as InputEventJoypadMotion
	if m != null and m.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		var v := m.axis_value
		var sgn := 0 if not absf(v) >= InputActions.PAD_PUSH else (1 if v > 0.0 else -1)   # NaN: 0
		if _axis_held.get(m.axis, 0) != sgn:
			_axis_held[m.axis] = sgn
			step = Vector2i(sgn, 0) if m.axis == JOY_AXIS_LEFT_X else Vector2i(0, sgn)
	if step != Vector2i.ZERO and showing_cheats():
		if step.y != 0:
			cheat_page.pad_move(step.y)
		else:
			cheat_page.pad_adjust(step.x)
	elif step != Vector2i.ZERO and showing_options():
		if step.y != 0:
			options.move(step.y)
		else:
			options.change(step.x)
	elif step != Vector2i.ZERO:
		move_cursor(step)
	return true


func start_capture(action: StringName, slot: int) -> void:
	if showing_cheats():
		return
	_capture = [action, slot]
	_pending_mod = KEY_NONE
	for i in InputActions.ACTIONS.size():   # a clicked slot is the pad's pick too
		if InputActions.ACTIONS[i][0] == action:
			cursor = Vector2i(i, clampi(slot, 0, LAST_SLOT))
	refresh()
	(_buttons[action][slot] as Button).text = "press a key..." if slot < SLOTS else "press a pad button..."
	_status.text = "Press %s for \"%s\". Esc cancels, Backspace clears." % [
			"a key or mouse button" if slot < SLOTS else "a pad button or push a stick", InputActions.info(action)[2]]


func reset_all() -> void:
	InputActions.reset_all()
	_save("All keys back to the defaults.")


func _input(event: InputEvent) -> void:
	if visible and (event is InputEventKey or InputActions.is_pad(event) or event is InputEventAction
			or (not _capture.is_empty() and event is InputEventMouseButton)):
		if _typing(event):
			return   # a text field on the cheats page gets its keys
		take(event)
		get_viewport().set_input_as_handled()


## A key for a focused text field on the cheats page (the range's item and monster ids); Esc and F1 still close.
func _typing(event: InputEvent) -> bool:
	var k := event as InputEventKey
	if k == null or not _capture.is_empty() or cheat_page == null or not cheat_page.visible \
			or k.physical_keycode in [KEY_ESCAPE, InputActions.MENU_KEY]:
		return false
	var vp := get_viewport()
	var f: Control = vp.gui_get_focus_owner() if vp != null else null
	return f is LineEdit and cheat_page.is_ancestor_of(f)


## One input event while the menu is open (separate from _input so tests can feed it). True if it was used.
func take(event: InputEvent) -> bool:
	var k := event as InputEventKey
	if event is InputEventAction:   # the VR panel's B / Y: backs out of a capture, else closes; others pass
		if not event.is_pressed():
			return false
		var act := (event as InputEventAction).action
		if showing_cheats() and _capture.is_empty() and act in CHEAT_ACTIONS:   # the VR stick on the Cheats page
			var d: int = CHEAT_ACTIONS[act]
			if act == &"ui_accept":
				cheat_page.pad_press()
			elif act in [&"ui_up", &"ui_down"]:
				cheat_page.pad_move(d)
			else:
				cheat_page.pad_adjust(d)
			return true
		if showing_options() and _capture.is_empty() and act in CHEAT_ACTIONS:   # ... and on the Options page
			var o: int = CHEAT_ACTIONS[act]
			if act == &"ui_accept":
				options.accept()
			elif act in [&"ui_up", &"ui_down"]:
				options.move(o)
			else:
				options.change_repeating(o)   # (the VR stick repeats these while held)
			return true
		if act != &"ui_cancel":
			return false
		if _capture.is_empty():
			close()
		else:
			_capture = []
			refresh()
			_status.text = "Cancelled."
		return true
	if _capture.is_empty():
		if k != null and k.pressed and not k.echo and k.physical_keycode in [KEY_ESCAPE, InputActions.MENU_KEY]:
			close()
			return true
		if k != null and showing_options():   # the arrows, Enter, Space work the rows
			return options.handle_key(k)
		if InputActions.is_pad(event):
			return _pad_nav(event)
		return false
	var pad: bool = _capture[1] >= SLOTS
	if InputActions.is_pad(event):   # pad presses only go in the pad column
		var pb := event as InputEventJoypadButton
		if pad and pb != null and pb.pressed and pb.button_index == InputActions.MENU_PAD:
			_status.text = "Start backs out and opens this menu, like Esc; it can't be bound."
			return true
		if pad:
			return _bind(InputActions.pad_binding_from(event))
		if pb != null and pb.pressed and pb.button_index in [JOY_BUTTON_B, JOY_BUTTON_BACK, JOY_BUTTON_START]:
			_capture = []   # a key slot picked with the pad: B / Back / Start back out without a keyboard
			refresh()
			_status.text = "Cancelled."
			return true
		return false
	if k != null and not k.pressed:
		if not pad and _pending_mod != KEY_NONE and k.physical_keycode == _pending_mod:
			return _bind(InputActions.binding_from(k))   # a modifier let go alone: bind it bare
		return false
	if k != null and k.echo:
		return false
	var mb := event as InputEventMouseButton
	if mb != null and not mb.pressed:
		return false
	if k != null:
		match k.physical_keycode:
			KEY_ESCAPE:
				_capture = []
				refresh()
				_status.text = "Cancelled."
				return true
			KEY_BACKSPACE, KEY_DELETE:
				return _set_slot(null)
			InputActions.MENU_KEY:
				_status.text = "F1 opens this menu and can't be bound."
				return true
			KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META:
				if not pad:
					_pending_mod = k.physical_keycode
					return true
	if pad:
		_status.text = "Press a pad button or push a stick or trigger. Esc cancels, Backspace clears."
		return true
	return _bind(InputActions.binding_from(event))


func _bind(e: InputEvent) -> bool:
	if e == null:
		return false
	return _set_slot(e)


## Puts `e` in the slot being captured (null clears it), saves, and names other actions on the same key.
func _set_slot(e: InputEvent) -> bool:
	var action: StringName = _capture[0]
	var slot: int = _capture[1]
	var pad := slot >= SLOTS
	if pad:
		slot -= SLOTS
	_capture = []
	_pending_mod = KEY_NONE
	var keys := InputActions.pad_slots(action) if pad else InputActions.slots(action)
	if e != null:
		for i in range(keys.size() - 1, -1, -1):   # the same key twice in one action: keep one
			if InputActions.event_text(keys[i]) == InputActions.event_text(e):
				keys.remove_at(i)
	if slot < keys.size():
		keys.remove_at(slot)
	if e != null:
		keys.insert(mini(slot, keys.size()), e)
	if pad:
		InputActions.set_pad_slots(action, keys)
	else:
		InputActions.set_slots(action, keys)
	var msg := "%s: %s" % [InputActions.info(action)[2], InputActions.event_label(e) if e != null else "cleared"]
	if e != null:
		var others := PackedStringArray()
		for o in InputActions.users_of(e, action):
			others.append(InputActions.info(o)[2])
		if not others.is_empty():
			msg += ". Also used by: " + ", ".join(others)
	_save(msg)
	return true


func _save(msg: String) -> void:
	var err := InputActions.save_bindings(save_path)
	refresh()
	_status.text = msg if err == "" else "%s. Not saved: %s" % [msg, err]
	_status.add_theme_color_override("font_color", WARN if err != "" or msg.contains("Also used") else Color.WHITE)
