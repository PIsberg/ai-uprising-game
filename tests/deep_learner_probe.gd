extends Node3D
## DeepLearner: the machine under the sand that goes where it hears feet.
##   running carries far, walking a little, a crouched step and one on rock not at all
##   it comes under what it heard, the ground shakes first, and it bites who is still there;
##     who runs straight on, or stands on rock, is not
##   it eats robots, pays the player it followed there, and five are FEED FORWARD
##   in the open it can be shot, twice as well in the mouth, and a blast is meant once
##   what it was after goes quiet: it listens, and goes away; destroyed, it stays away
## Then the desert: it has room under most of the basin and none by a breaker, and the
## mast it is led into feels it.
##   godot --headless --path . --audio-driver Dummy res://tests/deep_learner_probe.tscn
##   ... --fixed-fps 60 res://tests/deep_learner_probe.tscn -- laps=6   # who is bitten how often

const LevelIds := preload("res://tests/level_ids.gd")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _w: DeepLearner

func _check(ok: bool, what: String, detail: String = "") -> void:
	print(("  ok   " if ok else "  FAIL ") + what + " " + detail)
	if not ok:
		_fails.append(what + " " + detail)

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(f: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not f.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

func _solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := (LevelBuilder.enemy_scene(kind) as PackedScene).instantiate() as EnemyBase
	add_child(e)
	e.global_position = at
	return e

func _clear() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _ticks(3)

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

## The player takes a step at `at` with `v` behind it.
func _step(at: Vector3, v: Vector3, db: float = -9.0) -> void:
	_p.global_position = at
	_p.velocity = v
	AudioBus.sounded.emit("footstep", at, db)

## It is roaming at `at`, with nothing on its mind.
func _put(at: Vector3) -> void:
	_w.global_position = at
	_w._roam = at + Vector3(1, 0, 0)
	_w._want = 0.0
	_w.by = null
	_w._show_body(false)
	_w._go(DeepLearner.Is.ROAM)

func _is(s: DeepLearner.Is) -> Callable:
	return func() -> bool: return _w.state == s

func _run() -> void:
	seed(9)
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	_solid(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_solid(Vector3(30, 1, 0), Vector3(12, 2, 12)) # a rock
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_p.global_position = Vector3(0, 0, 0)
	_p.set_physics_process(false) # held where the probe puts it
	_hp = _p.get("hp") as Damageable
	_hp.max_health = 1000.0
	_hp.current_health = 1000.0
	_w = DeepLearner.new()
	_w.extent = Vector2(120, 120)
	_w.first = 0.1
	add_child(_w)
	await _until(_is(DeepLearner.Is.ROAM), 3.0)

	print("[what it hears]")
	var run := Vector3(9, 0, 0)
	var walk := Vector3(5.5, 0, 0)
	for case: Array in [["running, 40 m off", 40.0, run, false, true], ["running, 50 m off", 50.0, run, false, false],
			["walking, 20 m off", 20.0, walk, false, false], ["walking, 10 m off", 10.0, walk, false, true],
			["crouched, 5 m off", 5.0, walk, true, false]]:
		_put(Vector3(-float(case[1]), 0, 0))
		_p.set("_is_crouching", case[3])
		_step(Vector3.ZERO, case[2])
		_check((_w.state == DeepLearner.Is.HUNT) == case[4], str(case[0]), "it hears" if case[4] else "it does not")
	_p.set("_is_crouching", false)
	_put(Vector3(20, 0, 0))
	_step(Vector3(30, 2.0, 0), run)
	_check(_w.state == DeepLearner.Is.ROAM, "running on rock it does not hear")
	_put(Vector3(-60, 0, 0))
	AudioBus.sounded.emit("explosion", Vector3(4, 0.5, 0), 0.0)
	_check(_w.state == DeepLearner.Is.HUNT and _w.goal.distance_to(Vector3(4, 0, 0)) < 0.1, "a blast it hears from 64 m")

	print("[where it can come up]")
	_check(_w.open_at(Vector3(0, 0, 20)) and not _w.open_at(Vector3(30, 0, 0)) and not _w.open_at(Vector3(23, 0, 0)), "in sand, not under rock, not beside it")
	_check(_w.way_up(Vector3(30, 0, 0)) == Vector3.INF, "who stands on a rock is out of its reach")
	_check(_w.way_up(Vector3(23, 0, 0)).x < 23.0, "beside one it takes the nearest sand")

	print("[it comes]")
	_put(Vector3(-20, 0, 0))
	_step(Vector3.ZERO, Vector3(8, 0, 0))
	_p.velocity = Vector3.ZERO # and stops there
	var t0 := GameState.game_time()
	_check(await _until(_is(DeepLearner.Is.TELL), 4.0), "it comes under the last step it heard", "(%.1f s for 20 m)" % (GameState.game_time() - t0))
	var warned := GameState.game_time()
	var zones := get_tree().get_nodes_in_group("strike_zone").size()
	_check(zones == 1 and _w.spot.distance_to(_p.global_position) < DeepLearner.REACH, "and marks the ground", "(%.1f m from the player)" % _w.spot.distance_to(_p.global_position))
	var had := _hp.current_health
	await _until(func() -> bool: return _hp.current_health < had, 3.0)
	_check(GameState.game_time() - warned > 1.0, "a second before it bites", "(%.2f s)" % (GameState.game_time() - warned))
	_check(is_equal_approx(had - _hp.current_health, DeepLearner.BITE), "who stayed is hurt", "(%.0f)" % (had - _hp.current_health))
	_check(_p.velocity.y > 5.0, "and thrown")
	var top := 0.0
	var open := 0.0
	while _w.state == DeepLearner.Is.BREACH:
		top = maxf(top, _w._parts[0].global_position.y if _w._parts[0].visible else 0.0)
		open += get_physics_process_delta_time()
		await get_tree().physics_frame
	_check(top > 5.0 and open > 2.0 and open < 5.0, "it goes over and down again", "(%.1f m high, %.1f s in the open)" % [top, open])
	_check(_w.spot.distance_to(_w.land) > 8.0, "somewhere else", "(%.0f m)" % _w.spot.distance_to(_w.land))
	# At a run: it aims where they are going, and who turns there is not.
	for turns: bool in [false, true]:
		had = _hp.current_health
		var at := Vector3(-30, 0, 30)
		_put(at + Vector3(-14, 0, 0))
		var beat := 0
		var on := run
		var came := _w.breaches
		while not (_w.breaches > came and _w._out) and beat < 900:
			if turns and _w.state == DeepLearner.Is.TELL and _w._left < DeepLearner.TELL - 0.35: # a third of a second to see it
				on = Vector3(0, 0, -9)
			at += on * get_physics_process_delta_time()
			beat += 1
			_p.global_position = at
			_p.velocity = on
			if beat % 20 == 0:
				_step(at, on)
			await get_tree().physics_frame
		await _ticks(2)
		var off := Vector2(at.x - _w.spot.x, at.z - _w.spot.z).length()
		if turns:
			_check(is_equal_approx(_hp.current_health, had), "who turns when the ground shakes is not there", "(%.1f m off)" % off)
		else:
			_check(_hp.current_health < had, "who runs straight on runs into it", "(%.1f m off)" % off)
		_p.global_position = Vector3(0, 0, -50)
		_p.velocity = Vector3.ZERO
		_check(get_tree().get_nodes_in_group("strike_zone").any(func(z: Node3D) -> bool: return z.global_position.distance_to(_w.land) < 0.5), "where it goes down is marked")
		await _until(func() -> bool: return _w.state != DeepLearner.Is.BREACH, 6.0)

	print("[it listens]")
	_put(Vector3(-20, 0, 0))
	_step(Vector3(0, 0, 0), run)
	_p.set("_is_crouching", true)
	_p.velocity = Vector3.ZERO
	_w._want = 5.0 # a faint one: it has faded when it gets there
	_check(await _until(_is(DeepLearner.Is.LISTEN), 5.0), "gone quiet, it circles and listens")
	_check(await _until(_is(DeepLearner.Is.ROAM), 6.0), "and goes away")
	_p.set("_is_crouching", false)
	_put(Vector3(-20, 0, 0))
	_step(Vector3(0, 0, 0), run)
	_w._want = 5.0
	await _until(_is(DeepLearner.Is.LISTEN), 5.0)
	_step(Vector3(2, 0, 2), walk)
	_check(_w.state == DeepLearner.Is.TELL, "one step while it does is enough")
	_p.global_position = Vector3(0, 0, 50)

	print("[what it eats]")
	await _until(_is(DeepLearner.Is.REST), 8.0)
	var words := []
	GameState.environmental_kill.connect(func(kind: String, _a: Vector3) -> void: words.append(kind))
	var ate := [0]
	_w.swallowed.connect(func(_e: Node) -> void: ate[0] += 1)
	var full := [0]
	GameState.feed_forward.connect(func() -> void: full[0] += 1)
	var score := GameState.score
	for k in 6:
		_robot("android", Vector3(-2.0 + (k % 3) * 2.0, 0.1, -20.0 + (k / 3) * 1.6))
	await _ticks(3)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.set_physics_process(false)
	_put(Vector3(0, 0, -34))
	_step(Vector3(0, 0, -20), run) # the player runs through them ...
	_p.velocity = Vector3.ZERO
	await _until(_is(DeepLearner.Is.TELL), 4.0)
	_p.global_position = Vector3(0, 0, 50)
	await _until(func() -> bool: return _w.state == DeepLearner.Is.BREACH and _w._out, 3.0)
	await _ticks(3)
	_check(ate[0] >= 5, "it takes robots like that", "(%d of 6)" % ate[0])
	_check(words.count("swallow") == ate[0] and GameState.score > score, "and who led it there is paid", str(words))
	_check(full[0] == 1, "five are FEED FORWARD, once")
	await _clear()

	print("[in the open]")
	await _until(func() -> bool: return _w._run > DeepLearner.DEPTH + 7.0, 3.0)
	_w.set_physics_process(false) # hold it there
	await _ticks(2)
	var head: Vector3 = _w._parts[0].global_position
	var ahead: Vector3 = -_w._parts[0].global_basis.z
	var q := PhysicsRayQueryParameters3D.create(head + Vector3(14, 0, 0), head, 5)
	var hit := HitShell.ray(get_world_3d().direct_space_state, q)
	_check(not hit.is_empty() and hit["collider"] is DeepLearner.Hull, "a round finds it")
	_check(hit["collider"].call("weakpoint_multiplier", head + ahead * 1.6) == DeepLearner.MOUTH_MULT
		and hit["collider"].call("weakpoint_multiplier", _w._parts[4].global_position) == 1.0, "the mouth is worth double")
	var was := _w.hp.current_health
	_w.hp.apply_damage(100.0, _p)
	_check(is_equal_approx(was - _w.hp.current_health, 100.0), "and hurts it")
	was = _w.hp.current_health
	for i in 4: # one blast, four rings of it in reach
		GameState.apply_secondary_damage(_w.hp, 50.0, _p, _w._parts[5].global_position)
	_check(is_equal_approx(was - _w.hp.current_health, 50.0), "a blast is meant once", "(%.0f)" % (was - _w.hp.current_health))
	await _ticks(2)
	was = _w.hp.current_health
	GameState.apply_secondary_damage(_w.hp, 50.0, _p, head + ahead * 1.6)
	_check(is_equal_approx(was - _w.hp.current_health, 150.0), "and swallowed it is worth three", "(%.0f)" % (was - _w.hp.current_health))
	_w.set_physics_process(true)
	await _until(_is(DeepLearner.Is.REST), 8.0)
	was = _w.hp.current_health
	_w.hp.apply_damage(100.0, _p)
	_check(is_equal_approx(was, _w.hp.current_health), "under the sand nothing reaches it")
	_put(Vector3(-20, 0, 0))
	_step(Vector3.ZERO, run)
	await _until(func() -> bool: return _w.state == DeepLearner.Is.BREACH and _w._run > DeepLearner.DEPTH + 8.0, 6.0)
	var gone := [0]
	GameState.unlearned.connect(func() -> void: gone[0] += 1)
	_w.hp.apply_damage(1.0e5, _p)
	await _until(func() -> bool: return not _w.is_physics_processing(), 5.0)
	_check(gone[0] == 1 and _w.state == DeepLearner.Is.GONE and not _w._parts.any(func(m: MeshInstance3D) -> bool: return m.visible), "destroyed, it comes apart")
	_step(Vector3(5, 0, 0), run)
	_check(_w.state == DeepLearner.Is.GONE, "and hears nothing more")
	_w.queue_free()
	_p.queue_free()
	await _ticks(3)
	await _desert()
	_done()

## The level makes a player run from breaker to breaker against a clock. How often is
## who does that bitten: running as far as the breath lasts and walking till it is back,
## the same but stopping short of a ring, or walking all the way? Feet and speed are the
## bot's, the ground and the machine are real.
func _laps(w: DeepLearner) -> void:
	for sp in get_tree().root.find_children("*", "EnemySpawner", true, false):
		sp.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var p := GameState.primary_player() as CharacterBody3D
	p.set_physics_process(false)
	var hp := p.get("hp") as Damageable
	hp.max_health = 1.0e6
	hp.current_health = 1.0e6
	var stops: Array[Vector3] = []
	for at: Vector3 in LevelDefs.get_def("desert")["tasks"][0]["points"]:
		stops.append(at)
	var home := p.global_position
	var map := p.get_world_3d().navigation_map
	var bit := [0]
	hp.damaged.connect(func(_a: float, source: Node) -> void: bit[0] += int(source == w))
	var bites := {"run": [], "heed": [], "walk": []}
	var came := {"run": 0, "heed": 0, "walk": 0}
	var took := {"run": 0.0, "heed": 0.0, "walk": 0.0}
	# One lap in the suite, where a lap is half a minute; `-- laps=6` with --fixed-fps 60
	# drives all three bots round and prints what each was bitten.
	var laps := 1
	var hows := ["heed"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("laps="):
			laps = int(a.trim_prefix("laps="))
			hows = ["run", "heed", "walk"]
	for how: String in hows:
		for lap in laps:
			seed(20 + lap)
			p.global_position = home
			w.global_position = Vector3(randf_range(-30, 30), 0, randf_range(-30, 30))
			w._show_body(false)
			w._go(DeepLearner.Is.ROAM)
			w.breaches = 1
			bit[0] = 0
			var t0 := GameState.game_time()
			var breath := 100.0
			var foot := 0.0
			for k in stops.size():
				var way := NavigationServer3D.map_get_path(map, p.global_position, stops[(k + lap) % stops.size()], true)
				for to in way:
					while Vector2(to.x - p.global_position.x, to.z - p.global_position.z).length() > 0.3:
						var dt := get_physics_process_delta_time()
						if how == "heed" and _ring_ahead(p.global_position, to):
							p.velocity = Vector3.ZERO
							await get_tree().physics_frame
							continue
						var fast := how != "walk" and breath > 0.0
						breath = breath - 20.0 * dt if fast else (minf(100.0, breath + 18.0 * dt) if breath > 0.0 or how == "walk" else 25.0 if randf() < dt / 1.5 else 0.0)
						var v := Vector3(to.x - p.global_position.x, 0, to.z - p.global_position.z).normalized() * (9.0 if fast else 5.5)
						p.velocity = v
						p.global_position += v * dt
						p.global_position.y = to.y
						foot += v.length() * dt
						if foot > 2.6:
							foot = 0.0
							AudioBus.sounded.emit("footstep", p.global_position, -9.0)
						await get_tree().physics_frame
				p.velocity = Vector3.ZERO
				await _ticks(24)
			bites[how].append(bit[0])
			came[how] += w.breaches - 1
			took[how] += (GameState.game_time() - t0) / laps
	for how: String in hows:
		print("  %s: bites a lap %s, it came up %d times, %.0f s a lap" % [how, bites[how], came[how], took[how]])
	var sum := func(l: Array) -> int: return l.reduce(func(a: int, b: int) -> int: return a + b, 0)
	_check(sum.call(bites["heed"]) == 0, "a lap of the breakers costs nothing to who stops short of the rings", "(it came up %d times)" % came["heed"])

## A ring lies on the next 5 m of the way from `at` to `to`, and `at` is not in it yet.
func _ring_ahead(at: Vector3, to: Vector3) -> bool:
	for z: Node3D in get_tree().get_nodes_in_group("strike_zone"):
		var c := Vector2(z.global_position.x, z.global_position.z)
		var a := Vector2(at.x, at.z)
		if c.distance_to(a) < DeepLearner.REACH + 0.4:
			return false
		var way := (Vector2(to.x, to.z) - a).limit_length(5.0)
		if Geometry2D.get_closest_point_to_segment(c, a, a + way).distance_to(c) < DeepLearner.REACH + 0.4:
			return true
	return false

func _desert() -> void:
	print("[the desert]")
	var lvl: Node = (load("res://scenes/levels/level_desert.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var w := DeepLearner.now
	_check(w != null and w.sand != null, "it lives there")
	if w == null:
		return
	var room := 0
	var all := 0
	for x in range(-42, 43, 6):
		for z in range(-42, 43, 6):
			all += 1
			room += int(w.open_at(Vector3(x, 0, z)))
	_check(room > all * 0.35 and room < all * 0.85, "with room to come up and rock to stand on", "(%d of %d places)" % [room, all])
	for n in get_tree().get_nodes_in_group("objective"):
		if n is Node3D and n.is_inside_tree():
			var at := (n as Node3D).global_position
			_check(not w.open_at(at), "not through %s" % n.name)
	var bank := get_tree().get_first_node_in_group("kill_switch_bank")
	print("  bank: ", bank)
	GameState.complete_task("switches")
	await _ticks(20)
	var core := get_tree().get_first_node_in_group("objective_core") as Node3D
	_check(core != null, "the mast is live")
	if core:
		var d := core.get_node("Damageable") as Damageable
		var had := d.current_health
		var from := w.way_up(core.global_position)
		_check(from != Vector3.INF, "there is sand beside the mast", str(from))
		if from != Vector3.INF:
			w._bite(from, DeepLearner.REACH, 1.0)
			_check(d.current_health < had, "led into it, it bites that too", "(%.0f of %.0f)" % [had - d.current_health, had])
			d.invulnerable = true # its fall calls in a wave, and the laps are about one machine
	await _laps(w)
	LevelIds.unload(lvl)
	await _ticks(3)
