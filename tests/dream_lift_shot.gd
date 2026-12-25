extends Node3D
## The lift of B-7 and the floors it makes up, filmed for judging them:
##   godot --path . res://tests/dream_lift_shot.tscn -- --out=<dir> [--only=shaft,cab,room,wrong,finale,cost]
## `wrong` takes every thing close up, as it is and as it is made up; `cost` prints GPU ms.

const LevelIds := preload("res://tests/level_ids.gd")

var _out := "user://lift"
var _only: PackedStringArray = []
var _p: Node3D
var _cam: Camera3D
var _l: DreamLift

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7).split(",")
	DirAccess.make_dir_recursive_absolute(_out)
	_run()

func _want(n: String) -> bool:
	return _only.is_empty() or _only.has(n)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _save(n: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(n + ".png"))
	print("saved ", n)

## Through the player's own eyes, HUD and all.
func _look(n: String, from: Vector3, at: Vector3) -> void:
	_p.global_position = from
	var cam := _p.find_children("*", "Camera3D", true, false)[0] as Camera3D
	cam.make_current()
	var d := at - (from + Vector3.UP * 1.6)
	_p.rotation.y = atan2(-d.x, -d.z)
	(cam.get_parent() as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	await _frames(40)
	await _save(n)

func _shoot(n: String, from: Vector3, at: Vector3) -> void:
	_cam.make_current()
	_cam.global_position = from
	_cam.look_at(at)
	await _frames(30)
	await _save(n)

func _until(what: Callable, limit: float) -> void:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _secs(s: float) -> void:
	await _until(func() -> bool: return false, s)

func _cost(n: String) -> void:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	await _frames(60)
	var ms: Array[float] = []
	for i in 90:
		await get_tree().process_frame
		ms.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	ms.sort()
	print("GPU ", n, " %.1f ms" % ms[45])

func _at(v: Vector3) -> Vector3:
	return _l.room.to_global(v)

func _run() -> void:
	seed(3)
	GraphicsSettings.set("tier", 2)
	var lvl: Node = load("res://scenes/levels/level_sublevel.tscn").instantiate()
	add_child(lvl)
	await _frames(20)
	_p = GameState.players()[0]
	(_p.get_node("Damageable") as Damageable).invulnerable = true
	_cam = Camera3D.new()
	_cam.fov = 60.0
	add_child(_cam)
	_l = lvl.get_node("DreamLift")
	GameState.set_state(GameState.State.PLAYING)
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _frames(3)
	var before := _l.cab.to_global(Vector3(2.0, 0.1, 8.0))
	if _want("shaft"):
		await _look("shaft_shut", before, _l.cab.global_position + Vector3.UP * 1.5)
	for t in GameState.level_tasks.duplicate():
		if t["id"] != "lift":
			GameState.complete_task(t["id"])
	await _secs(1.5)
	if _want("cost"):
		_p.global_position = before
		_p.rotation.y = _l.global_rotation.y
		await _cost("before the lift")
	if _want("shaft"):
		await _look("shaft_open", before, _l.cab.global_position + Vector3.UP * 1.5)
	_l.rng.seed = 4
	if _want("cab"):
		await _look("cab_rule", _l.cab.to_global(Vector3(0, 0.1, 2.6)), _l.cab.to_global(Vector3(0, 1.7, -1.6)))
	_p.global_position = _l.cab.global_position + Vector3.UP * 0.1
	_p.rotation.y = _l.global_rotation.y + PI
	await _until(func() -> bool: return _l._swapped, 6.0)
	if _want("cab"):
		await _save("cab_shut")
	await _until(func() -> bool: return _l.state == DreamLift.Is.ROOM, 6.0)
	await _secs(0.9)
	if _want("cab"):
		await _save("cab_open")
	if _want("room"):
		await _look("room_in", _at(Vector3(0, 0.1, -4.4)), _at(Vector3(0, 1.3, 5)))
		await _look("room_west", _at(Vector3(3.4, 0.1, -3.6)), _at(Vector3(-6.0, 1.3, 2.4)))
		await _look("room_east", _at(Vector3(-3.6, 0.1, -3.4)), _at(Vector3(6.0, 1.5, 1.4)))
		await _look("room_back", _at(Vector3(0.6, 0.1, 4.0)), _at(Vector3(0, 1.4, -5)))
	if _want("cost"):
		_p.global_position = _at(Vector3(0, 0.1, -4.4))
		_p.rotation.y = _l.global_rotation.y + PI
		await _cost("in the room")
	if _want("wrong"):
		_p.global_position = _at(Vector3(-5.6, 0.1, -2.6))
		var seen := {}
		for t in _l.room.things:
			if seen.has(t.key):
				continue
			seen[t.key] = true
			for made_up: bool in [false, true]:
				_l.room.dress(t, made_up)
				var c := t.shape.global_position
				var size := (t.shape.shape as BoxShape3D).size
				var out := t.global_basis.z
				var off := maxf(1.5, maxf(size.x, size.y) * 1.25)
				if t.key == "pipe":
					off = 5.0
				elif t.key == "chair" or t.key == "table":
					out = (t.global_basis.z + t.global_basis.x * 0.6).normalized()
				await _shoot("wrong_%s_%d" % [t.key, int(made_up)], c + out * off + Vector3.UP * 0.25, c)
			_l.room.dress(t, false)
	if _want("finale"):
		_l.floor_at = _l.plan.size() - 1
		_l.mistakes = 0
		_l._furnish()
		_l._send(0, false)
		await _look("finale", _at(Vector3(0, 0.1, -4.4)), _at(Vector3(0, 1.4, 5)))
		await _look("finale_east", _at(Vector3(-3.6, 0.1, -3.4)), _at(Vector3(6.0, 1.5, 1.4)))
		await _secs(0.3)
		_l._empty()
		await _secs(0.4)
		_l.room.of("table")[0].hp.apply_damage(10.0, _p)
		await _secs(0.4)
		await _look("answer_wrong", _at(Vector3(1.2, 0.1, -4.0)), _at(Vector3(-1.4, 1.2, 5)))
	print("done")
	get_tree().quit()
