# Level System

Levels in **ai-uprising-game** are defined as structured data dictionaries rather than traditional hand-built scenes.

What a def can hold is in [[level-devices]] and [[level-tasks]]. What only one level has is in the file of its act: [[levels-acts-1-3]], [[levels-act-4]], [[levels-act-5]], [[levels-act-6]].

## Procedural Generation

All level geometry, lighting, navigations, hazards, and enemy spawns are generated procedurally at runtime using configuration profiles.

### Level Definitions
<!-- lat: { "require-code-mention": true } -->
Level profiles are stored in `scripts/levels/level_defs.gd` as dictionaries.
* Profiles define boundaries, lighting styles, obstacle layouts, and wave schedules.
* Documentation of dictionary keys can be found in [docs/LEVEL_DEF_KEYS.md](../docs/LEVEL_DEF_KEYS.md).

### Level Builder
<!-- lat: { "require-code-mention": true } -->
The `level_builder.gd` script consumes level definition dictionaries and generates the 3D level layout, navigation meshes, lights, and enemy spawn locations at load time.

### What a Level Keeps
<!-- lat: { "require-code-mention": true } -->
A level reads every robot it can call in while it is built, and lets go of what only older levels needed (`LevelBuilder._load_roster`, `_let_go`).

* **The roster:** `_kinds_in` walks the whole def for names of `ENEMY_SCENES`: starters, reinforcements, waves, lockdowns. Where skirmish events can come (`GameState.events_in`) it adds `event_robots()`. A robot read later costs a frame of 17 to 290 ms in the middle of a fight.
* **Letting go:** `_scene_cache` holds this level's scenes, `_scene_last` the level's before, so a retry loads nothing. Older ones are dropped at the next build. So are the font's glyph atlases, one for every size and outline a sign ever had (85 MB after a tour of the levels, twice); `font.emit_changed()` and `queue_redraw` have whoever is still there drawn again.
* **Changing it:** Get a robot with `LevelBuilder.enemy_scene(kind)` or `scene_at(path)`, never `load`. A system that picks a kind no def names gets a line in `_picked` of `tests/level_memory_probe`, and reads it in its `_ready` if the probe says it is not there (`PaperRound`, `HordeDirector`; what `ConvoyRide`, ARCHON and `Elite` preload is always there); a new event's robots go into `event_robots()`.
* A spawner without a delay has made its robot before the difficulty thins the spawners out, and lands it all the same: Lights Out has its 13 robots on every difficulty, and is tuned with them. One that is freed before the deferred `_land` takes its robot along, or nobody would ever free it.

### Paying Only for What Shows
<!-- lat: { "require-code-mention": true } -->
What the GPU works out and no picture shows is switched off, level by level, and measured before it was (`docs/PERF_NOTES.md`, "Smoother and lighter").

* **The sun** is hidden under a closed roof (no `open_sky`) and where `sun_energy` is 0. A roofed level it does get into says env `sunlit`: the museum through the glass, the office through its windows.
* **Screen-space reflections** are left out by env `"ssr": false` where no surface is smooth enough to show them. The mark is `GraphicsSettings.NO_SSR` on the Environment, so a change of tier keeps it.
* **The reflection atlas** has 4 slots (`project.godot`). The engine makes all of them with the first probe, about 8 MB each, used or not; with the default 64 that was 500 MB.
* **Changing it:** A new hole in a roof needs `sunlit`, and `tests/unseen_cost_probe` says so: it traces from the floor to the sun in every level. A fifth `ReflectionProbe` in one level needs a fifth slot. Judge a level for `ssr` with `tools/gpu_ab.tscn -- levels=<id> knobs=ssr views=8 out=<dir>` and look at the pairs.

### Coordinate Scaling
<!-- lat: { "require-code-mention": true } -->
To maintain size consistency:
* All authored level coordinates in definitions are scaled by a multiplier: `WORLD_SCALE = 1.4`.
* Any manual positioning logic must check if the coordinate was already scaled to avoid mixed-coordinate scaling bugs.
* A def ramp's `size` is not scaled but its deck is, so `LevelBuilder.ramp_ends` slides a ramp along its run to the edge of the platform it points at (within `RAMP_DECK_REACH`, 3 m); `tests/ramp_landing_probe` requires every def ramp to top out on a deck.

### Exceptions
Specifies non-procedural levels and user-made content exceptions.

* **Level 1 (`level_01.tscn`):** The only hand-authored `.tscn` level file in the repository.
* **Custom Editor Levels (`level_custom.tscn`):** Loads user-made custom level layouts saved in `.lvl` formats.

## Landmarks
<!-- lat: { "require-code-mention": true } -->
Every open-sky level gets one colossal AI megastructure past its skyline, on the spawn-to-exit heading.

* `Landmark.build_for` (from `LevelBuilder._build_landmark`) reads the `landmark` def key: `kind` (`spire`, `twin`, `dish`, `stacks`, `monolith`), `sign` (a holographic proper name; not `label`, which check_strings_csv treats as translated HUD text), `color`, `bearing`. Without the key an open-sky level gets a plain spire; interiors get none.
* Open-sky landmarks also carry `FLOCKS` (3) murmurations of lit drones (24/30/36, one MultiMesh each) whose centres orbit the structure 105-185 m up while the drones swirl around them (`_tick_flocks`; positions from `flock_point`, which the probe reads because headless runs keep no MultiMesh buffers). LOW skips them.
* Night skies (env `stars`) also get `_build_aurora`: one ribbon on an arc `AURORA_R` behind the landmark, `AURORA_FOOT` to `AURORA_CROWN` up (180-330 m in the world), drawn by `shaders/data_aurora.gdshader` (folding curtain, falling data columns, fog off). `custom_aabb` covers the shader's folds. LOW skips it.
* The overlord watches over every open-sky level that has a landmark: `OverlordHolo.build_for` (also from `_build_landmark`) hangs a wireframe face (`shaders/overlord_face.gdshader`, one quad) `BEARING_DEG` (48) round from the landmark and `DIST_PAST_FLOOR` (640 m) past the floor, `ELEVATION_DEG` (30) up, `HEIGHT` (300 m) tall (`spot_for`). It turns to the camera with a lag its pupils make up, blinks, tears like a bad signal, and mouths every HUD taunt: `hud._overlord_say` sends `GameState.overlord_spoke`, which runs its equalizer mouth for `TALK_PER_CHAR` per character. `Skyline.plan` keeps far towers out of `FACE_CLEAR` of it and near towers under `FRAME_H` within `FACE_FRAME`. Alpha-blended over a dark fill so it reads on day skies too; LOW keeps it. `tests/overlord_holo_probe`; `tests/overlord_holo_shot`.
* Scenery only: no collision, every piece shadowless. Bodies take the fog, light bands set `disable_fog`. Built at 1x and scaled `SCALE` (1.5) whole. LOW skips steam, searchlights and halo spin.
* Interiors get `_build_core`: a lattice sphere, two rings and an eye that turns to the camera, hung under the ceiling at the candidate spot near the centre with the most clear air (`_core_spot`), `CORE_HEADROOM` over the highest walkable top within `CORE_REACH`, never near a route gate. It carries its own accent light outside the `level_light` group, so blackouts leave it burning. `ROOM_BASE_H` / `ROOM_CLEARANCE_M` mirror LevelBuilder's (the probe checks).
* An interior with no room for the core (claude: gates over the centre; range: a 6 m ceiling) gets `_build_screen` instead: a wall-sized panel on the perimeter wall the spawn faces (`screen_spot`), `SCREEN_OFF` off its face and above `SCREEN_BOTTOM`, sliding along the wall to the widest stretch clear of route gates, authored walls/platforms/towers, and, within 8 m, the hanging lamps and the exit (`_wall_blockers`). `shaders/ai_eye_screen.gdshader` draws the AI's eye; `look` shifts the pupil toward the camera, the lids blink, a Label3D types `<think>` lines under it. `LevelBuilder._build_signage` moves the facility billboard to the front wall when the screen takes the back wall (`Landmark.screen_wall`).
* Both interior AIs are fed by up to `CABLES_MAX` (8) data conduits (`_build_cables`, one MultiMesh, `shaders/data_conduit.gdshader` with each cable's length in `INSTANCE_CUSTOM.x`): strung from the perimeter walls `CABLE_DROP` under the ceiling to the core's lattice or along the screen's top bar, never below `CABLE_FLOOR` (4 m) and never through an authored wall, platform or tower (`_clear_run`). Endpoints come from `cable_ends()` for the probe.
* `tests/landmark_probe`; `tests/landmark_shot` frames each one (interiors from 14 m off the core or the screen).

## Skyline
<!-- lat: { "require-code-mention": true } -->
Every open-sky level is ringed by the overlord's megacity, past the perimeter wall and in front of the landmark.

* `Skyline.build_for` (from `LevelBuilder._build_skyline`, which keeps the ground apron) builds `Skyline.plan(def)`: a near ring of `NEAR_COUNT` towers and a far ring of up to `FAR_COUNT`, each a base box plus 0-2 setback tiers and sometimes an antenna, with a beacon on the top box. Rings are placed by clearance from the floor rectangle (`_place`), not by radius: a shallow bearing on CONVOY's 44 x 380 m floor left 8 m of a 22 m ray gap.
* The landmark (`Landmark.heading_for`) stays framed: no far tower inside `LANDMARK_CLEAR`, near towers inside `LANDMARK_FRAME` capped at `FRAME_H` with no tiers.
* Draws: one MultiMesh for every box (`shaders/skyline_tower.gdshader`: a window grid in metres from the instance scale; `INSTANCE_CUSTOM` carries seed, lit fraction and whether the box has windows), one for the beacons (fog off, blinking together), one for the `SIGN_COUNT` sign panels, plus a Label3D per sign. Shadowless, no collision. The plan is seeded from the level name and floor, so a level always gets the same city.
* `tests/skyline_probe` checks the plan for every open-sky level and the built draws; `tests/landmark_shot` frames it.

## Level Editor
<!-- lat: { "require-code-mention": true } -->
The built-in level editor (`scripts/editor/level_editor.gd`, launched via `--editor`) enables rapid in-engine authoring:
* **Data Format:** Reads and writes plain data `.lvl` files and procedural dictionary profiles.
* **3D Viewport & Gizmos:** Full interactive 3D translation/rotation gizmos for placing obstacles, lights, jump pads, and spawners.
* **One-Click Playtest:** Instant in-editor simulation testing with live player spawn and telemetry verification.

## Transfer Learning

Five levels' own rules can be lent to another: by the campaign map for a replay ([[meta-systems#Transfer Learning]]) and by ARCHON, which remembers them.

`Transfer` (`scripts/systems/transfer.gd`) starts one beside the level's own and announces it after 2.5 s. `RuleBook` (`scripts/systems/rule_book.gd`) holds names, colours, texts and `TAKES`, and loads nothing.

* **What is lent.** The eye (`AttentionHead`), the cold (`ColdFront`), the beat (`Groove`, at `AudioBus.music_bpm` of the level's song), the dark (`EchoSight`) and `Lightness`, a quarter of the gravity for players and robots. `Transfer.make(kind, extent, bpm, heading)` makes any of them, each with a `dismiss()` that puts back what it changed.
* **What fits.** 19 levels take 44 rules between them. Eye and cold need the sky; a front also needs a lee that whoever walks at the warning reaches from every place on a 6 m grid, which left it out of Maple Grove Plaza, the GROK Black-Site, the Hollow and the Sunblind Expanse. The dark goes where no lava is, the low gravity where a roof is. No level is lent the rule it has.
* **Together.** `Transfer.coming` keeps an eye shut while a front is on its way, whichever of the two is the level's own.
* **Changing it:** `RuleBook` must not name a class that loads `EnemyBase`: the map reads it. `Transfer.make` is the one place that starts such a system outside its own level, for `ArchonMemory` too; `GameState.transfer_rule(level)` says which rule a level is being played by. A level whose walls, sky, lava or music change may no longer fit what `TAKES` lends it: `tests/transfer_probe -- levels=<id>` measures it (a lee in reach of every corner, the song's tempo).

## The Gene Pool

Last Stand breeds each wave from the one before it: who hurt the players most has the most children (level `horde`).

`HordeDirector` (`scripts/systems/horde_director.gd`) runs the waves, `GenePool` (`scripts/systems/gene_pool.gd`) keeps score and breeds, and `GeneShow` (`scripts/systems/gene_show.gd`) shows the parents in the lull. A wave has `5 + 2 * wave` points to spend.

* A robot is worth what it took off the players' health, plus 0.2 for each second it lived (60 at most). The best of each kind may breed, the best three kinds do, and 65% of the next wave's points go to their children, 3 to 2 to 1. The rest is new.
* Genes run from -2 to 4: hull is 18% health a step and 6% size, legs 8% speed, trigger 8% off the time between attacks. A child has one a step up and, half the time, another a step down. From 2 up the name says it (QUICK BRUTE), and legs leave a trail, trigger a glow.
* The damage class that did at least 35% of the last wave's work, and more than any other, does 0.6 to the children (`EnemyBase.hide_class`, `DamageMatrix.HIDE`). Grenades, melee and hazards have no class.
* Three parents stand over the supplies for 12 s. One shot takes one of them out of the pool, and its kind out of the whole next wave. The first 0.8 s take no shot, because the last round of the wave is still in the air.
* Every robot has 6% more health per wave and the difficulty's share, through the `_mult`s. It was written to `max_health` before, which every kind sets itself.
* **Changing it:** A robot of the pool gets its genes through the `_mult`s before `add_child` and its looks after `_ready`; a new gene is a row in `STEP` and something a player can see. Making a robot's model bigger goes with `HitShell.grow`, or shots fly through what was added. `DamageMatrix` must not name `GenePool` (a gun would load `EnemyBase`). `tests/horde_probe`.
