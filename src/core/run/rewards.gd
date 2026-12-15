class_name Rewards
extends RefCounted
## Reward draws after encounters: coins scale with encounter number,
## ability/relic draws always come from the unowned pool.


## Combat gold comes from the fought lineup's range (capabilities sheet).
static func roll_coins(gold_min: int, gold_max: int, rng: RandomNumberGenerator) -> int:
	if gold_max <= 0:
		return 0
	return rng.randi_range(gold_min, gold_max)


## The doc's "Select 1 out of 3": every ability that still has somewhere to go
## is eligible, owned or not — picking one you already have upgrades it. Gold
## abilities drop out of the pool until they are trashed. "Starter" only means
## Ace begins the run holding the base version; they are offered like any other.
static func ability_choices(db: ContentDB, run: RunState,
		rng: RandomNumberGenerator, count: int = 3) -> Array[StringName]:
	var choices: Array[StringName] = []
	for offer in ability_offers(db, run, rng, count):
		choices.append(offer.id)
	return choices


## Act II's silver offers (designer, patch 1.34): each ability offer has a
## (total encounter number + 5) percent chance to be an ability the hero does
## not own, already at silver tier. "Total" is the run-wide count, the figure
## the Encounter Value uses (11 to 20 in Act II), so the odds climb from 16%
## to 25% as the tower goes up. Act I offers are unchanged.
static func silver_chance_pct(run: RunState) -> int:
	if run.act < 2:
		return 0
	return run.history.size() + 5


## The reward screen's offers: `[{id, tier}]` where `tier` is the tier the
## card is OFFERED at (0 a new base ability, an owned one's next tier, or 1 for
## a silver unowned one). `ability_choices` is the same draw without the tier.
## Each slot rolls the silver chance first and falls back to the ordinary draw
## when no unowned ability is left; no roll is made when the chance is 0, so
## Act I seeds draw exactly as before.
static func ability_offers(db: ContentDB, run: RunState,
		rng: RandomNumberGenerator, count: int = 3) -> Array[Dictionary]:
	var pool := upgradeable_pool(db, run)
	var chance := silver_chance_pct(run)
	var offers: Array[Dictionary] = []
	while offers.size() < count and not pool.is_empty():
		var picked := -1
		if chance > 0 and rng.randi_range(1, 100) <= chance:
			var unowned: Array[int] = []
			for i in pool.size():
				if not run.ability_ids.has(pool[i]):
					unowned.append(i)
			if not unowned.is_empty():
				picked = unowned[rng.randi_range(0, unowned.size() - 1)]
				offers.append({"id": pool[picked], "tier": 1})
		if picked < 0:
			picked = rng.randi_range(0, pool.size() - 1)
			var id := pool[picked]
			offers.append({"id": id, "tier": run.ability_tier(id) + 1 if run.ability_ids.has(id) else 0})
		pool.remove_at(picked)
	return offers


## Abilities switched off by the designer (patch 1.34: Pay Line). They stay in
## the content so an old save holding one still loads, but are never offered.
const DISABLED: Array[StringName] = [&"pay_line"]


## Shared by the reward screen and the shop so the two can never drift.
## Ace's three starting abilities are offered ONLY as upgrades, and only while
## they are still in his loadout: once trashed they never come back (designer,
## patch 1.32; it reverses the 0.19 call that offered them like anything else).
static func upgradeable_pool(db: ContentDB, run: RunState) -> Array[StringName]:
	var pool: Array[StringName] = []
	for id: StringName in db.all_ability_ids():
		if DISABLED.has(id):
			continue
		var def := db.get_ability(id)
		if def != null and def.pool == "starter" and not run.equipped_ids.has(id):
			continue
		if run.can_upgrade(id):
			pool.append(id)
	return pool


## One random unowned relic, or &"" when the pool is exhausted.
static func random_unowned_relic(db: ContentDB, run: RunState,
		rng: RandomNumberGenerator) -> StringName:
	var pool: Array[StringName] = []
	for id: StringName in db.all_relic_ids():
		if not run.relic_ids.has(id):
			pool.append(id)
	if pool.is_empty():
		return &""
	return pool[rng.randi_range(0, pool.size() - 1)]
