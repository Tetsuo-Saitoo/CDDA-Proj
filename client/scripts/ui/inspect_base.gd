extends Control
## Part of InspectView (inspect_view.gd), the bottom of its extends chain: the constants and state every part
## shares, the status line, the mouse mode, the slot getters, the item lookups (live tile, active) and the small
## builders (labels, styles, slots, bar buttons) the other parts use. Each part only calls the parts below it.

const HAND := "inspect"          # the Hands id of moves started here
const COLUMN_W := 240.0
const INDENT := 14.0
const MAX_STATUS := 200
const PENDING := Color(1, 1, 1, 0.4)
const DIM := Color(0.65, 0.65, 0.7)
const BAD := Color(1.0, 0.5, 0.45)
const BOX := Color(0.7, 0.85, 1.0)   # container rows
const SELECTED := Color(0.25, 0.4, 0.7, 0.5)
const TICK_ON := "[x]"
const TICK_OFF := "[ ]"
const ROW_H := 32.0              # rows, [ ] boxes and bar buttons: tall enough for a VR laser pointer (lead-vr)
const MAX_BATCH := 256           # items one drag moves, and the most that can be selected
const MARQUEE_MIN_PX := 4.0      # a press on empty space that moves less is a click (selects none)
const BATCH_STEP_MS := 30000     # an item still busy after this is given up (ItemActions times out at 5 s)
const CANT := "You can't move that there now."
const CANT_TAKE := "You can't take that now."
const TAKE_OFF := "Take off"
const CANT_FIT := "You can't fit that now."
const CANT_TAKE_OFF := "You can't take that off now."
const ACTIVE := Color(1.0, 0.86, 0.3)   # an active item's name and glow (lit, switched on, armed, running)
const ACTIVE_AT := 7             # CDDA's item::active in a Snapshot.item_states state (an older bridge: not there)
const MAX_PINNED := 8            # active items listed again at the top (the rest: "... and N more")
const HAND_ROWS := 3             # rows a hand (or the Active list) shows before it scrolls
const PIN_ROW_H := 40.0          # a pinned row: its name and where it is
const HOLD := {"left": "Hold in left hand", "right": "Hold in right hand"}
const MAX_HOLDS_SENT := 32       # holds and takes waiting for CDDA's answer, remembered for a refusal's hand
const SCROLL_HOLD_FRAMES := 1    # frames after a rebuild that put a list cut short by its layout back (_scroll_step)

var hands: Hands
var actions: ItemActions
## (set_to: int) -> int: sets the mouse mode when set_to >= 0 and returns the mode now. Not set: Input.mouse_mode
## (tests set a fake).
var mouse_hook := Callable()
## The columns shown (InventoryModel.columns, newest rebuild).
var cols: Array[Dictionary] = []
## The status line: the last refusal or local "can't".
var status := ""
## G2: the hotbar (main's): while the view is open, a hotbar key puts the one selected item's type in that slot.
var hotbar: Hotbar
## The rows picked to act on together: uid -> itype.
var selection := {}

var _prev_mouse: int = Input.MOUSE_MODE_VISIBLE
var _dirty := false
var _forced := false     # _dirty from the view's own change (an action sent or judged): rebuilt even if the rows match
var _shown_key: Array = []   # what the last rebuild drew (_view_key): a snapshot that changes none of it rebuilds nothing
var _scrolls := {}       # list key (column id, "hands:<hand>", "active") -> its ScrollContainer
var _scroll_keep := {}   # list key -> where it was scrolled before the last rebuild (_hold_scroll, _scroll_step)
var _scroll_frames := 0  # frames left that _scroll_step puts the lists back
var _box: HBoxContainer
var _head: Label
var _status: Label
var _bar: HBoxContainer   # what to do with the selection
var _bar_drop: Button
var _into_box: HBoxContainer
var _bar_unload: Button
var close_button: Button
var _bar_stop: Button
var _bar_clear: Button
var _batch_op := "move"  # "move" (to _batch_target) or "unload"
var _row_slots := {}     # uid -> InspectSlot
var _col_slots := {}     # column id -> InspectSlot
var _group_slots := {}   # "column id|key" -> InspectSlot
var _ticks := {}         # uid -> the row's [ ] box
var _mod_buttons := {}   # uid -> a gun mod row's "Take off" button (F1)
var _col_scroll := {}    # column id -> its rows' ScrollContainer (a box drag only reaches rows in sight)
var _shown := {}         # uid -> selected as its row shows it now (only changed rows are restyled)
var _row_col := {}       # uid -> column id
var _col_uids := {}      # column id -> [uid, ...] in listing order
var _anchor := -1        # the row last clicked (Shift+click selects from it)
var _click_uid := -1     # a plain press on a selected row: only it stays selected when let go without a drag
var _paint := false      # a [ ] box was pressed and the button is still down
var _paint_on := false   # what the rows a drag passes become
var _paint_uid := -1     # the row the drag is on
var _row_press := false  # the press being handled was on an item row (row_input ran first): no box select
var _marquee := false    # a box select from empty space is going on
var _marquee_from := Vector2.ZERO   # where it started (global canvas position)
var _marquee_base := {}  # what was selected when it started with Ctrl (else nothing)
var _marquee_add := false
var _marquee_moved := false
var _marquee_box: Panel  # the box drawn while it goes on
var _menu: PopupMenu     # the right-click menu: the selection bar's actions
var _menu_buttons: Array[Button] = []
var menu_at := Vector2i.ZERO   # where the right-click menu last opened (screen position; the row clicked)
var _rows_by_uid := {}   # uid -> row of `cols`
var _batch: Array = []   # {inspect_uid, type} still to move, in order
var _batch_target := {}
var _batch_at: Variant = null   # the square the hands reached from when the batch started (moving away stops it)
var _batch_now := -1     # the item moving now
var _batch_since := 0    # when it was sent (ms)
var _batch_failed := false   # the item moving now was refused or couldn't be sent
var _batch_total := 0    # items in the batch; 0 = none running
var _batch_bad := 0
var _batch_why := ""
## True when the main hand is the left one (main's: HudSettings or, in VR, VrSettings): which hand the hands
## strip shows on the left and the Hold in left / right hand entries pick. Unset: right-handed.
var main_on_left := Callable()
## "main" / "off" -> what a click and a hold do with what that hand holds (main's HandTip line, "" none), shown as
## its slot's tooltip in the hands strip. Unset: no tip.
var tip_of := Callable()
var _hands_box: HBoxContainer   # fixed above the columns: the two hands, then the Active list
var _hand_why := {}      # "main" / "off" -> CDDA's last refusal of a hold or take into that hand, shown under it
var _hold_for := {}      # uid -> the hand a hold or take of it went to (its refusal shows there), MAX_HOLDS_SENT
var _pin_slots := {}     # uid -> its row in the Active list (the item's own row is in _row_slots)
var _pin_shown := {}     # uid -> selected as its pinned row shows it now
var _row_scroll := {}    # uid -> the ScrollContainer its row is in (a hand's list or its column's)
var _bar_hold := {}      # "left" / "right" -> the bar's Hold in ... hand button
var _sel_style := _style(SELECTED, 0)
var _no_style := StyleBoxEmpty.new()


## A new snapshot (main): rebuilt on the next frame while open, only when it changes what the view shows (the rows,
## their tiles and glow, the hands' order); a rebuild keeps each list where it was scrolled.
func refresh() -> void:
	_dirty = true


## The view's own change (an action sent or judged, a refusal under a hand): rebuilt on the next frame while open.
func _redraw() -> void:
	_dirty = true
	_forced = true


## The slot of item `uid`'s row, of a column, or of a group (pocket index / square), null if none shown.
func row_slot(uid: int) -> InspectSlot:
	return _row_slots.get(uid)


func column_slot(id: String) -> InspectSlot:
	return _col_slots.get(id)


func group_slot(id: String, key: Variant) -> InspectSlot:
	return _group_slots.get(_gkey(id, key))


## Item `uid`'s [ ] box, null if its row isn't shown.
func tick_box(uid: int) -> Label:
	return _ticks.get(uid)


## Live item tiles: item `uid`'s state from the newest snapshot (Snapshot.item_states) as an ItemTile, {} when the
## snapshot has none for it or it shows nothing. Its row gets an ItemTileView behind it and the amount.
func tile_of(uid: int) -> Dictionary:
	var w: WorldView = hands.world if hands != null else null
	return ItemTile.for_item(w.snapshot, w.tables, uid) if w != null else {}


## A button of the selection bar (or of `parent`) that calls `call` when pressed.
func _bar_button(text: String, call: Callable, tip: String, parent: Control = null) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = ROW_H
	b.pressed.connect(call)
	(parent if parent != null else _bar).add_child(b)
	return b


func _say(text: String) -> void:
	status = text
	_status.text = text
	_status.visible = text != ""


func _mouse(set_to := -1) -> int:
	if mouse_hook.is_valid():
		var m: Variant = mouse_hook.call(set_to)
		return m if m is int else Input.MOUSE_MODE_VISIBLE
	if set_to >= 0:
		Input.mouse_mode = set_to as Input.MouseMode
	return Input.mouse_mode


## CDDA's reason the off hand can't hold anything now (Snapshot.player_offhand_blocked, cleaned), "" when it can.
func offhand_blocked() -> String:
	var w: WorldView = hands.world if hands != null else null
	var s: String = w.snapshot.player_offhand_blocked if w != null and w.snapshot != null else ""
	return InventoryModel.clean(s, MAX_STATUS)


## CDDA counts item `uid` active: lit, switched on, an armed timer, a running cooker (the bridge leaves out food
## that only warms or cools, corpses that will rise and drying items). False from a bridge too old to say.
func is_active(uid: int) -> bool:
	var w: WorldView = hands.world if hands != null else null
	var s: Variant = w.snapshot.item_states.get(uid) if w != null and w.snapshot != null else null
	return s is PackedInt32Array and (s as PackedInt32Array).size() > ACTIVE_AT and s[ACTIVE_AT] == 1


func _slot(target: Dictionary) -> InspectSlot:
	var s := InspectSlot.new()
	s.view = self
	s.target = target
	s.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return s


static func _totals(d: Dictionary) -> String:
	return "%s, %s" % [InventoryModel.weight_text(d["weight_g"]), InventoryModel.volume_text(d["volume_ml"])]


static func _gkey(id: String, key: Variant) -> String:
	return "%s|%s" % [id, key]


static func _label(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _style(bg: Color, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(4)
	s.set_content_margin_all(margin)
	return s
