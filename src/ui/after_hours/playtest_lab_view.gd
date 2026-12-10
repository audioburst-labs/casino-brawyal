class_name PlaytestLabView
extends HBoxContainer
## After Hours: the Playtest Lab (build 1.35, restyled 1.36 to the designer's
## mock). Left: the heading, the drop rates and the pity meter that lasts the
## whole run. Middle: the phone running Fortune Tap with its desperate copy.
## Right: the pulls so far. The rules are `AfterHours.pull`.

signal finished(lines: Array, relic_id: StringName)

const TEASE := {
	"common": "Legendary was RIGHT next to it...",
	"rare": "Two more stars and it was gold!",
	"legendary": "You are a VALUED player.",
}
const TIER_COLOUR := {
	"common": Color("9aa7c0"),
	"rare": Color("5aa9ff"),
	"legendary": Color("f5c542"),
}
const TIER_FILL := {
	"common": Color("2a2340"),
	"rare": Color("1a2a5c"),
	"legendary": Color("5c3a0a"),
	"ready": Color("4a1050"),
}
const READY_EDGE := Color("ff8fd0")

var _rng: RandomNumberGenerator
var _pity: Label
var _pity_note: Label
var _pity_bar: ProgressBar
var _spent_label: Label
var _prize_card: PanelContainer
var _tier: Label
var _prize: Label
var _tease: Label
var _log: VBoxContainer
var _empty: Label
var _pull: Button
var _results: Array = []
var _relic: StringName = &""
var _spent := 0


func start(rng: RandomNumberGenerator) -> void:
	_rng = rng
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 80)
	add_child(_left())
	add_child(_phone())
	add_child(_history())
	_refresh()
	if OS.get_environment("CB_DEBUG_AUTOSPIN") != "":
		_on_pull()


func _column(width: float) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(width, 0)
	column.add_theme_constant_override("separation", 22)
	return column


func _left() -> Control:
	var column := _column(600)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	var head := AhStyle.eyebrow("After Hours")
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	column.add_child(head)
	var title := AhStyle.heading("The Playtest Lab", 78)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	column.add_child(title)
	column.add_child(AhStyle.text("A row of dead-eyed testers taps the same phone game. Yours is free to pick up. The pulls are not.",
		21, Color("b8c4da"), HORIZONTAL_ALIGNMENT_LEFT, true))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	column.add_child(gap)

	var rates := AhStyle.panel(AhStyle.blue())
	column.add_child(rates)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	rates.add_child(box)
	box.add_child(AhStyle.eyebrow("Drop rates", AhStyle.ICE, 16, 4))
	(box.get_child(0) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	for line: Array in [["Common: a random sticker", "70%", Color.WHITE],
			["Rare: upgrade an ability", "25%", AhStyle.ICE],
			["Legendary: a relic", "5%", AhStyle.GOLD]]:
		var entry := HBoxContainer.new()
		var what := AhStyle.text(line[0], 21, line[2])
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_child(what)
		entry.add_child(AhStyle.text(line[1], 21, Color("b8c4da")))
		box.add_child(entry)

	var pity := AhStyle.panel(AhStyle.GOLD)
	column.add_child(pity)
	var pbox := VBoxContainer.new()
	pbox.add_theme_constant_override("separation", 12)
	pity.add_child(pbox)
	var top := HBoxContainer.new()
	var pity_label := AhStyle.text("PITY", 20, AhStyle.GOLD)
	pity_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(pity_label)
	_pity = AhStyle.text("", 20, Color.WHITE)
	top.add_child(_pity)
	pbox.add_child(top)
	_pity_bar = ProgressBar.new()
	_pity_bar.max_value = AfterHours.PITY_PULLS
	_pity_bar.show_percentage = false
	_pity_bar.custom_minimum_size = Vector2(0, 22)
	_pity_bar.add_theme_stylebox_override("background", AhStyle.flat(AhStyle.NAVY, Color(0, 0, 0, 0), 11))
	var fill := AhStyle.flat(AhStyle.GOLD, Color(0, 0, 0, 0), 11)
	fill.shadow_color = Color(AhStyle.GOLD, 0.6)
	fill.shadow_size = 7
	_pity_bar.add_theme_stylebox_override("fill", fill)
	pbox.add_child(_pity_bar)
	_pity_note = AhStyle.text("", 17, Color("b8c4da"), HORIZONTAL_ALIGNMENT_LEFT, true)
	pbox.add_child(_pity_note)
	_spent_label = AhStyle.text("", 18, AhStyle.MUTED)
	column.add_child(_spent_label)
	return column


## The phone: a dark bezel around a purple-to-orange screen.
func _phone() -> Control:
	var bezel := PanelContainer.new()
	bezel.custom_minimum_size = Vector2(440, 860)
	bezel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bezel_style := AhStyle.flat(Color("111111"), AhStyle.RIM, 52, 4)
	bezel_style.shadow_color = Color(AhStyle.blue(), 0.35)
	bezel_style.shadow_size = 34
	bezel_style.set_content_margin_all(18)
	bezel.add_theme_stylebox_override("panel", bezel_style)

	var screen := Control.new()
	bezel.add_child(screen)
	screen.add_child(_screen_backdrop())
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 26
	box.offset_right = -26
	box.offset_top = 32
	box.offset_bottom = -26
	box.add_theme_constant_override("separation", 18)
	screen.add_child(box)

	var logo := AhStyle.slab("FORTUNE TAP", 42, Color("fff3a8"))
	logo.add_theme_color_override("font_shadow_color", Color("a8341a"))
	logo.add_theme_constant_override("shadow_offset_y", 4)
	logo.add_theme_constant_override("outline_size", 0)
	box.add_child(logo)

	var limited_holder := PanelContainer.new()
	limited_holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var limited_box := AhStyle.flat(Color("ff2d55"), Color(0, 0, 0, 0), 8)
	limited_box.content_margin_left = 16
	limited_box.content_margin_right = 16
	limited_box.content_margin_top = 6
	limited_box.content_margin_bottom = 6
	limited_holder.add_theme_stylebox_override("panel", limited_box)
	limited_holder.add_child(AhStyle.text("LIMITED TIME!! 3 HOURS LEFT", 18, Color.WHITE))
	box.add_child(limited_holder)
	var blink := create_tween().set_loops()
	blink.tween_property(limited_holder, "modulate:a", 0.35, 0.45)
	blink.tween_property(limited_holder, "modulate:a", 1.0, 0.45)

	_prize_card = PanelContainer.new()
	_prize_card.custom_minimum_size = Vector2(280, 300)
	_prize_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_prize_card)
	var card_box := VBoxContainer.new()
	card_box.alignment = BoxContainer.ALIGNMENT_CENTER
	card_box.add_theme_constant_override("separation", 14)
	_prize_card.add_child(card_box)
	_tier = AhStyle.text("", 18, READY_EDGE, HORIZONTAL_ALIGNMENT_CENTER)
	card_box.add_child(_tier)
	_prize = AhStyle.slab("", 30)
	_prize.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_box.add_child(_prize)
	_tease = AhStyle.text("", 16, Color("ffe3f0"), HORIZONTAL_ALIGNMENT_CENTER, true)
	card_box.add_child(_tease)

	box.add_child(AhStyle.text("So close! Just one more pull!", 17, Color("ffe3f0"), HORIZONTAL_ALIGNMENT_CENTER))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	_pull = Button.new()
	_pull.custom_minimum_size = Vector2(0, 80)
	var hot := AhStyle.flat(Color("fbc040"), Color(0, 0, 0, 0), 20)
	hot.border_width_bottom = 6
	hot.border_color = Color("a8591a")
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var look := hot.duplicate() as StyleBoxFlat
		if state == "hover":
			look.bg_color = Color("ffd35a")
		elif state == "disabled":
			look.bg_color = Color("8a6a30")
		_pull.add_theme_stylebox_override(state, look)
	_pull.add_theme_font_size_override("font_size", 26)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		_pull.add_theme_color_override(key, Color("5a1a00"))
	_pull.add_theme_constant_override("outline_size", 0)
	_pull.pressed.connect(_on_pull)
	box.add_child(_pull)
	box.add_child(AhStyle.text("Spend 300 coins today: earn a FREE badge!", 14, Color("ffd0e2"),
		HORIZONTAL_ALIGNMENT_CENTER))
	return bezel


func _screen_backdrop() -> Control:
	var back := AhStyle.gradient_rect(Color("3b0a5c"), Color("8a1a6b"), Color("f2753a"), 38.0)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return back


func _history() -> Control:
	var column := _column(380)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	var head := AhStyle.eyebrow("Your pulls", AhStyle.ICE, 16, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	column.add_child(head)
	_log = VBoxContainer.new()
	_log.add_theme_constant_override("separation", 14)
	column.add_child(_log)
	_empty = AhStyle.text("Nothing yet. The banner is watching you.", 18, AhStyle.MUTED,
		HORIZONTAL_ALIGNMENT_LEFT, true)
	column.add_child(_empty)
	var down := Button.new()
	down.text = "PUT THE PHONE DOWN"
	down.custom_minimum_size = Vector2(0, 56)
	AhStyle.style_pill_button(down, AhStyle.GOLD, true, 20)
	down.pressed.connect(_finish)
	column.add_child(down)
	return column


func _prize_style(edge: Color, fill: Color) -> StyleBoxFlat:
	var look := AhStyle.glass(edge, 24, 0.7, fill)
	look.set_border_width_all(4)
	look.shadow_size = 26
	look.set_content_margin_all(20)
	return look


func _on_pull() -> void:
	var result := AfterHours.pull(Db.content, Game.run, _rng)
	if result.is_empty():
		return
	_spent += AfterHours.pull_cost(Game.run)
	_results.append(result)
	if result.has("relic"):
		_relic = StringName(str(result.relic))
	var tier := str(result.tier)
	_show_prize(tier.to_upper(), str(result.line), TEASE[tier], TIER_COLOUR[tier], TIER_FILL[tier])
	_tier.pivot_offset = _tier.size * 0.5
	_prize.pivot_offset = _prize.size * 0.5
	_prize.scale = Vector2(1.25, 1.25)
	create_tween().tween_property(_prize, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK)
	Audio.play_sfx(&"ui_press")
	var entry := PanelContainer.new()
	var look := AhStyle.flat(AhStyle.NAVY, TIER_COLOUR[tier], 12, 0)
	look.border_width_left = 5
	look.content_margin_left = 18
	look.content_margin_right = 18
	look.content_margin_top = 14
	look.content_margin_bottom = 14
	entry.add_theme_stylebox_override("panel", look)
	entry.add_child(AhStyle.text("%s: %s" % [tier.capitalize(), result.line], 19, Color.WHITE,
		HORIZONTAL_ALIGNMENT_LEFT, true))
	_log.add_child(entry)
	_log.move_child(entry, 0)
	while _log.get_child_count() > 5:
		_log.get_child(_log.get_child_count() - 1).free()
	_refresh()


func _show_prize(tier: String, line: String, tease: String, edge: Color, fill: Color) -> void:
	_tier.text = tier
	_tier.add_theme_color_override("font_color", edge)
	_prize.text = line
	_tease.text = tease
	_prize_card.add_theme_stylebox_override("panel", _prize_style(edge, fill))


func _refresh() -> void:
	var left := AfterHours.pulls_to_pity(Game.run)
	_pity.text = "%d / %d" % [Game.run.gacha_pity, AfterHours.PITY_PULLS]
	_pity_note.text = "%s Carries over for the whole run." % \
		("Next pull is a guaranteed relic." if left <= 1 else "Relic guaranteed in %d pulls." % left)
	_pity_bar.value = Game.run.gacha_pity
	_spent_label.text = "Tonight: %d coins spent on Fortune Tap." % _spent
	if _results.is_empty():
		_show_prize("READY", "Tap to pull", "Today's luck: VERY HIGH", READY_EDGE, TIER_FILL["ready"])
	_empty.visible = _results.is_empty()
	_pull.text = "PULL ×1 · %d COINS" % AfterHours.pull_cost(Game.run)
	_pull.disabled = not AfterHours.can_pull(Game.run)


func _finish() -> void:
	var lines: Array = []
	for result: Dictionary in _results:
		if str(result.tier) != "legendary":
			lines.append(str(result.line))
	if _spent > 0:
		lines.append("%d coins spent on Fortune Tap." % _spent)
	finished.emit(lines, _relic)
