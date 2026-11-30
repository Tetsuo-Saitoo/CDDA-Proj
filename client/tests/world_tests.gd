extends RefCounted
## World view checks (block C, world lead), run by run_tests.gd: fields in the air (FieldView: fire, sparks,
## smoke and gas) and on the ground (GoreView's newer kinds).

var _check: Callable


func run(root: Node, check: Callable, data: Variant, tables: IdTables) -> void:
	_check = check
	print("fields (C6)")
	var world := WorldView.new()
	root.add_child(world)
	world.set_id_tables(tables)
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var bo: Array = d["bubble_origin"]
	world.coords.set_bubble_origin(Vector3i(int(bo[0]), int(bo[1]), int(bo[2])))
	var sm0: Dictionary = d["submaps"][0]
	var L := FieldView.Look
	var fv := FieldView.new()
	root.add_child(fv)
	var gv := GoreView.new()
	root.add_child(gv)
	sm0["fields"] = []   # the mock town has fields of its own elsewhere: count on top of them
	var plain := Snapshot.from_data(d)
	fv.apply(plain, world)
	gv.apply(plain, world)
	var before := [fv.count(L.FLAME), fv.count(L.GAS), fv.count(L.SPARK), fv.count(L.SWARM), fv.count(), gv.count()]
	var f := func(id: String) -> int: return tables.index_of("field", id)
	sm0["fields"] = [[5, f.call("fd_fire"), 2, 0], [7, f.call("fd_smoke"), 3, 0], [9, f.call("fd_hot_air2"), 2, 0],
			[11, f.call("fd_blood"), 1, 0], [13, f.call("fd_electricity"), 1, 0], [15, f.call("fd_bee_swarm"), 1, 0],
			[17, f.call("fd_acid"), 2, 0]]
	var snap := Snapshot.from_data(d)
	_check.call(snap.is_valid(), "fields: scene valid " + snap.error)
	fv.apply(snap, world)
	var added := [fv.count(L.FLAME) - before[0], fv.count(L.GAS) - before[1], fv.count(L.SPARK) - before[2],
			fv.count(L.SWARM) - before[3]]
	_check.call(added == [2, 3, 2, 7], "fields: 2 flames, 3 smoke puffs, 2 sparks, 7 bees %s" % [added])
	_check.call(fv.count() - before[4] == 14, "fields: hot air, blood and acid are not drawn in the air")
	var prio := func(n: String) -> int: return (fv.get_node(n) as GeometryInstance3D).material_override.render_priority
	_check.call(prio.call("gas") < -100 and prio.call("swarm") < -100 and prio.call("flame") == 0
			and prio.call("spark") == 0, "fields: gas and swarms darken with the light, flames and sparks glow")
	gv.apply(snap, world)
	_check.call(gv.count() - before[5] == 2, "ground fields: blood and acid splats (+%d)" % (gv.count() - before[5]))

	var sq := Vector3i(100, 200, 1)
	var corner := Vector3(4, 3, 7)
	var fl := []
	FieldView.place(fl, L.FLAME, Color.ORANGE, corner, sq, 3, 99)
	var ok := fl.size() == 3
	for e: Array in fl:
		var xf: Transform3D = e[0]
		var o := xf.origin - corner
		ok = ok and o.x > 0.0 and o.x < 1.0 and o.z > 0.0 and o.z < 1.0 and absf(o.y - xf.basis.y.length() * 0.5) < 0.001
	_check.call(ok, "fields: flames stand on their square, base on the floor")
	var again := []
	FieldView.place(again, L.FLAME, Color.ORANGE, corner, sq, 3, 99)
	_check.call(str(again) == str(fl), "fields: placement is deterministic")
	var gas := []
	FieldView.place(gas, L.GAS, FieldView.KINDS["fd_smoke"][1], corner, sq, 3, 99)
	var c0: Color = gas[0][1]
	_check.call(c0.a < 0.6 and c0.r < 0.5 and (gas[2][0] as Transform3D).origin.y > corner.y + 2.0,
			"fields: smoke is grey and see-through, and fills the room's height")
	var capped := []
	FieldView.place(capped, L.SWARM, Color.BLACK, corner, sq, 3, 4)
	_check.call(capped.size() == 4, "fields: place stops at the cap")
	for look: int in [L.FLAME, L.SPARK, L.GAS, L.SWARM]:
		var code := FieldView.shader(look).code
		_check.call(code.contains("MAIN_CAM_INV_VIEW_MATRIX") and code.contains("blend_add" if look == L.SPARK else "blend_mix"),
				"fields: %s shader faces the main camera (both VR eyes)" % L.keys()[look])

	fv.view_z_max = int(sm0["pos"][2]) - 1
	fv.apply(snap, world)
	_check.call(fv.count() == 0 and fv.get_node_or_null("flame") == null, "fields: cut away above the view level")
	fv.view_z_max = CddaCoords.Z_LIMIT
	_cutaway(world, fv, gv, snap, int(sm0["pos"][2]))
	fv.max_per_look = 1
	fv.apply(snap, world)
	_check.call(fv.count(L.GAS) == 1 and fv.count(L.SWARM) == 1, "fields: instances per look are capped")
	var bare := WorldView.new()
	root.add_child(bare)
	fv.apply(snap, bare)
	_check.call(fv.count() == 0, "fields: nothing without id tables")
	bare.free()
	gv.free()
	fv.free()
	world.free()
	_job_catalogs(root, data, tables)
	_door_leaves(root)
	_body_limits(data, tables)
	_light_levels(data)
	_stairs_settled()
	_needs(data)
	_heat_cookware(data)
	_ceiling_from_below(data, tables)


## In a basement or underground, looking up shows the ceiling, never the level above: a wall, window, stairs or ramp
## on the floor above draws no floor of its own, so it closes the ceiling under it too, where the room below can see
## it. Solid ground under a wall gets nothing (a level of rock stays as cheap as before). Every underside lies a little
## under its floor: a furniture model's feet, drawn both sides, showed through a ceiling in the same plane.
func _ceiling_from_below(data: Variant, tables: IdTables) -> void:
	print("ceilings from below")
	var cat := TerrainCatalog.new()
	cat.load_registry_dir(ProjectSettings.globalize_path("res://").path_join("../assets/registry").simplify_path())
	cat.set_tables(tables)
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var up := {}
	var down := {}
	for s: Dictionary in d["submaps"]:
		if up.is_empty() and int(s["pos"][2]) == 0:
			up = s
	for s: Dictionary in d["submaps"]:
		if int(s["pos"][2]) == -1 and int(s["pos"][0]) == int(up["pos"][0]) and int(s["pos"][1]) == int(up["pos"][1]):
			down = s
	if down.is_empty():
		_check.call(false, "ceiling: the mock has a level under its first submap")
		return
	var t := func(id: String) -> int: return tables.index_of("ter", id)
	for s: Dictionary in [up, down]:
		for i in 144:
			s["ter"][i] = t.call("t_soil" if s == down else "t_floor")
			s["furn"][i] = 0
			s["flags"][i] = Snapshot.FLAG_ROOF
		s["items"] = []
	for y in range(2, 5):   # the room below
		for x in range(1, 6):
			down["ter"][y * 12 + x] = t.call("t_floor")
	var over := {Vector2i(1, 3): "t_wall_w", Vector2i(2, 3): "t_window", Vector2i(3, 3): "t_stairs_up",
			Vector2i(4, 3): "t_floor", Vector2i(8, 8): "t_wall_w"}   # the last over solid ground
	for sq: Vector2i in over:
		up["ter"][sq.y * 12 + sq.x] = t.call(over[sq])
	var snap := Snapshot.from_data(d)
	if not snap.is_valid():
		_check.call(false, "ceiling: test snapshot " + snap.error)
		return
	cat.set_snapshot(snap)
	var K := TerrainCatalog.Kind
	var kinds := [K.WALL, K.WINDOW, K.STAIRS_UP, K.FLOOR]
	var got := ["t_wall_w", "t_window", "t_stairs_up", "t_floor"].map(func(id: String) -> int: return cat.style_for_id(id).kind)
	var r := TerrainMesher.new(snap, cat).build(Vector3i(int(up["pos"][0]), int(up["pos"][1]), 0))
	var under := {}   # square -> colour of what looks down from about the floor's height
	var in_plane := 0   # of those, how many lie in the floor's own plane, where a model's feet would show through
	for s in r.terrain.get_surface_count() if r.terrain != null else 0:
		var arr := r.terrain.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for i in range(0, v.size(), 3):
			var c := (v[i] + v[i + 1] + v[i + 2]) / 3.0
			if n[i].y < -0.5 and absf(c.y) < 0.05:
				under[Vector2i(floori(c.x), floori(c.z))] = col[i]
				in_plane += 1 if c.y > -0.002 else 0
	var open := [Vector2i(1, 3), Vector2i(2, 3), Vector2i(3, 3), Vector2i(4, 3)].filter(func(sq: Vector2i) -> bool:
			return not under.has(sq) or (under[sq] as Color).get_luminance() <= 0.6)
	_check.call(got == kinds and open.is_empty(),
			"ceiling: a wall, a window and stairs above a room close its ceiling like a floor does (kinds %s; open %s)" % [got, open])
	_check.call(not under.has(Vector2i(8, 8)), "ceiling: nothing under a wall that stands on solid ground")
	_check.call(not under.is_empty() and in_plane == 0,
			"ceiling: every underside lies just under its floor, so what stands on the floor never shows through (%d in its plane)" % in_plane)


## A cutaway change (PgUp / PgDn, top-down following the player) redraws fields and gore from the world's
## snapshot at once; nothing is redrawn while it stays put.
func _cutaway(world: WorldView, fv: FieldView, gv: GoreView, snap: Snapshot, z: int) -> void:
	world.snapshot = snap
	world.z_max_content = z
	world.view_z_max = CddaCoords.Z_LIMIT
	fv.apply(snap, world)
	gv.apply(snap, world)
	var full := [fv.count(), gv.count()]
	world.view_z_max = z - 1   # the fields' level cut away (blood and acid lie there too)
	fv.refresh()
	gv.refresh()
	var cut := [fv.count(), gv.count()]
	world.view_z_max = CddaCoords.Z_LIMIT
	fv.refresh()
	gv.refresh()
	var back := [fv.count(), gv.count()]
	fv.max_per_look = 0   # a redraw now would draw nothing
	fv.refresh()
	var kept := fv.count()
	fv.max_per_look = FieldView.MAX_PER_LOOK
	_check.call(full[0] > 0 and cut[0] == 0 and cut[1] <= full[1] - 2 and back == full and kept == full[0],
			"fields: a cutaway change redraws fields and gore at once, nothing while it stays %s %s %s" % [full, cut, back])
	var gone := WorldView.new()
	fv.apply(snap, gone)
	gone.free()
	fv.refresh()   # the world it followed is gone: nothing happens
	world.snapshot = null
	world.z_max_content = 0
	world.view_z_max = CddaCoords.Z_LIMIT
	fv.view_z_max = CddaCoords.Z_LIMIT


## The meshing job has catalogs of its own (it runs on a worker while the main thread looks styles up).
func _job_catalogs(root: Node, data: Variant, tables: IdTables) -> void:
	print("meshing job catalogs")
	var w := WorldView.new()
	w.mesh_on_worker = true   # also headless: only lookups on this thread while the worker meshes
	w.catalog.load_registry_dir(ProjectSettings.globalize_path("res://").path_join("../assets/registry").simplify_path())
	root.add_child(w)
	w.set_id_tables(tables)
	var snap := Snapshot.from_data(data)
	w.submit(snap)
	var mid := w.catalog.style_for(snap.submaps.values()[0].ter[0])   # main thread, while the job may run
	w.finish_pending()
	_check.call(mid != null and w._job_catalog != w.catalog and w._job_props != w.props
			and w._job_catalog.registry == w.catalog.registry and w._job_catalog.tables == tables,
			"job: own catalogs, same registry and tables")
	var first := w._job_catalog
	w.apply_snapshot(snap)
	_check.call(w._job_catalog == first, "job: catalogs kept while nothing changes")
	w.set_id_tables(null)
	w.apply_snapshot(snap)
	_check.call(w._job_catalog != first and w._job_catalog.tables == null and w.catalog.tables == null,
			"job: new catalogs when the tables change")
	w.set_id_tables(tables)
	w.submit(snap)
	w.set_id_tables(null)   # while the job runs: no wait
	var during := w.busy()
	w.finish_pending()
	var stale := w._built.values().all(func(b: Dictionary) -> bool: return b["rev"] == -1)
	_check.call(during and stale and w.tables == null, "job: id tables change without waiting; all redone after the job")
	w.free()


## A leaf made again follows CDDA's state, not an angle kept from before (live: dropped leaves forget theirs).
func _door_leaves(root: Node) -> void:
	print("door leaves made again")
	var w := WorldView.new()
	root.add_child(w)
	w.door_local = false
	var sq := Vector3i(-900, -900, 0)
	var d := {"square": sq, "local": Vector3.ZERO, "along_x": true, "color": Color.GRAY, "glass": false,
			"open": false, "locked": false}
	w.door_state[sq] = {"angle": Grabbable.OPEN_REST}   # left open, then CDDA closed it
	var g := Grabbable.door(w, d)
	_check.call(g.angle == 0.0, "doors: a kept open angle doesn't open a door CDDA has shut")
	g.free()
	w.door_state[sq] = {"angle": 0.0}
	d["open"] = true
	g = Grabbable.door(w, d)
	_check.call(g.angle == Grabbable.OPEN_REST, "doors: a kept shut angle doesn't shut a door CDDA has opened")
	g.free()
	w.door_state[sq] = {"angle": 1.2}
	g = Grabbable.door(w, d)
	_check.call(is_equal_approx(g.angle, 1.2), "doors: an angle that agrees is kept")
	g.free()
	var odd := []
	for bad: float in [INF, -INF, 1e30]:
		w.door_state[sq] = {"angle": bad}
		g = Grabbable.door(w, d)
		odd.append(is_finite(g.angle) and absf(g.angle) <= Grabbable.MAX_ANGLE)
		g.set_angle(NAN)
		g.begin_hand(Vector3(NAN, 0, 0))
		g.drag_hand(Vector3(INF, 0, 0))
		odd.append(is_finite(g.angle) and is_finite(float(w.door_state.get(sq, {}).get("angle", 0.0))))
		g.free()
	_check.call(not odd.has(false), "doors: angles that aren't finite numbers are ignored, kept ones clamped")
	w.door_state.clear()
	var pos := CddaCoords.ms_to_sm(sq)
	var one: Array[Dictionary] = [d]
	var none: Array[Dictionary] = []
	var node := Node3D.new()
	w.add_child(node)
	w._build_doors(node, pos, one)
	w.door_state[sq] = {"angle": 1.2}
	w._build_doors(node, pos, none)
	_check.call(not w.grabbables.has(sq) and not w.door_state.has(sq), "doors: live, a dropped leaf forgets its angle")
	w.door_local = true
	w._build_doors(node, pos, one)
	w.door_state[sq] = {"angle": 1.2}
	w._build_doors(node, pos, none)
	_check.call(not w.grabbables.has(sq) and w.door_state.has(sq) and w._door_squares.is_empty(),
			"doors: mock keeps the client's own door state")
	w.free()


## Body parts and covers past the caps are left out, not the whole snapshot; worn layers per part are capped.
func _body_limits(data: Variant, tables: IdTables) -> void:
	print("body limits")
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var pl: Dictionary = d["player"]
	var ids: Array = pl["body_parts"]
	var n := ids.size()
	for key: String in ["body_parts", "hp", "hp_max", "bleed", "bandaged", "disinfected", "bite", "infected"]:
		if pl.has(key):
			var col := []
			for i in Snapshot.MAX_BODY_PARTS + 8:
				col.append(pl[key][i % n])
			pl[key] = col
	var torso := tables.body_parts.find("torso")
	var arm := tables.body_parts.find("arm_l")
	var covers := []
	for i in 200:
		covers.append(torso)
	covers.append(arm)   # past the scanned part of the list
	var worn := []
	for i in PlayerBody.MAX_LAYERS + 4:
		worn.append({"type": 1 + i, "layer": 2, "covers": covers})
	pl["worn"] = worn
	var snap := Snapshot.from_data(d)
	_check.call(snap.is_valid() and snap.player_parts.size() == Snapshot.MAX_BODY_PARTS,
			"body: parts past the cap are left out, the snapshot kept " + snap.error)
	_check.call(torso >= 0 and snap.player_worn.size() == worn.size()
			and snap.player_worn[0].covers == PackedInt32Array([torso]), "body: each covered part once, the list bounded")
	var layers := PlayerBody.plan(snap, tables).filter(func(p: Dictionary) -> bool:
			return p["part"] == "torso" and p["kind"] == "worn")
	_check.call(layers.size() == PlayerBody.MAX_LAYERS and layers[-1]["item"] == worn.size()
			and layers[0]["item"] == worn.size() - PlayerBody.MAX_LAYERS + 1,
			"body: at most %d layers a part, the outer ones" % PlayerBody.MAX_LAYERS)
	var pb := PlayerBody.new()
	pb.apply(snap, tables)
	var a := pb.get_node("torso").get_child(0) as MeshInstance3D
	var pb2 := PlayerBody.new()
	pb2.apply(snap, tables)
	_check.call(a.mesh == (pb2.get_node("torso").get_child(0) as MeshInstance3D).mesh, "body: same boxes share a mesh")
	pb.free()
	pb2.free()


## A snapshot spanning many levels gives the light atlas only the levels around the player.
func _light_levels(data: Variant) -> void:
	print("light atlas levels")
	var d: Dictionary = (data as Dictionary).duplicate(true)
	d["z_levels"] = [-CddaCoords.Z_LIMIT, CddaCoords.Z_LIMIT]
	for z: int in [-CddaCoords.Z_LIMIT, CddaCoords.Z_LIMIT]:
		var sm: Dictionary = (d["submaps"][0] as Dictionary).duplicate(true)
		sm["pos"] = [sm["pos"][0], sm["pos"][1], z]
		(d["submaps"] as Array).append(sm)
	var snap := Snapshot.from_data(d)
	var m := LightMap.build(snap, false)
	_check.call(snap.is_valid() and m.levels == LightMap.MAX_LEVELS and m.z_lo <= snap.player_pos.z
			and m.z_lo + m.levels > snap.player_pos.z and m.image.get_height() == LightMap.SIZE * LightMap.MAX_LEVELS,
			"light: at most %d atlas levels, the player's among them %s" % [LightMap.MAX_LEVELS, snap.error])


## Live stairs: the steps are worked out only from a settled world (nothing queued, the newest snapshot shown).
func _stairs_settled() -> void:
	var m := preload("res://scripts/main.gd")
	_check.call(m.stairs_settled(0, false, 5, 5) and not m.stairs_settled(1, false, 5, 5)
			and not m.stairs_settled(0, true, 5, 5) and not m.stairs_settled(0, false, 6, 5),
			"stairs: live steps only when nothing is queued and the newest snapshot is shown")
	var sim := _FakeStairs.new()
	var s := {"dz": -1, "stand": Vector3i(3, 4, 0), "to": Vector3i(3, 4, -1)}
	var ok := StairUse.use_live(sim, s) == 1 and sim.calls == [[Vector3i(3, 4, 0), -1]]
	sim.answer = false
	ok = ok and StairUse.use_live(sim, s) == 0
	ok = ok and StairUse.use_live(sim, {}) == 0 and StairUse.use_live(sim, {"dz": 2, "stand": Vector3i.ZERO}) == 0 			and StairUse.use_live(sim, {"dz": 1.0, "stand": Vector3i.ZERO}) == 0 and sim.calls.size() == 2
	ok = ok and StairUse.use_live(RefCounted.new(), s) == -1 and StairUse.use_live(null, s) == -1
	_check.call(ok, "stairs: the bridge's stairs action gets the stair square and direction; older bridges fall back")


class _FakeStairs extends RefCounted:
	var calls: Array = []
	var answer := true

	func use_stairs(pos: Vector3i, dir: int) -> bool:
		calls.append([pos, dir])
		return answer


## Heat squares and the cookware on them (block L9): optional, read with their limits, anything odd refused.
func _heat_cookware(data: Variant) -> void:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var sm: Dictionary = (d["submaps"] as Array)[0]
	var at := Vector3i(int(sm["pos"][0]), int(sm["pos"][1]), int(sm["pos"][2]))
	var sq := CddaCoords.sm_to_ms(at) + Vector3i(3, 2, 0)   # tile 27
	var none := Snapshot.from_data(d)
	_check.call(none.is_valid() and none.heat_at(sq).is_empty() and none.cookware_at(sq).is_empty(),
			"heat: none when not sent")
	sm["heat"] = [[27, 1, 40, 2, 120, 1], [5, 0, 0, 3, 0, false]]
	sm["cookware"] = [{"tile": 27, "uid": 900, "type": 41, "contents": [[901, 42, 1], [902, 43, 250]],
			"craft_result": 44, "craft_recipe": "soup_veggy", "craft_progress": 375}]
	var s := Snapshot.from_data(d)
	var cw: Array = s.cookware_at(sq) if s.is_valid() else []
	var ok: bool = s.is_valid() and s.heat_at(sq) == {"source": 1, "tool": 40, "fire": 2, "charges": 120, "lit": true} \
			and s.heat_at(CddaCoords.sm_to_ms(at) + Vector3i(5, 0, 0)).get("lit") == false and cw.size() == 1
	if ok:
		var c: Snapshot.Cookware = cw[0]
		ok = c.uid == 900 and c.type == 41 and c.contents == PackedInt64Array([901, 42, 1, 902, 43, 250]) \
				and c.craft_result == 44 and c.craft_recipe == "soup_veggy" and c.craft_progress == 375
	_check.call(ok, "heat: a lit stove and a pot on it with its contents and craft " + s.error)
	var many_heat := []
	for i in Snapshot.MAX_HEAT_PER_SUBMAP + 1:
		many_heat.append([i, 0, 0, 1, 0, 1])
	var many_items := []
	for i in Snapshot.MAX_COOK_CONTENTS + 1:
		many_items.append([1000 + i, 42, 1])
	var bad := {
		"heat on a tile twice": func() -> void: sm["heat"] = [[27, 1, 40, 2, 120, 1], [27, 0, 0, 1, 0, 1]],
		"heat source unknown": func() -> void: sm["heat"] = [[27, 7, 40, 2, 120, 1]],
		"fire past 3": func() -> void: sm["heat"] = [[27, 0, 0, 9, 0, 1]],
		"charges past int32": func() -> void: sm["heat"] = [[27, 1, 40, 2, 1e12, 1]],
		"heat entry short": func() -> void: sm["heat"] = [[27, 1, 40]],
		"too many heat squares": func() -> void: sm["heat"] = many_heat,
		"cookware off the heat": func() -> void: sm["cookware"][0]["tile"] = 28,
		"cookware uid 0": func() -> void: sm["cookware"][0]["uid"] = 0,
		"contents holding the pot": func() -> void: sm["cookware"][0]["contents"] = [[900, 42, 1]],
		"contents uid twice": func() -> void: sm["cookware"][0]["contents"] = [[901, 42, 1], [901, 43, 1]],
		"too much in the pot": func() -> void: sm["cookware"][0]["contents"] = many_items,
		"progress past 1000": func() -> void: sm["cookware"][0]["craft_progress"] = 1001,
		"recipe with a control character": func() -> void: sm["cookware"][0]["craft_recipe"] = "soup\nrm",
		"recipe too long": func() -> void: sm["cookware"][0]["craft_recipe"] = "x".repeat(Snapshot.MAX_NAME_LEN + 1),
		"recipe not text": func() -> void: sm["cookware"][0]["craft_recipe"] = 5,
		"cookware not an object": func() -> void: sm["cookware"] = [[27, 900, 41]],
	}
	var refused := []
	for what: String in bad:
		var keep_heat: Variant = (sm["heat"] as Array).duplicate(true)
		var keep_cw: Variant = (sm["cookware"] as Array).duplicate(true)
		(bad[what] as Callable).call()
		if Snapshot.from_data(d).is_valid():
			refused.append(what)
		sm["heat"] = keep_heat
		sm["cookware"] = keep_cw
	_check.call(refused.is_empty(), "heat: odd heat and cookware entries are refused %s" % str(refused))


## Stamina and needs for the HUD: optional, clamped, wrong types rejected.
func _needs(data: Variant) -> void:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var pl: Dictionary = d["player"]
	for k: String in ["stamina", "stamina_max"] + Snapshot.NEEDS:
		pl.erase(k)
	var none := Snapshot.from_data(d)
	_check.call(none.is_valid() and none.player_stamina == -1 and none.player_needs.is_empty(), "needs: absent when not sent")
	pl["stamina"] = 900
	pl["stamina_max"] = 1e30
	pl["hunger"] = 50
	pl["pain"] = -99999
	var s := Snapshot.from_data(d)
	_check.call(s.is_valid() and s.player_stamina == 900 and s.player_stamina_max == Snapshot.MAX_STAMINA
			and s.player_needs == {"hunger": 50, "pain": -32768}, "needs: read and clamped " + s.error)
	pl["thirst"] = "very"
	_check.call(not Snapshot.from_data(d).is_valid(), "needs: a value that is no number is refused")
