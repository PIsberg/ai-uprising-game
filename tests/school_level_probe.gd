extends Node3D
## The Training Loop can be passed by one player on their own feet, and only by
## working with who they were an epoch ago: walks, keys and shots go in through Input.
##   0 the door shuts before you can run to it from the plate; with a pupil on the
##     plate you walk through
##   1 no round crosses the glass and one hand is down before you are round it; with
##     a pupil shooting the other one the door stays open
##   2 the gun puts you down in the open; while it is busy with a pupil on the plate
##     you get past it from behind the lockers
##   3 five questions answered with your own rounds, each with one more pupil in the
##     room that fires what you fired, and going down asks the same question again
## Then the file is burned, countermeasures and all, and the portal takes you out.
## The robots of each room are counted (and are plain ones), then taken away: the
## fight is not what this measures. Runs up to FAST times faster than the clock.
##   godot --headless --path . --audio-driver Dummy res://tests/school_level_probe.tscn

const FAST := 6
const AIMING := 2 # guns run on drawn frames, and at FAST there are too few of those

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _hall: SchoolHall
var _loop: EpochLoop
var _why := ""
var _sent := 0
var _special := 0
var _clear := true
var _quick := [0]
var _rate := FAST

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _need(ok: bool, what: String) -> void:
	_check(ok, what)
	if not ok:
		_done()
		await get_tree().create_timer(1000.0).timeout

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * 60.0))

func _physics_process(_delta: float) -> void:
	Engine.time_scale = _rate # a hit-stop hands back 1.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if _loop and e in _loop._robots and not e.has_meta("counted"):
			e.set_meta("counted", true)
			_sent += 1
			_special += int((e as EnemyBase).elite != "" or (e as EnemyBase).nemesis_name != "")
		if _clear and not e.is_queued_for_deletion():
			e.queue_free()

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _aim(at: Vector3) -> void:
	var d := at - (_p.get_node("Head/Camera3D") as Node3D).global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	(_p.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _walk(to: Vector3, limit: float, near: float = 0.5, stop := Callable()) -> bool:
	var t := 0.0
	while t < limit and _flat(_p.global_position, to) > near:
		_aim(Vector3(to.x, _p.global_position.y + 1.6, to.z))
		_p.set("_dtap_act", "") # the double tap is read off the wall clock
		Input.action_press("move_forward")
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if stop.is_valid() and stop.call():
			break
	Input.action_release("move_forward")
	return _flat(_p.global_position, to) <= near

## On foot along the navmesh, the way anybody would find it.
func _go(to: Vector3, stop := Callable()) -> bool:
	var way := NavigationServer3D.map_get_path(get_world_3d().navigation_map, _p.global_position, to, true)
	if way.is_empty() or _flat(way[-1], to) > 1.6:
		print("  no way from %s to %s (ends %s)" % [_p.global_position, to, way[-1] if way.size() else null])
		return false
	for at in way:
		if not await _walk(at, 12.0, 0.6, stop):
			if not (stop.is_valid() and stop.call()):
				print("  stuck at %s on the way to %s" % [_p.global_position, at])
			return false
	return await _walk(to, 3.0, 0.5, stop)

func _pace(rate: int) -> void:
	_rate = rate
	Engine.physics_ticks_per_second = 60 * rate
	Engine.time_scale = rate

func _shoot(at: Vector3, seconds: float, stop := Callable()) -> void:
	_pace(AIMING)
	var t := 0.0
	while t < seconds and not (stop.is_valid() and stop.call()):
		_aim(at)
		# Let go now and then, for a gun that wants a pull a round.
		if fmod(t, 0.6) < 0.35:
			Input.action_press("fire")
		else:
			Input.action_release("fire")
		await get_tree().physics_frame
		t += 1.0 / 60.0
	Input.action_release("fire")
	_pace(FAST)

func _bell() -> void:
	while _loop.clock < 1.0:
		await get_tree().physics_frame
	Input.action_press(EpochLoop.ACTION)
	await _frames(2)
	Input.action_release(EpochLoop.ACTION)
	await _frames(1)

func _ready() -> void:
	_pace(FAST)
	Engine.max_physics_steps_per_frame = 64
	seed(5)
	await _frames(5)
	AIDirector.forget_dossier(false)
	AIDirector.dossier["reads"] = 6
	AIDirector.dossier["deaths"] = 9
	AIDirector.dossier["weapons"] = {"Kestrel": 5.0}
	var def := LevelDefs.get_def("school")
	var lvl: Node = (load("res://scenes/levels/level_school.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(60)
	_p = GameState.primary_player() as CharacterBody3D
	_hp = _p.get("hp") as Damageable
	_hall = get_tree().get_first_node_in_group("school_hall") as SchoolHall
	_loop = _hall.loop
	_loop.ended.connect(func(why: String) -> void: _why = why)
	GameState.quick_study.connect(func() -> void: _quick[0] += 1)
	var portal := lvl.find_children("*", "Portal", true, false)[0] as Portal
	var out_ok := [false]
	portal.completed.connect(func() -> void: out_ok[0] = true)

	print("-- the corridor")
	_check(_loop.room == -1 and _loop.epoch == 0, "class has not started")
	_check(_hall._files[0].text.contains("9") and _hall._files[0].text.contains("KESTREL"), "the blackboard has your file: %s" % _hall._files[0].text.replace("\n", " / "))
	_check(_hall.doors.all(func(d: SchoolHall.Door) -> bool: return not d.open and not d._shape.disabled), "every door is shut")
	await _go(Vector3(3.4, 0, 90)) # over the rifle
	await _need(await _go(Vector3(0, 0, 78.0)), "walks into room 1")
	await _need(_loop.room == 0 and _loop.epoch == 1, "and it is epoch 1")

	print("-- room 1: attendance")
	var plate := _hall.plates[0].global_position
	await _need(await _go(plate), "walks to the plate")
	await _secs(0.6)
	_check(_hall.doors[0].open and _hall.doors[0]._shape.disabled, "the door is open while you stand on it")
	Input.action_press("sprint")
	await _walk(Vector3(-1.0, 0, 45.0), 5.0, 0.8)
	await _walk(Vector3(0, 0, 40.0), 1.5, 0.8)
	Input.action_release("sprint")
	_check(_p.global_position.z > 42.0 and not _hall.doors[0].open, "and shut before a sprint gets you there (z %.1f)" % _p.global_position.z)
	_check(await _go(plate), "back on the plate")
	await _bell()
	_check(_loop.epoch == 2 and _loop.pupils.size() == 1, "the bell: epoch 2, and there are two of you")
	await _go(Vector3(0, 0, 45.4))
	var t := 0.0
	while not (_hall.doors[0].open and _loop.pupils[0].tick >= _loop.pupils[0].tape.ticks()) and t < 40.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
	_check(_hall.doors[0].open, "your pupil ends up on the plate and the door stays open")
	await _need(await _walk(Vector3(0, 0, 38.6), 6.0), "you walk through")
	await _frames(3)
	await _need(_loop.room == 1 and GameState.is_task_done("attendance"), "and room 1 is passed")
	_check(not _hall.doors[0].open, "the door shuts behind you")

	print("-- room 2: show of hands")
	_clear = false
	await _secs(1.0)
	_check(_sent == 4, "four robots, two either side of the glass (%d)" % _sent)
	_clear = true
	var left := _hall.hands[0]
	var right := _hall.hands[1]
	var palm := Vector3(0, 1.7, 0)
	await _need(await _go(Vector3(-2.6, 0, 13.0)), "walks down the left lane")
	await _shoot(right.global_position + palm, 1.2)
	_check(right.up == 0.0, "no round of yours crosses the glass")
	await _shoot(left.global_position + palm, 1.2)
	_check(left.up > 0.0, "the left hand goes up when it is shot (%.1f s)" % left.up)
	_check(not await _walk(Vector3(2.6, 0, 3.4), 2.0), "there is no way round the glass at the door")
	await _walk(Vector3(-2.6, 0, 13.0), 3.0)
	await _shoot(left.global_position + palm, 1.2)
	Input.action_press("sprint")
	for at: Vector3 in [Vector3(-1.4, 0, 36.8), Vector3(1.4, 0, 36.8), Vector3(2.6, 0, 18.0)]:
		await _walk(at, 6.0, 0.7, func() -> bool: return left.up == 0.0)
	Input.action_release("sprint")
	_check(left.up == 0.0 and _p.global_position.z > 20.0, "and the hand is down before you are round the other end (at %.0f, %.0f)" % [_p.global_position.x, _p.global_position.z])
	await _bell()
	await _go(Vector3(-2.6, 0, 13.0))
	await _shoot(left.global_position + palm, 6.0)
	await _bell()
	var teach := _loop.pupils[-1]
	_check(_loop.epoch == 3 and _loop.pupils.size() == 2, "epoch 3, with both of the others in the room")
	await _go(Vector3(2.6, 0, 13.0))
	await _shoot(right.global_position + palm, 14.0, func() -> bool: return _hall.doors[1].open)
	_check(_hall.doors[1].open and teach.fired > 0, "you shoot the right hand while your pupil shoots the left one, and the door opens")
	await _secs(3.0)
	_check(_hall.doors[1].open, "for good")
	await _need(await _go(Vector3(0.9, 0, 3.0)) and await _walk(Vector3(0.6, 0, -1.6), 4.0), "you walk through")
	await _frames(3)
	await _need(_loop.room == 2 and GameState.is_task_done("hands"), "and room 2 is passed")

	print("-- room 3: the invigilator")
	var gun := _hall.gun
	await _secs(3.0)
	_check(gun.fired == 0 and _hp.current_health == _hp.max_health, "behind the screen it leaves you alone")
	var seen := [0.0, 0.0]
	gun.locked.connect(func(on: Node3D) -> void:
		if on == _p and seen[0] == 0.0:
			seen[0] = GameState.game_time())
	_loop.ended.connect(func(_w: String) -> void:
		if seen[1] == 0.0:
			seen[1] = GameState.game_time())
	_check(not await _walk(Vector3(0, 0, -9.0), 1.5), "the screen is the way to nowhere")
	await _go(Vector3(11.5, 0, -7.6))
	await _walk(Vector3(1.0, 0, -13.0), 2.5, 0.5, func() -> bool: return _why == "down")
	for i in 60 * 8:
		if _why == "down":
			break
		await get_tree().physics_frame
	_check(_why == "down" and not _p._dead and seen[1] - seen[0] > 1.5 and seen[1] - seen[0] < 4.0, "in the open it has you down %.1f s after it sees you, and that only ends the epoch" % (seen[1] - seen[0]))
	_check(gun.fired >= 8, "in %d rounds" % gun.fired)
	# One of you goes for the plate and is seen there, and the next hides behind the lockers by the
	# door until the plate goes down. The door is open for about 3 s, so how long the first one waits
	# before it sets out decides it, and a slow machine moves that. Whoever is caught on the way
	# draws the gun for the next one, so it takes a few; if that gets nobody past, somebody else
	# takes the plate at another time, as a player would do it.
	var held := _hall.plates[1].global_position
	var run := _flat(held, Vector3(0, 0, -38.0)) / float(_p.get("sprint_speed"))
	_check(run > _hall.plates[1].linger + 0.4, "nobody runs from the plate to the door before it shuts (%.1f s, and it waits %.1f)" % [run, _hall.plates[1].linger])
	var in_yard := [0]
	_loop.passed.connect(func(_i: int) -> void: in_yard[0] = _loop.epoch)
	var past := false
	var holders := 0
	for head: float in [6.0, 9.0, 8.0, 7.0]:
		_why = ""
		while _loop.clock < head:
			await get_tree().physics_frame
		await _go(held, func() -> bool: return _why == "down")
		while _why != "down" and _loop.clock < 24.0:
			await get_tree().physics_frame
		var lived: float = _loop.pupils[-1].tape.ticks() / 60.0
		if _loop.pupils[-1].tape.feet[-1].distance_to(held) > 1.0:
			print("  number %d does not get to the plate (%.1f s)" % [_loop.epoch, lived])
			continue
		holders += 1
		if lived < 10.0:
			print("  the plate is down until %.1f s, too soon for anybody at the lockers" % lived)
			continue
		for i in 5:
			_why = ""
			past = await _sneak()
			if past:
				break
			if _why == "":
				await _bell()
		if past:
			break
		print("  the plate is down until %.1f s and nobody gets past" % lived)
	_check(holders > 0, "one of you gets to the plate")
	await _need(past, "somebody goes past it while it is busy (after %d of its epochs)" % in_yard[0])
	await _frames(3)
	await _need(_loop.room == 3 and GameState.is_task_done("invigilator"), "and room 3 is passed")

	print("-- the exam")
	var start := _loop.total
	_check(_hall.questions.filter(func(q: SchoolHall.Question) -> bool: return q.lit).size() == 1, "one question is lit")
	var other := _hall.questions[3]
	var od := other.get_node("Damageable") as Damageable
	od.apply_damage(50.0, _p)
	_check(other.got == 0.0, "the others do not count")
	var spots: Array[Vector3] = [Vector3(-12.5, 0, -58.6), Vector3(12.5, 0, -58.6), Vector3(-7.8, 0, -75.0), Vector3(12.5, 0, -69.4), Vector3(-12.5, 0, -69.4)]
	_hp.max_health = 1000.0
	for i in 5:
		var q := _hall.questions[i]
		_check(q.lit and _loop.pupils.size() == i, "question %d, with %d pupils" % [i + 1, i])
		_hp.current_health = 1000.0
		if i == 1:
			# Going down does not get you out of the question.
			var was := _loop.epoch
			_hp.current_health = 1.0
			_hp.apply_damage(50.0, _loop.pupils[0])
			await _secs(1.0)
			var guard := 0
			while (_p._dead or GameState.current_state != GameState.State.PLAYING) and guard < 60 * 20:
				guard += 1
				await get_tree().physics_frame
			await _frames(5)
			_check(not _p._dead and _loop.epoch == was and _hall.question == 1 and _loop.pupils.size() == 1, "going down asks it again: epoch %d, question %d" % [_loop.epoch, _hall.question + 1])
			_hp.max_health = 1000.0
			_hp.current_health = 1000.0
		await _need(await _go(spots[i]), "walks to where it can be seen")
		await _shoot(q.global_position, 30.0, func() -> bool: return _hall.question > i)
		if _hall.question <= i:
			var w: Weapon = _p.weapon_holder.current
			print("  %.0f of it, epoch %d, %.1f s in, at %s, %s %d/%d, health %.0f, state %d" % [q.got, _loop.epoch, _loop.clock, _p.global_position, w.name, w.mag, w.reserve, _hp.current_health, GameState.current_state])
		await _need(_hall.question == i + 1, "and answers it")
		await _frames(3)
	_check(_hall.over and _loop.room == -1 and GameState.is_task_done("exam"), "that was the exam")
	_check(_sent >= 4 + 8 and _special == 0, "%d robots came in, none of them special (%d)" % [_sent, _special])
	_check(_quick[0] == int(_loop.total <= SchoolHall.QUICK_STUDY), "%d epochs in all, %d of them the exam: %s" % [_loop.total, _loop.total - start + 1, "a quick study" if _quick[0] else "no quick study"])

	print("-- the staff room")
	_hp.invulnerable = true
	await _need(await _go(Vector3(0, 0, -83.0)) and await _walk(Vector3(0, 0, -90.0), 4.0), "the last door is open")
	var desk: Dictionary = def["tasks"][4]
	await _go(desk["pos"])
	for i in 60 * 12:
		await get_tree().physics_frame
		if GameState.is_task_done("burn"):
			break
	await _need(GameState.is_task_done("burn"), "your file burns")
	_check(int(AIDirector.dossier["reads"]) == 0 and int(AIDirector.dossier["deaths"]) == 0 and AIDirector.countermeasure_weapon() == "", "and the overlord knows nothing about you")
	var hello := AIDirector.greeting()
	_check(hello.contains("know you") or hello.contains("a file on you"), "it says so: %s" % hello)
	_check(GameState.all_tasks_done(), "every task is done: left %s" % [GameState.incomplete_task_labels()])
	await _go(def["exit"])
	for i in 400:
		await get_tree().physics_frame
		if out_ok[0]:
			break
	_check(out_ok[0], "the portal takes you out")
	_done()

## From the screen to behind the lockers by the door, and on when the plate is down
## and the gun is looking at somebody else.
func _sneak() -> bool:
	var hit := func() -> bool: return _why != ""
	for at: Vector3 in [Vector3(-11.4, 0, -7.4), Vector3(-10.0, 0, -10.4), Vector3(-6.4, 0, -15.6), Vector3(-9.0, 0, -21.2), Vector3(-5.6, 0, -27.4)]:
		if not await _go(at, hit):
			return false
		await _secs(0.2)
	while _why == "" and _loop.clock < 40.0:
		await get_tree().physics_frame
		if _hall.doors[2].open and _hall.gun.target != _p:
			await _walk(Vector3(-2.6, 0, -30.4), 1.5, 0.6, hit)
			await _walk(Vector3(0, 0, -35.0), 2.0, 0.6, hit)
			await _walk(Vector3(0, 0, -41.4), 2.0, 0.6, hit)
			return _p.global_position.z < -40.4 and _why == ""
	return false
