class_name VrOptions
extends RefCounted
## The headset's own settings (VrSettings) as the "VR" section of the game menu's Options page (lead-ui's OptionsList),
## so they are set in one place: from the flat screen, or in the headset (its menu's Options row shows the same page
## on the panel). One row per VrSettings.ROWS setting, in that order and with VrSettings' own names and words; the
## saved keys and values stay VrSettings' (user://vr.json).
## - With the rig (VR on) a change applies at once, as the headset menu's would, and is saved (VrRig.set_setting).
## - Without it the change is saved to the file for the next VR start (the --vr-* options still win then).
## - "Calibrate height" reads the head: headset only, greyed out without one.
## The headset menu keeps its rows too; refresh() reads the values again (KeyMenu, when the page opens).

const SECTION := "VR"
const CALIBRATE := "calibrate"
const SLIDER_W := 110.0
const TIPS := {
	"move": "Smooth: the stick walks. Teleport: aim with the stick, let go to jump.",
	"move_dir": "Which way the stick walks: where you look, or where the hand points.",
	"speed": "How fast smooth walking goes.",
	"turn": "Snap: turn in steps. Smooth: turn steadily. Off: turn your body only.",
	"snap_deg": "How far one snap turn goes.",
	"turn_speed": "How fast smooth turning goes.",
	"vignette": "Darkens the view's edges while you move, against motion sickness.",
	"blink": "A short fade on teleports and level changes.",
	"swap_sticks": "Walk with the right stick and turn with the left.",
	"main_hand": "The hand that wields, points and teleports (left-handed: left).",
	"grip": "Hold: carry while the grip is held. Toggle: one press takes, the next lets go.",
	"layout": "The controllers' buttons: from the runtime, or sticks, or trackpads.",
	"hands": "Finger tracking when the headset has it, fingers from buttons, or simple boxes.",
	"compass": "Where the compass shows: the off-hand wrist, a belt ring, both or none.",
	"wrist_hud": "The HUD inside the off forearm (turn it to you).",
	"mood_cues": "A soft edge tint when the mood is low or high.",
	"panel_text": "The size of everything on the menu and prompt panel.",
	"height": "Added to your head's height (seated play: raise it).",
	CALIBRATE: "Stand up straight in the headset: your eye height now counts as standing. Headset only.",
}

var list: OptionsList
## The rig (VR on): its settings are shown and changed live. Null: the file's.
var rig: VrRig:
	set(r):
		rig = r
		refresh()
## Without a rig: the file read and written (tests use their own).
var path := VrSettings.FILE
var controls := {}        # setting key (and CALIBRATE) -> its control
var _shown := {}          # number key -> the Label beside its slider
var _file := {}           # the file's settings, used without a rig


## Adds the VR section's rows to `l` (lead-ui's Options list), from the file at `file`.
func _init(l: OptionsList, file := VrSettings.FILE) -> void:
	list = l
	path = file
	_file = VrSettings.load_file(path)
	if list == null:
		return
	for r: Array in VrSettings.ROWS:
		var key: String = r[0]
		if VrSettings.DEFAULTS.has(key):
			_add(key, r[1])
		elif key == CALIBRATE:
			var b := Button.new()
			b.pressed.connect(_calibrate)
			list.add_row(SECTION, "%s (headset)" % r[1], TIPS[CALIBRATE], b)
			controls[key] = b
	refresh()


## The settings shown: the rig's, else the file's.
func settings() -> Dictionary:
	return rig.settings if is_instance_valid(rig) else _file


## Setting `key` to `v` (cleaned by VrSettings; a bad one changes nothing, false): with the rig it applies at once and
## is saved; without, it is saved to the file. The row shows the cleaned value.
func set_value(key: String, v: Variant) -> bool:
	var c: Variant = VrSettings.clean(key, v)
	if c == null or not VrSettings.DEFAULTS.has(key):
		_show(key)
		return false
	if is_instance_valid(rig):
		if not rig.set_setting(key, c):
			_show(key)   # the row goes back to what the rig has
			return false
	else:
		_file = _file.merged({key: c}, true)
		if not VrSettings.save_file(_file, path):
			push_warning("VR settings: couldn't save " + path)
	_show(key)
	return true


## Every row as the settings are now (the headset menu, a --vr-* option or the file may have changed them), without
## their change signals.
func refresh() -> void:
	if not is_instance_valid(rig):
		_file = VrSettings.load_file(path)
	for key: String in controls:
		_show(key)
	if list != null:
		list.sync()


func _add(key: String, title: String) -> void:
	var spec: Array = VrSettings.SPEC[key]
	var tip: String = TIPS.get(key, "")
	if spec.is_empty():   # on / off
		var c := CheckBox.new()
		list.add_row(SECTION, title, tip, c)
		c.toggled.connect(func(on: bool) -> void: set_value(key, on))
		controls[key] = c
	elif spec[0] is String:   # words
		var ob := OptionButton.new()
		ob.clip_text = true
		ob.fit_to_longest_item = false
		for w: String in spec:
			ob.add_item(VrSettings.label(key, w))
		list.add_row(SECTION, title, tip, ob)
		ob.item_selected.connect(func(i: int) -> void: set_value(key, spec[i] if i >= 0 and i < spec.size() else null))
		controls[key] = ob
	else:   # a number: [min, max, step]
		var s := HSlider.new()
		s.min_value = spec[0]
		s.max_value = spec[1]
		s.step = spec[2]
		s.scrollable = false   # the wheel scrolls the page, not a slider passing under the pointer
		s.custom_minimum_size = Vector2(SLIDER_W, 0)
		var l := Label.new()
		list.add_row(SECTION, title, tip, s, l)
		s.value_changed.connect(func(v: float) -> void: set_value(key, v))
		controls[key] = s
		_shown[key] = l


## Row `key` shows the setting as it is now.
func _show(key: String) -> void:
	var c: Control = controls.get(key)
	if c == null:
		return
	if key == CALIBRATE:
		var b := c as Button
		b.disabled = not is_instance_valid(rig)
		b.text = "Set from your head" if not b.disabled else "Headset only"
		return
	var v: Variant = settings().get(key, VrSettings.DEFAULTS[key])
	var spec: Array = VrSettings.SPEC[key]
	if c is CheckBox:
		(c as CheckBox).set_pressed_no_signal(v == true)
	elif c is OptionButton:
		(c as OptionButton).select(maxi(spec.find(v), 0))   # select() sends no signal
	elif c is HSlider:
		(c as HSlider).set_value_no_signal(float(v) if v is float or v is int else float(VrSettings.DEFAULTS[key]))
		(_shown[key] as Label).text = VrSettings.label(key, v)


func _calibrate() -> void:
	if not is_instance_valid(rig):
		return
	rig.calibrate_height()
	if not rig.save_path.is_empty():
		VrSettings.save_file(rig.settings, rig.save_path)
	_show("height")
