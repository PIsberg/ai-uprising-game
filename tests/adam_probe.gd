extends Node3D
## ADAM (AdamBoss) in its level with a real player. The algorithm: the first step is the rate on
## each axis whatever the distance, the diagonal is the fastest way, and a goal that it passes
## it passes by several steps. The fight: it comes once, after the second minimum; its shell
## stops most of a shot unless it goes astray; it hits once, stops and is no wall to be stuck in;
## a skier who rams it open hurts it, shut is hurt; at 2/3 it leaps into a ring that says where,
## and is open after; at 1/3 it is ADAM-W, small, and its shots meet the small one; its fall
## does the task and is told to the bar.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/adam_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _land: LossLandscape
var _a: AdamBoss

## The level's own robots go as they come: it sends them for a while.
func _physics_process(_delta: float) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not e is EnemyOrb or _a == null:
			e.queue_free()

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(what: Callable, s: float) -> bool:
	for i in int(s * 60.0):
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()

func _others_gone() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e != _a.robot:
			n += int(e is EnemyOrb)
			e.queue_free()
	return n

## It goes for the player from `far` metres up the way, as if it had just begun.
func _come(far: float, s := 326.0) -> void:
	_a.ph = AdamBoss.Ph.STEP
	_a._spent = 0.0
	_a._cd = 0.0
	_a._leap = 100.0
	_a.restart()
	_a.robot.velocity = Vector3.ZERO
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health
	_p.global_position = LossSurface.place(s, 0.0, 0.05)
	_a.robot.global_position = LossSurface.place(s - far, 0.0, 0.05)
	await _frames(12)

## Its legs, when this has them: it stands, and what touches it still does.
func drive(e: EnemyBase, _delta: float) -> void:
	_a._cd -= _delta
	if _a._cd <= 0.0:
		_a._meet(e, _p)

func _shot() -> float:
	var was := _a.robot.hp.current_health
	_a.robot.hp.apply_damage(10.0, _p, false, _p.global_position)
	return (was - _a.robot.hp.current_health) / 10.0

func _maths() -> void:
	print("the algorithm")
	var r := _a.rate
	_a.restart()
	var one := _a.step(Vector2(0, 0), Vector2(400, 0))
	_a.restart()
	var near := _a.step(Vector2(0, 0), Vector2(3, 0))
	_check(absf(one.x - r) < 0.001 and one.is_equal_approx(near), "the first step is the rate, far off or close by", "%.3f, %.3f" % [one.x, near.x])
	_a.restart()
	var both := _a.step(Vector2(0, 0), Vector2(100, 10))
	_check(absf(both.x - r) < 0.001 and absf(both.y - r) < 0.001, "and the same on both axes, however they differ", "%.3f, %.3f" % [both.x, both.y])
	_a.restart()
	var x := Vector2.ZERO
	var goal := Vector2(20, 0)
	var past := 0.0
	var after := 0
	for i in 60:
		var by := _a.step(x, goal)
		x += by
		past = maxf(past, x.x - goal.x)
		after += int(x.x > goal.x and by.x > 0.0)
	_check(past > 4.0 and after >= 5, "what it passes, it passes by a way", "%.1f m, %d more steps" % [past, after])
	_a.restart()

func _ready() -> void:
	seed(5)
	GameState.difficulty = 1
	var lvl := (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	GameState._bounty_cd = 1000.0
	await _frames(20)
	_p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	_hp = _p.get_node("Damageable") as Damageable
	_hp.max_health = 500.0
	_land = LossLandscape.now
	var bars := []
	var on_bar := func(b: Node) -> void: bars.append(b)
	GameState.boss_spawned.connect(on_bar)
	_p.global_position = LossSurface.place(272.0, -27.0, 0.05)
	await _frames(20)
	_check(_land.adam == null, "nobody is there before the second minimum is behind")
	_p.global_position = LossSurface.place(300.0, 0.0, 0.05)
	await _until(func() -> bool: return _land.adam != null, 1.0)
	_a = _land.adam
	_check(_a != null, "over the last rim it comes")
	if _a == null:
		print("RESULT FAIL")
		get_tree().quit(1)
		return
	_check(await _until(func() -> bool: return _a.ph == AdamBoss.Ph.STEP, 4.0), "from above, onto the ground", "%.2f m off it" % absf(_a.robot.global_position.y - _land.surface.ground(_a.robot.global_position.x, _a.robot.global_position.z)))
	_check(bars == [_a] and _a.robot.boss_class() and _a.robot.driver == _a, "one bar, for a boss", str(bars.size()))
	_others_gone()
	_maths()
	print("the fight")
	await _come(20.0)
	_check(not _a.is_open and absf(_shot() - AdamBoss.SHUT) < 0.02, "coming, it is shut")
	var full := _hp.current_health
	_check(await _until(func() -> bool: return _hp.current_health < full, 4.0), "who stands there is hit")
	var lost := full - _hp.current_health
	_check(absf(lost - AdamBoss.HIT[1]) < 1.0 and _a.steps <= 1, "once, and it stands", "%.0f, %d steps" % [lost, _a.steps])
	var clear := 99.0
	for i in 60:
		await get_tree().physics_frame
		clear = minf(clear, ((_a.robot.global_position - _p.global_position) * Vector3(1, 0, 1)).length())
	_check(clear > 1.5, "nobody is inside it", "%.2f m from its middle" % clear)
	await _come(20.0)
	await _until(func() -> bool: return _a.robot.global_position.distance_to(_p.global_position) < 7.0, 4.0)
	_p.global_position = LossSurface.place(326.0, 9.0, 0.05) # a step aside
	full = _hp.current_health
	var open := await _until(func() -> bool: return _a.is_open, 2.0)
	_check(open and absf(_shot() - AdamBoss.OPEN) < 0.02, "whoever steps aside sees it open")
	var from := _a.robot.global_position
	await _frames(20)
	_check(_a.robot.global_position.z < from.z - 1.0 and _hp.current_health == full, "its momentum takes it past", "%.1f m in 0.33 s" % (from.z - _a.robot.global_position.z))
	for is_open: bool in [true, false]:
		await _come(14.0)
		_a.robot.driver = self # it stands
		_a.robot.velocity = Vector3.ZERO
		_a.is_open = is_open
		_a._shell(AdamBoss.OPEN if is_open else AdamBoss.SHUT)
		_p.global_position = LossSurface.place(326.0, 0.0, 0.05)
		_a.robot.global_position = LossSurface.place(316.0, 0.0, 0.0)
		Input.action_press("crouch")
		await _frames(2)
		_p.velocity = Vector3(0, 0, 22.0)
		var was := _a.robot.hp.current_health
		await _until(func() -> bool: return _a.robot.hp.current_health < was, 1.0)
		var bite := was - _a.robot.hp.current_health
		Input.action_release("crouch")
		_a.robot.driver = _a
		if is_open:
			_check(bite > 12.0 * AdamBoss.RAM and _hp.current_health == _hp.max_health, "a skier who rams it open hurts it", "%.0f" % bite)
		else:
			_check(bite == 0.0, "shut, nothing gives", "%.0f" % bite)
	print("the restart")
	await _come(20.0)
	var hp := _a.robot.hp
	hp.current_health = hp.max_health * 0.67
	hp.apply_damage(hp.max_health * 0.05 / hp.soak, _p)
	await _frames(2)
	_check(_a.stage == 2 and _others_gone() == AdamBoss.HELP, "at 2/3 it sends for two SGDs")
	_a._leap = 0.0
	_check(await _until(func() -> bool: return _a.ph == AdamBoss.Ph.CROUCH, 1.0) and _a._ring.visible, "the ring says where")
	var to := _a._to
	_p.global_position = to
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health
	var landed := []
	var on_land := func(at: Vector3) -> void: landed.append(at)
	_a.landed.connect(on_land)
	await _until(func() -> bool: return not landed.is_empty(), 5.0)
	_check(landed.size() == 1 and (landed[0] as Vector3).distance_to(to) < 0.5 and absf(_hp.max_health - _hp.current_health - AdamBoss.HIT[1]) < 1.0, "it lands there, and whoever stayed is hit once", "%.0f" % (_hp.max_health - _hp.current_health))
	await _frames(2)
	_check(_a.is_open and not _a._ring.visible and _a.steps <= 2, "and is open, with its means at nothing")
	_check(await _until(func() -> bool: return not _a.is_open, AdamBoss.SPENT + 1.5), "for a while")
	_a._leap = 0.0
	await _until(func() -> bool: return _a.ph == AdamBoss.Ph.CROUCH, 1.0)
	_p.global_position = LossSurface.place(LossSurface.s_of(_a._to) - 14.0, _a._to.x, 0.05)
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health
	await _until(func() -> bool: return landed.size() == 2, 5.0)
	_check(landed.size() == 2 and _hp.current_health == _hp.max_health, "outside the ring nobody is")
	print("ADAM-W")
	await _come(20.0)
	hp.current_health = hp.max_health * 0.336
	hp.apply_damage(hp.max_health * 0.01 / hp.soak, _p)
	await _frames(2)
	_others_gone()
	_check(_a.stage == 3 and _a.boss_name == "ADAM-W", "at 1/3 its weight decays", _a.boss_name)
	_hp.invulnerable = true
	_hp.max_health = 1.0e6
	_a._look(AdamBoss.DECAY) # all of it at once
	await _frames(3)
	_a.robot.driver = self
	_a.robot.velocity = Vector3.ZERO
	await _frames(3)
	var mid := _a.robot.global_position
	var seen := {}
	for h: float in [1.2, 3.6]:
		var q := PhysicsRayQueryParameters3D.create(mid + Vector3(8, h, 0), mid + Vector3(-8, h, 0), 4 | HitShell.LAYER)
		seen[h] = not HitShell.ray(get_world_3d().direct_space_state, q).is_empty()
	_check(absf(_a.size - AdamBoss.SIZE_W) < 0.01 and seen[1.2] and not seen[3.6], "and a shot over the small one is a miss", str(seen))
	_a.robot.driver = _a
	var died := [0]
	var on_died := func(_s: Node) -> void: died[0] += 1
	_a.hp.died.connect(on_died)
	_check(not GameState.is_task_done("adam"), "the task waits for it")
	hp.apply_damage(1.0e6, _p)
	await _frames(3)
	_check(GameState.is_task_done("adam") and died[0] == 1 and _a.hp.current_health == 0.0, "its fall does the task and empties the bar")
	await _frames(30)
	_check(_land.adam == _a and get_tree().get_nodes_in_group("adam").size() == 1, "and no other comes")
	Engine.time_scale = 1.0
	LevelIds.unload(lvl)
	await _frames(5)
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
