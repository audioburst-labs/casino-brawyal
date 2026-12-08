class_name AfterHours
extends RefCounted
## After Hours (Act II's Casino, build 1.35): "Everyone else went home. Pick
## one way to spend the night." Three games, pure logic; the screen draws them.
##
## Every number runs on the Encounter Value (11 to 20 in Act II), which is how
## they stay about half as rich again as the Act I Casino with more at risk.

# ---- Overtime: work an hour at a time, clock out before the boss notices ----

const OVERTIME_HOURS := 6
const PAY_PER_ENCOUNTER := 3          # coins per hour: Encounter Value x 3
const PRODUCTIVE_CARDS := 6
const SPILL_CARDS := 2
const MAX_BURNOUT := 3                # Weak at the start of the next fight

enum Card { NONE, PRODUCTIVE, SPILL, BOSS }


class Overtime:
	extends RefCounted
	var hours := 0
	var pay := 0
	var hp_lost := 0
	var done := false
	var caught := false
	var last: Card = Card.NONE
	var _ev := 1

	func _init(encounter_value: int) -> void:
		_ev = maxi(1, encounter_value)

	func hourly_pay() -> int:
		return PAY_PER_ENCOUNTER * _ev

	## A coffee spill costs half the Encounter Value in health, rounded down.
	func spill_hp() -> int:
		return maxi(1, _ev / 2)

	## The boss card count grows with every hour worked.
	func boss_cards() -> int:
		return 1 + hours

	func can_work() -> bool:
		return not done and hours < OVERTIME_HOURS

	## Draws the Shift Report for one more hour.
	func work(rng: RandomNumberGenerator) -> Card:
		if not can_work():
			return Card.NONE
		var roll := rng.randi_range(0, PRODUCTIVE_CARDS + SPILL_CARDS + boss_cards() - 1)
		if roll >= PRODUCTIVE_CARDS + SPILL_CARDS:
			last = Card.BOSS
			caught = true
			done = true
			pay = pay / 2
			return last
		last = Card.SPILL if roll >= PRODUCTIVE_CARDS else Card.PRODUCTIVE
		hours += 1
		pay += hourly_pay()
		if last == Card.SPILL:
			hp_lost += spill_hp()
		if hours >= OVERTIME_HOURS:
			done = true
		return last

	func burnout() -> int:
		return mini(hours, MAX_BURNOUT)

	## Pays out and books the Burnout for the next fight. Overtime never kills.
	func clock_out(run: RunState) -> void:
		done = true
		run.coins += pay
		run.hp = maxi(1, run.hp - hp_lost)
		if burnout() > 0:
			run.next_combat.append({"op": "hero_status", "status": "weak", "stacks": burnout()})


# ---- The Playtest Lab: a gacha with a pity that lasts the whole run ----

const PULL_COST_PER_ENCOUNTER := 4
const PITY_PULLS := 10
const LEGENDARY_CHANCE := 0.05
const RARE_CHANCE := 0.25


static func pull_cost(run: RunState) -> int:
	return PULL_COST_PER_ENCOUNTER * run.encounter_number()


static func can_pull(run: RunState) -> bool:
	return run.coins >= pull_cost(run)


## One pull. Returns {"tier": "common"|"rare"|"legendary", "line": text,
## "relic": id, "ability": id, "suit": suit}, or {} when it cannot be paid.
static func pull(db: ContentDB, run: RunState, rng: RandomNumberGenerator) -> Dictionary:
	if not can_pull(run):
		return {}
	run.coins -= pull_cost(run)
	run.gacha_pity += 1
	var roll := rng.randf()
	if run.gacha_pity >= PITY_PULLS or roll < LEGENDARY_CHANCE:
		var relic := Rewards.random_unowned_relic(db, run, rng)
		if relic != &"":
			run.gacha_pity = 0
			run.relic_ids.append(relic)
			return {"tier": "legendary", "relic": relic, "line": db.get_relic(relic).name}
	if roll < LEGENDARY_CHANCE + RARE_CHANCE:
		var upgradeable := run.ability_ids.filter(func(id: StringName) -> bool:
			return run.can_upgrade(id))
		if not upgradeable.is_empty():
			var id: StringName = upgradeable[rng.randi_range(0, upgradeable.size() - 1)]
			run.acquire_ability(id)
			return {"tier": "rare", "ability": id,
				"line": "%s upgraded" % db.get_ability(id).name}
	var suit: StringName = RunEffects.SUITS[rng.randi_range(0, RunEffects.SUITS.size() - 1)]
	run.sticker_inventory.append(suit)
	return {"tier": "common", "suit": suit, "line": "%s Sticker" % String(suit).capitalize()}


static func pulls_to_pity(run: RunState) -> int:
	return maxi(1, PITY_PULLS - run.gacha_pity)


# ---- Self-Assessment: set a goal for the next fight ----

const RAISE_PER_ENCOUNTER := 10
const WRITE_UP_PER_ENCOUNTER := 5

const KPIS: Array[Dictionary] = [
	{"id": "fast", "title": "Win within 4 turns", "note": "Speed is a value we share.", "turns": 4},
	{"id": "unhurt", "title": "Lose under 10 health", "note": "Protect company assets. You are one.", "hp": 10},
	{"id": "busy", "title": "Play 8 abilities", "note": "Busy is the new productive.", "abilities": 8},
]


static func kpi(id: String) -> Dictionary:
	for entry: Dictionary in KPIS:
		if entry.id == id:
			return entry
	return {}


static func sign(run: RunState, id: String) -> void:
	run.kpi = {"kpi": id}


## Did the fight meet it? `stats` is CombatSim.stats(): rounds, hp_lost, abilities.
static func met(id: String, stats: Dictionary) -> bool:
	var goal := kpi(id)
	if goal.has("turns"):
		return int(stats.get("rounds", 99)) <= int(goal.turns)
	if goal.has("hp"):
		return int(stats.get("hp_lost", 999)) < int(goal.hp)
	if goal.has("abilities"):
		return int(stats.get("abilities", 0)) >= int(goal.abilities)
	return false


## A won fight settles the KPI. A miss is a Write-Up at once (coins and -1
## Strength in the fight after); a hit leaves a Raise waiting for the player
## to take as a relic or coins (`take_raise`). Returns "raise", "write_up" or "".
static func settle(run: RunState, stats: Dictionary) -> String:
	var id := str(run.kpi.get("kpi", ""))
	if id == "" or run.kpi.has("raise"):
		return ""
	var value := run.history.size()      # the fight just played
	if met(id, stats):
		run.kpi = {"kpi": id, "raise": RAISE_PER_ENCOUNTER * value}
		return "raise"
	run.kpi = {}
	run.coins -= mini(run.coins, WRITE_UP_PER_ENCOUNTER * value)
	run.next_combat.append({"op": "hero_status", "status": "strength", "stacks": -1})
	return "write_up"


static func raise_waiting(run: RunState) -> bool:
	return run.kpi.has("raise")


## "relic" or "coins". With no relic left to find, the Raise is the coins.
static func take_raise(db: ContentDB, run: RunState, choice: String,
		rng: RandomNumberGenerator) -> String:
	if not raise_waiting(run):
		return ""
	var coins := int(run.kpi.raise)
	run.kpi = {}
	if choice == "relic":
		var relic := Rewards.random_unowned_relic(db, run, rng)
		if relic != &"":
			run.relic_ids.append(relic)
			return db.get_relic(relic).name
	run.coins += coins
	return "+%d coins" % coins
