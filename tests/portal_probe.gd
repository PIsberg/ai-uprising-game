extends Node3D
## The exit portal with a real player: locked it takes nobody and shoves them back;
## open it takes whoever steps in; and it takes whoever stood in it already when it
## opened, which it did not (The Air Gap's escape ring reaches the portal, and who
## got out in time was left standing in the exit).
##   godot --headless --path . --audio-driver Dummy res://tests/portal_probe.tscn

var _fails := 0
var _p: CharacterBody3D
var _took := 0

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	_fails += int(not ok)

func _wait(s: float) -> void:
	for i in int(ceil(s / 0.25)):
		await get_tree().create_timer(0.25).timeout

func _portal(at: Vector3) -> Portal:
	_took = 0
	GameState.reset_tasks()
	GameState.register_task("t", "a task", 0.0)
	var p := Portal.new()
	add_child(p)
	p.global_position = at
	p.completed.connect(func() -> void: _took += 1)
	return p

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO

func _ready() -> void:
	await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(80, 1, 80)
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.position.y = -0.5
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_put(Vector3(0, 0.1, 20))
	await _wait(0.5)

	print("-- locked")
	var p := _portal(Vector3(0, 1.5, 0))
	await _wait(0.5)
	_put(Vector3(0, 0.1, 1.0))
	await _wait(1.0)
	_check(_took == 0, "it takes nobody")
	_check(_p.global_position.z > 1.4, "and shoves them out (z %.1f)" % _p.global_position.z)

	print("-- opened round somebody")
	_p.set_physics_process(false) # or it is shoved out before the portal opens
	_put(Vector3(0, 0.1, 0.4))
	await _wait(0.5)
	_check(_took == 0, "still locked, still nobody")
	GameState.complete_task("t")
	await _wait(1.5)
	_p.set_physics_process(true)
	_check(p._locked == false, "it opens")
	_check(_took == 1, "and takes who is standing in it (%d)" % _took)
	p.queue_free()

	print("-- open")
	GameState.set_state(GameState.State.PLAYING)
	_put(Vector3(0, 0.1, 20))
	p = _portal(Vector3(0, 1.5, 0))
	GameState.complete_task("t")
	await _wait(1.0)
	_check(_took == 0 and not p._locked, "nobody near it, nobody taken")
	_put(Vector3(0, 0.1, 0.8))
	await _wait(1.0)
	_check(_took == 1, "a step in is one way out, once (%d)" % _took)
	print("RESULT PASS" if _fails == 0 else "RESULT FAIL (%d)" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)
