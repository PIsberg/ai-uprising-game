extends Node3D
## Windowed: Maple Grove's smart homes (PaperRound) as the player sees them.
##   godot --path . res://tests/paper_round_shot.tscn -- out=<dir> [level=suburb_boss] [only=stand,aim,yours,cloud,wet,reset,vote] [gpu=1]
## stand  a yellow box with papers in the street
## aim    a house of the cloud's, a paper in the hand
## yours  the same one just after it has read it
## cloud  on the lawn of one of the cloud's while the current is on
## wet    a robot on a lawn of yours
## reset  the cloud's robot at a door
## vote   the street as it goes over

const LevelIds := preload("res://tests/level_ids.gd")

var _dir := ""
var _level := "suburb"
var _only: PackedStringArray = []
var _gpu := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_dir = a.substr(4)
		elif a.begins_with("level="):
			_level = a.substr(6)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a == "gpu=1":
			_gpu = true
	_run.call_deferred()

func _want(n: String) -> bool:
	return _only.is_empty() or n in _only

func _run() -> void:
	var lvl := (load("res://scenes/levels/level_%s.tscn" % _level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(30)
	var pl := GameState.primary_player() as CharacterBody3D
	(pl.get_node("Damageable") as Damageable).invulnerable = true
	get_tree().call_group("enemy", "queue_free")
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	var round := PaperRound.now
	round._reset_in = 1.0e6
	for h in round.homes:
		h._rest = 1.0e6
	var stand := round.stands[1]
	if _want("stand"):
		_stand(pl, stand.global_position + Vector3(2.6, 0.1, 2.6), stand.global_position + Vector3(0, 0.6, 0))
		await _wait(0.8)
		await _shot("stand")
	var home := round.homes[3 if _level == "suburb" else 5]
	round.hand_out(pl)
	_stand(pl, home.to_global(Vector3(3.0, 0.1, 11)), home.to_global(Vector3(0, 1.0, 1)))
	await _wait(3.0)
	if _want("aim"):
		await _shot("aim")
		if _gpu:
			await _cost("the houses")
			for h in round.homes:
				h.hide()
			await _cost("without lawns, eyes, boxes")
			for h in round.homes:
				h.show()
	if _want("cloud"):
		_stand(pl, home.to_global(Vector3(-1.5, 0.1, 5.4)), home.to_global(Vector3(0.4, 0.8, 0)))
		await _until(func() -> bool: return home.lawn == SmartHome.Lawn.LIVE)
		await _wait(0.7)
		await _shot("cloud")
		if _gpu:
			await _cost("current on")
		home._set_lawn(SmartHome.Lawn.DRY)
	_stand(pl, home.to_global(Vector3(3.0, 0.1, 9)), home.to_global(Vector3(0, 1.0, 1)))
	await _wait(0.3)
	pl._grenade_cd = 0.0
	pl._throw_grenade()
	await _until(func() -> bool: return home.of == SmartHome.Of.YOU)
	if home.of == SmartHome.Of.CLOUD: # the throw went wide
		var paper := PaperRound.PAPER.instantiate() as Newspaper
		add_child(paper)
		paper.throw_grenade(Vector3.ZERO, pl)
		paper.global_position = home.to_global(SmartHome.MAT + Vector3.UP * 0.4)
	await _wait(0.9)
	if _want("yours"):
		await _shot("yours")
		_stand(pl, home.to_global(Vector3(0.2, 0.1, 3.0)), home.to_global(Vector3(0, 0, 1.0)))
		await _wait(0.3)
		await _shot("page")
	if _want("wet"):
		var e := _robot(lvl, "brute", home.to_global(Vector3(1.2, 0.1, 3.2)))
		_stand(pl, home.to_global(Vector3(4.0, 0.1, 9.5)), home.to_global(Vector3(0.5, 1.0, 2)))
		await _until(func() -> bool: return home.lawn == SmartHome.Lawn.LIVE)
		await _wait(0.9)
		await _shot("wet")
		e.queue_free()
	if _want("reset"):
		_robot(lvl, "android", home.to_global(Vector3(2.0, 0.1, 9))).set_physics_process(true)
		home._set_lawn(SmartHome.Lawn.REST)
		home._t = -1.0e6
		_stand(pl, home.to_global(Vector3(-3.5, 0.1, 60)), home.to_global(Vector3(0.5, 1.4, 2))) # or it has the player to see to
		round._reset_in = 0.0
		await _until(func() -> bool: return round.tech_t > 0.5, 14.0)
		_stand(pl, home.to_global(Vector3(-2.5, 0.1, 9)), home.to_global(Vector3(0.9, 1.6, 1)))
		await _wait(1.0)
		await _shot("reset")
		round._reset_in = 1.0e6
		get_tree().call_group("enemy", "queue_free")
	if _want("vote"):
		home.lose()
		await _wait(0.2)
		var paper := PaperRound.PAPER.instantiate() as Newspaper
		add_child(paper)
		paper.set_physics_process(false)
		paper.global_position.y = -10
		for h: SmartHome in round.homes.slice(0, round.enough()):
			if not round.won:
				round.delivered(h, paper, pl)
		_stand(pl, home.to_global(Vector3(8, 0.1, 14)), home.to_global(Vector3(-4, 1.5, 2)))
		await _wait(2.0)
		await _shot("vote")
		if _gpu:
			await _cost("every lawn running")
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
