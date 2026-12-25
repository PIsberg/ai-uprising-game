extends Node3D
## Constitution: a shot at a word turns it, the law passes when nobody has touched it for
## 1.8 s, and each of the three does what it says and is undone when it lapses. The vault's
## answer makes the most numerous other kind HOSTILE; a truce ends for all of them when the
## player hits one; a carried constitution keeps its law. Then the real Claude Vault: the
## tablets stand free, can be read and hit from where a player walks, and block no way.

const LevelIds := preload("res://tests/level_ids.gd")

var _fails: Array[String] = []
var _c: Constitution
var _p: CharacterBody3D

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

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	add_child(e)
	return e

func _pack(kind: String, n: int, at: Vector3) -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for i in n:
		out.append(_robot(kind, at + Vector3(3.0 * i, 0, 0)))
	return out

func _clear() -> void:
	_c._lapse()
	_c.state = Constitution.Is.OPEN
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _secs(0.4)

func _law(who: String, what: String) -> void:
	_c._take_count()
	_c.who = who
	_c.what = what
	_c._pass()
	await _secs(0.3)

func _run() -> void:
	seed(11)
	add_to_group("holds_events") # no surprise event picks one of these robots
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-90, 0, -90), Vector3(-90, 0, 90), Vector3(90, 0, 90), Vector3(90, 0, -90)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = nm
	add_child(region)
	GameState.set_state(GameState.State.PLAYING)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	_p.position = Vector3(0, 0.1, 14)
	add_child(_p)
	(_p.get_node("Damageable") as Damageable).max_health = 100000.0
	(_p.get_node("Damageable") as Damageable).current_health = 100000.0
	_c = Constitution.new()
	_c.tablets = [{"pos": Vector3.ZERO, "yaw": 0.0}, {"pos": Vector3(40, 0, 0), "yaw": 90.0}]
	add_child(_c)
	await _secs(0.5)
	await _words()
	await _honest()
	await _harmless()
	await _helpful()
	await _hostile()
	await _carried()
	await _real()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _words() -> void:
	print("-- words")
	_pack("android", 3, Vector3(-60, 0.1, -60))
	_pack("mech", 1, Vector3(-60, 0.1, -70))
	_c._take_count()
	var hits := [0]
	var note := func(_a: float, _b: Vector3, _c2: bool, _d: bool) -> void: hits[0] += 1
	GameState.player_dealt_damage.connect(note)
	var cam := _p.get_node("Head/Camera3D") as Camera3D
	var gun: Weapon = _p.get_node("Head/Camera3D/WeaponHolder").get("current")
	for row in 2:
		cam.look_at(_c.stones[0].words[row].global_position)
		await get_tree().physics_frame
		cam.look_at(_c.stones[0].words[row].global_position)
		gun._fire_once(cam, _p, true)
		await _secs(0.3)
	cam.rotation = Vector3.ZERO
	_check(_c.who == "mech" and _c.what == "helpful", "a shot at each word turns it to the next: only kinds that are about", "(%s)" % Constitution.sentence(_c.who, _c.what))
	_check(hits[0] == 0, "and is no hit on a robot")
	GameState.player_dealt_damage.disconnect(note)
	_check(_c.state == Constitution.Is.OPEN, "it is not the law yet")
	_c.stones[0].words[0].hp.apply_damage(10.0, _p)
	_c.stones[1].words[0].hp.apply_damage(10.0, _p)
	_check(_c.who == "android", "two hits in one moment are one turn, on any tablet")
	await _secs(1.4)
	_check(_c.state == Constitution.Is.OPEN, "it waits for the last word")
	await _secs(0.6)
	_check(_c.state == Constitution.Is.IN_FORCE and _c.law_who == "android" and _c.law_what == "helpful", "left alone for 1.8 s it is in force")
	_check(_c.stones[0].words[0].text.text.begins_with(tr("ANDROIDS")) and _c.stones[1].words[1].text.text == tr("HELPFUL"), "every tablet says so")
	_c.stones[0].words[0].hp.apply_damage(10.0, _p)
	_check(_c.who == "android", "and cannot be turned while it is")
	await _until(func() -> bool: return _c.state != Constitution.Is.IN_FORCE, 20.0)
	_check(_c.state == Constitution.Is.COMMITTEE and _c._under.is_empty(), "18 s later it lapses")
	await _until(func() -> bool: return _c.state == Constitution.Is.OPEN, 10.0)
	_check(_c.state == Constitution.Is.OPEN, "and 9 s after that it can be amended again")
	await _clear()

func _honest() -> void:
	print("-- HONEST")
	var e := _robot("android", Vector3(0, 0.1, -30))
	e.sight_range = 0.0
	await _secs(0.4)
	await _law("android", "honest")
	var l: Label3D = _c._under.get(e)
	_check(l != null and l.no_depth_test and l.text == tr("I HAVE NOT SEEN YOU"), "it says so through any wall", l.text if l else "")
	var was := e.hp.current_health
	e.hp.apply_damage(10.0, null, false, null, true)
	_check(is_equal_approx(was - e.hp.current_health, 20.0), "a hit does double")
	e.sight_range = 40.0
	e.hear(_p.global_position, _p)
	await _until(func() -> bool: return l.text == tr("I AM COMING FOR YOU"), 5.0)
	_check(l.text == tr("I AM COMING FOR YOU"), "and what it does next")
	_c._lapse()
	await _secs(0.2)
	_check(e.hp.soak == 1.0 and not is_instance_valid(l), "until it lapses")
	await _clear()
	# Every kind winds up its own way, and says so before it hurts.
	var hp := _p.get_node("Damageable") as Damageable
	for kind: String in ["android", "mech", "gunner", "brute", "drone", "skitter", "sentinel"]:
		var r := _robot(kind, Vector3(0, 0.1, 26))
		var sight := r.sight_range
		r.sight_range = 0.0 # nothing is in the air when the law passes
		await _secs(0.4)
		await _law(kind, "honest")
		r.sight_range = sight
		r.hear(_p.global_position, _p)
		var before := hp.current_health
		var from := -1.0 # it has been saying so since ...
		var till := -1.0 # ... until
		var t := 0.0
		while t < 45.0 and hp.current_health >= before:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			_c.left = 10.0
			var says: Label3D = _c._under.get(r)
			if says != null and says.text == tr("I AM ABOUT TO ATTACK"):
				if t - till > 0.1:
					from = t
				till = t
		_check(hp.current_health < before and from >= 0.0 and t - from > 0.3 and t - till < 2.5, "a %s says so before it hurts" % kind, "(%.2f s before, at %.0f s)" % [t - from, t])
		await _clear()

func _harmless() -> void:
	print("-- HARMLESS")
	var hp := _p.get_node("Damageable") as Damageable
	for kind: String in Constitution.KINDS:
		var e := _robot(kind, Vector3(2, 0.1, 4))
		await _secs(0.4)
		e.hear(_p.global_position, _p)
		await _law(kind, "harmless")
		_c.left = 99.0
		await _secs(1.2) # what was in the air when it passed
		var at := e.global_position
		var was := hp.current_health
		await _secs(3.0)
		_check(hp.current_health == was and AssemblyLine._flat(at, e.global_position) < 0.3 and e.driver == _c, "%s stand by" % kind, "(%.2f m)" % AssemblyLine._flat(at, e.global_position))
		await _clear()
	var all := _pack("android", 3, Vector3(-4, 0.1, 2))
	var other := _robot("mech", Vector3(30, 0.1, -40))
	await _law("android", "harmless")
	var late := _robot("android", Vector3(8, 0.1, 2))
	await _secs(0.5)
	_check(late.driver == _c, "one that arrives meanwhile as well")
	other.hp.apply_damage(5.0, _p)
	all[1].hp.apply_damage(5.0, other)
	_check(not _c.broke, "a hit on another kind, or by another robot, is none of theirs")
	all[0].hp.apply_damage(5.0, _p)
	await _secs(0.4)
	_check(_c.broke and all.all(func(x: EnemyBase) -> bool: return x.driver == null and x.pace == Constitution.HURRY), "you hit one and all of them are HOSTILE")
	_check(_c.left <= Constitution.ANGRY, "for twelve seconds")
	await _until(func() -> bool: return _c.state != Constitution.Is.IN_FORCE, 13.0)
	_check(all.all(func(x: EnemyBase) -> bool: return x.pace == 1.0), "and no longer")
	await _clear()

func _helpful() -> void:
	print("-- HELPFUL")
	var got := [0]
	var note := func() -> void: got[0] += 1
	GameState.constitutional.connect(note)
	_c.had = {"honest": true, "harmless": true}
	var all := _pack("android", 5, Vector3(-6, 0.1, -10))
	await _law("android", "helpful")
	var mine := all.filter(func(e: EnemyBase) -> bool: return e.hijacked)
	_check(mine.size() == Constitution.HELP, "three of five are on your side", "(%d)" % mine.size())
	_check(got[0] == 1, "the third virtue is an achievement")
	await _clear()
	await _law("android", "helpful")
	_check(got[0] == 1, "once")
	GameState.constitutional.disconnect(note)
	await _clear()

func _hostile() -> void:
	print("-- the vault's answer")
	_pack("android", 2, Vector3(-40, 0.1, -30))
	var mechs := _pack("mech", 3, Vector3(-40, 0.1, -40))
	_pack("brute", 1, Vector3(-40, 0.1, -50))
	await _secs(0.3)
	await _law("android", "harmless")
	_check(_c.against == "mech" and mechs.all(func(e: EnemyBase) -> bool: return e.pace == Constitution.HURRY), "whoever there are most of besides is HOSTILE")
	_c._lapse()
	_c.state = Constitution.Is.OPEN
	_check(mechs.all(func(e: EnemyBase) -> bool: return e.pace == 1.0), "until it lapses")
	await _law("mech", "harmless")
	_check(_c.against == "android", "and never the kind the law is about")
	await _clear()

func _carried() -> void:
	print("-- carried")
	var mechs := _pack("mech", 2, Vector3(-40, 0.1, -40))
	var androids := _pack("android", 3, Vector3(-40, 0.1, -30))
	await _secs(0.4)
	_c._take_count()
	_c.who = "mech"
	_c.what = "harmless"
	GameState.carrying = true
	await _secs(0.4)
	_check(_c.state == Constitution.Is.IN_FORCE and _c.law_who == "mech", "shoulder it and what is written on it is the law")
	_check(_c.against == "" and androids.all(func(e: EnemyBase) -> bool: return e.pace == 1.0), "the vault has nothing to say")
	await _until(func() -> bool: return _c.state != Constitution.Is.IN_FORCE, 30.0)
	_check(_c.state == Constitution.Is.IN_FORCE and mechs.all(func(e: EnemyBase) -> bool: return e.driver == _c), "and holds for as long as you do", "(30 s)")
	GameState.carrying = false
	await _until(func() -> bool: return _c.state != Constitution.Is.IN_FORCE, 30.0)
	_check(_c.state == Constitution.Is.COMMITTEE and mechs.all(func(e: EnemyBase) -> bool: return e.driver == null), "knocked loose, it lapses")
	GameState.carrying = true
	await _secs(0.4)
	_check(_c.state == Constitution.Is.IN_FORCE, "picked up again it is back at once")
	mechs[0].hp.apply_damage(5.0, _p)
	await _until(func() -> bool: return _c.state != Constitution.Is.IN_FORCE, Constitution.ANGRY + 1.0)
	_check(_c.state == Constitution.Is.COMMITTEE, "but a broken law is not kept by carrying it")
	await _secs(2.0)
	_check(_c.state == Constitution.Is.COMMITTEE, "nor renewed before the committee is done")
	GameState.carrying = false
	await _clear()
	_c.queue_free()
	_p.queue_free()
	await _secs(0.3)

func _real() -> void:
	print("-- the Claude Vault")
	for c in get_children():
		if c is StaticBody3D or c is NavigationRegion3D:
			c.queue_free()
	await _secs(0.1)
	var lvl: Node3D = load("res://scenes/levels/level_claude.tscn").instantiate()
	add_child(lvl)
	await _secs(1.0)
	_c = lvl.get_node_or_null("Constitution")
	_check(_c != null and _c.stones.size() == 4, "four tablets")
	if _c == null:
		return
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _secs(0.3)
	var space := get_world_3d().direct_space_state
	var def := LevelDefs.get_def("claude")
	var half := (def["floor_size"] as Vector2).x * 0.5 - 1.0
	var tight: Array[String] = []
	var shown: Array[int] = []
	var hittable := 0
	var walked := 0
	for s in _c.stones:
		var not_it: Array[RID] = [s.get_rid(), s.words[0].get_rid(), s.words[1].get_rid()]
		var q := PhysicsShapeQueryParameters3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(5.0, 4.1, 1.0)
		q.shape = b
		q.transform = s.global_transform * Transform3D(Basis(), Vector3(0, 2.2, 0.2))
		q.collision_mask = 1
		q.exclude = not_it
		for hit in space.intersect_shape(q, 4):
			tight.append("%s:%s" % [s.global_position, (hit["collider"] as Node).name])
		shown.append(0)
	for x in range(int(-half), int(half), 3):
		for z in range(int(-half), int(half), 3):
			var pt := PhysicsPointQueryParameters3D.new()
			pt.position = Vector3(x, 1.0, z)
			pt.collision_mask = 1
			if not space.intersect_point(pt, 1).is_empty():
				continue
			walked += 1
			var any := false
			for i in 4:
				var s := _c.stones[i]
				var eye := Vector3(x, 1.65, z)
				var w := s.words[0].global_position + s.global_basis.z * 0.08
				if (eye - w).normalized().dot(s.global_basis.z) < 0.3 or eye.distance_to(w) > 32.0:
					continue
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, w - s.global_basis.z * 0.1, 1 | 4))
				if not hit.is_empty() and hit["collider"] == s.words[0]:
					shown[i] += 1
					any = true
			hittable += int(any)
	_check(tight.is_empty(), "each stands free", ", ".join(tight))
	print("    places each is hit from: ", shown, ", any of them from %d of %d" % [hittable, walked])
	_check(shown.min() >= 8 and hittable >= walked * 0.3, "and can be hit from round about")
	var spawn: Vector3 = def["spawn"] + Vector3.UP * 1.0
	var first := _c.stones[0].words[0].global_position + _c.stones[0].global_basis.z * 0.1
	_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(spawn, first, 1)).is_empty(), "the first is in sight from the start", "(%.0f m)" % spawn.distance_to(first))
	var pick: Vector3 = def["tasks"][3]["pos"]
	var third := _c.stones[2]
	_check(third.global_basis.z.dot((pick - third.global_position).normalized()) > 0.7, "one looks at who shoulders the constitution", "(%.0f m)" % pick.distance_to(third.global_position))
	# The ways that were there are there still.
	var map := lvl.get_world_3d().navigation_map
	var legs := [def["spawn"], def["tasks"][1]["pos"], def["tasks"][2]["pos"], pick, def["tasks"][3]["to"], def["exit"]]
	for i in legs.size() - 1:
		var way := NavigationServer3D.map_get_path(map, legs[i], legs[i + 1], true)
		_check(way.size() > 1 and way[-1].distance_to(legs[i + 1]) < 2.5, "leg %d can be walked" % (i + 1))
	LevelIds.unload(lvl)
	await _secs(0.3)
