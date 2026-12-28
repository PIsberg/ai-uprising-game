# Level Devices

What a level def can put into a level: cover, traps, gates, machines, light and weather. Each has a def key, listed with its builder in `docs/LEVEL_DEF_KEYS.md`.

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
* `tests/ladle_crane_probe` checks it hunts, telegraphs 1.0+ s, pours on the player, the pool burns the player but not a robot in it (the pour sets `melts_robots = false`: a trap set for the player, unlike a level's beds, see [[level-devices#Hazards and Objectives]]) and cools away, it never pours outside its coverage, and that the Crucible coverage holds ring 2 and the escape while the ladle clears both towers by 2 m.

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

## Weather Shifts
<!-- lat: { "require-code-mention": true } -->
A survive wave's `weather` turns the level's own Environment against the player for the rest of the hold (`WeatherShift`).

* The distance fog thickens by `fog_mult` and can shift to `fog_color` over `fade` seconds; `gust` speeds up the level's weather particles (the builder names the snow emitter "Weather").
* Robots do not lose sight in fog, so keep the multiplier where near cover still reads: frostbreak's whiteout is x2.5 (x4.5 hid the yard inside 20 m).
* Completing the hold eases every value back to what it was captured at, then the node frees itself. Death does not reset it: fog cannot kill a respawned player.
* A blackout (`blackout`) cuts the level's lights, their lit fixture panels, the ULTRA VoxelGI and the god-ray shafts (group `level_light`), with `ambient_mult` and `exposure_mult` dimming the rest. The cut lights alone darkened sublevel by 7%, because emissives carry its frame; with `exposure_mult` 0.55 it is 24%. Alarm beacons and pickup glows stay lit.
* A task can carry the same `weather` spec as a wave: it starts when that stage goes live and clears when it completes. Sublevel's night-shift quota is fought in a blackout.
* A blackout also makes the whole floor dark for robot optics ([[level-devices#Darkness and Shootable Lights]]): past 9 m they lose a player who is not firing.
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

## Hazards and Objectives
Defines environmental challenges and mission completion criteria across generated maps.

* **Interactive Hazards:** Acid hazard pools, explosive volatile drums, moving defense laser barriers, and Tesla shock coils.
* **MELTDOWN (robots in a bed):** a `LavaHazard` bed burns the player on its full footprint and, with `melts_robots` (the default), melts any grounded robot inside an inner slab inset `ROBOT_INSET` (0.7 m) from every edge that `was_thrown()` (in the air from `EnemyBase.launch`, or landed from one under `THROWN_GRACE` 2.5 s ago), so a chase brushing the shoreline is safe, a robot that spawned or wandered in wades through as before (12 levels author robots in their channels) and a throw that lands past the inset is a kill. A plain robot takes `ROBOT_MELT_MULT` (4) times `damage_per_tick` per tick, a boss (`score_value` >= 1000) the plain tick, and a `water` bed also EMP-stuns the robot `ROBOT_WATER_STUN` (1.2 s) each tick as it drowns. Flyers (`hover_height`) and swimmers (`submerge_depth`) are skipped. A kill the bed finishes calls `GameState.note_environmental_kill(kind, pos)` with `kind` "lava" or "water": `MELTDOWN_BONUS` (150) on top of the robot's own `add_kill`, `stat_meltdowns` for the debrief, the `environmental_kill` signal (HUD flash MELTDOWN! / SHORT CIRCUIT!, a MACHINE FEED line) and a one-time hint. Robots are duck-typed in `lava_hazard.gd` (group "enemy", `Damageable`, `score_value`), never named: naming `EnemyBase` there closed the script load cycle Salvage documents and left `pickup.gd` unloadable.
* **A thrown robot is a projectile (scrap physics, `EnemyBase._tick_launch`):** while launched, a slide collision with something solid whose normal is mostly horizontal at `IMPACT_MIN_SPEED` (4.5 m/s) or more ends the flight and `_slam`s the robot for `IMPACT_DMG_PER_MS` (7) per m/s (`_launch_wall`); a robot found by a sphere query `IMPACT_REACH` (0.9 m) ahead is bowled (`_launch_bowl`): both take 0.6 of that, the one hit is `launch`ed on with `IMPACT_BOWL_KEEP` (0.7) of the velocity unless it is a boss, and each robot is hit once per throw (`_bowled`); landing from more than `FALL_FREE_M` (3 m) above the throw's peak-to-floor drop costs `FALL_DMG_PER_M` (16) per metre past it (`_land_from`). A throw whose clock runs out in the air keeps flying until it lands (capped at `LAUNCH_MAX_AGE` 4 s). Kills these finish are environmental kills of kind "impact" or "fall": `SCRAP_BONUS` (100), `stat_scrapped`, HUD SCRAPPED!, the feed's "scrapped" pool and the "scrapped" hint. `tests/scrap_physics_probe`.
* **Blasts throw robots (`BlastPush`):** a grenade or splash round the player set off calls `BlastPush.throw(body, centre, falloff, shooter)` on every robot in its radius: `launch()` outward at `PUSH` (7.5 m/s) and up at `LIFT` (6 m/s) at the centre, `EDGE` (0.35) of both at the rim, so a robot by a bed can be put in it. Bosses, flyers, swimmers and dead robots are not thrown, and a robot's own projectiles throw nobody. The player's melee shove (`melee_knockback`) and OVERLOAD also `launch()` a robot now (0.5 s and 0.6 s throws; anything else is still pushed by velocity), so every shove counts as a throw. The ladle pour (`LadleCrane`) and a `FloodSurge` bed set `melts_robots = false`: traps for the player, not a tide that deletes a wave. `tests/meltdown_probe`.
* **Mission Objectives:** Extermination waves, defense node holdouts, power core sabotage, and extraction beacon activations.
