extends Node3D
## Pictures of the DEEP LEARNER in the desert (windowed).
##   godot --path . res://tests/deep_learner_shot.tscn -- --out=<abs dir> [--only=mound,tell,up,over,down,mouth,die,cost]
## `cost` prints the GPU ms of one view with it in the air and with it gone.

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

## The widest piece of open sand near the middle.
func _sand(w: DeepLearner) -> Vector3:
	var best := Vector3.ZERO
	var most := -1
	for x in range(-48, 49, 4):
		for z in range(-48, 49, 4):
			var at := Vector3(x, 0, z)
			if not w.open_at(at):
				continue
			var n := 0
			for k in 12:
				for r: float in [5.0, 10.0, 15.0]:
					n += int(w.open_at(at + Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 12.0) * r))
			if n > most:
				most = n
				best = at
	print("sand: ", best, " ", most, "/36")
	return best

func _run() -> void:
	seed(3)
	GameState.difficulty = GameState.Difficulty.NORMAL
	var lvl: Node = (load("res://scenes/levels/level_desert.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var w := DeepLearner.now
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
	await _ticks(3)
	_p.set_physics_process(false)
	var c := _sand(w)
	_p.global_position = c + Vector3(0, 0.05, 13)
	for i in 5:
		var e := (LevelBuilder.enemy_scene(["android", "gunslinger", "dog", "android", "gunner"][i]) as PackedScene).instantiate() as EnemyBase
		add_child(e)
		e.global_position = c + Vector3(-2.4 + i * 1.3, 0.1, -1.0 + (i % 2) * 1.6)
		e.set_physics_process(false)
	w.global_position = c + Vector3(-15, 0, -7)
	w._go(DeepLearner.Is.ROAM)
	w.hear(c, 60.0, _p)
	w._led_t = 100.0
	await _ticks(38)
	if _want("mound"):
		w.set_physics_process(false)
		await _look("mound", c + Vector3(-5, 0.6, -2))
		await _shoot("mound_near", w.global_position + Vector3(4, 3.0, 7), w.global_position + Vector3(0, 0.3, 0))
		w.set_physics_process(true)
	await _until(func() -> bool: return w.state == DeepLearner.Is.TELL and w._left < 0.35, 5.0)
	if _want("tell"):
		w.set_physics_process(false)
		await _look("tell", c + Vector3(0, 0.8, 0))
		w.set_physics_process(true)
	for shot: Array in [["up", 5.0], ["mouth", 12.5], ["over", 17.0], ["down", 27.0]]:
		await _until(func() -> bool: return w.state == DeepLearner.Is.BREACH and w._run > DeepLearner.DEPTH + float(shot[1]), 5.0)
		if not _want(shot[0]):
			continue
		w.set_physics_process(false)
		await _ticks(2)
		var head := w._parts[0].global_position
		var on := -w._parts[0].global_basis.z
		if shot[0] == "mouth":
			await _shoot("mouth", head + on * 6.5 + Vector3(0, 0.6, 0) + on.cross(Vector3.UP).normalized() * 2.6, head)
		else:
			await _look(shot[0], c + Vector3(0, 3.0, 0))
		if shot[0] == "over":
			var side := (w.land - w.spot).normalized().cross(Vector3.UP)
			await _shoot("side", (w.spot + w.land) * 0.5 + side * 17.0 + Vector3.UP * 3.0, (w.spot + w.land) * 0.5 + Vector3.UP * 3.0)
			if _want("cost"):
				await _cost("with it in the air")
				w._show_body(false)
				await _cost("without")
				w._show_body(true)
		w.set_physics_process(true)
	if _want("die"):
		await _until(func() -> bool: return w.state == DeepLearner.Is.REST, 8.0)
		w._left = 1.0e6
		w.spot = c
		w._breach()
		await _until(func() -> bool: return w._run > DeepLearner.DEPTH + 18.0, 5.0)
		w.hp.apply_damage(1.0e6, _p)
		await _ticks(40)
		await _look("die", c + Vector3(0, 4.0, 0))
	LevelIds.unload(lvl)
	get_tree().quit()
