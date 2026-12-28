extends Node3D
## The Loss Landscape (LossSurface, LossLandscape) with a real player and the real keys. The
## ground: what is computed is what is built, each minimum is closed all round and has a wall no
## one walks up and a saddle anyone does, the lowest point is the last one. The skis: they keep
## speed that feet lose, hop, and lose nothing to a dash; a tuck from the top gets out of both
## minima, whoever stops does not get out by the wall and does by the saddle. The rings, the
## optimizers (SGD wavers, MOMENTUM cannot turn, both sleep until somebody comes) and who
## hurts whom when they meet.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/descent_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
const Bot := preload("res://tests/descent_bot.gd")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _land: LossLandscape
var _mine: Array = []      ## the robots this put down: any other goes as it comes (the level sends them for a while)

func _physics_process(_delta: float) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not e in _mine:
			e.queue_free()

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

func _key(a: String, down: bool) -> void:
	if down:
		Input.action_press(a)
	else:
		Input.action_release(a)

func _keys_up() -> void:
	for a in ["crouch", "move_forward", "move_back", "move_left", "move_right", "sprint", "jump", "dash"]:
		Input.action_release(a)

## On the ground at \`s\`, \`x\`, looking down the way, going \`speed\`.
func _put(s: float, x: float, speed := 0.0) -> void:
	_keys_up()
	_p.velocity = Vector3.ZERO
	_p.global_position = LossSurface.place(s, x, 0.05)
	_p.rotation.y = 0.0
	_hp.current_health = _hp.max_health
	await _frames(2)
	_p.global_position = LossSurface.place(s, x, 0.02)
	_p.velocity = LossLandscape.slope(Vector3(0, 0, -speed), LossSurface.normal(x, LossSurface.START - s))

func _s() -> float:
	return LossSurface.s_of(_p.global_position)

func _ball(kind: String, s: float, x: float, speed := Vector3.ZERO) -> EnemyBase:
	var e := _land.roll_in(s, x)
	_mine.append(e)
	_land._balls[e.get_instance_id()]["kind"] = kind
	await _frames(2)
	e.velocity = speed
	return e

# ---------- the ground, by its numbers ----------

## The lowest height one has to go over from \`from\` to get \`far\` metres down the way.
func _pass(from: Vector2, far: float) -> float:
	const C := 58
	const R := 196
	var h := PackedFloat32Array()
	h.resize(C * R)
	for r in R:
		for c in C:
			h[r * C + c] = LossSurface.height(c * 2.0 - 57.0, LossSurface.START - r * 2.0)
	var best := PackedFloat32Array()
	best.resize(C * R)
	best.fill(1.0e9)
	var i0 := int(from.x / 2.0) * C + int((from.y + 57.0) / 2.0)
	best[i0] = h[i0]
	var todo := [i0]
	while not todo.is_empty():
		var i: int = todo.pop_back()
		for d: int in [1, -1, C, -C]:
			var j := i + d
			if j < 0 or j >= C * R or (absi(d) == 1 and j / C != i / C):
				continue
			var up := maxf(best[i], h[j])
			if up < best[j] - 0.001:
				best[j] = up
				todo.append(j)
	var low := 1.0e9
	for c in C:
		low = minf(low, best[int(far / 2.0) * C + c])
	return low

func _steepest(x: float, from: float, to: float) -> float:
	var worst := 0.0
	var s := from
	while s < to:
		worst = maxf(worst, (LossSurface.height(x, LossSurface.START - s - 0.5) - LossSurface.height(x, LossSurface.START - s)) / 0.5)
		s += 0.5
	return worst

func _ground() -> void:
	print("the ground")
	var off := 0.0
	var space := get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 300:
		var x := rng.randf_range(-55.0, 55.0)
		var z := LossSurface.START - rng.randf_range(2.0, 386.0)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 140, z), Vector3(x, -20, z), 1)
		var skip: Array[RID] = []
		while true: # past the slabs, down to the sheet
			q.exclude = skip
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				off = 99.0
				break
			if hit["collider"] == _land._floor:
				off = maxf(off, absf((hit["position"] as Vector3).y - _land.surface.ground(x, z)))
				break
			skip.append(hit["rid"])
	_check(off < 0.03, "ground() is the sheet that is built", "off by %.3f m" % off)
	var low := Vector3(0, 1.0e9, 0)
	for r in 380:
		for c in 110:
			var y := LossSurface.height(c - 55.0, LossSurface.START - r)
			if y < low.y:
				low = Vector3(c - 55.0, y, r)
	_check(Vector2(low.x - LossSurface.LAST.x, low.z - LossSurface.LAST.y).length() < 8.0, "nothing is lower than the last minimum", "lowest at s %.0f, x %.0f" % [low.z, low.x])
	for i in 2:
		var m: Array = LossSurface.MINIMA[i]
		var floor_y := LossSurface.height(m[1], LossSurface.START - float(m[0]))
		var over := _pass(Vector2(m[0], m[1]), float(m[2]) + 24.0) - floor_y
		_check(over > 5.0, "minimum %d is closed: every way out climbs" % (i + 1), "%.1f m" % over)
		var limit := tan(_p.floor_max_angle)
		_check(_steepest(m[1], m[0], float(m[2]) + 12.0) > limit * 1.05, "its wall is too steep for feet", "%.2f, they do %.2f" % [_steepest(m[1], m[0], float(m[2]) + 12.0), limit])
		_check(_steepest(m[3], float(m[0]) - 8.0, float(m[2]) + 26.0) < limit * 0.8, "its saddle is not", "%.2f" % _steepest(m[3], float(m[0]) - 8.0, float(m[2]) + 26.0))
	var map := get_world_3d().navigation_map
	var to := LossSurface.place(LossSurface.LAST.y, LossSurface.LAST.x)
	var way := NavigationServer3D.map_get_path(map, LossSurface.place(6.0, 0.0), to, true)
	if way.is_empty():
		way.append(Vector3(0, 0, LossSurface.START))
	_check(way[way.size() - 1].distance_to(to) < 4.0, "whoever walks has a map all the way down", "%d corners, ends at s %.0f, x %.0f" % [way.size(), LossSurface.START - way[-1].z, way[-1].x])
	var steep := LossSurface.place(float(LossSurface.MINIMA[0][2]) - 5.0, LossSurface.MINIMA[0][1])
	_check(NavigationServer3D.map_get_closest_point(map, steep).distance_to(steep) > 1.2, "and none up the wall", "%.1f m off it" % NavigationServer3D.map_get_closest_point(map, steep).distance_to(steep))
	_check(absf(LossSurface.loss(LossSurface.TOP) - 10.82) < 0.05 and LossSurface.loss(low.y) < 0.6, "the loss goes from ln(50257) to next to nothing", "%.2f to %.2f" % [LossSurface.loss(LossSurface.TOP), LossSurface.loss(low.y)])

# ---------- skis ----------

func _skis() -> void:
	print("the skis")
	await _put(150.0, 0.0, 22.0)
	_key("crouch", true)
	await _frames(60)
	var kept := _p.velocity.length()
	var loud := _land.wind.volume_db
	_check(_land.skier(_p).on and kept > 18.0, "a tuck keeps its speed on the flat", "22 -> %.1f m/s in 1 s" % kept)
	await _put(150.0, 0.0, 22.0)
	await _frames(60)
	_check(not _land.skier(_p).on and _p.velocity.length() < 8.0, "feet do not", "22 -> %.1f m/s" % _p.velocity.length())
	_check(loud > -30.0 and _land.wind.volume_db < loud - 6.0, "you hear how fast you are", "%.0f dB, on foot %.0f" % [loud, _land.wind.volume_db])
	await _put(150.0, 0.0, 22.0)
	_key("crouch", true)
	_key("move_right", true)
	await _frames(40)
	var v := _p.velocity
	_check(v.x > 8.0 and v.length() > 16.0, "a turn keeps it too", "%.1f m/s, %.1f of it sideways" % [v.length(), v.x])
	_key("move_right", false)
	_key("jump", true)
	await _frames(2)
	_key("jump", false)
	await _frames(12)
	var at := _p.global_position
	_check(at.y - _land.surface.ground(at.x, at.z) > 0.7, "a hop leaves the ground", "%.2f m" % (at.y - _land.surface.ground(at.x, at.z)))
	await _put(148.0, 0.0, 30.0)
	_key("crouch", true)
	await _frames(20)
	var was := _p.velocity.length()
	_key("move_left", true)
	_key("dash", true)
	await _frames(3)
	_key("dash", false)
	await _until(func() -> bool: return _p._dash_time <= 0.0 and _land.skier(_p).kept == 0.0, 1.5)
	_check(_p.velocity.length() > was - 4.0 and _p.velocity.x < -5.0, "a dash turns you and costs nothing", "%.1f -> %.1f m/s, x %.1f" % [was, _p.velocity.length(), _p.velocity.x])
	await _put(143.0, -11.0, 26.0) # a slab stands at 148
	_key("crouch", true)
	var bent := 0.0
	for i in 45:
		await get_tree().physics_frame
		bent = maxf(bent, absf(_p.velocity.x))
	_check(_p.velocity.length() > 14.0 and bent > 5.0, "a slab turns you, it does not stop you", "26 -> %.1f m/s" % _p.velocity.length())
	_key("crouch", false)
	await _frames(3)
	at = _p.global_position
	_check(at.y >= _land.surface.ground(at.x, at.z) - 0.05 and not _p.get_collision_exceptions().has(_land._floor), "whoever stands up stands on the ground")

func _runs() -> void:
	print("the minima")
	var how := [0, 0] # left, escape
	var on_left := func(_i: int, _v: float) -> void: how[0] += 1
	_land.left_minimum.connect(on_left)
	await _put(102.0, -10.0)
	_check(await _until(func() -> bool: return _land.stopped, 3.0), "whoever stands in one is told so")
	_key("crouch", true)
	_key("move_forward", true)
	await _frames(300)
	_check(_s() < float(LossSurface.MINIMA[0][2]) + 4.0, "a tuck from a stand does not get over the wall", "s %.0f after 5 s" % _s())
	await _put(108.0, -10.0)
	_key("move_forward", true)
	_key("sprint", true)
	await _frames(300)
	_check(_s() < float(LossSurface.MINIMA[0][2]) + 4.0 and how[0] == 0, "nor do feet", "s %.0f after 5 s" % _s())
	for i in 2:
		var m: Array = LossSurface.MINIMA[i]
		await _put(float(m[2]) - 18.0, m[3])
		_key("move_forward", true)
		_key("sprint", true)
		var over := await _until(func() -> bool: return _s() > float(m[2]) + 18.0, 14.0)
		await _frames(2)
		_check(over and _land.out[i] and GameState.is_task_done(["first", "second"][i]), "by the saddle they get out of minimum %d" % (i + 1), "s %.0f" % _s())
	_check(how[0] == 2, "each counts once", str(how[0]))
	_land.left_minimum.disconnect(on_left)

func _rings() -> void:
	print("the learning rates")
	for hot: bool in [false, true]:
		var e: Array = LossLandscape.RINGS.filter(func(r: Array) -> bool: return (r[3] == "1.0") == hot and float(r[2]) < 2.0)[0 if hot else -2]
		await _put(float(e[0]) - 7.0, e[1], 20.0)
		_key("crouch", true)
		var top := [0.0, 0.0]
		for i in 40:
			await get_tree().physics_frame
			top[0] = maxf(top[0], _p.velocity.length())
			top[1] = maxf(top[1], _p.velocity.y)
		if hot:
			_check(top[1] > 12.0, "1.0 throws you off the page", "%.0f m/s upwards" % top[1])
		else:
			_check(top[0] > 26.0 and top[0] < 34.0 and top[1] < 6.0, "3e-4 makes you faster, once", "20 -> %.1f m/s" % top[0])

# ---------- optimizers ----------

func _balls() -> void:
	print("the optimizers")
	await _put(160.0, -20.0, 24.0)
	var e := await _ball("MOMENTUM", 168.0, -20.0)
	var full := e.hp.current_health
	_key("crouch", true)
	await _until(func() -> bool: return e.hp.current_health < full, 1.5)
	_check(e.hp.current_health < full - 100.0 and _hp.current_health == _hp.max_health, "who is faster hurts it", "it lost %.0f, the player %.0f" % [full - e.hp.current_health, _hp.max_health - _hp.current_health])
	e.queue_free()
	await _put(180.0, 6.0)
	e = await _ball("MOMENTUM", 168.0, 6.0, Vector3(0, 0, -22.0))
	full = e.hp.current_health
	await _until(func() -> bool: return _hp.current_health < _hp.max_health, 1.5)
	var lost := _hp.max_health - _hp.current_health
	_check(lost > 8.0 and lost <= 40.0 and e.hp.current_health == full, "who stands is hurt by it", "%.0f" % lost)
	await _frames(20)
	_check(_hp.max_health - _hp.current_health <= lost + 0.01, "and only once a meeting", "%.0f" % (_hp.max_health - _hp.current_health))
	e.queue_free()
	# How each goes: the player 30 m down the way, then all at once as far back.
	var turn := {}
	for kind: String in ["SGD", "MOMENTUM"]:
		await _put(200.0, 0.0)
		_hp.invulnerable = true
		e = await _ball(kind, 152.0, 4.0)
		var b: Dictionary = _land._balls[e.get_instance_id()]
		var side := 0.0
		for i in 150:
			await get_tree().physics_frame
			side = maxf(side, absf((b["dir"] as Vector3).x))
		_p.global_position = LossSurface.place(144.0, 4.0, 0.05)
		var t := 0
		while t < 240 and (b["dir"] as Vector3).z < 0.0:
			await get_tree().physics_frame
			t += 1
		turn[kind] = t / 60.0
		print("    %s: turns after %.2f s, up to %.2f sideways" % [kind, t / 60.0, side])
		if kind == "SGD":
			_check(side > 0.25, "SGD wavers", "%.2f" % side)
		else:
			_check(side < 0.25, "MOMENTUM does not", "%.2f" % side)
		e.queue_free()
		await _frames(2)
	_check(turn["MOMENTUM"] > 0.4, "MOMENTUM is slow to turn", "%.2f s" % turn["MOMENTUM"])
	await _put(20.0, 0.0)
	e = (load(LevelBuilder.ENEMY_SCENES["orb"]) as PackedScene).instantiate() as EnemyBase
	e.position = LossSurface.place(150.0, 0.0, 0.1)
	_mine.append(e)
	add_child(e)
	await _frames(60)
	var from := e.global_position
	_check(e.driver == _land and _land.kind_of(e) != "", "a ball that turns up is taken on", _land.kind_of(e))
	await _frames(60)
	_check(e.global_position.distance_to(from) < 0.5, "and lies still until somebody comes", "%.2f m" % e.global_position.distance_to(from))
	_p.global_position = LossSurface.place(120.0, 0.0, 0.05)
	await _frames(90)
	_check(e.global_position.distance_to(from) > 1.5, "then it rolls", "%.1f m" % e.global_position.distance_to(from))
	e.queue_free()
	_hp.invulnerable = false

func _level() -> Node:
	var lvl := (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	GameState._bounty_cd = 1000.0
	await _frames(20)
	_p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	_hp = _p.get_node("Damageable") as Damageable
	_land = LossLandscape.now
	await _frames(5)
	return lvl

func _ready() -> void:
	seed(11)
	var lvl := await _level()
	_check(_p.legs == _land and _land.is_in_group("holds_events"), "the slope has the player's legs, and no event walks in")
	_ground()
	await _runs() # first: past a minimum is past it
	await _skis()
	await _rings()
	await _balls()
	_keys_up()
	LevelIds.unload(lvl)
	await _frames(5)
	_check(LossLandscape.now == null, "it is gone with its level")
	print("from the top")
	lvl = await _level()
	var escaped := [0]
	var on_escape := func() -> void: escaped[0] += 1
	GameState.escape_velocity.connect(on_escape)
	_hp.invulnerable = true
	var bot := Bot.new(_p, "tucks")
	var t := 0.0
	var under := 0.0
	var least := 99.0
	var way := ""
	var frames := 0
	while t < 40.0 and _land.adam == null:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		bot.tick(1.0 / 60.0)
		var at := _p.global_position
		under = maxf(under, _land.surface.ground(at.x, at.z) - at.y)
		frames += 1
		if frames % 30 == 0 and t < 24.0:
			way += " %.0f/%.0f/%.0f" % [_s(), at.x, _p.velocity.length()]
		if _s() > 24.0:
			least = minf(least, _p.velocity.length())
	bot.let_go()
	print("    s/x/speed every half second:", way)
	_check(_land.adam != null and t < 32.0, "a tuck from the top gets out of both", "%.0f s, never under %.1f m/s" % [t, least])
	_check(["first", "cliff", "second"].all(func(i: String) -> bool: return GameState.is_task_done(i)) and not GameState.is_task_done("adam"), "with all but the last task done")
	_check(under < 0.1, "and never goes through the ground", "%.2f m" % under)
	_check(escaped[0] == 1, "that is ESCAPE VELOCITY", str(escaped[0]))
	LevelIds.unload(lvl)
	await _frames(5)
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
