extends Node3D
## The constitution in the real Claude Vault, filmed for judging it:
##   godot --path . res://tests/constitution_shot.tscn -- --out=<dir> [--only=spawn,open,answer,honest,harmless,broken,helpful,carry,cost]
## `cost` prints GPU ms in front of a tablet, with and without it.

const LevelIds := preload("res://tests/level_ids.gd")

var _out := "user://law"
var _only: PackedStringArray = []
var _p: Node3D
var _cam: Camera3D
var _c: Constitution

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

func drive(e: EnemyBase, _delta: float) -> void:
	e.velocity = Vector3.ZERO

func _law(who: String, what: String) -> void:
	_c._lapse()
	_c.state = Constitution.Is.OPEN
	_c._take_count()
	_c.who = who
	_c.what = what
	_c._pass()
	await _secs(0.5)

func _run() -> void:
	seed(3)
	GraphicsSettings.set("tier", 2)
	var lvl: Node = load("res://scenes/levels/level_claude.tscn").instantiate()
	add_child(lvl)
	await _frames(20)
	_p = GameState.players()[0]
	(_p.get_node("Damageable") as Damageable).invulnerable = true
	_cam = Camera3D.new()
	_cam.fov = 60.0
	add_child(_cam)
	_c = lvl.get_node("Constitution")
	GameState.set_state(GameState.State.PLAYING)
	var spawn := _p.global_position
	if _want("spawn"):
		await _look("spawn", spawn, _c.stones[0].global_position + Vector3.UP * 2.0)
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _frames(3)
	var s := _c.stones[0]
	var fore := s.global_basis.z
	var side := s.global_basis.x
	var mid := s.global_position + Vector3.UP * 2.0
	var near := s.global_position + fore * 5.0 + side * 1.0
	if _want("cost"):
		await _look("cost_at", near, mid)
		await _cost("with the tablets")
		for x in _c.stones:
			x.visible = false
		await _cost("without")
		for x in _c.stones:
			x.visible = true
	var there: Array[EnemyBase] = []
	var kinds := ["android", "mech", "android", "brute", "android", "mech"]
	for i in kinds.size(): # some about, standing still, beside the tablet
		var e := LevelBuilder.enemy_scene(kinds[i]).instantiate() as EnemyBase
		e.position = s.global_position + fore * (2.4 + 1.6 * (i % 2)) - side * (4.0 + 2.0 * i)
		lvl.add_child(e)
		e.look_at(near + Vector3.UP * (e.global_position.y - near.y))
		there.append(e)
	await _secs(0.6)
	if _want("open"):
		await _look("open", near, mid)
	if _want("answer"):
		_c._hit(1.0, null, s.words[0])
		await _look("answer", near, mid)
	var wide := s.global_position + fore * 5.5 + side * 3.5
	var at := s.global_position - side * 4.0 + fore * 1.5 + Vector3.UP * 1.9
	await _law("android", "honest")
	if _want("honest"):
		await _look("honest", wide, at)
		await _look("honest_wall", s.global_position - fore * 9.0 - side * 6.0, at)
	await _law("android", "harmless")
	if _want("harmless"):
		await _look("harmless", wide, at)
	if _want("broken"):
		there[0].hp.apply_damage(1.0, _p)
		await _look("broken", wide, at)
	await _law("mech", "helpful")
	if _want("helpful"):
		await _look("helpful", wide, at)
	if _want("carry"):
		for e in get_tree().get_nodes_in_group("enemy"):
			e.queue_free()
		GameState.complete_task("key")
		GameState.complete_task("decrypt")
		await _secs(3.0)
		_c._lapse()
		_c.state = Constitution.Is.OPEN
		_c.who = "sentinel"
		_c.what = "harmless"
		var load_at: Vector3 = (LevelDefs.get_def("claude")["tasks"][3]["pos"] as Vector3) + Vector3(2.0, 0.05, 0)
		await _look("carry_before", load_at, _c.stones[2].global_position + Vector3.UP * 2.0)
		GameState.carrying = true
		await _secs(0.5)
		await _look("carry", load_at, _c.stones[2].global_position + Vector3.UP * 2.0)
		GameState.carrying = false
	LevelIds.unload(lvl)
	await _frames(3)
	get_tree().quit()
