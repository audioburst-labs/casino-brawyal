extends GutTest
## Build 1.32: idle breathing (designer's choice: a slight stretch, 3.5 s cycle,
## strength 1.1).


func test_the_cycle_and_strength_are_the_designers() -> void:
	assert_eq(BreathRules.PERIOD, 3.5)
	assert_eq(BreathRules.STRENGTH, 1.1)


func test_the_breath_starts_and_ends_at_rest_and_peaks_once() -> void:
	assert_almost_eq(BreathRules.curve(0.0), 0.0, 0.0001)
	assert_almost_eq(BreathRules.curve(1.0), 0.0, 0.0001)
	assert_almost_eq(BreathRules.curve(BreathRules.INHALE), 1.0, 0.0001)
	var previous := 0.0
	for i in 21:
		var value := BreathRules.curve(BreathRules.INHALE * float(i) / 20.0)
		assert_true(value >= previous - 0.0001, "the inhale only rises")
		previous = value


func test_the_exhale_is_a_little_slower_than_the_inhale() -> void:
	assert_lt(BreathRules.INHALE, 0.5)


func test_it_is_a_slight_stretch_and_never_more() -> void:
	assert_eq(BreathRules.scale_at(0.0), Vector2.ONE, "no change at rest")
	for i in 101:
		var s := BreathRules.scale_at(float(i) / 100.0)
		assert_between(s.y, 1.0, 1.035, "taller by at most about 3%")
		assert_between(s.x, 0.985, 1.0, "narrower by at most about 1.5%")


func test_the_soles_are_found_low_in_every_character_picture() -> void:
	for id in ["ace_idle", "enemy_bouncer", "enemy_server", "enemy_dealer", "enemy_drunk_patron",
			"enemy_chip_goblin", "enemy_chip_golem", "enemy_manager", "enemy_loan_shark"]:
		var texture: Texture2D = load("res://assets/characters/%s.png" % id)
		assert_not_null(texture, id)
		assert_between(BreathRules.soles_of(texture), 0.7, 1.0, id)
