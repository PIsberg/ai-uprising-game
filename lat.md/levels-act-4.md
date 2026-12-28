# Levels, Act IV

What is special about `alien`, `assembly`, `school`, `sublevel` and `imitation`.

## The Attention Head

An eye the size of a moon over the level's landmark that opens twice a minute, and while it looks burns whatever moves in its light (def key `attention`, level `alien`).

`AttentionHead` (`scripts/systems/attention_head.gd`) goes SHUT, OPENING (2.6 s), LOOKING (4.5 s), with a clock on the screen for the last 6 s before it looks.

* `sees(at)` is one ray from a body's chest towards the eye. The eye's light is a shadowed sun along the same line, and the level's own light goes down by `DIM` meanwhile, so the shade on the floor is where it cannot see.
* A player in the light who moves faster than `STILL` fills a measure in 0.45 s of walking (a crouched step takes twice that, a sprint less) and is struck for 24 (0.7 / 1 / 1.35), then spared for 1.1 s.
* `hold(robot)` is asked by `EnemyBase` between its state and its move: a lit robot does not walk but goes on shooting. Moves a subclass makes by itself are not held, so what leaps or charges (dog, skitter, ravager) burns, for 340, and is spared for 1.1 s after it, or the stagger of one strike earned it the next.
* A thrown robot (`was_thrown`: a shove, a blast, OVERLOAD, a Bumper) burns too, and is the nearest player's kill (NOTICED). Hijacked robots are left alone.
* A `FloodSurge` that is `coming()` and a player's death shut it: a hold is never asked to stand still in rising acid.
* **Changing it:** Not being held is right for a leap and wrong for a walk: `tests/attention_head_probe` has a case per type; add one.

## The Assembly Line

LINE 04 builds war-bots over the player's head, and what is shot off one on the hook is missing when it drops (def key `assembly_line`, level `assembly`).

`AssemblyLine` (`scripts/systems/assembly_line.gd`) sends real `EnemyWarbot`s, spawned `bare` and held by `driver`, along an overhead rail past three machines.

* The machines fit legs, guns and face (`FITS`). Each fitted part is a `Part` (45 health, layer 4) the size of its meshes; on the hook the robot's capsule shrinks to its chassis so it does not stand in front of them. A machine has 650 health, and once it is down no robot after it gets that part.
* What a robot lacks is in `EnemyWarbot.lacks`: on one leg it hops at half speed, on none it sits on its crate and shoots, with one gun it fires that one, with none it runs up and butts, and without a face it goes rogue under the tag UNALIGNED.
* A throw, an EMP, a hijack or ice takes a robot off the hook where it is, with what it has by then. One shot down off the hook is a kill.
* It runs while a player is within 42 m of the rail: 8 robots in all, 3 at once. When `batch_after` is done it makes `batch` more, one every 4.5 s, wherever the player is.
* The landing is marked for 1.3 s and hurts who stands there; a robot on a crate slides clear of the next one.
* **Changing it:** The war-bot's moves ask `legs()` and `guns()`. A new move has to ask too, or a robot without legs dashes (`tests/assembly_line_probe`).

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

## The Lift That Dreams

The lift out of B-7 opens on one break room over and over, and one thing in it is made up (def key and task type `dream_lift`, level `sublevel`).

`DreamLift` (`scripts/systems/dream_lift.gd`) goes SHUT, WAITING (its task is on), RIDING, ROOM and DONE. The task is done when the doors open in the level again. `DreamRoom` (`scripts/systems/dream_room.gd`) holds 25 things of 20 kinds, each with a `_draw_<key>(thing, on, wrong)`.

* Two cabs: 1.5 s into a ride, with the doors shut, everybody in one is put at the same place in the other. Cameras see 42 m meanwhile and the level's nodes leave group `objective`.
* `_draw_up()` plans seven floors: the room as it is; five with one thing wrong, from what is seen at a glance to what has to be looked for, one of which (4th to 6th) has nothing wrong; and one where all but one thing is made up.
* A shot is an answer once no robot is left on the floor, and all that one blast hits is one answer. A wrong one marks the thing and brings a robot (two from the 4th floor on). Getting back in says that nothing is wrong: if something was, the floor comes again with another.
* After 45 s on a clean floor the made-up thing crackles, after 72 s it flickers.
* The room has its own navigation region, enabled only while somebody is there. The lift holds surprise events (group `holds_events`) for the length of the ride.
* **Changing it:** A new thing in the room is a row in `DreamRoom.THINGS`, a `_draw_<key>` that draws it right and made up and returns the box a shot hits, and a name in `strings.csv`: `tests/dream_lift_probe` checks that the two look different, that the box holds what is drawn and that it can be hit. Things are in group `shot_panel`.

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
