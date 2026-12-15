extends GutTest
## Designer's patch 1.35: the sheet's AxB is "A attacks of B damage" for EVERY
## enemy, the HR Director's Rage lands on a real attack, a bin drop swaps instead
## of deleting, and the Energy Drink has its own icon. The CEO's Sturdy is 2.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _move(enemy: StringName, move: StringName) -> Dictionary:
	return _db.get_enemy(enemy).moves[move].intent


func test_axb_is_attacks_then_damage_for_every_enemy() -> void:
	# [enemy, move, attacks, damage] from the sheet's Enemies tab.
	var table := [
		[&"bouncer", &"double_jab", 2, 3], [&"chip_goblin", &"claw_flurry", 4, 1],
		[&"mr_moneybags", &"money_barrage", 3, 4], [&"chip_golem", &"crush", 3, 5],
		[&"dedicated_employee", &"crunch", 4, 3], [&"aggressive_workstation", &"keyboard_smash", 3, 3],
		[&"compliance_auditor", &"paper_cut", 4, 3], [&"team_manager", &"micromanage", 3, 4],
		[&"hr_director", &"restructure", 3, 0], [&"project_manager", &"sprint", 3, 3],
		[&"head_of_monetization", &"upsell", 7, 4], [&"the_ceo", &"restructuring", 2, 8],
		[&"the_ceo", &"liquidation", 4, 2], [&"the_ceo", &"hostile_terms", 10, 1],
	]
	for row in table:
		if _db.get_enemy(row[0]) == null or not _db.get_enemy(row[0]).moves.has(row[1]):
			continue
		var intent := _move(row[0], row[1])
		assert_eq([int(intent.instances), int(intent.per_hit)], [row[2], row[3]], "%s %s" % [row[0], row[1]])


func test_the_hr_directors_rage_lands_on_each_of_its_three_attacks() -> void:
	var sim := CombatSim.new(_db, {"hero": "ace", "abilities": ["card_sling"],
		"enemies": ["hr_director"], "seed": 6})
	sim.hero.max_hp = 999
	sim.hero.hp = 999
	var hr: CombatActor = sim.enemies[0]
	hr.apply_status(&"rage", 7)
	sim._intents[hr.id] = _db.get_enemy(&"hr_director").moves.restructure
	var before := sim.hero.hp
	sim._execute_move(hr, false)
	assert_eq(before - sim.hero.hp, 21, "3 attacks of 0 plus Rage 7 on each")
	assert_eq(hr.status_stacks(&"rage"), 0, "spent by that attack")


func test_the_ceo_gains_sturdy_two_per_ally_death() -> void:
	assert_eq(int(_db.get_enemy(&"the_ceo").passive.stacks), 2)


func test_dropping_on_an_occupied_bin_swaps_instead_of_deleting() -> void:
	var run := RunState.new()
	run.ability_ids = [&"card_sling", &"double_down", &"flush"]
	run.equipped_ids = [&"card_sling", &"double_down"]
	run.trash_id = &"flush"
	run.ability_tiers[&"flush"] = 1
	assert_true(run.drop_in_trash(&"card_sling"))
	assert_eq(run.trash_id, &"card_sling")
	assert_true(run.equipped_ids.has(&"flush"), "the old occupant is back in the hand")
	assert_eq(int(run.ability_tiers.get(&"flush", 0)), 1, "and keeps its silver")
	assert_true(run.ability_ids.has(&"flush"))


func test_dropping_on_an_empty_bin_still_trashes() -> void:
	var run := RunState.new()
	run.ability_ids = [&"card_sling", &"double_down"]
	run.equipped_ids = [&"card_sling", &"double_down"]
	assert_true(run.drop_in_trash(&"double_down"))
	assert_eq(run.trash_id, &"double_down")


func test_the_energy_drink_has_its_own_icon() -> void:
	assert_true(ResourceLoader.exists("res://assets/icons/relic_energy_drink.png"))
