class_name RunBot
extends RefCounted
## Plays an entire seeded run headlessly: random map choices, greedy combats,
## random story picks, sensible shop spending. The balance instrument.


## Returns {finished, won, encounters, coins, hp}.
static func play(db: ContentDB, seed_value: int) -> Dictionary:
	var rng := GameRng.new(seed_value)
	var run := RunState.new()
	var hero := db.get_hero(run.hero_id)
	run.seed_value = seed_value
	run.max_hp = hero.max_hp
	run.hp = hero.max_hp
	for ability_id in hero.starting_abilities:
		run.acquire_ability(ability_id)

	var choice_rng := rng.stream(&"bot")
	# Both acts (build 1.35): the Act I boss heals Ace and opens Act II, and only
	# the last act's boss wins the run.
	while run.stop() <= RunState.ACT_LENGTH:
		RunEffects.pay_deferred(db, run, rng.stream(&"rewards"))
		var options := MapGenerator.next_options(db, run, rng.stream(&"map"))
		var option: Dictionary = options[choice_rng.randi_range(0, options.size() - 1)]
		run.record_visit(option.type, int(option.get("slot", -1)))
		match option.type:
			&"combat", &"elite", &"boss", &"mid_boss":
				if not _play_combat(db, run, rng, option, choice_rng):
					return _result(run, false)
				if option.type == &"boss":
					if run.is_last_act():
						return _result(run, true)
					run.act_complete = true
					run.advance_act()
			&"after_hours":
				_play_after_hours(db, run, rng, choice_rng)
			&"story":
				_play_story(db, run, rng, choice_rng)
			&"rest":
				run.hp = mini(run.max_hp, run.hp + int(ceil(run.max_hp * 0.3)))
			&"treasure":
				var relic := Rewards.random_unowned_relic(db, run, rng.stream(&"rewards"))
				if relic != &"":
					run.relic_ids.append(relic)
			&"casino":
				# Doc v0.120: the player picks one of three games. The bot
				# picks at random so the balance instrument covers all three
				# (patch 0.22).
				_play_casino(db, run, rng, choice_rng)
			&"shop":
				_play_shop(db, run, rng, choice_rng)
	return _result(run, true)


static func _result(run: RunState, won: bool) -> Dictionary:
	return {
		"finished": true,
		"won": won,
		"encounters": run.history.size(),
		"act": run.act,
		"coins": run.coins,
		"hp": run.hp,
	}


static func _play_combat(db: ContentDB, run: RunState, rng: GameRng,
		option: Dictionary, choice_rng: RandomNumberGenerator) -> bool:
	run.process_trash()
	_equip_best(db, run)
	var config := EncounterFactory.combat_config(db, run, rng.stream(&"map"), option)
	config["seed"] = rng.stream(&"combat_seeds").randi()
	run.record_lineup(StringName(str(config.lineup)))
	var sim := CombatSim.new(db, config)
	var won := GreedyBot.play_combat(sim)
	run.next_combat.clear()
	run.settle_relic_charges(sim.relic_charges)
	# A loan's coins landed during the fight, won or lost (0.117); the
	# presenter applies them as they happen, the bot applies them here.
	RunEffects.apply(sim.run_ops, db, run, rng.stream(&"rewards"))
	for spent in sim.relics_spent:
		if not run.spent_relics.has(spent):
			run.spent_relics.append(spent)
	if not won:
		return false
	run.hp = maxi(1, sim.hero.hp)
	RunEffects.apply(sim.pending_rewards, db, run, rng.stream(&"rewards"))
	if AfterHours.settle(run, sim.stats()) == "raise":
		AfterHours.take_raise(db, run, ["relic", "coins"][choice_rng.randi_range(0, 1)],
			rng.stream(&"rewards"))
	if option.type == &"boss" and run.is_last_act():
		return true
	run.coins += Rewards.roll_coins(
		int(config.gold_min), int(config.gold_max), rng.stream(&"rewards"))
	var offers := Rewards.ability_offers(db, run, rng.stream(&"rewards"))
	if not offers.is_empty():
		var taken: Dictionary = offers[choice_rng.randi_range(0, offers.size() - 1)]
		run.acquire_ability(taken.id, int(taken.tier) if not run.ability_ids.has(taken.id) else 0)
	if option.type in [&"elite", &"boss", &"mid_boss"]:
		var relic := Rewards.random_unowned_relic(db, run, rng.stream(&"rewards"))
		if relic != &"":
			run.relic_ids.append(relic)
	return true


## Equips the 6 highest-value owned abilities before each combat.
static func _equip_best(db: ContentDB, run: RunState) -> void:
	var owned := run.ability_ids.filter(
		func(id: StringName) -> bool: return id != run.trash_id)
	# Scored at the tier the run actually owns each one at (v0.19), so an
	# upgraded ability is valued for what it does now, not its base form.
	owned.sort_custom(func(a: StringName, b: StringName) -> bool:
		var score_a := GreedyBot._score(db.get_ability(a, run.ability_tier(a)), 2)
		var score_b := GreedyBot._score(db.get_ability(b, run.ability_tier(b)), 2)
		return score_a > score_b)
	run.equipped_ids.clear()
	for id: StringName in owned.slice(0, RunState.EQUIP_CAP):
		run.equipped_ids.append(id)


static func _play_story(db: ContentDB, run: RunState, rng: GameRng,
		choice_rng: RandomNumberGenerator) -> void:
	var stop := run.current_stop()
	var ids := db.all_story_event_ids(run.act).filter(func(id: StringName) -> bool:
		var limit := db.get_story_event(id).max_stop
		return limit <= 0 or stop <= limit)
	var event := db.get_story_event(ids[choice_rng.randi_range(0, ids.size() - 1)])
	var open: Array[Dictionary] = []
	for choice: Dictionary in event.choices:
		if RunEffects.choice_available(choice, run):
			open.append(choice)
	var chosen: Dictionary = open[choice_rng.randi_range(0, open.size() - 1)]
	var effects: Array = chosen.get("effects", [])
	RunEffects.apply(effects, db, run, rng.stream(&"rewards"))
	# A pick: the bot takes one of what is offered at random, as a player might.
	var pick := RunEffects.pick_effect(effects)
	if not pick.is_empty():
		var options := RunEffects.pick_options(pick, db, run, rng.stream(&"rewards"))
		if not options.is_empty():
			RunEffects.apply_pick(pick, options[choice_rng.randi_range(0, options.size() - 1)], db, run)


static func _play_shop(db: ContentDB, run: RunState, rng: GameRng,
		choice_rng: RandomNumberGenerator) -> void:
	var stock := ShopStock.generate(db, run, rng.stream(&"shop"))
	# Priorities: reels are the core scaling (more chips per spin), then
	# abilities, then a relic with whatever is left.
	var reel: Dictionary = stock.reel
	if reel.available and run.spend(ShopPricing.price(run, int(reel.price))):
		run.machine.add_reel()
	for offer: Dictionary in stock.abilities:
		if run.spend(ShopPricing.price(run, int(offer.price))):
			run.acquire_ability(offer.id)
	for offer: Dictionary in stock.relics:
		if run.spend(ShopPricing.price(run, int(offer.price))):
			run.relic_ids.append(offer.id)
			break
	# One sticker toward spades when affordable, applied to a random slot.
	if not stock.stickers.is_empty():
		var sticker: Dictionary = stock.stickers[0]
		if run.spend(ShopPricing.price(run, int(sticker.price))):
			var machine := run.machine
			var reel_index := choice_rng.randi_range(0, machine.reels.size() - 1)
			var slot_index := choice_rng.randi_range(0,
				machine.reels[reel_index].symbols.size() - 1)
			machine.apply_sticker(reel_index, slot_index, &"spade")


## After Hours (Act II's Casino): filled in with its games.
static func _play_after_hours(db: ContentDB, run: RunState, rng: GameRng,
		choice_rng: RandomNumberGenerator) -> void:
	match choice_rng.randi_range(0, 2):
		0:
			# Works while the deck is still mostly good hours, then clocks out.
			var shift := AfterHours.Overtime.new(run.encounter_number())
			while shift.can_work() and shift.hours < 3:
				shift.work(rng.stream(&"rewards"))
			shift.clock_out(run)
		1:
			for i in 3:
				if AfterHours.pull(db, run, rng.stream(&"rewards")).is_empty():
					break
		_:
			var kpis := AfterHours.KPIS
			AfterHours.sign(run, str(kpis[choice_rng.randi_range(0, kpis.size() - 1)].id))


## One casino visit: the slot machine, the dice game or the relic hunt.
static func _play_casino(db: ContentDB, run: RunState, rng: GameRng,
		choice_rng: RandomNumberGenerator) -> void:
	match choice_rng.randi_range(0, 2):
		0:
			var result := CasinoGame.spin(db, run, rng.stream(&"rewards"))
			while not result.is_empty() and result.free_respin:
				result = CasinoGame.spin(db, run, rng.stream(&"rewards"))
		1:
			# Rolls while a 6 could not bust it, which is how a careful player
			# reads the table.
			var dice := DiceGame.new()
			while dice.can_roll() and dice.total() + 6 <= DiceGame.TARGET:
				dice.roll(rng.stream(&"rewards"))
			if dice.can_cash_out():
				dice.cash_out(run)
		_:
			var hunt := RelicHunt.build(db, run, rng.stream(&"rewards"))
			hunt.shuffle(rng.stream(&"rewards"))
			hunt.reveal(choice_rng.randi_range(0, RelicHunt.CARDS - 1))
			hunt.claim(db, run)
