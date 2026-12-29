class_name HandUse
extends RefCounted
## Click-to-use (user, 2026-12-21; lead-combat): a hand button pressed on what that hand holds when it is not a
## weapon (HandButtons.kind_of "item", or food and drink: ItemActions.consumable). main.gd does the use and this keeps
## the timing:
## - an item with fewer than two CDDA uses is used at once (on_press "now");
## - one with more waits: let go before HudSettings.use_hold_ms it is used the same way; held that long, CDDA's menu
##   of its uses is asked for instead (ItemActions.use "menu", shown as a wheel);
## - a direction CDDA asks for right after a click's use (a crowbar's "Pry where?") is answered with the square under
##   the crosshair when it is next to the player, else the square faced (answer_for).
## CDDA decides everything else: time, charges, and refusals with its reason.

## A direction prompt this soon after a click's use is that use's, answered for the player (answer_for).
const ASK_MS := 3000

## The hand button that waits for its release or its hold; empty when none waits.
var button := StringName()
## What that hand held at the press.
var item: ItemRef = null
var pressed_ms := 0
## The direction answer a click's use is waiting for: {square, facing (absolute squares), until}; {} none.
var ask := {}
## The waiting press arms an explosive (on_press "arm"): let go early it only says so; held, it arms.
var arming := false
## The items a click's use was sent for, uid -> op ("use", "consume", "throw"), oldest first, at most MAX_SENT: their
## refusals are shown by the crosshair (shown_refusal), CDDA's reason.
var sent := {}

## At most this many sent uses are remembered (the oldest is forgotten).
const MAX_SENT := 8
## The bridge's action queue (LiveSession.queued_actions) holds this many.
const QUEUE_MAX := 32   # the bridge's max_queued_actions (cdda/src/fp3d/bridge.h)


## VR (lead-vr's OK, 2026-12-21): a trigger with nothing else to do uses the carried item `it` in that hand when it
## isn't a weapon and its main use is a use action (a flashlight, a lighter, a radio). Food, drink, books and first
## aid (`heal`) keep their VR gestures (mouth, VrAid); a weapon keeps its swing; CDDA's "weapons" category (a grenade,
## a molotov, dynamite: their first use arms them, no question asked) is never used by a trigger that missed.
static func vr_uses(def: IdTables.Def, it: ItemRef) -> bool:
	return def != null and it != null and it.carried and def.weapon == 0 and def.category != HandButtons.WEAPONS \
			and def.heal == 0 and def.main_use == IdTables.MAIN_USE_USE


## A click's `op` ("use", "consume" or "throw") went out for item `uid`: its refusal is shown (shown_refusal).
func note_sent(uid: int, op: String) -> void:
	sent.erase(uid)
	sent[uid] = op
	while sent.size() > MAX_SENT:
		sent.erase(sent.keys()[0])


## The text to show by the crosshair for ItemActions' refusal of `op` on `it` with CDDA's `why`, "" for none: every
## "use" (only click-to-use sends it), and a "consume" or "throw" a click sent (note_sent; forgotten once shown).
func shown_refusal(it: ItemRef, op: String, why: String) -> String:
	var mine: bool = it != null and sent.get(it.uid, "") == op
	if mine:
		sent.erase(it.uid)
	return why if (op == "use" or mine) and not why.is_empty() else ""


## Why a click's use didn't go out at all (ItemActions turned it down before the game saw it, so CDDA has no reason
## of its own): no game; `it` no longer in a hand (`in_hand`); that item busy with an earlier action; the game can't do
## `method` (the backend's); too many waiting; the bridge's queue full; else the item is gone (a stale handle).
static func not_sent(actions: ItemActions, backend: Object, it: ItemRef, in_hand: bool, method: String) -> String:
	if backend == null or not is_instance_valid(backend) or (backend.has_method("sim") and backend.call("sim") == null):
		return "No game is running."
	if not in_hand:
		return "That isn't in your hand any more."
	if actions != null and it != null and actions.pending(it.uid) != "":
		return "Still busy with that item. Try again in a moment."
	if not backend.has_method(method):
		return "This game can't do that yet."
	var waiting := actions.pending_count() if actions != null else 0
	if waiting >= ItemActions.MAX_PENDING:
		return "Still waiting on %d earlier actions. Try again in a moment." % waiting
	var queued: Variant = backend.call("queued_actions") if backend.has_method("queued_actions") else 0
	if queued is int and queued >= QUEUE_MAX:
		return "The game still has %d actions to do. Try again in a moment." % queued
	return "That item is gone."


## A press on a held item with `uses` CDDA use actions (IdTables.Def.uses) and arming state `arm` (Def.arm): an
## explosive "arm" (wait: held long enough it arms, let go early nothing happens) or "throw" (armed: thrown now);
## else "now" use it at once, "wait" wait for the release (its use) or the hold (the menu of its uses).
static func on_press(uses: int, arm := IdTables.ARM_NONE) -> String:
	if arm == IdTables.ARM_ARMS:
		return "arm"
	if arm == IdTables.ARM_LIVE:
		return "throw"
	return "wait" if uses >= 2 else "now"


## The press of `b` on held `it` at `now` waits (on_press "wait", or "arm" with `arms`).
func start(b: StringName, it: ItemRef, now: int, arms := false) -> void:
	button = b
	item = it
	pressed_ms = now
	arming = arms


func waiting() -> bool:
	return button != StringName() and item != null


## Nothing waits any more (a screen opened, the window lost focus, the hand changed).
func cancel() -> void:
	button = StringName()
	item = null
	arming = false


## How long the waiting button has been held at `now`, ms (0 when none waits).
func held_ms(now: int) -> int:
	return maxi(now - pressed_ms, 0) if waiting() else 0


## Each frame while one waits: "" still waiting (or none waits), "click" let go before `hold_ms`, "menu" held
## `hold_ms` (for an arming press: it arms). Either ends the wait; take `item` and `arming` first.
func tick(now: int, down: bool, hold_ms: int) -> String:
	if not waiting():
		return ""
	var out := ""
	if not down:
		out = "click"
	elif now - pressed_ms >= hold_ms:
		out = "menu"
	if out != "":
		button = StringName()
	return out


## A click's use was sent at `now`: CDDA's direction prompt for it (if any) is answered with `square` (under the
## crosshair; null none) when it is next to the prompt's origin, else with `facing` (the square faced).
func expect_direction(square: Variant, facing: Vector3i, now: int) -> void:
	ask = {"square": square, "facing": facing, "until": now + ASK_MS}


## The answer to CDDA's direction prompt `req` when a click's use waits for one (`a`, HandUse.ask), else {}: the
## crosshair's square relative to the prompt's `origin` when it is one of the eight around on the same level, else
## the faced square's; {} when neither is.
static func answer_for(a: Dictionary, req: Dictionary, now: int) -> Dictionary:
	if a.is_empty() or not a.get("until") is int or now > int(a["until"]) or req.get("kind", "") != "direction" \
			or not req.get("id") is int:
		return {}
	var o: Variant = req.get("origin")
	if not o is Vector3i:
		return {}
	for k: String in ["square", "facing"]:
		var s: Variant = a.get(k)
		if s is Vector3i and GrabController.adjacent((s as Vector3i) - (o as Vector3i)):
			return {"id": req["id"], "pos": (s as Vector3i) - (o as Vector3i)}
	return {}
