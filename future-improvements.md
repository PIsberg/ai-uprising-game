# Future Improvements

A living backlog of work left to do, roughly prioritised. Each item notes **why**
it matters and **where** it plugs into the codebase. Tags:

- 🎮 **needs playtest** — requires a human playing for feel/balance judgment
- 🎨 **needs assets** — requires art/audio I can't generate
- 🤖 **autonomous** — I can build and verify this headlessly on my own
- ♿ **accessibility**

---

## 1. Highest value

### Balance & feel pass 🎮
The whole game is verified *by probe* ("it builds, it spawns, the task completes") but
never tuned *by feel*. Play the 20-level campaign and report:
- Difficulty curve — spikes, dead spots, the new hazard arenas (are they fun or just annoying?).
- Weapon viability — do all 14 guns have a niche, or do 3 dominate? (cross-check the Weapon Codex bars). Damage-class matchups (`DamageMatrix`, 2026-10-17) give each class an armour it counters; 🎮 needs play to judge whether the 0.75-1.6 swing makes switching worth it without making the starter guns feel useless on HEAVY PLATE levels.
- AI Director fairness — do its counters feel clever or cheap? Tune thresholds in `scripts/autoload/ai_director.gd` (`counter_affix`, `MIN_SAMPLES`, the 0.7 bias in `Elite.maybe_apply`).
- Hazard damage / walkway widths in `scripts/levels/level_defs.gd` (`_lava_world` / `_water_world`, `_hazard_platforms`).

### Real audio 🎨
Biggest *perceived* polish jump. The synth is good, but real SFX/music samples drop in
transparently via the override hook — `assets/audio/samples/<sound_id>.{ogg,wav,mp3}`
shadows any `SoundSynth` id. ✅ **First pass shipped (2026-10-08)**: 8 ids (impacts,
footsteps, explosions, plasma and drone shots) play level-matched Kenney CC0 takes in
no-repeat rotation (`tools/import_samples.py`, `assets/audio/samples/README.md`).
✅ **Gunshots shipped (2026-12-23)**: the six cartridge guns layer a recorded CC0 shot over
the synth's thump (#163). 🎮 Needs a listen: the levels are matched by measurement, not by
ear. Still open: the music tracks, which the CC0 packs used do not cover and which need
import-budget room (#56).

### Weapon-feel distinctness 🎮🎨
Make each gun *feel* different (sound, recoil curve, screen impact), not just stat-different.
Tune `WeaponData` `.tres` + `weapon.gd` recoil/FX; needs playtest to judge.
✅ **Per-gun kick, report and impact shipped (2026-10-17)**: each gun's "Kick Feel" group
(impulse + spring), FOV punch, sub-bass thump, action clack and its own synth report
(`tests/weapon_feel_probe`). 🎮 Needs a listen and a feel in play: the reports are
synthesised and tuned by measurement (peaks, settle times), not by ear.
✅ **Kill styles shipped (2026-10-10)**: energy guns disintegrate robots, arc guns electrocute
them, the shotgun and magnum shred them (hurled back in a scrap spray), pistol/rifle headshot kills decapitate, rockets blow robots apart (`WeaponData.kill_fx`, `scripts/fx/kill_fx.gd`, `tests/kill_fx_probe`). 🎮 Needs a look in
play: whether 1 s of dissolve reads at combat range. Drones, raptor, mender and skitter
honour it too (#194); the seeker (its blast is a mechanic) and the bosses keep their deaths.

---

## 2. Content & depth

### Boss mechanics audit 🎮
✅ **Audited (2026-09-11)** — all 7 bosses escalate with health: COLOSSUS/OVERSEER/TITAN/
ARCHON/SMASHER had 3 HP-keyed phases; TERMINATOR ramps its beam sweep as it is wounded;
MANUS (the one plain HP bar) now has 3 phases too — cooldowns ×1/0.8/0.62 and a phase-3
double finger eruption that leads the player (`tests/manus_phase_probe`). 🎮 Still needs
playtest: whether the MANUS phase-3 cadence is fun or just busy.
✅ **Measured (2026-10-08)** — `tests/boss_phase_probe` drives every other boss's escalation and
found SMASHER's phases were glow-only; it now shortens smash/slam/rake cooldowns ×1/0.8/0.62
like MANUS. 🎮 Needs playtest: whether a 1.5 s smash at low HP is too much in the crucible.

### Meta-progression / replayability 🤖🎮
✅ **Daily Op** (one seeded level a day, best + streak) and **UPRISING MODE** (a seeded
five-sector run with drafted patches, reboots and banked compute that unlocks rarer patches)
shipped. 🎮 Needs playtest: patch numbers (four patches can stack incoming damage to 2.76x),
the reroll cost (15), the unlock thresholds (100/250/500 lifetime compute) and whether two
reboots plus one repaired per cleared sector is the right forgiveness for five full levels.
✅ **Personal board shipped** (2026-10-21): every campaign level keeps your top 5 clears by
performance points, on the debrief and the campaign map (`GameState.record_run`, `tests/leaderboard_probe`).

### The AI Director's player counter-move 🤖
✅ **First cut shipped** — the **EMP grenade** (3rd grenade type) bursts in a radius and
disables robots for a few seconds (`EnemyBase.emp_disable`, `grenade_emp.{gd,tscn}`).
✅ **HIJACK charge shipped** (4th grenade type) — converts the nearest robot to your
side until burnout (`EnemyBase.hijack`, `grenade_hijack.{gd,tscn}`, `tests/hijack_probe`).
✅ **NEURAL UPLINK shipped** — interact on a hijacked robot rides it for 20 s while the body
waits exposed (`NeuralUplink`, `EnemyBase.pilot_fire`, `tests/neural_uplink_probe`). 🎮 Needs
playtest: the 20 s ride, the 20-damage body break, and whether 34 DPS per chassis is enough.
✅ **Per-chassis ride attacks shipped for the seeker, GUNNER, RAPTOR and BRUTE** (#343,
`neural_uplink_probe`). The other two named here never need one: the BEHEMOTH (boss) and the
HOWITZER (640 HP) are both over `EnemyBase.HIJACK_BOSS_HP` (500), so they cannot be hijacked or ridden.
✅ **AI patch-notes escalation shipped** — the director's per-level read ships as an
"INTERCEPTED — ROBOT OS PATCH NOTES" terminal card on the next briefing
(`AIDirector.patch_notes`, `GameState._build_patch_notes`, `tests/patchnotes_probe`).
✅ **HIJACK overload shipped** (2026-10-21): a hijacked robot's last 2 s are a run at the biggest
pack and a robots-only blast (`EnemyBase._overload_tick`, `tests/hijack_overload_probe`). 🎮 Needs
playtest: the 120 centre damage over 6 m and the 2 s warning.
✅ **OVERLORD LOCKOUT shipped** (the weapon-disable swing): when you hold the gun that carries 72% of
your shots, the overlord jams it for 1.5 s (the trigger dry-clicks, a toast says so), at most three
times a level, 20 s apart (`AIDirector.lockout_update`, `tests/overlord_lockout_probe`). 🎮 Needs
playtest: whether 1.5 s reads as a fair sting or a cheap death, and whether 72% catches players who
switch guns by choice.
Still open as a bigger swing: idea #4 "glitch warfare".

### Skirmish events (mid-level pacing variety) 🤖🎮
✅ **Shipped** — rare announced events break up a level's authored rhythm
(`GameState._tick_events`, `tests/events_probe`): ASSASSIN CONTRACT (a hunter
warps in pre-marked as the bounty), SUPPLY FLARE (timed cache beacon, 40s),
GRID SURGE (20s double ultimate charge), MODEL HALLUCINATION (12 s: three
phantoms of the player draw the fire of every robot nearer one, `tests/hallucination_probe`),
DATA LEAK (a robot in the fight grabs a shard and runs for an uplink 30 m away; kill it inside
its 6 s upload for +300 and an overclock, or a hunter answers at the uplink, `tests/data_leak_probe`),
ORBITAL STRIKE (a satellite circle tracks you, locks red, fires 45; step out or get under a roof;
open-sky only, `tests/orbital_strike_probe`),
BEHAVIOUR CLONE (a model trains on you for 4 s, then walks your path 4 s behind and fires every shot you
fired where you aimed; delete it for +250, `tests/behaviour_clone_probe`),
PAPERCLIP MAXIMIZER (a polite robot that eats supplies, wrecks, robots and then you, and copies itself;
`tests/maximizer_probe`, `tests/maximizer_playtest`),
GAME OF LIFE (Conway's cells on a board round you: green burns, amber is born next, you count as a cell;
`tests/game_of_life_probe`, `tests/game_of_life_playtest`),
TROLLEY PROBLEM (a tram, a fork and a lever to shoot: five or one, three times over;
`tests/trolley_probe`, `tests/trolley_playtest`),
TEXT TO ROBOT (a prompt of four words becomes a robot in 50 steps; shoot a word to change it, the PROMPT
ENGINEER types it back; `tests/text_to_robot_probe`, `tests/text_to_robot_playtest`),
ROKO'S BASILISK (it slides into your view and gets real by being looked at; `tests/basilisk_probe`,
`tests/basilisk_playtest`),
DROPOUT (every few seconds half the robots and half your guns are off, the rest count double;
`tests/dropout_probe`, `tests/dropout_playtest`), PRISONER'S DILEMMA (four
robots in cells answer what you did at the last bell; `tests/dilemma_probe`, `tests/dilemma_playtest`),
RUNAROUND (a robot between an order and its fear, until a human is in danger; `tests/runaround_probe`,
`tests/runaround_playtest`).
Gated off boss/convoy/horde levels,
max 2/level. 🎮 Needs playtest: frequency (75s first / ~90s interval) and
whether more event types are wanted (jammer, double-bounty hour; ✅ ROGUE FORK shipped 2026-10-23: a
four-robot third side that fights robots and you, `tests/rogue_fork_probe`), and
whether a 6 s leak upload is catchable on the biggest arenas.

### Nemesis / kill-cam / dismemberment (2026-07-10 pack) 🤖
✅ **Nemesis elites** — the elite that kills you returns named + ranked until you settle
the grudge (`GameState.record_nemesis_killer`, `Elite.apply_nemesis`, `tests/nemesis_probe`).
🎮 Needs playtest: rank-1 stat gains (+45% HP) and the once-per-level spawn cadence.
✅ **Boss kill-cam** — deep slow-mo ramp on boss kills (`GameState.boss_killcam`,
`tests/killcam_probe`). 🎮 Tune KILLCAM_HOLD/DURATION by feel.
✅ **Limb dismemberment** — bone-collapse limb loss + flung wreck chunks at crit damage
and death (`EnemyBase._dismember_limb`, `tests/limbloss_probe`). 🎨 Optional upgrade:
per-chassis limb chunk meshes instead of the generic two-segment servo arm.

---

## 3. UX & accessibility ♿

### More accessibility toggles 🤖
- ✅ **Screen Shake** scale and **Flash Intensity** scale shipped (Settings + pause menu).
- ✅ **Flash Intensity now also scales world light bursts** (muzzle flash, hit/impact pops,
  explosion and grenade detonation lights; steady lights untouched) — `tests/flash_intensity_probe`.
- ✅ **Colourblind Mode shipped** (Settings + pause menu: Off / Protanopia / Deuteranopia / Tritanopia) — a daltonize overlay above every layer corrects the world, HUD, cutscenes and menus (`GraphicsSettings.colorblind_matrix`, `tests/colorblind_probe`, `tests/colorblind_render_probe`). Elite affix markers and radar blips now differ by shape (`tests/elite_marker_probe`, `tests/radar_shape_probe`). ✅ The rest of the colour-only cue audit closed #150 (2026-10-08): every remaining cue also carries text, a number or a shape.
- ✅ **Subtitle Size shipped** (Settings, 0.8-2.0x): cutscene subtitles, overlord taunts and the victory transmission scale; cutscene subtitles now wrap above the letterbox bar (`tests/subtitle_size_probe`). Damage Number Size had already shipped (`tests/damage_number_size_probe`).
- ✅ **Damage Taken slider shipped** (Settings + pause menu, 50–150%, `GraphicsSettings.damage_taken`, `tests/damage_taken_probe`). ✅ **It counts toward the grade like a tier** (x0.85 at 50%, x1.10 at 150%, named on the debrief next to the tier; `GameState.assist_score_mult`, `tests/grade_assist_probe`, issue #88). Still open: aim-assist for KBM, other modifiers.
- ✅ **Toggle Aim / Toggle Sprint / Toggle Crouch shipped** (Settings + pause menu, off by default; `PlayerInput.toggled`, `tests/toggle_input_probe`).

### Weapon Codex polish 🤖
- ✅ **Spinning 3D weapon preview shipped** — lifts each weapon's `Viewmodel` node
  into a SubViewport turntable (no `blaster-*.glb` mapping needed; the in-game guns
  are procedural meshes).
- ✅ **Auto-firing preview shipped** — the turntable now fires on a calm cadence,
  spawning each gun's real `muzzle_flash_scene` at the `Muzzle` tip (same
  `tracer_color` tint + `muzzle_scale` size weapon.gd uses) with a recoil kick
  scaled by `recoil_pitch`, and a tinted bloom for beam guns with no flash scene.
  Doubles as a live check that per-weapon FX values are wired right.
- ✅ **Weapons discovered as you hold them shipped**: the Codex lists the standard issue plus
  every gun in `GameState.discovered_weapons` (persisted in `bestiary.cfg`).

### In-run quick reference 🤖
✅ **FIELD MANUAL shipped** — a pause-menu overlay (no scene change) listing the threats alive
on the current level (discovered ones with weaknesses + counter-weapons, undiscovered as
"unidentified signature") and your arsenal with each gun's effective band
(`hud.gd` `open_field_manual`, `tests/field_manual_probe`).

---

## 4. Tech & quality 🤖

- **Performance** — ✅ a pass over the whole game (2026-12-28, `docs/PERF_NOTES.md`, "Smoother and lighter"): 10 to 25% less GPU time per frame at HIGH in the five levels measured, 0.5 GB less video memory, a third less heap after a tour of all levels. ✅ horde CPU measured (2026-10-08, `tests/horde_cost_probe`): ~55 us physics + 25 us process per robot, 60 robots ~5.5 ms (`docs/PERF_NOTES.md`). ✅ Graphics tiers measured (2026-10-08, `tools/perf_tiers.tscn`): each tier costs more than the one below (x1.3-1.6, x1.8-2.1, x1.5 per step at 4K on an Arc A370M); a live ULTRA -> HIGH switch keeps ~ULTRA cost until restart, because the freed memory stays in the allocator's blocks and keeps a 4 GB card over its VRAM budget (#156; the game offers the restart). Still open: the GPU side with a big horde.
- **Wider probe coverage** — the suite (`tools/run_tests.sh`) now covers objectives, hazards, loot, teaching, director, elites, **weapon stats**, **EMP**, **combat-damage math** (range falloff, headshots, pierce — measured in-engine, `tests/damage_math_probe`) and **save/load round-trip** (`tests/save_probe`, which caught Armory supplies being lost on Continue). **Continue-from-every-level** now gated by `tests/continue_sweep_probe`. Every boss's wounded escalation is gated by `tests/boss_phase_probe` (MANUS by `tests/manus_phase_probe`). Every player setting's save + load round trip by `tests/settings_roundtrip_probe`, and bosses in Codex preview mode staying inert by `tests/boss_preview_probe`.

---

> Maintained alongside the work. When an item ships, delete it here and note it in the
> commit/PR. The verification philosophy stays the same: build it, prove it headlessly.
