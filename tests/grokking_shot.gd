extends Node
## Screenshots of the GROKKING elite in the GROK level (windowed): row (four androids 9 m away, at
## the start, half way, about to, and understood), near (the last two from 4 m), far (25 m).
##   godot --path . --resolution 1600x900 res://tests/grokking_shot.tscn -- out=<dir>

const LevelIds := preload("res://tests/level_ids.gd")
const ANDROID := preload("res://scenes/enemies/android.tscn")
const AT: Array[float] = [0.08, 0.5, 0.96, 1.0]

var out := "user://"
var _all: Array[EnemyBase] = []
var _p: CharacterBody3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/grok_%s.png" % [out, n])
	print("shot ", n)

## The robots stand `far` away, side by side, each at its place in the run.
func _place(far: float, apart: float) -> void:
	for i in _all.size():
		var e := _all[i]
		e.global_position = _p.global_position - _p.global_basis.z * far + _p.global_basis.x * (i - 1.5) * apart
		e.look_at(_p.global_position * Vector3(1, 0, 1) + Vector3.UP * e.global_position.y)
		if i == 3 and not e.curve.got:
			e.curve._understand()
		elif i < 3:
			e.curve.steps = e.curve.need() * AT[i]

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
	for i in 4:
		var e := ANDROID.instantiate() as EnemyBase
		Elite.apply(e, "grokking")
		lvl.add_child(e)
		e.move_speed = 0.0
		_all.append(e)
	await _wait(0.5)
	for shot: Array in [["row", 9.0, 2.6], ["near", 4.5, 2.2], ["far", 25.0, 4.0]]:
		for i in 40: # held there while the word blinks and the last curve goes up
			for e in _all:
				e._attack_timer = 1000.0
			_place(shot[1], shot[2])
			await get_tree().physics_frame
		await _snap(shot[0])
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
