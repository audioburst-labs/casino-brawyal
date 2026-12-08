extends GutTest
## Act II stories (build 1.35): Time Out and the eight approved office stories,
## the run-level ops they brought, the picks, and the charged Energy Drink.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _act2_run(stop := 3) -> RunState:
	var run := RunState.new()
	run.max_hp = 80
	run.hp = 40
	run.coins = 500
	for index in RunState.ACT_LENGTH:
		run.record_visit(&"boss" if index == 9 else &"combat")
	run.act_complete = true
	run.advance_act()
	for index in stop - 1:
		run.record_visit(&"combat", 0)
	for id: StringName in [&"card_sling", &"double_down", &"color_up"]:
		if _db.get_ability(id) != null and not run.ability_ids.has(id):
			run.acquire_ability(id)
	return run


func _rng(seed_value := 7) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func test_act_two_has_its_own_nine_stories_and_act_one_keeps_its_five() -> void:
	var act2 := _db.all_story_event_ids(2)
	assert_eq(act2.size(), 9)
	for id: StringName in [&"time_out", &"the_shredder", &"reply_all", &"suggestion_box",
			&"stock_options", &"the_elevator", &"hot_desking", &"all_nighter", &"labelled_lunch"]:
		assert_true(act2.has(id), "%s is an Act II story" % id)
	assert_eq(_db.all_story_event_ids(1).size(), 5, "Act I stories never mix with Act II")
	assert_false(_db.all_story_event_ids(1).has(&"time_out"))


func test_the_elevator_closes_after_stop_seven() -> void:
	assert_eq(_db.get_story_event(&"the_elevator").max_stop, 7)


func test_every_act_two_choice_applies_cleanly_at_every_stop() -> void:
	for id: StringName in _db.all_story_event_ids(2):
		for choice: Dictionary in _db.get_story_event(id).choices:
			for stop in [2, 5, 8]:
				var run := _act2_run(stop)
				run.relic_ids.append(&"croupiers_vest")
				run.machine.apply_sticker(0, 0, &"heart")
				assert_true(RunEffects.choice_available(choice, run))
				var effects: Array = choice.get("effects", [])
				RunEffects.apply(effects, _db, run, _rng())
				var pick := RunEffects.pick_effect(effects)
				if not pick.is_empty():
					var options := RunEffects.pick_options(pick, _db, run, _rng())
					assert_false(options.is_empty(), "%s / %s offers something" % [id, choice.label])
					assert_ne(RunEffects.apply_pick(pick, options[0], _db, run), "")
				assert_true(run.hp >= 1 and run.coins >= 0)
				var summary := RunEffects.summary_text(choice, run)
				assert_false(summary.contains("{"), "%s summary resolves its tokens" % id)


func test_time_out_needs_the_coins_to_buy() -> void:
	var run := _act2_run(2)   # Encounter Value 12
	var snack: Dictionary = _db.get_story_event(&"time_out").choices[0]
	run.coins = 35
	assert_false(RunEffects.choice_available(snack, run), "a snack costs 36 at encounter 12")
	run.coins = 36
	assert_true(RunEffects.choice_available(snack, run))
	var leave: Dictionary = _db.get_story_event(&"time_out").choices[3]
	run.coins = 0
	assert_true(RunEffects.choice_available(leave, run), "walking away is always open")


func test_hot_desking_swap_needs_a_real_relic() -> void:
	var run := _act2_run()
	var swap: Dictionary = _db.get_story_event(&"hot_desking").choices[0]
	assert_false(RunEffects.choice_available(swap, run))
	run.relic_ids.append(&"longer_breaks")
	run.act_relics.append(&"longer_breaks")
	assert_false(RunEffects.choice_available(swap, run), "an act perk is not a relic to trade")
	run.relic_ids.append(&"croupiers_vest")
	assert_true(RunEffects.choice_available(swap, run))
	RunEffects.apply(swap.effects, _db, run, _rng())
	assert_false(run.relic_ids.has(&"croupiers_vest"))
	assert_true(run.relic_ids.has(&"longer_breaks"), "the perk stays")


func test_the_shredder_removes_a_sticker() -> void:
	var run := _act2_run()
	run.machine.apply_sticker(1, 2, &"spade")
	assert_eq(run.machine.stickered_slots().size(), 1)
	assert_true(run.machine.remove_random_sticker(_rng()))
	assert_eq(run.machine.reels[1].symbols[2], Reel.DEFAULT_SYMBOLS[2])
	assert_false(run.machine.remove_random_sticker(_rng()))


func test_shredding_an_ability_destroys_it() -> void:
	var run := _act2_run()
	var count := run.ability_ids.size()
	var effect := {"op": "remove_ability_pick"}
	var options := RunEffects.pick_options(effect, _db, run, _rng())
	assert_eq(options.size(), count)
	var gone := StringName(str(options[0].id))
	RunEffects.apply_pick(effect, options[0], _db, run)
	assert_false(run.ability_ids.has(gone))
	assert_eq(run.ability_ids.size(), count - 1)


func test_stock_options_pays_at_stop_nine_at_the_value_it_was_chosen() -> void:
	var run := _act2_run(3)   # Encounter Value 13
	var vest: Dictionary = _db.get_story_event(&"stock_options").choices[1]
	assert_eq(RunEffects.summary_text(vest, run).contains("65"), true)
	RunEffects.apply(vest.effects, _db, run, _rng())
	var before := run.coins
	RunEffects.pay_deferred(_db, run, _rng())
	assert_eq(run.coins, before, "nothing before stop 9")
	while run.stop() < 9:
		run.record_visit(&"combat", 0)
	RunEffects.pay_deferred(_db, run, _rng())
	assert_eq(run.coins, before + 65, "13 x 5, locked when chosen")
	assert_true(run.deferred.is_empty())


func test_the_elevator_rewrites_the_next_stop_only() -> void:
	var run := _act2_run(3)
	run.path_id = &"act2_path_1"
	RunEffects.apply([{"op": "room_override", "type": "rest"}], _db, run, _rng())
	for option: Dictionary in MapGenerator.next_options(_db, run, _rng()):
		assert_eq(option.type, &"rest")
	run.record_visit(&"rest", 0)
	assert_true(run.room_override.is_empty(), "spent by the stop it rewrote")


func test_reply_all_and_derek_reach_the_next_fight() -> void:
	var run := _act2_run()
	RunEffects.apply(_db.get_story_event(&"reply_all").choices[0].effects, _db, run, _rng())
	RunEffects.apply(_db.get_story_event(&"labelled_lunch").choices[1].effects, _db, run, _rng())
	RunEffects.apply(_db.get_story_event(&"labelled_lunch").choices[0].effects, _db, run, _rng())
	var sim := CombatSim.new(_db, {"hero": "ace", "abilities": run.ability_ids,
		"enemies": [&"temp"], "seed": 3, "next_combat": run.next_combat})
	assert_eq(sim.enemies.size(), 2, "Derek joins")
	for enemy in sim.enemies:
		assert_eq(enemy.status_stacks(&"vulnerable"), 2)


func test_the_energy_drink_runs_out_across_fights_and_is_gone() -> void:
	var run := _act2_run()
	run.relic_ids.append(&"energy_drink")
	var charges := {}
	for fight in 3:
		var sim := CombatSim.new(_db, {"hero": "ace", "abilities": run.ability_ids,
			"enemies": [&"temp"], "seed": fight, "relics": run.relic_ids,
			"relic_charges": run.relic_charges.duplicate()})
		sim.begin_round()
		if sim.phase == CombatSim.Phase.CHOICE:
			sim.choose(0)
		sim.end_assignment()
		if sim.phase != CombatSim.Phase.ENDED:
			sim.begin_round()
		charges = sim.relic_charges
		run.settle_relic_charges(charges)
	assert_false(run.relic_ids.has(&"energy_drink"), "five rounds and the can is empty")
	assert_false(run.relic_charges.has(&"energy_drink"))


func test_act_relics_leave_with_the_act() -> void:
	var run := _act2_run()
	RunEffects.apply([{"op": "act_relic", "relic": "better_coffee"}], _db, run, _rng())
	assert_true(run.relic_ids.has(&"better_coffee"))
	run.act_complete = true
	run.advance_act()
	assert_false(run.relic_ids.has(&"better_coffee"))


func test_story_relics_are_never_found_in_the_pool() -> void:
	for id: StringName in [&"energy_drink", &"longer_breaks", &"better_coffee", &"performance_bonuses"]:
		assert_false(_db.all_relic_ids().has(id))
