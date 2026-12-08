extends ScreenBase
## After Hours (Act II's Casino, build 1.35, from the approved mock): "Everyone
## else went home. Pick one way to spend the night." A hub of three doors, then
## the game the player picked, then what the night came to.
##
## The rules are `AfterHours` (src/core/run/after_hours.gd); the views in
## src/ui/after_hours/ only draw them.

const GAMES := [
	{
		"id": &"overtime", "title": "Overtime",
		"rules": "Clock in for one more hour. Each hour pays, each hour wears you down. Clock out before the boss notices.",
		"line": "{pay} coins per hour",
		"cost": "Costs: health, Weak next fight",
		"tag": "Clock In",
	},
	{
		"id": &"lab", "title": "The Playtest Lab",
		"rules": "Test the company's hit gacha, Fortune Tap. Pay for pulls. It remembers how much you have spent.",
		"line": "{pull} coins per pull",
		"cost": "Pity: a relic by pull 10, all run",
		"tag": "Start Test",
	},
	{
		"id": &"review", "title": "Self-Assessment",
		"rules": "HR wants a goal for your next fight. Meet it for a raise. Miss it and it goes on your record.",
		"line": "Raise: a relic or {raise} coins",
		"cost": "Write-Up: lose {write} coins, -1 Strength",
		"tag": "Sit Down",
	},
]

const BACKGROUND := "res://assets/backgrounds/bg_office.png"

var _choice_row: HBoxContainer
var _view: Control = null
var _eyebrow: Label


func _ready() -> void:
	if Game.run == null and get_tree().current_scene == self:
		Game.run = RunState.new()  # standalone debug
		Game.run.act = 2
		for i in 15:
			Game.run.record_visit(&"combat")
		Game.run.coins = 300
		Game.run.acquire_ability(&"card_sling")
		Game.rng = GameRng.new(randi())
	var background := BACKGROUND if ResourceLoader.exists(BACKGROUND) \
		else "res://assets/backgrounds/bg_casino_floor.png"
	build_screen("After Hours", background)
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
	_eyebrow = add_eyebrow("The office never closes")
	var prompt := add_info_label("Everyone else went home. Pick one way to spend the night.", 22)
	_choice_row = HBoxContainer.new()
	_choice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_choice_row.add_theme_constant_override("separation", 34)
	content.add_child(_choice_row)
	for game: Dictionary in GAMES:
		_choice_row.add_child(_door(game))
	add_continue_button("Go Home", Game.encounter_finished)

	# CB_DEBUG_AFTER_HOURS=overtime|lab|review opens one game straight away.
	var forced := OS.get_environment("CB_DEBUG_AFTER_HOURS")
	if forced != "":
		await get_tree().process_frame
		_play(StringName(forced), [prompt])


func _door(game: Dictionary) -> Button:
	var numbers := _numbers()
	var card := Button.new()
	card.custom_minimum_size = Vector2(420, 400)
	card.pressed.connect(_play.bind(game.id, []))
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 26
	box.offset_right = -26
	box.offset_top = 26
	box.offset_bottom = -22
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	var title := Label.new()
	title.text = game.title
	title.theme_type_variation = &"SubtitleLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	box.add_child(title)

	var rules := Label.new()
	rules.text = game.rules
	rules.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rules.add_theme_font_size_override("font_size", 20)
	rules.add_theme_color_override("font_color", NeonPalette.current().dim)
	box.add_child(rules)

	var line := Label.new()
	line.text = str(game.line).format(numbers)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_font_size_override("font_size", 22)
	line.add_theme_color_override("font_color", NeonPalette.current().money)
	box.add_child(line)

	var cost := Label.new()
	cost.text = str(game.cost).format(numbers)
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost.add_theme_font_size_override("font_size", 18)
	cost.add_theme_color_override("font_color", NeonPalette.current().dim)
	box.add_child(cost)
	box.add_child(choose_tag(game.tag))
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
	match game_id:
		&"lab":
			set_title("The Playtest Lab")
			_view = PlaytestLabView.new()
		&"review":
			set_title("Self-Assessment")
			_view = SelfAssessmentView.new()
		_:
			set_title("Overtime")
			_view = OvertimeView.new()
	content.add_child(_view)
	_view.finished.connect(_on_finished)
	_view.start(Game.rng.stream(&"rewards"))


## Every game ends the same way: what the night came to, and back to the map.
func _on_finished(lines: Array, relic_id: StringName) -> void:
	if _view != null:
		_view.queue_free()
		_view = null
	Game.commit_encounter()
	if relic_id != &"":
		content.add_child(RewardTiles.relic_tile(relic_id, "A Legendary pull"))
	var text: Array[String] = []
	for line in lines:
		text.append(str(line))
	add_info_label("\n".join(text) if not text.is_empty() else "You go home with nothing.", 28)
	add_continue_button("Continue", Game.encounter_finished)
