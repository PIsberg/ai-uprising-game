extends Node3D
## GROKKING elite (Elite "grokking" -> GrokCurve) on a bare floor with a player stand-in: it is a
## kind like the others, with a hint, at home in GROK, only on robots that aim, and what the AI
## Director sends to somebody who never stands still. Its steps go by only while it sees a player, FIRING times as fast while one shoots.
## Until then its shots go wide and its hits count LAME; then a round aimed at somebody who walks
## on meets them, at two speeds of walking, and one who turns round is missed. An EMP wipes it,
## before and after; a hijack and a robot that is taken out of the fight hold the clock. The plot
## goes with it. Last, a real android fires at a stand-in that walks to and fro.
##   godot --headless --path . --audio-driver Dummy res://tests/grokking_probe.tscn

const ANDROID := preload("res://scenes/enemies/android.tscn")
const GUNNER := preload("res://scenes/enemies/gunner.tscn") # whose rounds take their time

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _walk := Vector3.ZERO

func _check(ok: bool, what: String, more: Variant = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = at
	add_child(body)
	return body

func _physics_process(delta: float) -> void:
	if _p != null:
		_p.velocity = _walk
		_p.global_position += _walk * delta

## An android at the origin with the player 10 m in front of it, that stands where it is.
func _elite(kind := "grokking", scene := ANDROID) -> EnemyBase:
	for old in get_tree().get_nodes_in_group("enemy"): # a hijacked one is in it too
		old.free()
	_walk = Vector3.ZERO
	_p.global_position = Vector3(0, 0, -10)
	var e := scene.instantiate() as EnemyBase
	if kind != "":
		Elite.apply(e, kind)
	add_child(e)
	e.global_position = Vector3(0, 0.02, 0)
	await _ticks(3)
	e._see_cache.clear() # the first robot looks before the physics have the player, and believes it for 80 ms
	e._attack_timer = 1000.0
	e.move_speed = 0.0
	e.target = _p
	e.set_state(EnemyBase.State.CHASE)
	return e

## It keeps looking: what it saw lasts 80 ms of real time, in which a fast run plays 3 s.
func _watch(e: EnemyBase, secs: float, fires := false) -> void:
	for i in int(secs * 60.0):
		e._see_cache.clear()
		e._attack_timer = 1000.0
		if fires and i % 12 == 0:
			GameState.register_shot()
		await get_tree().physics_frame

## How far from the middle of the player's chest its shots pass when they get there, on average
## over `n`, if the player walks on like `goes` until then.
func _off(e: EnemyBase, goes: Vector3, n := 60, then := Vector3.INF) -> float:
	var sum := 0.0
	_p.velocity = goes
	var from := e.muzzle.global_position
	var chest := _p.global_position + Vector3.UP
	var speed: float = e.get("proj_speed")
	for i in n:
		var dir := e.scatter_aim((chest - from).normalized())
		var far := from.distance_to(chest)
		var there := chest + (goes if then == Vector3.INF else then) * far / speed
		sum += (there - from).cross(dir).length()
	_p.velocity = Vector3.ZERO
	return sum / n

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	seed(7)
	GameState.difficulty = 1
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(120, 1, 120), Vector3(0, -0.5, 0))
	_p = CharacterBody3D.new()
	_p.add_to_group("player")
	_p.collision_layer = 2
	var cs := CollisionShape3D.new()
	cs.shape = CapsuleShape3D.new()
	cs.position.y = 1.0
	_p.add_child(cs)
	_hp = Damageable.new()
	_hp.name = "Damageable"
	_hp.max_health = 100000.0
	_p.add_child(_hp)
	add_child(_p)
	_hp.current_health = 100000.0

	print("-- one of the elites")
	_check(Elite.KINDS.has("grokking") and String(GameState.ELITE_HINTS.get("grokking", "")) != "", "it is a kind, with a hint")
	_check(AIDirector._counter_for(0.3, 0.1, 0.5, 0.9, 0.4) == "grokking", "somebody who never stands still gets it", AIDirector._counter_for(0.3, 0.1, 0.5, 0.9, 0.4))
	_check(AIDirector._counter_for(0.7, 0.1, 0.5, 0.9, 0.4) == "warden", "but not somebody who hits everything as well")
	for lang: String in ["es", "fr", "de", "pt"]:
		TranslationServer.set_locale(lang)
		_check(tr(GameState.ELITE_HINTS["grokking"]) != GameState.ELITE_HINTS["grokking"], "the hint speaks " + lang)
	TranslationServer.set_locale("en")
	var e := await _elite()
	var c := e.curve as GrokCurve
	_check(c != null and c.sees(), "it carries its curve, and sees the player")
	var plain := await _elite("")
	_check(plain.curve == null and is_equal_approx(plain.harm(), 1.0), "another robot has none")

	var spider := (load("res://scenes/enemies/spider.tscn") as PackedScene).instantiate() as EnemyBase
	Elite.apply(spider, "grokking")
	_check(spider.elite == "swift", "a robot that does not aim gets another affix", spider.elite)
	spider.free()
	var was_at := GameState.current_level_path
	var home := {}
	for id: String in ["grok", "titan"]:
		GameState.current_level_path = "res://scenes/levels/level_%s.tscn" % id
		var n := 0
		for i in 300:
			var one := ANDROID.instantiate() as EnemyBase
			Elite.maybe_apply(one, 1.0)
			n += 1 if one.elite == "grokking" else 0
			one.free()
		home[id] = n / 300.0
	GameState.current_level_path = was_at
	_check(home["grok"] > 0.42 and home["titan"] < 0.3 and home["titan"] > 0.03, "half of them in GROK, some elsewhere", home)

	print("-- its steps")
	e = await _elite()
	c = e.curve
	var was := c.steps
	await _watch(e, 2.0)
	var idle := c.steps - was
	_check(absf(idle - 2.0) < 0.1, "one a second while it sees you", idle)
	was = c.steps
	await _watch(e, 2.0, true)
	_check(absf((c.steps - was) / idle - GrokCurve.FIRING) < 0.25, "and %d while somebody shoots" % int(GrokCurve.FIRING), c.steps - was)
	await _watch(e, 0.6)
	var wall := _box(Vector3(8, 4, 0.4), Vector3(0, 2, -5))
	await _watch(e, 0.2)
	was = c.steps
	await _watch(e, 1.5)
	_check(c.steps == was, "none with a wall between you", c.steps - was)
	wall.free()
	await _watch(e, 0.5)
	_check(c.steps > was, "and on it goes")
	e.phase_out()
	was = c.steps
	await _watch(e, 1.0)
	_check(c.steps == was, "none while it is taken out of the fight")
	e.phase_in(0.1)
	await _ticks(20)

	print("-- by heart")
	e = await _elite("grokking", GUNNER)
	c = e.curve
	var wide := _off(e, Vector3.ZERO)
	_check(wide > 1.1, "its shots go wide of somebody who stands there", "%.2f m" % wide)
	_check(is_equal_approx(e.harm(), GrokCurve.LAME), "and count for half", e.harm())
	_check(not c.got and c._word.text.begins_with("TEST") and not c._word.text.contains("100"), "the plot says so", c._word.text)

	print("-- understood")
	c.steps = c.need() - 0.5
	var rang := [0]
	c.understood.connect(func() -> void: rang[0] += 1)
	await _watch(e, 1.0)
	_check(c.got and rang[0] == 1 and c._word.text.contains("100"), "after its last step it has it, once", c._word.text)
	_check(is_equal_approx(e.harm(), GrokCurve.GOT), "its hits count for more", e.harm())
	for v: Vector3 in [Vector3.ZERO, Vector3(6, 0, 0), Vector3(-9, 0, 3)]:
		var off := _off(e, v, 8)
		_check(off < 0.35, "who goes on at %.0f m/s is hit" % v.length(), "%.2f m off" % off)
	var turned := _off(e, Vector3(7, 0, 0), 8, Vector3(-7, 0, 0))
	_check(turned > 1.5, "who turns round once it has shot is not", "%.2f m off" % turned)
	await _watch(e, 2.0)
	_check(c.got and rang[0] == 1, "and it does not forget")

	print("-- what helps")
	e.emp_disable(1.0)
	await _ticks(3)
	_check(not c.got and c.steps == 0.0 and c.spread(9.0) > 20.0, "an EMP wipes it, also when it had it")
	e = await _elite()
	c = e.curve
	await _watch(e, 1.5)
	e.emp_disable(1.0)
	await _ticks(3)
	_check(c.steps == 0.0, "and one on its way")
	e = await _elite()
	c = e.curve
	c.steps = 5.0
	e.hijack(20.0, null, false)
	await _watch(e, 1.0)
	_check(c.steps == 5.0, "hijacked it learns nothing about you", c.steps)
	c._understand()
	var foe := await _foe(Vector3(0, 0, -9))
	e.target = foe
	_check(c.spread(9.0) == 9.0 * GrokCurve.BLINK, "but what it knew it does for you")
	foe.free()
	for tier in 3:
		GameState.difficulty = tier
		_check(is_equal_approx(c.need(), GrokCurve.STEPS[tier]), "steps on tier %d" % tier, c.need())
	GameState.difficulty = 1
	e = await _elite()
	c = e.curve
	e.hp.apply_damage(99999.0, _p, false, null, true)
	await _ticks(2)
	_check(not is_instance_valid(c) or not c.visible, "the plot goes with it")

	print("-- a player is hit for that much")
	e = await _elite()
	c = e.curve
	var real := (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	real.position = Vector3(40, 0.1, 40)
	add_child(real)
	await _ticks(2)
	var lame: float = real.modify_incoming_damage(10.0, e)
	c.got = true
	var full: float = real.modify_incoming_damage(10.0, e)
	_check(is_equal_approx(full / lame, GrokCurve.GOT / GrokCurve.LAME), "before and after", "%.1f, %.1f" % [lame, full])
	real.free()

	print("-- a real one fires")
	var share := {}
	var hits := [0]
	_hp.damaged.connect(func(_a: float, _b: Variant) -> void: hits[0] += 1)
	for how: String in ["heart", "plain", "got"]:
		e = await _elite("" if how == "plain" else "grokking")
		if how == "got":
			(e.curve as GrokCurve)._understand()
		e.set("kick_damage", 0.0) # its shots alone are counted
		e._attack_timer = 0.0
		hits[0] = 0
		var shots := 0
		var left := 0
		for i in 60 * 48:
			if how == "heart":
				(e.curve as GrokCurve).steps = 0.0
			e._see_cache.clear()
			_walk = Vector3(5.0 if (i / 100) % 2 == 0 else -5.0, 0, 0)
			await get_tree().physics_frame
			# The first round of a burst goes in the tick that starts it.
			shots += left - e._burst_remaining + (int(e.get("burst_count")) if e._burst_remaining > left else 0)
			left = e._burst_remaining
		share[how] = snappedf(float(hits[0]) / maxi(shots, 1), 0.01)
		_check(shots > 40, "it shoots, " + how, "%d hits of %d" % [hits[0], shots])
	_walk = Vector3.ZERO
	print("  share of its shots that hit somebody who turns every 1.7 s: ", share)
	_check(share["heart"] < share["plain"] * 0.65 and share["got"] > share["heart"] * 2.0 and share["got"] > share["plain"] * 0.9,
			"it misses more than another robot before, and no more after", share)

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)

func _foe(at: Vector3) -> EnemyBase:
	var f := ANDROID.instantiate() as EnemyBase
	add_child(f)
	f.global_position = at
	await _ticks(2)
	return f
