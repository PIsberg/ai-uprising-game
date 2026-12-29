extends Node3D
## Probe: Temperature, the forge's sea and its robots at the temperature the player sets.
## bottles: a round opens one, the temperature follows and drifts back, and a new one is hung ·
## sea: it burns at 1, sets into plates that carry a real player across, lifts out who stood in it,
## the middle melts first, and a plate glows for a while before it lets go · trap: a robot on a
## plate that goes melts · volley: in the cold every kind fires on the same tick of the clock, and
## none misses · dreams: in the heat they shoot wide and turn on each other, for a while and
## without a HIJACK charge · spits: the sea hits the lit floor and nothing else · fury: it runs hot
## while the forge is furious, and the cold sets a flood too · level: every bottle can be shot from
## the walkways, and the plates cover the sea and nothing else.
##   godot --headless --path . --audio-driver Dummy res://tests/temperature_probe.tscn [-- only=sea,volley]

const PLAYER := preload("res://scenes/player/player.tscn")
const LevelIds := preload("res://tests/level_ids.gd")
const SHOOTERS := {"raptor": 9.0, "breaker": 9.0, "bowler": 10.0, "gunner": 9.0, "android": 9.0}

var ok := true
var _only: PackedStringArray = []
var player: CharacterBody3D
var php: Damageable
var t: Temperature
var bed: LavaHazard

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	add_to_group("holds_events") # no rogue robot, no strike from orbit in the middle of a part
	seed(11)
	_box(Vector3(0, -0.5, 0), Vector3(300, 1, 300))
	for part: String in ["bottles", "sea", "trap", "volley", "dreams", "spits", "fury"]:
		if _only.is_empty() or _only.has(part):
			print("[%s]" % part)
			await call("_" + part)
	if _only.is_empty() or _only.has("level"):
		print("[level]")
		await _level()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _bottles() -> void:
	await _start(Vector3(0, 0.05, 24))
	_check(t.bottles.size() == 2 and t.bottles[0].cold and not t.bottles[1].cold, "a mast carries a cold bottle and a hot one")
	await _for(1.6)
	var gun := (load("res://scenes/weapons/pistol.tscn") as PackedScene).instantiate() as Weapon
	add_child(gun)
	await _ticks(2)
	gun.data = gun.data.duplicate()
	gun.data.spread_deg = 0.0
	for i in 2:
		var b := t.bottles[i]
		var was := t.value
		# With the gun itself: a round at where it hangs.
		var eye := player.global_position + Vector3.UP * 1.6
		gun._active_shooter = player
		gun._do_hitscan(eye, eye.direction_to(b.body.global_position))
		await _ticks(2)
		_check(b.body == null, "a round opens the %s one" % ["cold", "hot"][i])
		if b.body != null:
			continue
		await _for(1.2)
		_check(absf(t.value - (was + [-Temperature.COOLS, Temperature.HEATS][i])) < 0.08, "and it %s" % ["cools", "heats"][i], "(%.2f to %.2f)" % [was, t.value])
	t.goal = 0.2
	t.value = 0.2
	await _for(4.0)
	_check(absf(t.value - 0.2 - 4.0 * Temperature.DRIFT) < 0.02, "it finds its way back by itself", "(%.2f after 4 s)" % t.value)
	t.goal = 1.0
	t.value = 1.0
	await _for(Temperature.REGROW - 3.0)
	_check(t.bottles[0].body != null and t.bottles[1].body != null, "and new bottles hang there")
	gun.free()
	var shot := t.bottles[0].body
	var foe := _robot("android", Vector3(0, 0.05, 30))
	(shot.get_node("Damageable") as Damageable).apply_damage(0.0, foe)
	_check(is_instance_valid(shot), "a touch of nothing leaves it")
	foe.free()
	await _stop()

func _sea() -> void:
	await _start(Vector3(0, 0.05, 24))
	php.floor_health = 30.0
	var hurt := [0]
	php.damaged.connect(func(_a: float, _s: Node) -> void: hurt[0] += 1)
	_stand(Vector3(0, 0.05, 0))
	await _for(1.2)
	_check(hurt[0] >= 2, "at 1 the sea burns", "(%d times)" % hurt[0])
	_open(true)
	await _until(func() -> bool: return player.global_position.y > 0.9, 4.0)
	_check(player.global_position.y > 0.9, "when it sets it lifts out who stands in it", "(%.2f m)" % player.global_position.y)
	await _for(0.5)
	hurt[0] = 0
	# From one shore to the other, on their own feet.
	_stand(Vector3(-15.5, 0.05, 1.0))
	player.rotation.y = -PI * 0.5
	await _until(func() -> bool: return t.plates.all(func(p: Temperature.Plate) -> bool: return p.state == Temperature.Is.UP), 3.0)
	_check(t.plates.all(func(p: Temperature.Plate) -> bool: return p.state == Temperature.Is.UP), "all of it sets")
	var from := GameState.game_time()
	var low := INF
	Input.action_press("move_forward")
	while GameState.game_time() - from < 8.0 and player.global_position.x < 13.0:
		if player.global_position.x < -13.0:
			hurt[0] = 0 # not up from the shore yet: there it may burn
		if player.is_on_wall() and player.is_on_floor():
			Input.action_press("jump")
			await _ticks(2)
			Input.action_release("jump")
		await get_tree().physics_frame
		if absf(player.global_position.x) < 10.0:
			low = minf(low, player.global_position.y)
	Input.action_release("move_forward")
	var took := GameState.game_time() - from
	_check(player.global_position.x >= 13.0 and hurt[0] == 0, "a player walks across", "(%.1f s for %.0f m, burned %d times)" % [took, player.global_position.x + 15.5, hurt[0]])
	_check(low > Temperature.HIGH - 0.1, "without sinking in a gap", "(lowest %.2f m)" % low)
	# It melts, and every plate says so first.
	_stand(Vector3(0, 0.05, 24))
	var warned := {}
	var gone := {}
	while gone.size() < t.plates.size() and t.value < 0.9:
		await get_tree().physics_frame
		for p in t.plates:
			if p.hot > 0.25 and not warned.has(p) and p.state == Temperature.Is.UP:
				warned[p] = GameState.game_time()
			if p.body.collision_layer == 0 and not gone.has(p):
				gone[p] = GameState.game_time()
	var least := INF
	for p in gone:
		least = minf(least, gone[p] - float(warned.get(p, gone[p])))
	_check(gone.size() == t.plates.size() and least > 1.5, "it melts, and each plate glows before it goes", "(%d plates, %.1f s at least)" % [gone.size(), least])
	var mid := 0.0
	var rim := 0.0
	var nm := 0
	var nr := 0
	for p in gone:
		if Vector2(p.mid.x, p.mid.z).length() < 6.0:
			mid += gone[p]; nm += 1
		elif maxf(absf(p.mid.x), absf(p.mid.z)) > 11.0:
			rim += gone[p]; nr += 1
	_check(nm > 0 and nr > 0 and rim / nr - mid / nm > 2.0, "the middle first, the shore last", "(%.1f s between them)" % (rim / maxi(nr, 1) - mid / maxi(nm, 1)))
	await _stop()

func _trap() -> void:
	await _start(Vector3(0, 0.05, 24))
	_open(true)
	await _until(func() -> bool: return t.plates.all(func(p: Temperature.Plate) -> bool: return p.state == Temperature.Is.UP), 5.0)
	var e := _robot("android", Vector3(1, Temperature.HIGH + 0.1, 1))
	e.driver = self
	await _for(0.6)
	_check(e.global_position.y > 0.9, "a robot stands on it too", "(%.2f m)" % e.global_position.y)
	var full := e.hp.current_health
	var kills := []
	var note := func(kind: String, _at: Vector3) -> void: kills.append(kind)
	GameState.environmental_kill.connect(note)
	_open(false)
	_open(false)
	await _for(5.0)
	var left := e.hp.current_health if is_instance_valid(e) else 0.0
	_check(left < full * 0.4, "and melts when it goes", "(%.0f of %.0f left%s)" % [left, full, ", paid as " + kills[0] if not kills.is_empty() else ""])
	GameState.environmental_kill.disconnect(note)
	if is_instance_valid(e):
		e.free()
	await _stop()

## Holds the robot of _trap where it is (EnemyBase.driver).
func drive(robot: EnemyBase, delta: float) -> void:
	robot.velocity.x = 0.0
	robot.velocity.z = 0.0
	robot.velocity.y -= 18.0 * delta
	robot.move_and_slide()

func _volley() -> void:
	await _start(Vector3(0, 0.05, 40))
	php.floor_health = 50.0
	var was: int = GameState.difficulty
	GameState.difficulty = 1
	for kind: String in SHOOTERS:
		t.goal = 0.0
		t.value = 0.0
		var e := _robot(kind, player.global_position + Vector3(0, 0.05, -SHOOTERS[kind]))
		await _ticks(3)
		e.hp.max_health = 1.0e5
		e.hp.current_health = 1.0e5
		e.target = player
		e.set_state(EnemyBase.State.CHASE)
		var at: Array[float] = []
		var recoil := 0.0
		var quiet := 1.0
		var end := GameState.game_time() + 16.0
		# A gunner may take its time: it gets as long as two shots need, and four are plenty.
		while GameState.game_time() < (end if at.size() >= 2 else end + 14.0) and at.size() < 4 and is_instance_valid(e):
			t.value = 0.0
			t.goal = 0.0
			await get_tree().physics_frame
			quiet += get_physics_process_delta_time()
			if e.recoil > 0.9 and recoil <= 0.9:
				if quiet > 0.35:
					at.append(snappedf(wrapf(t._clock, -Temperature.VOLLEY * 0.5, Temperature.VOLLEY * 0.5), 0.01))
				quiet = 0.0
			recoil = e.recoil
		var off := at.filter(func(x: float) -> bool: return absf(x) > 0.12).size()
		_check(at.size() >= 2 and off * (2 if kind == "raptor" else 4) <= at.size(), "%s fires with the others" % kind, "%s" % [at])
		e.free()
		await _ticks(2)
	var g := _robot("gunner", player.global_position + Vector3(0, 0.05, -12))
	g.target = player
	await _ticks(2)
	_check(rad_to_deg(g.scatter_aim(Vector3.FORWARD).angle_to(Vector3.FORWARD)) < 0.01, "and does not miss")
	t.value = 1.0
	t.goal = 1.0
	var plain := _widest(g)
	t.value = 2.0
	t.goal = 2.0
	var wild := _widest(g)
	_check(plain > 2.0 and wild > plain * 1.7, "in the heat it shoots wide", "(%.0f degrees, %.0f)" % [plain, wild])
	g.free()
	GameState.difficulty = was
	await _stop()

func _widest(g: EnemyBase) -> float:
	var most := 0.0
	for i in 200:
		most = maxf(most, rad_to_deg(g.scatter_aim(Vector3.FORWARD).angle_to(Vector3.FORWARD)))
	return most

func _dreams() -> void:
	await _start(Vector3(0, 0.05, 40))
	php.floor_health = 50.0
	var squad: Array[EnemyBase] = []
	for i in 4:
		var e := _robot("android", Vector3(-6.0 + 4.0 * i, 0.05, 26))
		squad.append(e)
	await _ticks(3)
	for e in squad:
		e.target = player
		e.set_state(EnemyBase.State.CHASE)
		e.hp.max_health = 1.0e5
		e.hp.current_health = 1.0e5
	var charges: int = GameState.run_hijacks
	var began := [0]
	t.dreamed.connect(func(_e: EnemyBase) -> void: began[0] += 1)
	await _for(4.0)
	_check(began[0] == 0, "at 1 nobody makes anything up")
	t.value = 2.0
	t.goal = 2.0
	await _until(func() -> bool: return began[0] > 0, 5.0)
	var who: EnemyBase = t.dreams.keys()[0] if not t.dreams.is_empty() else null
	_check(who != null and who.hijacked, "in the heat one of them turns")
	var hurt := [0]
	for e in squad: # one that turns may shoot wide for as long as it dreams: the next one, then
		e.hp.damaged.connect(func(_a: float, s: Node) -> void: hurt[0] += int(s is EnemyBase and s.hijacked))
	await _until(func() -> bool: return hurt[0] > 0, 14.0)
	_check(hurt[0] > 0, "on the others", "(%d hits)" % hurt[0])
	# Whichever dreams next. The others fire at it, and three that fell before they had hit anybody
	# left nobody to dream: it lasts, and only the ones it may hit are down to nothing.
	for e in squad:
		e.hp.current_health = 1.0e5 if t.dreams.has(e) else 1.0
	t.dreamed.connect(func(e: EnemyBase) -> void: e.hp.current_health = 1.0e5)
	var paid := [0]
	var note := func(kind: String, _at: Vector3) -> void: paid[0] += int(kind == "hallucinated")
	GameState.environmental_kill.connect(note)
	await _until(func() -> bool: return paid[0] > 0, 14.0)
	_check(paid[0] > 0 and GameState.stat_hallucinated == paid[0], "and what they bring down pays", "(%d)" % paid[0])
	GameState.environmental_kill.disconnect(note)
	var left := squad.filter(func(e) -> bool: return is_instance_valid(e) and e.hp.is_alive())
	for e in left:
		e.hp.current_health = 1.0e5
	t.value = 1.0
	t.goal = 1.0
	await _for(4.5)
	_check(left.size() > 0 and left.all(func(e) -> bool: return is_instance_valid(e) and not e.hijacked), "then it remembers whose it is", "(%d of 4 left)" % left.size())
	_check(GameState.run_hijacks == charges, "and it was nobody's HIJACK")
	for e in squad:
		if is_instance_valid(e):
			e.free()
	await _stop()

func _spits() -> void:
	await _start(Vector3(0, 0.05, 15.5))
	php.floor_health = 40.0
	t.value = 1.2
	t.goal = 1.2
	var hurt := [0]
	php.damaged.connect(func(_a: float, _s: Node) -> void: hurt[0] += 1)
	await _for(3.0)
	_check(t.gouts.is_empty() and hurt[0] == 0, "at 1.2 the sea keeps still")
	# One that comes for where they stand, and stay.
	for stay in [true, false]:
		hurt[0] = 0
		while t.gouts.is_empty() or Vector2(t.gouts[0].to.x - player.global_position.x, t.gouts[0].to.z - player.global_position.z).length() > 1.0:
			for g in t.gouts:
				g.ball.free()
			t.gouts.clear()
			t.spit_at(player)
		var lit := get_tree().get_nodes_in_group("strike_zone").filter(func(z: Node) -> bool: return (z as Node3D).global_position.distance_to(t.gouts[0].to) < 0.3)
		if stay:
			_check(not lit.is_empty(), "the floor is lit where it will land")
		else:
			_stand(player.global_position + Vector3(4.5, 0, 1.0))
		await _for(Temperature.SPIT_AIR + 0.3)
		_check((hurt[0] == 1) == stay, "who stays is hit once" if stay else "who leaves is not", "(%d)" % hurt[0])
	t.value = 2.0
	t.goal = 2.0
	var n := 0
	var seen := {}
	var end := GameState.game_time() + 8.0
	while GameState.game_time() < end:
		await get_tree().physics_frame
		for g in t.gouts:
			if not seen.has(g):
				seen[g] = true
				n += 1
	_check(n >= 7 and n <= 12, "in the heat it throws one a second at least", "(%d in 8 s)" % n)
	await _stop()

func _fury() -> void:
	GameState.reset_tasks()
	for id: String in ["hvt", "gen1", "survive"]:
		GameState.register_task(id, id)
	await _start(Vector3(0, 0.05, 24))
	t.fury_after = ["hvt", "gen1"]
	t.fury_until = "survive"
	GameState.complete_task("hvt")
	await _for(0.5)
	_check(not t.fury, "one task of two is no reason to be furious")
	GameState.complete_task("gen1")
	await _for(1.5)
	_check(t.fury and t.is_hot(), "with both done the forge runs hot by itself", "(%.2f)" % t.value)
	var flood := LavaHazard.new()
	flood.size = Vector2(6, 6)
	flood.damage_per_tick = 5.0
	flood.shore = false
	flood.melts_robots = false
	flood.position = Vector3(40, 0, 0)
	add_child(flood)
	php.floor_health = 30.0
	var hurt := [0]
	php.damaged.connect(func(_a: float, s: Node) -> void: hurt[0] += int(s == flood))
	_stand(Vector3(40, 0.05, 0))
	await _for(1.0)
	_check(hurt[0] > 0, "its flood burns")
	t.goal = 0.1
	await _until(func() -> bool: return t.value < 0.4, 3.0)
	await _for(0.5)
	hurt[0] = 0
	await _for(1.2)
	_check(hurt[0] == 0, "and the cold sets that too")
	_check(is_equal_approx(t.rest(), Temperature.FURY), "though it still wants to be hot")
	GameState.complete_task("survive")
	await _for(0.5)
	_check(not t.fury, "until the forge has given up")
	flood.free()
	GameState.reset_tasks()
	await _stop()

func _level() -> void:
	var lvl := (load("res://scenes/levels/level_lava_world.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _for(1.8)
	var n := Temperature.now
	_check(n != null and n.beds.size() == 8, "the forge has a temperature, and a sea of eight beds")
	_check(n.sky != null, "and a sky that turns with it")
	var area := 0.0
	for b in n.beds:
		area += b.size.x * b.size.y
	var cols := 0
	var high := -INF
	for p in n.plates:
		cols += p.cols.size()
		for c in p.cols:
			high = maxf(high, c.y)
	var covered := cols * 1.5 * sqrt(3.0) * Temperature.RADIUS * Temperature.RADIUS / area
	_check(n.plates.size() < Temperature.MAX_PLATES and covered > 0.8, "plates for nearly all of it", "(%d plates, %d columns, %d%%)" % [n.plates.size(), cols, roundi(covered * 100)])
	# Under every deck, so that none comes up through the floor of one.
	var decks: Array = LevelDefs.get_def("lava_world")["platforms"]
	var under := INF
	for d: Dictionary in decks:
		under = minf(under, d["pos"].y - d["size"].y * 0.5)
	_check(high < under, "and none as high as a walkway", "(%.2f under %.2f m)" % [high, under])
	var astray := 0
	for at: Vector3 in n.stations:
		var wet := n.beds.any(func(b: LavaHazard) -> bool:
			var l := b.to_local(at)
			return absf(l.x) < b.size.x * 0.5 - 0.5 and absf(l.z) < b.size.y * 0.5 - 0.5)
		var clear := decks.all(func(d: Dictionary) -> bool:
			return maxf(absf(at.x - d["pos"].x) - d["size"].x * 0.5, absf(at.z - d["pos"].z) - d["size"].z * 0.5) > 1.0)
		astray += int(not (wet and clear))
	_check(astray == 0, "the masts stand in the sea, clear of the walkways")
	# From where a player walks, every bottle is in somebody's sight within 45 m.
	var space := get_world_3d().direct_space_state
	var blind := 0
	var fewest := 999
	for b in n.bottles:
		var seen := 0
		for d: Dictionary in decks:
			var size: Vector3 = d["size"]
			for i in 5:
				for k in 5:
					var at: Vector3 = d["pos"] + Vector3(size.x * (i / 4.0 - 0.5) * 0.9, size.y * 0.5 + 1.6, size.z * (k / 4.0 - 0.5) * 0.9)
					var to := b.body.global_position
					if at.distance_to(to) > 45.0:
						continue
					var hit := HitShell.ray(space, PhysicsRayQueryParameters3D.create(at, to, 0b101))
					seen += int(not hit.is_empty() and hit["collider"] == b.body)
		fewest = mini(fewest, seen)
		blind += int(seen < 12)
	_check(n.bottles.size() == 14 and blind == 0, "every bottle can be shot from the walkways", "(from %d places at least)" % fewest)
	var me := GameState.primary_player() as Node3D
	var eye := me.global_position + Vector3.UP * 1.6
	var first := n.bottles.filter(func(b: Temperature.Bottle) -> bool:
		var hit := HitShell.ray(space, PhysicsRayQueryParameters3D.create(eye, b.body.global_position, 0b101))
		return not hit.is_empty() and hit["collider"] == b.body and eye.distance_to(b.body.global_position) < 20.0)
	_check(first.size() >= 2, "the first two from where the level begins", "(%d)" % first.size())
	_check(n.fury_after.all(func(id: String) -> bool: return GameState.level_tasks.any(func(k: Dictionary) -> bool: return k["id"] == id))
		and GameState.level_tasks.any(func(k: Dictionary) -> bool: return k["id"] == n.fury_until), "its fury hangs on tasks the level has")
	LevelIds.unload(lvl)
	await _ticks(3)
	_check(Temperature.now == null, "with the level it goes")

# ---------- help ----------

func _start(at: Vector3) -> void:
	for left in get_tree().get_nodes_in_group("enemy"): # a BOWLER's orbs outlive it, are shot at, and dream
		left.free()
	player = PLAYER.instantiate()
	player.position = at
	add_child(player)
	php = player.get("hp")
	bed = LavaHazard.new()
	bed.size = Vector2(28, 28)
	bed.damage_per_tick = 6.0
	add_child(bed)
	t = Temperature.new()
	t.stations = [Vector3(-8, 0, 8)]
	t.beds = [bed]
	add_child(t)
	GameState.stat_hallucinated = 0
	await _ticks(4)

func _stop() -> void:
	for a in ["move_left", "move_right", "move_forward", "move_back", "jump"]:
		Input.action_release(a)
	t.free()
	bed.free()
	player.free()
	await _ticks(2)

func _open(cold: bool) -> void:
	for b in t.bottles:
		if b.cold == cold:
			if b.body == null:
				t._hang(b)
			(b.body.get_node("Damageable") as Damageable).apply_damage(5.0, player)

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	add_child(e)
	if Vector2(at.x - player.global_position.x, at.z - player.global_position.z).length() > 0.1:
		e.look_at(Vector3(player.global_position.x, at.y, player.global_position.z)) # it does not see behind it
	return e

func _stand(at: Vector3) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO

func _box(at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = at
	add_child(b)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(secs: float) -> void:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		await get_tree().physics_frame

func _until(done: Callable, secs: float) -> bool:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()
