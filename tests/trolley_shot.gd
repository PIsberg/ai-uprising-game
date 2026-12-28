extends Node
## Screenshots of the TROLLEY PROBLEM event in a real level (windowed): the bell of case 1
## from the lever, the tram under way in case 2, a drift, the plate of case 3.
##   godot --path . --resolution 1600x900 res://tests/trolley_shot.tscn -- out=<dir> [level=desert] [only=bell]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var level := "desert"
var only: PackedStringArray = []
var _p: CharacterBody3D
var _t: TrolleyProblem

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("level="):
			level = a.substr(6)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _wants(n: String) -> bool:
	return only.is_empty() or only.has(n)

func _snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/tram_%s_%s.png" % [out, level, n])
	print("shot ", n)

func _look(from: Vector3, to: Vector3) -> void:
	_p.global_position = from
	var cam := _p.get("camera") as Camera3D
	for k in 2:
		var d := to - (from + Vector3.UP * 1.6)
		_p.rotation.y = atan2(-d.x, -d.z)
		(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	cam.reset_physics_interpolation()

func _case(n: int) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_t.case_no = n - 1
	_t.ph = TrolleyProblem.Ph.REST
	_t._t = 100.0
	await _wait(0.8)

func _run() -> void:
	seed(5)
	var lvl := (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	_p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	(_p.get("hp") as Damageable).max_health = 9000.0
	(_p.get("hp") as Damageable).current_health = 9000.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for k in 40:
		_t = GameState._event_trolley()
		if _t:
			break
		_p.global_position = GameState._event_point_near_player(14.0) + Vector3.UP * 0.5
		await _wait(0.3)
	if _t == null:
		print("no room here")
		get_tree().quit(1)
		return
	_p.set_physics_process(false)
	await _wait(1.6)
	if _wants("bell"):
		_look(_t.at(7.0, -7.5), _t.at(15.0, 1.0, 0.8))
		await _wait(0.5)
		await _snap("bell")
	if _wants("run"):
		await _case(2)
		_t.throw_points()
		_look(_t.at(16.0, -5.0), _t.at(19.0, 2.5, 1.0))
		_t._t = 100.0
		while _t.front < 17.5:
			await get_tree().process_frame
		await _snap("run")
	if _wants("drift"):
		await _case(2)
		_look(_t.at(22.0, -9.0, 4.5), _t.at(18.0, 2.5, 0.5))
		_t._t = 100.0
		while _t.front < TrolleyProblem.FORK + 1.2:
			await get_tree().process_frame
		_t.throw_points()
		while _t.front < 20.0:
			await get_tree().process_frame
		await _snap("drift")
	if _wants("plate"):
		await _case(3)
		for x in get_tree().get_nodes_in_group("pickup"):
			x.queue_free()
		_look(_t.at(TrolleyProblem.STAND + 5.0, TrolleyProblem.APART), _t.at(12.0, 1.5, 1.0))
		await _wait(0.4)
		await _snap("plate")
		_t._t = 100.0
		while _t.front < 17.0:
			await get_tree().process_frame
		await _snap("coming")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
