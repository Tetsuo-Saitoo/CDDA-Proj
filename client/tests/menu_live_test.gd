extends SceneTree
## Headless live run of the main menu's character delete and the teleport cheat, through the client's own UI path.
## Run 1: the main menu's New game page starts a random character in a fresh world; with a game running, a delete
## is refused (here and by the bridge); with cheats allowed, LiveSession's teleport moves the character and the F1
## Cheats entry sends one too; with cheats off, nothing is sent and the entry is greyed out; then it saves and stops.
## Run 2 (`--delete`, started by run 1 in the same folder): the Load page's "Delete character..." button, its
## confirm naming the character, and "Delete" remove the character and its now empty world from the disk.
## Uses this run's own CDDA folder, never the player's saves. Needs the DLL (build target fp3d-cdda) and the game
## data (../cdda, or --cdda=<folder>). ~2 min. From the repo root:
##   godot --headless --path client --script res://tests/menu_live_test.gd -- --live
## Exit code 0 = all passed.

const Main := preload("res://scripts/main.gd")
const TestDir := preload("res://tests/test_dir.gd")
const WORLD := "MenuLive"
const BOOT_TIMEOUT_MS := 300000
const OP_TIMEOUT_MS := 60000
const SHOW_TIMEOUT_MS := 20000

var _failed := 0
var _run_name := "menu live tests"
var _main: Main
var _live: LiveSession
var _user_dir := ""
var _done := {}       # op id -> error ("" = done), from LiveSession.range_done
var _answered := 0
var _phase := ""      # on a real screen: what the frames drawn now show (_watch_mouse)
var _drawn: Array = []   # on a real screen: [phase, Input.mouse_mode, something open wants the cursor] per drawn frame


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--live" in args:
		_check(false, "run with -- --live (main takes its mode from the command line)")
		_finish()
		return
	if "--delete" in args:
		_run_name = "menu live tests (delete run)"
		_check(TestDir.use_parent(args), "run 1 named its folder (--test-run)")
		_user_dir = TestDir.global("cdda-menu")
		_run_delete()
	else:
		_user_dir = TestDir.global("cdda-menu")
		_run()


func _start_main() -> void:
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Main
	_main.cdda_user_dir = _user_dir
	root.add_child(_main)
	await process_frame
	_live = _main.live
	_live.range_done.connect(func(id: int, err: String) -> void: _done[id] = err)


## Run 1: a new game from the menu, delete refused while it runs, teleports, save, then run 2.
func _run() -> void:
	_check(LiveSession.delete_save_available() and ClassDB.class_has_method("CddaSim", "cheat_teleport"),
			"the bridge has delete_save and cheat_teleport")
	if _failed > 0:
		_finish()
		return
	await _start_main()
	_watch_mouse()
	var menu := _main.main_menu
	_check(menu != null, "the main menu shows")
	if menu == null:
		_finish()
		return
	_phase = "menu"
	await _shot("menu")
	menu.show_page("new")
	menu._world_edit.text = WORLD
	menu._custom.button_pressed = false   # a random character
	menu._setup.button_pressed = false    # default world settings
	var start := _find_button(menu, "Start")
	start.pressed.emit()
	_check(_main.main_menu == null, "Start starts a new game in %s (%s)" % [WORLD, _live.error])
	_phase = "loading"
	await _shot("loading")
	var t0 := Time.get_ticks_msec()
	var up := await _until(func() -> bool: return _live.state == "running" and _main.world.snapshot != null, BOOT_TIMEOUT_MS)
	_check(up, "the game runs (%.0f s, state %s %s)" % [(Time.get_ticks_msec() - t0) / 1000.0, _live.state, _live.error])
	if not up:
		_finish()
		return
	if _has_clock():   # lead-ui's real-time switch: a new game waits for the player
		var turn0: int = _main.world.snapshot.turn
		var t1 := Time.get_ticks_msec()
		await _until(func() -> bool: return Time.get_ticks_msec() - t1 > 2500, 10000)
		_check(_live.clock().get("real_time") == false and _main.world.snapshot.turn == turn0,
				"a new game is in turns: nothing passes in 2.5 s with no input (%d turns)" % (_main.world.snapshot.turn - turn0))

	_phase = "game"
	await _shot("game")
	await _views_mouse()
	_main.key_menu.cheats_forced = true
	_main._sync_cheats_allowed()
	_check(_live.can_teleport(), "cheats allowed: teleport can be asked for")
	var from: Vector3i = _main.world.snapshot.player_pos
	var moved := false
	for d: Vector3i in [Vector3i(4, 0, 0), Vector3i(0, 4, 0), Vector3i(-4, 0, 0), Vector3i(0, -4, 0)]:
		var err := await _op(_live.cheat_teleport(from + d))
		print("  teleport to %s -> %s" % [from + d, "done" if err.is_empty() else err])
		if err.is_empty():
			var there := func() -> bool: return _main.world.snapshot.player_pos != from
			moved = await _until(there, SHOW_TIMEOUT_MS)
			var at: Vector3i = _main.world.snapshot.player_pos
			var off := at - (from + d)
			_check(moved and at.z == from.z and maxi(absi(off.x), absi(off.y)) <= 10,
					"teleport: the character stands at or next to the square (%s, asked %s)" % [at, from + d])
			break
	_check(moved, "teleport: done for one of four squares 4 away")
	var cp := _main.cheat_panel
	cp.refresh()
	_check(not cp.teleport_button.disabled, "the F1 entry is enabled with cheats allowed")
	cp.teleport_here()
	var said := cp.status.text
	if said == "Teleport: asked for.":
		var answered := func() -> bool: return cp.status.text != said
		await _until(answered, OP_TIMEOUT_MS)
		said = cp.status.text
	print("  F1 teleport -> %s (status line: %s)" % [said, _main.status])
	_check(said == "Teleport: done." or said.begins_with("Teleport: not sent. Point") or
			(said.begins_with("Teleport: ") and not said.contains("needs") and not "\n" in said),
			"the F1 entry sends the screen centre's square, or says why not (%s)" % said)
	_live.set_cheats_allowed(false)   # (the player's own F1 debug switch may allow them in main)
	cp.refresh()
	var before := _done.size()
	_check(not _live.cheats_allowed and _live.cheat_teleport(from) == 0 and cp.teleport_button.disabled
			and _done.size() == before, "cheats off: nothing sent, the entry greyed out")

	var saved := [false]
	_live.saved.connect(func(ok: bool) -> void: saved[0] = ok, CONNECT_ONE_SHOT)
	_check(_live.save(), "save asked for")
	_check(await _until(func() -> bool: return saved[0], OP_TIMEOUT_MS), "saved")
	var saves := LiveSession.list_saves(_user_dir, WORLD)
	_check(saves.size() == 1, "the saved character is listed (%s)" % [saves])
	if saves.size() == 1:
		var here := _live.delete_save(_user_dir, WORLD, saves[0], true)
		var bridge: String = ClassDB.instantiate("CddaSim").delete_save(_user_dir, WORLD, saves[0], true)
		_check(here == "a game is running in this window" and not bridge.is_empty()
				and LiveSession.list_saves(_user_dir, WORLD) == saves,
				"while it runs, a delete is refused here (%s) and by the bridge (%s)" % [here, bridge])

	var second: Variant = await _second_game()
	if second != true:   # null: a script error stopped it half way
		_check(second == false and _failed > 0, "the second game's checks ran to the end")
		_finish()
		return
	await _stop()
	print("  second run: delete the character from the Load page")
	var out := []
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tests/menu_live_test.gd", "--", "--live", "--delete", TestDir.child_arg()])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cdda="):
			args.append(a)
	var code := OS.execute(OS.get_executable_path(), args, out, true)
	for chunk: String in out:
		print(chunk.strip_edges(false, true).indent("  | "))
	_check(code == 0, "second run deletes the character through the menu (exit %d)" % code)
	_finish()


## Two games in a row in one process: F1's "Save and quit to menu" ends the game through CDDA's own save and quit, a
## fresh Main takes over showing the menu with nothing of the first game left, and its Load page starts the same
## character again, standing where it was saved. With lead-ui's real-time switch: real time is turned on before the
## save, the loaded game runs in real time, and the key puts it back in turns. False when it can't go on.
func _second_game() -> bool:
	# (the newest snapshot first: on a busy machine the one shown can still be from before the F1 teleport)
	var fresh := func() -> bool:
		return _main.world.snapshot.seq == int(_live.sim().get_snapshot_seq()) and not _main.world.busy()
	await _until(fresh, SHOW_TIMEOUT_MS)
	var pos1: Vector3i = _main.world.snapshot.player_pos
	var old_main: Node = _main
	var old_live: Node = _live
	var replaced := []
	_main.replaced.connect(func(m: Node3D) -> void: replaced.append(m))
	var qb := _main.key_menu.quit_button
	_check(qb != null and qb.visible, "F1 has \"Save and quit to menu\" in a live game")
	if qb == null:
		return false
	var real := func() -> bool: return _live.clock().get("real_time") == true
	if _has_clock():   # real time on before the save: the fresh Main must read it from this run's hud.cfg
		_check(_press(&"real_time_toggle") and await _until(real, SHOW_TIMEOUT_MS),
				"the real-time key turns real time on before the save")
	var pick := _main.key_menu.get("drive_pick") as OptionButton
	var has_pick := pick != null   # lead-world's driving view: picked in F1, the fresh Main must remember it
	if has_pick:
		pick.select(2)
		pick.item_selected.emit(2)
		_check(_main.hud_settings.get("drive") == "top", "F1's driving view picker is set to \"%s\" before the save" % pick.get_item_text(2))
	_main.key_menu.open()
	qb.pressed.emit()
	_check(not _main.key_menu.visible, "the button closes F1")
	var back := await _until(func() -> bool: return not replaced.is_empty(), OP_TIMEOUT_MS, false)
	_check(back, "after CDDA's \"Save and quit?\" the game ends and the menu comes back (%s)"
			% [old_live.get("state") if is_instance_valid(old_live) else "freed"])
	if not back:
		return false
	_main = replaced[0] as Main
	_live = _main.live
	_live.range_done.connect(func(id: int, err: String) -> void: _done[id] = err)
	await process_frame
	await process_frame
	var menu := _main.main_menu
	_check(replaced.size() == 1 and not is_instance_valid(old_main) and not is_instance_valid(old_live)
			and _main.get_parent() == root,
			"the old Main and its LiveSession are freed, the fresh one is in their place (%d handovers)" % replaced.size())
	_check(menu != null and menu.message == "Game saved." and _live.state == "idle" and _main.world.snapshot == null
			and _main.hud_data.messages.is_empty() and _main.character_data.cards.is_empty()
			and not _main.key_menu.cheats_forced,
			"the fresh Main shows the menu saying \"Game saved.\", with no game, map, messages, sheet or cheats (%s, %s)"
			% [menu.message if menu != null else "no menu", _live.state])
	var saves := LiveSession.list_saves(_user_dir, WORLD)
	_check(saves.size() == 1, "the character is still listed after quitting (%s)" % [saves])
	if menu == null or saves.size() != 1:
		return false
	menu.show_page("load")
	_check(menu.select_world(WORLD), "the Load page has %s" % WORLD)
	var load_button := _find_button(menu, "Load")
	_check(load_button != null, "the Load page has the Load button")
	if load_button == null:
		return false
	load_button.pressed.emit()
	var t0 := Time.get_ticks_msec()
	var up := await _until(func() -> bool: return _live.state == "running" and _main.world.snapshot != null,
			BOOT_TIMEOUT_MS)
	_check(up and _main.main_menu == null, "the second game runs (%.0f s, state %s %s)"
			% [(Time.get_ticks_msec() - t0) / 1000.0, _live.state, _live.error])
	if not up:
		return false
	var pos2: Vector3i = _main.world.snapshot.player_pos
	_check(pos2 == pos1, "the character stands where it was saved (%s, saved at %s)" % [pos2, pos1])
	_check(not _main.key_menu.cheats_forced and _live.cheats_allowed == _main.key_menu.cheats_allowed(),
			"cheats as the settings say, not as game 1 forced them (%s)" % _live.cheats_allowed)
	_check(replaced.size() == 1, "no second handover")
	if _has_clock():   # the loaded game follows the saved setting: real time, turns passing by themselves
		var turn1: int = _main.world.snapshot.turn
		var runs := func() -> bool:   # (a hostile in view may pause it: that is real time too)
			return real.call() and (_live.clock().get("paused") == true or _main.world.snapshot.turn >= turn1 + 2)
		_check(_main.hud_settings.get("real_time") == true and await _until(runs, SHOW_TIMEOUT_MS),
				"the loaded game is in real time, as this run's hud.cfg says: time runs by itself (%d turns; clock %s)"
				% [_main.world.snapshot.turn - turn1, _live.clock()])
		var turns := func() -> bool: return not real.call()
		_check(_press(&"real_time_toggle") and await _until(turns, SHOW_TIMEOUT_MS) and _main.hud_settings.get("real_time") == false,
				"the real-time key again: back in turns")
	if has_pick:
		var pick2 := _main.key_menu.get("drive_pick") as OptionButton
		_check(_main.hud_settings.get("drive") == "top" and pick2 != null and pick2.selected == 2,
				"the fresh Main remembers the driving view from this run's hud.cfg (%s)" % _main.hud_settings.get("drive"))
		if pick2 != null:   # and back to the default
			pick2.select(1)
			pick2.item_selected.emit(1)
	var t1 := Time.get_ticks_msec()   # a few seconds of play: nothing of game 1 may fire into game 2
	await _until(func() -> bool: return Time.get_ticks_msec() - t1 > 3000, 10000)
	_check(_live.state == "running" and _main.is_inside_tree() and replaced.size() == 1,
			"the second game keeps running (%s %s)" % [_live.state, _live.error])
	return true


## Run 2: the Load page's Delete button and its confirm. Then character creation in a small window (_small_chargen),
## stopped before a character is made.
func _run_delete() -> void:
	await _start_main()
	var menu := _main.main_menu
	var saves := LiveSession.list_saves(_user_dir, WORLD)
	_check(menu != null and menu.deleter_async.is_valid() and WORLD in menu.worlds and saves.size() == 1,
			"the menu lists %s with its character (%s) and can delete" % [WORLD, saves])
	if _failed > 0:
		_finish()
		return
	_check(_live.delete_save(_user_dir, WORLD, "nobody", true) == "no such character"
			and (ClassDB.instantiate("CddaSim").delete_save(_user_dir, "../" + WORLD, saves[0], true) as String) != ""
			and LiveSession.list_saves(_user_dir, WORLD) == saves, "a name not listed is refused, nothing deleted")
	menu.show_page("load")
	menu.select_world(WORLD)
	var del := _find_button(menu, "Delete character...")
	_check(del != null, "the Load page has the Delete button")
	if del == null:
		_finish()
		return
	del.pressed.emit()
	var confirm: Label = menu._box.get_node_or_null("Confirm")
	_check(menu.page == "delete" and confirm != null and confirm.text.contains(MainMenu.shown(saves[0]))
			and confirm.text.contains("last character in " + WORLD), "the confirm names the character and its world")
	var yes: Button = menu._box.get_node_or_null("DeleteButton")
	yes.pressed.emit()
	var shown_busy: bool = menu.deleting() and menu._box.get_node_or_null("Deleting") != null
	var answered := await _until(func() -> bool: return not menu.deleting(), OP_TIMEOUT_MS, false)
	var gone := not DirAccess.dir_exists_absolute(_user_dir.path_join("save").path_join(WORLD))
	_check(shown_busy and answered and not _live.deleting()
			and menu.message == "Deleted %s, and the world %s with them." % [MainMenu.shown(saves[0]), WORLD]
			and not WORLD in LiveSession.list_worlds(_user_dir) and gone,
			"Delete runs off the main thread (a deleting page meanwhile), then removes the character and its empty "
			+ "world (%s; folder gone %s)" % [menu.message, gone])
	await _small_chargen(menu)
	_main.queue_free()
	await process_frame
	_finish()


## Character creation in a small window (lead-ui's layout; skipped, said so, on a client without it): with the
## window at 800x450 the New game page starts a custom character in a fresh world; the creation screen's panel is
## inside the window, its content is taller than the panel and scrolls, and scrolled to its end the Start button is
## in sight. Then the game is stopped (no character is made) and the window is as it was.
func _small_chargen(menu: MainMenu) -> void:
	var fit := _main.request_ui.get("_fit_box") as ScrollContainer
	if fit == null:
		print("  (no small-window layout in this client: character creation in a small window not checked)")
		return
	var was: Vector2i = root.size
	var s := Vector2i(800, 450)
	root.size = s
	menu.show_page("new")
	menu._world_edit.text = WORLD + "Small"
	menu._custom.button_pressed = true
	menu._setup.button_pressed = false
	_find_button(menu, "Start").pressed.emit()
	var asked := func() -> bool: return _main.request_ui.is_showing() and _main.request_ui.widget is ChargenRequestWidget
	var deadline := Time.get_ticks_msec() + BOOT_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline and not asked.call() and not _live.state in ["failed", "ended"]:
		if _live.request.get("kind", "") != "chargen":   # anything asked on the way gets a player's answer
			_answer_prompt()
		await create_timer(0.05).timeout
	for i in 4:
		await process_frame
	var shown: bool = asked.call() and Vector2i(_main.get_viewport().get_visible_rect().size) == s
	_check(shown, "small window: character creation shows at 800x450 (state %s %s; the window is %s)"
			% [_live.state, _live.error, _main.get_viewport().get_visible_rect().size])
	if shown:
		var w := _main.request_ui.widget as ChargenRequestWidget
		var panel := fit.get_parent() as Control
		var win := Rect2(Vector2.ZERO, Vector2(s))
		var in_win := win.grow(1.0).encloses(panel.get_global_rect())
		var taller := w.size.y > fit.size.y + 1.0
		fit.scroll_vertical = int(w.size.y)
		for i in 3:
			await process_frame
		var start_seen: bool = w.start_button != null and fit.get_global_rect().grow(1.0).encloses(w.start_button.get_global_rect())
		_check(in_win and taller and start_seen,
				"small window: the creation screen's panel is inside the window (%s), its content (%.0f px) scrolls in it (%.0f px), and at the end the Start button is in sight (%s)"
				% [panel.get_global_rect(), w.size.y, fit.size.y, start_seen])
	_live.stop()
	await _until(func() -> bool: return not _live.state in ["booting", "running"], 30000, false)
	root.size = was


## Waits for range_done of op `id` (0 = refused before sending).
func _op(id: int) -> String:
	if id < 1:
		return "not sent"
	var answered := func() -> bool: return _done.has(id)
	if not await _until(answered, OP_TIMEOUT_MS):
		return "no answer"
	return _done[id]


## Waits (playing on) until `cond` holds; false on timeout or, with `end_stops`, if the game stops.
func _until(cond: Callable, timeout_ms: int, end_stops := true) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		if end_stops and (_live.state == "ended" or _live.state == "failed"):
			return false
		_answer_prompt()
		await create_timer(0.05).timeout
	return false


## A prompt gets the answer a player would give (YES to confirmations, else cancel).
func _answer_prompt() -> void:
	var req := _live.request
	if req.is_empty() or req.get("timed", false) or req.get("context", "") == "RAW_KEY":
		return
	var id := int(req.get("id", 0))
	if id == _answered:
		return
	_answered = id
	var a := {"id": id, "cancel": true}
	var acts: Array = req.get("actions", [])
	if req.get("kind", "") == "popup" and not acts.is_empty():
		a = {"id": id, "action": "YES" if "YES" in acts else acts[0]}
	print("  answering %s %s %s: %s" % [req.get("kind", "?"), req.get("context", ""), acts, a])
	_live.answer(a)


## Whether this client has lead-ui's real-time switch (the key and LiveSession.set_real_time).
func _has_clock() -> bool:
	return InputMap.has_action(&"real_time_toggle") and _live.has_method("set_real_time")


## On a real screen (not headless; lead-qa, 2026-11-30): the mouse mode each frame is drawn with, and whether
## something open wants the cursor then (main.gd _cursor_screen / _cursor_panel) or the world is still loading.
func _watch_mouse() -> void:
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.frame_pre_draw.connect(func() -> void:
		if _phase != "" and is_instance_valid(_main) and _main.is_inside_tree():
			_drawn.append([_phase, Input.mouse_mode, _main._cursor_screen() or _main._cursor_panel(),
					_main.world.snapshot == null, _main.view_mode]))


## A few frames on, the game's own viewport saved as <phase>.png in --shots=<an existing folder> (real screen only).
func _shot(name: String) -> void:
	for i in 6:
		await process_frame
	if DisplayServer.get_name() == "headless":
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots=") and DirAccess.dir_exists_absolute(a.trim_prefix("--shots=")):
			var img := root.get_texture().get_image()
			if img != null:
				img.save_png(a.trim_prefix("--shots=").path_join(name.validate_filename() + ".png"))


## Real screen: Tab, P, M and F1 opened and closed in first person, one at a time; every drawn frame's mouse mode
## must match: the cursor with one open, captured with none (no flicker of the views' own mouse saves).
func _views_mouse() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var view0: String = _main.view_mode
	_main._set_view("first")
	_phase = "views"
	for a: StringName in [&"inspect", &"character", &"map", &"menu"]:
		if a == &"menu":
			var f1 := InputEventKey.new()
			f1.keycode = InputActions.MENU_KEY
			f1.physical_keycode = InputActions.MENU_KEY
			f1.pressed = true
			root.push_input(f1)
		elif not _press(a):
			continue
		await _shot("open_" + a)
		var esc := InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.physical_keycode = KEY_ESCAPE
		esc.pressed = true
		root.push_input(esc)
		for i in 6:
			await process_frame
		if a != &"menu" and _main.key_menu.visible:
			_main.key_menu.close()   # Esc with the view already shut opened the menu: not this check's business
	_phase = ""
	_main._set_view("outside" if view0 in CursorMode.CAPTURE_VIEWS else view0)   # the rest leaves the mouse free
	var bad := []
	var counts := {}
	var open_was := true
	for f: Array in _drawn:
		counts[f[0]] = int(counts.get(f[0], 0)) + 1
		if f[3]:
			counts["no world"] = int(counts.get("no world", 0)) + 1
		var open: bool = f[2] or f[0] == "menu"
		var want := Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
		var late: bool = want == Input.MOUSE_MODE_CAPTURED and open_was   # what closed after main's frame: next frame
		open_was = open
		if not open and not CursorMode.captures(f[4]):
			continue   # a free view: the cursor key and RMB decide, not checked here
		if f[1] != want and not late:
			bad.append(f)
	_check(bad.is_empty() and counts.get("menu", 0) > 0 and counts.get("no world", 0) > 0
			and counts.get("views", 0) > 0,
			"real screen: every drawn frame has the right mouse mode: the menu and loading show the cursor, first person "
			+ "captures, Tab / P / M / F1 show it while open, no flicker (frames %s, wrong %s)" % [counts, bad.slice(0, 8)])
func _press(action: StringName) -> bool:
	for e in InputActions.slots(action):
		if e is InputEventKey:
			var k := (e as InputEventKey).duplicate() as InputEventKey
			if k.keycode == KEY_NONE:
				k.keycode = k.physical_keycode
			if k.physical_keycode == KEY_NONE:
				k.physical_keycode = k.keycode
			k.pressed = true
			root.push_input(k)
			return true
	return false


func _stop() -> void:
	_live.stop()
	await _until(func() -> bool: return _live.state != "running", 30000)
	_main.queue_free()
	await process_frame


func _find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := _find_button(c, text)
		if b != null:
			return b
	return null


func _finish() -> void:
	if "--delete" in OS.get_cmdline_user_args():
		pass   # run 1 cleans the shared folder
	elif _failed == 0:
		TestDir.clean()
	else:
		print("  files kept in " + ProjectSettings.globalize_path(TestDir.dir()))
	print("%s: %s" % [_run_name, "all passed" if _failed == 0 else "%d FAILED" % _failed])
	quit(0 if _failed == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok    " + what)
	else:
		_failed += 1
		printerr("  FAIL  " + what)
