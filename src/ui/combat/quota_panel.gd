class_name QuotaPanel
extends Control
## The Floor Manager's test, drawn as the designer's mock (patch 1.32): a glass
## panel over his head with its own symbol (a clipboard with a rising chart for a
## Quota, a clipboard under a magnifying glass for an Audit), the terms, a meter
## that fills as Ace deals damage or gains Block this turn, and a caption. When
## Pass checks it, the panel turns green ("met") or red ("failed") and fades.
##
## It is `top_level` because it is wider than the unit it hangs from; it follows
## the `anchor` Control every frame instead of being laid out by the unit.

enum State { PENDING, MET, FAILED }

const PANEL_SIZE := Vector2(360, 128)
const HEAD_FONT := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")
const MET_COLOR := Color(0.43, 0.88, 0.69)
const FAIL_COLOR := Color(1.0, 0.44, 0.49)
const RESULT_HOLD := 1.6
const GAP := 6.0
## Never under the header bar.
const MIN_TOP := 70.0

var anchor: Control
var kind := "quota"
var need := 0
var penalty := 0
var done := 0
var state := State.PENDING
var _fade: Tween


func _init() -> void:
	top_level = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = PANEL_SIZE
	custom_minimum_size = PANEL_SIZE
	visible = false
	z_index = 5


## ---- the words (pure, tested) ----

static func header(kind_id: String, need_value: int, penalty_value: int, at: State) -> String:
	var name := kind_id.to_upper()
	match at:
		State.MET:
			return "%s MET" % name
		State.FAILED:
			return "%s FAILED" % name
	return "%s %d / %d" % [name, need_value, penalty_value]


static func body(kind_id: String, need_value: int, penalty_value: int) -> String:
	if kind_id == "audit":
		return "Gain %d Block this turn or take %d." % [need_value, penalty_value]
	return "Deal %d damage this turn or take %d." % [need_value, penalty_value]


static func caption(done_value: int, need_value: int, penalty_value: int, at: State) -> String:
	match at:
		State.MET:
			return "No penalty. The turn ends safely."
		State.FAILED:
			return "The hit lands: %d damage, Block applies." % penalty_value
	if done_value >= need_value:
		return "Met. Anything more is a bonus."
	return "%d to go" % (need_value - done_value)


## ---- driving it ----

func show_terms(kind_id: String, need_value: int, penalty_value: int, done_value: int) -> void:
	if _fade != null:
		_fade.kill()
	kind = kind_id
	need = need_value
	penalty = penalty_value
	done = done_value
	state = State.PENDING
	modulate.a = 1.0
	visible = true
	_follow()
	queue_redraw()


func set_done(value: int) -> void:
	if state != State.PENDING or value == done:
		return
	done = value
	queue_redraw()


func show_result(met: bool, done_value: int) -> void:
	if not visible:
		return
	done = done_value
	state = State.MET if met else State.FAILED
	queue_redraw()
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_interval(RESULT_HOLD)
	_fade.tween_property(self, "modulate:a", 0.0, 0.4)
	_fade.tween_callback(func() -> void: visible = false)


func hide_panel() -> void:
	if _fade != null:
		_fade.kill()
	visible = false


func _process(_delta: float) -> void:
	if visible:
		_follow()


func _follow() -> void:
	if anchor == null or not is_instance_valid(anchor) or not anchor.is_inside_tree():
		return
	var at := anchor.get_global_rect()
	var view := get_viewport_rect().size
	var pos := Vector2(at.get_center().x - size.x * 0.5, at.position.y - size.y - GAP)
	pos.x = clampf(pos.x, 8.0, view.x - size.x - 8.0)
	pos.y = maxf(pos.y, MIN_TOP)
	global_position = pos


## ---- drawing ----

func _edge() -> Color:
	match state:
		State.MET:
			return MET_COLOR
		State.FAILED:
			return FAIL_COLOR
	# Green the moment the terms are reached, not only when Pass checks them.
	if done >= need and need > 0:
		return MET_COLOR
	return NeonPalette.current().tube


func _draw() -> void:
	var palette := NeonPalette.current()
	var edge := _edge()
	var rect := Rect2(Vector2.ZERO, size)
	# Glow, then the glass with its lit tube edge.
	for i in 3:
		var glow := StyleBoxFlat.new()
		glow.bg_color = Color(0, 0, 0, 0)
		glow.border_color = Color(edge, 0.16 - i * 0.045)
		glow.set_border_width_all(3)
		glow.set_corner_radius_all(18 + i * 3)
		draw_style_box(glow, rect.grow(3.0 + i * 3.0))
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.05, 0.1, 0.94)
	box.border_color = edge
	box.set_border_width_all(3)
	box.set_corner_radius_all(16)
	draw_style_box(box, rect)

	var pad := 16.0
	var body_font := get_theme_default_font()
	# Header: the symbol, then the name in spaced display capitals.
	_draw_symbol(Rect2(Vector2(pad, 12), Vector2(26, 30)), edge)
	var head := header(kind, need, penalty, state)
	var head_pos := Vector2(pad + 36, 36)
	var x := head_pos.x
	for ch in head:
		draw_string_outline(HEAD_FONT, Vector2(x, head_pos.y), ch, HORIZONTAL_ALIGNMENT_LEFT,
			-1, 19, 4, Color(0, 0, 0, 0.9))
		draw_string(HEAD_FONT, Vector2(x, head_pos.y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, edge.lightened(0.25))
		x += HEAD_FONT.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 2.5

	# The terms, the penalty in red.
	var line := body(kind, need, penalty)
	var body_pos := Vector2(pad, 66)
	draw_string_outline(body_font, body_pos, line, HORIZONTAL_ALIGNMENT_LEFT,
		size.x - pad * 2, 17, 3, Color(0, 0, 0, 0.9))
	draw_string(body_font, body_pos, line, HORIZONTAL_ALIGNMENT_LEFT, size.x - pad * 2, 17, palette.text)

	# The meter.
	var meter := Rect2(Vector2(pad, 76), Vector2(size.x - pad * 2, 20))
	var well := StyleBoxFlat.new()
	well.bg_color = Color(0.09, 0.13, 0.24)
	well.set_corner_radius_all(10)
	draw_style_box(well, meter)
	var fraction := clampf(float(done) / maxf(1.0, float(need)), 0.0, 1.0)
	if fraction > 0.0:
		var fill := StyleBoxFlat.new()
		fill.bg_color = edge if state != State.PENDING else palette.tube_hi
		fill.set_corner_radius_all(10)
		draw_style_box(fill, Rect2(meter.position, Vector2(maxf(20.0, meter.size.x * fraction), meter.size.y)))
	var count := "%d / %d" % [done, need]
	var count_w := body_font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var count_pos := Vector2(meter.end.x - count_w - 8, meter.position.y + 15)
	draw_string_outline(body_font, count_pos, count, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 3, Color(0, 0, 0, 0.9))
	draw_string(body_font, count_pos, count, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)

	# The caption.
	var cap := caption(done, need, penalty, state)
	var cap_pos := Vector2(pad, 116)
	var cap_color: Color = palette.dim if state == State.PENDING else edge
	draw_string_outline(body_font, cap_pos, cap, HORIZONTAL_ALIGNMENT_LEFT, size.x - pad * 2, 14, 3, Color(0, 0, 0, 0.9))
	draw_string(body_font, cap_pos, cap, HORIZONTAL_ALIGNMENT_LEFT, size.x - pad * 2, 14, cap_color)


## The unique symbol: a clipboard (the test) carrying a rising chart for a Quota
## or a magnifying glass for an Audit. Met and failed stamp a tick or a cross on it.
func _draw_symbol(at: Rect2, color: Color) -> void:
	var board := StyleBoxFlat.new()
	board.bg_color = Color(color, 0.18)
	board.border_color = color
	board.set_border_width_all(2)
	board.set_corner_radius_all(4)
	draw_style_box(board, at)
	var clip := Rect2(Vector2(at.get_center().x - 6, at.position.y - 3), Vector2(12, 7))
	draw_rect(clip, color)
	var inner := at.grow(-5.0)
	inner.position.y += 3.0
	inner.size.y -= 3.0
	if state == State.MET:
		draw_polyline(PackedVector2Array([inner.position + Vector2(1, inner.size.y * 0.55),
			inner.position + Vector2(inner.size.x * 0.4, inner.size.y - 1),
			inner.position + Vector2(inner.size.x, 1)]), color, 3.0, true)
		return
	if state == State.FAILED:
		draw_line(inner.position, inner.end, color, 3.0, true)
		draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), color, 3.0, true)
		return
	if kind == "audit":
		var c := inner.position + Vector2(inner.size.x * 0.42, inner.size.y * 0.42)
		draw_arc(c, inner.size.x * 0.36, 0.0, TAU, 20, color, 2.0, true)
		draw_line(c + Vector2(inner.size.x * 0.26, inner.size.y * 0.26), inner.end, color, 3.0, true)
	else:
		var bars := 3
		var w := inner.size.x / (bars * 1.6)
		for i in bars:
			var h := inner.size.y * (0.35 + 0.3 * i)
			draw_rect(Rect2(Vector2(inner.position.x + i * w * 1.6, inner.end.y - h), Vector2(w, h)), color)
