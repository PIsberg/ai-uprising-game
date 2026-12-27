extends Node3D
## Windowed pictures of Relay Node 9's colony, through the player's own eyes and from above: a nest,
## the trail, the scout with its !, the column on it, a ring full of ants, the ones that have
## fallen over, a nest that is empty.
##   godot --path . res://tests/ant_colony_shot.tscn -- out=<dir> [only=nest,ring] [lang=es]

var _out := "user://"
var _only := PackedStringArray()
var _c: AntColony
var _p: CharacterBody3D
var _above: Camera3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	add_to_group("holds_events")
	_run.call_deferred()

func _wants(what: String) -> bool:
	return _only.is_empty() or _only.has(what)

func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _until(what: Callable, limit: float) -> void:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _doing(what: int) -> Array:
	return _c.ants.filter(func(a: AntColony.Ant) -> bool: return a.does == what)

func _run_to(way: Array, speed := 7.5) -> void:
	for to: Vector3 in way:
		while Vector2(_p.global_position.x - to.x, _p.global_position.z - to.z).length() > 0.02:
			var at := _p.global_position.move_toward(Vector3(to.x, _p.global_position.y, to.z), speed * get_physics_process_delta_time())
			_look(at, at + (Vector3(to.x, at.y, to.z) - at).normalized() * 10.0 + Vector3.DOWN)
			await get_tree().physics_frame

func _look(at: Vector3, to: Vector3) -> void:
	_p.global_position = at
	var off := to - (at + Vector3.UP * 1.6)
	_p.rotation.y = atan2(-off.x, -off.z)
	_p.head.rotation.x = atan2(off.y, Vector2(off.x, off.z).length())

func _shot(name_: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join("ants_%s.png" % name_))
	print("saved ", name_)

func _from_above(at: Vector3, to: Vector3, name_: String) -> void:
	_above.global_position = at
	_above.look_at(to)
	_above.current = true
	await _secs(0.15)
	await _shot(name_)
	_p.camera.current = true

func _run() -> void:
	seed(5)
	GameState.current_level_path = "res://scenes/levels/level_hivemind.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _secs(2.0)
	_c = lvl.find_children("*", "AntColony", true, false)[0]
	_p = GameState.primary_player()
	_p.get_node("Damageable").invulnerable = true
	_p.set_physics_process(false)
	_above = Camera3D.new()
	_above.fov = 60.0
	add_child(_above)
	GameState.set_state(GameState.State.PLAYING)
	for n in get_tree().get_nodes_in_group("enemy") + lvl.find_children("*", "EnemySpawner", true, false):
		if n is EnemySpawner or not (n is EnemySkitter):
			n.queue_free()
	var y := _p.global_position.y - 0.85 if _p.global_position.y > 0.8 else 0.02
	var nest: AntColony.Nest = _c.nests[0]
	if _wants("nest"):
		_look(Vector3(4, y, -28), nest.global_position + Vector3.UP)
		await _secs(1.0)
		await _shot("nest")
	_look(Vector3(0, y, -29), Vector3(0, 1, 0))
	await _secs(0.3)
	await _run_to([Vector3(4, 0, -18), Vector3(4, 0, -14)])
	_look(_p.global_position, nest.global_position + Vector3.UP * 0.4)
	await _until(func() -> bool: return _doing(AntColony.Does.REPORT).size() > 0, 20.0)
	await _secs(0.3)
	if _wants("scout"):
		await _shot("scout")
	await _until(func() -> bool: return _doing(AntColony.Does.TRAIL).size() > 1, 12.0)
	var mid := Vector3(1, 0, -9)
	await _run_to([Vector3(4, 0, -9)])
	var ring := []
	for i in 50:
		var a := TAU * i / 46.0
		ring.append(Vector3(4, 0, -12.4) + Vector3(sin(a) * 3.4, 0, cos(a) * 3.4))
	await _run_to(ring)
	await _run_to([Vector3(4.5, 0, -4)])
	_look(Vector3(4.5, y, -4), Vector3(4, 0, -12.4))
	if _wants("column"):
		await _secs(0.5)
		await _shot("column")
	await _until(func() -> bool: return _doing(AntColony.Does.ROUND).size() >= 5, 20.0)
	await _secs(1.5)
	if _wants("ring"):
		await _shot("ring")
		await _from_above(Vector3(4, 9.0, -4), Vector3(4, 0, -12.6), "ring_above")
	await _until(func() -> bool: return _doing(AntColony.Does.BACK).size() >= 2, 20.0)
	if _wants("back"):
		await _secs(0.3)
		await _from_above(Vector3(4, 3.0, -6.5), Vector3(4, 0, -12), "back")
		var lies: Vector3 = (_doing(AntColony.Does.BACK)[-1] as AntColony.Ant).robot.global_position if not _doing(AntColony.Does.BACK).is_empty() else Vector3(4, 0, -12)
		_look(lies + Vector3(1.0, y - lies.y, 2.2), lies)
		await _shot("on_its_back")
		_look(Vector3(4.5, y, -4), Vector3(4, 0, -12.4))
	if _wants("debugger"):
		_c.nests[2].inside = 0
		_c._fall(_c.nests[2])
		await _until(func() -> bool: return _c.debugger != null and _c._bug_t < AntColony.BREAK - 0.5 and _c._bug_ring != null, 9.0)
		await _shot("debugger")
	if _wants("fallen"):
		nest.brood = 0
		_c._fall(nest)
		_look(Vector3(4, y, -28), nest.global_position + Vector3.UP * 0.6)
		await _secs(0.3)
		await _shot("falling")
		await _secs(2.5)
		await _shot("fallen")
	print("RESULT PASS")
	get_tree().quit()
