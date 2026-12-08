class_name PlaytestLabView
extends VBoxContainer
## After Hours: the Playtest Lab (build 1.35, the approved mock). Fortune Tap,
## the company's hit gacha: the drop rates, the pity meter that lasts the whole
## run, the phone with its desperate copy, and the pulls so far. The rules are
## `AfterHours.pull`.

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

var _rng: RandomNumberGenerator
var _pity: Label
var _pity_bar: ProgressBar
var _tier: Label
var _prize: Label
var _tease: Label
var _log: VBoxContainer
var _pull: Button
var _results: Array = []
var _relic: StringName = &""
var _spent := 0


func start(rng: RandomNumberGenerator) -> void:
	_rng = rng
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 18)

	var intro := Label.new()
	intro.text = "A row of dead-eyed testers taps the same phone game. Yours is free to pick up. The pulls are not."
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(900, 0)
	intro.add_theme_font_size_override("font_size", 22)
	add_child(intro)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	add_child(row)
	row.add_child(_rates())
	row.add_child(_phone())
	row.add_child(_history())

	var leave := Button.new()
	leave.text = "Put The Phone Down"
	leave.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	leave.pressed.connect(_finish)
	add_child(leave)
	_refresh()
	if OS.get_environment("CB_DEBUG_AUTOSPIN") != "":
		_on_pull()


func _panel(width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 360)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	return box


func _heading(box: VBoxContainer, text: String) -> void:
	var head := Label.new()
	head.text = text
	head.theme_type_variation = &"SubtitleLabel"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)


func _rates() -> Control:
	var box := _panel(330)
	_heading(box, "DROP RATES")
	for line: Array in [["Common: a random sticker", "70%"], ["Rare: upgrade an ability", "25%"],
			["Legendary: a relic", "5%"]]:
		var entry := HBoxContainer.new()
		var what := Label.new()
		what.text = line[0]
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		what.add_theme_font_size_override("font_size", 18)
		entry.add_child(what)
		var odds := Label.new()
		odds.text = line[1]
		entry.add_child(odds)
		box.add_child(entry)
	_pity = Label.new()
	_pity.add_theme_font_size_override("font_size", 18)
	_pity.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_pity)
	_pity_bar = ProgressBar.new()
	_pity_bar.max_value = AfterHours.PITY_PULLS
	_pity_bar.show_percentage = false
	_pity_bar.custom_minimum_size = Vector2(0, 14)
	box.add_child(_pity_bar)
	return box.get_parent()


func _phone() -> Control:
	var box := _panel(340)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_heading(box, "FORTUNE TAP")
	var limited := Label.new()
	limited.text = "LIMITED TIME!! 3 HOURS LEFT"
	limited.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	limited.add_theme_font_size_override("font_size", 16)
	limited.add_theme_color_override("font_color", Color("ff8fd0"))
	box.add_child(limited)
	var blink := create_tween().set_loops()
	blink.tween_property(limited, "modulate:a", 0.25, 0.45)
	blink.tween_property(limited, "modulate:a", 1.0, 0.45)
	_tier = Label.new()
	_tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tier.add_theme_font_size_override("font_size", 34)
	box.add_child(_tier)
	_prize = Label.new()
	_prize.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prize.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prize.add_theme_font_size_override("font_size", 24)
	box.add_child(_prize)
	_tease = Label.new()
	_tease.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tease.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tease.add_theme_color_override("font_color", NeonPalette.current().dim)
	box.add_child(_tease)
	_pull = Button.new()
	_pull.theme_type_variation = &"PrimaryButton"
	_pull.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_pull.pressed.connect(_on_pull)
	box.add_child(_pull)
	return box.get_parent()


func _history() -> Control:
	var box := _panel(330)
	_heading(box, "YOUR PULLS")
	_log = VBoxContainer.new()
	box.add_child(_log)
	return box.get_parent()


func _on_pull() -> void:
	var result := AfterHours.pull(Db.content, Game.run, _rng)
	if result.is_empty():
		return
	_spent += AfterHours.pull_cost(Game.run)
	_results.append(result)
	if result.has("relic"):
		_relic = StringName(str(result.relic))
	var tier := str(result.tier)
	_tier.text = tier.to_upper()
	_tier.add_theme_color_override("font_color", TIER_COLOUR[tier])
	_prize.text = str(result.line)
	_tease.text = TEASE[tier]
	_tier.pivot_offset = _tier.size * 0.5
	_tier.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_tier, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK)
	Audio.play_sfx(&"ui_press")
	var entry := Label.new()
	entry.text = "%s: %s" % [tier.capitalize(), result.line]
	entry.add_theme_color_override("font_color", TIER_COLOUR[tier])
	_log.add_child(entry)
	_log.move_child(entry, 0)
	while _log.get_child_count() > 6:
		_log.get_child(_log.get_child_count() - 1).free()
	_refresh()


func _refresh() -> void:
	var left := AfterHours.pulls_to_pity(Game.run)
	_pity.text = "PITY %d / %d. %s Carries over for the whole run." % [Game.run.gacha_pity,
		AfterHours.PITY_PULLS,
		"Next pull is a guaranteed relic." if left <= 1 else "Relic guaranteed in %d pulls." % left]
	_pity_bar.value = Game.run.gacha_pity
	if _results.is_empty():
		_tier.text = "READY"
		_prize.text = "Tap to pull"
		_tease.text = "Today's luck: VERY HIGH"
	_pull.text = "Pull x1 · %d Coins" % AfterHours.pull_cost(Game.run)
	_pull.disabled = not AfterHours.can_pull(Game.run)


func _finish() -> void:
	var lines: Array = []
	for result: Dictionary in _results:
		if str(result.tier) != "legendary":
			lines.append(str(result.line))
	if _spent > 0:
		lines.append("%d coins spent on Fortune Tap." % _spent)
	finished.emit(lines, _relic)
