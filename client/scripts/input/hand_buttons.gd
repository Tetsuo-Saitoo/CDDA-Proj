class_name HandButtons
extends RefCounted
## Mouse = two hands, slice 2 (user, 2026-11-27; PLAN.md E6; the coordinator's OK, 2026-11-30): in the views that
## capture the mouse (CursorMode.CAPTURE_VIEWS) the `hand_left` (LMB) and `hand_right` (RMB) actions are the left
## and right hand (main or off by HudSettings.hand_for), by what that hand holds and what is under the crosshair
## (main.gd _hand_plan), first that fits:
## - a gun wielded, its hand's button (gun_button: the main hand's; user, 2026-12-01): a click fires at the
##   crosshair at once; held, it aims (CDDA's fire targeting, steadied a step at a time while held); let go, it fires;
##   Esc while held cancels; CDDA's aiming again after the shot is cancelled unless the button is pressed again;
## - not a weapon, with a main use (IdTables.Def.main_use: food, a book, a use action; also food or drink in a
##   container, main.gd): CDDA's own use of it, even with a creature in reach (click-to-use, user 2026-12-21;
##   HandUse: held, its menu of uses instead);
## - a creature in reach: struck with what the hand holds, or punched (a crowbar is a tool and a weapon);
## - a tool or container (USE_CATEGORIES): CDDA's examine of the square you face (USE_ACTION by queue_action_at:
##   CDDA's own menus and prompts, nothing starts without them; not E's fp3d_use, which fills, pours and siphons
##   at once);
## - empty: an item, door or drawer is grabbed while held (a quick click takes an item into the pack);
## - else stairs under the crosshair are taken; else nothing.
## A hand button never smashes and never swings at the square you face (click_strike): that stays on keys 1 / 2
## (hand_off / hand_main). The other views keep LMB / RMB as click / look. The defaults are here, for the user to
## change.
## Slice 2b (the coordinator's OK, 2026-11-30): each button's hand holds its own (HAND_IDS, GrabController), so an
## item can be carried in each hand; both carrying, they float CARRY_SIDE_M either side of the crosshair, the wheel
## and the turn keys move the one grabbed last, one door leaf at a time. With a gun wielded RMB aims, so only LMB
## carries. No rules of the client's own: CDDA's weight, volume and throw rules decide each move (the same one-item
## actions as one hand's and VR's), and a refusal shows its reason.

const LEFT := &"hand_left"
const RIGHT := &"hand_right"
## The button of a right-handed player's gun hand (gun_button), the default.
const AIM_BUTTON := RIGHT
## A gun in the off hand: its button queues this (CDDA's fire for that gun, the bridge's; slice 3, part 2).
const OFF_FIRE := "fp3d_fire_off"
## CDDA item categories that a click uses on what you face (no creature in reach).
const USE_CATEGORIES: Array[String] = ["tools", "container"]
## CDDA's item category of weapons with no weapon_category of their own: grenades, molotovs, dynamite, a baton. Never
## click-to-use: a grenade's first use pulls its pin (lead-vr, 2026-12-28); they keep a weapon's click.
const WEAPONS := "weapons"
## What such a click asks CDDA for, at the square you face (LiveSession.queue_action_at).
const USE_ACTION := "examine"
## The Hands id of each button's hand (GrabController): the left one is the mouse's own, as `click` elsewhere.
const HAND_IDS := {LEFT: "mouse", RIGHT: "mouse_r"}
## Both hands carrying: each item floats this far to its side of the crosshair (the left button's left), metres.
const CARRY_SIDE_M := 0.2


## The button of the hand the wielded gun is in: the main hand's (HudSettings.hand_for), the right unless
## `left_hand_main`.
static func gun_button(left_hand_main: bool) -> StringName:
	return LEFT if left_hand_main else RIGHT


## What a hand holding an item of `def` (null: nothing) does with a click: "empty", "gun", "arm" / "throw" (an
## explosive, by IdTables.Def.arm: a hold arms it, armed a click throws it), "item" (not a weapon, with a main use:
## click-to-use), "use" or "strike". A weapon (IdTables.Def.weapon, or CDDA's category WEAPONS) keeps its click.
static func kind_of(def: IdTables.Def) -> String:
	if def == null:
		return "empty"
	if def.gun != "":
		return "gun"
	if def.arm == IdTables.ARM_ARMS:
		return "arm"     # an explosive: a hold arms it (HandUse.on_press)
	if def.arm == IdTables.ARM_LIVE:
		return "throw"   # armed: a click throws it
	if def.weapon == 0 and def.category != WEAPONS and def.main_use != IdTables.MAIN_USE_NONE:
		return "item"
	if def.category in USE_CATEGORIES:
		return "use"
	return "strike"


## A press of `button`: "aim", "item" (click-to-use, an explosive's arm or throw: HandUse.on_press), "use", "strike", "grab" (else stairs) or "stairs" (only stairs,
## if any). `kind`: what that hand holds (kind_of); `gun_wielded`: a gun in the main hand; `creature`: an aimed
## strike would reach a creature under the crosshair (click_strike not "").
static func plan(button: StringName, kind: String, gun_wielded: bool, creature: bool, gun_hand := AIM_BUTTON) -> String:
	if button == gun_hand and gun_wielded:
		return "aim"
	if kind in ["item", "arm", "throw"]:
		return "item"
	if creature:
		return "strike"
	if kind == "use":
		return "use"
	return "grab" if kind == "empty" else "stairs"


## A strike key's action (AimController.strike_action for `hand`) kept only when it is aimed at a creature: a
## smash (SMASH_AT, its square dropped from `aim`) or a plain strike the way you face is "".
static func click_strike(aim: AimController, act: String, hand: String) -> String:
	if act == AimController.AT_ACTION or act.begins_with("fp3d_attack_%s_aim_" % hand):
		return act
	if act == AimController.SMASH_AT and aim != null:
		aim.smash_square = null
	return ""
