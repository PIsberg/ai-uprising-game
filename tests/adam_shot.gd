extends Node
## ADAM in the last minimum (windowed): its fall, coming, open, the ring of a warm restart, in
## the air, ADAM-W, and what a skier sees at speed.
##   godot --path . --resolution 1600x900 res://tests/adam_shot.tscn -- out=<dir> [only=open,ring]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var only: PackedStringArray = []
var _p: CharacterBody3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _look(to: Vector3) -> void:
	var d := to - (_p.global_position + Vector3.UP * 1.6)
	_p.rotation.y = atan2(-d.x, -d.z)
	(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/adam_%s.png" % [out, n])
	print("shot ", n)

func _until(what: Callable, s: float, a: AdamBoss) -> void:
	var t := 0.0
	while t < s and not what.call():
		await get_tree().process_frame
		t += get_process_delta_time()
		_look(a.robot.global_position + Vector3.UP * 1.5)

func _run() -> void:
	seed(4)
	var lvl := (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await get_tree().create_timer(1.5, false).timeout
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	(_p.get("hp") as Damageable).invulnerable = true
	_p.set_physics_process(false)
	var land := LossLandscape.now
	land.out = [true, true]
	_p.global_position = LossSurface.place(302.0, 6.0, 0.1)
	while land.adam == null:
		await get_tree().process_frame
	var a := land.adam
	await _until(func() -> bool: return a.robot.global_position.y < 14.0, 5.0, a)
	await _snap("fall")
	await _until(func() -> bool: return a.ph == AdamBoss.Ph.STEP and not a.is_open and a.robot.global_position.distance_to(_p.global_position) < 11.0, 9.0, a)
	await _snap("coming")
	_p.global_position = LossSurface.place(306.0, -9.0, 0.1)
	await _until(func() -> bool: return a.is_open and a._spent <= 0.0, 5.0, a)
	await _snap("open")
	a.robot.hp.current_health = a.robot.hp.max_health * 0.6
	a.robot.hp.apply_damage(1.0, _p)
	await _until(func() -> bool: return a.ph == AdamBoss.Ph.CROUCH, 6.0, a)
	_p.global_position = LossSurface.place(LossSurface.s_of(a._to) - 11.0, a._to.x + 5.0, 0.1)
	await get_tree().create_timer(0.5, false).timeout
	_look(a._to + Vector3.UP * 2.0)
	await _snap("ring")
	await _until(func() -> bool: return a.ph == AdamBoss.Ph.LEAP and a._t > 0.8, 4.0, a)
	await _snap("leap")
	a.robot.hp.current_health = a.robot.hp.max_health * 0.3
	a.robot.hp.apply_damage(1.0, _p)
	await _until(func() -> bool: return a.size <= AdamBoss.SIZE_W + 0.2 and a.robot.global_position.distance_to(_p.global_position) < 12.0, 22.0, a)
	await _snap("adamw")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
