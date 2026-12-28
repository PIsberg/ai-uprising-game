extends Node
## Screenshots of the TEXT TO ROBOT event in a real level (windowed): the first steps, a word
## being typed over, late in the noise with a changed prompt, and what comes out of five prompts.
##   godot --path . --resolution 1600x900 res://tests/text_to_robot_shot.tscn -- out=<dir> [level=desert] [only=early,typed,late,giant,card,glass,friend,desk]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var level := "desert"
var only: PackedStringArray = []
var _p: CharacterBody3D
var _t: TextToRobot
var _at := Vector3.ZERO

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

func _wants(n: String) -> bool:
	return only.is_empty() or only.has(n)

func _snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/prompt_%s_%s.png" % [out, level, n])
	print("shot ", n)

func _look(from: Vector3, to: Vector3) -> void:
	_p.global_position = from
	var cam := _p.get("camera") as Camera3D
	for k in 2:
		var d := to - (from + Vector3.UP * 1.6)
		_p.rotation.y = atan2(-d.x, -d.z)
		(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	cam.reset_physics_interpolation()

func _sweep() -> void:
	for g in ["enemy", "hijacked", "text_to_robot"]:
		for e in get_tree().get_nodes_in_group(g):
			e.remove_from_group(g)
			e.queue_free()

## A prompt that says these, from its first step.
func _prompt(w: Array) -> void:
	var where := {"position": _t.position, "side": _t.side, "high": _t.high}
	_sweep()
	if is_instance_valid(_t):
		_t.queue_free()
	await _wait(0.1)
	_t = TextToRobot.new()
	_t.position = where["position"]
	_t.side = where["side"]
	_t.high = where["high"]
	add_child(_t)
	_look(_at, _t.global_position + Vector3.UP * 3.3)
	await _wait(1.7)
	_t.writer.quiet = 0.0 if w.is_empty() else 1000.0
	for i in w.size():
		_t.words[i].put(w[i])
	_t._changed()
	await _wait(0.5)

func _step(n: int) -> void:
	_t._t = (n + 0.2) * TextToRobot.TIME[_t.tier()] / TextToRobot.STEPS
	await _wait(0.6)

func _out(n: String, w: Array) -> void:
	if not _wants(n):
		return
	await _prompt(w)
	_t._t = 1000.0
	await _wait(2.4)
	if is_instance_valid(_t.robot):
		_t.robot.set_physics_process(false)
		var to := _at - _t.global_position
		to.y = 0.0
		_look(_t.global_position + to.normalized() * 7.0, _t.robot.global_position + Vector3.UP * 1.6)
	await _wait(0.3)
	await _snap(n)

func _run() -> void:
	seed(5)
	var lvl := (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	_p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	(_p.get("hp") as Damageable).max_health = 9000.0
	(_p.get("hp") as Damageable).current_health = 9000.0
	_sweep()
	for k in 40:
		_t = GameState._event_prompt()
		if _t:
			break
		_p.global_position = GameState._event_point_near_player(14.0) + Vector3.UP * 0.5
		await _wait(0.3)
	if _t == null:
		print("no room here")
		get_tree().quit(1)
		return
	_p.set_physics_process(false)
	_at = _p.global_position
	if _wants("early"):
		await _prompt([0, 0, 0, 0])
		await _step(6)
		await _snap("early")
	if _wants("typed"):
		await _prompt([])
		_t.words[0].put(1)
		_t.words[2].put(2)
		_t._t = 4.0
		_t._next = 0.0
		await _wait(0.35)
		await _snap("typed")
	if _wants("late"):
		await _prompt([0, 1, 2, 2])
		await _step(42)
		await _snap("late")
	if _wants("desk"):
		await _prompt([0, 0, 0, 0])
		await _step(20)
		var d := (_at - _t.writer.global_position).normalized()
		_look(_t.writer.global_position + d * 3.4, _t.writer.global_position + Vector3.UP * 1.5)
		_t.writer.say("Do not touch my prompt.")
		await _wait(0.4)
		await _snap("desk")
	await _out("giant", [0, 0, 0, 0])
	await _out("card", [0, 1, 2, 1])
	await _out("glass", [0, 2, 0, 0])
	await _out("friend", [1, 0, 0, 2])
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
