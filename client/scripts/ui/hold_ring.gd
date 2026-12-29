class_name HoldRing
extends Control
## A hand button held on what that hand holds (main.gd's hand use, not a weapon): a ring at the screen centre fills
## over the hold time (HudSettings.use_hold_ms) once SHOW_MS have passed, so a quick click never shows it; full, the
## item's CDDA uses are listed. Draws itself like the crosshair's spread ring, mouse-transparent; main calls
## show_hold each frame while the button is held and hide_hold on release (lead-ui's OK, 2026-12-21).

const SHOW_MS := 150
const RADIUS := 18.0
const WIDTH := 3.0

## 0..1: how much of the ring is filled.
var progress := 0.0:
	set(v):
		var c := clampf(v, 0.0, 1.0) if is_finite(v) else 0.0
		if c != progress:
			progress = c
			queue_redraw()


func _init() -> void:
	name = "HoldRing"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


## The button has been held `held_ms` of a hold of `hold_ms`: shown and filled from SHOW_MS on, full at `hold_ms`.
func show_hold(held_ms: int, hold_ms: int) -> void:
	visible = held_ms >= SHOW_MS and hold_ms > SHOW_MS
	progress = float(held_ms - SHOW_MS) / float(hold_ms - SHOW_MS) if visible else 0.0


func hide_hold() -> void:
	visible = false
	progress = 0.0


func _draw() -> void:
	var c := size / 2.0
	draw_arc(c, RADIUS, 0.0, TAU, 48, Color(0, 0, 0, 0.35), WIDTH + 2.0, true)
	if progress > 0.0:
		draw_arc(c, RADIUS, -PI / 2.0, -PI / 2.0 + TAU * progress, 48, Color(1, 1, 1, 0.85), WIDTH, true)
