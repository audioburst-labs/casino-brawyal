class_name AfterHoursDeco
extends Control
## The room behind the After Hours hub (the mock's set dressing): a buzzing
## strip light, a dead one, and the wall clock stuck at 11:47. It sits under the
## content and never takes the mouse.

const MOCK := Vector2(1920, 1080)

var _clock := 0.0


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


## The tube buzzes: it dips now and then, as the mock's 4 s loop does.
func _flicker() -> float:
	var t := fposmod(_clock, 4.0) / 4.0
	if t > 0.92 and t < 0.94:
		return 1.0 - (t - 0.92) / 0.02 * 0.6
	if t >= 0.94 and t < 0.96:
		return 0.4 + (t - 0.94) / 0.02 * 0.5
	return 1.0


func _draw() -> void:
	var k := size / MOCK
	var lit := _flicker()
	for glow in 4:
		var spread := 10.0 + glow * 12.0
		draw_rect(Rect2(Vector2(260, 96) * k - Vector2(spread, spread) * 0.5,
			(Vector2(380, 10) + Vector2(spread, spread)) * k), Color(0.63, 0.8, 1.0, 0.05 * lit), true)
	draw_rect(Rect2(Vector2(260, 96) * k, Vector2(380, 10) * k), Color(0.81, 0.9, 1.0, lit), true)
	draw_rect(Rect2(Vector2(1280, 96) * k, Vector2(380, 10) * k), Color("33415a"), true)

	var centre := Vector2(1745, 195) * k
	var radius := 55.0 * k.y
	draw_circle(centre, radius, Color("0d1422"))
	draw_arc(centre, radius, 0, TAU, 48, Color("36507a"), 5.0 * k.y, true)
	var font := ThemeDB.fallback_font
	var themed := get_theme_font("font", "SubtitleLabel")
	if themed != null:
		font = themed
	var text := "11:47"
	var px := int(24 * k.y)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(font, centre + Vector2(-width * 0.5, px * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px,
		AhStyle.PINK)
