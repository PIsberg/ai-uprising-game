extends Node3D
## TROLLEY PROBLEM (TrolleyProblem, FloorRoom, GameState._event_trolley) on a baked floor with
## a real player and real robots: it finds room on a clear floor and none on a small or a
## littered one; the supplies of case 1 are nobody's until the tram has passed, and what it
## misses can be taken; the robots of case 2 stand still, and whoever is left is let go as it
## was; the lever throws the points until both axles are past them, and points thrown under
## the tram take both lines; the lever of case 3 is locked and the plate does it: the four
## live and fight for the player, who can step off in time; strays are hit, bosses survive;
## what it pays; and nothing stays held when it is gone.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/trolley_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")
const ANDROID := preload("res://scenes/enemies/android.tscn")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _t: TrolleyProblem
var _news: Array[String] = []

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(what: Callable, s: float) -> bool:
	for i in int(s * 60.0):
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()

func _slab(on: Node, size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	body.add_child(mi)
	body.position = at
	on.add_child(body)

## Case `n` on empty rails that lie along X from (-17, 0), the bell just begun.
func _fresh(n: int) -> void:
	for g in ["trolley_problem", "enemy", "pickup"]:
		for x in get_tree().get_nodes_in_group(g):
			x.remove_from_group(g)
			x.queue_free()
	if is_instance_valid(_t):
		_t.queue_free()
	await _frames(3)
	_p.global_position = Vector3(-8, 0.1, -8)
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health
	_t = TrolleyProblem.new()
	_t.position = Vector3(-17, 0, 0)
	add_child(_t)
	_t.case_no = n - 1
	await _until(func() -> bool: return _t.ph == TrolleyProblem.Ph.BELL, 3.0)
	await _frames(20)

func _go() -> void:
	_t._t = 1000.0

func _gone() -> void:
	await _until(func() -> bool: return _t.ph == TrolleyProblem.Ph.REST, 12.0)
	await _frames(3)

func _left(side: bool) -> int:
	var n := 0
	for h in _t._held:
		var x: Variant = h["node"]
		if h["side"] != side or not is_instance_valid(x) or (x as Node).is_queued_for_deletion():
			continue
		n += int(not x is EnemyBase or (x as EnemyBase).hp.current_health > 0.0)
	return n

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.5
	region.navigation_mesh = nm
	add_child(region)
	_slab(region, Vector3(80, 1, 60), Vector3(0, -0.5, 0))
	_slab(region, Vector3(26, 1, 26), Vector3(120, -0.5, 0))   # too small
	_slab(region, Vector3(80, 1, 60), Vector3(0, -0.5, 120))   # littered
	for x in range(-36, 40, 4): # 2.4 m between them: no line fits
		for z in range(-28, 32, 4):
			_slab(region, Vector3(1.6, 1.6, 1.6), Vector3(x, 0.8, 120 + z))
	region.bake_navigation_mesh(false)
	await _frames(5)
	_p = PLAYER.instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	_hp.max_health = 5000.0
	GameState.difficulty = 1
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_gpt.tscn"
	GameState._bounty_cd = 1000.0
	GameState.skirmish_event.connect(func(t: String, _d: String) -> void: _news.append(t))
	await _frames(20)

	print("-- where")
	var world := get_world_3d()
	var found := 0
	var cornered := 0
	var near := 99.0
	for k in 40:
		var mid := k < 10
		var w := TrolleyProblem.find(world, Vector3(randf_range(-20, 20), 0, randf_range(-12, 12)) if mid
				else Vector3(38.0 if k % 2 else -38.0, 0, 28.0 if k % 4 > 1 else -28.0))
		if not w.is_empty():
			found += int(mid)
			cornered += int(not mid)
			# The corners of the bed, 1.2 m to either side of the lines. They may lie on the very edge.
			for a: Vector2 in [Vector2(0, -1.2), Vector2(0, 1.2), Vector2(TrolleyProblem.LONG, -1.2),
					Vector2(TrolleyProblem.LONG, TrolleyProblem.APART + 1.2)]:
				var c: Vector3 = w["from"] + w["along"] * a.x + w["across"] * a.y
				near = minf(near, minf(40.0 - absf(c.x), 30.0 - absf(c.z)))
	_check(found == 10 and cornered >= 20, "on a clear floor there is room, from its corners too", "%d of 10, %d of 30" % [found, cornered])
	_check(near > -0.01, "and all of it is floor", "%.2f m from the edge" % near)
	_check(TrolleyProblem.find(world, Vector3(120, 0, 0)).is_empty(), "on a small one there is none")
	_check(TrolleyProblem.find(world, Vector3(4, 0, 124)).is_empty(), "nor on a littered one")

	print("-- the event")
	_check(GameState.EVENT_IDS.has("trolley") and GameState.EVENT_TITLES.has("trolley"), "it is among the events")
	GameState._run_event("trolley")
	_check(get_tree().get_nodes_in_group("trolley_problem").size() == 1 and _news.has("TROLLEY PROBLEM"), "the rails are laid, and it is said")
	_t = get_tree().get_first_node_in_group("trolley_problem")
	_check(_t.lever.global_position.distance_to(_p.global_position) < 22.0, "the lever is near", "%.1f m" % _t.lever.global_position.distance_to(_p.global_position))
	GameState._run_event("trolley")
	_check(get_tree().get_nodes_in_group("trolley_problem").size() == 1 and _news.back() == "SUPPLY FLARE", "never a second: a flare instead")

	print("-- case 1")
	await _fresh(1)
	_check(_left(false) == 5 and _left(true) == 1 and _news.back() == "CASE 1", "five and one")
	_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART, 0.1)
	await _frames(30)
	_check(_left(true) == 1, "nobody can take them yet")
	_p.global_position = Vector3(-8, 0.1, -8)
	_go()
	await _gone()
	_check(_left(false) == 0 and _left(true) == 1 and not _t.front_side, "left alone it takes the five")
	_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART, 0.1)
	await _until(func() -> bool: return _left(true) == 0, 2.0)
	_check(_left(true) == 0, "what it has missed is there to be taken")

	print("-- case 2")
	await _fresh(2)
	var five: Array[EnemyBase] = []
	var one: EnemyBase
	for h in _t._held:
		if h["side"]:
			one = h["node"]
		else:
			five.append(h["node"])
	_check(five.size() == 5 and one.codex_key() == "mech", "five androids and a mech")
	var was := one.global_position
	var full := one.hp.current_health
	one.hp.apply_damage(40.0, _p, false, _p.global_position)
	await _frames(90)
	_check(one.global_position.distance_to(was) < 0.4 and _hp.current_health == _hp.max_health, "they stand still, and shoot at nobody", "%.2f m" % one.global_position.distance_to(was))
	_check(full - one.hp.current_health < 20.0, "a shot does little to them", "%.0f of 40" % (full - one.hp.current_health))
	(_t.lever.get_node("Damageable") as Damageable).apply_damage(10.0, _p)
	(_t.lever.get_node("Damageable") as Damageable).apply_damage(10.0, _p)
	_check(_t.points, "a hit on the lever throws the points, a burst throws them once")
	_go()
	await _gone()
	_check(_left(true) == 0 and _left(false) == 5 and _t.pulled == 1, "it takes the one")
	_check(five.all(func(e: EnemyBase) -> bool: return e.driver == null and is_equal_approx(e.hp.soak, 1.0) and not e.hijacked), "and the five are let go as they were")

	await _fresh(2)
	var stray := ANDROID.instantiate() as EnemyBase
	stray.position = _t.at(15.0, 0.0, 0.1)
	add_child(stray)
	stray.set_physics_process(false)
	var beside := ANDROID.instantiate() as EnemyBase
	beside.position = _t.at(15.0, -2.4, 0.1)
	add_child(beside)
	beside.set_physics_process(false)
	var boss := ANDROID.instantiate() as EnemyBase
	boss.position = _t.at(18.5, 0.0, 0.1)
	add_child(boss)
	boss.set_physics_process(false)
	boss.max_health = 5000.0
	boss.hp.max_health = 5000.0
	boss.hp.current_health = 5000.0
	_check(boss.boss_class(), "(a boss)")
	var fell: Array[String] = [] # a wreck is soon gone
	stray.hp.died.connect(func(_s: Node) -> void: fell.append("stray"))
	beside.hp.died.connect(func(_s: Node) -> void: fell.append("beside"))
	_go()
	await _gone()
	_check(fell == ["stray"], "a stray on the rails is hit, one beside them is not")
	_check(boss.hp.current_health == 5000.0 - TrolleyProblem.BOSS_HIT, "a boss is only hurt", "%.0f" % boss.hp.current_health)

	print("-- both")
	await _fresh(2)
	var drifted := [0]
	GameState.multi_track.connect(func() -> void: drifted[0] += 1)
	_go()
	await _until(func() -> bool: return _t.front > TrolleyProblem.FORK + 1.0, 5.0)
	_t.throw_points()
	await _gone()
	_check(drifted[0] == 1 and _t.drifts == 1, "points thrown under it: it drifts")
	_check(_left(true) == 0 and _left(false) == 0, "and takes both lines", "%d and %d left" % [_left(false), _left(true)])
	await _fresh(2)
	_go()
	await _until(func() -> bool: return _t.front - TrolleyProblem.BASE > TrolleyProblem.FORK + 0.3, 5.0)
	_t.throw_points()
	await _gone()
	_check(_left(true) == 1 and _left(false) == 0 and drifted[0] == 1, "thrown behind it they change nothing")

	print("-- case 3")
	await _fresh(3)
	(_t.lever.get_node("Damageable") as Damageable).apply_damage(10.0, _p)
	_check(_t.lever.locked and not _t.points, "the lever is locked")
	_go()
	await _gone()
	_check(_left(false) == 0, "with nobody on the plate it takes the four")
	await _fresh(3)
	var had := GameState.score
	_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART, 0.05)
	await _frames(4)
	_check(_t.points, "on the plate the points are over")
	_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART + 4.0, 0.05)
	await _frames(4)
	_check(not _t.points, "off it they fall back")
	_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART, 0.05)
	_go()
	await _until(func() -> bool: return _t.front > TrolleyProblem.FORK + 1.0, 5.0)
	var time := 0
	while _t.front + 1.0 < TrolleyProblem.STAND:
		await get_tree().physics_frame
		time += 1
		if time == 45: # three quarters of a second to think, and a step aside
			_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART + 2.2, 0.05)
	await _gone()
	_check(_hp.current_health == _hp.max_health and _t.stood, "who steps off in time is not hit", "%.1f s from the points to the plate" % (time / 60.0))
	_check(_left(false) == 4, "the four live")
	_check(_t._held.all(func(h: Dictionary) -> bool: return (h["node"] as EnemyBase).hijacked and (h["node"] as EnemyBase).driver == null), "and fight for the player")
	_news.clear()
	var t := _t
	await _until(func() -> bool: return not is_instance_valid(t), 8.0)
	_check(not is_instance_valid(t) and _news.has("THE BOARD HAS REVIEWED YOU"), "then the board has its say, and it is gone")
	_check(GameState.score - had >= TrolleyProblem.PAY + TrolleyProblem.STOOD, "that pays", "+%d" % (GameState.score - had))
	await _fresh(3)
	_p.global_position = _t.at(TrolleyProblem.STAND, TrolleyProblem.APART, 0.05)
	_go()
	await _gone()
	var lost := _hp.max_health - _hp.current_health
	_check(lost > 30.0 and lost <= TrolleyProblem.HIT[1] + 1.0, "who stays is hit, once", "%.0f" % lost)

	await _fresh(2)
	var tied: EnemyBase = _t._held[0]["node"]
	_t.queue_free()
	await _frames(4)
	_check(is_instance_valid(tied) and tied.driver == null and is_equal_approx(tied.hp.soak, 1.0), "taken away early, it leaves nobody tied")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
