class_name ElevatorTransition
extends Control
## Act II's screen change (patch 1.33, the designer's accordion mock): the
## folding lift doors that stand parked at the screen's edges unfold across
## it and meet in the middle (`ElevatorRules.CLOSE_SEC`), stay shut while the
## car rides (a knock as they meet, the amber floor indicator ticks, "DING"),
## then fold back to wherever the new screen parks them.
##
## The stickers only exist on the ride. They are printed on the sheet, so they
## come out of the folds squeezed and widen as the doors unfold; nothing pops in.
##
## Same contract as CurtainTransition (`cover`, `adopt_screen`, `reveal`,
## `is_busy`, `is_covering`, `debug_pose`), so `Game` can hand a swap to either.
## The idle doors on both screens are hidden while it runs, so there is only
## ever one pair. Wall clock throughout: hit-stop and the 2x speed leave it alone.

const LED := Color("ffb347")
const DISPLAY_FONT := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")
## When, into the shut stretch, the bell rings.
const DING_AT := 0.32

enum Phase { NONE, CLOSE, SHUT, OPEN }

var _doors: AccordionDoors
var _indicator: Control
var _phase := Phase.NONE
var _clock := 0.0
var _last_us := 0
var _busy := false
var _covering := false
var _parked_from := 0.0
var _parked_to := 0.0
var _floor_from := 1
var _floor_to := 1
var _shut_clock := 0.0


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_doors = AccordionDoors.new()
	_doors.idle_mode = false
	_doors.show_stickers = true
	add_child(_doors)
	_indicator = Control.new()
	_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_indicator.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_indicator.draw.connect(_draw_indicator)
	add_child(_indicator)


func is_busy() -> bool:
	return _busy


func is_covering() -> bool:
	return _covering


func cover() -> void:
	_busy = true
	_covering = true
	_parked_from = _idle_parked()
	_parked_to = _parked_from
	_floor_from = _current_floor()
	_floor_to = _floor_from
	_set_idle_visible(false)
	_show_overlay()
	_set_closure(0.0, _parked_from)
	_phase = Phase.CLOSE
	_restart_clock()
	while _phase == Phase.CLOSE:
		await get_tree().process_frame
	_covering = false


## The new screen is behind the doors: its own idle doors are hidden until the
## ride ends, and they say where to park when the doors fold back.
func adopt_screen() -> void:
	_parked_to = _idle_parked()
	_floor_to = _current_floor()
	_set_idle_visible(false)


func reveal() -> void:
	# The doors stay shut for the whole ride, however quickly Game asks.
	while _phase == Phase.SHUT and _shut_clock < ElevatorRules.SHUT_SEC:
		await get_tree().process_frame
	_phase = Phase.OPEN
	_restart_clock()
	while _phase == Phase.OPEN:
		await get_tree().process_frame
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_idle_visible(true)
	_busy = false


## A still for review (`CB_DEBUG_CURTAIN_POSE`): 0 parked, 1 shut.
func debug_pose(progress: float) -> void:
	_parked_from = _idle_parked()
	_floor_from = _current_floor()
	_floor_to = _floor_from
	_set_idle_visible(false)
	_show_overlay()
	_phase = Phase.NONE
	_shut_clock = ElevatorRules.SHUT_SEC * 0.6 if progress >= 1.0 else 0.0
	_set_closure(clampf(progress, 0.0, 1.0), _parked_from)


func _current_floor() -> int:
	if Game.run == null:
		return 1
	return maxi(1, Game.run.current_stop())


## How far the visible idle doors are parked (0 when a screen has none, as
## on the way in from Act I: the doors then come in from off screen).
func _idle_parked() -> float:
	for node in get_tree().get_nodes_in_group(AccordionDoors.GROUP):
		var doors := node as AccordionDoors
		if doors != null and doors.is_inside_tree() and doors.get_parent() != null \
				and doors.get_parent().is_visible_in_tree():
			return ElevatorRules.parked_fraction(doors.on_map)
	return 0.0


func _set_idle_visible(on: bool) -> void:
	for node in get_tree().get_nodes_in_group(AccordionDoors.GROUP):
		(node as CanvasItem).visible = on


func _show_overlay() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP


func _restart_clock() -> void:
	_clock = 0.0
	_last_us = Time.get_ticks_usec()


func _set_closure(closure: float, parked: float) -> void:
	# The doors model their position as a closure between "parked" and "shut";
	# the parked width differs per screen, so it is fed in each time.
	_doors.on_map = false
	var base := ElevatorRules.parked_fraction(false)
	# Map `parked` into the doors' own parked width by adjusting closure so
	# door_fraction(base, c) == door_fraction(parked, closure).
	var want := ElevatorRules.door_fraction(parked, closure)
	_doors.closure = (want - base) / (0.5 - base)
	_doors.shade = lerpf(ElevatorRules.IDLE_SHADE, 1.0, closure)
	_doors.queue_redraw()
	_indicator.modulate.a = clampf((closure - 0.6) / 0.4, 0.0, 1.0)
	_indicator.queue_redraw()


func _process(_delta: float) -> void:
	if _phase == Phase.NONE:
		return
	var now := Time.get_ticks_usec()
	var dt := minf(0.05, float(now - _last_us) / 1000000.0)
	_last_us = now
	_clock += dt
	match _phase:
		Phase.CLOSE:
			var t := clampf(_clock / ElevatorRules.CLOSE_SEC, 0.0, 1.0)
			_set_closure(ElevatorRules.closing(t), _parked_from)
			if t >= 1.0:
				_phase = Phase.SHUT
				_shut_clock = 0.0
		Phase.SHUT:
			_shut_clock += dt
			var k := clampf(_shut_clock / ElevatorRules.KNOCK_SEC, 0.0, 1.0)
			_doors.knock_px = ElevatorRules.knock(k) * ElevatorRules.KNOCK_PX
			_set_closure(1.0, _parked_to)
		Phase.OPEN:
			_doors.knock_px = 0.0
			var t := clampf(_clock / ElevatorRules.OPEN_SEC, 0.0, 1.0)
			_set_closure(ElevatorRules.opening(t), _parked_to)
			if t >= 1.0:
				_phase = Phase.NONE


## The amber floor indicator under the header while the doors are shut, and
## the bell when the car arrives.
func _draw_indicator() -> void:
	var view := _indicator.size
	var cx := view.x * 0.5
	var top := HeaderHud.BAR_HEIGHT + 22.0
	var win := Rect2(cx - 84, top, 168, 52)
	_indicator.draw_rect(win.grow(8), Color(LED, 0.08))
	_indicator.draw_rect(win, Color(0.03, 0.03, 0.04, 0.95))
	_indicator.draw_rect(win, Color(0.45, 0.5, 0.56), false, 2.0)
	var shown := _floor_from
	if _phase == Phase.OPEN or _shut_clock >= DING_AT:
		shown = _floor_to
	var arrow := PackedVector2Array([win.position + Vector2(24, 37), win.position + Vector2(42, 15),
		win.position + Vector2(60, 37)])
	_indicator.draw_colored_polygon(arrow, LED)
	var text := "%02d" % shown
	var tw := DISPLAY_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x
	_indicator.draw_string(DISPLAY_FONT, Vector2(win.position.x + 116 - tw * 0.5, win.position.y + 39), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 32, LED)
	if _phase == Phase.OPEN or _shut_clock >= DING_AT:
		var pill := Rect2(cx - 46, win.end.y + 12, 92, 34)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(LED, 0.95)
		box.set_corner_radius_all(17)
		box.anti_aliasing = true
		_indicator.draw_style_box(box, pill)
		var ding := "DING"
		var dw := DISPLAY_FONT.get_string_size(ding, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_indicator.draw_string(DISPLAY_FONT, Vector2(cx - dw * 0.5, pill.position.y + 25), ding,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("2a1405"))
