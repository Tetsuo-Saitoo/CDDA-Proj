class_name OptionsList
extends VBoxContainer
## The Options page of the game menu (KeyMenu: Esc with nothing open, or F1): every setting is a row, its name on the
## left and its current value on the right, under a section heading (Gameplay, Controls, View, HUD, ...).
## The value is a plain control the mouse works as usual: a switch (CheckBox; its text names the value: On / Off),
## a choice (OptionButton: a click lists the choices), a number (HSlider, its value shown beside it) or a button. A
## click on a row's name picks the row.
## Keys (KeyMenu.take hands them over while this page shows; fixed like a prompt's): Up / Down pick a row, Left /
## Right change its value (a switch flips, a choice steps round, a number steps and stops at its ends), Enter or Space
## changes it too (a number steps up, a button presses). The pad's D-pad / stick and the VR stick's ui_* actions come
## as move / change / accept. Each change goes through the control's own signal (toggled, item_selected,
## value_changed, pressed), so the owner's handler saves it as it would a click.

const NAME_MIN_W := 150.0   # the name wraps down to this (a narrow window, a big menu size)
const VALUE_W := 240.0       # the value column: the same width on every row
const MAX_MIN_W := 480.0     # the page's whole minimum width stays under this (ui_tests)
const REPEAT_GAP_MS := 250   # a change in the same direction this soon after the last: a held stick repeating
const NUMBER_TEXT_W := 56.0  # a number's value text beside its slider
const HEADING := Color(1.0, 0.75, 0.3)
const PICKED_BG := Color(1.0, 0.8, 0.35, 0.2)
const DISABLED := Color(1, 1, 1, 0.45)
const ON_OFF: PackedStringArray = ["Off", "On"]
enum { SWITCH, CHOICE, NUMBER, BUTTON }

## The row picked with the keys or the pad (or a click), null for none yet.
var picked: Control = null
var _info := {}        # row -> {kind, value: Control, name: Label, texts, step}
var _row_of := {}      # value control -> its row
var _sections := {}    # section name -> the box its rows go in
var _last_change := {"step": 0, "at": -100000}   # change_repeating: the last one
var _plain := StyleBoxFlat.new()
var _lit := StyleBoxFlat.new()


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	for sb: StyleBoxFlat in [_plain, _lit]:
		sb.set_content_margin_all(3)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
	_plain.bg_color = Color(0, 0, 0, 0)
	_lit.bg_color = PICKED_BG


## Adds a row to `section` (made under its heading the first time, after the sections already there) for `value`:
## a CheckBox (a switch: `texts` name its off and on values), an OptionButton, a Range with `shown` (the Label that
## shows its value; `step`: how far a key moves it, 0 = the range's own step) or a Button. Returns the row.
func add_row(section: String, title: String, tip: String, value: Control, shown: Label = null,
		texts: PackedStringArray = ON_OFF, step := 0.0) -> Control:
	var kind := _kind_of(value)
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _plain)
	row.tooltip_text = tip
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	row.add_child(line)
	var name_label := Label.new()
	name_label.text = title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.custom_minimum_size = Vector2(NAME_MIN_W, 0)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_child(name_label)
	var cell := HBoxContainer.new()   # the value column
	cell.custom_minimum_size = Vector2(VALUE_W, 0)
	line.add_child(cell)
	value.tooltip_text = tip
	value.focus_mode = Control.FOCUS_NONE   # the keys stay with the menu (KeyMenu.take)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.add_child(value)
	if shown != null:
		shown.custom_minimum_size = Vector2(NUMBER_TEXT_W, 0)
		shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cell.add_child(shown)
	_section(section).add_child(row)
	_info[row] = {"kind": kind, "value": value, "name": name_label, "texts": texts, "step": step}
	_row_of[value] = row
	row.gui_input.connect(_on_click.bind(row))
	value.gui_input.connect(_on_click.bind(row))   # a click on the value picks its row too
	if kind == SWITCH:
		(value as CheckBox).toggled.connect(func(_on: bool) -> void: _show_row(row))
	_show_row(row)
	return row


## Every row, in the order they show (section by section).
func rows() -> Array[Control]:
	var out: Array[Control] = []
	for sec: Node in get_children():
		var box := sec.get_child(1) if sec.get_child_count() > 1 else null
		if box == null:
			continue
		for r: Node in box.get_children():
			if _info.has(r):
				out.append(r as Control)
	return out


## The section names, in order.
func sections() -> PackedStringArray:
	return PackedStringArray(_sections.keys())


## The section the row of `value` (its control) is in, "" for none.
func section_of(value: Control) -> String:
	var row: Control = _row_of.get(value)
	for s: String in _sections:
		if row != null and (_sections[s] as Node).is_ancestor_of(row):
			return s
	return ""


## The row of the setting `value` (its control), null for none.
func row_of(value: Control) -> Control:
	return _row_of.get(value)


## The name a row shows for the setting `value` (its control), "" for none.
func name_of(value: Control) -> String:
	var row: Control = _row_of.get(value)
	return (_info[row]["name"] as Label).text if row != null else ""


## The value a row shows: a switch's On / Off text, a choice's item, a number's text, a button's text.
func value_text(value: Control) -> String:
	var row: Control = _row_of.get(value)
	if row == null:
		return ""
	var i: Dictionary = _info[row]
	match int(i["kind"]):
		CHOICE:
			var ob := value as OptionButton
			return ob.get_item_text(ob.selected) if ob.selected >= 0 else ""
		NUMBER:
			var l := (value.get_parent().get_child(1) as Label) if value.get_parent().get_child_count() > 1 else null
			return l.text if l != null else str(snappedf((value as Range).value, 0.01))
	return (value as Button).text


## The control of the picked row, or null.
func picked_value() -> Control:
	return _info[picked]["value"] if picked != null and _info.has(picked) else null


## Picks row `row` (one of rows()) and scrolls it into view.
func pick(row: Control) -> void:
	if row != null and not _info.has(row):
		return
	if picked != null and is_instance_valid(picked):
		picked.add_theme_stylebox_override("panel", _plain)
	picked = row
	if row == null:
		return
	row.add_theme_stylebox_override("panel", _lit)
	var sc := get_parent() as ScrollContainer   # KeyMenu's: the pick scrolls into view
	if sc != null and sc.is_inside_tree():
		var box := row.get_parent()   # a section's first row: its heading comes into view too
		var heading := box.get_parent().get_child(0) as Control if box.get_index() == 1 and row.get_index() == 0 else null
		sc.ensure_control_visible.call_deferred(row)   # after the layout (a page just shown has none yet)
		if heading != null:
			sc.ensure_control_visible.call_deferred(heading)


## Up / Down: picks the row `step` rows on, kept in the list; the first move with nothing picked picks the first row.
func move(step: int) -> void:
	var all := rows()
	if all.is_empty():
		return
	var i := all.find(picked)
	pick(all[0] if i < 0 else all[clampi(i + step, 0, all.size() - 1)])


## Left / Right (`step` -1 / 1) on the picked row: a switch flips, a choice steps round, a number steps (stopping at its
## ends), a button presses (Right only). Nothing picked yet: picks the first row. A greyed-out row doesn't change.
## `held`: a repeat of a held key or stick: only a number steps on (a switch or choice changes once per press, not
## on and off at the repeat rate: each change is saved and may reset the window or the clock).
func change(step: int, held := false) -> void:
	if picked == null:
		move(0)
		return
	var i: Dictionary = _info[picked]
	var v: Control = i["value"]
	if v is BaseButton and (v as BaseButton).disabled:
		return
	if held and int(i["kind"]) != NUMBER:
		return
	match int(i["kind"]):
		SWITCH:
			var c := v as CheckBox
			c.button_pressed = not c.button_pressed   # emits toggled: the owner saves it
		CHOICE:
			var ob := v as OptionButton
			if ob.item_count > 0:
				var n := posmod(ob.selected + signi(step), ob.item_count)
				ob.select(n)
				ob.item_selected.emit(n)   # select() alone doesn't emit it
		NUMBER:
			var r := v as Range
			if not r.editable:
				return
			var by: float = i["step"] if float(i["step"]) > 0.0 else r.step
			var before := r.value
			r.set_value_no_signal(clampf(before + signf(step) * by, r.min_value, r.max_value))
			if not is_equal_approx(r.value, before):
				r.value_changed.emit(r.value)   # once, in the tree or not
		BUTTON:
			if step > 0:
				(v as Button).pressed.emit()


## change() from a source that repeats without saying so (the VR panel's stick: ui_left / ui_right every
## VrPanel.REPEAT_S while held): the same direction again within REPEAT_GAP_MS counts as held.
func change_repeating(step: int) -> void:
	var now := Time.get_ticks_msec()
	var held: bool = int(_last_change["step"]) == signi(step) and now - int(_last_change["at"]) < REPEAT_GAP_MS
	_last_change = {"step": signi(step), "at": now}
	change(step, held)


## Enter / Space / A on the picked row: a switch flips, a choice goes to the next, a number steps up, a button presses.
func accept() -> void:
	change(1)


## A key while this page shows (KeyMenu.take): the arrows (held: repeat), Enter / Space. True when used.
func handle_key(k: InputEventKey) -> bool:
	if k == null or not k.pressed:
		return false
	var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
	match code:
		KEY_UP:
			move(-1)
		KEY_DOWN:
			move(1)
		KEY_LEFT:
			change(-1, k.echo)
		KEY_RIGHT:
			change(1, k.echo)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not k.echo:
				accept()
		_:
			return false
	return true


## Shows every row as its control is now (a switch's On / Off, greyed-out rows): after values were set without their
## signals (KeyMenu.open, show_clock).
func sync() -> void:
	for row: Control in _info:
		_show_row(row)


func _show_row(row: Control) -> void:
	var i: Dictionary = _info[row]
	var v: Control = i["value"]
	if int(i["kind"]) == SWITCH:
		var texts: PackedStringArray = i["texts"]
		(v as CheckBox).text = texts[1] if (v as CheckBox).button_pressed else texts[0]
	var off: bool = (v is BaseButton and (v as BaseButton).disabled) or (v is Range and not (v as Range).editable)
	(i["name"] as Label).modulate = DISABLED if off else Color.WHITE


func _on_click(e: InputEvent, row: Control) -> void:
	var mb := e as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		pick(row)


## Makes section `title` (its heading) now, after the sections already there, so it keeps its place when its rows
## come later (KeyMenu: "VR", whose rows VrOptions adds); its rows still go in through add_row.
func add_section(title: String) -> void:
	_section(title)


## The box section `title`'s rows go in, made (with its heading) the first time.
func _section(title: String) -> VBoxContainer:
	if _sections.has(title):
		return _sections[title]
	var sec := VBoxContainer.new()
	sec.name = title.validate_node_name()
	sec.add_theme_constant_override("separation", 2)
	var h := Label.new()
	h.text = title
	h.add_theme_color_override("font_color", HEADING)
	h.add_theme_font_size_override("font_size", 18)
	sec.add_child(h)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	sec.add_child(box)
	add_child(sec)
	_sections[title] = box
	return box


static func _kind_of(value: Control) -> int:
	if value is CheckBox:
		return SWITCH
	if value is OptionButton:
		return CHOICE
	if value is Range:
		return NUMBER
	return BUTTON
