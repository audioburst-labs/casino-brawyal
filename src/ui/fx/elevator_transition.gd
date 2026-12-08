class_name ElevatorTransition
extends Control
## Act II's screen change (patch 1.32, designer: "curtain in act II should be
## replaced with elevator doors"). The office has no stage, so instead of the
## theatre curtain two brushed steel doors slide in from the sides and meet in
## the middle, the floor indicator above them ticks to the next floor while
## they are shut, and they part again on the new screen.
##
## Same contract as CurtainTransition (`cover`, `adopt_screen`, `reveal`,
## `is_busy`, `is_covering`, `debug_pose`), so `Game` can hand a swap to either.
## Everything is drawn in `_draw` from one progress value; the overlay sits in
## the curtain's CanvasLayer below the header, swallows clicks while busy and
## runs on the wall clock, so hit-stop and the 2x speed do not change it.

const STEEL_HI := Color(0.62, 0.66, 0.72)
const STEEL_MID := Color(0.38, 0.42, 0.48)
const STEEL_LO := Color(0.18, 0.2, 0.24)
const FRAME := Color(0.11, 0.12, 0.15)
const LED := Color(1.0, 0.62, 0.18)
const LINTEL_H := 150.0
const JAMB_W := 64.0
## The doors meet with a small knock and settle back.
const KNOCK_PX := 5.0
const DISPLAY_FONT := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")

enum Phase { NONE, COVER, HOLD, REVEAL }

var _phase := Phase.NONE
var _progress := 0.0        # 0 open, 1 shut
var _clock := 0.0
var _duration := 1.0
var _last_us := 0
var _busy := false
var _covering := false
var _done := false
var _floor_from := 0
var _floor_to := 0
var _floor_shown := 0
var _stripes: PackedFloat32Array = PackedFloat32Array()


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Brushed steel: a fixed set of faint vertical streaks, seeded so every
	# swap shows the same metal.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1132
	for i in 140:
		_stripes.append(rng.randf())


func is_busy() -> bool:
	return _busy


func is_covering() -> bool:
	return _covering


func cover() -> void:
	_busy = true
	_covering = true
	_floor_from = _current_floor()
	_floor_to = _floor_from
	_floor_shown = _floor_from
	_show_overlay()
	_begin(Phase.COVER, ScreenTransitionRules.COVER_SEC)
	await _wait_done()
	_phase = Phase.HOLD
	_covering = false


## The new screen is behind the doors: the indicator now reads its floor.
func adopt_screen() -> void:
	_floor_to = _current_floor()
	_floor_shown = _floor_to
	queue_redraw()


func reveal() -> void:
	_begin(Phase.REVEAL, ScreenTransitionRules.REVEAL_SEC)
	await _wait_done()
	_phase = Phase.NONE
	_progress = 0.0
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false


func debug_pose(progress: float) -> void:
	_floor_shown = _current_floor()
	_show_overlay()
	_progress = clampf(progress, 0.0, 1.0)
	queue_redraw()


## Floors count up through the act: stop N of Act II is floor N.
func _current_floor() -> int:
	if Game.run == null:
		return 1
	return maxi(1, Game.run.current_stop())


func _show_overlay() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP


func _begin(phase: Phase, duration: float) -> void:
	_phase = phase
	_clock = 0.0
	_duration = maxf(0.01, duration)
	_done = false
	_last_us = Time.get_ticks_usec()


func _wait_done() -> void:
	while not _done:
		await get_tree().process_frame


func _process(_delta: float) -> void:
	if _phase == Phase.NONE or _phase == Phase.HOLD:
		return
	var now := Time.get_ticks_usec()
	var dt := minf(0.05, float(now - _last_us) / 1000000.0)
	_last_us = now
	_clock += dt
	var t := clampf(_clock / _duration, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	_progress = eased if _phase == Phase.COVER else 1.0 - eased
	if t >= 1.0:
		_done = true
	queue_redraw()


func _draw() -> void:
	var view := size
	if _progress <= 0.0:
		return
	var half := view.x * 0.5
	# The knock: in the last tenth of the close the doors overshoot a hair.
	var knock := 0.0
	if _phase == Phase.COVER and _progress > 0.9:
		knock = sin((_progress - 0.9) / 0.1 * PI) * KNOCK_PX
	var travel := half * _progress + knock
	_draw_door(Rect2(travel - half, 0.0, half, view.y), false)
	_draw_door(Rect2(view.x - travel, 0.0, half, view.y), true)
	# The frame comes in with the doors: jambs at the edges (the right one with
	# the call panel), the lintel with the floor indicator at the top.
	var a := clampf(_progress * 1.6, 0.0, 1.0)
	for x in [0.0, view.x - JAMB_W]:
		draw_rect(Rect2(x, 0, JAMB_W, view.y), Color(FRAME, a))
		draw_rect(Rect2(x + (JAMB_W - 3.0 if x == 0.0 else 0.0), 0, 3, view.y), Color(STEEL_HI, 0.35 * a))
	_draw_call_panel(Rect2(view.x - JAMB_W + 8, view.y * 0.48, JAMB_W - 16, 120), a)
	_draw_lintel(view, a)


func _draw_door(rect: Rect2, right: bool) -> void:
	# Base: a horizontal gradient so each door reads as a slightly curved sheet.
	var steps := 24
	var w := rect.size.x / steps
	for i in steps:
		var f := float(i) / float(steps - 1)
		var shade := STEEL_MID.lerp(STEEL_HI, sin(f * PI) * 0.45)
		shade = shade.lerp(STEEL_LO, (f if right else 1.0 - f) * 0.22)
		draw_rect(Rect2(rect.position.x + w * i, rect.position.y, w + 1.0, rect.size.y), shade)
	# Brushed streaks.
	for i in _stripes.size():
		var x := rect.position.x + _stripes[i] * rect.size.x
		var bright := (i % 3 == 0)
		draw_rect(Rect2(x, rect.position.y, 1.0, rect.size.y),
			Color(STEEL_HI if bright else STEEL_LO, 0.10 + 0.08 * _stripes[(i * 7) % _stripes.size()]))
	# Two soft diagonal reflections, the office lights in the steel.
	for b in [[0.18, 0.34, 0.07], [0.52, 0.58, 0.05]]:
		var band := PackedVector2Array([
			rect.position + Vector2(rect.size.x * b[0], 0),
			rect.position + Vector2(rect.size.x * b[1], 0),
			rect.position + Vector2(rect.size.x * (b[1] - 0.22), rect.size.y),
			rect.position + Vector2(rect.size.x * (b[0] - 0.22), rect.size.y),
		])
		draw_colored_polygon(band, Color(1, 1, 1, b[2]))
	# A kick plate along the bottom and an etched line at hand height.
	var kick := Rect2(rect.position.x, rect.end.y - 120, rect.size.x, 120)
	draw_rect(kick, Color(STEEL_LO, 0.55))
	draw_rect(Rect2(kick.position.x, kick.position.y, kick.size.x, 3), Color(STEEL_HI, 0.5))
	for k in 5:
		draw_rect(Rect2(kick.position.x, kick.position.y + 22 + k * 20, kick.size.x, 1), Color(0, 0, 0, 0.18))
	var etch_y := rect.position.y + rect.size.y * 0.5
	draw_rect(Rect2(rect.position.x, etch_y, rect.size.x, 2), Color(STEEL_LO, 0.6))
	draw_rect(Rect2(rect.position.x, etch_y + 2, rect.size.x, 1), Color(STEEL_HI, 0.35))
	# The meeting edge: a rubber bumper and a bright lip.
	var edge_x := rect.position.x if right else rect.end.x - 10.0
	draw_rect(Rect2(edge_x, rect.position.y, 10.0, rect.size.y), Color(0.06, 0.06, 0.08))
	var lip_x := rect.position.x + 10.0 if right else rect.end.x - 12.0
	draw_rect(Rect2(lip_x, rect.position.y, 2.0, rect.size.y), Color(STEEL_HI, 0.6))
	# The outer edge, in shadow.
	var outer_x := rect.end.x - 14.0 if right else rect.position.x
	draw_rect(Rect2(outer_x, rect.position.y, 14.0, rect.size.y), Color(0, 0, 0, 0.35))


## Two round call buttons on the right jamb, the up one lit.
func _draw_call_panel(rect: Rect2, a: float) -> void:
	draw_rect(rect, Color(STEEL_MID, a))
	draw_rect(rect, Color(STEEL_LO, a), false, 2.0)
	var cx := rect.get_center().x
	for i in 2:
		var c := Vector2(cx, rect.position.y + 34 + i * 52)
		var lit := i == 0
		draw_circle(c, 13.0, Color(0.08, 0.08, 0.1, a))
		draw_circle(c, 10.0, Color(LED, a) if lit else Color(STEEL_LO, a))
		if lit:
			draw_circle(c, 18.0, Color(LED, 0.15 * a))


func _draw_lintel(view: Vector2, a: float) -> void:
	draw_rect(Rect2(0, 0, view.x, LINTEL_H), Color(FRAME, a))
	draw_rect(Rect2(0, LINTEL_H - 4, view.x, 4), Color(STEEL_HI, 0.45 * a))
	# The indicator: an amber up arrow and the floor number in a dark window,
	# hung in the lintel just under the header bar.
	var cx := view.x * 0.5
	var win := Rect2(cx - 92, LINTEL_H - 66, 184, 54)
	draw_rect(win.grow(5), Color(LED, 0.07 * a))
	draw_rect(win, Color(0.02, 0.02, 0.03, a))
	draw_rect(win, Color(STEEL_MID, 0.8 * a), false, 2.0)
	var glow := Color(LED, a)
	var arrow := PackedVector2Array([
		win.position + Vector2(26, 38), win.position + Vector2(44, 16), win.position + Vector2(62, 38),
	])
	draw_colored_polygon(arrow, glow)
	var font: Font = DISPLAY_FONT
	var text := "%02d" % _floor_shown
	var fs := 34
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(win.position.x + 120 - tw * 0.5, win.position.y + 41), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, glow)
