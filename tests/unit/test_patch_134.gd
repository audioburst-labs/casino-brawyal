extends GutTest
## Patch 1.34 (designer): the sheet's new Workstation and Scared Employee
## health, every enemy at 1.3x health and damage, and Act II's silver offers.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _rng(seed_value: int = 7) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _act2_run(encounters_fought: int) -> RunState:
	var run := RunState.new()
	run.ability_ids = [&"card_sling", &"quick_maneuvers", &"color_up"]
	run.equipped_ids = [&"card_sling", &"quick_maneuvers", &"color_up"]
	run.act = 2
	for i in encounters_fought:
		run.history.append(&"combat")
	return run


# ------------------------------------------------------------------ sheet HP

func test_workstation_and_scared_employee_follow_the_sheet() -> void:
	var ws := _db.get_enemy(&"aggressive_workstation")
	assert_eq([ws.hp_min, ws.hp_max], [24, 26])
	var se := _db.get_enemy(&"scared_employee")
	assert_eq([se.hp_min, se.hp_max], [14, 16])


# ------------------------------------------------------------------ 1.3x

func test_a_normal_fight_is_not_scaled_any_more() -> void:
	var run := RunState.new()
	var config := EncounterFactory.combat_config(_db, run, _rng(), {"type": &"combat"})
	assert_eq(EncounterFactory.ENEMY_SCALE, 1.0, "reverted: the sheet is the difficulty")
	assert_eq(config.hp_mult, 1.0)
	assert_eq(config.dmg_mult, 1.0)
	var tutorial := TutorialScript.apply(config)
	assert_eq(tutorial.hp_mult, 1.0)
	assert_eq(tutorial.dmg_mult, 1.0)


func test_the_sim_scales_health_and_each_hit() -> void:
	var base := {"hero": &"ace", "hero_hp": 80, "hero_max_hp": 80, "abilities": [&"card_sling"],
		"enemies": [&"bouncer"], "seed": 3}
	var plain := CombatSim.new(_db, base)
	var scaled_config := base.duplicate()
	scaled_config["hp_mult"] = 1.3
	scaled_config["dmg_mult"] = 1.3
	var scaled := CombatSim.new(_db, scaled_config)
	var def := _db.get_enemy(&"bouncer")
	assert_between(scaled.enemies[0].max_hp, int(round(def.hp_min * 1.3)), int(round(def.hp_max * 1.3)))
	assert_gt(scaled.enemies[0].max_hp, plain.enemies[0].max_hp - 1)
	var probe := {"per_hit": 10}
	assert_eq(plain._move_per_hit(plain.enemies[0], probe), 10)
	assert_eq(scaled._move_per_hit(scaled.enemies[0], probe), 13)


# ------------------------------------------------------------------ silver offers

func test_silver_chance_is_encounter_plus_five_in_act_two_only() -> void:
	var run := _act2_run(11)
	assert_eq(Rewards.silver_chance_pct(run), 16)
	run = _act2_run(20)
	assert_eq(Rewards.silver_chance_pct(run), 25)
	run.act = 1
	assert_eq(Rewards.silver_chance_pct(run), 0, "Act I offers are unchanged")


func test_act_one_offers_carry_no_silver() -> void:
	var run := _act2_run(5)
	run.act = 1
	for seed_value in 40:
		for offer in Rewards.ability_offers(_db, run, _rng(seed_value)):
			assert_false(offer.tier == 1 and not run.ability_ids.has(offer.id))


func test_silver_offers_are_unowned_distinct_and_roughly_at_the_stated_rate() -> void:
	var run := _act2_run(20)
	var silver := 0
	var slots := 0
	for seed_value in 400:
		var offers := Rewards.ability_offers(_db, run, _rng(seed_value))
		assert_eq(offers.size(), 3)
		var ids := offers.map(func(o: Dictionary) -> StringName: return o.id)
		for id in ids:
			assert_eq(ids.count(id), 1, "an ability is offered once")
		for offer in offers:
			slots += 1
			if offer.tier == 1 and not run.ability_ids.has(offer.id):
				silver += 1
				assert_not_null(_db.get_ability(offer.id, 1))
	var rate := float(silver) / float(slots)
	assert_between(rate, 0.18, 0.32, "about 25% of slots at encounter 20 (a little above from owned offers)")


func test_an_owned_offer_is_the_next_tier_and_a_new_one_is_base() -> void:
	var run := _act2_run(0)
	run.act = 1
	for offer in Rewards.ability_offers(_db, run, _rng()):
		var owned := run.ability_ids.has(offer.id)
		assert_eq(offer.tier, 1 if owned else 0)


func test_acquiring_a_silver_ability_starts_it_at_silver() -> void:
	var run := _act2_run(12)
	run.acquire_ability(&"bust", 1)
	assert_true(run.ability_ids.has(&"bust"))
	assert_eq(run.ability_tier(&"bust"), 1)
	# A duplicate still upgrades, whatever tier is asked for.
	run.acquire_ability(&"bust", 1)
	assert_eq(run.ability_tier(&"bust"), 2)


func test_silver_arrives_in_the_trash_when_the_hand_is_full() -> void:
	var run := _act2_run(12)
	run.equipped_ids = [&"card_sling", &"quick_maneuvers", &"color_up", &"bust", &"pay_line", &"flush"]
	for id in run.equipped_ids:
		if not run.ability_ids.has(id):
			run.ability_ids.append(id)
	run.acquire_ability(&"the_river", 1)
	assert_eq(run.trash_id, &"the_river")
	assert_eq(run.ability_tier(&"the_river"), 1)


# ------------------------------------------------------------------ patch 1.33 notes

func test_strength_reads_as_the_sheet_does() -> void:
	assert_eq(_db.get_keyword(&"strength").text, "Increase damage dealt by X.")
	assert_eq(_db.get_status(&"strength").description, "Increase damage dealt by X.")


## The River is one hit of its amount per expended ability, so Strength lifts
## every hit rather than the lump once.
func test_the_river_adds_strength_to_every_repeat() -> void:
	var sim := CombatSim.new(_db, {"hero": &"ace", "hero_hp": 80, "hero_max_hp": 80,
		"abilities": [&"the_river", &"card_sling"], "enemies": [&"bouncer"], "seed": 3})
	sim.begin_round()
	sim.hero.apply_status(&"strength", 2)
	var enemy := sim.enemies[0]
	var start := enemy.hp
	for placement: Array in [[&"club", 1, 0], [&"heart", 0, 0], [&"club", 0, 1]]:
		sim.tray.add(placement[0], 1)
		assert_true(sim.assign_chip(placement[0], placement[1], placement[2]))
	# Card Sling 6+2, then The River: two expended abilities, two hits of 12+2.
	assert_eq(start - enemy.hp, 8 + 2 * 14)
