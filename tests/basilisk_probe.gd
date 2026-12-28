extends Node3D
## ROKO'S BASILISK (Basilisk, GameState._event_basilisk) with a real player on a bare floor. As an
## idea: one comes and never a second, it slides towards the middle of the view and a turn gets
## away from it, looking at it makes it more real, looking elsewhere, a wall between or a visit
## over does not, a shot at it does, and nothing can hit it. Real: it has a body that a gun hits,
## it strikes where the player stood when the line lit, a step aside is a miss, a wall stops it, it
## hurts by how real it is; looked at it stays real, not looked at it is forgotten. What each end
## pays, and that nothing of it is left.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/basilisk_probe.tscn -- [only=idea,real,ends]

const PLAYER := preload("res://scenes/player/player.tscn")
const ANDROID := preload("res://scenes/enemies/android.tscn")

var _fails: Array[String] = []
var _only: PackedStringArray = []
var _p: CharacterBody3D
var _hp: Damageable
var _b: Basilisk
var _news: Array[String] = []
var _how := ""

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

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = at
	add_child(body)
	return body

func _cam() -> Camera3D:
	return _p.get("camera")

## Turns the player so that `at` lies `off` degrees to the side of the crosshair.
func _aim(at: Vector3, off := 0.0) -> void:
	var d := at - _cam().global_position
	_p.rotation.y = atan2(-d.x, -d.z) + deg_to_rad(off)
	(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _stare(off: float, s: float) -> void:
	for i in int(s * 60.0):
		_aim(_b.global_position, off)
		await get_tree().physics_frame

func _fresh(at := Vector3(0, 0.1, 0)) -> void:
	for n in get_tree().get_nodes_in_group("basilisk"):
		n.remove_from_group("basilisk")
		n.queue_free()
	await _frames(2)
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_p.rotation.y = 0.0
	(_p.get("head") as Node3D).rotation.x = 0.0
	_hp.current_health = _hp.max_health
	_how = ""
	_b = Basilisk.new()
	add_child(_b)
	_b.rng.seed = 7
	_b.ended.connect(func(h: String) -> void: _how = h)
	await _frames(2)

func _awake(at := Vector3(0, 0.1, 0)) -> void:
	await _fresh(at)
	await _until(func() -> bool: return _b.here, 3.0)
	_b._t = 60.0
	_b.real = 0.95
	await _until(func() -> bool:
		_aim(_b.global_position)
		return _b.state == Basilisk.Is.REAL, 3.0)

## Until it makes `m`, as real as can be all the while.
func _keep(m: Basilisk.Move, s: float, before := INF) -> bool:
	return await _until(func() -> bool:
		if not is_instance_valid(_b) or _b.state != Basilisk.Is.REAL:
			return true
		_b.real = 1.0
		_aim(_b.global_position)
		return _b.move == m and _b._move_t < before, s)

func _wants(part: String) -> bool:
	return _only.is_empty() or _only.has(part)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_p = PLAYER.instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	_hp.max_health = 5000.0
	GameState.difficulty = 1
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	GameState.skirmish_event.connect(func(t: String, _d: String) -> void: _news.append(t))
	await _frames(30)
	if _wants("idea"):
		await _idea()
	if _wants("real"):
		await _real()
	if _wants("ends"):
		await _ends()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _idea() -> void:
	print("-- the event")
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	_check(GameState.EVENT_IDS.has("basilisk") and GameState.EVENT_TITLES.has("basilisk"), "it is among the events")
	GameState._run_event("basilisk")
	await _frames(3)
	_check(get_tree().get_nodes_in_group("basilisk").size() == 1 and _news.has("ROKO'S BASILISK"), "one comes, and it is said")
	GameState._run_event("basilisk")
	await _frames(3)
	_check(get_tree().get_nodes_in_group("basilisk").size() == 1, "never a second")
	for n in get_tree().get_nodes_in_group("pickup"):
		n.queue_free()

	print("-- an idea")
	await _fresh()
	await _until(func() -> bool: return _b.here, 3.0)
	var f := -_cam().global_basis.z
	var first := rad_to_deg(f.angle_to(_b.global_position - _cam().global_position))
	_check(first > 80.0, "it starts out of sight", "%.0f degrees off" % first)
	await _frames(90)
	var then := rad_to_deg(f.angle_to(_b.global_position - _cam().global_position))
	_check(then < first - 40.0, "and slides towards the middle of the view", "%.0f after 1.5 s" % then)
	_check(_b.real == 0.0, "in the corner of an eye it is nothing")
	await _until(func() -> bool: return _b.gazed > 0.0, 4.0)
	_check(_b.gazed > 0.0, "it gets there by itself if nobody turns away")
	var was := _b.real
	await _frames(30)
	_check(_b.real > was + 0.05, "looked at it gets more real", "%.2f in 0.5 s" % (_b.real - was))
	was = _b.real
	_p.rotation.y += PI * 0.7
	await _frames(40)
	_check(_b.gazed == 0.0 and _b.real <= was, "a turn gets away from it")
	_b._t = 0.05
	await _frames(20)
	_check(not _b.here and _b.gaze(_p) == 0.0, "a visit ends")
	_aim(_b.global_position)
	await _frames(20)
	_check(_b.real <= was, "where it was there is nothing to look at")

	await _fresh()
	await _until(func() -> bool: return _b.here, 3.0)
	_b._t = 60.0
	await _stare(25.0, 0.3)
	was = _b.real
	await _stare(25.0, 0.3)
	_check(_b.gazed == 0.0 and _b.real <= was, "25 degrees beside the crosshair is not looking")
	await _stare(0.0, 0.5)
	was = _b.real
	var wall := _box(_p.global_position + (_b.global_position - _p.global_position) * 0.4 + Vector3.UP, Vector3(7, 9, 7) * 0.3)
	_check(_b.gaze(_p) == 0.0, "with a wall between nobody looks at it")
	await _frames(2)
	await _stare(0.0, 0.6)
	_check(_b._far < 5.0, "it stays on this side of a wall where there is room", "%.1f m off" % _b._far)
	wall.queue_free()
	await _frames(3)

	print("-- a shot at it")
	await _fresh()
	await _until(func() -> bool: return _b.here, 3.0)
	_b._t = 60.0
	await _stare(0.0, 0.8)
	var from := _cam().global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + (_b.global_position - from) * 1.2, 0b101)
	q.exclude = [_p.get_rid()]
	_check(HitShell.ray(get_world_3d().direct_space_state, q).is_empty(), "goes through")
	was = _b.real
	_b._on_fired(null, _p)
	_check(is_equal_approx(_b.real, was + Basilisk.SHOT), "but it is a thought as well")
	_b._on_fired(null, _p)
	_check(is_equal_approx(_b.real, was + Basilisk.SHOT), "a burst is one")
	await _stare(60.0, 0.5)
	was = _b.real
	_b._on_fired(null, _p)
	_check(_b.real == was, "a shot at something else is none")

	print("-- robots")
	var e := ANDROID.instantiate() as EnemyBase
	e.position = Vector3(2, 0.1, -12)
	add_child(e)
	e.set_physics_process(false)
	await _fresh()
	await _until(func() -> bool: return _b.here, 3.0)
	_check(e.get_node_or_null("BasiliskLine") != null, "one of them would rather not have been asked")
	e.remove_from_group("enemy")
	e.queue_free()

func _real() -> void:
	print("-- real")
	await _awake()
	_check(_b.state == Basilisk.Is.REAL and _news.has("IT EXISTS"), "at 1.0 it exists, and it is said")
	await _stare(0.0, 0.8)
	var from := _cam().global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + (_b.global_position - from) * 1.2, 0b101)
	q.exclude = [_p.get_rid()]
	var hit := HitShell.ray(get_world_3d().direct_space_state, q)
	_check(not hit.is_empty() and hit["collider"] == _b, "a shot hits it now")
	q = PhysicsRayQueryParameters3D.create(_b._spots[5] + Vector3.UP * 3.0, _b._spots[5] + Vector3.DOWN * 2.0, 4)
	hit = get_world_3d().direct_space_state.intersect_ray(q)
	_check(not hit.is_empty() and hit["collider"] == _b, "in the body as well")
	var before := _b.hp.current_health
	_b.hp.apply_damage(50.0, _p)
	var full := before - _b.hp.current_health
	_b.real = 0.5
	await _frames(1)
	before = _b.hp.current_health
	_b.hp.apply_damage(50.0, _p)
	var half := before - _b.hp.current_health
	_check(half < full * 0.8 and half > 10.0, "less of it, less of a shot", "%.0f at 1.0, %.0f at 0.5" % [full, half])
	_check(not _b.is_in_group("enemy"), "it is no robot of theirs")

	print("-- its strike")
	await _awake()
	var bites := [0]
	_b.bit.connect(func(_w: Node3D) -> void: bites[0] += 1)
	var t := 0.0
	while bites[0] == 0 and t < 14.0:
		_aim(_b.global_position)
		await get_tree().physics_frame
		t += 1.0 / 60.0
	var hurt := _hp.max_health - _hp.current_health
	_check(bites[0] == 1 and absf(hurt - Basilisk.BITE[1]) < 3.0, "who stands still is bitten", "after %.1f s, %.0f" % [t, hurt])
	await _keep(Basilisk.Move.CIRCLE, 4.0)
	bites[0] = 0
	var strikes := 0
	for k in 4:
		_hp.current_health = _hp.max_health
		_p.global_position = Vector3(0, 0.1, 0)
		await _keep(Basilisk.Move.REAR, 10.0, Basilisk.LOCK)
		var side := (_b._aim - _b.global_position).cross(Vector3.UP).normalized()
		_p.global_position += side * 1.7 # what a step of a quarter of a second makes
		if await _keep(Basilisk.Move.REST, 3.0) and _b.state == Basilisk.Is.REAL:
			strikes += 1
	_check(strikes == 4 and bites[0] == 0, "a step aside when the line lights is a miss", "%d of 4 hit" % bites[0])
	await _keep(Basilisk.Move.REST, 10.0)
	_b.real = 1.0
	await _frames(1)
	before = _b.hp.current_health
	_b.hp.apply_damage(50.0, _p)
	_check(before - _b.hp.current_health > full * 1.3, "after it its mouth is open: more of a shot", "%.0f" % (before - _b.hp.current_health))

	await _awake()
	_b.hp.current_health = _b.hp.max_health * 0.4
	var reared := 0
	var was := Basilisk.Move.CIRCLE
	for i in 900:
		_b.real = 1.0
		_aim(_b.global_position)
		await get_tree().physics_frame
		if _b.move == Basilisk.Move.REAR and was != Basilisk.Move.REAR:
			reared += 1
		was = _b.move
		if was == Basilisk.Move.REST:
			break
	_check(reared == 2, "under half its health it strikes twice", "%d times" % reared)

	await _awake()
	_b._bitten.clear()
	_b.global_position = Vector3(0, 1.5, -8)
	_b.velocity = Vector3.ZERO
	var wall := _box(Vector3(0, 1.5, -4), Vector3(6, 3, 0.5))
	await _frames(2)
	_hp.current_health = _hp.max_health
	_b._aim = Vector3(0, 1.1, 0)
	_b._begin(Basilisk.Move.STRIKE)
	await _keep(Basilisk.Move.REST, 3.0)
	_check(_hp.current_health == _hp.max_health and _b.global_position.z < -4.2, "a wall stops it", "at %.1f" % _b.global_position.z)
	wall.queue_free()

	print("-- thought of, or not")
	await _awake()
	_b._move_t = 1000.0
	_b.real = 0.6
	await _stare(0.0, 1.0)
	_check(_b.real > 0.65, "looked at it stays", "%.2f" % _b.real)
	_b.real = 0.6
	await _stare(90.0, 2.0)
	_check(_b.real < 0.55 and _b.real > 0.45, "not looked at it fades", "%.2f" % _b.real)
	_b.real = 0.6
	_b._bite(_p)
	_check(_b.real > 0.7, "a bite is hard to forget")
	_check(absf((_hp.max_health - _hp.current_health) - Basilisk.BITE[1] * 0.6) < 2.0, "and hurts by how real it was", "%.1f" % (_hp.max_health - _hp.current_health))

func _loot() -> int:
	var n := 0
	for p in get_tree().get_nodes_in_group("pickup"):
		if not p.is_queued_for_deletion() and (p as Node3D).global_position.distance_to(_p.global_position) < 14.0:
			n += 1
	return n

func _sweep() -> void:
	for p in get_tree().get_nodes_in_group("pickup"):
		p.remove_from_group("pickup")
		p.queue_free()

func _ends() -> void:
	print("-- never")
	var trades := [0]
	GameState.acausal.connect(func() -> void: trades[0] += 1)
	_sweep()
	await _fresh()
	var score := GameState.score
	_b._age = Basilisk.LIFE - 0.1
	await _until(func() -> bool: return _how != "", 2.0)
	await _frames(3)
	_check(_how == "never" and GameState.score - score == Basilisk.NEVER and trades[0] == 1, "nobody looked: it never was, and that pays", "+%d" % (GameState.score - score))
	_check(_loot() == 1 and _news.has("IT NEVER WAS"), "with something for whoever did not look")
	var id := _b.get_instance_id()
	await _until(func() -> bool: return not is_instance_id_valid(id), 5.0)
	_check(not is_instance_id_valid(id), "and nothing of it is left")
	await _fresh()
	_b.real = 0.7
	await _frames(2)
	_b._age = Basilisk.LIFE - 0.1
	await _until(func() -> bool: return _how != "", 2.0)
	_check(_how == "never" and trades[0] == 1, "more than half real is no trade")

	print("-- forgotten")
	_sweep()
	await _awake()
	score = GameState.score
	_b._move_t = 1000.0
	_b.real = 0.33
	for i in 240:
		if _how != "":
			break
		_aim(_b.global_position, 120.0)
		await get_tree().physics_frame
	_check(_how == "forgotten" and GameState.score - score == Basilisk.FORGOTTEN, "under %.1f it is forgotten" % Basilisk.UNREAL, "+%d" % (GameState.score - score))

	print("-- killed")
	_sweep()
	await _awake()
	score = GameState.score
	_b.hp.apply_damage(9999.0, _p)
	await _frames(3)
	_check(_how == "killed" and GameState.score - score == Basilisk.KILLED and _loot() == 2, "shot, it pays most and leaves supplies", "+%d, %d" % [GameState.score - score, _loot()])
	_check(_b.collision_layer == 0 and not _b.is_in_group("basilisk"), "and is in nobody's way")

	print("-- left")
	await _awake()
	score = GameState.score
	_b._real_t = Basilisk.PATIENCE
	await _frames(3)
	_check(_how == "left" and GameState.score == score, "it does not stay for ever, and pays nobody for that")
