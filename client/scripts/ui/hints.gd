class_name Hints
extends PanelContainer
## G6 onboarding (flat screen): one-time hints at the top right. main calls trigger(id) when the moment comes (the
## first turn in a game, the first Tab view, the first question from the game, and what due() finds in a snapshot:
## the first hostile in sight, hunger or thirst, bleeding); each id shows once, ever,
## for SHOW_S seconds, one after another. `{action}` in a text becomes that action's first key (InputActions.key_of),
## so a rebound key reads right. Seen ids and the on / off switch (the F1 menu's Hints box) are kept in
## user://hints.cfg, read as hostile: size cap, UserFiles.cfg_refusal, only known ids, a non-bool leaves hints on.
## VR (lead-vr): its own ids and words (VR_TEXTS, "vr_" ids, one short line naming the button; no {action} keys), in
## the same seen set, file and switch; VrHint draws the one shown (text_of) in the headset, and main triggers the
## "vr_" ids instead of the flat ones while VR runs (VR_START on the first turn, vr_id() for due() and the others).

const FILE := "user://hints.cfg"
const MAX_FILE_BYTES := 8 << 10
const SHOW_S := 14.0
const MAX_QUEUE := 8
const TEXTS := {
	"start": "Move the mouse to look around; {cursor} shows the cursor (top-down and outside: hold {look} to look). "
			+ "{step_forward} {step_left} {step_back} {step_right} or "
			+ "the number pad take a step. {use_held} takes or uses what you look at, {inspect} shows your things and "
			+ "the ground, {character} your character. F1: keys and options.",
	"inspect": "Drag items between your hands, your bags and the ground. Select one and press {hotbar_1} to "
			+ "{hotbar_8} to put it on the hotbar; that key then takes it into your hand. {inspect} or Esc closes.",
	"prompt": "The game is asking: click a choice or press its key. Esc cancels.",
	"hostile": "Something hostile is in sight (red on the compass). Step into it to attack, or strike with "
			+ "{hand_main} (main hand) or {hand_off} (off hand); {cdda_fire} fires a gun you hold.",
	"eat": "Hungry or thirsty: hold food or a drink and press {cdda_eat}; with empty hands {cdda_eat} lists "
			+ "what you can eat or drink.",
	"bleed": "You are bleeding (the body bars at the left show where): press {cdda_apply} and pick a bandage or a "
			+ "first aid kit.",
	"tired": "You are getting tired: find somewhere safe, ideally a bed, and press {cdda_sleep} to sleep. "
			+ "{cdda_wait} waits longer than one turn.",
}
## The VR hints (lead-vr): at most about 60 characters, which button does what, second person, present tense.
const VR_TEXTS := {
	"vr_start": "Push one stick to walk and the other to turn.",
	"vr_take": "Hold the grip near an item to take it; let go to drop it.",
	"vr_pack": "Reach over your shoulder and grip to open your pack.",
	"vr_wrist": "Turn your off-hand wrist toward you to see your health.",
	"vr_menu": "Press the left menu button for settings and inventory.",
	"vr_prompt": "Point at an answer and pull the trigger; B or Y cancels.",
	"vr_inspect": "Drag items with the trigger; B or Y closes this.",
	"vr_hostile": "Danger near: swing at it, or aim a gun and pull the trigger.",
	"vr_tired": "You are tired: press the left menu button and pick Sleep.",
	"vr_gun": "Pull the trigger to fire where the gun points.",
	"vr_mag": "Grip under the handle with your other hand to unload.",
	"vr_mods": "Let go of the mod where it glows green to fit it.",
	"vr_mod_off": "Grip a mod on your gun and pull to take it off.",
	"vr_vise": "Let go of your gun at the vise to leave it there.",
	"vr_eat": "Bring food or a drink to your mouth and hold it there.",
	"vr_bleed": "Hold a bandage to the hurt part of your body for a moment.",
	"vr_map": "Drag the map with your other hand's trigger.",
}
## The VR hints of the first turn, in order.
const VR_START: Array[String] = ["vr_start", "vr_take", "vr_pack", "vr_wrist", "vr_menu"]
## CDDA's hunger effects that mean "eat something" (not full, not engorged).
const HUNGRY_EFFECTS := ["hunger_hungry", "hunger_very_hungry", "hunger_near_starving", "hunger_starving",
		"hunger_famished"]

var path := UserFiles.at(FILE)   # a test run's own folder
## False: nothing is written (main, under a test runner's own SceneTree script: a test never uses up the player's
## hints).
var persist := true
var enabled := true
var seen := {}                   # id -> true, once triggered
var queue: Array[String] = []    # ids waiting to show
var shown := ""                  # the id on screen, "" none
var _left := 0.0
var _label: Label


const TOP := 44.0   # px from the top, under the compass; main moves it below the HUD's top right marks


func _init() -> void:
	name = "Hints"
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_right = -12
	offset_top = TOP
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(380, 0)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	visible = false


## `text` with each {action} as its first key ("-" unbound); an unknown name stays as written, without braces.
static func fill(text: String) -> String:
	var out := text
	var i := out.find("{")
	while i >= 0:
		var j := out.find("}", i)
		if j < 0:
			break
		var act := StringName(out.substr(i + 1, j - i - 1))
		var key := InputActions.key_of(act) if InputMap.has_action(act) else String(act)
		out = out.substr(0, i) + key + out.substr(j + 1)
		i = out.find("{", i + key.length())
	return out


## A hint id of either table.
static func known(id: String) -> bool:
	return TEXTS.has(id) or VR_TEXTS.has(id)


## Hint `id`'s text as shown: a flat one with its keys filled in, a VR one as written; "" for an unknown id.
static func text_of(id: String) -> String:
	if TEXTS.has(id):
		return fill(TEXTS[id])
	return VR_TEXTS.get(id, "")


## The VR hint for flat hint `id` ("hostile" -> "vr_hostile"), "" when VR has none (no way to do it in VR yet).
static func vr_id(id: String) -> String:
	return "vr_" + id if VR_TEXTS.has("vr_" + id) else ""


## The hints the game calls for now (main asks each snapshot in play): "hostile" for a hostile creature in sight,
## "eat" for hunger (HUNGRY_EFFECTS) or thirst (HudData's HURT or worse), "bleed" for a bleeding body part, "tired"
## for sleepiness at CDDA's Tired or worse (HURT).
## trigger() then refuses the ones already seen.
static func due(snap: Snapshot, hud: HudData) -> Array[String]:
	var out: Array[String] = []
	if snap != null and snap.creatures.any(func(c: Snapshot.Creature) -> bool: return c.is_hostile()):
		out.append("hostile")
	var hungry := snap != null and snap.player_effects.any(func(e: Dictionary) -> bool:
		return str(e.get("id", "")) in HUNGRY_EFFECTS)
	var thirst: Variant = hud.needs.get("thirst", {}).get("level", HudData.UNKNOWN) if hud != null else null
	if hungry or (thirst is int and thirst >= HudData.HURT):
		out.append("eat")
	if hud != null and hud.body.any(func(p: Dictionary) -> bool: return int(p.get("bleed", 0)) > 0):
		out.append("bleed")
	var tired: Variant = hud.needs.get("sleepiness", {}).get("level", HudData.UNKNOWN) if hud != null else null
	if tired is int and tired >= HudData.HURT:
		out.append("tired")
	return out


## Shows hint `id` once (queued behind the one showing). False when off, unknown or already seen.
func trigger(id: String) -> bool:
	if not enabled or not known(id) or seen.has(id) or queue.size() >= MAX_QUEUE:
		return false
	seen[id] = true
	var err := save_file()
	if err != OK:
		push_warning("hints not saved: %s" % error_string(err))
	queue.append(id)
	if shown == "":
		_next()
	return true


## The hint on screen goes; the next one waiting shows.
func dismiss() -> void:
	_next()


## Counts the shown hint down by `delta` seconds (main's frame; tests call it).
func tick(delta: float) -> void:
	if shown == "":
		return
	_left -= delta
	if _left <= 0.0:
		_next()


func _process(delta: float) -> void:
	tick(delta)


## The F1 menu's Hints box: off clears what is showing or waiting. Saved.
func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		queue.clear()
		_next()
	save_file()


## The F1 menu's "Show hints again": every hint can show once more. Saved.
func reset() -> void:
	seen.clear()
	save_file()


func _next() -> void:
	if queue.is_empty():
		shown = ""
		visible = false
		return
	shown = queue.pop_front()
	_label.text = text_of(shown)
	_left = SHOW_S
	visible = true


## Reads the file; returns "" or why it was ignored (missing is not an error).
func load_file() -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return "cannot open %s" % path
	if f.get_length() > MAX_FILE_BYTES:
		return "%s is over %d bytes" % [path, MAX_FILE_BYTES]
	var text := f.get_as_text()
	var bad := UserFiles.cfg_refusal(text)
	if not bad.is_empty():
		return "%s has %s, ignored" % [path, bad]
	var cfg := ConfigFile.new()
	if cfg.parse(text) != OK:
		return "%s doesn't parse" % path
	var on: Variant = cfg.get_value("hints", "enabled", true)
	enabled = on if on is bool else true
	seen.clear()
	var v: Variant = cfg.get_value("hints", "seen", [])
	if v is Array or v is PackedStringArray:
		# At least 64: unknown ids (a newer build's) or repeats first must not push known ones past the cut.
		for id: Variant in Array(v).slice(0, maxi(64, TEXTS.size() + VR_TEXTS.size())):
			if id is String and known(id):
				seen[id] = true
	return ""


func save_file() -> Error:
	if not persist:
		return OK
	var cfg := ConfigFile.new()
	cfg.set_value("hints", "enabled", enabled)
	var ids: Array[String] = []
	for t: Dictionary in [TEXTS, VR_TEXTS]:
		for id: String in t:
			if seen.has(id):
				ids.append(id)
	cfg.set_value("hints", "seen", ids)
	return cfg.save(path)
