extends Node3D
## Pictures of a cold front on FROSTBREAK (windowed).
##   godot --path . res://tests/cold_front_shot.tscn -- --out=<abs dir> [--only=map,eye,wall,inside,ice,break,cost]
## `cost` prints the GPU ms of the same view in calm, under the warning and inside the front.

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

func _run() -> void:
	seed(3)
	GameState.difficulty = GameState.Difficulty.NORMAL
	var lvl: Node = (load("res://scenes/levels/level_frostbreak.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var f := ColdFront.now
	_p = GameState.primary_player() as CharacterBody3D
	var hp := _p.get("hp") as Damageable
	hp.invulnerable = true # no red screen in the picture
	_p.set("_god", true)
	GameState.process_mode = Node.PROCESS_MODE_INHERIT
	for sp in get_tree().root.find_children("*", "EnemySpawner", true, false):
		sp.queue_free()
	_cam = Camera3D.new()
	_cam.fov = 74.0
	add_child(_cam)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_p.set_physics_process(false)
	_p.global_position = Vector3(-26, 0.1, 6)
	var kinds := ["hunter", "gunner", "sentinel", "brute", "android", "reaper"]
	var crowd: Array[EnemyBase] = []
	for i in kinds.size():
		var e := (LevelBuilder.enemy_scene(kinds[i]) as PackedScene).instantiate() as EnemyBase
		add_child(e)
		e.global_position = Vector3(-9.0 + i * 2.6, 0.1, 9.5 + (i % 2) * 2.5)
		e.set_physics_process(false) # stand there until it comes
		crowd.append(e)
	await _ticks(10)
	f._left = 1.0e6
	if _want("cost"):
		await _look("calm", Vector3(-12, 1.0, 6))
		await _cost("calm")
	f.call_front(Vector3.RIGHT)
	await _until(func() -> bool: return f._left < 3.4, 10.0)
	if _want("map"):
		await _shoot("map", Vector3(-30, 26, 30), Vector3(0, 0, -2))
	if _want("eye"):
		await _look("eye", Vector3(-12, 0.6, 2))
	if _want("cost"):
		await _cost("warning")
	await _until(func() -> bool: return f.phase == ColdFront.Phase.BLOW and f.edge > -46.0, 10.0)
	if _want("wall"):
		await _look("wall", Vector3(-60, 6.0, 8))
		await _shoot("wall_wide", Vector3(-2, 13, 34), Vector3(-18, 4, 0))
	await _until(func() -> bool: return f.on(_p.global_position) and f.chill_of(_p) > 0.7, 10.0)
	if _want("inside"):
		await _look("inside", Vector3(-12, 1.0, 6))
	if _want("cost"):
		f.set_physics_process(false) # hold it there
		await _cost("inside the front")
		f.set_physics_process(true)
	await _until(func() -> bool: return f.edge - ColdFront.THICK > 3.0, 10.0)
	if _want("ice"):
		await _shoot("ice", Vector3(-2, 2.6, 18.5), Vector3(-2, 1.2, 9))
		await _shoot("ice_near", crowd[1].global_position + Vector3(-1.6, 1.9, 3.2), crowd[1].global_position + Vector3(0, 1.3, 0))
	if _want("break"):
		var e := crowd[4]
		e.hp.apply_damage(9999.0, _p)
		await _ticks(5)
		await _shoot("break", e.global_position + Vector3(-2, 1.8, 5.0), e.global_position + Vector3(0, 1.2, 0))
	print("robots frozen: ", crowd.filter(func(e: Variant) -> bool: return is_instance_valid(e) and e.ice != null).size())
	LevelIds.unload(lvl)
	get_tree().quit()
