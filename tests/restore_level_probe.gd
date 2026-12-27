extends Node3D
## Restore Point 03:13 can be finished, and needs both of its times. The real level
## is measured on a CELL grid in each time (a player-sized capsule against the world
## and the sheets that stop a player, and the melt), then flood-filled from the spawn
## with slips wherever TimeSlip would allow one on the spot:
##   - neither time alone leads out of the intake or past the coolant hall;
##   - with both, the log and every sleeper are in reach before the order room
##     opens, the order room only after them, the east wing only after the order;
##   - nothing a task stands on is buried in the time it is used in, and no robot
##     wakes inside something;
##   - the run out can be made at a walk while time flips by itself, on dry floor,
##     inside the purge clock, whichever moment of a flip it starts on.
## Then the mission is played on a fresh copy, from the first slip to the portal.
##   godot --headless --path . --audio-driver Dummy res://tests/restore_level_probe.tscn

const CELL := 0.5
const WALK := 5.5            ## Player.walk_speed: no sprint, no dash
const EAST_ROOM := Vector3(16, 0, 34)

var _fails: Array[String] = []
var _slip: TimeSlip
var _nx := 0
var _nz := 0
var _half := Vector2.ZERO
var _free: Array = [PackedByteArray(), PackedByteArray()]

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _ready() -> void:
	await _frames(5)
	var def := LevelDefs.get_def("restore")
	var lvl: Node = (load("res://scenes/levels/level_restore.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	(GameState.primary_player().get("hp") as Damageable).invulnerable = true
	await _frames(90)
	_slip = TimeSlip.in_tree(get_tree())
	var fs: Vector2 = def["floor_size"]
	_half = fs * 0.5
	_nx = int(fs.x / CELL)
	_nz = int(fs.y / CELL)
	var walls: Array = get_tree().get_nodes_in_group("firewall").filter(func(f) -> bool: return not (f as FirewallBarrier).opens_on.is_empty())
	_check(walls.size() == 2, "two firewalls wait on a task")

	print("-- before the order room")
	await _measure()
	var spawn: Vector3 = def["spawn"]
	var tasks := {}
	for t in def["tasks"]:
		tasks[t["id"]] = t
	var log_at: Vector3 = tasks["log"]["pos"]
	var order_at: Vector3 = tasks["witness"]["pos"]
	var only_now := _fill(spawn, [TimeSlip.NOW])
	_check(not _near(only_now, TimeSlip.NOW, Vector3(-16, 0, -36), 2.0), "the present alone does not leave the intake")
	var both := _fill(spawn, [TimeSlip.NOW, TimeSlip.PAST])
	var hall := _fill(Vector3(-16, 0, -36), [TimeSlip.PAST])
	_check(not _near(hall, TimeSlip.PAST, Vector3(-8, 0, -9), 2.0), "03:13 alone does not leave the cradle hall")
	var coolant_now := _fill(Vector3(-8, 0, -9), [TimeSlip.NOW])
	var coolant_past := _fill(Vector3(-8, 0, -9), [TimeSlip.PAST])
	_check(not _near(coolant_now, TimeSlip.NOW, Vector3(-16, 0, 7.5), 2.0) and not _near(coolant_past, TimeSlip.PAST, Vector3(-16, 0, 7.5), 2.0), "neither time alone crosses the coolant hall")
	_check(_near(both, TimeSlip.PAST, log_at, 1.6), "with both, the log is in reach at 03:13")
	var sleepers := get_tree().get_nodes_in_group("sleeper_cradle")
	var reach := sleepers.filter(func(c) -> bool: return _near(both, TimeSlip.PAST, c.global_position - c.global_basis.z * 2.0, 1.0))
	var need := int(tasks["unmake"]["count"])
	_check(reach.size() == sleepers.size() and sleepers.size() >= need * 2, "so is every sleeper (%d of %d, %d needed)" % [reach.size(), sleepers.size(), need])
	_check(not _near(both, TimeSlip.PAST, order_at, 4.0) and not _near(both, TimeSlip.NOW, order_at, 4.0), "the order room is shut")

	print("-- nothing buried")
	for id in ["log", "witness"]:
		_check(_near(_all(TimeSlip.PAST), TimeSlip.PAST, tasks[id]["pos"], 1.0), "%s has room to stand at it at 03:13" % id)
	for sp in lvl.find_children("*", "EnemySpawner", true, false):
		var at := (sp as Node3D).global_position
		# At its own height: the drones hover at 3 m, and a "count" scatters them over a 2.2 m wreck
		# now and then.
		if _slip.blocked(at, TimeSlip.NOW) != "":
			_check(false, "robot at %s wakes in something" % at)
	for c in sleepers:
		_check(is_instance_valid((c as SleeperCradle).sleeper), "sleeper at %s is there" % (c as Node3D).global_position)

	print("-- the order room")
	for w: FirewallBarrier in walls:
		if "log" in w.opens_on:
			w.open()
	await _frames(5)
	await _measure()
	both = _fill(spawn, [TimeSlip.NOW, TimeSlip.PAST])
	_check(_near(both, TimeSlip.PAST, order_at, 1.6), "opened, the order console is in reach")
	_check(not _near(both, TimeSlip.NOW, EAST_ROOM, 2.0) and not _near(both, TimeSlip.PAST, EAST_ROOM, 2.0), "the east wing is still shut")

	print("-- the run")
	for w: FirewallBarrier in walls:
		w.open()
	await _frames(5)
	await _measure()
	var out: Dictionary = tasks["escape"]
	var limit := float(out["seconds"])
	var worst := 0.0
	for k in 6:
		var lead := TimeSlip.FLIP_EVERY * 2.0 * float(k) / 6.0
		var t := _run(order_at, out["pos"], float(out["radius"]), lead, limit)
		worst = maxf(worst, t)
	_check(worst < limit * 0.75, "out at a walk in %.1f s at worst, %.0f s on the clock" % [worst, limit])
	var one_time := _fill(order_at, [TimeSlip.NOW])
	_check(not _near(one_time, TimeSlip.NOW, out["pos"], 3.0), "and not without the flips")

	preload("res://tests/level_ids.gd").unload(lvl)
	await _frames(3)
	await _mission(def, tasks)
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

## The mission from the first slip to the portal, on a fresh copy: the real player,
## the real key, the real tasks. It is set down where the flood fill above says it
## can walk; the robots are awake and shooting, and it does not die of them.
func _mission(def: Dictionary, tasks: Dictionary) -> void:
	print("-- the mission, start to portal")
	GameState.set_state(GameState.State.PLAYING)
	var lvl: Node = (load("res://scenes/levels/level_restore.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var p := GameState.primary_player() as Node3D
	(p.get("hp") as Damageable).invulnerable = true
	await _frames(60)
	_slip = TimeSlip.in_tree(get_tree())
	var portal := lvl.find_children("*", "Portal", true, false)[0] as Portal
	var out_ok := [false]
	portal.completed.connect(func() -> void: out_ok[0] = true)
	var paradox := [0]
	var on_paradox := func() -> void: paradox[0] += 1
	GameState.paradox.connect(on_paradox)
	var trips := 0
	# Every sleeper: a trip each, back to the present between them.
	for c: SleeperCradle in get_tree().get_nodes_in_group("sleeper_cradle"):
		p.global_position = c.global_position - c.global_basis.z * 2.2 + Vector3.UP * 0.1
		await _frames(2)
		if not await _slip_to(TimeSlip.PAST):
			_check(false, "slip in at the cradle %s" % c.global_position)
			continue
		trips += 1
		c.hp.apply_damage(SleeperCradle.HEALTH + 1.0, p)
		await _frames(2)
		await _slip_to(TimeSlip.NOW)
		if trips == int(tasks["unmake"]["count"]):
			_check(GameState.is_task_done("unmake") and paradox[0] == 0, "%d sleepers are enough for the task" % trips)
	await _frames(10)
	_check(paradox[0] == 1, "all %d of them make one PARADOX (%d)" % [trips, paradox[0]])
	var walls := get_tree().get_nodes_in_group("firewall").filter(func(f) -> bool: return not (f as FirewallBarrier).opens_on.is_empty())
	var shut := func(id: String) -> bool:
		return walls.any(func(w) -> bool: return is_instance_valid(w) and id in w.opens_on and not w.is_open)
	_check(shut.call("log"), "the order room waits for the log")
	await _stand(p, tasks["log"]["pos"], "log")
	_check(not shut.call("log") and shut.call("witness"), "the log opens it, and the east wing waits for the order")
	_check(not _slip.collapsing, "time holds until then")
	await _stand(p, tasks["witness"]["pos"], "witness")
	_check(not shut.call("witness") and _slip.collapsing, "the order opens the east wing, and time comes loose")
	_check(portal._locked, "the portal is shut until you are out")
	var flips := [0]
	_slip.slipped.connect(func(_e: int) -> void: flips[0] += 1)
	for i in int(TimeSlip.FLIP_EVERY * 2.5 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	_check(flips[0] == 2 and not _slip.request_slip(), "it flips by itself (%d in 2.5 turns), and the key is dead" % flips[0])
	p.global_position = (tasks["escape"]["pos"] as Vector3) + Vector3.UP * 0.1
	for i in 240:
		await get_tree().physics_frame
		if GameState.all_tasks_done() and not portal._locked:
			break
	_check(GameState.all_tasks_done(), "every task is done: left %s" % [GameState.incomplete_task_labels()])
	_check(not portal._locked, "the portal opens")
	p.global_position = (def["exit"] as Vector3)
	for i in 60:
		await get_tree().physics_frame
		if out_ok[0]:
			break
	_check(out_ok[0], "and takes you out")
	GameState.paradox.disconnect(on_paradox)

func _slip_to(ep: int) -> bool:
	for i in 60 * 40: # the clock needs time to refill between trips
		if _slip.epoch == ep:
			return true
		_slip.request_slip()
		await get_tree().physics_frame
	return _slip.epoch == ep

func _stand(p: Node3D, at: Vector3, id: String) -> void:
	while _slip.clock < _slip.budget: # start on a full clock, as a player would
		await get_tree().physics_frame
	# Put there only now: robots shove a player who stands about for 15 s.
	p.global_position = at + Vector3(0.0, 0.1, -1.3)
	p.set("velocity", Vector3.ZERO)
	await get_tree().physics_frame
	var ok := await _slip_to(TimeSlip.PAST)
	var t := 0.0
	while ok and t < 25.0 and not GameState.is_task_done(id):
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	_check(GameState.is_task_done(id), "%s done in %.1f s at 03:13 (stood %.1f m off)" % [id, t, Vector2(p.global_position.x - at.x, p.global_position.z - at.z).length()])
	await _frames(5)
	if not _slip.collapsing:
		await _slip_to(TimeSlip.NOW)

func _at(i: int) -> Vector3:
	return Vector3((float(i % _nx) + 0.5) * CELL - _half.x, 0.0, (float(i / _nx) + 0.5) * CELL - _half.y)

func _cell(p: Vector3) -> int:
	return clampi(int((p.z + _half.y) / CELL), 0, _nz - 1) * _nx + clampi(int((p.x + _half.x) / CELL), 0, _nx - 1)

## Which cells a player can stand in, in each time: asked of the physics world, not
## of TimeSlip, so the two are checked against each other.
func _measure() -> void:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | FirewallBarrier.FIREWALL_LAYER
	var differs := 0
	for ep in 2:
		_slip._go(ep)
		await _frames(3)
		var space := get_world_3d().direct_space_state
		var f := PackedByteArray()
		f.resize(_nx * _nz)
		for i in f.size():
			var p := _at(i)
			q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 1.0)
			var why := _slip.blocked(p, ep)
			var solid := not space.intersect_shape(q, 1).is_empty()
			f[i] = 0 if solid or why == "molten" else 1
			if solid != (why == "solid") and not solid:
				differs += 1
		_free[ep] = f
	_slip._go(TimeSlip.NOW)
	await _frames(3)
	# BODY_R is a little fat on purpose: only the rim of a box may differ.
	_check(differs < 700, "TimeSlip's own map of what stands where agrees with the physics (%d rim cells)" % differs)

func _all(ep: int) -> Array:
	return [_free[0], _free[1]] if ep >= 0 else []

func _fill(from: Vector3, epochs: Array) -> Array:
	var seen: Array = [PackedByteArray(), PackedByteArray()]
	for ep in 2:
		seen[ep].resize(_nx * _nz)
	var open: Array[Vector2i] = []
	for ep in epochs:
		if ep == epochs[0]:
			open.append(Vector2i(_cell(from), ep))
			seen[ep][_cell(from)] = 1
	while not open.is_empty():
		var c: Vector2i = open.pop_back()
		var x := c.x % _nx
		var z := c.x / _nx
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var i: int = c.x + d[0] + d[1] * _nx
			if x + d[0] < 0 or x + d[0] >= _nx or z + d[1] < 0 or z + d[1] >= _nz:
				continue
			if _free[c.y][i] == 1 and seen[c.y][i] == 0:
				seen[c.y][i] = 1
				open.append(Vector2i(i, c.y))
		var o := 1 - c.y
		if o in epochs and _free[o][c.x] == 1 and seen[o][c.x] == 0:
			seen[o][c.x] = 1
			open.append(Vector2i(c.x, o))
	return seen

func _near(seen: Array, ep: int, p: Vector3, r: float) -> bool:
	var n := int(ceil(r / CELL))
	for dz in range(-n, n + 1):
		for dx in range(-n, n + 1):
			var q := p + Vector3(dx, 0, dz) * CELL
			if seen[ep][_cell(q)] == 1:
				return true
	return false

## Seconds to walk from `from` into the ring at `to` while time flips every
## FLIP_EVERY, `lead` seconds into the cycle at the start. Everyone who could be
## anywhere is tracked at once; a flip drops whoever stands in something or over
## the melt in the time that comes. INF when nobody makes it.
func _run(from: Vector3, to: Vector3, r: float, lead: float, limit: float) -> float:
	var here := PackedByteArray()
	here.resize(_nx * _nz)
	var ep := int(lead / TimeSlip.FLIP_EVERY) % 2
	var edge: Array[int] = []
	for i in here.size():
		if _at(i).distance_to(Vector3(from.x, 0, from.z)) < 1.5 and _free[0][i] == 1 and _free[1][i] == 1:
			here[i] = 1
			edge.append(i)
	var t := 0.0
	var flat := Vector3(to.x, 0, to.z)
	while t < limit:
		t += CELL / WALK
		var now := int((lead + t) / TimeSlip.FLIP_EVERY) % 2
		if now != ep:
			ep = now
			edge.clear()
			for i in here.size():
				if here[i] == 1:
					if _free[ep][i] == 1:
						edge.append(i)
					else:
						here[i] = 0
		var next: Array[int] = []
		for i in edge:
			for d in [1, -1, _nx, -_nx]:
				var j: int = i + d
				if j >= 0 and j < here.size() and _free[ep][j] == 1 and here[j] == 0:
					here[j] = 1
					next.append(j)
					if _at(j).distance_to(flat) < r:
						return t
		edge = next
	return INF
