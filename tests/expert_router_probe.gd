extends Node3D
## ExpertRouter: eight robots in tanks, two awake, and which two follows the gun in the
## player's hand. Who no longer fits is a statue where it stood, to be broken; the core is
## closed until all are down. Then the real Mistral Cryo-Core: every tank stands free, every
## robot gets out of its own, and the pumps, the eight and the core finish the task.

const LevelIds := preload("res://tests/level_ids.gd")
const SHORT := ExpertRouter.Reach.SHORT
const LONG := ExpertRouter.Reach.LONG
const PACE := 5

class Dummy:
	extends CharacterBody3D
	var hp: Damageable
	func _init() -> void:
		collision_layer = 2
		collision_mask = 1
		add_to_group("player")
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		cs.shape = cap
		cs.position.y = 0.9
		add_child(cs)
		hp = Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 100000.0
		add_child(hp)

var _fails: Array[String] = []
var _p: Dummy
var _r: ExpertRouter
var _core: ObjectiveCore
var _gun := LONG

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, " ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

func _ready() -> void:
	_run()

func _until(what: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

## Of the game's time: a core going up puts the clock back to 1.
func _secs(s: float) -> void:
	await _until(func() -> bool: return false, s)

func _floor() -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(140, 1, 140)
	cs.shape = box
	cs.position.y = -0.5
	b.add_child(cs)
	add_child(b)
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-70, 0, -70), Vector3(-70, 0, 70), Vector3(70, 0, 70), Vector3(70, 0, -70)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = nm
	add_child(region)

func _new_room() -> void:
	GameState.level_tasks = [{"id": "pump", "label": "x", "done": false, "progress": 0.0, "goal": 1.0},
		{"id": "core", "label": "y", "done": false, "progress": 0.0, "goal": 1.0}]
	_core = ObjectiveCore.new()
	add_child(_core)
	_r = ExpertRouter.new()
	_r.after = ["pump"]
	var kinds := ["android", "brute", "gunner", "spider", "sniper", "dog", "mech", "hunter"]
	for i in kinds.size():
		_r.tanks.append({"pos": Vector3(-17.5 + 5.0 * i, 0, 16), "type": kinds[i], "against": "short" if i % 2 == 0 else "long"})
	_r.reads = func() -> int: return _gun
	add_child(_r)
	_p.global_position = Vector3(0, 0, -14)
	await _until(func() -> bool: return _r._all_in(), 3.0)
	await _secs(0.3)

func _go() -> void:
	GameState.level_tasks[0]["done"] = true
	await _until(func() -> bool: return _r.awake().size() == 2, 5.0)

func _clear() -> void:
	_r.queue_free()
	if is_instance_valid(_core):
		_core.queue_free()
	for g: String in ["enemy", "enemy_phased"]:
		for e in get_tree().get_nodes_in_group(g):
			e.queue_free()
	GameState.level_tasks = []
	Engine.time_scale = PACE
	await _secs(0.3)

func _kinds(l: Array[ExpertRouter.Expert]) -> String:
	return ", ".join(l.map(func(x: ExpertRouter.Expert) -> String: return x.kind))

func _all_for(l: Array[ExpertRouter.Expert], r: int) -> bool:
	return l.size() == 2 and l.all(func(x: ExpertRouter.Expert) -> bool: return x.against == r)

func _kill(x: ExpertRouter.Expert) -> void:
	x.robot.hp.apply_damage(99999.0, null, false, null, true)

func _run() -> void:
	seed(11)
	_floor()
	_p = Dummy.new()
	add_child(_p)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	# A fight of minutes in one: after set_state, which puts the clock back to 1.
	Engine.max_physics_steps_per_frame = 64
	Engine.physics_ticks_per_second = 60 * PACE
	Engine.time_scale = PACE
	await _secs(0.3)
	_guns()
	await _tanks()
	await _statues()
	await _patience()
	await _to_the_end()
	await _real()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _guns() -> void:
	print("-- what is a short gun")
	var says := {SHORT: [], LONG: []}
	for f in DirAccess.get_files_at("res://assets/weapons"):
		var n := f.trim_suffix(".remap")
		if n.ends_with(".tres"):
			says[ExpertRouter.reach_of(load("res://assets/weapons/" + n))].append(n.trim_suffix("_data.tres"))
	print("    short: ", ", ".join(says[SHORT]), "   long: ", ", ".join(says[LONG]))
	_check(says[SHORT].has("shotgun") and says[SHORT].has("tesla"), "the shotgun and the Tesla are")
	_check(["pistol", "rifle", "sniper", "magnum", "plasma"].all(func(g: String) -> bool: return says[LONG].has(g)), "a sidearm, a rifle and a launcher are not")

func _tanks() -> void:
	print("-- in the tanks")
	await _new_room()
	_check(_r.experts.size() == 8 and _r._all_in(), "eight robots in eight tanks")
	var off := 0.0
	for e in _r.experts:
		off = maxf(off, AssemblyLine._flat(e.robot.global_position, e.tank.global_position))
	_check(off < 0.05, "each in the middle of its own", "(%.2f m off at most)" % off)
	_check(get_tree().get_nodes_in_group("enemy").is_empty() and get_tree().get_nodes_in_group("enemy_phased").size() == 8, "on nobody's list, but still standing")
	var x := _r.experts[2]
	var was: Vector3 = x.robot.global_position
	var full := x.robot.hp.current_health
	var q := PhysicsRayQueryParameters3D.create(_p.global_position + Vector3.UP * 1.5, x.robot.global_position + Vector3.UP, 0b101)
	var met: Object = HitShell.ray(get_world_3d().direct_space_state, q).get("collider")
	_check(met == x.tank, "a shot stops at the glass", str(met))
	x.robot.hp.apply_damage(500.0, _p)
	await _secs(3.0)
	_check(x.robot.hp.current_health == full and x.robot.global_position.distance_to(was) < 0.4 and _r.awake().is_empty(), "they are out of reach and asleep")
	_core.hp.apply_damage(50.0, null)
	_check(_core.hp.current_health == _core.max_health, "the core behind them is closed")

func _statues() -> void:
	print("-- another gun")
	_gun = LONG
	await _go()
	_check(_all_for(_r.awake(), LONG), "a long gun wakes two that rush", "(%s)" % _kinds(_r.awake()))
	_check(get_tree().get_nodes_in_group("enemy").size() == 2, "two robots on the list")
	var first := _r.awake()
	await _secs(1.0) # let them come out on the floor
	var asleep := _r.experts.filter(func(x: ExpertRouter.Expert) -> bool: return x.is_now == ExpertRouter.Is.ASLEEP)
	_check(asleep.size() == 6 and asleep.all(func(x: ExpertRouter.Expert) -> bool: return x.ice != null), "six are ice")
	_check(first.all(func(x: ExpertRouter.Expert) -> bool: return x.robot.global_position.distance_to(x.tank.global_position) > 1.5), "and the two are out of their tanks")
	await _secs(ExpertRouter.COOL)
	_gun = SHORT
	await _secs(ExpertRouter.TELL * 0.6)
	_check(first.all(func(x: ExpertRouter.Expert) -> bool: return x.is_now == ExpertRouter.Is.AWAKE), "a short gun: it takes its time")
	await _secs(ExpertRouter.TELL * 0.4 + 0.3)
	_check(_all_for(_r.awake(), SHORT), "then two that shoot are awake", "(%s)" % _kinds(_r.awake()))
	await _secs(0.3)
	var at := first.map(func(x: ExpertRouter.Expert) -> Vector3: return x.robot.global_position)
	var hurt := _p.hp.current_health
	await _secs(2.0)
	var still := 0.0
	for i in 2:
		still = maxf(still, Vector2(first[i].robot.global_position.x - at[i].x, first[i].robot.global_position.z - at[i].z).length())
	_check(still < 0.05 and first.all(func(x: ExpertRouter.Expert) -> bool: return IceShell.on(x.robot) != null), "and the first two are statues where they stood", "(%.2f m in 2 s)" % still)
	await _until(func() -> bool: return _p.hp.current_health < hurt, 6.0)
	_check(_p.hp.current_health < hurt, "the shooters shoot")
	var s := first[0].robot
	var before := s.hp.current_health
	s.hp.apply_damage(20.0, null, false, s.global_position + s.global_basis.z, true)
	_check(before - s.hp.current_health > 39.0, "ice takes double", "(%d for 20)" % int(before - s.hp.current_health))
	_check((IceShell.on(s) as IceShell).brittle(), "and a shove breaks it")
	await _clear()

func _patience() -> void:
	print("-- back and forth")
	_gun = LONG
	await _new_room()
	await _go()
	await _secs(ExpertRouter.COOL + 0.2)
	var turns: Array[float] = []
	_r.rerouted.connect(func(_x: int) -> void: turns.append(GameState.game_time()))
	_gun = SHORT
	await _secs(ExpertRouter.TELL * 0.5)
	_gun = LONG
	await _secs(ExpertRouter.TELL + 0.3)
	_check(turns.is_empty(), "back to the old gun in time and nothing has changed")
	for i in 60: # flicking between two guns every half second
		_gun = SHORT if i % 2 == 0 else LONG
		await _secs(0.5)
	_check(turns.is_empty(), "flicking gets nowhere", "(%d in 30 s)" % turns.size())
	for i in 10:
		_gun = SHORT if i % 2 == 0 else LONG
		await _secs(2.0)
	var least := INF
	for i in range(1, turns.size()):
		least = minf(least, turns[i] - turns[i - 1])
	_check(turns.size() >= 2 and least >= ExpertRouter.COOL + ExpertRouter.TELL - 0.1, "it keeps to a pair for a while", "(%d turns, %.1f s apart at least)" % [turns.size(), least])
	var x := _r.awake()[0]
	x.robot.hijack(20.0, _p)
	_gun = SHORT if x.against == LONG else LONG
	await _secs(ExpertRouter.COOL + ExpertRouter.TELL + 0.5)
	_check(x.robot.ice == null and x.robot.hijacked, "one the player has hijacked is left alone")
	await _clear()

func _to_the_end() -> void:
	print("-- to the last one")
	_gun = SHORT
	await _new_room()
	var most := [0]
	var watch := func() -> void: most[0] = maxi(most[0], _r.awake().size() if is_instance_valid(_r) else 0)
	get_tree().physics_frame.connect(watch)
	await _go()
	var got := [0]
	var note := func() -> void: got[0] += 1
	GameState.routing_error.connect(note)
	for i in 4:
		await _until(func() -> bool: return not _r.awake().is_empty(), 5.0)
		_check(_r.awake()[0].against == SHORT, "a short gun, a shooter (%s)" % _r.awake()[0].kind)
		_kill(_r.awake()[0])
		await _secs(0.2)
	await _until(func() -> bool: return _r.awake().size() == 2, 5.0)
	_check(_all_for(_r.awake(), LONG), "none left of those: it asks the others", "(%s)" % _kinds(_r.awake()))
	_check(got[0] == 0, "robots that were awake are no statues")
	_check(most[0] == 2, "never more than two")
	get_tree().physics_frame.disconnect(watch)
	while not _r.alive().is_empty():
		if not await _until(func() -> bool: return not _r.awake().is_empty(), 5.0):
			break
		_kill(_r.awake()[0])
		await _secs(0.2)
	_check(_r.done and _core.hp.invulnerable == false, "all eight down and the core is open")
	_core.hp.apply_damage(9999.0, null)
	_check(GameState.is_task_done("core"), "and it can be destroyed")
	await _clear()
	# Four statues broken.
	_gun = LONG
	await _new_room()
	await _go()
	for i in 4:
		await _secs(ExpertRouter.COOL + 0.3)
		_gun = SHORT if _gun == LONG else LONG
		await _until(func() -> bool: return _r.experts.any(func(x: ExpertRouter.Expert) -> bool: return x.is_now == ExpertRouter.Is.HELD), 4.0)
		await _secs(0.2)
		for x in _r.experts:
			if x.is_now == ExpertRouter.Is.HELD:
				_kill(x)
				break
		await _secs(0.2)
	_check(got[0] == 1, "the fourth statue is an achievement", "(%d broken)" % _r.errors)
	GameState.routing_error.disconnect(note)
	await _clear()

func _real() -> void:
	print("-- Mistral Cryo-Core")
	_p.global_position = Vector3(0, 0, 400)
	var lvl: Node3D = load("res://scenes/levels/level_mistral.tscn").instantiate()
	add_child(lvl)
	await _secs(1.5)
	var r := lvl.get_node_or_null("ExpertRouter") as ExpertRouter
	_check(r != null and r._all_in(), "it has a router and eight experts")
	var roster := 0
	for e: Dictionary in LevelDefs.get_def("mistral")["enemies"]:
		roster += int(e.get("count", 1))
	_check(is_equal_approx(GameState.level_par_time("mistral"), 75.0 + 7.0 * (roster + 8)), "and the time to beat allows for them")
	if r == null:
		return
	var space := get_world_3d().direct_space_state
	var tight: Array[String] = []
	var off := 0.0
	for x in r.experts:
		off = maxf(off, AssemblyLine._flat(x.robot.global_position, x.tank.global_position))
	_check(off < 0.05, "everyone in the middle of a tank", "(%.2f m off at most)" % off)
	for i in r.experts.size():
		var x := r.experts[i]
		var q := PhysicsShapeQueryParameters3D.new()
		var c := CylinderShape3D.new()
		c.radius = ExpertRouter.TANK_R + 0.5
		c.height = 4.2
		q.shape = c
		q.transform.origin = x.tank.global_position + Vector3.UP * 2.3
		q.collision_mask = 1
		q.exclude = [x.tank.get_rid()]
		if not space.intersect_shape(q, 1).is_empty():
			tight.append(x.kind)
	_check(tight.is_empty(), "every tank stands free", ", ".join(tight))
	var gun := [LONG]
	r.reads = func() -> int: return gun[0]
	# Alone in the lab, with the player where the core is.
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_p.global_position = Vector3(6, 0.1, 17)
	GameState.complete_task("pump_a")
	GameState.complete_task("pump_b")
	await _until(func() -> bool: return r.on, 3.0)
	_check(r.on, "both pumps vented and it is on")
	var stuck: Array[String] = []
	while not r.alive().is_empty():
		await _until(func() -> bool: return not r.awake().is_empty() or r.done, 6.0)
		if r.awake().is_empty():
			break
		var x := r.awake()[0]
		# The far end of the lab from its tank, and no reach to speak of: a gunner shoots 36 m
		# and would have stayed where it was.
		x.robot.attack_range = 4.0
		x.robot.preferred_range = 3.0
		_p.global_position = Vector3(-24.0 if x.tank.global_position.x > 0.0 else 24.0, 0.1, 18.0)
		x.robot.hear(_p.global_position, _p)
		var from := x.tank.global_position
		if not await _until(func() -> bool: return not is_instance_valid(x.robot) or AssemblyLine._flat(x.robot.global_position, from) > 3.0, 10.0):
			stuck.append(x.kind)
		_kill(x)
		await _secs(0.2)
	_check(stuck.is_empty(), "every one of them walks out of its tank", ", ".join(stuck))
	await _secs(0.5)
	_check(r.done and not GameState.is_task_done("core"), "the eight are down, the core stands")
	var core: ObjectiveCore = r._core
	_check(core != null and not core.hp.invulnerable, "open")
	if core != null:
		core.hp.apply_damage(9999.0, null)
	_check(GameState.is_task_done("core"), "and the mission goes on")
	LevelIds.unload(lvl)
	await _secs(0.3)
