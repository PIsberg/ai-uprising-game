extends Node
## Screenshots of the DROPOUT event in a real level (windowed): the first mask blinking, a mask that
## holds with its lines, the gun in hand off, damage running along the lines, one robot that is off
## from near by.
##   godot --path . --resolution 1600x900 res://tests/dropout_shot.tscn -- out=<dir> [level=gpt] [only=first,mask,off,pass,ghost]

const LevelIds := preload("res://tests/level_ids.gd")
const KINDS := ["android", "drone", "gunner", "dog", "android", "raptor", "mech", "drone"]

var out := "user://"
var level := "gpt"
var only: PackedStringArray = []
var _p: CharacterBody3D
var _d: Dropout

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
	get_viewport().get_texture().get_image().save_png("%s/dropout_%s_%s.png" % [out, level, n])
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
	(_p.get("hp") as Damageable).max_health = 9000.0
	(_p.get("hp") as Damageable).current_health = 9000.0
	var wm := _p.get("weapon_holder") as WeaponManager
	for path: String in ["res://scenes/weapons/rifle.tscn", "res://scenes/weapons/shotgun.tscn", "res://scenes/weapons/plasma.tscn"]:
		wm.add_weapon(load(path), false)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for at in LevelIds.places(_p.get_world_3d(), _p.global_position, 40):
		if at.distance_to(_p.global_position) > 12.0:
			_p.global_position = at + Vector3.UP * 0.1
			break
	await _wait(0.5)
	var f := Vector3.FORWARD
	for i in 24: # the way with the most room
		var v := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
		var q := PhysicsRayQueryParameters3D.create(_p.global_position + Vector3.UP, _p.global_position + Vector3.UP + v * 16.0, 1)
		if _p.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			f = v
			break
	for i in KINDS.size():
		var e := LevelBuilder.enemy_scene(KINDS[i]).instantiate() as EnemyBase
		e.position = _p.global_position + f.rotated(Vector3.UP, lerpf(-0.55, 0.55, float(i % 4) / 3.0)) * (9.0 + 5.0 * int(i / 4.0))
		add_child(e)
	_look(_p.global_position + f * 12.0 + Vector3.UP * 1.2)
	await _wait(0.4)
	_d = GameState._event_dropout()
	_d.rng.seed = 3
	await _wait(1.0)
	await _snap("first")
	await _until(func() -> bool: return _d.mask == 1, 5.0)
	await _wait(0.3)
	await _snap("off")
	for i in wm.weapons.size():
		if not wm.weapons[i].dropped:
			wm._equip(i)
			break
	await _wait(0.7)
	_look(_p.global_position + f * 12.0 + Vector3.UP * 1.2)
	await _snap("mask")
	for e in _d._units:
		if is_instance_valid(e) and not _d.joined(e).is_empty():
			_look(e.global_position + Vector3.UP)
			e.hp.apply_damage(20.0, _p)
			break
	await _wait(0.05)
	await _snap("pass")
	for id: int in _d.out:
		var r := (_d.out[id] as Dropout.Gone).robot
		var to := (_p.global_position - r.global_position) * Vector3(1, 0, 1)
		_p.global_position = r.global_position + to.normalized() * 3.4
		await get_tree().physics_frame
		_look(r.global_position + Vector3.UP * 1.2)
		await _wait(0.1)
		await _snap("ghost")
		break
	get_tree().quit()
