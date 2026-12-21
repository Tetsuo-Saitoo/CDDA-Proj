extends RefCounted
## Blocks E6 / L8: the Tab inspect view. InventoryModel (columns, pockets, totals, caps, pending) and InspectView
## (rows, drag and drop through Godot's _get_drag_data / _drop_data, refusals, Tab / Esc and the mouse mode), on
## the mock town with MockItems answering inside each call. Run by run_tests.gd.

const P := Vector3i(192, 384, 0)       # the mock town's player
const E := P + Vector3i(1, 0, 0)       # pile: rock, hammer
const SE := P + Vector3i(1, 1, 0)      # pile: canvas sack
const FAR := P + Vector3i(5, 0, 0)     # pile: rock, out of reach
const SACK := 500                      # worn canvas sack: rock (pocket 0), bottle with water (pocket 1)
const ROCK := 501
const BOTTLE := 502
const WATER := 503
const PACK := 504                      # worn backpack (no pockets in the mock tables, listed for what it holds)
const STONE := 505                     # in the backpack


## A backend with the two gunmod ops (F1): records the calls, answers nothing.
class ModBackend:
	extends RefCounted
	var calls: Array = []

	func mod_add_item(uid: float, type: float, gun: float, gun_type: float, tag := 0, vise := 0.0,
			vise_type := 0.0) -> bool:
		calls.append(["mod_add", uid, type, gun, gun_type, tag] + ([vise, vise_type] if vise != 0.0 else []))
		return true

	func mod_remove_item(uid: float, type: float, gun: float, gun_type: float, tag := 0) -> bool:
		calls.append(["mod_remove", uid, type, gun, gun_type, tag])
		return true

	func queued_actions() -> int:
		return 0


## An item backend that takes every call and never answers: actions stay in flight.
class Silent:
	extends RefCounted

	func take_item(_u: float, _t: float, _p: Vector3i, _h := "pack") -> bool:
		return true

	func drop_item(_u: float, _t: float, _p: Vector3i, _s: Vector2) -> bool:
		return true


var _check: Callable
var _it := {}   # itype id -> index
var _tables: IdTables
var _snap: Snapshot
var _mock: MockItems
var _world: WorldView
var _actions: ItemActions
var _hands: Hands
var _view: InspectView
var _mode := [Input.MOUSE_MODE_VISIBLE]   # the view's mouse mode (a fake: mouse_hook)


func run(root: Node, check: Callable, data: Variant, tables: IdTables) -> void:
	_check = check
	_tables = tables
	print("inspect")
	for id: String in ["rock", "hammer", "bag_canvas", "backpack", "bottle_plastic", "water_clean"]:
		_it[id] = tables.index_of("itype", id)
	InputActions.ensure(false)
	_test_pockets()
	if not _setup(root, data):
		return
	_test_model()
	_test_caps(data)
	_test_amounts(data)
	_test_rows()
	_test_tiles()
	_test_select()
	_test_select_more()
	_test_drops()
	_test_many()
	_test_bar()
	_test_pending()
	_test_toggle()
	_test_carry()
	_test_hotbar()
	_test_gun_mods(data)
	_test_active(data)
	_test_strip()
	_test_both_hands(data)
	await _test_scroll(root, data)
	_view.free()
	_hands.free()
	_actions.free()
	_world.free()


## G2: the hotbar. Ids checked; the file hostile; a slot per type; the Tab view's key puts the one selected item's
## type in a slot; the key in the game puts a carried one into the main hand (MockItems answers at once).
func _test_hotbar() -> void:
	var path := preload("res://tests/test_dir.gd").path("hotbar.cfg")
	var hb := Hotbar.new()
	hb.path = path
	hb.world = _world
	hb.actions = _actions
	_check.call(Hotbar.id_ok("rock") and Hotbar.id_ok("bag_canvas") and Hotbar.id_ok("a-b_9") and not Hotbar.id_ok("")
			and not Hotbar.id_ok("a b") and not Hotbar.id_ok("../x") and not Hotbar.id_ok("x".repeat(65))
			and not Hotbar.id_ok(5), "hotbar: the id rule (letters, digits, _ and -, 1..64)")
	var snap := _world.snapshot
	_check.call(not hb.visible and Hotbar.state(snap, _tables, "rock") == "carried"
			and Hotbar.state(snap, _tables, "hammer") == "none" and Hotbar.state(snap, _tables, "") == "empty"
			and Hotbar.state(snap, _tables, "bag_canvas") == "none",
			"hotbar: hidden with no slot set; states from the snapshot (a worn sack isn't one to take)")
	var said := hb.use(0)
	_check.call(said.contains("empty") and said.contains("Tab"), "hotbar: an empty slot says how to set it (%s)" % said)
	_view.hotbar = hb
	_view.open()
	var key := InputEventKey.new()   # hotbar_1's default
	key.keycode = KEY_3
	key.physical_keycode = KEY_3
	key.pressed = true
	_view.clear_selection()
	var none := _view.handle_key(key) and hb.slots[0] == "" and _view.status.contains("Select one item")
	_view.select_only(ROCK)
	var set_one := _view.handle_key(key) and hb.slots[0] == "rock" and hb.visible
	_check.call(none and set_one, "hotbar: in the Tab view its key puts the one selected item's type in the slot (%s)"
			% _view.status)
	_view.close()
	hb.assign(1, "rock")
	var moved := hb.slots[0] == "" and hb.slots[1] == "rock"
	hb.assign(1, "rock")
	var emptied := hb.slots[1] == ""
	var refused := hb.assign(2, "../x").contains("can't") and hb.slots[2] == ""
	hb.assign(0, "rock")
	hb.assign(3, "hammer")
	var back := Hotbar.new()
	back.path = path
	var why := back.load_file()
	_check.call(moved and emptied and refused and why == "" and back.slots[0] == "rock" and back.slots[3] == "hammer",
			"hotbar: a type sits in one slot, the same again empties it, a bad id is refused, the slots are saved")
	back.free()
	said = hb.use(3)
	_check.call(said.contains("aren't carrying"), "hotbar: a type not carried isn't sent (%s)" % said)
	said = hb.use(0)
	snap = _world.snapshot
	_check.call(said == "" and Hotbar.state(snap, _tables, "rock") == "in_hand"
			and hb.use(0).contains("already in your hand"),
			"hotbar: the key puts a carried rock into the main hand (MockItems), then says it is there")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string('[hotbar]\nslots=["rock", "a b", 7, "rock", "hammer", "", "", "", "x", "y"]\n')
	f.close()
	why = hb.load_file()
	var bad := Hotbar.new()
	bad.path = path
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string('[hotbar]\nslots=[Object(Node,"x":1)]\n')
	f.close()
	var why_bad := bad.load_file()
	_check.call(why == "" and hb.slots == PackedStringArray(["rock", "", "", "", "hammer", "", "", ""])
			and why_bad.contains("Object") and bad.slots.size() == Hotbar.SLOTS and bad.slots[0] == "",
			"hotbar: from the file only good ids, each once, 8 slots; an Object( file is ignored (%s)" % [hb.slots])
	bad.free()
	_view.hotbar = null
	hb.free()


## itype pockets from the id tables (contracts/id_tables.md): read strictly, decide what counts as a container, and
## name the worn column's groups (empty ones too, so items can be dropped in; unusable ones only when used).
func _test_pockets() -> void:
	var base := {"generation": 1, "ter": [{"id": "t_null"}], "furn": [], "trap": [], "field": [], "itype": [
		{"id": ""},
		{"id": "pack", "name": "backpack", "pockets": [
			{"name": "main <color_red>bag</color>" + String.chr(0x202E) + "", "volume_ml": 15000, "max_weight_g": 30000, "flags": 0},
			{"volume_ml": 500, "max_weight_g": 1000.0, "max_item_ml": 200, "flags": IdTables.POCKET_WATERTIGHT},
			{"volume_ml": 100, "max_weight_g": 100, "flags": IdTables.POCKET_FORBIDDEN},
			{"volume_ml": 900, "max_weight_g": 1500, "flags": IdTables.POCKET_HOLSTER | IdTables.POCKET_RESTRICTED}]},
		{"id": "sealed", "name": "sealed can", "category": "container",
			"pockets": [{"volume_ml": 300, "max_weight_g": 400, "flags": IdTables.POCKET_FORBIDDEN}]},
		{"id": "rock", "name": "rock", "category": "container"}]}
	var t := IdTables.from_data(base)
	var pack: Array[Dictionary] = []
	if t.is_valid():
		pack = t.def_named("itype", "pack").pockets
	_check.call(t.is_valid() and t.has_pockets and pack.size() == 4 and pack[1] == {"name": "", "volume_ml": 500,
			"max_weight_g": 1000, "max_item_ml": 200, "flags": IdTables.POCKET_WATERTIGHT} and pack[0]["max_item_ml"] == -1
			and t.def_named("itype", "rock").pockets.is_empty(), "pockets: read per itype (%s)" % t.error)
	_check.call(MockItems.is_container(1, t) and not MockItems.is_container(2, t) and not MockItems.is_container(3, t),
			"pockets: a container has a pocket the player may use; category no longer decides once pockets are sent")
	var old := IdTables.from_data({"generation": 1, "ter": [{"id": "t_null"}], "furn": [], "trap": [], "field": [],
			"itype": [{"id": ""}, {"id": "box", "category": "container"}]})
	_check.call(not old.has_pockets and MockItems.is_container(1, old), "pockets: older tables fall back to the category")
	var refused := []
	var cases := {
		"pockets not a list": func(d: Dictionary) -> void: d["itype"][1]["pockets"] = {},
		"33 pockets": func(d: Dictionary) -> void: d["itype"][1]["pockets"] = range(33).map(func(_i: int) -> Dictionary: return {}),
		"pocket not an object": func(d: Dictionary) -> void: d["itype"][1]["pockets"][0] = 5,
		"flags out of range": func(d: Dictionary) -> void: d["itype"][1]["pockets"][0]["flags"] = 512,
		"negative volume": func(d: Dictionary) -> void: d["itype"][1]["pockets"][0]["volume_ml"] = -1,
		"name too long": func(d: Dictionary) -> void: d["itype"][1]["pockets"][0]["name"] = "n".repeat(5000),
		"name not text": func(d: Dictionary) -> void: d["itype"][1]["pockets"][0]["name"] = 7,
		"fractional weight": func(d: Dictionary) -> void: d["itype"][1]["pockets"][0]["max_weight_g"] = 1.5,
	}
	for what: String in cases:
		var d: Dictionary = base.duplicate(true)
		(cases[what] as Callable).call(d)
		var r := IdTables.from_data(d)
		if r.is_valid() or not r.itype.is_empty():
			refused.append(what)
	_check.call(refused.is_empty(), "pockets: bad entries fail the tables %s" % [refused])
	if not t.is_valid():
		return
	var c := ItemRef.on_player(10, 1, 0, -1, Snapshot.CARRIED_WORN, Vector3i.ZERO)
	var kids := {10: [ItemRef.on_player(11, 3, 10, 2, 0, Vector3i.ZERO), ItemRef.on_player(12, 3, 10, 5, 0, Vector3i.ZERO)]}
	var col := InventoryModel._worn_column(c, kids, t, null, {}, Vector3i.ZERO)
	var titles: Array = (col["groups"] as Array).map(func(g: Dictionary) -> String: return "%s=%s" % [g["key"], g["title"]])
	_check.call(titles == ["0=main bag (max 15.00 L, 30.00 kg)", "1=pocket 2 (max 500 ml, 1.00 kg; watertight)",
			"2=pocket 3 (max 100 ml, 100 g; can't use)", "3=holster 4 (max 900 ml, 1.50 kg; some items only)",
			"5=pocket 6"] and (col["groups"][0]["rows"] as Array).is_empty() and (col["groups"][2]["rows"] as Array).size() == 1,
			"pockets: worn column lists the type's pockets, empty ones too; unusable only when used; extra ones by number (%s)" % [titles])
	kids = {}
	col = InventoryModel._worn_column(c, kids, t, null, {}, Vector3i.ZERO)
	_check.call((col["groups"] as Array).size() == 3, "pockets: an empty pack shows its usable pockets")


func _setup(root: Node, data: Variant) -> bool:
	_snap = Snapshot.from_data(_town(data))
	_check.call(_snap.is_valid() and _snap.player_pos == P and _snap.carried.size() == 6 * Snapshot.CARRIED_STRIDE,
			"inspect: test town loads with a worn sack and backpack " + _snap.error)
	if not _snap.is_valid():
		return false
	return _setup_view(root)


## The mock town's data with the test's piles and what the player carries, then `extra` carried rows.
func _town(data: Variant, extra: Array = []) -> Dictionary:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	for sm: Dictionary in d["submaps"]:
		var pos: Array = sm["pos"]
		var at := Vector3i(int(pos[0]), int(pos[1]), int(pos[2]))
		if at == Vector3i(16, 32, 0):
			sm["items"] = [[1, 2, [_it["rock"], _it["hammer"]]], [13, 1, [_it["bag_canvas"]]], [5, 1, [_it["rock"]]]]
		elif at != Vector3i(15, 32, 0):
			continue
		else:
			sm["items"] = []
		sm.erase("handles")
	(d["player"] as Dictionary)["items"] = [
		[PACK, _it["backpack"], 0, -1, Snapshot.CARRIED_WORN],
		[STONE, _it["rock"], PACK, 0, 0],
		[SACK, _it["bag_canvas"], 0, -1, Snapshot.CARRIED_WORN],
		[ROCK, _it["rock"], SACK, 0, 0],
		[BOTTLE, _it["bottle_plastic"], SACK, 1, 0],
		[WATER, _it["water_clean"], BOTTLE, 0, 0],
	] + extra
	return d


func _setup_view(root: Node) -> bool:
	_mock = MockItems.new(_snap, _tables)
	_mock.seed()
	_world = WorldView.new()
	_world.catalog.load_registry_dir(ProjectSettings.globalize_path("res://").path_join("../assets/registry").simplify_path())
	_world.set_id_tables(_tables)
	root.add_child(_world)
	_world.apply_snapshot(_snap)
	_actions = ItemActions.new()
	_actions.backend = _mock
	_mock.changed.connect(func(s: Snapshot) -> void:
		_world.apply_snapshot(s)
		_actions.on_snapshot(s))
	_mock.message.connect(func(t: String) -> void: _actions.on_events([MockItems.message_event(t)]))
	_actions.on_snapshot(_snap)
	_hands = Hands.new(_world, _actions)
	_hands.defer_steps = false
	_view = InspectView.new(_hands, _actions)
	_view.mouse_hook = func(set_to: int) -> int:   # the test runner's own mouse mode stays as it is
		if set_to >= 0:
			_mode[0] = set_to
		return _mode[0]
	root.add_child(_view)
	return true


## The lists keep their scroll (the user, 2026-12-21: a pocket's list scrolled down snapped back to the top at once,
## as every new snapshot rebuilt every list). A snapshot that changes nothing shown rebuilds nothing; one that
## changes a row (one more stone) rebuilds, and the list stays where it was scrolled, from the first frame; opening
## the view starts at the top. The backpack holds 40 stones, so its column scrolls.
func _test_scroll(root: Node, data: Variant) -> void:
	var tree := root.get_tree()
	var stones := []
	for i in 40:
		stones.append([9000 + i, _it["rock"], PACK, 0, 0])
	var town := _town(data, stones)
	var pack := "worn:%d" % PACK
	_view.close()
	_world.apply_snapshot(Snapshot.from_data(town))
	_view.open()
	for i in 3:
		await tree.process_frame
	var sc := _view._col_scroll.get(pack) as ScrollContainer
	var room: float = sc.get_v_scroll_bar().max_value - sc.size.y if sc != null else 0.0
	if sc == null or room < 300.0:
		_check.call(false, "scroll: the backpack's 40 stones make its column scroll (%s, %.0f px past its height)"
				% [sc, room])
		_view.close()
		_world.apply_snapshot(_snap)
		return
	sc.scroll_vertical = 250
	var sc_id := sc.get_instance_id()
	await tree.process_frame
	var row := _view.row_slot(STONE)
	_world.apply_snapshot(Snapshot.from_data(town))   # the same items again: nothing shown changes
	_view.refresh()
	for i in 3:
		await tree.process_frame
	var same_row := _view.row_slot(STONE) == row
	var same_kept: bool = is_instance_valid(sc) and sc.scroll_vertical == 250 and same_row
	var same_at := sc.scroll_vertical if is_instance_valid(sc) else -1
	stones.append([9040, _it["rock"], PACK, 0, 0])
	_world.apply_snapshot(Snapshot.from_data(_town(data, stones)))   # one more stone: the rows change
	_view.refresh()
	await tree.process_frame
	await tree.process_frame
	var sc2 := _view._col_scroll.get(pack) as ScrollContainer
	var first := sc2.scroll_vertical if sc2 != null else -1
	await tree.process_frame
	await tree.process_frame
	var rows := sc2.get_child(0) as Control if sc2 != null else null
	var changed_kept: bool = sc2 != null and sc2.get_instance_id() != sc_id and first == 250 and sc2.scroll_vertical == 250 \
			and rows != null and is_equal_approx(rows.position.y, -250.0) and _view.row_slot(9040) != null
	var second := sc2.scroll_vertical if sc2 != null else -1
	var rows_y := rows.position.y if rows != null else 0.0
	_view.close()
	_view.open()
	await tree.process_frame
	await tree.process_frame
	var sc3 := _view._col_scroll.get(pack) as ScrollContainer
	var reopened_top: bool = sc3 != null and sc3.scroll_vertical == 0
	_check.call(same_kept and changed_kept and reopened_top,
			("scroll: the backpack's list scrolled down stays there: a snapshot that changes nothing rebuilds nothing "
			+ "(scroll %d, same row %s), one more stone rebuilds and it holds from the first frame (%d, then %d, rows at "
			+ "%.0f); reopened: at the top (%d)") % [same_at, same_row, first,
			second, rows_y,
			sc3.scroll_vertical if sc3 != null else -1])
	_view.close()
	_world.apply_snapshot(_snap)


## A two-handed weapon in the main hand (the user, 2026-12-21: an FN SCAR showed the off hand as free): the off hand
## shows CDDA's reason it is taken (Snapshot.player_offhand_blocked) instead of "(empty)"; free again: "(empty)".
## The field is hostile text: not a String or absent reads as "", colour tags and control or direction characters go,
## at most 256 characters; never a failed snapshot.
func _test_both_hands(data: Variant) -> void:
	var why := "Both your hands are on your FN SCAR-H rifle."
	var read := func(v: Variant, put: bool) -> Array:
		var d := _town(data)
		if put:
			(d["player"] as Dictionary)["offhand_blocked"] = v
		var s := Snapshot.from_data(d)
		return [s.is_valid(), s.player_offhand_blocked]
	var cases := [read.call(null, false), read.call(42, true), read.call([why], true), read.call(null, true),
		read.call("x".repeat(300), true), read.call("<color_red>Both your hands</color>\u0007\u202e are busy.", true),
		read.call(why, true)]
	_check.call(cases[0] == [true, ""] and cases[1] == [true, ""] and cases[2] == [true, ""] and cases[3] == [true, ""]
			and cases[4] == [true, "x".repeat(256)] and cases[5] == [true, "Both your hands are busy."]
			and cases[6] == [true, why],
			"both hands: player.offhand_blocked read as plain text: absent, a number, a list or null \"\"; cut to 256; tags "
			+ "and control characters gone (%s)" % [cases.slice(0, 4) + [cases[4][1].length(), cases[5]]])
	var off_text := func() -> String:
		var s := _view.group_slot("hands", "off")
		var b := s.find_child("Blocked", true, false) as Label if s != null else null
		return b.text.strip_edges() if b != null else ("(empty)" if s != null else "none")
	var held := _town(data)   # nothing in the hands; the field from the bridge
	(held["player"] as Dictionary)["offhand_blocked"] = why
	_world.apply_snapshot(Snapshot.from_data(held))
	_view.rebuild()
	var taken: String = off_text.call()
	var tip := _view.group_slot("hands", "off").tooltip_text
	_world.apply_snapshot(Snapshot.from_data(_town(data)))
	_view.refresh()   # a snapshot that frees it: what is drawn changed, so it is rebuilt
	var was_open := _view.visible
	_view.visible = true
	_view._process(0.0)
	var free: String = off_text.call()
	_view.visible = was_open
	_world.apply_snapshot(_snap)
	_check.call(taken == why and tip == why and free == "(empty)",
			"both hands: a two-handed weapon held: the off hand shows CDDA's reason it is taken (%s); free again: %s"
			% [taken, free])


## Uid of the first handle of `type` on square p, -1 if none.
func _handle(p: Vector3i, type: int) -> int:
	var h := (_snap.submaps[CddaCoords.ms_to_sm(p)] as Snapshot.Submap).handles
	for i in range(0, h.size() - Snapshot.HANDLE_STRIDE + 1, Snapshot.HANDLE_STRIDE):
		if h[i] == ItemActions.tile_of(p) and h[i + 2] == type:
			return h[i + 1]
	return -1


func _has_handle(p: Vector3i, uid: int) -> bool:
	var h := (_snap.submaps[CddaCoords.ms_to_sm(p)] as Snapshot.Submap).handles
	for i in range(0, h.size() - Snapshot.HANDLE_STRIDE + 1, Snapshot.HANDLE_STRIDE):
		if h[i] == ItemActions.tile_of(p) and h[i + 1] == uid:
			return true
	return false


## The carried row [uid, type, parent, pocket, flags] of `uid`, [] if not carried.
func _carried(uid: int) -> Array:
	var c := _snap.carried
	for i in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if c[i] == uid:
			return Array(c.slice(i, i + Snapshot.CARRIED_STRIDE))
	return []


static func _uids(g: Dictionary) -> Array:
	return (g["rows"] as Array).map(func(r: Dictionary) -> int: return r["uid"])


static func _group(col: Dictionary, key: Variant) -> Dictionary:
	for g: Dictionary in col.get("groups", []):
		if typeof(g["key"]) == typeof(key) and g["key"] == key:
			return g
	return {}


func _cols() -> Array[Dictionary]:
	return InventoryModel.columns(_hands.picker, _tables, _actions)


func _test_model() -> void:
	var cols := _cols()
	var ids := cols.map(func(c: Dictionary) -> String: return c["id"])
	_check.call(ids == ["hands", "worn:%d" % SACK, "worn:%d" % PACK, "nearby"],
			"inspect: columns hands, worn containers outermost first, nearby %s" % [ids])
	var hands := InventoryModel.find_column(cols, "hands")
	_check.call((hands["groups"] as Array).size() == 2 and _uids(_group(hands, "main")).is_empty()
			and _uids(_group(hands, "off")).is_empty(), "inspect: hands column: main and off hand, both empty")
	var sack := InventoryModel.find_column(cols, "worn:%d" % SACK)
	var p0 := _group(sack, 0)
	var p1 := _group(sack, 1)
	_check.call(sack["kind"] == "worn" and (sack["container"] as ItemRef).uid == SACK and sack["title"] == "canvas sack"
			and (sack["groups"] as Array).size() == 2 and _uids(p0) == [ROCK] and _uids(p1) == [BOTTLE, WATER]
			and p0["title"] == "pocket 1" and p1["title"] == "pocket 2", "inspect: worn container's contents by pocket")
	var pack := InventoryModel.find_column(cols, "worn:%d" % PACK)
	_check.call(pack["title"] == "backpack" and _uids(_group(pack, 0)) == [STONE] and InventoryModel.find_row(cols, SACK).is_empty()
			and InventoryModel.find_row(cols, PACK).is_empty(), "inspect: a worn item holding things gets a column, not a row")
	var water := InventoryModel.find_row(cols, WATER)
	var bottle := InventoryModel.find_row(cols, BOTTLE)
	_check.call(water["depth"] == 1 and bottle["depth"] == 0 and bottle["is_container"] and not water["is_container"]
			and water["name"] == "clean water" and not water["pending"] and (water["item"] as ItemRef).carried,
			"inspect: nested items one deeper, containers marked")
	var g := func(id: String) -> int: return _tables.def_at("itype", _it[id]).weight_g
	var ml := func(id: String) -> int: return _tables.def_at("itype", _it[id]).volume_ml
	var w1: int = g.call("bottle_plastic") + g.call("water_clean")
	_check.call(p1["weight_g"] == w1 and sack["weight_g"] == w1 + g.call("rock")
			and sack["volume_ml"] == ml.call("bottle_plastic") + ml.call("water_clean") + ml.call("rock")
			and sack["rows"] == 3 and sack["cut"] == 0, "inspect: totals in g and ml per pocket and column (%d g, %d ml)"
			% [sack["weight_g"], sack["volume_ml"]])
	_check.call(p1["used_ml"] == ml.call("bottle_plastic") and p0["used_ml"] == ml.call("rock")
			and InventoryModel.fill(p0) == -1.0, "inspect: a pocket's room counts only what is right in it (the water is "
			+ "inside the bottle); no known limit, no fill (%d ml)" % p1["used_ml"])
	var half := InventoryModel.fill({"used_ml": 250, "max_ml": 1000, "weight_g": 1500, "max_g": 2000})
	var over := InventoryModel.fill({"used_ml": 1500, "max_ml": 1000, "weight_g": 0, "max_g": 0})
	var bar := InspectView._fill_bar(over)
	var tip := InspectView._fill_tip({"used_ml": 250, "max_ml": 1000, "weight_g": 1500, "max_g": 2000})
	_check.call(is_equal_approx(half, 0.75) and is_equal_approx(over, 1.5) and bar.value == 1.0
			and tip.begins_with("About 250 ml of 1.00 L, 1.50 kg of 2.00 kg used."),
			"inspect: pocket fill is the fuller of room and weight; the bar stops at full (%s, %s)" % [half, tip])
	bar.free()
	var near := InventoryModel.find_column(cols, "nearby")
	var here := _group(near, P)
	var east := _group(near, E)
	var se := _group(near, SE)
	var bag := InventoryModel.find_row(cols, _handle(SE, _it["bag_canvas"]))
	_check.call(near["square"] == P and here["title"] == "here" and _uids(here).is_empty() and east["title"] == "east"
			and _uids(east).size() == 2 and _uids(se).size() == 1 and (near["groups"] as Array).size() == 3
			and InventoryModel.find_row(cols, _handle(FAR, _it["rock"])).is_empty(),
			"inspect: nearby by square, here always, nothing out of reach")
	_check.call(bag["is_container"] and bag["note"] == InventoryModel.GROUND_NOTE and not (bag["item"] as ItemRef).carried
			and (bag["item"] as ItemRef).square == SE, "inspect: a container on the ground: listed with a note, no contents")
	_check.call(InventoryModel.weight_text(657) == "657 g" and InventoryModel.weight_text(1250) == "1.25 kg"
			and InventoryModel.volume_text(250) == "250 ml" and InventoryModel.volume_text(1500) == "1.50 L",
			"inspect: weight and volume text")
	_check.call(InventoryModel.columns(null, _tables, _actions).is_empty(), "inspect: no picker: no columns")


## Caps: 230 rocks in the backpack list 200 rows (the rest counted, totals over all); names are cleaned and capped.
func _test_caps(data: Variant) -> void:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var items := [[PACK, _it["backpack"], 0, -1, Snapshot.CARRIED_WORN]]
	for i in 230:
		items.append([PACK + 10 + i, _it["rock"], PACK, i % 3, 0])
	(d["player"] as Dictionary)["items"] = items
	var big := Snapshot.from_data(d)
	var keep := _world.snapshot
	_world.snapshot = big
	var pack := InventoryModel.find_column(_cols(), "worn:%d" % PACK)
	_world.snapshot = keep
	var listed := 0
	for g: Dictionary in pack.get("groups", []):
		listed += (g["rows"] as Array).size()
	_check.call(big.is_valid() and pack["rows"] == InventoryModel.MAX_ROWS and listed == InventoryModel.MAX_ROWS
			and pack["cut"] == 30 and pack["weight_g"] == 230 * _tables.def_at("itype", _it["rock"]).weight_g
			and (pack["groups"] as Array).size() == 3, "inspect: rows capped per column, the rest counted (%s, %s)"
			% [pack.get("rows"), pack.get("cut")])
	(d["player"] as Dictionary)["items"] = [
		[600, _it["hammer"], 0, -1, Snapshot.CARRIED_WIELDED],
		[601, _it["bag_canvas"], 0, -1, Snapshot.CARRIED_OFFHAND],
		[602, _it["rock"], 601, 0, 0],
		[603, _it["rock"], 0, -1, 0],
	]
	var held := Snapshot.from_data(d)
	_world.snapshot = held
	var cols := _cols()
	_world.snapshot = keep
	var hands := InventoryModel.find_column(cols, "hands")
	var off := _group(hands, "off")
	_check.call(held.is_valid() and cols.map(func(c: Dictionary) -> String: return c["id"]) == ["hands", "loose", "nearby"]
			and _uids(_group(hands, "main")) == [600] and _uids(off) == [601, 602] and (off["rows"] as Array)[1]["depth"] == 1
			and _uids(_group(InventoryModel.find_column(cols, "loose"), 0)) == [603],
			"inspect: hands list what each hand holds (and what is in it), loose items get their own column")
	var long := InventoryModel.clean("x".repeat(500))
	_check.call(long.length() == InventoryModel.MAX_NAME and InventoryModel.clean("a\nb\u0007c") == "a b c"
			and InventoryModel.clean("<color_red>red</color> rock") == "red rock", "inspect: names capped, no control characters or colour tags")


## G2: CDDA's own counts and totals (player.item_amounts). Read strictly; a stack's count in its name; a row with
## them holds what is inside it, so its contents are listed but not counted twice; without them, the type numbers.
func _test_amounts(data: Variant) -> void:
	var known := {5: true, 6: true, 7: true}
	var many := []
	for i in Snapshot.MAX_ITEM_AMOUNTS:
		many.append([999, 1, 1, 1])   # not known: skipped, but each counts toward the cap
	many.append([5, 1, 1, 1])
	var a := Snapshot.amounts_from([[5, 15.0, 150, 30], [5, 2, 2, 2], [999, 1, 1, 1], [6, 0, 1, 1], [7, 1, -1, 0],
			[7, 1, 2.5, 0], [7, 1, 1, 1, 1], "x", [7.5, 1, 1, 1]], known)
	var b := Snapshot.amounts_from([[6, Snapshot.MAX_COUNT, Snapshot.MAX_AMOUNT, 0], [7, 1, Snapshot.MAX_AMOUNT + 1, 0]],
			known)
	_check.call(a.keys() == [5] and a[5] == PackedInt32Array([15, 150, 30]) and b.keys() == [6]
			and Snapshot.amounts_from(many, known).is_empty() and Snapshot.amounts_from({}, known).is_empty()
			and Snapshot.amounts_from(null, known).is_empty(), "amounts: read strictly: known uids once, whole numbers in "
			+ "range, four per entry, the first %d entries (%s)" % [Snapshot.MAX_ITEM_AMOUNTS, a])
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var p := d["player"] as Dictionary
	p["items"] = [
		[SACK, _it["bag_canvas"], 0, -1, Snapshot.CARRIED_WORN],
		[ROCK, _it["rock"], SACK, 0, 0],
		[BOTTLE, _it["bottle_plastic"], SACK, 1, 0],
		[WATER, _it["water_clean"], BOTTLE, 0, 0],
		[PACK, _it["backpack"], 0, -1, Snapshot.CARRIED_WORN],
		[STONE, _it["bottle_plastic"], PACK, 0, 0],
		[STONE + 100, _it["water_clean"], STONE, 0, 0],
	]
	p["item_amounts"] = [[ROCK, 15, 150, 30], [BOTTLE, 1, 600, 550], [WATER, 2, 500, 500], [STONE + 100, 3, 750, 750]]
	var snap := Snapshot.from_data(d)
	var keep := _world.snapshot
	_world.snapshot = snap
	var cols := _cols()
	_world.snapshot = keep
	var sack := InventoryModel.find_column(cols, "worn:%d" % SACK)
	var rock := InventoryModel.find_row(cols, ROCK)
	var water := InventoryModel.find_row(cols, WATER)
	var p1 := _group(sack, 1)
	_check.call(snap.is_valid() and snap.item_amounts.size() == 4 and rock["exact"] and rock["count"] == 15
			and rock["weight_g"] == 150 and rock["volume_ml"] == 30 and InventoryModel.row_name(rock) == rock["name"] + " (15)"
			and InventoryModel.row_name(water) == "clean water (2)" and _uids(p1) == [BOTTLE, WATER],
			"amounts: a row takes CDDA's count, weight and volume; a stack's count in its name (%s)"
			% InventoryModel.row_name(rock))
	_check.call(sack["weight_g"] == 750 and sack["volume_ml"] == 580 and p1["weight_g"] == 600 and p1["used_ml"] == 550,
			"amounts: the bottle's totals hold its water, so the water is listed but not counted again (%d g, %d ml)"
			% [sack["weight_g"], sack["volume_ml"]])
	var pack := InventoryModel.find_column(cols, "worn:%d" % PACK)
	var stone := InventoryModel.find_row(cols, STONE)
	var w: int = _tables.def_at("itype", _it["bottle_plastic"]).weight_g
	_check.call(not stone["exact"] and stone["count"] == 1 and InventoryModel.row_name(stone) == stone["name"]
			and pack["weight_g"] == w + 750, "amounts: an item without them keeps the type numbers; its contents with "
			+ "them still count (%d g)" % pack["weight_g"])
	p.erase("item_amounts")
	snap = Snapshot.from_data(d)
	_world.snapshot = snap
	rock = InventoryModel.find_row(_cols(), ROCK)
	_world.snapshot = keep
	_check.call(snap.item_amounts.is_empty() and not rock["exact"] and rock["count"] == 1
			and rock["weight_g"] == _tables.def_at("itype", _it["rock"]).weight_g,
			"amounts: an older bridge sends none: the type numbers, one per row")


func _test_rows() -> void:
	_view.open()
	var rock := _view.row_slot(ROCK)
	var water := _view.row_slot(WATER)
	_check.call(_view.visible and _view.column_slot("hands") != null and _view.column_slot("worn:%d" % SACK) != null
			and _view.column_slot("nearby") != null and _view.group_slot("worn:%d" % SACK, 1) != null
			and _view.group_slot("nearby", E) != null and rock != null and water != null
			and _view.row_slot(_handle(E, _it["hammer"])) != null and _view.row_slot(_handle(FAR, _it["rock"])) == null,
			"inspect: view built: a slot per column, group and row")
	var names := rock.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check.call("rock" in names and rock.tooltip_text.begins_with("rock\n") and rock.modulate == Color.WHITE
			and water.target.get("kind") == "row" and water.target.get("column") == "worn:%d" % SACK,
			"inspect: a row shows its name and weight %s" % [names])
	var data: Variant = rock._get_drag_data(Vector2.ZERO)
	_check.call(data is Dictionary and data["inspect_uid"] == ROCK and _view.column_slot("hands")._get_drag_data(Vector2.ZERO) == null,
			"inspect: rows drag, columns don't")


## Live item tiles: a row whose item has a live state in the snapshot gets an ItemTileView behind it (first child,
## no mouse), the amount and a tooltip line; a row with no state, nothing to show or a junk state gets none.
func _test_tiles() -> void:
	var snap := _world.snapshot
	var keep := snap.item_states
	snap.item_states = {BOTTLE: PackedInt32Array([ItemLook.Temp.COLD, -1, 500, _it["water_clean"], 1, 250, -1]),
			ROCK: PackedInt32Array([0, -1, 0, 0, 0, 0, -1]),   # an empty container: nothing to show
			STONE: "junk"}
	_view.rebuild()
	var bottle := _view.row_slot(BOTTLE)
	var tv := bottle.get_node_or_null("ItemTile") as ItemTileView
	var amount := bottle.find_child("Amount", true, false) as Label
	_check.call(tv != null and bottle.get_child(0) == tv and tv.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and is_equal_approx(tv.tile["level"], 0.5) and tv.tile["temp"] == ItemLook.Temp.COLD
			and amount != null and amount.text == "250 ml" and bottle.tooltip_text.contains("Cold")
			and bottle.tooltip_text.contains("250 ml clean water, 50% full") and _view.tile_of(BOTTLE) == tv.tile,
			"inspect: a row with a live state gets its tile behind it, the amount and words (%s)"
			% bottle.tooltip_text.replace("\n", " | "))
	var plain := []
	for u: int in [ROCK, WATER, STONE]:
		var s := _view.row_slot(u)
		if s != null and s.get_node_or_null("ItemTile") == null and s.find_child("Amount", true, false) == null \
				and _view.tile_of(u).is_empty():
			plain.append(u)
	_check.call(plain.size() == 3, "inspect: no state, nothing to show or a junk state: no tile %s" % [plain])
	var data: Variant = bottle._get_drag_data(Vector2.ZERO)
	_check.call(data is Dictionary and data["inspect_uid"] == BOTTLE, "inspect: a row with a tile still drags")
	var sl := tv.slosh
	var water_def := _tables.def_at("itype", _it["water_clean"])
	_check.call(sl != null and sl.moving(), "inspect: water sloshes; picking its row up to drag shoves it (symbol '%s')"
			% (water_def.symbol if water_def != null else "?"))
	_view.rebuild()
	var tv2 := _view.row_slot(BOTTLE).get_node_or_null("ItemTile") as ItemTileView
	_check.call(tv2 != null and tv2 != tv and tv2.slosh == sl, "inspect: the surface goes on moving in the rebuilt row")
	ItemTileView._carried.clear()
	snap.item_states = keep
	_view.rebuild()
	_check.call(_view.row_slot(BOTTLE).get_node_or_null("ItemTile") == null, "inspect: the tile goes with the state")


static func _button(down: bool, shift := false, ctrl := false) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.shift_pressed = shift
	e.ctrl_pressed = ctrl
	return e


## A left click on item `uid`'s row, through the slot's own _gui_input.
func _click(uid: int, shift := false, ctrl := false) -> void:
	_view.row_slot(uid)._gui_input(_button(true, shift, ctrl))
	_view.row_slot(uid)._gui_input(_button(false, shift, ctrl))


func _selected() -> Array:
	var out := _view.selection.keys()
	out.sort()
	return out


## Selecting several rows: clicks with Ctrl / Shift, the [ ] boxes and a drag over them, kept across rebuilds,
## Esc clears it before it closes the view.
func _test_select() -> void:
	var hammer := _handle(E, _it["hammer"])
	var stone := _handle(E, _it["rock"])
	_click(ROCK)
	_click(WATER, false, true)
	_check.call(_selected() == [ROCK, WATER] and _view.selection[ROCK] == _it["rock"]
			and _view.row_slot(ROCK).get_theme_stylebox("panel") is StyleBoxFlat and _view.tick_box(WATER).text == "[x]"
			and _view.tick_box(BOTTLE).text == "[ ]" and _view._head.text.begins_with("Inventory: 2 selected"),
			"select: click, then Ctrl+click adds; rows highlighted, boxes ticked, count shown (%s)" % [_selected()])
	_view.row_slot(ROCK)._gui_input(_button(true))
	_check.call(_selected() == [ROCK, WATER], "select: pressing a selected row keeps the others (a drag takes them)")
	_view.row_slot(ROCK)._get_drag_data(Vector2.ZERO)
	_view.row_slot(ROCK)._gui_input(_button(false))
	_check.call(_selected() == [ROCK, WATER], "select: ... and after a drag they stay")
	_click(ROCK)
	_check.call(_selected() == [ROCK], "select: a click on a selected row without a drag keeps only it")
	_click(WATER, true)
	_check.call(_selected() == [ROCK, BOTTLE, WATER], "select: Shift+click selects the run in the column (%s)"
			% [_selected()])
	_click(STONE, true)
	_check.call(_selected() == [STONE], "select: Shift+click in another column selects only that row")
	_click(STONE, false, true)
	_check.call(_selected().is_empty() and _view._head.text.contains("Several:"), "select: Ctrl+click removes it")
	var at := {}   # rows laid out by hand (a test has no layout pass): uid -> y
	var y := 0.0
	for sc: Control in _view._col_scroll.values():   # each column's list too, rows shown in it
		sc.global_position = Vector2.ZERO
		sc.size = Vector2(200, 400)
	for u: int in [ROCK, BOTTLE, WATER, STONE, hammer, stone]:
		_view.row_slot(u).global_position = Vector2(0, y)
		_view.row_slot(u).size = Vector2(200, 28)   # at least its minimum size: rows are 60 apart
		at[u] = y + 10
		y += 60
	_view.tick_input(_button(true), ROCK)
	_view.paint_at(Vector2(5, at[WATER]))   # same column: BOTTLE is passed on the way
	_view.paint_at(Vector2(5, at[hammer]))
	_view.paint_at(Vector2(5000, at[stone]))   # not on a row
	_view.tick_input(_button(false), ROCK)
	_view.paint_at(Vector2(5, at[stone]))     # the button is up
	_check.call(_selected() == [ROCK, BOTTLE, WATER, hammer], "select: a drag over the boxes selects the rows passed (%s)"
			% [_selected()])
	_view.tick_input(_button(true), BOTTLE)
	_view.paint_at(Vector2(5, at[WATER]))
	var motion := InputEventMouseMotion.new()   # the button came up outside the view: the next motion ends the drag
	_view.tick_input(motion, BOTTLE)
	_view.paint_at(Vector2(5, at[ROCK]))
	_check.call(_selected() == [ROCK, hammer], "select: a drag from a ticked box unticks the rows passed (%s)"
			% [_selected()])
	(_view._col_scroll["nearby"] as Control).size = Vector2(200, 100)   # stone's row is scrolled out of sight now
	_view.tick_input(_button(true), BOTTLE)
	_view.paint_at(Vector2(5, at[stone]))
	_view.tick_input(_button(false), BOTTLE)
	_check.call(_selected() == [ROCK, BOTTLE, hammer], "select: a box drag never ticks rows out of sight (%s)" % [_selected()])
	_view.set_selected(BOTTLE, false)
	for i in InspectView.MAX_BATCH - 2:
		_view.selection[900000 + i] = 1
	_click(BOTTLE, false, true)
	_check.call(_view.selection.size() == InspectView.MAX_BATCH and not _view.selection.has(BOTTLE)
			and _view.status.contains("At most 256"), "select: at most 256 selected (%s)" % _view.status)
	for i in InspectView.MAX_BATCH - 2:
		_view.selection.erase(900000 + i)
	_view._say("")
	_view.selection[999999] = _it["rock"]   # gone since
	_view.selection[STONE] = _it["hammer"]  # another itype under its uid now
	_view.rebuild()
	_check.call(_selected() == [ROCK, hammer] and _view.tick_box(hammer).text == "[x]",
			"select: a rebuild keeps listed rows, drops gone ones (%s)" % [_selected()])
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	_check.call(_view.handle_key(esc) and _view.visible and _selected().is_empty(), "select: Esc clears the selection first")
	_click(ROCK)
	_view.close()
	_view.open()
	_check.call(_selected().is_empty(), "select: opening the view starts with none")


## The rest of selecting several: Ctrl+A (the clicked row's column, then everything), the right-click menu (the
## bar's actions; an unselected row is selected alone first), and the box select from empty space.
func _test_select_more() -> void:
	_view.close()
	_view.open()
	var hammer := _handle(E, _it["hammer"])
	var ctrl_a := InputEventKey.new()
	ctrl_a.keycode = KEY_A
	ctrl_a.physical_keycode = KEY_A
	ctrl_a.ctrl_pressed = true
	ctrl_a.pressed = true
	var plain_a := ctrl_a.duplicate() as InputEventKey
	plain_a.ctrl_pressed = false
	_click(ROCK)
	var col: Array = _view._col_uids[_view._row_col[ROCK]]
	var total := 0
	for id: String in _view._col_uids:
		total += (_view._col_uids[id] as Array).size()
	var plain := _view.handle_key(plain_a)
	var used := _view.handle_key(ctrl_a)
	var first := _view.selection.keys()
	first.sort()
	var want := col.duplicate()
	want.sort()
	_view.handle_key(ctrl_a)
	_check.call(not plain and used and first == want and col.size() >= 3 and total > col.size() and _view.selection.size() == total,
			"select: Ctrl+A selects the clicked row's column, again everything (%d, then %d)" % [first.size(), total])
	_view.clear_selection()
	var right := _button(true)
	right.button_index = MOUSE_BUTTON_RIGHT
	_view.row_slot(BOTTLE)._gui_input(right)
	var texts: Array = _view.menu_buttons().map(func(b: Button) -> String: return b.text)
	var alone := _selected() == [BOTTLE] and _view._menu.item_count == texts.size()
	_view._menu.hide()
	_click(ROCK, false, true)
	_view.row_slot(ROCK)._gui_input(right)
	var both := _selected() == [ROCK, BOTTLE]
	var texts2: Array = _view.menu_buttons().map(func(b: Button) -> String: return b.text)
	both = both and not "Hold in left hand" in texts2 and not "Hold in right hand" in texts2   # one item only
	_view.menu_pick(99)
	_view.menu_pick(-1)
	var kept := _selected() == [ROCK, BOTTLE]
	_view.menu_pick(texts2.find("Clear"))
	_view._menu.hide()
	_check.call(alone and both and kept and _selected().is_empty() and texts.size() >= 5
			and texts.slice(0, 3) == ["Hold in left hand", "Hold in right hand", "Drop here"]
			and texts[-1] == "Clear" and "Unload" in texts and _view.menu_buttons().is_empty(),
			"select: right-click selects an unselected row alone and lists the bar's actions; picking one runs it (%s)" % [texts])
	var at := {}   # rows laid out by hand, as above
	var y := 0.0
	for sc: Control in _view._col_scroll.values():
		sc.global_position = Vector2.ZERO
		sc.size = Vector2(200, 400)
	for u: int in [ROCK, BOTTLE, WATER, STONE, hammer]:
		_view.row_slot(u).global_position = Vector2(0, y)
		_view.row_slot(u).size = Vector2(200, 28)
		at[u] = y + 10
		y += 60
	for u: int in _view._row_slots:   # the rest: out of the way
		if not at.has(u):
			_view.row_slot(u).global_position = Vector2(0, 5000)
			_view.row_slot(u).size = Vector2(200, 28)
	_view.marquee_begin(Vector2(300, 5))
	_view.marquee_to(Vector2(302, 6))
	var small := _selected().is_empty() and not _view._marquee_box.visible
	_view.marquee_to(Vector2(5, at[BOTTLE]))
	var two := _selected() == [ROCK, BOTTLE] and _view._marquee_box.visible
	_view.marquee_to(Vector2(5, at[WATER]))
	var three := _selected() == [ROCK, BOTTLE, WATER]
	_view.marquee_to(Vector2(5, at[ROCK]))
	_view.marquee_to(Vector2(NAN, 0))
	_view.marquee_end()
	_view.marquee_to(Vector2(5, at[WATER]))   # the button is up
	_check.call(small and two and three and _selected() == [ROCK] and not _view._marquee_box.visible,
			"select: a box dragged from empty space selects the rows it touches, and follows as it shrinks (%s)" % [_selected()])
	_view.marquee_begin(Vector2(300, at[hammer] - 5), true)
	_view.marquee_to(Vector2(5, at[hammer]))
	_view.marquee_end()
	var added := _selected() == [ROCK, hammer]
	(_view._col_scroll[_view._row_col[hammer]] as Control).size = Vector2(200, 100)   # hammer's row is out of sight now
	_view.marquee_begin(Vector2(300, at[hammer] - 5))
	_view.marquee_to(Vector2(5, at[hammer]))
	_view.marquee_end()
	_check.call(added and _selected().is_empty(), "select: with Ctrl the box adds; rows out of sight aren't touched")
	_click(ROCK)
	_view.row_slot(ROCK)._gui_input(_button(true))   # a press on a row, passed on to the view: no box
	_view._gui_input(_button(true))
	var on_row := not _view._marquee
	_view._gui_input(_button(false))
	var press := _button(true)
	press.position = Vector2(700, 300)
	_view._gui_input(press)
	var began := _view._marquee
	var release := _button(false)
	release.position = Vector2(700, 300)
	_view._gui_input(release)
	_check.call(on_row and began and not _view._marquee and _selected().is_empty(),
			"select: a press on a row starts no box; a click on empty space selects none")
	_click(ROCK)
	_view._gui_input(_button(true))   # (the click's press and release reach the view too)
	_view._gui_input(_button(false))
	var wheel := _button(true)   # a wheel turn or a right press over a row: the column's list takes the wheel,
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN   # so the view never sees it
	_view.row_slot(ROCK)._gui_input(wheel)
	var right_press := _button(true)
	right_press.button_index = MOUSE_BUTTON_RIGHT
	_view.row_slot(ROCK)._gui_input(right_press)
	_view._menu.hide()
	var still_one := _selected() == [ROCK]
	_view._gui_input(press)
	var box_starts := _view._marquee
	_view._gui_input(release)
	_check.call(still_one and box_starts and _selected().is_empty(),
			"select: a wheel turn or a right press over a row doesn't swallow the next click on empty space")
	_view.rebuild()


## Drops through the slots' own _drop_data, MockItems answering inside each call.
func _test_drops() -> void:
	var sack_id := "worn:%d" % SACK
	var hammer := _handle(E, _it["hammer"])
	var bag := _handle(SE, _it["bag_canvas"])
	var stone := _handle(E, _it["rock"])
	var slot := _view.group_slot(sack_id, 1)
	var data: Variant = _view.row_slot(hammer)._get_drag_data(Vector2.ZERO)
	_check.call(slot._can_drop_data(Vector2.ZERO, data), "inspect: a ground item can go into a pocket")
	slot._drop_data(Vector2.ZERO, data)
	var row := _carried(hammer)
	_check.call(row.size() == 5 and row[2] == SACK and row[3] == 1 and row[4] == 0 and not _has_handle(E, hammer)
			and _actions.pending_count() == 0 and _view.status == "",
			"inspect: ground -> worn sack, pocket 2: taken, then put in (%s %s)" % [row, _view.status])
	_view.rebuild()
	_view.group_slot(sack_id, 0)._drop_data(Vector2.ZERO, _view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO))
	row = _carried(BOTTLE)
	_check.call(row.size() == 5 and row[2] == SACK and row[3] == 0 and _carried(WATER)[2] == BOTTLE,
			"inspect: pocket 2 -> pocket 1 of the same sack (its contents go along)")
	_view.rebuild()
	_view.column_slot("nearby")._drop_data(Vector2.ZERO, _view.row_slot(ROCK)._get_drag_data(Vector2.ZERO))
	_check.call(_carried(ROCK).is_empty() and _has_handle(P, ROCK), "inspect: sack -> nearby: dropped on your square")
	_view.rebuild()
	var into := _view.row_slot(bag)
	data = _view.row_slot(hammer)._get_drag_data(Vector2.ZERO)
	_check.call(into._can_drop_data(Vector2.ZERO, data) and _view.drop(data, into.target) == "put" and _carried(hammer).is_empty()
			and not _has_handle(SE, hammer), "inspect: carried -> the sack on the ground: put in")
	_view.rebuild()
	_check.call(not _view.row_slot(WATER)._can_drop_data(Vector2.ZERO, _view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO))
			and not _view.column_slot("nearby")._can_drop_data(Vector2.ZERO, {"inspect_uid": str(ROCK), "type": 1})
			and not _view.column_slot("nearby")._can_drop_data(Vector2.ZERO, null)
			and not _view.group_slot("nearby", P)._can_drop_data(Vector2.ZERO, _view.row_slot(ROCK)._get_drag_data(Vector2.ZERO))
			and not _view.row_slot(BOTTLE)._can_drop_data(Vector2.ZERO, _view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO))
			and not _view.group_slot(sack_id, 0)._can_drop_data(Vector2.ZERO, _view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO)),
			"inspect: no drop on a non-container row, bad data, where it already is or itself")
	_view.rebuild()
	var empty_in := func(slot: InspectSlot) -> bool:
		return slot != null and slot.find_children("*", "Label", true, false).any(
				func(l: Label) -> bool: return l.text.strip_edges() == "(empty)")
	_check.call(empty_in.call(_view.group_slot("hands", "off")) and empty_in.call(_view.group_slot("hands", "main")),
			"inspect: an empty hand's \"(empty)\" line is in that hand's own drop slot (a drop on it goes to that hand, "
			+ "not the column's free hand)")
	_view.column_slot("hands")._drop_data(Vector2.ZERO, _view.row_slot(stone)._get_drag_data(Vector2.ZERO))
	row = _carried(stone)
	_check.call(row.size() == 5 and row[4] == Snapshot.CARRIED_WIELDED and row[2] == 0, "inspect: ground -> hands: into the main hand")
	_test_hold_drops(stone, sack_id)
	_view.rebuild()
	_view.group_slot("hands", "main")._drop_data(Vector2.ZERO, _view.row_slot(bag)._get_drag_data(Vector2.ZERO))
	_check.call(_view.status.begins_with("Your hand is full") and _view.find_children("*", "Label", true, false).any(
			func(l: Label) -> bool: return l.visible and l.text == _view.status) and _has_handle(SE, bag),
			"inspect: a refusal shows CDDA's reason (%s)" % _view.status)
	_hands.refused.emit("mouse", {}, "Not for this view.")
	_check.call(_view.status.begins_with("Your hand is full"), "inspect: other hands' refusals aren't shown")


## Carried items dragged onto a hand are held there (Hands.hold: CDDA's wield / off-hand hold); a held one goes to
## the other hand when that one is free, a full hand refuses (a swap puts nothing away); onto the column: the free
## hand, nothing new for one in a hand already; the off-hand item onto its own pocket is put away (out of the
## hand, still there). After it: the stone wielded, the bottle in the sack's first pocket.
func _test_hold_drops(stone: int, sack_id: String) -> void:
	var drag := func(uid: int, key: Variant) -> String:
		_view.rebuild()
		var d: Variant = _view.row_slot(uid)._get_drag_data(Vector2.ZERO)
		if key == null:
			return _view.drop(d, _view.column_slot("hands").target)
		return _view.drop(d, {"kind": "group", "column": "hands", "key": key})
	var flags := func(uid: int) -> int:
		var r := _carried(uid)
		return int(r[4]) if r.size() == 5 else -1
	_view.rebuild()
	_check.call(not _view.column_slot("hands")._can_drop_data(Vector2.ZERO, _view.row_slot(stone)._get_drag_data(Vector2.ZERO))
			and not _view.group_slot("hands", "main")._can_drop_data(Vector2.ZERO, _view.row_slot(stone)._get_drag_data(Vector2.ZERO)),
			"inspect: the wielded item onto the hands or its own hand: nothing to do")
	var to_off: String = drag.call(stone, "off")
	var off_ok: bool = flags.call(stone) == Snapshot.CARRIED_OFFHAND and _view.status == ""
	var to_main: String = drag.call(stone, "main")
	_check.call(to_off == "hold" and off_ok and to_main == "hold" and flags.call(stone) == Snapshot.CARRIED_WIELDED
			and _actions.pending_count() == 0, "inspect: a held item goes to the other hand when that one is free, and back")
	var bottle: String = drag.call(BOTTLE, null)
	var row := _carried(BOTTLE)
	_check.call(bottle == "hold" and row[4] == Snapshot.CARRIED_OFFHAND and row[2] == SACK and row[3] == 0 and _carried(WATER)[2] == BOTTLE,
			"inspect: carried -> hands: into the free hand (the off hand; it stays in its pocket) (%s)" % [row])
	var swap: String = drag.call(BOTTLE, "main")
	var full_main: bool = _view.status.begins_with("Your hand is full") and flags.call(BOTTLE) == Snapshot.CARRIED_OFFHAND \
			and flags.call(stone) == Snapshot.CARRIED_WIELDED
	var back: String = drag.call(stone, "off")
	_check.call(swap == "hold" and back == "hold" and full_main and _view.status == "Your off hand is full."
			and flags.call(stone) == Snapshot.CARRIED_WIELDED and _actions.pending_count() == 0,
			"inspect: into a full hand: sent, CDDA's refusal shown, nothing put away (%s %s %s %s)" % [swap, back, full_main, _view.status])
	_view.rebuild()
	var away := _view.drop(_view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO), {"kind": "group", "column": sack_id, "key": 0})
	row = _carried(BOTTLE)
	_check.call(away == "put" and row[4] == 0 and row[2] == SACK and row[3] == 0 and _actions.pending_count() == 0 and _view.status == "",
			"inspect: the off-hand item onto its own pocket: put away, out of the hand (%s %s)" % [away, row])


## Active items (the bridge's item::active, the 9th item_states column): their rows glow yellow; up to MAX_PINNED of
## those outside the hands are listed again in the Active list in the fixed strip, rows acting on the same item; an
## older bridge's state (no such column) or 0 is not active.
func _test_active(data: Variant) -> void:
	var d: Dictionary = (data as Dictionary).duplicate(true)
	var items := [[PACK, _it["backpack"], 0, -1, Snapshot.CARRIED_WORN], [600, _it["hammer"], 0, -1, Snapshot.CARRIED_WIELDED]]
	for i in 11:
		items.append([PACK + 10 + i, _it["rock"], PACK, 0, 0])
	(d["player"] as Dictionary)["items"] = items
	var big := Snapshot.from_data(d)
	var on := PackedInt32Array([0, -1, -1, 0, 0, -1, -1, 1])
	var states := {600: on}   # the wielded one: in sight in its hand already, not listed again
	for i in 11:
		states[PACK + 10 + i] = on
	states[PACK + 10] = PackedInt32Array([0, -1, -1, 0, 0, -1, -1])   # an older bridge: not active
	states[PACK + 11] = PackedInt32Array([0, -1, -1, 0, 0, -1, -1, 0])   # off
	big.item_states = states
	var keep := _world.snapshot
	_world.snapshot = big
	_view.open()   # shown: the right-click menu pops up only in a visible view
	var lit := PACK + 12
	var pins: Array = _view._pin_slots.keys()
	pins.sort()
	var want := range(PACK + 12, PACK + 12 + InspectView.MAX_PINNED)
	var panel := _view._hands_box.find_child("Active", false, false)
	var more := panel != null and panel.find_children("*", "Label", true, false).any(
			func(l: Label) -> bool: return l.text == "... and 1 more")
	var glows := _view.row_slot(lit).get_node_or_null("Glow") != null and _view.row_slot(600).get_node_or_null("Glow") != null \
			and _view.row_slot(PACK + 10).get_node_or_null("Glow") == null and _view.row_slot(PACK + 11).get_node_or_null("Glow") == null
	var pin: InspectSlot = _view._pin_slots.get(lit)
	_check.call(pins == want and more and glows and pin != null and panel.is_ancestor_of(pin)
			and pin.get_node_or_null("Glow") != null and not _view._box.is_ancestor_of(pin),
			"active: rows glow; the first %d outside the hands listed again in the strip, the rest counted (%s, %s %s)"
			% [InspectView.MAX_PINNED, pins, more, glows])
	var data_: Variant = pin._get_drag_data(Vector2.ZERO) if pin != null else null
	var right := _button(true)
	right.button_index = MOUSE_BUTTON_RIGHT
	right.position = Vector2(7, 5)
	if pin != null:   # laid out by hand (no frame runs here): the pinned row apart from the item's own
		pin.global_position = Vector2(400, 20)
		_view.row_slot(lit).global_position = Vector2(0, 300)
		pin._gui_input(right)
	var at_pin: bool = pin != null and _view.menu_at == Vector2i(pin.get_screen_transform() * right.position) \
			and pin.get_screen_transform() != _view.row_slot(lit).get_screen_transform()
	var texts: Array = _view.menu_buttons().map(func(b: Button) -> String: return b.text)
	_view._menu.hide()
	var shown: bool = pin != null and pin.get_theme_stylebox("panel") == _view._sel_style
	_check.call(data_ is Dictionary and data_["inspect_uid"] == lit and _selected() == [lit] and shown and at_pin
			and texts.slice(0, 2) == ["Hold in left hand", "Hold in right hand"],
			"active: a pinned row drags, selects and right-clicks as the item itself, the menu at it (%s %s %s %s %s)"
			% [_selected(), texts, shown, at_pin, [_view.menu_at, pin.get_screen_transform() * right.position if pin != null else null]])
	_view.clear_selection()
	_world.snapshot = keep
	_view.rebuild()
	_view.close()
	_check.call(_view._pin_slots.is_empty() and _view._hands_box.find_child("Active", false, false) == null,
			"active: none active, no Active list")


## The hands strip: both hands above the columns, in no scroll (always in sight), the left hand first (the off hand,
## or the main one when that is the left); Hold in left / right hand in the menu and the bar for one item, a hand
## holding it left out; CDDA's refusal shown under that hand. (Last: it leaves an item in the off hand.)
func _test_strip() -> void:
	_world.apply_snapshot(_snap)   # MockItems' world again (the gun mods test showed its own)
	_actions.on_snapshot(_snap)
	_view.main_on_left = Callable()
	_view.open()   # (shown: the bar's buttons count only when visible)
	var hs := _view.column_slot("hands")
	var in_strip := hs != null and _view._hands_box.is_ancestor_of(hs) and not _view._box.is_ancestor_of(hs)
	var no_scroll := hs != null
	var p: Node = hs
	while p != null and p != _view:
		no_scroll = no_scroll and not p is ScrollContainer
		p = p.get_parent()
	var off := _view.group_slot("hands", "off")
	var main := _view.group_slot("hands", "main")
	var right_handed := off != null and main != null and off.get_parent() == main.get_parent() and off.get_index() < main.get_index()
	_view.main_on_left = func() -> bool: return true
	_view.rebuild()
	var lefty: bool = _view.group_slot("hands", "main").get_index() < _view.group_slot("hands", "off").get_index() \
			and _view._hand_target("left")["key"] == "main" and _view._hand_target("right")["key"] == "off"
	_view.main_on_left = Callable()
	_view.rebuild()
	lefty = lefty and _view._hand_target("left")["key"] == "off"
	var held := _wielded()
	var held_in := held < 0 or _view.group_slot("hands", "main").is_ancestor_of(_view.row_slot(held))
	_check.call(in_strip and no_scroll and right_handed and lefty and held_in,
			"strip: the hands sit above the columns in no scroll, left hand first (the off hand; a left-hander's main) (%s)"
			% [[in_strip, no_scroll, right_handed, lefty, held_in]])
	var free: Array = []   # carried, in no hand, not worn, with a row
	for r in _hands.picker.carried():
		if not r.is_wielded() and not r.is_off_hand() and not r.is_worn() and _view.row_slot(r.uid) != null:
			if r.parent != 0:
				free.push_front(r.uid)   # first: one in a pocket (it stays there when held)
			else:
				free.append(r.uid)
	if free.size() < 2:
		_check.call(false, "strip: two carried items to hold (%s)" % [free])
		return
	var a: int = free[0]
	var b: int = free[1]
	_view.select_only(a)
	var texts: Array = _view.menu_buttons().map(func(x: Button) -> String: return x.text)
	var bar := _bar_buttons()
	var off_free := not _hands.picker.carried().any(func(r: ItemRef) -> bool: return r.is_off_hand())
	var went := _view.hold_in("left") if off_free else "busy"
	var in_off := _carried(a).size() == 5 and int(_carried(a)[4]) & Snapshot.CARRIED_OFFHAND != 0
	_view.rebuild()
	# CDDA keeps it in its pocket (parent unchanged): listed in the off hand all the same, and only there
	in_off = in_off and _carried(a)[2] != 0 and _view.group_slot("hands", "off").is_ancestor_of(_view.row_slot(a))
	_view.select_only(a)
	var after: Array = _view.menu_buttons().map(func(x: Button) -> String: return x.text)
	_check.call(texts.slice(0, 2) == ["Hold in left hand", "Hold in right hand"] and bar.has("Hold in left hand")
			and bar.has("Hold in right hand") and went == "hold" and in_off and _view.status == ""
			and not "Hold in left hand" in after and "Hold in right hand" in after,
			"strip: Hold in left hand puts one selected item into the left (off) hand; it isn't offered again (%s %s %s %s)"
			% [texts, went, after, [bar.keys(), in_off, _view.status]])
	_view.select_only(b)
	var again := _view.hold_in("left")   # the off hand is full now: CDDA says so
	_view.rebuild()
	var note := _view.group_slot("hands", "off").find_child("Refused", true, false) as Label
	var none := _view.group_slot("hands", "main").find_child("Refused", true, false) == null
	_check.call(again == "hold" and note != null and note.text == "Your off hand is full." and none
			and _view.status == "Your off hand is full." and int(_carried(b)[4]) & Snapshot.CARRIED_OFFHAND == 0,
			"strip: CDDA's refusal shows under that hand (%s %s)" % [again, note.text if note != null else "no note"])
	_view._hand_why.clear()
	_view._to_hand("main", a)   # as if a hold of `a` into the main hand were waiting, then one of `b` was sent
	_view._to_hand("off", b)
	_view._on_refused(InspectView.HAND, {"item": _ref(a)}, "Late answer.")
	_view.rebuild()
	var late := _view.group_slot("hands", "main").find_child("Refused", true, false) as Label
	_check.call(late != null and late.text == "Late answer."
			and _view.group_slot("hands", "off").find_child("Refused", true, false) == null,
			"strip: a refusal that comes late shows under the hand its item was sent to")
	_view.clear_selection()
	_view.close()
	_view.open()
	_check.call(_view.group_slot("hands", "off").find_child("Refused", true, false) == null
			and _view.group_slot("hands", "main").find_child("Refused", true, false) == null,
			"strip: reopening clears the old refusal")
	_view.close()


## The carried item `uid` as an ItemRef (Hands' refusals carry one), null if not carried.
func _ref(uid: int) -> ItemRef:
	for r in _hands.picker.carried():
		if r.uid == uid:
			return r
	return null


## Dragging a selected row moves the whole selection, one item after another. After _test_drops: the bottle (with
## its water) in the sack's first pocket, the stone in the backpack, a ground rock in the main hand, ROCK on your
## square, the canvas bag on the ground south-east (left there for _test_pending).
func _test_many() -> void:
	var stone := _wielded()
	var sack_id := "worn:%d" % SACK
	var p2 := {"kind": "group", "column": sack_id, "key": 1}   # pocket 2: no group shown while it is empty
	_view.rebuild()
	_click(BOTTLE)
	_click(WATER, false, true)
	_click(ROCK, false, true)
	var data: Variant = _view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO)
	var preview := _view.drag_preview(_view.row_slot(BOTTLE).row)
	_check.call(data is Dictionary and (data["inspect_many"] as Array).size() == 3
			and (preview.get_child(0) as Label).text == "3 items", "many: a selected row drags the selection (%s)" % [data])
	preview.free()
	_view.drop(data, p2)
	var b := _carried(BOTTLE)
	var w := _carried(WATER)
	var r := _carried(ROCK)
	_check.call(b.size() == 5 and b[2] == SACK and b[3] == 1 and w.size() == 5 and w[2] == BOTTLE and r.size() == 5
			and r[2] == SACK and r[3] == 1 and _view.status == "" and _view.batch_left() == 0
			and not _view._head.text.begins_with("Moving"),
			"many: into pocket 2: the bottle (its water along) and the rock from the ground (%s %s %s %s)"
			% [b, w, r, _view.status])
	_view.rebuild()
	_click(stone)
	_click(BOTTLE, false, true)
	_view.drop(_view.row_slot(stone)._get_drag_data(Vector2.ZERO), p2)
	var s := _carried(stone)
	_check.call(stone > 0 and s.size() == 5 and s[2] == SACK and _view.status.begins_with("1 of 2 done.")
			and _view.status.contains(InspectView.CANT), "many: one is already there, the other goes; the status counts (%s)"
			% _view.status)
	_view.rebuild()
	_click(BOTTLE)
	_click(ROCK, false, true)
	data = _view.row_slot(BOTTLE)._get_drag_data(Vector2.ZERO)
	_check.call(not _view.can_drop(data, p2)
			and _view.column_slot("nearby")._can_drop_data(Vector2.ZERO, data)
			and not _view.column_slot("nearby")._can_drop_data(Vector2.ZERO, {"inspect_many": [[BOTTLE, "x"]]})
			and not _view.column_slot("nearby")._can_drop_data(Vector2.ZERO, {"inspect_many": range(300).map(
				func(i: int) -> Array: return [i, 1])}),
			"many: no drop where none can go, or with bad or too long data")
	_actions.backend = Silent.new()   # drops are sent and never answered: the next waits
	_view.column_slot("nearby")._drop_data(Vector2.ZERO, data)
	_check.call(_actions.pending(BOTTLE) == "drop" and _actions.pending(ROCK) == "" and _view.batch_left() == 2
			and _view._head.text.begins_with("Moving 1 of 2"), "many: the second waits for the first (%s)" % _view._head.text)
	_actions.refused.emit(_hands.picker.by_uid(BOTTLE), "drop", "No room.")
	_actions.clear()
	_view._process(0.0)
	_check.call(_actions.pending(ROCK) == "drop" and _view.batch_left() == 1 and _view.status == "",
			"many: when the first is judged, the next goes")
	_actions.refused.emit(_hands.picker.by_uid(ROCK), "drop", "No room.")
	_actions.clear()
	_view._process(0.0)
	_check.call(_view.batch_left() == 0 and _view.status == "0 of 2 done. No room." and _carried(BOTTLE).size() == 5,
			"many: refusals are counted at the end (%s)" % _view.status)
	_actions.backend = _mock
	_view.clear_selection()


## The bar's buttons act on the selection. After _test_many: ROCK, the bottle (with its water) and the stone from
## the ground in the sack's second pocket.
func _test_bar() -> void:
	var stone := _carried_in(SACK, _it["rock"], ROCK)
	_view.rebuild()
	var bar := _bar_buttons()
	_check.call(bar.is_empty(), "bar: hidden with nothing selected (%s)" % [bar.keys()])
	_click(ROCK)
	_click(stone, false, true)
	bar = _bar_buttons()
	_check.call(bar.has("Drop here") and bar.has("Into the canvas sack") and bar.has("Unload") and bar.has("Clear")
			and not bar.has("Stop"), "bar: shown for a selection, with a button per worn container (%s)" % [bar.keys()])
	(bar["Drop here"] as Button).pressed.emit()
	_check.call(_has_handle(P, ROCK) and _has_handle(P, stone) and _view.status == "", "bar: Drop here drops them all")
	_view.rebuild()
	(_bar_buttons()["Into the canvas sack"] as Button).pressed.emit()
	_check.call(_carried(ROCK).size() == 5 and _carried(ROCK)[2] == SACK and _carried(stone).size() == 5
			and _carried(stone)[2] == SACK, "bar: Into the sack takes them from the ground and puts them in, one by one")
	_view.rebuild()
	(_bar_buttons()["Unload"] as Button).pressed.emit()
	_check.call(_view.status.begins_with("0 of 2 done.") and _view.status.contains("isn't loaded"),
			"bar: Unload; CDDA's refusals counted (%s)" % _view.status)
	_check.call(_view.act("into", "nearby") == "" and _view.act("into", "worn:1") == "" and _view.act("nope") == "",
			"bar: 'into' only takes a worn container's column")
	_actions.backend = Silent.new()
	_view.act("drop")
	bar = _bar_buttons()
	_check.call(bar.has("Stop") and _view.batch_left() == 2, "bar: Stop shows while a batch runs")
	(bar["Stop"] as Button).pressed.emit()
	_actions.refused.emit(_hands.picker.by_uid(ROCK), "drop", "No room.")
	_actions.clear()
	_view._process(0.0)
	_check.call(_view.batch_left() == 0 and _actions.pending(stone) == "" and not _bar_buttons().has("Stop"),
			"bar: Stop leaves the rest where they are")
	_actions.clear()
	_view.act("drop")
	_check.call(_view._batch_target == {"kind": "group", "column": "nearby", "key": P} and _view.batch_left() == 2,
			"bar: Drop here keeps the square it started on (%s)" % [_view._batch_target])
	_hands.picker.reach = func() -> Variant: return E   # walked a square on
	_view._process(0.0)
	_hands.picker.reach = Callable()
	_check.call(_view.batch_left() == 0 and _view.status.begins_with("Stopped: you moved") and _actions.pending(stone) == "",
			"bar: walking away stops a batch; the rest stay (%s)" % _view.status)
	_actions.clear()
	_view.act("drop")
	_view.on_game_state("running")
	var kept := _view.batch_left()
	_view.on_game_state("ended")
	_check.call(kept == 2 and _view.batch_left() == 0 and _view.status.begins_with("Stopped: the game"),
			"bar: a batch stops when the game stops running")
	_actions.clear()
	_actions.backend = _mock
	(_bar_buttons()["Clear"] as Button).pressed.emit()
	_check.call(_view.selection.is_empty() and _bar_buttons().is_empty(), "bar: Clear selects none and hides it")


## The selection bar's visible buttons by text ({} when the bar is hidden).
func _bar_buttons() -> Dictionary:
	var out := {}
	var bar: Control = _view._bar
	if not bar.visible:
		return out
	for b: Button in bar.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.is_queued_for_deletion():
			out[b.text] = b
	return out


## The uid of the first carried item of `type` in container `parent` other than `not_uid`, -1 if none.
func _carried_in(parent: int, type: int, not_uid: int) -> int:
	var c := _snap.carried
	for i in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if c[i + 2] == parent and c[i + 1] == type and c[i] != not_uid:
			return c[i]
	return -1


## The uid of the item in the main hand, -1 if none.
func _wielded() -> int:
	var c := _snap.carried
	for i in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if (c[i + 4] & Snapshot.CARRIED_WIELDED) != 0:
			return c[i]
	return -1


## An action in flight greys its row, which can't be dragged then.
func _test_pending() -> void:
	_actions.backend = Silent.new()
	var bag := _handle(SE, _it["bag_canvas"])
	var ref := _hands.picker.by_uid(bag)
	_check.call(ref != null and _actions.take(ref, "pack") and _actions.pending(bag) == "take", "inspect: an action in flight")
	_check.call(InventoryModel.find_row(_cols(), bag)["pending"] and not InventoryModel.find_row(_cols(), WATER)["pending"],
			"inspect: the model marks it pending")
	_view.rebuild()
	var slot := _view.row_slot(bag)
	_check.call(slot != null and slot.modulate == InspectView.PENDING and slot._get_drag_data(Vector2.ZERO) == null
			and not _view.column_slot("nearby")._can_drop_data(Vector2.ZERO, {"inspect_uid": bag, "type": _it["bag_canvas"]}),
			"inspect: its row is greyed and doesn't drag")
	_actions.clear()
	_actions.backend = _mock


## Tab opens (when allowed) and closes, Esc closes; the mouse mode comes back.
func _test_toggle() -> void:
	_view.close()
	var mode := _mode
	mode[0] = Input.MOUSE_MODE_CAPTURED
	var seen: Array = []
	_view.opened.connect(func() -> void: seen.append("opened"))
	_view.closed.connect(func() -> void: seen.append("closed"))
	var tab := InputActions.slots(&"inspect")[0].duplicate() as InputEvent
	if tab is InputEventKey:
		(tab as InputEventKey).pressed = true
	_check.call(not _view.handle_key(tab, false) and not _view.visible, "inspect: Tab does nothing when not allowed")
	_check.call(_view.handle_key(tab, true) and _view.visible and mode[0] == Input.MOUSE_MODE_VISIBLE and seen == ["opened"],
			"inspect: Tab opens it and shows the mouse")
	_check.call(_view.handle_key(tab, true) and not _view.visible and mode[0] == Input.MOUSE_MODE_CAPTURED
			and seen == ["opened", "closed"], "inspect: Tab closes it and the mouse mode comes back")
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	_check.call(not _view.handle_key(esc), "inspect: Esc does nothing while closed")
	_view.handle_key(tab)
	_check.call(_view.handle_key(esc) and not _view.visible and mode[0] == Input.MOUSE_MODE_CAPTURED, "inspect: Esc closes it")
	# without keys (the VR panel): the Close button, and ui_cancel like Esc
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	var other := InputEventAction.new()
	other.action = &"ui_accept"
	other.pressed = true
	var closed_ignores := not _view.handle_key(cancel)
	_view.handle_key(tab)
	var by_action := not _view.handle_key(other) and _view.visible and _view.handle_key(cancel) and not _view.visible
	_view.handle_key(tab)
	_view.close_button.pressed.emit()
	_check.call(closed_ignores and by_action and not _view.visible and _view.close_button.text == "Close",
			"inspect: ui_cancel and the Close button close it without a keyboard")


## G2: the top line's carried weight and volume bars follow the character sheet (CharacterData.carry).
func _test_carry() -> void:
	var cd := CharacterData.new()
	_view.character = cd
	var box := _view.find_child("Carry", true, false) as HBoxContainer
	var hidden_at_first := box != null and not box.visible
	cd.set_sheet({"ok": true, "weight_g": 1290, "weight_max_g": 49000, "volume_ml": 250, "volume_max_ml": 35510})
	_check.call(hidden_at_first and box.visible and box.get_child_count() == 2,
			"inspect: the carried weight and volume bars show once the sheet has them")
	_view.character = null
	_check.call(not box.visible and cd.changed.get_connections().is_empty(),
			"inspect: no character data, no bars, nothing left connected")

## F1, gun modification on the flat screen: the gun wielded and a gunmod in the off hand make E's pair (GunModFit);
## CDDA's `fits` gives the odds or the reason; the Tab view lists the gun's mods under it (a "Take off" button and
## right-click entry, none on an irremovable one), a drop of the mod on the gun's row (or a mod's) fits it, never in a
## drag of several or of a non-mod; take-off sends the mod's handle; a refusal shows on the status line. The mock
## tables have no gunmods: the rock's entry plays one for this test.
func _test_gun_mods(data: Variant) -> void:
	const GUN := 600
	const MOD := 601
	const ON := 602
	const FIXED := 603
	var hammer: int = _it["hammer"]
	var rock: int = _it["rock"]
	var rock_def := _tables.def_at("itype", rock)
	var saved := rock_def.gunmod_location
	rock_def.gunmod_location = "rail"
	var d: Dictionary = (data as Dictionary).duplicate(true)
	(d["player"] as Dictionary)["items"] = [[GUN, hammer, 0, -1, Snapshot.CARRIED_WIELDED],
			[MOD, rock, 0, -1, Snapshot.CARRIED_OFFHAND]]
	(d["player"] as Dictionary)["wielded_gun"] = {"type": hammer, "faults": [],
			"mods": [[ON, rock, "rail", 0], [FIXED, rock, "sights", 1]], "fits": [[MOD, 1, 61, 8, ""]]}
	var s := Snapshot.from_data(d)
	_world.apply_snapshot(s)
	_actions.on_snapshot(s)
	var b := ModBackend.new()
	_actions.backend = b
	var gun := ItemRef.on_player(GUN, hammer, 0, -1, Snapshot.CARRIED_WIELDED, P)
	var mod := ItemRef.on_player(MOD, rock, 0, -1, Snapshot.CARRIED_OFFHAND, P)
	var pair := GunModFit.held_pair(gun, mod, s, _tables)
	var not_pairs := [GunModFit.held_pair(mod, gun, s, _tables), GunModFit.held_pair(gun, gun, s, _tables),
			GunModFit.held_pair(gun, null, s, _tables), GunModFit.held_pair(null, mod, s, _tables)]
	_check.call(s.is_valid() and pair.get("gun") == gun and pair.get("mod") == mod and not_pairs.all(
			func(p: Dictionary) -> bool: return p.is_empty()),
			"gun mods F1: E's pair is the wielded gun and a gunmod in the off hand, nothing else (%s)" % s.error)
	var fits0: Variant = s.player_gun.get("fits")
	var odds := GunModFit.fitting_line(s, MOD, "rock")
	var no_why := GunModFit.refusal(s, MOD, "hammer")
	s.player_gun["fits"] = [{"uid": MOD, "ok": false, "chance": 0, "risk": 0, "reason": "is too difficult for you to modify."}]
	var why := GunModFit.refusal(s, MOD, "hammer")
	s.player_gun["fits"] = []
	_check.call(odds == "Fitting the rock: 61% (8% risk of damage)." and no_why == "" and why
			== "Your hammer is too difficult for you to modify." and GunModFit.refusal(s, MOD, "hammer") == ""
			and GunModFit.fitting_line(s, MOD, "rock") == "Fitting the rock.",
			"gun mods F1: CDDA's fits give the odds or its reason; not listed: CDDA decides (%s / %s)" % [odds, why])
	s.player_gun["fits"] = fits0
	_view.visible = true
	_view.rebuild()
	var hands_col := InventoryModel.find_column(_view.cols, "hands")
	var main_uids := _uids(_group(hands_col, "main"))
	var on_row: Dictionary = _view._rows_by_uid.get(ON, {})
	var fixed_row: Dictionary = _view._rows_by_uid.get(FIXED, {})
	_check.call(main_uids == [GUN, ON, FIXED] and _uids(_group(hands_col, "off")) == [MOD] and on_row.get("mod_of") == GUN
			and not on_row.has("item") and str(fixed_row.get("note", "")).contains("can't be taken off")
			and _view._mod_buttons.has(ON) and not _view._mod_buttons.has(FIXED) and _view.tick_box(ON) == null
			and InventoryModel.find_row(_cols(), ON).is_empty(),
			"gun mods F1: the Tab view lists the gun's mods under it, Take off on each but an irremovable one (%s)" % [main_uids])
	var gun_target := {"kind": "row", "column": "hands", "row": _view._rows_by_uid[GUN]}
	var mod_target := {"kind": "row", "column": "hands", "row": on_row}
	var drag := {"inspect_uid": MOD, "type": rock}
	_check.call(_view.plan(drag, gun_target)["do"] == "fit" and _view.plan(drag, mod_target)["do"] == "fit"
			and _view.plan(drag, gun_target, false)["do"] == "none"
			and _view.plan({"inspect_uid": GUN, "type": hammer}, gun_target)["do"] == "none"
			and _view.drag_data(on_row) == null,
			"gun mods F1: a gunmod dropped on the gun (or a mod on it) fits; not in a drag of several, nor the gun itself")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	_view.row_input(on_row, right)
	var menu := _view._menu_buttons.duplicate()
	_view.row_input(fixed_row, right)
	var fixed_menu := _view._menu_buttons.duplicate()
	_check.call(menu.size() == 1 and menu[0] == _view._mod_buttons[ON] and fixed_menu.is_empty() and _view.selection.is_empty(),
			"gun mods F1: right-click on a mod's row offers Take off (none on an irremovable one), selects nothing")
	var dropped := _view.drop(drag, gun_target)
	var add_call: bool = b.calls.size() == 1 and (b.calls[0] as Array).slice(0, 5) == ["mod_add", float(MOD), float(rock),
			float(GUN), float(hammer)]
	var fit_status := _view.status
	_view.row_input(on_row, right)
	_view.menu_pick(0)   # the menu's Take off
	var off_call: bool = b.calls.size() == 2 and (b.calls[1] as Array).slice(0, 5) == ["mod_remove", float(ON), float(rock),
			float(GUN), float(hammer)]
	var fixed := _view.take_off(FIXED)
	_check.call(dropped == "mod_add" and add_call and fit_status == "Fitting the rock: 61% (8% risk of damage)." and off_call
			and fixed == "" and _view.status == "The rock can't be taken off." and b.calls.size() == 2,
			"gun mods F1: the drop sends mod_add, Take off sends mod_remove; an irremovable one isn't sent (%s)" % [b.calls])
	_actions.on_events([{"kind": "item_result", "detail": int(b.calls[0][5]), "amount": 0,
			"text": "Your hammer is not a gun."}])
	_check.call(_view.status == "Your hammer is not a gun.",
			"gun mods F1: CDDA's refusal of a fit shows on the Tab view's status line (%s)" % _view.status)
	_view.visible = false
	_actions.backend = _mock
	rock_def.gunmod_location = saved
