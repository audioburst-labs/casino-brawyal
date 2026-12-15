class_name EncounterFactory
extends RefCounted
## Builds CombatSim configs from a run + chosen encounter option.
## Shared by the Game flow and the headless RunBot so rules never drift.
##
## Lineup stages follow the capabilities sheet: enc 1 -> 1, 2-3 -> 2, 4-5 -> 3,
## 6-7 -> 4, 8-9 -> 5, boss -> 6. An Elite ignores the ladder entirely and
## draws from the sheet's own Elites pool (patch 0.22). The chosen lineup's
## gold range rides along in the config for the reward screen.

const MAX_NORMAL_STAGE := 5

## Difficulty knob (patch 1.34 set it to 1.3; the designer reverted it to 1.0 on
## 2026-12-15: the sheet's own numbers are the difficulty). Every enemy's health and damage is the
## sheet's number times this. The data stays the sheet's, so a sheet sync is still
## a straight transcription; the sim multiplies at spawn and when a move is built.
const ENEMY_SCALE := 1.0


static func stage_for_encounter(encounter: int) -> int:
	if encounter <= 1:
		return 1
	return clampi(2 + (encounter - 2) / 2, 2, MAX_NORMAL_STAGE)


static func combat_config(db: ContentDB, run: RunState,
		rng: RandomNumberGenerator, option: Dictionary) -> Dictionary:
	# Encounter Value runs on across acts (11 to 20 in Act II, designer 1.35);
	# the lineup ladder is counted inside the act.
	var encounter := run.history.size()
	var lineup_stage := stage_for_encounter(run.current_stop())
	var hp_mult := ENEMY_SCALE
	var dmg_mult := ENEMY_SCALE
	if option.type == &"boss":
		lineup_stage = ContentDB.BOSS_STAGE
	var lineups: Array[Dictionary]
	if option.type == &"elite":
		lineups = db.elite_lineups(run.act)
	elif option.type == &"mid_boss":
		lineups = db.mid_boss_lineups(run.act)
	else:
		lineups = db.lineups_for_stage(lineup_stage, run.act)
	if lineups.is_empty():
		lineups = db.lineups_for_stage(lineup_stage)
	# An Elite is fought at most once per run (designer, 0.117): a second Elite
	# node draws from what is left. Ordinary fights follow the same rule (1.24:
	# two encounters share a stage, so the same fight came up twice running).
	# Only if every lineup in the pool has been fought does the full pool come
	# back, rather than the run breaking.
	var fresh := lineups.filter(func(l: Dictionary) -> bool:
		return not run.fought_lineups.has(StringName(str(l.id))))
	if not fresh.is_empty():
		lineups = fresh
	var lineup: Dictionary = lineups[rng.randi_range(0, lineups.size() - 1)]
	# A resumed encounter names the lineup it was fighting (0.0.111), so the
	# same fight comes back rather than a fresh roll.
	var pinned := StringName(str(option.get("lineup", "")))
	if pinned != &"":
		for candidate: Dictionary in db.every_lineup():
			if candidate.id == pinned:
				lineup = candidate
				break
	return {
		"lineup": lineup.id,
		# The loans' "[Encounter Value]" (sheet 1.26): the number of the fight
		# being played, 1 to 10.
		"encounter": encounter,
		"hero": run.hero_id,
		"hero_hp": run.hp,
		# Max HP travels too (0.117): a run whose ceiling was raised by a story
		# or relic showed the raised figure in the header and the hero def's 80
		# on the panel, because only current HP ever reached the sim.
		"hero_max_hp": run.max_hp,
		"abilities": run.equipped_ids,
		"ability_tiers": run.ability_tiers,
		"machine": run.machine,
		"enemies": lineup.enemies,
		"hp_mult": hp_mult,
		"dmg_mult": dmg_mult,
		"relics": run.relic_ids,
		"spent_relics": run.spent_relics,
		"coins": run.coins,
		"relic_charges": run.relic_charges.duplicate(),
		"gold_min": lineup.gold_min,
		"gold_max": lineup.gold_max,
		"act": run.act,
		# A story's promise for the next fight (Reply All, the Labelled Lunch):
		# cleared by the caller when the fight ends, so a resume keeps it.
		"next_combat": run.next_combat.duplicate(true),
	}
