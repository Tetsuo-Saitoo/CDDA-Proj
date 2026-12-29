class_name InputActions
extends RefCounted
## Stand-in for block E1's action map: every key the game itself reads is a named Godot action with default
## bindings, and the player can rebind them (KeyMenu, F1). Changed bindings live in `user://keys.json`; only
## actions that differ from the defaults are written, so new defaults still reach old files. The file is
## treated as hostile: size-capped, only known actions, at most MAX_SLOTS keys each, only key / mouse button /
## pad button / pad axis entries in a fixed text form. Keys are physical (the same place on any layout).
## Prompt keys (Enter, Esc, arrows in lists, 1-9 picks) and F1 itself stay fixed.

const DEADZONE := 0.3
const FILE := "user://keys.json"
const MAX_FILE_BYTES := 65536
const MAX_SLOTS := 4          # keys per action kept from the file
## The key file's version; older files are read with MOVED and ADDED applied.
const FILE_VERSION := 3
## Keys that left an action in an update: dropped from that action when an older key file is loaded, so a key
## saved there before doesn't now do two things (version 2: left click went from look_at to click).
const MOVED := {&"look_at": ["mouse:1"]}
## Actions added in an update -> the file version they came with. A key file older than that, which already puts
## one of their default keys on another action, keeps that key there: the new action goes without it (F1 binds it).
const ADDED := {&"key_help_toggle": 3}
const MENU_KEY := KEY_F1      # opens the key menu; fixed so it can't be lost
const MENU_PAD := JOY_BUTTON_START   # a pad's Esc (BackOut): backs out, then opens the key menu; can't be bound

## Every action: [name, group, label, default bindings]. A binding is the text form `event_text` reads:
## "W", "Shift+E", "Kp 8", "mouse:1" (left) / "mouse:2" (right), "pad:0", "axis:1-" / "axis:1+".
const ACTIONS := [
	[&"move_forward", "Move", "forward", ["W", "axis:1-"]],
	[&"move_back", "Move", "back", ["S", "axis:1+"]],
	[&"move_left", "Move", "left", ["A", "axis:0-"]],
	[&"move_right", "Move", "right", ["D", "axis:0+"]],
	[&"move_fast", "Move", "fast (outside view, mock)", ["Shift"]],
	[&"level_up", "Move", "level up / stairs up", ["BracketRight"]],
	[&"level_down", "Move", "level down / stairs down", ["BracketLeft"]],
	[&"step_forward", "Move", "step forward (live)", ["Up", "Kp 8"]],
	[&"step_back", "Move", "step back (live)", ["Down", "Kp 2"]],
	[&"step_left", "Move", "step left (live)", ["Left", "Kp 4"]],
	[&"step_right", "Move", "step right (live)", ["Right", "Kp 6"]],
	[&"step_forward_left", "Move", "step forward-left (live)", ["Kp 7"]],
	[&"step_forward_right", "Move", "step forward-right (live)", ["Kp 9"]],
	[&"step_back_left", "Move", "step back-left (live)", ["Kp 1"]],
	[&"step_back_right", "Move", "step back-right (live)", ["Kp 3"]],
	[&"wait", "Move", "wait a turn (live)", ["Kp 5", "Period"]],
	[&"cdda_wait", "Move", "wait longer: the game asks how long (live)", ["Shift+Period"]],
	[&"cdda_sleep", "Move", "sleep: the game asks first (live)", ["Shift+S"]],
	# CDDA's move modes; not Shift (Shift+ keys are CDDA actions, Shift alone the outside view's fast camera)
	[&"cdda_run", "Move", "run on / off (live; uses stamina)", ["CapsLock", "pad:7"]],
	[&"cdda_crouch", "Move", "crouch on / off (live)", ["B", "pad:8"]],
	[&"cheat_teleport", "Move", "cheat: teleport to the square under the crosshair, past creatures; with a look open (look at): to its marker (live, cheats allowed)", ["J"]],
	[&"look", "View", "hold: mouse look (first person and over the shoulder look all the time)", ["mouse:2"]],
	# CursorMode: Space is also fly_up, which only the outside view reads
	[&"cursor", "View", "first person: hold to show the mouse cursor (F1 > Options: or press to show / hide it)",
			["Space"]],
	[&"look_up", "View", "look up", ["axis:3-"]],
	[&"look_down", "View", "look down", ["axis:3+"]],
	[&"look_left", "View", "look left", ["axis:2-"]],
	[&"look_right", "View", "look right", ["axis:2+"]],
	[&"look_at", "View", "look at what you point at (again: close it)", ["L", "mouse:3"]],
	[&"view_toggle", "View", "next view (driving: first person / chase / top)", ["V"]],
	[&"fly_up", "View", "fly up (outside)", ["Space"]],   # not E / Q: take / use and CDDA's wield
	[&"fly_down", "View", "fly down (outside)", ["Ctrl"]],
	[&"cutaway_up", "View", "show a level more", ["PageUp"]],
	[&"cutaway_down", "View", "show a level less", ["PageDown"]],
	[&"roofs_toggle", "View", "roofs on / off", ["Y"]],
	# not F4: Alt+F4 closes the window, and Alt is held to lean
	[&"key_help_toggle", "View", "key help along the top on / off (F1 > Options > HUD > Key help)", ["F6"]],
	[&"frame_player", "View", "back to the player", ["Home"]],
	[&"map", "View", "the map: the land you have seen (again or Esc: close)", ["M"]],
	[&"reload", "View", "reload the snapshot (mock)", ["F9"]],
	[&"classic_view", "View", "CDDA's classic view of the map (debug overlay)", ["F3"]],
	[&"character", "View", "character screen: stats, body, needs, mood, skills, traits (again or Esc: close)", ["P"]],
	[&"gaze_click", "View", "eye tracking: in a menu, click what you look at", ["Alt+E"]],
	[&"lean_left", "View", "lean left (held: peek around a corner)", ["Alt+A"]],
	[&"lean_right", "View", "lean right (held: peek around a corner)", ["Alt+D"]],
	[&"zoom_look", "View", "eye tracking: held, zoom in where you look", ["N"]],
	[&"real_time_toggle", "Game", "real time on / off (flat screen; VR always runs in real time)", ["F2"]],
	[&"time_pause", "Game", "real time: pause, or go on (also after a hostile paused it)", ["Backspace"]],
	[&"save_game", "Act", "save the game (live)", ["F5"]],
	[&"hand_off", "Act", "strike with the left hand (the off hand, unless left-handed in Options)", ["1"]],
	[&"hand_main", "Act", "strike with the right hand (the main hand, unless left-handed in Options)", ["2"]],
	# HandButtons: the mouse buttons as hands in first person and over the shoulder; click and look keep them elsewhere
	[&"hand_left", "Act", "first person: the left hand: a weapon strikes a creature, an empty hand punches one or, held, grabs a door or carries an item, anything else is used (eaten, drunk, read, switched on; held, its list of uses), a tool or container with no use examines what you face (CDDA's own menu); never smashes; a gun in that hand: click fires, hold aims, let go fires", ["mouse:1"]],
	[&"hand_right", "Act", "first person: the right hand, as the left; a gun in that hand: click fires, hold aims, let go fires (both held: both guns aim)", ["mouse:2"]],
	[&"gun_mode_next", "Act", "aiming with a gun's button held: highlight its next fire mode", ["mouse:5"]],
	[&"gun_mode_prev", "Act", "aiming with a gun's button held: highlight its previous fire mode", ["mouse:4"]],
	[&"gun_mode_pick", "Act", "aiming with a gun's button held: switch to the highlighted fire mode", ["mouse:3"]],
	[&"use_held", "Act", "take the item you look at / use what you hold on what you face / examine it; hold it to pour a liquid you hold; an object's choices show as a wheel: point, let go to pick; with a gun wielded and a gunmod in the off hand: fit it", ["E", "pad:0"]],
	[&"click", "Act", "take the item you point at, like E; hold on a door or an item and drag; click stairs to take them; aiming: pick a target, again to fire", ["mouse:1"]],
	[&"carry_farther", "Act", "carrying an item: hold it farther away", ["mouse:4"]],
	[&"carry_closer", "Act", "carrying an item: hold it closer", ["mouse:5"]],
	[&"carry_turn_left", "Act", "carrying an item: turn it left", ["mouse:Shift+4"]],
	[&"carry_turn_right", "Act", "carrying an item: turn it right", ["mouse:Shift+5"]],
	[&"inspect", "Act", "look into a container / your backpack", ["Tab"]],
	[&"loot_tray", "Act", "lay out what is in the bag or big pile you point at on a tray; click one to take it (again or Esc: close)", ["K"]],
	[&"hold_off", "Act", "hold an item in your off hand (the one under the crosshair, else pick one)", ["H"]],
	[&"stow_off", "Act", "put away the off hand's item", ["Shift+H"]],
	[&"cdda_examine", "Act", "examine (pick a direction)", ["X"]],
	[&"cdda_pickup", "Act", "pick up", ["G"]],
	[&"cdda_inventory", "Act", "inventory", ["I"]],
	[&"cdda_open", "Act", "open", ["O"]],
	[&"cdda_close", "Act", "close", ["C"]],
	[&"cdda_wield", "Act", "wield", ["Q"]],
	[&"cdda_apply", "Act", "apply / use", ["U"]],
	[&"cdda_smash", "Act", "smash", ["Z"]],
	[&"cdda_throw", "Act", "throw", ["T"]],
	[&"cdda_fire", "Act", "fire; aiming: fire at the target", ["F"]],
	[&"cdda_reload", "Act", "reload the wielded gun", ["R"]],
	[&"aim_fire", "Act", "aiming: fire at the crosshair / target", ["pad:10"]],
	[&"cdda_eat", "Act", "eat / drink: what you hold, else a list", ["Shift+E"]],
	[&"cdda_wear", "Act", "wear", ["Shift+W"]],
	[&"cdda_take_off", "Act", "take off", ["Shift+T"]],
	[&"cdda_read", "Act", "read", ["Shift+R"]],
	[&"cdda_drop", "Act", "drop", ["Shift+D"]],
	[&"cdda_unload", "Act", "unload", ["Shift+U"]],
	[&"cdda_butcher", "Act", "butcher", ["Shift+B"]],
	[&"cdda_grab", "Act", "grab", ["Shift+G"]],
	[&"cdda_safemode", "Act", "safe mode on / off", ["Shift+1"]],
	[&"cdda_control_vehicle", "Act", "drive: take a vehicle's controls (driving: its menu)", ["Shift+6"]],
	[&"vehicle_work", "Act", "work on the vehicle next to you: its parts, repair, remove, mend, refill (again or Esc: close)", ["Shift+V"]],
	# G2 hotbar (ui/hotbar.gd): 1 and 2 are the hand strikes, so the slots start at 3
	[&"hotbar_1", "Hotbar", "slot 1: into the main hand (Tab view: put the selected item here)", ["3"]],
	[&"hotbar_2", "Hotbar", "slot 2", ["4"]],
	[&"hotbar_3", "Hotbar", "slot 3", ["5"]],
	[&"hotbar_4", "Hotbar", "slot 4", ["6"]],
	[&"hotbar_5", "Hotbar", "slot 5", ["7"]],
	[&"hotbar_6", "Hotbar", "slot 6", ["8"]],
	[&"hotbar_7", "Hotbar", "slot 7", ["9"]],
	[&"hotbar_8", "Hotbar", "slot 8", ["0"]],
]
## Live game: action -> CDDA main-loop action. CDDA then asks what it needs (which item, which way) through
## the usual prompts. Left out: CDDA's own screens (map, crafting, character sheet, look around), which the
## client can't draw yet.
const CDDA := {
	&"cdda_examine": "examine", &"cdda_pickup": "pickup", &"cdda_inventory": "inventory", &"cdda_open": "open",
	&"cdda_close": "close", &"cdda_wield": "wield", &"cdda_apply": "apply", &"cdda_smash": "smash",
	&"cdda_throw": "throw", &"cdda_fire": "fire", &"cdda_reload": "reload_weapon", &"cdda_eat": "eat", &"cdda_wear": "wear",
	&"cdda_take_off": "take_off", &"cdda_read": "read", &"cdda_drop": "drop", &"cdda_unload": "unload",
	&"cdda_butcher": "butcher", &"cdda_grab": "grab", &"cdda_safemode": "safemode",
	&"cdda_control_vehicle": "control_vehicle",
	&"cdda_run": "toggle_run", &"cdda_crouch": "toggle_crouch", &"cdda_wait": "wait", &"cdda_sleep": "sleep",
}
## Live steps: action -> (right, forward) relative to where you look.
const STEPS := {
	&"step_forward": Vector2(0, 1), &"step_back": Vector2(0, -1), &"step_left": Vector2(-1, 0),
	&"step_right": Vector2(1, 0), &"step_forward_left": Vector2(-1, 1), &"step_forward_right": Vector2(1, 1),
	&"step_back_left": Vector2(-1, -1), &"step_back_right": Vector2(1, -1),
}
const _MODS := ["Shift+", "Ctrl+", "Alt+", "Meta+"]


static func names() -> Array[StringName]:
	var out: Array[StringName] = []
	for a: Array in ACTIONS:
		out.append(a[0])
	return out


static func info(action: StringName) -> Array:
	for a: Array in ACTIONS:
		if a[0] == action:
			return a
	return []


static func defaults(action: StringName) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	var a := info(action)
	for t: String in (a[3] if not a.is_empty() else []):
		var e := parse_event(t)
		if e != null:
			out.append(e)
	return out


## Adds missing actions with their defaults (bindings already there win, e.g. from project.godot), then
## applies `user://keys.json` unless `load_file` is false (tests). Returns problems found in the file.
static func ensure(load_file := true) -> PackedStringArray:
	for a in names():
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a, DEADZONE)
		for e in defaults(a):
			InputMap.action_add_event(a, e)
	return load_bindings(FILE) if load_file else PackedStringArray()


## True when `event` is a fresh press of `action` with exactly its modifiers (Shift+E isn't E).
static func pressed(event: InputEvent, action: StringName) -> bool:
	return InputMap.has_action(action) and event.is_action_pressed(action, false, true)


## Keyboard and mouse bindings of an action (pad ones: pad_slots).
static func slots(action: StringName) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			if e is InputEventKey or e is InputEventMouseButton:
				out.append(e)
	return out


## First key of an action as short text for the HUD ("-" when unbound).
## The last input came from a pad (note_device): prompts name its buttons (prompt_of).
static var pad_last := false


## Keeps pad_last: a pad button or a stick past DEADZONE sets it, a key, a mouse button or a real mouse move clears it.
static func note_device(e: InputEvent) -> void:
	if e is InputEventJoypadButton and e.is_pressed():
		pad_last = true
	elif e is InputEventJoypadMotion and absf((e as InputEventJoypadMotion).axis_value) >= DEADZONE:
		pad_last = true
	elif (e is InputEventKey or e is InputEventMouseButton) and e.is_pressed():
		pad_last = false
	elif e is InputEventMouseMotion and (e as InputEventMouseMotion).relative.length() > 2.0:
		pad_last = false


## The key a prompt names for `action`: its first pad binding's button ("A") when the pad was used last and it
## has one, else key_of.
static func prompt_of(action: StringName) -> String:
	if pad_last:
		var p := pad_slots(action)
		if not p.is_empty():
			return event_label(p[0]).trim_prefix("Pad ")
	return key_of(action)


static func key_of(action: StringName) -> String:
	var s := slots(action)
	return event_label(s[0]) if not s.is_empty() else "-"


## Replaces the keyboard/mouse bindings of an action (pad bindings stay).
static func set_slots(action: StringName, events: Array[InputEvent]) -> void:
	if not InputMap.has_action(action):
		return
	for e in slots(action):
		InputMap.action_erase_event(action, e)
	for e in events.slice(0, MAX_SLOTS):
		InputMap.action_add_event(action, e)


## How far a stick or trigger must be pushed for the key menu to take it as a binding.
const PAD_PUSH := 0.6


static func is_pad(e: InputEvent) -> bool:
	return e is InputEventJoypadButton or e is InputEventJoypadMotion


## Pad bindings of an action: buttons and stick / trigger directions (the key menu's Pad column).
static func pad_slots(action: StringName) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			if is_pad(e):
				out.append(e)
	return out


## Replaces the pad bindings of an action (keyboard and mouse stay).
static func set_pad_slots(action: StringName, events: Array[InputEvent]) -> void:
	if not InputMap.has_action(action):
		return
	for e in pad_slots(action):
		InputMap.action_erase_event(action, e)
	for e in events.slice(0, MAX_SLOTS):
		if is_pad(e):
			InputMap.action_add_event(action, e)


## A captured pad press as a binding (the same form keys.json reads back): a button going down, or a stick /
## trigger pushed past PAD_PUSH one way. null for anything else (releases, small or NaN motion).
static func pad_binding_from(e: InputEvent) -> InputEvent:
	if e is InputEventJoypadButton:
		var b := e as InputEventJoypadButton
		return parse_event("pad:%d" % b.button_index) if b.pressed else null
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		if not absf(m.axis_value) >= PAD_PUSH:   # also refuses NaN
			return null
		return parse_event("axis:%d%s" % [m.axis, "-" if m.axis_value < 0.0 else "+"])
	return null


## Other actions bound to exactly this event.
static func users_of(event: InputEvent, except: StringName = &"") -> Array[StringName]:
	var out: Array[StringName] = []
	var t := event_text(event)
	for a in names():
		if a == except or not InputMap.has_action(a):
			continue
		for e in InputMap.action_get_events(a):
			if event_text(e) == t:
				out.append(a)
				break
	return out


static func reset_all() -> void:
	for a in names():
		if InputMap.has_action(a):
			InputMap.action_erase_events(a)
		else:
			InputMap.add_action(a, DEADZONE)
		for e in defaults(a):
			InputMap.action_add_event(a, e)


## Text form of a binding, "" for kinds this map doesn't keep.
static func event_text(e: InputEvent) -> String:
	if e is InputEventKey:
		var k := e as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		if code == KEY_NONE:
			return ""
		return _mods_text(k) + OS.get_keycode_string(code)
	if e is InputEventMouseButton:
		return "mouse:" + _mods_text(e) + str((e as InputEventMouseButton).button_index)
	if e is InputEventJoypadButton:
		return "pad:%d" % (e as InputEventJoypadButton).button_index
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		return "axis:%d%s" % [m.axis, "-" if m.axis_value < 0.0 else "+"]
	return ""


## Binding from its text form, or null for anything malformed or out of range.
static func parse_event(t: String) -> InputEvent:
	if t.is_empty() or t.length() > 40:
		return null
	if t.begins_with("pad:"):
		var n := t.substr(4)
		if not n.is_valid_int() or n.to_int() < 0 or n.to_int() >= JOY_BUTTON_SDL_MAX:
			return null
		var b := InputEventJoypadButton.new()
		b.button_index = n.to_int() as JoyButton
		return b
	if t.begins_with("axis:"):
		var s := t.substr(5)
		var n := s.left(-1)
		if (s.length() < 2 or not s[-1] in ["-", "+"] or not n.is_valid_int() or n.to_int() < 0
				or n.to_int() >= JOY_AXIS_SDL_MAX):
			return null
		var m := InputEventJoypadMotion.new()
		m.axis = n.to_int() as JoyAxis
		m.axis_value = -1.0 if s[-1] == "-" else 1.0
		return m
	var mouse := t.begins_with("mouse:")
	var rest := t.substr(6) if mouse else t
	var mods := [false, false, false, false]
	var found := true
	while found:
		found = false
		for i in _MODS.size():
			if rest.begins_with(_MODS[i]) and rest.length() > _MODS[i].length():
				mods[i] = true
				rest = rest.substr(_MODS[i].length())
				found = true
	var e: InputEventWithModifiers
	if mouse:
		if not rest.is_valid_int() or rest.to_int() < 1 or rest.to_int() > 9:
			return null
		var mb := InputEventMouseButton.new()
		mb.button_index = rest.to_int() as MouseButton
		e = mb
	else:
		var code := OS.find_keycode_from_string(rest)
		if code == KEY_NONE or OS.get_keycode_string(code) != rest:
			return null
		var k := InputEventKey.new()
		k.physical_keycode = code
		e = k
	e.shift_pressed = mods[0]
	e.ctrl_pressed = mods[1]
	e.alt_pressed = mods[2]
	e.meta_pressed = mods[3]
	return e


## Short label for the menu and HUD: "W", "Shift+E", "LMB", "RMB", "Mouse 4", "Pad A", "Pad R1", "L stick up".
static func event_label(e: InputEvent) -> String:
	var t := event_text(e)
	if e is InputEventMouseButton:
		var names := {1: "LMB", 2: "RMB", 3: "MMB", 4: "Wheel up", 5: "Wheel down"}
		var b := (e as InputEventMouseButton).button_index as int
		return _mods_text(e) + str(names.get(b, "Mouse %d" % b))
	if e is InputEventJoypadButton:
		var pad := ["A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "L1", "R1", "D-pad up", "D-pad down",
				"D-pad left", "D-pad right"]
		var i := (e as InputEventJoypadButton).button_index as int
		if i < 0 or i >= pad.size():
			return "Pad %d" % i
		return "Pad " + pad[i]
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		var neg := m.axis_value < 0.0
		var axes := ["L stick " + ("left" if neg else "right"), "L stick " + ("up" if neg else "down"),
				"R stick " + ("left" if neg else "right"), "R stick " + ("up" if neg else "down"), "L2", "R2"]
		var a := m.axis as int
		if a < 0 or a >= axes.size():
			return "Axis %d%s" % [a, "-" if neg else "+"]
		return axes[a] + (" -" if a >= 4 and neg else "")   # triggers rest at 0 and push +
	return t


## A captured press as a binding: physical key with its modifiers (a modifier key alone has none), or a
## mouse button with its modifiers. null for anything else.
static func binding_from(e: InputEvent) -> InputEvent:
	if e is InputEventKey:
		var k := e as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		if code == KEY_NONE:
			return null
		var out := InputEventKey.new()
		out.physical_keycode = code
		if not code in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
			out.shift_pressed = k.shift_pressed
			out.ctrl_pressed = k.ctrl_pressed
			out.alt_pressed = k.alt_pressed
			out.meta_pressed = k.meta_pressed
		return out
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index < 1 or mb.button_index > 9:
			return null
		var out := InputEventMouseButton.new()
		out.button_index = mb.button_index
		out.shift_pressed = mb.shift_pressed
		out.ctrl_pressed = mb.ctrl_pressed
		out.alt_pressed = mb.alt_pressed
		out.meta_pressed = mb.meta_pressed
		return out
	return null


## Writes the actions that differ from their defaults. Returns "" or an error.
static func save_bindings(path := FILE) -> String:
	path = UserFiles.at(path)   # a test run's own folder
	var changed := {}
	for a in names():
		var now := _texts(InputMap.action_get_events(a) if InputMap.has_action(a) else [])
		if now != _texts(defaults(a)):
			changed[String(a)] = now
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "can't write %s (%s)" % [path, error_string(FileAccess.get_open_error())]
	f.store_string(JSON.stringify({"version": FILE_VERSION, "actions": changed}, "\t"))
	return ""


## Applies a bindings file; a missing file is fine. Returns what was wrong with it (entries skipped).
static func load_bindings(path := FILE) -> PackedStringArray:
	path = UserFiles.at(path)
	var bad := PackedStringArray()
	if not FileAccess.file_exists(path):
		return bad
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		bad.append("can't read %s" % path)
		return bad
	if f.get_length() > MAX_FILE_BYTES:
		bad.append("%s is over %d bytes, ignored" % [path, MAX_FILE_BYTES])
		return bad
	var json := JSON.new()   # parse() doesn't print errors the way JSON.parse_string does
	var d: Variant = json.data if json.parse(f.get_as_text()) == OK else null
	if not d is Dictionary or not (d as Dictionary).get("actions") is Dictionary:
		bad.append("%s isn't a key file, ignored" % path)
		return bad
	var acts: Dictionary = d["actions"]
	var v: Variant = (d as Dictionary).get("version", 1)
	var ver: float = v if (v is float or v is int) and not is_nan(v) else 1.0
	var old := ver < 2
	for key: Variant in acts:
		var a := StringName(str(key))
		if not key is String or info(a).is_empty():
			bad.append("unknown action %s" % str(key).left(40))
			continue
		if not acts[key] is Array:
			bad.append("%s: not a list" % a)
			continue
		var events: Array[InputEvent] = []
		var moved := 0
		for t: Variant in acts[key]:
			var e := parse_event(t) if t is String else null
			if e == null:
				bad.append("%s: bad key %s" % [a, str(t).left(40)])
			elif old and (MOVED.get(a, []) as Array).has(event_text(e)):
				moved += 1   # that key does something else now
			elif events.size() < MAX_SLOTS * 2 and not _texts(events).has(event_text(e)):
				events.append(e)
		if events.is_empty() and moved > 0:
			continue   # only moved keys were saved for it: it keeps its defaults
		InputMap.action_erase_events(a)
		for e in events:
			InputMap.action_add_event(a, e)
		if bad.size() > 20:
			bad.append("too many problems, stopped")
			break
	for a: StringName in ADDED:
		if ver < ADDED[a] and not acts.has(String(a)) and InputMap.has_action(a):
			for e in InputMap.action_get_events(a):
				if not users_of(e, a).is_empty():
					InputMap.action_erase_event(a, e)   # the older file put that key on something else
	return bad


static func _texts(events: Array) -> Array[String]:
	var out: Array[String] = []
	for e: InputEvent in events:
		var t := event_text(e)
		if t != "":
			out.append(t)
	return out


static func _mods_text(e: InputEventWithModifiers) -> String:
	return (("Shift+" if e.shift_pressed else "") + ("Ctrl+" if e.ctrl_pressed else "")
			+ ("Alt+" if e.alt_pressed else "") + ("Meta+" if e.meta_pressed else ""))
