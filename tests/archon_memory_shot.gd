extends Node3D
## Windowed: what ARCHON remembers (ArchonMemory, SnowGlobe) as the player sees it.
##   godot --path . res://tests/archon_memory_shot.tscn -- out=<dir> [only=ring,cold_globe,...,eye,cold,beat,dark,light,two,bare,ice,burst] [gpu=1]
## ring          the five round ARCHON, its shield up
## <kind>_globe  each of them from close by, clear
## eye .. light  the cathedral while that memory runs
## two           two of them at once
## bare          the shield is down: the glass is clear and one says NEXT
## ice           ARCHON frozen bare
## burst         a globe as it breaks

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

func _one(k: String) -> Array[String]:
	return [k] as Array[String]

func _run() -> void:
	var lvl := (load("res://scenes/levels/level_archon.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(40)
	var pl := GameState.primary_player() as CharacterBody3D
	(pl.get_node("Damageable") as Damageable).invulnerable = true
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	var mem := lvl.find_child("ArchonMemory", true, false) as ArchonMemory
	var spot := Vector3(13.5, 0.1, 15.5)
	_stand(pl, spot, Vector3(0, 4.0, 0))
	var boss := LevelBuilder.enemy_scene("archon").instantiate() as EnemyArchon
	boss.position = Vector3(0, 0.5, 0)
	lvl.add_child(boss)
	await _until(func() -> bool: return boss._wave_index > 0)
	await _until(func() -> bool: return not boss._spawning and boss._wave_live, 9.0)
	for m in boss._minions:
		if is_instance_valid(m):
			(m as EnemyBase).set_physics_process(false)
	mem.take([] as Array[String])
	await _wait(2.0)
	if _want("ring"):
		await _shot("ring")
		if _gpu:
			await _cost("the ring")
			for g: SnowGlobe in mem.globes.values():
				g.hide()
			await _cost("without it")
			for g: SnowGlobe in mem.globes.values():
				g.show()
	for k: String in ArchonMemory.KINDS:
		if not _want(k + "_globe"):
			continue
		var g: SnowGlobe = mem.globes[k]
		mem.set_physics_process(false)
		g.open = true
		await _wait(1.0)
		var out := (g.global_position * Vector3(1, 0, 1)).normalized()
		_stand(pl, g.global_position + out * 3.4 + Vector3.DOWN * 1.75, g.global_position)
		await _wait(0.4)
		await _shot(k + "_globe")
		g.open = false
		mem.set_physics_process(true)
	_stand(pl, spot, Vector3(0, 4.0, 0))
	for k: String in ArchonMemory.KINDS:
		if not _want(k):
			continue
		mem.take(_one(k))
		match k:
			"eye":
				await _until(func() -> bool: return AttentionHead.now != null and AttentionHead.now.looking(), 12.0)
				_stand(pl, Vector3(-16, 0.1, -16), Vector3(0, 6.5, 0))
				await _wait(1.2)
			"cold":
				await _until(func() -> bool: return ColdFront.now != null and ColdFront.now.phase == ColdFront.Phase.BLOW and ColdFront.now.edge > -26.0, 20.0)
			"beat":
				await _wait(3.0)
			"dark":
				await _wait(2.0)
				EchoSight.now.ping(pl)
				await _wait(0.9)
			"light":
				await _wait(1.0)
		await _shot(k)
		if _gpu:
			await _cost(k)
		mem.take([] as Array[String])
		await _wait(3.6)
	_stand(pl, spot, Vector3(0, 4.0, 0))
	if _want("two"):
		mem.take(["beat", "cold"] as Array[String])
		await _until(func() -> bool: return ColdFront.now != null and ColdFront.now.phase == ColdFront.Phase.WARN and ColdFront.now._left < 4.0, 20.0)
		await _shot("two")
		if _gpu:
			await _cost("two at once")
		mem.take([] as Array[String])
		await _wait(3.6)
	if _want("bare") or _want("ice") or _want("burst"):
		mem.take(_one("beat"))
		for m in boss._minions:
			if is_instance_valid(m):
				m.queue_free()
		await _until(func() -> bool: return boss._mode == EnemyArchon.Mode.EXPOSED)
		boss._expose_timer = 60.0
		await _wait(1.3)
		if _want("bare"):
			await _shot("bare")
		if _want("ice"):
			IceShell.freeze(boss, 20.0)
			await _wait(1.6)
			await _shot("ice")
		if _want("burst"):
			var g: SnowGlobe = mem.globes["cold"]
			var out := (g.global_position * Vector3(1, 0, 1)).normalized()
			_stand(pl, g.global_position + out * 5.0 + Vector3.DOWN * 1.2, g.global_position)
			g.hp.apply_damage(g.hp.max_health * 0.6, pl)
			await _wait(0.4)
			await _shot("cracked")
			g.hp.apply_damage(1.0e5, pl)
			await _wait(0.16)
			await _shot("burst")
	print("DONE")
	get_tree().quit()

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
