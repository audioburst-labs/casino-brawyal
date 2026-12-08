extends GutTest
## After Hours (Act II's Casino, build 1.35): Overtime, the Playtest Lab and
## Self-Assessment, all priced on the Encounter Value.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _run(encounter := 15, coins := 500) -> RunState:
	var run := RunState.new()
	run.max_hp = 80
	run.hp = 80
	run.coins = coins
	for i in encounter - 1:
		run.record_visit(&"combat")
	run.acquire_ability(&"card_sling")
	return run


func test_overtime_pays_three_coins_per_encounter_value_an_hour() -> void:
	var shift := AfterHours.Overtime.new(15)
	assert_eq(shift.hourly_pay(), 45)
	assert_eq(shift.spill_hp(), 7)


func test_overtime_ends_at_midnight_or_when_the_boss_notices() -> void:
	var rng := RandomNumberGenerator.new()
	for seed_value in 40:
		rng.seed = seed_value
		var shift := AfterHours.Overtime.new(12)
		while shift.can_work():
			shift.work(rng)
		assert_true(shift.done)
		assert_true(shift.caught or shift.hours == AfterHours.OVERTIME_HOURS)


func test_the_boss_halves_the_night() -> void:
	var rng := RandomNumberGenerator.new()
	for seed_value in 500:
		rng.seed = seed_value
		var trial := AfterHours.Overtime.new(10)
		trial.hours = 2
		trial.pay = 60
		if trial.work(rng) == AfterHours.Card.BOSS:
			assert_eq(trial.pay, 30)
			assert_true(trial.done)
			return
	fail_test("no boss card in 500 draws")


func test_clocking_out_pays_and_books_burnout_as_weak() -> void:
	var run := _run(15, 0)
	var shift := AfterHours.Overtime.new(15)
	shift.hours = 4
	shift.pay = 180
	shift.hp_lost = 7
	shift.clock_out(run)
	assert_eq(run.coins, 180)
	assert_eq(run.hp, 73)
	assert_eq(run.next_combat, [{"op": "hero_status", "status": "weak", "stacks": 3}])


func test_a_pull_costs_four_per_encounter_value() -> void:
	var run := _run(15, 60)
	assert_eq(AfterHours.pull_cost(run), 60)
	assert_false(AfterHours.pull(_db, run, RandomNumberGenerator.new()).is_empty())
	assert_eq(run.coins, 0)
	assert_true(AfterHours.pull(_db, run, RandomNumberGenerator.new()).is_empty(), "broke")


func test_the_tenth_pull_is_a_relic_and_the_pity_lasts_the_run() -> void:
	var run := _run(15, 100000)
	run.gacha_pity = 9
	var result := AfterHours.pull(_db, run, RandomNumberGenerator.new())
	assert_eq(result.tier, "legendary")
	assert_eq(run.gacha_pity, 0)
	run.gacha_pity = 4
	assert_eq(RunState.from_dict(run.to_dict()).gacha_pity, 4, "kept between acts and saves")


func test_kpis_read_the_fight() -> void:
	assert_true(AfterHours.met("fast", {"rounds": 4}))
	assert_false(AfterHours.met("fast", {"rounds": 5}))
	assert_true(AfterHours.met("unhurt", {"hp_lost": 9}))
	assert_false(AfterHours.met("unhurt", {"hp_lost": 10}))
	assert_true(AfterHours.met("busy", {"abilities": 8}))


func test_a_met_kpi_waits_as_a_raise() -> void:
	var run := _run(15, 0)
	AfterHours.sign(run, "busy")
	run.record_visit(&"combat")
	assert_eq(AfterHours.settle(run, {"abilities": 9}), "raise")
	assert_true(AfterHours.raise_waiting(run))
	AfterHours.take_raise(_db, run, "coins", RandomNumberGenerator.new())
	assert_eq(run.coins, 150, "Encounter Value x 10")
	assert_false(AfterHours.raise_waiting(run))


func test_a_missed_kpi_is_a_write_up() -> void:
	var run := _run(15, 200)
	AfterHours.sign(run, "fast")
	run.record_visit(&"combat")
	assert_eq(AfterHours.settle(run, {"rounds": 6}), "write_up")
	assert_eq(run.coins, 125, "Encounter Value x 5")
	assert_eq(run.next_combat, [{"op": "hero_status", "status": "strength", "stacks": -1}])
	assert_eq(AfterHours.settle(run, {"rounds": 1}), "", "settled once")
