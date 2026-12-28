extends Node
## Screenshots of the PRISONER'S DILEMMA event in a real level (windowed): the four cells before the
## first bell, one that has been shot, the bell with one that talks, the strips after six bells,
## and the cells open.
##   godot --path . --resolution 1600x900 res://tests/dilemma_shot.tscn -- out=<dir> [level=gpt] [only=cells,told,bell,strips,open]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var level := "gpt"
var only: PackedStringArray = []
var _p: CharacterBody3D
var _d: PrisonersDilemma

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
	get_viewport().get_texture().get_image().save_png("%s/dilemma_%s_%s.png" % [out, level, n])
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
	_look(_p.global_position + f * 10.0 + Vector3.UP * 1.5)
	await _wait(0.4)
	_d = GameState._event_dilemma()
	if _d == null:
		print("no room here")
		get_tree().quit()
		return
	_d.ways = []
	for i in 4:
		_d.cells[i].way = ["tit_for_tat", "hawk", "grudger", "suspicious"][i]
	_d.last = 7
	var mid := (_d.spots[1] + _d.spots[2]) * 0.5 + Vector3.UP * 1.9
	_look(mid)
	await _wait(2.6)
	await _snap("cells")
	_tell(0)
	await _wait(0.15)
	await _snap("told")
	for k in 6:
		await _until(func() -> bool: return _d._t < 0.3, 9.0)
		if k in [0, 1, 4]:
			_tell(1)
		if k == 3:
			_tell(2)
		await _until(func() -> bool: return _d.bell == k + 1, 2.0)
		_look(mid)
		if k == 0:
			await get_tree().process_frame
			await get_tree().process_frame
			await _snap("bell")
	await _wait(0.6)
	_look(mid)
	await _snap("strips")
	await _until(func() -> bool: return _d.ph == PrisonersDilemma.Ph.OVER, 9.0)
	_look(mid)
	await _wait(0.7)
	await _snap("open")
	get_tree().quit()

func _tell(i: int) -> void:
	(_d.cells[i].get_node("Damageable") as Damageable).apply_damage(20.0, _p)
