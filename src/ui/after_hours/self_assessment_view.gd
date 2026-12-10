class_name SelfAssessmentView
extends VBoxContainer
## After Hours: Self-Assessment (build 1.35, restyled 1.36 to the designer's
## mock). HR asks for a goal for the next fight: three KPIs, pick one, sign.
## Meeting it pays a Raise (a relic or coins, chosen on the reward screen);
## missing it is a Write-Up. The rules are in `AfterHours`.

signal finished(lines: Array, relic_id: StringName)

const TRACKER := {
	"fast": "Turn 1 of 4",
	"unhurt": "Health lost: 0 of 9",
	"busy": "Abilities played: 0 / 8",
}

var _picked := ""
var _cards: Array[Button] = []
var _sign: Button
var _message: Label
var _tracker: Label


func start(_rng: RandomNumberGenerator) -> void:
	add_theme_constant_override("separation", 6)
	var ev := Game.run.encounter_number()

	add_child(AhStyle.eyebrow("After Hours"))
	add_child(AhStyle.heading("Self-Assessment", 92))
	var intro := AhStyle.text("\"We believe in self-driven growth. So you set the goal. For your NEXT fight.\" She clicks her pen.",
		21, Color("b8c4da"), HORIZONTAL_ALIGNMENT_CENTER, true)
	intro.custom_minimum_size = Vector2(980, 0)
	intro.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(intro)
	_gap(26)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 40)
	add_child(row)
	for index in AfterHours.KPIS.size():
		var kpi: Dictionary = AfterHours.KPIS[index]
		var card := Button.new()
		card.toggle_mode = true
		card.custom_minimum_size = Vector2(400, 280)
		card.pressed.connect(_pick.bind(str(kpi.id)))
		card.add_theme_stylebox_override("normal", AhStyle.glass(AhStyle.RIM, 20, 0.0))
		card.add_theme_stylebox_override("hover", AhStyle.glass(AhStyle.blue(), 20, 0.3))
		card.add_theme_stylebox_override("pressed", _lit())
		card.add_theme_stylebox_override("hover_pressed", _lit())
		card.add_theme_stylebox_override("focus", AhStyle.glass(AhStyle.blue(), 20, 0.3))
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 28
		box.offset_right = -28
		box.offset_top = 24
		box.offset_bottom = -24
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 16)
		card.add_child(box)
		box.add_child(_passive(AhStyle.eyebrow("KPI %d" % (index + 1), AhStyle.ICE, 15, 4)))
		var title := AhStyle.slab(kpi.title, 34)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.custom_minimum_size = Vector2(0, 92)
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		box.add_child(_passive(title))
		box.add_child(_passive(AhStyle.text(kpi.note, 18, AhStyle.BODY, HORIZONTAL_ALIGNMENT_CENTER, true)))
		row.add_child(card)
		_cards.append(card)
	_gap(30)

	var terms := HBoxContainer.new()
	terms.alignment = BoxContainer.ALIGNMENT_CENTER
	terms.add_theme_constant_override("separation", 40)
	add_child(terms)
	terms.add_child(_term("MEET IT: A RAISE", "Choose a relic or %d coins" % (AfterHours.RAISE_PER_ENCOUNTER * ev),
		AhStyle.GOLD, AhStyle.GOLD))
	terms.add_child(_term("MISS IT: A WRITE-UP", "Lose %d coins, -1 Strength next fight" \
		% (AfterHours.WRITE_UP_PER_ENCOUNTER * ev), AhStyle.PINK, AhStyle.PINK_SOFT))
	_gap(26)

	_sign = Button.new()
	_sign.text = "SIGN THE REVIEW"
	_sign.custom_minimum_size = Vector2(460, 76)
	_sign.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_sign.disabled = true
	AhStyle.style_pill_button(_sign, AhStyle.blue(), false, 22)
	_sign.pressed.connect(_on_sign)
	add_child(_sign)
	_message = AhStyle.text("Pick one KPI. Skipping is not an option. (It is. Leave by the back.)", 19,
		Color("b8c4da"), HORIZONTAL_ALIGNMENT_CENTER)
	add_child(_message)
	var back := Button.new()
	back.text = "LEAVE BY THE BACK"
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	AhStyle.style_pill_button(back, AhStyle.GOLD, true, 18)
	back.pressed.connect(func() -> void: finished.emit([], &""))
	add_child(back)

	# The mock's reminder of what the fight will show once the KPI is signed.
	var tracker_box := VBoxContainer.new()
	tracker_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tracker_box.add_theme_constant_override("separation", 8)
	tracker_box.custom_minimum_size = Vector2(320, 0)
	tracker_box.position = Vector2(-340, -110)
	tracker_box.add_child(AhStyle.text("IN THE NEXT FIGHT", 14, AhStyle.MUTED))
	var tracker_panel := PanelContainer.new()
	var tracker_style := AhStyle.flat(AhStyle.NAVY, AhStyle.blue(), 12, 2)
	tracker_style.set_content_margin_all(12)
	tracker_panel.add_theme_stylebox_override("panel", tracker_style)
	var tracker_row := HBoxContainer.new()
	tracker_row.add_theme_constant_override("separation", 12)
	tracker_row.add_child(AhStyle.Icon.new(&"check", 28))
	_tracker = AhStyle.text("Your KPI shows here", 17, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, true)
	_tracker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tracker_row.add_child(_tracker)
	tracker_panel.add_child(tracker_row)
	tracker_box.add_child(tracker_panel)
	add_child(tracker_box)
	tracker_box.top_level = true
	tracker_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tracker_box.offset_left = -470
	tracker_box.offset_top = -170
	tracker_box.offset_right = -150
	tracker_box.offset_bottom = -60


func _gap(height: float) -> void:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	add_child(gap)


func _passive(control: Control) -> Control:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return control


func _lit() -> StyleBoxFlat:
	var look := AhStyle.glass(ICE_EDGE, 20, 0.6, Color("13284a"))
	look.set_border_width_all(3)
	return look


const ICE_EDGE := Color("9fd0ff")


func _term(caption: String, line: String, edge: Color, caption_colour: Color) -> Control:
	var panel := AhStyle.panel(edge, 18, 0.0)
	panel.custom_minimum_size = Vector2(500, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(AhStyle.text(caption, 16, caption_colour))
	box.add_child(AhStyle.text(line, 22, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, true))
	return panel


func _pick(id: String) -> void:
	_picked = id
	for index in _cards.size():
		_cards[index].button_pressed = str(AfterHours.KPIS[index].id) == id
	_sign.disabled = false
	_message.text = "Ready to sign."
	_tracker.text = "%s · %s" % [AfterHours.kpi(id).title, TRACKER.get(id, "")]


func _on_sign() -> void:
	if _picked == "":
		return
	AfterHours.sign(Game.run, _picked)
	finished.emit(["Signed. \"%s\" goes on your record. HR will be watching." \
		% AfterHours.kpi(_picked).title], &"")
