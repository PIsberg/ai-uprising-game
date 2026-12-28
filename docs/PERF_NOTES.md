# Performance notes

Headless runs have no GPU, so `tests/cpu_cost_sweep` and `tests/enemy_cost_probe`
measure the pure main-thread script + physics cost. That is the number that
decides whether a busy fight stutters on a low-end CPU. Render cost is measured
windowed with `tools/perf_measure.tscn` (per level) and `tools/perf_tiers.tscn`
(per graphics tier; see "Graphics tiers" below for how to read it).

## How to read the numbers

Both instruments time each physics tick with `tests/tick_clock.gd`: a node that
runs the first physics callback of the tick and the first process callback of
the frame, so the gap is one step as the main loop runs it (every node's physics
callback, the navigation server, the physics step, deferred calls). It leaves
out the physics server's sync and query flush before the first callback.
`tests/tick_clock_probe` (suite) calibrates it: a rig spending 2 ms per tick plus
50 ms once a second reads a median of 2.03 ms. They report the **median** tick;
the mean is dragged around by rare spikes. Repeat runs agree to within ~10%.

**Do not use `Performance.TIME_PHYSICS_PROCESS`, `TIME_PROCESS` or
`TIME_NAVIGATION_PROCESS` for this.** `main.cpp` (4.7.2, lines 5121-5141) sets
them once a second to the **worst** tick or frame of that second. A median of
per-frame reads is the spike: the same rig reads 50.04 ms. Every number in the
two sections below dated 2026-09-12 and 2026-10-04 was read that way and is
wrong; they are kept only for the record of what was tried. The 2026-09-12
"calibration" (a constant 2 ms busy-wait read 2.07 ms) could not catch this,
because for a constant cost the worst tick is the typical tick.

For attribution (which function, which physics stage), `tools/remote_profile.gd`
is the headless stand-in for the editor's Profiler tab: it runs a scene in a
child process under `--remote-debug`, enables the engine's "servers" profiler
with native calls recorded, and prints per-tick percentiles, the physics
server's step breakdown and the top script functions by self time.

## Corrected findings 2026-10-08 (#89)

Per-chassis rig (`enemy_cost_probe`, 8 woken copies, 2 for bosses), two runs:

| chassis | us per robot per tick |
|---|---|
| colossus | 138-141 |
| drone | 73-74 |
| android | 62-67 |
| spider | 46-47 |

The old instrument had put the android at 700-1300 us and the colossus at
12-14 ms. `tools/remote_profile.gd` on 8 woken androids agrees independently:
whole-tick p50 0.62 ms, p90 1.32 ms (about 75 us per robot with the player).
`tools/perf_combat.tscn` with 28 robots fighting on gpt: 1.5-3.4 ms per tick.

Campaign sweep (`cpu_cost_sweep`, every enemy present 2.4 s after load woken
onto the player): physics median 0.36-1.02 ms per tick on all 24 levels, p90
under 1.4 ms, process median 0.24-0.42 ms per frame, no level flagged HOT. The
worst single ticks (5-7 ms on suburb_boss, convoy, assembly, sublevel,
frostbreak, water_world, neon, lava_world) are one-offs inside the sample window,
not a steady cost.

So an 8-robot fight costs well under 1 ms of a 16.7 ms frame on the dev CPU.
There is no per-robot physics problem to fix; #89 is closed on this evidence.

## Horde stress (Last Stand), 2026-10-08

`tests/horde_cost_probe` starts waves 8 to 23 back to back against an
invulnerable player, so the crowd only grows. Two runs:

| enemies alive | physics p50 / p90 ms | process p50 / p90 ms |
|---|---|---|
| 8 | 0.67-0.73 / 1.04-1.06 | 0.24-0.26 / 0.38-0.39 |
| 19-23 | 1.06-1.67 / 1.46-2.16 | 0.40-0.56 / 0.56-0.76 |
| 38-40 | 2.00-2.62 / 2.81-3.24 | 0.86-0.92 / 1.06-1.20 |
| 54-63 | 3.56-3.71 / 4.72-4.99 | 1.41-1.71 / 1.71-1.97 |

Linear at roughly 55 us of physics and 25 us of process per robot. Sixty robots
cost about 5.5 ms of CPU per frame, a third of the 60 fps budget, so horde mode
is not CPU-bound on the dev machine. Single ticks peak at 5-8 ms (spawn
telegraphs instantiating). The GPU side (draw calls and lights per tier with 60
robots) still needs a windowed run.

## Body kits, 2026-12-21

Eight copies of a robot on a bare floor under one shadowed sun, windowed at 3840x2400 on the dev laptop
(Arc A370M), with and without the kit; medians of 150 frames, render CPU from two runs each:

| robot | draws, no kit / kit | render CPU ms, no kit | render CPU ms, kit | GPU ms, no kit / kit |
|---|---|---|---|---|
| SNIPER | 85 / 1125 | 0.52-0.65 | 1.46-1.69 | 47.4 / 47.7 |
| WARMECH | 53 / 1733 | 0.56-0.66 | 1.82-1.84 | 47.8 / 48.2 |
| ROLLBACK (before its VU bars shared a material) | 49 / 1497 | 0.56-0.88 | 1.58-1.66 | 47.9 / 48.0 |
| SPIDER | 85 / 1285 | 0.58-0.67 | 1.53-1.57 | 47.4 / 47.1 |

So a kit costs about 0.1-0.16 ms of render CPU per robot in view, plus 18-41 us of script a frame, and no GPU
time this could tell from noise. The draws are mostly the sun's shadow passes: a kit has 18-36 surfaces and each
is its own material. Kit parts without shadows gave back 0.2-0.4 ms for the eight; they keep them. Fewer
materials per kit is the lever if a crowd of these ever shows up in a profile. Its ceiling, counted from the
eight GLBs (#580): one merged unlit material per part takes 220 surfaces to 114 (52 of them lamps, which stay
separate), so at most about half of the 0.1-0.16 ms, and it would fold 4 to 6 metal and roughness pairs per kit
into a palette the damage shader cannot vary.

## Contact shadows level by level, 2026-12-22

`tools/contact_shadow_ab.tscn` stands a SPIDER, a DOG, a SNIPER and an ANDROID in the sun of each open-sky level
and switches the sun's contact shadows off, on, off, on in one process with the game stopped (#583). Dev laptop,
1080p HIGH. "Changed" is the share of the 1500x480 crop round their feet that moved by more than 6/255, off to on,
against off to off.

| level | cost | changed (noise) | looked at | on? |
|---|---|---|---|---|
| desert | +0.82 ms | 2.9% (0.9) | thin legs keep their shadow to the ground | yes |
| gemini | +0.84 | 2.0 (0.6) | the same, on pale ground; SPIDERs and SNIPERs fight here | yes |
| grok | +0.90 | 2.0 (0.7) | the same | yes |
| convoy | +0.82 | 3.0 (1.3) | shows as well as in the desert, but nothing with thin legs comes here | no |
| frostbreak | +0.96 | 1.5 (0.5) | the pass's dither shows as a comb on the smooth snow: worse | no |
| suburb, suburb_boss, horde, uplink | +0.75 to 1.07 | 0.8 to 3.6 (0.4 to 4.4) | dark ground, nothing to see | no |
| 01, lava_world, water_world | +1.71, +2.29, +0.78 | 0.8 to 15.6 (1.0 to 17.8) | dark or moving ground, nothing to see | no |
| guardrails (the Construct, 2026-12-26) | +0.57 | 3.2 (3.0) | nothing under the feet, and what comes here flies | no |
| alien, archon, overseer, titan | +0.90 to 1.03 | under 0.4 (0.1 to 0.3) | dark ground, nothing to see | no |

## Godot 4.8, 2026-12-22

What 4.8-stable adds that could help this game, measured on the dev laptop (Arc A370M, 1080p HIGH unless said)
and taken or left:

| 4.8 feature | measured | verdict |
|---|---|---|
| `Trail3D` (`MotionTrail`) | 40 moving rounds at 1600x900: frame 40.24-40.31 ms with ribbons, 40.10-40.17 with the old 32 ember particles each, 39.92-40.01 with neither; 40 draws either way | taken: rounds, drones, HUNTER scythes, RONIN katana |
| Contact shadows (directional lights only) | GPU: level 01 +2.0 ms, frostbreak +1.8, desert +0.8, suburb +0.7. The desert shows shadows back under feet and thin legs; level 01 and suburb show nothing above noise | taken for desert, gemini and grok (env `contact_shadows`, table below), HIGH and up; off on every other light |
| Theme sounds | n/a | taken: every button and slider |
| Full-screen shortcut | n/a | the action is taken, the engine's handler is off: it bypasses the saved window mode and lets the Enter through to the campaign map, which launches a level on it |
| `ignore_joypad_on_unfocused_application` | n/a | taken (a project setting, not probed) |
| Multi-bounce AO | about 0.05% of pixels change, 0 to +0.45 ms | left |
| Texture streaming | the desert's file textures seen by its materials are 25 MB of about 2.1 GB of texture memory, and textures inside GLBs cannot stream | left |
| `intersect_ray_into` | 0.7-1.0 us a ray against 2.2-2.4 for `intersect_ray`. A robot's sight ray runs at about 12 Hz, so 40 robots would save about 12 us a tick | left |
| Balloon focus strategy | reaches the same controls as the default in the main menu, settings, encyclopedia and codex, and 2 fewer moves in each of settings and codex can be undone by the opposite key | left |

The threaded-load deadlock (#139) is still in 4.8: `threaded_load_probe -- nowarm` hung in 3 of 132 runs, so
`GameState.warm_scripts` stays.

Contact shadow length stays at 1: `shadow_length=4` logs "This compute pipeline requires (0) bytes of push
constant data" every time on this GPU (2 runs of 2; 1 and 2 are clean).

## Smoother and lighter, 2026-12-28

Whole-game before and after, `main` at e45decdb against the branch, dev laptop (Arc A370M, 4 GB, 3840x2400). One
process per number, before and after alternated. `neon` and `01` are two runs a side, the rest one.

| | before | after |
|---|---|---|
| neon, HIGH, render scale 0.7 | 84.8, 92.6 ms GPU | 69.7, 71.9 |
| range, same | 86.9 | 65.4 |
| desert, same | 61.7 | 53.3 |
| gemini, same | 65.5 | 58.9 |
| 01, same | 61.3, 61.8 | 55.5, 55.4 |
| neon, HIGH, native 4K | 147, 151 | 83, 91 |
| neon, ULTRA, native 4K | 175, 186 | 139, 144 |
| video memory: HIGH at 0.7, five levels | 2,302-2,327 MB | 1,744-1,816 |
| video memory: neon, ULTRA, native 4K (Windows gives the process 3,009) | 3,099 | 2,446 |
| heap after building and leaving all 33 levels | 613.5 MB | 394.4 |
| the most heap at any point of that tour | 628.0 | 408.8 |
| nodes left in the tree after it, and outside it | 337, 24 | 47, 0 |
| sounds at every launch but the first | 14 s of a worker thread | 0.14 s |
| building all 33 levels, headless | 15.6 s | 20.1 s |

The last row is the price: 0.14 s a level, behind the loading screen, for robots that used to be read in the fight. The
robots of the events come on top, once: 0.15 to 0.18 s and 2.9 MB in level 01.

What each change is worth, measured alone with `tools/gpu_ab.tscn` (1080p HIGH unless said):

- **The sun under a roof.** 11 closed levels drew four shadow maps and filtered them for every pixel, for light that
  never arrives: 7.5 ms (neon) and 7.9 (range), 3.4 to 4.5 at 720p in the rest, and at most 0.15% of the pixels
  different. `school` and `lightsout` have `sun_energy` 0 and paid it too.
- **Screen-space reflections:** 1.8 to 2.3 ms. 11 levels do without (env `ssr`), under 0.9% of the pixels in 9 views each
  and nothing to see in the pairs. `restore` keeps them: its polished past was in none of the views.
- **Shadow filter at HIGH**, SOFT_HIGH to SOFT_MEDIUM: 1.7 to 3.0 ms, at most 0.5% of the pixels.
- **Mipmaps of the screen** for a post pass that never read one: 0.42 ms, no pixel.
- **The reflection atlas:** the first `ReflectionProbe` made room for 64 (543 MB). With 4 slots it is 37 MB.
- **Glyph atlases:** the font keeps one picture for every size and outline a sign ever had, 256 to 1,024 pixels square,
  once in the heap and once on the GPU. After all levels: 80 of them, 85 MB. They go with every new level now.
- **Scenes** only older levels needed: 128 MB of heap after the tour.
- **Robots read in a fight:** a cold load costs a frame of 10 to 60 ms for most, 107 to 290 for the ROLLBACK, VACUUM,
  SHARK, BREAKER, OPTIC, SMASHER, ROLLER, WHIRLWIND, MANUS and ENFORCER. The reinforcements of airgap, gpt, school,
  claude, museum, desert and uplink did that, the waves of Last Stand, and the skirmish events.

Looked at and left alone:

- **CPU:** 1.5 to 2.6 ms of script and physics a frame, no function that stands out.
- **The sun's soft edge** (`light_angular_distance`): 1.2 to 4.8 ms at HIGH, and the shadows look harder without it.
- **Blending between the sun's shadow maps:** 1.3 to 3 ms. Not tried: without it a seam may show where one map ends.
- **Navmesh query slots:** 2 MB at most, since a level's map has 2 to 1,555 polygons.
- **#156** (HIGH slow after ULTRA): ULTRA now fits the budget it used to break, but the slowdown did not show on `main`
  either that day (HIGH 147 ms after ULTRA, 151 alone), so this proves nothing about it.

How to measure it again:

- `tools/gpu_ab.tscn` switches one thing off, on, off, on in one frozen process: what it costs, how many pixels it moves,
  and with `views=N out=<dir>` the pictures from N places in the level. Off against off is the noise; at 720p with
  `laps=1` it is large.
- `tools/memory_census.tscn` builds and leaves every level. What the first lap adds may be a cache; what a second lap
  adds (`laps=2`) is a leak. It names no current level, so the
  robots of the events are not in it.
- `tools/remote_profile.gd` with `vram=40` lists the largest things in video memory.
- `Performance.OBJECT_RESOURCE_COUNT` counts only resources with a path: glyph atlases and meshes made in code are not in it.

## Graphics tiers (GPU), 2026-10-08

`tools/perf_tiers.tscn` (windowed) builds a level per tier with render scale
pinned to 1.0 and prints the viewport's measured GPU time. Dev laptop: Intel
Arc A370M, fullscreen 3840x2400 (the window mode in settings.cfg wins over any
size the tool asks for, so it prints the size it measured). One configuration
per process, after a 40 s burn-in:

| level | LOW | MEDIUM | HIGH | ULTRA | (GPU ms) |
|---|---|---|---|---|---|
| 01 | 31.1 | 42.3 | 76.2 | 117.0 | |
| titan | 29.6 | 39.8 | 72.1 | 109.1 | |
| neon | 34.8-36.0 | 55.8-59.2 | 112-134 (*) | 172-229 | 3 to 8 runs each |

Every step up costs more, by x1.3-1.4 (LOW to MEDIUM, except neon x1.6),
x1.8-2.1 (to HIGH) and x1.5 (to ULTRA). (*) neon at HIGH measures 206-236 ms
instead when the process rendered ULTRA first: the GPU memory below. Dropping below the tier a
session started at therefore shows a "Restart to apply" button in Settings and a hint in the pause
menu (`GraphicsSettings.launch_quality` / `restart_recommended`, `tests/quality_restart_probe`).

### Why HIGH stays slow after ULTRA (#156)

Not pipeline or driver state: video memory. ULTRA at 4K fills the A370M's dedicated memory up to
the budget Windows gives the process (3,009 MB on this machine). Freeing the ULTRA level returns
the resources to Godot's Vulkan allocator (VMA), but not the memory blocks they lived in: the
long-lived resources the next level keeps using (cached meshes and textures) sit scattered across
those blocks, so no block empties and none is released. The process stays over its budget, Windows
moves part of its device memory to shared system memory, and every frame reads from there.

Device-local heap during the HIGH measurement on neon, two processes each (VMA statistics printed by
an instrumented 4.7.2 build that logs `vmaGetHeapBudgets` in `get_total_memory_used`):

| first tier | VMA blocks | allocated in them | driver usage / budget | HIGH GPU ms |
|---|---|---|---|---|
| HIGH | 2,055 MB in 10 blocks | 1,877 MB | 2,055 / 3,009 MB | 129, 137 |
| ULTRA | 3,092-3,095 MB in 32 blocks | 1,876 MB | 3,095 / 3,009 MB | 222, 239 |

The same 1,876 MB of live resources, held in 32 blocks instead of 10. Godot's own
`RENDERING_INFO_VIDEO_MEM_USED` (the `vram_mb` column `perf_tiers` prints) counts the allocations,
so it reads about 2,060 MB either way and cannot show this. The process's
`\GPU Process Memory(*)\Shared Usage` counter does, and HIGH's GPU time follows it across 8
processes: 327 MB shared (the baseline) gave 118-134 ms, 502-665 MB gave 227-230 ms, 722-740 MB gave
330-356 ms. A half-resolution ULTRA burn (`burn_scale=0.5`) made it worse (330-356 ms), not better:
it is the first build's block layout plus the next build's demand that crosses the budget, not
ULTRA's own peak.

Only a restart compacts the allocator, so "Restart to apply" is the fix inside the game. A GPU with
more memory than the tier's peak never crosses its budget. The engine side (Godot could defragment,
or keep long-lived resources out of blocks a level frees) is reported upstream as godotengine/godot#126825 (#171).

Splits measured with `ablate=` (titan, one process each):
- **MSAA** at HIGH: none 60.1, 2x 68.6 (shipped), 4x 74.5 ms.
- **MSAA** at ULTRA: none 100.4, 4x 109.9 (shipped), 2x 202.6 ms. 2x with
  ULTRA's effects hits a slow path on this GPU; no tier ships that pairing.
- **SSR** at HIGH on neon: about 10 ms of 112-123. Volumetric fog: within noise.

Four traps, all of which produced wrong numbers on the way here:
1. **A level spawns outside its own subtree.** FX, pickups and enemies go into
   `current_scene` (the tool itself) and some go into root. Freeing only the
   level's holder left them alive, adding about 13k primitives per run (166k
   to 257k over 8 runs). `perf_tiers` and `perf_measure` now free everything
   new under the tool and root after each level.
2. **Throttling.** The first ~30 s run about 40% faster than steady state, so
   whatever is measured first looks cheap. Burn in with `burn=`.
3. **In-process state.** GPU cost depends on what the process rendered before:
   allocator blocks left over budget by an earlier build (#156, above). Run one
   configuration per process.
4. **Variance.** Identical configurations in separate processes still ranged
   112-236 ms before trap 3 was understood. Read medians of repeats, never one
   run.

## Findings 2026-09-12 (SUPERSEDED: read from the once-a-second worst-tick monitor)

Campaign sweep (`cpu_cost_sweep`, every enemy woken onto the player):

| level | enemies | physics ms/tick, full fight | with enemy scripts frozen |
|---|---|---|---|
| gpt | 5 | 1.2 | 1.1 |
| gemini | 7 | 7.8 | 5.1 |
| suburb_boss | 5 | 6.2 | 1.3 |
| claude | 12 | 8.7 | 2.9 |
| assembly | 5 | 7.0 | 1.1 |
| water_world | 8 | 6.7 | 2.6 |
| lava_world | 9 | 5.8 | 2.6 |

Process (idle-frame) time is 1.3-3 ms everywhere. Physics time is where the
levels differ, and it collapses when the enemies' `_physics_process` is
disabled, so it is enemy per-tick work.

Per-chassis rig (`enemy_cost_probe`, 8 copies on a flat navmesh, woken):
every chassis costs roughly **0.5-1.5 ms per robot per physics tick** (android
~1.3, drone ~1.0, spider ~0.6, server ~0.3); bosses more (colossus ~12-14 ms
per copy). Eight androids alone are ~10 ms of a 16.7 ms frame.

Additive isolation (separate process per variant, 8 androids, median of 4 s):

| variant | us per copy per tick |
|---|---|
| bare CharacterBody3D + capsule | 7 |
| + NavigationAgent3D, avoidance on | 21 |
| + NavigationAgent3D, avoidance off | 8 |
| full android scene, idle | 700-1200 |
| full scene, enemy `_physics_process` disabled | 63 |
| full scene, `_run_state()` skipped | 112 |

So the cost is gated by the enemy state machine, yet wall-clock timers around
the script's own calls (`_perceive`, `_run_state`, `move_and_slide`, the
locomotion audio) sum to only ~50 us per robot-tick. The remaining ~1 ms per
robot is engine work that the state logic triggers and that runs later in the
same physics tick (transform-change propagation to the ~30 child nodes, physics
or navigation server sync, or deferred calls). Skipping the per-tick body
rotation, freeing the RobotModel, the lights, the audio players or the
particles did not move the number decisively inside the noise. Navigation
avoidance is enabled on 21 enemy scenes but nothing consumes `velocity_computed`;
it measured only ~13 us per robot, so it is not the cost.

## Follow-up 2026-10-04 (#89; SUPERSEDED, same monitor)

- `enemy_cost_probe` had hung on a script error since the lazy scene tables
  (#94) turned `ENEMY_SCENES` into paths; it now uses `LevelBuilder.enemy_scene`.
- The physics server is not the cost. With 8 woken robots of each chassis, the
  server reports 9-12 collision pairs, 8 active objects and 8-11 islands, against
  1 / 0 / 0 for the player and floor alone. Broadphase and contact work for a
  handful of pairs cannot add up to milliseconds.
- Jolt does not help measurably. Five interleaved processes each (8 androids,
  `physics/3d/physics_engine` through a temporary override.cfg): medians 1904 us
  per robot (GodotPhysics3D) and 3728 us (Jolt).
- Tick timing on the dev machine was far noisier that day than the 2x noted
  above: one config read 283 to 52827 us per robot across runs, and two chassis
  once reported the identical median, which suggests `TIME_PHYSICS_PROCESS` was
  re-read from the same tick across frames. Headless timing cannot attribute this
  further; the profiler step below is still the way.

~~Open: attribute the ~1 ms per active robot with the editor profiler.~~
Resolved 2026-10-08: there was no ~1 ms; see "Corrected findings" above.

## Shadow meshes (#56)

The importer stores a second, position-only copy of every mesh for the shadow
and depth passes. Over the 80 models that was 19.9 MB in memory
(`tools/scene_weight.gd`) and 19.2 MB of shipped imports. `tools/shadow_mesh_ab.tscn`
(windowed) renders copies of one model under a shadowed sun and a shadowed lamp
with the shadow meshes on, off, on, off in one process. Dev laptop (Arc A370M,
3840x2400), 2026-11-13:

| model | copies | on (GPU ms) | off | same-setting noise |
|---|---|---|---|---|
| rusty_claws_robot | 8 | 56.535 | 56.476 | 0.051 |
| walking_robot_gun | 16 | 50.620 | 50.652 | 0.015 |
| robot-killer_model | 16 | 49.534 | 49.529 | 0.012 |
| mech_police | 16 | 48.921 | 48.911 | 0.089 |
| robot_dog_v2 | 16 | 49.120 | 49.163 | 0.056 |
| Prop_Crate | 16 | 47.669 | 47.697 | 0.026 |

No difference outside the noise. The tool is not blind to shadow cost: with
`shadows=0` the BEHEMOTH scene drops from 56.7 to 49.0 ms. The last frames
compare the same way: on against off differs in 0.14 to 0.24% of pixels, on
against on in 0.14 to 0.23% (4 models). So no model imports one
(`meshes/create_shadow_meshes=false`, enforced by `check_import_budget.py`) and
shipped imports went from 220.4 to 201.2 MB. Not measured: a level in play, and
any GPU other than this one; a tile-based mobile GPU could answer differently.
