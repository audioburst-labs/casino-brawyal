extends ScreenBase
## After Hours (Act II's Casino, build 1.35, restyled 1.36 to the designer's mock):
## "Everyone else went home. Pick one way to spend the night." A hub of three
## doors, then the game the player picked, then what the night came to.
##
## The rules are `AfterHours` (src/core/run/after_hours.gd); the views in
## src/ui/after_hours/ only draw them, in the look `AhStyle` holds.

const GAMES := [
	{
		"id": &"overtime", "title": "Overtime", "icon": &"clock",
		"rules": "Clock in for one more hour. Each hour pays, each hour wears you down. Clock out before the boss notices.",
		"line": "+{pay} coins per hour",
		"cost": "Costs: health, Weak next fight",
		"cost_colour": "pink",
		"tag": "Clock In",
	},
	{
		"id": &"lab", "title": "The Playtest Lab", "icon": &"phone",
		"rules": "Test the company's hit gacha, Fortune Tap. Pay for pulls. It remembers how much you have spent.",
		"line": "{pull} coins per pull",
		"cost": "Pity: a relic by pull 10, all run",
		"cost_colour": "ice",
		"tag": "Start Test",
	},
	{
		"id": &"review", "title": "Self-Assessment", "icon": &"clipboard",
		"rules": "HR wants a goal for your next fight. Meet it for a raise. Miss it and it goes on your record.",
		"line": "Raise: a relic or {raise} coins",
		"cost": "Write-Up: lose {write} coins, -1 Strength",
		"cost_colour": "pink",
		"tag": "Sit Down",
	},
]

const BACKGROUND := "res://assets/backgrounds/bg_office.png"

var _choice_row: HBoxContainer
var _view: Control = null
var _eyebrow: Label
var _deco: AfterHoursDeco


func _ready() -> void:
	if Game.run == null and get_tree().current_scene == self:
		Game.run = RunState.new()  # standalone debug
		Game.run.act = 2
		for i in 15:
			Game.run.record_visit(&"combat")
		Game.run.coins = 300
		Game.run.acquire_ability(&"card_sling")
		Game.rng = GameRng.new(randi())
		Game.apply_act_look()
	var background := BACKGROUND if ResourceLoader.exists(BACKGROUND) \
		else "res://assets/backgrounds/bg_casino_floor.png"
	build_screen("After Hours", background)
	# The mock's doors are 1432 px wide: the usual column is narrower than that.
	var column := content.get_parent() as Control
	column.anchor_left = 0.04
	column.anchor_right = 0.96
	column.add_theme_constant_override("separation", 6)
	_title_label.add_theme_font_size_override("font_size", 112)
	# The after-hours room: a lit tube, a dead one and the wall clock.
	_deco = AfterHoursDeco.new()
	add_child(_deco)
	move_child(_deco, column.get_index())
	_show_choice()


func _numbers() -> Dictionary:
	var ev := Game.run.encounter_number()
	return {
		"pay": AfterHours.PAY_PER_ENCOUNTER * ev,
		"pull": AfterHours.pull_cost(Game.run),
		"raise": AfterHours.RAISE_PER_ENCOUNTER * ev,
		"write": AfterHours.WRITE_UP_PER_ENCOUNTER * ev,
	}


func _show_choice() -> void:
	_eyebrow = AhStyle.eyebrow("The office never closes")
	_title_label.get_parent().add_child(_eyebrow)
	_title_label.get_parent().move_child(_eyebrow, _title_label.get_index())
	var prompt := AhStyle.text("Everyone else went home. Pick one way to spend the night.", 22,
		Color("b8c4da"), HORIZONTAL_ALIGNMENT_CENTER)
	content.add_child(prompt)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	content.add_child(gap)
	_choice_row = HBoxContainer.new()
	_choice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_choice_row.add_theme_constant_override("separation", 56)
	content.add_child(_choice_row)
	for game: Dictionary in GAMES:
		_choice_row.add_child(_door(game))
	var home := Button.new()
	home.text = "Go Home"
	home.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	AhStyle.style_pill_button(home, AhStyle.GOLD, true, 20)
	home.pressed.connect(Game.encounter_finished)
	content.add_child(home)

	# CB_DEBUG_AFTER_HOURS=overtime|lab|review opens one game straight away.
	var forced := OS.get_environment("CB_DEBUG_AFTER_HOURS")
	if forced != "":
		await get_tree().process_frame
		_play(StringName(forced), [prompt])


func _door(game: Dictionary) -> Button:
	var numbers := _numbers()
	var tube: Color = NeonPalette.current().tube
	var card := Button.new()
	card.custom_minimum_size = Vector2(440, 520)
	card.pressed.connect(_play.bind(game.id, []))
	for state in ["normal", "pressed", "focus"]:
		card.add_theme_stylebox_override(state, AhStyle.glass(tube, 22, 0.3))
	card.add_theme_stylebox_override("hover", AhStyle.glass(tube.lerp(Color.WHITE, 0.35), 22, 0.65))
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 32
	box.offset_right = -32
	box.offset_top = 30
	box.offset_bottom = -28
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 14)
	card.add_child(box)

	box.add_child(AhStyle.Icon.new(game.icon, 110))
	box.add_child(AhStyle.slab(game.title, 32))

	var rules := AhStyle.text(game.rules, 20, AhStyle.BODY, HORIZONTAL_ALIGNMENT_CENTER, true)
	rules.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rules.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rules)

	var cost_colour := AhStyle.PINK_SOFT if game.cost_colour == "pink" else AhStyle.ICE
	for pair: Array in [[str(game.line).format(numbers), AhStyle.GOLD],
			[str(game.cost).format(numbers), cost_colour]]:
		var line := AhStyle.text(pair[0], 17, pair[1])
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(line)
	var tag := choose_tag(game.tag)
	tag.add_theme_stylebox_override("normal", AhStyle.pill(tube))
	tag.add_theme_color_override("font_color", Color("06101f"))
	tag.add_theme_constant_override("outline_size", 0)
	box.add_child(tag)
	return card


func _play(game_id: StringName, extras: Array) -> void:
	if _view != null:
		return
	for child in content.get_children():
		# The doors, the prompt and "Go Home" go; each game has its own way out.
		child.queue_free()
	if _eyebrow != null:
		_eyebrow.queue_free()
		_eyebrow = null
	_choice_row = null
	# The games carry their own heading, as in the mock.
	_title_label.visible = false
	match game_id:
		&"lab":
			_view = PlaytestLabView.new()
		&"review":
			_view = SelfAssessmentView.new()
		_:
			_view = OvertimeView.new()
	content.add_child(_view)
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.finished.connect(_on_finished)
	_view.start(Game.rng.stream(&"rewards"))


## Every game ends the same way: what the night came to, and back to the map.
func _on_finished(lines: Array, relic_id: StringName) -> void:
	if _view != null:
		_view.queue_free()
		_view = null
	Game.commit_encounter()
	_title_label.visible = true
	_title_label.text = "Night's Over"
	if relic_id != &"":
		content.add_child(RewardTiles.relic_tile(relic_id, "A Legendary pull"))
	var text: Array[String] = []
	for line in lines:
		text.append(str(line))
	add_info_label("\n".join(text) if not text.is_empty() else "You go home with nothing.", 28)
	var done := add_continue_button("Continue", Game.encounter_finished)
	AhStyle.style_pill_button(done, NeonPalette.current().tube, false, 22)
