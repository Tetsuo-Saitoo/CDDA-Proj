class_name ItemActions
extends Node
## Blocks E6 / L2 / L8: the one-item actions (take, put, drop, unload, reload, clear a jam, throw, pour, hold, consume, fit or take off a gunmod) shared by the flat-screen hands and the VR hands,
## with no UI. Each goes out through a backend (LiveSession live, MockItems in mock mode) and is followed until a
## snapshot shows the item moved (finished) or still where it was (refused, with CDDA's message). The sim decides
## everything (contracts/bridge_api.md "Single items"): this only reads what later snapshots and message events
## say. While a take is in flight the world hides the item (hidden_changed), so a hand can show it held.
## Unload and reload change what is inside an item, which the snapshot shows only for carried items and not as
## round counts: they finish when the carried rows around the item change, are refused on CDDA's message, and
## otherwise (rounds topped up in place, an unload into the pack still running as an activity) finish at the
## timeout once the sim has had them for two snapshots without a refusal.
##
## Wiring: LiveSession.snapshot_ready -> on_snapshot, LiveSession.events_arrived -> on_events (mock mode:
## MockItems.changed -> on_snapshot, MockItems.message -> on_events([MockItems.message_event(text)])).

## Uids (-> true) of items in flight that lie in the world (not carried): the world hides them meanwhile.
signal hidden_changed(uids: Dictionary)
## The set of pending actions changed (sent, judged, cleared).
signal changed()
signal finished(item: ItemRef, op: String)
signal refused(item: ItemRef, op: String, reason: String)
## clear() forgot everything in flight (no finished / refused for any of it).
signal cleared()

const TIMEOUT_MS := 5000
const MAX_PENDING := 32
const MAX_TEXT := 200
const MAX_MESSAGES := 8
const MAX_EVENTS := 4096           # the bridge's event queue
const M_INFO := 4                  # CDDA's game_message_type m_info: every refusal of the bridge's item actions
const HANDS := ["pack", "main", "off"]
const SPOT_MAX := 0.999
const MAX_SHELF := Snapshot.MAX_SHELF   # L8: a furniture shelf (WorldView.shelf_at's numbering); the bridge keeps 0..15
const NO_ANSWER := "No answer from the game."
const NOT_DONE := "Not done."
## Why an op wasn't done when nothing from the game says why (no reason in its item_result, no message from CDDA, or
## a backend without results): what didn't happen, never "that didn't work" (the user, 2026-12-21).
const NOT_DONE_BY_OP := {
	"take": "You couldn't pick that up.", "put": "It didn't go in.", "drop": "You couldn't put it down there.",
	"unload": "Nothing came out of it.", "reload": "Nothing was loaded.", "hold": "You couldn't hold that there.",
	"throw": "You couldn't throw that.", "pour": "Nothing was poured.", "clear": "The jam wasn't cleared.",
	"consume": "You didn't eat or drink it.", "mod_add": "The mod wasn't fitted.",
	"mod_remove": "The mod didn't come off.", "use": "It wasn't used.",
}
## Ops sent with a `tag` and judged by the bridge's `item_result` for it (contracts/events.md): done, or refused
## with its text (or the last message since, or the op's NOT_DONE_BY_OP line). The snapshot can still finish one
## early (the item gone), never refuse it; a sip of a bottle doesn't show there. On the live game every other op is
## tagged too (a backend with `next_item_tag`, LiveSession), so each refusal carries CDDA's reason.
const TAGGED_OPS := ["consume", "mod_add", "mod_remove", "use"]
## use: the longest method sent (the bridge's max_use_method_bytes).
const MAX_USE_METHOD := 64
const MAX_TAG := 2147483647
## Tags from here up: ItemPlacer counts its own from 1 on the same event stream.
const TAG_BASE := 1 << 30
## Ops judged by the carried rows around the item (see above).
const CONTENT_OPS := ["unload", "reload", "pour", "consume"]
## Ops whose result the snapshot may not show (rounds topped up, one unit of a stack thrown, a partial pour, a jam
## still being cleared, a sip of a bottle): no message after two looks is no refusal.
const QUIET_OK := ["unload", "reload", "throw", "pour", "clear", "consume"]
## Id-table itype categories of what CDDA eats, drinks or takes (comestibles; drinks are "food", pills "drugs").
const CONSUME_CATEGORIES := ["food", "drugs"]
## The main body parts first aid can be aimed at (consume's `part`: CDDA's ids, the bridge's list).
const PARTS := ["head", "torso", "arm_l", "arm_r", "leg_l", "leg_r"]

enum Where { STILL, MOVED, UNKNOWN }

## Anything with take_item / put_item / drop_item / unload_item / reload_item / clear_item / throw_item / pour_item /
## pour_into / hold_item / consume_item / mod_add_item / mod_remove_item (-> bool; a missing one refuses that op here) and queued_actions()
## (-> int): a LiveSession or a MockItems.
var backend: Object
## Returns the time in msec; Time.get_ticks_msec() when not set (tests set it).
var clock := Callable()
## () -> bool: CDDA is asking the player something (a popup, a list); a TAGGED_OPS op waits for its answer without
## timing out meanwhile (its clock starts again after). Not set: never asking.
var asking := Callable()

## uid -> {op, item (ItemRef copy), target, spot, sent_ms, seq, messages, info, looks, before, tag (TAGGED_OPS)}
var _pending := {}
var _tag := 0   # the last tag sent, TAG_BASE..MAX_TAG (0: none yet)
var _seq := 0   # seq of the newest snapshot seen
var _snap: Snapshot   # the newest snapshot seen (unload / reload compare against it)


## Takes `item` (lying on its square) into hand "pack", "main" or "off". L8: an item whose `parent` is set lies in
## that container on the same square (one level); the container is taken only from the item's own parent, and only
## while the newest snapshot lists it lying there (its itype from there). False when refused here (nothing sent).
func take(item: ItemRef, hand := "pack") -> bool:
	if not _ok_ref(item) or item.carried or not (hand in HANDS) or not ok_square(item.square):
		return false
	var args: Array = [float(item.uid), float(item.type), item.square, hand]
	if item.parent != 0:
		var ct := lying_type(_snap, item.parent, item.square)
		if item.parent == item.uid or ct <= 0:
			return false
		args.append_array([float(item.parent), float(ct)])   # only then: a backend without containers takes 4 args
	return _send("take", item, hand, Vector2(-1, -1), "take_item", args)


## L8: the itype of item `uid` lying on square `sq` as `snap`'s handles list it; 0 when it isn't listed there (or
## no snapshot).
static func lying_type(snap: Snapshot, uid: int, sq: Vector3i) -> int:
	if snap == null or uid <= 0 or not ok_square(sq):
		return 0
	var sm: Snapshot.Submap = snap.submaps.get(CddaCoords.ms_to_sm(sq))
	if sm == null:
		return 0
	var tile := tile_of(sq)
	var h := sm.handles
	for i in range(0, h.size() - Snapshot.HANDLE_STRIDE + 1, Snapshot.HANDLE_STRIDE):
		if h[i] == tile and h[i + 1] == uid:
			return int(h[i + 2])
	return 0


## Puts a carried `item` into `container` (carried, or lying in reach); `pocket` -1 = CDDA's pick.
func put(item: ItemRef, container: ItemRef, pocket := -1) -> bool:
	if not _ok_ref(item) or not item.carried or not _ok_ref(container) or container.uid == item.uid \
			or pocket < -1 or pocket > Snapshot.MAX_POCKET or not ok_square(container.square):
		return false
	return _send("put", item, container.duplicate_ref(), Vector2(-1, -1), "put_item",
			[float(item.uid), float(item.type), float(container.uid), float(container.type), container.square, pocket])


## Drops a carried `item` on `square`; `spot` (each 0..1 across the square, x east, y south) places it there,
## (-1, -1) none. `shelf` (0..MAX_SHELF, -1 none; L8) is the furniture shelf it goes on, kept only with a spot.
func drop(item: ItemRef, square: Vector3i, spot := Vector2(-1, -1), shelf := -1, cargo := false) -> bool:
	if not _ok_ref(item) or not item.carried or not ok_square(square) or is_nan(spot.x) or is_nan(spot.y) \
			or shelf < -1 or shelf > MAX_SHELF:
		return false
	if cargo:   # car storage: into the vehicle's cargo space on `square` (CDDA's room rule), never a spot or shelf
		var none := Vector2(-1, -1)
		return _send("drop", item, square, none, "drop_item", [float(item.uid), float(item.type), square, none, -1, true])
	if spot.x >= 0.0 and spot.y >= 0.0:
		spot = Vector2(clampf(spot.x, 0.0, SPOT_MAX), clampf(spot.y, 0.0, SPOT_MAX))
	else:
		spot = Vector2(-1, -1)
		shelf = -1
	var args: Array = [float(item.uid), float(item.type), square, spot]
	if shelf >= 0:
		args.append(shelf)   # only then: a backend without shelves takes the call as before
	return _send("drop", item, square, spot, "drop_item", args)


## Unloads `item` (carried, or lying in reach on its square): a gun gives its magazine whole, a magazine its
## rounds, to hand "pack", "main" or "off"; a loaded gunmod comes after the item itself, one per call.
func unload(item: ItemRef, hand := "pack") -> bool:
	if not _ok_ref(item) or not (hand in HANDS) or not ok_square(item.square):
		return false
	return _send("unload", item, hand, Vector2(-1, -1), "unload_item",
			[float(item.uid), float(item.type), item.square, hand])


## Reloads a carried `item` (gun or magazine) with `ammo` (a magazine or rounds, carried or lying in reach), as
## much as fits, into the first part CDDA's reload menu would offer (the item, the magazine in it, gunmods).
func reload(item: ItemRef, ammo: ItemRef) -> bool:
	if not _ok_ref(item) or not item.carried or not _ok_ref(ammo) or ammo.uid == item.uid \
			or not ok_square(ammo.square):
		return false
	return _send("reload", item, ammo.duplicate_ref(), Vector2(-1, -1), "reload_item",
			[float(item.uid), float(item.type), float(ammo.uid), float(ammo.type), ammo.square])


## Clears the jam of the wielded gun `item` (bridge op "clear": CDDA's mend of its gun_mechanical_simple fault,
## ~10 s a jam). Finished when the snapshot's wielded_gun faults change; the game refuses with a message when it
## isn't wielded, isn't jammed or can't be fixed. (Not `clear()`: that forgets everything in flight.)
func clear_jam(item: ItemRef) -> bool:
	if not _ok_ref(item) or not item.carried or not item.is_wielded():
		return false
	return _send("clear", item, null, Vector2(-1, -1), "clear_item", [float(item.uid), float(item.type)])


## The wielded gun's faults (Snapshot.player_gun) when `item` is what the player wields, else null.
static func gun_faults(snap: Snapshot, item: ItemRef) -> Variant:
	if snap == null or item == null:
		return null
	var row := carried_row(snap, item.uid, item.type)
	if row < 0 or (snap.carried[row * Snapshot.CARRIED_STRIDE + 4] & Snapshot.CARRIED_WIELDED) == 0 			or snap.player_gun.get("type") != item.type:
		return null
	return (snap.player_gun.get("faults", []) as Array).duplicate()


## Throws a carried, unworn `item` at `square` (one you see, on your level, in throw range, not your own): CDDA's
## throw, one unit of a stack.
func throw(item: ItemRef, square: Vector3i) -> bool:
	if not _ok_ref(item) or not item.carried or item.flags & Snapshot.CARRIED_WORN or not ok_square(square):
		return false
	if _snap != null and square == _snap.player_pos:
		return false
	return _send("throw", item, square, Vector2(-1, -1), "throw_item", [float(item.uid), float(item.type), square])


## Moves a carried, unworn `item` into hand "main" (CDDA's wield) or "off" (held in the off hand): the hand change
## of Hands.hand_over. Backend method hold_item(uid, type, hand) (MockItems and LiveSession have it; a backend
## without it refuses here and nothing is sent).
func hold(item: ItemRef, hand: String) -> bool:
	if not _ok_ref(item) or not item.carried or item.flags & Snapshot.CARRIED_WORN or not (hand in ["main", "off"]):
		return false
	return _send("hold", item, hand, Vector2(-1, -1), "hold_item", [float(item.uid), float(item.type), hand])


## Pours the liquid out of a carried `item` (a container, or the liquid in one) onto `square`: yours or one next
## to it, all of it.
func pour(item: ItemRef, square: Vector3i) -> bool:
	if not _ok_ref(item) or not item.carried or not ok_square(square):
		return false
	if _snap != null:
		var d := square - _snap.player_pos
		if d.z != 0 or absi(d.x) > 1 or absi(d.y) > 1:
			return false
	return _send("pour", item, square, Vector2(-1, -1), "pour_item", [float(item.uid), float(item.type), square])


## Pours the liquid out of a carried `item` into `container` (carried, or on or next to your square), as much as
## fits; `pocket` -1 = CDDA's pick.
func pour_into(item: ItemRef, container: ItemRef, pocket := -1) -> bool:
	if not _ok_ref(item) or not item.carried or not _ok_ref(container) or container.uid == item.uid \
			or pocket < -1 or pocket > Snapshot.MAX_POCKET or not ok_square(container.square):
		return false
	return _send("pour", item, container.duplicate_ref(), Vector2(-1, -1), "pour_into",
			[float(item.uid), float(item.type), float(container.uid), float(container.type), pocket])


## Eats, drinks or takes a carried `item` (a container: what is inside it) with CDDA's consume rules, no menu.
## Backend method consume_item(uid, type, tag) (LiveSession has it; a bridge without the op refuses there, and so
## here); judged by its item_result (TAGGED_OPS). `part` (one of PARTS, "" none; anything else refused here): first
## aid on that body part without CDDA's menu (CDDA refuses with why when nothing there needs it, or a broken or bionic
## limb); food, drink and pills ignore it. It goes to the backend as a 4th argument only when set, so backends
## without it (MockItems) still eat.
func consume(item: ItemRef, part := "") -> bool:
	if not _ok_ref(item) or not item.carried or (part != "" and not part in PARTS):
		return false
	return _send("consume", item, null, Vector2(-1, -1), "consume_item", [float(item.uid), float(item.type)],
			[part] if part != "" else [])


## Click-to-use (lead-combat): uses `item`, held in the main or off hand, by CDDA's own use (bridge op "use": food
## eaten, a book read, a tool's use run; its prompts real requests, its time and charges). `method` "": its main use
## (the first use its data lists); "menu": CDDA's menu of its uses; else one of its use ids (use_method_ok). Backend
## method use_item(uid, type, tag[, method]) (LiveSession has it); judged by its item_result (TAGGED_OPS): a refusal
## carries CDDA's reason.
func use(item: ItemRef, method := "") -> bool:
	if not _ok_ref(item) or not item.carried or method.length() > MAX_USE_METHOD \
			or (method != "" and not use_method_ok(method)):
		return false
	return _send("use", item, null, Vector2(-1, -1), "use_item", [float(item.uid), float(item.type)],
			[method] if method != "" else [])


## "menu", or a use id: letters, digits, _ and - (as the bridge checks).
static func use_method_ok(method: String) -> bool:
	for c in method:
		if not (c == "_" or c == "-" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")):
			return false
	return method != ""


## Gun modification by hand: fits the carried gunmod `mod` onto the wielded gun `gun` (bridge op "mod_add": CDDA's
## gunmod_add with that very mod, its questions real requests, its time). Backend method mod_add_item(uid, type, gun,
## gun_type, tag); judged by its item_result (TAGGED_OPS), or done early once the snapshot lists the mod on the gun.
## `vise` / `vise_type` (V3): the bench vise the gun is clamped in (its snapshot handle; Vise.odds: better odds), sent
## after the tag as mod_add_item(..., tag, vise, vise_type); 0, 0: none (the old call).
func mod_add(mod: ItemRef, gun: ItemRef, vise := 0, vise_type := 0) -> bool:
	if not _ok_ref(mod) or not mod.carried or not _ok_ref(gun) or not gun.carried or not gun.is_wielded() \
			or mod.uid == gun.uid:
		return false
	var named := vise != 0 or vise_type != 0
	if named and (vise <= 0 or vise >= Snapshot.MAX_UID or vise_type <= 0 or vise_type > Snapshot.MAX_ID
			or vise == mod.uid or vise == gun.uid):
		return false
	return _send("mod_add", mod, gun.duplicate_ref(), Vector2(-1, -1), "mod_add_item",
			[float(mod.uid), float(mod.type), float(gun.uid), float(gun.type)],
			[float(vise), float(vise_type)] if named else [])


## Takes the gunmod `mod_uid` (itype `mod_type`, one the snapshot's wielded_gun `mods` lists) off the wielded gun `gun`
## (bridge op "mod_remove": CDDA's removal, its question a real request; the mod goes to the pack, else the ground).
## Backend method mod_remove_item(uid, type, gun, gun_type, tag); judged by its item_result, or done early once the
## snapshot no longer lists it on the gun.
func mod_remove(mod_uid: int, mod_type: int, gun: ItemRef) -> bool:
	if not _ok_ref(gun) or not gun.carried or not gun.is_wielded():
		return false
	var mod := ItemRef.on_player(mod_uid, mod_type, gun.uid, -1, 0, gun.square)
	if not _ok_ref(mod) or mod.uid == gun.uid:
		return false
	return _send("mod_remove", mod, gun.duplicate_ref(), Vector2(-1, -1), "mod_remove_item",
			[float(mod_uid), float(mod_type), float(gun.uid), float(gun.type)])


## Whether the snapshot's wielded gun lists gunmod `uid` as installed; null when the snapshot sends no `mods` (an
## older bridge).
static func gun_has_mod(snap: Snapshot, uid: int) -> Variant:
	var mods: Variant = snap.player_gun.get("mods") if snap != null else null
	if not mods is Array:
		return null
	for m: Variant in mods:
		if m is Dictionary and (m as Dictionary).get("uid") == uid:
			return true
	return false


## True when carried `item` is something to eat, drink or take (CONSUME_CATEGORIES), or holds one: its contents
## are the carried rows under it in `snap` (depth first). A gun, a fuel can or an empty bottle is not.
static func consumable(item: ItemRef, snap: Snapshot, tables: IdTables) -> bool:
	return consumed_type(item, snap, tables) >= 0


## The itype a consume of `item` eats or drinks (consumable's rule): the item's own when it is food or drugs, else
## the first such thing carried inside it (a bottle's water); -1 for none. HandTip names it (the click's words).
static func consumed_type(item: ItemRef, snap: Snapshot, tables: IdTables) -> int:
	if item == null or tables == null:
		return -1
	if _eats(item.type, tables):
		return item.type
	if snap == null:
		return -1
	var c := snap.carried
	var inside := {item.uid: true}
	for i in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if inside.has(c[i + 2]) and c[i] != item.uid:
			inside[c[i]] = true
			if _eats(int(c[i + 1]), tables):
				return int(c[i + 1])
	return -1


static func _eats(t: int, tables: IdTables) -> bool:
	var d := tables.def_at("itype", t)
	return d != null and d.category in CONSUME_CATEGORIES


## The op in flight for `uid` ("take", "put", "drop", "unload", "reload", "clear", "throw", "pour", "consume",
## "mod_add", "mod_remove"), "" when none.
func pending(uid: int) -> String:
	return (_pending[uid] as Dictionary)["op"] if _pending.has(uid) else ""


func pending_count() -> int:
	return _pending.size()


## Messages kept for the action on `uid` (newest last).
func messages(uid: int) -> PackedStringArray:
	return PackedStringArray((_pending[uid] as Dictionary)["messages"]) if _pending.has(uid) else PackedStringArray()


## Uids (-> true) of items being taken from the world (an unload off the floor leaves its item shown).
func hidden() -> Dictionary:
	var out := {}
	for uid: int in _pending:
		var e: Dictionary = _pending[uid]
		if e["op"] == "take" and not (e["item"] as ItemRef).carried:
			out[uid] = true
	return out


## Forgets everything in flight (the game ended or was left). No finished/refused signals.
func clear() -> void:
	_pending.clear()
	_seq = 0
	_snap = null
	cleared.emit()
	hidden_changed.emit({})
	changed.emit()


## A new snapshot: judges what it can. An action is judged on the first snapshot newer than the one seen when it
## was sent, while the bridge's queue is empty: moved = finished; still there = refused when CDDA said why (an
## m_info message), otherwise on the next such snapshot (the first may have been taken before the action ran:
## LiveSession parses snapshots on a worker, so one can be in flight when the action goes out).
func on_snapshot(snap: Snapshot) -> void:
	if snap == null or not snap.is_valid():
		return
	_seq = snap.seq
	_snap = snap
	if _pending.is_empty() or _queued() > 0:
		return
	var done: Array = []   # [entry, reason ("" = finished)]
	for uid: int in _pending:
		var e: Dictionary = _pending[uid]
		if snap.seq <= e["seq"]:
			continue
		if e.get("result_done", false):
			done.append([e, ""])   # CDDA said done (its item_result); this newer snapshot shows it
			continue
		match _where(e, snap):
			Where.MOVED:
				done.append([e, ""])
			Where.STILL:
				if e.has("tag"):
					continue   # its item_result decides
				e["looks"] += 1
				e["seq"] = snap.seq   # a second look needs a newer snapshot
				if not (e["info"] as String).is_empty() or (e["looks"] >= 2 and not (e["op"] in QUIET_OK)):
					done.append([e, _reason(e)])
	_resolve(done)


## Message events (contracts/events.md) arriving while something is in flight are kept as possible reasons.
func on_events(events: Array) -> void:
	if _pending.is_empty():
		return
	var done: Array = []
	for i in mini(events.size(), MAX_EVENTS):
		var ev: Variant = events[i]
		if ev is Dictionary and (ev as Dictionary).get("kind") == "item_result":
			var r := _tagged_result(ev)
			if not r.is_empty():
				done.append(r)
			continue
		if not ev is Dictionary or (ev as Dictionary).get("kind") != "message":
			continue
		var t: Variant = (ev as Dictionary).get("text")
		if not t is String:
			continue
		var text := _clean(t)
		if text.is_empty():
			continue
		var ty: Variant = (ev as Dictionary).get("type")
		var info: bool = (ty is int and ty == M_INFO) or (ty is float and ty == float(M_INFO))
		for uid: int in _pending:
			var e: Dictionary = _pending[uid]
			var kept: Array = e["messages"]
			kept.append(text)
			if kept.size() > MAX_MESSAGES:
				kept.pop_front()
			if info:
				e["info"] = text
	_resolve(done)


## An item_result event for a TAGGED_OPS op in flight: [entry, reason ("" done)]; [] for any other tag or junk.
func _tagged_result(ev: Dictionary) -> Array:
	var tag: Variant = ev.get("detail")
	var amount: Variant = ev.get("amount")
	if not (tag is int or tag is float) or not (amount is int or amount is float) or not is_finite(float(tag)) \
			or not is_finite(float(amount)):
		return []
	var t := int(tag)
	if t < TAG_BASE or t > MAX_TAG or float(t) != float(tag):
		return []
	for uid: int in _pending:
		var e: Dictionary = _pending[uid]
		if e.get("tag", 0) != t:
			continue
		if int(amount) == 1:
			if e["op"] in TAGGED_OPS:
				return [e, ""]
			# done; finished on the first snapshot after this one (on_snapshot): the result comes before the snapshot
			# that shows it, and what follows a finish (Hands, the VR hands, the Tab view) reads the snapshot
			e["result_done"] = true
			e["seq"] = _seq
			return []
		var why := _clean(ev.get("text")) if ev.get("text") is String else ""
		if why.is_empty():   # an older bridge: CDDA said why in a message, or the player said no to its question
			var kept: Array = e["messages"]
			why = e["info"] if not (e["info"] as String).is_empty() \
					else kept.back() if not kept.is_empty() else not_done(str(e["op"]))
		return [e, why]
	return []


## Refuses what got no judgement within TIMEOUT_MS. Called each frame. A TAGGED_OPS op isn't timed while CDDA asks
## the player something (`asking`), and only once the bridge's queue is empty (an action dropped from it is never
## answered).
func check_timeouts() -> void:
	if _pending.is_empty():
		return
	var now := _now()
	var done: Array = []
	var asked: bool = asking.is_valid() and asking.call() == true
	for uid: int in _pending:
		var e: Dictionary = _pending[uid]
		if e.has("tag"):
			if e.get("result_done", false):
				if now - int(e["sent_ms"]) >= TIMEOUT_MS:
					done.append([e, ""])   # done by CDDA; no newer snapshot came
			elif asked:
				e["sent_ms"] = now   # its clock starts again once the question is answered
			elif now - int(e["sent_ms"]) >= TIMEOUT_MS and _queued() == 0:
				done.append([e, NO_ANSWER])
			continue
		if now - int(e["sent_ms"]) >= TIMEOUT_MS:
			var quiet: bool = (e["info"] as String).is_empty()
			if e["op"] in QUIET_OK and quiet and e["looks"] >= 2:
				done.append([e, ""])   # taken without a refusal; the change didn't show
				continue
			done.append([e, _reason(e) if e["looks"] > 0 or not quiet else NO_ANSWER])
	_resolve(done)


func _process(_delta: float) -> void:
	check_timeouts()


## Row of the carried item uid + type in snap.carried, -1 if it isn't carried.
static func carried_row(snap: Snapshot, uid: int, type: int) -> int:
	var c := snap.carried
	for i in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		if c[i] == uid and c[i + 1] == type:
			return i / Snapshot.CARRIED_STRIDE
	return -1


## Row of handle uid + type on `tile` in the submap's handles, -1 if none.
static func handle_index(sm: Snapshot.Submap, tile: int, uid: int, type: int) -> int:
	if sm == null:
		return -1
	var h := sm.handles
	for i in range(0, h.size() - Snapshot.HANDLE_STRIDE + 1, Snapshot.HANDLE_STRIDE):
		if h[i] == tile and h[i + 1] == uid and h[i + 2] == type:
			return i / Snapshot.HANDLE_STRIDE
	return -1


## What `snap` shows around an unload / reload as (uid, parent, pocket) per carried row: everything inside
## `item` when it is carried (rows are depth first, contents after their container), else every carried row
## (an unload off the floor lands there); plus the row of `other` (a reload's ammo) when it is carried.
static func contents_sig(snap: Snapshot, item: ItemRef, other: ItemRef = null) -> PackedInt64Array:
	var out := PackedInt64Array()
	if snap == null or item == null:
		return out
	var c := snap.carried
	var whole := carried_row(snap, item.uid, item.type) < 0
	var inside := {item.uid: true}
	for i in range(0, c.size() - Snapshot.CARRIED_STRIDE + 1, Snapshot.CARRIED_STRIDE):
		var within := inside.has(c[i + 2]) and c[i] != item.uid
		if within:
			inside[c[i]] = true
		if whole or within or (other != null and c[i] == other.uid and c[i + 1] == other.type):
			out.append_array(PackedInt64Array([c[i], c[i + 2], c[i + 3]]))
	return out


## Index of square p within its submap (y * 12 + x).
static func tile_of(p: Vector3i) -> int:
	var l := CddaCoords.ms_to_local(p)
	return l.y * CddaCoords.SEEX + l.x


## `tail`: arguments after the tag (consume's part); TAGGED_OPS only (an untagged op would put it in the tag's
## place), so one given to another op is refused here.
func _send(op: String, item: ItemRef, target: Variant, spot: Vector2, method: String, args: Array,
		tail: Array = []) -> bool:
	if backend == null or not is_instance_valid(backend) or not backend.has_method(method) \
			or _pending.size() >= MAX_PENDING or (not tail.is_empty() and not op in TAGGED_OPS):
		return false
	var e := {"op": op, "item": item.duplicate_ref(), "target": target, "spot": spot, "sent_ms": _now(),
			"seq": _seq, "messages": [], "info": "", "looks": 0}
	if op in CONTENT_OPS:
		e["before"] = contents_sig(_snap, item, target if target is ItemRef else null)
	elif op == "clear":
		e["before"] = gun_faults(_snap, item)
	var call_args := args
	var by_field := "next_item_tag" in backend   # the live game: any op's next call carries the tag
	if op in TAGGED_OPS or by_field:
		_tag = TAG_BASE + (maxi(_tag - TAG_BASE, -1) + 1) % (MAX_TAG - TAG_BASE + 1)
		e["tag"] = _tag
		if op in TAGGED_OPS:
			call_args = args + [_tag]
		else:
			backend.set("next_item_tag", _tag)
	call_args = call_args + tail
	# Recorded before the call: a backend that answers inside the call (MockItems) has it judged right there.
	_pending[item.uid] = e
	var ok: Variant = backend.callv(method, call_args)
	if by_field:
		backend.set("next_item_tag", 0)   # used up, or left when the call refused the op before sending it
	if not (ok is bool and ok):
		if is_same(_pending.get(item.uid), e):
			_pending.erase(item.uid)
		return false
	if is_same(_pending.get(item.uid), e):
		hidden_changed.emit(hidden())
		changed.emit()
	return true


func _resolve(done: Array) -> void:
	if done.is_empty():
		return
	for d: Array in done:
		_pending.erase(((d[0] as Dictionary)["item"] as ItemRef).uid)
	for d: Array in done:
		var e: Dictionary = d[0]
		var reason: String = d[1]
		if reason.is_empty():
			finished.emit(e["item"], e["op"])
		else:
			refused.emit(e["item"], e["op"], reason)
	hidden_changed.emit(hidden())
	changed.emit()


## Where the item is in `snap` compared with where it was when the action went out.
func _where(e: Dictionary, snap: Snapshot) -> Where:
	var item: ItemRef = e["item"]
	var row := carried_row(snap, item.uid, item.type)
	# The snapshot lists the first MAX_CARRIED carried items only: past that, missing from the list isn't moved.
	var full := snap.carried.size() / Snapshot.CARRIED_STRIDE >= Snapshot.MAX_CARRIED
	match e["op"]:
		"take":
			if row >= 0:
				return Where.MOVED
			if item.cargo:
				return _in_cargo(snap, item)
			return _in_container(snap, item) if item.parent != 0 else _on_square(snap, item)
		"drop":
			if row >= 0:
				return Where.STILL
			if not full:
				return Where.MOVED
			var at := item.duplicate_ref()   # its handle on the square it was dropped on: it landed
			at.square = e["target"]
			return Where.MOVED if _on_square(snap, at) == Where.STILL else Where.UNKNOWN
		"put":
			# Gone from carried counts too: into a container on the ground, or merged into a stack (new uid).
			if row < 0:
				return Where.UNKNOWN if full else Where.MOVED
			var i := row * Snapshot.CARRIED_STRIDE
			var same: bool = snap.carried[i + 2] == item.parent and snap.carried[i + 3] == item.pocket
			# the off-hand item into its own pocket: CDDA only takes it out of the hand (the bridge's put)
			var hands := Snapshot.CARRIED_WIELDED | Snapshot.CARRIED_OFFHAND
			same = same and (snap.carried[i + 4] & hands) == (item.flags & hands)
			return Where.STILL if same else Where.MOVED
		"throw":
			if row < 0:
				return Where.UNKNOWN if full else Where.MOVED
			return Where.STILL   # also one unit thrown off a stack: QUIET_OK
		"hold":   # in the hand asked for now
			if row < 0:
				return Where.UNKNOWN   # gone from the list: not a hand change (it times out)
			var flag := Snapshot.CARRIED_WIELDED if e["target"] == "main" else Snapshot.CARRIED_OFFHAND
			return Where.MOVED if (snap.carried[row * Snapshot.CARRIED_STRIDE + 4] & flag) != 0 else Where.STILL
		"pour":
			if row < 0:   # the poured liquid itself, all gone
				return Where.UNKNOWN if full else Where.MOVED
			var into: ItemRef = e["target"] if e["target"] is ItemRef else null
			return Where.MOVED if contents_sig(snap, item, into) != e["before"] else Where.STILL
		"consume":   # eaten whole (gone), or what was inside it changed; a sip may not show (QUIET_OK)
			if row < 0:
				return Where.UNKNOWN if full else Where.MOVED
			return Where.MOVED if contents_sig(snap, item) != e["before"] else Where.STILL
		"mod_add", "mod_remove":   # on the gun now / not any more (wielded_gun.mods); its item_result decides else
			var on: Variant = gun_has_mod(snap, item.uid)
			var gun: ItemRef = e["target"] if e["target"] is ItemRef else null
			if on == null or gun_faults(snap, gun) == null:   # no mods sent, or that gun isn't the wielded one now
				return Where.UNKNOWN
			return Where.MOVED if (on == true) == (e["op"] == "mod_add") else Where.STILL
		"clear":   # the faults changed while it is still the wielded gun: cleared
			var now: Variant = gun_faults(snap, item)
			if not now is Array:
				return Where.UNKNOWN   # not wielded any more
			return Where.MOVED if e["before"] is Array and now != e["before"] else Where.STILL
		"unload", "reload":
			var other: ItemRef = e["target"] if e["target"] is ItemRef else null
			return Where.MOVED if contents_sig(snap, item, other) != e["before"] else Where.STILL
	return Where.UNKNOWN


## Car storage: STILL while the vehicle's cargo row on item.square still lists it, UNKNOWN when no row is there
## any more or it was cut short (`more`), else MOVED (it left the space).
func _in_cargo(snap: Snapshot, item: ItemRef) -> Where:
	var at := snap.vehicle_at(item.square)
	var row: Dictionary = (at[0] as Snapshot.Vehicle).cargo_on(item.square) if not at.is_empty() else {}
	if row.is_empty():
		return Where.UNKNOWN
	if listed_in_cargo(snap, item):
		return Where.STILL
	return Where.UNKNOWN if row["more"] > 0 else Where.MOVED


## Car storage: whether the cargo row of the vehicle on item.square lists `item` (uid and type).
static func listed_in_cargo(snap: Snapshot, it: ItemRef) -> bool:
	if snap == null or it == null or not it.cargo:
		return false
	var at := snap.vehicle_at(it.square)
	if at.is_empty():
		return false
	var its: PackedInt64Array = (at[0] as Snapshot.Vehicle).cargo_on(it.square).get("items", PackedInt64Array())
	for i in range(0, its.size() - 1, 2):
		if its[i] == it.uid and its[i + 1] == it.type:
			return true
	return false


## STILL when its handle is still on its square, MOVED when not, UNKNOWN when the square isn't seen (no handles).
func _on_square(snap: Snapshot, item: ItemRef) -> Where:
	var sm: Snapshot.Submap = snap.submaps.get(CddaCoords.ms_to_sm(item.square))
	var tile := tile_of(item.square)
	if sm == null or tile >= sm.vis.size() or sm.vis[tile] != 2:
		return Where.UNKNOWN
	return Where.STILL if handle_index(sm, tile, item.uid, item.type) >= 0 else Where.MOVED


## L8: item `it` (its `parent` a container lying on its square) is still listed inside that container in `snap`.
static func listed_inside(snap: Snapshot, it: ItemRef) -> bool:
	if snap == null or it == null or it.parent <= 0 or lying_type(snap, it.parent, it.square) <= 0:
		return false
	var sm: Snapshot.Submap = snap.submaps.get(CddaCoords.ms_to_sm(it.square))
	for r: Array in sm.inside.get(it.parent, []):
		if r[0] == it.uid and r[1] == it.type:
			return true
	return false


## L8: an item taken out of container item.parent lying on item.square: STILL while that container's `inside`
## there still lists it; UNKNOWN when the square isn't seen, the container isn't listed there any more or its list
## was cut short (`inside_more`); else MOVED (it left the container).
func _in_container(snap: Snapshot, item: ItemRef) -> Where:
	var sm: Snapshot.Submap = snap.submaps.get(CddaCoords.ms_to_sm(item.square))
	var tile := tile_of(item.square)
	if sm == null or tile >= sm.vis.size() or sm.vis[tile] != 2 or lying_type(snap, item.parent, item.square) <= 0:
		return Where.UNKNOWN
	for r: Array in sm.inside.get(item.parent, []):
		if r[0] == item.uid and r[1] == item.type:
			return Where.STILL
	return Where.UNKNOWN if sm.inside_more.get(item.parent, 0) > 0 else Where.MOVED


func _reason(e: Dictionary) -> String:
	var info: String = e["info"]
	return info if not info.is_empty() else not_done(str(e["op"]))


## What wasn't done by `op` (NOT_DONE_BY_OP), for a refusal nothing from the game explains.
static func not_done(op: String) -> String:
	return NOT_DONE_BY_OP.get(op, NOT_DONE)


func _ok_ref(r: ItemRef) -> bool:
	return r != null and r.uid > 0 and r.uid < Snapshot.MAX_UID and r.type > 0 and r.type <= Snapshot.MAX_ID \
			and not _pending.has(r.uid)


## A square inside the range snapshots allow.
static func ok_square(p: Vector3i) -> bool:
	var lim := Snapshot.MAX_ABS_SM * CddaCoords.SEEX
	return absi(p.x) <= lim and absi(p.y) <= lim and absi(p.z) <= CddaCoords.Z_LIMIT


func _queued() -> int:
	if backend == null or not is_instance_valid(backend) or not backend.has_method("queued_actions"):
		return 0
	var q: Variant = backend.call("queued_actions")
	return q if q is int else 0


func _now() -> int:
	if clock.is_valid():
		var t: Variant = clock.call()
		if t is int:
			return t
		if t is float and is_finite(t):
			return int(t)
	return Time.get_ticks_msec()


## Capped, one line, no control characters.
static func _clean(s: String) -> String:
	var out := ""
	for c in s.left(MAX_TEXT):
		out += " " if c.unicode_at(0) < 32 else c
	return out.strip_edges()
