extends GutTest
## Act II plumbing (build 1.35): the run carries an act, the Encounter Value
## runs on, Act II walks a floor graph, and the shop costs 1.5x.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _act2_run() -> RunState:
	var run := RunState.new()
	run.max_hp = 80
	run.hp = 30
	for index in RunState.ACT_LENGTH:
		run.record_visit(&"boss" if index == 9 else &"combat")
	run.path_id = &"path_1"
	run.act_complete = true
	run.advance_act()
	return run


func test_advancing_the_act_heals_and_keeps_the_encounter_value_running() -> void:
	var run := _act2_run()
	assert_eq(run.act, 2)
	assert_eq(run.hp, 80, "a full heal after the Act I boss")
	assert_eq(run.encounter_number(), 11, "Encounter Value does not reset")
	assert_eq(run.stop(), 1, "but the map counts from the act's first stop")
	assert_eq(run.path_id, &"", "a fresh path for the new act")
	assert_eq(run.past_paths, [&"path_1"] as Array[StringName])
	assert_false(run.act_complete)


func test_the_act_and_rooms_survive_a_save() -> void:
	var run := _act2_run()
	run.record_visit(&"combat", 0)
	run.gacha_pity = 3
	var back := RunState.from_dict(run.to_dict())
	assert_eq(back.act, 2)
	assert_eq(back.rooms[-1], 0)
	assert_eq(back.gacha_pity, 3)
	assert_eq(back.past_paths, [&"path_1"] as Array[StringName])


func test_an_old_save_loads_as_act_one() -> void:
	var data := RunState.new().to_dict()
	data.erase("act")
	assert_eq(RunState.from_dict(data).act, 1)


func test_each_act_has_its_own_six_paths() -> void:
	assert_eq(_db.all_paths().size(), 6)
	assert_eq(_db.all_paths(2).size(), 6)
	for path: Dictionary in _db.all_paths(2):
		var steps: Array = path.encounters
		assert_eq(steps[0], [&"combat"], "%s opens with a fight" % path.id)
		assert_eq(steps[4], [&"mid_boss"], "%s: the Floor Manager at #5" % path.id)
		assert_eq(steps[8], [&"shop", &"rest"], "%s: Shop and Rest at #9" % path.id)
		assert_eq(steps[9], [&"boss"], "%s: the CEO at #10" % path.id)
		for stop in steps.size():
			var types: Array = steps[stop]
			for type: StringName in types:
				assert_eq(types.count(type), 1, "%s #%d repeats %s" % [path.id, stop + 1, type])


func test_every_act_two_elite_sits_beside_a_plain_fight() -> void:
	for path: Dictionary in _db.all_paths(2):
		for types: Array in path.encounters:
			if types.has(&"elite"):
				assert_true(types.has(&"combat"), "%s: %s" % [path.id, types])


func test_the_floor_corridors_decide_the_next_rooms() -> void:
	var run := _act2_run()
	var rng := RandomNumberGenerator.new()
	run.path_id = &"act2_path_1"
	assert_eq(MapGenerator.next_options(_db, run, rng).size(), 1, "one room at #1")
	run.record_visit(&"combat", 0)
	assert_eq(MapGenerator.next_options(_db, run, rng).size(), 2)
	run.record_visit(&"combat", 0)
	run.record_visit(&"combat", 1)               # #3 bottom
	var options := MapGenerator.next_options(_db, run, rng)
	assert_eq(options.size(), 1, "#3 bottom only reaches #4 bottom")
	assert_eq(int(options[0].slot), 1)
	assert_eq(options[0].type, &"combat")


func test_the_middle_room_at_six_opens_both_rooms_at_seven() -> void:
	var run := _act2_run()
	var rng := RandomNumberGenerator.new()
	run.path_id = &"act2_path_1"
	for slot: int in [0, 0, 0, 1, 0]:
		run.record_visit(&"combat", slot)
	run.record_visit(&"combat", 1)               # #6 middle
	assert_eq(MapGenerator.next_options(_db, run, rng).size(), 2)


func test_a_room_is_read_from_its_type_when_the_slot_was_not_recorded() -> void:
	var run := _act2_run()
	run.path_id = &"act2_path_1"
	run.record_visit(&"combat")
	run.record_visit(&"shop")                     # #2 bottom on path 1
	var path := MapGenerator.path_by_id(_db, &"act2_path_1")
	assert_eq(MapGenerator.room_taken(path, run, 2), 1)


func test_act_two_draws_an_act_two_path() -> void:
	var run := _act2_run()
	MapGenerator.next_options(_db, run, RandomNumberGenerator.new())
	assert_true(String(run.path_id).begins_with("act2_"), String(run.path_id))


func test_path_cooldown_is_kept_per_act() -> void:
	var recent := PathPicker.remember([], &"path_1")
	recent = PathPicker.remember(recent, &"path_2")
	recent = PathPicker.remember(recent, &"act2_path_3")
	recent = PathPicker.remember(recent, &"act2_path_4")
	assert_true(recent.has("path_1") and recent.has("path_2"),
		"Act II picks do not push Act I out: %s" % [recent])
	recent = PathPicker.remember(recent, &"act2_path_5")
	assert_false(recent.has("act2_path_3"))
	assert_eq(recent.size(), 4)


func test_the_act_two_shop_costs_half_as_much_again() -> void:
	var run := _act2_run()
	assert_eq(int(ShopStock.reel_offer(run).price), 225, "150 x 1.5")
	var stock := ShopStock.generate(_db, run, RandomNumberGenerator.new())
	for offer: Dictionary in stock.abilities:
		assert_between(int(offer.price), 60, 90)


func test_the_act_one_boss_pays_coins_now() -> void:
	for lineup: Dictionary in _db.all_lineups():
		if int(lineup.stage) == ContentDB.BOSS_STAGE:
			assert_eq([lineup.gold_min, lineup.gold_max], [135, 165])

