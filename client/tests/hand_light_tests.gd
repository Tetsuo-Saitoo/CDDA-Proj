extends RefCounted
## HandLights checks, run by run_tests.gd: player.held_lights parsing (good, hostile, an older bridge), what each
## hand shows (a flashlight's beam from either hand, a flare's flickering glow, nothing when unlit or empty), the
## light following the hand it is given (the first-person viewmodels under a camera, the body's hand, a bad or
## missing transform), reach and strength from CDDA's luminance, at most one shadowed beam (none on a VR budget),
## and off with the light pass (WorldLighting).

const UID_MAIN := 9001
const UID_OFF := 9002

var _check: Callable


func run(root: Node, check: Callable, data: Variant, tables: IdTables) -> void:
	_check = check
	print("hand lights")
	_test_parse(data)
	_test_plan(data, tables)
	_test_follow(root, data, tables)
	_test_glow(root, data, tables)
	_test_budget(root, data, tables)


## The mock with `main` wielded and `off` in the off hand (itype ids, "" none) and player.held_lights `lights`
## (null: not sent).
func _holding(data: Variant, tables: IdTables, main: String, off: String, lights: Variant) -> Snapshot:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var p: Dictionary = d["player"]
	var items := []
	if main != "":
		p["wielded"] = tables.index_of("itype", main)
		items.append([UID_MAIN, tables.index_of("itype", main), 0, -1, Snapshot.CARRIED_WIELDED])
	if off != "":
		items.append([UID_OFF, tables.index_of("itype", off), 0, -1, Snapshot.CARRIED_OFFHAND])
	p["items"] = items
	if lights != null:
		p["held_lights"] = lights
	return Snapshot.from_data(d)


## Where a beam starts for a hand at `xf`: BEAM_FORWARD ahead of it, at the torch's head.
func _ahead(xf: Transform3D) -> Vector3:
	return xf.origin - xf.basis.orthonormalized().z * HandLights.BEAM_FORWARD


func _test_parse(data: Variant) -> void:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	(d["player"] as Dictionary)["held_lights"] = [[0, 300, 0], [1, 240, 1]]
	var s := Snapshot.from_data(d)
	_check.call(s.is_valid() and s.player_held_lights == [{"hand": 0, "luminance": 300, "flame": false},
			{"hand": 1, "luminance": 240, "flame": true}], "held_lights: both hands read (%s)" % [s.player_held_lights])
	var old := Snapshot.from_data(data)
	_check.call(old.is_valid() and old.player_held_lights.is_empty(), "held_lights: an older bridge sends none: no lights")
	var bad := {"not a list": "x", "short entry": [[0, 300]], "long entry": [[0, 300, 0, 1]], "hand 2": [[2, 300, 0]],
		"hand -1": [[-1, 300, 0]], "no light": [[0, 0, 0]], "too bright": [[0, 10001, 0]], "a fraction": [[0, 300.5, 0]],
		"text": [[0, "300", 0]], "flame 2": [[0, 300, 2]], "flame bool": [[0, 300, true]], "nested": [[[0], 300, 0]],
		"huge": [[0, 1e300, 0]], "infinite": [[0, INF, 0]], "not a number": [[NAN, 300, 0]], "entry not a list": [{"hand": 0}]}
	for what: String in bad:
		var b: Dictionary = (data as Dictionary).duplicate(true)
		(b["player"] as Dictionary)["held_lights"] = bad[what]
		var sb := Snapshot.from_data(b)
		_check.call(sb.is_valid() and sb.player_held_lights.is_empty(), "held_lights: %s is left out, the snapshot kept" % what)
	var twice := Snapshot.held_lights_from([[0, 300, 0], [0, 650, 0], [1, 8, 0], [1, 20, 0]])
	_check.call(twice.size() == 2 and twice[0]["luminance"] == 300 and twice[1]["luminance"] == 8,
			"held_lights: one entry per hand, the first")
	var late := Snapshot.held_lights_from([[9, 1, 0], [9, 1, 0], [9, 1, 0], [9, 1, 0], [0, 300, 0]])
	_check.call(late.is_empty(), "held_lights: only the first %d entries are looked at" % Snapshot.MAX_HELD_LIGHTS_READ)
	var many := []
	for i in 100000:
		many.append([i % 2, 300, 0])
	var big: Dictionary = (data as Dictionary).duplicate(true)
	(big["player"] as Dictionary)["held_lights"] = many
	var sbig := Snapshot.from_data(big)
	_check.call(sbig.is_valid() and sbig.player_held_lights.size() == 2, "held_lights: a huge list gives at most 2 lights")


func _test_plan(data: Variant, tables: IdTables) -> void:
	var lit := _holding(data, tables, "flashlight_on", "", [[0, 300, 0]])
	var p := HandLights.plan_of(lit, tables)
	_check.call(p[0].get("kind") == "beam" and p[1].is_empty(), "plan: a lit flashlight in the main hand is a beam (%s)" % [p])
	_check.call(is_equal_approx(p[0].get("range", 0.0), LightMap.light_range(300.0)) and p[0]["range"] <= 14.0,
			"plan: the beam reaches no farther than CDDA's light of luminance 300 (%.1f m)" % p[0].get("range", 0.0))
	var heavy := HandLights.plan_of(_holding(data, tables, "heavy_flashlight_on", "", [[0, 650, 0]]), tables)
	var phone := HandLights.plan_of(_holding(data, tables, "cell_phone_flashlight", "", [[0, 8, 0]]), tables)
	_check.call(heavy[0].get("kind") == "beam" and phone[0].get("kind") == "beam"
			and heavy[0]["energy"] > p[0]["energy"] and p[0]["energy"] > phone[0]["energy"]
			and heavy[0]["range"] >= p[0]["range"] and p[0]["range"] > phone[0]["range"],
			"plan: a beam's strength and reach follow CDDA's luminance (phone 8 < flashlight 300 < heavy 650)")
	var off := HandLights.plan_of(_holding(data, tables, "", "flashlight_on", [[1, 300, 0]]), tables)
	_check.call(off[0].is_empty() and off[1].get("kind") == "beam", "plan: a flashlight in the off hand is a beam from that hand")
	var flare := HandLights.plan_of(_holding(data, tables, "flashlight_on", "handflare_lit", [[0, 300, 0], [1, 240, 1]]), tables)
	_check.call(flare[0].get("kind") == "beam" and flare[1].get("kind") == "glow" and flare[1].get("flame") == true,
			"plan: a lit flare in the off hand is a burning glow beside the main hand's beam")
	var sig := HandLights.plan_of(_holding(data, tables, "sigflare_lit", "", [[0, 720, 1]]), tables)
	_check.call(sig[0].get("kind") == "glow" and sig[0]["flame"] and sig[0]["range"] <= LightMap.light_range(720.0),
			"plan: a lit signal flare is a glow, reaching no farther than its CDDA light")
	var off_lamp := HandLights.plan_of(_holding(data, tables, "flashlight", "", null), tables)
	_check.call(off_lamp[0].is_empty() and off_lamp[1].is_empty(), "plan: a flashlight that is off shows nothing")
	var empty := HandLights.plan_of(_holding(data, tables, "", "", [[0, 300, 0], [1, 240, 1]]), tables)
	_check.call(empty[0].is_empty() and empty[1].is_empty(), "plan: light from an empty hand shows nothing")
	_check.call(HandLights.plan_of(null, tables) == [{}, {}], "plan: no snapshot, nothing")


func _test_follow(root: Node, data: Variant, tables: IdTables) -> void:
	var hl := HandLights.new()
	root.add_child(hl)
	hl.show_plan(HandLights.plan_of(_holding(data, tables, "flashlight_on", "flashlight_on", [[0, 300, 0], [1, 300, 0]]), tables))
	_check.call(hl.shown(0) == null and hl.shown(1) == null, "follow: no hand placed yet, no beam")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(-0.3, 1.1, 0.0)), Vector3(5, 1.6, -3))
	var vm := WeaponViewmodel.new()
	cam.add_child(vm)
	var off_vm := WeaponViewmodel.new()
	off_vm.off_hand = true
	cam.add_child(off_vm)
	hl.place(Snapshot.HAND_MAIN, vm.global_transform)
	hl.place(Snapshot.HAND_OFF, off_vm.global_transform)
	var b := hl.shown(0)
	var view := -cam.global_basis.z
	_check.call(b is SpotLight3D and b.visible and b.global_position.distance_to(_ahead(vm.global_transform)) < 0.001
			and (-b.global_basis.z).dot(view) > 0.99, "follow: the beam leaves the viewmodel's hand along the view")
	var b2 := hl.shown(1)
	var side := cam.global_basis.x
	_check.call(b2 is SpotLight3D and b2.global_position.distance_to(_ahead(off_vm.global_transform)) < 0.001
			and (b.global_position - cam.global_position).dot(side) > 0.0
			and (b2.global_position - cam.global_position).dot(side) < 0.0,
			"follow: the off hand's beam leaves the other side (main right, off left)")
	_check.call(is_equal_approx((b as SpotLight3D).spot_range, LightMap.light_range(300.0)),
			"follow: the beam's range is its plan's")
	cam.rotate_y(0.8)
	hl.place(Snapshot.HAND_MAIN, vm.global_transform)
	_check.call((-hl.shown(0).global_basis.z).dot(-cam.global_basis.z) > 0.99, "follow: turning the view turns the beam")
	var body := PlayerBody.new()
	root.add_child(body)
	body.apply(_holding(data, tables, "flashlight_on", "", [[0, 300, 0]]), tables)
	body.global_transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(-4, 0, 6))
	var xf: Variant = HandLights.body_hand(body, Snapshot.HAND_MAIN, false)
	var hand_r := body.get_node_or_null("hand_r") as Node3D
	var box := hand_r.get_child(0) as Node3D if hand_r != null and hand_r.get_child_count() > 0 else null
	var ok: bool = xf is Transform3D and box != null and (xf as Transform3D).origin.distance_to(box.global_position) < 0.001
	var dir: Vector3 = -(xf as Transform3D).basis.z if xf is Transform3D else Vector3.ZERO
	var facing := -body.global_basis.z
	_check.call(ok and dir.y < -0.1 and Vector2(dir.x, dir.z).normalized().dot(Vector2(facing.x, facing.z)) > 0.99,
			"follow: other views: from the body's right hand, along its facing, a little down")
	var lefty: Variant = HandLights.body_hand(body, Snapshot.HAND_MAIN, true)
	var hand_l := body.get_node_or_null("hand_l") as Node3D
	_check.call(lefty is Transform3D and hand_l != null
			and (lefty as Transform3D).origin.distance_to((hand_l.get_child(0) as Node3D).global_position) < 0.001,
			"follow: a left-hander's main hand is the left one")
	hl.place(Snapshot.HAND_MAIN, xf)
	_check.call(hl.shown(0) != null and hl.shown(0).global_position.distance_to(_ahead(xf)) < 0.001,
			"follow: the beam from the body's hand")
	hl.place(Snapshot.HAND_MAIN, null)
	_check.call(hl.shown(0) == null and hl.shown(1) != null, "follow: a view with no hand shows no beam from it")
	hl.place(Snapshot.HAND_OFF, Transform3D(Basis(), Vector3(NAN, 0, 0)))
	_check.call(hl.shown(1) == null, "follow: a bad transform shows nothing")
	hl.place(5, Transform3D())
	hl.show_plan([])
	hl.place(Snapshot.HAND_MAIN, vm.global_transform)
	_check.call(hl.shown(0) == null, "follow: an unlit plan shows nothing even with the hand placed")
	for n: Node in [hl, cam, body]:
		n.free()


func _test_glow(root: Node, data: Variant, tables: IdTables) -> void:
	var hl := HandLights.new()
	root.add_child(hl)
	hl.show_plan(HandLights.plan_of(_holding(data, tables, "", "handflare_lit", [[1, 240, 1]]), tables))
	var at := Transform3D(Basis(), Vector3(1, 1, 1))
	hl.place(Snapshot.HAND_OFF, at)
	var g := hl.shown(1)
	_check.call(g is OmniLight3D and g.global_position.distance_to(at.origin) < 0.001 and g.light_color == HandLights.FLAME_COLOR
			and not g.shadow_enabled, "glow: a lit flare glows at the hand, flame-coloured, no shadow")
	var full: float = HandLights.plan_of(_holding(data, tables, "", "handflare_lit", [[1, 240, 1]]), tables)[1]["energy"]
	var seen := {}
	var low := INF
	var high := -INF
	for i in 30:
		hl._process(0.033)
		seen[snappedf(g.light_energy, 0.001)] = true
		low = minf(low, g.light_energy)
		high = maxf(high, g.light_energy)
	_check.call(seen.size() > 5 and low >= full * (1.0 - HandLights.FLICKER) - 0.001 and high <= full + 0.001,
			"glow: a flame flickers, within its share (%d values, %.2f..%.2f of %.2f)" % [seen.size(), low, high, full])
	hl.show_plan(HandLights.plan_of(_holding(data, tables, "", "electric_lantern_on", [[1, 15, 0]]), tables))
	var e0 := hl.shown(1).light_energy
	hl._process(0.1)
	_check.call(hl.shown(1) is OmniLight3D and is_equal_approx(hl.shown(1).light_energy, e0)
			and hl.shown(1).light_color == HandLights.GLOW_COLOR, "glow: a lantern glows steadily")
	hl.free()


func _test_budget(root: Node, data: Variant, tables: IdTables) -> void:
	var both := HandLights.plan_of(_holding(data, tables, "flashlight_on", "flashlight_on", [[0, 300, 0], [1, 300, 0]]), tables)
	var wl := WorldLighting.new()
	root.add_child(wl)
	var hl := wl.hands
	hl.show_plan(both)
	hl.place(Snapshot.HAND_MAIN, Transform3D())
	hl.place(Snapshot.HAND_OFF, Transform3D())
	wl.shadow_lamps = 4
	var shadowed := [hl.shown(0).shadow_enabled, hl.shown(1).shadow_enabled]
	_check.call(shadowed == [true, false], "budget: two beams, one casts shadows, the main hand's (%s)" % [shadowed])
	wl.shadow_lamps = 0
	_check.call(not hl.shown(0).shadow_enabled and not hl.shown(1).shadow_enabled,
			"budget: no shadow budget (VR's default), no shadowed beam")
	_check.call(WorldLighting.shadows_for(WorldLighting.SHADOW_LAMPS, WorldLighting.VR_SHADOW_LAMPS, true) == 0,
			"budget: VR's default lamp budget is 0, so beams there cast none")
	hl.show_plan(HandLights.plan_of(_holding(data, tables, "handflare_lit", "flashlight_on", [[0, 240, 1], [1, 300, 0]]), tables))
	wl.shadow_lamps = 4
	_check.call(hl.shown(0) is OmniLight3D and hl.shown(1).shadow_enabled, "budget: a glow takes no shadow, the beam gets it")
	wl.enabled = false
	_check.call(hl.shown(0) == null and hl.shown(1) == null, "budget: --no-light: no hand lights either")
	wl.enabled = true
	_check.call(hl.shown(0) != null and hl.shown(1) != null, "budget: the light pass back on, so are they")
	wl.free()
