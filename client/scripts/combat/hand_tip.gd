class_name HandTip
extends RefCounted
## Click-to-use's tip (user, 2026-12-28): one short line saying what a click and a hold do with what a hand holds,
## in CDDA's words: "Click: eat · Hold: other uses", "Click: turn on", "Hold to arm", "Click: throw". The words come
## from the fork's id tables (IdTables.Def.use_name, arm), the same source the click itself decides by, and the
## choice follows main.gd's (_hand_plan, _hand_use_press, _use_held), so the tip can't disagree with the click.
## HandsPanel.show_tip shows it when an item comes into a hand or changes (armed, switched on); the Tab strip's hand
## slot shows it as its tooltip (InspectView.tip_of). Key help off (HudSettings.key_help) leaves only the
## explosives' tips, which always show.

const MAX_CHARS := 40
const ARM := "Hold to arm"
const THROW := "Click: throw"
const OTHER_USES := " · Hold: other uses"


## The tip for a hand holding an item of `def` (null: nothing). `eaten`: the def of what a click eats or drinks
## (ItemActions.consumed_type: the item itself, or a bottle's water), null when a click doesn't consume. "" for none:
## an empty hand, a weapon, a rock, or key help off for anything but an explosive.
static func text(def: IdTables.Def, eaten: IdTables.Def, key_help: bool) -> String:
	if def == null:
		return ""
	if def.arm == IdTables.ARM_ARMS:
		return ARM
	if def.arm == IdTables.ARM_LIVE:
		return THROW
	if not key_help:
		return ""
	var kind := HandButtons.kind_of(def)
	if not (kind == "item" or (eaten != null and kind in ["use", "strike"] and def.weapon == 0)):
		return ""   # main.gd's _hand_plan: no click-to-use for it
	var verb := InventoryModel.clean(eaten.use_name if eaten != null else def.use_name, IdTables.MAX_USE_NAME).to_lower()
	if verb == "":
		verb = "eat or drink" if eaten != null else "choose a use"   # an older bridge, or CDDA's own menu
	var tip := "Click: " + verb
	if HandUse.on_press(def.uses, def.arm) == "wait":
		tip += OTHER_USES
	return InventoryModel.clean(tip, MAX_CHARS)
