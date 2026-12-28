extends Node3D
## TEXT TO ROBOT (TextToRobot, GameState._event_prompt) on a baked floor with a real player: it
## finds a place with air for a giant and none without; the noise of each kind has the shape of
## that robot; a shot turns a word, a burst turns it once; the engineer types it back, blinks
## before that, has one last try before a word is set, and is silent when shot enough; words
## are set in the order size, kind, stuff, mood and stay so; what comes out has the size, the
## health, the skin and the mood the prompt says; a sleeper sleeps until somebody comes or hits
## it, a friend fights for the player; glass cuts; what it pays; and nothing stays held.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/text_to_robot_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _t: TextToRobot
var _great := 0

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

func _slab(on: Node, size: Vector3, at: Vector3) -> StaticBody3D:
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
	return body

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_p.look_at(Vector3(0, at.y, 0))
	_hp.current_health = _hp.max_health

## A new prompt 12 m in front of the player, its first step just made.
func _fresh() -> void:
	for g in ["text_to_robot", "enemy", "hijacked", "pickup"]:
		for x in get_tree().get_nodes_in_group(g):
			x.remove_from_group(g)
			x.queue_free()
	if is_instance_valid(_t):
		_t.queue_free()
	await _frames(3)
	_put(Vector3(0, 0.1, 12))
	_t = TextToRobot.new()
	_t.side = Vector3.RIGHT
	add_child(_t)
	await _until(func() -> bool: return _t.ph == TextToRobot.Ph.SAMPLE, 4.0)

## Lets the prompt say this, the engineer silent, and has it made.
func _made(size: int, stuff: int, kind: int, mood: int) -> EnemyBase:
	await _fresh()
	_t.writer.quiet = 1000.0
	var want := [size, stuff, kind, mood]
	for i in 4:
		_t.words[i].put(want[i])
	_t._t = 1000.0
	await _until(func() -> bool: return _t.ph == TextToRobot.Ph.LIVE, 3.0)
	await _frames(2)
	return _t.robot

func _hit(n: Node, amount := 10.0) -> void:
	(n.get_node("Damageable") as Damageable).apply_damage(amount, _p)

# ---------- the place ----------

func _place() -> void:
	print("the place")
	var world := get_world_3d()
	var where := TextToRobot.find(world, Vector3(0, 0, 12))
	_check(not where.is_empty() and float(where["high"]) > 6.0, "there is room under the sky", str(where))
	var roof := _slab(self, Vector3(60, 0.4, 60), Vector3(0, 5.2, 0))
	await _frames(3)
	_check(TextToRobot.find(world, Vector3(0, 0, 12)).is_empty(), "none under a roof at 5 m")
	roof.position.y = 6.6
	await _frames(3)
	where = TextToRobot.find(world, Vector3(0, 0, 12))
	_check(not where.is_empty() and float(where["high"]) < 5.7, "at 6.4 m there is, and the words hang lower", str(where))
	roof.free()
	var wall := _slab(self, Vector3(0.4, 9, 60), Vector3(4.2, 4.5, 0))
	await _frames(3)
	var near := INF
	var found := 0
	for k in 40: # it begins in another direction each time
		where = TextToRobot.find(world, Vector3(0, 0, 12))
		if not where.is_empty():
			found += 1
			near = minf(near, 4.0 - (where["at"] as Vector3).x)
	_check(found > 30 and near >= TextToRobot.HALF, "beside a wall the whole prompt stays out of it", "%d of 40, %.1f m off at least" % [found, near])
	wall.free()
	await _frames(3)
	GameState.difficulty = 1
	_put(Vector3(0, 0.1, 12))
	_t = GameState._event_prompt()
	_check(_t != null and GameState._event_prompt() == null, "the event begins, and never a second one")

# ---------- the prompt ----------

func _words() -> void:
	print("the prompt")
	await _fresh()
	for k in 3:
		var seats := _t.seats[k]
		if seats.is_empty():
			_check(false, "%s has a skin to take specks from" % TextToRobot.KINDS[k])
			continue
		var box := AABB(seats[0], Vector3.ZERO)
		for v in seats:
			box = box.expand(v)
		var kin: EnemyBase = (load(LevelBuilder.ENEMY_SCENES[TextToRobot.KINDS[k]]) as PackedScene).instantiate()
		var body := (kin.get_node("CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D
		var tall := body.height if body else 1.0
		_check(seats.size() == TextToRobot.SPECKS and box.size.y > tall * 0.6 and box.size.y < tall * 1.6 and absf(box.position.y) < 0.6,
				"the noise has the shape of a %s in it" % TextToRobot.KINDS[k], "%d specks, %.1f m tall, its body is %.1f" % [seats.size(), box.size.y, tall])
		kin.free()
	_check(_t._clouds[0].visible and not _t._clouds[1].visible, "and shows the one the prompt says")
	var cam: Camera3D = _p.camera
	var w := _t.words[TextToRobot.KIND]
	var ray := HitShell.ray(get_world_3d().direct_space_state,
			PhysicsRayQueryParameters3D.create(cam.global_position, w.global_position + (w.global_position - cam.global_position) * 0.2, 5))
	_check(not ray.is_empty() and ray["collider"] == w, "a shot from where the player stands finds a word")
	_t.writer.quiet = 1000.0
	for i in 12: # an SMG's burst
		_hit(w)
		await _frames(1)
	_check(w.n == 1 and _t._clouds[1].visible, "a burst turns it one word on", TextToRobot.WORDS[2][w.n])
	await _frames(12)
	_hit(w)
	_check(w.n == 2, "the next shot one more")
	await _frames(14)
	_hit(w)
	_check(w.n == 0, "and round it goes")
	# the engineer
	_t.writer.quiet = 0.0
	_t._next = 1000.0
	var big := _t.words[TextToRobot.SIZE]
	big.put(1)
	_t._next = 0.5
	var saw := await _until(func() -> bool: return _t._at == TextToRobot.SIZE, 2.0)
	_check(saw and big.n == 1, "the engineer puts its cursor on a word first")
	var from := _t._t
	await _until(func() -> bool: return big.n == 0, 2.0)
	_check(big.n == 0 and absf(_t._t - from - TextToRobot.TELL[1]) < 0.1, "and types it back", "%.2f s later" % (_t._t - from))
	big.put(1)
	await _until(func() -> bool: return _t._at == TextToRobot.SIZE, 4.0)
	for i in 3:
		_hit(_t.writer, 40.0)
	await _frames(3)
	_check(_t.writer.quiet > 4.0 and _t._at < 0, "shot, it is silent in the middle of a word", "%.1f s" % _t.writer.quiet)
	await _frames(80)
	_check(big.n == 1, "and the word stays yours")

func _settled() -> void:
	print("when a word is set")
	await _fresh()
	var order: Array[int] = []
	var tries := [0, 0, 0, 0]
	var typed_at := [0.0, 0.0, 0.0, 0.0]
	var last := -1
	_t._next = 1000.0 # nothing but its last chances
	for i in 4:
		_t.words[i].put(1)
	while _t.ph == TextToRobot.Ph.SAMPLE:
		await get_tree().physics_frame
		for i in 4:
			if _t.words[i].fixed and not order.has(i):
				order.append(i)
				_hit(_t.words[i])
				_t._next = 1000.0
		if _t._at >= 0 and last < 0:
			tries[_t._at] += 1
		if last >= 0 and _t._at < 0:
			typed_at[last] = _t.left(last)
		last = _t._at
	_check(order == [0, 2, 1, 3], "size first, then kind, then stuff, and the mood last", str(order))
	_check(tries == [1, 1, 1, 1], "the engineer has one last try at each", str(tries))
	_check(typed_at.all(func(s: float) -> bool: return s > TextToRobot.LAST[1] - 0.25 and s < TextToRobot.LAST[1] + 0.05), "and leaves you time to answer it", str(typed_at.map(func(s: float) -> String: return "%.2f" % s)))
	_check(_t.words.all(func(w: TextToRobot.Word) -> bool: return w.n == 0), "a word that is set takes no more shots")

# ---------- what comes out ----------

func _robots() -> void:
	print("what comes out")
	var e := await _made(0, 0, 0, 0)
	var plain := 260.0
	_check(e is EnemyMech and absf(e.hp.max_health - plain * 1.8) < 1.0 and absf(e.hp.soak - 0.6) < 0.01, "GIANT TITANIUM WAR MECH", "%.0f health, %.2f of a shot" % [e.hp.max_health, e.hp.soak])
	var mi := e.get_node("Model").find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.mesh != null and m.is_visible_in_tree())[0] as MeshInstance3D
	var skin := mi.get_active_material(0) as StandardMaterial3D
	_check(skin != null and skin.metallic > 0.9, "of titanium, and whole again")
	var above := PhysicsRayQueryParameters3D.create(e.global_position + Vector3(0, 4.6, 6), e.global_position + Vector3(0, 4.6, -6), 4)
	_check(HitShell.ray(get_world_3d().direct_space_state, above).get("collider") == e, "a shot at 4.6 m finds its head")
	_check(e.driver == null and e.pace > 1.2 and e.target == _p, "ANGRY: it is after you at once")
	var score: int = GameState.score
	var kill := e.score_value
	e.hp.apply_damage(99999.0, _p, false, e.global_position, true)
	await _frames(4)
	_check(GameState.score - score >= kill + 300, "it pays for four words of the engineer's", "+%d" % (GameState.score - score))
	_check(not get_tree().has_group("text_to_robot"), "and the event is over")

	e = await _made(1, 1, 1, 1)
	_check(e is EnemyDog and e.hp.max_health < 60.0 and e.hp.soak > 2.0, "TINY CARDBOARD DOG", "%.0f health, %.1f of a shot" % [e.hp.max_health, e.hp.soak])
	var full := (load("res://scenes/enemies/dog.tscn") as PackedScene).instantiate()
	var was := ((full.get_node("CollisionShape3D") as CollisionShape3D).shape as BoxShape3D).size
	var now := ((e.get_node("CollisionShape3D") as CollisionShape3D).shape as BoxShape3D).size
	_check(now.z < was.z * 0.6, "a small target", "%.2f m long, usually %.2f" % [now.z, was.z])
	full.free()
	var at := e.global_position
	await _frames(150)
	_check(e.driver == _t and e.global_position.distance_to(at) < 0.3 and _hp.current_health == _hp.max_health, "SLEEPY: it sleeps")
	_put(e.global_position + Vector3(0, 0, 4))
	await _frames(4)
	_check(e.driver == null and e.pace < 0.7, "until somebody comes near")
	e = await _made(2, 0, 2, 1)
	await _frames(30)
	e.hp.apply_damage(5.0, _p)
	await _frames(3)
	_check(e is EnemyAndroid and e.driver == null and absf(e.hp.max_health - 110.0) < 1.0, "or hits it")

	_great = 0
	e = await _made(0, 0, 0, 2)
	_check(e.hijacked and e.driver == null, "FRIENDLY: it fights for you")
	_check(_great == 1, "a giant titanium war mech, friendly: PROMPT ENGINEER")
	e = await _made(1, 0, 0, 2)
	_check(e.hijacked and _great == 1, "a tiny one is not that")
	score = GameState.score
	kill = e.score_value
	e.hp.apply_damage(99999.0, null, false, null, true)
	await _frames(4)
	_check(e.hp.current_health <= 0.0 and GameState.score - score <= kill, "and no more than any robot's pay for losing a friend", "+%d" % (GameState.score - score))

	e = await _made(2, 2, 2, 0)
	mi = e.get_node("Model").find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.mesh != null and m.is_visible_in_tree())[0] as MeshInstance3D
	_check((mi.get_active_material(0) as StandardMaterial3D).albedo_color.a < 0.5, "GLASS: you see through it")
	_p.global_position = e.global_position + Vector3(0, 0, 2.0)
	_hp.current_health = _hp.max_health
	e.hp.apply_damage(99999.0, _p, false, e.global_position, true)
	var hurt := _hp.max_health - _hp.current_health
	_check(hurt >= 10.0, "and it cuts whoever stands at it", "%.0f" % hurt)
	e = await _made(2, 2, 2, 0)
	e.hp.apply_damage(99999.0, _p, false, e.global_position, true)
	_check(_hp.current_health == _hp.max_health, "not who shot it from 12 m")

	e = await _made(2, 1, 2, 1)
	_t.free()
	await _frames(2)
	_check(is_instance_valid(e) and is_same(e.driver, null), "a sleeper is let go when the event is taken away")

	# Lava, a fall or the end of the level takes the robot while it still forms, and then the
	# event. Whatever touches one of its meshes after that is a SCRIPT ERROR, which fails the probe.
	for event_too in [false, true]:
		await _fresh()
		_t._t = 1000.0
		await _until(func() -> bool: return _t.ph == TextToRobot.Ph.FORM, 3.0)
		await _frames(6)
		_check(_t.ph == TextToRobot.Ph.FORM and is_instance_valid(_t.robot) and not _t._swap.is_empty(), "one is forming")
		_t.robot.free()
		if event_too:
			_t.free()
			await _frames(3)
			_check(get_tree().get_nodes_in_group("text_to_robot").is_empty(), "its robot gone, the event goes as well")
		else:
			var over := [false]
			_t.ended.connect(func() -> void: over[0] = true)
			_check(await _until(func() -> bool: return over[0], 4.0), "its robot gone while it forms, the event ends")

func _ready() -> void:
	seed(5)
	GameState.difficulty = 1
	GameState._event_cd = 1.0e9
	var region := NavigationRegion3D.new()
	add_child(region)
	_slab(region, Vector3(60, 0.5, 60), Vector3(0, -0.25, 0))
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	region.navigation_mesh = nm
	region.bake_navigation_mesh(false)
	_p = PLAYER.instantiate()
	add_child(_p)
	_hp = _p.get_node("Damageable")
	GameState.set_state(GameState.State.PLAYING)
	GameState.prompt_engineered.connect(func() -> void: _great += 1)
	await _frames(20)
	await _place()
	await _words()
	await _settled()
	await _robots()
	print("RESULT %s" % ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
