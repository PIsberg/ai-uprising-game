# Credits

## Third-party assets

### Enemy boss model (`assets/models/robots/quaternius_heavy.glb`)
**"Animated Robot"** by **Quaternius** (https://quaternius.com), via
https://poly.pizza/m/QCm7qe9uNJ — rigged/animated, used for the SENTINEL
(the TERMINATOR, APEX ENDOFRAME, moved to `combat_robot.glb`). Released under **CC0 1.0** (public domain) — no
attribution required, credited here as courtesy.

### Sound effects (`assets/audio/samples/`)
**"Sci-Fi Sounds"** (explosionCrunch, laserLarge, laserSmall) and **"Impact Sounds"**
(impactMetal_medium, impactGeneric_light, impactMining, impactWood_medium,
footstep_concrete) by **Kenney** (https://kenney.nl/assets/sci-fi-sounds,
https://kenney.nl/assets/impact-sounds), released under **CC0 1.0** (public
domain): no attribution required, credited here as courtesy. Re-encoded mono and
level-matched to the synth sounds they replace by `tools/import_samples.py`.

### Gunshots (`assets/audio/samples/{pistol,rifle,shotgun,magnum,longshot,chaingun}_fire_*.ogg`)
**"The Free Firearm Sound Library"** by Ben Jaszczak, Brian Nelson, Kevin Heras and
Matthew Nanney (https://opengameart.org/content/the-free-firearm-sound-library),
released under **CC0 1.0** (public domain): no attribution required, credited here as
courtesy. Cut to single shots, high-passed and layered over the game's own synthesized
thump by `tools/import_samples.py`.

### PBR surface textures (`assets/textures/pbr/`)
Concrete031, Concrete034, Concrete036, MetalPlates006, and MetalPlates007 from
**ambientCG** (https://ambientcg.com),
released under **CC0 1.0** (public domain) — no attribution required, credited here as courtesy.

### HDRI sky (`assets/environments/hdri/`)
"Industrial Sunset (Pure Sky)" from **Poly Haven** (https://polyhaven.com/a/industrial_sunset_puresky),
released under **CC0 1.0** — no attribution required, credited here as courtesy.

### Enemy robot models (`assets/models/robots/`)
- **"Animated Mech Pack"** (George, Leela, Mike, Stan — used for the colossus,
  android, brute, and mech) by **Quaternius** (https://quaternius.com),
  via https://opengameart.org/content/animated-mech-pack.
- **"Sci-Fi Essentials Kit"** (Enemy_EyeDrone, Enemy_QuadShell, Enemy_Trilobite —
  used for the drone/seeker/overseer, sniper, and spider; Prop_HealthPack,
  Prop_Syringe and Prop_KeyCard in `assets/models/pickups/` — the health and
  overclock pickups and the objective keycard)
  by **Quaternius** (https://quaternius.com), via
  https://opengameart.org/content/sci-fi-essentials-kit.

- **Low-poly robot** (`quaternius_bot.glb` — used for the STRIDER chicken-walker
  enemy) by **Quaternius** (https://quaternius.com), via Poly Pizza
  (https://poly.pizza/), released under **CC0 1.0**.
- **Robot Enemy Large Gun** (`quaternius_gunner.glb` — the GUNNER heavy) and
  **Robot Enemy Flying Gun** (`quaternius_flyergun.glb`) by **Quaternius**
  (https://quaternius.com), via Poly Pizza, released under **CC0 1.0**.
- **Mech** (`quaternius_mech.glb` — the WARMECH siege walker) by **Quaternius**
  (https://quaternius.com), via Poly Pizza (https://poly.pizza/m/o3Ps8z8ByP),
  released under **CC0 1.0**.

- **Blender forks** of the Quaternius models above, edited for this game (extra
  weapons, masts, shields, wings): `quaternius_bot_armed.glb`
  and `quaternius_bot_hive.glb` (from `quaternius_bot.glb`), `quaternius_gunner_armed.glb`
  and `quaternius_gunner_siege.glb` (from
  `quaternius_gunner.glb`), `quaternius_flyergun_armed.glb` and
  `quaternius_flyergun_strike.glb` (from `quaternius_flyergun.glb`), and
  `quaternius_mech_armed.glb` (from `quaternius_mech.glb`). CC0 like their originals.
- **Body kits** (`assets/models/robots/kits/`): `kit_sniper.glb`, `kit_warmech.glb`, `kit_hunter.glb`,
  `kit_ravager.glb`, `kit_rollback.glb`, `kit_reward.glb`, `kit_spider.glb` and `kit_mauler.glb`, built
  for this game from primitives by `tools/blender/build_kits.py`. No third-party material.

All Quaternius packs/models are released under **CC0 1.0** (public domain)
— no attribution required, credited here as courtesy.

### Sketchfab robot models (`assets/models/robots/`)
Each model's author, title, licence and link below come from the Sketchfab metadata
in the file itself (`asset.extras`) or, where the shipped file was re-exported from
Blender and lost it, from the downloaded original that the shipped file's nodes match.
- **"Robot Ball"** by **grabthesky** (https://sketchfab.com/3d-models/robot-ball-adbb26da045e4ca8aad09461e414f2a5), **CC-BY 4.0**: `robot_ball.glb`, the ORB.
- **"Robot Dog"** by **lenat_1** (https://sketchfab.com/3d-models/robot-dog-b8b37615db1344da9ded592adba8e6b6), **CC-BY 4.0**: `robot_dog_v2.glb`, the K-9 DOG.
- **"Robot"** by **SkibidiSanya** (https://sketchfab.com/3d-models/robot-04100853f8624cfb8c607ccaef8d4442), **CC-BY 4.0**: `robot_minigun.glb`, the RIPPER. Modified: its 1024 px base-colour map is downscaled to 512 px (`tools/glb_cap_textures.py`, #56).
- **"Robot Shark"** by **Gianmarco** (https://sketchfab.com/3d-models/robot-shark-2ec4e968688446878b23383769eca79f), **CC-BY 4.0**: `robot_shark.glb`, the RAZORFIN.
- **"Utility Robot"** by **nickheitzman** (https://sketchfab.com/3d-models/utility-robot-efe7b67fc77748949562e51c30795dd8), **CC-BY 4.0**: `utility_robot.glb`, the OPTICON. Modified: cut into parts, and duplicate vertices welded.
- **"Robot-Killer Model"** by **Moonlightlll** (https://sketchfab.com/3d-models/robot-killer-model-f3947935b27c4bb29da0734b31d2d37a), **CC-BY 4.0**: `robot-killer_model.glb`, the RONIN. Modified: decimated to 35 % of its triangles (`tools/blender/decimate.py`) and its 29 base-colour pictures over 512 px downscaled to 512 (`tools/glb_cap_textures.py`, #56), and duplicate vertices welded (`tools/glb_weld.py`).
- **"Reap the Whirlwind"** by **TooManyDemons** (https://sketchfab.com/3d-models/reap-the-whirlwind-297e1595d6cf4466bf5c7803db8c5bd8), **CC-BY 4.0**: `reaper_whirlwind.glb`, the WHIRLWIND.
- **"Robot arm wip 2"** by **3DHaupt** (https://sketchfab.com/3d-models/robot-arm-wip-2-cb006bfafc20421f9f6f674f127f918b), **CC-BY 4.0**: `robot_arm_wip_2.glb`, the MANUS boss. Modified: decimated, and duplicate vertices welded.
- **"Rusty Humanoid Robot With Claws"** by **Pigcraft** (https://sketchfab.com/3d-models/rusty-humanoid-robot-with-claws-6bb359bacbd046c5b7bc766b8c0e1933), **CC-BY 4.0**: `rusty_claws_robot.glb`, the BEHEMOTH-X boss. Modified: decimated, cut into limbs, and duplicate vertices welded.

The next four lost their metadata on re-export and no original was left on the dev
machine. Each was matched through the Sketchfab API on its triangle count and
material count, taken from the file as first committed (before any decimation or
limb cutting). The brackets give our triangles of the listing's faceCount, then our
materials of its materialCount.
- **"Combat robot"** by **TECHGUY (tech-2144)** (https://sketchfab.com/3d-models/combat-robot-3445eff6ee4340a38a10c3fdaf625af8), **CC-BY 4.0**: `combat_robot.glb`, the TERMINATOR boss, APEX ENDOFRAME (122,006 of 122,006 triangles, 4 of 4 materials). Modified: cut into parts, and duplicate vertices welded (`tools/glb_weld.py`).
- **"Combat Steampunk Robot"** by **Andrei Milin (milinam2002)** (https://sketchfab.com/3d-models/combat-steampunk-robot-81914abdc5b64b259d36ec7044118949), **CC-BY 4.0**: `combat_steampunk.glb`, the BREAKER (46,261 of 46,261, 4 of 4). Modified: duplicate vertices welded.
- **"Wheeled Robot"** by **Andrei Milin (milinam2002)** (https://sketchfab.com/3d-models/wheeled-robot-6701a4f2603a44bdbd9139967025858b), **CC-BY 4.0**: `wheeled_robot.glb`, the ROLLER (33,343 of 33,344, 1 of 1).
- **"Mech Robotic Police 3D Model w/ Scifi Gun"** by **HeiMan Chan (HeiManChan)** (https://sketchfab.com/3d-models/mech-robotic-police-3d-model-w-scifi-gun-a748deca84da4f84b90a3436d0783f89), **CC-BY 4.0**: `mech_police.glb`, the ENFORCER (90,956 of 91,168, 15 of 15; the file's root node is `Mech_Robotic_Police.obj`). Modified: its eleven 1024 px base-colour maps and eleven 1024 px emission maps are downscaled to 512 px (`tools/glb_cap_textures.py`, #56); geometry, materials and the other maps are as downloaded.

### Other robot models (`assets/models/robots/`)
- **"RobotExpressive"** by **Tomás Laulhé** (https://www.patreon.com/quaternius), modifications by **Don McCurdy**, from the three.js examples (https://github.com/mrdoob/three.js/tree/dev/examples/models/gltf/RobotExpressive), **CC0 1.0**: `RobotExpressive.glb`, the MAULER and the SYCOPHANT. The shipped file is byte-identical to that copy (git blob `6fec9cfb`).
- **"Robot"** by **Polygonal Mind**, from the Trash Polka set of the Polygonal Mind Open Source Initiative (https://github.com/PolygonalMind/initiative-opensource-release), converted to GLB by **ToxSam** (https://github.com/ToxSam/cc0-models-Polygonal-Mind/tree/main/projects/trash-polka, listed at https://www.opensource3dassets.com as `trash-polka-022`), **CC0 1.0**: `Robot.glb`, the WAR-BOT. The file as first committed is byte-identical to `projects/trash-polka/Robot.glb` in that repository (git blob `8726a430`, 528,196 bytes); the shipped file is that mesh cut into body and legs for the walk (#435).
- `serving_bot.glb` (the SERVER, MAITRE-D') is original to this game, built from primitives by `tools/blender/build_server.py`.
- `howitzer_walker.glb` (the HOWITZER) is original to this game, built from primitives by `tools/blender/build_howitzer.py`. It replaced a CC-BY-NC download (#406).
- `reaper_droid.glb` (the REAPER) and `gunslinger_automaton.glb` (the GUNSLINGER) are original to this game, built from primitives by `tools/blender/build_reaper.py` and `tools/blender/build_gunslinger.py`. They replaced two Sketchfab Standard downloads, whose terms forbid keeping a model as a stand-alone file in a public repository (#517).

### Weapon models (`assets/models/weapons/`)
**"Blaster Kit" (2.1)** by **Kenney** (https://kenney.nl), via
https://opengameart.org/content/blaster-kit, released under **CC0 1.0**
(public domain) — no attribution required, credited here as courtesy.

### UI font (`assets/fonts/Orbitron.ttf`)
**Orbitron** by **Matt McInerney**, from Google Fonts
(https://fonts.google.com/specimen/Orbitron), licensed under the
**SIL Open Font License 1.1** (see `assets/fonts/Orbitron_OFL.txt`).

### Suburban houses, cars and street props (`assets/models/suburb/`)
**"City Kit (Suburban)"** and **"Car Kit"** by **Kenney** (https://kenney.nl),
released under **CC0 1.0** (public domain) — no attribution required, credited
here as courtesy. Used for the Maple Grove houses, parked cars, fences, and
trees.

### Final boss model (`assets/models/boss/giant_robot.glb`)
**"Giant Robot"** by **Dann Beeson**, via Poly Pizza
(https://poly.pizza/m/1kbGZOnhOwf), licensed under
**Creative Commons Attribution (CC-BY 3.0)** (https://creativecommons.org/licenses/by/3.0/).
Used as the PROMETHEUS-0 mega-boss. Attribution required by the license.

### Data shard model (`assets/models/props/data_crystal.glb`)
**"Crystal"** by **dook**, via Poly Pizza (https://poly.pizza/m/3saqXqoOti),
released under **CC0 1.0** (public domain) — no attribution required, credited
here as courtesy. Used for the collectible data shards.

### Off-world drone model (`assets/models/aliens/robot_flyer.glb`)
Animated robot by **dook**, via Poly Pizza (https://poly.pizza/u/dook), released
under **CC0 1.0** (public domain) — no attribution required, credited here as
courtesy. Used for the Void Sentinel (the off-world war drone) enemy.

All other models, materials, audio (every sound not listed above is synthesized by `SoundSynth`), and code in this project are original.
