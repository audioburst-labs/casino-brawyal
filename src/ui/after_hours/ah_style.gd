class_name AhStyle
extends RefCounted
## The After Hours look (build 1.36, the designer's "After Hours" mock): night in
## the office. Dark glass panels edged in the act's blue tube, pill buttons, the
## neon script for headings and small drawn icons. Everything here only draws.

const PINK := Color("ff5d8f")
const PINK_SOFT := Color("ff8fb0")
const TEAL := Color("4ee6d0")
const GOLD := Color("f5c542")
const ICE := Color("9fd0ff")
const BODY := Color("c7d2e6")
const MUTED := Color("9aa7c0")
const NAVY := Color("121b2c")
const RIM := Color("36507a")
const PAPER := Color("e9e3d2")
const INK := Color("2a2a2a")

const GRADIENT_SHADER := """
shader_type canvas_item;
uniform vec4 top : source_color;
uniform vec4 mid : source_color;
uniform vec4 bottom : source_color;
uniform float radius = 38.0;
uniform vec2 rect_size = vec2(100.0, 100.0);
void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	vec2 q = abs(p) - (rect_size * 0.5 - vec2(radius));
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	vec4 c = UV.y < 0.55 ? mix(top, mid, UV.y / 0.55) : mix(mid, bottom, (UV.y - 0.55) / 0.45);
	COLOR = vec4(c.rgb, c.a * (1.0 - smoothstep(-1.0, 0.5, d)));
}
"""


static func blue() -> Color:
	return NeonPalette.current().tube


## The mock's panel: dark glass, a 2 px tube edge and a soft glow.
static func glass(edge: Color, radius := 18, glow := 0.3, fill := Color(0.055, 0.078, 0.133, 0.92)) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(2)
	box.set_corner_radius_all(radius)
	box.shadow_color = Color(edge, glow)
	box.shadow_size = 12 if glow > 0.0 else 0
	box.content_margin_left = 28
	box.content_margin_right = 28
	box.content_margin_top = 22
	box.content_margin_bottom = 22
	return box


static func panel(edge: Color, radius := 18, glow := 0.3) -> PanelContainer:
	var holder := PanelContainer.new()
	holder.add_theme_stylebox_override("panel", glass(edge, radius, glow))
	return holder


## A solid pill (the mock's primary button) or, with `outline`, a hollow one.
static func pill(colour: Color, outline := false, text_colour := Color("06101f")) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(999)
	box.content_margin_left = 40
	box.content_margin_right = 40
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	if outline:
		box.bg_color = Color(0, 0, 0, 0)
		box.border_color = colour
		box.set_border_width_all(2)
	else:
		box.bg_color = colour
		box.shadow_color = Color(colour, 0.5)
		box.shadow_size = 12
	return box


static func style_pill_button(button: Button, colour: Color, outline := false, font_size := 22) -> void:
	var text_colour := colour if outline else Color("06101f")
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := pill(colour, outline)
		if state == "hover":
			box.bg_color = colour.lightened(0.18) if not outline else Color(colour, 0.14)
		elif state == "disabled":
			box.bg_color = Color(colour, 0.35) if not outline else Color(0, 0, 0, 0)
			box.border_color = Color(colour, 0.35)
			box.shadow_size = 0
		elif state == "focus":
			box.bg_color = Color(0, 0, 0, 0)
			box.set_border_width_all(2)
			box.border_color = Color.WHITE
			box.shadow_size = 0
		button.add_theme_stylebox_override(state, box)
	button.add_theme_font_size_override("font_size", font_size)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(key, text_colour)
	button.add_theme_color_override("font_disabled_color", Color(text_colour, 0.55))
	button.add_theme_constant_override("outline_size", 0)


## The neon script heading with its two-layer blue glow.
static func heading(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"TitleLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	return label


## The spaced capitals above a heading.
static func eyebrow(text: String, colour := ICE, size := 16, spacing := 6) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_constant_override("outline_size", 0)
	var font := label.get_theme_default_font()
	if font != null:
		var spaced := FontVariation.new()
		spaced.base_font = font
		spaced.spacing_glyph = spacing
		label.add_theme_font_override("font", spaced)
	return label


static func text(content: String, size: int, colour: Color, align := HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> Label:
	var label := Label.new()
	label.text = content
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


## Display-face (Alfa Slab) text.
static func slab(content: String, size: int, colour := Color("eef3ff"), align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := text(content, size, colour, align)
	label.theme_type_variation = &"SubtitleLabel"
	return label


## Dark ink on paper: the theme outlines every Label in black, which smears.
static func ink(label: Label, colour: Color) -> Label:
	label.add_theme_color_override("font_color", colour)
	label.add_theme_constant_override("outline_size", 0)
	return label


## A background that is a rounded three-stop gradient (the phone's screen).
static func gradient_rect(top: Color, mid: Color, bottom: Color, radius: float) -> ColorRect:
	var rect := ColorRect.new()
	var shader := Shader.new()
	shader.code = GRADIENT_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("top", top)
	material.set_shader_parameter("mid", mid)
	material.set_shader_parameter("bottom", bottom)
	material.set_shader_parameter("radius", radius)
	rect.material = material
	rect.resized.connect(func() -> void: material.set_shader_parameter("rect_size", rect.size))
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## A rounded block of flat colour with an optional edge (a chip, a pip, a bar).
static func flat(fill: Color, edge := Color(0, 0, 0, 0), radius := 10, border := 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(border)
	box.set_corner_radius_all(radius)
	return box


static func chip(content: String, colour: Color, size := 17) -> PanelContainer:
	var holder := PanelContainer.new()
	var box := flat(NAVY, Color(0, 0, 0, 0), 10)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	holder.add_theme_stylebox_override("panel", box)
	holder.add_child(text(content, size, colour))
	return holder


## Rotate a control about its own centre once it has a size.
static func tilt(control: Control, degrees: float) -> void:
	control.rotation_degrees = degrees
	control.resized.connect(func() -> void: control.pivot_offset = control.size * 0.5)


## The three hub icons, drawn on the mock's 120 unit grid.
class Icon:
	extends Control
	var kind := &"clock"
	var side := 120.0

	func _init(icon_kind: StringName = &"clock", icon_side := 120.0) -> void:
		kind = icon_kind
		side = icon_side
		custom_minimum_size = Vector2(icon_side, icon_side)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _outline(rect: Rect2, radius: float, colour: Color, width: float) -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0, 0, 0, 0)
		box.border_color = colour
		box.set_border_width_all(int(round(width)))
		box.set_corner_radius_all(int(round(radius)))
		box.anti_aliasing = true
		draw_style_box(box, rect)

	func _draw() -> void:
		var k := side / 120.0
		var ice := AhStyle.ICE
		match kind:
			&"clock":
				_outline(_r(22, 14, 76, 92, k), 10 * k, ice, 5 * k)
				draw_arc(Vector2(60, 52) * k, 24 * k, 0, TAU, 40, ice, 5 * k, true)
				draw_polyline(PackedVector2Array([Vector2(60, 38) * k, Vector2(60, 52) * k, Vector2(70, 60) * k]),
					AhStyle.PINK, 5 * k, true)
				draw_rect(_r(40, 86, 40, 8, k), ice)
			&"phone":
				_outline(_r(34, 8, 52, 104, k), 10 * k, ice, 5 * k)
				var star := PackedVector2Array()
				for i in 10:
					var r := 20.0 if i % 2 == 0 else 9.0
					var a := -PI / 2.0 + i * PI / 5.0
					star.append((Vector2(60, 56) + Vector2(cos(a), sin(a)) * r) * k)
				draw_colored_polygon(star, AhStyle.GOLD)
				draw_rect(_r(50, 96, 20, 5, k), ice)
			&"clipboard":
				_outline(_r(24, 18, 72, 92, k), 8 * k, ice, 5 * k)
				draw_rect(_r(44, 10, 32, 16, k), ice)
				for y in [50.0, 80.0]:
					draw_polyline(PackedVector2Array([Vector2(38, y + 8) * k, Vector2(46, y + 16) * k,
						Vector2(60, y) * k]), AhStyle.TEAL, 5 * k, true)
					draw_line(Vector2(68, y + 4) * k, Vector2(84, y + 4) * k, ice, 5 * k, true)
			&"check":
				k = side / 28.0
				_outline(_r(5, 4, 18, 21, k), 3 * k, ice, 2.5)
				draw_polyline(PackedVector2Array([Vector2(9, 14) * k, Vector2(12, 17) * k, Vector2(18, 10) * k]),
					AhStyle.TEAL, 2.5, true)

	func _r(x: float, y: float, w: float, h: float, k: float) -> Rect2:
		return Rect2(x * k, y * k, w * k, h * k)
