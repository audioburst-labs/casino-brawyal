extends GutTest
## The designer's "Patch 1.32" list: the starters as upgrades only, Color Up's
## gold text, Vulnerable at 25%, the Quota/Audit panel's words, split units
## seated where they stood, the office corridors, the Floor Manager at the
## back, and an icon for every passive.

const CombatScreenScript := preload("res://src/ui/combat_screen.gd")

var _db: ContentDB

const STARTERS: Array[StringName] = [&"card_sling", &"quick_maneuvers", &"color_up"]


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


# ---- starters: an upgrade while equipped, never offered once gone ----

func test_a_starter_you_no_longer_hold_is_never_offered() -> void:
	var run := RunState.new()
	run.ability_ids = [&"double_down"]
	run.equipped_ids = [&"double_down"]
	var pool := Rewards.upgradeable_pool(_db, run)
	for id in STARTERS:
		assert_does_not_have(pool, id, "%s was let go and must not come back" % id)


func test_an_equipped_starter_is_still_offered_as_an_upgrade() -> void:
	var run := RunState.new()
	run.ability_ids = STARTERS.duplicate()
	run.equipped_ids = STARTERS.duplicate()
	var pool := Rewards.upgradeable_pool(_db, run)
	for id in STARTERS:
		assert_has(pool, id)


# ---- Color Up gold ----

func test_color_up_gold_reads_three_per_turn() -> void:
	var gold := _db.get_ability(&"color_up", 2)
	assert_eq(gold.per_turn, 3)
	assert_string_contains(gold.description, "Usable 3 times per turn.")


# ---- Vulnerable is 25% everywhere ----

func test_vulnerable_adds_a_quarter() -> void:
	assert_almost_eq(StatusRules.VULNERABLE_PCT, 0.25, 0.0001)


func test_no_player_text_still_says_fifty_percent_vulnerable() -> void:
	for path in ["res://data/keywords/keywords.json", "res://data/statuses/statuses.json",
			"res://data/relics/relics.json"]:
		var text := FileAccess.get_file_as_string(path)
		var lower := text.to_lower()
		var at := lower.find("vulnerable")
		while at >= 0:
			var window := lower.substr(at, 160)
			assert_false(window.contains("50%"), "%s still says 50%% near: %s" % [path, window])
			at = lower.find("vulnerable", at + 1)


# ---- Quota and Audit ----

func test_the_quota_panel_says_what_it_asks() -> void:
	assert_eq(QuotaPanel.header("quota", 16, 14, QuotaPanel.State.PENDING), "QUOTA 16 / 14")
	assert_eq(QuotaPanel.header("audit", 12, 10, QuotaPanel.State.MET), "AUDIT MET")
	assert_eq(QuotaPanel.body("quota", 16, 14), "Deal 16 damage this turn or take 14.")
	assert_eq(QuotaPanel.body("audit", 12, 10), "Gain 12 Block this turn or take 10.")
	assert_eq(QuotaPanel.caption(5, 16, 14, QuotaPanel.State.PENDING), "11 to go")
	assert_eq(QuotaPanel.caption(20, 16, 14, QuotaPanel.State.PENDING), "Met. Anything more is a bonus.")
	assert_eq(QuotaPanel.caption(5, 16, 14, QuotaPanel.State.FAILED), "The hit lands: 14 damage, Block applies.")


func test_quota_and_audit_are_keywords() -> void:
	assert_true(_db.all_keyword_ids().has(&"quota"))
	assert_true(_db.all_keyword_ids().has(&"audit"))


# ---- a split unit sits where the one it replaced stood ----

func test_a_split_unit_takes_the_slot_beside_its_inner_neighbour() -> void:
	# A in slot 0, the employee's corpse cleared from slot 1, C in slot 3; the
	# split unit arrives between A and C in the roster.
	var order: Array[StringName] = [&"a", &"split", &"c"]
	var seats := {&"a": 0, &"c": 3}
	var out: Dictionary = CombatScreenScript.seat_summon(order, seats, &"split", false)
	assert_eq(int(out[&"split"]), 1, "next to A, not out by C")
	var summoned: Dictionary = CombatScreenScript.seat_summon(order, seats, &"split", true)
	assert_eq(int(summoned[&"split"]), 2, "a real summon still sits by its summoner")


# ---- the office floor graph ----

func test_a_corridor_runs_from_room_to_room_through_the_hallway() -> void:
	var path := OfficeLayout.corridor(2, 0, 1)
	assert_eq(path.size(), 4)
	assert_eq(path[0], OfficeLayout.token_position(2, 0))
	assert_eq(path[3], OfficeLayout.token_position(3, 1))
	assert_eq(path[1].x, path[2].x, "the hallway is vertical")
	assert_eq(path[1].y, path[0].y)
	assert_eq(path[2].y, path[3].y)


# ---- the Floor Manager starts at the back ----

func test_the_floor_manager_stands_at_the_back() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/encounters/act2_lineups.json"))
	var found := false
	for lineup: Dictionary in parsed.items:
		if lineup.id == "performance_review":
			found = true
			assert_eq(str(lineup.enemies[-1]), "floor_manager", "centre-outward: last is the back")
	assert_true(found)


# ---- every passive has an icon ----

func test_every_passive_type_has_an_icon() -> void:
	for kind: String in ContentDB.KNOWN_PASSIVES:
		var path := UnitView.LOAN_ICON if kind == "loan" else UnitView.passive_icon_path(kind)
		assert_true(ResourceLoader.exists(path), "%s has no icon (%s)" % [kind, path])
