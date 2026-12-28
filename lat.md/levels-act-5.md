# Levels, Act V

What is special about `frostbreak`, `water_world`, `desert`, `neon`, `museum`, `guardrails`, `hivemind`, `airgap` and `descent`.

## Cold Fronts

A wall of ice wind that crosses the level over and over (def key `cold_front`, level `frostbreak`): it freezes robots and hurts players that stand in the open, and spares what has something solid upwind.

`ColdFront` (`scripts/systems/cold_front.gd`) has three phases: CALM, WARN (7 s) and BLOW (16 m/s, 20 m deep, so 1.25 s at any one spot).

* `lee(p, up)` is the whole rule: one ray on the world layer, 9 m against the wind, at 1.0 m, or 0.5 m for a player who crouches.
* The map on the floor (`shaders/wind_lee.gdshader`) is that ray once per square metre, about 9,000 of them over 1.5 s, cast again for every front: cover that was shot away shelters nobody.
* Robots it touches get an `IceShell` ([[enemies#Frozen Robots]]). Players are bitten every quarter second through `Damageable`, and `Player._current_speed` asks `ColdFront.drag_on`. `Player.set_frost` grows ice in from the edges of the picture (`shaders/post_process.gdshader`).
* The clock over the meters is `SplitClock`'s, one per player: seconds until it is on you, and whether you stand in the lee.
* `rush` brings them faster between two tasks. On Frostbreak that is the whiteout hold ([[level-devices#Weather Shifts]]).
* A level that takes the key needs shelter everywhere. `tests/cold_front_probe` measures it on Frostbreak: from a 4 m grid of places, in each wind, on foot. Before the crossed windbreaks in the outer ring some places had none at all.
* **Changing it:** New geometry changes who is safe. A frozen robot has its processing switched off: a system that pokes a robot from outside asks `EnemyBase.ice` first, or its effect lands when the robot thaws, as a shove's throw did.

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

## The Deep Learner

A tunnel borer under open sand that goes where it hears feet (def key `deep_learner`, level `desert`): it bites what stands there, player or robot, and is in the open for three seconds each time.

`DeepLearner` (`scripts/systems/deep_learner.gd`) runs ROAM, HUNT, LISTEN, TELL, BREACH, REST. It is not an `EnemyBase`: it is in no enemy count, no radar and no wave.

* `hear(at, carries, who)` takes every sound. Players' steps and blasts arrive through `AudioBus.sounded`; walking robots are asked twice a second (`_ask_robots`). It follows the sound with the most metres to spare, and what it follows pales by `FORGET` a second.
* `open_at(p)` says whether it can come up: sand at the height of the floor for 2.4 m round, no lava, no breaker or mast within 3 m. `way_up` finds the nearest such place within 4.5 m, and there is none for who stands on a rock.
* `_strike` leads a runner by `LEAD` of the tell, so the ring opens ahead of them, and turning or stopping is the way out. Both the bite and the landing are marked with `StrikeZone.disc`.
* The bite takes 45 from a player (0.7 / 1 / 1.3 by difficulty), 420 from a robot and 160 from an `ObjectiveCore`. If it was following a player the kills are theirs (`GameState.apply_secondary_damage`, SWALLOWED).
* Its body is one `Hull` on layer 4 with a shape per ring. The mouth counts double, a blast in the mouth triple, and a blast that finds several rings counts once (`modify_incoming_damage`). Under the sand it cannot be hurt.
* **Changing it:** New geometry on the sand takes ground away from it and gives it to the player (`open_at`). `tests/deep_learner_probe` covers it; with `-- laps=6` and `--fixed-fps 60` it measures how often a runner is bitten.

## On the Beat

A level that runs on its own music (def key `groove`, level `neon`): robots attack on the beat, shots on it hit harder, and every 32 beats everybody stops to dance before they all fire at once.

`Groove` (`scripts/systems/groove.gd`) keeps `beats`, the song's position. It counts game time and leans on `AudioBus.music_time()`, which is the playback position plus the time since the last mix less the output latency.

* After the pause menu the song is somewhere else: the clock jumps forward to the same place in the bar, never back. In bullet-time `AudioBus.record_speed` slows the music with the game, so the two stay one.
* `cue(e, left)` is asked by `EnemyBase` every tick and holds a finished cooldown until `wind_up()` seconds before a beat the robot plays: every fourth from 1.7 s of cooldown, the two and the four, or all of them up to 1.0 s.
* `judge(shooter)` is asked by `Weapon` for every round through `GameState.beat_worth`: x1.5 within 0.095 s of a beat (NORMAL), a quarter more for each beat in a row up to x2.5, and back to x1 after a shot off it. Spraying hits a beat now and then and never keeps a run.
* In the break (`resting`) it is every free robot's `EnemyBase.driver`. Those that are stunned, hijacked, frozen or couriers carry on. The drop opens every cooldown for 0.1 s whatever a robot plays.
* `BeatRing` draws the beat, the run, the break's countdown and the drop round the crosshair, so nothing needs to be heard. `RobotModel` leans and lifts every model with `sway`, and a [[level-devices#Shock Floors]] turn is a bar.
* **Changing it:** A subclass that shoots without the base's telegraph, or charges on top of it, overrides `wind_up`; `tests/groove_probe` times 14 types, add a case. Guns ask through `GameState.beat_worth`, untyped: `Weapon` naming the class loads `EnemyBase` inside its own load and breaks the pickups' preloads.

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
* **Changing it:** Every robot there flies: the navmesh is flat and knows nothing of the cells that grow, so the level is in group `no_walkers`, which keeps a nemesis on foot out. A new way to look (a second camera, a mirror) has to be put into `look`, which works the view out from `player.camera` with its own maths. Anything but a pickup that is put on the field is buried or left hanging. The goals in the def come from odds measured with the real camera: measure again after changing `KEEP`, the size of a cell or the field of view.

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
