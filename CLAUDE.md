# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Casino Brawyal — a slot-machine roguelike battler (Godot 4.5.2, GDScript, Windows desktop). v0.1 scope is Act I only: hero Ace, a 10-encounter run, boss Mr. Moneyman. The **canonical, living design source** is the designer's Google Drive doc + capabilities spreadsheet (not the local `docs/Casino Brawyal.docx`, which lags behind them):
  - Design doc: https://docs.google.com/document/d/1yWbfqCKe5GuJdXhmJmDMVm9Ww9olDnEpaovxXSe57aM/edit
  - Capabilities spreadsheet: https://docs.google.com/spreadsheets/d/1l_dCi7SLp1HjrRdsljdnNWHYpAfFt0cMjtxxClp1hO8/edit (tabs: Abilities - Ace, Abilities - Others/Queen WIP [future heroes, out of v0.1 scope], Relics, Enemies, Summons, Encounters)

  No Google Drive MCP connector is available in this environment; fetch both via `curl -sL "<url>/export?format=txt"` (doc) and `curl -sL "<url>/export?format=xlsx"` (spreadsheet, then unzip and parse `xl/worksheets/sheetN.xml` — see git history around the patch-0.17 content sync for a working converter script). When the doc/sheet and the shipped code disagree on a number, the doc wins (established precedent, patch 0.17 shop pricing and the full ability/relic/enemy rebalance) — ask the user only if genuinely ambiguous. **The boss is Mr. Moneybags** (designer's ruling, 0.117). The design doc says "Mr. Moneyman" and is the outlier here: the sheet, the enemy def and the shipped game all say Moneybags, and the designer confirmed it. Do not "fix" it back to the doc. The victory screen reads the name off the enemy def rather than a literal, because it used to shout "MR. MONEYMAN DEFEATED" at players who had just beaten Mr. Moneybags. (The boss intro video is gone, see the opening comic below.) The approved architecture spec is `docs/superpowers/specs/2026-08-18-casino-brawyal-design.md`.

The Godot binaries are NOT in git — they are expected at `tools/godot/Godot_v4.5.2-stable_win64.exe` and `..._win64_console.exe`. Always use the **console** exe for CLI work (the plain exe detaches from stdout on Windows).

## Commands

```powershell
# Full verification: import -> GUT tests -> smoke boot. Non-zero exit on failure.
powershell -File tools/verify.ps1

# All tests (GUT reads .gutconfig.json: tests/unit + tests/integration)
tools\godot\Godot_v4.5.2-stable_win64_console.exe --headless --path . -s res://addons/gut/gut_cmdln.gd -gexit

# One test file / one test
... -s res://addons/gut/gut_cmdln.gd -gtest=res://tests/unit/test_payout.gd -gexit
... -gtest=res://tests/unit/test_payout.gd -gunit_test_name=test_pair_pays_three_chips_of_that_suit -gexit

# Reimport assets (required after adding files, before any headless run)
... --headless --path . --import --quit

# Run the game / play a seeded headless combat transcript / screenshot a scene
tools\godot\Godot_v4.5.2-stable_win64.exe --path .
... --headless --path . -s res://tools/sim_cli.gd -- <seed> [enemy_ids...]
... --path . --resolution 1920x1080 -s res://tools/screenshot.gd -- res://scenes/screens/combat_screen.tscn 150 out.png   # needs a window, no --headless

# Windows build (templates in %APPDATA%\Godot\export_templates\4.5.2.stable)
... --headless --path . --export-release "Windows Desktop"   # -> build/CasinoBrawyal.exe

# AI art (Azure gpt-image; keys in .env)
node tools/art/generate_art.mjs [--dry-run] [--only <id,id>] [--force]
```

The balance instrument is `tests/integration/test_full_run_bot.gd`: 40 seeded full runs, prints `RUN BOT STATS` (win rate / avg death encounter). Run it after any content or damage-math change; **0/40 wins with avg death at encounter ~6.5 and avg coins ~109 is the current baseline at 0.130** (sheet 1.26: the new Ace numbers, Act I health and coin bands; it was 6.0 and 101 at 0.125, 5.8 and 103 with the Mighty relics at 0.128) (17 relics from the sheet; it was 5.8 and 104 at 0.124) (sheet v0.123: Chip Goblin lineups, higher coin rewards and prices; it was 4.9 and 66 at 0.121) (Drunk Patron lineups, the Rage fix and the sheet's Golem/Dealer/boss number changes; it was 4.7 and 62 post patch-0.116) (coins fell from 70 because the sheet's stories pay per-encounter rather than the old flat 40-60, so an early story is worth much less; depth is unchanged). The designer has seen this and asked to ship it as is: *"it was too easy before, maybe now it will be too hard - I want to see"*. So it is a deliberate setting, not a regression to chase. Note the bot barely moved when Ace's kit tripled in size (4.5 -> 4.7), because a random-play bot gets almost nothing from a kit whose value is in its conditions - treat the bot as a floor, not a measure of the new cards. Previously: **0/40, 4.5, 69 at 0.114, a WARNING not a target**: sheet v0.122 raised every enemy's health and rebuilt the Manager, while Ace's matching 25-ability kit is still unimplemented (pass 2). The bot dies four encounters earlier than it did in 0.113 because it is fighting the new enemies with the old hero. Expect this to swing back hard when the kit lands — do not tune anything against 4.5; 1/40, 8.1, 84 coins at 0.113; 0/40, 7.0, 65 coins at 0.22 (Elites are real mini-bosses and enemy debuffs last a full turn longer); 2/40, 7.3, 50 coins at 0.21 (0/40, 7.0, 40 coins at 0.20 pass 1 — the free Casino spin and the final shop moving back to #9 lifted coins; encounter 6.8 at 0.19 pass 2, 1/40 after 0.19 pass 1) (0/40 at 0.18, 2/40 at 0.17 — a 40-run sample, so treat single-digit win counts as noise and watch avg-death instead; avg coins dropped 67 → 37 when the guaranteed shop moved to #8, because the bot now reaches it and spends) (random-play bot — humans do much better). This number moves whenever ability/enemy numbers change — don't treat a shift as a regression on its own, just note the new baseline here.

## Architecture

**Sim/presentation split (the load-bearing decision).** All game rules are plain `RefCounted` classes under `src/core/` — no Node, no scene tree, no awaits, seeded `GameRng` injected (independent named streams: map/combat/shop/rewards). Every state change appends a typed `CombatEvent`; UI screens are *presenters* that send commands to the sim, then `drain_events()` and play one animation per event. Never put rules in UI scripts; never reference autoloads from `src/core/`.

- `CombatSim` (src/core/combat/): phase machine `ROUND_START → ASSIGNMENT → (end_assignment runs the enemy phase) → ROUND_START | ENDED`. Commands: `begin_round`, `assign_chip`, `unassign_chip`, `set_target`, `end_assignment`. Abilities auto-fire when their last socket fills; socketed chips persist across rounds; the tray discards at `end_assignment`.
- **Status timing (contract, patch 0.22, designer's rule):** *buffs tick down at the START of their owner's turn, debuffs at its END.* `statuses.json` carries the split as a `kind` field and `StatusRules.DURATION_BUFFS`/`DURATION_DEBUFFS` mirror it. The hero's turn starts at `begin_round()` and ends at `end_assignment()` **before** the enemy phase; each enemy's turn brackets its own action in `_run_enemy_phase` (including a skipped one, so a Stun is spent by the action it skipped). `CombatActor.on_turn_start()` also clears that actor's Block — for an enemy that is its own slot in the enemy phase, not the hero's round start, or the Chip Golem's 20 Block would be gone before Ace could swing at it. Before 0.22 everything ticked once, together, after the enemy phase, so an enemy's Weak 2 on Ace lost a stack before he had acted under it once.
- Damage order (contract, tested): base + Strength → Weak (−25%) → **Vulnerable (+50%)** → Block → HP, per hit instance. Vulnerable was 25% in code from 0.1 to 0.113 while every version of the sheet read 50% — corrected in 0.114, doc wins. **`CombatSim._build_intent_entry` runs the announced damage through `StatusRules.damage_taken(..., hero)` too**, so an intent already carries the hero's Vulnerable; showing the pre-Vulnerable figure and then hitting 50% harder was lying about the one number a turn is planned around (0.114). **Multistrike** adds to an attack's instances and **Rage** adds its stacks to every hit of the next attack, then is spent (`RAGE_PER_HIT`, designer's call). The `damage_dealt` event carries all three of `amount` (the full hit), `hp_lost` and `blocked` — presenters must step the HP bar by `hp_lost` and spend the block readout by `blocked`, never by `amount` (patch 0.18: doing the latter dropped the bar and let the next `refresh()` spring it back, so Block read as a heal). Rounding is **half-up** (patch 0.1); Weak min 1. Weak/Vulnerable pcts are overridable per-combat (`CombatSim._weak_pct`/`_vuln_pct`) but nothing currently overrides them — the old High Stakes relic that did was removed in patch 0.17 (replaced by Winner's Aura, a plain `apply_status` effect).
- Payout ruling (`payout.gd`): 1 chip per landed symbol, +1 bonus chip per suit with 3+ matches. Machine starts at **3 reels** (patch 0.12: designer reverted the 4-reel compensation — bot win rate dropped to 0%, flagged as a balance risk). Each `Reel` raffles from its own **pool** (doc "Behavior → Combat → Slot Machine", implemented patch 0.18): `POOL_COPIES` (**2** since v0.19, was 3) instances of every symbol on that reel, drawn without replacement, **refilled with `REFILL_COPIES` = 3 once empty (the doc's "Pool Refresh" line, read literally in 0.122; flag it if that line was just stale)**; `set_symbol()` clears the pool so a sticker takes effect immediately. Marginal odds are unchanged — this only bounds streaks and droughts.
- **Enemy passives are data** (patch 0.22): an enemy def may carry `passive` = `{"type": "bust"|"break"|"loan", ...}`, validated against `ContentDB.KNOWN_PASSIVES`, and every `intent` key is whitelisted by `KNOWN_INTENT_KEYS` (a typo in an intent extra used to fail silently). `CombatSim.on_enemy_damaged()` — called by `EffectInterpreter` right after `damage_dealt` — runs **Bust** (Dealer: when its HEALTH reaches 21, once, stun it and erase its Strength; a health threshold since 0.130, it used to tally damage) and **Break** (Chip Golem: a random chip to the player per 20 HP lost). The **Loan** passive interrupts `begin_round`. New intent extras: `self_block`, `gift_chips` (handed over AT ONCE since 0.130: on an enemy's turn they land in the tray, which carries into the next round, so they wait for the player's next turn) and `absorb` (clears every socketed chip). **The Dealer's old blackjack raffle is gone** — no `_raffle_blackjack`, no `blackjack` intent key, no "BUST!" intent text.
- **Loans carry their own offer condition** (sheet v0.122, patch 0.114): a `requires` field on the loan def, linted against `ContentDB.KNOWN_LOAN_REQUIREMENTS`. `"wounded"` hides a loan while the hero is at full health, which is how the sheet's "If the player has full health, don't offer this" note on both healing loans was expressed (**no shipped loan uses it since 0.130**: the designer said not to hide the heal loan any more, the mechanism stays for a later one) — as data on the loan, not an id list in the sim (`CombatSim._loan_offerable`).

**Options In Combat / Loans** (doc "Options In Combat" + "Loan", patch 0.22): `Phase.CHOICE` sits between ROUND_START and ASSIGNMENT. `begin_round` shows the intents, then stops and emits `choice_offered` if a living enemy's `loan` passive is due (rounds 1, 4, 7…); `choose(index)` applies the reward, pushes `{id, turns_left}` onto `hero.loans` and calls `_finish_round_start()` (spin → gift chips → ASSIGNMENT). The countdown ticks with the hero's debuffs at the end of his turn and the penalty fires at zero — it can be blocked and it can kill. Loans live in `data/loans/loans.json`; `add_chips` accepts `"suit": "random"`, and `heal`/`lose_hp` work inside combat. **Both bots must resolve `Phase.CHOICE`** or they deadlock (`GreedyBot.play_combat`, `tools/sim_cli.gd`).
- Unit positioning (doc "Behavior → Unit Positioning", patch 0.18; per-actor seating 0.21): each side has 4 fixed slots. `CombatSim.enemies` is ordered **centre-outward** (index 0 nearest the middle of the screen) and that order is also the enemy phase's left-to-right acting order. `combat_screen.initial_slots(n)` seats the opening line (**1 unit → slot 1** — designer's call in 0.21, the doc's table still says the third slot; 2 → 0,1, 3 → 0,1,2, 4 → all) and after that **a slot is assigned once per actor and never recomputed**: `_enemy_slot_of` persists, `seat_summon(order, seats, new_id)` (pure, unit-tested) gives a summon the free slot nearest its summoner on the inward side or, with no room, pushes the summoner and everything outward of it one slot further out (the doc's rule). Dead views move to `_corpse_views` and keep their slot until the sim's `actor_removed` clears the corpse — the 0.19–0.20 code recomputed slots from the head-count on every change *and* left dead views in the row while forgetting them, which is why the line shifted on every summon. Summons insert *inward* of their summoner in the sim (`_summon_slot()` reclaims a dead ally's inner slot first, emitting `actor_removed`).
- **Mark is a toggle, not a stack** (designer, 0.118): `_op_apply_status`
  sets it to 1 whatever the stacks asked for, and Cash In erases it outright.
  Before, three Marks bought three separate Cash Ins. **Reversed in 0.121**
  (designer: Sharp Edge "shouldn't deal damage when a Mark is applied to a
  target that's already marked"): the "when you Mark" triggers fire only when
  the Mark goes ON an unmarked enemy (`was_marked` in `_op_apply_status`).
  `test_patch_121.gd` walks every marking ability against Sharp Edge.
  **The hero's Rage is real since 0.121**: Slow Playing granted stacks for
  nine patches and nothing read them. `EffectInterpreter._deal_damage` adds the
  hero's Rage to every hit and `_spend_rage` clears it after the attack
  (`rage_spent`); `preview_damage` includes it so the card's number is true.
- Ace's kit comes from the capabilities spreadsheet (see the Google Drive links above): Mark/**Cash In — since v0.19 each ability carries its own payoff**, `{"op": "cash_in", "effects": [...], "else_effects": [...]}`: it consumes one Mark **from the selected target only** and runs `effects`, or runs `else_effects` when nothing is marked (the sheet's "Deal X instead" wording; an ability with no `else_effects`, like Bust, does nothing unmarked). The old flat `CombatSim.CASH_IN_BONUS` is gone. Nested effect arrays are linted recursively by `ContentDB._validate_effect`. Also: per-turn limits (`per_turn`), **per-combat limits (`per_combat`, never reset by `begin_round` — House Edge and Face Reader)**, passives (fire each round start after activation), `bonus_mode: replace`, effect `condition`s (KNOWN_CONDITIONS), and a `target: "random_enemy"` damage variant (patch 0.17, High Roller relic). Enemies: hp_min/hp_max rolled per combat, brains (see below), `summon`/`heal_allies`/`ally_attack_again`/`blackjack`/`self_heal` intent extras.
- **The map is authored, not generated** (doc v0.122, patch 0.114). The doc replaced ten patches of procedural placement rules with six predefined **Paths**: a run picks one at its first map screen and walks it to the boss. They are transcribed from the sheet's *Encounter Choices* tab into `data/encounters/act1_paths.json` (regenerate with the converter in `scratchpad/s024/paths.py` rather than retyping). `MapGenerator.next_options(db, run, rng)` just reads the pair for the current encounter; `RunState.path_id` remembers which path and is serialised, and a save without one is adopted into a path on its next ask. **The old guarantees are now properties of the data** — #1 combat, #10 boss, two Elites after #3 two encounters apart, a Shop at #9 beside the Rest — and `test_map_generator.gd` asserts them against the shipped paths, so a designer editing the sheet still gets a failing build rather than a broken run. `MapGenerator` takes the `ContentDB` as its first argument (it is `src/core/`, so it must never touch the `Db` autoload).
- **Elite replaced Hard Combat in patch 0.22.** The type is `&"elite"` everywhere and it has **no buffed/advanced variants**: it draws from the sheet's own Elites pool via `ContentDB.elite_lineups()` (lineups carry `"elite": true` and sit at stage 0, so `lineups_for_stage` never offers one as a normal fight), and the relic is Elite-only (`reward_screen` and `RunBot._play_combat` each implement that rule — keep them in sync). `RunState.from_dict` migrates an in-flight save's `hard_combat` history and pending encounter to `elite`.
- Casino (doc v0.120, patches 0.21–0.22): the visit is **one game of three** (`src/ui/casino_screen.gd` is a hub; the games are `src/ui/casino/{slot_game,dice_game,relic_hunt}_view.gd` over pure logic in `src/core/run/`). **Slot Machine**: the spin is free; the prize table gained **Empty Money Sack** (−10×enc coins) and **Multiple Broken Hearts** (−2×enc health) in v0.122 while the four stickers halved to 5% each, and **the doc's table now sums to 80, not 100** — `CasinoGame._draw()` rolls over `total_weight()` so every listed share stays in proportion (flagged since the 0.21 report). **Dice Game** (`DiceGame`): roll toward exactly 10, bust past it, cash out for enc × count. **Find the Relic** (`RelicHunt`): 1 blank / 3 gold / 1 unowned relic, shuffled, one pick. `RunBot` plays a random one per visit, so all three are in the balance instrument.
- Statuses: **Frail** (sheet v0.120, the Server's Spilled Drink replaced Weak 2 with Frail 2) is a duration status; `StatusRules.block_gained()` taxes every Block an ability op grants by 25% half-up, applied through `EffectInterpreter._grant_block()` for all three block ops, and `CombatSim.preview_block()` is the same function so a card's printed Block is what it actually grants (patch 0.22). Sheet v0.122 numbers (patch 0.114): Bouncer 56–60, Server 25–30, **Dealer 51–55 with the Bust passive** (2×3 on its first two moves), **Manager 61–65, rebuilt to Summon a Server → loop Strength 5, Deal 10** (it applies no Vulnerable or Weak at all any more — `performance_review` is gone, `take_charge` replaces it), Chip Golem 100–109 shedding a chip every **30** health (Bash 22, Crush 3×7), Loan Shark 100–109, boss **150–160**. The boss summons ONE Bouncer and his heal move is `heal_allies` 20 + Strength 3 — `heal_allies` includes the boss himself (pinned by `test_patch_113.gd`).
- Economy: combat gold comes from each lineup's `gold_min/gold_max` (sheet values; patch 0.17 grew the lineup pool to 3 per stage — 15 non-boss lineups across stages 1–5). **Combat gold is the sheet's, per stage: 27–33 / 37–43 / 47–53 / 57–63 / 67–73, boss 0, Elites 77–83** — `test_patch_113.gd` pins every lineup and every gold band against a transcription of the sheet's Encounters tab, because nine of the sixteen lineups had quietly drifted from it by 0.22. (The doc's Rewards section used to say Encounter × 8–12; the designer confirmed the sheet wins in 0.18, 0.19 and again in 0.113.) Relic prices live on the relic defs (the doc now says "In Sheet", resolving the 0.18 conflict); shop reel **75+75/purchase** (doc v0.121, patch 0.113), stickers 10+5×enc, abilities 30–50. Machine caps at **6 reels** (doc v0.19, was 8). Balance is WIP — sheet numbers are the designer's, hero HP/start-reels/dealer-raffle were tuned here.
- `EncounterFactory.combat_config()` is shared by the `Game` autoload and `RunBot` so flow rules can't drift.

**Ace's kit is the sheet's `Abilities - Ace` tab, 25 abilities** (patch 0.115).
The tab was swapped deliberately by the designer — the old roster is now
`Abilities - Ace OLD` and is dead. Regenerate the JSON with the transcription
script rather than hand-editing (`scratchpad/s024/kit_data.py`), and note the
count is **25, not 29**: the extra entries in the trailing columns of rows 16–19
are the designer's scratch space, confirmed with him.

Five mechanics the kit introduced, each shared by several cards:
- **Earn** is the doc's name for adding chips. Implemented as the existing
  `add_chips` op with two new suits: `"random"` and **`"used"`**, which hands
  back a chip the ability was paid with (Hit, All In). `"used"` reads
  `CombatSim.active_ability().filled`, so it only works while an ability is
  resolving — before `ability.clear()`, which runs after the effects.
- **Triggered passives.** `passive: true` with no `passive_trigger` still fires
  at every round start (House Edge, Face Reader). With a trigger it waits for
  that instead — `"earn"` (Chip Tricks) or `"mark"` (Sharp Edge), fired from
  `CombatSim.on_chips_earned()` / `on_enemy_marked()`. A triggered passive's
  `active_effects` is the "Active:" half that runs the turn you play it;
  `effects` is what the trigger runs later. `_fire_triggered_passives` guards
  re-entrancy, or a passive that Earns would fire itself forever.
- **`damage_per_ability`** (The River) multiplies by
  `abilities_fired_this_round`, which is incremented *before* effects run — so
  The River counts itself and can never deal nothing.
- **`damage_bonus_pct`** (All In) sets `CombatActor.damage_bonus_pct`, applied
  in `StatusRules.attack_damage` with Strength and *before* Weak, and cleared in
  `on_turn_start()` beside Block because "this turn" means exactly that.
- **`strength_per_weak`** (Slow Playing, Strength not Rage since 0.130) counts the Weak **stacks the card itself just applied** (`CombatSim.weak_applied`, reset per ability; it counted every Weak on the field until 0.131 and snowballed) across living
  enemies, not enemies-with-Weak.

**Suits can be conditions** (`socket_has_suit` / `socket_lacks_suit` +
`condition_suit`): Rainbow reads Club and Heart *independently*, which the
single `bonus_suit` slot cannot express. `target_weak` / `target_not_weak` and
`any_enemy_weak` / `no_enemy_weak` serve Bluff Call and Safe Play — note Safe
Play asks about the whole field, Bluff Call about the target.

**A `bonus_suit` without `bonus_condition` is silently inert** —
`AbilityState.bonus_active()` requires `bonus_condition == "all_slots_bonus_suit"`.
That had quietly disarmed two cards' suit bonuses; the generator now always
pairs them.

**A child node cannot draw outside an `AbilityCard`** (patch 0.116). The card
is a `PanelContainer`, so a container lays out EVERY child into its inner
content rect. The 0.115 glow ring was a child with `PRESET_FULL_RECT` plus
`show_behind_parent`: the container clamped it inside the card and the panel's
own opaque background then covered it. It was built correctly on every
qualifying card and painted where nothing could see it, which is the worst
shape a bug can have. Anything that has to reach past the card's border is
drawn by the card's own `_draw` (a Control's draw is not clipped to its rect)
or given `top_level = true` like `_keyword_panel`.

**Card Glow** (doc "Glow", patch 0.115; made visible 0.116): `AbilityCard.wants_glow(def, sim)`
walks the whole effect tree and returns true for a Cash In while anything is
Marked, or a Weak-synergy card while a Weak enemy exists. The doc lists Knights
too; no Knight exists in the game. The glow is re-evaluated on every card
refresh *and* whenever a status lands on an enemy.

**Ability upgrade tiers** (doc "Ability Upgrades", patch 0.19 pass 2): every ability ships a `tiers` array of exactly `ContentDB.MAX_TIER` (2) **sparse overrides** — silver then gold — merged over the base item, so a tier can change any field (Color Up's tiers change `per_turn`, House Edge's swap the op entirely), not just a number. `ContentDB` resolves one immutable `AbilityDef` per tier and `get_ability(id, tier)` clamps; the tiers must be separate objects because `AbilityState` holds its def **by reference**, so a shared mutated def would leak an upgrade into later runs. Ownership is `RunState.ability_tiers` (id -> 0/1/2) beside `ability_ids`, never encoded into the id — the id is the ability's identity at ~13 call sites. `acquire_ability()` upgrades a duplicate instead of stacking; `_forget()` clears the tier so a trashed gold ability returns to the pool at base. **There is no storage/"Unequipped" tier as of v0.20** (designer call; matches the doc's Ability Choosing Screen, which lists only Equipped and Trash — the doc's *Layout Tab* line still says otherwise and is stale): an owned ability is either equipped or in the single trash slot, a 7th goes straight to the bin, and `STORAGE_CAP`/`stored_ids()`/`unequip()` are gone. `EncounterFactory` passes `ability_tiers` into the combat config. `Rewards.upgradeable_pool()` is the single pool both the reward screen (1 of 3) and `ShopStock` (4 offers) draw from: everything with `can_upgrade()` true, owned or not, uniform, gold excluded. **"starter" only means Ace begins the run holding the base version** — starters are offered like anything else (designer call, 0.19); do not re-add a `pool != "starter"` filter. Upgrades cost the same 30-50 as a new ability. `TierStyle` (`src/ui/combat/tier_style.gd`) owns the shared silver/gold look so every surface agrees.

**No long dashes in anything a player reads** (designer's rule, patch 0.116).
Em and en dashes are out: use a comma, a colon or a full stop.
`tests/unit/test_copy_style.gd` scans `data/` and `src/ui/` and fails the build,
because a rule nobody can see being broken gets broken again in a month. Source
comments are ours, not the player's, and are out of scope.

**Content is JSON, not .tres.** Everything (abilities, enemies, relics, statuses, lineups, story events) lives in `data/*/*.json` as `{"type": ..., "items": [...]}` and is parsed/validated by `ContentDB.load_all()` — unknown suits/ops/statuses/ids fail loudly, and `tests/unit/test_content_db.gd` doubles as the content linter. Behavior is a declarative effect-op DSL (`{"op": "damage", "amount": 3, "times": 2}` etc.) executed by `EffectInterpreter` (combat) and `RunEffects` (run level: coins/hp/relics). New ops must be registered in `ContentDB.KNOWN_OPS` and implemented in the matching interpreter. Relics declare a `trigger` from `ContentDB.KNOWN_TRIGGERS`; `CombatSim._fire_relics()` fires them at fixed points (skipped when `effects` is empty — a few relics like the Emblems/Lucky Foot are still special-cased directly in `CombatSim` instead of going through the op DSL). Enemy moves support `intent.debuffs` (hit the hero) and `intent.self_status` (buff the enemy); `EnemyBrain` types are `sequence` (loops a step list) / `weighted` (+`no_repeat_last`) / `pair_then` (a designer-notation reading of the sheet's "X → Y / Y → X, Z": a shuffled opening pair then a fixed tail, looping) / `intro_loop` (plays `intro` once in order, then loops `loop` — used by the boss and, since patch 0.17, the Manager) / `phased` (hp thresholds). The sheet's brain-order shorthand is genuinely ambiguous in places; treat any interpretation of it as a judgment call worth a quick sanity check against the resulting gameplay feel, not a literal spec.

**Story encounters are the sheet's `Story - WIP` tab, five of them** (patch
0.116): Lost Soul, Risky Dealings, Guarded Treasure, Quick Catch, Cheap Tricks.
They replaced five placeholders that had shipped since v0.1 and had nothing to
do with the sheet. Regenerate with `scratchpad/s024/stories.py`. The tab is
1000 rows tall because that is Google Sheets' default empty grid, not because
there are 1000 stories; there are five.

Three run-level ops arrived with them (`RunEffects`, and registered in
`ContentDB.KNOWN_OPS`):
- **`per_encounter`** on `gain_coins` / `lose_coins` / `lose_hp`, because the
  sheet prices almost everything as "[Encounter Value X n]". It multiplies by
  `run.encounter_number()`, so encounter 1 still pays. An explicit `amount`
  still wins.
- **`grant_sticker`** with a named suit or `"random"` (Cheap Tricks).
- **`casino_spin`**, one pull on `CasinoGame`'s prize table, resolved in place.
  The sheet's note on Lost Soul is "grants a use of the Slot Machine in the
  Casino Encounter": the reward is the spin, not a visit, so it does not route
  to the casino screen.

**A story choice can pick a fight** (Guarded Treasure): `"then": "combat"` plus
`bonus_rewards`. `Game.story_started_a_fight()` re-points the pending encounter
at a combat (`record_visit` already ran when the story was chosen, so it must
not add a second entry to the history) and stages the prize on
`RunState.bonus_rewards`. **`combat_finished` pays it on the win and clears it
on the loss** — the relic is the prize for beating the guards, so the story
screen must never hand it over itself.

**Exactly five autoloads** (`project.godot` order matters: Db before Game): `Db` (loads ContentDB), `Game` (RunState + screen routing + cinematics + `current_screen_path`, used by HeaderHud to hide itself outside a run), `Fx` (shake/hit-stop/floating numbers, plus the custom cursor — `Fx.init_cursor()`/`Fx.set_cursor_grabbing()`), `Telemetry` and `Audio` (both inert headless, both reference no other autoload; see their sections). `Game.goto_screen()` swaps children under Main's ScreenRoot — it must `remove_child` before `queue_free` (same-name siblings get auto-renamed otherwise). The **shop** (`src/ui/shop_screen.gd`) is laid out to the mock in the doc, which the text export drops — pull the doc as `?export=zip` to get its images (`image4.png` is the shop, `image2.png` the Ultimate reference). It hides `ScreenBase`'s title/content stack and draws its own board, and reuses `LayoutTab.AbilityChit` / `LayoutTab.DropZone` rather than adding a third copy of the drag-and-drop classes. Screens extend `ScreenBase`; combat UI components (`src/ui/combat/`) are built procedurally in code rather than as .tscn files — scene files here are one-node skeletons. `AbilityCard` and `UnitView` keep **constant frames** and shrink their own text to fit (`_fit_description_font`, `_name_font_size`) — measure with `get_theme_font(...)` only after the Control is in the tree, or the theme variation's real font is not what you measured. Relic art goes through `SuitAssets.relic_texture(id)`, which falls back to the house chip — the two relic UIs used to interpolate the path by hand and silently render *nothing* on a miss, which is how Gambler's Confidence went invisible after its rename. A `Button.icon` is drawn at the texture's native size: suit/relic art is 1024px square, so put it in an inset child `TextureRect` (the socket pattern) rather than assigning `icon`.

**Header numbers never move** (patch 0.22): every numeric label in the header reserves a fixed `custom_minimum_size.x` measured from its widest reading in the real theme font (`_reserve_number_widths`, deferred because a Label only resolves its theme font inside the tree) and is right-aligned in it. Alfa Slab One has proportional digits and both header rows are positioned each frame from their own measured width, so without this `00:01` → `00:11` dragged every sibling sideways once a second. **The HP reading is the exception to the right-alignment** (patch 0.113): it is LEFT-aligned in its column and shares a 5 px `health_box` with the heart, because right-aligning a two-digit reading inside a `999/999` column parked it a thumb's width from the icon. `_reserve()` takes the alignment as an argument for exactly this.

**Persistent header UI** (patch 0.17, `src/ui/header_hud.gd`): `HeaderHud.attach()` is called once by `main.gd` and lives in `Main`'s `HudLayer` (a `CanvasLayer`, layer 10) so it survives every `goto_screen()` swap underneath it. It shows **Ace's portrait medallion and HP** (0.21, the Slay the Spire reference bar — `Portrait` draws `ace_portrait.png` through a UV-cropped circle polygon; the heart is `icon_health.png`, not `fx_heal.png` which has a cross) then Relics (top-left), and a Gold/Encounter/Timer/Layout/Settings group (top-right, patch 0.18 — screens must not draw their own gold tally, and must keep content below `HeaderHud.BAR_HEIGHT`). **The HP it shows is `Game.live_hp` when ≥ 0, else `run.hp`**: `run.hp` is only written back when a fight ends, so the combat screen publishes its own panel's *shown* value (`_publish_hero_hp()` after every hero hit/heal/refresh) and `Game.goto_screen()` resets `live_hp` on any non-combat screen. The header hides on `HIDDEN_SCREENS` (main menu, game over, victory), and opens `LayoutTab`/`SettingsTab` (the Layout Tab's machine view is read-only again since 0.21 — sticker placing moved to the **Sticker Applying screen**, `src/ui/sticker_screen.gd`, which `Game._after_encounter()` opens ahead of the loadout check whenever `run.sticker_inventory` is non-empty; the cursor becomes the held sticker via `Fx.set_cursor_sticker()`) — full-screen overlays also added to `HudLayer`, not to `get_tree().root` (a plain Control added directly under the root Window does not reliably resolve anchor percentages against the true viewport size the same frame it's created — position overlays from `get_viewport_rect().size` explicitly instead of trusting anchors on a freshly-instantiated Control).

**The backgrounds are living paintings** (patch 0.119, designer: "make it more
alive"). `LivingBackdrop` (`src/ui/fx/living_backdrop.gd`) replaces the plain
background `TextureRect` in combat and on the main menu with three layers over
the same still art: the painting through `assets/shaders/living_backdrop.gdshader`
(a slow Ken Burns drift plus a few pixels of mouse parallax, curtain sway at the
edges, lights that pulse and flicker inside ellipses, background reel windows
that scroll, warm haze low in the frame; and for the night exterior rain, wet
ground shimmer, two searchlights sweeping the clouds and lightning now and
then), gold dust motes (`CPUParticles2D`, so headless and GPU-less machines are
fine), and a foreground curtain cutout (`assets/backgrounds/curtains_overlay.png`
through `curtain_cloth.gdshader`) that moves with more parallax than the room.
Rules worth keeping:
- **Regions are ellipses and rectangles in the painting's own UV** (the
  `TextureRect` covers, so UV is the painting regardless of window size),
  measured off the 1536x1024 art by eye in the two presets `casino_floor()` and
  `night_exterior()`. No hand-painted masks anywhere. Uniform arrays are set as
  `PackedVector4Array`.
- **"Subtle, always alive" is the designer's call**: amplitudes are tuned so
  you notice the motion when it stops. `CB_DEBUG_BACKDROP_LOUD=1` multiplies
  them for review, and a two-frame pixel diff is how to check a region lands
  (a chandelier pulse of 0.13 read as still in a diff; 0.18 is the floor).
- **The curtain overlay draws above the painting and below everything else.**
  The Flush card already overlaps the painted right curtain, so a curtain in
  front of the UI would cover it. The generated art came out at 22% of the
  frame per side; `tools/art/spread_curtains.py` slides both to 14% and is
  named as the entry's `post` step in the manifest, so regeneration is
  reproducible without re-rolling the art.
- `react(strength)` kicks the fabric; `combat_screen` calls it beside
  `Fx.shake` for hits of 12 or more, so the room and the camera answer the
  same blow. `UnitView` also breathes now: `_sprite` hangs off a `_breath`
  wrapper that bobs 2 px on its own clock, so the pose tweens on the sprite
  never fight it.

**The slot machine** (doc "Assets → Gameplay Elements", patch 0.22): `SlotCabinet` (`src/ui/combat/slot_cabinet.gd`) is the golden machine — a generated marquee, reel window and coin drawer, plus a lever. The window and drawer art each carry a **flat magenta rectangle that `chroma_key.gd` turns into a real hole**, so the cabinet is drawn OVER live content that shows through it; that is why every existing animation still works untouched. Its bands are nine-sliced **by hand in `_draw`** (a `NinePatchRect` would draw the 1500-px source margins) with the slice margins measured off the keyed PNGs into `WINDOW_HOLE`/`DRAWER_HOLE` — **regenerating that art means re-measuring those constants**. Textures are `preload`ed: a `load()` inside `_draw` hands back a placeholder that paints a flat white rectangle. Modes: COMBAT (reels + chip tray), CASINO (prize reels + the result line in the drawer), GRID (a symbol grid, used by the shop, Layout tab and Sticker screen). `refresh_layout()` after the reel count changes — a plain Control gets no sort-children notification.

Patch 0.114: the drawer gets **no dark recess and no coloured well** — the chips lie straight on the chassis's own maroon wood, which is the plank the drawer frame is painted in. `ChipTrayView._well_style()` returns a `StyleBoxEmpty` on purpose; anything drawn there hides the plank.

Patch 0.113 added a drawn **chassis** so the three bands read as one machine instead of three loose pictures: `draw_chassis()` runs on a `_backdrop` layer added BEFORE the content (so the reels and chips still draw over it) and fills the bands' transparent padding with a body slab and a dark well behind each hole; `draw_cabinet()` then adds two side rails, a bolted coupler across the window/drawer seam, the lever on a bracket, and a **chase of bulbs** seated `BULB_INSET` in from the outer edge and driven by `_process`. `pull_lever()` swings the lever on every spin and `celebrate()` runs the chase hot on a payout; both machines call them. Anything drawn from the geometry must use `custom_minimum_size.y` and `size.x - _lever_width()`, never a stretched `size.y`.

**Use limits are printed on the card** (doc "Per Turn & Per Combat", patch 0.113): `AbilityCard` puts a lavender `N Per Turn` and/or a peach `N Per Fight` pill flush in the top-right corner, stacked when both apply. It replaced the 0.13 icon badge, which said "limited" without saying to what and showed nothing at all for `per_combat`. No shipped ability carries both limits yet — the stacked case in the doc's mock is implemented but unused.

**`ReelStrip` is one widget for both machines** (patch 0.22; the Casino used to keep a duplicate). Geometry and feel are properties (`window_size`, `face_height`, `strip_faces`, `base_duration`, `stagger`, `stop_flash`, `framed`, `shrink_to_fit`, `face_provider`, `filler_pool`), and **the strips scroll DOWNWARD**: the landing cell is `LANDING_INDEX = 1` near the top and the strip starts far above it, so `position:y` increases as the faces fall. `reel_centre(i)` is where that reel's paid chip comes from.

**Combat layout and VFX** (patch 0.21): the bottom band spans the full width with a **fixed `MACHINE_WIDTH` area** for the machine on the left and the ability row filling the rest — `ReelStrip.scale_for(count)` shrinks reels to fit `MAX_ROW_WIDTH` (530 since the cabinet and its lever take the rest) at 5–6 reels, so buying reels never moves the cards, and six 190-wide cards fit. **Pass sits in its own strip between the enemies' band and the ability row**, right-aligned. The Dagger Slash is `SlashArc` (nested class in `combat_screen.gd`): three **non-overlapping rings** (purple, teal, white core) along a tapered circular arc plus seeded drybrush filaments, `material = _vfx._additive`, drawn in by `progress` over 0.10 s then dissolved — the rings must not overlap, because additive strokes piled on each other sum to white and the teal vanished. `_dagger_slash(at, angle, palette, scale)` takes a direction so Flush cuts from eight angles; `_impact()` is the same arc in red. **Patch 0.22: the default sweep is a quarter turn clockwise (`SLASH_ANGLE`, `ULTIMATE_ANGLES`, `IMPACT_ANGLE`) and the arc is offset by its own `belly()`** — the crescent is drawn on a circle centred on the node, so pinning that centre to the target put the target in the crescent's empty middle ("it goes around it"). It lands on **`UnitView.strike_landed`**, emitted on the strike/release frame of every pose animation (and after the plain-lunge fallback) — `play_slash()` only returns after the lunge, 0.09 s late. Flush's cut-in is the generated `ace_flush_splash.png` whipped in over a procedural purple `PaintStreak` (`_splash_cut_in()`, falling back to `_paint_streak_closeup()` when the art is missing). `Fx` handles `NOTIFICATION_DRAG_END` itself to reopen the hand cursor — the chip button that started the drag is rebuilt before the notification reaches it.

**The Choice screen** (doc "Choice", rebuilt patch 0.116, `src/ui/map_screen.gd`). **Since build 1.29 this describes the OLD screen, which is still in the file behind `MapScreen.USE_FLOORPLAN = false`; the live screen is the floorplan map, see "The floorplan map" below.**
header, the offered encounters as framed cards carrying an icon, a name and a
description, then `PathRibbon` (`src/ui/map/path_ribbon.gd`) underneath.
- The ribbon is **drawn, not built from child nodes**: the road, the fork, the
  dashes and the tokens all have to agree about one set of coordinates, and a
  Container would own those coordinates instead. It degrades to a coloured
  token with a letter when `assets/icons/encounter_<type>.png` is missing, so
  it worked before the art existed.
- Road solid up to the stop the player is on, then the fork, then dashed to
  the boss. **The solid run stops one short (`i < here - 1`)** or a stub of
  road draws straight through the split.
- The screen no longer prints HP and coins. `HeaderHud` has owned both since
  0.18 and this screen was drawing a second, quietly different copy.

**Run flow** (patch 0.21): `RunState.pending_encounter` holds the encounter being played (type, plus lineup+seed for combat, event for story, the serialised `ShopStock` and SOLD keys for the shop). `Game.choose_encounter()` sets it, `resume_run()` reopens it from the beginning, `_after_encounter()`/`combat_finished()` clear it, and screens call `Game.commit_encounter()` the moment their outcome is banked (casino spin rolled, story choice made, rest taken, treasure opened) so a save from there resumes at the map instead of replaying a reward. Without this, exiting to the main menu skipped the encounter because `record_visit()` runs at choice time. `EncounterFactory.combat_config()` honours `option.lineup` and reports `lineup` in the config for that purpose. `RunState.swap_abilities(a, b)` backs the drop-to-swap in both loadout UIs (equipped↔equipped reorder, equipped↔trash rescue).

**Block gain animates from every source** (patch 0.114): `UnitView.play_block_gain(amount)` draws a shield sweeping up the unit and pulses the HP panel, and the `block_gained` handler holds the beat for 0.34 s. The event was never missing — relic and start-of-turn passive grants fire at a round start, a beat *before* the reels spin, so the old 0.4 s icon was gone while the player was still watching the machine. Anything new that grants Block must go through `EffectInterpreter._grant_block` or emit `block_gained` itself, or it will be silent.

**Loan coins land immediately** (0.118, "Cash Advance should always give
coins"): while a loan's reward or penalty executes, `CombatSim.settling_loan`
is true and the interpreter routes `gain_coins`/`lose_coins` to
`sim.run_ops` + a `run_effect` event instead of `pending_rewards` (which a lost
fight never paid). The presenter applies each `run_effect` to `Game.run` as it
plays; `RunBot` applies `sim.run_ops` after the fight whichever way it went.
`RunEffects` already clamps `lose_coins` at zero: "taking as many as it can".
`TelemetryFilter` DROPs `run_effect` (the coins are on the run row).

**Every chip arrival is animated from where it came** (0.118): `chips_generated`
carries `source` (`earn` from an ability's `add_chips`, `gift` with the
promising enemy's `actor`, `break` from the Golem) and the presenter flies a
chip from Ace, the giver or the Golem into the drawer, then
`ChipTrayView.reveal(suit)` steps the shown count up by one. `spin_resolved`
reveals only its own `payout`. **Do not call `_tray_view.refresh()` on an
arrival**: the sim has already put every later chip in the live tray, so a
refresh exposed the Loan Shark's gift before its flight (designer's note). The
old `ABILITY_ANIMS` "chip" arm is gone; it only ever covered Color Up, which is
why Hit and Card Trick had no Earn animation.

**Combat carries the run's max HP** (0.118): `EncounterFactory` passes
`hero_max_hp` and `CombatSim` builds the hero from it, not the hero def's 80.
Before, a max HP raised by a story or relic showed in the header and not on
the panel ("Max HP numbers in the UI and below the character are
inconsistent").

**An Elite is fought once per run** (designer, 0.118): `RunState.fought_lineups`
(serialised) is recorded by `Game._start_combat` and `RunBot` the moment a
lineup is drawn, and `EncounterFactory` draws an Elite from the ones not yet
fought, falling back to the whole pool only when every Elite has been. A
pinned (resumed) lineup still wins, so a save never re-rolls its fight.

**`UnitView.refresh()` vs `refresh_statuses()` vs `refresh_block()`** (patch 0.113 — "health drops more than it should, then rises back up to the correct number"): HP and Block are the two ANIMATED readouts, stepped hit by hit by `apply_damage_display(hp_lost, blocked)`. The sim resolves a whole multi-hit attack synchronously before its first hit is drawn, so any *absolute* re-sync landing between two `damage_dealt` animations snapped the bar to the final HP and the remaining hits then subtracted again — undershoot, then a bounce back up on the next refresh. `refresh()` now re-syncs everything, `refresh_block()` only the shield, and `refresh_statuses()` only the pips/passive/loans/Mark. **Every mid-attack call site must use the narrow ones**: `status_applied`, `turn_started`/`turn_ended`, `rage_spent`, `enemy_busted` and `passive_counter` take `refresh_statuses()`, `block_gained` takes `refresh_block()`; only `healed`, `round_ended` and `_refresh_all` keep the full one. **The three `loan_*` handlers moved to `refresh_statuses()` in 0.118**: a loan coming due emits `loan_due` and THEN its `damage_dealt`, so the full refresh in `loan_due` snapped the bar to the already-resolved HP and the hit subtracted again ("you take damage and then heal back up for your block"). `turn_started` also calls `refresh_block()` now, because the sim spends Block at the start of its owner's turn and the shield should read zero on that beat. 0.22 added four of those call sites at once, which is when the bounce became visible.

**Passive plaques are badges** (0.118): `PassiveChip` draws `icon` with the
number in a strip under it (`passive_bust.png`, `passive_break.png`), and the
Loan Shark shows the badge alone (`show_value = false`; its countdown "serves
no purpose for the player"). The tooltip's number comes from the def
(`every` / `threshold`), because the keyword prose said "every 20" for two
patches after the sheet moved the Golem to 30.

**Ability lists show the real cost and the limits** (0.118): the reward screen
and both shop views use `AbilityCard.cost_row(def)` (suit art, the socket's own
ghost textures) and `AbilityCard.limits_row(def)` (the Per Turn / Per Fight
pills) instead of "Cost: H S" letters. Keep new ability surfaces on the same
two helpers.

**Chip placement on abilities** (doc, 0.118): `AbilityState.placement_slot(suit)`
is the rule, pure and tested: the first empty slot asking for that suit, else
the leftmost empty `any`, else -1. `AbilityCard._can_drop_data/_drop_data`
accept a drop on the card body with it; the socket buttons keep their exact
slot drop for aimed placement.

The Rest node icon is a chair (`encounter_rest.png`, regenerated 0.118), not
a campfire; Pocket Rockets is "Deal 6 damage twice" (sheet 0.117); the Absorb
keyword reads "Consume all chips left on abilities."

**Enemy passives are worn as permanent buffs** (patch 0.113): the running number lives on `CombatActor.passive_counter` (not in a sim-side dictionary), is seeded by `CombatSim.passive_start(def.passive)` at spawn, **counts DOWN** and fires at 0 — the Dealer's Bust from 21, the Chip Golem's Break from 20 — and every change emits `passive_counter {actor, value}` so `UnitView` can tick its plaque. `_build_intent_entry` publishes the same field, so the panel and the plaque cannot disagree. Before 0.113 it counted UP in `_passive_counters` and nothing showed it.

**The presenter's busy flag is a single point of failure, and it is watched**
(patch 0.118). Every interaction is gated on `_busy`; `_play_events` is awaited
and sets it back. A script error inside ANY awaited handler aborts that
coroutine, the `await` never resumes, and `_busy` stays true forever: every
drop, click and Pass is ignored while the animations keep going. That is the
designer's "the game gets completely stuck the first time you Mark an enemy",
which did not reproduce here in six configurations (sim, standalone, three
real-run drives, the exported exe). GDScript cannot catch it, so `_process`
watches: past `BUSY_WATCHDOG_MS` it logs the event being played, records a
`presenter_stuck` telemetry row, clears the flag and re-syncs. **The player's
`godot.log` is the diagnostic**: a stuck fight now names its event there.
Never remove the watchdog to "clean up"; make the handlers not throw instead.
**What the designer's stuck run actually shows** (from the telemetry move log,
run `fdb3827d…`, V117): the first Mark (round 2, Card Sling with a Spade) went
through and that fight was WON; the run went Casino, then chose the encounter
3 combat (`muscle_and_service`, Bouncer + Server, Ace 79/80), and the last
recorded event is that fight's round 1 `spin_resolved`. Not one chip placed
after it. His `godot.log` has no script error and ends in the normal exit
lines. So the freeze is at the START of a fight that follows a Casino visit,
and it is a silent stall, not a crash: an `await` that never resumes, or
input that never reaches the sim. That exact lineup, driven in a real run,
reaches round 2 here. The unexplored variable is whatever the Casino left on
the run (a sticker, a relic, coins, health). `/api/runs` and
`/api/run/<id>/moves` + `/combats` on the service exist for exactly this kind
of question: read them before guessing. The designer's own account is
"the first duel", which the recorded run contradicts (its first duel was won);
the likeliest reconciliation is a second, unrecorded session whose spool had
not shipped yet, because a killed game ships on its next launch. Also driven
and clean in 0.118: a REAL drag through Godot's drag-and-drop
(`CB_DEBUG_DRAG=N` dispatches synthetic mouse events via
`Input.parse_input_event`, so `_get_drag_data`, the preview, `_drop_data` and
`NOTIFICATION_DRAG_END` all run). `setup()` also cancels a stale
`gui_is_dragging()` left over from a previous screen, which would swallow
every drop in the fight and look exactly like a freeze.
Also from that hunt: `CB_DEBUG_AUTOFIRE` and `CB_DEBUG_ENDTURN` now work
inside a real run and `AUTOFIRE` takes a comma list (`"1,3"` = Card Sling then
Double Down), which is what made a run-mode drive possible at all.

**The card's number walker must know every damage op** (0.118): with Ace
Weak, every printed figure dropped except The River's, because
`AbilityCard._collect_damage` only knew `damage`. It now covers
`damage_per_ability` and the passives' `active_effects`, and
`test_patch_117.gd` checks every "Deal N" in every description against
`damage_amounts()`, so a new op that prints a number cannot be missed again.
`damage_missing_pct` is deliberately excluded: it bypasses the attacker's
modifiers, so its printed number is right as it is.

**Combat presenter contracts** (patch 0.19–0.20): the chip tray draws from `ChipTrayView._shown`, not from the live `ChipTray` — the sim resolves an ability the instant its last socket fills, so a Go Again's winnings are already in the tray before the reels are seen to spin for them. `chip_assigned` calls `spend(suit)`; only `spin_resolved` (after `_payout_flourish`) and the discard/unassign paths `refresh()`. `Targeting.effective_target()` **records every branch it resolves**, including the lone-enemy shortcut — leaving that one unrecorded is what let a summon steal the target (patch 0.20). Live ability numbers walk the effect tree recursively via `AbilityCard.damage_amounts()`: since the Cash In rework a damage op can be nested in `cash_in.effects`/`else_effects` or duplicated in `bonus_effects`, and a top-level-only walk silently skipped Double Down, Bust and On a Roll.

**Combat presenter contracts** (patch 0.19): the hero gets an `actor_died` event like anyone else, emitted between `damage_dealt` and `combat_lost`, so his death animation lands on the killing blow — the handler branches on `event.data.actor == sim.hero.id` because the enemy path is a "cash out" (confetti, `_enemy_views.erase`). `enemy_move` picks its animation from the intent via `_intent_strikes()`: only a move with `instances > 0` plays `play_attack()`, or a heal/summon animates as an attack on the hero. The victory/defeat banner is a full-rect Label with centred alignment — `PRESET_CENTER` on an empty Label bakes zero-size offsets and renders from screen centre rightward. End Turn ("Pass") has now lived in four places; since 0.21 it has its own strip between the enemy band and the ability row and must stay out of both.

**Debug hooks for screenshot review** (`tools/screenshot.gd` needs a window, no `--headless`): `CB_DEBUG_AUTORUN=1` (main.tscn straight into a run), `CB_DEBUG_ENEMIES="dealer,dealer,..."` (force any lineup, works from the run flow too), `CB_DEBUG_ABILITIES="face_reader,color_up,..."` (force a hand, 0.113), `CB_DEBUG_AUTOFIRE=N` (fire the Nth equipped ability), `CB_DEBUG_ENDTURN=N` (auto-end N turns so enemy phases animate), `CB_DEBUG_STICKERS="spade,heart"`, `CB_DEBUG_RELICS="gamblers_confidence,..."`, `CB_DEBUG_HERO_HP=N`, `CB_DEBUG_BANNER=victory|defeat`, `CB_DEBUG_TIERS=1|2` (every equipped ability at that upgrade tier), `CB_DEBUG_OPEN_LAYOUT` / `CB_DEBUG_OPEN_SETTINGS`, `CB_DEBUG_REELS=N` (standalone combat with an N-reel machine), `CB_DEBUG_AUTOSPIN=1` (the casino game plays itself), `CB_DEBUG_CASINO=slots|dice|hunt` (open one casino game directly), `CB_DEBUG_CHOICE=N` (auto-take option N of an Options In Combat choice), `CB_DEBUG_HERO_STATUS="weak,frail"` (put statuses on Ace, 0.118), `CB_DEBUG_BACKDROP_LOUD=1` (exaggerate every living-backdrop motion for review, 0.119), `CB_DEBUG_TUTORIAL=1` (force the tutorial), `CB_DEBUG_TUTORIAL_DRIVE=1` (perform its steps) and `CB_DEBUG_OPEN_CODEX=1` (open the codex, 0.121), `CB_DEBUG_DRAG=N` (drag the first tray chip onto ability N through the real GUI, 0.118), `CB_DEBUG_ENEMY_STATUS="mark,weak"` (put statuses on every enemy at the start, for reviewing status-conditional UI like the card glow without playing into the state first, 0.116), `CB_DEBUG_STORY="cheap_tricks"` (open a story event standalone), `CB_DEBUG_MAP="combat,story,rest"` (open the Choice screen standalone with that history behind the player, so the path ribbon can be reviewed at any depth). `CB_DEBUG_AUTOFIRE` fills every socket, so multi-chip abilities (Flush) fire too. The sticker screen runs standalone with `CB_DEBUG_STICKERS`.

**Combat speed** (patch 0.121, phase 0 of the roadmap in
`docs/Casino_Brawyal_Status_Review_2026-09-30.pdf`).
- **`Engine.time_scale` has one writer: `Fx._apply_time_scale()`**, fed by
  `SpeedRules.effective(base, animating, hitstop, slowmo)` (`src/core/speed_rules.gd`,
  pure, tested). The player's speed (`AppSettings.combat_speed`, one of
  `SpeedRules.ALLOWED`: 1x, 1.5x, 2x, chosen only in the Settings tab, there is no button in combat) applies only while the presenter's `_busy` is true,
  so hovers, tooltips and thinking time never run fast; a hitstop beats
  everything; the ultimate's slow-mo is `Fx.set_slowmo(0.65)` and back to 1.0,
  never a literal write. Before 0.121 `hitstop()` and the flourish each wrote
  `1.0` back, which any toggle would have fought. `combat_screen._exit_tree`
  resets both, so leaving mid-animation cannot leak a speed. The run timer in
  `HeaderHud` divides `delta` by the time scale: it counts real seconds.
  Shader `TIME` in the living backdrop does follow the scale (the room drifts
  faster during 2x animations); accepted.
- **There is no undo.** Undo turn shipped in 0.121 and was removed on the
  designer's ruling ("it makes no sense"): the sim has no snapshot/restore,
  no `turn_undone` event and no Undo button. Do not re-add it.

**GIF capture** (patch 0.121): `tools/screenshot.gd` saves a frame sequence
when `CB_CAPTURE_EVERY=K` (and `CB_CAPTURE_FROM=M`) are set, and
`tools/capture_gif.ps1 -Out build/gifs/x.gif -Frames N -From M -Every K -Env
"CB_DEBUG_AUTORUN=1;CB_DEBUG_DRAG=1"` wraps it with ffmpeg's palette pipeline
(`-Env` is a semicolon string because `powershell -File` cannot pass a
hashtable). The living backdrop makes every frame differ, so GIFs run 6 to
9 MB at 960 px and 20 fps; drop `-Width` or raise `-Every` for the 8 MB
store limit. `build/gifs/` is gitignored with the rest of `build/`.

**Tutorial** (doc "Tutorial", patch 0.121): the first fight is a scripted
Ace vs Bouncer walk-through. It replaced the four-card `FirstFightGuide`
(deleted). Three layers, the same split as everywhere else:
- **Rules** (`src/core/combat/tutorial_script.gd`, pure, tested): the lineup
  (`door_duty`), the three scripted spins (2 Clubs + Diamond, 2 Spades + Club,
  3 Hearts which pay 4) and the Bouncer's forced opening move (Attack #2,
  `EnemyBrain.start_with`). `CombatSim` plays them through the `scripted_spins`
  and `first_moves` config keys; anything past the script is real dice.
- **Flow** (`Game`): `tutorial_wanted()` is the title-screen "Play Tutorial"
  toggle (`AppSettings.play_tutorial`) OR not yet completed
  (`tutorial_completed`). The tutorial replaces Encounter 1 only, and note
  that in `_start_combat` the encounter number is `run.history.size()`, NOT
  `run.encounter_number()` (the visit is recorded at choice time, so the latter
  is already the NEXT one). It is pinned in `pending_encounter["tutorial"]`
  so a save resumes it. Winning sets `run.tutorial_won`; **completion is
  recorded when the player picks Encounter 2** (doc: "until the player beats
  the Bouncer, moving forward to the reward screen... and choosing Encounter
  #2 afterwards"). `CB_DEBUG_TUTORIAL=1` forces it in a debug drive,
  `CB_DEBUG_TUTORIAL_DRIVE=1` then performs the asked-for drops itself.
- **Presenter** (`src/ui/combat/tutorial_flow.gd` + `tutorial_director.gd`):
  `TutorialFlow` is the script (banter, machine, sling, quick, final, pass,
  free, plus the round-3 jackpot hint) and `TutorialDirector` draws the dimmed
  screen with lit windows, talking and thinking bubbles, the arrow and the
  translucent ghost hand. The overlay never swallows input; the REAL drag
  completes a step, and `allows_drop()` refuses any other placement while a
  step is waiting (only the instructed chip, in the instructed card). No
  voice-over: there are no recorded lines yet, so every line is text.

**Onboarding** (patch 0.121, phase 0): `CodexTab`
(`src/ui/codex_tab.gd`, from Settings and the main menu,
`CB_DEBUG_OPEN_CODEX=1`) reads every keyword and status straight from
`Db.content` (`all_keyword_ids()`, `all_status_ids()`), which is how the
Vulnerable status text was found still saying 25% a year after the rule
became 50%.

**Audio** (patch 0.120). Music per screen, a casino-floor ambience on the hub
screens, and a one-shot per presenter beat. Providers are Google Lyria 3.5
(Gemini API) for music and Stable Audio 2.5 on Replicate for effects and
ambience, chosen after a network survey: `api.elevenlabs.io`, `api.stability.ai`
and `api.suno.ai` are TLS-blocked from the office like HeyGen, and Azure AI
Foundry has no music or SFX model. Keys `GEMINI_API_KEY` (paid tier) and
`REPLICATE_API_TOKEN` (prepaid) live in `.env`; `tools/audio/README.md` has the
signup steps. Rules worth keeping:
- **`SoundBank` (`src/core/audio/`) is the one list of ids.** The manifest
  must name exactly these ids, every `Audio.play_*(&"...")` in `src/ui` must
  name one, and `test_audio_manifest.gd` holds the three together. An entry
  without a file is `"pending": true`; a recorded sound dropped in by hand is
  `"source": "library"`. Regenerate with `node tools/audio/generate_audio.mjs`
  and then `--import` from PowerShell.
- **The `Audio` autoload is inert headless** (`is_live()` false, no players,
  every public method returns on its first line) and never `push_error`s: an
  unknown id or a missing file is a silent no-op, so a sound can never be the
  awaited handler that throws and freezes `_busy`. `CB_AUDIO=0` silences a
  windowed run.
- **Duck the player, never the bus.** The Settings sliders read bus levels
  live; `duck()` moves the active music deck's `volume_db` and comes back.
  Music tweens `set_ignore_time_scale(true)` because `Fx.hitstop` drops
  `Engine.time_scale` to 0.05.
- **Music routes through `ScreenMusic.track_for(scene, args)`** in
  `Game.goto_screen`; `args.music` overrides it, which is how the boss fight
  gets its theme (`_start_combat` sets `config["music"] = "boss"`; the sim
  ignores the key). `test_screen_music.gd` walks `res://scenes/screens` so a
  new screen cannot ship silent. Reward, loadout and sticker screens share the
  map theme so it does not restart between fights; the casino shares the shop's.
- **One hook for every button**: `node_added` connects `ui_hover`/`ui_press`
  to any `BaseButton` unless it carries the `silent` meta. Chip buttons and
  card sockets set it in `_init()` because they are heard through
  `chip_pickup`/`chip_assigned`; anything with its own sound should do the same.
- `SfxThrottle` denies a repeat of the same id inside 40 ms, because the sim
  resolves a three-hit attack in one call and three `hit_enemy` on one frame
  sum to a phased 3x thud. `variants: N` in the manifest produces `id_1..N.ogg`
  and `play_sfx` picks one; repetition is what makes generated foley sound
  cheap. Stingers and jingles are in `PITCH_LOCKED` and never jittered.
- `AppSettings` carries `music_pct`/`sfx_pct` beside `volume_pct`;
  `Telemetry.settings` is still the single writer (the Settings tab saves on
  slider release through it) and `Audio` only reads at boot.
- Loops get a seam pass in the pipeline (last 300 ms crossfaded into the head)
  and the autoload sets `loop = true` on the stream at load, so no `.import`
  file is ever hand-edited. Ask providers for WAV, never MP3: encoder padding
  breaks the seam.

**Telemetry** (patch 0.115). The game spools play data to
`user://telemetry/spool.ndjson` and POSTs batches to the ingest service in
`services/telemetry/`; it never touches Postgres, and the service is what
stamps the player's IP on a play (a desktop client cannot see its own public
address). Rules worth keeping:
- **Every decision lives in `src/core/telemetry/`** and is unit-tested; the
  `Telemetry` autoload holds an `HTTPRequest`, a `Timer` and a file handle and
  nothing else that needs thinking about. **It references no other autoload**,
  so load and teardown order are irrelevant — callers push into it.
- **One capture seam**: `combat_screen._drain()` is the only place
  `sim.drain_events()` may be called (`grep -c` it — the answer must be 1).
  `RunBot` never builds a presenter, so the 40-run balance instrument is silent
  by construction rather than by a flag.
- **Inertness** is one predicate: headless, editor, `CB_TELEMETRY=0`, no
  endpoint, or opted out ⇒ no HTTPRequest, no Timer, no directory, no file, and
  every public method returns on its first line.
  `tests/integration/test_telemetry_inert.gd` pins that, and also scans
  `src/core/` for autoload references with a word-boundary regex (a substring
  match flags `CasinoGame.` and `DiceGame.`).
- **Transport is at-least-once; storage is exactly-once.** The client keeps
  spooled lines until a 2xx, so a lost response means a resend — the server's
  `batch_id` PK and `moves (run_id, seq)` unique index are load-bearing. Do not
  "fix" that into a handshake.
- `JSON.parse_string` **pushes an engine error** on bad input; use
  `JSON.new().parse()` anywhere a corrupt file is expected, or a player's log
  fills with errors for something handled fine.
- The ingest key ships inside the build and **is not a secret** (unencrypted
  PCK). It is write-only, rate-limited, and rotating it is a one-line container
  update plus a one-line repo change.

**The service is live** (patch 0.115): Azure Container App `casino-telemetry`
in RG `abra-data-ai`, scaled to zero, writing to the `casino_brawyal` database
on `voicevikkidb`. The designer's dashboard is the app root plus
`?key=<CB_DASHBOARD_KEY>`; `/api/stats` is the JSON behind it.
- **Port 5432 on `voicevikkidb` is blocked from the office network**, so there
  is no `psql` path from a developer machine — every schema change ships as a
  numbered file in `migrations/`, which the service applies on boot. Do not
  add a step that assumes a local database client.
- That is also why `server.mjs` carries `bootstrap()`, a one-shot that creates
  the database and role from inside Azure when `CB_ADMIN_PG_URL` is set. **The
  admin secret was removed the minute it ran** and must be again if it is ever
  re-added — `voicevikkidb` hosts ten other applications. On Azure Postgres the
  server admin is *not* a superuser, so `GRANT "<role>" TO CURRENT_USER` has to
  precede `ALTER DATABASE ... OWNER TO` or it fails with `aclcheck_error`.
- **`/guide` is the designer's guide to every panel**, behind the same key,
  linked from the dashboard header. Keep it true when a panel changes: it is
  the only place that says what a number does NOT mean.
- **The Dockerfile copies `*.mjs`, not a hand-listed few.** Adding `guide.mjs`
  and forgetting to list it crash-looped the revision on import while traffic
  quietly stayed on the old one, which looks exactly like a deploy that did
  nothing.
- **`runs.path_id` only ever arrives on `run_ended`** (the path is chosen at
  the first map screen, after `run_started` has been sent), so it has to be in
  the `ON CONFLICT DO UPDATE` list, and the parameter needs `|| null` rather
  than `?? null` because the client sends `""` before a path exists. Omitting
  both is what left the Paths panel empty for every run before 0.116.
- **`/api/runs`, `/api/run/<uuid>/moves` and `/api/run/<uuid>/combats`** (0.118)
  are the investigation tools: the last fifty runs with how they ended, every
  recorded move of one run in order, and its fights with lineup and seed. A
  stuck fight is a move log that simply stops; read it before reproducing.
- `DELETE /api/install/<uuid>` is the erasure path (and how test data gets
  cleared, since nothing else can reach the database). It cascades but leaves
  the accepted `batch_id`s, so a resend cannot resurrect an erased player.

**Cinematics are gone** (0.129): the Ace intro and the Mr. Moneybags boss intro videos were deleted at the designer's request and `Game.play_cinematic()` with them; the boss fight now starts at once. `tools/art/generate_videos.mjs` (HeyGen) is a leftover that nothing reads. The opening is the comic below.

## Environment gotchas (all discovered the hard way)

- **GUT must stay on 9.5.x.** GUT 9.6+/9.7+ use `EditorDock` (Godot 4.6+) and break import on 4.5 with parse errors.
- Hand-written `.tscn`/`.tres`/`.gd` must be UTF-8 **without BOM** (PowerShell `Out-File`/`Set-Content -Encoding utf8` add one; Godot's parser fails with "Expected '['"). Use the Write tool or `[System.IO.File]::WriteAllText` with `UTF8Encoding($false)`.
- In PowerShell 5.1, `& godot ... 2>&1` wraps stderr into ErrorRecords and kills scripts under `$ErrorActionPreference = "Stop"`; run Godot via `cmd /c "... 2>&1"` (verify.ps1 does this).
- Art pipeline is **Azure AI Foundry** (`AZURE_OPENAI_IMAGE_*` in gitignored `.env`, deployment `gpt-image-2-1`): route `{endpoint}/openai/v1/images/generations`, `api-key` header, model in body. No native transparency — sprites generate on magenta and `tools/art/chroma_key.gd` keys them out (runs automatically). S0 tier ≈ 1 image/20s; the script retries on 429.
- **Character pose frames use image EDITS**, not fresh generations: a manifest entry with `"base": "assets/characters/ace_idle.png"` POSTs multipart to `{endpoint}/openai/v1/images/edits` (same key/model). Editing from the idle sprite is what keeps Ace's face/outfit identical across animation frames — always edit from the idle art, never chain edits. Frames are picked up automatically by `UnitView` via the naming convention `<def_id>_<pose>.png` (poses: throw_windup/throw_release/throw_follow, slash_windup/slash_strike/slash_follow, punch_windup/punch_strike/punch_follow); actors without pose files fall back to the tween-only lunge. `_return_to_idle()` fades the sprite fully to alpha 0 before swapping the texture back — swapping at partial alpha still reads as a visible flicker between the two poses' silhouettes (patch 0.17 fix).
- **Run the headless `--import` from PowerShell** (or `tools/verify.ps1`), not from Git Bash via `cmd /c "..."` — bash's quoting hands cmd an empty command line, it prints its banner and imports nothing, and new PNGs silently never get `.import` files (patch 0.21).
- **Character sprites were colour-graded once** (`tools/art/color_grade.gd`, patch 0.21: R×0.89, B×1.13, 10% desaturation — the generated art had the casino's warm light baked in and read as a red hue). The tool is NOT idempotent; every character PNG except `ace_flush_splash.png` has had exactly one pass. **Pose frames generated from an already-graded base inherit the look and must not be graded again** — patch 0.22 graded the Chip Golem's and Loan Shark's new frames by mistake and had to regenerate them.
- **A manifest entry with `"cutout": true`** tells `generate_art.mjs` to ask for a flat magenta rectangle *inside* the artwork as well as behind it; `chroma_key.gd` keys both, so the piece comes out as a frame with a real hole (the cabinet window and drawer).
- **The office network blocks api.heygen.com, steamdb, pcgamingwiki** (TLS handshake refused). Workaround: run in the AKS cluster (kubectl context `voice-vikki-media`) via a throwaway `python:3.12-slim` pod — see the HeyGen section in README.md and `tools/art/heygen_pod.py`. `kubectl cp` silently fails on this machine: stream in with `kubectl exec -i ... sh -c 'cat > /path'`, out with `kubectl exec ... base64 | base64 -d`, and set `MSYS_NO_PATHCONV=1` in Git Bash.
- **Local ffmpeg 8.0.1 has a broken libtheora encoder** (output plays garbled in Godot). Encode OGV in the pod with Debian ffmpeg (`apt-get install ffmpeg`) instead.
- Story wounds never kill: `RunEffects` clamps `lose_hp` to leave 1 HP (intentional).

## Workflow expectations

TDD is the norm here: every `src/core/` change starts with a failing GUT test (all existing modules were built red→green). End meaningful chunks with `tools/verify.ps1` green plus a commit; keep the `RUN BOT STATS` line in mind when touching balance-relevant numbers — combat tests pin exact damage values, so balance edits require updating both the JSON descriptions and the pinned test expectations.

## Patch 0.121 notes (designer's list), in brief

- **Drunk Patron** (sheet v0.121): 12 to 15 HP, Wild Swing (Deal 4) then Liquid Courage (Gain Strength 4, Heal 4), looping. Art is `enemy_drunk_patron.png` (the old Tipsy Patron, renamed in the manifest). The sheet's Standard Combat tab now reads: stage 1 Bouncer / 2 Servers / 4 Patrons; stage 2 Bouncer+Server / Dealer+Server / 2 Patrons+2 Servers; stage 3 unchanged; stage 4 Patron+Manager / Bouncer+Server+2 Patrons / Dealer+Server+2 Patrons; stage 5 unchanged. `test_patch_113.gd` pins every lineup against a transcription of that tab. The same sheet pass changed the Chip Golem (Bash 20, Crush 3x6), the Dealer's third move (2x3) and the boss (his second summon is 2 Servers); the six authored paths were re-read against the Encounter Choices tab and were already right.
- **Enemy status row** lives in a fixed 35 px slot (`UnitView.status_slot`) and may overflow it: the Dealer's 64 px Bust plaque used to push that unit up out of line with the others and with Ace. A stunned unit shows no intent (`show_intent` returns early on `stun`, and `enemy_busted` clears it).
- **All In** wears an ember aura, a warm pulse and a "+30%" chip while `damage_bonus_pct > 0` (`UnitView._update_bonus_fx`); the `damage_bonus` event drives the burst.
- **Hero death** (`UnitView.play_hero_death`): waits out the killing blow, then he reels, kneels and falls backwards and stays down; the banner waits for it.
- **Stories**: summaries use `{coins}`/`{hp}` tokens resolved by `RunEffects.summary_text` (the final figure for the encounter the player is on). `StoryPicker` prefers stories not seen this run AND not seen on this machine (`AppSettings.seen_stories`), resetting once all five have been met.
- **Ability tooltips** in the Layout Tab use `AbilityCard.detail_panel` (name, sockets, limits, text), the same panel the Shop's loadout preview shows.

## Build 1.22 notes (patch 0.122), in brief

- **Layout Tab is the mock's "Player Loadout"** (doc image: the slot machine on top, six ability slots in 3x2 below). Relics were dropped from it (the header owns them); there is no Trash zone and no Unequipped area (designer, 0.122); discarding happens on the Ability Choosing and Shop screens. Chits use `AbilityCard.detail_panel` tooltips.
- **Tutorial v0.122**: a new step 7 (`Step.NICE`, "Excellent, a few more hits..." with an arrow at the Bouncer's health) and step 8 lights only the Bouncer's head and intent (`UnitView.head_rect`). **Any chip completes a step**: `allows_drop` checks the ABILITY being taught, never the suit; the ghost hand carries the doc's suit only if the tray still has it (`_demo_suit`). Bubble fades are 30% slower (`FADE_IN`/`FADE_OUT`).
- **Chip reveal**: the payout flourish used to call `_tray_view.refresh()` on every landing, which showed the whole tray (bonus chip, Golem and Loan Shark gift chips) at the first landing, ahead of their own animations. It now reveals one chip per landed symbol and the `spin_resolved` handler reveals only the three-of-a-kind remainder.
- **Telemetry spool cost**: `line_count()` JSON-parsed the whole spool after every accepted batch, and `_raw_lines`/`_rewrite` looped per line in GDScript; a 3 MB backlog cost about 0.9 s of main thread PER BATCH (now about 0.08 s), and batches drain 0.3 s apart. This is the best explanation found for the "freezes a few seconds after load" reports (a cold-started service answers 10 to 20 s in, then the backlog drains); it could not be reproduced on the dev machine, whose spool is small. `[CB telemetry]` lines in godot.log report any batch that still costs more than 60 ms.
- **Art pipeline without node**: `tools/art/generate_art.mjs` needs node, which this machine lacks. The Drunk Patron's three punch frames were made with a PowerShell port of its edit branch (keys read from the untracked `env` file, then `chroma_key.gd`). The manifest entries are the source of truth for regenerating them.
- **Ace's kit re-read against the sheet**: only On a Roll differed ("Deal 10 to all enemies. Cash In: Repeat 1.", 12, 14); The River's text now reads as the sheet does (same behaviour). The four scratch abilities in the sheet's trailing columns (Double or Nothing, Smart Retreat, Poker Face, Playstyle Shift) are still NOT implemented.
- **Enemy intent shows its own heal** (`self_heal`, fx_heal icon), so the Drunk Patron's second move reads Strength 4 + Heal 4.

## Build 1.23 note: the "stuck a few seconds after opening" bug, reproduced

Reproduced with a 3 MB backlog spool (14,000 lines) and a local service that answers: the OLD code stalled 270 to 640 ms per frame for about ten seconds starting ~9 s after launch (the first accepted batch, then 28 more back to back, each re-parsing and rewriting the whole file); the new code produces no hitch at all. A player who has not opened the game in a while has a backlog (and a cold-started service answers 10 to 20 s in). The drain is now by byte offset: `TelemetrySpool.read_from(offset, limit)` returns events with their end offsets, `Telemetry` remembers `_offset`, and `drop_before(offset)` rewrites the file ONCE when the backlog is gone (`generation` invalidates held offsets if the file is rewritten meanwhile). `Main._process` logs any gap between frames of 250 ms or more as `[CB hitch] ...` (wall clock; `delta` is smoothed and hid a deliberate 700 ms block), and `CB_DEBUG_FREEZE_MS=N` proves it. Test method: write a big `user://telemetry/spool.ndjson`, point `CB_TELEMETRY_URL` at a local `HttpListener`, run the game, read the log.

## Build 1.23 notes (patch 0.123)

- **On a Roll** uses `cash_in` with `"scope": "all_damaged"`: after the all-enemies hit, EVERY living enemy wearing a Mark loses it (one `mark_cashed` each), and the repeat runs once PER Mark cashed (1.24, designer: 4 marks = 10 + 4 repeats = 50 to each enemy; 1.23 ran it once in total, which was a misreading). The default `cash_in` is still selected-target-only.
- **Ambience** is a new, quiet "slot machines being played far away" room tone, `amb_casino_floor.mp3` (the id is unchanged), and the Ambience bus went from -6 to -16 dB. The audio service returns MP3 even when WAV is requested and this machine has no ffmpeg, so ambience files are MP3 (`SoundBank.path_for` picks the extension by category; Godot loops MP3 through the same `loop` property) and there is no seam crossfade. Regenerate with the Stable Audio call in `tools/audio/generate_audio.mjs` (or the PowerShell equivalent used here) and keep it MP3 unless an encoder turns up.
- **A dead unit keeps full colour until its own death animation starts** (`UnitView._death_started`). Ace used to dim and fade the moment the sim said he was dead, which is before the multi-hit attack that killed him had finished animating; every refresh in between saw hp 0.
- **Sharp Edge**: `test_sharp_edge_fuzz.gd` plays random kits (all tiers) for four rounds and asserts that every Mark that lands on an unmarked enemy, from any ability including House Edge at round start, makes the passive fire. It passes, and a live drive with Dazzling Personality showed both enemies taking the 3. The designer's report ("does not work when applying a mark from other abilities") is NOT reproduced; the likeliest real-play cause is that Sharp Edge's own Active has already marked the target, a Mark persists until cashed, so later Marks are not fresh. Needs the exact sequence from the designer.

- **Triggered passives are live from the first round just by being equipped** (designer, 1.23, answering the Sharp Edge report): `CombatSim._init` puts every ability with `passive` and a `passive_trigger` (Sharp Edge on Mark, Chip Tricks on Earn) into `passives`. Playing one only adds its Active half. Passives WITHOUT a trigger (House Edge, Face Reader) still start when played; the designer has not said whether those should change too, and they carry `per_combat: 1`, which only makes sense if playing them is the activation.

## Sheet and doc v0.123 sync (patch 0.124)

- **Chip Goblin** (the old Slot Gremlin art, `enemy_chip_goblin.png` plus three generated `chip_goblin_punch_*` frames): 19 to 22 HP, Claw Flurry (Deal 1X4, Apply Weak 1) then Sharpen (Gain 1 Strength), loop. Its Break passive is `{"type": "break", "mode": "death"}`: **it pays one random chip when it dies** (`CombatSim.check_death`, event `chips_generated` with `source: break` and `actor`), no counter, and the plaque shows the badge alone. The presenter's `_golem_drops_chip(suit, actor)` sheds from the named unit, which may already be a corpse.
- **Chip Golem** Bash 14, Harden 10 Block, Crush 3X5; **Loan Shark** 90 to 99 HP; **Drunk Patron** 13 to 15 HP.
- **Lineups** are the sheet's new Standard Combat tab, gold per stage 37/47/57/67/77 (+6 band), Elites 97 to 103 (`test_patch_113.gd` pins them). New ids: `chip_heist`, `last_orders`, `pit_goblin`, `bouncer_tab`, `loot_run`, `managers_goblin`, `full_shift`.
- **Relic prices** are the sheet's (+50 on every tier: 97 to 103, 117 to 123, 137 to 143, 157 to 163). The shipped numbers had never followed the sheet's 47 to 83 band at all.
- **Shop** (doc v0.122): Extra Reel 100 (+100 per reel bought), stickers 25 + 5 per encounter, abilities 40 to 60.
- The sheet's trailing scratch abilities in Ace's tab were deleted by the designer; nothing to implement.

## Theatre curtain between screens (patch 0.125)

Every swap inside a run is masked by a stage curtain: it closes, the screen swaps behind it, a 0.2 s pause, it opens and hangs where it started (0.55 close + 0.2 hold + 0.75 open = 1.5 s, `ScreenTransitionRules`).
- **Rule** (`src/core/screen_transition_rules.gd`, pure, tested): masked unless the main menu or game over is on either side, or the victory screen is the SOURCE (combat to victory IS masked). The first screen of the game has nothing to hide.
- **Flow** (`Game.goto_screen`): with a curtain registered it does `_curtain_goto` (cover, `_swap_screen`, a frame, `adopt_screen`, `HOLD_SEC`, reveal); a second request while the cloth is still closing replaces the destination, one during the opening swaps at once. **Headless there is no curtain**, so tests and the bots still swap synchronously. The victory banner is already over because `combat_screen` waits 1.3 s before `Game.combat_finished`.
- **One long curtain per side, slid in and out** (designer, third pass: "extend the current curtains outside the player view and slide them in and out"; copies and stacked pieces looked bad and were removed). `curtain_long.gdshader` draws the idle artwork exactly as before at the screen edge, with its cloth continuing OFF-SCREEN behind it: the first 96 px of the extension is the artwork mirrored about its edge (it completes the tie-back tassel the screen edge cuts in half), fading into plain velvet in reds only (no gold: the gold stays on the artwork's edge trim and ropes). The folds are four sine waves of unrelated lengths, each leaning and curving by its own amount, with slow patches of light and depth, so no two folds match; a repeating pattern was the designer's complaint. The mirrored stretch is opaque (velvet fills the rope gaps) so nothing shows through the part that is only in view while it is drawn across. The sway is copied from `curtain_cloth.gdshader`, so at rest it is the idle curtain. `CurtainTransition` slides the whole node (`REACH` 50%: the two tie-back seams meet exactly at the centre, the right curtain on top, `EXTENSION` 72%). Every idle curtain node joins group `idle_curtain` (`ScreenBase._idle_curtains`, `LivingBackdrop`); the transition copies the first one's global position and size (the combat pair is oversized and leans with the mouse), HIDES them while it runs and shows them again at the end. `adopt_screen()` re-hangs it on the new screen's curtains after the swap. Do not name a class `Side`: it is a Godot enum.
- **Physics**: the RAIL moves on a sine ease and the cloth is a damped pendulum driven by the rail's acceleration (`DRIVE`, a period and damping per side, the right side pulled `SIDE_LAG` later), sheared in the shader more the lower it hangs, with the sway billowing while it travels. It keeps swinging through the 0.2 s hold; the last `SETTLE_SEC` of opening is critically damped so the hand-off does not jump. Time is wall clock (dt capped at 50 ms): hit-stop and the 2x speed do not change the act. One known pop: the overlay is above the UI and the idle curtains are below it, so at the first and last frame the screen's edge UI (the cabinet's left edge, Pass) is covered or uncovered.
- Overlay is a `CanvasLayer` at layer 9, ONE BELOW THE HEADER (designer: HP and gold stay visible), swallows clicks while busy, sized from the viewport explicitly.
- `CB_CURTAINS=0` turns it off. Review hooks: `CB_DEBUG_CURTAIN=1` (with `CB_DEBUG_AUTORUN=1`) bounces combat, rest, map; `CB_DEBUG_CURTAIN_POSE=0.5` freezes it at that progress for a still (0 is open and must match the idle curtains exactly). No sound yet: a swoosh needs a `SoundBank` id and manifest entry.

## Window mode is remembered (patch 0.125)

The game opens the way it was last left: **fullscreen the first time**, then the player's choice. `AppSettings.fullscreen` (default `DEFAULT_FULLSCREEN` = true) is stored as `display.mode` (`"fullscreen"`/`"windowed"`). The old `display.fullscreen` flag is deliberately NOT read: it was only ever written as its default and never applied, so honouring it would have turned every existing player's file into a "chose windowed". `Main._restore_window_mode()` applies it at boot (not headless, and not when the command line names a window: `--windowed`, `--fullscreen`, `--resolution`, `--position`, which is how the screenshot tool runs), and `_watch_window_mode()` polls twice a second and saves whenever the mode changes, whoever changed it (the Settings button, Alt+Enter), so there is one writer and nothing to forget on quit. Minimised does not count as a change. Tests: `test_window_mode.gd`.
- **Colour match (third pass, designer: "the animated curtain is brighter than the idle one")**: not lighting. `curtain_cloth.gdshader` ends `COLOR = col * COLOR`, and in a `TextureRect` COLOR already holds the picture's own pixel at that spot, so the idle curtain is drawn with its pixel SQUARED (darker, richer, less pink than the raw art). `curtain_long.gdshader` samples the picture itself, so it multiplies by the same unswayed pixel (`uv0`) to match; mean colour on the rest screen is 51,13,10 against the idle 49,13,10 (`CB_DEBUG_CURTAIN_SCREEN=rest` with `CB_DEBUG_CURTAIN_POSE=-1` for idle, `0` for the overlay, then compare). If the idle shader is ever "fixed" to stop squaring, change both together. The game runs on the Compatibility (GLES3) renderer. A `TextureRect` with this shader was tried and drew nothing, for the same COLOR reason, so the node is a `ColorRect` with the picture as a uniform.
- **Seam blend**: the artwork mirrored about its edge (125 px, fading from 50 px), then the velvet, tinted near the seam by the artwork's own brightness averaged down nine taps (a single column prints the pleat highlights as horizontal stripes) and handing over to the velvet's own folds by 300 px. Velvet palette is `deep`/`lit`, tuned to the idle cloth's mean colour, not to the raw art.

## Title screen redesign (patch 0.125, from the designer's mock)

The title screen is the doc's "Title Screen" built to the mock the designer approved on a published preview page: the Dreams Casino in the rain filling the screen, the neon **Casino Brawyal** menu down the left 27% (518 px of 1920). Everything is code under `src/ui/title/` plus one pure module, because it is presentation all the way down:
- **`TitleWalk`** (`src/core/title/title_walk.gd`, pure, tested): the 17 walkers (13 in the mock +30%) in seven loose groups, each on their own lane across the pavement (golden-ratio spread), four gaits (plod, limp, trudge, stagger). The walk is a **real gait cycle** (hip flexed at heel strike and extended at toe-off, knee folding to about 55 degrees in the swing, heel-first foot), and **the leg phase is tied to DISTANCE walked divided by the figure's height there, not to a clock**, so a planted foot stays put (`test_the_planted_foot_does_not_skate`). The first version ran legs on a clock at a crawl and skated, which is why it "looked bad". `silhouette()` returns the figure as polygons with feet at y = 0 and the body lifted onto its lowest foot. Speed is `SPEED` 0.0135 path/s: slower than that and a real stride cannot keep its feet planted.
- **`TitleBackdrop`** holds a 1536x1024 stage scaled to cover (the mock's crop) with: the painting (`bg_title.png`, a clean redraw of the mock with the sign corrected to CASINO; `title_scene.gdshader` drifts the clouds and ripples the puddle), `TitleLights` (additive: twinkling windows, roof neon, marquee and portico bulbs chasing, lamp flicker, city lights), `TitleWalkers` (the people and the rain), `TitleBeams` (four searchlights, 45 degrees each way, 7.15 s per half cycle on their own phases, plus lightning every 9 to 18 s). Beams are stacked tapered polygons for a soft edge, no blur.
- **`TitlePanel`**: the logo is BAKED from the mock's HTML into five transparent layers (`assets/ui/title/logo_*.png`: diamond, two cards, "Casino", "Brawyal"; rendered with headless Edge at 2x, `--default-background-color=00000000`) so each flickers on its own clock; neon buttons (StyleBoxFlat glow, the selected one purple with a pulsing pink glow), `NeonChevron` gold double chevrons that follow the selection, `NeonToggle` for Play Tutorial (a gold tick BIGGER than its square), the Codex link and the version. Continue only exists with a saved run and takes the first focus; Settings opens the Settings tab (the title screen had no way to reach it before).
- **Performance**: building a silhouette is the expensive part, so each pose is built once per step of the cycle (96 steps) at unit height and cached; drawing is then a transform and a triangle array per pass through `RenderingServer.canvas_item_add_triangle_array`. Built every frame it cost about 10 ms on an integrated Intel GPU; now about 13.5 ms a frame with everything on (vsync off).
- Gotchas: a `Control` added at runtime needs `set_anchors_and_offsets_preset`, not `set_anchors_preset`, or its size stays 0 and it draws nothing; `draw_multiline_colors` wants ONE colour per line, not per point; set a `TextureRect`'s `expand_mode` BEFORE its `size`, or it snaps to the texture's size.
- `LivingBackdrop.night_exterior()` is no longer used by the title screen (the game-over and victory screens still use `bg_main_menu.png`). `config/version` was stale at 0.0.121 and is now 0.0.125 (the panel prints it, and telemetry reports it).

## Ability card redesign (patch 0.125, from the designer's Card Sling mock)

The combat `AbilityCard` (still 190 x 300) is a **metal frame around a teal green panel with a full-art scene**: title strip (Alfa Slab One, shrunk to fit one line), a rule, the art (112 px, `STRETCH_KEEP_ASPECT_COVERED`), a rule, the text, then the sockets.
- **The frame is the upgrade tier**: copper at base, silver after one upgrade, gold after two (`TierStyle.metal(tier)`: `hi`/`mid`/`lo`, the title colour and the named bbcode colour for raised numbers). It is ONE shader on one `ColorRect` (`ability_card_frame.gdshader`: rounded-rect SDF, diagonal sheen, bright top lip, teal panel with a darker rim; silver and gold carry a slow glint driven by `_process`). The panel stylebox is empty. `TierStyle.color()`/`panel()` still style the other surfaces (reward, shop, loadout chits), which have NOT been redesigned: they keep their icons and the gold trim.
- **Numbers an upgrade raised are picked out in the tier colour** (`AbilityCard.tier_marked(def, base_def)`): changed words only, by comparing with the tier-0 description. It uses NAMED bbcode colours (`cyan`, `gold`), not hex, because `_replace_number` (the live Strength/Weak preview) scans for digits and a hex code has some. The preview still tints modified figures red or green on top.
- **Art is `assets/cards/art/<ability_id>.jpg`** (1024 x 683, one per ability, 25 of them) via `SuitAssets.card_art`, which falls back to the old emblem. They were generated with the image edits endpoint from `ace_idle.png` (or the enemy sprite for scenes that star an enemy) plus the Card Sling scene as a style reference, prompts per card in the session scratchpad; Ace, the Bouncer, the Dealer and the Drunk Patron come from the game's own character art. `test_ability_card_look.gd` fails an ability with no art file.
- **Sockets**: up to four share ONE row (`socket_rows`, `socket_size` 44/40/36 px), so Pay Line and Flush fit; they are dark recesses with a rim in the tier's metal. Card Sling's cost is Any and shows the four-suit symbol (designer: keep it, not the mock's spade). The Per Turn / Per Fight pills moved onto the top right of the art.
- Cards that already read `CARD_SIZE`, `socket_button`, `show_chip`, `set_glowing`, `flash_fire` and the keyword hover work unchanged.
- **Card text is bold** (`AbilityCard.body_font()`: Nunito Variable at weight 800 through a `FontVariation`, brighter colour plus a thin dark outline): the regular weight was hard to read on the teal. `fit_size(font, plain)` is the shared fitter and `test_every_description_fits_the_card_in_the_bold_face_at_a_readable_size` walks every ability at every tier and asserts it fits at 13 px or larger, so a longer description from the sheet fails the build instead of clipping. The Per Turn / Per Fight pills use the same face.
- **The card is used everywhere an ability is picked, bought or arranged** (patch 0.125, designer: "restyle the other versions to match"). Two forms, both fed from `assets/cards/art`:
  - **`AbilityCard.preview(def, scale)`**: the REAL card as a picture. It lays the card out at 190 x 300 (`static_mode`: no hover, no drops, sockets inert) inside a `SubViewport` whose `size_2d_override` is 190 x 300 and which a `SubViewportContainer` stretches, so the text is rasterised at the final size instead of being a blurred enlargement. The card must be anchored FULL_RECT in the viewport: left at its own size it came out 14 px taller than its minimum and the bottom border and sockets were clipped. Used by the reward screen (`CARD_SCALE` 1.7, the whole card is the button, a hover swell), the shop offers (`OFFER_SCALE` 1.2, the price button underneath) and every hover tooltip (1.5). `def` carries the tier, so an upgrade offer is `get_ability(id, tier + 1)` and shows the next frame.
  - **`AbilityPlate.fill(chit, id, tier, size, font_size)`** (`src/ui/combat/ability_plate.gd`): the compact form for the Layout tab (210 x 106), the Shop's loadout column (100 x 96) and Choose Your Hand (200 x 124): art in the tier's metal frame (the same shader), suit icons top left, the name on a dark strip. It dresses the host `AbilityChit` each screen already owns, so drag and drop, swap and the tooltips are untouched. `detail_panel`, `cost_row` and `limits_row` remain but nothing in the combat flow uses `detail_panel` any more.
  - An upgrade offer carries `TierStyle.glow_ring(tier)` and the `UPGRADE!` flag (the doc's "distinctive glowing border"). The shop moved its title right (anchors .545 to .86, over the stickers) and its ability grid up to y = 30, so four cards fit beside the loadout column.
  - `CB_DEBUG_CURTAIN_SCREEN=reward|shop|loadout` with `CB_DEBUG_CURTAIN_POSE=-1` and `CB_DEBUG_AUTORUN=1` opens that screen for a screenshot (reward gets stub gold args).
- **Card text fills rows before it shrinks** (designer, 0.125: "before shrinking the font size, try first filling as many rows as possible"). The description band is now as tall as the card leaves it (`DESC_HEIGHT` 94: 300 less the frame, title, rules, a 104 px art panel and one socket row), with 6 px side padding, so a long text takes a fourth row at the same size instead of dropping to 13 px. Every ability at every tier now sits at 16 or 17 px (the test asserts 16 or more). Pocket Rockets, Chip Tricks and Rainbow were the three that shrank before.
- **Shop board spacing and the teal loadout panel** (designer, 0.125): stickers 200 x 200 with 36 px gaps at (1010, 136), the Extra Reel 280 x 436 at (1520, 136), the relics 240 x 236 with 60 px gaps at (1010, 646), all in board coordinates. The Player Loadout panel and its Trash box use `TierStyle.teal_panel()`, the card teal; `FeltPanel` (green) is still the casino dice table and the reel strip.
- **Use limits are tabs on the card** (designer, 0.125: "redesign them to fit the cards' style, and don't hide so much of the art"): `AbilityCard.limit_tab(per_turn, count, rim, hint)` is a small dark-teal rounded tab with a rim in the tier's metal, a drawn icon (`LimitIcon`: a circular arrow per turn, crossed swords per fight) and "1 / TURN" or "1 / FIGHT" in 11 px capitals, lavender or peach. It hangs at `LIMIT_TAB_TOP` (136) at the right, straddling the rule under the art, so it covers a sliver of the picture; two tabs sit side by side. The lists outside combat still use `limits_row` / `_limit_pill` (the old pills).

## Relics, sheet v0.125 (patch 0.125)

The sheet's `Relics` tab is **17 relics** and `data/relics/relics.json` is now exactly that (the doc text is verbatim from the sheet). The old eleven were renamed as concrete items with new art, and **their ids changed**: `RunState.RELIC_RENAMES` maps an in-flight save's old ids (`gamblers_confidence` to `croupiers_vest`, `dark_emblem` to `jade_knucklers`, `lucky_foot` to `rabbits_foot_keychain`, and so on), so nobody loses a relic. Sheet number changes: Croupier's Vest 10 Block (was 20), Lucky Sevens Revolver 10 damage (was 20), the knuckles 20% (was 30%), the keychain 5% (was 10%), and every price band re-centred on 100 / 120 / 140 / 160.
- **Sheet typos kept out**: row 2 reads "Croupier's Vest" but its text is the Bounty List effect (it is the Collector's Satchel); row 5 reads "Ckub Buckler".
- **Ready-made ops**: Sleeve Garter (`add_chips random`), Barkeep's Mallet (`apply_status strength` on self), Cursed Coin (`apply_status vulnerable` on all enemies), Hip Flask (`heal 6` on `combat_won`). `check_death` now fires the `combat_won` relics BEFORE it emits `combat_won`, so the heal is on the event list ahead of the win banner and the screen change after it (otherwise the presenter's 1.3 s wait ran the heal after `combat_finished`).
- **Signed Policy**: `CombatSim._check_hero_death` revives the hero on `POLICY_HP` (20) once, unless `config.spent_relics` already holds it. It emits `relic_spent`; the presenter and `RunBot` copy `sim.relics_spent` onto `RunState.spent_relics` (saved with the run) so it stays spent. `relic_spent` is an AGGREGATE event in `TelemetryFilter`.
- **VIP Comp Card**: `ShopPricing.price(run, base)` (10% off, half-up, minimum 1). The stock keeps the BASE price it rolled; `ShopScreen._price_button` and `RunBot` ask `ShopPricing` every time, so buying the card discounts the rest of the shelf at once.
- **Art**: `assets/icons/relic_<id>.png` (512 px), generated on magenta with the images endpoint and keyed with `chroma_key.gd`; prompts are in `tools/art/art_manifest.json` (27 `relic_*` entries, ten of them older unused ones). The Jade Knucklers and the Diamond Buckler were made as image EDITS of their siblings (Ruby Knuckles, Club Buckler) so they match pose and angle; the Bucklers are turned slightly right and the sibling you edit from decides that.
- `CB_DEBUG_RELICS="croupiers_vest,spade_buckler,..."` starts a run holding them (use the new ids).
- **Card text is centred and balanced** (designer, 0.125, "option C" from a four-way mock): the description sits halfway between the art and the sockets (`CenterContainer` around a `fit_content` `RichTextLabel`, the label only as wide as `AbilityCard.text_width()`), and its lines come from `AbilityCard.balanced_lines`. Godot has no `text-wrap: balance`, so it is done by hand: the line count is what a plain greedy wrap needs, then the narrowest width that still needs only that many lines decides the breaks, so there is no short last line. **A "-" is glued to the words on both sides** (`Heart - Apply` is one unbreakable token), so no line starts with a dash. Because the glue can cost a line a plain wrap would not, `fit_size` now measures the balanced lines times `font.get_height`, not `get_multiline_string_size`; the test walks every ability at every tier (fits the band, never at a size under 15, no line starts with a dash). The breaks are inserted as `\n` into the bbcode, which is safe because `tier_marked` and the live-number tint wrap each word separately and the tags hold no spaces.

## Neon UI, one palette per act (patch 0.126)

The in-run UI is the designer's "Midnight Neon" in the **Magenta** colourway (chosen from five mocks): warm-black glass panels with a lit tube edge, the game's original display face (Alfa Slab One) for names and numbers, Nunito for text, the Yellowtail script for big menu titles (the combat banner keeps Alfa Slab; an Exo 2 trial was unclear in combat and was reverted). The title screen and the ability cards are deliberately untouched.
- **The colours are data, per act** (`src/ui/theme/neon_palette.gd`): `casino` (neon purple tube close to the title screen, blue enemies, aqua for Ace; the first pink was too pink), `office` (blue) and `hells` (red) already have rows, so a later act is `NeonPalette.set_act(&"office")` then `NeonTheme.apply_project()`. Roles: `tube`, `tube_hi`, `foe`, `hero`, `money`, `text`, `dim`, `glass`, `glass_deep`. **Money is the same gold in every act on purpose.** `test_neon_palette.gd` pins that every act has every role, that the hues differ, and that foe and hero never share one. Nothing in `src/ui` should hold a literal glow colour: ask `NeonPalette.current()`. The office and hells rows are placeholders to tune when those acts are designed.
- **The Theme is built in code** (`NeonTheme.build(palette)`: Button and `PrimaryButton`, panels, `HeroBar`/`FoeBar` progress variations, sliders, tooltips, `TitleLabel` script, `SubtitleLabel`). `NeonTheme.apply_project()` rewrites the PROJECT theme in place (`ThemeDB.get_project_theme()`), called from `Game._ready` and `Main`. It has to be the project theme: the header and its overlays live under a `CanvasLayer`, which does not pass a window theme down, and a screen opened alone for a screenshot has no `Main` above it. `casino_theme.tres` is now only the empty fallback the project setting points at.
- **Header** (`HeaderHud`): glass bar with a gradient tube line, Ace's portrait ringed in the tube colour, a coin icon beside the gold, and the encounter hangs from the middle of the bar as `EncounterTab` with ten stops (lit behind you, a bright one where you are, a ring on the boss).
- **Combat**: `UnitView` plates carry their side's colour (`_side_colour()`), `HeroBar`/`FoeBar`, a `FloorRing` under every unit (the brighter `TargetRing` on the target), and the intent row is an `IntentRow` pill drawn around whatever it holds. The target is marked by a `Reticle` on `UnitView`: four corner brackets round the enemy and a chevron over it, plus the brighter floor ring and a lit plate edge. (A small target-info tag was built and removed at the designer's request.) Round reads just "Round N". The chip tray has no label.
- **The slot cabinet is drawn neon** (`SlotCabinet.draw_cabinet`): a glass marquee plate with the name in gold, a gold-framed window, a tube-edged drawer, lamps either side of the name that blink in alternate steps (hotter while the machine celebrates), inside a glowing tube outline. **No lever**: it never did anything (designer); `show_lever` is forced off and `pull_lever()` is a no-op so callers did not change. Floating combat text (`Fx.spawn_number`) is a near-white fill in Alfa Slab with a glow in the event colour; damage glows in the tube colour, 20+ in gold. The generated gold band art is no longer drawn (the PNGs and `_draw_nine` remain in case a variant wants them).
- `ScreenBase.add_eyebrow()` and `choose_tag()`: the spaced capitals above a title and the lit pill on a card that is itself the button. The Choice screen is "Choose Your Path" with larger cards; the Story screen is art left, telling and vertical choices right; the shop's relic tiles and Extra Reel show their text; `TierStyle.teal_panel()` is now the neon glass (the name stayed so callers did not change).
- **Notes round 3 (0.126)**: no floor circles under units, no frame on the targeted plate (the corner brackets are the only marker), the intent row is bare bold text (no pill). `BannerLabel` is `TitleLabel` at 110 px (the neon script) for victory, defeat and the combat banner. **Leaving the shop or the loadout screen destroys the trashed ability at once** (`ScreenTransitionRules.empties_trash`, called from `Game.goto_screen`); it used to wait for the next combat. The shop's loadout panel and Extra Reel share `BAND_TOP`/`BAND_HEIGHT` and the Trash box hangs below the loadout. Shop names use the display face, blurbs the bold card face. The Story screen puts the telling and the choices in one framed panel, each choice a round icon, a bold title with its effect under it, and its number (`_option_button`).

## Mighty and three relics (patch 0.128, designer's list)

**Mighty** is a keyword: an ability that costs 2 or more chips. It is derived, never listed on a card: `AbilityDef.is_mighty()` is `cost.size() >= 2`, and `AbilityCard._hover_keywords()` adds the Mighty bubble to any such card (the Codex reads it from `keywords.json` like the rest). Three relics use it, all from the designer's wording:
- **Heavy Hitter's Ring** (136 to 144): the first Mighty ability each combat earns one of the used chips (`add_chips` `"used"`, so the chip in the first filled socket comes back).
- **Strongman's Belt** (116 to 124): a Mighty ability gains 3 Block (Frail still taxes it, like any ability Block).
- **Kaleidoscope Loupe** (116 to 124): a roll with 3+ different symbols deals 2 to a random enemy. It counts distinct symbols in `CombatSim.last_symbols`, not reels, so on 4+ reels it needs three kinds, not four.
- **`ability_activated` now fires** (`CombatSim._fire_ability`, after the effects and before `ability.clear()`, with the ability still active so "used" chips and `mighty_ability` can be read). It was in `KNOWN_TRIGGERS` and never fired before. New conditions (`KNOWN_CONDITIONS`): `mighty_ability`, `first_mighty_this_combat` (`CombatSim.mighty_fired_this_combat`, counted before the relics run, so the first reads 1) and `spin_three_different`.
- 20 relics now; the bot moved from 6.0 / 101 to **5.8 / 103** with them in the pool (0/40 wins). Art is `relic_<id>.png` at 512 px, made with the images endpoint (PowerShell port of the generator, `tools/art/art_manifest.json` has the prompts) and keyed with `chroma_key.gd`.

## The opening comic (patch 0.129)

A first run opens with a comic instead of the old video: Ace wins a straight flush, Mr. Moneybags has him thrown out, and he walks back with a burning Ace of Spades while the neon logo flickers over the last panel. Same split as everywhere:
- **Rules** (`src/core/story/intro_comic_script.gd`, pure, tested by `test_intro_comic_script.gd`): the 1920 x 1080 stage, the two pages, the seven panel cells (different sizes, **one even 10 px gutter**, each page filled edge to edge), where each crop sits in its picture (`cover_rect`, `fx`/`fy`), reveal times (1.0 s then about 2.4 s apart, 0.45 s fades), captions, and the timeline of the finish: logo at 16.6 s, Skip fades at 16.0 s, Play at 16.2 s and pulses (`pulse`, 7% either way every 1.3 s), everything at rest by `COMPLETE_AT` 17.3 s. `flicker(t)` dips the logo to 0.3 now and then.
- **Presenter** (`src/ui/intro_comic.gd`, a `CanvasLayer` at 50): a book spread over the darkened title painting, drawn on a 1920 x 1080 stage scaled to fit any window. **The whole spread is a function of one clock** (`_tick`), so a click that jumps to the end is just a bigger `_t`. Click or Space jumps to the finished spread, then ends it; Skip ends it at once; the Play button that replaces Skip ends it too. Mute silences the master bus for the comic only (restored in `_exit_tree` to what Settings says); its speaker is drawn (`SpeakerIcon`), because the shipped font has no emoji and `"\U0001F507"` printed garbage. Music is the `story` track; no sound effects on the panels (designer: the chip and card sounds were bad).
- **Flow** (`Game`): `intro_wanted()` is true until `AppSettings.intro_seen` (saved under `gameplay`), so **first run only**; finishing or skipping both set it. `play_intro(on_done)` is headless-safe (calls `on_done` at once). The Codex has a "Replay the intro" button that restores the music afterwards. `cinematic_playing` still keeps the header timer from counting it.
- **Art**: `assets/story/intro/panel_1..7.jpg` (1800 px wide) and `assets/ui/title/logo_intro.png` (the title logo's five layers trimmed to one picture). The panels were made with Google's Nano Banana Pro through the Gemini key (layout sketch, the game's own casino and title paintings, Ace and the bouncer as references); the generator is a PowerShell script in the session scratchpad, not in the repo. Method that worked: eye-level camera spelled out, a layout sketch for composition, explicit expressions (Ace smirked in every panel until told not to), and **never edit a figure's position, regenerate** (an edit duplicated Ace).
- Review hooks: `CB_DEBUG_INTRO=1` forces the comic on a real new run, `CB_DEBUG_INTRO_NOW=1` opens it over the menu and `CB_DEBUG_INTRO_T=19` seeks into the timeline (use with `tools/screenshot.gd`).
- **Mobile**: nothing was changed for the phone build on purpose (designer: leave it until told). The stage scales to fit, but a phone-sized layout has not been looked at.

## Sheet 1.26 (patch 0.130, designer's edits, Act II left out)

The designer changed Ace's kit, the Act I enemies, the loans and the coin bands in the sheet, plus one rule of his own. Everything below is Act I; **Act II (the sheet's rows for it, Sturdy's enemies, the boss's 135 to 165 coins) is deliberately NOT built** ("Apply it when implementing Act II").
- **Ace's kit** (`data/abilities/ace_abilities.json`, pinned by `test_sheet_126.gd`, which holds a table of every number in every description and tier, transcribed from the sheet): Double Down 9/15, Pocket Rockets 7/9/11, Bust 28/31/34, Pay Line 20/24/28, Flush 25/30/35, Chip Tricks 2/3/4, The River 12/14/16, Fold 20/25/30, Rainbow 7/8/9 (Weak 2/3/4), Bluff Call 10/12/14 (14/16/18), Safe Play 9/11/13 (12/14/16). **HeartSteal costs one Heart and Dazzling Personality one Club** (they were two chips, so neither is Mighty now); HeartSteal is 8 Block at every tier with Weak 1/2/3, Dazzling's Weak is 1/2/3.
- **Slow Playing grants Strength, not Rage** (designer: "replace it completely"). The op is `strength_per_weak`; the card no longer lists the Rage keyword. Rage still exists for the Loan Shark.
- **Face Reader pays per incoming hit**: `block_per_incoming_hit`, and `CombatSim.incoming_hit_count()` sums the announced instances of every living, non-stunned enemy whose move would deal more than 0 (Multistrike counts). **`begin_round` now fires the passives AFTER the intents are built**, or a per-hit passive would pay nothing at a round start. Frail still taxes the per-unit figure and the total is that figure times the hits.
- **Sturdy** (designer's wording: "Increase Block gain by X"): an intensity buff, `StatusRules.block_gained` adds it first and Frail takes its 25% off the total, and it may go negative (never below 0 Block, and no Block out of an ability that grants none). Enemies get it on their own `self_block` too. Icon `assets/icons/status_sturdy.png` (a manifest entry exists). **Negative Strength** cuts a hit (`attack_damage` floors at 0, and Weak no longer lifts a 0 hit to 1); the status row shows the minus sign.
- **Dealer Bust is a health threshold**: at 21 health, once per fight, it is stunned and its Strength erased. `passive_counter` for a Dealer is now the health left above 21 (set at spawn from the rolled health), so the plaque still counts down to 0. **Dealer moves are 2x2.**
- **Gift is immediate**, see the passives line above. The `gift_promised` event is gone; `chips_generated` with `source: gift` and the giver's `actor` is the whole trail, and the presenter was already handling it.
- **Act I health**: Bouncer 53 to 59, Server 25 to 31 (its third move is one hit of 8), Dealer 43 to 49, Manager 39 to 45, Chip Goblin 19 to 23. **Chip Golem**: Bash is Deal 14 + Absorb, Harden is 15 Block + Gift 1.
- **Coin bands** (`act1_lineups.json`): 36 to 44, 45 to 55, 54 to 66, 63 to 77, 72 to 88, Elites 90 to 110, the boss still 0.
- **Loans are seven, all on a 3-turn clock** (`data/loans/loans.json`): 1, 2 and 3 random chips for 10, 20 and 30 damage, Heal 10 for 15, Muscle Loan (Strength +3 then -5), Plating Loan (Sturdy +2 then -4) and Cash Advance. The heal loan is no longer hidden at full health. **`[Encounter Value]` is the fight being played (1 to 10)**: `EncounterFactory` puts `"encounter"` in the combat config, `CombatSim.encounter_value` carries it, loan coins are written as `per_encounter` and **resolved to a concrete `amount` when the loan settles**, and `loan_text()` fills `{coins}` in the offer and in the debt chip's tooltip (the sim stores the resolved text on the loan record). Penalties that lose Strength or Sturdy are plain `apply_status` with negative `stacks` on the hero.
- **The path memory** (designer: "the game remembers which option of encounter choices the player gets, and can't use that option for the next 2 runs after it"): `PathPicker` (pure) closes the last two paths used; `AppSettings.recent_paths` keeps them (oldest first, saved under `gameplay`); `Game.map_options()` passes them in and records the path **the moment it is rolled**, so an abandoned run still counts and so does the tutorial's run once it reaches a map. `MapGenerator.next_options(db, run, rng, recent = [])` defaults to nothing, so **the bots keep drawing from all six**. A run that already has a path keeps it whatever is closed (an in-flight save is never re-rolled). Six paths, two closed, four open.

## Build 1.28 (patch 0.131, designer's notes)

- **Slow Playing no longer snowballs.** Strength is permanent, and the op counted every Weak stack on the field, which piles up turn after turn (2, 5, 9, 14, 20 over five turns). It now gives Strength for the Weak THIS use applied: `CombatSim.weak_applied` is reset at the start of `_fire_ability`, `_op_apply_status` adds the Weak it puts on an enemy, and `strength_per_weak` multiplies it. So it is a steady +2/+3/+4 by tier, which is also what makes the upgrade tiers matter. If the designer meant "one Strength per Weak enemy" instead, that is a one-line change in `EffectInterpreter`.
- **Loan offers explain their keywords on hover.** A loan def carries `keywords` (Muscle Loan: strength, Plating Loan: sturdy; linted against the keyword list), the offer in `choice_offered` carries them, and `OptionsOverlay` shows a tooltip-style bubble under the hovered option (`_show_keyword_tip`, mouse-transparent so it cannot flicker the hover). `CB_DEBUG_LOAN_TIP=N` shows option N's bubble for a screenshot.
- **Shop tiles.** A relic's or the Extra Reel's blurb sits in its own expanding, centring slot between the title and the buy button. Every sticker tile is the same size with its title on ONE line at one shared size (`_title_size_that_fits` measures the longest, "Diamond Sticker", in the display face, 22 down to 14), so nothing wraps and grows.
- **Screen titles wrap** (`ScreenBase.build_screen`, `AUTOWRAP_WORD_SMART`). "MR. MONEYBAGS DEFEATED!" at the 110 px banner size is wider than the 64% column; its minimum width widened the column and everything under it sat to the right of centre. It now breaks onto two lines.

## The floorplan map (build 1.29, designer's mock)

The Act I Choice screen is a top-down plan of the casino instead of two cards over a ribbon: a long red-carpet promenade runs from the Grand Lobby (stop 1) to Mr. Moneybags' penthouse (stop 10), and each stop from 2 to 9 is a PAIR of rooms off it, one above and one below. The game's rules did not change: it is still the six authored paths, a pair at each of stops 2 to 9, and `Game.choose_encounter(option)` for the room taken.
- **Pure layout** (`src/core/map/floorplan_layout.gd`, tested): the 1920 x 1072 painting's coordinates, eight columns 175 px apart from x 345, rooms 150 wide, the promenade at y 562, `column_x/room_rect/token_position/door_position/slot_of`. **Positions were measured off the painting**, so regenerating `assets/map/act1_floorplan.jpg` means re-measuring them.
- **Presenter** (`src/ui/map/floorplan_map.gd`, a `Control` the `MapScreen` adds): the painting, a `draw`-signal overlay for tints, borders, the route, markers and Ace, an invisible flat `Button` per room for hover, focus and click, a title block, an "Abilities (N)" button, the hover card and a legend. Everything lives on the painting's stage, scaled to fit the window. The painting is neutral (sixteen different casino rooms); **each room's TYPE is drawn over it with the existing `encounter_<type>.png` icons**, so one painting serves all six paths. Room names ("Poker Room", "Vault"...) are flavour only.
- **States**: a stop behind you shows the room taken (lit, ticked, the route runs into it) and the other room closed (dimmed); the stop you are at has its two doors glowing gold with a pulsing ring and a marching dashed line; stops ahead show the path's pair faintly. **The whole path's room types are visible**, where the old ribbon showed `?` for everything ahead: the designer approved the mock that way.
- **Which room was taken** is not stored: `history` holds types only, so `FloorplanLayout.slot_of(pair, type)` finds it in the path's pair (a pair never repeats a type). `MapGenerator.pair_at(path, stop)` and `path_by_id(db, id)` are the new public readers of the authored data.
- **The scene keeps its path** (`map_screen.tscn`), so the curtain transition, music, ambience and tests are untouched; `MapScreen._ready` branches on `USE_FLOORPLAN`. The transition curtain needs an `idle_curtain` node on every screen, but drapes would cover the lobby and the penthouse, so one is added with `modulate.a = 0` (the transition toggles `visible`, never alpha).
- **To go back to the old screen**: set `const USE_FLOORPLAN := false` in `src/ui/map_screen.gd`. Nothing else changes. `git checkout act1-map-ribbon` (a tag on the last commit before the floorplan) restores the exact old tree, and `test_floorplan_map.gd` asserts the old screen's code is still in the file.
- Review hooks: `CB_DEBUG_MAP="combat,story"` (history, as before) opens the screen standalone; `CB_DEBUG_MAP_PICK=N` takes the Nth open door after 1.5 s, which is how a real run was driven through a click (stop 2 into the casino screen).
- Not done: a phone layout (the stage just scales), and Act II's floor graph is a separate design (the Act II mock lives in the published "Floorplan Map" artifact).

## Build 1.29 notes (patch 0.132, designer's notes; the floorplan map above is part of this build)

- **Bad Beat glows while an enemy is marked.** `AbilityCard.wants_glow` only knew `cash_in` for Marks, and Bad Beat has no Cash In: its Block hangs on the `enemy_marked` condition. It now reads that condition too (any marked enemy, not only the target).
- **Face Reader procs only at the start of a turn.** A new ability field, `proc_on_play` (default true, `Defs.AbilityDef`), decides whether a no-trigger passive also pays the turn it is played; Face Reader sets it to false, so playing it only switches it on and the block comes from the NEXT turn start (still once per fight, still per announced hit). This reverses the 0.113 ruling ("two chips that buy nothing read as broken math"). **House Edge reads the same ("at the start of your turn") and still pays on play**: the note named Face Reader only, and `test_build_129.gd` pins that Face Reader is the one passive with the flag. Flipping House Edge is one line of data.
- **The map**: the "Abilities" button under "Choose Your Path" is gone (the header's Layout button opens the loadout), `FloorplanMap.setup` lost its two arguments, and "ENCOUNTER X OF 10" uses the `SubtitleLabel` face, the Alfa Slab the header's timer and gold use, not the plain body font.
- **Risky Dealings art**: the banknotes in the machine's mouth are removed (`assets/story/story_risky_dealings.png`, edited with Nano Banana Pro from the old picture, resized back to 1536 x 1024; the old one is in git history).

## Build 1.30: the reward screen (patch 0.133, designer's mock)

`src/ui/reward_screen.gd` (now `class_name RewardScreen`) was rebuilt from a published mock: a smaller "Winnings" title with a VICTORY eyebrow, then **one lit glass tile per reward**, centred as a row (the coin tile always; after an Elite a gold-edged relic tile beside it with art, name and full text, so it works with or without a relic; no purse readout, the designer dropped it), a "CHOOSE ONE ABILITY" rule, the three cards at `CARD_SCALE` 1.6 (it was 1.7; the taller layout needs the room under the 64 px header), and a "Skip, take no ability" button with "The coins are already yours." under it. An upgrade offer wears a pill tag in the tier colour (`upgrade_tag`: just "UPGRADE!" since build 1.34, the new frame already shows the tier) plus the glow ring; a new one says NEW. `hand_full_warning(run, choices)` (pure, tested in `test_build_130.gd`) shows a side note when six are equipped and any offer is new (the doc's Ability Choosing Screen). `CB_DEBUG_ELITE=1` shows the relic tile in the standalone launch. `TierStyle.upgrade_badge` is no longer used by this screen (the shop still uses it).

## Build 1.31: rest and treasure screens (patch 0.134, designer's mock)

`RestScreen` and `TreasureScreen` follow the Winnings look. The shared glass tiles live in `RewardTiles` (`src/ui/reward_tiles.gd`: `tile`, `coin_tile`, `relic_tile`, `heal_tile`), which `RewardScreen` now uses too. **Rest**: two big lit cards (the whole card is the button): Rest (pink edge, a `NeonHeart`, "+N HP", a `HealBar` showing the health you have and what the rest adds) and Scrounge (gold edge, the game's own chest art, "A reward"); `RestScreen.heal_amount(hp, max)` is the 30% rule, rounded up, capped at full health. What you got then shows in a tile (heal, coins or relic) with a flavour line and its own title ("Feeling Better", "A Little Luck", "A Lucky Find"). The old duplicate "HP and coins" line is gone (the header owns both). **Treasure**: the chest on a warm radial glow, the relic in the gold tile, or a coin tile when every relic is owned. The rules are unchanged. **Art decisions**: `NeonHeart` is DRAWN (a fine neon line heart with a heartbeat, `src/ui/combat/neon_heart.gd`), the designer liked it; the chest stays the game's original `assets/props/treasure_chest.png` because every other style tried (neon line art in five forms, then painted, flat, glossy, art deco and inked generations) was rejected: "return to the same art style as the art".

## Build 1.30 notes (patch 0.135, designer's notes)

- **House Edge marks only at turn start**, not also when played: `"proc_on_play": false` on the ability (tiers inherit it), the same flag Face Reader got in 1.29. This supersedes the 1.29 line above that left House Edge paying on play; `test_build_129.gd` now pins both as the waiting passives.
- **"Enemy Strength affects all enemies" (a Server hit harder next to Drunk Patrons) is NOT a bug in the sim.** Liquid Courage is `self_status` on the Patron only; a Server beside two Patrons keeps Strength 0 (`test_build_130_notes.gd` pins it, 6 rounds). What changes is the Server's hits against Ace: its own Hot Plate applies Vulnerable 2, and an announced hit already carries Vulnerable, so its 6 and 8 read 9 and 12 (the intent has shown the Vulnerable-adjusted figure since 0.114). If the designer still sees Strength on the wrong unit, it needs the exact fight (the Strength icon on the unit would settle it).

## Build 1.32: idle breathing (patch 0.136, designer's mock, option A as a node scale)

Every unit breathes: the whole figure stretches a touch taller and narrower from its soles, then settles, once every **3.5 s** at **1.1x strength** (`BreathRules`, `src/core/breath_rules.gd`: `PERIOD`, `STRENGTH`, `STRETCH` 2.8%, `SQUEEZE` 1.2%, `curve(phase)` with a slightly quicker inhale, `scale_at(phase)`). It is a plain `scale` on `UnitView._breath` (the wrapper the sprite hangs off), pivoted at the figure's soles (`_soles_pivot()`: the soles row comes from `Image.get_used_rect`, cached, and the drawn height accounts for the keep-aspect letterbox), driven from `_process` with each unit on its own random phase. **Why not a shader**: the first try (a flash-shader row remap with a chest rise, commit c67225e) made every figure blurry; measured on screenshots, Ace's edge sharpness was 79 to 85 against 114.6 for the plain picture, so it was reverted (a203775). The plain scale measures 114.64 at rest and 114.67 at a full breath, so it does not soften anything. If a future breath ever needs the picture warped (chest rise), do it with mesh deformation, not by resampling the texture. `CB_DEBUG_BREATH=0..1` pins the breath for a screenshot. Research (web, Dec 2026): the usual single-sprite breath is a sine-eased scale loop on the sprite from a feet pivot, Y about 1.01 to 1.03 with a small X squeeze; large textures drawn much smaller want mipmaps, which were not needed here (the sharpness numbers above). The sprites' import has mipmaps off.

## Build 1.33: the body face is bold, white, with a black border (patch 0.137, designer's note)

The designer replaced the "basic" font everywhere with the face the ability cards already used (Nunito at weight 800, white with a black border). It is now the THEME default: `NeonTheme.build` sets `default_font` to the weight-800 variation (`BODY_WEIGHT`) and gives every body-text control type a black `font_outline_color` and `outline_size` 3 (`OUTLINED_TYPES`: Label, Button, CheckBox, LineEdit, RichTextLabel, tooltips, ProgressBar, tabs and so on). `get_theme_default_font()` users (the passive plaques and the intent numbers in `UnitView`, the title toggle) draw the same face, with `draw_string_outline` where they draw by hand. **The display faces keep their own look**: `SubtitleLabel` (Alfa Slab) is set to outline 0 and the script titles keep their glow. Screens were checked before and after at 1920 x 1080 (title, settings, codex, combat, loan offer, reward, rest, treasure, shop, casino hub and its three games, story, map, loadout, sticker, victory, defeat, intro); the only fix needed was the reward screen's "hand is full" note (wider). **Tutorial bubbles**: paper-coloured, so white text would not read; they keep dark ink in the bold face with NO outline (an explicit `outline_size` 0), and are 360 wide (were 330). Open question for the designer: dark bubbles with the white-and-black text instead. The intro comic's captions keep their own typewriter face. Test: `test_font_theme.gd`.

## Build 1.34 notes (patch 0.138, the designer's "patch 1.31" notes)

- **Chip tooltips are capitalised**: "Spade Chips: 2. Drag onto an ability socket.", "Spade Chip socketed (click to return)", "Needs: Any Suit" / "Needs: Club".
- **The "Usable ... per turn." sentence is italic** on every card that prints it (Color Up at its two upgrades). RichTextLabel needs an `italics_font`: Nunito has no italic file, so `AbilityCard.italic_font()` shears the weight-800 face (`variation_transform`), and **`italics_font_size` must be set beside `normal_font_size`** or the italic words render at the default 22 px. `italicise_usable` wraps the sentence word by word so the balanced line breaks still work. Note a `FontVariation` whose base is another `FontVariation` loses the weight: build it from the file.
- **Leaving the shop no longer destroys the overflow ability**: `ScreenTransitionRules.empties_trash` is false when the destination is `loadout_screen` or `sticker_screen` (`KEEPS_TRASH`), so the 7th ability reaches Choose Your Hand and is only destroyed when that screen is left. Shop to map still empties it.
- **The Bucklers fire on every chip you get**, not only the spin: new relic trigger `chips_generated` (it was already in `KNOWN_TRIGGERS`, never fired) and op `block_per_gained_chip`, reading `CombatSim.last_gained` (set by `on_chips_gained(by suit)`, called from the spin payout, an Earn (`add_chips`) and a gift or break chip). `_gained_matches` keeps a Buckler from flashing for another suit's chip. `block_per_chip` (last spin's payout) is unchanged and still serves abilities.
- **A card's damage figure counts the target's Vulnerable** ("update vulnerable damage", read as that: the notes did not say more): `CombatSim.preview_damage(base, ability, vs_target = true)` runs it through the Vulnerable of `Targeting.peek` (the target `effective_target` would pick, WITHOUT recording it), and a card that hits several enemies (`AbilityCard.hits_many`: all_enemies or random_enemy) passes false. Cards re-read their numbers when the target changes and when a status lands (`AbilityCard.refresh_numbers`). If the designer meant the 25% vs 50% wording (the sheet's old Others tab says 25%, the Act II keywords say 50%, the game uses 50%), that is a different change.
- **Tutorial banter bubbles stack**: Ace's first line on top, the Bouncer's under it, Ace's reply under that (`TutorialDirector.say(..., y_offset)`, `TutorialFlow.BANTER_STEP` 100), each still beside its speaker, all kept up until the end of the exchange.
- **Git trap hit while staging**: `git cat-file -p ... | Out-String` corrupts non-ASCII in this PowerShell; dump the blob with `cmd /c "git cat-file -p HEAD:path > file"` when building a staged blob.

## Act II: the office (build 1.35)

The run no longer ends at Mr. Moneybags. Beating him heals Ace in full, pays the boss's 135 to 165 coins and opens the reward screen (an ability AND a relic); the next map is Act II, the office tower, ending with the CEO. There is no transition screen yet (designer: "the game simply continues"). Victory comes only after the LAST act's boss (`RunState.is_last_act()`).
- **The act lives on the run**: `RunState.act`, `act_complete`, `advance_act()` (full heal, act perks dropped, deferred pay dropped, a fresh path). **`encounter_number()` is run-wide and IS the Encounter Value (Act II is 11 to 20)**; `stop()` / `current_stop()` / `act_history()` count inside the act, and every "encounter X of 10" on screen uses them. `CB_DEBUG_ACT=2` starts a debug run in Act II (`Game._skip_to_act`).
- **Act II's map is a floor graph** (`data/encounters/act2_floor.json`: per stop its slots, top/mid/bottom, and the corridor `links` from each room to the next stop's rooms). Six `act2_path_N` paths sit on it; `RunState.rooms` records the slot taken at each stop, and `MapGenerator.open_rooms` only offers the rooms a corridor reaches. Path memory is per act. The screen is `FloorplanMap` with `OfficeLayout` (`src/core/map/office_layout.gd`, positions measured off `assets/map/act2_floorplan.jpg`; regenerate the painting, re-measure). New encounter types: `mid_boss` (the Floor Manager at stop 5, fought like an Elite, pays a relic) and `after_hours`.
- **Act II content**: `data/enemies/act2_enemies.json` (eleven passives, all data, see `ContentDB.KNOWN_PASSIVES` and `keywords.json`), `act2_lineups.json` (15 stage lineups, 3 Elites, `performance_review` mid-boss, `hostile_takeover` boss). **A summoner whose field is full skips its summon** (`_skip_summon_if_full`, every summoning enemy, designer). The Dedicated Employee splits with the Workstation seated INWARD so it swings before the pair combine (designer). The Prototype's move follows the suit it raffles. Fight coins never depend on kills.
- **After Hours** (`src/core/run/after_hours.gd`, `src/ui/after_hours_screen.gd`): Overtime (a 6-hour shift deck, Burnout into the next fight), the Playtest Lab (a gacha with a pity counter remembered between acts), Self-Assessment (sign a KPI, settled after the next fight: a raise or a write-up).
- **Stories**: `data/events/act2_story_events.json`, nine of them (Time Out plus eight); Act I stories never appear in Act II and a story may close after a stop (`max_stop`, the Elevator). Their numbers are about a third of the draft's multipliers because the Encounter Value is 11 to 20 (designer asked for about 1.5x Act I with bigger risk). New run ops: `act_relic`, `lose_relic`, `lose_max_hp`, `next_combat` (staged on `RunState.next_combat`, applied by the sim, extra enemies before statuses), `deferred` (Stock Options, locked at the value it was chosen, `RunEffects.pay_deferred` on the way into the map), `room_override` (the Elevator), `remove_sticker`, `upgrade_random`, and four PICKS the story screen asks for (`RunEffects.pick_options` / `apply_pick`). A choice may `require` coins, a relic, a sticker, a second ability or an upgradeable one; unavailable ones show greyed out. Story-only relics (`story_relics.json`, `pool: false`) never drop; the Energy Drink has `charges` (5 rounds, carried fight to fight on `RunState.relic_charges`).
- **Shop prices are 1.5x in Act II** (`ShopStock.ACT_PRICE_MULT`).
- **Look**: `Game.apply_act_look()` switches `NeonPalette` to `office` and rebuilds the theme; Act II fights stand on `LivingBackdrop.office_floor()` (`bg_office.png`) and ScreenBase screens use it as their background. Enemy sprites were keyed at 1024x1536 from the design session's raw generations (NOT colour-graded); the CEO swaps to `boss_the_ceo_phase1.png` on `enemy_phase`.
- **Balance**: the bot still never reaches Act II (0/40, avg death 6.5, coins 107), so Act II numbers are untested by the instrument. Tune by hand once it is playable (designer: "we will make adjustments after its playable").

## Build 1.36 (patch 1.32, designer's list)

- **Vulnerable is +25% everywhere** (designer: "vulnerable on all instances in the game should be 25% bonus and not 50%, including player relics"). `StatusRules.VULNERABLE_PCT` 0.25 and every keyword, status and relic text says 25%. This reverses the 0.114 move to 50%; `test_patch_132.gd` fails if a data file pairs Vulnerable with 50% again.
- **Starters are upgrades only once dropped**: `Rewards.upgradeable_pool` skips a `pool: "starter"` ability that is not EQUIPPED, so Card Sling, Quick Maneuvers and Color Up come back only as upgrades of a copy you still hold. This narrows the 0.19 call ("starters are offered like anything else").
- **Color Up gold** is "Earn a Spade. Usable 3 times per turn." (`per_turn` 3, it was unlimited).
- **Music stops for the win and loss stings**: `Audio.hush_for(id)` silences the music deck for exactly the sting's length and fades straight back in (it used to `duck()`, which only lowered it, so the two overlapped); `combat_screen` calls it with `sting_victory` / `sting_defeat`.
- **A story's staked relic shows on the reward screen**: `Game.combat_finished` diffs `run.relic_ids` across the payout and passes `won_relics`; the reward screen adds a "Story prize" tile for each (Guarded Treasure's relic used to arrive unseen).
- **Split and combine units sit where the old unit stood**: `enemy_summoned` carries `summoner` (empty for a split or combine), and `seat_summon(..., summoned = false)` takes the free slot beside the INNER neighbour instead of the summoner's outward rule, which sent the Dedicated Employee's pieces to the edge of the row.
- **The Floor Manager starts at the back**: `performance_review` is `temp, temp, floor_manager` (centre-outward, so last is the back).
- **Quota and Audit are a panel** (`src/ui/combat/quota_panel.gd`, from the designer's mock): a glass card above the Floor Manager with its own drawn symbol (a clipboard with rising bars for Quota, a magnifier for Audit), the terms, a meter the presenter fills as Ace deals damage (`_round_dealt`) or gains Block (`_round_block`) this turn, and the verdict (MET in green, FAILED in red) when the turn ends. Its words are static and tested. `quota` and `audit` are keywords.
- **The office map is the splitting tree again**: `FloorplanMap` draws Act II's corridors from the floor graph's `links` through `OfficeLayout.HALLWAYS` (`OfficeLayout.corridor(stop, from, to)`: room, hallway, hallway, room): walked in the tube colour, the next choices as marching gold dashes, everything ahead as dots, with a YOU ARE HERE pill over Ace in the hallway. Room names are the design's (Lobby, Back Office, HR Office...).
- **Elevator doors replace the curtain in Act II**: see "Accordion lift doors" below (the 1.32 brushed steel slide doors were rejected and replaced).
- **Every passive has an icon**: eleven `passive_<type>.png` badges for the Act II passives (prompts in the manifest, keyed with `chroma_key.gd`); `UnitView.passive_icon_path(kind)` reads them and the test walks `KNOWN_PASSIVES`.
- **Bot**: 0/40, avg death 6.8, coins 116 (was 6.5 / 107). The gentler Vulnerable lets a run beat Mr. Moneybags now and then, so the bot test allows a death up to encounter 20.

## Accordion lift doors (patch 1.33, the designer's approved mock)

Act II has no drapes anywhere. Folding warehouse-style lift doors (18 steel pleats pulled by a post with a chrome handle, hazard stripes at the base and a blue safety edge) stand at both edges of every Act II screen and are the act's transition.
- **Rules** (`src/core/elevator_rules.gd`, pure, tested by `test_elevator_rules.gd`): everything in the mock's 1440 px units (scaled by `view.x / MOCK_W`). Parked 43 px per side (3%), 25 px on the map; the idle `twitch(t)` keyframes (in, a bump against "someone in the doorway", back) lasting `TWITCH_CYCLE` 5 s and coming every `IDLE_PERIOD` 10 s (`cycle_at(clock)` rests for the first 5 s of each period; designer 1.35, it was every 5 s) with `flash(t)` turning the safety edge amber on the bump; the ride's `closing`/`opening` curves, `knock`, and `CLOSE_SEC` 0.55 + `SHUT_SEC` 0.75 + `OPEN_SEC` 0.75 (2.05 s, against the curtain's 1.5 s). `STICKERS` is the ten stickers' place on each sheet.
- **Drawing** (`src/ui/fx/accordion_doors.gd`, `AccordionDoors`): one node, all `_draw`. `AccordionDoors.idle(on_map)` is the quiet pair (shade `IDLE_SHADE` 0.55, group `idle_doors`, its own real-seconds clock that restarts when it is shown again). Placed by `LivingBackdrop.office_floor()` (which no longer hangs the curtain overlay), `ScreenBase.build_screen` in Act II, and `MapScreen._build_floorplan` in Act II with `on_map` true; `FloorplanMap._fit` keeps `MAP_MARGIN` of the width free per side in Act II so the plan sits between them.
- **Stickers only exist on the ride** and are drawn in the sheet's own coordinates through the same transform that squeezes the pleats, so they come out of the folds narrow and widen as the doors unfold; the pleats' light and shadow are laid over them. The four suit stickers use the game's suit art; the rest ("I HATE MY JOB" in Permanent Marker, `assets/fonts/PermanentMarker-Regular.ttf`, Apache licence; World's Okayest Employee; Ask me about my KPIs; Do Not Lean on Doors; a Dreams Casino souvenir; Synergy!) are drawn.
- **The ride** (`src/ui/fx/elevator_transition.gd`, same contract as `CurtainTransition`): reads the parked width off the visible idle doors (0 when the screen has none, so from Act I they come in from off screen), hides every idle pair for the ride and shows them at the end, unfolds to shut, knocks, holds the full `SHUT_SEC` however soon `Game` calls `reveal`, ticks the amber floor indicator and shows a DING pill, then folds back to the new screen's parked width. Wall clock. No ding sound yet (needs a `SoundBank` id). `CB_DEBUG_CURTAIN_POSE=0..1` with `CB_DEBUG_ACT=2` (and `CB_DEBUG_CURTAIN_SCREEN=rest`, about 480 frames) poses it.

## Build 1.37 (patch 1.34, designer's list): difficulty and silver offers

- **Sheet sync**: Aggressive Workstation 19 to 21 HP (was 14 to 16), Scared Employee 9 to 11 (was 14 to 16). Its attack is still Deal 2X3.
- **Every enemy is 1.3x** (`EncounterFactory.ENEMY_SCALE`): the factory puts it in the combat config as `hp_mult` and `dmg_mult`, and the sim multiplies a rolled health at spawn and each hit when a move is built (`_move_per_hit`, so the announced intent carries it) and the Prototype's curse bite. **The data stays the sheet's numbers**, so a sheet sync is still a straight transcription and the sheet-pinning tests are untouched. Not scaled: Block, heals, self damage, the Reliant passive's damage to allies, and the tutorial fight (`TutorialScript.apply` sets both back to 1.0, it is scripted around the Bouncer's real numbers). Loan penalties are not enemy damage and are unchanged. Applies to bosses and Elites too. Bot baseline **0/40, avg death 4.4, coins 81** (was 6.8 / 116); the designer asked for this ("we should up the difficulty"), so it is a deliberate setting.
- **Act II silver offers**: `Rewards.silver_chance_pct(run)` is (run-wide encounter number + 5) percent in Act II (16% at 11, 25% at 20), 0 in Act I. `Rewards.ability_offers()` rolls it per offer slot and a hit is an ability the hero does NOT own, offered already at silver (tier 1); with none left it falls back to the ordinary draw. No roll is made in Act I, so Act I seeds draw exactly as before. `ability_choices()` is the same draw as plain ids. `RunState.acquire_ability(id, tier)` starts a NEW ability at that tier (also when it lands in the trash); a duplicate still upgrades one tier. The reward card shows a silver frame, glow and a "NEW SILVER" tag. The shop's four ability offers are unchanged. "Total encounter number" is read as `history.size()`, the fight just won.
- **Patch 1.33 notes**: Strength's keyword and status text is the sheet's ("Increase damage dealt by X."). **The River is now one hit of its amount per expended ability** (`EffectInterpreter`, `damage_per_ability`), not one lump of amount x N, so Strength, Weak, Vulnerable and Rage act on every repeat; unmodified totals are unchanged (12 x N). A use-limited ability dims the moment it fires: `AbilityCard.flash_fire()` settles on `resting_modulate()` instead of white (the dim used to wait for the end-of-batch refresh, after the animations). Read "expanded" in the designer's note as "expended"; if they meant every ability, not just per-turn/per-fight ones, dimming all of them after use is a one-line change in `resting_modulate()`.
- **Act II music** (designer picked mock 3, "warped muzak", the casino's lounge band repurposed as office muzak): five themes, `office_map`, `office_combat`, `office_boss`, `office_shop`, `office_story` (`SoundBank.OFFICE_MUSIC_IDS`). `ScreenMusic.track_for(scene, args, act)` swaps any in-run theme for its `office_` twin from Act II on, including the boss override (the Floor Manager and the CEO share `office_boss`); menu, victory and defeat stay the casino's. `ambience_for(scene, act)` is empty in Act II (the slot-machine room tone is wrong in an office; an office room tone is an open idea). **They ship as MP3** (`path_for` picks it, manifest `"ext": "mp3"`, which makes `generate_audio.mjs` copy the service's file without the ffmpeg pass): no encoder on the dev machine, so there is no seam crossfade and a loop may click faintly at the join. Generated with Lyria 3.5 (prompts in the manifest). The first mocks (6.6 s cuts) were `lyria-3-clip-preview` calls trimmed at an MP3 frame boundary in PowerShell.

## After Hours restyle (build 1.36, designer's "After Hours" mock)

The hub and its three games were rebuilt to the mock: the hub is three 440 px glass doors with drawn icons (clock, phone, clipboard) under a 112 px neon title, a buzzing tube light and the wall clock stuck at 11:47 (`AfterHoursDeco`, behind the column). Every look shared by the four screens lives in `AhStyle` (`src/ui/after_hours/ah_style.gd`): `glass`/`panel`, `pill`/`style_pill_button`, `heading`, `eyebrow`, `slab`, `ink` (dark text on paper must drop the theme's black outline), `gradient_rect` (a rounded three-stop shader, the phone's screen) and the `Icon` class. Colours come from `NeonPalette.current()` (the blue office row in a real run; the standalone debug launch calls `Game.apply_act_look()` for the same reason). Each game hides the ScreenBase title and draws its own heading, as the mock does. Overtime: a paper time card tilted -2 degrees (a rotated child must sit in a plain `Control` holder, because a container resets rotation), dashed slots, the Shift Report card recoloured per draw, the tally panel with Burnout pips. Playtest Lab: Fortune Tap in a phone bezel, pity meter, the pull log. Self-Assessment: KPI cards that light when picked, the Raise and Write-Up terms, and the "in the next fight" tracker. The mock's "This run" spend line reads "Tonight" because the game only counts the current visit. Rules and tests are untouched. Review hook: `CB_DEBUG_CURTAIN_SCREEN=after_hours` with `CB_DEBUG_ACT=2`, `CB_DEBUG_AFTER_HOURS=overtime|lab|review` and `CB_DEBUG_AUTOSPIN=1`.

## Ace stats re-synced to the sheet (Dec 2026)

The capabilities sheet's Ace tab (now named "Ace - Abilities ", note the trailing space) was re-read against `data/abilities/ace_abilities.json` and only two abilities had moved: **Double Down is 14 / 18 at base, 16 / 21 silver, 18 / 24 gold** (was 9 / 15, 13 / 20, 15 / 26) and **Bust is 31 / 34 / 37** (was 28 / 31 / 34). The other 23 match, tiers, costs and use limits included. `test_sheet_126.gd` holds the table and the old pins in `test_patch_019`, `test_patch_020` and `test_patch_mechanics` moved with it. Bot baseline is now **0/40, avg death 4.9, coins 93** (was 4.4 / 81), a consequence of the stronger kit, not a regression.

**Card figures are rewritten in one pass** (Dec 2026, "Double Down shows 11 twice under Weak"): `AbilityCard._refresh_description` used to swap one base figure at a time, largest first, and once Double Down became 14 / 18 the Weak preview of 18 (14) was matched again as the base 14 (11), so both read 11. `_replace_numbers(text, previews)` walks the ORIGINAL text once and skips bbcode tags, so a modified figure can equal another figure's base. `test_weak_card_numbers.gd` pins it.

## The 1.3x enemy scale is reverted (Dec 2026, designer)

`EncounterFactory.ENEMY_SCALE` is back to **1.0**, superseding the "Every enemy is 1.3x" bullet in Build 1.37 (the plumbing, `hp_mult`/`dmg_mult` in the config and the sim, stays as a knob and is pinned at 1.0). It had made Act I tougher too, and the designer had already raised Act II's health in the sheet himself. **Every enemy's health now equals the sheet's Enemies tab**: Act I already did, and Act II was re-transcribed (Dedicated Employee 35 to 40, Aggressive Workstation 24 to 26, Scared Employee 14 to 16, Prototype 38 to 45, Deranged Artist 99 to 105, Unpaid Intern 21 to 25, Compliance Auditor 60 to 69, Team Manager 42 to 67, Temp 13, HR Director 162 to 177, Project Manager and Head of Monetization 150 to 165, Floor Manager 144 to 158, CEO 240 to 255). Bot baseline: **0/40, avg death 7.1, coins 135**.

Review hook: `CB_DEBUG_ACT=2` on the standalone reward screen (`res://scenes/screens/reward_screen.tscn`) opens it as an Act II reward (12 fights behind it, office palette), so the silver offers can be seen. Measured over 2000 draws: a silver slot is 15.8% at encounter 11, 19.8% at 15 and 24.8% at 20; a reward screen holds at least one silver 41%, 49% and 58% of the time.

## Patch 1.34b (designer's "path 1.34 notes", Dec 2026)

- **Relics never sit behind the encounter tab**: `HeaderHud._split_relics` fills the left row up to the tab and the rest continue in `_relics_overflow` on the tab's right side (the icons live in `_relic_icons`, re-homed when the split changes).
- **A Quota/Audit panel turns green as soon as it is met** (`QuotaPanel._edge`: `done >= need`), not only when Pass checks it.
- **Extra Reel is 150 + 150 per reel already bought** (`ShopStock.REEL_BASE_PRICE`/`REEL_PRICE_STEP`; Act II still 1.5x on top).
- **Pay Line is disabled**: `Rewards.DISABLED` keeps it out of `upgradeable_pool` (reward screen and shop). The def stays so an old save holding one still loads.
- **Passive text is the sheet's** (`data/keywords/keywords.json`, first person: "When I die, I split."). The plaque tooltip wraps through `UnitView.wrap_passive`: a line goes down once it has 50 characters, at the next space.
- **Enemy numbers re-synced to the sheet** (Enemies tab is `sheet6.xml`): CEO 120 to 140 (was 240 to 255) with the sheet's two phases (Hire Muscle / Deal 14 / 2X8, each +10 Block; Golden Parachute heal 60 + 20 Block, then 4X2, 10X1, Sturdy 2), Ticket 15 HP, Temp Deal 6, Workstation 3X3, Auditor (12 + Frail, 4X3 + 6 Block, Sturdy 2, Red Tape also gains 1 Strength), Team Manager gains Taunt 1, HR Director (Layoffs 3 rounds; Rage 7; Frail; Strength 4), Project Manager (Stand Up 9 + 15 Block, Summon 2 Tickets, 3X3; Scope Creep now summons a Ticket or, when it cannot, gains 3 Strength: the per-Ticket Strength is gone), Head of Monetization (7X4, Multistrike 3, **Steal 50 Coins** = new `steal_coins` intent key; Microtransactions take 20 per damaging hit, no heal, and the coins come back when it dies via `CombatActor.coins_held`), Floor Manager (Quota 25 / 20, Audit 15 / 20, Hire a Temp, no Performance Review move). Act I already matched.
- **Not built, flagged**: the CEO's Hostile Takeover line "I have Strength equal to my Sturdy" (it has Sturdy, not Strength), and the Floor Manager's "increase Tests and damage by 2" is the old Strength 2 on an ally death (Quota/Audit scale with Strength, so it does both).
- **Act II attack animations**: eleven enemies got `<id>_punch_windup|strike|follow.png` pose frames made as image EDITS of their idle sprites (`tools/art/gen_act2_poses.ps1`, a PowerShell port of the edit branch, then `chroma_key.gd`; NOT colour graded). The CEO is not included: it swaps sprite between phases and a pose set would show the wrong form.

## Patch 1.35 (designer's list, Dec 2026)

- **The sheet's AxB is "A attacks of B damage" for every enemy** (designer, after the Chip Goblin was reread: it is 4X1, four attacks of 1). That is `instances` x `per_hit` in the data, and the intent chip prints `instances x per_hit`. Act I always read that way; Act II had been transcribed the other way round and was fixed (Dedicated Employee 4X3, Auditor 4X3, Team Manager 3X4, Head of Monetization 7X4, CEO 2X8 / 4X2 / 10X1). `test_patch_135.gd` pins the table. A "Deal 3X0" is three attacks of 0, which is a real attack once Rage is added: the HR Director's Restructure is `instances 3, per_hit 0` plus Frail, and its Rage lands on all three.
- **CEO Shareholder Value is Sturdy 2 per ally death** (sheet). His Strength-equals-Sturdy rule (Hostile Takeover) is `CombatSim._mirror_sturdy`.
- **Dropping an equipped ability on an occupied bin swaps** (`RunState.drop_in_trash`): the occupant used to be deleted, a silver one included. The Energy Drink now has its own icon (`relic_energy_drink.png`).
- **Act II fighters stand on the carpet**: `LivingBackdrop.fit_floor` slides the office painting up (no zoom, clamped so no edge shows) and `UnitView.contact_shadows` draws a soft shadow under each unit, both set in `combat_screen._build_layout` when in Act II.
- **Both CEO forms have attack frames** (`the_ceo_punch_*`, `the_ceo_phase1_punch_*`); `UnitView.show_phase` reloads the pose set for the new form.
