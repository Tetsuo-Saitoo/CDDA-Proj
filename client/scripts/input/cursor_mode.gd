class_name CursorMode
extends RefCounted
## Mouse = two hands, slice 1 (user, 2026-11-27; PLAN.md E6): the flat screen's mouse mode, picked each frame by
## main.gd (never in VR). The views in CAPTURE_VIEWS keep the mouse captured: a crosshair, and the mouse always looks
## around. The `cursor` key (Space) shows the cursor while held; with `toggle` (F1 > Options) a press shows it and
## the next hides it. Anything open that needs the cursor (a menu, a prompt, the Tab view: main.gd's _cursor_ui)
## shows it by itself, and the capture comes back when it closes. Other views keep the free cursor, and holding
## `look` captures it to look around, as before. Input comes only through the action map (`cursor`, `look`).

## The views (main.gd view_mode) that capture the mouse.
const CAPTURE_VIEWS: Array[String] = ["first", "shoulder"]

## The cursor key toggles the cursor instead of showing it while held (HudSettings.cursor_toggle).
var toggle := false:
	set(v):
		toggle = v == true
		_on = false
## The mode picked last (want).
var mode := Input.MOUSE_MODE_VISIBLE
var _on := false        # toggle: the cursor is shown
var _held := false      # hold: the key is down since a press that counted
var _key_was := false   # the cursor key was down last frame
var _ui_was := false    # something was open last frame


static func captures(view: String) -> bool:
	return view in CAPTURE_VIEWS


## The cursor is shown by the player's own key in a capturing view (held, or toggled on).
func asked() -> bool:
	return _on if toggle else _held


## One frame: the mouse mode for `view` (main.gd view_mode), `ui` (something open needs the cursor), `look` (the look
## key held; main.gd passes it only where looking past what is open makes sense), `key` (the cursor key held) and
## `tap` (it went down this frame, even if already let go). A press counts only with nothing open this frame and the
## last, so a key that answered a prompt isn't taken as the cursor key; holding shows the cursor only after a press
## that counted. A toggle flips on such a press; anything open turns it off again, so closing that brings the capture
## back. Holding `look` captures to look around, also past something open.
func want(view: String, ui: bool, look: bool, key: bool, tap := false) -> Input.MouseMode:
	var press := (tap or (key and not _key_was)) and not ui and not _ui_was
	_key_was = key
	_ui_was = ui
	if not key:
		_held = false
	elif press:
		_held = true
	if ui or not captures(view):
		_on = false
		mode = Input.MOUSE_MODE_CAPTURED if look else Input.MOUSE_MODE_VISIBLE
	else:
		if toggle and press:
			_on = not _on
		mode = Input.MOUSE_MODE_VISIBLE if asked() and not look else Input.MOUSE_MODE_CAPTURED
	return mode
