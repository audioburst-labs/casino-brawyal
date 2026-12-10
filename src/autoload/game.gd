extends Node
## Autoload: run flow. Owns the active RunState and routes between screens.
## Encounter #1 auto-starts as combat; #10 is the boss; everything else goes
## through the map choice screen.

var run: RunState
var rng: GameRng

## Run duration, for the header Timer (doc: "does not include the videos").
var run_elapsed_sec := 0.0
## True while the opening comic is up: the header timer does not count it.
var cinematic_playing := false

var _screen_root: Node = null
var _curtain: CurtainTransition = null
## Act II's elevator doors (patch 1.32), the same contract as the curtain.
var _elevator: ElevatorTransition = null
## Whichever of the two is running the current swap.
var _transition: Control = null
var _queued_nav: Dictionary = {}
var _combat_gold := Vector2i.ZERO   # gold range of the lineup being fought


func _ready() -> void:
	NeonTheme.apply_project()


## The header (HeaderHud) hides itself outside an active run — main menu and
## the end-of-run summary screens — by checking this against its own denylist.
var current_screen_path := ""

## Ace's HP as the combat screen is currently showing it, or -1 outside a
## fight. `run.hp` is only written back when combat ends, so the header reads
## this first (0.0.111). Cleared on every screen change away from combat.
var live_hp := -1


func register_screen_root(root: Node) -> void:
	_screen_root = root


## The theatre curtain (patch 0.125), registered by Main in a real window and
## left null headless, so every test and the bots still swap screens
## synchronously.
func register_curtain(curtain: CurtainTransition) -> void:
	_curtain = curtain


func register_elevator(elevator: ElevatorTransition) -> void:
	_elevator = elevator


func goto_screen(scene_path: String, args: Dictionary = {}) -> void:
	assert(_screen_root != null, "Main scene must register its ScreenRoot before navigation.")
	if run != null and ScreenTransitionRules.empties_trash(current_screen_path, scene_path):
		run.process_trash()
	if _transition != null and bool(_transition.call("is_covering")):
		# Asked again while the cloth is still closing: the later destination wins.
		_queued_nav = {"path": scene_path, "args": args}
		return
	var busy: bool = _transition != null and bool(_transition.call("is_busy"))
	var mask := _transition_for_act()
	if mask != null and not busy and _screen_root.get_child_count() > 0:
		if ScreenTransitionRules.wants_curtain(current_screen_path, scene_path):
			_transition = mask
			_curtain_goto(scene_path, args)
			return
	_swap_screen(scene_path, args)


## The curtain in the casino, the elevator doors in the office (Act II, 1.32).
func _transition_for_act() -> Control:
	if _elevator != null and run != null and run.act >= 2:
		return _elevator
	return _curtain


## Close, swap behind the cloth, open. The caller has already waited out any
## victory banner, so this starts the moment the player is meant to move on.
func _curtain_goto(scene_path: String, args: Dictionary) -> void:
	_queued_nav = {"path": scene_path, "args": args}
	var mask := _transition
	await mask.call("cover")
	var nav := _queued_nav
	_queued_nav = {}
	_swap_screen(String(nav.path), nav.args)
	# Let the new screen lay itself out (and any load hitch pass) while hidden,
	# so the opening tween starts on a clean frame.
	await get_tree().process_frame
	mask.call("adopt_screen")
	await get_tree().create_timer(ScreenTransitionRules.HOLD_SEC, true, false, true).timeout
	await mask.call("reveal")


func _swap_screen(scene_path: String, args: Dictionary) -> void:
	for child in _screen_root.get_children():
		# Detach immediately so the incoming screen never collides with the
		# outgoing one (same-name siblings get auto-renamed by Godot).
		_screen_root.remove_child(child)
		child.queue_free()
	current_screen_path = scene_path
	if not scene_path.ends_with("combat_screen.tscn"):
		live_hp = -1
	# Every screen has a theme (patch 0.120; `test_screen_music.gd` proves no
	# screen ships silent). `args.music` overrides it: the boss fight.
	var act := run.act if run != null else 1
	Audio.play_music(ScreenMusic.track_for(scene_path, args, act))
	Audio.play_ambience(ScreenMusic.ambience_for(scene_path, act))
	var screen: Node = load(scene_path).instantiate()
	_screen_root.add_child(screen)
	if not args.is_empty() and screen.has_method("setup"):
		screen.setup(args)


func new_run(seed_value: int = -1, skip_cinematic := false) -> void:
	var run_seed := seed_value if seed_value >= 0 else (randi() % 1_000_000_000)
	run = RunState.new()
	run.seed_value = run_seed
	run.run_uid = TelemetryIds.uuid4()
	run_elapsed_sec = 0.0
	rng = GameRng.new(run_seed)
	var hero := Db.content.get_hero(run.hero_id)
	run.max_hp = hero.max_hp
	run.hp = hero.max_hp
	for ability_id in hero.starting_abilities:
		run.acquire_ability(ability_id)
	apply_act_look()
	# `CB_DEBUG_ACT=2` starts the run at the top of Act II (build 1.35): Act I is
	# written into the history as walked, so the Encounter Value is 11.
	var debug_act := OS.get_environment("CB_DEBUG_ACT").to_int()
	if debug_act > 1:
		_skip_to_act(debug_act)
		show_map()
		return
	# Before the cinematic branch, or a skipped intro reports the run late.
	Telemetry.run_started(run.run_uid, {
		"seed": run.seed_value, "max_hp": run.max_hp,
		"abilities": run.ability_ids.map(func(id: StringName) -> String: return String(id)),
	})
	if skip_cinematic or not intro_wanted():
		choose_encounter({"type": &"combat"})
	else:
		play_intro(func() -> void: choose_encounter({"type": &"combat"}))


var _cached_options: Array[Dictionary] = []
var _cached_for_encounter := -1


func show_map() -> void:
	# The act's boss is down and its rewards taken: the next act starts here, with
	# a full heal and a fresh path (designer, 1.35; no special transition yet).
	if run.act_complete:
		run.advance_act()
		_cached_for_encounter = -1
		apply_act_look()
		Telemetry.record(&"act_started", {"act": run.act, "encounter": run.encounter_number()})
	# Stock Options: whatever was owed by this stop is paid on the way in.
	RunEffects.pay_deferred(Db.content, run, rng.stream(&"rewards"))
	RunSave.save_run(run)
	goto_screen("res://scenes/screens/map_screen.tscn")


func continue_run() -> bool:
	var loaded := RunSave.load_run()
	if loaded == null:
		return false
	run = loaded
	apply_act_look()
	if run.run_uid == "":
		run.run_uid = TelemetryIds.uuid4()   # a save from before 0.115
	Telemetry.set_run(run.run_uid)
	Telemetry.record(&"run_resumed", {"encounter": run.encounter_number()})
	run_elapsed_sec = 0.0
	# Salt the RNG with progress so a reloaded run doesn't replay identical draws.
	rng = GameRng.new(run.seed_value + run.history.size() * 7919)
	resume_run()
	return true


## Puts a loaded run back where it was: into the encounter it was in the
## middle of (from its beginning — 0.0.111: exiting to the main menu used to
## skip it, because the visit is written into `history` the moment it is
## chosen), or at the map when nothing is pending.
func resume_run() -> void:
	if run.pending_encounter.is_empty():
		goto_screen("res://scenes/screens/map_screen.tscn")
		return
	var option := run.pending_encounter.duplicate()
	option["type"] = StringName(str(option.get("type", "")))
	_open_encounter(option)


## The offered pair is rolled once per encounter and cached, so detours
## (e.g. the Abilities screen) don't re-roll the choice (patch 0.12).
func map_options() -> Array[Dictionary]:
	if _cached_for_encounter != run.encounter_number():
		# The last two runs' paths are closed to this one (designer, 1.26), and the
		# path it is given is remembered the moment it is rolled.
		var settings := Telemetry.settings
		var recent: Array = settings.recent_paths if settings != null else []
		var had_path := run.path_id != &""
		_cached_options = MapGenerator.next_options(
			Db.content, run, rng.stream(&"map"), recent)
		if not had_path and run.path_id != &"" and settings != null:
			settings.recent_paths = PathPicker.remember(settings.recent_paths, run.path_id)
			settings.save(Telemetry.SETTINGS_PATH)
		_cached_for_encounter = run.encounter_number()
	return _cached_options


func choose_encounter(option: Dictionary) -> void:
	# The pair that was OFFERED alongside the pick is the interesting signal -
	# "they took the shop over the rest" says more than "they took the shop".
	var offered: Array[String] = []
	for candidate in _cached_options:
		offered.append(String(candidate.get("type", "")))
	Telemetry.record(&"encounter_chosen", {
		"chose": String(option.type), "offered": offered,
		"encounter": run.encounter_number(), "path": String(run.path_id),
		"act": run.act,
	})
	# Doc "Tutorial": it keeps appearing "until the player beats the Bouncer,
	# moving forward to the reward screen for winning the encounter, and choosing
	# Encounter #2 afterwards". This is that choice.
	if run.tutorial_won:
		run.tutorial_won = false
		if Telemetry.settings != null:
			Telemetry.settings.tutorial_completed = true
			Telemetry.settings.save(Telemetry.SETTINGS_PATH)
	run.record_visit(option.type, int(option.get("slot", -1)))
	# Remembered until the encounter is finished or banked, so a save taken
	# mid-encounter resumes it rather than skipping it (0.0.111).
	run.pending_encounter = {"type": String(option.type)}
	if option.has("variant"):
		run.pending_encounter["variant"] = str(option.variant)
	if option.type == &"story":
		run.pending_encounter["event"] = String(_pick_story_event())
	_open_encounter(option)


## Opens the screen for `option`, drawing anything it still needs (a combat's
## lineup and seed, a story's event) and pinning it into `pending_encounter`
## so a resumed run gets the very same encounter back.
func _open_encounter(option: Dictionary) -> void:
	match option.type:
		&"combat", &"elite", &"boss", &"mid_boss":
			run.process_trash()  # the trash slot empties when combat begins
			_start_combat(option)
		&"story":
			var event := StringName(str(run.pending_encounter.get("event", "")))
			if event == &"" or Db.content.get_story_event(event) == null:
				event = _pick_story_event()
				run.pending_encounter["event"] = String(event)
			goto_screen("res://scenes/screens/story_screen.tscn", {"event": event})
		&"rest":
			goto_screen("res://scenes/screens/rest_screen.tscn")
		&"treasure":
			goto_screen("res://scenes/screens/treasure_screen.tscn")
		&"casino":
			goto_screen("res://scenes/screens/casino_screen.tscn")
		&"after_hours":
			goto_screen("res://scenes/screens/after_hours_screen.tscn")
		&"shop":
			goto_screen("res://scenes/screens/shop_screen.tscn")
		_:
			run.pending_encounter = {}
			show_map()


## An encounter whose outcome is already banked (the casino spin played, the
## story choice made, the rest taken) has nothing left to replay: a save from
## here resumes at the map. Screens call this the moment the die is cast.
func commit_encounter() -> void:
	run.pending_encounter = {}


func show_loadout() -> void:
	goto_screen("res://scenes/screens/loadout_screen.tscn")


## Called by non-combat encounter screens when the player is done; detours
## through the loadout screen when a new acquisition overflowed Equipped.
func _after_encounter() -> void:
	run.pending_encounter = {}
	# Doc "Sticker Applying Screen": a sticker acquired outside the shop (or
	# bought there and never placed) is placed on its own screen before
	# anything else happens (0.0.111; the Layout Tab hosted this before).
	if not run.sticker_inventory.is_empty():
		goto_screen("res://scenes/screens/sticker_screen.tscn")
	elif run.needs_loadout:
		run.needs_loadout = false
		show_loadout()
	else:
		show_map()


## Called by non-combat encounter screens when the player is done.
func encounter_finished() -> void:
	_after_encounter()


## A story choice that picks a fight (patch 0.116). The encounter the player
## is standing on becomes a combat, drawn for the current stage like any
## other, and `run.bonus_rewards` rides along to be paid if it is won.
## `record_visit` already ran when the story was chosen, so this re-points the
## pending encounter rather than adding a second one to the history.
func story_started_a_fight(bonus_rewards: Array) -> void:
	run.bonus_rewards.clear()
	for reward: Dictionary in bonus_rewards:
		run.bonus_rewards.append(reward)
	_open_encounter({"type": &"combat"})


func combat_finished(won: bool, hero_hp: int, pending_rewards: Array, stats := {}) -> void:
	# A story's promise for "the next fight" is spent by this one, win or lose.
	run.next_combat.clear()
	if not won:
		# A staged prize dies with the fight it was staked on.
		run.bonus_rewards.clear()
		Telemetry.run_ended(_run_report("defeat"))
		RunSave.clear()
		goto_screen("res://scenes/screens/game_over_screen.tscn")
		return
	if bool(run.pending_encounter.get("tutorial", false)):
		run.tutorial_won = true
	run.pending_encounter = {}
	run.hp = maxi(1, hero_hp)
	# A story choice can stake something on the next fight (the sheet's
	# Guarded Treasure). It is paid here, on the win, and never by the story
	# screen: "fight the guards, and if you win you also get a relic".
	var relics_before := run.relic_ids.duplicate()
	var owed := run.bonus_rewards.duplicate()
	run.bonus_rewards.clear()
	RunEffects.apply(owed, Db.content, run, rng.stream(&"rewards"))
	RunEffects.apply(pending_rewards, Db.content, run, rng.stream(&"rewards"))
	# Relics the win itself paid (a story's staked prize): the reward screen
	# shows each one, or the player gets it without ever seeing it (1.32).
	var won_relics: Array[StringName] = []
	for id: StringName in run.relic_ids:
		if not relics_before.has(id):
			won_relics.append(id)
	# Self-Assessment (After Hours): the fight after signing settles the KPI.
	var kpi := AfterHours.settle(run, stats)
	run.settle_relic_charges(stats.get("relic_charges", {}))
	var boss := run.last_visited() == &"boss"
	if boss and run.is_last_act():
		Telemetry.run_ended(_run_report("victory"))
		RunSave.clear()
		goto_screen("res://scenes/screens/victory_screen.tscn")
	else:
		goto_screen("res://scenes/screens/reward_screen.tscn", {
			"gold_min": _combat_gold.x,
			"gold_max": _combat_gold.y,
			# An act boss and the Floor Manager pay a relic like an Elite (1.35).
			"elite": run.last_visited() in [&"elite", &"boss", &"mid_boss"],
			"kpi": kpi,
			"won_relics": won_relics,
			"relic_label": {&"boss": "Boss relic", &"mid_boss": "Floor Manager's relic"}.get(run.last_visited(), "Elite bonus relic"),
		})
		if boss:
			# The act ends on this reward screen; `show_map` opens the next one.
			run.act_complete = true


## Does this run's first fight become the tutorial? Always when the title
## screen's "Play Tutorial" toggle is on, otherwise until it has been completed
## once on this machine. `CB_DEBUG_TUTORIAL=1` forces it for a review drive;
## the other debug drives stay clean without it.
func tutorial_wanted() -> bool:
	if OS.get_environment("CB_DEBUG_TUTORIAL") != "":
		return true
	if OS.get_environment("CB_DEBUG_AUTORUN") != "":
		return false
	var settings := Telemetry.settings
	return settings != null and (settings.play_tutorial or not settings.tutorial_completed)


func _start_combat(option: Dictionary) -> void:
	# A resumed fight comes back with the lineup and seed it left with.
	var pinned := option.duplicate()
	var tutorial: bool = bool(run.pending_encounter.get("tutorial", false)) \
		or (option.type == &"combat" and tutorial_wanted()
			and TutorialScript.applies(run.history.size(), run.ability_ids))
	if tutorial:
		pinned["lineup"] = TutorialScript.LINEUP
	if run.pending_encounter.has("lineup"):
		pinned["lineup"] = StringName(str(run.pending_encounter.lineup))
	var config := EncounterFactory.combat_config(Db.content, run,
		rng.stream(&"map"), pinned)
	config["seed"] = int(run.pending_encounter.get("seed",
		rng.stream(&"combat_seeds").randi()))
	if tutorial:
		config = TutorialScript.apply(config)
		run.pending_encounter["tutorial"] = true
	run.pending_encounter["lineup"] = String(config.lineup)
	run.pending_encounter["seed"] = int(config.seed)
	# Remembered the moment it is drawn (0.117): an Elite is fought once per
	# run, so the factory needs to know this one before the next Elite node.
	run.record_lineup(StringName(str(config.lineup)))
	config["run_mode"] = true
	if option.type in [&"boss", &"mid_boss"]:
		config["music"] = "boss"           # read by goto_screen, ignored by the sim
	_combat_gold = Vector2i(int(config.gold_min), int(config.gold_max))
	var start := func() -> void:
		goto_screen("res://scenes/screens/combat_screen.tscn", config)
	start.call()


## The opening comic (patch 0.129) plays on a player's first run only; the Codex
## replays it. `CB_DEBUG_INTRO=1` forces it for a review drive, and the other
## debug drives stay clean without it.
func intro_wanted() -> bool:
	if OS.get_environment("CB_DEBUG_INTRO") != "":
		return true
	if OS.get_environment("CB_DEBUG_AUTORUN") != "":
		return false
	var settings := Telemetry.settings
	return settings != null and not settings.intro_seen


## Shows the comic over everything, then calls `on_done` (also when it is skipped).
## Calls it at once when there is no window to show it in, so tests and the bots
## still walk straight through.
func play_intro(on_done: Callable) -> void:
	if DisplayServer.get_name() == "headless":
		on_done.call()
		return
	cinematic_playing = true
	var comic := IntroComic.new(OS.get_environment("CB_DEBUG_INTRO_T").to_float())
	comic.finished.connect(func() -> void:
		cinematic_playing = false
		SettingsTab.persist("intro_seen", true)
		on_done.call())
	get_tree().root.add_child(comic)


## What the run looked like when it ended. Mirrors what `RunBot._result()`
## reports, so human play can be compared directly against the 40-run balance
## instrument - which is the single most useful thing this telemetry produces.
func _run_report(outcome: String) -> Dictionary:
	if run == null:
		return {"outcome": outcome}
	var abilities: Array[String] = []
	for id: StringName in run.ability_ids:
		abilities.append(String(id))
	var relics: Array[String] = []
	for id: StringName in run.relic_ids:
		relics.append(String(id))
	var tiers := {}
	for id: StringName in run.ability_tiers:
		tiers[String(id)] = run.ability_tiers[id]
	return {
		"outcome": outcome,
		"seed": run.seed_value,
		"path_id": String(run.path_id),
		"act": run.act,
		"final_encounter": run.encounter_number(),
		"final_hp": run.hp,
		"max_hp": run.max_hp,
		"coins": run.coins,
		"abilities": abilities,
		"relics": relics,
		"ability_tiers": tiers,
		"reels": run.machine.reels.size() if run.machine != null else 0,
		"duration_sec": int(run_elapsed_sec),
	}


## The neon palette of the act the run is in (casino, then the office).
func apply_act_look() -> void:
	var act := run.act if run != null else 1
	NeonPalette.set_act(ACT_PALETTES[clampi(act, 1, ACT_PALETTES.size()) - 1])
	NeonTheme.apply_project()


const ACT_PALETTES: Array[StringName] = [&"casino", &"office"]


## Debug only: walk the history through the acts before `act` so the run
## stands at the first stop of that act with Encounter Value counting on.
func _skip_to_act(act: int) -> void:
	while run.act < act:
		for index in RunState.ACT_LENGTH:
			run.record_visit(&"boss" if index == RunState.ACT_LENGTH - 1 else &"combat")
		run.act_complete = true
		run.coins += 150
		run.advance_act()
	apply_act_look()


func _pick_story_event() -> StringName:
	# Each act offers only its own stories, and a story may close after a stop
	# (the Elevator, up to #7 of Act II).
	var stop := run.current_stop()
	var all_ids := Db.content.all_story_event_ids(run.act).filter(func(id: StringName) -> bool:
		var limit := Db.content.get_story_event(id).max_stop
		return limit <= 0 or stop <= limit)
	var settings := Telemetry.settings
	var ever: Array = settings.seen_stories if settings != null else []
	var picked := StoryPicker.pick(all_ids, run.seen_events, ever, rng.stream(&"map"))
	run.seen_events.append(picked)
	if settings != null:
		settings.seen_stories = StoryPicker.remember(all_ids, ever, picked)
		settings.save(Telemetry.SETTINGS_PATH)
	return picked
