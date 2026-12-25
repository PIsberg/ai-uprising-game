extends Node3D
## Probe: the player walks up a lip no taller than step_height without being stopped by it
## (player.gd, _try_step_up). It lifted the body and left it standing still at the edge, the bump
## having eaten its speed: it slid back down and crept up again, 0.8 s for a 26 cm lip.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/step_lip_probe.tscn

const EDGE := -4.0

var _fail: Array[String] = []
var _p: CharacterBody3D
var _lip: CollisionShape3D

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fail.append(what)

func _ready() -> void:
	_run.call_deferred()

func _box(size: Vector3, at: Vector3) -> CollisionShape3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.position = at
	return cs

func _run() -> void:
	_box(Vector3(40, 1, 60), Vector3(0, -0.5, 0))
	_lip = _box(Vector3(10, 1, 20), Vector3(0, -0.5, EDGE - 10.0))
	_p = load("res://scenes/player/player.tscn").instantiate()
	add_child(_p)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(90) # the gun comes up first, and it slows a walk
	await _walk(0.0, 2.0, true)
	var flat := await _walk(0.0, 2.0, false)
	for h: float in [0.05, 0.15, 0.26, 0.29]:
		var t := await _walk(h, 2.0, false)
		_check(t < flat + 0.12, "a lip of %.0f cm costs a walk %.2f s" % [h * 100.0, t - flat])
	var fast := await _walk(0.0, 2.0, true)
	var t := await _walk(0.26, 2.0, true)
	_check(t < fast + 0.12, "and a sprint %.2f s" % (t - fast))
	var rest := await _walk(0.0, 0.32, false)
	t = await _walk(0.26, 0.32, false)
	_check(t < rest + 0.25, "from standing against it, %.2f s" % (t - rest))
	for h: float in [0.35, 0.4, 0.6]:
		_check(await _walk(h, 2.0, false) > 2.9 and await _walk(h, 2.0, true) > 2.9, "%.0f cm is no lip: that takes a jump" % (h * 100.0))
	Input.action_release("move_forward")
	print("RESULT " + ("PASS" if _fail.is_empty() else "FAIL"))
	get_tree().quit(0 if _fail.is_empty() else 1)

func _wait(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## Seconds from `back` metres before the edge to a metre past it, up on the lip; 3 is never.
func _walk(h: float, back: float, sprint: bool) -> float:
	_lip.get_parent().position.y = -0.5 + h
	_p.global_position = Vector3(0, 0.0, EDGE + back)
	_p.velocity = Vector3.ZERO
	_p.rotation.y = 0.0
	Input.action_press("move_forward") # held from the first walk to the last: two presses are a dash
	if sprint:
		Input.action_press("sprint")
	var n := 0
	while n < 180:
		n += 1
		await get_tree().physics_frame
		if _p.global_position.z < EDGE - 1.0 and _p.global_position.y > h - 0.05:
			break
	Input.action_release("sprint")
	return n / 60.0
