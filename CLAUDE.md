# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

AI Uprising — a 3D FPS in **Godot 4.8+ (Forward+, GDScript, Standard build — not .NET)**. Nearly everything (level geometry, enemies, weapons, FX, audio, cutscenes) is generated in code or from compact data, so the repo is almost all text and validates headlessly. 4.8 is a hard floor: the ribbons behind rounds, blades and drones extend `Trail3D` (4.8-only) and those scripts fail to parse on 4.7.

## Commands

Set `GODOT_BIN` (or pass paths explicitly) to a Godot 4.8 console binary. On the primary dev machine it lives at `C:\Users\isber\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe`.

```sh
godot --path .                                  # run the game (main menu)
godot --path . --editor-flag --level <id>       # see GameState._handle_cli_boot for CLI boot options (--editor, --level)
godot --headless --path . --import              # (re)import assets — run once before headless work on a fresh clone

# Full headless probe suite (Windows: tools/run_tests.ps1). Both runners read the one list in
# tools/probes.txt; tools/check_suite_manifest.py (CI) fails if it and tests/README.md disagree
tools/run_tests.sh

# Ramp walk: the real player climbs every ramp of every level (CI job ramp-walk; ~4 min, needs
# --fixed-fps 60 so it is not in the suite). Run it after touching ramps, stairs, towers or decks
godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/ramp_walk_triage.tscn   # -- levels=01,gpt

# Single probe — every logic probe prints "RESULT PASS" / "RESULT FAIL". Run by hand it uses the real
# user:// folder (save, records, settings); the suite runners give the probes a throwaway one. Never run
# two probes at once on the real one: point APPDATA (Windows) / XDG_DATA_HOME (Linux) at a temp folder
godot --headless --path . --audio-driver Dummy res://tests/<name>_probe.tscn

# Licence audit of CREDITS.md (CI). --commercial also fails on anything a paid build may not carry
python tools/check_licences.py      # run with --commercial before any build that is sold (#406)

# Release build (Windows + Linux single-file binaries into build/)
pwsh tools/build_release.ps1        # needs 4.8 export templates; -InstallTemplates downloads them

# Publish / update on itch.io (rebuilds fresh, runs the loading-screen race check, then butler-pushes
# both channels; live immediately). A failed race check aborts before anything is pushed.
./release itch                      # or: pwsh tools/release.ps1 itch  (-SkipBuild re-pushes build/ without rebuilding,
                                    #   -SkipRaceCheck skips the ~5 min gate, -Godot <exe> picks the binary for both)
                                    # one-time: C:\Users\isber\butler\butler.exe login   |   page: gotrex/ai-uprising

# Loading-screen hang check (windowed; exports a pack, cold-starts level 1 10x through the menu).
# ./release itch runs it automatically; run it by hand after touching the threaded load paths.
pwsh tools/load_race_check.ps1

# Playtest telemetry: a windowed source run records user://telemetry/<datetime>.jsonl (headless/
# release only with --telemetry); summarise the newest session per level (deaths, damage sources,
# guns, stuck spots). The bot playtests take it too: ... uprising_playtest.tscn -- seed=7 --telemetry
python tools/telemetry_report.py            # or <file.jsonl>, or --all

# Perf measurement (windowed — render stats need a real window)
godot --path . tools/perf_measure.tscn      # fps/draws/prims per level at HIGH tier
godot --path . tools/perf_isolate.tscn      # splits render cost vs script cost
# How much of each robot's picture a shot meets, and boxes for the rest (HitShell.BOXES); windowed
godot --path . tools/hitbox_coverage.tscn -- only=sentinel fit=1 out=<dir>
godot --path . tools/perf_tiers.tscn -- levels=neon tiers=2 burn=30   # GPU ms per tier; ONE config per process, median of repeats (docs/PERF_NOTES.md)
# Before/after recording of a change for an interactive changelog (windowed, needs ffmpeg; the
# changelog-clip skill): films tools/changelog_clip.tscn on <ref> under Movie Maker, frame-locked
tools/changelog_record.sh <ref> build/changelog/<slug>/clips/after_shotgun.mp4 gun=shotgun enemy=drone
# Headless editor profiler: runs a scene under --remote-debug and prints per-tick physics
# percentiles, the physics server's step breakdown and the top script functions (native calls included)
godot --headless --path . --script res://tools/remote_profile.gd -- scene=res://tests/enemy_cost_probe.tscn warmup=1 capture=30 "args=types=android"
```

## Verification philosophy

**Build it, prove it headlessly.** Every feature ships with a probe in `tests/` (a `.gd` + `.tscn` pair) that asserts behavior and prints `RESULT PASS`; the suite runners also fail a probe that logged any `SCRIPT ERROR` (a runtime error silently skips the rest of its coroutine). Logic probes run headless; screenshot/`save_png` probes (`*_shot`, `*_screenshot`, `boot_probe`, `dismember_probe`, …) need a window and are excluded from `run_tests.sh`. Add new logic probes to `tools/probes.txt` (the single list both runners read) and mark them `suite` in `tests/README.md`; `tools/check_suite_manifest.py` fails CI if the two disagree, or if the per-mode counts in the sentence above that table no longer match the rows.

Probe-writing rules learned the hard way:
- Spawn a floor (`StaticBody3D`, collision layer 1) or every CharacterBody falls forever and position/range assertions lie.
- Sample with **short timer loops** (0.25–0.3 s); one long `SceneTreeTimer` await stalls autoload `_process` ticking headless.
- `get_tree().change_scene_*` frees the probe scene itself — run watchers from a node parented directly under root.
- A sweep over levels takes its ids from `tests/level_ids.gd` (the scenes on disk), never a hand-kept list, and frees each level with `LevelIds.unload(lvl)`, not `lvl.queue_free()` (the manifest check fails on that): spawned robots are parented to the current scene, so they outlive the level node and act on the next one.

## Architecture

**Autoloads** (`scripts/autoload/`) own all cross-cutting state:
- `GameState` — the hub: game-state machine (PLAYING/PAUSED/…), campaign list (`CAMPAIGN`), score/combo/rampage/ultimate, bounty + skirmish-event directors, nemesis record, ROBOT OS patch notes, save/checkpoints (`user://savegame.cfg`), level task checklist, per-level difficulty scaling, `hit_stop`/`boss_killcam` time dilation. HUD listens to its many signals — features announce via signal + `hud.gd` toast, not direct UI calls.
- `AIDirector` — profiles how the player fights (mobility, range, accuracy, weapon focus); drives Elite counter-affixes, overlord taunts, and the between-level patch notes.
- `AudioBus` / `SoundSynth` — every sound is synthesized; a real file at `assets/audio/samples/<sound_id>.{ogg,wav,mp3}` transparently overrides that id. 14 ids ship recorded takes made by `tools/import_samples.py` (`assets/audio/samples/README.md`), so changing the synth of one of those changes nothing you hear until its takes are made again.
- `GraphicsSettings` — 4 quality tiers (LOW/MEDIUM/HIGH/ULTRA). Tier gates live in three places: `_apply_viewport`/`_apply_ss_effect_quality` (global), `apply_to_environment` (per-level env), and `level_builder.gd` (shadowed-light budget `[0,2,6,99]`, area lights, decor density).

**Levels are data, not scenes.** `scripts/levels/level_defs.gd` holds one dictionary per level (floor size, walls, lights, hazards, enemy roster, mission arc); `level_builder.gd` constructs geometry/nav/lighting at load. All authored coordinates are multiplied by `WORLD_SCALE` (1.4) in `get_def` — never mix scaled and unscaled coordinates. `level_01.tscn` is the one hand-authored exception. Custom editor levels are `.lvl` data files loaded through `level_custom.tscn`.

**A level at two times.** `TimeSlip` (def key `time_slip`, level `restore`) hides and freezes the time the player is not in. A robot in the other time is in group `enemy_phased`, not `enemy`: code that asks whether any robot is left alive counts both. A new builder pass that dresses the ruin goes through `_now_only`, or it shows at 03:13 too (`tests/time_slip_probe`).

**A level on a desk.** `DeskSet` (def key `desk`, level `airgap`) builds the whole stage in code instead of the def's walls. A new builder pass that dresses floors or walls goes through `_dress`, or it litters the desk (`tests/airgap_level_probe`, `tests/airgap_shot`).

**A level lived again.** `EpochLoop` (level `school`, stage built by `SchoolHall`, def key `school`) starts a room over when the bell rings and plays the player's `LifeTape` back through a `Pupil`. The tape holds where the player stood, where they looked, every `Weapon.fired` and every `threw`: a new way for the player to hurt something has to end up on it, or a pupil does not do it. What a room must put back goes into its `Room.reset`, and its robots come from the def's `school` entry, not from `enemies`, so every epoch gets the same ones. In a lesson the players' `Damageable.floor_health` is 1: code that acts on low health has to leave them alone (`tests/epoch_loop_probe`, `tests/school_level_probe`).

**Robots in pairs.** `Entangled` (def key `entangled`, level `gemini`) joins two robots: whichever falls is rebuilt by the other until both are down inside one window. `TwinDebate` (task type `debate`) is such a pair as a boss that swings the beam between them. A system that wants a robot's legs for a while sets `EnemyBase.driver` to itself and moves it in `drive(robot, delta)`; a boss stage inside an ordinary level joins the group `holds_events`, or a skirmish event walks in on it (`tests/entangled_probe`, `tests/twin_debate_probe`).

**A target that keeps a save.** `SaveState` (every `assassinate` task, key `saves`) holds its target at 1 HP with `floor_health` while a save of it stands, and puts it back there: code that kills a robot in group `hvt` in one go, a probe above all, does it twice or shoots `save` first. It is its target's `driver` while it saves. Not to be confused with the robot ROLLBACK, which restores others (`tests/save_state_probe`; `tests/save_state_shot` films it in all six levels).

**Chess with a clock.** `DeepBlue` (level `museum`, stage built by `MuseumHall`, def key `museum`) plays by `ChessRules` and moves when its clock runs out. A player hurts a `ChessPiece` only from a square their form attacks it from: `may_take` looks the hit's `source` up among the players, so a new way to do damage that names something else as its source (a drone, a pool) does nothing there. The pieces are no robots and in no group a robot is in. What a game costs is measured by `tests/deep_blue_playtest` with `--fixed-fps 60` (`-- blind` ignores the board); run it after changing `PERIOD`, `NOTICE`, `BITE` or `HEALTH` (`tests/deep_blue_probe`, `tests/museum_level_probe`).

**A paddle that learns.** `Breakout` (the second hall of level `museum`) is a ball that shots push and a paddle moved by `PaddleMind`, a table that learns by replaying the last balls. It learns only what `_steer` writes into `_flight`, so something new that moves the ball changes what it can know: `tests/paddle_mind_probe` measures how fast it learns and that it is lost on what it has not seen, `tests/breakout_playtest` with `--fixed-fps 60` plays a game (`-- style=plain` only shoots straight). Run both after changing `REACH`, `DULL`, `BASE`, `HOT` or the speeds.

**A wind that freezes.** `ColdFront` (def key `cold_front`, level `frostbreak`) crosses the floor and turns what stands in the open to ice; shelter is one ray upwind, so new geometry there changes who is safe (`tests/cold_front_probe` measures the way to the nearest lee). A frozen robot (`IceShell`, `EnemyBase.ice`) has its processing switched off: a system that pokes a robot from outside asks `ice` first, or its effect lands when the robot thaws, as a shove's throw did.

**A level on the beat.** `Groove` (def key `groove`, level `neon`) counts the song in beats, and `EnemyBase`'s cooldown ends on one (`cue`). It opens the cooldown `wind_up()` ahead, so that the shot lands on the beat: a subclass that shoots without the base's telegraph, or charges on top of it, overrides `wind_up` (`tests/groove_probe` times 14 types; add a case). Guns ask it through `GameState.beat_worth`, untyped: `Weapon` naming the class loads `EnemyBase` inside its own load and breaks the pickups' preloads.

**A machine under the sand.** `DeepLearner` (def key `deep_learner`, level `desert`) goes where it hears feet: players' steps and blasts come through `AudioBus.sounded`, robots' it asks for. It comes up only where `open_at` finds bare floor, so new geometry there takes ground away from it and gives it to the player. It is no `EnemyBase` and in no group: a system that counts or targets robots does not see it (`tests/deep_learner_probe`; `-- laps=6` with `--fixed-fps 60` measures how often a runner is bitten).

**A line that builds robots.** `AssemblyLine` (def key `assembly_line`, level `assembly`) hangs real war-bots on a rail and fits their legs, guns and face on the way; what is shot off is in `EnemyWarbot.lacks`, and the war-bot's moves ask `legs()` and `guns()`. A new move of the war-bot's has to ask too, or a robot without legs dashes (`tests/assembly_line_probe`).

**Two awake out of eight.** `ExpertRouter` (def key `experts`, level `mistral`) keeps eight robots in `IceShell`s and thaws the two that fit the gun in the player's hand (`reach_of`: short if `range_falloff` and `opt_max` under 30 m, so a gun's data decides who comes out). Robots still in their tanks are in group `enemy_phased` and invulnerable. It closes the core behind it through `ObjectiveCore.warden` (`tests/expert_router_probe`).

**One memory for all.** `ContextWindow` (def key `context_window`, level `uplink`) is six lines, and they are all the robots there tell each other: `EnemyBase._alert_allies` does nothing in that level and `_heard` reaches 5 m while no line is about a player. A new way for a robot to learn where the player is has to write a line, or it knows what the window does not. A robot that knows nothing has a `soak` of 2.5 until it is hit. Anything that ought to disturb the robots' thinking there is a `write`, and pushes the oldest line out (`tests/context_window_probe` has a case per robot type of the level; add one).

**Houses that read.** `PaperRound` (def key `paper_round`, levels `suburb` and `suburb_boss`) puts a `SmartHome` before every solid house of the def's `buildings`, looking the way `LevelBuilder.house_front` says, so a new house there is part of it by itself: its porch needs a clear throw from the street and its lawn 6 m of open ground. Papers are a kind it appends to the player's `grenade_kinds`; code that goes through the rack asks its size and does not name four. A level that turns a robot without the player's doing calls `hijack(..., false)`, or it counts as a HIJACK charge (`tests/paper_round_probe` throws at every porch).

**A small one that learns from the big one.** `Distillation` (def key `distill`, level `suburb_boss`) is DAVID, who takes whatever GOLIATH does at a player and misses with as a lesson. He hears of it from `EnemyColossus.move_began(kind, seconds)`, so a new move of GOLIATH's emits that, gets a row in `NEED`, `NEED_EASY`, `ANSWER`, `WORDS` and `KNOWN`, a case in `coming`, and lines in `strings.csv`; `seconds` is how long it can still hit. GOLIATH's `soak` is the level's (`tough`), and `_hurt_it` lifts it for what DAVID does. He is in no group and nobody's target (`tests/distill_probe`). `tests/goliath_playtest` with `--fixed-fps 60` plays the fight: `-- blunt` only shoots, `-- alone` has no DAVID.

**In a robot's way.** The navmesh is baked from what hangs under `LevelBuilder._nav_region`. A system that builds something solid of its own puts the body in group `nav_solid` in its `_ready`, and `_carve_solids` cuts its footprint out before the bake; otherwise robots walk into it (`tests/nav_solids_probe` looks at every level, with a list of what may be left out and why). A robot ticks off a corner of its path in three dimensions, from its origin, within 0.6 m: `EnemyBase._move_toward` corrects the height once the robot stands on it, and a `_move_toward` of a subclass that flies takes its heading from `_fly_dir`, which goes round what it bumps into (`tests/corner_walk_probe` sends every type round a wall).

**A map that is the territory.** `WorldModel` (def key `world_model`, level `overseer`) stands the level's static colliders on a table and gives each robot a `Piece`; what hits a piece goes on to the robot with the gun and the shooter it came from, so a new kind of hit has to reach `Damageable.apply_damage` on the piece with its `hit_weapon` set. A grenade thrown on the board is made again from its own scene with a larger reach: a new kind needs its radius among those `_fall` sets, or it lands 22 times as large and does what a small one does. `GiantPointer` lets go when `base_owns_tick()` says that the OVERSEER is not itself. A body on layer 4 that is no robot goes in group `shot_panel`, or the player is pushed away from it (`tests/world_model_probe`).

**A sea with a temperature.** `Temperature` (def key `temperature`, level `lava_world`) sets the level's lava beds into plates in the cold (`LavaHazard.heat`, `over`, `crusted`) and changes how every robot shoots: `cue` holds its cooldown for the common volley, as `Groove`'s does, and `spread` scales its aim. So the rule for `wind_up` counts here too. A robot that makes something up is a HIJACK without a charge, given back after 3.6 s. New geometry over that sea keeps its underside above 1.05 m, or a plate comes up through it (`tests/temperature_probe`).

**A rule that is lent.** `Transfer` plays a cleared level by another's rule, picked on the campaign map (`GameState.transfer`, `transfer_rule(level)`). `RuleBook` says which level takes which and must not name a class that loads `EnemyBase`: the map reads it. `Transfer.make` is the one place that starts such a system outside its own level, for `ArchonMemory` too, and each has a `dismiss()`. A level whose walls, sky, lava or music change may no longer fit what `TAKES` lends it: `tests/transfer_probe -- levels=<id>` measures it (a lee in reach of every corner, the song's tempo). Such a run is outside the campaign, as a Daily Op is: code that saves, ranks or moves on asks `GameState.is_transfer()` beside `is_daily_op()`.

**A picture that is edited.** `Watermark` (def key `watermark`, level `water_world`) takes robots out of the picture (`VisualInstance3D.layers` 0 on everything they draw) and puts false ones in (`Forgery`, group `generated`, in no group a robot is in). `WaterMirror` draws every real robot once more, upside down, where `water.gdshader` has written 5 into the stencil: it is no node, so nothing that walks a robot's meshes meets it. A display that shows where robots are asks `Watermark.now.hides(e)`, as the radar does, or it gives them away. A visual that a robot swaps by `layers` would be lost when it is painted back (`tests/watermark_probe`; `tests/watermark_shot -- only=agree` measures that the reflection stands where a mirror would put it).

**Cars that believe the signs.** `ConvoyRide` (level `convoy`, tasks of type `ride`) owns Route 7: the hauler, six gantries of `RoadSign`s, a `TollGate` and the `RoboCar`s of `TRAFFIC`, which it ticks from the front of a lane to its back. A body that syncs to physics still reads its old `global_position` in the tick that moves it: so a car keeps its place in `at` and the hauler its speed in `_spd` (worked out from its place it was 0, and no car ever caught up). Nor does it take a jump (the probes' `_put` switches the sync off for one). What the cars read comes from `RoadSign.CLASSES`: a new sign is a row there, a picture in `RoadArt`, and a case in `RoboCar.obey`. A taxi's fare has the car for its `driver` until it stands on the deck. New geometry over the lanes keeps clear of the roundabout, 5 m round x 4.6 on either side at each gantry (`tests/route7_probe`, `tests/route7_toll_probe`). `tests/convoy_playtest` with `--fixed-fps 60` plays the whole ride; run it a few times after changing `TRAFFIC`, `WAVES` or a hold, with and without `-- signs`.

**A world that forgets.** `ForgetfulWorld` (def key `forgetful`, level `guardrails`, tasks of type `prompt`) is 11 x 15 cells that `ForgetfulField` makes anew when they have been out of every player's view for 0.4 s: the style from what was stared at (within 41 degrees of the crosshair), the quality from the steps to the nearest real or held cell of that style. It works the view out from `player.camera` with its own maths, so a new way to look (a second camera, a mirror) has to be put into `look`. Cells somebody stands on and cells with a pickup are left alone; anything else put on the field is buried or left hanging. Its floor is in nobody's navmesh: robots there have to fly. The goals in the def come from odds that `tests/forgetful_world_probe` measures with the real camera; measure again after changing `KEEP`, the size of a cell or the field of view. `tests/forgetful_playtest` with `--fixed-fps 60` plays the level.

**Ants that follow feet.** `AntColony` (def key `colony`, level `hivemind`, tasks of type `colony`) has its robots' legs (`driver`) and puts them on the player's `AntTrail` by hand, so a pull or a push from outside does nothing to one unless it takes the tick (EMP, hijack, throw). It uses its robots again through `phase_out` and `phase_in`: what a system hangs on an ant is still there the next time it comes out. They are printed again when shot, so that level has no `kill_all`, and nothing that waits for the last robot to fall belongs there. New geometry near a nest takes the room for a ring (`tests/ant_colony_probe` counts it). `tests/jamming_playtest` with `--fixed-fps 60` plays the level.

**Weights on the floor.** `ModelMerge` (def key `model_merge`, level `crucible`) lays down what a fallen robot was (hull, gun or legs) for whoever gets there first. It has the legs of the robots that come for them (`driver`), and gives them what they took through `Damageable.soak`, `EnemyBase.pace` and `_attack_timer`; the player's share is `GameState.merged`, read by `damage_mult` and `move_speed_mult`. A new kind of robot in that level whose weights are not a GUN needs its place in `GIFTS`. `HitShell.grow` may be called again on the same robot (`tests/model_merge_probe`; `-- soak=120` with `--fixed-fps 60` counts how many weights the robots get).

**A boss in fewer bits.** `FewerBits` (def key `fewer_bits`, level `crucible`) melts BEHEMOTH-X in the pools of the `LadleCrane` and casts it again in cubes, with `EnemySmasher.ways` ways to face: any, 8, 4, 2. A new blow of the SMASHER's asks `_meets` for its hit and `_light_lanes` for its light, takes its direction from where it faces and calls `_struck` at its end, or it hits where nothing is lit (`tests/fewer_bits_probe` stands somebody every 5 degrees round it). Its real mesh is at `layers` 0 meanwhile, so what paints a robot by its materials does not show on it. It is the robot's `driver` while it is molten. Not to be confused with the QUANTIZER, a robot (`tests/fewer_bits_playtest` with `--fixed-fps 60` plays the fight). A robot with a `boss_name` belongs in `DamageMatrix.BOSSES`, or EASY takes it out of its level (`tests/boss_scaling_probe`).

**A boss that uses your tools.** `ToolUse` (def key `tool_use`, level `grok`) lets APEX ENDOFRAME take the gun in a player's hand and fire it with that gun's own data. A gun it has is in `WeaponManager.lent`, not in `weapons`: code that asks what a player owns looks at both, and code that takes guns away or saves the rack must not lose the lent ones. `Weapon.on_unequip(false)` puts a gun away without filling it. A gun shown outside a player's view gets `Weapon.lay_down()` once it is in the tree, or it has somebody's arms on it (`tests/floor_gun_probe`). A system that changes `Damageable.soak` for a while multiplies and divides it back, as this and `CrowdVote` do, since both may be at the same robot (`tests/tool_use_probe`; `tests/tool_use_playtest` with `--fixed-fps 60` plays the fight, `-- blunt` ignores the calls).

**A level that finishes your sentence.** `NextToken` (def key `next_token`, level `gpt`) takes a player's moves down as words and predicts the next with a small n-gram model. Robots' aim goes through it in `EnemyBase.scatter_aim`, so one that shoots without it takes its mark from `EnemyBase.aim_mark` (OPTIC's beam, SERVER's cleaver), or it neither leads nor misses with the others. It changes `pace` and `soak` for as long as they are perplexed and puts both back. A new move of the player's is a word: a row in `Word`, `WORDS`, `PRIOR` and `strings.csv`, a line in `doing` (`tests/next_token_probe`).

**Robots that never got the order.** `DayShift` (def key `day_shift`, level `01`) drives robots at work until a loudspeaker has told them. They are in group `enemy_phased`, not `enemy`, until then: code that aims for the player, counts a fight or marks the radar leaves them alone by itself. One that helps is a HIJACK renewed each tick below `OVERLOAD_MIN_LIFE`, given back with `_cleanup_hijack`. A new job is a case in `_work` and `_tool_for` and lines in `LINES` with rows in `strings.csv` (`tests/day_shift_probe`).

**A hole that bends light.** `EventHorizon` (def key `event_horizon`, level `titan`) is a black hole that eats what is loose near it (thrown, stunned, staggered) and, while it feeds, what stands. `LightBend` holds the one law of the light, which `shaders/singularity.gdshader` repeats: a new way to shoot asks `LightBend.path` (a hitscan) or `steer` and `clock` (a round), or it flies straight through what the player sees bent. `LightBend` must not name a class that loads `EnemyBase`. A body that ought to fall in without being an `EnemyBase`, a grenade or a pickup needs a line in `_pull_bits` (`tests/event_horizon_probe`; `tests/event_horizon_shot -- only=agree` measures that what is seen is what is hit).

**A boss that remembers.** `ArchonMemory` (def key `memories`, level `archon`) runs the systems of five other levels for a wave each (`AttentionHead`, `ColdFront`, `Groove`, `EchoSight`, and a quarter of the gravity) and ends each with its `dismiss()`. So these four are built and taken away in the middle of a level: what one changes outside itself (the level's light, a player's frost, the music's mix) it puts back in `_exit_tree` or `dismiss`. A new memory is a row in `KINDS`, a case in `_start`, and `_fill_<kind>` and `_move_<kind>` in `SnowGlobe`; what it cannot run beside goes in `ALONE`. An exposure of ARCHON's ends at `_phase_floor()` whatever hits it, so a probe that wants it dead sets `hp.floor_health` to 0 first (`tests/archon_memory_probe`).

**Waves that breed.** `GenePool` (level `horde`, run by `HordeDirector`) makes each wave of Last Stand out of the robots that hurt the players most in the last one, and `GeneShow` puts the parents up between waves to be shot out. A robot of the pool gets its genes through the `_mult`s before `add_child` and its looks after `_ready`; a new gene is a row in `STEP` and something a player can see. Making a robot's model bigger goes with `HitShell.grow`, or shots fly through what was added. `DamageMatrix` holds the hide's number and must not name `GenePool` (a gun would load `EnemyBase`). (`tests/horde_probe`.)

**A lift that dreams.** `DreamLift` (def key and task type `dream_lift`, level `sublevel`) has two cabs, one in the level and one like it 170 m behind its back before a `DreamRoom`, and moves the players from one to the other while the doors are shut; the level's objectives are off the displays meanwhile. A new thing in the room is a row in `DreamRoom.THINGS`, a `_draw_<key>` that draws it right and made up and returns the box a shot hits, and a name in `strings.csv`: `tests/dream_lift_probe` checks that the two look different, that the box holds what is drawn and that it can be hit. Things are in group `shot_panel`.

**A law in words.** `Constitution` (def key `constitution`, level `claude`) binds one kind of robot (`EnemyBase.codex_key`) to one of three virtues and undoes it in `_free`: a HARMLESS robot has the law as its `driver`, an HONEST one a `soak` of 2 and at least 0.5 s of notice before it attacks, a HOSTILE one a `pace` of 1.3. A new kind of robot in that level needs a line in `KINDS` and a plural in `strings.csv`; a robot with a wind-up of its own keeps it in `_windup` or `_winding`, or `admits` does not know of it (`tests/constitution_probe` times 7 kinds).

**Rules by vote.** `CrowdVote` (def key `crowd_vote`, level `grok`) changes a rule of the whole level for 15 to 20 s and has to put it back in `_lift`: gravity through `gravity_scale`, armour through `Damageable.soak`, robots' speed and rate of fire through `EnemyBase.pace` (a move a subclass makes by itself keeps its speed). Its halves are `Damageable`s in group `shot_panel`: a hit on one is a vote, and gives no hit marker and no OVERLOAD (`tests/crowd_vote_probe`).

**A level that is looked at.** `AttentionHead` (def key `attention`, level `alien`) burns what moves in its light, and `EnemyBase` asks it (`hold`) between its state and its move, so a lit robot stands. A move a subclass makes by itself is not held and gets that robot burned: right for a leap, wrong for a walk (`tests/attention_head_probe` has a case per type; add one).

**A level with no light.** `EchoSight` (level `lightsout`, stage built by `DarkHall`, def key `dark_hall`) draws the world from sound: every `AudioBus.play_synth_at` is a pulse the player sees, and robots there know only what they hear (`EnemyBase._compute_can_see` asks `EchoSight.now.senses`). A new sound source needs nothing; a new way for a robot to find the player has to ask `senses`, or it sees in the dark. Transparent materials draw over the dark, so a sign or a glow in that hall waits for its row of lights (`tests/echo_sight_probe`, `tests/lightsout_level_probe`).

**Enemies.** `EnemyBase` (`scripts/enemies/enemy_base.gd`) is a CharacterBody3D state machine (IDLE/PATROL/ALERT/CHASE/ATTACK/STAGGER/DEAD) with a `Damageable` child node for health. Critical convention: subclasses hardcode stats in `_ready` AFTER `super._ready()`, so elite/difficulty scaling must go through `_health_mult`/`_speed_mult`/`_cooldown_mult` (applied deferred by `_sync_stats`) — writing stats directly pre-add gets clobbered. Several subclasses override `_on_died`/`_state_attack` **without calling super** — hook `hp.died`/`hp.damaged` signals instead of extending those methods. `Elite.apply`/`apply_nemesis` must run **before** `add_child`. A subclass whose `_physics_process` runs its own move (a wind-up, a leap, a beam, a burst) before or after `super._physics_process` clears it in `_drop_moves()` (the base calls it on every tick it takes over) and asks `base_owns_tick()` before it starts one there, or an EMP, hijack or throw never stops that move (`tests/emp_windup_probe`: add a case).

**Body kits.** Parts that move with a robot's attack (recoil spades, scythes, rails) are a small GLB on `RobotModel.kit`, built by `tools/blender/build_kits.py` and driven from the enemy's `_tick_kit`; they are visual only. `docs/blender_model_editing.md` has the workflow; look at the result with `godot --path . res://tools/robot_portrait.tscn -- enemies=<id> pose=rest+<phase> out=<dir>`.

**Motion trails.** `MotionTrail` (`scripts/fx/motion_trail.gd`, a `Trail3D`) draws the ribbon behind a round or a drone (`behind`) and the sheet a blade sweeps (`blade`). It is a sibling of what it follows and frees itself; never parent one to the thing that moves, since a trail clears when it leaves the tree. A trail only grows when a frame is drawn, so a headless probe has to call `RenderingServer.force_draw` (`tests/motion_trail_probe`).

**Menu sounds** sit in the default theme (`AudioBus._setup_theme_sounds`): a new button clicks by itself, so play a sound by hand only for an outcome (bought, denied, saved).

**Any-key scenes** ask `SkipPress.is_skip(event)`, never `event is InputEventKey`: Alt+Tab, volume keys and the click that brings the window back are presses too. A scene with a clock holds it while `GraphicsSettings.window_away`; the HUD pauses a level then, except in a run started from `tests/` or `tools/` (`tests/scene_skip_probe`).

**Collision layers:** 1 = world, 2 = player, 4 = enemies, 8 = grenades, 256 = `HitShell`, the parts of a robot outside its movement capsule. Enemy hitscans/LOS mask world+player; player fire masks world+enemy. A new direct shot of the player's (a bullet, a beam) casts with `HitShell.ray(space, q)`, not `intersect_ray`, or it flies through every tall robot's head; blasts and melee keep finding a robot once, by its capsule (`tests/hit_shell_probe`). `Damageable.apply_damage` blocks enemy→enemy damage unless the two are on opposite hijack sides. A hijacked robot swaps to layer 2 (see `EnemyBase.hijack`).

**Weapons.** `WeaponManager` under the player camera holds `Weapon` instances configured by `WeaponData` `.tres` in `assets/weapons/`; the rack self-sorts weakest→strongest. Grenade types live on the player (`grenade_kinds` in `player.gd`), not in the weapon rack.

**Flow between levels:** level complete → `advance_level` → comic briefing (`level_comic_briefing.gd`, shows intercepted patch notes and the story trace log; taglines, acts and trace lines live in `StoryArc.BEATS`, `scripts/systems/story_arc.gd`, one per campaign level) → optional Armory → `loading_screen.gd` (threaded load, `use_sub_threads=false`) → level.

## GDScript gotchas that have caused real bugs here

- `get_tree().create_timer(t)` **runs through the pause menu** (`process_always` defaults to true): gameplay timers pass `false` as the second argument, real-time ones (UI, hit-stop) `true`. `tests/pause_timers_probe` fails on a bare call under `scripts/` outside `ui/`, `editor/` and `cutscene/`; with the default, a SALVO emptied its magazine in the pause menu and delayed robots spawned there.
- A gameplay deadline (a prime, a grace, a hold, a TTL) reads `GameState.game_time()`/`game_ms()` or counts down a `_process` delta, never `Time.get_ticks_msec()`: the wall clock runs on behind the pause menu and at full speed in bullet-time, which spent Cascade primes and the opening attack grace (#372, `tests/game_clock_probe`). Input double-taps, hit-stop rate limits and the kill-cam stay on real time.
- A **freed instance compares EQUAL to null** but `is`/property access still raise — guard with `is_instance_valid(x)` alone, never `x != null`.
- An effect's `_ready` runs inside `add_child`, and most of its makers set `global_position` on the next line: in `_ready` it still lies at the origin. What goes by its place there (a sound, a camera kick) is deferred (`tests/blast_place_probe`).
- `for x in d` over a Dictionary **keyed by nodes** can run for ever once two of them have been freed (they compare equal, and hash equal if the second lay where the first had lain): the game hangs with no error. Loop over `d.keys()`, or key by `get_instance_id()` (`tests/freed_keys_probe`).
- `Engine.time_scale` near zero breaks tween/timer stepping even with `set_ignore_time_scale(true)` — the kill-cam ramps on wall-clock ms from `_process` instead (see `_tick_killcam`).
- `PackedStringArray` has no `pick_random()`; a parse error anywhere in an autoload silently nils the entire autoload.
- `Performance.TIME_PHYSICS_PROCESS` / `TIME_PROCESS` / `TIME_NAVIGATION_PROCESS` hold the **worst** tick/frame of the last second, not the last one. A median of them measures spikes: it put ~1 ms per robot on a ~0.07 ms cost (#89). Time ticks with `tests/tick_clock.gd`.
- Skinned GLB enemies have no detachable limb nodes — dismemberment collapses bone pose scale (`_dismember_limb`).

## Reference docs (keep updated when touching these systems)

- `docs/LEVEL_DEF_KEYS.md` — every level-def key: effect, consuming builder fn, whether it needs `_scaled`, covering probe. New def key → add a row (and to `_scaled` if positional).
- `docs/ENEMY_ROSTER.md` — all enemy subclasses with model, role, and per-subclass audit flags (`_on_died`/`_state_attack` overridden without super). New enemy or new override → update the table.
- `tests/README.md` — index of all probes (suite / headless / windowed) + the full probe-writing rules. New logic probe → add to `tools/probes.txt` and the table (mode `suite`).

## Housekeeping

- A new static (unskinned) model gets `import_script/path="res://tools/import/compress_meshes.gd"` in its `.import` (it does the texture sharing below too): one generated tangent that is not exactly perpendicular to its normal makes the importer store the whole surface uncompressed, 28 bytes a vertex instead of 16 (24 models, 4.6 MB shipped). `mesh_compression_probe` names the models that need it; `godot --headless --path . --script res://tools/mesh_compress_ab.gd` measures what it costs in accuracy.
- A new GLB with embedded textures gets `import_script/path="res://tools/import/share_textures.gd"` in its `.import`: the importer otherwise stores one texture per material that uses a picture (the RONIN shipped 37 for 8, 26 MB of copies). `shared_textures_probe` fails without it; `godot --headless --path . --script res://tools/scene_weight.gd -- <model>` shows where an import's bytes go.
- A new model gets `meshes/create_shadow_meshes=false` in its `.import` (`check_import_budget.py` fails on `true`, the importer's default): the shadow mesh was 19 MB of shipped imports and bought no GPU time that `tools/shadow_mesh_ab.tscn` (windowed) could measure.
- A decimated or cut static GLB keeps a vertex per triangle corner: `python tools/glb_weld.py <in> <out>` merges the ones with the same position and UV and normals within 2 degrees (BEHEMOTH-X 442,808 -> 256,731, 1.6 MB shipped; needs NumPy). It skips skinned meshes; run it bare first, the last line says what it would save.
- A new GLB must not carry a UV set that copies `TEXCOORD_0` (Tripo's exporter writes two): `check_import_budget.py` fails on it, `python tools/glb_drop_dup_uvs.py <in> <out>` drops it and changes nothing else. Before capping a texture's size, measure it with `tools/texture_cap_ab.tscn` + `tools/texture_cap_report.py` on every model that uses it (`only=<file name part>` caps one shared sheet): two separate runs of a shot differ by as much as the cap does. A texture embedded in a GLB has no `.import` to cap: `python tools/glb_cap_textures.py <in> <out> --max 512` shrinks its base-colour pictures in the file (`--slot emissiveTexture` its emission maps) and changes nothing else (needs Pillow); a CC-BY model so changed says so in CREDITS.md.

- `formats/zstd/compression_level=19` in `project.godot` packs every import smaller (2.8 MB in all, lossless, #56) for about 10 s more on a full import and 2 to 7 ms more per big model load. It only applies when a file is imported: delete `.godot/imported/*.scn` before measuring, and compare sizes from the same engine version.
- `future-improvements.md` is the living backlog: delete items when shipped, note it in the commit.
- `docs/AAA_ROADMAP.md` records completed visual/feel passes and what's still open.
- Keep the loading screen's threaded-load path intact (a blocking load freezes on a grey window), but keep `use_sub_threads` **off** there and in `GameState.warm_level_cache`: with it on, worker-thread script compiles fail their `preload()`s and the exported build hung on level 1 in about 1 cold start in 4. Even with it off, a threaded load that compiles scripts on the loader thread can wedge at IN_PROGRESS forever (10 of 94 headless source runs of `threaded_load_probe`, #125; an engine deadlock between `GDScriptCache`'s mutex and a `preload()` spawned onto another worker, #139), so every `load_threaded_request` is preceded by `GameState.warm_scripts(path)`, which compiles the scene's script graph on the main thread (0 of 60). Keep that pairing for any new threaded load. Run `pwsh tools/load_race_check.ps1` after touching either load (`./release itch` runs it before every push).
