class_name RunState
extends RefCounted
## Everything that persists across one run: hero condition, economy, the
## machine, owned content, and the encounter history the map generator reads.
##
## Ability loadout (doc "Ability Choosing Screen"): `ability_ids` is everything
## owned; at most EQUIP_CAP of them are equipped, and one more can sit in the
## trash slot, deleted when combat begins. There is no middle tier as of v0.20
## — an owned ability is either in the battle line or on its way out.

const EQUIP_CAP := 6
## Every act is ten encounters long; the run is LAST_ACT acts (Act II, build 1.35).
const ACT_LENGTH := 10
const LAST_ACT := 2

## Which act the run is in (build 1.35). `history` and `encounter_number()` run
## across the whole run, because the sheet's "[Encounter Value]" keeps counting
## (designer: Act II is encounters 11 to 20 for the formulas); `stop()` is the
## encounter's number INSIDE its act, which is what the map and the header show.
var act := 1
## The act's boss is beaten and its rewards are being shown: the next call to
## `_after_encounter` moves the run into the next act.
var act_complete := false
## Relics that leave when the act ends (the Suggestion Box's buffs).
var act_relics: Array[StringName] = []
## Modifiers staged for the NEXT combat (Reply All, Overtime's Burnout, Derek):
## {"op": "enemy_status"|"hero_status"|"extra_enemy", ...}. Paid into the next
## fight's config and cleared the moment that fight starts.
var next_combat: Array[Dictionary] = []
## Rewards owed at a later stop of this act (Stock Options): {"stop", "effects"}.
var deferred: Array[Dictionary] = []
## The Playtest Lab's pity counter. It remembers between acts (designer).
var gacha_pity := 0
## A Self-Assessment KPI riding on the next combat: {"kpi", "raise", "write_up"}.
var kpi: Dictionary = {}
## Each finished act's path, in order (the current one is `path_id`).
var past_paths: Array[StringName] = []
var relic_charges: Dictionary = {}          # relic id -> uses left (the Energy Drink)
var room_override: Dictionary = {}          # {"stop", "type"}: the Elevator rewrites a stop

var hero_id: StringName = &"ace"
var hp := 70
var max_hp := 70
var coins := 0
var machine := SlotMachine.new()
var ability_ids: Array[StringName] = []
var equipped_ids: Array[StringName] = []
var trash_id: StringName = &""
## Ability id -> owned tier (0 base, 1 silver, 2 gold). Absent means base.
## Kept beside `ability_ids` rather than encoded into the id, because the id is
## the ability's identity everywhere else in the run and combat layers.
var ability_tiers: Dictionary = {}
var needs_loadout := false
var relic_ids: Array[StringName] = []
## Relics used up for the rest of the run (Signed Policy, once per run).
var spent_relics: Array[StringName] = []
var seed_value := 0
## Which of the doc's six Paths this run walks (patch 0.114). Rolled the first
## time the map is asked for options; "" on a pre-0.114 save, which simply
## means that save gets one at its next map screen.
var path_id: StringName = &""
## A unique id for this run, for telemetry. `seed_value` cannot serve - a
## replayed seed collides and the balance bot uses its loop index (0.115).
var run_uid: String = ""
var history: Array[StringName] = []   # encounter type per completed choice
var rooms: Array[int] = []              # the room (slot) taken per choice, -1 when unknown (Act II graph, build 1.35)
var seen_events: Array[StringName] = []
var sticker_inventory: Array[StringName] = []  # bought, unplaced sticker suits
## Run-level ops owed if the NEXT combat is won (patch 0.116). The sheet's
## Guarded Treasure pays a relic for beating the guards, so the prize has to
## outlive the story screen and be paid by `combat_finished`, not by the
## choice itself. Cleared whether that fight is won or lost.
var bonus_rewards: Array[Dictionary] = []
## The tutorial fight was won this run; completion is recorded when the player
## picks Encounter 2 after it (doc "Tutorial").
var tutorial_won := false
## Every lineup this run has fought, in order (patch 0.117). The designer's
## rule is that an Elite is fought at most once per run: two Elite nodes must
## be two different Elites, so the factory excludes these from the pool.
var fought_lineups: Array[StringName] = []
var shop_offers := 0                           # shop options shown so far (>= 2 guaranteed)
## The encounter being played right now, saved with the run so that leaving
## for the main menu mid-encounter resumes it from its beginning instead of
## skipping it (0.0.111). Free-form JSON: at least {"type"}; combat adds the
## lineup and seed so the same fight comes back, screens may stash more.
## Empty once the encounter is finished or its outcome is banked.
var pending_encounter: Dictionary = {}


## 1-based number of the encounter the player is about to choose/play.
## Remembers a fight the moment it is drawn, so a resumed save cannot re-roll
## it and a later Elite node cannot offer it again.
func record_lineup(lineup_id: StringName) -> void:
	if lineup_id != &"" and not fought_lineups.has(lineup_id):
		fought_lineups.append(lineup_id)


func encounter_number() -> int:
	return history.size() + 1


## 1-based number of the encounter about to be chosen, counted inside its act.
func stop() -> int:
	return encounter_number() - ACT_LENGTH * (act - 1)


## The stops visited in the current act, in order.
func act_history() -> Array[StringName]:
	var out: Array[StringName] = []
	for index in range(ACT_LENGTH * (act - 1), history.size()):
		out.append(history[index])
	return out


## The number of the encounter being played now, inside its act (the visit is
## recorded when it is chosen, so this is `stop() - 1` once it has begun).
func current_stop() -> int:
	return history.size() - ACT_LENGTH * (act - 1)


func is_last_act() -> bool:
	return act >= LAST_ACT


## The act's boss is down: into the next act with a full heal (designer), the
## act-long relics gone and a fresh path waiting at its first map screen.
func advance_act() -> void:
	if path_id != &"":
		past_paths.append(path_id)
	path_id = &""
	act += 1
	act_complete = false
	hp = max_hp
	for relic: StringName in act_relics:
		relic_ids.erase(relic)
	act_relics.clear()
	deferred.clear()
	shop_offers = 0
	room_override = {}


func record_visit(encounter_type: StringName, slot: int = -1) -> void:
	history.append(encounter_type)
	while rooms.size() < history.size() - 1:
		rooms.append(-1)
	rooms.append(slot)
	# The Elevator's rewrite is spent by the stop it rewrote.
	if not room_override.is_empty() and current_stop() >= int(room_override.get("stop", 0)):
		room_override = {}


func count_visited(encounter_type: StringName) -> int:
	return history.count(encounter_type)


func last_visited() -> StringName:
	return history[-1] if not history.is_empty() else &""


func spend(amount: int) -> bool:
	if coins < amount:
		return false
	coins -= amount
	return true


func ability_tier(id: StringName) -> int:
	return int(ability_tiers.get(id, 0))


## True while this ability still has somewhere to go (doc "Ability Upgrades":
## a gold ability leaves the pool until the player trashes it).
func can_upgrade(id: StringName) -> bool:
	return ability_tier(id) < ContentDB.MAX_TIER


## Auto-funnel (doc "Ability Choosing Screen"): Equipped first, then the Trash
## slot — replacing and deleting its previous occupant — never displacing
## others. There is no third "unequipped" tier as of v0.20: an ability the
## hero owns is either in the battle line or on its way to the bin.
##
## A duplicate upgrades instead of stacking (doc v0.19) — the hero never holds
## two copies of the same ability.
func acquire_ability(id: StringName, tier: int = 0) -> void:
	if ability_ids.has(id):
		ability_tiers[id] = mini(ability_tier(id) + 1, ContentDB.MAX_TIER)
		return
	# A new ability may arrive already upgraded (Act II's silver offers).
	var start_tier := clampi(tier, 0, ContentDB.MAX_TIER)
	if equipped_ids.size() < EQUIP_CAP:
		ability_ids.append(id)
		equipped_ids.append(id)
		if start_tier > 0:
			ability_tiers[id] = start_tier
		return
	if trash_id != &"":
		_forget(trash_id)
	ability_ids.append(id)
	trash_id = id
	if start_tier > 0:
		ability_tiers[id] = start_tier
	needs_loadout = true


func equip(id: StringName) -> bool:
	if equipped_ids.size() >= EQUIP_CAP or equipped_ids.has(id) \
			or not ability_ids.has(id) or id == trash_id:
		return false
	equipped_ids.append(id)
	return true


## Dropping an equipped ability on a bin that already holds one SWAPS them: the
## old occupant comes back to the hand where the dragged one was instead of being
## deleted (it used to vanish, a silver ability included).
func drop_in_trash(id: StringName) -> bool:
	if trash_id != &"" and trash_id != id and equipped_ids.has(id):
		return swap_abilities(id, trash_id)
	return move_to_trash(id)


func move_to_trash(id: StringName) -> bool:
	if not ability_ids.has(id) or id == trash_id:
		return false
	if trash_id != &"":
		_forget(trash_id)  # old occupant is deleted for good
	equipped_ids.erase(id)
	trash_id = id
	return true


## Ability Choosing screen (0.0.111): dropping one ability onto another swaps
## them — two equipped abilities exchange positions, and an equipped one
## dropped on the trashed one rescues it while taking its place in the bin.
func swap_abilities(a: StringName, b: StringName) -> bool:
	if a == b or not ability_ids.has(a) or not ability_ids.has(b):
		return false
	var index_a := equipped_ids.find(a)
	var index_b := equipped_ids.find(b)
	if index_a >= 0 and index_b >= 0:
		equipped_ids[index_a] = b
		equipped_ids[index_b] = a
		return true
	if index_a >= 0 and b == trash_id:
		equipped_ids[index_a] = b
		trash_id = a
		return true
	if index_b >= 0 and a == trash_id:
		equipped_ids[index_b] = a
		trash_id = b
		return true
	return false


func restore_from_trash() -> bool:
	if trash_id == &"":
		return false
	if equipped_ids.size() >= EQUIP_CAP:
		return false   # nowhere to put it back
	equipped_ids.append(trash_id)
	trash_id = &""
	return true


## The trash empties for good when the next combat begins (doc v0.11).
func process_trash() -> void:
	if trash_id != &"":
		_forget(trash_id)
		trash_id = &""
	needs_loadout = false


## The Shredder: an ability destroyed outright, wherever it sat.
func destroy_ability(id: StringName) -> void:
	equipped_ids.erase(id)
	if trash_id == id:
		trash_id = &""
	_forget(id)


## Removes an ability for good, tier included — a trashed gold ability returns
## to the offer pool at base, per the doc.
func _forget(id: StringName) -> void:
	ability_ids.erase(id)
	ability_tiers.erase(id)


func to_dict() -> Dictionary:
	var reels: Array = []
	for reel in machine.reels:
		reels.append(reel.symbols.map(func(s: StringName) -> String: return String(s)))
	return {
		"hero_id": String(hero_id),
		"hp": hp,
		"max_hp": max_hp,
		"coins": coins,
		"seed_value": seed_value,
		"path_id": String(path_id),
		"run_uid": run_uid,
		"ability_ids": ability_ids.map(func(s: StringName) -> String: return String(s)),
		"equipped_ids": equipped_ids.map(func(s: StringName) -> String: return String(s)),
		"trash_id": String(trash_id),
		"ability_tiers": _tiers_to_dict(),
		"needs_loadout": needs_loadout,
		"relic_ids": relic_ids.map(func(s: StringName) -> String: return String(s)),
		"spent_relics": spent_relics.map(func(s: StringName) -> String: return String(s)),
		"sticker_inventory": sticker_inventory.map(func(s: StringName) -> String: return String(s)),
		"seen_events": seen_events.map(func(s: StringName) -> String: return String(s)),
		"history": history.map(func(s: StringName) -> String: return String(s)),
		"reels": reels,
		"shop_offers": shop_offers,
		"pending_encounter": pending_encounter,
		"bonus_rewards": bonus_rewards,
		"tutorial_won": tutorial_won,
		"fought_lineups": fought_lineups.map(func(s: StringName) -> String: return String(s)),
		"act": act,
		"act_complete": act_complete,
		"act_relics": act_relics.map(func(s: StringName) -> String: return String(s)),
		"next_combat": next_combat,
		"deferred": deferred,
		"gacha_pity": gacha_pity,
		"kpi": kpi,
		"rooms": rooms.duplicate(),
		"relic_charges": relic_charges.duplicate(),
		"room_override": room_override.duplicate(),
		"past_paths": past_paths.map(func(s: StringName) -> String: return String(s)),
	}


## StringName keys do not survive JSON; write them as plain strings.
func _tiers_to_dict() -> Dictionary:
	var out := {}
	for id: StringName in ability_tiers:
		out[String(id)] = int(ability_tiers[id])
	return out


## Relic ids before patch 0.125 -> after.
const RELIC_RENAMES := {
	&"gamblers_confidence": &"croupiers_vest", &"bounty_list": &"collectors_satchel",
	&"spade_protection": &"spade_buckler", &"heart_protection": &"heart_buckler",
	&"club_protection": &"club_buckler", &"diamond_protection": &"diamond_buckler",
	&"winners_aura": &"cold_stare_shades", &"high_roller": &"lucky_sevens_revolver",
	&"dark_emblem": &"jade_knucklers", &"red_emblems": &"ruby_knuckles",
	&"lucky_foot": &"rabbits_foot_keychain",
}


static func from_dict(data: Dictionary) -> RunState:
	var run := RunState.new()
	run.hero_id = StringName(str(data.get("hero_id", "ace")))
	run.hp = int(data.get("hp", 1))
	run.max_hp = int(data.get("max_hp", 1))
	run.coins = int(data.get("coins", 0))
	run.seed_value = int(data.get("seed_value", 0))
	run.path_id = StringName(str(data.get("path_id", "")))
	run.run_uid = str(data.get("run_uid", ""))
	for id in data.get("ability_ids", []):
		run.ability_ids.append(StringName(str(id)))
	for id in data.get("equipped_ids", []):
		run.equipped_ids.append(StringName(str(id)))
	run.trash_id = StringName(str(data.get("trash_id", "")))
	# Saves written before v0.19 have no tiers; everything defaults to base.
	var tiers: Dictionary = data.get("ability_tiers", {})
	for id in tiers:
		run.ability_tiers[StringName(str(id))] = int(tiers[id])
	run.needs_loadout = bool(data.get("needs_loadout", false))
	for id in data.get("relic_ids", []):
		# Patch 0.125 renamed the relics (new ids, new art): an in-flight save keeps what it held.
		var relic := StringName(str(id))
		run.relic_ids.append(RELIC_RENAMES.get(relic, relic))
	for id in data.get("spent_relics", []):
		run.spent_relics.append(StringName(str(id)))
	for suit in data.get("sticker_inventory", []):
		run.sticker_inventory.append(StringName(str(suit)))
	run.tutorial_won = bool(data.get("tutorial_won", false))
	for reward: Dictionary in data.get("bonus_rewards", []):
		run.bonus_rewards.append(reward)
	for id in data.get("fought_lineups", []):
		run.fought_lineups.append(StringName(str(id)))
	for id in data.get("seen_events", []):
		run.seen_events.append(StringName(str(id)))
	for type in data.get("history", []):
		# Patch 0.22 renamed Hard Combat to Elite; an in-flight save keeps
		# playing rather than tripping the placement rules.
		var visited := StringName(str(type))
		run.history.append(&"elite" if visited == &"hard_combat" else visited)
	run.shop_offers = int(data.get("shop_offers", 0))
	# Build 1.35 (Act II): a save from before it is an Act I run.
	run.act = clampi(int(data.get("act", 1)), 1, LAST_ACT)
	run.act_complete = bool(data.get("act_complete", false))
	for id in data.get("act_relics", []):
		run.act_relics.append(StringName(str(id)))
	for entry: Variant in data.get("next_combat", []):
		if entry is Dictionary:
			run.next_combat.append(entry)
	for entry: Variant in data.get("deferred", []):
		if entry is Dictionary:
			run.deferred.append(entry)
	run.gacha_pity = int(data.get("gacha_pity", 0))
	var kpi_data: Variant = data.get("kpi", {})
	if kpi_data is Dictionary:
		run.kpi = kpi_data
	for id in data.get("past_paths", []):
		run.past_paths.append(StringName(str(id)))
	for slot: Variant in data.get("rooms", []):
		run.rooms.append(int(slot))
	for id: Variant in (data.get("relic_charges", {}) as Dictionary):
		run.relic_charges[StringName(str(id))] = int(data.relic_charges[id])
	run.room_override = (data.get("room_override", {}) as Dictionary).duplicate()
	var pending: Variant = data.get("pending_encounter", {})
	if pending is Dictionary:
		run.pending_encounter = pending
		if str(run.pending_encounter.get("type", "")) == "hard_combat":
			run.pending_encounter["type"] = "elite"
			run.pending_encounter.erase("variant")
	var reels: Array = data.get("reels", [])
	while run.machine.reels.size() < reels.size():
		run.machine.add_reel()
	for reel_index in reels.size():
		for slot_index in (reels[reel_index] as Array).size():
			run.machine.reels[reel_index].symbols[slot_index] = \
				StringName(str(reels[reel_index][slot_index]))
	return run


## A charged relic that ran dry (the Energy Drink) leaves the run.
func settle_relic_charges(charges: Dictionary) -> void:
	for id: Variant in charges:
		var relic := StringName(str(id))
		if int(charges[id]) <= 0:
			relic_ids.erase(relic)
			relic_charges.erase(relic)
		else:
			relic_charges[relic] = int(charges[id])
