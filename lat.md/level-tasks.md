# Level Tasks

The kinds of mission a level can set, and where their objects may stand.

## Objective Placement

The builder rescues an objective or weapon pickup authored inside solid geometry by moving it to the nearest clear spot near the navmesh, and logs `Task position ... buried in geometry`.

What a system builds beside the navigation region (Claude's tablets, the router's tanks, relays, cores) is in group `nav_solid`: `_carve_solids` cuts the footprint of its boxes and cylinders out of the floor before the bake, and `tests/nav_solids_probe` finds any that is not.

* The test ignores the task object's own bodies (an `ObjectiveCore` is a world-layer StaticBody), and a hold or escape zone counts as clear while any point on the ring at half its radius is clear.
* Every outdoor light builds a solid mast from the floor to the lamp, so a light authored over an objective buries it. A god-ray over a target opts out with `"mast": false`. The masts are placed last (`_place_light_pylons`), and one whose column would pass through a bridge deck, tower, platform or wall is skipped.
* `tests/task_reach_probe` builds every campaign level and fails if any objective or weapon pickup moved, so the log line only ever fires for a real authoring mistake.
* Supplies (`pickups`) get no rescue: they are built where the def says. The same probe requires each one, and each gun, to have nothing solid in it, a surface within 1 m under it and the navmesh within 1.6 m, and a floor pickup to be on the navmesh the spawn is on (two full-width `gates` seal the corner between them). It also builds the range and the horde arena, and fails when the range does not rack every player gun.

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

## Signal Hunt
<!-- lat: { "require-code-mention": true } -->
The `trace_signal` task hides its target (`SignalTransmitter`, activated in `_activate_task`): the player finds it by ear and by a meter instead of a waypoint.

* Hidden, it is not in the `objective` group, so neither the waypoint nor the radar shows it. It pings positionally (`broadcast_blip`) every `_interval(bars)` seconds, faster and higher as the player closes in, and the task label ends in a five-bar SIGNAL meter (`bars_for`, `BAR_RANGES`). A bar change clamps the pending ping, so stepping closer is heard at once.
* The player within `REVEAL_RANGE` with line of sight, or any damage, calls `reveal`: the aerial telescopes up under a red beacon, it joins `objective`, and `revealed` spawns the task's `alarm` squads (scaled like `reinforce`). `HEALTH` damage destroys it and completes the task.
* The Hollow (alien): the contact beacon is cloaked until its emitter in the far north-east quadrant is destroyed (`destroy_core` `after: signal`). `tests/signal_hunt_probe`.

## Jam-Shielded Relays
<!-- lat: { "require-code-mention": true } -->
A `destroy_core` task with `jam_shielded` is immune until one of the player's jam zones covers it, the same rule as a hive unit's shield (`ObjectiveCore.jam_shielded`).

* A JamZone only detects the enemy layer and a core sits on the world layer, so the core measures its own distance to live `jam_zone` nodes each frame and toggles `Damageable.invulnerable`.
* A hit on the closed shield flares the bubble and teaches the move once ("plant a jam beacon on it").
* Only author it on a level with a `jammer` def, or the core can never die. Relay Node 9 (hivemind) stages the HIVE PRIME behind two of them and [[levels-act-5#The Colony]].
* `tests/jam_relay_probe` covers the shield rules against an unshielded control, the jammer invariant, and the staged PRIME on the built level.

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
