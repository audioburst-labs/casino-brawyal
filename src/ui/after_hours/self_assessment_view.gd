class_name SelfAssessmentView
extends VBoxContainer
## After Hours: Self-Assessment (build 1.35, the approved mock). HR asks for a
## goal for the next fight: three KPIs, pick one, sign. Meeting it pays a Raise
## (a relic or coins, chosen on the reward screen); missing it is a Write-Up.
## The rules are in `AfterHours`.

signal finished(lines: Array, relic_id: StringName)

var _picked := ""
var _cards: Array[Button] = []
var _sign: Button
var _message: Label


func start(_rng: RandomNumberGenerator) -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 18)
	var ev := Game.run.encounter_number()

	var intro := Label.new()
	intro.text = "\"We believe in self-driven growth. So you set the goal. For your NEXT fight.\" She clicks her pen."
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(900, 0)
	intro.add_theme_font_size_override("font_size", 22)
	add_child(intro)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	add_child(row)
	for index in AfterHours.KPIS.size():
		var kpi: Dictionary = AfterHours.KPIS[index]
		var card := Button.new()
		card.toggle_mode = true
		card.custom_minimum_size = Vector2(300, 190)
		card.pressed.connect(_pick.bind(str(kpi.id)))
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 18
		box.offset_right = -18
		box.offset_top = 16
		box.offset_bottom = -16
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(box)
		var number := Label.new()
		number.text = "KPI %d" % (index + 1)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		number.add_theme_color_override("font_color", NeonPalette.current().tube)
		box.add_child(number)
		var title := Label.new()
		title.text = kpi.title
		title.theme_type_variation = &"SubtitleLabel"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_theme_font_size_override("font_size", 26)
		box.add_child(title)
		var note := Label.new()
		note.text = kpi.note
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.add_theme_font_size_override("font_size", 17)
		note.add_theme_color_override("font_color", NeonPalette.current().dim)
		box.add_child(note)
		row.add_child(card)
		_cards.append(card)

	var terms := Label.new()
	terms.text = "MEET IT: A RAISE, a relic or %d coins.      MISS IT: A WRITE-UP, lose %d coins and -1 Strength next fight." \
		% [AfterHours.RAISE_PER_ENCOUNTER * ev, AfterHours.WRITE_UP_PER_ENCOUNTER * ev]
	terms.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	terms.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	terms.custom_minimum_size = Vector2(900, 0)
	terms.add_theme_font_size_override("font_size", 19)
	add_child(terms)

	_message = Label.new()
	_message.text = "Pick one KPI. Skipping is not an option. (It is. Leave by the back.)"
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.add_theme_color_override("font_color", NeonPalette.current().dim)
	add_child(_message)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	add_child(buttons)
	_sign = Button.new()
	_sign.text = "Sign The Review"
	_sign.theme_type_variation = &"PrimaryButton"
	_sign.disabled = true
	_sign.pressed.connect(_on_sign)
	buttons.add_child(_sign)
	var back := Button.new()
	back.text = "Leave By The Back"
	back.pressed.connect(func() -> void: finished.emit([], &""))
	buttons.add_child(back)


func _pick(id: String) -> void:
	_picked = id
	for index in _cards.size():
		_cards[index].button_pressed = str(AfterHours.KPIS[index].id) == id
	_sign.disabled = false
	_message.text = "Ready to sign."


func _on_sign() -> void:
	if _picked == "":
		return
	AfterHours.sign(Game.run, _picked)
	finished.emit(["Signed. \"%s\" goes on your record. HR will be watching." \
		% AfterHours.kpi(_picked).title], &"")
