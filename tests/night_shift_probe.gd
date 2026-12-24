extends Node3D
## The hand of The Air Gap (NightShift), against a player who does what the probe
## says: it sleeps until woken and cannot be hurt before it hunts; the ring stands
## still for lock_time() before anything lands, and that is long enough to walk
## out of it from the middle; standing still costs HIT; a roof hides you; robots
## in the ring are flattened and the kill counts; every third attack is a sweep,
## which a wall breaks and a jump does not have to; shot, it goes away for STUNG
## seconds and comes back whole; EASY gives more time than HARD, carrying more
## than not; it lets a dead player be.
## Runs FAST times faster than the clock, with ticks as long as ever.
##   godot --headless --path . --audio-driver Dummy res://tests/night_shift_probe.tscn

const FAST := 6

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _n: NightShift

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _box(at: Vector3, sz: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## Until the hand is in `ph`, at most `limit` s. False if it never was.
func _until(ph: NightShift.Phase, limit: float) -> bool:
	for i in int(limit * 60.0):
		if _n.phase == ph:
			return true
		await get_tree().physics_frame
	return false

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO

func _heal() -> void:
	_hp.current_health = _hp.max_health

func _physics_process(_delta: float) -> void:
	Engine.time_scale = FAST # a hit-stop hands back 1.0

func _ready() -> void:
	Engine.physics_ticks_per_second = 60 * FAST
	Engine.max_physics_steps_per_frame = 64
	await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)
	var was := GameState.difficulty
	GameState.difficulty = 1
	_box(Vector3(0, -0.5, 0), Vector3(180, 1, 100))
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_put(Vector3(20, 0.1, 10))
	_hp = _p.get("hp")
	_n = NightShift.new()
	add_child(_n)
	await _frames(30)

	print("-- asleep")
	_check(_n.phase == NightShift.Phase.ASLEEP and _n.hp.invulnerable, "it sleeps, and shots do nothing")
	_n.hp.apply_damage(9999.0, _p)
	await _frames(120)
	_check(_n.phase == NightShift.Phase.ASLEEP and _hp.current_health == _hp.max_health, "and leaves you alone")

	print("-- the slam")
	_n.wake()
	_check(await _until(NightShift.Phase.LOCK, 8.0), "awake, it finds you and the ring stops")
	var at := _n._mark
	_check(Vector2(at.x - 20, at.z - 10).length() <= NightShift.ON_YOU, "over you (%.1f m off)" % Vector2(at.x - 20, at.z - 10).length())
	_check(await _until(NightShift.Phase.REST, 3.0), "it lands")
	_check(is_equal_approx(_hp.max_health - _hp.current_health, NightShift.HIT), "standing still costs %.0f" % (_hp.max_health - _hp.current_health))
	_check(_hp.current_health > 0.0, "and does not kill")
	_heal()
	# The middle to the rim at a walk, 0.25 s late.
	for d in 3:
		GameState.difficulty = d
		var need := NightShift.HIT_R / float(_p.get("walk_speed"))
		_check(_n.lock_time() + 0.16 > need + 0.05 if d == 2 else _n.lock_time() > need + 0.25, "difficulty %d: %.2f s to walk %.2f s out of it" % [d, _n.lock_time(), need])
	GameState.difficulty = 1
	GameState.carrying = true
	_check(_n.lock_time() > 1.35 * 1.3, "carrying, it is slower (%.2f s)" % _n.lock_time())
	GameState.carrying = false
	_put(Vector3(20, 0.1, 10))
	await _until(NightShift.Phase.SEEK, 5.0)
	await _until(NightShift.Phase.LOCK, 8.0)
	await _frames(15)
	var away := (_p.global_position - _n._mark) * Vector3(1, 0, 1)
	_p.rotation.y = atan2(-away.x, -away.z) if away.length() > 0.3 else 0.0
	Input.action_press("move_forward")
	await _until(NightShift.Phase.REST, 3.0)
	Input.action_release("move_forward")
	_check(_hp.current_health == _hp.max_health, "a walk started 0.25 s late gets out from under it")

	print("-- the sweep")
	_put(Vector3(20, 0.1, 10))
	await _until(NightShift.Phase.SEEK, 5.0)
	_check(await _until(NightShift.Phase.LANE, 9.0), "the third one is a sweep")
	_put(Vector3(20, 0.1, _n._lane))
	await _until(NightShift.Phase.LIFT, 9.0)
	_check(is_equal_approx(_hp.max_health - _hp.current_health, NightShift.SWEEP_HIT), "in the lane it costs %.0f, once" % (_hp.max_health - _hp.current_health))
	_heal()
	_n._n = 2
	_put(Vector3(20, 0.1, 10))
	await _until(NightShift.Phase.LANE, 9.0)
	var wall := _box(Vector3(20 - _n._dir * 2.0, 2, _n._lane), Vector3(1, 4, 8))
	_put(Vector3(20, 0.1, _n._lane))
	await _until(NightShift.Phase.LIFT, 9.0)
	_check(_hp.current_health == _hp.max_health, "behind something solid it breaks")
	wall.queue_free()

	_n.sweeps = false
	_n._n = 2
	_put(Vector3(20, 0.1, 10))
	var laned := await _until(NightShift.Phase.LANE, 6.0)
	_check(not laned, "with sweeps off the third one is a slam like the others")
	_heal()
	_n.sweeps = true

	print("-- a roof")
	var roof := _box(Vector3(20, 5, 10), Vector3(14, 1, 14))
	_put(Vector3(20, 0.1, 10))
	await _frames(2)
	_check(_n.prey() == null, "under a roof nobody is found")
	_n._n = 0
	var hunted := await _until(NightShift.Phase.LOCK, 6.0)
	_check(not hunted and _hp.current_health == _hp.max_health, "and nothing comes down")
	roof.queue_free()

	print("-- robots")
	var kinds := {}
	GameState.environmental_kill.connect(func(k: String, _at: Vector3) -> void: kinds[k] = int(kinds.get(k, 0)) + 1)
	var bots: Array[Node] = []
	for i in 3:
		var e := (load("res://scenes/enemies/drone.tscn") as PackedScene).instantiate() as Node3D
		add_child(e)
		e.set_physics_process(false)
		e.global_position = Vector3(20 + (i - 1) * 2.0, 1.0, 10)
		bots.append(e)
	await _frames(5)
	_put(Vector3(20, 0.1, 10))
	await _until(NightShift.Phase.LOCK, 9.0)
	_put(Vector3(40, 0.1, 10))
	await _until(NightShift.Phase.REST, 3.0)
	await _frames(3)
	_check(int(kinds.get("hand", 0)) == 3, "three robots lured under it are flattened, and yours (%s)" % kinds)
	_check(_hp.current_health == _hp.max_health, "you are not")

	print("-- shot")
	await _until(NightShift.Phase.SEEK, 5.0)
	var score := GameState.score
	_n.hp.apply_damage(_n.hp.max_health + 1.0, _p)
	_check(_n.phase == NightShift.Phase.STUNG and GameState.score > score, "enough fire and it pulls back, for a score")
	_put(Vector3(20, 0.1, 10))
	await _frames(int(NightShift.STUNG * 60.0) - 90)
	_check(_n.phase == NightShift.Phase.STUNG and _hp.current_health == _hp.max_health, "it stays away for %.0f s" % NightShift.STUNG)
	_check(await _until(NightShift.Phase.SEEK, 3.0) and _n.hp.current_health == _n.hp.max_health, "and comes back whole")

	print("-- the dead")
	await _until(NightShift.Phase.LOCK, 8.0)
	_hp.apply_damage(99999.0, _n)
	await _frames(10)
	_check(_n.phase != NightShift.Phase.LOCK and _n.phase != NightShift.Phase.SLAM, "a death ends the attack (phase %d)" % _n.phase)
	GameState.difficulty = was
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)
