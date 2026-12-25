extends Node3D
## Windowed: the singularity in the yard of the Singularity Core (EventHorizon).
##   godot --path . res://tests/event_horizon_shot.tscn -- out=<dir> [only=yard,near,under,bridge,feeding,fall,trace,behind,grown,end] [gpu=1]
## yard     from the edge of the yard
## near     from just outside its ring
## under    under the disk, looking up
## bridge   from the sky-bridge over it
## feeding  while it feeds, robots on their way in
## fall     a robot going over the edge
## trace    a shot that goes round it
## behind   robots behind it, seen through the lens
## grown    as large as it gets
## end      its end
## agree    a target behind it: every pixel that shows it is shot at, the way a gun does it

var _dir := ""
var _only: PackedStringArray = []
var _gpu := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_dir = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a == "gpu=1":
			_gpu = true
	_run.call_deferred()

func _want(n: String) -> bool:
	return _only.is_empty() or n in _only

func _run() -> void:
	var lvl := (load("res://scenes/levels/level_titan.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(40)
	var pl := GameState.primary_player() as CharacterBody3D
	(pl.get_node("Damageable") as Damageable).invulnerable = true
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for s in lvl.find_children("*", "SurviveTimer", true, false):
		s.queue_free()
	var hole := lvl.find_child("EventHorizon", true, false) as EventHorizon
	hole.swells = ""
	hole._left = 1.0e6
	_stand(pl, Vector3(-24, 0.1, 9), Vector3(0, 2.8, 0))
	await _wait(4.0)
	if _want("yard"):
		await _shot("yard")
	_stand(pl, Vector3(-12.5, 0.1, 3), Vector3(0, 2.6, 0))
	await _wait(0.5)
	if _want("near"):
		await _shot("near")
		if _gpu:
			await _cost("near it")
			hole._lens.layers = 0
			await _cost("without the lens")
			hole._lens.layers = 1
	if _want("under"):
		_stand(pl, Vector3(-4.4, 0.1, 1.2), Vector3(0, 3.0, 0))
		await _wait(0.4)
		await _shot("under")
		if _gpu:
			await _cost("under it")
			hole._lens.layers = 0
			await _cost("without the lens")
			hole._lens.layers = 1
	if _want("bridge"):
		_stand(pl, Vector3(-9, 9.0, 0), Vector3(0, 3.0, 0))
		await _wait(0.4)
		await _shot("bridge")
	_stand(pl, Vector3(-12.5, 0.1, 3), Vector3(0, 2.6, 0))
	if _want("behind"):
		var row: Array = []
		for i in 5:
			var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
			e.position = Vector3(9.0, 0.1, -7.5 + i * 3.4)
			lvl.add_child(e)
			e.set_physics_process(false)
			row.append(e)
		await _wait(1.0)
		await _shot("behind")
		for e in row:
			e.queue_free()
	if _want("beam"): # the Tesla, held on somebody behind it
		var foe := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
		foe.position = Vector3(4.0, 0.1, -3.4)
		lvl.add_child(foe)
		foe.set_physics_process(false)
		var from := Vector3(-6.0, 1.2, 1.4)
		var bolt := ElectricBeam.new()
		lvl.add_child(bolt)
		var way := LightBend.path(from, from.direction_to(Vector3(0, 2.9, 2.15)), 13.0)
		for i in 12:
			bolt.update_beam(from, way[-1], true, way.slice(1, way.size() - 1))
			await _frames(1)
		await _shot("beam")
		foe.queue_free()
		bolt.queue_free()
	if _want("trace"):
		var corners := LightBend.path(Vector3(-10, 1.6, 2), (Vector3(0, 2.8, 2.1) - Vector3(-10, 1.6, 2)).normalized(), 40.0)
		BentTrace.spawn(self, corners, Color(0.5, 0.9, 1.0), 0.2)
		await _wait(0.16)
		await _shot("trace")
	if _want("feeding") or _want("fall"):
		var pack: Array = []
		for i in 6:
			var e := LevelBuilder.enemy_scene(["android", "gunner", "skitter"][i % 3]).instantiate() as EnemyBase
			var a := TAU * i / 6.0 + 0.4
			e.position = Vector3(cos(a) * 7.0, 0.1, sin(a) * 7.0)
			lvl.add_child(e)
			e.hp.apply_damage(1.0, pl)
			e.emp_disable(20.0)
			pack.append(e)
		await _frames(4)
		hole._left = 0.0
		await _until(func() -> bool: return hole.phase == EventHorizon.Is.FEEDING, 6.0)
		if _want("feeding"):
			await _until(func() -> bool: return not hole._falling.is_empty(), 4.0)
			await _shot("feeding")
			if _gpu:
				await _cost("feeding")
		if _want("fall"):
			for i in 3:
				var e := LevelBuilder.enemy_scene(["android", "gunner", "brute"][i]).instantiate() as EnemyBase
				e.position = Vector3(-3.6 + i * 0.6, 0.6, 3.4 - i * 2.2)
				lvl.add_child(e)
				await _frames(2)
				hole._take(e)
				hole._falling[e][0] = 0.1 * i
			await _until(func() -> bool: return hole._falling.values().any(func(f: Array) -> bool: return f[0] > 0.45), 4.0)
			await _shot("fall")
		for e in pack:
			if is_instance_valid(e):
				e.queue_free()
	if _want("agree"):
		await _agree(lvl, pl)
	if _want("grown"):
		hole.eaten = 10
		hole.swells = "none"
		GameState.level_tasks.append({"id": "none", "done": true, "progress": 1.0, "goal": 1.0, "label": "", "optional": false})
		await _wait(1.0)
		_stand(pl, Vector3(-20, 0.1, 6), Vector3(0, 2.6, 0))
		await _wait(0.4)
		await _shot("grown")
		if _gpu:
			await _cost("grown")
	if _want("end"):
		hole.collapse()
		await _until(func() -> bool: return not hole._lens.visible, 4.0)
		await _wait(0.12)
		await _shot("end")
	print("DONE")
	get_tree().quit()

## What is seen through the lens is what a shot hits.
func _agree(lvl: Node, pl: CharacterBody3D) -> void:
	for g in get_tree().get_nodes_in_group("pickup"):
		g.queue_free()
	var cam := get_viewport().get_camera_3d()
	for where: Vector3 in [Vector3(9, 2.6, -3.0), Vector3(7, 1.4, 4.0), Vector3(12, 5.5, -2.0), Vector3(5, 2.0, -5.0)]:
		var body := StaticBody3D.new()
		body.collision_layer = 4
		var cs := CollisionShape3D.new()
		var ball := SphereShape3D.new()
		ball.radius = 0.8
		cs.shape = ball
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.8
		sm.height = 1.6
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0, 1, 0)
		sm.material = mat
		mi.mesh = sm
		body.add_child(mi)
		body.position = where
		lvl.add_child(body)
		await _wait(0.3)
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var size := get_viewport().get_visible_rect().size
		var hit := 0
		var bent := 0
		var off := {}
		for y in range(0, img.get_height(), 12):
			for x in range(0, img.get_width(), 12):
				var c := img.get_pixel(x, y)
				if c.g < 0.4 or c.g < c.r * 1.35 or c.g < c.b * 1.7:
					continue
				var at := Vector2(x, y) / Vector2(img.get_size()) * size
				var from := cam.project_ray_origin(at)
				var dir := cam.project_ray_normal(at)
				var way := LightBend.path(from, dir, 60.0)
				if way.is_empty() or way[0].direction_to(way[1]).angle_to(way[way.size() - 2].direction_to(way[way.size() - 1])) < 0.03:
					continue # beside the lens: the HUD, the pickups
				bent += 1
				var near := INF
				for i in way.size() - 1:
					near = minf(near, Geometry3D.get_closest_point_to_segment(where, way[i], way[i + 1]).distance_to(where))
				if near > 0.8:
					off[snappedf(near, 0.2)] = int(off.get(snappedf(near, 0.2), 0)) + 1
				for i in way.size() - 1:
					var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(way[i], way[i + 1], 5, [pl.get_rid()]))
					if not h.is_empty():
						if h["collider"] == body:
							hit += 1
						elif near <= 0.8:
							off[(h["collider"] as Node).name] = int(off.get((h["collider"] as Node).name, 0)) + 1
						break
		print("GPU agree %s: %d pixels in the lens show it, %d hit it %s" % [where, bent, hit, off])
		body.queue_free()

func _until(what: Callable, most := 6.0) -> void:
	var t := 0.0
	while t < most and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _stand(pl: CharacterBody3D, at: Vector3, look: Vector3) -> void:
	pl.set_physics_process(false)
	pl.global_position = at
	var head := pl.get_node("Head") as Node3D
	var to := look - head.global_position
	pl.rotation.y = atan2(-to.x, -to.z)
	head.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("SAVED ", n)

func _cost(what: String) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var ms := PackedFloat64Array()
	await _frames(20)
	for i in 60:
		await get_tree().process_frame
		ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	ms.sort()
	print("GPU %s: %.1f ms (median of 60 frames)" % [what, ms[30]])
