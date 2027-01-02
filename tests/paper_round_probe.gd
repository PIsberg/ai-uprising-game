extends Node3D
## Probe: PAPER ROUND (scripts/systems/paper_round.gd, smart_home.gd, newspaper.gd), Maple Grove's
## smart homes.
## (1) rack: a yellow box puts five papers in the hand, and the kind joins the grenade rack once;
##     the last one thrown gives the hand back what it held; a checkpoint from before still works.
## (2) eye: the cloud's house tells the robots within 30 m about a player who stays in front of it
##     for a second, not about one behind a wall, beside the house or gone at once, and one that is
##     the player's tells nobody.
## (3) lawn: the cloud's hurts the player and no robot, the player's hurts robots and no player,
##     with a warning first; a robot on it is slower and gets its pace back; a boss takes 3 times.
## (4) reset: the cloud sends a robot to a door of yours, which takes it back in 5 s unless a player
##     hits that robot.
## (5) vote: at two thirds the rest follow, all lawns run, three vacuums come out and fight for you,
##     and nobody is sent any more.
## (6) aim: with the crosshair on a door a paper lands on its porch from as far as 24 m, standing or
##     running across; beside it, into the sky or at a house that is yours it goes where it is thrown.
## (7) hint: the first house that tells on somebody without a paper says where to get one.
## (8) both levels: every solid house has a home whose porch the real player hits with a real throw
##     from its street side, and every box is in the open, on the way, and hands out papers.
##   godot --headless --path . --audio-driver Dummy res://tests/paper_round_probe.tscn [-- only=rack,eye,lawn,reset,vote,aim,hint,level]

const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _want(part: String) -> bool:
	return _only.is_empty() or part in _only

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	for part: String in ["rack", "eye", "lawn", "reset", "vote", "aim", "hint", "level"]:
		if _want(part):
			await call("_" + part)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

# ---------- a street of our own ----------

var _yard: Node3D
var player: CharacterBody3D
var street: PaperRound

## `n` houses side by side, 16 m apart, looking +Z, on a floor.
func _street(n: int) -> void:
	_yard = Node3D.new()
	add_child(_yard)
	_solid(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	var nav := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([Vector3(-90, 0, 0.6), Vector3(-90, 0, 90), Vector3(90, 0, 90), Vector3(90, 0, 0.6)])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	nav.navigation_mesh = mesh
	_yard.add_child(nav)
	street = PaperRound.new()
	for i in n:
		var at := Vector3((i - (n - 1) * 0.5) * 16.0, 0, 0)
		_solid(at + Vector3(0, 2.2, -3.5), Vector3(7, 4.4, 7))
		street.houses.append({"at": at, "to": Vector3(0, 0, 1), "wide": 7.0})
	street.stands_at = [Vector3(0, 0, 40)]
	_yard.add_child(street)
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	_yard.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector3(0, 0.05, 90) # out of everybody's sight
	await _ticks(4)

func _solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	b.position = at
	_yard.add_child(b)
	return b

func _clear() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_yard.queue_free()
	await _ticks(3)

func _robot(type: String, at: Vector3, asleep := true) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(type).instantiate() as EnemyBase
	e.position = at
	_yard.add_child(e)
	await _ticks(2)
	if asleep:
		e.set_physics_process(false)
	return e

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _until(what: Callable, most: float) -> bool:
	var t := 0.0
	while t < most:
		if what.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _hp(n: Node) -> float:
	return (n.get_node("Damageable") as Damageable).current_health

# ---------- (1) ----------

func _rack() -> void:
	print("-- the papers in the rack")
	await _street(1)
	var before: int = player.grenade_kinds.size()
	player.grenade_type = 2
	player.global_position = Vector3(0.9, 0.05, 40)
	_check(await _until(func() -> bool: return player.grenade_kinds.size() == before + 1, 2.0), "a box by the way puts papers in the hand")
	var kind: Dictionary = player.grenade_kinds[player.grenade_type]
	_check(kind["name"] == PaperRound.NAME and player.grenades == PaperRound.CARRIES, "five of them, held", "(%s x%d)" % [kind["name"], player.grenades])
	_check(not street.stands[0].full, "the box is empty for a while")
	player.global_position = Vector3(20, 0.05, 40)
	_check(await _until(func() -> bool: return street.stands[0].full, PaperRound.PaperStand.RESTOCK + 1.0), "and full again after %d s" % PaperRound.PaperStand.RESTOCK)
	for i in PaperRound.CARRIES:
		player._grenade_cd = 0.0
		player._throw_grenade()
		await _ticks(2)
	_check(player.grenade_type == 2 and player.grenades == player.grenade_counts[2], "the last one thrown, the hand holds what it held before", "(%s)" % player.grenade_kinds[player.grenade_type]["name"])
	player.global_position = Vector3(0.9, 0.05, 40)
	await _until(func() -> bool: return player.grenade_type != 2, 2.0)
	_check(player.grenade_kinds.size() == before + 1 and player.grenades == PaperRound.CARRIES, "a second bundle is the same kind", "(%d kinds)" % player.grenade_kinds.size())
	var snap: Dictionary = player.checkpoint_snapshot()
	snap["grenade_counts"] = [3, 1, 2, 1]
	snap["grenade_type"] = 0
	player.respawn_from_checkpoint(snap)
	var fine := true
	for i in player.grenade_kinds.size():
		player._cycle_grenade()
		fine = fine and player.grenade_counts.size() == player.grenade_kinds.size()
	_check(fine, "a checkpoint from before the first paper can still be cycled through")
	player.grenade_type = player.grenade_kinds.size() - 1
	snap = player.checkpoint_snapshot()
	var fresh := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	_yard.add_child(fresh)
	fresh.set_physics_process(false)
	fresh.respawn_from_checkpoint(snap)
	_check(fresh.grenade_type < fresh.grenade_kinds.size() and fresh.grenade_counts.size() == fresh.grenade_kinds.size(), "one with a paper in the hand loads into a player who has none yet", "(kind %d of %d)" % [fresh.grenade_type, fresh.grenade_kinds.size()])
	fresh.queue_free()
	await _clear()

# ---------- (2) ----------

func _eye() -> void:
	print("-- the eye by the door")
	await _street(1)
	var home := street.homes[0]
	var near := await _robot("android", Vector3(14, 0.1, 12))
	var far := await _robot("android", Vector3(0, 0.1, 45))
	near.rotation.y = PI
	var told := func() -> bool: return home._rest > 0.0
	player.global_position = Vector3(1, 0.05, 9)
	_check(not told.call() and await _until(told, 3.0), "it tells on somebody who stays in front of it")
	_check(near._has_last_known and near.state == EnemyBase.State.CHASE and not far._has_last_known, "robots within 30 m come, those further off do not")
	for case: Array in [["behind a wall", Vector3(1, 0.05, 9), true], ["beside the house", Vector3(9, 0.05, -2), false], ["16 m off", Vector3(1, 0.05, 17), false]]:
		home._rest = 0.0
		home._seen = 0.0
		var wall: Node = _solid(Vector3(1, 1.5, 7), Vector3(6, 3, 0.4)) if case[2] else null
		player.global_position = case[1]
		_check(not await _until(told, 2.0), "nothing to see: %s" % case[0])
		if wall:
			wall.queue_free()
	home._rest = 0.0
	player.global_position = Vector3(1, 0.05, 9)
	await _for(0.6)
	player.global_position = Vector3(30, 0.05, 9)
	_check(not await _until(told, 2.0), "0.6 s in front of it is not enough")
	home.take()
	home._rest = 0.0
	player.global_position = Vector3(1, 0.05, 9)
	_check(not await _until(told, 2.5), "a house of yours tells nobody")
	await _clear()

# ---------- (3) ----------

func _lawn() -> void:
	print("-- the lawn")
	await _street(1)
	var home := street.homes[0]
	home._rest = 1.0e6 # the eye has nothing to do with it
	var e := await _robot("brute", Vector3(2.2, 0.1, 3))
	var full := _hp(e)
	await _for(3.0)
	_check(home.lawn == SmartHome.Lawn.DRY and _hp(e) == full, "the cloud's lawn lets a robot stand")
	player.global_position = Vector3(-1.5, 0.05, 3)
	var t0 := GameState.game_time()
	await _until(func() -> bool: return home.lawn == SmartHome.Lawn.TELL, 3.0)
	var tell_at := GameState.game_time() - t0
	var hp0 := _hp(player)
	await _until(func() -> bool: return _hp(player) < hp0, 3.0)
	var hurt_at := GameState.game_time() - t0
	_check(tell_at > 0.6 and hurt_at - tell_at > 0.8, "it warns before it bites", "(heads up after %.2f s, current after %.2f)" % [tell_at, hurt_at])
	await _until(func() -> bool: return home.lawn == SmartHome.Lawn.REST, 5.0)
	_check(hp0 - _hp(player) >= 30.0 and hp0 - _hp(player) <= 50.0 and _hp(e) == full, "a whole run costs a player who stays, and no robot", "(%.0f health)" % (hp0 - _hp(player)))
	_check(Damageable.source_label(home, player) == "SMART SPRINKLER", "and it has a name on the death screen")
	home.take()
	hp0 = _hp(player)
	var pace0 := e.pace
	await _until(func() -> bool: return home.lawn == SmartHome.Lawn.LIVE and _hp(e) < full, 4.0)
	_check(is_equal_approx(e.pace, pace0 * SmartHome.WET), "yours slows the robot on it", "(pace %.2f)" % e.pace)
	_check(not e._has_last_known, "which does not take the house for whoever hit it")
	await _until(func() -> bool: return home.lawn == SmartHome.Lawn.REST, 5.0)
	var took := full - _hp(e)
	_check(took >= 90.0 and took <= 115.0 and _hp(player) == hp0, "a whole run costs the robot, and not the player on it", "(%.0f health)" % took)
	e.global_position = Vector3(20, 0.1, 20)
	await _for(1.3)
	_check(is_equal_approx(e.pace, pace0), "off the lawn it has its pace back", "(%.2f)" % e.pace)
	var boss := await _robot("colossus", Vector3(2.0, 0.1, 3))
	boss.hp.invulnerable = false # as he is once he has landed
	boss.global_position = Vector3(2.0, 0.1, 3)
	var bhp := _hp(boss)
	await _until(func() -> bool: return home.lawn == SmartHome.Lawn.LIVE, 9.0)
	await _until(func() -> bool: return home.lawn == SmartHome.Lawn.REST, 5.0)
	_check(bhp - _hp(boss) >= 270.0, "GOLIATH takes three times that", "(%.0f of %.0f)" % [bhp - _hp(boss), bhp])
	var fly := await _robot("drone", Vector3(1, 4.0, 3))
	boss.global_position = Vector3(40, 0.1, 40)
	var fhp := _hp(fly)
	await _for(7.0)
	_check(_hp(fly) == fhp and home.lawn == SmartHome.Lawn.DRY, "what flies over it stays dry")
	e.global_position = Vector3(2.2, 0.1, 3)
	await _until(func() -> bool: return e.pace < pace0, 3.0)
	street.queue_free()
	await _ticks(3)
	_check(is_equal_approx(e.pace, pace0) and PaperRound.now == null, "with the level gone nothing is left slow")
	await _clear()

# ---------- (4) ----------

func _reset() -> void:
	print("-- the cloud wants it back")
	await _street(3)
	for h in street.homes:
		h._rest = 1.0e6
	var home := street.homes[1]
	var e := await _robot("brute", Vector3(6, 0.1, 22), false)
	street._reset_in = 0.0
	await _for(0.5)
	_check(street.tech == null, "nobody is sent while no house is yours")
	home.take()
	home._set_lawn(SmartHome.Lawn.REST) # its lawn has its own part of this probe
	home._t = -1.0e6
	street._reset_in = 0.3
	_check(await _until(func() -> bool: return street.tech == e, 4.0), "a robot is sent to the door")
	_check(await _until(func() -> bool: return street.tech_t > 1.0, 20.0), "and gets there", "(%.1f m from it)" % e.global_position.distance_to(home.global_position))
	e.hp.apply_damage(5.0, null)
	await _ticks(2)
	_check(street.tech == e, "the lawn's current does not stop it")
	e.hp.apply_damage(5.0, player)
	await _ticks(2)
	_check(street.tech == null and e.driver == null and home.of == SmartHome.Of.YOU, "a shot does")
	street._reset_in = 0.1
	e.target = null
	e.lose_track()
	await _until(func() -> bool: return street.tech == e, 6.0)
	var t0 := GameState.game_time()
	var lost := await _until(func() -> bool: return home.of == SmartHome.Of.CLOUD, 25.0)
	_check(lost and e.driver == null, "left alone it takes the house back", "(after %.1f s)" % (GameState.game_time() - t0))
	await _clear()

# ---------- (5) ----------

func _vote() -> void:
	print("-- the vote")
	await _street(6)
	for h in street.homes:
		h._rest = 1.0e6
	var won := [0]
	var count := func() -> void: won[0] += 1
	GameState.street_won.connect(count)
	var paper := PaperRound.PAPER.instantiate() as Newspaper
	paper.headline = Newspaper.HEADLINES[0]
	add_child(paper)
	paper.set_physics_process(false)
	var need := street.enough()
	_check(need == 4, "two thirds of 6 houses", "(%d)" % need)
	for i in need - 1:
		street.delivered(street.homes[i], paper, player)
	await _ticks(2)
	_check(not street.won and won[0] == 0 and street.yours() == need - 1, "%d of 6 are not enough" % (need - 1))
	var victim := await _robot("android", street.homes[5].to_global(Vector3(0, 0.1, 9)))
	var e := await _robot("brute", street.homes[5].to_global(Vector3(2, 0.1, 3)))
	var had := _hp(e)
	var vhad := _hp(victim)
	street.delivered(street.homes[need - 1], paper, player)
	_check(street.won and won[0] == 1, "%d are" % need)
	_check(await _until(func() -> bool: return street.yours() == 6, 4.0), "the rest of the street follows")
	_check(await _until(func() -> bool: return street.homes.all(func(h: SmartHome) -> bool: return h.lawn == SmartHome.Lawn.LIVE), 2.0), "every lawn runs")
	var mine := func() -> Array: return get_tree().get_nodes_in_group("hijacked").filter(func(n: Node) -> bool: return n is EnemyVacuum)
	_check(await _until(func() -> bool: return mine.call().size() == PaperRound.VACUUMS, 3.0), "three vacuums come out", "(%d)" % mine.call().size())
	_check(await _until(func() -> bool: return _hp(victim) < vhad, 20.0), "and fight for you", "(%.0f off a robot 9 m from a door)" % (vhad - _hp(victim)))
	_check(await _until(func() -> bool: return not is_instance_valid(e) or had - _hp(e) > 120.0, 8.0), "a robot on a lawn has a bad time")
	street._reset_in = 0.0
	await _for(1.0)
	_check(street.tech == null, "nobody is sent any more")
	GameState.street_won.disconnect(count)
	paper.queue_free()
	await _clear()

# ---------- (6) ----------

## The crosshair on `goal`, and nothing known of how a paper falls.
func _aimed_throw(h: SmartHome, at: Vector3, goal: Vector3, run := Vector3.ZERO) -> bool:
	var kind := street._rack(player)
	for n in get_tree().current_scene.get_children():
		if n is Newspaper:
			n.free()
	h.of = SmartHome.Of.CLOUD
	player.velocity = run
	player.global_position = at
	await _ticks(1)
	var to: Vector3 = goal - player.camera.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	player.head.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())
	player.grenade_type = kind
	player.grenade_counts[kind] = 3
	player._grenade_cd = 0.0
	player.velocity = run
	player._throw_grenade()
	return await _until(func() -> bool: return h.of == SmartHome.Of.YOU, 2.5)

func _aim() -> void:
	print("-- a throw at a door")
	await _street(3)
	player.set_physics_process(false)
	street.set_physics_process(false)
	var h := street.homes[1]
	for what: Array in [["door", Vector3(0, 1.2, 0.3)], ["ring on the porch", Vector3(0, 0.1, 1.6)]]:
		var short: Array = []
		for far: float in [8.0, 15.0, 24.0]:
			for side: float in [-5.0, 3.0]:
				for run: float in [0.0, 5.5]:
					if not await _aimed_throw(h, h.to_global(Vector3(side, 0.05, far)), h.to_global(what[1]), h.global_transform.basis.x * run):
						short.append([far, side, run])
		_check(short.is_empty(), "with the crosshair on the %s it lands there, from 8 to 24 m" % what[0], "(%d of 12 did not: %s)" % [short.size(), short.slice(0, 4)])
	var at := h.to_global(Vector3(0, 0.05, 20))
	var wide := await _aimed_throw(h, at, h.to_global(Vector3(3.6, 1.2, 0.3)))
	var high := await _aimed_throw(h, at, h.to_global(Vector3(0, 60.0, 0.3)))
	_check(not wide and not high, "beside the door, or into the sky, it goes where it is thrown", "(%s, %s)" % [wide, high])
	h.of = SmartHome.Of.YOU
	_check(street.door_in_line(player.camera.global_position, h.to_global(Vector3(0, 1.2, 0.3)) - player.camera.global_position) == null, "a house that is yours asks for nothing")
	await _clear()

# ---------- (7) ----------

func _hint() -> void:
	print("-- who has no paper")
	await _street(1)
	var said: Array[String] = []
	var note := func(text: String) -> void: said.append(text)
	GameState.teach_hint.connect(note)
	GameState._taught.erase("paper_find")
	var h := street.homes[0]
	var kind := street._rack(player)
	player.grenade_counts[kind] = 2
	h._tell(player)
	_check(said.is_empty(), "who has papers knows about them")
	player.grenade_counts[kind] = 0
	h._tell(player)
	h._tell(player)
	_check(said.size() == 1 and said[0].contains("yellow box"), "a house that tells on somebody without one has the way out named, once", str(said))
	GameState.teach_hint.disconnect(note)
	await _clear()

# ---------- (8) ----------

func _level() -> void:
	for id: String in ["suburb", "suburb_boss"]:
		print("-- %s" % id)
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		await _ticks(12)
		get_tree().call_group("enemy", "queue_free")
		for s in lvl.find_children("*", "EnemySpawner", true, false):
			s.queue_free()
		street = PaperRound.now
		player = GameState.primary_player() as CharacterBody3D
		player.set_physics_process(false)
		(player.get_node("Damageable") as Damageable).invulnerable = true
		street.set_physics_process(false) # no vote half way through, and nobody asks for the boxes
		var solid: Array = (LevelDefs.get_def(id)["buildings"] as Array).filter(func(b: Dictionary) -> bool: return not b.get("open", false))
		_check(street.homes.size() == solid.size(), "every solid house has a home", "(%d)" % street.homes.size())
		var space := get_world_3d().direct_space_state
		var map: RID = get_viewport().find_world_3d().navigation_map
		var spawn: Vector3 = player.global_position
		for s in street.stands:
			var q := PhysicsShapeQueryParameters3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 0.45
			cap.height = 1.8
			q.shape = cap
			q.collision_mask = 1
			var sides := 0
			for k in 8:
				q.transform = Transform3D(Basis(), s.global_position + Vector3(cos(k * TAU / 8), 0, sin(k * TAU / 8)) * 1.0 + Vector3.UP * 1.0)
				sides += int(space.intersect_shape(q, 1).is_empty())
			var path := NavigationServer3D.map_get_path(map, spawn, s.global_position, true)
			var short := path[path.size() - 1].distance_to(s.global_position) if path.size() > 0 else 99.0
			player.global_position = s.global_position + Vector3(0.9, 0.05, 0)
			for k in 8:
				var at := s.global_position + Vector3(cos(k * TAU / 8), 0, sin(k * TAU / 8)) * 1.0
				q.transform = Transform3D(Basis(), at + Vector3.UP * 1.0)
				if space.intersect_shape(q, 1).is_empty():
					player.global_position = at + Vector3.UP * 0.05
					break
			var i := street._rack(player)
			player.grenade_counts[i] = 0
			var got := await _until(func() -> bool: return player.grenade_counts[i] == PaperRound.CARRIES, 2.0)
			_check(got and sides >= 5 and short < 2.0, "the box at %s" % Vector2(s.global_position.x, s.global_position.z).round(), "(%d of 8 sides open, a path to %.1f m of it)" % [sides, short])
		# The cloud's way back, on the level's own navmesh.
		var one := street.homes[0]
		one.take()
		one._set_lawn(SmartHome.Lawn.REST)
		one._t = -1.0e6
		var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
		player.global_position = Vector3(0, 60, 0)
		e.position = one.to_global(Vector3(4, 0.3, 24))
		add_child(e)
		street.set_physics_process(true)
		await _ticks(3)
		street._reset_in = 0.0
		var sent := await _until(func() -> bool: return street.tech == e, 4.0)
		var gone := await _until(func() -> bool: return one.of == SmartHome.Of.CLOUD, 30.0)
		_check(sent and gone, "a robot finds its way to a door and takes the house back")
		street.set_physics_process(false)
		e.queue_free()
		var kind := street._rack(player)
		var missed := []
		for h in street.homes:
			var from := Vector3.INF
			for off: Vector3 in [Vector3(0, 0, 11), Vector3(2, 0, 11), Vector3(-2, 0, 11), Vector3(0, 0, 8), Vector3(3, 0, 8), Vector3(-3, 0, 8)]:
				if await _throws(h, h.to_global(off), kind):
					from = off
					break
			if from == Vector3.INF:
				missed.append(h.number)
		_check(missed.is_empty(), "a real throw from the street lands on every porch", "(missed: %s)" % [missed] if not missed.is_empty() else "(%d of %d)" % [street.yours(), street.homes.size()])
		LevelIds.unload(lvl)
		await _ticks(4)

## The player stands `at`, aims at the middle of the porch the way one does, and throws.
func _throws(h: SmartHome, at: Vector3, kind: int) -> bool:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.DOWN * 3.0, 1)
	var under := get_world_3d().direct_space_state.intersect_ray(q)
	if under.is_empty():
		return false
	player.velocity = Vector3.ZERO
	player.global_position = under["position"] + Vector3.UP * 0.05
	player.grenade_type = kind
	player.grenade_counts[kind] = 3
	player._grenade_cd = 0.0
	var eye: Vector3 = player.camera.global_position
	var goal := h.to_global(Vector3(0, 1.2, 0.6))
	var flat := Vector2(goal.x - eye.x, goal.z - eye.z)
	player.rotation.y = atan2(-flat.x, -flat.y)
	# 17 m/s along the look and 3.5 up: the look that brings it down on the porch
	var best := 0.0
	var off := 1.0e9
	for i in 61:
		var pitch := deg_to_rad(-30.0 + i)
		var t := flat.length() / maxf(0.1, 17.0 * cos(pitch))
		var y := eye.y + (17.0 * sin(pitch) + 3.5) * t - 4.9 * t * t
		if absf(y - goal.y) < off:
			off = absf(y - goal.y)
			best = pitch
	player.head.rotation.x = best
	await _ticks(1)
	player._throw_grenade()
	return await _until(func() -> bool: return h.of == SmartHome.Of.YOU, 2.5)
