extends Node3D
## Pictures of the arcade that runs on its music (windowed).
##   godot --path . res://tests/groove_shot.tscn -- --out=<abs dir> [--only=floor,beat,run,break,drop,cost]
## `cost` prints the GPU ms of the same view with the record on the floor and without.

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

## Waits until `part` of the way from one beat to the next, in the bars before the break.
func _at(part: float) -> void:
	await _until(func() -> bool: return absf(fposmod(Groove.now.beats, 1.0) - part) < 0.06, 3.0)

func _run() -> void:
	seed(3)
	GameState.difficulty = GameState.Difficulty.NORMAL
	var lvl: Node = (load("res://scenes/levels/level_neon.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var g := Groove.now
	g.follow = false
	_p = GameState.primary_player() as CharacterBody3D
	var hp := _p.get("hp") as Damageable
	hp.invulnerable = true # no red screen in the picture
	_p.set("_god", true)
	for sp in get_tree().root.find_children("*", "EnemySpawner", true, false):
		sp.queue_free()
	_cam = Camera3D.new()
	_cam.fov = 74.0
	add_child(_cam)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_p.set_physics_process(false)
	_p.global_position = Vector3(2, 0.1, 31)
	var kinds := ["gunslinger", "gunslinger", "server", "moe", "gunslinger", "android", "gunslinger", "sniper"]
	var crowd: Array[EnemyBase] = []
	for i in kinds.size():
		var e := (LevelBuilder.enemy_scene(kinds[i]) as PackedScene).instantiate() as EnemyBase
		add_child(e)
		e.global_position = Vector3(-7.0 + i * 2.4, 0.1, 19.5 + (i % 2) * 2.5)
		e.look_at(Vector3(_p.global_position.x, e.global_position.y, _p.global_position.z))
		crowd.append(e)
	await _ticks(4)
	for e in crowd:
		e.move_speed = 0.0 # they stay where the picture wants them
		e.set_state(EnemyBase.State.ATTACK if e.attack_range > 8.0 else EnemyBase.State.IDLE)
	await _ticks(6)
	g.beats = 16.0
	var mid := Vector3(1, 1.2, 20)
	if _want("floor"):
		await _at(0.1)
		await _shoot("floor", Vector3(-10, 5.2, 36), Vector3(3, 0, 12))
	if _want("cost"):
		await _look("cost", mid)
		await _cost("with the record")
		(g.get_node("Record") as Node3D).visible = false
		await _cost("without")
		(g.get_node("Record") as Node3D).visible = true
	if _want("beat"):
		await _at(0.6)
		await _look("beat", mid)
	if _want("run"):
		g.beats = 19.9
		for i in 3:
			await _at(0.02)
			g.judge(_p)
			await _ticks(8)
		await _at(0.02)
		g.judge(_p)
		await _look("run", mid)
	g.beats = 27.9
	await _until(func() -> bool: return g.to_drop() < 2.6, 5.0)
	if _want("break"):
		await _look("break", mid)
		await _shoot("dance", Vector3(-7, 2.4, 27), Vector3(1.5, 1.3, 20))
	await _until(func() -> bool: return not g.resting, 5.0)
	await _ticks(3)
	if _want("drop"):
		await _look("drop", mid)
	LevelIds.unload(lvl)
	get_tree().quit()
