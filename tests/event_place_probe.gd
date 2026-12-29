extends Node3D
## Where a skirmish event puts things (GameState._event_point_near_player): inside the
## level, whoever stands in its corner. A walled floor of 40 x 40 m with a baked navmesh,
## the player 2 m from two walls: 60 rolls of each distance the events ask for lie on the
## floor, and at least 6 m away; an ASSASSIN and a squad of forks come up on it. A squad called
## to its ring's width from a wall has nobody in the wall. In a world without a navmesh (the
## other events' probes) a point is still a point.
## A place beyond the outer wall is free of walls too, which is all that was asked before.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/event_place_probe.tscn

const HALF := 20.0

var _fails: Array[String] = []
var _p: CharacterBody3D

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _slab(on: Node, size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	body.add_child(mi)
	body.position = at
	on.add_child(body)

func _inside(at: Vector3) -> bool:
	return absf(at.x) < HALF and absf(at.z) < HALF

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	_p = CharacterBody3D.new()
	_p.add_to_group("player")
	_p.collision_layer = 2
	add_child(_p)
	_p.global_position = Vector3(-HALF + 2.0, 0.0, -HALF + 2.0)
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_gpt.tscn"
	await _frames(3)
	_check(GameState._event_point_near_player(16.0).distance_to(_p.global_position) > 15.0, "without a navmesh a point is a point")

	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.5
	region.navigation_mesh = nm
	add_child(region)
	_slab(region, Vector3(HALF * 2.0, 1, HALF * 2.0), Vector3(0, -0.5, 0))
	for s: float in [-1.0, 1.0]:
		_slab(region, Vector3(0.6, 5, HALF * 2.0), Vector3(s * HALF, 2.5, 0))
		_slab(region, Vector3(HALF * 2.0, 5, 0.6), Vector3(0, 2.5, s * HALF))
	region.bake_navigation_mesh(false)
	# The map is built on a thread of its own: a fixed number of ticks is over before it is there.
	var far := Vector3(10, 0, 10)
	var ready_in := 0
	while ready_in < 1200 and NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, far).distance_to(far) > 1.0:
		await _frames(1)
		ready_in += 1
	_check(ready_in < 1200, "the navmesh is there", "after %d ticks" % ready_in)

	for dist: float in [11.0, 16.0, GameState.ROGUE_SPAWN_DIST, 20.0, 60.0]:
		var out := 0
		var near := INF
		for k in 60:
			var at := GameState._event_point_near_player(dist)
			out += 0 if _inside(at) else 1
			near = minf(near, at.distance_to(_p.global_position))
		# Farther than asked is no roll: a map that is not ready answers every question with the origin.
		_check(out == 0 and near > 6.0 and near < dist + 0.1, "%.0f m from a corner is on the floor" % dist, "%d of 60 outside, nearest %.1f m" % [out, near])

	var hunters := 0
	var forks := 0
	for k in 6:
		GameState._event_assassin()
		GameState._event_rogue_fork()
		await _frames(2)
		for e in get_tree().get_nodes_in_group("enemy"):
			if not _inside((e as Node3D).global_position):
				if (e as EnemyBase).rogue:
					forks += 1
				else:
					hunters += 1
			e.remove_from_group("enemy")
			e.queue_free()
		await _frames(2)
	_check(hunters == 0, "an ASSASSIN comes up in the level", "%d of 6 outside" % hunters)
	_check(forks == 0, "and so does every fork", "%d of 24 outside" % forks)

	# A squad called to its ring's width from a wall: one place of the ring lies in the wall, though
	# less than 1 m from the floor's walkable edge. One roll in many came to that, and CI met it.
	for what: String in ["ROGUE FORK", "DROPOUT"]:
		var walled := 0
		var came := 0
		for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			var mask: Dropout = null
			if what == "DROPOUT":
				mask = GameState._event_dropout(side * (HALF - 2.4))
			else:
				GameState._event_rogue_fork(side * (HALF - 1.7))
			for e in get_tree().get_nodes_in_group("enemy"):
				var q := PhysicsPointQueryParameters3D.new()
				q.position = (e as Node3D).position + Vector3.UP
				q.collision_mask = 1
				came += 1
				walled += 0 if get_world_3d().direct_space_state.intersect_point(q, 1).is_empty() else 1
				e.remove_from_group("enemy")
				e.queue_free()
			if mask:
				mask.free()
			await _frames(2)
		_check(came >= 8 and walled == 0, "%s by a wall: nobody comes up in it" % what, "%d of %d in it" % [walled, came])

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
