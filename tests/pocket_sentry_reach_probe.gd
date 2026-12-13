extends Node3D
## Probe: how far a GUARDED pocket's sentry reaches out of its pocket (#524).
## LevelDefs.pocket_plan puts a sentry turret (24 m, SentryTurret.RANGE) in the
## big dead-end pockets of the later levels. #524 asks whether, on a boss
## level, it fires into the boss fight from its corner. On every level with a
## guarded pocket, built for real:
##   - every navmesh point on a 2 m grid OUTSIDE the pockets that the turret can
##     shoot (flat range DEAD_ZONE..RANGE, a clear line from its muzzle to the
##     point + 1.1 m, its own aim height) is counted, as floor area and as a
##     share of the level's open floor;
##   - each sentry covers at most REACH_CAP_M2 of that floor, a third of its
##     24 m disc (the pocket sentries reach 284 to 408 m2 through their pocket's
##     mouth; one moved to the level's centre reaches 784 to 1716 m2);
##   - on a boss level it cannot shoot the boss's spawn (67 to 104 m away).
##   godot --headless --path . --audio-driver Dummy res://tests/pocket_sentry_reach_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
const GRID := 2.0
const AIM_H := 1.1 ## SentryTurret._aim_point: the target's origin + 1.1 m
const REACH_CAP_M2 := 600.0

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _in_pockets(pockets: Array, p: Vector3) -> bool:
	for r: Rect2 in pockets:
		if r.grow(0.5).has_point(Vector2(p.x, p.z)):
			return true
	return false

func _run() -> void:
	var levels := 0
	for id: String in LevelIds.all():
		var def: Dictionary = LevelDefs.get_def(id)
		var guards: Array = (def.get("turrets", []) as Array).filter(func(t: Dictionary) -> bool: return t.get("pocket", false))
		if guards.is_empty():
			continue
		levels += 1
		var lvl: Node3D = load("%s/level_%s.tscn" % [LevelIds.LEVEL_DIR, id]).instantiate()
		get_tree().root.add_child(lvl)
		for i in 8:
			await get_tree().create_timer(0.25).timeout
		await _measure(id, def, lvl, guards)
		LevelIds.unload(lvl)
		await get_tree().create_timer(0.3).timeout
	_check("levels with a guarded pocket were measured", levels >= 4, "%d" % levels)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _measure(id: String, def: Dictionary, lvl: Node3D, guards: Array) -> void:
	var space := lvl.get_world_3d().direct_space_state
	var nav_map := lvl.get_world_3d().navigation_map
	var pockets: Array = LevelDefs.gate_pockets(def)
	var fs: Vector2 = def.get("floor_size", Vector2(40, 40))
	var boss_at := Vector3.INF
	for e: Dictionary in def.get("enemies", []):
		if String(e.get("type", "")) in LevelDefs.BOSS_ENEMY_TYPES:
			boss_at = e.get("pos", Vector3.INF)
	# The open floor outside the pockets, on the navmesh.
	var floor_pts: Array = []
	var x := -fs.x * 0.5 + GRID * 0.5
	while x < fs.x * 0.5:
		var z := -fs.y * 0.5 + GRID * 0.5
		while z < fs.y * 0.5:
			var want := Vector3(x, 0.0, z)
			var nav := NavigationServer3D.map_get_closest_point(nav_map, want)
			if _flat(nav, want) < 0.6 and absf(nav.y) < 0.8 and not _in_pockets(pockets, nav):
				floor_pts.append(nav)
			z += GRID
		x += GRID
	for g: Dictionary in guards:
		var post: Vector3 = g["pos"]
		var muzzle := Vector3(post.x, SentryTurret.MUZZLE_H, post.z)
		var shot := 0
		for p: Vector3 in floor_pts:
			var d := _flat(p, post)
			if d > SentryTurret.RANGE or d < SentryTurret.DEAD_ZONE:
				continue
			var q := PhysicsRayQueryParameters3D.create(muzzle, p + Vector3.UP * AIM_H, 1)
			var turret := _turret_near(post)
			if turret != null:
				q.exclude = [turret.get_rid()]
			if space.intersect_ray(q).is_empty():
				shot += 1
		var share := float(shot) / maxf(1.0, float(floor_pts.size()))
		var boss_note := ""
		var boss_shot := false
		if boss_at != Vector3.INF:
			var bq := PhysicsRayQueryParameters3D.create(muzzle, boss_at + Vector3.UP * AIM_H, 1)
			var bd := _flat(boss_at, post)
			boss_shot = bd <= SentryTurret.RANGE and space.intersect_ray(bq).is_empty()
			boss_note = ", boss spawn %.0f m away%s" % [bd, " IN ITS SIGHTS" if boss_shot else ""]
		print("  %s: sentry at (%.0f, %.0f) covers %.0f m2 of %.0f m2 open floor outside the pockets (%.0f%%)%s" % [id, post.x, post.z, shot * GRID * GRID, floor_pts.size() * GRID * GRID, share * 100.0, boss_note])
		var area := shot * GRID * GRID
		_check("%s's pocket sentry covers at most %.0f m2 outside the pockets" % [id, REACH_CAP_M2], area <= REACH_CAP_M2, "%.0f m2" % area)
		if boss_at != Vector3.INF:
			_check("%s's pocket sentry cannot shoot the boss's spawn" % id, not boss_shot, boss_note)

func _turret_near(at: Vector3) -> CollisionObject3D:
	for t in get_tree().get_nodes_in_group("sentry_turret"):
		if t is CollisionObject3D and _flat((t as Node3D).global_position, at) < 0.6:
			return t
	return null
