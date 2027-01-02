# Game Architecture

This document defines the high-level system architecture of **ai-uprising-game**.

## Autoloads

Autoloads in Godot are global scripts that persist across scene changes. They own all cross-cutting game state and core loop logic.

### GameState
<!-- lat: { "require-code-mention": true } -->
The hub of the entire application. It handles:
* The core game-state machine (`PLAYING`, `PAUSED`, etc.)
* Campaign configuration and lists (`CAMPAIGN`)
* Save files and checkpoints (`user://savegame.cfg`)
* Scores, combos, and ultimate charge rates
* Per-level difficulty scaling and the Bounty system
* CLI boot logic (`_handle_cli_boot`) for debugging and testing
* Slow motion (`hit_stop`, `end_hit_stop`, `boss_killcam`): every freeze keeps its own scale and real-time end, and `_apply_freezes` runs time at the slowest live one (the kill-cam ramp is one more input), so a kill's micro-freeze never cuts a longer beat short. `set_state` to a menu clears them all. `tests/hit_stop_probe`.
* Gameplay timers pass `process_always = false` to `create_timer`, so the pause menu holds them (spawns, SALVO rounds, boss attack beats, the respawn grace); `tests/pause_timers_probe` enforces it outside `scripts/ui`, `editor` and `cutscene`.
* The game clock (`game_time`, `game_ms`): seconds of play, advanced in its pausable `_process`, so a pause stops it and bullet-time slows it. Gameplay deadlines read it (the opening attack grace, `Attention`'s gaze hold, a ROLLBACK checkpoint's TTL); input double-taps, the hit-stop rate limit and the kill-cam stay on the wall clock. `tests/game_clock_probe`.
* The level timer (`level_elapsed`): real seconds since `reset_level_stats` while the game runs, slow motion at the rate you live it, never the pause menu (`_play_clock`, advanced in `_process` with the time scale undone). It is the debrief's time, the par SPEED BONUS in `grade_level` and the personal board's time.

### AIDirector
<!-- lat: { "require-code-mention": true } -->
Profiles player performance and adjusts gameplay dynamics:
* Monitors player behavior (accuracy, movement patterns, weapon preferences)
* Drives Elite enemy affixes based on player profiles
* Triggers overlord/boss taunts
* Generates procedural patch notes presented between levels
* Keeps a long-term dossier (`dossier`, persisted to `user://overlord.cfg`) folded from every cleared level's read (`fold_level`); `note_death` only counts deaths and killers, so retries never escalate the AI. It pre-adapts `counter_affix` while a level calibrates, picks a `countermeasure_weapon` that `Weapon.eff_damage` scales by `COUNTERMEASURE_MULT`, and feeds the HUD's level-opening `greeting`. `persist` is false when the boot scene lives under `res://tests/` or `res://tools/`, so probes never touch a player's file. The main menu's Settings > Wipe Overlord Memory button calls `forget_dossier`

### AudioBus and SoundSynth
<!-- lat: { "require-code-mention": true } -->
All sound effects in the game are procedurally synthesized using `SoundSynth`. Real audio files can be placed at `assets/audio/samples/<sound_id>.{ogg,wav,mp3}` to transparently override these procedurally generated sounds.

Numbered takes `<sound_id>_0` .. `_7` become one no-repeat `AudioStreamRandomizer` (`AudioBus._resolve_sample`). Eight ids ship Kenney CC0 takes level-matched to the synth by `tools/import_samples.py` (impacts, footsteps, explosions, the plasma and drone shots). Six cartridge guns ship recorded CC0 shots layered over the synth's own thump (`GUNS` in the same tool, `tests/gun_report_probe`). Music stays synthesized.
* Synthesis runs on a `WorkerThreadPool` task started in `SoundSynth._ready`, menu theme first. `get_stream()` builds any stream that is not ready yet on the calling thread, so early callers never get silence; `AudioBus._start_music` instead waits for `is_ready("music_techno")`, so the first frame is not held up (boot 5.1 s -> 0.8 s to the first frame). The generators must stay pure: no shared state, no scene tree, and no global RNG. Their noise comes from `_rng()` (one `RandomNumberGenerator` per thread), because `randf()` on the worker spent any `seed()` a caller set (#360).
* What a launch works out, the next one reads: every stream is kept in `user://sounds/<md5 of sound_synth.gd>/<id>.pcm` (about 36 MB), so any change to the script makes them all again and the older store goes (`STORES_KEPT`). Effects stay in memory; a song in the store is read when it is asked for and held by a `WeakRef`, so it goes when nobody plays it. An id a recording overrides is not made at all. Without a store (a full disk, `store_root` "") all of it is made and held. A file is written under a name of its own and then renamed, and one that is cut short is made again. `tests/sound_store_probe`.
* A music theme is four synced stems, not one WAV: `SoundSynth._music_track` renders bed / drums / lead / hot (`MUSIC_LAYERS`) in one pass at a fixed `MUSIC_GAIN` into an `AudioStreamSynchronized`. `AudioBus._mix_layers` sets each stem's volume every frame from the smoothed combat heat (drums `DRUMS_CALM_DB` -> 0, lead `LEAD_CALM_DB` -> 0) and `_hot_wanted` (a RAMPAGE tier or a live boss from `GameState.boss_spawned`); `music_layer_db` reports them. `AudioBus.MUSIC_LAYERS` must match the synth's order. A sample-file theme is a plain stream and is left alone. `tests/music_layers_probe`.
* A blast rings the ears (`notify_blast`, off every `explosion` played through `play_synth_at`) by how near and how loud it is: 0 dB and over in full, -6 dB half. What only sounds like a blast has an id of its own in `SAME_SOUND` (`round_burst`, `part_crack`, `shark_splash`): it rings nobody's ears, and who listens to `sounded` for blasts (the Deep Learner, the dark, the Game of Life, the basin's water) does not take it for one. Never tell two sounds apart by their volume there. `tests/blast_place_probe`.
* A level on the beat ([[levels-act-5#On the Beat]]) sets `AudioBus.beat_mix`: `GROOVE` keeps the drums up outside a fight, `REST` takes them out. `music_time()` says where the theme is as it is heard.

### GraphicsSettings
<!-- lat: { "require-code-mention": true } -->
Manages graphics quality presets (LOW, MEDIUM, HIGH, ULTRA). These presets drive:
* Viewport quality and post-processing quality
* Environment settings (shadows, light counts)
* Light budgets consumed by the level builder

What a level opts out of whatever the tier ([[level-system#Procedural Generation#Paying Only for What Shows]]) is a mark on its Environment, read last in `apply_to_environment`.

It also owns the accessibility display options. Colourblind Mode (`colorblind_mode`) is applied as a 3x3 daltonize matrix (`colorblind_matrix`) by one overlay the autoload owns (`ColorblindOverlay`, CanvasLayer `COLORBLIND_LAYER` 128, above every other layer), so a single pass covers gameplay, the HUD, cutscenes and every menu. It is hidden when Off. Greys are fixed points of the matrix, so neutral text is unchanged. `launch_quality` records the tier a session started at: dropping below it keeps most of the higher tier's GPU cost until a restart (#156, cause open), so `restart_recommended` drives a Restart-to-apply button in Settings (`restart_game` relaunches via `OS.set_restart_on_exit`) and a pause-menu hint. Subtitle Size (`subtitle_scale`, 0.8-2.0) scales timed spoken text; each label reads it through `subtitle_px(base)` when it is built (cutscene subtitles, overlord taunts, the victory transmission).

## CLI Boot Logic
<!-- lat: { "require-code-mention": true } -->
Command-line invocation arguments handled during engine startup (`_handle_cli_boot` in `scripts/autoload/game_state.gd`):
* `--editor`: Boots directly into the built-in 3D Level Editor environment (`EDITOR_SCENE`).
* `--level <path>`: Bypasses menus and loads directly into a authored `.lvl` file via `LEVEL_CUSTOM`.
