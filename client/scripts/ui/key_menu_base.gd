extends PanelContainer
## Part of KeyMenu (key_menu.gd), the bottom of its extends chain: its signals, constants and shared state, the
## margins, which page shows (Options, Keys or the Cheats page), closing, and the key list's slot texts and the
## pad's pick on it. Each part only calls the parts below it.

signal closed
signal hud_changed   # a HudSettings value changed (and was saved)
signal quit_to_menu   # "Save and quit to menu" pressed (main.gd: CDDA's save and quit)
signal options_opening   # open(), just before the Options rows are redrawn: rows kept elsewhere read their values (VrOptions)

const SLOTS := 2
const PAD_SLOTS := 2
const MARGIN := Vector2(60, 50)          # px around the menu; less on a small window (MARGIN_SHARE of it)
const MARGIN_SHARE := Vector2(0.047, 0.07)
const LIST_MIN_H := 80.0       # px a page (Options, the key list, Cheats) keeps at least, when the window allows
const LABEL_MIN_W := 160.0     # an action's text wraps down to this
const PAD_SLOT := SLOTS   # slot index of the first pad column (more bindings than columns show as +N)
const LAST_SLOT := SLOTS + PAD_SLOTS - 1
const WARN := Color(1.0, 0.75, 0.3)

var save_path := InputActions.FILE
var _buttons := {}            # action -> [key Button, key Button, pad Button, pad Button]
var _status: Label
var _capture: Array = []      # [action, slot] while waiting for a key
var _pending_mod := KEY_NONE  # a modifier pressed while capturing, bound alone if let go first
var _box: VBoxContainer
var hud: HudSettings          # set by add_hud_settings
var hud_path := HudSettings.FILE
## The Options page (add_hud_settings; add_hints too): the settings as rows under section headings.
var options: OptionsList
const PAGE_OPTIONS := "options"
const PAGE_KEYS := "keys"
var _page := PAGE_KEYS        # the page under the Cheats page: Options (open's default when there are options) or Keys
var page_button: Button       # the bottom bar's Options / Keys swap (shown when there are options)
var reset_button: Button      # "Reset all keys": on the Keys page only
var cheat_page: CheatPanel    # set by add_cheat_page
var cheat_scroll: ScrollContainer   # holds it: the page scrolls when taller than the menu (small window, VR panel)
var cheats_button: Button
## "Save and quit to menu": shown with show_quit_to_menu (a live game); closes the menu and emits quit_to_menu.
var quit_button: Button
## --test / --cheats: the Cheats page is there this session whatever the debug switch says.
var cheats_forced := false:
	set(v):
		cheats_forced = v
		if cheats_button != null:
			_update_cheats_button()
var _title: Label
var _scroll: ScrollContainer            # the key list (the Keys page)
var _settings_scroll: ScrollContainer   # the Options page: holds `options`, scrolls when taller than the menu
## The slot picked with the pad: (row in InputActions.ACTIONS, slot); row -1 = none picked yet.
var cursor := Vector2i(-1, PAD_SLOT)
var _axis_held := {}   # stick axis -> -1 / 0 / 1 as last pushed: one step per push
const PICKED := Color(1.0, 0.8, 0.35)
## ui_* actions that work the Cheats page's controls (the VR stick) -> their step.
const CHEAT_ACTIONS := {&"ui_up": -1, &"ui_down": 1, &"ui_left": -1, &"ui_right": 1, &"ui_accept": 0}
const KEYS_TITLE := ("Keys: click a slot, then press a key or mouse button (pad column: a pad button or stick).  "
		+ "Esc cancels  Backspace clears  F1 / Esc closes.  Pad: D-pad picks, A sets, B / Start closes.  "
		+ "In the game Esc / Start backs out of one thing per press, then opens this menu")
const OPTIONS_TITLE := ("Options.  Up / Down pick a setting, Left / Right or Enter change it, or click it.  "
		+ "Esc / F1 closes.  Pad: the D-pad picks and changes, A changes, B / Start closes.")
const CHEATS_TITLE := ("Cheats (testing).  F1 / Esc closes.  Pad: D-pad picks, left / right change, A presses, "
		+ "X back, B / Start closes")


## The menu's margins: less on a small window (MARGIN_SHARE of it), so the pages keep their room.
func _fit_margins() -> void:
	if not is_inside_tree():
		return
	var area := get_parent_area_size()
	var m := Vector2(minf(MARGIN.x, roundf(area.x * MARGIN_SHARE.x)), minf(MARGIN.y, roundf(area.y * MARGIN_SHARE.y)))
	if not is_equal_approx(offset_left, m.x) or not is_equal_approx(offset_top, m.y):
		offset_left = m.x
		offset_right = -m.x
		offset_top = m.y
		offset_bottom = -m.y


func cheats_allowed() -> bool:
	return cheat_page != null and (cheats_forced or (hud != null and hud.debug_cheats))


func showing_cheats() -> bool:
	return cheat_page != null and cheat_page.visible


## Swaps the page shown (Options or Keys) for the Cheats page (on) or back. The page only opens while cheats are
## allowed.
func show_cheats(on: bool) -> void:
	on = on and cheats_allowed()
	_capture = []
	refresh()
	if cheat_page != null:
		cheat_page.visible = on
		cheat_scroll.visible = on
		if on:
			cheat_page.refresh()
	_show_page()


## Shows page `p`: PAGE_OPTIONS (the Keys page while there are no options) or PAGE_KEYS; the Cheats page closes.
func show_page(p: String) -> void:
	if p != PAGE_OPTIONS and p != PAGE_KEYS:
		return
	_page = PAGE_KEYS if p == PAGE_OPTIONS and options == null else p
	if showing_cheats():
		cheat_page.visible = false
		cheat_scroll.visible = false
	_capture = []
	refresh()
	_show_page()


## The Options page shows (not the key list, not the Cheats page).
func showing_options() -> bool:
	return options != null and _page == PAGE_OPTIONS and not showing_cheats()


## The page as it is now: the Options scroll, the key list or the Cheats page; the title and bar buttons to match.
func _show_page() -> void:
	var cheats := showing_cheats()
	var opts := showing_options()
	_settings_scroll.visible = opts
	_scroll.visible = not cheats and not opts
	_title.text = CHEATS_TITLE if cheats else (OPTIONS_TITLE if opts else KEYS_TITLE)
	page_button.visible = options != null and not cheats
	page_button.text = "Keys" if opts else "Options"
	reset_button.visible = not cheats and not opts
	if cheats_button != null:   # on the Cheats page: back to the page it came from
		cheats_button.text = ("Options" if _page == PAGE_OPTIONS and options != null else "Keys") if cheats else "Cheats"


func _update_cheats_button() -> void:
	cheats_button.visible = cheats_allowed()
	if not cheats_allowed() and showing_cheats():
		show_cheats(false)


func close() -> void:
	_capture = []
	visible = false
	closed.emit()


func refresh() -> void:
	for a: StringName in _buttons:
		var keys := InputActions.slots(a)
		for s in SLOTS:
			var b: Button = _buttons[a][s]
			b.text = InputActions.event_label(keys[s]) if s < keys.size() else "-"
			if s == SLOTS - 1 and keys.size() > SLOTS:
				b.text += " +%d" % (keys.size() - SLOTS)
		var pads := InputActions.pad_slots(a)
		for s in PAD_SLOTS:
			var p: Button = _buttons[a][PAD_SLOT + s]
			p.text = InputActions.event_label(pads[s]) if s < pads.size() else "-"
			if s == PAD_SLOTS - 1 and pads.size() > PAD_SLOTS:
				p.text += " +%d" % (pads.size() - PAD_SLOTS)
	_show_cursor()


## Highlights the slot picked with the pad and scrolls it into view.
func _show_cursor() -> void:
	var picked: Button = null
	if cursor.x >= 0 and cursor.x < InputActions.ACTIONS.size():
		picked = (_buttons[InputActions.ACTIONS[cursor.x][0]] as Array)[cursor.y]
	for a: StringName in _buttons:
		for b: Button in _buttons[a]:
			b.modulate = PICKED if b == picked else Color.WHITE
	if picked != null and _scroll.is_inside_tree():
		_scroll.ensure_control_visible(picked)


## Moves the pad's pick by `step` (x = slot, y = row); the first move picks the first row's pad slot.
func move_cursor(step: Vector2i) -> void:
	if cursor.x < 0:
		cursor = Vector2i(0, PAD_SLOT)
	else:
		cursor = Vector2i(clampi(cursor.x + step.y, 0, InputActions.ACTIONS.size() - 1), clampi(cursor.y + step.x, 0, LAST_SLOT))
	_show_cursor()
