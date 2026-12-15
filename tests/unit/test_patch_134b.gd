extends GutTest
## Designer's "patch 1.34 notes" (second list): Pay Line off, passive text from the
## sheet and wrapped, a Quota that turns green when met, the Extra Reel price.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func test_pay_line_is_never_offered() -> void:
	var run := RunState.new()
	assert_false(Rewards.upgradeable_pool(_db, run).has(&"pay_line"))
	var seen := {}
	for seed_value in 60:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for choice in Rewards.ability_choices(_db, run, rng, 3):
			seen[choice] = true
	assert_false(seen.has(&"pay_line"), "no reward draw offers it")


func test_pay_line_still_loads_for_an_old_save() -> void:
	assert_not_null(_db.get_ability(&"pay_line"))


func test_a_passive_wraps_after_fifty_characters_never_inside_a_word() -> void:
	var text := "Whenever I damage you, lose 20 Coins. If you have no Coins, I gain 1 Strength instead. Gain the coins when I die."
	var wrapped := UnitView.wrap_passive(text)
	var lines := wrapped.split("\n")
	assert_gt(lines.size(), 1)
	for index in lines.size() - 1:
		assert_gte(lines[index].length(), 50, "every line but the last has at least 50")
		assert_false(lines[index].ends_with(" "))
	assert_eq(wrapped.replace("\n", " "), text, "no word was cut")


func test_a_short_passive_stays_on_one_line() -> void:
	assert_eq(UnitView.wrap_passive("When I die, I split."), "When I die, I split.")


func test_passive_text_follows_the_sheet() -> void:
	assert_eq(_db.get_keyword(&"split").text, "When I die, I split.")
	assert_true(_db.get_keyword(&"layoffs").text.contains("Laid Off for 3 rounds"))
	assert_true(_db.get_keyword(&"microtransactions").text.contains("lose 20 Coins"))
	assert_eq(_db.get_enemy(&"hr_director").passive.rounds, 3)
	assert_eq(_db.get_enemy(&"head_of_monetization").passive.coins, 20)


func test_a_quota_turns_green_the_moment_it_is_met() -> void:
	var panel := QuotaPanel.new()
	add_child_autofree(panel)
	panel.show_terms("quota", 25, 20, 10)
	assert_ne(panel._edge(), QuotaPanel.MET_COLOR, "not yet")
	panel.set_done(25)
	assert_eq(panel._edge(), QuotaPanel.MET_COLOR, "met, so green before Pass")
	panel.show_terms("audit", 15, 20, 0)
	assert_ne(panel._edge(), QuotaPanel.MET_COLOR)
	panel.set_done(20)
	assert_eq(panel._edge(), QuotaPanel.MET_COLOR, "more than enough still counts")


func test_the_extra_reel_costs_150_plus_150_per_reel_bought() -> void:
	assert_eq(ShopStock.REEL_BASE_PRICE, 150)
	assert_eq(ShopStock.REEL_PRICE_STEP, 150)


func test_act_two_numbers_match_the_sheet() -> void:
	var rows := {
		"the_ceo": [120, 140], "ticket": [15, 15], "temp": [13, 13],
		"floor_manager": [144, 158], "aggressive_workstation": [24, 26],
	}
	for id: String in rows:
		var def := _db.get_enemy(StringName(id))
		assert_eq([def.hp_min, def.hp_max], rows[id], id)
	var workstation: Dictionary = _db.get_enemy(&"aggressive_workstation").moves.keyboard_smash.intent
	assert_eq([int(workstation.instances), int(workstation.per_hit)], [3, 3])
	assert_eq(int(_db.get_enemy(&"temp").moves.filing.intent.per_hit), 6)
	var quota: Dictionary = _db.get_enemy(&"floor_manager").moves.quota.intent.quota
	assert_eq([int(quota.need), int(quota.penalty)], [25, 20])
	var audit: Dictionary = _db.get_enemy(&"floor_manager").moves.audit.intent.audit
	assert_eq([int(audit.need), int(audit.penalty)], [15, 20])


func test_both_ceo_forms_have_attack_frames() -> void:
	for prefix in ["the_ceo", "the_ceo_phase1"]:
		for frame in ["windup", "strike", "follow"]:
			assert_true(ResourceLoader.exists("res://assets/characters/%s_punch_%s.png" % [prefix, frame]),
				"%s %s" % [prefix, frame])
