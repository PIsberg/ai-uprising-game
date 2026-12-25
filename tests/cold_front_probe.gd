extends Node3D
## ColdFront: a wall of ice wind that freezes what stands in the open (IceShell).
##   a solid thing within reach upwind shelters, a low one only who crouches, and the
##     map on the floor says what the rays say
##   the front takes a robot when it gets there, not before, and leaves the one in the lee
##   a frozen robot does nothing, falls if it flew, and fights again after it thaws
##   ice is brittle: double damage, a shove breaks it, splinters break the next one;
##     a boss-class robot is held half as long and no shove breaks it
##   a player in the open is hurt and slowed, one in the lee is neither
##   what another system drives, or an EMP holds, is not broken by any of it
## Then FROSTBREAK: from everywhere a player can stand there is a lee near enough to
## reach in the time the warning gives, whichever wind it is, and the hold gets more of them.
##   godot --headless --path . --audio-driver Dummy res://tests/cold_front_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
const GRID := 4.0  ## m between the places asked about
const FAR := 24.0  ## m on foot: nobody has farther to a lee (20 on a 1.6 m grid, 2,711 places)

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _f: ColdFront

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

func _calm() -> bool:
	return _f.phase == ColdFront.Phase.CALM

## Calls a front, and comes back when its edge is `gap` m short of `at`.
func _front(to: Vector3, at: Vector3, gap: float) -> void:
	await _until(_calm, 30.0)
	_f.call_front(to)
	await _until(func() -> bool: return _f.phase == ColdFront.Phase.BLOW and _f.along(at) - _f.edge <= gap, 20.0)

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _run() -> void:
	seed(4)
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	_solid(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_p.global_position = Vector3(0, 0, 25)
	_p.set_physics_process(false) # held where the probe puts it
	_hp = _p.get("hp") as Damageable
	_hp.max_health = 1000.0
	_hp.current_health = 1000.0
	_solid(Vector3(0, 2, 0), Vector3(1, 4, 8))     # a wall across the x winds
	_solid(Vector3(0, 0.4, 25), Vector3(1, 0.8, 4)) # a low one
	_f = ColdFront.new()
	_f.extent = Vector2(60, 60)
	_f.first = 1.0e6
	_f.every = 1.0e6
	add_child(_f)
	await _ticks(3)

	print("[the lee]")
	_f.wind = Vector3.RIGHT
	_check(_f.lee(Vector3(4, 0, 0)), "behind the wall there is one")
	_check(not _f.lee(Vector3(-4, 0, 0)) and not _f.lee(Vector3(4, 0, 9)), "not in front of it, nor past its end")
	_check(not _f.lee(Vector3(ColdFront.LEE + 2.0, 0, 0)), "nor out of its reach")
	_p.global_position = Vector3(3, 0, 25)
	_check(not _f.sheltered(_p), "a low wall is no good to who stands")
	_p.set("_is_crouching", true)
	_check(_f.sheltered(_p), "but it is to who crouches")
	_p.set("_is_crouching", false)
	_f.wind = Vector3.LEFT
	_check(_f.lee(Vector3(-4, 0, 0)) and not _f.lee(Vector3(4, 0, 0)), "the other wind, the other side")

	print("[the warning]")
	var said := []
	GameState.skirmish_event.connect(func(t: String, _d: String) -> void: said.append(t))
	_p.global_position = Vector3(-20, 0, 25)
	var guard := _robot("android", Vector3(-10, 0, 14))
	var hid := _robot("android", Vector3(3, 0, 1))
	for e in [guard, hid]:
		e.set_physics_process(false) # stand there
	_f.call_front(Vector3.RIGHT)
	_check(said.has("COLD FRONT") and _f.phase == ColdFront.Phase.WARN, "it is announced")
	await _until(func() -> bool: return _f._left < ColdFront.WARN_FOR - ColdFront.MAP_IN - 0.3, 5.0)
	var wrong := 0
	var warm := 0
	for i in 400:
		var c := Vector2i(randi() % _f._size.x, randi() % _f._size.y)
		var at := _f.cell_at(c)
		wrong += int((_f.mapped(at) > 0.5) != _f.lee(at))
	for y in _f._size.y:
		for x in _f._size.x:
			warm += int(_f._img.get_pixel(x, y).r > 0.5)
	_check(wrong == 0, "the floor says what the rays say", "(%d of 400 wrong)" % wrong)
	_check(warm > 50 and warm < 150, "and marks the wall's lee, no more", "(%d m2)" % warm)
	_check(guard.ice == null, "nothing is frozen by a warning")
	var due := _f.due(_p.global_position)
	var t0 := GameState.game_time()
	await _until(func() -> bool: return _f.on(_p.global_position), 15.0)
	_check(absf(GameState.game_time() - t0 - due) < 0.2, "it comes when the clock says", "(%.2f, said %.2f)" % [GameState.game_time() - t0, due])

	print("[what it catches]")
	await _until(func() -> bool: return _f.along(guard.global_position) - _f.edge < 1.0, 5.0)
	_check(guard.ice == null, "a metre short of the robot, it still stands free")
	await _until(func() -> bool: return guard.ice != null, 1.0)
	_check(guard.ice != null, "then it is ice")
	guard.set_physics_process(true)
	hid.set_physics_process(true)
	await _until(func() -> bool: return not _f.on(_p.global_position), 3.0)
	var slow := ColdFront.drag_on(_p)
	var walk := float(_p.call("_current_speed"))
	await _until(_calm, 10.0)
	_check(hid.ice == null, "the one behind the wall is not")
	_check(_hp.current_health < 1000.0 and _hp.current_health > 955.0, "a player in the open is hurt", "(%.0f)" % (1000.0 - _hp.current_health))
	_check(slow < 0.6, "and slow for a while", "(%.2f)" % slow)
	await _until(func() -> bool: return _f.chill_of(_p) <= 0.0, 5.0)
	_check(is_equal_approx(ColdFront.drag_on(_p), 1.0) and float(_p.call("_current_speed")) > walk + 1.0, "until it has warmed up")

	print("[solid]")
	await _clear()
	_p.global_position = Vector3(3, 0, 0) # in the lee, robots in the open in front of it
	_hp.current_health = 1000.0
	var foe := _robot("android", Vector3(8, 0, 10))
	await _until(func() -> bool: return foe.state == EnemyBase.State.CHASE or foe.state == EnemyBase.State.ATTACK, 6.0)
	foe.global_position = Vector3(8, 0, 10)
	var ice := IceShell.freeze(foe, 3.0)
	_check(ice != null and foe.ice == ice, "a robot in the middle of a fight")
	await _ticks(5)
	var stood := foe.global_position
	var h0 := _hp.current_health
	await _until(func() -> bool: return ice.left < 0.3, 5.0)
	_check(foe.global_position.distance_to(stood) < 0.05 and _hp.current_health >= h0, "neither walks nor shoots")
	_check(foe.process_mode == Node.PROCESS_MODE_DISABLED, "because nothing in it runs")
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(foe.global_position + Vector3(0, 1, 6), foe.global_position + Vector3(0, 1, 0), 4)
	_check(space.intersect_ray(q).get("collider") == foe, "yet a shot still finds it")
	await _until(func() -> bool: return foe.ice == null, 2.0)
	_check(foe.can_process() and foe.driver == null and foe.collision_layer != 0, "it thaws")
	_check(await _until(func() -> bool: return foe.global_position.distance_to(stood) > 0.5 or _hp.current_health < h0, 6.0), "and fights on")
	await _clear()

	print("[brittle]")
	var a := _robot("android", Vector3(12, 0, 12))
	var b := _robot("android", Vector3(12, 0, 8.6))
	var far := _robot("android", Vector3(12, 0, 22))
	await _ticks(3)
	for e in [a, b, far]:
		e.hp.armor = 0.0
		IceShell.freeze(e, 20.0)
	await _ticks(4)
	var full := a.hp.current_health
	a.hp.apply_damage(10.0, _p)
	_check(is_equal_approx(full - a.hp.current_health, 20.0), "10 on ice is 20", "(%.1f)" % (full - a.hp.current_health))
	b.hp.current_health = IceShell.NOVA_DAMAGE * IceShell.BRITTLE - 1.0
	var called := []
	GameState.environmental_kill.connect(func(k: String, _at: Vector3) -> void: called.append(k))
	var zero := [0]
	GameState.absolute_zero.connect(func() -> void: zero[0] += 1)
	_p.global_position = Vector3(12, 0, 13.6)
	_p.rotation.y = 0.0
	(_p.get("camera") as Camera3D).rotation = Vector3.ZERO
	await _ticks(2)
	_p.call("_do_melee")
	_check(not a.hp.is_alive() and called == ["shatter"], "a shove breaks it whatever it had left", str(called))
	_check(await _until(func() -> bool: return called.size() == 2, 1.0), "and its splinters break the next")
	_check(far.hp.is_alive() and is_equal_approx(far.hp.current_health, far.hp.max_health), "10 m off nothing is touched")
	var wreck: WeakRef = weakref(a)
	_check(await _until(func() -> bool: return wreck.get_ref() == null, 2.0), "no wreck is left")
	await _clear()

	print("[what flies]")
	_p.global_position = Vector3(3, 0, 0)
	var fly := _robot("drone", Vector3(20, 6, -12))
	await _ticks(20)
	var up := fly.global_position.y
	var fell := called.size()
	IceShell.freeze(fly, 6.0)
	_check(await _until(func() -> bool: return called.size() > fell, 4.0), "a drone %.1f m up comes down and breaks" % up)

	print("[what is too big for it]")
	var boss := _robot("brute", Vector3(20, 0, 12))
	boss._health_mult = 4.0
	await _ticks(4)
	var held := IceShell.freeze(boss, 4.0)
	_check(held != null and held.tough and held.left <= 2.01, "is held half as long")
	await _ticks(4)
	var bh := boss.hp.current_health
	_p.global_position = Vector3(20, 0, 13.8)
	await _ticks(2)
	_p.call("_do_melee")
	_check(boss.hp.is_alive() and boss.hp.current_health < bh, "and no shove breaks it", "(%.0f of %.0f)" % [boss.hp.current_health, bh])
	await _until(func() -> bool: return boss.ice == null, 4.0)
	_check(not boss.is_launched(), "nor sends it flying when it thaws")
	await _clear()

	print("[what somebody else holds]")
	_p.global_position = Vector3(3, 0, 0)
	var led := _robot("android", Vector3(14, 0, -10))
	var dead := _robot("android", Vector3(-14, 0, -10))
	var off := _robot("android", Vector3(14, 0, -16))
	await _ticks(3)
	led.driver = self
	_check(IceShell.freeze(led, 4.0) == null, "a robot with a driver is left to it")
	led.driver = null
	dead.hp.apply_damage(9999.0, _p)
	_check(IceShell.freeze(dead, 4.0) == null, "a dead one stays a wreck")
	off.emp_disable(3.0)
	IceShell.freeze(off, 1.0)
	await _until(func() -> bool: return off.ice == null, 3.0)
	_check(off._emp_t > 2.0, "an EMP waits for the thaw", "(%.1f s left)" % off._emp_t)
	var gone := IceShell.freeze(led, 5.0)
	await _ticks(4)
	led.queue_free()
	await _ticks(4)
	_check(not is_instance_valid(gone), "and ice does not outlast its robot")
	await _clear()

	print("[five in one front]")
	_p.global_position = Vector3(3, 0, 0)
	for i in 6:
		_robot("skitter", Vector3(-20 + i * 5, 0, 16))
	await _ticks(2)
	for e in get_tree().get_nodes_in_group("enemy"):
		(e as Node).set_physics_process(false)
	zero[0] = 0
	await _front(Vector3.RIGHT, Vector3(12, 0, 0), 0.0)
	var caught := get_tree().get_nodes_in_group("enemy").filter(func(e: Node) -> bool: return (e as EnemyBase).ice != null)
	_check(caught.size() >= 5 and _f.frozen == caught.size(), "it caught %d" % caught.size())
	for e: EnemyBase in caught:
		if is_instance_valid(e) and e.hp.is_alive():
			e.hp.apply_damage(9999.0, _p)
	_check(zero[0] == 1, "five broken is ABSOLUTE ZERO, once", "(%d)" % zero[0])
	_check(_hp.current_health > 0.0 and _f.chill_of(_p) <= 0.0, "and the player in the lee felt nothing")
	_f.queue_free()
	await _clear()
	_check(ColdFront.now == null and is_equal_approx(ColdFront.drag_on(_p), 1.0), "gone, it slows nobody")
	_p.queue_free()
	await _ticks(3)
	await _on_frostbreak()
	_done()

func _on_frostbreak() -> void:
	print("[FROSTBREAK]")
	var lvl: Node = (load("res://scenes/levels/level_frostbreak.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var f := ColdFront.now
	_check(f != null and f.winds.size() == 3, "has its winds")
	if f == null:
		return
	_check(f.every > ColdFront.WARN_FOR + 10.0 and f.rush_every < f.every, "with a pause between, a shorter one in the hold")
	var p := GameState.primary_player() as CharacterBody3D
	(p.get("hp") as Damageable).invulnerable = true
	var warden := get_tree().get_first_node_in_group("hvt") as EnemyBase
	var on_him := IceShell.freeze(warden, ColdFront.HOLD)
	_check(on_him != null and not on_him.brittle() and on_him.left < ColdFront.HOLD * 0.6, "the WARDEN is stopped, for half as long, and by no shove")
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var map := p.get_world_3d().navigation_map
	var spots: Array[Vector3] = []
	var half := f.extent * 0.5 - Vector2(2, 2)
	# A grid, the same in every run: drawn by lot, the one bare corner came up one run in ten.
	var across := int(half.x * 2.0 / GRID)
	var along := int(half.y * 2.0 / GRID)
	for i in (across + 1) * (along + 1):
		var at := Vector3(-half.x + half.x * 2.0 * (i % (across + 1)) / across, 0.2,
			-half.y + half.y * 2.0 * floorf(float(i) / (across + 1)) / along)
		var on := NavigationServer3D.map_get_closest_point(map, at)
		if on.y > 0.6 or Vector2(on.x - at.x, on.z - at.z).length() > 0.3:
			continue
		var road := NavigationServer3D.map_get_path(map, p.global_position, on, true)
		if road.size() > 1 and road[road.size() - 1].distance_to(on) < 0.6: # a player can be there
			spots.append(on)
	_check(spots.size() >= 200, "%d places to be caught in" % spots.size())
	for w: Vector3 in f.winds:
		f.wind = w.normalized()
		var worst := 0.0
		var late := 0
		var open := 0
		var far: Array[String] = []
		for s in spots:
			if f.lee(s):
				continue
			open += 1
			var way := _nearest_lee(f, map, s)
			if way > FAR:
				far.append("(%.0f, %.0f) %.0f m" % [s.x, s.z, minf(way, 999.0)])
			if way > worst:
				worst = way
			# At a walk, from the moment it is announced to when it gets there.
			var time := ColdFront.WARN_FOR + (f.along(s) + f.reach()) / ColdFront.SPEED
			late += int(way / 5.5 > time - 1.0)
		_check(late == 0, "wind %s: whoever walks at the warning makes it" % w, "(%d of %d in the open, farthest lee %.0f m on foot)" % [open, spots.size(), worst])
		_check(far.is_empty(), "and nobody has farther than %d m" % FAR, "(%s)" % ", ".join(far))
		_check(open > spots.size() / 3, "but standing still is no answer")
	GameState.complete_task("kill_all")
	GameState.complete_task("hvt")
	GameState.complete_task("thaw")
	await _ticks(3)
	_check(f.rushing(), "the thaw breaks the storm loose")
	var before := f.fronts
	await _until(func() -> bool: return f.fronts >= before + 2, 30.0)
	_check(f.fronts >= before + 2, "and the fronts follow each other")
	GameState.complete_task("survive")
	_check(not f.rushing(), "until the hold is won")
	LevelIds.unload(lvl)

## m on foot from `s` to the nearest place out of the wind.
func _nearest_lee(f: ColdFront, map: RID, s: Vector3) -> float:
	var best := 1.0e6
	for step in 17:
		var ring := 2.0 * (step + 1)
		if ring > best:
			break
		var round := int(PI * ring) # a try every 2 m: a windbreak's lee is 4 m wide
		for k in round:
			var a := TAU * float(k) / round
			var at := s + Vector3(cos(a), 0, sin(a)) * ring
			var on := NavigationServer3D.map_get_closest_point(map, at)
			if on.y > 0.6 or Vector2(on.x - at.x, on.z - at.z).length() > 0.5 or not f.lee(on):
				continue
			var path := NavigationServer3D.map_get_path(map, s, on, true)
			if path.size() < 2 or path[path.size() - 1].distance_to(on) > 0.6:
				continue
			var way := 0.0
			for i in path.size() - 1:
				way += path[i].distance_to(path[i + 1])
			best = minf(best, way)
	return best
