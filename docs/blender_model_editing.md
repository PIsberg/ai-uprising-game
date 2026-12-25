# Editing the robot models with Blender (headless)

This project's enemy robots are downloaded CC0 GLBs (Quaternius mechs, the Godot
`RobotExpressive` humanoid, Kenney parts). We make them look **fierce** by adding
geometry — horns, tusks, spiked pauldrons, blades, back-crests — to the existing
meshes and re-exporting *forked* GLBs, so the originals (and any enemy still using
them) are untouched.

All of this is done with **Blender driven headlessly** (no GUI dragging): a Python
(`bpy`) script reads a small JSON config describing the parts to add, attaches them
to the right bone, and exports a new GLB plus a quick preview render. The render
loop is the fast iteration path; the real check is re-importing into Godot.

> Status: parts that should MOVE with the fight are a **body kit**, not a fork (see
> [Body kits](#body-kits-parts-that-move)): `sniper`, `warmech`, `hunter`, `ravager`, `rollback`,
> `reward`, `spider` and `mauler` have one. Forks weld static parts into the skinned mesh. `hive` ships a
> character fork (`quaternius_bot_hive.glb`, `cfg_bot_hive.json`): its network link
> made physical as an uplink mast, with a Godot-side beacon on the tip (see
> [Attaching Godot nodes to an edited model](#attaching-godot-nodes-to-an-edited-model)). `gunner`
> ships a second character fork (`quaternius_gunner_siege.glb`, `cfg_gunner_siege.json`):
> recoil spades, gun shield, ammo drum and a rotary mount, with the barrel cluster itself
> built in Godot on the `Gun` bone because it has to spin. `raptor` ships a third
> (`quaternius_flyergun_strike.glb`, `cfg_flyergun_strike.json`): wings, engines, V tail,
> beak, belly gun and talons, with its strafing run reflown as a stoop to match. The humanoid
> (`quaternius_heavy` = `RobotExpressive`, used by sentinel/mauler) is a
> known-hard case — see [Gotchas](#gotchas).

## Install

Blender is free / open-source. Installed once via winget:

```sh
winget install --id BlenderFoundation.Blender -e
```

Binary (Windows): `C:/Program Files/Blender Foundation/Blender 5.1/blender.exe`.
Run any script with:

```sh
"C:/Program Files/Blender Foundation/Blender 5.1/blender.exe" \
  --background --python tools/blender/<script>.py -- <args...>
```

`--background` = no window. Everything after `--` is passed to the script.

## The pipeline

```
probe a model  ->  write a parts config  ->  fierce2.py builds + exports + renders
   (bones,           (JSON: spikes/blades        |
    extents,          per bone)                  v
    facing)                              quick Blender preview PNG
                                                  |
                                                  v
                                     copy GLB into assets/, godot --headless --import,
                                     load the scene, assert animations survived,
                                     then screenshot in-engine (tools/robot_portrait.tscn)
```

### 1. Probe the model first

Never place parts blind. `tools/blender/probe.py` dumps mesh names, per-bone vertex
extents, the bone list, and the animation clips; `tools/blender/bones.py` adds bone
world positions and a base render so you can confirm **facing and scale**.

```sh
blender --background --python tools/blender/probe.py -- assets/models/robots/quaternius_gunner.glb
blender --background --python tools/blender/bones.py -- assets/models/robots/quaternius_gunner.glb /tmp/base.png
```

Facts worth knowing up front:
- Quaternius `CharacterArmature` bots (`bot`, `gunner`, `flyergun`) face **−Y**
  (front), **+Z up**, confirmed by the red `Eye` bone sitting at −Y. They are a
  **single skinned mesh** with vertex groups — the easy case.
- Every Quaternius GLB ships a stray unparented `Icosphere` (junk). The script strips it.
- The Quaternius mechs import **untextured**; the in-game look comes from
  `RobotModel` (tint + menace emission). Added parts reuse a dark source material so
  the engine tint stays uniform — don't bake new colors into the GLB.

### 2. Write a parts config

A config is JSON: input GLB, output fork, preview path, rig mode, and a list of
parts. Each part is a `spike` (cone), `blade` (box) or `cyl` (drum/tube: `r`, `len`,
optional `r2` taper, axis +Z before `rot`) placed at `loc` (the model's own Blender
space), rotated `rot` (degrees), sized, and bound to a `bone`. Optional `cam`/`tgt` pin
the preview camera, and `views` renders extra angles
(`[{"cam":[x,y,z],"tgt":[x,y,z],"render":"path.png"}]`): the auto-framed camera is thrown
off by the junk Icosphere's bounds, and one angle hides half the parts.

See `tools/blender/cfg_gunner_siege.json` for a complete example. Coordinates come
straight from the probe extents.

### 3. Build it

```sh
blender --background --python tools/blender/fierce2.py -- tools/blender/cfg_gunner_siege.json
```

`fierce2.py`:
- imports the GLB, strips junk,
- builds each part, applies its transform,
- **attaches** it (see rig modes below),
- exports the forked GLB (`export_animations` + `export_skins` on),
- renders an auto-framed workbench preview for a fast eyeball.

Iterate on the config + re-run until the preview looks right.

### 4. Verify in Godot (the real test)

```sh
cp <fork>.glb assets/models/robots/
godot --headless --import                      # generates the .import + uid
godot --headless --script tools/blender/verify_glb_example.gd   # asserts AnimationPlayer + clips
godot --path . res://tools/robot_portrait.tscn -- enemies=<id> out=<dir>   # windowed: four views in-engine
```

Wiring an enemy to its fork is a one-line edit in the enemy `.tscn`: change the
model `ext_resource` `path` **and** `uid` (read the uid from the new `.glb.import`).
Anim names (`CharacterArmature|Idle` …) and the mesh scale transform are preserved
by the fork, so it's a drop-in.

## Attaching Godot nodes to an edited model

When game state should show on an added part (HIVE's mast-tip beacon dies when the
unit is jammed), mount a node on the bone the part is skinned to, as
`EnemyHive._build_uplink` does:

- Convert the part's Blender position to the GLB's space (`x, z, -y`), push it
  through the instanced `Mesh` node's transform, and express it in the bone's
  **rest** frame (`get_bone_global_rest`), so the offset does not depend on which
  animation frame the model is on at spawn.
- **Cancel the rig's internal scale.** These skeletons carry a large scale that the
  skin undoes for vertices, but a `BoneAttachment3D` child inherits it: an
  uncorrected 4 cm beacon rendered 6.5 m wide and blacked out the screen. Position
  checks pass regardless, so assert the world size too (`tests/hive_uplink_probe`).
- Unshaded materials drop emission. Drive the glow through albedo instead.
- For a part that needs the model's facing and scale, not only a position (GUNNER's
  barrel cluster, `EnemyGunner._build_rotor`), set the whole transform:
  `rest_global.affine_inverse() * (mesh_root.global_transform * Transform3D(Basis.IDENTITY, pos))`.
  The node then lives in the GLB's own units and axes, so it is built at model scale
  and the rig's internal scale cancels without a separate correction.
- **Check the model against its hitbox.** The forks `fierce2.py` makes of the Quaternius
  gunner stand 0.54 units ahead of the original's origin (measured: the Body bone of
  `quaternius_gunner.glb` against its bladed fork), so at the scene's 2.1 scale the visible
  body stood 1.27 m in front of the collision box. `gunner.tscn` offsets the `Mesh` node by
  +0.99 on Z and `diffusion.tscn` by +1.2. Swapping a fork for its original moves the body
  back by the same amount. `tests/model_on_hitbox_probe` fires at the face, head and body of
  every robot on these rigs and fails when the shots miss the collision shape.
  `godot --path . tools/hitbox_coverage.tscn -- only=<id> fit=1 out=<dir>` (windowed) paints
  what lets a shot through red and prints boxes for it. Put those for a head, a back or a hull
  in `HitShell.BOXES`, not in the scene's capsule: that one also walks, and a wider or taller
  one jams in doorways. A head that is not where the robot looks from gets `head_height`.

## Body kits: parts that move

A fork is static: its blades never swing. A body kit is a second, small GLB whose parts stay
separate, each hung on a bone and moved by the enemy's script.

1. **Measure the pose, not the file.** `godot --headless --path . --audio-driver Dummy
   res://tools/pose_dump.tscn -- enemies=<id> out=<dir>` writes the robot as it stands in the first
   frame of its idle clip, in its body frame and primkit's axes (+X right, +Y ahead, +Z up, metres),
   with every bone's place. Rest poses and GLB units are of no use here.
2. **Model against those numbers** in `tools/blender/build_kits.py`: one function per robot,
   `k.part(name, bone, hinge)` per part (or with a parent part: a flame on its nozzle). The part's
   origin is its hinge. A material with emission is a lamp; build one per lamp the script should drive
   on its own, and share one between lamps that act together (each material is a draw call).
3. **Build and import:** `blender --background --python tools/blender/build_kits.py -- <id>`, then
   `godot --headless --path . --import`. In the new `.import` set `meshes/create_shadow_meshes=false` and
   `import_script/path="res://tools/import/compress_meshes.gd"` and import again.
4. **Wire it:** `kit = ExtResource(...)` on the scene's `Model` node (`hide_bones` folds a stock part
   away). In the script: `_kit = ($Model as RobotModel).body_kit`, and a `_tick_kit(delta)` called from
   `_process` that returns when it is null or the robot is dead.
   A part that stands past the body's collision asks `BodyKit.clear_ahead` how far it may (the SNIPER's
   rails), and one that touches the ground looks for it where the part is (the WARMECH's spades).
5. **Look at it in each phase** (`slope=18` tilts the floor): add the phase to `POSES` in `tools/robot_portrait.gd` and shoot it. Then
   assert the motion in `tests/body_kit_probe` through the attack's real entry point.

## Rig modes (`"rig"` in the config)

| mode | when | how parts attach |
|------|------|------------------|
| `skin` | single skinned mesh w/ vertex groups (Quaternius `bot`/`gunner`/`flyergun`) | new part gets a vertex group named after the bone (weight 1) and is **joined** into the main mesh; animates perfectly. **Reliable.** |
| `childmesh` | multi-mesh, bone-parented parts (`RobotExpressive`/`quaternius_heavy`) | skins each part to its bone. Works for size but see the gotcha. |

## Gotchas

- **Place against the *mesh*, not the rest bones.** On `RobotExpressive` the meshes
  are bone-parented in a *modeled* pose (head mesh sits at z≈3) while the rest-pose
  bones are elsewhere (head bone at z≈0.67). Use per-mesh world bounds
  (`tools/blender/meshbounds.py`), not bone positions.
- **The humanoid carries a 100× object scale.** Joining a scale-1 cone into that
  mesh, or object-parenting to it, mangles the part size. Skinning avoids the scale
  problem but then the part tracks the *bone* while the dome tracks via *bone-parent*
  — different binds — so the added crown **floats above the head** in Godot. The
  correct fix for this model is a Godot-side `BoneAttachment3D` on the Head bone with
  a measured dome offset (the project already does bone-driven attachment in
  `ModelPoser`). Deferred; the three Quaternius bots don't have this problem.
- **Relative render paths land on the drive root.** Blender resolved
  `tools/blender/preview_x.png` to `C:	oolslender\`, not the repo. `fierce2.py`
  now absolutizes the path against the cwd; previews are gitignored.
- **`Date.now()` / random** aren't needed; keep configs deterministic so a re-run
  reproduces the exact fork.

## Files

- `tools/blender/probe.py` — structure + per-bone extents + clips
- `tools/blender/bones.py` — bone world positions + base render
- `tools/blender/meshbounds.py` — per-mesh world bounds (for bone-parented models)
- `tools/blender/fierce2.py` — the config-driven build/export/render engine
- `tools/blender/split_regions.py` — cuts a rig-less GLB into named limb parts by world-space boxes, optionally narrowed to one material, and can drop a material outright (`cfg_rusty_claws_limbs.json` for BEHEMOTH-X; `cfg_combat_robot_limbs.json` for APEX ENDOFRAME, whose cannons, barrels, thighs and shins are mirrored pairs in shared meshes and whose display slab is dropped), so a script can swing each part with `PartRig` without splitting a big mesh at spawn (`PartRig.split_groups` took about 1.3 s on its 337k triangles); a region can also be narrowed to a cylinder about one axis (`cfg_wheeled_robot_parts.json` cuts the ROLLER's wheel out from between its fork legs, and its two arms, offline because that mesh's vertices read back garbage from the renderer in a windowed run); `cfg_robot_shark_parts.json` cuts the RAZORFIN's tail at its peduncle and drops the baked bubble spheres. `cfg_steampunk_robot_parts.json` cuts the GUNSLINGER's legs below the hips and keeps its forearms whole by claiming their material first. `cfg_robot_warbot_parts.json` cuts the WARBOT's stubby legs out from under its pelvis ball. `cfg_another_robot_parts.json` cuts the REAPER's legs below the hips and keeps its rifle whole by claiming its two materials first (the names follow the body's sides, since the scene yaws the model 180 degrees). `cfg_utility_robot_parts.json` cuts the OPTIC's two wheel feet (tires only, cylinders about x) and its two welding torches; a region can list `exclude` boxes whose faces it leaves to the next region or the rest, which keeps the OPTIC's shins (they run from the knee the torch hangs on, through the torch's box, down to the wheel) with the body. The joined mesh is unparented and its transform baked before the cut, so every part exports at the root with world-space vertices (a part left in a scaled, rotated Sketchfab frame had a bounding box 1.3x too big). `cfg_reaper_whirlwind_parts.json` cuts the WHIRLWIND's two long blades (their own material) from the core that grips them, so only the blades whirl. Each cut replaces the GLB in place (the game loads the parts; nothing reads the whole mesh), so the uncut source lives in git only: recover it with `git show $(git log --format=%H --diff-filter=A -- assets/models/robots/<name>.glb | tail -1):assets/models/robots/<name>.glb > <out.glb>` and feed that to the script
- `tools/glb_weld.py` — no Blender needed: run it last on a decimated or cut static GLB. It merges vertices with the same position and UV and normals within 2 degrees (BEHEMOTH-X 442,808 to 256,731, MANUS 123,292 to 98,843, RONIN 163,065 to 156,279, TERMINATOR 102,209 to 96,130; in 12 views each, no further from the original than two renders of the original are from each other)
- `tools/blender/cfg_*.json` — example part configs (one per enemy flavor)
- `tools/blender/build_howitzer.py` — builds the HOWITZER (`howitzer_walker.glb`) from primitives: bevelled boxes and cylinders in three groups joined into `Hull`, `Legs` and `GunBarrel` (under an empty `Gun`), six flat materials, no textures. It asserts the model stands 0 to 4.3 m and is centred, so `RobotModel`'s fit neither scales nor shifts it and the numbers in the script are the body-frame numbers `enemy_howitzer.gd` uses. Pass PNG paths after `--` for workbench previews.
- `tools/blender/build_reaper.py` / `build_gunslinger.py` — build the REAPER (`reaper_droid.glb`: `Body`, `Rifle`, `LegL`, `LegR`) and the GUNSLINGER (`gunslinger_automaton.glb`: `Body`, `Forearms`, `LegL`, `LegR`) from primitives through `tools/blender/primkit.py`, which also recentres the model and scales it (by at most 3 %) to its `fit_height`, so RobotModel's fit is a scale of 1 and the numbers the script prints (hips, the rifle's brake, the gun-arm's elbow and tip) are the body-frame numbers the game sees. They replaced two Sketchfab Standard models (#517). A lamp is a material with a flat emissive colour: RobotModel keeps it lit and fades it on death (`authored_glow_probe`); keep its energy near 3, since 6 blows out to white in game.
- `tools/blender/build_server.py` / `build_dog.py` — build a robot from primitives and export it (`serving_bot.glb` ships as four meshes, Head / ArmL / ArmR / the column, so `enemy_server.gd` can pose them with `PartRig`; rerun the script after changing the parts, it renders a preview PNG to the path given after `--`)
- `tools/blender/build_kits.py` — builds every body kit (or the ones named after `--`) from primitives
- `tools/pose_dump.tscn` — headless: an enemy's mesh and bones as it stands in its idle pose, body frame, as OBJ + JSON (`-- enemies=a,b out=<dir>`)
- `tools/robot_portrait.tscn` — windowed: a 2x2 sheet of an enemy per phase of its fight (`-- enemies=hunter pose=rest+dash out=<dir>`; `kit=0` without its kit, `hitbox=1` with its collision shape)
