class_name MainMenu
extends PanelContainer
## The live game's main menu (CDDA's own main menu, drawn by the client): New game (new or existing world,
## custom or random character), Load game (world, then character; a character can be deleted
## there after a confirm naming it), Quit. It only picks; main.gd starts the
## game through LiveSession. World and save names come from CddaSim.list_worlds / list_saves (the folders
## under the user dir), so they are shown as plain text and a new world may not reuse an existing name (the
## bridge would replace that world). Plain Controls, so it can later sit on a world-space panel in VR.

signal new_game(world: String, fresh_world: bool, chargen: bool, world_setup: bool)
signal load_game(world: String, save: String)
signal quit_requested
## "Options (F1)" (G7): main opens the F1 menu, which holds the keys, the HUD and the look / display options.
signal options_requested
## "Test range" (PLAN.md K7): lead-qa's generated world with everything in it, cheats allowed.
signal test_range_requested

const MAX_LISTED := 256
const MAX_KNOWN := 65536   # names kept for the "already exists" check
const WORLD_NAME_MAX := 32
const CREDITS := [
	"Cataclysm: Dark Days Ahead by CleverRaven and contributors (CC BY-SA 3.0)",
	"Seglectic (github.com/Seglectic): 3D models, VR ideas and feedback",
]

var worlds := PackedStringArray()
var _taken := {}   # lower-case name -> true, every existing world
## world -> PackedStringArray of saves; Callable(world) -> PackedStringArray.
var saves_of := Callable()
## Deletes a character: Callable(world, save) -> String, "" when done, else why (main.gd: LiveSession.delete_save).
## Unset (and deleter_async too): the Load page has no Delete button.
var deleter := Callable()
## The same off the main thread, used when set: Callable(world, save, done: Callable(reply)) -> String, "" when
## the delete started (the "deleting" page shows until `done` gets the reply), else why (main.gd:
## LiveSession.delete_save_async).
var deleter_async := Callable()
## Callable() -> PackedStringArray: the worlds again after a delete (the last character takes its world along).
var relist := Callable()
## {world, save, last} while the "delete" page asks to confirm.
var pending_delete := {}
var page := ""
## Shows the "Test range" entry (main.gd: only when the bridge has start_test_range).
var test_range := false
var message := ""
var _box: VBoxContainer
var _msg: Label
var _msg_ok := false
var _world_list: ItemList
var _save_list: ItemList
var _world_edit: LineEdit
var _use_existing: CheckBox
var _custom: CheckBox
var _setup: CheckBox


func _init() -> void:
	name = "MainMenu"
	custom_minimum_size = Vector2(460, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.07, 0.09, 0.95)
	style.border_color = Color(0.35, 0.35, 0.4)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(18)
	add_theme_stylebox_override("panel", style)
	_box = VBoxContainer.new()
	add_child(_box)


## Fills the menu: `world_names` from list_worlds, `saves` a Callable(world) -> PackedStringArray.
func setup(world_names: PackedStringArray, saves: Callable) -> void:
	_set_worlds(world_names)
	saves_of = saves
	show_page("main")


func _set_worlds(world_names: PackedStringArray) -> void:
	worlds = PackedStringArray()
	_taken = {}
	for w in world_names:
		if worlds.size() < MAX_LISTED and world_name_ok(w):
			worlds.append(w)
		if _taken.size() < MAX_KNOWN:
			_taken[w.to_lower()] = true


## A world of this name exists, in any case ("world" is taken when "World" exists: folders may not tell them
## apart), among every name given to setup(), not only the listed ones.
func world_taken(n: String) -> bool:
	return _taken.has(n.to_lower())


## A name the bridge accepts for a new world: 1-32 of A-Z a-z 0-9 _ -.
static func world_name_ok(n: String) -> bool:
	if n.is_empty() or n.length() > WORLD_NAME_MAX:
		return false
	for c in n:
		if not (c >= "a" and c <= "z" or c >= "A" and c <= "Z" or c >= "0" and c <= "9" or c == "_" or c == "-"):
			return false
	return true


## The bridge makes no new world whose name starts with this, in any case (quick starts and tests use it).
const RESERVED_PREFIX := "fp3d-"


static func world_reserved(n: String) -> bool:
	return n.to_lower().begins_with(RESERVED_PREFIX)


## A fresh world name that isn't taken ("World", "World2", ...).
func suggested_world() -> String:
	var n := "World"
	var i := 1
	while world_taken(n):
		i += 1
		n = "World%d" % i
	return n


func show_page(p: String) -> void:
	page = p
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_world_list = null
	_save_list = null
	var title := Label.new()
	title.add_theme_font_size_override("font_size", 22)
	_box.add_child(title)
	match p:
		"main":
			title.text = "Cataclysm: Dark Days Ahead 3D"
			_button("New game", func() -> void: show_page("new"))
			var load := _button("Load game", func() -> void: show_page("load"))
			load.disabled = worlds.is_empty()
			if test_range:
				var r := _button("Test range", func() -> void: test_range_requested.emit())
				r.tooltip_text = "A fresh test world with every item, vehicle and monster in zones; cheats on the F1 menu."
			_button("Options (F1)", func() -> void: options_requested.emit())
			_button("Credits", func() -> void: show_page("credits"))
			_button("Quit", func() -> void: quit_requested.emit())
		"credits":
			title.text = "Credits"
			for line in CREDITS:
				var l := Label.new()
				l.text = line
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				_box.add_child(l)
			_button("Back", func() -> void: show_page("main"))
		"new":
			title.text = "New game"
			_use_existing = CheckBox.new()
			_use_existing.text = "Add a character to an existing world"
			_use_existing.disabled = worlds.is_empty()
			_box.add_child(_use_existing)
			_world_list = _list(worlds)
			_world_edit = LineEdit.new()
			_world_edit.placeholder_text = "new world name"
			_world_edit.text = suggested_world()
			_world_edit.max_length = WORLD_NAME_MAX
			_box.add_child(_world_edit)
			_setup = CheckBox.new()
			_setup.text = "Choose the world's settings and mods"
			_setup.button_pressed = true
			_box.add_child(_setup)
			_use_existing.toggled.connect(func(on: bool) -> void:
				_world_list.visible = on
				_world_edit.visible = not on
				_setup.visible = not on)
			_world_list.visible = false
			_custom = CheckBox.new()
			_custom.text = "Create the character (off: a random one)"
			_custom.button_pressed = true
			_box.add_child(_custom)
			_button("Start", start_new)
			_button("Back", func() -> void: show_page("main"))
		"load":
			title.text = "Load game"
			_world_list = _list(worlds)
			_save_list = _list(PackedStringArray())
			_world_list.item_selected.connect(func(_i: int) -> void: _fill_saves())
			if not worlds.is_empty():
				_world_list.select(0)
				_fill_saves()
			_button("Load", start_load)
			if can_delete():
				_button("Delete character...", ask_delete)
			_button("Back", func() -> void: show_page("main"))
		"delete":
			title.text = "Delete character"
			var l := Label.new()
			l.name = "Confirm"
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = 420
			l.text = delete_text(pending_delete)
			_box.add_child(l)
			var del := _button("Delete %s" % shown(pending_delete.get("save", "")), confirm_delete)
			del.name = "DeleteButton"
			del.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
			var keep := _button("Keep it", cancel_delete)
			keep.name = "KeepButton"
			(func() -> void:   # Enter keeps the character
				if is_instance_valid(keep) and keep.is_inside_tree():
					keep.grab_focus()).call_deferred()
		"deleting":   # no buttons until the delete answers
			title.text = "Deleting..."
			var l := Label.new()
			l.name = "Deleting"
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = 420
			l.text = "Deleting %s from %s. A big world can take a while." \
					% [shown(pending_delete.get("save", "")), shown(pending_delete.get("world", ""))]
			_box.add_child(l)
	_msg = Label.new()
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(_msg)
	set_message(message, _msg_ok)


## Red for a problem, green when `ok` (a delete done).
func set_message(m: String, ok := false) -> void:
	message = m
	_msg_ok = ok
	if _msg != null:
		_msg.text = m
		_msg.add_theme_color_override("font_color", Color(0.55, 0.9, 0.55) if ok else Color(1.0, 0.5, 0.45))


## "New game" page: emits new_game if the choice is valid; true if it did.
func start_new() -> bool:
	var existing := _use_existing != null and _use_existing.button_pressed
	var world := ""
	if existing:
		world = _selected(_world_list, worlds)
		if world.is_empty():
			set_message("Pick a world.")
			return false
	else:
		world = _world_edit.text.strip_edges()
		if not world_name_ok(world):
			set_message("World names are 1-32 letters, digits, _ or -.")
			return false
		if world_reserved(world):
			set_message("World names starting with %s are kept for quick starts and tests." % RESERVED_PREFIX)
			return false
		if world_taken(world):
			set_message("A world named %s exists: pick another name or add the character to it." % world)
			return false
	set_message("")
	new_game.emit(world, not existing, _custom == null or _custom.button_pressed,
			not existing and (_setup == null or _setup.button_pressed))
	return true


## "Load game" page: emits load_game for the selected save; true if it did.
func start_load() -> bool:
	var world := _selected(_world_list, worlds)
	var saves := _saves(world)
	var save := _selected(_save_list, saves)
	if world.is_empty() or save.is_empty():
		set_message("Pick a world and a character.")
		return false
	set_message("")
	load_game.emit(world, save)
	return true


## Load page: asks to confirm deleting the selected character (the "delete" page); true if it asks.
func ask_delete() -> bool:
	var world := _selected(_world_list, worlds)
	var saves := _saves(world)
	var save := _selected(_save_list, saves)
	if not can_delete() or world.is_empty() or save.is_empty():
		set_message("Pick a world and a character.")
		return false
	set_message("")
	pending_delete = {"world": world, "save": save, "last": saves.size() == 1}
	show_page("delete")
	return true


## The confirm's text, naming the character and its world; says when the world goes too.
static func delete_text(p: Dictionary) -> String:
	var save := shown(p.get("save", ""))
	var world := shown(p.get("world", ""))
	var t := "Delete the character %s from the world %s?\nTheir save is deleted for good: this can't be undone." \
			% [save, world]
	if p.get("last", false):
		t += "\n%s is the last character in %s, so the world and its map are deleted too." % [save, world]
	return t


## A name as the confirm shows it: one plain line (hidden and control characters out), capped.
static func shown(n: Variant) -> String:
	return Snapshot.plain_text(n, 64)


## Whether the Load page offers to delete a character.
func can_delete() -> bool:
	return deleter.is_valid() or deleter_async.is_valid()


## Whether a delete started from here is still running (the "deleting" page).
func deleting() -> bool:
	return page == "deleting"


## "Delete" on the confirm: deletes the character asked about if it is still listed, lists the worlds again and
## goes back to the Load page (the main page when no world is left). With deleter_async the "deleting" page shows
## until it answers. True when it was deleted, or the delete started.
func confirm_delete() -> bool:
	var p := pending_delete
	pending_delete = {}
	var world: String = p.get("world", "")
	var save: String = p.get("save", "")
	if not can_delete() or world.is_empty() or save.is_empty():
		_back_to_load(world)
		return false
	if not world in worlds or not save in _saves(world):   # gone since the confirm opened
		set_message("%s is no longer in %s." % [shown(save), shown(world)])
		_back_to_load(world)
		return false
	if not deleter_async.is_valid():
		return _finish_delete(world, save, deleter.call(world, save))
	var why: Variant = deleter_async.call(world, save,
			func(reply: Variant) -> void: _finish_delete(world, save, reply))
	if not (why is String and (why as String).is_empty()):   # refused before it started: why, or no answer
		return _finish_delete(world, save, why if why is String else null)
	pending_delete = {"world": world, "save": save}
	show_page("deleting")
	return true


## The delete's reply: lists the worlds again, says how it went and goes back to the Load page. True when deleted.
func _finish_delete(world: String, save: String, reply: Variant) -> bool:
	pending_delete = {}
	var err := LiveSession.delete_reply(reply)
	if relist.is_valid():
		var v: Variant = relist.call()
		if v is PackedStringArray:
			_set_worlds(v)
	if not err.is_empty():
		set_message("Couldn't delete %s: %s" % [shown(save), err])
	elif world in worlds:
		set_message("Deleted %s." % shown(save), true)
	else:
		set_message("Deleted %s, and the world %s with them." % [shown(save), shown(world)], true)
	_back_to_load(world)
	return err.is_empty()


## "Keep it" on the confirm.
func cancel_delete() -> void:
	var world: String = pending_delete.get("world", "")
	pending_delete = {}
	set_message("")
	_back_to_load(world)


func _back_to_load(world: String) -> void:
	show_page("load" if not worlds.is_empty() else "main")
	if page == "load":
		select_world(world)


func select_world(world: String) -> bool:
	var i := worlds.find(world)
	if _world_list == null or i < 0:
		return false
	_world_list.select(i)
	if _save_list != null:
		_fill_saves()
	return true


func _saves(world: String) -> PackedStringArray:
	if world.is_empty() or not saves_of.is_valid():
		return PackedStringArray()
	var v: Variant = saves_of.call(world)
	return (v as PackedStringArray).slice(0, MAX_LISTED) if v is PackedStringArray else PackedStringArray()


func _fill_saves() -> void:
	_save_list.clear()
	for s in _saves(_selected(_world_list, worlds)):
		_save_list.add_item(s)
	if _save_list.item_count > 0:
		_save_list.select(0)


func _selected(list: ItemList, names: PackedStringArray) -> String:
	if list == null:
		return ""
	var sel := list.get_selected_items()
	if sel.is_empty() or sel[0] >= names.size():
		return ""
	return names[sel[0]]


func _list(names: PackedStringArray) -> ItemList:
	var l := ItemList.new()
	l.custom_minimum_size.y = 140
	for n in names:
		l.add_item(n)
	_box.add_child(l)
	return l


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	_box.add_child(b)
	return b
