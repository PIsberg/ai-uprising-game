extends Node3D
## BEHEMOTH-X and its bits (FewerBits), the ways it strikes (EnemySmasher.ways) and the ladle that
## can be shot (LadleCrane.tip).
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/fewer_bits_probe.tscn [-- only=ways]
## ways: a stand-in every 5 degrees round it; what is lit on the floor is what is hit, at each cast.

const LevelIds := preload("res://tests/level_ids.gd")
const SMASHER := preload("res://scenes/enemies/smasher.tscn")
var _fails := 0
var _only := PackedStringArray()

class Dummy extends CharacterBody3D:
	var hp: Damageable
	var hurt := 0.0
	func _init() -> void:
		collision_layer = 2
		collision_mask = 1
		var cs := CollisionShape3D.new()
		var c := CapsuleShape3D.new()
		c.radius = 0.4
		c.height = 1.8
		cs.shape = c
		cs.position.y = 0.9
		add_child(cs)
		hp = Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1000000.0
		add_child(hp)
		hp.damaged.connect(func(a: float, _b: Node) -> void: hurt += a)

func _check(ok: bool, what: String, more := "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", what, more])
	if not ok:
		_fails += 1

func _want(part: String) -> bool:
	if not _only.is_empty() and not _only.has(part):
		return false
	print("-- ", part)
	return true

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(what: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit:
		if what.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300, 1, 300)
	cs.shape = box
	cs.position.y = -0.5
	body.add_child(cs)
	add_child(body)
	if _want("ways"):
		await _ways()
	if _want("face"):
		await _face()
	if _want("ladle"):
		await _ladle()
	if _want("casts"):
		await _casts()
	if _want("level"):
		await _level()
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(0 if _fails == 0 else 1)

func _boss(target: Node3D) -> EnemySmasher:
	var b: EnemySmasher = SMASHER.instantiate()
	add_child(b)
	b._wake = 0.0
	b.hp.invulnerable = false
	b.set_physics_process(false) # its moves are called by hand
	b.target = target
	return b

# ---------- what is lit is what is hit ----------

func _ways() -> void:
	var who := Dummy.new()
	who.add_to_group("player")
	add_child(who)
	GameState.register_player(who) if GameState.has_method("register_player") else null
	await _ticks(2)
	var b := _boss(who)
	await _ticks(2)
	_check(GameState.players().has(who), "the stand-in counts as a player")
	for n: int in [0, 8, 4, 2]:
		b.ways = n
		for blow: String in ["smash", "slam"]:
			var hit := 0
			var wrong: Array[String] = []
			for deg in range(0, 360, 5):
				b.axis = 0
				b.rotation.y = 0.0
				var far := 7.0
				var a := deg_to_rad(deg + 1.0) # never on the edge of a way: 15, 22, 32 and 35
				who.global_position = Vector3(-sin(a), 0, -cos(a)) * far
				who.hurt = 0.0
				for z in get_tree().get_nodes_in_group("strike_zone"):
					z.free()
				b.call("_begin_" + blow)
				var zones := get_tree().get_nodes_in_group("strike_zone")
				var lit: bool = zones.any(func(z: StrikeZone) -> bool: return z.covers(who.global_position, 0.0)) if zones[0]._follow \
						else who.global_position.length() <= b.slam_radius
				b.call("_do_" + blow)
				b._smash_windup_t = 0.0
				b._slam_windup_t = 0.0
				if who.hurt > 0.0:
					hit += 1
				if (who.hurt > 0.0) != lit:
					wrong.append("%d deg: lit %s, hurt %.0f" % [deg, lit, who.hurt])
			_check(wrong.is_empty(), "%d ways, %s: what is lit is what is hit" % [n, blow], ", ".join(wrong.slice(0, 4)))
			var share := hit / 72.0
			var most: float = {"smash": {0: 0.25, 8: 0.12, 4: 0.16, 2: 0.4}, "slam": {0: 1.0, 8: 0.75, 4: 0.55, 2: 0.4}}[blow][n]
			_check(hit > 0 and share <= most, "  %d %% of the floor round it" % roundi(share * 100.0))
	b.queue_free()
	who.remove_from_group("player")
	GameState.unregister_player(who) if GameState.has_method("unregister_player") else null
	who.queue_free()
	await _ticks(2)

func _face() -> void:
	var who := Dummy.new()
	add_child(who)
	var b := _boss(who)
	await _ticks(2)
	for n: int in [8, 4, 2]:
		b.ways = n
		var yaws := {}
		var snaps := [0]
		var count := func() -> void: snaps[0] += 1
		b.turned.connect(count)
		for i in 720: # once round it
			var a := TAU * i / 720.0
			who.global_position = Vector3(-sin(a), 0, -cos(a)) * 9.0
			b._face_target(1.0 / 60.0)
			yaws[roundi(rad_to_deg(b.rotation.y)) % 360 if roundi(rad_to_deg(b.rotation.y)) != -180 else 180] = true
		b.turned.disconnect(count)
		_check(yaws.size() == n, "%d ways: it faces that many while somebody walks round it" % n, str(yaws.keys()))
		_check(snaps[0] <= n + 1, "  and does not flicker between two", "%d turns" % snaps[0])
	b.ways = 8
	var turns := [0]
	var tick := func() -> void: turns[0] += 1
	b.turned.connect(tick)
	for i in 120: # somebody trembles where two of its ways meet
		var a := PI / 8.0 + (0.03 if i % 2 == 0 else -0.03)
		who.global_position = Vector3(-sin(a), 0, -cos(a)) * 9.0
		b._face_target(1.0 / 60.0)
	b.turned.disconnect(tick)
	_check(turns[0] <= 1, "and holds still for somebody between two of them", "%d turns" % turns[0])
	b.ways = 2
	var line := b.rounded(0.3)
	b._do_smash()
	_check(absf(absf(angle_difference(line, b.rounded(0.3))) - PI * 0.5) < 0.01, "with two ways a blow turns the line by 90 degrees")
	b.ways = 4
	b.rotation.y = 0.0
	b._begin_smash()
	who.global_position = Vector3(9, 0, 0)
	b._face_target(1.0 / 60.0)
	_check(absf(b.rotation.y) < 0.01, "it does not turn while a blow is on its way")
	b._smash_windup_t = 0.0
	b._face_target(1.0 / 60.0)
	b.velocity = Vector3.ZERO
	who.global_position = Vector3(12, 0, 4)
	b._charge(0.1)
	_check(b.velocity.x > 0.5 and absf(b.velocity.z) < 0.01, "and charges along its way", str(b.velocity.snappedf(0.1)))
	b.ways = 0
	who.global_position = Vector3(-5, 0, -9)
	var before := b.rotation.y
	b._face_target(1.0 / 60.0)
	_check(absf(angle_difference(before, b.rotation.y)) < 0.1 and b.rotation.y != before, "with all its bits it turns as it did")
	b.queue_free()
	who.queue_free()
	await _ticks(2)

# ---------- the ladle ----------

func _player(at: Vector3) -> CharacterBody3D:
	var p: CharacterBody3D = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(p)
	p.global_position = at
	p.set_physics_process(false)
	p.hp.max_health = 1000000.0
	p.hp.current_health = 1000000.0
	return p

func _crane() -> LadleCrane:
	var c := LadleCrane.new()
	c.span_x = Vector2(-20, 20)
	c.span_z = Vector2(-20, 20)
	c.height = 10.9
	c.first_pour = 999.0
	add_child(c)
	return c

func _ladle() -> void:
	var p := _player(Vector3(0, 0, 6))
	var c := _crane()
	var bot: EnemyBase = (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate()
	add_child(bot)
	bot.global_position = Vector3(0.5, 0.1, 6.4)
	bot.set_physics_process(false)
	await _ticks(3) # its own numbers come a tick late
	bot.hp.max_health = 500.0
	bot.hp.current_health = 500.0
	await _until(func() -> bool: return _flat(c.ladle_position(), p.global_position) < 0.3, 8.0)
	var pours: Array[Vector3] = []
	c.poured.connect(func(at: Vector3) -> void: pours.append(at))
	# A shot of the player's, from where they stand.
	var from := Vector3(-9, 1.6, 0)
	var q := PhysicsRayQueryParameters3D.create(from, c.ladle_position() + Vector3.DOWN * 0.5, 1 | 4)
	var hit := HitShell.ray(get_world_3d().direct_space_state, q)
	_check(not hit.is_empty() and hit["collider"].is_in_group("shot_panel"), "a shot meets the ladle")
	(hit["collider"].get_node("Damageable") as Damageable).apply_damage(20.0, p)
	_check(await _until(func() -> bool: return pours.size() == 1, 0.6), "and it pours at once")
	_check(not pours.is_empty() and _flat(pours[0], p.global_position) < 0.5 and not get_tree().get_nodes_in_group("ladle_pool").is_empty(), "where it hangs")
	_check(is_equal_approx(bot.hp.current_health, 500.0 - LadleCrane.SPLASH) or bot.hp.current_health < 500.0 - LadleCrane.SPLASH * 0.5, "on the robot under it", "%.0f of 500" % bot.hp.current_health)
	c.tip(p)
	await _ticks(60)
	_check(pours.size() == 1 and not c.is_full(), "empty it does not pour")
	await _ticks(int(LadleCrane.REFILL * 60.0))
	c.tip(null)
	var had := bot.hp.current_health
	await _ticks(40)
	_check(pours.size() == 2, "it is full again after %.0f s" % LadleCrane.REFILL)
	_check(bot.hp.current_health == had, "one that no player tipped splashes no robot")
	var up := c.ladle_position().y
	c.hoist = true
	await _ticks(60)
	_check(c.ladle_position().y > 10.0 and up < 7.5, "it can go up over something 10 m tall", "%.1f to %.1f m" % [up, c.ladle_position().y])
	bot.queue_free()
	c.queue_free()
	p.queue_free()
	for pool in get_tree().get_nodes_in_group("ladle_pool"):
		pool.queue_free()
	await _ticks(3)

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# ---------- fewer bits ----------

func _pool(at: Vector3) -> LavaHazard:
	var pool := LavaHazard.new()
	pool.size = Vector2(4.5, 4.5)
	pool.shore = false
	pool.add_to_group("ladle_pool")
	add_child(pool)
	pool.global_position = at
	return pool

func _shown(b: EnemySmasher) -> int:
	var n := 0
	for m in b.find_children("Cubes*", "MultiMeshInstance3D", true, false):
		if m.visible:
			n += m.multimesh.instance_count
	return n

func _casts() -> void:
	var p := _player(Vector3(0, 0, 40))
	var q := FewerBits.new()
	add_child(q)
	var b: EnemySmasher = SMASHER.instantiate()
	add_child(b)
	b.global_position = Vector3.ZERO
	var casts: Array[int] = []
	q.cast_down.connect(func(n: int) -> void: casts.append(n))
	_check(await _until(func() -> bool: return q.boss == b, 4.0), "it finds BEHEMOTH")
	await _until(func() -> bool: return not b.hp.invulnerable, 4.0)
	b.target = p
	_check(is_equal_approx(b.hp.soak, 0.22) and b.ways == 0 and _shown(b) == 0, "with all its bits a fifth of a hit goes through, and it looks as it always did")
	b.driver = self # it stays where it is put
	b.global_position = Vector3(12, 0, 0)
	var pool := _pool(Vector3(20, 0, 0))
	await _ticks(20)
	_check(q.at == 0 and is_instance_valid(pool), "8 m from a pool nothing happens")
	var cubes: Array[int] = []
	var names: Array[String] = []
	var cds: Array[float] = []
	for n in [1, 2, 3]:
		var hp := b.hp.current_health
		cds.append(b._cd_mult())
		if not is_instance_valid(pool) or pool.is_queued_for_deletion():
			pool = _pool(b.global_position + Vector3(2, 0, 1))
		else:
			b.global_position = pool.global_position + Vector3(1, 0, 0)
		b.driver = null
		await _ticks(3)
		_check(b.driver == q and b.base_owns_tick() and b.hp.soak == FewerBits.MOLTEN_SOAK and get_tree().get_nodes_in_group("ladle_pool").is_empty(), "%s: it takes the pool up and is out of it" % FewerBits.CASTS[n]["bits"], "%s, soak %.2f, %d pools" % [b.base_owns_tick(), b.hp.soak, get_tree().get_nodes_in_group("ladle_pool").size()])
		_check(absf((hp - b.hp.current_health) / b.hp.max_health - FewerBits.LOSES) < 0.01, "  for a tenth of its health", "%.3f" % ((hp - b.hp.current_health) / b.hp.max_health))
		await _until(func() -> bool: return q._molten <= 0.0, 3.0)
		_check(casts == (range(1, n + 1) as Array) or casts.size() == n, "  once", str(casts))
		_check(b.driver == null, "  and then its legs are its own")
		b.driver = self
		_check(b.ways == int(FewerBits.CASTS[n]["ways"]) and is_equal_approx(b.hp.soak, float(FewerBits.CASTS[n]["soak"])), "  %d ways, %.2f of a hit" % [b.ways, b.hp.soak])
		cubes.append(_shown(b))
		names.append(b.boss_name)
		_check((b.get_node("Model").find_child("Body", true, false) as MeshInstance3D).layers == 0, "  in cubes", str(cubes[-1]))
		var again := _pool(b.global_position)
		await _ticks(30)
		_check(q.at == n and is_instance_valid(again), "  right after it wades through the next")
		again.free()
		await _ticks(int(FewerBits.RESTS * 60.0))
	cds.append(b._cd_mult())
	_check(cubes[0] > 900 and cubes[0] < 4000 and cubes[1] < cubes[0] * 0.35 and cubes[2] < cubes[1] * 0.4 and cubes[2] >= 8, "fewer and larger each time", str(cubes))
	_check(cds[3] < cds[2] and cds[2] < cds[1] and cds[1] < cds[0], "and quicker each time", str(cds))
	_check(names == (["BEHEMOTH · INT8", "BEHE · INT4", "B · 1 BIT"] as Array[String]), "with less of a name", str(names))
	var said: Array[String] = []
	for c in 4:
		said.append(FewerBits.reads(c, 9.41837, 141.2734, 1))
	_check(said[0].contains("9.41837") and said[1].contains("141") and not said[1].contains(".4") and said[2].contains("8") and said[3] == "1", "and fewer digits", " / ".join(said))
	var words: Array[String] = []
	var medal := [0]
	var word := func(k: String, _p: Vector3) -> void: words.append(k)
	GameState.environmental_kill.connect(word)
	GameState.rounding_error.connect(func() -> void: medal[0] += 1)
	b.hp.apply_damage(99999.0, p, false, null, true)
	await _ticks(5)
	_check(words.has("rounded") and medal[0] == 1, "down at one bit it is a ROUNDING ERROR", str(words))
	GameState.environmental_kill.disconnect(word)
	q.queue_free()
	if is_instance_valid(b):
		b.queue_free()
	p.queue_free()
	await _ticks(30)

func drive(_r: EnemyBase, _delta: float) -> void:
	_r.velocity = Vector3.ZERO

# ---------- the level ----------

func _level() -> void:
	var lvl: Node = (load("res://scenes/levels/level_crucible.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _ticks(20)
	_check(lvl.find_children("*", "FewerBits", true, false).size() == 1, "the Crucible has it")
	var c := get_tree().get_first_node_in_group("ladle_crane") as LadleCrane
	var room := LevelBuilder.room_height(LevelDefs.get_def("crucible"))
	_check(c != null and c.height + 0.3 < room and c.height - 0.6 > FewerBits.FIT, "its crane fits between BEHEMOTH and the roof", "%.1f, roof %.1f" % [c.height if c else 0.0, room])
	LevelIds.unload(lvl)
	await _ticks(5)
