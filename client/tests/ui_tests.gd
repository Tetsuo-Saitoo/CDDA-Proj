extends RefCounted
## Block E3 checks, run by run_tests.gd: fake requests (fields as in contracts/bridge_api.md) go into
## RequestUI, keys and clicks are simulated, and each answer must be the one the sim expects and pass the same
## type checks as CddaSim.answer() (bridge/src/cdda_sim.cpp).

const Main := preload("res://scripts/main.gd")

var _check: Callable
var ui: RequestUI
var answers: Array = []


func run(root: Node, check: Callable) -> void:
	_check = check
	ui = RequestUI.new()
	root.add_child(ui)
	ui.answered.connect(func(a: Dictionary) -> void: answers.append(a))
	_test_text()
	_test_menu()
	_test_long_menu()
	_test_key_and_items()
	_test_item_multi()
	_test_popup()
	_test_string()
	_test_number()
	_test_direction()
	_test_target()
	_test_hostile()
	_test_chargen()
	_test_main_menu()
	_test_world_setup()
	_test_game_over(root)
	_test_options()
	_test_options_page(root)
	_test_cursor_mode()
	_test_hand_buttons()
	_test_gun_modes()
	_test_hints()
	_test_hints_vr()
	_test_busy_note()
	_test_wheel()
	_test_back_out()
	_test_main_hand(root)
	ui.free()
	_test_hands_panel(root)
	_test_item_tile()
	_test_slosh()


func _req(kind: String, fields: Dictionary, id := 7) -> Dictionary:
	var r := {"id": id, "kind": kind, "context": "", "title": "", "text": "", "entries": [],
			"actions": PackedStringArray(), "allow_cancel": true, "max_len": 0, "mode": "", "status": "",
			"origin": Vector3i.ZERO, "cursor": Vector3i.ZERO, "range": 0, "allow_vertical": false,
			"candidates": [], "timed": false, "turn": 1, "paused": false, "pause_reason": ""}
	r.merge(fields, true)
	return r


func _entries(labels: Array, first_id := 0) -> Array:
	var out := []
	for i in labels.size():
		out.append({"id": first_id + i, "label": labels[i], "enabled": true, "description": ""})
	return out


func _show(req: Dictionary) -> bool:
	answers.clear()
	return ui.show_request(req)


func _key(code: Key, shift := false, unicode := 0) -> bool:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	e.shift_pressed = shift
	e.unicode = unicode
	return ui.handle_input(e)


func _expect(expect: Dictionary, what: String) -> void:
	var ok: bool = answers.size() == 1 and answers[0] == expect and well_formed(answers[0])
	_check.call(ok, "%s -> %s" % [what, answers])


func _expect_none(what: String) -> void:
	_check.call(answers.is_empty(), "%s: no answer (%s)" % [what, answers])


## The checks CddaSim.answer() makes before it sends anything.
static func well_formed(a: Dictionary) -> bool:
	if not (a.get("id") is int and a["id"] >= 1):
		return false
	for k: Variant in a:
		var v: Variant = a[k]
		match k:
			"id":
				pass
			"cancel":
				if not v is bool:
					return false
			"action", "text":
				if not v is String or (v as String).to_utf8_buffer().size() > (64 if k == "action" else 16384):
					return false
			"entry":
				if not v is int:
					return false
			"number":   # contracts/ui_requests.md: an int, never beyond the doubles' whole numbers
				if not v is int or absi(v) > (1 << 53) - 1:
					return false
			"picks":
				if not v is Array or (v as Array).size() > 4096:
					return false
				for p: Variant in v:
					if not (p is Array and p.size() == 2 and p[0] is int and p[1] is int and p[1] >= 0):
						return false
			"pos":
				if not v is Vector3i:
					return false
			_:
				return false
	return true


func _test_text() -> void:
	print("ui: colour tags")
	_check.call(CddaText.to_bbcode("<color_red>hot</color> tea") == "[color=#ff0000]hot[/color] tea", "red tag")
	_check.call(CddaText.to_bbcode("<color_c_light_green>ok</color>") == "[color=#00ff00]ok[/color]", "c_ prefix, light_")
	_check.call(CddaText.to_bbcode("<color_ltred>x") == "[color=#ff9696]x[/color]", "short name, closed at end")
	_check.call(CddaText.to_bbcode("<color_white_red>x</color>") == "[color=#ffffff][bgcolor=#ff0000]x[/bgcolor][/color]", "fg_bg")
	_check.call(CddaText.to_bbcode("<good>+1</good> <bad>-1</bad>") == "[color=#006e00]+1[/color] [color=#ff0000]-1[/color]", "info tags")
	_check.call(CddaText.to_bbcode("[img]x[/img]</color>") == "[lb]img]x[lb]/img]", "BBCode escaped, stray close dropped")
	_check.call(CddaText.to_bbcode("<color_nonsense>a</color> <3 <num>") == "<color_nonsense>a <3 <num>", "unknown tags stay text")
	_check.call(CddaText.plain("<color_i_red>a</color><info>b</info>[c]") == "ab[c]", "plain drops tags only")
	_check.call(CddaText.to_bbcode("<color_red>".repeat(100)).count("[/color]") == CddaText.MAX_DEPTH, "nesting capped")
	_check.call(CddaText.to_bbcode("<".repeat(50000)).length() == CddaText.MAX_CHARS, "length capped")


func _test_menu() -> void:
	print("ui: menu")
	var entries := _entries(["<color_yellow>Wait 5 minutes</color>", "Wait 30 minutes", "Sleep"], 10)
	entries[1]["enabled"] = false
	entries[2]["description"] = "Go to <good>sleep</good>."
	var req := _req("menu", {"title": "Wait for how long?", "entries": entries})
	_check.call(_show(req) and ui.visible and ui.widget is ListRequestWidget, "menu shows a list")
	var w := ui.widget as ListRequestWidget
	_check.call(w.rows.size() == 3 and w.filter_edit == null, "3 rows, no filter for a short menu")
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_expect_none("Enter on a disabled entry")
	_key(KEY_DOWN)
	_check.call(w._desc != null and w._desc.text.contains("sleep"), "description of the current entry shows")
	_key(KEY_ENTER)
	_expect({"id": 7, "entry": 12}, "Down Down Enter")
	_check.call(not ui.visible and not ui.is_showing(), "hidden after the answer")
	_check.call(not _key(KEY_ENTER) and answers.size() == 1, "nothing more after answering")

	_show(req)
	_key(KEY_2)
	_expect_none("number key on a disabled entry")
	_key(KEY_1)
	_expect({"id": 7, "entry": 10}, "number key 1")
	_show(req)
	(ui.widget as ListRequestWidget).rows[2].pressed.emit()
	_expect({"id": 7, "entry": 12}, "click on the third row")
	_show(req)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "Esc cancels")
	req["allow_cancel"] = false
	_show(req)
	_key(KEY_ESCAPE)
	_expect_none("Esc when the menu can't be cancelled")
	_check.call(ui.is_showing(), "still showing")


func _test_long_menu() -> void:
	print("ui: long menu with filter")
	var labels := []
	for i in 300:
		labels.append("item %d %s" % [i, ["apple", "<color_red>rock</color>", "pipe"][i % 3]])
	_show(_req("menu", {"entries": _entries(labels, 100), "id": 9}))
	var w := ui.widget as ListRequestWidget
	_check.call(w.filter_edit != null, "filter shows for 300 entries")
	_check.call(w.rows.size() == ListRequestWidget.MAX_ROWS and w._more.visible, "rows capped at %d, '... more' shown" % w.rows.size())
	w.set_filter("ROCK")
	_check.call(w.rows.size() == 100, "filter (any case, tags ignored) leaves 100 rows")
	_key(KEY_PAGEDOWN)
	_key(KEY_DOWN)
	_check.call(w.selected == 11, "PgDn + Down moves 11 rows (%d)" % w.selected)
	_key(KEY_1)
	_expect_none("number keys type into the filter of a long menu")
	_key(KEY_ENTER)
	_expect({"id": 9, "entry": 100 + 34}, "Enter picks the filtered entry's own id")
	_show(_req("menu", {"entries": _entries(labels, 100), "id": 9}))
	w = ui.widget as ListRequestWidget
	w.set_filter("zzz")
	_check.call(w.rows.is_empty() and w._more.text == "(no match)", "no match shows a note")
	_key(KEY_ENTER)
	_expect_none("Enter with nothing shown")
	_key(KEY_ESCAPE)
	_check.call(answers.is_empty() and w.filter_edit.text.is_empty() and w.rows.size() == 200, "first Esc clears the filter")
	_key(KEY_ESCAPE)
	_expect({"id": 9, "cancel": true}, "second Esc cancels")


func _test_key_and_items() -> void:
	print("ui: key, item_select")
	_show(_req("key", {"context": "LOOK", "actions": PackedStringArray(["CONFIRM", "QUIT", "LIST_ITEMS"])}))
	_check.call(ui.widget is ListRequestWidget and (ui.widget as ListRequestWidget).rows.size() == 3, "key lists its actions")
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_expect({"id": 7, "action": "LIST_ITEMS"}, "key answers the action id")
	_show(_req("key", {"context": "RAW_KEY"}))
	_check.call(ui.widget is PopupRequestWidget, "key without actions is 'press any key'")
	_key(KEY_A)
	_expect({"id": 7, "action": " "}, "any key answers a space")
	_show(_req("item_select", {"title": "Eat what?", "entries": _entries(["apple", "bread"])}))
	_key(KEY_DOWN)
	_key(KEY_KP_ENTER)
	_expect({"id": 7, "entry": 1}, "item_select answers the entry")


func _test_item_multi() -> void:
	print("ui: item_multi")
	var req := _req("item_multi", {"title": "Pick up", "entries": _entries(["apple", "rock (12)", "pipe"])})
	_show(req)
	var w := ui.widget as ListRequestWidget
	_check.call(w.count_spin != null, "count box shows")
	_key(KEY_SPACE)
	_key(KEY_DOWN)
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	_check.call(w.count_spin.value == 2.0, "count box follows the current entry")
	_key(KEY_RIGHT, true)
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	_expect({"id": 7, "picks": [[0, 0], [1, 11]]}, "Space ticks (all), Right x2 + Shift+Right - Left = 11")
	_show(req)
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_expect({"id": 7, "picks": [[2, 0]]}, "Enter with nothing ticked takes the current entry")
	_show(req)
	w = ui.widget as ListRequestWidget
	_click(w, 1)
	w.rows[1].mouse_entered.emit()
	w.count_spin.set_value_no_signal(5)
	w.count_spin.value_changed.emit(5.0)   # as when the player types in the box
	_click(w, 0)
	_click(w, 0)
	_key(KEY_ENTER)
	_expect({"id": 7, "picks": [[1, 5]]}, "click ticks, count box sets 5, second click unticks")
	_test_multi_drag()
	_show(req)
	w = ui.widget as ListRequestWidget
	w.toggle_all()
	w.confirm()
	_expect({"id": 7, "picks": [[0, 0], [1, 0], [2, 0]]}, "All ticks everything")
	_show(req)
	_key(KEY_LEFT)
	_key(KEY_TAB)
	_key(KEY_TAB)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "Tab toggles, Esc cancels")


## A left click on list row `row` as Godot gives it to the row: press, then release.
func _click(w: ListRequestWidget, row: int, shift := false) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.shift_pressed = shift
		w.rows[row].gui_input.emit(e)


## Mouse motion with the left button down, at `y` relative to the row pressed (`row`), as Godot sends it there.
func _drag(w: ListRequestWidget, row: int, y: float, held := true) -> void:
	var e := InputEventMouseMotion.new()
	e.position = Vector2(10, y)
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	w.rows[row].gui_input.emit(e)


func _ticked(w: ListRequestWidget) -> Array:
	var out := []
	for id: Variant in w.picks:
		out.append(id)
	out.sort()
	return out


func _test_multi_drag() -> void:
	var req := _req("item_multi", {"title": "Drop", "entries": _entries(["a", "b", "c", "d", "e", "f", "g"])})
	_show(req)
	var w := ui.widget as ListRequestWidget
	for r in w.rows.size():   # laid out as the list would be (no layout pass in a test)
		w.rows[r].position = Vector2(0, r * 40.0)
		w.rows[r].size = Vector2(200, 32)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	w.rows[1].gui_input.emit(down)
	_drag(w, 1, 75.0)   # 30 + 75 = row 3: rows 1..3 ticked, none skipped
	_check.call(_ticked(w) == [1, 2, 3] and w.selected == 3, "drag: a press and a drag over rows tick them all (%s)"
			% [_ticked(w)])
	_drag(w, 1, -100.0)   # above the list: up to the first row
	_check.call(_ticked(w) == [0, 1, 2, 3], "drag: past the top ticks up to the first row (%s)" % [_ticked(w)])
	_drag(w, 1, 500.0, false)   # the button was let go somewhere else: the drag is over
	_drag(w, 1, 150.0)
	_check.call(_ticked(w) == [0, 1, 2, 3], "drag: motion without the button ends it (%s)" % [_ticked(w)])
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	w.rows[1].gui_input.emit(up)
	w.rows[2].gui_input.emit(down)   # a press on a ticked row: the drag unticks
	_drag(w, 2, 40.0)
	w.rows[2].gui_input.emit(up)
	_check.call(_ticked(w) == [0, 1], "drag from a ticked row unticks the rows passed (%s)" % [_ticked(w)])
	_click(w, 5, true)   # Shift+click: rows 2..5 as row 2 is (unticked)
	_check.call(_ticked(w) == [0, 1], "Shift+click sets the run as the last clicked row is (%s)" % [_ticked(w)])
	_click(w, 4)
	_click(w, 6, true)
	_check.call(_ticked(w) == [0, 1, 4, 5, 6], "Shift+click after a tick ticks the run (%s)" % [_ticked(w)])
	answers.clear()
	_key(KEY_ENTER)
	_expect({"id": 7, "picks": [[0, 0], [1, 0], [4, 0], [5, 0], [6, 0]]}, "the ticked rows are taken")
	_show(req)
	w = ui.widget as ListRequestWidget
	_key(KEY_DOWN, true)
	_key(KEY_DOWN, true)
	_check.call(_ticked(w) == [0, 1, 2] and w.selected == 2, "Shift+Down ticks the rows moved over (%s)"
			% [_ticked(w)])
	var dis := _entries(["x", "y", "z"])
	dis[1]["enabled"] = false
	_show(_req("item_multi", {"entries": dis}))
	w = ui.widget as ListRequestWidget
	_click(w, 0)
	_click(w, 2, true)
	_click(w, 1)
	_check.call(_ticked(w) == [0, 2], "a disabled row is never ticked, a click on it does nothing (%s)"
			% [_ticked(w)])
	var dis4 := _entries(["x", "y", "z", "v"])
	dis4[1]["enabled"] = false
	_show(_req("item_multi", {"entries": dis4}))
	w = ui.widget as ListRequestWidget
	_click(w, 0)
	_key(KEY_DOWN, true)   # onto the disabled row: it stays unticked and isn't the anchor
	_click(w, 3, true)
	_check.call(_ticked(w) == [0, 2, 3], "Shift+click after Shift+Down onto a disabled row ticks from the last ticked one (%s)"
			% [_ticked(w)])
	_show(_req("item_select", {"entries": _entries(["p", "q"])}))
	w = ui.widget as ListRequestWidget
	w.press_row(0, true)
	w.set_rows(0, 1, true)
	_check.call(w.picks.is_empty() and answers.is_empty(), "item_select: nothing is ticked by a press or a run")
	w.rows[1].pressed.emit()
	_expect({"id": 7, "entry": 1}, "item_select: a click still picks")


func _test_popup() -> void:
	print("ui: popup")
	var req := _req("popup", {"context": "YESNO", "text": "Really <color_red>eat</color> it?",
			"actions": PackedStringArray(["YES", "NO"])})
	_show(req)
	var w := ui.widget as PopupRequestWidget
	_check.call(w.buttons.size() == 2 and w.buttons[0].text.ends_with("Yes"), "one button per action")
	var n := InputEventKey.new()
	n.keycode = KEY_N
	n.physical_keycode = KEY_N
	n.pressed = true
	var menu_open := [true]   # lambdas capture locals by value: an array they share
	ui.held = func() -> bool: return menu_open[0]
	ui._input(n)   # typing "n" in the F1 menu's item field
	_check.call(answers.is_empty() and ui.visible, "a key while the F1 menu holds the keys doesn't answer the prompt")
	menu_open[0] = false
	ui._input(n)
	ui.held = Callable()
	_expect({"id": 7, "action": "NO"}, "N answers NO")
	_show(req)
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_expect({"id": 7, "action": "YES"}, "Right wraps around, Enter presses")
	_show(req)
	(ui.widget as PopupRequestWidget).buttons[1].pressed.emit()
	_expect({"id": 7, "action": "NO"}, "click")
	_show(req)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "Esc cancels")
	req["allow_cancel"] = false
	_show(req)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "action": "NO"}, "Esc answers NO when the popup can't be cancelled")
	_show(_req("popup", {"text": "You feel hungry.", "actions": PackedStringArray(["CONFIRM"]), "allow_cancel": false}))
	_key(KEY_SPACE)
	_expect({"id": 7, "action": "CONFIRM"}, "message popup: Space confirms")
	_show(_req("not_a_kind", {"title": "How many?"}))
	_check.call(ui.widget is PopupRequestWidget and (ui.widget as PopupRequestWidget).actions.is_empty(), "unknown kind: text only")
	_key(KEY_ENTER)
	_expect_none("unknown kind: Enter")
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "unknown kind: Esc cancels")


func _test_string() -> void:
	print("ui: string")
	var req := _req("string", {"title": "Name", "text": "Name your <info>character</info>", "max_len": 10,
			"entries": [{"id": 0, "label": "Bob", "enabled": true, "description": "default"}]})
	_show(req)
	var w := ui.widget as StringRequestWidget
	_check.call(w.edit.text == "Bob" and w.edit.max_length == 10, "default text, max_len")
	_check.call(not _key(KEY_A), "letters go to the text field")
	_key(KEY_ENTER)
	_expect({"id": 7, "text": "Bob"}, "Enter sends the text")
	_show(req)
	w = ui.widget as StringRequestWidget
	w.edit.text = "A\tB\u0001C\u0085D"
	_key(KEY_ENTER)
	_expect({"id": 7, "text": "ABCD"}, "control characters stripped")
	_show(req)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "Esc cancels")
	_show(_req("string", {"max_len": 0}))
	w = ui.widget as StringRequestWidget
	w.edit.max_length = 0
	w.edit.text = "é".repeat(900)
	w.submit()
	_check.call(answers.size() == 1 and well_formed(answers[0]) and (answers[0]["text"] as String).length() == 512,
			"multi-byte text cut to 1024 bytes")
	_test_text_keys()


## `number` requests: the default in the field, Enter sends it as an int, Esc cancels; Up / Down and -1 / +1 step
## within the range; a text that isn't a whole number in the range isn't sent and the line under the field says
## so; the bridge's re-ask status is shown cleaned; a broken range is taken the right way round.
func _test_number() -> void:
	print("ui: number")
	var req := _req("number", {"title": "How many?", "text": "Drop how many?", "min": 1, "max": 20, "default": 5})
	_show(req)
	var w := ui.widget as NumberRequestWidget
	_check.call(w != null and w.edit.text == "5" and w.lo == 1 and w.hi == 20 and not w.problem.visible
			and w.show_keys == ui.keyboard, "number: a NumberRequestWidget with the default and the range")
	_key(KEY_UP)
	_key(KEY_UP)
	_key(KEY_DOWN)
	_check.call(w.edit.text == "6" and answers.is_empty(), "number: Up / Down step it (%s)" % w.edit.text)
	_key(KEY_ENTER)
	_expect({"id": 7, "number": 6}, "number: Enter sends it as an int")
	_show(req)
	w = ui.widget as NumberRequestWidget
	for bad: String in ["21", "0", "abc", "1.5", "", "- 3", "1e3", "12345678901234567"]:
		w.edit.text = bad
		_key(KEY_ENTER)
	_check.call(answers.is_empty() and w.problem.visible and w.problem.text == "Enter a whole number from 1 to 20.",
			"number: out of range or not a whole number isn't sent; it says why (%s)" % w.problem.text)
	w.edit.text = " +20 "
	_key(KEY_ENTER)
	_expect({"id": 7, "number": 20}, "number: a sign and spaces around are fine")
	_show(req)
	w = ui.widget as NumberRequestWidget
	w.edit.text = "x"
	w.step(1)
	w.step(100)
	_check.call(w.edit.text == "20" and not w.problem.visible, "number: +1 from no number starts at the range, "
			+ "stepping stops at max (%s)" % w.edit.text)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "number: Esc cancels")
	_show(_req("number", {"min": 50, "max": -50, "default": 9.5, "status": "<color_red>enter a whole</color>" + char(7) + " number"}))
	w = ui.widget as NumberRequestWidget
	_check.call(w.lo == -50 and w.hi == 50 and w.edit.text == "0" and w.problem.visible
			and w.problem.text == "enter a whole number", "number: a broken range turned round, a non-whole default "
			+ "dropped, the status cleaned (%s)" % w.problem.text)
	_show(_req("number", {"min": -1e300, "max": INF, "default": -(1 << 60)}))
	w = ui.widget as NumberRequestWidget
	_check.call(w.lo == -NumberRequestWidget.LIMIT and w.hi == NumberRequestWidget.LIMIT
			and w.edit.text == str(-NumberRequestWidget.LIMIT)
			and NumberRequestWidget.range_text(-(1 << 31), (1 << 31) - 1) == "A whole number."
			and NumberRequestWidget.range_text(1, 20) == "A whole number from 1 to 20.",
			"number: huge or infinite limits held to the doubles' whole numbers; the range in words")
	w.edit.text = str(NumberRequestWidget.LIMIT)
	_key(KEY_ENTER)
	_check.call(answers.size() == 1 and well_formed(answers[0]) and answers[0]["number"] == NumberRequestWidget.LIMIT,
			"number: the largest whole number goes through")


## The on-screen keyboard under a text prompt: hidden on screen until the Keyboard button, shown from the start
## with RequestUI.keyboard (the VR panel); Shift gives one capital, Back deletes, typing replaces a selection,
## max_len holds, and the answer is the text typed.
func _test_text_keys() -> void:
	var req := _req("string", {"title": "Name", "max_len": 6,
			"entries": [{"id": 0, "label": "Bob", "enabled": true, "description": "default"}]})
	_show(req)
	var w := ui.widget as StringRequestWidget
	_check.call(w.keys != null and not w.keys.visible and w.keys.keys.size() == 40, "keys: hidden on screen at first")
	w.keys_button.pressed.emit()
	var k := w.keys
	_check.call(k.visible and k.target == w.edit, "keys: the Keyboard button shows them")
	w.edit.select_all()
	k.shift_button.pressed.emit()
	_press(k, "A")
	_press(k, "n")
	_press(k, "x")
	k.back_button.pressed.emit()
	_press(k, "n")
	k.space_button.pressed.emit()
	for c in "123":
		_press(k, c)
	_check.call(w.edit.text == "Ann 12" and not k.shift and k.keys[10].text == "q",
			"keys: Shift for one capital, Back deletes, the selection is replaced, max_len holds (%s)" % w.edit.text)
	w.submit()
	_expect({"id": 7, "text": "Ann 12"}, "keys: the typed text is sent")
	ui.keyboard = true
	_show(req)
	w = ui.widget as StringRequestWidget
	_check.call(w.keys.visible, "keys: shown from the start on the VR panel")
	w.edit.caret_column = 0
	w.keys.back_button.pressed.emit()
	w.keys.target = null
	_press(w.keys, "z")
	_check.call(w.edit.text == "Bob", "keys: Back at the start and no target do nothing")
	ui.keyboard = false
	ui.clear()


## Presses the key labelled `label` on `k`.
func _press(k: TextKeys, label: String) -> void:
	for b in k.keys:
		if b.text == label:
			b.pressed.emit()
			return


func _test_direction() -> void:
	print("ui: direction")
	var req := _req("direction", {"text": "Open where?", "origin": Vector3i(5, 6, 0)})
	_show(req)
	_check.call(ui.widget is DirectionRequestWidget and (ui.widget as DirectionRequestWidget).pad.size() == 9, "3x3 pad")
	_key(KEY_UP)
	_expect({"id": 7, "pos": Vector3i(0, -1, 0)}, "Up = north by default")
	_show(req)
	_key(KEY_KP_3)
	_expect({"id": 7, "pos": Vector3i(1, 1, 0)}, "KP3 = south-east")
	_show(req)
	_key(KEY_PERIOD, false, ord("."))
	_expect({"id": 7, "pos": Vector3i.ZERO}, ". = here")
	_show(req)
	_key(KEY_COMMA, true, ord("<"))
	_expect_none("< without allow_vertical")
	(ui.widget as DirectionRequestWidget).pad[4].pressed.emit()
	_expect({"id": 7, "pos": Vector3i.ZERO}, "click Here")
	req["allow_vertical"] = true
	_show(req)
	_key(KEY_PERIOD, true, ord(">"))
	_expect({"id": 7, "pos": Vector3i(0, 0, -1)}, "> = down with allow_vertical")
	# A camera looking east: ahead is +x, right is +y (south).
	ui.direction_mapper = func(v: Vector2) -> Vector2i: return Vector2i(roundi(v.y), roundi(v.x))
	_show(req)
	_key(KEY_UP)
	_expect({"id": 7, "pos": Vector3i(1, 0, 0)}, "mapper: Up = ahead = east")
	_show(req)
	(ui.widget as DirectionRequestWidget).pad[5].pressed.emit()
	_expect({"id": 7, "pos": Vector3i(0, 1, 0)}, "mapper: click right = south")
	ui.direction_mapper = func(_v: Vector2) -> Vector2i: return Vector2i(5, 0)
	_show(req)
	_key(KEY_LEFT)
	_expect({"id": 7, "pos": Vector3i(-1, 0, 0)}, "a bad mapper result falls back to north-up")
	ui.direction_mapper = Callable()
	_show(req)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "Esc cancels")


func _test_target() -> void:
	print("ui: target")
	var o := Vector3i(100, 200, 0)
	var req := _req("target", {"mode": "fire", "origin": o, "cursor": o, "range": 5, "status": "out_of_range",
			"candidates": [o + Vector3i(4, -2, 0), o + Vector3i(1, 0, 0), o + Vector3i(500, 0, 0), "junk"],
			"actions": PackedStringArray(["AIM", "FIRE", "SWITCH_MODE"])})
	_show(req)
	var w := ui.widget as TargetRequestWidget
	_check.call(w.candidates == [o + Vector3i(1, 0, 0), o + Vector3i(4, -2, 0)], "candidates: nearest first, junk and far ones dropped")
	_check.call(w.action_buttons.size() == 3, "a button per action")
	_key(KEY_TAB)
	_check.call(w.cursor == o + Vector3i(1, 0, 0), "Tab goes to the nearest")
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_expect({"id": 7, "pos": o + Vector3i(4, -2, 0), "action": "FIRE"}, "Tab Tab Enter fires at the second")
	_show(req)
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	_key(KEY_UP)
	_key(KEY_COMMA, true, ord("<"))
	_key(KEY_SPACE)
	_expect({"id": 7, "pos": o + Vector3i(2, -1, 1)}, "arrows and < move the cursor, Space checks the square")
	_show(req)
	_key(KEY_TAB, true)
	_key(KEY_1)
	_expect({"id": 7, "pos": o + Vector3i(4, -2, 0), "action": "AIM"}, "Shift+Tab wraps to the last, 1 presses AIM")
	_show(req)
	w = ui.widget as TargetRequestWidget
	_check.call(ui.set_target_cursor(o + Vector3i(0, 9999, -50)), "set_target_cursor works on a target request")
	_check.call(w.cursor == Vector3i(o.x, o.y + TargetRequestWidget.REACH, -10), "cursor clamped near the origin")
	w.candidate_buttons[0].pressed.emit()
	w.action_buttons[2].pressed.emit()
	_expect({"id": 7, "pos": o + Vector3i(1, 0, 0), "action": "SWITCH_MODE"}, "click a creature, click an action")
	_show(_req("target", {"mode": "look", "origin": o, "cursor": o}))
	_key(KEY_ENTER)
	_expect({"id": 7, "pos": o}, "no actions: Enter checks the square")
	var quiet := [true]
	ui.quiet_target = func() -> bool: return quiet[0]
	_show(req)
	var hidden := not ui.panel_drawn() and ui.visible
	quiet[0] = false
	ui._process(0.0)
	var drawn := ui.panel_drawn()
	quiet[0] = true
	ui._process(0.0)
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "a gun's button aims (quiet_target): the target panel isn't drawn (%s), shows "
			% [hidden] + "again once it isn't the hands' (%s), and Esc still cancels it" % [drawn])
	_check.call(hidden and drawn, "quiet target: hidden, then drawn (%s %s)" % [hidden, drawn])
	_show(_req("menu", {"entries": _entries(["a", "b"], 100)}))
	_check.call(ui.panel_drawn(), "quiet_target only hides a target request: a menu is drawn")
	ui.clear()
	ui.quiet_target = Callable()
	_check.call(not ui.set_target_cursor(o), "set_target_cursor needs a target request")
	_test_target_names(o)


## Candidates named from the snapshot and id tables (main.gd's world_state); names are plain text.
func _test_target_names(o: Vector3i) -> void:
	var tables := IdTables.from_data({"ter": [{"id": "t_null"}], "furn": [], "trap": [], "field": [], "itype": [],
			"mtype": [{"id": "mon_null"}, {"id": "mon_zombie", "name": "zombie"},
			{"id": "mon_odd", "name": "[b]odd[/b]\nthing" + "x".repeat(100)}]})
	_check.call(tables.is_valid(), "target names: test tables (%s)" % tables.error)
	var mon := Snapshot.Creature.MONSTER
	var snap := Snapshot.new()
	for r: Array in [[mon, 1, Vector3i(1, 0, 0), 255, Snapshot.Creature.UNKNOWN],
			[Snapshot.Creature.NPC, 0, Vector3i(4, -2, 0), 100, Snapshot.Creature.FRIENDLY],
			[mon, 2, Vector3i(2, 2, 0), 10, Snapshot.Creature.NEUTRAL], [mon, 99, Vector3i(-5, 0, 0), 0, Snapshot.Creature.HOSTILE]]:
		var c := Snapshot.Creature.new()
		c.kind = r[0]
		c.type = r[1]
		c.pos = o + (r[2] as Vector3i)
		c.hp_frac = r[3]
		c.attitude = r[4]
		snap.creatures.append(c)
	snap.creatures_moved()
	ui.world_state = func() -> Array: return [snap, tables]
	var req := _req("target", {"mode": "fire", "origin": o, "cursor": o, "actions": PackedStringArray(["FIRE"]),
			"candidates": [o + Vector3i(1, 0, 0), o + Vector3i(4, -2, 0), o + Vector3i(2, 2, 0), o + Vector3i(3, 0, 0),
			o + Vector3i(-5, 0, 0)]})
	_show(req)
	var w := ui.widget as TargetRequestWidget
	var texts := []
	for b in w.candidate_buttons:
		texts.append(b.text)
	var odd := "[b]odd[/b] thing" + "x".repeat(TargetRequestWidget.MAX_NAME_CHARS - 16)
	_check.call(texts == ["zombie (hostile, uninjured)   1 E   (1)", odd + " (neutral, nearly dead)   2 S, 2 E   (2)",
			"3 E   (3)", "someone (friendly, heavily injured)   2 N, 4 E   (4)", "creature (hostile, nearly dead)   5 W   (5)"],
			"target names: name, attitude and health per creature; NPCs someone, unknown types creature %s" % [texts])
	var ann := Snapshot.Creature.new()
	ann.kind = Snapshot.Creature.NPC
	ann.name = "Ann Smith"
	ann.attitude = Snapshot.Creature.HOSTILE
	var rex := Snapshot.Creature.new()
	rex.type = 1
	rex.name = "Rex"
	var said := [TargetRequestWidget.creature_text(ann, tables), TargetRequestWidget.creature_text(rex, tables)]
	_check.call(said[0] == "Ann Smith (hostile, uninjured)" and (said[1] as String).begins_with("zombie ("),
			"target names: an NPC by the snapshot's name; a monster by its type %s" % [said])
	var cols := []
	for b in w.candidate_buttons:
		cols.append(b.get_theme_color("font_color") if b.has_theme_color_override("font_color") else null)
	_check.call(cols == [TargetRequestWidget.HOSTILE_TEXT, null, null, TargetRequestWidget.FRIENDLY_TEXT,
			TargetRequestWidget.HOSTILE_TEXT], "target names: hostile red, friendly green, others plain")
	_check.call(TargetRequestWidget.health_words(204) == "lightly injured" and TargetRequestWidget.health_words(-3) == "nearly dead",
			"target names: health in words")
	for bad: Callable in [func() -> Variant: return ["x", 5], func() -> Variant: return null,
			func() -> Variant: return [tables, snap], Callable()]:
		ui.world_state = bad
		_show(req)
		w = ui.widget as TargetRequestWidget
		_check.call(w.candidate_buttons[0].text == "1 E   (1)", "target names: a bad world state names nothing")
	ui.world_state = Callable()
	ui.clear()


func _test_hostile() -> void:
	print("ui: malformed requests")
	_check.call(not _show({}), "empty request refused")
	_check.call(not _show(_req("menu", {"id": "7"})), "string id refused")
	_check.call(not _show(_req("menu", {"id": 0})), "id 0 refused")
	_check.call(not _show(_req("menu", {"kind": 5})), "kind not a string refused")
	_check.call(_show(_req("menu", {"id": 3.0, "entries": _entries(["a"])})), "integral float id accepted")
	_key(KEY_ENTER)
	_expect({"id": 3, "entry": 0}, "and answered as int")
	var junk := [5, "x", {"id": "1", "label": "bad id"}, {"id": 1.5, "label": "fraction"},
			{"id": 4, "label": 42, "enabled": "yes"}, {"label": "no id"}]
	_show(_req("item_select", {"entries": junk, "title": 12, "text": null}))
	var w := ui.widget as ListRequestWidget
	_check.call(w.items.size() == 1 and w.items[0]["id"] == 4 and w.items[0]["label"] == "" and w.items[0]["enabled"],
			"bad entries skipped, bad fields defaulted")
	_show(_req("key", {"actions": ["OK", "", 7, "X".repeat(65)]}))
	_check.call((ui.widget as ListRequestWidget).items.size() == 1, "empty, non-string and over-long actions dropped")
	_show(_req("menu", {"entries": _entries(["x".repeat(5000)])}))
	_check.call(((ui.widget as ListRequestWidget).items[0]["label"] as String).length() == RequestWidget.MAX_LABEL, "labels capped")
	_show(_req("menu", {"entries": _entries(["a", "b"]), "allow_cancel": "no"}))
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "allow_cancel of the wrong type counts as allowed")
	var many := []
	for i in 5000:
		many.append({"id": i, "label": "x", "enabled": true, "description": ""})
	_show(_req("item_multi", {"entries": many}))
	w = ui.widget as ListRequestWidget
	_check.call(w.items.size() == RequestWidget.MAX_ENTRIES, "entries capped at %d" % RequestWidget.MAX_ENTRIES)
	for it: Dictionary in w.items:
		w.picks[it["id"]] = 0
	w.confirm()
	_check.call(answers.size() == 1 and well_formed(answers[0]) and (answers[0]["picks"] as Array).size() == 4096,
			"picks capped at 4096")
	_show(_req("menu", {"entries": _entries(["a"])}))
	_show(_req("popup", {"actions": PackedStringArray(["CONFIRM"]), "id": 8}))
	_key(KEY_ENTER)
	_expect({"id": 8, "action": "CONFIRM"}, "a new request replaces the old one")
	ui.clear()
	_check.call(not ui.visible and not _key(KEY_ENTER), "clear hides and ignores keys")


## The live hands panel: text and level from get_held() data, junk clamped.
func _test_hands_panel(root: Node) -> void:
	var can := {"id": "jerrycan", "name": "plastic jerrycan", "liquid": "gasoline", "ml": 1300, "capacity_ml": 10000}
	_check.call(HandsPanel.hand_text("Left", can) == "Left: plastic jerrycan - gasoline 1.3 / 10.0 L",
			"hands: container text (%s)" % HandsPanel.hand_text("Left", can))
	_check.call(HandsPanel.hand_text("Right", {"name": "rubber hose", "ml": 0, "capacity_ml": 0}) == "Right: rubber hose",
			"hands: plain item")
	_check.call(HandsPanel.hand_text("Left", {}) == "Left: -", "hands: empty hand")
	_check.call(is_equal_approx(HandsPanel.fill_ratio(can), 0.13), "hands: fill ratio")
	_check.call(HandsPanel.fill_ratio({"name": "x", "ml": 99999, "capacity_ml": 10}) == 1.0
			and HandsPanel.fill_ratio({"name": "x", "ml": -5, "capacity_ml": 10}) == 0.0
			and HandsPanel.fill_ratio({"name": "x", "ml": "lots", "capacity_ml": [1]}) == -1.0, "hands: junk clamped")
	var panel := HandsPanel.new()
	root.add_child(panel)
	panel.show_held({"seq": 3, "main": {"name": "rubber hose"}, "off": can, "activity": "ACT_FILL_LIQUID"})
	_check.call(panel.visible, "hands: panel shows while something is held")
	panel.show_held({"seq": 4, "main": {}, "off": "junk", "activity": 5})
	_check.call(not panel.visible, "hands: hidden with empty hands (junk off hand ignored)")
	panel.free()
	# Live item tiles behind the held items, by the hand's uid.
	var uids := [{"uid": 7}, {"uid": 7.0}, {}, {"uid": 0}, {"uid": -3}, {"uid": "7"}, {"uid": 1.5}, {"uid": INF},
			{"uid": NAN}, {"uid": 1e30}].map(func(h: Dictionary) -> int: return HandsPanel.uid_of(h))
	_check.call(uids == [7, 7, 0, 0, 0, 0, 0, 0, 0, 0], "hands: a held uid is a whole number above 0, else none %s" % [uids])
	var jug := {"level": 0.5, "sloshes": true, "liquid": Color(0.2, 0.4, 1.0), "temp": ItemLook.Temp.NORMAL}
	var states := {7: jug, 8: {"level": -1.0, "grime": 0.4}, 9: "junk"}
	panel = HandsPanel.new()
	panel.tile_of = func(uid: int) -> Variant: return states.get(uid, {})
	root.add_child(panel)
	var jug_hand := {"name": "jug", "uid": 7, "ml": 500, "capacity_ml": 1000}
	panel.show_held({"seq": 5, "main": jug_hand, "off": {"name": "gun", "uid": 8}})
	var jug_row: Dictionary = panel._rows[1]   # right-handed: the main hand on the right
	var gun_row: Dictionary = panel._rows[0]
	var jt := jug_row["tile"] as ItemTileView
	_check.call(jt != null and jt.uid == 7 and jt.slosh != null and (jug_row["box"] as Node).get_child(0) == jt
			and (gun_row["tile"] as ItemTileView) != null and (gun_row["tile"] as ItemTileView).slosh == null,
			"hands: each held item with a state gets its tile behind its line; a jug's liquid sloshes")
	_check.call(not (jug_row["bar"] as ProgressBar).visible, "hands: the tile shows how full; no bar besides")
	panel.show_held({"seq": 6, "main": jug_hand, "off": {"name": "gun", "uid": 8}, "activity": "ACT_FILL_LIQUID"})
	_check.call(jug_row["tile"] == jt and (jug_row["bar"] as ProgressBar).visible,
			"hands: the same state keeps its tile; the bar shows while a fill runs")
	jt.kick()
	states[7] = {"level": 0.75, "sloshes": true, "liquid": Color(0.2, 0.4, 1.0), "temp": ItemLook.Temp.NORMAL}
	panel.refresh_tiles()
	var jt2 := jug_row["tile"] as ItemTileView
	_check.call(jt2 != null and jt2 != jt and is_equal_approx(float(jt2.tile["level"]), 0.75) and jt2.slosh == jt.slosh,
			"hands: a new state replaces the tile, its moving surface goes on")
	panel.show_held({"seq": 7, "main": {"name": "jug", "uid": 9}, "off": {"name": "rock"}})
	_check.call(jug_row["tile"] == null and gun_row["tile"] == null and (jug_row["box"] as Node).get_child_count() == 1,
			"hands: a junk state, or no uid (an older bridge): no tile")
	ItemTileView._carried.clear()
	panel.free()
	# VR: the same data on a controller, label plus a level gauge.
	var vh := VrHeld.new("Left")
	root.add_child(vh)
	vh.show_hand(can, true)
	_check.call(vh.visible and is_equal_approx(vh.ratio, 0.13), "hands: VR gauge at the can's level")
	vh.show_hand({"name": "rubber hose"}, false)
	_check.call(vh.visible and vh.ratio == -1.0, "hands: VR plain item, no gauge")
	vh.show_hand({}, false)
	_check.call(not vh.visible, "hands: VR empty hand hidden")
	vh.free()


## Live item tiles, slice 1: ItemTile from a state [temp, rot, fill, fill_type, see_through, fill_ml, dirt] (values
## and colours as ItemLook / GunGrime say); a missing or hostile state shows nothing; ItemTileView takes no mouse.
func _test_item_tile() -> void:
	var t := IdTables.from_data({"generation": 1, "ter": [{"id": "t_null"}], "furn": [], "trap": [], "field": [],
			"itype": [{"id": ""}, {"id": "juice", "name": "orange <color_red>juice</color>", "color": "c_yellow"},
			{"id": "odd"}]})
	_check.call(t.is_valid(), "tile: test tables load (%s)" % t.error)
	var jug := ItemTile.of(PackedInt32Array([ItemLook.Temp.COLD, -1, 250, 1, 1, 250, -1]), t)
	var cold: Color = jug["temp_color"]
	_check.call(is_equal_approx(jug["level"], 0.25) and jug["amount"] == "250 ml" and jug["see_through"]
			and jug["liquid"] == CddaPalette.NAMED["yellow"] and jug["contents"] == "orange juice"
			and jug["temp"] == ItemLook.Temp.COLD and Color(cold, 1.0) == Color(ItemLook.COLD_TINT, 1.0) and cold.a > 0.0
			and jug["rot"] == -1 and (jug["rot_color"] as Color).a == 0.0 and jug["grime"] == -1.0 and ItemTile.shows(jug),
			"tile: a cold jug a quarter full of juice, 250 ml, in the juice's colour (%s)" % [jug])
	_check.call(ItemTile.words(jug) == "Cold\n250 ml orange juice, 25% full", "tile: in words (%s)" % ItemTile.words(jug).replace("\n", " | "))
	var big := ItemTile.of(PackedInt32Array([0, -1, 1000, 2, 0, 1500, -1]), t)
	var plain := ItemTile.of([0, -1, 600, 1, 0, 600, -1], null)
	_check.call(big["level"] == 1.0 and big["amount"] == "1.5 L" and not big["see_through"]
			and big["liquid"] == ItemLook.LIQUID_DEFAULT and big["contents"] == "odd" and big["temp"] == ItemLook.Temp.NORMAL
			and (big["temp_color"] as Color).a == 0.0 and plain["liquid"] == ItemLook.LIQUID_DEFAULT
			and plain["contents"] == "" and plain["amount"] == "600 ml",
			"tile: full, litres; no colour or no tables: the default liquid colour (%s)" % [big])
	var texts := [0, -5, 1, 999, 1000, 1049, 1050, 1949, 10000, 123456, ItemLook.ML_MAX, ItemLook.ML_MAX + 1].map(
			func(ml: int) -> String: return ItemTile.amount_text(ml))
	_check.call(texts == ["", "", "1 ml", "999 ml", "1 L", "1 L", "1.1 L", "1.9 L", "10 L", "123.5 L", "100000 L", ""],
			"tile: amount text in ml below a litre, then to a tenth of a litre %s" % [texts])
	var frozen := ItemTile.of(PackedInt32Array([ItemLook.Temp.FROZEN, 0, -1, 0, 0, -1, -1]), t)
	var hot := ItemTile.of(PackedInt32Array([ItemLook.Temp.HOT, -1, -1, 0, 0, -1, -1]), t)
	_check.call(frozen["temp"] == ItemLook.Temp.FROZEN and Color(frozen["temp_color"], 1.0) == Color(ItemLook.FROST, 1.0)
			and hot["temp"] == ItemLook.Temp.HOT and Color(hot["temp_color"], 1.0) == Color(ItemLook.HEAT, 1.0)
			and (frozen["temp_color"] as Color).a > cold.a and frozen["level"] == -1.0 and frozen["amount"] == ""
			and ItemTile.words(hot) == "Hot", "tile: frozen and hot edges in ItemLook's colours, frozen the strongest")
	var old := ItemTile.of(PackedInt32Array([0, 950, -1, 0, 0, -1, -1]), t)
	_check.call(frozen["rot"] == 0 and frozen["rot_color"] == ItemLook.FRESH_COLOR and old["rot"] == 950
			and old["rot_color"] == ItemLook.rot_color(950) and ItemTile.shows(old)
			and ItemTile.words(old) == "Spoilage 95% (old)" and ItemTile.words(frozen) == "Frozen\nSpoilage 0% (fresh)",
			"tile: spoilage in rot_color for things that rot (%s)" % ItemTile.words(old))
	var gun := ItemTile.of(PackedInt32Array([0, -1, -1, 0, 0, -1, 4000]), t)
	var clean := ItemTile.of(PackedInt32Array([0, -1, -1, 0, 0, -1, 0]), t)
	_check.call(is_equal_approx(gun["grime"], GunGrime.grime_for(4000)) and is_equal_approx(gun["grime"], 0.4)
			and ItemTile.shows(gun) and ItemTile.words(gun) == "Fouling 40%" and clean["grime"] == 0.0
			and not ItemTile.shows(clean), "tile: a fouled gun's grime as its model shows it; a clean one shows nothing")
	var none := ItemTile.of(null, null)
	var empty_pack := ItemTile.of(PackedInt32Array([0, -1, 0, 0, 0, 0, -1]), t)
	var missing := [ItemTile.of(PackedInt32Array(), t), ItemTile.of({}, t), ItemTile.of("x", t),
			ItemTile.of(PackedInt32Array([1, 2, 3]), t), ItemTile.of([0, -1, 500, 1, 1, 500], t)]
	var newer := ItemTile.of(PackedInt32Array([0, -1, 0, 0, 0, 0, -1, 1]), t)   # a newer bridge's column after them
	_check.call(none["level"] == -1.0 and none["amount"] == "" and none["rot"] == -1 and none["grime"] == -1.0
			and none["temp"] == ItemLook.Temp.NORMAL and not ItemTile.shows(none) and ItemTile.words(none) == ""
			and missing.all(func(m: Dictionary) -> bool: return m == none)
			and empty_pack["level"] == 0.0 and empty_pack["amount"] == "" and not ItemTile.shows(empty_pack)
			and newer == empty_pack,
			"tile: no state, or too short: nothing; an empty container: level 0, no amount, nothing drawn; more "
			+ "columns (item::active) read the same")
	var out_of_range := ItemTile.of(PackedInt32Array([9, 5000, 1500, 0x7fffffff, 3, 250, 20000]), t)
	var bad_type := ItemTile.of([0, -1, 500, -4, 0, ItemLook.ML_MAX + 1, -1], t)
	var junk := ItemTile.of(["hot", 1.5, "250", [1], {}, INF, NAN], t)
	var floats := ItemTile.of([1.0, 100.0, 500.0, 1.0, 1.0, 500.0, -1.0], t)
	_check.call(out_of_range == none and junk == none and bad_type["level"] == 0.5 and bad_type["amount"] == ""
			and bad_type["liquid"] == ItemLook.LIQUID_DEFAULT and bad_type["contents"] == ""
			and floats["temp"] == ItemLook.Temp.HOT and floats["rot"] == 100 and floats["level"] == 0.5
			and floats["amount"] == "500 ml" and floats["see_through"] and floats["contents"] == "orange juice",
			"tile: out of range or wrong types show nothing; whole floats count (%s, %s)" % [out_of_range, junk])
	var jar := ItemTile.of(PackedInt32Array([0, -1, 0, 0, 1, 0, -1]), t)
	var tin := ItemTile.of(PackedInt32Array([ItemLook.Temp.COLD, -1, 0, 0, 0, 0, -1]), t)
	_check.call(ItemTile.shows(jar) and jar["level"] == 0.0 and jar["see_through"] and jar["amount"] == ItemTile.EMPTY_TEXT
			and ItemTile.words(jar) == "Empty, see-through" and not jar["sloshes"] and tin["amount"] == ""
			and ItemTile.words(tin) == "Cold\nEmpty" and ItemTile.shows(tin),
			"tile: an empty see-through container shows its glass and \"empty\"; an empty opaque one only says so in words")
	var sn := Snapshot.new()
	sn.item_states = {5: PackedInt32Array([ItemLook.Temp.COLD, -1, 250, 1, 1, 250, -1]),
			6: PackedInt32Array([0, -1, 0, 0, 0, 0, -1])}
	_check.call(ItemTile.for_item(sn, t, 5)["temp"] == ItemLook.Temp.COLD and ItemTile.for_item(sn, t, 6).is_empty()
			and ItemTile.for_item(sn, t, 4).is_empty() and ItemTile.for_item(null, t, 5).is_empty()
			and ItemTile.for_item(sn, t, 0).is_empty(),
			"tile: an item's tile from the snapshot; none for no state, nothing to show, no snapshot or no uid")
	var tv := ItemTileView.new(gun, -INF)
	_check.call(tv.mouse_filter == Control.MOUSE_FILTER_IGNORE and tv.focus_mode == Control.FOCUS_NONE and tv.inset == 0.0,
			"tile: the view takes no mouse input or focus")
	tv.free()


## Live item tiles, slice 2: Slosh is a damped spring back to level; a liquid's tile (drawn "~") sloshes from
## stir() and kick(), anything else doesn't; stirs while hidden aren't saved up; a surface still moving when its
## row goes carries on in the item's next row (soon after only).
func _test_slosh() -> void:
	var s := Slosh.new()
	s.push(NAN)
	s.push(INF)
	_check.call(not s.moving() and s.tilt == 0.0 and s.vel == 0.0, "slosh: still at first; NaN or infinite shoves ignored")
	s.push(3.0)
	var peak := 0.0
	var frames := 0
	while s.step(1.0 / 60.0) and frames < 600:
		peak = maxf(peak, absf(s.tilt))
		frames += 1
	_check.call(peak > 0.1 and peak <= 1.0 and s.tilt == 0.0 and s.vel == 0.0 and frames < 600,
			"slosh: a shove tilts it, then it settles back to level (%d frames, peak %.2f)" % [frames, peak])
	s.push(1000.0)
	_check.call(s.vel == Slosh.MAX_VEL, "slosh: speed capped")
	var a := Slosh.new()
	var b := Slosh.new()
	a.push(3.0)
	b.push(3.0)
	a.step(10.0)
	b.step(Slosh.MAX_DT)
	var held := a.tilt
	a.step(NAN)
	a.step(-1.0)
	_check.call(a.tilt == b.tilt and a.tilt != 0.0 and a.tilt == held, "slosh: a long frame counts as MAX_DT; NaN or negative steps do nothing")
	var t := IdTables.from_data({"generation": 1, "ter": [{"id": "t_null"}], "furn": [], "trap": [], "field": [],
			"itype": [{"id": ""}, {"id": "juice", "symbol": "~", "category": "drinks"}, {"id": "water", "symbol": "!",
			"category": "food", "phase": "liquid"}, {"id": "flour", "symbol": "%", "category": "food"},
			{"id": "wax", "symbol": "~", "phase": "solid"}]})
	var juice := ItemTile.of(PackedInt32Array([0, -1, 500, 1, 1, 250, -1]), t)
	var water := ItemTile.of(PackedInt32Array([0, -1, 500, 2, 0, 250, -1]), t)
	var flour := ItemTile.of(PackedInt32Array([0, -1, 500, 3, 0, 250, -1]), t)
	var dry := ItemTile.of(PackedInt32Array([0, -1, 0, 1, 1, 0, -1]), t)
	var wax := ItemTile.of(PackedInt32Array([0, -1, 500, 4, 0, 250, -1]), t)
	var ice := ItemTile.of(PackedInt32Array([ItemLook.Temp.FROZEN, -1, 500, 2, 0, 250, -1]), t)
	_check.call(juice["sloshes"] and water["sloshes"] and not flour["sloshes"] and not dry["sloshes"] and not wax["sloshes"]
			and not ice["sloshes"] and not ItemTile.of(null, t)["sloshes"],
			"slosh: liquids by phase (no phase: drawn \"~\") slosh, whatever the category; a solid \"~\", frozen water, "
			+ "flour, an empty jug or no state don't")
	var jv := ItemTileView.new(juice)
	var fv := ItemTileView.new(flour)
	var full_but_flagged := ItemTileView.new({"sloshes": true, "level": 0.0})
	_check.call(jv.slosh != null and fv.slosh == null and full_but_flagged.slosh == null,
			"slosh: only a liquid with something in it gets a surface")
	var before := ItemTileView.stirred
	ItemTileView.stir(NAN)
	ItemTileView.stir(1000.0)
	_check.call(ItemTileView.stirred == before + ItemTileView.STIR_MAX, "slosh: a stir is capped; NaN ignored")
	jv.tick(1.0 / 60.0)
	fv.tick(1.0 / 60.0)
	_check.call(jv.slosh.moving() and absf(jv.slosh.tilt) > 0.0, "slosh: a stir moves a liquid's surface")
	var hidden := ItemTileView.new(juice)
	ItemTileView.stir(2.0)
	hidden._process(1.0 / 60.0)   # not in the tree: hidden
	hidden.tick(1.0 / 60.0)
	_check.call(not hidden.slosh.moving(), "slosh: stirs while hidden are not saved up")
	hidden.kick(NAN)
	_check.call(not hidden.slosh.moving(), "slosh: a NaN kick does nothing")
	hidden.kick()
	fv.kick()
	_check.call(hidden.slosh.moving() and fv.slosh == null, "slosh: a kick shoves that tile alone; nothing for one that doesn't slosh")
	ItemTileView._carried.clear()
	var moving := ItemTileView.new(juice, 0.0, 7)
	moving.kick()
	moving._exit_tree()   # its row went (a rebuild)
	var again := ItemTileView.new(juice, 0.0, 7)
	var other := ItemTileView.new(juice, 0.0, 8)
	_check.call(again.slosh == moving.slosh and other.slosh != moving.slosh and not other.slosh.moving()
			and not ItemTileView._carried.has(7), "slosh: a moving surface carries on in its item's next row, once")
	var still := ItemTileView.new(juice, 0.0, 9)
	still._exit_tree()
	ItemTileView._carried[10] = [moving.slosh, Time.get_ticks_msec() - ItemTileView.CARRY_MS - 1]
	var late := ItemTileView.new(juice, 0.0, 10)
	_check.call(not ItemTileView._carried.has(9) and late.slosh != moving.slosh and not ItemTileView._carried.has(10),
			"slosh: a still surface isn't kept; a stale one isn't picked up")
	for i in ItemTileView.MAX_CARRIED:
		ItemTileView._carried[100 + i] = [Slosh.new(), 0]
	moving._exit_tree()
	_check.call(ItemTileView._carried.size() == 1, "slosh: the carried surfaces are bounded")
	ItemTileView._carried.clear()
	for v: ItemTileView in [jv, fv, full_but_flagged, hidden, moving, again, other, still, late]:
		v.free()


# --- Character creation and main menu ------------------------------------------------------------------

const CATALOG := {
	"version": 1, "pool": "multi_pool", "enforce_points": true, "stat_pool": 38, "trait_pool": 0,
	"skill_pool": 2, "max_trait_points": 12, "min_stat": 4, "max_stat": 14, "high_stat": 12, "max_skill": 10,
	"skill_costs": [0, 1, 1, 2, 4, 6, 9, 12, 16, 20, 25], "min_age": 16, "max_age": 55, "min_height": 145,
	"max_height": 200, "max_name": 64, "default_scenario": "evacuee", "templates": ["Old hero", "../evil"],
	"template_choices": {"Old hero": {"scenario": "evacuee", "profession": "cop", "backgrounds": ["hobby_x"],
			"str": 12, "dex": 8, "int": 8, "per": 8, "traits": ["FAST", "SLOW", "NOPE"], "skills": {"gun": 3},
			"name": "Hero", "male": false, "age": 40, "height": 160}},
	"scenarios": [
		{"id": "evacuee", "name": "Evacuee", "description": "You <color_red>ran</color>.", "points": 0,
			"start_name": "Shelter", "default_background": true, "professions": ["unemployed", "cop"],
			"backgrounds": ["adult_basic_background", "hobby_x"], "extra_traits": [],
			"forbidden_traits": ["SLOW"], "locked_traits": []},
		{"id": "lab", "name": "Lab", "description": "", "points": -1, "start_name": "Lab",
			"default_background": false, "professions": ["cop"], "backgrounds": [],
			"extra_traits": ["MUTANT"], "forbidden_traits": [], "locked_traits": ["SCIENCE"]},
	],
	"professions": [
		{"id": "unemployed", "name": "Unemployed", "name_female": "Unemployed", "description": "", "points": 0,
			"locked_traits": [], "skills": {}},
		{"id": "cop", "name": "Policeman", "name_female": "Policewoman", "description": "", "points": 2,
			"locked_traits": ["TOUGH"], "skills": {"gun": 2}},
	],
	"backgrounds": [
		{"id": "adult_basic_background", "name": "Basic", "name_female": "", "description": "", "points": 0,
			"locked_traits": [], "skills": {}},
		{"id": "hobby_x", "name": "Hobby", "name_female": "", "description": "", "points": 1,
			"locked_traits": [], "skills": {}},
	],
	"traits": [
		{"id": "FAST", "name": "Fast", "description": "", "points": 2, "starting": true, "cancels": ["SLOW"],
			"types": []},
		{"id": "SLOW", "name": "Slow", "description": "", "points": -2, "starting": true, "cancels": ["FAST"],
			"types": []},
		{"id": "TOUGH", "name": "Tough", "description": "", "points": 3, "starting": true, "cancels": [],
			"types": []},
		{"id": "MUTANT", "name": "Mutant", "description": "", "points": 1, "starting": false, "cancels": [],
			"types": []},
		{"id": "SCIENCE", "name": "Science", "description": "", "points": 0, "starting": false, "cancels": [],
			"types": []},
		"junk", {"id": 5}, {"id": ""},
	],
	"skills": [{"id": "gun", "name": "Gun", "description": ""}, {"id": "melee", "name": "Melee",
			"description": ""}],
}


func _test_chargen() -> void:
	var c := Chargen.parse(JSON.stringify(CATALOG))
	_check.call(c.ok, "chargen: catalog parses")
	_check.call(c.scenario == "evacuee" and c.profession == "unemployed",
			"chargen: default scenario and its cheapest profession")
	_check.call(c.picked_backgrounds == (["adult_basic_background"] as Array[String]), "chargen: default background")
	_check.call(c.traits.size() == 5, "chargen: bad trait entries skipped")
	_check.call(c.listed_traits().size() == 3, "chargen: only starting traits outside the lab")
	_check.call(not c.trait_blocker("SLOW").is_empty(), "chargen: forbidden trait blocked")
	_check.call(c.toggle_trait("FAST") and c.trait_points_used() == 2, "chargen: trait costs points")
	_check.call(c.points_left() == 38 + 2 - 32 - 2, "chargen: points left")
	_check.call(not c.set_profession("nobody") and c.set_profession("cop"), "chargen: profession checked")
	_check.call(c.locked_traits() == (["TOUGH"] as Array[String]) and c.trait_points_used() == 2,
			"chargen: profession trait locked and free")
	_check.call(not c.set_stat("str", 15) and c.set_stat("str", 14), "chargen: stat range")
	_check.call(c.stat_points_used() == 14 + 2 + 24, "chargen: high stats cost double")
	_check.call(c.problem() == "not enough points", "chargen: overspending caught")
	c.set_stat("str", 8)
	_check.call(c.set_skill("melee", 1) and not c.set_skill("nope", 1) and not c.set_skill("gun", 11),
			"chargen: skills checked")
	_check.call(c.problem().is_empty(), "chargen: valid now: " + c.problem())
	c.set_name("  Ann  ")
	var a: Variant = JSON.parse_string(c.answer_json())
	_check.call(a is Dictionary and a["scenario"] == "evacuee" and a["profession"] == "cop"
			and a["traits"] == ["FAST"] and int(a["skills"]["melee"]) == 1 and a["name"] == "Ann",
			"chargen: answer JSON %s" % a)
	_check.call(c.set_scenario("lab") and c.profession == "cop" and c.picked_backgrounds.is_empty()
			and c.picked_traits.is_empty(), "chargen: scenario change resets")
	_check.call(c.listed_traits().size() == 4 and c.locked_traits().has("SCIENCE"),
			"chargen: scenario extra and locked traits")
	_check.call(c.templates == (["Old hero"] as Array[String]), "chargen: bad template names dropped")
	var ta: Variant = JSON.parse_string(c.template_answer("Old hero"))
	_check.call(ta is Dictionary and ta["template"] == "Old hero" and c.template_answer("../evil") == "",
			"chargen: template answer")
	var c2 := Chargen.parse(JSON.stringify(CATALOG))
	var skipped := c2.load_template_choices("Old hero")
	_check.call(c2.profession == "cop" and c2.stats["str"] == 12 and c2.picked_traits == (["FAST"] as Array[String])
			and c2.skill_levels.get("gun") == 3 and c2.char_name == "Hero" and not c2.male and c2.age == 40
			and c2.picked_backgrounds == (["hobby_x"] as Array[String]),
			"chargen: template opened for editing")
	_check.call(skipped.size() == 2, "chargen: template's forbidden and unknown traits reported (%s)" % skipped)
	_check.call(c2.load_template_choices("../evil").size() == 1, "chargen: unlisted template not opened")
	var da: Variant = JSON.parse_string(c2.delete_answer("Old hero"))
	_check.call(da is Dictionary and da["delete_template"] == "Old hero" and c2.delete_answer("x") == "",
			"chargen: delete answer")
	c.save_template = "bad/name"
	_check.call(not c.problem().is_empty(), "chargen: bad save-template name caught")
	c.save_template = "My char"
	_check.call(c.problem().is_empty() and JSON.parse_string(c.answer_json())["save_template"] == "My char",
			"chargen: save_template sent")
	_check.call(not Chargen.parse("[1]").ok and not Chargen.parse("{}").ok, "chargen: bad catalogs refused")

	# The widget, through RequestUI.
	_check.call(_show(_req("chargen", {"text": JSON.stringify(CATALOG), "status": "bad name"})),
			"chargen widget: shows")
	var w := ui.widget as ChargenRequestWidget
	_check.call(w != null and w.status_label.text.contains("bad name"), "chargen widget: sim status shown")
	_check.call(w.pick("Profession", 1) and w.model.profession == "cop", "chargen widget: pick profession")
	_check.call(not w.pick("Traits", 99), "chargen widget: bad index ignored")
	w.change_stat("int", 1)
	_check.call(w.model.stats["int"] == 9, "chargen widget: stat button")
	w.model.char_name = "[img]res://x.tres[/img][font=x]"
	w.refresh_points()
	_check.call(not w._summary.text.contains("[img]") and not w._summary.text.contains("[font")
			and w._summary.text.contains("[lb]img]"), "chargen widget: names are text, not markup")
	var e := InputEventKey.new()
	e.keycode = KEY_ENTER
	e.pressed = true
	e.ctrl_pressed = true
	ui.handle_input(e)
	_check.call(answers.size() == 1 and well_formed(answers[0]) and answers[0]["text"].contains("\"cop\""),
			"chargen widget: Ctrl+Enter sends %s" % [answers])
	_show(_req("chargen", {"text": JSON.stringify(CATALOG)}))
	w = ui.widget as ChargenRequestWidget
	_check.call(w.edit_template(0) and w.model.profession == "cop" and answers.is_empty(),
			"chargen widget: edit a template sends nothing")
	_check.call(not w.delete_template(0) and answers.is_empty(), "chargen widget: first Delete only asks")
	_check.call(w.delete_template(0) and answers.size() == 1 and answers[0]["text"].contains("delete_template"),
			"chargen widget: second Delete sends")
	_show(_req("chargen", {"text": JSON.stringify(CATALOG)}))
	w = ui.widget as ChargenRequestWidget
	_check.call(w.start_template(0) and answers.size() == 1 and answers[0]["text"].contains("Old hero"),
			"chargen widget: start from template")
	_show(_req("chargen", {"text": "not json"}))
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "chargen widget: bad catalog can still cancel")


func _test_main_menu() -> void:
	var m := MainMenu.new()
	ui.add_child(m)
	var got := []
	m.new_game.connect(func(w: String, f: bool, c: bool, ws: bool) -> void: got.append(["new", w, f, c, ws]))
	m.load_game.connect(func(w: String, s: String) -> void: got.append(["load", w, s]))
	m.setup(PackedStringArray(["World", "bad/name", "Other"]),
			func(w: String) -> PackedStringArray: return PackedStringArray(["Ann"]) if w == "Other" else PackedStringArray())
	_check.call(m.worlds == PackedStringArray(["World", "Other"]), "menu: path-like world names dropped")
	_check.call(m.suggested_world() == "World2", "menu: suggests a free world name")
	_check.call(MainMenu.world_name_ok("a_b-1") and not MainMenu.world_name_ok("../x")
			and not MainMenu.world_name_ok(""), "menu: world name rule")
	var opts := [0]
	m.options_requested.connect(func() -> void: opts[0] += 1)
	m.show_page("main")
	for b: Node in m._box.get_children():
		if b is Button and (b as Button).text == "Options (F1)":
			(b as Button).pressed.emit()
	_check.call(opts[0] == 1, "menu: the Options (F1) button asks for the F1 menu")
	m.show_page("credits")
	_check.call(m.page == "credits" and m._box.get_child_count() >= 4, "menu: credits page")
	m.show_page("new")
	m._world_edit.text = "World"
	_check.call(not m.start_new() and got.is_empty(), "menu: won't replace an existing world")
	m._world_edit.text = "wORLD"
	_check.call(not m.start_new() and got.is_empty(), "menu: nor one whose name differs only in case")
	m._world_edit.text = "FP3D-mine"
	_check.call(not m.start_new() and got.is_empty() and MainMenu.world_reserved("fp3d-live") and not MainMenu.world_reserved("fp3dx"),
			"menu: no new world named fp3d-... (kept for quick starts and tests)")
	var sv := func(w: String) -> PackedStringArray:
		return PackedStringArray(["Ann"]) if w in ["fp3d-live-3", "fp3d-live-10"] else PackedStringArray(["Bob"])
	var ws := PackedStringArray(["fp3d-live", "fp3d-live-10", "fp3d-live-3", "fp3d-live--3", "fp3d-live-x", "Other"])
	_check.call(Main.world_for_save(ws, "Ann", sv) == "fp3d-live-3" and Main.world_for_save(ws, "Bob", sv) == "fp3d-live"
			and Main.world_for_save(ws, "Cid", sv) == "fp3d-live" and Main.world_for_save(ws, "", sv) == "fp3d-live"
			and Main.world_for_save(PackedStringArray(["fp3d-live-2"]), "Bob", sv) == "fp3d-live-2",
			"menu: --save alone finds the save in fp3d-live, then -2, -3 ... in number order")
	var many := PackedStringArray()
	for i in MainMenu.MAX_LISTED + 5:
		many.append("w%d" % i)
	m.setup(many, func(_w: String) -> PackedStringArray: return PackedStringArray())
	m.show_page("new")
	m._world_edit.text = "W%d" % (MainMenu.MAX_LISTED + 2)
	_check.call(m.worlds.size() == MainMenu.MAX_LISTED and not m.start_new() and got.is_empty(),
			"menu: nor one past the listed worlds")
	m.setup(PackedStringArray(["World", "bad/name", "Other"]),
			func(w: String) -> PackedStringArray: return PackedStringArray(["Ann"]) if w == "Other" else PackedStringArray())
	m.show_page("new")
	m._world_edit.text = "Fresh"
	_check.call(m.start_new() and got[-1] == ["new", "Fresh", true, true, true], "menu: new world with chargen and setup")
	m.show_page("load")
	_check.call(m.select_world("Other") and m.start_load() and got[-1] == ["load", "Other", "Ann"],
			"menu: load a save")
	_check.call(m.select_world("World") and not m.start_load(), "menu: world without saves can't load")
	_check.call(not _has_button(m, "Delete character...") and not m.ask_delete(), "menu: no deleter, no Delete button")
	m.free()
	_test_menu_delete()
	_test_menu_delete_async()


## The delete off the main thread (deleter_async, main.gd's): a "deleting" page without buttons until the reply
## comes; a refusal before it starts says why; LiveSession.delete_save_async starts nothing it can't check.
func _test_menu_delete_async() -> void:
	var disk := {"World": PackedStringArray(["Ann", "Bob"])}
	var waiting: Array[Callable] = []
	var refuse := [""]
	var m := MainMenu.new()
	ui.add_child(m)
	m.deleter_async = func(w: String, s: String, done: Callable) -> Variant:
		if not (refuse[0] as String).is_empty():
			return refuse[0]
		waiting.append(func() -> void:
			var left: PackedStringArray = disk[w]
			left.remove_at(left.find(s))
			disk[w] = left
			done.call(""))
		return ""
	m.relist = func() -> PackedStringArray: return PackedStringArray(disk.keys())
	m.setup(m.relist.call(), func(w: String) -> PackedStringArray: return disk.get(w, PackedStringArray()))
	m.show_page("load")
	m.select_world("World")
	m._save_list.select(1)
	var offered: bool = _has_button(m, "Delete character...") and m.ask_delete()
	var started: bool = m.confirm_delete() and m.deleting() and waiting.size() == 1 and disk["World"].size() == 2 \
			and not m._box.get_children().any(func(c: Node) -> bool: return c is Button) \
			and (m._box.get_node("Deleting") as Label).text.contains("Bob")
	waiting[0].call()
	var finished: bool = not m.deleting() and m.page == "load" and m.message == "Deleted Bob." \
			and disk["World"] == PackedStringArray(["Ann"])
	refuse[0] = "a delete is still running"
	m.select_world("World")
	m.ask_delete()
	var refused: bool = not m.confirm_delete() and not m.deleting() and m.page == "load" and waiting.size() == 1 \
			and m.message == "Couldn't delete Ann: a delete is still running"
	m.free()
	var s := LiveSession.new()
	var called := [0]
	var why := s.delete_save_async(preload("res://tests/test_dir.gd").global("nowhere"), "World", "Ann", true,
			func(_r: String) -> void: called[0] += 1)
	var none_started: bool = why != "" and not s.deleting() and called[0] == 0
	s.free()
	_check.call(offered and started and finished and refused and none_started, "menu delete off the main thread: "
			+ "a deleting page without buttons until the reply, then the Load page; a refusal says why; nothing "
			+ "starts that can't be checked (%s)" % [[offered, started, finished, refused, none_started]])


func _has_button(m: MainMenu, text: String) -> bool:
	return m._box.get_children().any(func(c: Node) -> bool: return c is Button and (c as Button).text == text)


## Deleting a character from the Load page: a confirm that names it (and the world when it is the last one), only
## listed names reach the deleter, a failed delete says why, the lists come back from disk afterwards.
func _test_menu_delete() -> void:
	var disk := {"World": PackedStringArray(["Ann", "Bob"]), "Other": PackedStringArray(["Cid" + String.chr(0x202E) + "\nx"])}
	var calls := []
	var answer := [""]
	var m := MainMenu.new()
	ui.add_child(m)
	m.deleter = func(w: String, s: String) -> Variant:
		calls.append([w, s])
		if answer[0] is String and (answer[0] as String).is_empty():
			var left: PackedStringArray = disk[w]
			left.remove_at(left.find(s))
			disk[w] = left
			if left.is_empty():
				disk.erase(w)
		return answer[0]
	m.relist = func() -> PackedStringArray:
		var k := PackedStringArray(disk.keys())
		k.sort()
		return k
	m.setup(m.relist.call(), func(w: String) -> PackedStringArray: return disk.get(w, PackedStringArray()))
	m.show_page("load")
	_check.call(_has_button(m, "Delete character...") and m.select_world("World"), "menu delete: a Delete button on the Load page")
	m._save_list.select(1)
	_check.call(m.ask_delete() and m.page == "delete" and calls.is_empty() and m.pending_delete == {"world": "World", "save": "Bob", "last": false}
			and m._box.get_node("Confirm").text.contains("Bob") and m._box.get_node("Confirm").text.contains("World")
			and not m._box.get_node("Confirm").text.contains("last") and m._box.get_node("DeleteButton").text == "Delete Bob",
			"menu delete: the confirm names the character and its world; nothing deleted yet")
	m.cancel_delete()
	_check.call(calls.is_empty() and m.page == "load" and m.pending_delete.is_empty() and disk["World"].size() == 2,
			"menu delete: Keep it deletes nothing")
	m._save_list.select(1)
	m.ask_delete()
	_check.call(m.confirm_delete() and calls == [["World", "Bob"]] and disk["World"] == PackedStringArray(["Ann"])
			and m.page == "load" and m.message == "Deleted Bob." and m._save_list.item_count == 1,
			"menu delete: Delete deletes that one character; the list shows what is left")
	answer[0] = "the save folder is read-only\n<b>x</b>"
	m.select_world("World")
	m.ask_delete()
	_check.call(m.pending_delete["last"] and m._box.get_node("Confirm").text.contains("last character in World"),
			"menu delete: the last character warns that the world goes too")
	_check.call(not m.confirm_delete() and calls.size() == 2 and disk.has("World")
			and m.message.begins_with("Couldn't delete Ann: the save folder is read-only") and not "\n" in m.message,
			"menu delete: a failed delete says why on one line and keeps the lists (%s)" % m.message)
	answer[0] = 5
	m.ask_delete()
	_check.call(not m.confirm_delete() and m.message.ends_with("the bridge gave no answer"), "menu delete: a non-text reply is a failure")
	answer[0] = ""
	m.ask_delete()
	disk["World"] = PackedStringArray(["Zed"])   # changed on disk while the confirm was open
	_check.call(not m.confirm_delete() and calls.size() == 3 and m.message.contains("no longer"),
			"menu delete: a character gone from the list since the confirm isn't sent")
	disk["World"] = PackedStringArray(["Ann"])
	m.select_world("World")
	m.ask_delete()
	_check.call(m.confirm_delete() and calls[-1] == ["World", "Ann"] and m.worlds == PackedStringArray(["Other"])
			and not m.world_taken("World") and m.message == "Deleted Ann, and the world World with them." and m.page == "load",
			"menu delete: the last character takes its world along; its name is free again")
	m.select_world("Other")
	m.ask_delete()
	var confirm: String = m._box.get_node("Confirm").text
	_check.call(not confirm.contains(String.chr(0x202E)) and confirm.contains("Cidx") and m.confirm_delete()
			and calls[-1] == ["Other", "Cid" + String.chr(0x202E) + "\nx"] and m.worlds.is_empty() and m.page == "main",
			"menu delete: the confirm shows the name plainly, the deleter gets the listed name; no world left: main page")
	var s := LiveSession.new()
	s.state = "running"
	_check.call(LiveSession.delete_reply("") == "" and LiveSession.delete_reply(null) != "" and LiveSession.delete_reply("\n") != ""
			and s.delete_save(preload("res://tests/test_dir.gd").global("nowhere"), "World", "Ann", true) != ""
			and s.delete_save("rel", "World", "Ann", true) != "",
			"live session: delete refused without a bridge or a name it lists")
	s.free()
	m.free()


const WORLD_CATALOG := {
	"version": 1,
	"sliders": [{"id": "city", "name": "Cities", "default": 1, "levels": [{"name": "Few", "description": "a"},
			{"name": "Some", "description": "b"}, {"name": "Many", "description": "c"}]}, {"id": "bad"}],
	"options": [
		{"id": "B", "name": "Bool", "group": "", "tooltip": "", "type": "bool", "value": false},
		{"id": "I", "name": "Int", "group": "", "tooltip": "", "type": "int", "value": 5, "min": 1, "max": 10},
		{"id": "S", "name": "Sel", "group": "", "tooltip": "", "type": "string_select", "value": "a",
			"choices": [["a", "A"], ["b", "B"]]},
		{"id": "M", "name": "Map", "group": "", "tooltip": "", "type": "int_map", "value": 2,
			"choices": [[1, "one"], [2, "two"]]},
		{"id": "X", "type": "weird"}, "junk",
	],
	"mods": [
		{"id": "dda", "name": "Dark Days Ahead", "description": "", "category": "core", "core": true,
			"dependencies": [], "conflicts": []},
		{"id": "aftershock", "name": "Aftershock", "description": "", "category": "total", "core": true,
			"dependencies": [], "conflicts": []},
		{"id": "base", "name": "Base", "description": "", "category": "c", "core": false, "dependencies": ["dda"],
			"conflicts": []},
		{"id": "addon", "name": "Addon", "description": "", "category": "c", "core": false,
			"dependencies": ["base"], "conflicts": ["rival"]},
		{"id": "rival", "name": "Rival", "description": "", "category": "c", "core": false,
			"dependencies": ["dda"], "conflicts": []},
	],
	"default_mods": ["dda"],
}


## Back to the main menu after a game: what the menu says, and F1's "Save and quit to menu".
## G7 options in HudSettings and the F1 menu: defaults, the controls save them, the file is clamped / ignored.
func _test_options() -> void:
	var path := preload("res://tests/test_dir.gd").path("hud_options.cfg")
	var hs := HudSettings.new()
	_check.call(hs.look_speed == 1.0 and hs.fov == HudSettings.DEFAULT_FOV and hs.render_scale == 1.0
			and not hs.fullscreen and hs.vsync and not hs.invert_y and hs.ui_scale == 1.0
			and hs.weather_quality == WeatherView.HIGH and hs.volume == 1.0 and hs.ambience_volume == 1.0,
			"options: defaults (x1 look, 75 degrees, full resolution, windowed, vsync)")
	var menu := KeyMenu.new()
	menu.add_hud_settings(hs, path)
	var seen := [0]
	menu.hud_changed.connect(func() -> void: seen[0] += 1)
	for sv: Array in [[menu.fov_slider, 90.0], [menu.look_slider, 2.0], [menu.scale_slider, 0.75],
			[menu.ui_slider, 1.5], [menu.volume_slider, 0.5], [menu.ambience_slider, 0.25]]:
		var s := sv[0] as HSlider
		s.value = sv[1]
		s.value_changed.emit(s.value)   # a slider outside the tree doesn't emit it itself
	menu.fullscreen_check.button_pressed = true
	menu.vsync_check.button_pressed = false
	menu.invert_check.button_pressed = true
	menu.weather_pick.select(WeatherView.LOW)
	menu.weather_pick.item_selected.emit(WeatherView.LOW)   # select() alone doesn't emit it
	var back := HudSettings.new()
	var why := back.load_file(path)
	_check.call(why == "" and back.fov == 90.0 and back.look_speed == 2.0 and back.render_scale == 0.75
			and back.fullscreen and not back.vsync and back.invert_y and back.ui_scale == 1.5
			and back.weather_quality == WeatherView.LOW and back.volume == 0.5 and back.ambience_volume == 0.25
			and seen[0] == 10,
			("options: the F1 controls set and save each (%s, %s, %s, %s, %s, %s, %s, weather %s, volume %s / %s; "
			+ "%d changes)") % [back.fov, back.look_speed, back.render_scale, back.fullscreen, back.vsync,
			back.invert_y, back.ui_scale, back.weather_quality, back.volume, back.ambience_volume, seen[0]])
	_check.call(menu.weather_pick.item_count == 3 and menu.weather_pick.get_item_text(WeatherView.HIGH) == "High",
			"options: the weather picker lists WeatherView's qualities by index")
	var shown := [(menu._option_values[&"fov"] as Label).text, (menu._option_values[&"render_scale"] as Label).text]
	_check.call(shown == ["90%s" % char(0xb0), "75 %"], "options: the values show next to the sliders (%s)" % [shown])
	menu.set_option(&"debug_cheats", true)
	_check.call(not hs.debug_cheats and seen[0] == 10, "options: set_option takes only the option fields")
	var bi := HudSettings.ensure_ambience_bus()
	var buses := AudioServer.bus_count
	HudSettings.set_bus_loudness(bi, 0.5)
	var half_db := AudioServer.get_bus_volume_db(bi)
	HudSettings.set_bus_loudness(bi, 0.0)
	var muted := AudioServer.is_bus_mute(bi)
	HudSettings.set_bus_loudness(bi, 1.0)
	HudSettings.set_bus_loudness(99, 0.0)   # no such bus: nothing
	_check.call(bi > 0 and HudSettings.ensure_ambience_bus() == bi and AudioServer.bus_count == buses
			and AudioServer.get_bus_send(bi) == &"Master" and absf(half_db - linear_to_db(0.5)) < 0.01 and muted
			and not AudioServer.is_bus_mute(bi) and absf(AudioServer.get_bus_volume_db(bi)) < 0.01,
			"options: the Ambience bus is made once, sends to Master; 0 mutes it, 0.5 is %.1f dB" % half_db)
	hs.fov = 300.0   # out of range in memory: saved clamped
	hs.save_file(path)
	back = HudSettings.new()
	back.load_file(path)
	_check.call(back.fov == HudSettings.FOVS.y, "options: an out-of-range value is saved clamped (%s)" % back.fov)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[compass]\nopacity=0.5\n[look]\nspeed=99\ninvert=2\nfov=nan\n[display]\nscale=-3\n"
			+ "fullscreen=1\nvsync=\"no\"\nui_scale=9\n[weather]\nquality=-5\n[sound]\nvolume=-1\nambience=\"loud\"\n")
	f.close()
	var junk := HudSettings.new()
	junk.load_file(path)
	_check.call(junk.look_speed == HudSettings.LOOK_SPEEDS.y and junk.fov == HudSettings.DEFAULT_FOV
			and junk.render_scale == HudSettings.RENDER_SCALES.x and not junk.fullscreen and junk.vsync
			and not junk.invert_y and junk.ui_scale == HudSettings.UI_SCALES.y
			and junk.weather_quality == WeatherView.MINIMAL and junk.volume == 0.0 and junk.ambience_volume == 1.0,
			"options: the file's numbers are clamped, NaN and non-bools leave the defaults (%s, %s, %s, %s, %s)"
			% [junk.look_speed, junk.fov, junk.render_scale, junk.fullscreen, junk.vsync])
	menu.free()


## Options page, held keys and narrow windows: a held arrow (key repeats) or the VR stick's repeats step a number on but
## flip a switch or step a choice once only; the wheel over a slider doesn't change it; the page fits MAX_MIN_W.
func _test_options_repeat(root: Node) -> void:
	var dir := preload("res://tests/test_dir.gd")
	var hs := HudSettings.new()
	var m := KeyMenu.new()
	m.save_path = dir.path("options_repeat_keys.json")
	m.add_hud_settings(hs, dir.path("hud_options_repeat.cfg"))
	root.add_child(m)
	m.open()
	var o := m.options
	var key := func(code: Key, echo: bool) -> InputEventKey:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = true
		k.echo = echo
		return k
	var row_of := func(c: Control) -> Control:
		var n: Node = c
		while n != null and not o._info.has(n):
			n = n.get_parent()
		return n
	o.picked = row_of.call(m.invert_check)
	var inv0: bool = m.invert_check.button_pressed
	o.handle_key(key.call(KEY_RIGHT, false))
	var once: bool = m.invert_check.button_pressed != inv0
	for i in 5:
		o.handle_key(key.call(KEY_RIGHT, true))   # held: the OS repeats it
	var stayed: bool = m.invert_check.button_pressed != inv0
	o.picked = row_of.call(m.look_slider)
	var look0: float = m.look_slider.value
	o.handle_key(key.call(KEY_LEFT, false))
	o.handle_key(key.call(KEY_LEFT, true))
	var stepped: bool = m.look_slider.value < look0
	o.picked = row_of.call(m.invert_check)
	var inv1: bool = m.invert_check.button_pressed
	for i in 4:
		o.change_repeating(1)   # the VR stick held: ui_right every 0.12 s (here at once)
	var vr_once: bool = m.invert_check.button_pressed != inv1
	_check.call(once and stayed and stepped and vr_once and not m.look_slider.scrollable,
			"options page: a held arrow or stick flips a switch once but steps a number on; the wheel scrolls past "
			+ "sliders (%s %s %s %s)" % [once, stayed, stepped, vr_once])
	var w := o.get_combined_minimum_size().x
	_check.call(w <= OptionsList.MAX_MIN_W, "options page: fits a narrow window (%d px wide at least)" % w)
	m.free()


## The game menu's Options page (Esc with nothing open, or F1: main.gd _open_key_menu): every setting the old F1 boxes
## had is a row "name  value" in its section; the arrows, Enter, the pad and the VR stick pick and change rows, each
## change saved under the setting's own hud.cfg key; Gameplay > Door drag is a named choice (keep the view still by
## default); the Keys page is a row or a button away; VR's Keys row (open with PAGE_KEYS) still opens the key list.
func _test_options_page(root: Node) -> void:
	print("ui: options page")
	_test_options_repeat(root)
	var dir := preload("res://tests/test_dir.gd")
	var path: String = dir.path("hud_options_page.cfg")
	var hs := HudSettings.new()
	var m := KeyMenu.new()
	m.save_path = dir.path("options_page_keys.json")
	m.add_hud_settings(hs, path)
	var h := Hints.new()
	h.persist = false
	m.add_hints(h)
	root.add_child(m)
	m.open()
	var o := m.options
	var key := func(code: Key, echo := false) -> InputEventKey:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = true
		k.echo = echo
		return k
	_check.call(m.showing_options() and m._settings_scroll.visible and not m._scroll.visible
			and m._title.text.begins_with("Options") and m.page_button.visible and m.page_button.text == "Keys"
			and not m.reset_button.visible,
			"options page: the menu opens on Options (not the key list); the bar's Keys button swaps")
	var want := PackedStringArray(["Gameplay", "Controls", "View", "HUD", "Messages", "Display", "Sound",
			"Eye tracking", "VR", "Debug"])
	_check.call(o.sections() == want, "options page: the sections, in order (%s)" % [o.sections()])
	var where := {"Gameplay": [m.real_time_check, m.auto_pause_check, m.drag_view_pick, m.hints_check, m.hints_again],
			"Controls": [m.keys_row_button, m.look_slider, m.invert_check, m.main_pick, m.menu_pick, m.cursor_check,
				m.use_hold_slider],
			"View": [m.fov_slider, m.drive_pick, m.top_pick, m.recentre_check],
			"HUD": [m.compass_slider, m.key_help_check, m.mood_check, m.hurt_check, m.ride_check, m.ride_fp_check],
			"Messages": m.feed_checks.values(),
			"Display": [m.fullscreen_check, m.vsync_check, m.scale_slider, m.ui_slider, m.weather_pick, m.flash_check],
			"Sound": [m.volume_slider, m.ambience_slider], "Eye tracking": m.eye_checks.values(), "Debug": [m.debug_check]}
	var misplaced := []
	var count := 0
	for s: String in where:
		for c: Control in where[s]:
			count += 1
			if o.section_of(c) != s or o.name_of(c) == "":
				misplaced.append("%s: %s" % [s, o.name_of(c)])
	_check.call(misplaced.is_empty() and count == o.rows().size() and m.feed_checks.size() == HudSettings.FEED_GROUPS.size()
			and m.eye_checks.size() == HudSettings.EYE_FEATURES.size(),
			"options page: every setting has its row in its section, and no row is left over (%d of %d; misplaced %s)"
			% [count, o.rows().size(), misplaced])
	_check.call(o.name_of(m.drag_view_pick) == "Door drag" and o.value_text(m.drag_view_pick) == "keep the view still"
			and m.drag_view_pick.get_item_text(1) == "turn the view with the door" and not hs.drag_turns_view
			and o.picked == o.rows()[0] and o.value_text(m.mood_check) == "On" and o.value_text(m.feed_checks["info"]) == "Shown",
			"options page: Door drag shows \"keep the view still\" (the default); switches say On, messages Shown; the first row lit")
	var seen := [0]
	m.hud_changed.connect(func() -> void: seen[0] += 1)
	var used: bool = m.take(key.call(KEY_DOWN)) and m.take(key.call(KEY_DOWN, true))   # held: it repeats
	var on_drag := o.picked_value() == m.drag_view_pick
	m.take(key.call(KEY_RIGHT))
	var back := HudSettings.new()
	back.load_file(path)
	var text := FileAccess.get_file_as_string(path)
	var turned: bool = hs.drag_turns_view and back.drag_turns_view and text.contains("drag_view_v=2") and seen[0] == 1 \
			and o.value_text(m.drag_view_pick) == "turn the view with the door"
	m.take(key.call(KEY_ENTER))   # the next choice: round to the first
	var back2 := HudSettings.new()
	back2.load_file(path)
	_check.call(used and on_drag and turned and not hs.drag_turns_view and not back2.drag_turns_view and seen[0] == 2,
			"options page: Down x2 picks Door drag, Right sets \"turn the view with the door\" (saved beside drag_view_v=2), Enter goes round to keep it still (%s %s %s; %d changes)"
			% [used, on_drag, turned, seen[0]])
	var go := func(c: Control) -> void:   # Up / Down to the row of `c`
		var d: int = o.rows().find(o.row_of(c)) - o.rows().find(o.picked)
		for i in absi(d):
			m.take(key.call(KEY_DOWN if d > 0 else KEY_UP))
	go.call(m.fullscreen_check)
	var full_picked := o.picked_value() == m.fullscreen_check
	m.take(key.call(KEY_RIGHT))
	var full_on := hs.fullscreen and m.fullscreen_check.button_pressed and o.value_text(m.fullscreen_check) == "On"
	m.take(key.call(KEY_LEFT))
	var full_off := not hs.fullscreen and o.value_text(m.fullscreen_check) == "Off"
	go.call(m.look_slider)
	m.take(key.call(KEY_RIGHT))
	var faster := is_equal_approx(hs.look_speed, 1.25) and o.value_text(m.look_slider) == "x1.25"
	for i in 30:
		m.take(key.call(KEY_LEFT, i > 0))
	var slowest := is_equal_approx(hs.look_speed, HudSettings.LOOK_SPEEDS.x)
	var kept := HudSettings.new()
	kept.load_file(path)
	_check.call(full_picked and full_on and full_off and faster and slowest and not kept.fullscreen
			and is_equal_approx(kept.look_speed, HudSettings.LOOK_SPEEDS.x),
			"options page: a switch flips with Right / Left (On / Off); a number steps and stops at its end, saved (%s %s %s %s %s %.2f)"
			% [full_picked, full_on, full_off, faster, slowest, hs.look_speed])
	go.call(m.eye_checks["zoom"])
	m.take(key.call(KEY_RIGHT))
	_check.call(m.eye_checks["zoom"].disabled and hs.eye_switch("zoom") and o.picked_value() == m.eye_checks["zoom"],
			"options page: a greyed-out row (eye tracking off) doesn't change")
	go.call(m.look_slider)
	var pad := func(b: JoyButton) -> InputEventJoypadButton:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = true
		return e
	var stick := func(a: StringName) -> InputEventAction:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = true
		return e
	m.take(stick.call(&"ui_right"))   # the VR stick
	var vr_step := is_equal_approx(hs.look_speed, HudSettings.LOOK_SPEEDS.x + 0.25)
	m.take(pad.call(JOY_BUTTON_DPAD_UP))
	var on_keys_row := o.picked_value() == m.keys_row_button
	m.take(pad.call(JOY_BUTTON_A))   # Controls > Keys: the key list
	var keys_page := not m.showing_options() and m._scroll.visible and not m._settings_scroll.visible \
			and m._title.text == KeyMenu.KEYS_TITLE and m.reset_button.visible and m.page_button.text == "Options"
	var before := hs.look_speed
	var arrows_left := not m.take(key.call(KEY_RIGHT)) and hs.look_speed == before   # the Keys page: no rows to change
	m.page_button.pressed.emit()
	_check.call(vr_step and on_keys_row and keys_page and arrows_left and m.showing_options(),
			"options page: the VR stick steps a number, the D-pad picks, A on Controls > Keys shows the key list (arrows change nothing there), the bar's Options button comes back (%s %s %s %s)"
			% [vr_step, on_keys_row, keys_page, arrows_left])
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	o.row_of(m.volume_slider).gui_input.emit(click)
	var clicked := o.picked_value() == m.volume_slider
	m.take(key.call(KEY_ESCAPE))
	var closed := not m.visible
	m.open(KeyMenu.PAGE_KEYS)   # VR's Keys row (main.open_ui "keys")
	var vr_keys := m.visible and not m.showing_options() and m._scroll.visible
	m.close()
	m.open()
	_check.call(clicked and closed and vr_keys and m.showing_options(),
			"options page: a click on a row picks it; Esc closes; open(PAGE_KEYS) shows the key list, open() Options again (%s %s %s)"
			% [clicked, closed, vr_keys])
	m.free()
	h.free()


## "Time passes..." while the game asks nothing (a long wait or sleep sends no snapshot until it is over).
func _test_busy_note() -> void:
	var a := BusyNote.AFTER_MS
	var d := BusyNote.DOT_MS
	_check.call(BusyNote.text_at(-1, 99999, true) == "" and BusyNote.text_at(1000, 1000 + a - 1, true) == ""
			and BusyNote.text_at(1000, 1000 + a, true) == "Time passes." and BusyNote.text_at(1000, 1000 + a + d, true)
			== "Time passes.." and BusyNote.text_at(1000, 1000 + a + 2 * d, true) == "Time passes..."
			and BusyNote.text_at(1000, 1000 + a + 3 * d, true) == "Time passes." and BusyNote.text_at(1000, 99999, false)
			== "", "busy note: after %d ms with no request while running, the dots move; nothing before or when not running"
			% a)
	var n := BusyNote.new()
	n.tick(5000, true)
	var none_yet := not n.visible
	n.on_request({"id": 4}, 5000)
	n.on_request({}, 6000)
	n.on_request({}, 6500)   # still quiet: counts from the first
	n.tick(6000 + a, true)
	var shown := n.visible and n.text == "Time passes."
	n.on_request({"id": 5}, 7000)
	n.tick(7000, true)
	var gone := not n.visible
	n.on_request({}, 8000)
	n.tick(8000 + a, false)
	n.tick(8000 + a, true)
	_check.call(none_yet and shown and gone and not n.visible and n.quiet_since == -1,
			"busy note: shown once the game went quiet, gone with the next request; a stop forgets the quiet")
	var s := Snapshot.new()
	s.asleep = true
	n.on_snapshot(s)
	n.on_request({}, 9000)
	n.tick(9000 + BusyNote.ACTIVITY_MS - 1, true)
	var not_yet := not n.visible
	n.tick(9000 + BusyNote.ACTIVITY_MS, true)
	var sleeping := n.visible and n.text == "Sleeping."
	n.tick(9000, false)
	_check.call(not_yet and sleeping and n.word == "" and not n.visible, "busy note: with the snapshot's word it "
			+ "shows after %d ms (%s); a stop forgets the word" % [BusyNote.ACTIVITY_MS, n.text])
	n.free()


func _test_hints() -> void:
	var dir := preload("res://tests/test_dir.gd")
	var path: String = dir.path("hints.cfg")
	var names := InputActions.names()
	var unknown: Array[String] = []
	var re := RegEx.create_from_string("\\{(\\w+)\\}")
	for id: String in Hints.TEXTS:
		for m in re.search_all(Hints.TEXTS[id]):
			if not names.has(StringName(m.get_string(1))):
				unknown.append(m.get_string(1))
	_check.call(unknown.is_empty(), "hints: every {action} in the texts is a key action (unknown: %s)" % [unknown])
	InputMap.add_action(&"hints_test_act")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_Q
	InputMap.action_add_event(&"hints_test_act", ev)
	var key := InputActions.key_of(&"hints_test_act")
	var filled := Hints.fill("press {hints_test_act} or {no_such_action}, {open")
	InputMap.erase_action(&"hints_test_act")
	_check.call(key != "-" and filled == "press %s or no_such_action, {open" % key,
			"hints: {action} becomes its key, an unknown name stays bare, an open brace stays (%s)" % filled)
	var snap := Snapshot.new()
	var hud := HudData.new()
	var calm := Hints.due(snap, hud)
	var friend := Snapshot.Creature.new()
	friend.kind = Snapshot.Creature.NPC
	friend.attitude = Snapshot.Creature.FRIENDLY
	snap.creatures.append(friend)
	var with_friend := Hints.due(snap, hud)
	snap.creatures.append(Snapshot.Creature.new())   # a monster the bridge gives no attitude: hostile
	snap.player_effects.append({"id": "hunger_engorged"})
	var engorged := Hints.due(snap, hud)
	snap.player_effects.append({"id": "hunger_hungry"})
	hud.body.append({"part": "arm_l", "bleed": 1})
	var every := Hints.due(snap, hud)
	hud.needs["thirst"] = {"value": 50, "word": "Thirsty", "level": HudData.HURT}
	var thirsty := Hints.due(Snapshot.new(), hud)
	var rested := HudData.new()
	rested.needs["sleepiness"] = {"value": HudData.TIRED - 1, "word": "", "level": HudData.need_level("sleepiness", HudData.TIRED - 1)}
	var awake := Hints.due(null, rested)
	rested.needs["sleepiness"] = {"value": HudData.TIRED, "word": "Tired", "level": HudData.need_level("sleepiness", HudData.TIRED)}
	var tired := Hints.due(null, rested)
	rested.needs["sleepiness"] = {"value": 1, "word": "", "level": "x"}
	_check.call(calm.is_empty() and with_friend.is_empty() and engorged == (["hostile"] as Array[String])
			and every == (["hostile", "eat", "bleed"] as Array[String])
			and thirsty == (["eat", "bleed"] as Array[String]) and Hints.due(null, null).is_empty()
			and awake.is_empty() and tired == (["tired"] as Array[String]) and Hints.due(null, rested).is_empty(),
			"hints: due() finds a hostile (not a friend), hunger (not engorged) or thirst, bleeding, tiredness from "
			+ "CDDA's Tired on (%s, %s, %s, %s)" % [engorged, every, thirsty, tired])
	var h := Hints.new()
	h.path = path
	var fresh := h.load_file() == "" and h.enabled and h.seen.is_empty() and not h.visible
	var first := h.trigger("start")
	var twice := h.trigger("start")
	var queued := h.trigger("prompt")
	var odd := h.trigger("nope")
	_check.call(fresh and first and not twice and queued and not odd and h.shown == "start" and h.visible
			and h.queue.size() == 1 and h.queue[0] == "prompt" and not h._label.text.contains("{"),
			"hints: each id once, the next waits, unknown ids refused (showing %s)" % h.shown)
	h.tick(Hints.SHOW_S - 1.0)
	var still := h.shown
	h.tick(1.5)
	var next := h.shown
	h.dismiss()
	_check.call(still == "start" and next == "prompt" and h.shown == "" and not h.visible,
			"hints: one shows for SHOW_S seconds, then the next; dismiss hides the last")
	var back := Hints.new()
	back.path = path
	_check.call(back.load_file() == "" and back.enabled and back.seen.has("start") and back.seen.has("prompt")
			and not back.seen.has("inspect"), "hints: seen ids are saved (%s)" % [back.seen.keys()])
	back.free()
	var menu := KeyMenu.new()
	menu.add_hints(h)
	menu.hints_check.button_pressed = false
	var off_refused := not h.trigger("inspect")
	var off := Hints.new()
	off.path = path
	off.load_file()
	_check.call(not h.enabled and off_refused and not h.seen.has("inspect") and not off.enabled,
			"hints: the F1 Hints box off stops them and is saved")
	off.free()
	menu.hints_check.button_pressed = true
	var on_shows := h.trigger("inspect") and h.shown == "inspect"
	menu.hints_again.pressed.emit()
	_check.call(on_shows and h.seen.is_empty() and h.trigger("start") and menu._status.text.contains("once more"),
			"hints: on again shows; \"Show hints again\" lets each show once more")
	menu.free()
	h.free()
	var t := Hints.new()
	t.path = dir.path("hints_not_kept.cfg")
	t.persist = false
	_check.call(t.trigger("start") and not FileAccess.file_exists(t.path), "hints: persist off writes nothing")
	t.free()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[hints]\nenabled=2\nseen=[\"start\", \"nope\", 5, \"start\"]\n")
	f.close()
	var junk := Hints.new()
	junk.path = path
	_check.call(junk.load_file() == "" and junk.enabled and junk.seen.keys() == ["start"],
			"hints: a non-bool leaves them on; only known ids are read (%s)" % [junk.seen.keys()])
	junk.free()
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[hints]\nenabled=false\nseen=[Object(Node,\"name\":\"x\")]\n")
	f.close()
	var evil := Hints.new()
	evil.path = path
	var why := evil.load_file()
	_check.call(why.contains("Object") and evil.enabled and evil.seen.is_empty(),
			"hints: a file with Object( is ignored (%s)" % why)
	evil.free()
	_settings_forms(path, dir.path("hotbar_forms.cfg"), dir.path("hud_forms.cfg"))
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("#".repeat(Hints.MAX_FILE_BYTES + 1))
	f.close()
	var big := Hints.new()
	big.path = path
	_check.call(big.load_file().contains("over"), "hints: an oversized file is ignored")
	big.free()


## The VR hints (lead-vr) in Hints: their own ids beside the flat ones, in the same file.
## Settings files (hints.cfg, hotbar.cfg, hud.cfg) naming an object or a resource are not parsed, however the name is
## spaced from its "(" (lead-qa, 2026-11-27); the game's own files still read.
func _settings_forms(hints_path: String, hotbar_path: String, hud_path: String) -> void:
	var forms := ["Object (RefCounted)", "Object\t(RefCounted)", "Object;c\n(RefCounted)",
			"Resource (\"res://nowhere.tres\")", "ExtResource ( \"1\" )", "SubResource(\"x\")"]
	var refused: Array = []
	for form: String in forms:
		var word := "Object" if form.begins_with("Object") else "Resource"
		_write_text(hints_path, "[hints]\nenabled=false\nseen=[%s]\n" % form)
		var h := Hints.new()
		h.path = hints_path
		var hw := h.load_file()
		var hints_no: bool = hw.contains(word) and h.enabled and h.seen.is_empty()
		h.free()
		_write_text(hotbar_path, "[hotbar]\nslots=[%s]\n" % form)
		var b := Hotbar.new()
		b.path = hotbar_path
		var bw := b.load_file()
		var bar_no: bool = bw.contains(word) and b.slots.size() == Hotbar.SLOTS and b.slots[0] == ""
		b.free()
		_write_text(hud_path, "[debug]\ncheats=true\n[compass]\nopacity=%s\n" % form)
		var s := HudSettings.new()
		var sw := s.load_file(hud_path)
		var hud_no: bool = sw.contains(word) and not s.debug_cheats
		refused.append(hints_no and bar_no and hud_no)
	_write_text(hints_path, "[hints]\nenabled=false\nseen=[\"start\"]\n")
	var good := Hints.new()
	good.path = hints_path
	var reads: bool = good.load_file() == "" and not good.enabled and good.seen.keys() == ["start"] \
			and UserFiles.cfg_refusal("[hud]\nkey_help=true\n") == "" and UserFiles.cfg_refusal("a=\"object\"") == ""
	good.free()
	_check.call(not refused.has(false) and reads, "settings files: one naming an object or a resource is not parsed, "
			+ "however spaced (space, tab, a ; comment before the bracket); the game's own still read (%s, %s)"
			% [refused, reads])


## Mouse = two hands, slice 1 (CursorMode): first person and over the shoulder keep the mouse captured; the cursor
## key held shows the cursor and letting go captures it; anything open shows it and its closing captures again; the
## other views keep the free cursor and capture only while `look` is held; the toggle; the key its own rebindable
## action (Space, which the outside view's fly up shares); F1's box saves the toggle, a bad file leaves it off.
## HandButtons (mouse slice 2): what a hand holds decides a click; the right button aims a wielded gun; a tool's
## click is CDDA's examine; the buttons' defaults are click's and look's (other views), keys 1 / 2 stay strikes.
## Slice 3, part 2: GunModes (the wheel's highlight, MMB's pick, the request's guns checked) and the bubble.
func _test_gun_modes() -> void:
	print("ui: gun modes")
	var modes := [{"id": "DEFAULT", "name": "semi-auto", "shots": 1, "flags": 0},
			{"id": "BURST", "name": "3 rd.", "shots": 3, "flags": 0}, {"id": "AUTO", "name": "auto", "shots": 4, "flags": 0}]
	var g := GunModes.new()
	var steps := [g.step("main", modes, "DEFAULT", 1), g.step("main", modes, "DEFAULT", 1),
			g.step("main", modes, "DEFAULT", 1), g.step("main", modes, "DEFAULT", -1)]
	_check.call(steps == ["BURST", "AUTO", "DEFAULT", "AUTO"],
			"gun modes: the wheel steps from the current mode and wraps both ways (%s)" % [steps])
	var lab := GunModes.label(modes, "DEFAULT", g.lit("main"))
	var picked := g.take("main")
	_check.call(lab == "semi-auto  > auto (MMB)" and picked == "AUTO" and g.lit("main") == ""
			and GunModes.label(modes, "AUTO", "") == "auto" and GunModes.label(modes, "GONE", "") == "?",
			"gun modes: the bubble shows the mode and the highlighted one; MMB takes it once; an unknown id is ? (%s)"
			% [lab])
	var from_gone := [GunModes.new().step("main", modes, "GONE", 1), GunModes.new().step("main", modes, "GONE", -1)]
	_check.call(from_gone == ["DEFAULT", "AUTO"] and GunModes.label(modes, "DEFAULT", "AUTO", "G") == "semi-auto  > auto (G)",
			"gun modes: the current mode unknown: the wheel starts at the first (or the last going back); the bubble "
			+ "names the pick key as bound (%s)" % [from_gone])
	var off := g.step("off", [], "", 1)
	var none := g.step("nobody", modes, "DEFAULT", 1)
	_check.call(off == "" and none == "" and g.lit("off") == "" and g.lit("main") == "",
			"gun modes: no modes or no such hand: nothing highlighted, per gun")
	var bad_ids := ["", "x".repeat(65), "AUTO\n", "AUTOé", 7, null, " AUTO", "AUTO ", "under  barrel"]
	var ok_ids := ["AUTO", "underbarrel DEFAULT", "x".repeat(64)]
	_check.call(bad_ids.all(func(v: Variant) -> bool: return not GunModes.valid_id(v))
			and ok_ids.all(func(v: Variant) -> bool: return GunModes.valid_id(v)),
			"gun modes: a mode id is 1-64 printable ASCII, single spaces inside only, anything else refused")
	var rm := GunModes.request_modes({"hand": "main", "gun_mode": "AUTO", "other": {"hand": "off", "gun_mode": "DEFAULT"}})
	var hostile := [GunModes.request_modes({"hand": "left", "gun_mode": "AUTO"}),
			GunModes.request_modes({"hand": "main", "gun_mode": 3, "other": "off"}),
			GunModes.request_modes({"hand": "off", "gun_mode": "A", "other": {"hand": "off", "gun_mode": "B"}})]
	_check.call(rm == {"main": "AUTO", "off": "DEFAULT"} and hostile == [{}, {}, {"off": "A"}]
			and GunModes.aimed_hand({"hand": "off"}) == "off" and GunModes.aimed_hand({"hand": 1}) == "",
			"gun modes: a target request's guns read only when well formed (%s %s)" % [rm, hostile])
	var b := GunModeBubble.new()
	b.size = Vector2(1600, 900)
	b.show_guns({"right": "semi-auto", "left": ""})
	var shown := [b.text_of("right"), b.text_of("left")]
	b.show_guns({})
	_check.call(shown == ["semi-auto", ""] and b.text_of("right") == "",
			"gun bubble: a bubble by each held gun's side, hidden without one (%s)" % [shown])
	b.free()


func _test_hand_buttons() -> void:
	var gun := IdTables.Def.new()
	gun.gun = "rifle"
	var tool := IdTables.Def.new()
	tool.category = "tools"
	var box := IdTables.Def.new()
	box.category = "container"
	var knife := IdTables.Def.new()
	knife.category = "weapons"
	var kinds := [HandButtons.kind_of(null), HandButtons.kind_of(gun), HandButtons.kind_of(tool),
			HandButtons.kind_of(box), HandButtons.kind_of(knife)]
	_check.call(kinds == ["empty", "gun", "use", "use", "strike"],
			"hands: nothing, a gun, a tool, a container, a weapon (%s)" % [kinds])
	var L := HandButtons.LEFT
	var R := HandButtons.RIGHT
	var plans := [HandButtons.plan(R, "empty", true, true), HandButtons.plan(L, "empty", true, false),
			HandButtons.plan(L, "use", false, true), HandButtons.plan(R, "use", false, false),
			HandButtons.plan(L, "empty", false, true), HandButtons.plan(R, "strike", false, true),
			HandButtons.plan(R, "strike", false, false), HandButtons.plan(L, "gun", false, false)]
	_check.call(plans == ["aim", "grab", "strike", "use", "strike", "strike", "stairs", "stairs"],
			"hands: a gun wielded, the right button aims (the left grabs); a creature in reach is struck with "
			+ "anything (a tool too) or punched; else a tool is used; with none, a weapon only takes stairs (%s)" % [plans])
	var lefty := [HandButtons.gun_button(true), HandButtons.gun_button(false),
			HandButtons.plan(L, "empty", true, false, HandButtons.gun_button(true)),
			HandButtons.plan(R, "empty", true, false, HandButtons.gun_button(true))]
	_check.call(lefty == [L, R, "aim", "grab"],
			"hands: the gun's button is the main hand's: left-handed, LMB aims and RMB grabs (%s)" % [lefty])
	var text := func(a: StringName) -> String:
		var d := InputActions.defaults(a)
		return InputActions.event_text(d[0]) if d.size() == 1 else "%d keys" % d.size()
	_check.call(HandButtons.USE_ACTION == "examine" and text.call(L) == text.call(&"click")
			and text.call(R) == text.call(&"look") and text.call(&"hand_off") == "1" and text.call(&"hand_main") == "2"
			and HandButtons.AIM_BUTTON == R and InputActions.info(L)[1] == "Act",
			"hands: a tool's click is CDDA's examine (its own prompts, never E's fill / pour / siphon); LMB / RMB "
			+ "by default (click / look in the other views); keys 1 / 2 still strike")


func _test_cursor_mode() -> void:
	const C := Input.MOUSE_MODE_CAPTURED
	const V := Input.MOUSE_MODE_VISIBLE
	var cm := CursorMode.new()
	var hold := [cm.want("first", false, false, false), cm.want("first", false, false, true),
			cm.want("first", false, false, false), cm.want("first", true, false, false),
			cm.want("first", false, false, false), cm.want("shoulder", false, false, false),
			cm.want("first", false, true, true), cm.mode]
	_check.call(hold == [C, V, C, V, C, C, C, C],
			"cursor: first person captured; the key held shows the cursor, let go captures; something open shows it, "
			+ "closed captures; over the shoulder too; look held with the cursor shown captures (%s)" % [hold])
	var free := [cm.want("outside", false, false, false), cm.want("outside", false, true, false),
			cm.want("top", false, false, true), cm.want("top", false, true, false), cm.want("outside", true, true, false)]
	_check.call(free == [V, C, V, C, C],
			"cursor: outside and top-down keep the free cursor; look held captures; the cursor key does nothing there; "
			+ "look held past something open still captures (%s)" % [free])
	var answered := CursorMode.new()
	answered.toggle = true
	var ans := [answered.want("first", true, false, false), answered.want("first", false, false, true, true),
			answered.want("first", false, false, false), answered.want("first", false, false, false, true)]
	var hold_ans := CursorMode.new()
	ans.append_array([hold_ans.want("first", true, false, false), hold_ans.want("first", false, false, true, true),
			hold_ans.want("first", false, false, true), hold_ans.want("first", false, false, false),
			hold_ans.want("first", false, false, true, true)])
	_check.call(ans == [V, C, C, V, V, C, C, C, V],
			"cursor: the key that answered a prompt (open the frame before) isn't the cursor key, toggle or hold; "
			+ "a tap let go within one frame still toggles; the next real press shows it (%s)" % [ans])
	cm.toggle = true
	var tog := [cm.want("first", false, false, false), cm.want("first", false, false, true),
			cm.want("first", false, false, false), cm.want("first", false, false, true),
			cm.want("first", false, false, false), cm.want("first", false, false, true),
			cm.want("first", false, false, false), cm.want("first", true, false, false),
			cm.want("first", false, false, false)]
	_check.call(tog == [C, V, V, C, C, V, V, V, C],
			"cursor toggle: a press shows the cursor and it stays; the next press captures; something opened and "
			+ "closed captures again (%s)" % [tog])
	var info := InputActions.info(&"cursor")
	var defs := InputActions.defaults(&"cursor")
	var fly := InputActions.defaults(&"fly_up")
	_check.call(not info.is_empty() and info[1] == "View" and defs.size() == 1
			and InputActions.event_text(defs[0]) == "Space" and fly.size() == 1
			and InputActions.event_text(fly[0]) == "Space",
			"cursor: its own action in the key menu's View group, Space by default (also the outside view's fly up)")
	var path := preload("res://tests/test_dir.gd").path("hud_cursor.cfg")
	var hs := HudSettings.new()
	var off_first := not hs.cursor_toggle
	var menu := KeyMenu.new()
	menu.add_hud_settings(hs, path)
	menu.cursor_check.button_pressed = true
	var back := HudSettings.new()
	var why := back.load_file(path)
	menu.set_option(&"cursor_toggle", "yes")
	var row: bool = menu._buttons.has(&"cursor") and (menu._buttons[&"cursor"] as Array).size() >= 2
	menu.free()
	_write_text(path, "[controls]\ncursor_toggle=\"true\"\n")
	var bad := HudSettings.new()
	bad.load_file(path)
	_check.call(off_first and why == "" and back.cursor_toggle and hs.cursor_toggle and not bad.cursor_toggle and row,
			"cursor: off by default; F1's box saves the toggle; only a bool sets it; a key row in the key menu "
			+ "(%s %s %s %s)" % [why, back.cursor_toggle, bad.cursor_toggle, row])
	var dpath := preload("res://tests/test_dir.gd").path("hud_drag_view.cfg")
	var dhs := HudSettings.new()
	var doff_first := not dhs.drag_turns_view
	var dfresh := HudSettings.new()
	_write_text(dpath, "[controls]\ncursor_toggle=false\n")
	dfresh.load_file(dpath)   # a file without the key: the default
	var dmenu := KeyMenu.new()
	dmenu.add_hud_settings(dhs, dpath)
	var shown_off := dmenu.drag_view_pick.selected == 0 \
			and dmenu.options.value_text(dmenu.drag_view_pick) == "keep the view still"
	dmenu.drag_view_pick.select(1)
	dmenu.drag_view_pick.item_selected.emit(1)   # Options > Gameplay > Door drag, as a click
	var dback := HudSettings.new()
	var dwhy := dback.load_file(dpath)
	dmenu.set_option(&"drag_turns_view", 0)   # not a bool: nothing set (an int would pass for false)
	var dkept := dhs.drag_turns_view
	dmenu.free()
	var dtext := FileAccess.get_file_as_string(dpath)
	_write_text(dpath, "[controls]\ndrag_turns_view=1\ndrag_view_v=2\n")
	var dbad := HudSettings.new()
	dbad.load_file(dpath)
	_write_text(dpath, "[controls]\ndrag_turns_view=true\n")   # saved before the default changed: always written
	var dold := HudSettings.new()
	dold.load_file(dpath)
	_check.call(doff_first and not dfresh.drag_turns_view and shown_off and dwhy == "" and dback.drag_turns_view and dkept
			and dtext.contains("[controls]") and dtext.contains("drag_turns_view=true") and dtext.contains("drag_view_v=2")
			and not dbad.drag_turns_view and not dold.drag_turns_view,
			"drag view: off by default (the user's pick; F1's box shows it); the box saves [controls] "
			+ "drag_turns_view=true; only a bool sets it; an older file's true (the old default) is not kept (%s %s %s %s)"
			% [dwhy, dback.drag_turns_view, dbad.drag_turns_view, dold.drag_turns_view])


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _test_hints_vr() -> void:
	var path: String = preload("res://tests/test_dir.gd").path("hints_vr.cfg")
	_check.call(Hints.text_of("") == "" and Hints.text_of("nope") == "" and Hints.text_of("vr_x") == ""
			and Hints.text_of("vr_gun") == Hints.VR_TEXTS["vr_gun"] and Hints.vr_id("hostile") == "vr_hostile"
			and Hints.vr_id("bleed") == "vr_bleed" and Hints.vr_id("nope") == "" and Hints.vr_id("") == "" and Hints.vr_id("vr_gun") == "",
			"hints vr: text_of is \"\" for none or unknown; vr_id maps a flat id to its VR one, \"\" without")
	var a := Hints.new()
	a.path = path
	var flat := a.trigger("hostile")
	var twin := a.trigger("vr_hostile")   # the flat one seen does not hide the VR one
	a.free()
	var b := Hints.new()
	b.path = path
	var kept := b.load_file() == "" and b.seen.has("vr_hostile") and b.seen.has("hostile")
	var again := not b.trigger("vr_hostile")
	b.free()
	_check.call(flat and twin and kept and again,
			"hints vr: a seen flat id does not hide its VR twin; a VR id seen survives save and load")
	var ids: Array = []
	for i in 40:
		ids.append("vr_x%d" % i)   # a newer build's ids first ...
	ids.append_array(["start", "start", "vr_gun"])   # ... and a repeat do not push known ones past the cut
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[hints]\nenabled=true\nseen=%s\n" % JSON.stringify(ids))
	f.close()
	var c := Hints.new()
	c.path = path
	var why := c.load_file()
	var read := c.seen.keys()
	c.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check.call(why == "" and read.size() == 2 and read.has("start") and read.has("vr_gun"),
			"hints vr: unknown \"vr_\" ids in the file are dropped; known ones after them are kept (%s)" % [read])


func _test_wheel() -> void:
	var sink := [{"id": 10, "label": "Wash your hands"}, {"id": 11, "label": "Drink from the sink"},
			{"id": 12, "label": "<color_red>Empty</color> it", "enabled": false}, {"id": 13, "label": "Fill a container"},
			{"id": 14, "label": "Admire the plumbing"}]
	var placed := RadialRequestWidget.layout(RequestWidget.entries_of({"entries": sink}))
	var ids := placed.map(func(e: Variant) -> Variant: return null if e == null else e["id"])
	_check.call(ids == [11, 14, 13, null, 12, null, 10, null],
			"wheel: drink at the top, fill right, empty below, wash left, the rest in the first free slot (%s)" % [ids])
	var dirs := [Vector2(0, -90), Vector2(70, -70), Vector2(90, 0), Vector2(0, 90), Vector2(-90, 0), Vector2(5, 5),
			Vector2(INF, 0)].map(func(v: Vector2) -> int: return RadialRequestWidget.slot_at(v))
	_check.call(dirs == [0, 1, 2, 4, 6, -1, -1], "wheel: slot by direction, none at the centre (%s)" % [dirs])
	var nine := []
	for i in 9:
		nine.append({"id": i, "label": "x%d" % i})
	_check.call(RadialRequestWidget.fits(_req("menu", {"entries": sink}))
			and not RadialRequestWidget.fits(_req("menu", {"entries": nine}))
			and not RadialRequestWidget.fits(_req("menu", {"entries": []}))
			and not RadialRequestWidget.fits(_req("menu", {"entries": sink, "actions": PackedStringArray(["HELP"])}))
			and not RadialRequestWidget.fits(_req("popup", {"entries": sink})),
			"wheel: only a menu of 1 to 8 entries without extra actions")
	_show(_req("menu", {"entries": sink}))
	var plain := ui.widget is ListRequestWidget
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink, "title": "Sink"}))
	var w := ui.widget as RadialRequestWidget
	_check.call(plain and w != null and not w.hold and ui.wheel_until == -1,
			"wheel: a menu is a list unless E asked for a wheel; the wheel is used once")
	w.aim(Vector2(0, -100))
	var top := w.hovered
	_key(KEY_ENTER)
	_check.call(top == 0, "wheel: pointing up highlights the top slot")
	_expect({"id": 7, "entry": 11}, "wheel: Enter picks it")
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink}))
	w = ui.widget as RadialRequestWidget
	_key(KEY_5)   # slot 5 (index 4): Empty, disabled
	var refused := answers.is_empty()
	_key(KEY_DOWN)
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	_check.call(refused and w.hovered == 6, "wheel: a greyed entry can't be picked; the arrows move to a slot")
	_expect({"id": 7, "entry": 10}, "wheel: Left then Enter picks wash")
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink}))
	w = ui.widget as RadialRequestWidget
	w.hold = true
	var kept := not w.release() and not w.done and not w.hold
	w.hold = true
	w.aim(Vector2(100, 0))
	_check.call(kept and w.release(), "wheel: letting go at the centre keeps it open; pointing right, it picks")
	_expect({"id": 7, "entry": 13}, "wheel: letting go of E picks fill")
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink}))
	_key(KEY_3)
	_expect({"id": 7, "entry": 13}, "wheel: 3 picks the third slot")
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink}))
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "wheel: Esc cancels")
	var picks := [RadialRequestWidget.default_id(_req("menu", {"entries": sink, "selected": 1})),
			RadialRequestWidget.default_id(_req("menu", {"entries": sink})),
			RadialRequestWidget.default_id(_req("menu", {"entries": sink, "selected": 99})),
			RadialRequestWidget.default_id(_req("menu", {"entries": sink, "selected": "1"}))]
	_check.call(picks == [11, null, null, null], "wheel: `selected` names an entry by index; missing or bad: none (%s)"
			% [picks])
	ui.want_wheel(5000, true)   # E let go already (no key is down in the tests): a tap
	_show(_req("menu", {"entries": sink, "selected": 1}))
	_expect({"id": 7, "entry": 11}, "wheel: a tap of E picks CDDA's default without showing the wheel")
	ui.want_wheel(5000, true)
	_show(_req("menu", {"entries": sink, "selected": 2}))   # the default is greyed (hostile): no pick
	w = ui.widget as RadialRequestWidget
	_check.call(answers.is_empty() and w != null and w.default_slot == -1 and not w.done,
			"wheel: a greyed or missing default leaves the wheel up for a click")
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink, "selected": 3}))
	w = ui.widget as RadialRequestWidget
	w.hold = true
	w.tap_until = Time.get_ticks_msec() + 10000
	_check.call(w.default_slot == 2 and w.release(), "wheel: letting go at the centre soon after E picks the default")
	_expect({"id": 7, "entry": 13}, "wheel: the tap's default is fill")
	# want_wheel's `down` (VR's trigger, not an InputMap action): still down: held; let go within TAP_MS: the default;
	# anything but true counts as let go; it is the next request's only (no `down`: E's action as before)
	ui.want_wheel(5000, true, func() -> bool: return true)
	_show(_req("menu", {"entries": sink, "selected": 1}))
	w = ui.widget as RadialRequestWidget
	var down_held := answers.is_empty() and w != null and w.hold and not w.done
	ui.want_wheel(5000, true, func() -> bool: return false)
	_show(_req("menu", {"entries": sink, "selected": 1}))
	var down_tap: Array = answers.duplicate()
	ui.want_wheel(5000, true, func() -> String: return "yes")
	_show(_req("menu", {"entries": sink, "selected": 1}))
	var down_odd: Array = answers.duplicate()
	ui.want_wheel(5000, true, func() -> bool: return true)
	_show(_req("popup", {"text": "Something else."}))   # not a wheel: takes the `down` with it
	ui.want_wheel(5000, true)
	_show(_req("menu", {"entries": sink, "selected": 1}))
	_check.call(down_held and down_tap == [{"id": 7, "entry": 11}] and down_odd == [{"id": 7, "entry": 11}]
			and answers == [{"id": 7, "entry": 11}] and not ui.wheel_down.is_valid(),
			"wheel: want_wheel's `down` true: held; false or not a bool: a tap picks the default; a later request doesn't keep it (%s %s %s)"
			% [down_tap, down_odd, answers])
	answers.clear()
	# want_wheel's `release` (click-to-use: the hand button held for an item's uses): letting go of that button picks,
	# as E's release does; E's release no longer does; not an action: E's; the next request's only
	InputActions.ensure(false)
	ui.want_wheel(5000, true, func() -> bool: return true, &"hand_left")
	_show(_req("menu", {"entries": sink, "selected": 1}))
	w = ui.widget as RadialRequestWidget
	var rel_action: StringName = w.release_action if w != null else &""
	var rel_e_up := InputEventAction.new()
	rel_e_up.action = &"use_held"
	rel_e_up.pressed = false
	if w != null:
		w.handle_input(rel_e_up)
	var e_ignored := answers.is_empty() and w != null and w.hold
	var rel_lmb_up := InputEventMouseButton.new()
	rel_lmb_up.button_index = MOUSE_BUTTON_LEFT
	rel_lmb_up.pressed = false
	if w != null:
		w.handle_input(rel_lmb_up)
	var rel_pick: Array = answers.duplicate()
	ui.want_wheel(5000, true, func() -> bool: return true, &"no_such_action")
	_show(_req("menu", {"entries": sink, "selected": 1}))
	var odd_action: StringName = (ui.widget as RadialRequestWidget).release_action if ui.widget is RadialRequestWidget else &""
	ui.cancel_wheel()
	ui.want_wheel(5000, true, func() -> bool: return true, &"hand_left")
	_show(_req("popup", {"text": "Something else."}))
	_check.call(rel_action == &"hand_left" and e_ignored and rel_pick == [{"id": 7, "entry": 11}]
			and odd_action == &"use_held" and ui.wheel_release == &"",
			"wheel: want_wheel's `release` (a hand button): letting go of it picks, E's release doesn't; not an action: "
			+ "E's; a later request doesn't keep it (%s %s %s %s)" % [rel_action, e_ignored, rel_pick, odd_action])
	answers.clear()
	# F2: a quick tap's answer is only for the menu E itself caused: another key, click or pad button before it
	# comes cancels the wheel (that key's menu shows as a list, nothing picked unseen); E, releases, a modifier
	# alone, the mouse wheel and motion don't
	InputActions.ensure(false)   # E is `use_held`
	var e_key := InputEventKey.new()
	e_key.physical_keycode = KEY_E
	e_key.pressed = true
	var shift := InputEventKey.new()
	shift.physical_keycode = KEY_SHIFT
	shift.keycode = KEY_SHIFT
	shift.pressed = true
	var e_up := e_key.duplicate() as InputEventKey
	e_up.pressed = false
	var scroll := InputEventMouseButton.new()
	scroll.button_index = MOUSE_BUTTON_WHEEL_UP
	scroll.pressed = true
	var kept_by := []
	ui.want_wheel(5000, true)
	for ev: InputEvent in [e_key, shift, e_up, scroll, InputEventMouseMotion.new()]:
		ui.note_input(ev)
		if ui.wheel_until >= 0:
			kept_by.append(ev.get_class())
	var g_key := InputEventKey.new()
	g_key.physical_keycode = KEY_G
	g_key.pressed = true
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var pad_b := InputEventJoypadButton.new()
	pad_b.button_index = JOY_BUTTON_B
	pad_b.pressed = true
	var undone_by := []
	for ev: InputEvent in [g_key, click, pad_b]:
		ui.want_wheel(5000, true, func() -> bool: return false)
		ui.note_input(ev)
		if ui.wheel_until < 0 and not ui.wheel_down.is_valid():
			undone_by.append(ev.get_class())
	ui.want_wheel(5000, true)
	ui.note_input(g_key)
	_show(_req("menu", {"entries": sink, "selected": 1}))
	_check.call(kept_by.size() == 5 and undone_by.size() == 3 and ui.widget is ListRequestWidget and answers.is_empty(),
			"wheel: another key, click or pad button after E cancels the wheel: its menu is a list, nothing picked unseen; "
			+ "E, a release, Shift alone, the mouse wheel and motion keep it (%s, %s)" % [kept_by, undone_by])
	ui.clear()
	ui.want_wheel(5000, false)
	_show(_req("menu", {"entries": sink}))
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = -1.0
	ui.handle_input(stick)
	var pad_a := InputEventJoypadButton.new()
	pad_a.button_index = JOY_BUTTON_A
	pad_a.pressed = true
	ui.handle_input(pad_a)
	_expect({"id": 7, "entry": 10}, "wheel: a pad's stick points left, A picks wash")
	_check.call(InputActions.defaults(&"use_held").any(func(e: InputEvent) -> bool:
			return e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == JOY_BUTTON_A),
			"wheel: a pad's A is E by default")
	InputMap.add_action(&"prompt_test_act")
	var qk := InputEventKey.new()
	qk.physical_keycode = KEY_Q
	var pb := InputEventJoypadButton.new()
	pb.button_index = JOY_BUTTON_X
	InputMap.action_add_event(&"prompt_test_act", qk)
	InputMap.action_add_event(&"prompt_test_act", pb)
	var was := InputActions.pad_last
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_B
	press.pressed = true
	InputActions.note_device(press)
	var on_pad := InputActions.prompt_of(&"prompt_test_act")
	var small := InputEventMouseMotion.new()
	small.relative = Vector2(1, 0)   # a jiggle: still the pad
	InputActions.note_device(small)
	var still_pad := InputActions.pad_last
	var typed := InputEventKey.new()
	typed.physical_keycode = KEY_W
	typed.pressed = true
	InputActions.note_device(typed)
	var on_keys := InputActions.prompt_of(&"prompt_test_act")
	InputMap.erase_action(&"prompt_test_act")
	InputActions.pad_last = was
	_check.call(on_pad == "X" and still_pad and on_keys == InputActions.event_label(qk),
			"prompts: after a pad button they name the pad's (%s), after a key the key (%s)" % [on_pad, on_keys])
	ui.wheel_until = 0   # long past: a later menu is a list again
	_show(_req("menu", {"entries": sink}))
	_check.call(ui.widget is ListRequestWidget, "wheel: an old E press doesn't make a later menu a wheel")
	ui.clear()
	var path: String = preload("res://tests/test_dir.gd").path("hud_wheel.cfg")
	var hs := HudSettings.new()
	var menu := KeyMenu.new()
	menu.add_hud_settings(hs, path)
	menu.set_option(&"context_menu", 7)
	var refused_bad := hs.context_menu == HudSettings.MENU_HOLD
	menu.menu_pick.select(HudSettings.MENU_LIST)
	menu.menu_pick.item_selected.emit(HudSettings.MENU_LIST)
	var back := HudSettings.new()
	back.load_file(path)
	_check.call(refused_bad and hs.context_menu == HudSettings.MENU_LIST and back.context_menu == HudSettings.MENU_LIST,
			"wheel: the F1 option is checked, set and saved (%s)" % back.context_menu)
	menu.free()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[controls]\ncontext_menu=\"wheel\"\n")
	f.close()
	var junk := HudSettings.new()
	junk.load_file(path)
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[controls]\ncontext_menu=9\n")
	f.close()
	var high := HudSettings.new()
	high.load_file(path)
	_check.call(junk.context_menu == HudSettings.MENU_HOLD and high.context_menu == HudSettings.MENU_LIST,
			"wheel: a non-number in the file leaves hold, too high is clamped")

## Handedness (HudSettings.main_hand, flat screen): the F1 picker sets and saves it, a bad value is ignored there and
## in the file; keys 1 / 2 strike with the left / right hand whichever is main; the hands panel puts the main hand on
## the left for a left-hander.
func _test_main_hand(root: Node) -> void:
	var path := preload("res://tests/test_dir.gd").path("hud_hands.cfg")
	var hs := HudSettings.new()
	var menu := KeyMenu.new()
	menu.add_hud_settings(hs, path)
	var right_first := hs.main_hand == "right" and not hs.left_handed() and menu.main_pick.selected == 0 \
			and menu.main_pick.item_count == 2 and menu.main_pick.get_item_text(1) == "Left-handed"
	menu.main_pick.select(1)
	menu.main_pick.item_selected.emit(1)
	menu.main_pick.item_selected.emit(7)
	menu.set_option(&"main_hand", "both")
	menu.set_option(&"main_hand", 1)
	hs.main_hand = "LEFT"
	var back := HudSettings.new()
	back.load_file(path)
	_check.call(right_first and hs.main_hand == "left" and back.main_hand == "left" and back.left_handed(),
			"main hand: right unless picked; the F1 picker sets and saves left, bad values are ignored")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[hands]\nmain=\"middle\"\n")
	f.close()
	var junk := HudSettings.new()
	junk.main_hand = "left"
	junk.load_file(path)
	_check.call(junk.main_hand == "right", "main hand: anything else in the file is right")
	_check.call(HudSettings.hand_for("left", false) == "off" and HudSettings.hand_for("right", false) == "main"
			and HudSettings.hand_for("left", true) == "main" and HudSettings.hand_for("right", true) == "off",
			"main hand: the left key strikes with the off hand, or the main one when left-handed")
	var panel := HandsPanel.new()
	root.add_child(panel)
	panel.show_held({"seq": 1, "main": {"name": "knife"}, "off": {"name": "torch"}})
	var right_rows: Array = [(panel._rows[0]["label"] as Label).text, (panel._rows[1]["label"] as Label).text]
	panel.left_handed = true
	var left_rows: Array = [(panel._rows[0]["label"] as Label).text, (panel._rows[1]["label"] as Label).text]
	_check.call(right_rows == ["Left: torch", "Right: knife"] and left_rows == ["Left: knife", "Right: torch"],
			"main hand: the hands panel shows a left-hander's main hand on the left (%s %s)" % [right_rows, left_rows])
	panel.free()
	menu.free()


func _test_game_over(root: Node) -> void:
	var said := [Main.game_over_text("ended", "saved and quit"), Main.game_over_text("ended", "the character died"),
			Main.game_over_text("ended", "the game ended"), Main.game_over_text("ended", ""),
			Main.game_over_text("failed", "boom"), Main.game_over_text("ended", "odd"),
			Main.game_over_text("ended", "cancelled"), Main.game_over_text("failed", "character creation cancelled")]
	_check.call(said == [["Game saved.", true], ["Your character died.", false], ["The game ended.", false],
			["The game ended.", false], ["The game failed: boom", false], ["The game ended: odd", false],
			["", false], ["", false]],
			"game over: the menu's message per reason -> %s" % [said])
	var long_text: String = Main.game_over_text("failed", "x".repeat(5000))[0]
	_check.call(long_text.length() < 400, "game over: a long failure is cut (%d chars)" % long_text.length())
	var m := KeyMenu.new()
	root.add_child(m)
	var fired := [0]
	m.quit_to_menu.connect(func() -> void: fired[0] += 1)
	var hidden_at_first := not m.quit_button.visible
	m.show_quit_to_menu(true)
	m.visible = true
	m.quit_button.pressed.emit()
	_check.call(hidden_at_first and m.quit_button.visible and fired[0] == 1 and not m.visible,
			"F1: \"Save and quit to menu\" shows only for a live game, closes the menu and asks once (fired %d)"
			% fired[0])
	m.free()


func _test_world_setup() -> void:
	var w := WorldSetup.parse(JSON.stringify(WORLD_CATALOG))
	_check.call(w.ok and w.sliders.size() == 1 and w.options.size() == 4 and w.mods.size() == 5,
			"world: catalog parses, bad entries dropped")
	_check.call(w.picked_mods == (["dda"] as Array[String]) and w.problem().is_empty(), "world: default mods")
	_check.call(w.set_level("city", 2) and not w.set_level("city", 3) and not w.set_level("nope", 0),
			"world: slider levels checked")
	_check.call(w.set_value("I", 7) and not w.set_value("I", 11) and not w.set_value("I", "x")
			and w.set_value("B", true) and not w.set_value("S", "z") and w.set_value("S", "b")
			and w.set_value("M", 1) and not w.set_value("M", 3) and not w.set_value("nope", 1),
			"world: settings checked by type and range")
	_check.call(w.toggle_mod("addon") and w.picked_mods == (["dda", "base", "addon"] as Array[String]),
			"world: ticking adds dependencies")
	_check.call(not w.toggle_mod("rival") and w.conflict_of("rival") == "addon", "world: conflict blocks")
	_check.call(w.toggle_mod("base") and w.picked_mods == (["dda"] as Array[String]),
			"world: unticking drops dependents")
	_check.call(w.toggle_mod("aftershock") and w.picked_mods == (["aftershock"] as Array[String]),
			"world: one core mod at a time")
	w.toggle_mod("aftershock")
	_check.call(not w.problem().is_empty(), "world: no core mod caught")
	w.toggle_mod("dda")
	var a: Variant = JSON.parse_string(w.answer_json())
	_check.call(a is Dictionary and a["sliders"]["city"] == 2 and a["options"]["I"] == 7 and a["options"]["S"] == "b"
			and a["mods"] == ["dda"], "world: answer JSON %s" % a)
	_check.call(_show(_req("world_setup", {"text": JSON.stringify(WORLD_CATALOG), "title": "New world: X",
			"status": "bad slider"})), "world widget: shows")
	var wd := ui.widget as WorldSetupRequestWidget
	_check.call(wd != null and wd.status_label.text.contains("bad slider"), "world widget: sim status shown")
	_check.call(wd.set_option("I", 3) and not wd.set_option("I", 99), "world widget: setting")
	var row := wd._mod_ids.find("addon")
	_check.call(wd.pick_mod(row) and wd.model.picked_mods.has("base"), "world widget: tick a mod")
	wd.model.mods["base"]["name"] = "[img]res://x.tres[/img]"
	wd._show_mod(row)
	_check.call(not wd._mod_detail.text.contains("[img]") and wd._mod_detail.text.contains("Needs: [lb]img]"),
			"world widget: names in Needs are text, not markup")
	var e := InputEventKey.new()
	e.keycode = KEY_ENTER
	e.pressed = true
	e.ctrl_pressed = true
	ui.handle_input(e)
	_check.call(answers.size() == 1 and well_formed(answers[0]) and answers[0]["text"].contains("addon"),
			"world widget: Ctrl+Enter creates")
	_show(_req("world_setup", {"text": "nope"}))
	_key(KEY_ESCAPE)
	_expect({"id": 7, "cancel": true}, "world widget: bad catalog can still cancel")

## Esc / pad Start (BackOut): which events count, one thing per press in ORDER whatever order they were added in,
## a part that won't back out lets the next go, nothing open is "" (main opens the game menu); a prompt and E's
## waiting wheel take the Start-made Esc.
func _test_back_out() -> void:
	print("ui: back out")
	var key := func(code: Key, pressed: bool, echo: bool, shift: bool) -> InputEventKey:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = pressed
		k.echo = echo
		k.shift_pressed = shift
		return k
	var pad := func(b: JoyButton, pressed: bool) -> InputEventJoypadButton:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = pressed
		return e
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var backs := [key.call(KEY_ESCAPE, true, false, false), key.call(KEY_ESCAPE, true, false, true), pad.call(JOY_BUTTON_START, true),
			BackOut.esc()].map(func(e: InputEvent) -> bool: return BackOut.is_back(e))
	var others := [key.call(KEY_ESCAPE, false, false, false), key.call(KEY_ESCAPE, true, true, false), key.call(KEY_F1, true, false, false),
			pad.call(JOY_BUTTON_START, false), pad.call(JOY_BUTTON_B, true), pad.call(JOY_BUTTON_BACK, true), click, null] \
			.map(func(e: InputEvent) -> bool: return BackOut.is_back(e))
	_check.call(backs == [true, true, true, true] and not others.has(true),
			"back out: Esc (any modifiers) and pad Start count; a repeat, a release, F1, B, Back, a click don't (%s, %s)"
			% [backs, others])
	var b := BackOut.new()
	var up := {}
	var names := Array(BackOut.ORDER)
	names.reverse()   # added backwards: ORDER still decides
	for n: String in names:
		up[n] = true
		b.add(n, func() -> bool: return up[n], func() -> bool:
			up[n] = false
			return true)
	_check.call(b.open_now() == BackOut.ORDER, "back out: every step open, in ORDER (%s)" % [b.open_now()])
	var went := PackedStringArray()
	for i in BackOut.ORDER.size() + 1:
		went.append(b.step())
	var want := BackOut.ORDER.duplicate()
	want.append("")
	_check.call(went == want and b.open_now().is_empty(),
			"back out: one step per press, topmost first: %s, then nothing (the game menu)" % [went])
	_check.call(not b.add("nope", func() -> bool: return true, func() -> bool: return true) and b.step() == "",
			"back out: a name not in ORDER isn't added")
	up["prompt"] = true
	up["look"] = true
	b.add("prompt", func() -> bool: return up["prompt"], func() -> bool: return false)   # a prompt that can't cancel
	_check.call(b.step() == "look" and b.step() == "" and up["prompt"],
			"back out: a part that won't back out lets the next one go, then the menu")
	# the real prompt and wheel steps, as main adds them, with the Esc Start stands for
	var p := BackOut.new()
	p.add("prompt", func() -> bool: return ui.is_showing() and not ui.is_held(),
			func() -> bool: return ui.handle_input(BackOut.esc()))
	p.add("wheel", func() -> bool: return ui.wheel_waiting(), func() -> bool:
		ui.cancel_wheel()
		return true)
	_show(_req("menu", {"title": "Wait for how long?", "entries": _entries(["Wait 5 minutes", "Sleep"], 10)}))
	ui.want_wheel(500, false)
	var first := p.step()
	_expect({"id": 7, "cancel": true}, "back out: Start on a list cancels it first (%s)" % first)
	var second := p.step()
	_check.call(first == "prompt" and second == "wheel" and not ui.wheel_waiting() and p.step() == "",
			"back out: then E's waiting wheel, then nothing (%s, %s)" % [first, second])
