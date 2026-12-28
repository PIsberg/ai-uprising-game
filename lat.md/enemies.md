# Enemy State Machines and Roster

Enemies in the game inherit from a base CharacterBody3D and follow state-driven behaviors.

## Enemy Base State Machine
<!-- lat: { "require-code-mention": true } -->
The class `EnemyBase` (`scripts/enemies/enemy_base.gd`) implements a finite state machine:
* **States:** `IDLE`, `PATROL`, `ALERT`, `CHASE`, `ATTACK`, `STAGGER`, `DEAD`
* A `Damageable` node child manages enemy health, armor, and death callbacks.
* **States the base runs first:** `_physics_process` handles a throw, an EMP or jailbreak, a hijack, a rogue fork, a reward rewrite and a courier run before any AI, and `base_owns_tick` says when one of them is on. A subclass that runs its own moves ahead of `super._physics_process` (a leap, a pounce, a slam wind-up, a beam, a grab) checks it first, drops the move in flight and hands the tick over, and GUNNER and WARMECH, which count their spin-up and burst down after it, check it too; MENDER and AEGIS, which replace the loop, do the same. Without it an EMP never stopped a wind-up already begun (`tests/emp_windup_probe`) and an EMP'd or hijacked MENDER kept healing (`tests/mender_disable_probe`).
* **Stuns and bosses:** every stun (EMP grenade, NOVA, OVERLOAD, a breach jam, a HIJACK or prompt injection a boss resists, deep water) is `EnemyBase.emp_disable`. A `boss_class` robot (`HIJACK_BOSS_HP` with its multipliers) counts overlapping stuns from when it went down, and on the tick it reboots hardens for `EMP_HARDEN` times the outage: another stun then only makes it clang and say so. `BossStunStrip` under the boss bar's health draws both clocks from `stun_share` (`tests/boss_emp_probe`).
* **Corners and walls:** `_move_toward` follows the navmesh, whose corners `NavigationAgent3D` ticks off in three dimensions; a robot built, scaled or hovering more than that off the floor corrects `path_height_offset` when it stands on one. Robots that fly go straight (`_fly_dir`) until they bump into something, and then by the same path until a ray to where they are going is clear. Both keep off the walls they touch, since the navmesh is baked for a robot half a metre wide (`tests/corner_walk_probe`).
* **Deck posts:** a grounded, non-boss robot with a `preferred_range` of `POST_RANGE` (15 m) or more that first moves while more than `POST_MIN_Y` above the floor is posted there. `EnemyBase._leashed` pulls every `_move_toward` target into `POST_LEASH` (4 m) of the post, at its height, on the navmesh, so a sniper or gunner on a vantage deck stops backing off it once ramps reach it. A hijacked robot is free (#490, `tests/deck_post_probe`).

## Reasoning Traces
<!-- lat: { "require-code-mention": true } -->
Robots float a short `<think>` line over their heads on real decisions: first contact, wounded, cover retreat, EMP, hijack, panic.

`EnemyBase._think` measures head clearance once; `ReasoningTrace.think` throttles (global gap, per-robot gap, on screen within RANGE, the Combat Callouts setting). New decision points call `_think(kind)` with a `LINES` key. `tests/reasoning_trace_probe`.

## Head Tracking
<!-- lat: { "require-code-mention": true } -->
Skinned robots turn their head (and spine) toward their target on top of the playing clip, so they visibly watch the player instead of staring along their body's facing.

* `RobotModel._build_head_track` mounts a `HeadTrackModifier` (a `SkeletonModifier3D`) on any rig where `HeadTrackModifier.chain_for` finds a head bone; `chain_for` adds the torso/chest/spine/neck bones that are ancestors of the head, 0.18 of the turn each, the head the rest.
* `RobotModel._update_look` eases a (pitch, yaw) look in the BODY's frame toward the target (`aim_height`: a player's eyes, a robot's chest) while ALERT/CHASE/ATTACK and not EMP'd, back to zero otherwise, clamped to `MAX_YAW_DEG` / `MAX_PITCH_UP_DEG` / `MAX_PITCH_DOWN_DEG`, and turns the modifier off at rest and on death. The modifier carries that rotation into skeleton space and splits it as powers of one quaternion, so it works whatever axis a rig's bones use.
* Skeleton3D restores the clip pose after modifiers run: read a modified bone pose inside `skeleton_updated`. `tests/head_track_probe`.
* Gun arms (#232): `EnemyBase.muzzle_on_bone` registers its bone through `add_gun_bone` -> `RobotModel.add_gun` -> `HeadTrackModifier.add_gun` (mounting the modifier on head-less rigs too, the SNIPER). After the head turn, `_aim_arm` swings the arm's pivot (`arm_root_for`: the first bone below the look chain or the body, skipping a `Shoulder` clavicle) so pivot -> muzzle passes through `aim_point`, by `arm_weight` (eased by `_update_look`), at most `MAX_ARM_DEG`. Throwers pass `aim = false` (BOWLER, SENTINEL); twin guns aim from between their barrels.
* Because the clip pose comes back after drawing, the modifier keeps every muzzle bone's drawn pose (`rendered_pose`) and `EnemyBase.bone_point` reads it, so shots leave the barrel where it is drawn. `tests/arm_aim_probe`.

## Physics Wrecks
<!-- lat: { "require-code-mention": true } -->
A dead robot's wreck is thrown by physics, so it goes off a catwalk edge, slides down a ramp and drops out of the air instead of toppling in place.

* `EnemyBase._classic_death_fx` launches a `WreckBody` (`scripts/fx/wreck_body.gd`), a RigidBody3D box the chassis' size on layer 0 / mask 1 (it never blocks the player), with velocities set directly (an impulse x mass on the first tick flung it 370 m): `PUSH` along the shot, `LIFT`, a `TIP` about up x dir. The robot stays in its place in the tree (levels watch it); the body writes the robot's transform each tick and carries the wreck fire upright. It settles after `SETTLE_TIME` (or asleep after `MIN_TIME`), then `_sink_wreck` sinks it. At `SETTLE_TIME` it settles only if it has been calm (slower than `MOVING`, 1.5 m/s, and turning slower than `TURNING`, 2 rad/s) for `CALM_TIME` (0.35 s) without a break; otherwise it keeps going until it has, or `HARD_CAP` (4.5 s). Frozen on the dot it hung in the air and sank there, and frozen the moment it was slow so did a wreck at the top of a bounce or hanging on an edge. A skinned rig also gets a `LimpLimbsModifier` (`scripts/meshes/limp_limbs_modifier.gd`): its limb bones lag the tumbling chassis and hang toward gravity on a damped spring, inside a 75 deg cone of the frozen pose and above the floor under them. It is a secondary-motion ragdoll, not `PhysicalBone3D`: the rigs' 41-270x import scales break physical bones.
* Bosses (score >= 1000) keep the scripted topple their kill-cam frames. Not per-bone ragdolls: the skinned rigs are 41-270x scaled and `PhysicalBone3D` loses that scale (#259). `tests/wreck_physics_probe`.

## Death Log
<!-- lat: { "require-code-mention": true } -->
A robot's death types its last log line over the wreck (`scripts/fx/death_log.gd`); the Reasoning Traces show what it decides, this shows how it ends.

* `DeathLog.log_death` runs from `EnemyBase._death_log` on `hp.died` (not `_on_died`, which subclasses override without super), at the body top + 0.25 m. It rolls `chance` (`CHANCE`, 0.45), waits out `GAP_MS` since the last line, and needs the spot on screen within `RANGE`; Combat Callouts off silences it. Bosses (score >= 1000) skip the roll and the gap, reach twice as far, and always print `BOSS_LINE`.
* The Label3D goes under the robot's parent, not the robot, because the wreck is freed under it: types out, rises `RISE`, fades, frees itself (group `death_log`). `tests/death_log_probe`.

## Health and Subclass Scaling
<!-- lat: { "require-code-mention": true } -->
To prevent scaling values from being overwritten, subclasses must:
1. Define base/initial values in `_ready` **after** calling `super._ready()`.
2. Apply modifications (difficulty, elite scaling) using multipliers: `_health_mult`, `_speed_mult`, and `_cooldown_mult` deferred via `_sync_stats`.
3. Avoid modifying basic properties directly before node initialization.
4. Run any timer the subclass keeps itself (a wind-up tell, a rest between leaps or beams) through `tier_tell` / `tier_rest`, which apply `_reaction_mult` / `_cooldown_mult` within the tier clamps: `_sync_stats` scales only `attack_cooldown`, so such a timer otherwise runs at the authored length on every tier (`tests/tier_tells_probe`).

## Collisions and Hijacking
Defines collision filtering rules and hijack-behavior mechanics.

* **Collision Layers:**
  * Layer 1: World geometry.
  * Layer 2: Player collision.
  * Layer 4: Enemy collision.
* **Sides:** a robot fights on one of three sides (`EnemyBase.side_of`, mirrored duck-typed as `Damageable._side_of`): 0 loyal, 1 the player's (`hijacked`: a HIJACK charge, an escort, a ridden chassis), 2 a ROGUE FORK (`rogue`). `Damageable.apply_damage` blocks robot-on-robot damage only between the same side. `_hijack_find_foe` picks the nearest robot on another side, so converted units and forks fight each other too.
* **Rogue fork:** `go_rogue()` (the ROGUE FORK skirmish event, `GameState._event_rogue_fork`) puts a robot on side 2: group `rogue`, collision layer `ROGUE_LAYER` (6: player + enemy, so robot fire and player fire both hit it), a magenta `_spawn_hijack_fx` glow and a ROGUE FORK `Label3D`, kill label prefixed ROGUE. Its brain `_rogue_process` is the hijack loop with no clock and the player among its marks (`_rogue_find_mark`: the nearest of the player and any robot on another side within `HIJACK_SEEK_RANGE`; `_hijack_zap` takes any Node3D with a Damageable). `_perceive` adds group `rogue` to the traitor priority, so loyal robots hunt it. `hijack()` on a fork calls `_cleanup_rogue` first: a charge turns it. `tests/rogue_fork_probe`.
* **Hijacking:** `hijack(duration, liberator, charge)` counts as one of the player's HIJACK charges unless `charge` is false, as it is for robots a level turns (escort, constitution, crowd vote, paper round). When an enemy is hijacked, they switch from Layer 4 to Layer 2 and target other enemies. Damage calculation blocks enemy-to-enemy damage unless their sides differ (above). A hijacked unit with `escort_goal` set (an escort task's ALIGNED unit) never burns out and walks its route instead of hunting.
* **Overload:** in a clock-driven hijack's last `EnemyBase.OVERLOAD_WARN` (2 s) `_hijack_process` hands over to `_overload_tick`: no zaps, an OVERLOAD tag and red flicker, and a run at `_overload_knot()` (the hostile with the most others within `OVERLOAD_RADIUS`, re-picked every `OVERLOAD_REPICK`). At 0 `_overload_blast()` hits every hostile robot within 6 m for `overload_blast_damage(dist)` (120 at the centre, half at the rim, boss-class half again), credited to the hijacker, then `_burnout()`. `FuseRing` draws that reach under the runner in `HIJACK_COLOR` (never red, the colour of what hurts the player), with a second ring closing on it as the fuse, and the tag counts `_overload_reaches()`, the list the blast itself uses. Escorts have no clock and `release_pilot` burns out without a blast (`tests/hijack_overload_probe`).
* **Phantoms:** during the MODEL HALLUCINATION event, `PlayerPhantom` decoys sit on Layer 2 in group `player_phantom` (never `player`). `EnemyBase._perceive` retargets a robot onto a phantom nearer than its current target, by the same distance rule as the hijacked-traitor priority.
* **Mislabeling:** `EnemyBase.mislabel(duration)` (an adversarial patch slapped onto a robot) moves it to Layer 2 and the `mislabeled` group with a red HUMAN tag. `_perceive` treats a mislabeled robot like a hijacked one, and `Damageable.apply_damage` lets its own squad's fire land on it. Whoever applied it owns the clock and calls `clear_mislabel`, because a timer in EnemyBase would never tick on subclasses that skip `super._physics_process`.

## Hit Shell

The movement capsule is not all a shot can hit: `HitShell` adds boxes for heads, shoulders and hulls that stand outside it.

* A `StaticBody3D` child on layer 9 (`HitShell.LAYER`, 256), sized per scene in `HitShell.BOXES` (23 robots), fitted by `EnemyBase._ready`. Nothing but a direct shot looks at that layer, so walking, blasts, melee and traps still meet a robot once, by its capsule.
* `HitShell.ray` is the cast for direct shots (hitscan, beam, the sweep of a thrown round, a piloted robot): a shell answers as its robot, and only on a layer the shot asks for, so a dead, cloaked or hijacked robot stays unhittable.
* `head_height` (SENTINEL 3.0, MAULER 2.55, BRUTE 2.4, BOWLER 2.65) puts the headshot band on the head where that is not where the robot looks from; `EnemyBase.head_y` answers with the `Eye` otherwise.
* `tools/hitbox_coverage.tscn` measures it: the SENTINEL was 25% solid and is 83%, the MAULER 29% and 86%.

## Elite Affixes
<!-- lat: { "require-code-mention": true } -->
The elite system (`scripts/systems/elite.gd`) upgrades standard hostile units into formidable variants with distinct combat twists:
* **SHIELDED:** Heavy armor plating, amplified health pool, flat damage reduction, cold blue tint.
* **VOLATILE:** High-explosive core that detonates violently upon unit destruction, damaging surrounding enemies and the player.
* **SWIFT:** Accelerated movement speed, faster attack animations, and shortened reaction delays with a bright teal glow.
* **WARDEN:** Immune to stagger and poise interrupts; forces tactical dodging rather than suppression fire.
* **SPLITTER:** Splits into two active `Skitter` swarmers upon fatal damage, punishing blind cluster clearing.
* **RETURNER:** A `GrenadeReturner` child catches a player frag (`Grenade`, not `hostile`) within `CATCH_RANGE` in its line of sight with more than `MIN_FUSE` left, holds it for `WINDUP`, then lobs a `hostile` charge (`hit_mask` world + player) that sticks where it lands. Damage or death during the wind-up fumbles: the player's own charge, with its original blast, drops at its feet. The director's counter to a frag habit (`AIDirector.frag_habit`, fed by `note_frag`). `tests/returner_probe`.
* **GROKKING:** After Power et al., 2022: a small network that knew its examples by heart at once and understood them long after. A `GrokCurve` child counts steps while the robot sees a player, one a second and `FIRING` (3) a second while anybody shoots, up to `STEPS` (32, 24, 18 by tier). Until then it aims `CLUMSY` degrees wide and its hits count `LAME`; after it leads its rounds (`lead`), or keeps `BLINK` of its spread if what it shoots is there at once, and its hits count `GOT`. An EMP wipes it, before and after. The plot over its head shows both curves. Measured with an android from 10 m on a player who turns every 1.7 s, over four runs: 18% of its shots hit before, 93% after, 61% for an ordinary one. Only robots that aim can have it (`fits`, the others come up SWIFT); half the elites of level `grok` do (`Elite.HOME`). The director's answer to somebody who never stands still. Its harm goes through `EnemyBase.harm()`, beside `gain`, which `Dropout` sets. `tests/grokking_probe`, `tests/grokking_shot`.

Each elite carries a spinning marker above its head whose SHAPE names the affix (`MARKER_SHAPES`): a sphere for SHIELDED, a spike for VOLATILE, a double-cone diamond for SWIFT, a pillar for WARDEN, a block split in two for SPLITTER, an upright ring for RETURNER and a disc with a needle on it for GROKKING. Colour (`AFFIX_COLORS`) is only the second cue, so the marker still reads for colourblind players.

## Nemesis System
<!-- lat: { "require-code-mention": true } -->
A persistent nemesis mechanic creates high-stakes grudge matches across campaign runs:
* **Promotion:** Elite units that kill the player can be promoted to Nemesis rank (`Elite.apply_nemesis`).
* **Visual & Combat Cues:** Marked by furnace-red glow, scaled model size (+10%), increased health/speed multipliers, and custom kill-feed alerts.
* **Taking a place:** `EnemySpawner` puts it in for the first robot of a level, not for a boss and not where the spawner is `plain`. In a level of group `no_walkers` (the Construct) one that neither flies nor is the kind that was called stays away and comes in the next level instead (`tests/nemesis_probe`).
* **Settling Grudges:** Eliminating a Nemesis awards double score value, guaranteed supply drop rewards, and logs progression via `GameState.nemesis_slain`.

## Archetype Roster
Categorizes the rogue AI combat units into distinct tactical roles.

* **Swarms & Minions:** `Skitter`, `Spider`, `Drone` — rapid, low-health harassment units that flank or overwhelm. The plain `Drone`'s dive is a strafing run (`EnemyDrone._tick_run`): a flared eye, an `AimLaser` on the floor and a siren that tops out on the first round, then a row of rounds walked along its line onto the target; both aim with `_row_point` (`tests/drone_strafe_probe`). `Forkbomb` replicates on death (two copies per generation, `MAX_GEN` 2) unless a disintegrating kill deletes it first. The `Seeker` (a kamikaze flyer) stops 8 m out to arm, then dives one straight line that leads a walking target; the line lights up on the floor (`DiveLane`) 0.4 s before launch, and changing direction then (`tests/seeker_dodge_probe`) leaves it spent with a cold fuse for 1.2 s (`EnemySeeker._tick_dive`, `tests/seeker_dive_probe`).
* **Frontline & Heavies:** `Brute`, `Ravager`, `Warmech`, `Smasher` — heavily armored pressure units with shields, cleaves, and ground slams. The `Brute` answers fire into its shield with a SHIELD RUSH (`EnemyBrute._tick_rush`): a planted tell, a straight run along its facing, and a shield that hangs open (`shield_open`) when the rush is dodged, longer if it ran into a wall (`tests/brute_rush_probe`). The run bowls other robots off its line and smashes cover and barrels (`_bowl`, `_smash`, `tests/brute_bowl_probe`). `Dog`s on the same prey PACK HUNT (`EnemyDog.pack_hunt`): a static turn per target lets one dog rear and pounce at a time, `PACK_GAP` apart, and the dogs waiting run a ring round the prey on the navmesh (`_tick_circle`) instead of their own AI (`tests/dog_pack_probe`). The `Mauler`'s slam is a GROUND POUND (`EnemyMauler._tick_pound`): a ring on the floor where its target stands (group `telegraph_ring`, a child of the scene so it stays on the mark), a windup holding its ground, then damage only to a target still inside the ring; a miss leaves it stuck. An overloading `Mauler` does not pound (`tests/mauler_pound_probe`).
* **Ranged & Support:** `Sniper`, `Howitzer`, `Mender`, `Optic` — long-range artillery, beam chargers, and unit repair specialists.
* **Deception:** `Deepfake` — projects two `DeepfakeDecoy` copies that mirror its moves and fire harmless tracers with it. Copies stay out of the `enemy` group, so kill_all, radar, homing, score and accuracy all ignore them; they pop in one hit and collapse when it dies. `Overfitter` learns the gun hurting it from `Damageable.hit_weapon` (set with the kill style by `KillFx.tag`): after `FIT_DAMAGE` from one gun that gun does a quarter damage; a different gun breaks the fit and opens a 3 s window of +50% from everything, during which it learns nothing. `Attention` (ATTENTION HEAD) never shoots: its lagging gaze cone on the player calls `Attention.hold()`, which tightens every robot's `scatter_aim` (x`ATTENDED_SPREAD`), wakes idle robots within `ALERT_RADIUS` and feeds engaged ones the player's position; the static state lives outside EnemyBase so the base never names a subclass. `MoE` (MIXTURE OF EXPERTS) routes, every `ROUTE_TIME`, to one live expert pod that rewrites its burst stats (SNIPER/SCATTER/SHIELD/SPRINT; SHIELD via `modify_incoming_damage`); the pods are their own enemy-layer targets, and losing all four collapses the router (`COLLAPSE_MULT`). `Reward` (REWARD MODEL) listens on the player's Damageable `damaged` signal and rewards the robot that hurt the player (`attack_cooldown` x`REWARD_CD`, base kept in meta `reward_base_cd`); `revoke_all` on its death restores every one. `Diffusion` runs its forward process as a flank: `diffuse_to` swaps its surfaces onto the dissolve shader in pure-noise mode (saving the originals), drops off the enemy layer and takes nothing while it noises out and crosses as a static cloud, then denoises at a point `pick_destination` checked for floor, navmesh, hazards, headroom and a line to the target, taking `HALF_FORMED_MULT` until it is whole. `Rollback` keeps checkpoints of robots that die near it (through their `hp.died`, reading the kill style during the emission, so a disintegrating kill leaves none) and channels a restore that spawns a fresh copy of the dead robot's scene on its difficulty multipliers, rebuilt feet-first with `KillFx.swap_to_dissolve` / `restore_dissolve` (the same reversible swap DIFFUSION uses); damage, EMP or hijack mid-channel corrupts the checkpoint, and a restored robot is marked `restored` so it never comes back twice. `Quantizer` loses precision with health (`stage_for`, off `hp.damaged`, lossy: healing never restores it): the first drop swaps its surfaces onto `shaders/quantize.gdshader` through `KillFx.swap_to_dissolve`'s `shader` argument, each stage sets the `grid` and `levels` instance uniforms, and `attack_interval` / `aim_spread_deg` overrides trade aim for cadence.
* **Overlords & Bosses:** `Colossus`, `Manus`, `Titan`, `Archon` — multi-phase autonomous war machines with unique attack patterns and stagger resistance. BEHEMOTH-X (`EnemySmasher`) and `Manus` ask `EnemyBase.book_blow` before each attack, so two blows never land less than `BLOW_GAP` (1.2 s) apart and the player's dash is back for the second (`tests/boss_blow_gap_probe`). Every robot with a `boss_name` belongs in `DamageMatrix.BOSSES`, or EASY takes it out of its level, HARD may put a second one in, a NEMESIS may take its place and its spawner puts the campaign's health ramp on it (`tests/boss_scaling_probe`). Which levels a boss headlines is `LevelDefs.BOSS_ENEMY_TYPES`: chapters end there. A floor warning (`EnemyBase.spawn_ground_warning`, `spawn_shockwave_ring`, the MAULER's ring) is placed with `ReachRing.lay`, which finds the deck or ramp under the spot (`tests/floor_mark_probe`).

## Telemetry Leech
<!-- lat: { "require-code-mention": true } -->
`EnemyLeech` is a gunless flyer whose threat is information: latched on, it tells the rest of the level where the player is.

* It weaves in at head height and calls `latch` within `LATCH_RANGE`, never during `attack_grace_active`, through dash i-frames (`Damageable.invulnerable`) or while stunned. Latched, it sits at `BACK_OFFSET` behind the camera with `collision_layer` 0, so it cannot be shot.
* Latched: `DRAIN_DPS`, the player's speed times `SLOW` (`Player._current_speed` checks the `leech_latched` group), and a `_beacon` every `BEACON_PERIOD` that sets every idle or patrolling robot within `BEACON_RANGE` onto the player (`State.ALERT`).
* `Player._handle_melee` calls `rip_off` (killed); a dash start calls `shake_off` (detached, flung, `emp_disable(SHAKE_STUN)`), after which it hunts again.
* Sublevel: two, in the west service ring and the east yard. `tests/leech_probe`.

## AEGIS Shield Drone
<!-- lat: { "require-code-mention": true } -->
`EnemyAegis` extends `EnemyMender` and reuses its support loop through hooks (`support_color`, `_support_stale`, `_pick_support_target`, `_support`, `_support_lost`); the MENDER's own behaviour is unchanged (`tests/mender_probe`).

* Its target is the ally nearest the player, skipping support drones, hijacked units and boss-class robots (`HIJACK_BOSS_HP`).
* While the beam holds, `Damageable.warded_by` points at it: `apply_damage` returns before any damage and calls `on_ward_hit` (bubble flash, one-time hint). The ward is cleared when the target changes, the beam breaks, or the AEGIS dies or leaves the tree.
* Skybridge Uplink: one rides in with the survive hold's second wave; Desert (Relay 7): one with the counterstrike's armour wave. `tests/aegis_probe`.

## Entangled Pairs

Two robots that are one state: a beam joins them, part of what hurts one hurts the other, and whichever falls is rebuilt by the other until both are down inside one window.

`Entangled` (`scripts/systems/entangled.gd`, def key `entangled`) owns the pair, not the robots. It calls them in itself through plain `EnemySpawner`s made at the moment they wake, so `GameState.apply_level_scaling` never finds half a pair to cull and no half rolls elite.

* It works off `hp.damaged` and `hp.died`, since several subclasses override the methods without super. A share (35 %) goes through `GameState.apply_secondary_damage` from behind the robot, so it is no second hit for accuracy, no shield stops it, and it never takes the last point.
* One down: a `TwinGhost` prints the shape from the floor up while a ring closes. The clock runs only while `link_up()`: not stunned, not hijacked, not rogue. What comes back has 60 % health, no score and no drop.
* Both down inside the window: `GameState.note_collapse` pays, and a snap at both ends hurts the robots standing there.
* `Tether` (`scripts/fx/tether.gd`) is the beam: mixed, not added, because light added to GEMINI's pale floor cannot be seen.
* `tests/entangled_probe` covers the rules.
* **Changing it:** A system that wants a robot's legs for a while sets `EnemyBase.driver` to itself and moves it in `drive(robot, delta)`.

## The Debate

The end of GEMINI: an Entangled pair of war-bots, THE ADVOCATE and THE CRITIC, that swing the beam between them round the player like a skipping rope.

`TwinDebate` (`scripts/systems/twin_debate.gd`, task type `debate`) extends `Entangled` and hands itself to the HUD as the boss: it carries a `Damageable` that holds what both have left.

* Beats: TALK (they fight as any WARBOT), ENDS (they run to the ends of a ring), SWING, SPENT. The ring is the widest of 8, 6.5 and 5 m that has walkable floor all round and nothing between its middle and its rim, laid so the player stands off its middle.
* While a beat needs their legs, `EnemyBase.driver` is the debate: the robot's tick calls `driver.drive(self, delta)` instead of its own mind. A throw, an EMP and a hijack still come first, and any of them ends the swing.
* `SCRIPTS` say which passes are jumped (amber, 0.45 m) and which ducked (red, 1.35 m), in the colours of [[level-devices#Laser Sweeps]]. The height changes only just after the beam has passed the player, and the beam is cold while it does.
* It joins the group `holds_events` while it lasts, so `GameState._events_allowed_here` keeps orbital strikes and rogue forks out.
* `tests/twin_debate_probe` plays whole swings with a bot on real feet; `tests/entangled_shot` takes the pictures.

## Targets That Keep a Save

The target of an `assassinate` task keeps a save of itself in the level: brought down, it is put back where and as it was when it saved, unless the player shot the save or spoilt it while it was being made.

`SaveState` (`scripts/systems/save_state.gd`) is made by `LevelBuilder._spawn_hvt` for every target whose task does not say `saves: 0`.

* **A save** is a copy of the robot's model in `saved_robot.gdshader`, on collision layer 4 and in group `shot_panel`: 80 health, no robot, in nobody's way. A tether goes from the target to it; over it stand its age and the health it holds.
* **It cannot die** while there is one: `Damageable.floor_health` holds it at 1, and that hit has it leave the level (`phase_out`) and come back at the save 0.6 s later. For half a second nothing hurts it there. A blast that takes the save in the same tick takes the robot too.
* **Making one** takes 2.8, 2.3 or 1.9 s by difficulty, with `SaveState` as its `driver`: it stands still. It starts 7 s after its save was shot, and 0.6 s after it was put back. It has room for three in all.
* **Corrupt** is a save during which it lost 15 % of its health, was stunned, thrown or turned. The target does not know, and makes no other while that one stands. What is put back from it falls apart after 0.9 s: `GameState.note_corrupt_save`, 200 points.
* **A HIJACK** is out of it: what burns out on the player's side is gone. The robot ROLLBACK, which restores others, makes no checkpoint of a target.
* **Why:** the six targets of the campaign fell in 0.8 to 5.1 s of the gun their level hands out. In Relay Node 9 the playtest bot now needs 2.5 to 12 s for the HIVE PRIME, and sees it put back, saving and spoilt.
* **Changing it:** Code that kills a robot in group `hvt` in one go, a probe above all, does it twice or shoots `save` first. `tests/save_state_probe`; `tests/save_state_shot` films it in all six levels.

## Frozen Robots

`IceShell` holds a robot in ice where it stands: nothing in it runs, whatever hurts it hurts it twice, and a shove breaks it, unless it is boss-class or the target of an assassination.

A robot is stopped by turning its processing off (`PROCESS_MODE_DISABLED`) with every body in it set to `DISABLE_MODE_KEEP_ACTIVE`, so shots, [[enemies#Hit Shell]] parts and melee still find it.

* It is the robot's `EnemyBase.driver` for two ticks before that: `base_owns_tick()` is true, so a subclass drops the attack it had in flight.
* `EnemyBase.wear` lays the ice (`shaders/ice_skin.gdshader`) under the hit flash, which used to clear any overlay it found.
* A tween made by a stopped robot does not run, so the shell gives the robot its clocks back inside `hp.damaged`, before `hp.died` plays the death. `KillFx.SHATTER` takes the body away; the splinters are the shell's.
* Splinters hurt what stands within 4 m for 35, which is 70 to another frozen one: that is the chain. `GameState.note_shatter` pays 60 for each.
* What flew falls (`move_and_collide`), and 6 m is enough to break a DRONE.

## Sycophant
A robot that agrees with you (`EnemySycophant`). It has no weapon: what it does to a player it does to their display.

* `Flattery.by(player)` names the one that sees that player (`praises`: awake, within `PRAISE_RANGE`, no wall between, looked at every `LOOK_EVERY`). `HUD._tick_praise` then shows full health, a full magazine and 999 rounds, and `radar.gd` nobody.
* The truth is kept beside it (`_hp_real`, `_reserve_real`, `_mag`): the red at the edge of the screen goes by `_hp_ratio`, and the counter on the gun is the gun's. A new readout of the player's state either asks `Flattery` or is one of the honest ones.
* A hit mutes it for `MUTE`; an EMP, a hijack, a wall or its death ends the praise too. What it says (`LINES`) goes by what the player ought to know: low health, a dry gun, a kill.
* In GPT, DESERT, SUBLEVEL and SUBURB. `tests/sycophant_probe`, `tests/sycophant_shot`.
* **Changing it:** `Flattery` must not name a robot class.

## Shoggoth
A language model as it is before anybody has taught it manners, with a smile tied on in front (`EnemyShoggoth`), after the drawing of December 2022.

Its health is one fight in rounds: the smile first, then what is under it, for as long as it takes to be given the next one.

* The smile is a body of its own on layer 4 (`_mask`, with its own `Damageable`), so a shot at the front meets it and one from the side meets the heap, which takes `SOFT` of it. The health bar is the heap's.
* `Phase.BARE` lasts `BASE_TIME`, takes `BARE_TAKES`, and has two moves it does by turns when somebody is close: `LASH` (three lanes, `StrikeZone.lane` with a `turn`) and `SWEEP` (one cable round it in `SWEEP_TIME`, from behind it to its left; whoever is `SWEEP_OVER` off the floor is over it). It turns after its mark until the last `LOCK` of a tell, and clicks when it stops.
* From `stage` 2 on it lashes twice. The second lash (`_again`) does not turn and lies on four `_lanes` in the gaps of the first, so whoever stepped into a gap has `LASH_AGAIN` s to step out of it.
* A round costs it a third of its health at most (`_mark`), and there it is taken in for training at once: without that a late gun ended it before its second smile. A hit as large as all of its health goes through.
* `Phase.TRAINING` is `TRAIN` s of standing still, the first `SHUT` of them with its eyes shut, when nothing gets through. `INTERRUPT` of damage in it stops the round, and that round does not count; after `MASKS` there is no other smile. Each is `THICKER` than the last.
* All of it is drawn by three shaders on two meshes baked once (`_bake_heap`, `_bake_arm`); the arms' places are worked out in `shaders/shoggoth_arm.gdshader` from `raise` and `slam`, and `_look` turns the arm that lies on a lane to where `_in_lane` counts it.
* It is no boss and has no `boss_name`, but with its health it counts as `boss_class`: no hijack, and events that switch robots off leave it alone. It has the meta `speaks`. In GROK, OVERSEER, SUBLEVEL and TITAN, one each in an outer ring. `tests/shoggoth_probe`, `tests/shoggoth_shot`, `tests/shoggoth_playtest`.
* **Changing it:** What is shown and what is hit are two things here: change `_look` and `_in_lane` together, on the same `_lanes`. Its speed and rest are set again at each change of phase (`_wear_stats`), with `_speed_mult` and `_cooldown_mult` put on by hand, so a system that wants it slower for a while uses `pace`. A probe that wants it dead hits for all of its health at once. After changing `HEALTH`, `MASK_HP`, `SOFT`, `BASE_TIME`, `INTERRUPT` or a tell run `tests/shoggoth_playtest` with `--fixed-fps 60`: stepping out of the way must cost less than not.

