extends "res://scripts/ui/key_menu_capture.gd"
## Part of KeyMenu (key_menu.gd): the Options page: every setting as a row under its section (add_hud_settings,
## add_hints), each saved in user://hud.cfg as it changes (hud_changed), and the rows shown as the settings are
## now (_load_values, show_clock).

var real_time_check: CheckBox   # the Time row (ClockControl)
var auto_pause_check: CheckBox
var compass_slider: HSlider
var _compass_value: Label
var debug_check: CheckBox
var mood_check: CheckBox
var hurt_check: CheckBox
var ride_check: CheckBox   # HUD row: the driving HUD on a vehicle
var ride_fp_check: CheckBox   # HUD row: the driving HUD in first person at the controls too
var key_help_check: CheckBox   # HUD row: the key help along the top, or one short line
var key_help_error := ""   # why the last Key help change wasn't saved ("" = saved); main says it in play
var flash_check: CheckBox
## G1: the message feed's filter, one box per HudSettings.FEED_GROUPS group (checked = shown).
var feed_checks := {}
var eye_checks := {}   # HudSettings.EYE_FEATURES id -> its CheckBox
## G7 options (HudSettings look_speed, invert_y, fov, render_scale, ui_scale, fullscreen, vsync, weather_quality).
var look_slider: HSlider
var invert_check: CheckBox
var ui_slider: HSlider
var weather_pick: OptionButton
var menu_pick: OptionButton   # HudSettings.context_menu: how E shows an object's choices
var main_pick: OptionButton   # HudSettings.main_hand, in MAIN_HANDS' order
var drive_pick: OptionButton  # HudSettings.drive, in DRIVE_VIEWS' order
var top_pick: OptionButton    # HudSettings.top_up, in TOP_UPS' order
const TOP_NAMES := ["turns with you", "north up"]   # TOP_UPS' order
var recentre_check: CheckBox  # HudSettings.recentre
var cursor_check: CheckBox    # HudSettings.cursor_toggle
var use_hold_slider: HSlider   # HudSettings.use_hold_ms (lead-combat's hand use)
var _use_hold_value: Label
## Gameplay > Door drag: HudSettings.drag_turns_view as a named choice, DRAG_NAMES[0] = false (the default).
var drag_view_pick: OptionButton
const DRAG_NAMES := ["keep the view still", "turn the view with the door"]
const DRIVE_NAMES := ["first person", "chase", "top-down"]   # DRIVE_VIEWS' order
const HAND_NAMES := ["Right-handed", "Left-handed"]   # HudSettings.MAIN_HANDS' order
const SHOWN_HIDDEN: PackedStringArray = ["Hidden", "Shown"]   # a Messages row's values (off, on)
const CURSOR_NAMES: PackedStringArray = ["hold to show the cursor", "press to show / hide it"]   # cursor_toggle off, on
var keys_row_button: Button   # Options > Controls > Keys: shows the key list
var volume_slider: HSlider
var ambience_slider: HSlider
## G6 (add_hints): the hints and their on / off box.
var hints: Hints
var hints_check: CheckBox
var hints_again: Button
var fov_slider: HSlider
var scale_slider: HSlider
var fullscreen_check: CheckBox
var vsync_check: CheckBox
var _option_values := {}   # option key -> the Label after its slider
const FEED_TIPS := {
	"good": "Good things that happen to you: healing, learning, a good find.",
	"bad": "Bad or mixed things that happen to you: hits, pain, a skill getting rusty.",
	"warning": "Dangers: a monster comes into view, an alarm, a noise.",
	"info": "What you examine or look at, how something works.",
	"other": "Everything else: misses, small things.",
}


## Adds the Options page: every HUD setting and G7 option as a row (OptionsList), each saved in user://hud.cfg under
## its own key as it changes (main applies them on hud_changed).
func add_hud_settings(settings: HudSettings, path := HudSettings.FILE) -> void:
	hud = settings
	hud_path = path
	_ensure_options()
	real_time_check = _switch("Gameplay", "Real time", settings.real_time, _on_real_time,
			"On: the game runs on its own, a second a turn. Off: it waits for you each turn. VR always runs in real time.")
	auto_pause_check = _switch("Gameplay", "Pause when a hostile comes into view", settings.auto_pause, _on_auto_pause,
			"Real time only. The time pause key goes on.")
	drag_view_pick = _choice("Gameplay", "Door drag", DRAG_NAMES, 1 if settings.drag_turns_view else 0,
			"In first person, while the mouse drags a door, drawer or lid: the view holds still and turns again once you "
			+ "let go, or the mouse turns the view with it. Carried items turn the view either way.",
			func(i: int) -> void: set_option(&"drag_turns_view", i == 1))
	_controls_rows(settings)
	_view_rows(settings)
	_hud_rows(settings)
	_display_rows(settings)
	volume_slider = _option_slider("Sound", "Volume", HudSettings.VOLUMES, 0.05, settings.volume, &"volume",
			"How loud the game is: weather, hits, shots, explosions. 0 is silent.")
	ambience_slider = _option_slider("Sound", "Weather sounds", HudSettings.VOLUMES, 0.05, settings.ambience_volume,
			&"ambience_volume", "Rain, wind and thunder, under the volume above.")
	for id: String in HudSettings.EYE_FEATURES:   # one switch per feature; the first is the master switch
		var f: Array = HudSettings.EYE_FEATURES[id]
		eye_checks[id] = _switch("Eye tracking", f[0], settings.eye_switch(id), _on_eye.bind(id), f[2])
	options.add_section("VR")   # the headset's settings (lead-vr's VrOptions adds the rows, main.gd), before Debug
	debug_check = _switch("Debug", "Cheats page (testing)", settings.debug_cheats, _on_debug_cheats,
			"Shows the Cheats button here (testing only; off by default).")
	_show_eyes()
	_show_compass_value()
	_show_options()


## Options > Controls: the Keys row (the key list), look speed, invert, main hand, E's menu, the cursor key.
func _controls_rows(settings: HudSettings) -> void:
	keys_row_button = Button.new()
	keys_row_button.text = "Change keys..."
	keys_row_button.pressed.connect(show_page.bind(PAGE_KEYS))
	options.add_row("Controls", "Keys", "Every action's keys and pad buttons (the Keys button below too).",
			keys_row_button)
	look_slider = _option_slider("Controls", "Look speed", HudSettings.LOOK_SPEEDS, 0.05, settings.look_speed,
			&"look_speed", "How far the view turns for a mouse move.", 0.25)
	invert_check = _option_check("Controls", "Invert look up / down", &"invert_y", settings.invert_y,
			"Moving the mouse up looks down.")
	main_pick = _choice("Controls", "Main hand", HAND_NAMES, maxi(HudSettings.MAIN_HANDS.find(settings.main_hand), 0),
			"Your main hand: the keys for the left and right hand strike with that hand, and the gun rests on that "
			+ "side. The headset has its own in its menu.",
			func(i: int) -> void:
				if i >= 0 and i < HudSettings.MAIN_HANDS.size():
					set_option(&"main_hand", HudSettings.MAIN_HANDS[i]))
	menu_pick = _choice("Controls", "Object menu (E)", HudSettings.MENU_NAMES,
			clampi(settings.context_menu, 0, HudSettings.MENU_NAMES.size() - 1),
			"How E shows an object's choices (a sink: drink, fill, empty, wash): a wheel where each choice has its own "
			+ "place, picked by letting go of E or by a click, or the game's list.",
			func(i: int) -> void: set_option(&"context_menu", i))
	cursor_check = _option_check("Controls", "Cursor key", &"cursor_toggle", settings.cursor_toggle,
			"In first person the mouse looks around; the cursor key (Keys: View) shows the mouse cursor while you hold "
			+ "it, or a press shows it and the next press hides it.", CURSOR_NAMES)
	_use_hold_value = Label.new()
	use_hold_slider = _slider("Controls", "Hold for an item's uses", Vector2(HudSettings.USE_HOLD_MS), 50.0,
			settings.use_hold_ms, _use_hold_value, "A click on what a hand holds (not a weapon) does its main use: eat, "
			+ "drink, read, switch on. Held this long, it lists the item's other uses instead.", 100.0, _on_use_hold)
	_use_hold_value.text = "%.2f s" % (settings.use_hold_ms / 1000.0)


## Options > View: field of view, the driving view, the top-down view, recentring while driving.
func _view_rows(settings: HudSettings) -> void:
	fov_slider = _option_slider("View", "Field of view", HudSettings.FOVS, 1.0, settings.fov, &"fov",
			"How wide the view is, in degrees across the screen's height.", 5.0)
	drive_pick = _choice("View", "Driving view", DRIVE_NAMES, maxi(HudSettings.DRIVE_VIEWS.find(settings.drive), 0),
			"The view while you drive: through your own eyes, a camera behind and above the vehicle, or from above. "
			+ "V while driving picks the next.",
			func(i: int) -> void:
				if i >= 0 and i < HudSettings.DRIVE_VIEWS.size():
					set_option(&"drive", HudSettings.DRIVE_VIEWS[i]))
	top_pick = _choice("View", "Top-down view", TOP_NAMES, maxi(HudSettings.TOP_UPS.find(settings.top_up), 0),
			"The top-down view turns smoothly with the way you face (driving: the vehicle's), or keeps north up.",
			func(i: int) -> void:
				if i >= 0 and i < HudSettings.TOP_UPS.size():
					set_option(&"top_up", HudSettings.TOP_UPS[i]))
	recentre_check = _option_check("View", "Recentre while driving", &"recentre", settings.recentre,
			"Driving in first person, the view eases back to the road when the mouse rests for a moment.")


## Options > HUD and Messages: the compass, key help, the screen tints, the driving gauge, the feed's groups.
func _hud_rows(settings: HudSettings) -> void:
	_compass_value = Label.new()
	compass_slider = _slider("HUD", "Compass opacity", Vector2(HudSettings.MIN_COMPASS_OPACITY, 1.0), 0.05,
			settings.compass_opacity, _compass_value, "0 hides the compass.", 0.0, _on_compass_opacity)
	key_help_check = _switch("HUD", "Key help", settings.key_help, _on_key_help,
			"The keys along the top of the screen; its key (F6 at first) flips it in play. Off: only that key, at the "
			+ "end of the top lines (the Keys page lists them all).")
	mood_check = _switch("HUD", "Mood tint", settings.mood_cues, _on_mood_cues,
			"Tints the edges of the view when your character's mood is low or high.")
	hurt_check = _switch("HUD", "Hurt tint", settings.hurt_cues, _on_hurt_cues,
			"Darkens the edges of the view red when you are hit or bleeding.")
	ride_check = _switch("HUD", "Driving gauge", settings.ride_hud, _on_ride_hud,
			"The speed gauge and the vehicle's fuel, battery and health while you're on a vehicle.")
	ride_fp_check = _switch("HUD", "Gauge in first person", settings.ride_hud_fp, _on_ride_hud_fp,
			"At a vehicle's controls in first person its own dashboard shows the speed. On: the driving gauge shows "
			+ "there too.")
	for g: String in HudSettings.FEED_GROUPS:   # on = shown in the message feed
		feed_checks[g] = _switch("Messages", HudSettings.FEED_GROUPS[g], not settings.feed_hidden.has(g),
				_on_feed_group.bind(g), FEED_TIPS[g], SHOWN_HIDDEN)


## Options > Display: fullscreen, vsync, the 3D resolution, the menu size, weather detail, bright flashes.
func _display_rows(settings: HudSettings) -> void:
	fullscreen_check = _option_check("Display", "Fullscreen", &"fullscreen", settings.fullscreen,
			"Fills the screen (off: a window).")
	vsync_check = _option_check("Display", "Vsync", &"vsync", settings.vsync,
			"Waits for the screen: no tearing. Off can be faster but tears.")
	scale_slider = _option_slider("Display", "3D resolution", HudSettings.RENDER_SCALES, 0.05, settings.render_scale,
			&"render_scale", "Lower draws the world with fewer pixels: faster, softer. The menus stay sharp.")
	ui_slider = _option_slider("Display", "Menu size", HudSettings.UI_SCALES, 0.05, settings.ui_scale, &"ui_scale",
			"The size of the menus and the HUD. Applies when this menu closes.")
	var qualities: Array = []
	for n: String in WeatherView.QUALITY_NAMES:   # index = WeatherView.MINIMAL, LOW, HIGH
		qualities.append(n.capitalize())
	weather_pick = _choice("Display", "Weather detail", qualities,
			clampi(settings.weather_quality, 0, WeatherView.QUALITY_NAMES.size() - 1),
			"How much rain, snow and cloud is drawn. Low and Minimal are lighter on the GPU; the darker light, the fog "
			+ "and the sound stay.",
			func(i: int) -> void: set_option(&"weather_quality", i))
	flash_check = _switch("Display", "Bright flashes", settings.weather_flash, _on_weather_flash,
			"Lightning and muzzle flashes. Off: thunder and recoil only.")


## G6: Options > Gameplay: show hints on / off, and "Show hints again" (Hints.reset).
func add_hints(h: Hints) -> void:
	hints = h
	_ensure_options()
	var set_on := func(on: bool) -> void: hints.set_enabled(on)
	hints_check = _switch("Gameplay", "Hints", h.enabled, set_on,
			"Short tips the first time you meet something (each shows once).")
	hints_again = Button.new()
	hints_again.text = "Show hints again"
	hints_again.pressed.connect(func() -> void:
		hints.reset()
		_status.text = "Each hint shows once more.")
	options.add_row("Gameplay", "Hints seen", "Every hint shows once more.", hints_again)


## The Options page's list, made the first time (in the Options scroll).
func _ensure_options() -> OptionsList:
	if options == null:
		options = OptionsList.new()
		options.name = "Options"
		_settings_scroll.add_child(options)
	return options


## A switch row in `section`: `call` gets toggled (on); `texts` name its off and on values.
func _switch(section: String, title: String, on: bool, call: Callable, tip: String,
		texts: PackedStringArray = OptionsList.ON_OFF) -> CheckBox:
	var c := CheckBox.new()
	c.button_pressed = on
	options.add_row(section, title, tip, c, null, texts)
	c.toggled.connect(call)
	return c


## A choice row in `section` with `items`, `selected` picked: `call` gets item_selected (index).
func _choice(section: String, title: String, items: Array, selected: int, tip: String, call: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for n: String in items:
		ob.add_item(n)
	ob.select(selected)
	options.add_row(section, title, tip, ob)
	ob.item_selected.connect(call)
	return ob


## A number row in `section`: a slider within `limits`, its value shown in `shown`; `call` gets value_changed.
## `key_step`: how far the arrow keys move it (0: `step`).
func _slider(section: String, title: String, limits: Vector2, step: float, value: float, shown: Label, tip: String,
		key_step: float, call: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = limits.x
	s.max_value = limits.y
	s.step = step
	s.scrollable = false   # the wheel scrolls the long Options list, not a slider passing under the pointer
	s.custom_minimum_size = Vector2(110, 0)
	s.value = value
	options.add_row(section, title, tip, s, shown, OptionsList.ON_OFF, key_step)
	s.value_changed.connect(call)
	return s


## A number row for option `key` (set_option); its value text is _option_values[key] (_show_options).
func _option_slider(section: String, title: String, limits: Vector2, step: float, value: float, key: StringName,
		tip: String, key_step := 0.0) -> HSlider:
	var l := Label.new()
	_option_values[key] = l
	var call := func(v: float) -> void: set_option(key, v)
	return _slider(section, title, limits, step, value, l, tip, key_step, call)


## A switch row for option `key` (set_option).
func _option_check(section: String, title: String, key: StringName, on: bool, tip: String,
		texts: PackedStringArray = OptionsList.ON_OFF) -> CheckBox:
	var call := func(v: bool) -> void: set_option(key, v)
	return _switch(section, title, on, call, tip, texts)


## G7: sets one of the options (a HudSettings field), saves it, shows it; main applies it on hud_changed.
func set_option(key: StringName, v: Variant) -> void:
	if not key in [&"look_speed", &"invert_y", &"fov", &"render_scale", &"ui_scale", &"fullscreen", &"vsync",
			&"weather_quality", &"volume", &"ambience_volume", &"main_hand", &"context_menu", &"drive", &"top_up",
			&"recentre", &"cursor_toggle", &"drag_turns_view"]:
		return
	if key == &"top_up" and not (v is String and v in HudSettings.TOP_UPS):
		return
	if key in [&"recentre", &"cursor_toggle", &"drag_turns_view"] and not v is bool:
		return
	if key == &"main_hand" and not (v is String and v in HudSettings.MAIN_HANDS):
		return
	if key == &"drive" and not (v is String and v in HudSettings.DRIVE_VIEWS):
		return
	if key == &"context_menu" and not (v is int and v >= HudSettings.MENU_HOLD and v <= HudSettings.MENU_LIST):
		return
	hud.set(key, v)
	_show_options()
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Option not saved: %s" % error_string(err)
	hud_changed.emit()


func _show_options() -> void:
	_option_values[&"look_speed"].text = "x%.2f" % hud.look_speed
	_option_values[&"fov"].text = "%d%s" % [roundi(hud.fov), char(0xb0)]
	_option_values[&"render_scale"].text = "%d %%" % roundi(hud.render_scale * 100.0)
	_option_values[&"ui_scale"].text = "%d %%" % roundi(hud.ui_scale * 100.0)
	_option_values[&"volume"].text = "%d %%" % roundi(hud.volume * 100.0)
	_option_values[&"ambience_volume"].text = "%d %%" % roundi(hud.ambience_volume * 100.0)


func _on_debug_cheats(on: bool) -> void:
	hud.debug_cheats = on
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Debug setting not saved: %s" % error_string(err)
	_update_cheats_button()
	hud_changed.emit()


func _on_ride_hud(on: bool) -> void:
	hud.ride_hud = on
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Driving gauge setting not saved: %s" % error_string(err)
	hud_changed.emit()


func _on_ride_hud_fp(on: bool) -> void:
	hud.ride_hud_fp = on
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Driving gauge setting not saved: %s" % error_string(err)
	hud_changed.emit()


## The key help along the top on or off in play (main: the key_help_toggle key): saved at once and the HUD row's
## switch shows it, but no hud_changed: main reads key_help each frame, and its hud_changed applies every option again
## (that restarts a real-time turn, hides a shown cursor). Returns the new value.
func toggle_key_help() -> bool:
	var on := not hud.key_help
	key_help_check.set_pressed_no_signal(on)
	_save_key_help(on)
	return on


func _on_key_help(on: bool) -> void:
	_save_key_help(on)
	hud_changed.emit()


func _save_key_help(on: bool) -> void:
	hud.key_help = on
	var err := hud.save_file(hud_path)
	key_help_error = error_string(err) if err != OK else ""
	if err != OK:
		_status.text = "Key help setting not saved: %s" % key_help_error


func _on_weather_flash(on: bool) -> void:
	hud.weather_flash = on
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Bright flashes setting not saved: %s" % error_string(err)
	hud_changed.emit()


## A feed group's box: checked shows the group's messages in the feed (HudData.set_feed_hidden via main).
func _on_feed_group(on: bool, group: String) -> void:
	var hidden := PackedStringArray(hud.feed_hidden)
	if on:
		if hidden.has(group):
			hidden.remove_at(hidden.find(group))
	elif not hidden.has(group):
		hidden.append(group)
	hud.feed_hidden = HudSettings.feed_groups_from(hidden)
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Message filter not saved: %s" % error_string(err)
	hud_changed.emit()


## An eye tracking box (HudSettings.set_eye): saved; with the master switch off the others grey out (but GAZE_FREE).
func _on_eye(on: bool, id: String) -> void:
	if not hud.set_eye(id, on):
		return
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Eye tracking setting not saved: %s" % error_string(err)
	_show_eyes()
	hud_changed.emit()


func _on_real_time(on: bool) -> void:
	hud.real_time = on
	_save_clock()


func _on_auto_pause(on: bool) -> void:
	hud.auto_pause = on
	_save_clock()


## The Cheats page's auto-pause switch: the same setting as the Time row's, saved and shown there.
func _on_cheat_auto_pause(on: bool) -> void:
	if hud == null:
		return
	hud.auto_pause = on
	show_clock()
	_save_clock()


func _save_clock() -> void:
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Time setting not saved: %s" % error_string(err)
	hud_changed.emit()


## The time rows as the settings are now (the real-time key flips it outside the menu).
func show_clock() -> void:
	if hud != null and real_time_check != null:
		real_time_check.set_pressed_no_signal(hud.real_time)
		auto_pause_check.set_pressed_no_signal(hud.auto_pause)
		options.sync()


func _show_eyes() -> void:
	var master := hud.eye_switch("tracker")
	for id: String in eye_checks:
		(eye_checks[id] as CheckBox).disabled = not master and id != "tracker" and not id in HudSettings.GAZE_FREE
	options.sync()


func _on_mood_cues(on: bool) -> void:
	hud.mood_cues = on
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Mood tint setting not saved: %s" % error_string(err)
	hud_changed.emit()


func _on_hurt_cues(on: bool) -> void:
	hud.hurt_cues = on
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Hurt tint setting not saved: %s" % error_string(err)
	hud_changed.emit()


func _on_compass_opacity(v: float) -> void:
	hud.compass_opacity = HudSettings.clamp_opacity(v)
	_show_compass_value()
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Compass opacity not saved: %s" % error_string(err)
	hud_changed.emit()


func _on_use_hold(v: float) -> void:
	hud.use_hold_ms = clampi(roundi(v), HudSettings.USE_HOLD_MS.x, HudSettings.USE_HOLD_MS.y)
	_show_use_hold_value()
	var err := hud.save_file(hud_path)
	if err != OK:
		_status.text = "Hold time not saved: %s" % error_string(err)
	hud_changed.emit()


func _show_use_hold_value() -> void:
	_use_hold_value.text = "%.2f s" % (hud.use_hold_ms / 1000.0)


func _show_compass_value() -> void:
	_compass_value.text = "%d %%" % roundi(hud.compass_opacity * 100.0)


## Every Options row as the settings are now (another menu, a key or the headset may have changed one).
func _load_values() -> void:
	compass_slider.set_value_no_signal(hud.compass_opacity)
	_show_compass_value()
	look_slider.set_value_no_signal(hud.look_speed)
	invert_check.set_pressed_no_signal(hud.invert_y)
	main_pick.select(maxi(HudSettings.MAIN_HANDS.find(hud.main_hand), 0))
	drive_pick.select(maxi(HudSettings.DRIVE_VIEWS.find(hud.drive), 0))
	top_pick.select(maxi(HudSettings.TOP_UPS.find(hud.top_up), 0))
	recentre_check.set_pressed_no_signal(hud.recentre)
	cursor_check.set_pressed_no_signal(hud.cursor_toggle)
	use_hold_slider.set_value_no_signal(hud.use_hold_ms)
	_show_use_hold_value()
	drag_view_pick.select(1 if hud.drag_turns_view else 0)
	menu_pick.select(clampi(hud.context_menu, 0, HudSettings.MENU_NAMES.size() - 1))
	fov_slider.set_value_no_signal(hud.fov)
	scale_slider.set_value_no_signal(hud.render_scale)
	ui_slider.set_value_no_signal(hud.ui_scale)
	weather_pick.select(clampi(hud.weather_quality, 0, WeatherView.QUALITY_NAMES.size() - 1))
	volume_slider.set_value_no_signal(hud.volume)
	ambience_slider.set_value_no_signal(hud.ambience_volume)
	fullscreen_check.set_pressed_no_signal(hud.fullscreen)
	vsync_check.set_pressed_no_signal(hud.vsync)
	debug_check.set_pressed_no_signal(hud.debug_cheats)
	for b: Array in [[mood_check, hud.mood_cues], [hurt_check, hud.hurt_cues], [flash_check, hud.weather_flash],
			[key_help_check, hud.key_help], [ride_check, hud.ride_hud], [ride_fp_check, hud.ride_hud_fp],
			[real_time_check, hud.real_time], [auto_pause_check, hud.auto_pause]]:
		(b[0] as CheckBox).set_pressed_no_signal(b[1])
	for g: String in feed_checks:
		(feed_checks[g] as CheckBox).set_pressed_no_signal(not hud.feed_hidden.has(g))
	for id: String in eye_checks:
		(eye_checks[id] as CheckBox).set_pressed_no_signal(hud.eye_switch(id))
	_show_eyes()
	_show_options()
