This directory defines the high-level concepts, business logic, and architecture of this project using markdown. It is managed by [lat.md](https://www.npmjs.com/package/lat.md) — a tool that anchors source code to these definitions. Install the `lat` command with `npm i -g lat.md` and run `lat --help`.

- [[architecture]] — Main architectural components and global autoloads
- [[enemies]] — Enemy state machine behaviors and roster scaling
- [[level-system]] — How levels are made from data, and what every level has around it
- [[level-devices]] — What a def can put into a level: cover, traps, gates, machines, light and weather
- [[level-tasks]] — The kinds of mission, and where their objects may stand
- [[levels-acts-1-3]] — Single levels: 01, gpt, mistral, suburb, suburb_boss, convoy, claude, grok, uplink, overseer
- [[levels-act-4]] — Single levels: alien, assembly, school, sublevel, imitation
- [[levels-act-5]] — Single levels: frostbreak, water_world, desert, neon, museum, guardrails, hivemind, airgap, descent
- [[levels-act-6]] — Single levels: crucible, lava_world, lightsout, titan, restore, archon
- [[weapons]] — Weapon manager, resources, and physics layers
- [[player]] — Player movement physics, stamina, abilities, and camera feel
- [[meta-systems]] — Campaign map progression, armory upgrades, and 3D codex compendiums
- [[testing]] — Verification philosophy and headless testing probes
