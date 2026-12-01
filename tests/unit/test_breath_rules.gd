extends GutTest
## Build 1.32: idle breathing (designer's option B, a 3.5 s cycle, strength 1.1).


func test_the_cycle_and_strength_are_the_designers() -> void:
	assert_eq(BreathRules.PERIOD, 3.5)
	assert_eq(BreathRules.STRENGTH, 1.1)


func test_the_breath_starts_and_ends_at_rest_and_peaks_once() -> void:
	assert_almost_eq(BreathRules.curve(0.0), 0.0, 0.0001)
	assert_almost_eq(BreathRules.curve(1.0), 0.0, 0.0001)
	assert_almost_eq(BreathRules.curve(BreathRules.INHALE), 1.0, 0.0001, "full breath at the end of the inhale")
	var previous := 0.0
	for i in 21:
		var value := BreathRules.curve(BreathRules.INHALE * float(i) / 20.0)
		assert_true(value >= previous - 0.0001, "the inhale only rises")
		previous = value


func test_the_exhale_is_a_little_slower_than_the_inhale() -> void:
	assert_lt(BreathRules.INHALE, 0.5)


func test_every_value_stays_between_rest_and_full() -> void:
	for i in 101:
		var value := BreathRules.curve(float(i) / 100.0)
		assert_between(value, 0.0, 1.0)


func test_a_figures_extent_is_found_and_leaves_room_above_the_head() -> void:
	for id in ["ace_idle", "enemy_bouncer", "enemy_server", "enemy_dealer", "enemy_drunk_patron",
			"enemy_chip_goblin", "enemy_chip_golem", "enemy_manager", "enemy_loan_shark"]:
		var texture: Texture2D = load("res://assets/characters/%s.png" % id)
		assert_not_null(texture, id)
		var extent := BreathRules.extent_of(texture)
		assert_lt(extent.x, extent.y, id)
		assert_between(extent.y, 0.5, 1.0, "%s: the soles sit in the lower half or below" % id)
		# The head lifts by `rise`; the picture's own margin plus the extension the
		# shader adds above it must hold that, or the lift would clip the head.
		assert_gte(extent.x + BreathRules.PAD, BreathRules.rise_for(extent), "%s: room above the head" % id)


func test_the_rise_scales_with_the_body() -> void:
	assert_almost_eq(BreathRules.rise_for(Vector2(0.1, 0.9)), 0.020 * 1.1 * 0.8, 0.00001)
	assert_eq(BreathRules.rise_for(Vector2(0.5, 0.5)), 0.0)
