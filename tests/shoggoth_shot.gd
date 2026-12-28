extends Node
## Screenshots of the SHOGGOTH in the GROK level (windowed): masked, hug (its tell), cracked, bare,
## lash (the three lanes lit, cables up), slam (down on them), again (the second one, in the gaps), sweep, train (the next smile on its
## way), dead (run out over the floor), far (from 14 m).
##   godot --path . --resolution 1600x900 res://tests/shoggoth_shot.tscn -- out=<dir> [only=bare,lash]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var only: PackedStringArray = []
var _s: EnemyShoggoth
var _p: CharacterBody3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/shog_%s.png" % [out, n])
	print("shot ", n)

## The robot stands still and does what the picture is of.
func _until_move(t: float) -> void:
	for i in 600:
		if _s._move_t <= t:
			return
		await get_tree().physics_frame

func _run() -> void:
	seed(5)
	var lvl := (load("res://scenes/levels/level_grok.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	_p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	(_p.get("hp") as Damageable).invulnerable = true
	_p.set_physics_process(false)
	var hud := lvl.find_child("HUD", true, false) as CanvasItem
	if hud:
		hud.visible = false
	_p.rotate_y(deg_to_rad(38.0)) # past the lamp post
	_s = (load("res://scenes/enemies/shoggoth.tscn") as PackedScene).instantiate() as EnemyShoggoth
	_s.position = _p.global_position - _p.global_basis.z * 5.0 + Vector3.UP * 0.1
	lvl.add_child(_s)
	_s.look_at(_p.global_position * Vector3(1, 0, 1) + Vector3.UP * _s.global_position.y)
	_s.move_speed = 0.0
	_s._speed_mult = 0.0
	_s._cooldown_mult = 100.0
	_s.target = _p
	_s.set_state(EnemyBase.State.CHASE)
	await _wait(1.0)
	_s._attack_timer = 1000.0
	_s._say("idle", 3.0)
	await _wait(0.4)
	await _snap("masked")
	_s._begin(EnemyShoggoth.Move.HUG)
	await _until_move(0.2)
	await _snap("hug")
	await _wait(1.0)
	_s._mask_hp.apply_damage(55.0, _p)
	await _wait(0.1)
	await _snap("cracked")
	_s._mask_hp.apply_damage(200.0, _p)
	_s._attack_timer = 1000.0
	await _wait(0.45)
	await _snap("bare")
	await _wait(1.6)
	_s._phase_t = 100.0
	_s._begin(EnemyShoggoth.Move.LASH)
	await _until_move(0.15)
	await _snap("lash")
	await _wait(1.0) # writing the picture took longer than the rest of the lash
	_s._begin(EnemyShoggoth.Move.LASH)
	await _until_move(0.0)
	await _wait(0.05)
	await _snap("slam")
	await _wait(1.0)
	_s._begin(EnemyShoggoth.Move.LASH, true) # the second of two, into the gaps
	await _until_move(0.0)
	await _wait(0.05)
	await _snap("again")
	await _wait(1.0)
	_s._begin(EnemyShoggoth.Move.SWEEP)
	await _until_move(0.0)
	for i in 200:
		if _s._swept > 0.4:
			break
		await get_tree().physics_frame
	await _snap("sweep")
	await _wait(1.0)
	_s._train()
	await _wait(1.3)
	await _snap("train")
	await _wait(2.0)
	_s.global_position = _p.global_position - _p.global_basis.z * 14.0 + Vector3.UP * 0.1
	await _wait(0.5)
	await _snap("far")
	_s.global_position = _p.global_position - _p.global_basis.z * 5.0 + Vector3.UP * 0.1
	_s.hp.apply_damage(99999.0, _p, false, null, true)
	await _wait(1.5)
	await _snap("dead")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
