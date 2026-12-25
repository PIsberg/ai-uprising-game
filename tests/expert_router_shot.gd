extends Node3D
## The expert router in the real Mistral Cryo-Core, filmed for judging it:
##   godot --path . res://tests/expert_router_shot.tscn -- --out=<dir> [--only=asleep,tanks,tank,long,reroute,short,statue,open,cost]
## `cost` prints GPU ms with the tanks and their robots there and with them gone, from one spot.

const LevelIds := preload("res://tests/level_ids.gd")

var _out := "user://experts"
var _only: PackedStringArray = []
var _p: Node3D
var _cam: Camera3D
var _r: ExpertRouter
var _gun := ExpertRouter.Reach.LONG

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

func _run() -> void:
	seed(3)
	GraphicsSettings.set("tier", 2)
	var lvl: Node = load("res://scenes/levels/level_mistral.tscn").instantiate()
	add_child(lvl)
	await _frames(20)
	_p = GameState.players()[0]
	(_p.get_node("Damageable") as Damageable).invulnerable = true
	_cam = Camera3D.new()
	_cam.fov = 60.0
	add_child(_cam)
	_r = lvl.get_node("ExpertRouter")
	_r.reads = func() -> int: return _gun
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var up := Vector3.UP
	var c := _r.global_position
	if _want("asleep"):
		await _look("asleep", c + Vector3(-3, 0.05, -11), c + up * 4.0)
	if _want("tanks"):
		await _shoot("tanks", c + Vector3(-9, 5, 1), c + Vector3(6, 1.0, 15))
	if _want("tank"):
		await _look("tank", _r.experts[2].tank.global_position + Vector3(1.5, 0.05, -5.5), _r.experts[2].tank.global_position + up * 2.0)
	if _want("cost"):
		_p.global_position = c + Vector3(-3, 0.05, -11)
		await _look("cost_at", c + Vector3(-3, 0.05, -11), c + up * 2.0)
		await _cost("with the tanks")
		_r.visible = false
		for x in _r.experts:
			x.robot.visible = false
		await _cost("without")
		_r.visible = true
		for x in _r.experts:
			x.robot.visible = true
	GameState.complete_task("pump_a")
	GameState.complete_task("pump_b")
	_p.global_position = c + Vector3(-3, 0.05, -11)
	await _until(func() -> bool: return _r.awake().size() == 2, 4.0)
	await _secs(1.6)
	if _want("long"):
		await _look("long", c + Vector3(-3, 0.05, -11), c + up * 2.5)
	await _secs(ExpertRouter.COOL)
	_gun = ExpertRouter.Reach.SHORT
	await _secs(ExpertRouter.TELL * 0.3)
	if _want("reroute"):
		await _frames(4)
		await _save("reroute")
	await _secs(ExpertRouter.TELL + 1.0)
	if _want("short"):
		await _look("short", c + Vector3(-3, 0.05, -11), c + up * 2.5)
	if _want("statue"):
		for x in _r.experts:
			if x.is_now == ExpertRouter.Is.HELD:
				await _shoot("statue", x.robot.global_position + Vector3(2.6, 1.9, -3.2), x.robot.global_position + up * 1.1)
				break
	while not _r.alive().is_empty():
		await _until(func() -> bool: return not _r.awake().is_empty(), 5.0)
		if _r.awake().is_empty():
			break
		_r.awake()[0].robot.hp.apply_damage(99999.0, null, false, null, true)
		await _secs(0.3)
	if _want("open"):
		await _secs(2.0)
		await _look("open", c + Vector3(-3, 0.05, -11), c + up * 2.5)
	LevelIds.unload(lvl)
	await _frames(3)
	get_tree().quit()
