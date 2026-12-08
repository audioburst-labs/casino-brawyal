class_name RunEffects
extends RefCounted
## Applies run-level effect ops (story choices, combat pending_rewards) to a
## RunState. Returns human-readable summary lines for the UI to show.


const SUITS: Array[StringName] = [&"spade", &"heart", &"club", &"diamond"]


## The sheet prices most story outcomes as "[Encounter Value X n]", so the
## same card is worth more the deeper you take it. Encounter 1 still pays,
## which is why this multiplies rather than using (n - 1).
static func _scaled(effect: Dictionary, run: RunState) -> int:
	return int(effect.get("per_encounter", 0)) * (run.encounter_number() if run != null else 1)


## What a list of effects will actually pay or cost RIGHT NOW, so a card can print
## the final figure instead of the formula (designer, 0.121: "options that give
## coins should show the final amount the player will get"). Fixed-amount and
## per-encounter prices only; a ranged payout has no single figure to show.
static func preview(effects: Array, run: RunState) -> Dictionary:
	var coins := 0
	var hp := 0
	var cost := 0
	var later := 0
	for effect: Dictionary in effects:
		match str(effect.get("op", "")):
			"lose_coins":
				cost += _scaled(effect, run) if effect.has("per_encounter") \
					else int(effect.get("amount", 0))
			"deferred":
				later += int(preview(effect.get("effects", []), run).coins)
			"gain_coins":
				if effect.has("per_encounter"):
					coins += _scaled(effect, run)
				elif effect.has("amount"):
					coins += int(effect.get("amount"))
			"lose_hp":
				hp += _scaled(effect, run) if effect.has("per_encounter") \
					else int(effect.get("amount", 0))
	return {"coins": coins, "hp": hp, "cost": cost, "later": later}


## A choice's summary line with its `{coins}` and `{hp}` filled in for the
## encounter the player is on.
static func summary_text(choice: Dictionary, run: RunState) -> String:
	var figures := preview(choice.get("effects", []), run)
	return str(choice.get("summary", "")) \
		.replace("{coins}", str(figures.coins)).replace("{hp}", str(figures.hp)) \
		.replace("{cost}", str(figures.cost)).replace("{later}", str(figures.later))


static func apply(effects: Array, db: ContentDB, run: RunState,
		rng: RandomNumberGenerator) -> Array[String]:
	var lines: Array[String] = []
	for effect: Dictionary in effects:
		match str(effect.get("op", "")):
			"gain_coins":
				var amount := rng.randi_range(int(effect.get("min", 0)), int(effect.get("max", 0)))
				if effect.has("amount"):
					amount = int(effect.get("amount"))
				if effect.has("per_encounter"):
					amount = _scaled(effect, run)
				run.coins += amount
				lines.append("+%d coins" % amount)
			"lose_coins":
				var cost := _scaled(effect, run) if effect.has("per_encounter") \
					else int(effect.get("amount", 0))
				var loss: int = mini(run.coins, cost)
				run.coins -= loss
				lines.append("-%d coins" % loss)
			"lose_hp":
				var hp_loss := _scaled(effect, run) if effect.has("per_encounter") \
					else int(effect.get("amount", 0))
				run.hp = maxi(1, run.hp - hp_loss)  # story wounds never kill outright
				lines.append("-%d HP" % hp_loss)
			"grant_sticker":
				var suit := StringName(str(effect.get("suit", "random")))
				if suit == &"random":
					suit = SUITS[rng.randi_range(0, SUITS.size() - 1)]
				run.sticker_inventory.append(suit)
				lines.append("Sticker: %s" % String(suit).capitalize())
			"casino_spin":
				# The sheet's note on Lost Soul: the reward IS a pull on the
				# Casino's prize table, so it resolves here rather than routing
				# to the casino screen for a visit the player did not spend.
				lines.append_array(CasinoGame.spin(db, run, rng).lines)
			"heal_pct":
				var heal := int(ceil(run.max_hp * float(effect.get("pct", 0.0))))
				var healed: int = mini(heal, run.max_hp - run.hp)
				run.hp += healed
				lines.append("+%d HP" % healed)
			"gain_max_hp":
				var bonus := int(effect.get("amount", 0))
				run.max_hp += bonus
				run.hp += bonus
				lines.append("+%d max HP" % bonus)
			"grant_relic":
				for i in int(effect.get("count", 1)):
					var relic := StringName(str(effect.get("id", "")))
					if relic == &"" or db.get_relic(relic) == null:
						relic = Rewards.random_unowned_relic(db, run, rng)
					if relic != &"":
						run.relic_ids.append(relic)
						lines.append("Relic: %s" % db.get_relic(relic).name)
					else:
						lines.append("No relics left to find")
			"act_relic":
				# The Suggestion Box: a perk for the rest of this act, gone at its end.
				var perk := StringName(str(effect.get("relic", "")))
				if db.get_relic(perk) != null and not run.relic_ids.has(perk):
					run.relic_ids.append(perk)
					run.act_relics.append(perk)
					lines.append("%s, for the rest of this act" % db.get_relic(perk).name)
			"lose_relic":
				var owned := run.relic_ids.filter(func(id: StringName) -> bool:
					return db.get_relic(id) != null and db.get_relic(id).pool)
				if not owned.is_empty():
					var lost: StringName = owned[rng.randi_range(0, owned.size() - 1)]
					run.relic_ids.erase(lost)
					lines.append("Lost: %s" % db.get_relic(lost).name)
			"lose_max_hp":
				var cut := int(effect.get("amount", 0))
				run.max_hp = maxi(1, run.max_hp - cut)
				run.hp = mini(run.hp, run.max_hp)
				lines.append("-%d max HP" % cut)
			"next_combat":
				# Reply All, the Labelled Lunch: something waiting in the next fight.
				run.next_combat.append((effect.get("add", {}) as Dictionary).duplicate())
			"deferred":
				# Stock Options: paid when the run reaches a stop of this act, at the
				# Encounter Value of the moment it was chosen.
				var locked: Array = []
				for inner: Dictionary in effect.get("effects", []):
					var copy := inner.duplicate()
					if copy.has("per_encounter"):
						copy["amount"] = _scaled(copy, run)
						copy.erase("per_encounter")
					locked.append(copy)
				run.deferred.append({"stop": int(effect.get("stop", 9)), "effects": locked})
			"room_override":
				# The Elevator: every room of the next stop becomes this.
				run.room_override = {"stop": run.stop(), "type": str(effect.get("type", "treasure"))}
			"remove_sticker":
				if run.machine.remove_random_sticker(rng):
					lines.append("A sticker is gone")
			"upgrade_random":
				var upgraded := 0
				for i in int(effect.get("count", 1)):
					var open := run.ability_ids.filter(func(id: StringName) -> bool: return run.can_upgrade(id))
					if open.is_empty():
						break
					var id: StringName = open[rng.randi_range(0, open.size() - 1)]
					run.acquire_ability(id)
					lines.append("%s upgraded" % db.get_ability(id).name)
					upgraded += 1
				if upgraded == 0:
					lines.append("Nothing left to upgrade")
			"remove_ability_pick", "upgrade_pick", "choose_relic", "choose_upgraded_ability":
				pass   # a pick: the screen asks, then `apply_pick`
			var other:
				push_warning("RunEffects: op '%s' has no run-level meaning" % other)
	return lines


# ---- Picks (Act II stories, build 1.35) --------------------------------

const PICK_OPS: Array[String] = [
	"remove_ability_pick", "upgrade_pick", "choose_relic", "choose_upgraded_ability"]


## The first effect in a choice that asks the player to pick, or {}.
static func pick_effect(effects: Array) -> Dictionary:
	for effect: Dictionary in effects:
		if PICK_OPS.has(str(effect.get("op", ""))):
			return effect
	return {}


## What a pick offers: [{"kind": "ability"|"relic", "id", "tier"}], drawn once.
static func pick_options(effect: Dictionary, db: ContentDB, run: RunState,
		rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match str(effect.get("op", "")):
		"remove_ability_pick":
			for id: StringName in run.ability_ids:
				out.append({"kind": "ability", "id": id, "tier": run.ability_tier(id)})
		"upgrade_pick":
			for id: StringName in run.ability_ids:
				if run.can_upgrade(id):
					out.append({"kind": "ability", "id": id, "tier": run.ability_tier(id) + 1})
		"choose_upgraded_ability":
			var pool := Rewards.upgradeable_pool(db, run)
			var count := int(effect.get("from", 3))
			while out.size() < count and not pool.is_empty():
				var index := rng.randi_range(0, pool.size() - 1)
				var id: StringName = pool[index]
				pool.remove_at(index)
				# "Upgraded": a new one arrives at silver, an owned one goes up a tier.
				var tier := mini(ContentDB.MAX_TIER, run.ability_tier(id) + 1 if run.ability_ids.has(id) else 1)
				out.append({"kind": "ability", "id": id, "tier": tier})
		"choose_relic":
			var seen: Array[StringName] = []
			for i in int(effect.get("from", 3)):
				var relic := Rewards.random_unowned_relic(db, run, rng)
				var tries := 0
				while seen.has(relic) and tries < 20:
					relic = Rewards.random_unowned_relic(db, run, rng)
					tries += 1
				if relic == &"" or seen.has(relic):
					break
				seen.append(relic)
				out.append({"kind": "relic", "id": relic, "tier": 0})
	return out


## Applies the option the player picked and returns the line to show.
static func apply_pick(effect: Dictionary, option: Dictionary, db: ContentDB,
		run: RunState) -> String:
	var id := StringName(str(option.get("id", "")))
	match str(effect.get("op", "")):
		"remove_ability_pick":
			run.destroy_ability(id)
			return "%s shredded" % db.get_ability(id).name
		"upgrade_pick":
			run.acquire_ability(id)
			return "%s upgraded" % db.get_ability(id).name
		"choose_upgraded_ability":
			while run.ability_tier(id) < int(option.get("tier", 1)) or not run.ability_ids.has(id):
				var before := run.ability_tier(id) if run.ability_ids.has(id) else -1
				run.acquire_ability(id)
				if run.ability_tier(id) == before:
					break
			return "%s, upgraded" % db.get_ability(id).name
		"choose_relic":
			run.relic_ids.append(id)
			return "Relic: %s" % db.get_relic(id).name
	return ""


## Stock Options: whatever is owed at or before this stop of the act is paid now.
static func pay_deferred(db: ContentDB, run: RunState, rng: RandomNumberGenerator) -> Array[String]:
	var lines: Array[String] = []
	for owed: Dictionary in run.deferred.duplicate():
		if run.stop() >= int(owed.stop):
			run.deferred.erase(owed)
			lines.append_array(apply(owed.effects, db, run, rng))
	return lines


## A choice the player cannot take right now is not offered (Hot Desking's
## swap needs a relic to give up) or cannot be paid (Time Out's purchases).
static func choice_available(choice: Dictionary, run: RunState) -> bool:
	match str(choice.get("requires", "")):
		"relic":
			for id: StringName in run.relic_ids:
				if not run.act_relics.has(id) and id != &"energy_drink":
					return true
			return false
		"sticker":
			return not run.machine.stickered_slots().is_empty()
		"abilities":
			return run.ability_ids.size() > 1
		"upgradeable":
			return run.ability_ids.any(func(id: StringName) -> bool: return run.can_upgrade(id))
		"coins":
			return run.coins >= int(preview(choice.get("effects", []), run).cost)
	return true
