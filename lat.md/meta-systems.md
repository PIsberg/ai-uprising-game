# Meta Progression and Codex Systems

This document describes the out-of-mission systems: the campaign progression route, the armory upgrade shop, and the 3D codex archives.

## Campaign Map
<!-- lat: { "require-code-mention": true } -->
The campaign map interface (`scripts/ui/campaign_map.gd`) renders an interactive holographic sector map:
* **Progression Route:** Serpentine mission nodes tracing the human resistance path toward the central AI core.
* **Sector Intel:** Displays hostile unit compositions, primary/secondary objectives, environmental hazard ratings, and boss encounters before deployment.
* **Navigation & State:** Supports mouse, keyboard, and controller navigation; synchronizes completed sectors and unlocked routes with `GameState.CAMPAIGN`.

## Personal Board
<!-- lat: { "require-code-mention": true } -->
Every campaign level keeps the player's top `GameState.BOARD_SIZE` (5) clears, ranked by the 0-100 performance points behind the letter grade, so a replay can beat a run with the same letter:
* **Entry:** `grade_level` calls `record_run(lid, {points, grade, time})`, which stamps the difficulty and date, inserts best first (a tie goes below the run already there), cuts at 5, writes `records.cfg` `[board]` and returns the 1-based place (0 off the board). UPRISING sectors, Daily Ops and levels with no id are not entered, and their stats carry no `board_place`.
* **Display:** the debrief adds `hud.board_line` ("PERFORMANCE 77 · BOARD #2 · TOP 91", "★ #1 PERSONAL BEST" for a first place); the campaign map's sector intel lists the board under the best rank (`campaign_map.board_text`).
* **Path:** `GameState.board_path` (default `RECORDS_PATH`) is where the per-level grades and boards are read and written; `tests/leaderboard_probe` redirects it.

## Transfer Learning
<!-- lat: { "require-code-mention": true } -->
A cleared sector can be played again by another level's rule, picked on the campaign map. The replay is outside the campaign, as a Daily Op is; [[level-system#Transfer Learning]] has the rules themselves.
* **Picking:** `campaign_map.rules_of(i)` is `RuleBook.takes(id)` for a cleared sector and nothing else. [T], pad Y or a click picks; the pick is dropped when the cursor moves on. `GameState.go_to_level(path, reset, rule)` sets `GameState.transfer` ({level, rule, score on entry}).
* **While it is on:** no directive rolls, nothing is saved, the front and Continue stay, and it goes on no board. TRY AGAIN puts the score back to what it was on entry (after the armory). Loading another level, Continue or the main menu ends it.
* **Cleared:** `note_transfer` writes the rule under the level in `records.cfg` `[transfer]` and pays `TRANSFER_BONUS` (1,000) once for the pair; the score goes into the campaign's save; the way on is back to the map, where a lamp under the sector is lit. All five rules, on any levels, unlock TRANSFER LEARNING.

## Story Thread
<!-- lat: { "require-code-mention": true } -->
The campaign's narrative spine lives in `StoryArc.BEATS` (`scripts/systems/story_arc.gd`), one beat per campaign level id:
* **The question:** the intro's 03:14 command; each level is one hop of the trace back to its sender, ARCHON.
* **Beat fields:** `act` (index into `StoryArc.ACTS`, six acts), `tagline` (the briefing's mood line), `trace` (what the previous level uncovered, empty for the first) and `lead` (one line on SECTOR CLEARED, what this level recovered; `StoryArc.lead`, shown by `hud.gd` `_update_lead_block`, not on a Daily Op).
* **Briefing:** `level_comic_briefing.gd` prints `StoryArc.act_header`, the tagline, a red thread bar built from `StoryArc.campaign_acts` and the trace card. The SUBLEVEL reveal cutscene opens on that level's trace.
* **Overlord:** `StoryArc.OVERLORD_LINES` holds three lines per act, none naming ARCHON. `hud.gd` `_opening_line` uses one when `AIDirector.greeting()` is empty, and the ambient drip draws one on 35% of the ticks where the director has no taunt (14% of all ticks once it has a read).
* **Lockout:** `AIDirector.lockout_update` (ticked every frame from `_process`) jams the held gun when it is the level's dominant gun at 72% focus; `AIDirector.is_jammed` gates `Weapon.try_fire`, and `hud.gd` toasts `lockout_started`. Covered by `overlord_lockout_probe`.
* **Ending:** the credits (`scripts/ui/credits.gd` `_entries`) open with `StoryArc.trace_recap`, every lead in campaign order; the victory broadcast and cutscene captions name the 03:14 order.
* **Endings:** after the victory cutscene, `EndingChoice` (`scripts/cutscene/ending_choice.gd`) asks what to do with ARCHON's last spark: `StoryArc.ENDINGS` SHUT IT DOWN (always), TAKE ITS SEAT (`ENDING_HIJACKS` 3 hijacks in the run) or SET IT FREE (`ENDING_BREACHES` 5 network breaches). `GameState.run_hijacks` / `run_breaches` count them (saved with the run, zeroed by `start_campaign`); locked endings show what they need. The pick is recorded in `records.cfg` `[endings]` (marked SEEN next time) and `EndingChoice.transmission_for` plays that ending's broadcast before the credits. `tests/ending_choice_probe`, `tests/ending_choice_shot` (windowed).
* **Rule:** a new campaign level needs a beat, with acts staying in campaign order. `tests/story_arc_probe` (suite).

## Armory Shop
<!-- lat: { "require-code-mention": true } -->
The Armory (`scripts/ui/armory.gd`) provides a meta-progression shop between combat missions:
* **Score Economy:** Converts player mission score and bounty rewards into credits for persistent equipment investments.
* **Permanent Upgrades:** Six run-long tracks (`Armory.KEYS`): `damage`, `mag` (clip size), `reload`, `blast` (grenade radius), `leech` (heal from damage dealt) and `stamina`.
* **Consumable Supplies:** Three supply keys (`Armory.SKEYS`): `ammo`, `grenades` and `health` (max HP on deploy). These persist for the whole run and are re-applied on every deploy.
* **Weapon Mods:** Four cards (`Armory.MKEYS`) with a gun picker: BUY + FIT buys a mod and fits it to the picked gun; owned mods FIT or SWAP for free. See [[weapons#Weapon Mods]].

## Daily Op
<!-- lat: { "require-code-mention": true } -->
One seeded level a day, outside the campaign (main menu, under Last Stand):
* **Seed:** `GameState.daily_op_for(date)` hashes the local date, so every player gets the same op on the same day: one non-boss campaign level other than the first, and one directive (always rolled).
* **Loadout:** HARD, with `GameState.daily_arsenal(level)`, the guns the campaign hands out before that level (weapon pacing); no Armory upgrades or mods.
* **Isolation:** `start_daily_op` snapshots the run state (`DAILY_RUN_KEYS`); while `daily_op` is set, `load_level` skips the campaign bookkeeping and `save_progress` refuses to write. `end_daily_op` (called by the main menu on every visit) restores the snapshot, so no path out of an op leaves its difficulty or guns behind.
* **Records:** `record_daily_clear` keeps the day's best score and a streak of consecutive days with a clear in `records.cfg` `[daily]`; the win screen shows score, best and streak and returns to the menu (`advance_level` -> `finish_daily_op`). `tests/daily_op_probe` (suite).

## Uprising Mode
<!-- lat: { "require-code-mention": true } -->
A seeded five-sector run with drafted patches, outside the campaign (main menu, under Daily Op):
* **Plan:** `GameState.uprising_plan(seed)` picks `UPRISING_SECTORS` - 1 non-boss campaign levels other than the first, in campaign order, then one boss level. Each sector keeps its own campaign-depth scaling (`campaign_progress` reads the level path) and gets the guns the campaign hands out before it (`daily_arsenal`); the run's arsenal only grows.
* **Draft:** clearing a sector (`advance_level` -> `_uprising_advance`) opens `scenes/ui/uprising_draft.tscn` with three offers from `UPRISING_PATCHES`, rolled from the seed, the sector and the reroll count. A patch is a buff with a cost: its `damage`/`incoming`/`move`/`pickup` multiply into the `directive_*_mult` getters (`uprising_mult`), `upgrade` grants Armory ranks, `lives` adds reboots. Runs roll no combat directive and skip the Armory (`can_buy_anything`): the patches are the build.
* **Reboots:** `UPRISING_LIVES` deaths are forgiven (`_uprising_on_death`); a retry rewinds the score to the sector's entry score (`load_level`). A cleared sector repairs one spent reboot, up to `max_lives`. The next death past the last reboot ends the run after `UPRISING_CLOSE_DELAY`.
* **Compute:** however the run ends (`_close_uprising`, or `abandon_uprising` from the main menu) it banks score / `UPRISING_SCORE_PER_COMPUTE` + `UPRISING_SECTOR_COMPUTE` per sector cleared (+ `UPRISING_CLEAR_COMPUTE` for a full clear) into `records.cfg` `[uprising]`. Compute pays for rerolls; lifetime compute (`earned`) unlocks the patches with an `unlock` threshold.
* **Isolation:** like a Daily Op, `start_uprising` snapshots `DAILY_RUN_KEYS` and `end_uprising` restores them; `save_progress` refuses to write and `go_to_level`/`load_level` skip the campaign bookkeeping. Story cutscenes (`CUTSCENE_FOR_LEVEL`) give way to the plain briefing. `tests/uprising_probe` (suite), `tests/uprising_playtest` (report).

## Telemetry
<!-- lat: { "require-code-mention": true } -->
A local playtest recorder (`scripts/autoload/telemetry.gd`, autoload `Telemetry`); it never sends anything anywhere.
* **When:** `enabled_by_default` is on for a windowed debug run (playing from source) and off headless (the probe suite) and in release exports; `--telemetry` / `--no-telemetry` override either way.
* **File:** one JSON object per line in `user://telemetry/<datetime>.jsonl`, the newest `KEEP_FILES` (50) kept. Events: `session_start`, `level_start` (mode, difficulty, directive, patches), `death` (killer, held gun, position, the hits of the last `RECENT_WINDOW` s), `task`, `breach` (a NETWORK BREACH and its label), `stuck` (a move key held `STUCK_TIME` s on the floor without moving), `level_end` (result clear/left/restart, grade, time, score, health lost by source, shots/hits/kills by weapon, kills by enemy), `session_end`.
* **Names:** damage sources are named by `Damageable.source_label`, the same function the death screen uses, so the report and the recap agree.
* **Report:** `tools/telemetry_report.py` (newest session, a given file, or `--all`) prints per level the attempts, clears, time, deaths by killer, top damage sources, weapon accuracy and kills, and stuck spots. `tests/telemetry_probe` (suite).

## Achievements
<!-- lat: { "require-code-mention": true } -->
Sixty-eight local unlocks for the game's signature moments (`scripts/autoload/achievements.gd`, autoload `Achievements`), listening to GameState signals only.

* **Defs:** `Achievements.DEFS` (id, title, desc, optional `count`); lifetime counters (`COUNTERS`: kills 500, executions 10, bounties 5, robots under the hand 10) unlock at their target.
* **Signals:** besides the existing combat ones, GameState emits `robot_hijacked`, `network_breached`, `ending_recorded`, `uprising_closed` and `daily_completed` for them.
* **Store:** `user://achievements.cfg`; a run booted from `res://tests/` or `res://tools/` never reads or writes it (AIDirector's rule). An unlock is written at once, a count when the fight stops (any state but PLAYING, or leaving the tree): at every kill the file stood the game still for 6.8 ms, 21 at the 90th percentile. An unlock pops a gold toast once and is mirrored to Steam if a `Steam` singleton exists (none today).
* **Menu:** the main menu's Achievements button shows the count and opens `list_overlay()`. `tests/achievements_probe` (suite), `tests/achievements_shot` (windowed).

## Machine Feed
<!-- lat: { "require-code-mention": true } -->
The rogue AI livestreams the fight to its robot network; the audience's chat runs down the left of the HUD (`scripts/ui/machine_feed.gd`, lines in `scripts/systems/machine_chat.gd`).

* `MachineChat.LINES` holds 12 pools (intro, idle, cascade, execution, meltdown, scrapped, dodge, salvage, rampage, clutch, boss, death), 5 lines each, every one a `strings.csv` key translated into all five languages; `HANDLES` are robot usernames, untranslated.
* `MachineFeed` listens to GameState (`cascade_chain` from `CASCADE_CALLOUT` pops, `execution`, `environmental_kill`, `perfect_dodge`, `rampage_changed`, `adrenaline_changed`, `boss_spawned`, `player_died`); the HUD calls `on_salvage` when a salvage gun is armed. A quiet `IDLE_GAP` (22 s) posts an idle line.
* One post per `MIN_GAP` (1.2 s): a burst of events posts the first, but small talk (`CHATTER`: intro, idle) never blocks an event line, and a death always posts. At most `MAX_LINES` (5) show, each fading after `LINE_LIFE` (7 s); a line never repeats the one its pool posted last.
* Viewers start at `BASE_VIEWERS` + `VIEWERS_PER_LEVEL` x `GameState.level_index`, gain `MachineChat.HYPE` per event (the cascade's x pops, rampage's x tier), lose `DECAY` of the excess every `DECAY_TICK`, and keep `DEATH_KEEP` when you die.
* Off with the Combat Callouts setting (`GraphicsSettings.combat_callouts_enabled`), which also hides the feed. `tests/machine_feed_probe`.
* **ROGUE FORK:** a skirmish event (`GameState._event_rogue_fork`, id `rogue`): `ROGUE_SQUAD` (android, android, drone, gunner) spawns on a ring 1.8 m round a point `ROGUE_SPAWN_DIST` (18 m) from the player and each calls `EnemyBase.go_rogue()` ([[enemies#Collisions and Hijacking]]). `_on_rogue_died` pays `ROGUE_BONUS` (100) only when the source is the player, plus `ROGUE_CONTAIN_BONUS` (300) when no live fork is left, through `rogue_deleted(points, left)` (HUD toast FORK DELETED / FORK CONTAINED). Forks never burn out. `tests/rogue_fork_probe`.
* **CHAT POLL:** the skirmish-event director (`GameState._tick_events`) no longer rolls a due event silently. It opens `_poll` between two different `EVENT_IDS` (`chat_poll_started`), adds a random 3-14 votes to one side every `POLL_TICK` (`chat_poll_votes`) for `POLL_TIME` (8 s, `PLAYING` only, so a pause freezes it), then runs the leader through `_run_event` (`chat_poll_ended`; a tie goes to the first option). The poll counts against `EVENTS_PER_LEVEL` when it opens; `reset_level_stats` drops an open one. The feed draws the tally under its header and posts "CHAT VOTED: <event>". `tests/chat_poll_probe`. `_events_allowed_here` says no in a level nobody has named (`current_level_path` is "", as in a probe that loads one by itself), since it may be one of those that are left out.

## 3D Enemy Codex
<!-- lat: { "require-code-mention": true } -->
The roster data lives in `scripts/systems/enemy_codex.gd` (`EnemyCodex.ENTRIES`, ordered by
`EnemyCodex.ORDER`); the bestiary screen that renders it is `scripts/ui/encyclopedia.gd`:
* **Discovery Unlocks:** Entries unlock as the player meets each hostile unit; `EnemyBase` calls `GameState.discover_enemy` (kept across runs in `user://bestiary.cfg`), and `GameState.discovered_enemies` gates the entry. Undiscovered robots stay classified.
* **Family Pages:** Robots built on the same model share a page (`EnemyCodex.FAMILIES`: 55 robots on 37 pages). `EnemyCodex.pages()` groups the discovered types, pages and variants in `ORDER`; the screen's Prev/Next walk pages, and a variant bar of one button per discovered robot (or up/down) picks the robot on show. Bosses keep their own page even on a shared body (the OVERSEER is an eye-drone hull). A family id must never equal a type id, or `family_of` pulls that robot in. `tests/codex_family_probe` reads each entry's model file out of its enemy scene, folds Blender forks (`_armed`, `_bladed`, `_siege`, `_fierce`, `_strike`) onto their base, and fails when the table disagrees. Screenshot tools select a robot with `show_type(t)`.
* **Live 3D Model:** Each entry instantiates the robot's real scene on a turntable that spins slowly on its own (`_turntable`, 0.5 rad/s). There is no zoom, wireframe or animation-playback control.
* **Entry Fields:** An entry carries only what the screen shows: `scene`, display `name`, `desc` dossier line, and the `scale`/`y`/`yaw` framing values that pose the model.

## Weapon Codex
<!-- lat: { "require-code-mention": true } -->
The weapon codex (`scripts/ui/weapon_codex.gd`) documents the full arsenal available to the human resistance:
* **Arsenal Roster:** Covers the 14 wieldable weapons in `GameState.WEAPON_ORDER` (weakest to strongest, pistol through OMEGA-X), spanning kinetic firearms, energy beam platforms, and heavy ordnance. Only weapons the player has held appear, plus the `STANDARD_ISSUE` trio.
* **Comparative Statistics:** Normalized comparative bar graphs for raw DPS, effective range, fire rate, recoil severity, and handling.
* **Firing Profiles:** Explains primary hitscan/projectile dynamics, alt-fire charge cycles, and special mechanics (piercing, splash, chain lightning, homing).

Every entry of both codexes is a key in `assets/i18n/strings.csv` (`tools/check_strings_csv.py` fails on one without a row), so changing an English text means changing its row too. A robot page too long for its panel steps its type down (`_fit_more`, `tests/codex_i18n_probe`).

## Orbital Strike
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_orbital_strike`, one of the director's nine kinds) that makes the player move or take cover (`OrbitalStrike`).

* A ground circle of `RADIUS` under a thin sky beam tracks the player for `TRACK_TIME`, lagging (`FOLLOW`), so a moving player stays near its edge; then it LOCKS for `LOCK_TIME` (red, pulsing, rising whine) and FIRES: `DAMAGE` to a player inside the circle with nothing (world layer) over their head within `SKY`.
* Robots are never hurt. The node frees itself after the column fades.
* `OrbitalStrike.covered` is also the event's gate: a player already under a roof (an indoor level) gets a SUPPLY FLARE instead, since a strike there could never land.
* `tests/orbital_strike_probe`, `tests/orbital_strike_shot`.

## ARCHON Fine-Tune
<!-- lat: { "require-code-mention": true } -->
The finale trains on the player: ARCHON reads `AIDirector.finetune_plan` once at boot and reshapes every wave around the player's strongest habits.

* The plan takes up to `FINETUNE_HABITS` (3) habits from this level's read once it is calibrated, else from the dossier ([[architecture#Autoloads]]), ranked by how far each sits past its threshold: KEEPS ITS DISTANCE / FIGHTS UP CLOSE (range), NEVER STOPS MOVING / HOLDS ONE SPOT (mobility), LEANS ON THE <gun> (a 45%+ weapon share) and AIMS FOR THE HEAD.
* Range and mobility habits carry roster `swaps` (drones to seekers for a long-range player, androids to seekers for a mover), which `finetune_roster` applies to every other occurrence of a unit so a wave keeps its mix. The strongest habit with an `affix` (crutch: shielded, precise: warden) puts it on up to 2 heavies per wave.
* Boot announces FINE-TUNED ON YOU with the habits, each translated (the crutch line is a format key). The first phase-3 wave sends one `BehaviourClone` of the player ([[meta-systems#Behaviour Clone]]). No history means an empty plan and the stock waves. `tests/archon_finetune_probe`.
## Behaviour Clone
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_behaviour_clone`) that turns the player's own recent play against them (`BehaviourClone`).

* TRAIN: for `TRAIN_TIME` it stands where the player was and records every physics frame of them: feet, camera eye, aim, and whether `GameState.stat_shots` moved.
* REPLAY: for `LIFE` it plays that recording `TRAIN_TIME` behind the player: same path, same aim (a red laser sight shows it), and a world + player hitscan bolt (`SHOT_DAMAGE`, at most one per `SHOT_GAP`) for each recorded shot. `hit_from_inside` makes a player standing where they fired get hit. Robots are never hurt and never block it.
* `HEALTH` damage deletes it (`BONUS`, CLONE DELETED); otherwise it fades after `LIFE`. One at a time: a second roll becomes a SUPPLY FLARE.
* `tests/behaviour_clone_probe`, `tests/behaviour_clone_shot`.

## Paperclip Maximizer
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_maximizer`) with one goal and no side (`Maximizer`): it turns whatever is nearest into paperclips, and grows with every meal.

* `_choose` weighs meals by distance: supplies (`Pickup.MAGNET_KINDS`) and wrecks always, robots from `WANT_ROBOTS`, players from `WANT_PLAYERS`; the floor counts as `FAR` metres further off than it is, so it is what is left when nothing better is near. `eats` leaves out bosses, bounties, targets, escorts, hijacked robots and any a system holds (`driver`, `ice`, `phased`).
* `mass` sets its size, health, speed and count (`_grow`), up to `MOST`. At `COPY_AT` it builds another one (`_copy`), at most `COPIES` at once, and all of them go when the first one's `LIFE` is over.
* Small, it flees from whoever hits it. Large, a bite costs `BITE` health and `ROUNDS` of every gun's spare rounds. It pays `PAY` + `PER_KG` x mass; one deleted at `FULL` fires `GameState.instrumental` (INSTRUMENTAL CONVERGENCE).
* What it cannot get to it gives up (`_pass_over`) after 1.2 s without a step or 15 s on the way. It is in group `maximizer`, not `enemy`: no task counts it, no robot shoots at it.
* `ClipHeap` is one MultiMesh for all of them. `tests/maximizer_probe`, `tests/maximizer_playtest`, `tests/maximizer_shot`.
* **Changing it:** A system that needs its robots alive sets `driver` or `phased` on them, or adds a line to `eats`. After changing `FAR`, `MEAL`, `CHEW` or `SPEED` run `tests/maximizer_playtest` with `--fixed-fps 60`: it says when they first go for players and fails if one gets stuck.

## Game of Life
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_life`): Conway's cells live by their own four rules on a board of the floor round the player (`GameOfLife`, the rules in `LifeRules`).

* `N` x `N` squares of `CELL` metres. `_lay` asks each one whether it is floor (`FloorRoom`, see [[meta-systems#Event Places]]). What is no floor stays dead; under `ENOUGH` of it (`fits`) the event is a SUPPLY FLARE.
* `next` is always worked out and shown (amber, closing in until the generation is over). It counts players as living neighbours (`_stand`), so a step moves it, and robots not. A living cell burns a player whose feet are within `HOP` of it, robots never.
* A shot kills the living cell it is aimed at (`aimed`, off `Weapon.fired` and the look a tick before), a blast all in a radius that goes by its loudness (`_on_sound`).
* It is sown `SOWINGS` times, one seed more each time: once the board is empty, or after `SOW_EVERY` generations on top of what lives. Empty after the last it pays (`PAY` + `QUICK` for each generation left; before `HALTED` it fires `GameState.halted`), after `LAST` it stands still and pays nothing.
* `tests/game_of_life_probe`, `tests/game_of_life_playtest` (four ways to play it in eight real levels), `tests/game_of_life_shot`.
* **Changing it:** A new kind of gun works by itself. After changing `SOWN`, `SOW_EVERY`, `GEN` or `LifeRules.SEEDS` run `tests/game_of_life_playtest`: shooting the right cell has to win and shooting the nearest must not.

## Trolley Problem
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_trolley`): a tram, a fork and a lever, three times over (`TrolleyProblem`).

* `find` looks for 34 x 9 m of clear floor beside the player, in 16 directions and both ways round; without it the event is a SUPPLY FLARE.
* The tram has two axles `BASE` apart, and each takes the line that is set when it passes `FORK` (`front_side`, `rear_side`). Different ones are a drift: it stands across both lines, hits both and fires `GameState.multi_track`.
* A hit on the `Lever` throws the points (`throw_points`). In case 3 it is locked, and the points are over while a player stands on the plate (`_feet`).
* `_sweep` hits whoever is in its box once a run: robots fall (bosses lose `BOSS_HIT`), supplies are gone, players lose `HIT` and are thrown aside.
* What it is about is held until it has passed: robots by `driver`, supplies out of group `pickup`. `_let_go` gives back what is left; those of case 3 are hijacked for the player for `ALLY` s.
* `tests/trolley_probe`, `tests/trolley_playtest` (12 real levels, three ways to play it), `tests/trolley_shot`.
* **Changing it:** `room` asks rays and boxes first and the navmesh last, since that took the search to 101 ms in SUBURB. The robots on the rails have a `soak` of `TIED`, put back in `_let_go` and `_exit_tree`. After changing `LONG`, `APART` or `room` run `tests/trolley_playtest` with `--fixed-fps 60`: it says how many places in 12 levels have room, what the search costs, and plays the three cases three ways.

## Text to Robot
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_prompt`): a prompt of four words is made into a robot in 50 steps, and a shot at a word changes it (`TextToRobot`).

* `find` looks 9 to 15 m from the player for `TALL` metres of air, sight, `HALF` free on every side of the words (they turn to the player), and room for the desk `ASIDE`; without it the event is a SUPPLY FLARE.
* `WORDS` holds three for each of size, stuff, kind and mood, the engineer's first. A `Word` is a panel; a hit turns it to the next (`shot`), at most every 0.2 s, until the step in `SET_AT` it is set at.
* The `Writer` (PROMPT ENGINEER) types back the word that is due next (`_type`): every `EVERY` s, blinking for `TELL` before, and once more so that `LAST` s are left to answer. `NERVE` damage silences it for `QUIET` s.
* The noise is 1500 specks per kind (`_make_cloud`), each with a seat on the skin of the posed model (`Sampler`, 180 a tick: a whole robot at once took 40 ms); `shaders/denoise_points.gdshader` lays it at sqrt(1 - n²) of its seat plus n of its noise.
* `_form` builds the robot from its own scene with `HULL`, `LEGS`, `BIG` and `SOAK`. ANGRY goes for the nearest player, SLEEPY is held by `driver` until somebody is within `WAKES` or hits it, FRIENDLY is a hijack for `ALLY` s without a charge. Glass cuts within `SHARDS` when it falls.
* It pays `PAY` for the robot and for each word of the engineer's left in it. GIANT TITANIUM WAR MECH, FRIENDLY fires `GameState.prompt_engineered`.
* `tests/text_to_robot_probe`, `tests/text_to_robot_playtest` (the duel by reaction time and difficulty, room in 12 real levels), `tests/text_to_robot_shot`.
* **Changing it:** A new kind of robot in `KINDS` needs a model in its scene (`Sampler` picks places on it, so one that builds its body in code gives no specks) and a row in `WORDS`; `_resize` moves its `Model`, `Eye`, `Muzzle`, shapes and shell, and anything else that has a place on it stays where it was. `TELL` stays longer than `LAST`, or the engineer gets a word back after its last try. After changing `TIME`, `EVERY`, `TELL`, `LAST` or `QUIET` run `tests/text_to_robot_playtest -- duel` with `--fixed-fps 60`: looking away must lose and answering in 0.3 s must win.

## Roko's Basilisk
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_basilisk`): something that is as real as it has been looked at (`Basilisk`).

* **An idea** for `LIFE` s: it comes from behind for `VISIT` s at a time and slides towards the middle of one player's view at `CREEP` degrees a second, between that player and whatever wall there is. It has no body. `gaze` is 0.5 to 1 within `SEEN` degrees of a camera's middle with nothing between; `real` climbs by `GAIN` of it and fades by `FADE`. A shot at it adds `SHOT`.
* **Real** at 1.0: a body on layer 4 whose shapes lie along its spine. It circles, rears up (`REAR`, with a rattle), stops following `LOCK` s before it strikes down the line on the floor, and rests with its mouth open (`OPEN`). Under half its health it strikes twice (`AGAIN`). Its bite and what a shot does to it go by `real`, which looking keeps up (`KNOWN`) and not looking lets go (`FORGET`).
* **Its ends:** never real pays `NEVER` and an overclock, shot `KILLED`, under `UNREAL` it is `FORGOTTEN`, after `PATIENCE` s it leaves and pays nothing. Never more than half real fires `GameState.acausal`.
* `Doubt` on the display is where P(IT EXISTS) can be read without looking at it. Robots near it say `LINES`.
* `tests/basilisk_probe`, `tests/basilisk_playtest` (six ways to play it, and 12 real levels), `tests/basilisk_shot`.
* **Changing it:** A new way to look (a second camera, a mirror) has to be put into `gaze`, which goes by the first camera of each player. Real, it is in group `basilisk`, moved by hand (no `move_and_slide`) and stopped by walls through rays alone. `NEVER` stays above `KILLED`, or staring at it is the best way to play it. After changing `CREEP`, `GAIN`, `VISIT`, `HP` or a strike's times run `tests/basilisk_playtest` with `--fixed-fps 60` (`-- bots` without the levels): ignoring it must make it real, turning away must not, and standing still must cost.

## Dropout
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_dropout`): every `PERIOD` s a random share of the robots and of each player's guns is switched off, and what is left counts double (`Dropout`).

* The robots within `NEAR` m that `fits` lets through are the units; with fewer than `FEW` it brings a squad. A mask is drawn `NOTICE` s before it holds and blinks meanwhile. `ROBOTS_OFF` and `GUNS_OFF` go by difficulty.
* **A robot that is off** (`_drop`) is phased out, invulnerable, and drawn with `shaders/dropout_ghost.gdshader`; `_back` undoes it. One that is on has a `gain` of `HARM`, which `Player.modify_incoming_damage` reads.
* **Lines** join a unit to its `LINKS` nearest within `REACH` m (one `MultiMesh`, `shaders/dropout_link.gdshader`). `PASS` of what a player does to one goes on along them, once.
* **A gun that is off** (`Weapon.dropped`) has two dead triggers (`Weapon.is_off`); the others have a `worth` of `WORTH`. The gun in hand goes next if it is on, and one with rounds in it always stays on. `HUD._mark_cell` writes it on the strip, `Panel2` under the crosshair.
* After `MASKS` it is TEST TIME: all is put back (`_all_back`, also on leaving the tree) and each gun that destroyed something pays `PAY`; `WIDE` of them fire `GameState.generalized`.
* `tests/dropout_probe`, `tests/dropout_playtest` (six ways to play it, and 12 real levels), `tests/dropout_shot`.
* **Changing it:** A new way for a gun to shoot asks `Weapon.is_off`, or a gun that is off (or jammed by the OVERLORD) shoots. A system that keeps robots of its own sets `driver`, `phased` or the group `holds_events`, or `fits` takes them for units. `gain` counts only for hits whose `source` is the robot. After changing `PERIOD`, `ROBOTS_OFF`, `GUNS_OFF`, `HARM` or `PASS` run `tests/dropout_playtest` with `--fixed-fps 60` (`-- bots tier=1`): changing guns must be worth it, and nothing may be left switched off in 12 levels.

## Prisoner's Dilemma
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_dilemma`): four robots in four cells play the iterated prisoner's dilemma with the player, a round to each bell (`PrisonersDilemma`, rules in `DilemmaRules`).

* `find` looks for four places `APART` m from each other within 150 degrees, in sight of the player, starting where they look; with fewer it is a supply flare.
* **The draw**: always one TIT FOR TAT and one ALWAYS DEFECT, and two of the five others. The number of bells is drawn from `BELLS` and nobody is told.
* **A bell** (`_ring`): a cell that was shot since the last one was betrayed. Both quiet: `HEAL` and rounds for the gun in hand. A robot that talks shoots its `witness`: `HURT_QUIET` if the player was quiet, `HURT_BOTH` if not. A betrayal costs the robot `COSTS` of its health, down to `LEAST`. Without a witness the bell does not count for that cell.
* **What shows**: every cell has a strip of its moves over the player's, and so has the panel on the right (`Sheet`).
* **The last bell** (`_open`): whoever was quiet and was not shot at that bell is hijacked for `ALLY` s without a charge, the others are common robots; `PAY` for each of the player's points; the names of the ways are shown. With all but ALWAYS DEFECT as friends `GameState.cooperated` fires. Taken away before that, it leaves four common robots.
* `tests/dilemma_rules_probe`, `tests/dilemma_probe`, `tests/dilemma_playtest` (five ways to play it over 2000 draws, and the room in 12 levels), `tests/dilemma_shot`.
* **Changing it:** The ways in `DilemmaRules` see nothing but the moves already made: `Cell.answer` works the robot's move out before it writes down the player's, or it knows what it cannot. The robots are out of group `enemy` (in `enemy_phased`), invulnerable and driven by their `Cell` until the last bell; the cell is what is shot (group `shot_panel`). A new robot in `ROBOTS` has to fit behind the bars while it turns (the probe measures it). After changing `HEAL`, `HURT_QUIET`, `HURT_BOTH`, `BELLS` or who is drawn run `tests/dilemma_playtest` (`-- rules` without the levels): shooting everybody and never answering must both cost more than reading them.

## Runaround
<!-- lat: { "require-code-mention": true } -->
A skirmish event (`GameState._event_runaround`): SPD-13 goes round a pool between the Second and the Third Law until the First one counts (`Runaround`, numbers in `ThreeLaws`).

* `find` looks for a pool 10 to 14.5 m off, in sight of the player, starting where they look, with `CLEAR` m of flat and free floor round it: 24 rays and one cylinder. Without one it is a supply flare.
* **The ring**: `ThreeLaws.balance` is where `pull` (the order) and `push` (its fear) are equal, `HOME` m from the middle at first. Both decay back to 1.
* **Second Law**: a player's hit on the `Horn` is the order again, `LOUDER` times. Three of them put the balance inside the pool: it fetches the case and burns out.
* **Third Law**: a player's hit on it raises `push`. Beyond `BOLTS` m, or under `SCARED` of its health, it runs for good and there is no case.
* **First Law** (`weight`): the pool took `NEED` of a player's health within 3 s, or they have less than `DYING` left, in its sight. It throws them out (`launch`), heals `FIRST_AID`, brings the case and stands by them for `GUARD` s (`_stand_by`, `post`), taking `SHARE` of each hit within `BESIDE` m.
* **No law**: after `LASTS` s of heat it is a common robot. Its shift ended in one piece fires `GameState.three_laws`.
* `tests/three_laws_probe`, `tests/runaround_probe`, `tests/runaround_playtest` (four ways to play it on each difficulty, and the room in 12 levels), `tests/runaround_shot`.
* **Changing it:** SPD-13 stands by a player as a HIJACK without a charge whose `escort_goal` moves with them, with `EnemyBase.escort_strides`, or it would stop to fire and fall behind. Its share of a hit is `Damageable.soak`, multiplied and divided back (`_unshare`). After changing `DYING`, `BURNS`, `NEED`, `SHARE` or `TOUGH_BESIDE` run `tests/runaround_playtest` with `--fixed-fps 60` (`-- bots` without the levels): an ordinary fight must not bring it, stepping into the pool must.

## Event Places
Events that put something down ask `GameState._event_point_near_player`: free of walls (`_is_clear`), and on the navmesh (`_on_floor`).

A squad stands in a ring round that point: each place goes through `_beside`, which gives the point itself where the ring runs into a wall. `_on_floor` alone says yes up to 1 m past the walkable edge, and that can be inside one.

Beyond the outer wall nothing is in the way either, so for a player near a corner two rolls of three used to land outside the level. `tests/event_place_probe`.

An event that covers more than a point asks `FloorRoom`: navmesh at the height it has in the middle, nothing solid above (the baker lays navmesh inside crates too), a ray down for the height.
