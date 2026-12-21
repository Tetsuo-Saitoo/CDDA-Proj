extends RefCounted
## L9 VR cooking cards (VrCook), run by run_tests.gd. A stand-in for LiveSession's recipe wrapper (match_recipes,
## recipes_matched, recipe_matches; lead-ui's, not on this branch) records the queries and the test answers them.
## Snapshots are built by hand: one submap with heat squares and cookware (Snapshot's parser is world_tests').
## No XR runtime: a Node3D stands in for the head, at square (5, 5).

var _check: Callable
var _tables: IdTables
var _world: WorldView
var _head: Node3D
var _cook: VrCook
var _root: Node
var _pot := 0
var _water := 0
var _meat := 0
var _plate := 0
var _soup := 0

const SM := Vector3i(0, 0, 0)


## LiveSession's recipe wrapper: query ids count up, every answer is also kept for recipe_matches.
class Backend extends RefCounted:
	signal recipes_matched(container_uid: int, result: Dictionary)
	var calls: Array = []   # [uid, type, square, avatar_square]
	var refuse := false
	var last := {}
	var _next := 0

	func match_recipes(container: ItemRef, avatar_square := Vector3i.ZERO) -> int:
		calls.append([container.uid, container.type, container.square, avatar_square])
		if refuse:
			return 0
		_next += 1
		return _next

	func recipe_matches(uid: int) -> Dictionary:
		return last.get(uid, {})

	func answer(uid: int, id: int, matches: Array, ok := true, error := "") -> void:
		var r := {"id": id, "ok": ok, "error": error, "container": uid, "matches": matches}
		last[uid] = r
		recipes_matched.emit(uid, r)

	## Anything at all, as a broken emitter would pass it (straight to the connected callables: emit itself may
	## check the declared types).
	func send(uid: Variant, result: Variant) -> void:
		for c: Dictionary in get_signal_connection_list("recipes_matched"):
			(c["callable"] as Callable).call(uid, result)


## With LiveSession's cook_item: records what it took ([uid, type, pos, recipe, batch, tag]); `refuse_cook`: says no.
class Cooker extends Backend:
	var cooked: Array = []
	var tries := 0
	var refuse_cook := false

	func cook_item(uid: float, type: float, pos: Vector3i, recipe: String, batch := 1, tag := 0) -> bool:
		tries += 1
		if refuse_cook:
			return false
		cooked.append([uid, type, pos, recipe, batch, tag])
		return true


## LiveSession's light_fire / extinguish_fire: records [op, pos, player, uid, type]; `refuse_fire`: says no.
class Firer extends RefCounted:
	var fires: Array = []
	var refuse_fire := false
	var game := true    # LiveSession.sim(): null without a game
	var queued := 0     # LiveSession.queued_actions()

	func sim() -> Variant:
		return self if game else null

	func queued_actions() -> int:
		return queued

	func light_fire(pos: Vector3i, player: Vector3i, uid := -1.0, type := -1.0, _tag := 0) -> bool:
		if refuse_fire:
			return false
		fires.append(["light", pos, player, uid, type])
		return true

	func extinguish_fire(pos: Vector3i, player: Vector3i, _tag := 0) -> bool:
		if refuse_fire:
			return false
		fires.append(["extinguish", pos, player, -1.0, -1.0])
		return true


## LiveSession's cook and fire ops with its events_arrived (the bridge's events): records each op's tag.
class Live extends Cooker:
	signal events_arrived(events: Array)
	var fire_tags: Array = []
	var queue_full := false   # the bridge's queue full: light_fire refuses, queued_actions says so

	func queued_actions() -> int:
		return VrResults.QUEUE_MAX if queue_full else 0

	func light_fire(_pos: Vector3i, _player: Vector3i, _uid := -1.0, _type := -1.0, tag := 0) -> bool:
		if queue_full:
			return false
		fire_tags.append(tag)
		return true

	func extinguish_fire(_pos: Vector3i, _player: Vector3i, tag := 0) -> bool:
		fire_tags.append(tag)
		return true


## Only recipe_matches (no signal): VrCook polls it.
class Polled extends RefCounted:
	var calls := 0
	var last := {}

	func match_recipes(_container: ItemRef, _avatar_square := Vector3i.ZERO) -> int:
		calls += 1
		return 40 + calls

	func recipe_matches(uid: int) -> Dictionary:
		return last.get(uid, {})


func run(root: Node, check: Callable, tables: IdTables) -> void:
	_check = check
	_tables = tables
	_root = root
	print("vr cook (L9)")
	_pot = tables.index_of("itype", "pot")
	_water = tables.index_of("itype", "water_clean")
	_meat = tables.index_of("itype", "meat")
	_plate = tables.index_of("itype", "hotplate")
	_soup = tables.index_of("itype", "soup_meat")
	_check.call(_pot > 0 and _water > 0 and _meat > 0 and _plate > 0 and _soup > 0, "vr cook: mock itypes found")
	_world = WorldView.new()
	_world.tables = tables
	_head = Node3D.new()
	_head.position = Vector3(5.5, 1.6, 5.5)
	root.add_child(_head)
	_test_ops()
	_test_texts()
	_test_cards()
	_test_queries()
	_test_limits()
	_test_hostile()
	_test_polled()
	_test_cook()
	_test_resume()
	_test_fire()
	_test_results()
	_test_cook_answer()
	_test_refused_lines()
	_test_rig()
	_test_rig_answers()
	_test_flat()
	_test_flat_grab()
	if is_instance_valid(_cook):
		_cook.free()
	_head.free()
	_world.free()


# --- helpers ---

func _new_cook(backend: Object) -> VrCook:
	if is_instance_valid(_cook):
		_cook.free()
	_cook = VrCook.new()
	_cook.world = _world
	_cook.head = _head
	_cook.backend = backend
	_root.add_child(_cook)
	return _cook


static func _at(x: int, y: int) -> int:
	return y * 12 + x


func _heat(x: int, y: int, lit := true, source := 1, tool := -1, fire := 0, charges := 120) -> Array:
	return [_at(x, y), source, _plate if tool < 0 else tool, fire, charges if lit else 0, 1 if lit else 0]


func _pot_at(x: int, y: int, uid: int, contents: Array = [], progress := 0, result := 0, recipe := "") -> Snapshot.Cookware:
	var c := Snapshot.Cookware.new()
	c.tile = _at(x, y)
	c.uid = uid
	c.type = _pot
	c.contents = PackedInt64Array(contents)
	c.craft_progress = progress
	c.craft_result = result
	c.craft_recipe = recipe
	return c


func _snap(heat: Array, pots: Array, player := Vector3i(5, 5, 0)) -> Snapshot:
	var s := Snapshot.new()
	s.player_pos = player
	var sm := Snapshot.Submap.new()
	sm.pos = SM
	var h := PackedInt32Array()
	for e: Array in heat:
		h.append_array(PackedInt32Array(e))
	sm.heat = h
	sm.cookware = pots
	s.submaps[SM] = sm
	return s


## Shows `snap` and looks once.
func _look(snap: Snapshot) -> void:
	_world.snapshot = snap
	_cook.refresh()


func _lines(uid: int) -> PackedStringArray:
	var c: VrCook.Card = _cook.cards.get(uid)
	return c.text.split("\n") if c != null else PackedStringArray()


func _m(nm: String, secs: Variant, can: bool, missing := PackedStringArray()) -> Dictionary:
	return {"recipe": nm.to_snake_case(), "result": "x", "name": nm, "batch_max": 1, "time_s": secs, "known": true,
			"skills_ok": true, "tools_ok": can, "can_start": can, "missing": missing}


func _water_in() -> Array:
	return [901, _water, 250]


# --- tests ---

## The bridge's L9 ops through LiveSession (lead-ui's OK): cook (also going on with a paused craft), light (with a
## firestarter or CDDA's pick), extinguish, and pour from a pot; bad handles, squares, recipes, batches and tags send
## nothing.
func _test_ops() -> void:
	var me := Vector3i(5, 5, 0)
	var ls := LiveSession.new()
	var off := ls.cook_item(7.0, 3.0, me, "soup")
	var sim := OpSim.new()
	ls._sim = sim
	var e := me + Vector3i(1, 0, 0)
	var ok: Array = [ls.cook_item(7.0, 3.0, e, "soup_veggy", 2), ls.cook_item(7.0, 3.0, e, "soup_veggy", 1, 9),
			ls.light_fire(e, me), ls.light_fire(e, me, 11.0, 5.0, 12), ls.extinguish_fire(me, me), ls.extinguish_fire(e, me, 13),
			ls.pour_item(7.0, 3.0, me), ls.pour_into(7.0, 3.0, 8.0, 4.0, 0)]
	_check.call(not off and not ok.has(false) and sim.sent == [
			{"op": "cook", "item": 7, "type": 3, "pos": e, "recipe": "soup_veggy", "batch": 2},
			{"op": "cook", "item": 7, "type": 3, "pos": e, "recipe": "soup_veggy", "batch": 1, "tag": 9},
			{"op": "light", "pos": e}, {"op": "light", "pos": e, "item": 11, "type": 5, "tag": 12},
			{"op": "extinguish", "pos": me}, {"op": "extinguish", "pos": e, "tag": 13},
			{"op": "pour", "item": 7, "type": 3, "pos": me},
			{"op": "pour", "item": 7, "type": 3, "container": 8, "container_type": 4, "pocket": 0}],
			"vr cook: LiveSession sends cook, light, extinguish and pour as the bridge takes them (%s)" % [sim.sent])
	var far := me + Vector3i(2, 0, 0)
	var bad: Array = [ls.cook_item(7.5, 3.0, e, "soup"), ls.cook_item(NAN, 3.0, e, "soup"), ls.cook_item(7.0, 0.0, e, "soup"),
			ls.cook_item(7.0, 3.0, e, ""), ls.cook_item(7.0, 3.0, e, "soup veggy"), ls.cook_item(7.0, 3.0, e, "soup\"x"),
			ls.cook_item(7.0, 3.0, e, "soup\\x"), ls.cook_item(7.0, 3.0, e, "sopa_\u00f1"), ls.cook_item(7.0, 3.0, e, "x".repeat(129)),
			ls.cook_item(7.0, 3.0, e, "soup\n"), ls.cook_item(7.0, 3.0, e, "soup", 0), ls.cook_item(7.0, 3.0, e, "soup", 21),
			ls.cook_item(7.0, 3.0, e, "soup", 1, -1), ls.cook_item(7.0, 3.0, e, "soup", 1, LiveSession.MAX_ITEM_TAG + 1),
			ls.cook_item(7.0, 3.0, Vector3i(1 << 30, 0, 0), "soup"),
			ls.light_fire(me, me), ls.light_fire(far, me), ls.light_fire(e + Vector3i(0, 0, 1), me), ls.light_fire(e, me, 11.0),
			ls.light_fire(e, me, -1.0, 5.0), ls.light_fire(e, me, 0.0, 5.0), ls.light_fire(e, me, 11.0, 5.0, -2),
			ls.extinguish_fire(far, me), ls.extinguish_fire(me + Vector3i(0, 0, 1), me), ls.extinguish_fire(e, me, -1),
			ls.pour_item(0.0, 3.0, me), ls.pour_item(7.0, INF, me), ls.pour_into(7.0, 3.0, 7.0, 3.0),
			ls.pour_into(7.0, 3.0, 8.5, 4.0), ls.pour_into(7.0, 3.0, 8.0, 4.0, -2), ls.pour_into(7.0, 3.0, 8.0, 4.0, 256)]
	_check.call(not bad.has(true) and sim.sent.size() == 8,
			"vr cook: bad handles, squares, recipe ids, batches, tags and pockets send nothing (%s)" % [bad])
	ls._sim = null
	ls.free()


## A stand-in for CddaSim's queue_item_action: records what it is given.
class OpSim extends RefCounted:
	var sent: Array = []

	func queue_item_action(d: Dictionary) -> bool:
		sent.append(d.duplicate())
		return true


func _test_texts() -> void:
	_check.call(VrCook.heat_text({"source": 1, "tool": _plate, "fire": 0, "charges": 120, "lit": true}, _tables)
			== "hotplate: lit (120 charges)" and VrCook.heat_text({"source": 0, "tool": 0, "fire": 2, "charges": 0, "lit": true}, _tables)
			== "fire: lit (fire 2/3)" and VrCook.heat_text({"source": 2, "tool": 0, "fire": 0, "charges": 0, "lit": false}, null)
			== "vehicle: not lit" and VrCook.heat_text({}, _tables) == "no heat",
			"vr cook: heat lines: tool name or source, lit / not lit, fire level and charges")
	var odd := VrCook.heat_text({"source": "x", "tool": -5, "fire": 1e30, "charges": NAN, "lit": "yes"}, _tables)
	_check.call(odd == "heat: not lit (fire 3/3)", "vr cook: odd heat values clamped, a non-bool lit is not lit (%s)" % odd)
	var three := PackedInt64Array([901, _water, 250, 902, _meat, 1, 903, _meat, 1])
	_check.call(VrCook.contents_text(PackedInt64Array(), _tables) == "empty"
			and VrCook.contents_text(three, _tables) == "in it: clean water (250), chunk of meat +1 more"
			and VrCook.contents_text(three, null) == "3 items"
			and VrCook.contents_text(PackedInt64Array([5, 999999, 1]), _tables) == "in it: something",
			"vr cook: contents: first names from the id tables, +N more; a count without tables; unknown types")
	_check.call(VrCook.time_text(30) == "30 s" and VrCook.time_text(720) == "12 min" and VrCook.time_text(3900) == "1 h 5 min"
			and VrCook.time_text(7200) == "2 h" and VrCook.time_text(-5) == "0 s", "vr cook: times in s / min / h")
	_check.call(VrCook.match_line(VrCook.clean_match(_m("Soup", 720, true))) == "+ Soup — 12 min"
			and VrCook.match_line(VrCook.clean_match(_m("Stew", 60, false, PackedStringArray(["boiling 1", "fire"]))))
			== "- Stew — needs boiling 1"
			and VrCook.match_line(VrCook.clean_match(_m("Tea", 60, false))) == "- Tea (can't start)",
			"vr cook: match lines: + for can start with the time, - with the first missing thing")


func _test_cards() -> void:
	_new_cook(null)
	var heat := [_heat(6, 5), _heat(8, 5), _heat(4, 5)]   # (4, 5): heat, no pot
	var pots := [_pot_at(6, 5, 100, _water_in()), _pot_at(8, 5, 101, _water_in()), _pot_at(5, 6, 102, _water_in())]
	_look(_snap(heat, pots))   # 102 lies where nothing heats (Snapshot refuses that; here it is forced in)
	var c: VrCook.Card = _cook.cards.get(100)
	_check.call(_cook.cards.keys() == [100] and c != null and c.visible
			and c.position.is_equal_approx(Vector3(6.5, VrCook.FALLBACK_Y + VrCook.CARD_UP, 5.5)),
			"vr cook: a card over the pot on a lit heat square near the head, not for a far one or one off the heat")
	_check.call(_lines(100) == PackedStringArray(["hotplate: lit (120 charges)", "in it: clean water (250)"])
			and c.label.text == c.text and c.steam.emitting and not c.back.visible,
			"vr cook: no backend: heat and contents only; a lit pot with something in it steams")
	var drawn := _cook.redraws
	_cook.refresh()
	_cook.refresh()
	_check.call(_cook.redraws == drawn, "vr cook: nothing changed, nothing redrawn")
	_look(_snap([_heat(6, 5, false)], [_pot_at(6, 5, 100, _water_in())]))
	_check.call(_lines(100)[0] == "hotplate: not lit" and not c.steam.emitting and _cook.redraws == drawn + 1,
			"vr cook: not lit: said, no steam, one redraw")
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, [])]))
	_check.call(_lines(100)[1] == "empty" and not c.steam.emitting, "vr cook: an empty pot: 'empty', no steam")
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, [902, _meat, 1], 450, _soup, "soup_meat")]))
	_check.call(_lines(100).size() == 3 and _lines(100)[2] == "making meat soup 45%" and c.back.visible and c.fill.visible
			and is_equal_approx(c.fill.scale.x, 0.45) and is_equal_approx(c.progress, 0.45),
			"vr cook: a craft in progress: the result's name, its share and a bar")
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, [902, _meat, 1], 10, 0, "soup_meat")]))
	_check.call(_lines(100)[2] == "making soup meat 1%" and is_equal_approx(c.fill.scale.x, 0.01),
			"vr cook: no result type: the recipe id; the bar follows")
	# Six pots around the head: the four nearest (1.41 m) get cards, the corners (1.73 m) don't.
	var six_heat := []
	var six := []
	var uid := 200
	for xy: Vector2i in [Vector2i(6, 6), Vector2i(6, 5), Vector2i(4, 5), Vector2i(4, 4), Vector2i(5, 6), Vector2i(5, 4)]:
		six_heat.append(_heat(xy.x, xy.y))
		six.append(_pot_at(xy.x, xy.y, uid, _water_in()))
		uid += 1
	_look(_snap(six_heat, six))
	var keys: Array = _cook.cards.keys()
	keys.sort()
	_check.call(keys == [201, 202, 204, 205] and _cook.get_child_count() <= VrCook.MAX_CARDS,
			"vr cook: at most 4 cards, the nearest; card nodes are reused (%s, %d nodes)" % [keys, _cook.get_child_count()])
	_head.position = Vector3(30.5, 1.6, 30.5)
	_cook.refresh()
	_check.call(_cook.cards.is_empty() and _cook.get_children().all(func(n: Node) -> bool: return not (n as Node3D).visible),
			"vr cook: the head walks away: cards hidden")
	_head.position = Vector3(5.5, 1.6, 5.5)
	_world.snapshot = null
	_cook.refresh()
	_check.call(_cook.cards.is_empty(), "vr cook: no snapshot: no cards")
	# Turned to the head: the label's front (+Z) points at it, level.
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, _water_in())]))
	_cook.face()
	var z := (_cook.cards[100] as VrCook.Card).basis.z
	_check.call(z.is_equal_approx(Vector3(-1, 0, 0)), "vr cook: the card faces the head (%s)" % z)


func _test_queries() -> void:
	var b := Backend.new()
	_new_cook(b)
	var heat := [_heat(6, 5), _heat(8, 5)]
	_look(_snap(heat, [_pot_at(6, 5, 100, _water_in()), _pot_at(8, 5, 101, _water_in())]))
	_check.call(b.calls.size() == 1 and b.calls[0] == [100, _pot, Vector3i(6, 5, 0), Vector3i.ZERO]
			and _lines(100).size() == 3 and _lines(100)[2] == "checking recipes...",
			"vr cook: the near pot is asked once with its uid, type and square (not the far one): 'checking recipes...'")
	_cook.refresh()
	_check.call(b.calls.size() == 1 and _cook.pending_count() == 1, "vr cook: one query in flight per pot")
	b.answer(100, 1, [_m("Soup", 720, true), _m("Stew", 3900, false, PackedStringArray(["boiling 1"])), _m("Tea", 30, true),
			_m("Broth", 60, true)])
	_cook.refresh()
	_check.call(_lines(100).slice(2) == PackedStringArray(["+ Soup — 12 min", "- Stew — needs boiling 1", "+ Tea — 30 s",
			"+1 more"]) and _cook.pending_count() == 0,
			"vr cook: up to 3 matches with the can-start mark or the first missing thing, +N more")
	_cook.refresh()
	_cook.update(1.0)
	_check.call(b.calls.size() == 1, "vr cook: answered: not asked again for the same contents and heat")
	var two := _water_in() + [902, _meat, 1]
	_look(_snap(heat, [_pot_at(6, 5, 100, two)]))
	_check.call(b.calls.size() == 2 and _lines(100)[2] == "checking recipes...", "vr cook: new contents: asked again")
	var three := two + [903, _meat, 1]
	_look(_snap(heat, [_pot_at(6, 5, 100, three)]))
	_check.call(b.calls.size() == 2, "vr cook: contents changed with a query in flight: no second query for that pot")
	b.answer(100, 2, [_m("Old", 60, true)])
	_check.call(_cook.pending_count() == 0, "vr cook: the answer for the old contents ends that query")
	_cook.refresh()
	_check.call(b.calls.size() == 3 and not "\n".join(_lines(100)).contains("Old") and _lines(100)[2] == "checking recipes...",
			"vr cook: ... but is dropped, and the pot is asked again")
	b.answer(100, 2, [_m("Older", 60, true)])
	b.answer(555, 3, [_m("Elsewhere", 60, true)])
	_cook.refresh()
	_check.call(_cook.pending_count() == 1 and _lines(100)[2] == "checking recipes...",
			"vr cook: answers for an older query or another pot are ignored")
	b.answer(100, 3, [_m("Meat soup", 1500, true)])
	_cook.refresh()
	_check.call(_lines(100)[2] == "+ Meat soup — 25 min", "vr cook: the answer for these contents shows")
	_look(_snap([_heat(6, 5, false)], [_pot_at(6, 5, 100, three)]))
	_check.call(b.calls.size() == 4, "vr cook: the heat went out: asked again")
	b.answer(100, 4, [])
	_cook.refresh()
	_check.call(_lines(100).slice(2) == PackedStringArray(["nothing to cook from this"]),
			"vr cook: no match on a cold heat: 'nothing to cook from this'")
	_look(_snap(heat, [_pot_at(6, 5, 100, three)]))
	b.answer(100, 5, [])
	_cook.refresh()
	_check.call(_lines(100).slice(2) == PackedStringArray(["nothing to cook from this", "it only warms up"]),
			"vr cook: no match on a lit heat: it only warms up")
	_look(_snap(heat, [_pot_at(6, 5, 100, _water_in())]))
	b.answer(100, 6, [], false, "out of reach")
	_cook.refresh()
	_check.call(_lines(100)[2] == "too far from you to check" and b.calls.size() == 6, "vr cook: a refusal says why")
	_cook.update(VrCook.ERROR_RETRY_S + 0.1)
	_check.call(b.calls.size() == 7, "vr cook: ... and is asked again a while later")
	b.answer(100, 7, [_m("Boiled water", 600, true)])
	_cook.refresh()
	_look(_snap(heat, [_pot_at(6, 5, 100, [902, _meat, 1], 300, _soup)]))
	_check.call(b.calls.size() == 7 and _lines(100)[2] == "making meat soup 30%", "vr cook: a craft in progress: not asked")
	_look(_snap(heat, [_pot_at(6, 5, 100, [])]))
	_check.call(b.calls.size() == 7 and _lines(100).size() == 2, "vr cook: an empty pot: not asked")
	_look(_snap(heat, [_pot_at(6, 5, 100, three + [904, _water, 5])], Vector3i(20, 20, 0)))
	_check.call(b.calls.size() == 7 and _lines(100)[2] == "(out of your reach)",
			"vr cook: a pot out of the player's crafting reach (the ghost is near it): not asked")


## Four queries in flight at most; refused queries wait; unanswered ones are given up after the timeout.
func _test_limits() -> void:
	var b := Backend.new()
	_new_cook(b)
	var heat := []
	var pots := []
	for i in 8:   # two rows of four, 3 m apart: x 4..7, y 3 and 6 ... the head picks one row
		var xy := Vector2i(4 + i % 4, 3 if i < 4 else 9)
		heat.append(_heat(xy.x, xy.y))
		pots.append(_pot_at(xy.x, xy.y, 300 + i, _water_in()))
	var snap := _snap(heat, pots)
	_head.position = Vector3(5.5, 1.6, 2.5)
	_look(snap)
	_check.call(b.calls.size() == 4 and _cook.pending_count() == 4, "vr cook: four pots near: four queries")
	_head.position = Vector3(5.5, 1.6, 9.5)
	_cook.refresh()
	_check.call(_cook.cards.size() == 4 and b.calls.size() == 4 and _lines(304)[2] == "checking recipes...",
			"vr cook: four in flight: the next pots wait")
	_cook.update(VrCook.QUERY_TIMEOUT_S + 1.0)
	_check.call(b.calls.size() == 8 and _cook.pending_count() == 4, "vr cook: unanswered queries are given up after the timeout")
	b.answer(300, 1, [_m("Late", 60, true)])
	_check.call(_cook.pending_count() == 4, "vr cook: a late answer for a given-up query is ignored")
	_head.position = Vector3(5.5, 1.6, 5.5)
	var b2 := Backend.new()
	b2.refuse = true
	_new_cook(b2)
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, _water_in())]))
	_cook.refresh()
	_check.call(b2.calls.size() == 1 and _cook.pending_count() == 0 and _cook.queries_sent == 0,
			"vr cook: a refused query (0) isn't counted and isn't retried at once")
	b2.refuse = false
	_cook.update(VrCook.RETRY_S + 0.1)
	_check.call(b2.calls.size() == 2 and _cook.pending_count() == 1, "vr cook: ... it is retried a moment later")


func _test_hostile() -> void:
	var b := Backend.new()
	_new_cook(b)
	var heat := [_heat(6, 5)]
	_look(_snap(heat, [_pot_at(6, 5, 100, _water_in())]))
	print("        (the next WARNING lines are on purpose)")
	b.send("100", {"id": 1, "ok": true, "container": 100, "matches": [_m("Wrong uid type", 60, true)]})
	b.send(100.0, {"id": 1, "ok": true, "container": 100, "matches": []})
	b.send(100, {"id": "1", "ok": true, "container": 100, "matches": []})
	b.send(100, {"id": 1, "ok": true, "container": 101, "matches": []})
	_check.call(_cook.pending_count() == 1, "vr cook: answers with a bad uid, id or container are ignored")
	var many := []
	for i in 1000:
		many.append(_m("Soup\n[b]%d[/b] " % i + "x".repeat(500), 60.0 * i, i % 2 == 0, PackedStringArray(["fire ".repeat(100)])))
	var bad := [5, "x", null, {"name": 7}, {"name": "", "recipe": ""}, {"name": "Odd", "time_s": "abc", "can_start": "yes",
			"missing": "boiling"}, {"name": "Inf", "time_s": INF}, {"name": "Big", "time_s": 1e300, "missing": [1, {}, "pan"]}]
	b.send(100, {"id": 1.0, "ok": true, "container": 100.0, "matches": bad + many})
	_cook.refresh()
	var lines := _lines(100)
	_check.call(lines.size() == 2 + VrCook.MAX_MATCHES + 1 and lines[2] == "- Odd (can't start)" and lines[3] == "- Inf (can't start)"
			and lines[4] == "- Big — needs pan" and lines[5] == "+%d more" % (VrCook.MAX_SCAN - 5 - 3),
			"vr cook: a huge answer with bad entries: bad ones skipped, 3 shown, the rest counted up to the scan cap %s" % lines)
	var r := VrCook.clean_result({"ok": true, "matches": many})
	_check.call(r["matches"].size() == VrCook.MAX_MATCHES and r["more"] == VrCook.MAX_SCAN - VrCook.MAX_MATCHES
			and r["matches"].all(_bounded), "vr cook: names and missing texts cleaned and capped, times clamped")
	var shown := _look_lines([_m("Soup\n" + "y".repeat(300), 1e12, true, PackedStringArray(["z".repeat(300)]))], b, 2)
	_check.call(shown.size() == 3 and shown[2].length() <= VrCook.LINE_MAX, "vr cook: a long line is cut (%s)" % shown[2])
	_check.call(VrCook.clean_result(null)["ok"] == false and VrCook.clean_result({"ok": "true"})["ok"] == false
			and VrCook.clean_result({"ok": true, "matches": "all"})["matches"].is_empty()
			and VrCook.clean_result({"ok": false, "error": "x".repeat(5000)})["error"].length() <= VrCook.ERROR_MAX,
			"vr cook: odd answers: not ok, no matches, error capped")
	b.answer(100, 2, [_m("asked and answered already", 60, true)])
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, [906, _meat, 3])]))
	_check.call(b.calls.size() == 3 and _cook.pending_count() == 1, "vr cook: new contents, query 3")
	b.send(100, [1, 2, 3])   # a list, not an answer
	_check.call(_cook.pending_count() == 0, "vr cook: an answer that isn't a dictionary ends the query (with a warning)")
	_cook.refresh()
	_check.call(b.calls.size() == 3, "vr cook: ... and the pot is asked again after a moment, not at once")


func _bounded(m: Dictionary) -> bool:
	var nm: String = m["name"]
	var miss: String = m["missing"]
	return nm.length() <= VrCook.NAME_MAX and not nm.contains("\n") and miss.length() <= VrCook.MISSING_MAX \
			and m["time_s"] >= 0 and m["time_s"] <= VrCook.MAX_TIME_S


## Sends contents nobody asked about yet, answers query `id` with `matches`, returns the card's lines.
func _look_lines(matches: Array, b: Backend, id: int) -> PackedStringArray:
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, [905, _meat, id])]))
	b.answer(100, id, matches)
	_cook.refresh()
	return _lines(100)


func _test_polled() -> void:
	var p := Polled.new()
	_new_cook(p)
	p.last[100] = {"id": 7, "ok": true, "container": 100, "matches": [_m("Stale", 60, true)]}
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, _water_in())]))
	_cook.refresh()
	_check.call(p.calls == 1 and _lines(100)[2] == "checking recipes...",
			"vr cook: no signal: recipe_matches is polled, an older result (another id) ignored")
	p.last[100] = {"id": 41, "ok": true, "container": 100, "matches": [_m("Soup", 600, true)]}
	_cook.refresh()
	_check.call(p.calls == 1 and _lines(100)[2] == "+ Soup — 10 min", "vr cook: ... the answer to its query shows")
	_new_cook(RefCounted.new())
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, _water_in())]))
	_check.call(_lines(100).size() == 2 and not _cook.can_ask(), "vr cook: a backend without match_recipes: heat and contents only")


## Pot 100 on a lit heat at (6, 5) with `contents`, asked and answered with `matches`.
func _answered(b: Backend, contents: Array, matches: Array) -> void:
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, contents)]))
	b.answer(100, b._next, matches)
	_cook.refresh()


## Where line `k` (0 = the top) of card `c` is, in the world.
func _line_pt(c: VrCook.Card, k: int) -> Vector3:
	var lh := ThemeDB.fallback_font.get_height(VrCook.FONT) * VrCook.PIXEL
	var n := c.text.split("\n").size()
	return c.global_transform * Vector3(0.0, c.label.position.y + (n - 1 - k + 0.5) * lh, 0.0)


## L9 cooking through cook_item: the one recipe CDDA would start now starts by itself, once; what it leaves doesn't
## start another; of several the hand on a "+" line picks one; a refused send goes again; bad recipe ids never go.
func _test_cook() -> void:
	var b := Cooker.new()
	_new_cook(b)
	_answered(b, _water_in(), [_m("Soup", 720, true), _m("Stew", 3900, false, PackedStringArray(["boiling 1"]))])
	_cook.refresh()
	_check.call(b.cooked == [[100.0, float(_pot), Vector3i(6, 5, 0), "soup", 1, 0]] and _lines(100)[2] == "starting Soup...",
			"vr cook: the one recipe CDDA would start now starts by itself, once: 'starting Soup...' (%s)" % [b.cooked])
	_cook.update(VrCook.STARTING_S + 0.1)
	_check.call(b.cooked.size() == 1 and _lines(100).slice(2) == PackedStringArray(["+ Soup — 12 min",
			"- Stew — needs boiling 1", VrCook.PICK_HINT]),
			"vr cook: ... a while later its lines are back with the hint (CDDA may have said no), nothing sent again")
	_answered(b, [906, _soup, 1], [_m("Broth", 60, true)])
	_check.call(b.cooked.size() == 1 and _lines(100).slice(2) == PackedStringArray(["+ Broth — 1 min", VrCook.PICK_HINT]),
			"vr cook: what that craft left doesn't start another by itself")
	_answered(b, _water_in() + [902, _meat, 1], [_m("Soup", 720, true), _m("Stew", 60, false), _m("Tea", 30, true)])
	var c: VrCook.Card = _cook.cards[100]
	_cook.face()
	var many := b.cooked.size() == 1 and c.matches.size() == 3
	var top := _cook.press_at(_line_pt(c, 0))
	var stew := _cook.press_at(_line_pt(c, 3))
	var beside := _cook.press_at(_line_pt(c, 4) + c.global_transform.basis.x * 0.4)
	var behind := _cook.press_at(_line_pt(c, 4) + c.global_transform.basis.z * 0.2)
	var tea := _cook.press_at(_line_pt(c, 4))
	_cook.refresh()
	_check.call(many and not top and not stew and not beside and not behind and tea and b.cooked.size() == 2
			and b.cooked[1][3] == "tea" and _lines(100)[2] == "starting Tea..." and c.matches.is_empty(),
			"vr cook: several: none by itself; the hand on the '+ Tea' line starts tea, on the heat or a '-' line, beside or behind the text nothing (%s %s %s %s %s)"
			% [top, stew, beside, behind, tea])
	_new_cook(b)
	b.refuse_cook = true
	_answered(b, _water_in(), [_m("Soup", 720, true)])
	var tried := b.tries
	_cook.refresh()
	b.refuse_cook = false
	_cook.refresh()
	_check.call(b.tries == tried + 2 and b.cooked.size() == 3 and _cook.cooks_sent == 1,
			"vr cook: a send the backend refused goes again on the next look")
	_new_cook(b)
	var bad := _m("Soup", 720, true)
	bad["recipe"] = "soup\" x"
	_answered(b, _water_in(), [bad])
	var pressed := _cook.press_at(_line_pt(_cook.cards[100], 2))
	_check.call(b.cooked.size() == 3 and not pressed and _lines(100).slice(2) == PackedStringArray(["+ Soup — 12 min"]),
			"vr cook: a recipe id LiveSession wouldn't take is shown but never sent (no hint)")
	_new_cook(b)
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, _water_in())], Vector3i(20, 20, 0)))
	_check.call(b.cooked.size() == 3, "vr cook: out of the player's reach: nothing")


## A paused craft goes on when its heat is lit under it or the pot is put back from the hands, once; not when the
## player walks up to it, nor with a recipe id LiveSession wouldn't take.
func _test_resume() -> void:
	var b := Cooker.new()
	_new_cook(b)
	var craft := [902, _meat, 1]
	_look(_snap([_heat(6, 5, false)], [_pot_at(6, 5, 100, craft, 450, _soup, "soup_meat")]))
	var cold := b.cooked.is_empty()
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, craft, 450, _soup, "soup_meat")]))
	_cook.refresh()
	_check.call(cold and b.cooked.size() == 1 and b.cooked[0][3] == "soup_meat" and b.calls.is_empty(),
			"vr cook: its heat lit under a paused craft: it goes on, once (%s)" % [b.cooked])
	_new_cook(b)
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, craft, 450, _soup, "soup_meat")]))
	var walked := b.cooked.size() == 1
	var held := _snap([_heat(6, 5)], [])
	held.carried = PackedInt64Array([100, _pot, 0, 0, 0])
	_look(held)
	var holding := b.cooked.size() == 1
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, craft, 450, _soup, "soup_meat")]))
	_check.call(walked and holding and b.cooked.size() == 2 and b.cooked[1][3] == "soup_meat",
			"vr cook: walking up to a paused craft: nothing; putting its pot back from the hands: it goes on")
	_new_cook(b)
	_look(_snap([_heat(6, 5, false)], [_pot_at(6, 5, 100, craft, 450, _soup, "soup meat")]))
	_look(_snap([_heat(6, 5)], [_pot_at(6, 5, 100, craft, 450, _soup, "soup meat")]))
	_check.call(b.cooked.size() == 2, "vr cook: a paused craft whose recipe id LiveSession wouldn't take: nothing sent")


## Square `sq`'s middle, `up` metres over its floor (where a hand would be).
func _over(sq: Vector3i, up := 0.5) -> Vector3:
	return _world.coords.ms_center_to_world(sq) + Vector3(0.0, up, 0.0)


## Lighting and putting out fires by hand (VrFire): a hand low over a fire square next to the player; an unlit one
## lights (the carried item held, else CDDA's pick), a burning one goes out (also the player's own square), the fuel
## lying on a plain square lights only with a carried item held; vehicles, far squares, high hands, other levels and
## a backend without the ops do nothing; one op a square per PRESS_S; the line by the hand says which.
func _test_fire() -> void:
	var f := VrFire.new()
	f.world = _world
	_root.add_child(f)
	var me := Vector3i(5, 5, 0)
	var e := Vector3i(6, 5, 0)
	var s := _snap([_heat(6, 5, false, 1, -1, 0, 0), _heat(5, 5, true, 0, 0, 2, 0), _heat(4, 5, true, 1, -1, 3),
			_heat(5, 6, true, 2, -1, 0), _heat(7, 5, true, 0, 0, 2, 0)], [], me)
	s.submaps[SM].handles = PackedInt64Array([_at(5, 4), 950, _meat, -1, -1])
	_world.snapshot = s
	f.backend = RefCounted.new()
	var none := f.target_at(_over(e), null).is_empty()
	var b := Firer.new()
	f.backend = b
	var lighter := ItemRef.on_square(960, _plate, me)
	lighter.carried = true
	var lying := ItemRef.on_square(961, _plate, e)
	var t := f.target_at(_over(e), null)
	_check.call(none and t.get("op") == VrFire.LIGHT and t["pos"] == e and t["item"] == null
			and t["text"] == "trigger: light the fire" and f.target_at(_over(e), lying)["item"] == null
			and f.target_at(_over(e), lighter)["item"] == lighter
			and f.target_at(_over(e), lighter)["text"] == "trigger: light it with hotplate",
			"vr fire: an unlit fire square next to you: the trigger lights it, with the carried item held, else CDDA's pick")
	_check.call(f.target_at(_over(Vector3i(4, 5, 0)), null).get("op") == VrFire.EXTINGUISH
			and f.target_at(_over(me), null).get("op") == VrFire.EXTINGUISH
			and f.target_at(_over(Vector3i(7, 5, 0)), null).is_empty(),
			"vr fire: a burning one next to you or under you: the trigger puts it out; two squares off: nothing")
	_check.call(f.target_at(_over(Vector3i(5, 6, 0)), null).is_empty() and f.target_at(_over(e, 1.5), null).is_empty()
			and f.target_at(_over(e, -0.5), null).is_empty() and f.target_at(_over(e) + Vector3(0, 3.0, 0), null).is_empty()
			and f.target_at(Vector3.INF, null).is_empty(),
			"vr fire: a vehicle's heat, a hand too high or under the floor, another level: nothing")
	var pile := Vector3i(5, 4, 0)
	_check.call(f.target_at(_over(pile), null).is_empty() and f.target_at(_over(pile), lying).is_empty()
			and f.target_at(_over(pile), lighter).get("op") == VrFire.LIGHT
			and f.target_at(_over(Vector3i(6, 6, 0)), lighter).is_empty(),
			"vr fire: fuel lying on a plain square lights only with a carried item held; an empty square: nothing")
	var r1 := f.press(_over(e), lighter)
	var r2 := f.press(_over(e), null)
	var r3 := f.press(_over(Vector3i(4, 5, 0)), null)
	var r4 := f.press(_over(Vector3i(7, 5, 0)), null)
	f.update(VrFire.PRESS_S + 0.1, [], [])
	var r5 := f.press(_over(e), null)
	_check.call([r1, r2, r3, r4, r5] == [VrFire.LIGHT, "wait", VrFire.EXTINGUISH, "", VrFire.LIGHT] and b.fires == [
			["light", e, me, 960.0, float(_plate)], ["extinguish", Vector3i(4, 5, 0), me, -1.0, -1.0],
			["light", e, me, -1.0, -1.0]] and f.sent == 3,
			"vr fire: presses send light / extinguish with the square and the player, one a square per second (%s %s)"
			% [[r1, r2, r3, r4, r5], b.fires])
	b.refuse_fire = true
	_check.call(f.press(_over(Vector3i(4, 5, 0)), null) == "refused" and f.sent == 3, "vr fire: the backend says no: 'refused'")
	var whys: Array = [f.why]
	b.queued = VrResults.QUEUE_MAX
	f.press(_over(Vector3i(4, 5, 0)), null)
	whys.append(f.why)
	b.game = false
	f.press(_over(Vector3i(4, 5, 0)), null)
	whys.append(f.why)
	b.game = true
	b.queued = 0
	f.press(_over(pile), lighter)
	whys.append(f.why)
	b.refuse_fire = false
	_check.call(whys == ["That square can't be reached.", "The game still has 32 actions to do. Try again in a moment.",
			VrResults.NO_GAME, "That item is gone."] and f.sent == 3,
			"vr fire: a refused press says exactly why: the square, the game's queue full, no game, the item gone (%s)" % [whys])
	f.update(0.016, [_over(e), _over(Vector3i(9, 9, 0))], [lighter, null])
	var h0: Label3D = f.hints[0]
	var shown := h0 != null and h0.visible and h0.text == "trigger: light it with hotplate" \
			and h0.position.is_equal_approx(_over(e) + Vector3(0, VrFire.HINT_UP, 0)) and (f.hints[1] == null or not f.hints[1].visible)
	f.update(0.016, [_over(e), null], [null, null], false)
	_check.call(shown and not h0.visible, "vr fire: the line by the hand says what the trigger does; gone off the square or with a menu up")
	f.free()


## VrResults: tags in their own range; CDDA's answer for a tag in flight: done, or refused with its text, else the
## last message since, else "Not done."; junk, other tags and texts with control characters are handled; at most
## MAX_OPS wait; unanswered ones are dropped after FORGET_S.
func _test_results() -> void:
	var r := VrResults.new()
	var t1 := r.open({"kind": "fire", "hand": 1})
	var t2 := r.open({"kind": "cook", "uid": 100})
	var t3 := r.open({"kind": "fire", "hand": 0})
	var ranged := t1 == VrResults.TAG_BASE and t2 == t1 + 1 and VrResults.TAG_END < ItemActions.TAG_BASE
	var junk: Array = [null, 5, "x", {"kind": 7, "detail": t1}, {"kind": "item_result", "detail": float(t1) + 0.5, "amount": 1},
			{"kind": "item_result", "detail": str(t1), "amount": 1}, {"kind": "item_result", "detail": t1 + 100, "amount": 1},
			{"kind": "item_result", "detail": INF, "amount": 1}, {"kind": "message", "text": 42}]
	var none := r.on_events(junk).is_empty() and r.on_events("junk").is_empty() and r.waiting() == 3
	var got := r.on_events([{"kind": "message", "text": "You need a\nsource of flame!"},
			{"kind": "item_result", "uid": 5, "amount": 0, "detail": float(t1), "text": ""},
			{"kind": "item_result", "amount": 0, "detail": t2, "text": "You can't see to craft!\u0007"},
			{"kind": "message", "text": "You light a fire."},
			{"kind": "item_result", "amount": 1, "detail": t3, "text": ""},
			{"kind": "item_result", "amount": 1, "detail": t3, "text": ""}])
	_check.call(ranged and none and got.size() == 3 and got[0]["info"] == {"kind": "fire", "hand": 1} and not got[0]["done"]
			and got[0]["why"] == "You need a source of flame!" and got[1]["why"] == "You can't see to craft!"
			and got[2]["done"] and got[2]["why"] == "" and got[2]["said"] == "You light a fire." and r.waiting() == 0,
			"vr results: CDDA's answers by tag: refused with its text or the last message, done with the last message; junk and answered tags skipped (%s)" % [got])
	var t4 := r.open({})
	var no_word := r.on_events([{"kind": "item_result", "amount": 0, "detail": t4, "text": "  "}])
	var long := r.open({})
	var cut := r.on_events([{"kind": "item_result", "amount": 0, "detail": long, "text": "x".repeat(500)}])
	_check.call(no_word.size() == 1 and no_word[0]["why"] == VrResults.NOT_DONE and cut.size() == 1
			and (cut[0]["why"] as String).length() == VrResults.TEXT_MAX,
			"vr results: refused without a word: 'Not done.'; a long text is cut")
	for k in VrResults.MAX_OPS + 3:
		r.open({"k": k})
	var capped := r.waiting() == VrResults.MAX_OPS
	r.tick(VrResults.FORGET_S * 0.5)
	r.open({})
	for k in 300:
		r.tick(1.0)
	var forgot := r.waiting() == 0
	r._tag = VrResults.TAG_END
	_check.call(capped and forgot and r.open({}) == VrResults.TAG_BASE,
			"vr results: at most MAX_OPS wait; unanswered ones are forgotten; the tags wrap within their range")


## A cook sent with VrRig's tags: CDDA refusing it puts the reason on the pot's card for REFUSED_S, over the recipe
## lines; nothing starts by itself again for those contents; done: no line.
func _test_cook_answer() -> void:
	var b := Cooker.new()
	_new_cook(b)
	var r := VrResults.new()
	_cook.results = r
	_answered(b, _water_in(), [_m("Soup", 720, true)])
	var tag: int = b.cooked[0][5] if b.cooked.size() == 1 else 0
	var sent := tag >= VrResults.TAG_BASE and r.waiting() == 1 and _lines(100)[2] == "starting Soup..."
	for a: Dictionary in r.on_events([{"kind": "item_result", "amount": 0, "detail": tag, "text": "You can't see to craft!"}]):
		_cook.on_result(a["info"]["uid"], a["done"], a["why"])
	_cook.refresh()
	var said := _lines(100).slice(2)
	_cook.update(VrCook.REFUSED_S + 0.1)
	_cook.refresh()
	_check.call(sent and said == PackedStringArray(["You can't see to craft!", "+ Soup — 12 min", VrCook.PICK_HINT])
			and _lines(100).slice(2) == PackedStringArray(["+ Soup — 12 min", VrCook.PICK_HINT]) and b.cooked.size() == 1,
			"vr cook: CDDA refusing the cook: its reason on the card a while, over the recipe lines; not sent again by itself (%s)" % [said])
	b.refuse_cook = true
	var pressed := _cook.press_at(_line_pt(_cook.cards[100], 2))
	b.refuse_cook = false
	_cook.on_result(100, true, "")
	_cook.refresh()
	_check.call(not pressed and r.waiting() == 0 and _lines(100).slice(2) == PackedStringArray(["+ Soup — 12 min", VrCook.PICK_HINT]),
			"vr cook: a cook the backend didn't take gives its tag back; done: no line")


## F1 (lead-qa): while CDDA's refusal shows over the recipe lines, each line still picks its own recipe: the reason
## and the hint pick none, a "+" line starts that recipe and no other, by hand or by the flat screen's ray.
func _test_refused_lines() -> void:
	var b := Cooker.new()
	_new_cook(b)
	_answered(b, _water_in() + [902, _meat, 1], [_m("Soup", 720, true), _m("Stew", 60, false), _m("Tea", 30, true)])
	_cook.face()
	var soup := _cook.press_at(_line_pt(_cook.cards[100], 2))   # sent, and CDDA says no
	_cook.on_result(100, false, "You can't see to craft!")
	_cook.refresh()
	_cook.face()
	var c: VrCook.Card = _cook.cards.get(100)
	if c == null:
		_check.call(false, "vr cook: refused lines: the pot has a card")
		return
	var lines := _lines(100)
	var names: Array[String] = []
	var rays: Array[String] = []
	var eye := _head.global_position
	for k in lines.size():
		var pt := _line_pt(c, k)
		names.append(str((_cook.line_at(pt).get("match", {}) as Dictionary).get("name", "")))
		rays.append(str((_cook.line_on_ray(eye, pt - eye).get("match", {}) as Dictionary).get("name", "")))
	var want: Array[String] = ["", "", "", "Soup", "Stew", "Tea", ""]
	var on_reason := _cook.can_press(_cook.line_at(_line_pt(c, 2)))
	var reason := _cook.press_at(_line_pt(c, 2))
	var stew := _cook.press_at(_line_pt(c, 4))
	var tea := _cook.press_ray(eye, _line_pt(c, 5) - eye)
	_check.call(soup and lines.size() == 7 and lines[2] == "You can't see to craft!" and c.match_from == 3 and names == want
			and rays == want and not on_reason and not reason and not stew and tea and b.cooked.size() == 2
			and b.cooked[1][3] == "tea",
			"vr cook: with a refusal shown each line picks its own recipe; the reason picks none; '+ Tea' starts tea %s %s"
			% [names, rays])
	var b2 := Cooker.new()
	_new_cook(b2)
	_answered(b2, _water_in() + [902, _meat, 1], [_m("Soup", 720, true), _m("Stew", 60, false), _m("Tea", 30, true)])
	_cook.face()
	_cook.press_at(_line_pt(_cook.cards[100], 2))
	_cook.on_result(100, false, "No.")
	_cook.refresh()
	var shown_from: int = _cook.cards[100].match_from
	_cook.update(VrCook.REFUSED_S + 0.1)
	_cook.refresh()
	_cook.face()
	var after := _cook.line_at(_line_pt(_cook.cards[100], 2))
	_check.call(shown_from == 3 and _cook.refusal(100) == "" and _cook.cards[100].match_from == 2
			and (after.get("match", {}) as Dictionary).get("name") == "Soup",
			"vr cook: the refusal gone, the recipe lines start on line 2 again (%s)" % [after.get("match")])


func _test_rig() -> void:
	var rig := VrRig.new(_world, {"blink": false, "hands": "boxes"})
	_check.call(rig.cook != null and rig.cook.get_parent() == rig and rig.cook.head == rig.camera and rig.cook.world == _world,
			"vr cook: the rig has one, on its head and world")
	_check.call(rig.fire != null and rig.fire.get_parent() == rig and rig.fire.world == _world and rig.held_item(0) == null,
			"vr fire: the rig has one on its world; empty hands hold nothing")
	var b := Backend.new()
	rig.cook.backend = b
	_check.call(b.is_connected("recipes_matched", rig.cook._on_matched), "vr cook: the backend's signal is connected")
	rig.cook.backend = null
	_check.call(not b.is_connected("recipes_matched", rig.cook._on_matched), "vr cook: ... and let go when it changes")
	rig.free()


## The flat screen (E6): bigger cards for pots farther from the eye; the crosshair's ray picks a "+" line and E
## (press_ray) starts it; a ray off every card, behind the eye or junk picks nothing; standalone, the cards update
## themselves and CDDA's answer to their cook shows on the card.
func _test_flat() -> void:
	var b := Live.new()
	_new_cook(b)
	_cook.card_scale = 2.5
	_cook.range_m = 4.0
	_cook.pick_hint = "E on a + line: cook it"
	_answered(b, _water_in() + [902, _meat, 1], [_m("Soup", 720, true), _m("Stew", 60, false), _m("Tea", 30, true)])
	_cook.face()
	var c: VrCook.Card = _cook.cards.get(100)
	if c == null:
		_check.call(false, "vr cook: flat: the pot has a card")
		return
	var sc := c.global_transform.basis.get_scale()
	var top := _cook.pot_top(100, Vector3i(6, 5, 0))
	var eye := _head.global_position
	var tea := _line_pt(c, 4)
	var hit := _cook.line_on_ray(eye, tea - eye)
	var lines := _lines(100)
	_check.call(sc.is_equal_approx(Vector3.ONE * 2.5) and is_equal_approx(c.position.y, top.y + VrCook.CARD_UP * 2.5)
			and hit.get("uid") == 100 and hit.get("line") == 4 and (hit.get("match", {}) as Dictionary).get("name") == "Tea"
			and lines[lines.size() - 1] == "E on a + line: cook it",
			"vr cook: flat: a bigger card; the crosshair's ray on the '+ Tea' line finds it (%s)" % [hit])
	var off := [_cook.line_on_ray(eye, Vector3.UP), _cook.line_on_ray(eye, eye - tea), _cook.line_on_ray(eye, Vector3.ZERO),
			_cook.line_on_ray(Vector3(NAN, 0, 0), Vector3.FORWARD), _cook.line_on_ray(eye, Vector3(INF, 0, 0))]
	var stew := _cook.press_ray(eye, _line_pt(c, 3) - eye)
	var sent := _cook.press_ray(eye, tea - eye)
	_check.call(off.all(func(h: Dictionary) -> bool: return h.is_empty()) and not stew and sent and b.cooked.size() == 1
			and b.cooked[0][3] == "tea", "vr cook: flat: E on '+ Tea' starts tea; off the card, behind the eye, junk or a '-' line: nothing (%s)" % [off])
	# range: a pot 3 m along from the eye shows with the screen's range, not VR's
	_look(_snap([_heat(6, 5), _heat(8, 5)], [_pot_at(6, 5, 100, _water_in()), _pot_at(8, 5, 101, _water_in())]))
	var far := _cook.cards.has(101)
	_cook.range_m = VrCook.RANGE_M
	_cook.refresh()
	var near_only := not _cook.cards.has(101) and _cook.cards.has(100)
	_check.call(far and near_only, "vr cook: flat: range_m reaches pots VR's range wouldn't")
	# standalone: updates itself, tags its cooks and shows CDDA's refusal on the card
	_new_cook(b)
	_cook.standalone = true
	_cook.update(0.016)
	var hooked := b.is_connected("events_arrived", _cook.on_events) and _cook.is_processing() and _cook.results != null
	_answered(b, _water_in(), [_m("Soup", 720, true)])
	var tag: int = b.cooked.back()[5] if b.cooked.size() == 2 else 0
	b.events_arrived.emit([{"kind": "item_result", "amount": 0, "detail": tag, "text": "You can't see to craft!"}])
	var why := _cook.refusal(100)
	_cook.standalone = false
	_cook.backend = null
	_cook.update(0.016)
	_check.call(hooked and tag >= VrResults.TAG_BASE and why == "You can't see to craft!" and not _cook.is_processing()
			and not b.is_connected("events_arrived", _cook.on_events),
			"vr cook: flat: standalone it updates itself and shows CDDA's refusal of its cook on the card (%s)" % why)


## The flat screen's crosshair (GrabController.cook, lead-ui's OK): on a "+" line it reads "<use_held's key> start
## <recipe>" and E starts that recipe; on a "-" line, off the cards, with no cook or a freed one, E does what it did
## (no item here: nothing). VrCook.flat makes the screen's cards.
func _test_flat_grab() -> void:
	var b := Live.new()
	var flat := VrCook.flat(_world, _head, b)
	_check.call(flat.standalone and flat.is_processing() and flat.range_m == VrCook.FLAT_RANGE_M
			and flat.card_scale == VrCook.FLAT_SCALE and flat.pick_hint == VrCook.FLAT_HINT and flat.backend == b
			and flat.head == _head, "vr cook: flat: VrCook.flat makes the screen's cards")
	flat.free()
	_new_cook(b)
	_cook.card_scale = VrCook.FLAT_SCALE
	_answered(b, _water_in() + [902, _meat, 1], [_m("Soup", 720, true), _m("Stew", 60, false), _m("Tea", 30, true)])
	_cook.face()
	var c: VrCook.Card = _cook.cards.get(100)
	if c == null:
		_check.call(false, "vr cook: flat grab: the pot has a card")
		return
	var acts := ItemActions.new()
	_root.add_child(acts)
	var hs := Hands.new(_world, acts)
	_root.add_child(hs)
	var ctl := GrabController.new(_world)
	_root.add_child(ctl)
	ctl.reach = func() -> Variant: return null   # no item finding: the hand-built snapshot has no terrain for LookRay
	ctl.hands = hs
	ctl.cook = _cook
	var cam := Camera3D.new()
	_root.add_child(cam)
	cam.make_current()
	var mid := _root.get_viewport().get_visible_rect().size / 2
	var eye := _head.global_position
	var pad := InputActions.pad_last
	InputActions.pad_last = false
	var e_key := InputActions.slots(&"use_held")[0].duplicate() as InputEvent
	if e_key is InputEventKey:
		(e_key as InputEventKey).pressed = true
	cam.look_at_from_position(eye, _line_pt(c, 4))
	ctl.update(cam, mid, true, true)
	var text := ctl.icon.text
	var on_tea: bool = ctl.cook_hover.get("line") == 4 and ctl.icon.mode == GrabController.GrabIcon.HAND
	var n0 := b.cooked.size()
	var used := ctl.take_hovered(e_key)
	_check.call(on_tea and text == "%s start Tea" % InputActions.key_of(&"use_held") and used
			and b.cooked.size() == n0 + 1 and b.cooked.back()[3] == "tea",
			"vr cook: flat grab: the crosshair on '+ Tea' reads '<key> start Tea' and E starts it (%s)" % text)
	var n1 := b.cooked.size()
	cam.look_at_from_position(eye, _line_pt(c, 3))   # "- Stew": CDDA can't start it
	ctl.update(cam, mid, true, true)
	var stew := ctl.cook_hover.is_empty() and not ctl.icon.text.contains("start") and not ctl.take_hovered(e_key)
	cam.look_at_from_position(eye, eye + Vector3(-3.0, -0.5, 0.0))   # away from the pot
	ctl.update(cam, mid, true, true)
	var away := ctl.cook_hover.is_empty() and not ctl.take_hovered(e_key)
	cam.look_at_from_position(eye, _line_pt(c, 4))
	ctl.cook = null
	ctl.update(cam, mid, true, true)
	var none := ctl.cook_hover.is_empty() and not ctl.take_hovered(e_key)
	var gone := VrCook.new()
	ctl.cook = gone
	gone.free()
	ctl.update(cam, mid, true, true)
	var freed := ctl.cook_hover.is_empty() and not ctl.take_hovered(e_key)
	_check.call(stew and away and none and freed and b.cooked.size() == n1,
			"vr cook: flat grab: a '-' line, off the cards, no cook or a freed one: E starts nothing (%s %s %s %s)"
			% [stew, away, none, freed])
	InputActions.pad_last = pad
	cam.free()
	ctl.free()
	hs.free()
	acts.free()


## The rig hears the backend's events: a fire op goes with a tag; CDDA refusing it buzzes the hand that pressed and
## says why by it; done says CDDA's last message there; a cook's answer goes to its card; a new backend lets go.
func _test_rig_answers() -> void:
	var rig := VrRig.new(_world, {"blink": false, "hands": "boxes"})
	_root.add_child(rig)
	var b := Live.new()
	rig.cook.backend = b
	rig.hook_events()
	var me := Vector3i(5, 5, 0)
	var e := Vector3i(6, 5, 0)
	_world.snapshot = _snap([_heat(6, 5, false, 1, -1, 0, 0)], [], me)
	rig.right.global_position = _over(e)
	var pressed := rig.fire_press(rig.right)
	var tag: int = b.fire_tags[0] if b.fire_tags.size() == 1 else 0
	var buzz := rig.buzzes[1]
	b.events_arrived.emit([{"kind": "message", "text": "You need a source of flame!"},
			{"kind": "item_result", "amount": 0, "detail": tag, "text": ""}])
	var n: Label3D = rig.notes[1]
	var refused := n != null and n.visible and n.text == "You need a source of flame!" and rig.buzzes[1] == buzz + 1
	rig.fire.update(VrFire.PRESS_S + 0.1, [], [])
	rig.fire_press(rig.right)
	var tag2: int = b.fire_tags[1] if b.fire_tags.size() == 2 else 0
	var buzz2 := rig.buzzes[1]
	b.events_arrived.emit([{"kind": "message", "text": "You successfully light a fire."},
			{"kind": "item_result", "amount": 1, "detail": tag2, "text": ""}])
	var done := rig.notes[1].text == "You successfully light a fire." and rig.buzzes[1] == buzz2
	b.queue_full = true
	rig.fire.update(VrFire.PRESS_S + 0.1, [], [])
	var buzz3 := rig.buzzes[1]
	rig.fire_press(rig.right)
	var not_sent: bool = rig.notes[1].text == "The game still has 32 actions to do. Try again in a moment." \
			and rig.buzzes[1] == buzz3 + 1 and b.fire_tags.size() == 2
	b.queue_full = false
	_check.call(pressed and tag >= VrResults.TAG_BASE and tag2 == tag + 1 and refused and done and not_sent,
			"vr fire: CDDA's answer by the hand that pressed: refused, a buzz and why; done, its message; not sent, a buzz and exactly why (%s)" % [b.fire_tags])
	var ct := rig.results.open({"kind": "cook", "uid": 100, "name": "Soup"})
	rig.cook._sent[100] = {"sig": 0, "name": "Soup", "at": 0.0}
	rig.on_events([{"kind": "item_result", "amount": 0, "detail": ct, "text": "You can't see to craft!"}])
	var card := rig.cook.refusal(100) == "You can't see to craft!"
	rig.results.open({"kind": "fire", "hand": 0})
	rig.cook.backend = null
	rig.hook_events()
	_check.call(card and not b.is_connected("events_arrived", rig.on_events) and rig.results.waiting() == 0
			and rig.fire.results == rig.results and rig.cook.results == rig.results,
			"vr cook: a cook's answer goes to its card; a new backend lets go of the old one's events and answers")
	rig.free()
