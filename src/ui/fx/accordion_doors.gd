class_name AccordionDoors
extends Control
## Act II's folding steel lift doors (designer's mock, patch 1.33), the office's
## answer to the casino's drapes. Two of them, one per side, each a sheet of
## `ElevatorRules.PLEATS` pleats pulled by a heavy post.
##
## One node, two uses:
## - IDLE (`AccordionDoors.idle()`): on every Act II screen, folded thin at the
##   edges and in shadow, above the painting and below the UI. Every few seconds
##   they twitch shut on Ace, bump him (the safety edge flashes amber) and pull
##   back. Group `GROUP`, so the ride can hide them while it runs.
## - RIDE (`ElevatorTransition` owns one): `closure` 0..1 unfolds them across
##   the screen with the stickers on.
##
## Everything is drawn in `_draw`. The sheet is laid out in the mock's units and
## squeezed by the transform, so a sticker on it folds up with the pleats.

const GROUP := &"idle_doors"
const DISPLAY_FONT := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")
const MARKER_FONT := preload("res://assets/fonts/PermanentMarker-Regular.ttf")

## The pleat, outer to inner: the shading across one fold of steel.
const PLEAT_STOPS := [0.0, 0.18, 0.42, 0.5, 0.64, 0.88, 1.0]
const PLEAT_COLOURS := [
	Color("1d2228"), Color("4f5864"), Color("8f9aa6"), Color("b3bdc8"),
	Color("6a7480"), Color("2b3138"), Color("15191e"),
]
const BLUE := Color("5aa9ff")
const AMBER := Color("ffb347")

## true: the quiet doors on a screen; false: the ride's.
var idle_mode := true
## The map parks them thinner (the plan needs the room).
var on_map := false
## 0 parked, 1 shut (the ride drives it).
var closure := 0.0
## Sheet pixels the doors bounce back as they meet.
var knock_px := 0.0
var show_stickers := false
## How lit the steel is: `ElevatorRules.IDLE_SHADE` at rest, 1 on a ride.
var shade := ElevatorRules.IDLE_SHADE

var _clock := 0.0
var _suits := {}
var _rounded: StyleBoxFlat = null


static func idle(map := false) -> AccordionDoors:
	var doors := AccordionDoors.new()
	doors.on_map = map
	doors.add_to_group(GROUP)
	return doors


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for suit in ["spade", "heart", "club", "diamond"]:
		var path := "res://assets/icons/suit_%s.png" % suit
		if ResourceLoader.exists(path):
			_suits[suit] = load(path)
	_rounded = StyleBoxFlat.new()
	_rounded.anti_aliasing = true


func _notification(what: int) -> void:
	# Each time the doors are shown again (after a ride), the twitch starts
	# from parked, so the hand-off from the ride's doors never jumps.
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_clock = 0.0


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if idle_mode:
		# Real seconds: the 2x combat speed and hit-stop leave the doors alone.
		_clock += delta / maxf(0.05, Engine.time_scale)
	queue_redraw()


## The top of the doors: under the header bar.
func _top() -> float:
	return HeaderHud.BAR_HEIGHT


func _draw() -> void:
	var view := size
	if view.x <= 0.0:
		return
	var k := view.x / ElevatorRules.MOCK_W
	var top := _top()
	var height := view.y - top
	var ky := height / ElevatorRules.SHEET_H
	var cycle := fposmod(_clock / ElevatorRules.IDLE_PERIOD, 1.0)
	var fraction := ElevatorRules.door_fraction(ElevatorRules.parked_fraction(on_map), closure)
	var amber := 0.0
	if idle_mode:
		fraction += ElevatorRules.twitch(cycle) * ElevatorRules.nudge_fraction(on_map)
		amber = ElevatorRules.flash(cycle)
	var door_w := fraction * view.x - knock_px * k
	var post_w := ElevatorRules.POST_W * k
	var fab_w := maxf(0.0, door_w - post_w)
	var tint := Color(shade, shade, shade * 1.04)
	for left in [true, false]:
		var fab_x := 0.0 if left else view.x - fab_w
		# The post rides the leading edge; with the doors parked off screen
		# (door_w 0) it is off screen too.
		var post_x := door_w - post_w if left else view.x - door_w
		_draw_shadow(post_x, post_w, top, height, left, k)
		_draw_sheet(fab_x, fab_w, top, height, k, ky, tint)
		if show_stickers and fab_w > 2.0:
			_draw_stickers(left, fab_x, fab_w, top, k, ky, tint)
			_draw_folds(fab_x, fab_w, top, height)
		_draw_post(post_x, post_w, top, height, left, k, ky, tint, amber)


## The shadow the post throws on the room, toward the middle of the screen.
func _draw_shadow(post_x: float, post_w: float, top: float, height: float, left: bool, k: float) -> void:
	var w := 14.0 * k
	var x0 := post_x + post_w if left else post_x - w
	var dark := Color(0, 0, 0, 0.5 * clampf(shade * 1.4, 0.0, 1.0))
	var clear := Color(0, 0, 0, 0)
	var near := dark if left else clear
	var far := clear if left else dark
	draw_polygon(PackedVector2Array([Vector2(x0, top), Vector2(x0 + w, top),
		Vector2(x0 + w, top + height), Vector2(x0, top + height)]),
		PackedColorArray([near, far, far, near]))


func _draw_sheet(x: float, w: float, top: float, height: float, k: float, ky: float, tint: Color) -> void:
	if w <= 0.0:
		return
	var pleat := w / ElevatorRules.PLEATS
	var bottom := top + height
	for i in ElevatorRules.PLEATS:
		var px := x + pleat * i
		for s in PLEAT_STOPS.size() - 1:
			var a := px + pleat * float(PLEAT_STOPS[s])
			var b := px + pleat * float(PLEAT_STOPS[s + 1])
			var ca: Color = PLEAT_COLOURS[s] * tint
			var cb: Color = PLEAT_COLOURS[s + 1] * tint
			draw_polygon(PackedVector2Array([Vector2(a, top), Vector2(b, top), Vector2(b, bottom), Vector2(a, bottom)]),
				PackedColorArray([ca, cb, cb, ca]))
		# A hinge rivet top, middle and bottom of each pleat, once there is
		# room to see one.
		if pleat >= 5.0:
			for f in [0.14, 0.5, 0.86]:
				draw_circle(Vector2(px + pleat * 0.5, top + height * f), 1.6 * k,
					Color(1, 1, 1, 0.4 * shade))
	# The track along the top and the guide along the floor.
	var band := 12.0 * ky
	for y in [top, bottom - band]:
		var hi := Color("5a636e") * tint
		var lo := Color("262b32") * tint
		draw_polygon(PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + band), Vector2(x, y + band)]),
			PackedColorArray([hi, hi, lo, lo]))


## The pleats' light and shadow laid over the stickers, so they read as stuck
## onto the folds rather than floating above them.
func _draw_folds(x: float, w: float, top: float, height: float) -> void:
	var pleat := w / ElevatorRules.PLEATS
	var stops := [0.0, 0.18, 0.46, 0.56, 0.72, 1.0]
	var tones := [Color(0, 0, 0, 0.45), Color(0, 0, 0, 0.12), Color(1, 1, 1, 0.14),
		Color(1, 1, 1, 0.04), Color(0, 0, 0, 0.2), Color(0, 0, 0, 0.5)]
	var bottom := top + height
	for i in ElevatorRules.PLEATS:
		var px := x + pleat * i
		for s in stops.size() - 1:
			var a := px + pleat * float(stops[s])
			var b := px + pleat * float(stops[s + 1])
			var ca: Color = tones[s]
			var cb: Color = tones[s + 1]
			draw_polygon(PackedVector2Array([Vector2(a, top), Vector2(b, top), Vector2(b, bottom), Vector2(a, bottom)]),
				PackedColorArray([ca, cb, cb, ca]))


func _draw_post(x: float, w: float, top: float, height: float, left: bool, k: float, ky: float,
		tint: Color, amber: float) -> void:
	var bottom := top + height
	var c0 := Color("20252c") * tint
	var c1 := Color("59626d") * tint
	var c2 := Color("2a3038") * tint
	var mid := x + w * 0.45
	draw_polygon(PackedVector2Array([Vector2(x, top), Vector2(mid, top), Vector2(mid, bottom), Vector2(x, bottom)]),
		PackedColorArray([c0, c1, c1, c0]))
	draw_polygon(PackedVector2Array([Vector2(mid, top), Vector2(x + w, top), Vector2(x + w, bottom), Vector2(mid, bottom)]),
		PackedColorArray([c1, c2, c2, c1]))
	# The worn chrome handle.
	var handle := Rect2(x + 5.0 * k, top + height * 0.44, 6.0 * k, 84.0 * ky)
	draw_rect(handle, Color("c4ccd5") * tint)
	draw_rect(Rect2(handle.position.x + handle.size.x * 0.35, handle.position.y, handle.size.x * 0.3, handle.size.y),
		Color("eef2f6") * tint)
	# Hazard stripes at the base.
	var hz := Rect2(x + 3.0 * k, bottom - (12.0 + 46.0) * ky, w - 6.0 * k, 46.0 * ky)
	draw_rect(hz, Color("151515") * tint)
	var clip := PackedVector2Array([hz.position, Vector2(hz.end.x, hz.position.y), hz.end, Vector2(hz.position.x, hz.end.y)])
	var step := 14.0 * k
	var yy := hz.position.y - hz.size.x
	while yy < hz.end.y:
		var band := PackedVector2Array([
			Vector2(hz.position.x, yy), Vector2(hz.end.x, yy - hz.size.x),
			Vector2(hz.end.x, yy - hz.size.x + step * 0.5), Vector2(hz.position.x, yy + step * 0.5)])
		for piece in Geometry2D.intersect_polygons(band, clip):
			draw_colored_polygon(piece, Color("f2c230") * tint)
		yy += step
	# The safety edge on the leading side: tube blue, amber when it meets Ace.
	var edge := BLUE.lerp(AMBER, amber)
	var ex := x + w - 1.0 * k if left else x - 1.0 * k
	var glow := 6.0 * k * (1.0 + amber)
	draw_rect(Rect2(ex - glow * 0.5, top, 2.0 * k + glow, height - 70.0 * ky),
		Color(edge, 0.18 + 0.3 * amber))
	draw_rect(Rect2(ex, top, 2.0 * k, height - 70.0 * ky), Color(edge, 0.55 + 0.45 * maxf(amber, shade)))


# ------------------------------------------------------------------ stickers

func _draw_stickers(left: bool, fab_x: float, fab_w: float, top: float, k: float, ky: float, tint: Color) -> void:
	var squeeze := fab_w / (ElevatorRules.SHEET_W * k)
	var sheet := Transform2D(0.0, Vector2(squeeze * k, ky), 0.0, Vector2(fab_x, top))
	for sticker: Dictionary in ElevatorRules.STICKERS:
		if (sticker.side == "left") != left:
			continue
		var w: float = sticker.w
		var h: float = sticker.h
		var sx: float = ElevatorRules.SHEET_W - float(sticker.x) - w if left else float(sticker.x)
		var local := Transform2D(deg_to_rad(float(sticker.rot)), Vector2(sx + w * 0.5, float(sticker.y) + h * 0.5))
		draw_set_transform_matrix(sheet * local)
		_draw_sticker(String(sticker.kind), Rect2(-w * 0.5, -h * 0.5, w, h), tint)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _box(rect: Rect2, fill: Color, radius: float, border := 0.0, border_colour := Color.WHITE) -> void:
	_rounded.bg_color = fill
	_rounded.set_corner_radius_all(int(radius))
	_rounded.set_border_width_all(int(border))
	_rounded.border_color = border_colour
	draw_style_box(_rounded, rect)


func _shadow(rect: Rect2, radius: float) -> void:
	_box(Rect2(rect.position + Vector2(0, 5), rect.size), Color(0, 0, 0, 0.45), radius)


func _text(font: Font, text: String, centre: Vector2, font_size: int, colour: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, Vector2(centre.x - w * 0.5, centre.y + font_size * 0.35), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)


func _draw_sticker(kind: String, r: Rect2, tint: Color) -> void:
	var body := get_theme_default_font()
	var c := r.get_center()
	match kind:
		"suit_spade", "suit_heart", "suit_club", "suit_diamond":
			# A vinyl sticker: the game's own suit art on a white die-cut plate.
			_shadow(r, 22)
			_box(r, Color.WHITE * tint, 22)
			var tex: Texture2D = _suits.get(kind.substr(5))
			if tex != null:
				draw_texture_rect(tex, r.grow(-10), false, tint)
		"hate_my_job":
			var torn := PackedVector2Array()
			for p in [Vector2(0, .04), Vector2(.06, 0), Vector2(.52, .03), Vector2(1, 0), Vector2(.98, .52),
					Vector2(1, 1), Vector2(.46, .97), Vector2(.04, 1), Vector2(0, .6)]:
				torn.append(r.position + r.size * p)
			var shadow := PackedVector2Array()
			for p in torn:
				shadow.append(p + Vector2(0, 6))
			draw_colored_polygon(shadow, Color(0, 0, 0, 0.45))
			draw_colored_polygon(torn, Color("ffe866") * tint)
			_text(MARKER_FONT, "I HATE", c + Vector2(0, -18), 34, Color("1b1b1b"))
			_text(MARKER_FONT, "MY JOB", c + Vector2(0, 20), 34, Color("1b1b1b"))
		"okayest":
			var radius := r.size.x * 0.5
			draw_circle(c + Vector2(0, 5), radius + 4, Color(0, 0, 0, 0.45))
			draw_circle(c, radius + 4, Color.WHITE * tint)
			draw_circle(c, radius, Color("3a7bd5") * tint)
			draw_arc(c, radius * 0.84, 0, TAU, 64, Color("f2c230") * tint, radius * 0.08, true)
			_text(body, "WORLD'S", c + Vector2(0, -28), 13, Color.WHITE * tint)
			_text(DISPLAY_FONT, "OKAYEST", c, 22, Color.WHITE * tint)
			_text(body, "EMPLOYEE", c + Vector2(0, 28), 13, Color.WHITE * tint)
		"lean_on_doors":
			_shadow(r, 2)
			_box(r, Color("f2c230") * tint, 2, 4, Color("151515"))
			var tri := PackedVector2Array([r.position + Vector2(18, 14), r.position + Vector2(30, 36),
				r.position + Vector2(6, 36)])
			draw_colored_polygon(tri, Color("151515"))
			_text(body, "DO NOT LEAN", c + Vector2(12, -9), 15, Color("151515"))
			_text(body, "ON DOORS", c + Vector2(12, 11), 15, Color("151515"))
		"kpis":
			_shadow(r, 22)
			_box(r, Color.WHITE * tint, 22)
			_text(body, "Ask me about", c + Vector2(0, -12), 20, Color("1b2433") * tint)
			var my := "my "
			var kpi := "KPIs"
			var w_my := body.get_string_size(my, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			var w_kpi := body.get_string_size(kpi, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			var x0 := c.x - (w_my + w_kpi) * 0.5
			var base := c.y + 15 + 7
			draw_string(body, Vector2(x0, base), my, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("1b2433") * tint)
			draw_string(body, Vector2(x0 + w_my, base), kpi, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("d23c5a") * tint)
		"dreams_casino":
			_box(r.grow(6), Color(0.77, 0.35, 1.0, 0.3), 20)
			_shadow(r, 14)
			_box(r, Color("2a1142") * tint, 14, 3, Color.WHITE * tint)
			_text(DISPLAY_FONT, "Dreams Casino", c, 26, Color("ffcf4a") * tint)
		"synergy":
			var radius := r.size.x * 0.5
			draw_circle(c + Vector2(0, 5), radius + 4, Color(0, 0, 0, 0.45))
			draw_circle(c, radius + 4, Color.WHITE * tint)
			draw_circle(c, radius, Color("f2c230") * tint)
			_text(body, ":|", c + Vector2(0, -14), 30, Color("151515"))
			_text(body, "SYNERGY!", c + Vector2(0, 20), 15, Color("151515"))
