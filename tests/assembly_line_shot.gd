extends Node3D
## LINE 04 in the real Assembly, filmed for judging it:
##   godot --path . res://tests/assembly_line_shot.tscn -- --out=<dir> [--only=entry,yard,legs,guns,face,drop,crate,shed,broken,cost]
## `cost` prints GPU ms with the line running and with it gone, from one spot.

const LevelIds := preload("res://tests/level_ids.gd")

var _out := "user://line"
var _only: PackedStringArray = []
var _p: Node3D
var _cam: Camera3D
var _line: AssemblyLine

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

func _hold(on: bool) -> void:
	_line.set_physics_process(not on)

func _until(what: Callable, limit: float) -> void:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _working(i: int) -> bool:
	for h: AssemblyLine.Hook in _line.hooks:
		if h.next == i and h.work > 0.0 and h.work < AssemblyLine.WORK * 0.5:
			return true
	return false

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

func _run() -> void:
	seed(3)
	GraphicsSettings.set("tier", 2)
	var lvl: Node = load("res://scenes/levels/level_assembly.tscn").instantiate()
	add_child(lvl)
	await _frames(20)
	_p = GameState.players()[0]
	(_p.get_node("Damageable") as Damageable).invulnerable = true
	_cam = Camera3D.new()
	_cam.fov = 60.0
	add_child(_cam)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	_line = AssemblyLine.now
	_line.every = 4.5
	_line.most = 5
	var mid := _line.point(_line.length() * 0.5)
	var up := Vector3.UP
	_p.global_position = Vector3(-12, 0.05, -41)
	await _until(func() -> bool: return _line.hooks.size() >= 3 and _line.hooks[0].next == 2 and _line.hooks[0].at > _line.length() * 0.6, 40.0)
	_hold(true)
	if _want("entry"):
		await _look("entry", Vector3(-12, 0.05, -41), _line.to_at + up * 4.5 + Vector3(6, 0, 0))
	if _want("yard"):
		await _look("yard", Vector3(12, 0.05, -14), mid + up * 4.0)
	if _want("cost"):
		await _cost("with the line")
		_line.visible = false
		for h: AssemblyLine.Hook in _line.hooks:
			h.robot.visible = false
		await _cost("without")
		_line.visible = true
		for h: AssemblyLine.Hook in _line.hooks:
			h.robot.visible = true
	_hold(false)
	for i in 3:
		if _want(["legs", "guns", "face"][i]):
			await _until(_working.bind(i), 25.0)
			_hold(true)
			var at := _line.point(_line.length() * float(AssemblyLine.AT[i]))
			await _shoot(["legs", "guns", "face"][i], at + _line.front() * 8.5 + Vector3(-3.0, 3.6, 0), at + up * 5.6)
			_hold(false)
	if _want("shed"):
		await _until(func() -> bool: return _line.hooks.any(func(h: AssemblyLine.Hook) -> bool: return h.robot != null and h.next == 3 and h.parts.size() == 5), 30.0)
		var hook: AssemblyLine.Hook = _line.hooks.filter(func(h: AssemblyLine.Hook) -> bool: return h.robot != null and h.next == 3 and h.parts.size() == 5)[0]
		for part: String in ["face", "gun_l", "leg_r"]:
			(hook.parts[part] as AssemblyLine.Part).hp.apply_damage(99.0, _p)
		for i in 14:
			await get_tree().physics_frame
		_hold(true)
		get_tree().paused = true
		process_mode = Node.PROCESS_MODE_ALWAYS
		await _shoot("shed", hook.robot.global_position + _line.front() * 6.5 + Vector3(-2.0, 0.5, 0), hook.robot.global_position + up * 0.4)
		get_tree().paused = false
		_hold(false)
	if _want("crate"):
		await _until(func() -> bool: return _line.hooks.any(func(h: AssemblyLine.Hook) -> bool: return h.robot != null and h.next == 2 and h.parts.size() == 4), 30.0)
		var hook: AssemblyLine.Hook = _line.hooks.filter(func(h: AssemblyLine.Hook) -> bool: return h.robot != null and h.next == 2 and h.parts.size() == 4)[0]
		for part: String in ["leg_l", "leg_r"]:
			(hook.parts[part] as AssemblyLine.Part).hp.apply_damage(99.0, _p)
		var r := hook.robot
		await _until(func() -> bool: return r.driver == null and r.is_on_floor(), 20.0)
		await _frames(90)
		await _shoot("crate", r.global_position + Vector3(-3.0, 1.9, 4.6), r.global_position + up * 1.0)
	if _want("broken"):
		_line.machines[1].hp.apply_damage(9999.0, _p)
		await _frames(100)
		var at := _line.point(_line.length() * 0.48)
		await _shoot("broken", at + _line.front() * 10.0 + Vector3(-5.0, 3.0, 0), at + up * 6.4)
	LevelIds.unload(lvl)
	await _frames(5)
	get_tree().quit()
