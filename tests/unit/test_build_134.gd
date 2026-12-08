extends GutTest
## Build 1.34, the designer's "patch 1.31" notes: the Bucklers on an Earn, the
## Vulnerable figure on a card, the italic "Usable" line, the trash on the way to
## Choose Your Hand.

var _db: ContentDB


func before_all() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func _sim(relics: Array, abilities: Array = ["card_sling"], enemies: Array = ["bouncer"]) -> CombatSim:
	var sim := CombatSim.new(_db, {"hero": "ace", "abilities": abilities, "enemies": enemies,
		"seed": 3, "relics": relics})
	sim.hero.max_hp = 9999
	sim.hero.hp = 9999
	return sim


# ---- the Bucklers ----

func test_a_buckler_pays_for_a_chip_you_earn_of_its_suit() -> void:
	var sim := _sim(["club_buckler"], ["color_up"])
	sim.begin_round()
	sim.hero.block = 0
	sim.last_gained = {}
	# Color Up: any chip in, earns a Spade. Earn a Club through the op directly.
	EffectInterpreter.execute([{"op": "add_chips", "suit": "club", "count": 2}], sim, sim.hero, sim.enemies[0])
	assert_eq(sim.hero.block, 4, "2 Block per Club earned")


func test_a_buckler_ignores_a_chip_of_another_suit() -> void:
	var sim := _sim(["club_buckler"])
	sim.begin_round()
	sim.hero.block = 0
	sim.drain_events()
	EffectInterpreter.execute([{"op": "add_chips", "suit": "spade", "count": 3}], sim, sim.hero, sim.enemies[0])
	assert_eq(sim.hero.block, 0)
	var triggered := sim.drain_events().filter(
		func(e: CombatEvent) -> bool: return e.type == &"relic_triggered")
	assert_eq(triggered.size(), 0, "an Earned Spade does not flash the Club Buckler")


func test_a_buckler_still_pays_for_the_spin() -> void:
	for suit in ["spade", "heart", "club", "diamond"]:
		var sim := _sim(["%s_buckler" % suit])
		sim.begin_round()
		var got: int = sim.last_payout.get(StringName(suit), 0)
		assert_eq(sim.hero.block, got * 2, suit)


func test_every_buckler_reads_the_chips_that_arrived() -> void:
	for suit in ["spade", "heart", "club", "diamond"]:
		var relic := _db.get_relic(StringName("%s_buckler" % suit))
		assert_eq(relic.trigger, &"chips_generated")
		assert_eq(str(relic.effects[0].op), "block_per_gained_chip")


# ---- Vulnerable on a card ----

func test_a_card_figure_counts_the_targets_vulnerable() -> void:
	var sim := _sim([], ["card_sling"], ["bouncer", "server"])
	sim.begin_round()
	sim.set_target(sim.enemies[0].id)
	var plain := sim.preview_damage(6, sim.abilities[0])
	sim.enemies[0].apply_status(&"vulnerable", 2)
	assert_eq(sim.preview_damage(6, sim.abilities[0]), 8, "6 becomes 8 at +25% (7.5, half-up)")
	assert_eq(plain, 6)
	assert_eq(sim.preview_damage(6, sim.abilities[0], false), 6, "an all-enemies card passes false")


func test_a_vulnerable_enemy_that_is_not_the_target_changes_nothing() -> void:
	var sim := _sim([], ["card_sling"], ["bouncer", "server"])
	sim.begin_round()
	sim.set_target(sim.enemies[0].id)
	sim.enemies[1].apply_status(&"vulnerable", 2)
	assert_eq(sim.preview_damage(6, sim.abilities[0]), 6)


func test_looking_at_the_target_does_not_lock_one_in() -> void:
	var sim := _sim([], ["card_sling"], ["bouncer", "server"])
	sim.begin_round()
	sim.targeting.manual_target_id = &""
	sim.preview_damage(6, sim.abilities[0])
	assert_eq(sim.targeting.manual_target_id, &"", "peek records nothing")


func test_the_preview_matches_the_hit() -> void:
	var sim := _sim([], ["card_sling"], ["bouncer"])
	sim.begin_round()
	sim.enemies[0].apply_status(&"vulnerable", 2)
	var shown := sim.preview_damage(6, sim.abilities[0])
	var before := sim.enemies[0].hp
	sim.tray.add(&"spade", 1)
	assert_true(sim.assign_chip(&"spade", 0, 0))
	assert_eq(before - sim.enemies[0].hp, shown)


func test_cards_that_hit_many_say_so() -> void:
	assert_true(AbilityCard.hits_many(_db.get_ability(&"on_a_roll")))
	assert_false(AbilityCard.hits_many(_db.get_ability(&"card_sling")))


# ---- the italic line ----

func test_the_usable_sentence_is_italic_word_by_word() -> void:
	assert_eq(AbilityCard.italicise_usable("Earn a Spade. Usable twice per turn."),
		"Earn a Spade. [i]Usable[/i] [i]twice[/i] [i]per[/i] [i]turn.[/i]")
	assert_eq(AbilityCard.italicise_usable("Deal 5."), "Deal 5.", "other text is untouched")


func test_the_usable_sentence_survives_a_tier_colour() -> void:
	var out := AbilityCard.italicise_usable("Earn a Spade. Usable [color=cyan]twice[/color] per turn.")
	assert_true(out.contains("[i][color=cyan]twice[/color][/i]"))
	assert_true(out.ends_with("[i]turn.[/i]"))


func test_color_up_carries_the_usable_line_at_the_upgrades() -> void:
	assert_true(_db.get_ability(&"color_up", 1).description.contains("Usable"))
	assert_true(_db.get_ability(&"color_up", 2).description.contains("Usable"))
