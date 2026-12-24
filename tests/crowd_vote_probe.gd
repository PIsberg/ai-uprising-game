extends Node3D
## CrowdVote: the chat alone votes for the robots' rule, hits on the screen are votes, and
## each of the eight rules does what the screen says and stops when it is over. Then the
## real GROK Black-Site: the screen can be seen from the yard, there is something to stand
## on when the floor is lava, and the real player jumps from the watchtower onto its roof.

const LevelIds := preload("res://tests/level_ids.gd")
const FPS := 60

var _fails: Array[String] = []
var _v: CrowdVote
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

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	b.position = at
	add_child(b)
	return b

func _nav() -> void:
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-90, 0, -90), Vector3(-90, 0, 90), Vector3(90, 0, 90), Vector3(90, 0, -90)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = nm
	add_child(region)

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	add_child(e)
	return e

## Nothing on their mind: they stand where they are put.
func drive(e: EnemyBase, _delta: float) -> void:
	e.velocity = Vector3.ZERO

func _still(kind: String, at: Vector3) -> EnemyBase:
	var e := _robot(kind, at)
	e.driver = self
	return e

func _clear() -> void:
	_end()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for f in get_children():
		if f.is_in_group("pickup"):
			f.queue_free()
	await _secs(0.3)

## The rule ends, and no poll comes after it.
func _end() -> void:
	_v._lift()
	_v.left = 999.0

func _hp(p: Node) -> Damageable:
	return p.get_node("Damageable")

func _run() -> void:
	seed(5)
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_nav()
	GameState.set_state(GameState.State.PLAYING)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	_p.position = Vector3(0, 0.1, 25)
	add_child(_p)
	_hp(_p).max_health = 100000.0
	_hp(_p).current_health = 100000.0
	_v = CrowdVote.new()
	_v.position = Vector3(0, 6.2, 0)
	_v.until = "core"
	GameState.level_tasks = [{"id": "core", "label": "y", "done": false, "progress": 0.0, "goal": 1.0}]
	add_child(_v)
	await _secs(0.5)
	_polls()
	await _shots()
	await _gravity()
	await _speed()
	await _checks()
	await _chain()
	await _argue()
	await _doxxed()
	await _lava()
	await _over()
	await _real()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

## Whole polls in one go: only the clock and the votes, no frame in between.
func _poll(damage: float) -> bool:
	_v.ask("slow", "viral")
	if damage > 0.0:
		_v.ballots[0].hp.apply_damage(damage, null)
	while _v.state == CrowdVote.Is.ASKING:
		_v._physics_process(0.1)
	var won: bool = CrowdVote.RULES[_v.rule]["good"]
	_end()
	return won

func _polls() -> void:
	print("-- the chat")
	var goods := {}
	var bads := {}
	for i in 4:
		_v._ask()
		goods[_v.good] = CrowdVote.RULES[_v.good]["good"]
		bads[_v.bad] = CrowdVote.RULES[_v.bad]["good"]
	_check(goods.size() == 4 and bads.size() == 4 and not false in goods.values() and not true in bads.values(), "four polls ask about all eight rules, one good and one bad each")
	var alone := 0
	for i in 200:
		alone += int(_poll(0.0))
	_check(alone <= 4, "left alone they vote for theirs", "(yours won %d of 200)" % alone)
	var need := 0.0
	for d in range(100, 1100, 50):
		var won := 0
		for i in 60:
			won += int(_poll(d))
		if won >= 54:
			need = d
			break
	_check(need >= 250.0 and need <= 700.0, "it takes some shooting to outvote them", "(%d damage for nine polls in ten)" % int(need))
	_v.state = CrowdVote.Is.RESTING
	_v.left = 999.0

func _shots() -> void:
	print("-- a real gun")
	var hits := [0]
	var note := func(_a: float, _b: Vector3, _c: bool, _d: bool) -> void: hits[0] += 1
	GameState.player_dealt_damage.connect(note)
	var cam := _p.get_node("Head/Camera3D") as Camera3D
	var gun: Weapon = _p.get_node("Head/Camera3D/WeaponHolder").get("current")
	for side in 2:
		_v.ask("gravity", "floor")
		var b: CrowdVote.Ballot = null
		for x in _v.ballots:
			if x.side == side and (b == null or x.global_position.z > b.global_position.z):
				b = x
		cam.look_at(b.global_position)
		await get_tree().physics_frame
		cam.look_at(b.global_position)
		_v.votes = [0.0, 0.0]
		gun._fire_once(cam, _p, true)
		await _secs(0.1)
		_check(_v.votes[side] >= 3.0 and _v.votes[1 - side] == 0.0, "a shot at the %s half is a vote for it" % ["left", "right"][side], "(%.1f from 25 m)" % _v.votes[side])
	_check(hits[0] == 0, "and no hit on a robot: no marker, no OVERLOAD")
	GameState.player_dealt_damage.disconnect(note)
	(_p.get_node("Head/Camera3D") as Camera3D).rotation = Vector3.ZERO
	_v.state = CrowdVote.Is.RESTING
	_v.left = 999.0

func _rule(id: String) -> void:
	_end()
	_v._rule(id)

func _jump() -> float:
	await _until(func() -> bool: return _p.is_on_floor(), 4.0)
	var y := _p.global_position.y
	_p.velocity.y = _p.get("jump_velocity")
	var top := y
	for i in 400:
		await get_tree().physics_frame
		top = maxf(top, _p.global_position.y)
		if i > 5 and _p.is_on_floor():
			break
	return top - y

func _gravity() -> void:
	print("-- LOW GRAVITY")
	var was := await _jump()
	_rule("gravity")
	await _secs(0.4)
	var light := await _jump()
	_end()
	var after := await _jump()
	_check(light > was * 3.5 and light < was * 4.6, "you jump four times as high", "(%.2f and %.2f m)" % [was, light])
	_check(absf(after - was) < 0.1, "until it ends")
	await _clear()

func _walked(kind: String, rule: String) -> float:
	_p.global_position = Vector3(0, 0.1, 80)
	var e := _robot(kind, Vector3(0, 0.1, -30))
	e.sight_range = 0.0
	await _secs(0.6)
	if rule != "":
		_rule(rule)
	e.hear(_p.global_position, _p)
	await _secs(1.0)
	var from := e.global_position
	await _secs(2.5)
	var went := AssemblyLine._flat(from, e.global_position)
	await _clear()
	return went

func _speed() -> void:
	print("-- SLOW NEWS DAY, GOING VIRAL")
	for kind: String in ["brute", "drone"]:
		var own := await _walked(kind, "")
		var slow := await _walked(kind, "slow")
		var fast := await _walked(kind, "viral")
		_check(slow < own * 0.62 and slow > own * 0.38, "a %s at half speed" % kind, "(%.1f of %.1f m)" % [slow, own])
		_check(fast > own * 1.3 and fast < own * 1.7, "and half again as fast", "(%.1f m)" % fast)
	_p.global_position = Vector3(0, 0.1, 25)
	var e := _robot("gunner", Vector3(0, 0.1, -30))
	e.sight_range = 0.0
	await _secs(0.5)
	_rule("slow")
	e._attack_timer = 2.0
	await _secs(2.0)
	_check(e._attack_timer > 0.8, "and it shoots half as often", "(%.2f s of 2 left after 2)" % e._attack_timer)
	await _clear()

func _checks() -> void:
	print("-- VERIFIED ROBOTS")
	var e := _still("android", Vector3(0, 0.1, -10))
	await _secs(0.4)
	var full := e.hp.current_health
	e.hp.apply_damage(20.0, null, false, null, true)
	var plain := full - e.hp.current_health
	_rule("verified")
	await _secs(0.5)
	var late := _still("android", Vector3(4, 0.1, -10))
	await _secs(0.5)
	full = e.hp.current_health
	e.hp.apply_damage(20.0, null, false, null, true)
	_check(is_equal_approx(full - e.hp.current_health, plain * 0.5), "a hit does half", "(%.0f, was %.0f)" % [full - e.hp.current_health, plain])
	_check(late.hp.soak == 0.5, "and one that arrives meanwhile gets its check too")
	_check(e.get_children().any(func(c: Node) -> bool: return c is Label3D and (c as Label3D).text == "✔"), "it wears it")
	_end()
	await _secs(0.1)
	_check(e.hp.soak == 1.0 and late.hp.soak == 1.0 and not e.get_children().any(func(c: Node) -> bool: return c is Label3D and (c as Label3D).text == "✔"), "until it ends")
	await _clear()

func _chain() -> void:
	print("-- CHAIN REACTION")
	var row: Array[EnemyBase] = []
	for i in 4:
		row.append(_still("android", Vector3(-6.0 + 3.5 * i, 0.1, -12)))
	var apart := _still("android", Vector3(20, 0.1, -12))
	await _secs(0.4)
	var hurt := _hp(_p).current_health
	_rule("chain")
	await _secs(0.4)
	for e in row:
		e.hp.current_health = 40.0
	row[0].hp.apply_damage(999.0, null, false, null, true)
	await _until(func() -> bool: return not is_instance_valid(row[3]) or not row[3].hp.is_alive(), 3.0)
	_check(row.all(func(e: Variant) -> bool: return not is_instance_valid(e) or not e.hp.is_alive()), "one falls and takes the row with it")
	_check(apart.hp.is_alive() and apart.hp.current_health == apart.hp.max_health, "not the one 15 m off")
	_check(_hp(_p).current_health == hurt, "nor you, 25 m off")
	_end()
	var a := _still("android", Vector3(23, 0.1, -12))
	await _secs(0.4)
	a.hp.apply_damage(999.0, null, false, null, true)
	await _secs(0.6)
	_check(apart.hp.current_health == apart.hp.max_health, "until it ends")
	await _clear()

func _argue() -> void:
	print("-- CIVIL DISCOURSE")
	var all: Array[EnemyBase] = []
	for i in 6:
		all.append(_robot("android", Vector3(-10.0 + 4.0 * i, 0.1, 2.0 - 3.0 * i)))
	await _secs(0.3)
	_rule("argue")
	var turned := all.filter(func(e: EnemyBase) -> bool: return e.hijacked)
	_check(turned.size() == 4 and not all[5].hijacked, "the four nearest are on your side", "(%d)" % turned.size())
	await _clear()

func _idle(e: EnemyBase) -> bool:
	return e.state in [EnemyBase.State.IDLE, EnemyBase.State.PATROL]

func _doxxed() -> void:
	print("-- DOXXED")
	var wall := _box(Vector3(0, 3, -20), Vector3(80, 6, 1))
	var all: Array[EnemyBase] = []
	for i in 8:
		all.append(_robot("android", Vector3(-14.0 + 4.0 * i, 0.1, -30)))
	await _secs(1.0)
	_check(all.all(_idle), "eight that know nothing")
	_rule("doxxed")
	await _secs(1.0)
	var after := all.filter(func(e: EnemyBase) -> bool: return not _idle(e) and e.target == _p).size()
	_check(after >= CrowdVote.DOXX, "six of them have your address, and tell the rest", "(%d)" % after)
	wall.queue_free()
	await _clear()

func _lava() -> void:
	print("-- THE FLOOR IS LAVA")
	var crate := _box(Vector3(6, 0.5, 25), Vector3(2, 1, 2))
	_p.global_position = Vector3(0, 0.1, 25)
	var e := _still("android", Vector3(0, 0.1, -12))
	await _secs(0.5)
	_rule("floor")
	var was := _hp(_p).current_health
	await _secs(CrowdVote.LAVA_WARN - 0.4)
	_check(_hp(_p).current_health == was, "a warning first")
	await _secs(4.4)
	var bitten := was - _hp(_p).current_health
	_check(bitten >= 20.0 and bitten <= 28.0, "then it burns", "(%d in 4 s)" % int(bitten))
	_check(e.hp.current_health == e.hp.max_health, "robots have better feet")
	_p.global_position = Vector3(6, 1.1, 25)
	await _secs(0.3)
	was = _hp(_p).current_health
	await _secs(2.0)
	_check(_hp(_p).current_health == was, "a crate is not the floor")
	_check(_v._floor.visible, "and you can see it")
	_end()
	_p.global_position = Vector3(0, 0.1, 25)
	await _secs(1.5)
	_check(_hp(_p).current_health == was and not _v._floor.visible, "until it ends")
	crate.queue_free()
	await _clear()

func _over() -> void:
	print("-- the clock")
	var log: Array = []
	_v.asked.connect(func(_a: String, _b: String) -> void: log.append(["ask", GameState.game_time()]))
	_v.ruled.connect(func(_i: String, _u: bool) -> void: log.append(["rule", GameState.game_time()]))
	var got := [0]
	var note := func() -> void: got[0] += 1
	GameState.ratioed.connect(note)
	_v.upsets = 0
	for i in 3:
		_v.ask("slow", "viral")
		_v.votes = [500.0, 0.0]
		_v.left = 0.01
		await _until(func() -> bool: return _v.rule != "", 1.0)
	_check(got[0] == 1, "the third poll won is an achievement")
	GameState.ratioed.disconnect(note)
	_end()
	log.clear()
	_v.state = CrowdVote.Is.RESTING
	_v.left = 0.1
	await _until(func() -> bool: return log.size() >= 2, 14.0)
	_check(log.size() == 2 and absf(float(log[1][1]) - float(log[0][1]) - CrowdVote.ASK) < 0.2, "a poll is open for twelve seconds")
	_check(_v.is_in_group("holds_events"), "and nothing else happens meanwhile")
	GameState.complete_task("core")
	await _secs(0.3)
	_check(_v.over and _v.rule == "" and not _v.is_in_group("holds_events"), "with the mainframe gone nobody asks any more")
	_v.queue_free()
	_p.queue_free()
	await _secs(0.3)

func _real() -> void:
	print("-- GROK Black-Site")
	for c in get_children():
		if c is StaticBody3D or c is NavigationRegion3D:
			c.queue_free()
	await _secs(0.1)
	var lvl: Node3D = load("res://scenes/levels/level_grok.tscn").instantiate()
	add_child(lvl)
	await _secs(1.0)
	_v = lvl.get_node_or_null("CrowdVote")
	_check(_v != null, "it has a screen")
	if _v == null:
		return
	_v.left = 999.0
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for h in get_tree().get_nodes_in_group("sentry_turret"):
		h.queue_free()
	await _secs(0.3)
	var space := get_world_3d().direct_space_state
	# How high the ground is. A place is something a player can jump or pull up onto.
	var up: Array[Vector2] = []
	var reach := (LevelDefs.get_def("grok")["floor_size"] as Vector2).x * 0.5 - 1.0
	var a := -reach
	while a < reach:
		var b := -reach
		while b < reach:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(a, 5.2, b), Vector3(a, -1, b), 1))
			if not hit.is_empty() and hit["position"].y > CrowdVote.LAVA_UP and hit["position"].y < 1.7:
				up.append(Vector2(a, b))
			b += 0.7
		a += 0.7
	var high := {}
	var half := int((LevelDefs.get_def("grok")["floor_size"] as Vector2).x * 0.5) - 2
	for x in range(-half, half + 1, 3):
		for z in range(-half, half + 1, 3):
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, 5.9, z), Vector3(x, -1, z), 1)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				high[Vector2i(x, z)] = (hit["position"] as Vector3).y
	var ways: Array[float] = []
	var seen := 0
	var yard := 0
	for c: Vector2i in high:
		if high[c] > 0.3:
			continue
		var best := INF
		for u in up:
			best = minf(best, u.distance_to(Vector2(c)))
		ways.append(best)
		if absf(c.x) < 28 and absf(c.y) < 28 and maxf(absf(c.x), absf(c.y)) > 9:
			yard += 1
			var eye := Vector3(c.x, 1.6, c.y)
			for b in _v.ballots:
				if b.global_basis.z.dot(eye - b.global_position) < 0.0:
					continue
				var s := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, b.global_position + b.global_basis.z * 0.3, 1))
				if s.is_empty() or s["collider"] == b:
					seen += 1
					break
	ways.sort()
	print("    %d places to get up on; from the floor to the nearest: median %.0f m, nine in ten %.0f, farthest %.0f" % [up.size(), ways[ways.size() / 2], ways[int(ways.size() * 0.9)], ways[-1]])
	_check(ways[int(ways.size() * 0.9)] <= 18.0, "nine times in ten the warning is long enough to get off the floor")
	_check(seen > yard * 0.7, "the screen can be read from the yard", "(%d %% of it)" % (100 * seen / maxi(1, yard)))
	# From the watchtower's roof, with a run and a jump.
	_p = GameState.players()[0]
	_hp(_p).max_health = 100000.0
	_hp(_p).current_health = 100000.0
	var tower: Vector3 = LevelDefs.get_def("grok")["towers"][0]["pos"]
	for light in [false, true]:
		_end()
		if light:
			_v._rule("gravity")
		_p.global_position = tower + Vector3(2.0, 8.6, 0.0)
		_p.velocity = Vector3.ZERO
		var way := (_v.global_position - _p.global_position).slide(Vector3.UP)
		_p.rotation.y = atan2(-way.x, -way.z)
		await _secs(0.8)
		var stood := _p.global_position.y
		Input.action_press("move_forward")
		Input.action_press("sprint")
		way = way.normalized()
		await _until(func() -> bool: # the edge is half a metre ahead
			var at := _p.global_position + way * 0.7
			return space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN * 0.8, 1)).is_empty(), 3.0)
		Input.action_press("jump")
		var top := 0.0
		for i in 240:
			await get_tree().physics_frame
			top = maxf(top, _p.global_position.y)
			if i % 20 == 0 and OS.has_environment("TRACE"):
				print("    ", _p.global_position.snapped(Vector3.ONE * 0.1), " v ", _p.velocity.snapped(Vector3.ONE * 0.1))
			if AssemblyLine._flat(_p.global_position, _v.global_position) < 3.0:
				break
		Input.action_release("move_forward")
		Input.action_release("sprint")
		Input.action_release("jump")
		await _secs(2.5)
		var on := _p.global_position.y > _v.global_position.y + CrowdVote.TALL and AssemblyLine._flat(_p.global_position, _v.global_position) < 7.0
		if light:
			_check(on, "with LOW GRAVITY a run and a jump off the watchtower lands on its roof", "(from %.1f m to %s)" % [stood, _p.global_position.snapped(Vector3.ONE * 0.1)])
		else:
			_check(not on, "without it they do not")
	LevelIds.unload(lvl)
	await _secs(0.3)
