extends SceneTree
## Render check: draws the mock town on the real renderer in several weathers and saves each view as a PNG, so a
## shader that doesn't compile or a look that is plainly wrong shows before a player sees it. Headless can't do
## this, so it is not part of run_tests.gd: it opens a small window, takes its pictures and closes itself (~40 s).
## From the repo root:
##   godot --path client --resolution 960x540 --quit-after 6000 --script res://tests/render_check.gd -- --out=<folder>
## (--quit-after is only a safety net; --out defaults to user://render_check; --only=<text> takes just the views
## whose name has that text). Exit code 0 = every picture saved and no error logged (shader errors included);
## then look at the pictures. Add a view to SHOTS to check more.

const Main := preload("res://scripts/main.gd")
const ErrorCatch := preload("res://tests/error_catch.gd")

# CDDA's weather values: env fields over the mock's own.
const CLEAR := {"precip": 0, "precip_kind": 0, "sight_penalty": 1.0, "light_modifier": 0, "sun_multiplier": 1.0}
const CLOUDY := {"precip": 0, "precip_kind": 0, "sight_penalty": 1.0, "light_modifier": -20, "sun_multiplier": 0.3}
const FOG := {"precip": 0, "precip_kind": 0, "sight_penalty": 1.7, "light_modifier": -40, "sun_multiplier": 0.3}
const RAIN := {"precip": 3, "precip_kind": 1, "sight_penalty": 1.1, "light_modifier": -30, "sun_multiplier": 0.03,
		"wind_speed": 6.0, "wind_dir_deg": 270.0}
const SNOW := {"precip": 3, "precip_kind": 2, "sight_penalty": 1.3, "light_modifier": -20, "sun_multiplier": 0.15,
		"wind_speed": 2.0, "wind_dir_deg": 270.0}
const STORM := {"precip": 3, "precip_kind": 1, "sight_penalty": 1.25, "light_modifier": -45, "sun_multiplier": 0.01,
		"weather_sound": 4, "wind_speed": 8.0, "wind_dir_deg": 270.0}

## What the player holds lit (hold): main / off itype ids and player.held_lights.
const TORCH := {"main": "flashlight_on", "lights": [[0, 300, 0]]}
const TORCH_OFF := {"main": "flashlight", "lights": []}
const TORCH_FLARE := {"main": "flashlight_on", "off": "handflare_lit", "lights": [[0, 300, 0], [1, 240, 1]]}

## name, env, and optionally: view (first / shoulder / top / outside), yaw and pitch in degrees (first person:
## 0 looks north, 90 west), night, move (squares from the mock's player), roof (the player counts as sheltered),
## settle (seconds before the picture), flash (a lightning event, pictured at once and again after it), lamp (a
## light source on the player's square: CDDA's light falls off around it), turn (game seconds after the mock's turn:
## snow lies and the ground gets wet over game time; a shot back at the mock's turn starts afresh), gaze (the eye
## tracking effects forced on, WorldLighting.set_gaze: boost, glare about the view's centre, blob [yaw, pitch off the
## centre in degrees, strength]), zoom (the top view's distance, metres), hold (lit lights in the hands: _hold).
const SHOTS := [
	{"name": "clear", "env": CLEAR, "yaw": 45.0},
	{"name": "cloudy", "env": CLOUDY, "yaw": 45.0},
	{"name": "fog", "env": FOG, "yaw": 45.0},
	{"name": "fog_hands_down", "env": FOG, "yaw": 45.0, "pitch": -50.0},
	{"name": "rain_wind", "env": RAIN, "yaw": 45.0},
	{"name": "rain_wind_south", "env": RAIN, "yaw": 180.0},
	{"name": "snow", "env": SNOW, "yaw": 45.0, "settle": 5.0},
	{"name": "storm_night", "env": STORM, "yaw": 45.0, "night": true, "flash": true},
	{"name": "clear_under_roof", "env": CLEAR, "yaw": -90.0, "pitch": 20.0, "move": Vector3i(-8, -6, 0), "roof": true},
	{"name": "rain_under_roof", "env": RAIN, "yaw": -90.0, "move": Vector3i(-8, -6, 0), "roof": true},
	{"name": "rain_under_roof_up", "env": RAIN, "yaw": -90.0, "pitch": 40.0, "move": Vector3i(-8, -6, 0), "roof": true},
	{"name": "rain_shoulder", "env": RAIN, "view": "shoulder", "yaw": 45.0},
	{"name": "rain_top", "env": RAIN, "view": "top"},
	# Looking up into the rain: drops coming at you, not falling sticks; from afar (zoomed-out top view, the outside
	# view): the rain reaches past the drops around the player and fades out, no edge.
	{"name": "rain_look_up", "env": RAIN, "yaw": 45.0, "pitch": 70.0},
	{"name": "rain_top_far", "env": RAIN, "view": "top", "zoom": 40.0, "settle": 3.0},
	{"name": "rain_outside", "env": RAIN, "view": "outside", "settle": 3.0},
	{"name": "snow_top_far", "env": SNOW, "view": "top", "zoom": 40.0, "settle": 6.0},
	{"name": "fog_top", "env": FOG, "view": "top"},
	{"name": "clear_again", "env": CLEAR, "yaw": 45.0},
	# The mock's coupe (C5): one rounded body with glass, wheels on its sides, seen from the south and from above.
	{"name": "car_side", "env": CLEAR, "yaw": 0.0, "pitch": -12.0, "move": Vector3i(-13, 20, 0)},
	{"name": "car_top", "env": CLEAR, "view": "top", "move": Vector3i(-13, 14, 0)},
	# Driving the coupe: the chase camera behind and above it, then the coupe turned 30 degrees (one rigid model,
	# the chase turned after it), and the turned coupe from above.
	{"name": "drive_chase", "env": CLEAR, "view": "chase", "move": Vector3i(-13, 14, 0), "drive": COUPE},
	{"name": "drive_chase_turned", "env": CLEAR, "view": "chase", "move": Vector3i(-13, 14, 0), "drive": COUPE,
		"face": 330.0, "settle": 3.0},
	{"name": "drive_top_turned", "env": CLEAR, "view": "top", "move": Vector3i(-13, 14, 0), "drive": COUPE,
		"face": 330.0, "settle": 2.5},
	{"name": "drive_top_north", "env": CLEAR, "view": "top", "move": Vector3i(-13, 14, 0), "drive": COUPE,
		"face": 330.0, "top_up": "north", "settle": 2.5},
	# The coupe at 45 degrees: yellow marks on CDDA's real squares the rigid model doesn't line up with, seen on foot,
	# from the chase camera, and not at all from the driver's seat.
	{"name": "car_marks_45", "env": CLEAR, "yaw": 0.0, "pitch": -22.0, "move": Vector3i(-13, 20, 0), "face": 45.0},
	{"name": "drive_chase_45", "env": CLEAR, "view": "chase", "move": Vector3i(-13, 14, 0), "drive": COUPE,
		"face": 45.0, "settle": 3.0},
	{"name": "drive_first_45", "env": CLEAR, "move": Vector3i(-13, 14, 0), "drive": COUPE, "face": 45.0,
		"yaw": -45.0, "pitch": -15.0},
	{"name": "drive_top_45", "env": CLEAR, "view": "top", "move": Vector3i(-13, 14, 0), "drive": COUPE, "face": 45.0},
	# C5 interiors: the coupe's dash from the driver's seat, lit (day, night) and dark; its trunk lid opened
	{"name": "dash_day", "env": CLEAR, "move": Vector3i(-13, 14, 0), "drive": COUPE, "yaw": -90.0, "pitch": -24.0,
		"dash": DASH_READING},
	{"name": "dash_night", "env": CLEAR, "night": true, "move": Vector3i(-13, 14, 0), "drive": COUPE, "yaw": -90.0,
		"pitch": -24.0, "dash": DASH_READING},
	{"name": "dash_dark", "env": CLEAR, "move": Vector3i(-13, 14, 0), "drive": COUPE, "yaw": -90.0, "pitch": -24.0},
	{"name": "car_trunk_open", "env": CLEAR, "yaw": -40.0, "pitch": -22.0, "move": Vector3i(-18, 18, 0), "lids": true},
	# Snow lying on the open ground and roofs: in patches after 15 minutes of heavy snow, covered after an hour.
	{"name": "snow_patchy", "env": SNOW, "yaw": 45.0, "pitch": -25.0, "turn": 900},
	{"name": "snow_lying", "env": SNOW, "yaw": 45.0, "pitch": -25.0, "turn": 3600},
	{"name": "snow_lying_top", "env": SNOW, "view": "top", "turn": 3600},
	# Puddles on the open ground: none in the dry (back at the mock's turn: afresh), some after 7 minutes of heavy rain,
	# all full after 20.
	{"name": "puddles_dry", "env": CLEAR, "yaw": 45.0, "pitch": -25.0},
	{"name": "puddles_filling", "env": RAIN, "yaw": 45.0, "pitch": -25.0, "turn": 400},
	{"name": "puddles_full", "env": RAIN, "yaw": 45.0, "pitch": -25.0, "turn": 1200},
	{"name": "puddles_full_top", "env": RAIN, "view": "top", "turn": 1200},
	# A pond in the street south-east of the start (deep water in a ring of shallow): blue water, never mistaken for
	# ground, by day and in the rain (the ground wet and dark, the water not).
	{"name": "pond", "env": CLEAR, "yaw": -150.0, "pitch": -25.0, "pond": Vector3i(2, 3, 0)},
	{"name": "pond_top", "env": CLEAR, "view": "top", "pond": Vector3i(2, 3, 0)},
	{"name": "pond_rain", "env": RAIN, "yaw": -150.0, "pitch": -25.0, "pond": Vector3i(2, 3, 0), "turn": 1200},
	# Looking down in first person: bent at the hips, the chest out of the way of the ground at one's feet.
	{"name": "look_down", "env": CLEAR, "yaw": -150.0, "pitch": -60.0},
	{"name": "look_feet", "env": CLEAR, "yaw": -150.0, "pitch": -86.0},
	# Inside the building: the ceiling and the walls must read as a room, by day and by lamp light.
	{"name": "room_day_window", "env": CLEAR, "yaw": -90.0, "pitch": 35.0, "move": Vector3i(-8, -6, 0), "roof": true},
	{"name": "room_day_inward", "env": CLEAR, "yaw": 90.0, "pitch": 25.0, "move": Vector3i(-8, -6, 0), "roof": true},
	{"name": "room_day_up", "env": CLEAR, "yaw": 90.0, "pitch": 80.0, "move": Vector3i(-8, -6, 0), "roof": true},
	{"name": "room_night_lamp", "env": CLEAR, "yaw": 90.0, "pitch": 25.0, "move": Vector3i(-8, -6, 0), "roof": true,
			"night": true, "lamp": true},
	{"name": "room_night_dark", "env": CLEAR, "yaw": 90.0, "pitch": 25.0, "move": Vector3i(-8, -6, 0), "roof": true,
			"night": true},
	# Eye tracking (GazeEffects): the same rooms with eyes adjusted to the dark and a shadow 30 degrees left of the
	# gaze, and dazzled by the lamp (all but the middle of the view darker).
	{"name": "eyes_dark", "env": CLEAR, "yaw": 90.0, "pitch": 25.0, "move": Vector3i(-8, -6, 0), "roof": true,
			"night": true, "lamp": true, "gaze": {"boost": 0.6, "blob": [30.0, -8.0, 1.0]}},
	{"name": "eyes_glare", "env": CLEAR, "yaw": 90.0, "pitch": 25.0, "move": Vector3i(-8, -6, 0), "roof": true,
			"night": true, "lamp": true, "gaze": {"glare": 0.45}},
	# In the basement under the house south-east of the start, lamp-lit: its ceiling, not the house above, looking up
	# (under the workbench and the walls above too) and across the room.
	{"name": "basement_up", "env": CLEAR, "yaw": 90.0, "pitch": 70.0, "move": Vector3i(53, 37, -1), "roof": true,
			"lamp": true},
	{"name": "basement_across", "env": CLEAR, "yaw": 90.0, "pitch": 20.0, "move": Vector3i(53, 37, -1), "roof": true,
			"lamp": true},
	{"name": "basement_south_up", "env": CLEAR, "yaw": 180.0, "pitch": 40.0, "move": Vector3i(53, 37, -1), "roof": true,
			"lamp": true},
	# At night with a flashlight, off and then lit (HandLights): the beam from the hand along the view in first person, a lit flare's
	# glow in the off hand beside it, and from the body's hand along its facing from the shoulder and from above.
	{"name": "flashlight_off_night", "env": CLEAR, "yaw": 45.0, "pitch": -12.0, "night": true, "lamp": true,
			"hold": TORCH_OFF},
	{"name": "flashlight_night", "env": CLEAR, "yaw": 45.0, "pitch": -12.0, "night": true, "lamp": true, "hold": TORCH},
	{"name": "flashlight_flare_night", "env": CLEAR, "yaw": 45.0, "pitch": -12.0, "night": true, "lamp": true,
			"hold": TORCH_FLARE},
	{"name": "flashlight_shoulder_night", "env": CLEAR, "view": "shoulder", "yaw": -135.0, "night": true, "lamp": true,
			"hold": TORCH},
	{"name": "flashlight_top_night", "env": CLEAR, "view": "top", "yaw": -135.0, "night": true, "lamp": true, "hold": TORCH},
]

var _main: Main
var _data: Dictionary
var _out := "user://render_check"
var _saved := 0
var _failed := 0
var _only := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		if a.begins_with("--only="):
			_only = a.trim_prefix("--only=")
	if DisplayServer.get_name() == "headless":
		print("render check: needs a window and a GPU (run it without --headless)")
		quit(2)
		return
	var catch := ErrorCatch.new()
	OS.add_logger(catch)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Main
	root.add_child(_main)
	await _seconds(1.0)
	_main.weather.blend_s = 0.0
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_main.snapshot_path))
	if not parsed is Dictionary or _main.world.snapshot == null:
		print("render check: the mock snapshot didn't load (%s)" % _main.snapshot_path)
		quit(1)
		return
	_data = parsed
	for i in SHOTS.size():
		if _only.is_empty() or String(SHOTS[i]["name"]).contains(_only):
			await _shot(i, SHOTS[i])
	var errors := catch.take()
	OS.remove_logger(catch)
	for e in errors:
		print("render check: logged %s" % e)
	print("render check: %d pictures in %s, %d not saved, %d errors logged" %
			[_saved, ProjectSettings.globalize_path(_out), _failed, errors.size()])
	_main.queue_free()
	await process_frame
	quit(0 if _failed == 0 and errors.is_empty() else 1)


const POND := Vector2i(8, 6)


## Copies of the submaps with a pond POND squares across, its north-west corner at `nw`: deep water inside a ring of
## shallow water.
func _pond(submaps: Array, nw: Vector3i) -> Array:
	var deep := _main.world.tables.index_of("ter", "t_water_dp")
	var shallow := _main.world.tables.index_of("ter", "t_water_sh")
	var out := []
	for s: Dictionary in submaps:
		var at := Vector3i(s["pos"][0], s["pos"][1], s["pos"][2])
		var ter: Array = s["ter"]
		var changed := false
		for y in POND.y:
			for x in POND.x:
				var p := nw + Vector3i(x, y, 0)
				if CddaCoords.ms_to_sm(p) != at:
					continue
				if not changed:
					ter = ter.duplicate()
					changed = true
				var edge := x == 0 or y == 0 or x == POND.x - 1 or y == POND.y - 1
				ter[posmod(p.y, CddaCoords.SEEX) * CddaCoords.SEEX + posmod(p.x, CddaCoords.SEEX)] = shallow if edge else deep
		if not changed:
			out.append(s)
			continue
		var copy := s.duplicate(false)
		copy["ter"] = ter
		copy["revision"] = int(s["revision"]) + 1000   # a new revision, or the world keeps the submap as it was
		out.append(copy)
	return out


func _seconds(s: float) -> void:
	await create_timer(s).timeout


const COUPE := 8589934618   # the mock's coupe west of the start (pos 179, 398)
const DASH_READING := {"lit": true, "speed": 42.0, "cruise": 50.0, "top": 120.0, "step": 20.0, "safe": 60.0,
		"red": 95.0, "unit": "mph", "fuel": 0.62, "battery": 0.85, "lamps": 8, "steer": -15.0}
const VehicleTests := preload("res://tests/vehicle_tests.gd")


func _shot(index: int, shot: Dictionary) -> void:
	var d := _data.duplicate(false)
	var env: Dictionary = (_data["env"] as Dictionary).duplicate()
	env.merge(shot["env"], true)
	env["sheltered"] = bool(shot.get("roof", false))
	if shot.get("night", false):
		env["ambient_light"] = 2
		env["sun_alt_deg"] = -30.0
		var dark := []
		dark.resize(144)
		dark.fill(2)
		var submaps := []
		for s: Dictionary in _data["submaps"]:
			var copy := s.duplicate(false)
			copy["light"] = dark
			submaps.append(copy)
		d["submaps"] = submaps
	else:
		d["submaps"] = (_data["submaps"] as Array).duplicate(false)
	d["env"] = env
	if shot.has("turn"):
		d["turn"] = int(_data["turn"]) + int(shot["turn"])
	var player: Dictionary = (_data["player"] as Dictionary).duplicate(true)
	var move: Vector3i = shot.get("move", Vector3i.ZERO)
	player["pos"] = [int(player["pos"][0]) + move.x, int(player["pos"][1]) + move.y, int(player["pos"][2]) + move.z]
	if shot.has("drive"):
		player["driving"] = true
		player["vehicle"] = shot["drive"]
	if shot.has("face"):   # the coupe turned, its parts on the squares CDDA lays them on (stretched, sheared)
		var vehicles := []
		for v: Dictionary in _data["vehicles"]:
			var copy := v.duplicate(false)
			if copy["uid"] == COUPE:
				copy["face_deg"] = shot["face"]
				copy["turn_deg"] = shot["face"]
				var rows := []
				for r: Array in v["parts"]:
					var sq: Vector2i = VehicleTests._cdda_square(Vector2i(r[0], r[1]), int(shot["face"]))
					rows.append(r.slice(0, 5) + [sq.x, sq.y, 0])
				copy["parts"] = rows
			vehicles.append(copy)
		d["vehicles"] = vehicles
	if shot.has("hold"):
		_hold(player, shot["hold"])
	d["player"] = player
	if shot.has("pond"):
		d["submaps"] = _pond(d["submaps"], Vector3i(player["pos"][0], player["pos"][1], player["pos"][2]) + shot["pond"])
	if shot.get("lamp", false):
		_lamp(d, Vector3i(player["pos"][0], player["pos"][1], player["pos"][2]))
	var snap := Snapshot.from_data(d)
	if not snap.is_valid():
		print("render check: %s: snapshot rejected: %s" % [shot["name"], snap.error])
		_failed += 1
		return
	_main._show(snap)
	_main._set_view(shot.get("view", "first"))
	_main.view_cam.top_dist = shot.get("zoom", ViewCamera.TOP_DIST)
	_main.view_cam.top_up = shot.get("top_up", "heading")
	_main._frame_player()
	_main.fp.set_look(deg_to_rad(shot.get("yaw", 0.0)), deg_to_rad(shot.get("pitch", 0.0)))
	_main.vehicles_view.set_ride(COUPE if shot.has("dash") else 0, shot.get("dash", {}))
	if shot.get("lids", false):   # once the coupe's interior is built (near the camera, next frame)
		await process_frame
		await process_frame
		var a := _main.vehicles_view.interior(COUPE)
		for k: String in a:
			if k.begins_with("Cargo_"):
				_main.vehicles_view.open_lid(COUPE, (a[k] as Node3D).get_meta("part"), true)
	await _seconds(shot.get("settle", 1.5))
	var gz: Dictionary = shot.get("gaze", {})
	if not gz.is_empty():
		var cam := get_root().get_viewport().get_camera_3d()
		var fwd := -cam.global_transform.basis.z
		var blobs := []
		if gz.has("blob"):
			var bl: Array = gz["blob"]
			var bd := fwd.rotated(Vector3.UP, deg_to_rad(bl[0])).rotated(cam.global_transform.basis.x, deg_to_rad(bl[1]))
			blobs.append([bd.normalized(), cos(deg_to_rad(10.0)), float(bl[2])])
		_main.world.lighting.set_gaze(gz.get("boost", 0.0), gz.get("glare", 0.0), fwd, blobs)
		await process_frame
	if shot.get("flash", false):
		await _save(index, shot["name"] + "_before")
		_main.weather.on_events([{"kind": "lightning"}])
		await process_frame
		await _save(index, shot["name"] + "_flash")
		await _seconds(1.0)
		await _save(index, shot["name"] + "_after")
	else:
		await _save(index, shot["name"])
	_main.world.lighting.set_gaze(0.0, 0.0, Vector3.FORWARD, [])


## The player holds `hold` (a shot's hold: main / off itype ids and their held_lights rows).
func _hold(player: Dictionary, hold: Dictionary) -> void:
	var t := _main.world.tables
	var items := []
	if hold.has("main"):
		player["wielded"] = t.index_of("itype", hold["main"])
		items.append([9001, player["wielded"], 0, -1, Snapshot.CARRIED_WIELDED])
	if hold.has("off"):
		items.append([9002, t.index_of("itype", hold["off"]), 0, -1, Snapshot.CARRIED_OFFHAND])
	player["items"] = items
	player["held_lights"] = hold.get("lights", [])


## A light source on square `at`: 60 there, 8 less per square away (CDDA light levels), on that level.
func _lamp(d: Dictionary, at: Vector3i) -> void:
	var submaps: Array = d["submaps"]
	for i in submaps.size():
		var s: Dictionary = submaps[i]
		var o := Vector3i(int(s["pos"][0]) * 12, int(s["pos"][1]) * 12, int(s["pos"][2]))
		if o.z != at.z or absi(o.x + 6 - at.x) > 14 or absi(o.y + 6 - at.y) > 14:
			continue
		var copy := s.duplicate(false)
		var light: Array = (s["light"] as Array).duplicate()
		for t in 144:
			var dist := Vector2(o.x + t % 12 - at.x, o.y + t / 12 - at.y).length()
			light[t] = maxi(int(light[t]), roundi(60.0 - 8.0 * dist))
		copy["light"] = light
		submaps[i] = copy


func _save(index: int, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := "%s/%02d_%s.png" % [_out, index, name]
	var err := img.save_png(path) if img != null else ERR_CANT_ACQUIRE_RESOURCE
	if err == OK:
		_saved += 1
	else:
		_failed += 1
		print("render check: %s not saved: %s" % [path, error_string(err)])
