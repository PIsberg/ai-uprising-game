# Levels, Acts I to III

What is special about single levels from Boot Sector to the Overseer (`01`, `gpt`, `mistral`, `suburb`, `suburb_boss`, `convoy`, `claude`, `grok`, `uplink`, `overseer`).

## Still at Work

Seven robots of the first level never got the 03:14 order and are still at work (def key `day_shift`, level `01`). Loudspeakers repeat it when they see a player, unless they are shot down first.

`DayShift` (`scripts/systems/day_shift.gd`) raises the loudspeakers (`Horn`) and drives the robots (`Worker`) through `EnemyBase.driver`.

* **At work** a robot is out of group `enemy` and in `enemy_phased`: no aim help, radar, blast or head count finds it. A lamp on its head says which side of the order it is on: blue, red once it has heard, green once it never will.
* **A loudspeaker** begins when a ray from a player's eyes to it is clear within its `sees`, or a player is within 9 m, so a shot at it is always possible. On a walk through the level about one call in five begins out of the picture, 66 to 87 degrees to the side, so while it counts its head is in group `urgent` and `waypoint.gd` draws a red arrow to it with the count. After 6 s (longer on EASY, `tier_tell`) the order goes out at 15 m/s as a ring on the floor (`shaders/order_wave.gdshader`), and each robot takes 0.9 s to understand it. A loudspeaker that falls stops the ring where it is.
* **Spared** robots pay 100 each (`GameState.note_kept`), take 0.4 of what hits them, and lend a hand when a robot within 20 m goes for the player: an uncharged HIJACK renewed for 3.9 s at a time, under `OVERLOAD_MIN_LIFE` so that it never ends in a blast, and given back after 2.5 s of quiet.
* **A player's shots** are forgiven up to 0.3 of a robot's health. Then it is a robot like the others.
* **The farewell:** when the task in `bye.after` is done they line up at the exit.
* **Changing it:** One that helps is given back with `_cleanup_hijack`. A new job is a case in `_work` and `_tool_for` and lines in `LINES` with rows in `strings.csv` (`tests/day_shift_probe`).

## Autocomplete

The GPT Foundry reads a player's moves as words and predicts the next one (def key `next_token`, level `gpt`). While it is sure, its robots do not miss. Whoever then does something else has them shoot at a ghost.

`NextToken` (`scripts/systems/next_token.gd`) reads, predicts and prints; `TokenRose` (`scripts/ui/token_rose.gd`) shows the odds round each player's crosshair.

* **Words.** Every 0.45 s, or at once for a jump and a dash, what the body does becomes one of eight words. The last 14 lie on the floor as tiles, and up to 3 predicted ones ahead of the player.
* **The model** is an n-gram of up to three words that backs off to shorter ones. A count fades to 0.88 each time its context comes up, so a new habit beats one of thirty repeats after six. A random walk leaves it sure in about a fifth of its first 160 words, and next to never later.
* **Sure** means 60% (50% in the purge). Then `EnemyBase.scatter_aim` leads the target by 0.7, 0.88 or 1.0 of the way (EASY, NORMAL, HARD) and keeps 0.7, 0.5 or 0.3 of its spread. A gunner at 16 m hits a player who runs across with 0% of its rounds alone, and with about 10, 50 and 100% then.
* **Perplexed.** 0.12 s of anything else while it is sure and a robot within 45 m fights the player: for 2.6 s they aim at who would have run on, with `pace` 0.5 and `soak` 2. It rests 3 s more before it can be surprised again.
* **Not through `scatter_aim`:** OPTIC's beam and SERVER's cleaver ask `EnemyBase.aim_mark`. The cleaver is thrown ahead of a player the level is sure of, and both go for the ghost of one it is not.
* **Changing it:** A robot that shoots without `scatter_aim` takes its mark from `EnemyBase.aim_mark`, or it neither leads nor misses with the others. A new move of the player's is a word: a row in `Word`, `WORDS`, `PRIOR` and `strings.csv`, a line in `doing` (`tests/next_token_probe`).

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
* **A throw at a door** lands there: with the crosshair within 5 degrees of a door that is still the cloud's, `Newspaper` keeps its 17 m/s and goes as high as it takes, up to 26 m (`door_in_line`). Gravity is 24 m/s² here, so as thrown half fell short from 18 m and three in four from 24 m, and the ring on the porch asks for it from anywhere.
* **The reset:** while a house is yours a robot that is not busy with a player is sent to it (`EnemyBase.driver`) and takes it back in 5 s. A hit from a player ends that, the lawn alone does not.
* **The vote:** with two thirds yours the rest follow one by one, all lawns run for 9 s, and three vacuums come out hijacked for 45 s.
* **Changing it:** A new solid house in the def's `buildings` is part of it by itself, looking the way `LevelBuilder.house_front` says: its porch needs a clear throw from the street and its lawn 6 m of open ground. `tests/paper_round_probe` throws at every porch.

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

## The Constitution

The robots of the vault obey a law of two words on four tablets, and a shot at a word turns it to the next (def key `constitution`, level `claude`).

`Constitution` (`scripts/systems/constitution.gd`) is OPEN, IN_FORCE (18 s) or in COMMITTEE (9 s). A law passes 1.8 s after the last word was turned; the first word only offers kinds that are still about, and says how many.

* HELPFUL hijacks the three nearest of the kind within 60 m for the length of the law. HARMLESS makes the law their `EnemyBase.driver`: they stand, turn to the player and are polite. HONEST gives them a `Damageable.soak` of 2 and a line over their head that is seen through walls (`admits`), and they give at least 0.5 s of notice before an attack.
* A hit by the player on a HARMLESS robot breaks the law: all of that kind are HOSTILE for up to 12 s.
* `answer_to(kind)`: with every law the vault makes the most numerous other kind HOSTILE (`EnemyBase.pace` 1.3, and that much sooner to fire). The tablet shows it before the law passes.
* While `GameState.carrying` ([[level-tasks#Haul Payload]]) the law does not run out and there is no answer; what is written on the tablets when the core is shouldered becomes law. Put down, it has 4 s left. A broken law is not kept by carrying it.
* The tablets' words are in group `shot_panel`: a hit gives no marker and no OVERLOAD.
* **Changing it:** `_free` undoes what a law did to a kind (`EnemyBase.codex_key`). A new kind of robot in that level needs a line in `KINDS` and a plural in `strings.csv`; a robot with a wind-up of its own keeps it in `_windup` or `_winding`, or `admits` does not know of it (`tests/constitution_probe` times 7 kinds).

## The Crowd Vote

A stadium screen over the yard on which the robots' chat votes on the next rule of the level, and every hit on a half is a vote for it (def key `crowd_vote`, level `grok`).

`CrowdVote` (`scripts/systems/crowd_vote.gd`) rests 7 s, asks for 12 and rules for 15 to 20. A poll is one rule good for the player against one bad, drawn from two bags of four, so none comes again before the others have been.

* The chat votes 8 to 20 at a time, 0.75 of it for the bad rule: left alone it wins 200 polls of 200. A hit adds 0.5 votes per damage; about 550 damage wins nine polls in ten.
* Good: LOW GRAVITY (players and robots at a quarter), SLOW NEWS DAY (`pace` 0.5, cooldowns too), CIVIL DISCOURSE (the four nearest are hijacked), CHAIN REACTION.
* Bad: THE FLOOR IS LAVA (feet under 0.5 m burn after 3 s; robots' do not), DOXXED (six idle robots hear where you are), VERIFIED ROBOTS (`Damageable.soak` 0.5), GOING VIRAL (`pace` 1.5).
* `_lift` undoes a rule; anything a rule sets has to be put back there. `soak` is halved and doubled, never set: [[levels-acts-1-3#Tool Use]] changes the same number.
* The screen's roof is out of reach but for LOW GRAVITY and a run off the watchtower.
* It is in `holds_events` until the task in `until` is done, so it never overlaps a CHAT POLL.
* **Changing it:** `pace` slows a robot's walk and rate of fire; a move a subclass makes by itself keeps its speed. The halves are `Damageable`s in group `shot_panel`: a hit gives no hit marker and no OVERLOAD. `tests/crowd_vote_probe`.

## Tool Use

APEX ENDOFRAME, the boss of level `grok`, calls the gun in a player's hand as a tool and fires it at them until it is empty (def key `tool_use`).

`ToolUse` (`scripts/systems/tool_use.gd`) waits for the `EnemyTerminator` to rise, multiplies its health by `bulk` and then calls: rest 7 s, a cord of 1.6 s (2.2 on EASY, 1.25 on HARD) to whatever is in the hand at the end of it, and at most 12 s with it.

* **A lent gun** is out of the player's rack but still theirs: [[weapons#Weapon Manager]] keeps it in `lent`. It comes back when its rounds are spent, and full when ENDOFRAME falls or the rule goes. The last gun is never taken.
* **It fires with that gun's data** (`does`): 6 + 0.12 of a shot's damage, by the gun's own rate, spread, pellets and falloff, at most 30 a second (18 on EASY, 40 on HARD). Its aim travels at 5.8 m/s, so 19 % of a pistol's rounds hit somebody who runs and 68 % somebody who stands (9 runs of the probe, 14 m). The optic lance rests meanwhile, the cannons do not.
* **Four ways out:** hold a weak gun; be out of its sight for 0.35 s, and the call times out; shoot the gun loose (150 HP); or be reloading at the end of the cord. Then the gun has no magazine and the call hangs: 4.5 s, 3 times the damage, `GameState.note_bad_call`. A salvage gun is a tool it does not know: 2 s, twice the damage.
* **It does not hang by accident:** it only calls guns that are 0.6 full and not reloading, so an empty one is the player's doing in those 1.6 s.
* **Past half its health** it holds two guns and rests 4.5 s.
* **Armour by share:** `_armour` multiplies `Damageable.soak` by the change, since VERIFIED ROBOTS of [[levels-acts-1-3#The Crowd Vote]] may be on the same robot.
* **How hard** it is for the bot (`tests/tool_use_playtest`, `--fixed-fps 60`), NORMAL, 6 seeds each: 23 to 64 s and 852 damage from ENDOFRAME on average when it answers the calls, 41 to 65 s and 1210 when it does not; the stolen guns did 118 and 290 of it. Without the rule 8 to 25 s (5 seeds). HARD: 58 and 67 s, EASY: 27 and 37 s.
* **Changing it:** `Weapon.on_unequip(false)` puts a gun away without filling it. A gun shown outside a player's view gets `Weapon.lay_down()` once it is in the tree, or it has somebody's arms on it (`tests/floor_gun_probe`). `tests/tool_use_probe`; `tests/tool_use_playtest -- blunt` ignores the calls.

## The Context Window

The robots of the Uplink have one memory of six lines between them, and who is not in it has been forgotten (def key `context_window`, level `uplink`).

`ContextWindow` (`scripts/systems/context_window.gd`) keeps `lines`, the oldest first; `write()` adds one and pushes out the first of seven. `ContextStrip` (`scripts/ui/context_strip.gd`) shows them on each player's part of the screen.

* The robot nearest a player it sees is the `typist`: 2.4 s, with the line over its head. Shot, stunned or reeling it writes nothing. The next one starts 3 s after a line.
* A line about a player brings the four nearest robots within 30 m. Three at once bring an android and a seeker, 25 s apart and 8 robots in all at most.
* What pushes lines out: a robot shot (one), a phone, printer or fridge hit (three, then 10 s rest; idle robots within 24 m go and look), and a remark about nothing every 5 s.
* With no line about a player, a robot that has not seen one for 1 s loses track and walks back to its post. While it knows nothing it shows a question mark, feels somebody only from 5 m, and takes 2.5 times the damage of the first shot.
* [[level-devices#Prompt Injection Terminals]] write a line as well. All robots but set pieces are jailbroken while it is in the window, and nobody types.
* **Changing it:** `EnemyBase._alert_allies` does nothing in that level. A new way for a robot to learn where the player is has to write a line, or it knows what the window does not. Anything that ought to disturb the robots' thinking there is a `write`, and pushes the oldest line out. `tests/context_window_probe` has a case per robot type of the level; add one.

## The World Model

The OVERSEER's table shows the level it stands in, and what is done to the model is done to the level (def key `world_model`, level `overseer`).

`WorldModel` (`scripts/systems/world_model.gd`) surveys the static colliders four ticks after the level is built and puts a `Piece` on the board for every robot. `GiantPointer` (`scripts/systems/giant_pointer.gd`) is the OVERSEER's mouse.

* **A piece** takes no damage: its `Damageable` hands the hit to `struck`, which gives the robot 1.5 times as much with the same gun, shooter and kill style, from above, so that no shield is in the way.
* **Confidence** pays for it: 500 of damage, 55% for a grenade, 12% for a step. Left alone for 3 s it comes back at 4.5% a second. At none the model is lost for 12 s: the pieces stop, and a grenade on the board is a grenade.
* **A grenade** on the board is frozen there, and a copy of its scene falls for 1.35 s at the mapped place with its reach set for its size (frag 13 m, EMP 22 m, HIJACK 14 m, VORTEX 18 m). It crushes what it lands on: 180 to a robot within 3.4 m, 45 to a player within 4.5 m.
* **A player** within 2.6 m of the board is over the horizon as a figure 1 / scale as tall. On the board every step is 40 to the robots within 4.5 m of the mapped place.
* **The pointer** follows for 1.5 s, is a hand for 0.75 s, and then presses on where the player was: 38 within 3.2 m, 160 to robots, nothing to anybody under a roof. It clicks as many times as the boss's phase. It stays down for 1.7 s, and a shot at it is a shot at the OVERSEER.
* **Changing it:** A new kind of hit has to reach `Damageable.apply_damage` on the piece with its `hit_weapon` set. A new grenade needs its radius among those `_fall` sets, or it lands 22 times as large and does what a small one does. `GiantPointer` lets go when `base_owns_tick()` says that the OVERSEER is not itself. `tests/world_model_probe`.
