extends Node3D
## A giant of Lights Out (WarFrame) against a player who does what the probe says: it
## sleeps until woken; it reaches 5 to 15.5 m in front of its rack and no further;
## the spike comes down where the ring stopped, on whoever stayed; walking out of a
## ring that has stopped is enough, also from its middle; the drawn spike lands on
## the ring; it goes home afterwards; a robot in the ring is scrap and counts; the
## two that march flatten what is under their feet and stop where they were told.
## Runs FAST times faster than the clock, with ticks as long as ever.
##   godot --headless --path . --audio-driver Dummy res://tests/war_frame_probe.tscn

const FAST := 6

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _f: WarFrame

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(ph: WarFrame.Phase, limit: float) -> bool:
	for i in int(limit * 60.0):
		if _f.phase == ph:
			return true
		await get_tree().physics_frame
	return false

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health

func _physics_process(_delta: float) -> void:
	Engine.time_scale = FAST # a hit-stop hands back 1.0

func _walk(dir: String, on: bool) -> void:
	if on:
		_p.set("_dtap_act", "")
		Input.action_press(dir)
	else:
		Input.action_release(dir)

func _ready() -> void:
	Engine.physics_ticks_per_second = 60 * FAST
	Engine.max_physics_steps_per_frame = 64
	await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	var was := GameState.difficulty
	GameState.difficulty = 1
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(160, 1, 160)
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.position.y = -0.5
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	_f = WarFrame.new()
	add_child(_f)
	_put(Vector3(0, 0.1, 10))
	await _frames(30)

	print("-- asleep")
	await _frames(180)
	_check(_f.phase == WarFrame.Phase.SLEEP and _hp.current_health == _hp.max_health, "it sleeps while you stand in front of it")
	_f.wake()
	_check(_f.awake(), "the lights wake it")

	print("-- its reach")
	for c: Array in [[Vector3(0, 0, 3), false], [Vector3(0, 0, 7), true], [Vector3(6, 0, 11), true], [Vector3(0, 0, 15), true],
			[Vector3(0, 0, 17), false], [Vector3(10, 0, 5), false], [Vector3(0, 0, -8), false]]:
		_check(_f.can_reach(c[0]) == c[1], "%s: %s" % [c[0], "in reach" if c[1] else "out of reach"])

	print("-- the spike")
	for at: Vector3 in [Vector3(0, 0.1, 8), Vector3(5, 0.1, 11), Vector3(-3, 0.1, 14)]:
		_put(at)
		_f._rest = 0.0
		_check(await _until(WarFrame.Phase.TELL_UP, 4.0), "%s: the leg goes up" % at)
		_check(_f._ring.visible, "and the ring is on the floor")
		var ticks := 0
		var stopped := Vector3.INF
		while _f.phase == WarFrame.Phase.TELL_UP:
			ticks += 1
			if ticks > int(WarFrame.FOLLOW * 60.0) + 1 and not stopped.is_finite():
				stopped = _f._aim
			await get_tree().physics_frame
		_check(absf(ticks / 60.0 - _f.tell_time()) < 0.1, "for %.2f s" % (ticks / 60.0))
		_check(stopped.distance_to(_f._aim) < 0.01, "the ring had stopped before the end")
		_check(await _until(WarFrame.Phase.STUCK, 1.0), "it comes down")
		var i := _f._sk.find_bone("Foot.R")
		var tip: Vector3 = (_f._sk.global_transform * _f._sk.get_bone_global_pose(i)).origin
		_check(Vector2(tip.x - _f._aim.x, tip.z - _f._aim.z).length() < 1.2 and absf(tip.y) < 1.2,
				"the drawn spike is in the ring (%.1f m off, %.1f up)" % [Vector2(tip.x - _f._aim.x, tip.z - _f._aim.z).length(), tip.y])
		_check(_hp.current_health < _hp.max_health, "whoever stood still is hit (%d)" % int(_hp.max_health - _hp.current_health))
		await _until(WarFrame.Phase.STAND, 4.0)

	print("-- out of the ring")
	for dir: String in ["move_left", "move_right", "move_forward", "move_back"]:
		_put(Vector3(0, 0.1, 10))
		_p.rotation.y = 0.0
		_f._rest = 0.0
		await _until(WarFrame.Phase.TELL_UP, 4.0)
		await _frames(int(WarFrame.FOLLOW * 60.0) + 12) # it has stopped, and you take 0.2 s to see it
		_walk(dir, true)
		await _until(WarFrame.Phase.STUCK, 2.0)
		_walk(dir, false)
		_check(_hp.current_health == _hp.max_health, "a walk (%s) from its middle is enough" % dir)
		await _until(WarFrame.Phase.STAND, 4.0)

	print("-- running past")
	for swerve: bool in [false, true]:
		_put(Vector3(-9, 0.1, 11))
		_p.rotation.y = 0.0
		_f._rest = 9.0
		Input.action_press("sprint")
		_walk("move_right", true)
		await _frames(24)
		_f._rest = 0.0
		await _until(WarFrame.Phase.TELL_UP, 1.0)
		await _frames(int(WarFrame.FOLLOW * 60.0) + 12)
		if swerve:
			_walk("move_right", false)
			_walk("move_left", true)
		await _until(WarFrame.Phase.STUCK, 2.0)
		_walk("move_left", false)
		_walk("move_right", false)
		Input.action_release("sprint")
		if swerve:
			_check(_hp.current_health == _hp.max_health, "turn when the ring stops and it misses")
		else:
			_check(_hp.current_health < _hp.max_health, "run straight on and you run under it")
		await _until(WarFrame.Phase.STAND, 4.0)
	_put(Vector3(0, 0.1, 40))
	await _frames(240)
	_check(absf(_f._slide) < 0.4 and absf(_f._yaw) < 0.06, "nobody there: it is back in its rack (%.2f m)" % _f._slide)

	print("-- robots")
	var bot := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
	bot.position = Vector3(1.0, 0, 9)
	add_child(bot)
	await _frames(3)
	bot.process_mode = Node.PROCESS_MODE_DISABLED
	var kills := [0]
	var count := func(kind: String, _at: Vector3) -> void: kills[0] += int(kind == "impact")
	GameState.environmental_kill.connect(count)
	_f._blow(Vector3(0, 0, 9), WarFrame.HIT_R, WarFrame.HIT)
	await _frames(3)
	_check(kills[0] == 1, "one under the spike is scrap, and it counts")
	GameState.environmental_kill.disconnect(count)

	print("-- marching")
	var m := WarFrame.new()
	add_child(m)
	m.global_position = Vector3(30, 0, -20)
	var blows := [0, 0, 0]
	m.struck.connect(func(_at: Vector3, hit: bool) -> void:
		blows[2] += 1
		blows[int(m.global_position.z < -4.0)] += int(hit))
	m.march(12.0, 5.0)
	var t := 0.0
	while m.phase == WarFrame.Phase.MARCH and t < 20.0:
		t += get_physics_process_delta_time() # a hit-stop slows the march as well
		# First under its feet, then 8 m ahead of them.
		_put(m.global_position + Vector3(0, 0.1, 1.5 if m.global_position.z < -4.0 else 8.0))
		await get_tree().physics_frame
	_check(absf(t - 32.0 / 5.0) < 0.6, "32 m at 5 m/s takes %.1f s" % t)
	_check(blows[1] >= 2 and blows[1] >= blows[2] / 2 - 1, "it treads on whoever it catches up with (%d of %d steps)" % [blows[1], blows[2]])
	_check(blows[0] == 0, "and not on whoever keeps ahead")
	_check(absf(m.global_position.z - 12.0) < 0.5, "and stops where it was told")
	GameState.difficulty = was
	for k in ["move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(k)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	print("RESULT PASS" if _fails.is_empty() else "RESULT FAIL (%d)" % _fails.size())
	get_tree().quit(0 if _fails.is_empty() else 1)
