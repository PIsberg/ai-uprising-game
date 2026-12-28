# Levels, Act VI

What is special about `crucible`, `lava_world`, `lightsout`, `titan`, `restore` and `archon`.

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

## Fewer Bits

BEHEMOTH-X, the boss of level `crucible`, is cast again with fewer bits whenever it walks into metal that the crane's ladle poured: FP32, INT8, INT4, 1 BIT (def key `fewer_bits`).

`FewerBits` (`scripts/systems/fewer_bits.gd`) finds the `EnemySmasher` and the [[level-devices#Ladle Cranes]] of the level by itself. Both hunt the same player, so whoever keeps moving leads one through what the other leaves.

* **A cast** takes 1.5 s: 0.4 s to a puddle, 0.35 s there, 0.75 s up again. `FewerBits` is its `driver` for that long. It costs a tenth of its health, takes the pool away, and pools do nothing to it for 3.5 s after.
* **Fewer ways:** `EnemySmasher.ways` is 0 (any), 8, 4, 2. It snaps from one to the next, never during a blow, and holds still for somebody on the border of two. Smash, slam and rake go along them, 30, 44 and 64 degrees wide; the slam reaches 13 m along them, not 10 m all round. Two ways are one line, and it turns by 90 degrees after each blow (`axis`).
* **What is lit is what is hit:** `_light_lanes` and `_meets` take their lanes from the same `lanes()`. The lanes also lie on the floor the whole time, in blue.
* **Quicker:** cooldowns x 0.85, 0.7, 0.55 (`haste`), and it charges as a rook goes, up to 1.45 times as fast. **Softer:** 0.22, 0.28, 0.36 and 0.5 of a hit goes through, 1.2 while it is molten.
* **The cubes** are the cells of 0.36, 0.85 and 1.9 m that its surface goes through, taken from the mesh when the level loads (`take_cells`, about 60 ms), a `MultiMesh` per limb and cast on the limb itself: 1762, 321 and 92 of them. `shaders/voxel_robot.gdshader` colours each from its place in the robot's own picture.
* **How hard** it is for the bot (`tests/fewer_bits_playtest`, `--fixed-fps 60`), 5 seeds each on NORMAL: 37 to 100 s and hit by 29 of 159 blows of the last three casts when it steps between the lanes, 36 to 62 s and 42 of 124 when it does not. 7 of the 10 came to one bit. Without the rule 35 to 45 s. HARD: 54 and 109 s, EASY: 26 and 31 s.
* **Changing it:** A new blow of the SMASHER's asks `_meets` for its hit and `_light_lanes` for its light, takes its direction from where it faces and calls `_struck` at its end, or it hits where nothing is lit (`tests/fewer_bits_probe` stands somebody every 5 degrees round it). Its real mesh is at `layers` 0 meanwhile, so what paints a robot by its materials does not show on it. Not to be confused with the QUANTIZER, a robot.

## Temperature

The Vulcan Forge runs at the temperature a language model is sampled at (def key `temperature`, level `lava_world`). A player cools or heats it by shooting bottles; its sea and its robots follow.

`Temperature` (`scripts/systems/temperature.gd`) holds the value, `TemperatureBar` (`scripts/ui/temperature_bar.gd`) shows it, `basalt.gdshader` draws the plates.

* **The value** starts at 1. A blue bottle takes 0.9, a red one gives 0.7, and it drifts back at 0.035/s to where it rests: 1, or 1.5 from the warden's fall to the end of the hold. A bottle hangs there again after 18 s.
* **Plates.** Every bed is covered with six-sided columns, gathered into plates of about 34 m2, 228 in all. Each has a melting point between 0.43 and 0.71, lower toward the middle of its bed. It rises when the value is 0.08 under that, as fast as the cold spreads from the bottle (24 m/s), glows over the last 0.1, and lets go 0.9 s after. Who stands in the sea when it sets is lifted out.
* **Falling in.** A robot on a plate that sinks counts as thrown, so the bed melts it. A bed under plates does not burn who stands 0.35 m over it (`LavaHazard.over`); a flood has no plates and stops burning (`crusted`).
* **Cold** (under 0.5): `cue` opens every robot's cooldown so that its shot falls on the volley, every 1.6 s, and `spread` is 0 (0.4 on EASY). Measured on a strafing player with 12 robots awake: 91 damage a second at 1.0, 61 in the cold, 38 in the heat (NORMAL, one run of 30 s each; three runs at 1.0 gave 81 to 91).
* **Hot** (over 1.35): twice the spread, a random pause, every 3 s one robot in the fight hijacked for 3.6 s without a charge, and gouts of lava at the players, 16 damage where the floor has been lit for 1.4 s.
* **Changing it:** The plates are `LavaHazard.heat`, `over` and `crusted`. New geometry over that sea keeps its underside above 1.05 m, or a plate comes up through it. The rule for `wind_up` ([[levels-act-5#On the Beat]]) counts here too. `tests/temperature_probe`.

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

## What ARCHON Remembers

ARCHON takes the rule of another level into the Mind Cathedral with every wave (def key `memories`, level `archon`), and a player can shoot a rule out of it.

`ArchonMemory` (`scripts/systems/archon_memory.gd`) moves five `SnowGlobe`s (`scripts/systems/snow_globe.gd`) round the boss and runs what is in them.

* **The rules** are the levels' own systems, built when the shield goes up (`EnemyArchon.shield_up`) and ended with `dismiss()` at the next: [[levels-act-4#The Attention Head]], [[levels-act-5#Cold Fronts]], [[levels-act-5#On the Beat]], [[levels-act-6#Lights Out]], and a quarter of the gravity as in [[levels-acts-1-3#The Crowd Vote]].
* **The deck** is shuffled once, the dark never first, and goes round. One rule a wave, two in the last phase; `ALONE` keeps the dark away from the eye and the beat. The eye stays shut while a front is on its way.
* **A globe** lets shots through while the shield is up. With it down (`laid_bare`) it has 260 health times the tier's; broken, its rule ends at once and is out of the deck. All five are the achievement CATASTROPHIC FORGETTING.
* **Ice** does not take hold of ARCHON behind its shield (`EnemyBase.cold_proof`). A front that finds it bare freezes it for 2.5 s: its clock stands still and what hits it counts twice.
* **Phases.** An exposure ends at `_phase_floor()`, just inside the next phase, so all three are fought.
* `EchoSight.fall` is above 0 here. It leaves the reflection probes alone then: a new mask makes a probe take a new picture, with ARCHON's brain in it.
* **Changing it:** The systems it runs are built and taken away in the middle of a level: what one changes outside itself (the level's light, a player's frost, the music's mix) it puts back in `_exit_tree` or `dismiss`. A new memory is a row in `KINDS`, a case in `_start`, and `_fill_<kind>` and `_move_<kind>` in `SnowGlobe`; what it cannot run beside goes in `ALONE`. A probe that wants ARCHON dead sets `hp.floor_health` to 0 first (`tests/archon_memory_probe`).
