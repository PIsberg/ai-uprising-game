extends Node3D
## DreamLift: the doors stay shut until the task starts; who is in the cab is carried to the
## room and back without a jolt; every thing in the room looks different when it is made up,
## and can be hit from where a player stands. A shot is an answer once the floor is clean, a
## wrong one brings robots, getting back in is an answer too, and on the last floor the one
## thing that is real is looked for. Then the lift of B-7: it stands free, can be walked
## into, and its ride opens the exit.

const LevelIds := preload("res://tests/level_ids.gd")

var _fails: Array[String] = []
var _l: DreamLift
var _p: CharacterBody3D
var _said: Array = []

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
	await _until(func() -> bool: return false, s)

func _box(at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	b.position = at
	add_child(b)

func _new_lift(seed_no: int) -> void:
	if _l != null:
		_l.free()
	_l = DreamLift.new()
	_l.position = Vector3(6, 0, -4)
	_l.rotation_degrees.y = -90
	_l.stage = 60.0
	for kind in DreamLift.CREW:
		_l.scenes[kind] = LevelBuilder.enemy_scene(kind)
	_l.rng.seed = seed_no
	add_child(_l)
	await _secs(0.4)

func _into(c: DreamLift.Cab) -> void:
	_p.global_position = c.global_position + Vector3.UP * 0.1
	_p.velocity = Vector3.ZERO

func _out() -> void:
	_p.global_position = _l.room.global_position + _l.global_basis * Vector3(-2.0, 0.1, -3.4)
	_p.velocity = Vector3.ZERO

func _riding() -> bool:
	return _l.state == DreamLift.Is.RIDING

func _in_room() -> bool:
	return _l.state == DreamLift.Is.ROOM

func _scrap() -> void:
	await _until(func() -> bool: return _l._coming == 0, 4.0)
	for e in _l._robots:
		if is_instance_valid(e) and e.state != EnemyBase.State.DEAD:
			e.hp.apply_damage(1.0e7, null, false, null, true)
	await _secs(0.2)

func _run() -> void:
	seed(5)
	add_to_group("holds_events") # no surprise event drops a robot into the room
	_box(Vector3(0, -0.5, 0), Vector3(40, 1, 40))
	GameState.set_state(GameState.State.PLAYING)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	_p.position = Vector3(-6, 0.1, -4)
	add_child(_p)
	(_p.get_node("Damageable") as Damageable).max_health = 1.0e6
	(_p.get_node("Damageable") as Damageable).current_health = 1.0e6
	GameState.skirmish_event.connect(func(title: String, _d: String) -> void: _said.append(title))
	await _plans()
	await _things()
	await _ride()
	await _answers()
	await _finale()
	await _clean_run()
	_l.queue_free()
	_p.queue_free()
	await _secs(0.3)
	await _real()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _plans() -> void:
	print("-- what is wrong where")
	await _new_lift(1)
	var bad := 0
	var blank := {}
	var seen := {}
	for i in 300:
		_l.rng.seed = i
		_l._draw_up()
		var keys := {}
		for k in _l.plan:
			keys[k] = int(keys.get(k, 0)) + 1
			seen[k] = true
		if _l.plan.size() != DreamLift.FLOORS or _l.plan[0] != "" or _l.plan[-1] != "*" or keys[""] != 2 or keys.size() != DreamLift.FLOORS - 1:
			bad += 1
		blank[_l.plan.find("", 1)] = true
	_check(bad == 0, "300 rides: the room as it is, five floors with one of them as it is too, and the last", "%d wrong" % bad)
	_check(blank.size() == 3, "nobody can count on which", str(blank.keys()))
	var kinds := {}
	for t in _l.room.things:
		kinds[t.key] = true
	_check(seen.size() == kinds.size() + 2, "every kind of thing is made up in one of them", "%d of %d" % [seen.size() - 2, kinds.size()])
	_check(DreamRoom.muddled("EXIT") == "EXTI" and DreamRoom.muddled("SORTIE") != "SORTIE" and DreamRoom.muddled("AUSGANG").length() == 7, "a word is muddled, not lost", DreamRoom.muddled("SORTIE"))

## What a thing looks like, in numbers.
func _looks(t: DreamRoom.Thing) -> String:
	var out: Array[String] = []
	for n in t.look.find_children("*", "Node3D", true, false):
		var s := "%s %s" % [n.get_class(), (t.look.transform * (n as Node3D).transform)]
		if n is Label3D:
			s += (n as Label3D).text
		elif n is MeshInstance3D and (n as MeshInstance3D).material_override is StandardMaterial3D:
			s += str(((n as MeshInstance3D).material_override as StandardMaterial3D).albedo_color)
		out.append(s)
	return "|".join(out)

func _extent(t: DreamRoom.Thing) -> AABB:
	var box := AABB()
	var first := true
	for m: MeshInstance3D in t.look.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = t.look.transform * m.transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box

func _things() -> void:
	print("-- the things")
	_l.room.show_room(true)
	_l.far.visible = true
	await _secs(0.2)
	var same: Array[String] = []
	var loose: Array[String] = []
	var out_of_reach: Array[String] = []
	var in_wall: Array[String] = []
	var space := get_world_3d().direct_space_state
	for t in _l.room.things:
		_l.room.dress(t, false)
		var right := _looks(t)
		for made_up: bool in [false, true]:
			_l.room.dress(t, made_up)
			await get_tree().physics_frame
			await get_tree().physics_frame
			var ext := _extent(t)
			if ext.size.length() > 0.01:
				var box := AABB(t.shape.position - (t.shape.shape as BoxShape3D).size * 0.5, (t.shape.shape as BoxShape3D).size)
				if not box.grow(0.16).encloses(ext):
					loose.append("%s %s %s in %s" % [t.name, made_up, ext, box])
				var at := t.transform * ext
				if at.position.x < -DreamRoom.HALF.x - 0.06 or at.end.x > DreamRoom.HALF.x + 0.06 or at.position.z < -DreamRoom.HALF.y - 0.06 or at.end.z > DreamRoom.HALF.y + 0.06 or at.position.y < -0.02 or at.end.y > DreamRoom.HIGH + 0.02:
					in_wall.append("%s %s %s" % [t.name, made_up, at])
			var from := 0
			for x in range(-5, 6):
				for z in range(-4, 5):
					var eye := _l.room.to_global(Vector3(x, 1.65, z))
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, t.shape.global_position, 1 | 4))
					from += int(not hit.is_empty() and hit["collider"] == t)
			if from < 12:
				out_of_reach.append("%s %s from %d" % [t.name, made_up, from])
		if _looks(t) == right and not t.move.is_valid():
			same.append(t.name)
		_l.room.dress(t, false)
		if _looks(t) != right:
			same.append("%s stays wrong" % t.name)
	_check(same.is_empty(), "%d things look different when they are made up, and right again after" % _l.room.things.size(), ", ".join(same))
	_check(loose.is_empty(), "a shot at what is seen of them hits them", "; ".join(loose))
	_check(in_wall.is_empty(), "none sticks out of the room", "; ".join(in_wall))
	_check(out_of_reach.is_empty(), "each can be shot at from 12 places of 99 or more", "; ".join(out_of_reach))
	var stuck: Array[Vector3] = []
	for at in DreamRoom.SPOTS:
		var q := PhysicsShapeQueryParameters3D.new()
		var s := SphereShape3D.new()
		s.radius = 0.6
		q.shape = s
		q.transform.origin = _l.room.to_global(at + Vector3.UP * 0.75)
		q.collision_mask = 1
		if not space.intersect_shape(q, 1).is_empty():
			stuck.append(at)
	_check(stuck.is_empty(), "robots arrive on bare floor", str(stuck))

func _ride() -> void:
	print("-- the ride")
	await _new_lift(3)
	var space := get_world_3d().direct_space_state
	var before := _l.cab.global_position + Vector3(-6, 1.5, 0)
	_check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(before, _l.cab.global_position + Vector3.UP * 1.5, 1)).is_empty(), "shut until its task is on")
	GameState.register_task("lift", "Take the lift out")
	_l.arm("lift", "Take the lift out")
	await _secs(1.0)
	_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(before, _l.cab.global_position + Vector3.UP * 1.5, 1)).is_empty(), "then the doors open")
	# In at the front, on foot.
	_p.global_position = _l.cab.global_position + Vector3(-5, 0.1, 0)
	_p.rotation.y = -PI / 2
	await _secs(0.3)
	Input.action_press("move_forward")
	await _until(func() -> bool: return _l.cab.holds(_p.global_position), 4.0)
	Input.action_release("move_forward")
	_check(_l.cab.holds(_p.global_position), "a player walks in")
	await _until(_riding, 3.0)
	_check(_riding(), "and it leaves by itself")
	_p.rotation.y = 0.4
	var cam := _p.get_node("Head/Camera3D") as Camera3D
	var far_was := cam.far
	var rel := [_p.global_position - _l.cab.global_position]
	var jump := [0.0]
	while not _l._swapped and _riding():
		rel[0] = _p.global_position - _l.cab.global_position
		await get_tree().physics_frame
	jump[0] = (_p.global_position - _l.far.global_position).distance_to(rel[0])
	_check(jump[0] < 0.1 and is_equal_approx(_p.rotation.y, 0.4), "nobody in it can tell that they were moved", "(%.3f m)" % jump[0])
	_check(_l.far.open == 0.0 and _l.cab.open == 0.0, "the doors are shut for that")
	_check(cam.far < far_was and _l.room.visible and get_tree().get_nodes_in_group("objective").is_empty(), "the level is out of sight meanwhile, and off the displays")
	await _until(_in_room, 5.0)
	await _secs(0.8)
	_check(_in_room() and _l.room.things.all(func(t: DreamRoom.Thing) -> bool: return not t.wrong), "first the room as it is")
	_check(_l.alive() == 0 and str(GameState.level_tasks[-1]["label"]).contains("1 / 7"), "with nobody in it, and the checklist counts", str(GameState.level_tasks[-1]["label"]))
	await _secs(2.0)
	_check(_in_room(), "the lift waits until somebody has looked")
	# Out on foot, into the room.
	_p.rotation.y = PI / 2
	Input.action_press("move_forward")
	await _until(func() -> bool: return _l.room.to_local(_p.global_position).z > -4.0, 4.0)
	Input.action_release("move_forward")
	_check(_l.room.to_local(_p.global_position).z > -4.0, "a player walks out into the room")

func _shoot(at: Vector3) -> void:
	var cam := _p.get_node("Head/Camera3D") as Camera3D
	var gun: Weapon = _p.get_node("Head/Camera3D/WeaponHolder").get("current")
	cam.look_at(at)
	await get_tree().physics_frame
	cam.look_at(at) # the player has set it back meanwhile
	gun._fire_once(cam, _p, true)
	await _secs(0.2)
	cam.rotation = Vector3.ZERO

func _answers() -> void:
	print("-- answers")
	_out()
	var some := _l.room.of("clock")[0]
	await _shoot(some.shape.global_position)
	_check(some.asked and _l.mistakes == 1 and some.stamp.text == tr("REAL") and _l.alive() == 1, "a shot at what is real brings a robot, and says so")
	some.hp.apply_damage(10.0, _p)
	await _secs(0.7)
	_l.room.of("door")[0].hp.apply_damage(10.0, _p)
	await _secs(0.2)
	_check(_l.mistakes == 1, "in a fight a stray shot is no answer")
	await _until(func() -> bool: return _l._coming == 0, 4.0)
	var e: EnemyBase = _l._robots[0]
	_check(_l.room.to_local(e.global_position).abs().x < DreamRoom.HALF.x and e.global_position.distance_to(_p.global_position) > 3.0, "it arrives in the room, and not on top of whoever asked", "(%.1f m)" % e.global_position.distance_to(_p.global_position))
	_into(_l.far)
	await _secs(1.6)
	_check(_in_room(), "the lift does not leave a floor that is not clean")
	_out()
	await _scrap()
	_into(_l.far)
	await _until(_riding, 3.0)
	_check(_riding() and _l.floor_at == 1, "clean, and back in: next floor")
	await _until(_in_room, 5.0)
	_out()
	await _secs(0.3)
	var made_up := _l.room.things.filter(func(t: DreamRoom.Thing) -> bool: return t.wrong)
	_check(made_up.size() == 1 and made_up[0] == _l.wrong and _l.wrong.tier == 0, "now one thing is made up, and it is easy to see", _l.wrong.name)
	# Two robots of a hall of mirrors: the floor is missed on purpose.
	_said.clear()
	_into(_l.far)
	await _until(_riding, 3.0)
	_check(_l.floor_at == 1 and "YOU MISSED ONE" in _said, "who gets back in without seeing it stays on that floor")
	await _until(_in_room, 5.0)
	_out()
	await _secs(0.3)
	_check(_l.alive() == 1 and _l.wrong != null, "and has company on it")
	await _scrap()
	# A blast hits a wallful of things. It is one answer.
	var were := _l.mistakes
	for t in _l.room.things:
		if t != _l.wrong:
			t.hp.apply_damage(20.0, _p)
	_l.wrong.hp.apply_damage(60.0, _p)
	await _secs(0.2)
	_check(_l.solved and _l.mistakes == were and not _l.wrong.wrong, "a blast is one answer: what it hit hardest. That was made up, and is as it should be now")
	_into(_l.far)
	await _until(_riding, 3.0)
	_check(_l.floor_at == 2, "next floor")
	var blanks := 0
	while _l.floor_at < 6:
		await _until(_in_room, 5.0)
		_out()
		await _secs(0.2)
		var due: int = DreamLift.GUARDS[_l.floor_at]
		_check(_l.alive() == due, "floor %d comes with %d robots" % [_l.floor_at + 1, due], "(%s)" % (_l.wrong.name if _l.wrong else "nothing made up"))
		if _l.floor_at == 2:
			var r: EnemyBase = _l._robots[0]
			r.hear(_p.global_position, _p)
			var gone := [0.0, r.global_position]
			await _until(func() -> bool:
				gone[0] += r.global_position.distance_to(gone[1])
				gone[1] = r.global_position
				return gone[0] > 3.0, 10.0)
			_check(gone[0] > 3.0 and _l.room.to_local(r.global_position).abs().x < DreamRoom.HALF.x, "robots find their way about the room", "(%s, %.1f m)" % [r.codex_key(), gone[0]])
		await _scrap()
		var at := _l.floor_at
		_said.clear()
		if _l.wrong == null:
			blanks += 1
		else:
			await _shoot(_l.wrong.shape.global_position)
			if not _l.solved: # from here something is in the way
				_l.wrong.hp.apply_damage(10.0, _p)
				await _secs(0.1)
			_check(_l.solved, "shot: %s" % _l.wrong.name)
		_into(_l.far)
		await _until(_riding, 3.0)
		_check(_l.floor_at == at + 1 and (_l.wrong != null or "CORRECT" in _said), "and up")
	_check(blanks == 1, "one floor had nothing made up on it")

func _finale() -> void:
	print("-- the last floor")
	await _until(_in_room, 5.0)
	_out()
	await _secs(0.2)
	_check(_l.last_floor() and _l.room.things.filter(func(t: DreamRoom.Thing) -> bool: return not t.wrong).size() == 1 and _l.room.of(_l.wrong.key).size() == 1, "everything is made up but one thing", _l.wrong.name)
	await _scrap()
	_into(_l.far)
	await _secs(2.0)
	_check(_in_room(), "nobody leaves before it is found")
	_out()
	await _secs(0.2)
	_l.wrong.hp.apply_damage(10.0, _p)
	await _secs(0.2)
	_check(_l.solved, "found")
	await _secs(4.0)
	_check(_l.room.things.filter(func(t: DreamRoom.Thing) -> bool: return t.look.visible).size() == 1, "the rest of the room goes")
	var cheers := [0]
	var note := func() -> void: cheers[0] += 1
	GameState.nothing_made_up.connect(note)
	_into(_l.far)
	await _until(func() -> bool: return _l.state == DreamLift.Is.DONE, 8.0)
	_check(_l.state == DreamLift.Is.DONE and _l.cab.holds(_p.global_position) and GameState.is_task_done("lift"), "the doors open where it all began, and the task is done")
	_check(not _l.room.visible and not _l.is_in_group("holds_events") and is_equal_approx((_p.get_node("Head/Camera3D") as Camera3D).far, LevelFar.of(_p)), "nothing of it is left behind")
	_check(cheers[0] == 0, "two mistakes: no HALLUCINATION RATE: 0 %")
	GameState.nothing_made_up.disconnect(note)

## The view of a player that has just been made.
class LevelFar:
	static func of(_p: Node) -> float:
		var fresh := (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
		var f := (fresh.get_node("Head/Camera3D") as Camera3D).far
		fresh.free()
		return f

func _clean_run() -> void:
	print("-- without a mistake")
	await _new_lift(9)
	var cheers := [0]
	GameState.nothing_made_up.connect(func() -> void: cheers[0] += 1)
	_l.arm("", "")
	await _secs(1.0)
	_into(_l.cab)
	var t := 0.0
	while _l.state != DreamLift.Is.DONE and t < 120.0:
		await _until(func() -> bool: return _in_room() or _l.state == DreamLift.Is.DONE, 8.0)
		if _l.state == DreamLift.Is.DONE:
			break
		_out()
		await _secs(0.2)
		await _scrap()
		if _l.floor_at == 1:
			# Nobody sees it: after a while it gives itself away.
			_l.wall = DreamLift.HINT * 1.6
			await _secs(0.3)
			_check(_l.wrong.flick > 0.0, "what nobody sees for a while flickers")
		if _l.wrong != null:
			_l.wrong.hp.apply_damage(10.0, _p)
			await _secs(0.2)
		_into(_l.far)
		await _until(_riding, 3.0)
		t += 1.0
	_check(_l.state == DreamLift.Is.DONE and _l.mistakes == 0 and cheers[0] == 1, "seven floors, no mistake: HALLUCINATION RATE: 0 %")

func _real() -> void:
	print("-- Custodial Sublevel B-7")
	for c in get_children():
		if c is StaticBody3D:
			c.queue_free()
	await _secs(0.1)
	var lvl: Node3D = load("res://scenes/levels/level_sublevel.tscn").instantiate()
	add_child(lvl)
	await _secs(1.0)
	_l = lvl.get_node_or_null("DreamLift")
	_check(_l != null, "it has the lift")
	if _l == null:
		return
	_p = GameState.primary_player() as CharacterBody3D
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _secs(0.3)
	var def := LevelDefs.get_def("sublevel")
	var half := (def["floor_size"] as Vector2) * 0.5
	var space := get_world_3d().direct_space_state
	var own: Array[RID] = [(_l.cab.get_node("Hull") as StaticBody3D).get_rid(), _l.cab.leaves[0].get_rid(), _l.cab.leaves[1].get_rid()]
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(3.6, 2.8, 3.6)
	q.shape = b
	q.transform = _l.cab.global_transform * Transform3D(Basis(), Vector3(0, 1.6, 0))
	q.collision_mask = 1
	q.exclude = own
	var into: Array[String] = []
	for hit in space.intersect_shape(q, 6):
		into.append(str((hit["collider"] as Node).get_path()))
	_check(into.is_empty(), "the cab stands free", ", ".join(into))
	var r := _l.room.global_position
	_check(absf(r.x) > half.x + 30.0 or absf(r.z) > half.y + 30.0, "the room stands outside the level", str(r))
	_check(GameState.level_tasks.any(func(t: Dictionary) -> bool: return t["id"] == "lift" and t["staged"]), "the lift is the last thing on the list, and not yet")
	for t in GameState.level_tasks.duplicate():
		if t["id"] != "lift":
			GameState.complete_task(t["id"])
	await _secs(1.5)
	_check(_l.state == DreamLift.Is.WAITING, "the shift scrapped, it opens")
	var map := lvl.get_world_3d().navigation_map
	var door := _l.cab.to_global(Vector3(0, 0, 3.4))
	var way := NavigationServer3D.map_get_path(map, def["spawn"], door, true)
	_check(way.size() > 1 and way[-1].distance_to(door) < 1.2, "its doors can be walked to", "(%.1f m short)" % (way[-1].distance_to(door) if way.size() else -1.0))
	way = NavigationServer3D.map_get_path(map, door, def["exit"], true)
	_check(way.size() > 1 and way[-1].distance_to(def["exit"]) < 3.0, "and the exit from them")
	_check(GameState.level_tasks.any(func(t: Dictionary) -> bool: return not t["done"]), "the exit is shut until the ride is over")
	_p.global_position = _l.cab.global_position + Vector3.UP * 0.1
	await _until(_in_room, 8.0)
	_check(_in_room() and _l.room.to_local(_p.global_position).z < -4.0, "the ride")
	_l._empty()
	_l.floor_at = _l.plan.size()
	_l._go()
	await _until(func() -> bool: return _l.state == DreamLift.Is.DONE, 8.0)
	_check(GameState.level_tasks.all(func(t: Dictionary) -> bool: return t["done"]), "back, and everything on the list is done")
	await _secs(1.5)
	var exits := lvl.find_children("*", "Portal", true, false)
	_check(exits.size() == 1 and exits[0].is_in_group("objective") and not exits[0].get("_locked"), "the display shows the exit, and it is open")
	LevelIds.unload(lvl)
	await _secs(0.3)
