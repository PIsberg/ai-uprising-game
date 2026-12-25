extends Node3D
## Windowed: the OVERSEER's world model (WorldModel) as the player sees it.
##   godot --path . res://tests/world_model_shot.tscn -- out=<dir> [only=table,top,giant,bomb,over,hand,pressed,lost] [gpu=1]
## table    the table from a few steps away
## top      leaning over it
## giant    whoever leans over it, seen from the landing ring
## bomb     a frag grenade 22 times as large, on its way down
## over     the OVERSEER's pointer over the player
## hand     and when it has found something to click on
## pressed  the finger down, a little way off
## lost     a model that no longer agrees with the world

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
	var lvl := (load("res://scenes/levels/level_overseer.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(40)
	var pl := GameState.primary_player() as CharacterBody3D
	(pl.get_node("Damageable") as Damageable).invulnerable = true
	for e in get_tree().get_nodes_in_group("enemy"):
		e.set_physics_process(false)
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	var model := WorldModel.now
	var boss: EnemyOverseer
	if model._boss() == null: # nobody has woken it
		boss = LevelBuilder.enemy_scene("overseer").instantiate() as EnemyOverseer
		boss.position = Vector3(-14, 0, 30)
		lvl.add_child(boss)
		await _until(func() -> bool: return not boss._arriving, 8.0)
		boss.set_physics_process(false)
	for one: Array in [["android", Vector3(-9, 0, -20)], ["gunner", Vector3(12, 0, -24)], ["drone", Vector3(14, 3, 14)], ["android", Vector3(-20, 0, 9)], ["brute", Vector3(4, 0, 22)]]:
		_robot(lvl, one[0], one[1]).state = EnemyBase.State.CHASE
	model.pointer.rest = 1.0e6
	if _want("table"):
		_stand(pl, Vector3(3.6, 0.1, 7.4), Vector3(0, 0.9, 0))
		await _wait(1.6)
		await _shot("table")
	_stand(pl, Vector3(1.0, 0.1, 3.7), Vector3(-0.2, 0.8, 0))
	await _wait(1.2)
	if _want("top"):
		await _shot("top")
		if _gpu:
			await _cost("at the table")
			model.hide()
			model.set_physics_process(false)
			await _cost("without the model")
			model.show()
			model.set_physics_process(true)
	if _want("giant"):
		model.set_physics_process(false)
		_stand(pl, Vector3(30, 0.1, 6), (model.giants[pl] as Node3D).global_position + Vector3.UP * 17.0)
		await _wait(0.3)
		await _shot("giant")
		if _gpu:
			await _cost("a giant over the horizon")
			(model.giants[pl] as Node3D).hide()
			await _cost("and nobody there")
		model.set_physics_process(true)
	if _want("bomb"):
		var g := (pl.grenade_kinds[0]["scene"] as PackedScene).instantiate() as RigidBody3D
		lvl.add_child(g)
		g.global_position = model.to_global(model.to_model(Vector3(-20, 0, 9))) + Vector3.UP * 0.2
		g.call("throw_grenade", Vector3.ZERO, pl)
		_stand(pl, Vector3(-4, 0.1, 32), Vector3(-20, 9, 9))
		await _until(func() -> bool: return not model.falling.is_empty() and float(model.falling[0]["t"]) > WorldModel.FALL * 0.86)
		await _shot("bomb")
		await _until(func() -> bool: return model.falling.is_empty() or not is_instance_valid(model.falling[0]["big"]), 4.0)
		await _wait(0.12)
		await _shot("blast")
	if _want("over") or _want("hand") or _want("pressed"):
		var spot := Vector3(26, 0.1, 32)
		_stand(pl, spot, spot + Vector3(-5, 7.5, -6))
		await _wait(0.5)
		model.pointer.come(pl, 1)
		await _until(func() -> bool: return model.pointer.state == GiantPointer.Is.OVER and model.pointer._t > 1.2)
		if _want("over"):
			await _shot("over")
			if _gpu:
				model.set_physics_process(false)
				await _cost("the pointer overhead")
				model.pointer.hide()
				await _cost("without the pointer")
				model.pointer.show()
				model.set_physics_process(true)
		await _until(func() -> bool: return model.pointer.state == GiantPointer.Is.HAND and model.pointer._t > 0.3)
		if _want("hand"):
			await _shot("hand")
		_stand(pl, spot + Vector3(-9, 0, 17), spot + Vector3(2, 7, 0))
		await _until(func() -> bool: return model.pointer.state == GiantPointer.Is.PRESSED and model.pointer._t > 0.25)
		if _want("pressed"):
			await _shot("pressed")
		await _until(func() -> bool: return not model.pointer.busy())
	if _want("lost"):
		_stand(pl, Vector3(1.0, 0.1, 3.9), Vector3(-0.2, 0.6, 0))
		model._spend(1.0)
		await _wait(0.6)
		await _shot("lost")
	print("DONE")
	get_tree().quit()

func _robot(lvl: Node, type: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(type).instantiate() as EnemyBase
	e.position = at
	lvl.add_child(e)
	e.set_physics_process(false)
	return e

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
