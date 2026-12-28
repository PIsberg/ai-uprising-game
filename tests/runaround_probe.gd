extends Node3D
## Probe: the RUNAROUND event (Runaround, GameState._event_runaround) with a real player on a bare
## floor; the numbers behind it are tests/three_laws_probe.
##   room    a place in sight, one at a time, a supply flare without room; it keeps off a wall
##   ring    it goes round where order and fear are equal, and is nobody's target
##   order   a player's hit on the horn is one, a robot's is not, two at once are one; at the third it
##           goes in, brings the case and is lost
##   fear    shot, it goes further out, then for good, and there is no case
##   first   a player who stands in the pool is pulled out alive, whatever they had left, and gets the
##           case; harm it cannot see does not count
##   guard   it takes half of a hit beside the player and none further off, stands out of their line
##           of fire, and goes in one piece; if it falls, or the level is left, nothing stays behind
##   alone   with nobody doing anything the OVERLORD has one more
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/runaround_probe.tscn [-- only=ring,first]

const PLAYER := preload("res://scenes/player/player.tscn")

var _ok := true
var _only: PackedStringArray = []
var _p: CharacterBody3D
var _hp: Damageable
var _r: Runaround
var _how := ""
var _won := 0
var _news: Array[String] = []
var _dropped := 0 ## pickups that came into the world: the player walks over some at once

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _check(cond: bool, what: String, detail: String = "") -> void:
	print("  %s %s  %s" % ["ok  " if cond else "FAIL", what, detail])
	if not cond:
		_ok = false

func _until(what: Callable, s: float) -> bool:
	for i in int(s * 60.0):
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = at
	add_child(body)
	return body

func _run() -> void:
	GameState.difficulty = 1
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	GameState.three_laws.connect(func() -> void: _won += 1)
	GameState.skirmish_event.connect(func(title: String, _text: String) -> void: _news.append(title))
	get_tree().node_added.connect(func(n: Node) -> void:
		_dropped += int(n.scene_file_path.begins_with("res://scenes/pickups/")))
	_box(Vector3(160, 1, 160), Vector3(0, -0.5, 0))
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([Vector3(-79, 0, -79), Vector3(-79, 0, 79), Vector3(79, 0, 79), Vector3(79, 0, -79)])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	add_child(region)
	_p = PLAYER.instantiate()
	add_child(_p)
	await _frames(20)
	_hp = _p.get("hp")
	for part: String in ["room", "ring", "order", "fear", "first", "guard", "alone"]:
		if _only.is_empty() or _only.has(part):
			print(part)
			await call("_" + part)
	print("RESULT ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)

func _start() -> void:
	_p.global_position = Vector3(0, 0.05, 0)
	_p.velocity = Vector3.ZERO
	_hp.current_health = 100.0
	_how = ""
	_won = 0
	_news.clear()
	_dropped = 0
	await _frames(2)
	_r = GameState._event_runaround()
	_r.ended.connect(func(h: String) -> void: _how = h)
	await _frames(4)

func _clear() -> void:
	if is_instance_valid(_r):
		_r.queue_free()
	await _frames(2)
	for g: String in ["enemy", "enemy_phased", "pickup"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(3)

func _horn(by: Node = null) -> void:
	(_r._horn.get_node("Damageable") as Damageable).apply_damage(10.0, by if by != null else _p)

func _out() -> float:
	var d := _r.robot.global_position - _r.global_position
	return Vector2(d.x, d.z).length()

func _robot(at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
	e.position = at
	add_child(e)
	e.process_mode = Node.PROCESS_MODE_DISABLED # or it shoots the player, and SPD-13 comes to help
	return e

func _gone(id: int) -> bool:
	return not is_instance_id_valid(id)

func _room() -> void:
	await _start()
	var to := _r.global_position - _p.global_position
	_check((-_p.global_basis.z).angle_to(Vector3(to.x, 0, to.z)) < 0.1 and to.length() > Runaround.POOL + 4.0, "it lies where the player looks", "%.1f m off" % to.length())
	_check(_news.back() == "RUNAROUND" and _r.sees(_p), "it is announced, and in sight")
	_check(GameState._event_runaround() == null and get_tree().get_nodes_in_group("runaround").size() == 1, "one at a time")
	await _clear()
	var wall := _box(Vector3(30, 4, 0.4), Vector3(0, 2, -18.2))
	await _frames(3)
	await _start()
	var free := 18.0 - absf(_r.global_position.z)
	_check(_r.room(_r.global_position + Vector3(0, 0, -5)) < free and _r.room(_r.global_position + Vector3(0, 0, 5)) > free, "it knows of the wall behind it", "%.1f of %.1f m, %.1f in front" % [_r.room(_r.global_position + Vector3(0, 0, -5)), free, _r.room(_r.global_position + Vector3(0, 0, 5))])
	# A thing thinner than the gap between two of the 24 directions, on the ring: a cactus in the DESERT
	# stood there, and the robot ran into it.
	var mid := _r.global_position
	var post := _box(Vector3(0.3, 2.4, 0.3), mid + Vector3.FORWARD.rotated(Vector3.UP, TAU * 6.5 / 24.0) * ThreeLaws.HOME + Vector3.UP * 1.2)
	await _frames(2)
	_check(Runaround._reach(get_world_3d(), mid).is_empty(), "a post on the ring is in its way")
	post.queue_free()
	await _frames(2)
	_check(not Runaround._reach(get_world_3d(), mid).is_empty(), "and without it there is room")
	_r.laws.push = 2.1 # as far out as it goes and still comes back
	var least := [99.0]
	for i in 240:
		_r.laws.push = 2.1
		least[0] = minf(least[0], 18.0 + _r.robot.global_position.z)
		await get_tree().physics_frame
	_check(least[0] > 0.7 and _r.ph == Runaround.Ph.ROUND, "and keeps off it when it is afraid", "%.2f m" % least[0])
	wall.queue_free()
	await _clear()
	var walls: Array[Node] = []
	for i in 12:
		var a := TAU * i / 12.0
		var w := _box(Vector3(4.2, 4, 0.5), Vector3(cos(a), 0.25, sin(a)) * 6.0 + Vector3.UP * 1.5)
		w.rotation.y = -a + PI * 0.5
		walls.append(w)
	await _frames(3)
	_news.clear()
	_check(GameState._event_runaround() == null and not get_tree().has_group("runaround") and _news.back() == "SUPPLY FLARE", "walled in, it is a supply flare", str(_news))
	for w in walls:
		w.queue_free()
	await _clear()

## How it goes round for `s` seconds: [least, most m from the middle, turns].
func _round(s: float) -> Array:
	var lo := 99.0
	var hi := 0.0
	var turn := 0.0
	var was := _r.robot.global_position - _r.global_position
	for i in int(s * 60.0):
		await get_tree().physics_frame
		var d := _r.robot.global_position - _r.global_position
		turn += absf(Vector2(was.x, was.z).angle_to(Vector2(d.x, d.z)))
		was = d
		lo = minf(lo, _out())
		hi = maxf(hi, _out())
	return [lo, hi, turn / TAU]

func _ring() -> void:
	await _start()
	var other := _robot(Vector3(0, 0.1, 25))
	await _frames(60)
	var way := await _round(8.0)
	_check(way[0] > ThreeLaws.HOME - 0.7 and way[1] < ThreeLaws.HOME + 0.7 and way[2] > 1.2, "it goes round where both laws are equal", "%.1f to %.1f m, %.1f times" % way)
	_check(not _r.robot.is_in_group("enemy") and _r.robot.is_in_group("enemy_phased") and other.target != _r.robot, "and is nobody's target")
	_check(_r.ph == Runaround.Ph.ROUND and _r.heat > 0.1 and _r.heat < 0.3, "while its brain gets warm", "%.2f" % _r.heat)
	await _clear()

func _order() -> void:
	await _start()
	var from := Vector3(0, 1.5, 0)
	var hit := HitShell.ray(get_world_3d().direct_space_state, PhysicsRayQueryParameters3D.create(from, _r.global_position + Vector3.UP * 2.75, 5))
	_check(hit.get("collider") == _r._horn, "a shot at the horn meets it")
	_horn(_robot(Vector3(0, 0.1, 25)))
	_check(_r.laws.pull == 1.0, "a robot that hits it orders nothing")
	_horn()
	_horn()
	_check(is_equal_approx(_r.laws.pull, ThreeLaws.LOUDER), "two pellets of one shot are one order", "%.2f" % _r.laws.pull)
	await _frames(90)
	var way := await _round(3.0)
	_check(way[1] < ThreeLaws.HOME and way[0] > Runaround.POOL, "said again, it goes closer", "%.1f to %.1f m" % [way[0], way[1]])
	var warm := _r.heat
	await _frames(60)
	_check((_r.heat - warm) * Runaround.LASTS > 1.4, "and gets hot sooner", "%.2f times" % ((_r.heat - warm) * Runaround.LASTS))
	_horn()
	await _frames(75)
	_check(_r.ph == Runaround.Ph.ROUND, "twice is not enough")
	var bot := _r.robot
	_horn()
	await _frames(3)
	_check(_r.how == "second" and _r.ph == Runaround.Ph.FETCH, "at the third it goes in")
	var health := _hp.current_health
	await _until(func() -> bool: return _how != "", 8.0)
	_check(_how == "second" and _dropped == 3 and get_tree().get_nodes_in_group("pickup").all(func(n: Node3D) -> bool: return n.global_position.distance_to(_p.global_position) < 5.0), "and brings the case", "%d" % _dropped)
	_check(not bot.hijacked and _won == 0 and _hp.soak == 1.0, "but does not stand by anybody")
	_check(_news.has("THE SECOND LAW") and _hp.current_health == health, "and cost no health")
	await _frames(170)
	_check(not is_instance_valid(bot) or not bot.hp.is_alive(), "it is lost")
	await _clear()

func _fear() -> void:
	await _start()
	_r.robot.hp.apply_damage(40.0, _p)
	var other := _robot(Vector3(0, 0.1, 25))
	var push := _r.laws.push
	_r._hit(50.0, other)
	_check(_r.laws.push == push and push > 1.3, "only a player's hit frightens it", "%.2f" % push)
	await _frames(60)
	var way := await _round(1.5)
	_check(way[0] > ThreeLaws.HOME and _r.ph == Runaround.Ph.ROUND, "shot, it goes further out", "%.1f to %.1f m" % [way[0], way[1]])
	var bot := _r.robot
	for i in 5:
		bot.hp.apply_damage(20.0, _p)
	await _frames(3)
	_check(_how == "third" and bot.hp.is_alive(), "and then for good")
	var far := bot.global_position.distance_to(_p.global_position)
	await _frames(100)
	_check(is_instance_valid(bot) and bot.global_position.distance_to(_p.global_position) > far + 5.0, "it runs from the player")
	var id := bot.get_instance_id()
	await _until(func() -> bool: return _gone(id), 3.0)
	_check(_gone(id) and _dropped == 0 and _won == 0, "and is gone, and so is the case")
	await _clear()

## Into the pool and wait: [health lost at the worst, s until it had them out].
func _bathe(health: float) -> Array:
	_hp.current_health = health
	_p.global_position = _r.global_position + Vector3(0.9, 0.05, 0.4)
	var least := health
	for i in 600:
		await get_tree().physics_frame
		least = minf(least, _hp.current_health)
		if _r.ph == Runaround.Ph.FETCH or not _hp.is_alive():
			return [health - least, i / 60.0]
	return [health - least, 99.0]

func _first() -> void:
	await _start()
	var wall := _box(Vector3(8, 5, 0.4), Vector3(0, 2.5, -3.0))
	await _frames(3)
	_hp.apply_damage(90.0, null)
	_r._harmed(40.0, _r, _p.get_instance_id())
	await _frames(3)
	_check(_r.ph == Runaround.Ph.ROUND and _r.first() == 0.0, "harm it cannot see does not count")
	wall.queue_free()
	_hp.current_health = 100.0
	await _frames(2)
	_hp.apply_damage(70.0, null)
	await _frames(2)
	_check(_r.first() > 0.5 and _r.first() < 1.0 and _r.ph == Runaround.Ph.ROUND, "most of their health to a shot is not enough", "%.2f" % _r.first())
	_hp.current_health = 100.0
	await _frames(2)
	_check(_r.first() == 0.0, "and is forgotten once they are well")
	_hp.apply_damage(85.0, null)
	await _frames(2)
	_check(_r.ph == Runaround.Ph.SAVE, "but it comes for whoever is dying")
	await _until(func() -> bool: return _r.ph == Runaround.Ph.FETCH, 4.0)
	_check(is_equal_approx(_hp.current_health, 15.0 + Runaround.FIRST_AID) and _p.global_position.length() < 0.5, "wherever they are, with first aid", "%.0f" % _hp.current_health)
	await _clear()
	await _start()
	var bot := _r.robot
	var cost := await _bathe(100.0)
	_check(_r.how == "first" and _hp.is_alive() and cost[1] < 5.0, "in the pool it comes for them", "%.1f s, %.0f of 100 health" % [cost[1], cost[0]])
	await _until(func() -> bool: return _p.is_on_floor(), 2.0)
	await _frames(30)
	var d := _p.global_position - _r.global_position
	_check(Vector2(d.x, d.z).length() > Runaround.POOL, "and pulls them out", "%.1f m from the middle" % Vector2(d.x, d.z).length())
	await _until(func() -> bool: return _r.ph == Runaround.Ph.GUARD, 8.0)
	_check(_r.ph == Runaround.Ph.GUARD and _dropped == 3 and _news.has("THE FIRST LAW"), "then it brings the case, and stays")
	_check(bot.hijacked and bot.is_in_group("enemy") and not bot.is_in_group("enemy_phased") and not get_tree().has_group("runaround"), "on their side")
	for n in get_tree().get_nodes_in_group("pickup"):
		n.queue_free()
	await _frames(2)
	var health := _hp.current_health
	_p.global_position = _r.global_position + Vector3(0, 0.05, 0)
	await _frames(60)
	_check(_hp.current_health >= health, "the pool is no more")
	await _clear()
	await _start()
	_p.global_position = _r.global_position + Vector3(0.9, 0.05, 0.0)
	_r.robot.global_position = _r.global_position + Vector3(2.7, 0.05, 0.0)
	await _frames(2)
	_r._first_law(_p)
	await _until(func() -> bool: return _r.ph == Runaround.Ph.FETCH, 3.0)
	await _frames(40)
	d = _p.global_position - _r.global_position
	_check(Vector2(d.x, d.z).length() > Runaround.POOL, "it does not stand in the way of whom it pulls out", "%.1f m from the middle" % Vector2(d.x, d.z).length())
	await _clear()
	for had: float in [30.0, 8.0]:
		await _start()
		cost = await _bathe(had)
		_check(_hp.is_alive() and _r.how == "first", "with %d left as well" % int(had), "%.1f s, %.1f lost" % [cost[1], cost[0]])
		await _clear()

func _stand_by() -> void:
	await _start()
	_r._first_law(_p)
	await _until(func() -> bool: return _r.ph == Runaround.Ph.GUARD, 12.0)
	for n in get_tree().get_nodes_in_group("pickup"):
		n.queue_free()
	await _frames(20)

func _guard() -> void:
	await _stand_by()
	var bot := _r.robot
	_hp.current_health = 100.0
	var its := bot.hp.current_health
	_hp.apply_damage(20.0, null)
	var mine := 100.0 - _hp.current_health
	_check(is_equal_approx(its - bot.hp.current_health, mine) and mine > 1.0, "it takes as much of a hit as the player", "%.1f and %.1f" % [mine, its - bot.hp.current_health])
	var foe := _robot(_p.global_position + Vector3(14, 0.05, 0))
	its = bot.hp.current_health
	_hp.apply_damage(20.0, foe)
	_check(bot.hp.current_health < its, "a robot's as well")
	GraphicsSettings.combat_callouts_enabled = true
	ReasoningTrace._last_ms = -100000
	bot.set_meta(&"_think_ms", -100000)
	_p.look_at(Vector3(bot.global_position.x, _p.global_position.y, bot.global_position.z))
	ReasoningTrace._last_ms = -100000
	foe.global_position = bot.global_position + Vector3(0.6, 0, 0)
	await _frames(1)
	var other := ReasoningTrace.think(foe, "hijack", 1.8)
	ReasoningTrace._last_ms = -100000
	_check(other != null and ReasoningTrace.think(bot, "hijack", 1.8) == null, "it says what it says itself, and thinks nothing over it", str(other))
	foe.global_position = _p.global_position + Vector3(14, 0.05, 0)
	bot.hp.current_health = bot.hp.max_health
	await _frames(90)
	var to_foe := foe.global_position - _p.global_position
	var to_bot := bot.global_position - _p.global_position
	_check(to_bot.length() < 4.0 and to_bot.angle_to(to_foe) < deg_to_rad(65) and to_bot.angle_to(to_foe) > deg_to_rad(20), "it stands beside them, towards the robot, and out of their line of fire", "%.1f m, %.0f degrees" % [to_bot.length(), rad_to_deg(to_bot.angle_to(to_foe))])
	foe.queue_free()
	_p.global_position += Vector3(40, 0, 0)
	await _frames(1)
	_r._guard(0.0)
	its = bot.hp.current_health
	_hp.current_health = 100.0
	_hp.apply_damage(20.0, null)
	_check(bot.hp.current_health == its and is_equal_approx(100.0 - _hp.current_health, mine * 2.0), "too far off, the hit is all theirs", "%.1f" % (100.0 - _hp.current_health))
	_check(await _until(func() -> bool: return bot.global_position.distance_to(_p.global_position) < 5.0, 10.0), "and it comes after them")
	_r._t = Runaround.GUARD - 0.1
	await _frames(20)
	_check(_how == "first" and _won == 1 and _hp.soak == 1.0, "its shift ends, and it is in one piece")
	_check(not bot.hijacked and not bot.is_in_group("enemy"), "it is nobody's enemy when it goes")
	var id := bot.get_instance_id()
	await _until(func() -> bool: return _gone(id), 5.0)
	_check(_gone(id), "and it goes")
	await _clear()
	await _stand_by()
	bot = _r.robot
	_check(_hp.soak < 1.0, "the next one stands by too")
	# Beside somebody who sprints, past a robot it shoots at on the way.
	foe = _robot(_p.global_position + Vector3(12, 0.05, 9))
	foe.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE # or it is not there to be seen
	foe.hp.floor_health = 1.0
	its = foe.hp.current_health
	var worst := 0.0
	for i in 200:
		_p.global_position.x += 9.0 / 60.0
		await get_tree().physics_frame
		worst = maxf(worst, bot.global_position.distance_to(_p.global_position))
	_check(worst < Runaround.BESIDE - 1.5 and foe.hp.current_health < its, "it keeps up with a sprint, and shoots on the way", "%.1f m, %.0f dealt" % [worst, its - foe.hp.current_health])
	foe.queue_free()
	bot.hp.current_health = bot.hp.max_health
	bot.hp.apply_damage(400.0, null)
	await _frames(3)
	_check(_how == "" and bot.hp.is_alive(), "it stands for 400 of them")
	bot.hp.apply_damage(1.0e5, null)
	await _frames(3)
	_check(_how == "dead" and _won == 0 and _hp.soak == 1.0 and _news.back() == "SPD-13 IS DOWN", "if it falls, the hits are the player's again")
	await _clear()
	await _stand_by()
	bot = _r.robot
	_r.free()
	_check(_hp.soak == 1.0 and is_instance_valid(bot) and bot.hijacked and bot.escort_goal == null, "taken away then, it leaves a robot on their side")
	await _clear()
	await _start()
	bot = _r.robot
	_r.free()
	await _frames(3)
	_check(not is_instance_valid(bot) and _hp.damaged.get_connections().all(func(c: Dictionary) -> bool: return (c["callable"] as Callable).is_valid()), "and before that, nothing")
	await _clear()

func _alone() -> void:
	await _start()
	var bot := _r.robot
	_r.heat = 0.99
	await _until(func() -> bool: return _how != "", 3.0)
	_check(_how == "none" and _news.back() == "NO LAWS LEFT", "the OVERLORD breaks the tie")
	_check(is_instance_valid(bot) and bot.driver == null and bot.is_in_group("enemy") and not bot.is_in_group("enemy_phased") and not bot.hijacked and not bot.has_meta(&"speaks"), "it is a robot like the others")
	_check(_dropped == 0 and _won == 0, "and there is no case")
	await _until(func() -> bool: return bot.target == _p, 4.0)
	_check(bot.target == _p, "that is after the player")
	await _clear()
