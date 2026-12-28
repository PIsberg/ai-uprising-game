extends Node
## Screenshots of the RUNAROUND event in a real level (windowed): SPD-13 on its ring, closer after an
## order, further out after a shot, the player in the pool with the robot on its way (seen from the
## side), and the robot standing by them against a robot of the level.
##   godot --path . --resolution 1600x900 res://tests/runaround_shot.tscn -- out=<dir> [level=gpt] [only=ring,order,fear,save,guard]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var level := "gpt"
var only: PackedStringArray = []
var _p: CharacterBody3D
var _r: Runaround
var _cam: Camera3D
var _foe: EnemyBase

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

## The level sends more of its own.
func _calm() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(_r) or e != _r.robot:
			e.queue_free()

func _physics_process(_delta: float) -> void:
	if _p != null and _foe == null:
		_calm()

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/runaround_%s_%s.png" % [out, level, n])
	print("shot ", n)

func _look(at: Vector3) -> void:
	var d := at - (_p.get("camera") as Camera3D).global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _run() -> void:
	var lvl: Node = (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	GameState._event_cd = 1.0e9
	await _wait(2.0)
	_p = GameState.primary_player() as CharacterBody3D
	var hp := _p.get("hp") as Damageable
	for path: String in ["res://scenes/weapons/rifle.tscn", "res://scenes/weapons/shotgun.tscn", "res://scenes/weapons/plasma.tscn"]:
		(_p.get("weapon_holder") as WeaponManager).add_weapon(load(path), false)
	hp.max_health = 9000.0
	hp.current_health = 9000.0
	var world := _p.get_world_3d()
	for at in LevelIds.places(world, _p.global_position, 40):
		if at.distance_to(_p.global_position) > 12.0 and not Runaround.find(world, at, Vector3.FORWARD).is_empty():
			_p.global_position = at + Vector3.UP * 0.1
			break
	_p.rotation.y = 0.0
	await _wait(0.5)
	_r = GameState._event_runaround()
	if _r == null:
		print("no room here")
		get_tree().quit()
		return
	var mid := _r.global_position + Vector3.UP * 1.0
	_look(mid)
	await _wait(3.0)
	_look(mid)
	await _snap("ring")
	_r.order()
	await _wait(1.3)
	_r.order()
	await _wait(1.2)
	await _snap("order")
	_r.laws.pull = 1.0
	_r.laws.push = 2.0
	await _wait(1.6)
	await _snap("fear")
	_r.laws.push = 1.0
	await _wait(1.0)
	var from := _p.global_position
	_p.global_position = _r.global_position + Vector3(0.8, 0.05, 0.5)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.look_at_from_position(from + Vector3.UP * 2.4, mid)
	_cam.make_current()
	await _until(func() -> bool: return _r.ph == Runaround.Ph.SAVE, 5.0)
	await _wait(0.12)
	await _snap("save")
	(_p.get("camera") as Camera3D).make_current()
	await _until(func() -> bool: return _r.ph == Runaround.Ph.GUARD, 12.0)
	_calm()
	_foe = LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
	_foe.position = _p.global_position + (_r.global_position - _p.global_position).normalized() * 9.0 + Vector3.UP * 0.1
	add_child(_foe)
	await _wait(1.4)
	_look(_foe.global_position + Vector3.UP * 1.1)
	hp.apply_damage(20.0, null)
	await get_tree().process_frame
	await get_tree().process_frame
	await _snap("guard")
	get_tree().quit()
