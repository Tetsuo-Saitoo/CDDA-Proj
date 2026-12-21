class_name KeyMenu
extends "res://scripts/ui/key_menu_options.gd"
## Key menu (F1): every action with two key slots and a pad slot. Click a key slot, then press a key or mouse
## button (modifiers count: Shift+E is its own key; a modifier alone binds when let go); click the pad slot,
## then press a pad button or push a stick / trigger one way. Esc cancels, Backspace clears the slot. Each change is saved at once (InputActions.save_bindings); a key that another action also uses is
## kept on both and named in the status line. While open the menu takes every key, so nothing reaches the game.
## With a pad: the D-pad or left stick picks a slot (highlighted), A starts setting it, B / Back / Start close,
## X swaps in the Cheats page (when it may show), where the D-pad, stick and A work its controls (CheatPanel.pad_*;
## the VR stick's ui_* actions too).
## With add_hud_settings() it is the game menu (Esc with nothing open, or F1; main.gd _open_key_menu): it opens on the
## Options page, an OptionsList of every setting as a row "name  value" under section headings (Gameplay, Controls,
## View, HUD, Messages, Display, Sound, Eye tracking, Debug), saved in user://hud.cfg (main applies them on
## hud_changed). There the arrows pick and change a row, Enter / Space changes it, the pad's D-pad and A and the VR
## stick do the same. The "Keys" button (or the Controls > Keys row) shows the key list, "Options" goes back.
## With add_cheat_page() a "Cheats" button swaps the page for the CheatPanel; it shows only while cheats are allowed
## (the debug switch, or cheats_forced by --test / --cheats).
## The code is split by feature along an extends chain, each part calling only the parts below it:
## key_menu_base.gd (signals, constants, state, the page swap, the key list's texts) < key_menu_capture.gd
## (binding capture, every key and pad event while open) < key_menu_options.gd (the Options page's rows) < this
## file (building the menu, adding the Cheats page, opening).


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = MARGIN.x
	offset_top = MARGIN.y
	offset_right = -MARGIN.x
	offset_bottom = -MARGIN.y
	visible = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.08, 0.1, 0.96)
	bg.set_content_margin_all(12)
	add_theme_stylebox_override("panel", bg)
	var box := VBoxContainer.new()
	_box = box
	add_child(box)
	var title := Label.new()
	title.text = KEYS_TITLE
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # a narrow window wraps it, not the menu
	_title = title
	box.add_child(title)
	_settings_scroll = ScrollContainer.new()
	_settings_scroll.name = "SettingsScroll"
	_settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_settings_scroll.visible = false   # until there are options (add_hud_settings / add_hints) and open shows them
	box.add_child(_settings_scroll)
	box.minimum_size_changed.connect(_fit_margins, CONNECT_DEFERRED)   # the title or bar wrapped: refit
	resized.connect(_fit_margins)
	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO   # the key columns scroll sideways on a narrow window
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 1 + SLOTS + PAD_SLOTS
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	var group := ""
	for a: Array in InputActions.ACTIONS:
		if a[1] != group:
			group = a[1]
			for i in grid.columns:
				var h := Label.new()
				h.text = group if i == 0 else ("pad" if i == 1 + SLOTS else "")
				h.add_theme_color_override("font_color", WARN)
				grid.add_child(h)
		var l := Label.new()
		l.text = a[2]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # a narrow window wraps the text, not the menu
		l.custom_minimum_size = Vector2(LABEL_MIN_W, 0)
		grid.add_child(l)
		var row: Array[Button] = []
		for s in SLOTS + PAD_SLOTS:
			var b := Button.new()
			b.custom_minimum_size = Vector2(140 if s < SLOTS else 110, 0)
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(start_capture.bind(a[0], s))
			grid.add_child(b)
			row.append(b)
		_buttons[a[0]] = row
	var bar := HFlowContainer.new()   # wraps on a narrow window
	box.add_child(bar)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar.add_child(_status)
	page_button = Button.new()
	page_button.text = "Options"
	page_button.focus_mode = Control.FOCUS_NONE
	page_button.visible = false
	page_button.pressed.connect(func() -> void: show_page(PAGE_KEYS if showing_options() else PAGE_OPTIONS))
	bar.add_child(page_button)
	cheats_button = Button.new()
	cheats_button.text = "Cheats"
	cheats_button.focus_mode = Control.FOCUS_NONE
	cheats_button.visible = false
	cheats_button.pressed.connect(func() -> void: show_cheats(not showing_cheats()))
	bar.add_child(cheats_button)
	quit_button = Button.new()
	quit_button.text = "Save and quit to menu"
	quit_button.focus_mode = Control.FOCUS_NONE
	quit_button.visible = false
	quit_button.pressed.connect(func() -> void:
		close()
		quit_to_menu.emit())
	bar.add_child(quit_button)
	for t: String in ["Reset all keys", "Close"]:
		var b := Button.new()
		b.text = t
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(reset_all if t == "Reset all keys" else close)
		bar.add_child(b)
		if t == "Reset all keys":
			reset_button = b


func show_quit_to_menu(on: bool) -> void:
	quit_button.visible = on


## Adds the Cheats page (in place of the key list while shown) and its button in the bottom bar.
func add_cheat_page(panel: CheatPanel) -> void:
	cheat_page = panel
	panel.auto_pause_set.connect(_on_cheat_auto_pause)
	cheat_scroll = ScrollContainer.new()
	cheat_scroll.name = "CheatScroll"
	cheat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cheat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cheat_scroll.visible = false
	_box.add_child(cheat_scroll)
	_box.move_child(cheat_scroll, _scroll.get_index() + 1)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cheat_scroll.add_child(panel)
	panel.visible = false
	_update_cheats_button()


## Opens on page `page` (PAGE_OPTIONS or PAGE_KEYS); "" = Options when there are any (Esc, F1), else Keys.
func open(page := "") -> void:
	visible = true
	_fit_margins()   # the window may have changed while it was shut
	if compass_slider != null:
		_load_values()
	if hints_check != null:
		hints_check.set_pressed_no_signal(hints.enabled)
	if cheats_button != null:
		_update_cheats_button()
		show_cheats(false)
	_capture = []
	_axis_held.clear()
	show_page(page if page == PAGE_KEYS or page == PAGE_OPTIONS else PAGE_OPTIONS)
	if options != null:
		options_opening.emit()
		options.sync()
		if options.picked == null:
			options.move(0)   # the first row lit: the arrows start there
	_status.text = ("Each change is saved at once (%s)." % hud_path.get_file()) if showing_options() \
			else "Saved in %s" % ProjectSettings.globalize_path(save_path)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
