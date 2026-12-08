extends GutTest
## The Act II floorplan (build 1.35): every room the floor graph names has a
## place on the painting, and every Act II enemy has its art.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func test_every_stop_of_the_floor_graph_has_its_rooms_on_the_painting() -> void:
	var graph := _db.get_graph(&"act2_floor")
	var slots: Array = graph.slots
	assert_eq(slots.size(), 10)
	for stop in range(1, 11):
		assert_eq(OfficeLayout.slot_count(stop), (slots[stop - 1] as Array).size(),
			"stop %d has as many rooms as the graph" % stop)


func test_each_marker_sits_inside_its_room_and_on_the_stage() -> void:
	var stage := Rect2(Vector2.ZERO, OfficeLayout.STAGE)
	for stop in range(1, 11):
		for slot in OfficeLayout.slot_count(stop):
			var rect := OfficeLayout.room_rect(stop, slot)
			assert_true(stage.encloses(rect), "stop %d room %d on the stage" % [stop, slot])
			assert_true(rect.has_point(OfficeLayout.token_position(stop, slot)),
				"stop %d room %d marker inside its room" % [stop, slot])


func test_top_rooms_are_above_the_corridor_and_bottom_rooms_below() -> void:
	var graph := _db.get_graph(&"act2_floor")
	for stop in range(1, 11):
		var names: Array = graph.slots[stop - 1]
		for slot in names.size():
			match str(names[slot]):
				"top":
					assert_true(OfficeLayout.is_above(stop, slot), "stop %d top" % stop)
				"bottom":
					assert_false(OfficeLayout.is_above(stop, slot), "stop %d bottom" % stop)
					assert_false(OfficeLayout.in_hall(stop, slot))
				"mid":
					assert_true(OfficeLayout.in_hall(stop, slot), "stop %d mid" % stop)


func test_the_columns_run_left_to_right() -> void:
	for stop in range(2, 11):
		assert_gt(OfficeLayout.column_x(stop), OfficeLayout.column_x(stop - 1))


func test_every_act_two_enemy_has_art() -> void:
	var ids: Array = [&"aggressive_workstation", &"scared_employee", &"temp", &"ticket"]
	for lineup: Dictionary in _db.all_lineups(2):
		ids.append_array(lineup.enemies)
	for id in ids:
		var found := false
		for prefix: String in ["enemy", "boss"]:
			if ResourceLoader.exists("res://assets/characters/%s_%s.png" % [prefix, id]):
				found = true
		assert_true(found, "%s has a sprite" % id)
	assert_true(ResourceLoader.exists("res://assets/characters/boss_the_ceo_phase1.png"),
		"the CEO's takeover form")


func test_act_two_passives_explain_themselves() -> void:
	for id: StringName in [&"split", &"work_addiction", &"cursed_slot", &"eager_to_please",
			&"red_tape", &"reliant", &"layoffs", &"scope_creep", &"microtransactions",
			&"delegate", &"shareholder_value"]:
		assert_not_null(_db.get_keyword(id), "%s has keyword text" % id)
