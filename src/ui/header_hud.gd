class_name HeaderHud
extends Control
## Persistent run header (doc's "Screen UI"): Ace's portrait and HP, then
## Relics, top-left (the Slay the Spire reference bar, 0.0.111); Gold /
## Encounter / Timer / Layout Tab / Settings top-right, left to right in that
## order. Lives in HudLayer so it survives every screen swap.

const BAR_HEIGHT := 64.0
const EDGE_PAD := 22.0
const ICON_SIZE := 40.0
const BUTTON_SIZE := Vector2(46, 40)

## Screens outside an active run — the header has no business appearing on
## these even though Game.run may still be holding the just-finished run's
## data for their own summary text (patch 0.17).
const HIDDEN_SCREENS := [
	"res://scenes/screens/main_menu.tscn",
	"res://scenes/screens/game_over_screen.tscn",
	"res://scenes/screens/victory_screen.tscn",
]

var _bar: Control
var _relics_row: HBoxContainer
var _right_row: HBoxContainer
var _timer_label: Label
var _coins_label: Label
var _encounter_label: Label
var _hp_label: Label
var _last_relic_count := -1
## Relics that would run under the encounter tab continue on its right side.
var _relics_overflow: HBoxContainer
var _relic_icons: Array[TextureRect] = []
var _relics_on_left := -1
var _encounter_tab: EncounterTab


## Ace's face in a gold-rimmed medallion: the portrait art drawn through a
## circular polygon with UVs cropped to the face, so no mask shader is needed.
class Portrait:
	extends Control
	const SEGMENTS := 48
	const UV_CENTRE := Vector2(0.5, 0.40)   # where the face sits in the portrait
	const UV_RADIUS := 0.30
	var texture: Texture2D = null

	func _draw() -> void:
		var centre := size * 0.5
		var radius := minf(size.x, size.y) * 0.5 - 2.0
		if texture != null:
			var points := PackedVector2Array()
			var uvs := PackedVector2Array()
			var colors := PackedColorArray()
			for i in SEGMENTS:
				var angle := TAU * float(i) / SEGMENTS
				var dir := Vector2(cos(angle), sin(angle))
				points.append(centre + dir * radius)
				uvs.append(UV_CENTRE + dir * UV_RADIUS)
				colors.append(Color.WHITE)
			draw_polygon(points, colors, uvs, texture)
		else:
			draw_circle(centre, radius, Color(0.25, 0.1, 0.12))
		var ring: Color = NeonPalette.current().tube
		draw_arc(centre, radius + 3.0, 0, TAU, SEGMENTS, Color(ring.r, ring.g, ring.b, 0.35), 6.0, true)
		draw_arc(centre, radius + 0.5, 0, TAU, SEGMENTS, ring, 3.0, true)


## A distinct bolded bar behind the header content (patch 0.17 — "like in
## Slay the Spire"): a dark banded panel with a gold trim line along its
## bottom edge, instead of text floating directly on the scene art.
class Bar:
	extends Control

	func _draw() -> void:
		var p := NeonPalette.current()
		var glass: Color = p.glass_deep
		draw_rect(Rect2(Vector2.ZERO, size), Color(glass.r, glass.g, glass.b, 0.9))
		# The tube along the bottom edge: bright in the middle of the bar, softer at the ends.
		var tube: Color = p.tube
		var steps := 24
		for i in steps:
			var x0 := size.x * float(i) / steps
			var x1 := size.x * float(i + 1) / steps
			var mid := 1.0 - absf((float(i) + 0.5) / steps - 0.5) * 2.0
			var line := Color(tube.r, tube.g, tube.b, 0.55 + 0.4 * mid)
			draw_rect(Rect2(Vector2(x0, size.y - 6), Vector2(x1 - x0 + 1.0, 6)), Color(line.r, line.g, line.b, 0.18))
			draw_rect(Rect2(Vector2(x0, size.y - 3), Vector2(x1 - x0 + 1.0, 3)), line)


## The encounter tab (0.126): a glass tab that hangs from the top rail with the
## run's ten stops under the number: lit for the ones behind you, a bright one for
## where you are, the boss at the end.
class EncounterTab:
	extends Control
	const TAB_SIZE := Vector2(380, 70)
	var encounter := 1:
		set(v):
			if v != encounter:
				encounter = v
				queue_redraw()
	var act := 1:
		set(v):
			if v != act:
				act = v
				queue_redraw()

	func _init() -> void:
		custom_minimum_size = TAB_SIZE
		size = TAB_SIZE

	func _draw() -> void:
		var p := NeonPalette.current()
		var tube: Color = p.tube
		var glass: Color = p.glass_deep
		var box := StyleBoxFlat.new()
		box.bg_color = Color(glass.r, glass.g, glass.b, 0.96)
		box.border_color = Color(tube.r, tube.g, tube.b, 0.9)
		box.set_border_width_all(2)
		box.border_width_top = 0
		box.corner_radius_bottom_left = 16
		box.corner_radius_bottom_right = 16
		box.shadow_color = Color(tube.r, tube.g, tube.b, 0.4)
		box.shadow_size = 9
		draw_style_box(box, Rect2(Vector2.ZERO, size))
		var font := get_theme_font("font", "SubtitleLabel")
		var label := "ENCOUNTER" if act <= 1 else "ACT %s  ·  ENCOUNTER" % ["I", "II", "III", "IV"][mini(act, 4) - 1]
		var number := str(encounter)
		var small := 15
		var big := 30
		var w1 := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
		var w2 := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
		var w3 := font.get_string_size(" / 10", HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		var x := (size.x - (w1 + w2 + w3 + 16.0)) * 0.5
		draw_string(font, Vector2(x, 28), label, HORIZONTAL_ALIGNMENT_LEFT, -1, small, p.dim)
		draw_string(font, Vector2(x + w1 + 8.0, 33), number, HORIZONTAL_ALIGNMENT_LEFT, -1, big, Color.WHITE)
		draw_string(font, Vector2(x + w1 + w2 + 8.0, 33), " / 10", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, p.dim)
		# ten stops
		var gap := 26.0
		var x0 := (size.x - gap * 9.0) * 0.5
		for i in 10:
			var at := Vector2(x0 + gap * i, 52.0)
			var stop := i + 1
			if stop < encounter:
				draw_circle(at, 5.0, Color(tube.r, tube.g, tube.b, 0.95))
			elif stop == encounter:
				draw_circle(at, 10.0, Color(tube.r, tube.g, tube.b, 0.25))
				draw_circle(at, 6.5, Color.WHITE)
			else:
				draw_arc(at, 5.0, 0, TAU, 20, Color(1, 1, 1, 0.28), 2.0, true)
			if stop == 10:
				var foe: Color = p.foe
				draw_arc(at, 9.0, 0, TAU, 28, Color(foe.r, foe.g, foe.b, 0.9), 2.0, true)


static func attach(main_node: Node) -> HeaderHud:
	var hud := HeaderHud.new()
	main_node.get_node("HudLayer").add_child(hud)
	return hud


func _ready() -> void:
	# Offsets too, not just anchors: `set_anchors_preset` alone keeps the
	# offsets that cancel the anchors out, the header stays 0 x 0 and every
	# width read off it is wrong (the bar vanished, the tab hung off the left).
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_bar = Bar.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar)

	# Both groups are laid out as rows of one common height and centred
	# against the bar, so nothing in the header sits at a different baseline
	# from its neighbours (patch 0.18).
	_relics_row = HBoxContainer.new()
	_relics_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_relics_row.add_theme_constant_override("separation", 10)
	add_child(_relics_row)
	_relics_overflow = HBoxContainer.new()
	_relics_overflow.alignment = BoxContainer.ALIGNMENT_CENTER
	_relics_overflow.add_theme_constant_override("separation", 10)
	add_child(_relics_overflow)

	# Portrait and health lead the left group (0.0.111): health used to be
	# invisible everywhere outside a fight.
	var portrait := Portrait.new()
	portrait.custom_minimum_size = Vector2(46, 46)
	portrait.tooltip_text = "Ace"
	var portrait_path := "res://assets/characters/ace_portrait.png"
	if ResourceLoader.exists(portrait_path):
		portrait.texture = load(portrait_path)
	_relics_row.add_child(portrait)
	# The heart and its number are one unit with a tight gap of their own
	# (patch 0.113: "HP numbers should sit adjacent to the heart icon"), not
	# two items separated by the row's 10 px.
	var health_box := HBoxContainer.new()
	health_box.add_theme_constant_override("separation", 5)
	health_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_relics_row.add_child(health_box)
	var heart := TextureRect.new()
	var heart_path := "res://assets/icons/icon_health.png"
	if ResourceLoader.exists(heart_path):
		heart.texture = load(heart_path)
	heart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heart.custom_minimum_size = Vector2(30, 30)
	heart.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heart.tooltip_text = "Health"
	health_box.add_child(heart)
	_hp_label = _header_label("")
	_hp_label.tooltip_text = "Health"
	_hp_label.add_theme_color_override("font_color", Color(1.0, 0.97, 0.99))
	health_box.add_child(_hp_label)
	var divider := VSeparator.new()
	divider.custom_minimum_size = Vector2(4, 34)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_relics_row.add_child(divider)
	_relics_row.set_meta("fixed_children", _relics_row.get_child_count())

	_right_row = HBoxContainer.new()
	_right_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_right_row.add_theme_constant_override("separation", 16)
	add_child(_right_row)
	var right := _right_row

	# Gold and the encounter number belong on this row too (patch 0.18);
	# they used to float on their own line under the bar on the combat screen.
	var coin := TextureRect.new()
	coin.texture = load("res://assets/icons/coin.png") if ResourceLoader.exists("res://assets/icons/coin.png") else null
	coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin.custom_minimum_size = Vector2(30, 30)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin.tooltip_text = "Gold"
	coin.mouse_filter = Control.MOUSE_FILTER_PASS
	right.add_child(coin)
	_coins_label = _header_label("")
	_coins_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_coins_label.tooltip_text = "Gold"
	right.add_child(_coins_label)

	# The encounter hangs from the middle of the bar as a tab with ten stops (0.126).
	_encounter_label = _header_label("")
	_encounter_label.tooltip_text = "Encounter"
	_encounter_tab = EncounterTab.new()
	_encounter_tab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_encounter_tab)

	_timer_label = _header_label("00:00")
	_timer_label.tooltip_text = "Run time"
	right.add_child(_timer_label)

	right.add_child(_header_button("🎰", "Layout", _open_layout_tab))
	right.add_child(_header_button("⚙", "Settings", _open_settings_tab))

	_reserve_number_widths.call_deferred()


static func _header_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"SubtitleLabel"
	label.add_theme_font_size_override("font_size", 24)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(0, BUTTON_SIZE.y)
	return label


## Every number in the header gets a FIXED column wide enough for its widest
## reading, right-aligned inside it (patch 0.22: "UI elements slightly shift
## due to the numbers on the timer ticking"). The display font is Alfa Slab
## One, whose digits are proportional - "1" is narrower than "0" - and both
## header rows are positioned every frame from their own measured width, so
## 00:01 -> 00:11 used to drag every sibling sideways once a second.
##
## Deferred because a Label only resolves its theme font once it is inside the
## tree; measured off an orphan it returns the plain default (patch 0.18).
func _reserve_number_widths() -> void:
	var digit := _widest_digit(_timer_label)
	_reserve(_timer_label, "%s%s:%s%s" % [digit, digit, digit, digit])
	_reserve(_coins_label, digit.repeat(4), HORIZONTAL_ALIGNMENT_LEFT)
	# Left-aligned: right-aligning it inside a "999/999" column parked a
	# two-digit reading at the far end, a thumb's width from the heart.
	_reserve(_hp_label, "%s/%s" % [digit.repeat(3), digit.repeat(3)],
		HORIZONTAL_ALIGNMENT_LEFT)


## Alfa Slab One has no tabular figures, so the widest glyph is measured
## rather than assumed.
static func _widest_digit(label: Label) -> String:
	var font := label.get_theme_font("font")
	if font == null:
		return "0"
	var size := label.get_theme_font_size("font_size")
	var widest := "0"
	var best := 0.0
	for value in 10:
		var glyph := str(value)
		var width := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if width > best:
			best = width
			widest = glyph
	return widest


static func _reserve(label: Label, widest: String,
		align := HORIZONTAL_ALIGNMENT_RIGHT) -> void:
	label.horizontal_alignment = align
	var font := label.get_theme_font("font")
	if font == null:
		return
	var size := label.get_theme_font_size("font_size")
	label.custom_minimum_size.x = ceilf(
		font.get_string_size(widest, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x) + 2.0


static func _header_button(text: String, hint: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.custom_minimum_size = BUTTON_SIZE
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(action)
	return button


func _process(delta: float) -> void:
	visible = Game.run != null and not HIDDEN_SCREENS.has(Game.current_screen_path)
	if not visible:
		return
	if not Game.cinematic_playing:
		# Wall clock, not game time: `delta` is scaled by the combat speed
		# toggle and by hitstop, and the run timer must count real seconds.
		Game.run_elapsed_sec += delta / maxf(Engine.time_scale, 0.001)
	var total := int(Game.run_elapsed_sec)
	_timer_label.text = "%02d:%02d" % [total / 60, total % 60]
	_coins_label.text = "%d" % Game.run.coins
	# During a fight the combat screen publishes what Ace's own panel shows,
	# because run.hp is only written back when the fight ends.
	var hp := Game.live_hp if Game.live_hp >= 0 else Game.run.hp
	_hp_label.text = "%d/%d" % [hp, Game.run.max_hp]
	# Each act counts its own ten stops (build 1.35).
	_encounter_tab.encounter = clampi(Game.run.current_stop(), 1, 10)
	_encounter_tab.act = Game.run.act
	if Game.run.relic_ids.size() != _last_relic_count:
		_refresh_relics()
	var view_width := get_viewport_rect().size.x
	_bar.size = Vector2(view_width, BAR_HEIGHT)
	_encounter_tab.position = Vector2((view_width - _encounter_tab.size.x) * 0.5, 0.0)
	# Anchoring rows without a known content width fights Godot's anchor math
	# (it collapses to zero/negative width) — position them against their own
	# measured size instead, vertically centred in the bar.
	_relics_row.position = Vector2(EDGE_PAD,
		(BAR_HEIGHT - _relics_row.size.y) * 0.5)
	_right_row.position = Vector2(view_width - _right_row.size.x - EDGE_PAD,
		(BAR_HEIGHT - _right_row.size.y) * 0.5)
	_split_relics(view_width)


## Fills the left row up to the encounter tab and puts the rest on the tab's
## right side, so no relic is ever hidden behind it.
func _split_relics(view_width: float) -> void:
	var fixed: int = _relics_row.get_meta("fixed_children", 0)
	var used := 0.0
	for index in fixed:
		used += _relics_row.get_child(index).get_combined_minimum_size().x + 10.0
	var tab_left := (view_width - _encounter_tab.size.x) * 0.5 - 16.0
	var slot := ICON_SIZE + 10.0
	var fit := maxi(0, int(floorf((tab_left - EDGE_PAD - used) / slot)))
	fit = mini(fit, _relic_icons.size())
	if fit != _relics_on_left:
		_relics_on_left = fit
		for index in _relic_icons.size():
			var icon := _relic_icons[index]
			var home: Node = _relics_row if index < fit else _relics_overflow
			if icon.get_parent() != home:
				if icon.get_parent() != null:
					icon.get_parent().remove_child(icon)
				home.add_child(icon)
	_relics_overflow.position = Vector2(
		(view_width + _encounter_tab.size.x) * 0.5 + 16.0,
		(BAR_HEIGHT - _relics_overflow.size.y) * 0.5)


func _refresh_relics() -> void:
	_last_relic_count = Game.run.relic_ids.size()
	# The portrait, heart, HP and divider lead the row and stay put; only the
	# relic icons after them are rebuilt.
	var fixed: int = _relics_row.get_meta("fixed_children", 0)
	var children := _relics_row.get_children()
	for index in range(fixed, children.size()):
		_relics_row.remove_child(children[index])
		children[index].queue_free()
	for icon in _relic_icons:
		if is_instance_valid(icon):
			if icon.get_parent() != null:
				icon.get_parent().remove_child(icon)
			icon.queue_free()
	_relic_icons.clear()
	_relics_on_left = -1
	for relic_id in Game.run.relic_ids:
		var relic := Db.content.get_relic(relic_id)
		if relic == null:
			continue
		var icon := TextureRect.new()
		icon.texture = SuitAssets.relic_texture(relic_id)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.tooltip_text = "%s: %s" % [relic.name, relic.description]
		icon.mouse_filter = Control.MOUSE_FILTER_STOP
		_relic_icons.append(icon)
		_relics_overflow.add_child(icon)


func _open_layout_tab() -> void:
	if get_parent().get_node_or_null("LayoutTabOverlay") != null:
		return
	var overlay := LayoutTab.new()
	overlay.name = "LayoutTabOverlay"
	get_parent().add_child(overlay)


func _open_settings_tab() -> void:
	if get_parent().get_node_or_null("SettingsTabOverlay") != null:
		return
	var overlay := SettingsTab.new()
	overlay.name = "SettingsTabOverlay"
	get_parent().add_child(overlay)
