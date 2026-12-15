class_name ContentDB
extends RefCounted
## Loads every JSON file under a data root, parses it into Defs classes,
## and validates all cross-references. Fails loudly: the unit test suite
## runs load_all() so malformed content never reaches a build.
##
## File format: {"type": "abilities"|"enemies"|"heroes"|"statuses", "items": [...]}

const SUITS: Array[StringName] = [&"spade", &"club", &"heart", &"diamond"]
const COST_SUITS: Array[StringName] = [&"spade", &"club", &"heart", &"diamond", &"any"]
const KNOWN_OPS: Array[String] = [
	"damage", "apply_status", "gain_block", "heal_pct", "add_chips",
	"convert_chips", "respin_reel", "gain_coins", "grant_relic",
	"lose_hp", "lose_coins", "gain_max_hp",
	"cash_in", "damage_missing_pct", "block_per_enemy",
	"mark_random_unmarked", "block_per_chip", "heal",
	# Sheet v0.122 (patch 0.115):
	"damage_per_ability",     # The River: "for each ability expended this turn"
	"damage_bonus_pct",       # All In: "deal 30% more damage this turn"
	"strength_per_weak",      # Slow Playing: "Strength 1 for each Weak on an enemy" (sheet 1.26)
	"block_per_incoming_hit", # Face Reader: "2 Block per incoming hit this turn" (sheet 1.26)
	"block_per_gained_chip",  # The Bucklers: Block per chip of a suit that just arrived (1.34)
	# Sheet's Story tab (patch 0.116). Run level only: the story screen and
	# the reward layer understand these, `EffectInterpreter` does not.
	"grant_sticker",          # Cheap Tricks: a sticker of a named or random suit
	"casino_spin",            # Lost Soul: one pull on the Casino's prize table
	# Act II's stories (build 1.35), run level too.
	"act_relic",              # The Suggestion Box: a perk for the rest of the act
	"lose_relic",             # Hot Desking: a random owned relic goes
	"lose_max_hp",            # The All-Nighter
	"next_combat",            # Reply All, the Labelled Lunch: waiting in the next fight
	"deferred",               # Stock Options: paid at a later stop of the act
	"room_override",          # The Elevator: every room of the next stop becomes one type
	"remove_sticker",         # The Shredder
	"upgrade_random",         # The All-Nighter
	"remove_ability_pick",    # The Shredder (the player picks)
	"upgrade_pick",           # The All-Nighter (the player picks)
	"choose_relic",           # Hot Desking: 1 of 3
	"choose_upgraded_ability", # Time Out's Something Sweet: 1 of 3, upgraded
]
## Enemy passives (sheet v0.120). These names live in their own namespace —
## `bust` is also an ABILITY id, and the two never meet.
const KNOWN_PASSIVES: Array[String] = [
	"bust", "break", "loan",
	# Act II (sheet, build 1.35):
	"split",              # Dedicated Employee: "Wake Up! When I die, I split."
	"work_addiction",     # Scared Employee: combines with a living Workstation, else flees
	"cursed_slot",        # The Prototype: a raffled suit hurts when placed, and picks its move
	"eager_to_please",    # Unpaid Intern: allies gain Strength when it dies
	"red_tape",           # Compliance Auditor: every Nth ability played, Absorb
	"reliant",            # Team Manager: takes damage when an ally dies
	"layoffs",            # HR Director: an ability is Laid Off every few rounds
	"scope_creep",        # Project Manager: adds Tickets, Strength per living Ticket
	"microtransactions",  # Head of Monetization: every hit takes coins and heals it
	"delegate",           # Floor Manager: Strength when an ally dies
	"shareholder_value",  # The CEO: Sturdy when an ally dies, a second phase at half
]
## Encounter types a Path may offer, and how many encounters a run has.
const KNOWN_ENCOUNTER_TYPES: Array[String] = [
	"combat", "elite", "boss", "story", "rest", "treasure", "casino", "shop",
	"after_hours", "mid_boss"]
const PATH_LENGTH := 10
## Conditions a loan can carry before it may be offered (sheet v0.122).
const KNOWN_LOAN_REQUIREMENTS: Array[String] = ["", "wounded"]
## Everything an enemy move's `intent` may carry. Whitelisted since patch 0.22
## because a typo in an intent extra used to fail silently.
const KNOWN_INTENT_KEYS: Array[String] = [
	"instances", "per_hit", "debuffs", "self_status", "summon", "heal_allies",
	"ally_attack_again", "self_heal", "self_block", "gift_chips", "absorb",
	"steal_coins",   # Head of Monetization: "Steal 50 Coins." (given back when it dies)
	# Act II (build 1.35):
	"self_damage",   # Dedicated Employee: "Take 3 damage."
	"combine",       # Scared Employee: {"with", "into"} merge with a partner into a new unit
	"flee",          # Scared Employee: leave the fight
	"quota",         # Floor Manager: {"need", "penalty"} damage Ace must deal this turn
	"audit",         # Floor Manager: {"need", "penalty"} Block Ace must gain this turn
]
const KNOWN_CONDITIONS: Array[String] = [
	"no_enemy_marked", "enemy_marked", "solo_ability_this_round", "spin_has_triple",
	# Sheet v0.122: Bluff Call and Safe Play both read Weak, and Rainbow reads
	# two different suits independently - which the single `bonus_suit` slot
	# cannot express, so suits became conditions (patch 0.115).
	"target_weak", "target_not_weak", "any_enemy_weak", "no_enemy_weak",
	"socket_has_suit", "socket_lacks_suit",
	# Mighty (0.128): the ability resolving costs 2+ chips; the first such one of
	# the combat; a spin showing 3+ different symbols.
	"mighty_ability", "first_mighty_this_combat", "spin_three_different",
]
## Passive abilities fire at a round start unless they name a trigger.
const KNOWN_PASSIVE_TRIGGERS: Array[String] = ["", "earn", "mark"]
const BOSS_STAGE := 6
## Doc "Ability Upgrades": base, silver, gold. An ability's `tiers` array holds
## the silver and gold entries as SPARSE overrides of the base item.
const MAX_TIER := 2
const TIER_NAMES: Array[String] = ["Base", "Silver", "Gold"]
const KNOWN_TRIGGERS: Array[StringName] = [
	&"combat_started", &"round_started", &"spin_resolved", &"chips_generated",
	&"ability_activated", &"damage_dealt", &"damage_taken", &"enemy_killed",
	&"round_ended", &"combat_won", &"coins_gained", &"shop_entered", &"rest_taken",
]

var errors: Array[String] = []

var _abilities: Dictionary = {}
var _enemies: Dictionary = {}
var _heroes: Dictionary = {}
var _statuses: Dictionary = {}
var _relics: Dictionary = {}
var _lineups: Array[Dictionary] = []
var _loans: Dictionary = {}
var _paths: Array[Dictionary] = []
var _story_events: Dictionary = {}
var _graphs: Dictionary = {}
var _keywords: Dictionary = {}


func load_all(root: String) -> bool:
	errors.clear()
	_abilities.clear()
	_enemies.clear()
	_heroes.clear()
	_statuses.clear()
	_relics.clear()
	_lineups.clear()
	_story_events.clear()
	_paths.clear()
	_loans.clear()
	_graphs.clear()
	_keywords.clear()

	var docs: Array[Dictionary] = []
	_scan_dir(root, docs)

	# Statuses and keywords first: abilities and enemies reference them.
	for doc in docs:
		match doc.get("type"):
			"statuses":
				for item: Dictionary in doc.get("items", []):
					_parse_status(item)
			"keywords":
				for item: Dictionary in doc.get("items", []):
					_parse_keyword(item)
	for doc in docs:
		match doc.get("type"):
			"abilities":
				for item: Dictionary in doc.get("items", []):
					_parse_ability(item)
			"enemies":
				for item: Dictionary in doc.get("items", []):
					_parse_enemy(item)
			"relics":
				for item: Dictionary in doc.get("items", []):
					_parse_relic(item)
	for doc in docs:
		match doc.get("type"):
			"heroes":
				for item: Dictionary in doc.get("items", []):
					_parse_hero(item)
			"lineups":
				for item: Dictionary in doc.get("items", []):
					_parse_lineup(item)
			"events":
				for item: Dictionary in doc.get("items", []):
					_parse_story_event(item)
			"loans":
				for item: Dictionary in doc.get("items", []):
					_parse_loan(item)
			"paths":
				for item: Dictionary in doc.get("items", []):
					_parse_path(item)
			"floor_graphs":
				for item: Dictionary in doc.get("items", []):
					_parse_graph(item)

	_validate_summons()
	_validate_path_graphs()
	return errors.is_empty()


## `tier` is clamped, so a save that outlived a content change still resolves.
func get_ability(id: StringName, tier: int = 0) -> Defs.AbilityDef:
	var variants: Array = _abilities.get(id, [])
	if variants.is_empty():
		return null
	return variants[clampi(tier, 0, variants.size() - 1)]


func get_enemy(id: StringName) -> Defs.EnemyDef:
	return _enemies.get(id)


func get_hero(id: StringName) -> Defs.HeroDef:
	return _heroes.get(id)


func get_status(id: StringName) -> Defs.StatusDef:
	return _statuses.get(id)


func get_keyword(id: StringName) -> Defs.KeywordDef:
	return _keywords.get(id)


func get_relic(id: StringName) -> Defs.RelicDef:
	return _relics.get(id)


func all_ability_ids() -> Array:
	return _abilities.keys()


## The relics that can be found, won or bought. Story relics (the Suggestion
## Box's act-long perks, the Energy Drink) only come from their story.
func all_relic_ids() -> Array:
	return _relics.keys().filter(func(id: StringName) -> bool:
		return (_relics[id] as Defs.RelicDef).pool)


func lineups_for_stage(stage: int, act: int = 1) -> Array[Dictionary]:
	return _lineups.filter(func(l: Dictionary) -> bool:
		return (int(l.act) == act and int(l.stage) == stage
			and not bool(l.get("elite", false)) and not bool(l.get("mid_boss", false))))


## Doc v0.120: an Elite is a fight against a mini-boss, drawn from its own
## pool rather than from the encounter's stage (patch 0.22).
func elite_lineups(act: int = 1) -> Array[Dictionary]:
	return _lineups.filter(func(l: Dictionary) -> bool:
		return int(l.act) == act and bool(l.get("elite", false)))


## Act II's mid-floor fight (the Floor Manager), stop 5 of every route.
func mid_boss_lineups(act: int = 2) -> Array[Dictionary]:
	return _lineups.filter(func(l: Dictionary) -> bool:
		return int(l.act) == act and bool(l.get("mid_boss", false)))


func get_loan(id: StringName) -> Defs.LoanDef:
	return _loans.get(id)


func all_loan_ids() -> Array:
	return _loans.keys()


## In file order, which is the designer's reading order (the codex, 0.121).
func all_keyword_ids() -> Array:
	return _keywords.keys()


func all_status_ids() -> Array:
	return _statuses.keys()


## The doc's six Paths (patch 0.114), in sheet order, for one act.
func all_paths(act: int = 1) -> Array[Dictionary]:
	return _paths.filter(func(p: Dictionary) -> bool: return int(p.act) == act)


## A floor's rooms and corridors (Act II, build 1.35), or {}.
func get_graph(id: StringName) -> Dictionary:
	return _graphs.get(id, {})


func all_lineups(act: int = 1) -> Array[Dictionary]:
	return _lineups.filter(func(l: Dictionary) -> bool: return int(l.act) == act)


## Every lineup of every act (a pinned, resumed fight is looked up here).
func every_lineup() -> Array[Dictionary]:
	return _lineups


func get_story_event(id: StringName) -> Defs.StoryEventDef:
	return _story_events.get(id)


func all_story_event_ids(act: int = 1) -> Array:
	return _story_events.keys().filter(func(id: StringName) -> bool:
		return (_story_events[id] as Defs.StoryEventDef).act == act)


func _scan_dir(path: String, docs: Array[Dictionary]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		errors.append("cannot open data dir: " + path)
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := path.path_join(entry)
		if dir.current_is_dir():
			_scan_dir(full, docs)
		elif entry.ends_with(".json"):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(full))
			if parsed is Dictionary:
				docs.append(parsed)
			else:
				errors.append("invalid JSON: " + full)
		entry = dir.get_next()
	dir.list_dir_end()


func _parse_keyword(item: Dictionary) -> void:
	var keyword := Defs.KeywordDef.new()
	keyword.id = StringName(item.get("id", ""))
	if keyword.id == &"":
		errors.append("keyword with missing id")
		return
	keyword.name = item.get("name", "")
	keyword.text = item.get("text", "")
	_keywords[keyword.id] = keyword


func _parse_status(item: Dictionary) -> void:
	var status := Defs.StatusDef.new()
	status.id = StringName(item.get("id", ""))
	status.name = item.get("name", "")
	status.stack_mode = item.get("stack_mode", "duration")
	# Patch 0.22: buffs tick at their owner's turn start, debuffs at its end.
	status.kind = str(item.get("kind", "debuff"))
	if not ["buff", "debuff"].has(status.kind):
		errors.append("status %s: unknown kind '%s'" % [status.id, status.kind])
	status.description = item.get("description", "")
	if status.id == &"":
		errors.append("status with missing id")
		return
	_statuses[status.id] = status


## One ability becomes MAX_TIER + 1 definitions: the base item, then the base
## merged with each sparse override in `tiers` (doc "Ability Upgrades").
func _parse_ability(item: Dictionary) -> void:
	var base := _build_ability(item, 0)
	if base == null:
		return
	# Each tier is built from a fresh merge, so every tier is its own object.
	# AbilityState holds its def by reference — one shared, mutated def would
	# leak an upgrade into every later run.
	var variants: Array[Defs.AbilityDef] = [base]
	var overrides: Array = item.get("tiers", [])
	if overrides.size() != MAX_TIER:
		errors.append("ability %s: expected %d tier overrides, found %d"
			% [base.id, MAX_TIER, overrides.size()])
	for index in overrides.size():
		if not (overrides[index] is Dictionary):
			errors.append("ability %s: tier %d is not an object" % [base.id, index + 1])
			continue
		var merged: Dictionary = item.duplicate(true)
		var override: Dictionary = overrides[index]
		for key in override:
			merged[key] = override[key]
		merged.erase("tiers")
		var variant := _build_ability(merged, index + 1)
		if variant != null:
			variants.append(variant)
	_abilities[base.id] = variants


func _build_ability(item: Dictionary, tier: int) -> Defs.AbilityDef:
	var ability := Defs.AbilityDef.new()
	ability.id = StringName(item.get("id", ""))
	if ability.id == &"":
		errors.append("ability with missing id")
		return null
	ability.tier = tier
	ability.name = item.get("name", "")
	ability.description = item.get("description", "")
	ability.rarity = item.get("rarity", "common")
	ability.pool = item.get("pool", "reward")

	var context := "ability %s" % ability.id if tier == 0 		else "ability %s (%s)" % [ability.id, TIER_NAMES[tier]]

	for slot: Dictionary in item.get("cost", []):
		var suit := StringName(str(slot.get("suit", "")))
		if not COST_SUITS.has(suit):
			errors.append("%s: unknown suit '%s' in cost" % [context, suit])
		ability.cost.append(suit)
	if ability.cost.is_empty():
		errors.append("%s: empty cost" % context)

	for effect: Dictionary in item.get("effects", []):
		_validate_effect(effect, context)
		ability.effects.append(effect)
	if ability.effects.is_empty():
		errors.append("%s: no effects" % context)

	ability.bonus_suit = StringName(str(item.get("bonus_suit", "")))
	ability.bonus_condition = item.get("bonus_condition", "")
	ability.bonus_mode = item.get("bonus_mode", "extra")
	if ability.bonus_suit != &"" and not SUITS.has(ability.bonus_suit):
		errors.append("%s: unknown bonus_suit '%s'" % [context, ability.bonus_suit])
	for effect: Dictionary in item.get("bonus_effects", []):
		_validate_effect(effect, "%s (bonus)" % context)
		ability.bonus_effects.append(effect)

	ability.per_turn = int(item.get("per_turn", 0))
	ability.per_combat = int(item.get("per_combat", 0))
	ability.passive = bool(item.get("passive", false))
	ability.proc_on_play = bool(item.get("proc_on_play", true))
	ability.passive_trigger = str(item.get("passive_trigger", ""))
	for effect: Dictionary in item.get("active_effects", []):
		_validate_effect(effect, "%s (active)" % context)
		ability.active_effects.append(effect)
	if not KNOWN_PASSIVE_TRIGGERS.has(ability.passive_trigger):
		errors.append("%s: unknown passive_trigger '%s'"
			% [ability.id, ability.passive_trigger])
	ability.exclusive = bool(item.get("exclusive", false))
	for keyword_id in item.get("keywords", []):
		var id := StringName(str(keyword_id))
		if not _keywords.has(id):
			errors.append("%s: unknown keyword '%s'" % [context, id])
		ability.keywords.append(id)
	return ability


func _validate_effect(effect: Dictionary, context: String) -> void:
	var op := str(effect.get("op", ""))
	if not KNOWN_OPS.has(op):
		errors.append("%s: unknown effect op '%s'" % [context, op])
	if op == "apply_status" and not _statuses.has(StringName(str(effect.get("status", "")))):
		errors.append("%s: unknown status '%s'" % [context, effect.get("status", "")])
	if effect.has("condition") and not KNOWN_CONDITIONS.has(str(effect.condition)):
		errors.append("%s: unknown condition '%s'" % [context, effect.condition])
	var needs_suit := ["socket_has_suit", "socket_lacks_suit"]
	if needs_suit.has(str(effect.get("condition", ""))):
		var suit := StringName(str(effect.get("condition_suit", "")))
		if not SUITS.has(suit):
			errors.append("%s: condition %s needs a real condition_suit, got '%s'"
				% [context, effect.condition, effect.get("condition_suit", "")])
	# cash_in carries its own payoff (and its "instead" fallback) since v0.19 —
	# those nested ops go through the same linting as any other.
	for key in ["effects", "else_effects"]:
		for nested in effect.get(key, []):
			if nested is Dictionary:
				_validate_effect(nested, "%s -> %s" % [context, key])
			else:
				errors.append("%s: %s must hold effect dictionaries" % [context, key])


func _parse_relic(item: Dictionary) -> void:
	var relic := Defs.RelicDef.new()
	relic.id = StringName(item.get("id", ""))
	if relic.id == &"":
		errors.append("relic with missing id")
		return
	relic.name = item.get("name", "")
	relic.description = item.get("description", "")
	relic.rarity = item.get("rarity", "common")
	relic.price_min = int(item.get("price_min", 20))
	relic.price_max = int(item.get("price_max", 30))
	relic.pool = bool(item.get("pool", true))
	relic.charges = int(item.get("charges", 0))
	relic.trigger = StringName(str(item.get("trigger", "")))
	if not KNOWN_TRIGGERS.has(relic.trigger):
		errors.append("relic %s: unknown trigger '%s'" % [relic.id, relic.trigger])
	for effect: Dictionary in item.get("effects", []):
		_validate_effect(effect, "relic %s" % relic.id)
		relic.effects.append(effect)
	# Empty effects are allowed: some relics (High Stakes, Emblems, Lucky Foot)
	# are implemented directly in CombatSim rather than as ops.
	_relics[relic.id] = relic


func _parse_enemy(item: Dictionary) -> void:
	var enemy := Defs.EnemyDef.new()
	enemy.id = StringName(item.get("id", ""))
	if enemy.id == &"":
		errors.append("enemy with missing id")
		return
	enemy.name = item.get("name", "")
	enemy.hp_min = int(item.get("hp_min", item.get("hp", 0)))
	enemy.hp_max = int(item.get("hp_max", item.get("hp", 0)))
	enemy.brain = item.get("brain", {})
	enemy.moves = item.get("moves", {})
	enemy.passive = item.get("passive", {})

	if enemy.hp_min <= 0 or enemy.hp_max < enemy.hp_min:
		errors.append("enemy %s: invalid hp range" % enemy.id)
	if enemy.moves.is_empty():
		errors.append("enemy %s: no moves" % enemy.id)
	if not enemy.passive.is_empty():
		var passive_type := str(enemy.passive.get("type", ""))
		if not KNOWN_PASSIVES.has(passive_type):
			errors.append("enemy %s: unknown passive '%s'" % [enemy.id, passive_type])
		for key in ["threshold", "every", "every_rounds", "offers"]:
			if enemy.passive.has(key) and int(enemy.passive[key]) <= 0:
				errors.append("enemy %s: passive %s must be positive" % [enemy.id, key])

	for move_id: String in enemy.moves:
		var move: Dictionary = enemy.moves[move_id]
		var intent: Dictionary = move.get("intent", {})
		for key in intent:
			if not KNOWN_INTENT_KEYS.has(str(key)):
				errors.append("enemy %s move %s: unknown intent key '%s'"
					% [enemy.id, move_id, key])
		for debuff: Dictionary in intent.get("debuffs", []):
			var status := StringName(str(debuff.get("status", "")))
			if not _statuses.has(status):
				errors.append("enemy %s move %s: unknown status '%s'" % [enemy.id, move_id, status])
		for buff: Dictionary in intent.get("self_status", []):
			var status := StringName(str(buff.get("status", "")))
			if not _statuses.has(status):
				errors.append("enemy %s move %s: unknown self status '%s'" % [enemy.id, move_id, status])

	match enemy.brain.get("type", ""):
		"sequence":
			for step in enemy.brain.get("steps", []):
				if not enemy.moves.has(str(step)):
					errors.append("enemy %s: brain step '%s' is not a move" % [enemy.id, step])
		"pair_then":
			for move in (enemy.brain.get("pair", []) as Array) + (enemy.brain.get("then", []) as Array):
				if not enemy.moves.has(str(move)):
					errors.append("enemy %s: pair_then move '%s' is not a move" % [enemy.id, move])
			if (enemy.brain.get("pair", []) as Array).size() != 2:
				errors.append("enemy %s: pair_then needs exactly 2 pair moves" % enemy.id)
		"intro_loop":
			for move in (enemy.brain.get("intro", []) as Array) + (enemy.brain.get("loop", []) as Array):
				if not enemy.moves.has(str(move)):
					errors.append("enemy %s: intro_loop move '%s' is not a move" % [enemy.id, move])
			if (enemy.brain.get("loop", []) as Array).is_empty():
				errors.append("enemy %s: intro_loop needs loop moves" % enemy.id)

	_enemies[enemy.id] = enemy


## Summons reference other enemies, so this runs after all enemies are parsed.
func _validate_summons() -> void:
	for enemy_id: StringName in _enemies:
		var enemy: Defs.EnemyDef = _enemies[enemy_id]
		for move_id: String in enemy.moves:
			var summon: Dictionary = enemy.moves[move_id].get("intent", {}).get("summon", {})
			if not summon.is_empty():
				var target := StringName(str(summon.get("enemy", "")))
				if not _enemies.has(target):
					errors.append("enemy %s move %s: unknown summon '%s'" % [enemy_id, move_id, target])


## One Path (doc "Encounters", patch 0.114): ten encounters, each a list of the
## types offered there. #1 and #10 carry a single option, the rest carry two.
## Every type is linted against the ones the run flow knows, so a typo in the
## sheet transcription fails the build rather than dropping a choice silently
## at encounter seven.
func _parse_path(item: Dictionary) -> void:
	var id := StringName(str(item.get("id", "")))
	if id == &"":
		errors.append("path with missing id")
		return
	var steps: Array = item.get("encounters", [])
	if steps.size() != PATH_LENGTH:
		errors.append("path %s: %d encounters, expected %d"
			% [id, steps.size(), PATH_LENGTH])
	var encounters: Array = []
	for index in steps.size():
		var offered: Array[StringName] = []
		for name in steps[index]:
			var type := StringName(str(name))
			if not KNOWN_ENCOUNTER_TYPES.has(String(type)):
				errors.append("path %s: unknown encounter type '%s'" % [id, type])
			offered.append(type)
		if offered.is_empty():
			errors.append("path %s: encounter %d offers nothing" % [id, index + 1])
		encounters.append(offered)
	_paths.append({"id": id, "encounters": encounters,
		"act": int(item.get("act", 1)), "graph": StringName(str(item.get("graph", "")))})


## One loan offer (doc "Loan"): a reward now, a penalty in `turns` turns.
## Both effect lists go through the same linter as any other op array.
## A floor's rooms (`slots`: the slot names at each stop, top to bottom) and its
## corridors (`links[stop - 1][room]`: the rooms of the NEXT stop that room
## opens onto). Act II's map is a graph, not a pair per stop (build 1.35).
func _parse_graph(item: Dictionary) -> void:
	var id := StringName(str(item.get("id", "")))
	if id == &"":
		errors.append("floor graph with missing id")
		return
	var slots: Array = item.get("slots", [])
	var links: Array = item.get("links", [])
	if links.size() != slots.size() - 1:
		errors.append("floor graph %s: %d link rows for %d stops" % [id, links.size(), slots.size()])
	for stop in mini(links.size(), slots.size() - 1):
		var row: Array = links[stop]
		if row.size() != (slots[stop] as Array).size():
			errors.append("floor graph %s: stop %d links %d rooms, has %d"
				% [id, stop + 1, row.size(), (slots[stop] as Array).size()])
		for exits: Array in row:
			for to: Variant in exits:
				if int(to) < 0 or int(to) >= (slots[stop + 1] as Array).size():
					errors.append("floor graph %s: stop %d links to missing room %d" % [id, stop + 1, int(to)])
	var int_links: Array = []
	for row: Array in links:
		var int_row: Array = []
		for exits: Array in row:
			int_row.append(exits.map(func(to: Variant) -> int: return int(to)))
		int_links.append(int_row)
	_graphs[id] = {"id": id, "slots": slots, "links": int_links}


## A path on a graph must put exactly one room in every slot of every stop.
func _validate_path_graphs() -> void:
	for path: Dictionary in _paths:
		var graph_id: StringName = path.get("graph", &"")
		if graph_id == &"":
			continue
		if not _graphs.has(graph_id):
			errors.append("path %s: unknown floor graph '%s'" % [path.id, graph_id])
			continue
		var slots: Array = _graphs[graph_id].slots
		var steps: Array = path.encounters
		for stop in mini(steps.size(), slots.size()):
			if (steps[stop] as Array).size() != (slots[stop] as Array).size():
				errors.append("path %s: stop %d has %d rooms, the floor has %d"
					% [path.id, stop + 1, (steps[stop] as Array).size(), (slots[stop] as Array).size()])


func _parse_loan(item: Dictionary) -> void:
	var loan := Defs.LoanDef.new()
	loan.id = StringName(str(item.get("id", "")))
	if loan.id == &"":
		errors.append("loan with missing id")
		return
	loan.title = str(item.get("title", ""))
	loan.turns = int(item.get("turns", 0))
	loan.reward_text = str(item.get("reward_text", ""))
	loan.penalty_text = str(item.get("penalty_text", ""))
	loan.requires = str(item.get("requires", ""))
	if not KNOWN_LOAN_REQUIREMENTS.has(loan.requires):
		errors.append("loan %s: unknown requires '%s'" % [loan.id, loan.requires])
	for keyword_id: Variant in item.get("keywords", []):
		var keyword := StringName(str(keyword_id))
		if not _keywords.has(keyword):
			errors.append("loan %s: unknown keyword '%s'" % [loan.id, keyword])
		loan.keywords.append(keyword)
	if loan.turns <= 0:
		errors.append("loan %s: turns must be positive" % loan.id)
	for effect: Dictionary in item.get("reward", []):
		_validate_effect(effect, "loan %s reward" % loan.id)
		loan.reward.append(effect)
	for effect: Dictionary in item.get("penalty", []):
		_validate_effect(effect, "loan %s penalty" % loan.id)
		loan.penalty.append(effect)
	if loan.reward.is_empty() or loan.penalty.is_empty():
		errors.append("loan %s: needs both a reward and a penalty" % loan.id)
	_loans[loan.id] = loan


func _parse_lineup(item: Dictionary) -> void:
	var enemies: Array[StringName] = []
	for enemy_id in item.get("enemies", []):
		var id := StringName(str(enemy_id))
		if not _enemies.has(id):
			errors.append("lineup %s: unknown enemy '%s'" % [item.get("id", "?"), id])
		enemies.append(id)
	if enemies.is_empty():
		errors.append("lineup %s: no enemies" % item.get("id", "?"))
	_lineups.append({
		"id": StringName(str(item.get("id", ""))),
		"stage": int(item.get("stage", 1)),
		"act": int(item.get("act", 1)),
		"mid_boss": bool(item.get("mid_boss", false)),
		"elite": bool(item.get("elite", false)),
		"enemies": enemies,
		"gold_min": int(item.get("gold_min", 0)),
		"gold_max": int(item.get("gold_max", 0)),
	})


func _parse_story_event(item: Dictionary) -> void:
	var event := Defs.StoryEventDef.new()
	event.id = StringName(item.get("id", ""))
	if event.id == &"":
		errors.append("story event with missing id")
		return
	event.title = item.get("title", "")
	event.description = item.get("description", "")
	event.image = item.get("image", "")
	event.act = int(item.get("act", 1))
	event.max_stop = int(item.get("max_stop", 0))
	for choice: Dictionary in item.get("choices", []):
		if not choice.has("label"):
			errors.append("event %s: choice missing label" % event.id)
		if not ["", "relic", "coins", "sticker", "abilities", "upgradeable"].has(str(choice.get("requires", ""))):
			errors.append("event %s: unknown requires '%s'" % [event.id, choice.get("requires")])
		for effect: Dictionary in choice.get("effects", []):
			_validate_effect(effect, "event %s" % event.id)
		event.choices.append(choice)
	if event.choices.size() < 2 or event.choices.size() > 4:
		errors.append("event %s: needs 2-4 choices" % event.id)
	_story_events[event.id] = event


func _parse_hero(item: Dictionary) -> void:
	var hero := Defs.HeroDef.new()
	hero.id = StringName(item.get("id", ""))
	if hero.id == &"":
		errors.append("hero with missing id")
		return
	hero.name = item.get("name", "")
	hero.max_hp = int(item.get("max_hp", 0))
	if hero.max_hp <= 0:
		errors.append("hero %s: max_hp must be positive" % hero.id)
	for ability_id in item.get("starting_abilities", []):
		var id := StringName(str(ability_id))
		if not _abilities.has(id):
			errors.append("hero %s: unknown starting ability '%s'" % [hero.id, id])
		hero.starting_abilities.append(id)
	_heroes[hero.id] = hero
