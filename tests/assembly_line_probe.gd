extends Node3D
## AssemblyLine: a war-bot rides past three machines, gets legs, guns and a face, and drops.
## What is shot off it (with real rays, as a gun casts them) is missing when it lands, and
## the robot is a different one for it: on a crate, hopping, butting, or on nobody's side.
## Then the real Assembly: the rail is clear, the drop is on the way to the player, and the
## emergency batch finishes the quota.

const LevelIds := preload("res://tests/level_ids.gd")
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
var _line: AssemblyLine
var _off: Array = []     ## robots that have come off it
var _killed := [0]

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

func _secs(s: float) -> void:
	for i in int(s * 60.0):
		await get_tree().physics_frame

func _floor() -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	cs.shape = box
	cs.position.y = -0.5
	b.add_child(cs)
	add_child(b)
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-60, 0, -60), Vector3(-60, 0, 60), Vector3(60, 0, 60), Vector3(60, 0, -60)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = nm
	add_child(region)

func _new_line(set_up: Callable = Callable()) -> void:
	_line = AssemblyLine.new()
	_line.from_at = Vector3(16, 0, 0)
	_line.to_at = Vector3(-14, 0, 0)
	_line.every = 600.0
	if set_up.is_valid():
		set_up.call(_line)
	_line.face(Vector3(0, 0, 30))
	_off.clear()
	_line.dropped.connect(func(r: EnemyWarbot) -> void: _off.append(r))
	add_child(_line)

func _clear() -> void:
	if is_instance_valid(_line):
		_line.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_p.hp.current_health = _p.hp.max_health
	await _secs(0.2)

func _on_hook() -> EnemyWarbot:
	return _line.hooks[0].robot if not _line.hooks.is_empty() else null

## A shot from the player's eye at `part`: what it meets.
func _shot_at(at: Vector3) -> Node:
	var q := PhysicsRayQueryParameters3D.create(_p.global_position + Vector3.UP * 1.6, at, 0b101)
	q.to = q.from + (at - q.from) * 1.3
	return HitShell.ray(get_world_3d().direct_space_state, q).get("collider") as Node

## Shoots at `part` until it is off. Returns whether the first shot met it.
func _shoot_off(part: String) -> bool:
	var h: AssemblyLine.Hook = _line.hooks[0]
	var body: AssemblyLine.Part = h.parts.get(part)
	if body == null:
		return false
	var box := _line._bounds(h.robot, part)
	var met := _shot_at(h.robot.global_transform * box.get_center()) == body
	for i in 4:
		if body.hp.is_alive():
			body.hp.apply_damage(20.0, self)
	await get_tree().physics_frame
	return met

func _stage(n: int) -> bool:
	return await _until(_past.bind(n), 14.0)

## Whether the first hook has had what machine `n` (from 1) gives.
func _past(n: int) -> bool:
	if _line.hooks.is_empty() or _line.hooks[0].robot == null:
		return false
	var h: AssemblyLine.Hook = _line.hooks[0]
	return h.next >= n or (h.next == n - 1 and h.work > 0.0 and h.work < AssemblyLine.WORK * 0.4)

func _landed() -> EnemyWarbot:
	await _until(func() -> bool: return not _off.is_empty(), 16.0)
	if _off.is_empty():
		return null
	var r: EnemyWarbot = _off[-1]
	await _until(func() -> bool: return not is_instance_valid(r) or (r.is_on_floor() and _line._falling.is_empty()), 4.0)
	return r

## Rides one robot to the floor without `parts`.
func _built_without(parts: Array) -> EnemyWarbot:
	_new_line()
	var met := true
	for i in 3:
		if not await _stage(i + 1):
			_check(false, "machine %d gets to it" % (i + 1))
			return null
		for p: String in AssemblyLine.FITS[i]:
			if parts.has(p):
				met = await _shoot_off(p) and met
	if not parts.is_empty():
		_check(met, "a shot from the floor meets %s" % ", ".join(parts))
	return await _landed()

func _run() -> void:
	seed(7)
	_floor()
	_p = Dummy.new()
	_p.position = Vector3(0, 0, 200)
	add_child(_p)
	GameState.enemy_killed.connect(func(_a: int, _b: String) -> void: _killed[0] += 1)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	# Four minutes of game in one: the same 60 ticks to a second of it, more of them. After
	# set_state, which puts the clock back to 1, and with nothing here hit by the player,
	# whose hit-stop does too.
	Engine.max_physics_steps_per_frame = 64
	Engine.physics_ticks_per_second = 60 * PACE
	Engine.time_scale = PACE
	await _secs(0.3)
	await _ride()
	await _legs()
	await _guns()
	await _no_face()
	await _off_early()
	await _broken()
	await _counts()
	await _real()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _ride() -> void:
	print("-- one goes through whole")
	_new_line()
	await _secs(3.0)
	_check(_line.made == 0, "nobody near, nothing hung")
	_p.global_position = Vector3(0, 0, 14)
	await _until(func() -> bool: return _on_hook() != null, 3.0)
	var r := _on_hook()
	_check(r != null and r.legs() == 0 and r.guns() == 0 and r.lacks.has("face"), "a bare chassis is hung")
	if r == null:
		return
	_check(_shot_at(r.global_position + Vector3.UP * 1.2) == r, "a shot at it meets it")
	var shots := [0]
	_p.hp.damaged.connect(func(_a: float, _s: Node) -> void: shots[0] += 1)
	await _stage(1)
	_check(r.legs() == 2 and r.guns() == 0, "the first machine gives it legs")
	await _stage(2)
	_check(r.guns() == 2 and r.lacks.has("face"), "the second its guns")
	await _stage(3)
	_check(r.lacks.is_empty() and r._happy.visible, "the third its face")
	_check(shots[0] == 0 and r.state == EnemyBase.State.IDLE, "and it does nothing about anybody up there")
	var rings := [0]
	await _until(func() -> bool:
		rings[0] = maxi(rings[0], get_tree().get_nodes_in_group("strike_zone").size())
		return not _off.is_empty(), 10.0)
	_check(rings[0] == 1, "the place it will land is marked")
	_check(await _landed() == r and absf(r.global_position.y) < 0.2, "it drops to the floor")
	_check(((r.get_node("CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D).height > 1.5, "with its whole body again")
	var from := r.global_position
	await _until(func() -> bool: return shots[0] > 0, 8.0)
	_check(shots[0] > 0, "and comes for the player with both guns")
	print("    it went %.1f m, %d hits" % [r.global_position.distance_to(from), shots[0]])
	await _clear()

func _walks(r: EnemyWarbot, seconds: float) -> float:
	_p.global_position = r.global_position + Vector3(0, 0, 45)
	r.hear(_p.global_position, _p)
	var from := r.global_position
	await _secs(seconds)
	return from.distance_to(r.global_position) if is_instance_valid(r) else -1.0

func _legs() -> void:
	print("-- legs")
	_p.global_position = Vector3(0, 0, 14)
	var whole := await _built_without([])
	var far := await _walks(whole, 4.0)
	await _clear()
	_p.global_position = Vector3(0, 0, 14)
	var one := await _built_without(["leg_l"])
	_check(one != null and one.legs() == 1, "one leg shot off")
	var high := [0.0]
	var watch := func() -> void: high[0] = maxf(high[0], one.global_position.y)
	get_tree().physics_frame.connect(watch)
	var hop := await _walks(one, 4.0)
	get_tree().physics_frame.disconnect(watch)
	_check(hop > far * 0.25 and hop < far * 0.75 and high[0] > 0.12, "it hops after the player", "(%.1f m, a whole one %.1f; %.2f m high)" % [hop, far, high[0]])
	await _clear()
	_p.global_position = Vector3(0, 0, 14)
	var none := await _built_without(["leg_l", "leg_r"])
	await _secs(1.5)
	var clear := AssemblyLine._flat(none.global_position, _line.to_at)
	_check(clear > AssemblyLine.CRUSH_R + 0.6, "with none its crate slides out of the way of the next", "(%.1f m)" % clear)
	var sat := await _walks(none, 4.0)
	_check(sat < 0.4 and none._crate != null, "and there it sits", "(%.2f m)" % sat)
	_p.global_position = none.global_position + Vector3(0, 0, 12)
	var before := _p.hp.current_health
	await _until(func() -> bool: return _p.hp.current_health < before, 8.0)
	_check(_p.hp.current_health < before, "and shoots")
	await _clear()

func _guns() -> void:
	print("-- guns")
	_p.global_position = Vector3(0, 0, 14)
	var one := await _built_without(["gun_r"])
	var by := [0, 0]
	for i in 2:
		one._arms[i].child_entered_tree.connect(func(_n: Node) -> void: by[i] += 1)
	_p.global_position = one.global_position + Vector3(0, 0, 12)
	one.hear(_p.global_position, _p)
	await _until(func() -> bool: return by[0] >= 5, 10.0)
	_check(by[0] >= 5 and by[1] == 0, "with one gun it fires that one", "(%d and %d rounds)" % by)
	await _clear()
	_p.global_position = Vector3(0, 0, 14)
	var none := await _built_without(["gun_l", "gun_r"])
	_p.global_position = none.global_position + Vector3(0, 0, 14)
	none.hear(_p.global_position, _p)
	var hits: Array = []
	var note := func(_a: float, _s: Node) -> void: hits.append(none.global_position.distance_to(_p.global_position))
	_p.hp.damaged.connect(note)
	await _until(func() -> bool: return not hits.is_empty(), 12.0)
	_p.hp.damaged.disconnect(note)
	_check(not hits.is_empty() and hits[0] < 3.2, "with none it runs up and butts", "(hit from %.1f m)" % (hits[0] if hits.size() > 0 else -1.0))
	await _clear()

func _no_face() -> void:
	print("-- a face")
	_p.global_position = Vector3(0, 0, 14)
	var r := await _built_without(["face"])
	_check(r.rogue and r._rogue_tag != null and r._rogue_tag.text == tr("UNALIGNED"), "without a face it is on nobody's side")
	_p.global_position = Vector3(0, 0, 200)
	r.target = null # it had picked the player, who has just left
	var foe := (load("res://scenes/enemies/gunner.tscn") as PackedScene).instantiate() as EnemyBase
	foe.position = r.global_position + Vector3(0, 0.1, 11)
	add_child(foe)
	await _secs(0.3)
	var full := foe.hp.current_health
	await _until(func() -> bool: return foe.hp.current_health < full, 8.0)
	_check(foe.hp.current_health < full, "it shoots at the robots", "(%d off a gunner)" % int(full - foe.hp.current_health))
	foe.queue_free()
	_p.global_position = r.global_position + Vector3(0, 0, 9)
	var before := _p.hp.current_health
	await _until(func() -> bool: return _p.hp.current_health < before, 8.0)
	_check(_p.hp.current_health < before, "and at the player")
	await _clear()
	_p.global_position = Vector3(0, 0, 14)
	var got := [0]
	var note := func() -> void: got[0] += 1
	GameState.minimum_viable.connect(note)
	r = await _built_without(["leg_l", "leg_r", "gun_l", "gun_r", "face"])
	GameState.minimum_viable.disconnect(note)
	_check(got[0] == 1 and r.lacks.size() == 5, "one with nothing at all ships, and is an achievement")
	_check(_line.shipped == 1 and _line.defects == 1, "and stands on the board")
	await _clear()

func _off_early() -> void:
	print("-- off the hook early")
	_p.global_position = Vector3(0, 0, 14)
	_new_line()
	await _stage(1)
	var r := _on_hook()
	await _until(func() -> bool: return _line.hooks[0].next == 1, 4.0)
	r.emp_disable(1.0)
	await _until(func() -> bool: return not _off.is_empty(), 1.0)
	_check(not _off.is_empty() and r.driver == null and r.legs() == 2 and r.guns() == 0, "an EMP takes it off before it has guns")
	await _secs(2.0)
	_check(is_instance_valid(r) and r.is_on_floor(), "and it comes down")
	await _clear()
	_new_line()
	await _stage(1)
	r = _on_hook()
	_killed[0] = 0
	r.hp.apply_damage(9999.0)
	await _secs(0.2)
	_check(_killed[0] == 1 and _line.hooks.size() == 1 and _line.hooks[0].robot == null, "shot on the hook it is a kill, and the hook goes on empty")
	await _until(func() -> bool: return _line.hooks.is_empty(), 12.0)
	_check(_line.hooks.is_empty() and _off.is_empty(), "to the end")
	await _clear()

func _broken() -> void:
	print("-- the machines")
	_p.global_position = Vector3(0, 0, 14)
	_new_line()
	await _secs(0.1)
	var m := _line.machines[1]
	_check(_shot_at(m.global_position) == m, "a shot from the floor meets a machine")
	m.hp.apply_damage(AssemblyLine.MACHINE_HEALTH + 1.0, self)
	var r := await _landed()
	_check(r != null and r.guns() == 0 and r.legs() == 2 and not r.lacks.has("face"), "with the second one broken nobody gets guns")
	await _clear()

func _counts() -> void:
	print("-- how many")
	_p.global_position = Vector3(0, 0, 38)
	_new_line(func(l: AssemblyLine) -> void:
		l.every = 1.5
		l.most = 2
		l.before = 3)
	await _until(func() -> bool: return _off.size() >= 2, 40.0)
	await _secs(5.0)
	_check(_line.made == 2, "no more than two of its own at once", "(%d)" % _line.made)
	for r: EnemyWarbot in _off:
		r.hp.apply_damage(9999.0)
	await _until(func() -> bool: return _off.size() >= 3, 40.0)
	(_off[-1] as EnemyWarbot).hp.apply_damage(9999.0)
	await _secs(6.0)
	_check(_line.made == 3, "and three in all", "(%d)" % _line.made)
	_p.global_position = Vector3(0, 0, 200) # the batch does not wait for anybody
	GameState.level_tasks = [{"id": "power", "label": "x", "done": true, "progress": 1.0, "goal": 1.0}]
	_line.batch_after = "power"
	_line.batch = 4
	var t0 := GameState.game_time()
	await _until(func() -> bool: return _off.size() >= 7, 60.0)
	_check(_off.size() == 7, "then the batch, whoever is near", "(4 in %.0f s)" % (GameState.game_time() - t0))
	await _secs(8.0)
	_check(_line.made == 7 and _line.hooks.is_empty(), "and it stops")
	GameState.level_tasks = []
	await _clear()

func _real() -> void:
	print("-- The Assembly")
	_p.global_position = Vector3(0, 0, 400)
	var lvl: Node = load("res://scenes/levels/level_assembly.tscn").instantiate()
	add_child(lvl)
	await _secs(1.5)
	var line := AssemblyLine.now
	_check(line != null and line.batch_after == "sabotage", "it has a line")
	if line == null:
		return
	var space := get_world_3d().direct_space_state
	var bad := 0
	var at := 0.0
	while at <= line.length():
		var q := PhysicsShapeQueryParameters3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2.4, 2.9, 2.4)
		q.shape = b
		q.transform.origin = line.point(at) + Vector3.UP * (AssemblyLine.HANG + 1.3)
		q.collision_mask = 1
		if not space.intersect_shape(q, 1).is_empty():
			bad += 1
		at += 1.0
	_check(bad == 0, "nothing in the way of what hangs on it", "(%.0f m, %d blocked)" % [line.length(), bad])
	await _until(func() -> bool: return NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) > 0, 5.0)
	var def: Dictionary = LevelDefs.get_def("assembly")
	var map := get_world_3d().navigation_map
	var goal: Vector3 = def["tasks"][0]["pos"]
	var path := NavigationServer3D.map_get_path(map, line.to_at, goal, true)
	_check(path.size() > 1 and AssemblyLine._flat(path[-1], goal) < 4.0, "from where they land there is a way to the reactor")
	var seen := 0
	var spots := 0
	for x in range(-12, 13, 4):
		for z in range(-34, -8, 4):
			var eye := Vector3(x, 1.6, z)
			spots += 1
			var ray := PhysicsRayQueryParameters3D.create(eye, line.point(line.length() * 0.85) + Vector3.UP * 4.4, 1)
			seen += int(space.intersect_ray(ray).is_empty())
	print("    what comes past the last machine is in sight from %d of %d places in the yard" % [seen, spots])
	_check(seen * 2 > spots, "and the yard sees them coming")
	# The quota is the batch: with every other robot gone, six from the line finish it.
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _secs(0.2)
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	GameState.complete_task("sabotage")
	var hunt := func() -> void:
		for r in line._mine:
			if is_instance_valid(r) and r.hp.is_alive():
				r.hp.apply_damage(9999.0)
	get_tree().physics_frame.connect(hunt)
	await _until(func() -> bool: return GameState.is_task_done("batch"), 75.0)
	get_tree().physics_frame.disconnect(hunt)
	_check(GameState.is_task_done("batch"), "the emergency batch is enough for the quota", "(%d made)" % line.made)
	LevelIds.unload(lvl)
	await _secs(0.2)
