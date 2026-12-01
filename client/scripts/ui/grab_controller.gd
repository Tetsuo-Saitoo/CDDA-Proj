class_name GrabController
extends Node
## Block E6: the mouse's hand, Amnesia-style. In first person the door leaf (Grabbable) or the single item under the
## pointer (the mouse, or the screen centre while the mouse looks around) on a square you can reach gets an outline
## and the pointer becomes a hand. Doors: hold `click` (LMB) on one and drag; the leaf follows the mouse
## (Grabbable.drag_mouse) and lets go with the button. Items (with `hands` set): E takes the one you look at into the
## pack, and so does a quick click (let go within CLICK_MS, barely moved); holding LMB carries it in front of you
## (the wheel moves it nearer / farther, Shift+wheel turns it), and letting go puts it into the container, onto the
## surface (it keeps the spot) or onto the burner you point at, through Hands -> ItemActions (one CDDA action each;
## CDDA decides). Esc while carrying puts it back. Letting go during a flick (the mouse moving fast: FLICK_PX_S over
## the last FLICK_MS) throws it instead, at the square the pointer is on then (Hands.throw: CDDA's throw, its range
## and aim).
## Slice 2b (HandButtons): in first person and over the shoulder each mouse button is a hand of its own
## (HandButtons.HAND_IDS: the left one "mouse", the right one "mouse_r"); each carries one item or drags a door leaf
## (one leaf at a time), so one item can be carried in each hand. Elsewhere `click` grabs with "mouse". Both
## carrying: the items float HandButtons.CARRY_SIDE_M either side of the crosshair (the left button's left); the
## wheel and the turn keys move the item grabbed last; Esc puts both back. Each move is the same one-item CDDA action
## as one hand's (Hands): CDDA's weight, volume and throw rules decide, and a refusal shows its reason.
## Outside view: no hover, but a press on a door still grabs it. In a live game it also remembers which door
## crossed its threshold, so main.gd can answer the "Open where?" / "Close where?" prompt that CDDA's open /
## close asks (`want`, `answer_for`).

const HOVER_M := 4.0
const ASK_MS := 3000
const CARRY_MIN_M := 0.35
const CARRY_MAX_M := 2.5
const CARRY_STEP_M := 0.1
const TURN_STEP := PI / 12
const FLASH_MS := 2500
const FLICK_MS := 100           # a flick: the mouse's travel over this long before letting go ...
const FLICK_PX_S := 2500.0      # ... at least this fast (pixels a second)
const MAX_MOTION := 64          # motion samples kept
const THROW_M := 30.0           # the pointer's ray looks this far for the square to throw at
const CLICK_MS := 250           # a click on an item: let go this soon after the press ...
const CLICK_PX := 6.0           # ... with the mouse moved less than this, the wheel untouched: take it (as E)
const TRAY_M := 0.55            # the desktop tray opens this far in front of the camera ...
const TRAY_LOW := 0.12          # ... and this far under it, in view
const HAND_ORDER: Array[String] = ["mouse", "mouse_r"]   # the mouse hands (HandButtons.HAND_IDS), the left first


## One mouse hand's carry (slice 2b: one per button).
class Carry:
	var id := ""
	var button := &"click"   # the action whose press grabbed it: its release lets go
	var carry_m := 0.8       # how far in front of the camera it floats
	var drop := {}           # what letting go does now (Hands.drop_on_ray)
	var motion: Array = []   # [msec, pixels, a leaf dragged] per mouse motion event while carrying, newest last
	var press_ms := -1       # when the press that picked it up came; -1 once it can't be a click

	func _init(hand_id: String) -> void:
		id = hand_id


var world: WorldView
var look_ray: LookRay
var icon: GrabIcon
var reach: Callable          # () -> Variant: the square you reach from (Vector3i), or null
## () -> Dictionary: the eyes when the shown camera is away from them (main.eyes_view: {mode, eye, facing});
## {} otherwise. Reach and carrying then count from in front of the player, not from the camera.
var view := Callable()
## () -> String: the line when nothing is under the pointer (main: ContextPrompt for the square you face), "" none.
var context := Callable()
var grabbed: Grabbable
var hover: Grabbable
var ask := {}                # {word, pos, until}: the door prompt a queued open / close will bring
## Items and doors through the shared hands (E6 / L2); null: doors only, as before.
var hands: Hands:
	set(h):
		hands = h
		if h != null:
			_reach_fn = func() -> Variant: return reach.call() if reach.is_valid() else null
			h.picker.reach = _reach_fn
			h.refused.connect(func(id: String, _t: Dictionary, reason: String) -> void:
				if id in HAND_ORDER:
					flash(reason, true))
var item_hover := {}         # the item target under the pointer (Hands target), {} if none
## L8 (desktop): the tray the mouse looks into (ItemTray, made by main.gd). `loot_tray` on a lying container with
## something listed in it, or on an item of a big pile, opens it in front of the camera; while it is open the mouse
## is free (main.gd keeps the look still), a click on an item takes it into the pack (Hands.take: ItemActions.take,
## a container take for one inside), a click on an arrow turns the page, and Esc or `loot_tray` closes it.
var tray: ItemTray:
	set(t):
		tray = t
		if t != null and not t.closed.is_connected(_on_tray_closed):
			t.closed.connect(_on_tray_closed)
var tray_hover := {}         # the tray target under the pointer
## E6 (lead-vr's): the pots' cooking cards on the flat screen (VrCook.flat, made by main.gd in a live game); null:
## none. The crosshair on a "+" line (a recipe CDDA can start now) wins over items: it reads "<use_held> start
## <recipe>" and E (use_held) starts it; anywhere else E does what it did.
var cook: VrCook
var cook_hover := {}         # the "+" line under the pointer (VrCook.line_on_ray), {} if none
var _cook_ray: Array = []    # the ray that found it; E presses along it
var _tray_mouse := -1        # the mouse mode before the tray opened; -1 while it is shut
var _door_button := &"click"  # the action whose press grabbed the door leaf held: its release lets go
var _door_hand := "mouse"     # the mouse hand holding that leaf
var _reach_fn := Callable()  # what this controller gave hands.picker.reach
var _carries := {"mouse": Carry.new("mouse"), "mouse_r": Carry.new("mouse_r")}
var _last := "mouse"         # the hand that grabbed last: the wheel and the turn keys move its item
## The carry distance and drop of the hand that grabbed last (one hand: the mouse's).
var carry_m: float:
	get:
		return _c().carry_m
	set(v):
		_c().carry_m = v
var drop: Dictionary:
	get:
		return _c().drop
	set(v):
		_c().drop = v
var _flash := ""
var _flash_until := 0
var _flash_bad := false
## The flick samples of the hand that grabbed last ([msec, pixels, a leaf dragged] per mouse motion event, newest
## last).
var _motion: Array:
	get:
		return _c().motion
	set(v):
		_c().motion = v
## () -> int msec, for tests; not set: Time.get_ticks_msec().
var clock := Callable()


func _init(w: WorldView) -> void:
	name = "Grab"
	world = w
	look_ray = LookRay.new(w)
	icon = GrabIcon.new()


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	if is_instance_valid(icon) and icon.get_parent() == null:
		icon.free()   # never shown (tests)
	if hands != null and is_instance_valid(hands) and hands.picker.reach == _reach_fn:
		hands.picker.reach = Callable()   # it calls into this controller


## [Grabbable, hit point] under screen point `pt` on a reachable square, or [].
func pick(cam: Camera3D, pt: Vector2, max_m := LookRay.MAX_M) -> Array:
	var centre: Variant = reach.call() if reach.is_valid() else null
	if centre == null or cam == null or world.snapshot == null:
		return []
	var ray := ray_from(cam, pt)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	var r := look_ray.cast(o, d, max_m, true, ray[2])
	var limit := max_m
	if r["hit"]:   # nothing behind the first wall; a closed door's leaf stands inside its square
		limit = o.distance_to(r["point"]) + (1.5 if r["what"] == "door" else 0.3)
	return world.grabbable_on_ray(o, d, centre, limit)


## [origin, direction, skip_start (LookRay.cast)] of the pointer's ray. With `view` set the origin moves along the
## ray to in front of the player (ViewCamera.ray_start), so hover and carry distances count from the player; a
## top-down ray then starts at eye height, maybe in the very square pointed at, which counts.
func ray_from(cam: Camera3D, pt: Vector2) -> Array:
	var d := cam.project_ray_normal(pt)
	var o := cam.project_ray_origin(pt)
	var v: Variant = view.call() if view.is_valid() else {}
	var vd: Dictionary = v if v is Dictionary else {}
	var mode := str(vd.get("mode", ""))
	var s := ViewCamera.ray_start(mode, o, d, vd.get("eye"))
	return [s, d, not (mode == "top" and s != o)]


## A short line under the pointer for a while (a refusal's reason in red).
func flash(text: String, bad := false) -> void:
	_flash = text.left(160)
	_flash_bad = bad
	_flash_until = Time.get_ticks_msec() + FLASH_MS


func _c() -> Carry:
	return _carries[_last]


## The mouse hand a press of `button` grabs with (HandButtons.HAND_IDS; `click` and anything else: "mouse").
static func hand_of(button: StringName) -> String:
	return str(HandButtons.HAND_IDS.get(button, HAND_ORDER[0]))


## Carrying an item with the mouse (either hand).
func carrying() -> bool:
	return not carrying_hands().is_empty()


## The mouse hands carrying an item now, the left first.
func carrying_hands() -> Array[Carry]:
	var out: Array[Carry] = []
	if hands == null:
		return out
	for id: String in HAND_ORDER:
		var h := hands.holding(id)
		if not h.is_empty() and h["kind"] == "item":
			out.append(_carries[id])
	return out


## The hand a press of `button` grabs with holds something already (an item or a door leaf).
func holds(button: StringName) -> bool:
	_forget_freed_leaf()
	var id := hand_of(button)
	return (hands != null and not hands.holding(id).is_empty()) or (grabbed != null and _door_hand == id)


## A held leaf freed since (its submap dropped, the door broken, the part replaced) is forgotten, and a mouse hand
## holding it lets go: only the left hand is hovered each frame, so nothing else would clear the right one's. (A
## freed object compares equal to null: is_instance_valid, not `!= null`.)
func _forget_freed_leaf() -> void:
	if not is_instance_valid(grabbed):
		grabbed = null
	if hands == null:
		return
	for id: String in HAND_ORDER:
		var h := hands.holding(id)
		if h.get("kind") == "door" and not is_instance_valid(h.get("node")):
			hands.release(id, {})


## Per frame: hover outline, the pointer icon and its line, the carried item's place.
## `enabled`: first person, nothing else using the mouse.
func update(cam: Camera3D, pt: Vector2, enabled: bool, captured: bool) -> void:
	_forget_freed_leaf()
	icon.at = pt
	var text := ""
	cook_hover = {}
	if hands != null and cam != null and carrying():
		var held := carrying_hands()
		for c: Carry in held:
			var side := 0.0 if held.size() < 2 else HandButtons.CARRY_SIDE_M * (-1.0 if c.id == HAND_ORDER[0] else 1.0)
			_carry(cam, pt, c, side)
		icon.mode = GrabIcon.FIST
		var shown: Carry = _c() if held.has(_c()) else held[0]
		text = Hands.drop_hint(shown.drop, world.tables) + "\nflick and let go: throw it"
	elif hands != null:
		var t := {}
		if grabbed == null and enabled and cam != null:
			var ray := ray_from(cam, pt)
			cook_hover = _cook_line(ray)
			if cook_hover.is_empty():
				t = hands.find_on_ray(ray[0], ray[1], HOVER_M)
		hands.hover("mouse", t)
		hover = t["node"] if not t.is_empty() and t["kind"] == "door" else null
		item_hover = t if not t.is_empty() and t["kind"] == "item" else {}
		if grabbed != null:
			icon.mode = GrabIcon.FIST
		elif not cook_hover.is_empty():
			icon.mode = GrabIcon.HAND
			var key := InputActions.prompt_of(&"use_held") if InputActions.pad_last else InputActions.key_of(&"use_held")
			text = "%s start %s" % [key, str((cook_hover["match"] as Dictionary).get("name", ""))]
		elif not t.is_empty():
			icon.mode = GrabIcon.HAND
			if not item_hover.is_empty() and InputActions.pad_last:
				text = "%s\n%s take" % [t["name"], InputActions.prompt_of(&"use_held")]
			elif not item_hover.is_empty():
				text = "%s\n%s or %s take   hold %s carry   %s off hand" % [t["name"], InputActions.key_of(&"use_held"),
						InputActions.key_of(&"click"), InputActions.key_of(&"click"), InputActions.key_of(&"hold_off")]
			else:   # a door leaf or furniture part (drawer, lid)
				text = "%s\nhold %s and drag" % [t["name"], InputActions.key_of(&"click")]
		else:
			icon.mode = GrabIcon.DOT if enabled and captured else GrabIcon.NONE
			if enabled and grabbed == null and context.is_valid():
				text = str(context.call())   # the furniture you face and what E does there (ContextPrompt)
	else:
		var h: Grabbable = null
		if grabbed == null and enabled:
			var p := pick(cam, pt, HOVER_M)
			h = p[0] if not p.is_empty() else null
		_set_hover(h)
		if grabbed != null:
			icon.mode = GrabIcon.FIST
		elif hover != null:
			icon.mode = GrabIcon.HAND
		else:
			icon.mode = GrabIcon.DOT if enabled and captured else GrabIcon.NONE
	if Time.get_ticks_msec() < _flash_until:
		text = _flash
		icon.bad = _flash_bad
	else:
		icon.bad = false
	icon.text = text


## Hand `c`'s item floats `carry_m` in front of the camera (`side` metres to the camera's right: both hands
## carrying), or rests where the pointer meets a place it can go (that very spot: where letting go puts it).
func _carry(cam: Camera3D, pt: Vector2, c: Carry, side := 0.0) -> void:
	var held: ItemRef = hands.holding(c.id)["item"]
	var ray := ray_from(cam, pt)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	c.drop = hands.drop_on_ray(o, d, held)
	var pos := o + d * c.carry_m + cam.global_basis.x * side
	var p: Variant = c.drop.get("point")
	if c.drop.get("kind", "none") != "none" and p is Vector3 and o.distance_to(p) < c.carry_m:
		pos = p as Vector3
	hands.set_hand(c.id, Transform3D(cam.global_basis, pos))


func _set_hover(h: Grabbable) -> void:
	if h == hover:
		return
	if is_instance_valid(hover) and hover != grabbed:
		hover.set_highlight(false)
	hover = h
	if h != null:
		h.set_highlight(true)


## Press on a leaf or an item grabs it, motion drags a leaf, release lets go; true when the event was used. `press`:
## the action that grabs (click; in first person a hand button, HandButtons), with that button's hand (hand_of);
## its release lets go. A hand that holds something already takes no more (the other button's hand still can).
## A door, drawer or lid dragged right now: held (its node not freed) and the action that grabbed it still down (a
## release that never reached handle_event, under the F1 menu or as the window lost focus, ends the drag here too).
func dragging() -> bool:
	return is_instance_valid(grabbed) and Input.is_action_pressed(_door_button)


func handle_event(event: InputEvent, cam: Camera3D, pt: Vector2, press := &"click") -> bool:
	_forget_freed_leaf()
	if carrying() and _carry_event(event, cam, pt):
		return true
	if grabbed != null:
		if event is InputEventMouseMotion and cam != null:
			grabbed.drag_mouse((event as InputEventMouseMotion).relative, cam.global_basis)
			return true
		if event.is_action_released(_door_button):
			release()
			return true
	if not InputActions.pressed(event, press):
		return false
	if holds(press):
		return true
	var id := hand_of(press)
	if hands != null:
		if cam == null:
			return false
		var ray := ray_from(cam, pt)
		var t := hands.find_on_ray(ray[0], ray[1], LookRay.MAX_M)
		if t.is_empty() or (t["kind"] == "door" and grabbed != null):
			return false   # one door leaf at a time
		if id != HAND_ORDER[0]:
			hands.hover(HAND_ORDER[0], {})   # the outline the crosshair put on it (the next frame puts it back if need be)
		if not hands.grab(id, t):
			return false
		if t["kind"] == "door":
			grabbed = t["node"]
			_door_button = press
			_door_hand = id
		else:
			var c: Carry = _carries[id]
			c.button = press
			c.carry_m = clampf(float(t["dist"]), CARRY_MIN_M + 0.1, 1.2)
			c.motion.clear()
			c.press_ms = now_ms()
			_last = id
			item_hover = {}
		return true
	if grabbed != null:
		return false
	var p := pick(cam, pt)
	if p.is_empty():
		return false
	grabbed = p[0]
	_door_button = press
	_door_hand = id
	grabbed.begin_grab(p[1])
	grabbed.set_highlight(true)
	return true


## A carrying hand's events: its button's release lets go, the wheel and the turn keys move the item grabbed last,
## Esc puts both back; motion is only noted (how far it moved, and for a flick), marked when it drags a door leaf in
## the other hand: that push is no throw (flick_speed leaves it out), though it still moved (no click). True when
## used; a free hand's press goes on.
func _carry_event(event: InputEvent, cam: Camera3D, pt: Vector2) -> bool:
	var now := now_ms()
	var held := carrying_hands()
	if event is InputEventMouseMotion:   # the look still turns: only noted
		for c: Carry in held:
			c.motion.append([now, (event as InputEventMouseMotion).relative.length(), grabbed != null])
			if c.motion.size() > MAX_MOTION:
				c.motion.pop_front()
		return false
	for c: Carry in held:
		if event.is_action_released(c.button):
			_let_go(c, cam, pt, now)
			return true
	if event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		for c: Carry in held:
			hands.cancel(c.id)
			c.drop = {}
		return true
	var last: Carry = _c() if held.has(_c()) else held[0]
	if InputActions.pressed(event, &"carry_farther"):
		last.carry_m = minf(last.carry_m + CARRY_STEP_M, CARRY_MAX_M)
	elif InputActions.pressed(event, &"carry_closer"):
		last.carry_m = maxf(last.carry_m - CARRY_STEP_M, CARRY_MIN_M)
	elif InputActions.pressed(event, &"carry_turn_left"):
		hands.turn_held(last.id, TURN_STEP)
	elif InputActions.pressed(event, &"carry_turn_right"):
		hands.turn_held(last.id, -TURN_STEP)
	else:
		return held.any(func(c: Carry) -> bool: return InputActions.pressed(event, c.button))
	last.press_ms = -1   # moved on purpose: letting go puts it down
	return true


## Hand `c` lets go: a quick click takes the item into the pack (as E), a flick throws it at the square the pointer
## is on, else it goes where the pointer points (its drop).
func _let_go(c: Carry, cam: Camera3D, pt: Vector2, now: int) -> void:
	var sq: Variant = throw_square(cam, pt) if flick_speed(now, c) >= FLICK_PX_S else null
	var quick := c.press_ms >= 0 and now - c.press_ms <= CLICK_MS and _moved_px(c) < CLICK_PX
	c.motion.clear()
	c.press_ms = -1
	var t := hands.holding(c.id)
	if quick and t.get("item") is ItemRef and not (t["item"] as ItemRef).carried:
		hands.cancel(c.id)   # a click, not a carry: back where it lay, then taken as E takes it
		if not hands.take(c.id, t, "pack"):
			flash("You can't take that now.", true)
	elif sq is Vector3i:
		if hands.throw(c.id, sq) == "":
			flash("You can't throw that.", true)
	else:
		hands.release(c.id, c.drop)
	c.drop = {}


## Pixels the mouse moved since hand `c`'s press (null: the hand that grabbed last).
func _moved_px(c: Carry = null) -> float:
	var px := 0.0
	for m: Array in (c if c != null else _c()).motion:
		px += float(m[1])
	return px


## The time in msec; tests set `clock`.
func now_ms() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()


## How fast the mouse moved over the last FLICK_MS before `now` (pixels a second), while hand `c` carried (null:
## the hand that grabbed last); a door leaf's drag in the other hand left out.
func flick_speed(now: int, c: Carry = null) -> float:
	var px := 0.0
	for m: Array in (c if c != null else _c()).motion:
		if now - int(m[0]) <= FLICK_MS and not (m.size() > 2 and m[2]):
			px += float(m[1])
	return px * 1000.0 / FLICK_MS


## The square to throw at: where the pointer's ray meets something within THROW_M (else that far along it), on
## the player's level; never the player's own square (one step along the ray instead). null without a world.
func throw_square(cam: Camera3D, pt: Vector2) -> Variant:
	var snap := world.snapshot
	if cam == null or snap == null:
		return null
	var ray := ray_from(cam, pt)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	var r := look_ray.cast(o, d, THROW_M, true, ray[2])
	var p: Vector3 = r["point"] if r.get("hit", false) and r.get("point") is Vector3 else o + d * THROW_M
	var sq := world.coords.world_to_ms(p)
	sq.z = snap.player_pos.z
	if sq == snap.player_pos:
		var flat := Vector2(d.x, d.z)
		if flat.length() < 0.01:
			return null   # straight down at your feet: nowhere to throw
		var step := world.coords.world_to_ms(world.coords.ms_center_to_world(snap.player_pos)
				+ Vector3(flat.x, 0.0, flat.y).normalized()) - snap.player_pos
		sq = snap.player_pos + Vector3i(step.x, step.y, 0)
		if sq == snap.player_pos:
			return null
	return sq


## E on the item under the pointer takes it into the pack, H (hold_off) into the off hand; true when the event was
## used that way (nothing under the pointer: H goes on to CDDA's hold prompt).
func take_hovered(event: InputEvent) -> bool:
	if InputActions.pressed(event, &"hold_off"):
		return take_hover("off")
	if not InputActions.pressed(event, &"use_held"):
		return false
	if not cook_hover.is_empty() and is_instance_valid(cook) and _cook_ray.size() >= 2 and not carrying():
		if not cook.press_ray(_cook_ray[0], _cook_ray[1]):
			flash("You can't start that now.", true)
		return true
	return take_hover()


## The "+" line the ray meets that a press would start now ({} for none, or no cook).
func _cook_line(ray: Array) -> Dictionary:
	if not is_instance_valid(cook) or ray.size() < 2:
		return {}
	var hit := cook.line_on_ray(ray[0], ray[1])
	if not cook.can_press(hit):
		return {}
	_cook_ray = ray
	return hit


func tray_open() -> bool:
	return tray != null and is_instance_valid(tray) and tray.is_open()


## Opens the tray on lying item `it` (ItemTray.source_for) in front of the camera pose `cam_xf` and frees the
## mouse. False, with a line under the pointer, when there is nothing to lay out.
func open_tray_on(it: ItemRef, cam_xf: Transform3D) -> bool:
	if world.snapshot == null:
		return false
	return open_tray_src(ItemTray.source_for(world.snapshot, it), cam_xf)


## Opens the tray on `src` (an ItemTray source: a container, a pile, a vehicle's cargo space) in front of the
## camera pose `cam_xf` and frees the mouse. False, with `empty_note` under the pointer, when there is nothing to
## lay out.
func open_tray_src(src: Dictionary, cam_xf: Transform3D, empty_note := "Nothing to lay out there.") -> bool:
	if tray == null or not is_instance_valid(tray) or tray_open() or world.snapshot == null or carrying():
		return false
	tray.rest_m = TRAY_M
	tray.rest_low = TRAY_LOW
	if src.is_empty() or not tray.open(src, cam_xf):
		flash(empty_note)
		return false
	_tray_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func close_tray() -> void:
	if tray_open():
		tray.close("closed")   # _on_tray_closed gives the mouse back


func _on_tray_closed(_why: String) -> void:
	tray_hover = {}
	if _tray_mouse >= 0:
		Input.mouse_mode = _tray_mouse as Input.MouseMode
		_tray_mouse = -1


## The tray's keys and clicks: `loot_tray` on the item under the pointer opens it (`allowed`: first person, the
## main loop, no menu, view or prompt up); while it is open, Esc or `loot_tray` closes it, a click goes to
## tray_click and H (hold_off) takes the item under the pointer into the off hand. True when the event was the tray's.
func tray_event(event: InputEvent, cam: Camera3D, pt: Vector2, allowed: bool) -> bool:
	if tray_open():
		var key := event as InputEventKey
		if InputActions.pressed(event, &"loot_tray") \
				or (key != null and key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE):
			close_tray()
			return true
		if InputActions.pressed(event, &"click") and cam != null:
			var ray := ray_from(cam, pt)
			tray_click(ray[0], ray[1])
			return true
		if InputActions.pressed(event, &"hold_off") and cam != null:
			var r := ray_from(cam, pt)
			tray_click(r[0], r[1], "off")
			return true
		return false
	if not InputActions.pressed(event, &"loot_tray") or not allowed:
		return false
	if item_hover.is_empty() or cam == null:
		flash("Point at a bag or a pile lying next to you.")
		return true
	open_tray_on(item_hover["item"], cam.global_transform)
	return true


## A click along a ray while the tray is open: "take" (the item under it, into the pack, or `where`: "off" for H),
## "page" (an arrow) or "" (nothing there; a refused take says why under the pointer).
func tray_click(origin: Vector3, dir: Vector3, where := "pack") -> String:
	if not tray_open() or hands == null:
		return ""
	var t := tray.target_on_ray(origin, dir)
	match t.get("kind"):
		"item":
			if hands.take("mouse", t, where):
				return "take"
			flash("You can't take that now.", true)
		"page":
			tray.turn_page(t["dir"])
			return "page"
	return ""


## Per frame while the tray is open: it follows the snapshot (ItemTray.update), the item under the pointer grows
## and shows its name; `blocked` (a menu, view or prompt came up) closes it.
func update_tray(cam: Camera3D, pt: Vector2, blocked: bool) -> void:
	if not tray_open():
		return
	if blocked:
		close_tray()
		return
	tray.update()
	if not tray_open() or cam == null:
		return
	var ray := ray_from(cam, pt)
	tray_hover = tray.target_on_ray(ray[0], ray[1])
	tray.hover(0, tray_hover)
	if tray_hover.get("kind") == "item" and Time.get_ticks_msec() >= _flash_until:
		icon.at = pt
		icon.mode = GrabIcon.HAND
		icon.text = "%s\n%s take   %s off hand   %s close" % [tray_hover["name"], InputActions.key_of(&"click"),
				InputActions.key_of(&"hold_off"), InputActions.key_of(&"loot_tray")]


## Takes the item under the pointer into the pack (E's tap) or `where` ("off": H); false when there is none.
func take_hover(where := "pack") -> bool:
	if hands == null or item_hover.is_empty() or carrying():
		return false
	if not hands.take("mouse", item_hover, where):
		flash("You can't take that now.", true)
	return true


## Lets go of the door leaf held.
func release() -> void:
	if is_instance_valid(grabbed):
		if hands != null and hands.holding(_door_hand).get("kind") == "door":
			hands.release(_door_hand, {})
		else:
			grabbed.end_grab()
		grabbed.set_highlight(grabbed == hover)
	grabbed = null


## A leaf crossed its threshold in a live game: the main-loop action to queue ("" when the door isn't next to
## the player), remembering the prompt that will follow (the door's own square: the answer is worked out from
## where the prompt says the player stands then).
func want(square: Vector3i, open: bool, player: Vector3i, now: int) -> String:
	if not adjacent(square - player):
		return ""
	ask = {"word": "open" if open else "close", "square": square, "until": now + ASK_MS}
	return "open" if open else "close"


## The answer to CDDA's direction prompt when it is the one `a` waits for, else {}: the door's square relative
## to the prompt's `origin`, and only when that is one of the eight squares around it on the same level.
static func answer_for(a: Dictionary, req: Dictionary, now: int) -> Dictionary:
	if a.is_empty() or now > int(a["until"]) or req.get("kind", "") != "direction" or not req.get("id") is int:
		return {}
	if not str(req.get("text", "")).to_lower().contains(a["word"]):
		return {}
	var o: Variant = req.get("origin")
	if not o is Vector3i or not a.get("square") is Vector3i:
		return {}
	var d: Vector3i = a["square"] - (o as Vector3i)
	if not adjacent(d):
		return {}
	return {"id": req["id"], "pos": d}


## One of the eight squares around, same level.
static func adjacent(d: Vector3i) -> bool:
	return d.z == 0 and absi(d.x) <= 1 and absi(d.y) <= 1 and d != Vector3i.ZERO


## The pointer: a dot while the mouse looks around, an open hand over something to grab, a fist while dragging,
## and a short line under it (what you point at and its keys, where a carried item would go, a refusal).
class GrabIcon:
	extends Control
	enum { NONE, DOT, HAND, FIST }
	var at := Vector2.ZERO:
		set(v):
			if v != at:
				at = v
				queue_redraw()
	var mode := NONE:
		set(v):
			if v != mode:
				mode = v
				queue_redraw()
	var text := "":
		set(v):
			if v != text:
				text = v
				queue_redraw()
	var bad := false:
		set(v):
			if v != bad:
				bad = v
				queue_redraw()

	func _init() -> void:
		name = "GrabIcon"
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var col := Color(1.0, 0.9, 0.55)
		match mode:
			DOT:
				draw_circle(at, 3.0, Color.BLACK)
				draw_circle(at, 2.0, Color(1, 1, 1, 0.8))
			HAND, FIST:
				var fist := mode == FIST
				var palm := Rect2(at + Vector2(-8, -2), Vector2(16, 13))
				draw_rect(palm.grow(1.5), Color.BLACK)
				draw_rect(palm, col)
				for i in 4:   # fingers: long when open, knuckles when closed
					var x := at.x - 7.0 + i * 4.6
					var top := at.y - (4.0 if fist else 15.0 - absf(i - 1.5) * 1.5)
					draw_line(Vector2(x, at.y), Vector2(x, top), Color.BLACK, 5.5)
					draw_line(Vector2(x, at.y), Vector2(x, top), col, 3.0)
				var thumb := at + (Vector2(-9, 2) if fist else Vector2(-14, -3))
				draw_line(at + Vector2(-7, 7), thumb, Color.BLACK, 5.5)
				draw_line(at + Vector2(-7, 7), thumb, col, 3.0)
		if text.is_empty() or mode == NONE and not bad:
			return
		var font := ThemeDB.fallback_font
		var y := at.y + 34.0
		for line in text.split("\n"):
			var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			var p := Vector2(at.x - w / 2.0, y)
			draw_string_outline(font, p, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color.BLACK)
			draw_string(font, p, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.45, 0.4) if bad else Color(1, 1, 0.9))
			y += 18.0
