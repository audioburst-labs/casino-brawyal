extends GutTest
## Act II's office (build 1.35, sheet's Enemies tab): the new passives and moves.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _sim(enemies: Array, extra := {}) -> CombatSim:
	var config := {"hero": "ace", "abilities": ["card_sling", "double_down"],
		"enemies": enemies, "seed": 6}
	config.merge(extra, true)
	var sim := CombatSim.new(_db, config)
	sim.hero.max_hp = 999
	sim.hero.hp = 999
	return sim


func _kill(sim: CombatSim, actor: CombatActor) -> void:
	actor.take_damage(actor.hp + actor.block)
	sim.check_death(actor)


func _events(sim: CombatSim, type: StringName) -> Array:
	return sim.drain_events().filter(func(e: CombatEvent) -> bool: return e.type == type)


func _end_turn(sim: CombatSim) -> void:
	sim.tray.discard_all()
	sim.end_assignment()


func test_every_act_two_lineup_and_path_resolves() -> void:
	assert_eq(_db.all_lineups(2).filter(func(l: Dictionary) -> bool:
		return not l.elite and not l.mid_boss and int(l.stage) < ContentDB.BOSS_STAGE).size(), 15)
	assert_eq(_db.elite_lineups(2).size(), 3)
	assert_eq(_db.mid_boss_lineups(2).size(), 1)
	assert_eq(_db.lineups_for_stage(ContentDB.BOSS_STAGE, 2)[0].enemies, [&"the_ceo"] as Array[StringName])
	assert_eq(_db.lineups_for_stage(1).size(), 3, "Act I's pools are untouched")


func test_a_dedicated_employee_wakes_up_as_two_with_the_workstation_inward() -> void:
	var sim := _sim(["dedicated_employee"])
	_kill(sim, sim.enemies[0])
	var living := sim.enemies.filter(func(e: CombatActor) -> bool: return e.is_alive())
	assert_eq(living.size(), 2)
	assert_eq(living[0].def_id, &"aggressive_workstation", "inward, so it acts first")
	assert_eq(living[1].def_id, &"scared_employee")
	assert_ne(sim.phase, CombatSim.Phase.ENDED, "not won while the two are standing")


func test_the_scared_employee_combines_with_a_living_workstation() -> void:
	var sim := _sim(["dedicated_employee"])
	_kill(sim, sim.enemies[0])
	sim.begin_round()
	sim.drain_events()
	_end_turn(sim)
	var living := sim.enemies.filter(func(e: CombatActor) -> bool: return e.is_alive())
	assert_eq(living.size(), 1)
	assert_eq(living[0].def_id, &"dedicated_employee")
	assert_eq(living[0].hp, living[0].max_hp, "a new one at full health")


func test_without_a_workstation_the_scared_employee_flees_and_the_fight_is_won() -> void:
	var sim := _sim(["dedicated_employee"])
	_kill(sim, sim.enemies[0])
	sim.begin_round()
	_kill(sim, sim.enemies.filter(func(e: CombatActor) -> bool:
		return e.def_id == &"aggressive_workstation")[0])
	sim.drain_events()
	_end_turn(sim)
	assert_eq(sim.phase, CombatSim.Phase.ENDED)
	assert_true(sim.hero.is_alive())


func test_the_employee_hurts_itself_for_strength() -> void:
	var sim := _sim(["dedicated_employee"])
	var employee := sim.enemies[0]
	sim.begin_round()
	_end_turn(sim)                                   # 4x3
	sim.begin_round()
	var hp := employee.hp
	_end_turn(sim)                                   # Take 3, Strength 2
	assert_eq(employee.hp, hp - 3)
	assert_eq(employee.status_stacks(&"strength"), 2)


func test_a_summoner_with_a_full_field_skips_to_its_next_move() -> void:
	var sim := _sim(["floor_manager", "temp", "temp", "temp"])
	sim.begin_round()
	var manager := sim.enemies[0]
	assert_eq(sim._intent_ids[manager.id], "quota", "Hire a Temp is skipped, not replaced")


func test_the_prototype_moves_by_its_cursed_suit_and_the_suit_bites() -> void:
	var sim := _sim(["prototype"])
	sim.begin_round()
	var proto := sim.enemies[0]
	var moves: Dictionary = _db.get_enemy(&"prototype").passive.moves
	assert_eq(sim._intent_ids[proto.id], moves[String(proto.curse)])
	sim.tray.add(proto.curse, 1)
	var hp := sim.hero.hp
	sim.assign_chip(proto.curse, 0, 0)
	assert_eq(sim.hero.hp, hp - 2, "a cursed chip costs Ace 2")


func test_an_intern_cheers_its_allies_on_when_it_dies() -> void:
	var sim := _sim(["unpaid_intern", "unpaid_intern"])
	_kill(sim, sim.enemies[0])
	assert_eq(sim.enemies[1].status_stacks(&"strength"), 2)


func test_the_team_manager_takes_three_when_an_ally_falls() -> void:
	var sim := _sim(["unpaid_intern", "team_manager"])
	var manager := sim.enemies[1]
	var hp := manager.hp
	_kill(sim, sim.enemies[0])
	assert_eq(manager.hp, hp - 3)


func test_the_floor_manager_and_the_ceo_feed_on_a_death() -> void:
	var sim := _sim(["floor_manager", "temp"])
	_kill(sim, sim.enemies[1])
	assert_eq(sim.enemies[0].status_stacks(&"strength"), 2, "Delegate")
	var ceo := _sim(["the_ceo", "temp"])
	_kill(ceo, ceo.enemies[1])
	assert_eq(ceo.enemies[0].status_stacks(&"sturdy"), 2, "Shareholder Value")


func test_red_tape_absorbs_on_the_fourth_ability() -> void:
	var sim := _sim(["compliance_auditor"])
	sim.begin_round()
	var auditor := sim.enemies[0]
	for i in 3:
		sim._red_tape()
	assert_eq(auditor.passive_counter, 1)
	sim.abilities[1].fill(0, &"spade")
	sim._red_tape()
	assert_eq(sim.abilities[1].filled[0], &"", "the fourth play absorbs every socketed chip")
	assert_eq(auditor.passive_counter, 4)
	assert_eq(auditor.status_stacks(&"strength"), 1, "and it gains 1 Strength")


func test_layoffs_lock_an_ability_for_three_rounds() -> void:
	var sim := _sim(["hr_director"])
	sim.begin_round()
	var laid := sim.abilities.filter(func(a: AbilityState) -> bool: return a.laid_off > 0)
	assert_eq(laid.size(), 1, "round 1 lays one off")
	var index := sim.abilities.find(laid[0])
	sim.tray.add(&"spade", 2)
	assert_false(sim.assign_chip(&"spade", index, 0))
	_end_turn(sim)
	sim.begin_round()
	assert_eq(laid[0].laid_off, 2, "still out in round 2")
	_end_turn(sim)
	sim.begin_round()
	assert_eq(laid[0].laid_off, 1, "still out in round 3")
	_end_turn(sim)
	sim.begin_round()
	assert_eq(laid[0].laid_off, 0, "back in round 4")


func test_scope_creep_summons_a_ticket_and_gains_strength_only_when_it_cannot() -> void:
	var sim := _sim(["project_manager"])
	sim.begin_round()
	assert_eq(sim.enemies.size(), 2, "a Ticket in round 1")
	var manager: CombatActor = sim.enemies.filter(func(e: CombatActor) -> bool:
		return e.def_id == &"project_manager")[0]
	_end_turn(sim)
	assert_eq(manager.status_stacks(&"strength"), 0, "room to summon, so no Strength")
	var full := _sim(["project_manager", "temp", "temp", "temp"])
	full.begin_round()
	var boss: CombatActor = full.enemies.filter(func(e: CombatActor) -> bool:
		return e.def_id == &"project_manager")[0]
	assert_eq(boss.status_stacks(&"strength"), 3, "no room: 3 Strength instead")


func test_microtransactions_take_coins_then_strength_and_pay_back_on_death() -> void:
	var sim := _sim(["head_of_monetization"], {"coins": 4})
	var head := sim.enemies[0]
	head.hp -= 20
	sim.begin_round()
	_end_turn(sim)                                   # Deal 7 attacks of 4
	assert_eq(sim.coins_left, 0)
	var lost := 0
	for op: Dictionary in sim.run_ops:
		lost += int(op.amount)
	assert_eq(lost, 4, "the first hit takes what there is")
	assert_eq(head.status_stacks(&"strength"), 6, "the other six hits gain Strength instead")
	assert_eq(head.coins_held, 4)
	_kill(sim, head)
	assert_eq(sim.coins_left, 4, "the coins come back when it dies")
	assert_eq(head.coins_held, 0)


func test_steal_coins_takes_fifty_at_most() -> void:
	var sim := _sim(["head_of_monetization"], {"coins": 80})
	var head := sim.enemies[0]
	sim._take_coins(head, 50)
	assert_eq(sim.coins_left, 30)
	assert_eq(head.coins_held, 50)
	sim._take_coins(head, 50)
	assert_eq(sim.coins_left, 0, "as many as there are")
	assert_eq(head.coins_held, 80)


func test_a_missed_quota_costs_its_penalty() -> void:
	var sim := _sim(["floor_manager"])
	var manager := sim.enemies[0]
	sim.begin_round()                            # Hire a Temp
	_end_turn(sim)
	sim.begin_round()                            # Quota 25 / 20
	sim.drain_events()
	_end_turn(sim)
	var penalty := 0
	for event: CombatEvent in _events(sim, &"damage_dealt"):
		if event.data.source == manager.id and event.data.target == sim.hero.id:
			penalty += int(event.data.amount)
	assert_eq(penalty, 20, "nothing dealt, the penalty lands")
	assert_true(manager.is_alive())


func test_quota_scales_with_strength() -> void:
	var sim := _sim(["floor_manager"])
	var manager := sim.enemies[0]
	manager.apply_status(&"strength", 4)
	assert_eq(sim.quota_terms(manager, {"need": 16, "penalty": 14}), Vector2i(18, 18))


func test_the_ceo_stays_in_his_second_phase_after_the_parachute() -> void:
	var sim := _sim(["the_ceo"])
	var ceo := sim.enemies[0]
	ceo.hp = ceo.max_hp / 2 - 1
	sim.begin_round()
	assert_eq(sim._intent_ids[ceo.id], "golden_parachute")
	_end_turn(sim)
	assert_gt(ceo.hp, ceo.max_hp / 2, "healed back above half")
	sim.begin_round()
	assert_eq(sim._intent_ids[ceo.id], "liquidation", "but Hostile Takeover goes on")


func test_the_ceos_strength_equals_his_sturdy_in_hostile_takeover() -> void:
	var sim := _sim(["the_ceo", "temp"])
	var ceo := sim.enemies[0]
	sim.begin_round()
	_kill(sim, sim.enemies[1])
	assert_eq(ceo.status_stacks(&"sturdy"), 2)
	assert_eq(ceo.status_stacks(&"strength"), 0, "phase 1 has no Strength")
	ceo.hp = ceo.max_hp / 2 - 1
	_end_turn(sim)
	sim.begin_round()
	assert_eq(ceo.status_stacks(&"strength"), ceo.status_stacks(&"sturdy"), "phase 2 mirrors it")
	assert_gt(ceo.status_stacks(&"strength"), 0)
	var seen := ceo.status_stacks(&"sturdy")
	for i in 5:
		_end_turn(sim)
		sim.begin_round()
		assert_eq(ceo.status_stacks(&"strength"), ceo.status_stacks(&"sturdy"))
		seen = maxi(seen, ceo.status_stacks(&"sturdy"))
	assert_gt(seen, 1, "Acquisition raised both")


func test_reply_all_and_derek_reach_the_next_fight() -> void:
	var sim := _sim(["temp"], {"next_combat": [
		{"op": "enemy_status", "status": "vulnerable", "stacks": 2},
		{"op": "extra_enemy", "enemy": "dedicated_employee", "name": "Derek"}]})
	assert_eq(sim.enemies.size(), 2)
	assert_eq(sim.enemies[1].display_name, "Derek")
	assert_eq(sim.enemies[0].status_stacks(&"vulnerable"), 2)


func test_every_act_two_fight_plays_to_an_end() -> void:
	var hero := _db.get_hero(&"ace")
	var fights: Array[Dictionary] = _db.all_lineups(2)
	for lineup: Dictionary in fights:
		for seed_value in 3:
			var sim := CombatSim.new(_db, {"hero": "ace", "abilities": hero.starting_abilities,
				"enemies": lineup.enemies, "seed": seed_value, "coins": 50, "encounter": 15})
			GreedyBot.play_combat(sim)
			assert_eq(sim.phase, CombatSim.Phase.ENDED, "%s seed %d" % [lineup.id, seed_value])
