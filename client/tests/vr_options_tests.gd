extends RefCounted
## The headset's settings on the game menu's Options page (VrOptions: the "VR" section of lead-ui's OptionsList).
## A row per VrSettings setting, in its order and with its names. Without a rig the file's values show (bad ones as
## the defaults) and a change through the list (keys, pad, VR stick: OptionsList.change) is saved to the file with
## VrSettings' own keys. With the rig a change applies at once (the height moves the origin) and is saved, and the
## page shows what the headset menu changed. "Calibrate height" only with a headset.

const TestDir := preload("res://tests/test_dir.gd")

var _check: Callable


func run(root: Node, check: Callable) -> void:
	_check = check
	print("vr options")
	_test_flat()
	_test_rig(root)
	_test_menu(root)


## Picks the row of setting `key` (OptionsList.change acts on the picked row).
static func _pick(o: VrOptions, key: String) -> void:
	o.list.pick(o.list.row_of(o.controls[key]))


static func _sorted(a: Array) -> Array:
	var out := a.duplicate()
	out.sort()
	return out


func _test_flat() -> void:
	var file := TestDir.path("vr_options_flat.json")
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_string(JSON.stringify({"turn": "smooth", "speed": 99, "vignette": "loud", "blink": false}))
	f.close()
	var list := OptionsList.new()
	var o := VrOptions.new(list, file)
	var want: Array[Control] = []
	var named := true
	for r: Array in VrSettings.ROWS:
		var k: String = r[0]
		if VrSettings.DEFAULTS.has(k) or k == VrOptions.CALIBRATE:
			want.append(list.row_of(o.controls[k]))
			named = named and list.name_of(o.controls[k]).begins_with(r[1]) and list.section_of(o.controls[k]) == "VR"
	var rows: bool = list.rows() == want and want.size() == VrSettings.DEFAULTS.size() + 1 and named \
			and list.sections() == PackedStringArray(["VR"])
	var shown: bool = list.value_text(o.controls["turn"]) == VrSettings.label("turn", "smooth") \
			and list.value_text(o.controls["speed"]) == "5.0 m/s" and list.value_text(o.controls["vignette"]) == "60 %" \
			and list.value_text(o.controls["blink"]) == "Off"
	var calib: Button = o.controls[VrOptions.CALIBRATE]
	var headset_only: bool = calib.disabled and list.value_text(calib) == "Headset only" \
			and list.name_of(calib).ends_with("(headset)")
	_pick(o, "turn")
	list.change(1)   # smooth -> off
	_pick(o, "speed")
	list.change(-1)   # 5.0 -> 4.5
	_pick(o, "blink")
	list.change(1)   # off -> on
	_pick(o, "main_hand")
	list.change(1, true)   # a held stick's repeat: a choice changes once per press, so not here
	list.pick(list.row_of(calib))
	list.change(1)   # greyed out: nothing
	var saved := VrSettings.load_file(file)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	var changed: bool = saved["turn"] == "off" and is_equal_approx(saved["speed"], 4.5) and saved["blink"] == true \
			and saved["main_hand"] == "right" and data is Dictionary \
			and _sorted((data as Dictionary).keys()) == _sorted(VrSettings.DEFAULTS.keys())
	var bad: bool = not o.set_value("turn", "sideways") and not o.set_value("nope", 1) \
			and VrSettings.load_file(file)["turn"] == "off" and list.value_text(o.controls["turn"]) == "off"
	list.free()
	_check.call(rows and shown and headset_only and changed and bad,
			"vr options: a VR section with every headset setting in the menu's order; the file's values (bad ones: defaults); a change by the keys is saved with VrSettings' keys; Calibrate height is headset only (%s)"
			% [[rows, shown, headset_only, changed, bad]])


func _test_rig(root: Node) -> void:
	var world := WorldView.new()
	var rig := VrRig.new(world, VrSettings.DEFAULTS.duplicate())
	root.add_child(rig)
	rig.save_path = TestDir.path("vr_options_rig.json")
	var list := OptionsList.new()
	var o := VrOptions.new(list, TestDir.path("vr_options_unused.json"))
	o.rig = rig
	rig.settings["snap_deg"] = 30.0   # the headset menu changed it meanwhile
	o.refresh()
	var follows: bool = list.value_text(o.controls["snap_deg"]) == "30 deg"
	var fy := rig.floor_y()
	_pick(o, "height")
	list.change(1)   # +0.05 m, at once
	var live: bool = is_equal_approx(rig.settings["height"], 0.05) and is_equal_approx(rig.global_position.y, fy + 0.05) \
			and is_equal_approx(VrSettings.load_file(rig.save_path)["height"], 0.05) \
			and list.value_text(o.controls["height"]) == "+0.05 m"
	_pick(o, "move")
	list.change(1)   # smooth -> teleport, the rig's own setting
	var moved: bool = rig.settings["move"] == "teleport" and VrSettings.load_file(rig.save_path)["move"] == "teleport" \
			and not FileAccess.file_exists(UserFiles.at(o.path))
	var calib: Button = o.controls[VrOptions.CALIBRATE]
	rig.camera.position.y = FirstPersonCamera.EYE_H - 0.4   # seated: 0.4 m under standing eye height
	list.pick(list.row_of(calib))
	list.change(1)
	var calibrated: bool = not calib.disabled and is_equal_approx(rig.settings["height"], 0.4) \
			and list.value_text(o.controls["height"]) == "+0.40 m"
	list.free()
	rig.free()
	world.free()
	_check.call(follows and live and moved and calibrated,
			"vr options: with the rig the page shows the headset menu's changes; a change applies at once (the height moves the origin) and is saved; Calibrate height works with a headset (%s)"
			% [[follows, live, moved, calibrated]])


## As main.gd wires it: the VR rows sit in KeyMenu's own "VR" section, after Eye tracking and before Debug, and the
## menu's opening (options_opening) shows what the file says now (the headset menu saved it meanwhile).
func _test_menu(root: Node) -> void:
	var file := TestDir.path("vr_options_menu.json")
	VrSettings.save_file(VrSettings.DEFAULTS, file)
	var m := KeyMenu.new()
	m.save_path = TestDir.path("vr_options_keys.json")
	m.add_hud_settings(HudSettings.new(), TestDir.path("vr_options_hud.cfg"))
	var o := VrOptions.new(m.options, file)
	m.options_opening.connect(o.refresh)
	root.add_child(m)
	var secs := m.options.sections()
	var placed: bool = secs.find("VR") == secs.find("Eye tracking") + 1 and secs.find("Debug") == secs.find("VR") + 1
	var all := m.options.rows()
	var first := all.find(m.options.row_of(o.controls["move"]))
	var ordered: bool = first > all.find(m.options.row_of(m.eye_checks.values()[-1])) \
			and all.find(m.options.row_of(o.controls[VrOptions.CALIBRATE])) < all.find(m.options.row_of(m.debug_check))
	VrSettings.save_file(VrSettings.DEFAULTS.merged({"turn": "off", "vignette": 0.0}, true), file)
	m.open()
	var reread: bool = m.options.value_text(o.controls["turn"]) == "off" \
			and m.options.value_text(o.controls["vignette"]) == "off"
	m.free()
	_check.call(placed and ordered and reread,
			"vr options: in the game menu the VR section sits between Eye tracking and Debug, and opening the menu shows the file's values now (%s)"
			% [[placed, ordered, reread]])
