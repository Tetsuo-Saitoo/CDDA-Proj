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


## VR (lead-vr's OK, 2026-12-21): a trigger with nothing else to do uses the carried item `it` in that hand when it
## isn't a weapon and its main use is a use action (a flashlight, a lighter, a radio). Food, drink and books keep
## their VR gestures (mouth, first aid); a weapon keeps its swing.
static func vr_uses(def: IdTables.Def, it: ItemRef) -> bool:
	return def != null and it != null and it.carried and def.weapon == 0 and def.main_use == IdTables.MAIN_USE_USE


## A press on a held item with `uses` CDDA use actions (IdTables.Def.uses): "now" use it at once, "wait" wait for
## the release (its use) or the hold (the menu of its uses).
static func on_press(uses: int) -> String:
	return "wait" if uses >= 2 else "now"


## The press of `b` on held `it` at `now` waits (on_press "wait").
func start(b: StringName, it: ItemRef, now: int) -> void:
	button = b
	item = it
	pressed_ms = now


func waiting() -> bool:
	return button != StringName() and item != null


## Nothing waits any more (a screen opened, the window lost focus, the hand changed).
func cancel() -> void:
	button = StringName()
	item = null


## How long the waiting button has been held at `now`, ms (0 when none waits).
func held_ms(now: int) -> int:
	return maxi(now - pressed_ms, 0) if waiting() else 0


## Each frame while one waits: "" still waiting (or none waits), "click" let go before `hold_ms`, "menu" held
## `hold_ms`. Either ends the wait; `item` is cleared with it, so take it first.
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
