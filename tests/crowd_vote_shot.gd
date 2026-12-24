extends Node3D
## The crowd vote in the real GROK Black-Site, filmed for judging it:
##   godot --path . res://tests/crowd_vote_shot.tscn -- --out=<dir> [--only=rest,ask,won,far,floor,verified,argue,roof,cost]
## `cost` prints GPU ms with the screen there and with it gone, and with the floor alight.

const LevelIds := preload("res://tests/level_ids.gd")

var _out := "user://vote"
var _only: PackedStringArray = []
var _p: Node3D
var _cam: Camera3D
var _v: CrowdVote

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

## The rule `id`, as if they had just voted for it, `at` seconds in.
func _set_rule(id: String, at: float = 0.0) -> void:
	_v._lift()
	_v._rule(id)
	await _secs(at)

func drive(e: EnemyBase, _delta: float) -> void:
	e.velocity = Vector3.ZERO

func _run() -> void:
	seed(3)
	GraphicsSettings.set("tier", 2)
	var lvl: Node = load("res://scenes/levels/level_grok.tscn").instantiate()
	add_child(lvl)
	await _frames(20)
	_p = GameState.players()[0]
	(_p.get_node("Damageable") as Damageable).invulnerable = true
	_cam = Camera3D.new()
	_cam.fov = 60.0
	add_child(_cam)
	_v = lvl.get_node("CrowdVote")
	_v.left = 999.0
	GameState.set_state(GameState.State.PLAYING)
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _frames(3)
	var up := Vector3.UP
	var c := _v.global_position + up * 2.5
	var near := Vector3(-11, 0.05, -17)
	if _want("rest"):
		await _look("rest", near, c)
	_v.ask("gravity", "floor")
	await _secs(2.2)
	if _want("ask"):
		await _look("ask", near, c)
	if _want("far"):
		await _look("far", Vector3(-30, 0.05, -34), c)
	_v.ask("chain", "doxxed")
	_v.votes = [420.0, 160.0]
	if _want("won"):
		await _look("won", near, c)
	if _want("cost"):
		_v.left = 999.0
		await _look("cost_at", near, c)
		await _cost("with the screen")
		_v.visible = false
		await _cost("without")
		_v.visible = true
	await _set_rule("floor", 4.0)
	if _want("floor"):
		await _look("floor", near, c - up * 5.0)
		if _want("cost"):
			_v.left = 999.0
			_v._lava.set_shader_parameter("amount", 1.0)
			await _cost("with the floor alight")
	var kinds := ["android", "brute", "gunner", "warbot", "spider"]
	for i in kinds.size(): # a rank of them, standing still
		var e := LevelBuilder.enemy_scene(kinds[i]).instantiate() as Node3D
		e.position = Vector3(-15.0 + 3.0 * i, 0.2, -9.0)
		e.rotation.y = 0.2
		lvl.add_child(e)
		e.set("driver", self)
	await _frames(10)
	await _set_rule("verified", 0.6)
	if _want("verified"):
		await _look("verified", Vector3(-10, 0.05, -20), Vector3(-9, 2.2, -9))
	await _set_rule("argue", 1.0)
	if _want("argue"):
		await _look("argue", Vector3(-10, 0.05, -20), Vector3(-9, 2.2, -9))
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _set_rule("gravity", 0.4)
	if _want("roof"):
		await _look("roof", _v.global_position + Vector3(4.2, CrowdVote.TALL + 0.4, -4.2), _v.global_position + up * (CrowdVote.TALL + 0.6))
	LevelIds.unload(lvl)
	await _frames(3)
	get_tree().quit()
