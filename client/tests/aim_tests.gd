extends RefCounted
## FPS aiming checks, run by run_tests.gd: a camera ray picks a zombie for a `fire` target request, the
## crosshair (captured mouse) follows the view and fires, a free mouse picks first and fires on the second
## click, keys fire straight away, and the weapon viewmodel picks a shape from the id tables.
## Combat too: client-flown bullets (hordes, weapon_wielded, VR fire_from / live_aim), CDDA's shot requests,
## hit feedback from events, the gun model's named parts and grime, player.wielded_gun in snapshots.
## Melee: aimed strikes and their swing answers, called techniques and the crosshair's note, strikes that hit
## several creatures.

var _check: Callable
var answers: Array = []


func run(root: Node, check: Callable, data: Variant, tables: IdTables) -> void:
	_check = check
	print("aim")
	var world := WorldView.new()
	world.catalog.load_registry_dir(ProjectSettings.globalize_path("res://").path_join("../assets/registry").simplify_path())
	root.add_child(world)
	world.set_id_tables(tables)
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var pp: Array = d["player"]["pos"]
	var me := Vector3i(int(pp[0]), int(pp[1]), int(pp[2]))
	var zp := me + Vector3i(3, 0, 0)
	d["creatures"] = [d["creatures"][0], {"uid": 8589934593, "kind": 2, "type": tables.index_of("mtype", "mon_zombie"),
			"pos": [zp.x, zp.y, zp.z], "hp_frac": 255}]
	world.apply_snapshot(Snapshot.from_data(d))
	var ui := RequestUI.new()
	root.add_child(ui)
	ui.answered.connect(func(a: Dictionary) -> void: answers.append(a))
	var aim := AimController.new(world, ui)
	root.add_child(aim)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_position = world.coords.ms_center_to_world(me) + Vector3(0, 1.5, 0)
	var east := world.coords.ms_center_to_world(zp) + Vector3(0, 1.2, 0)
	cam.look_at(east)
	var centre := cam.get_viewport().get_visible_rect().size / 2.0
	var at_zombie := cam.unproject_position(east)

	_check.call(aim.pick(cam, at_zombie) == zp, "aim: a ray through the zombie on screen picks its square")
	var req := {"id": 9, "kind": "target", "mode": "fire", "origin": me, "cursor": me, "range": 10,
			"candidates": [zp], "actions": PackedStringArray(["AIM", "FIRE"]), "allow_cancel": true}
	_check.call(ui.show_request(req), "aim: fire request shows")
	aim.first_person = true
	aim.update(cam, false)
	_check.call(aim.crosshair.visible and ui.target_widget().cursor == me, "aim: crosshair shows; free mouse leaves the cursor")
	aim.update(cam, true)
	_check.call(ui.target_widget().cursor == zp, "aim: captured mouse, the crosshair moves the cursor to the zombie")
	var kicks := [0]
	aim.fired.connect(func() -> void: kicks[0] += 1)
	_check.call(aim.on_fire(cam, Vector2.ZERO, true) and answers.back() == {"id": 9, "pos": zp, "action": "FIRE"}
			and kicks[0] == 1, "aim: fire at the crosshair answers FIRE at the zombie and kicks")

	ui.show_request(req)
	answers.clear()
	aim.on_fire(cam, at_zombie, false)
	_check.call(answers.is_empty() and ui.target_widget().cursor == zp, "aim: first click on the zombie picks it")
	aim.on_fire(cam, at_zombie, false)
	_check.call(answers.size() == 1 and answers[0]["action"] == "FIRE", "aim: second click on it fires")

	var look := req.duplicate()
	look["mode"] = "look"
	look["actions"] = PackedStringArray()
	ui.show_request(look)
	aim.update(cam, true)
	_check.call(ui.target_widget().cursor == me, "aim: looking around, the crosshair doesn't drag the cursor")
	ui.clear()
	aim.update(cam, false)
	_check.call(not aim.crosshair.visible and not aim.on_fire(cam, centre, true), "aim: no request, no crosshair, fire unused")
	var fp0 := aim.first_person
	aim.first_person = true
	aim.update(cam, true)
	var dotted := aim.crosshair.visible and aim.crosshair.dot and not aim.crosshair.show_cross
	aim.update(cam, false)
	var free_none := not aim.crosshair.visible and not aim.crosshair.dot
	aim.first_person = false
	aim.update(cam, true)
	var outside_none := not aim.crosshair.visible
	aim.first_person = fp0
	aim.update(cam, false)
	_check.call(dotted and free_none and outside_none,
			"aim: no request, first person with the captured mouse (CursorMode) shows a dot at the centre; a free mouse or another view, nothing")
	_check.call(TargetRequestWidget.is_attack_mode("throw") and not TargetRequestWidget.is_attack_mode("look"),
			"aim: throw is an attack mode, look isn't")
	_check.call(InputActions.info(&"aim_fire").size() == 4, "aim: aim_fire is a bindable action")
	_check.call(InputActions.CDDA.get(&"cdda_reload") == "reload_weapon" and InputActions.key_of(&"cdda_reload") == "R",
			"aim: R reloads outside aiming too (%s)" % InputActions.key_of(&"cdda_reload"))
	var queued: Array = []
	ui.queue_after.connect(func(acts: PackedStringArray) -> void: queued.append_array(acts))
	ui.show_request(req)
	answers.clear()
	ui.handle_input(_key(KEY_R))
	_check.call(answers == [{"id": 9, "cancel": true}] and queued == ["reload_weapon", "fire"],
			"aim: R cancels aiming, then reload_weapon and fire are queued (%s %s)" % [answers, queued])
	ui.show_request(look)
	answers.clear()
	ui.handle_input(_key(KEY_R))
	_check.call(answers.is_empty(), "aim: no reload while looking")
	ui.clear()
	var corpse: PropCatalog.Prop = world.props.item(tables.index_of("itype", "corpse"))
	_check.call(corpse.shape == "item_corpse" and corpse.scale >= 0.9,
			"aim: a corpse is drawn body-sized (%s %s)" % [corpse.shape, corpse.scale])

	_test_views(world, me, zp, ui, aim, cam, req)
	_test_gaze_throw(world, me, zp, ui, aim, cam, req)
	_test_bullets(root, world, tables, me, zp, ui, aim, cam, req)
	_test_hits(aim, ui, cam, tables)
	_test_viewmodel(root, tables)
	_test_grime(root, tables)
	_test_gun_grime(root)
	_test_gun_parts()
	_test_muzzle_flash(root, tables)
	_test_viewmodel_mods(root, tables)
	_test_misfires(root, aim, tables)
	_test_queue_at()
	_test_hurt_cue(root, aim)
	_test_strain_cue(root)
	_test_gun_state(d, tables)
	_test_corpses(root, world, d, tables)
	_test_explosions(root, world, tables, me)
	_test_offhand_gun(root, aim, tables)
	_test_held_aim(aim, ui, cam, me)
	_test_use_hold(root)
	_test_click_use()
	_test_vr_click_use(root, world, tables)
	_test_hand_tip(root, world)
	aim.crosshair.free()
	for n: Node in [cam, aim, ui, world]:
		n.free()
	aim = null


func _test_viewmodel(root: Node, tables: IdTables) -> void:
	var gun := IdTables.Def.new()
	gun.gun = "rifle"
	var pistol := IdTables.Def.new()
	pistol.gun = "pistol"
	var bow := IdTables.Def.new()
	bow.gun = "archery"
	var old := IdTables.Def.new()   # an older bridge: no gun skill, the category decides
	old.category = "guns"
	old.volume_ml = 500
	var knife := IdTables.Def.new()
	knife.category = "weapons"
	var VM := WeaponViewmodel
	_check.call(VM.shape_for(gun) == "long" and VM.shape_for(pistol) == "pistol" and VM.shape_for(bow) == "bow"
			and VM.shape_for(old) == "pistol" and VM.shape_for(knife) == "melee" and VM.shape_for(null) == "",
			"viewmodel: shapes from gun skill, category, empty hands")
	var vm := WeaponViewmodel.new()
	root.add_child(vm)
	vm.set_item(0, tables)
	_check.call(vm.get_child_count() == 0, "viewmodel: nothing in empty hands")
	var i := tables.index_of("itype", "rock")
	vm.set_item(i, tables)
	_check.call(i <= 0 or vm.get_child_count() == 1, "viewmodel: a model for a held rock")
	vm.kick()
	vm._process(0.016)
	_check.call(vm.rotation.x > 0.0, "viewmodel: a shot kicks it up")
	var sway_of := func(arcmin: Variant) -> Array:   # [max |yaw|, max offset from the rest point] over 4 s
		vm.sway_arcmin = arcmin
		var most := [0.0, 0.0]
		for f in 200:
			vm._process(0.02)
			most = [maxf(most[0], absf(vm.rotation.y)), maxf(most[1], vm.position.distance_to(vm._base))]
		return most
	var mild: Array = sway_of.call(300.0)
	var wild: Array = sway_of.call(1e9)
	_check.call(mild[0] > 0.002 and wild[0] > mild[0] and wild[0] <= WeaponViewmodel.SWAY_ROT + 1e-4
			and wild[1] <= 0.012 and vm.sway_arcmin == WeaponViewmodel.SWAY_FULL_ARCMIN,
			"viewmodel: sways more with more dispersion, capped (%s %s)" % [mild, wild])
	vm.sway_arcmin = NAN
	var nan_ok := vm.sway_arcmin == 0.0
	var still: Array = sway_of.call(0.0)
	vm._process(0.02)
	_check.call(nan_ok and absf(vm.rotation.y) < 1e-4 and vm.position.distance_to(vm._base) < 1e-4,
			"viewmodel: no sway without dispersion, NaN is none (%s)" % [still])
	vm.left_handed = true
	var snapped := vm.position.is_equal_approx(Vector3(-WeaponViewmodel.REST.x, WeaponViewmodel.REST.y, WeaponViewmodel.REST.z))
	for f in 50:
		vm._process(0.02)
	var left_rest := vm._base.is_equal_approx(vm.rest()) and vm.rest().x < 0.0
	vm.aimed = true
	for f in 100:
		vm._process(0.02)
	var aimed_mid := vm._base.distance_to(WeaponViewmodel.AIMED) < 0.01
	vm.aimed = false
	vm.left_handed = false
	_check.call(snapped and left_rest and aimed_mid and vm.position.is_equal_approx(WeaponViewmodel.REST),
			"viewmodel: left-handed rests mirrored on the left at once, aims in the middle; back to the right at once")
	vm.free()


## Gun fouling on the viewmodel: CDDA's `dirt` (0..10000) as grime on a gun's parts (grime.gdshader).
func _test_grime(root: Node, tables: IdTables) -> void:
	var VM := WeaponViewmodel
	var sh: Shader = load("res://scripts/combat/grime.gdshader")
	var names := []
	for u: Dictionary in sh.get_shader_uniform_list() if sh != null else []:
		names.append(u.get("name"))
	_check.call(sh != null and sh.get_mode() == Shader.MODE_SPATIAL
			and ["albedo", "metallic", "roughness", "specular", "grime", "half_extents"].all(func(x: String) -> bool: return x in names),
			"grime: the shader loads as spatial with its uniforms (%s)" % [names])
	var probe := ShaderMaterial.new()
	probe.shader = sh
	probe.set_shader_parameter("grime", 0.5)
	_check.call(probe.shader == sh and probe.get_shader_parameter("grime") == 0.5, "grime: a ShaderMaterial takes it")

	# parts: guns wear the shader with their plain look; bows, blades and other items keep plain materials
	var looks := func(model: Node3D) -> Array:   # [[material, mesh], ...]
		var out := []
		for n: Node in model.get_children():
			var mi := n as MeshInstance3D
			if mi != null:
				out.append([(mi.mesh as PrimitiveMesh).material, mi.mesh])
		return out
	var plain := {}   # colour -> the plain material it had (melee: metal and wood)
	for s: String in ["melee", "bow", "item"]:
		var model := VM.build(s, 0.7)
		var ps: Array = looks.call(model)
		_check.call(not ps.is_empty() and ps.all(func(x: Array) -> bool: return x[0] is StandardMaterial3D)
				and VM.grime_materials(model).is_empty(), "grime: a %s keeps its plain materials" % s)
		for x: Array in ps:
			plain[(x[0] as StandardMaterial3D).albedo_color] = x[0]
		model.free()
	for s: String in ["pistol", "long", "launcher"]:
		var model := VM.build(s)
		var ps: Array = looks.call(model)
		var same := not ps.is_empty()
		var parts := []
		for x: Array in ps:
			var m := x[0] as ShaderMaterial
			var c: Variant = m.get_shader_parameter("albedo") if m != null else null
			var p: StandardMaterial3D = plain.get(c, VM._mat(VM.OLIVE) if c == VM.OLIVE else null)
			same = (same and m != null and m.shader == sh and m.get_shader_parameter("grime") == 0.0 and p != null
					and m.get_shader_parameter("metallic") == p.metallic and m.get_shader_parameter("roughness") == p.roughness
					and m.get_shader_parameter("specular") == p.metallic_specular)
			parts.append(c)
		var halves: Array = ps.map(func(x: Array) -> Variant: return (x[0] as ShaderMaterial).get_shader_parameter("half_extents") if x[0] is ShaderMaterial else null)
		_check.call(same and VM.grime_materials(model).size() == ps.size()
				and ps.all(func(x: Array) -> bool: return ps.filter(func(y: Array) -> bool: return y[0] == x[0]).size() == 1),
				"grime: a %s's parts each wear the shader, at 0 with the plain look (%s)" % [s, parts])
		_check.call(halves.all(func(h: Variant) -> bool: return h is Vector3 and (h as Vector3).x > 0.0 and (h as Vector3).y > 0.0),
				"grime: each %s part knows its half size (%s)" % [s, halves])
		model.free()
	var box := BoxMesh.new()
	box.size = Vector3(0.04, 0.06, 0.34)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.012
	cyl.bottom_radius = 0.012
	cyl.height = 0.36
	_check.call(VM._half_size(box).is_equal_approx(Vector3(0.02, 0.03, 0.17)) and VM._half_size(cyl).is_equal_approx(Vector3(0.012, 0.18, 0.012)),
			"grime: half sizes of a box and a barrel (along y)")

	# set_dirt: CDDA's stages, junk clamped, kept across rebuilds, uniforms touched only on change
	var stages := []
	for dd: int in [0, 2000, 4000, 6000, 8000, 10000]:
		stages.append(VM.grime_for(dd))
	_check.call(stages == [0.0, 0.2, 0.4, 0.6, 0.8, 1.0] and VM.grime_for(-1) == 0.0 and VM.grime_for(-99999) == 0.0
			and VM.grime_for(99999) == 1.0 and VM.grime_for(1000) == 0.1, "grime: dirt 0..10000 maps to 0..1 (%s)" % [stages])
	var rifle := tables.index_of("itype", "remington_870")
	var pistol := tables.index_of("itype", "glock_19")
	var knife := tables.index_of("itype", "knife_combat")
	var vm := WeaponViewmodel.new()
	root.add_child(vm)
	var grimes := func() -> Array:
		return vm._grime_mats.map(func(m: ShaderMaterial) -> Variant: return m.get_shader_parameter("grime"))
	vm.set_dirt(6000)
	var before_gun := vm.grime == 0.6 and vm.dirt == 6000
	vm.set_item(rifle, tables)
	var on_rifle: Array = grimes.call()
	_check.call(rifle > 0 and vm.shape == "long" and before_gun and on_rifle.size() == 6 and on_rifle.all(func(g: Variant) -> bool: return g == 0.6),
			"grime: dirt set before the gun shows on it once it's held (%s)" % [on_rifle])
	vm.set_dirt(2000)
	var light: Array = grimes.call()
	vm.set_item(pistol, tables)
	var on_pistol: Array = grimes.call()
	_check.call(light.all(func(g: Variant) -> bool: return g == 0.2) and vm.shape == "pistol" and on_pistol.size() == 3
			and on_pistol.all(func(g: Variant) -> bool: return g == 0.2), "grime: a rebuilt gun keeps the grime (%s %s)" % [light, on_pistol])
	vm.set_item(knife, tables)
	_check.call(vm.shape == "melee" and vm._grime_mats.is_empty() and vm.grime == 0.2, "grime: a knife shows none, the dirt is kept")
	vm.set_item(rifle, tables)
	vm.set_dirt(-500)
	var none_ok := vm.dirt == -1 and vm.grime == 0.0 and (grimes.call() as Array).all(func(g: Variant) -> bool: return g == 0.0)
	vm.set_dirt(123456)
	var max_ok := vm.dirt == 10000 and vm.grime == 1.0 and (grimes.call() as Array).all(func(g: Variant) -> bool: return g == 1.0)
	vm.set_dirt(-1)
	_check.call(none_ok and max_ok and vm.grime == 0.0, "grime: negative dirt (NON-FOULING) is clean, over 10000 is 10000")
	vm.set_dirt(8000)
	var m0: ShaderMaterial = vm._grime_mats[0]
	m0.set_shader_parameter("grime", 0.123)   # a marker: set_dirt with the same value leaves it
	vm.set_dirt(8000)
	var kept: Variant = m0.get_shader_parameter("grime")
	vm.set_dirt(8001)
	_check.call(kept == 0.123 and is_equal_approx(m0.get_shader_parameter("grime"), 0.8001),
			"grime: the uniform is set only when the dirt changes (%s)" % [kept])

	# set_faults: a jam opens the slide / bolt, shows the hint, survives a rebuild; junk and other faults ignored
	_check.call(VM.jam_of([1, null, "fault_gun_dirt", "fault_stovepipe", "fault_double_feed"]) == "fault_stovepipe"
			and VM.jam_of([]) == "" and VM.jam_of(["x".repeat(64)]) == "" and VM.jam_hint("fault_stovepipe") == "Stovepipe: R to clear"
			and VM.jam_hint("nope") == "", "jam: the first jam among the faults, junk ignored")
	vm.set_item(pistol, tables)
	var slide: Node3D = vm._root.get_node("Slide")
	var shut := slide.position
	vm.set_faults(["fault_stovepipe"])
	var open_ok := is_equal_approx(slide.position.z - shut.z, VM.JAM_BACK) and vm._jam_label != null and vm._jam_label.visible \
			and vm._jam_label.text == "Stovepipe: R to clear"
	vm.set_item(rifle, tables)
	var bolt: Node3D = vm._root.get_node("Bolt")
	var bolt_open := bolt.has_meta("rest") and is_equal_approx(bolt.position.z - (bolt.get_meta("rest") as Vector3).z, VM.JAM_BACK)
	vm.set_item(knife, tables)
	var knife_hidden := not vm._jam_label.visible and vm.jam == "fault_stovepipe"
	vm.set_item(pistol, tables)
	slide = vm._root.get_node("Slide")
	vm.set_faults([])
	var shut_again := slide.position.is_equal_approx(slide.get_meta("rest")) and not vm._jam_label.visible
	_check.call(open_ok and bolt_open and knife_hidden and shut_again, "jam: slide / bolt open and the hint while jammed, shut when cleared")
	vm.free()


## CDDA's dispersion roll as angular error: ShotError, target requests' `dispersion`, `shot` requests answered
## from the aim kept by the FIRE just before (the camera looks at the zombie's head, a rifle in hand).
func _test_shot_requests(aim: AimController, ui: RequestUI, cam: Camera3D, req: Dictionary, me: Vector3i,
		zp: Vector3i) -> void:
	var S := ShotError
	var fwd := Vector3.FORWARD
	var up := S.apply(fwd, 120.0, 0.0)
	var right := S.apply(fwd, 120.0, 90.0)
	_check.call(absf(rad_to_deg(up.angle_to(fwd)) - 2.0) < 0.001 and up.y > 0.0 and absf(up.x) < 1e-5
			and absf(rad_to_deg(right.angle_to(fwd)) - 2.0) < 0.001 and right.x > 0.0 and absf(right.y) < 1e-5
			and is_equal_approx(right.length(), 1.0), "shots: 120' of error turns a level sight 2° up (0) or right (90) (%s %s)" % [up, right])
	var diag := Vector3(0.6, 0.0, -0.8)
	var vert := S.apply(Vector3.DOWN, 60.0, 0.0)
	_check.call(absf(rad_to_deg(S.apply(diag, 300.0, 45.0).angle_to(diag)) - 5.0) < 0.001 and vert.is_finite()
			and absf(rad_to_deg(vert.angle_to(Vector3.DOWN)) - 1.0) < 0.001, "shots: any sight turns by the error, straight down too")
	var wild := S.apply(fwd, 1e9, 180.0)
	_check.call(absf(rad_to_deg(wild.angle_to(fwd)) - 30.0) < 0.001 and wild.y < 0.0, "shots: error capped at 30°, 180 goes down (%s)" % wild)
	_check.call(S.apply(fwd, NAN, 0.0) == fwd and S.apply(fwd, -50.0, 0.0) == fwd and S.apply(fwd, 60.0, NAN).y > 0.0
			and S.apply(fwd, 60.0, INF).y > 0.0 and S.apply(Vector3.ZERO, 60.0, 0.0) == Vector3.ZERO
			and S.apply(Vector3(NAN, 0, 0), 60.0, 0.0) == Vector3.ZERO, "shots: NaN / negative error is none, NaN angle is up, no sight stays none")
	var px := S.spread_pixels(75.0, 1000.0, 60.0)
	_check.call(px > 10.0 and px < 13.0 and S.spread_pixels(75.0, 1000.0, 120.0) > px
			and S.spread_pixels(75.0, 1000.0, 10800.0) == 450.0 and S.spread_pixels(75.0, 1000.0, NAN) == 0.0
			and S.spread_pixels(NAN, 1000.0, 60.0) == 0.0 and S.spread_pixels(0.0, 1000.0, 60.0) == 0.0
			and S.spread_pixels(75.0, 1000.0, -5.0) == 0.0 and S.spread_pixels(75.0, INF, 60.0) == 0.0,
			"shots: spread circle radius from fov and dispersion, capped, junk is 0 (%.2f)" % px)

	# target requests: dispersion remembered, junk ignored
	var fire_req := req.duplicate()
	var junk_ok := true
	for bad: Variant in ["240", NAN, INF, -1.0, 1e9, null, [240], 10801]:
		fire_req["dispersion"] = bad
		junk_ok = junk_ok and aim.on_request(fire_req).is_empty() and aim.dispersion == 0.0
	fire_req["dispersion"] = 300
	var int_ok := aim.dispersion == 0.0 and aim.on_request(fire_req).is_empty() and aim.dispersion == 300.0
	fire_req["dispersion"] = 240.0
	_check.call(junk_ok and int_ok and aim.on_request(fire_req).is_empty() and aim.dispersion == 240.0,
			"shots: a target request's dispersion is kept, junk is 0 (%s)" % aim.dispersion)
	ui.show_request(fire_req)
	aim.first_person = true
	aim.update(cam, true)
	var ring := aim.crosshair.spread_px
	_check.call(aim.shown_dispersion == 240.0 and ring > 1.0, "shots: the crosshair rings the dispersion (%.1f px)" % ring)
	var look := req.duplicate()
	look["mode"] = "look"
	ui.show_request(look)
	aim.update(cam, true)
	_check.call(aim.shown_dispersion == 0.0 and aim.crosshair.spread_px == 0.0, "shots: no ring while looking")

	# a newer bridge: FIRE draws no tracer, the shot requests do
	ui.show_request(fire_req)
	answers.clear()
	var tracers := aim._tracers
	aim.on_fire(cam, Vector2.ZERO, true)
	var a: Dictionary = answers[0] if not answers.is_empty() else {}
	_check.call(a.get("action") == "FIRE" and a.get("shot", {}).get("fly") == true and aim._tracers == tracers,
			"shots: FIRE says fly, its tracer waits for the shot requests (%s)" % [a])
	var sreq := {"id": 31, "kind": "shot", "shot_error": 0.0, "shot_angle": 0.0, "dispersion": 240.0, "origin": me,
			"cursor": zp, "range": 10}
	var r := aim.on_request(sreq)
	var s: Dictionary = r.get("shot", {})
	_check.call(r.get("id") == 31 and s.get("hit_uid") == 8589934593 and s.get("part") == "head" and s.get("end") == zp
			and not s.has("fly") and aim._tracers == tracers + 1 and aim.last_shot["answer"] == s,
			"shots: no error, the bullet goes along the sight into the head (%s)" % [r])
	sreq["shot_error"] = 600.0
	r = aim.on_request(sreq)
	_check.call(r.get("id") == 31 and r.has("shot") and r["shot"].get("hit_uid") == 0,
			"shots: 10° high misses the zombie (%s)" % [r])
	sreq["shot_error"] = 1800.0
	sreq["shot_angle"] = 135.0
	r = aim.on_request(sreq)
	var low: Vector3i = r.get("shot", {}).get("end", Vector3i(0, 0, -99))
	_check.call(r.get("shot", {}).get("hit_uid") == 0 and low.z == me.z and low != me,
			"shots: 30° low right hits the floor on our level, not the one below (%s)" % [r])
	sreq["shot_angle"] = 0.0
	sreq["shot_error"] = "600"
	sreq["shot_angle"] = NAN
	sreq["id"] = 32.0
	r = aim.on_request(sreq)
	_check.call(r.get("id") == 32 and r.get("shot", {}).get("hit_uid") == 8589934593,
			"shots: a string error and a NaN angle count as 0 (%s)" % [r])
	_check.call(typeof(r.get("id")) == TYPE_INT and r.size() == 2 and _bridge_typed(r.get("shot", {}))
			and _bridge_typed(a.get("shot", {}), true) and _bridge_typed(aim.last_shot.get("answer", {})),
			"shots: answers hold exactly the bridge's types, a float id becomes an int (%s %s)" % [r, a])
	var mreq := sreq.duplicate()
	mreq["shot_error"] = 600.0
	mreq["shot_angle"] = 0.0
	var miss := aim.on_request(mreq)
	_check.call(_bridge_typed(miss.get("shot", {})) and miss["shot"]["hit_uid"] == 0, "shots: a miss's answer is typed too (%s)" % [miss])
	var preq := mreq.duplicate()
	preq["shot_error"] = 0.0
	preq["pellets"] = [0.0, 30.0, -30.0, 1200.0]
	var pr := aim.on_request(preq)
	var pl: Variant = pr.get("shot", {}).get("pellets")
	_check.call(pl is Array and pl.size() == 4 and pl[0].get("hit_uid") == 8589934593 and pl[3].get("hit_uid") == 0
			and pl.all(func(x: Dictionary) -> bool: return _bridge_typed(x)),
			"shots: a shell flies each pellet, 20° right misses (%s)" % [pr])
	var junk_pellets := []
	for junk: Variant in ["1,2", [1.0, NAN], [1.0, "2"], [2000.0], range(AimController.MAX_PELLETS + 1)]:
		preq["pellets"] = junk
		junk_pellets.append(aim.on_request(preq).get("shot", {}))
	_check.call(junk_pellets.all(func(x: Dictionary) -> bool: return x.has("end") and not x.has("pellets")),
			"shots: bad pellets fly one bullet (%s)" % [junk_pellets])
	var bad_ids := []
	for id: Variant in ["31", -3, 0, 1.5, null]:
		sreq["id"] = id
		bad_ids.append(aim.on_request(sreq))
	_check.call(bad_ids.all(func(x: Dictionary) -> bool: return x.is_empty()), "shots: no usable id, no answer (%s)" % [bad_ids])
	sreq["id"] = 33
	var cancel := {"id": 33, "cancel": true}
	var kept := aim.shot_aim.duplicate()
	var cancels := []
	aim.shot_aim = {}
	cancels.append(aim.on_request(sreq))
	aim.shot_aim = kept.duplicate()
	aim.shot_aim["time"] = Time.get_ticks_msec() - AimController.AIM_KEEP_MS - 1000
	cancels.append(aim.on_request(sreq))
	aim.shot_aim = kept.duplicate()
	aim.shot_aim["sight"] = "junk"
	cancels.append(aim.on_request(sreq))
	aim.shot_aim = kept.duplicate()
	aim.shot_aim["sight"] = Vector3.DOWN   # into the floor of our own square
	cancels.append(aim.on_request(sreq))
	aim.shot_aim = kept.duplicate()
	var cv := aim.creature_view
	aim.creature_view = null
	cancels.append(aim.on_request(sreq))
	aim.creature_view = cv
	_check.call(cancels.all(func(x: Dictionary) -> bool: return x == cancel),
			"shots: no aim, an old aim, a bad aim, a shot into our own square, no figures: cancel (%s)" % [cancels])
	_check.call(aim.on_request({"id": 5, "kind": "menu"}).is_empty() and aim.on_request({"id": 5, "kind": 7}).is_empty()
			and aim.on_request({}).is_empty(), "shots: other requests aren't answered here")
	_test_shot_answers()

	# an older bridge (no dispersion): FIRE draws its own tracer
	aim.on_request(req)
	ui.show_request(req)
	tracers = aim._tracers
	aim.on_fire(cam, Vector2.ZERO, true)
	_check.call(aim.dispersion == 0.0 and aim._tracers == tracers + 1, "shots: without dispersion FIRE draws its tracer as before")
	ui.clear()


## A `shot` answer of exactly the bridge's types (contracts/bridge_api.md `answer`): end, hit_uid, part, quality
## and, for a FIRE (`fire`), fly.
static func _bridge_typed(s: Variant, fire := false) -> bool:
	if not s is Dictionary:
		return false
	var d: Dictionary = s
	var keys := ["end", "hit_uid", "part", "quality"]
	if fire:
		keys.append("fly")
	if d.size() != keys.size() or not d.has_all(keys):
		return false
	if fire and typeof(d["fly"]) != TYPE_BOOL:
		return false
	return typeof(d["end"]) == TYPE_VECTOR3I and typeof(d["hit_uid"]) == TYPE_INT and d["hit_uid"] >= 0 \
			and typeof(d["part"]) == TYPE_STRING and (d["part"] as String).to_utf8_buffer().size() <= 64 \
			and typeof(d["quality"]) == TYPE_FLOAT and d["quality"] >= 0.0 and d["quality"] <= 0.99


## shot_answer() keeps the bridge's types and ranges; send_shot() cancels a shot whose answer the bridge refuses,
## so CDDA never waits on it.
func _test_shot_answers() -> void:
	var A := AimController
	var end := Vector3i(4, -2, 1)
	var ok := A.shot_answer(end, 7, "head", 0.5)
	var junk := A.shot_answer(end, -5, "x".repeat(65), NAN)
	var wide := A.shot_answer(end, 7, "é".repeat(33), 3.0)
	_check.call(ok == {"end": end, "hit_uid": 7, "part": "head", "quality": 0.5} and _bridge_typed(ok)
			and junk == {"end": end, "hit_uid": 0, "part": "", "quality": 0.0} and _bridge_typed(junk)
			and wide["part"] == "" and wide["quality"] == 0.99 and A.shot_answer(end, 1, "eyes", -1.0)["quality"] == 0.0
			and A.shot_answer(end, 1, "e".repeat(64), INF)["part"].length() == 64,
			"shot answers: a negative uid is 0, a part over 64 bytes is \"\", quality clamped to 0..0.99, NaN 0 (%s %s %s)" % [ok, junk, wide])
	var fb_ok := A.fallback_answer(31) == {"id": 31, "cancel": true} and typeof(A.fallback_answer(31.0)["id"]) == TYPE_INT
	for bad: Variant in ["31", -1, 0, 1.5, null, NAN, INF, [31], 1e12]:
		fb_ok = fb_ok and A.fallback_answer(bad).is_empty()
	_check.call(fb_ok, "shot answers: the fallback is a cancel with the int id, none for a bad id")

	var sent := []
	var refuse := [0]   # 0 none, 1 everything but a cancel, 2 everything
	var send := func(d: Dictionary) -> bool:
		sent.append(d)
		return refuse[0] == 0 or (refuse[0] == 1 and d.has("cancel"))
	var shot := {"id": 31, "shot": ok}
	var cancel := {"id": 31, "cancel": true}
	var taken := A.send_shot(shot, send)
	var took_ok := taken == shot and sent == [shot]
	refuse[0] = 1
	sent.clear()
	taken = A.send_shot(shot, send)
	var fell_back := taken == cancel and sent == [shot, cancel]
	refuse[0] = 2
	sent.clear()
	taken = A.send_shot(shot, send)
	var both := taken.is_empty() and sent == [shot, cancel]
	sent.clear()
	taken = A.send_shot(cancel, send)
	var no_resend := taken.is_empty() and sent == [cancel]
	sent.clear()
	taken = A.send_shot({"id": "31", "shot": ok}, send)
	var bad_id := taken.is_empty() and sent.size() == 1
	var odd := [0]
	var not_bool := func(_d: Dictionary) -> Variant:
		odd[0] += 1
		return 1
	var odd_ok: bool = A.send_shot(shot, not_bool).is_empty() and odd[0] == 2 and A.send_shot(shot, Callable()).is_empty()
	_check.call(took_ok and fell_back and both and no_resend and bad_id and odd_ok,
			"shot answers: a refused shot answer is followed by a cancel, once; a refused cancel isn't resent (%s)"
			% [[took_ok, fell_back, both, no_resend, bad_id, odd_ok]])


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.pressed = true
	e.keycode = code
	e.physical_keycode = code
	return e


func _test_corpses(root: Node, world: WorldView, d: Dictionary, tables: IdTables) -> void:
	var zi := tables.index_of("mtype", "mon_zombie")
	var dd: Dictionary = d.duplicate(true)
	var sm0: Dictionary = dd["submaps"][0]
	sm0["items"] = [[5, 1, [maxi(tables.index_of("itype", "corpse"), 1)], zi]]
	var snap := Snapshot.from_data(dd)
	_check.call(snap.is_valid(), "corpses: a pile with a corpse mtype reads (%s)" % snap.error)
	world.apply_snapshot(snap)
	var cv := CreatureView.new()
	root.add_child(cv)
	cv.apply(snap, world)
	_check.call(cv.corpse_count() == 1, "corpses: the zombie's body lies on its square")
	var states := [Snapshot.CORPSE_FIELD_DRESSED, Snapshot.CORPSE_SKINNED | Snapshot.CORPSE_QUARTERED,
			Snapshot.CORPSE_PULPED, Snapshot.CORPSE_GIBBED]
	for st: int in states:
		sm0["items"] = [[5, 1, [maxi(tables.index_of("itype", "corpse"), 1)], zi, st]]
		cv.apply(Snapshot.from_data(dd), world)
		var f: CreatureFigure = cv.get_node_or_null(NodePath(cv.get_child(cv.get_child_count() - 1).name))
		_check.call(cv.corpse_count() == 1 and f != null and f.corpse_state == st and f.get_node_or_null("gore") != null,
				"corpses: state %d rebuilds the body with its gore" % st)
	var gv := GoreView.new()
	root.add_child(gv)
	sm0["fields"] = []
	gv.apply(Snapshot.from_data(dd), world)
	var before := gv.count()
	sm0["fields"] = [[5, tables.index_of("field", "fd_blood"), 2, 0], [6, tables.index_of("field", "fd_gibs_flesh"), 3, 0],
			[7, tables.index_of("field", "fd_smoke"), 1, 0]]
	var gs := Snapshot.from_data(dd)
	gv.apply(gs, world)
	_check.call(gs.is_valid() and gv.count() == before + 1 + 4, "gore: a blood splat and 4 gib chunks, smoke left out (%d %s)" % [gv.count(), gs.error])
	sm0["fields"] = [[5, 1, 2]]
	_check.call(not Snapshot.from_data(dd).is_valid(), "gore: a malformed field is refused")
	sm0.erase("fields")
	gv.free()
	sm0["items"] = [[5, 1, [maxi(tables.index_of("itype", "corpse"), 1)]]]
	cv.apply(Snapshot.from_data(dd), world)
	_check.call(cv.corpse_count() == 0, "corpses: gone when the pile no longer has it (old 3-field piles still read)")
	sm0["items"] = [[5, 1, [], 7, 9, 1]]
	_check.call(not Snapshot.from_data(dd).is_valid(), "corpses: a 6-field pile is refused")
	cv.free()


func _test_explosions(root: Node, world: WorldView, tables: IdTables, me: Vector3i) -> void:
	var P := ExplosionView
	_check.call(P.profile_for("flashbang", "")["flash"] == 1.0 and P.profile_for("weird", "")["kind"] == "blast"
			and P.profile_for("blast", "c4_armed")["size"] > 1.0 and P.profile_for("blast", "")["size"] == 1.0,
			"explosions: looks by kind and item (flashbang flashes, C4 bigger, unknown kind = blast)")
	var ev := ExplosionView.new(world)
	root.add_child(ev)
	var gi := tables.index_of("itype", "grenade_act")
	ev.on_events([{"kind": "explosion", "pos": me, "amount": 3, "text": "blast", "detail": maxi(gi, 0),
			"path": [me, me + Vector3i(1, 0, 0)]}, {"kind": "explosion", "pos": "junk"}, "junk"])
	_check.call(ev.live_count() == 1, "explosions: a blast starts, junk is skipped")
	ev.on_events([{"kind": "explosion", "pos": me, "amount": 8, "text": "flashbang", "detail": 0, "path": []}])
	_check.call(ev.flash_strength() > 0.0, "explosions: a flashbang next to the camera whites the screen")
	_check.call(ev.shake_strength() > 0.0 and ev.shake_offset().length() > 0.0, "explosions: nearby blasts shake")
	for i in 40:
		ev.tick(0.05)
	_check.call(ev.live_count() == 0 and ev.flash_strength() == 0.0 and ev.shake_strength() == 0.0
			and ev.shake_offset() == Vector2.ZERO, "explosions: effects end, the flash and the shake fade")
	var boom := ev.sound_for("blast", 5.0)
	_check.call(boom.data.size() > 40000 and ev.sound_for("blast", 5.0) == boom
			and ev.sound_for("flashbang", 1.0).data.size() < boom.data.size(),
			"explosions: a boom per kind and size, made once (flashbang shorter)")
	ev.flash_rect.free()
	ev.free()

	# The older kinds look as before (pulses only add keys): the same profiles, and a blast's light, fireball and
	# smoke follow the same curves.
	var old := {
		"blast": {"fire": Color(1.0, 0.55, 0.15), "smoke": Color(0.25, 0.24, 0.22), "light": Color(1.0, 0.6, 0.25),
				"time": 0.9, "size": 1.0, "ring": false, "flash": 0.0, "kind": "blast", "smoke_scale": 1.0},
		"fire_blast": {"fire": Color(1.0, 0.4, 0.05), "smoke": Color(0.2, 0.17, 0.15), "light": Color(1.0, 0.45, 0.1),
				"time": 1.4, "size": 1.2, "ring": false, "flash": 0.0, "kind": "fire_blast", "smoke_scale": 1.0},
		"flashbang": {"fire": Color(1.0, 1.0, 0.95), "smoke": Color(0.75, 0.75, 0.75), "light": Color(1.0, 1.0, 1.0),
				"time": 0.5, "size": 0.35, "ring": false, "flash": 1.0, "kind": "flashbang", "smoke_scale": 1.0},
		"shockwave": {"fire": Color(0.8, 0.85, 1.0, 0.5), "smoke": Color(0.5, 0.5, 0.5), "light": Color(0.7, 0.8, 1.0),
				"time": 0.7, "size": 1.0, "ring": true, "flash": 0.0, "kind": "shockwave", "smoke_scale": 1.0},
	}
	var same := true
	for k: String in old:
		same = same and P.profile_for(k, "") == old[k]
	var ev2 := ExplosionView.new(world)
	root.add_child(ev2)
	ev2.on_events([{"kind": "explosion", "pos": me, "amount": 2, "text": "blast", "detail": 0, "path": [me]}])
	var x: Dictionary = ev2._live[0]
	var lit0 := (x["light"] as OmniLight3D).light_energy
	var fire_on := (x["fire"] as Node3D).visible
	var shook := ev2.shake_strength() > 0.0
	ev2.tick(0.3)
	var kb := 0.3 / 0.9
	var curves := (is_equal_approx((x["light"] as OmniLight3D).light_energy, 6.0 * (1.0 - kb * 2.0))
			and is_equal_approx((x["fire"] as Node3D).scale.x, 2.0 * ease(kb * 2.5, 0.4))
			and (x["smoke"] as Node3D).visible and is_equal_approx((x["smoke"] as Node3D).scale.x, 2.0 * (0.4 + kb))
			and is_equal_approx(((x["glow"] as MultiMeshInstance3D).material_override as StandardMaterial3D).albedo_color.a,
				0.35))
	_check.call(same and lit0 == 6.0 and fire_on and shook and curves,
			"explosions: the older kinds look as before (profiles; a blast's light, fireball and smoke)")

	# Pulses: EMP and scrambler a fading ring and a light that rises and falls, no fireball, smoke, flash or shake;
	# radius 0 still a square-wide ring, a huge radius clamped; resonance shakes a little.
	var ep := P.profile_for("emp", "rocket_emp")
	_check.call(not ep["ball"] and ep["fire"] == P.KINDS["emp"]["fire"] and ep["size"] == 1.0 and ep["flash"] == 0.0,
			"explosions: an EMP is a pulse; its item doesn't change it")
	ev2.tick(5.0)
	ev2.on_events([{"kind": "explosion", "pos": me, "amount": 0, "text": "emp", "detail": 0, "path": []},
			{"kind": "explosion", "pos": me, "amount": 999, "text": "scrambler", "detail": 0, "path": []}])
	var e: Dictionary = ev2._live[0] if ev2.live_count() == 2 else {}
	var sc: Dictionary = ev2._live[1] if ev2.live_count() == 2 else {}
	var calm := (not e.is_empty() and not (e["fire"] as Node3D).visible
			and (e["light"] as OmniLight3D).light_energy == 0.0 and ev2.flash_strength() == 0.0
			and ev2.shake_strength() == 0.0 and is_equal_approx(e["r"], 1.0)
			and is_equal_approx(sc["r"], float(ExplosionView.MAX_RADIUS)))
	ev2.tick(0.05)
	calm = calm and (e["light"] as OmniLight3D).light_energy < 0.5
	ev2.tick(0.35)
	var ring := e["ring"] as MeshInstance3D
	var mid := (is_equal_approx((e["light"] as OmniLight3D).light_energy, 2.0) and is_equal_approx(ring.scale.x, 0.5)
			and (ring.material_override as StandardMaterial3D).albedo_color.a < 0.3 and ring.visible
			and not (e["smoke"] as Node3D).visible)
	ev2.tick(0.5)
	_check.call(calm and mid and ev2.live_count() == 0,
			"explosions: EMP and scrambler pulse smoothly (ring, light up and down), no fireball, flash or shake")
	ev2.on_events([{"kind": "explosion", "pos": me, "amount": 8, "text": "resonance", "detail": 0, "path": []}])
	var buzz := ev2.sound_for("emp", 1.0)
	_check.call(ev2.shake_strength() > 0.0 and ev2.shake_strength() <= 0.41 and ev2.flash_strength() == 0.0
			and buzz.data.size() == int(ExplosionView.SOUND_RATE * 0.6) * 2 and ev2.sound_for("emp", 9.0) == buzz
			and ev2.sound_for("resonance", 8.0).data.size() > buzz.data.size(),
			"explosions: resonance shakes a little; pulses buzz or hum, each sound made once")
	# Spells: the area glows in the damage type's colour, fading in and out; other or overlong ids are violet.
	var hp := P.profile_for("spell:heat", "")
	var odd_sp := P.profile_for("spell:" + "x".repeat(300), "")
	_check.call(hp["kind"] == "spell" and not hp["ball"] and not hp["ring"] and hp["light"] == P.SPELL_COLOURS["heat"]
			and odd_sp["fire"] == P.KINDS["spell"]["fire"] and P.profile_for("spell:", "")["kind"] == "spell",
			"explosions: a spell's colour by damage type, violet for others")
	ev2.on_events([{"kind": "explosion", "pos": me, "amount": 1, "text": "spell:cold", "detail": 0,
			"path": [me, me + Vector3i(1, 0, 0), me + Vector3i(0, 1, 0), "x", me + Vector3i(999, 0, 0)]}])
	var sp: Dictionary = ev2._live.back()
	var g := sp["glow"] as MultiMeshInstance3D
	var gmat: StandardMaterial3D = g.material_override as StandardMaterial3D if g != null else null
	var dark := (gmat != null and gmat.albedo_color.a == 0.0 and g.multimesh.instance_count == 3
			and sp["ring"] == null and not (sp["fire"] as Node3D).visible)
	ev2.tick(0.35)
	var lit := gmat != null and is_equal_approx(gmat.albedo_color.a, 0.35) and is_equal_approx(gmat.albedo_color.b, 1.0)
	ev2.tick(0.4)
	_check.call(dark and lit and not ev2._live.has(sp) and ev2.flash_strength() == 0.0,
			"explosions: a spell's squares glow in, out and end (no ring, fireball or flash)")
	var many: Array = []
	many.resize(5000)
	many.fill(me)
	var near_ok := (ExplosionView.near_squares([me, "x", me + Vector3i(999, 0, 0), Vector3(1, 2, 3),
			me + Vector3i(60, -60, 1)], me).size() == 2 and ExplosionView.near_squares("junk", me).is_empty()
			and ExplosionView.near_squares(many, me).size() == ExplosionView.MAX_AREA
			and ExplosionView.near_squares([Vector3i(2147483647, 0, 0)], Vector3i(-2147483647, 0, 0)).is_empty())
	for i in 6:
		ev2.on_events([{"kind": "explosion", "pos": me, "amount": 0, "text": "spell:acid", "detail": 0, "path": [me]}])
	var spells_capped := ev2.spell_count() == ExplosionView.MAX_SPELLS
	ev2.on_events([{"kind": "explosion", "pos": me, "amount": 1, "text": "blast", "detail": 0, "path": []}])
	_check.call(near_ok and spells_capped and ev2.live_count() == ExplosionView.MAX_SPELLS + 2,
			"explosions: only nearby squares glow (first %d looked at); at most %d spells at once, blasts still start"
			% [ExplosionView.MAX_AREA, ExplosionView.MAX_SPELLS])
	ev2.flash_rect.free()
	ev2.free()


## C9 views: over the shoulder the pick still finds what's under the crosshair but the bullet leaves the eyes;
## top-down (the screen centre is the player) mouse-look aiming follows the facing, a click picks what's under the
## mouse, and no crosshair shows.
func _test_views(world: WorldView, me: Vector3i, zp: Vector3i, ui: RequestUI, aim: AimController, cam: Camera3D,
		req: Dictionary) -> void:
	var keep := cam.global_transform
	var eye := world.coords.ms_center_to_world(me) + Vector3(0, 1.5, 0)
	var east := world.coords.ms_center_to_world(zp) + Vector3(0, 1.2, 0)
	var facing := ((east - eye) * Vector3(1, 0, 1)).normalized()
	var mode := ["shoulder"]
	aim.view = func() -> Dictionary: return {"mode": mode[0], "eye": eye, "facing": facing}
	aim.first_person = true
	ui.show_request(req)
	cam.global_position = eye - facing * ViewCamera.SHOULDER_BACK + Vector3(0, ViewCamera.SHOULDER_UP, 0) \
			+ facing.cross(Vector3.UP) * ViewCamera.SHOULDER_RIGHT
	cam.look_at(east)
	var centre := cam.get_viewport().get_visible_rect().size / 2.0
	var line := aim.shot_line(cam, centre, true)
	_check.call(aim.pick(cam, centre, true) == zp and (line[0] as Vector3).is_equal_approx(eye)
			and (line[1] as Vector3).dot((east - eye).normalized()) > 0.98,
			"aim views: over the shoulder the crosshair picks the zombie, the bullet leaves the eyes towards it")
	mode[0] = "top"
	cam.global_position = eye - facing * 8.0 + Vector3(0, 12, 0)
	cam.look_at(eye - Vector3(0, 0.8, 0))
	var top_line := aim.shot_line(cam, centre, true)
	_check.call(aim.pick(cam, centre, true) == zp and (top_line[0] as Vector3).is_equal_approx(eye)
			and (top_line[1] as Vector3).is_equal_approx(facing),
			"aim views: top-down, mouse-look aims along the facing, not at the player under the screen centre")
	var at_zombie := cam.unproject_position(east)
	_check.call(aim.pick(cam, at_zombie) == zp, "aim views: top-down, a click on the zombie picks it")
	aim.update(cam, false)
	_check.call(not aim.crosshair.visible, "aim views: no crosshair top-down")
	ui.clear()
	aim.view = Callable()
	cam.global_transform = keep


func _test_bullets(root: Node, world: WorldView, tables: IdTables, me: Vector3i, zp: Vector3i, ui: RequestUI,
		aim: AimController, cam: Camera3D, req: Dictionary) -> void:
	var B := BulletPhysics
	var nine: Array = B.ammo_profile("9mm")
	var rifle: Array = B.ammo_profile("223")
	_check.call(nine[0] < rifle[0] and B.ammo_profile("")[0] == B.DEFAULT[0], "bullets: rifles are faster, unknown ammo gets a default")
	# zeroed: the path crosses the line of sight at ZERO_M, then drops below it; pistols drop more
	var drops := []
	for prof: Array in [nine, rifle]:
		var r := B.fly(Vector3.ZERO, B.launch_dir(Vector3.FORWARD, prof[0]), prof[0], prof[1], {}, null)
		var y_at := func(z: float) -> float:
			var path: Array = r["path"]
			for i in range(1, path.size()):
				if -path[i].z >= z:
					return lerpf(path[i - 1].y, path[i].y, (z - -path[i - 1].z) / maxf(-path[i].z - -path[i - 1].z, 0.0001))
			return NAN
		drops.append([y_at.call(B.ZERO_M), y_at.call(100.0)])
	_check.call(absf(drops[0][0]) < 0.01 and absf(drops[1][0]) < 0.01, "bullets: sights zeroed at 25 m (%s)" % [drops])
	_check.call(drops[0][1] < drops[1][1] and drops[0][1] < -0.05, "bullets: at 100 m the pistol bullet has dropped more (%s)" % [drops])
	# a zombie figure: aimed at its head / legs, the bullet hits that zone
	var cv := CreatureView.new()
	root.add_child(cv)
	cv.apply(world.snapshot, world)
	aim.creature_view = cv
	var z: CreatureFigure = null
	for uid: int in cv.figures():
		z = cv.figures()[uid]
	var head := Vector3.ZERO
	var leg := Vector3.ZERO
	var torso: MeshInstance3D = null
	for zz: Array in z.hit_zones():
		if zz[1] == "head":
			head = (zz[0] as MeshInstance3D).global_position
		elif zz[1] == "leg_l":
			leg = (zz[0] as MeshInstance3D).global_position
		elif zz[1] == "torso" and torso == null:
			torso = zz[0]
	var eye := world.coords.ms_center_to_world(me) + Vector3(0, 1.6, 0)
	for want: Array in [["head", head], ["leg_l", leg]]:
		var r := B.fly(eye, B.launch_dir(eye.direction_to(want[1]), rifle[0]), rifle[0], rifle[1], cv.figures(), aim.look_ray)
		_check.call(r["hit"] == "creature" and r["zone"] == want[0], "bullets: aimed at the %s, hit the %s (%s)" % [want[0], r.get("zone"), r["hit"]])
	# a model's hit region names a weak point (CreatureFigure.zone_of_hit): the zone is that id, and so is the part
	var region := {}
	if torso != null:
		var arms: Array[MeshInstance3D] = []   # hidden for this shot: from here an arm covers the torso's middle
		for zz: Array in z.hit_zones():
			if zz[1] == "arm_l" or zz[1] == "arm_r":
				arms.append(zz[0])
				(zz[0] as MeshInstance3D).visible = false
		torso.set_meta("zone", "abdomen")
		var at := torso.global_position
		region = B.fly(eye, B.launch_dir(eye.direction_to(at), rifle[0]), rifle[0], rifle[1], cv.figures(), aim.look_ray)
		torso.remove_meta("zone")
		for m in arms:
			m.visible = true
	_check.call(region.get("hit") == "creature" and region.get("zone") == "abdomen"
			and B.cdda_part(str(region.get("zone")), true, {"head": true, "abdomen": true}) == "abdomen",
			"bullets: a model's `hit_abdomen` region is hit as the abdomen weak point (%s)" % [region.get("zone")])
	# soft cover: furniture in front of the zombie's legs doesn't stop the client's bullet (CDDA's path decides)
	var cover := zp - Vector3i(signi(zp.x - me.x), signi(zp.y - me.y), 0)
	var csm: Snapshot.Submap = world.snapshot.submaps.get(CddaCoords.ms_to_sm(cover))
	var cl := CddaCoords.ms_to_local(cover)
	var stopped := {}
	var through := {}
	if cover != me and csm != null:
		var ci := cl.y * CddaCoords.SEEX + cl.x
		var old_furn: int = csm.furn[ci]
		csm.furn[ci] = 1
		stopped = aim.look_ray.cast(eye, eye.direction_to(leg), 30.0, false)
		through = B.fly(eye, B.launch_dir(eye.direction_to(leg), rifle[0]), rifle[0], rifle[1], cv.figures(), aim.look_ray)
		csm.furn[ci] = old_furn
	_check.call(stopped.get("what") == "furniture" and through.get("hit") == "creature",
			"bullets: furniture is soft cover, the bullet flies through it (%s, %s)" % [stopped.get("what"), through.get("hit")])
	_check.call(B.cdda_part("head", true, {"head": true}) == "head" and B.cdda_part("torso", true, {"head": true}) == ""
			and B.cdda_part("arm_l", false, {}) == "arm_l", "bullets: zones map to weak points / body parts")
	# a model's zones: weak point ids a monster has are themselves; body part ids on a humanoid monster try the
	# placeholder's weak points; on a character, body part ids are themselves and anything else the nearest or torso
	var wp := {"head": true, "arm": true, "hindleg": true, "belly": true}
	var monster_ok := (B.cdda_part("belly", true, wp) == "belly" and B.cdda_part("hindleg", true, wp) == "hindleg"
			and B.cdda_part("abdomen", true, wp) == "" and B.cdda_part("hand_l", true, wp) == "arm"
			and B.cdda_part("foot_r", true, wp) == "hindleg" and B.cdda_part("mouth", true, wp) == "head"
			and B.cdda_part("eyes", true, wp) == "head" and B.cdda_part("hand_r", true, {}) == ""
			and B.cdda_part("wing", true, wp) == "" and B.cdda_part("", true, wp) == "")
	var character_ok := (B.BODY_PARTS.all(func(bp: String) -> bool: return B.cdda_part(bp, false, {}) == bp)
			and B.cdda_part("eye", false, {}) == "eyes" and B.cdda_part("hindleg", false, {}) == "leg_l"
			and B.cdda_part("abdomen", false, {}) == "torso" and B.cdda_part("HEAD", false, {}) == "torso"
			and B.cdda_part("x".repeat(500), false, {}) == "torso")
	_check.call(monster_ok and character_ok, "bullets: a model's weak point and body part zones map to CDDA's parts (%s)"
			% [[monster_ok, character_ok]])
	# through the aim controller: a gun in hand answers FIRE with the shot
	var gun := IdTables.Def.new()
	gun.gun = "rifle"
	gun.gun_ammo = "223"
	aim.wielded_gun = func() -> IdTables.Def: return gun
	var zdef: IdTables.Def = tables.def_named("mtype", "mon_zombie")
	var old_wp := zdef.weakpoints
	zdef.weakpoints = {"head": true, "eye": true}
	cam.global_position = eye
	cam.look_at(head)
	ui.show_request(req)
	answers.clear()
	aim.on_fire(cam, Vector2.ZERO, true)
	var a: Dictionary = answers[0] if not answers.is_empty() else {}
	var shot: Dictionary = a.get("shot", {})
	_check.call(a.get("action") == "FIRE" and shot.get("hit_uid") == 8589934593 and shot.get("part") == "head"
			and a.get("pos") == zp and shot.get("quality") is float, "bullets: FIRE carries the client's shot (%s)" % [a])
	_check.call(shot.get("fly") == true and aim.shot_aim.get("sight") is Vector3 and aim.shot_aim.get("ammo") == "223",
			"shots: a client-flown FIRE says fly and keeps the aim (%s)" % [aim.shot_aim])
	_test_shot_requests(aim, ui, cam, req, me, zp)
	_test_horde(root, aim, cv, eye, head)
	_test_wielded_and_vr(aim, ui, cam, req, eye, head)
	_test_melee(aim, eye, head, me, zp)
	_test_techniques(aim, ui, cam, eye, head, zp)
	_test_smash(aim, world, cam, eye, me, zp)
	zdef.weakpoints = old_wp
	aim.wielded_gun = Callable()
	aim.creature_view = null
	cv.free()


const ZUID := 8589934593   # the test zombie


## Strike keys at things: with no creature under the crosshair, furniture (a wall, a door) next to you is smashed at
## its square (SMASH_AT, CDDA's smash by queue_action_at); a floor, a farther square or junk gives no smash.
func _test_smash(aim: AimController, world: WorldView, cam: Camera3D, eye: Vector3, me: Vector3i, zp: Vector3i) -> void:
	var S := AimController
	var away := Vector3i(-signi(zp.x - me.x), -signi(zp.y - me.y), 0)   # the side away from the zombie
	if away == Vector3i.ZERO:
		away = Vector3i(1, 0, 0)
	var side := me + away
	var two := me + away * 2
	var set_furn := func(sq: Vector3i, f: int) -> int:
		var sm: Snapshot.Submap = world.snapshot.submaps.get(CddaCoords.ms_to_sm(sq))
		if sm == null:
			return -1
		var l := CddaCoords.ms_to_local(sq)
		var old: int = sm.furn[l.y * CddaCoords.SEEX + l.x]
		sm.furn[l.y * CddaCoords.SEEX + l.x] = f
		return old
	var at_furn := func(sq: Vector3i) -> Vector3:
		return world.coords.ms_center_to_world(sq) + Vector3(0, 0.5, 0)
	var old_side: int = set_furn.call(side, 1)
	var old_two: int = set_furn.call(two, 0)
	var hit: Variant = aim.smash_at(eye, eye.direction_to(at_furn.call(side)), me)
	cam.global_position = eye
	cam.look_at(at_furn.call(side))
	var act := aim.strike_action("main", cam, aim.aim_point(cam, Vector2.ZERO, true), true, me, "LEFT")
	var kept: Variant = aim.smash_square
	var off_act := aim.strike_action("off", cam, aim.aim_point(cam, Vector2.ZERO, true), true, me, "LEFT")
	_check.call(old_side >= 0 and hit == side and act == S.SMASH_AT and kept == side and off_act == S.SMASH_AT
			and aim.melee_aim.is_empty(), "smash: a strike key at furniture next to you smashes its square (%s %s %s)"
			% [hit, act, kept])
	var taken: Variant = aim.strike_square(S.SMASH_AT)
	var again: Variant = aim.strike_square(S.SMASH_AT)
	aim.smash_square = "junk"
	var junk_sq: Variant = aim.strike_square(S.SMASH_AT)
	_check.call(taken == side and again == null and junk_sq == null and S.cdda_action(S.SMASH_AT) == "smash"
			and S.cdda_action(S.AT_ACTION) == S.AT_ACTION and S.cdda_action("smash") == "smash",
			"smash: its square is taken once and the action goes to CDDA as smash")
	# HandButtons: a mouse hand's click at the same furniture smashes nothing (keys 1 / 2 above still do)
	var click_act := HandButtons.click_strike(aim, aim.strike_action("main", cam, aim.aim_point(cam, Vector2.ZERO, true),
			true, me, "LEFT"), "main")
	var click_sq: Variant = aim.strike_square(S.SMASH_AT)
	_check.call(click_act == "" and click_sq == null and HandButtons.plan(HandButtons.LEFT, "strike", false, false) == "stairs"
			and HandButtons.plan(HandButtons.RIGHT, "empty", false, false) == "grab",
			"hands: a click at furniture next to you with no creature smashes nothing, its square dropped; a weapon "
			+ "then only takes stairs, an empty hand grabs (%s %s)" % [click_act, click_sq])
	# two squares off: out of a smash's reach (CDDA smashes only next to you)
	set_furn.call(side, 0)
	set_furn.call(two, 1)
	var far: Variant = aim.smash_at(eye, eye.direction_to(at_furn.call(two)), me)
	cam.look_at(at_furn.call(two))
	var far_act := aim.strike_action("main", cam, aim.aim_point(cam, Vector2.ZERO, true), true, me, "LEFT")
	# the floor next to you: nothing to smash
	set_furn.call(two, 0)
	var floor_at := world.coords.ms_center_to_world(side)
	var on_floor: Variant = aim.smash_at(eye, eye.direction_to(floor_at), me)
	cam.look_at(floor_at)
	var floor_act := aim.strike_action("main", cam, aim.aim_point(cam, Vector2.ZERO, true), true, me, "LEFT")
	_check.call(far == null and far_act == "fp3d_attack_main_LEFT" and on_floor == null
			and floor_act == "fp3d_attack_main_LEFT" and aim.smash_square == null,
			"smash: furniture two squares off or a bare floor: a plain strike, no smash (%s %s %s %s)"
			% [far, far_act, on_floor, floor_act])
	_check.call(HandButtons.click_strike(aim, floor_act, "main") == "" and HandButtons.click_strike(aim, far_act, "main") == ""
			and HandButtons.click_strike(aim, "fp3d_attack_main_aim_LEFT", "main") == "fp3d_attack_main_aim_LEFT"
			and HandButtons.click_strike(aim, S.AT_ACTION, "main") == S.AT_ACTION
			and HandButtons.click_strike(aim, "fp3d_attack_off_aim_LEFT", "main") == "",
			"hands: a click at a bare floor or farther furniture swings at nothing (keys 1 / 2: the square you face); "
			+ "an aimed strike at a creature or a reach strike goes")
	set_furn.call(side, 1)
	var ray := aim.look_ray
	var junk := [aim.smash_at(Vector3(NAN, 0, 0), Vector3.FORWARD, me), aim.smash_at(eye, Vector3.ZERO, me),
			aim.smash_at(eye, Vector3(INF, 0, 0), me)]
	aim.look_ray = null
	junk.append(aim.smash_at(eye, eye.direction_to(at_furn.call(side)), me))
	aim.look_ray = ray
	_check.call(junk.all(func(x: Variant) -> bool: return x == null), "smash: junk lines or no look ray: no smash")
	set_furn.call(side, old_side)
	set_furn.call(two, old_two)
	aim.melee_aim = {}


## Melee: an aimed strike picks the figure within reach (not past MELEE_REACH_M, not through a wall), names the
## way to it, and answers the swing request for its square once; anything else cancels.
func _test_melee(aim: AimController, eye: Vector3, head: Vector3, me: Vector3i, zp: Vector3i) -> void:
	var S := AimController
	_check.call(S.strike_dir(me, me + Vector3i(-1, 0, 0)) == "LEFT" and S.strike_dir(me, me + Vector3i(2, -2, 0)) == "RIGHTUP"
			and S.strike_dir(me, me + Vector3i(0, 2, 0)) == "DOWN" and S.strike_dir(me, me + Vector3i(2, 1, 0)) == ""
			and S.strike_dir(me, me + Vector3i(3, 0, 0)) == "" and S.strike_dir(me, me) == ""
			and S.strike_dir(me, me + Vector3i(1, 0, 1)) == "", "melee: strike ways (8 ways, 2 squares, this level)")
	var dir := eye.direction_to(head)
	var near := head - dir * 1.5
	var m := aim.melee_from(near, dir)
	_check.call(m.get("uid") == ZUID and m.get("part") == "head" and m.get("square") == zp,
			"melee: a strike at the head picks the zombie's head (%s)" % [m])
	var far := head - dir * (S.MELEE_REACH_M + 1.0)
	_check.call(aim.melee_from(far, dir).is_empty() and aim.melee_aim.is_empty(), "melee: nothing past the reach")
	aim.melee_from(near, dir)
	var a := aim.on_request({"kind": "swing", "id": 41, "cursor": zp, "origin": me, "range": 1, "mode": "main"})
	var s: Dictionary = a.get("shot", {})
	_check.call(a.get("id") == 41 and s.get("end") == zp and s.get("hit_uid") == ZUID and s.get("part") == "head"
			and _bridge_typed(s), "melee: the swing request gets the aimed part (%s)" % [a])
	var again := aim.on_request({"kind": "swing", "id": 42, "cursor": zp})
	aim.melee_from(near, dir)
	var elsewhere := aim.on_request({"kind": "swing", "id": 43, "cursor": zp + Vector3i(0, 1, 0)})
	var bad_id := aim.on_request({"kind": "swing", "id": "x", "cursor": zp})
	_check.call(again.get("cancel") == true and not again.has("shot") and elsewhere.get("cancel") == true
			and not elsewhere.has("shot") and bad_id.is_empty(),
			"melee: one answer per strike, another square cancels (%s, %s)" % [again, elsewhere])
	# by hand (VR): a segment from the hand to the weapon's tip
	var tip := head + dir * 0.2
	var seg := aim.melee_segment(near, tip)
	_check.call(seg.get("uid") == ZUID and seg.get("part") == "head" and seg.get("square") == zp and aim.melee_aim == seg,
			"melee: a hand segment through the head picks the zombie's head (%s)" % [seg])
	var short := aim.melee_segment(near, near + dir * 0.3).is_empty() and aim.melee_aim.is_empty()
	var too_long := aim.melee_segment(head - dir * (S.MELEE_REACH_M + 0.5), head + dir * 0.2).is_empty()
	var junk := aim.melee_segment(Vector3(NAN, 0, 0), tip).is_empty() and aim.melee_segment(near, Vector3(INF, 0, 0)).is_empty() \
			and aim.melee_segment(near, near).is_empty() and aim.melee_aim.is_empty()
	_check.call(short and too_long and junk, "melee: a segment short of the figure, over the reach, or junk picks nothing (%s)"
			% [[short, too_long, junk]])
	var beside := zp + Vector3i(1, 0, 0)   # the player's square for these: the zombie is one square west
	var act := aim.strike_segment("off", near, tip, beside)
	var kept: Dictionary = aim.melee_aim.duplicate()
	var by_hand := aim.on_request({"kind": "swing", "id": 44, "cursor": zp, "origin": beside, "range": 1, "mode": "off"})
	_check.call(act == "fp3d_attack_off_aim_LEFT" and kept.get("uid") == ZUID
			and by_hand.get("shot", {}).get("hit_uid") == ZUID and by_hand.get("shot", {}).get("part") == "head",
			"melee: a strike by hand is the aimed action and answers the swing request (%s, %s)" % [act, by_hand])
	_check.call(seg.get("want") == "stun" and kept.get("want") == "stun" and by_hand.get("action") == "stun",
			"melee: a strike by hand keeps the family its zone calls and sends it (%s, %s)" % [kept, by_hand])
	var knight_sq := zp + Vector3i(2, 1, 0)   # the zombie a knight's move off: the main hand strikes at its square
	var knight := aim.strike_segment("main", near, tip, knight_sq)
	_check.call(knight == S.AT_ACTION and aim.strike_square(knight) == zp and aim.melee_aim.get("uid") == ZUID
			and aim.strike_square("fp3d_attack_main_aim_LEFT") == null,
			"melee: by hand a knight's move off, the main hand strikes at the square (%s, %s)" % [knight, aim.melee_aim])
	_check.call(S.strike_off_way(me, me + Vector3i(2, 1, 0)) and S.strike_off_way(me, me + Vector3i(-1, 2, 0))
			and not S.strike_off_way(me, me + Vector3i(2, 0, 0)) and not S.strike_off_way(me, me + Vector3i(1, 1, 0))
			and not S.strike_off_way(me, me + Vector3i(3, 1, 0)) and not S.strike_off_way(me, me + Vector3i(2, 1, 1))
			and not S.strike_off_way(me, me), "melee: off-way squares (a knight's move within 2, this level)")
	aim.melee_aim = {}
	var off_way := aim.strike_segment("off", near, tip, knight_sq) == "" and aim.melee_aim.is_empty() \
			and aim.strike_square(S.AT_ACTION) == null
	var bad_hand := aim.strike_segment("left", near, tip, beside) == "" and aim.strike_segment("", near, tip, beside) == "" \
			and aim.melee_aim.is_empty()
	var miss := aim.strike_segment("main", near, near + dir * 0.3, beside) == "" and aim.melee_aim.is_empty()
	_check.call(off_way and bad_hand and miss, "melee: the off hand off the 8 ways, an unknown hand or a miss: no action, no aim kept (%s)"
			% [[off_way, bad_hand, miss]])
	# techniques: the zone a strike lands on calls a family, sent as the swing answer's `action`
	var calls := {"head": "stun", "eye": "stun", "leg_l": "down", "leg_r": "down", "leg": "down", "arm_l": "disarm",
			"arm_r": "disarm", "torso": "", "wing": "", "eyes": "stun", "mouth": "stun", "hindleg": "down",
			"foot_l": "down", "foot_r": "down", "arm": "disarm", "hand_l": "disarm", "hand_r": "disarm", "abdomen": "",
			"belly": ""}
	var junk_zones := ["", "HEAD", "Head", "head ", "Eyes", "legs", "hand", "foot", "stun", "x".repeat(500)]
	var call_ok := calls.keys().all(func(zn: String) -> bool: return S.technique_call(zn) == calls[zn]) \
			and junk_zones.all(func(zn: String) -> bool: return S.technique_call(zn) == "")
	var fig: CreatureFigure = aim.creature_view.figures()[ZUID]
	var leg := Vector3.ZERO
	var zones_known := BulletPhysics.CHARACTER_PARTS.keys().all(func(zn: String) -> bool: return calls.has(zn)) \
			and BulletPhysics.MONSTER_PARTS.keys().all(func(zn: String) -> bool: return calls.has(zn)) \
			and BulletPhysics.BODY_PARTS.all(func(zn: String) -> bool: return calls.has(zn))
	for zz: Array in fig.hit_zones():
		zones_known = zones_known and calls.has(zz[1])
		if zz[1] == "leg_l":
			leg = (zz[0] as MeshInstance3D).global_position
	_check.call(call_ok and zones_known,
			"melee: technique_call: head, eyes, mouth stun; legs, feet down; arms, hands disarm; body, wing, junk nothing (%s)"
			% [[call_ok, zones_known]])
	var hm := aim.melee_from(near, dir)
	var ha := aim.on_request({"kind": "swing", "id": 45, "cursor": zp, "origin": me, "range": 1, "mode": "main"})
	var hs: Dictionary = ha.get("shot", {})
	_check.call(hm.get("want") == "stun" and ha.size() == 3 and ha.get("id") == 45 and typeof(ha.get("action")) == TYPE_STRING
			and ha.get("action") == "stun" and hs.get("part") == "head" and hs.get("hit_uid") == ZUID and _bridge_typed(hs)
			and aim._last_call.get("uid") == ZUID and aim._last_call.get("family") == 3,
			"melee: a strike at the head calls a stun: the answer names the head and says action stun (%s)" % [ha])
	var to_leg := eye.direction_to(leg)
	var lm := aim.melee_from(leg - to_leg * 1.5, to_leg)
	var la := aim.on_request({"kind": "swing", "id": 46, "cursor": zp})
	_check.call(lm.get("want") == "down" and lm.get("part") == "" and la.get("action") == "down"
			and la.get("shot", {}).get("part") == "" and _bridge_typed(la.get("shot")),
			"melee: a strike at a leg with no weak point there still answers, calling a takedown (%s, %s)" % [lm, la])
	# a model's `hit_hand_l` region on the zombie (CreatureFigure.zone_of_hit, a humanoid): a disarm, at its arm
	var hand: MeshInstance3D = null
	for zz: Array in fig.hit_zones():
		if zz[1] == "arm_l":
			hand = zz[0]
	var hand_aim := {}
	var hand_ans := {}
	if hand != null:
		hand.set_meta("zone", "hand_l")
		var to_hand := eye.direction_to(hand.global_position)
		hand_aim = aim.melee_from(hand.global_position - to_hand * 1.5, to_hand)
		hand_ans = aim.on_request({"kind": "swing", "id": 48, "cursor": zp})
		hand.remove_meta("zone")
	var zd: IdTables.Def = null
	for x: Snapshot.Creature in aim.world.snapshot.creatures:
		if x.uid == ZUID:
			zd = CreatureView.def_of(aim.world, x)
	var arm_part := BulletPhysics.cdda_part("hand_l", true, zd.weakpoints if zd != null else {})
	_check.call(hand_aim.get("want") == "disarm" and hand_aim.get("part") == arm_part
			and hand_ans.get("action") == "disarm" and hand_ans.get("shot", {}).get("part") == arm_part
			and _bridge_typed(hand_ans.get("shot")),
			"melee: a strike at a model's hand region calls a disarm, at the arm's weak point or the body (%s)" % [hand_ans])
	var by := func(part: String, want: Array) -> Dictionary:   # a melee aim set by hand; want [] = no `want` key
		aim.melee_aim = {"square": zp, "uid": ZUID, "part": part, "quality": 0.5, "time": Time.get_ticks_msec()}
		if not want.is_empty():
			aim.melee_aim["want"] = want[0]
		return aim.on_request({"kind": "swing", "id": 47, "cursor": zp})
	var down: Dictionary = by.call("", ["down"])
	var down_ok: bool = down.size() == 3 and down.get("action") == "down" and _bridge_typed(down.get("shot")) \
			and down["shot"]["part"] == "" and down["shot"]["hit_uid"] == ZUID and aim._last_call.get("family") == 2
	var no_want: Dictionary = by.call("", [])
	var empty_want: Dictionary = by.call("", [""])
	var none_ok := no_want == {"id": 47, "cancel": true} and empty_want == no_want and aim._last_call.is_empty()
	var long_part: Dictionary = by.call("p".repeat(S.MAX_PART_BYTES + 1), ["stun"])
	_check.call(down_ok and none_ok and long_part == no_want,
			"melee: no part but a call answers a shot plus the action; no part and no call, or a part over the cap, cancels (%s)"
			% [[down, no_want, empty_want, long_part]])
	var families := []
	for w: String in S.CALL_FAMILY:
		var r: Dictionary = by.call("head", [w])
		families.append(r.get("action") == w and aim._last_call.get("uid") == ZUID
				and aim._last_call.get("family") == S.CALL_FAMILY[w])
	var junk_wants := []
	for w: Variant in ["sweep", 7, null, "push", "strike", "STUN", "stun ", ["stun"], 3.0, "x".repeat(500)]:
		var r: Dictionary = by.call("head", [w])
		var r2: Dictionary = by.call("", [w])
		junk_wants.append(r.size() == 2 and not r.has("action") and r.get("shot", {}).get("part") == "head"
				and r2 == no_want and aim._last_call.is_empty())
	_check.call(families == [true, true, true] and not junk_wants.has(false),
			"melee: down, stun and disarm are sent and remembered; a junk want sends no action (%s, %s)" % [families, junk_wants])
	aim.melee_aim = {}
	aim._last_call = {}


## Melee techniques: the player's hit names the technique CDDA used (HitFeedback.technique_used, one clean line);
## the crosshair shows it as a note, gold when the swing answer called its family on that creature, and hides
## again when the note is over. A call ends with its own swing (HitFeedback.swing_resolved). Attack events only:
## nothing here confirms a hit.
func _test_techniques(aim: AimController, ui: RequestUI, cam: Camera3D, eye: Vector3, head: Vector3, zp: Vector3i) -> void:
	var hf := aim.hits
	var me := hf.player_uid()
	var z := ZUID
	var used := []
	var on_used := func(uid: int, technique: String, family: int) -> void: used.append([uid, technique, family])
	hf.technique_used.connect(on_used)
	var resolved := []   # swing_resolved: [uid, hit, techniques told before it]
	var on_resolved := func(uid: int, struck: bool) -> void: resolved.append([uid, struck, used.size()])
	hf.swing_resolved.connect(on_resolved)
	var hit := func(attacker: Variant, target: Variant, detail: Variant, more: Dictionary) -> Dictionary:
		var e := {"kind": "attack", "uid": attacker, "other": target, "detail": detail, "pos": Vector3i.ZERO}
		e.merge(more)
		return e
	hf.on_events([hit.call(me, z, 1, {"text": "Leg Sweep", "amount": 2}),
			hit.call(float(me), float(z), 1.0, {"text": " <color_yellow>Feint</color> ", "amount": 1.0})])
	_check.call(used == [[z, "Leg Sweep", 2], [z, "Feint", 1]],
			"techniques: the player's hit with a technique tells the creature, the name and the family (%s)" % [used])
	var after_technique := resolved == [[z, true, 1], [z, true, 2]]
	used.clear()
	resolved.clear()
	hf.on_events([hit.call(me, z, 0, {"text": "Leg Sweep", "amount": 2}), hit.call(z + 4, z, 1, {"text": "Bite", "amount": 1}),
			hit.call(me, me, 1, {"text": "Trip", "amount": 2}), hit.call(me, z, 2, {"text": "Trip", "amount": 2}),
			hit.call(me, -1, 1, {"text": "Trip"}), hit.call(NAN, z, 1, {"text": "Trip"}), hit.call(me, z, "1", {"text": "Trip"}),
			hit.call(me, z, 1, {}), hit.call(me, z, 1, {"text": "", "amount": 2}),
			hit.call(me, z, 1, {"text": "  \t ", "amount": 2}), hit.call(me, z, 1, {"text": 7}), hit.call(me, z, 1, {"text": null}),
			hit.call(me, z, 1, {"text": ["Trip"]}), hit.call(me, z, 1, {"text": {"name": "Trip"}}),
			hit.call(me, z, 1, {"text": "<color_red></color>\n\u202e", "amount": 2})])
	_check.call(used.is_empty(),
			"techniques: a miss, another attacker, a malformed attack, no text, an empty or non-String text: nothing (%s)"
			% [used])
	var ends := [[z, false, 0]]   # the miss, then the eight hits with no name; no one else's, no malformed attack
	for i in 8:
		ends.append([z, true, 0])
	_check.call(after_technique and resolved == ends,
			"techniques: swing_resolved follows each strike of the player at a creature, hit (after its technique) or miss; "
			+ "not anyone else's or a malformed attack (%s, %s)" % [after_technique, resolved])
	hf.swing_resolved.disconnect(on_resolved)
	var junk_amounts: Array = [NAN, -1, 99, "2", 2.5, INF, null, [3], 6, true]
	for a: Variant in junk_amounts:
		hf.on_events([hit.call(me, z, 1, {"text": "Jab", "amount": a})])
	hf.on_events([hit.call(me, z, 1, {"text": "Jab"})])
	var zeros := used.size() == junk_amounts.size() + 1 and used.all(func(u: Array) -> bool: return u == [z, "Jab", 0])
	used.clear()
	for f in HitFeedback.MAX_FAMILY + 1:
		hf.on_events([hit.call(me, z, 1, {"text": "Jab", "amount": f})])
	_check.call(zeros and used.map(func(u: Array) -> int: return u[2]) == [0, 1, 2, 3, 4, 5],
			"techniques: the family is 0..5, a junk amount (NaN, -1, 99, \"2\", none) gives 0 (%s)" % [used])
	used.clear()
	var nasty := "<color_red>Brutal\u202e Strike</color>\n\t\u0007\u200b" + "x".repeat(5000)
	hf.on_events([hit.call(me, z, 1, {"text": nasty, "amount": 5}), hit.call(me, z, 1, {"text": "A".repeat(5000), "amount": 5})])
	var clean: bool = used.size() == 2 and used[0] == [z, "Brutal Strike" + "x".repeat(27), 5] \
			and used[1] == [z, "A".repeat(40), 5]
	for u: Array in used:
		var t: String = u[1]
		clean = clean and t.length() <= HitFeedback.MAX_TECHNIQUE_LEN and not t.contains("<")
		for i in t.length():
			clean = clean and t.unicode_at(i) >= 0x20 and not CddaText.is_hidden(t.unicode_at(i))
	_check.call(clean, "techniques: a hostile name (colour tags, control and direction characters, 5000 long) arrives clean, "
			+ "at most 40 characters (%s)" % [used.map(func(u: Array) -> int: return (u[1] as String).length())])
	used.clear()

	# the note over the crosshair
	var cross := aim.crosshair
	var was_first_person := aim.first_person
	aim.first_person = true
	ui.clear()
	var dir := eye.direction_to(head)
	var near := head - dir * 1.5
	var swing := func() -> String:   # an aimed strike at the zombie's head, its swing request answered
		aim.melee_from(near, dir)
		return str(aim.on_request({"kind": "swing", "id": 60, "cursor": zp}).get("action", ""))
	var blow := func(uid: int, family: int) -> void:   # CDDA's hit event for it
		hf.on_events([hit.call(me, uid, 1, {"text": "Stunning Blow", "amount": family})])
	cross.tick_note(5.0)   # the notes of the events above are over
	var sent: String = swing.call()
	aim.update(cam, false)
	var hidden_before := not cross.visible and not cross.noting() and not cross.marking()
	blow.call(z, 3)
	aim.update(cam, false)
	_check.call(sent == "stun" and hidden_before and cross.noting() and cross.note_called and cross.note == "Stunning Blow"
			and cross.visible and not cross.show_cross and not cross.marking() and aim._last_call.is_empty(),
			"techniques: a called stun that CDDA used shows as a called note, without aiming or a hit marker (%s, %s)"
			% [sent, cross.note])
	var plain := []   # notes that show but aren't called
	swing.call()
	blow.call(z, 2)   # another family than the one called
	plain.append(cross.noting() and not cross.note_called)
	swing.call()
	blow.call(z + 1, 3)   # another creature
	plain.append(cross.noting() and not cross.note_called)
	swing.call()
	blow.call(z, 3)
	var first := cross.note_called
	blow.call(z, 3)   # one call, one note: the second isn't called
	plain.append(first and cross.noting() and not cross.note_called)
	swing.call()
	aim._last_call["time"] = Time.get_ticks_msec() - AimController.CALL_KEEP_MS - 1
	blow.call(z, 3)   # the call is too old
	plain.append(cross.noting() and not cross.note_called)
	aim.melee_aim = {}
	var cancelled := aim.on_request({"kind": "swing", "id": 61, "cursor": zp})
	blow.call(z, 3)   # nothing was called
	plain.append(cancelled.get("cancel") == true and cross.noting() and not cross.note_called)
	swing.call()
	aim._last_call["time"] = Time.get_ticks_msec() - AimController.CALL_KEEP_MS + 2000
	blow.call(z, 3)   # an older call still inside CALL_KEEP_MS
	_check.call(plain == [true, true, true, true, true] and cross.note_called,
			"techniques: another family, another creature, a used-up, old or missing call: the note shows, not called (%s)"
			% [plain])
	# a call ends with its own swing: a later strike that called nothing (plain, a bump) never shows as called
	var ended := []
	swing.call()
	hf.on_events([hit.call(me, z, 0, {})])   # the called strike misses
	ended.append(aim._last_call.is_empty())
	blow.call(z, 3)   # no swing request since: CDDA's own pick of the family that was called
	ended.append(cross.noting() and not cross.note_called)
	swing.call()
	hf.on_events([hit.call(me, z, 1, {})])   # the called strike hits with no technique
	ended.append(aim._last_call.is_empty())
	blow.call(z, 3)
	ended.append(cross.noting() and not cross.note_called)
	swing.call()
	hf.on_events([hit.call(me, z + 1, 0, {})])   # the swing's attack event names another creature: still its end
	ended.append(aim._last_call.is_empty())
	swing.call()
	hf.on_events([hit.call(z + 4, z, 1, {"text": "Bite", "amount": 3}), hit.call(me, me, 1, {}), hit.call(me, z, 2, {}),
			{"kind": "message", "text": "x"}, {"kind": "sound"}])
	var kept: bool = aim._last_call.get("uid") == z   # someone else's or a malformed attack isn't the swing's
	blow.call(z, 3)
	_check.call(ended == [true, true, true, true, true] and kept and cross.note_called,
			"techniques: a call ends with its own swing, a miss or a hit with no technique too: the next technique isn't "
			+ "called; other attacks and messages leave it (%s, %s)" % [ended, kept])
	# the note ends on its own: no hit marker is showing
	cross.tick_note(1.0)
	aim.update(cam, false)
	var still := cross.noting() and cross.visible and cross.note == "Stunning Blow" and not cross.marking()
	cross.tick_note(0.51)
	var over := not cross.noting() and cross.note == "" and not cross.marking()
	aim.update(cam, false)
	_check.call(still and over and not cross.visible,
			"techniques: with no hit marker showing the note ends after 1.5 s and the crosshair hides again (%s)"
			% [[still, over, cross.visible]])
	cross.show_note("Jab", false)
	cross._process(1.0)
	var mid := cross.noting() and not cross.marking()
	cross._process(0.51)
	aim.update(cam, false)
	_check.call(mid and not cross.noting() and not cross.visible,
			"techniques: the crosshair's own frames count the note down with no hit marker showing (%s)"
			% [[mid, cross.note_left]])
	# the marker and the note keep their own time
	var C := AimController.Crosshair
	cross.show_hit(false, false)
	cross.show_note("Jab", true)
	cross._process(0.2)
	var both: bool = cross.marking() and is_equal_approx(cross.hit_left, C.HIT_FADE_S - 0.2) \
			and is_equal_approx(cross.note_left, C.NOTE_S - 0.2)
	cross._process(0.11)
	var marker_first := not cross.marking() and cross.noting()
	cross.tick_hit(5.0)
	var note_kept: bool = is_equal_approx(cross.note_left, C.NOTE_S - 0.31) and cross.note == "Jab" and cross.note_called
	cross.show_hit(true, true)
	cross.tick_note(5.0)
	var marker_kept: bool = cross.marking() and cross.hit_left == C.HIT_FADE_S and not cross.noting()
	cross.tick_hit(0.31)
	_check.call(both and marker_first and note_kept and marker_kept and not cross.marking(),
			"techniques: the marker still fades in 0.3 s beside a note, each counts down on its own (%s)"
			% [[both, marker_first, note_kept, marker_kept]])
	# where the note is drawn: the hand pointer's hint lines (GrabController) are under the centre
	var centre := Vector2(400, 300)
	var at: Vector2 = C.note_at(centre, 80.0)
	var bottom: float = at.y + ThemeDB.fallback_font.get_descent(C.NOTE_SIZE)
	_check.call(is_equal_approx(at.x, centre.x - 40.0) and bottom <= centre.y - 15.0 * C.HEAD_SCALE,
			"techniques: the note is drawn centred over the centre, above the biggest hit marker, not under it (%s, %s)"
			% [at, bottom])
	cross.show_note("", true)
	var empty := not cross.noting()
	cross.show_note("y".repeat(500), false)
	for d: float in [NAN, -1.0, INF]:
		cross.tick_note(d)
	_check.call(empty and cross.note.length() == C.MAX_NOTE_LEN and cross.note_left == C.NOTE_S and not cross.note_called,
			"techniques: an empty note shows nothing, a long one is cut, junk time steps change nothing (%d)"
			% cross.note.length())
	cross.tick_note(5.0)
	aim.update(cam, false)
	aim.first_person = was_first_person
	aim.melee_aim = {}
	aim._last_call = {}
	hf.technique_used.disconnect(on_used)


## Hordes: a flight tests only the figures near its line (at most 64, the nearest along it) and still hits one on it.
func _test_horde(root: Node, aim: AimController, cv: CreatureView, eye: Vector3, head: Vector3) -> void:
	var B := BulletPhysics
	var speed: float = B.ammo_profile("223")[0]
	var dir := B.launch_dir(eye.direction_to(head), speed)
	var side := dir.cross(Vector3.UP).normalized()
	var figs := cv.figures()
	var extra: Array[int] = []
	var add := func(uid: int, at: Vector3) -> void:   # a blob figure standing at `at`
		var f := CreatureFigure.make(Snapshot.Creature.MONSTER, null)
		root.add_child(f)
		f.global_position = at
		figs[uid] = f
		extra.append(uid)
	for i in 400:   # 20 wide, 20 deep, 30-50 m off to the side
		add.call((1 << 40) + i, eye + side * (30.0 + float(i % 20)) + dir * floorf(i / 20.0) * 2.0 - Vector3(0, 1.6, 0))
	var near := B.figures_near_line(figs, eye, dir, speed)
	var r := aim.fly_from(eye, eye.direction_to(head), "223", false)
	_check.call(figs.size() >= 401 and near.size() == 1 and near.has(ZUID) and r.get("answer", {}).get("hit_uid") == ZUID,
			"horde: 400 figures off to the side aren't tested, the zombie on the line is hit (%d of %d)" % [near.size(), figs.size()])
	for i in 100:   # behind the zombie along the line, and one behind the shooter
		add.call((1 << 41) + i, eye + dir * (6.0 + i) - Vector3(0, 1.6, 0))
	add.call(1 << 42, eye - dir * 5.0 - Vector3(0, 1.6, 0))
	near = B.figures_near_line(figs, eye, dir, speed)
	r = aim.fly_from(eye, eye.direction_to(head), "223", false)
	_check.call(near.size() == B.NEAR_MAX and near.has(ZUID) and near.has((1 << 41)) and not near.has(1 << 42)
			and not near.has((1 << 41) + 99) and r.get("answer", {}).get("hit_uid") == ZUID,
			"horde: at most %d on the line, the nearest, none behind the shooter (%d)" % [B.NEAR_MAX, near.size()])
	var slow := B.figures_near_line(figs, eye, dir, 1.0)   # a crawling projectile: the drop margin is capped
	_check.call(B.figures_near_line(figs, Vector3(NAN, 0, 0), dir, speed).is_empty()
			and B.figures_near_line(figs, eye, Vector3.ZERO, speed).is_empty() and slow.size() == B.NEAR_MAX
			and B.figures_near_line({"x": 1, 5: null, 6: "junk"}, eye, dir, speed).is_empty(),
			"horde: bad lines and junk entries give none, a slow projectile's margin is capped")
	for uid in extra:
		(figs[uid] as Node).free()
		figs.erase(uid)


## Only the wielded gun flies (`weapon_wielded`); VR's fire_from() and live_aim.
func _test_wielded_and_vr(aim: AimController, ui: RequestUI, cam: Camera3D, req: Dictionary, eye: Vector3,
		head: Vector3) -> void:
	var flown := []
	for v: Array in [[false], [true], ["yes"], [1], [null], []]:   # [] = no field (an old bridge)
		var r := req.duplicate()
		if not v.is_empty():
			r["weapon_wielded"] = v[0]
		aim.on_request(r)
		ui.show_request(r)
		answers.clear()
		aim.on_fire(cam, Vector2.ZERO, true)
		var a: Dictionary = answers[0] if not answers.is_empty() else {}
		flown.append(a.get("action") == "FIRE" and a.has("shot"))
	_check.call(flown == [false, true, false, false, false, true],
			"wielded: only weapon_wielded true (or no field) flies, else plain FIRE (%s)" % [flown])

	# fire_from: a barrel pose, no camera
	var barrel := eye + Vector3(0.15, -0.3, 0.0)
	var to_head := barrel.direction_to(head)
	ui.clear()
	var none_ok := not aim.fire_from(barrel, to_head)
	var look := req.duplicate()
	look["mode"] = "look"
	ui.show_request(look)
	var look_ok := not aim.fire_from(barrel, to_head)
	var other := req.duplicate()
	other["weapon_wielded"] = false
	aim.on_request(other)
	ui.show_request(other)
	answers.clear()
	var other_ok := not aim.fire_from(barrel, to_head) and answers.is_empty()
	aim.on_request(req)
	ui.show_request(req)
	var kicks := [0]
	var kick := func() -> void: kicks[0] += 1
	aim.fired.connect(kick)
	var bad_ok: bool = not aim.fire_from(barrel, Vector3.ZERO) and not aim.fire_from(Vector3(NAN, 0, 0), to_head) \
			and not aim.fire_from(barrel, Vector3(INF, 0, 0)) and answers.is_empty() and kicks[0] == 0
	var gun: Callable = aim.wielded_gun
	aim.wielded_gun = func() -> IdTables.Def: return null
	var nogun_ok := not aim.fire_from(barrel, to_head) and answers.is_empty()
	aim.wielded_gun = gun
	_check.call(none_ok and look_ok and other_ok and bad_ok and nogun_ok,
			"fire_from: no request, look mode, another gun firing, a bad pose, no gun: false, nothing sent (%s)"
			% [[none_ok, look_ok, other_ok, bad_ok, nogun_ok]])
	var ok := aim.fire_from(barrel, to_head)
	var a: Dictionary = answers[0] if not answers.is_empty() else {}
	var shot: Dictionary = a.get("shot", {})
	_check.call(ok and answers.size() == 1 and a.get("action") == "FIRE" and shot.get("fly") == true
			and shot.get("hit_uid") == ZUID and aim.shot_aim.get("origin") == barrel and kicks[0] == 1,
			"fire_from: flies from the barrel, FIRE says fly, the aim is kept, it kicks (%s)" % [a])
	aim.fired.disconnect(kick)

	# live_aim: each shot request flies from the hand's pose now; junk poses fall back to the kept aim
	aim.shot_aim["sight"] = to_head.rotated(Vector3.UP, 0.5)   # the kept aim now misses
	aim.shot_aim["time"] = Time.get_ticks_msec()
	var pose: Array = [{}]
	aim.live_aim = func() -> Variant: return pose[0]
	var sreq := {"id": 41, "kind": "shot", "shot_error": 0.0, "shot_angle": 0.0}
	var hit_of := func() -> Variant:
		var res := aim.on_request(sreq)
		return res.get("shot", {}).get("hit_uid", -1) if res.get("id") == 41 else null
	var kept: Variant = hit_of.call()
	pose[0] = {"origin": eye, "sight": eye.direction_to(head) * 3.0}
	var live: Variant = hit_of.call()
	var junk := [{}, "x", null, [eye, to_head], {"origin": eye}, {"origin": Vector3(NAN, 0, 0), "sight": to_head},
			{"origin": eye, "sight": Vector3.ZERO}, {"origin": eye, "sight": Vector3(INF, 0, 0)},
			{"origin": eye + Vector3(10, 0, 0), "sight": (eye + Vector3(10, 0, 0)).direction_to(head)},
			{"origin": [1, 2, 3], "sight": to_head}, {"origin": eye, "sight": "up"}]
	var junk_hits := []
	for p: Variant in junk:
		pose[0] = p
		junk_hits.append(hit_of.call())
	aim.live_aim = Callable()
	_check.call(kept != null and kept != ZUID and live == ZUID,
			"live_aim: a burst's shot flies from the live pose, not the kept aim (%s %s)" % [kept, live])
	_check.call(junk_hits.all(func(x: Variant) -> bool: return x != null and x != ZUID),
			"live_aim: junk poses are ignored, the kept aim flies (%s)" % [junk_hits])
	ui.clear()


## Hit feedback: only CDDA's events confirm hits: the player's projectile event confirms the damage / death on the
## creature it names that came before it in the same batch.
func _test_hits(aim: AimController, ui: RequestUI, cam: Camera3D, tables: IdTables) -> void:
	var hf := aim.hits
	var got := []
	hf.hit_confirmed.connect(func(uid: int, part: String, amount: int, killed: bool) -> void:
		got.append([uid, part, amount, killed]))
	var shots := []   # shot_confirmed: the shots' hits only
	hf.shot_confirmed.connect(func(uid: int, part: String, amount: int, killed: bool) -> void:
		shots.append([uid, part, amount, killed]))
	var me := hf.player_uid()
	var head := tables.body_parts.find("head")
	var torso := tables.body_parts.find("torso")
	var z := ZUID
	var shot_by := func(shooter: Variant, hit: Variant) -> Dictionary:
		return {"kind": "projectile", "uid": shooter, "other": hit, "pos": Vector3i.ZERO, "path": []}
	var dmg := func(uid: Variant, amount: Variant, part: Variant) -> Dictionary:
		return {"kind": "damage", "uid": uid, "amount": amount, "detail": part, "pos": Vector3i.ZERO}
	_check.call(me == 1 and head >= 0 and torso >= 0, "hits: the player is uid 1, the tables name head and torso")
	var death := func(uid: Variant) -> Dictionary:
		return {"kind": "death", "uid": uid, "pos": Vector3i.ZERO}
	# CDDA's order: the shot's damage, then its projectile event, in one batch
	hf.on_events([dmg.call(z, 7, torso), shot_by.call(me, z)])
	var cross := aim.crosshair
	_check.call(got == [[z, "torso", 7, false]] and shots == got and cross.marking()
			and cross.hit_color == AimController.Crosshair.HIT_WHITE and cross.hit_scale == 1.0 and hf.ticks == 1,
			"hits: damage then the player's projectile in one batch confirms a hit, a shot's (%s)" % [got])
	aim.first_person = true
	ui.clear()
	aim.update(cam, false)
	var shows := aim.crosshair.visible and not aim.crosshair.show_cross
	hf.on_events([dmg.call(z, 20.0, head), shot_by.call(me, z)])
	_check.call(got.size() == 2 and got[1] == [z, "head", 20, false] and cross.hit_scale == AimController.Crosshair.HEAD_SCALE and shows,
			"hits: a head hit is a bigger marker, shown without aiming (%s)" % [got])
	hf.on_events([dmg.call(z, 12, head), death.call(z), shot_by.call(me, z)])
	_check.call(got.size() == 4 and got[2] == [z, "head", 12, false] and got[3] == [z, "head", 12, true]
			and cross.hit_color == AimController.Crosshair.HIT_RED, "hits: damage and death before the projectile: hit, then a red kill (%s)" % [got])
	cross.tick_hit(0.31)
	aim.update(cam, false)
	_check.call(not cross.marking() and not cross.visible, "hits: the marker fades in 0.3 s")

	# a monster's weak point (the damage event's text) is the part: an eye is a head marker; anything that is no
	# plain id falls back to the body part
	got.clear()
	var wp_dmg := func(text: Variant) -> Dictionary:
		var d0: Dictionary = dmg.call(z, 5, torso)
		d0["text"] = text
		return d0
	hf.on_events([wp_dmg.call("eye"), shot_by.call(me, z)])
	var eye_big := cross.hit_scale == AimController.Crosshair.HEAD_SCALE
	for t: Variant in ["leg_joint", "<b>x", "a".repeat(HitFeedback.MAX_PART_LEN + 1), "", 7, "héad", "head\n", null]:
		hf.on_events([wp_dmg.call(t), shot_by.call(me, z)])
	var parts: Array = got.map(func(g: Array) -> Variant: return g[1])
	_check.call(eye_big and parts == ["eye", "leg_joint", "torso", "torso", "torso", "torso", "torso", "torso", "torso"],
			"hits: a monster's weak point names the part, an eye is a head hit, junk text is the body part (%s)" % [parts])
	cross.tick_hit(0.31)

	# a burst: each projectile event claims only the damage since the one before
	got.clear()
	hf.on_events([dmg.call(z + 1, 3, torso), shot_by.call(me, z + 1), dmg.call(z + 1, 4, head), shot_by.call(me, z + 1),
			shot_by.call(me, z + 1)])
	_check.call(got == [[z + 1, "torso", 3, false], [z + 1, "head", 4, false]],
			"hits: a burst credits each shot's own damage once (%s)" % [got])
	# a later batch, after the projectile, an earlier batch: nothing
	got.clear()
	hf.on_events([dmg.call(z + 1, 5, torso)])
	var later := got.is_empty()
	hf.on_events([shot_by.call(me, z + 1), dmg.call(z + 1, 5, torso), death.call(z + 1)])
	var after := got.is_empty()
	_check.call(later and after, "hits: damage in a later batch or after the projectile event isn't the player's (%s)" % [got])
	# another creature, a miss in between, an ally's projectile
	hf.on_events([dmg.call(z + 3, 5, torso), death.call(z + 3), shot_by.call(me, z + 2)])
	var other := got.is_empty()
	hf.on_events([dmg.call(z + 2, 5, torso), shot_by.call(me, 0), shot_by.call(me, z + 2)])
	var missed := got.is_empty()
	hf.on_events([dmg.call(z + 2, 5, torso), shot_by.call(z + 4, z + 2)])
	var ally := got.is_empty()
	hf.on_events([dmg.call(z + 2, 6, torso), death.call(z + 2), shot_by.call(z + 4, z + 2), shot_by.call(me, z + 2)])
	var ally_first := got.is_empty()
	hf.on_events([dmg.call(z + 2, 6, torso), shot_by.call(z + 2, me), shot_by.call(me, z + 2)])
	var at_me := got.is_empty()
	_check.call(other and missed and ally and ally_first and at_me,
			"hits: damage on another creature, before the player's miss, an ally's or a monster's projectile: nothing (%s)"
			% [[other, missed, ally, ally_first, at_me]])
	hf.on_events([dmg.call(z + 3, 5, torso), dmg.call(z + 2, 8, torso), dmg.call(me, 9, torso), shot_by.call(me, z + 2)])
	_check.call(got == [[z + 2, "torso", 8, false]], "hits: of several creatures hurt, only the one shot counts (%s)" % [got])
	# junk
	got.clear()
	hf.on_events(["junk", 5, null, {"kind": 7, "uid": z + 5}, {"kind": "damage"}, dmg.call("x", 5, torso),
			dmg.call(z + 5, -3, torso), dmg.call(z + 5, NAN, torso), dmg.call(z + 5, "5", torso), dmg.call(z + 5, 1e12, torso),
			dmg.call(z + 5, 4.5, torso), dmg.call(z + 5, 5, -1), dmg.call(z + 5, 5, "head"), dmg.call(z + 5, 5, INF),
			{"kind": "death", "uid": [z + 5]}, death.call(-1), shot_by.call(me, z + 5)])
	hf.on_events([shot_by.call(me, -4), shot_by.call(1.5, z), shot_by.call(me, NAN), shot_by.call(me, 1e300), shot_by.call(me, me),
			{"kind": "projectile", "uid": me, "other": "z"}, {"kind": "projectile"}])
	var junk_ok := got.is_empty()
	hf.on_events([dmg.call(z + 5, 9, 99999), {"kind": "damage", "uid": z + 5, "amount": 2}, shot_by.call(me, z + 5)])
	_check.call(junk_ok and got == [[z + 5, "", 9, false], [z + 5, "", 2, false]],
			"hits: junk events are skipped, an unknown or missing body part is \"\" (%s)" % [got])
	# melee: the player's hit attack, then damage from the player on that creature (messages may come between)
	got.clear()
	var strike := func(attacker: Variant, target: Variant, hit: Variant) -> Dictionary:
		return {"kind": "attack", "uid": attacker, "other": target, "detail": hit, "pos": Vector3i.ZERO}
	var hurt_by := func(uid: Variant, amount: Variant, part: Variant, source: Variant) -> Dictionary:
		var d: Dictionary = dmg.call(uid, amount, part)
		d["other"] = source
		return d
	var said := {"kind": "message", "text": "You hit the zombie."}
	var strikes := []
	hf.strike_confirmed.connect(func(uid: int, part: String, amount: int, killed: bool) -> void:
		strikes.append([uid, part, amount, killed]))
	var shots0 := shots.size()
	hf.on_events([strike.call(me, z + 6, 1), said, hurt_by.call(z + 6, 9, torso, me)])
	var one := got == [[z + 6, "torso", 9, false]] and strikes == got
	hf.on_events([strike.call(me, z + 6, 1), hurt_by.call(z + 6, 11, head, me), {"kind": "sound", "amount": 5},
			death.call(z + 6), shot_by.call(me, z + 6)])
	_check.call(one and got.size() == 3 and got[1] == [z + 6, "head", 11, false] and got[2] == [z + 6, "head", 11, true]
			and strikes == got and shots.size() == shots0,
			"hits: melee: the player's hit, then its damage and death confirm, never again for a shot (%s)" % [got])
	got.clear()
	hf.on_events([strike.call(me, z + 7, 0), hurt_by.call(z + 7, 5, torso, me)])
	var miss := got.is_empty()
	hf.on_events([strike.call(z + 4, z + 7, 1), hurt_by.call(z + 7, 5, torso, z + 4)])
	var ally_hit := got.is_empty()
	hf.on_events([strike.call(me, z + 7, 1), hurt_by.call(z + 7, 5, torso, 0), hurt_by.call(z + 7, 5, torso, me)])
	var bleed := got.is_empty()
	hf.on_events([strike.call(me, z + 7, 1), dmg.call(z + 7, 5, torso)])
	var no_source := got.is_empty()
	hf.on_events([strike.call(me, z + 7, 1), hurt_by.call(z + 8, 5, torso, me), hurt_by.call(z + 7, 5, torso, me)])
	var elsewhere := got.is_empty()
	hf.on_events([strike.call(me, z + 7, 1), {"kind": "turn_end"}, hurt_by.call(z + 7, 5, torso, me)])
	var next_turn := got.is_empty()
	hf.on_events([strike.call(me, z + 7, 1), death.call(z + 7)])
	var no_damage := got.is_empty()
	hf.on_events([strike.call(me, me, 1), hurt_by.call(me, 5, torso, me), strike.call(me, z + 7, "1"),
			hurt_by.call(z + 7, 5, torso, me), strike.call(me, z + 7, 2), hurt_by.call(z + 7, 5, torso, me),
			strike.call(NAN, z + 7, 1), hurt_by.call(z + 7, 5, torso, me), {"kind": "attack"}, hurt_by.call(z + 7, 5, torso, me)])
	var junk := got.is_empty()
	var strikes_before := strikes.size()
	hf.on_events([dmg.call(z + 7, 7, torso), shot_by.call(me, z + 7)])
	_check.call(got.size() == 1 and strikes.size() == strikes_before, "hits: a shot's hit isn't a strike (%s)" % [strikes])
	got.clear()
	_check.call(miss and ally_hit and bleed and no_source and elsewhere and next_turn and no_damage and junk,
			"hits: melee: a miss, an ally's hit, other or no source, another creature, a later turn, junk: nothing (%s)"
			% [[miss, ally_hit, bleed, no_source, elsewhere, next_turn, no_damage, junk]])
	_test_strike_runs(aim, me, head, torso)
	var snd := HitFeedback.tick_stream()
	_check.call(snd.data.size() == int(HitFeedback.TICK_RATE * HitFeedback.TICK_S) * 2 and HitFeedback.tick_stream() == snd
			and hf.ticks >= 5, "hits: a short tick, made once, plays per confirmation (%d)" % hf.ticks)
	aim.first_person = false


## Several creatures struck by one swing (a technique that strikes around hits the others before the main hit's
## damage comes): each creature the player hit waits for its own damage, anyone else's attack ends the run, and a
## run holds at most HitFeedback.MAX_RUN creatures. `head`, `torso`: body part indices.
func _test_strike_runs(aim: AimController, me: int, head: int, torso: int) -> void:
	var hf := aim.hits
	var got := []
	var strikes := []
	var used := []
	var on_hit := func(uid: int, part: String, amount: int, killed: bool) -> void: got.append([uid, part, amount, killed])
	var on_strike := func(uid: int, part: String, amount: int, killed: bool) -> void: strikes.append([uid, part, amount, killed])
	var on_used := func(uid: int, technique: String, family: int) -> void: used.append([uid, technique, family])
	hf.hit_confirmed.connect(on_hit)
	hf.strike_confirmed.connect(on_strike)
	hf.technique_used.connect(on_used)
	var a := ZUID + 20
	var b := ZUID + 21
	var c := ZUID + 22
	var strike := func(attacker: Variant, target: Variant, hit: Variant) -> Dictionary:
		return {"kind": "attack", "uid": attacker, "other": target, "detail": hit, "pos": Vector3i.ZERO}
	var hurt := func(uid: Variant, amount: Variant, part: Variant, source: Variant) -> Dictionary:
		return {"kind": "damage", "uid": uid, "amount": amount, "detail": part, "other": source, "pos": Vector3i.ZERO}
	var death := func(uid: Variant) -> Dictionary:
		return {"kind": "death", "uid": uid, "pos": Vector3i.ZERO}
	var shot_by := func(shooter: Variant, hit: Variant) -> Dictionary:
		return {"kind": "projectile", "uid": shooter, "other": hit, "pos": Vector3i.ZERO, "path": []}
	var wide: Dictionary = strike.call(me, a, 1)
	wide["text"] = "Wide Strike"
	wide["amount"] = 1
	hf.on_events([wide, strike.call(me, b, 1), hurt.call(b, 4, torso, me), strike.call(me, c, 0), hurt.call(a, 9, head, me)])
	_check.call(got == [[b, "torso", 4, false], [a, "head", 9, false]] and strikes == got and used == [[a, "Wide Strike", 1]],
			"hits: melee: two creatures hit by one swing, a miss on a third between: both confirm, each on its own damage (%s)"
			% [got])
	got.clear()
	strikes.clear()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), hurt.call(b, 4, torso, me), death.call(b),
			{"kind": "message", "text": "The zombie falls."}, hurt.call(a, 9, head, me), death.call(a), death.call(a)])
	_check.call(got == [[b, "torso", 4, false], [b, "torso", 4, true], [a, "head", 9, false], [a, "head", 9, true]]
			and strikes == got,
			"hits: melee: one of the creatures dies in the middle: its kill, the other still confirms (%s)" % [got])
	got.clear()
	strikes.clear()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), hurt.call(b, 4, torso, me), strike.call(ZUID + 4, a, 1),
			hurt.call(a, 9, head, me)])
	var ally := got == [[b, "torso", 4, false]] and strikes == got
	got.clear()
	strikes.clear()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), strike.call(me, c, 2), hurt.call(a, 9, head, me),
			hurt.call(b, 4, torso, me)])
	var malformed := got.is_empty()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), hurt.call(c, 3, torso, me), hurt.call(a, 9, head, me),
			hurt.call(b, 4, torso, me)])
	var elsewhere := got.is_empty()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), death.call(b), hurt.call(a, 9, head, me)])
	var early_death := got.is_empty()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), hurt.call(b, 4, torso, 0), hurt.call(a, 9, head, me)])
	var bleed := got.is_empty()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), {"kind": "turn_end"}, hurt.call(a, 9, head, me)])
	var next_turn := got.is_empty()
	_check.call(ally and malformed and elsewhere and early_death and bleed and next_turn and strikes.is_empty(),
			"hits: melee: someone else's or a malformed attack, damage elsewhere or from no one, a death with no damage, "
			+ "a later turn end the whole run (%s)" % [[ally, malformed, elsewhere, early_death, bleed, next_turn]])
	hf.on_events([strike.call(me, a, 1), strike.call(me, a, 0), hurt.call(a, 5, torso, me), strike.call(me, a, 1), death.call(a)])
	var again := got == [[a, "torso", 5, false]]
	got.clear()
	strikes.clear()
	hf.on_events([strike.call(me, a, 1), strike.call(me, b, 1), hurt.call(b, 4, torso, me), hurt.call(a, 9, head, me),
			shot_by.call(me, a), shot_by.call(me, b)])
	_check.call(again and got.size() == 2 and strikes == got,
			"hits: melee: the player's miss leaves the run alone, a new hit starts that creature again, a run's damage is "
			+ "never a shot's (%s)" % [got])
	# bounds
	var first := ZUID + 100
	var crowd := func(n: int) -> Array:   # the player hits n different creatures
		var ev := []
		for i in n:
			ev.append(strike.call(me, first + i, 1))
		return ev
	got.clear()
	var full: Array = crowd.call(HitFeedback.MAX_RUN)
	full.append(hurt.call(first, 3, torso, me))
	hf.on_events(full)
	var at_bound := got == [[first, "torso", 3, false]]
	got.clear()
	var many: Array = crowd.call(70)
	many.append_array([hurt.call(first + 69, 3, torso, me), hurt.call(first, 3, torso, me), hurt.call(first + 68, 3, torso, me)])
	hf.on_events(many)
	_check.call(at_bound and got == [[first + 69, "torso", 3, false]],
			"hits: melee: a run holds 64 creatures; the 65th hit ends it and starts a new one: of 70 struck the first one's "
			+ "damage isn't confirmed, the last one's is (%s, %s)" % [at_bound, got])
	got.clear()
	var filler: Array = []
	filler.resize(HitFeedback.MAX_EVENTS - 2)
	filler.fill({"kind": "message", "text": "x"})
	var inside: Array = filler + [strike.call(me, a, 1), hurt.call(a, 2, torso, me)]
	var outside: Array = filler + [{"kind": "sound"}, strike.call(me, a, 1), hurt.call(a, 2, torso, me)]
	hf.on_events(inside)
	var in_cap := got == [[a, "torso", 2, false]]
	got.clear()
	hf.on_events(outside)
	_check.call(in_cap and got.is_empty(), "hits: events past the 4096th of a batch are ignored (%s)" % [got])
	aim.crosshair.tick_note(5.0)   # the note of this test's technique
	aim.crosshair.tick_hit(5.0)
	hf.hit_confirmed.disconnect(on_hit)
	hf.strike_confirmed.disconnect(on_strike)
	hf.technique_used.disconnect(on_used)


## A gun model's named parts (later models carry the same names as markers).
## Gun fouling on any model (GunGrime): the one dirt mapping, CDDA's symbol steps, and grime shells over a model's
## meshes that leave its own materials and overlay alone, come off at 0 and stay bounded.
func _test_gun_grime(root: Node) -> void:
	var same := true
	for dd: int in [-99999, -1, 0, 1, 1000, 2000, 4999, 6000, 9999, 10000, 10001, 99999]:
		same = same and GunGrime.grime_for(dd) == WeaponViewmodel.grime_for(dd)
	var steps := [-1, 0, 1999, 2000, 3999, 4000, 9999, 10000, 99999].map(func(d: int) -> int: return GunGrime.step_for(d))
	_check.call(same and GunGrime.grime_for(6000) == 0.6 and GunGrime.grime_for(-1) == 0.0
			and steps == [0, 0, 0, 1, 1, 2, 4, 5, 5], "gun grime: one mapping for models, viewmodel and icons; CDDA's symbol steps (%s)" % [steps])

	var sh: Shader = load("res://scripts/combat/grime_overlay.gdshader")
	var names := []
	if sh != null:
		for u: Dictionary in sh.get_shader_uniform_list():
			names.append(u.get("name"))
	_check.call(sh != null and sh.get_mode() == Shader.MODE_SPATIAL
			and ["grime", "box_centre", "half_extents", "push"].all(func(x: String) -> bool: return x in names),
			"gun grime: the shell shader loads with its uniforms (%s)" % [names])

	# A model: a box body, a barrel nested under it, a node with no mesh, an empty mesh; an outline overlay and own
	# materials that must stay as they are.
	var model := Node3D.new()
	root.add_child(model)
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.04, 0.12, 0.2)
	body.mesh = bm
	var own := StandardMaterial3D.new()
	body.material_override = own
	var outline := StandardMaterial3D.new()
	body.material_overlay = outline
	model.add_child(body)
	var barrel := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.01
	cm.bottom_radius = 0.01
	cm.height = 0.3
	barrel.mesh = cm
	barrel.position = Vector3(0, 0.04, -0.2)
	body.add_child(barrel)
	model.add_child(Node3D.new())
	var empty := MeshInstance3D.new()
	model.add_child(empty)
	var shells := func() -> Array:
		return GunGrime.meshes(model).map(func(mi: MeshInstance3D) -> Variant: return mi.get_node_or_null(GunGrime.SHELL))
	var n := GunGrime.apply(model, 0.5)
	var s: Array = shells.call()
	var bs := body.get_node_or_null(GunGrime.SHELL) as MeshInstance3D
	var bmat := bs.material_override as ShaderMaterial if bs != null else null
	_check.call(n == 2 and s.size() == 2 and s.all(func(x: Variant) -> bool: return x is MeshInstance3D) and bs != null
			and bs.mesh == bm and bmat != null and bmat.shader == sh and bmat.get_shader_parameter("grime") == 0.5
			and bmat.get_shader_parameter("half_extents") == bm.get_aabb().size / 2.0
			and bmat.get_shader_parameter("box_centre") == bm.get_aabb().get_center()
			and bs.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and bmat.render_priority == WorldLighting.UNDER_PRIORITY,
			"gun grime: each mesh of a model wears a shell sized to its box, at the level (%d meshes)" % n)
	_check.call(body.material_override == own and body.material_overlay == outline and bm.material == null
			and barrel.material_overlay == null, "gun grime: the model's own materials and overlay are left alone")
	var count_before := body.get_child_count()
	n = GunGrime.apply(model, 0.8)
	_check.call(n == 2 and body.get_child_count() == count_before and is_equal_approx(GunGrime.level_of(model), 0.8)
			and ((barrel.get_node(GunGrime.SHELL) as MeshInstance3D).material_override as ShaderMaterial)
					.get_shader_parameter("grime") == 0.8,
			"gun grime: a new level changes the shells, adds none")
	n = GunGrime.apply(model, 0.0)
	_check.call(n == 0 and (shells.call() as Array).all(func(x: Variant) -> bool: return x == null)
			and GunGrime.level_of(model) == 0.0 and body.material_overlay == outline, "gun grime: level 0 takes the shells off")
	GunGrime.apply(model, 0.6)
	var junk := [GunGrime.apply(model, NAN), GunGrime.apply(model, -2.0), GunGrime.apply(null, 0.5)]
	var cleaned := (shells.call() as Array).all(func(x: Variant) -> bool: return x == null)
	GunGrime.apply(model, 7.0)
	_check.call(junk == [0, 0, 0] and cleaned and GunGrime.level_of(model) == 1.0,
			"gun grime: NaN or below 0 is clean, above 1 is 1, no model is nothing")
	model.free()

	# Bounded: a huge model gets MAX_MESHES shells, a deep one only MAX_DEPTH levels down.
	var wide := Node3D.new()
	for i in GunGrime.MAX_MESHES + 40:
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		wide.add_child(mi)
	var deep := Node3D.new()
	var at: Node = deep
	for i in GunGrime.MAX_DEPTH + 4:
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		at.add_child(mi)
		at = mi
	_check.call(GunGrime.apply(wide, 0.5) == GunGrime.MAX_MESHES and GunGrime.apply(deep, 0.5) == GunGrime.MAX_DEPTH,
			"gun grime: at most %d meshes, %d levels deep" % [GunGrime.MAX_MESHES, GunGrime.MAX_DEPTH])
	wide.free()
	deep.free()


func _test_gun_parts() -> void:
	var VM := WeaponViewmodel
	var want := {"pistol": ["Muzzle", "Grip", "MagWell", "Magazine", "Slide"], "long": ["Muzzle", "Grip", "MagWell",
			"Magazine", "Bolt"], "launcher": ["Muzzle", "Grip", "MagWell"]}
	for s: String in want:
		var m := VM.build(s, 0.5)
		var names: Array = want[s]
		var have := names.filter(func(n: String) -> bool: return m.get_node_or_null(NodePath(n)) != null)
		var muzzle := m.get_node_or_null("Muzzle") as Marker3D
		var front := INF
		for n: Node in m.get_children():
			var mi := n as MeshInstance3D
			if mi != null:
				var box := mi.transform * mi.get_aabb()
				front = minf(front, box.position.z)
		var markers_ok := m.get_node_or_null("Grip") is Marker3D and m.get_node_or_null("MagWell") is Marker3D
		var mag := m.get_node_or_null("Magazine")
		var mag_ok := mag == null if s == "launcher" else (mag is MeshInstance3D
				and VM.grime_materials(m).has(((mag as MeshInstance3D).mesh as PrimitiveMesh).material))
		_check.call(have.size() == names.size() and muzzle != null and markers_ok and mag_ok
				and muzzle.position.z <= front + 1e-4 and muzzle.basis.z.is_equal_approx(Vector3.BACK),
				"gun parts: a %s has %s, the muzzle at the front looking down -z (%s, %.3f vs %.3f)"
				% [s, names, have, muzzle.position.z if muzzle != null else NAN, front])
		m.free()
	for s: String in ["bow", "melee", "item"]:
		var m := VM.build(s)
		_check.call(m.get_node_or_null("Muzzle") == null and m.get_children().all(func(n: Node) -> bool: return n is MeshInstance3D),
				"gun parts: a %s has none" % s)
		m.free()


## Muzzle flash: a gun's kick shows a star at its muzzle for FLASH_S and lights it, both at most once every
## FLASH_GAP_S (a burst at any rate never flashes over 3 times a second, and nothing shows between flashes), none
## for a knife or with `flashes` off.
func _test_muzzle_flash(root: Node, tables: IdTables) -> void:
	var VM := WeaponViewmodel
	var rifle := tables.index_of("itype", "remington_870")
	var pistol := tables.index_of("itype", "glock_19")
	var knife := tables.index_of("itype", "knife_combat")
	var vm := WeaponViewmodel.new()
	root.add_child(vm)
	vm.set_item(rifle, tables)
	var under_muzzle := vm._root.get_node_or_null("Muzzle/Flash") != null and not vm.flashing() and not vm.lit()
	vm.kick()
	var on := vm.flashing() and vm.lit()
	vm._process(VM.FLASH_S * 0.5)
	var fading := vm.flashing() and vm._flash.scale.x < 1.0 and vm._flash.scale.x > 0.5
	vm._process(VM.FLASH_S)
	var off := not vm.flashing() and not vm.lit()
	_check.call(rifle > 0 and under_muzzle and on and fading and off,
			"muzzle flash: a shot shows the star and the light at the muzzle, gone after %.2f s" % VM.FLASH_S)
	# bursts of 3 s at 20, 10 and 3.3 shots a second, at 60 frames a second: the star only shows when a flash
	# starts (no re-show, no pulse in between), and no 4 flashes start within one second
	var bursts := []
	var bursts_ok := true
	for period: float in [0.05, 0.1, 0.3]:
		vm._process(1.0)
		var starts: Array[float] = []
		var shows := 0
		var was := vm.flashing()
		var t := 0.0
		var next := 0.0
		while t < 3.0:
			if t >= next:
				vm.kick()
				next += period
				if vm._flash_t == VM.FLASH_S:
					starts.append(t)
			shows += 1 if vm.flashing() and not was else 0
			vm._process(1.0 / 60.0)
			was = vm.flashing()
			t += 1.0 / 60.0
		var spaced := not starts.is_empty()
		for i in starts.size() - 3:
			spaced = spaced and starts[i + 3] - starts[i] > 1.0
		bursts_ok = bursts_ok and spaced and shows == starts.size() and starts.size() <= 9
		bursts.append([period, starts.size(), shows])
	_check.call(bursts_ok, "muzzle flash: bursts at 20, 10 and 3.3 shots a second flash under 3 times a second, "
			+ "nothing between ([period, flashes, shown] %s)" % [bursts])
	vm._process(1.0)
	vm.flashes = false
	vm.kick()
	var dark := not vm.flashing() and not vm.lit()
	vm.flashes = true
	vm._process(1.0)
	vm.kick()
	vm.flashes = false
	vm._process(0.001)
	dark = dark and not vm.flashing() and not vm.lit()
	vm.flashes = true
	vm._process(1.0)
	vm.set_item(pistol, tables)
	var rebuilt := vm._root.get_node_or_null("Muzzle/Flash") != null and not vm.flashing()
	vm.kick()
	var pistol_on := vm.flashing() and vm.lit()
	vm.set_item(knife, tables)
	vm.kick()
	_check.call(dark and rebuilt and pistol_on and not vm.flashing() and vm._flash == null,
			"muzzle flash: none with flashes off (and one showing goes), a new gun gets its own, a knife has none")
	vm.set_item(pistol, tables)
	vm._process(1.0)
	vm.suppressed = true
	vm.kick()
	vm._process(0.001)
	var hushed := not vm.flashing() and not vm.lit() and vm.rotation.x > 0.0
	vm.suppressed = false
	vm._process(1.0)
	vm.kick()
	_check.call(hushed and vm.flashing(), "muzzle flash: none from a suppressed gun (it still recoils), back without one")
	vm.free()


## Throw where you look (simulated gaze): a throw-mode request's cursor follows the eyes' square and the throw goes
## there; the head's gaze, the setting off, junk gaze, the own square and gun aim leave everything as it was.
func _test_gaze_throw(world: WorldView, me: Vector3i, zp: Vector3i, ui: RequestUI, aim: AimController, cam: Camera3D,
		req: Dictionary) -> void:
	var from := world.coords.ms_center_to_world(me) + Vector3(0, 1.5, 0)   # the eyes
	var to_zombie := (world.coords.ms_center_to_world(zp) + Vector3(0, 1.0, 0) - from).normalized()
	var g := [{"from": from, "dir": to_zombie, "eyes": true}]
	aim.gaze = func() -> Variant: return g[0]
	aim.gaze_throw = false
	var off := aim.gaze_square() == null
	aim.gaze_throw = true
	var on: Variant = aim.gaze_square()
	var junk_ok := true
	for bad: Variant in [{"from": from, "dir": to_zombie, "eyes": false}, {"from": from, "dir": to_zombie},
			{"from": from, "dir": to_zombie, "eyes": 1}, {"from": from, "dir": Vector3(NAN, 0, 0), "eyes": true},
			{"from": Vector3(INF, 0, 0), "dir": to_zombie, "eyes": true}, {"from": from, "dir": Vector3.ZERO, "eyes": true},
			{"from": "x", "dir": to_zombie, "eyes": true}, [], null, "eyes"]:
		g[0] = bad
		if aim.gaze_square() != null:
			junk_ok = false
			print("gaze junk taken: ", bad)
	g[0] = {"from": from, "dir": Vector3.DOWN, "eyes": true}
	var own := aim.gaze_square() == null
	_check.call(off and on == zp and junk_ok and own,
			"aim gaze: the eyes' square (%s), none when off, for the head, junk or the own square" % [on])
	g[0] = {"from": from, "dir": to_zombie, "eyes": true}
	var throw_req := req.duplicate()
	throw_req["mode"] = "throw"
	ui.show_request(throw_req)
	aim.first_person = false
	aim.update(cam, false)
	var follows := ui.target_widget().cursor == zp
	answers.clear()
	var thrown: bool = aim.throw_at_gaze() and answers.back() == {"id": 9, "pos": zp, "action": "FIRE"}
	ui.show_request(throw_req)
	g[0] = {"from": from, "dir": to_zombie, "eyes": false}
	aim.update(cam, false)
	answers.clear()
	var head_none := ui.target_widget().cursor == me and not aim.throw_at_gaze() and answers.is_empty()
	ui.show_request(req)   # fire: gun aim stays on the crosshair / sights
	g[0] = {"from": from, "dir": to_zombie, "eyes": true}
	aim.update(cam, false)
	var gun_kept := ui.target_widget().cursor == me and not aim.throw_at_gaze()
	ui.clear()
	aim.gaze = Callable()
	aim.gaze_throw = false
	_check.call(follows and thrown and head_none and gun_kept,
			"aim gaze: a throw follows the eyes and goes there; the head's gaze and gun aim don't (%s %s %s %s)"
			% [follows, thrown, head_none, gun_kept])


## Gunmods on the flat viewmodel: the held gun's installed mods as GunMods' boxes (junk entries dropped, the same
## list not made again, none on a melee shape, back with the gun), and a sight mod raising the aimed pose so its top
## sits just under the eye line; a muzzle mod doesn't.
func _test_viewmodel_mods(root: Node, tables: IdTables) -> void:
	var VM := WeaponViewmodel
	var rifle := tables.index_of("itype", "remington_870")
	var knife := tables.index_of("itype", "knife_combat")
	var vm := WeaponViewmodel.new()
	root.add_child(vm)
	vm.set_item(rifle, tables)
	var scope := {"uid": 11, "type": 5, "location": "sights", "flags": 0}
	var choke := {"uid": 12, "type": 6, "location": "muzzle", "flags": 0}
	var bare := vm.aimed_pose() == VM.AIMED and vm._root.get_node_or_null(GunMods.HOLDER) == null
	vm.set_mods(GunMods.mods_of({"mods": [choke]}))
	var muzzle_only := vm._root.get_node_or_null("Mods/Mod0") != null and vm.aimed_pose() == VM.AIMED
	vm.set_mods(GunMods.mods_of({"mods": [choke, scope, "junk", {"uid": -1, "type": 1, "location": "sights"}]}))
	var holder := vm._root.get_node_or_null(GunMods.HOLDER)
	var two := holder != null and holder.get_child_count() == 2 and vm.mods.size() == 2
	var s := GunMods.slot("long", "sights")
	var p := vm.aimed_pose()
	var top: float = p.y + (s["at"] as Vector3).y + (s["size"] as Vector3).y * 0.5
	var over := p.y > VM.AIMED.y and absf(top + VM.SIGHT_GAP) < 1e-5 and absf(p.x + (s["at"] as Vector3).x) < 1e-6
	vm.aimed = true
	for f in 100:
		vm._process(0.02)
	var raised := vm._base.distance_to(p) < 0.01
	vm.aimed = false
	vm.set_mods(GunMods.mods_of({"mods": [choke, scope]}))
	var kept := is_instance_valid(holder) and vm._root.get_node_or_null(GunMods.HOLDER) == holder
	vm.set_item(knife, tables)
	var melee := vm._root.get_node_or_null(GunMods.HOLDER) == null and vm.aimed_pose() == VM.AIMED
	vm.set_item(rifle, tables)
	var back := vm._root.get_node_or_null("Mods/Mod1") != null
	vm.set_mods(GunMods.mods_of({}))
	var gone := vm._root.get_node_or_null(GunMods.HOLDER) == null and vm.aimed_pose() == VM.AIMED
	_check.call(rifle > 0 and knife > 0 and bare and muzzle_only and two and over and raised and kept and melee
			and back and gone, "viewmodel mods: boxes at slots, a sight raises the aim (%s %s %s %s %s %s %s %s %s %s)"
			% [bare, muzzle_only, two, over, p, raised, kept, melee, back, gone])
	vm.free()


## A gun's button held (main.gd's _hand_gun_up: AimController.held_aim): each AIM step answers CDDA's target request
## and the next comes a moment later; in between the aiming look holds (the cross, its spread, the sway, the marker),
## not the look-around dot (it flickered at each step: the user, 2026-12-21). Let go: the dot again.
func _test_held_aim(aim: AimController, ui: RequestUI, cam: Camera3D, me: Vector3i) -> void:
	var req := {"id": 31, "kind": "target", "mode": "fire", "origin": me, "cursor": me + Vector3i(2, 0, 0), "range": 10,
			"candidates": [], "actions": PackedStringArray(["AIM", "FIRE"]), "allow_cancel": true, "dispersion": 120.0}
	aim.on_request(req)
	ui.show_request(req)
	aim.first_person = true
	aim.update(cam, true)
	var up := [aim.crosshair.show_cross, aim.crosshair.dot, aim.shown_dispersion, aim._marker.visible]
	ui.clear()   # the AIM step answered it: no target request for a moment
	aim.set("held_aim", true)
	var steps := []
	for i in 3:
		aim.update(cam, true)
		steps.append([aim.crosshair.show_cross, aim.crosshair.dot, aim.shown_dispersion, aim._marker.visible,
				aim.crosshair.visible])
	aim.set("held_aim", false)
	aim.update(cam, true)
	var after := [aim.crosshair.show_cross, aim.crosshair.dot, aim.shown_dispersion, aim._marker.visible]
	var held_look := [true, false, 120.0, true, true]
	_check.call(up == [true, false, 120.0, true] and steps == [held_look, held_look, held_look]
			and after == [false, true, 0.0, false],
			"held aim: between CDDA's AIM steps the cross, spread and marker stay (%s, %s); let go, the dot (%s)"
			% [up, steps, after])


## A hand button held on a held non-weapon item lists its CDDA uses after HudSettings.use_hold_ms ([controls]
## use_hold_ms: a whole number clamped to 300..1500, anything else the default 450), set on the Options page's
## Controls row; the HoldRing at the crosshair shows the hold after its first SHOW_MS and fills to the hold time.
## Click-to-use (user, 2026-12-21): a hand button on a held item that isn't a weapon does CDDA's own use of it.
## The id tables' weapon / main_use / uses (bad values fail the tables); HandButtons "item" (wins over a creature in
## reach, never over a wielded gun's button; a weapon keeps its click); HandUse's click-or-hold timing and the
## direction it answers; ItemActions.use / LiveSession.use_item (a tagged op, its method checked, CDDA's refusal).
func _test_click_use() -> void:
	var base := {"generation": 3, "ter": [{"id": "t_null"}], "furn": [{"id": "f_null"}], "trap": [], "field": [],
			"itype": [{"id": ""}, {"id": "lamp_x", "category": "tools", "main_use": 3, "uses": 1},
				{"id": "bar_x", "category": "tools", "weapon": 1, "main_use": 3, "uses": 1},
				{"id": "apple_x", "category": "food", "main_use": 1}, {"id": "book_x", "category": "books", "main_use": 2},
				{"id": "phone_x", "category": "tools", "main_use": 3, "uses": 5},
				{"id": "gun_x", "gun": "pistol", "weapon": 1, "main_use": 3, "uses": 2},
				{"id": "knife_x", "category": "weapons", "weapon": 1}, {"id": "rock_x", "category": "spare_parts"},
				{"id": "can_x", "category": "container"},
				{"id": "grenade_x", "category": "weapons", "main_use": 3, "uses": 1},
				{"id": "bandage_x", "category": "drugs", "main_use": 3, "uses": 1, "heal": 5}]}
	var t := IdTables.from_data(base)
	var got := {}
	for id: String in ["lamp_x", "bar_x", "apple_x", "book_x", "phone_x", "gun_x", "knife_x", "rock_x", "can_x",
			"grenade_x", "bandage_x"]:
		var d: IdTables.Def = t.def_named("itype", id) if t.is_valid() else null
		got[id] = [d.weapon, d.main_use, d.uses, HandButtons.kind_of(d)] if d != null else null
	var want := {"lamp_x": [0, 3, 1, "item"], "bar_x": [1, 3, 1, "use"], "apple_x": [0, 1, 0, "item"],
			"book_x": [0, 2, 0, "item"], "phone_x": [0, 3, 5, "item"], "gun_x": [1, 3, 2, "gun"],
			"knife_x": [1, 0, 0, "strike"], "rock_x": [0, 0, 0, "strike"], "can_x": [0, 0, 0, "use"],
			"grenade_x": [0, 3, 1, "strike"], "bandage_x": [0, 3, 1, "item"]}
	_check.call(got == want and HandButtons.kind_of(null) == "empty",
			"click use: weapon / main use / uses read; a non-weapon with a use is \"item\", weapons (a grenade too) keep theirs (%s)"
			% [got])
	var let_in := []
	for r: Dictionary in [{"weapon": 2}, {"weapon": -1}, {"weapon": "1"}, {"weapon": true}, {"main_use": 4},
			{"main_use": -1}, {"main_use": 1.5}, {"main_use": [3]}, {"uses": IdTables.MAX_USES + 1}, {"uses": -1},
			{"uses": NAN}, {"uses": "2"}, {"uses": {}}]:
		var d: Dictionary = base.duplicate(true)
		var row := {"id": "bad_x"}
		row.merge(r)
		d["itype"].append(row)
		if IdTables.from_data(d).is_valid():
			let_in.append(r)
	_check.call(let_in.is_empty(), "click use: a bad weapon, main_use or uses fails the id tables (%s)" % [let_in])
	var L := HandButtons.LEFT
	var R := HandButtons.RIGHT
	var plans := [HandButtons.plan(L, "item", false, false), HandButtons.plan(L, "item", false, true),
			HandButtons.plan(R, "item", true, true), HandButtons.plan(L, "item", true, true),
			HandButtons.plan(L, "use", false, true), HandButtons.plan(L, "strike", false, true)]
	_check.call(plans == ["item", "item", "aim", "item", "strike", "strike"],
			"click use: an item's button uses it, a creature in reach or not; the gun's button aims; weapons strike (%s)"
			% [plans])

	# HandUse: fewer than two uses now; else let go before the hold uses it, held that long lists its uses.
	var hu := HandUse.new()
	var presses := [HandUse.on_press(0), HandUse.on_press(1), HandUse.on_press(2), HandUse.on_press(5)]
	var it := ItemRef.on_player(41, 1, 0, -1, Snapshot.CARRIED_WIELDED, Vector3i.ZERO)
	hu.start(L, it, 1000)
	var steps := [hu.tick(1100, true, 450), hu.held_ms(1100), hu.tick(1200, false, 450), hu.waiting(), hu.tick(1300, false, 450)]
	hu.start(R, it, 2000)
	steps.append_array([hu.tick(2449, true, 450), hu.tick(2450, true, 450), hu.waiting(), hu.held_ms(2500)])
	hu.start(R, it, 3000)
	hu.cancel()
	steps.append_array([hu.waiting(), hu.tick(3100, false, 450)])
	var lamp_d: IdTables.Def = t.def_named("itype", "lamp_x") if t.is_valid() else null
	var vr := [HandUse.vr_uses(lamp_d, it), HandUse.vr_uses(lamp_d, ItemRef.on_square(45, 1, Vector3i.ZERO)),
			HandUse.vr_uses(lamp_d, null), HandUse.vr_uses(null, it)]
	for id: String in ["bar_x", "apple_x", "book_x", "knife_x", "rock_x", "grenade_x", "bandage_x"]:
		vr.append(HandUse.vr_uses(t.def_named("itype", id) if t.is_valid() else null, it))
	_check.call(vr == [true, false, false, false, false, false, false, false, false, false, false],
			"click use: VR's trigger uses a carried non-weapon with a use action only, not food, books, first aid, grenades or weapons (%s)"
			% [vr])
	_check.call(presses == ["now", "now", "wait", "wait"]
			and steps == ["", 100, "click", false, "", "", "menu", false, 0, false, ""],
			"click use: one use at once; more: a click uses it, a hold of use_hold_ms lists them, cancel drops it (%s)"
			% [steps])
	# The direction a click's use asks for: the crosshair's square if next to the player, else the one faced.
	var o := Vector3i(10, 10, 0)
	var req := {"kind": "direction", "id": 5, "origin": o}
	hu.expect_direction(Vector3i(11, 9, 0), Vector3i(10, 11, 0), 1000)
	var near := HandUse.answer_for(hu.ask, req, 1500)
	hu.expect_direction(Vector3i(14, 10, 0), Vector3i(10, 11, 0), 1000)
	var far := HandUse.answer_for(hu.ask, req, 1500)
	hu.expect_direction(null, Vector3i(10, 11, 0), 1000)
	var none_hit := HandUse.answer_for(hu.ask, req, 1500)
	var odd := [HandUse.answer_for(hu.ask, req, 1000 + HandUse.ASK_MS + 1), HandUse.answer_for({}, req, 1500),
			HandUse.answer_for(hu.ask, {"kind": "menu", "id": 5, "origin": o}, 1500),
			HandUse.answer_for(hu.ask, {"kind": "direction", "id": "5", "origin": o}, 1500),
			HandUse.answer_for(hu.ask, {"kind": "direction", "id": 5}, 1500),
			HandUse.answer_for({"square": o, "facing": o, "until": 9999}, req, 1500),
			HandUse.answer_for({"square": Vector3i(11, 10, 1), "facing": Vector3i(9, 9, 1), "until": 9999}, req, 1500),
			HandUse.answer_for({"square": Vector3i(11, 10, 0), "until": "9999"}, req, 1500)]
	_check.call(near == {"id": 5, "pos": Vector3i(1, -1, 0)} and far == {"id": 5, "pos": Vector3i(0, 1, 0)}
			and none_hit == far and odd == [{}, {}, {}, {}, {}, {}, {}, {}],
			"click use: its direction prompt gets the crosshair's square, else the faced one; nothing else (%s %s %s)"
			% [near, far, odd])

	# ItemActions.use: a tagged op with its method after the tag; a bad method or a lying item refused here.
	var a := ItemActions.new()
	var b := UseBackend.new()
	a.backend = b
	var seen: Array = []
	a.refused.connect(func(r: ItemRef, op: String, why: String) -> void: seen.append([r.uid, op, why]))
	var sent := a.use(it) and a.use(ItemRef.on_player(42, 2, 0, -1, Snapshot.CARRIED_OFFHAND, Vector3i.ZERO), "menu") \
			and a.use(ItemRef.on_player(43, 2, 0, -1, 0, Vector3i.ZERO), "HEAT_FOOD-2")
	var refused := not a.use(ItemRef.on_player(44, 2, 0, -1, 0, Vector3i.ZERO), "a b") \
			and not a.use(ItemRef.on_player(44, 2, 0, -1, 0, Vector3i.ZERO), "x".repeat(ItemActions.MAX_USE_METHOD + 1)) \
			and not a.use(ItemRef.on_player(44, 2, 0, -1, 0, Vector3i.ZERO), "menu\n") \
			and not a.use(ItemRef.on_square(45, 2, Vector3i(3, 4, 0))) and not a.use(it) and b.calls.size() == 3
	var t0 := ItemActions.TAG_BASE
	var calls_ok := b.calls == [[41.0, 1.0, t0], [42.0, 2.0, t0 + 1, "menu"], [43.0, 2.0, t0 + 2, "HEAT_FOOD-2"]]
	a.on_events([{"kind": "item_result", "detail": t0, "amount": 0, "text": "The flashlight's batteries are dead."}])
	var why_ok := seen == [[41, "use", "The flashlight's batteries are dead."]] and a.pending(41) == ""
	# Not sent at all (ItemActions said no before the game saw it): the exact cause (lead-ui's rule), never a vague
	# line. 42 and 43 still wait for their answers here.
	var no_sim := NoSimBackend.new()
	var p42 := ItemRef.on_player(42, 2, 0, -1, 0, Vector3i.ZERO)
	var p46 := ItemRef.on_player(46, 2, 0, -1, 0, Vector3i.ZERO)
	var whys := [HandUse.not_sent(a, null, p46, true, "use_item"), HandUse.not_sent(a, no_sim, p46, true, "use_item"),
			HandUse.not_sent(a, b, p46, false, "use_item"), HandUse.not_sent(a, b, p42, true, "use_item"),
			HandUse.not_sent(a, b, p46, true, "fly_item"), HandUse.not_sent(a, b, p46, true, "use_item")]
	b.queued = HandUse.QUEUE_MAX
	whys.append(HandUse.not_sent(a, b, p46, true, "use_item"))
	b.queued = 0
	for u in range(100, 100 + ItemActions.MAX_PENDING):
		a.use(ItemRef.on_player(u, 2, 0, -1, 0, Vector3i.ZERO))
	whys.append(HandUse.not_sent(a, b, p46, true, "use_item"))
	_check.call(whys == ["No game is running.", "No game is running.", "That isn't in your hand any more.",
			"Still busy with that item. Try again in a moment.", "This game can't do that yet.", "That item is gone.",
			"The game still has %d actions to do. Try again in a moment." % HandUse.QUEUE_MAX,
			"Still waiting on %d earlier actions. Try again in a moment." % ItemActions.MAX_PENDING],
			"click use: a use that didn't go out says exactly why: no game, not in hand, busy, can't, queue, waiting, gone (%s)"
			% [whys])
	a.free()
	# Shown by the crosshair: every refused "use", and a "consume" only when a click sent it (once); kept to MAX_SENT.
	var hu2 := HandUse.new()
	var r41 := ItemRef.on_player(41, 1, 0, -1, 0, Vector3i.ZERO)
	hu2.note_sent(41, "consume")
	var shown := [hu2.shown_refusal(r41, "consume", "You're full."), hu2.shown_refusal(r41, "consume", "again"),
			hu2.shown_refusal(r41, "use", "dead"), hu2.shown_refusal(r41, "use", ""), hu2.shown_refusal(null, "consume", "x"),
			hu2.shown_refusal(r41, "mod_add", "x")]
	for u in range(1, 12):
		hu2.note_sent(u, "consume")
	var capped := hu2.sent.size() == HandUse.MAX_SENT and not hu2.sent.has(1) and hu2.sent.has(11)
	# End to end: ItemActions' refusal of a clicked consume reaches the flash, one the click didn't send doesn't.
	var a2 := ItemActions.new()
	var b2 := UseBackend.new()
	a2.backend = b2
	var hu3 := HandUse.new()
	var flashed: Array = []
	a2.refused.connect(func(r: ItemRef, op: String, why: String) -> void:
		var w := hu3.shown_refusal(r, op, why)
		if w != "":
			flashed.append(w))
	var clicked_sent := a2.consume(ItemRef.on_player(47, 3, 0, -1, Snapshot.CARRIED_WIELDED, Vector3i.ZERO))
	hu3.note_sent(47, "consume")
	var t47: int = b2.calls[-1][2] if not b2.calls.is_empty() else -1
	var keyed_sent := a2.consume(ItemRef.on_player(48, 3, 0, -1, 0, Vector3i.ZERO))
	var t48: int = b2.calls[-1][2] if b2.calls.size() > 1 else -1
	a2.on_events([{"kind": "item_result", "detail": t47, "amount": 0, "text": "You're full."},
			{"kind": "item_result", "detail": t48, "amount": 0, "text": "You can't eat that."}])
	a2.free()
	_check.call(shown == ["You're full.", "", "dead", "", "", ""] and capped and clicked_sent and keyed_sent
			and flashed == ["You're full."],
			"click use: a refused use, and a refused eat or drink a click sent, show CDDA's reason; others not (%s %s)"
			% [shown, flashed])
	var ls := LiveSession.new()
	var sim := UseSim.new()
	ls._sim = sim
	var live_sent := ls.use_item(41.0, 1.0, 7) and ls.use_item(41.0, 1.0, 8, "menu") and ls.use_item(41.0, 1.0, 0, "CROWBAR")
	var live_refused := not ls.use_item(41.0, 1.0, 7, "a b") and not ls.use_item(41.0, 1.0, 7, "<b>") \
			and not ls.use_item(41.0, 1.0, 7, "x".repeat(LiveSession.MAX_USE_METHOD + 1)) \
			and not ls.use_item(0.0, 1.0, 7) and not ls.use_item(41.0, 1.0, -1) and sim.sent.size() == 3
	ls.free()
	_check.call(sent and refused and calls_ok and why_ok and live_sent and live_refused
			and sim.sent == [{"op": "use", "item": 41, "type": 1, "tag": 7},
				{"op": "use", "item": 41, "type": 1, "tag": 8, "method": "menu"},
				{"op": "use", "item": 41, "type": 1, "method": "CROWBAR"}],
			"click use: ItemActions.use / LiveSession.use_item send a tagged use, method only when set, refuse bad ones; CDDA's reason (%s %s %s)"
			% [b.calls, seen, sim.sent])


## VR click-to-use (lead-vr, 2026-12-28) through a real VrRig's press(): the main hand's trigger with a flashlight
## and nothing else to do sends its use; a grenade (its use arms it) and bandages (first aid keeps VrAid's gesture)
## send nothing; CDDA's refusal shows by the hand that holds the item (the off hand's lamp: by the off hand). The
## mock tables don't send the new fields: they are set on those three Defs for this test and put back.
func _test_vr_click_use(root: Node, world: WorldView, tables: IdTables) -> void:
	var saved := {}
	var fields := {"flashlight": [0, 3, 1, 0, 0], "grenade": [0, 3, 1, 0, 1], "bandages": [0, 3, 1, 5, 0]}
	for id: String in fields:
		var d: IdTables.Def = tables.def_named("itype", id)
		if d == null:
			_check.call(false, "vr click use: the mock tables have %s" % id)
			return
		saved[id] = [d.weapon, d.main_use, d.uses, d.heal, d.arm]
		d.weapon = fields[id][0]
		d.main_use = fields[id][1]
		d.uses = fields[id][2]
		d.heal = fields[id][3]
		d.arm = fields[id][4]
	var acts := ItemActions.new()
	root.add_child(acts)
	var b := UseBackend.new()
	acts.backend = b
	var hs := Hands.new(world, acts)
	root.add_child(hs)
	var rig := VrRig.new(world, {"blink": false, "hands": "boxes"})
	rig.hands = hs
	root.add_child(rig)
	var main_i := 0 if rig.main_ctrl() == rig.left else 1
	var off_i := 1 - main_i
	var ref := func(uid: int, id: String) -> ItemRef:
		return ItemRef.on_player(uid, tables.index_of("itype", id), 0, -1, Snapshot.CARRIED_WIELDED, Vector3i.ZERO)
	var sent := []
	for pair: Array in [[61, "flashlight"], [62, "grenade"], [63, "bandages"]]:
		hs.hand(VrRig.HAND_IDS[main_i]).held = {"kind": "item", "item": ref.call(pair[0], pair[1])}
		var n := b.calls.size()
		rig.press(rig.main_ctrl(), "trigger_click")
		sent.append(b.calls.size() - n)
	var lamp_call: Array = b.calls[0] if not b.calls.is_empty() else []
	# The grenade (arms): a trigger that only taps never arms it, by the hand a note says so; held use_hold_ms it arms.
	rig.release(rig.main_ctrl(), "trigger_click")
	var n0 := b.calls.size()
	var grenade: ItemRef = ref.call(62, "grenade")
	hs.hand(VrRig.HAND_IDS[main_i]).held = {"kind": "item", "item": grenade}
	rig.use_hold_ms = func() -> int: return 500
	var t0 := Time.get_ticks_msec()
	rig.press(rig.main_ctrl(), "trigger_click")
	rig.arm_tick(t0 + 100)
	var waits := b.calls.size() == n0 and rig.arm_holds[main_i].waiting()
	rig.release(rig.main_ctrl(), "trigger_click")
	rig.arm_tick(t0 + 200)
	var tap_note: Label3D = rig.notes[main_i]
	var tapped := b.calls.size() == n0 and tap_note != null and tap_note.text == "Hold the trigger to arm it."
	var t1 := Time.get_ticks_msec()
	rig.press(rig.main_ctrl(), "trigger_click")
	rig.arm_tick(t1 + 600)
	rig.release(rig.main_ctrl(), "trigger_click")
	var armed_call: Array = b.calls[-1] if b.calls.size() == n0 + 1 else []
	var armed: bool = armed_call.size() == 3 and armed_call[0] == 62.0
	# Driving (lead-vr): a driver's trigger is the throttle, so a grenade in the hand never arms, also when driving
	# starts mid-hold.
	var snap := world.snapshot
	var drove := [snap.player_driving, snap.player_vehicle]
	var n1 := b.calls.size()
	snap.player_driving = true
	snap.player_vehicle = 7
	var t2 := Time.get_ticks_msec()
	rig.press(rig.main_ctrl(), "trigger_click")
	rig.arm_tick(t2 + 600)
	rig.release(rig.main_ctrl(), "trigger_click")
	var drive_note: Label3D = rig.notes[main_i]
	var in_car := b.calls.size() == n1 and drive_note != null and drive_note.text == "Not while you drive." \
			and not rig.arm_holds[main_i].waiting()
	snap.player_driving = false
	var t3 := Time.get_ticks_msec()
	rig.press(rig.main_ctrl(), "trigger_click")
	snap.player_driving = true
	rig.arm_tick(t3 + 600)
	rig.release(rig.main_ctrl(), "trigger_click")
	var mid_hold := b.calls.size() == n1 and not rig.arm_holds[main_i].waiting()
	snap.player_driving = drove[0]
	snap.player_vehicle = drove[1]
	# Eye tracking: a look doesn't throw an unarmed grenade (its trigger held arms it); a flashlight is still thrown.
	var gz: Vector3i = snap.player_pos + Vector3i(3, 0, 0)
	rig.gaze_throw_square = func() -> Variant: return gz
	var n2 := b.calls.size()
	rig.press(rig.main_ctrl(), "trigger_click")
	rig.release(rig.main_ctrl(), "trigger_click")
	var not_thrown := b.calls.size() == n2 and rig.arm_holds[main_i].waiting()
	rig.arm_holds[main_i].cancel()
	hs.hand(VrRig.HAND_IDS[main_i]).held = {"kind": "item", "item": ref.call(66, "flashlight")}
	rig.press(rig.main_ctrl(), "trigger_click")
	rig.release(rig.main_ctrl(), "trigger_click")
	var lamp_thrown: bool = b.calls.size() == n2 + 1 and b.calls[-1][0] == "throw" and b.calls[-1][1] == 66.0
	rig.gaze_throw_square = Callable()
	# A pointed stair wins over the held item's use (the main hand's trigger takes the stairs first).
	var stair := Vector3i(228, 428, 0)
	var ctrl := rig.main_ctrl()
	ctrl.global_position = world.coords.ms_center_to_world(stair + Vector3i(-3, 0, 0)) + Vector3(0, 1.6, 0)
	ctrl.look_at(world.coords.ms_center_to_world(stair) + Vector3(0, 1.2, 0))
	rig.z = 0
	rig.live_stairs = true
	var stairs_used := []
	rig.stair_used.connect(func(st: Dictionary) -> void: stairs_used.append(st))
	hs.hand(VrRig.HAND_IDS[main_i]).held = {"kind": "item", "item": ref.call(67, "flashlight")}
	var n3 := b.calls.size()
	rig.press(ctrl, "trigger_click")
	rig.release(ctrl, "trigger_click")
	var stair_wins := stairs_used.size() == 1 and b.calls.size() == n3
	hs.hand(VrRig.HAND_IDS[main_i]).held = {}
	var lamp: ItemRef = ref.call(65, "flashlight")
	hs.hand(VrRig.HAND_IDS[off_i]).held = {"kind": "item", "item": lamp}
	var buzz := rig.buzzes[off_i]
	var main_buzz := rig.buzzes[main_i]
	rig.use_refused(lamp, "Your flashlight (off) has 0 charges, but needs 1.")
	var note: Label3D = rig.notes[off_i]
	var by_off := note != null and note.visible and note.text == "Your flashlight (off) has 0 charges, but needs 1." \
			and rig.buzzes[off_i] == buzz + 1 and rig.buzzes[main_i] == main_buzz
	hs.hand(VrRig.HAND_IDS[off_i]).held = {}
	for id: String in saved:
		var d: IdTables.Def = tables.def_named("itype", id)
		d.weapon = saved[id][0]
		d.main_use = saved[id][1]
		d.uses = saved[id][2]
		d.heal = saved[id][3]
		d.arm = saved[id][4]
	rig.free()
	hs.free()
	acts.free()
	_check.call(sent == [1, 0, 0] and lamp_call.size() == 3 and lamp_call[0] == 61.0 and by_off,
			"vr click use: the trigger uses a held flashlight (CDDA's use_item); a grenade or bandages send nothing; a refusal shows by the hand holding it (%s %s %s)"
			% [sent, lamp_call, by_off])
	_check.call(waits and tapped and armed,
			"vr arm: a trigger press or tap on a grenade never arms it (the hand says to hold); held use_hold_ms it arms (%s %s %s)"
			% [waits, tapped, armed_call])
	_check.call(in_car and mid_hold and not_thrown and lamp_thrown and stair_wins,
			"vr arm: never while driving (also mid-hold); a look doesn't throw an unarmed grenade, a flashlight it does; a pointed stair wins over a use (%s %s %s %s %s)"
			% [in_car, mid_hold, not_thrown, lamp_thrown, stair_wins])


## Explosives and the hand tip (user, 2026-12-28): the id tables' arm and use_name (junk fails them); an explosive's
## press waits for a hold (a click never arms it), an armed one throws; the tip says what the click and hold do in
## CDDA's words (food, a light, an unarmed and an armed explosive; a weapon none; key help off: only explosives);
## HandsPanel shows it under the hand's row for 3 s, fades, collapses; the Tab strip's hand slot carries it.
func _test_hand_tip(root: Node, world: WorldView) -> void:
	var rows := [{"id": ""}, {"id": "apple_t", "category": "food", "main_use": 1, "use_name": "eat"},
			{"id": "pill_t", "category": "drugs", "main_use": 1, "uses": 2, "use_name": "take"},
			{"id": "lamp_t", "category": "tools", "main_use": 3, "uses": 1, "use_name": "Turn on"},
			{"id": "pin_t", "category": "weapons", "main_use": 3, "uses": 1, "arm": 1, "use_name": "Pull pin"},
			{"id": "live_t", "category": "weapons", "main_use": 3, "uses": 1, "arm": 2, "use_name": "Pull pin"},
			{"id": "knife_t", "category": "weapons", "weapon": 1, "main_use": 3, "uses": 1, "use_name": "Cut up"},
			{"id": "bottle_t", "category": "container"}, {"id": "water_t", "category": "food", "main_use": 1, "use_name": "drink"},
			{"id": "odd_t", "category": "tools", "main_use": 3, "uses": 2, "use_name": "<color_red>ZAP</color>\u0007"}]
	var base := {"generation": 3, "ter": [{"id": "t_null"}], "furn": [{"id": "f_null"}], "trap": [], "field": [], "itype": rows}
	var t := IdTables.from_data(base)
	var d := func(id: String) -> IdTables.Def: return t.def_named("itype", id) if t.is_valid() else null
	var parsed: bool = t.is_valid() and d.call("pin_t").arm == IdTables.ARM_ARMS and d.call("live_t").arm == IdTables.ARM_LIVE \
			and d.call("lamp_t").arm == IdTables.ARM_NONE and d.call("lamp_t").use_name == "Turn on"
	var junk_ok := []
	for bad: Dictionary in [{"arm": 3}, {"arm": -1}, {"arm": 1.5}, {"arm": "1"}, {"use_name": "x".repeat(25)},
			{"use_name": 5}, {"use_name": ["eat"]}]:
		var r: Dictionary = {"id": "bad_t", "category": "tools"}
		r.merge(bad)
		var b2 := base.duplicate(true)
		(b2["itype"] as Array).append(r)
		junk_ok.append(IdTables.from_data(b2).is_valid())
	_check.call(parsed and junk_ok == [false, false, false, false, false, false, false],
			"explosives: the id tables read arm and use_name; a bad one fails them (%s)" % [junk_ok])
	var kinds := []
	for id: String in ["pin_t", "live_t"]:
		kinds.append(HandButtons.kind_of(d.call(id)))
		kinds.append(HandButtons.plan(HandButtons.LEFT, kinds[-1], false, true))   # a creature in reach too
	var hu := HandUse.new()
	var it := ItemRef.on_player(70, 1, 0, -1, Snapshot.CARRIED_WIELDED, Vector3i.ZERO)
	var presses := [HandUse.on_press(1, IdTables.ARM_ARMS), HandUse.on_press(1, IdTables.ARM_LIVE), HandUse.on_press(2)]
	hu.start(HandButtons.LEFT, it, 1000, true)
	var tap := [hu.arming, hu.tick(1100, false, 450)]   # let go early: main shows "Hold to arm", sends nothing
	hu.start(HandButtons.LEFT, it, 2000, true)
	var held := [hu.tick(2300, true, 450), hu.arming, hu.tick(2450, true, 450)]   # held: arms
	hu.start(HandButtons.LEFT, it, 3000)
	var plain := hu.arming
	_check.call(kinds == ["arm", "item", "throw", "item"] and presses == ["arm", "throw", "wait"]
			and tap == [true, "click"] and held == ["", true, "menu"] and not plain,
			"explosives: a press on one waits for the hold (a click never arms), an armed one throws, before a strike (%s %s %s %s)"
			% [kinds, presses, tap, held])
	var tips := []
	for id: String in ["apple_t", "pill_t", "lamp_t", "pin_t", "live_t", "knife_t", "odd_t", "bottle_t"]:
		tips.append(HandTip.text(d.call(id), d.call(id) if id in ["apple_t", "pill_t"] else null, true))
	tips.append(HandTip.text(d.call("bottle_t"), d.call("water_t"), true))
	tips.append(HandTip.text(null, null, true))
	var quiet := []
	for id: String in ["apple_t", "lamp_t", "pin_t", "live_t"]:
		quiet.append(HandTip.text(d.call(id), d.call(id) if id == "apple_t" else null, false))
	_check.call(tips == ["Click: eat", "Click: take · Hold: other uses", "Click: turn on", "Hold to arm", "Click: throw", "",
			"Click: zap · Hold: other uses", "", "Click: drink", ""] and quiet == ["", "", "Hold to arm", "Click: throw"],
			"hand tip: what a click and a hold do, CDDA's words: food, a light, an unarmed and an armed explosive; none for a weapon; key help off: explosives only (%s %s)"
			% [tips, quiet])
	# The tip and the click agree: a tip shows exactly when the click is click-to-use (HandButtons.plan "item").
	var agree := true
	for id: String in ["apple_t", "pill_t", "lamp_t", "pin_t", "live_t", "knife_t", "odd_t", "bottle_t"]:
		var k := HandButtons.kind_of(d.call(id))
		agree = agree and (HandButtons.plan(HandButtons.LEFT, k, false, false) == "item") == (HandTip.text(d.call(id), null, true) != "")
	_check.call(agree, "hand tip: shown exactly for what a click uses (the same data as the click)")
	# HandsPanel: under the hand's row for TIP_MS, fading TIP_FADE_MS, then gone; restarted by a new one; "" hides it.
	var hp := HandsPanel.new()
	var clock := [10000]
	hp.clock = func() -> int: return clock[0]
	hp.show_tip("main", "Click: turn on")
	var shown := [hp.tip_text("main"), hp.tip_text("off")]
	var lbl: Label = hp._tip_label("main")
	hp.tick_tips(12999)
	var whole := is_equal_approx(lbl.modulate.a, 1.0) and hp.tip_text("main") != ""
	hp.tick_tips(13250)
	var fading := lbl.modulate.a > 0.4 and lbl.modulate.a < 0.6 and hp.tip_text("main") != ""
	hp.tick_tips(13500)
	var gone := hp.tip_text("main") == "" and not lbl.visible
	clock[0] = 20000
	hp.show_tip("off", "Hold to arm")
	clock[0] = 22000
	hp.show_tip("off", "Click: throw")
	hp.tick_tips(24500)
	var restarted := hp.tip_text("off") == "Click: throw"
	hp.show_tip("off", "")
	var hidden := hp.tip_text("off") == ""
	hp.show_tip("main", "x".repeat(100) + "\nmore")
	var capped := hp.tip_text("main").length() <= HandsPanel.TIP_CHARS and not hp.tip_text("main").contains("\n")
	var right_row := hp._tip_label("main").name == "Tip1"
	hp.left_handed = true
	var left_row := hp._tip_label("main").name == "Tip0"
	hp.free()
	_check.call(shown == ["Click: turn on", ""] and whole and fading and gone and restarted and hidden and capped
			and right_row and left_row,
			"hand tip: HandsPanel shows it under the hand's row 3 s, fades, collapses; a new one restarts, \"\" hides; capped (%s)"
			% [shown])
	# The Tab strip's hand slot: its tooltip is the tip, a blocked hand's reason first.
	var acts := ItemActions.new()
	root.add_child(acts)
	var hs := Hands.new(world, acts)
	root.add_child(hs)
	var view := InspectView.new(hs, acts)
	view.tip_of = func(h: String) -> String: return "Click: eat" if h == "main" else "Hold to arm"
	view._hand_why["off"] = "Your rifle needs both hands."
	var main_slot: Control = view._hand_ui({"key": "main", "rows": []}, "right")
	var off_slot: Control = view._hand_ui({"key": "off", "rows": []}, "left")
	var key: Array = view._view_key()
	var strip := [main_slot.tooltip_text, off_slot.tooltip_text, key.slice(-2)]
	main_slot.free()
	off_slot.free()
	view.free()
	hs.free()
	acts.free()
	_check.call(strip == ["Click: eat", "Your rifle needs both hands.\nHold to arm", ["Click: eat", "Hold to arm"]],
			"hand tip: the Tab strip's hand slot shows it as its tooltip, a blocked hand's reason first; the strip redraws on a change (%s)"
			% [strip])


func _test_use_hold(root: Node) -> void:
	var path := preload("res://tests/test_dir.gd").path("use_hold.cfg")
	var got := []
	for v: String in ["700", "100", "5000", "\"x\"", "1.5", "true", "-450", ""]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string("[controls]\n" + ("use_hold_ms=%s\n" % v if v != "" else "context_menu=0\n"))
		f.close()
		var hs := HudSettings.new()
		var why := hs.load_file(path)
		got.append(hs.get("use_hold_ms") if why == "" else why)
	var saved := HudSettings.new()
	saved.set("use_hold_ms", 9000)   # out of range in memory: saved clamped
	saved.save_file(path)
	var back := HudSettings.new()
	back.load_file(path)
	_check.call(got == [700, 300, 1500, 450, 450, 450, 300, 450] and back.get("use_hold_ms") == 1500,
			"use hold: [controls] use_hold_ms clamped to 300..1500, junk and missing the default 450 (%s; saved %s)"
			% [got, back.get("use_hold_ms")])
	var menu := KeyMenu.new()
	var hs2 := HudSettings.new()
	menu.add_hud_settings(hs2, path)
	var row: Variant = menu.get("use_hold_slider")
	var set_ok := false
	if row is HSlider:
		(row as HSlider).value = 800.0
		(row as HSlider).value_changed.emit(800.0)   # a slider outside the tree doesn't emit it itself
		var again := HudSettings.new()
		again.load_file(path)
		set_ok = hs2.get("use_hold_ms") == 800 and again.get("use_hold_ms") == 800
	menu.free()
	_check.call(set_ok, "use hold: the Options page's Controls row sets and saves it (%s)" % [row])
	var ring: Variant = ClassDB.instantiate("Control") if not ResourceLoader.exists("res://scripts/ui/hold_ring.gd") \
			else load("res://scripts/ui/hold_ring.gd").new()
	root.add_child(ring)
	var seen := []
	if ring.has_method("show_hold"):
		for ms: int in [100, 300, 450, 600]:
			ring.show_hold(ms, 450)
			seen.append([ring.visible, snappedf(ring.progress, 0.01)])
		ring.hide_hold()
		seen.append([ring.visible, ring.progress])
	ring.free()
	_check.call(seen == [[false, 0.0], [true, 0.5], [true, 1.0], [true, 1.0], [false, 0.0]],
			"use hold: the ring shows after 150 ms, fills to the hold time, hides on release (%s)" % [seen])


## The off hand's gun on the flat screen (main.gd's off_viewmodel): drawn on the other side from the main hand's,
## from Snapshot.player_offhand_gun with the same shape rules, junk drawing nothing; and which gun kicks: the player's
## projectile event names it (`amount` 1 main, 2 off: HitFeedback.gun_fired), anything else kicks nothing.
func _test_offhand_gun(root: Node, aim: AimController, tables: IdTables) -> void:
	var g19 := tables.index_of("itype", "glock_19")
	var rifle := tables.index_of("itype", "remington_870")
	var vm := WeaponViewmodel.new()
	vm.off_hand = true
	root.add_child(vm)
	var right_handed_left := vm.position.is_equal_approx(Vector3(-WeaponViewmodel.REST.x, WeaponViewmodel.REST.y,
			WeaponViewmodel.REST.z))
	vm.left_handed = true
	var left_handed_right := vm.position.is_equal_approx(WeaponViewmodel.REST)
	vm.left_handed = false
	vm.show_gun({"type": g19, "dirt": 4000, "faults": ["fault_stovepipe"], "suppressed": true}, tables)
	var pistol: bool = vm.shape == "pistol" and vm.get_child_count() >= 1 and vm.dirt == 4000 \
			and vm.jam == "fault_stovepipe" and vm.suppressed
	vm.show_gun({"type": rifle}, tables)
	var long := vm.shape == "long" and vm.jam == "" and not vm.suppressed and vm.dirt == -1
	var junk_ok := true
	for junk: Variant in [{}, null, "glock_19", [g19], {"type": -4}, {"type": "glock_19"}, {"type": 1.5}]:
		vm.show_gun(junk, tables)
		junk_ok = junk_ok and vm.shape == ""
	_check.call(g19 > 0 and rifle > 0 and right_handed_left and left_handed_right and pistol and long and junk_ok,
			"off-hand gun: rests on the other side (%s, %s), its shape, grime, jam and suppressor from the snapshot "
			% [right_handed_left, left_handed_right] + "(pistol %s, rifle %s), junk shows nothing (%s)" % [pistol, long, junk_ok])

	var got: Array = []
	var on_fired := func(h: String) -> void: got.append(h)
	aim.hits.gun_fired.connect(on_fired)
	var me := aim.hits.player_uid()
	aim.hits.on_events([{"kind": "projectile", "uid": me, "amount": 1}, {"kind": "projectile", "uid": me, "amount": 2},
			{"kind": "projectile", "uid": me, "amount": 0}, {"kind": "projectile", "uid": me + 5, "amount": 2},
			{"kind": "projectile", "uid": me, "amount": 3}, {"kind": "projectile", "uid": me, "amount": "off"},
			{"kind": "projectile", "uid": me}])
	_check.call(got == ["main", "off"], "off-hand gun: the player's projectile event names the gun that fired (1 main, 2 off); others nothing (%s)" % [got])
	aim.hits.gun_fired.disconnect(on_fired)
	vm.free()


## Misfires: the viewmodel kicks and flashes only for a round CDDA fired (shot_went: each shot request, never a
## target request); the player's `misfire` event clicks instead (HitFeedback.misfired, jammed for detail
## 2), anyone else's or a malformed one does nothing; a click neither kicks nor flashes.
func _test_misfires(root: Node, aim: AimController, tables: IdTables) -> void:
	var went := [0]
	var count_went := func() -> void: went[0] += 1
	aim.shot_went.connect(count_went)
	aim.on_request({"kind": "target", "mode": "fire"})
	var none_yet: int = went[0]
	aim.on_request({"kind": "shot", "id": 7, "shot_error": 0.0, "shot_angle": 0.0})
	aim.on_request({"kind": "shot"})   # a bad id: ignored, no kick
	aim.on_request({"kind": "shot", "id": -3})
	_check.call(none_yet == 0 and went[0] == 1, "misfire: shot_went for each usable shot request only (%d, %d)" % [none_yet, went[0]])
	aim.shot_went.disconnect(count_went)

	var hf := aim.hits
	var me := hf.player_uid()
	var got: Array = []
	var on_misfire := func(jammed: bool) -> void: got.append(jammed)
	hf.misfired.connect(on_misfire)
	var vm := WeaponViewmodel.new()
	root.add_child(vm)
	vm.set_item(tables.index_of("itype", "glock_19"), tables)
	hf.misfired.connect(vm.click)
	hf.on_events([{"kind": "misfire", "uid": me, "detail": 1}, {"kind": "misfire", "uid": me, "detail": 2},
			{"kind": "misfire", "uid": me + 5, "detail": 1}, {"kind": "misfire", "uid": "x", "detail": 1},
			{"kind": "misfire"}, {"kind": "misfire", "uid": me, "detail": 9.5}])
	var quiet := not vm.flashing() and not vm.lit() and vm._kick == 0.0
	var snd := WeaponViewmodel.click_stream()
	var player := vm.get_node_or_null("Click") as AudioStreamPlayer
	_check.call(got == [false, true, false] and vm.clicks == 3 and quiet and player != null
			and snd.data.size() == int(WeaponViewmodel.CLICK_RATE * WeaponViewmodel.CLICK_S) * 2
			and WeaponViewmodel.click_stream() == snd,
			"misfire: the player's misfire events click (jammed for detail 2), no kick, no flash; others nothing (%s)" % [got])
	hf.misfired.disconnect(on_misfire)
	hf.misfired.disconnect(vm.click)
	vm.free()


## player.wielded_gun in snapshots: parsed into player_gun, junk fails the snapshot.
func _test_gun_state(d: Dictionary, tables: IdTables) -> void:
	var dd: Dictionary = d.duplicate(true)
	var gi := maxi(tables.index_of("itype", "glock_19"), 1)
	var snap_with := func(g: Variant) -> Snapshot:
		dd["player"]["wielded_gun"] = g
		return Snapshot.from_data(dd)
	var good: Snapshot = snap_with.call({"type": gi, "dirt": 4200, "faults": ["fault_gun_dirt", "fault_gun_blackpowder"], "rounds": 12})
	_check.call(good.is_valid() and good.player_gun == {"type": gi, "dirt": 4200, "rounds": 12,
			"faults": ["fault_gun_dirt", "fault_gun_blackpowder"], "suppressed": false} and good.player_gun["faults"] is Array,
			"gun state: a wielded gun's type, dirt, faults and rounds parse (%s %s)" % [good.error, good.player_gun])
	var bare: Snapshot = snap_with.call({"type": gi})
	_check.call(bare.is_valid() and bare.player_gun == {"type": gi, "dirt": -1, "rounds": -1, "faults": [], "suppressed": false},
			"gun state: no dirt / rounds give -1, no faults none (%s)" % [bare.player_gun])
	var quiet := []
	for v: Variant in [true, false, "true", 1, 1.0, [true], {}, null]:
		var q: Snapshot = snap_with.call({"type": gi, "suppressed": v})
		quiet.append(q.player_gun.get("suppressed") if q.is_valid() else "invalid")
	_check.call(quiet == [true, false, false, false, false, false, false, false],
			"gun state: suppressed only for a JSON true, anything else is false (%s)" % [quiet])
	dd["player"].erase("wielded_gun")
	var none := Snapshot.from_data(dd)
	var null_gun: Snapshot = snap_with.call(null)
	_check.call(none.is_valid() and none.player_gun == {} and null_gun.is_valid() and null_gun.player_gun == {},
			"gun state: absent gives {}")
	var long_fault := "f".repeat(65)
	var bad := [[], "glock", 5, {"type": -1}, {"type": "x"}, {"type": gi, "dirt": 10001}, {"type": gi, "dirt": -1},
			{"type": gi, "dirt": "4200"}, {"type": gi, "dirt": 4.5}, {"type": gi, "dirt": NAN}, {"type": gi, "rounds": -1},
			{"type": gi, "rounds": 100001}, {"type": gi, "rounds": [1]}, {"type": gi, "faults": "fault_gun_dirt"},
			{"type": gi, "faults": {}}, {"type": gi, "faults": [5]}, {"type": gi, "faults": [long_fault]},
			{"type": gi, "faults": _strings(17)}, {"type": gi, "dirt": null}]
	var passed := []
	for g: Variant in bad:
		var s: Snapshot = snap_with.call(g)
		if s.is_valid():
			passed.append(g)
	var ok16: Snapshot = snap_with.call({"type": gi, "faults": _strings(16)})
	var ok64: Snapshot = snap_with.call({"type": gi, "faults": ["f".repeat(64)]})
	_check.call(passed.is_empty() and ok16.is_valid() and ok64.is_valid(),
			"gun state: non-objects, bad types, out-of-range values, too many or too long faults fail the snapshot (%s)" % [passed])
	_test_gun_modes(dd, gi, snap_with)


## Fire modes (slice 3, part 2): wielded_gun / offhand_gun `modes` + `mode`, cleaned; never a failed snapshot for them.
func _test_gun_modes(dd: Dictionary, gi: int, snap_with: Callable) -> void:
	var rows := [["DEFAULT", "semi-auto", 1, 0], ["AUTO", "<color_red>auto</color>", 4, 0],
			["underbarrel DEFAULT", "shotgun", 1, 0], ["REACH", "bayonet", 1, 1]]
	var s: Snapshot = snap_with.call({"type": gi, "modes": rows, "mode": 1})
	_check.call(s.is_valid() and s.player_gun["mode_id"] == "AUTO" and s.player_gun["modes"].size() == 4
			and s.player_gun["modes"][1] == {"id": "AUTO", "name": "auto", "shots": 4, "flags": 0}
			and s.player_gun["modes"][2]["id"] == "underbarrel DEFAULT",
			"gun modes: rows and the current one read, colour tags gone (%s)" % [s.player_gun.get("modes")])
	var bad_rows := [["", "x", 1, 0], ["A\nB", "x", 1, 0], ["AUTOé", "x", 1, 0], ["x".repeat(65), "x", 1, 0],
			[7, "x", 1, 0], ["NAN", "x", NAN, 0], ["BIG", "x", 1e12, 0], ["NEG", "x", -1, 0], ["FL", "x", 1, 256],
			["SHORT", "x", 1], "row", ["DEFAULT", "again", 1, 0], [" LEAD", "x", 1, 0], ["TRAIL ", "x", 1, 0],
			["CTRL", "a\u0007b\tc", 2, 0]]   # 16 rows: all looked at
	var dirty: Snapshot = snap_with.call({"type": gi, "modes": [rows[0]] + bad_rows, "mode": 12})
	var ids := (dirty.player_gun.get("modes", []) as Array).map(func(m: Dictionary) -> String: return m["id"])
	var ctrl_name: String = dirty.player_gun["modes"][-1]["name"] if dirty.is_valid() else "?"
	_check.call(dirty.is_valid() and ids == ["DEFAULT", "CTRL"] and ctrl_name == "abc" and dirty.player_gun["mode_id"] == "",
			"gun modes: bad ids (empty, newline, non-ASCII, 65 long, not text, a space at an end), NaN / 1e12 / -1 shots, flags 256, short or "
			+ "repeated rows dropped; control characters out of a name; a mode on a dropped row is \"\" (%s %s)"
			% [ids, ctrl_name])
	var many := []
	for i in 20:
		many.append(["M%d" % i, "m", 1, 0])
	var big: Snapshot = snap_with.call({"type": gi, "modes": many, "mode": 15})
	var past: Snapshot = snap_with.call({"type": gi, "modes": many, "mode": 16})
	var modes_of := func(m: Variant) -> String:
		var x: Snapshot = snap_with.call({"type": gi, "modes": rows, "mode": m})
		return x.player_gun["mode_id"] if x.is_valid() else "invalid"
	var odd := [modes_of.call("1"), modes_of.call(-1), modes_of.call(1.5), modes_of.call(null), modes_of.call(4),
			modes_of.call(1.0)]
	var junk: Snapshot = snap_with.call({"type": gi, "modes": "auto", "mode": 0})
	_check.call(big.player_gun["modes"].size() == 16 and big.player_gun["mode_id"] == "M15" and past.player_gun["mode_id"] == ""
			and odd == ["", "", "", "", "", "AUTO"] and junk.is_valid() and junk.player_gun["modes"] == []
			and not snap_with.call({"type": gi}).player_gun.has("modes"),
			"gun modes: 20 rows: the first 16; a mode as text, -1, 1.5, null or past the rows gives \"\"; not a list: none; "
			+ "none sent: no modes key (%s)" % [odd])
	dd["player"]["wielded_gun"] = {"type": gi}
	dd["player"]["offhand_gun"] = {"type": gi, "rounds": 3, "modes": rows, "mode": 0}
	var two := Snapshot.from_data(dd)
	dd["player"]["offhand_gun"] = {"type": "x"}
	var broken := Snapshot.from_data(dd)
	dd["player"].erase("offhand_gun")
	var one := Snapshot.from_data(dd)
	_check.call(two.is_valid() and two.player_offhand_gun["rounds"] == 3 and two.player_offhand_gun["mode_id"] == "DEFAULT"
			and not broken.is_valid() and broken.error.contains("player.offhand_gun") and one.is_valid()
			and one.player_offhand_gun == {},
			"gun modes: the off-hand gun reads like the wielded one, fails the snapshot as it does (%s), absent is {}"
			% [broken.error])


static func _strings(n: int) -> Array:
	var out := []
	for i in n:
		out.append("fault_%d" % i)
	return out


## Stands in for CddaSim with queue_action_at: keeps what reached it.
## A backend with use_item (ItemActions.use) and consume_item: records each call; `queued` is its queue's length.
class UseBackend extends RefCounted:
	var calls: Array = []
	var queued := 0

	func use_item(uid: float, type: float, tag := 0, method := "") -> bool:
		calls.append([uid, type, tag] if method == "" else [uid, type, tag, method])
		return true

	func consume_item(uid: float, type: float, tag := 0, _part := "") -> bool:
		calls.append([uid, type, tag])
		return true

	func queued_actions() -> int:
		return queued

	func throw_item(uid: float, _type: float, _pos: Vector3i) -> bool:
		calls.append(["throw", uid])
		return true


## A LiveSession with no game running (its sim gone).
class NoSimBackend extends RefCounted:
	func sim() -> RefCounted:
		return null

	func use_item(_uid: float, _type: float, _tag := 0, _method := "") -> bool:
		return false


## A stand-in for CddaSim's queue_item_action (LiveSession.use_item): records what it is given.
class UseSim extends RefCounted:
	var sent: Array = []

	func queue_item_action(d: Dictionary) -> bool:
		sent.append(d)
		return true


class AtSim extends RefCounted:
	var sent: Array = []

	func queue_action_at(action: String, square: Vector3i) -> bool:
		sent.append([action, square])
		return true


## LiveSession.queue_action_at: reaches the sim with its square; false without a game or on a DLL without it.
func _test_queue_at() -> void:
	var ls := LiveSession.new()
	var sq := Vector3i(195, 384, 0)
	var no_game := not ls.queue_action_at(AimController.AT_ACTION, sq)
	ls._sim = RefCounted.new()   # an older DLL: no queue_action_at
	var old_dll := not ls.queue_action_at(AimController.AT_ACTION, sq)
	var sim := AtSim.new()
	ls._sim = sim
	var ok := ls.queue_action_at(AimController.AT_ACTION, sq)
	_check.call(no_game and old_dll and ok and sim.sent == [[AimController.AT_ACTION, sq]],
			"melee: LiveSession.queue_action_at reaches the sim with its square; none without a game or the method (%s)"
			% [sim.sent])
	ls._sim = null
	ls.free()


## F3: the player's damage events reach HurtCue (others' and junk don't); it rises smoothly, fades out, holds up
## (no blinking) under fast hits, keeps a faint floor while a body part bleeds, and stays dark when off.
func _test_hurt_cue(root: Node, aim: AimController) -> void:
	var hf := aim.hits
	var me := hf.player_uid()
	var got: Array = []
	var on_hurt := func(a: int) -> void: got.append(a)
	hf.player_hurt.connect(on_hurt)
	hf.on_events([{"kind": "damage", "uid": me, "amount": 12, "other": 5}, {"kind": "damage", "uid": me + 1, "amount": 9},
			{"kind": "damage", "uid": me, "amount": 0}, {"kind": "damage", "uid": me, "amount": "7"},
			{"kind": "damage", "uid": me, "amount": -3}, {"kind": "death", "uid": me}, {"kind": "damage", "amount": 4},
			{"kind": "damage", "uid": float(me), "amount": 3.0}])
	hf.player_hurt.disconnect(on_hurt)
	_check.call(got == [12, 3], "hurt: only the player's damage with an amount reaches the cue (%s)" % [got])

	var cue := HurtCue.new()
	cue.world = aim.world
	root.add_child(cue)
	var parts: Array[Snapshot.BodyPart] = aim.world.snapshot.player_parts.duplicate()
	aim.world.snapshot.player_parts.clear()   # nobody bleeding
	cue.hurt(10)
	cue.step(0.05)
	var rising := cue.shown > 0.0 and cue.shown < cue.peak and cue.visible
	var up := cue.shown
	for i in 6:
		cue.step(0.05)
		up = maxf(up, cue.shown)
	for i in 40:
		cue.step(0.1)
	var gone := cue.shown == 0.0 and not cue.visible
	_check.call(rising and up > 0.3 and gone, "hurt: a hit rises over a few frames and fades out (%.2f)" % up)
	var lows: Array[float] = []
	for f in 90:   # 3 s of hits 10 times a second, at 60 frames a second
		if f % 6 == 0:
			cue.hurt(3)
		cue.step(1.0 / 60.0)
		if f >= 30:   # settled after half a second
			lows.append(cue.shown)
	var held: bool = lows.min() > 0.3 and lows.max() - lows.min() < 0.25
	var cap := HurtCue.MAX_ALPHA + 1e-6   # Color is float32
	var top := HurtCue.tint_for(1.0).a <= cap and HurtCue.tint_for(5.0).a <= cap \
			and HurtCue.tint_for(0.0).a == 0.0 and HurtCue.tint_for(NAN).a == 0.0
	_check.call(held and top, "hurt: fast hits hold it up without blinking, the tint stays under %.2f (%.2f..%.2f)"
			% [HurtCue.MAX_ALPHA, lows.min(), lows.max()])
	var b := Snapshot.BodyPart.new()
	b.bleed = 2
	aim.world.snapshot.player_parts.append(b)
	for i in 40:
		cue.step(0.1)
	var floor_ok := is_equal_approx(cue.shown, HurtCue.BLEED_LEVEL) and cue.visible
	cue.enabled = false
	cue.hurt(30)
	for i in 10:
		cue.step(0.1)
	var off_ok := cue.shown < HurtCue.BLEED_LEVEL and cue.peak == 0.0
	for i in 10:
		cue.step(0.1)
	off_ok = off_ok and cue.shown == 0.0 and not cue.visible
	_check.call(floor_ok and off_ok, "hurt: bleeding keeps a faint steady edge; off, hits do nothing and it fades out")
	aim.world.snapshot.player_parts.assign(parts)
	cue.free()
	var path := preload("res://tests/test_dir.gd").path("hud_hurt.cfg")
	var hs := HudSettings.new()
	var m := KeyMenu.new()
	m.add_hud_settings(hs, path)
	var was_on := hs.hurt_cues and m.hurt_check.button_pressed and m.options.name_of(m.hurt_check) == "Hurt tint"
	m.hurt_check.button_pressed = false
	var back := HudSettings.new()
	var why := back.load_file(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[hurt]\ncues=\"no\"\n")
	f.close()
	var odd := HudSettings.new()
	var odd_why := odd.load_file(path)
	_check.call(was_on and not hs.hurt_cues and not back.hurt_cues and back.mood_cues and why == ""
			and odd.hurt_cues and odd_why.contains("hurt tint"),
			"hurt: on by default; the F1 box turns it off and saves it; a non-bool in the file leaves it on, with a warning")
	m.free()


## F3: pain and low stamina at the view's edges (StrainCue): the levels from CDDA's numbers, junk and unsent needs
## show nothing, the cue fades in and out steadily (never jumps or pulses), and is dark when off.
func _test_strain_cue(root: Node) -> void:
	var pains := [StrainCue.pain_for(0), StrainCue.pain_for(StrainCue.PAIN_FROM), StrainCue.pain_for(35),
			StrainCue.pain_for(StrainCue.PAIN_FULL), StrainCue.pain_for(32767), StrainCue.pain_for(-40)]
	var junk := [StrainCue.pain_for("50"), StrainCue.pain_for(NAN), StrainCue.pain_for(INF), StrainCue.pain_for(null),
			StrainCue.tired_for("0"), StrainCue.tired_for(NAN), StrainCue.tired_for(-INF), StrainCue.tired_for([])]
	var tireds := [StrainCue.tired_for(100), StrainCue.tired_for(StrainCue.STAMINA_FROM), StrainCue.tired_for(12.5),
			StrainCue.tired_for(0), StrainCue.tired_for(-5)]
	_check.call(pains == [0.0, 0.0, 0.5, 1.0, 1.0, 0.0] and tireds == [0.0, 0.0, 0.5, 1.0, 1.0]
			and junk.all(func(x: float) -> bool: return x == 0.0),
			"strain: pain from %d to %d and stamina under %d%% become 0..1; junk is 0 (%s %s)"
			% [StrainCue.PAIN_FROM, StrainCue.PAIN_FULL, StrainCue.STAMINA_FROM, pains, tireds])

	var data := HudData.new()
	var cue := StrainCue.new()
	cue.data = data
	root.add_child(cue)
	data.needs = {"pain": {"value": 80, "word": "", "level": HudData.UNKNOWN}}   # not sent
	cue.step(0.5)
	var unsent := cue.pain_shown == 0.0 and cue.tired_shown == 0.0 and not cue.visible
	data.needs = {"pain": {"value": StrainCue.PAIN_FULL, "word": "", "level": HudData.BAD},
			"stamina": {"value": 0, "word": "", "level": HudData.BAD}}
	var seen: Array[float] = []
	for i in 60:   # 3 s
		cue.step(0.05)
		seen.append(cue.pain_shown)
	var steady := true
	for i in range(1, seen.size()):
		steady = steady and seen[i] >= seen[i - 1] and seen[i] - seen[i - 1] <= StrainCue.FADE_PER_S * 0.05 + 1e-6
	var m := cue.material as ShaderMaterial
	var full := cue.pain_shown == 1.0 and cue.tired_shown == 1.0 and cue.visible \
			and float(m.get_shader_parameter("pain")) == 1.0 and float(m.get_shader_parameter("tired")) == 1.0
	_check.call(unsent and steady and full and seen[9] < 0.5,
			"strain: unsent needs show nothing; severe pain and no stamina fade in over 2 s without jumps (%.2f at 0.5 s)"
			% seen[9])
	data.needs["stamina"] = {"value": 60, "word": "", "level": HudData.OK}
	cue.step(0.5)
	var resting := cue.tired_shown == 0.75 and cue.pain_shown == 1.0   # half a second down at FADE_PER_S
	cue.enabled = false
	for i in 30:
		cue.step(0.1)
	var off := cue.pain_shown == 0.0 and cue.tired_shown == 0.0 and not cue.visible
	cue.data = null
	cue.enabled = true
	cue.step(NAN)
	cue.step(1.0)
	_check.call(resting and off and not cue.visible,
			"strain: rested stamina fades out; off or without data it shows nothing")
	cue.free()
