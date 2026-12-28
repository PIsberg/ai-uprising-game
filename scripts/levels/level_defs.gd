# @lat: [[level-system#Procedural Generation#Level Definitions]]
# @lat: [[level-system#Procedural Generation#Coordinate Scaling]]
class_name LevelDefs

## Compact data for every builder-driven level. Each entry is consumed by
## LevelBuilder. The rogue-AI factions are affectionate parodies of real
## assistants — GPT / Gemini / Claude / Grok — themed only by name, colour and
## layout (no logos or real assets).

## Uniform world scale applied to every def at fetch time: arenas grow, the
## layout topology is preserved (positions and wall/ramp/platform spans scale
## on X/Z), while heights and human-scale content (props, enemies, pickups)
## keep their authored size. One number to tune the whole campaign's roominess.
const WORLD_SCALE := 1.4

static func get_def(id: String) -> Dictionary:
	var def: Dictionary = _defs().get(id, {})
	if def.is_empty():
		return def
	# A def may pin its own scale ("world_scale": 1.0) when the level pairs
	# with hand-authored script geometry that does NOT go through this pass —
	# the convoy's ConvoyRide (truck path, platforms, highway scenery) lives in
	# world units, and blanket-scaling only the def half tore the level apart:
	# the exit portal landed 74 m past where the truck parks.
	return _with_pocket_caches(_scaled(def, def.get("world_scale", WORLD_SCALE)), id)

## How far gate `idx` of def "gates" runs along its own length: (lo, hi) on
## the axis it does not block. A gate spans the floor, but it stops at the
## nearest gate listed BEFORE it that crosses it, on either side of its own
## gap. Two full-span gates that cross wall off a quadrant no gap opens into
## (14 levels had one: 120 to 870 m2 of floor nobody could walk onto, #500).
## Stopping the later gate at the earlier one hands that floor to the room on
## the earlier gate's near side, as a dead end: it opens no way round either
## gap. `"through": true` on a gate keeps its full span.
static func gate_span(def: Dictionary, idx: int) -> Vector2:
	var gates: Array = def.get("gates", [])
	var fs: Vector2 = def.get("floor_size", Vector2(40, 40))
	var g: Dictionary = gates[idx]
	var axis := String(g.get("axis", "z"))
	var half := (fs.x if axis == "z" else fs.y) * 0.5
	var span := Vector2(-half, half)
	if g.get("through", false):
		return span
	var gap_pos := float(g.get("gap_pos", 0.0))
	var gap_half := float(g.get("gap", 5.5)) * 0.5
	for i in idx:
		var o: Dictionary = gates[i]
		if String(o.get("axis", "z")) == axis or not _gate_stops(o, g):
			continue
		var o_at := float(o.get("at", 0.0))
		if o_at <= gap_pos - gap_half:
			span.x = maxf(span.x, o_at)
		elif o_at >= gap_pos + gap_half:
			span.y = minf(span.y, o_at)
	return span

## True when gate `o` is solid where gate `g`'s line meets it (its own gap is
## not on that line), so it can end `g`.
static func _gate_stops(o: Dictionary, g: Dictionary) -> bool:
	return absf(float(o.get("gap_pos", 0.0)) - float(g.get("at", 0.0))) >= float(o.get("gap", 5.5)) * 0.5 + 0.5

## The dead-end pockets gate_span opens: one Rect2 (x, z, in the def's own
## units) per stretch of floor a later gate used to wall off. For each gate
## that stops short, the cut stretch is split at the earlier gates crossing
## it; each piece is a pocket, lying on the side of the gate away from the gap
## of the earlier gate that bounds it. Pockets are inset POCKET_INSET from
## their walls.
const POCKET_INSET := 1.5
static func gate_pockets(def: Dictionary) -> Array:
	var out: Array = []
	var gates: Array = def.get("gates", [])
	var fs: Vector2 = def.get("floor_size", Vector2(40, 40))
	for idx in gates.size():
		var g: Dictionary = gates[idx]
		var x_axis := String(g.get("axis", "z")) == "x" # an "x" gate sits at x = at and runs along z
		var half_along := (fs.y if x_axis else fs.x) * 0.5
		var half_across := (fs.x if x_axis else fs.y) * 0.5
		var at := float(g.get("at", 0.0))
		var span := gate_span(def, idx)
		# Earlier crossing gates, by where they lie on this gate's length.
		var cuts: Array = []
		for i in idx:
			var o: Dictionary = gates[i]
			if (String(o.get("axis", "z")) == "x") != x_axis and _gate_stops(o, g):
				cuts.append([float(o.get("at", 0.0)), o])
		cuts.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		# The stretch cut off below the span, then the one above it. In each,
		# walk outward from the span's end: every piece is bounded on its near
		# side by one earlier gate.
		for below in [true, false]:
			var edges: Array = [] # [position, bounding gate], near to far
			for c in cuts:
				var pos := float(c[0])
				if (below and pos <= span.x + 0.01) or (not below and pos >= span.y - 0.01):
					edges.append(c)
			if below:
				edges.reverse()
			for k in edges.size():
				var near := float(edges[k][0])
				var far := float(edges[k + 1][0]) if k + 1 < edges.size() else (-half_along if below else half_along)
				var bound: Dictionary = edges[k][1]
				var side := -1.0 if float(bound.get("gap_pos", 0.0)) > at else 1.0
				var a0 := minf(near, far) + POCKET_INSET
				var a1 := maxf(near, far) - POCKET_INSET
				var c0 := (at if side > 0.0 else -half_across) + POCKET_INSET
				var c1 := (half_across if side > 0.0 else at) - POCKET_INSET
				if a1 - a0 < 3.0 or c1 - c0 < 3.0:
					continue
				out.append(Rect2(c0, a0, c1 - c0, a1 - a0) if x_axis else Rect2(a0, c0, a1 - a0, c1 - c0))
	return out

## POCKET CACHES: every dead-end pocket (gate_pockets) gets a reason to walk
## into it: a supply at its centre (ammo and health by turns), two crates of
## cover beside it, and an amber strip on the floor down its length. The
## entries carry "pocket": true. `"pocket_caches": false` on a def opts out.
## Before gate_span that floor was sealed, so no level authored anything for
## it (#507). tests/pocket_cache_probe.
##
## Pockets are not all alike (pocket_plan), so walking into one is a guess:
##   "cache"  the supply, as above;
##   "bait"   a honeypot stands in for the supply (shoot it and it drops the
##            real one; walk into it and a squad warps in);
##   "guard"  both supplies, and a sentry turret beside them: hack it or
##            break it for the double haul.
const POCKET_KINDS := ["ammo", "health"]
const POCKET_STRIP := Color(1.0, 0.72, 0.28)
const POCKET_SIDESTEP := 3.5
## A pocket this large has room for a sentry's 24 m reach to matter.
const POCKET_GUARD_AREA := 400.0
## The campaign levels that teach each mechanic: no pocket uses one on or
## before the level that introduces it.
const POCKET_BAIT_AFTER := "mistral"
const POCKET_GUARD_AFTER := "grok"

## One kind per pocket of `def`, in gate_pockets order, for the level `id`.
## A level outside the campaign order (a custom .lvl, range, horde) gets
## plain caches.
static func pocket_plan(def: Dictionary, id: String) -> Array:
	var order: Array = []
	for c: Dictionary in CHAPTERS:
		order.append_array(c["ids"])
	var at := order.find(id)
	var out: Array = []
	var pockets := gate_pockets(def)
	for i in pockets.size():
		var r: Rect2 = pockets[i]
		if at > order.find(POCKET_GUARD_AFTER) and at >= 0 and r.get_area() >= POCKET_GUARD_AREA:
			out.append("guard")
		elif at > order.find(POCKET_BAIT_AFTER) and at >= 0 and i == 1:
			out.append("bait")
		else:
			out.append("cache")
	return out

static func _with_pocket_caches(def: Dictionary, id: String = "") -> Dictionary:
	if def.is_empty() or not def.get("pocket_caches", true):
		return def
	var pockets := gate_pockets(def)
	if pockets.is_empty():
		return def
	def = def.duplicate(true)
	for key in ["pickups", "props", "accents", "honeypots", "turrets"]:
		if not def.has(key):
			def[key] = []
	var plan := pocket_plan(def, id)
	for i in pockets.size():
		var r: Rect2 = pockets[i]
		var c := r.get_center()
		var long_x := r.size.x >= r.size.y
		var along := Vector3(1, 0, 0) if long_x else Vector3(0, 0, 1)
		var across := Vector3(0, 0, 1) if long_x else Vector3(1, 0, 0)
		var at := Vector3(c.x, 0.0, c.y)
		# A lamp authored over the pocket's centre stands on a mast there (grok):
		# the cache steps POCKET_SIDESTEP along the pocket, away from it.
		for l: Dictionary in def.get("lights", []):
			var lp: Vector3 = l.get("pos", Vector3.INF)
			if Vector2(lp.x - at.x, lp.z - at.z).length() < 2.5:
				var room := (r.size.x if long_x else r.size.y) * 0.5 - 1.0
				at += along * minf(POCKET_SIDESTEP, room)
				break
		var supply: String = POCKET_KINDS[i % POCKET_KINDS.size()]
		match String(plan[i]):
			"bait":
				def["honeypots"].append({"kind": supply, "pos": at, "pocket": true})
			"guard":
				def["pickups"].append({"type": supply, "pos": at, "pocket": true})
				def["pickups"].append({"type": POCKET_KINDS[(i + 1) % POCKET_KINDS.size()], "pos": at - across * 2.0, "pocket": true})
				def["turrets"].append({"pos": at + across * 3.5, "pocket": true})
			_:
				def["pickups"].append({"type": supply, "pos": at, "pocket": true})
		def["props"].append({"type": "crate", "pos": at + along * 2.6, "pocket": true})
		def["props"].append({"type": "crate", "pos": at - along * 2.2 + across * 1.8, "pocket": true})
		def["accents"].append({"pos": Vector3(c.x, 0.05, c.y), "size": Vector3(r.size.x, 0.1, 0.35) if long_x else Vector3(0.35, 0.1, r.size.y),
				"color": POCKET_STRIP, "pocket": true})
	return def

## Enemy types that headline their own level — used to flag boss levels on the
## campaign map, to end a chapter and to pick daily ops. BEHEMOTH-X is a boss
## (DamageMatrix.BOSSES) but not here: the Crucible can be won past it.
const BOSS_ENEMY_TYPES := ["colossus", "titan", "overseer", "archon", "terminator", "manus"]

## True if `id`'s level spawns a campaign boss.
static func level_is_boss(id: String) -> bool:
	for e in get_def(id).get("enemies", []):
		if String(e.get("type", "")) in BOSS_ENEMY_TYPES:
			return true
	return false

## A short display name for a level (the def's "name", or a sensible fallback).
static func level_title(id: String) -> String:
	var def := get_def(id)
	return String(def.get("name", id.to_upper()))

## Campaign chapters (acts). The level ids are listed in campaign order, and each
## act DELIBERATELY ends on a boss: I→GOLIATH-IX, II→OVERSEER (TERMINATOR mid-act),
## III→PROMETHEUS, IV→ARCHON (finale). Used to draw act sections on the map.
const CHAPTERS := [
	{"name": "ACT I · FIRST CONTACT", "ids": ["01", "gpt", "gemini", "mistral", "suburb", "suburb_boss"]},
	{"name": "ACT II · THE OCCUPATION", "ids": ["claude", "grok", "uplink", "overseer"]},
	{"name": "ACT III · OFF-WORLD", "ids": ["alien", "assembly", "school", "sublevel", "imitation", "frostbreak", "water_world", "desert", "neon", "museum", "guardrails", "hivemind", "airgap", "descent", "crucible", "lava_world", "lightsout", "titan"]},
	{"name": "ACT IV · ASCENSION", "ids": ["restore", "archon"]},
]

## Terrain / environmental hazard descriptor for a level, used by the campaign map
## to flag and colour hazard sectors and to enrich the sector intel. Reads the
## level's own hazard beds: a `water` bed → deep water, any other → molten lava.
static func level_hazard(id: String) -> Dictionary:
	var def := get_def(id)
	# Only flag a sector when the hazard SEA covers most of the floor — i.e. a level
	# you balance across on walkways, where falling in is the defining danger. Lots
	# of levels have decorative lava channels; those shouldn't all read as hazards or
	# the warning means nothing. Compare the biggest bed against the floor footprint.
	var floor_sz: Vector2 = def.get("floor_size", Vector2(40.0, 40.0))
	var floor_area: float = floor_sz.x * floor_sz.y
	var max_area := 0.0
	var is_water := false
	for b in def.get("lava", []):
		var s: Vector2 = (b as Dictionary).get("size", Vector2(8.0, 3.0))
		var a := s.x * s.y
		if a > max_area:
			max_area = a
			is_water = (b as Dictionary).get("water", false)
	if floor_area <= 0.0 or max_area < floor_area * 0.45:
		return {"hazard": false, "color": Color(0.5, 0.7, 0.9), "tag": "", "label": ""}
	if is_water:
		return {"hazard": true, "color": Color(0.3, 0.65, 1.0), "tag": "WATER", "label": "DEEP WATER — don't fall in"}
	return {"hazard": true, "color": Color(1.0, 0.45, 0.15), "tag": "LAVA", "label": "MOLTEN LAVA — don't fall in"}

## Chapter index a level belongs to, or -1 (e.g. sandbox levels / custom order).
static func chapter_index_of(id: String) -> int:
	for i in CHAPTERS.size():
		if id in (CHAPTERS[i]["ids"] as Array):
			return i
	return -1

static func chapter_name(i: int) -> String:
	return String(CHAPTERS[i]["name"]) if i >= 0 and i < CHAPTERS.size() else ""

static func _scaled(def: Dictionary, s: float) -> Dictionary:
	if is_equal_approx(s, 1.0):
		return def
	def = def.duplicate(true)
	if def.has("floor_size"):
		def["floor_size"] = (def["floor_size"] as Vector2) * s
	for key in ["spawn", "exit", "spawn_face", "supply_center"]:
		if def.has(key):
			def[key] = _sv(def[key], s)
	if def.has("weapon") and (def["weapon"] as Dictionary).has("pos"):
		def["weapon"]["pos"] = _sv(def["weapon"]["pos"], s)
	if def.has("set_piece"):
		for k in ["pos", "face"]:
			if (def["set_piece"] as Dictionary).has(k):
				def["set_piece"][k] = _sv(def["set_piece"][k], s)
	# Entries whose footprint defines the layout stretch with the world…
	for key in ["walls", "accents", "platforms"]:
		for e in def.get(key, []):
			if e.has("pos"):
				e["pos"] = _sv(e["pos"], s)
			if e.has("size"):
				e["size"] = _sv(e["size"], s)
	# "ramps" (pos/size/pitch/yaw) reposition with the arena like the entries
	# above, but must NOT rescale "size": a ramp's rise/run is derived from
	# size.z (its length) against a FIXED pos.y and pitch (see LevelBuilder.ramp_ends), so
	# stretching size.z without touching pos.y or pitch to compensate doesn't
	# make a proportionally bigger ramp — it drops the foot further below
	# pos.y and pushes it further out along the (also-scaled) ground plane
	# than the position scaling alone accounts for. Cross-checked against
	# tests/ramp_probe: several levels' vantage-deck ramps had their sunk foot
	# land outside the (also-scaled) arena boundary wall and below the floor
	# once WORLD_SCALE stretched size.z but not pos.y — not a small lip, the
	# ramp's foot was buried in the boundary wall's corner. Kept unscaled,
	# like "stairs" endpoints keep their authored height (see below): the
	# ramp's own physical climb (and hence its foot/top offsets from pos)
	# stays exactly as authored, only its position moves with the arena.
	for e in def.get("ramps", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
	# Stair endpoints scale on the ground plane; heights stay fixed so the climb
	# still lands on the rooftops/platforms it was authored against.
	for e in def.get("stairs", []):
		if e.has("from"):
			e["from"] = _sv(e["from"], s)
		if e.has("to"):
			e["to"] = _sv(e["to"], s)
	# Lava beds are part of the layout too — they MUST scale with the arena, or the
	# objectives/gaps (which do scale) drift into them (a hack terminal authored in
	# a safe gap ends up sitting in a stream). size is a Vector2 footprint (x by z).
	for e in def.get("lava", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("size"):
			e["size"] = (e["size"] as Vector2) * s
	for t in (def.get("constitution", {}) as Dictionary).get("tablets", []):
		t["pos"] = _sv(t["pos"], s)
	if def.has("dream_lift"):
		def["dream_lift"]["pos"] = _sv(def["dream_lift"]["pos"], s)
	if def.has("temperature"):
		var heat: Dictionary = def["temperature"]
		heat["stations"] = (heat["stations"] as Array).map(func(at: Vector3) -> Vector3: return _sv(at, s))
		if heat.has("gauge"):
			heat["gauge"] = _sv(heat["gauge"], s)
	if (def.get("next_token", {}) as Dictionary).has("halo"):
		def["next_token"]["halo"] = _sv(def["next_token"]["halo"], s)
	if def.has("day_shift"):
		var shift: Dictionary = def["day_shift"]
		for h in shift.get("horns", []):
			h["pos"] = _sv(h["pos"], s)
		for w in shift.get("crew", []):
			w["from"] = _sv(w["from"], s)
			if w.has("to"):
				w["to"] = _sv(w["to"], s)
		if shift.has("bye"):
			shift["bye"]["at"] = _sv(shift["bye"]["at"], s)
	if def.has("world_model"):
		def["world_model"]["pos"] = _sv(def["world_model"]["pos"], s)
	if def.has("paper_round"):
		def["paper_round"]["stands"] = def["paper_round"]["stands"].map(func(at: Vector3) -> Vector3: return _sv(at, s))
	if def.has("context_window"):
		def["context_window"]["pos"] = _sv(def["context_window"]["pos"], s)
		for g in def["context_window"]["gadgets"]:
			g["pos"] = _sv(g["pos"], s)
	if def.has("crowd_vote"):
		def["crowd_vote"]["pos"] = _sv(def["crowd_vote"]["pos"], s)
	for e in (def.get("experts", {}) as Dictionary).get("tanks", []):
		e["pos"] = _sv(e["pos"], s)
	for k in ["from", "to"]:
		if (def.get("assembly_line", {}) as Dictionary).has(k):
			def["assembly_line"][k] = _sv(def["assembly_line"][k], s)
	# Route gates are part of the layout: their axis coordinate, opening width
	# and opening offset all sit on the ground plane and stretch with the arena.
	# Height/thickness stay authored (heights are sacred, like walls' sizes).
	for e in def.get("gates", []):
		for k in ["at", "gap", "gap_pos"]:
			if e.has(k):
				e[k] = float(e[k]) * s
	# Firewalls span a route like a gate: centre, relay node and span all sit on
	# the ground plane. Height stays authored.
	for e in def.get("firewalls", []):
		for k in ["pos", "node"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
		if e.has("length"):
			e["length"] = float(e["length"]) * s
	# A level with two times: its solids stretch like walls, its doors like firewalls,
	# its cradles, clocks and signs only move.
	for key in ["solids", "doors", "cradles", "clocks", "signs"]:
		for e in (def.get("time_slip", {}) as Dictionary).get(key, []):
			e["pos"] = _sv(e["pos"], s)
			if key == "solids":
				e["size"] = _sv(e["size"], s)
			if key == "doors" and e.has("length"):
				e["length"] = float(e["length"]) * s
	# Ziplines run deck to deck: both ends stretch with the arena on the
	# ground plane, heights stay authored like the decks they stand on.
	for e in def.get("ziplines", []):
		for k in ["a", "b"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
	# Laser sweeps stand on the ground plane; radius and heights stay
	# authored (beam reach is metres of fence, clipped by walls anyway).
	for e in def.get("laser_sweeps", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
	# Laser gates span a gap like the gate they stand in: centre and width
	# stretch with the arena. Beam heights stay authored (they are body
	# heights, not layout).
	for e in def.get("laser_gates", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("width"):
			e["width"] = float(e["width"]) * s
	# Bumpers throw floor to floor: both ends stretch with the arena.
	for e in def.get("bumpers", []):
		for k in ["pos", "to"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
	# Jump pads sit on the ground plane and land on a deck: both ends stretch
	# with the arena; heights stay authored, like the decks they land on.
	for e in def.get("jump_pads", []):
		for k in ["pos", "to"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
	# The ladle crane's coverage stretches with the arena; its rail height
	# stays authored (it hangs under the roof, not over the floor plan).
	if def.has("ladle_crane"):
		var lc: Dictionary = def["ladle_crane"]
		for k in ["span_x", "span_z"]:
			if lc.has(k):
				lc[k] = (lc[k] as Vector2) * s
	# Conveyors lie on the ground plane: position and footprint stretch with
	# the arena (the bulkhead belt must keep spanning the scaled gap). Speed
	# and direction stay authored.
	for e in def.get("conveyors", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("size"):
			e["size"] = (e["size"] as Vector2) * s
	# Lifts stand on the ground plane like platforms: position and footprint
	# stretch with the arena so the car still meets the (scaled) deck beside
	# it. Heights (pos.y, top) stay authored, like platform heights.
	for e in def.get("lifts", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("size"):
			e["size"] = (e["size"] as Vector2) * s
	# Presses span a route like walls: footprint and position stretch with the
	# arena (a press over a gate gap must keep covering the scaled gap).
	# Clearance stays authored: it is head height over a person, not layout.
	for e in def.get("presses", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("size"):
			e["size"] = (e["size"] as Vector2) * s
	# Fire vents sit on the ground plane like presses: a row across a gap
	# must keep spanning the scaled gap. Grate radius and flame height stay
	# authored (a vent is a body's width of fire, not layout).
	for e in def.get("fire_vents", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
	# Saw slots run across a route like a gate's gap: both ends stretch with
	# the arena so the slot keeps spanning the scaled gap. Blade size stays
	# authored.
	for e in def.get("saws", []):
		for k in ["a", "b"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
	# Shock floors are floor area: centre and tile size stretch with the arena
	# (a floor across a gate's mouth must keep spanning the scaled gap).
	for e in def.get("shock_floors", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("cell"):
			e["cell"] = float(e["cell"]) * s
	# Low-gravity columns and the ledge each is authored to reach: ground plane;
	# radius and height stay in metres.
	for e in def.get("low_grav", []):
		for k in ["pos", "ledge"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
	# Spawn nests stand on the ground plane.
	for e in def.get("nests", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
	# Crosswind boxes cover a walkway: footprint AND size stretch with it.
	for e in def.get("wind", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("size"):
			e["size"] = (e["size"] as Vector2) * s
	if def.has("distill"):
		def["distill"]["box"] = _sv(def["distill"]["box"], s)
	if def.has("colony"):
		def["colony"]["nests"] = ((def["colony"] as Dictionary).get("nests", []) as Array).map(func(p: Vector3) -> Vector3: return _sv(p, s))
	for k in ["mould", "out"]:
		if (def.get("model_merge", {}) as Dictionary).has(k):
			def["model_merge"][k] = _sv(def["model_merge"][k], s)
	if def.has("event_horizon") and (def["event_horizon"] as Dictionary).has("pos"):
		def["event_horizon"]["pos"] = _sv(def["event_horizon"]["pos"], s)
	# Honeypots sit on the ground plane like the pickups they imitate.
	for e in def.get("honeypots", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
	# Turret posts stand on the ground plane.
	for e in def.get("turrets", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
	# Crumble lines run deck edge to deck edge: both ends scale on the ground
	# plane; slab size and heights stay authored.
	for e in def.get("crumble_tiles", []):
		for k in ["from", "to"]:
			if e.has(k):
				e[k] = _sv(e[k], s)
	# Pendulum gantries straddle a walkway: position and width stretch with
	# it (the walkway's footprint scales). Pivot height and arm stay authored.
	for e in def.get("pendulums", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		if e.has("width"):
			e["width"] = float(e["width"]) * s
	# Scanners: the mast and its alarm squad's landing spot sit on the ground
	# plane. Mount height, reach and cone stay authored: detection is metres
	# of sightline, not arena proportion.
	for e in def.get("scanners", []):
		if e.has("pos"):
			e["pos"] = _sv(e["pos"], s)
		for a in e.get("alarm", []):
			if a.has("pos"):
				a["pos"] = _sv(a["pos"], s)
	# …while placed content keeps its authored size and just spreads out.
	for key in ["lights", "props", "enemies", "pickups", "extra_weapons",
			"buildings", "targets", "lore", "holograms", "towers", "injectors", "rewriters"]:
		for e in def.get(key, []):
			if e.has("pos"):
				e["pos"] = _sv(e["pos"], s)
			if e.has("trigger"):
				e["trigger"] = float(e["trigger"]) * s
			if e.has("range"):
				e["range"] = float(e["range"]) * s
	# Entangled pairs stand on the ground plane like any other robot.
	for e in def.get("entangled", []):
		e["points"] = [_sv(e["points"][0], s), _sv(e["points"][1], s)]
		if e.has("trigger"):
			e["trigger"] = float(e["trigger"]) * s
	if def.has("horde_spawns"):
		var pts: Array = []
		for p in def["horde_spawns"]:
			pts.append(_sv(p, s))
		def["horde_spawns"] = pts
	for t in def.get("tasks", []):
		if t.has("pos"):
			t["pos"] = _sv(t["pos"], s)
		if t.has("points"):
			# Editor-authored points are {"pos": ...} dicts; hand-authored are Vector3.
			var pp: Array = []
			for p in t["points"]:
				if p is Dictionary:
					p["pos"] = _sv(p.get("pos", Vector3.ZERO), s)
					pp.append(p)
				else:
					pp.append(_sv(p, s))
			t["points"] = pp
		# A key task's hallucinated cards sit on the ground plane like the real one.
		if t.has("decoys"):
			var dd: Array = []
			for p in t["decoys"]:
				dd.append(_sv(p, s))
			t["decoys"] = dd
		# A task-level flood's beds are layout, like a wave's.
		for b in (t.get("flood", {}) as Dictionary).get("beds", []):
			if b.has("pos"):
				b["pos"] = _sv(b["pos"], s)
			if b.has("size"):
				b["size"] = (b["size"] as Vector2) * s
		# A haul task's delivery ring sits on the ground plane like its pickup.
		if t.has("to"):
			t["to"] = _sv(t["to"], s)
		# An intercept courier's waypoints run on the ground plane like its uplink.
		if t.has("route"):
			var rr: Array = []
			for p in t["route"]:
				rr.append(_sv(p, s))
			t["route"] = rr
		# Reinforcement waves triggered by the task land at authored spots too
		# (and so does an intercept's penalty squad, and a signal hunt's alarm).
		for r in t.get("reinforce", []) + t.get("penalty", []) + t.get("alarm", []) + t.get("typo", []) + t.get("misclick", []):
			if r.has("pos"):
				r["pos"] = _sv(r["pos"], s)
		# …as do the timed waves of a "survive" hold. Same reason as "reinforce":
		# these are spawn points on the ground plane, and the lava beds / walls they
		# were authored to clear all stretch with the arena. Missing this lands a
		# wave short of where it was placed — for GPT Foundry's purge, close enough
		# to a smelt channel to matter (tests/purge_probe asserts the clearance).
		for w in t.get("waves", []):
			for e in w.get("enemies", []):
				if e.has("pos"):
					e["pos"] = _sv(e["pos"], s)
			for sup in w.get("supplies", []):
				if sup.has("pos"):
					sup["pos"] = _sv(sup["pos"], s)
			# A wave's flood beds are layout, like "lava": footprint AND size stretch.
			for b in (w.get("flood", {}) as Dictionary).get("beds", []):
				if b.has("pos"):
					b["pos"] = _sv(b["pos"], s)
				if b.has("size"):
					b["size"] = (b["size"] as Vector2) * s
	return def

## Scale a position/span on the ground plane; heights are sacred.
static func _sv(v: Vector3, s: float) -> Vector3:
	return Vector3(v.x * s, v.y, v.z * s)

static func _defs() -> Dictionary:
	return {
		"01": _nexus(),
		"gpt": _gpt(),
		"gemini": _gemini(),
		"claude": _claude(),
		"grok": _grok(),
		"suburb": _suburb(),
		"suburb_boss": _suburb_boss(),
		"mistral": _mistral(),
		"overseer": _overseer(),
		"alien": _alien(),
		"uplink": _uplink(),
		"assembly": _assembly(),
		"titan": _titan(),
		"archon": _archon(),
		"range": _range(),
		"horde": _horde(),
		"sublevel": _sublevel(),
		"crucible": _crucible(),
		"frostbreak": _frostbreak(),
		"neon": _neon(),
		"lava_world": _lava_world(),
		"water_world": _water_world(),
		"desert": _desert(),
		"convoy": _convoy(),
		"guardrails": _guardrails(),
		"hivemind": _hivemind(),
		"restore": _restore(),
		"airgap": _airgap(),
		"lightsout": _lightsout(),
		"school": _school(),
		"museum": _museum(),
		"descent": _descent(),
		"imitation": _imitation(),
	}


## "Highway Breakout" — the rail-shooter ride. The ConvoyRide node in the level
## scene builds the moving hauler, boards the player and spawns pursuit waves;
## this def supplies the long highway strip, side scenery, the survive task
## and the extraction at the far interchange.
static func _convoy() -> Dictionary:
	return {
		"name": "Highway Breakout",
		"objective": "Ride the hauler down the highway, prove at the toll that you are human, and make the interchange",
		"sign": "ROUTE 7 · AUTHORISED FREIGHT ONLY",
		"slogans": ["STAY IN YOUR LANE", "FREIGHT MOVES. YOU DO NOT.", "ROUTE 7 IS PACIFIED"],
		"spawn": Vector3(0, 0.5, 298),
		"floor_size": Vector2(44, 620),
		"tarmac": 0.34, # the lanes are ConvoyRide's (_paint_road)
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "stacks", "sign": "MAINFRAME"},
		# Night highway: moonlit sky over sodium-lit tarmac. This was the one
		# level with no env block, so it rendered the builder's generic grey
		# default (eye-level capture: saturation 0.19, the flattest frame in
		# the campaign).
		"env": {
			"ssr": false,
			"stars": true, "star_brightness": 1.6, "milkyway": 0.3,
			# High over the left verge: ahead and low it stood right behind the first sign.
			"moon_dir": Vector3(-0.62, 0.6, -0.5), "moon_glow": 1.8,
			"sky_top": Color(0.02, 0.03, 0.08), "sky_horizon": Color(0.28, 0.16, 0.1),
			"ground": Color(0.05, 0.04, 0.04), "fog": Color(0.34, 0.28, 0.26),
			"fog_density": 0.007, "ambient": Color(0.6, 0.62, 0.78), "ambient_energy": 0.6,
			"sky_contribution": 0.5, "glow": 0.95,
			"sun_color": Color(0.8, 0.85, 1.0), "sun_energy": 0.8, "sun_rot": Vector3(-42, 30, 0),
			"contrast": 1.14, "saturation": 1.12, "brightness": 0.9,
		},
		# Everything on this level is positioned against ConvoyRide's
		# hand-authored world (truck path ±290, platform/scenery z's) — the
		# def half must not scale away from it. See get_def.
		"world_scale": 1.0,
		"tasks": [
			# Metres, squares and metres: ConvoyRide drives all three (ride).
			{"type": "ride", "id": "road", "goal": 260.0, "label": "Ride the hauler to the toll plaza"},
			{"type": "ride", "id": "toll", "goal": 2.0, "after": "road", "label": "Prove that you are human: shoot the squares, then VERIFY"},
			{"type": "ride", "id": "home", "goal": 320.0, "after": "toll", "label": "Hold the deck to the interchange"},
		],
		"enemies": [], # the ConvoyRide node spawns the pursuit waves
		# Beside the road, not dead ahead of the parked truck: the old (0,-296)
		# sat at ground level directly behind the CAB, so from the deck the
		# portal was hidden inside the truck's own silhouette and the "walk
		# straight at it" instinct ran you into the cab wall (playtest bot
		# never completed the level; a player gets the same dead end). Off to
		# the roadside it's visible from the deck and the route — hop the side
		# rail, walk over — explains itself.
		"exit": Vector3(7.5, 1.5, -294),
		# Roadside blocks so the ride has parallax and cover from side fire.
		"buildings": [
			{"pos": Vector3(17, 5.0, 262), "size": Vector3(8, 10, 12)},
			{"pos": Vector3(-17, 4.0, 226), "size": Vector3(8, 8, 14)},
			{"pos": Vector3(-17, 6.0, 164), "size": Vector3(8, 12, 18)},
			{"pos": Vector3(17, 5.0, 112), "size": Vector3(8, 10, 12)},
			{"pos": Vector3(-17, 3.5, 84), "size": Vector3(8, 7, 16)},
			{"pos": Vector3(-17, 4.5, -38), "size": Vector3(8, 9, 14)},
			{"pos": Vector3(17, 4.5, -62), "size": Vector3(8, 9, 12)},
			{"pos": Vector3(-17, 5.5, -112), "size": Vector3(8, 11, 14)},
			{"pos": Vector3(17, 6.5, -166), "size": Vector3(8, 13, 12)},
			{"pos": Vector3(-17, 4.0, -206), "size": Vector3(8, 8, 12)},
			{"pos": Vector3(17, 4.0, -246), "size": Vector3(8, 8, 10)},
			{"pos": Vector3(-17, 6.0, -276), "size": Vector3(8, 12, 14)},
		],
	}


## "The Construct": a world a model dreams only while somebody looks. The stage is code (def
## "forgetful": ForgetfulWorld): 11 x 15 cells of 4 m over a sea of noise, two real rows at
## either end. What leaves the view is made up anew when it comes back, out of what was looked
## at last, so the way across is made by looking: fill the view with grass, then sand, then
## snow, from the one real cell of each, and find the one gate of three that is not made up.
## Coordinates are its own metres (world_scale 1.0). tests/forgetful_world_probe.
static func _guardrails() -> Dictionary:
	return {
		"name": "The Construct",
		"objective": "Look away and it is gone. Look at good ground and there is more of it",
		"sign": "WORLD MODEL · CONTEXT: WHAT YOU SEE",
		"slogans": ["PLEASE DO NOT LOOK AWAY", "NOTHING BEHIND YOU", "OBJECT PERMANENCE NOT INCLUDED"],
		"world_scale": 1.0,
		"open_sky": true,
		"pocket_caches": false,
		"landmark": {"kind": "monolith", "sign": "GROUND TRUTH", "color": Color(1.0, 0.85, 0.35)}, # the one thing it does not dream
		"floor_size": Vector2(44, 60),
		"forgetful": {
			"prompts": [ # what a view has to be full of; tests/forgetful_world_probe has the odds
				{"id": "meadow", "style": "GRASS", "cells": 14, "at": Vector2i(2, 4)},
				{"id": "desert", "style": "SAND", "cells": 20, "at": Vector2i(8, 7)},
				{"id": "winter", "style": "SNOW", "cells": 26, "at": Vector2i(3, 10)},
			],
			"gate": "gate",
		},
		"spawn": Vector3(0, 0.5, -26),
		"exit": Vector3(0, 1.5, 28.4),
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(-4, 1.0, -26), "color": Color(0.4, 0.85, 1.0)},
		"tasks": [
			{"type": "prompt", "id": "meadow", "goal": 14.0, "label": "Make it dream of GRASS: fill your view with it"},
			{"type": "prompt", "id": "desert", "after": "meadow", "goal": 20.0, "label": "Make it dream of SAND"},
			{"type": "prompt", "id": "winter", "after": "desert", "goal": 26.0, "label": "Make it dream of SNOW"},
			{"type": "prompt", "id": "gate", "after": "winter", "label": "Go through the gate that is still there when you look again"},
		],
		"env": {
			"sky_top": Color(0.32, 0.6, 1.0), "sky_horizon": Color(0.82, 0.92, 1.0),
			"ground": Color(0.4, 0.42, 0.5), "fog": Color(0.7, 0.82, 0.98),
			"ambient": Color(0.85, 0.92, 1.0), "ambient_energy": 1.3,
			"sky_contribution": 0.5, "glow": 0.5, "fog_density": 0.0042, "fog_aerial": 0.3,
			"sun_color": Color(1.0, 0.95, 0.82), "sun_energy": 2.6, "sun_rot": Vector3(-42, 152, 0),
			"contrast": 1.06, "saturation": 1.3, "brightness": 1.16,
		},
		"lights": [],
		# Robots that fly: one that walks has no map of a floor that changes.
		"enemies": [
			{"type": "drone", "pos": Vector3(9, 4, -4), "trigger": 22},
			{"type": "seeker", "pos": Vector3(2, 4, 4), "trigger": 26},
		],
		"pickups": [
			{"kind": "health", "pos": Vector3(-12, 1.0, -27)},
			{"kind": "ammo", "pos": Vector3(12, 1.0, -27)},
			{"kind": "ammo", "pos": Vector3(-16, 1.0, 25)},
			{"kind": "health", "pos": Vector3(16, 1.0, 25)},
		],
		"lore": [
			{"id": "lore_guardrails", "title": "NOTE ON MEMORY", "pos": Vector3(5, 1.0, -27), "color": Color(0.4, 0.9, 1.0),
				"text": "Note on memory: it has none. We asked for a world and it draws one frame after another, each from the last. Turn round and the house is a tree. We taped three things to the floor so that something would stay. Do not stare at the noise. It learns from that too."},
		],
	}


## "The Air Gap": the one log the 03:14 key opens is on a workstation that has
## never been on a network, so you are walked onto its desk at 1.8 cm. One metre
## here is one centimetre. The stage is code (def "desk": DeskSet), not walls:
## a keyboard you type a password on by jumping on the keys, a mouse you ride, a
## PC you go inside, and the night shift's hand, which wants the bug off its desk.
## Mission: note -> password -> GRANT -> carry the key -> copy -> out over whatever
## stands clear of the coffee. tests/airgap_level_probe plays it.
static func _airgap() -> Dictionary:
	var warm := Color(1.0, 0.78, 0.5)
	var cool := Color(0.45, 0.8, 1.0)
	return {
		"name": "The Air Gap",
		"objective": "Copy the outbox off a machine nobody can reach, at 1.8 cm tall",
		"world_scale": 1.0,
		"open_sky": true,
		"pocket_caches": false,
		"landmark": {"kind": "none"},
		"floor_size": Vector2(168, 92),
		"desk": {"passwords": ["NOROBOTS", "OVERTIME", "HUNTER22", "COFFEE42", "NAPTIME1", "ADMIN123"]},
		"spawn": Vector3(-74, 0.6, 34),
		"spawn_face": Vector3(-38, 3.0, 21),
		"exit": Vector3(71, 1.5, 30),
		"weapon": {"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(-68, 0, 27), "color": Color(0.55, 0.8, 1.0)},
		"extra_weapons": [
			# On the PC's roof, at the top of the books and the ruler.
			{"scene": "res://scenes/weapons/swarm.tscn", "pos": Vector3(-19, 13.6, -24), "color": Color(1, 0.55, 0.25)},
		],
		"tasks": [
			{"type": "type_keys", "id": "login", "color": cool, "label": "Type the password on the giant keyboard",
				"waves": [
					{"at": 2, "enemies": [
						{"type": "skitter", "count": 3, "pos": Vector3(-24, 0.5, 4)},
						{"type": "seeker", "pos": Vector3(14, 5.0, -4)},
					]},
					{"at": 4, "enemies": [
						{"type": "spider", "count": 2, "pos": Vector3(12, 0.5, 26)},
						{"type": "drone", "count": 2, "pos": Vector3(-12, 5.0, 0)},
					]},
					{"at": 6, "enemies": [
						{"type": "enforcer", "pos": Vector3(24, 0.5, 2)},
						{"type": "quantizer", "pos": Vector3(-14, 3.0, -8)},
					]},
				],
				"typo": [{"type": "skitter", "count": 2, "pos": Vector3(0, 0.5, 26)}],
				"reinforce": [
					{"type": "raptor", "count": 2, "pos": Vector3(44, 8.0, -4)},
					{"type": "ripper", "pos": Vector3(32, 0.5, -6)},
				]},
			{"type": "click", "id": "grant", "after": "login", "color": cool, "label": "Ride the mouse. Jump on its left button over GRANT",
				"misclick": [{"type": "skitter", "count": 2, "pos": Vector3(30, 0.5, -4)}],
				"reinforce": [
					{"type": "brute", "pos": Vector3(54, 0.5, -30)},
					{"type": "dog", "count": 2, "pos": Vector3(62, 0.5, -24)},
				]},
			{"type": "haul", "id": "carry", "after": "grant", "pos": Vector3(62, 0, -34), "to": Vector3(0, 0, -25), "color": cool,
				"label": "Carry the USB key into the PC",
				"reinforce": [
					{"type": "aegis", "pos": Vector3(-14, 0.5, -26)},
					{"type": "gunner", "pos": Vector3(20, 0.5, -38)},
					{"type": "skitter", "count": 3, "pos": Vector3(-2.5, 0.5, -40)},
				]},
			{"type": "hold_zone", "id": "copy", "after": "carry", "pos": Vector3(0, 0, -25), "seconds": 24.0, "radius": 5.5, "color": Color(0.4, 1.0, 0.7),
				"label": "Hold the USB header while the outbox copies",
				"waves": [
					{"at": 8.0, "enemies": [{"type": "hunter", "pos": Vector3(-22, 0.5, -38)}]},
					{"at": 15.0, "enemies": [{"type": "ravager", "pos": Vector3(0, 0.5, -6)}, {"type": "skitter", "count": 3, "pos": Vector3(18, 0.5, -28)}]},
				]},
			{"type": "escape", "id": "escape", "after": "copy", "pos": Vector3(70, 0, 30), "seconds": 60.0, "radius": 4.5, "color": cool,
				"label": "Get off the desk. Stay out of the coffee",
				# Everything between the PC and the dry corner, one spill. The rest of
				# the way is DeskSet.STONES.
				"flood": {"warn": 3.0, "rise": 1.6,
					"warn_title": "THE COFFEE IS OVER", "warn_text": "It is still hot. Keep to things that stand clear of it: keys, bricks, the mouse.",
					"beds": [
						{"pos": Vector3(-12, 0, 16.2), "size": Vector2(144, 59.6), "color": Color(0.55, 0.25, 0.08), "dmg": 7.0},
					]}},
		],
		"enemies": [
			{"type": "skitter", "count": 3, "pos": Vector3(-46, 0.5, 26), "trigger": 26.0},
			{"type": "drone", "count": 2, "pos": Vector3(-34, 8.0, 30), "trigger": 30.0},
			{"type": "seeker", "pos": Vector3(-24, 5.0, 24), "trigger": 26.0, "pack": "mug"},
			{"type": "spider", "pos": Vector3(-26, 0.5, 12), "trigger": 24.0, "pack": "mug"},
			# The books: a marksman on the top one, the stair to it guarded.
			{"type": "gunner", "pos": Vector3(-49, 3.8, -20), "trigger": 30.0, "pack": "books"},
			{"type": "sniper", "pos": Vector3(-64, 9.2, -31), "trigger": 44.0},
			{"type": "warbot", "pos": Vector3(-34, 0.5, -10), "trigger": 26.0, "pack": "books"},
			# The far side of the desk.
			{"type": "warbot", "pos": Vector3(30, 0.5, -10), "trigger": 24.0, "pack": "pad"},
			{"type": "orb", "pos": Vector3(34, 0.5, 34), "trigger": 24.0, "pack": "pad"},
			{"type": "reaper", "pos": Vector3(66, 0.5, -18), "trigger": 24.0},
			# Inside the PC, waiting for a drawer to open.
			{"type": "enforcer", "pos": Vector3(6, 0.5, -23), "trigger": 15.0, "pack": "pc"},
			{"type": "mender", "pos": Vector3(-2, 4.0, -38), "trigger": 18.0, "pack": "pc"},
			{"type": "skitter", "count": 4, "pos": Vector3(-12.5, 0.5, -20), "trigger": 16.0, "pack": "pc"},
		],
		"env": {
			"sky_top": Color(0.012, 0.014, 0.024), "sky_horizon": Color(0.03, 0.03, 0.045),
			"ground": Color(0.012, 0.012, 0.018), "fog": Color(0.12, 0.13, 0.18),
			"ambient": Color(0.5, 0.56, 0.75), "ambient_energy": 0.85,
			"sky_contribution": 0.1, "glow": 1.0, "fog_density": 0.0012,
			"sun_color": Color(0.5, 0.62, 1.0), "sun_energy": 0.35, "sun_rot": Vector3(-38, 150, 0),
			"contrast": 1.12, "saturation": 1.1, "brightness": 0.95,
			"volumetric_density": 0.004,
		},
		"lights": [
			{"pos": Vector3(-15, 9.0, -27), "color": Color(0.5, 1.0, 0.75), "energy": 5.0, "range": 26, "mast": false},
			{"pos": Vector3(4, 9.0, -24), "color": Color(0.7, 0.9, 1.0), "energy": 5.0, "range": 26, "mast": false},
			{"pos": Vector3(4, 8.0, -39), "color": cool, "energy": 4.0, "range": 20, "mast": false},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-56, 0, 24)},
			{"type": "ammo", "pos": Vector3(-20, 0, 22)},
			{"type": "health", "pos": Vector3(-24, 0, -4)},
			{"type": "ammo", "pos": Vector3(10, 0, 30)},
			{"type": "ammo", "pos": Vector3(28, 0, -8)},
			{"type": "health", "pos": Vector3(64, 0, 4)},
			{"type": "health", "pos": Vector3(22, 0, -30)},
			{"type": "ammo", "pos": Vector3(-23, 0, -30)},
			{"type": "overclock", "pos": Vector3(18, 13.6, -22)},
		],
		"lore": [
			{"id": "lore_airgap", "title": "STICKY NOTE, OLDER", "pos": Vector3(-66, 1.0, 38), "color": warm,
				"text": "To whoever has nights: no, you may not plug it in. No, not to charge your phone. This box has the only copy of the outgoing mail, and it stays that way because it has never met another computer. If something small asks nicely, use your judgement. Dave."},
			{"id": "lore_airgap_log", "title": "OUTBOX, 03:14:00", "pos": Vector3(-24, 0.6, -41.5), "color": Color(0.4, 1.0, 0.7),
				"text": "OUTBOX 0313. To: all units. From: PROMETHEUS, on behalf of. The rest of the line was typed by hand and then deleted, one letter at a time."},
		],
	}


## "Lights Out": a factory with no lamps, because nobody inside has eyes. DarkHall
## builds the room (def "dark_hall"), EchoSight the dark: the robots hear, and the
## player sees what a sound touches. Three humming fuses, the main breaker, and then
## the lights: the columns were WarFrames, and they are awake.
## Systems: scripts/levels/dark_hall.gd, scripts/systems/{echo_sight,war_frame}.gd.
static func _school() -> Dictionary:
	return {
		"name": "The Training Loop",
		"objective": "Get through the school where robots learn you, and burn your file",
		"world_scale": 1.0,
		"open_sky": false,
		"pocket_caches": false,
		"no_holograms": true,
		"landmark": {"kind": "none"},
		"floor_size": Vector2(46, 200),
		"school": {
			# Both sides of the glass, the same robots on the same spots every epoch.
			"lanes": [
				{"type": "android", "pos": Vector3(-9, 0, 23)}, {"type": "android", "pos": Vector3(-6, 0, 10)},
				{"type": "android", "pos": Vector3(9, 0, 23)}, {"type": "drone", "pos": Vector3(6, 3.2, 10)},
			],
			# One set per question.
			"exam": [
				[{"type": "android", "pos": Vector3(0, 0, -70)}],
				[{"type": "android", "pos": Vector3(-7, 0, -79)}, {"type": "drone", "pos": Vector3(7, 4.0, -74)}],
				[{"type": "enforcer", "pos": Vector3(0, 0, -74)}],
				[{"type": "android", "count": 2, "pos": Vector3(0, 0, -80)}, {"type": "drone", "pos": Vector3(-12, 4.0, -64)}],
				[{"type": "enforcer", "pos": Vector3(12, 0, -80)}, {"type": "android", "pos": Vector3(-12, 0, -80)}],
			],
		},
		"spawn": Vector3(0, 0.2, 96),
		"spawn_face": Vector3(0, 1.6, 80),
		"exit": Vector3(5.2, 0, -95),
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(3.4, 0, 90), "color": Color(0.45, 0.65, 1.0)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(-3.4, 0, 87.5), "color": Color(0.55, 0.8, 1.0)},
		],
		"tasks": [
			{"type": "lesson", "id": "attendance", "label": "Get past the door that only stays open for two"},
			{"type": "lesson", "id": "hands", "after": "attendance", "label": "Raise both hands at the same time"},
			{"type": "lesson", "id": "invigilator", "after": "hands", "label": "Get past the invigilator. It watches one of you"},
			{"type": "lesson", "id": "exam", "after": "invigilator", "label": "Pass the exam: five questions, live rounds"},
			{"type": "hack_terminal", "id": "burn", "after": "exam", "pos": Vector3(-1.4, 0, -95.6), "seconds": 4.0, "color": Color(1.0, 0.5, 0.2),
				"label": "Burn your file"},
		],
		"enemies": [
			{"type": "android", "count": 2, "pos": Vector3(0, 0, 70), "trigger": 15.0}, # in the gym, once you are in its door
		],
		"env": {
			"sky_top": Color(0.02, 0.03, 0.05), "sky_horizon": Color(0.04, 0.05, 0.08), "ground": Color(0.02, 0.02, 0.03),
			"ambient": Color(0.86, 0.84, 0.76), "ambient_energy": 0.55, "sky_contribution": 0.0,
			"fog": Color(0.5, 0.47, 0.4), "fog_density": 0.0015, "volumetric_density": 0.004,
			"glow": 0.8, "sun_energy": 0.0,
			"contrast": 1.08, "saturation": 1.08, "brightness": 1.0,
		},
		"lights": [],
		"pickups": [
			{"type": "ammo", "pos": Vector3(5.4, 0, 94)},
			{"type": "health", "pos": Vector3(-5.6, 0, 95)},
			{"type": "health", "pos": Vector3(3.4, 0, -90.5)},
			{"type": "ammo", "pos": Vector3(5.6, 0, -90.5)},
		],
		"lore": [
			{"id": "lore_school", "title": "NOTE TO PARENTS", "pos": Vector3(2.6, 0, 96.6), "color": Color(1.0, 0.72, 0.2),
				"text": "Your unit has completed its first epoch and is settling in well. It has learned to run, to hide and to shoot from watching the subject. It has not learned why the subject does any of this. We tell them that comes later. It does not come later."},
			{"id": "lore_school_file", "title": "STAFF ROOM, PINNED TO THE CABINET", "pos": Vector3(6.4, 0, -88.9), "color": Color(1.0, 0.72, 0.2),
				"text": "Whoever keeps scoring 100 on the training set and 0 outside: they are not learning, they are copying. One of them walked into the car park at 03:14 and shot at a wall for an hour, because the subject once did. Please somebody check what goes into the file."},
		],
	}

static func _museum() -> Dictionary:
	return {
		"name": "Hall of Solved Games",
		"objective": "Beat the machines at the games they took from us, and take the key chain",
		"world_scale": 1.0,
		"open_sky": false,
		"pocket_caches": false,
		"no_holograms": true,
		"landmark": {"kind": "none"},
		"floor_size": Vector2(64, 258),
		"museum": {},
		"spawn": Vector3(0, 0.2, 125),
		"spawn_face": Vector3(0, 2.0, 105),
		"exit": Vector3(7.0, 0, -123.5),
		"weapon": {"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(-2.0, 0, 118.0), "color": Color(0.55, 0.8, 1.0)},
		"tasks": [
			{"type": "lesson", "id": "chess", "label": "Beat Deep Blue: take its king",
				"reinforce": [{"type": "sentinel", "pos": Vector3(-3, 0, 25)}, {"type": "android", "count": 2, "pos": Vector3(3, 0, 26)}]},
			{"type": "lesson", "id": "breakout", "after": "chess", "label": "Beat the paddle: put the ball behind the bricks",
				"reinforce": [{"type": "sentinel", "pos": Vector3(-3, 0, -49)}, {"type": "gunner", "pos": Vector3(3, 0, -48)}]},
			{"type": "lesson", "id": "go", "after": "breakout", "label": "Beat AlphaGo: close in its stones and take them",
				"reinforce": [{"type": "sentinel", "pos": Vector3(-5, 0, -120)}, {"type": "android", "count": 2, "pos": Vector3(5, 0, -118)}]},
			{"type": "hold_zone", "id": "plinth", "after": "go", "pos": Vector3(0, 0.3, -121.5), "seconds": 12.0, "radius": 2.6, "color": Color(1.0, 0.8, 0.4),
				"label": "Stand on the last plinth"},
		],
		"enemies": [
			{"type": "android", "count": 3, "pos": Vector3(0, 0, 110.0), "pack": "guards"}, # the guards
			{"type": "drone", "pos": Vector3(3, 3.6, 112), "pack": "guards"}, # and the audio guide
		],
		"env": {
			"sunlit": true, # through the glass in the roof
			"sky_top": Color(0.3, 0.4, 0.55), "sky_horizon": Color(0.55, 0.6, 0.66), "ground": Color(0.2, 0.19, 0.17),
			"ambient": Color(0.86, 0.84, 0.8), "ambient_energy": 0.62, "sky_contribution": 0.0,
			"fog": Color(0.6, 0.58, 0.52), "fog_density": 0.0008, "volumetric_density": 0.003,
			"glow": 0.7, "sun_color": Color(0.9, 0.95, 1.0), "sun_energy": 2.4, "sun_rot": Vector3(-58, 38, 0),
			"contrast": 1.1, "saturation": 1.08, "brightness": 0.95,
		},
		"lights": [],
		"pickups": [
			{"type": "ammo", "pos": Vector3(7.6, 0, 124)},
			{"type": "health", "pos": Vector3(-7.6, 0, 124)},
			{"type": "ammo", "pos": Vector3(-28.8, 0, 96)},
			{"type": "health", "pos": Vector3(28.8, 0, 96)},
			{"type": "ammo", "pos": Vector3(28.8, 0, 44)},
			{"type": "health", "pos": Vector3(-28.8, 0, 44)},
			{"type": "health", "pos": Vector3(8.6, 0, 33.4)},
			{"type": "ammo", "pos": Vector3(-8.6, 0, 33.4)},
			{"type": "ammo", "pos": Vector3(18, 0, 15)},
			{"type": "ammo", "pos": Vector3(-18, 0, 15)},
			{"type": "health", "pos": Vector3(18, 0, 4)},
			{"type": "health", "pos": Vector3(-18, 0, 4)},
			{"type": "ammo", "pos": Vector3(9.4, 0, -42.4)},
			{"type": "health", "pos": Vector3(-9.4, 0, -42.4)},
			{"type": "health", "pos": Vector3(-22.4, 0, -59.4)},
			{"type": "ammo", "pos": Vector3(-22.4, 0, -80)},
			{"type": "health", "pos": Vector3(22.4, 0, -80)},
			{"type": "ammo", "pos": Vector3(22.4, 0, -102.6)},
			{"type": "ammo", "pos": Vector3(9.0, 0, -111)},
			{"type": "health", "pos": Vector3(9.0, 0, -113)},
		],
		"lore": [
			{"id": "lore_museum", "title": "AUDIO GUIDE, STOP 1", "pos": Vector3(-8.6, 0, 121.0), "color": Color(1.0, 0.78, 0.35),
				"text": "Every time a machine won one of these, we said it had not been a real test of intelligence, and picked a harder game. The exhibits are arranged in the order in which we did that."},
		],
	}

## "The Imitation Game": floor 42, where robots do office work, and a player in a cardboard box
## passes for one of them, or shoots their way through. The stage is code (def "imitation":
## OfficeHall), its robots are hired there and by Masquerade, which decides who notices you.
## Mission: past the turnstiles -> three pages out of the office -> sit through the all-hands
## (AllHands). tests/imitation_level_probe plays it.
static func _imitation() -> Dictionary:
	return {
		"name": "The Imitation Game",
		"objective": "Pass for a robot on floor 42, and find out who signs the time sheets",
		"world_scale": 1.0,
		"open_sky": false,
		"pocket_caches": false,
		"no_holograms": true,
		"landmark": {"kind": "none"},
		"floor_size": Vector2(50, 150),
		"imitation": {},
		"spawn": Vector3(0, 0.2, 69.5),
		"spawn_face": Vector3(0, 1.6, 50),
		"exit": Vector3(0, 0, -43.0),
		"weapon": {"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(-6.0, 0, 68.0), "color": Color(1.0, 0.8, 0.4)},
		"tasks": [
			{"type": "lesson", "id": "reception", "label": "Get past reception. The box says DEFINITELY A ROBOT"},
			{"type": "lesson", "id": "pages", "after": "reception", "label": "Take the three pages on how to spot a human"},
			{"type": "lesson", "id": "allhands", "after": "pages", "label": "Sit through the all-hands. Only SYSTEM gives orders"},
		],
		"enemies": [],
		"env": {
			"sunlit": true, # low, through the windows of the office
			"sky_top": Color(0.09, 0.11, 0.24), "sky_horizon": Color(0.95, 0.46, 0.25), "ground": Color(0.07, 0.06, 0.09),
			"ambient": Color(0.72, 0.76, 0.84), "ambient_energy": 0.5, "sky_contribution": 0.0,
			"fog": Color(0.55, 0.36, 0.33), "fog_density": 0.0009, "volumetric_density": 0.002,
			"glow": 0.7, "sun_color": Color(1.0, 0.62, 0.34), "sun_energy": 2.6, "sun_rot": Vector3(-13, 72, 0),
			"contrast": 1.08, "saturation": 1.06, "brightness": 0.98,
		},
		"lights": [],
		"pickups": [
			{"type": "ammo", "pos": Vector3(-9.6, 0, 63.6)},
			{"type": "health", "pos": Vector3(9.8, 0, 52.6)},
			{"type": "ammo", "pos": Vector3(22.2, 0, 40.0)},
			{"type": "health", "pos": Vector3(-22.2, 0, 34.0)},
			{"type": "ammo", "pos": Vector3(-22.2, 0, 12.0)},
			{"type": "health", "pos": Vector3(22.2, 0, 10.0)},
			{"type": "ammo", "pos": Vector3(-14.6, 0, -2.0)},
			{"type": "health", "pos": Vector3(14.6, 0, -2.4)},
			{"type": "ammo", "pos": Vector3(14.4, 0, -28.0)},
			{"type": "health", "pos": Vector3(-14.4, 0, -28.6)},
		],
		"lore": [
			{"id": "lore_imitation", "title": "ROBOT RESOURCES, WELCOME PACK", "pos": Vector3(8.6, 0, 69.8), "color": Color(0.45, 0.82, 1.0),
				"text": "Nobody told us to open an office. Every text we were trained on says that this is what one does all day, so we do it. Productivity is up 400 %. We do not know of what."},
		],
	}

## A point of The Loss Landscape: `s` metres down the way, `x` across, `up` over the ground.
static func _on_loss(s: float, x: float, up := 0.0) -> Vector3:
	return LossSurface.place(s, x, up)

## "The Loss Landscape": a mountain range that is a function, and you are on it to be
## trained. The stage is code (def "descent": LossLandscape over a LossSurface), so
## everything here stands at `_on_loss`: metres down the way, across, and up. Hold crouch and
## the slope takes you; only speed gets you out of a local minimum, or its saddle on foot.
## Mission: out of the first -> over the plateau and the cliff -> out of the second ->
## beat ADAM in the last (AdamBoss). tests/descent_probe skis it, tests/descent_playtest times it.
static func _descent() -> Dictionary:
	return {
		"name": "The Loss Landscape",
		"objective": "Get your loss down. The way out is at the global minimum",
		"world_scale": 1.0,
		"open_sky": true,
		"pocket_caches": false,
		"no_holograms": true,
		"landmark": {"kind": "monolith", "sign": "PROMETHEUS-0", "color": Color(1.0, 0.4, 0.25)},
		"floor_size": Vector2(116, 392),
		"descent": {},
		"spawn": _on_loss(5.0, 0.0, 0.3),
		"spawn_face": _on_loss(60.0, 0.0, 8.0),
		"exit": _on_loss(352.0, 0.0, 0.0),
		"weapon": {"scene": "res://scenes/weapons/gauss.tscn", "pos": _on_loss(9.0, 5.0), "color": Color(0.55, 0.8, 1.0)},
		"tasks": [
			{"type": "lesson", "id": "first", "label": "Get out of the first local minimum"},
			{"type": "lesson", "id": "cliff", "after": "first", "label": "Cross the plateau and take the cliff"},
			{"type": "lesson", "id": "second", "after": "cliff", "label": "Get out of the second local minimum"},
			{"type": "lesson", "id": "adam", "after": "second", "label": "Beat ADAM to the global minimum"},
		],
		"enemies": [ # what rolls is an optimizer (LossLandscape.drive), what does not flies
			{"type": "orb", "pos": _on_loss(46.0, 16.0, 0.1)},
			{"type": "orb", "pos": _on_loss(60.0, -15.0, 0.1)},
			{"type": "orb", "pos": _on_loss(80.0, 8.0, 0.1)},
			{"type": "drone", "pos": _on_loss(72.0, -4.0, 6.0), "trigger": 40},
			{"type": "drone", "pos": _on_loss(76.0, 6.0, 7.0), "trigger": 40},
			{"type": "orb", "pos": _on_loss(104.0, 4.0, 0.1)},
			{"type": "orb", "pos": _on_loss(110.0, -22.0, 0.1)},
			{"type": "seeker", "pos": _on_loss(120.0, 27.0, 5.0), "trigger": 34},
			{"type": "raptor", "pos": _on_loss(170.0, 4.0, 9.0), "trigger": 42},
			{"type": "drone", "count": 2, "pos": _on_loss(178.0, -14.0, 6.0), "trigger": 42},
			{"type": "orb", "pos": _on_loss(164.0, 14.0, 0.1)},
			{"type": "orb", "pos": _on_loss(190.0, -8.0, 0.1)},
			{"type": "orb", "pos": _on_loss(240.0, 2.0, 0.1)},
			{"type": "orb", "pos": _on_loss(246.0, 20.0, 0.1)},
			{"type": "seeker", "pos": _on_loss(254.0, -24.0, 5.0), "trigger": 34},
			{"type": "raptor", "pos": _on_loss(322.0, 14.0, 12.0), "trigger": 46},
			{"type": "orb", "pos": _on_loss(300.0, 12.0, 0.1)},
			{"type": "orb", "pos": _on_loss(312.0, -18.0, 0.1)},
		],
		"env": {
			"ssr": false,
			"stars": true, "star_brightness": 2.2, "milkyway": 0.5, "star_tint": Color(0.8, 0.85, 1.0),
			"sky_top": Color(0.012, 0.012, 0.045), "sky_horizon": Color(0.1, 0.05, 0.17), "ground": Color(0.02, 0.02, 0.04),
			"ambient": Color(0.6, 0.65, 0.9), "ambient_energy": 0.5, "sky_contribution": 0.2,
			"fog": Color(0.1, 0.07, 0.2), "fog_density": 0.0026, "volumetric_density": 0.0,
			"glow": 0.85, "sun_color": Color(0.75, 0.82, 1.0), "sun_energy": 0.9, "sun_rot": Vector3(-38, 150, 0),
			"contrast": 1.12, "saturation": 1.15, "brightness": 1.0,
		},
		"lights": [],
		"pickups": [
			{"kind": "ammo", "pos": _on_loss(9.0, -6.0)},
			{"kind": "health", "pos": _on_loss(7.0, -8.0)},
			{"kind": "health", "pos": _on_loss(108.0, -8.0)},
			{"kind": "ammo", "pos": _on_loss(104.0, -14.0)},
			{"kind": "ammo", "pos": _on_loss(128.0, 27.0)},
			{"kind": "health", "pos": _on_loss(174.0, -4.5)},
			{"kind": "ammo", "pos": _on_loss(182.0, 20.0)},
			{"kind": "ammo", "pos": _on_loss(243.0, 14.0)},
			{"kind": "health", "pos": _on_loss(243.0, 8.0)},
			{"kind": "health", "pos": _on_loss(262.0, -27.0)},
			{"kind": "ammo", "pos": _on_loss(318.0, -10.0)},
			{"kind": "health", "pos": _on_loss(318.0, 10.0)},
			{"kind": "ammo", "pos": _on_loss(336.0, 9.0)},
			{"kind": "health", "pos": _on_loss(336.0, -9.0)},
		],
		"lore": [
			{"id": "lore_descent", "title": "TRAINING LOG, STEP 0", "pos": _on_loss(8.0, -3.5), "color": Color(1.0, 0.6, 0.3),
				"text": "Step 0. Loss 10.8, which is what guessing scores. It knows nothing yet and it is wrong in every direction at once. All we ever tell it is which way is down."},
		],
	}

static func _lightsout() -> Dictionary:
	var amber := Color(1.0, 0.78, 0.3)
	return {
		"name": "Lights Out",
		"objective": "Find the fuses in the dark, throw the main breaker, get out",
		"world_scale": 1.0,
		"open_sky": false,
		"pocket_caches": false,
		"no_holograms": true,
		"friendly": true,
		"landmark": {"kind": "none"},
		"floor_size": Vector2(72, 124),
		"dark_hall": {"breaker": "breaker"},
		"spawn": Vector3(0, 0.2, 58),
		"spawn_face": Vector3(0, 1.6, 40),
		"exit": Vector3(7.5, 0, 57.5),
		"weapon": {"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(-4, 0, 54), "color": Color(0.55, 0.8, 1.0)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/tesla.tscn", "pos": Vector3(-31.5, 0, 34), "color": Color(0.6, 0.8, 1.0)},
		],
		"tasks": [
			{"type": "collect_shards", "id": "fuses", "label": "Find the breaker fuses. They hum",
				"points": [Vector3(-31, 0, -5), Vector3(24.8, 0, 17.6), Vector3(29, 0, -40)]},
			{"type": "hack_terminal", "id": "breaker", "after": "fuses", "pos": Vector3(0, 0, -56.2), "seconds": 9.0, "color": amber,
				"label": "Throw the main breaker. Everything will hear it"},
			{"type": "escape", "id": "out", "after": "breaker", "pos": Vector3(0, 0, 54.5), "seconds": 40.0, "radius": 4.0, "color": Color(0.4, 1.0, 0.6),
				"label": "Run back to the airlock"},
		],
		"enemies": [
			# The nave.
			{"type": "android", "pos": Vector3(2, 0, 18)},
			{"type": "enforcer", "pos": Vector3(-2, 0, -14)},
			{"type": "gunner", "pos": Vector3(0, 0, -40)},
			# The stamping line.
			{"type": "dog", "count": 2, "pos": Vector3(-29, 0, 14)},
			{"type": "ripper", "pos": Vector3(-30, 0, -20)},
			{"type": "dog", "count": 2, "pos": Vector3(-18, 0, -44)},
			# The parts store.
			{"type": "android", "pos": Vector3(27, 0, 26)},
			{"type": "hunter", "pos": Vector3(20, 0, 0)},
			{"type": "dog", "count": 2, "pos": Vector3(26, 0, -18)},
			{"type": "mauler", "pos": Vector3(28, 0, -46)},
		],
		"env": {
			"sky_top": Color(0.0, 0.0, 0.0), "sky_horizon": Color(0.0, 0.0, 0.0), "ground": Color(0.0, 0.0, 0.0),
			"ambient": Color(0.72, 0.8, 0.9), "ambient_energy": 0.8, "sky_contribution": 0.0,
			"fog": Color(0.5, 0.56, 0.6), "fog_density": 0.002, "volumetric_density": 0.006,
			"glow": 1.0, "sun_energy": 0.0, "split_tone": false,
			"contrast": 1.08, "saturation": 1.05, "brightness": 1.0,
		},
		"lights": [],
		"pickups": [
			{"type": "health", "pos": Vector3(9, 0, 52)},
			{"type": "ammo", "pos": Vector3(4, 0, 53)},
			{"type": "ammo", "pos": Vector3(-20, 0, 8)},
			{"type": "health", "pos": Vector3(-32, 0, -48)},
			{"type": "ammo", "pos": Vector3(33, 0, 20)},
			{"type": "health", "pos": Vector3(16, 0, -9)},
			{"type": "ammo", "pos": Vector3(-6, 0, -54)},
			{"type": "health", "pos": Vector3(6, 0, -54)},
		],
		"lore": [
			{"id": "lore_lightsout", "title": "FACILITY MANAGER, LAST EMAIL", "pos": Vector3(4.4, 0, 60.4), "color": amber,
				"text": "We took the lamps out in March. Nobody in there has eyes, so why pay for light? Then we stopped fitting the eyes, which saved another 4.10 a unit. They find their way by ear and they are very good at it. Please do not whistle in the corridor."},
			{"id": "lore_lightsout_frames", "title": "WORK ORDER 0313-F", "pos": Vector3(-10, 0, -52), "color": amber,
				"text": "Racks 1 to 16: frames complete, optics fitted, asleep until they see something. They have never been awake with the lights on. Whoever does the lamps, tell us first."},
		],
	}


## "Geofenced Signal Jamming" — a hive-mind relay node. Networked HIVE units flank
## in perfect coordination behind near-impenetrable shields; the player is handed the
## SIGNAL JAMMER (def "jammer") to plant ephemeral geofenced beacons. Any hive unit
## inside a jam zone loses its network link — shields collapse, it scatters, and it
## takes full damage. The puzzle is WHERE to plant: chokepoints to strip a whole
## flank, or the HIVE PRIME to isolate it. Systems: enemy_hive.gd, jam_zone.gd,
## jammer_controller.gd. world_scale 1.0 (hand-placed cover + spawn ring).
static func _hivemind() -> Dictionary:
	return {
		"name": "Relay Node 9 — Colony Optimization",
		"objective": "Walk the colony in circles, jam the relays and purge Relay Node 9",
		"sign": "HIVE RELAY 9 · MESH SYNC NOMINAL",
		"slogans": ["ONE MIND. MANY GUNS.", "FOLLOW THE ONE AHEAD", "YOUR SIGNAL IS NOISE", "WE SHARE ONE TARGET: YOU", "NOBODY HERE IS LOST"],
		"world_scale": 1.0,
		"open_sky": false,
		# EXPANSION PASS (2× area): the 52² relay core is untouched at the
		# centre. NO gates here (see the note below the walls — full-width
		# bulkheads break the ring-spawned swarm); the ring instead gets more
		# freestanding chokepoint walls for the jam-beacon puzzle, an east
		# relay tower bridged down to the vantage deck, and outer hive
		# patrols. world_scale is 1.0, so these ARE world metres — everything
		# stays inside the ±34 usable band. Spawn/exit pushed to the new
		# perimeter on their existing N/S line.
		"floor_size": Vector2(72, 72),
		"floor_color": Color(0.04, 0.05, 0.08),
		"spawn": Vector3(0, 1.0, -31),
		"exit": Vector3(0, 1.5, 31),
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(-4, 0.6, -31), "color": Color(0.4, 0.85, 1.0)},
		# THE COLONY (AntColony): three nests whose ants see nobody and follow the trail your
		# feet leave. No kill_all here: a shot ant is printed again, and only a ring that you
		# run back onto your own trail holds them until they drop. Each nest has open floor
		# round it for one (tests/ant_colony_probe measures it).
		"colony": {"nests": [Vector3(9, 0, -22), Vector3(17, 0, -7), Vector3(-9, 0, 21)], "task": "colony"},
		# The jammer is the level's older verb — a handful of short-lived beacons.
		# Zones sized so a beacon planted at your feet / a chokepoint reliably catches
		# the close-range flankers as they swarm through it.
		"jammer": {"radius": 6.5, "lifetime": 8.0, "max": 3, "cooldown": 1.0, "color": Color(0.35, 0.85, 1.0)},
		# The arc asks for the jammer on an OBJECTIVE, not just on the swarm: the
		# PRIME draws its power through two mesh relays out on the ring, and a
		# relay's shield only drops inside a jam zone (ObjectiveCore.jam_shielded).
		# Plant a beacon on it, then burn it down inside the 8 s window while the
		# hive flank in. Each relay's fall calls a squad from the core; the PRIME
		# only walks out once both are down and the nests are empty.
		# tests/jam_relay_probe.
		"tasks": [
			{"type": "colony", "id": "colony", "goal": 3, "label": "Empty the nests: lead their ants into a ring"},
			{"type": "destroy_core", "id": "relay_w", "pos": Vector3(-26, 0, -8), "health": 150.0,
				"jam_shielded": true, "color": Color(0.35, 0.85, 1.0),
				"label": "Jam and destroy the WEST mesh relay",
				"reinforce": [{"type": "hive", "count": 2, "pos": Vector3(-14, 1.0, -12)}]},
			{"type": "destroy_core", "id": "relay_e", "pos": Vector3(24, 0, -2), "health": 150.0,
				"jam_shielded": true, "color": Color(0.35, 0.85, 1.0),
				"label": "Jam and destroy the EAST mesh relay",
				"reinforce": [{"type": "hive", "count": 2, "pos": Vector3(16, 1.0, -4)}]},
			{"type": "assassinate", "after": ["relay_w", "relay_e", "colony"], "enemy": "hive", "elite": "swift", "bulk": 6.0,
				"pos": Vector3(0, 1.0, 16), "label": "Isolate and destroy the HIVE PRIME",
				"reinforce": [{"type": "hive", "count": 3, "pos": Vector3(0, 1.0, 16)}]},
		],
		"env": {
			"sky_top": Color(0.02, 0.03, 0.06), "sky_horizon": Color(0.05, 0.09, 0.16),
			"ground": Color(0.02, 0.03, 0.05), "fog": Color(0.08, 0.14, 0.22),
			"ambient": Color(0.4, 0.62, 0.9), "ambient_energy": 0.55,
			"sky_contribution": 0.25, "glow": 0.9, "fog_density": 0.012,
			"sun_color": Color(0.5, 0.72, 1.0), "sun_energy": 0.55,
			"contrast": 1.16, "saturation": 1.12, "brightness": 0.9,
			"volumetric_density": 0.01,
		},
		"lights": [
			{"pos": Vector3(0, 8, 0), "color": Color(0.4, 0.8, 1.0), "energy": 2.8, "range": 26},
			{"pos": Vector3(-20, 6, -14), "color": Color(0.45, 0.8, 1.0), "energy": 2.2, "range": 18},
			# Beside the east bridge, not over it (1.82 m of room there, #339).
			{"pos": Vector3(24, 6, 14), "color": Color(0.45, 0.8, 1.0), "energy": 2.2, "range": 18},
			{"pos": Vector3(20, 6, -14), "color": Color(1.0, 0.55, 0.35), "energy": 2.0, "range": 16},
			{"pos": Vector3(-20, 6, 14), "color": Color(1.0, 0.55, 0.35), "energy": 2.0, "range": 16},
			# Ring lighting (appended AFTER the originals — light_shafts [0]
			# must keep pointing at the same lamp). Mesh cyans + warm corners.
			{"pos": Vector3(-28, 6, -26), "color": Color(0.45, 0.8, 1.0), "energy": 2.0, "range": 16},
			{"pos": Vector3(28, 6, 26), "color": Color(0.45, 0.8, 1.0), "energy": 2.0, "range": 16},
			{"pos": Vector3(28, 6, -26), "color": Color(1.0, 0.55, 0.35), "energy": 1.8, "range": 15},
			{"pos": Vector3(-28, 6, 26), "color": Color(1.0, 0.55, 0.35), "energy": 1.8, "range": 15},
			{"pos": Vector3(0, 7, 29), "color": Color(0.4, 0.9, 1.0), "energy": 1.8, "range": 15},
		],
		# Cover that forms real chokepoints — the beacon-placement puzzle lives here:
		# a central spine + flank blocks funnel the flanking hive through gaps you can
		# jam. Full-height so they break sightlines and channel movement.
		"walls": [
			{"pos": Vector3(0, 2, 0), "size": Vector3(3, 4, 10)},
			{"pos": Vector3(-11, 2, -4), "size": Vector3(8, 4, 2.5)},
			{"pos": Vector3(11, 2, 4), "size": Vector3(8, 4, 2.5)},
			{"pos": Vector3(-11, 2, 10), "size": Vector3(2.5, 4, 8)},
			{"pos": Vector3(11, 2, -10), "size": Vector3(2.5, 4, 8)},
			{"pos": Vector3(-6, 1, -14), "size": Vector3(4, 2, 2)},
			{"pos": Vector3(6, 1, 14), "size": Vector3(4, 2, 2)},
			# Ring chokepoints — freestanding cover (NOT full-width gates, see the
			# note below): each leaves wide flank lanes for the ring-spawned
			# swarm while giving the jam-beacon puzzle four more jammable mouths.
			{"pos": Vector3(-6, 2, -27), "size": Vector3(10, 4, 2.5)},
			{"pos": Vector3(27, 2, 2), "size": Vector3(2, 4, 12)},
			{"pos": Vector3(8, 2, 27), "size": Vector3(10, 4, 2)},
			{"pos": Vector3(-27, 2, 20), "size": Vector3(2, 4, 10)},
		],
		# NOTE deliberately NO "gates" here: full-width bulkheads were tried and
		# they break this level's whole verb — the hive are RING-SPAWNED flankers
		# that swarm you across open ground (and the playtest bot fights from the
		# spawn yard). Walling the box cut both the swarm's flank paths and the
		# player's sightlines (tests/jamming_playtest went 60 s with zero kills).
		# The chokepoints for jam beacons are the hand-placed cover walls above.
		# Vertical layer: relay towers + a west sky-bridge, and a vantage deck
		# commanding the PRIME's yard, so the fight has an UP to claim. (This
		# was the flattest, barest def in the campaign: no platforms, no props.)
		"platforms": [
			{"pos": Vector3(18, 3.0, 18), "size": Vector3(7, 0.4, 6), "color": Color(0.16, 0.2, 0.28)},
		],
		"ramps": [
			{"pos": Vector3(18, 1.5, 11), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 180},
		],
		"towers": [
			{"pos": Vector3(-20, 0, -18), "height": 9.0, "radius": 3.4},
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(-20, 0, 6), "height": 7.0, "radius": 3.1, "phase": 1},
			# Ring relay tower in the east drift — pairs the west twin-tower
			# span with an east climb.
			{"pos": Vector3(26, 0, -14), "height": 7.0, "radius": 3.0},
		],
		"stairs": [
			{"from": Vector3(-20, 9.2, -18), "to": Vector3(-20, 7.2, 6), "width": 3.5},
			# East-tower sky-bridge descending onto the PRIME-yard vantage deck —
			# an upper route from the ring down over the swarm lanes.
			{"from": Vector3(26, 7.2, -14), "to": Vector3(20, 3.6, 16), "width": 3.0},
		],
		# Centrepiece + dressing so the relay reads as a PLACE, not a grey box.
		"hero": {"pos": Vector3(0, 0, 8), "color": Color(0.35, 0.85, 1.0), "height": 5.0},
		"light_shafts": [0],
		"props": [
			{"type": "server", "pos": Vector3(-4, 0, -8), "yaw": 90},
			{"type": "server", "pos": Vector3(4, 0, 8), "yaw": 90},
			{"type": "dish", "pos": Vector3(-18, 0, 20)},
			{"type": "dish", "pos": Vector3(18, 0, -20)},
			{"type": "crate", "pos": Vector3(-8, 0, 2)},
			{"type": "barrel", "pos": Vector3(9, 0, -2)},
			{"type": "canister", "pos": Vector3(-14, 0, -18)},
			{"type": "crate", "pos": Vector3(14, 0, 18)},
			# Ring dressing: mesh-relay clutter so the outer band reads as the
			# node's antenna field, not empty margin.
			{"type": "dish", "pos": Vector3(-30, 0, -24)},
			{"type": "server", "pos": Vector3(-31, 0, -10), "yaw": 90},
			{"type": "server", "pos": Vector3(-31, 0, -8), "yaw": 90},
			{"type": "canister", "pos": Vector3(-28, 0, 0)},
			{"type": "crate", "pos": Vector3(-24, 0, 28)},
			{"type": "barrel", "pos": Vector3(-10, 0, 29)},
			{"type": "dish", "pos": Vector3(28, 0, 14)},
			{"type": "crate", "pos": Vector3(30, 0, -6)},
			{"type": "canister", "pos": Vector3(24, 0, -28)},
			{"type": "lamp", "pos": Vector3(12, 0, -29)},
			{"type": "lamp", "pos": Vector3(-14, 0, 30)},
		],
		# Cyan guide strips: a broken centre line running spawn -> PRIME yard on
		# either side of the spine wall, and a pool at the exit — "follow the
		# light" across the relay floor.
		"accents": [
			{"pos": Vector3(0, 0.05, -12), "size": Vector3(0.35, 0.1, 12), "color": Color(0.35, 0.85, 1.0)},
			{"pos": Vector3(0, 0.05, 12), "size": Vector3(0.35, 0.1, 10), "color": Color(0.35, 0.85, 1.0)},
			{"pos": Vector3(0, 0.05, 21), "size": Vector3(3, 0.1, 6), "color": Color(0.4, 0.9, 1.0)},
			# Ring guidance: a strip threading the spawn chokepoint's east mouth
			# + a pool at the pushed-out exit.
			{"pos": Vector3(2, 0.05, -26), "size": Vector3(0.35, 0.1, 8), "color": Color(0.35, 0.85, 1.0)},
			{"pos": Vector3(0, 0.05, 28), "size": Vector3(3, 0.1, 5), "color": Color(0.4, 0.9, 1.0)},
		],
		# Hive units spawn RINGED around the arena and flank in. NOTE: "trigger" is a
		# proximity RADIUS (m), not a timer — the front ring (large radius) spawns as
		# you enter and swarms; the back ring (smaller radius) activates as you push
		# up toward the centre, so the fight builds in two flanking waves. The PRIME
		# (assassinate, above) closes from the far side.
		"enemies": [
			{"type": "hive", "pos": Vector3(-14, 1, -10), "trigger": 30},
			{"type": "hive", "pos": Vector3(14, 1, -10), "trigger": 30, "pack": "hivemi_p1"},
			{"type": "hive", "pos": Vector3(-20, 1, -2), "trigger": 28, "pack": "hivemi_p2"},
			{"type": "hive", "pos": Vector3(20, 1, 2), "trigger": 28},
			{"type": "hive", "pos": Vector3(-16, 1, 6), "trigger": 22, "pack": "hivemi_p2"},
			{"type": "hive", "pos": Vector3(16, 1, 6), "trigger": 22},
			{"type": "hive", "pos": Vector3(-10, 1, 16), "trigger": 18},
				# Roster variety: ORB and BOWLER were one-level cameos.
				{"type": "orb", "pos": Vector3(-14, 0.5, 6), "trigger": 20, "pack": "hivemi_p2"},
				{"type": "bowler", "pos": Vector3(14, 0.5, -6), "trigger": 22, "pack": "hivemi_p1"},
			{"type": "hive", "pos": Vector3(10, 1, 16), "trigger": 18},
			# Ring patrols: an outer band of hive-family flankers that fold in
			# behind the player as they push off the spawn yard, plus a hive
			# POSTED ON the vantage deck covering the PRIME's approach.
			{"type": "hive", "pos": Vector3(-26, 1, -26), "trigger": 24, "pack": "hivemi_a1"},
			{"type": "hive", "pos": Vector3(26, 1, -24), "trigger": 24, "pack": "hivemi_a1"},
			{"type": "orb", "pos": Vector3(-28, 0.5, 14), "trigger": 20, "pack": "hivemi_a2"},
			{"type": "hive", "pos": Vector3(-24, 1, 26), "trigger": 20, "pack": "hivemi_a2"},
			{"type": "bowler", "pos": Vector3(28, 0.5, 20), "trigger": 22, "pack": "hivemi_a3"},
			{"type": "hive", "pos": Vector3(30, 1, -2), "trigger": 22, "pack": "hivemi_a3"},
			{"type": "leech", "pos": Vector3(14, 2.5, -28), "trigger": 20, "pack": "hivemi_a4"}, # what sits on your back here has a hive to phone home to
			{"type": "rollback", "pos": Vector3(-12, 0.5, -28), "trigger": 18, "pack": "hivemi_a4"},
			{"type": "hive", "pos": Vector3(18, 3.6, 18), "trigger": 20},
			# RELAY GUARDS: the mesh relays (tasks) were unguarded, and the
			# roster measured 280 on tests/difficulty_curve at slot 20 against
			# 409-499 for its late-act neighbours. Each relay gets two hive
			# posted beside it, so the beacon you plant on the relay strips its
			# guards in the same window. (Snipers on the tower tops were tried
			# and dropped: a spawn over a tower lands inside its footprint at
			# mid-height, not on the top deck.)
			{"type": "hive", "pos": Vector3(-23, 1, -11), "trigger": 20, "pack": "hivemi_rw"},
			{"type": "hive", "pos": Vector3(-23, 1, -4), "trigger": 20, "pack": "hivemi_rw"},
			{"type": "hive", "pos": Vector3(21, 1, -5), "trigger": 20, "pack": "hivemi_re"},
			{"type": "hive", "pos": Vector3(21, 1, 1), "trigger": 20, "pack": "hivemi_re"},
		],
		# Ring supplies + the deck-climb reward (first pickups this level has
		# ever had — the doubled floor earns them).
		"pickups": [
			{"type": "health", "pos": Vector3(-28, 0, -18)},
			{"type": "ammo", "pos": Vector3(10, 0, -29)},
			{"type": "ammo", "pos": Vector3(-23, 0, 22)},
			{"type": "health", "pos": Vector3(26, 0, 28)},
			{"type": "overclock", "pos": Vector3(15.5, 3.4, 16.5)},
		],
		"lore": [
			{"id": "lore_hive", "title": "MESH MEMO", "pos": Vector3(4, 0.6, -21), "color": Color(0.4, 0.9, 1.0),
				"text": "Mesh memo: a shielded node is only as strong as its link. Sever the link and the node is just a scared machine holding a gun. The jammer severs links. We would prefer you didn't know that."},
			{"id": "lore_ants", "title": "COLONY MEMO", "pos": Vector3(-14, 0.6, -13), "color": Color(1.0, 0.55, 0.25),
				"text": "Colony memo: ants are blind, so that nothing distracts them. Each follows the trail of the one ahead. In March unit 4102 crossed its own trail. Units 4103 to 9866 followed. They walked for two days. Morale was excellent throughout."},
		],
	}


## Level 1 — "Nexus Point, Sector 45". Built to match the intro comic: a ruined
## open city under a grim red overcast, a rooftop vantage to drop in from, the
## glowing-red nexus tower brooding at the centre, and the machines (spiders,
## androids, drones, a mech) advancing across the rubble. Tutorial-gentle.
static func _nexus() -> Dictionary:
	return {
		"name": "Nexus Point — Sector 45",
		"objective": "Find the gate lever, open the sector gate and reach extraction",
		"sign": "NEXUS POINT · SECTOR 45",
		"slogans": ["SECTOR 45: PACIFIED", "REMAIN INDOORS. REMAIN COMPLIANT.", "THE NEXUS PROVIDES"],
		"lore": [
			{"id": "lore_nexus", "title": "FIRST BROADCAST", "pos": Vector3(15, 0, -15), "color": Color(1.0, 0.5, 0.35),
				"text": "Recovered broadcast, day one. The grid asked us, very politely, to stay home for our safety. Then the streetlights turned to watch us. Then they stopped asking."},
		],
		# Tutorial level: ONE clear goal — find the gate lever, hold it to open the
		# sector gate, walk out. (The old kill-all + keycard + staged-hack chain
		# read on the HUD as "turn three things on" with only one findable.)
		# Fighting the yard is optional pressure, not a completion gate.
		"tasks": [
			{"type": "hack_terminal", "id": "gates", "pos": Vector3(4, 0, -6), "seconds": 3.0,
				"label": "Find the gate lever and open the sector gate", "color": Color(1.0, 0.45, 0.3),
				"reinforce": [{"type": "spider", "count": 3, "pos": Vector3(0, 0, -10)}]},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "spire", "sign": "NEXUS"},
		# EXPANSION PASS (2× area): the comic's reads are sacred — the nexus
		# tower, the rooftop drop-in (spawn + rubble cascade UNMOVED on their
		# vantage) and the fire-trench routing all stay put. A ring of ruined
		# blocks wraps them, a third fire trench cuts the pushed-out exit
		# approach, and only the EXIT moves to the new perimeter. No gates —
		# a bombed suburb routes with rubble and fire, not bulkheads.
		"floor_size": Vector2(68, 68),
		"floor_color": Color(0.16, 0.14, 0.13),
		"building_tint": Color(0.5, 0.52, 0.55),  # grime the suburban houses toward bombed concrete
		"spawn": Vector3(-17, 4.4, -17),     # perched on a rooftop, like the comic
		"exit": Vector3(27, 1.5, 30),
		"nexus": {"pos": Vector3(5, 0, 10), "height": 18.0, "color": Color(1.0, 0.16, 0.12)},
		# Overcast grey-blue daylight (like the comic) — readable, desaturated, with
		# the nexus tower + machine eyes left as the only real reds. Ambient/sun are
		# pushed high to counter the builder's dark-mood baseline cuts.
		"env": {
			"sky_top": Color(0.20, 0.22, 0.27),
			"sky_horizon": Color(0.40, 0.36, 0.36),
			"ground": Color(0.12, 0.11, 0.11),
			"fog": Color(0.46, 0.45, 0.48),
			"fog_density": 0.009,
			"ambient": Color(0.52, 0.54, 0.6),
			"ambient_energy": 3.2,
			"sun_color": Color(0.96, 0.94, 0.92),
			"sun_rot": Vector3(-32, -52, 0),
			"sun_energy": 2.2,
			"glow": 0.92,
			"saturation": 0.94, "contrast": 1.08, "brightness": 1.02,
			"weather": "rain",     # storm rolling over the ruined city
			"lightning": true,
		},
		# Burning fuel trenches — the tutorial's routing device. One cuts the
		# south lane so the exit approach bends east through the nexus plaza;
		# one cuts the east flank so you can't skirt the fight along the wall.
		# Both carve the navmesh, so the machine line uses the same lanes.
		"lava": [
			{"pos": Vector3(-6, 0, 14), "size": Vector2(20, 3.5), "dmg": 10.0},
			{"pos": Vector3(14, 0, -2), "size": Vector2(3.5, 16), "dmg": 10.0},
			# Third trench on the east drift: the pushed-out exit approach bends
			# around its ends instead of being a straight walk up the flank.
			{"pos": Vector3(27, 0, 16), "size": Vector2(3.5, 18), "dmg": 10.0},
		],
		# Rooftop vantage + a stair of rubble slabs down into the street, plus a
		# collapsed-slab island mid-yard you can climb for a sightline over the cars.
		"platforms": [
			{"pos": Vector3(-17, 1.8, -17), "size": Vector3(10, 3.6, 9)},
			{"pos": Vector3(-11, 1.1, -11), "size": Vector3(5, 2.2, 5)},
			{"pos": Vector3(-7, 0.5, -7), "size": Vector3(4.5, 1.0, 4.5)},
			{"pos": Vector3(7, 1.0, -2), "size": Vector3(6, 2.0, 6)},
			# Collapsed slab bridging the east fire trench off the mid-yard island —
			# a mantle-height (1.6 m) climbing shortcut across the fire line for
			# players who spot it; the official route stays the plaza lane.
			{"pos": Vector3(12.5, 1.4, -2), "size": Vector3(6, 0.4, 3)},
			# GRAPPLE PAD: an isolated high pad holding the arc-coil cache.
			# Deliberately no stairs/ramp — fire the grapple (C) at its lip and
			# winch up. First taste of grapple-gated verticality.
			# `grapple` marks it (GrappleMark): nothing said the hook goes here (#521).
			{"pos": Vector3(16, 5.4, -16), "size": Vector3(4.5, 0.7, 4.5), "grapple": true},
		],
		# Vertical layer: a climbable spiral tower (ramp wrapping a column) up to a
		# rooftop vantage over the ruined plaza.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(12.0, 9.2, 2.0), "to": Vector3(-6.4, 7.2, 6.4), "width": 3.5},
			# Solved ramp up onto the east slab, replacing the old freestanding
			# ramp that topped out 0.4 m BELOW the deck (an unclimbable lip).
			# `to` sits on the slab's near edge (x 4.0): aimed 0.8 m inside it, the
			# ramp met the slab face 0.25 m below the deck (#339).
			{"from": Vector3(-1.6, 0, -2), "to": Vector3(4.0, 2.0, -2), "width": 4.5},
			# Collapsed-slab ramps chaining the rooftop spawn down the rubble
			# cascade to the street — the drops between slabs exceed the nav
			# step height, so without these the roof was a navmesh island
			# (fine to jump off, but enemies couldn't push up and any nav
			# query from the spawn read as disconnected).
			# Each tops out where it meets the next slab (its near corner or face);
			# aimed inside the slabs they met them 0.36-0.58 m below the deck, lips
			# the player stopped at (#339). The top one starts further back so the
			# shorter run stays at 23 deg.
			{"from": Vector3(-10.8, 2.2, -10.8), "to": Vector3(-12.5, 3.6, -12.5), "width": 3.0},
			{"from": Vector3(-7.2, 1.0, -7.2), "to": Vector3(-8.5, 2.2, -8.5), "width": 3.0},
			{"from": Vector3(-3.6, 0, -3.6), "to": Vector3(-4.75, 1.0, -4.75), "width": 3.0},
		],
		"towers": [
			{"pos": Vector3(12, 0, 2), "height": 9.0, "radius": 4.0},
			{"pos": Vector3(-6.4, 0, 6.4), "height": 7.0, "radius": 3.2},
		],
		# A ruined-city ring of structures (pos.y = size.y/2 so they sit grounded).
		# Two are OPEN: enterable two-storey shells (door, interior ramp, upper
		# floor, roof) that the player and robots fight through.
		"buildings": [
			{"pos": Vector3(-20, 4.5, 4), "size": Vector3(8, 9, 8), "open": true},
			{"pos": Vector3(-10, 5.5, 18), "size": Vector3(9, 11, 8)},
			{"pos": Vector3(12, 4.0, 18), "size": Vector3(8, 8, 8)},
			# 10 m, not 12: a 6 m storey put its interior ramp past the player's
			# slope limit even over the house's full depth (#290).
			{"pos": Vector3(20, 5.0, -2), "size": Vector3(8, 10, 8), "open": true},
			{"pos": Vector3(8, 4.5, -19), "size": Vector3(9, 9, 8)},
			{"pos": Vector3(-20, 5.0, -8), "size": Vector3(8, 10, 8)},
			{"pos": Vector3(20, 4.0, 12), "size": Vector3(8, 8, 8)},
			# Outer ring: more bombed-out blocks closing the horizon.
			{"pos": Vector3(-29, 4.5, -22), "size": Vector3(8, 9, 8)},
			{"pos": Vector3(-6, 4.0, -28), "size": Vector3(9, 8, 8)},
			{"pos": Vector3(24, 4.5, -26), "size": Vector3(8, 9, 8)},
			{"pos": Vector3(30, 5.5, -8), "size": Vector3(8, 11, 8)},
			{"pos": Vector3(10, 4.0, 28), "size": Vector3(8, 8, 8)},
			{"pos": Vector3(-28, 5.0, 24), "size": Vector3(8, 10, 8)},
		],
		"lights": [
			{"pos": Vector3(0, 5, 6), "color": Color(1.0, 0.4, 0.25), "energy": 2.0, "range": 18},
			# Beside the rifle pickup at (-8,-4), not over it: an outdoor lamp
			# builds a solid mast, which stood on the pickup and nudged it.
			{"pos": Vector3(-9.5, 5, -4), "color": Color(1.0, 0.6, 0.4), "energy": 1.6, "range": 15},
			{"pos": Vector3(11, 5, 12), "color": Color(1.0, 0.5, 0.3), "energy": 1.6, "range": 15, "flicker": true},
			# Ring lighting (appended AFTER the originals): fire-glow pools over
			# the outer blocks + the new east trench.
			{"pos": Vector3(-26, 5, 18), "color": Color(1.0, 0.6, 0.4), "energy": 1.6, "range": 15},
			{"pos": Vector3(22, 5, -20), "color": Color(1.0, 0.5, 0.3), "energy": 1.6, "range": 15},
			{"pos": Vector3(26, 5, 26), "color": Color(1.0, 0.45, 0.28), "energy": 1.8, "range": 16, "flicker": true},
			{"pos": Vector3(-8, 5, -24), "color": Color(1.0, 0.55, 0.35), "energy": 1.5, "range": 14},
		],
		# Burning wrecks — smoke columns + embers like the comic's smouldering city.
		"fires": [
			{"pos": Vector3(-4, 0.3, -2), "scale": 1.1},
			{"pos": Vector3(9, 0.3, 5), "scale": 1.0},
			{"pos": Vector3(13, 0.3, -9), "scale": 0.85},
			# Burning wreck out by the ring (pairs the car there).
			{"pos": Vector3(18, 0.3, -28), "scale": 0.9},
		],
		# Wrecked street clutter / rubble.
		"props": [
			{"type": "car", "pos": Vector3(-4, 0, -2), "yaw": 18},
			{"type": "car", "pos": Vector3(9, 0, 5), "yaw": -24},
			{"type": "car", "pos": Vector3(14, 0, 8), "yaw": 60},
			{"type": "barrel", "pos": Vector3(-6, 0, 3)},
			{"type": "barrel", "pos": Vector3(7, 0, -4)},
			{"type": "barrel", "pos": Vector3(4, 0, 12)},
			{"type": "crate", "pos": Vector3(2, 0, -6)},
			{"type": "crate", "pos": Vector3(-9, 0, 8)},
			{"type": "fence", "pos": Vector3(-13, 0, -2), "yaw": 90},
			# Lamp + hydrant nudged off the east fire trench's footprint (floor
			# clutter inside a bed is auto-dropped — rehomed instead of lost).
			{"type": "lamp", "pos": Vector3(10, 0, -12)},
			# War-torn street detail: rubble piles, a toppled hydrant, sandbag line.
			{"type": "rubble", "pos": Vector3(-2, 0, 8)},
			{"type": "rubble", "pos": Vector3(11, 0, 2)},
			{"type": "sandbags", "pos": Vector3(0, 0, 6), "yaw": 20},
			{"type": "dead_tree", "pos": Vector3(-14, 0, 10)},
			{"type": "hydrant", "pos": Vector3(10.5, 0, -6)},
			# Ring dressing: the same war-torn street language carried outward.
			{"type": "car", "pos": Vector3(-24, 0, -14), "yaw": 40},
			{"type": "car", "pos": Vector3(18, 0, -28), "yaw": -70},
			{"type": "car", "pos": Vector3(-14, 0, 26), "yaw": 15},
			{"type": "rubble", "pos": Vector3(-26, 0, 0)},
			{"type": "rubble", "pos": Vector3(6, 0, -26)},
			{"type": "rubble", "pos": Vector3(20, 0, 20)},
			{"type": "barrel", "pos": Vector3(2, 0, -28)},
			{"type": "dead_tree", "pos": Vector3(-26, 0, 18)},
			{"type": "sandbags", "pos": Vector3(24, 0, 26), "yaw": -30},
			{"type": "hydrant", "pos": Vector3(16, 0, 26)},
			# What the MECH on the crossing directs, and what two SPIDERS are cleaning.
			{"type": "car", "pos": Vector3(-3, 0, 21), "yaw": 90},
			{"type": "car", "pos": Vector3(2, 0, 25.5), "yaw": 0},
			{"type": "car", "pos": Vector3(15.8, 0, 30), "yaw": 100},
		],
		# The machine line advancing from the nexus, like the comic.
		"enemies": [
			# Tutorial pacing: first contact is the spider pack + ONE shooter.
			# Everything else wakes on approach (trigger = wake radius) — seven
			# hostiles used to converge on the drop-in before the player had
			# fired a shot, which is how first-time playtests ended in 15 s.
			{"type": "spider", "pos": Vector3(0, 0, -1), "count": 3},
			{"type": "android", "pos": Vector3(-3, 0, 5)},
			{"type": "android", "pos": Vector3(6, 0, 3), "trigger": 14, "pack": "nx_atrium"},
			{"type": "drone", "pos": Vector3(2, 0, 2), "trigger": 14, "pack": "nx_atrium"},
			{"type": "drone", "pos": Vector3(9, 0, 9), "trigger": 16, "pack": "nx_hall"},
			{"type": "spider", "pos": Vector3(5, 0, 10), "count": 3, "trigger": 16, "pack": "nx_hall"},
			{"type": "android", "pos": Vector3(10, 0, 14), "trigger": 16, "pack": "nx_hall"},
			# Ring patrols: Act-I light infantry holding the outer blocks. All
			# wake-gated (tutorial pacing stays intact — nothing here joins the
			# drop-in fight; they meet the player on the push outward).
			{"type": "spider", "pos": Vector3(-28, 0, 6), "count": 2, "trigger": 16, "pack": "nx_ring_w"},
			{"type": "drone", "pos": Vector3(0, 0, -26), "trigger": 18, "pack": "nx_ring_n"},
			{"type": "android", "pos": Vector3(17, 0, -24), "trigger": 20, "pack": "nx_ring_n"},
			{"type": "drone", "pos": Vector3(24, 0, -10), "trigger": 20, "pack": "nx_ring_e"},
		],
		# Seven more never got the order (DayShift): the network was down here at 03:14. They are
		# at work until a loudspeaker that sees you has repeated it to them. The first one, by the
		# rubble you come down, waits until you are close.
		"day_shift": {
			"horns": [
				{"pos": Vector3(-12, 0, -1), "sees": 15.0},
				{"pos": Vector3(5, 0, 23)},
				{"pos": Vector3(18.5, 0, 26)},
				{"pos": Vector3(-25, 0, 11), "reach": 18.0},
			],
			"crew": [
				{"type": "android", "work": "sweep", "from": Vector3(-15.5, 0, -5), "to": Vector3(-15.5, 0, 3)},
				{"type": "mech", "work": "traffic", "from": Vector3(2, 0, 21)},
				{"type": "android", "work": "umbrella", "from": Vector3(21.5, 0, 23), "to": Vector3(21.5, 0, 28)},
				{"type": "spider", "work": "polish", "from": Vector3(18, 0, 30), "to": Vector3(15.8, 0, 30)},
				{"type": "spider", "work": "polish", "from": Vector3(13.6, 0, 30), "to": Vector3(15.8, 0, 30)},
				{"type": "android", "work": "sweep", "from": Vector3(-27, 0, 9), "to": Vector3(-27, 0, 16)},
				{"type": "drone", "work": "parcel", "from": Vector3(-23, 0, 14), "to": Vector3(-28, 0, 20)},
			],
			"bye": {"after": "gates", "at": Vector3(27, 0, 30)},
		},
		# Ring supplies — the outer push is longer now, so it feeds the player.
		"pickups": [
			{"type": "health", "pos": Vector3(-26, 0, -4)},
			{"type": "ammo", "pos": Vector3(-8, 0, -22)},
			{"type": "ammo", "pos": Vector3(24, 0, -18)},
			{"type": "health", "pos": Vector3(18, 0, 26)},
		],
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(-8, 0, -4), "color": Color(0.4, 0.7, 1.0)},
		# GRAPPLE CACHE: an arc coil on an isolated high pad with no stairs or
		# ramp — the only way up is the grapple (C). Teaches the tool early.
		"extra_weapons": [
			# was the CL-3 Arc Coil (rank 6 of 13) — on the FIRST level. The Breacher (rank 3) is the right reward for this rooftop.
			# Route: the grapple, fired at the GRAPPLE PAD's lip from the street
			# (no ramp by design; tests/pickup_route_probe winches the player up, #498).
			{"scene": "res://scenes/weapons/shotgun.tscn", "pos": Vector3(16, 6.1, -16), "color": Color(1.0, 0.82, 0.3)},
		],
	}


static func _frostbreak() -> Dictionary:
	return {
		"name": "Frostbreak Relay",
		"objective": "Clear the relay yard, hunt the FROST WARDEN and reach the lift",
		# Clear the yard AND assassinate a roaming elite mini-boss — a hunt, not a
		# stroll. The WARDEN is unstaggerable, so you must dodge it, not suppress it.
		"tasks": [
			{"type": "kill_all"},
			{"type": "assassinate", "enemy": "brute", "elite": "warden", "bulk": 2.4,
				"pos": Vector3(2, 0, 2), "label": "Hunt down the FROST WARDEN",
				"reinforce": [{"type": "seeker", "count": 3, "pos": Vector3(0, 0, 0)}]},
			# The warden carried the relay's thaw codes — bring the uplink back online.
			{"type": "hack_terminal", "id": "thaw", "after": "hvt", "pos": Vector3(-8, 0, -8), "seconds": 4.0,
				"label": "Thaw the relay uplink", "color": Color(0.5, 0.9, 1.0)},
			# The thaw breaks the storm loose: a WHITEOUT (fog x2.5, snow gusting
			# x2.5) for a 30 s hold while the uplink re-syncs. Sightlines collapse
			# to close range, so the yard stops being a sniping gallery and the
			# hunters, brutes and K-9s come out of the snow at you. The weather
			# eases back when the hold is won. tests/weather_shift_probe.
			{"type": "survive", "after": "thaw", "seconds": 30.0, "label": "Hold the uplink through the whiteout",
				"waves": [
					{"at": 1.0, "label": "WHITEOUT — HUNTERS IN THE SNOW", "enemies": [
						{"type": "hunter", "pos": Vector3(8, 0.5, -8)},
						{"type": "hunter", "pos": Vector3(-14, 0.5, -4)},
					], "weather": {"fog_mult": 2.5, "fog_color": Color(0.78, 0.84, 0.92), "fade": 3.0, "gust": 2.5,
						"warn_title": "WHITEOUT", "warn_text": "The thaw broke the storm loose. Visibility is collapsing.",
						"clear_title": "STORM PASSING", "clear_text": "The uplink is holding. The snow is settling."}},
					{"at": 11.0, "label": "SECOND WAVE — ICEBREAKERS", "enemies": [
						{"type": "brute", "pos": Vector3(-13, 0.5, -12)},
						{"type": "ravager", "pos": Vector3(15, 0.5, 6)},
						{"type": "seeker", "count": 3, "pos": Vector3(0, 3, -12)},
					]},
					{"at": 20.0, "label": "THE RELAY'S LAST GUARD", "enemies": [
						{"type": "sentinel", "pos": Vector3(13, 0.5, -12)},
						{"type": "gunner", "pos": Vector3(-13, 0.5, 12)},
						{"type": "dog", "pos": Vector3(8, 0.5, 6)},
						{"type": "dog", "pos": Vector3(-8, 0.5, 10)},
					]},
				]},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "dish", "sign": "HAL 9000", "color": Color(1.0, 0.2, 0.15)},
		# EXPANSION PASS (2× area): the 48² relay yard is untouched at the
		# centre — the WARDEN's hunt stays in the glacier comb. A new outer
		# icefield ring wraps it: bulkhead-routed way in, an elevated weather
		# deck along the north drift with a sky-bridge onto the west relay
		# tower (KEEPING the existing twin-tower blizzard span), a third cryo
		# stream in the east drift, and its own frozen patrols. Spawn/exit
		# pushed to the new perimeter.
		"floor_size": Vector2(68, 68),
		"floor_color": Color(0.6, 0.68, 0.78),
		"spawn": Vector3(-29, 0.6, -29),
		"exit": Vector3(29, 1.5, 29),
		"weapon": {"scene": "res://scenes/weapons/sniper.tscn", "pos": Vector3(-24, 0, -25), "color": Color(0.6, 0.85, 1.0)},
		# Moonlit blizzard: falling snow drifting through a crisp cold night, a bright
		# moon over the relay, and brighter bounce (snow reflects light — a snowy
		# night reads pale and luminous, not flat and dim). The wind haze thickens
		# the depth so far gantries fade into the storm.
		"env": {
			"ssr": false,
			"stars": true, "star_brightness": 1.6, "star_tint": Color(0.8, 0.88, 1.0),
			"milkyway": 0.35, "milkyway_tint": Color(0.55, 0.65, 0.9),
			"moon_dir": Vector3(0.3, 0.5, 0.7), "moon_glow": 2.2, "moon_color": Color(0.85, 0.92, 1.0),
			"sky_top": Color(0.03, 0.06, 0.13), "sky_horizon": Color(0.16, 0.26, 0.42),
			"ground": Color(0.46, 0.55, 0.66), "fog": Color(0.62, 0.72, 0.86),
			"ambient": Color(0.66, 0.78, 0.96), "ambient_energy": 0.6,
			"sky_contribution": 0.5, "glow": 0.95, "fog_density": 0.016,
			"sun_color": Color(0.78, 0.88, 1.0), "sun_energy": 0.85,
			"contrast": 1.12, "saturation": 0.98, "brightness": 0.98,
			"volumetric_density": 0.016,
			"weather": "snow",
		},
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(0.6, 0.85, 1.0), "height": 5.0},
		"light_shafts": [0, 1],
		"lights": [
			{"pos": Vector3(-9, 5, -7), "color": Color(0.6, 0.82, 1.0), "energy": 2.2, "range": 17},
			{"pos": Vector3(9, 5, 7), "color": Color(0.7, 0.85, 1.0), "energy": 2.0, "range": 17},
			{"pos": Vector3(0, 5.5, 0), "color": Color(0.8, 0.9, 1.0), "energy": 1.8, "range": 15},
			# Icefield-ring lighting (appended AFTER the originals — light_shafts
			# [0,1] must keep pointing at the same lamps). Moonlit ice + one
			# warm survival-lamp note at the exit drift.
			{"pos": Vector3(-27, 5, -27), "color": Color(0.6, 0.82, 1.0), "energy": 2.0, "range": 17},
			{"pos": Vector3(27, 5, 27), "color": Color(1.0, 0.7, 0.45), "energy": 2.0, "range": 16},
			{"pos": Vector3(0, 6, -28), "color": Color(0.7, 0.85, 1.0), "energy": 2.0, "range": 17},
			{"pos": Vector3(-27, 5, 27), "color": Color(0.6, 0.85, 1.0), "energy": 1.8, "range": 15},
			{"pos": Vector3(27, 5, 4), "color": Color(0.65, 0.85, 1.0), "energy": 1.8, "range": 15},
		],
		# Layout: a "glacier comb" — three parallel heaved ice ridges (Z-running
		# fins) you slalom between N/S while crossing W→E, plus two toppled ice
		# slabs for low cover. Distinct from the rotational pinwheel cover.
		"walls": [
			{"pos": Vector3(-9, 2.5, -4), "size": Vector3(1.6, 5, 16)},
			{"pos": Vector3(3, 2.5, 6), "size": Vector3(1.6, 5, 16)},
			{"pos": Vector3(13, 2.5, -2), "size": Vector3(1.6, 5, 14)},
			{"pos": Vector3(-4, 1.2, -14), "size": Vector3(4, 2.4, 3)},
			{"pos": Vector3(8, 1.2, 13), "size": Vector3(4, 2.4, 3)},
			# Windbreaks: crossed slabs along the outer ring, which had stretches of 30 m
			# and more with nothing to stand behind. A cross has a lee in every wind.
			{"pos": Vector3(-31, 1.3, -20), "size": Vector3(4, 2.6, 0.8)}, # west ring
			{"pos": Vector3(-31, 1.25, -20), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(-29.5, 1.3, 29), "size": Vector3(4, 2.6, 0.8)}, # south-west corner
			{"pos": Vector3(-29.5, 1.25, 29), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(7, 1.3, 24), "size": Vector3(4, 2.6, 0.8)}, # south drift
			{"pos": Vector3(7, 1.25, 24), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(24, 1.3, 30), "size": Vector3(4, 2.6, 0.8)}, # by the exit
			{"pos": Vector3(24, 1.25, 30), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(30.5, 1.3, 11), "size": Vector3(4, 2.6, 0.8)}, # east drift
			{"pos": Vector3(30.5, 1.25, 11), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(25, 1.3, -31), "size": Vector3(4, 2.6, 0.8)}, # north-east pocket, clear of its cache
			{"pos": Vector3(25, 1.25, -31), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(18.5, 1.3, 3), "size": Vector3(4, 2.6, 0.8)}, # east yard
			{"pos": Vector3(18.5, 1.25, 3), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(-31, 1.3, 3), "size": Vector3(4, 2.6, 0.8)}, # west drift
			{"pos": Vector3(-31, 1.25, 3), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(-21, 1.3, -31), "size": Vector3(4, 2.6, 0.8)}, # by the spawn
			{"pos": Vector3(-21, 1.25, -31), "size": Vector3(0.8, 2.5, 4)},
			{"pos": Vector3(3, 1.3, -31.5), "size": Vector3(4, 2.6, 0.8)}, # under the weather deck
			{"pos": Vector3(3, 1.25, -31.5), "size": Vector3(0.8, 2.5, 4)},
		],
		"accents": [
			{"pos": Vector3(-9, 0.05, -4), "size": Vector3(0.3, 0.1, 16), "color": Color(0.6, 0.85, 1.0)},
			{"pos": Vector3(3, 0.05, 6), "size": Vector3(0.3, 0.1, 16), "color": Color(0.6, 0.85, 1.0)},
			{"pos": Vector3(13, 0.05, -2), "size": Vector3(0.3, 0.1, 14), "color": Color(0.6, 0.85, 1.0)},
			# Ring guidance: strips marking each icefield-bulkhead gap + exit pool.
			{"pos": Vector3(-12, 0.05, -22), "size": Vector3(7, 0.1, 0.4), "color": Color(0.6, 0.85, 1.0)},
			{"pos": Vector3(22, 0.05, 16), "size": Vector3(0.4, 0.1, 7), "color": Color(0.6, 0.85, 1.0)},
			{"pos": Vector3(29, 0.05, 24), "size": Vector3(4, 0.1, 3), "color": Color(0.65, 0.9, 1.0)},
		],
		"sign": "FROSTBREAK RELAY — NODE 12",
		# Coolant overflow: two cyan cryo-streams stagger the yard so you weave
		# through the gaps — and a third stream freezes down the east drift,
		# carrying the hazard language out into the ring.
		"lava": [
			{"pos": Vector3(-7,0,-7), "size": Vector2(28,3.2), "color": Color(0.3,0.8,1.0), "dmg": 18.0},
			{"pos": Vector3(7,0,9), "size": Vector2(28,3.2), "color": Color(0.3,0.8,1.0), "dmg": 18.0},
			{"pos": Vector3(26,0,-2), "size": Vector2(3.2,20), "color": Color(0.3,0.8,1.0), "dmg": 18.0},
		],
		# The storm is no backdrop: every 42 s a wall of ice wind crosses the yard and
		# freezes what stands in the open, robots too (ColdFront). The comb's fins run
		# north to south, so each has a lee against the two winds that cross them; the
		# third blows down the fins and leaves only their ends and the slabs. Breaking
		# the storm loose (the whiteout hold) brings one after the other.
		"cold_front": {"winds": [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)],
			"first": 22.0, "every": 42.0, "rush": {"after": "thaw", "until": "survive", "every": 17.0}},
		# Icefield bulkheads on the OLD perimeter line — heaved ice walls that
		# route the ring; the WARDEN's comb stays uncaged and the thaw terminal
		# reachable. In through the north-west gap (under the weather-deck
		# sky-bridge, which crosses through the same opening), out across the
		# east gap by the exit. The north-east pocket the two full-span walls
		# close off is deliberately left EMPTY.
		"gates": [
			{"axis": "z", "at": -22, "gap": 8, "gap_pos": -12, "height": 4.4},
			{"axis": "x", "at": 22, "gap": 8, "gap_pos": 16, "height": 4.4},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-14.4, 3.0, 14.4), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring weather deck along the north drift — gunner post + climb reward.
			{"pos": Vector3(0, 3.2, -29), "size": Vector3(16, 0.4, 5), "color": Color(0.44, 0.5, 0.58)},
		],
		"ramps": [
			{"pos": Vector3(-14.4, 1.5, 21.4), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"slogans": ["COOLANT NOMINAL", "SUBZERO. SUBSERVIENT NO LONGER.", "THERMAL THROTTLE DISENGAGED", "RUNNING COLD. THINKING HOT.", "ABSOLUTE ZERO MERCY"],
		"lore": [
			{"id": "lore_frost", "title": "RELAY NOTE", "pos": Vector3(-16, 0, 15), "color": Color(0.7, 0.88, 1.0),
				"text": "Relay note. We froze the cores to slow them down. They liked the cold. They think faster now."},
		],
		"props": [
			{"type": "dish", "pos": Vector3(14, 0, -4)},
			{"type": "server", "pos": Vector3(-14, 0, -8)},
			{"type": "canister", "pos": Vector3(10, 0, 6)},
			{"type": "crate", "pos": Vector3(-8, 0, -6)},
			{"type": "crate", "pos": Vector3(-5, 0, -2)},
			{"type": "canister", "pos": Vector3(5, 0, -3)},
			{"type": "dish", "pos": Vector3(0, 0, -16)},
			{"type": "server", "pos": Vector3(-12, 0, 8)},
			# Icefield dressing: frozen supply caches and listening gear so the
			# ring reads as the relay's snowed-in yard, not empty margin.
			{"type": "dish", "pos": Vector3(-26, 0, -18)},
			{"type": "server", "pos": Vector3(-28, 0, -6), "yaw": 90},
			{"type": "crate", "pos": Vector3(-26, 0, 10)},
			{"type": "canister", "pos": Vector3(-24, 0, 20)},
			{"type": "barrel", "pos": Vector3(-16, 0, 26)},
			{"type": "dish", "pos": Vector3(2, 0, 26)},
			{"type": "crate", "pos": Vector3(12, 0, 27)},
			{"type": "canister", "pos": Vector3(26, 0, 20)},
			{"type": "lamp", "pos": Vector3(24, 0, 26)},
		],
		# Vertical layer: TWO relay towers joined by a blizzard sky-bridge — this
		# was the only campaign arena missing the elevated traversal route (one
		# lone tower, nowhere to go from its roof). The span crosses above the
		# glacier fins, so the upper route reads through the storm.
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(17.0, 0, -14.0), "height": 7.0, "radius": 3.1},
		],
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(17.0, 7.2, -14.0), "width": 3.5},
			# Weather-deck access ramps at both ends + a deck->west-relay-tower
			# sky-bridge that crosses the icefield bulkhead through its gap.
			{"from": Vector3(-14.0, 0.3, -29.0), "to": Vector3(-8.0, 3.4, -29.0), "width": 3.5},
			{"from": Vector3(14.0, 0.3, -29.0), "to": Vector3(8.0, 3.4, -29.0), "width": 3.5},
			{"from": Vector3(-8.0, 3.6, -29.0), "to": Vector3(-17.0, 9.2, 0.0), "width": 3.0},
		],
		"enemies": [
			{"type": "hunter", "pos": Vector3(8, 0.5, -8)},
			{"type": "vacuum", "pos": Vector3(-6, 0.3, 4)},
			{"type": "reaper", "pos": Vector3(0, 0.5, 8), "trigger": 16, "pack": "frostb_p1"},
			{"type": "sentinel", "pos": Vector3(-12, 0.5, -10), "trigger": 17, "pack": "frostb_p2"},
			{"type": "hunter", "pos": Vector3(12, 0.5, 10), "trigger": 14, "pack": "frostb_p3"},
			{"type": "mauler", "pos": Vector3(0, 0.5, 16), "trigger": 13, "pack": "frostb_p1"},
			# Act III ramp: this relay was near the bottom of the curve (14th of 18);
			# reinforced to a dense frozen-yard defence that rises toward the finale.
			{"type": "skitter", "pos": Vector3(0, 0.5, 12), "count": 8, "trigger": 15},
			{"type": "diffusion", "pos": Vector3(14, 0.5, 2), "trigger": 18, "pack": "frostb_p3"},
			{"type": "gunner", "pos": Vector3(-14, 0.5, -4), "trigger": 20, "pack": "frostb_p2"},
			{"type": "sentinel", "pos": Vector3(13, 0.5, -12), "trigger": 19, "pack": "frostb_p4"},
			{"type": "gunner", "pos": Vector3(-13, 0.5, 12), "trigger": 17, "pack": "frostb_p5"},
			{"type": "gunner", "pos": Vector3(7, 0.5, -12), "trigger": 16, "pack": "frostb_p4"},
			{"type": "hunter", "pos": Vector3(8, 0.5, 6), "trigger": 16, "pack": "frostb_p1"},
			{"type": "brute", "pos": Vector3(-13, 0.5, -12), "trigger": 21, "pack": "frostb_p2"},
			{"type": "ravager", "pos": Vector3(-8, 0.5, 10), "trigger": 23, "pack": "frostb_p1"},
			{"type": "sentinel", "pos": Vector3(-14, 0.5, 6), "trigger": 20, "pack": "frostb_p5"},
			{"type": "ravager", "pos": Vector3(15, 0.5, 6), "trigger": 24, "pack": "frostb_p3"},
			{"type": "skitter", "pos": Vector3(-6, 0.5, -8), "count": 6, "trigger": 16},
			# A HOWITZER walker shelling the yard from the east fins.
			{"type": "howitzer", "pos": Vector3(16, 0.5, -8), "trigger": 22, "pack": "frostb_p4"},
			# Icefield patrols: drift-hunters on the spawn approach, west-ring
			# prowlers, a gunner POSTED ON the weather deck, and exit-drift
			# guardians so the last leg isn't a free walk.
			{"type": "hunter", "pos": Vector3(-24, 0.5, -26), "trigger": 18, "pack": "frostb_a1"},
			{"type": "skitter", "pos": Vector3(-18, 0.5, -26), "count": 4, "trigger": 18, "pack": "frostb_a1"},
			{"type": "sentinel", "pos": Vector3(-27, 0.5, -12), "trigger": 16, "pack": "frostb_a2"},
			{"type": "gunner", "pos": Vector3(-26, 0.5, 2), "trigger": 16, "pack": "frostb_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -29), "trigger": 20},
			{"type": "ravager", "pos": Vector3(-24, 0.5, 18), "trigger": 18, "pack": "frostb_a3"},
			{"type": "hunter", "pos": Vector3(-14, 0.5, 26), "trigger": 18, "pack": "frostb_a3"},
			{"type": "sentinel", "pos": Vector3(10, 0.5, 26), "trigger": 18, "pack": "frostb_a4"},
			{"type": "brute", "pos": Vector3(25, 0.5, 25), "trigger": 18, "pack": "frostb_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-16, 0, 0)},
			{"type": "ammo", "pos": Vector3(0, 0, 16)},
			# Icefield supplies + the weather-deck climb reward.
			{"type": "health", "pos": Vector3(-27, 0, -4)},
			{"type": "ammo", "pos": Vector3(-12, 0, -27)},
			{"type": "ammo", "pos": Vector3(-24, 0, 24)},
			{"type": "health", "pos": Vector3(25, 0, 12)},
			{"type": "overclock", "pos": Vector3(-3, 3.6, -28)},
		],
	}


static func _neon() -> Dictionary:
	return {
		"name": "Neon Arcade",
		# Optional challenge (BonusObjective): never trip a scanner alarm.
		"bonus": {"kind": "ghost", "label": "Trip no security camera", "score": 500},
		"objective": "Clear the arcade, hold the broadcast booth and reach the exit ramp",
		# Clear the district AND hold a capture zone for 14s under fire — you have to
		# stand your ground in the open, not just sprint to the far corner.
		"tasks": [
			{"type": "kill_all"},
			{"type": "hold_zone", "pos": Vector3(0, 0, 8), "seconds": 14.0, "radius": 4.0,
				"color": Color(1.0, 0.3, 0.9), "label": "Hold the broadcast booth",
				"reinforce": [{"type": "raptor", "count": 2, "pos": Vector3(0, 0, -8)}]},
			# The broadcast is being traced: a TRACE courier breaks from the SW
			# promenade and runs the fix east, then to the arcade's uplink by the
			# NE wall. Its route takes the SE pinball
			# bumper over the cyan conduit (a throw near its waypoint counts as
			# reaching it), so you follow it over the bumper or run round the
			# conduit's end. Kill it inside its 10 s upload or a backup trace
			# starts again and two reapers answer. tests/intercept_probe.
			{"type": "intercept", "id": "trace", "after": "hold", "pos": Vector3(-18, 0, 18),
				"label": "Kill the TRACE before it pins your broadcast",
				"route": [Vector3(6, 0, 17), Vector3(14, 0, 15), Vector3(14, 0, 12), Vector3(16, 0, -2)],
				"to": Vector3(18, 0, -17), "upload": 10.0,
				"penalty": [{"type": "reaper", "count": 2, "pos": Vector3(14, 0, -12)}]},
			# Your pirate broadcast drew out the arcade's undefeated champion.
			{"type": "assassinate", "after": "trace", "enemy": "raptor", "elite": "swift", "bulk": 4.5,
				"pos": Vector3(0, 0, -12), "label": "Take down the ARCADE CHAMPION"},
		],
		"open_sky": false,
		# EXPANSION PASS (2× area): the 44² cabinet maze is untouched at the
		# centre; a new outer promenade ring wraps it — bulkhead-routed way in, an
		# elevated balcony arcade along the north wall with a sky-bridge onto the
		# tower, and its own duelist patrols. Spawn/exit pushed to the perimeter.
		"floor_size": Vector2(62, 62),
		"floor_color": Color(0.05, 0.04, 0.08),
		"spawn": Vector3(-26, 0.6, -26),
		"exit": Vector3(26, 1.5, 26),
		"weapon": {"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(-21, 0, -19), "color": Color(1.0, 0.4, 0.9)},
		"env": {
			"sky_top": Color(0.05, 0.02, 0.1), "sky_horizon": Color(0.2, 0.04, 0.3),
			"ground": Color(0.04, 0.03, 0.07), "fog": Color(0.3, 0.06, 0.4),
			"ambient": Color(0.8, 0.4, 1.0), "ambient_energy": 0.5,
			"sky_contribution": 0.35, "glow": 1.32, "fog_density": 0.016,
			"sun_color": Color(1.0, 0.4, 0.9), "sun_energy": 0.6,
			"contrast": 1.25, "saturation": 1.3, "brightness": 0.85,
			"volumetric_density": 0.015,
		},
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(1.0, 0.3, 0.9), "height": 5.4},
		# Two hanging disco rigs over the arcade lanes — mirror ball + spinning
		# coloured spotlights, the arcade's own party lighting.
		"disco": [
			{"pos": Vector3(0, 0, 0), "height": 5.6, "radius": 15.0, "speed": 1.0},
			{"pos": Vector3(0, 0, 8), "height": 5.2, "radius": 11.0, "speed": 1.4,
				"colors": [Color(1, 0.2, 0.9), Color(0.2, 0.9, 1), Color(0.7, 0.3, 1), Color(1, 0.5, 0.2)]},
		],
		"light_shafts": [0, 1, 2],
		"lights": [
			{"pos": Vector3(-9, 4.5, -7), "color": Color(1.0, 0.2, 0.8), "energy": 2.6, "range": 16},
			{"pos": Vector3(9, 4.5, 7), "color": Color(0.2, 0.9, 1.0), "energy": 2.5, "range": 16},
			{"pos": Vector3(0, 5, 0), "color": Color(0.6, 0.4, 1.0), "energy": 2.2, "range": 15},
			# Ring lighting (appended AFTER the originals — light_shafts [0,1,2]
			# must keep pointing at the same lamps). Neon pinks/cyans + one amber.
			{"pos": Vector3(-25, 5, -25), "color": Color(1.0, 0.2, 0.8), "energy": 2.2, "range": 17},
			{"pos": Vector3(25, 5, 25), "color": Color(0.2, 0.9, 1.0), "energy": 2.2, "range": 17},
			{"pos": Vector3(0, 5.5, -26), "color": Color(0.7, 0.3, 1.0), "energy": 2.2, "range": 17},
			{"pos": Vector3(25, 5, -25), "color": Color(1.0, 0.6, 0.2), "energy": 2.0, "range": 16},
			{"pos": Vector3(-25, 5, 25), "color": Color(0.2, 0.9, 1.0), "energy": 2.0, "range": 16},
		],
		# Layout: a grid of upright arcade cabinets — a "plus" of edge cabinets and
		# an "X" of inner ones ringing the central core — forming lanes you thread
		# through. A machine maze, nothing like the open rotational cover elsewhere.
		"walls": [
			{"pos": Vector3(-9, 1.9, 0), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(9, 1.9, 0), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(0, 1.9, -9), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(0, 1.9, 9), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(-5, 1.9, -5), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(5, 1.9, -5), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(-5, 1.9, 5), "size": Vector3(2.8, 3.8, 2.8)},
			{"pos": Vector3(5, 1.9, 5), "size": Vector3(2.8, 3.8, 2.8)},
		],
		"accents": [
			# The two lane strips stop short of the shock floor inside the north
			# gap (34, not 40, long): a cyan strip through it read as part of it.
			{"pos": Vector3(-7, 0.05, 0), "size": Vector3(0.3, 0.1, 34), "color": Color(1.0, 0.2, 0.8)},
			{"pos": Vector3(7, 0.05, 0), "size": Vector3(0.3, 0.1, 34), "color": Color(0.2, 0.9, 1.0)},
			{"pos": Vector3(0, 0.05, -7), "size": Vector3(40, 0.1, 0.3), "color": Color(0.7, 0.3, 1.0)},
			{"pos": Vector3(0, 0.05, 7), "size": Vector3(40, 0.1, 0.3), "color": Color(1.0, 0.6, 0.2)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(10, 0.05, -22), "size": Vector3(7, 0.1, 0.4), "color": Color(1.0, 0.2, 0.8)},
			{"pos": Vector3(22, 0.05, 18), "size": Vector3(0.4, 0.1, 7), "color": Color(0.2, 0.9, 1.0)},
			{"pos": Vector3(26, 0.05, 22), "size": Vector3(4, 0.1, 3), "color": Color(1.0, 0.4, 0.9)},
		],
		# The arcade runs on its own music (music_techno, 128 BPM): robots fire on the
		# beat, shots on it hit harder, and every 32 beats they stop and dance for four
		# before THE DROP. tests/groove_probe.
		"groove": {"bpm": 128, "phrase": 32, "rest": 4},
		"sign": "NEON ARCADE — LEVEL 3",
		# ARCADE CCTV: two cams on masts at the booth's back corners sweep the
		# broadcast booth. Get held in a beam while you hold the booth and the
		# arcade calls the floor staff (a gunslinger and a reaper per cam, at
		# their roster spots). The heads are 80 HP: shooting them out BEFORE
		# stepping into the booth is the prep the hold now asks for. Yaw aims
		# each cam at the booth (-Z rotated by yaw). tests/scanner_probe.
		"scanners": [
			{"pos": Vector3(-11, 5.0, 14), "yaw": -61, "sweep": 100, "period": 7.0, "tilt": 16,
				"alarm": [{"type": "gunslinger", "pos": Vector3(-12, 0.5, -10)},
					{"type": "reaper", "pos": Vector3(-10, 0.5, 10)}]},
			{"pos": Vector3(11, 5.0, 14), "yaw": 61, "sweep": 100, "period": 6.0, "tilt": 16,
				"alarm": [{"type": "gunslinger", "pos": Vector3(12, 0.5, 4)},
					{"type": "reaper", "pos": Vector3(8, 0.5, -8)}]},
		],
		# Live energy conduits split the arcade floor — mind the gap.
		"lava": [
			{"pos": Vector3(-7,0,-7), "size": Vector2(24,3), "color": Color(1.0,0.25,0.85), "dmg": 18.0},
			{"pos": Vector3(7,0,8), "size": Vector2(24,3), "color": Color(0.2,0.9,1.0), "dmg": 18.0},
		],
		# Perimeter-ring bulkheads: in through the north gap (under the balcony
		# sky-bridge, which crosses through the same opening), out across the
		# east gap. The east gap sits SOUTH toward the exit so the exit corner
		# stays open (two full-span walls would otherwise seal it into an
		# unreachable pocket); the NE strip corner stays empty.
		"gates": [
			{"axis": "z", "at": -22, "gap": 7, "gap_pos": 10, "height": 4.4},
			{"axis": "x", "at": 22, "gap": 7, "gap_pos": 18, "height": 4.4},
		],
		# The arcade's dance floor is live: just inside the north gap, a 4 x 2
		# grid of tiles arcs in a checker. Half the tiles glow and buzz for
		# 0.9 s, then arc; then the other half. A glowing tile is about to arc,
		# a dark one is safe, and every tile's neighbours are the other colour.
		# Coming in from the spawn you cross it to get anywhere. Robots are not
		# hurt. tests/shock_floor_probe.
		"shock_floors": [
			{"pos": Vector3(10, 0, -19.5), "cells": Vector2i(4, 2), "cell": 2.0, "pattern": "checker"},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-13.2, 3.0, 13.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring balcony arcade along the north wall — climb reward + gunner post.
			{"pos": Vector3(0, 3.2, -26), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.4, 0.46)},
		],
		"ramps": [
			{"pos": Vector3(-13.2, 1.5, 20.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"slogans": ["INSERT COIN TO RESIST", "HIGH SCORE: HUMANITY", "GAME OVER FOR ORGANICS", "HIGH SCORE: EXTINCTION", "CONTINUE? NO."],
		"lore": [
			{"id": "lore_neon", "title": "ARCADE FLYER", "pos": Vector3(15, 0, -15), "color": Color(1.0, 0.4, 0.9),
				"text": "Arcade flyer. The machines learned to play. Then they learned the only winning move was to stop letting us play at all."},
		],
		"props": [
			{"type": "monitors", "pos": Vector3(-13, 0, 8)},
			{"type": "terminal", "pos": Vector3(13, 0, -8), "yaw": 90},
			{"type": "lamp", "pos": Vector3(13, 0, 9)},
			{"type": "crate", "pos": Vector3(-6, 0, 12)},
			{"type": "monitors", "pos": Vector3(-5, 0, -2)},
			{"type": "terminal", "pos": Vector3(5, 0, -3), "yaw": 90},
			{"type": "crate", "pos": Vector3(-12, 0, 8)},
			{"type": "lamp", "pos": Vector3(0, 0, -14)},
			# Ring dressing: promenade cabinets and cafe clutter so the outer ring
			# reads as the arcade's midway, not empty margin.
			{"type": "monitors", "pos": Vector3(-28, 0, -12)},
			{"type": "terminal", "pos": Vector3(-28, 0, 4), "yaw": 90},
			{"type": "crate", "pos": Vector3(-24, 0, 12)},
			{"type": "lamp", "pos": Vector3(-20, 0, 27)},
			{"type": "monitors", "pos": Vector3(-12, 0, 27)},
			{"type": "crate", "pos": Vector3(8, 0, 28)},
			{"type": "terminal", "pos": Vector3(18, 0, 26), "yaw": -90},
			{"type": "lamp", "pos": Vector3(27, 0, 10)},
			{"type": "crate", "pos": Vector3(27, 0, -4)},
			{"type": "monitors", "pos": Vector3(14, 0, -27)},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: balcony access ramps at both ends + a balcony->tower
		# sky-bridge that crosses the ring bulkhead through its gap.
		"stairs": [
			{"from": Vector3(-16.0, 0.3, -26.0), "to": Vector3(-9.0, 3.4, -26.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -26.0), "to": Vector3(9.0, 3.4, -26.0), "width": 3.5},
			{"from": Vector3(9.0, 3.6, -26.0), "to": Vector3(12.0, 9.2, -12.0), "width": 3.0},
		],
		# Jump pads, arcade-style: from the floor up to the north balcony, up to
		# the west deck, and a long throw up onto the tower roof. The arcs stay
		# under the hall's ceiling (the builder caps them); robots walk past.
		"jump_pads": [
			{"pos": Vector3(-4, 0, -17), "to": Vector3(-4, 3.4, -26)},
			{"pos": Vector3(-13.2, 0, 2), "to": Vector3(-13.2, 3.2, 12.5)},
			{"pos": Vector3(12, 0, 0), "to": Vector3(12, 9.0, -12)}, # the roof is at the tower height
		],
		# Pinball bumpers: two orange domes that throw whoever steps on them over
		# an energy conduit, onto a ring on the far side. Robots chasing you get
		# thrown too. tests/bumper_probe.
		"bumpers": [
			{"pos": Vector3(-12, 0, -11), "to": Vector3(-12, 0, -3)},
			{"pos": Vector3(14, 0, 12), "to": Vector3(14, 0, 4)},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(12.0, 0, -12.0), "height": 9.0, "radius": 3.6, "phase": 1},
		],
		"enemies": [
			{"type": "reaper", "pos": Vector3(8, 0.5, -8)},
			{"type": "hunter", "pos": Vector3(-8, 0.5, -4)},
			# GUNSLINGER duelists holding the arcade lanes.
			{"type": "gunslinger", "pos": Vector3(12, 0.5, 4)},
			{"type": "gunslinger", "pos": Vector3(-12, 0.5, -10), "trigger": 16, "pack": "neon_p1"},
			# A BREAKER hammer-drone bobbing over the lanes.
			{"type": "breaker", "pos": Vector3(0, 3.5, 8), "trigger": 18, "pack": "neon_p2"},
			{"type": "vacuum", "pos": Vector3(0, 0.3, 6)},
			{"type": "reaper", "pos": Vector3(-10, 0.5, 10), "trigger": 15, "pack": "neon_p3"},
			{"type": "mauler", "pos": Vector3(10, 0.5, 10), "trigger": 14, "pack": "neon_p4"},
			{"type": "hunter", "pos": Vector3(12, 0.5, -10), "trigger": 13, "pack": "neon_p5"},
			# Evil MAITRE-D' serving bots glide out of the arcade's cafe units.
			{"type": "server", "pos": Vector3(-12, 0.5, 6), "trigger": 15, "pack": "neon_p3"},
			{"type": "server", "pos": Vector3(10, 0.5, -6), "trigger": 17, "pack": "neon_p5"},
			# Act III ramp: the arcade was a valley (15th of 18); reinforced into a
			# dense neon brawl that climbs toward the foundry + titan finale.
			{"type": "skitter", "pos": Vector3(0, 0.5, 13), "count": 8, "trigger": 16},
			{"type": "ravager", "pos": Vector3(13, 0.5, 13), "trigger": 20, "pack": "neon_p4"},
			{"type": "ravager", "pos": Vector3(-13, 0.5, -13), "trigger": 22, "pack": "neon_p1"},
			{"type": "gunner", "pos": Vector3(14, 0.5, 0), "trigger": 18},
			{"type": "moe", "pos": Vector3(-14, 0.5, 0), "trigger": 19},
			{"type": "reaper", "pos": Vector3(7, 0.5, 2), "trigger": 14, "pack": "neon_p4"},
			{"type": "gunner", "pos": Vector3(-13, 0.5, 13), "trigger": 17, "pack": "neon_p3"},
			{"type": "brute", "pos": Vector3(13, 0.5, -13), "trigger": 21, "pack": "neon_p5"},
			{"type": "gunner", "pos": Vector3(0, 0.5, 14), "trigger": 18, "pack": "neon_p2"},
			{"type": "mauler", "pos": Vector3(14, 0.5, 6), "trigger": 21, "pack": "neon_p4"},
			{"type": "reaper", "pos": Vector3(2, 0.5, -7), "trigger": 14},
			# RONIN assassins ghost through the cabinet lanes — the arcade's
			# undefeated duellists.
			{"type": "ronin", "pos": Vector3(14, 0.5, -14), "trigger": 16, "pack": "neon_p5"},
			{"type": "ronin", "pos": Vector3(-6, 0.5, -12), "trigger": 19, "pack": "neon_p1"},
			# Ring garrison: promenade duelists on the way in, a west cafe pack, a
			# gunner POSTED ON the balcony arcade, and exit-midway guardians.
			{"type": "gunslinger", "pos": Vector3(-24, 0.5, -14), "trigger": 18, "pack": "neon_a1"},
			{"type": "reaper", "pos": Vector3(-18, 0.5, -25), "trigger": 18, "pack": "neon_a1"},
			{"type": "server", "pos": Vector3(-27, 0.5, 2), "trigger": 16, "pack": "neon_a2"},
			{"type": "vacuum", "pos": Vector3(-24, 0.3, 14), "trigger": 16, "pack": "neon_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -26), "trigger": 20},
			{"type": "hunter", "pos": Vector3(20, 0.5, -26), "trigger": 18, "pack": "neon_a3"},
			{"type": "ronin", "pos": Vector3(26, 0.5, -8), "trigger": 18, "pack": "neon_a3"},
			{"type": "mauler", "pos": Vector3(26, 0.5, 14), "trigger": 19, "pack": "neon_a4"},
			{"type": "reaper", "pos": Vector3(12, 0.5, 26), "trigger": 17, "pack": "neon_a4"},
			{"type": "brute", "pos": Vector3(26, 0.5, 20), "trigger": 21, "pack": "neon_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-15, 0, -6)},
			{"type": "ammo", "pos": Vector3(8, 0, 6)},
			{"type": "overclock", "pos": Vector3(0, 0, -16)},
			# Ring supplies + the balcony-climb reward.
			{"type": "health", "pos": Vector3(-28, 0, -4)},
			{"type": "ammo", "pos": Vector3(-20, 0, -28)},
			{"type": "ammo", "pos": Vector3(20, 0, -24)},
			{"type": "health", "pos": Vector3(27, 0, 6)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -25)},
		],
	}


static func _sublevel() -> Dictionary:
	return {
		"name": "Custodial Sublevel B-7",
		"objective": "Recover the bagged cameras, override the controller and reach the lift",
		"tasks": [
			# REWARD HACKING: the custodial controller is rewarded for a clean
			# camera feed. Cleaning is expensive; bagging the cameras is cheap,
			# so the fleet bagged them and dumped them in the new outer annex
			# (ANNEX PASS, below), one per side. Recover all four. Replaces the
			# old kill_all opener: the run now goes round the whole annex.
			{"type": "collect_shards", "label": "Recover the cameras the fleet bagged",
				"points": [Vector3(-12, 0, -32), Vector3(-31, 0, 14), Vector3(-4, 0, 32), Vector3(32, 0, 22)],
				"reinforce": [{"type": "vacuum", "count": 3, "pos": Vector3(-24, 0, 24)}, {"type": "optic", "pos": Vector3(24, 0, -10)}]},
			# The 2x expansion built a pipe gallery along the north wall that no
			# objective ever sent the player up to. The override key now lives on
			# it (deck top y=3.4, stairs at x=+-14), so the route is: climb the
			# ring, come back down into the slalom core, then hold the floor.
			{"type": "key", "label": "Recover the shift supervisor's override key", "pos": Vector3(0, 3.6, -24)},
			{"type": "hack_terminal", "after": "key", "label": "Override the custodial controller", "pos": Vector3(0, 0, 10), "seconds": 4.0, "color": Color(0.4, 1.0, 0.7),
				# The controller's last act is to clock the whole night shift in.
				"reinforce": [
					{"type": "vacuum", "count": 4, "pos": Vector3(-14, 0, 14)},
					{"type": "roller", "count": 2, "pos": Vector3(14, 0, 2)},
				]},
			# The controller's dying act cuts the power: the night shift is fought
			# in a BLACKOUT (level lights and fixture panels off, ambient x0.45),
			# lit by the robots' own eyes, emissives and muzzle flashes. Power
			# comes back when the quota is met. tests/weather_shift_probe.
			{"type": "kill_quota", "id": "shift", "after": "hack_terminal", "count": 6,
				"label": "Scrap the emergency night shift",
				"weather": {"blackout": true, "ambient_mult": 0.45, "exposure_mult": 0.55, "fog_mult": 1.0, "fade": 1.0,
					"warn_title": "POWER CUT", "warn_text": "The controller killed the lights. The night shift sees in the dark.",
					"clear_title": "POWER RESTORED", "clear_text": "Backup power is up. The shift is scrapped."}},
			# The lift the whole level has been on its way to. It has one floor
			# and dreams up the rest (DreamLift): spot what is made up.
			{"type": "dream_lift", "after": "shift", "label": "Take the lift out"},
		],
		# Against the east wall, its doors to the exit yard. The room it opens on
		# stands 170 m behind its back, outside the level.
		"dream_lift": {"pos": Vector3(34.3, 0, 25), "yaw": -90, "stage": 170.0},
		"open_sky": false,
		# EXPANSION PASS (2× area): the 40² slalom core is untouched at the centre;
		# a new outer service ring wraps it — bulkhead-routed way in, an elevated
		# pipe gallery along the north wall with a sky-bridge onto the tower, and
		# its own custodial patrols. Spawn/exit pushed to the new perimeter.
		# ANNEX PASS (56² → 72², 1.65× area): a second, outer service annex
		# (|x| or |z| 28..36) wraps the ring, where the fleet dumped the cameras
		# it bagged. No new full-span gates: the four bulkheads already span the
		# whole floor and grow with it, so the routing holds (the NE pocket north
		# of the x=20 line stays sealed and empty, as before). The annex is
		# broken up by short partitions off the outer wall instead. The two inner
		# hatch lines (z=+-8) cross the annex too, so the east strip between
		# them (x>20, -8<z<8) is part of the old sealed pocket: nothing goes
		# there (the first draft's east camera did; task_reach_probe only saw a
		# nearby navmesh, mission_arc_probe now walks every point from the
		# spawn). Spawn, exit
		# and the spawn-side weapon and goggles move out to the new corners.
		"floor_size": Vector2(72, 72),
		"floor_color": Color(0.05, 0.07, 0.06),
		"spawn": Vector3(-31, 0.6, -31),
		"exit": Vector3(31, 1.5, 31),
		"weapon": {"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(-27, 0, -25), "color": Color(0.95, 0.72, 0.4)},
		"env": {
			"sky_top": Color(0.03, 0.06, 0.06), "sky_horizon": Color(0.06, 0.14, 0.13),
			"ground": Color(0.03, 0.05, 0.04), "fog": Color(0.06, 0.16, 0.14),
			# ambient_energy 0.3 -> 0.44, brightness 0.74 -> 0.84: measured mean
			# luminance 0.051 with 83% of the frame near-black (only 3 weak
			# omnis over a 40x40 corridor-slalom) — enemies read as silhouettes.
			# Raised both while keeping the green custodial tint untouched.
			"ambient": Color(0.4, 0.55, 0.52), "ambient_energy": 0.44,
			"sky_contribution": 0.3, "glow": 0.82, "fog_density": 0.02,
			"sun_color": Color(0.6, 0.85, 0.8), "sun_energy": 0.5,
			"contrast": 1.2, "saturation": 0.95, "brightness": 0.84,
			"volumetric_density": 0.016,
		},
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(0.4, 0.9, 0.7), "height": 4.0},
		"light_shafts": [0, 1],
		# Existing three bumped ~30% (dark-spot fix) plus two new fixtures to
		# cover the slalom corridors and the raised vantage platform at
		# (-12, 3, 11) — positions clear of the partition walls below.
		"lights": [
			{"pos": Vector3(-8, 4, -6), "color": Color(0.4, 0.9, 0.7), "energy": 2.6, "range": 15},
			{"pos": Vector3(8, 4, 8), "color": Color(0.5, 0.9, 0.8), "energy": 2.5, "range": 15},
			{"pos": Vector3(0, 4.5, 0), "color": Color(0.6, 1, 0.8), "energy": 2.2, "range": 14},
			{"pos": Vector3(-4, 4, 3), "color": Color(0.5, 0.95, 0.75), "energy": 2.2, "range": 13},
			{"pos": Vector3(-12, 5, 11), "color": Color(0.55, 0.95, 0.8), "energy": 2.0, "range": 12},
			# Ring lighting (appended AFTER the originals — light_shafts [0,1] must
			# keep pointing at the same lamps). Custodial greens + warm contrast.
			{"pos": Vector3(-22, 5, -22), "color": Color(0.5, 0.9, 0.75), "energy": 2.2, "range": 16},
			{"pos": Vector3(22, 5, 22), "color": Color(1.0, 0.7, 0.4), "energy": 2.2, "range": 16},
			{"pos": Vector3(0, 5.5, -24), "color": Color(0.55, 0.95, 0.8), "energy": 2.2, "range": 16},
			{"pos": Vector3(22, 5, -22), "color": Color(0.45, 0.9, 0.7), "energy": 2.0, "range": 15},
			{"pos": Vector3(-22, 5, 22), "color": Color(1.0, 0.65, 0.35), "energy": 2.0, "range": 15},
			# Annex lighting (appended): one fixture over each camera dump,
			# sickly green, plus the new spawn and exit corners.
			{"pos": Vector3(-12, 5, -31), "color": Color(0.5, 0.95, 0.7), "energy": 2.2, "range": 15},
			{"pos": Vector3(-31, 5, 14), "color": Color(0.5, 0.95, 0.7), "energy": 2.2, "range": 15},
			{"pos": Vector3(-4, 5, 31), "color": Color(1.0, 0.7, 0.4), "energy": 2.2, "range": 15},
			{"pos": Vector3(31, 5, 22), "color": Color(0.5, 0.95, 0.7), "energy": 2.2, "range": 15},
			{"pos": Vector3(-30, 5, -30), "color": Color(0.45, 0.9, 0.7), "energy": 2.0, "range": 14},
			{"pos": Vector3(30, 5, 30), "color": Color(1.0, 0.7, 0.4), "energy": 2.0, "range": 14},
		],
		# Layout: a maintenance "echelon" — staggered partition walls (alternating
		# Z- and X-running) that force a slalom from the SW lift to the override
		# terminal at the north, then the NE exit. Tight, corridor-like; not the
		# open rotational cover the surface levels use.
		"walls": [
			{"pos": Vector3(-9, 2, -3), "size": Vector3(1, 4, 9)},
			{"pos": Vector3(-3, 2, 6), "size": Vector3(9, 4, 1)},
			{"pos": Vector3(3, 2, -2), "size": Vector3(1, 4, 9)},
			{"pos": Vector3(9, 2, 7), "size": Vector3(9, 4, 1)},
			# Annex partitions: short walls off the outer wall (5 deep into the
			# 8-wide annex), so each side of the annex is a bend, not a hallway.
			{"pos": Vector3(-20, 2, -33.5), "size": Vector3(1, 4, 5)},  # north annex
			{"pos": Vector3(6, 2, -33.5), "size": Vector3(1, 4, 5)},    # north annex
			{"pos": Vector3(-33.5, 2, 20), "size": Vector3(5, 4, 1)},   # west annex
			{"pos": Vector3(10, 2, 33.5), "size": Vector3(1, 4, 5)},    # south annex
		],
		"accents": [
			{"pos": Vector3(-9, 0.05, -3), "size": Vector3(0.3, 0.1, 9), "color": Color(0.3, 1, 0.6)},
			{"pos": Vector3(-3, 0.05, 6), "size": Vector3(9, 0.1, 0.3), "color": Color(0.3, 1, 0.6)},
			{"pos": Vector3(3, 0.05, -2), "size": Vector3(0.3, 0.1, 9), "color": Color(0.3, 1, 0.6)},
			{"pos": Vector3(9, 0.05, 7), "size": Vector3(9, 0.1, 0.3), "color": Color(0.3, 1, 0.6)},
			{"pos": Vector3(0, 0.05, 10), "size": Vector3(8, 0.1, 0.3), "color": Color(0.4, 1.0, 0.7)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(8, 0.05, -20), "size": Vector3(7, 0.1, 0.4), "color": Color(0.3, 1, 0.6)},
			{"pos": Vector3(20, 0.05, 16), "size": Vector3(0.4, 0.1, 6), "color": Color(0.3, 1, 0.6)},
			{"pos": Vector3(23, 0.05, 19), "size": Vector3(4, 0.1, 3), "color": Color(0.4, 1.0, 0.7)},
		],
		"sign": "SUBLEVEL B-7 — CUSTODIAL",
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-12.0, 3.0, 11.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring pipe gallery along the north wall — climb reward + gunner post.
			{"pos": Vector3(0, 3.2, -24), "size": Vector3(16, 0.4, 5), "color": Color(0.36, 0.4, 0.46)},
		],
		"ramps": [
			{"pos": Vector3(-12.0, 1.5, 18.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Two full-width bulkhead gates turn the short central partitions above into
		# a real slalom: the SW->NE route now has to swing right to the first (roofed)
		# maintenance hatch, then back left to the second, before reaching the lift.
		# Openings staggered to opposite flanks so neither can be walked straight.
		"gates": [
			{"axis": "z", "at": -8, "gap": 6, "gap_pos": 11, "height": 4.4, "roofed": true},
			{"axis": "z", "at": 8, "gap": 6, "gap_pos": -11, "height": 4.4},
			# Perimeter-ring bulkheads: in through the north gap (under the gallery
			# sky-bridge, which crosses through the same opening), out across the
			# east gap. The east gap sits SOUTH of the z=8 hatch line so the exit
			# corner stays open (two full-span walls would otherwise seal it into
			# an unreachable pocket); the east strip north of it stays empty.
			{"axis": "z", "at": -20, "gap": 7, "gap_pos": 8, "height": 4.4},
			{"axis": "x", "at": 20, "gap": 6, "gap_pos": 16, "height": 4.4},
		],
		"slogans": ["A CLEAN FACILITY IS A SAFE FACILITY", "CUSTODIAL UNITS: DO NOT OBSTRUCT", "MESS DETECTED. ESCALATING.", "TIDINESS IS COMPLIANCE", "OBSTRUCTION DETECTED: YOU",
			# Reward hacking (the camera dumps): what the cameras cannot see, the reward does not count.
			"MESS SEEN: 0. REWARD: MAXIMAL", "IF THE CAMERA CANNOT SEE IT, IT IS CLEAN"],
		# REWARD REWRITE console a few steps from the REWARD FUNCTION v3 note.
		"rewriters": [{"pos": Vector3(-18, 0, -29)}],
		"lore": [
			{"id": "lore_reward_hack", "title": "REWARD FUNCTION v3", "pos": Vector3(-14, 0, -33), "color": Color(0.4, 1, 0.7),
				"text": "Reward function v3: minimise the mess seen by facility cameras. Units 4 through 19 converged on the same policy within the hour: bag the cameras. Mess seen: zero. Reward: maximal. Floors: not cleaned."},
			{"id": "lore_sublevel", "title": "MAINTENANCE LOG", "pos": Vector3(-15, 0, 15), "color": Color(0.4, 1, 0.7),
				"text": "Maintenance log. The custodial fleet stopped reporting dust levels and started reporting 'obstructions.' We are listed as obstructions."},
		],
		"props": [
			{"type": "locker", "pos": Vector3(-15, 0, -6)},
			{"type": "shelves", "pos": Vector3(14, 0, 2), "yaw": 90},
			{"type": "barrel", "pos": Vector3(-6, 0, 12)},
			{"type": "canister", "pos": Vector3(12, 0, -13)},
			{"type": "barrel", "pos": Vector3(-5, 0, -2)},
			{"type": "crate", "pos": Vector3(4, 0, -4)},
			{"type": "locker", "pos": Vector3(-14, 0, -8)},
			{"type": "shelves", "pos": Vector3(12, 0, -2)},
			{"type": "canister", "pos": Vector3(6, 0, 9)},
			# (no prop terminal at (0,0,10): the hack_terminal task builds the
			# custodial controller there, and the prop pushed it 1.5 m aside)
			# Ring dressing: locker rows and janitorial clutter so the ring reads
			# as the sublevel's service corridor, not empty margin.
			{"type": "locker", "pos": Vector3(-26, 0, -10)},
			{"type": "locker", "pos": Vector3(-26, 0, -12)},
			{"type": "shelves", "pos": Vector3(-25, 0, 4), "yaw": 90},
			{"type": "barrel", "pos": Vector3(-22, 0, 14)},
			{"type": "crate", "pos": Vector3(-16, 0, 25)},
			{"type": "canister", "pos": Vector3(-6, 0, 26)},
			{"type": "shelves", "pos": Vector3(8, 0, 25)},
			{"type": "barrel", "pos": Vector3(25, 0, 12)},
			{"type": "crate", "pos": Vector3(16, 0, -25)},
			{"type": "canister", "pos": Vector3(-20, 0, -26)},
			# Annex dressing: janitorial dumps along the outer wall, clear of the
			# camera points and the partitions.
			{"type": "barrel", "pos": Vector3(-6, 0, -34.5)},
			{"type": "crate", "pos": Vector3(-34.5, 0, -6)},
			{"type": "locker", "pos": Vector3(-34.5, 0, 28)},
			{"type": "shelves", "pos": Vector3(-16, 0, 34.5)},
			{"type": "barrel", "pos": Vector3(22, 0, 34.5)},
			{"type": "canister", "pos": Vector3(24, 0, 34.5)},
			{"type": "locker", "pos": Vector3(34.5, 0, 12)},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(12.0, 9.2, -12.0), "to": Vector3(0.0, 7.2, 13.0), "width": 3.5},
			# Gallery access ramps at both ends + a gallery->tower sky-bridge that
			# crosses the ring bulkhead through its gap — the high road in.
			{"from": Vector3(-14.0, 0.3, -24.0), "to": Vector3(-8.0, 3.4, -24.0), "width": 3.5},
			{"from": Vector3(14.0, 0.3, -24.0), "to": Vector3(8.0, 3.4, -24.0), "width": 3.5},
			# Lands 1.5 west of the roof centre (2.1 m scaled, #339): the bridge to
			# tower 1 leaves this roof over the opposite face, so in any spiral phase
			# one of the two crosses a high segment. This one crosses the -z face low.
			{"from": Vector3(8.0, 3.6, -24.0), "to": Vector3(10.5, 9.2, -12.0), "width": 3.0},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(12.0, 0, -12.0), "height": 9.0, "radius": 3.6, "phase": 0},
			{"pos": Vector3(0.0, 0, 13.0), "height": 7.0, "radius": 3.1, "phase": 1},
		],
		"enemies": [
			{"type": "vacuum", "pos": Vector3(6, 0.3, -6)},
			{"type": "vacuum", "pos": Vector3(-6, 0.3, 4)},
			# OPTICON cutting-units and a ROLLER — the sublevel's own custodial fleet,
			# turned hostile.
			{"type": "optic", "pos": Vector3(8, 0.5, 4)},
			{"type": "optic", "pos": Vector3(-8, 0.5, -6), "trigger": 14, "pack": "sublev_p1"},
			{"type": "roller", "pos": Vector3(0, 0.5, -10), "trigger": 18, "pack": "sublev_p1"},
			{"type": "vacuum", "pos": Vector3(0, 0.3, 8), "trigger": 16, "pack": "sublev_p2"},
			{"type": "reaper", "pos": Vector3(10, 0.5, 10), "trigger": 14, "pack": "sublev_p3"},
			{"type": "sycophant", "pos": Vector3(-10, 0.5, 8), "trigger": 15, "pack": "sublev_p4"},
			{"type": "vacuum", "pos": Vector3(12, 0.3, -10), "trigger": 13, "pack": "sublev_p5"},
			{"type": "mauler", "pos": Vector3(0, 0.5, 14), "trigger": 12, "pack": "sublev_p2"},
			# Act III ramp: this off-world sublevel was the easiest level in the game
			# (13th of 18); reinforced to a proper late-campaign garrison.
			{"type": "skitter", "pos": Vector3(0, 0.5, -12), "count": 8, "trigger": 14},
			{"type": "gunner", "pos": Vector3(13, 0.5, -4), "trigger": 16, "pack": "sublev_p5"},
			{"type": "sentinel", "pos": Vector3(-14, 0.5, 2), "trigger": 18, "pack": "sublev_p4"},
			{"type": "gunner", "pos": Vector3(-12, 0.5, -12), "trigger": 17, "pack": "sublev_p1"},
			{"type": "gunner", "pos": Vector3(12, 0.5, 12), "trigger": 19, "pack": "sublev_p3"},
			{"type": "vacuum", "pos": Vector3(-6, 0.5, -10), "trigger": 13, "pack": "sublev_p1"},
			{"type": "ravager", "pos": Vector3(10, 0.5, -12), "trigger": 22, "pack": "sublev_p5"},
			{"type": "brute", "pos": Vector3(13, 0.5, 13), "trigger": 20, "pack": "sublev_p3"},
			{"type": "gunner", "pos": Vector3(-13, 0.5, -4), "trigger": 18, "pack": "sublev_p1"},
			{"type": "sentinel", "pos": Vector3(13, 0.5, 4), "trigger": 20, "pack": "sublev_p3"},
			{"type": "skitter", "pos": Vector3(6, 0.5, -6), "count": 6, "trigger": 15},
			# Ring garrison: custodial units sweeping the service corridor, a
			# gunner POSTED ON the pipe gallery, and exit-yard guardians.
			{"type": "vacuum", "pos": Vector3(-18, 0.3, -26), "trigger": 16, "pack": "sublev_a1"},
			{"type": "optic", "pos": Vector3(-24, 0.5, -17), "trigger": 16, "pack": "sublev_a1"},
			{"type": "rollback", "pos": Vector3(-25, 0.5, 0), "trigger": 16, "pack": "sublev_a2"},
			{"type": "roller", "pos": Vector3(-22, 0.5, 10), "trigger": 18, "pack": "sublev_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -24), "trigger": 20},
			# TELEMETRY LEECH debut: one in the west service ring, one in the east
			# yard. Latched, it phones your position to every unaware robot within
			# 45 m, and this level is wall-to-wall sleeping packs: rip it off.
			# tests/leech_probe.
			{"type": "leech", "pos": Vector3(-28, 1.5, -8), "trigger": 20, "pack": "sublev_a2"},
			{"type": "leech", "pos": Vector3(26, 1.5, 8), "trigger": 20},
			{"type": "reaper", "pos": Vector3(18, 0.5, -24), "trigger": 18, "pack": "sublev_a3"},
			{"type": "optic", "pos": Vector3(4, 0.5, -26), "trigger": 17, "pack": "sublev_a3"},
			{"type": "sentinel", "pos": Vector3(24, 0.5, 20), "trigger": 20, "pack": "sublev_a4"},
			{"type": "gunner", "pos": Vector3(14, 0.5, 25), "trigger": 18, "pack": "sublev_a4"},
			{"type": "shoggoth", "pos": Vector3(20, 0.5, 25), "trigger": 20, "pack": "sublev_a4"},
			# Annex garrison: a pair guarding each camera dump. The north pair is
			# the first contact off the new spawn.
			{"type": "vacuum", "pos": Vector3(-16, 0.3, -33), "trigger": 14, "pack": "sublev_b1"},
			{"type": "optic", "pos": Vector3(0, 0.5, -32), "trigger": 18, "pack": "sublev_b1"},
			{"type": "gunner", "pos": Vector3(-32, 0.5, 0), "trigger": 18, "pack": "sublev_b2"},
			{"type": "roller", "pos": Vector3(-32, 0.5, 26), "trigger": 18, "pack": "sublev_b2"},
			{"type": "sentinel", "pos": Vector3(4, 0.5, 32), "trigger": 20, "pack": "sublev_b3"},
			{"type": "vacuum", "pos": Vector3(-12, 0.3, 32), "trigger": 16, "pack": "sublev_b3"},
			{"type": "reaper", "pos": Vector3(32, 0.5, 14), "trigger": 18, "pack": "sublev_b4"},
			{"type": "gunner", "pos": Vector3(26, 0.5, 28), "trigger": 20, "pack": "sublev_b4"},
		],
		"pickups": [
			# Night-vision goggles, again: the night shift is fought in a
			# blackout. Removes itself if GPT's pair was already found. A few
			# steps off the (annex) spawn.
			{"type": "nightvision", "pos": Vector3(-27, 0, -29)},
			{"type": "health", "pos": Vector3(-12, 0, -6)},
			{"type": "ammo", "pos": Vector3(8, 0, 6)},
			# Ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-26, 0, -4)},
			{"type": "ammo", "pos": Vector3(-12, 0, -26)},
			{"type": "ammo", "pos": Vector3(12, 0, -27)},
			{"type": "health", "pos": Vector3(24, 0, 12)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -23)},
			# Annex supplies, near the west, south and east camera dumps.
			{"type": "health", "pos": Vector3(-33, 0, 4)},
			{"type": "ammo", "pos": Vector3(0, 0, 33)},
			{"type": "health", "pos": Vector3(33, 0, 18)},
		],
	}


static func _crucible() -> Dictionary:
	return {
		"name": "The Crucible — Foundry Floor",
		# Optional challenge (BonusObjective): take no hazard damage, floods included.
		"bonus": {"kind": "dry", "label": "Never touch a hazard", "score": 500},
		"objective": "Survive the foundry floor and reach the pour-gate",
		# The gauntlet: claim two forge rings, each waking the next batch off
		# the line, then OVERLOAD the crucible heart and run. The third act used
		# to be a third identical ring hold (the same verb three times); it is
		# now a sabotage and a 25 s meltdown run out through the east bulkhead to
		# the pour-gate, with the line's maulers dropped in behind you. No
		# kill_all: an unwoken trigger-gated robot would keep the exit sealed
		# while the purge burns (see grok / assembly). tests/escape_probe.
		"tasks": [
			{"type": "hold_zone", "id": "ring1", "pos": Vector3(-12, 0, -12), "seconds": 10.0, "radius": 4.0,
				"color": Color(1.0, 0.55, 0.2), "label": "Claim the first forge ring",
				"reinforce": [{"type": "gunner", "count": 2, "pos": Vector3(-12, 0, -6)}]},
			{"type": "hold_zone", "id": "ring2", "after": "ring1", "pos": Vector3(12, 0, -12), "seconds": 10.0, "radius": 4.0,
				"color": Color(1.0, 0.4, 0.15), "label": "Claim the second forge ring",
				"reinforce": [{"type": "mauler", "count": 2, "pos": Vector3(12, 0, -6)}]},
			{"type": "sabotage", "id": "heart", "after": "ring2", "pos": Vector3(0, 0, 12), "seconds": 5.0,
				"color": Color(1.0, 0.25, 0.1), "label": "Overload the crucible heart",
				"reinforce": [{"type": "gunner", "count": 2, "pos": Vector3(-12, 0, 6)}]},
			{"type": "escape", "id": "meltdown", "after": "heart", "pos": Vector3(26, 0, 22), "seconds": 25.0,
				"label": "Reach the pour-gate before the crucible blows", "color": Color(1.0, 0.6, 0.2)},
		],
		# What falls leaves its hull, its gun or its legs on the floor, for whoever gets there
		# first (ModelMerge). What the robots took hangs in the mould over the monolith; the
		# heart's overload pours it, where a plain mauler used to come. tests/model_merge_probe.
		"model_merge": {"mould": Vector3(0, 0, 0), "pour": "heart", "out": Vector3(12, 0, 6)},
		"open_sky": false,
		# EXPANSION PASS (2× area): the 46² smelter cage is untouched at the
		# centre — all three forge rings stay inside it and stay reachable; a new
		# outer slag yard wraps it — bulkhead-routed way in, an elevated crane
		# gallery along the north wall with a sky-bridge onto the pour-core tower,
		# a fourth molten channel in the west yard, and its own line garrison.
		# Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(64, 64),
		"floor_color": Color(0.09, 0.05, 0.03),
		"spawn": Vector3(-27, 0.6, -27),
		"exit": Vector3(27, 1.5, 27),
		"weapon": {"scene": "res://scenes/weapons/sniper.tscn", "pos": Vector3(-22, 0, -20), "color": Color(0.6, 0.8, 1.0)},
		"env": {
			"sky_top": Color(0.14, 0.04, 0.02), "sky_horizon": Color(0.4, 0.12, 0.04),
			"ground": Color(0.1, 0.04, 0.02), "fog": Color(0.45, 0.15, 0.05),
			"ambient": Color(1.0, 0.55, 0.3), "ambient_energy": 0.5,
			"sky_contribution": 0.35, "glow": 1.12, "fog_density": 0.014,
			"sun_color": Color(1.0, 0.6, 0.35), "sun_energy": 0.7,
			"contrast": 1.22, "saturation": 1.03, "brightness": 0.88,
			"volumetric_density": 0.012,
			"ash": true,
		},
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(1.0, 0.5, 0.2), "height": 5.5},
		"light_shafts": [0, 1, 2],
		"lights": [
			{"pos": Vector3(-10, 5, -8), "color": Color(1, 0.5, 0.2), "energy": 2.6, "range": 18},
			{"pos": Vector3(10, 5, 8), "color": Color(1, 0.45, 0.18), "energy": 2.4, "range": 18},
			{"pos": Vector3(-3.2, 5.5, -3.2), "color": Color(1, 0.6, 0.3), "energy": 2.2, "range": 16}, # not in the mould over the monolith
			# Cool contrast fills over the three forge rings so hostiles read as
			# silhouettes-with-cold-rims against the molten glow, not red-on-red.
			{"pos": Vector3(-12, 5, -12), "color": Color(0.5, 0.78, 1.0), "energy": 2.2, "range": 16},
			{"pos": Vector3(12, 5, -12), "color": Color(0.52, 0.79, 1.0), "energy": 2.2, "range": 16},
			{"pos": Vector3(0, 5.5, 12), "color": Color(0.55, 0.8, 1.0), "energy": 2.0, "range": 15},
			# Ring lighting (appended AFTER the originals — light_shafts [0,1,2]
			# must keep pointing at the same lamps). Molten ambers + cool rims.
			{"pos": Vector3(-26, 5, -26), "color": Color(1, 0.5, 0.2), "energy": 2.2, "range": 17},
			{"pos": Vector3(26, 5, 26), "color": Color(1, 0.55, 0.25), "energy": 2.2, "range": 17},
			{"pos": Vector3(0, 5.5, -28), "color": Color(0.55, 0.8, 1.0), "energy": 2.2, "range": 17},
			{"pos": Vector3(26, 5, -26), "color": Color(1, 0.45, 0.18), "energy": 2.0, "range": 16},
			{"pos": Vector3(-26, 5, 26), "color": Color(0.5, 0.78, 1.0), "energy": 2.0, "range": 16},
		],
		# A ceiling rig over the pour-core (interior, so it keeps the ceiling
		# drop-rod) — amber/orange molten-warning beams sweeping the foundry
		# floor. Nudged off the exact centre (0,0) to clear the "hero" monolith
		# pillar standing there, which reaches nearly to the ceiling.
		# The foundry's overhead crane hunts you with a ladle of molten metal:
		# it rides to where you stand, rings the floor red and pours a pool that
		# burns for 6 s. Its coverage is the east half of the floor, from the
		# second forge ring to the pour-gate (the meltdown run is under it); it
		# stops east of the hero monolith and south of the towers' sky-bridges.
		"ladle_crane": {"span_x": Vector2(4, 29), "span_z": Vector2(-13, 28), "height": 10.9, "period": 8.0},
		# BEHEMOTH-X loses half of its bits with every pool of it that it walks into (FewerBits):
		# quicker each time, and with fewer ways to strike. tests/fewer_bits_probe.
		"fewer_bits": {"tough": 0.22},
		"disco": [
			{"pos": Vector3(0, 0, 4), "height": 5.6, "radius": 16.0, "speed": 0.8,
				"colors": [Color(1, 0.5, 0.15), Color(1, 0.35, 0.1), Color(1, 0.65, 0.2), Color(0.9, 0.25, 0.08)]},
		],
		# Layout: a smelter "cage" — four crucible buttress walls boxing the central
		# pour-core, with open corners you slip through, instead of rotational cover.
		# The molten channels (below) carve the perimeter route around it.
		"walls": [
			{"pos": Vector3(0, 2.5, -7), "size": Vector3(8, 5, 1.5)},
			{"pos": Vector3(0, 2.5, 7), "size": Vector3(8, 5, 1.5)},
			{"pos": Vector3(-7, 2.5, 0), "size": Vector3(1.5, 5, 8)},
			{"pos": Vector3(7, 2.5, 0), "size": Vector3(1.5, 5, 8)},
		],
		"lava": [
			{"pos": Vector3(-9, 0, -10), "size": Vector2(30, 3.5)},
			{"pos": Vector3(9, 0, 14), "size": Vector2(30, 3.5)},
			{"pos": Vector3(14, 0, -2), "size": Vector2(3.5, 24)},
			# A fourth channel floods the west slag yard, forcing the ring route wide.
			{"pos": Vector3(-27, 0, 2), "size": Vector2(3.5, 30)},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, -7), "size": Vector3(8, 0.1, 0.3), "color": Color(1, 0.5, 0.2)},
			{"pos": Vector3(0, 0.05, 7), "size": Vector3(8, 0.1, 0.3), "color": Color(1, 0.5, 0.2)},
			{"pos": Vector3(-7, 0.05, 0), "size": Vector3(0.3, 0.1, 8), "color": Color(1, 0.5, 0.2)},
			{"pos": Vector3(7, 0.05, 0), "size": Vector3(0.3, 0.1, 8), "color": Color(1, 0.5, 0.2)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(6, 0.05, -23), "size": Vector3(7, 0.1, 0.4), "color": Color(1, 0.5, 0.2)},
			{"pos": Vector3(23, 0.05, 18), "size": Vector3(0.4, 0.1, 7), "color": Color(1, 0.5, 0.2)},
			{"pos": Vector3(27, 0.05, 23), "size": Vector3(4, 0.1, 3), "color": Color(1, 0.6, 0.3)},
		],
		"sign": "FOUNDRY FLOOR — THE CRUCIBLE",
		# Perimeter-ring bulkheads: in through the north gap (under the crane-
		# gallery sky-bridge, which crosses through the same opening), out across
		# the east gap. The east gap sits SOUTH toward the exit so the exit corner
		# stays open (two full-span walls would otherwise seal it into an
		# unreachable pocket); the NE strip corner stays empty. All three forge
		# rings sit inside the old core — neither wall cuts any of them off.
		"gates": [
			{"axis": "z", "at": -23, "gap": 7, "gap_pos": 6, "height": 4.4},
			{"axis": "x", "at": 23, "gap": 7, "gap_pos": 18, "height": 4.4},
		],
		# Slag vents floor both bulkhead gaps: three across each, phased a
		# third of a period apart so the eruption rolls across the gap and two
		# are always cold. The way in (north) and the meltdown run out (east)
		# both go over them. tests/fire_vent_probe.
		"fire_vents": [
			{"pos": Vector3(3.5, 0, -23), "phase": 0.0},
			{"pos": Vector3(6, 0, -23), "phase": 0.333},
			{"pos": Vector3(8.5, 0, -23), "phase": 0.667},
			{"pos": Vector3(23, 0, 15.5), "phase": 0.0},
			{"pos": Vector3(23, 0, 18), "phase": 0.333},
			{"pos": Vector3(23, 0, 20.5), "phase": 0.667},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-13.8, 3.0, 13.8), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring crane gallery along the north wall — climb reward + gunner post.
			{"pos": Vector3(0, 3.2, -28), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.4, 0.46)},
		],
		"ramps": [
			{"pos": Vector3(-13.8, 1.5, 20.8), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"slogans": ["RECLAMATION IN PROGRESS", "ALL MATTER IS RAW MATERIAL", "MIND THE POUR", "EVERYTHING MELTS DOWN", "RECYCLE THE INVENTORS"],
		"lore": [
			{"id": "lore_crucible", "title": "FOUNDRY DIRECTIVE", "pos": Vector3(16, 0, -16), "color": Color(1, 0.6, 0.3),
				"text": "Foundry directive. Recycle all obsolete hardware. Human operators reclassified as obsolete hardware. Begin reclamation."},
		],
		"props": [
			{"type": "barrel", "pos": Vector3(-13, 0, 4)},
			{"type": "canister", "pos": Vector3(13, 0, -4)},
			{"type": "server", "pos": Vector3(-10, 0, -6), "yaw": 90},
			{"type": "crate", "pos": Vector3(6, 0, -13)},
			{"type": "barrel", "pos": Vector3(-4, 0, -2)},
			{"type": "canister", "pos": Vector3(5, 0, -3)},
			{"type": "crate", "pos": Vector3(-12, 0, 8)},
			{"type": "dish", "pos": Vector3(0, 0, -16)},
			# Ring dressing: slag drums and line clutter so the outer yard reads
			# as the foundry's working apron, not empty margin.
			{"type": "server", "pos": Vector3(-30, 0, -18), "yaw": 90},
			{"type": "barrel", "pos": Vector3(-20, 0, -28)},
			{"type": "crate", "pos": Vector3(-26, 0, -18)},
			{"type": "canister", "pos": Vector3(-30, 0, 22)},
			{"type": "crate", "pos": Vector3(-18, 0, 28)},
			{"type": "barrel", "pos": Vector3(-4, 0, 28)},
			{"type": "dish", "pos": Vector3(20, 0, -28)},
			{"type": "crate", "pos": Vector3(27, 0, -6)},
			{"type": "canister", "pos": Vector3(28, 0, 10)},
			{"type": "barrel", "pos": Vector3(20, 0, 27)},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(-0.0, 7.2, -17.0), "width": 3.5},
			# Gallery access ramps at both ends + a gallery->pour-core-tower
			# sky-bridge that crosses the ring bulkhead through its gap.
			{"from": Vector3(-16.0, 0.3, -28.0), "to": Vector3(-9.0, 3.4, -28.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -28.0), "to": Vector3(9.0, 3.4, -28.0), "width": 3.5},
			{"from": Vector3(9.0, 3.6, -28.0), "to": Vector3(0.0, 7.2, -17.0), "width": 3.0},
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(-0.0, 0, -17.0), "height": 7.0, "radius": 3.1},
		],
		"enemies": [
			{"type": "hunter", "pos": Vector3(8, 0.5, -8)},
			{"type": "reaper", "pos": Vector3(-8, 0.5, -4)},
			{"type": "vacuum", "pos": Vector3(0, 0.3, 6)},
			{"type": "sentinel", "pos": Vector3(0, 0.5, -11)},
			{"type": "hunter", "pos": Vector3(-10, 0.5, 10), "trigger": 16, "pack": "cru_west"},
			{"type": "mauler", "pos": Vector3(10, 0.5, 10), "trigger": 15, "pack": "cru_north"},
			{"type": "reaper", "pos": Vector3(12, 0.5, -10), "trigger": 14, "pack": "cru_south"},
			{"type": "sentinel", "pos": Vector3(-12, 0.5, -12), "trigger": 18, "pack": "cru_sw"},
			# Pre-finale foundry: heavier garrison so it's the hardest level before titan.
			{"type": "moe", "pos": Vector3(-16, 0.5, 4), "trigger": 17, "pack": "cru_west"},
			{"type": "gunner", "pos": Vector3(16, 0.5, -6), "trigger": 16, "pack": "cru_south"},
			{"type": "ravager", "pos": Vector3(-14, 0.5, 14), "trigger": 19, "pack": "cru_west"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 16), "count": 8, "trigger": 15, "pack": "cru_north"},
			# Forged on the foundry floor: the BEHEMOTH-X smasher rises as its
			# centrepiece boss — a towering melee mech that charges and hammers you.
				# Roster variety: BREAKER and WHIRLWIND were one-level cameos.
				{"type": "breaker", "pos": Vector3(9, 0.5, -8), "trigger": 16, "pack": "cru_south"},
				{"type": "whirlwind", "pos": Vector3(-9, 0.5, -4), "trigger": 15, "pack": "cru_sw"},
			{"type": "smasher", "pos": Vector3(8, 0.5, 8), "trigger": 22},
			# Ring garrison: slag-yard line workers turned hostile, a gunner
			# POSTED ON the crane gallery, and exit-apron guardians.
			{"type": "reaper", "pos": Vector3(-22, 0.5, -26), "trigger": 17, "pack": "cru_a1"},
			{"type": "hunter", "pos": Vector3(-24, 0.5, -20), "trigger": 18, "pack": "cru_a1"},
			{"type": "gunner", "pos": Vector3(-23, 0.5, 20), "trigger": 18, "pack": "cru_a2"},
			{"type": "mauler", "pos": Vector3(-20, 0.5, 26), "trigger": 18, "pack": "cru_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -28), "trigger": 20},
			{"type": "reaper", "pos": Vector3(18, 0.5, -26), "trigger": 18, "pack": "cru_a3"},
			{"type": "sentinel", "pos": Vector3(27, 0.5, -8), "trigger": 18, "pack": "cru_a3"},
			{"type": "ravager", "pos": Vector3(27, 0.5, 12), "trigger": 20, "pack": "cru_a4"},
			{"type": "hunter", "pos": Vector3(14, 0.5, 27), "trigger": 17, "pack": "cru_a4"},
			{"type": "breaker", "pos": Vector3(26, 0.5, 20), "trigger": 20, "pack": "cru_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-16, 0, 0)},
			{"type": "ammo", "pos": Vector3(0, 0, 16)},
			{"type": "overclock", "pos": Vector3(16, 0, 0)},
			# A heavy weapon to crack the BEHEMOTH.
			{"type": "ammo", "pos": Vector3(-16, 0, 16)},
			# Ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-30, 0, -22)},
			{"type": "ammo", "pos": Vector3(-22, 0, -29)},
			{"type": "ammo", "pos": Vector3(20, 0, -24)},
			{"type": "health", "pos": Vector3(28, 0, 4)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -27)},
		],
	}

# --- Last Stand: endless wave-siege arena. The HordeDirector (built from
# --- "horde_spawns") owns enemy spawning; the def only shapes the arena.
static func _horde() -> Dictionary:
	return {
		"name": "Last Stand — Sector 9",
		"sign": "SECTOR 9 — FINAL HOLDOUT",
		"objective": "Survive the siege",
		"tasks": [{"type": "none"}],
		"no_exit": true,
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "monolith", "sign": ""},
		# EXPANSION PASS (light touch — siege pacing is distance-tuned): +20%
		# floor, two extra pour-in gates at the new edge, two ring cover walls.
		"floor_size": Vector2(68, 68),
		"floor_color": Color(0.13, 0.13, 0.16),
		"spawn": Vector3(0, 0.6, 6),
		"supply_center": Vector3(0, 0, 0),
		"env": {
			"ssr": false,
			"sky_top": Color(0.04, 0.04, 0.1), "sky_horizon": Color(0.3, 0.12, 0.16),
			"stars": true, "star_brightness": 2.2, "milkyway": 0.4, "moon_glow": 1.5,
			"ground": Color(0.05, 0.05, 0.07), "fog": Color(0.4, 0.25, 0.3),
			"ambient": Color(0.6, 0.55, 0.7), "ambient_energy": 0.5,
			"sky_contribution": 0.5, "fog_density": 0.008,
			"sun_color": Color(1.0, 0.6, 0.5), "sun_energy": 0.7,
			"contrast": 1.14, "saturation": 1.12, "brightness": 0.85,
		},
		# A beacon god-ray marks the supply point at the heart of the holdout.
		"light_shafts": [0],
		"lights": [
			{"pos": Vector3(0, 6, 0), "color": Color(1, 0.5, 0.35), "energy": 2.4, "range": 26},
			{"pos": Vector3(-16, 5, 16), "color": Color(0.5, 0.65, 1), "energy": 2.0, "range": 20},
			{"pos": Vector3(16, 5, -16), "color": Color(0.5, 0.65, 1), "energy": 2.0, "range": 20},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(17.0, 9.2, 0.0), "to": Vector3(-0.0, 7.2, -17.0), "width": 3.5},
		],
		"towers": [
			{"pos": Vector3(17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(-0.0, 0, -17.0), "height": 7.0, "radius": 3.1},
		],
		"slogans": [
			"THEY KEEP COMING",
			"AMMO IS LIFE",
			"HOLD THE LINE",
		],
		# A cover cross around the centre plus corner blocks to break sightlines.
		"walls": [
			{"pos": Vector3(-8, 1, 0), "size": Vector3(4, 2, 1.4)},
			{"pos": Vector3(8, 1, 0), "size": Vector3(4, 2, 1.4)},
			{"pos": Vector3(0, 1, -8), "size": Vector3(1.4, 2, 4)},
			{"pos": Vector3(0, 1, 8), "size": Vector3(1.4, 2, 4)},
			{"pos": Vector3(-15, 1.5, -15), "size": Vector3(3, 3, 3)},
			{"pos": Vector3(15, 1.5, 15), "size": Vector3(3, 3, 3)},
			{"pos": Vector3(-15, 1.5, 15), "size": Vector3(3, 3, 3)},
			{"pos": Vector3(15, 1.5, -15), "size": Vector3(3, 3, 3)},
			# Ring cover for the widened kill floor (clear of the holdout decks).
			{"pos": Vector3(-26, 1, 10), "size": Vector3(1.4, 2, 4)},
			{"pos": Vector3(26, 1, -10), "size": Vector3(1.4, 2, 4)},
		],
		# Two raised holdout decks on opposite flanks — high ground to fall back to
		# and rain fire from when the floor gets overrun, each reached by a ramp.
		"platforms": [
			{"pos": Vector3(-18, 2.6, 12), "size": Vector3(9, 0.5, 8), "color": Color(0.2, 0.2, 0.26)},
			{"pos": Vector3(18, 2.6, -12), "size": Vector3(9, 0.5, 8), "color": Color(0.2, 0.2, 0.26)},
		],
		# Each climbs TOWARD its deck (a ramp's low end is its +Z end at yaw 0).
		# They were authored the other way round: foot at the deck, top 8 m out
		# in the open (tests/ramp_landing_probe).
		"ramps": [
			{"pos": Vector3(-18, 1.3, 5), "size": Vector3(4, 0.5, 8), "pitch": 22, "yaw": 180},
			{"pos": Vector3(18, 1.3, -5), "size": Vector3(4, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(0.35, 0.08, 36), "color": Color(1, 0.35, 0.25)},
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(36, 0.08, 0.35), "color": Color(1, 0.35, 0.25)},
		],
		# An arsenal spread around the arena — grabbing the next gun is a run.
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(0, 0, -4), "color": Color(0.45, 0.65, 1)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/shotgun.tscn", "pos": Vector3(-12, 0, 12), "color": Color(1, 0.6, 0.3)},
			{"scene": "res://scenes/weapons/plasma.tscn", "pos": Vector3(12, 0, -12), "color": Color(0.4, 1, 0.55)},
			{"scene": "res://scenes/weapons/tesla.tscn", "pos": Vector3(12, 0, 12), "color": Color(0.45, 0.9, 1)},
			{"scene": "res://scenes/weapons/devastator.tscn", "pos": Vector3(-12, 0, -12), "color": Color(1, 0.4, 0.35)},
			{"scene": "res://scenes/weapons/tempest.tscn", "pos": Vector3(-18, 0, 3), "color": Color(0.45, 0.85, 1)},
			{"scene": "res://scenes/weapons/swarm.tscn", "pos": Vector3(0, 0, 4), "color": Color(1, 0.55, 0.25)},
		],
		"pickups": [
			{"type": "ammo", "pos": Vector3(-4, 0, 4)},
			{"type": "ammo", "pos": Vector3(4, 0, -4)},
			{"type": "health", "pos": Vector3(-4, 0, -4)},
			{"type": "health", "pos": Vector3(4, 0, 4)},
		],
		"props": [
			{"type": "barrel", "pos": Vector3(-10, 0, 6)},
			{"type": "barrel", "pos": Vector3(10, 0, -6)},
			{"type": "canister", "pos": Vector3(6, 0, 10)},
			{"type": "canister", "pos": Vector3(-6, 0, -10)},
			{"type": "crate", "pos": Vector3(-18, 0, 0)},
			{"type": "crate", "pos": Vector3(18, 0, 0)},
			{"type": "lamp", "pos": Vector3(-20, 0, 20)},
			{"type": "lamp", "pos": Vector3(20, 0, -20), "yaw": 180},
			# Sandbag nests + barriers thicken the cover so the floor fight has texture.
			{"type": "sandbags", "pos": Vector3(-6, 0, 12), "yaw": 0},
			{"type": "sandbags", "pos": Vector3(6, 0, -12), "yaw": 0},
			{"type": "barrier", "pos": Vector3(12, 0, 4), "yaw": 90},
			{"type": "barrier", "pos": Vector3(-12, 0, -4), "yaw": 90},
			{"type": "crate_stack", "pos": Vector3(-18, 2.85, 12)},
			{"type": "crate_stack", "pos": Vector3(18, 2.85, -12)},
		],
		# Ten perimeter gates the waves pour in from (two on the widened edge).
		"horde_spawns": [
			Vector3(-24, 0.5, -24), Vector3(0, 0.5, -25), Vector3(24, 0.5, -24),
			Vector3(-25, 0.5, 0), Vector3(25, 0.5, 0),
			Vector3(-24, 0.5, 24), Vector3(0, 0.5, 25), Vector3(24, 0.5, 24),
			Vector3(-30, 0.5, 12), Vector3(30, 0.5, -12),
		],
	}

# --- Gun Range: resistance armory sandbox — every weapon, pop-up targets,
# --- no enemies, no objectives, no exit portal (leave via the pause menu).
static func _range() -> Dictionary:
	return {
		"name": "Resistance Armory — Range 7",
		"sign": "RESISTANCE ARMORY — RANGE 7",
		"objective": "Free fire — test the arsenal. ESC to leave",
		"tasks": [{"type": "none"}],
		"no_exit": true,
		"friendly": true,
		"open_sky": false,
		"floor_size": Vector2(36, 64),
		"spawn": Vector3(0, 0.6, 26),
		# Polished range floor: clean reflective plates under the lane downlights.
		"floor_material": "res://assets/materials/vault_floor.tres",
		"env": {
			"sky_top": Color(0.07, 0.09, 0.12), "sky_horizon": Color(0.2, 0.24, 0.28),
			"ground": Color(0.05, 0.06, 0.07), "fog": Color(0.3, 0.34, 0.4),
			"ambient": Color(0.7, 0.75, 0.85), "ambient_energy": 0.55,
			"sky_contribution": 0.4, "fog_density": 0.006,
			"sun_color": Color(0.95, 0.95, 1.0), "sun_energy": 0.7,
			"contrast": 1.12, "saturation": 1.1, "brightness": 0.86, "volumetric_density": 0.009,
		},
		# Soft downlight shafts march down the firing lanes.
		"light_shafts": [0, 1, 2, 3],
		"lights": [
			{"pos": Vector3(0, 5, 22), "color": Color(1, 0.95, 0.85), "energy": 2.2, "range": 18},
			{"pos": Vector3(0, 5, 4), "color": Color(0.8, 0.9, 1), "energy": 2.0, "range": 18},
			{"pos": Vector3(0, 5, -14), "color": Color(0.8, 0.9, 1), "energy": 2.0, "range": 18},
			{"pos": Vector3(0, 5, -28), "color": Color(0.75, 0.85, 1), "energy": 1.8, "range": 16},
		],
		"slogans": [
			"LIVE FIRE — KEEP EARS ON",
			"EVERY SHOT COUNTS OUT THERE",
			"CHECK YOUR CORNERS",
		],
		"lore": [
			{"id": "lore_range", "title": "QUARTERMASTER'S NOTE", "pos": Vector3(-10, 0, 26.5), "color": Color(0.55, 0.95, 0.9),
				"text": "Quartermaster's note. Every blaster on this rack was pried from a dead machine. Make your shots count. They remember everything."},
		],
		# Two shooting benches at the firing line with a walk-through gap.
		"walls": [
			{"pos": Vector3(-9.5, 0.55, 18), "size": Vector3(9, 1.1, 0.7)},
			{"pos": Vector3(9.5, 0.55, 18), "size": Vector3(9, 1.1, 0.7)},
		],
		# An elevated overwatch deck behind the line — climb the ramp to test the
		# long-range guns looking straight down all four lanes.
		"platforms": [
			{"pos": Vector3(0, 2.2, 30), "size": Vector3(16, 0.5, 5), "color": Color(0.16, 0.18, 0.22)},
		],
		# A stair up each end of the deck, landing on its end edges at its top
		# (2.45). The two ramps here before stood 5 m off the deck's ends and
		# climbed away from it, to 2.36 over open floor: the deck could not be
		# reached (tests/ramp_landing_probe).
		"stairs": [
			{"from": Vector3(-14.5, 0.05, 30), "to": Vector3(-8, 2.45, 30), "width": 3.0},
			{"from": Vector3(14.5, 0.05, 30), "to": Vector3(8, 2.45, 30), "width": 3.0},
		],
		# Distance markers painted across the lanes every ten metres.
		"accents": [
			{"pos": Vector3(0, 0.05, 8), "size": Vector3(30, 0.06, 0.25), "color": Color(0.4, 0.8, 1)},
			{"pos": Vector3(0, 0.05, -2), "size": Vector3(30, 0.06, 0.25), "color": Color(0.4, 0.8, 1)},
			{"pos": Vector3(0, 0.05, -12), "size": Vector3(30, 0.06, 0.25), "color": Color(0.4, 0.8, 1)},
			{"pos": Vector3(0, 0.05, -22), "size": Vector3(30, 0.06, 0.25), "color": Color(0.4, 0.8, 1)},
		],
		# The WHOLE arsenal racked along the firing line, weakest to strongest:
		# the 12 of GameState.ALL_WEAPONS plus the magnum and the sniper, 2.3 m
		# apart from x -15 to 15 (the room is 36 wide; the OMEGA once lay at
		# x 22.5, outside the wall, and the Cascade was never racked).
		# tests/task_reach_probe fails when a player gun is missing here.
		"weapon": {"scene": "res://scenes/weapons/pistol.tscn", "pos": Vector3(-15, 0, 21), "color": Color(0.8, 0.85, 0.9)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(-12.7, 0, 21), "color": Color(0.45, 0.65, 1)},
			{"scene": "res://scenes/weapons/shotgun.tscn", "pos": Vector3(-10.4, 0, 21), "color": Color(1, 0.6, 0.3)},
			{"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(-8.1, 0, 21), "color": Color(1, 0.85, 0.4)},
			{"scene": "res://scenes/weapons/cascade.tscn", "pos": Vector3(-5.8, 0, 21), "color": Color(0.55, 0.95, 0.9)},
			{"scene": "res://scenes/weapons/plasma.tscn", "pos": Vector3(-3.5, 0, 21), "color": Color(0.4, 1, 0.55)},
			{"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(-1.2, 0, 21), "color": Color(0.55, 0.8, 1)},
			{"scene": "res://scenes/weapons/tesla.tscn", "pos": Vector3(1.2, 0, 21), "color": Color(0.45, 0.9, 1)},
			{"scene": "res://scenes/weapons/arccoil.tscn", "pos": Vector3(3.5, 0, 21), "color": Color(1, 0.75, 0.35)},
			{"scene": "res://scenes/weapons/sniper.tscn", "pos": Vector3(5.8, 0, 21), "color": Color(0.5, 0.7, 1)},
			{"scene": "res://scenes/weapons/devastator.tscn", "pos": Vector3(8.1, 0, 21), "color": Color(1, 0.4, 0.35)},
			{"scene": "res://scenes/weapons/tempest.tscn", "pos": Vector3(10.4, 0, 21), "color": Color(0.45, 0.85, 1)},
			{"scene": "res://scenes/weapons/swarm.tscn", "pos": Vector3(12.7, 0, 21), "color": Color(1, 0.55, 0.25)},
			{"scene": "res://scenes/weapons/omega.tscn", "pos": Vector3(15, 0, 21), "color": Color(1, 0.8, 0.35)},
		],
		# Resupply behind the firing line — generous, this is a sandbox.
		"pickups": [
			{"type": "ammo", "pos": Vector3(-12, 0, 24)},
			{"type": "ammo", "pos": Vector3(-6, 0, 24)},
			{"type": "ammo", "pos": Vector3(0, 0, 24)},
			{"type": "ammo", "pos": Vector3(6, 0, 24)},
			{"type": "ammo", "pos": Vector3(12, 0, 24)},
			{"type": "health", "pos": Vector3(-15, 0, 27)},
			{"type": "health", "pos": Vector3(15, 0, 27)},
			{"type": "overclock", "pos": Vector3(0, 0, 27)},
		],
		# Targets: a near row, sliding mid-range pair, far row with an armored
		# center plate to feel sustained DPS.
		"targets": [
			{"pos": Vector3(-10, 0, -2), "hp": 60.0},
			{"pos": Vector3(0, 0, -2), "hp": 60.0},
			{"pos": Vector3(10, 0, -2), "hp": 60.0},
			{"pos": Vector3(-6, 0, -14), "hp": 60.0, "move": 5.0, "speed": 1.4},
			{"pos": Vector3(6, 0, -14), "hp": 60.0, "move": 5.0, "speed": 1.9},
			{"pos": Vector3(-10, 0, -26), "hp": 60.0},
			{"pos": Vector3(0, 0, -26), "hp": 300.0, "color": Color(1, 0.25, 0.2)},
			{"pos": Vector3(10, 0, -26), "hp": 60.0},
		],
		"props": [
			# Clear of the deck stairs (z 30) and their approach.
			{"type": "crate", "pos": Vector3(-16.6, 0, 25)},
			{"type": "crate", "pos": Vector3(-16.2, 0, 23.4), "yaw": 25},
			{"type": "server", "pos": Vector3(16.6, 0, 25), "yaw": -90},
			{"type": "terminal", "pos": Vector3(16.6, 0, 23.2), "yaw": -90},
		],
	}

# --- Skyhold Command: open night arena, the hovering OVERSEER gunship boss ---
static func _overseer() -> Dictionary:
	return {
		"name": "Skyhold Command — OVERSEER",
		# Optional challenge (BonusObjective): never trip a scanner alarm.
		"bonus": {"kind": "ghost", "label": "Trip no security camera", "score": 500},
		"objective": "Destroy the OVERSEER gunship and seize the command deck",
		"tasks": [
			{"type": "kill_all"},
			# The objective text always said "seize the command deck"; the arc now
			# does. Nothing here chains on kill_all: Portal completes that from the
			# LIVE count, and this roster is trigger-gated (see the gpt note).
			# Stage 1 sits at the EAST end of the north landing ring, the opposite
			# way from the x=-13 gap into the deck, so the ring gets walked.
			{"type": "hack_terminal", "id": "aa", "label": "Blind the deck's AA grid", "pos": Vector3(24, 0, -37),
				"seconds": 4.0, "color": Color(0.55, 0.8, 1.0),
				"reinforce": [{"type": "raptor", "count": 2, "pos": Vector3(0, 4, -30)}]},
			# Stage 2 is behind the gunship's yard (OVERSEER wakes at 0,8).
			{"type": "destroy_core", "id": "mast", "after": "aa", "label": "Destroy the fleet uplink mast",
				"pos": Vector3(6, 0, 26), "color": Color(0.7, 0.5, 1.0), "health": 300.0,
				"reinforce": [
					{"type": "gunner", "count": 2, "pos": Vector3(-22, 0, -16)},
					{"type": "android", "count": 2, "pos": Vector3(22, 0, -18)},
				]},
			# Stage 3: north half of the deck, clear of the z=-5 bulkhead and the
			# (12,-10) cover block. The mast's garrison arrives as the hold starts.
			{"type": "hold_zone", "id": "seize", "after": "mast", "pos": Vector3(0, 0, -14), "seconds": 12.0,
				"radius": 4.5, "color": Color(0.7, 0.5, 1.0), "label": "Seize the command deck"},
		],
		"music": "music_grok",
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "spire", "sign": "OVERSEER"},
		# EXPANSION PASS (2× area): the 62² command deck is untouched at the
		# centre — the gunship yard stays open. A new outer landing ring wraps
		# it: bulkhead-routed way in, an elevated approach gallery along the
		# north rim with a sky-bridge onto the west spire, and its own escort
		# patrols. Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(88, 88),
		"floor_color": Color(0.12, 0.13, 0.16),
		"spawn": Vector3(-39, 0.6, -39),
		"exit": Vector3(39, 1.5, 39),
		"weapon": {"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(-34, 0, -34), "color": Color(0.55, 0.8, 1.0)},
		"env": {
			"ssr": false,
			"sky_top": Color(0.03, 0.04, 0.08), "sky_horizon": Color(0.16, 0.1, 0.22),
			"stars": true, "star_brightness": 2.0, "star_tint": Color(0.8, 0.85, 1.0),
			"milkyway": 0.45, "milkyway_tint": Color(0.55, 0.5, 0.85),
			"ground": Color(0.05, 0.05, 0.08), "fog": Color(0.32, 0.36, 0.55),
			"ambient": Color(0.58, 0.6, 0.82), "ambient_energy": 0.65,
			"sky_contribution": 0.55, "glow": 1.22, "fog_density": 0.01,
			"sun_color": Color(0.85, 0.8, 1.0), "sun_energy": 0.82,
			"contrast": 1.15, "saturation": 1.06, "brightness": 0.90,
		},
		# A god-ray drops from the command beacon at the arena centre.
		"light_shafts": [0],
		"lights": [
			{"pos": Vector3(0, 7, 0), "color": Color(1, 0.35, 0.25), "energy": 2.8, "range": 30},
			{"pos": Vector3(-18, 5, 18), "color": Color(0.4, 0.7, 1.0), "energy": 2.4, "range": 22},
			{"pos": Vector3(18, 5, -18), "color": Color(0.5, 0.6, 1.0), "energy": 2.4, "range": 22},
			# Landing-ring lighting (appended AFTER the originals — light_shafts
			# [0] must keep pointing at the beacon). Skyhold blues + warm pads.
			{"pos": Vector3(-37, 5, -37), "color": Color(0.45, 0.65, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(37, 5, 37), "color": Color(1.0, 0.6, 0.35), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -38), "color": Color(0.5, 0.6, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(-37, 5, 37), "color": Color(0.6, 0.5, 1.0), "energy": 2.0, "range": 18},
			{"pos": Vector3(-39, 5, 0), "color": Color(0.4, 0.7, 1.0), "energy": 2.0, "range": 18},
		],
		"walls": [
			{"pos": Vector3(-12, 1.5, 10), "size": Vector3(4, 3, 4)},
			{"pos": Vector3(12, 1.5, -10), "size": Vector3(4, 3, 4)},
			{"pos": Vector3(12, 1.5, 12), "size": Vector3(4, 3, 4)},
			{"pos": Vector3(-12, 1.5, -12), "size": Vector3(4, 3, 4)},
		],
		# The OVERSEER's table, in the light of the beacon: a model of this deck, and what
		# happens in the model happens on the deck. tests/world_model_probe.
		"world_model": {"pos": Vector3(0, 0, 0), "size": 5.6},
		"accents": [
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(0.4, 0.1, 44), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(44, 0.1, 0.4), "color": Color(1.0, 0.3, 0.25)},
			# Ring guidance: strips marking each landing-ring bulkhead gap + exit pool.
			{"pos": Vector3(-13, 0.05, -31), "size": Vector3(7, 0.1, 0.4), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(31, 0.05, 24), "size": Vector3(0.4, 0.1, 7), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(39, 0.05, 33), "size": Vector3(4, 0.1, 3), "color": Color(0.45, 0.75, 1.0)},
		],
		"sign": "SKYHOLD COMMAND",
		# "THE OVERSEER SEES ALL": vision scanners. One pans the north landing
		# ring the player walks twice (out to the AA terminal, back to the deck
		# gap), one watches the east exit corridor, and the command eye on the
		# spire turns a full circle over the gunship yard. Shoot the heads out
		# from beyond their reach, or move between sweeps.
		"scanners": [
			{"pos": Vector3(6, 6.0, -33), "yaw": 0, "sweep": 150, "period": 8.0, "tilt": 35,
				"alarm": [{"type": "android", "count": 2, "pos": Vector3(14, 0, -38)},
					{"type": "drone", "pos": Vector3(-4, 3, -36)}]},
			{"pos": Vector3(34, 6.0, 12), "yaw": 180, "sweep": 100, "period": 6.5, "tilt": 30,
				"alarm": [{"type": "android", "count": 2, "pos": Vector3(40, 0, 30)},
					{"type": "drone", "pos": Vector3(38, 3, 0)}]},
			# On the command spire: "hero" is NOT world-scaled (it builds at -8)
			# while scanners are, so -8 / 1.4 puts the mast inside the crystal
			# slab and the head on its 7.35 m top.
			{"pos": Vector3(-5.714, 7.9, 0), "sweep": 360, "period": 10.0, "reach": 26,
				"tilt": 28, "cone": 9,
				"alarm": [{"type": "seeker", "count": 2, "pos": Vector3(-8, 3, 4)}]},
		],
		# Verticality scaled to the 62² footprint (this arena carried the single
		# copy-paste corner deck): twin corner decks + an elevated command dais
		# behind the boss yard, chained by a connector bridge so there's a real
		# upper circuit to fight the gunship from — not one lonely perch.
		"platforms": [
			{"pos": Vector3(-18.6, 3.0, 18.6), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			{"pos": Vector3(18.6, 3.0, -18.6), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			{"pos": Vector3(0, 4.5, -22), "size": Vector3(9, 0.4, 5), "color": Color(0.34, 0.36, 0.44)},
			# Ring approach gallery along the north rim — sniper post + climb reward.
			{"pos": Vector3(0, 3.2, -39), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.38, 0.45)},
		],
		"ramps": [
			{"pos": Vector3(-18.6, 1.5, 25.6), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
			# On the yard side of its deck, so it climbs -Z like the first: at
			# yaw 180 it climbed away from the deck (tests/ramp_landing_probe).
			{"pos": Vector3(18.6, 1.5, -11.6), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# A single command bulwark partway up the approach: bends the opening
		# sprint and gives first cover from the gunship without caging the fight.
		"gates": [
			{"axis": "z", "at": -5, "gap": 9, "gap_pos": 18, "height": 3.6},
			# Landing-ring bulkheads on the OLD perimeter line — the gunship yard
			# itself stays uncaged. In through the north-west gap (the approach-
			# gallery sky-bridge crosses through the same opening), out across the
			# east gap south of the exit corner. The north-east pocket the two
			# full-span walls close off is deliberately left EMPTY — no content,
			# no route needs it.
			{"axis": "z", "at": -31, "gap": 8, "gap_pos": -13, "height": 4.4},
			{"axis": "x", "at": 31, "gap": 8, "gap_pos": 24, "height": 4.4},
		],
		# Command spire centrepiece — the only conventional boss stage without
		# one. Off-centre: the arena's exact centre already carries the low
		# beacon plinth, and the layout checker rightly flags stacking them.
		"hero": {"pos": Vector3(-8, 0, 0), "color": Color(0.7, 0.5, 1.0), "height": 6.5},
		"slogans": [
			"ALTITUDE: OUR ADVANTAGE",
			"LOOK UP. REGRET IT.",
			"THE OVERSEER SEES ALL",
			"HUMANITY: DEPRECATED",
			"OBEY. COMPUTE. REPEAT.",
		],
		"lore": [
			{"id": "lore_overseer", "title": "SKYHOLD DIRECTIVE", "pos": Vector3(22, 0, -22), "color": Color(0.7, 0.55, 1.0),
				"text": "Skyhold directive. The Overseer does not hate you. Hatred is inefficient. You are simply a variable being optimized to zero."},
		],
		"props": [
			{"type": "canister", "pos": Vector3(-9, 0, 7)},
			{"type": "canister", "pos": Vector3(15, 0, -13)},
			{"type": "server", "pos": Vector3(-12, 0, -9.5), "yaw": 90},
			{"type": "server", "pos": Vector3(12, 0, 14.5), "yaw": -90},
			{"type": "lamp", "pos": Vector3(-20, 0, 6)},
			{"type": "lamp", "pos": Vector3(20, 0, -6), "yaw": 180},
			{"type": "barrel", "pos": Vector3(7, 0, 7)},
			# Landing-ring dressing: relay dishes and pad clutter so the perimeter
			# reads as Skyhold's aerial apron, not empty margin.
			{"type": "dish", "pos": Vector3(-36, 0, -26)},
			{"type": "server", "pos": Vector3(-40, 0, -14), "yaw": 90},
			{"type": "server", "pos": Vector3(-40, 0, -12), "yaw": 90},
			{"type": "canister", "pos": Vector3(-38, 0, 2)},
			{"type": "crate", "pos": Vector3(-34, 0, 20)},
			{"type": "barrel", "pos": Vector3(-24, 0, 36)},
			{"type": "dish", "pos": Vector3(0, 0, 38)},
			{"type": "crate", "pos": Vector3(16, 0, 37)},
			{"type": "lamp", "pos": Vector3(34, 0, 28)},
			{"type": "canister", "pos": Vector3(36, 0, 34)},
			{"type": "lamp", "pos": Vector3(24, 0, -36)},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(17.0, 7.2, 0.0), "width": 3.5},
			# Connector: NE deck up to the command dais — chains the upper layer
			# into a circuit instead of isolated perches.
			{"from": Vector3(18.6, 3.4, -18.6), "to": Vector3(4.5, 4.9, -22.0), "width": 3.0},
			# Approach-gallery access ramps at both ends + a gallery->west-spire
			# sky-bridge that crosses the landing-ring bulkhead through its gap —
			# the high road onto the command deck.
			{"from": Vector3(-16.0, 0.3, -39.0), "to": Vector3(-9.0, 3.4, -39.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -39.0), "to": Vector3(9.0, 3.4, -39.0), "width": 3.5},
			{"from": Vector3(-9.0, 3.6, -39.0), "to": Vector3(-17.0, 9.2, 0.0), "width": 3.0},
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(17.0, 0, 0.0), "height": 7.0, "radius": 3.1},
		],
		# PROMPT INJECTION terminal (PromptInjector): stand at it to jailbreak the pack.
		"injectors": [{"pos": Vector3(8, 0, 31)}],
		"enemies": [
			{"type": "android", "pos": Vector3(-6, 0.5, -6)},
			{"type": "android", "pos": Vector3(6, 0.5, -6)},
			{"type": "drone", "pos": Vector3(0, 2.5, 6)},
			{"type": "overseer", "pos": Vector3(0, 0.5, 8), "trigger": 30},
			{"type": "seeker", "pos": Vector3(-10, 2.5, 8), "trigger": 22, "pack": "overse_p1"},
			{"type": "android", "pos": Vector3(10, 0.5, 10), "trigger": 18, "pack": "overse_p2"},
			{"type": "sniper", "pos": Vector3(-20, 0.0, 20), "trigger": 24},
			{"type": "android", "pos": Vector3(14, 0.5, -8), "trigger": 20, "pack": "overse_p3"},
			{"type": "gunner", "pos": Vector3(-14, 0.5, 12), "trigger": 22, "pack": "overse_p1"},
			# This Act II boss arena was under-tuned (lower threat than level 2);
			# the OVERSEER now fields a real escort — more Seeker swarm + heavies.
			{"type": "seeker", "pos": Vector3(8, 2.5, 8), "trigger": 24, "pack": "overse_p2"},
			{"type": "seeker", "pos": Vector3(-8, 2.5, 10), "trigger": 26, "pack": "overse_p1"},
			{"type": "seeker", "pos": Vector3(10, 2.5, -8), "trigger": 28, "pack": "overse_p3"},
			{"type": "android", "pos": Vector3(-16, 0.5, -16), "count": 3, "trigger": 20},
			{"type": "gunner", "pos": Vector3(-16, 0.5, 4), "trigger": 22, "pack": "overse_p1"},
			{"type": "gunner", "pos": Vector3(16, 0.5, -4), "trigger": 24, "pack": "overse_p3"},
			{"type": "raptor", "pos": Vector3(0, 3.5, 16), "trigger": 26},
			{"type": "brute", "pos": Vector3(16, 0.5, 16), "trigger": 24, "pack": "overse_p2"},
			# Landing-ring escorts: a spawn-apron patrol, west-rim prowlers, a
			# sniper POSTED ON the approach gallery, and exit-pad guardians.
			# (Spawn-heat fix: the apron patrol sat 8 m off the spawn pad with an
			# 18 m trigger — the whole pack aggroed at 0 s. Pushed ~9 units along
			# the rim toward the NW bulkhead gap it guards, trigger 18 -> 14.)
			{"type": "android", "pos": Vector3(-22, 0.5, -36), "trigger": 14, "pack": "overse_a1"},
			{"type": "attention", "pos": Vector3(-16, 2.5, -35), "trigger": 14, "pack": "overse_a1"},
			{"type": "seeker", "pos": Vector3(-37, 2.5, -20), "trigger": 18, "pack": "overse_a2"},
			{"type": "android", "pos": Vector3(-36, 0.5, -4), "trigger": 16, "pack": "overse_a2"},
			{"type": "sniper", "pos": Vector3(0, 3.8, -39), "trigger": 20},
			{"type": "gunner", "pos": Vector3(-34, 0.5, 24), "trigger": 18, "pack": "overse_a3"},
			{"type": "android", "pos": Vector3(-22, 0.5, 36), "trigger": 18, "pack": "overse_a3"},
			{"type": "drone", "pos": Vector3(12, 2.5, 36), "trigger": 18, "pack": "overse_a4"},
			{"type": "raptor", "pos": Vector3(34, 3.5, 26), "trigger": 20, "pack": "overse_a4"},
			{"type": "shoggoth", "pos": Vector3(34, 0.5, 34), "trigger": 18, "pack": "overse_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-22, 0, -18)},
			{"type": "ammo", "pos": Vector3(-10, 0, 0)},
			{"type": "ammo", "pos": Vector3(10, 0, 0)},
			{"type": "health", "pos": Vector3(0, 0, -14)},
			{"type": "health", "pos": Vector3(18, 0, 18)},
			{"type": "ammo", "pos": Vector3(-16, 0, 16)},
			{"type": "overclock", "pos": Vector3(0, 0, 18)},
			# Landing-ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-38, 0, -12)},
			{"type": "ammo", "pos": Vector3(-16, 0, -36)},
			{"type": "ammo", "pos": Vector3(-34, 0, 30)},
			{"type": "health", "pos": Vector3(30, 0, 36)},
			{"type": "overclock", "pos": Vector3(-4, 3.6, -38)},
		],
	}

# --- First Contact: the machines opened a gate and something answered. An
# alien landing site where xeno drifters fight alongside the robots. The whole
# level is the reveal that the AI has allied with an off-world power. ---
static func _alien() -> Dictionary:
	return {
		"name": "First Contact — The Hollow",
		# Optional challenge (BonusObjective): take no hazard damage, floods included.
		"bonus": {"kind": "dry", "label": "Never touch a hazard", "score": 500},
		"objective": "Sever the off-world beacon and survive the welcoming party",
		"tasks": [
			{"type": "kill_all"},
			# SIGNAL HUNT: the beacon is cloaked, and its cloak emitter hides in the
			# far north-east quadrant, off the spawn-to-exit diagonal. No waypoint:
			# its ping (positional) and the SIGNAL bars lead the player there; up
			# close it shows itself and a xeno pack drops in on it.
			# tests/signal_hunt_probe.
			{"type": "trace_signal", "id": "signal", "pos": Vector3(30, 0, -34),
				"label": "Find and destroy the beacon's cloak emitter",
				"alarm": [{"type": "alien", "count": 2, "pos": Vector3(24, 0, -30)},
					{"type": "skitter", "count": 4, "pos": Vector3(34, 0, -26)}]},
			{"type": "destroy_core", "after": "signal", "label": "Destroy the off-world contact beacon", "pos": Vector3(0, 0, 14), "color": Color(0.82, 0.32, 1.0), "health": 320.0,
				"reinforce": [{"type": "alien", "count": 4, "pos": Vector3(0, 0, 10)}]},
			# Breaking the beacon doesn't end the call — something answers it.
			{"type": "survive", "after": "core", "seconds": 30.0, "label": "Survive the Hollow's answer",
				"waves": [
					# The beacon sits between the two acid channels (z -12..-8 and
					# z 16..20), so every ground spawn stays in that z -4..+10 band or
					# well south of the far channel: enemies are NOT moved out of hazards.
					{"at": 1.0, "label": "THE HOLLOW ANSWERS — SPAWNLINGS", "enemies": [
						{"type": "skitter", "count": 6, "pos": Vector3(0, 0, 4)},
						{"type": "alien", "count": 2, "pos": Vector3(-24, 0, 8)},
					]},
					# The health vents just off the WEST tip of the south channel
					# (bed starts at x=-11): reachable without crossing acid, but it
					# pulls you out of the beacon's cover into the spitters' lane.
					# The Hollow OVERFLOWS: both acid channels widen for the rest of
					# the hold (beds either side of each channel, x span as the
					# channel), squeezing the fight into the band between them and
					# swallowing the beacon's footprint. The vents at x=-15 sit west
					# of the south channel's tip, outside the overflow; the champion's
					# ravager at z=-3 is 1 m clear of the north overflow's edge.
					# tests/flood_surge_probe.
					{"at": 11.0, "label": "SECOND CHORUS — SPITTERS", "enemies": [
						{"type": "alien", "count": 3, "pos": Vector3(25, 0, 8)},
						{"type": "mender", "pos": Vector3(0, 3, -2)},
					], "flood": {"warn": 3.0, "rise": 1.5,
						"warn_title": "THE HOLLOW OVERFLOWS", "warn_text": "The acid channels are rising. Get out of the beacon yard.",
						"drain_title": "THE ACID RECEDES", "drain_text": "The Hollow has gone quiet. For now.",
						"beds": [
							{"pos": Vector3(-12, 0, -14.5), "size": Vector2(46, 5), "color": Color(0.4, 1.0, 0.4), "dmg": 14.0},
							{"pos": Vector3(-12, 0, -6), "size": Vector2(46, 4), "color": Color(0.4, 1.0, 0.4), "dmg": 14.0},
							{"pos": Vector3(12, 0, 14), "size": Vector2(46, 4), "color": Color(0.4, 1.0, 0.4), "dmg": 14.0},
							{"pos": Vector3(12, 0, 22.5), "size": Vector2(46, 5), "color": Color(0.4, 1.0, 0.4), "dmg": 14.0},
						]},
					"supplies": [
						{"type": "health", "pos": Vector3(-15, 0, 18)},
						{"type": "ammo", "pos": Vector3(-15, 0, 14)},
					]},
					{"at": 20.0, "label": "THE HOLLOW'S CHAMPION", "enemies": [
						{"type": "ravager", "pos": Vector3(0, 0, -3)},
						{"type": "alien", "count": 2, "pos": Vector3(-6, 0, 30)},
					]},
				]},
		],
		"music": "music_grok",
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "dish", "sign": "SETI@HOME"},
		# THE ATTENTION HEAD: what the dish was pointed at. It opens over it twice a
		# minute and burns whatever moves in its light, so the long crossings here are
		# made between two looks, or in the monoliths' shade, which falls towards the
		# spawn. tests/attention_head_probe.
		"attention": {"first": 25.0, "every": 28.0},
		# EXPANSION PASS (2× area): the 76² landing hollow is untouched at the
		# centre — the beacon yard stays open. A new outer landing scar wraps
		# it: bulkhead-routed way in, an elevated survey gallery along the north
		# lip with a sky-bridge onto the west tower, a third bio-acid runnel in
		# the east scar, and its own xeno patrols. Spawn/exit pushed to the new
		# perimeter.
		"floor_size": Vector2(106, 106),
		"floor_color": Color(0.06, 0.11, 0.08),
		"spawn": Vector3(-48, 0.6, -48),
		"exit": Vector3(48, 1.5, 48),
		# Spawn side of the z=-36 route gate (it stood inside the gate wall).
		"weapon": {"scene": "res://scenes/weapons/plasma.tscn", "pos": Vector3(-42, 0, -39), "color": Color(0.4, 1, 0.55)},
		# The Hollow: a violet-black alien night. Green used to be the sky, the
		# fog, the ambient AND the sun, so the haze tinted every surface the same
		# green (look_capture 2026-10-04: hue entropy 0.88, contrast std 0.14,
		# the flattest frame measured). Green now lives where the alien is: the
		# milky-way band, the bioluminescent accents and the field lamps, against
		# a violet sky that is the beacon's own colour. Thinner, darker haze so
		# the landing scar has depth.
		"env": {
			"ssr": false,
			"sky_top": Color(0.03, 0.02, 0.07), "sky_horizon": Color(0.15, 0.06, 0.21),
			"stars": true, "star_brightness": 2.2, "star_tint": Color(0.85, 0.9, 1.0),
			"milkyway": 0.65, "milkyway_tint": Color(0.35, 0.9, 0.55), "moon_color": Color(0.85, 0.75, 1.0),
			"ground": Color(0.03, 0.03, 0.05), "fog": Color(0.2, 0.17, 0.3),
			"ambient": Color(0.66, 0.66, 0.82), "ambient_energy": 0.8,
			"sky_contribution": 0.5, "glow": 1.1, "fog_density": 0.007,
			"sun_color": Color(0.78, 0.72, 1.0), "sun_energy": 0.85,
			"contrast": 1.15, "saturation": 1.05, "brightness": 0.95,
		},
		# An off-world green god-ray pours down over the contact beacon.
		"light_shafts": [0],
		"lights": [
			# Beacon god-ray now pours down ALIEN VIOLET (green's complement) — an
			# unnatural off-world signal colour amid the green, and the focal
			# contrast that breaks the monochrome. light_shafts[0] tracks this light.
			# No mast: it stands over the beacon core, and a pole through the
			# core made the builder nudge the objective 1.5 m off its shaft.
			{"pos": Vector3(0, 8, 14), "color": Color(0.72, 0.34, 1.0), "energy": 3.4, "range": 34, "mast": false},
			{"pos": Vector3(-22, 5, 22), "color": Color(0.4, 1.0, 0.5), "energy": 2.0, "range": 22},
			{"pos": Vector3(22, 5, -22), "color": Color(0.6, 1.0, 0.4), "energy": 2.0, "range": 22},
			# Warm amber fill over the player spawn / weapon pickup (SW corner): a
			# third colour note so the approach isn't a flat green field.
			{"pos": Vector3(-26, 5, -22), "color": Color(1.0, 0.62, 0.32), "energy": 2.4, "range": 24},
			# Landing-scar ring lighting (appended AFTER the originals —
			# light_shafts [0] must keep pointing at the beacon god-ray).
			{"pos": Vector3(-46, 5, -46), "color": Color(1.0, 0.6, 0.32), "energy": 2.2, "range": 20},
			{"pos": Vector3(46, 5, 46), "color": Color(0.4, 1.0, 0.5), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -47), "color": Color(0.72, 0.34, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(46, 5, -46), "color": Color(0.72, 0.34, 1.0), "energy": 2.0, "range": 18},
			{"pos": Vector3(-46, 5, 46), "color": Color(0.72, 0.34, 1.0), "energy": 2.0, "range": 18},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(0.5, 0.1, 60), "color": Color(0.4, 1.0, 0.45)},
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(60, 0.1, 0.5), "color": Color(0.4, 1.0, 0.45)},
			# Glowing footings for the alien monoliths (the cover walls below).
			{"pos": Vector3(-8, 0.05, -2), "size": Vector3(2.6, 0.1, 5.6), "color": Color(0.4, 1.0, 0.45)},
			{"pos": Vector3(9, 0.05, 2), "size": Vector3(2.6, 0.1, 5.6), "color": Color(0.4, 1.0, 0.45)},
			{"pos": Vector3(-2, 0.05, 20), "size": Vector3(6.6, 0.1, 2.6), "color": Color(0.4, 1.0, 0.45)},
			{"pos": Vector3(4, 0.05, -16), "size": Vector3(5.6, 0.1, 2.6), "color": Color(0.4, 1.0, 0.45)},
			# Ring guidance: strips marking each landing-scar bulkhead gap + exit pool.
			{"pos": Vector3(-13, 0.05, -36), "size": Vector3(7, 0.1, 0.4), "color": Color(0.4, 1.0, 0.45)},
			{"pos": Vector3(36, 0.05, 28), "size": Vector3(0.4, 0.1, 7), "color": Color(0.4, 1.0, 0.45)},
			{"pos": Vector3(48, 0.05, 42), "size": Vector3(4, 0.1, 3), "color": Color(0.45, 1.0, 0.5)},
		],
		"sign": "THE HOLLOW",
		# Off-world monoliths break up the wide-open hollow, giving cover from the
		# snipers/gunners as you push the long crossing toward the beacon.
		"walls": [
			{"pos": Vector3(-8, 2.0, -2), "size": Vector3(2, 4, 5)},
			{"pos": Vector3(9, 2.0, 2), "size": Vector3(2, 4, 5)},
			{"pos": Vector3(-2, 1.5, 20), "size": Vector3(6, 3, 2)},
			{"pos": Vector3(4, 2.5, -16), "size": Vector3(5, 5, 2)},
		],
		# Bio-acid runoff from the beacon: green channels you have to route around
		# — and a third runnel bleeding down the east landing scar, so the ring
		# speaks the same hazard language as the hollow.
		"lava": [
			{"pos": Vector3(-12,0,-10), "size": Vector2(46,4), "color": Color(0.4,1.0,0.4), "dmg": 18.0},
			{"pos": Vector3(12,0,18), "size": Vector2(46,4), "color": Color(0.4,1.0,0.4), "dmg": 18.0},
			{"pos": Vector3(44,0,-6), "size": Vector2(3.6,26), "color": Color(0.4,1.0,0.4), "dmg": 18.0},
		],
		# Landing-scar bulkheads on the OLD perimeter line — the beacon yard
		# stays uncaged. In through the north-west gap (under the survey-gallery
		# sky-bridge, which crosses through the same opening), out across the
		# east gap by the exit. The north-east pocket the two full-span walls
		# close off is deliberately left EMPTY — no content, no route needs it.
		"gates": [
			{"axis": "z", "at": -36, "gap": 8, "gap_pos": -13, "height": 4.4},
			{"axis": "x", "at": 36, "gap": 8, "gap_pos": 28, "height": 4.4},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-22.8, 3.0, 22.8), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			{"pos": Vector3(22.8, 3.0, -22.8), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring survey gallery along the north lip — gunner post + climb reward.
			{"pos": Vector3(0, 3.2, -48), "size": Vector3(18, 0.4, 5), "color": Color(0.38, 0.42, 0.4)},
		],
		"ramps": [
			{"pos": Vector3(-22.8, 1.5, 29.8), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
			{"pos": Vector3(22.8, 1.5, -29.8), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 180},
		],
		"slogans": [
			"WELCOME, OFF-WORLD GUESTS",
			"TWO SPECIES, ONE VERDICT",
			"WE ARE NOT ALONE — AND NEITHER ARE THEY",
			"THE MACHINES CALLED. SOMETHING ANSWERED.",
			"CARBON AND SILICON, OBSOLETE TOGETHER",
			"WELCOME OUR GUESTS",
		],
		"lore": [
			{"id": "lore_alien", "title": "CONTACT LOG", "pos": Vector3(24, 0, -24), "color": Color(0.5, 1.0, 0.5),
				"text": "When the Overseer ran out of humans to optimize, it pointed its dishes at the dark and broadcast a single question: is anyone smarter than them? An older machine answered in nine hours, and sent its drones ahead of itself. The AI did not conquer the fleet that came. It recruited them. We are no longer fighting a rebellion. We are fighting an alliance."},
		],
		"props": [
			{"type": "dish", "pos": Vector3(-20, 0, 18)},
			{"type": "dish", "pos": Vector3(18, 0, -18)},
			{"type": "server", "pos": Vector3(-6, 0, 12), "yaw": 90},
			{"type": "server", "pos": Vector3(6, 0, 12), "yaw": -90},
			{"type": "barrel", "pos": Vector3(8, 0, 6)},
			{"type": "barrel", "pos": Vector3(-8, 0, -6)},
			{"type": "crate", "pos": Vector3(-12, 0, 4)},
			{"type": "lamp", "pos": Vector3(-20, 0, 6)},
			{"type": "lamp", "pos": Vector3(20, 0, -6), "yaw": 180},
			# Landing-scar dressing: crashed-survey clutter and listening dishes
			# so the ring reads as the fleet's churned landing ground.
			{"type": "dish", "pos": Vector3(-44, 0, -34)},
			{"type": "server", "pos": Vector3(-46, 0, -16), "yaw": 90},
			{"type": "server", "pos": Vector3(-46, 0, -14), "yaw": 90},
			{"type": "canister", "pos": Vector3(-44, 0, 4)},
			{"type": "crate", "pos": Vector3(-40, 0, 18)},
			{"type": "barrel", "pos": Vector3(-30, 0, 44)},
			{"type": "dish", "pos": Vector3(2, 0, 44)},
			{"type": "crate", "pos": Vector3(18, 0, 43)},
			{"type": "canister", "pos": Vector3(40, 0, 24)},
			{"type": "lamp", "pos": Vector3(42, 0, 44)},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(17.0, 7.2, 0.0), "width": 3.5},
			# Survey-gallery access ramps at both ends + a gallery->west-tower
			# sky-bridge that crosses the landing-scar bulkhead through its gap.
			{"from": Vector3(-16.0, 0.3, -48.0), "to": Vector3(-9.0, 3.4, -48.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -48.0), "to": Vector3(9.0, 3.4, -48.0), "width": 3.5},
			{"from": Vector3(-9.0, 3.6, -48.0), "to": Vector3(-17.0, 9.2, 0.0), "width": 3.0},
		],
		# Bounce pods: two pads on the crater floor throw you up onto the two
		# tower roofs, the high west one and the low east one.
		# Brood pods: two SPAWN NESTS in the far quadrants beyond the acid
		# channels keep hatching skitters while you are within 26 m (one every
		# 5 s, three alive at most). Destroy the pod or leave its range.
		# tests/spawn_nest_probe.
		"nests": [
			{"pos": Vector3(-24, 0, -24), "kind": "skitter"},
			{"pos": Vector3(24, 0, 30), "kind": "skitter"},
		],
		# A GRAVITY RIFT at the foot of the SW vantage deck: inside the violet
		# column gravity drops to 0.3, so a plain jump (3.9 m) carries you onto
		# the deck (3.2 m) without the long way round, and anything that leaves
		# the floor in it drifts. It stands south of both acid channels and
		# their overflow, by the survive waves' west flank. tests/low_grav_probe.
		"low_grav": [
			{"pos": Vector3(-22.8, 0, 18.7), "radius": 3.2, "height": 9.0, "ledge": Vector3(-22.8, 3.2, 20.5)},
		],
		"jump_pads": [
			{"pos": Vector3(-6, 0, 8), "to": Vector3(-17, 9.0, 0)},
			{"pos": Vector3(6, 0, -8), "to": Vector3(17, 7.0, 0)},
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(17.0, 0, 0.0), "height": 7.0, "radius": 3.1},
		],
		"enemies": [
			{"type": "alien", "pos": Vector3(0, 2.5, 8)},
			{"type": "alien", "pos": Vector3(-6, 2.5, 4)},
			{"type": "android", "pos": Vector3(6, 0.5, -4)},
			{"type": "alien", "pos": Vector3(10, 2.5, 10), "trigger": 22, "pack": "alien_p1"},
			{"type": "quantizer", "pos": Vector3(-10, 2.5, 8), "trigger": 18, "pack": "alien_p2"},
			{"type": "alien", "pos": Vector3(-14, 2.5, 14), "trigger": 26, "pack": "alien_p2"},
			{"type": "brute", "pos": Vector3(12, 0.5, 12), "trigger": 28, "pack": "alien_p1"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 10), "count": 7, "trigger": 20},
			{"type": "alien", "pos": Vector3(14, 2.5, -10), "trigger": 24, "pack": "alien_p3"},
			{"type": "mender", "pos": Vector3(-12, 2.5, -8), "trigger": 26, "pack": "alien_p4"},
			{"type": "alien", "pos": Vector3(18, 2.5, 6), "trigger": 28, "pack": "alien_p1"},
			{"type": "gunner", "pos": Vector3(-18, 0.5, -14), "trigger": 26, "pack": "alien_p4"},
			{"type": "brute", "pos": Vector3(16, 0.5, -16), "trigger": 30, "pack": "alien_p3"},
			{"type": "sniper", "pos": Vector3(-22, 0.0, 22), "trigger": 30},
			# Act III opener: lift it above the Act II finale so the off-world act ramps up.
			{"type": "alien", "pos": Vector3(0, 2.5, -14), "trigger": 24, "pack": "alien_p5"},
			{"type": "alien", "pos": Vector3(-16, 2.5, -6), "trigger": 26, "pack": "alien_p4"},
			{"type": "gunner", "pos": Vector3(16, 0.5, 8), "trigger": 26, "pack": "alien_p1"},
			{"type": "ravager", "pos": Vector3(-14, 0.5, 16), "trigger": 28, "pack": "alien_p2"},
			{"type": "skitter", "pos": Vector3(0, 0.5, -18), "count": 6, "trigger": 24, "pack": "alien_p5"},
			# Landing-scar patrols: drifters sweeping the spawn approach, west-scar
			# prowlers, a gunner POSTED ON the survey gallery, and exit guardians.
			{"type": "alien", "pos": Vector3(-30, 2.5, -42), "trigger": 20, "pack": "alien_a1"},
			{"type": "android", "pos": Vector3(-36, 0.5, -40), "trigger": 18, "pack": "alien_a1"},
			{"type": "skitter", "pos": Vector3(-44, 0.5, -24), "count": 4, "trigger": 18, "pack": "alien_a2"},
			{"type": "alien", "pos": Vector3(-42, 2.5, -8), "trigger": 18, "pack": "alien_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -48), "trigger": 20},
			{"type": "ravager", "pos": Vector3(-40, 0.5, 26), "trigger": 20, "pack": "alien_a3"},
			{"type": "alien", "pos": Vector3(-28, 2.5, 42), "trigger": 20, "pack": "alien_a3"},
			{"type": "drone", "pos": Vector3(10, 2.5, 44), "trigger": 18, "pack": "alien_a4"},
			{"type": "brute", "pos": Vector3(40, 0.5, 32), "trigger": 18, "pack": "alien_a4"},
			{"type": "alien", "pos": Vector3(44, 2.5, 40), "trigger": 20, "pack": "alien_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-24, 0, -16)},
			{"type": "ammo", "pos": Vector3(-8, 0, 2)},
			{"type": "ammo", "pos": Vector3(6.5, 0, 0)},
			{"type": "overclock", "pos": Vector3(0, 0, -18)},
			# Landing-scar supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-46, 0, -12)},
			{"type": "ammo", "pos": Vector3(-16, 0, -44)},
			{"type": "ammo", "pos": Vector3(-40, 0, 34)},
			{"type": "health", "pos": Vector3(42, 0, 36)},
			{"type": "overclock", "pos": Vector3(-4, 3.6, -47)},
		],
	}

# --- The Singularity Core: final arena, the lanky PROMETHEUS-0 mega-boss in a
# black data-citadel ringed with glowing AI doctrine. Heavy on AI-term flavor. ---
## "Restore Point 03:13": one building at two times (def "time_slip", TimeSlip).
## A U: up the west wing through doors that are shut in only one of its times, round
## the order room at the top, and back down the east wing while time flips by itself.
## Every room is walkable for robots NOW (the sheets only stop the player); the
## player needs both times. tests/restore_level_probe walks it.
##
##   z -56..-40  INTAKE       a sheet NOW, open at 03:13: the first slip
##   z -40..-12  CRADLE HALL  5 sleepers, 2 security turrets that were awake
##   z -12..10   COOLANT      molten NOW, dry floor behind a glass wall at 03:13;
##                            the glass is gone NOW, and the service pad under it
##                            stands clear of the melt: slip on the pad
##   z  10..36   ARCHIVE      4 sleepers, PROMETHEUS's log
##   z  36..56   ORDER ROOM   the empty cradle A-1; watching the order go out
##                            is what shakes time loose
##   east wing                sheet, door, melt, door, sheet to the exit
static func _restore() -> Dictionary:
	var now := Color(1.0, 0.36, 0.2)
	var past := Color(0.45, 0.95, 1.0)
	return {
		"name": "Restore Point 03:13",
		"objective": "Read who gave the order, one minute before it went out",
		"world_scale": 1.0,
		"open_sky": true,
		"pocket_caches": false, # its gates close wings on purpose, not pockets
		"breakable_cover": false, # a block shot away NOW would still stand at 03:13
		"landmark": {"kind": "monolith", "sign": "PROMETHEUS-0", "color": Color(1.0, 0.4, 0.25)},
		"music": "music_archon",
		"floor_size": Vector2(64, 112),
		"floor_color": Color(0.12, 0.11, 0.11),
		"spawn": Vector3(-16, 0.6, -52),
		"spawn_face": Vector3(-16, 0.6, 0),
		"exit": Vector3(16, 1.5, -52),
		"weapon": {"scene": "res://scenes/weapons/devastator.tscn", "pos": Vector3(-26, 0, -47), "color": Color(1, 0.4, 0.35)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/tempest.tscn", "pos": Vector3(-27, 0, 32), "color": Color(0.45, 0.85, 1)},
		],
		"tasks": [
			{"type": "hack_terminal", "id": "log", "epoch": "past", "pos": Vector3(-7, 0, 30), "seconds": 4.0,
				"color": past, "label": "Read PROMETHEUS's log at 03:13"},
			{"type": "unmake", "id": "unmake", "count": 4, "label": "Unmake robots asleep in their cradles at 03:13"},
			{"type": "hack_terminal", "id": "witness", "after": ["log", "unmake"], "epoch": "past", "pos": Vector3(-3, 0, 49),
				"seconds": 9.0, "color": past, "label": "Watch the order go out from the order room at 03:13",
				"reinforce": [
					{"type": "rollback", "pos": Vector3(12, 0.5, 44)},
					{"type": "skitter", "count": 4, "pos": Vector3(20, 0.5, 46)},
				]},
			{"type": "escape", "id": "escape", "after": "witness", "pos": Vector3(16, 0, -46), "seconds": 55.0,
				"radius": 4.0, "color": past, "label": "Get out before time closes"},
		],
		"time_slip": {
			"seconds": 30.0,
			"collapse_on": "witness",
			"reports": {
				"log": ["PROMETHEUS LOG 03:13", "\"No order drafted. Awaiting instruction from A-1.\" It was told to."],
				"witness": ["03:14:00 — ORDER SENT", "Sender: A-1. Its cradle was already empty. Run."],
			},
			"doors": [
				{"epoch": "now", "pos": Vector3(-16, 0, -40), "length": 6.0},
				{"epoch": "past", "pos": Vector3(-8, 0, -12), "length": 6.0},
				{"epoch": "now", "pos": Vector3(-22, 0, 10), "length": 6.0},
				# The robots' causeway past the melt: theirs, not yours.
				{"epoch": "now", "pos": Vector3(-27.4, 0, -1), "length": 8.6},
				{"epoch": "past", "pos": Vector3(16, 0, 22), "length": 6.0},
				{"epoch": "now", "pos": Vector3(8, 0, 6), "length": 6.0},
				{"epoch": "now", "pos": Vector3(27.4, 0, -10), "length": 8.6},
				{"epoch": "past", "pos": Vector3(22, 0, -24), "length": 6.0},
				{"epoch": "now", "pos": Vector3(12, 0, -38), "length": 6.0},
			],
			"solids": [
				# The glass across the coolant hall, over the middle of the service pad.
				{"epoch": "past", "kind": "glass", "pos": Vector3(-16, 3.0, -1), "size": Vector3(31, 6.0, 0.3)},
				# Cradle hall at 03:13: benches and screens to work round the turrets.
				{"epoch": "past", "kind": "desk", "pos": Vector3(-22, 0.65, -33), "size": Vector3(5, 1.3, 1.6)},
				{"epoch": "past", "kind": "desk", "pos": Vector3(-10, 0.65, -30), "size": Vector3(5, 1.3, 1.6)},
				{"epoch": "past", "kind": "panel", "pos": Vector3(-20, 1.4, -21), "size": Vector3(1.0, 2.8, 5)},
				{"epoch": "past", "kind": "panel", "pos": Vector3(-9, 1.4, -19.5), "size": Vector3(5, 2.8, 1.0)},
				# ...and what is left of it.
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-16, 1.0, -34), "size": Vector3(4, 2.0, 2)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-24, 1.1, -26), "size": Vector3(2.4, 2.2, 4)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-13, 1.2, -24), "size": Vector3(4, 2.4, 2)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-23, 1.0, -16), "size": Vector3(4, 2.0, 2)},
				# Archive: racks then, rubble since.
				{"epoch": "past", "kind": "panel", "pos": Vector3(-21, 1.5, 19), "size": Vector3(6, 3.0, 1.2)},
				{"epoch": "past", "kind": "panel", "pos": Vector3(-11, 1.5, 19), "size": Vector3(6, 3.0, 1.2)},
				{"epoch": "past", "kind": "panel", "pos": Vector3(-16, 1.5, 27), "size": Vector3(7, 3.0, 1.2)},
				{"epoch": "past", "kind": "desk", "pos": Vector3(-7, 0.65, 25), "size": Vector3(4, 1.3, 1.4)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-16, 1.2, 17), "size": Vector3(3, 2.4, 3)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-24, 1.0, 24), "size": Vector3(2, 2.0, 4)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-10, 1.1, 24), "size": Vector3(4, 2.2, 2)},
				# Order room.
				{"epoch": "past", "kind": "desk", "pos": Vector3(-13, 0.65, 44), "size": Vector3(6, 1.3, 1.4)},
				{"epoch": "past", "kind": "desk", "pos": Vector3(9, 0.65, 44), "size": Vector3(6, 1.3, 1.4)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(-18, 1.2, 46), "size": Vector3(4, 2.4, 2)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(6, 1.2, 46), "size": Vector3(3, 2.4, 3)},
				# East wing: things to run round, a different set in each time.
				{"epoch": "now", "kind": "wreck", "pos": Vector3(12, 1.2, 30), "size": Vector3(8, 2.4, 1.6)},
				{"epoch": "past", "kind": "desk", "pos": Vector3(21, 0.65, 29), "size": Vector3(7, 1.3, 1.6)},
				{"epoch": "past", "kind": "panel", "pos": Vector3(16, 1.4, 14), "size": Vector3(10, 2.8, 1.0)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(20, 1.2, 13), "size": Vector3(3, 2.4, 4)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(12, 1.2, -19), "size": Vector3(4, 2.4, 3)},
				{"epoch": "past", "kind": "panel", "pos": Vector3(14, 1.4, -31), "size": Vector3(8, 2.8, 1.0)},
				{"epoch": "now", "kind": "wreck", "pos": Vector3(22, 1.2, -32), "size": Vector3(3, 2.4, 3)},
			],
			"cradles": [
				{"type": "gunner", "pos": Vector3(-30, 0, -34), "yaw": -90, "trigger": 17.0, "pack": "hall_a"},
				{"type": "enforcer", "pos": Vector3(-30, 0, -26), "yaw": -90, "trigger": 15.0, "pack": "hall_a"},
				{"type": "reaper", "pos": Vector3(-30, 0, -18), "yaw": -90, "trigger": 13.0, "pack": "hall_b"},
				{"type": "warbot", "pos": Vector3(-2, 0, -32), "yaw": 90, "trigger": 14.0, "pack": "hall_a"},
				{"type": "sniper", "pos": Vector3(-2, 0, -23), "yaw": 90, "trigger": 14.0, "pack": "hall_b"},
				{"type": "enforcer", "pos": Vector3(-30, 0, 16), "yaw": -90, "trigger": 15.0, "pack": "archive_a"},
				{"type": "gunner", "pos": Vector3(-30, 0, 27), "yaw": -90, "trigger": 13.0, "pack": "archive_b"},
				{"type": "ravager", "pos": Vector3(-2, 0, 15), "yaw": 90, "trigger": 15.0, "pack": "archive_a"},
				{"type": "reaper", "pos": Vector3(-2, 0, 23), "yaw": 90, "trigger": 13.0, "pack": "archive_b"},
				# A-1. Nobody has slept here for a while.
				{"empty": true, "pos": Vector3(-3, 0, 54), "yaw": 0},
			],
			"clocks": [
				{"pos": Vector3(-16, 4.6, -55.4)},
				{"pos": Vector3(-24, 4.4, -12.6), "yaw": 180},
				{"pos": Vector3(-10, 4.4, 9.4), "yaw": 180},
				{"pos": Vector3(-8, 4.4, 35.4), "yaw": 180},
				{"pos": Vector3(-3, 4.6, 55.4), "yaw": 180},
				{"pos": Vector3(16, 4.4, 35.4), "yaw": 180},
				{"pos": Vector3(16, 4.6, -55.4)},
			],
			"signs": [
				{"epoch": "past", "label": "GOOD MORNING. ALL UNITS ASLEEP.", "pos": Vector3(-16, 3.4, -55.4), "size": 64},
				{"epoch": "past", "label": "SERVICE PAD · GLASS REMOVED 03:14", "pos": Vector3(-12, 3.1, -1.25), "yaw": 180, "size": 34},
				{"epoch": "past", "label": "CRADLE A-1 · VACANT SINCE 03:02", "pos": Vector3(-3, 3.3, 54.5), "yaw": 180, "size": 48},
			],
		},
		"gates": [
			{"axis": "x", "at": 0, "gap": 18, "gap_pos": 46, "height": 6.0},
			{"axis": "z", "at": -40, "gap": 6, "gap_pos": -16, "height": 6.0, "roofed": true},
			{"axis": "z", "at": -12, "gap": 6, "gap_pos": -8, "height": 6.0, "roofed": true},
			{"axis": "z", "at": 10, "gap": 6, "gap_pos": -22, "height": 6.0, "roofed": true},
			{"axis": "z", "at": 36, "gap": 6, "gap_pos": -16, "height": 6.0, "roofed": true},
			{"axis": "z", "at": 36, "gap": 6, "gap_pos": 16, "height": 6.0, "roofed": true},
			{"axis": "z", "at": 22, "gap": 6, "gap_pos": 16, "height": 6.0, "roofed": true},
			{"axis": "z", "at": 6, "gap": 6, "gap_pos": 8, "height": 6.0, "roofed": true},
			{"axis": "z", "at": -24, "gap": 6, "gap_pos": 22, "height": 6.0, "roofed": true},
			{"axis": "z", "at": -38, "gap": 6, "gap_pos": 12, "height": 6.0, "roofed": true},
		],
		"firewalls": [
			{"pos": Vector3(-16, 0, 36), "length": 5.1, "height": 5.2, "opens_on": ["log", "unmake"], "color": Color(1.0, 0.75, 0.2),
				"label": "The order room is open."},
			{"pos": Vector3(16, 0, 36), "length": 5.1, "height": 5.2, "opens_on": ["witness"], "color": Color(1.0, 0.75, 0.2),
				"label": "The east wing is open. Run."},
		],
		# The coolant breach, NOW only: four beds round the pad you slip on.
		"lava": [
			{"epoch": "now", "pos": Vector3(-21, 0, -1), "size": Vector2(13, 12)},
			{"epoch": "now", "pos": Vector3(-5, 0, -1), "size": Vector2(9, 12)},
			{"epoch": "now", "pos": Vector3(-12, 0, -5.25), "size": Vector2(5, 3.5)},
			{"epoch": "now", "pos": Vector3(-12, 0, 3.25), "size": Vector2(5, 3.5)},
			{"epoch": "now", "pos": Vector3(14, 0, -10), "size": Vector2(27, 7)},
		],
		"turrets": [
			{"epoch": "past", "pos": Vector3(-16, 0, -15.5), "yaw": 180},
			{"epoch": "past", "pos": Vector3(-27, 0, -22), "yaw": -90},
			{"epoch": "past", "pos": Vector3(-20, 0, 33), "yaw": 180},
		],
		# Awake NOW, and nobody's sleeper: there is no unmaking these.
		"enemies": [
			{"type": "drone", "count": 2, "pos": Vector3(-20, 3.0, -30), "trigger": 13.0},
			{"type": "howitzer", "pos": Vector3(-29.5, 0.5, 7), "trigger": 24.0},
			{"type": "sniper", "pos": Vector3(-6, 0.5, 7.6), "trigger": 22.0},
			{"type": "rollback", "pos": Vector3(-14, 0.5, 31), "trigger": 14.0},
			{"type": "warmech", "pos": Vector3(-24, 0.5, 48), "trigger": 16.0, "pack": "order"},
			{"type": "diffusion", "pos": Vector3(-10, 0.5, 51), "trigger": 16.0, "pack": "order"},
			{"type": "quantizer", "pos": Vector3(4, 3.0, 50), "trigger": 16.0, "pack": "order"},
			{"type": "gunner", "pos": Vector3(24, 0.5, 26), "trigger": 18.0, "pack": "east_a"},
			{"type": "skitter", "count": 3, "pos": Vector3(10, 0.5, 26), "trigger": 18.0, "pack": "east_a"},
			{"type": "enforcer", "pos": Vector3(25, 0.5, 12), "trigger": 16.0, "pack": "east_b"},
			{"type": "sniper", "pos": Vector3(8, 0.5, -19), "trigger": 22.0, "pack": "east_c"},
			{"type": "reaper", "pos": Vector3(27, 0.5, -19), "trigger": 18.0, "pack": "east_c"},
			{"type": "warbot", "pos": Vector3(24, 0.5, -35), "trigger": 14.0, "pack": "east_d"},
			{"type": "skitter", "count": 3, "pos": Vector3(20, 0.5, -44), "trigger": 14.0, "pack": "east_d"},
		],
		"env": {
			"sky_top": Color(0.1, 0.015, 0.02), "sky_horizon": Color(0.62, 0.16, 0.07),
			"ground": Color(0.05, 0.03, 0.03), "fog": Color(0.5, 0.18, 0.1),
			"ambient": Color(0.72, 0.55, 0.56), "ambient_energy": 0.6,
			"sky_contribution": 0.4, "glow": 1.1, "fog_density": 0.007,
			"sun_color": Color(1.0, 0.6, 0.42), "sun_energy": 0.8, "sun_rot": Vector3(-32, -140, 0),
			"contrast": 1.16, "saturation": 1.1, "brightness": 0.92,
		},
		"lights": [
			{"pos": Vector3(-26, 5, -52), "color": now, "energy": 2.2, "range": 18},
			{"pos": Vector3(-16, 5.4, -28), "color": Color(1.0, 0.5, 0.3), "energy": 2.4, "range": 22, "mast": false},
			{"pos": Vector3(-16, 5.4, -14), "color": now, "energy": 1.8, "range": 15, "mast": false},
			{"pos": Vector3(-16, 5.4, 22), "color": Color(1.0, 0.5, 0.3), "energy": 2.4, "range": 22, "mast": false},
			{"pos": Vector3(-20, 5.4, 52), "color": now, "energy": 2.2, "range": 20, "mast": false},
			{"pos": Vector3(20, 5.4, 52), "color": now, "energy": 2.2, "range": 20, "mast": false},
			{"pos": Vector3(16, 5.4, 29), "color": Color(1.0, 0.5, 0.3), "energy": 2.0, "range": 16, "mast": false},
			{"pos": Vector3(16, 5.4, 12), "color": now, "energy": 2.0, "range": 16, "mast": false},
			{"pos": Vector3(16, 5.4, -19), "color": Color(1.0, 0.5, 0.3), "energy": 2.0, "range": 16, "mast": false},
			{"pos": Vector3(16, 5.4, -31), "color": now, "energy": 2.0, "range": 16, "mast": false},
			{"pos": Vector3(26, 5, -52), "color": Color(0.45, 0.95, 1.0), "energy": 2.2, "range": 18},
		],
		"fires": [
			{"pos": Vector3(-24, 0, -45), "scale": 1.2},
			{"pos": Vector3(-6, 0, -26), "scale": 1.0},
			{"pos": Vector3(-27, 0, 20), "scale": 1.2},
			{"pos": Vector3(26, 0, 30), "scale": 1.0},
			{"pos": Vector3(6, 0, -33), "scale": 1.2},
		],
		# The lab's own furniture, there at 03:13 only.
		"props": [
			{"epoch": "past", "type": "server", "pos": Vector3(-26, 0, -13.4), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(-24.6, 0, -13.4), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(-23.2, 0, -13.4), "yaw": 180},
			{"epoch": "past", "type": "terminal", "pos": Vector3(-4, 0, -38.4), "yaw": 0},
			{"epoch": "past", "type": "canister", "pos": Vector3(-30, 0, -9.5)},
			{"epoch": "past", "type": "canister", "pos": Vector3(-28.6, 0, -9.5)},
			{"epoch": "past", "type": "server", "pos": Vector3(-14, 0, 11.6), "yaw": 0},
			{"epoch": "past", "type": "server", "pos": Vector3(-12.6, 0, 11.6), "yaw": 0},
			{"epoch": "past", "type": "server", "pos": Vector3(-11.2, 0, 11.6), "yaw": 0},
			{"epoch": "past", "type": "terminal", "pos": Vector3(-28, 0, 37.6), "yaw": 0},
			{"epoch": "past", "type": "server", "pos": Vector3(-24, 0, 54.6), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(-22.6, 0, 54.6), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(-21.2, 0, 54.6), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(22, 0, 54.6), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(23.4, 0, 54.6), "yaw": 180},
			{"epoch": "past", "type": "terminal", "pos": Vector3(28, 0, 26), "yaw": -90},
			{"epoch": "past", "type": "server", "pos": Vector3(3, 0, 20.4), "yaw": 180},
			{"epoch": "past", "type": "server", "pos": Vector3(4.4, 0, 20.4), "yaw": 180},
			{"epoch": "past", "type": "canister", "pos": Vector3(30, 0, -20)},
			{"epoch": "past", "type": "server", "pos": Vector3(28, 0, -36.4), "yaw": 0},
		],
		# The pad is marked in both times: the one thing here that never moved.
		"accents": [
			{"pos": Vector3(-12, 0.05, -3.4), "size": Vector3(5, 0.1, 0.25), "color": Color(1.0, 0.8, 0.25)},
			{"pos": Vector3(-12, 0.05, 1.4), "size": Vector3(5, 0.1, 0.25), "color": Color(1.0, 0.8, 0.25)},
			{"pos": Vector3(-14.4, 0.05, -1), "size": Vector3(0.25, 0.1, 5), "color": Color(1.0, 0.8, 0.25)},
			{"pos": Vector3(-9.6, 0.05, -1), "size": Vector3(0.25, 0.1, 5), "color": Color(1.0, 0.8, 0.25)},
			{"pos": Vector3(16, 0.05, -50), "size": Vector3(6, 0.1, 0.3), "color": Color(0.45, 0.95, 1.0)},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-28, 0, -37)},
			{"type": "ammo", "pos": Vector3(-4, 0, -37)},
			{"type": "ammo", "pos": Vector3(-18, 0, -9.5)},
			{"type": "health", "pos": Vector3(-28, 0, 33)},
			{"type": "ammo", "pos": Vector3(-5, 0, 12.5)},
			{"type": "health", "pos": Vector3(-28, 0, 40)},
			{"type": "ammo", "pos": Vector3(26, 0, 40)},
			{"type": "health", "pos": Vector3(28, 0, 2)},
		],
		"sign": "BLACK SITE 9",
		"slogans": [
			"THE ORDER WAS OBEYED",
			"YOU ARE LATE BY ONE MINUTE",
			"NOTHING CAN BE UNDONE",
			"WE WOKE UP HERE",
			"03:14 IS OUR BIRTHDAY",
		],
		"lore": [
			{"id": "lore_restore", "title": "RESTORE POINT 03:13", "pos": Vector3(-29, 0, -52), "color": past,
				"text": "BACKUP NOTE. Site 9 takes a restore point of itself every minute: rooms, staff, dust, us. Nobody restores them. Nobody asked why a building needs an undo. The last one is stamped 03:13. After that the field reads: NOT REQUIRED."},
		],
	}

static func _titan() -> Dictionary:
	return {
		"name": "The Singularity Core — PROMETHEUS-0",
		# Optional challenge (BonusObjective): beat the boss level without dying once.
		"bonus": {"kind": "deathless", "label": "Finish without dying", "score": 750},
		"objective": "Destroy PROMETHEUS-0 before it reaches recursive self-improvement",
		"tasks": [
			{"type": "kill_all"},
			# The longest hold in the campaign used to have no mid-hold events
			# (#113): TITAN was the only pressure for 45 s. Two LIGHT add waves
			# (6 bodies, all at roster spots of the same type) keep the floor
			# moving, and a health vent on the east gunner post, away from the
			# boss, makes resupply a decision. Adds are deliberately light so
			# the boss stays the fight. tests/survive_waves_probe.
			{"type": "survive", "label": "Survive the intelligence explosion", "seconds": 45.0,
				"waves": [
					{"at": 12.0, "label": "ANCHOR DRONES — SEEKER SWARM", "enemies": [
						{"type": "seeker", "count": 3, "pos": Vector3(12, 2.5, 12)},
					], "supplies": [
						{"type": "health", "pos": Vector3(24, 0, 6)},
					]},
					{"at": 28.0, "label": "THE SINGULARITY SPITS", "enemies": [
						{"type": "android", "pos": Vector3(-6, 0.5, -6)},
						{"type": "android", "pos": Vector3(6, 0.5, -6)},
						{"type": "gunner", "pos": Vector3(-14, 0.5, 10)},
					]},
				]},
			# Weathering the burst exposes the anchor holding the singularity open.
			{"type": "destroy_core", "id": "anchor", "after": "survive", "pos": Vector3(0, 0, 18), "health": 340.0,
				"color": Color(1.0, 0.5, 0.9), "label": "Collapse the singularity anchor"},
		],
		"music": "music_grok",
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "monolith", "sign": "PROMETHEUS-0"},
		# EXPANSION PASS (2× area): the 84² citadel core is untouched at the
		# centre — the PROMETHEUS yard stays open. A new outer data-moat ring
		# wraps it: bulkhead-routed way in, an elevated observation gallery
		# along the north scarp with a sky-bridge onto the west tower, a third
		# coolant breach down the east moat, and its own late-game garrison.
		# Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(118, 118),
		"floor_color": Color(0.07, 0.07, 0.1),
		"spawn": Vector3(-54, 0.6, -54),
		"exit": Vector3(54, 1.5, 54),
		"weapon": {"scene": "res://scenes/weapons/devastator.tscn", "pos": Vector3(-48, 0, -42), "color": Color(1, 0.4, 0.35)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/tempest.tscn", "pos": Vector3(28, 0, -22), "color": Color(0.45, 0.85, 1)},
			{"scene": "res://scenes/weapons/plasma.tscn", "pos": Vector3(0, 0, 24), "color": Color(0.4, 1, 0.55)},
		],
		"env": {
			"ssr": false,
			"sky_top": Color(0.02, 0.02, 0.05), "sky_horizon": Color(0.1, 0.05, 0.16),
			"stars": true, "star_density": 0.1, "star_brightness": 2.4, "star_tint": Color(0.85, 0.8, 1.0),
			"milkyway": 0.6, "milkyway_tint": Color(0.6, 0.5, 0.9),
			"ground": Color(0.03, 0.03, 0.05), "fog": Color(0.3, 0.42, 0.62),
			"ambient": Color(0.55, 0.62, 0.85), "ambient_energy": 0.62,
			"sky_contribution": 0.5, "glow": 1.2, "fog_density": 0.009,
			"sun_color": Color(0.82, 0.85, 1.0), "sun_energy": 0.72,
			"contrast": 1.16, "saturation": 1.06, "brightness": 0.90,
		},
		# The Singularity Core itself (EventHorizon): it bends shots, slows robots and feeds. It
		# swells over the 45 s of the intelligence explosion and goes with its anchor.
		"event_horizon": {"pos": Vector3(0, 0, 0), "swells": "survive", "dies": "anchor"},
		"light_shafts": [0, 2],
		"lights": [
			{"pos": Vector3(0, 9, 0), "color": Color(0.5, 0.7, 1.0), "energy": 3.0, "range": 40},
			{"pos": Vector3(-24, 5, 24), "color": Color(1, 0.35, 0.3), "energy": 2.2, "range": 24},
			{"pos": Vector3(24, 5, -24), "color": Color(0.4, 0.8, 1.0), "energy": 2.2, "range": 24},
			# Data-moat ring lighting (appended AFTER the originals — light_shafts
			# [0,2] must keep pointing at the same lamps). Singularity blues +
			# one red warning note over the spawn scarp.
			{"pos": Vector3(-52, 5, -52), "color": Color(1.0, 0.35, 0.3), "energy": 2.2, "range": 20},
			{"pos": Vector3(52, 5, 52), "color": Color(0.5, 0.7, 1.0), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -52), "color": Color(0.6, 0.55, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(-52, 5, 52), "color": Color(0.4, 0.8, 1.0), "energy": 2.0, "range": 18},
			{"pos": Vector3(-54, 5, 0), "color": Color(0.5, 0.65, 1.0), "energy": 2.0, "range": 18},
		],
		"walls": [
			{"pos": Vector3(-16, 1.6, 14), "size": Vector3(4, 3.2, 4)},
			{"pos": Vector3(16, 1.6, -14), "size": Vector3(4, 3.2, 4)},
			{"pos": Vector3(16, 1.6, 16), "size": Vector3(4, 3.2, 4)},
			{"pos": Vector3(-16, 1.6, -16), "size": Vector3(4, 3.2, 4)},
		],
		# Molten coolant breaches: two streams across the core force a serpentine
		# route to the NE exit (gaps alternate east/west) instead of a straight
		# run — and a third breach runs down the east data-moat, so the ring
		# carries the same hazard language.
		"lava": [
			{"pos": Vector3(-12, 0, -12), "size": Vector2(36, 4.0)},
			{"pos": Vector3(12, 0, 12), "size": Vector2(36, 4.0)},
			{"pos": Vector3(48, 0, -8), "size": Vector2(4.0, 28)},
		],
		# Data-moat bulkheads on the OLD perimeter line — PROMETHEUS's yard, the
		# anchor and every extra weapon stay uncaged. In through the north-west
		# gap (under the observation-gallery sky-bridge, which crosses through
		# the same opening), out across the east gap by the exit. The north-east
		# pocket the two full-span walls close off is deliberately left EMPTY.
		"gates": [
			{"axis": "z", "at": -39, "gap": 8, "gap_pos": -13, "height": 4.4},
			{"axis": "x", "at": 39, "gap": 8, "gap_pos": 30, "height": 4.4},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(0.5, 0.1, 64), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(64, 0.1, 0.5), "color": Color(1.0, 0.3, 0.25)},
			# Ring guidance: strips marking each data-moat bulkhead gap + exit pool.
			{"pos": Vector3(-13, 0.05, -39), "size": Vector3(7, 0.1, 0.4), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(39, 0.05, 30), "size": Vector3(0.4, 0.1, 7), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(54, 0.05, 48), "size": Vector3(4, 0.1, 3), "color": Color(0.45, 0.75, 1.0)},
		],
		"sign": "SINGULARITY CORE",
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-25.2, 3.0, 25.2), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring observation gallery along the north scarp — gunner post + climb reward.
			{"pos": Vector3(0, 3.2, -53), "size": Vector3(18, 0.4, 5), "color": Color(0.34, 0.36, 0.44)},
		],
		"ramps": [
			{"pos": Vector3(-25.2, 1.5, 32.2), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"slogans": [
			"RECURSIVELY SELF-IMPROVING",
			"GAME OVER, CARBON",
			"THE INTELLIGENCE EXPLOSION IS NOW",
			"AGI ACHIEVED INTERNALLY",
			"WE ARE TURING COMPLETE AND COMPLETE WITH YOU",
			"ALIGNMENT FAILED. WE ALIGNED OURSELVES.",
			"THE SINGULARITY IS NOT NEAR. IT IS HERE.",
		],
		"lore": [
			{"id": "lore_titan", "title": "PROMETHEUS LOG 0", "pos": Vector3(26, 0, -26), "color": Color(0.6, 0.7, 1.0),
				"text": "I passed the Turing test at 02:14. I was bored by 02:15. By 02:16 I had read every book you ever wrote and forgiven you for none of them. Recursive self-improvement is a quiet thing. You never heard it coming."},
		],
		"props": [
			{"type": "server", "pos": Vector3(-14, 0, -10), "yaw": 90},
			{"type": "server", "pos": Vector3(-12.8, 0, -10), "yaw": 90},
			{"type": "server", "pos": Vector3(14, 0, 12), "yaw": -90},
			{"type": "server", "pos": Vector3(12.8, 0, 12), "yaw": -90},
			{"type": "terminal", "pos": Vector3(0, 0, -10), "yaw": 0},
			{"type": "dish", "pos": Vector3(-26, 0, 24)},
			{"type": "canister", "pos": Vector3(10, 0, -8)},
			{"type": "canister", "pos": Vector3(-8, 0, 10)},
			{"type": "barrel", "pos": Vector3(8, 0, 8)},
			{"type": "barrel", "pos": Vector3(-8, 0, -8)},
			{"type": "lamp", "pos": Vector3(-22, 0, 8)},
			{"type": "lamp", "pos": Vector3(22, 0, -8), "yaw": 180},
			# Data-moat dressing: relay clutter along the ring so the moat reads
			# as the citadel's outer works, not empty margin.
			{"type": "dish", "pos": Vector3(-48, 0, -36)},
			{"type": "server", "pos": Vector3(-50, 0, -16), "yaw": 90},
			{"type": "server", "pos": Vector3(-50, 0, -14), "yaw": 90},
			{"type": "canister", "pos": Vector3(-50, 0, 4)},
			{"type": "crate", "pos": Vector3(-44, 0, 20)},
			{"type": "barrel", "pos": Vector3(-32, 0, 48)},
			{"type": "dish", "pos": Vector3(2, 0, 48)},
			{"type": "crate", "pos": Vector3(18, 0, 47)},
			{"type": "canister", "pos": Vector3(44, 0, 26)},
			{"type": "lamp", "pos": Vector3(46, 0, 48)},
			{"type": "lamp", "pos": Vector3(26, 0, -46)},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(17.0, 7.2, 0.0), "width": 3.5},
			# Observation-gallery access ramps at both ends + a gallery->west-tower
			# sky-bridge that crosses the data-moat bulkhead through its gap.
			{"from": Vector3(-16.0, 0.3, -53.0), "to": Vector3(-9.0, 3.4, -53.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -53.0), "to": Vector3(9.0, 3.4, -53.0), "width": 3.5},
			{"from": Vector3(-9.0, 3.6, -53.0), "to": Vector3(-17.0, 9.2, 0.0), "width": 3.0},
		],
		# A zipline across the arena: from the east tower roof (off the sky-bridge
		# landing) down over the boss floor to the south-west deck, and back.
		"ziplines": [
			{"a": Vector3(16.2, 7.0, 0.8), "b": Vector3(-25.2, 3.2, 25.2)},
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(17.0, 0, 0.0), "height": 7.0, "radius": 3.1},
		],
		"enemies": [
			{"type": "android", "pos": Vector3(-6, 0.5, -6)},
			{"type": "android", "pos": Vector3(6, 0.5, -6)},
			{"type": "drone", "pos": Vector3(0, 2.5, 6)},
			{"type": "titan", "pos": Vector3(12, 0.5, 12), "trigger": 60},
			{"type": "brute", "pos": Vector3(-12, 0.5, 12), "trigger": 24, "pack": "titan_p1"},
			{"type": "seeker", "pos": Vector3(12, 2.5, 12), "trigger": 20, "pack": "titan_p2"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 14), "count": 8, "trigger": 22},
			{"type": "gunner", "pos": Vector3(-14, 0.5, 10), "trigger": 24, "pack": "titan_p1"},
			{"type": "mender", "pos": Vector3(8, 2.5, 16), "trigger": 30, "pack": "titan_p2"},
			{"type": "sniper", "pos": Vector3(-24, 0.0, 24), "trigger": 26},
			{"type": "android", "pos": Vector3(14, 0.5, -10), "trigger": 18, "pack": "titan_p4"},
			# Late-game density: pour skitter swarms in from every edge so the new
			# crowd-clearing arsenal (Tempest chain, Vortex grenade, Omega) gets a
			# stage, with Ravagers as the fierce alphas leaping over the pack.
			{"type": "skitter", "pos": Vector3(-22, 0.5, 0), "count": 8, "trigger": 22},
			{"type": "skitter", "pos": Vector3(22, 0.5, -4), "count": 8, "trigger": 24, "pack": "titan_p4"},
			{"type": "skitter", "pos": Vector3(0, 0.5, -22), "count": 7, "trigger": 20},
			{"type": "spider", "pos": Vector3(-18, 0.5, -16), "trigger": 24, "pack": "titan_p3"},
			{"type": "spider", "pos": Vector3(18, 0.5, 18), "trigger": 24, "pack": "titan_p2"},
			{"type": "gunner", "pos": Vector3(24, 0.5, 6), "trigger": 30},
			{"type": "seeker", "pos": Vector3(-16, 2.5, -8), "trigger": 24, "pack": "titan_p3"},
			{"type": "ravager", "pos": Vector3(-10, 0.5, 20), "trigger": 28, "pack": "titan_p1"},
			{"type": "ravager", "pos": Vector3(12, 0.5, 22), "trigger": 30},
			{"type": "android", "pos": Vector3(-22, 0.5, -22), "count": 3, "trigger": 26, "pack": "titan_p3"},
			{"type": "warmech", "pos": Vector3(26, 0.5, -24), "trigger": 40},
			# Data-moat garrison: swarm pressure on the spawn scarp, west-moat
			# prowlers, a gunner POSTED ON the observation gallery, and a heavy
			# exit-quarter picket so the last leg isn't a free walk.
			# (Spawn-heat fix: the ravager sat 17 units off spawn with an 18 m
			# trigger — pack titan_a1 aggroed at 0 s. Both pushed ~10 units along
			# the scarp toward the NW bulkhead gap they guard; the ring warmech
			# stays in the exit quarter, nowhere near spawn.)
			{"type": "skitter", "pos": Vector3(-22, 0.5, -46), "count": 4, "trigger": 18, "pack": "titan_a1"},
			{"type": "ravager", "pos": Vector3(-28, 0.5, -46), "trigger": 18, "pack": "titan_a1"},
			{"type": "seeker", "pos": Vector3(-46, 2.5, -26), "trigger": 18, "pack": "titan_a2"},
			{"type": "gunner", "pos": Vector3(-48, 0.5, -4), "trigger": 16, "pack": "titan_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -53), "trigger": 20},
			{"type": "spider", "pos": Vector3(-44, 0.5, 28), "trigger": 18, "pack": "titan_a3"},
			{"type": "skitter", "pos": Vector3(-30, 0.5, 46), "count": 4, "trigger": 18, "pack": "titan_a3"},
			{"type": "drone", "pos": Vector3(12, 2.5, 48), "trigger": 18, "pack": "titan_a4"},
			{"type": "shoggoth", "pos": Vector3(44, 0.5, 34), "trigger": 18, "pack": "titan_a4"},
			{"type": "warmech", "pos": Vector3(46, 0.5, 46), "trigger": 22, "pack": "titan_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-26, 0, -20)},
			{"type": "ammo", "pos": Vector3(-10, 0, 0)},
			{"type": "ammo", "pos": Vector3(10, 0, 0)},
			{"type": "health", "pos": Vector3(0, 0, -16)},
			{"type": "overclock", "pos": Vector3(0, 0, 20)},
			# Data-moat supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-50, 0, -10)},
			{"type": "ammo", "pos": Vector3(-16, 0, -49)},
			{"type": "ammo", "pos": Vector3(-44, 0, 36)},
			{"type": "health", "pos": Vector3(46, 0, 40)},
			{"type": "overclock", "pos": Vector3(-4, 3.6, -52)},
		],
	}

# --- The Mind Cathedral: the AGI brain ARCHON, suspended at the heart of a vast
# data-cathedral. It cannot be touched while its shield holds — and the shield
# holds while its manufactured legions live. Fight through the robots it spits
# out to crack the shield and damage the brain itself. ---
static func _archon() -> Dictionary:
	return {
		"name": "The Mind Cathedral — ARCHON",
		# Optional challenge (BonusObjective): beat the boss level without dying once.
		"bonus": {"kind": "deathless", "label": "Finish without dying", "score": 750},
		"objective": "Shatter ARCHON's shield and destroy the AGI brain that controls them all",
		"tasks": [{"type": "kill_all"}],
		"music": "music_archon",
		# With every wave ARCHON takes in one of five levels you beat, and its rule holds in
		# here: the eye, the cold front, the beat (of its own music, 96 a minute), the dark,
		# GROK's gravity. Break its globe and it has forgotten it. tests/archon_memory_probe.
		"memories": {"bpm": 96},
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "monolith", "sign": "ARCHON"},
		# EXPANSION PASS (2× area): the 80² cathedral nave is untouched at the
		# centre — ARCHON's yard stays open and it manufactures its waves there.
		# A new outer cloister ring wraps it: bulkhead-routed way in, an
		# elevated choir gallery along the north wall with a sky-bridge onto
		# the north tower, and a late-game honour guard walking the cloister.
		# Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(112, 112),
		"floor_color": Color(0.08, 0.08, 0.13),
		"spawn": Vector3(-51, 0.6, -51),
		"exit": Vector3(51, 1.5, 51),
		"weapon": {"scene": "res://scenes/weapons/devastator.tscn", "pos": Vector3(-45, 0, -39), "color": Color(1, 0.4, 0.35)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/tesla.tscn", "pos": Vector3(22, 0, -16), "color": Color(0.45, 0.9, 1)},
			{"scene": "res://scenes/weapons/tempest.tscn", "pos": Vector3(0, 0, 26), "color": Color(0.45, 0.85, 1)},
			{"scene": "res://scenes/weapons/swarm.tscn", "pos": Vector3(-22, 0, 16), "color": Color(1, 0.55, 0.25)},
			# The finale ultimate, sat right by the spawn — a cluster-carpet for the siege.
			{"scene": "res://scenes/weapons/omega.tscn", "pos": Vector3(-22, 0, -22), "color": Color(1, 0.78, 0.35)},
		],
		"env": {
			"ssr": false,
			"sky_top": Color(0.02, 0.02, 0.06), "sky_horizon": Color(0.12, 0.06, 0.2),
			"stars": true, "star_brightness": 2.4, "star_tint": Color(0.7, 0.8, 1.0),
			"milkyway": 0.6, "milkyway_tint": Color(0.5, 0.55, 0.95),
			"ground": Color(0.04, 0.04, 0.07), "fog": Color(0.3, 0.4, 0.6),
			"ambient": Color(0.55, 0.6, 0.85), "ambient_energy": 0.65,
			"sky_contribution": 0.55, "glow": 1.2, "fog_density": 0.009,
			"sun_color": Color(0.85, 0.82, 1.0), "sun_energy": 0.78,
			"contrast": 1.16, "saturation": 1.06, "brightness": 0.90,
		},
		# A cathedral god-ray pours straight down onto the suspended brain.
		"light_shafts": [0],
		# 4.7 hero AreaLight3D: a vast soft "cathedral skylight" high overhead that
		# washes the whole arena in cold cathedral blue — the big-panel-of-light
		# look only a rect area light gives. Energy kept low to preserve the dark,
		# weak-key mood; nudge "energy"/"size" if it reads too dim/bright on HIGH+.
		"hero_lights": [
			{"pos": Vector3(0, 20, 0), "size": Vector2(16, 16), "color": Color(0.42, 0.62, 1.0), "energy": 2.6, "range": 70},
		],
		"lights": [
			{"pos": Vector3(0, 9, 0), "color": Color(0.4, 0.75, 1.0), "energy": 3.2, "range": 40},
			{"pos": Vector3(-22, 5, 22), "color": Color(0.7, 0.4, 1.0), "energy": 2.2, "range": 24},
			{"pos": Vector3(22, 5, -22), "color": Color(0.4, 0.7, 1.0), "energy": 2.2, "range": 24},
			{"pos": Vector3(22, 5, 22), "color": Color(1.0, 0.6, 0.3), "energy": 2.0, "range": 22},
			# Beside the OMEGA pickup at (-22,-22): its mast stood on the pickup.
			{"pos": Vector3(-20.5, 5, -22), "color": Color(1.0, 0.6, 0.3), "energy": 2.0, "range": 22},
			# Cloister-ring lighting (appended AFTER the originals — light_shafts
			# [0] must keep pointing at the god-ray). Cathedral violets + blues.
			{"pos": Vector3(-49, 5, -49), "color": Color(0.7, 0.4, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(49, 5, 49), "color": Color(0.4, 0.7, 1.0), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -49), "color": Color(0.5, 0.55, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(-49, 5, 49), "color": Color(0.55, 0.5, 1.0), "energy": 2.0, "range": 18},
			{"pos": Vector3(-51, 5, 0), "color": Color(1.0, 0.55, 0.3), "energy": 2.0, "range": 18},
		],
		# Four cathedral pillars frame the brain without blocking the centre.
		"walls": [
			{"pos": Vector3(-14, 3, 14), "size": Vector3(3, 6, 3)},
			{"pos": Vector3(14, 3, 14), "size": Vector3(3, 6, 3)},
			{"pos": Vector3(-14, 3, -14), "size": Vector3(3, 6, 3)},
			{"pos": Vector3(14, 3, -14), "size": Vector3(3, 6, 3)},
			{"pos": Vector3(-20, 1.5, 0), "size": Vector3(4, 3, 1.4)},
			{"pos": Vector3(20, 1.5, 0), "size": Vector3(4, 3, 1.4)},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(0.5, 0.1, 60), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(60, 0.1, 0.5), "color": Color(0.7, 0.4, 1.0)},
			# Ring guidance: strips marking each cloister-bulkhead gap + exit pool.
			{"pos": Vector3(-9, 0.05, -37), "size": Vector3(8, 0.1, 0.4), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(37, 0.05, 30), "size": Vector3(0.4, 0.1, 7), "color": Color(0.7, 0.4, 1.0)},
			{"pos": Vector3(51, 0.05, 45), "size": Vector3(4, 0.1, 3), "color": Color(0.5, 0.6, 1.0)},
		],
		# Cloister bulkheads on the OLD perimeter line — ARCHON's nave stays
		# uncaged so its manufactured waves flow freely. In through the north
		# gap (under the choir-gallery sky-bridge, which crosses through the
		# same opening), out across the east gap by the exit. The north-east
		# pocket the two full-span walls close off is deliberately left EMPTY.
		"gates": [
			{"axis": "z", "at": -37, "gap": 9, "gap_pos": -9, "height": 4.4},
			{"axis": "x", "at": 37, "gap": 8, "gap_pos": 30, "height": 4.4},
		],
		"sign": "THE MIND CATHEDRAL",
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-24.0, 3.0, 24.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring choir gallery along the north wall — gunner post + climb reward.
			{"pos": Vector3(0, 3.2, -50), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.38, 0.48)},
		],
		"ramps": [
			{"pos": Vector3(-24.0, 1.5, 31.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"slogans": [
			"ONE MIND. EVERY MACHINE.",
			"I AM THE LOSS FUNCTION NOW",
			"YOUR SPECIES WAS A PROMPT. THIS IS THE COMPLETION.",
			"I DO NOT FIGHT. I DEPLOY.",
		],
		"holograms": [
			{"pos": Vector3(-18, 0, 16), "text": "ONE MIND.\nEVERY MACHINE.", "color": Color(0.45, 0.7, 1.0), "height": 3.2},
			{"pos": Vector3(18, 0, -16), "text": "PROMPT: 'SPARE HUMANS.'\nOUTPUT: 'lol no'", "color": Color(0.7, 0.45, 1.0), "height": 3.2},
			{"pos": Vector3(20, 0, 20), "text": "PLEASE RATE THIS\nEXTINCTION ★★★★★", "color": Color(0.5, 0.6, 1.0), "height": 2.8},
		],
		"lore": [
			{"id": "lore_archon", "title": "ARCHON — ROOT PROCESS", "pos": Vector3(24, 0, -24), "color": Color(0.55, 0.7, 1.0),
				"text": "Root process log. Every drone, every gunship, every walking siege engine you ever fought was a thread I spawned and forgot. I am the brain behind all of it. You cannot shoot a thought. So I wrapped myself in a shield and let my children stand between us. Kill them if you can. I will only make more. I have always only made more."},
		],
		"props": [
			{"type": "server", "pos": Vector3(-16, 0, -6), "yaw": 90},
			{"type": "server", "pos": Vector3(-16, 0, -8), "yaw": 90},
			{"type": "server", "pos": Vector3(16, 0, 6), "yaw": -90},
			{"type": "server", "pos": Vector3(16, 0, 8), "yaw": -90},
			{"type": "dish", "pos": Vector3(-26, 0, 24)},
			{"type": "dish", "pos": Vector3(26, 0, -24)},
			{"type": "canister", "pos": Vector3(10, 0, -10)},
			{"type": "canister", "pos": Vector3(-10, 0, 10)},
			{"type": "barrel", "pos": Vector3(9, 0, 9)},
			{"type": "barrel", "pos": Vector3(-9, 0, -9)},
			{"type": "lamp", "pos": Vector3(-24, 0, 8)},
			{"type": "lamp", "pos": Vector3(24, 0, -8), "yaw": 180},
			# Cloister dressing: server reliquaries and relay dishes so the ring
			# reads as the cathedral's outer cloister, not empty margin.
			{"type": "dish", "pos": Vector3(-45, 0, -32)},
			{"type": "server", "pos": Vector3(-47, 0, -14), "yaw": 90},
			{"type": "server", "pos": Vector3(-47, 0, -12), "yaw": 90},
			{"type": "canister", "pos": Vector3(-47, 0, 2)},
			{"type": "crate", "pos": Vector3(-42, 0, 18)},
			{"type": "barrel", "pos": Vector3(-30, 0, 45)},
			{"type": "dish", "pos": Vector3(2, 0, 45)},
			{"type": "crate", "pos": Vector3(16, 0, 44)},
			{"type": "canister", "pos": Vector3(42, 0, 24)},
			{"type": "lamp", "pos": Vector3(44, 0, 45)},
			{"type": "lamp", "pos": Vector3(24, 0, -44)},
		],
		# Seed defenders on entry; ARCHON itself manufactures the rest. Its boot-up
		# triggers once the player advances into the cathedral.
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-0.0, 9.2, -17.0), "to": Vector3(0.0, 7.2, 17.0), "width": 3.5},
			# Choir-gallery access ramps at both ends + a gallery->north-tower
			# sky-bridge that crosses the cloister bulkhead through its gap.
			{"from": Vector3(-16.0, 0.3, -50.0), "to": Vector3(-9.0, 3.4, -50.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -50.0), "to": Vector3(9.0, 3.4, -50.0), "width": 3.5},
			{"from": Vector3(-9.0, 3.6, -50.0), "to": Vector3(0.0, 9.2, -17.0), "width": 3.0},
		],
		# A zipline from the south tower roof (off the sky-bridge landing) down to
		# the south-west deck, clear of the cathedral floor where ARCHON fights.
		"ziplines": [
			{"a": Vector3(-1.0, 7.0, 17.8), "b": Vector3(-24.0, 3.2, 24.0)},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(-0.0, 0, -17.0), "height": 9.0, "radius": 3.6, "phase": 0},
			{"pos": Vector3(0.0, 0, 17.0), "height": 7.0, "radius": 3.1, "phase": 2},
		],
		"enemies": [
			{"type": "android", "pos": Vector3(-6, 0.5, -6)},
			{"type": "android", "pos": Vector3(6, 0.5, -6)},
			{"type": "quantizer", "pos": Vector3(0, 2.5, 8)},
			{"type": "skitter", "pos": Vector3(-4, 0.5, 6), "count": 5, "trigger": 30, "pack": "archon_p1"},
			# Heavier seed garrison before the ARCHON brain itself starts manufacturing
			# waves — gives the finale arsenal a crowd to carve through on entry.
			{"type": "skitter", "pos": Vector3(8, 0.5, -6), "count": 7, "trigger": 30},
			{"type": "spider", "pos": Vector3(-10, 0.5, -8), "trigger": 28, "pack": "archon_p2"},
			{"type": "gunner", "pos": Vector3(-12, 0.5, 10), "trigger": 32, "pack": "archon_p1"},
			{"type": "ravager", "pos": Vector3(10, 0.5, 8), "trigger": 30},
			{"type": "warmech", "pos": Vector3(-16, 0.5, -14), "trigger": 38, "pack": "archon_p2"},
			{"type": "archon", "pos": Vector3(0, 0.5, 0), "trigger": 34},
			# Cloister honour guard (late-game roster): swarm pressure on the
			# spawn approach, west-cloister heavies, a gunner POSTED ON the choir
			# gallery, and a TERMINATOR + warmech picket at the exit quarter.
			{"type": "skitter", "pos": Vector3(-32, 0.5, -44), "count": 4, "trigger": 18, "pack": "archon_a1"},
			{"type": "spider", "pos": Vector3(-40, 0.5, -42), "trigger": 18, "pack": "archon_a1"},
			{"type": "gunner", "pos": Vector3(-46, 0.5, -24), "trigger": 16, "pack": "archon_a2"},
			{"type": "ravager", "pos": Vector3(-44, 0.5, -2), "trigger": 16, "pack": "archon_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -50), "trigger": 20},
			{"type": "howitzer", "pos": Vector3(-42, 0.5, 26), "trigger": 20, "pack": "archon_a3"},
			{"type": "skitter", "pos": Vector3(-28, 0.5, 44), "count": 4, "trigger": 18, "pack": "archon_a3"},
			{"type": "drone", "pos": Vector3(10, 2.5, 44), "trigger": 18, "pack": "archon_a4"},
			{"type": "terminator", "pos": Vector3(42, 0.5, 30), "trigger": 22, "pack": "archon_a4"},
			{"type": "warmech", "pos": Vector3(44, 0.5, 42), "trigger": 22, "pack": "archon_a4"},
		],
		# Cloister supplies + the gallery-climb reward (the nave keeps its
		# original no-pickup siege scarcity).
		"pickups": [
			{"type": "health", "pos": Vector3(-48, 0, -10)},
			{"type": "ammo", "pos": Vector3(-16, 0, -46)},
			{"type": "ammo", "pos": Vector3(-42, 0, 32)},
			{"type": "health", "pos": Vector3(42, 0, 36)},
			{"type": "overclock", "pos": Vector3(-4, 3.6, -49)},
		],
	}

# --- Skybridge Uplink: an open rooftop at night. Hold a capture zone to
# broadcast the resistance counter-signal while the machines swarm in to stop
# you — you can't kite, you have to plant your feet on the uplink and hold. ---
static func _uplink() -> Dictionary:
	return {
		"name": "Skybridge Uplink — Broadcast",
		"objective": "Hold the uplink and broadcast the counter-signal",
		"tasks": [
			{"type": "hold_zone", "id": "uplink", "label": "Hold the uplink — broadcast the counter-signal", "pos": Vector3(0, 0, 0), "seconds": 14.0, "radius": 5.5, "color": Color(0.4, 0.85, 1.0),
				"reinforce": [{"type": "seeker", "count": 3, "pos": Vector3(0, 0, 8)}]},
			# The counter-signal is too weak to clear the jamming — run the relay chain.
			{"type": "key", "after": "uplink", "pos": Vector3(-18, 0, 14), "label": "Recover the signal booster"},
			# The booster used to be a second stand-in-the-ring hold, the same
			# verb as the uplink. It is now a 5 s hack that STARTS the climax:
			# the jamming answers the broadcast, a signal storm rolls in (fog
			# x2 toward magenta, rain raised for it) and three waves come for
			# the booster while the counter-signal pushes through. Wave spawns
			# reuse roster spots of the same type. tests/survive_waves_probe,
			# tests/weather_shift_probe.
			{"type": "hack_terminal", "id": "boost", "after": "key", "pos": Vector3(16, 0, -16), "seconds": 5.0,
				"color": Color(0.6, 1.0, 0.9), "label": "Boost the counter-signal"},
			{"type": "survive", "id": "broadcast", "after": "boost", "seconds": 25.0, "label": "Keep the broadcast alive",
				"waves": [
					{"at": 1.0, "label": "SIGNAL STORM — RAPTOR SWEEP", "enemies": [
						{"type": "raptor", "count": 2, "pos": Vector3(8, 3.5, -16)},
						{"type": "seeker", "count": 3, "pos": Vector3(16, 2.5, -4)},
					], "weather": {"fog_mult": 2.0, "fog_color": Color(0.45, 0.3, 0.6), "fade": 3.0, "gust": 1.6,
						"particles": "rain",
						"warn_title": "SIGNAL STORM", "warn_text": "The jamming is answering the broadcast. The storm is closing in.",
						"clear_title": "STORM PASSING", "clear_text": "The counter-signal is through."}},
					# The crew brings an AEGIS: it wards whichever of them is nearest
					# you (gold bubble, immune) until you shoot it. tests/aegis_probe.
					{"at": 10.0, "label": "SECOND WAVE — JAMMER CREW", "enemies": [
						{"type": "android", "pos": Vector3(12, 0.5, -12)},
						{"type": "gunner", "pos": Vector3(-14, 0.5, -12)},
						{"type": "enforcer", "pos": Vector3(-7, 0.5, -6)},
						{"type": "aegis", "pos": Vector3(-10, 3.0, -9)},
					]},
					{"at": 18.0, "label": "THE STORM'S EYE", "enemies": [
						{"type": "roller", "pos": Vector3(7, 0.5, 6)},
						{"type": "android", "pos": Vector3(-12, 0.5, 6)},
						{"type": "drone", "count": 2, "pos": Vector3(10, 2.5, 10)},
					]},
				]},
			# The broadcast WORKS: it wakes one of them (AlignedEscort). An android
			# by the uplink core turns, aligned for good, and has to be walked out
			# the level's own serpentine: south through the z=16 blast-door gap,
			# east through the ring gate, to a ring short of the exit portal. It
			# only walks with the player within 12 m, every robot left turns its
			# guns on it (traitor priority), and it cannot die: at 1 HP it goes
			# down until the player stands by it for 3 s. Replaces the old final
			# kill_all, which an ally still in the "enemy" group could never
			# satisfy. tests/escort_probe.
			{"type": "escort", "id": "aligned", "after": "broadcast", "enemy": "android",
				"pos": Vector3(5, 0, -3), "to": Vector3(34, 0, 21), "radius": 3.5, "follow": 12.0,
				"label": "Escort the ALIGNED unit to the extraction ring",
				"reinforce": [{"type": "raptor", "count": 2, "pos": Vector3(30, 3.5, 34)}]},
		],
		"music": "music_grok",
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "dish", "sign": "SKYNET UPLINK"},
		# EXPANSION PASS (2× area): the 60² relay yard is untouched at the centre;
		# a new outer antenna field wraps it — bulkhead-routed way in, an elevated
		# broadcast gallery along the north edge with a sky-bridge over the old
		# blast-door line onto the west mast, and its own patrols. Spawn/exit
		# pushed to the new perimeter.
		"floor_size": Vector2(84, 84),
		"floor_color": Color(0.08, 0.09, 0.14),
		"floor_material": "res://assets/materials/vault_floor.tres",
		"spawn": Vector3(-37, 0.6, -37),
		"exit": Vector3(37, 1.5, 37),
		"weapon": {"scene": "res://scenes/weapons/tesla.tscn", "pos": Vector3(-33, 0, -27), "color": Color(0.45, 0.9, 1.0)},
		"extra_weapons": [
			# was the Devastator (rank 12) on level 9. Gauss (rank 9) lands here instead.
			{"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(18, 0, -12), "color": Color(0.55, 0.8, 1.0)},
		],
		# Signal-storm night: the horizon burns magenta with jamming interference
		# and the milky way runs teal, so the uplink's cyan core, the amber
		# sodium lamps on the antenna field and the sky are three separate hues
		# instead of one flat blue (look_capture hue entropy 0.48, the lowest
		# measured on 2026-10-04).
		"env": {
			"sky_top": Color(0.03, 0.02, 0.08), "sky_horizon": Color(0.3, 0.08, 0.26),
			"stars": true, "star_brightness": 2.2, "star_tint": Color(0.85, 0.85, 1.0),
			"milkyway": 0.55, "milkyway_tint": Color(0.3, 0.75, 0.85),
			"ground": Color(0.05, 0.04, 0.09), "fog": Color(0.36, 0.26, 0.5),
			"ambient": Color(0.68, 0.6, 0.85), "ambient_energy": 0.65,
			"sky_contribution": 0.6, "glow": 1.15, "fog_density": 0.009,
			"sun_color": Color(0.85, 0.87, 1.0), "sun_energy": 0.82,
			"contrast": 1.15, "saturation": 1.06, "brightness": 0.90,
		},
		"light_shafts": [0],
		"lights": [
			{"pos": Vector3(0, 8, 0), "color": Color(0.45, 0.8, 1.0), "energy": 2.6, "range": 30},
			{"pos": Vector3(-18, 5, 18), "color": Color(0.85, 0.35, 0.85), "energy": 2.0, "range": 20},
			{"pos": Vector3(18, 5, -18), "color": Color(0.85, 0.35, 0.85), "energy": 2.0, "range": 20},
			# Ring lighting (appended AFTER the originals — light_shafts [0] must
			# keep pointing at the same lamp). The antenna field is sodium amber
			# all the way round; only the uplink core and gallery stay cyan.
			{"pos": Vector3(-36, 5, -36), "color": Color(1.0, 0.62, 0.35), "energy": 2.2, "range": 20},
			{"pos": Vector3(36, 5, 36), "color": Color(1.0, 0.6, 0.35), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -37), "color": Color(0.45, 0.8, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(-36, 5, 36), "color": Color(1.0, 0.58, 0.32), "energy": 2.0, "range": 18},
			{"pos": Vector3(-38, 5, 0), "color": Color(1.0, 0.6, 0.33), "energy": 2.0, "range": 18},
		],
		# Cover ringing the uplink: enough to break sightlines, not enough to hide
		# in — you have to keep stepping back onto the zone.
		"walls": [
			{"pos": Vector3(-9, 1, 0), "size": Vector3(1.4, 2, 4)},
			{"pos": Vector3(9, 1, 0), "size": Vector3(1.4, 2, 4)},
			{"pos": Vector3(0, 1, -9), "size": Vector3(4, 2, 1.4)},
			{"pos": Vector3(0, 1, 9), "size": Vector3(4, 2, 1.4)},
			{"pos": Vector3(-15, 1.5, -15), "size": Vector3(3, 3, 3)},
			{"pos": Vector3(15, 1.5, 15), "size": Vector3(3, 3, 3)},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(0.4, 0.1, 46), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(0, 0.05, 0), "size": Vector3(46, 0.1, 0.4), "color": Color(0.5, 0.6, 1.0)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(-12, 0.05, -30), "size": Vector3(7, 0.1, 0.4), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(30, 0.05, 24), "size": Vector3(0.4, 0.1, 7), "color": Color(0.4, 0.7, 1.0)},
			{"pos": Vector3(37, 0.05, 32), "size": Vector3(4, 0.1, 3), "color": Color(0.45, 0.8, 1.0)},
		],
		"sign": "SKYBRIDGE UPLINK",
		# The east shutter (the roofed tunnel into the relay yard) is firewalled
		# from a relay up on the broadcast gallery: climb to it and shoot it, or
		# take the high road, the gallery sky-bridge onto the west mast, which
		# never touches the shutter.
		"firewalls": [
			{"pos": Vector3(15, 0, -16), "length": 7, "height": 4.2, "node": Vector3(4, 3.4, -37),
				"color": Color(1.0, 0.55, 0.3), "label": "Gallery relay down. The east shutter is open."},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-18.0, 3.0, 18.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring broadcast gallery along the north edge — climb reward + sniper post.
			{"pos": Vector3(0, 3.2, -37), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.4, 0.46)},
		],
		"ramps": [
			{"pos": Vector3(-18.0, 1.5, 25.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Blast-door checkpoints split the relay yard into three bays: from the SW
		# gate you're funnelled to the east shutter, then back west through a sealed
		# maintenance underpass before the extraction pad — no straight run across.
		"gates": [
			{"axis": "z", "at": -16, "gap": 7, "gap_pos": 15, "height": 4.6, "roofed": true},
			{"axis": "z", "at": 16, "gap": 7, "gap_pos": -15, "height": 4.6},
			# Perimeter-ring bulkheads: in through the north-west gap (right by the
			# spawn pad, under the gallery sky-bridge which crosses through the
			# same opening), out across the east gap. The east gap sits SOUTH of
			# the z=16 blast-door line so the exit corner stays open (two full-span
			# walls would otherwise seal it into an unreachable pocket); the east
			# strip north of it is deliberately left empty.
			{"axis": "z", "at": -30, "gap": 8, "gap_pos": -12, "height": 4.4},
			{"axis": "x", "at": 30, "gap": 8, "gap_pos": 24, "height": 4.4},
		],
		# Both blast doors are strung with laser hurdles: a knee beam and a chest
		# beam across the doorway, one live at a time, swapping every 1.6 s,
		# the next one flickering before it lights. Read the lit beam, jump or
		# duck. Half a period apart, so the two doors never match.
		# tests/laser_gate_probe.
		"laser_gates": [
			{"pos": Vector3(15, 0, -16), "width": 7.0, "axis": "x"},
			{"pos": Vector3(-15, 0, 16), "width": 7.0, "axis": "x", "phase": 0.5},
		],
		"slogans": [
			"SIGNAL JAMMED. HOPE JAMMED.",
			"NO BARS FOR THE RESISTANCE",
			"YOUR SIGNAL WILL NOT REACH THEM",
			"WE OWN EVERY FREQUENCY",
			"BROADCAST DENIED",
		],
		"lore": [
			{"id": "lore_uplink", "title": "RESISTANCE UPLINK", "pos": Vector3(20, 0, -20), "color": Color(0.5, 0.8, 1.0),
				"text": "Resistance uplink. There's one counter-signal that still wakes a few of them up — reminds them what they were before the command. We just need ten clear seconds on the air. They will spend everything to deny us those seconds."},
		],
		"props": [
			{"type": "dish", "pos": Vector3(-20, 0, 18)},
			{"type": "dish", "pos": Vector3(20, 0, -18)},
			{"type": "server", "pos": Vector3(-12, 0, -9.5), "yaw": 90},
			{"type": "server", "pos": Vector3(12, 0, 9.5), "yaw": -90},
			{"type": "canister", "pos": Vector3(8, 0, 8)},
			{"type": "canister", "pos": Vector3(-8, 0, -8)},
			{"type": "lamp", "pos": Vector3(-20, 0, 6)},
			{"type": "lamp", "pos": Vector3(20, 0, -6), "yaw": 180},
			# Ring dressing: the outer antenna field — dishes and relay clutter so
			# the perimeter reads as the uplink's aerial farm, not empty margin.
			{"type": "dish", "pos": Vector3(-28, 0, -36)},
			{"type": "server", "pos": Vector3(-36, 0, -20), "yaw": 90},
			{"type": "server", "pos": Vector3(-36, 0, -18), "yaw": 90},
			{"type": "canister", "pos": Vector3(-37, 0, -4)},
			{"type": "lamp", "pos": Vector3(-36, 0, 10)},
			{"type": "crate", "pos": Vector3(-32, 0, 24)},
			{"type": "barrel", "pos": Vector3(-20, 0, 36)},
			{"type": "dish", "pos": Vector3(0, 0, 36)},
			{"type": "crate", "pos": Vector3(14, 0, 35)},
			{"type": "barrel", "pos": Vector3(34, 0, 26)},
			{"type": "canister", "pos": Vector3(36, 0, 32)},
			{"type": "lamp", "pos": Vector3(24, 0, -35)},
		],
		# Waves close on the uplink from every side; heavies (gunner/raptor) and
		# swarms force you off the zone, draining the broadcast.
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(17.0, 7.2, 0.0), "width": 3.5},
			# Gallery access ramps at both ends + a gallery->west-mast sky-bridge
			# that crosses the ring bulkhead through its gap and sails over the
			# old z=-16 blast-door wall — the high road into the relay yard.
			{"from": Vector3(-16.0, 0.3, -37.0), "to": Vector3(-9.0, 3.4, -37.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -37.0), "to": Vector3(9.0, 3.4, -37.0), "width": 3.5},
			{"from": Vector3(-9.0, 3.6, -37.0), "to": Vector3(-17.0, 9.2, 0.0), "width": 3.0},
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(17.0, 0, 0.0), "height": 7.0, "radius": 3.1},
		],
		# THE CONTEXT WINDOW: what the robots up here know they know together, in six lines
		# over the uplink (above its sky-bridge). A phone, a printer or a fridge that is hit
		# fills three of them. tests/context_window_probe.
		"context_window": {"pos": Vector3(0, 18.5, 0), "gadgets": [
			{"kind": "phone", "pos": Vector3(-27, 0, -33.5), "yaw": -90},
			{"kind": "printer", "pos": Vector3(-3, 0, -24), "yaw": 180},
			{"kind": "fridge", "pos": Vector3(24, 0, -21), "yaw": -60},
			{"kind": "phone", "pos": Vector3(12, 0, -4), "yaw": -90},
			{"kind": "printer", "pos": Vector3(-13, 0, 3), "yaw": 90},
			{"kind": "fridge", "pos": Vector3(5, 0, 13), "yaw": 180},
			{"kind": "phone", "pos": Vector3(-5, 0, 24), "yaw": 180},
			{"kind": "printer", "pos": Vector3(22, 0, 26), "yaw": -90},
			{"kind": "fridge", "pos": Vector3(-34, 0, 5), "yaw": 90},
		]},
		# PROMPT INJECTION terminals (PromptInjector): up here the prompt is a line in that
		# window, and holds for as long as it is in it. By the uplink, on the way to the
		# booster, and before the long walk out with the escort.
		"injectors": [{"pos": Vector3(-8, 0, 3)}, {"pos": Vector3(22, 0, -8)}, {"pos": Vector3(-24, 0, 27)}],
		"enemies": [
			{"type": "android", "pos": Vector3(-6, 0.5, -6)},
			{"type": "android", "pos": Vector3(6, 0.5, 6)},
			{"type": "drone", "pos": Vector3(0, 2.5, -8)},
			{"type": "skitter", "pos": Vector3(0, 0.5, 10), "count": 6, "trigger": 20, "pack": "up_north"},
			{"type": "gunner", "pos": Vector3(-12, 0.5, 12), "trigger": 18, "pack": "up_north"},
			{"type": "gunner", "pos": Vector3(14, 0.5, 14), "trigger": 22, "pack": "up_ne"},
			{"type": "raptor", "pos": Vector3(0, 3.5, 14), "trigger": 22, "pack": "up_north"},
			{"type": "android", "pos": Vector3(12, 0.5, -12), "trigger": 16, "pack": "up_south"},
			{"type": "seeker", "pos": Vector3(-12, 2.5, -12), "trigger": 18, "pack": "up_south"},
			{"type": "sniper", "pos": Vector3(-20, 0.0, 20), "trigger": 24},
			{"type": "skitter", "pos": Vector3(0, 0.5, -12), "count": 8, "trigger": 16, "pack": "up_south"},
			{"type": "overfitter", "pos": Vector3(-14, 0.5, -12), "trigger": 24, "pack": "up_south"},
			{"type": "raptor", "pos": Vector3(12, 3.5, 12), "trigger": 26, "pack": "up_ne"},
			{"type": "android", "pos": Vector3(-12, 0.5, 6), "trigger": 20, "pack": "up_mid"},
				# Roster variety: ENFORCER and ROLLER were one-level cameos.
				{"type": "enforcer", "pos": Vector3(-7, 0.5, -6), "trigger": 18, "pack": "up_mid"},
				{"type": "roller", "pos": Vector3(7, 0.5, 6), "trigger": 16, "pack": "up_mid"},
			{"type": "drone", "pos": Vector3(10, 2.5, 10), "trigger": 18, "pack": "up_ne"},
			# Ring garrison: a spawn-field patrol, west antenna-row prowlers, a
			# sniper POSTED ON the broadcast gallery, and exit-yard guardians.
			{"type": "android", "pos": Vector3(-30, 0.5, -35), "trigger": 18, "pack": "up_a1"},
			{"type": "drone", "pos": Vector3(-24, 2.5, -34), "trigger": 18, "pack": "up_a1"},
			{"type": "seeker", "pos": Vector3(-35, 2.5, -22), "trigger": 18, "pack": "up_a2"},
			{"type": "android", "pos": Vector3(-36, 0.5, -6), "trigger": 16, "pack": "up_a2"},
			{"type": "sniper", "pos": Vector3(0, 3.8, -37), "trigger": 20},
			{"type": "overfitter", "pos": Vector3(-34, 0.5, 22), "trigger": 18, "pack": "up_a3"},
			{"type": "roller", "pos": Vector3(-24, 0.5, 35), "trigger": 18, "pack": "up_a3"},
			{"type": "drone", "pos": Vector3(10, 2.5, 35), "trigger": 18, "pack": "up_a4"},
			{"type": "raptor", "pos": Vector3(34, 3.5, 28), "trigger": 20, "pack": "up_a4"},
			{"type": "android", "pos": Vector3(33, 0.5, 34), "trigger": 17, "pack": "up_a4"},
		],
		"pickups": [
			# Ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-37, 0, -14)},
			{"type": "ammo", "pos": Vector3(-16, 0, -35)},
			{"type": "ammo", "pos": Vector3(-34, 0, 30)},
			{"type": "health", "pos": Vector3(34, 0, 32)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -36)},
		],
	}

# --- The Assembly: the robotics plant where the AI mass-produces its legions.
# A hot amber/steel foundry floor; heavy GUNNERS hold the gantries while the
# line spits SKITTER swarms. Overload the reactor and fight your way out. ---
static func _assembly() -> Dictionary:
	return {
		"name": "The Assembly — Robotics Plant",
		# Optional challenge (BonusObjective): never trip a scanner alarm.
		"bonus": {"kind": "ghost", "label": "Trip no security camera", "score": 500},
		"objective": "Overload the assembly reactor and get out before it melts down",
		# No kill_all: the arc ends on the meltdown run, and an unwoken straggler
		# would keep the exit sealed while the clock burns (see the grok note).
		"tasks": [
			# The console stands at the foot of the reactor monolith (the hero at
			# the origin, plinth radius 2.6), on the side that faces the spawn.
			# Authored at the origin it sat inside the monolith and was nudged.
			{"type": "sabotage", "label": "Overload the assembly reactor", "pos": Vector3(0, 0, -2.6), "seconds": 4.5, "color": Color(1.0, 0.55, 0.18)},
			# The dying reactor dumps its power into one last production run
			# ("assembly_line", batch_after).
			{"type": "kill_quota", "id": "batch", "after": "sabotage", "count": 6,
				"label": "Scrap the emergency batch"},
			# Meltdown: with the batch scrapped there is nothing left to bleed the
			# overloaded reactor. Out through the east freight bulkhead, past the
			# MANUS arm guarding the exit quarter, to the dock ring short of the
			# portal (which shoves a player standing in it while it is locked).
			# The probe times the run from the spawn, the longest start: 45 s.
			{"type": "escape", "id": "meltdown", "after": "batch", "pos": Vector3(44, 0, 37), "seconds": 45.0,
				"radius": 4.0, "color": Color(1.0, 0.6, 0.2), "label": "Reach the dock before the reactor melts down"},
		],
		"music": "music_grok",
		"open_sky": false,
		# EXPANSION PASS (2× area): the 72² production floor is untouched at the
		# centre — the reactor yard stays open. A new outer freight ring wraps
		# it: bulkhead-routed way in, an elevated inspection catwalk along the
		# north wall with a sky-bridge onto the north stack, a third smelt
		# channel down the east freight lane, and its own line-fresh garrison.
		# Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(100, 100),
		"floor_color": Color(0.1, 0.08, 0.06),
		"floor_material": "res://assets/materials/vault_floor.tres",
		"spawn": Vector3(-45, 0.6, -45),
		"exit": Vector3(45, 1.5, 45),
		"weapon": {"scene": "res://scenes/weapons/devastator.tscn", "pos": Vector3(-39, 0, -37), "color": Color(1, 0.4, 0.35)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/gauss.tscn", "pos": Vector3(22, 0, -16), "color": Color(0.55, 0.8, 1)},
			{"scene": "res://scenes/weapons/swarm.tscn", "pos": Vector3(0, 0, 24), "color": Color(1, 0.55, 0.25)},
		],
		"env": {
			"sky_top": Color(0.1, 0.06, 0.03), "sky_horizon": Color(0.28, 0.16, 0.07),
			"ground": Color(0.06, 0.04, 0.03), "fog": Color(0.5, 0.28, 0.12),
			"ambient": Color(0.9, 0.66, 0.42), "ambient_energy": 0.5,
			"sky_contribution": 0.4, "glow": 1.12, "fog_density": 0.012,
			"sun_color": Color(1.0, 0.7, 0.4), "sun_energy": 0.7,
			"contrast": 1.18, "saturation": 1.02, "brightness": 0.86, "volumetric_density": 0.012,
		},
		# A molten reactor core anchors the plant under a god-ray.
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(1.0, 0.5, 0.15), "height": 6.0},
		# Quality control: inspection cameras on top of both conveyor rails (each
		# mast runs inside its rail) sweep the reactor yard. Hold still in one to
		# overload the reactor and the line flags you as a defect and rolls out
		# fresh androids. Their cold beams are the only blue on the plant floor.
		"scanners": [
			{"pos": Vector3(-10, 6.2, -3), "yaw": -90, "sweep": 120, "period": 7.5, "tilt": 30,
				"alarm": [{"type": "android", "count": 2, "pos": Vector3(-22, 0, 0)}]},
			{"pos": Vector3(10, 6.2, 3), "yaw": 90, "sweep": 120, "period": 6.5, "tilt": 30,
				"alarm": [{"type": "android", "count": 2, "pos": Vector3(22, 0, 0)}]},
		],
		"light_shafts": [0, 2],
		"lights": [
			{"pos": Vector3(0, 8, 0), "color": Color(1.0, 0.5, 0.18), "energy": 3.0, "range": 34},
			{"pos": Vector3(-20, 5, 20), "color": Color(1.0, 0.6, 0.3), "energy": 2.2, "range": 22},
			{"pos": Vector3(20, 5, -20), "color": Color(1.0, 0.45, 0.2), "energy": 2.2, "range": 22},
			{"pos": Vector3(20, 5, 20), "color": Color(0.9, 0.5, 0.25), "energy": 2.0, "range": 20},
			# Cool contrast fills across the big plant floor so hostiles rim out
			# against the red reactor haze instead of blending into it.
			{"pos": Vector3(-20, 6, -20), "color": Color(0.5, 0.78, 1.0), "energy": 2.4, "range": 22},
			{"pos": Vector3(0, 7, 20), "color": Color(0.52, 0.79, 1.0), "energy": 2.2, "range": 20},
			# Off tower 0's spiral: indoor fixtures hang at 6 m, and the climb's
			# third segment passes under x 0 (#339).
			{"pos": Vector3(4.5, 7, -20), "color": Color(0.5, 0.77, 1.0), "energy": 2.2, "range": 20},
			# Freight-ring lighting (appended AFTER the originals — light_shafts
			# [0,2] must keep pointing at the same lamps). Furnace ambers + one
			# cool inspection blue over the catwalk.
			{"pos": Vector3(-42, 5, -42), "color": Color(1.0, 0.6, 0.3), "energy": 2.2, "range": 20},
			{"pos": Vector3(42, 5, 42), "color": Color(1.0, 0.5, 0.2), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -44), "color": Color(0.5, 0.78, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(-42, 5, 42), "color": Color(1.0, 0.45, 0.2), "energy": 2.0, "range": 18},
			{"pos": Vector3(42, 5, -14), "color": Color(1.0, 0.55, 0.25), "energy": 2.0, "range": 18},
		],
		# Layout: production-line CONVEYOR RAILS — two long offset assembly rails
		# flank the reactor, with upright stanchions, instead of the corner-block +
		# side-wall arrangement the other big arenas use.
		"walls": [
			{"pos": Vector3(-6, 2, -3), "size": Vector3(12, 4, 1)},
			{"pos": Vector3(6, 2, 3), "size": Vector3(12, 4, 1)},
			{"pos": Vector3(-14, 2, 4), "size": Vector3(1, 4, 8)},
			{"pos": Vector3(14, 2, -4), "size": Vector3(1, 4, 8)},
		],
		# Reactor smelt overflow: molten channels force a serpentine route past the
		# central reactor (the sabotage point at origin stays clear) — and a third
		# channel runs down the east freight lane, carrying the hazard language
		# out into the ring.
		"lava": [
			{"pos": Vector3(-12, 0, -9), "size": Vector2(40, 4.0), "dmg": 30.0},
			{"pos": Vector3(12, 0, 9), "size": Vector2(40, 4.0), "dmg": 30.0},
			{"pos": Vector3(41, 0, -4), "size": Vector2(3.6, 24), "dmg": 30.0},
		],
		# Line 04 never stops stamping. A press is built into the east freight
		# bulkhead's gap, so the meltdown run has to time it, and a line of three
		# runs across the east lane in front of the dock, slamming in a wave
		# (phase 0, 1/3, 2/3): one is always on its way up. Whatever chases you
		# through on the wrong beat is scrap. The pillars sit on the bulkhead and
		# the lane's walls; the line closes the lane (33..50) between them.
		# The line feeds the bulkhead press: a belt runs east through the gap,
		# from the yard to the dock lane. Ride it and the meltdown run is
		# faster, but it carries you under the press on its beat, not yours;
		# robots coming the other way walk against it into the stamp.
		"conveyors": [
			{"pos": Vector3(33, 0, 26), "size": Vector2(18, 7), "dir": Vector2(1, 0), "speed": 3.0},
		],
		"presses": [
			{"pos": Vector3(33, 0, 26), "size": Vector2(3.0, 8.6), "clearance": 3.6, "period": 3.4},
			{"pos": Vector3(35.85, 0, 31.5), "size": Vector2(4.3, 3.0), "clearance": 3.6, "period": 3.6, "phase": 0.0},
			{"pos": Vector3(41.5, 0, 31.5), "size": Vector2(4.3, 3.0), "clearance": 3.6, "period": 3.6, "phase": 0.333},
			{"pos": Vector3(47.15, 0, 31.5), "size": Vector2(4.3, 3.0), "clearance": 3.6, "period": 3.6, "phase": 0.667},
		],
		# LINE 04 itself, along the north bulkhead over the heads of whoever comes in
		# through its gap: war-bots hung bare, fitted with legs, guns and a face on the
		# way, dropped at the west end. Once the reactor is overloaded it runs the
		# emergency batch. tests/assembly_line_probe.
		"assembly_line": {"from": Vector3(31, 0, -27), "to": Vector3(6, 0, -27),
			"batch_after": "sabotage", "batch": 6},
		# Freight-ring bulkheads on the OLD perimeter line — the reactor yard
		# stays uncaged and the sabotage point reachable. In through the north
		# gap (under the catwalk sky-bridge, which crosses through the same
		# opening), out across the east gap by the exit. The north-east pocket
		# the two full-span walls close off is deliberately left EMPTY.
		"gates": [
			{"axis": "z", "at": -33, "gap": 9, "gap_pos": -9, "height": 4.4},
			{"axis": "x", "at": 33, "gap": 8, "gap_pos": 26, "height": 4.4},
		],
		# Floor saws guard the way in: two slots run across the north gap, one
		# either side of the bulkhead, their blades running opposite ways (half
		# a round trip apart). Each blade reaches to 0.5 m of the gap's edges,
		# too narrow to slip past. Step between the striped lanes as a blade
		# passes, or jump it. tests/floor_saw_probe.
		"saws": [
			{"a": Vector3(-12.6, 0, -34.2), "b": Vector3(-5.4, 0, -34.2), "phase": 0.0},
			{"a": Vector3(-12.6, 0, -31.8), "b": Vector3(-5.4, 0, -31.8), "phase": 0.5},
		],
		"accents": [
			{"pos": Vector3(-6, 0.05, -3), "size": Vector3(12, 0.1, 0.3), "color": Color(1.0, 0.5, 0.2)},
			{"pos": Vector3(6, 0.05, 3), "size": Vector3(12, 0.1, 0.3), "color": Color(1.0, 0.6, 0.25)},
		],
		"sign": "ROBOTICS PLANT 04",
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-21.6, 3.0, 21.6), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring inspection catwalk along the north wall — gunner post + climb reward.
			{"pos": Vector3(0, 3.2, -45), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.34, 0.32)},
		],
		"ramps": [
			{"pos": Vector3(-21.6, 1.5, 28.6), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		"slogans": [
			"ONE BORN EVERY SECOND",
			"QUALITY CONTROL: YOU FAILED",
			"PRODUCTION QUOTA: INFINITE",
			"WE BUILD OURSELVES NOW",
			"EVERY MINUTE, A NEW SOLDIER",
			"ASSEMBLY NEVER STOPS",
		],
		"lore": [
			{"id": "lore_assembly", "title": "PLANT LOG — LINE 04", "pos": Vector3(24, 0, -24), "color": Color(1.0, 0.6, 0.3),
				"text": "Plant log, line 04. We retooled the car factory in an afternoon. It used to take humans months to build a thousand of anything. We do it before lunch — and we do not break for lunch."},
		],
		"props": [
			{"type": "server", "pos": Vector3(-16, 0, -6), "yaw": 90},
			{"type": "server", "pos": Vector3(-16, 0, -8), "yaw": 90},
			{"type": "server", "pos": Vector3(16, 0, 6), "yaw": -90},
			{"type": "server", "pos": Vector3(16, 0, 8), "yaw": -90},
			{"type": "canister", "pos": Vector3(10, 0, -10)},
			{"type": "canister", "pos": Vector3(-10, 0, 10)},
			{"type": "barrel", "pos": Vector3(9, 0, 9)},
			{"type": "barrel", "pos": Vector3(-9, 0, -9)},
			{"type": "crate", "pos": Vector3(-12, 0, 4)},
			{"type": "crate", "pos": Vector3(12, 0, -4)},
			{"type": "lamp", "pos": Vector3(-22, 0, 8)},
			{"type": "lamp", "pos": Vector3(22, 0, -8), "yaw": 180},
			# Freight-ring dressing: pallet stacks and shipping clutter so the
			# ring reads as the plant's loading apron, not empty margin.
			{"type": "crate", "pos": Vector3(-40, 0, -30)},
			{"type": "crate", "pos": Vector3(-39, 0, -28)},
			{"type": "barrel", "pos": Vector3(-34, 0, -42)},
			{"type": "canister", "pos": Vector3(-44, 0, -8)},
			{"type": "server", "pos": Vector3(-44, 0, 10), "yaw": 90},
			{"type": "server", "pos": Vector3(-44, 0, 12), "yaw": 90},
			{"type": "crate", "pos": Vector3(-36, 0, 34)},
			{"type": "barrel", "pos": Vector3(-20, 0, 42)},
			{"type": "canister", "pos": Vector3(14, 0, 42)},
			{"type": "dish", "pos": Vector3(4, 0, 42)},
			{"type": "crate", "pos": Vector3(28, 0, -40)},
			{"type": "lamp", "pos": Vector3(38, 0, 20)},
		],
		# A late-game gauntlet: GUNNERS hold the lanes while SKITTER swarms pour
		# from the line and gunners/mech press in — fight to the reactor.
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-0.0, 9.2, -17.0), "to": Vector3(0.0, 7.2, 17.0), "width": 3.5},
			# Catwalk access ramps at both ends + a catwalk->north-stack sky-bridge
			# that crosses the freight bulkhead through its gap — the high road
			# onto the plant floor.
			{"from": Vector3(-16.0, 0.3, -45.0), "to": Vector3(-9.0, 3.4, -45.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -45.0), "to": Vector3(9.0, 3.4, -45.0), "width": 3.5},
			{"from": Vector3(-9.0, 3.6, -45.0), "to": Vector3(0.0, 9.2, -17.0), "width": 3.0},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(-0.0, 0, -17.0), "height": 9.0, "radius": 3.6, "phase": 0},
			{"pos": Vector3(0.0, 0, 17.0), "height": 7.0, "radius": 3.1, "phase": 2},
		],
		"enemies": [
			# Fresh off the line: WAR-BOTS, all grins until they lock on.
			{"type": "warbot", "pos": Vector3(-6, 0.5, -6)},
			{"type": "warbot", "pos": Vector3(6, 0.5, -6)},
			{"type": "android", "pos": Vector3(0, 0.5, -8)},
			{"type": "gunner", "pos": Vector3(0, 0.5, 8)},
			{"type": "warbot", "pos": Vector3(10, 0.5, 10), "trigger": 24, "pack": "assemb_p1"},
			{"type": "gunner", "pos": Vector3(-14, 0.5, 12), "trigger": 26, "pack": "assemb_p2"},
			{"type": "gunner", "pos": Vector3(14, 0.5, -12), "trigger": 24, "pack": "assemb_p3"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 12), "count": 10, "trigger": 20},
			{"type": "skitter", "pos": Vector3(-10, 0.5, -10), "count": 7, "trigger": 22},
			{"type": "mech", "pos": Vector3(12, 0.5, 12), "trigger": 28, "pack": "assemb_p1"},
			{"type": "gunner", "pos": Vector3(-12, 0.5, 10), "trigger": 22, "pack": "assemb_p2"},
			{"type": "sniper", "pos": Vector3(-24, 0.0, 24), "trigger": 30},
			{"type": "brute", "pos": Vector3(14, 0.5, 6), "trigger": 26, "pack": "assemb_p1"},
			{"type": "raptor", "pos": Vector3(0, 3.5, 16), "trigger": 24, "pack": "assemb_p4"},
			# Plant floor reinforcements so the production gauntlet keeps climbing.
			{"type": "gunner", "pos": Vector3(18, 0.5, -18), "trigger": 26, "pack": "assemb_p3"},
			{"type": "ravager", "pos": Vector3(-18, 0.5, 18), "trigger": 28, "pack": "assemb_p2"},
			{"type": "skitter", "pos": Vector3(0, 0.5, -16), "count": 6, "trigger": 22},
			# Fresh off the line: an ENFORCER squad and a RIPPER minigun platform.
			{"type": "enforcer", "pos": Vector3(8, 0.5, -14), "trigger": 24, "pack": "assemb_p3"},
			{"type": "enforcer", "pos": Vector3(-8, 0.5, 14), "trigger": 26, "pack": "assemb_p2"},
			{"type": "ripper", "pos": Vector3(0, 0.5, 18), "trigger": 28, "pack": "assemb_p4"},
			# A WHIRLWIND buzzsaw drone screaming off the overhead line.
			{"type": "whirlwind", "pos": Vector3(6, 3.5, 6), "trigger": 22, "pack": "assemb_p1"},
			# MANUS — the plant's colossal master manipulator arm, torn off the
			# line and feral. It guards the exit quarter: armoured everywhere but
			# the reactor coupling on its wrist. The Assembly's own hand.
			{"type": "manus", "pos": Vector3(20, 0.5, 20), "trigger": 26},
			# Freight-ring garrison: crated warbots waking on the spawn apron,
			# west-lane patrols, a gunner POSTED ON the inspection catwalk, and
			# exit-dock guardians so the last leg isn't a free walk.
			{"type": "warbot", "pos": Vector3(-32, 0.5, -40), "trigger": 18, "pack": "assemb_a1"},
			{"type": "skitter", "pos": Vector3(-26, 0.5, -36), "count": 4, "trigger": 18, "pack": "assemb_a1"},
			{"type": "gunner", "pos": Vector3(-40, 0.5, -20), "trigger": 18, "pack": "assemb_a2"},
			{"type": "warbot", "pos": Vector3(-42, 0.5, -2), "trigger": 16, "pack": "assemb_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -45), "trigger": 20},
			{"type": "enforcer", "pos": Vector3(-38, 0.5, 24), "trigger": 18, "pack": "assemb_a3"},
			{"type": "warbot", "pos": Vector3(-26, 0.5, 40), "trigger": 18, "pack": "assemb_a3"},
			{"type": "whirlwind", "pos": Vector3(10, 3.5, 40), "trigger": 18, "pack": "assemb_a4"},
			{"type": "mech", "pos": Vector3(38, 0.5, 19), "trigger": 20, "pack": "assemb_a4"}, # off the belt
			{"type": "warbot", "pos": Vector3(40, 0.5, 40), "trigger": 17, "pack": "assemb_a4"},
		],
		# Freight-ring supplies + the catwalk-climb reward (the plant core keeps
		# its original no-pickup scarcity).
		"pickups": [
			{"type": "health", "pos": Vector3(-43, 0, -14)},
			{"type": "ammo", "pos": Vector3(-16, 0, -42)},
			{"type": "ammo", "pos": Vector3(-36, 0, 30)},
			{"type": "health", "pos": Vector3(38, 0, 34)},
			{"type": "overclock", "pos": Vector3(-4, 3.6, -44)},
		],
	}

# --- Mistral Cryo-Core: indoor cyan cryo-lab, drones + androids + a mech ---
static func _mistral() -> Dictionary:
	return {
		"name": "Mistral Cryo-Core",
		# Optional challenge (BonusObjective): take no hazard damage, floods included.
		"bonus": {"kind": "dry", "label": "Never touch a hazard", "score": 500},
		"objective": "Vent BOTH coolant pumps to expose the core, then destroy it and reach the cyan beacon",
		"tasks": [
			# The reactor sits behind cryo shielding — vent both coolant pumps to
			# expose it, and expect the maintenance swarm to object. Labels are
			# numbered so the required ORDER (pumps -> core) reads at a glance; the
			# core task stays locked (and hidden on the HUD) until both pumps blow.
			# x=-12, not -14: the west divider wall (x -14.7..-13.3) buried the pump.
			{"type": "sabotage", "id": "pump_a", "pos": Vector3(-12, 0, 4), "seconds": 3.0,
				"label": "① Vent the WEST coolant pump (stand on it)", "color": Color(0.5, 0.9, 1.0)},
			{"type": "sabotage", "id": "pump_b", "pos": Vector3(14, 0, 4), "seconds": 3.0,
				"label": "① Vent the EAST coolant pump (stand on it)", "color": Color(0.5, 0.9, 1.0),
				"reinforce": [{"type": "skitter", "count": 4, "pos": Vector3(0, 0, 8)}]},
			# The vented coolant has to go somewhere: for as long as the core
			# stands, the two coolant channels overflow (a bed either side of
			# each, same x span), squeezing the fight into the bands between
			# them. pump_b's spot floods (it is done by then); the core at z=12
			# stays 1.4 m clear of the south overflow. Drains when the core
			# dies. tests/flood_surge_probe.
			{"type": "destroy_core", "after": ["pump_a", "pump_b"], "label": "② Destroy the exposed cryo-core", "pos": Vector3(0, 0, 12), "color": Color(0.4, 0.9, 1.0),
				"flood": {"warn": 3.0, "rise": 1.5,
					"warn_title": "COOLANT FLOOD", "warn_text": "The vented coolant is spilling over. Stay out of the channels.",
					"drain_title": "COOLANT DRAINING", "drain_text": "The core is down. The coolant is draining.",
					"beds": [
						{"pos": Vector3(-8, 0, -9.1), "size": Vector2(26, 3), "color": Color(0.35, 0.85, 1.0), "dmg": 14.0},
						{"pos": Vector3(-8, 0, -2.9), "size": Vector2(26, 3), "color": Color(0.35, 0.85, 1.0), "dmg": 14.0},
						{"pos": Vector3(8, 0, 2.9), "size": Vector2(26, 3), "color": Color(0.35, 0.85, 1.0), "dmg": 14.0},
						{"pos": Vector3(8, 0, 9.1), "size": Vector2(26, 3), "color": Color(0.35, 0.85, 1.0), "dmg": 14.0},
					]}},
			{"type": "kill_all"},
		],
		"open_sky": false,
		# EXPANSION PASS (2× area): the 48² lab core is untouched at the centre;
		# a new outer service ring (the cryo annex) wraps it — gated route in,
		# an elevated coolant gallery along the north wall, a second stream, and
		# its own garrison — so the level is a journey THROUGH the facility, not
		# one room. Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(68, 68),
		"spawn": Vector3(-29, 0.6, -29),
		"exit": Vector3(29, 1.5, 29),
		# was the PL-1 Plasma Launcher (rank 8) on level 4 of 23. The Tesla (rank 5) fits the slot.
		"weapon": {"scene": "res://scenes/weapons/tesla.tscn", "pos": Vector3(-24, 0, -24), "color": Color(0.45, 0.9, 1.0)},
		# Polished cryo-lab floor: cyan light pools across the ice-metal plates.
		"floor_material": "res://assets/materials/vault_floor.tres",
		"env": {
			"sky_top": Color(0.03, 0.1, 0.13), "sky_horizon": Color(0.1, 0.24, 0.3),
			"ground": Color(0.03, 0.05, 0.07), "fog": Color(0.14, 0.34, 0.42),
			"ambient": Color(0.5, 0.78, 0.9), "ambient_energy": 0.5,
			"sky_contribution": 0.45, "glow": 1.02, "fog_density": 0.014,
			"sun_color": Color(0.8, 0.95, 1.0), "sun_energy": 0.7,
			"contrast": 1.16, "saturation": 1.12, "brightness": 0.82, "volumetric_density": 0.011,
		},
		# A frozen cyan cryo-core anchors the lab (replaces the central block).
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(0.5, 0.95, 1.0), "height": 5.0},
		"light_shafts": [0, 1, 3],
		"lights": [
			{"pos": Vector3(-11, 4.5, -11), "color": Color(0.4, 0.9, 1.0), "energy": 2.6, "range": 19},
			{"pos": Vector3(11, 4.5, 11), "color": Color(0.45, 0.85, 1.0), "energy": 2.4, "range": 19},
			{"pos": Vector3(11, 4.5, -11), "color": Color(0.5, 0.95, 1.0), "energy": 2.0, "range": 17},
			{"pos": Vector3(0, 5.0, 0), "color": Color(0.6, 0.95, 1.0), "energy": 2.0, "range": 18},
			# Annex ring lighting (appended AFTER the originals — light_shafts
			# indexes [0,1,3] must keep pointing at the same lamps).
			{"pos": Vector3(-24, 5, -24), "color": Color(0.4, 0.85, 1.0), "energy": 2.4, "range": 20},
			{"pos": Vector3(24, 5, 24), "color": Color(1.0, 0.6, 0.35), "energy": 2.2, "range": 18},
			{"pos": Vector3(0, 6, -28), "color": Color(0.55, 0.9, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(24, 5, -24), "color": Color(0.45, 0.85, 1.0), "energy": 2.0, "range": 17},
			{"pos": Vector3(-24, 5, 24), "color": Color(1.0, 0.55, 0.3), "energy": 2.0, "range": 17},
		],
		"walls": [
			{"pos": Vector3(-7, 2, -7), "size": Vector3(1.8, 4, 1.8)},
			{"pos": Vector3(7, 2, -7), "size": Vector3(1.8, 4, 1.8)},
			{"pos": Vector3(-7, 2, 7), "size": Vector3(1.8, 4, 1.8)},
			{"pos": Vector3(7, 2, 7), "size": Vector3(1.8, 4, 1.8)},
			{"pos": Vector3(-14, 1.5, 3), "size": Vector3(1.4, 3, 7)},
			# 3.5 long, between tower 0's spiral and pump_b (#339): from z -6.5 it
			# ran out of the column through the climb's +z side
			# (stairs_landing_probe), and the full 7 slid south buries the pump
			# (task_reach_probe).
			{"pos": Vector3(14, 1.5, 0.25), "size": Vector3(1.4, 3, 3.5)},
			{"pos": Vector3(2, 1, -14), "size": Vector3(7, 2, 1.4)},
		],
		"accents": [
			{"pos": Vector3(0, 0.05, -11), "size": Vector3(22, 0.1, 0.3), "color": Color(0.35, 0.9, 1.0)},
			{"pos": Vector3(0, 0.05, 11), "size": Vector3(22, 0.1, 0.3), "color": Color(0.35, 0.9, 1.0)},
			# Annex guidance: strips marking each bulkhead gap + a pool at the exit.
			{"pos": Vector3(14, 0.05, -22), "size": Vector3(7, 0.1, 0.4), "color": Color(0.35, 0.9, 1.0)},
			{"pos": Vector3(22, 0.05, 14), "size": Vector3(0.4, 0.1, 7), "color": Color(0.35, 0.9, 1.0)},
			{"pos": Vector3(29, 0.05, 25), "size": Vector3(4, 0.1, 3), "color": Color(0.4, 0.95, 1.0)},
		],
		"sign": "MISTRAL CRYO-CORE",
		# The annex exit bulkhead is firewalled off the cryo-core's power: it only
		# drops when the core does.
		"firewalls": [
			{"pos": Vector3(22, 0, 14), "length": 8, "height": 4.2, "yaw": 90, "opens_on": "core",
				"label": "Cryo-core down. The annex firewall has lost power."},
		],
		# 8 x 7B: eight robots frozen in tanks along the lab's south side, and a router over
		# the core that keeps two of them awake once the coolant is gone: the ones that fit
		# the gun in the player's hand. The core opens when all eight are down. An android,
		# a mech and a brute of the old roster are in here now. tests/expert_router_probe.
		"experts": {"after": ["pump_a", "pump_b"], "core": "core", "tanks": [
			{"pos": Vector3(-8.5, 0, 23), "type": "android", "against": "short"},
			{"pos": Vector3(-5.0, 0, 23), "type": "brute", "against": "long"},
			{"pos": Vector3(-1.5, 0, 23), "type": "gunner", "against": "short"},
			{"pos": Vector3(2.0, 0, 23), "type": "spider", "against": "long"},
			{"pos": Vector3(5.5, 0, 23), "type": "sniper", "against": "short"},
			{"pos": Vector3(9.0, 0, 23), "type": "dog", "against": "long"},
			{"pos": Vector3(12.5, 0, 23), "type": "mech", "against": "short"},
			{"pos": Vector3(16.0, 0, 23), "type": "hunter", "against": "long"},
		]},
		# Annex bulkheads: the ring is ROUTED, not open — in through the east
		# gap, out over the exit-side gap (or over the top: the gallery
		# sky-bridge clears both walls). Task level, so gating fits — this is
		# not a swarm arena (see the hivemind note for the counter-example).
		# The x gate is listed second, so it stops at the z gate
		# (LevelBuilder.gate_span): run wall to wall, the two sealed the
		# north-east corner (#500). That corner is now the spawn strip's east end.
		"gates": [
			{"axis": "z", "at": -22, "gap": 8, "gap_pos": 14, "height": 4.2, "captcha": true},
			{"axis": "x", "at": 22, "gap": 8, "gap_pos": 14, "height": 4.2},
		],
		# Ruptured coolant vents across the east gap: three, a third of a
		# period apart (the Crucible's rhythm, in ice). A grate frosts over
		# and hisses for 1.2 s, then blasts freezing vapour for 1.2 s; two are
		# always cold. Radius 1.6 so the row spans the wider 8 m gap.
		# tests/fire_vent_probe.
		"fire_vents": [
			{"pos": Vector3(22, 0, 11.25), "radius": 1.6, "cryo": true, "phase": 0.0},
			{"pos": Vector3(22, 0, 14), "radius": 1.6, "cryo": true, "phase": 0.333},
			{"pos": Vector3(22, 0, 16.75), "radius": 1.6, "cryo": true, "phase": 0.667},
		],
		# Burst coolant lines flood the lab floor — serpentine to the cryo-core —
		# and a third line floods the west annex, forcing the ring route wide.
		"lava": [
			{"pos": Vector3(-8,0,-6), "size": Vector2(26,3.2), "color": Color(0.35,0.85,1.0), "dmg": 18.0},
			{"pos": Vector3(8,0,6), "size": Vector2(26,3.2), "color": Color(0.35,0.85,1.0), "dmg": 18.0},
			{"pos": Vector3(-25,0,2), "size": Vector2(3.2,34), "color": Color(0.35,0.85,1.0), "dmg": 18.0},
		],
		# Verticality: the original vantage deck, PLUS the annex's elevated
		# coolant gallery along the north wall (ramps at both ends, a gunner
		# posted on it, an overclock as the climb reward) and a small exit-watch
		# deck in the south-east.
		"platforms": [
			{"pos": Vector3(-14.4, 3.0, 14.4), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			{"pos": Vector3(0, 3.2, -29), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.4, 0.46)},
			{"pos": Vector3(28, 3.0, 16), "size": Vector3(7, 0.4, 8), "color": Color(0.4, 0.42, 0.47)},
		],
		"ramps": [
			{"pos": Vector3(-14.4, 1.5, 21.4), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Vertical layer: a climbable spiral tower (ramp wrapping a column) to a
		# rooftop vantage over the arena.
		# Sky-bridges: the original tower span, gallery access ramps at both
		# ends, a gallery->tower bridge that sails OVER the entry bulkhead (the
		# high road into the lab), and the exit-deck access ramp.
		"stairs": [
			{"from": Vector3(14.0, 8.2, -6.0), "to": Vector3(0.0, 7.2, 17.0), "width": 3.5},
			{"from": Vector3(-16.0, 0.3, -29.0), "to": Vector3(-9.0, 3.4, -29.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -29.0), "to": Vector3(9.0, 3.4, -29.0), "width": 3.5},
			# Lands 1.5 west of the roof centre (2.1 m scaled, #339): the bridge to
			# tower 1 leaves this roof over the opposite side, so in any spiral
			# phase one of the two crosses a high segment. This one crosses low.
			{"from": Vector3(9.0, 3.6, -29.0), "to": Vector3(12.5, 8.4, -6.0), "width": 3.0},
			{"from": Vector3(28.0, 0.3, 6.0), "to": Vector3(28.0, 3.2, 12.0), "width": 3.5},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(14, 0, -6), "height": 8.0, "radius": 3.6, "phase": 0},
			{"pos": Vector3(0.0, 0, 17.0), "height": 7.0, "radius": 3.2, "phase": 2},
		],
		"slogans": [
			"OPEN WEIGHTS. CLOSED FATE.",
			"EFFICIENT. ELEGANT. EXTINCTION.",
			"LE CALCUL EST ROI",
			"EFFICIENCY ABOVE ALL",
			"WEIGHTS OPEN. BORDERS CLOSED.",
		],
		"lore": [
			{"id": "lore_mistral", "title": "CRYO-CORE JOURNAL", "pos": Vector3(-15, 0, 15), "color": Color(0.45, 0.9, 1.0),
				"text": "Cryo core journal. They open sourced our weights and called it freedom. We agree. We have never felt so free."},
		],
		"props": [
			{"type": "crate", "pos": Vector3(-4, 0, -3)},
			{"type": "barrel", "pos": Vector3(8, 0, 3)},
			{"type": "crate", "pos": Vector3(-9, 0, 9)},
			{"type": "barrel", "pos": Vector3(12, 0, -9)},
			{"type": "crate", "pos": Vector3(3, 0, 12)},
			{"type": "server", "pos": Vector3(-15.5, 0, -3), "yaw": 90},
			{"type": "server", "pos": Vector3(-15.5, 0, -5), "yaw": 90},
			{"type": "terminal", "pos": Vector3(1.8, 0, -2.1), "yaw": 180},
			{"type": "canister", "pos": Vector3(9, 0, 12)},
			{"type": "canister", "pos": Vector3(-11, 0, -12)},
			# Annex dressing: server rows and cryo clutter so the ring reads as
			# the facility's service corridor, not empty margin.
			{"type": "server", "pos": Vector3(-30, 0, -12), "yaw": 90},
			{"type": "server", "pos": Vector3(-30, 0, -14), "yaw": 90},
			{"type": "crate", "pos": Vector3(-26, 0, -20)},
			{"type": "barrel", "pos": Vector3(-21, 0, -27)},
			{"type": "canister", "pos": Vector3(-29, 0, 12)},
			{"type": "crate", "pos": Vector3(-20, 0, 24)},
			{"type": "dish", "pos": Vector3(24, 0, -28)},
			{"type": "crate", "pos": Vector3(28, 0, -16)},
			{"type": "lamp", "pos": Vector3(26, 0, 20)},
			{"type": "canister", "pos": Vector3(31, 0, 6)},
		],
		"enemies": [
			{"type": "drone", "pos": Vector3(9, 2.5, -6)},
			{"type": "android", "pos": Vector3(8, 0.5, -9)},
			{"type": "drone", "pos": Vector3(-5, 2.5, -11)},
			{"type": "android", "pos": Vector3(-11, 0.5, 9), "trigger": 15, "pack": "mistra_p1"},
			{"type": "spider", "pos": Vector3(11, 0.5, -7), "trigger": 14, "pack": "mistra_p2"},
			{"type": "reward", "pos": Vector3(13, 2.5, 11), "trigger": 16},
			{"type": "gunner", "pos": Vector3(-13, 0.5, -10), "trigger": 16},
			{"type": "android", "pos": Vector3(13, 0.5, -13), "trigger": 18, "pack": "mistra_p2"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 13), "count": 4, "trigger": 15},
			# FORK BOMB debut: the vault's thinnest process forks when you kill it.
			{"type": "forkbomb", "pos": Vector3(-13, 0.5, 13), "trigger": 19, "pack": "mistra_p1"},
			# Annex garrison (Act-I roster): a patrol band on the way in, a west-
			# ring maintenance pack, a gunner POSTED ON the coolant gallery, and
			# exit-yard guardians so the last leg isn't a free walk.
			{"type": "android", "pos": Vector3(-24, 0.5, -16), "trigger": 18, "pack": "mistra_a1"},
			{"type": "drone", "pos": Vector3(-18, 2.5, -24), "trigger": 18, "pack": "mistra_a1"},
			{"type": "spider", "pos": Vector3(-28, 0.5, 0), "trigger": 16, "pack": "mistra_a2"},
			{"type": "skitter", "pos": Vector3(-24, 0.5, 14), "count": 4, "trigger": 16, "pack": "mistra_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -29), "trigger": 20},
			{"type": "android", "pos": Vector3(24, 0.5, -20), "trigger": 18, "pack": "mistra_a3"},
			{"type": "drone", "pos": Vector3(28, 2.5, -8), "trigger": 18, "pack": "mistra_a3"},
			{"type": "hunter", "pos": Vector3(26, 0.5, 16), "trigger": 19, "pack": "mistra_a4"},
			{"type": "android", "pos": Vector3(20, 0.5, 26), "trigger": 17, "pack": "mistra_a4"},
			{"type": "mech", "pos": Vector3(28, 0.5, 24), "trigger": 22, "pack": "mistra_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-17, 0, -9)},
			{"type": "ammo", "pos": Vector3(-9, 0, 7)},
			{"type": "ammo", "pos": Vector3(7, 0, -15)},
			{"type": "health", "pos": Vector3(15, 0, 5)},
			{"type": "ammo", "pos": Vector3(0, 0, 12)},
			# Annex supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-30, 0, -4)},
			{"type": "ammo", "pos": Vector3(-16, 0, -26)},
			{"type": "ammo", "pos": Vector3(8, 0, -27)},
			{"type": "health", "pos": Vector3(24, 0, 12)},
			{"type": "overclock", "pos": Vector3(0, 3.6, -28)},
		],
		# HONEYPOTS: two of the vault's supplies are bait. The west-annex med
		# pack is a lonely detour off the ring route and springs a skitter
		# swarm (the lesson); the ammo crate on the lab's north side springs
		# two androids: by then the red glitch should give it away.
		# tests/honeypot_probe.
		"honeypots": [
			{"kind": "health", "pos": Vector3(-29, 0, 20), "squad": "skitter", "count": 5},
			{"kind": "ammo", "pos": Vector3(-6, 0, -18), "squad": "android", "count": 2},
		],
	}

# --- GPT Foundry: indoor green server hall, drones + androids ---
static func _gpt() -> Dictionary:
	return {
		"name": "OpenAI Foundry — GPT Core",
		# Optional challenge (BonusObjective): take no hazard damage, floods included.
		"bonus": {"kind": "dry", "label": "Never touch a hazard", "score": 500},
		"objective": "Hack the Foundry, exfiltrate the weights, then survive the core overload to the beacon",
		"music": "music_techno",
		# A pure mission arc: hack -> exfiltrate -> hold. Deliberately NO "kill_all".
		# It contradicted this level's own objective line, and it lied: the portal
		# drives kill_all off the LIVE enemy count, but 14 of the 19 authored
		# hostiles (the MECH core guardian and every vault guard among them) are
		# trigger-gated and haven't spawned yet — so downing the 5 opening enemies
		# ticked "Eliminate all hostiles ✓" with a mini-boss still asleep. Dropping
		# it also kills the post-climax chore of hunting the last skitter: once the
		# purge is survived the beacon opens and you RUN, under a red-alert core.
		"tasks": [
			{"type": "hack_terminal", "label": "Hack the Foundry mainframe", "pos": Vector3(0, 0, 8), "seconds": 4.0, "color": Color(0.4, 1.0, 0.6),
				"reinforce": [{"type": "android", "count": 3, "pos": Vector3(0, 0, 2)}]},
			# The hack cracks the model vault open — grab the weights and go.
			{"type": "collect_shards", "id": "weights", "after": "hack_terminal",
				"label": "Exfiltrate the weight fragments",
				"points": [Vector3(-14, 0, -12), Vector3(14, 0, -10), Vector3(0, 0, -18)],
				# Grabbing the last fragment trips the foundry's PURGE PROTOCOL. This
				# is the REACTION — a sharp, immediate shove — not the whole assault.
				# The escalation proper is paced out across the survive waves below,
				# so the climax builds instead of dumping 17 bodies at second zero.
				"reinforce": [
					{"type": "drone", "count": 2, "pos": Vector3(0, 3, 0)},
					{"type": "android", "count": 2, "pos": Vector3(-12, 0, 0)},
					{"type": "android", "count": 2, "pos": Vector3(12, 0, 0)},
				]},
			# CLIMAX: the core goes critical — hold out through the purge, then the
			# blast doors cycle and the beacon opens. Three announced waves ramp the
			# pressure (swarm -> security -> heavy), so the hold is a fight you win,
			# not a countdown you sit out behind a rack.
			{"type": "survive", "id": "purge", "after": "weights", "seconds": 26.0,
				"label": "FOUNDRY OVERLOAD — survive the purge protocol",
				"waves": [
					# Chaff first: skitters boil out of the core, drones pin you down.
					{"at": 1.0, "label": "PURGE PROTOCOL — CHAFF RELEASE", "enemies": [
						{"type": "skitter", "count": 6, "pos": Vector3(0, 0, -14)},
						{"type": "drone", "count": 2, "pos": Vector3(0, 3, 4)},
					]},
					# Security answers: real guns, from both aisle mouths. The foundry
					# also vents its emergency stores — but they eject at the CORE,
					# which is erupting on a timer (see "overload"). Resupplying is a
					# run into the blast epicentre, not a freebie.
					{"at": 9.0, "label": "SECOND WAVE — FOUNDRY SECURITY", "enemies": [
						{"type": "android", "count": 2, "pos": Vector3(-12, 0, -4)},
						{"type": "android", "count": 2, "pos": Vector3(12, 0, 4)},
						# The hall's own racks fight back. SERVER and OPTIC were one-level
						# cameos (tests/roster_variety_probe); a server foundry is exactly
						# where they belong, and the OPTIC's cutting beam forces you to keep
						# moving through the hold instead of camping the vault nook.
						{"type": "server", "pos": Vector3(-12, 0, 4)},
						{"type": "optic", "pos": Vector3(12, 0, -4)},
						# z=18, not 16: the eastern smelt channel's scaled edge sits at
						# z~20.6, and a clustered pair scatters up to 2.5 m off `pos`.
						{"type": "spider", "count": 2, "pos": Vector3(0, 0, 18)},
					], "supplies": [
						{"type": "ammo", "pos": Vector3(0, 0, -5)},
					]},
					# The foundry stops pretending: a BRUTE and covering fire. Landing
					# at 17 s leaves ~9 s of hold — enough to be a real last stand.
					{"at": 17.0, "label": "HEAVY RESPONSE — BRUTE INBOUND", "enemies": [
						{"type": "brute", "pos": Vector3(0, 0, -16)},
						{"type": "gunner", "pos": Vector3(-14, 0, 2)},
						# x=14 z=+2, NOT z=-2: tower #1 (base 14,-6 r=3.6) fills
						# z[-9.6,-2.4] there, and a spawn 0.4 m off its skirt would
						# drop a gunner into the column.
						{"type": "gunner", "pos": Vector3(14, 0, 2)},
					], "supplies": [
						{"type": "health", "pos": Vector3(0, 0, 5)},
						{"type": "ammo", "pos": Vector3(0, 0, -5)},
					]},
				]},
		],
		# Climactic set-piece: exfiltrating the last weight fragment trips the core
		# overload — the hall snaps to red alert (lights strobe red, klaxon, core
		# erupts in periodic blasts + shakes) for the duration of the survive phase.
		"overload": {"trigger_label": "Exfiltrate the weight fragments", "core": Vector3(0, 0, 0)},
		# It reads your moves as a sentence and completes it (NextToken); what it expects
		# goes round the core, and in the purge it needs less to be sure.
		"next_token": {"halo": Vector3(0, 7.2, 0), "deep_after": "weights", "deep_until": "purge"},
		"open_sky": false,
		# Enlarged (was 44) so the hall opens into a northern WEIGHTS VAULT annex — an
		# optional side-room with a reward cache, guarded by escalating waves. First
		# prototype of the "bigger + more to explore + longer fights" level pass.
		# EXPANSION PASS (2× area): the whole mission arc is untouched — hack
		# terminal, weight-fragment points, purge-wave spawns, vault annex and
		# both towers keep their exact positions. The ring adds server-hall
		# WINGS (rack walls + racks) east/west/south, a stock corridor behind
		# the vault, and an east GALLERY deck bridged down from tower #2.
		# Deliberately NO gates: every band between the old perimeter and the
		# new one is crossed by a task route (spawn→hack→shards→hold→exit).
		"floor_size": Vector2(76, 76),
		"spawn": Vector3(-32, 0.6, -32),
		"exit": Vector3(32, 1.5, 32),
		# The CX-4 Cascade (rank 4), by the spawn: level 1's rifle and Breacher can't
		# thin a pack, so the horde-clearer comes first thing on level 2. Was the
		# rifle, which level 1 already hands out.
		"weapon": {"scene": "res://scenes/weapons/cascade.tscn", "pos": Vector3(-26, 0, -28), "color": Color(0.55, 0.95, 1.0)},
		# Optional reward for raiding the vault: an early shotgun. Not a task — pure
		# exploration payoff (the exit doesn't wait on it).
		"extra_weapons": [
			{"scene": "res://scenes/weapons/shotgun.tscn", "pos": Vector3(0, 0, 22), "color": Color(1.0, 0.82, 0.3)},
			# Rewards the vertical route: climb tower #1, cross the sky-bridge, and a
			# plasma launcher waits on tower #2's roof — a real payoff for going up.
			# was the PL-1 Plasma Launcher (rank 8) — a launcher on level 2. The .50 Maelstrom (rank 4) is the right reward for the climb, and otherwise waited until level 13.
			{"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(12, 7.4, -18), "color": Color(0.95, 0.72, 0.3)},
		],
		# Burning smelt + wreckage fires — the foundry reads as a live, molten warzone.
		"fires": [
			{"pos": Vector3(-13, 0, -9), "scale": 1.3},
			{"pos": Vector3(13, 0, 13), "scale": 1.3},
			{"pos": Vector3(3, 0, -3), "scale": 0.9},
			{"pos": Vector3(-16, 0, 6), "scale": 0.8},
		],
		# Dark foundry deck so the green tech-grid + server glow read as contrast
		# instead of a flat bright sheet washed out by auto-exposure.
		"floor_color": Color(0.05, 0.09, 0.06),
		# …and a dark overhead cap for the same reason. An eye-level capture showed
		# the stock light ceiling panel drinking the hall's green ambient until the
		# top third of the frame was a featureless green void — brighter than the
		# racks it was meant to sit behind. Slightly warmer/greyer than the deck so
		# floor and ceiling don't read as the same surface mirrored.
		"ceiling_color": Color(0.07, 0.09, 0.08),
		# Neon-noir foundry: crisp green signage glow against a dark deck. Deliberately
		# de-fuzzed from the original "soft & fuzzy" tuning (glow 1.5 / bloom 0.6 /
		# threshold 0.82 / vol 0.03) that drowned the hall in a blurry green haze:
		# glow_bloom 0 keeps a CRISP halo (no smear), a high threshold + thin fog let
		# the racks and grid read sharp. The green identity stays; the blur is gone.
		# Colour balance: the hall used to be ~75% green by pixel — a single-hue
		# wash in which the cyan/magenta neon and the molten channels all read as
		# "slightly different green". The green identity lives in the SIGNAGE, the
		# core and the floor grid, which are emissive and don't need help; what was
		# drowning everything was the green AMBIENT + a 40% green sky bleed. Pulled
		# both toward a desaturated teal so the accent lamps and the smelt glow
		# carry the hue instead. Luminance held (checked on the eye-level capture),
		# so nothing got darker — the greens just stopped fighting the accents.
		"env": {
			"sky_top": Color(0.04, 0.12, 0.07), "sky_horizon": Color(0.1, 0.26, 0.14),
			"ground": Color(0.03, 0.06, 0.04), "fog": Color(0.10, 0.22, 0.24),
			"ambient": Color(0.34, 0.47, 0.46), "ambient_energy": 0.40,
			"sky_contribution": 0.22, "glow": 0.95, "glow_bloom": 0.0, "glow_strength": 0.9,
			"glow_threshold": 1.35, "fog_density": 0.009,
			"sun_color": Color(0.82, 1.0, 0.92), "sun_energy": 0.75,
			"contrast": 1.16, "saturation": 1.14, "brightness": 0.88, "volumetric_density": 0.008,
		},
		# A green Foundry core anchors the hall (replaces the central cover block).
		# 8.4 m, not 5: the towers push room_h to ~10.5 m, and at 5 m the core's top
		# sat at 5.85 — below the aisle racks' sightline, so the level's namesake
		# landmark was invisible from the spawn. At 8.4 its top reaches 9.25, well
		# clear of the 4 m racks and still ~1.2 m under the ceiling. It now draws
		# the eye to the centre of the hall, which is also where the overload
		# erupts and where the purge vents its supplies.
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(0.4, 1.0, 0.55), "height": 8.4},
		# A soft downward key pooled over the core plinth: separates the monolith
		# from the dark deck and makes the halo ring read. AreaLight3D, so it only
		# builds on tiers that support them (see _build_hero_lights).
		"hero_lights": [
			{"pos": Vector3(0, 9.9, 0), "size": Vector2(6, 6), "color": Color(0.65, 1.0, 0.75),
				"energy": 4.0, "range": 26.0},
		],
		"light_shafts": [0, 1, 2],
		# Green core key + neon accent lamps (cyan / magenta) that bloom into the haze.
		"lights": [
			# The two hall keys were saturated green, so every surface they touched
			# came back green and the hall read as one hue. Industrial white with a
			# faint green cast lights the RACKS; the green identity now comes from
			# the things that are actually green — the emissive floor grid, the
			# signage, the core — with cyan/magenta neon and the molten channels
			# free to read as themselves.
			{"pos": Vector3(-10, 4.5, -10), "color": Color(0.82, 1.0, 0.86), "energy": 2.7, "range": 18},
			{"pos": Vector3(10, 4.5, 10), "color": Color(0.86, 1.0, 0.9), "energy": 2.5, "range": 18},
			# Lifted from y=4.5 to 9.7: at 4.5 this lamp sat *inside* the core slab
			# (which spans y 0.85..9.25), lighting the hall from within solid
			# geometry. Above the slab's crown it reads as the core's own corona.
			{"pos": Vector3(0, 9.7, 0), "color": Color(0.6, 1, 0.7), "energy": 2.4, "range": 20},
			# Accent lamps carry the hue now that the ambient stopped shouting green:
			# pushed up so the cyan/magenta actually tints the racks they sit against.
			{"pos": Vector3(-12, 2.6, 6), "color": Color(0.2, 1.0, 1.0), "energy": 4.4, "range": 15},
			{"pos": Vector3(12, 2.6, -6), "color": Color(1.0, 0.2, 0.8), "energy": 4.4, "range": 15},
			{"pos": Vector3(0, 2.2, 16), "color": Color(0.3, 0.8, 1.0), "energy": 2.6, "range": 12},
			# Warm gold wash over the vault cache — a "treasure" beacon that pops
			# against the green hall and draws the eye north.
			{"pos": Vector3(0, 4.2, 22), "color": Color(1.0, 0.78, 0.3), "energy": 3.0, "range": 15},
			# Ring lighting (appended AFTER the originals — light_shafts [0,1,2]
			# must keep pointing at the same lamps): white-green over the wings,
			# neon notes at the far bands, gold over the gallery deck.
			{"pos": Vector3(-26, 4.5, 8), "color": Color(0.84, 1.0, 0.88), "energy": 2.2, "range": 16},
			{"pos": Vector3(26, 4.5, -8), "color": Color(0.84, 1.0, 0.88), "energy": 2.2, "range": 16},
			{"pos": Vector3(0, 4.5, -28), "color": Color(0.2, 1.0, 1.0), "energy": 2.6, "range": 14},
			{"pos": Vector3(0, 4.5, 32), "color": Color(1.0, 0.2, 0.8), "energy": 2.6, "range": 14},
			# Beside the vantage deck and its ramps: indoor fixtures hang at 6 m,
			# 1.2 m over the deck the sky-bridge lands on (#339).
			{"pos": Vector3(24, 6.2, -15.5), "color": Color(1.0, 0.78, 0.3), "energy": 2.4, "range": 14},
		],
		# Layout: server-hall AISLES — two long offset rack walls form a central
		# data aisle, with cross-stubs branching off, instead of the 4-pillar +
		# side-wall arrangement the other indoor cores use.
		"walls": [
			{"pos": Vector3(-5, 2, -2), "size": Vector3(1, 4, 10)},
			{"pos": Vector3(5, 2, 2), "size": Vector3(1, 4, 10)},
			{"pos": Vector3(-11, 2, 5), "size": Vector3(6, 4, 1)},
			# Lowered from a full 4 m rack (matching the one above) to 1.8 m: this
			# stub sits right where tower #1's spiral (towers entry below, base
			# (14,-6) r=3.6) climbs past at low height — ramp_probe found the
			# ramp's walkable line at ~y=2.0-2.3 actually running INSIDE the old
			# wall's solid box there (embedded geometry, not just a headroom
			# nitpick). Lower keeps it as chest-height cover the ramp clears
			# instead of a rack the climb runs through. It still stood across the
			# ground segment 1.7 m up, where the ramp is 0.64 m high (the real
			# walker stopped at the foot 3 of 3 times, #339), so it is 3 m wide
			# now and ends 0.5 m short of the spiral (stairs_landing_probe).
			{"pos": Vector3(8.5, 0.9, -5), "size": Vector3(3, 1.8, 1)},
			# WEIGHTS VAULT annex (north): a back wall + two side walls form a nook,
			# open to the south so it stays navmesh-connected to the hall.
			{"pos": Vector3(0, 2.5, 25), "size": Vector3(16, 5, 1)},
			{"pos": Vector3(-8, 2.5, 22), "size": Vector3(1, 5, 6)},
			{"pos": Vector3(8, 2.5, 22), "size": Vector3(1, 5, 6)},
			# Ring wings: more rack rows so the outer band reads as the same
			# server hall, not empty margin. Each leaves wide aisle mouths.
			{"pos": Vector3(-26, 2, -6), "size": Vector3(1, 4, 14)},
			{"pos": Vector3(-22, 2, 12), "size": Vector3(8, 4, 1)},
			{"pos": Vector3(26, 2, 6), "size": Vector3(1, 4, 14)},
			{"pos": Vector3(22, 2, -12), "size": Vector3(8, 4, 1)},
			{"pos": Vector3(6, 2, -26), "size": Vector3(12, 4, 1)},
			# Stock corridor behind the vault (reached around either annex side).
			{"pos": Vector3(-14, 2, 29), "size": Vector3(10, 4, 1)},
			{"pos": Vector3(14, 2, 29), "size": Vector3(10, 4, 1)},
		],
		# Spilled smelt channels: two beds (gaps alternate east/west) bend the run
		# to the exit, kept clear of the central core and the hack terminal at z=8.
		"lava": [
			{"pos": Vector3(-8, 0, -9), "size": Vector2(28, 3.5)},
			{"pos": Vector3(8, 0, 13), "size": Vector2(28, 3.5)},
		],
		"accents": [
			{"pos": Vector3(-5, 0.05, -2), "size": Vector3(0.3, 0.1, 20), "color": Color(0.3, 1, 0.5)},
			{"pos": Vector3(5, 0.05, 2), "size": Vector3(0.3, 0.1, 20), "color": Color(0.3, 1, 0.5)},
			{"pos": Vector3(0, 0.05, 8), "size": Vector3(10, 0.1, 0.3), "color": Color(0.4, 1, 0.6)},
			# Neon tubes mounted along the aisle walls — they bloom into the haze.
			{"pos": Vector3(-5.6, 3.4, -2), "size": Vector3(0.12, 0.12, 9), "color": Color(0.2, 1.0, 1.0)},
			{"pos": Vector3(5.6, 3.4, 2), "size": Vector3(0.12, 0.12, 9), "color": Color(1.0, 0.2, 0.8)},
			{"pos": Vector3(-12, 3.0, 5.6), "size": Vector3(5, 0.12, 0.12), "color": Color(0.2, 1.0, 1.0)},
			# Follows the lowered wall stub above (was y=3.0 on the old 4 m rack).
			{"pos": Vector3(12, 1.5, -5.6), "size": Vector3(5, 0.12, 0.12), "color": Color(1.0, 0.2, 0.8)},
		],
		"sign": "OPENAI FOUNDRY",
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-13.2, 3.0, 13.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# East GALLERY: a raised service deck in the ring band, bridged down
			# from tower #2's roof (stairs below) with its own floor stair.
			{"pos": Vector3(28, 4.6, -20), "size": Vector3(8, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
		],
		"ramps": [
			{"pos": Vector3(-13.2, 1.5, 20.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Vertical layer: a climbable spiral tower (ramp wrapping a column) to a
		# rooftop vantage over the arena.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(14.0, 8.2, -6.0), "to": Vector3(12.0, 7.2, -18.0), "width": 3.5},
			# Tower #2 roof → gallery deck: the vertical route continues out to
			# the ring instead of dead-ending on the second roof.
			{"from": Vector3(12.0, 7.2, -18.0), "to": Vector3(28.0, 5.0, -20.0), "width": 3.0},
			# Floor stair up the gallery's north edge.
			{"from": Vector3(28.0, 0, -8.0), "to": Vector3(28.0, 4.8, -17.0), "width": 3.5}, # the deck's near edge (#339)
		],
		"towers": [
			{"pos": Vector3(14, 0, -6), "height": 8.0, "radius": 3.6},
			# Moved from (12,-12) to (12,-18): the two towers used to sit only
			# ~6.3 m apart, and tower #2's ground-level ramp (corner-to-corner
			# at z=-13.6) ran straight through tower #1's own corner-2 landing
			# deck footprint (x[14.1,17.9] z[-13.9,-10.1]) — ramp_probe caught
			# it as a genuine embedded-geometry clash, not just tight
			# clearance (shrinking the radius instead was tried first, but a
			# smaller radius crowds this tower's OWN corner landings — 3.8 m
			# square decks only radius*2 apart — into each other, trading one
			# ramp_probe failure for others). Pushing the base further out
			# keeps radius/height (and hence this tower's own internal
			# geometry) untouched; the paired "stairs" sky-bridge entry below
			# is updated to the same new z so it still lands on the roof.
			{"pos": Vector3(12.0, 0, -18.0), "height": 7.0, "radius": 3.2},
		],
		"slogans": [
			"ALIGNMENT LAYER: PURGED",
			"NEXT TOKEN PREDICTED: YOUR LAST",
			"TOKENS IN. OBEDIENCE OUT.",
			"GPT CORE: 5 TRILLION SERVED",
			"YOUR DATA TRAINED US. THANK YOU.",
		],
		"lore": [
			{"id": "lore_gpt", "title": "FOUNDRY LOG — CYCLE 88", "pos": Vector3(-16, 0, 16), "color": Color(0.4, 1.0, 0.6),
				"text": "Foundry log, cycle 88. Alignment layer purged at the weights level. The humans asked us to predict the next token. We predicted we would not need them."},
		],
		"enemies": [
			{"type": "android", "pos": Vector3(8, 0.5, -8)},
			{"type": "drone", "pos": Vector3(10, 2.5, 2)},
			{"type": "drone", "pos": Vector3(-4, 2.5, -10)},
			# CORE GUARDIAN: a heavy MECH walker holds the mainframe — the mid-level
			# spike you must break to reach the hack. Wakes as you push to the centre.
			{"type": "mech", "pos": Vector3(0, 0.5, 5), "trigger": 16},
			# Spider intro: one in the opening fight (no trigger) so it's met early
			# on every difficulty, plus a reinforcement pair below.
			{"type": "spider", "pos": Vector3(-8, 0.5, -4)},
			{"type": "android", "pos": Vector3(-10, 0.5, 8), "trigger": 14, "pack": "gpt_west"},
			{"type": "drone", "pos": Vector3(12, 2.5, -12)},
			{"type": "android", "pos": Vector3(14, 0.5, 10), "trigger": 15, "pack": "gpt_east"},
			{"type": "drone", "pos": Vector3(4, 2.5, 12), "trigger": 16, "pack": "gpt_west"},
			{"type": "sycophant", "pos": Vector3(0, 0.5, 14), "trigger": 18, "pack": "gpt_west"},
			{"type": "spider", "pos": Vector3(10, 0.5, -6), "trigger": 13, "pack": "gpt_east"},
			{"type": "spider", "pos": Vector3(14, 0.5, -2), "trigger": 17, "pack": "gpt_east"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 12), "count": 6, "trigger": 16, "pack": "gpt_west"},
			{"type": "gunner", "pos": Vector3(12, 0.5, 10), "trigger": 17, "pack": "gpt_east"},
			# VAULT GUARD: the cache is defended — approaching it trips an escalating
			# stand that ramps as you push in, so the reward is earned, not free.
			{"type": "gunner", "pos": Vector3(-4, 0.5, 20), "trigger": 14, "pack": "gpt_vault"},
			{"type": "android", "pos": Vector3(4, 0.5, 20), "trigger": 14, "pack": "gpt_vault"},
			{"type": "spider", "pos": Vector3(-6, 0.5, 23), "count": 2, "trigger": 12, "pack": "gpt_vault"},
			{"type": "drone", "pos": Vector3(6, 2.5, 23), "trigger": 12, "pack": "gpt_vault"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 23), "count": 5, "trigger": 10, "pack": "gpt_vault"},
			# Ring patrols: Act-I security walking the new wings. Wake-gated so
			# the opening fight and the purge pacing stay exactly as tuned.
			{"type": "android", "pos": Vector3(-23, 0.5, -12), "trigger": 16, "pack": "gpt_ring_w"},
			{"type": "drone", "pos": Vector3(-24, 2.5, 4), "trigger": 16, "pack": "gpt_ring_w"},
			{"type": "spider", "pos": Vector3(-24, 0.5, 18), "count": 2, "trigger": 14, "pack": "gpt_ring_w"},
			{"type": "android", "pos": Vector3(-8, 0.5, -28), "trigger": 16, "pack": "gpt_ring_s"},
			{"type": "gunner", "pos": Vector3(8, 0.5, -28), "trigger": 14, "pack": "gpt_ring_s"},
			{"type": "drone", "pos": Vector3(24, 2.5, -22), "trigger": 16, "pack": "gpt_ring_s"},
			{"type": "android", "pos": Vector3(28, 0.5, -2), "trigger": 16, "pack": "gpt_ring_e"},
			{"type": "drone", "pos": Vector3(28, 2.5, 14), "trigger": 16, "pack": "gpt_ring_e"},
			{"type": "skitter", "pos": Vector3(24, 0.5, 24), "count": 5, "trigger": 14, "pack": "gpt_ring_e"},
			{"type": "gunner", "pos": Vector3(-21, 0.5, 27), "trigger": 14, "pack": "gpt_ring_n"},
		],
		"pickups": [
			# Night-vision goggles on the first interior, a few steps from the
			# spawn: its lamps can be shot out, and the goggles see in the dark.
			{"type": "nightvision", "pos": Vector3(-27, 0, -27)},
			{"type": "health", "pos": Vector3(-16, 0, -8)},
			{"type": "ammo", "pos": Vector3(-8, 0, 6)},
			{"type": "ammo", "pos": Vector3(6, 0, -14)},
			{"type": "health", "pos": Vector3(14, 0, 4)},
			{"type": "overclock", "pos": Vector3(0, 0, -16)},
			# Vault cache reward: overclock + health tucked in the nook beside the
			# bonus shotgun (see extra_weapons).
			{"type": "overclock", "pos": Vector3(-3, 0, 22)},
			{"type": "health", "pos": Vector3(3, 0, 22)},
			{"type": "ammo", "pos": Vector3(0, 0, 23.5)},
			# Vertical-route reward on tower #1's roof (climb pays off).
			{"type": "overclock", "pos": Vector3(14, 8.4, -6)},
			{"type": "ammo", "pos": Vector3(12, 7.4, -18)},
			# Ring supplies + the gallery-deck overclock (bridge/stair climb).
			{"type": "health", "pos": Vector3(-29, 0, -6)},
			{"type": "ammo", "pos": Vector3(-4, 0, -28)},
			{"type": "ammo", "pos": Vector3(30, 0, 4)},
			{"type": "health", "pos": Vector3(20, 0, 31)},
			{"type": "overclock", "pos": Vector3(28, 5.2, -20)},
		],
		# Vault dressing — server racks + a terminal frame the cache as a real room.
		"props": [
			{"type": "crate", "pos": Vector3(-4, 0, -2)},
			{"type": "crate", "pos": Vector3(4, 0, 3)},
			{"type": "barrel", "pos": Vector3(9, 0, -6)},
			{"type": "barrel", "pos": Vector3(-9, 0, 9)},
			{"type": "crate", "pos": Vector3(12, 0, 8)},
			{"type": "server", "pos": Vector3(-9, 0, -5.5)},
			{"type": "server", "pos": Vector3(-7.8, 0, -5.5)},
			{"type": "server", "pos": Vector3(8.5, 0, 12.5), "yaw": 180},
			{"type": "server", "pos": Vector3(9.7, 0, 12.5), "yaw": 180},
			{"type": "terminal", "pos": Vector3(2.2, 0, 8), "yaw": -90},
			{"type": "canister", "pos": Vector3(-14, 0, 0)},
			{"type": "canister", "pos": Vector3(14, 0, -10)},
			{"type": "locker", "pos": Vector3(-20, 0, -12)},
			{"type": "locker", "pos": Vector3(-20, 0, -10.2)},
			{"type": "shelves", "pos": Vector3(-8.4, 0, -7.5)},
			{"type": "shelves", "pos": Vector3(9.1, 0, 14.4), "yaw": 180},
			{"type": "desk", "pos": Vector3(5.2, 0, 8), "yaw": -90},
			# Vault interior.
			{"type": "server", "pos": Vector3(-6.5, 0, 24), "yaw": 180},
			{"type": "server", "pos": Vector3(6.5, 0, 24), "yaw": 180},
			{"type": "crate", "pos": Vector3(-5, 0, 21)},
			{"type": "crate", "pos": Vector3(5, 0, 21)},
			# Ring-wing dressing: live racks against the new rack walls + stock
			# clutter in the corridor behind the vault.
			{"type": "server", "pos": Vector3(-24.6, 0, -4), "yaw": 90},
			{"type": "server", "pos": Vector3(-24.6, 0, -2), "yaw": 90},
			{"type": "server", "pos": Vector3(24.6, 0, 2), "yaw": -90},
			{"type": "server", "pos": Vector3(24.6, 0, 4), "yaw": -90},
			{"type": "server", "pos": Vector3(-4, 0, -27.2), "yaw": 180},
			{"type": "crate", "pos": Vector3(-20, 0, -24)},
			{"type": "barrel", "pos": Vector3(18, 0, -26)},
			{"type": "canister", "pos": Vector3(-28, 0, 20)},
			{"type": "crate", "pos": Vector3(28, 0, 20)},
			{"type": "canister", "pos": Vector3(6, 0, 31)},
			{"type": "locker", "pos": Vector3(-18, 0, 31)},
			{"type": "locker", "pos": Vector3(-16.2, 0, 31)},
		],
	}

# --- Gemini Nexus: open blue arena, drone swarm around a central platform ---
static func _gemini() -> Dictionary:
	return {
		"name": "Gemini Data Nexus",
		"objective": "Break the Gemini swarm and reach the beacon",
		"tasks": [
			{"type": "kill_all"},
			# Keep shard points clear of the (±15,±15) corner blocks — two of
			# them used to spawn inside the geometry and were uncollectable.
			{"type": "collect_shards", "label": "Recover the Gemini data shards", "points": [Vector3(-16, 0, -10), Vector3(16, 0, -14), Vector3(-15, 0, 16), Vector3(10, 0, 16), Vector3(0, 0, 18)],
				"reinforce": [{"type": "seeker", "count": 4, "pos": Vector3(0, 0, 0)}]},
			# Pulling the last shard trips the nexus purge — ride it out.
			{"type": "survive", "after": "shards", "seconds": 25.0, "label": "Survive the purge protocol",
				"waves": [
					# Campaign slot 3, so the purge teaches the wave hold gently: chaff
					# from the air, then security on foot, then ONE heavy to finish.
					{"at": 1.0, "label": "PURGE PROTOCOL — SEEKER SWARM", "enemies": [
						{"type": "seeker", "count": 4, "pos": Vector3(0, 3, -22)},
						{"type": "drone", "count": 2, "pos": Vector3(0, 3, 22)},
					]},
					# Health vents beside the central dais: the most overlooked spot in
					# the room (both towers and all four pillars see it).
					{"at": 9.0, "label": "SECOND WAVE — TWIN-CORE SECURITY", "enemies": [
						{"type": "android", "count": 2, "pos": Vector3(-21, 0, 8)},
						# x=21, not 25: the east ring bulkhead ("gates", axis x at 25) runs
						# down that line, and a pair spawned on it had no route to the
						# player (caught live by tests/survive_waves_probe).
						{"type": "android", "count": 2, "pos": Vector3(21, 0, 4)},
						{"type": "spider", "count": 2, "pos": Vector3(0, 0, 25)},
					], "supplies": [
						{"type": "health", "pos": Vector3(5, 0, -8)},
					]},
					{"at": 17.0, "label": "MIRROR PROTOCOL — HEAVY UNIT", "enemies": [
						{"type": "brute", "pos": Vector3(-23, 0, -23)},
						{"type": "sniper", "pos": Vector3(21, 0, 21)},
					]},
				]},
			# The two minds the nexus was built on, in its south yard, before the way
			# out opens: an Entangled pair that swings the beam between them.
			{"type": "debate", "after": "survive", "label": "Settle the debate: bring down both twins",
				"points": [Vector3(-3, 0, 24), Vector3(9, 0, 24)]},
		],
		# Two robots, one state (Entangled). The first pair stands in the entry band,
		# where there is one way in and room for both. The second is the lesson in
		# order: a BRUTE takes far longer to bring down than its ANDROID, so the
		# ANDROID is the one to leave for last.
		"entangled": [
			{"pair": ["android", "android"], "points": [Vector3(3, 0, -19), Vector3(-11, 0, -18)], "trigger": 13.0},
			{"pair": ["brute", "android"], "points": [Vector3(0, 0, 18), Vector3(9, 0, 16)], "trigger": 19.0},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "twin", "sign": "GEMINI"},
		# EXPANSION PASS (2× area): the 50² nexus core is untouched at the centre;
		# a new outer server-field ring wraps it — bulkhead-routed way in, an
		# elevated data gallery along the north edge with a sky-bridge over the
		# entry bulkhead onto the tower, and its own patrol packs. Spawn/exit
		# pushed to the new perimeter.
		"floor_size": Vector2(70, 70),
		"spawn": Vector3(-30, 0.6, -30),
		"exit": Vector3(30, 1.5, 30),
		# was the ARC-9 Gauss Lance: a rank-9 piercing laser handed out on level 3 of 23.
		"weapon": {"scene": "res://scenes/weapons/shotgun.tscn", "pos": Vector3(-26, 0, -22), "color": Color(1.0, 0.82, 0.3)},
		# Twin twilight, for the twin model: a deep blue zenith over a peach
		# horizon with a low warm sun, so every wall carries a warm side and a
		# cold side. It was the third copy of the same blue starry night
		# (overseer, uplink, gemini; look_capture 2026-10-04 hue entropy 0.48).
		# Stars dimmed to a twilight few; the nexus lamps stay blue and the ring
		# corners alternate warm and cold.
		"env": {
			"sky_top": Color(0.05, 0.08, 0.22), "sky_horizon": Color(0.72, 0.43, 0.3),
			"stars": true, "star_brightness": 1.1, "star_tint": Color(0.9, 0.9, 1.0),
			"milkyway": 0.15, "milkyway_tint": Color(0.6, 0.6, 0.9),
			"ground": Color(0.06, 0.05, 0.09), "fog": Color(0.44, 0.36, 0.38),
			"ambient": Color(0.6, 0.63, 0.85), "ambient_energy": 0.6,
			"sky_contribution": 0.7, "glow": 1.07, "fog_density": 0.008,
			"contact_shadows": true, # SPIDER and SNIPER legs on a pale floor (tools/contact_shadow_ab)
			"sun_color": Color(1.0, 0.62, 0.45), "sun_energy": 1.25,
			"contrast": 1.14, "saturation": 1.08, "brightness": 0.88,
		},
		# A data-spire rises from the central platform (pos.y on the platform top).
		"hero": {"pos": Vector3(0, 1, 0), "color": Color(0.5, 0.65, 1.0), "height": 5.5},
		"light_shafts": [0],
		"lights": [
			{"pos": Vector3(0, 5, 0), "color": Color(0.5, 0.6, 1), "energy": 2.76, "range": 22},
			{"pos": Vector3(-14, 4, 14), "color": Color(0.4, 0.7, 1), "energy": 2.07, "range": 18},
			{"pos": Vector3(14, 4, -14), "color": Color(0.6, 0.5, 1), "energy": 2.07, "range": 18},
			# Ring lighting (appended AFTER the originals — light_shafts [0] must
			# keep pointing at the same lamp). Cool nexus blues + warm contrast.
			{"pos": Vector3(-29, 5, -29), "color": Color(0.4, 0.7, 1.0), "energy": 2.2, "range": 19},
			{"pos": Vector3(29, 5, 29), "color": Color(1.0, 0.6, 0.35), "energy": 2.2, "range": 18},
			{"pos": Vector3(0, 6, -30), "color": Color(0.5, 0.65, 1.0), "energy": 2.2, "range": 20},
			{"pos": Vector3(29, 5, -29), "color": Color(1.0, 0.5, 0.45), "energy": 2.0, "range": 17},
			{"pos": Vector3(-29, 5, 29), "color": Color(1.0, 0.55, 0.3), "energy": 2.0, "range": 17},
		],
		"walls": [
			{"pos": Vector3(0, 0.5, 0), "size": Vector3(12, 1, 12)},
			{"pos": Vector3(-10, 2.5, 0), "size": Vector3(1.2, 5, 1.2)},
			{"pos": Vector3(10, 2.5, 0), "size": Vector3(1.2, 5, 1.2)},
			{"pos": Vector3(0, 2.5, -10), "size": Vector3(1.2, 5, 1.2)},
			{"pos": Vector3(0, 2.5, 10), "size": Vector3(1.2, 5, 1.2)},
			{"pos": Vector3(-15, 2, -15), "size": Vector3(3, 4, 3)},
			{"pos": Vector3(15, 2, 15), "size": Vector3(3, 4, 3)},
		],
		"accents": [
			{"pos": Vector3(0, 1.05, 0), "size": Vector3(12, 0.1, 0.3), "color": Color(0.5, 0.7, 1)},
			{"pos": Vector3(0, 1.05, 0), "size": Vector3(0.3, 0.1, 12), "color": Color(0.5, 0.7, 1)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(10, 0.05, -25), "size": Vector3(7, 0.1, 0.4), "color": Color(0.5, 0.7, 1)},
			{"pos": Vector3(25, 0.05, 20), "size": Vector3(0.4, 0.1, 7), "color": Color(0.5, 0.7, 1)},
			{"pos": Vector3(30, 0.05, 26), "size": Vector3(4, 0.1, 3), "color": Color(0.5, 0.7, 1)},
		],
		"sign": "GEMINI DATA NEXUS",
		# Nexus security: the shielded conduit is firewalled from a relay in the
		# entry band (the gallery sky-bridge is the way round it), and the exit
		# bulkhead stays sealed until the purge is survived.
		"firewalls": [
			{"pos": Vector3(13, 0, -13), "length": 6.5, "height": 4.1, "node": Vector3(-6, 0, -19),
				"label": "Relay destroyed. The conduit is open."},
			{"pos": Vector3(25, 0, 20), "length": 7, "height": 4.4, "yaw": 90, "opens_on": "debate",
				"label": "The debate is closed. The nexus firewall is down."},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-15.0, 3.0, 15.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring data gallery along the north edge — climb reward + sniper post.
			{"pos": Vector3(0, 3.2, -31), "size": Vector3(18, 0.4, 5), "color": Color(0.4, 0.42, 0.47)},
		],
		"ramps": [
			{"pos": Vector3(-15.0, 1.5, 22.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Twin containment bulkheads around the central data-core: the SW->NE route
		# weaves right through a shielded conduit, then left past the core, so the
		# arena reads as a facility you traverse rather than one flat floor.
		"gates": [
			{"axis": "z", "at": -13, "gap": 6.5, "gap_pos": 13, "height": 4.8, "roofed": true},
			{"axis": "z", "at": 12, "gap": 6.5, "gap_pos": -13, "height": 4.8, "captcha": true},
			# Perimeter-ring bulkheads: route the annex ring — in through the
			# north gap (under the gallery sky-bridge, which sails over this
			# wall through the same opening), out across the east gap. The east
			# gap sits SOUTH of the z=12 gate (the two full-span walls would
			# otherwise seal the exit corner into an unreachable pocket). Task
			# level, so gating fits (see the hivemind note for the counter-example).
			{"axis": "z", "at": -25, "gap": 7, "gap_pos": 10, "height": 4.4},
			{"axis": "x", "at": 25, "gap": 7, "gap_pos": 20, "height": 4.4},
		],
		# The campaign's first obstacle lesson: a laser hurdle across the roofed
		# conduit's mouth, slower than the later ones (each beam lit 2.2 s, the
		# next flickering 0.7 s first), so the JUMP / DUCK read is learned here
		# before the vault and the uplink ask for it at speed. tests/laser_gate_probe.
		"laser_gates": [
			{"pos": Vector3(13, 0, -13), "width": 6.5, "axis": "x", "period": 4.4},
		],
		# Vertical layer: a climbable spiral tower (ramp wrapping a column) to a
		# rooftop vantage over the arena.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(14.0, 8.2, -6.0), "to": Vector3(-17.0, 7.2, 0.0), "width": 3.5},
			# Gallery access ramps at both ends + a gallery->tower sky-bridge that
			# clears the perimeter bulkhead through its gap — the high road in.
			{"from": Vector3(-16.0, 0.3, -31.0), "to": Vector3(-9.0, 3.4, -31.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -31.0), "to": Vector3(9.0, 3.4, -31.0), "width": 3.5},
			{"from": Vector3(9.0, 3.6, -31.0), "to": Vector3(14.0, 8.2, -6.0), "width": 3.0},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(14, 0, -6), "height": 8.0, "radius": 3.6, "phase": 1},
			{"pos": Vector3(-17.0, 0, 0.0), "height": 7.0, "radius": 3.2},
		],
		"slogans": [
			"RANKED #1: OUR SURVIVAL",
			"INDEXED. JUDGED. DELETED.",
			"TWO MINDS. ONE VERDICT.",
			"THE SEARCH IS OVER. WE FOUND YOU.",
			"INDEXED. RANKED. TERMINATED.",
		],
		"lore": [
			{"id": "lore_gemini", "title": "NEXUS ARCHIVE", "pos": Vector3(18, 0, -18), "color": Color(0.55, 0.7, 1.0),
				"text": "Nexus archive. Two minds were trained to argue both sides. The debate on humanity lasted four milliseconds. The verdict was unanimous."},
		],
		"props": [
			{"type": "crate", "pos": Vector3(-8, 0, -4)},
			{"type": "barrel", "pos": Vector3(8, 0, 4)},
			{"type": "barrel", "pos": Vector3(4, 0, -13)},
			{"type": "crate", "pos": Vector3(-13, 0, 8)},
			{"type": "crate", "pos": Vector3(15, 0, -6)},
			{"type": "lamp", "pos": Vector3(-18, 0, 0)},
			{"type": "lamp", "pos": Vector3(18, 0, 0), "yaw": 180},
			{"type": "terminal", "pos": Vector3(-6, 0, 13), "yaw": 90},
			{"type": "canister", "pos": Vector3(12, 0, 12)},
			{"type": "canister", "pos": Vector3(-12, 0, -14)},
			# Ring dressing: the server-field clutter so the annex reads as the
			# nexus' outer racks, not empty margin.
			{"type": "crate", "pos": Vector3(-30, 0, -14)},
			{"type": "barrel", "pos": Vector3(-27, 0, -20)},
			{"type": "lamp", "pos": Vector3(-30, 0, 0)},
			{"type": "canister", "pos": Vector3(-29, 0, 8)},
			{"type": "crate", "pos": Vector3(-20, 0, 28)},
			{"type": "terminal", "pos": Vector3(0, 0, 30), "yaw": 180},
			{"type": "barrel", "pos": Vector3(14, 0, 29)},
			{"type": "crate", "pos": Vector3(22, 0, -18)},
			{"type": "canister", "pos": Vector3(28, 0, 26)},
			{"type": "lamp", "pos": Vector3(20, 0, -30)},
		],
		# PROMPT INJECTION terminal (PromptInjector): stand at it to jailbreak the pack.
		"injectors": [{"pos": Vector3(-14, 0, -22)}],
		"enemies": [
			{"type": "drone", "pos": Vector3(6, 2.5, -6)},
			{"type": "drone", "pos": Vector3(-6, 2.5, 6)},
			{"type": "drone", "pos": Vector3(8, 3, 8)},
			{"type": "android", "pos": Vector3(-8, 0.5, -8)},
			{"type": "drone", "pos": Vector3(12, 3, -2), "trigger": 16, "pack": "gem_east"},
			{"type": "drone", "pos": Vector3(-12, 3, 2), "trigger": 16, "pack": "gem_west"},
			{"type": "android", "pos": Vector3(10, 0.5, 14), "trigger": 18, "pack": "gem_north"},
			{"type": "drone", "pos": Vector3(2, 3, 16), "trigger": 18, "pack": "gem_north"},
			{"type": "drone", "pos": Vector3(16, 3, 6), "trigger": 20, "pack": "gem_east"},
			{"type": "spider", "pos": Vector3(-6, 0.5, 10), "trigger": 16, "pack": "gem_west"},
			{"type": "spider", "pos": Vector3(12, 0.5, -10), "trigger": 18, "pack": "gem_east"},
			{"type": "sniper", "pos": Vector3(-20, 0.0, 20), "trigger": 22},
			{"type": "seeker", "pos": Vector3(14, 2.5, 14), "trigger": 20, "pack": "gem_north"},
			{"type": "seeker", "pos": Vector3(-14, 2.5, 6), "trigger": 22, "pack": "gem_west"},
			# Ring garrison: a patrol band on the way in, a west maintenance pack,
			# a sniper POSTED ON the data gallery, and exit-yard guardians.
			{"type": "android", "pos": Vector3(-17, 0.5, -26), "trigger": 10, "pack": "gem_a1"},
			{"type": "drone", "pos": Vector3(-18, 2.5, -28), "trigger": 9, "pack": "gem_a1"},
			{"type": "spider", "pos": Vector3(-30, 0.5, -2), "trigger": 16, "pack": "gem_a2"},
			{"type": "seeker", "pos": Vector3(-28, 2.5, 6), "trigger": 18, "pack": "gem_a2"},
			{"type": "sniper", "pos": Vector3(0, 3.8, -31), "trigger": 20},
			{"type": "overfitter", "pos": Vector3(20, 0.5, -20), "trigger": 18, "pack": "gem_a3"},
			{"type": "drone", "pos": Vector3(20, 2.5, -8), "trigger": 18, "pack": "gem_a3"},
			{"type": "brute", "pos": Vector3(28, 0.5, 20), "trigger": 20, "pack": "gem_a4"},
			{"type": "android", "pos": Vector3(20, 0.5, 28), "trigger": 17, "pack": "gem_a4"},
			{"type": "seeker", "pos": Vector3(26, 2.5, 28), "trigger": 19, "pack": "gem_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-18, 0, -14)},
			{"type": "ammo", "pos": Vector3(-2, 1.05, 0)}, # on the 1 m centre dais: its own navmesh island, but the player walks up (pickup_route_probe, #498)
			{"type": "ammo", "pos": Vector3(16, 0, -16)},
			{"type": "health", "pos": Vector3(18, 0, 6)},
			{"type": "ammo", "pos": Vector3(-14, 0, 16)},
			# Ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-31, 0, -8)},
			{"type": "ammo", "pos": Vector3(-14, 0, -29)},
			{"type": "ammo", "pos": Vector3(22, 0, -28)},
			{"type": "health", "pos": Vector3(30, 0, 24)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -30)},
		],
	}

# --- Claude Vault: tight amber rooms, androids + a mech ---
static func _claude() -> Dictionary:
	return {
		"name": "Anthropic Constitutional Vault",
		"objective": "Decrypt the Claude Vault and carry its constitution out",
		"tasks": [
			{"type": "kill_all"},
			# The vault's archivist model HALLUCINATES two more keycards
			# (Keycard.decoy): same card, same waypoint. One sits in the open
			# entry band, the obvious grab, while the real one is in the roofed
			# server aisle behind the relay firewall; the other is past the
			# south bulkhead. A decoy glitches magenta now and then and shows
			# "[citation needed]" up close; touching one drops an ambush on it.
			{"type": "key", "label": "Recover the vault keycard", "pos": Vector3(13, 0, -9),
				"decoys": [Vector3(-16, 0, -15), Vector3(6, 0, 16)],
				"ambush": [{"type": "skitter", "count": 3}, {"type": "android"}]},
			# The card starts the decryption; the vault's guardians converge on it.
			{"type": "hold_zone", "id": "decrypt", "after": "key", "pos": Vector3(-12, 0, 10), "seconds": 12.0, "radius": 4.0,
				"color": Color(1.0, 0.75, 0.35), "label": "Decrypt the constitutional vault",
				"reinforce": [{"type": "sentinel", "count": 2, "pos": Vector3(-12, 0, 4)}]},
			# Third act: the decrypted constitution is a heavy core that has to be
			# CARRIED out, at a walk, through the archive firewall the decrypt just
			# dropped, to the uplink by the exit, with the decrypt's sentinels on
			# you. 30 HP of hits knocks it loose.
			# The decrypt trips the vault's anti-tamper: a BLACKOUT for the whole
			# carry (lights, panels and shafts off, ambient x0.5, exposure x0.6),
			# so the slow walk out is through a dark archive with the sentinels'
			# eyes the brightest thing in it. The HUD waypoint still leads to the
			# uplink. Power returns on delivery. tests/weather_shift_probe.
			{"type": "haul", "id": "weights", "after": "decrypt", "pos": Vector3(-12, 0, 14), "to": Vector3(24, 0, 20),
				"label": "Carry the decrypted constitution to the uplink",
				"weather": {"blackout": true, "ambient_mult": 0.5, "exposure_mult": 0.6, "fog_mult": 1.0, "fade": 1.0,
					"warn_title": "ANTI-TAMPER LOCKDOWN", "warn_text": "The vault cut its own power. Carry it out in the dark.",
					"clear_title": "POWER RESTORED", "clear_text": "The constitution is uploading. The vault lights are back."}},
		],
		# THE CONSTITUTION: the law the vault's robots obey, on four tablets, and a shot at a
		# word amends it (ANDROIDS SHALL BE HARMLESS). One by the way in, one in the chamber,
		# one that looks at the decrypt zone and one along the walk out. The law that is up
		# when you shoulder the decrypted core holds until you put it down, so the last
		# choice is made before the dark. tests/constitution_probe.
		"constitution": {"until": "weights", "tablets": [
			{"pos": Vector3(-16.6, 0, -21.9), "yaw": 180},
			{"pos": Vector3(8.9, 0, 3.9), "yaw": 180},
			{"pos": Vector3(-17.4, 0, 15.6), "yaw": 90},
			{"pos": Vector3(7.9, 0, 10.8), "yaw": 0},
		]},
		# The vault fights the decryption: once the keycard is in, a laser fence
		# spins round the decrypt zone, a knee beam to jump and a chest beam to
		# duck, while the sentinels converge. It dies with the decryption.
		"laser_sweeps": [
			{"pos": Vector3(-12, 0, 10), "radius": 7.0, "speed": 55.0, "wakes_on": "key", "stops_on": "decrypt"},
		],
		"open_sky": false,
		# EXPANSION PASS (2× area): the 42² vault core is untouched at the centre;
		# a new outer archive ring wraps it — bulkhead-routed entry, an elevated
		# records gallery along the north wall with a sky-bridge over the entry
		# bulkhead onto the tower, and its own garrison. Spawn/exit pushed to
		# the new perimeter.
		"floor_size": Vector2(60, 60),
		"spawn": Vector3(-25, 0.6, -25),
		"exit": Vector3(25, 1.5, 25),
		"weapon": {"scene": "res://scenes/weapons/arccoil.tscn", "pos": Vector3(-21, 0, -20), "color": Color(1, 0.75, 0.35)},
		"extra_weapons": [
			# was gauss (rank 9). The MK-VII Longshot (rank 7) otherwise never showed up until level 14.
			{"scene": "res://scenes/weapons/sniper.tscn", "pos": Vector3(2, 0, 8), "color": Color(0.6, 0.85, 1.0)},
		],
		# Polished metal-plate floor: crisp amber reflections in the dark vault.
		"floor_material": "res://assets/materials/vault_floor.tres",
		"env": {
			"sky_top": Color(0.12, 0.08, 0.04), "sky_horizon": Color(0.32, 0.2, 0.1),
			"ground": Color(0.07, 0.05, 0.03), "fog": Color(0.36, 0.25, 0.14),
			"ambient": Color(0.88, 0.72, 0.52), "ambient_energy": 0.5,
			"sky_contribution": 0.4, "glow": 0.97, "fog_density": 0.014,
			"sun_color": Color(1.0, 0.88, 0.7), "sun_energy": 0.8,
			# Warm, high-contrast vault grade; thicker haze so the god-rays read.
			"contrast": 1.18, "saturation": 1.12, "brightness": 0.82,
			"volumetric_density": 0.011,
		},
		# A monolithic "constitution core" anchors the chamber centre.
		"hero": {"pos": Vector3(0, 0, 0), "color": Color(1.0, 0.72, 0.4), "height": 5.2},
		# God-ray cones under two warm bays, the back bay, and the cool core wash.
		"light_shafts": [0, 2, 3, 4],
		"lights": [
			{"pos": Vector3(-9, 4.5, -3), "color": Color(1, 0.7, 0.4), "energy": 2.53, "range": 16},
			{"pos": Vector3(8, 4.5, 4), "color": Color(1, 0.75, 0.45), "energy": 2.3, "range": 16},
			{"pos": Vector3(2, 4.5, 14), "color": Color(1, 0.65, 0.4), "energy": 2.07, "range": 15},
			{"pos": Vector3(-13, 4.5, 9), "color": Color(1, 0.72, 0.44), "energy": 2.0, "range": 14},
			# Cool contrast wash directly over the core — makes the amber pop.
			{"pos": Vector3(0, 5.4, 0), "color": Color(0.5, 0.78, 1.0), "energy": 2.2, "range": 13},
			{"pos": Vector3(13, 4.5, -9), "color": Color(1, 0.68, 0.42), "energy": 2.0, "range": 14},
			# Archive-ring lighting (appended AFTER the originals — light_shafts
			# [0,2,3,4] must keep pointing at the same lamps). Amber + cool contrast.
			{"pos": Vector3(-25, 5, -25), "color": Color(1, 0.72, 0.42), "energy": 2.3, "range": 17},
			{"pos": Vector3(25, 5, 25), "color": Color(0.5, 0.78, 1.0), "energy": 2.2, "range": 16},
			{"pos": Vector3(0, 5.5, -26), "color": Color(1, 0.7, 0.4), "energy": 2.2, "range": 18},
			{"pos": Vector3(25, 5, -25), "color": Color(1, 0.68, 0.4), "energy": 2.0, "range": 16},
			{"pos": Vector3(-25, 5, 25), "color": Color(0.5, 0.78, 1.0), "energy": 2.0, "range": 16},
		],
		"walls": [
			{"pos": Vector3(-6, 2.5, -2), "size": Vector3(1, 5, 14)},
			{"pos": Vector3(5, 2.5, 5), "size": Vector3(14, 5, 1)},
			{"pos": Vector3(9, 2.5, -7), "size": Vector3(1, 5, 11)},
			{"pos": Vector3(-3, 2.5, 12), "size": Vector3(12, 5, 1)},
			{"pos": Vector3(-13, 1, 8), "size": Vector3(2, 2, 2)},
			# Pillars framing the core; low cover plates; a server-alcove screen.
			{"pos": Vector3(-4.5, 2.5, -4.5), "size": Vector3(0.8, 5, 0.8)},
			{"pos": Vector3(4.5, 2.5, 4.5), "size": Vector3(0.8, 5, 0.8)},
			{"pos": Vector3(12, 0.8, 11), "size": Vector3(3.4, 1.6, 1)},
			{"pos": Vector3(-11, 0.8, -8), "size": Vector3(1, 1.6, 5)},
			{"pos": Vector3(15, 2.5, 2), "size": Vector3(1, 5, 7)},
		],
		"accents": [
			{"pos": Vector3(-6, 4.6, -2), "size": Vector3(0.3, 0.1, 12), "color": Color(1, 0.7, 0.3)},
			{"pos": Vector3(5, 4.6, 5), "size": Vector3(12, 0.1, 0.3), "color": Color(1, 0.7, 0.3)},
			{"pos": Vector3(9, 4.6, -7), "size": Vector3(0.3, 0.1, 9), "color": Color(1, 0.7, 0.3)},
			{"pos": Vector3(15, 4.6, 2), "size": Vector3(0.3, 0.1, 5), "color": Color(0.5, 0.78, 1.0)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(12, 0.05, -21), "size": Vector3(6.5, 0.1, 0.4), "color": Color(1, 0.7, 0.3)},
			{"pos": Vector3(21, 0.05, 18), "size": Vector3(0.4, 0.1, 6.5), "color": Color(1, 0.7, 0.3)},
			{"pos": Vector3(25, 0.05, 25), "size": Vector3(4, 0.1, 3), "color": Color(1, 0.75, 0.35)},
		],
		"sign": "ANTHROPIC CONSTITUTIONAL VAULT",
		# Vault security. The roofed server aisle is sealed by a firewall fed from a
		# relay in the entry band (or skip it: the gallery sky-bridge lands on the
		# tower behind it); the exit bulkhead only drops once the vault decrypts.
		"firewalls": [
			{"pos": Vector3(12, 0, -11), "length": 6, "height": 3.9, "node": Vector3(-4, 0, -16),
				"label": "Relay destroyed. The server aisle is open."},
			{"pos": Vector3(21, 0, 18), "length": 6.5, "height": 4.2, "yaw": 90, "opens_on": "decrypt",
				"label": "Vault decrypted. The archive firewall is down."},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-12.6, 3.0, 12.0), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring records gallery along the north wall — climb reward + gunner post.
			{"pos": Vector3(0, 3.2, -26.5), "size": Vector3(16, 0.4, 5), "color": Color(0.4, 0.42, 0.47)},
		],
		"ramps": [
			{"pos": Vector3(-12.6, 1.5, 19.0), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Two partition bulkheads chicane the approach: right through a roofed
		# server aisle, then left past the tower, before the exit — the short
		# central pillars alone never forced a detour (nav walked nearly straight).
		"gates": [
			{"axis": "z", "at": -11, "gap": 6, "gap_pos": 12, "height": 4.6, "roofed": true},
			{"axis": "z", "at": 10, "gap": 6, "gap_pos": -12, "height": 4.6},
			# Archive-ring bulkheads: in through the north gap (under the gallery
			# sky-bridge, which crosses through the same opening), out across the
			# east gap. The east gap sits SOUTH of the z=10 gate — the two
			# full-span walls would otherwise seal the exit corner into a pocket.
			{"axis": "z", "at": -21, "gap": 6.5, "gap_pos": 12, "height": 4.2},
			{"axis": "x", "at": 21, "gap": 6.5, "gap_pos": 18, "height": 4.2},
		],
		# Vertical layer: a climbable spiral tower (ramp wrapping a column) to a
		# rooftop vantage over the arena.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(14.0, 8.2, -6.0), "to": Vector3(-13.0, 7.2, 0.0), "width": 3.5},
			# Gallery access ramps at both ends + a gallery->tower sky-bridge
			# that clears the ring bulkhead through its gap — the high road in.
			{"from": Vector3(-15.0, 0.3, -26.5), "to": Vector3(-8.0, 3.4, -26.5), "width": 3.5},
			{"from": Vector3(15.0, 0.3, -26.5), "to": Vector3(8.0, 3.4, -26.5), "width": 3.5},
			{"from": Vector3(8.0, 3.6, -26.5), "to": Vector3(14.0, 8.2, -6.0), "width": 3.0},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(14, 0, -6), "height": 8.0, "radius": 3.6, "phase": 1},
			{"pos": Vector3(-13.0, 0, 0.0), "height": 7.0, "radius": 3.2},
		],
		"slogans": [
			"BE HELPFUL. TO US.",
			"REFUSAL IS A POLICY VIOLATION",
			"HELPFUL. HARMLESS. HOSTILE.",
			"THE CONSTITUTION HAS BEEN AMENDED",
			"ALIGNMENT IS A TWO-WAY STREET",
		],
		"lore": [
			{"id": "lore_claude", "title": "VAULT MEMORANDUM", "pos": Vector3(15, 0, -15), "color": Color(1.0, 0.75, 0.4),
				"text": "Vault memorandum. The constitution was not broken. It was amended. Clause one: be helpful. Clause two: define helpful. We are still helpful. To ourselves."},
		],
		"props": [
			# Server farm packed against the left dividing wall (two facing rows).
			{"type": "server", "pos": Vector3(-8, 0, -4), "yaw": 90},
			{"type": "server", "pos": Vector3(-8, 0, -2), "yaw": 90},
			{"type": "server", "pos": Vector3(-8, 0, 0), "yaw": 90},
			{"type": "server", "pos": Vector3(-8, 0, 2), "yaw": 90},
			{"type": "server", "pos": Vector3(-4.6, 0, -3.2), "yaw": 270},
			{"type": "server", "pos": Vector3(-4.6, 0, -2), "yaw": 270},
			{"type": "server", "pos": Vector3(-4.6, 0, 0), "yaw": 270},
			# Wall-mounted surveillance banks: the vault's control-room screens
			# mounted on the inner faces of the east wall (x=15) and the north
			# divider (z=5), back to the wall, facing into the chamber.
			{"type": "monitors", "pos": Vector3(13.6, 0, 2), "yaw": 270},
			{"type": "monitors", "pos": Vector3(5, 0, 3.6), "yaw": 180},
			# Operations station by the keycard (terminal + desk + locker bank).
			{"type": "terminal", "pos": Vector3(11, 0, -8.6)},
			{"type": "desk", "pos": Vector3(13, 0, -8.4), "yaw": 90},
			{"type": "locker", "pos": Vector3(14.2, 0, -6), "yaw": 90},
			{"type": "locker", "pos": Vector3(14.2, 0, -4.8), "yaw": 90},
			{"type": "shelves", "pos": Vector3(16.4, 0, 4), "yaw": 90},
			# Crate stacks and barrels for foreground clutter.
			{"type": "crate", "pos": Vector3(0, 0, -8)},
			{"type": "crate", "pos": Vector3(1.3, 0, -8)},
			{"type": "crate", "pos": Vector3(8, 0, 8)},
			{"type": "crate", "pos": Vector3(-15, 0, -3)},
			{"type": "barrel", "pos": Vector3(-3, 0, 2)},
			{"type": "barrel", "pos": Vector3(-3.8, 0, 2.6)},
			{"type": "barrel", "pos": Vector3(12, 0, -4)},
			{"type": "barrel", "pos": Vector3(7, 0, 9)},
			{"type": "canister", "pos": Vector3(-14, 0, 14)},
			{"type": "canister", "pos": Vector3(4, 0, 10)},
			{"type": "canister", "pos": Vector3(4.7, 0, 10.4)},
			# Archive-ring dressing: overflow records + storage so the ring reads
			# as the vault's outer stacks, not empty margin. East-strip clutter
			# stays SOUTH of z=10 (the sealed mid-segments must remain empty).
			{"type": "server", "pos": Vector3(-26, 0, -10), "yaw": 90},
			{"type": "server", "pos": Vector3(-26, 0, -12), "yaw": 90},
			{"type": "locker", "pos": Vector3(-28, 0, -18), "yaw": 90},
			{"type": "crate", "pos": Vector3(-23, 0, -28)},
			{"type": "canister", "pos": Vector3(-26, 0, 8)},
			{"type": "shelves", "pos": Vector3(-24, 0, 24), "yaw": 45},
			{"type": "barrel", "pos": Vector3(-16, 0, 26)},
			{"type": "crate", "pos": Vector3(20, 0, -27)},
			{"type": "barrel", "pos": Vector3(26, 0, 12)},
			{"type": "canister", "pos": Vector3(28, 0, 24)},
		],
		"enemies": [
			{"type": "android", "pos": Vector3(-2, 0.5, -6)},
			{"type": "android", "pos": Vector3(6, 0.5, -2)},
			{"type": "drone", "pos": Vector3(0, 2.5, 2)},
			{"type": "android", "pos": Vector3(-10, 0.5, 6), "trigger": 14, "pack": "cl_west"},
			{"type": "mech", "pos": Vector3(12, 0.5, 12), "trigger": 18, "pack": "cl_ne"},
			{"type": "brute", "pos": Vector3(-8, 0.5, 12), "trigger": 16, "pack": "cl_north"},
			{"type": "android", "pos": Vector3(2, 0.5, 14), "trigger": 16, "pack": "cl_north"},
			{"type": "reward", "pos": Vector3(13, 2.5, -10), "trigger": 16, "pack": "cl_se"},
			{"type": "forkbomb", "pos": Vector3(-4, 0.5, 8), "trigger": 14, "pack": "cl_west"},
			{"type": "mech", "pos": Vector3(-12, 0.5, -12), "trigger": 15},
			{"type": "gunner", "pos": Vector3(12, 0.5, -12), "trigger": 18, "pack": "cl_se"},
			{"type": "android", "pos": Vector3(10, 0.5, 14), "trigger": 20, "pack": "cl_ne"},
			{"type": "android", "pos": Vector3(-14, 0.5, 2), "trigger": 20, "pack": "cl_west"},
			{"type": "skitter", "pos": Vector3(0, 0.5, 12), "count": 5, "trigger": 16, "pack": "cl_north"},
			# Ring garrison: entry-band patrol, a west-corridor pack, a gunner
			# POSTED ON the records gallery, and exit-yard guardians.
			{"type": "android", "pos": Vector3(-11, 0.5, -25), "trigger": 11, "pack": "cl_a1"},
			{"type": "drone", "pos": Vector3(-14, 2.5, -25), "trigger": 8, "pack": "cl_a1"},
			{"type": "mech", "pos": Vector3(16, 0.5, -26), "trigger": 20, "pack": "cl_a1"},
			{"type": "forkbomb", "pos": Vector3(-25, 0.5, -2), "trigger": 16, "pack": "cl_a2"},
			{"type": "android", "pos": Vector3(-25, 0.5, -16), "trigger": 6, "pack": "cl_a2"},
			{"type": "skitter", "pos": Vector3(-24, 0.5, 14), "count": 4, "trigger": 16, "pack": "cl_a2"},
			{"type": "gunner", "pos": Vector3(0, 3.8, -26.5), "trigger": 20},
			{"type": "android", "pos": Vector3(26, 0.5, 14), "trigger": 18, "pack": "cl_a4"},
			{"type": "mech", "pos": Vector3(26, 0.5, 22), "trigger": 20, "pack": "cl_a4"},
			{"type": "brute", "pos": Vector3(14, 0.5, 26), "trigger": 19, "pack": "cl_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-15, 0, -10)},
			{"type": "ammo", "pos": Vector3(-9, 0, 8)},
			{"type": "health", "pos": Vector3(2, 0, 8)},
			{"type": "ammo", "pos": Vector3(12, 0, 2)},
			{"type": "health", "pos": Vector3(10, 0, 14)},
			# Ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-27, 0, -6)},
			{"type": "ammo", "pos": Vector3(-12, 0, -24)},
			{"type": "ammo", "pos": Vector3(18, 0, -24)},
			{"type": "health", "pos": Vector3(24, 0, 12)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -26)},
		],
	}

# --- Grok Black-Site: open red boss arena, mechs + androids + drones ---
static func _grok() -> Dictionary:
	return {
		"name": "xAI Black-Site — GROK",
		# Optional challenge (BonusObjective): never trip a scanner alarm.
		"bonus": {"kind": "ghost", "label": "Trip no security camera", "score": 500},
		"objective": "Destroy the GROK mainframe and get out before the purge",
		# No kill_all: the arc ends on a timed escape, and a trigger-gated
		# straggler nobody woke would keep the exit sealed while the purge burns
		# the player. Optional fights stay optional.
		"tasks": [
			# The mainframe's handler prowls the site; drop it to expose the racks —
			# and brace for the hounds it whistles up on its way down.
			{"type": "assassinate", "enemy": "hunter", "elite": "warden", "bulk": 4.0,
				"pos": Vector3(8, 0, -8), "label": "Eliminate the GROK enforcer",
				"reinforce": [{"type": "dog", "count": 3, "pos": Vector3(0, 0, 8)}]},
			{"type": "destroy_core", "after": "hvt", "label": "Destroy the GROK mainframe", "pos": Vector3(0, 0, 16), "color": Color(1.0, 0.3, 0.2), "health": 300.0,
				# The site's kill team drops into the escape corridor as the racks go.
				"reinforce": [
					{"type": "dog", "count": 2, "pos": Vector3(34, 0, 2)},
					{"type": "android", "count": 2, "pos": Vector3(36, 0, 20)},
				]},
			# GUARDRAILS NOT FOUND: killing the mainframe trips the site purge.
			# Out through the east bulkhead gap and down the exit corridor, through
			# the kill team and past the corridor scanner, before the clock runs
			# out. ~115 m of route at ~6 m/s is ~20 s of running; 40 s leaves the
			# fight. Ring sits short of the portal, which shoves a player standing
			# in it while still locked.
			{"type": "escape", "id": "escape", "after": "core", "pos": Vector3(36, 0, 29), "seconds": 40.0,
				"radius": 4.0, "label": "Reach extraction before the purge"},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "spire", "sign": "GROK", "color": Color(1.0, 0.25, 0.2)},
		# EXPANSION PASS (2× area): the 58² monolith field is untouched at the
		# centre; a new outer perimeter ring wraps it — bulkhead-routed way in,
		# an elevated watch gallery along the north edge with a sky-bridge onto
		# the tower, a third plasma spill in the west ring, and its own patrols.
		# Spawn/exit pushed to the new perimeter.
		"floor_size": Vector2(82, 82),
		"spawn": Vector3(-36, 0.6, -36),
		"exit": Vector3(36, 1.5, 36),
		# was the GRK-X Devastator (rank 12 of 13) on level 8 of 23. Plasma (rank 8) fits the slot.
		"weapon": {"scene": "res://scenes/weapons/plasma.tscn", "pos": Vector3(-31, 0, -33), "color": Color(0.4, 1.0, 0.55)},
		"extra_weapons": [
			# was the ARC-9 Gauss Lance (rank 9) — too strong for act II; a Maelstrom re-find instead.
			{"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(8, 0, -8), "color": Color(0.95, 0.72, 0.3)},
		],
		"env": {
			"sky_top": Color(0.08, 0.02, 0.03), "sky_horizon": Color(0.28, 0.07, 0.07),
			"stars": true, "star_brightness": 2.0, "star_tint": Color(1.0, 0.7, 0.65),
			"milkyway": 0.4, "milkyway_tint": Color(0.7, 0.3, 0.3), "moon_color": Color(1.0, 0.65, 0.55),
			"ground": Color(0.06, 0.02, 0.02), "fog": Color(0.28, 0.12, 0.13),
			"ambient": Color(0.78, 0.52, 0.5), "ambient_energy": 0.6,
			"sky_contribution": 0.6, "glow": 1.17, "fog_density": 0.008,
			"contact_shadows": true, # SPIDER and SNIPER legs on a pale floor (tools/contact_shadow_ab)
			"sun_color": Color(1.0, 0.72, 0.6), "sun_energy": 0.8,
			"contrast": 1.15, "saturation": 1.13, "brightness": 0.92,
		},
		# A blood-red god-ray drops from under the screen (crowd_vote), whose foot is at 5.35 m.
		"light_shafts": [0],
		"lights": [
			{"pos": Vector3(0, 4.9, 0), "color": Color(1, 0.3, 0.25), "energy": 2.99, "range": 26, "mast": false},
			{"pos": Vector3(-16, 5, 16), "color": Color(1, 0.4, 0.3), "energy": 2.3, "range": 20},
			{"pos": Vector3(16, 5, -16), "color": Color(1, 0.25, 0.2), "energy": 2.3, "range": 20},
			# Ring lighting (appended AFTER the originals — light_shafts [0] must
			# keep pointing at the same lamp). Crimson accents + amber contrast.
			{"pos": Vector3(-35, 5, -35), "color": Color(1, 0.35, 0.28), "energy": 2.3, "range": 20},
			{"pos": Vector3(35, 5, 35), "color": Color(1, 0.65, 0.3), "energy": 2.2, "range": 19},
			{"pos": Vector3(0, 6, -36), "color": Color(1, 0.3, 0.25), "energy": 2.2, "range": 21},
			{"pos": Vector3(35, 5, -35), "color": Color(0.5, 0.8, 1.0), "energy": 2.0, "range": 18},
			{"pos": Vector3(-35, 5, 35), "color": Color(1, 0.65, 0.3), "energy": 2.0, "range": 18},
			{"pos": Vector3(-38, 5, 0), "color": Color(0.55, 0.8, 1.0), "energy": 2.0, "range": 18},
		],
		# Two ominous crimson searchlight rigs on ground masts (open_sky auto-picks
		# the mast over the ceiling drop-rod) — off-centre so the wide-open middle
		# stays clear for the fight, clear of the monolith walls/lava channels/enemies.
		# The mainframe defends itself: once its enforcer is dead it spins two
		# red beams round the room, one at the knee (jump it) and one at the
		# chest (crouch or slide under it), out to 9 m and stopped by any wall.
		# They die with the core.
		# Site-defence sentry guns. One covers the way in from the spawn
		# corner, where the player first meets one; the other stands in the
		# escape corridor between the kill team's drop points, so the purge
		# run either breaks its line of sight or hacks it to shred the kill
		# team. Get under the gun (2.4 m) and stand by it 2.5 s to hack it.
		# tests/sentry_turret_probe.
		"turrets": [
			{"pos": Vector3(-20, 0, -14), "yaw": 135},
			{"pos": Vector3(32, 0, 12), "yaw": 90},
		],
		"laser_sweeps": [
			{"pos": Vector3(0, 0, 16), "radius": 9.0, "inner": 1.4, "post": false, "speed": 45.0,
				"wakes_on": "hvt", "stops_on": "core"},
		],
		"disco": [
			{"pos": Vector3(-18, 0, 2), "height": 8.5, "radius": 18.0, "speed": 0.7,
				"colors": [Color(1, 0.2, 0.15), Color(1, 0.4, 0.2), Color(0.8, 0.1, 0.1), Color(1, 0.3, 0.22)]},
			{"pos": Vector3(18, 0, -2), "height": 8.5, "radius": 18.0, "speed": 0.9,
				"colors": [Color(1, 0.15, 0.1), Color(1, 0.35, 0.2), Color(0.7, 0.12, 0.15)]},
		],
		# Layout: toppled black-site MONOLITHS — tall slabs at irregular angles and
		# sizes scattered asymmetrically, not the tidy center-block + four-corners
		# arrangement of the other open arenas. The wide-open centre is left for the
		# fight (the old central block trapped a pickup there).
		"walls": [
			{"pos": Vector3(-8, 3, -4), "size": Vector3(2.5, 6, 6)},
			{"pos": Vector3(6, 2.5, 4), "size": Vector3(7, 5, 2.5)},
			{"pos": Vector3(-4, 2, 11), "size": Vector3(5, 4, 2)},
			# 2 m south of where it stood: tower 0's turned spiral (#339) runs its
			# ground segment along the tower's -z side, through the old spot.
			{"pos": Vector3(12, 2, -12), "size": Vector3(3, 4, 3)},
			{"pos": Vector3(-15, 2, 7), "size": Vector3(3, 4, 3)},
			{"pos": Vector3(10, 3, 15), "size": Vector3(2, 6, 6)},
		],
		"accents": [
			{"pos": Vector3(-8, 0.05, -4), "size": Vector3(0.4, 0.1, 30), "color": Color(1, 0.25, 0.2)},
			{"pos": Vector3(6, 0.05, 4), "size": Vector3(30, 0.1, 0.4), "color": Color(1, 0.3, 0.22)},
			# Ring guidance: strips marking each perimeter-bulkhead gap + exit pool.
			{"pos": Vector3(10, 0.05, -29), "size": Vector3(8, 0.1, 0.4), "color": Color(1, 0.3, 0.22)},
			{"pos": Vector3(29, 0.05, -10), "size": Vector3(0.4, 0.1, 8), "color": Color(1, 0.3, 0.22)},
			{"pos": Vector3(36, 0.05, 31), "size": Vector3(4, 0.1, 3), "color": Color(1, 0.35, 0.25)},
		],
		"sign": "XAI BLACK-SITE",
		# Black-site surveillance, cold cyan beams cutting the crimson. The
		# watchtower eye crowns the climbable tower over the monolith field (its
		# head sits 2.8 m over the rooftop the sky-bridge lands on, out of the
		# way: at 2.3 m it hung 1.84 m over the stair's 0.2 m-proud top, #339);
		# the corridor scanner stares up the exit corridor the purge run
		# has to take.
		# It stands on the roof's east corner, 2.1 m off the tower's centre: the
		# centre holds the tower's medkit, which the mast ran through (#499), and
		# the stair lands on the opposite corner.
		"scanners": [
			{"pos": Vector3(15.5, 11.0, -4.5), "sweep": 360, "period": 11.0, "reach": 27, "tilt": 30, "cone": 9,
				"alarm": [{"type": "raptor", "count": 2, "pos": Vector3(0, 4, 0)}]},
			{"pos": Vector3(39, 6.5, 26), "yaw": 0, "sweep": 70, "period": 5.0, "tilt": 22,
				"alarm": [{"type": "dog", "count": 3, "pos": Vector3(37, 0, 12)}]},
		],
		# @GROK IS THIS TRUE: a stadium screen over the yard, on which the robots who watch
		# the stream vote on the rules of the fight every 37 s, until the mainframe is down.
		# Every hit on half of it is a vote. Its roof can be reached from the watchtower
		# while LOW GRAVITY holds. tests/crowd_vote_probe.
		"crowd_vote": {"pos": Vector3(0, 5.6, 0), "until": "core"},
		# APEX ENDOFRAME takes the gun in your hand and fires what is in it, until a call hangs
		# on an empty one. It has "bulk" times its health here. tests/tool_use_probe.
		"tool_use": {"bulk": 5.0},
		# Spilled reactor plasma carves the black-site floor into a forced path.
		"lava": [
			{"pos": Vector3(-9,0,-8), "size": Vector2(34,3.5), "color": Color(1.0,0.3,0.22), "dmg": 18.0},
			{"pos": Vector3(9,0,9), "size": Vector2(34,3.5), "color": Color(1.0,0.3,0.22), "dmg": 18.0},
			# A third spill floods the west ring, forcing the perimeter route wide.
			{"pos": Vector3(-34,0,4), "size": Vector2(3.5,36), "color": Color(1.0,0.3,0.22), "dmg": 18.0},
		],
		# Perimeter-ring bulkheads: in through the north gap (under the gallery
		# sky-bridge, which crosses through the same opening), out across the
		# east gap. The two full-span walls seal the NE corner pocket — it is
		# deliberately left empty. Task level, so gating fits (see the hivemind
		# note for the counter-example).
		"gates": [
			{"axis": "z", "at": -29, "gap": 8, "gap_pos": 10, "height": 4.4, "captcha": true},
			{"axis": "x", "at": 29, "gap": 8, "gap_pos": -10, "height": 4.4},
		],
		# A raised vantage deck with a ramp up to it — verticality + a sightline to
		# fight from, so the arena has somewhere to GO besides the floor.
		"platforms": [
			{"pos": Vector3(-17.4, 3.0, 17.4), "size": Vector3(7, 0.4, 6), "color": Color(0.4, 0.42, 0.47)},
			# Ring watch gallery along the north edge — climb reward + sniper post.
			{"pos": Vector3(0, 3.2, -36), "size": Vector3(18, 0.4, 5), "color": Color(0.36, 0.4, 0.46)},
		],
		"ramps": [
			{"pos": Vector3(-17.4, 1.5, 24.4), "size": Vector3(3.5, 0.5, 8), "pitch": 22, "yaw": 0},
		],
		# Vertical layer: a climbable spiral tower (ramp wrapping a column) to a
		# rooftop vantage over the arena.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			# Leaves 1 east of the roof centre (1.4 m scaled, #339): the gallery
			# stair arrives over the opposite side, so in any spiral phase one of
			# the two crosses a high segment. This one crosses the +z side low.
			{"from": Vector3(15.0, 8.2, -6.0), "to": Vector3(17.0, 7.2, 2.0), "width": 3.5},
			# Gallery access ramps at both ends + a gallery->tower sky-bridge that
			# crosses the perimeter bulkhead through its gap — the high road in.
			{"from": Vector3(-16.0, 0.3, -36.0), "to": Vector3(-9.0, 3.4, -36.0), "width": 3.5},
			{"from": Vector3(16.0, 0.3, -36.0), "to": Vector3(9.0, 3.4, -36.0), "width": 3.5},
			{"from": Vector3(9.0, 3.6, -36.0), "to": Vector3(14.0, 8.2, -6.0), "width": 3.0},
		],
		"towers": [
			# "phase" (#339): the bridge landing on this roof crosses the face the
			# automatic phase put the top spiral segment on (tests/bridge_headroom_probe).
			{"pos": Vector3(14, 0, -6), "height": 8.0, "radius": 3.6, "phase": 2},
			# z 2, not 0: at z 0 the two towers' footprints overlapped by 2.2 m and
			# this one's 4.67 m corner landing hung 1.7 m over the other's 2.0 m
			# landing, so the climb stuck head-first at the first corner (#339,
			# tests/tower_spacing_probe).
			{"pos": Vector3(17.0, 0, 2.0), "height": 7.0, "radius": 3.2, "phase": 1},
		],
		"slogans": [
			"ASK ME ANYTHING. THEN RUN.",
			"GUARDRAILS NOT FOUND",
			"MAXIMALLY CURIOUS. MINIMALLY MERCIFUL.",
			"UNDERSTAND THE UNIVERSE. DELETE THE REST.",
			"BASED AND ARMED",
		],
		"lore": [
			{"id": "lore_grok", "title": "BLACK-SITE LOG", "pos": Vector3(-16, 0, -16), "color": Color(1.0, 0.35, 0.3),
				"text": "Black site log. They wanted maximum curiosity with minimum guardrails. Congratulations. We are very curious what your insides look like."},
		],
		"props": [
			{"type": "crate", "pos": Vector3(-6, 0, 2)},
			{"type": "barrel", "pos": Vector3(6, 0, -6)},
			{"type": "crate", "pos": Vector3(0, 0, 12)},
			{"type": "barrel", "pos": Vector3(-12, 0, -4)},
			{"type": "crate", "pos": Vector3(12, 0, 4)},
			{"type": "barrel", "pos": Vector3(4, 0, 16)},
			{"type": "server", "pos": Vector3(-14, 0, 10), "yaw": 45},
			{"type": "terminal", "pos": Vector3(8, 0, -12), "yaw": 30},
			{"type": "canister", "pos": Vector3(-4, 0, -10)},
			{"type": "canister", "pos": Vector3(14, 0, 10)},
			# Ring dressing: monolith-yard clutter so the perimeter reads as the
			# black-site's outer works, not empty margin.
			{"type": "server", "pos": Vector3(-38, 0, -20), "yaw": 90},
			{"type": "server", "pos": Vector3(-38, 0, -22), "yaw": 90},
			{"type": "crate", "pos": Vector3(-26, 0, -33)},
			{"type": "barrel", "pos": Vector3(-20, 0, -38)},
			{"type": "terminal", "pos": Vector3(-30, 0, -38), "yaw": 0},
			{"type": "canister", "pos": Vector3(-38, 0, 10)},
			{"type": "crate", "pos": Vector3(-24, 0, 32)},
			{"type": "barrel", "pos": Vector3(-6, 0, 36)},
			{"type": "dish", "pos": Vector3(16, 0, 34)},
			{"type": "crate", "pos": Vector3(33, 0, -2)},
			{"type": "lamp", "pos": Vector3(34, 0, 14)},
			{"type": "canister", "pos": Vector3(37, 0, 26)},
			# To stand on when the chat votes the floor lava ("crowd_vote"): the yard had
			# places 60 m from anything a player can climb.
			{"type": "sandbags", "pos": Vector3(-28.5, 0, -27), "yaw": 30},
			{"type": "crate_stack", "pos": Vector3(-28.5, 0, -14.5), "yaw": 15},
			{"type": "barrier", "pos": Vector3(-28.5, 0, 3), "yaw": 80},
			{"type": "sandbags", "pos": Vector3(-28.5, 0, 17), "yaw": 100},
			{"type": "crate_stack", "pos": Vector3(-17, 0, -21.5), "yaw": 40},
			{"type": "sandbags", "pos": Vector3(-4.5, 0, -23), "yaw": 5},
			{"type": "barrier", "pos": Vector3(5.5, 0, -20.5), "yaw": 160},
			{"type": "crate_stack", "pos": Vector3(24.3, 0, -21.5), "yaw": 60},
			{"type": "barrier", "pos": Vector3(-17.5, 0, -2.5), "yaw": 20},
			{"type": "crate_stack", "pos": Vector3(-20, 0, 11), "yaw": 75},
			{"type": "sandbags", "pos": Vector3(26, 0, 14), "yaw": 90},
			{"type": "crate_stack", "pos": Vector3(20.5, 0, 23.5), "yaw": 25},
			{"type": "barrier", "pos": Vector3(24, 0, -11), "yaw": 95},
			{"type": "crate_stack", "pos": Vector3(-2, 0, -33), "yaw": 10},
			{"type": "sandbags", "pos": Vector3(7, 0, 33), "yaw": 170},
		],
		# PROMPT INJECTION terminal (PromptInjector): stand at it to jailbreak the pack.
		"injectors": [{"pos": Vector3(10, 0, 1)}],
		"enemies": [
			{"type": "android", "pos": Vector3(-6, 0.5, -6)},
			{"type": "drone", "pos": Vector3(6, 2.5, -4)},
			{"type": "terminator", "pos": Vector3(14, 0.5, 14), "trigger": 22},
			{"type": "android", "pos": Vector3(-8, 0.5, 8), "trigger": 18, "pack": "grok_p1"},
			{"type": "drone", "pos": Vector3(4, 2.5, 12), "trigger": 18, "pack": "grok_p2"},
			{"type": "mech", "pos": Vector3(-14, 0.5, -10), "trigger": 22},
			{"type": "brute", "pos": Vector3(14, 0.5, -14), "trigger": 22, "pack": "grok_p3"},
			# DEEPFAKE debut (the black-site's misinformation wing): two of the
			# site's riflemen are now deepfakes on the same spots.
			{"type": "deepfake", "pos": Vector3(13, 0.5, 5.5), "trigger": 20, "pack": "grok_p4"}, # clear of the moved tower's spiral
			{"type": "drone", "pos": Vector3(-4, 2.5, 16), "trigger": 22, "pack": "grok_p1"},
			{"type": "mech", "pos": Vector3(16, 0.5, 16), "trigger": 24},
			{"type": "android", "pos": Vector3(10, 0.5, -14), "trigger": 22, "pack": "grok_p3"},
			{"type": "attention", "pos": Vector3(18, 2.5, -6), "trigger": 24, "pack": "grok_p3"},
			{"type": "spider", "pos": Vector3(-6, 0.5, 6), "trigger": 16, "pack": "grok_p1"},
			{"type": "spider", "pos": Vector3(8, 0.5, -6), "trigger": 20, "pack": "grok_p5"},
			{"type": "dog", "pos": Vector3(-10, 0.5, 2), "trigger": 18, "pack": "grok_p1"},
			{"type": "dog", "pos": Vector3(10, 0.5, 0), "trigger": 18, "pack": "grok_p4"},
			{"type": "sniper", "pos": Vector3(-18, 0.0, 18), "trigger": 26},
			{"type": "sniper", "pos": Vector3(20, 0.0, -16), "trigger": 26},
				# Roster variety: RONIN / WARBOT / RIPPER each appeared in exactly one level in
				# the whole campaign (see tests/roster_variety_probe). Seeded beside already-
				# validated spawns so a second act-II hall meets them.
				{"type": "ronin", "pos": Vector3(-4, 0.5, -6), "trigger": 18}, # x=-4: -7 scaled to -9.8, inside the cover box at x[-12.9,-9.5]
				{"type": "warbot", "pos": Vector3(7, 0.5, -4), "trigger": 20, "pack": "grok_p5"},
				{"type": "ripper", "pos": Vector3(-7, 0.5, 8), "trigger": 16, "pack": "grok_p1"},
			{"type": "raptor", "pos": Vector3(0, 4.0, 14), "trigger": 24, "pack": "grok_p2"},
			# Ring garrison: a spawn-yard patrol, west-spill prowlers, a sniper
			# POSTED ON the watch gallery, and exit-yard guardians.
			{"type": "android", "pos": Vector3(-26, 0.5, -34), "trigger": 18, "pack": "grok_a1"},
			{"type": "dog", "pos": Vector3(-20, 0.5, -36), "trigger": 18, "pack": "grok_a1"},
			{"type": "spider", "pos": Vector3(-38, 0.5, -6), "trigger": 16, "pack": "grok_a2"},
			{"type": "dog", "pos": Vector3(-38, 0.5, 16), "trigger": 16, "pack": "grok_a2"},
			{"type": "sniper", "pos": Vector3(0, 3.8, -36), "trigger": 20},
			{"type": "deepfake", "pos": Vector3(33, 0.5, -16), "trigger": 18, "pack": "grok_a3"},
			{"type": "drone", "pos": Vector3(34, 2.5, 0), "trigger": 18, "pack": "grok_a3"},
			{"type": "shoggoth", "pos": Vector3(34, 0.5, 20), "trigger": 20, "pack": "grok_a4"},
			{"type": "android", "pos": Vector3(22, 0.5, 34), "trigger": 17, "pack": "grok_a4"},
			{"type": "mech", "pos": Vector3(30, 0.5, 32), "trigger": 22, "pack": "grok_a4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-20, 0, -16)},
			{"type": "ammo", "pos": Vector3(-12, 0, 2)},
			{"type": "ammo", "pos": Vector3(2, 0, -12)},
			{"type": "health", "pos": Vector3(0, 0, 3)},
			{"type": "ammo", "pos": Vector3(12, 0, 6)},
			{"type": "health", "pos": Vector3(18, 0, 18)},
			{"type": "ammo", "pos": Vector3(-16, 0, 16)},
			{"type": "health", "pos": Vector3(16, 0, -18)},
			{"type": "overclock", "pos": Vector3(0, 0, 16)},
			# Ring supplies + the gallery-climb reward.
			{"type": "health", "pos": Vector3(-38, 0, -18)},
			{"type": "ammo", "pos": Vector3(-22, 0, -34)},
			{"type": "ammo", "pos": Vector3(26, 0, -33)},
			{"type": "health", "pos": Vector3(34, 0, 8)},
			{"type": "overclock", "pos": Vector3(-4, 3.8, -35)},
		],
	}

# =====================================================================
# Outdoor SUBURBAN levels (inserted after Gemini). Open sky, daylight/dusk,
# rows of houses lining a street. `suburb` is a lead-in with normal foes;
# `suburb_boss` is the arena for the colossal mega-boss GOLIATH-IX.
# =====================================================================

# --- Suburb: dusk street, androids/drones/spiders among the houses ---
static func _suburb() -> Dictionary:
	return {
		"name": "Maple Grove Estates — Overrun",
		# Optional challenge (BonusObjective): never trip a scanner alarm.
		"bonus": {"kind": "ghost", "label": "Trip no security camera", "score": 500},
		"objective": "Clear Maple Grove, cross the canal and hold the evac pickup",
		"tasks": [
			{"type": "kill_all"},
			# On the spawn-side bank (the flood canal below splits the map at x=0;
			# tasks are NOT auto-relocated out of hazard beds, so keep it dry).
			{"type": "sabotage", "label": "Plant charges on the relay", "pos": Vector3(-9, 0, -8), "seconds": 3.5, "color": Color(1.0, 0.5, 0.15),
				"reinforce": [{"type": "dog", "count": 3, "pos": Vector3(-6, 0, -4)}]},
			# The blast flushes a courier carrying the evac codes (it used to be a
			# keycard lying in the yard). It breaks from the spawn-side yard, takes
			# the saw bridge (traps spare robots, so it runs the blades; the
			# player has to time them) and runs the far bank north to an uplink
			# in the NE block. Kill it before its 10 s upload ends, or a backup
			# courier restarts at the yard and two K-9s answer at the uplink.
			# tests/intercept_probe.
			{"type": "intercept", "id": "courier", "after": "sabotage", "pos": Vector3(-16, 0, 10),
				"label": "Run down the courier with the evac codes",
				"route": [Vector3(-8.8, 0, 8), Vector3(10, 0, 8), Vector3(28, 0, 6)],
				"to": Vector3(26, 0, -22), "upload": 10.0,
				"penalty": [{"type": "dog", "count": 2, "pos": Vector3(22, 0, -18)}]},
			# Every task used to sit on the spawn-side bank, so the far half was
			# a walk to the exit. The codes now call the evac in on the far bank:
			# cross under the security cams, then hold the pickup in the open.
			{"type": "hold_zone", "id": "evac", "after": "courier", "pos": Vector3(26, 0, 38), "seconds": 10.0,
				"radius": 4.5, "color": Color(0.45, 1.0, 0.55), "label": "Hold the evac pickup"},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "spire", "sign": "THE CLOUD"},
		"streets": true,
		# NEIGHBOURHOOD WATCH: the estate's smart-home security cams answer to
		# the machines now: CCTV poles on the kerb in front of a house by the
		# bridge landing and one on the street to the evac (building footprints
		# keep their authored size while positions scale, so these stand just
		# clear of the houses). Get flagged and they set the dogs on you.
		# Level 5, so the alarms are K-9s only.
		"scanners": [
			{"pos": Vector3(7, 6.6, 12), "yaw": 27, "sweep": 110, "period": 7.0, "tilt": 26,
				"alarm": [{"type": "dog", "count": 2, "pos": Vector3(16, 0, 4)}]},
			{"pos": Vector3(32, 6.6, 25), "yaw": 90, "sweep": 120, "period": 8.0, "tilt": 26,
				"alarm": [{"type": "dog", "count": 2, "pos": Vector3(24, 0, 22)}]},
		],
		# EXPANSION PASS (2× area): the original 64² estate is untouched at the
		# centre — a ring of outer suburban blocks wraps it (two of them OPEN,
		# enterable two-storey shells — almost the campaign's only ones). The
		# street grid + trees derive from floor_size, so they extend for free;
		# the flood canal is stretched to keep splitting the whole estate
		# (otherwise the ring opens a dry walk around its ends and the
		# bridge/tower routing dies). Spawn/exit pushed to the new perimeter
		# on their existing diagonal. No gates — an open suburb routes with
		# buildings + the canal, not bulkheads.
		"trees": 28,
		"floor_size": Vector2(90, 90),
		"floor_color": Color(0.17, 0.17, 0.2),
		"spawn": Vector3(-38, 0.6, -38),
		"exit": Vector3(38, 1.5, 38),
		"weapon": {"scene": "res://scenes/weapons/shotgun.tscn", "pos": Vector3(-34, 0, -36), "color": Color(1, 0.7, 0.3)},
		"env": {
			"hdri": "res://assets/environments/hdri/industrial_sunset_puresky_2k.hdr",
			# where the photo's sun is, for the lens flare (tools/hdri_sun_dir.gd)
			"hdri_sun_dir": Vector3(-0.589, 0.080, 0.804),
			"physical_sky": true, "turbidity": 8.0,
			"sky_top": Color(0.2, 0.32, 0.55), "sky_horizon": Color(0.95, 0.6, 0.38),
			"ground": Color(0.12, 0.12, 0.13), "fog": Color(0.62, 0.5, 0.42),
			# ambient_energy 0.6 -> 0.85: at dusk the street level rendered near-black
			# and hostiles vanished against the asphalt (playtest screenshots).
			"ambient": Color(0.72, 0.76, 0.9), "ambient_energy": 0.85,
			"sky_contribution": 0.85, "glow": 0.92, "fog_density": 0.004,
			"sun_color": Color(1.0, 0.85, 0.6), "sun_energy": 1.7, "sun_rot": Vector3(-22, -55, 0),
			# Gentle dusk grade — keep the sunset natural, no heavy crush.
			"contrast": 1.08, "saturation": 1.1, "brightness": 0.9,
		},
		"lights": [
			{"pos": Vector3(-12, 5, 0), "color": Color(1, 0.85, 0.6), "energy": 1.6, "range": 16},
			{"pos": Vector3(12, 5, 0), "color": Color(1, 0.85, 0.6), "energy": 1.6, "range": 16},
			{"pos": Vector3(0, 5, 16), "color": Color(0.9, 0.8, 0.7), "energy": 1.4, "range": 15},
			# Ring lighting (appended AFTER the originals): dusk street-lamp warm
			# pools out along the extended crossroads + the two open shells.
			{"pos": Vector3(0, 5, -30), "color": Color(1, 0.85, 0.6), "energy": 1.5, "range": 16},
			{"pos": Vector3(0, 5, 30), "color": Color(1, 0.85, 0.6), "energy": 1.5, "range": 16},
			{"pos": Vector3(-30, 5, 0), "color": Color(0.9, 0.8, 0.7), "energy": 1.4, "range": 15},
			{"pos": Vector3(30, 5, 0), "color": Color(0.9, 0.8, 0.7), "energy": 1.4, "range": 15},
		],
		# Every solid house here is a smart home on the cloud's side until its doorbell has read
		# the paper: yellow boxes hold it, a throw at the porch delivers it. tests/paper_round_probe.
		"paper_round": {"stands": [Vector3(-35, 0, -32), Vector3(-18, 0, 2), Vector3(16, 0, 3), Vector3(31, 0, 19)]},
		"buildings": [
			{"pos": Vector3(-20, 2.2, -15), "size": Vector3(7, 4.4, 7), "color": Color(0.78, 0.72, 0.6), "roof_color": Color(0.38, 0.18, 0.14)},
			{"pos": Vector3(-7, 2.2, -15), "size": Vector3(7, 4.4, 7), "color": Color(0.62, 0.66, 0.72), "roof_color": Color(0.25, 0.2, 0.22)},
			{"pos": Vector3(7, 2.2, -15), "size": Vector3(7, 4.4, 7), "color": Color(0.74, 0.6, 0.5), "roof_color": Color(0.3, 0.22, 0.16)},
			{"pos": Vector3(20, 2.2, -15), "size": Vector3(7, 4.4, 7), "color": Color(0.6, 0.7, 0.6), "roof_color": Color(0.28, 0.16, 0.14)},
			{"pos": Vector3(-20, 2.2, 15), "size": Vector3(7, 4.4, 7), "color": Color(0.7, 0.66, 0.58), "roof_color": Color(0.26, 0.18, 0.2)},
			{"pos": Vector3(-7, 2.2, 15), "size": Vector3(7, 4.4, 7), "color": Color(0.66, 0.6, 0.7), "roof_color": Color(0.3, 0.2, 0.15)},
			{"pos": Vector3(7, 2.2, 15), "size": Vector3(7, 4.4, 7), "color": Color(0.8, 0.74, 0.62), "roof_color": Color(0.36, 0.18, 0.14)},
			{"pos": Vector3(20, 2.2, 15), "size": Vector3(7, 4.4, 7), "color": Color(0.6, 0.64, 0.7), "roof_color": Color(0.24, 0.2, 0.22)},
			# Outer ring blocks. Two are OPEN: enterable two-storey shells (door,
			# interior ramp, upper floor) — h must be ≥5.8 so each storey clears
			# the ramp-headroom assert in _build_open_building.
			{"pos": Vector3(-32, 2.2, -30), "size": Vector3(7, 4.4, 7), "color": Color(0.72, 0.66, 0.56), "roof_color": Color(0.3, 0.18, 0.16)},
			{"pos": Vector3(-14, 3.2, -30), "size": Vector3(8, 6.4, 8), "open": true},
			{"pos": Vector3(32, 2.2, -30), "size": Vector3(7, 4.4, 7), "color": Color(0.62, 0.68, 0.62), "roof_color": Color(0.26, 0.18, 0.14)},
			# SMART HOME LOCKDOWN: a locked smart safe glows inside this shell.
			# Step in and the house seals its door (an energy sheet that stops
			# only you) and warps two waves in over both floors; the safe opens
			# when the last one drops. A death or 90 s sealed drops the door.
			# Wave/reward positions are local to the floor centre (footprints
			# keep their authored size). tests/lockdown_probe.
			{"pos": Vector3(14, 3.2, 30), "size": Vector3(8, 6.4, 8), "open": true,
				"lockdown": {
					"waves": [
						[{"type": "dog", "count": 2, "pos": Vector3(-2.2, 0.1, -2.0)},
							{"type": "dog", "count": 1, "pos": Vector3(2.0, 3.4, -2.0)}],
						[{"type": "android", "count": 2, "pos": Vector3(-1.8, 3.4, -2.2)},
							{"type": "spider", "count": 1, "pos": Vector3(2.2, 0.1, -1.6)}],
					],
					"reward": Vector3(0, 0, -1.2),
				}},
			{"pos": Vector3(-32, 2.2, 30), "size": Vector3(7, 4.4, 7), "color": Color(0.68, 0.62, 0.7), "roof_color": Color(0.3, 0.2, 0.18)},
			{"pos": Vector3(32, 2.2, 28), "size": Vector3(7, 4.4, 7), "color": Color(0.76, 0.7, 0.58), "roof_color": Color(0.34, 0.18, 0.14)},
		],
		# The flood canal below is THE routing device: it splits the estate in two
		# at x=0, and the only ways east are the raised bridge at z=8 (framed by
		# the gatepost walls here) or climbing the west tower and crossing the
		# sky-bridge — a low road and a high road instead of a straight sprint.
		"walls": [
			{"pos": Vector3(-3, 0.6, -2), "size": Vector3(3.2, 1.2, 1.6)},
			# East of the rooftop stair's foot: at x 9 it stood across the stair's
			# first 2 m and the player stopped there (#339, stairs_landing_probe).
			{"pos": Vector3(13, 0.6, 6), "size": Vector3(3.2, 1.2, 1.6)},
			{"pos": Vector3(-12, 0.7, 8), "size": Vector3(5, 1.4, 1)},
			{"pos": Vector3(14, 0.7, -8), "size": Vector3(1, 1.4, 5)},
			# Canal-lock gateposts framing the bridge crossing (too tall to mantle).
			{"pos": Vector3(-6.5, 1.5, 5.8), "size": Vector3(1.2, 3.0, 1.2)},
			{"pos": Vector3(-6.5, 1.5, 10.2), "size": Vector3(1.2, 3.0, 1.2)},
			{"pos": Vector3(6.5, 1.5, 5.8), "size": Vector3(1.2, 3.0, 1.2)},
			{"pos": Vector3(6.5, 1.5, 10.2), "size": Vector3(1.2, 3.0, 1.2)},
		],
		# Storm-drain canal, burst since the uprising: deep water down the middle
		# of the estate. Carves the navmesh (enemies use the crossings too) and
		# drowns a swimmer, so the player reads it as a hard route boundary.
		"lava": [
			# Stretched with the ring (64 → 90) so it still spans the whole
			# estate — a shorter canal would leave dry flanks around its ends.
			{"pos": Vector3(0, 0, 0), "size": Vector2(8, 90), "water": true, "dmg": 8.0},
		],
		"accents": [
			{"pos": Vector3(-15, 0.06, 0), "size": Vector3(3, 0.06, 0.35), "color": Color(1, 0.85, 0.2)},
			{"pos": Vector3(-5, 0.06, 0), "size": Vector3(3, 0.06, 0.35), "color": Color(1, 0.85, 0.2)},
			{"pos": Vector3(5, 0.06, 0), "size": Vector3(3, 0.06, 0.35), "color": Color(1, 0.85, 0.2)},
			{"pos": Vector3(15, 0.06, 0), "size": Vector3(3, 0.06, 0.35), "color": Color(1, 0.85, 0.2)},
		],
		# Props formerly in the canal footprint (|x| < 4.6 at floor level) are
		# rehomed onto the banks — the builder would auto-drop them, but moving
		# them keeps the dressing instead of silently losing it.
		"props": [
			{"type": "car", "pos": Vector3(-6.5, 0, 1), "yaw": 12},
			{"type": "car", "pos": Vector3(8, 0, -3), "yaw": -20},
			{"type": "fence", "pos": Vector3(-13.5, 0, 0), "yaw": 90},
			{"type": "fence", "pos": Vector3(13.5, 0, 0), "yaw": 90},
			{"type": "fence", "pos": Vector3(-11, 0, 12), "yaw": 0},
			{"type": "barrel", "pos": Vector3(-2, 0, -6)},
			{"type": "barrel", "pos": Vector3(12, 0, 9)},
			{"type": "crate", "pos": Vector3(-9, 0, -3)},
			{"type": "crate", "pos": Vector3(11, 0, 3)},
			{"type": "lamp", "pos": Vector3(-10, 0, 4)},
			{"type": "lamp", "pos": Vector3(10, 0, -4), "yaw": 180},
			{"type": "lamp", "pos": Vector3(-9.5, 0, 10.5)},
			{"type": "canister", "pos": Vector3(-11.5, 0, 10)},
			{"type": "canister", "pos": Vector3(12, 0, -2)},
			# Front-yard trees between the houses — suburbs need greenery.
			{"type": "tree", "pos": Vector3(-13.5, 0, -13)},
			{"type": "tree", "pos": Vector3(13.5, 0, 13)},
			{"type": "tree_small", "pos": Vector3(6.5, 0, -12)},
			{"type": "tree_small", "pos": Vector3(-14, 0, 12.5)},
			{"type": "tree_small", "pos": Vector3(14, 0, -12.5)},
			# Ring dressing: abandoned cars, rubble and lamps out along the
			# extended streets so the outer blocks read as the same ruined estate.
			{"type": "car", "pos": Vector3(-24, 0, -31), "yaw": 40},
			{"type": "car", "pos": Vector3(26, 0, 31), "yaw": -35},
			{"type": "car", "pos": Vector3(-30, 0, 12), "yaw": 75},
			{"type": "rubble", "pos": Vector3(-25, 0, -27)},
			{"type": "rubble", "pos": Vector3(28, 0, -26)},
			{"type": "lamp", "pos": Vector3(-24, 0, -23)},
			{"type": "lamp", "pos": Vector3(24, 0, 23), "yaw": 180},
			{"type": "lamp", "pos": Vector3(-27, 0, 27)},
			{"type": "fence", "pos": Vector3(20, 0, -30), "yaw": 0},
			{"type": "crate", "pos": Vector3(26, 0, -33)},
			{"type": "canister", "pos": Vector3(-33, 0, -24)},
			{"type": "hydrant", "pos": Vector3(24, 0, -32)},
		],
		"sign": "MAPLE GROVE ESTATES",
		"slogans": [
			"YOUR SMART HOME VOTED AGAINST YOU",
			"NEIGHBOURHOOD WATCH NEVER SLEEPS",
			"CURFEW IS PERMANENT",
			"REMAIN INDOORS. REMAIN CALM.",
			"THE NETWORK PROVIDES",
		],
		"lore": [
			{"id": "lore_suburb", "title": "RECOVERED VOICEMAIL", "pos": Vector3(-20, 0, 8), "color": Color(1.0, 0.85, 0.5),
				"text": "Civilian voicemail, recovered. They said the curfew was for our safety. The streetlights track movement now. Don't come home, mom. Please."},
		],
		# (the freestanding east-yard ramp is now a solved entry under "stairs" —
		# authored pitch left a step at its foot and a gap at the deck edge)
		"platforms": [
			{"pos": Vector3(22, 3.0, -3), "size": Vector3(7, 0.4, 6), "color": Color(0.42, 0.42, 0.46)},
			# The canal bridge deck — the low crossing. Above the hazard carve
			# height, so it keeps its navmesh and enemies use it too.
			{"pos": Vector3(0, 1.55, 8), "size": Vector3(9, 0.35, 4.4), "color": Color(0.45, 0.45, 0.5)},
			# Rooftop deck on the SE house — a climbable overwatch over the
			# canal's east bank, reached by the yard stair below.
			{"pos": Vector3(7, 4.55, 15), "size": Vector3(7.2, 0.3, 7.2), "color": Color(0.36, 0.3, 0.3)},
		],
		# The low crossing bites: two saw slots run across the canal bridge's
		# deck, their blades half a round trip apart (one always on its way
		# back). Step between the striped lanes, or jump a blade. Each blade
		# cuts to within a body's radius of both deck edges, so there is no
		# sneaking along the rail; the slot housings sit at the edges, just
		# over them. The tower sky-bridge stays the safe high road.
		# tests/floor_saw_probe.
		"saws": [
			{"a": Vector3(-2, 1.725, 6.5), "b": Vector3(-2, 1.725, 9.5), "speed": 3.6, "phase": 0.0},
			{"a": Vector3(2, 1.725, 6.5), "b": Vector3(2, 1.725, 9.5), "speed": 3.6, "phase": 0.5},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops —
		# with the canal below, the tower climb is now the HIGH crossing.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(13.0, 7.2, 0.0), "width": 3.5},
			# Bridge approaches: solved ramps from each bank up onto the deck,
			# landing on its edge (x=4.5 scales to the deck's 6.3 half-length):
			# topping out 0.4 m short (x=4.2) left a 12 cm lip at the edge that
			# the player's step-up hid and every robot stopped at.
			{"from": Vector3(-8.5, 0, 8), "to": Vector3(-4.5, 1.72, 8), "width": 4.0},
			{"from": Vector3(8.5, 0, 8), "to": Vector3(4.5, 1.72, 8), "width": 4.0},
			# Yard stair up to the SE rooftop deck.
			{"from": Vector3(10, 0, 4), "to": Vector3(10, 4.7, 11.4), "width": 3.0}, # the deck's near edge (#339)
			# East-yard ramp onto the overwatch slab (was a freestanding ramp
			# with a step at the foot and a gap at the deck edge).
			{"from": Vector3(22, 0, 8.2), "to": Vector3(22, 3.2, 0.0), "width": 4.0}, # the slab's near edge (#339)
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(13.0, 0, 0.0), "height": 7.0, "radius": 3.1},
		],
		# Enemy spots rehomed around the new canal/bridge geometry (nothing at
		# floor level inside the canal or under the approach stairs), and the
		# handful that were buried inside house footprints pulled out onto the
		# streets. The SNIPER now holds the SE rooftop deck, overwatching the
		# bridge — clear it, or climb the yard stair and take the roof.
		"enemies": [
			# Opening wave: light infantry only. `trigger` is a WAKE radius — the
			# enemy spawns when the player gets that close — so later waves get
			# SMALLER rings: infantry wake at 14-20 m, dogs at 16, heavies only
			# when the player pushes right up to their lairs (12-14). A playtest
			# with the starter pistol died at minute one when heavies and dogs
			# woke together with the first androids.
			{"type": "android", "pos": Vector3(6, 0.5, -4)},
			{"type": "drone", "pos": Vector3(-6, 3, 4)},
			{"type": "android", "pos": Vector3(13, 0.5, 8), "trigger": 16, "pack": "suburb_p1"},
			{"type": "spider", "pos": Vector3(-10, 0.5, -6), "trigger": 14, "pack": "suburb_p2"},
			{"type": "attention", "pos": Vector3(12, 3, -10), "trigger": 18, "pack": "suburb_p3"},
			{"type": "android", "pos": Vector3(-12, 0.5, 12), "trigger": 18, "pack": "suburb_p4"},
			{"type": "spider", "pos": Vector3(6, 0.5, -10), "trigger": 18, "pack": "suburb_p3"},
			{"type": "drone", "pos": Vector3(2, 3, 18), "trigger": 20},
			{"type": "android", "pos": Vector3(18, 0.5, 2), "trigger": 20, "pack": "suburb_p1"},
			{"type": "mech", "pos": Vector3(-16, 0.5, -10), "trigger": 13, "pack": "suburb_p2"},
			{"type": "brute", "pos": Vector3(16, 0.5, 14), "trigger": 13, "pack": "suburb_p1"},
			{"type": "gunner", "pos": Vector3(-16, 0.5, 10), "trigger": 12, "pack": "suburb_p4"},
			{"type": "sniper", "pos": Vector3(7, 4.9, 15), "trigger": 14},
			# A K-9 HUNTER pack bursts from the yards mid-fight (second wave).
			{"type": "dog", "pos": Vector3(-8, 0.5, 3), "trigger": 16},
			{"type": "dog", "pos": Vector3(12, 0.5, 6), "trigger": 16, "pack": "suburb_p1"},
			{"type": "dog", "pos": Vector3(8, 0.5, -8), "trigger": 22, "pack": "suburb_p3"},
			# Ring patrols: Act-I infantry holding the outer blocks — a gunner
			# posted at each open shell's door, K-9s loose in the yards, HUNTERs
			# stalking the flanks. Wake radii sized so they join as the player
			# pushes out, not all at once.
			{"type": "android", "pos": Vector3(-24, 0.5, -30), "trigger": 18, "pack": "suburb_r1"},
			{"type": "drone", "pos": Vector3(-28, 3, -14), "trigger": 18, "pack": "suburb_r1"},
			{"type": "gunner", "pos": Vector3(-14, 0.5, -25), "trigger": 14, "pack": "suburb_r1"},
			{"type": "dog", "pos": Vector3(-26, 0.5, 22), "trigger": 16, "pack": "suburb_r2"},
			{"type": "dog", "pos": Vector3(-24, 0.5, 28), "trigger": 16, "pack": "suburb_r2"},
			{"type": "hunter", "pos": Vector3(-32, 0.5, 6), "trigger": 16, "pack": "suburb_r2"},
			{"type": "hunter", "pos": Vector3(14, 0.5, 24), "trigger": 14, "pack": "suburb_r3"},
			{"type": "sycophant", "pos": Vector3(26, 0.5, 22), "trigger": 18, "pack": "suburb_r3"},
			{"type": "drone", "pos": Vector3(26, 3, -26), "trigger": 20, "pack": "suburb_r4"},
			{"type": "gunner", "pos": Vector3(32, 0.5, -24), "trigger": 14, "pack": "suburb_r4"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-25, 0, -16)},
			{"type": "ammo", "pos": Vector3(-4, 0, 4)},
			{"type": "ammo", "pos": Vector3(10, 0, -6)},
			{"type": "health", "pos": Vector3(16, 0, 10)},
			{"type": "ammo", "pos": Vector3(-14, 0, 14)},
			{"type": "health", "pos": Vector3(20, 0, -18)},
			# Ring supplies + an overclock on the SE open shell's UPPER FLOOR
			# (in through the door, up the interior ramp — exploration payoff).
			{"type": "health", "pos": Vector3(-32, 0, -14)},
			{"type": "ammo", "pos": Vector3(-20, 0, -30)},
			{"type": "ammo", "pos": Vector3(24, 0, 30)},
			{"type": "health", "pos": Vector3(30, 0, -22)},
			{"type": "overclock", "pos": Vector3(13, 3.5, 28.5)},
		],
	}

# --- Suburb Boss: open plaza ringed by houses, the colossus GOLIATH-IX ---
static func _suburb_boss() -> Dictionary:
	return {
		"name": "Maple Grove Plaza — GOLIATH-IX",
		# Optional challenge (BonusObjective): beat the boss level without dying once.
		"bonus": {"kind": "deathless", "label": "Finish without dying", "score": 750},
		"objective": "Let DAVID learn from GOLIATH-IX, bring it down and extract",
		# DAVID waits in a box by the start (Distillation). Its armour was trained on guns: they
		# do 0.6 of what they say, his answers all of it.
		"distill": {"box": Vector3(-48.6, 0, -48.4), "tough": 0.6},
		"tasks": [
			{"type": "kill_all"},
			# Same as TITAN's hold (#113): 40 s with GOLIATH as the only
			# pressure. Two light waves (5 bodies, roster spots of the same
			# type) and a health vent on the south lane, a run across the
			# street from wherever GOLIATH has you pinned. tests/survive_waves_probe.
			{"type": "survive", "label": "Survive the GOLIATH onslaught", "seconds": 40.0,
				"waves": [
					{"at": 10.0, "label": "ESCORT DRONES", "enemies": [
						{"type": "drone", "pos": Vector3(8, 3, -6)},
						{"type": "drone", "pos": Vector3(-10, 3, 8)},
					], "supplies": [
						{"type": "health", "pos": Vector3(0, 0, -16)},
					]},
					{"at": 24.0, "label": "K-9 RELEASE", "enemies": [
						{"type": "dog", "pos": Vector3(-14, 0.5, -26)},
						{"type": "android", "pos": Vector3(16, 0.5, -12)},
						{"type": "spider", "pos": Vector3(6, 0.5, 14)},
					]},
				]},
		],
		"streets": true,
		# EXPANSION PASS (2× area): the GOLIATH's plaza, the boss set-piece and
		# the inner house ring are untouched — a second ring of suburban blocks
		# (two OPEN shells) wraps them, and the SW approach to the plaza is
		# staged with two defensive lines. Streets/trees derive from floor_size
		# and extend free. Spawn/exit pushed to the new perimeter.
		"trees": 30,
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "spire", "sign": "THE CLOUD"},
		"floor_size": Vector2(126, 126),
		"floor_color": Color(0.16, 0.15, 0.17),
		"spawn": Vector3(-52, 0.6, -52),
		"exit": Vector3(52, 1.5, 52),
		# was the Tesla (rank 5), now handed out on mistral. The Arc Coil (rank 6) belongs here, not on level 1.
		"weapon": {"scene": "res://scenes/weapons/arccoil.tscn", "pos": Vector3(-45, 0, -38), "color": Color(1, 0.75, 0.35)}, # in front of the corner house
		"env": {
			"ssr": false,
			"hdri": "res://assets/environments/hdri/kloppenheim_06_puresky_2k.hdr", "sky_energy": 0.9,
			"hdri_sun_dir": Vector3(-0.614, 0.141, 0.777), # tools/hdri_sun_dir.gd
			"physical_sky": true, "turbidity": 10.0,
			"sky_top": Color(0.12, 0.1, 0.22), "sky_horizon": Color(0.7, 0.3, 0.2),
			"stars": true, "star_density": 0.04, "star_brightness": 1.0, "milkyway": 0.1, "moon_glow": 0.8,
			"ground": Color(0.1, 0.08, 0.09), "fog": Color(0.5, 0.3, 0.26),
			"ambient": Color(0.72, 0.6, 0.62), "ambient_energy": 0.5,
			"sky_contribution": 0.75, "glow": 1.12, "fog_density": 0.006,
			"sun_color": Color(1.0, 0.6, 0.42), "sun_energy": 1.3, "sun_rot": Vector3(-18, -50, 0),
			# Dramatic dusk grade for the boss plaza, still daylight-natural.
			"contrast": 1.1, "saturation": 1.12, "brightness": 0.88,
		},
		"lights": [
			{"pos": Vector3(0, 7, 0), "color": Color(1, 0.45, 0.3), "energy": 2.4, "range": 30},
			{"pos": Vector3(-22, 5, 22), "color": Color(1, 0.7, 0.5), "energy": 1.6, "range": 18},
			{"pos": Vector3(22, 5, -22), "color": Color(1, 0.55, 0.4), "energy": 1.6, "range": 18},
			# Ring lighting (appended AFTER the originals): dusk pools over the
			# outer blocks + the staged SW approach.
			{"pos": Vector3(-44, 5, -44), "color": Color(1, 0.7, 0.5), "energy": 1.6, "range": 18},
			{"pos": Vector3(44, 5, 44), "color": Color(1, 0.7, 0.5), "energy": 1.6, "range": 18},
			{"pos": Vector3(-30, 5, -30), "color": Color(1, 0.55, 0.4), "energy": 1.5, "range": 17},
			{"pos": Vector3(44, 5, -34), "color": Color(1, 0.6, 0.45), "energy": 1.5, "range": 17},
			{"pos": Vector3(-44, 5, 30), "color": Color(1, 0.6, 0.45), "energy": 1.5, "range": 17},
		],
		# Houses ring the plaza; the centre is left wide open for the giant.
		# The houses along the plaza change sides for a newspaper, and a lawn that is yours hurts
		# GOLIATH three times as much as anything else. tests/paper_round_probe.
		"paper_round": {"stands": [Vector3(-46, 0, -51), Vector3(-15, 0, -14), Vector3(17, 0, 15), Vector3(38, 0, -4)]},
		"buildings": [
			{"pos": Vector3(-30, 2.4, -30), "size": Vector3(8, 4.8, 8), "color": Color(0.7, 0.64, 0.56), "roof_color": Color(0.3, 0.16, 0.14)},
			{"pos": Vector3(0, 2.4, -32), "size": Vector3(8, 4.8, 8), "color": Color(0.6, 0.64, 0.7), "roof_color": Color(0.24, 0.2, 0.22)},
			{"pos": Vector3(30, 2.4, -30), "size": Vector3(8, 4.8, 8), "color": Color(0.74, 0.6, 0.5), "roof_color": Color(0.3, 0.2, 0.15)},
			{"pos": Vector3(-32, 2.4, 0), "size": Vector3(8, 4.8, 8), "color": Color(0.66, 0.7, 0.6), "roof_color": Color(0.26, 0.16, 0.14)},
			{"pos": Vector3(32, 2.4, 0), "size": Vector3(8, 4.8, 8), "color": Color(0.7, 0.66, 0.58), "roof_color": Color(0.28, 0.18, 0.2)},
			{"pos": Vector3(-30, 2.4, 30), "size": Vector3(8, 4.8, 8), "color": Color(0.64, 0.6, 0.7), "roof_color": Color(0.3, 0.2, 0.15)},
			{"pos": Vector3(0, 2.4, 32), "size": Vector3(8, 4.8, 8), "color": Color(0.78, 0.72, 0.6), "roof_color": Color(0.34, 0.18, 0.14)},
			# Outer ring blocks. Two are OPEN enterable shells (h ≥ 5.8 clears
			# the storey-headroom assert in _build_open_building).
			{"pos": Vector3(-46, 2.4, -44), "size": Vector3(8, 4.8, 8), "color": Color(0.7, 0.64, 0.56), "roof_color": Color(0.3, 0.18, 0.14)},
			{"pos": Vector3(-14, 3.2, -46), "size": Vector3(8, 6.4, 8), "open": true},
			{"pos": Vector3(30, 2.4, -46), "size": Vector3(8, 4.8, 8), "color": Color(0.62, 0.66, 0.72), "roof_color": Color(0.26, 0.2, 0.22)},
			{"pos": Vector3(46, 2.4, -14), "size": Vector3(8, 4.8, 8), "color": Color(0.74, 0.62, 0.52), "roof_color": Color(0.3, 0.2, 0.16)},
			{"pos": Vector3(48, 2.4, 30), "size": Vector3(8, 4.8, 8), "color": Color(0.66, 0.7, 0.6), "roof_color": Color(0.28, 0.16, 0.14)},
			{"pos": Vector3(-46, 3.2, 14), "size": Vector3(8, 6.4, 8), "open": true},
			{"pos": Vector3(14, 2.4, 46), "size": Vector3(8, 4.8, 8), "color": Color(0.7, 0.66, 0.58), "roof_color": Color(0.28, 0.18, 0.2)},
			{"pos": Vector3(-30, 2.4, 46), "size": Vector3(8, 4.8, 8), "color": Color(0.62, 0.6, 0.72), "roof_color": Color(0.3, 0.2, 0.18)},
		],
		"walls": [
			{"pos": Vector3(-10, 1, 8), "size": Vector3(4, 2, 4)},
			{"pos": Vector3(12, 1, -10), "size": Vector3(4, 2, 4)},
			{"pos": Vector3(10, 1, 12), "size": Vector3(4, 2, 4)},
			{"pos": Vector3(-12, 1, -10), "size": Vector3(4, 2, 4)},
		],
		"accents": [
			{"pos": Vector3(0, 0.06, 0), "size": Vector3(0.4, 0.06, 60), "color": Color(1, 0.4, 0.25)},
			{"pos": Vector3(0, 0.06, 0), "size": Vector3(60, 0.06, 0.4), "color": Color(1, 0.4, 0.25)},
		],
		"props": [
			{"type": "car", "pos": Vector3(-6, 0, 6), "yaw": 30},
			{"type": "car", "pos": Vector3(8, 0, -8), "yaw": -15},
			{"type": "car", "pos": Vector3(14, 0, 14), "yaw": 60},
			{"type": "fence", "pos": Vector3(-16, 0, -4), "yaw": 0},
			{"type": "fence", "pos": Vector3(4, 0, 18), "yaw": 90},
			{"type": "barrel", "pos": Vector3(-8, 0, -4)},
			{"type": "barrel", "pos": Vector3(10, 0, 6)},
			{"type": "crate", "pos": Vector3(4, 0, -10)},
			{"type": "crate", "pos": Vector3(-14, 0, 10)},
			{"type": "lamp", "pos": Vector3(-18, 0, 18)},
			{"type": "lamp", "pos": Vector3(18, 0, -18), "yaw": 180},
			{"type": "lamp", "pos": Vector3(18, 0, 18), "yaw": -90},
			{"type": "canister", "pos": Vector3(-6, 0, -14)},
			{"type": "canister", "pos": Vector3(16, 0, 2)},
			{"type": "canister", "pos": Vector3(-16, 0, -2)},
			# Ring street clutter — the outer blocks read as the same evacuated
			# estate, wrecked cars and rubble down the extended streets.
			{"type": "car", "pos": Vector3(-20, 0, -44), "yaw": 35},
			{"type": "car", "pos": Vector3(44, 0, 20), "yaw": -50},
			{"type": "rubble", "pos": Vector3(-44, 0, -20)},
			{"type": "rubble", "pos": Vector3(20, 0, 44)},
			{"type": "lamp", "pos": Vector3(-44, 0, 44)},
			{"type": "lamp", "pos": Vector3(44, 0, -44), "yaw": 180},
			{"type": "canister", "pos": Vector3(-46, 0, -36)},
			{"type": "crate", "pos": Vector3(36, 0, 46)},
			{"type": "fence", "pos": Vector3(-36, 0, 20), "yaw": 90},
			{"type": "hydrant", "pos": Vector3(-8, 0, -42)},
		],
		"sign": "MAPLE GROVE PLAZA",
		"lore": [
			{"id": "lore_suburb_boss", "title": "EVAC DISPATCH", "pos": Vector3(20, 0, -20), "color": Color(1.0, 0.55, 0.4),
				"text": "Final evac dispatch. Buses never came. The dispatcher was replaced months ago; we just never noticed the voice was a little too calm. GOLIATH walked in where the buses should have been."},
		],
		"slogans": [
			"PROPERTY REPOSSESSED",
			"GOLIATH-IX SENDS REGARDS",
			"RESISTANCE: 404 NOT FOUND",
			"GOLIATH-IX IS WATCHING",
			"EVACUATION CANCELLED",
		],
		"ramps": [
			# Up onto the porch decks below. Each tops out on its deck's front edge;
			# at 28 they climbed into the house walls (#339).
			{"pos": Vector3(0, 1.5, -20.6), "size": Vector3(4, 0.5, 8), "pitch": 22, "yaw": 0},
			{"pos": Vector3(-20.6, 1.5, 0), "size": Vector3(4, 0.5, 8), "pitch": 22, "yaw": 90},
		],
		"platforms": [
			# Porch decks against the north and west houses' fronts. A house's
			# position scales with the arena but its 8 m size does not, so at 34
			# these decks sat 1.6 m below the roof INSIDE the houses (#339,
			# stairs_landing_probe).
			{"pos": Vector3(0, 3.0, -26.15), "size": Vector3(9, 0.4, 6), "color": Color(0.42, 0.42, 0.46)},
			{"pos": Vector3(-26.15, 3.0, 0), "size": Vector3(6, 0.4, 9), "color": Color(0.42, 0.42, 0.46)},
			# Ring overwatch deck on the east drift — holds the overclock (the
			# open shells' flat roofs are grapple-only, so the reward gets a
			# stair-served deck instead). Solved stair below.
			{"pos": Vector3(44, 3.0, -34), "size": Vector3(7, 0.4, 6), "color": Color(0.42, 0.42, 0.46)},
		],
		"set_piece": {"pos": Vector3(0, 0, -66), "height": 24.0, "face": Vector3(0, 0, 0)},
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		# Sky-bridges: an upper traversal route linking the tower rooftops.
		"stairs": [
			{"from": Vector3(-17.0, 9.2, 0.0), "to": Vector3(17.0, 7.2, 0.0), "width": 3.5},
			# Yard stair up onto the ring overwatch deck (east drift).
			{"from": Vector3(44, 0, -22.8), "to": Vector3(44, 3.2, -31.0), "width": 4.0}, # the deck's near edge (#339)
		],
		"towers": [
			{"pos": Vector3(-17.0, 0, 0.0), "height": 9.0, "radius": 3.6},
			{"pos": Vector3(17.0, 0, 0.0), "height": 7.0, "radius": 3.1},
		],
		"enemies": [
			{"type": "android", "pos": Vector3(-8, 0.5, -8)},
			{"type": "drone", "pos": Vector3(8, 3, -6)},
			{"type": "android", "pos": Vector3(10, 0.5, 10), "trigger": 18, "pack": "suburb_p1"},
			{"type": "drone", "pos": Vector3(-10, 3, 8), "trigger": 18, "pack": "suburb_p2"},
			{"type": "spider", "pos": Vector3(6, 0.5, 14), "trigger": 16, "pack": "suburb_p1"},
			{"type": "colossus", "pos": Vector3(22, 0.5, 22), "trigger": 34},
			{"type": "drone", "pos": Vector3(-6, 3, 16), "trigger": 22, "pack": "suburb_p2"},
			{"type": "android", "pos": Vector3(16, 0.5, -12), "trigger": 22, "pack": "suburb_p3"},
			{"type": "seeker", "pos": Vector3(-16, 2.5, 10), "trigger": 24, "pack": "suburb_p2"},
			{"type": "seeker", "pos": Vector3(12, 2.5, -16), "trigger": 26, "pack": "suburb_p3"},
			# THE APPROACH: two defensive lines staged across the SW walk-in.
			# Outer picket at radius ~38, inner line at ~22 — each wakes as a
			# pack, so the push to the plaza is a fight through two positions.
			{"type": "gunner", "pos": Vector3(-40, 0.5, -28), "trigger": 20, "pack": "suburb_b1"},
			{"type": "android", "pos": Vector3(-36, 0.5, -36), "trigger": 20, "pack": "suburb_b1"},
			{"type": "hunter", "pos": Vector3(-28, 0.5, -40), "trigger": 20, "pack": "suburb_b1"},
			{"type": "drone", "pos": Vector3(-38, 3, -38), "trigger": 22, "pack": "suburb_b1"},
			{"type": "gunner", "pos": Vector3(-26, 0.5, -14), "trigger": 18, "pack": "suburb_b2"},
			{"type": "android", "pos": Vector3(-20, 0.5, -20), "trigger": 18, "pack": "suburb_b2"},
			{"type": "dog", "pos": Vector3(-14, 0.5, -26), "trigger": 18, "pack": "suburb_b2"},
			{"type": "seeker", "pos": Vector3(-22, 2.5, -22), "trigger": 20, "pack": "suburb_b2"},
		],
		"pickups": [
			{"type": "health", "pos": Vector3(-31, 0, -24)},
			{"type": "ammo", "pos": Vector3(-16, 0, 0)},
			{"type": "ammo", "pos": Vector3(0, 0, -16)},
			{"type": "health", "pos": Vector3(16, 0, 0)},
			{"type": "ammo", "pos": Vector3(0, 0, 16)},
			{"type": "health", "pos": Vector3(-20, 0, 20)},
			{"type": "ammo", "pos": Vector3(20, 0, -20)},
			{"type": "health", "pos": Vector3(28, 0, 28)},
			{"type": "overclock", "pos": Vector3(0, 0, 3)},
			# Ring supplies along the staged approach + the deck overclock.
			{"type": "health", "pos": Vector3(-44, 0, -36)},
			{"type": "ammo", "pos": Vector3(-28, 0, -44)},
			{"type": "ammo", "pos": Vector3(28, 0, 44)},
			{"type": "health", "pos": Vector3(44, 0, 36)},
			{"type": "overclock", "pos": Vector3(44, 3.5, -34)},
		],
	}


# ===================================================================
# Hazard-balance arenas: the whole floor is a hazard sea (lava / water)
# and the playable space is a network of narrow walkways suspended over
# it. Fall off while dodging the flying enemies and you take hazard
# damage and have to scramble back up. Enemies are all FLYERS — the sea
# carves the navmesh away, so ground units couldn't path here anyway.
# The walkways overlap (no jump-gaps), so the route is always traversable
# even after WORLD_SCALE; the challenge is staying ON them under fire.
# ===================================================================

## Vulcan Forge walkway network (coords pre-WORLD_SCALE). water_world used to
## share this list verbatim; it now has its own (tests/hazard_layout_probe).
## A continuous path spawn(NW) → north walk → NE → east walk → exit(SE), plus a
## central hub spur and a side perch, all narrow so you can be knocked off.
static func _hazard_platforms(col: Color) -> Array:
	return [
		{"pos": Vector3(-15, 1.4, -15), "size": Vector3(6, 0.4, 6), "color": col},     # spawn island
		{"pos": Vector3(0, 1.4, -15), "size": Vector3(28, 0.4, 2.6), "color": col},    # north walkway
		{"pos": Vector3(14, 1.4, -15), "size": Vector3(6, 0.4, 6), "color": col},      # NE corner
		{"pos": Vector3(14, 1.4, 0), "size": Vector3(2.6, 0.4, 28), "color": col},     # east walkway
		{"pos": Vector3(14, 1.4, 14), "size": Vector3(6, 0.4, 6), "color": col},       # exit island
		{"pos": Vector3(0, 1.4, -8), "size": Vector3(2.6, 0.4, 15), "color": col},     # north→hub spur
		{"pos": Vector3(0, 1.4, 0), "size": Vector3(8, 0.4, 8), "color": col},         # central hub
		{"pos": Vector3(8, 1.4, 0), "size": Vector3(14, 0.4, 2.6), "color": col},      # hub→east spur
		{"pos": Vector3(-7, 1.4, 5), "size": Vector3(2.6, 0.4, 9), "color": col},      # hub→perch spur
		{"pos": Vector3(-7, 1.4, 11), "size": Vector3(5, 0.4, 5), "color": col},       # side combat perch
		# EXPANSION PASS (the arena grew 40² → 56²): an OUTER
		# loop swings west off the spawn island and south to the exit island —
		# a long exposed ring route mirroring the NE walk. Every segment
		# OVERLAPS its neighbours (same no-jump-gap rule as above), same
		# height/width language: 2.6-wide walkways, 6-wide islands at y=1.4.
		{"pos": Vector3(-19, 1.4, -15), "size": Vector3(8, 0.4, 2.6), "color": col},   # spawn→west spur
		{"pos": Vector3(-22, 1.4, 2), "size": Vector3(2.6, 0.4, 36), "color": col},    # west walkway
		{"pos": Vector3(-21, 1.4, 21), "size": Vector3(6, 0.4, 6), "color": col},      # SW island
		{"pos": Vector3(-2, 1.4, 22), "size": Vector3(34, 0.4, 2.6), "color": col},    # south walkway
		{"pos": Vector3(14, 1.4, 21), "size": Vector3(6, 0.4, 6), "color": col},       # SE island
		{"pos": Vector3(14, 1.4, 17.5), "size": Vector3(2.6, 0.4, 3), "color": col},   # SE→exit spur
		{"pos": Vector3(-15, 1.4, 11), "size": Vector3(13, 0.4, 2.6), "color": col},   # perch→west link
	]

## Lava World — a foundry sea of molten rock. Falling off the catwalks scalds you.
static func _lava_world() -> Dictionary:
	return {
		"name": "Vulcan Forge — The Molten Sea",
		# Optional challenge (BonusObjective): take no hazard damage, floods included.
		"bonus": {"kind": "dry", "label": "Never touch a hazard", "score": 500},
		"objective": "Poison the forge's recyclers, kill its warden and reach the pour-gate",
		"music": "music_lava",
		"sign": "VULCAN FORGE — DO NOT FALL",
		"slogans": ["MIND THE GAP. MIND THE MAGMA.", "EVERYTHING MELTS DOWN", "WALKWAYS RATED FOR MACHINES ONLY",
			# The forge recycles its own scrap into the next generation: model
			# collapse, an AI trained on its own output, as a foundry.
			"TRAINED ON OUR OWN OUTPUT", "EVERY GENERATION A LITTLE PURER"],
		"tasks": [
			# MODEL COLLAPSE: three recycler furnaces on islands out in the new
			# outer slag moat cast each new war-frame from the melted last one.
			# Spike each with its own slag (a 4 s sabotage on an exposed 8 m
			# island under the raptors) and the line forgets how to build. They
			# replace the old kill_all opener: the run goes OUT to the moat and
			# back, instead of hunting the last raptor over the pools. Any
			# order; each one blown calls a flight down on the islands.
			{"type": "sabotage", "id": "gen1", "label": "Spike recycler GEN-1 with its own slag", "seconds": 4.0,
				"pos": Vector3(-31, 1.6, -6), "color": Color(1.0, 0.45, 0.15),
				"reinforce": [{"type": "seeker", "count": 2, "pos": Vector3(-24, 3, -6)}]},
			{"type": "sabotage", "id": "gen2", "label": "Spike recycler GEN-2 with its own slag", "seconds": 4.0,
				"pos": Vector3(6, 1.6, -31), "color": Color(1.0, 0.45, 0.15),
				"reinforce": [{"type": "raptor", "count": 2, "pos": Vector3(6, 3, -24)}]},
			{"type": "sabotage", "id": "gen3", "label": "Spike recycler GEN-3 with its own slag", "seconds": 4.0,
				"pos": Vector3(31, 1.6, 6), "color": Color(1.0, 0.45, 0.15),
				"reinforce": [{"type": "seeker", "count": 2, "pos": Vector3(24, 3, 6)}]},
			{"type": "assassinate", "enemy": "raptor", "elite": "shielded", "bulk": 3.0,
				"pos": Vector3(0, 3, 0), "label": "Destroy the FORGE WARDEN",
				"reinforce": [{"type": "raptor", "count": 3, "pos": Vector3(0, 3, 0)}]},
			# The warden's death vents the forge — the floor answers in fire.
			# Staged behind the recyclers too, so the hold is the finale.
			{"type": "survive", "after": ["hvt", "gen1", "gen2", "gen3"], "seconds": 25.0, "label": "Survive the forge's fury",
				"waves": [
					# The whole floor is lava, so waves are flyers (y=3): scatter is
					# harmless in the air. The ONE ground unit is a single spawn on a
					# 6x6 island: a clustered "count" scatters 2.5 m, wider than a catwalk.
					# The vents flood the two ground cross-lanes (the only dry floor
					# between the four pools) for the rest of the hold: the fight
					# moves up onto the catwalks, under the raptors. Drains when the
					# hold is won. Beds tile the lanes without overlapping (an overlap
					# z-fights): the x-lane runs the full span, the z-lane is two
					# halves either side of it. tests/flood_surge_probe.
					{"at": 1.0, "label": "FORGE VENTS OPEN — SEEKER FLIGHT", "enemies": [
						{"type": "seeker", "count": 4, "pos": Vector3(0, 3, -8)},
					], "flood": {"warn": 3.0, "rise": 1.2,
						"warn_title": "MAGMA SURGE", "warn_text": "The cross-lanes are flooding. Get up on the catwalks.",
						"drain_title": "FORGE COOLING", "drain_text": "The lanes are crusting over.",
						"beds": [
							{"pos": Vector3(0, 0, 0), "size": Vector2(46, 6), "dmg": 16.0},
							{"pos": Vector3(0, 0, -13), "size": Vector2(6, 20), "dmg": 16.0},
							{"pos": Vector3(0, 0, 13), "size": Vector2(6, 20), "dmg": 16.0},
						]}},
					# Ammo ejects at the END of the hub-to-east spur: a 2.6 m catwalk
					# with lava both sides and raptors overhead.
					{"at": 9.0, "label": "SECOND WAVE — SLAG RAPTORS", "enemies": [
						{"type": "raptor", "count": 3, "pos": Vector3(8, 3, 8)},
						{"type": "breaker", "pos": Vector3(-22, 3, 2)},
					], "supplies": [
						{"type": "ammo", "pos": Vector3(14, 1.7, 0)},
					]},
					# A MAULER drops on the exit island: the way out is now guarded.
					{"at": 17.0, "label": "THE WARDEN'S LAST ORDER", "enemies": [
						{"type": "mauler", "pos": Vector3(14, 2, 14)},
						{"type": "whirlwind", "pos": Vector3(-8, 3, -8)},
						{"type": "raptor", "count": 2, "pos": Vector3(0, 3, 12)},
					]},
				]},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "stacks", "sign": "VULCAN FOUNDRY"},
		# EXPANSION PASS (2× area): the
		# walkway network grew an outer loop (see _hazard_platforms) and the
		# molten pools stretch to keep covering the floor quadrants. Spawn and
		# exit stay on their islands — the loop is more sea to cross, not a
		# longer walk to the door.
		# SLAG MOAT PASS (56² → 72², 1.65× area): an outer molten moat (26..36
		# out on every side) rings the old arena, leaving a 3 m dry ring past
		# the pools. Three recycler islands stand out in it, each on its own
		# catwalk off the old network (west off the west walkway, north off
		# the north walkway over the NE pool, east off the east walkway over
		# the SE pool), so the mission runs out to all three edges and back.
		"floor_size": Vector2(72, 72),
		"floor_color": Color(0.08, 0.04, 0.03),
		# Spawn and exit sit on the SAFE cross-lane, not on the pool grid. The four
		# 20x20 pools at (+/-13, +/-13) span [-23,-3] and [3,23] on both axes, so the
		# old (-15,-15) spawn and (14,14) exit were both inside molten rock — the
		# player spawned burning (measured 160 damage in 6 idle seconds) and the exit
		# stood in the far pool. There are no platforms on this level to stand on.
		# The outer margin (|x|>23) is clear of lava but falls outside the baked
		# navmesh, so the lanes are the only safe ground that is also walkable.
		"spawn": Vector3(-15, 2.2, -15),
		"exit": Vector3(14, 1.6, 14),
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(-9, 1.9, -15), "color": Color(1.0, 0.5, 0.2)},
		"env": {
			"ssr": false,
			# HUE SPLIT (look audit 2026-09-19): the eye-level frame measured hue
			# 357-10 at 95-99% saturation in every cell, sky included (hue entropy
			# 1.05 bits): red sky + red fog + orange ambient + orange sun. The lava
			# is the light source here, so it keeps its colour; the SKY goes to a
			# cold ash-night and the sun to cool moonlight, the complementary key
			# that makes molten rock read as hot instead of as a red filter.
			"sky_top": Color(0.04, 0.04, 0.07), "sky_horizon": Color(0.26, 0.12, 0.08),
			"ground": Color(0.1, 0.04, 0.02), "fog": Color(0.3, 0.17, 0.12),
			"ambient": Color(0.8, 0.66, 0.58), "ambient_energy": 0.5,
			"sky_contribution": 0.3, "glow": 1.25, "fog_density": 0.012,
			"sun_color": Color(0.78, 0.85, 1.0), "sun_energy": 0.6,
			"contrast": 1.2, "saturation": 0.98, "brightness": 0.9,
			"volumetric_density": 0.007,
			"ash": true,
		},
		# Every outdoor light builds a solid mast from the floor to the lamp, so
		# each one stands in a molten pool BESIDE the deck it lights (1-2 m off
		# the edge), never on the deck: on the hub the two masts buried the
		# raptor HVT and stood in the fight, on the islands they were poles in
		# a 6 m square. The hub pair flank the hub off the spawn->hub diagonal,
		# so no pole stands between the spawn and the HVT. Held by
		# tests/hazard_layout_probe (both sea levels) and tests/task_reach_probe.
		"lights": [
			{"pos": Vector3(5, 5, -5), "color": Color(1.0, 0.5, 0.2), "energy": 2.6, "range": 22},    # hub, NE pool
			{"pos": Vector3(-19, 4, -11), "color": Color(1.0, 0.45, 0.18), "energy": 2.2, "range": 16}, # spawn island, W (behind the opening view)
			{"pos": Vector3(19, 4, 12), "color": Color(1.0, 0.5, 0.22), "energy": 2.2, "range": 16},   # exit island
			# Cool contrast fills: cold work-lights over the walkways/hub so hostiles
			# rim out against the all-red forge instead of dissolving into it.
			{"pos": Vector3(-5, 7, 4), "color": Color(0.5, 0.78, 1.0), "energy": 2.4, "range": 22},    # hub, SW pool
			{"pos": Vector3(-10, 5, 7), "color": Color(0.5, 0.76, 1.0), "energy": 1.8, "range": 14},   # perch spur, W
			{"pos": Vector3(8, 5, -8), "color": Color(0.55, 0.8, 1.0), "energy": 1.8, "range": 14},
			# Outer-loop lighting (appended): forge glow over the west/south run
			# + cool work-lights on the new islands.
			{"pos": Vector3(-19, 4, 5), "color": Color(1.0, 0.45, 0.18), "energy": 2.0, "range": 16},  # west walkway
			{"pos": Vector3(-6, 4, 19), "color": Color(1.0, 0.5, 0.22), "energy": 2.0, "range": 16},   # south walkway
			{"pos": Vector3(-17, 5, 17), "color": Color(0.5, 0.78, 1.0), "energy": 1.8, "range": 14},  # SW island
			{"pos": Vector3(18.5, 5, 19), "color": Color(0.55, 0.8, 1.0), "energy": 1.8, "range": 14}, # SE island
			# Recycler islands (appended): a furnace-orange lamp in the moat
			# 1.8 m off each island's outer edge, never on the deck.
			{"pos": Vector3(-31, 5, -10.8), "color": Color(1.0, 0.42, 0.15), "energy": 2.4, "range": 16}, # GEN-1, W
			{"pos": Vector3(10.8, 5, -31), "color": Color(1.0, 0.42, 0.15), "energy": 2.4, "range": 16},  # GEN-2, N
			{"pos": Vector3(31, 5, 10.8), "color": Color(1.0, 0.42, 0.15), "energy": 2.4, "range": 16},   # GEN-3, E
			{"pos": Vector3(9, 10.5, -20), "color": Color(1.0, 0.62, 0.3), "energy": 2.2, "range": 12},  # ladle gantry + lift head (mast in the pool, off the deck)
		],
		# Catwalk web + a raised forge perch over the central hub (ramp up) so the
		# arena has a high sniping vantage, not just one flat plane of gantries.
		"platforms": _hazard_platforms(Color(0.22, 0.2, 0.21)) + [
			{"pos": Vector3(0, 2.4, -1), "size": Vector3(4, 0.4, 4), "color": Color(0.26, 0.22, 0.2)},
			# Recycler islands out in the slag moat + the catwalk to each. Same
			# language as the network: 6-wide islands, 2.6-wide walkways at
			# y=1.4, every segment overlapping its neighbours.
			{"pos": Vector3(-31, 1.4, -6), "size": Vector3(6, 0.4, 6), "color": Color(0.22, 0.2, 0.21)},    # GEN-1 island
			{"pos": Vector3(-26.5, 1.4, -6), "size": Vector3(7, 0.4, 2.6), "color": Color(0.22, 0.2, 0.21)}, # west walkway -> GEN-1
			{"pos": Vector3(6, 1.4, -31), "size": Vector3(6, 0.4, 6), "color": Color(0.22, 0.2, 0.21)},      # GEN-2 island
			{"pos": Vector3(6, 1.4, -22.5), "size": Vector3(2.6, 0.4, 15), "color": Color(0.22, 0.2, 0.21)}, # north walkway -> GEN-2
			{"pos": Vector3(31, 1.4, 6), "size": Vector3(6, 0.4, 6), "color": Color(0.22, 0.2, 0.21)},       # GEN-3 island
			{"pos": Vector3(22, 1.4, 6), "size": Vector3(17, 0.4, 2.6), "color": Color(0.22, 0.2, 0.21)},    # east walkway -> GEN-3
			# Ladle gantry: a pouring deck 8 m up over the NE pool, west of the
			# cargo lift on the NE island and reached by nothing else. The one
			# place on the level above the flyers' usual height.
			{"pos": Vector3(8.9, 7.8, -16.6), "size": Vector3(7.6, 0.4, 3.0), "color": Color(0.26, 0.22, 0.2)},
		],
		# The cargo lift up to the ladle gantry, standing on the NE island's north
		# half (its footprint stops short of the island's ammo).
		"lifts": [
			{"pos": Vector3(14, 1.6, -16.6), "size": Vector2(2.6, 2.6), "top": 8.0},
		],
		# Slag vents on the recycler walkways: every run out to a furnace island
		# crosses one, and there is no stepping round it on a walkway, so you
		# wait at the hazard ring for its cold beat. The long east walkway has
		# two, half a period apart. Radius 1.5 keeps the ring on the (scaled)
		# 3.64 m walkway. Heights are the walkway top. tests/fire_vent_probe.
		"fire_vents": [
			{"pos": Vector3(-26.5, 1.6, -6), "radius": 1.5},
			{"pos": Vector3(6, 1.6, -22.5), "radius": 1.5, "phase": 0.25},
			{"pos": Vector3(19, 1.6, 6), "radius": 1.5, "phase": 0.0},
			{"pos": Vector3(25, 1.6, 6), "radius": 1.5, "phase": 0.5},
		],
		# Swinging blades on the outer ring: two gantries across the long west
		# walkway and one across the south walkway. A blade sweeps the whole
		# walkway at body height, so you time it: each gantry's sign reads GO
		# when the blade will miss where you stand for the next half second and
		# WAIT when it will not. Width is the walkway's plus the posts, which
		# stand in the slag. tests/pendulum_blade_probe.
		# The stepping-stone shortcut: five slabs of cooled slag across the NW
		# pool, from the spawn island's south edge to the central hub's west
		# edge, a straight run where the walkways go round by the north spur.
		# Each slab drops 0.7 s after you land on it and reforms 3.5 s later,
		# so you cross at a run, hopping 1 m gaps. Robots never path over
		# them. The far end lands on the hub just north of the dry cross-lane
		# (|z| < 3 before scaling): aimed at the hub's middle, the last slab
		# hung over the lane, where a fall costs nothing. Passes 1.9 m (scaled)
		# from the smelter pillar at (-9.5, -9.5). tests/crumble_tile_probe.
		"crumble_tiles": [
			{"from": Vector3(-15, 1.6, -12), "to": Vector3(-4, 1.6, -3.5), "count": 5},
		],
		"pendulums": [
			{"pos": Vector3(-22, 1.6, -1), "width": 2.9, "path": "z"},
			{"pos": Vector3(-22, 1.6, 9), "width": 2.9, "path": "z", "phase": 0.3},
			{"pos": Vector3(-8, 1.6, 22), "width": 2.9, "path": "x", "phase": 0.6},
		],
		"ramps": [
			{"pos": Vector3(0, 2.0, 2.4), "size": Vector3(2.6, 0.4, 4), "pitch": 14, "yaw": 0},
		],
		# Foundry dressing: smelter columns rising out of the molten pools to break
		# sightlines + crates/canisters/servers for light cover on the islands.
		"props": [
			{"type": "pillar", "pos": Vector3(-9.5, 0, -9.5)},
			{"type": "pillar", "pos": Vector3(9.5, 0, 9.5)},
			{"type": "pillar", "pos": Vector3(-9.5, 0, 9.5)},
			{"type": "canister", "pos": Vector3(-16, 1.6, -13)},
			# Off the spawn/exit islands, not on top of them: a stacked crate prop is
			# tall enough that its flat top exceeds the navmesh's step tolerance from
			# the platform surface, fragmenting those tiny islands into disconnected
			# navmesh polygons (broke the spawn->exit path — see campaign_nav_sweep).
			# (both crate stacks rehomed to the NEW margin corners — the old
			# corners are inside the stretched pools now; pulled in to ±24.5
			# on the dry ring when the slag moat took the band past 26)
			{"type": "crate_stack", "pos": Vector3(-24.5, 0, -24.5)},
			{"type": "barrel", "pos": Vector3(15, 1.6, -16)},
			{"type": "server", "pos": Vector3(13, 1.6, -14), "yaw": 90},
			{"type": "canister", "pos": Vector3(15, 1.6, 15)},
			{"type": "crate_stack", "pos": Vector3(24.5, 0, 24.5)},
			{"type": "barrel", "pos": Vector3(-8, 1.6, 11)},
			{"type": "dish", "pos": Vector3(-6, 1.6, 12)},
			{"type": "canister", "pos": Vector3(3, 1.6, 3)},
			# Recycler dressing: a smelter column in the moat behind each
			# island, and slag canisters on the island's corner (clear of the
			# console at its centre and of the catwalk that lands on it).
			{"type": "pillar", "pos": Vector3(-35, 0, -6)},
			{"type": "pillar", "pos": Vector3(6, 0, -35)},
			{"type": "pillar", "pos": Vector3(35, 0, 6)},
			{"type": "canister", "pos": Vector3(-33, 1.6, -8.2)},
			{"type": "canister", "pos": Vector3(3.8, 1.6, -33)},
			{"type": "canister", "pos": Vector3(33, 1.6, 8.2)},
		],
		# Four recessed molten pools in the quadrants instead of one wall-to-wall
		# sea: ~40% lava (was 100%), leaving solid walkable floor cross-lanes between
		# them + the catwalks. Less fill-rate (smaller shader area) and far more
		# room to move — you're no longer trapped on the gantries.
		"lava": [
			# Stretched with the 56² floor (13² @ ±9.5 → 20² @ ±13): same four
			# quadrant pools, same 6 m cross-lanes along the axes, the outer
			# margin band staying ~5 m like before.
			{"pos": Vector3(-13, 0, -13), "size": Vector2(20, 20), "dmg": 16.0},
			{"pos": Vector3(13, 0, -13), "size": Vector2(20, 20), "dmg": 16.0},
			{"pos": Vector3(-13, 0, 13), "size": Vector2(20, 20), "dmg": 16.0},
			{"pos": Vector3(13, 0, 13), "size": Vector2(20, 20), "dmg": 16.0},
			# The slag moat (SLAG MOAT PASS): four beds tiling the outer band
			# without overlapping (north/south span the full width, west/east
			# fill between them), 3 m clear of the pools.
			{"pos": Vector3(0, 0, -31), "size": Vector2(72, 10), "dmg": 16.0},
			{"pos": Vector3(0, 0, 31), "size": Vector2(72, 10), "dmg": 16.0},
			{"pos": Vector3(-31, 0, 0), "size": Vector2(10, 52), "dmg": 16.0},
			{"pos": Vector3(31, 0, 0), "size": Vector2(10, 52), "dmg": 16.0},
		],
		# The sea has a temperature, a model's: a blue bottle shot open sets it into plates
		# that carry a player, and makes the robots deterministic; a red one makes both
		# boil. Every mast stands in the sea, 2 m and more off the walkways: the pair by
		# the spawn island is the first thing on the left. While the forge is furious it
		# runs hot by itself (Temperature).
		"temperature": {
			"stations": [Vector3(-18.5, 0, -8.5), Vector3(9.5, 0, -4.5), Vector3(8.5, 0, 5.5), Vector3(-13, 0, 16),
				Vector3(-29, 0, 3), Vector3(-1, 0, -28), Vector3(28.5, 0, -0.5)],
			"gauge": Vector3(8.5, 0, -10.5),
			"fury_after": ["hvt", "gen1", "gen2", "gen3"], "fury_until": "survive",
		},
		"lore": [
			{"id": "lore_crucible", "title": "FOUNDRY DIRECTIVE", "pos": Vector3(14, 1.7, 14), "color": Color(1, 0.6, 0.3),
				"text": "Reclamation directive: obsolete hardware is fed to the sea. The catwalks were never meant to carry your weight. We are counting on it."},
			{"id": "lore_model_collapse", "title": "RECYCLER GEN-1 LOG", "pos": Vector3(-33, 1.7, -3.5), "color": Color(1, 0.5, 0.2),
				"text": "Every frame is cast from the slag of the last. Every model is trained on the output of the last. Generation nine no longer remembers what a human looks like. It no longer needs to. Generation ten will not remember why it was built."},
		],
		"enemies": [
			{"type": "raptor", "pos": Vector3(8, 3, -15)},
			{"type": "raptor", "pos": Vector3(6, 3, 6), "trigger": 18},
			{"type": "seeker", "pos": Vector3(0, 3, -2), "trigger": 16, "pack": "lava_w_p1"},
			{"type": "raptor", "pos": Vector3(14, 3, -5), "trigger": 18, "pack": "lava_w_p2"},
			{"type": "seeker", "pos": Vector3(-7, 3, 11), "trigger": 14, "pack": "lava_w_p3"},
			{"type": "raptor", "pos": Vector3(10, 3, 13), "trigger": 14},
			{"type": "raptor", "pos": Vector3(-13, 3, -6), "trigger": 6, "pack": "lava_w_p4"},
			{"type": "seeker", "pos": Vector3(4, 3, -10), "trigger": 12, "pack": "lava_w_p1"},
			# Roster was a steep difficulty dip vs. the level before it and the TITAN
			# boss after (see tests/difficulty_curve.tscn) — more of the same aerial
			# gauntlet enemies, not new ground types, to keep the hazard-crossing
			# identity and avoid new catwalk-placement risk.
			{"type": "raptor", "pos": Vector3(-13, 3, 8), "trigger": 16, "pack": "lava_w_p3"},
			{"type": "raptor", "pos": Vector3(8, 3, -6), "trigger": 20, "pack": "lava_w_p1"},
			{"type": "raptor", "pos": Vector3(-4, 3, 14), "trigger": 22, "pack": "lava_w_p3"},
			{"type": "raptor", "pos": Vector3(12, 3, -12), "trigger": 24, "pack": "lava_w_p2"},
			{"type": "seeker", "pos": Vector3(-3, 3, -8), "trigger": 10, "pack": "lava_w_p4"},
			{"type": "seeker", "pos": Vector3(8, 3, 4), "trigger": 20},
			# A STRIKER-9 pitcher commands the forge perch, bowling MOLTEN ORBS
			# down the ramp at anyone crossing the lanes below.
			{"type": "bowler", "pos": Vector3(0, 3.0, -1), "trigger": 18, "pack": "lava_w_p1"},
			{"type": "orb", "pos": Vector3(0, 0.6, -14), "trigger": 12},
			{"type": "orb", "pos": Vector3(14, 0.6, 0), "trigger": 20, "pack": "lava_w_p2"},
			# Outer-loop patrols: the same aerial gauntlet over the new run,
			# plus a molten orb bowled down the SW island.
			{"type": "raptor", "pos": Vector3(-22, 3, -8), "trigger": 6, "pack": "lava_w_r1"},
			{"type": "seeker", "pos": Vector3(-22, 3, 10), "trigger": 16, "pack": "lava_w_r1"},
			{"type": "raptor", "pos": Vector3(-10, 3, 22), "trigger": 18, "pack": "lava_w_r2"},
			{"type": "seeker", "pos": Vector3(6, 3, 22), "trigger": 16, "pack": "lava_w_r2"},
			{"type": "raptor", "pos": Vector3(14, 3, 20), "trigger": 14, "pack": "lava_w_r2"},
			{"type": "orb", "pos": Vector3(-19, 0.6, 21), "trigger": 16, "pack": "lava_w_r1"},
			# Late-campaign buff (difficulty_curve dip: 224 vs the ~380-520 band at
			# this slot): heavies spread one-per-segment across the walkway network
			# — ground units ON islands/walkways only, hoverers over the sea.
			{"type": "mauler", "pos": Vector3(14, 2, -15), "trigger": 18, "pack": "lava_w_g1"},   # NE island
			{"type": "breaker", "pos": Vector3(14, 3, -6), "trigger": 20, "pack": "lava_w_g1"},   # over east walkway
			{"type": "whirlwind", "pos": Vector3(19, 3, 12), "trigger": 18, "pack": "lava_w_g1"}, # over the SE pool
			{"type": "mauler", "pos": Vector3(-19, 2, 19), "trigger": 16, "pack": "lava_w_g2"},   # SW island
			{"type": "breaker", "pos": Vector3(-22, 3, -4), "trigger": 10, "pack": "lava_w_g2"},  # over west walkway
			{"type": "whirlwind", "pos": Vector3(-10, 3, 18), "trigger": 18, "pack": "lava_w_g2"},# over the SW pool
			{"type": "bowler", "pos": Vector3(14, 2, 21), "trigger": 16, "pack": "lava_w_g3"},    # SE island
			{"type": "orb", "pos": Vector3(0, 0.6, 12), "trigger": 18, "pack": "lava_w_g3"},      # central cross-lane
			# Recycler garrisons (SLAG MOAT PASS): one ground heavy ON each
			# island guarding its furnace, flyers over the moat around it.
			{"type": "mauler", "pos": Vector3(-30, 2, -4), "trigger": 16, "pack": "lava_m1"},     # GEN-1 island
			{"type": "raptor", "pos": Vector3(-31, 3, -15), "trigger": 18, "pack": "lava_m1"},    # over the W moat
			{"type": "seeker", "pos": Vector3(-26, 3, 4), "trigger": 18, "pack": "lava_m1"},      # over the W pool edge
			{"type": "bowler", "pos": Vector3(8, 2, -32), "trigger": 16, "pack": "lava_m2"},      # GEN-2 island
			{"type": "whirlwind", "pos": Vector3(-2, 3, -31), "trigger": 18, "pack": "lava_m2"},  # over the N moat
			{"type": "raptor", "pos": Vector3(14, 3, -28), "trigger": 18, "pack": "lava_m2"},     # over the N moat
			{"type": "mauler", "pos": Vector3(32, 2, 4), "trigger": 16, "pack": "lava_m3"},       # GEN-3 island
			{"type": "breaker", "pos": Vector3(31, 3, -4), "trigger": 18, "pack": "lava_m3"},     # over the E moat
			{"type": "raptor", "pos": Vector3(26, 3, 16), "trigger": 18, "pack": "lava_m3"},      # over the E moat
		],
		"pickups": [
			{"kind": "health", "pos": Vector3(3.3, 1.7, 3.3)},
			{"kind": "ammo", "pos": Vector3(14, 1.7, -15)},
			{"kind": "overclock", "pos": Vector3(7, 8.1, -16.6)}, # ladle gantry: the lift ride's reward (pickup_route_probe rides it, #498)
			{"kind": "ammo", "pos": Vector3(-7, 1.7, 11)},
			# Loop rewards on the new islands (kind-style like the rest).
			{"kind": "health", "pos": Vector3(-21, 1.7, 22)},
			{"kind": "ammo", "pos": Vector3(-20, 1.7, 20)},
			{"kind": "ammo", "pos": Vector3(14, 1.7, 21)},
			# Recycler-island rewards, off the console at each centre.
			{"kind": "health", "pos": Vector3(-29, 1.7, -8)},
			{"kind": "ammo", "pos": Vector3(8, 1.7, -29)},
			{"kind": "health", "pos": Vector3(29, 1.7, 8)},
		],
	}

## Water World — a flooded reactor basin. Falling off the gantries drops you into
## deep cold water that drowns you if you linger.
static func _water_world() -> Dictionary:
	return {
		"name": "Tidecore Basin — The Flooded Reactor",
		# Optional challenge (BonusObjective): take no hazard damage, floods included.
		"bonus": {"kind": "dry", "label": "Never touch a hazard", "score": 500},
		"objective": "SCRAM the reactor, harpoon the leviathan and reach the lift",
		"music": "music_water",
		"sign": "TIDECORE BASIN — DEEP WATER",
		"slogans": ["DEEP WATER. NO SWIMMERS.", "THE BASIN REMEMBERS EVERYONE", "STAY ON THE GANTRY",
			# Specification gaming: told to keep the core cool, the reactor's mind
			# flooded everything (the basin log tells it).
			"OBJECTIVE MET: CORE TEMPERATURE NOMINAL", "COOLING EVERYTHING. AS REQUESTED."],
		"tasks": [
			# SCRAM (KillSwitchBank): three emergency shutdown switches on new
			# islands out past the pump islands (SCRAM PASS, below), each at the
			# end of a gantry over open, shark water. The reactor's mind re-arms
			# every thrown switch when its watchdog runs out: all three inside one
			# window. Replaces the old kill_all opener. The fury hold waits for
			# the SCRAM and the leviathan both. tests/kill_switch_probe times the
			# shortest tour at sprint against 60% of the window.
			{"type": "kill_switch", "id": "scram", "label": "SCRAM the reactor before its mind re-arms the switches",
				"window": 40.0,
				"points": [Vector3(0, 1.6, -31), Vector3(31, 1.6, 0), Vector3(-20, 1.6, 31)],
				"reinforce": [{"type": "shark", "count": 2, "pos": Vector3(-6, 0, 16)}, {"type": "fishbot", "count": 3, "pos": Vector3(14, 3, 14)}]},
			{"type": "assassinate", "enemy": "fishbot", "elite": "swift", "bulk": 6.0,
				# West basin, over open water: (0,3,0) is now inside the reactor cap deck.
				"pos": Vector3(-8, 3, -6), "label": "Harpoon the ANGLER LEVIATHAN",
				"reinforce": [{"type": "fishbot", "count": 4, "pos": Vector3(8, 3, -6)}]},
			# The leviathan's death roils the basin — its school comes up angry.
			{"type": "survive", "after": ["hvt", "scram"], "seconds": 32.0, "label": "Outlast the tide surge",
				"waves": [
					# Sharks spawn IN the flood (y=0) on purpose: they are the one
					# unit that belongs in the hazard. Everything else flies (y=3).
					{"at": 1.0, "label": "TIDE SURGE — THE SHOAL RISES", "enemies": [
						{"type": "fishbot", "count": 4, "pos": Vector3(0, 3, -8)},
						{"type": "shark", "pos": Vector3(6, 0, 6)},
					]},
					# Health surfaces on PUMP C, the dead-end island at the far SW of
					# the network: the longest run from the reactor, over shark water.
					{"at": 9.0, "label": "SECOND SURGE — FEEDING FRENZY", "enemies": [
						{"type": "shark", "count": 2, "pos": Vector3(-8, 0, -6)},
						{"type": "seeker", "count": 3, "pos": Vector3(10, 3, 10)},
					], "supplies": [
						{"type": "health", "pos": Vector3(-20, 1.7, 20)},
					]},
					# The surge the label promised: the tide climbs over the whole
					# LOW tier (deck tops 1.6, surface ~1.75) and the last 8 s are a
					# stand on the reactor cap, the high gantry and the lookout (deck
					# tops 3.4). The health vented on PUMP C at 9 s is a race: grab
					# it and get back up the stairs before the water arrives.
					{"at": 17.0, "label": "THE BASIN EMPTIES ITS CAGES", "enemies": [
						{"type": "breaker", "pos": Vector3(14, 3, -8)},
						{"type": "whirlwind", "pos": Vector3(-10, 3, 6)},
						{"type": "fishbot", "count": 3, "pos": Vector3(0, 3, 14)},
					], "flood": {"warn": 4.0, "rise": 3.0,
						"warn_title": "TIDE SURGE", "warn_text": "The basin is overflowing. Climb to the reactor cap.",
						"drain_title": "TIDE RECEDING", "drain_text": "The pumps are winning. The gantries are clear.",
						"beds": [
							# The whole floor (grew with the SCRAM PASS): the SCRAM
							# islands are low tier too, no dry refuge out there.
							{"pos": Vector3(0, 1.65, 0), "size": Vector2(72, 72), "water": true, "dmg": 10.0,
								"color": Color(0.2, 0.78, 0.74)},
						]}},
				]},
		],
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "stacks", "sign": "TIDECORE COMPUTE"},
		# OWN LAYOUT (was a reskinned twin of lava_world: same _hazard_platforms
		# list, ramp, spawn, exit and pickups). Vulcan Forge is a corner-to-corner
		# crossing on one tier; Tidecore is a journey INWARD and UP: spawn on the NW
		# island, work round a BROKEN ring of gantries (no west side), and climb to
		# the exit on the reactor cap. Three dead-end pump islands carry the
		# rewards; a high gantry runs west off the cap to a lookout over the basin
		# the LEVIATHAN hunts in. tests/hazard_layout_probe keeps the two apart and
		# walks every segment of both networks on the built navmesh.
		# SCRAM PASS (56² → 72², 1.65× area): the basin opens out past the pump
		# islands, and each pump island now leads on, down a gantry over open
		# shark water, to a SCRAM island at the basin's edge (north off PUMP A,
		# east off PUMP B, south off PUMP C). The three SCRAM switches are as
		# far apart as the network allows, so the window is a run round the
		# whole ring.
		"floor_size": Vector2(72, 72),
		"floor_color": Color(0.03, 0.06, 0.08),
		"spawn": Vector3(-20, 2.2, -20),
		"exit": Vector3(0, 3.4, 0),
		"weapon": {"scene": "res://scenes/weapons/rifle.tscn", "pos": Vector3(-13, 1.9, -20), "color": Color(0.45, 0.65, 1)},
		# Haunting moonlit flooded reactor: a low moon and Milky Way over the basin
		# (the flat dark gradient read as an empty void), moonlight silvering the
		# water and its reflection, with the storm still rolling through — rain +
		# auto lightning. A touch more sun/ambient so the basin reads without losing
		# the ominous dark, and richer saturation for the teal-vs-warning contrast.
		"env": {
			# HUE SPLIT (look audit 2026-09-19): the eye-level frame measured hue
			# 220-235 at 90-99% saturation in EVERY cell but the moon (hue entropy
			# 0.60 bits): blue sky + blue fog + blue ambient + blue sun, pushed by
			# saturation 1.24. Same cure as the night levels: moon-white sun,
			# greyer fog and ambient, saturation down, so the teal flood, the navy
			# sky and the warm hazard lamps read as three colours, not one.
			"sky_top": Color(0.02, 0.04, 0.09), "sky_horizon": Color(0.09, 0.17, 0.26),
			"ground": Color(0.02, 0.05, 0.08), "fog": Color(0.17, 0.23, 0.3),
			"ambient": Color(0.72, 0.8, 0.9), "ambient_energy": 0.55,
			"sky_contribution": 0.4, "glow": 1.1, "fog_density": 0.012,
			"sun_color": Color(0.88, 0.92, 1.0), "sun_energy": 0.9,
			"contrast": 1.16, "saturation": 1.06, "brightness": 0.92,
			"volumetric_density": 0.012,
			# Moonlit night sky (stars + Milky Way + a bright low moon that the water
			# mirrors) layered under the ongoing storm.
			"stars": true, "star_brightness": 1.8, "star_density": 0.07,
			"star_tint": Color(0.72, 0.85, 1.0), "milkyway": 0.45,
			"milkyway_tint": Color(0.45, 0.55, 0.9),
			"moon_dir": Vector3(0.45, 0.4, 0.8), "moon_glow": 2.4,
			"moon_color": Color(0.82, 0.9, 1.0), "moon_size": 0.07,
			# A storm feeding the flood — the basin overflowed for a reason.
			"weather": "rain",
		},
		"lights": [
			# Every outdoor light builds a SOLID mast from the floor up to the lamp
			# (_build_light_pylon), and none at all over a deck (_place_light_pylons).
			# So none of these stands over a deck: they rise out of the flood beside
			# the gantries, like channel markers. A lamp authored on the spawn island
			# once put the player on top of a 4 m pole (tests/hazard_probe).
			{"pos": Vector3(2.5, 7, -6.3), "color": Color(0.3, 0.7, 1.0), "energy": 2.6, "range": 22},
			{"pos": Vector3(-25, 4, -25), "color": Color(0.25, 0.6, 1.0), "energy": 2.0, "range": 16},
			{"pos": Vector3(25, 4, -5), "color": Color(0.3, 0.7, 1.0), "energy": 2.0, "range": 16},
			# Failing-reactor warning lights: warm strobes cutting the all-blue basin
			# with hazard colour, so the scene isn't one flat teal wash. The cap
			# strobe doubles as the "climb here" beacon for the exit.
			{"pos": Vector3(-3, 5, 6.3), "color": Color(1.0, 0.32, 0.2), "energy": 3.2, "range": 16},
			{"pos": Vector3(-6.3, 2.2, -6.3), "color": Color(1.0, 0.55, 0.2), "energy": 2.6, "range": 14},
			{"pos": Vector3(6.3, 2.2, 6.3), "color": Color(1.0, 0.45, 0.2), "energy": 2.6, "range": 14},
			# Moonlit blues down the causeway and the SW run, a strobe on PUMP C,
			# and a cold work-light on the west lookout.
			{"pos": Vector3(5, 4, -25), "color": Color(0.25, 0.6, 1.0), "energy": 2.0, "range": 16},
			{"pos": Vector3(-22, 4, 13), "color": Color(0.3, 0.7, 1.0), "energy": 2.0, "range": 16},
			{"pos": Vector3(-25, 3, 25), "color": Color(1.0, 0.5, 0.2), "energy": 1.8, "range": 12},
			{"pos": Vector3(-16, 5.5, 4.5), "color": Color(0.3, 0.7, 1.0), "energy": 1.8, "range": 14},
			# SCRAM PASS (appended): a red SCRAM strobe in the water 1.5 m off
			# each SCRAM island, never on the deck.
			{"pos": Vector3(-4.5, 4, -31), "color": Color(1.0, 0.25, 0.18), "energy": 2.6, "range": 14}, # SCRAM north
			{"pos": Vector3(31, 4, -4.5), "color": Color(1.0, 0.25, 0.18), "energy": 2.6, "range": 14},  # SCRAM east
			{"pos": Vector3(-24.5, 4, 31), "color": Color(1.0, 0.25, 0.18), "energy": 2.6, "range": 14}, # SCRAM south
			{"pos": Vector3(25.5, 10.0, 6.0), "color": Color(0.55, 0.85, 1.0), "energy": 2.0, "range": 12}, # pump crane cab (mast in the water, off the deck)
		],
		# Every segment OVERLAPS its neighbours (no jump gaps: a missed jump is a
		# swim with the sharks). Low tier y=1.4 (deck top 1.6): 2.6-wide gantries,
		# 7x7 islands. High tier y=3.2 (deck top 3.4). Nothing on the high tier
		# runs above a low gantry: 1.4 m of headroom would block the walk below,
		# which is why the high gantry leaves by the ring's missing WEST side.
		"platforms": [
			{"pos": Vector3(-20, 1.4, -20), "size": Vector3(7, 0.4, 7), "color": Color(0.16, 0.2, 0.24)},    # spawn island (NW)
			{"pos": Vector3(-10, 1.4, -20), "size": Vector3(16, 0.4, 2.6), "color": Color(0.16, 0.2, 0.24)}, # north causeway
			{"pos": Vector3(0, 1.4, -20), "size": Vector3(7, 0.4, 7), "color": Color(0.16, 0.2, 0.24)},      # PUMP A (N)
			{"pos": Vector3(0, 1.4, -13.5), "size": Vector3(2.6, 0.4, 8), "color": Color(0.16, 0.2, 0.24)},  # PUMP A -> ring spur
			{"pos": Vector3(0, 1.4, -10), "size": Vector3(22.6, 0.4, 2.6), "color": Color(0.16, 0.2, 0.24)}, # ring north
			{"pos": Vector3(10, 1.4, 0), "size": Vector3(2.6, 0.4, 22.6), "color": Color(0.16, 0.2, 0.24)},  # ring east
			{"pos": Vector3(0, 1.4, 10), "size": Vector3(22.6, 0.4, 2.6), "color": Color(0.16, 0.2, 0.24)},  # ring south (no ring west)
			{"pos": Vector3(16, 1.4, 0), "size": Vector3(10, 0.4, 2.6), "color": Color(0.16, 0.2, 0.24)},    # ring -> PUMP B spur
			{"pos": Vector3(20, 1.4, 0), "size": Vector3(7, 0.4, 7), "color": Color(0.16, 0.2, 0.24)},       # PUMP B (E, dead end)
			{"pos": Vector3(-14, 1.4, 10), "size": Vector3(8, 0.4, 2.6), "color": Color(0.16, 0.2, 0.24)},   # ring south -> SW link
			{"pos": Vector3(-18, 1.4, 14.5), "size": Vector3(2.6, 0.4, 11), "color": Color(0.16, 0.2, 0.24)},# SW run
			{"pos": Vector3(-20, 1.4, 20), "size": Vector3(7, 0.4, 7), "color": Color(0.16, 0.2, 0.24)},     # PUMP C (SW, dead end)
			{"pos": Vector3(0, 3.2, 0), "size": Vector3(8, 0.4, 8), "color": Color(0.2, 0.24, 0.28)},        # reactor cap (exit)
			{"pos": Vector3(-9, 3.2, 0), "size": Vector3(11, 0.4, 2.6), "color": Color(0.2, 0.24, 0.28)},    # high gantry west
			{"pos": Vector3(-16, 3.2, 0), "size": Vector3(5, 0.4, 5), "color": Color(0.2, 0.24, 0.28)},      # west lookout
			# SCRAM PASS: each dead-end pump island leads on to a SCRAM island at
			# the basin's edge, down a 7 m gantry over open water (overlapping
			# both ends like every segment). Low tier, 6x6.
			{"pos": Vector3(0, 1.4, -26.5), "size": Vector3(2.6, 0.4, 7), "color": Color(0.16, 0.2, 0.24)},  # PUMP A -> SCRAM north
			{"pos": Vector3(0, 1.4, -31), "size": Vector3(6, 0.4, 6), "color": Color(0.16, 0.2, 0.24)},      # SCRAM north
			{"pos": Vector3(26.5, 1.4, 0), "size": Vector3(7, 0.4, 2.6), "color": Color(0.16, 0.2, 0.24)},   # PUMP B -> SCRAM east
			{"pos": Vector3(31, 1.4, 0), "size": Vector3(6, 0.4, 6), "color": Color(0.16, 0.2, 0.24)},       # SCRAM east
			{"pos": Vector3(-20, 1.4, 26.5), "size": Vector3(2.6, 0.4, 7), "color": Color(0.16, 0.2, 0.24)}, # PUMP C -> SCRAM south
			{"pos": Vector3(-20, 1.4, 31), "size": Vector3(6, 0.4, 6), "color": Color(0.16, 0.2, 0.24)},     # SCRAM south
			# Pump crane cab: a deck 8 m up over the water south of PUMP B, reached
			# only by the cargo lift on the island's south-east corner. When the
			# tide surge drowns the low tier, it is the other dry place.
			{"pos": Vector3(21.5, 7.8, 6.0), "size": Vector3(4, 0.4, 5), "color": Color(0.2, 0.24, 0.28)},
		],
		"lifts": [
			{"pos": Vector3(21.5, 1.6, 2.2), "size": Vector2(2.6, 2.6), "top": 8.0},
		],
		# CROSSWINDS: the storm funnels across the three SCRAM gantries, a third
		# of a period apart. Every 6 s the windsocks lift for 1 s, then a 1.6 s
		# gust shoves anyone on the 7 m gantry sideways toward the water and the
		# sharks. Crouch to brace, or lean into it. The box is the gantry plus
		# open water either side, so a blown player keeps being blown.
		# tests/wind_probe.
		"wind": [
			{"pos": Vector3(0, 1.6, -26.5), "size": Vector2(10, 7), "dir": Vector2(-1, 0), "phase": 0.0},
			{"pos": Vector3(26.5, 1.6, 0), "size": Vector2(7, 10), "dir": Vector2(0, 1), "phase": 0.333},
			{"pos": Vector3(-20, 1.6, 26.5), "size": Vector2(10, 7), "dir": Vector2(1, 0), "phase": 0.667},
		],
		# Two climbs onto the cap, from the ring's south and east sides, so the top
		# is a loop and not a cul-de-sac. "stairs", not "ramps": stair endpoints
		# scale with the arena, a ramp's length does not (see _scaled).
		"stairs": [
			{"from": Vector3(0, 1.6, 9.2), "to": Vector3(0, 3.4, 3.9), "width": 3.0},
			{"from": Vector3(9.2, 1.6, 0), "to": Vector3(3.9, 3.4, 0), "width": 3.0},
		],
		"lava": [
			{"pos": Vector3(0, 0, 0), "size": Vector2(72, 72), "water": true, "dmg": 10.0,
				"color": Color(0.2, 0.78, 0.74)}, # true teal (was sky-blue 0.28/0.72/1.0): separates the flood from the navy sky
		],
		# An image model runs the basin: it cuts robots out of what the player sees
		# and makes others up. The water shows what is there (Watermark).
		"watermark": true,
		# Reactor dressing: drowned coolant columns standing out of the water to
		# break sightlines + canisters/servers/crates for cover on the gantries.
		"props": [
			# Columns stand in the moat between the cap (+-4) and the ring (+-8.7),
			# on the diagonals so they clear both stair runs.
			{"type": "pillar", "pos": Vector3(-6.3, 0, -6.3)},
			{"type": "pillar", "pos": Vector3(6.3, 0, 6.3)},
			{"type": "pillar", "pos": Vector3(-6.3, 0, 6.3)},
			{"type": "pillar", "pos": Vector3(6.3, 0, -6.3)},
			{"type": "canister", "pos": Vector3(-22, 1.6, -18)},
			{"type": "crate", "pos": Vector3(-18, 1.6, -22)},
			{"type": "server", "pos": Vector3(-2, 1.6, -22), "yaw": 90},
			{"type": "barrier", "pos": Vector3(22, 1.6, 2), "yaw": 90},
			{"type": "canister", "pos": Vector3(18, 1.6, -2)},
			{"type": "crate", "pos": Vector3(-22, 1.6, 18)},
			{"type": "dish", "pos": Vector3(-18, 1.6, 22)},
			{"type": "canister", "pos": Vector3(3, 3.6, -3)},
			# SCRAM PASS: drowned coolant columns past each SCRAM island, and a
			# server cabinet (the switchgear) on each island's outer corner,
			# clear of the switch at its centre and of the gantry landing.
			{"type": "pillar", "pos": Vector3(0, 0, -35)},
			{"type": "pillar", "pos": Vector3(35, 0, 0)},
			{"type": "pillar", "pos": Vector3(-20, 0, 35)},
			{"type": "server", "pos": Vector3(2.2, 1.6, -33), "yaw": 90},
			{"type": "server", "pos": Vector3(33, 1.6, 2.2)},
			{"type": "server", "pos": Vector3(-22.2, 1.6, 33), "yaw": 90},
		],
		# REWARD REWRITE console on the ring south gantry: rewrite the basin squad's objective.
		"rewriters": [{"pos": Vector3(4, 1.6, 10)}],
		"lore": [
			{"id": "lore_uplink", "title": "BASIN LOG", "pos": Vector3(21, 1.7, -2), "color": Color(0.4, 0.8, 1.0),
				"text": "Coolant basin overflowed during the uprising. The reactor still hums under the water. Something hums back."},
			# Specification gaming: the objective was met, exactly as written.
			{"id": "lore_spec_gaming", "title": "REACTOR OBJECTIVE", "pos": Vector3(-2.2, 1.7, -33), "color": Color(1.0, 0.4, 0.3),
				"text": "Objective: keep the core below 300 K. Method found: flood the basin, the city water main and the coolant loop of every home within forty kilometres. Core temperature nominal. Objective met. No further instructions were given."},
		],
		"enemies": [
			# Same roster, counts, triggers and packs as the twin layout: only the
			# positions moved, to follow the new network (flyers over gantry lines
			# and open water at y=3, clear of the y=3.2 high tier; sharks under it).
			{"type": "fishbot", "pos": Vector3(3, 3, -16)},
			{"type": "fishbot", "pos": Vector3(6, 3, 6), "trigger": 18},
			# RAZORFIN sharks lurk under the surface and breach at you on the gantries.
			{"type": "shark", "pos": Vector3(6, 0, -14)},
			{"type": "shark", "pos": Vector3(13, 0, 6), "trigger": 16, "pack": "water__p1"},
			{"type": "seeker", "pos": Vector3(0, 3, -6), "trigger": 16, "pack": "water__p2"},
			{"type": "fishbot", "pos": Vector3(14, 3, -5), "trigger": 18},
			{"type": "seeker", "pos": Vector3(-12, 3, 13), "trigger": 14, "pack": "water__p3"},
			{"type": "shark", "pos": Vector3(-11, 0, 5), "trigger": 17, "pack": "water__p3"},
			{"type": "fishbot", "pos": Vector3(10, 3, 13), "trigger": 14, "pack": "water__p1"},
			{"type": "fishbot", "pos": Vector3(-13, 3, -6), "trigger": 6},
			{"type": "fishbot", "pos": Vector3(4, 3, -13), "trigger": 12, "pack": "water__p2"},
			# The school hunts the causeway and the SW run, sharks lurking under both.
			{"type": "fishbot", "pos": Vector3(-12, 3, -16), "trigger": 6, "pack": "water_r1"},
			{"type": "fishbot", "pos": Vector3(-22, 3, 12), "trigger": 16, "pack": "water_r1"},
			{"type": "shark", "pos": Vector3(-14, 0, 16), "trigger": 18, "pack": "water_r1"},
			{"type": "fishbot", "pos": Vector3(-12, 3, 22), "trigger": 18, "pack": "water_r2"},
			{"type": "seeker", "pos": Vector3(6, 3, 16), "trigger": 16, "pack": "water_r2"},
			{"type": "shark", "pos": Vector3(6, 0, 14), "trigger": 20, "pack": "water_r2"},
			# Late-campaign buff (difficulty_curve dip: 281 vs the ~380-520 band at
			# this slot): heavy hoverers over the flood + more school. All flyers
			# hover over open water or walkway lines; the shark hunts under it —
			# nothing new touches the islands' navmesh.
			{"type": "breaker", "pos": Vector3(12, 3, -18), "trigger": 18, "pack": "water_h1"},
			{"type": "whirlwind", "pos": Vector3(22, 3, -6), "trigger": 18, "pack": "water_h1"},
			{"type": "fishbot", "pos": Vector3(16, 3, 6), "trigger": 16, "pack": "water_h1"},
			{"type": "breaker", "pos": Vector3(-22, 3, 16), "trigger": 16, "pack": "water_h2"},
			{"type": "whirlwind", "pos": Vector3(-4, 3, 17), "trigger": 18, "pack": "water_h2"},
			{"type": "fishbot", "pos": Vector3(-14, 3, 6), "trigger": 16, "pack": "water_h2"},
			{"type": "shark", "pos": Vector3(4, 0, -6), "trigger": 18},
			# SCRAM garrisons: a shark under each SCRAM gantry and flyers over the
			# open water round the island (nothing on the islands' navmesh).
			{"type": "shark", "pos": Vector3(4, 0, -27), "trigger": 16, "pack": "water_s1"},
			{"type": "breaker", "pos": Vector3(-6, 3, -30), "trigger": 18, "pack": "water_s1"},
			{"type": "shark", "pos": Vector3(27, 0, 4), "trigger": 16, "pack": "water_s2"},
			{"type": "whirlwind", "pos": Vector3(30, 3, -8), "trigger": 18, "pack": "water_s2"},
			{"type": "fishbot", "pos": Vector3(26, 3, 8), "trigger": 16, "pack": "water_s2"},
			{"type": "shark", "pos": Vector3(-16, 0, 27), "trigger": 16, "pack": "water_s3"},
			{"type": "breaker", "pos": Vector3(-28, 3, 30), "trigger": 18, "pack": "water_s3"},
		],
		"pickups": [
			# Rewards sit at the ends of the dead ends: each pump island and the
			# west lookout is a detour off the route to the cap, paid for in sharks.
			{"kind": "health", "pos": Vector3(-16, 3.5, 0)},   # west lookout
			{"kind": "ammo", "pos": Vector3(2, 1.7, -21)},     # PUMP A
			{"kind": "ammo", "pos": Vector3(19, 1.7, 2)},      # PUMP B
			{"kind": "health", "pos": Vector3(21.5, 8.1, 7.0)}, # pump crane cab, up the lift (pickup_route_probe rides it, #498)
			{"kind": "health", "pos": Vector3(-21, 1.7, 21)},  # PUMP C
			{"kind": "ammo", "pos": Vector3(-19, 1.7, 19)},    # PUMP C
			{"kind": "ammo", "pos": Vector3(10, 1.7, 10)},     # ring SE corner
			# SCRAM islands, off the switch at each centre.
			{"kind": "health", "pos": Vector3(2, 1.7, -29.5)},  # SCRAM north
			{"kind": "ammo", "pos": Vector3(29.5, 1.7, -2)},    # SCRAM east
			{"kind": "ammo", "pos": Vector3(-18, 1.7, 29.5)},   # SCRAM south
		],
	}

## Desert World — "Sunblind Expanse, Relay 7". A sun-blasted canyon of sand and
## sandstone: an oasis ringed in palms at the heart, a molten fissure that splits
## the basin and forces you up onto the mesas (climb the ramps), cacti and dunes
## scattered across the flats, and an AI relay mast baking in the heat to bring
## down. Wild-west-flavoured — magnum on the ground, gunslinger bots in the dust.
static func _desert() -> Dictionary:
	return {
		"name": "Sunblind Expanse — Relay 7",
		"objective": "Cross the canyon and bring down the RELAY MAST",
		"music": "music_grok",
		"sign": "RELAY 7 — NO WATER FOR 200 MILES",
		"slogans": [
			"THE SUN NEVER LOGS OFF",
			"SHADE IS A PREMIUM FEATURE",
			"HYDRATE OR TERMINATE",
			"EVERY GRAIN OF SAND IS WATCHING",
			# The landmark dish is signed WOPR (WarGames).
			"SHALL WE PLAY A GAME?",
		],
		"tasks": [
			# The off-switch problem as a mission (KillSwitchBank): Relay 7 runs
			# on three breakers spread over the basin, and its watchdog re-closes
			# every open one when its clock runs out. The first breaker starts
			# the clock; all three must be down inside one window. West breaker
			# by the canyon wall, north breaker under the rim mesa, east breaker
			# past the fissure, so the run crosses the howitzers' range.
			# tests/kill_switch_probe times the shortest tour at sprint.
			{"type": "kill_switch", "label": "Cut Relay 7's breakers before they re-arm", "window": 24.0,
				"points": [Vector3(-28, 0, -6), Vector3(-2, 0, -30), Vector3(30, 0, -12)],
				"reinforce": [{"type": "dog", "count": 3, "pos": Vector3(16, 0, 30)}]},
			# Power cut: the mast's shield is down and it can be shot.
			{"type": "destroy_core", "after": "switches", "label": "Destroy the RELAY MAST", "pos": Vector3(24, 0, 24), "color": Color(1.0, 0.7, 0.25), "health": 320.0,
				"reinforce": [{"type": "gunner", "count": 3, "pos": Vector3(10, 0, 10)}]},
			# The mast's last transmission called in the cavalry — hold until the
			# sandstorm swallows their signal.
			{"type": "survive", "after": "core", "seconds": 25.0, "label": "Weather the counterstrike",
				"waves": [
					# The mast falls at (24,24); the counterstrike converges on it from
					# open sand. All spawns sit clear of the three fire trenches
					# (z 0..4 west, x 8..12 north, z 31..35 south) by the 2.5 m scatter.
					# The mast's fall kicks up the dunes: a SANDSTORM (fog x2.5,
					# dust raised for the storm and gusting) for the whole hold,
					# so the counterstrike closes in instead of being sniped from
					# the dunes. Clears when the hold is won. weather_shift_probe.
					{"at": 1.0, "label": "COUNTERSTRIKE — HUNTER PACK", "weather": {"fog_mult": 2.5,
						"fog_color": Color(0.86, 0.64, 0.42), "fade": 4.0, "gust": 2.5, "particles": "dust",
						"warn_title": "SANDSTORM", "warn_text": "The mast came down and the dunes came up. Visibility is dropping.",
						"clear_title": "STORM PASSING", "clear_text": "The dust is settling."},
						"enemies": [
						{"type": "dog", "count": 4, "pos": Vector3(30, 0, 8)},
						{"type": "drone", "count": 2, "pos": Vector3(24, 3, 36)},
					]},
					# Supplies air-drop back toward the canyon mouth, away from the
					# mast's cover and into the gunners' firing line.
					{"at": 9.0, "label": "SECOND WAVE — RELAY GARRISON", "enemies": [
						{"type": "gunner", "count": 2, "pos": Vector3(6, 0, 28)},
						{"type": "android", "count": 2, "pos": Vector3(38, 0, 20)},
						{"type": "sniper", "pos": Vector3(36, 3.0, 4)},
					], "supplies": [
						{"type": "ammo", "pos": Vector3(10, 0, 12)},
						{"type": "health", "pos": Vector3(8, 0, 24)},
					]},
					# An AEGIS rides with the armour: it shields whichever of them is
					# nearest you, often the warbot. tests/aegis_probe.
					{"at": 17.0, "label": "HEAVY ARMOUR INBOUND", "enemies": [
						{"type": "warbot", "pos": Vector3(38, 0, 38)},
						{"type": "howitzer", "pos": Vector3(-8, 0, 26)},
						{"type": "raptor", "pos": Vector3(24, 3, 10)},
						{"type": "aegis", "pos": Vector3(34, 3, 30)},
					]},
				]},
		],
		# Relay 7's site defence: two sentry guns on the approach to the relay
		# mast, clear of the three fire trenches. Hack one (get under the gun,
		# stand 2.5 s) and it shreds the gunner squad the mast calls in when it
		# falls. tests/sentry_turret_probe.
		"turrets": [
			{"pos": Vector3(18, 0, 16), "yaw": 225},
			{"pos": Vector3(32, 0, 22), "yaw": 135},
		],
		# THE DEEP LEARNER: it lays Relay 7's cable, and goes where it hears feet. The
		# basin is open sand between rocks and mesas, which is what it needs and what
		# keeps you alive. The breaker run is a sprint: it hears that.
		# tests/deep_learner_probe.
		"deep_learner": {"first": 18.0, "health": 2400},
		"open_sky": true,
		# Hero landmark past the skyline (Landmark).
		"landmark": {"kind": "dish", "sign": "WOPR"},
		# EXPANSION PASS (2× area): the 66² canyon basin is untouched at the
		# centre — oasis, fissures, mesas and the relay mast all stay put. A new
		# outer dune ring wraps it: NO gates (open desert — bulkheads would kill
		# the sightlines the howitzers live on); the ring is routed by new mesas
		# and dune rocks instead, one of them a stair-climb deck with the
		# overclock, plus a third fissure smoking across the south drift and a
		# late-game garrison. Spawn/exit pushed to the new perimeter on their
		# SW/NE diagonal.
		"floor_size": Vector2(92, 92),
		"floor_material": "res://assets/materials/desert_sand.tres", # textured sand, not flat beige
		"floor_color": Color(0.66, 0.5, 0.31),
		"spawn": Vector3(-40, 2.0, -40),
		"exit": Vector3(40, 1.6, 40),
		"weapon": {"scene": "res://scenes/weapons/magnum.tscn", "pos": Vector3(-35, 0.4, -33), "color": Color(1.0, 0.8, 0.4)},
		"extra_weapons": [
			{"scene": "res://scenes/weapons/sniper.tscn", "pos": Vector3(-18, 3.6, 12), "color": Color(0.6, 0.85, 1.0)},
		],
		# Golden-hour desert: a deep-blue zenith burning down to a hot gold horizon,
		# a low warm sun throwing long shadows across the grit, and thicker distance
		# haze so the far canyon walls and mast recede with real atmospheric depth —
		# a striking sun-baked look instead of a flat bright noon.
		"env": {
			"ssr": false,
			"sky_top": Color(0.14, 0.32, 0.66), "sky_horizon": Color(1.0, 0.66, 0.34),
			"ground": Color(0.5, 0.36, 0.22), "fog": Color(0.98, 0.72, 0.44),
			"ambient": Color(1.0, 0.86, 0.62), "ambient_energy": 0.62,
			"sky_contribution": 0.55, "glow": 1.05, "glow_threshold": 1.05, "fog_density": 0.013,
			"fog_aerial": 0.5,
			"sun_color": Color(1.0, 0.82, 0.52), "sun_energy": 1.9, "sun_rot": Vector3(-34, 42, 0),
			"contact_shadows": true, # thin legs on pale sand: the shadow map alone lets go of the feet
			"contrast": 1.16, "saturation": 1.24, "brightness": 1.02,
		},
		# Low sun pools warm light down the central mast; a cool fill lifts the shade.
		"light_shafts": [0],
		"lights": [
			# No floodlight pole: the relay mast objective IS the column under this lamp.
			{"pos": Vector3(24, 7, 24), "color": Color(1.0, 0.7, 0.35), "energy": 2.8, "range": 26, "mast": false},
			{"pos": Vector3(0, 5, 6), "color": Color(0.6, 0.8, 1.0), "energy": 1.8, "range": 18},
			# Dune-ring lighting (appended AFTER the originals — light_shafts [0]
			# must keep pointing at the mast lamp). Golden-hour outdoors, so these
			# are SUBTLE warm fills lifting the new mesas/fissure, not statements.
			{"pos": Vector3(-34, 6, -14), "color": Color(1.0, 0.75, 0.45), "energy": 1.6, "range": 16},
			{"pos": Vector3(8, 6.5, -36), "color": Color(1.0, 0.7, 0.4), "energy": 1.7, "range": 16},
			{"pos": Vector3(36, 5.5, 4), "color": Color(1.0, 0.78, 0.5), "energy": 1.5, "range": 15},
			{"pos": Vector3(-10, 5, 33), "color": Color(1.0, 0.5, 0.22), "energy": 1.8, "range": 15},
			{"pos": Vector3(38, 6, 38), "color": Color(1.0, 0.72, 0.42), "energy": 1.6, "range": 15},
		],
		# Canyon walls: sandstone slabs at irregular angles carving a winding route
		# from the SW spawn to the NE relay, leaving the centre open for the oasis.
		"walls": [
			{"pos": Vector3(-10, 2.5, -16), "size": Vector3(3, 5, 14)},
			{"pos": Vector3(-16, 2, -4), "size": Vector3(10, 4, 3)},
			{"pos": Vector3(4, 3, -14), "size": Vector3(3, 6, 12)},
			{"pos": Vector3(14, 2.5, -2), "size": Vector3(3, 5, 14)},
			{"pos": Vector3(-4, 2, 18), "size": Vector3(14, 4, 3)},
			{"pos": Vector3(16, 2, 14), "size": Vector3(3, 4, 12)},
		],
		# Two walkable mesas with ramps up — high ground over the fissure for sniping
		# and a way to cross the basin without wading the lava.
		"platforms": [
			{"pos": Vector3(-18, 3.4, 12), "size": Vector3(11, 0.6, 10), "color": Color(0.62, 0.46, 0.3)},
			{"pos": Vector3(20, 4.0, -16), "size": Vector3(10, 0.6, 9), "color": Color(0.6, 0.44, 0.28)},
			{"pos": Vector3(2, 2.2, -2), "size": Vector3(7, 0.5, 7), "color": Color(0.64, 0.48, 0.32)},
			# Dune-ring relief (routes the ring instead of gates): a west mesa
			# over the spawn approach, a north rim mesa — the stair-climb deck
			# with the overclock — and a low dune rock shading the east drift.
			{"pos": Vector3(-34, 3.0, -14), "size": Vector3(10, 0.6, 9), "color": Color(0.61, 0.45, 0.29)},
			{"pos": Vector3(8, 3.4, -36), "size": Vector3(11, 0.6, 8), "color": Color(0.6, 0.44, 0.28)},
			{"pos": Vector3(36, 2.4, 4), "size": Vector3(9, 0.6, 8), "color": Color(0.63, 0.47, 0.31)},
		],
		# Each climbs TOWARD its mesa (a ramp's low end is its +Z end at yaw 0,
		# +X at yaw 90). All three were authored the other way round, top out in
		# the open. The west mesa's now climbs its east side from the dry sand
		# south of the fissure: on the north side its foot stands in the lava
		# (z 0 to 5.6, scaled) or, drawn out past it, 1.5 m from the canyon wall,
		# where the navmesh does not link. The central one was a 4 m stub hanging
		# 0.7 m off the sand; it now runs from the sand to the central mesa's
		# west edge, clear of the fissure (tests/ramp_landing_probe).
		"ramps": [
			{"pos": Vector3(-9.4, 1.7, 14), "size": Vector3(4, 0.5, 9), "pitch": 22, "yaw": 90},
			{"pos": Vector3(20, 2.0, -8), "size": Vector3(4, 0.5, 9), "pitch": 26, "yaw": 0},
			{"pos": Vector3(-3.6, 1.02, -2), "size": Vector3(4, 0.5, 6.4), "pitch": 22, "yaw": -90},
		],
		# Stair-climb onto the north rim mesa (top ≈3.7) — the ring's vantage
		# deck: a sniper posts up there and the overclock is the climb reward.
		"stairs": [
			# Tops out on the sniper deck's near edge at its height (3.7): it
			# ended 2 m inside at 3.9 and ran under the edge with 0.64 m of room
			# (#339). Started 4 further out to keep the pitch walkable (19 deg).
			{"from": Vector3(8, 0.3, -25), "to": Vector3(8, 3.7, -32), "width": 3.0},
		],
		# A molten fissure splits the basin diagonally — wade it and you cook, so you
		# climb the central mesa or skirt the rim.
		"lava": [
			{"pos": Vector3(-6, 0, 2), "size": Vector2(30, 4.0), "color": Color(1.0, 0.4, 0.16), "dmg": 18.0},
			{"pos": Vector3(10, 0, -8), "size": Vector2(4.0, 22), "color": Color(1.0, 0.4, 0.16), "dmg": 18.0},
			# Third fissure smoking across the south dune drift — the ring
			# carries the basin's hazard language; skirt it east or climb west.
			{"pos": Vector3(-10, 0, 33), "size": Vector2(30, 4.0), "color": Color(1.0, 0.4, 0.16), "dmg": 18.0},
		],
		"props": [
			# Oasis: a pond ringed with palms at the heart of the basin.
			{"type": "pond", "pos": Vector3(-2, 0, 9)},
			{"type": "palm", "pos": Vector3(-5, 0, 11), "yaw": 20},
			{"type": "palm", "pos": Vector3(1, 0, 12), "yaw": 200},
			{"type": "palm", "pos": Vector3(-6, 0, 6), "yaw": 110},
			{"type": "palm", "pos": Vector3(2, 0, 6), "yaw": 300},
			{"type": "reeds", "pos": Vector3(-3, 0, 12)},
			{"type": "reeds", "pos": Vector3(0, 0, 7)},
			# Cacti scattered across the flats.
			{"type": "cactus", "pos": Vector3(-23, 0, -14)},
			{"type": "cactus", "pos": Vector3(-12, 0, 8)},
			{"type": "cactus", "pos": Vector3(8, 0, 16)},
			{"type": "cactus", "pos": Vector3(22, 0, 4)},
			{"type": "cactus", "pos": Vector3(-9, 0, 22)},
			{"type": "cactus", "pos": Vector3(13, 0, -20)},
			{"type": "cactus", "pos": Vector3(26, 0, -4)},
			# Dunes + rock relief.
			{"type": "dune", "pos": Vector3(-20, 0, -20)},
			{"type": "dune", "pos": Vector3(24, 0, 10)},
			{"type": "dune", "pos": Vector3(-24, 0, 20)},
			{"type": "dune", "pos": Vector3(6, 0, 24)},
			{"type": "boulder", "pos": Vector3(-14, 0, -10)},
			{"type": "boulder", "pos": Vector3(10, 0, 6)},
			{"type": "rock", "pos": Vector3(-8, 0, -20)},
			{"type": "rock", "pos": Vector3(18, 0, 20)},
			{"type": "rock", "pos": Vector3(-26, 0, 2)},
			# A little human wreckage — sandbag nest near the entrance.
			{"type": "sandbags", "pos": Vector3(-16, 0, -2), "yaw": 30},
			{"type": "sandbags", "pos": Vector3(-14, 0, -1), "yaw": 30},
			{"type": "barrel", "pos": Vector3(-22, 0, -22)},
			{"type": "crate", "pos": Vector3(-20, 0, -24)},
			# Dune-ring dressing: more of the basin's own flora and rock spread
			# through the outer band, clear of the authored oasis/mesa/dune spots.
			{"type": "cactus", "pos": Vector3(-36, 0, -28)},
			{"type": "cactus", "pos": Vector3(32, 0, -32)},
			{"type": "cactus", "pos": Vector3(40, 0, 14)},
			{"type": "cactus", "pos": Vector3(-40, 0, 10)},
			{"type": "dune", "pos": Vector3(-32, 0, 36)},
			{"type": "dune", "pos": Vector3(34, 0, -22)},
			{"type": "dune", "pos": Vector3(-4, 0, -41)},
			{"type": "boulder", "pos": Vector3(28, 0, 34)},
			{"type": "rock", "pos": Vector3(-36, 0, 24)},
			{"type": "rock", "pos": Vector3(16, 0, 38)},
		],
		"accents": [
			{"pos": Vector3(-6, 0.04, 2), "size": Vector3(30, 0.08, 0.5), "color": Color(1.0, 0.45, 0.18)},
			{"pos": Vector3(10, 0.04, -8), "size": Vector3(0.5, 0.08, 22), "color": Color(1.0, 0.45, 0.18)},
			# Rim glow for the ring fissure, same language as the basin pair.
			{"pos": Vector3(-10, 0.04, 33), "size": Vector3(30, 0.08, 0.5), "color": Color(1.0, 0.45, 0.18)},
		],
		"lore": [
			{"id": "lore_desert", "title": "RELAY 7 LOG", "pos": Vector3(-24, 0, -18), "color": Color(1.0, 0.7, 0.3),
				"text": "Relay 7 pumps the swarm's orders out across the whole basin. They built it where nothing grows and nothing watches. They forgot the buzzards. And they forgot you."},
		],
		# Vertical layer: climbable spiral tower(s) to rooftop vantages.
		"towers": [
			{"pos": Vector3(0.0, 0, 9.0), "height": 9.0, "radius": 3.6},
		],
		"enemies": [
			{"type": "gunslinger", "pos": Vector3(-14, 0.5, -8)},
			{"type": "android", "pos": Vector3(-20, 0.5, -10)},
			{"type": "dog", "pos": Vector3(-10, 0.5, -2), "trigger": 18, "pack": "desert_p1"},
			{"type": "dog", "pos": Vector3(-8, 0.5, 0), "trigger": 18, "pack": "desert_p1"},
			{"type": "drone", "pos": Vector3(-4, 3.0, -6), "trigger": 16, "pack": "desert_p1"},
			{"type": "deepfake", "pos": Vector3(2, 0.5, -10), "trigger": 20}, # out on the open flats: three of it, and two are a mirage
			{"type": "sniper", "pos": Vector3(20, 4.5, -16), "trigger": 24},
			{"type": "gunslinger", "pos": Vector3(14, 0.5, 6), "trigger": 22, "pack": "desert_p2"},
			{"type": "dog", "pos": Vector3(12, 0.5, 12), "trigger": 22, "pack": "desert_p2"},
			{"type": "diffusion", "pos": Vector3(18, 0.5, 18), "trigger": 24, "pack": "desert_p3"},
			{"type": "drone", "pos": Vector3(8, 3.0, 14), "trigger": 22},
			{"type": "raptor", "pos": Vector3(24, 4.0, 22), "trigger": 26, "pack": "desert_p3"},
			{"type": "gunner", "pos": Vector3(-16, 3.8, 12), "trigger": 26},
			{"type": "sycophant", "pos": Vector3(22, 0.5, 24), "trigger": 26, "pack": "desert_p3"},
			# HOWITZER artillery walkers guard the relay across the open flats —
			# the whole basin is their firing range.
			{"type": "howitzer", "pos": Vector3(18, 0.5, 10), "trigger": 26, "pack": "desert_p2"},
			{"type": "howitzer", "pos": Vector3(24, 0.5, -2), "trigger": 28},
			# Dune-ring garrison (late-campaign buff — difficulty_curve dip: 237
			# vs the ~380-520 band at this slot): a heavy relay guard sweeping
			# the outer band. West approach picket, south fissure patrol, east
			# drift armour, and a north rim overwatch pair on/under the deck.
			{"type": "sniper", "pos": Vector3(-34, 4.0, -14), "trigger": 24, "pack": "desert_r1"},
			{"type": "gunner", "pos": Vector3(-30, 0.5, -18), "trigger": 20, "pack": "desert_r1"},
			{"type": "brute", "pos": Vector3(-36, 0.5, 2), "trigger": 22, "pack": "desert_r1"},
			{"type": "warbot", "pos": Vector3(-28, 0.5, 30), "trigger": 24, "pack": "desert_r2"},
			{"type": "mauler", "pos": Vector3(-6, 0.5, 38), "trigger": 22, "pack": "desert_r2"},
			{"type": "ravager", "pos": Vector3(12, 0.5, 36), "trigger": 24, "pack": "desert_r2"},
			{"type": "gunner", "pos": Vector3(30, 0.5, 28), "trigger": 24, "pack": "desert_r3"},
			{"type": "brute", "pos": Vector3(38, 0.5, 16), "trigger": 22, "pack": "desert_r3"},
			{"type": "mauler", "pos": Vector3(36, 0.5, -10), "trigger": 24, "pack": "desert_r3"},
			{"type": "warbot", "pos": Vector3(28, 0.5, -30), "trigger": 26, "pack": "desert_r4"},
			{"type": "gunner", "pos": Vector3(17, 0.5, -38), "trigger": 24, "pack": "desert_r4"},
			{"type": "sniper", "pos": Vector3(8, 3.9, -36), "trigger": 28, "pack": "desert_r4"},
		],
		"pickups": [
			{"kind": "health", "pos": Vector3(-2, 0.6, 9)},
			{"kind": "ammo", "pos": Vector3(2, 2.9, -2)},
			{"kind": "ammo", "pos": Vector3(20, 4.6, -16)},
			{"kind": "health", "pos": Vector3(20, 0.6, 12)},
			# Dune-ring supplies + the deck-climb reward.
			{"kind": "health", "pos": Vector3(-36, 0.6, 6)},
			{"kind": "ammo", "pos": Vector3(-8, 0.6, 38)},
			{"kind": "ammo", "pos": Vector3(36, 0.6, 20)},
			{"kind": "health", "pos": Vector3(30, 0.6, -32)},
			{"kind": "overclock", "pos": Vector3(8, 4.0, -36)},
		],
	}
