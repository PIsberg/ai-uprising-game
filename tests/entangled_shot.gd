extends Node3D
## Pictures of the Entangled pairs and THE DEBATE, on GEMINI itself (windowed).
##   godot --path . res://tests/entangled_shot.tscn -- --out=<abs dir> [--only=pair,ghost,jump,duck,spent]

const LevelIds := preload("res://tests/level_ids.gd")

var _out := ""
var _only: PackedStringArray = []
var _cam: Camera3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			_only = a.trim_prefix("--only=").split(",")
	_run.call_deferred()

func _want(what: String) -> bool:
	return _only.is_empty() or what in _only

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(f: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not f.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

## The first of a ring of places `far` m off and `up` m over `at` that sees it.
func _eye(at: Vector3, far: float, up: float) -> Vector3:
	var space := get_world_3d().direct_space_state
	for k in 16:
		var a := TAU * float(k) / 16.0 + 0.4
		var from := at + Vector3(cos(a) * far, up, sin(a) * far)
		var q := PhysicsRayQueryParameters3D.create(at, from + (from - at).normalized() * 0.6, 1)
		if space.intersect_ray(q).is_empty():
			return from
	return at + Vector3(0, far, 0.5)

func _shoot(file: String, from: Vector3, at: Vector3) -> void:
	_cam.global_position = from
	_cam.look_at(at)
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(file + ".png"))
	print("saved ", file)

func _run() -> void:
	seed(3)
	GameState.difficulty = GameState.Difficulty.NORMAL
	var lvl: Node = (load("res://scenes/levels/level_gemini.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(40)
	var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
	var hp := p.get_node("Damageable") as Damageable
	hp.max_health = 1.0e6
	hp.current_health = 1.0e6
	var hud := lvl.get_node_or_null("HUD")
	if hud:
		hud.set("visible", false)
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	p.get_node("Damageable").set("invulnerable", true) # no red screen in the picture
	_cam = Camera3D.new()
	_cam.fov = 72.0
	add_child(_cam)
	_cam.make_current()
	p.set_physics_process(false)
	var pairs := get_tree().get_nodes_in_group("entangled")
	var q := pairs[0] as Entangled
	p.global_position = (q.spots[0] + q.spots[1]) * 0.5 + Vector3(4, 0, 0)
	q.wake()
	await _until(func() -> bool: return q.alive(0) and q.alive(1), 5.0)
	await _ticks(30)
	if _want("pair"):
		var m := (q._at[0] + q._at[1]) * 0.5
		await _shoot("pair", _eye(m + Vector3.UP, 9.0, 2.5), m + Vector3(0, 1, 0))
	if _want("ghost"):
		q.robots[0].hp.apply_damage(9999.0, p)
		await _until(func() -> bool: return q.done() > 0.55, 10.0)
		var g := q._ghost.global_position
		await _shoot("ghost", _eye(g + Vector3.UP, 5.0, 1.6), g + Vector3(0, 1.1, 0))
	GameState.complete_task("shards")
	await _ticks(3)
	GameState.complete_task("survive")
	await _ticks(5)
	var d: TwinDebate = null
	for n in get_tree().get_nodes_in_group("entangled"):
		if n is TwinDebate:
			d = n
	for e in get_tree().get_nodes_in_group("enemy"):
		if e not in d.robots:
			e.queue_free()
	p.global_position = (d.spots[0] + d.spots[1]) * 0.5
	p.set_physics_process(true)
	for beam in [["jump", TwinDebate.KNEE], ["duck", TwinDebate.HEAD]]:
		if not _want(beam[0]):
			continue
		while not await _until(func() -> bool: return d.beat == TwinDebate.Beat.SWING and d.hot() and is_equal_approx(d._high, beam[1]) \
				and d.ahead_of(p.global_position) > 0.35 and d.ahead_of(p.global_position) < 0.75, 60.0):
			pass
		var eye := p.global_position + Vector3(0, 1.65, 0)
		await _shoot(beam[0], eye, d.centre + Vector3(0, 0.9, 0))
		await _shoot(beam[0] + "_wide", _eye(d.centre + Vector3.UP, 11.0, 6.0), d.centre + Vector3(0, 0.5, 0))
	if _want("spent"):
		await _until(func() -> bool: return d.beat == TwinDebate.Beat.SPENT and d._bt > 0.8, 60.0)
		await _shoot("spent", _eye(d.centre + Vector3.UP, 11.0, 5.0), d.centre + Vector3(0, 0.5, 0))
	LevelIds.unload(lvl)
	get_tree().quit()
