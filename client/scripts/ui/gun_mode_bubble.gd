class_name GunModeBubble
extends Control
## Mouse slice 3, part 2 (the user, 2026-12-01: "only a small floating bubble by each gun to show what mode its on"):
## in first person a small bubble beside each held gun with its fire mode (GunModes.label), on that gun's side of the
## screen just above where the viewmodel holds it. main.gd fills it every frame (show_guns); nothing is clicked here.

const SIDE_X := 0.2       # a bubble's centre this far from the screen's centre, as a share of its width
const HEIGHT_Y := 0.66    # its top at this share of the screen's height (above the gun in the hand)
const FONT_SIZE := 15

var _bubbles := {}   # "left" / "right" -> PanelContainer
var _labels := {}    # "left" / "right" -> Label


func _init() -> void:
	name = "GunModeBubble"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right"]:
		var p := PanelContainer.new()
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.07, 0.07, 0.09, 0.78)
		style.border_color = Color(0.85, 0.75, 0.4, 0.8)
		style.set_border_width_all(1)
		style.set_corner_radius_all(10)
		style.set_content_margin_all(5)
		style.content_margin_left = 10
		style.content_margin_right = 10
		p.add_theme_stylebox_override("panel", style)
		var l := Label.new()
		l.add_theme_font_size_override("font_size", FONT_SIZE)
		l.add_theme_color_override("font_color", Color(1.0, 0.93, 0.7))
		p.add_child(l)
		p.visible = false
		add_child(p)
		_bubbles[side] = p
		_labels[side] = l


## Shows `texts` ({"left" / "right": text}, the screen side of each held gun); a side not in it is hidden.
func show_guns(texts: Dictionary) -> void:
	var area := size if size.x > 0.0 else get_viewport_rect().size
	for side: String in _bubbles:
		var p: PanelContainer = _bubbles[side]
		var t: Variant = texts.get(side)
		p.visible = t is String and not (t as String).is_empty()
		if not p.visible:
			continue
		(_labels[side] as Label).text = t
		p.reset_size()
		var cx := area.x * (0.5 + (SIDE_X if side == "right" else -SIDE_X))
		p.position = Vector2(cx - p.size.x / 2.0, area.y * HEIGHT_Y)


## The text a side shows now ("" hidden); tests read it.
func text_of(side: String) -> String:
	var p: PanelContainer = _bubbles.get(side)
	return (_labels[side] as Label).text if p != null and p.visible else ""
