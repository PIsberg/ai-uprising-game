# Level System

Levels in **ai-uprising-game** are defined as structured data dictionaries rather than traditional hand-built scenes.

## Procedural Generation

All level geometry, lighting, navigations, hazards, and enemy spawns are generated procedurally at runtime using configuration profiles.

### Level Definitions
<!-- lat: { "require-code-mention": true } -->
Level profiles are stored in `scripts/levels/level_defs.gd` as dictionaries.
* Profiles define boundaries, lighting styles, obstacle layouts, and wave schedules.
* Documentation of dictionary keys can be found in [docs/LEVEL_DEF_KEYS.md](file:///C:/dev/private/ai-uprising-game/docs/LEVEL_DEF_KEYS.md).

### Level Builder
<!-- lat: { "require-code-mention": true } -->
The `level_builder.gd` script consumes level definition dictionaries and generates the 3D level layout, navigation meshes, lights, and enemy spawn locations at load time.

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

## Breakable Cover
<!-- lat: { "require-code-mention": true } -->
Compact cover blocks from the `walls` def key can be shot apart, so a firefight changes the room it is fought in.

* `BreakableCover.qualifies` picks blocks 0.8-4.3 m tall, at most 6 m long, standing on the floor, with no authored point on them and no ramp or platform leaning on them; `why_not` names the reason for the rest. 35 blocks on 13 campaign levels qualify (2026-10-08 census in `tests/breakable_cover_probe`).
* HP is 60 per cubic metre (220-1400). Explosions deal x1.6, boss-weight chassis x2, ordinary enemy rounds x0.3; `EnemyBase.spawn_shockwave_ring` hits every block inside the ring, so slams wreck the arena.
* Two crack stages (66%, 33%), then a shatter: shrapnel (45 at the face, credited to whoever broke it), rubble with no collider, and `LevelBuilder.request_nav_rebake`, a debounced threaded rebake (about 1.3 ms on the main thread) so robots path through the gap.
* Chipping cover never reports a player hit, so accuracy and the AI Director's read stay clean.

## Security Firewalls
<!-- lat: { "require-code-mention": true } -->
The `firewalls` def key places energy sheets across a route that stop the player and nothing else.

* Collision layer 8 (value 128), masked only by the player body in `player.tscn` (mask 129). Layer value 16 is enemy projectiles, so it is the wrong pick.
* Robots, rounds and grenades pass, and the navmesh never sees the sheet, so enemy pathing is unchanged.
* A sheet drops when its relay node (`node`) is shot, or when every task in `opens_on` completes.
* Collision stands 1.5 m above `height`: keep firewalls out of gaps a sky-bridge threads at sheet height.
* `tests/firewall_probe` proves every relay, objective and the exit is reachable without crossing a sheet that cannot be open yet.

## Vision Scanners
<!-- lat: { "require-code-mention": true } -->
The `scanners` def key mounts sweeping surveillance heads that call reinforcements when they see the player.

* Detection needs the player's chest inside the cone, within `reach`, with a clear world-layer ray, held for `detect_time` (0.7 s).
* An alarm hands the authored `alarm` squad to the task reinforcement spawner, then the head tracks the player and cools down. `alarms` caps how often it can fire.
* The head carries a Damageable (80 HP) on the world layer: shooting it out blinds the scanner for good. Robots are never detected.
* A player wearing an adversarial patch is not detected beyond `AdversarialPatch.SCANNER_RANGE` (4 m), see [[player#Adversarial Patch]].
* `tests/scanner_probe` covers detection, wall occlusion and the alarm cap, and checks that every authored alarm squad lands on walkable ground with a route to the spawn.

## Stamping Presses
<!-- lat: { "require-code-mention": true } -->
The `presses` def key builds hydraulic stamping presses: a head that slams a striped footprint once a period and crushes whatever is under it.

* The head cocks for a telegraph (red lamps, glowing lip) before it drops; a player in the footprint at the slam takes `dmg` (45), once, and is shoved out of an open side. Robots are never hurt (traps are for the player; the zone only watches the player layer).
* Pillars stand at the ends of the footprint's long axis and, with the beam, are solid world geometry the navmesh bakes round. The head has no collision, so the footprint stays walkable and nothing wedges in it.
* `phase` (0..1 of a period) staggers a line so the slam travels down it. Pos and size scale with the world; clearance does not.
* The Assembly builds one into the east freight bulkhead's gap and a line of three across the dock lane, so the meltdown run times them.
* `tests/stamp_press_probe` covers the hit, the shove, the crush, the telegraph and the phase, and checks the bulkhead press covers the scaled gap.

## Ziplines
<!-- lat: { "require-code-mention": true } -->
The `ziplines` def key strings a two-way cable between two decks.

* A `ZipLine` stands a pylon at each end (`a`, `b`, points on the decks) with a glowing cable between their heads. Stepping into a station calls `Player.zipline_to` (the convoy's scripted ride) with an anchor 1 m over the other deck: the tether winches the player along and the ride ends on that deck. Jump lets go mid-ride. Ziplines cost no stamina.
* The far station ignores the player until they step off it, so arriving never sends them straight back. Robots do not ride.
* Both ends scale with the world on the ground plane; heights stay authored. Keep the straight line between the stations clear at chest height: the winch pulls in a line.
* TITAN runs one from the east tower roof (off the sky-bridge landing) over the boss floor to the south-west deck. ARCHON runs one from the south tower roof to the south-west deck, clear of the floor where the boss fights (a winch ride into the boss's body would wedge).
* `tests/zipline_probe` rides one both ways without bouncing back, checks robots stay put, every zipline level's ends sit on a tower roof and a deck with a clear line between, and rides each in its built level.

## Fire Vents
<!-- lat: { "require-code-mention": true } -->
The `fire_vents` def key builds floor fire vents: a round grate inside a yellow-and-black hazard ring that erupts a column of flame once a period.

* Every eruption is warned for 1.2 s (`WARN_TIME`): the grate glows from dull red to orange, flames lick up through it, an orange light swells, the ring pulses and it rumbles. The column then burns for 1.2 s (`ERUPT_TIME`).
* While it erupts, the player standing on it takes `dmg` (12) every 0.25 s. Robots are never hurt: traps are for the player. Vents are in the `hazard` group (they count against the "dry" bonus) and have no collision.
* `phase` (0..1 of a period) staggers a row so the eruption rolls across it. Pos scales with the world; `radius` (1.4) and `height` (3.2) stay authored.
* The first vent a player sees warming up, from within 7 m of its ring, teaches the rule once per run through `GameState.teach_once`.
* The Crucible floors both bulkhead gaps with a row of three, a third of a period apart, so the way in and the meltdown run out both cross a row with two vents always cold.
* LAVA WORLD puts one on each recycler walkway (two, half a period apart, on the long east one). On a walkway there is no stepping round a vent, so the player waits at the ring for its cold beat; `radius` 1.5 keeps the ring on the scaled 3.64 m walkway and leaves 0.14 m at the edge.
* `cryo: true` makes a coolant vent: the same beats and damage, but the grate frosts over blue-white and hisses, the blast is white-blue vapour, and it teaches its own line ("CRYO VENT"). MISTRAL's cryo-core puts a row of three across its east gap (radius 1.6 so the row spans the wider 8 m gap), a third of a period apart like the Crucible's.
* `tests/fire_vent_probe` checks the warning lead and look, who burns and when, the hint, the cryo look and hint, the Crucible and MISTRAL gap rows and the LAVA WORLD walkway vents.

## Spawn Nests
<!-- lat: { "require-code-mention": true } -->
`nests` places brood pods (`SpawnNest`, built by `_build_nests`) that keep a fight coming until they are destroyed.

* Awake only while the player is within `WAKE_RANGE`; every `INTERVAL` it adds an `EnemySpawner` beside itself, so each arrival gets the warp telegraph. `EnemySpawner.spawned` is how it tracks its own robots, and arrivals still in their telegraph (`_pending`) count toward `MAX_ALIVE`.
* `HEALTH` worth of damage destroys it (`BONUS`, NEST DESTROYED toast); nothing it already hatched dies with it.
* The Hollow (alien): two skitter nests in the far quadrants beyond the acid channels. `tests/spawn_nest_probe`.

## Crosswinds
<!-- lat: { "require-code-mention": true } -->
`wind` boxes (`WindZone`, built by `_build_wind`) gust across walkways on a fixed cycle.

* `_phase_at` splits each `period` into CALM, WARN (`warn` s) and GUST (`gust` s); the windsocks (`_socks`) droop, flutter and stand out, and streaks run during WARN and GUST.
* During a GUST a player inside (`contains`) gets `Player.wind_velocity` set to `dir * speed`; the player applies it after `move_and_slide` as a `move_and_collide`, times `WIND_BRACE` when crouched on the floor, then clears it. It never enters the controller's velocity, so walking against it still makes headway.
* Water World: one across each SCRAM gantry, a third of a period apart. `tests/wind_probe`.

## Signal Hunt
<!-- lat: { "require-code-mention": true } -->
The `trace_signal` task hides its target (`SignalTransmitter`, activated in `_activate_task`): the player finds it by ear and by a meter instead of a waypoint.

* Hidden, it is not in the `objective` group, so neither the waypoint nor the radar shows it. It pings positionally (`broadcast_blip`) every `_interval(bars)` seconds, faster and higher as the player closes in, and the task label ends in a five-bar SIGNAL meter (`bars_for`, `BAR_RANGES`). A bar change clamps the pending ping, so stepping closer is heard at once.
* The player within `REVEAL_RANGE` with line of sight, or any damage, calls `reveal`: the aerial telescopes up under a red beacon, it joins `objective`, and `revealed` spawns the task's `alarm` squads (scaled like `reinforce`). `HEALTH` damage destroys it and completes the task.
* The Hollow (alien): the contact beacon is cloaked until its emitter in the far north-east quadrant is destroyed (`destroy_core` `after: signal`). `tests/signal_hunt_probe`.

## Honeypots
<!-- lat: { "require-code-mention": true } -->
`honeypots` places bait supplies (`HoneypotCache`, built by `_build_honeypots`) that look like a health pack or ammo box.

* The disguise is every visual child of the real pickup scene (`Mesh`, `GroundRing`, `Light`), moved under its own pivot; the `Area3D` is discarded, so it can never be collected. The tell is a red tear every `GLITCH_MIN`..`GLITCH_MAX` seconds.
* The player within `SPRING_RANGE` springs it: `SPRING_DAMAGE` and `count` `squad` robots through `EnemySpawner`s on a `RING_RADIUS` ring. Any damage before that defuses it (`DEFUSE_BONUS`) and drops the real pickup.
* MISTRAL: a health bait on the west-annex detour (skitters) and an ammo bait on the lab's north side (androids). `tests/honeypot_probe`.

## Low-Gravity Fields
<!-- lat: { "require-code-mention": true } -->
`low_grav` columns lower gravity for whatever stands in them (`LowGravField`, built by `_build_low_grav`).

* `Player.gravity_scale` and `EnemyBase.gravity_scale` multiply gravity in each body's own `_apply_gravity`, except while launched (`_launch_t > 0`), so jump-pad and bumper arcs land where they were solved. Flyers override `_apply_gravity` and are unaffected.
* The field polls the player and the `enemy` group each tick, sets `gravity_scale` on bodies that enter its column and restores 1.0 only on bodies it set (`_held`).
* The Hollow (alien): a 0.3 g rift at the foot of the SW vantage deck; a plain jump (3.9 m) reaches the deck (3.2 m). `tests/low_grav_probe`, `tests/low_grav_shot`.

## Sentry Turrets
<!-- lat: { "require-code-mention": true } -->
`turrets` places site-defence guns (`SentryTurret`, built by `_build_turrets`) that a player can beat three ways.

* Hostile: it only engages the player, inside `RANGE` and beyond `DEAD_ZONE`, with a world-layer line of sight. `LOCK_TIME` of laser before every burst, then `BURST` rounds `SHOT_GAP` apart and `BURST_GAP` of rest.
* Hack: standing within `HACK_RANGE` accrues `hack_t` (ebbing at half speed outside it). At `HACK_SECONDS` it is `ALLIED` for `ALLY_TIME`: it targets the nearest unhijacked robot it can see, crediting the player, then `BURNT`. `_aim_point` locks a robot at its body (`Projectile.homing_point`, its collider's centre) and the player at origin + 1.1 m: the OVERSEER's hull is 6.5 m over its origin (#575).
* `emp_disable` stuns it (it sits on layer 4 as well as 1, so the EMP burst query finds it); its `Damageable` (`HEALTH`) kills it.
* GROK black site: one on the spawn-side approach, one in the escape corridor between the kill team's drops. Desert (Relay 7): two on the approach to the relay mast. `tests/sentry_turret_probe`, `tests/sentry_turret_shot`.

## Lockdowns
<!-- lat: { "require-code-mention": true } -->
An open building's `lockdown` entry turns the house into a trap room (`LockdownZone`, built by `_build_lockdown`).

* The door is a `FirewallBarrier` built with `starts_open` (dropped) and `quiet` (no FIREWALL BREACHED toast); `raise()` brings it back. Like any firewall it stops only the player, so the robots warping in are not shut out.
* The zone seals when the player's feet are inside its interior box (`half`), SEAL_WARN after the LOCKDOWN toast. Each wave is spawned through `EnemySpawner`s parented to the zone; their `spawned` signal is how the zone tracks exactly its own robots, and a wave advances only when they are all down (the level's own trigger spawns waking nearby do not count).
* Releases: clearing (`BONUS` score, the safe's supplies), a player death (re-arms after `REARM`), and `max_lock` seconds sealed. Unarrived spawners are freed on release.
* Maple Grove Estates (suburb): the SE open shell, two waves over both floors. `tests/lockdown_probe`, `tests/lockdown_shot`.

## Crumbling Slabs
<!-- lat: { "require-code-mention": true } -->
`crumble_tiles` lines are stepping-stone shortcuts over a hazard bed (`CrumbleTile`, built by `_build_crumble_tiles`).

* A slab is a `StaticBody3D` on layer 1 whose origin is the top face's centre. It watches the player's feet (no Area3D): over the footprint and within `FEET_ABOVE` of the top starts CRACKING, and `HOLD` s later the collision shape is disabled and the visual sinks.
* `GONE_TIME` later it reforms over `REFORM_TIME`, never while the player is in its column (both the start and the end of the reform check).
* The warning is a hue and width change (`_heat`: amber to white-hot, cracks thickening, the slab body glowing), not brightness: the crack material is unshaded, so emission energy did nothing.
* Slabs are children of the level root, not the navmesh region, so robots never path over them; they never crack for robots either.
* Vulcan Forge (lava_world): five slabs across the NW pool from the spawn island to the hub's west edge. `tests/crumble_tile_probe`, `tests/crumble_tile_shot`.

## Pendulum Blades
<!-- lat: { "require-code-mention": true } -->
The `pendulums` def key stands a gantry across a walkway with a toothed blade swinging across the path under it.

* Two posts `width` apart (across the path, `path` "z" or "x"), a crossbeam 4 m up, an arm 3.25 m long, a 0.75 m blade swinging 70 degrees either side once every `period` (2.6 s). Through the bottom of the swing it sweeps the whole walkway at body height, so there is no lane round it: you time it.
* The gantry says when. A big sign on the crossbeam reads GO (green) when the blade will not reach the player's spot across the walkway, at standing height, for the next `LOOKAHEAD` (0.5 s), and WAIT (red) when it will; the lamps on both posts match. A striped band marks the cut on the floor. The lookahead is what makes GO safe for a player who turns up late in a window, not just at its start.
* A blade that catches the player costs `damage` (30) and throws them along the path. Robots are not hit. The first gantry a player walks up to teaches the rule once per run.
* Position and `width` scale with the world (the walkway does); pivot height and arm stay authored. No collision; in the `hazard` group.
* LAVA WORLD stands two on the long west walkway and one on the south walkway of its outer ring, their posts in the slag either side.
* `tests/pendulum_blade_probe` checks there is no safe lane, the sign, a hit and its shove, 20 careful crossings on GO without a hit (and 7 hits with the lookahead off), a careless walker getting hit, the hint and the LAVA WORLD placement.

## Shock Floors
<!-- lat: { "require-code-mention": true } -->
The `shock_floors` def key lays an electrified tile floor that arcs in a pattern.

* A grid of `cells` tiles, `cell` metres square. `pattern` "checker" splits them into the two colours of a chessboard, so every tile's four neighbours are in the other group; "rows" makes one group per row, a wave. The groups take turns: a group glows for `WARN_TIME` (0.9 s), then arcs for `ZAP_TIME` (0.7 s).
* The read is one rule: a glowing tile is about to arc, a dark tile is safe. A glowing tile has a dim pulsing fill and a border that thickens as it charges; an arcing one turns electric blue with white crackle and throws bolts up off it. Every tile's outline is lit at all times, so the floor reads before it does anything.
* Feet on an arcing tile (within 0.35 m of it) take `dmg` (12) every 0.3 s; a jump clears it. Robots are not hurt, so robots placed near a floor do not die before the player arrives. The first floor a player walks up to teaches the rule once per run.
* Position and `cell` scale with the world. No collision; in the `hazard` group.
* The Neon Arcade lays a 4 x 2 checker just inside its north gap, from the bulkhead's inner face, so coming in from the spawn you cross it. Its two x = +-7 lane strips stop short of it (34 long, not 40): a cyan strip through it read as part of it.
* `tests/shock_floor_probe` checks the turns and warning lead, the checker's dark neighbours, who is hit and when (standing, mid-jump, off the floor, robots), the hint and the Neon placement.

## Floor Saws
<!-- lat: { "require-code-mention": true } -->
The `saws` def key builds floor saws: a spinning blade that runs a slot in the floor from `a` to `b` and back, for ever.

* The lane either side of the slot (`LANE_HALF`, 0.55 m) is painted in hazard stripes, and the stripes are the danger. A blade passing a body in the lane cuts it: the player takes `dmg` (25), once per 0.7 s, and is thrown out of the lane to their side. Robots are never cut: traps are for the player.
* It is jumpable: the blade's top is 0.85 m up (`BLADE_TOP`), under a jump's 1.17 m apex. Stepping out of the stripes also clears it.
* It is always telegraphed: the blade is out of the slot and whines, the end lamp it runs toward blinks red, and a player standing in its lane gets a blip and a flash of the stripes `WARN_LEAD` (0.7 s) before it reaches them, once per approach. The first saw a player walks up to (within 6 m of the lane) teaches the rule once per run through `GameState.teach_once`.
* `speed` (4.5 m/s), `pause` (0.5 s at each end) and `phase` (0..1 of a round trip). Both ends scale with the world. No collision; in the `hazard` group.
* The Assembly guards its north entry gap with two slots, one either side of the bulkhead, running opposite ways; each blade reaches to 0.5 m of the gap's edges, too narrow to slip past.
* The suburb (Maple Grove) runs two slots across its canal bridge's deck (the low crossing), half a round trip apart; each blade cuts to within a body's radius of both deck edges, so there is no sneaking along the rail, and the tower sky-bridge stays the safe high road. A saw's `a` and `b` carry the deck's height (y is authored).
* `tests/floor_saw_probe` checks the travel, cuts and warning lead, the jump and the step-out, the shove, robots, the hint, the Assembly slots and the suburb bridge slots.

## Laser Sweeps
<!-- lat: { "require-code-mention": true } -->
The `laser_sweeps` def key builds a rotating laser fence: beams spinning round a centre at fixed heights.

* Default beams: one at 0.45 m (jump it) and one at 1.35 m (crouch or slide under it: the player stands 1.8 m, crouches 1.0 m). A beam touching the player's capsule hurts (`damage`, once per pass per beam); robots are never hit.
* Each beam shows how to beat it: under 0.9 m it is a jump beam (amber, a JUMP tag riding over it), at or over 0.9 m a duck beam (red, a DUCK tag riding under it). A beam about to reach a player inside its reach blips (high pitch for jump, low for duck) and flashes its tag `WARN_LEAD` (0.6 s) ahead, once per pass. The first fence a player walks up to (within 4 m of its reach) teaches the rule once per run through `GameState.teach_once`.
* Each beam is raycast against the world every tick and stops at the first wall, so cover still covers. `inner` starts the beams clear of what they spin round; `post: false` hides the emitter post when a core is the emitter.
* `wakes_on` / `stops_on` take task ids (listened to through `GameState.tasks_changed`). Position scales with the world; radius and heights stay authored.
* GROK's mainframe sweeps the room round it from the moment its enforcer (HVT) dies until the core is destroyed. The CLAUDE vault spins one round its decrypt zone from the keycard to the end of the decryption, so the 12 s hold is held over the beams.
* `tests/laser_sweep_probe` checks stand/crouch against the high beam, floor/jump against the low one, the colours, tags, warning lead and teach toast, a wall stopping a beam, `stops_on`, and GROK's and CLAUDE's placement.

## Laser Gates
<!-- lat: { "require-code-mention": true } -->
The `laser_gates` def key strings a laser hurdle across a gap: a knee beam (0.45 m, jump it) and a chest beam (1.35 m, duck under it) between two posts, only one live at a time.

* The beams swap every half `period` (3.2 s). The beam about to light flickers for `WARN_TIME` (0.7 s) first, so the player sees which move is coming. The live beam is drawn solid in the Laser Sweeps colours (amber to jump, red to duck) with its JUMP / DUCK tag over the middle of the gap; a flickering or dark beam never hurts.
* Touching the live beam costs `damage` (15), once per 0.5 s. Robots are never hit. The first gate a player walks up to teaches the rule once per run.
* `axis` is the world axis the beams run along; `phase` (0..1 of a period) offsets gates. Position and `width` scale with the world; heights stay authored.
* Skybridge Uplink strings one across each blast door (the z = -16 and z = 16 gaps), half a period apart, so the two doors never match.
* Gemini (campaign slot 3) strings the campaign's first one across its roofed conduit's mouth, slower than any later gate (period 4.4 s, each beam lit 2.2 s), so the JUMP / DUCK read is learned before the vault and the uplink ask for it at speed.
* `tests/laser_gate_probe` checks the alternation and flicker lead, the tags, who is hit standing, crouched and mid-jump, the hint, the Uplink placement, and that the campaign's first gate is Gemini's, its slowest, spanning the conduit's mouth.

## Bumpers
<!-- lat: { "require-code-mention": true } -->
The `bumpers` def key places pinball bumpers: low orange domes that throw whoever steps on them onto a ring drawn on the floor at `to`.

* A `Bumper` (an `Area3D` on the player and enemy layers) polls the bodies standing on it every tick and throws the player (`Player.launch`) or a robot (`EnemyBase.launch`) on the jump pad's solved arc (`JumpPad.solve`), 0.5 m higher. A body standing off the pad's centre lands the same offset from the ring. The same body is not thrown again for 0.8 s.
* Robots are thrown too, so one chasing you over a bumper follows you over: `EnemyBase.launch` flies it ballistically with its own movement paused until it lands (`is_launched`). Flyers (a `hover_height`) and boss chassis (500+ authored HP) are never thrown, nor a robot already in the air. Nothing is hurt.
* It reads at a glance: chevrons on the dome point at the ring, the ring glows where you will land, the dome squashes and pops when it fires, and the first bumper a player walks up to teaches it once per run.
* Unlike a jump pad (player only, aimed at a deck), a bumper is a floor-to-floor throw for everyone. Both ends scale with the world.
* The Neon Arcade has two, each throwing over one of the floor's energy conduits onto a ring on the far side.
* `tests/bumper_probe` checks the player and a grounded robot land on the ring, the robot unhurt and back under its AI, a flyer is not thrown, the ring, the hint, and that Neon's bumpers throw across a conduit and stand clear of conduits, cabinets and jump pads.

## Jump Pads
<!-- lat: { "require-code-mention": true } -->
The `jump_pads` def key places launch pads that throw the player onto a deck.

* A `JumpPad` (an `Area3D` on the player layer) solves a ballistic arc from where the player stands to `to`, topping out 2 m above the higher end or at `max_apex`, and hands it to `Player.launch`. Robots are not launched.
* Indoors the builder caps every arc under the room's ceiling with head room (`room_h - 2.0`, the same room height `_build_geometry` uses).
* Both ends scale with the world on the ground plane; heights stay authored. Aim `to` at the deck's real surface (a tower roof is at the tower's height, not its stair top).
* NEON ARCADE has three: floor to the north balcony, floor to the west deck, and a long throw onto the tower roof. ALIEN (open sky, no cap) has two bounce pods from the crater floor onto its two tower roofs.
* `tests/jump_pad_probe` checks a pad lands on its deck, a capped arc stays under its cap, robots stay down, every pad level's pads aim at decks (and clear the ceiling indoors), and a ride from each pad in each built level lands on target.

## Ladle Cranes
<!-- lat: { "require-code-mention": true } -->
The `ladle_crane` def key builds an overhead bridge crane that hunts the player with a ladle of molten metal.

* It rides two runway rails under the roof across its coverage (`span_x` by `span_z`, scaled with the world; rail `height` authored). A player inside the coverage (or within 3 m of it) is followed; outside it the crane waits.
* Each pour is telegraphed: the ladle stops over the player, a red ring pulses on the floor and the ladle tilts for 1.4 s. Then a molten pool (a recoloured `LavaHazard` with the amber hazard border, burns the player only) lies there for 6 s. One pour every `period` s.
* Keep the coverage clear of towers, sky-bridges and tall hero pieces: the ladle hangs 4.2 m under the rails.
* A player's shot tips it (`LadleCrane.tip`; the ladle is a `shot_panel` on layer 4): it pours 0.28 s later where it hangs, 130 damage to each robot under it, and is full again after 4 s. A pour that no player tipped hurts no robot. `hoist` pulls the ladle up to the rails, out of the way of something tall.
* The Crucible's crane covers the east half of the foundry floor, from the second forge ring to the pour-gate.
* `tests/ladle_crane_probe` checks it hunts, telegraphs 1.0+ s, pours on the player, the pool burns the player but not a robot in it (the pour sets `melts_robots = false`: a trap set for the player, unlike a level's beds, see [[level-system#Hazards and Objectives]]) and cools away, it never pours outside its coverage, and that the Crucible coverage holds ring 2 and the escape while the ladle clears both towers by 2 m.

## Conveyor Belts
<!-- lat: { "require-code-mention": true } -->
The `conveyors` def key lays factory belts that carry whatever stands on them, the player and robots alike.

* A `StaticBody3D` whose `constant_linear_velocity` is `dir` times `speed`: it never moves, and every `CharacterBody3D` standing on it takes the floor's velocity in `move_and_slide`. A robot walking against it loses that much ground.
* 6 cm proud of the floor, so the navmesh steps onto it; chevrons scroll the way it runs.
* Pos and footprint scale with the world; speed and direction do not.
* The Assembly runs one east through the east freight bulkhead's gap, under its press, so riding it speeds the meltdown run but sets your beat under the press.
* `tests/conveyor_probe` checks the player and an idle robot are carried at the belt's speed, a robot beside it is not, and the Assembly belt passes under the bulkhead press heading for the dock.

## Cargo Lifts
<!-- lat: { "require-code-mention": true } -->
The `lifts` def key builds an open cargo lift: a car on a four-post shaft between its own height and `top`.

* The car is a moving `AnimatableBody3D` on the world layer, so the player stands on it and rides with it. Stand on it for 0.6 s and it carries you to the other landing; stand by a landing it is not at and it comes to you. It waits where it stops.
* The navmesh cannot see the link, so robots never use a lift: a deck reached only by one is the player's. `tests/hazard_layout_probe` counts a goal past a lift as reached when the navmesh reaches the lift's bottom landing from the spawn and the goal from its top.
* Pos and footprint scale with the world; heights (`pos.y`, `top`) stay authored, like platform heights.
* LAVA WORLD stands one on the NE island, up to the ladle gantry 8 m over the NE pool. WATER WORLD stands one on PUMP B, up to the pump crane cab 8 m over the water, the one dry place besides the reactor cap when the tide surge floods the low tier.
* `tests/cargo_lift_probe` rides it up, calls it back down, checks the car is solid ground at both ends, and checks each sea level's lift lands flush at both ends beside a deck nothing else reaches, at least 1 m above any flood its level raises.

## Horizon Walkers
<!-- lat: { "require-code-mention": true } -->
Every open-sky level with a landmark gets a colossal war machine walking its horizon (`HorizonWalker.build_for`, from `_build_landmark`).

* The WARMECH chassis (`quaternius_mech_armed.glb`) at `SCALE` (75, about 195 m) on a ring `RING_PAST_FLOOR` (330 m) past the floor, beyond Skyline's far ring, striding round the arena at `STRIDE_SPEED` with its walk clip slowed to `ANIM_SPEED`, facing along its path (`point_at`, `tick`). A far-off `mech_step` thud every `STEP_EVERY`.
* Two fog-free red eyes placed every frame from the rig's `Head` bone, `EYE_FWD` ahead along the walker's facing (`head_position`, `_place_eyes`): the bone's own axes are the rig's. Night skies (env `stars`) add a searchlight cone from the head down toward the arena.
* The body takes the level's fog (a silhouette in haze); no collision or shadows. LOW skips it. `tests/horizon_walker_probe`; `tests/horizon_walker_shot` (`--close` frames it from 300 m).

## Route Gates
<!-- lat: { "require-code-mention": true } -->
The `gates` def key walls the arena into rooms: each gate is a full-height wall with one gap (`_build_gates`), so the route serpentines instead of running straight to the exit.

* A gate runs wall to wall unless an earlier-listed gate crosses it: it stops there (`LevelBuilder.gate_span`). Two full-span gates that cross seal the quadrant neither gap opens into; 14 levels had such floor, 120 to 868 m2 each.
* Stopping the later gate hands that floor to the room beside it as a dead end, so no gap is bypassed. `"through": true` keeps a gate's full span.
* Each pocket that opens gets a cache (`LevelDefs.gate_pockets`, `_with_pocket_caches` in `get_def`): a supply, two crates and an amber floor strip, 23 across the 14 levels; `"pocket_caches": false` opts out (`tests/pocket_cache_probe`). They are not all alike (`pocket_plan`): 13 are plain, 4 are baited (a honeypot in the supply's place, on the second pocket of a level after mistral) and 6 are guarded (both supplies and a sentry turret, in a pocket of 400 m2 or more after grok), so no pocket uses a mechanic before the level that introduces it.
* `tests/sealed_floor_probe` builds every gated level: no cut-off ground floor of 100 m2 or more, and the navmesh route to the exit crosses each gate through its gap. `tests/sealed_floor_sweep` reports cut-off floor on any level.

## CAPTCHA Gates
<!-- lat: { "require-code-mention": true } -->
A `gates` entry with `"captcha": true` gets a CAPTCHA checkpoint in its gap (`CaptchaGate.build` from `_build_gates`): an arch and a "[ ] I'm not a robot" panel.

* The sensor (an Area3D, mask player + enemies, `SENSE_H` tall) holds each ground robot the first time it enters: `CaptchaGate.challenge` sets `_emp_t` to `HOLD_TIME` (the EMP path, inert, no EMP sparks), floats a `captcha` reasoning trace and a "SELECT ALL SQUARES WITH ..." prompt whose grid re-rolls every `GRID_STEP`, and marks it `captcha_passed` so no gate holds it again.
* Robots whose origin is more than `FLY_H` over the gate floor are flying and pass; robots big enough to resist a hijack (`HIJACK_BOSS_HP`) wave through as a VERIFIED ACCOUNT. The player ticks the box for `BOX_TIME`.
* On GEMINI, GROK and MISTRAL (one gate each). `tests/captcha_probe` builds each level and checks the gate sits in a clear gap between gate walls.

## Prompt Injection Terminals
<!-- lat: { "require-code-mention": true } -->
The `injectors` def key places one-use consoles that jailbreak the robots around them.

* Standing in its zone types `PROMPT` over `USE_TIME` (1.5 s); stepping off backspaces it at 0.8x. Complete, it calls `EnemyBase.jailbreak(JAILBREAK_TIME)` on every robot within `RADIUS` (26 m), then reads PATCHED for good.
* `jailbreak` rides the EMP path (`_emp_t`: no perception, AI or attacks) plus `_jailbreak_t`, which spins the body and floats a `jailbreak` reasoning trace. Chassis that resist a hijack (`HIJACK_BOSS_HP`) only take `BOSS_STUN`.
* `pos` scales with the arena. `tests/injector_probe` builds each authored level and checks the terminal stands on clear floor.

## Reward Rewrite Consoles
<!-- lat: { "require-code-mention": true } -->
The `rewriters` def key places one-use consoles that rewrite the nearby robots' reward function, which they then optimise literally.

* Standing in its zone shows the current line (`RewardRewriter.LINES`); interact cycles `shots`, `huddle` and `kills` and restarts the upload. `UPLOAD_TIME` (2.5 s) on one line uploads it to every non-boss robot within `RADIUS` (26 m) for `REWRITE_TIME` (12 s), then the console reads PATCHED.
* `shots` and `huddle` set `EnemyBase.reward_hack`, which `_physics_process` routes to `_reward_process`: stand and fire harmless tracers into the sky, or walk to `reward_goal`, the squad's centroid the console refreshes every 0.5 s. `kills` calls `EnemyBase.mislabel` on the squad ([[enemies#Collisions and Hijacking]]), so they target and damage each other.
* The console owns the clock and calls `reward_hack_clear` / `clear_mislabel` at the end. `pos` scales with the arena. `tests/reward_rewrite_probe` builds SUBLEVEL and WATER WORLD and checks each console stands on clear floor.
## Escape Countdown
<!-- lat: { "require-code-mention": true } -->
An `escape` task turns a level's last stage into a timed run: the purge clock starts when the stage goes live.

* Stepping into the extraction ring (an `EscapeZone`, a `HoldZone` subclass) completes the task, which unlocks the exit portal.
* After the clock runs out, a player outside the ring takes `purge_dps` per second, so a late run still lands if there is health to spend.
* The remaining seconds live in the task label (`GameState.relabel_task`): a progress meter would read as counting up.
* Death restarts the clock in full: checkpoint respawn is in place (no reload) back at the last objective, so an expired clock would be a death loop.
* Never pair it with `kill_all`: an unwoken trigger-gated enemy would keep the exit sealed while the purge burns.
* `tests/escape_probe` checks the clock, the purge and extraction, and that every authored route runs inside 60% of its clock at sprint speed.

## Bonus Objectives
<!-- lat: { "require-code-mention": true } -->
A level's `bonus` is an optional challenge that pays extra score (`BonusObjective`). It never touches the exit lock.

* It lives in `GameState.level_bonus`, not `level_tasks`, so a lost bonus cannot seal a level and the mission-arc and task probes never see it.
* It stays live until the level's tasks are all done (won, `score` paid once) or the player breaks its rule (lost for the rest of the level; a death does not give it back).
* Kinds: `ghost` (trip no vision-scanner alarm, on the five scanner levels), `dry` (take no damage from a hazard bed, floods included, on the six levels where hazards are central) and `deathless` (finish without dying, +750, on the three boss levels).
* The HUD appends it to the checklist: ★ live, ✔ won, ✖ lost. Winning or losing it toasts, and the level-complete debrief lists the result on its HIGHLIGHTS line.
* `tests/bonus_objective_probe` covers winning, paying once, losing for good, the exit staying open, a non-hazard hit as the control for `dry`, the authoring rules (ghost needs scanners, dry needs beds) and the hooks on built levels.

## Jam-Shielded Relays
<!-- lat: { "require-code-mention": true } -->
A `destroy_core` task with `jam_shielded` is immune until one of the player's jam zones covers it, the same rule as a hive unit's shield (`ObjectiveCore.jam_shielded`).

* A JamZone only detects the enemy layer and a core sits on the world layer, so the core measures its own distance to live `jam_zone` nodes each frame and toggles `Damageable.invulnerable`.
* A hit on the closed shield flares the bubble and teaches the move once ("plant a jam beacon on it").
* Only author it on a level with a `jammer` def, or the core can never die. Relay Node 9 (hivemind) stages the HIVE PRIME behind two of them and [[level-system#The Colony]].
* `tests/jam_relay_probe` covers the shield rules against an unshielded control, the jammer invariant, and the staged PRIME on the built level.

## Time Slip
<!-- lat: { "require-code-mention": true } -->
A level with a `time_slip` def exists at two times, NOW and 03:13, and the player swaps between them where they stand (`TimeSlip`, `scripts/systems/time_slip.gd`).

* **The other time is frozen.** `claim(node, epoch)` gives a node to one time; the time you are not in is hidden with its processing off, which also takes its bodies out of physics. Unclaimed nodes are in both. After `arm()`, whatever enters the scene belongs to the time it appeared in.
* **Robots live in NOW.** A robot leaves through `EnemyBase.phase_out()` (group `enemy_phased` instead of `enemy`) and returns through `phase_in(delay)`, which holds its fire 0.6 s. Anything that counts living robots must count `enemy_phased` too, as the portal does.
* **The navmesh is NOW's alone.** Solids of 03:13 stay outside the navigation region.
* **The clock:** 30 s at 03:13, back at 2 s per second in NOW, minus 5 s per cradle. At zero the player is thrown to where they slipped in, the key is dead for 4 s and the two nearest sleeping spawners wake.
* **Refusals:** a slip into a solid moves the player up to 1 m or is refused; a slip onto NOW's melt is refused.
* **Cradles:** a `SleeperCradle` at 03:13 is linked to its present self's spawner. Breaking it frees the spawner, or destroys the robot on return. All of them broken emits `GameState.paradox`.
* **Co-op:** both players slip or neither does, and each half of the screen has its own clock and says whose spot is blocked. A downed partner is moved up to 6 m clear, so they never hold the other back. 03:14 returns each player to where they slipped in.
* **Flash Intensity** scales the full-screen flash and the warning strobe (2.4 a second at most). At 0 the new time fades up from dark over 0.55 s and the warning is a steady glow.
* **Collapse:** once `collapse_on` completes the level flips every 4.5 s with 1.2 s of warning, and the key does nothing.
* Skirmish events are off on such a level (`GameState._events_allowed_here`), and the slip takes the ADVERSARIAL PATCH's key.
* `tests/time_slip_probe` covers the rules on a bare stage; `tests/restore_level_probe` that Restore Point 03:13 needs both times, that every sleeper can be reached and that the run out fits its clock; `tests/time_slip_shot` (windowed) films it.
* **Changing it:** A new builder pass that dresses the ruin goes through `_now_only`, or it shows at 03:13 too.

## The Air Gap
<!-- lat: { "require-code-mention": true } -->
A level with a `desk` def is one desk at 1:100 (level `airgap`, `scripts/levels/desk_set.gd`): the player is 1.8 cm tall and one metre is one centimetre.

* **The stage is code.** `DeskSet` builds the desk, the PC and its inside, monitor, keyboard, mouse, mug, books and lamp under the navigation region. `LevelBuilder._build_geometry` returns early for it and `_dress` skips the passes that dress floors and walls.
* **The keyboard** (`GiantKeyboard`, task `type_keys`): a landing at 4.2 m/s or more presses the key under the feet, a step does not. A wrong key takes the last letter back and calls the `typo` squad once per 6 s. The caps only look pressed: moving collision under standing feet dropped the player through.
* **The password** comes from the def's pool and stands on a sticky note on the mug. The task asks for the note until a player has it in view. A death keeps the password, a cleared level changes it.
* **The mouse** (`GiantMouse`, task `click`) runs a figure eight; the monitor's cursor (`DeskMonitor`) reads the same curve, not the body's position, which is a tick late on a synced body. GRANT is under it about 2 s in every 16.
* **The hand** (`NightShift`) sleeps until the login. A ring follows a player in the open, stops, and the hand lands there; every third attack is a sweep along a lane, broken by anything solid. A roof hides players, robots under it die with credit (`note_environmental_kill("hand")`), and 520 damage sends it away for 16 s, as long as the cursor takes to come round.
* **The run out:** the `copy` task tips the mug, the escape's flood covers the desk, and `DeskSet.STONES` stand clear of it. Sweeps are off then, since the bricks are the only dry lane, and the ring gives 1.3 times as long.
* **Falling off** costs 20 health and puts the player back where they last stood; robots that go over are destroyed.
* `tests/desk_controls_probe` and `tests/night_shift_probe` cover the rules; `tests/airgap_level_probe` plays the mission on foot; `tests/airgap_shot` (windowed) films it.
* **Changing it:** A new builder pass that dresses floors or walls goes through `_dress`, or it litters the desk.

## The Training Loop
<!-- lat: { "require-code-mention": true } -->
A level with a `school` def (level `school`) is played with who you were an epoch ago: `EpochLoop` starts a room over and a `Pupil` lives your last go beside you.

* **An epoch** ends on the bell (the ADVERSARIAL PATCH's key), when the room's clock runs out, when somebody goes down or when a question is answered. Everybody is back on the pad with full health and at least three magazines a gun, `Room.reset` puts doors and targets back, and the room's own robots come in again on the same spots (`EnemySpawner.plain`: no elites, no nemesis). Robots of a second epoch pay 10 points at most and drop nothing.
* **The tape** (`LifeTape`) holds feet, aim and height per physics tick, every `Weapon.fired` and every `threw` of the player. A room keeps its last 3 to 6 epochs, one tape per player.
* **A lesson:** pupils are in group `player_phantom`, so robots shoot at them, for 0.35 of the damage. Their rounds hit robots within 8 degrees of the line and targets, never a player. The players' health has a floor of 1: down only ends the epoch, and ADRENALINE stays off.
* **The exam** (`Room.live`): pupils stand on the robots' layer, can be broken, and fire at whoever is on the line, 9 damage, drawn 30 ticks ahead. Going down is a normal death; the same epoch starts again.
* **The rooms** (`scripts/levels/school_hall.gd`): a door open only while a body stands on a plate (the one in the yard, whose plate you are shot off, waits 1.5 s more, less than the 2.0 s it takes to run there); two hands that stay up 2.0 s after a hit with a pane of glass between them; the `Invigilator`, which takes the first body it sees and keeps it until it is down or 1 s out of sight, or whoever shoots it; five questions that count the player's own rounds only, 420 damage each.
* **The file:** the blackboards print `AIDirector.dossier`. The task `burn` ends in `AIDirector.burn_dossier`: the dossier and this level's read are gone, countermeasures with them, and the next greetings say so. `GameState.quick_study` fires for 14 epochs or fewer.
* `BoxSet` is the box stage it shares with `DarkHall`, `SplitClock` the clock and wipe it shares with `TimeSlip`. Skirmish events are off.
* `tests/epoch_loop_probe` covers the rules on a bare floor, `tests/school_level_probe` plays the school on foot, `tests/school_shot` (windowed) films it.
* **Changing it:** The tape is all a pupil knows: a new way for the player to hurt something has to end up on it, or a pupil does not do it. What a room must put back goes into its `Room.reset`, and its robots come from the def's `school` entry, not from `enemies`, so every epoch gets the same ones.

## The Hall of Solved Games
<!-- lat: { "require-code-mention": true } -->
A level with a `museum` def (level `museum`) is a museum of the games machines have won, built by `MuseumHall`; in each hall the machine plays the player at its own game.

* **The rules** (`ChessRules`): static, no nodes. Squares are (file, rank); white is the player, who goes up the ranks. `men` holds the black pieces only, `people` the square and form of every player on the board. `ranked` weighs every black move one deep: a capture of a person first, then the king's safety, what hangs, and how near it gets to them. It costs about 1 ms.
* **The board** (`DeepBlue`): 8 x 8 squares of 5 m, 13 pieces. A game begins with a step on the board. Every 4.6 / 3.5 / 2.9 s by difficulty it moves, and shows where 1.7 / 1.35 / 1.1 s ahead; both times 0.72 once the king is under half or five are left. A piece strikes whoever it passes through or lands on, once.
* **Yours:** `forms` is what each player moves like (a pawn first), `reach` the squares they attack. A `ChessPiece` asks `may_take(piece, source)` about every hit, so whatever hurts it has to name the player as its source. A captured officer hands on its form; the last rank makes a pawn a queen, on both sides.
* **One to a square:** beside a black piece a player attacks nothing and is shoved off after 0.7 s, or its square would be the one place no black move goes to.
* **The end:** the king's health or a mate. `GameState.checkmate` and `promoted` feed the achievements. While a game is on, `DeepBlue` is in group `holds_events`.
* The pieces are turned from outlines (`ChessPiece.TURNED`), which the HUD draws too (`outline_of`). They are bodies on layer 1 in group `shot_panel`, and no robots.
* `tests/chess_rules_probe`, `tests/deep_blue_probe` and `tests/museum_level_probe` cover it, `tests/deep_blue_playtest` measures a game, `tests/museum_shot` (windowed) films it.
* **Changing it:** What a game costs is measured by `tests/deep_blue_playtest` with `--fixed-fps 60` (`-- blind` ignores the board): run it after changing `PERIOD`, `NOTICE`, `BITE` or `HEALTH`.

### Breakout, 2013
The second game of the museum: a hall of 40 x 54 m seen from inside, a ball the player pushes with shots, and a paddle that learns.

* **The mind** (`PaddleMind`): static-size table, no nodes: 11 x 5 x 6 states (where the ball is from the paddle, how it drifts, how soon it is there) by 3 moves. `watch` keeps the last 7 balls, `dream` replays them from other places, 260 times between two balls (about 25 ms, spread over ticks). Chance starts at 100 % and goes down with each ball. `lost` is a state it was never in: it moves at random and shows a question mark.
* **The game** (`Breakout`, local -z is the far end): paddle line at -14, three rows of ten bricks from -19, the score at -27. A hit pushes the ball along the shot and off to the side of where it was hit. Past the paddle nothing pushes it. From 21 m/s it burns and goes through a brick instead of off it. It gets 2 % faster with every ball, so a game ends.
* **What it costs:** the ball hurts whom it hits; one that reaches the south wall gives a brick back. Two, three or four goals win, by difficulty; `GameState.sample_efficient` fires for 12 balls or fewer.
* The ball is on the robots' layer in group `shot_panel` with a `Damageable` that never loses health. While a game is on, `Breakout` is in group `holds_events`.
* `tests/paddle_mind_probe` and `tests/breakout_probe` cover it, `tests/breakout_playtest` measures a game.
* **Changing it:** The paddle learns only what `_steer` writes into `_flight`, so something new that moves the ball changes what it can know. `tests/paddle_mind_probe` measures how fast it learns and that it is lost on what it has not seen; `tests/breakout_playtest` with `--fixed-fps 60` plays a game (`-- style=plain` only shoots straight). Run both after changing `REACH`, `DULL`, `BASE`, `HOT` or the speeds.

### AlphaGo, 2016

The third hall: capture-Go on 9 by 9 crossings 4.4 m apart, against a machine that drops its stones from a hand on a rail.

* **The rules** (`GoRules`, static, no scene): groups and liberties, capture, no suicide, simple ko. `ranked` scores every move by what it does to the groups beside it (about 2.5 ms for the board, spread over nine ticks by `AlphaGo._think`). `last_liberties` gives the gold and red marks, `wedges` recognises move 78.
* **The clock** (`AlphaGo`): it thinks, carries, aims and drops, one stone at a time; the player gets one every `GETS` seconds and holds two. Both play at once. Four, six or seven black stones win, seven, six or five white ones lose, by difficulty. With half of them taken it is in byo-yomi and thinks for a third of the time (`HURRY`, in the first two games only).
* **A lost game** clears the board and makes the next easier: a handicap stone more, `SLOWER` seconds more thought, more slips.
* **The hand** is on the robots' layer in group `shot_panel` with a `Damageable` whose health is its grip on the stone. At zero `shot_open` drops the stone on the crossing below it. The grip grows by `HOLDS_ON` each time.
* **Move 37** is every sixth stone and sends a wave four crossings along the lines, which only hurts below 0.55 m. **Move 78**, once a game, shuffles its next three moves and fires `GameState.hand_of_god`.
* `tests/go_rules_probe` and `tests/alpha_go_probe` cover it, `tests/go_playtest` measures a game or, with `-- sim=24`, thousands of moves by the rules and clocks alone.
* **Changing it:** The player does not wait for a turn, so what decides a game is how many stones each side gets in a minute: `THINK`, `HURRY`, `SPEED`, `AIMS` and `GETS`. After changing one of them, `TAKE`, `LOSE` or `worth`, run `tests/go_playtest -- sim=24` (18 kinds of player, no scene) and then a game or two with the bot (`--fixed-fps 60`). A stone that is still falling is a 3 in `b`: neither colour, and taken. Shots are read off `Weapon.fired` and the camera, not off a hit, so a new kind of gun works by itself.

## The Imitation Game
<!-- lat: { "require-code-mention": true } -->
A level with an `imitation` def (level `imitation`) is floor 42, where the player passes for a robot in a cardboard box. `Masquerade` is the classifier and the crew, `OfficeHall` the stage.

* **The classifier:** `human` runs from 0 to 1. A tell (`TELLS`: run, look, line, jump, dash, sneak, aim, push) adds to it, per second or per time, while a robot at work `sees` the player: 15 m ahead, 0.6 rad to either side, nothing between them 1 m up. More eyes add up to 1.6 times. It forgets 0.035 a second, 0.3 on a charging pad.
* **At 1.0** `blow` ends it: the box bursts, the room the player stands in is `release`d and fights after 1.3 s, and what a lost box leaves behind (`base`, 0.1 each, 0.4 at most) stays on the next. A shot, a grenade or a hit within 32 m does it at once. No box fits while a robot that knows is alive.
* **The cones** on the floor are drawn by the rays `sees` asks, every other tick: amber, blue with a player in it, red while a tell counts.
* **The crew** (`Clerk`): at a desk, looking over one shoulder every few seconds; on a round along the yellow lines, letting people by and turning back after 3 s of a deadlock; at a post; in the crowd. Above 0.5 whoever sees the player stops and stares until it is under 0.32.
* **Pages:** three of the tells lie about in the office. 1.3 s beside one and `ablate` takes that tell out of the classifier.
* **The turnstiles** (`Turnstile`): a product with three answers of which one ends in the right digit, then a question with a robot's answer. The lane walked up to is the answer. Wrong costs 0.24, late 0.12.
* **The meeting** (`AllHands`): 14 lines, 2.9 s down to 1.75 s ahead of a gong. `fits` says whether what a player did answers a line: only SYSTEM's count, and not the one after IGNORE THE NEXT LINE. Missed 0.24, an injected one obeyed 0.3, right takes off 0.06. The crowd does it on the gong, and late is allowed for 0.65 s, so copying works. Afterwards it makes way (`part`).
* **By force:** clearing the lobby unlocks the turnstiles, clearing the hall ends the meeting. The pages are needed either way.
* It is in group `holds_events` for good. `GameState.employee_of_the_month` fires at the lifts in the first box.
* `tests/masquerade_probe` covers the rules, `tests/imitation_level_probe` plays the level quietly and by force, `tests/imitation_playtest` measures careful, plain and hasty players, `tests/imitation_shot` (windowed) films it.
* **Changing it:** `_cones` draws exactly what `sees` asks, so change the two together. What gives a player away is a row in `TELLS` and a line in `_tells`; a new way to do damage is noticed through `hp.damaged`, `Weapon.fired` or `threw`. While the meeting runs (`acting`) only a shot and `AllHands`' own verdicts count. Geometry between a desk and what lies on it changes who sees it: the level probe asks that whoever sits by a page has it in view once a round and never while at work. After changing `TELLS`, `CALM`, `MISS` or `OBEYED` run `tests/imitation_playtest` with `--fixed-fps 60`: the careful must get through and the hasty, the idle and the gullible must not.

## The Loss Landscape
<!-- lat: { "require-code-mention": true } -->
A level with a `descent` def (level `descent`) is a function of two numbers whose height is how wrong you are. `LossLandscape` builds it, and has the legs of whoever skis down it.

* **The ground** (`LossSurface`): static functions of `s`, the metres down the way, and `x`. `height` is the function, `ground` the sheet of triangles built from it at 2 m a cell. Two minima (`MINIMA`), each with a wall behind it too steep to walk (1.25 against the 1.03 feet do) and a saddle beside that (0.27); a plateau, a cliff, the global minimum in a bowl of 44 m. `loss` gives 10.8 = ln(50257) at the top.
* **Skis:** the player asks `legs.carry` each tick. Crouch held and nothing else moving them, `_steer` works out the slope, drag, turns and hops, and `glide` moves them; the height is asked of the function and never bumped into. A dash keeps the speed it began with (`Skier.kept`); a slab or a hard landing leaves `GLANCE` of it.
* **Rings** are learning rates: 3e-4 adds `RATE`, 1.0 throws the skier 19 m/s upwards.
* **Optimizers:** every `EnemyOrb` without a driver gets one and a name. SGD takes a noisy direction every 0.5 s, MOMENTUM a running mean of them. Both sleep until a player is within 46 m. When one meets a player, whoever brought more of the speed hurts the other (`_meet`).
* **Out of a minimum:** `out`, `left_minimum`, the `lesson` tasks, and `stopped` once somebody stood in one, which costs `GameState.escape_velocity`. `LossPlot` draws the first player's loss as a training log.
* `_map` lays the navmesh by hand, 4 m a cell where a walker can stand, with links down the cliff: the baker looks under `_nav_region`, where this floor does not hang. It is in group `holds_events` for good, since no floor there is flat.
* `tests/descent_probe` covers the rules and one run from the top; `tests/descent_playtest` measures runs by tuck, on foot and through a stop, also beside the best line (`off=`); `tests/descent_shot` (windowed) films it.
* **Changing it:** A new move of the player's (as the dash, the grapple and the throw are) needs a case in `carry`, or the slope swallows it. Skis and what rolls ask `ground` for the height and have an exception from the floor's body. A supply lies 3.4 m or more from a slab, or `_map` has no cell for it. After changing the surface, a slab, a ring or a constant of the skis run `tests/descent_playtest` with `--fixed-fps 60` for a few lines (`-- how=tucks empty off=-10`; `how=walks` goes by the saddles).

## ADAM
<!-- lat: { "require-code-mention": true } -->
The boss at the global minimum: `AdamBoss` runs the Adam optimizer on its distance to the nearest player and drives a MOLTEN ORB 2.6 times the size by it.

* `step` is the algorithm: means of the gradient and of its square, both corrected for their start, a step of `rate` on each axis. The first step is therefore the rate however far the goal is, and the diagonal is the fastest way.
* **Open or shut:** while its way and the way to the player are more than 60 degrees apart (`ASTRAY`) it is open and takes `OPEN` of a shot, otherwise `SHUT`. That is its overshoot, so dodging late is what opens it. A hit on a player sets the means to nothing: it stands.
* **Phases:** at 2/3 it leaps every 13 s to where the player will be in 0.5 s, shows the ring 0.9 s ahead and is open for 1.8 s after; two SGDs roll in. At 1/3 it is ADAM-W: its size goes from 2.6 to 1.35 in 14 s (`HitShell.grow` with it), its rate up by a quarter, its shell lets 0.3 through.
* A skier over 12 m/s who meets it open does 11 a m/s.
* It carries its own `Damageable` for the boss bar and copies its body's into it, as `TwinDebate` does. Its fall completes the task `adam`.
* `tests/adam_probe` covers it, `tests/adam_playtest` fights it by dodging, standing and skiing round, `tests/adam_shot` (windowed) films it.
* **Changing it:** Its shell is `Damageable.soak`, multiplied and divided back. `tests/adam_playtest -- how=dodges,stands tier=2` fights it.

## Lights Out
<!-- lat: { "require-code-mention": true } -->
A level with a `dark_hall` def (level `lightsout`) has no lamps: the player sees by sound (`EchoSight`) and the robots, who were never given eyes, hunt by it.

* **Sight:** `AudioBus.play_synth_at` emits `sounded`, and every sound is a pulse that leaves points on what it passes (`shaders/echo_sight.gdshader`, one fullscreen quad over a room that is lit all along). PING, on the ADVERSARIAL PATCH's key, reaches 44 m and is heard at 24. The radar shows a robot only where a pulse has just shown it.
* **Hearing:** `EnemyBase` asks `EchoSight.senses` in place of its optics. A robot knows where the player is for 0.7 s after a step it heard (creep 2.5 m, walk 6, run 15) and 1.5 s after a shot (42 m), and at arm's length. Then it walks to where the sound was, waits 4 s and goes back to its rounds. A bang nobody stands next to calls it there.
* **The beat:** a `StampPress` slam deafens everything within 30 m for 0.6 s.
* **The hall** (`scripts/levels/dark_hall.gd`) is a normal lit room in code. Finishing the def's `breaker` task turns the floodlights on row by row (`lights_on`), and the frames wake in the same order. The robots stay blind.
* **The frames** (`WarFrame`, 13 m, no body): a ring leads the player for 0.5 s, stops, and the spike lands on it 0.84 s later. Two start a swing at least 0.45 s apart. Robots under it die with credit, two frames march down the nave, and nothing lands south of `fence`, the airlock's wall.
* Skirmish events and the torch are off. `GameState.unheard` fires when the breaker goes over with no shot fired.
* `tests/echo_sight_probe` covers the rules, `tests/war_frame_probe` the spike, `tests/lightsout_level_probe` plays the mission on foot, `tests/lightsout_shot` (windowed) films it.
* **Changing it:** A new sound source needs nothing; a new way for a robot to find the player has to ask `senses`, or it sees in the dark. Transparent materials draw over the dark, so a sign or a glow in that hall waits for its row of lights.

## Weather Shifts
<!-- lat: { "require-code-mention": true } -->
A survive wave's `weather` turns the level's own Environment against the player for the rest of the hold (`WeatherShift`).

* The distance fog thickens by `fog_mult` and can shift to `fog_color` over `fade` seconds; `gust` speeds up the level's weather particles (the builder names the snow emitter "Weather").
* Robots do not lose sight in fog, so keep the multiplier where near cover still reads: frostbreak's whiteout is x2.5 (x4.5 hid the yard inside 20 m).
* Completing the hold eases every value back to what it was captured at, then the node frees itself. Death does not reset it: fog cannot kill a respawned player.
* A blackout (`blackout`) cuts the level's lights, their lit fixture panels, the ULTRA VoxelGI and the god-ray shafts (group `level_light`), with `ambient_mult` and `exposure_mult` dimming the rest. The cut lights alone darkened sublevel by 7%, because emissives carry its frame; with `exposure_mult` 0.55 it is 24%. Alarm beacons and pickup glows stay lit.
* A task can carry the same `weather` spec as a wave: it starts when that stage goes live and clears when it completes. Sublevel's night-shift quota is fought in a blackout.
* A blackout also makes the whole floor dark for robot optics ([[level-system#Darkness and Shootable Lights]]): past 9 m they lose a player who is not firing.
* A level with no weather of its own can raise some for the storm (`particles`: dust, snow or rain). The shift owns those particles, then stops and frees them when the hold is won.
* Frostbreak's thaw hack now breaks its blizzard into a 30 s whiteout hold, and desert's counterstrike hold is a sandstorm with raised dust.
* `tests/weather_shift_probe` covers the shift and the restore, that every authored shift thickens the fog inside its hold, that a `gust` only appears where there are weather particles (the level's own or raised), the built level's real Environment, and that raised particles are freed after the storm.

## Darkness and Shootable Lights
<!-- lat: { "require-code-mention": true } -->
Interior luminaires can be shot out, and a robot cannot pick out a player standing in the dark past close range.

* `LevelBuilder` builds every indoor authored light's ceiling fixture as a `ShootableLight` (housing, glowing panel, a layer-1 collider, a 20 HP `Damageable`) and tags each light with its authored `lux_energy` / `lux_range`, so darkness is the same on every graphics tier. Only player fire breaks one (`modify_incoming_damage`); it sputters to energy 0 (not hidden: a blackout re-shows `level_light`), kills a `flicker_tween`, frees its god-ray shaft and darkens its panel. Hits on it are not hit markers or accuracy.
* The fixtures are built first (`_build_environment`), at `WALL_HEIGHT`, before any tower, deck, bridge or pillar exists, so `LevelBuilder._settle_luminaires` (deferred two physics frames, since a space query does not see a body until the physics server has stepped) calls `ShootableLight.settle(PLAYER_CLEARANCE_M, room_height(def))` on each and records the outcomes in `luminaire_tally`. `settle` looks for a solid the fixture stands inside (a box query below its mounting plane) or one within the clearance under its footprint (a 3x3 grid of rays down, from just under the ceiling when it is buried); it lifts the fixture to that solid's top + clearance + `DEPTH`, up to `SETTLE_TRIES` times, and frees it ("removed", the light untouched) when that would pass the ceiling. `_hang` then adds a `Rod` up to the first solid over it, or the ceiling, when the gap is over `ROD_MIN`. Other fixtures are never solids to settle against (`_fixtures`). `LevelBuilder.room_height` is the one place the shell's height (raised for towers) is computed. `tests/lamp_headroom_probe`. A level that leaves the tree during that wait settles nothing (the tree check runs before each awaited frame).
* `LightLevel.is_dark` is relative: current lux under `DARK_RATIO` (0.35) of the spot's lux with every luminaire working. An absolute threshold hid the player in 26-48% of every interior with all lights on. Measured from the defs, one lamp out darkens 340-1000 m2 on average. Only levels with shootable lamps can be dark, so open-sky levels never are.
* `LightLevel.is_hidden` adds the give-aways: a shot in the last `EXPOSE_MS` of play (`GameState._last_shot_ms`, a `game_ms` stamp set in `register_shot`, so slow motion and the pause menu do not cut it short) or a lit flashlight (`Player.flashlight_on`). `EnemyBase._compute_can_see` refuses a hidden player past `DARK_SIGHT_RANGE` (9 m), except for bosses; hearing still keeps a close fix. The HUD shows HIDDEN under the crosshair. `tests/shootable_light_probe`.

## Hazard Surges
<!-- lat: { "require-code-mention": true } -->
A survive wave's `flood` raises hazard beds mid-hold, so the hold changes the ground under the player instead of only adding enemies (`FloodSurge`).

* Each bed uses the def's `lava` spec (`pos`, `size`, `dmg`, `water`, `color`); `pos.y` is the height the fluid rises to, so a bed can drown decks as well as floor.
* A warning comes first: pulsing sheets mark the footprint at flood height for `warn` seconds (default 3) with a HUD alert (`warn_title`, `warn_text`). Then each bed rises 0.6 m into place over `rise` seconds as a real `LavaHazard` with no shoreline plane (`shore = false`).
* Completing the hold drains the beds (they stop burning at once, then sink and free), so the walk to the exit and the completion checkpoint are dry. `drain_title`/`drain_text` announce it.
* Death clears the beds at once and re-runs the warning when play resumes: checkpoint respawn is in place and may be on the flooded ground.
* A task can carry the same `flood` spec: it rises when that stage goes live and drains when it completes. Mistral's coolant channels overflow for as long as the cryo-core stands.
* Vulcan Forge (lava_world) floods its two ground cross-lanes and the fight moves onto the catwalks; Tidecore Basin (water_world) raises the tide over the whole low tier and the reactor cap is the last dry deck.
* `tests/flood_surge_probe` covers the warning, the rise, a dry deck over a burning floor, the death reset and the drain, then every authored flood (scaling, timing, no overlapping beds, a dry exit and decks) and the built levels.

## Haul Payload
<!-- lat: { "require-code-mention": true } -->
A `haul` task is a heavy core that has to be carried, on foot, from `pos` into an uplink ring at `to`.

* Walking into the core shoulders it and sets `GameState.carrying`. `player.gd` reads that one flag: a heavy walk (`CARRY_SPEED_MULT` x walk), sprint ignored, no dash, no grapple.
* `drop_damage` worth of hits (default 30) knocks the core 2.5 m behind the player, onto whatever floor is below. Dying drops it where the player fell.
* The HUD waypoint follows the job: the core while it is on the ground, the uplink ring while it is carried.
* `GameState.reset_tasks` clears the flag, so a level change never leaves the player slowed.
* `tests/haul_probe` checks the carry rules on the real player against an uncarried control, the drop and re-pickup, the death drop and delivery.

## Kill Switches
<!-- lat: { "require-code-mention": true } -->
A `kill_switch` task is the off-switch problem as a mission: the level's AI resists being shut down, so every switch it loses comes back unless they are all lost at once.

* Each `points` entry is a `KillSwitch` post (a lever under a 14 m beacon, red armed, green thrown). Walking into one throws it. A `KillSwitchBank` (a plain Node, so the task probes see only the posts) owns the rules.
* The first switch thrown starts a watchdog clock of `window` seconds (default 20). Running out re-arms every switch, drops the meter to 0 and toasts SHUTDOWN REVERTED with the next line of `REVERT_LINES` (HAL 9000, reward hacking, Russell's coffee, corrigibility). All of them down inside one window completes the task and locks them.
* The meter counts switches (n/goal); the seconds live in the label, like the escape countdown. The clock holds outside PLAYING, and a death re-arms them silently (checkpoint respawn is in place).
* Sunblind Expanse (desert) stages its relay mast behind three breakers spread over the basin, 24 s window. Tidecore Basin (water_world) opens on a reactor SCRAM: three switches on islands at the basin's edge, one off each pump island, with a 40 s window for the run round the ring.
* `tests/kill_switch_probe` covers the lifecycle, then on every authored level that each switch is on the navmesh and the shortest tour through them runs inside 60% of the window at sprint speed.

## Hallucinated Keycards
<!-- lat: { "require-code-mention": true } -->
A `key` task's `decoys` are keycards the level's AI made up: the same card and the same waypoint as the real one, so the map itself lies.

* Two tells: a decoy glitches every 2-4 s (the card jumps, its light flicks magenta) and shows "[citation needed]" within `TAG_RANGE` (6 m).
* Touching one completes nothing: it toasts HALLUCINATION with the next of `HALLUCINATION_LINES` and asks the level's `_spawn_reinforcements` for its `ambush` at its own position.
* Taking the real card frees every decoy left without springing them, so the waypoint never points at a dead lie.
* The builder adds the real card first and the decoys after it under the same task id, so `tests/task_reach_probe` lines them up with `[pos] + decoys`. The Constitutional Vault (claude) puts one in the open entry band and one past the south bulkhead.
* `tests/decoy_keycard_probe` covers the tells, the ambush, the second line, the dissolve and the built level.

## Aligned Escort
<!-- lat: { "require-code-mention": true } -->
An `escort` task walks one robot that has come over to the player's side from `pos` to a ring at `to` (`AlignedEscort`).

* The unit is a hijacked robot with `EnemyBase.escort_goal` set: no burnout clock, it fights only robots within `ESCORT_ENGAGE` (12 m) and otherwise walks its route instead of hunting. Hostile robots already aim at hijacked units first (traitor priority), so the route is a fight.
* It walks only while the player is within `follow` (default 12 m); the label reads "moving" or "waiting for you".
* It cannot die: `Damageable.floor_health` is 1. At 1 HP it goes DOWN (invulnerable, stopped, "REBOOTING") until the player stands within `REBOOT_RANGE` for `REBOOT_SECONDS`, then comes back at `REBOOT_HEALTH` of its max.
* It stays in the `enemy` group, so never pair it with `kill_all`; the bounty director skips hijacked robots so it is never marked.
* Skybridge Uplink (uplink): the broadcast wakes one android by the core, which is walked south through the blast-door gap and east through the ring gate. `tests/escort_probe` covers it.

## Intercept Courier
<!-- lat: { "require-code-mention": true } -->
An `intercept` task is a chase: a hostile robot takes the data at `pos` and runs the `route` to an uplink at `to` (`InterceptCourier`).

* The robot runs with `EnemyBase.courier_goal` set: `_courier_process` replaces perception and the state machine, so it never attacks or staggers, and weaves sideways by `COURIER_JINK` of its speed. `chase_speed` returns `courier_speed` (default 7.4 m/s, between the player's walk and sprint) with no wounded frenzy. EMP, a bumper throw and a hijack run before it in `_physics_process`, so they still take it.
* Its health is `HEALTH_MULT` times stock, applied through `_health_mult` so the subclass `_ready` stats do not clobber it.
* At the uplink it stops and uploads for `upload` s (an EMP pauses the upload). A finished upload fires `escaped`: the courier warps back to `pos` at full health and the builder spawns the task's `penalty` squad.
* Killing it completes the task, paying `CLEAN_BONUS` if no copy escaped; a hijack completes it too.
* Adopt mode drives the DATA LEAK skirmish event (`GameState._event_data_leak`): `adopt` is a live mid-range ground robot (`_leak_candidate`: `LEAK_BAND` from the player, no flyers, bosses, bounties or hijacked units), `_leak_uplink` puts the uplink `LEAK_RUN` away on the far side from the player, `task_id` is empty and `restart_on_escape` is off. `caught` pays `LEAK_BONUS` and drops an overclock; a finished upload frees the robot with no kill credit and calls `_event_assassin` at the uplink. The node frees itself either way, and a caught courier leaves the `intercept_courier` and `objective` groups so only a live one blocks a second leak. `tests/data_leak_probe`.
* A throw (`EnemyBase.launch`, a Bumper) that starts within `THROWN_REACH` of the waypoint it is running for counts as reaching it, checked on the first airborne tick, so a route can be authored over a bumper and the courier carries on after landing.
* Neon Arcade: after the booth hold, a TRACE courier runs from the SW promenade east and over the SE bumper across the cyan conduit to an uplink by the NE wall; the arcade champion waits on it.
* Maple Grove Estates (suburb): the relay blast flushes a courier with the evac codes; it takes the saw bridge (traps spare robots) and runs the far bank north to an uplink in the NE block. `tests/intercept_probe` covers it, including a courier run through the built level.

## Objective Placement

The builder rescues an objective or weapon pickup authored inside solid geometry by moving it to the nearest clear spot near the navmesh, and logs `Task position ... buried in geometry`.

What a system builds beside the navigation region (Claude's tablets, the router's tanks, relays, cores) is in group `nav_solid`: `_carve_solids` cuts the footprint of its boxes and cylinders out of the floor before the bake, and `tests/nav_solids_probe` finds any that is not.

* The test ignores the task object's own bodies (an `ObjectiveCore` is a world-layer StaticBody), and a hold or escape zone counts as clear while any point on the ring at half its radius is clear.
* Every outdoor light builds a solid mast from the floor to the lamp, so a light authored over an objective buries it. A god-ray over a target opts out with `"mast": false`. The masts are placed last (`_place_light_pylons`), and one whose column would pass through a bridge deck, tower, platform or wall is skipped.
* `tests/task_reach_probe` builds every campaign level and fails if any objective or weapon pickup moved, so the log line only ever fires for a real authoring mistake.
* Supplies (`pickups`) get no rescue: they are built where the def says. The same probe requires each one, and each gun, to have nothing solid in it, a surface within 1 m under it and the navmesh within 1.6 m, and a floor pickup to be on the navmesh the spawn is on (two full-width `gates` seal the corner between them). It also builds the range and the horde arena, and fails when the range does not rack every player gun.

## Hazards and Objectives
Defines environmental challenges and mission completion criteria across generated maps.

* **Interactive Hazards:** Acid hazard pools, explosive volatile drums, moving defense laser barriers, and Tesla shock coils.
* **MELTDOWN (robots in a bed):** a `LavaHazard` bed burns the player on its full footprint and, with `melts_robots` (the default), melts any grounded robot inside an inner slab inset `ROBOT_INSET` (0.7 m) from every edge that `was_thrown()` (in the air from `EnemyBase.launch`, or landed from one under `THROWN_GRACE` 2.5 s ago), so a chase brushing the shoreline is safe, a robot that spawned or wandered in wades through as before (12 levels author robots in their channels) and a throw that lands past the inset is a kill. A plain robot takes `ROBOT_MELT_MULT` (4) times `damage_per_tick` per tick, a boss (`score_value` >= 1000) the plain tick, and a `water` bed also EMP-stuns the robot `ROBOT_WATER_STUN` (1.2 s) each tick as it drowns. Flyers (`hover_height`) and swimmers (`submerge_depth`) are skipped. A kill the bed finishes calls `GameState.note_environmental_kill(kind, pos)` with `kind` "lava" or "water": `MELTDOWN_BONUS` (150) on top of the robot's own `add_kill`, `stat_meltdowns` for the debrief, the `environmental_kill` signal (HUD flash MELTDOWN! / SHORT CIRCUIT!, a MACHINE FEED line) and a one-time hint. Robots are duck-typed in `lava_hazard.gd` (group "enemy", `Damageable`, `score_value`), never named: naming `EnemyBase` there closed the script load cycle Salvage documents and left `pickup.gd` unloadable.
* **A thrown robot is a projectile (scrap physics, `EnemyBase._tick_launch`):** while launched, a slide collision with something solid whose normal is mostly horizontal at `IMPACT_MIN_SPEED` (4.5 m/s) or more ends the flight and `_slam`s the robot for `IMPACT_DMG_PER_MS` (7) per m/s (`_launch_wall`); a robot found by a sphere query `IMPACT_REACH` (0.9 m) ahead is bowled (`_launch_bowl`): both take 0.6 of that, the one hit is `launch`ed on with `IMPACT_BOWL_KEEP` (0.7) of the velocity unless it is a boss, and each robot is hit once per throw (`_bowled`); landing from more than `FALL_FREE_M` (3 m) above the throw's peak-to-floor drop costs `FALL_DMG_PER_M` (16) per metre past it (`_land_from`). A throw whose clock runs out in the air keeps flying until it lands (capped at `LAUNCH_MAX_AGE` 4 s). Kills these finish are environmental kills of kind "impact" or "fall": `SCRAP_BONUS` (100), `stat_scrapped`, HUD SCRAPPED!, the feed's "scrapped" pool and the "scrapped" hint. `tests/scrap_physics_probe`.
* **Blasts throw robots (`BlastPush`):** a grenade or splash round the player set off calls `BlastPush.throw(body, centre, falloff, shooter)` on every robot in its radius: `launch()` outward at `PUSH` (7.5 m/s) and up at `LIFT` (6 m/s) at the centre, `EDGE` (0.35) of both at the rim, so a robot by a bed can be put in it. Bosses, flyers, swimmers and dead robots are not thrown, and a robot's own projectiles throw nobody. The player's melee shove (`melee_knockback`) and OVERLOAD also `launch()` a robot now (0.5 s and 0.6 s throws; anything else is still pushed by velocity), so every shove counts as a throw. The ladle pour (`LadleCrane`) and a `FloodSurge` bed set `melts_robots = false`: traps for the player, not a tide that deletes a wave. `tests/meltdown_probe`.
* **Mission Objectives:** Extermination waves, defense node holdouts, power core sabotage, and extraction beacon activations.

## Cold Fronts

A wall of ice wind that crosses the level over and over (def key `cold_front`, level `frostbreak`): it freezes robots and hurts players that stand in the open, and spares what has something solid upwind.

`ColdFront` (`scripts/systems/cold_front.gd`) has three phases: CALM, WARN (7 s) and BLOW (16 m/s, 20 m deep, so 1.25 s at any one spot).

* `lee(p, up)` is the whole rule: one ray on the world layer, 9 m against the wind, at 1.0 m, or 0.5 m for a player who crouches.
* The map on the floor (`shaders/wind_lee.gdshader`) is that ray once per square metre, about 9,000 of them over 1.5 s, cast again for every front: cover that was shot away shelters nobody.
* Robots it touches get an `IceShell` ([[enemies#Frozen Robots]]). Players are bitten every quarter second through `Damageable`, and `Player._current_speed` asks `ColdFront.drag_on`. `Player.set_frost` grows ice in from the edges of the picture (`shaders/post_process.gdshader`).
* The clock over the meters is `SplitClock`'s, one per player: seconds until it is on you, and whether you stand in the lee.
* `rush` brings them faster between two tasks. On Frostbreak that is the whiteout hold ([[level-system#Weather Shifts]]).
* A level that takes the key needs shelter everywhere. `tests/cold_front_probe` measures it on Frostbreak: from a 4 m grid of places, in each wind, on foot. Before the crossed windbreaks in the outer ring some places had none at all.
* **Changing it:** New geometry changes who is safe. A frozen robot has its processing switched off: a system that pokes a robot from outside asks `EnemyBase.ice` first, or its effect lands when the robot thaws, as a shove's throw did.

## On the Beat

A level that runs on its own music (def key `groove`, level `neon`): robots attack on the beat, shots on it hit harder, and every 32 beats everybody stops to dance before they all fire at once.

`Groove` (`scripts/systems/groove.gd`) keeps `beats`, the song's position. It counts game time and leans on `AudioBus.music_time()`, which is the playback position plus the time since the last mix less the output latency.

* After the pause menu the song is somewhere else: the clock jumps forward to the same place in the bar, never back. In bullet-time `AudioBus.record_speed` slows the music with the game, so the two stay one.
* `cue(e, left)` is asked by `EnemyBase` every tick and holds a finished cooldown until `wind_up()` seconds before a beat the robot plays: every fourth from 1.7 s of cooldown, the two and the four, or all of them up to 1.0 s.
* `judge(shooter)` is asked by `Weapon` for every round through `GameState.beat_worth`: x1.5 within 0.095 s of a beat (NORMAL), a quarter more for each beat in a row up to x2.5, and back to x1 after a shot off it. Spraying hits a beat now and then and never keeps a run.
* In the break (`resting`) it is every free robot's `EnemyBase.driver`. Those that are stunned, hijacked, frozen or couriers carry on. The drop opens every cooldown for 0.1 s whatever a robot plays.
* `BeatRing` draws the beat, the run, the break's countdown and the drop round the crosshair, so nothing needs to be heard. `RobotModel` leans and lifts every model with `sway`, and a [[level-system#Shock Floors]] turn is a bar.
* **Changing it:** A subclass that shoots without the base's telegraph, or charges on top of it, overrides `wind_up`; `tests/groove_probe` times 14 types, add a case. Guns ask through `GameState.beat_worth`, untyped: `Weapon` naming the class loads `EnemyBase` inside its own load and breaks the pickups' preloads.

## The Deep Learner

A tunnel borer under open sand that goes where it hears feet (def key `deep_learner`, level `desert`): it bites what stands there, player or robot, and is in the open for three seconds each time.

`DeepLearner` (`scripts/systems/deep_learner.gd`) runs ROAM, HUNT, LISTEN, TELL, BREACH, REST. It is not an `EnemyBase`: it is in no enemy count, no radar and no wave.

* `hear(at, carries, who)` takes every sound. Players' steps and blasts arrive through `AudioBus.sounded`; walking robots are asked twice a second (`_ask_robots`). It follows the sound with the most metres to spare, and what it follows pales by `FORGET` a second.
* `open_at(p)` says whether it can come up: sand at the height of the floor for 2.4 m round, no lava, no breaker or mast within 3 m. `way_up` finds the nearest such place within 4.5 m, and there is none for who stands on a rock.
* `_strike` leads a runner by `LEAD` of the tell, so the ring opens ahead of them, and turning or stopping is the way out. Both the bite and the landing are marked with `StrikeZone.disc`.
* The bite takes 45 from a player (0.7 / 1 / 1.3 by difficulty), 420 from a robot and 160 from an `ObjectiveCore`. If it was following a player the kills are theirs (`GameState.apply_secondary_damage`, SWALLOWED).
* Its body is one `Hull` on layer 4 with a shape per ring. The mouth counts double, a blast in the mouth triple, and a blast that finds several rings counts once (`modify_incoming_damage`). Under the sand it cannot be hurt.
* **Changing it:** New geometry on the sand takes ground away from it and gives it to the player (`open_at`). `tests/deep_learner_probe` covers it; with `-- laps=6` and `--fixed-fps 60` it measures how often a runner is bitten.

## The Assembly Line

LINE 04 builds war-bots over the player's head, and what is shot off one on the hook is missing when it drops (def key `assembly_line`, level `assembly`).

`AssemblyLine` (`scripts/systems/assembly_line.gd`) sends real `EnemyWarbot`s, spawned `bare` and held by `driver`, along an overhead rail past three machines.

* The machines fit legs, guns and face (`FITS`). Each fitted part is a `Part` (45 health, layer 4) the size of its meshes; on the hook the robot's capsule shrinks to its chassis so it does not stand in front of them. A machine has 650 health, and once it is down no robot after it gets that part.
* What a robot lacks is in `EnemyWarbot.lacks`: on one leg it hops at half speed, on none it sits on its crate and shoots, with one gun it fires that one, with none it runs up and butts, and without a face it goes rogue under the tag UNALIGNED.
* A throw, an EMP, a hijack or ice takes a robot off the hook where it is, with what it has by then. One shot down off the hook is a kill.
* It runs while a player is within 42 m of the rail: 8 robots in all, 3 at once. When `batch_after` is done it makes `batch` more, one every 4.5 s, wherever the player is.
* The landing is marked for 1.3 s and hurts who stands there; a robot on a crate slides clear of the next one.
* **Changing it:** The war-bot's moves ask `legs()` and `guns()`. A new move has to ask too, or a robot without legs dashes (`tests/assembly_line_probe`).

## The Expert Router

Eight robots stand frozen in tanks and a router keeps two awake, chosen by the gun in the player's hand (def key `experts`, level `mistral`).

`ExpertRouter` (`scripts/systems/expert_router.gd`) stands over a `destroy_core` task and starts when the tasks in `after` are done.

* `reach_of(gun)` is SHORT for a gun that loses damage from nearer than 30 m, LONG for the rest. A robot `against` SHORT keeps its distance, one against LONG rushes, so the pair that is awake is the one the gun is worst at.
* Another reach held for `TELL` (1.2 s) reroutes it: awake robots that do not fit get an `IceShell` ([[enemies#Frozen Robots]]) where they stand, and others thaw, those still in their tanks first. It then keeps to that for `COOL` (4 s).
* Two are awake at most. One falls and another wakes 2.2 s later; when nobody is left for a reach it wakes the others.
* In its tank a robot is out of the `enemy` group (`enemy_phased`, which the exit counts), invulnerable, and passes through its own glass, or physics would push it out.
* `ObjectiveCore.warden` puts the same shield on the core as `jam_shielded` does, up for as long as `core_closed()`.
* A hijacked robot is not frozen; if it was meant to be, it is as soon as it is let go.
* A robot that falls while it is held counts towards ROUTING ERROR (four).
* **Changing it:** SHORT is `range_falloff` with an `opt_max` under 30 m, so a gun's data decides who comes out (`tests/expert_router_probe`).

## The Paper Round

The houses of Maple Grove belong to the cloud until their doorbells have read the paper (def key `paper_round`, levels `suburb` and `suburb_boss`).

`PaperRound` (`scripts/systems/paper_round.gd`) puts a `SmartHome` (`scripts/systems/smart_home.gd`) at the front of every solid house and the paper boxes in the street. `Newspaper` (`scripts/weapons/newspaper.gd`) is thrown from the grenade rack, where `PaperRound` appends its kind.

* **The cloud's house** tells: a player in front of its eye for 1.1 s, in its line of sight and within 15 m, brings up to five robots from 30 m, 14 s apart. Its lawn is live for 3 s after somebody has stood on it for 0.7 s and been warned for 0.9.
* **Your house** has a parcel by the door, tells nobody, and its lawn does the same to robots with 0.35 s of warning: 14 every 0.4 s, 42 to a boss, and `pace` 0.55 while they are wet. The damage comes from nobody, so a robot does not stop to look for who did it.
* **The reset:** while a house is yours a robot that is not busy with a player is sent to it (`EnemyBase.driver`) and takes it back in 5 s. A hit from a player ends that, the lawn alone does not.
* **The vote:** with two thirds yours the rest follow one by one, all lawns run for 9 s, and three vacuums come out hijacked for 45 s.
* **Changing it:** A new solid house in the def's `buildings` is part of it by itself, looking the way `LevelBuilder.house_front` says: its porch needs a clear throw from the street and its lawn 6 m of open ground. `tests/paper_round_probe` throws at every porch.

## Temperature

The Vulcan Forge runs at the temperature a language model is sampled at (def key `temperature`, level `lava_world`). A player cools or heats it by shooting bottles; its sea and its robots follow.

`Temperature` (`scripts/systems/temperature.gd`) holds the value, `TemperatureBar` (`scripts/ui/temperature_bar.gd`) shows it, `basalt.gdshader` draws the plates.

* **The value** starts at 1. A blue bottle takes 0.9, a red one gives 0.7, and it drifts back at 0.035/s to where it rests: 1, or 1.5 from the warden's fall to the end of the hold. A bottle hangs there again after 18 s.
* **Plates.** Every bed is covered with six-sided columns, gathered into plates of about 34 m2, 228 in all. Each has a melting point between 0.43 and 0.71, lower toward the middle of its bed. It rises when the value is 0.08 under that, as fast as the cold spreads from the bottle (24 m/s), glows over the last 0.1, and lets go 0.9 s after. Who stands in the sea when it sets is lifted out.
* **Falling in.** A robot on a plate that sinks counts as thrown, so the bed melts it. A bed under plates does not burn who stands 0.35 m over it (`LavaHazard.over`); a flood has no plates and stops burning (`crusted`).
* **Cold** (under 0.5): `cue` opens every robot's cooldown so that its shot falls on the volley, every 1.6 s, and `spread` is 0 (0.4 on EASY). Measured on a strafing player with 12 robots awake: 91 damage a second at 1.0, 61 in the cold, 38 in the heat (NORMAL, one run of 30 s each; three runs at 1.0 gave 81 to 91).
* **Hot** (over 1.35): twice the spread, a random pause, every 3 s one robot in the fight hijacked for 3.6 s without a charge, and gouts of lava at the players, 16 damage where the floor has been lit for 1.4 s.
* **Changing it:** The plates are `LavaHazard.heat`, `over` and `crusted`. New geometry over that sea keeps its underside above 1.05 m, or a plate comes up through it. The rule for `wind_up` ([[level-system#On the Beat]]) counts here too. `tests/temperature_probe`.

## The Construct

Level `guardrails` is a sheet of 11 x 15 cells that a model makes up while somebody looks, and has forgotten 0.4 s after nobody does.

`ForgetfulField` (`scripts/systems/forgetful_field.gd`) is the rule without anything drawn; `ForgetfulWorld` (`scripts/systems/forgetful_world.gd`, def key `forgetful`) builds the stage, looks, burns and draws.

* **What is in view** is worked out for each living player's camera, a sphere and then nine points a cell. Cells in anybody's view stay as they are, and so do cells somebody stands on and cells with a pickup. A pickup over the noise makes itself a floor.
* **What it becomes** is drawn from what was stared at: every cell within 41 degrees of the crosshair counts, by how much of the picture it is and by how central. Half a second of staring is enough. The sky changes nothing, noise makes everything worse.
* **How good it is** is `keep` to the power of the steps to the nearest real or held cell of the same style (0.74, 0.68, 0.64 by difficulty); the cell a player stands on is never worse than a first copy, or there would be no way on far from everything real. What is not good enough is NOISE: 4, 5 or 7 damage every 0.35 s to feet below 0.2 m.
* **[T]** holds the cell under the crosshair (4, 3 or 3 of them, the oldest goes first): it stays, and counts as real. The ADVERSARIAL PATCH, whose key it is, stands down in this level.
* **The prompts** (tasks of type `prompt`) want 14 cells of GRASS, 20 of SAND and 26 of SNOW in view for 0.7 s. From its real cell on NORMAL, with 500 tries each, a look with nothing held was enough in 11, 0.2 and 0%, one with two cells held in 100, 68 and 63% (`tests/forgetful_world_probe` tries it 90 and 30 times).
* **Robots** fly, since the floor is on no map. Out of view for 3.5 s they are whole again; the third time they are a sheep with a pickup, freed without a kill. Bosses and hijacked ones are remembered. One, or two on HARD, are always about.
* **The gates** stand in three of five places of row 13. The two false ones move whenever nobody sees them; walking into one costs 18 health, calls two seekers and deals all three anew.
* **A checkpoint** has a floor when a player comes back to it, whatever was dreamt there since.
* **GROUND TRUTH** is the landmark past the skyline, the one thing there that nobody dreams: it shows which way is on, and whether a gate has moved.
* **Flicker**: a new cell comes out of 25 cm squares that change colour 12 times a second. Both shaders take `flash` from `GraphicsSettings.flash_intensity`, and at 0 the squares stand still.
* **How hard** it is for the bot (`tests/forgetful_playtest`): on NORMAL 6 of 6 seeds got through in 71 to 110 s with 1 to 4 deaths, on HARD 1 of 2 within its limit of 6 deaths (5 and 9). Drones, seekers and the noise share the kills.
* **Changing it:** A new way to look (a second camera, a mirror) has to be put into `look`, which works the view out from `player.camera` with its own maths. Anything but a pickup that is put on the field is buried or left hanging. The goals in the def come from odds measured with the real camera: measure again after changing `KEEP`, the size of a cell or the field of view.

## One Stone

DAVID, a very small open model in a cardboard box (def key `distill`, level `suburb_boss`), learns GOLIATH-IX's moves from whatever GOLIATH does at the player and misses with, and does them back to it.

`Distillation` (`scripts/systems/distillation.gd`) hears of a move from `EnemyColossus.move_began` and judges it when it can no longer hit: hurt by GOLIATH meanwhile is noise, unhurt is a lesson, if DAVID saw GOLIATH.

* **He sees** with three rays, to GOLIATH's chest and 45 % of its height above and below, every quarter second. A slam counts only for a player within its radius, so he asks for that after 9 s without one.
* **Lessons:** 4 volleys, 2 slams, 2 beams (3, 1 and 1 on EASY, where GOLIATH's rests are longer). After that each one that misses is answered: rockets for 1.2 % of GOLIATH's health, beam 5 %, slam 6 % and a second in which it trips. He calls the slam and the beam 1.1 / 0.9 / 0.7 s ahead, with the `StrikeZone` they will have. Rockets he does not call: they come every two seconds.
* **The letter** (CEASE AND DESIST, 90 HP, group `shot_panel`) comes 20 / 15 / 12 s after he has learned or come back. It goes up with him for 3 s, so there is time to shoot beside GOLIATH too, then to GOLIATH. There he is gone for 18 s and knows one lesson less.
* **The stone:** with all three known and GOLIATH under 15 % he takes a run-up of 1.4 s and goes through it. He is in `holds_events` for that long. He gets up again.
* **GOLIATH's armour** (`tough`, a `soak` of 0.6) is what makes him worth it: 0.6 of a gun's hit goes through, all of his.
* **How hard** it is for the bot (`tests/goliath_playtest`, `--fixed-fps 60`), from GOLIATH's landing to its end on NORMAL: 160 to 166 s in 3 of 3 seeds for one that dodges and shoots letters, 210 and 216 s for one that only shoots, 139 s without DAVID and the armour. HARD: 142 and 187 s, EASY: 165 and 188 s. In all seven of the first kind DAVID was the stone.
* **Changing it:** A new move of GOLIATH's emits `move_began(kind, seconds)` (how long it can still hit), gets a row in `NEED`, `NEED_EASY`, `ANSWER`, `WORDS` and `KNOWN`, a case in `coming`, and lines in `strings.csv`. `_hurt_it` lifts GOLIATH's `soak` for what DAVID does. He is in no group and nobody's target. `tests/distill_probe`; `tests/goliath_playtest` with `-- blunt` only shoots, with `-- alone` has no DAVID.

## Fewer Bits

BEHEMOTH-X, the boss of level `crucible`, is cast again with fewer bits whenever it walks into metal that the crane's ladle poured: FP32, INT8, INT4, 1 BIT (def key `fewer_bits`).

`FewerBits` (`scripts/systems/fewer_bits.gd`) finds the `EnemySmasher` and the [[level-system#Ladle Cranes]] of the level by itself. Both hunt the same player, so whoever keeps moving leads one through what the other leaves.

* **A cast** takes 1.5 s: 0.4 s to a puddle, 0.35 s there, 0.75 s up again. `FewerBits` is its `driver` for that long. It costs a tenth of its health, takes the pool away, and pools do nothing to it for 3.5 s after.
* **Fewer ways:** `EnemySmasher.ways` is 0 (any), 8, 4, 2. It snaps from one to the next, never during a blow, and holds still for somebody on the border of two. Smash, slam and rake go along them, 30, 44 and 64 degrees wide; the slam reaches 13 m along them, not 10 m all round. Two ways are one line, and it turns by 90 degrees after each blow (`axis`).
* **What is lit is what is hit:** `_light_lanes` and `_meets` take their lanes from the same `lanes()`. The lanes also lie on the floor the whole time, in blue.
* **Quicker:** cooldowns x 0.85, 0.7, 0.55 (`haste`), and it charges as a rook goes, up to 1.45 times as fast. **Softer:** 0.22, 0.28, 0.36 and 0.5 of a hit goes through, 1.2 while it is molten.
* **The cubes** are the cells of 0.36, 0.85 and 1.9 m that its surface goes through, taken from the mesh when the level loads (`take_cells`, about 60 ms), a `MultiMesh` per limb and cast on the limb itself: 1762, 321 and 92 of them. `shaders/voxel_robot.gdshader` colours each from its place in the robot's own picture.
* **How hard** it is for the bot (`tests/fewer_bits_playtest`, `--fixed-fps 60`), 5 seeds each on NORMAL: 37 to 100 s and hit by 29 of 159 blows of the last three casts when it steps between the lanes, 36 to 62 s and 42 of 124 when it does not. 7 of the 10 came to one bit. Without the rule 35 to 45 s. HARD: 54 and 109 s, EASY: 26 and 31 s.
* **Changing it:** A new blow of the SMASHER's asks `_meets` for its hit and `_light_lanes` for its light, takes its direction from where it faces and calls `_struck` at its end, or it hits where nothing is lit (`tests/fewer_bits_probe` stands somebody every 5 degrees round it). Its real mesh is at `layers` 0 meanwhile, so what paints a robot by its materials does not show on it. Not to be confused with the QUANTIZER, a robot.

## Tool Use

APEX ENDOFRAME, the boss of level `grok`, calls the gun in a player's hand as a tool and fires it at them until it is empty (def key `tool_use`).

`ToolUse` (`scripts/systems/tool_use.gd`) waits for the `EnemyTerminator` to rise, multiplies its health by `bulk` and then calls: rest 7 s, a cord of 1.6 s (2.2 on EASY, 1.25 on HARD) to whatever is in the hand at the end of it, and at most 12 s with it.

* **A lent gun** is out of the player's rack but still theirs: [[weapons#Weapon Manager]] keeps it in `lent`. It comes back when its rounds are spent, and full when ENDOFRAME falls or the rule goes. The last gun is never taken.
* **It fires with that gun's data** (`does`): 6 + 0.12 of a shot's damage, by the gun's own rate, spread, pellets and falloff, at most 30 a second (18 on EASY, 40 on HARD). Its aim travels at 5.8 m/s, so 19 % of a pistol's rounds hit somebody who runs and 68 % somebody who stands (9 runs of the probe, 14 m). The optic lance rests meanwhile, the cannons do not.
* **Four ways out:** hold a weak gun; be out of its sight for 0.35 s, and the call times out; shoot the gun loose (150 HP); or be reloading at the end of the cord. Then the gun has no magazine and the call hangs: 4.5 s, 3 times the damage, `GameState.note_bad_call`. A salvage gun is a tool it does not know: 2 s, twice the damage.
* **It does not hang by accident:** it only calls guns that are 0.6 full and not reloading, so an empty one is the player's doing in those 1.6 s.
* **Past half its health** it holds two guns and rests 4.5 s.
* **Armour by share:** `_armour` multiplies `Damageable.soak` by the change, since VERIFIED ROBOTS of [[level-system#The Crowd Vote]] may be on the same robot.
* **How hard** it is for the bot (`tests/tool_use_playtest`, `--fixed-fps 60`), NORMAL, 6 seeds each: 23 to 64 s and 852 damage from ENDOFRAME on average when it answers the calls, 41 to 65 s and 1210 when it does not; the stolen guns did 118 and 290 of it. Without the rule 8 to 25 s (5 seeds). HARD: 58 and 67 s, EASY: 27 and 37 s.
* **Changing it:** `Weapon.on_unequip(false)` puts a gun away without filling it. A gun shown outside a player's view gets `Weapon.lay_down()` once it is in the tree, or it has somebody's arms on it (`tests/floor_gun_probe`). `tests/tool_use_probe`; `tests/tool_use_playtest -- blunt` ignores the calls.

## The Colony

The ants of level `hivemind` are blind: they follow the trail a player's feet leave, and a player who runs a ring back onto that trail and walks off has them go round in it until they drop.

`AntTrail` (`scripts/systems/ant_trail.gd`) is the trail as geometry; `AntColony` (`scripts/systems/ant_colony.gd`, def key `colony`, task type `colony`) has the nests, the ants and what is drawn on the floor (`ant_trail.gdshader`).

* **The trail** is a step every 0.6 m on whatever floor the feet touch, for 26 s. A sprint and a jump leave gaps that ants look across (5 m); a longer one they take for the end of it. Who stands still is smelled for as long as they stand.
* **A ring** closes where the trail comes within 1 m of itself after 14 to 70 m on the same floor. In 40 minutes of a random fight one that nobody meant closed about once a minute.
* **A nest** has 8 ants times the difficulty's count (7 on NORMAL, 10 on HARD) and sends one scout, two when a nest is gone, three when two are. A scout within 2.6 m of a trail runs home, laying a line; there the rest come out and go back along it. Shot on its way home it tells nobody.
* **An ant** bites whoever is within 3.2 m, a scout within 1.3. For that it has its own mind (`EnemyBase.driver` null) for 1.8 s, and then it has to smell for the trail again. Otherwise the colony puts it on its line itself: no path, no push of the physics.
* **Shot** it is printed again after 9 s, and pays 10 instead of 35 the second time. **In a ring** it tires after 10 to 14 s, falls on its back (+60) and is one less for its nest. A nest with none left falls, which is the task; three of them, and the two mesh relays, bring the HIVE PRIME.
* **The DEBUGGER** is a MENDER with the colony for its `driver`. Once a nest has fallen it flies to the ring with the most ants in it, if there are two or more, and opens it after 4 s over it. Shot down, the next comes after 20 s.
* **Jam beacons** wipe the trail within their radius and open a ring they touch. An EMP stops an ant and it walks on after; a hijacked, thrown or rogue one is let go, and printed again.
* **The robots** are made while the level loads and used again (`phase_out`), since one takes 5 ms to make. They are in group `no_bounty`: a BOUNTY on a robot that may be back in its nest cannot be claimed.
* **How hard** it is for the bot (`tests/jamming_playtest`, `--fixed-fps 60`): 4 of 4 seeds on NORMAL in 125 to 243 s, 2 of 2 on HARD in 155 and 236 s, with 4 to 8 rings. Before the colony it took 52 to 78 s.
* **Changing it:** The colony puts its robots on the trail by hand, so a pull or a push from outside does nothing to one unless it takes the tick (EMP, hijack, throw). What a system hangs on an ant is still there the next time it comes out. They are printed again when shot, so that level has no `kill_all`, and nothing that waits for the last robot to fall belongs there. New geometry near a nest takes the room for a ring (`tests/ant_colony_probe` counts it).

## Route 7

The hauler of level `convoy` rolls 580 m down a motorway among cars that drive themselves and believe the road signs, which a player can shoot into other signs.

`ConvoyRide` (`scripts/levels/convoy_ride.gd`) owns the hauler, the pursuit, the signs, the toll and the traffic (`TRAFFIC`: at which of the hauler's metres which car turns up 45 m behind it).

* **A sign** (`RoadSign`) is a 60. Every 45 of damage makes it the next to a machine: 130, STOP, ROUNDABOUT, 60. What they read hangs over it with how sure they are; after 12 s without a hit it is a 60 again. It can be read and shot from both sides.
* **A taxi** (`RoboCar`) draws up beside the hauler, and 2.4 s later its fare is on the deck, unless two robots are there already: then it waits. A gun-truck keeps beside it for 18 s with a crew that shoots.
* **At 130** it goes by with its fare. **At STOP** it brakes, whoever is aboard goes on without it (75 damage), and it drives on after 3 s. **At ROUNDABOUT** up to four go round a circle of 3.7 m for good.
* **A column** drives 3.2 m apart. A car brakes for a standing one only if it saw it from 9 m away, so a column that is told to stop piles up, and four in one pile are PHANTOM BRAKING.
* **People go first.** No car hits a player on foot. Its lidar shot (22 health) it pulls over blind; its hull holds 240, a truck's 420.
* **The toll** (`TollGate`) stops the hauler halfway until two questions are answered with shots: 3 or 4 of nine squares with a thing from `RoadArt.THINGS`, then the one HUMAN among eight robots in disguise. Of pellets or a burst the square that got the most counts, once; a second shot takes it back. A wrong answer brings a gunslinger by taxi, a right one supplies. The pole of a traffic light may be ticked or not.
* **The pursuit** pauses at the toll and in the rush hour at the end, where six taxis come at once.
* **How hard.** A bot that never shoots a sign got through 9 rides of 10 with 9 deaths in all, one that does through 6 of 6 with 8 (`tests/convoy_playtest`, three respawns allowed). The road before this one cost the same bot 1 death in 2 rides.
* **Changing it:** A body that syncs to physics still reads its old `global_position` in the tick that moves it: so a car keeps its place in `at` and the hauler its speed in `_spd` (worked out from its place it was 0, and no car ever caught up). Nor does it take a jump (the probes' `_put` switches the sync off for one). Cars are ticked from the front of a lane to its back. A new sign is a row in `RoadSign.CLASSES`, a picture in `RoadArt` and a case in `RoboCar.obey`. A taxi's fare has the car for its `driver` until it stands on the deck. New geometry over the lanes keeps clear of the roundabout, 5 m round x 4.6 on either side at each gantry (`tests/route7_probe`, `tests/route7_toll_probe`). Run `tests/convoy_playtest` with `--fixed-fps 60` a few times after changing `TRAFFIC`, `WAVES` or a hold, with and without `-- signs`.

## The Merge

In the Crucible a fallen robot leaves its weights on the floor for whoever takes them up first (def key `model_merge`, level `crucible`), and the foundry pours what the robots took.

`ModelMerge` (`scripts/systems/model_merge.gd`) lays them down, sends the robots, winds the player's share down and keeps the mould.

* **Weights.** A HULL, a GUN or LEGS by the kind of who fell (`GIFTS`), from 40 health up and not over lava. They lie for 16 s, eight at most, and take 30 damage.
* **A robot.** The nearest in the fight within 20 m goes there with `EnemyBase.driver` set, so it does not shoot, two at a time. It bends down for 1.1 s and then has up to 80 more health, is a tenth larger, and has a fifth off every hit, its next shot 1.4 times as soon or a quarter more pace, three layers at most. After 8 s on the way it gives up.
* **A player** who walks over them has 1.5 times the damage, 1.25 times the speed or 0.6 of every hit for 15 s (`GameState.merged`).
* **Shot**, they go up: 110 damage in the middle of 4 m, half at the edge, a throw, and whatever weights lie beside them. Under a robot that came for them it is GARBAGE IN (+75).
* **The mould** over the monolith fills with every layer a robot takes. When the `pour` task is done it comes out as the kind they took most from, with 1.5 times its health plus a quarter for each hull, 0.85 of its cooldown for each gun and 1.08 of its speed for each pair of legs, four of each at most. An empty mould pours one skitter and pays 500.
* **How often.** With a player who brings a robot down every 3 s and picks nothing up, robots took 12 of 22 weights in 120 s (`tests/model_merge_probe -- soak=120`, one run).
* **Changing it:** A new kind of robot in that level whose weights are not a GUN needs its place in `GIFTS`. `HitShell.grow` may be called again on the same robot. The player's share is read by `damage_mult` and `move_speed_mult`.

## Watermark

The Tidecore Basin is run by an image model that edits what the player sees (def key `watermark`, level `water_world`): it takes robots out of the picture and puts false ones in. The water shows what is there.

`Watermark` (`scripts/systems/watermark.gd`) edits, `WaterMirror` (`scripts/fx/water_mirror.gd`) draws the reflections, `Forgery` is a false robot, `LayersPanel` lists who is out.

* **Cut out.** A selection stands round an awake robot over open water for 1.4 s; a hit in that time calls it off. Then everything it draws is on no render layer for 20 s and the radar leaves it out, and it fights on. A hit shows it for 0.7 s. An edit comes every 7.5, 6 or 4.5 s by difficulty, a cut and a generation by turns, 1, 2 or 3 of each at a time.
* **Generated.** A fake is made after an ANGLER, RAPTOR, WHIRLWIND or BREAKER in the fight, over open water, and stays 18 s. Its rounds hit nobody and one hit bursts it, on which the model cuts out a real robot at once.
* **The mirror.** Each mesh of a robot gets a second instance on the RenderingServer whose vertex shader turns it over at the water's height, and which draws only where `water.gdshader` has written 5 into the stencil. No second camera, so split screen has it for nothing. Measured against a true mirror it is 1.2 to 1.3% of the picture's height off.
* **Can it be found?** From 81% of 4,741 places on the decks a robot over the basin shows in the water within a 4 m step, from 37% without one (`tests/watermark_probe`).
* **The wash.** A blast of a grenade or more in the water clears every edit within 7 m and up to 9 m over it, and the model leaves those robots alone for 16 s. A shark that falls back in clears 4.5 m.
* **The tide** (`FloodSurge`) lifts the mirror with it. While it is up the model takes 0.65 of its time and one more of each.
* **Changing it:** A visual that a robot swaps by `layers` would be lost when it is painted back. The mirror is no node, so nothing that walks a robot's meshes meets it. False robots are in group `generated`, in no group a robot is in. `tests/watermark_shot -- only=agree` measures that the reflection stands where a mirror would put it.

## Transfer Learning

Five levels' own rules can be lent to another: by the campaign map for a replay ([[meta-systems#Transfer Learning]]) and by ARCHON, which remembers them.

`Transfer` (`scripts/systems/transfer.gd`) starts one beside the level's own and announces it after 2.5 s. `RuleBook` (`scripts/systems/rule_book.gd`) holds names, colours, texts and `TAKES`, and loads nothing.

* **What is lent.** The eye (`AttentionHead`), the cold (`ColdFront`), the beat (`Groove`, at `AudioBus.music_bpm` of the level's song), the dark (`EchoSight`) and `Lightness`, a quarter of the gravity for players and robots. `Transfer.make(kind, extent, bpm, heading)` makes any of them, each with a `dismiss()` that puts back what it changed.
* **What fits.** 19 levels take 44 rules between them. Eye and cold need the sky; a front also needs a lee that whoever walks at the warning reaches from every place on a 6 m grid, which left it out of Maple Grove Plaza, the GROK Black-Site, the Hollow and the Sunblind Expanse. The dark goes where no lava is, the low gravity where a roof is. No level is lent the rule it has.
* **Together.** `Transfer.coming` keeps an eye shut while a front is on its way, whichever of the two is the level's own.
* **Changing it:** `RuleBook` must not name a class that loads `EnemyBase`: the map reads it. `Transfer.make` is the one place that starts such a system outside its own level, for `ArchonMemory` too; `GameState.transfer_rule(level)` says which rule a level is being played by. A level whose walls, sky, lava or music change may no longer fit what `TAKES` lends it: `tests/transfer_probe -- levels=<id>` measures it (a lee in reach of every corner, the song's tempo).

## Autocomplete

The GPT Foundry reads a player's moves as words and predicts the next one (def key `next_token`, level `gpt`). While it is sure, its robots do not miss. Whoever then does something else has them shoot at a ghost.

`NextToken` (`scripts/systems/next_token.gd`) reads, predicts and prints; `TokenRose` (`scripts/ui/token_rose.gd`) shows the odds round each player's crosshair.

* **Words.** Every 0.45 s, or at once for a jump and a dash, what the body does becomes one of eight words. The last 14 lie on the floor as tiles, and up to 3 predicted ones ahead of the player.
* **The model** is an n-gram of up to three words that backs off to shorter ones. A count fades to 0.88 each time its context comes up, so a new habit beats one of thirty repeats after six. A random walk leaves it sure in about a fifth of its first 160 words, and next to never later.
* **Sure** means 60% (50% in the purge). Then `EnemyBase.scatter_aim` leads the target by 0.7, 0.88 or 1.0 of the way (EASY, NORMAL, HARD) and keeps 0.7, 0.5 or 0.3 of its spread. A gunner at 16 m hits a player who runs across with 0% of its rounds alone, and with about 10, 50 and 100% then.
* **Perplexed.** 0.12 s of anything else while it is sure and a robot within 45 m fights the player: for 2.6 s they aim at who would have run on, with `pace` 0.5 and `soak` 2. It rests 3 s more before it can be surprised again.
* **Not through `scatter_aim`:** OPTIC's beam and SERVER's cleaver ask `EnemyBase.aim_mark`. The cleaver is thrown ahead of a player the level is sure of, and both go for the ghost of one it is not.
* **Changing it:** A robot that shoots without `scatter_aim` takes its mark from `EnemyBase.aim_mark`, or it neither leads nor misses with the others. A new move of the player's is a word: a row in `Word`, `WORDS`, `PRIOR` and `strings.csv`, a line in `doing` (`tests/next_token_probe`).

## Still at Work

Seven robots of the first level never got the 03:14 order and are still at work (def key `day_shift`, level `01`). Loudspeakers repeat it when they see a player, unless they are shot down first.

`DayShift` (`scripts/systems/day_shift.gd`) raises the loudspeakers (`Horn`) and drives the robots (`Worker`) through `EnemyBase.driver`.

* **At work** a robot is out of group `enemy` and in `enemy_phased`: no aim help, radar, blast or head count finds it. A lamp on its head says which side of the order it is on: blue, red once it has heard, green once it never will.
* **A loudspeaker** begins when a ray from a player's eyes to it is clear within its `sees`, or a player is within 9 m, so a shot at it is always possible. After 6 s (longer on EASY, `tier_tell`) the order goes out at 15 m/s as a ring on the floor (`shaders/order_wave.gdshader`), and each robot takes 0.9 s to understand it. A loudspeaker that falls stops the ring where it is.
* **Spared** robots pay 100 each (`GameState.note_kept`), take 0.4 of what hits them, and lend a hand when a robot within 20 m goes for the player: an uncharged HIJACK renewed for 3.9 s at a time, under `OVERLOAD_MIN_LIFE` so that it never ends in a blast, and given back after 2.5 s of quiet.
* **A player's shots** are forgiven up to 0.3 of a robot's health. Then it is a robot like the others.
* **The farewell:** when the task in `bye.after` is done they line up at the exit.
* **Changing it:** One that helps is given back with `_cleanup_hijack`. A new job is a case in `_work` and `_tool_for` and lines in `LINES` with rows in `strings.csv` (`tests/day_shift_probe`).

## The Hole in the Yard

A black hole hangs 3.1 m over the middle of the Singularity Core (def key `event_horizon`, level `titan`). It bends what passes it, for the eye and for a bullet alike, and eats what comes too near.

`EventHorizon` (`scripts/systems/event_horizon.gd`) is the hole, `LightBend` (`scripts/systems/light_bend.gd`) its law for everything that flies.

* **One law.** `LightBend.turn` bends a heading as a black hole bends light, let go of toward the rim (4 times the hole). `singularity.gdshader` marches every pixel's ray by the same line and shows what is where it lands, so a shot at what is seen hits it (97% of 302 pixels, `tests/event_horizon_shot` with `only=agree`). Without a hole `LightBend.on` is false and nothing pays for it.
* **Guns.** `Weapon._do_hitscan` walks the legs of `LightBend.path`, unless something stands on the near side of the hole. A kill after a turn of 4 degrees is a GRAVITY ASSIST. A `Projectile` is steered and slowed (`clock`) and swallowed at the edge. A robot does not see through the black (`hides`). The Tesla's beam walks the same legs, and `ElectricBeam` draws it along them.
* **What it eats.** What is loose in its reach (thrown, stunned, staggered) at any time; every 20 s, after 2.4 s of glowing floor, it feeds for 4.5 s on what stands too. A crouch holds. With no player within reach plus 24 m it waits.
* **Robots** in reach are slow (`EnemyBase.pace`, down to 0.4). One that falls in is the player's kill if a player loosened or hurt it; its loot is thrown back out. A player loses 35 and is thrown out.
* **It grows** by 5% a meal up to half, and by half over the task `swells`. When the task `dies` is done it collapses and throws back what stands round it.
* **PROMETHEUS** in its reach cannot fold space (`EnemyTitan._try_blink`) and has a `soak` of 1.5. Over the edge it loses an eighth of its health and folds out on the far side of the player.
* **Changing it:** A new way to shoot asks `LightBend.path` (a hitscan) or `steer` and `clock` (a round), or it flies straight through what the player sees bent. `LightBend` must not name a class that loads `EnemyBase`. A body that ought to fall in without being an `EnemyBase`, a grenade or a pickup needs a line in `_pull_bits` (`tests/event_horizon_probe`).

## What ARCHON Remembers

ARCHON takes the rule of another level into the Mind Cathedral with every wave (def key `memories`, level `archon`), and a player can shoot a rule out of it.

`ArchonMemory` (`scripts/systems/archon_memory.gd`) moves five `SnowGlobe`s (`scripts/systems/snow_globe.gd`) round the boss and runs what is in them.

* **The rules** are the levels' own systems, built when the shield goes up (`EnemyArchon.shield_up`) and ended with `dismiss()` at the next: [[level-system#The Attention Head]], [[level-system#Cold Fronts]], [[level-system#On the Beat]], [[level-system#Lights Out]], and a quarter of the gravity as in [[level-system#The Crowd Vote]].
* **The deck** is shuffled once, the dark never first, and goes round. One rule a wave, two in the last phase; `ALONE` keeps the dark away from the eye and the beat. The eye stays shut while a front is on its way.
* **A globe** lets shots through while the shield is up. With it down (`laid_bare`) it has 260 health times the tier's; broken, its rule ends at once and is out of the deck. All five are the achievement CATASTROPHIC FORGETTING.
* **Ice** does not take hold of ARCHON behind its shield (`EnemyBase.cold_proof`). A front that finds it bare freezes it for 2.5 s: its clock stands still and what hits it counts twice.
* **Phases.** An exposure ends at `_phase_floor()`, just inside the next phase, so all three are fought.
* `EchoSight.fall` is above 0 here. It leaves the reflection probes alone then: a new mask makes a probe take a new picture, with ARCHON's brain in it.
* **Changing it:** The systems it runs are built and taken away in the middle of a level: what one changes outside itself (the level's light, a player's frost, the music's mix) it puts back in `_exit_tree` or `dismiss`. A new memory is a row in `KINDS`, a case in `_start`, and `_fill_<kind>` and `_move_<kind>` in `SnowGlobe`; what it cannot run beside goes in `ALONE`. A probe that wants ARCHON dead sets `hp.floor_health` to 0 first (`tests/archon_memory_probe`).

## The World Model

The OVERSEER's table shows the level it stands in, and what is done to the model is done to the level (def key `world_model`, level `overseer`).

`WorldModel` (`scripts/systems/world_model.gd`) surveys the static colliders four ticks after the level is built and puts a `Piece` on the board for every robot. `GiantPointer` (`scripts/systems/giant_pointer.gd`) is the OVERSEER's mouse.

* **A piece** takes no damage: its `Damageable` hands the hit to `struck`, which gives the robot 1.5 times as much with the same gun, shooter and kill style, from above, so that no shield is in the way.
* **Confidence** pays for it: 500 of damage, 55% for a grenade, 12% for a step. Left alone for 3 s it comes back at 4.5% a second. At none the model is lost for 12 s: the pieces stop, and a grenade on the board is a grenade.
* **A grenade** on the board is frozen there, and a copy of its scene falls for 1.35 s at the mapped place with its reach set for its size (frag 13 m, EMP 22 m, HIJACK 14 m, VORTEX 18 m). It crushes what it lands on: 180 to a robot within 3.4 m, 45 to a player within 4.5 m.
* **A player** within 2.6 m of the board is over the horizon as a figure 1 / scale as tall. On the board every step is 40 to the robots within 4.5 m of the mapped place.
* **The pointer** follows for 1.5 s, is a hand for 0.75 s, and then presses on where the player was: 38 within 3.2 m, 160 to robots, nothing to anybody under a roof. It clicks as many times as the boss's phase. It stays down for 1.7 s, and a shot at it is a shot at the OVERSEER.
* **Changing it:** A new kind of hit has to reach `Damageable.apply_damage` on the piece with its `hit_weapon` set. A new grenade needs its radius among those `_fall` sets, or it lands 22 times as large and does what a small one does. `GiantPointer` lets go when `base_owns_tick()` says that the OVERSEER is not itself. `tests/world_model_probe`.

## The Context Window

The robots of the Uplink have one memory of six lines between them, and who is not in it has been forgotten (def key `context_window`, level `uplink`).

`ContextWindow` (`scripts/systems/context_window.gd`) keeps `lines`, the oldest first; `write()` adds one and pushes out the first of seven. `ContextStrip` (`scripts/ui/context_strip.gd`) shows them on each player's part of the screen.

* The robot nearest a player it sees is the `typist`: 2.4 s, with the line over its head. Shot, stunned or reeling it writes nothing. The next one starts 3 s after a line.
* A line about a player brings the four nearest robots within 30 m. Three at once bring an android and a seeker, 25 s apart and 8 robots in all at most.
* What pushes lines out: a robot shot (one), a phone, printer or fridge hit (three, then 10 s rest; idle robots within 24 m go and look), and a remark about nothing every 5 s.
* With no line about a player, a robot that has not seen one for 1 s loses track and walks back to its post. While it knows nothing it shows a question mark, feels somebody only from 5 m, and takes 2.5 times the damage of the first shot.
* [[level-system#Prompt Injection Terminals]] write a line as well. All robots but set pieces are jailbroken while it is in the window, and nobody types.
* **Changing it:** `EnemyBase._alert_allies` does nothing in that level. A new way for a robot to learn where the player is has to write a line, or it knows what the window does not. Anything that ought to disturb the robots' thinking there is a `write`, and pushes the oldest line out. `tests/context_window_probe` has a case per robot type of the level; add one.

## The Gene Pool

Last Stand breeds each wave from the one before it: who hurt the players most has the most children (level `horde`).

`HordeDirector` (`scripts/systems/horde_director.gd`) runs the waves, `GenePool` (`scripts/systems/gene_pool.gd`) keeps score and breeds, and `GeneShow` (`scripts/systems/gene_show.gd`) shows the parents in the lull. A wave has `5 + 2 * wave` points to spend.

* A robot is worth what it took off the players' health, plus 0.2 for each second it lived (60 at most). The best of each kind may breed, the best three kinds do, and 65% of the next wave's points go to their children, 3 to 2 to 1. The rest is new.
* Genes run from -2 to 4: hull is 18% health a step and 6% size, legs 8% speed, trigger 8% off the time between attacks. A child has one a step up and, half the time, another a step down. From 2 up the name says it (QUICK BRUTE), and legs leave a trail, trigger a glow.
* The damage class that did at least 35% of the last wave's work, and more than any other, does 0.6 to the children (`EnemyBase.hide_class`, `DamageMatrix.HIDE`). Grenades, melee and hazards have no class.
* Three parents stand over the supplies for 12 s. One shot takes one of them out of the pool, and its kind out of the whole next wave. The first 0.8 s take no shot, because the last round of the wave is still in the air.
* Every robot has 6% more health per wave and the difficulty's share, through the `_mult`s. It was written to `max_health` before, which every kind sets itself.
* **Changing it:** A robot of the pool gets its genes through the `_mult`s before `add_child` and its looks after `_ready`; a new gene is a row in `STEP` and something a player can see. Making a robot's model bigger goes with `HitShell.grow`, or shots fly through what was added. `DamageMatrix` must not name `GenePool` (a gun would load `EnemyBase`). `tests/horde_probe`.

## The Lift That Dreams

The lift out of B-7 opens on one break room over and over, and one thing in it is made up (def key and task type `dream_lift`, level `sublevel`).

`DreamLift` (`scripts/systems/dream_lift.gd`) goes SHUT, WAITING (its task is on), RIDING, ROOM and DONE. The task is done when the doors open in the level again. `DreamRoom` (`scripts/systems/dream_room.gd`) holds 25 things of 20 kinds, each with a `_draw_<key>(thing, on, wrong)`.

* Two cabs: 1.5 s into a ride, with the doors shut, everybody in one is put at the same place in the other. Cameras see 42 m meanwhile and the level's nodes leave group `objective`.
* `_draw_up()` plans seven floors: the room as it is; five with one thing wrong, from what is seen at a glance to what has to be looked for, one of which (4th to 6th) has nothing wrong; and one where all but one thing is made up.
* A shot is an answer once no robot is left on the floor, and all that one blast hits is one answer. A wrong one marks the thing and brings a robot (two from the 4th floor on). Getting back in says that nothing is wrong: if something was, the floor comes again with another.
* After 45 s on a clean floor the made-up thing crackles, after 72 s it flickers.
* The room has its own navigation region, enabled only while somebody is there. The lift holds surprise events (group `holds_events`) for the length of the ride.
* **Changing it:** A new thing in the room is a row in `DreamRoom.THINGS`, a `_draw_<key>` that draws it right and made up and returns the box a shot hits, and a name in `strings.csv`: `tests/dream_lift_probe` checks that the two look different, that the box holds what is drawn and that it can be hit. Things are in group `shot_panel`.

## The Constitution

The robots of the vault obey a law of two words on four tablets, and a shot at a word turns it to the next (def key `constitution`, level `claude`).

`Constitution` (`scripts/systems/constitution.gd`) is OPEN, IN_FORCE (18 s) or in COMMITTEE (9 s). A law passes 1.8 s after the last word was turned; the first word only offers kinds that are still about, and says how many.

* HELPFUL hijacks the three nearest of the kind within 60 m for the length of the law. HARMLESS makes the law their `EnemyBase.driver`: they stand, turn to the player and are polite. HONEST gives them a `Damageable.soak` of 2 and a line over their head that is seen through walls (`admits`), and they give at least 0.5 s of notice before an attack.
* A hit by the player on a HARMLESS robot breaks the law: all of that kind are HOSTILE for up to 12 s.
* `answer_to(kind)`: with every law the vault makes the most numerous other kind HOSTILE (`EnemyBase.pace` 1.3, and that much sooner to fire). The tablet shows it before the law passes.
* While `GameState.carrying` ([[level-system#Haul Payload]]) the law does not run out and there is no answer; what is written on the tablets when the core is shouldered becomes law. Put down, it has 4 s left. A broken law is not kept by carrying it.
* The tablets' words are in group `shot_panel`: a hit gives no marker and no OVERLOAD.
* **Changing it:** `_free` undoes what a law did to a kind (`EnemyBase.codex_key`). A new kind of robot in that level needs a line in `KINDS` and a plural in `strings.csv`; a robot with a wind-up of its own keeps it in `_windup` or `_winding`, or `admits` does not know of it (`tests/constitution_probe` times 7 kinds).

## The Crowd Vote

A stadium screen over the yard on which the robots' chat votes on the next rule of the level, and every hit on a half is a vote for it (def key `crowd_vote`, level `grok`).

`CrowdVote` (`scripts/systems/crowd_vote.gd`) rests 7 s, asks for 12 and rules for 15 to 20. A poll is one rule good for the player against one bad, drawn from two bags of four, so none comes again before the others have been.

* The chat votes 8 to 20 at a time, 0.75 of it for the bad rule: left alone it wins 200 polls of 200. A hit adds 0.5 votes per damage; about 550 damage wins nine polls in ten.
* Good: LOW GRAVITY (players and robots at a quarter), SLOW NEWS DAY (`pace` 0.5, cooldowns too), CIVIL DISCOURSE (the four nearest are hijacked), CHAIN REACTION.
* Bad: THE FLOOR IS LAVA (feet under 0.5 m burn after 3 s; robots' do not), DOXXED (six idle robots hear where you are), VERIFIED ROBOTS (`Damageable.soak` 0.5), GOING VIRAL (`pace` 1.5).
* `_lift` undoes a rule; anything a rule sets has to be put back there. `soak` is halved and doubled, never set: [[level-system#Tool Use]] changes the same number.
* The screen's roof is out of reach but for LOW GRAVITY and a run off the watchtower.
* It is in `holds_events` until the task in `until` is done, so it never overlaps a CHAT POLL.
* **Changing it:** `pace` slows a robot's walk and rate of fire; a move a subclass makes by itself keeps its speed. The halves are `Damageable`s in group `shot_panel`: a hit gives no hit marker and no OVERLOAD. `tests/crowd_vote_probe`.

## The Attention Head

An eye the size of a moon over the level's landmark that opens twice a minute, and while it looks burns whatever moves in its light (def key `attention`, level `alien`).

`AttentionHead` (`scripts/systems/attention_head.gd`) goes SHUT, OPENING (2.6 s), LOOKING (4.5 s), with a clock on the screen for the last 6 s before it looks.

* `sees(at)` is one ray from a body's chest towards the eye. The eye's light is a shadowed sun along the same line, and the level's own light goes down by `DIM` meanwhile, so the shade on the floor is where it cannot see.
* A player in the light who moves faster than `STILL` fills a measure in 0.45 s of walking (a crouched step takes twice that, a sprint less) and is struck for 24 (0.7 / 1 / 1.35), then spared for 1.1 s.
* `hold(robot)` is asked by `EnemyBase` between its state and its move: a lit robot does not walk but goes on shooting. Moves a subclass makes by itself are not held, so what leaps or charges (dog, skitter, ravager) burns, for 340, and is spared for 1.1 s after it, or the stagger of one strike earned it the next.
* A thrown robot (`was_thrown`: a shove, a blast, OVERLOAD, a Bumper) burns too, and is the nearest player's kill (NOTICED). Hijacked robots are left alone.
* A `FloodSurge` that is `coming()` and a player's death shut it: a hold is never asked to stand still in rising acid.
* **Changing it:** Not being held is right for a leap and wrong for a walk: `tests/attention_head_probe` has a case per type; add one.

