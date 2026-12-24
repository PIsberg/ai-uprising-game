extends Node3D
## The training loop (EpochLoop, LifeTape, Pupil) with a real player on a bare floor.
## A pupil stands where you stood on every tick, crouches and fires with you, and its
## round hits what yours hit; robots shoot at the pupil that is nearer, and it takes a
## third of it; it finds a robot 5 degrees off its line and not one 15 degrees off;
## in a lesson its rounds pass you by and going down ends the epoch and nothing else;
## the bell and the clock end it too, and every epoch starts on the pad with full
## health and rounds, old pupils let go. In the exam the same tape hurts whoever
## stands in it, says so half a second before, can be shot, and dying is dying: you
## come back to the same epoch.
## Runs FAST times faster than the clock, with ticks as long as ever.
##   godot --headless --path . --audio-driver Dummy res://tests/epoch_loop_probe.tscn

const FAST := 6

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _loop: EpochLoop
var _why := ""
var _resets := [0]

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * 60.0))

func _physics_process(_delta: float) -> void:
	Engine.time_scale = FAST # a hit-stop hands back 1.0

func _press(a: String, s: float) -> void:
	Input.action_press(a)
	await _secs(s)
	Input.action_release(a)

## One round. A gun runs on drawn frames, and a busy machine draws few of them: hold
## the trigger until the tape has it.
func _shot() -> void:
	var tape: LifeTape = _loop._rec[_p]
	var n := tape.shots.size()
	Input.action_press("fire")
	for i in 240:
		await get_tree().physics_frame
		if tape.shots.size() > n:
			break
	Input.action_release("fire")
	await _secs(0.2)

## The pupil throws one that comes down beside you. What it costs you.
func _grenade() -> float:
	var q: Pupil = _loop.pupils[0]
	_hp.invulnerable = false
	_hp.current_health = _hp.max_health
	_p.velocity = Vector3.ZERO
	q.tape.throws.append({"tick": q.tick, "scene": load("res://scenes/weapons/grenade.tscn"), "at": _p.global_position + Vector3(1.0, 0.6, 0), "vel": Vector3.ZERO})
	await _frames(3)
	var g := get_tree().get_first_node_in_group("grenade")
	_check(g != null, "a throw on the tape is a throw")
	for i in 60 * 5:
		await get_tree().physics_frame
		if not is_instance_valid(g):
			break
	return _hp.max_health - _hp.current_health

func _bell() -> void:
	Input.action_press(EpochLoop.ACTION)
	await _frames(2)
	Input.action_release(EpochLoop.ACTION)
	await _frames(1)

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.position = at
	add_child(b)
	return b

func _put(at: Vector3, yaw: float = 0.0) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_p.rotation.y = yaw

func _ready() -> void:
	Engine.physics_ticks_per_second = 60 * FAST
	Engine.max_physics_steps_per_frame = 64
	await get_tree().process_frame
	seed(5)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	_box(Vector3(0, -0.5, 0), Vector3(160, 1, 160))
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	_put(Vector3(1.0, 0.1, 6.0))
	await _secs(0.6)

	_loop = EpochLoop.new()
	for live: bool in [false, true]:
		var r := EpochLoop.Room.new()
		r.pad = Vector3(0, 0.1, 5.0)
		r.seconds = 60.0 if live else 9.0
		r.live = live
		r.keep = 2
		r.reset = func() -> void: _resets[0] += 1
		_loop.rooms.append(r)
	add_child(_loop)
	_loop.ended.connect(func(why: String) -> void: _why = why)

	print("-- one epoch, and the pupil of it")
	var target := _box(Vector3(0, 1.4, -20), Vector3(6, 4, 0.4))
	var td := Damageable.new()
	td.name = "Damageable"
	td.max_health = 1.0e6
	target.add_child(td)
	var from_whom := {}
	td.damaged.connect(func(_a: float, who: Node) -> void: from_whom[who.get_script().get_global_name() if who else "nobody"] = true)
	_loop.enter(0)
	_check(_loop.epoch == 1 and _loop.pupils.is_empty(), "the first epoch has nobody else in it")
	_check(_p.global_position.distance_to(Vector3(1.0, 0.0, 6.0)) < 0.5, "and starts where you came in, not on the pad")
	var w: Weapon = _p.weapon_holder.current
	await _press("move_forward", 0.8)
	await _shot()
	await _press("crouch", 0.6)
	await _press("move_right", 0.7)
	await _shot()
	var spent := w.mag
	_hp.apply_damage(30.0)
	var tape: LifeTape = _loop._rec[_p]
	_check(tape.shots.size() == 2, "two shots are on the tape (%d)" % tape.shots.size())
	_check(from_whom.size() == 1 and td.current_health < 1.0e6, "and in the target")
	var hurt := td.current_health
	await _bell()
	_check(_why == "bell" and _loop.epoch == 2, "the bell ends it (%s)" % _why)
	_check(_p.global_position.distance_to(Vector3(0, 0.1, 5)) < 0.3, "you are back on the pad")
	_check(_hp.current_health == _hp.max_health and w.mag > spent and w.reserve >= w.eff_mag_size() * 3, "with your health and your rounds")
	_check(_loop.pupils.size() == 1 and _loop.pupils[0].number == 1, "and pupil 1 is in the room")
	var q: Pupil = _loop.pupils[0]
	_p.rotation.y = PI # out of the way
	var off := 0.0
	var low := 1.0
	while q.tick < tape.ticks():
		off = maxf(off, q.global_position.distance_to(tape.feet[maxi(q.tick - 1, 0)]))
		low = minf(low, q._body.scale.y)
		await get_tree().physics_frame
	_check(off < 0.01, "it stands where you stood, tick for tick (%.3f m off at worst)" % off)
	_check(low < 0.75, "it ducks when you did (%.2f tall)" % low)
	_check(q.fired == 2 and td.current_health < hurt and from_whom.has("Pupil"), "it fires both rounds, into the target")
	await _secs(0.4)
	_check(q.global_position.distance_to(tape.feet[-1]) < 0.01 and not q.broken, "and stands where you stopped")

	print("-- on your side")
	_check(_p in _loop.bodies() and q in _loop.bodies(), "a plate and a gun take both of you for people")
	q.tape.shots.append({"tick": q.tick, "from": Vector3(0, 1.5, 8), "dir": Vector3(0, 0, -1), "dmg": 40.0, "reach": 60.0})
	var before := _hp.current_health
	await _frames(3)
	_check(q.fired == 3 and _hp.current_health == before, "its round goes through you in a lesson")
	var bot := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
	bot.position = q.global_position + Vector3(0, 0, -7)
	add_child(bot)
	await _secs(1.5)
	_check(bot.target == q, "a robot nearer to the pupil goes for the pupil")
	q.hp.current_health = 100.0
	var was := q.hp.current_health
	bot.process_mode = Node.PROCESS_MODE_DISABLED
	q.hp.apply_damage(20.0, bot)
	_check(absf(was - q.hp.current_health - 7.0) < 0.01, "and hurts it a third as much (%.1f of 20)" % (was - q.hp.current_health))
	bot.hp.max_health = 1.0e5
	bot.hp.current_health = 1.0e5
	var eye := Vector3(0, 1.4, 5)
	# The wall 25 m down the line is a target too: a round that reaches it was for it.
	for c: Array in [[5.0, true, 16.0], [15.0, false, 16.0], [5.0, false, 60.0]]:
		bot.global_position = eye + Vector3(0, -1.0, -12)
		await _frames(2)
		var hb := bot.hp.current_health
		var d := Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(c[0]))
		q.tape.shots.append({"tick": q.tick, "from": eye, "dir": d, "dmg": 40.0, "reach": c[2]})
		await _frames(3)
		_check((bot.hp.current_health < hb) == c[1], "a round %.0f degrees off a robot %s it%s" % [c[0], "finds" if c[1] else "misses", " when it is on its way to a target" if c[2] > 20.0 else ""])
	bot.free()

	_check(await _grenade() == 0.0, "its grenade does you no harm either")

	print("-- what ends an epoch")
	_hp.invulnerable = false
	_hp.apply_damage(5000.0)
	await _frames(2)
	_check(_why == "down" and not _p._dead and GameState.current_state == GameState.State.PLAYING, "going down ends the epoch and nothing else (%s)" % _why)
	_check(_loop.epoch == 3 and _hp.current_health == _hp.max_health, "and the next one starts whole")
	_why = ""
	for i in 900:
		if _why != "":
			break
		await get_tree().physics_frame
	_check(_why == "time" and _loop.epoch == 4, "so does the clock (%s)" % _why)
	_check(_loop.pupils.size() == 2 and _loop.pupils[0].number == 2, "two pupils are kept, the oldest is let go")
	_check(_resets[0] == 4, "and the room is put back every time (%d)" % _resets[0])
	_check(not GameState.try_adrenaline(), "no adrenaline in a lesson")

	print("-- the exam")
	_loop.enter(1)
	_check(_loop.pupils.is_empty() and _loop.epoch == 1 and _hp.floor_health == 0.0, "nobody comes along to it")
	_put(Vector3(0, 0.1, 5.0))
	await _secs(1.0)
	await _shot()
	await _secs(0.3)
	await _bell()
	q = _loop.pupils[0]
	_check(q.live and q.collision_layer == 4, "now your rounds can hit it")
	var at: int = q.tape.shots[0]["tick"]
	while q.tick < at - Pupil.LEAD - 1:
		await get_tree().physics_frame
	_check(q._line_mesh.get_surface_count() == 0, "nothing is drawn a second before its round")
	while q.tick < at - 4:
		await get_tree().physics_frame
	_check(q._line_mesh.get_surface_count() == 1, "the line of the round is, just before it")
	_put(Vector3(0, 0.1, 4.6)) # the pupil is solid enough to have pushed you off its spot
	_hp.invulnerable = false
	before = _hp.current_health
	await _frames(8)
	_check(q.hits == 1 and _hp.current_health < before, "whoever stands where you stood is hit (%.0f)" % (before - _hp.current_health))
	_check(q._line_mesh.get_surface_count() == 0, "and the line is gone")
	_put(Vector3(6, 0.1, 5.0))
	_p.look_at(Vector3(q.global_position.x, _p.global_position.y, q.global_position.z))
	_p.head.rotation.x = -0.05
	await _secs(0.3)
	for i in 12:
		if not q.broken:
			await _shot()
	_check(q.broken and not (q in _loop.bodies()), "it can be shot (%.0f left)" % q.hp.current_health)
	q.broken = false # one more thing it had thrown
	var burnt := await _grenade()
	_check(burnt > 10.0 and burnt <= Pupil.LIVE_BLAST + 0.1, "a grenade of the exam comes back too (%.0f)" % burnt)
	q.broken = true
	_check(_loop.epoch == 2, "still the second epoch")
	GameState.set_checkpoint()
	_hp.invulnerable = false
	_hp.apply_damage(5000.0)
	await _frames(3)
	_check(_p._dead, "dying in the exam is dying")
	GameState.respawn_at_checkpoint()
	await _frames(4)
	_check(_loop.epoch == 2 and _loop.pupils.size() == 1 and not _loop.pupils[0].broken, "and you come back to the same epoch (%d, %d pupils)" % [_loop.epoch, _loop.pupils.size()])
	_loop.leave()
	await _frames(2)
	_check(_loop.room == -1 and get_tree().get_nodes_in_group("player_phantom").is_empty(), "after it nobody is left")
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)
