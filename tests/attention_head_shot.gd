extends Node3D
## Pictures of the ATTENTION HEAD over the Hollow (windowed).
##   godot --path . res://tests/attention_head_shot.tscn -- --out=<abs dir> [--only=shut,opening,look,shade,burn,near,cost]
## `cost` prints the GPU ms of one view with it shut and with it looking.

const LevelIds := preload("res://tests/level_ids.gd")

var _out := ""
var _only: PackedStringArray = []
var _cam: Camera3D
var _p: CharacterBody3D
var _huds: Array = []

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

func _grab(file: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
		if not _shown:
			_hud(false)
	get_viewport().get_texture().get_image().save_png(_out.path_join(file + ".png"))
	print("saved ", file)

var _shown := true
func _hud(on: bool) -> void:
	_shown = on
	for h in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if not _huds.has(h) and (h as CanvasLayer).visible:
			_huds.append(h)
	for h in _huds:
		if is_instance_valid(h):
			h.visible = on

func _shoot(file: String, from: Vector3, at: Vector3) -> void:
	_cam.make_current()
	_hud(false)
	_cam.global_position = from
	_cam.look_at(at)
	await _grab(file)

## Median GPU ms of the next 30 frames.
func _cost(what: String) -> void:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var ms: Array[float] = []
	for i in 34:
		await RenderingServer.frame_post_draw
		if i >= 4:
			ms.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	ms.sort()
	print("GPU %s %.1f ms" % [what, ms[ms.size() / 2]])

## Through the player's own eyes, HUD and all.
func _look(file: String, at: Vector3) -> void:
	_hud(true)
	var cam := _p.get("camera") as Camera3D
	cam.make_current()
	var to := at - cam.global_position
	_p.rotation.y = atan2(-to.x, -to.z)
	cam.rotation = Vector3(asin(to.normalized().y), 0, 0)
	await _grab(file)

## Auto-exposure takes a second or two to settle on the new light.
func _wait_eyes() -> void:
	for i in 90:
		await get_tree().process_frame

func _run() -> void:
	seed(3)
	GameState.difficulty = GameState.Difficulty.NORMAL
	var lvl: Node = (load("res://scenes/levels/level_alien.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var w := AttentionHead.now
	_p = GameState.primary_player() as CharacterBody3D
	var hp := _p.get("hp") as Damageable
	hp.invulnerable = true
	_p.set("_god", true)
	for sp in get_tree().root.find_children("*", "EnemySpawner", true, false):
		sp.queue_free()
	_cam = Camera3D.new()
	_cam.fov = 74.0
	add_child(_cam)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _ticks(3)
	_p.set_physics_process(false)
	var on := w.heading.normalized()
	_p.global_position = Vector3(-28, 0.05, -26)
	var ahead := _p.global_position + on * 11.0
	var ahead_eye := _p.global_position + w._to * 60.0
	var them: Array[EnemyBase] = []
	for i in 4:
		var e := (LevelBuilder.enemy_scene(["android", "gunner", "android", "gunslinger"][i]) as PackedScene).instantiate() as EnemyBase
		add_child(e)
		e.global_position = ahead + on.cross(Vector3.UP) * (-4.5 + i * 3.0) + Vector3.UP * 0.1
		e.set_physics_process(false)
		them.append(e)
	w._left = 1.0e6
	if _want("shut"):
		await _look("shut", _p.global_position + on * 30.0 + Vector3.UP * 6.0)
	w._left = w.warn - 0.01
	await _until(func() -> bool: return w.state == AttentionHead.Is.OPENING and w._left < 1.2, 5.0)
	if _want("opening"):
		w.set_physics_process(false)
		w.set_process(false)
		await _look("opening", _p.global_position + on * 30.0 + Vector3.UP * 6.0)
		w.set_physics_process(true)
		w.set_process(true)
	await _until(w.looking, 5.0)
	await _ticks(40)
	w.set_physics_process(false)
	if _want("look"):
		await _wait_eyes()
		await _look("look", _p.global_position + on * 30.0 + Vector3.UP * 6.0)
		await _look("floor", ahead + Vector3.UP * 0.8)
	if _want("near"):
		_cam.fov = 26.0
		await _shoot("near", _p.global_position + Vector3.UP * 1.6, ahead_eye)
		_cam.fov = 74.0
	if _want("cost"):
		await _look("cost", ahead)
		await _cost("looking")
		w.set_physics_process(true)
		w._shut(1.0e6)
		await _ticks(120)
		await _cost("shut")
		w._start()
		await _ticks(60)
		w.set_physics_process(false)
	if _want("burn"):
		w.set_physics_process(true)
		them[1].set_physics_process(true)
		them[1].launch(Vector3(1.5, 6.5, 0), 0.8)
		await _until(func() -> bool: return them[1].hp.current_health < them[1].hp.max_health, 3.0)
		w.set_physics_process(false)
		await _ticks(3)
		await _look("burn", ahead + Vector3.UP * 5.0)
	if _want("shade"):
		# The near side of a monolith (the def's (9, 2, 2), on the scaled ground).
		var stone := Vector3(9, 0, 2) * 1.4
		_p.global_position = stone + Vector3.UP * 0.05 - on * 4.0
		w.set_physics_process(true)
		await _ticks(12)
		w.set_physics_process(false)
		await _look("shade", stone + on.cross(Vector3.UP) * 7.0 + Vector3.UP)
		await _shoot("shade_far", stone - on * 17.0 + on.cross(Vector3.UP) * 8.0 + Vector3.UP * 10.0, stone - on * 2.0)
	LevelIds.unload(lvl)
	get_tree().quit()
