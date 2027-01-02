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
tools/run_tests.sh                              # SHARD=3/10 in front of it runs one part of ten, as CI's suite jobs do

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
godot --path . tools/gpu_ab.tscn -- levels=neon knobs=sun,ssr views=8 out=<dir>   # what one thing costs the GPU, and the pictures with and without it
godot --headless --path . tools/memory_census.tscn -- laps=2   # heap, nodes, resources per level and what stays after it (in a window: video memory)
# Before/after recording of a change for an interactive changelog (windowed, needs ffmpeg; the
# changelog-clip skill): films tools/changelog_clip.tscn on <ref> under Movie Maker, frame-locked
tools/changelog_record.sh <ref> build/changelog/<slug>/clips/after_shotgun.mp4 gun=shotgun enemy=drone
# Headless editor profiler: runs a scene under --remote-debug and prints per-tick physics
# percentiles, the physics server's step breakdown and the top script functions (native calls included)
godot --headless --path . --script res://tools/remote_profile.gd -- scene=res://tests/enemy_cost_probe.tscn warmup=1 capture=30 "args=types=android"
# vram=40 instead of capture= lists the 40 largest things in video memory (the header has the call)
```

## Before changing a system

Before changing a system, read the `lat.md` section its `# @lat:` header links to. Update that section in the same change, and run `npx --no-install lat check` before pushing.

`npx --no-install lat section "<file>#<Section>"` prints one section with what links to it, `npx --no-install lat refs "<file>#<Section>"` the code that belongs to it. A script without a header is in no section, or only mentioned in one (`lat.md/lat.md` lists the files); a new system gets a section and a header in the same change.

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

**In a robot's way.** The navmesh is baked from what hangs under `LevelBuilder._nav_region`. A system that builds something solid of its own puts the body in group `nav_solid` in its `_ready`, and `_carve_solids` cuts its footprint out before the bake; otherwise robots walk into it (`tests/nav_solids_probe` looks at every level, with a list of what may be left out and why). A robot ticks off a corner of its path in three dimensions, from its origin, within 0.6 m: `EnemyBase._move_toward` corrects the height once the robot stands on it, and a `_move_toward` of a subclass that flies takes its heading from `_fly_dir`, which goes round what it bumps into (`tests/corner_walk_probe` sends every type round a wall).

**Enemies.** `EnemyBase` (`scripts/enemies/enemy_base.gd`) is a CharacterBody3D state machine (IDLE/PATROL/ALERT/CHASE/ATTACK/STAGGER/DEAD) with a `Damageable` child node for health. Critical convention: subclasses hardcode stats in `_ready` AFTER `super._ready()`, so elite/difficulty scaling must go through `_health_mult`/`_speed_mult`/`_cooldown_mult` (applied deferred by `_sync_stats`) — writing stats directly pre-add gets clobbered. Several subclasses override `_on_died`/`_state_attack` **without calling super** — hook `hp.died`/`hp.damaged` signals instead of extending those methods. `Elite.apply`/`apply_nemesis` must run **before** `add_child`. A subclass whose `_physics_process` runs its own move (a wind-up, a leap, a beam, a burst) before or after `super._physics_process` clears it in `_drop_moves()` (the base calls it on every tick it takes over) and asks `base_owns_tick()` before it starts one there, or an EMP, hijack or throw never stops that move (`tests/emp_windup_probe`: add a case).

**Body kits.** Parts that move with a robot's attack (recoil spades, scythes, rails) are a small GLB on `RobotModel.kit`, built by `tools/blender/build_kits.py` and driven from the enemy's `_tick_kit`; they are visual only. `docs/blender_model_editing.md` has the workflow; look at the result with `godot --path . res://tools/robot_portrait.tscn -- enemies=<id> pose=rest+<phase> out=<dir>`.

**Motion trails.** `MotionTrail` (`scripts/fx/motion_trail.gd`, a `Trail3D`) draws the ribbon behind a round or a drone (`behind`) and the sheet a blade sweeps (`blade`). It is a sibling of what it follows and frees itself; never parent one to the thing that moves, since a trail clears when it leaves the tree. A trail only grows when a frame is drawn, so a headless probe has to call `RenderingServer.force_draw` (`tests/motion_trail_probe`).

**Menu sounds** sit in the default theme (`AudioBus._setup_theme_sounds`): a new button clicks by itself, so play a sound by hand only for an outcome (bought, denied, saved).

**Any-key scenes** ask `SkipPress.is_skip(event)`, never `event is InputEventKey`: Alt+Tab, volume keys and the click that brings the window back are presses too. A scene with a clock holds it while `GraphicsSettings.window_away`; the HUD pauses a level then, except in a run started from `tests/` or `tools/` (`tests/scene_skip_probe`).

**Collision layers:** 1 = world, 2 = player, 4 = enemies, 8 = grenades, 256 = `HitShell`, the parts of a robot outside its movement capsule. Enemy hitscans/LOS mask world+player; player fire masks world+enemy. A new direct shot of the player's (a bullet, a beam) casts with `HitShell.ray(space, q)`, not `intersect_ray`, or it flies through every tall robot's head; blasts and melee keep finding a robot once, by its capsule (`tests/hit_shell_probe`). `Damageable.apply_damage` blocks enemy→enemy damage unless the two are on opposite hijack sides. A hijacked robot swaps to layer 2 (see `EnemyBase.hijack`).

**Weapons.** `WeaponManager` under the player camera holds `Weapon` instances configured by `WeaponData` `.tres` in `assets/weapons/`; the rack self-sorts weakest→strongest. Grenade types live on the player (`grenade_kinds` in `player.gd`), not in the weapon rack.

**Flow between levels:** level complete → `advance_level` → comic briefing (`level_comic_briefing.gd`, shows intercepted patch notes and the story trace log; taglines, acts and trace lines live in `StoryArc.BEATS`, `scripts/systems/story_arc.gd`, one per campaign level) → optional Armory → `loading_screen.gd` (threaded load, `use_sub_threads=false`) → level.

## Traps that reach across systems

What a system does, and what to mind when you change it, is in its `lat.md` section ("Changing it"). Here is only what somebody who works on something else would break. In brackets: the section.

**Which robots there are**
- A robot in group `enemy_phased` is alive but out of the fight: in the other time [Time Slip], in its tank [The Expert Router], in its cell [Prisoner's Dilemma], at its desk [The Imitation Game], at work [Still at Work], switched off [Dropout]. Code that asks whether any robot is left alive counts it as well as `enemy`; code that aims, marks or counts a fight does not.
- In no robot group, and seen by no system that counts or targets robots: chess pieces, DAVID, the Deep Learner, the Maximizer, false robots (`generated`). What a player shoots that is no robot goes in group `shot_panel`: a hit gives no hit marker and no OVERLOAD, and a body on layer 4 does not push the player away.
- Killing one "in one go" does not always work, in a probe above all: a target (`hvt`) is put back from its save [Targets That Keep a Save], ARCHON's exposure ends at `_phase_floor()`, the SHOGGOTH loses a third a round unless one hit takes all of it.
- Nothing in `hivemind` may wait for the last robot to fall: its ants are printed again.
- A robot with a `boss_name` belongs in `DamageMatrix.BOSSES`, or EASY takes it out of its level (`tests/boss_scaling_probe`).

**Taking hold of a robot**
- Want its legs for a while: set `EnemyBase.driver` to yourself and move it in `drive(robot, delta)`. A robot with a `driver`, or `phased`, is also left alone by DROPOUT and the Maximizer. A stage of your own inside an ordinary level joins the group `holds_events`, or a skirmish event walks in on it.
- `Damageable.soak` and `EnemyBase.pace` may be in use by two systems at once: multiply, and divide back, never set.
- A frozen robot (`EnemyBase.ice`) does not process: ask before you poke it, or the effect lands when it thaws.
- A level that turns a robot without the player's doing calls `hijack(..., false)`, or it counts as a HIJACK charge.
- `AttentionHead`, `ColdFront`, `Groove` and `EchoSight` are started and ended in the middle of other levels [What ARCHON Remembers, Transfer Learning]: what one changes outside itself it puts back in `_exit_tree` or `dismiss()`.

**A new attack or move of a robot's**
- Shoots without the base's telegraph, or charges on top of it: override `wind_up()`, or it is off the beat and the volley [On the Beat, Temperature].
- Shoots without `scatter_aim`: take the mark from `EnemyBase.aim_mark` [Autocomplete].
- Walks by itself in a subclass: the eye does not hold it and burns it [The Attention Head].
- Finds the player in a new way: ask `EchoSight.now.senses`, and write a line in the `ContextWindow`, or it knows what the robots there cannot.
- The SMASHER's, GOLIATH's and the war-bot's have more to do: [Fewer Bits], [One Stone], [The Assembly Line].
- A robot that says lines of its own has the meta `speaks`, or `ReasoningTrace` writes over them. One made bigger goes with `HitShell.grow`.

**A new move, gun or way to hurt of the player's**
- A move needs a case in `LossLandscape.carry` (or the slope swallows it), a row in `Masquerade.TELLS` and a word in `NextToken`.
- A way to hurt has to end up on the `LifeTape` [The Training Loop], name the player as its `source` (`DeepBlue.may_take`), and reach `Damageable.apply_damage` with `hit_weapon` set [The World Model].
- A way to shoot asks `Weapon.is_off` [Dropout] and `LightBend` [The Hole in the Yard]. A grenade needs its radius in `WorldModel._fall`.
- What a player owns is `WeaponManager.weapons` and `lent` [Tool Use]. `grenade_kinds` can hold a fifth kind [The Paper Round]: ask its size, do not name four.
- A second camera or a mirror has to be put into `Basilisk.gaze` and `ForgetfulWorld.look`.
- In a lesson of `school` `Damageable.floor_health` of the players is 1: code that acts on low health leaves them alone.

**A new readout**
- Of the player's state: ask `Flattery.by(player)`, as `hud.gd` and `radar.gd` do, and keep the true number for whatever is no readout [Sycophant].
- Of where robots are: ask `Watermark.now.hides(e)`, or it gives them away.

**New geometry**
- A floor no robot can walk on (its map does not match what stands there) joins the group `no_walkers`, or a NEMESIS arrives on foot [Nemesis System].
- A new builder pass goes through `_now_only` [Time Slip] and `_dress` [The Air Gap].
- In `frostbreak`, `desert`, `hivemind`, `lava_world`, `convoy`, `suburb` and `imitation` the free floor is part of the rules: read the level's section first, its probe measures what you took away. After changing a level's walls, sky, lava or music run `tests/transfer_probe -- levels=<id>`.
- An event that puts something down asks `_event_point_near_player`, a squad round it `_beside`, one that covers an area `FloorRoom`: the baker lays navmesh inside crates too [Event Places].

**Names and modes**
- `Weapon`, `DamageMatrix`, `LightBend`, `RuleBook`, `Flattery` and `lava_hazard.gd` must not name a class that loads `EnemyBase`: the scripts would load in a circle, and the pickups' `preload`s break.
- Code that saves, ranks or moves on asks `GameState.is_transfer()` beside `is_daily_op()`.
- A body that syncs to physics still reads its old `global_position` in the tick that moves it [Route 7].
- Numbers tuned with a `tests/*_playtest` are only right together: run it with `--fixed-fps 60` after changing one. The section says what has to come out.

## GDScript gotchas that have caused real bugs here

- `get_tree().create_timer(t)` **runs through the pause menu** (`process_always` defaults to true): gameplay timers pass `false` as the second argument, real-time ones (UI, hit-stop) `true`. `tests/pause_timers_probe` fails on a bare call under `scripts/` outside `ui/`, `editor/` and `cutscene/`; with the default, a SALVO emptied its magazine in the pause menu and delayed robots spawned there.
- A gameplay deadline (a prime, a grace, a hold, a TTL) reads `GameState.game_time()`/`game_ms()` or counts down a `_process` delta, never `Time.get_ticks_msec()`: the wall clock runs on behind the pause menu and at full speed in bullet-time, which spent Cascade primes and the opening attack grace (#372, `tests/game_clock_probe`). Input double-taps, hit-stop rate limits and the kill-cam stay on real time.
- A **freed instance compares EQUAL to null** but `is`/property access still raise — guard with `is_instance_valid(x)` alone, never `x != null`.
- An effect's `_ready` runs inside `add_child`, and most of its makers set `global_position` on the next line: in `_ready` it still lies at the origin. What goes by its place there (a sound, a camera kick) is deferred (`tests/blast_place_probe`).
- `for x in d` over a Dictionary **keyed by nodes** can run for ever once two of them have been freed (they compare equal, and hash equal if the second lay where the first had lain): the game hangs with no error. Loop over `d.keys()`, or key by `get_instance_id()` (`tests/freed_keys_probe`).
- `load()` of a robot during play is a frame of 17 to 290 ms, and what a `static var` holds stays for the session. Get robots from `LevelBuilder.enemy_scene(kind)`, and have a kind no def names read at build [What a Level Keeps].
- `Engine.time_scale` near zero breaks tween/timer stepping even with `set_ignore_time_scale(true)` — the kill-cam ramps on wall-clock ms from `_process` instead (see `_tick_killcam`).
- `PackedStringArray` has no `pick_random()`; a parse error anywhere in an autoload silently nils the entire autoload.
- `Performance.TIME_PHYSICS_PROCESS` / `TIME_PROCESS` / `TIME_NAVIGATION_PROCESS` hold the **worst** tick/frame of the last second, not the last one. A median of them measures spikes: it put ~1 ms per robot on a ~0.07 ms cost (#89). Time ticks with `tests/tick_clock.gd`.
- Skinned GLB enemies have no detachable limb nodes — dismemberment collapses bone pose scale (`_dismember_limb`).

## Reference docs (keep updated when touching these systems)

- `lat.md/` — what each system does and what to mind when changing it, one section a system (see "Before changing a system").
- `docs/LEVEL_DEF_KEYS.md` — every level-def key: effect, consuming builder fn, whether it needs `_scaled`, covering probe. New def key → add a row (and to `_scaled` if positional).
- `docs/ENEMY_ROSTER.md` — all enemy subclasses with model, role, and per-subclass audit flags (`_on_died`/`_state_attack` overridden without super). New enemy or new override → update the table.
- `tests/README.md` — index of all probes (suite / headless / windowed) + the full probe-writing rules. New logic probe → add to `tools/probes.txt` and the table (mode `suite`).

## Housekeeping

- A new static (unskinned) model gets `import_script/path="res://tools/import/compress_meshes.gd"` in its `.import` (it does the texture sharing below too): one generated tangent that is not exactly perpendicular to its normal makes the importer store the whole surface uncompressed, 28 bytes a vertex instead of 16 (24 models, 4.6 MB shipped). `mesh_compression_probe` names the models that need it; `godot --headless --path . --script res://tools/mesh_compress_ab.gd` measures what it costs in accuracy.
- A new GLB with embedded textures gets `import_script/path="res://tools/import/share_textures.gd"` in its `.import`: the importer otherwise stores one texture per material that uses a picture (the RONIN shipped 37 for 8, 26 MB of copies). `shared_textures_probe` fails without it; `godot --headless --path . --script res://tools/scene_weight.gd -- <model>` shows where an import's bytes go.
- A new model gets `meshes/create_shadow_meshes=false` in its `.import` (`check_import_budget.py` fails on `true`, the importer's default): the shadow mesh was 19 MB of shipped imports and bought no GPU time that `tools/shadow_mesh_ab.tscn` (windowed) could measure.
- A decimated or cut static GLB keeps a vertex per triangle corner: `python tools/glb_weld.py <in> <out>` merges the ones with the same position and UV and normals within 2 degrees (BEHEMOTH-X 442,808 -> 256,731, 1.6 MB shipped; needs NumPy). It skips skinned meshes; run it bare first, the last line says what it would save.
- A new GLB must not carry a UV set that copies `TEXCOORD_0` (Tripo's exporter writes two): `check_import_budget.py` fails on it, `python tools/glb_drop_dup_uvs.py <in> <out>` drops it and changes nothing else. Before capping a texture's size, measure it with `tools/texture_cap_ab.tscn` + `tools/texture_cap_report.py` on every model that uses it (`only=<file name part>` caps one shared sheet, `skin=<texture>` puts on a sheet that only the scene knows of: Leela, Mike, Stan, George): two separate runs of a shot differ by as much as the cap does. A texture embedded in a GLB has no `.import` to cap: `python tools/glb_cap_textures.py <in> <out> --max 512` shrinks its base-colour pictures in the file (`--slot emissiveTexture` its emission maps) and changes nothing else (needs Pillow); a CC-BY model so changed says so in CREDITS.md.

- `formats/zstd/compression_level=19` in `project.godot` packs every import smaller (2.8 MB in all, lossless, #56) for about 10 s more on a full import and 2 to 7 ms more per big model load. It only applies when a file is imported: delete `.godot/imported/*.scn` before measuring, and compare sizes from the same engine version.
- `future-improvements.md` is the living backlog: delete items when shipped, note it in the commit.
- `docs/AAA_ROADMAP.md` records completed visual/feel passes and what's still open.
- Keep the loading screen's threaded-load path intact (a blocking load freezes on a grey window), but keep `use_sub_threads` **off** there and in `GameState.warm_level_cache`: with it on, worker-thread script compiles fail their `preload()`s and the exported build hung on level 1 in about 1 cold start in 4. Even with it off, a threaded load that compiles scripts on the loader thread can wedge at IN_PROGRESS forever (10 of 94 headless source runs of `threaded_load_probe`, #125; an engine deadlock between `GDScriptCache`'s mutex and a `preload()` spawned onto another worker, #139), so every `load_threaded_request` is preceded by `GameState.warm_scripts(path)`, which compiles the scene's script graph on the main thread (0 of 60). Keep that pairing for any new threaded load. Run `pwsh tools/load_race_check.ps1` after touching either load (`./release itch` runs it before every push).
