class_name CombatSim
extends RefCounted
## The combat rules engine. Pure logic: no Nodes, no awaits, no UI.
## Every state change appends a CombatEvent; presenters drain and animate them.
##
## Round flow:
##   begin_round()      ROUND_START -> ASSIGNMENT (hero turn start: buffs tick,
##                      passives fire, intents shown, machine spun)
##   assign_chip()...   fills ability sockets; full abilities fire immediately
##   end_assignment()   hero turn end (debuffs tick), discards tray, runs the
##                      enemy phase — each enemy ticks its own buffs before it
##                      acts and its own debuffs after — then returns to
##                      ROUND_START (or ENDED on win/loss)

## CHOICE is the doc's "Options In Combat": the round pauses after the intents
## are shown, the presenter dims the field and offers the player a decision,
## and `choose()` resumes the round start (patch 0.22).
enum Phase { ROUND_START, CHOICE, ASSIGNMENT, ENDED }

const MAX_ENEMIES := 4      # patch 0.13: the field holds at most 4 fighters
## Sheet v0.123 (patch 0.125): the knuckles give 20%, the keychain 5%.
const EMBLEM_MULTIPLIER := 1.2
const LUCKY_FOOT_CHANCE := 0.05
## Signed Policy: the HP a hero who would die survives with, once per run.
const POLICY_HP := 20
## Rage X: "your next attack deals X bonus damage". The designer's call is that
## the bonus lands on EVERY hit of that attack, so a Rage 10 into a 2x0 move
## deals 20 (patch 0.22).
const RAGE_PER_HIT := true
## Loans are offered on the Loan Shark's 1st, 4th, 7th... round.
const LOAN_FIRST_ROUND := 1

var phase: Phase = Phase.ROUND_START
var round_number := 0

var hero: CombatActor
var enemies: Array[CombatActor] = []
var abilities: Array[AbilityState] = []
var tray := ChipTray.new()
var machine: SlotMachine
var targeting := Targeting.new()
var rng: GameRng
var pending_rewards: Array[Dictionary] = []  # run-level ops for the run layer
var passives: Array = []                     # Defs.AbilityDef fired as passives
var abilities_fired_this_round := 0
## Mighty abilities used this combat, counted before their relics run, so "the
## first one" is the moment it reads 1 (Heavy Hitter's Ring).
var mighty_fired_this_combat := 0
var last_symbols: Array[StringName] = []
var last_payout: Dictionary = {}

var _db: ContentDB
var _brains: Dictionary = {}        # enemy id -> EnemyBrain
var _intents: Dictionary = {}       # enemy id -> move Dictionary
var _intent_ids: Dictionary = {}    # enemy id -> move id (for display refresh)
var _gift_giver: StringName = &""   # who gave the chip, for the arrival animation
## Weak stacks the ability now resolving has put on enemies (Slow Playing reads it:
## Strength follows the Weak the card itself applies, not every Weak on the field).
var weak_applied := 0
## The number of the fight being played, 1 to 10: the loans' "[Encounter Value]".
var encounter_value := 1
var _pending_choice: Dictionary = {}
## Run-level ops that must land NOW rather than when the fight ends (0.117):
## a loan's coins. "Cash Advance should always give coins" - a lost fight
## paid nothing while they sat in pending_rewards. The presenter applies each
## one as its `run_effect` event plays; the bot applies the list afterwards.
var run_ops: Array[Dictionary] = []
var settling_loan := false
var _dmg_mult := 1.0
var _hp_mult := 1.0
var _events: Array[CombatEvent] = []
var _relics: Array = []             # Defs.RelicDef, in acquisition order
var _weak_pct := StatusRules.WEAK_PCT
var _vuln_pct := StatusRules.VULNERABLE_PCT
var _has_dark_emblem := false
var _has_red_emblems := false
var _has_lucky_foot := false
var _has_policy := false
## Relics used up this combat that stay used for the rest of the run (Signed
## Policy). The presenter and the bot copy them onto the run.
var relics_spent: Array[StringName] = []
var _active_ability: AbilityState = null
var _exclusive_lock: AbilityState = null   # set when an exclusive ability fires
var _summon_counter := 0
## Scripted fights (the tutorial): the symbols the machine lands on for the Nth
## spin of the fight, and the move a given enemy kind opens with. Anything
## past the script falls back to the dice, so a scripted fight ends as a normal
## one. `config["scripted_spins"]` is an array of per-spin symbol arrays.
var _scripted_spins: Array = []
var _spin_index := 0
var _first_moves: Dictionary = {}
## Act II (build 1.35). What Ace dealt to enemies and the Block he gained this
## round: the Floor Manager's Quota and Audit read them on his turn.
var hero_damage_this_round := 0
var hero_block_this_round := 0
var abilities_fired_this_combat := 0
var _hero_start_hp := 0
## The run's coins, for the Head of Monetization (it takes them per hit).
var coins_left := 0
var _deaths_seen: Dictionary = {}
## Uses left on a charged relic (the Energy Drink: 5 rounds, carried fight to fight).
var relic_charges: Dictionary = {}


func _init(db: ContentDB, config: Dictionary) -> void:
	_db = db
	rng = GameRng.new(int(config.get("seed", 0)))
	machine = config.get("machine", SlotMachine.new())
	_dmg_mult = float(config.get("dmg_mult", 1.0))
	_hp_mult = float(config.get("hp_mult", 1.0))
	encounter_value = maxi(1, int(config.get("encounter", 1)))
	_scripted_spins = (config.get("scripted_spins", []) as Array).duplicate(true)
	_first_moves = (config.get("first_moves", {}) as Dictionary).duplicate()

	var hero_def := db.get_hero(StringName(str(config.get("hero", "ace"))))
	# The run's ceiling, not the def's (0.117): a raised max HP used to reach
	# the header but never the fighter, so the two readings disagreed.
	var ceiling := int(config.get("hero_max_hp", hero_def.max_hp))
	hero = CombatActor.new(&"hero", hero_def.id, hero_def.name, ceiling, true)
	if config.has("hero_hp"):
		hero.hp = mini(int(config["hero_hp"]), ceiling)

	# Each equipped ability enters at the tier the run owns it at (v0.19).
	var tiers: Dictionary = config.get("ability_tiers", {})
	for ability_id in config.get("abilities", []):
		var id := StringName(str(ability_id))
		abilities.append(AbilityState.new(db.get_ability(id, int(tiers.get(id, 0)))))
		# A triggered passive (Sharp Edge, Chip Tricks) is live from the first
		# round of the fight just by being equipped (designer, 1.23: "even though
		# I haven't played Sharp Edge, whenever I mark I deal an extra 3").
		# Playing it only adds its Active half.
		var equipped := abilities[abilities.size() - 1].def
		if equipped.passive and equipped.passive_trigger != "" and not passives.has(equipped):
			passives.append(equipped)

	for relic_id in config.get("relics", []):
		var relic := db.get_relic(StringName(str(relic_id)))
		if relic == null:
			continue
		_relics.append(relic)
		match relic.id:
			&"jade_knucklers":
				_has_dark_emblem = true
			&"ruby_knuckles":
				_has_red_emblems = true
			&"rabbits_foot_keychain":
				_has_lucky_foot = true
			&"signed_policy":
				# Already used this run: it is carried but does nothing.
				_has_policy = not (config.get("spent_relics", []) as Array).has("signed_policy")

	coins_left = int(config.get("coins", 0))
	_hero_start_hp = hero.hp
	var carried: Dictionary = config.get("relic_charges", {})
	for relic: Defs.RelicDef in _relics:
		if relic.charges > 0:
			relic_charges[relic.id] = int(carried.get(relic.id, carried.get(String(relic.id), relic.charges)))
	for enemy_id in config.get("enemies", []):
		_spawn_enemy(StringName(str(enemy_id)), false)
	_apply_next_combat(config.get("next_combat", []))


func drain_events() -> Array[CombatEvent]:
	var out := _events
	_events = []
	return out


func emit_event(type: StringName, data: Dictionary = {}) -> void:
	_events.append(CombatEvent.new(type, data))
	# Quota and Audit (the Floor Manager) read what Ace did this round.
	if type == &"damage_dealt" and hero != null and data.get("source") == hero.id \
			and data.get("target") != hero.id:
		hero_damage_this_round += int(data.get("amount", 0))
	elif type == &"block_gained" and hero != null and data.get("actor") == hero.id:
		hero_block_this_round += int(data.get("amount", 0))


func weak_pct() -> float:
	return _weak_pct


func vulnerable_pct() -> float:
	return _vuln_pct


## Emblem relics boost abilities whose cost names a matching suit.
func ability_multiplier(ability: AbilityState) -> float:
	if ability == null:
		return 1.0
	var cost := ability.def.cost
	if _has_dark_emblem and (cost.has(&"spade") or cost.has(&"club")):
		return EMBLEM_MULTIPLIER
	if _has_red_emblems and (cost.has(&"heart") or cost.has(&"diamond")):
		return EMBLEM_MULTIPLIER
	return 1.0


func active_ability_multiplier() -> float:
	return ability_multiplier(_active_ability)


## What a damage op's base would deal right now (hero modifiers + emblems,
## before the target's defenses). Used for live numbers on ability cards.
## `vs_target` also runs it through the Vulnerable of the enemy the card would hit
## now (build 1.34, designer: "update vulnerable damage"), the same order the hit
## itself uses; a card that hits several enemies passes false.
func preview_damage(base: int, ability: AbilityState, vs_target := true) -> int:
	var damage := StatusRules.attack_damage(base + hero.status_stacks(&"rage"), hero, _weak_pct)
	damage = int(floor(damage * ability_multiplier(ability) + 0.5))
	if vs_target:
		var target := targeting.peek(enemies)
		if target != null:
			damage = StatusRules.damage_taken(damage, target, _vuln_pct)
	return damage


## What a block op's base would actually grant right now — Frail taxes it
## (patch 0.22: "Block numbers on abilities should be affected by
## buffs/debuffs and show the correct numbers when used").
## The ability currently resolving, for effects that need to read the chips
## that paid for it (Rainbow's two suits, Earn-the-used-chip).
func active_ability() -> AbilityState:
	return _active_ability


## Earn (sheet v0.122): chips arriving in the tray from an ability. Fires the
## "when you Earn" passives - Chip Tricks turns every Earn into Block.
func on_chips_earned(count: int) -> void:
	if count <= 0:
		return
	_fire_triggered_passives("earn")


## Chips arriving in the tray from anywhere (the spin, an Earn, a gift or a break),
## by suit. The Bucklers read it: "When you get a Club Chip, gain 2 Block" (build
## 1.34, designer: they should activate when you earn the same chip too).
var last_gained: Dictionary = {}


func on_chips_gained(gained: Dictionary) -> void:
	if gained.is_empty():
		return
	last_gained = gained
	_fire_relics(&"chips_generated")


## A relic that reads the chips just gained only fires if it is about a suit that
## arrived, so an Earned Spade does not flash the Club Buckler.
func _gained_matches(relic: Defs.RelicDef) -> bool:
	for effect: Dictionary in relic.effects:
		if str(effect.get("op", "")) == "block_per_gained_chip" \
				and int(last_gained.get(StringName(str(effect.get("suit", ""))), 0)) <= 0:
			return false
	return true


## Mark landing on an enemy fires the "when you Mark" passives (Sharp Edge).
func on_enemy_marked(actor: CombatActor) -> void:
	if actor == null:
		return
	_fire_triggered_passives("mark", actor)


## Passives that wait for something to happen rather than for a round to
## start. Re-entrancy is guarded: a triggered passive that Earns or Marks
## again must not fire itself forever.
var _triggering := false


func _fire_triggered_passives(trigger: String, target: CombatActor = null) -> void:
	if _triggering:
		return
	_triggering = true
	for def: Defs.AbilityDef in passives:
		if def.passive_trigger != trigger:
			continue
		emit_event(&"passive_fired", {"ability": def.id})
		EffectInterpreter.execute(def.effects, self, hero,
			target if target != null else targeting.effective_target(enemies))
	_triggering = false


func preview_block(base: int) -> int:
	return StatusRules.block_gained(base, hero)


func begin_round() -> bool:
	if phase != Phase.ROUND_START:
		return false
	round_number += 1
	abilities_fired_this_round = 0
	hero_damage_this_round = 0
	hero_block_this_round = 0
	for ability in abilities:
		if ability.laid_off > 0:
			ability.laid_off -= 1
			if ability.laid_off == 0:
				emit_event(&"ability_rehired", {"ability": ability.def.id})
	_exclusive_lock = null
	# The hero's turn begins: his shield drops and his buffs tick (patch 0.22).
	# Enemies tick their own at their own slot in the enemy phase.
	hero.on_turn_start()
	emit_event(&"turn_started", {"actor": hero.id})
	for ability in abilities:
		ability.uses_this_round = 0
	emit_event(&"round_started", {"round": round_number})
	if round_number == 1:
		_fire_relics(&"combat_started")
	_fire_relics(&"round_started")

	_round_start_passives()
	_intents.clear()
	_intent_ids.clear()
	var shown := []
	for enemy in enemies:
		if not enemy.is_alive():
			continue
		var brain: EnemyBrain = _brains[enemy.id]
		var phase_before := brain.current_phase()
		var move_id := brain.next_move(rng.stream(&"combat"), float(enemy.hp) / enemy.max_hp)
		move_id = _skip_summon_if_full(enemy, move_id)
		move_id = _cursed_move(enemy, move_id)
		if brain.current_phase() != phase_before:
			emit_event(&"enemy_phase", {"actor": enemy.id, "phase": brain.current_phase()})
		_mirror_sturdy(enemy)
		var move: Dictionary = _db.get_enemy(enemy.def_id).moves.get(move_id, {})
		_intents[enemy.id] = move
		_intent_ids[enemy.id] = move_id
		var entry := _build_intent_entry(enemy, move_id)
		shown.append(entry)
	emit_event(&"intents_shown", {"intents": shown})
	_lay_off()
	# Passives fire once the intents are known: Face Reader pays per announced
	# hit (sheet 1.26), and the rest do not care which comes first.
	_fire_passives()

	# An enemy may interrupt here to put a choice to the player (the Loan
	# Shark). The machine is not spun until they have answered.
	if _offer_pending_choice():
		phase = Phase.CHOICE
		return true
	_finish_round_start()
	return true


## The rest of the round start, after any "Options In Combat" decision.
func _finish_round_start() -> void:
	_spin_machine()
	phase = Phase.ASSIGNMENT



func _grant_random_chip(source: StringName, from_actor: StringName = &"") -> void:
	var suit: StringName = ContentDB.SUITS[
		rng.stream(&"combat").randi_range(0, ContentDB.SUITS.size() - 1)]
	tray.add(suit, 1)
	var data := {"suit": suit, "count": 1, "source": source}
	if source == &"gift":
		data["actor"] = _gift_giver
	elif from_actor != &"":
		data["actor"] = from_actor
	emit_event(&"chips_generated", data)
	on_chips_gained({suit: 1})


## Loan passive: "at the start of every 3 rounds, offer 1 of 2 loans".
func _offer_pending_choice() -> bool:
	for enemy in enemies:
		if not enemy.is_alive():
			continue
		var passive: Dictionary = _db.get_enemy(enemy.def_id).passive
		if str(passive.get("type", "")) != "loan":
			continue
		var every := maxi(1, int(passive.get("every_rounds", 3)))
		if (round_number - LOAN_FIRST_ROUND) % every != 0 or round_number < LOAN_FIRST_ROUND:
			continue
		var pool: Array = _db.all_loan_ids().filter(
			func(id: StringName) -> bool: return _loan_offerable(_db.get_loan(id)))
		if pool.is_empty():
			continue
		var offers: Array = []
		var wanted := mini(int(passive.get("offers", 2)), pool.size())
		for i in wanted:
			var index := rng.stream(&"combat").randi_range(0, pool.size() - 1)
			var loan: Defs.LoanDef = _db.get_loan(pool[index])
			pool.remove_at(index)
			offers.append({
				"id": String(loan.id), "title": loan.title, "turns": loan.turns,
				"keywords": loan.keywords.map(func(k: StringName) -> String: return String(k)),
				"reward_text": loan_text(loan.reward_text, loan.reward),
				"penalty_text": loan_text(loan.penalty_text, loan.penalty),
			})
		_pending_choice = {"actor": enemy.id, "kind": "loan", "options": offers}
		emit_event(&"choice_offered", _pending_choice.duplicate(true))
		return true
	return false


## Sheet v0.122: a loan that heals is not offered to a hero on full health —
## it would buy a reward of nothing with a real penalty (patch 0.114).
func _loan_offerable(loan: Defs.LoanDef) -> bool:
	if loan == null:
		return false
	match loan.requires:
		"wounded":
			return hero.hp < hero.max_hp
	return true


## A loan's text with its "{coins}" filled in for the fight being played
## (sheet 1.26: "Gain 3X[Encounter Value] coins"). Other texts pass through.
func loan_text(text: String, effects: Array) -> String:
	if not text.contains("{coins}"):
		return text
	var coins := 0
	for effect: Dictionary in effects:
		if str(effect.get("op", "")) in ["gain_coins", "lose_coins"]:
			coins = int(effect["amount"]) if effect.has("amount") \
				else int(effect.get("per_encounter", 0)) * encounter_value
	return text.replace("{coins}", str(coins))


func pending_choice() -> Dictionary:
	return _pending_choice


## The player picks one of the offered options; its reward lands immediately
## and the round start resumes (doc: "Selecting an option immediately executes
## its corresponding outcome before resuming standard battle progression").
func choose(index: int) -> bool:
	if phase != Phase.CHOICE:
		return false
	var options: Array = _pending_choice.get("options", [])
	if index < 0 or index >= options.size():
		return false
	var loan: Defs.LoanDef = _db.get_loan(StringName(str(options[index].id)))
	_pending_choice = {}
	if loan == null:
		_finish_round_start()
		return true
	settling_loan = true
	EffectInterpreter.execute(loan.reward, self, hero, targeting.effective_target(enemies))
	settling_loan = false
	var penalty_text := loan_text(loan.penalty_text, loan.penalty)
	hero.loans.append({"id": loan.id, "turns_left": loan.turns, "penalty_text": penalty_text})
	emit_event(&"loan_taken", {"loan": loan.id, "title": loan.title,
		"turns": loan.turns, "penalty_text": penalty_text})
	_finish_round_start()
	return true


## Patch 0.13: with all MAX_ENEMIES slots full, summon moves are swapped for
## the enemy's next non-summon move.
func _skip_summon_if_full(enemy: CombatActor, move_id: String) -> String:
	# "If he can't summon, skip the summon ability" (designer, 1.35, for every
	# summoner): the brain moves on to its next move, as if the summon had been
	# played, rather than swapping in some other move.
	var moves: Dictionary = _db.get_enemy(enemy.def_id).moves
	var brain: EnemyBrain = _brains[enemy.id]
	for attempt in 8:
		if moves.get(move_id, {}).get("intent", {}).get("summon", {}).is_empty():
			return move_id
		if _living_count() < MAX_ENEMIES:
			return move_id
		move_id = brain.next_move(rng.stream(&"combat"), float(enemy.hp) / enemy.max_hp)
	return move_id


func _living_count() -> int:
	return enemies.filter(func(e: CombatActor) -> bool: return e.is_alive()).size()


func _build_intent_entry(enemy: CombatActor, move_id: String) -> Dictionary:
	var move: Dictionary = _intents.get(enemy.id, {})
	var intent: Dictionary = move.get("intent", {})
	var entry := {"actor": enemy.id, "move": move_id, "intent": intent}
	# Multistrike and Rage move the announced numbers, so the intent has to
	# show what will actually land (patch 0.22) — and since 0.114 that means
	# the HERO's Vulnerable too. Announcing the pre-Vulnerable figure and then
	# hitting for 50% more is the intent lying about the one number the player
	# plans their whole turn around.
	entry["display_per_hit"] = StatusRules.damage_taken(
		StatusRules.attack_damage(_move_per_hit(enemy, intent), enemy, _weak_pct),
		hero, _vuln_pct)
	entry["display_instances"] = _move_instances(enemy, intent)
	_act_two_intent(enemy, intent, entry)
	if not _db.get_enemy(enemy.def_id).passive.is_empty():
		entry["passive"] = _db.get_enemy(enemy.def_id).passive
		entry["passive_count"] = enemy.passive_counter
	return entry


## Face Reader (sheet 1.26): the hits the enemies have announced for this turn.
## A stunned enemy loses its action and a move that would deal nothing is not a
## hit, so neither counts; Multistrike does.
func incoming_hit_count() -> int:
	var hits := 0
	for enemy in enemies:
		if not enemy.is_alive() or enemy.has_status(&"stun"):
			continue
		var intent: Dictionary = _intents.get(enemy.id, {}).get("intent", {})
		if StatusRules.attack_damage(_move_per_hit(enemy, intent), enemy, _weak_pct) <= 0:
			continue
		hits += _move_instances(enemy, intent)
	return hits


## Instances of damage this move will deal, Multistrike included.
func _move_instances(enemy: CombatActor, intent: Dictionary) -> int:
	var instances := int(intent.get("instances", 0))
	if instances <= 0:
		return 0
	return instances + enemy.status_stacks(&"multistrike")


## Damage per hit, dmg_mult and Rage included.
func _move_per_hit(enemy: CombatActor, intent: Dictionary) -> int:
	var per_hit := int(round(int(intent.get("per_hit", 0)) * _dmg_mult))
	if int(intent.get("instances", 0)) > 0 and RAGE_PER_HIT:
		per_hit += enemy.status_stacks(&"rage")
	return per_hit


## Current intent numbers for one enemy, recomputed with its live statuses —
## the UI refreshes shown damage when buffs/debuffs land (patch 0.13).
func intent_display(enemy_id: StringName) -> Dictionary:
	for enemy in enemies:
		if enemy.id == enemy_id and _intents.has(enemy_id):
			return _build_intent_entry(enemy, str(_intent_ids.get(enemy_id, "")))
	return {}


func set_target(actor_id: StringName) -> void:
	targeting.set_target(actor_id)


func assign_chip(suit: StringName, ability_index: int, slot_index: int) -> bool:
	if phase != Phase.ASSIGNMENT:
		return false
	if ability_index < 0 or ability_index >= abilities.size():
		return false
	var ability := abilities[ability_index]
	if ability.exhausted():
		return false
	if _exclusive_lock != null and ability != _exclusive_lock:
		return false  # e.g. Slow Playing locks the rest of the turn
	if not ability.can_accept(slot_index, suit):
		return false
	if not tray.take(suit, 1):
		return false
	ability.fill(slot_index, suit)
	emit_event(&"chip_assigned",
		{"ability": ability.def.id, "slot": slot_index, "suit": suit})
	_curse_bites(suit)
	if phase == Phase.ENDED:
		return true
	if ability.is_full():
		_fire_ability(ability)
	return true


func unassign_chip(ability_index: int, slot_index: int) -> bool:
	if phase != Phase.ASSIGNMENT:
		return false
	var ability := abilities[ability_index]
	var suit := ability.unfill(slot_index)
	if suit == &"":
		return false
	tray.add(suit, 1)
	emit_event(&"chip_unassigned",
		{"ability": ability.def.id, "slot": slot_index, "suit": suit})
	return true


func end_assignment() -> bool:
	if phase != Phase.ASSIGNMENT:
		return false
	if tray.total() > 0:
		emit_event(&"chips_discarded", {"count": tray.total()})
		tray.discard_all()

	# The hero's turn ends here, BEFORE the enemy phase: his debuffs each
	# covered a full turn of his (patch 0.22).
	hero.tick_turn_end()
	_tick_loans()
	emit_event(&"turn_ended", {"actor": hero.id})
	if phase == Phase.ENDED:
		return true

	_run_enemy_phase()
	if phase == Phase.ENDED:
		return true

	emit_event(&"round_ended", {"round": round_number})
	_fire_relics(&"round_ended")
	phase = Phase.ROUND_START
	return true


## Every point of damage an enemy takes runs through here, so its passive can
## react (patch 0.22). Called by EffectInterpreter right after `damage_dealt`.
## The number an enemy passive starts its countdown at, or -1 for a passive
## that keeps no count. Patch 0.113: the sheet reads "count DOWN all damage
## taken", and the unit wears the number as a permanent buff, ticking to 0.
static func passive_start(passive: Dictionary) -> int:
	match str(passive.get("type", "")):
		"bust":
			return maxi(1, int(passive.get("threshold", 21)))
		"break":
			if str(passive.get("mode", "")) == "death":
				return -1                # the Chip Goblin: nothing to count down
			return maxi(1, int(passive.get("every", 20)))
		"red_tape":
			return maxi(1, int(passive.get("every", 4)))
	return -1


## Every point of damage an enemy takes runs through here, so its passive can
## react (patch 0.22). Called by EffectInterpreter right after `damage_dealt`.
func on_enemy_damaged(actor: CombatActor, hp_lost: int) -> void:
	if actor == null or actor.is_hero or hp_lost <= 0:
		return
	var passive: Dictionary = _db.get_enemy(actor.def_id).passive
	if passive.is_empty():
		return
	if str(passive.get("mode", "")) == "death" or not ["bust", "break"].has(str(passive.get("type", ""))):
		return
	var start := passive_start(passive)
	if str(passive.get("type", "")) == "bust":
		# Dealer (sheet 1.26): "When I reach 21 health, stun me and reduce my
		# Strength to 0." A health threshold now, not a tally of damage, and it
		# happens once. The plaque counts the health left above the line.
		if actor.passive_counter < 0:
			actor.passive_counter = maxi(0, actor.hp + hp_lost - start)
		var above := maxi(0, actor.hp - start)
		if actor.is_alive() and actor.passive_counter > 0 and above <= 0:
			actor.statuses.erase(&"strength")
			actor.apply_status(&"stun", 1)
			emit_event(&"enemy_busted", {"actor": actor.id, "threshold": start})
			emit_event(&"status_applied",
				{"actor": actor.id, "status": &"stun", "stacks": 1})
		actor.passive_counter = above
		emit_event(&"passive_counter", {"actor": actor.id, "value": above})
		return
	if actor.passive_counter < 0:
		actor.passive_counter = start
	var remaining := actor.passive_counter - hp_lost
	match str(passive.get("type", "")):
		"break":
			# Chip Golem: a chip for every 20 health it loses.
			while remaining <= 0:
				remaining += start
				_grant_random_chip(&"break")
	actor.passive_counter = remaining
	emit_event(&"passive_counter", {"actor": actor.id, "value": remaining})


## The loan countdown runs with the hero's own debuffs, at the end of his turn
## (doc: "at the end of each turn, this number is reduced by one").
func _tick_loans() -> void:
	if hero.loans.is_empty():
		return
	var due: Array[Dictionary] = []
	for loan: Dictionary in hero.loans:
		loan.turns_left = int(loan.turns_left) - 1
		emit_event(&"loan_ticked",
			{"loan": loan.id, "turns_left": int(loan.turns_left)})
		if int(loan.turns_left) <= 0:
			due.append(loan)
	for loan: Dictionary in due:
		hero.loans.erase(loan)
		var def: Defs.LoanDef = _db.get_loan(StringName(str(loan.id)))
		if def == null:
			continue
		emit_event(&"loan_due", {"loan": def.id, "title": def.title,
			"penalty_text": loan_text(def.penalty_text, def.penalty)})
		settling_loan = true
		EffectInterpreter.execute(def.penalty, self, hero, null)
		settling_loan = false
		_check_hero_death()
		if phase == Phase.ENDED:
			return


func check_death(actor: CombatActor) -> void:
	if actor.is_alive() or actor.is_hero:
		return
	# Once per unit (Act II: Delegate and Reliant would answer a death twice), and
	# a unit that fled or combined never died at all.
	if actor.gone or _deaths_seen.has(actor.id):
		return
	_deaths_seen[actor.id] = true
	emit_event(&"actor_died", {"actor": actor.id})
	# Break, death mode (sheet v0.123, the Chip Goblin): "When I die, give the
	# player a random Chip."
	var passive: Dictionary = _db.get_enemy(actor.def_id).passive
	if str(passive.get("type", "")) == "break" and str(passive.get("mode", "")) == "death" \
			and actor.passive_counter != -2:
		_grant_random_chip(&"break", actor.id)
		actor.passive_counter = -2           # paid once, however often this is called
	if targeting.manual_target_id == actor.id:
		targeting.manual_target_id = &""
	_fire_relics(&"enemy_killed")
	_on_enemy_death(actor)
	_check_win()


## Every enemy dead or gone: the fight is won.
func _check_win() -> void:
	if phase == Phase.ENDED:
		return
	if enemies.all(func(e: CombatActor) -> bool: return not e.is_alive()):
		# The after-fight relics (Hip Flask) fire BEFORE the win is announced, so
		# their healing is on the event list ahead of the banner and the screen
		# change that follows it.
		_fire_relics(&"combat_won")
		emit_event(&"combat_won", {})
		phase = Phase.ENDED


## Re-spins the machine and adds the payout (Go Again / High Roller).
## No-op once the combat has ended (patch 0.13 crash fix: winning with
## Pay Line must not spin into a dead encounter).
func spin_again() -> void:
	if phase == Phase.ENDED:
		return
	_spin_machine()


func _spin_machine() -> void:
	var forced: Array = []
	if _spin_index < _scripted_spins.size():
		forced = _scripted_spins[_spin_index]
	_spin_index += 1
	var result := machine.spin(rng.stream(&"combat"), forced)
	last_symbols = result.symbols
	last_payout = result.payout
	tray.add_payout(result.payout)
	emit_event(&"spin_resolved", {"symbols": result.symbols, "payout": result.payout})
	_fire_relics(&"spin_resolved")
	on_chips_gained(result.payout)


## `enemies` is ordered from the centre of the field outward: index 0 is the
## slot closest to the middle of the screen, index 3 the furthest. That order
## is also the enemy phase's "left to right" acting order.
func _spawn_enemy(def_id: StringName, announce := true,
		summoner: CombatActor = null, at := -1) -> void:
	var def := _db.get_enemy(def_id)
	var stream := rng.stream(&"combat")
	var hp := int(round(stream.randi_range(def.hp_min, def.hp_max) * _hp_mult))
	var enemy := CombatActor.new(StringName("enemy_%d" % _summon_counter), def.id, def.name, hp)
	enemy.passive_counter = passive_start(def.passive)
	if str(def.passive.get("type", "")) == "bust":
		enemy.passive_counter = maxi(0, hp - enemy.passive_counter)
	_summon_counter += 1
	var slot := _summon_slot(summoner) if at < 0 else mini(at, enemies.size())
	if slot < 0:
		enemies.append(enemy)
	else:
		enemies.insert(slot, enemy)
	_brains[enemy.id] = EnemyBrain.new(def.brain, def.moves)
	if _first_moves.has(String(def.id)):
		_brains[enemy.id].start_with(str(_first_moves[String(def.id)]))
	_evict_outermost_corpse()
	if announce:
		emit_event(&"enemy_summoned",
			{"actor": enemy.id, "def_id": def.id, "name": def.name, "hp": hp,
			"slot": enemies.find(enemy), "summoner": summoner.id if summoner != null else &""})


## Doc "Unit Positioning": a summon takes the nearest empty slot between its
## summoner and the centre of the field; failing that the summoner shifts one
## position further out to make room. An "empty" inner slot is one whose
## occupant is dead — that corpse is cleared away as the new unit takes over.
func _summon_slot(summoner: CombatActor) -> int:
	if summoner == null:
		return -1
	var index := enemies.find(summoner)
	if index < 0:
		return -1
	for inner in range(index - 1, -1, -1):
		if not enemies[inner].is_alive():
			_remove_actor(enemies[inner])
			return inner
	return index  # no inner slot: the summoner is pushed one step outward


## Keeps the field within its MAX_ENEMIES slots by clearing the corpse
## furthest from the centre (living fighters are never displaced).
func _evict_outermost_corpse() -> void:
	while enemies.size() > MAX_ENEMIES:
		var victim: CombatActor = null
		for index in range(enemies.size() - 1, -1, -1):
			if not enemies[index].is_alive():
				victim = enemies[index]
				break
		if victim == null:
			return
		_remove_actor(victim)


func _remove_actor(actor: CombatActor) -> void:
	enemies.erase(actor)
	_brains.erase(actor.id)
	_intents.erase(actor.id)
	_intent_ids.erase(actor.id)
	emit_event(&"actor_removed", {"actor": actor.id})


func _fire_relics(trigger: StringName) -> void:
	for relic: Defs.RelicDef in _relics:
		if relic.trigger != trigger or relic.effects.is_empty():
			continue
		if relic.charges > 0 and int(relic_charges.get(relic.id, 0)) <= 0:
			continue
		if trigger == &"chips_generated" and not _gained_matches(relic):
			continue
		emit_event(&"relic_triggered", {"relic": relic.id})
		EffectInterpreter.execute(relic.effects, self, hero,
			targeting.effective_target(enemies))
		if relic.charges > 0:
			relic_charges[relic.id] = int(relic_charges[relic.id]) - 1
			if int(relic_charges[relic.id]) <= 0:
				relics_spent.append(relic.id)
				emit_event(&"relic_spent", {"relic": relic.id})


func _fire_passives() -> void:
	for def: Defs.AbilityDef in passives:
		# A passive with a trigger waits for that trigger instead (0.115).
		if def.passive_trigger != "":
			continue
		emit_event(&"passive_fired", {"ability": def.id})
		EffectInterpreter.execute(def.effects, self, hero,
			targeting.effective_target(enemies))


func _fire_ability(ability: AbilityState) -> void:
	ability.uses_this_round += 1
	ability.uses_this_combat += 1
	abilities_fired_this_round += 1
	abilities_fired_this_combat += 1
	if ability.def.is_mighty():
		mighty_fired_this_combat += 1
	if ability.def.exclusive:
		_exclusive_lock = ability
	var target := targeting.effective_target(enemies)
	weak_applied = 0
	emit_event(&"ability_fired", {"ability": ability.def.id, "target": target.id if target else &""})
	if ability.def.passive:
		if not passives.has(ability.def):
			passives.append(ability.def)
		emit_event(&"passive_gained", {"ability": ability.def.id})
		# It pays on the turn you play it as well as at every round start
		# after (patch 0.113, designer's call). "At the start of your turn" —
		# you are ON your turn; spending two chips for nothing read as broken
		# math, which is what the Face Reader note was about.
		#
		# A TRIGGERED passive (Chip Tricks, Sharp Edge) is different: it has an
		# active half that runs now, and its passive half waits for the trigger.
		_active_ability = ability
		if ability.def.passive_trigger == "":
			# Most start-of-turn passives pay now as well; Face Reader waits for the
			# next turn start (`proc_on_play`, designer 1.29).
			if ability.def.proc_on_play:
				EffectInterpreter.execute(ability.def.effects, self, hero, target)
		else:
			EffectInterpreter.execute(ability.def.active_effects, self, hero, target)
		_active_ability = null
	else:
		_active_ability = ability
		var bonus := ability.bonus_active()
		if bonus and ability.def.bonus_mode == "replace":
			EffectInterpreter.execute(ability.def.bonus_effects, self, hero, target)
		else:
			EffectInterpreter.execute(ability.def.effects, self, hero, target)
			if bonus:
				EffectInterpreter.execute(ability.def.bonus_effects, self, hero, target)
		_active_ability = null
	# Relics that answer "when you use an ability" (0.128). The ability is still
	# the active one, so "used" chips and Mighty are readable; its sockets clear after.
	_active_ability = ability
	_fire_relics(&"ability_activated")
	_active_ability = null
	ability.clear()
	_red_tape()


func _run_enemy_phase() -> void:
	for enemy in enemies.duplicate():  # summons during the phase act next round
		if not enemy.is_alive():
			continue
		# Its own turn: block drops and buffs tick, it acts, then its debuffs
		# tick — so a Stun is spent by the very action it skipped (patch 0.22).
		enemy.on_turn_start()
		emit_event(&"turn_started", {"actor": enemy.id})
		if enemy.has_status(&"stun"):
			emit_event(&"enemy_move", {"actor": enemy.id, "skipped": true})
			enemy.tick_turn_end()
			emit_event(&"turn_ended", {"actor": enemy.id})
			continue
		_execute_move(enemy, true)
		if phase == Phase.ENDED:
			return
		if enemy.is_alive():
			enemy.tick_turn_end()
			emit_event(&"turn_ended", {"actor": enemy.id})


func _execute_move(enemy: CombatActor, allow_encore: bool) -> void:
	var move: Dictionary = _intents.get(enemy.id, {})
	var intent: Dictionary = move.get("intent", {})

	_mirror_sturdy(enemy)
	emit_event(&"enemy_move", {"actor": enemy.id, "skipped": false})

	if _act_two_move(enemy, intent):
		return

	# Absorb (sheet v0.120): "remove all chips placed on abilities."
	if intent.get("absorb", false):
		var taken := 0
		for ability in abilities:
			for slot in ability.filled.size():
				if ability.filled[slot] != &"":
					taken += 1
			ability.clear()
		emit_event(&"chips_absorbed", {"actor": enemy.id, "count": taken})

	if int(intent.get("self_block", 0)) > 0:
		# Sturdy raises an enemy's own Block too ("Increase Block gained by X").
		var shield := StatusRules.block_gained(int(intent.get("self_block")), enemy)
		enemy.gain_block(shield)
		emit_event(&"block_gained", {"actor": enemy.id, "amount": shield})

	# Gift X (sheet 1.26): the chips are handed over RIGHT NOW. On an enemy's
	# turn that is after the hero's tray was discarded, and the tray carries
	# over into the next round, so they are waiting for the next turn.
	for i in int(intent.get("gift_chips", 0)):
		_gift_giver = enemy.id
		_grant_random_chip(&"gift")

	if int(intent.get("steal_coins", 0)) > 0:
		_take_coins(enemy, int(intent.get("steal_coins")))

	var summon: Dictionary = intent.get("summon", {})
	if not summon.is_empty():
		for i in int(summon.get("count", 1)):
			if _living_count() >= MAX_ENEMIES:
				break  # the field never holds more than 4 (patch 0.13)
			_spawn_enemy(StringName(str(summon.get("enemy", ""))), true, enemy)

	if intent.get("heal_allies", 0) > 0:
		var amount := int(intent.get("heal_allies"))
		for ally in enemies:
			if ally.is_alive():
				ally.heal(amount)
				emit_event(&"healed", {"actor": ally.id, "amount": amount})

	if intent.get("ally_attack_again", false) and allow_encore:
		var others := enemies.filter(func(e: CombatActor) -> bool:
			return e.is_alive() and e.id != enemy.id and _intents.has(e.id))
		if not others.is_empty():
			var chosen: CombatActor = others[rng.stream(&"combat").randi_range(0, others.size() - 1)]
			emit_event(&"encore", {"actor": chosen.id})
			_execute_move(chosen, false)
			if phase == Phase.ENDED:
				return

	var instances := _move_instances(enemy, intent)
	var per_hit := _move_per_hit(enemy, intent)
	for i in instances:
		if not hero.is_alive():
			break
		_hit_hero(enemy, per_hit)
	if instances > 0 and enemy.has_status(&"rage"):
		# "Your NEXT attack deals X bonus damage" — spent by that attack.
		var spent := enemy.status_stacks(&"rage")
		enemy.statuses.erase(&"rage")
		emit_event(&"rage_spent", {"actor": enemy.id, "amount": spent})
	for debuff: Dictionary in intent.get("debuffs", []):
		if not hero.is_alive():
			break
		var status := StringName(str(debuff.get("status", "")))
		var stacks := int(debuff.get("stacks", 1))
		hero.apply_status(status, stacks)
		emit_event(&"status_applied",
			{"actor": hero.id, "status": status, "stacks": stacks})
	for buff: Dictionary in intent.get("self_status", []):
		var status := StringName(str(buff.get("status", "")))
		var stacks := int(buff.get("stacks", 1))
		enemy.apply_status(status, stacks)
		emit_event(&"status_applied",
			{"actor": enemy.id, "status": status, "stacks": stacks})
	_mirror_sturdy(enemy)
	if intent.get("self_heal", 0) > 0:
		var amount := int(intent.get("self_heal"))
		enemy.heal(amount)
		emit_event(&"healed", {"actor": enemy.id, "amount": amount})

	_check_hero_death()


func _hit_hero(enemy: CombatActor, base: int) -> void:
	var damage := StatusRules.attack_damage(base, enemy, _weak_pct)
	damage = StatusRules.damage_taken(damage, hero, _vuln_pct)
	if _has_lucky_foot and rng.stream(&"combat").randf() < LUCKY_FOOT_CHANCE:
		emit_event(&"damage_negated", {"source": enemy.id, "target": hero.id, "amount": damage})
		return
	var hp_lost := hero.take_damage(damage)
	emit_event(&"damage_dealt", {
		"source": enemy.id, "target": hero.id,
		"amount": damage, "hp_lost": hp_lost,
		"blocked": hero.last_absorbed,
	})
	if hp_lost > 0:
		_microtransaction(enemy)


## The hero dies like anyone else: `actor_died` first, so the presenter can
## play the death animation on the same beat as the killing blow, and only
## then `combat_lost` (patch 0.19 — the defeat banner used to land while Ace
## was still standing, because he never got a death event at all).
func _check_hero_death() -> void:
	if not hero.is_alive() and phase != Phase.ENDED and _has_policy:
		# Signed Policy (sheet v0.123): once per run, a blow that would kill
		# leaves Ace standing on 20 HP instead.
		_has_policy = false
		relics_spent.append(&"signed_policy")
		hero.hp = mini(POLICY_HP, hero.max_hp)
		emit_event(&"relic_triggered", {"relic": &"signed_policy"})
		emit_event(&"relic_spent", {"relic": &"signed_policy"})
		emit_event(&"healed", {"actor": hero.id, "amount": hero.hp})
		return
	if hero.is_alive() or phase == Phase.ENDED:
		return
	emit_event(&"actor_died", {"actor": hero.id})
	emit_event(&"combat_lost", {})
	phase = Phase.ENDED


# ---- Act II (build 1.35) -------------------------------------------------


## The fight in numbers, for Self-Assessment's KPI (After Hours).
func stats() -> Dictionary:
	return {"rounds": round_number, "abilities": abilities_fired_this_combat,
		"hp_lost": maxi(0, _hero_start_hp - hero.hp), "relic_charges": relic_charges.duplicate()}


## A story's promise for this fight (Reply All, the Labelled Lunch), from the
## run: statuses on every enemy or on Ace, or one more enemy in the line.
func _apply_next_combat(ops: Array) -> void:
	# Extra enemies first, so "all enemies start with..." includes Derek.
	var ordered: Array = ops.filter(func(op: Dictionary) -> bool: return op.get("op") == "extra_enemy")
	ordered.append_array(ops.filter(func(op: Dictionary) -> bool: return op.get("op") != "extra_enemy"))
	for op: Dictionary in ordered:
		match str(op.get("op", "")):
			"enemy_status":
				for enemy in enemies:
					enemy.apply_status(StringName(str(op.status)), int(op.get("stacks", 1)))
			"hero_status":
				hero.apply_status(StringName(str(op.status)), int(op.get("stacks", 1)))
			"extra_enemy":
				if _living_count() >= MAX_ENEMIES:
					continue
				_spawn_enemy(StringName(str(op.enemy)), false)
				if op.has("name"):
					enemies[-1].display_name = str(op.name)


func _passive_of(actor: CombatActor) -> Dictionary:
	return _db.get_enemy(actor.def_id).passive


func _passive_type(actor: CombatActor) -> String:
	return str(_passive_of(actor).get("type", ""))


func _every(passive: Dictionary) -> bool:
	var every := maxi(1, int(passive.get("every_rounds", 1)))
	return (round_number - 1) % every == 0


## Scope Creep (the Project Manager): a Ticket every 2 rounds, from round 1,
## while there is room. Spawned before the intents, so it shows its own.
func _round_start_passives() -> void:
	for enemy: CombatActor in enemies.duplicate():
		if not enemy.is_alive() or _passive_type(enemy) != "scope_creep":
			continue
		var passive := _passive_of(enemy)
		if not _every(passive):
			continue
		if _living_count() < MAX_ENEMIES:
			_spawn_enemy(StringName(str(passive.get("ticket", "ticket"))), true, enemy)
		else:
			# "When I can't summon, gain 3 Strength instead." (sheet 1.34)
			var stacks := int(passive.get("strength", 3))
			enemy.apply_status(&"strength", stacks)
			emit_event(&"status_applied", {"actor": enemy.id, "status": &"strength", "stacks": stacks})


## Cursed Slot (the Prototype): a suit is raffled each round and decides the move.
func _cursed_move(enemy: CombatActor, move_id: String) -> String:
	if _passive_type(enemy) != "cursed_slot":
		return move_id
	enemy.curse = ContentDB.SUITS[rng.stream(&"combat").randi_range(0, ContentDB.SUITS.size() - 1)]
	return str((_passive_of(enemy).get("moves", {}) as Dictionary).get(String(enemy.curse), move_id))


## Placing a chip of a cursed suit hurts Ace, once per Prototype holding it.
func _curse_bites(suit: StringName) -> void:
	for enemy in enemies:
		if not enemy.is_alive() or enemy.curse != suit or _passive_type(enemy) != "cursed_slot":
			continue
		var curse_damage := int(round(int(_passive_of(enemy).get("damage", 2)) * _dmg_mult))
		var hp_lost: int = hero.take_damage(curse_damage)
		emit_event(&"damage_dealt", {"source": enemy.id, "target": hero.id,
			"amount": curse_damage, "hp_lost": hp_lost,
			"blocked": hero.last_absorbed, "curse": suit})
		_check_hero_death()
		if phase == Phase.ENDED:
			return


## Layoffs (the HR Director): every 3 rounds from round 1, one equipped ability
## takes no chips for 2 rounds. Chips already on it stay.
func _lay_off() -> void:
	for enemy in enemies:
		if not enemy.is_alive() or _passive_type(enemy) != "layoffs":
			continue
		var passive := _passive_of(enemy)
		if not _every(passive):
			continue
		var open := abilities.filter(func(a: AbilityState) -> bool: return a.laid_off <= 0)
		if open.is_empty():
			return
		var chosen: AbilityState = open[rng.stream(&"combat").randi_range(0, open.size() - 1)]
		chosen.laid_off = int(passive.get("rounds", 2))
		emit_event(&"ability_laid_off", {"actor": enemy.id, "ability": chosen.def.id,
			"rounds": chosen.laid_off})


## Red Tape (the Compliance Auditor): every 4th ability Ace plays, Absorb.
func _red_tape() -> void:
	for enemy in enemies:
		if not enemy.is_alive() or _passive_type(enemy) != "red_tape":
			continue
		enemy.passive_counter -= 1
		if enemy.passive_counter <= 0:
			var taken := 0
			for ability in abilities:
				for slot in ability.filled.size():
					if ability.filled[slot] != &"":
						taken += 1
				ability.clear()
			emit_event(&"chips_absorbed", {"actor": enemy.id, "count": taken})
			# "At 4, Absorb and gain 1 Strength." (sheet 1.34)
			enemy.apply_status(&"strength", 1)
			emit_event(&"status_applied", {"actor": enemy.id, "status": &"strength", "stacks": 1})
			enemy.passive_counter = passive_start(_passive_of(enemy))
		emit_event(&"passive_counter", {"actor": enemy.id, "value": enemy.passive_counter})


func _living_tickets(owner: CombatActor) -> int:
	var ticket := StringName(str(_passive_of(owner).get("ticket", "ticket")))
	return enemies.filter(func(e: CombatActor) -> bool:
		return e.is_alive() and e.def_id == ticket).size()


## Microtransactions (the Head of Monetization): per hit that costs Ace health,
## he loses coins and it heals; with no coins left it gains Strength instead.
func _microtransaction(enemy: CombatActor) -> void:
	if _passive_type(enemy) != "microtransactions":
		return
	var passive := _passive_of(enemy)
	if coins_left > 0:
		_take_coins(enemy, int(passive.get("coins", 20)))
		var amount := int(passive.get("heal", 0))
		if amount > 0:
			enemy.heal(amount)
			emit_event(&"healed", {"actor": enemy.id, "amount": amount})
	else:
		var stacks := int(passive.get("strength", 1))
		enemy.apply_status(&"strength", stacks)
		emit_event(&"status_applied", {"actor": enemy.id, "status": &"strength", "stacks": stacks})


## Coins the enemy takes from Ace's purse, as many as there are. The Head of
## Monetization keeps the tally and pays it back when it dies (sheet 1.34).
func _take_coins(enemy: CombatActor, wanted: int) -> void:
	var take := mini(coins_left, wanted)
	if take <= 0:
		return
	coins_left -= take
	enemy.coins_held += take
	var landing := {"op": "lose_coins", "amount": take}
	run_ops.append(landing)
	emit_event(&"run_effect", landing.duplicate())


## Quota X / Audit X (the Floor Manager): the requirement rises 1 per 2 Strength
## and the penalty 1 per Strength (designer, 1.35).
func quota_terms(enemy: CombatActor, terms: Dictionary) -> Vector2i:
	var strength := enemy.status_stacks(&"strength")
	return Vector2i(int(terms.get("need", 0)) + strength / 2,
		int(terms.get("penalty", 0)) + strength)


## The moves only Act II has. True when the move is over (the unit died or left).
func _act_two_move(enemy: CombatActor, intent: Dictionary) -> bool:
	if int(intent.get("self_damage", 0)) > 0:
		var amount := int(intent.self_damage)
		var hp_lost: int = enemy.take_damage(amount)
		emit_event(&"damage_dealt", {"source": enemy.id, "target": enemy.id,
			"amount": amount, "hp_lost": hp_lost, "blocked": enemy.last_absorbed})
		check_death(enemy)
		if not enemy.is_alive():
			return true
	var combine: Dictionary = intent.get("combine", {})
	if not combine.is_empty():
		var partner := _combine_partner(enemy, combine)
		if partner != null:
			var at := mini(enemies.find(partner), enemies.find(enemy))
			enemy.gone = true
			partner.gone = true
			emit_event(&"enemies_combined", {"actors": [partner.id, enemy.id],
				"into": StringName(str(combine.into))})
			_remove_actor(partner)
			_remove_actor(enemy)
			_spawn_enemy(StringName(str(combine.into)), true, null, at)
			return true
	if intent.get("flee", false):
		enemy.gone = true
		emit_event(&"enemy_fled", {"actor": enemy.id})
		_remove_actor(enemy)
		_check_win()
		return true
	for kind: String in ["quota", "audit"]:
		var terms: Dictionary = intent.get(kind, {})
		if terms.is_empty():
			continue
		var t := quota_terms(enemy, terms)
		var done := hero_damage_this_round if kind == "quota" else hero_block_this_round
		var met := done >= t.x
		emit_event(&"quota_checked", {"actor": enemy.id, "kind": kind, "need": t.x,
			"done": done, "met": met})
		if not met:
			var damage := StatusRules.damage_taken(t.y, hero, _vuln_pct)
			var hp_lost: int = hero.take_damage(damage)
			emit_event(&"damage_dealt", {"source": enemy.id, "target": hero.id,
				"amount": damage, "hp_lost": hp_lost, "blocked": hero.last_absorbed})
			_check_hero_death()
	return false


func _combine_partner(enemy: CombatActor, combine: Dictionary) -> CombatActor:
	var with := StringName(str(combine.get("with", "")))
	for other in enemies:
		if other != enemy and other.is_alive() and other.def_id == with:
			return other
	return null


## What happens when an enemy dies: its allies answer first (Reliant, Delegate,
## Shareholder Value, Eager to Please), then the dead one splits (Wake Up!),
## so the two new units do not count as allies who saw it die.
func _on_enemy_death(actor: CombatActor) -> void:
	var own := _passive_of(actor)
	var own_type := str(own.get("type", ""))
	if own_type == "microtransactions" and actor.coins_held > 0:
		# "Gain the coins when I die."
		var back := {"op": "gain_coins", "amount": actor.coins_held}
		coins_left += actor.coins_held
		actor.coins_held = 0
		run_ops.append(back)
		emit_event(&"run_effect", back.duplicate())
	for ally: CombatActor in enemies.duplicate():
		if ally == actor or not ally.is_alive():
			continue
		if own_type == "eager_to_please":
			_grant_status(ally, own)
		match _passive_type(ally):
			"delegate", "shareholder_value":
				_grant_status(ally, _passive_of(ally))
			"reliant":
				var amount := int(_passive_of(ally).get("damage", 3))
				var hp_lost: int = ally.take_damage(amount)
				emit_event(&"damage_dealt", {"source": actor.id, "target": ally.id,
					"amount": amount, "hp_lost": hp_lost, "blocked": ally.last_absorbed})
				check_death(ally)
	if own_type == "layoffs" and not enemies.any(func(e: CombatActor) -> bool:
			return e.is_alive() and _passive_type(e) == "layoffs"):
		for ability in abilities:
			if ability.laid_off > 0:
				ability.laid_off = 0
				emit_event(&"ability_rehired", {"ability": ability.def.id})
	if own_type == "split" and phase != Phase.ENDED:
		var at := enemies.find(actor)
		var into: Array = own.get("into", [])
		emit_event(&"enemy_split", {"actor": actor.id})
		_remove_actor(actor)
		# The Workstation is seated inward of the Employee, so it acts first and
		# gets its swing in before the two combine (designer, 1.35).
		for index in into.size():
			if _living_count() >= MAX_ENEMIES:
				break
			_spawn_enemy(StringName(str(into[index])), true, null, mini(at + index, enemies.size()))


func _grant_status(target: CombatActor, passive: Dictionary) -> void:
	var status := StringName(str(passive.get("status", "strength")))
	var stacks := int(passive.get("stacks", 1))
	target.apply_status(status, stacks)
	emit_event(&"status_applied", {"actor": target.id, "status": status, "stacks": stacks})
	_mirror_sturdy(target)


## The CEO's Hostile Takeover (sheet): "I have Strength equal to my Sturdy."
## From the second phase on its Strength is kept equal to its Sturdy, whatever
## moved Sturdy (Acquisition, an ally dying, a tick), so the announced hits and
## the real ones both carry it.
func _mirror_sturdy(enemy: CombatActor) -> void:
	if _passive_type(enemy) != "shareholder_value" or not _brains.has(enemy.id):
		return
	var brain: EnemyBrain = _brains[enemy.id]
	if brain.current_phase() < 1:
		return
	var want := enemy.status_stacks(&"sturdy")
	var have := enemy.status_stacks(&"strength")
	if want == have:
		return
	if want > 0:
		enemy.statuses[&"strength"] = want
	else:
		enemy.statuses.erase(&"strength")
	emit_event(&"status_applied", {"actor": enemy.id, "status": &"strength", "stacks": want - have})


## Intent extras the presenter shows: the cursed suit, a Quota's terms, the
## Strength a Project Manager will gain from its Tickets, combine or flee.
func _act_two_intent(enemy: CombatActor, intent: Dictionary, entry: Dictionary) -> void:
	if enemy.curse != &"":
		entry["curse"] = enemy.curse
	for kind: String in ["quota", "audit"]:
		var terms: Dictionary = intent.get(kind, {})
		if terms.is_empty():
			continue
		var t := quota_terms(enemy, terms)
		entry[kind] = {"need": t.x, "penalty": StatusRules.damage_taken(t.y, hero, _vuln_pct),
			"done": hero_damage_this_round if kind == "quota" else hero_block_this_round}
	var combine: Dictionary = intent.get("combine", {})
	if not combine.is_empty():
		entry["combine"] = _combine_partner(enemy, combine) != null
