class_name OvertimeView
extends VBoxContainer
## After Hours: Overtime (build 1.35, the approved mock). A time card from 6 PM
## to 11 PM, a Shift Report drawn each hour, and two buttons: work another hour
## or clock out. The rules are `AfterHours.Overtime`.

signal finished(lines: Array, relic_id: StringName)

const TIMES := ["6 PM", "7 PM", "8 PM", "9 PM", "10 PM", "11 PM"]
const CARD_LOOK := {
	AfterHours.Card.NONE: ["Face down", "Work an hour to draw."],
	AfterHours.Card.PRODUCTIVE: ["Productive hour", "You get paid. Nobody says thank you."],
	AfterHours.Card.SPILL: ["Coffee spill", "Still paid. Lose {hp} health."],
	AfterHours.Card.BOSS: ["The boss noticed", "Lose half of tonight's pay. The shift ends."],
}

var _shift: AfterHours.Overtime
var _rng: RandomNumberGenerator
var _slots: Array[Label] = []
var _card_title: Label
var _card_text: Label
var _odds: Label
var _pay: Label
var _work: Button
var _leave: Button


func start(rng: RandomNumberGenerator) -> void:
	_rng = rng
	_shift = AfterHours.Overtime.new(Game.run.encounter_number())
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 18)

	var intro := Label.new()
	intro.text = "Every hour pays %d coins and adds 1 Burnout. Draw a Shift Report before each hour." \
		% _shift.hourly_pay()
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro.add_theme_font_size_override("font_size", 22)
	add_child(intro)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	add_child(row)
	row.add_child(_time_card())
	row.add_child(_report())

	_pay = Label.new()
	_pay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pay.add_theme_font_size_override("font_size", 24)
	_pay.add_theme_color_override("font_color", NeonPalette.current().money)
	add_child(_pay)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	add_child(buttons)
	_work = Button.new()
	_work.text = "Work Another Hour"
	_work.theme_type_variation = &"PrimaryButton"
	_work.pressed.connect(_on_work)
	buttons.add_child(_work)
	_leave = Button.new()
	_leave.pressed.connect(_finish)
	buttons.add_child(_leave)
	_refresh()
	if OS.get_environment("CB_DEBUG_AUTOSPIN") != "":
		for i in 3:
			_on_work()


func _time_card() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var head := Label.new()
	head.text = "TIME CARD"
	head.theme_type_variation = &"SubtitleLabel"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var who := Label.new()
	who.text = "EMPLOYEE: ACE · DEPT: UNKNOWN"
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	who.add_theme_font_size_override("font_size", 14)
	who.add_theme_color_override("font_color", NeonPalette.current().dim)
	box.add_child(who)
	for time: String in TIMES:
		var line := HBoxContainer.new()
		var at := Label.new()
		at.text = time
		at.custom_minimum_size = Vector2(90, 0)
		line.add_child(at)
		var mark := Label.new()
		mark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(mark)
		_slots.append(mark)
		box.add_child(line)
	return panel


func _report() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 300)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var head := Label.new()
	head.text = "SHIFT REPORT"
	head.theme_type_variation = &"SubtitleLabel"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	_card_title = Label.new()
	_card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_title.add_theme_font_size_override("font_size", 32)
	box.add_child(_card_title)
	_card_text = Label.new()
	_card_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_text.custom_minimum_size = Vector2(320, 0)
	box.add_child(_card_text)
	_odds = Label.new()
	_odds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_odds.add_theme_font_size_override("font_size", 16)
	_odds.add_theme_color_override("font_color", NeonPalette.current().dim)
	box.add_child(_odds)
	return panel


func _on_work() -> void:
	if not _shift.can_work():
		return
	var card := _shift.work(_rng)
	var colour: Color = {AfterHours.Card.PRODUCTIVE: Color("4ee6d0"), AfterHours.Card.SPILL: Color("f5c542"),
		AfterHours.Card.BOSS: Color("ff5d8f")}.get(card, Color.WHITE)
	_card_title.add_theme_color_override("font_color", colour)
	var pop := create_tween()
	_card_title.pivot_offset = _card_title.size * 0.5
	_card_title.scale = Vector2(1.2, 1.2)
	pop.tween_property(_card_title, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	Audio.play_sfx(&"ui_press")
	_refresh()
	if _shift.done:
		_work.disabled = true


func _refresh() -> void:
	var look: Array = CARD_LOOK[_shift.last]
	_card_title.text = look[0]
	_card_text.text = str(look[1]).format({"hp": _shift.spill_hp()})
	_odds.text = "Productive x%d   Coffee spill x%d   Boss noticed x%d" \
		% [AfterHours.PRODUCTIVE_CARDS, AfterHours.SPILL_CARDS, _shift.boss_cards()]
	for index in _slots.size():
		var mark := ""
		if index < _shift.hours:
			mark = "+%d" % _shift.hourly_pay()
		elif index == _shift.hours and _shift.caught:
			mark = "CAUGHT"
		_slots[index].text = mark
	_pay.text = "Tonight's pay %d coins   Health lost %d   Burnout %d (Weak next fight)" \
		% [_shift.pay, _shift.hp_lost, _shift.burnout()]
	_work.disabled = not _shift.can_work()
	_leave.text = "Clock Out With %d Coins" % _shift.pay if _shift.hours > 0 or _shift.caught \
		else "Go Home"


func _finish() -> void:
	_work.disabled = true
	_leave.disabled = true
	_shift.clock_out(Game.run)
	var lines: Array = []
	if _shift.caught:
		lines.append("The boss noticed. You keep %d coins and slink home." % _shift.pay)
	elif _shift.hours >= AfterHours.OVERTIME_HOURS:
		lines.append("Midnight. Security walks you out with %d coins." % _shift.pay)
	elif _shift.hours > 0:
		lines.append("You clock out with %d coins." % _shift.pay)
	if _shift.hp_lost > 0:
		lines.append("-%d health" % _shift.hp_lost)
	if _shift.burnout() > 0:
		lines.append("Burnout: Weak %d at the start of your next fight" % _shift.burnout())
	finished.emit(lines, &"")
