extends Node3D
## PAPERCLIP MAXIMIZER (Maximizer, GameState._event_maximizer) on a baked navmesh with a
## real player and real robots: the event announces one and never a second; small it eats
## supplies and wrecks, leaves robots, guns and people alone and runs when it is shot at;
## from WANT_ROBOTS on it eats robots, but no boss, no hijacked one and none a system holds;
## it grows with every meal; at COPY_AT there are two, and never more than COPIES; from
## WANT_PLAYERS on it bites and takes rounds; what killing it pays goes by its mass; after
## LIFE it is gone by itself, and its clips after that.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/maximizer_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")
const ANDROID := preload("res://scenes/enemies/android.tscn")
const AMMO := preload("res://scenes/pickups/ammo_box.tscn")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _m: Maximizer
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

func _nav_floor(size: float) -> void:
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.5
	region.navigation_mesh = nm
	add_child(region)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size, 1, size)
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	body.add_child(mi)
	body.position.y = -0.5
	region.add_child(body)
	region.bake_navigation_mesh(false)
	await _frames(5)

func _robot(at: Vector3) -> EnemyBase:
	var e := ANDROID.instantiate() as EnemyBase
	e.position = at
	add_child(e)
	return e

func _ammo(at: Vector3) -> Pickup:
	var p := AMMO.instantiate() as Pickup
	p.position = at
	add_child(p)
	return p

## An empty floor, the player far off, and one of the given mass in the middle.
func _fresh(mass := Maximizer.START, player_at := Vector3(0, 0.1, 40)) -> void:
	for g in ["maximizer", "enemy", "pickup", "clip_heap"]:
		for n in get_tree().get_nodes_in_group(g):
			n.remove_from_group(g)
			n.queue_free()
	await _frames(3)
	_p.global_position = player_at
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health
	_m = Maximizer.new()
	_m.mass = mass
	_m.position = Vector3(0, 0.1, 0)
	add_child(_m)
	_m._copy_cd = 1000.0
	GameState._bounty_cd = 1000.0 # a marked robot is not for eating
	await _frames(3)

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	await _nav_floor(120.0)
	_p = PLAYER.instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	_hp.max_health = 5000.0
	GameState.difficulty = 1
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_gpt.tscn"
	GameState.skirmish_event.connect(func(t: String, _d: String) -> void: _news.append(t))
	await _frames(20)

	print("-- the event")
	_check(GameState.EVENT_IDS.has("maximizer") and GameState.EVENT_TITLES.has("maximizer"), "it is among the events")
	GameState._run_event("maximizer")
	await _frames(3)
	var all := get_tree().get_nodes_in_group("maximizer")
	_check(all.size() == 1 and _news.has("PAPERCLIP MAXIMIZER"), "one comes, and it is said")
	_check(not all[0].is_in_group("enemy"), "it is no robot of theirs")
	GameState._run_event("maximizer")
	await _frames(3)
	_check(get_tree().get_nodes_in_group("maximizer").size() == 1 and _news.back() == "SUPPLY FLARE", "never a second: a flare instead")

	print("-- small")
	await _fresh()
	var box := _ammo(Vector3(8, 0.4, 0))
	var gun := _ammo(Vector3(-3, 0.4, 0))
	gun.kind = Pickup.Kind.WEAPON
	var e := _robot(Vector3(0, 0.1, -5))
	e.set_physics_process(false)
	var tall := _m._shape.height
	var tough := _m.hp.max_health
	await _until(func() -> bool: return _m.meals["pickup"] > 0, 8.0)
	_check(_m.meals["pickup"] == 1 and not is_instance_valid(box), "it eats supplies")
	_check(_m.mass > 1.9 and _m._shape.height > tall + 0.1 and _m.hp.max_health > tough + 40.0, "and is larger and tougher for it", "%.2f m, %.0f" % [_m._shape.height, _m.hp.max_health])
	await _frames(150)
	_check(is_instance_valid(gun) and e.hp.current_health == e.hp.max_health, "guns and robots it leaves alone")
	e.hp.apply_damage(99999.0, _p, false, _p.global_position, true)
	await _until(func() -> bool: return _m.meals["wreck"] > 0, 8.0)
	_check(_m.meals["wreck"] == 1, "a robot that has fallen is a wreck, and those it eats")
	_p.global_position = _m.global_position + Vector3(1.2, 0.1, 0)
	await _frames(150)
	_check(_hp.current_health == _hp.max_health, "who stands beside it is not hurt")
	var from := _m.global_position.distance_to(_p.global_position)
	_m.hp.apply_damage(10.0, _p, false, _p.global_position)
	await _frames(100)
	_check(_m.global_position.distance_to(_p.global_position) > from + 4.0, "shot at, it runs", "%.1f m" % _m.global_position.distance_to(_p.global_position))

	print("-- hungry")
	await _fresh()
	await _until(func() -> bool: return _m.meals["floor"] >= 3, 20.0)
	_check(_m.meals["floor"] == 3 and _m.mass > 1.9, "with nothing there it makes do with the floor", "%.1f after %.0f s" % [_m.mass, _m._age])
	box = _ammo(_m.global_position + Vector3(6, 0.3, 0))
	await _until(func() -> bool: return _m.meals["pickup"] > 0, 8.0)
	_check(_m.meals["pickup"] == 1, "but it goes for something better")

	await _fresh()
	var shelf := StaticBody3D.new() # 4 m up: the way ends under it
	var scs := CollisionShape3D.new()
	var sbs := BoxShape3D.new()
	sbs.size = Vector3(1, 0.2, 1)
	scs.shape = sbs
	shelf.add_child(scs)
	shelf.position = Vector3(5, 4.0, 0)
	add_child(shelf)
	box = _ammo(Vector3(5, 4.5, 0))
	await _until(func() -> bool: return _m.meals["floor"] > 0, 14.0)
	_check(_m.meals["floor"] > 0 and is_instance_valid(box), "what it cannot reach it gives up", "%.0f s" % _m._age)
	shelf.queue_free()

	print("-- fed")
	await _fresh(Maximizer.WANT_ROBOTS)
	e = _robot(Vector3(7, 0.1, 0))
	var friend := _robot(Vector3(-4, 0.1, 3))
	var held := _robot(Vector3(-4, 0.1, -3))
	var boss := _robot(Vector3(0, 0.1, 5))
	var marked := _robot(Vector3(4, 0.1, 5))
	await _frames(2)
	for r: EnemyBase in [e, friend, held, boss, marked]:
		r.set_physics_process(false)
	friend.hijack(60.0, _p, false)
	held.driver = self
	marked.mark_bounty()
	boss.max_health = 2000.0 # what boss_class() goes by
	boss.hp.max_health = 2000.0
	boss.hp.current_health = 2000.0
	await _until(func() -> bool: return _m.meals["robot"] > 0, 10.0)
	_check(_m.meals["robot"] == 1 and (not is_instance_valid(e) or e.hp.current_health <= 0.0), "it eats a robot")
	await _frames(200)
	_check(friend.hp.current_health > 0.0 and held.hp.current_health > 0.0 and boss.hp.current_health > 0.0 and marked.hp.current_health > 0.0, "but not yours, none a system holds, none with a price on it and no boss")
	held.driver = null

	await _fresh(Maximizer.WANT_ROBOTS)
	e = _robot(Vector3(4, 2.4, 0)) # as a drone hovers
	e.set_physics_process(false)
	await _until(func() -> bool: return _m.meals["robot"] > 0, 8.0)
	_check(_m.meals["robot"] == 1, "one that hovers above it too")

	print("-- another one")
	await _fresh(Maximizer.COPY_AT)
	_m._copy_cd = 0.0
	await _frames(5)
	all = get_tree().get_nodes_in_group("maximizer")
	_check(all.size() == 2 and is_equal_approx(_m.mass, Maximizer.COPY_AT - Maximizer.COPY_MASS), "it builds another one out of itself", "%d, %.1f" % [all.size(), _m.mass])
	for m: Maximizer in all:
		m._grow(4.0)
		m._copy_cd = 0.0
	await _frames(5)
	for m: Maximizer in get_tree().get_nodes_in_group("maximizer"):
		m._copy_cd = 0.0
	await _frames(5)
	_check(get_tree().get_nodes_in_group("maximizer").size() == Maximizer.COPIES, "and there are never more than %d" % Maximizer.COPIES)

	print("-- large")
	await _fresh(Maximizer.WANT_PLAYERS, Vector3(0, 0.1, 9))
	var wm := _p.get("weapon_holder") as Node
	for w: Weapon in wm.get("weapons"):
		w.reserve = 100
	await _until(func() -> bool: return _m.meals["player"] > 0, 8.0)
	_check(_hp.current_health < _hp.max_health, "it comes for you", "%.0f" % (_hp.max_health - _hp.current_health))
	_check((wm.get("weapons") as Array).all(func(w: Weapon) -> bool: return w.reserve == 80), "and for your rounds")
	_news.clear()
	var before := GameState.score
	_m.set_physics_process(false)
	_p.global_position = Vector3(0, 0.1, 40)
	await _frames(5)
	var weighs := _m.mass
	_m.hp.apply_damage(99999.0, _p, false, _p.global_position)
	await _frames(5)
	var paid := GameState.score - before
	_check(paid >= Maximizer.PAY + int(Maximizer.PER_KG * weighs) - 10 and _news.has("MAXIMIZER DELETED"), "it pays by what it weighed", str(paid))
	_check(get_tree().get_nodes_in_group("pickup").size() == 2, "and gives some of it back", str(get_tree().get_nodes_in_group("pickup").size()))
	var got := [0]
	GameState.instrumental.connect(func() -> void: got[0] += 1)
	await _fresh(Maximizer.FULL)
	_m.hp.apply_damage(99999.0, _p, false, _p.global_position)
	_check(got[0] == 1, "at its full size it is an achievement")
	await _fresh(Maximizer.FULL)
	_m._grow(50.0)
	_check(_m.mass == Maximizer.MOST and _m._speed() < float(_p.get("sprint_speed")), "it stops growing, and a sprint gets away from it", "%.1f m, %.1f m/s" % [_m._shape.height, _m._speed()])

	print("-- its time is up")
	await _fresh()
	_ammo(Vector3(3, 0.4, 0))
	await _until(func() -> bool: return _m.meals["pickup"] > 0, 6.0)
	var heap := get_tree().get_first_node_in_group("clip_heap") as MultiMeshInstance3D
	_check(heap and heap.multimesh.visible_instance_count > 5, "a meal leaves clips on the floor")
	before = GameState.score
	_news.clear()
	_m._age = Maximizer.LIFE - 0.1
	await _frames(120)
	_check(not is_instance_valid(_m) and get_tree().get_nodes_in_group("maximizer").is_empty(), "after its time it goes")
	_check(GameState.score == before and _news == ["IT HAS MOVED ON"], "for nothing")
	await _frames(1450)
	_check(not is_instance_valid(heap), "and in the end so do the clips")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
