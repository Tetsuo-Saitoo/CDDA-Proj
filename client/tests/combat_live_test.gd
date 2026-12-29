extends SceneTree
## Headless combat in the test range through main and the real DLL, monsters frozen, at noon:
##  0. Mouse slice 2b, both hands empty: RMB held carries a rock, LMB held then a stick too (one in each hand);
##     Esc puts both back (nothing taken or sent); carried again, letting go of each puts it on its own square beside
##     the player (CDDA's take and drop, one item each). Then beside the hub's door: RMB holds its leaf while LMB
##     carries a rock; the drag opens it (CDDA), the rock is put down, not thrown, and each hand lets go.
##  1. Q wields the kit's Glock (CDDA's wield list, answered in RequestUI), F aims at a zombie three squares ahead
##     and F again fires at the screen centre: the crosshair flies the shot (one kick), a projectile leaves the
##     player, the gun has a round less.
##  2. R reloads it (CDDA's magazine list answered with its first entry when asked): another magazine goes in
##     (the kit's spares hold 10, so the count changes rather than rises).
##  2a. The mouse buttons as hands (HandButtons): the gun's button (RMB) clicked fires, held aims, let go fires,
##     Esc cancels; quick clicks leave nothing open; then a
##     lighter wielded: an RMB click asks CDDA's examine of the square ahead (its own prompt). `--hands-only` stops
##     after these (a real-screen run: no --headless, `--shots=<folder>` saves the viewport at each step).
##  3. A wooden spear at the feet is wielded and the main hand strikes a zombie a knight's move off, aimed at its
##     square (`fp3d_attack_main_aim_at` by queue_action_at): the swing request is answered and the strike lands or
##     misses on that zombie.
##  4. The machete is wielded and the main hand strikes the zombie next to you, aimed at its head (a stun call):
##     each aimed swing is answered and resolved; the techniques CDDA used are listed (none expected: the machete
##     has only a block technique, and the range has no skill cheat for the others; the sim test covers them).
##  5. The player is teleported beside the hub's window (the range's teleport cheat) and the main hand strikes it:
##     the crosshair on it picks a smash at its square (`smash` by queue_action_at), CDDA asks no direction and the
##     glass breaks within a few strikes; then back where the player stood.
##  6. A live grenade on a zombie's square seven squares ahead goes off after its countdown (turns pass with
##     "pause"): an `explosion` event, ExplosionView's blast and a shake, the zombie's death, its body lying there
##     (CreatureView) and its blood on the ground (GoreView). The player is invincible (the range's cheat) meanwhile:
##     CDDA's shrapnel kills in the open out to some 30 squares. Fire fields aren't tried: the range's only explosive
##     with a countdown is the plain grenade.
##  7. Zombies next to the player, unfrozen, hit them (not invincible) until CDDA's pain (the snapshot's needs) passes
##     StrainCue's threshold, or the player is down to 40% on a body part: damage events on the player, the pain
##     rose, and StrainCue's pain edge shows. Monsters frozen again and the player healed (range_heal) after. Low
##     stamina isn't tried: running burns about 1% a turn, too slow for this run (aim_tests covers the cue).
## Strikes go through main's own code (AimController.strike_action, main._queue_act) with the crosshair at the
## screen centre: headless has no captured mouse. A misfire isn't tried: nothing in the range fouls a gun (the sim
## test covers it). Uses this run's own CDDA folder, never the player's saves.
## Needs the DLL (build target fp3d-cdda) and the game data (../cdda, or --cdda=<folder>). ~3 min. From the repo
## root:
##   godot --headless --path client --script res://tests/combat_live_test.gd -- --live
## Exit code 0 = all passed.

const Main := preload("res://scripts/main.gd")
const TestDir := preload("res://tests/test_dir.gd")
const BOOT_TIMEOUT_MS := 300000
const OP_TIMEOUT_MS := 90000
const ASK_TIMEOUT_MS := 15000
const CHEST_M := 1.2        # aim this high over a creature's square (its body)
const HEAD_M := 1.6         # and this high for its head
const MAX_EVENTS := 4096    # events kept between _clear()s

var _failed := 0
var _main: Main
var _live: LiveSession
var _cp: CheatPanel
var _done := {}       # op id -> error ("" = done), from LiveSession.range_done
var _answered := 0
var _events: Array[Dictionary] = []
var _shots := 0       # AimController.shot_went
var _swings: Array = []        # [uid, hit] per HitFeedback.swing_resolved
var _techniques: Array = []    # technique names per HitFeedback.technique_used
var _blast_live := 0           # ExplosionView.live_count() at the end of a frame that brought an explosion event
var _blast_shake := 0.0        # and its shake_strength()


func _initialize() -> void:
	_run()


func _run() -> void:
	if not "--live" in OS.get_cmdline_user_args():
		_check(false, "run with -- --live (main takes its mode from the command line)")
		_finish()
		return
	_check(LiveSession.test_range_available(), "the bridge has the test range")
	if _failed > 0:
		_finish()
		return
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Main
	_main.cdda_user_dir = TestDir.global("cdda-combat")
	root.add_child(_main)
	await process_frame
	_live = _main.live
	_cp = _main.cheat_panel
	_live.range_done.connect(func(id: int, err: String) -> void: _done[id] = err)
	_live.events_arrived.connect(_on_events)
	_main.aim.shot_went.connect(func() -> void: _shots += 1)
	_main.aim.hits.swing_resolved.connect(func(uid: int, hit: bool) -> void: _swings.append([uid, hit]))
	_main.aim.hits.technique_used.connect(func(_uid: int, t: String, _f: int) -> void: _techniques.append(t))
	var button := _find_button(_main.main_menu, "Test range") if _main.main_menu != null else null
	_check(button != null, "the main menu shows the Test range button")
	if button == null:
		_finish()
		return
	button.pressed.emit()
	var t0 := Time.get_ticks_msec()
	var up := func() -> bool: return (_live.state == "running" and _main.world.snapshot != null
			and _cp.tables != null)
	_check(await _until(up, BOOT_TIMEOUT_MS, true), "the range runs (%.0f s, state %s %s)"
			% [(Time.get_ticks_msec() - t0) / 1000.0, _live.state, _live.error])
	if _live.state != "running":
		_finish()
		return
	if _main.view_mode != "first":
		_main._set_view("first")   # the eyes' camera aims (not saved: the player's view setting stays)
	var kits := _live.kits_given()
	_check(_live.give_test_kit(), "test kit asked for")
	_live.queue_action("pause")
	var kit_in := func() -> bool: return _live.kits_given() > kits
	_check(await _until(kit_in, OP_TIMEOUT_MS, true), "the test kit arrived")
	if not _live.range_info().get("ai_frozen", false):
		_check(await _op(func() -> void: _cp.set_frozen(true), "Freeze") == "", "monsters frozen")
	_cp.hour.value = 12
	_check(await _op(_cp.set_time, "Time 12:00") == "", "time set to noon")
	if _main.key_menu.visible:
		_main.key_menu.close()
	if DisplayServer.get_name() != "headless":   # a real screen captures the mouse only in the focused window
		DisplayServer.window_move_to_foreground()
		var focused := await _until(func() -> bool: return DisplayServer.window_is_focused(), 5000, false)
		_check(focused, "the game window has the focus (a real-screen run needs it: else the mouse isn't captured)")
	if _live.state == "running":
		await _hand_carry_live()
	if _live.state == "running":
		await _hand_door_live()
	if _live.state == "running":
		await _gun_live()
	if _live.state == "running":
		await _hand_gun_live()
	if _live.state == "running":
		await _gun_modes_live()
	if _live.state == "running":
		await _hand_tool_live()
	if _live.state == "running":
		await _hand_use_live()
	var all := not "--hands-only" in OS.get_cmdline_user_args()   # a real-screen run of the mouse hands alone
	if all and _live.state == "running":
		await _reach_live()
	if all and _live.state == "running":
		await _melee_live()
	if all and _live.state == "running":
		await _smash_live()
	if all and _live.state == "running":
		await _explosion_live()
	if all and _live.state == "running":
		await _pain_live()
	if _live.state == "running":
		await _hand_arm_live()   # last: the thrown grenade goes off a few turns later
	if _live.state != "running":
		_check(false, "the game kept running (%s %s)" % [_live.state, _live.error])
	await _stop()
	_finish()


## 1 and 2: wield the Glock, fire at a zombie three squares ahead, reload.
func _gun_live() -> void:
	if not await _wield("glock", "glock_19"):
		return
	var gun := func() -> Dictionary: return _main.world.snapshot.player_gun
	var rounds0: int = gun.call().get("rounds", -1)
	var target := _ahead(3, 0)
	if not await _spawn_zombie(target):
		return
	await _face(target, CHEST_M)
	_clear()
	var shots0 := _shots
	root.push_input(_key_of(&"cdda_fire"))
	var aiming := func() -> bool: return _main.request_ui.target_widget() != null
	if not await _until(aiming, ASK_TIMEOUT_MS, false):
		_check(false, "F: CDDA asks for a target (%s)" % [_live.request])
		return
	root.push_input(_key_of(&"cdda_fire"))   # aiming: F fires at the screen centre
	var fired := func() -> bool: return _shots > shots0 and gun.call().get("rounds", -1) < rounds0
	var ok := await _until(fired, OP_TIMEOUT_MS, false)
	await _until(aiming, 3000, false)   # CDDA aims again after a shot (its "aim after firing" option)
	if aiming.call():
		root.push_input(_esc_key())   # Esc stops aiming
	ok = await _until(_in_loop, ASK_TIMEOUT_MS, false) and ok
	var me := _main.aim.hits.player_uid()
	var flew := _events.filter(func(e: Dictionary) -> bool:
			return e.get("kind") == "projectile" and int(e.get("uid", 0)) == me)
	var hurt := _events.filter(func(e: Dictionary) -> bool:
			return e.get("kind") == "damage" and int(e.get("uid", 0)) != me)
	_check(ok and _shots == shots0 + 1 and flew.size() == 1,
			"F, F: the Glock fires at the zombie ahead (one kick, %d projectile(s) from the player, rounds %d -> %d, %s)"
			% [flew.size(), rounds0, gun.call().get("rounds", -1), "hit" if not hurt.is_empty() else "missed"])
	var rounds1: int = gun.call().get("rounds", -1)
	root.push_input(_key_of(&"cdda_reload"))
	var asked_or_done := func() -> bool:
		return (_main.request_ui.is_showing() and _main.request_ui.widget is ListRequestWidget) \
				or gun.call().get("rounds", -1) != rounds1
	await _until(asked_or_done, ASK_TIMEOUT_MS, false)
	var listed := _main.request_ui.is_showing() and _main.request_ui.widget is ListRequestWidget
	if listed:
		_answered = int(_live.request.get("id", 0))   # answered by Enter, not by _answer_prompt
		root.push_input(_enter_key())   # the first magazine CDDA offers
	var reloaded := func() -> bool: return gun.call().get("rounds", -1) not in [rounds1, 0, -1] and _in_loop()
	_check(await _until(reloaded, OP_TIMEOUT_MS, true), "R: the Glock reloads (%s, rounds %d -> %d)"
			% ["CDDA asked which magazine" if listed else "no list", rounds1, gun.call().get("rounds", -1)])


## 2a, simpler aiming (user, 2026-12-01): the Glock wielded, its hand's button (RMB: the main hand, the right). With
## the zombie ahead in sight: a click fires one round at once; held, it aims (CDDA's AIM answered, steadying) and an
## LMB click meanwhile fires nothing (the other hand's); let go, it fires one round; held, Esc cancels it: no round;
## RAPID_CLICKS quick clicks fire with nothing left open after (the aiming prompt once stayed open). In the basement
## under the hub's stairs (nothing in sight: CDDA doesn't aim again) quick clicks fire too. Each time back in the
## main loop, the rounds gone matching the shots, nothing open after. The clicks go in through Input as a real
## mouse's do (_mouse). On a real screen the mouse stays captured and the viewport is saved (--shots=).
func _hand_gun_live() -> void:
	await _face(_ahead(3, 0), CHEST_M)
	var plan: Array = _main._hand_plan(HandButtons.AIM_BUTTON)
	var click := await _gun_button("click", "")
	_check(plan[0] == "aim" and click["ok"] and click["kicks"] == 1,
			"hands: a click of the gun's button (RMB) fires one round at once, nothing open after (%s, plan %s)"
			% [click, plan])
	var held := await _gun_button("hold", "hand_aim")
	_check(held["ok"] and held["kicks"] == 1 and held["steadied"] > 0 and held["lmb"] == 0,
			("hands: RMB held aims (CDDA's AIM %d time(s)), an LMB click meanwhile fires nothing, letting go fires one "
			+ "round, nothing open after (%s)") % [held["steadied"], held])
	_check(held["pose"]["up"] > 0 and held["pose"]["down"] == 0 and held["steadied"] >= 2 and held["pose"]["dot"] == 0
			and held["pose"]["outline"] == 0,
			("hands: RMB held, the gun comes up into its aim pose and stays there through CDDA's %d AIM steps till let "
			+ "go, the cross steady and nothing outlined under it (frames up %d, down %d, dot %d, outlined %d)")
			% [held["steadied"], held["pose"]["up"], held["pose"]["down"], held["pose"]["dot"], held["pose"]["outline"]])
	var enter := await _gun_button("enter", "")
	_check(enter["ok"] and enter["kicks"] == 0,
			"hands: RMB held, Enter fires the hidden aiming: one round, letting go after fires no second (%s)" % [enter])
	for k: String in ["menu", "focus"]:
		var cut := await _gun_button(k, "")
		_check(cut["ok"] and cut["kicks"] == 0,
				"hands: RMB held, %s, then let go: no round, the aiming over, nothing open after (%s)"
				% ["F1 opened" if k == "menu" else "the window lost focus", cut])
	var esc := await _gun_button("esc", "")
	_check(esc["ok"] and esc["kicks"] == 0, "hands: RMB held, Esc cancels the aiming: no round, nothing open after (%s)"
			% [esc])
	var rapid := await _gun_button("rapid", "")
	_check(rapid["ok"] and rapid["kicks"] >= 1 and rapid["kicks"] <= RAPID_CLICKS,
			"hands: %d quick clicks fire %d round(s), the aiming never stays open (%s)" % [RAPID_CLICKS, rapid["kicks"],
			rapid])
	var me0: Vector3i = _main.world.snapshot.player_pos
	var back0 := _ahead(3, 0)
	if await _to_basement(me0):
		await _face(_ahead(4, 0), 1.0)
		var alone := await _gun_button("rapid", "hand_aim_basement")
		_check(alone["ok"] and alone["kicks"] >= 1 and alone["kicks"] <= RAPID_CLICKS,
				"hands: nothing in sight (CDDA doesn't aim again), quick clicks fire %d round(s), nothing open after (%s)"
				% [alone["kicks"], alone])
	if _main.world.snapshot.player_pos == me0 or await _teleport(me0):
		await _eyes_there()
		await _face(back0, CHEST_M)


## Slice 3, part 2 (the user, 2026-12-01): fire modes and an off-hand gun by the mouse. The SCAR-L wielded: RMB held
## aims, the wheel highlights its next mode (the bubble by the gun shows it), MMB picks it (CDDA switches at once, no
## menu: SET_MODE), let go fires in it. Then a Glock 17 (spawned, reloaded) in the main hand and the kit's Glock 19
## (reloaded) in the off hand, a fresh zombie ahead: both held aim both, RMB let go fires the 17, LMB let go then fires
## the 19 from that same aim (FIRE_OTHER); LMB alone fires the 19 (fp3d_fire_off). The 19 is put away after. (Pistols:
## CDDA's off-hand list has one-handed items only, and the 870 is two-handed for the test character.)
func _gun_modes_live() -> void:
	if not await _wield("scar", "scar_l"):
		return
	await _face(_ahead(3, 0), CHEST_M)
	var gun := func() -> Dictionary: return _main.world.snapshot.player_gun
	var modes: Array = gun.call().get("modes", [])
	var mode0 := str(gun.call().get("mode_id", ""))
	_check(modes.size() >= 2 and mode0 != "", "modes: the SCAR-L's fire modes (%s, now %s)" % [modes, mode0])
	if modes.size() < 2:
		return
	var aiming := func() -> bool: return _main.request_ui.target_widget() != null
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await _until(aiming, ASK_TIMEOUT_MS, false)
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, true)
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, false)
	await process_frame
	var want: String = _main.gun_modes.lit("main")
	var lit_text: String = _main.gun_bubble.text_of("right")
	await _shot("gun_mode_bubble")   # (--shots: the bubble by the gun, the wheel's highlight in it)
	var name := GunModes.name_of(modes, want)
	await _mouse(MOUSE_BUTTON_MIDDLE, true)
	await _mouse(MOUSE_BUTTON_MIDDLE, false)
	var seen := {}   # the request's gun_mode while aiming (absent from an older bridge)
	var switched := await _until(func() -> bool:   # still aiming, the bubble names the new mode (so does the request,
			# when it carries the gun's mode)
			seen["mode"] = _live.request.get("gun_mode")
			return aiming.call() and _main._aim_hold and _main.gun_bubble.text_of("right") == name \
					and str(_live.request.get("gun_mode", want)) == want, OP_TIMEOUT_MS, false)
	var rounds0: int = gun.call().get("rounds", -1)
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	await _until(func() -> bool: return _in_loop() and not _main._aim_hold, OP_TIMEOUT_MS, false)
	var now_in := await _until(func() -> bool: return str(gun.call().get("mode_id", "")) == want, OP_TIMEOUT_MS, false)
	var spent: int = rounds0 - int(gun.call().get("rounds", -1))
	_check(want != "" and want != mode0 and switched and now_in and spent >= 1 and lit_text.contains("(%s)" % InputActions.key_of(&"gun_mode_pick"))
			and _main.gun_bubble.text_of("right") == name and not _main.request_ui.is_showing(),
			("modes: RMB held, the wheel highlights %s (bubble \"%s\"), MMB switches to it with no menu (%s, the "
			+ "request's mode %s), let go fires in it (%d round(s), mode now %s: %s); the bubble then shows \"%s\" (a panel: %s)")
			% [want, lit_text, switched, seen.get("mode"), spent, gun.call().get("mode_id"), now_in, _main.gun_bubble.text_of("right"),
			_main.request_ui.is_showing()])
	await _two_guns_live()


## _gun_modes_live's second half: the two Glocks (see there).
func _two_guns_live() -> void:
	var g17 := _cp.tables.index_of("itype", "glock_17")
	if g17 < 0:
		print("  (two guns not tried: no glock_17 in this game's data)")
		return
	# the kit's 19 first (low: it takes a 10-round magazine), then the 17 (only the kit's 17-round magazine fits it)
	if not await _wield("glock", "glock_19"):
		return
	if int(_main.world.snapshot.player_gun.get("rounds", -1)) < 3 and not await _reload_wielded():
		return   # (the off hand's 19 fires twice below)
	if await _op_id(_live.range_spawn_item(g17, 1, _main.world.snapshot.player_pos), "Spawn glock_17") != "":
		_check(false, "two guns: a Glock 17 at the feet")
		return
	if not await _wield("duty", "glock_17") or not await _reload_wielded() or not await _hold_off("carry pistol", "glock_19"):
		return
	var main_gun := func() -> int: return int(_main.world.snapshot.player_gun.get("rounds", -1))
	var off_gun := func() -> int:
		var o: Variant = _main.world.snapshot.get("player_offhand_gun")
		return int((o as Dictionary).get("rounds", -1)) if o is Dictionary else -1
	var off_vm: WeaponViewmodel = _main.off_viewmodel
	var vm: WeaponViewmodel = _main.viewmodel
	var drawn := await _until(func() -> bool: return off_vm.shape == "pistol" and off_vm.is_visible_in_tree(),
			OP_TIMEOUT_MS, false)
	_check(drawn and vm.shape == "pistol" and signf(off_vm.rest().x) == -signf(vm.rest().x),
			"two guns: the off hand's 19 drawn in first person on the other side (%s, %s at %.2f; the 17 at %.2f)"
			% [drawn, off_vm.shape, off_vm.rest().x, vm.rest().x])
	await _shot("two_guns_held")   # (--shots: both pistols, one each side)
	var target := _ahead(4, 0)
	if _main.world.snapshot.creature_at(target) == null and not await _spawn_zombie(target):
		return
	await _face(target, CHEST_M)
	var aiming := func() -> bool: return _main.request_ui.target_widget() != null
	var m0: int = main_gun.call()
	var o0: int = off_gun.call()
	var other0: int = _main.aim_other_shots
	var k0 := [vm.kicks, off_vm.kicks]
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await _until(aiming, ASK_TIMEOUT_MS, false)
	var other: Variant = _live.request.get("other")
	var offered: bool = other is Dictionary and str(_live.request.get("gun_mode", "DEFAULT")) == "DEFAULT" \
			and str((other as Dictionary).get("gun_mode", "DEFAULT")) == "DEFAULT"   # (both pistols semi-auto)
	await _shot("two_guns_aim")
	await _mouse(MOUSE_BUTTON_LEFT, true)
	await create_timer(0.4).timeout
	await _mouse(MOUSE_BUTTON_RIGHT, false)   # the 17 fires; CDDA aims on with it (the zombie still in sight)
	await _until(func() -> bool: return main_gun.call() < m0, OP_TIMEOUT_MS, false)
	await create_timer(0.4).timeout
	await _mouse(MOUSE_BUTTON_LEFT, false)    # the 19 fires from that aim
	await _until(func() -> bool: return _main.aim_other_shots > other0 and off_gun.call() < o0, OP_TIMEOUT_MS, false)
	var back := await _until(func() -> bool: return _in_loop() and not _main._aim_hold, OP_TIMEOUT_MS, false)
	var stray := await _until(_main.request_ui.is_showing, 2000, false)
	if stray:
		root.push_input(_esc_key())
	_check(offered and back and not stray and m0 - main_gun.call() == 1 and o0 - off_gun.call() == 1
			and _main.aim_other_shots == other0 + 1,
			("two guns: RMB and LMB held aim both (the request names the other gun: %s); RMB let go fires the "
			+ "Glock 17 (%d -> %d), LMB let go then the off hand's 19 from the same aim (%d -> %d), nothing open after")
			% [offered, m0, main_gun.call(), o0, off_gun.call()])
	await _until(func() -> bool: return vm.kicks > k0[0] and off_vm.kicks > k0[1], 2000, false)   # (the rounds' events)
	_check(vm.kicks == k0[0] + 1 and off_vm.kicks == k0[1] + 1,
			"two guns: each shot kicks its own gun in first person (the 17 %d -> %d, the 19 %d -> %d)"
			% [k0[0], vm.kicks, k0[1], off_vm.kicks])
	var o1: int = off_gun.call()
	var m1: int = main_gun.call()
	var k1 := [vm.kicks, off_vm.kicks]
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _mouse(MOUSE_BUTTON_LEFT, true)
	await _mouse(MOUSE_BUTTON_LEFT, false)
	await _until(func() -> bool: return off_gun.call() < o1, OP_TIMEOUT_MS, false)
	var back2 := await _until(func() -> bool: return _in_loop() and not _main._aim_hold, OP_TIMEOUT_MS, false)
	var stray2 := await _until(_main.request_ui.is_showing, 2000, false)
	if stray2:
		root.push_input(_esc_key())
	_check(back2 and not stray2 and o1 - off_gun.call() == 1 and main_gun.call() == m1
			and _main.gun_bubble.text_of("left") != "",
			"two guns: an LMB click fires the off hand's 19 alone (%d -> %d), the 17 untouched; its bubble shows \"%s\""
			% [o1, off_gun.call(), _main.gun_bubble.text_of("left")])
	await _until(func() -> bool: return off_vm.kicks > k1[1], 2000, false)
	_check(vm.kicks == k1[0] and off_vm.kicks == k1[1] + 1,
			"two guns: the LMB shot kicks the 19 only (the 17 %d -> %d, the 19 %d -> %d)" % [k1[0], vm.kicks, k1[1], off_vm.kicks])
	await _aimed_off_shot(off_gun, main_gun, target)


## The off hand's 19 aimed and fired by CDDA's aim-and-shoot (the 1-9 keys' AIMED_SHOT: it aims over turns, then
## fires): the 19 kicks once when its round goes, the 17 not at all.
func _aimed_off_shot(off_gun: Callable, main_gun: Callable, target: Vector3i) -> void:
	var vm: WeaponViewmodel = _main.viewmodel
	var off_vm: WeaponViewmodel = _main.off_viewmodel
	if _main.world.snapshot.creature_at(target) == null and not await _spawn_zombie(target):
		return
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var o0: int = off_gun.call()
	var m0: int = main_gun.call()
	var k0 := [vm.kicks, off_vm.kicks]
	_live.queue_action("fp3d_fire_off")
	if not await _until(func() -> bool: return _main.request_ui.target_widget() != null, ASK_TIMEOUT_MS, false):
		_check(false, "two guns: H's 19 aims for an aimed shot (%s)" % [_live.request])
		return
	var tw := _main.request_ui.target_widget()
	var i := tw.actions.find("AIMED_SHOT")
	if i < 0:
		_check(false, "two guns: CDDA offers AIMED_SHOT for the off hand's 19 (%s)" % [tw.actions])
		root.push_input(_esc_key())
		return
	tw.press(i)
	await _until(func() -> bool: return off_gun.call() < o0, OP_TIMEOUT_MS, false)
	await _until(func() -> bool: return off_vm.kicks > k0[1], 2000, false)
	# CDDA aims on after the shot (unless the client's late cancel closed it): Esc only for a target request still up
	if await _until(func() -> bool: return _main.request_ui.target_widget() != null, 2000, false) \
			and _main.request_ui.target_widget() != null:
		root.push_input(_esc_key())
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	_check(o0 - off_gun.call() == 1 and main_gun.call() == m0 and off_vm.kicks == k0[1] + 1 and vm.kicks == k0[0],
			"two guns: the 19's aim-and-shoot (AIMED_SHOT) kicks the 19 once when it fires, not the 17 (19 %d -> %d, "
			% [o0, off_gun.call()] + "kicks 17 %d -> %d, 19 %d -> %d)" % [k0[0], vm.kicks, k0[1], off_vm.kicks])
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	_live.queue_action("fp3d_stow_off")
	var stowed := func() -> bool: return off_gun.call() == -1 and _in_loop()
	_check(await _until(stowed, OP_TIMEOUT_MS, true), "two guns: the 19 put away (the off hand free again)")
	var undrawn := await _until(func() -> bool: return off_vm.shape == "", 2000, false)
	_check(undrawn and not _main.request_ui.is_showing(),
			"two guns: the off hand's gun no longer drawn (%s; a panel open: %s)" % [off_vm.shape, _main.request_ui.is_showing()])


## R with a gun wielded (CDDA's first magazine if it asks); true once it holds more rounds than before.
func _reload_wielded() -> bool:
	var gun := func() -> Dictionary: return _main.world.snapshot.player_gun
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var rounds1: int = gun.call().get("rounds", -1)
	root.push_input(_key_of(&"cdda_reload"))
	var asked_or_done := func() -> bool:
		return (_main.request_ui.is_showing() and _main.request_ui.widget is ListRequestWidget) \
				or gun.call().get("rounds", -1) != rounds1
	await _until(asked_or_done, ASK_TIMEOUT_MS, false)
	if _main.request_ui.is_showing() and _main.request_ui.widget is ListRequestWidget:
		_answered = int(_live.request.get("id", 0))
		root.push_input(_enter_key())
	var more := func() -> bool: return int(gun.call().get("rounds", -1)) > rounds1 and _in_loop()
	var ok := await _until(more, OP_TIMEOUT_MS, true)
	_check(ok, "R: the wielded gun reloads (%d -> %d)" % [rounds1, gun.call().get("rounds", -1)])
	return ok


## fp3d_hold_off, then the item whose list name holds `name` (CDDA's list of one-handed items), Enter; true once the
## snapshot has an off-hand gun.
func _hold_off(name: String, itype: String) -> bool:
	var held := func() -> bool:
		var o: Variant = _main.world.snapshot.get("player_offhand_gun")
		return o is Dictionary and int((o as Dictionary).get("type", 0)) == _cp.tables.index_of("itype", itype)
	if held.call():
		return true
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	_live.queue_action("fp3d_hold_off")
	var asked := func() -> bool: return _main.request_ui.is_showing() and _main.request_ui.widget is ListRequestWidget
	if not await _until(asked, ASK_TIMEOUT_MS, false):
		_check(false, "H: CDDA asks what to hold in the off hand (%s)" % [_live.request])
		return false
	var w := _main.request_ui.widget as ListRequestWidget
	var pick := ""
	for it: Dictionary in w.items:
		var n := str(it.get("plain", ""))
		if pick.is_empty() and it.get("enabled", false) and n.to_lower().contains(name) \
				and not n.to_lower().contains("magazine"):
			pick = n
	if pick.is_empty():
		var seen := w.items.slice(0, 40).map(func(it: Dictionary) -> String:
				return "%s%s" % [str(it.get("plain", "")).left(40), "" if it.get("enabled", false) else " (off)"])
		_check(false, "H: the off-hand list has a %s (%d entries: %s)" % [name, w.items.size(), seen])
		root.push_input(_esc_key())
		return false
	_answered = int(_live.request.get("id", 0))
	w.set_filter(pick)
	root.push_input(_enter_key())
	var ok := await _until(held, OP_TIMEOUT_MS, true)
	_check(ok, "H: \"%s\" held in the off hand" % pick)
	await _until(_in_loop, ASK_TIMEOUT_MS, true)
	return ok


const RAPID_CLICKS := 3   # (the Glock may hold only 10 after R: the hand checks spend 3 + 2 x this at most;
						# _gun_modes_live reloads it before it fires again)


## The gun's button (RMB) the `kind` way: "click" (down, up), "hold" (down till CDDA's AIM was answered, an LMB click,
## a second, then up), "esc" (down till aiming, Esc, up), "enter" / "menu" / "focus" (down till aiming, then Enter,
## F1 opened or the window's focus lost, up a moment later) or "rapid" (RAPID_CLICKS clicks 120 ms apart). Then back in
## the main loop, the hand's aiming over, and nothing showing for a few seconds. `ok`: back, nothing after, the rounds
## gone = the shots, the mouse captured while aiming (real screen). `shot`: a name to save the viewport under while
## aiming, "" for none.
func _gun_button(kind: String, shot: String) -> Dictionary:
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var gun := func() -> Dictionary: return _main.world.snapshot.player_gun
	var rounds0: int = gun.call().get("rounds", -1)
	var shots0 := _shots
	var steadies0: int = _main.aim_steadies
	var refires0: int = _main.aim_refires
	var aiming := func() -> bool: return _main.request_ui.target_widget() != null
	var modes := [Input.mouse_mode]
	var lmb := 0
	var panel := false   # CDDA's aiming panel drawn while the button aims (the user: only the crosshair)
	# held: each frame from the gun's first coming up till RMB is let go, is it in its aim pose? (it once flickered
	# down between CDDA's target requests, one per AIM step: the user, 2026-12-07)
	# and the aiming look with it: the cross (not the look-around dot) and no outline under it, through the AIM steps
	# too (the cross and the outline blinked at each one: the user, 2026-12-21)
	var pose := {"up": 0, "down": 0, "dot": 0, "outline": 0}
	var watch := func() -> void:
		if _main.viewmodel.aimed:
			pose["up"] += 1
		elif pose["up"] > 0:
			pose["down"] += 1
		if pose["up"] > 0 and not _main.aim.crosshair.show_cross:
			pose["dot"] += 1
		if pose["up"] > 0 and _main.hover_on:
			pose["outline"] += 1
	match kind:
		"click":
			await _mouse(MOUSE_BUTTON_RIGHT, true)
			await _mouse(MOUSE_BUTTON_RIGHT, false)
			await _until(func() -> bool: return _shots > shots0, OP_TIMEOUT_MS, false)
		"hold":
			process_frame.connect(watch)
			await _mouse(MOUSE_BUTTON_RIGHT, true)
			await _until(func() -> bool: return aiming.call() and _main.aim_steadies > steadies0, OP_TIMEOUT_MS, false)
			modes.append(Input.mouse_mode)
			panel = _main.request_ui.panel_drawn()
			if shot != "":
				await _shot(shot)
			await _mouse(MOUSE_BUTTON_RIGHT, true)   # a repeated press while held (a mouse's own repeat): no new aim
			await _mouse(MOUSE_BUTTON_LEFT, true)
			await _mouse(MOUSE_BUTTON_LEFT, false)
			await create_timer(1.0).timeout
			lmb = _shots - shots0
			process_frame.disconnect(watch)
			await _mouse(MOUSE_BUTTON_RIGHT, false)
			await _until(func() -> bool: return _shots > shots0 + lmb, OP_TIMEOUT_MS, false)
		"esc":
			await _mouse(MOUSE_BUTTON_RIGHT, true)
			await _until(aiming, ASK_TIMEOUT_MS, false)
			root.push_input(_esc_key())
			await _until(func() -> bool: return not aiming.call(), ASK_TIMEOUT_MS, false)
			await _mouse(MOUSE_BUTTON_RIGHT, false)
		"enter", "menu", "focus":
			await _mouse(MOUSE_BUTTON_RIGHT, true)
			await _until(aiming, ASK_TIMEOUT_MS, false)
			if kind == "enter":
				var e := InputEventKey.new()
				e.keycode = KEY_ENTER
				e.physical_keycode = KEY_ENTER
				e.pressed = true
				root.push_input(e)
			elif kind == "menu":
				_main.key_menu.open()
			else:
				_main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
			await create_timer(0.5).timeout
			await _mouse(MOUSE_BUTTON_RIGHT, false)
			await create_timer(1.0).timeout
			if kind == "menu":
				_main.key_menu.close()
			elif kind == "focus":
				_main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		"rapid":
			for i in RAPID_CLICKS:
				await _mouse(MOUSE_BUTTON_RIGHT, true)
				await _mouse(MOUSE_BUTTON_RIGHT, false)
				await create_timer(0.12).timeout
	var back := await _until(func() -> bool: return _in_loop() and not _main._aim_hold, OP_TIMEOUT_MS, false)
	var stray := await _until(_main.request_ui.is_showing, 3000, false)   # CDDA's aiming again left open, say
	var what := "%s request" % _live.request.get("kind", "") if stray else "none"
	if stray:
		root.push_input(_esc_key())
		await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var spent := func() -> int: return rounds0 - int(gun.call().get("rounds", -1))
	await _until(func() -> bool: return spent.call() == _shots - shots0, 3000, false)
	var real := DisplayServer.get_name() != "headless"
	var captured := modes.all(func(m: int) -> bool: return m == Input.MOUSE_MODE_CAPTURED)
	var fired: int = 1 if kind == "enter" else _shots - shots0   # (Enter's FIRE is CDDA's own: no kick)
	return {"ok": back and not stray and not panel and spent.call() == fired and (captured or not real),
			"kicks": _shots - shots0, "rounds": [rounds0, gun.call().get("rounds", -1)], "lmb": lmb,
			"steadied": _main.aim_steadies - steadies0, "refired": _main.aim_refires - refires0, "back": back,
			"after": what, "modes": modes, "panel": panel, "pose": pose}


## Teleports the player onto free floor beside the foot of the hub's stairs down (the basement: nothing in sight);
## the range's teleport may set you down a step off. True once on that level, the eyes there.
func _to_basement(me0: Vector3i) -> bool:
	var foot: Variant = _ter_near(_cp.tables.index_of("ter", "t_stairs_up"), me0 + Vector3i(0, 0, -1), 40)
	var stands: Array[Vector3i] = []
	if foot is Vector3i:
		for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]:
			var q: Vector3i = foot + d
			if _main.world.catalog.style_for(_ter_at(q)).kind == TerrainCatalog.Kind.FLOOR \
					and _main.world.snapshot.creature_at(q) == null:
				stands.append(q)
	if stands.is_empty() or not _live.can_teleport():
		_check(false, "hands: a basement square to fire from (stairs foot %s, %s)" % [foot, _live.can_teleport()])
		return false
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _op_id(_live.cheat_teleport(stands[0]), "Teleport to %s" % stands[0])
	var down := func() -> bool: return _main.world.snapshot.player_pos.z == stands[0].z and _in_loop()
	var ok := await _until(down, OP_TIMEOUT_MS, true)
	_check(ok, "hands: teleported into the basement (%s, asked %s)" % [_main.world.snapshot.player_pos, stands[0]])
	if ok:
		await _eyes_there()
	return ok


## Waits (5 s at most) until the eyes stand over the player's square: after a teleport they glide there.
func _eyes_there() -> void:
	var there := func() -> bool:
		var cam := _main.get_viewport().get_camera_3d()
		var d := _main.world.coords.ms_center_to_world(_main.world.snapshot.player_pos) - cam.global_position
		return Vector2(d.x, d.z).length() < 0.2
	await _until(there, 5000, false)


## 0 (mouse slice 2b): both hands empty, a rock and a stick in front: RMB held on the rock carries it, LMB held on the
## stick carries that too. Esc puts both back: each lies once where it lay, shown, not taken, nothing sent to CDDA.
## Carried again: facing the square to the left, letting go of RMB puts the rock there, then facing the one to the
## right, letting go of LMB puts the stick there. Each let-go is one item's take and drop by CDDA; the other hand
## keeps its item meanwhile. On a real screen the two carried items are saved as hand_carry_two.png.
func _hand_carry_live() -> void:
	var held: Dictionary = _main.hud_data.held
	if held.get("main") != null or held.get("off") != null:
		_check(false, "hands 2b: both hands empty to begin (%s)" % [held])
		return
	var me0: Vector3i = _main.world.snapshot.player_pos
	var back0 := _ahead(3, 0)
	var rock := _cp.tables.index_of("itype", "rock")
	var stick := _cp.tables.index_of("itype", "stick")
	if stick < 0:
		stick = rock
	var from := {"rock": _ahead(1, -1), "stick": _ahead(1, 1)}
	var to := {"rock": _ahead(0, -1), "stick": _ahead(0, 1)}
	var types := {"rock": rock, "stick": stick}
	var uids := {}
	for k: String in ["rock", "stick"]:
		_check(await _op_id(_live.range_spawn_item(types[k], 1, from[k]), "Spawn %s" % k) == "", "a %s at %s" % [k, from[k]])
		var lies := func() -> bool: return _item_on(from[k], types[k]) > 0 \
				and not _main.world.item_slot(_item_on(from[k], types[k])).is_empty()
		await _until(lies, OP_TIMEOUT_MS, true)
		uids[k] = _item_on(from[k], types[k])
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _eyes_there()   # the camera still glides into the eyes after the boot
	var first := await _grab_pair(uids)
	_check(first["ok"], "hands 2b: RMB held carries the rock, LMB held then the stick too (%s of %s)" % [first, uids])
	await _face_point(_main.world.coords.ms_center_to_world(to["rock"]))
	await _shot("hand_carry_two")
	var acts0: int = _main.grab.hands.actions.pending_count()
	root.push_input(_esc_key())
	await _mouse(MOUSE_BUTTON_RIGHT, false)   # the buttons let go after Esc: nothing to let go of
	await _mouse(MOUSE_BUTTON_LEFT, false)
	await create_timer(1.0).timeout   # anything sent by mistake would land meanwhile
	var lying := [_count_on(from["rock"], rock), _count_on(from["stick"], stick), _count_on(to["rock"], rock),
			_count_on(to["stick"], stick)]
	var same: bool = _item_on(from["rock"], rock) == uids["rock"] and _item_on(from["stick"], stick) == uids["stick"]
	var shown: bool = not _main.world.hidden_items.has(uids["rock"]) and not _main.world.hidden_items.has(uids["stick"])
	var taken: bool = _carried(uids["rock"]) or _carried(uids["stick"])
	var sent: int = _main.grab.hands.actions.pending_count() - acts0
	_check(first["ok"] and not _main.grab.carrying() and lying == [1, 1, 0, 0] and same and shown and not taken
			and sent == 0 and _in_loop(),
			("hands 2b: both hands carrying, Esc puts both back: each lies once where it lay (%s), the same item (%s), "
			+ "shown (%s), not taken (%s), nothing sent (%d)") % [lying, same, shown, not taken, sent])
	var again := await _grab_pair(uids)
	var both: bool = again["ok"]
	await _face_point(_main.world.coords.ms_center_to_world(to["rock"]))
	await create_timer(GrabController.CLICK_MS / 1000.0 + 0.3).timeout   # held a while: a carry, not a click
	var drops := [str(_main.grab._carries["mouse_r"].drop)]
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	var rock_down := await _until(func() -> bool: return _item_on(to["rock"], rock) > 0 and _in_loop(), OP_TIMEOUT_MS, false)
	var stick_kept: bool = _main.grab.holds(HandButtons.LEFT) and not _main.grab.holds(HandButtons.RIGHT)
	drops.append(_main.grab.icon.text)
	await _face_point(_main.world.coords.ms_center_to_world(to["stick"]))
	drops.append(str(_main.grab._carries["mouse"].drop))
	await _mouse(MOUSE_BUTTON_LEFT, false)
	var stick_down := await _until(func() -> bool: return _item_on(to["stick"], stick) > 0 and _in_loop(), OP_TIMEOUT_MS,
			false)
	_check(both and rock_down and stick_kept and stick_down and not _main.grab.carrying(),
			("hands 2b: letting go of RMB puts the rock at %s (%s) while LMB keeps the stick (%s); letting go of LMB puts "
			+ "the stick at %s (%s); drops %s, rock at %s, stick at %s") % [to["rock"], rock_down, stick_kept, to["stick"],
			stick_down, drops, _item_on(from["rock"], rock), _item_on(from["stick"], stick)])
	if _main.grab.carrying():
		root.push_input(_esc_key())
	await _back_to(me0, back0)


## RMB held on the rock, then LMB held on the stick, each faced first (uids: "rock", "stick"): `ok` when both are
## carried, each in its button's hand; `plans` (_hand_plan per button), `held` (the uid each hand holds, -1 none),
## `rays` (the uid the crosshair's ray met before each press).
func _grab_pair(uids: Dictionary) -> Dictionary:
	var hands: Hands = _main.grab.hands
	var out := {"plans": [], "held": [], "rays": []}
	for k: String in ["rock", "stick"]:
		var button := HandButtons.RIGHT if k == "rock" else HandButtons.LEFT
		var slot := _main.world.item_slot(int(uids[k]))
		if slot.is_empty():
			break
		await _face_point(slot[3])
		(out["plans"] as Array).append(_main._hand_plan(button)[0])
		var cam := _main.get_viewport().get_camera_3d()
		var ray: Array = _main.grab.ray_from(cam, _main.get_viewport().get_visible_rect().size / 2.0)
		var on := hands.find_on_ray(ray[0], ray[1], LookRay.MAX_M)
		(out["rays"] as Array).append(int((on["item"] as ItemRef).uid) if on.get("item") is ItemRef else -1)
		await _mouse(MOUSE_BUTTON_RIGHT if k == "rock" else MOUSE_BUTTON_LEFT, true)
		var t: Dictionary = hands.holding(GrabController.hand_of(button))
		(out["held"] as Array).append(int((t["item"] as ItemRef).uid) if t.get("item") is ItemRef else -1)
	out["ok"] = out["plans"] == ["grab", "grab"] and out["held"] == [uids.get("rock"), uids.get("stick")] \
			and _main.grab.carrying_hands().size() == 2
	return out


## 0 (mouse slice 2b): a door held in one hand while the other carries. Beside the hub's closed door (from whichever
## straight side the crosshair meets its leaf): RMB held on the leaf grabs it; LMB held on a rock beside you carries
## that while RMB still holds the leaf. Facing the door, the mouse pushes the leaf (then pulls, if it won't go that
## way) until CDDA opens the door; the carried rock's hand counts none of that drag as a flick (it pushed the door:
## letting go then must not throw the rock). F1's "Dragging a door turns the view": on (the default), the first push
## turns the view too; then off, the rest of the drag holds it still; RMB let go (the leaf), the mouse turns it again
## while LMB still carries the rock; then back on. (Headless never captures the mouse, so the view never turns there:
## the camera's hold_look is checked instead.) Facing a free square, letting go of LMB puts the rock there, nothing
## held. On a real screen the view is saved as hand_door_carry.png. Then back where the player stood (the door stays
## open).
func _hand_door_live() -> void:
	var shut := _cp.tables.index_of("ter", "t_door_c")
	var open := _cp.tables.index_of("ter", "t_door_o")
	var rock := _cp.tables.index_of("itype", "rock")
	var me0: Vector3i = _main.world.snapshot.player_pos
	var back0 := _ahead(3, 0)
	var door: Variant = _ter_near(shut, me0, 30) if shut >= 0 else null
	if not door is Vector3i or open < 0 or rock < 0 or not _live.can_teleport():
		_check(false, "hands 2b: a closed door near the hub (%s), a rock and the teleport cheat" % [door])
		return
	var hands: Hands = _main.grab.hands
	var leaf_at := _main.world.coords.ms_center_to_world(door) + Vector3(0, 1.0, 0)
	var found := false
	var tried := []
	for d: Vector3i in [Vector3i(-1, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]:
		if not _floor_free(door + d):
			continue
		var went: Array = await _walk_beside(door, door + d)
		if not went[0]:
			tried.append([door + d, "not beside", went[1]])
			continue
		await _eyes_there()
		await _face_point(leaf_at)
		var cam := _main.get_viewport().get_camera_3d()
		var ray: Array = _main.grab.ray_from(cam, _main.get_viewport().get_visible_rect().size / 2.0)
		var on := hands.find_on_ray(ray[0], ray[1], LookRay.MAX_M)
		tried.append([_main.world.snapshot.player_pos, on.get("kind", "")])
		if on.get("kind") == "door":
			found = true
			break
	if not found:
		_check(false, "hands 2b: the door's leaf under the crosshair from beside it (%s, %s)" % [door, tried])
		await _back_to(me0, back0)
		return
	var here: Vector3i = _main.world.snapshot.player_pos
	var spots: Array[Vector3i] = []   # free floor around you, not the door's: where the rock lies, where it goes
	for d: Vector3i in [Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(1, 1, 0),
			Vector3i(-1, 1, 0), Vector3i(1, -1, 0), Vector3i(-1, -1, 0)]:
		var q: Vector3i = here + d
		if q != door and maxi(absi(q.x - door.x), absi(q.y - door.y)) >= 1 and _floor_free(q) and _count_on(q, rock) == 0:
			spots.append(q)
	if spots.size() < 2:
		_check(false, "hands 2b: two free squares beside you at the door (%s)" % [spots])
		await _back_to(me0, back0)
		return
	_check(await _op_id(_live.range_spawn_item(rock, 1, spots[0]), "Spawn rock") == "", "a rock at %s" % spots[0])
	var lies := func() -> bool: return _item_on(spots[0], rock) > 0 \
			and not _main.world.item_slot(_item_on(spots[0], rock)).is_empty()
	await _until(lies, OP_TIMEOUT_MS, true)
	var uid := _item_on(spots[0], rock)
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _face_point(leaf_at)
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	var on_leaf: bool = hands.holding("mouse_r").get("kind") == "door" and _main.grab.grabbed != null
	var slot := _main.world.item_slot(uid)
	if not slot.is_empty():
		await _face_point(slot[3])
	await _mouse(MOUSE_BUTTON_LEFT, true)
	var held: Dictionary = hands.holding("mouse")
	var both: bool = on_leaf and held.get("item") is ItemRef and (held["item"] as ItemRef).uid == uid \
			and hands.holding("mouse_r").get("kind") == "door"
	_check(both, "hands 2b: RMB holds the door's leaf, LMB then carries a rock too (leaf %s, LMB %s)" % [on_leaf, held.keys()])
	await _shot("hand_door_carry")
	await _face_point(leaf_at)
	var opened := false
	var flick := 0.0   # the fastest the rock's hand saw the mouse go during the drag (a flick: >= FLICK_PX_S)
	var carry: GrabController.Carry = _main.grab._carries["mouse"]
	var fp: FirstPersonCamera = _main.fp
	var real := DisplayServer.get_name() != "headless"
	var view := func() -> Vector2: return Vector2(fp.yaw, fp.pitch)
	var was: bool = _main.hud_settings.drag_turns_view   # hud.cfg is shared: put back as found (ui_tests check the default)
	_main.key_menu.set_option(&"drag_turns_view", true)   # on: the first push turns the view too
	var hold_on: bool = fp.hold_look.is_valid() and fp.hold_look.call()
	var v0: Vector2 = view.call()
	await _motion(Vector2(0, -40.0))
	flick = maxf(flick, _main.grab.flick_speed(Time.get_ticks_msec(), carry))
	var turned_on: bool = view.call() != v0
	_main.key_menu.set_option(&"drag_turns_view", false)   # off: the rest of the drag holds the view still
	var hold_off: bool = fp.hold_look.is_valid() and fp.hold_look.call()
	var v1: Vector2 = view.call()
	for way: float in [-40.0, 40.0]:   # push (the mouse forward), else pull
		for i in 12:
			await _motion(Vector2(0, way))
			flick = maxf(flick, _main.grab.flick_speed(Time.get_ticks_msec(), carry))
			if _ter_at(door) == open or _main.grab.hands.holding("mouse_r").is_empty():
				break
		if await _until(func() -> bool: return _ter_at(door) == open, 3000, false):
			opened = true
			break
	var still: bool = view.call() == v1
	await _mouse(MOUSE_BUTTON_RIGHT, false)   # the leaf let go: the view turns again, the rock still carried
	var hold_after: bool = fp.hold_look.is_valid() and fp.hold_look.call()
	var v2: Vector2 = view.call()
	await _motion(Vector2(12, 0))
	var turned_after: bool = view.call() != v2 and _main.grab.holds(HandButtons.LEFT)
	var off_now := not _main.hud_settings.drag_turns_view
	_main.key_menu.set_option(&"drag_turns_view", was)   # as found
	_check(off_now and _main.hud_settings.drag_turns_view == was and not hold_on and (turned_on or not real) and hold_off and (still or not real) and not hold_after
			and (turned_after or not real),
			("hands 2b: F1's \"Dragging a door turns the view\" (found %s, put back): on, a push turns the view (%s, hold %s); off, the view holds "
			+ "still while the door opens (%s, hold %s); RMB let go, the mouse turns it again with the rock carried (%s, "
			+ "hold %s)%s") % [was, turned_on, hold_on, still, hold_off, turned_after, hold_after,
			"" if real else " (headless: no captured mouse, so the turns aren't seen; the holds are)"])
	var spot: Vector3i = spots[1]
	await _face_point(_main.world.coords.ms_center_to_world(spot))
	await _mouse(MOUSE_BUTTON_LEFT, false)   # put down, not thrown: the drag was no flick
	var put := await _until(func() -> bool: return _item_on(spot, rock) > 0 and _in_loop(), OP_TIMEOUT_MS, false)
	var free := not _main.grab.holds(HandButtons.LEFT) and not _main.grab.holds(HandButtons.RIGHT) \
			and _main.grab.grabbed == null and not _main.grab.carrying()
	_check(both and opened and flick == 0.0 and put and free and _count_on(spots[0], rock) == 0,
			("hands 2b: dragging the leaf with the rock in the other hand opens the door (%s) and is no flick for the rock "
			+ "(%.0f px/s); RMB let go, then LMB puts the rock at %s (%s); nothing held (%s)") % [opened, flick, spot, put,
			free])
	await _back_to(me0, back0)


## Floor without furniture or a creature on it.
func _floor_free(q: Vector3i) -> bool:
	return _main.world.catalog.style_for(_ter_at(q)).kind == TerrainCatalog.Kind.FLOOR and _ter_at(q, true) <= 0 \
			and _main.world.snapshot.creature_at(q) == null


## Teleports to `stand` (the range's cheat sets you down a few steps off near some things), then walks up to beside
## `place`: [beside (one step from it, same level), the squares stood on].
func _walk_beside(place: Vector3i, stand: Vector3i) -> Array:
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var from: Vector3i = _main.world.snapshot.player_pos
	if from != stand:
		await _op_id(_live.cheat_teleport(stand), "Teleport to %s" % stand)
		await _until(func() -> bool: return _main.world.snapshot.player_pos != from and _in_loop(), ASK_TIMEOUT_MS, true)
	var path: Array[Vector3i] = [_main.world.snapshot.player_pos]
	var gap := func() -> Vector3i: return place - _main.world.snapshot.player_pos
	for i in 8:
		var g: Vector3i = gap.call()
		if g.z != 0 or maxi(absi(g.x), absi(g.y)) <= 1:
			break
		var at: Vector3i = _main.world.snapshot.player_pos
		_live.queue_action(Main.OCT_ACTIONS[Main.OCT_STEPS.find(Vector2i(signi(g.x), signi(g.y)))])
		await _until(func() -> bool: return _main.world.snapshot.player_pos != at and _in_loop(), ASK_TIMEOUT_MS, true)
		path.append(_main.world.snapshot.player_pos)
		if _main.world.snapshot.player_pos == at:   # the step not taken (into a fire, say: answered no)
			break
	var off: Vector3i = gap.call()
	return [off.z == 0 and maxi(absi(off.x), absi(off.y)) == 1, path]


## Back to `me0` (teleported unless there), the eyes there, facing `back0` at chest height.
func _back_to(me0: Vector3i, back0: Vector3i) -> void:
	if _main.world.snapshot.player_pos == me0 or await _teleport(me0):
		await _eyes_there()
		await _face(back0, CHEST_M)


## How many items of `itype` lie on square `sq` (the snapshot's handles).
func _count_on(sq: Vector3i, itype: int) -> int:
	var sm: Snapshot.Submap = _main.world.snapshot.submaps.get(CddaCoords.ms_to_sm(sq))
	if sm == null:
		return 0
	var n := 0
	var h := sm.handles
	for i in range(0, h.size() - Snapshot.HANDLE_STRIDE + 1, Snapshot.HANDLE_STRIDE):
		if h[i] == ItemActions.tile_of(sq) and h[i + 2] == itype:
			n += 1
	return n


## The player carries item `uid` (the snapshot's carried list).
func _carried(uid: int) -> bool:
	var c := _main.world.snapshot.carried
	for k in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if int(c[k]) == uid:
			return true
	return false


## Mouse motion `rel` the way a real mouse's goes (as _mouse: through Input, else pushed to the window). Two frames.
func _motion(rel: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.relative = rel
	mm.position = _main.get_viewport().get_visible_rect().size / 2.0
	mm.global_position = mm.position
	var got := [false]
	var seen := func(e: InputEvent) -> void:
		if e is InputEventMouseMotion and (e as InputEventMouseMotion).relative == rel:
			got[0] = true
	root.window_input.connect(seen)
	Input.parse_input_event(mm)
	await process_frame
	await process_frame
	root.window_input.disconnect(seen)
	if not got[0]:
		root.push_input(mm)
		await process_frame
		await process_frame


## The uid of an item of `itype` lying on square `sq` (the snapshot's handles), -1 if none.
func _item_on(sq: Vector3i, itype: int) -> int:
	var sm: Snapshot.Submap = _main.world.snapshot.submaps.get(CddaCoords.ms_to_sm(sq))
	if sm == null:
		return -1
	var h := sm.handles
	for i in range(0, h.size() - Snapshot.HANDLE_STRIDE + 1, Snapshot.HANDLE_STRIDE):
		if h[i] == ItemActions.tile_of(sq) and h[i + 2] == itype:
			return h[i + 1]
	return -1


## Points the first-person camera at the point `p`: again from where the eyes are then (they move as the head
## turns), until the crosshair is on it.
func _face_point(p: Vector3) -> void:
	var cam := _main.get_viewport().get_camera_3d()
	for i in 5:
		var d := p - cam.global_position
		if i > 0 and -cam.global_basis.z.dot(d.normalized()) > 0.99995:
			return
		_main.fp.set_look(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))
		await process_frame
		await process_frame


## 2a: a lighter (a tool) in the main hand, beside the hub's lit fireplace: an RMB click at it asks CDDA's examine
## there, which answers with its own menu (nothing lit or put out unasked); Esc backs out to the main loop. On a
## real screen the cursor shows for that menu and the viewport is saved. Then back where the player stood.
func _hand_tool_live() -> void:
	var lighter := _cp.tables.index_of("itype", "lighter")
	var hearth := _cp.tables.index_of("furn", "f_fireplace")
	var me0: Vector3i = _main.world.snapshot.player_pos
	var back0 := _ahead(3, 0)
	var place: Variant = _ter_near(hearth, me0, 30, true) if hearth >= 0 else null
	var stands: Array[Vector3i] = []   # free floor around it, not burning: straight sides first, then with no field
	var fires: Array[Vector3i] = []
	if place is Vector3i:
		var warm: Array[Vector3i] = []   # its hot air on them: the teleport sets you down off it, then a step in
		var burning: Array[Vector3i] = []   # shown in the check: a fire beside a fireplace shouldn't happen
		for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0),
				Vector3i(1, 1, 0), Vector3i(-1, 1, 0), Vector3i(1, -1, 0), Vector3i(-1, -1, 0)]:
			var q: Vector3i = place + d
			var on := _fields_on(q)
			var fire := on.any(func(f: String) -> bool: return f.begins_with("fd_fire"))
			if fire:
				burning.append(q)
			if _main.world.catalog.style_for(_ter_at(q)).kind == TerrainCatalog.Kind.FLOOR \
					and _ter_at(q, true) <= 0 and _main.world.snapshot.creature_at(q) == null and not fire:
				(stands if on.is_empty() else warm).append(q)
		stands.append_array(warm)
		fires = burning
	if lighter < 0 or stands.is_empty() or not _live.can_teleport():
		print("  (the tool click not tried: %s)" % ("no lighter" if lighter < 0 else "no fireplace with a free square"
				if stands.is_empty() else "no teleport cheat"))
		return
	_check(await _op_id(_live.range_spawn_item(lighter, 1, me0), "Spawn lighter") == "", "a lighter at the feet")
	if not await _wield("lighter", "lighter"):
		return
	# the range's teleport sets you down a few steps off a square beside a fire: then walk up to it
	var went: Array = [false, []]
	for stand: Vector3i in stands.slice(0, 3):   # a step there refused (a fire came): the next side
		went = await _walk_beside(place, stand)
		if went[0]:
			break
	var beside: bool = went[0]
	_check(beside, "beside the fireplace at %s (teleported, then walked %s%s)" % [place, went[1],
			"; burning beside it, not stood on: %s" % [fires] if not fires.is_empty() else ""])
	if not beside:
		await _teleport(me0)
		return
	await _eyes_there()   # the eyes glide to the new square: face the fireplace from there
	await _face(place, 0.5)
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var plan: Array = _main._hand_plan(HandButtons.RIGHT)
	# click-to-use (2026-12-21): a lighter isn't a weapon and has a use, so its click is CDDA's firestarter, whose
	# "Light where?" is answered with the fireplace under the crosshair (HandUse): never shown
	var why := [""]
	var on_refused := func(_it: ItemRef, op: String, reason: String) -> void:
		if op == "use":
			why[0] = reason
	_main.item_actions.refused.connect(on_refused)
	var dir_shown := [false]
	var watch := func() -> void:
		dir_shown[0] = dir_shown[0] or (_main.request_ui.is_showing() and _live.request.get("kind", "") == "direction")
	process_frame.connect(watch)
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	var lit := func() -> bool: return _fields_on(place).any(func(f: String) -> bool: return f.begins_with("fd_fire"))
	var asked := await _until(func() -> bool: return lit.call() or why[0] != "" or _main.request_ui.is_showing(),
			OP_TIMEOUT_MS, false)
	process_frame.disconnect(watch)
	_main.item_actions.refused.disconnect(on_refused)
	var what := "%s %s" % [_live.request.get("kind", ""), CddaText.plain(str(_live.request.get("title", ""))
			+ " " + str(_live.request.get("text", ""))).strip_edges().left(80)] if _main.request_ui.is_showing() \
			else "fire %s, refused [%s]" % [lit.call(), why[0]]
	await _shot("hand_tool")
	var mode := Input.mouse_mode
	for i in 3:   # back out of CDDA's prompt (and any it chains)
		if not _main.request_ui.is_showing():
			break
		root.push_input(_esc_key())
		await _until(func() -> bool: return not _main.request_ui.is_showing(), 3000, false)
	var back := await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var real := DisplayServer.get_name() != "headless"
	var showed := what.begins_with("menu") or what.begins_with("popup") or what.begins_with("key")
	_check(plan.size() == 3 and plan[0] == "item" and plan[2] is ItemRef and asked and back and not dir_shown[0]
			and (not real or not showed or mode == Input.MOUSE_MODE_VISIBLE),
			("hands: a lighter in the main hand at the fireplace: an RMB click is CDDA's firestarter (%s), its "
			+ "direction answered with the fireplace, not shown (%s); it lights it, says why not, or asks more (%s: %s); "
			+ "back (%s); mouse mode %d") % [plan[0] if not plan.is_empty() else "", not dir_shown[0], asked, what,
			back, mode])
	if await _teleport(me0):
		await _face(back0, CHEST_M)


## Click-to-use (user, 2026-12-21; HandUse): a flashlight in the main hand, its button clicked: CDDA's own use
## switches it on (the snapshot's wielded type), or refuses with its reason (a spawned one may have no batteries).
## A mirror (two CDDA uses): its button held past HudSettings.use_hold_ms shows the ring, then CDDA's "What to do
## with your mirror?" menu (Esc backs out); never an attack or a grab.
func _hand_use_live() -> void:
	var me0: Vector3i = _main.world.snapshot.player_pos
	var lamp := _cp.tables.index_of("itype", "flashlight")
	var lamp_on := _cp.tables.index_of("itype", "flashlight_on")
	var mirror := _cp.tables.index_of("itype", "mirror")
	if lamp < 0 or mirror < 0:
		print("  (click-to-use not tried: no flashlight or mirror type)")
		return
	_check(await _op_id(_live.range_spawn_item(lamp, 1, me0), "Spawn flashlight") == "", "a flashlight at the feet")
	if not await _wield("flashlight", "flashlight"):
		return
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var why := [""]
	var on_refused := func(_it: ItemRef, op: String, reason: String) -> void:
		if op == "use":
			why[0] = reason
	_main.item_actions.refused.connect(on_refused)
	var plan: Array = _main._hand_plan(HandButtons.RIGHT)
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	var switched := func() -> bool:
		return _main.world.snapshot != null and _main.world.snapshot.player_wielded == lamp_on
	var went := await _until(func() -> bool: return switched.call() or why[0] != "", OP_TIMEOUT_MS, false)
	_check(plan.size() == 3 and plan[0] == "item" and went and (switched.call() or why[0].contains("charge")),
			"hands: a flashlight's click is CDDA's use: switched on, or its reason (%s; %s, [%s])"
			% [plan[0] if not plan.is_empty() else "", "on" if switched.call() else "off", why[0]])
	_main.item_actions.refused.disconnect(on_refused)
	_check(await _op_id(_live.range_spawn_item(mirror, 1, me0), "Spawn mirror") == "", "a mirror at the feet")
	if not await _wield("mirror", "mirror"):
		return
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var hold: int = _main.hud_settings.use_hold_ms
	var t0 := Time.get_ticks_msec()
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await create_timer(hold * 0.6 / 1000.0).timeout
	var ring_mid: bool = _main.hold_ring.visible and _main.hold_ring.progress > 0.0 and _main.hold_ring.progress < 1.0
	var menu := func() -> bool: return _main.request_ui.is_showing() and _live.request.get("kind", "") == "menu"
	var asked := await _until(menu, OP_TIMEOUT_MS, false)
	var took := Time.get_ticks_msec() - t0
	var title := CddaText.plain(str(_live.request.get("title", "")) + " " + str(_live.request.get("text", ""))).left(80)
	await _shot("hand_use_menu")
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	for i in 3:
		if not _main.request_ui.is_showing():
			break
		root.push_input(_esc_key())
		await _until(func() -> bool: return not _main.request_ui.is_showing(), 3000, false)
	var back := await _until(_in_loop, ASK_TIMEOUT_MS, false)
	_check(ring_mid and asked and took >= hold and title.to_lower().contains("mirror") and back
			and not _main.hold_ring.visible,
			"hands: a mirror's button held %d ms: the ring fills (%s), then CDDA's menu of its uses (%s after %d ms: %s), Esc backs out (%s)"
			% [hold, ring_mid, asked, took, title, back])


## Explosives (user, 2026-12-28): a grenade in the main hand. Its tip is "Hold to arm"; a click arms nothing (still
## a grenade, no op sent, the hint by the crosshair); the button held past use_hold_ms arms it (CDDA's "Pull pin":
## the wielded type is grenade_act) and its tip turns to "Click: throw"; a click then throws it at the square the
## crosshair looks at, 4 ahead (a throw op; the hand empty after), or CDDA says why.
func _hand_arm_live() -> void:
	var g := _cp.tables.index_of("itype", "grenade")
	var g_act := _cp.tables.index_of("itype", "grenade_act")
	var def: IdTables.Def = _main.world.tables.def_at("itype", g) if g >= 0 else null
	if g < 0 or g_act < 0 or def == null or def.arm != IdTables.ARM_ARMS:
		_check(false, "explosives: the tables mark a grenade as one that arms (%d %d %s)" % [g, g_act, def.arm if def else -1])
		return
	var me0: Vector3i = _main.world.snapshot.player_pos
	_check(await _op_id(_live.range_spawn_item(g, 1, me0), "Spawn grenade") == "", "a grenade at the feet")
	if not await _wield("grenade", "grenade"):
		return
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	var wielded := func() -> int: return _main.world.snapshot.player_wielded if _main.world.snapshot != null else -1
	var it: ItemRef = _main.hud_data.held.get("main")
	var tip0: String = _main.hand_tip("main")
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	await create_timer(0.6).timeout
	var flash: String = _main.grab._flash
	var clicked: bool = wielded.call() == g and it != null and _main.item_actions.pending(it.uid) == "" \
			and flash.begins_with(HandTip.ARM)
	var hold: int = _main.hud_settings.use_hold_ms
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	await create_timer(hold * 0.6 / 1000.0).timeout
	var ring_mid: bool = _main.hold_ring.visible and _main.hold_ring.progress > 0.0
	await create_timer(hold * 0.9 / 1000.0).timeout
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	var armed: bool = await _until(func() -> bool: return wielded.call() == g_act, OP_TIMEOUT_MS, false)
	await process_frame
	var tip1: String = _main.hands_panel.tip_text("main")
	_check(tip0 == HandTip.ARM and clicked and ring_mid and armed and tip1 == HandTip.THROW,
			"hands: a grenade's click doesn't arm it (%s, \"%s\"); held %d ms the ring fills (%s) and it arms (%s); tips \"%s\" then \"%s\""
			% [clicked, flash, hold, ring_mid, armed, tip0, tip1])
	if not armed:
		return
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _face(_ahead(4, 0), 0.0)
	var why := [""]
	var on_refused := func(_i: ItemRef, op: String, reason: String) -> void:
		if op == "throw":
			why[0] = reason
	_main.item_actions.refused.connect(on_refused)
	var live_it: Variant = _main.hud_data.held.get("main")
	await _mouse(MOUSE_BUTTON_RIGHT, true)
	var sent: String = _main.item_actions.pending((live_it as ItemRef).uid) if live_it is ItemRef else ""
	await _mouse(MOUSE_BUTTON_RIGHT, false)
	var gone := func() -> bool: return wielded.call() != g_act
	var went: bool = await _until(func() -> bool: return gone.call() or why[0] != "", OP_TIMEOUT_MS, false)
	_main.item_actions.refused.disconnect(on_refused)
	_check((sent == "throw" or gone.call()) and went,
			"hands: the armed grenade's click throws it at the crosshair (op %s; %s [%s])"
			% [sent, "thrown" if gone.call() else "still held", why[0]])


## The mouse button `idx` pressed or let go at the screen centre the way a real mouse's goes: through Input (the
## held state main reads), which hands it to the window; headless has no window to hand it to, so it is pushed
## there instead. Then two frames.
func _mouse(idx: MouseButton, down: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = idx
	mb.pressed = down
	mb.position = _main.get_viewport().get_visible_rect().size / 2.0
	mb.global_position = mb.position
	var got := [false]
	var seen := func(e: InputEvent) -> void:
		var m := e as InputEventMouseButton
		if m != null and m.button_index == idx and m.pressed == down:
			got[0] = true
	root.window_input.connect(seen)
	Input.parse_input_event(mb)
	await process_frame
	await process_frame
	root.window_input.disconnect(seen)
	if not got[0]:
		root.push_input(mb)
		await process_frame
		await process_frame


## A few frames on, the game's own viewport saved as <name>.png in --shots=<an existing folder> (real screen only).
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


## 3: a wooden spear strikes a zombie a knight's move off at its square.
func _reach_live() -> void:
	var idx := _cp.tables.index_of("itype", "spear_wood")
	if idx < 0:
		print("  (reach not tried: no spear_wood in this game's data)")
		return
	var me: Vector3i = _main.world.snapshot.player_pos
	var id := _live.range_spawn_item(idx, 1, me)
	_check(await _op_id(id, "Spawn spear_wood") == "", "a wooden spear at the feet")
	if not await _wield("spear", "spear_wood"):
		return
	var target := _ahead(2, 1)
	if not await _spawn_zombie(target):
		target = _ahead(2, -1)
		if not await _spawn_zombie(target):
			return
	var z := _main.world.snapshot.creature_at(target)
	var n := _swings.size()
	var act := await _strike_at(target, CHEST_M)
	_check(act == AimController.AT_ACTION, "spear: the crosshair on the zombie a knight's move off picks a strike at its square (%s)" % act)
	if act != AimController.AT_ACTION:
		return
	var resolved: Variant = await _resolved_on(z.uid if z != null else 0, n)
	_check(resolved != null, "spear: the aimed swing is answered and the strike resolves on that zombie (%s, %d HP lost)"
			% ["hit" if resolved != null and resolved[1] else "miss", _hp_lost(z.uid if z != null else 0)])


## 4: the machete strikes the zombie next to you, aimed at its head; the techniques CDDA used are listed.
func _melee_live() -> void:
	if not await _wield("machete", "machete"):
		return
	var target := _ahead(1, 0)
	if _main.world.snapshot.creature_at(target) == null and not await _spawn_zombie(target):
		return
	var tech0 := _techniques.size()
	var aimed := 0
	var resolved := 0
	var lost := 0
	for i in 3:
		var z := _main.world.snapshot.creature_at(target)
		if z == null:
			break   # dead
		var n := _swings.size()
		var act := await _strike_at(target, HEAD_M)
		if act.contains("_aim_"):
			aimed += 1
		if await _resolved_on(z.uid, n) != null:
			resolved += 1
		lost += _hp_lost(z.uid)
	_check(aimed > 0 and resolved == aimed,
			"machete: aimed strikes at the head next to you are answered and resolve (%d aimed, %d resolved, %d HP lost)"
			% [aimed, resolved, lost])
	print("    techniques used: %s" % [_techniques.slice(tech0)])


## 5: the strike key at the hub's window, the player beside it: CDDA's smash at that square, no direction asked.
func _smash_live() -> void:
	var win := _cp.tables.index_of("ter", "t_window")
	var me0: Vector3i = _main.world.snapshot.player_pos
	var back := _ahead(3, 0)   # where the view looks now (the grenade's line), faced again after
	var glass: Variant = _ter_near(win, me0, 20) if win >= 0 else null
	var stand: Variant = null
	if glass is Vector3i:
		for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]:
			var q: Vector3i = glass + d
			var style := _main.world.catalog.style_for(_ter_at(q))
			if stand == null and style.kind == TerrainCatalog.Kind.FLOOR and _main.world.snapshot.creature_at(q) == null:
				stand = q
	if stand == null or not _live.can_teleport():
		print("  (smash not tried: %s)" % ["no teleport cheat" if glass is Vector3i else "no window near"])
		return
	if not await _teleport(stand):
		return
	var directions := [0]   # direction requests CDDA made meanwhile (the smash must take the square)
	var on_req := func(req: Dictionary) -> void:
		if req.get("kind", "") == "direction":
			directions[0] += 1
	var snaps := [0]   # snapshots since
	var on_snap := func(_s: Snapshot) -> void: snaps[0] += 1
	_live.request_changed.connect(on_req)
	_live.snapshot_ready.connect(on_snap)
	var acts := PackedStringArray()
	for i in 5:
		if _ter_at(glass) != win:
			break
		await _until(_in_loop, ASK_TIMEOUT_MS, false)
		var rid := int(_live.request.get("id", 0))
		var s0: int = snaps[0]
		var act := await _strike_at(glass, 1.0)
		acts.append(act)
		if act != AimController.SMASH_AT:
			break
		# A smash costs less than a turn: done once the main loop asks again (a new request) and the map came after.
		var taken := func() -> bool: return int(_live.request.get("id", 0)) != rid and snaps[0] > s0 and _in_loop()
		if not await _until(taken, OP_TIMEOUT_MS, true):
			break
	_live.request_changed.disconnect(on_req)
	_live.snapshot_ready.disconnect(on_snap)
	var smashes := Array(acts).filter(func(a: String) -> bool: return a == AimController.SMASH_AT).size()
	_check(smashes == acts.size() and smashes > 0 and directions[0] == 0 and _ter_at(glass) != win,
			("strike at the window beside you: CDDA smashes that square, nothing asked (%s; %d direction request(s);"
			+ " the square now %s)") % [",".join(acts), directions[0],
			_main.world.snapshot.ter_names.get(_ter_at(glass), _ter_at(glass))])
	if await _teleport(me0):
		await _face(back, CHEST_M)


## Teleports the player to `sq` (the range's cheat); true once the snapshot has them there.
func _teleport(sq: Vector3i) -> bool:
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	if await _op_id(_live.cheat_teleport(sq), "Teleport to %s" % sq) != "":
		_check(false, "teleported to %s" % sq)
		return false
	var there := func() -> bool: return _main.world.snapshot.player_pos == sq and _in_loop()
	_check(await _until(there, OP_TIMEOUT_MS, true), "teleported to %s" % sq)
	return there.call()


## The terrain id (`furn`: the furniture id) on `p` in the current snapshot, -1 when it isn't in it.
func _ter_at(p: Vector3i, furn := false) -> int:
	var sm: Snapshot.Submap = _main.world.snapshot.submaps.get(CddaCoords.ms_to_sm(p))
	if sm == null:
		return -1
	var l := CddaCoords.ms_to_local(p)
	var i := l.y * CddaCoords.SEEX + l.x
	var ids := sm.furn if furn else sm.ter
	return ids[i] if i >= 0 and i < ids.size() else -1


## The fields on `p` in the current snapshot (their CDDA ids, with the intensity), [] when none or not in it.
func _fields_on(p: Vector3i) -> Array[String]:
	var on: Array[String] = []
	var sm: Snapshot.Submap = _main.world.snapshot.submaps.get(CddaCoords.ms_to_sm(p))
	if sm == null:
		return on
	var l := CddaCoords.ms_to_local(p)
	var i := l.y * CddaCoords.SEEX + l.x
	for j in range(0, sm.fields.size() - Snapshot.FIELD_STRIDE + 1, Snapshot.FIELD_STRIDE):
		if sm.fields[j] == i:
			var d: IdTables.Def = _main.world.tables.def_at("field", sm.fields[j + 1])
			on.append("%s %d" % [d.id if d != null else "?", sm.fields[j + 2]])
	return on


## The nearest square on `near`'s level within `r` squares (Chebyshev) whose terrain (`furn`: furniture) is `ter`,
## null when none.
func _ter_near(ter: int, near: Vector3i, r: int, furn := false) -> Variant:
	for n in range(1, r + 1):
		for dy in range(-n, n + 1):
			for dx in range(-n, n + 1):
				if maxi(absi(dx), absi(dy)) == n and _ter_at(near + Vector3i(dx, dy, 0), furn) == ter:
					return near + Vector3i(dx, dy, 0)
	return null


## 6: a live grenade on a zombie's square seven squares ahead: the blast, the death, the body and its blood.
func _explosion_live() -> void:
	var gid := _cp.tables.index_of("itype", "grenade_act")
	if gid < 0:
		print("  (explosions not tried: no grenade_act in this game's data)")
		return
	var target := Vector3i.ZERO
	var placed := false
	for off: Vector2i in [Vector2i(7, 0), Vector2i(6, 1), Vector2i(6, -1), Vector2i(7, 2), Vector2i(7, -2),
			Vector2i(6, 0), Vector2i(5, 2), Vector2i(5, -2)]:
		target = _ahead(off.x, off.y)
		if _main.world.snapshot.creature_at(target) == null and await _spawn_zombie(target):
			placed = true
			break
	_check(placed, "a zombie five to seven squares ahead for the grenade (%s)" % target)
	if not placed:
		return
	# CDDA's shrapnel kills in the open out to some 30 squares: the player is invincible while the grenade goes off.
	var shielded := _live.set_cheat("invincible", true)
	if shielded:
		shielded = await _pass_turn() and bool(_live.cheats().get("invincible", false))
	_check(shielded, "the player is invincible for the blast (the range's cheat)")
	if not shielded:
		return
	var z := _main.world.snapshot.creature_at(target)
	var zuid := z.uid if z != null else 0
	var bodies0 := _main.creature_view.corpse_count()
	var gore0 := _main.gore.count()
	_clear()
	_blast_live = 0
	_blast_shake = 0.0
	_check(await _op_id(_live.range_spawn_item(gid, 1, target), "Spawn grenade_act") == "",
			"a live grenade on the zombie's square")
	var of_kind := func(kind: String) -> Array:
		return _events.filter(func(e: Dictionary) -> bool: return e.get("kind") == kind)
	var turns := 0
	var t0 := _main.world.snapshot.turn
	while of_kind.call("explosion").is_empty() and turns < 12 and _live.state == "running":
		if not await _pass_turn():
			print("    (a turn didn't pass: turn %d)" % _main.world.snapshot.turn)
		turns += 1
	print("    turns %d -> %d" % [t0, _main.world.snapshot.turn])
	await process_frame   # the deferred note of the blast
	var blasts: Array = of_kind.call("explosion")
	var b: Dictionary = blasts[0] if not blasts.is_empty() else {}
	var at: Variant = b.get("pos")
	_check(not blasts.is_empty() and str(b.get("text")) == "blast" and _blast_live > 0 and _blast_shake > 0.0,
			"it goes off after %d turn(s): a blast event at %s, ExplosionView draws it (%d live) and shakes the view (%.2f)"
			% [turns, at, _blast_live, _blast_shake])
	var died := func() -> bool:
		return of_kind.call("death").any(func(e: Dictionary) -> bool: return int(e.get("uid", 0)) == zuid)
	_check(zuid != 0 and await _until(died, OP_TIMEOUT_MS, false), "the blast kills the zombie (a death event)")
	var body := func() -> bool: return _main.creature_view.corpse_count() > bodies0
	# No turn passes meanwhile: the body must show once the death fall ends, not on the next snapshot.
	_check(await _until(body, OP_TIMEOUT_MS, false),
			"its body lies there (CreatureView: %d -> %d bodies; %d corpse pile(s) near in the snapshot)"
			% [bodies0, _main.creature_view.corpse_count(), _corpse_piles_near(target, 3)])
	var bled := func() -> bool: return _main.gore.count() > gore0
	_check(await _until(bled, ASK_TIMEOUT_MS, false), "its blood is on the ground (GoreView: %d -> %d)"
			% [gore0, _main.gore.count()])
	var hurt: Array = of_kind.call("damage").filter(func(e: Dictionary) -> bool:
			return int(e.get("uid", 0)) == _main.aim.hits.player_uid())
	print("    the player took %d hit(s) from seven squares, unhurt (invincible)" % hurt.size())
	_live.set_cheat("invincible", false)


## 7: the player really hurt by zombies next to them, until the pain shows at the view's edges (StrainCue).
func _pain_live() -> void:
	var cue := _main.strain_cue
	cue.enabled = true   # as with the default setting, whatever this machine's hud.cfg says (not saved)
	var pain := func() -> int:
		var n: Variant = _main.hud_data.needs.get("pain")
		return int((n as Dictionary).get("value", 0)) if n is Dictionary else 0
	var pain0: int = pain.call()
	var me: Vector3i = _main.world.snapshot.player_pos
	var near := 0
	for off: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1),
			Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var sq := me + Vector3i(off.x, off.y, 0)
		if near >= 3:
			break
		if _main.world.snapshot.creature_at(sq) != null or await _spawn_zombie(sq):
			near += 1
	_check(near > 0, "zombies next to the player (%d)" % near)
	var vulnerable := func() -> bool: return not bool(_live.cheats().get("invincible", true))
	_check(await _until(vulnerable, ASK_TIMEOUT_MS, false), "the player isn't invincible any more")
	if near == 0:
		return
	_check(await _op(func() -> void: _cp.set_frozen(false), "Unfreeze") == "", "monsters move again")
	_clear()
	var turns := 0
	while cue.pain_level() == 0.0 and turns < 80 and _live.state == "running" and _worst_part() > 0.4:
		var t := _main.world.snapshot.turn
		if not _live.queue_action("pause"):
			await _until(_in_loop, ASK_TIMEOUT_MS, true)
			continue
		var next := func() -> bool: return _main.world.snapshot.turn > t and _in_loop()
		await _until(next, ASK_TIMEOUT_MS, true)
		turns += 1
	_check(await _op(func() -> void: _cp.set_frozen(true), "Freeze") == "", "monsters frozen again")
	var me_uid := _main.aim.hits.player_uid()
	var hits := _events.filter(func(e: Dictionary) -> bool:
			return e.get("kind") == "damage" and int(e.get("uid", 0)) == me_uid)
	var lost := 0
	for e: Dictionary in hits:
		lost += int(e.get("amount", 0))
	var level := cue.pain_level()
	var shows := func() -> bool: return cue.pain_shown > 0.0 and cue.visible
	var shown := await _until(shows, 3000, false)
	_check(hits.size() > 0 and pain.call() > pain0 and level > 0.0 and shown,
			("hurt for real: %d hit(s), %d HP, in %d turn(s); CDDA's pain %d -> %d; StrainCue's pain edge %.2f, shown %.2f"
			+ " (worst body part at %d%%)") % [hits.size(), lost, turns, pain0, pain.call(), level, cue.pain_shown,
			roundi(_worst_part() * 100.0)])
	_check(await _op_id(_live.range_heal(), "Heal") == "", "the player healed after (range_heal)")


## The lowest hp / hp_max over the player's body parts in the snapshot (1 when none is known).
func _worst_part() -> float:
	var worst := 1.0
	for b: Snapshot.BodyPart in _main.world.snapshot.player_parts:
		if b.hp_max > 0:
			worst = minf(worst, float(b.hp) / b.hp_max)
	return worst


## Piles holding a corpse within `r` squares of `sq` (same level) in the current snapshot.
func _corpse_piles_near(sq: Vector3i, r: int) -> int:
	var n := 0
	for sm: Snapshot.Submap in _main.world.snapshot.submaps.values():
		var base := CddaCoords.sm_to_ms(sm.pos)
		for j in range(0, sm.items.size() - Snapshot.PILE_STRIDE + 1, Snapshot.PILE_STRIDE):
			var t := sm.items[j]
			var p := base + Vector3i(t % CddaCoords.SEEX, t / CddaCoords.SEEX, 0)
			var near := p.z == sq.z and absi(p.x - sq.x) <= r and absi(p.y - sq.y) <= r
			if near and sm.items[j + Snapshot.PILE_CORPSE] != 0:
				n += 1
	return n


## Faces `sq` (the first-person camera looks at it, `up` metres over the ground), then picks the main hand's strike
## as main does for the strike key with the crosshair at the screen centre, and queues it. The action, "" if none.
func _strike_at(sq: Vector3i, up: float) -> String:
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	await _face(sq, up)
	var cam := _main.get_viewport().get_camera_3d()
	var centre := _main.get_viewport().get_visible_rect().size / 2.0
	var facing: String = Main.OCT_ACTIONS[_main._octant(Vector2(0, 1))]
	var act := _main.aim.strike_action("main", cam, centre, true, _main.world.snapshot.player_pos, facing)
	_clear()
	_main._queue_act(act)
	return act


## The first swing_resolved on `uid` ([uid, hit]) from swing number `n` on, or null when none comes in time.
func _resolved_on(uid: int, n: int) -> Variant:
	var got := func() -> bool: return _swings.slice(n).any(func(s: Array) -> bool: return s[0] == uid)
	if not await _until(got, OP_TIMEOUT_MS, false):
		return null
	for s: Array in _swings.slice(n):
		if s[0] == uid:
			return s
	return null


## The square `ahead` steps forward and `right` steps right of the player, as the view faces now.
func _ahead(ahead: int, right: int) -> Vector3i:
	var f := _main._screen_step(Vector2(0, 1))
	var r := _main._screen_step(Vector2(1, 0))
	var s := f * ahead + r * right
	return _main.world.snapshot.player_pos + Vector3i(s.x, s.y, 0)


## Points the first-person camera at `sq`, `up` metres over the ground.
func _face(sq: Vector3i, up: float) -> void:
	var cam := _main.get_viewport().get_camera_3d()
	var d := _main.world.coords.ms_center_to_world(sq) + Vector3(0, up, 0) - cam.global_position
	_main.fp.set_look(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))
	await process_frame
	await process_frame


func _spawn_zombie(sq: Vector3i) -> bool:
	var err := await _op_id(_live.range_spawn_monster("mon_zombie", sq), "Spawn mon_zombie at %s" % sq)
	if err != "":
		print("  (no zombie at %s: %s)" % [sq, err])
		return false
	var there := func() -> bool: return _main.world.snapshot.creature_at(sq) != null
	_check(await _until(there, OP_TIMEOUT_MS, true), "a zombie stands at %s" % sq)
	return there.call()


## Q, then the item whose list name holds `name` (CDDA's wield list in RequestUI), Enter; true once the main hand
## holds `itype`.
func _wield(name: String, itype: String) -> bool:
	var idx := _cp.tables.index_of("itype", itype)
	var held := func() -> bool:
		var r: Variant = _main.hud_data.held.get("main")
		return r is ItemRef and (r as ItemRef).type == idx
	if held.call():
		return true
	await _until(_in_loop, ASK_TIMEOUT_MS, false)
	root.push_input(_key_of(&"cdda_wield"))
	var asked := func() -> bool: return _main.request_ui.is_showing() and _main.request_ui.widget is ListRequestWidget
	if not await _until(asked, ASK_TIMEOUT_MS, false):
		_check(false, "Q: CDDA asks what to wield (%s)" % [_live.request])
		return false
	var w := _main.request_ui.widget as ListRequestWidget
	var def: IdTables.Def = _cp.tables.def_at("itype", idx)
	var full := def.name.to_lower() if def != null and not def.name.is_empty() else name
	var pick := ""   # the entry named as the type first (not its magazines), else one holding `name`
	for starts: bool in [true, false]:
		for it: Dictionary in w.items:
			var n := str(it.get("plain", ""))
			var l := n.to_lower()
			var fits := l.begins_with(full) if starts else l.contains(name)
			if pick.is_empty() and it.get("enabled", false) and fits and not l.contains("magazine"):
				pick = n
	if pick.is_empty():
		_check(false, "Q: the wield list has a %s (%d entries)" % [name, w.items.size()])
		root.push_input(_esc_key())
		return false
	_answered = int(_live.request.get("id", 0))   # the list is answered by Enter below, not by _answer_prompt
	w.set_filter(pick)
	root.push_input(_enter_key())
	var ok := await _until(held, OP_TIMEOUT_MS, true)
	_check(ok, "Q: \"%s\" wielded" % pick)
	await _until(_in_loop, ASK_TIMEOUT_MS, true)
	return ok


func _in_loop() -> bool:
	return _main._in_main_loop() and not _main.request_ui.is_showing()


func _clear() -> void:
	_events.clear()


## The HP `uid` lost by the damage events since the last _clear() (each strike clears).
func _hp_lost(uid: int) -> int:
	var lost := 0
	for e: Dictionary in _events:
		if e.get("kind") == "damage" and int(e.get("uid", 0)) == uid:
			lost += int(e.get("amount", 0))
	return lost


func _on_events(events: Array) -> void:
	var blast := false
	for e: Variant in events:
		if e is Dictionary and _events.size() < MAX_EVENTS:
			_events.append(e)
			blast = blast or (e as Dictionary).get("kind") == "explosion"
	if blast:
		_note_blast.call_deferred()   # after every handler of this batch, main's ExplosionView included


func _note_blast() -> void:
	_blast_live = maxi(_blast_live, _main.explosions.live_count())
	_blast_shake = maxf(_blast_shake, _main.explosions.shake_strength())


## One turn passes: CDDA's main loop takes "pause" (it waits a turn); true once the snapshot's turn moved on.
func _pass_turn() -> bool:
	var t0 := _main.world.snapshot.turn
	if not _live.queue_action("pause"):
		return false
	var next := func() -> bool: return _main.world.snapshot.turn > t0 and _in_loop()
	return await _until(next, ASK_TIMEOUT_MS, false)


## Presses a range control and waits for the game's answer: "" done, else the error (or why it wasn't sent).
func _op(press: Callable, label: String) -> String:
	var before: Array = _cp._range_ops.keys()
	press.call()
	var sent: Array = _cp._range_ops.keys().filter(func(k: int) -> bool: return not k in before)
	if sent.is_empty():
		return "not sent: " + _cp.status.text
	return await _op_id(sent[0], label)


## Waits for range op `id`'s answer: "" done, else the error.
func _op_id(id: int, label: String) -> String:
	if id < 1:
		return "not sent"
	var answered := func() -> bool: return _done.has(id)
	if not await _until(answered, OP_TIMEOUT_MS, true):
		return "no answer"
	print("  %s -> %s" % [label, "done" if str(_done[id]).is_empty() else _done[id]])
	return _done[id]


## Waits (playing on) until `cond` holds; false on timeout or if the game stops. `answer`: prompts get the answer
## a player would give meanwhile (YES to confirmations, else cancel).
func _until(cond: Callable, timeout_ms: int, answer: bool) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		if _live.state == "ended" or _live.state == "failed":
			return false
		if answer:
			_answer_prompt()
		await create_timer(0.05).timeout
	return false


func _answer_prompt() -> void:
	var req := _live.request
	if req.is_empty() or req.get("timed", false) or req.get("context", "") == "RAW_KEY":
		return
	var id := int(req.get("id", 0))
	if id == _answered or req.get("kind", "") in ["shot", "swing"]:
		return
	_answered = id
	var a := {"id": id, "cancel": true}
	var acts: Array = req.get("actions", [])
	if req.get("kind", "") == "popup" and not acts.is_empty():
		a = {"id": id, "action": "YES" if "YES" in acts else acts[0]}
		if req.get("context", "") == "CANCEL_ACTIVITY_OR_IGNORE_QUERY":   # "Stop reloading?": go on
			a = {"id": id, "action": "IGNORE" if "IGNORE" in acts else "NO"}
		elif str(req.get("text", "")).contains("Really step") and "NO" in acts:   # into a fire, say: never walk
			a = {"id": id, "action": "NO"}   # the player into harm (burnt, every later check is off)
	elif req.get("kind", "") == "menu" and (str(req.get("title", "")) + str(req.get("text", ""))).contains("wielding"):
		for en: Variant in req.get("entries", []):   # "Stop wielding X?": the first way offered
			if en is Dictionary and en.get("enabled", false):
				a = {"id": id, "entry": en.get("id")}
				print("    (%s)" % str(en.get("label", "")).left(60))
				break
	print("  answering %s %s %s: %s" % [req.get("kind", "?"), req.get("context", ""), acts, a])
	_live.answer(a)


func _key_of(action: StringName) -> InputEventKey:
	for e in InputActions.slots(action):
		if e is InputEventKey:
			var k := (e as InputEventKey).duplicate() as InputEventKey
			if k.keycode == KEY_NONE:
				k.keycode = k.physical_keycode
			if k.physical_keycode == KEY_NONE:
				k.physical_keycode = k.keycode
			k.pressed = true
			return k
	return null


func _esc_key() -> InputEventKey:
	return _plain_key(KEY_ESCAPE)


func _enter_key() -> InputEventKey:
	return _plain_key(KEY_ENTER)


func _plain_key(code: Key) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = true
	return k


func _stop() -> void:
	_live.stop()
	var stopped := func() -> bool: return _live.state != "running"
	await _until(stopped, 30000, false)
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
	if _failed == 0:
		TestDir.clean()
	else:
		print("  files kept in " + ProjectSettings.globalize_path(TestDir.dir()))
	print("combat live tests: " + ("all passed" if _failed == 0 else "%d FAILED" % _failed))
	quit(0 if _failed == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok    " + what)
	else:
		_failed += 1
		printerr("  FAIL  " + what)
