extends "res://scripts/ui/inspect_drop.gd"
## Part of InspectView (inspect_view.gd): building what it shows (rebuild): the columns and their rows (the live
## tile, the active glow, a gun mod's Take off), the pockets' fill bars, the hands strip, the Active list, and
## the carry bars in the top line (character).

## G2: what the character carries against what they can carry (CharacterData.carry, from the game's character
## sheet), as two bars in the top line; hidden while the sheet doesn't say.
var character: CharacterData:
	set(v):
		if character != null and character.changed.is_connected(_show_carry):
			character.changed.disconnect(_show_carry)
		character = v
		if character != null:
			character.changed.connect(_show_carry)
		_show_carry()
var _carry_box: HBoxContainer


## [[text, how full 0..1+], ...] for the top line: weight, then volume, each when the sheet has it.
static func carry_parts(c: Dictionary) -> Array:
	var out := []
	for k: Array in [["weight_g", "weight_max_g", "weight"], ["volume_ml", "volume_max_ml", "volume"]]:
		var cur := int(c.get(k[0], -1))
		var cap := int(c.get(k[1], -1))
		if cur < 0 or cap <= 0:
			continue
		var t := (InventoryModel.weight_text(cur) + " of " + InventoryModel.weight_text(cap) if k[2] == "weight"
				else InventoryModel.volume_text(cur) + " of " + InventoryModel.volume_text(cap))
		out.append([t, float(cur) / float(cap)])
	return out


func _show_carry() -> void:
	if _carry_box == null:
		return
	for c in _carry_box.get_children():
		_carry_box.remove_child(c)
		c.queue_free()
	var parts := carry_parts(character.carry) if character != null else []
	_carry_box.visible = not parts.is_empty()
	for p: Array in parts:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 1)
		v.custom_minimum_size.x = 130
		v.add_child(_label(p[0], DIM))
		v.add_child(_fill_bar(p[1]))
		_carry_box.add_child(v)
	_carry_box.tooltip_text = "What you carry, from the game. Past the weight limit you are slowed and tire faster."


## Builds the columns again from the newest snapshot (now; `fresh` false: `cols` were just made, _view_changed);
## each list stays where it was scrolled.
func rebuild(fresh := true) -> void:
	_dirty = false
	_forced = false
	var keep := _scroll_positions()
	if fresh:
		_fresh_cols()
	for box: Control in [_box, _hands_box]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_row_slots.clear()
	_pin_slots.clear()
	_pin_shown.clear()
	_row_scroll.clear()
	_col_slots.clear()
	_group_slots.clear()
	_ticks.clear()
	_mod_buttons.clear()
	_col_scroll.clear()
	_scrolls.clear()
	_shown.clear()
	_row_col.clear()
	_col_uids.clear()
	_paint = false
	for uid: int in selection.keys():   # gone, or another item under its uid now
		var it: Variant = (_rows_by_uid.get(uid, {}) as Dictionary).get("item")
		if not it is ItemRef or (it as ItemRef).type != selection[uid]:
			selection.erase(uid)
	for col in cols:
		if col["kind"] == "hands":
			_hands_box.add_child(_hands_ui(col))
		else:
			_box.add_child(_column_ui(col))
	var pins := _active_ui()   # after every row: it lists rows shown below
	if pins != null:
		_hands_box.add_child(pins)
	for b in _into_box.get_children():
		_into_box.remove_child(b)
		b.queue_free()
	for col in cols:
		if col["kind"] == "worn":
			_bar_button("Into the %s" % str(col["title"]).left(30), act.bind("into", col["id"]), "Put them all in it",
					_into_box)
	if not _row_col.has(_anchor):
		_anchor = -1
	_show_selection()
	_shown_key = _view_key()
	_hold_scroll(keep)


## Each list's scroll now (its key -> scroll_vertical; a list just rebuilt already shows its kept value).
func _scroll_positions() -> Dictionary:
	var out := {}
	for k: String in _scrolls:
		var sc := _scrolls[k] as ScrollContainer
		if sc.scroll_vertical > 0:
			out[k] = sc.scroll_vertical
	return out


## Puts each rebuilt list back where it was scrolled (`keep`, _scroll_positions): at once, its range set from its
## rows so the new, not yet laid out list doesn't cut the value to 0, and again on the next frame (_scroll_step)
## if its layout cut it short (fewer rows: as far as they go).
func _hold_scroll(keep: Dictionary) -> void:
	_scroll_keep = keep
	_scroll_frames = SCROLL_HOLD_FRAMES if not keep.is_empty() else 0
	for k: String in keep:
		var sc := _scrolls.get(k) as ScrollContainer
		if sc == null or sc.get_child_count() == 0:
			continue
		var bar := sc.get_v_scroll_bar()
		bar.page = 0.0
		bar.max_value = maxf(bar.max_value, (sc.get_child(0) as Control).get_combined_minimum_size().y)
		sc.scroll_vertical = int(keep[k])


## Each frame (_process): a list the last rebuild put back that its layout cut short, put back again (a list the
## player has scrolled since is left alone).
func _scroll_step() -> void:
	if _scroll_frames <= 0:
		return
	_scroll_frames -= 1
	for k: String in _scroll_keep:
		var sc := _scrolls.get(k) as ScrollContainer
		if sc != null and sc.scroll_vertical < int(_scroll_keep[k]):
			sc.scroll_vertical = int(_scroll_keep[k])
	if _scroll_frames == 0:
		_scroll_keep = {}


func _column_ui(col: Dictionary) -> InspectSlot:
	var id: String = col["id"]
	var slot := _slot({"kind": "column", "column": id})
	slot.custom_minimum_size = Vector2(COLUMN_W, 0)
	slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	slot.add_theme_stylebox_override("panel", _style(Color(0.12, 0.12, 0.15, 0.95), 6))
	_col_slots[id] = slot
	_col_uids[id] = []
	var v := VBoxContainer.new()
	slot.add_child(v)
	v.add_child(_label(col["title"], Color.WHITE))
	v.add_child(_label(_totals(col), DIM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(scroll)
	_col_scroll[id] = scroll
	_scrolls[id] = scroll
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	for g: Dictionary in col["groups"]:
		var gs := _slot({"kind": "group", "column": id, "key": g["key"]})
		var head := "%s   %s" % [g["title"], _totals(g)] if not (g["rows"] as Array).is_empty() else str(g["title"])
		var full := InventoryModel.fill(g)
		var hv := VBoxContainer.new()
		hv.add_theme_constant_override("separation", 1)
		hv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hv.add_child(_label(head, DIM))
		if full >= 0.0:   # a worn container's pocket: how full it is, as a thin bar under the heading
			hv.add_child(_fill_bar(full))
			gs.tooltip_text = _fill_tip(g)
		if (g["rows"] as Array).is_empty():
			# in the group's own slot: a drop on "(empty)" goes to that hand or pocket, not the column's (whose drop
			# picks the free hand: the main one when it is empty; a flare meant for the off hand went there: the
			# user, 2026-12-07)
			hv.add_child(_label("   (empty)", DIM))
		gs.add_child(hv)
		rows.add_child(gs)
		_group_slots[_gkey(id, g["key"])] = gs
		for r: Dictionary in g["rows"]:
			rows.add_child(_row_ui(id, r))
			_row_scroll[r["uid"]] = scroll
	if int(col["cut"]) > 0:
		rows.add_child(_label("... and %d more" % int(col["cut"]), DIM))
	return slot


## A pocket's fill bar: 0..1 of its width, red when full.
static func _fill_bar(full: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = "Fill"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.0
	bar.value = clampf(full, 0.0, 1.0)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE   # drops land on the group's slot under it
	var fg := StyleBoxFlat.new()
	fg.bg_color = BAD if full >= 1.0 else Color(0.45, 0.7, 0.45)
	bar.add_theme_stylebox_override("fill", fg)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.2, 0.2, 0.24)
	bar.add_theme_stylebox_override("background", bg)
	return bar


## "About 0.75 L of 1.00 L, 1.20 kg of 2.00 kg used."
static func _fill_tip(g: Dictionary) -> String:
	var parts := PackedStringArray()
	if int(g["max_ml"]) > 0:
		parts.append("%s of %s" % [InventoryModel.volume_text(g["used_ml"]), InventoryModel.volume_text(g["max_ml"])])
	if int(g["max_g"]) > 0:
		parts.append("%s of %s" % [InventoryModel.weight_text(g["weight_g"]), InventoryModel.weight_text(g["max_g"])])
	return ("About %s used. Counted from item types: a stack counts as one item, so this can read low."
			% ", ".join(parts))


## Item row `r` of column `col_id`. `where` set: its copy in the Active list (no [ ] box, no indent, where it is
## under its name); it acts on the same item. An active item's row glows (is_active).
func _row_ui(col_id: String, r: Dictionary, where := "", run := "") -> InspectSlot:
	var pinned := where != ""
	var slot := _slot({"kind": "row", "column": col_id, "row": r})
	slot.row = r
	var depth := 0 if pinned else clampi(int(r["depth"]), 0, InventoryModel.MAX_DEPTH)
	var uid: int = r["uid"]
	var lit := r.get("item") is ItemRef and is_active(uid)
	if lit:   # first of all: drawn behind the tile and the row
		slot.add_child(_glow())
	var tile := tile_of(uid)
	if not tile.is_empty():   # first: drawn behind the row
		slot.add_child(ItemTileView.new(tile, INDENT * depth, uid))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	slot.add_child(v)
	var line := HBoxContainer.new()
	v.add_child(line)
	if depth > 0:
		var pad := Control.new()
		pad.custom_minimum_size.x = INDENT * depth
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(pad)
	if r.get("item") is ItemRef and not pinned:
		var tick := _label(TICK_OFF, DIM)
		tick.custom_minimum_size = Vector2(ROW_H, ROW_H)
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tick.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tick.mouse_filter = Control.MOUSE_FILTER_STOP   # a press here selects; it never starts a move
		tick.tooltip_text = "Select; drag over more boxes to select them too"
		tick.gui_input.connect(tick_input.bind(uid, tick))
		line.add_child(tick)
		_ticks[uid] = tick
		var list_id := run if run != "" else col_id   # (a hand: its own list, Shift+click stays in it)
		_row_col[uid] = list_id
		if not _col_uids.has(list_id):
			_col_uids[list_id] = []
		(_col_uids[list_id] as Array).append(uid)
	var box: bool = r["is_container"]
	var name_label := _label(("+ " if box else "") + InventoryModel.row_name(r),
			ACTIVE if lit else BOX if box else Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(name_label)
	var amount: String = tile.get("amount", "")
	if amount != "":   # how much is in it, in the contents' colour (lightened to read on the dark panel)
		var a := _label(amount, (tile["liquid"] as Color).lerp(Color.WHITE, 0.45))
		a.name = "Amount"
		line.add_child(a)
	var mod: Variant = r.get("mod")
	if mod is Dictionary:   # F1: a mod on the wielded gun: "Take off" (none when CDDA can't take it off)
		if not int((mod as Dictionary).get("flags", 0)) & GunModFit.IRREMOVABLE:
			var b := Button.new()
			b.name = "TakeOff"
			b.text = TAKE_OFF
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(0, ROW_H)
			b.disabled = bool(r["pending"])
			b.tooltip_text = "Take the %s off the gun: it takes CDDA's time and goes in your pack (else on the ground)." \
					% r["name"]
			b.pressed.connect(take_off.bind(uid))
			line.add_child(b)
			_mod_buttons[uid] = b
	else:
		line.add_child(_label(InventoryModel.weight_text(r["weight_g"]), DIM))
	var note: String = where if pinned else r["note"]
	if note != "":
		var n := _label(note, DIM)
		n.add_theme_font_size_override("font_size", 12)
		v.add_child(n)
	slot.tooltip_text = "%s\n%s, %s%s" % [InventoryModel.row_name(r), InventoryModel.weight_text(r["weight_g"]),
			InventoryModel.volume_text(r["volume_ml"]), ("\n" + note) if note != "" else ""]
	if mod is Dictionary:
		slot.tooltip_text = "%s (on the gun you hold)\n%s" % [InventoryModel.row_name(r), note]
	if not tile.is_empty():
		slot.tooltip_text += "\n" + ItemTile.words(tile)
	if lit:
		slot.tooltip_text += "\nActive: lit, switched on or running."
	if r["pending"]:
		slot.modulate = PENDING
		slot.tooltip_text += "\n(moving)"
	if pinned:
		_pin_slots[uid] = slot
	else:
		_row_slots[uid] = slot
	return slot


## The yellow glow behind an active item's row.
static func _glow() -> Panel:
	var g := Panel.new()
	g.name = "Glow"
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := _style(Color(ACTIVE, 0.16), 0)
	s.border_color = Color(ACTIVE, 0.85)
	s.set_border_width_all(1)
	s.shadow_color = Color(ACTIVE, 0.35)
	s.shadow_size = 4
	g.add_theme_stylebox_override("panel", s)
	return g


## The Hands column as a strip above the others, always in sight: the left hand, then the right (main or off by
## main_on_left), each the drop slot of that hand with what it holds (scrolling past HAND_ROWS rows) and CDDA's
## last refusal for it. The strip around them is the column's slot (a drop there: the free hand).
func _hands_ui(col: Dictionary) -> InspectSlot:
	var slot := _slot({"kind": "column", "column": "hands"})
	slot.name = "Hands"
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.add_theme_stylebox_override("panel", _style(Color(0.12, 0.12, 0.15, 0.95), 6))
	_col_slots["hands"] = slot
	_col_uids["hands"] = []
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(h)
	var left_main := bool(main_on_left.call()) if main_on_left.is_valid() else false
	for side: String in ["left", "right"]:
		var hand := HudSettings.hand_for(side, left_main)
		for g: Dictionary in col["groups"]:
			if str(g["key"]) == hand:
				h.add_child(_hand_ui(g, side))
	if int(col["cut"]) > 0:
		h.add_child(_label("... and %d more" % int(col["cut"]), DIM))
	return slot


## One hand of the strip (`g`: its group, `side`: "left" / "right").
func _hand_ui(g: Dictionary, side: String) -> InspectSlot:
	var hand := str(g["key"])
	var gs := _slot({"kind": "group", "column": "hands", "key": hand})
	gs.name = side.capitalize() + "Hand"
	gs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gs.custom_minimum_size.x = COLUMN_W
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gs.add_child(v)
	var list: Array = g["rows"]
	var head := "%s hand (%s)" % [side.capitalize(), hand]
	v.add_child(_label(head if list.is_empty() else "%s   %s" % [head, _totals(g)], Color.WHITE))
	var blocked := offhand_blocked() if hand == "off" and list.is_empty() else ""
	if blocked != "":   # a two-handed weapon in the main hand (CDDA's rule and words): this hand is taken
		var b := _label("   " + blocked, DIM)
		b.name = "Blocked"
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(b)
	elif list.is_empty():
		v.add_child(_label("   (empty)", DIM))   # in the hand's own slot: a drop on it goes to this hand
	else:
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.mouse_filter = Control.MOUSE_FILTER_PASS
		sc.custom_minimum_size.y = mini(list.size(), HAND_ROWS) * (ROW_H + 4.0)
		v.add_child(sc)
		_scrolls["hands:" + hand] = sc
		var rows := VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(rows)
		for r: Dictionary in list:   # a row that takes no drop passes it to this hand
			rows.add_child(_row_ui("hands", r, "", "hands:" + hand))
			_row_scroll[r["uid"]] = sc
	var why: String = _hand_why.get(hand, "")
	if why != "":
		var n := _label(why, BAD)
		n.name = "Refused"
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(n)
	var tip := hand_tip(hand)   # the tooltip: why the hand is taken or refused first, then HandTip's line
	var lines: Array[String] = []
	for line: String in [blocked, why, tip]:
		if line != "":
			lines.append(line)
	gs.tooltip_text = "\n".join(lines)
	_group_slots[_gkey("hands", hand)] = gs
	return gs


## The Active list, right of the hands: the active items (is_active) of the other columns, in listing order, at most
## MAX_PINNED, each again as a row acting on the same item (drag, select, right-click, hold); null when there are
## none. Their own rows glow where they are.
func _active_ui() -> Control:
	var list: Array = []
	var more := 0
	for col in cols:
		if col["kind"] == "hands":   # in sight already
			continue
		for g: Dictionary in col["groups"]:
			for r: Dictionary in g["rows"]:
				if not r.get("item") is ItemRef or r.has("mod_of") or not is_active(int(r["uid"])):
					continue
				if list.size() < MAX_PINNED:
					list.append([col, r])
				else:
					more += 1
	if list.is_empty():
		return null
	var p := PanelContainer.new()
	p.name = "Active"
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.custom_minimum_size.x = COLUMN_W
	p.add_theme_stylebox_override("panel", _style(Color(0.16, 0.14, 0.08, 0.95), 6))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	v.add_child(_label("Active (lit, on, running)", ACTIVE))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.mouse_filter = Control.MOUSE_FILTER_PASS
	sc.custom_minimum_size.y = mini(list.size(), HAND_ROWS) * PIN_ROW_H
	v.add_child(sc)
	_scrolls["active"] = sc
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(rows)
	for e: Array in list:
		var col: Dictionary = e[0]
		rows.add_child(_row_ui(col["id"], e[1], "   in: " + str(col["title"])))
	if more > 0:
		v.add_child(_label("... and %d more" % more, DIM))
	return p
