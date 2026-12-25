extends Node3D
## Windowed shots of the forge at its three temperatures (Temperature): as it runs, the sea setting
## round a burst bottle, a player on it, plates about to go, the sea spitting, the thermometer.
##   godot --path . res://tests/temperature_shot.tscn -- out=<dir> [only=start,cold,...] [lang=es]

var _out := ""
var _only: PackedStringArray = []
var _player: CharacterBody3D
var _t: Temperature
var _lvl: Node3D
var _cam: Camera3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	_lvl = (load("res://scenes/levels/level_lava_world.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	_player = GameState.primary_player() as CharacterBody3D
	(_player.get("hp") as Damageable).invulnerable = true
	_t = Temperature.now
	_cam = Camera3D.new()
	_cam.fov = 70
	add_child(_cam)
	await _for(2.0)
	_face(_player.global_position, _t.bottles[0].hook.global_position + Vector3(0, -3, 0))
	await _for(0.4)
	await _save("start")
	# The nearest blue one.
	(_t.bottles[0].body.get_node("Damageable") as Damageable).apply_damage(5.0, _player)
	await _for(0.75)
	await _save("setting")
	await _for(1.2)
	await _save("cold")
	_stand(Vector3(-13, 1.2, -6), Vector3(0, 1.0, -12))
	await _for(0.5)
	await _save("on_it")
	_hide_glass()
	_cam.make_current()
	_cam.look_at_from_position(Vector3(-40, 17, -4), Vector3(-6, 0, -14))
	await _for(0.1)
	await _save("above")
	_t.goal = 0.56
	await _until(func() -> bool: return is_equal_approx(_t.value, _t.goal) or _t.value >= 0.55, 3.0)
	await _for(0.7)
	await _save("going")
	_show_glass()
	_cam.clear_current()
	_stand(Vector3(0, 1.7, -14), Vector3(12, 5, -13))
	_t.goal = 2.0
	_t.value = 1.7
	_wake()
	await _for(3.2)
	await _save("hot")
	await _for(1.5)
	await _save("hot2")
	_hide_glass()
	_cam.make_current()
	_cam.look_at_from_position(Vector3(-4, 7, -34), Vector3(9, 5, -13))
	await _for(0.4)
	await _save("gauge")
	print("RESULT PASS")
	get_tree().quit()

func _wake() -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e and e.global_position.distance_to(_player.global_position) < 30.0:
			e.hear(_player.global_position, _player)

func _hide_glass() -> void:
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).offset = Vector2(99999, 0)

func _show_glass() -> void:
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).offset = Vector2.ZERO

func _stand(at: Vector3, to: Vector3) -> void:
	_face(Vector3(at.x * 1.4, at.y, at.z * 1.4), Vector3(to.x * 1.4, to.y, to.z * 1.4))

func _face(at: Vector3, to: Vector3) -> void:
	_player.global_position = at
	_player.velocity = Vector3.ZERO
	var d := to - at
	_player.rotation.y = atan2(-d.x, -d.z)

func _save(n: String) -> void:
	if not _only.is_empty() and not _only.has(n):
		return
	await RenderingServer.frame_post_draw
	if _out != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, n])
	print("SHOT ", n, " t=%.2f up=%d" % [_t.value, _t.plates.filter(func(p: Temperature.Plate) -> bool: return p.state != Temperature.Is.DOWN).size()])

func _for(secs: float) -> void:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		await get_tree().process_frame

func _until(done: Callable, secs: float) -> bool:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		if done.call():
			return true
		await get_tree().process_frame
	return done.call()
