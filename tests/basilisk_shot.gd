extends Node
## Screenshots of the ROKO'S BASILISK event in a real level (windowed): sliding in from the side as
## an idea, looked at when a third and when nearly real, real and circling, reared up with its line
## on the floor, striking, its mouth open afterwards.
##   godot --path . --resolution 1600x900 res://tests/basilisk_shot.tscn -- out=<dir> [level=desert] [only=side,third,nearly,real,rear,strike,rest]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var level := "desert"
var only: PackedStringArray = []
var _p: CharacterBody3D
var _b: Basilisk

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("level="):
			level = a.substr(6)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _until(what: Callable, s: float) -> void:
	for i in int(s * 60.0):
		if what.call():
			return
		await get_tree().physics_frame

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/basilisk_%s_%s.png" % [out, level, n])
	print("shot ", n)

## Turns the player so that it is `off` degrees to the side of the middle of the view.
func _turn(off: float) -> void:
	var cam := _p.get("camera") as Camera3D
	var d := _b.global_position - cam.global_position
	_p.rotation.y = atan2(-d.x, -d.z) + deg_to_rad(off)
	(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length()) * (1.0 if absf(off) < 20.0 else 0.3)

func _hold(off: float, s: float) -> void:
	for i in int(s * 60.0):
		_turn(off)
		await get_tree().physics_frame

func _run() -> void:
	var lvl: Node = (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	GameState._event_cd = 1.0e9
	await _wait(2.0)
	_p = GameState.primary_player() as CharacterBody3D
	(_p.get("hp") as Damageable).max_health = 9000.0
	(_p.get("hp") as Damageable).current_health = 9000.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if (e as Node3D).global_position.distance_to(_p.global_position) > 30.0:
			e.queue_free()
	for at in LevelIds.places(_p.get_world_3d(), _p.global_position, 40): # somewhere with air round it
		if at.distance_to(_p.global_position) > 12.0:
			_p.global_position = at + Vector3.UP * 0.1
			break
	await _wait(0.6)
	_b = GameState._event_basilisk()
	_b.rng.seed = 5
	await _until(func() -> bool: return _b.here, 4.0)
	await _hold(34.0, 1.3)
	await _snap("side")
	_b._t = 9.0
	_b.real = 0.33
	await _hold(6.0, 0.7)
	await _snap("third")
	_b.real = 0.8
	await _hold(3.0, 0.3)
	await _snap("nearly")
	_b._t = 9.0
	await _hold(3.0, 1.2)
	_b.real = 1.0
	await _until(func() -> bool: return _b.state == Basilisk.Is.REAL, 1.0)
	await _hold(4.0, 1.2)
	await _snap("real")
	await _until(func() -> bool:
		_turn(-6.0)
		return _b.move == Basilisk.Move.REAR and _b._move_t < 0.3, 8.0)
	await _snap("rear")
	await _until(func() -> bool:
		return _b.move == Basilisk.Move.STRIKE, 2.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _snap("strike")
	await _until(func() -> bool: return _b.move == Basilisk.Move.REST, 2.0)
	await _hold(5.0, 0.3)
	await _snap("rest")
	get_tree().quit()
