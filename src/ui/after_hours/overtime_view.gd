class_name OvertimeView
extends VBoxContainer
## After Hours: Overtime (build 1.35, restyled 1.36 to the designer's mock). A
## paper time card from 6 PM to 11 PM, a Shift Report drawn each hour, and the
## night's tally with two buttons: work another hour or clock out. The rules are
## `AfterHours.Overtime`.

signal finished(lines: Array, relic_id: StringName)

const TIMES := ["6 PM", "7 PM", "8 PM", "9 PM", "10 PM", "11 PM"]
const CARD_LOOK := {
	AfterHours.Card.NONE: ["Face down", "Work an hour to draw.", "36507a", "101826"],
	AfterHours.Card.PRODUCTIVE: ["Productive hour", "You get paid. Nobody says thank you.", "4ee6d0", "102a2a"],
	AfterHours.Card.SPILL: ["Coffee spill", "Still paid. Lose {hp} health.", "f5c542", "2a2410"],
	AfterHours.Card.BOSS: ["The boss noticed", "Lose half of tonight's pay. The shift ends.", "ff5d8f", "2a1018"],
}

var _shift: AfterHours.Overtime
var _rng: RandomNumberGenerator
var _slots: Array[Label] = []
var _card: PanelContainer
var _card_title: Label
var _card_text: Label
var _productive: Label
var _spill: Label
var _boss: Label
var _pay: Label
var _hp: Label
var _pips: Array[Panel] = []
var _work: Button
var _leave: Button
var _result: Label


func start(rng: RandomNumberGenerator) -> void:
	_rng = rng
	_shift = AfterHours.Overtime.new(Game.run.encounter_number())
	add_theme_constant_override("separation", 8)

	add_child(AhStyle.eyebrow("After Hours"))
	var title := AhStyle.heading("Overtime", 92)
	add_child(title)
	add_child(AhStyle.text("Every hour pays %d coins and adds 1 Burnout. Draw a Shift Report before each hour."
		% _shift.hourly_pay(), 21, Color("b8c4da"), HORIZONTAL_ALIGNMENT_CENTER))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 16)
	add_child(gap)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 70)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(row)
	row.add_child(_time_card())
	row.add_child(_report())
	row.add_child(_tally())
	_refresh()
	if OS.get_environment("CB_DEBUG_AUTOSPIN") != "":
		for i in 3:
			_on_work()


## The mock's paper time card, a little crooked, with dashed slots.
func _time_card() -> Control:
	var paper := PanelContainer.new()
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(450, 560)
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var look := AhStyle.flat(AhStyle.PAPER, Color(0, 0, 0, 0), 18)
	look.shadow_color = Color(0, 0, 0, 0.6)
	look.shadow_size = 22
	look.set_content_margin_all(26)
	paper.add_theme_stylebox_override("panel", look)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	paper.add_child(box)
	AhStyle.tilt(paper, -2.0)
	box.add_child(AhStyle.ink(AhStyle.slab("TIME CARD", 28, AhStyle.INK, HORIZONTAL_ALIGNMENT_LEFT), AhStyle.INK))
	box.add_child(AhStyle.ink(AhStyle.text("EMPLOYEE: ACE · DEPT: UNKNOWN", 15, Color("6b6458")), Color("6b6458")))
	for time: String in TIMES:
		var slot := AhSlot.new()
		var line := HBoxContainer.new()
		slot.add_child(line)
		var at := AhStyle.ink(AhStyle.text(time, 20, AhStyle.INK), AhStyle.INK)
		at.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(at)
		var mark := AhStyle.slab("", 18, Color("1f7a6d"), HORIZONTAL_ALIGNMENT_RIGHT)
		AhStyle.ink(mark, Color("1f7a6d"))
		line.add_child(mark)
		_slots.append(mark)
		box.add_child(slot)
	return holder


func _report() -> Control:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 22)
	column.custom_minimum_size = Vector2(520, 0)
	column.add_child(AhStyle.eyebrow("Shift Report", AhStyle.ICE, 16, 4))
	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(300, 400)
	_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_card)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	_card.add_child(box)
	_card_title = AhStyle.slab("", 32)
	_card_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_card_title)
	_card_text = AhStyle.text("", 19, Color("d5ddec"), HORIZONTAL_ALIGNMENT_CENTER, true)
	box.add_child(_card_text)
	var chips := HBoxContainer.new()
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_theme_constant_override("separation", 14)
	column.add_child(chips)
	_productive = _add_chip(chips, AhStyle.TEAL)
	_spill = _add_chip(chips, AhStyle.GOLD)
	_boss = _add_chip(chips, AhStyle.PINK)
	return column


func _add_chip(parent: Control, colour: Color) -> Label:
	var holder := AhStyle.chip("", colour)
	parent.add_child(holder)
	return holder.get_child(0) as Label


func _tally() -> Control:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 22)
	column.custom_minimum_size = Vector2(470, 0)

	var panel := AhStyle.panel(AhStyle.blue())
	column.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	_pay = _stat(box, "Tonight's pay", AhStyle.GOLD)
	_hp = _stat(box, "Health lost", AhStyle.PINK_SOFT)
	var burn := HBoxContainer.new()
	burn.add_child(_dim_label("Burnout"))
	burn.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pips := HBoxContainer.new()
	pips.add_theme_constant_override("separation", 8)
	burn.add_child(pips)
	for i in 3:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(30, 30)
		pips.add_child(pip)
		_pips.append(pip)
	box.add_child(burn)
	box.add_child(AhStyle.text("Burnout becomes Weak at the start of your next fight (max 3).", 16,
		AhStyle.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	_work = Button.new()
	_work.text = "WORK ANOTHER HOUR"
	_work.custom_minimum_size = Vector2(0, 76)
	AhStyle.style_pill_button(_work, AhStyle.blue(), false, 22)
	_work.pressed.connect(_on_work)
	column.add_child(_work)
	_leave = Button.new()
	_leave.custom_minimum_size = Vector2(0, 66)
	AhStyle.style_pill_button(_leave, AhStyle.GOLD, true, 20)
	_leave.pressed.connect(_finish)
	column.add_child(_leave)
	_result = AhStyle.text("", 20, AhStyle.TEAL, HORIZONTAL_ALIGNMENT_CENTER, true)
	_result.custom_minimum_size = Vector2(0, 60)
	column.add_child(_result)
	return column


func _dim_label(content: String) -> Label:
	return AhStyle.text(content, 22, Color("b8c4da"))


func _stat(box: VBoxContainer, caption: String, colour: Color) -> Label:
	var line := HBoxContainer.new()
	var name_label := _dim_label(caption)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name_label)
	var value := AhStyle.slab("", 22, colour, HORIZONTAL_ALIGNMENT_RIGHT)
	line.add_child(value)
	box.add_child(line)
	return value


func _on_work() -> void:
	if not _shift.can_work():
		return
	_shift.work(_rng)
	var pop := create_tween()
	_card_title.pivot_offset = _card_title.size * 0.5
	_card_title.scale = Vector2(1.2, 1.2)
	pop.tween_property(_card_title, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	Audio.play_sfx(&"ui_press")
	_refresh()


func _refresh() -> void:
	var look: Array = CARD_LOOK[_shift.last]
	var edge := Color(str(look[2]))
	var style := AhStyle.glass(edge, 18, 0.55, Color(str(look[3])))
	style.set_border_width_all(3)
	style.shadow_size = 24
	_card.add_theme_stylebox_override("panel", style)
	_card_title.text = look[0]
	_card_text.text = str(look[1]).format({"hp": _shift.spill_hp()})
	_productive.text = "Productive ×%d" % AfterHours.PRODUCTIVE_CARDS
	_spill.text = "Coffee spill ×%d" % AfterHours.SPILL_CARDS
	_boss.text = "Boss noticed ×%d" % _shift.boss_cards()
	for index in _slots.size():
		var mark := ""
		var colour := Color("1f7a6d")
		if index < _shift.hours:
			mark = "+%d" % _shift.hourly_pay()
		elif index == _shift.hours and _shift.caught:
			mark = "CAUGHT"
			colour = Color("c0204f")
		_slots[index].text = mark
		_slots[index].add_theme_color_override("font_color", colour)
	_pay.text = "%d coins" % _shift.pay
	_hp.text = "-%d" % _shift.hp_lost if _shift.hp_lost > 0 else "0"
	for i in _pips.size():
		_pips[i].add_theme_stylebox_override("panel", AhStyle.flat(
			AhStyle.PINK if i < _shift.burnout() else Color(0, 0, 0, 0), AhStyle.PINK, 15, 2))
	_work.disabled = not _shift.can_work()
	_leave.text = "CLOCK OUT WITH %d COINS" % _shift.pay if _shift.hours > 0 or _shift.caught \
		else "GO HOME"
	if _shift.caught:
		_result.text = "The boss noticed. You keep %d coins and slink home." % _shift.pay
		_result.add_theme_color_override("font_color", AhStyle.PINK_SOFT)
	elif _shift.hours >= AfterHours.OVERTIME_HOURS:
		_result.text = "Midnight. Security walks you out with %d coins." % _shift.pay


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


## A dashed-outline slot on the time card.
class AhSlot:
	extends MarginContainer

	func _init() -> void:
		custom_minimum_size = Vector2(0, 62)
		add_theme_constant_override("margin_left", 16)
		add_theme_constant_override("margin_right", 16)
		add_theme_constant_override("margin_top", 6)
		add_theme_constant_override("margin_bottom", 6)

	func _draw() -> void:
		var colour := Color("b5ad9b")
		var r := Rect2(Vector2(1, 1), size - Vector2(2, 2))
		var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for i in 4:
			draw_dashed_line(corners[i], corners[(i + 1) % 4], colour, 2.0, 7.0)
