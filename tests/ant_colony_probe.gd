extends Node3D
## Probe: THE COLONY (scripts/systems/ant_colony.gd), Relay Node 9's ants, on a bare floor with a
## player who is put where the feet should be.
## (1) scout: one ant is out; it smells the trail, runs home, and a column comes down it. Shot on
##     its way home it tells nobody.
## (2) bite: the column follows the trail and not the shortest way, and bites who stands at its end.
## (3) ring: who runs one and walks off is left alone: they go round, tire, fall on their backs,
##     and the nest is that many short. An empty nest falls and counts for the task.
## (4) shot: an ant that is shot is printed again and pays less the second time, also out of a ring.
## (5) gap: over 5 m without a trail they do not come, and go home.
## (6) jam: a beacon wipes the trail and breaks the ring.
## (7) others: an EMP stops one in the ring and it walks on after; a hijacked one is let go.
## (8) debugger: comes when a nest is gone, opens the ring it hangs over, and does not when shot.
## (9) level: hivemind has its nests, room for a ring at each, a way from each to the start, and
##     the PRIME waits for them.
## (10) cost: what 18 ants take of a tick.
##   godot --headless --path . --audio-driver Dummy res://tests/ant_colony_probe.tscn [-- only=ring,...]

const LevelIds := preload("res://tests/level_ids.gd")
const TickClock := preload("res://tests/tick_clock.gd")
const PACE := 4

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
var _only: PackedStringArray = []
var _p: Dummy
var _c: AntColony

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, " ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

func _want(part: String) -> bool:
	if _only.is_empty() or _only.has(part):
		print("-- ", part)
		return true
	return false

func _until(what: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _secs(s: float) -> void:
	await _until(func() -> bool: return false, s)

## The player runs through `way` at 8 m/s.
func _run_to(way: Array) -> void:
	for to: Vector3 in way:
		while _p.global_position.distance_to(to) > 0.01:
			_p.global_position = _p.global_position.move_toward(to, 8.0 * get_physics_process_delta_time())
			await get_tree().physics_frame

func _circle(centre: Vector3, r: float) -> Array:
	var out := []
	var from := _p.global_position - centre
	var a0 := atan2(from.z, from.x)
	for i in range(0, 53):
		var a := a0 + TAU * i / 48.0
		out.append(centre + Vector3(cos(a) * r, 0, sin(a) * r))
	return out

func _new(nests: Array, brood: int, at: Vector3) -> void:
	if is_instance_valid(_c):
		_c.free()
	for z in get_tree().get_nodes_in_group("jam_zone"):
		z.free()
	_p.global_position = at
	_p.hp.current_health = _p.hp.max_health
	GameState.reset_tasks()
	GameState.register_task("colony", "Colony", float(nests.size()))
	_c = AntColony.new()
	_c.nests_at = nests
	_c.brood = brood
	_c.task = "colony"
	_c.exact = true # as many as the probe says, on any difficulty
	add_child(_c)
	await get_tree().physics_frame

func _doing(what: int) -> Array:
	return _c.ants.filter(func(a: AntColony.Ant) -> bool: return a.does == what)

## A column of the first nest is on the player's trail.
func _column(limit := 30.0) -> bool:
	return await _until(func() -> bool: return _doing(AntColony.Does.TRAIL).size() + _doing(AntColony.Does.BITE).size() >= 2, limit)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	Engine.time_scale = PACE
	Engine.physics_ticks_per_second = 60 * PACE
	Engine.max_physics_steps_per_frame = PACE
	seed(5)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events")
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(160, 1, 160)
	cs.shape = bs
	b.position.y = -0.5
	b.add_child(cs)
	add_child(b)
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-75, 0, -75), Vector3(-75, 0, 75), Vector3(75, 0, 75), Vector3(75, 0, -75)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nm
	add_child(region)
	_p = Dummy.new()
	add_child(_p)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 40, 0)
	add_child(cam)
	await _secs(0.3)

	if _want("scout"):
		await _scout()
	if _want("bite"):
		await _bite()
	if _want("ring"):
		await _ring()
	if _want("shot"):
		await _shot()
	if _want("gap"):
		await _gap()
	if _want("jam"):
		await _jam()
	if _want("others"):
		await _others()
	if _want("debugger"):
		await _debugger()
	if _want("cost"):
		await _cost()
	if is_instance_valid(_c):
		_c.free()
	_p.free()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	if _want("level"):
		await _level()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	get_tree().quit(0 if _fails.is_empty() else 1)

const NEST := Vector3(0, 0, -20)

func _scout() -> void:
	await _new([NEST], 6, Vector3(40, 0, 40))
	_check(await _until(func() -> bool: return _doing(AntColony.Does.SCOUT).size() == 1, 8.0), "one ant goes out")
	await _secs(8.0)
	_check(_c.ants.size() == 1, "and no more while it finds nothing", "(%d)" % _c.ants.size())
	var seen := {"found": 0, "raid": 0, "first": false}
	_c.found.connect(func(_n: AntColony.Nest) -> void:
		seen["found"] += 1
		seen["first"] = seen["raid"] == 0 and _doing(AntColony.Does.REPORT).size() == 1)
	_c.raided.connect(func(_n: AntColony.Nest, how_many: int) -> void:
		if seen["raid"] == 0: # the first time: later some are still out
			seen["raid"] = how_many)
	_p.global_position = Vector3(-14, 0, -8)
	await _run_to([Vector3(14, 0, -8), Vector3(14, 0, 10)])
	_check(await _until(func() -> bool: return seen["found"] > 0, 25.0), "it smells a trail that is laid past the nest")
	_check(seen["first"], "and runs home first")
	_check(await _until(func() -> bool: return seen["raid"] > 0, 12.0) and seen["raid"] == 5, "then the rest come out", "(%d)" % seen["raid"])
	_check(await _until(func() -> bool: return _c.ants.size() == 6, 6.0), "all six are out")
	# One that does not get home.
	await _new([NEST], 6, Vector3(-14, 0, -8))
	seen["raid"] = 0
	_c.raided.connect(func(_n: AntColony.Nest, how_many: int) -> void: seen["raid"] = how_many)
	seen["shot"] = 0
	_c.found.connect(func(_n: AntColony.Nest) -> void:
		if seen["shot"] == 0:
			seen["shot"] = 1
			await _secs(0.4)
			for a: AntColony.Ant in _doing(AntColony.Does.REPORT):
				seen["shot"] += 1
				a.robot.hp.apply_damage(500.0, _p))
	await _run_to([Vector3(14, 0, -8), Vector3(14, 0, 10)])
	await _until(func() -> bool: return seen["shot"] > 0, 25.0)
	await _secs(4.0)
	_check(seen["shot"] == 2 and seen["raid"] == 0, "shot on its way home it tells nobody", "(%s)" % seen)

func _bite() -> void:
	# Somebody who came and has not moved for longer than a trail lasts.
	await _new([NEST], 6, Vector3(0, 0, 2))
	await _run_to([Vector3(0, 0, -9)])
	_c.nests[0].rest = AntTrail.LIFE + 4.0
	await _secs(AntTrail.LIFE + 3.0)
	var came := {"n": 0}
	_c.raided.connect(func(_n: AntColony.Nest, how_many: int) -> void: came["n"] = maxi(came["n"], how_many))
	_check(await _until(func() -> bool: return came["n"] > 0, 25.0), "who stands still is smelled too, and told of before it is bitten", "(%d)" % came["n"])
	await _new([NEST], 6, Vector3(-14, 0, -10))
	await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 22), Vector3(-10, 0, 22)])
	var got := await _column()
	_check(got, "a column is on the trail")
	var far := {"x": -99.0}
	var had := _p.hp.current_health
	await _until(func() -> bool:
		for a: AntColony.Ant in _doing(AntColony.Does.TRAIL):
			if a.robot.global_position.z > 0.0 and a.robot.global_position.z < 18.0:
				far["x"] = maxf(far["x"], a.robot.global_position.x)
		return _p.hp.current_health < had, 25.0)
	_check(_p.hp.current_health < had, "it bites who stands at the end of it")
	_check(far["x"] > 9.0, "having gone the way the feet went", "(x %.1f)" % far["x"])
	# It sees nobody: a pounce, and it has to smell for the trail again.
	var longest := {"t": 0.0, "n": 0}
	await _until(func() -> bool:
		longest["n"] = maxi(longest["n"], _doing(AntColony.Does.BITE).size())
		for a: AntColony.Ant in _doing(AntColony.Does.BITE):
			longest["t"] = maxf(longest["t"], a.t)
		return false, 6.0)
	_check(longest["n"] > 0 and longest["t"] < 4.0, "none of them hangs on", "(%.1f s at most, %d at once)" % [longest["t"], longest["n"]])
	await _run_to([Vector3(-30, 0, 22), Vector3(-30, 0, -10)])
	had = _p.hp.current_health
	await _run_to([Vector3(-30, 0, -40), Vector3(-10, 0, -40)])
	_check(_p.hp.current_health == had, "who runs gets away from them")
	_check(_doing(AntColony.Does.TRAIL).size() + _doing(AntColony.Does.LOST).size() >= 3, "and has them on the trail again", "(%d)" % _doing(AntColony.Does.TRAIL).size())

func _ring() -> void:
	await _new([NEST], 6, Vector3(-14, 0, -10))
	var falls := {"n": 0, "nest": 0, "rings": 0}
	_c.spent.connect(func(_a: AntColony.Ant) -> void: falls["n"] += 1)
	_c.fell.connect(func(_n: AntColony.Nest) -> void: falls["nest"] += 1)
	_c.ring_closed.connect(func(_r: AntTrail.Ring) -> void: falls["rings"] += 1)
	await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 10)])
	await _run_to(_circle(Vector3(6, 0, 10), 4.0))
	_check(falls["rings"] == 1, "a ring closes")
	await _run_to([Vector3(24, 0, 22)])
	var had := _p.hp.current_health
	_check(await _until(func() -> bool: return _doing(AntColony.Does.ROUND).size() >= 5, 40.0), "the column goes round in it", "(%d)" % _doing(AntColony.Does.ROUND).size())
	var a: AntColony.Ant = _doing(AntColony.Does.ROUND)[0] if not _doing(AntColony.Does.ROUND).is_empty() else null
	if a != null:
		var turned := 0.0
		var last := a.robot.global_position - Vector3(6, 0, 10)
		var worst := 0.0
		while a.does == AntColony.Does.ROUND and turned < TAU * 30.0:
			await get_tree().physics_frame
			var off := a.robot.global_position - Vector3(6, 0, 10)
			turned += absf(Vector2(last.x, last.z).angle_to(Vector2(off.x, off.z)))
			worst = maxf(worst, absf(Vector2(off.x, off.z).length() - 4.0))
			last = off
		_check(turned > TAU * 1.5, "more than once", "(%.1f times)" % (turned / TAU))
		_check(worst < 1.6, "on the ring", "(%.1f m off at most)" % worst)
	_check(await _until(func() -> bool: return falls["n"] == 6, 40.0), "until each falls on its back", "(%d)" % falls["n"])
	_check(_p.hp.current_health == had, "and nobody has come for who walked off")
	_check(await _until(func() -> bool: return falls["nest"] == 1, 5.0) and GameState.is_task_done("colony"), "the nest is empty, falls, and that is the task")
	_check(await _until(func() -> bool: return _c.ants.is_empty(), 8.0), "nothing of them is left lying")

func _shot() -> void:
	await _new([NEST], 6, Vector3(-14, 0, -10))
	await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 10)])
	await _run_to(_circle(Vector3(6, 0, 10), 4.0))
	await _run_to([Vector3(24, 0, 22)])
	await _until(func() -> bool: return _doing(AntColony.Does.ROUND).size() >= 5, 40.0)
	var nest: AntColony.Nest = _c.nests[0]
	var first: AntColony.Ant = _doing(AntColony.Does.ROUND)[0] if not _doing(AntColony.Does.ROUND).is_empty() else null
	if first == null:
		_check(false, "an ant in a ring to shoot")
		return
	var ring := first.ring
	var walking := ring.ants
	var pay: int = first.robot.score_value
	first.robot.hp.apply_damage(500.0, _p)
	await _secs(0.2)
	_check(ring.ants == walking - 1 and nest.brood == 6, "one that is shot in the ring is not missing in the nest")
	var before := _c.printed
	_check(await _until(func() -> bool: return _c.printed > before, AntColony.PRINT + 4.0), "it is printed again")
	await _until(func() -> bool: return _c.ants.any(func(x: AntColony.Ant) -> bool: return x.does == AntColony.Does.SCOUT), 12.0)
	var second: Array = _doing(AntColony.Does.SCOUT)
	_check(not second.is_empty() and (second[0] as AntColony.Ant).robot.score_value < pay, "and worth less")

func _gap() -> void:
	await _new([NEST], 6, Vector3(-14, 0, -10))
	await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 4)])
	_p.global_position = Vector3(10, 0, 10)
	await _run_to([Vector3(10, 0, 20)])
	var had := _p.hp.current_health
	_check(await _column(), "a column is on the trail")
	var lost := await _until(func() -> bool: return _doing(AntColony.Does.LOST).size() >= 2, 20.0)
	_check(lost, "where 6 m of it are missing they look about")
	_check(await _until(func() -> bool: return _doing(AntColony.Does.HOME).size() >= 2, 12.0), "and go home")
	_check(_p.hp.current_health == had, "without having bitten anybody")
	_check(await _until(func() -> bool: return _c.ants.size() <= 2, 20.0) and (_c.nests[0] as AntColony.Nest).brood == 6, "where they are all still counted")

func _jam() -> void:
	await _new([NEST], 6, Vector3(-14, 0, -10))
	await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 10)])
	await _run_to(_circle(Vector3(6, 0, 10), 4.0))
	await _run_to([Vector3(24, 0, 22)])
	await _until(func() -> bool: return _doing(AntColony.Does.ROUND).size() >= 4, 40.0)
	var n := _doing(AntColony.Does.ROUND).size()
	var z := JamZone.new()
	z.radius = 3.0
	z.lifetime = 3.0
	z.position = Vector3(2, 0, 10)
	add_child(z)
	await _secs(0.6)
	_check(n >= 4 and _doing(AntColony.Does.ROUND).is_empty() and _doing(AntColony.Does.LOST).size() >= n - 1, "a beacon on the ring lets them out", "(%d, %d lost)" % [n, _doing(AntColony.Does.LOST).size()])
	var t: AntTrail = _c.trails.values()[0]
	_check(t.nearest(Vector3(2, 0, 10), 1.5, _c.now) < 0.0, "and wipes what is on the floor there")

func _others() -> void:
	await _new([NEST], 6, Vector3(-14, 0, -10))
	await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 10)])
	await _run_to(_circle(Vector3(6, 0, 10), 4.0))
	await _run_to([Vector3(24, 0, 22)])
	await _until(func() -> bool: return _doing(AntColony.Does.ROUND).size() >= 4, 40.0)
	if _doing(AntColony.Does.ROUND).size() < 2:
		_check(false, "ants in a ring")
		return
	var a: AntColony.Ant = _doing(AntColony.Does.ROUND)[0]
	var b: AntColony.Ant = _doing(AntColony.Does.ROUND)[1]
	a.robot.emp_disable(2.0)
	await _secs(0.5)
	var at := a.robot.global_position
	await _secs(1.0)
	_check(a.robot.global_position.distance_to(at) < 0.3, "an EMP stops one")
	await _secs(1.5)
	_check(a.does == AntColony.Does.ROUND and a.robot.global_position.distance_to(at) > 1.0, "and it walks on after")
	var ring := b.ring
	var had := ring.ants
	b.robot.hijack(6.0)
	await _secs(0.5)
	_check(ring.ants == had - 1 and not b in _c.ants and b.robot.driver == null, "one that is hijacked is out of it")

func _debugger() -> void:
	for shot: bool in [false, true]:
		await _new([NEST, Vector3(-30, 0, -30)], 5, Vector3(-14, 0, -10))
		var saw := {"open": 0, "spent": 0}
		_c.debugged.connect(func(_r: AntTrail.Ring) -> void: saw["open"] += 1)
		_c.spent.connect(func(_a: AntColony.Ant) -> void: saw["spent"] += 1)
		await _run_to([Vector3(10, 0, -10), Vector3(10, 0, 10)])
		await _run_to(_circle(Vector3(6, 0, 10), 4.0))
		await _run_to([Vector3(24, 0, 22)])
		await _until(func() -> bool: return _doing(AntColony.Does.ROUND).size() >= 3, 40.0)
		if not shot:
			await _secs(1.0)
			_check(_c.debugger == null, "none while all the nests stand")
		_c.nests[1].inside = 0
		_c._fall(_c.nests[1])
		_check(await _until(func() -> bool: return _c.debugger != null, 3.0), "it comes when one is gone and a ring has ants in it")
		if _c.debugger == null:
			return
		var over := func() -> float:
			var off := _c.debugger.global_position - Vector3(6, 0, 10)
			return Vector2(off.x, off.z).length()
		_check(await _until(func() -> bool: return _c.debugger != null and over.call() < 1.0, 12.0), "and flies to the ring")
		if shot:
			_c.debugger.hp.apply_damage(500.0, _p)
			await _until(func() -> bool: return saw["spent"] > 0 or saw["open"] > 0, 15.0)
			_check(saw["open"] == 0 and saw["spent"] > 0, "shot down it opens nothing", "(%s)" % saw)
			_check(_c.debugger == null, "and the next takes its time")
		else:
			_check(await _until(func() -> bool: return saw["open"] == 1, AntColony.BREAK + 2.0), "it opens the ring")
			await _secs(0.4)
			_check(_doing(AntColony.Does.ROUND).is_empty() and _doing(AntColony.Does.LOST).size() + _doing(AntColony.Does.TRAIL).size() >= 2, "and the ants are out of it")

func _cost() -> void:
	await _new([NEST, Vector3(20, 0, -20), Vector3(-20, 0, -20)], 6, Vector3(-25, 0, -10))
	await _run_to([Vector3(25, 0, -10), Vector3(10, 0, 10)])
	await _run_to(_circle(Vector3(6, 0, 10), 4.0))
	await _run_to([Vector3(24, 0, 22)])
	await _until(func() -> bool: return _c.ants.size() >= 14, 60.0)
	var n := _c.ants.size()
	var us: Array[float] = []
	for i in 240:
		await get_tree().physics_frame
		us.append(_c.cost_us)
	us.sort()
	print("  .. %d ants: the colony's own share of a tick %.0f us in the middle, %.0f at the 95th, %.0f at most" % [n, us[120], us[228], us[-1]])
	_check(n >= 12 and us[120] < 1500.0, "18 ants take less than 1.5 ms of a tick")
	# Ten in one ring are an achievement, also when there were none of them a tick ago.
	var said := {"n": 0}
	GameState.circular_reasoning.connect(func() -> void: said["n"] += 1)
	_p.global_position = Vector3(6, 0, -14)
	await _run_to(_circle(Vector3(6, 0, -10), 4.0))
	var ring: AntTrail.Ring = (_c.trails.values()[0] as AntTrail).rings.back()
	_c.most_round = 0
	said["n"] = 0 # ten of the 18 may have been round one by themselves meanwhile
	for a: AntColony.Ant in _c.ants.filter(func(x: AntColony.Ant) -> bool: return x.does != AntColony.Does.BACK).slice(0, 12):
		a.ring = ring
		ring.ants += 1
		_c._now(a, AntColony.Does.ROUND)
	await _secs(0.5)
	_check(said["n"] == 1, "twelve in one ring at once are circular reasoning", "(%d in it, %d)" % [_c.most_round, said["n"]])

func _level() -> void:
	var lvl: Node = (load("res://scenes/levels/level_hivemind.tscn") as PackedScene).instantiate()
	add_child(lvl)
	for i in 90:
		await get_tree().physics_frame
	var c := lvl.find_children("*", "AntColony", true, false)
	_check(c.size() == 1 and (c[0] as AntColony).nests.size() == 3, "Relay Node 9 has three nests")
	if c.is_empty():
		LevelIds.unload(lvl)
		return
	var colony: AntColony = c[0]
	var def: Dictionary = LevelDefs.get_def("hivemind")
	var map := get_viewport().world_3d.navigation_map
	var space := get_viewport().world_3d.direct_space_state
	for nest: AntColony.Nest in colony.nests:
		var way := NavigationServer3D.map_get_path(map, nest.door(), def["spawn"], true)
		_check(way.size() > 1 and way[-1].distance_to(def["spawn"]) < 3.0, "from nest %d there is a way to the start" % (nest.index + 1))
		# A ring of 3 m somewhere within 14 m of it that nothing stands in the way of.
		var room := 0
		for i in 400:
			var at := nest.global_position + Vector3(randf_range(-14, 14), 0, randf_range(-14, 14))
			var free := true
			for k in 16:
				var a := TAU * k / 16.0
				var q := PhysicsShapeQueryParameters3D.new()
				var s := SphereShape3D.new()
				s.radius = 0.45
				q.shape = s
				q.transform = Transform3D(Basis(), at + Vector3(cos(a) * 3.0, 0.8, sin(a) * 3.0))
				q.collision_mask = 1
				if absf(at.x) > 31.0 or absf(at.z) > 31.0 or not space.intersect_shape(q, 1).is_empty():
					free = false
					break
			room += 1 if free else 0
		_check(room >= 20, "and room to run a ring near it", "(%d of 400 places)" % room)
	var prime := {}
	for t in def["tasks"]:
		if t["type"] == "assassinate":
			prime = t
	_check((prime.get("after", []) as Array).has("colony"), "the PRIME waits for the colony")
	_check(not def["tasks"].any(func(t: Dictionary) -> bool: return t["type"] == "kill_all"), "and nobody has to shoot what is printed again")
	LevelIds.unload(lvl)
	await get_tree().process_frame
