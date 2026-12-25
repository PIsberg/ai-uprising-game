extends Node3D
## Probe: THE WORLD MODEL (scripts/systems/world_model.gd, giant_pointer.gd), the OVERSEER's table.
## (1) board: every solid thing of the level stands on it to scale, and nothing of the table itself;
##     each robot has a piece where it is, that follows it, says what it is up to and falls with it.
## (2) shot: what looks for a robot finds a piece first; its robot takes 1.5 times the hit, from the
##     shooter, with the gun's own matchup; the fifth one down is counted.
## (3) trust: 500 of damage and it has diverged: nothing gets through for 12 s, then all does; left
##     alone for 3 s it comes back by itself.
## (4) bomb: each kind of grenade thrown on the board falls out of the sky where it lay in it and
##     does there what it does, over more ground; one beside the board, or on a board that is lost,
##     is a grenade.
## (5) giant: whoever leans over the board stands over the horizon as tall as the scale has it, and
##     whoever walks on it treads on robots.
## (6) pointer: the OVERSEER clicks on whoever stands still, not on one who walks on or has a roof;
##     it crushes robots, can be shot while it is down, and is gone with an EMP and with the boss.
## (7) level: the table stands in Skyhold Command, the robots walk round it, and the real player
##     shoots a real robot 40 m behind a wall with a real gun, and drops a real grenade on another.
##   godot --headless --path . --audio-driver Dummy res://tests/world_model_probe.tscn [-- only=board,shot,trust,bomb,giant,pointer,level]

const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _want(part: String) -> bool:
	return _only.is_empty() or part in _only

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	for part: String in ["board", "shot", "trust", "bomb", "giant", "pointer", "level"]:
		if _want(part):
			await call("_" + part)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

# ---------- a deck of our own ----------

const WALL := Vector3(22, 1.5, -10) ## of the stage
const ROOF := Vector3(-30, 3.0, 30)

var _yard: Node3D
var player: CharacterBody3D
var model: WorldModel

func _deck() -> void:
	_yard = Node3D.new()
	add_child(_yard)
	_solid(Vector3(0, -0.5, 0), Vector3(123.2, 1, 123.2))
	_solid(WALL, Vector3(8, 3, 2))
	_solid(ROOF, Vector3(8, 0.4, 8))
	model = WorldModel.new()
	model.world = Vector2(123.2, 123.2)
	_yard.add_child(model)
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	_yard.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector3(50, 0.05, 50)
	await _ticks(8)

func _solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	b.position = at
	_yard.add_child(b)
	return b

func _clear() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_yard.queue_free()
	await _ticks(3)

func _robot(type: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(type).instantiate() as EnemyBase
	e.position = at
	_yard.add_child(e)
	await _ticks(2)
	e.set_physics_process(false)
	await _for(0.25) # it is counted
	return e

func _piece(e: EnemyBase) -> WorldModel.Piece:
	return model.pieces.get(e)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _until(what: Callable, most: float) -> bool:
	var t := 0.0
	while t < most:
		if what.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _hp(n: Node) -> float:
	return (n.get_node("Damageable") as Damageable).current_health

func _hurt(p: WorldModel.Piece, much: float, gun: WeaponData = null) -> void:
	p.hp.hit_weapon = gun
	p.hp.apply_damage(much, player)
	p.hp.hit_weapon = null

# ---------- (1) ----------

func _board() -> void:
	print("-- the board")
	await _deck()
	_check(model.boxes.size() == 2 and (model.get_node("Blocks") as MultiMeshInstance3D).multimesh.instance_count == 2, "the wall and the roof stand on it, the floor and the table do not", "(%d blocks)" % model.boxes.size())
	var t := model.boxes[0]
	var want := model.to_model(WALL)
	_check(t.origin.distance_to(want) < 0.001 and t.basis.get_scale().distance_to(Vector3(8, 3, 2) * model.k) < 0.001, "where it stands and as large as it is, 1 to 22", "(%s, %s)" % [t.origin, t.basis.get_scale()])
	_check(model.to_world(model.to_model(Vector3(7, 2, -31))).distance_to(Vector3(7, 2, -31)) < 0.001, "there and back again")
	var e := await _robot("android", Vector3(-20, 0, 8))
	var d := await _robot("drone", Vector3(10, 4, 20))
	_check(_piece(e) != null and _piece(d) != null, "each robot has a piece")
	e.global_position = Vector3(-31, 0, 4)
	await _ticks(2)
	_check(_piece(e).position.distance_to(model.to_model(e.global_position)) < 0.001, "it goes where its robot goes")
	_check(_piece(d).flies and not _piece(e).flies and _piece(d)._rod.scale.y > 0.1, "one that flies hangs over the board on a rod", "(%.2f m)" % _piece(d)._rod.scale.y)
	e.state = EnemyBase.State.IDLE
	await _ticks(2)
	var calm := _piece(e)._fig.material_override
	e.state = EnemyBase.State.CHASE
	await _ticks(2)
	_check(calm == model._figs["calm"] and _piece(e)._fig.material_override == model._figs["hunts"], "red once it hunts")
	var p := _piece(e)
	e.hp.apply_damage(9999.0, player)
	await _ticks(2)
	_check(not model.pieces.has(e) and p.collision_layer == 0, "and it falls with it")
	await _clear()

# ---------- (2) ----------

func _shot() -> void:
	print("-- a shot at a piece")
	await _deck()
	var e := await _robot("brute", Vector3(-24, 0, 18))
	var p := _piece(e)
	var eye := Vector3(1.0, 1.6, 4.0)
	var q := PhysicsRayQueryParameters3D.create(eye, eye + (p.global_position + Vector3.UP * 0.08 - eye) * 2.0, 0b101)
	_check(HitShell.ray(get_world_3d().direct_space_state, q).get("collider") == p, "what a gun looks for finds the piece")
	var who := [null]
	e.hp.damaged.connect(func(_a: float, by: Node) -> void: who[0] = by)
	e.hp.armor = 0.0
	var had := _hp(e)
	_hurt(p, 20.0)
	_check(is_equal_approx(had - _hp(e), 20.0 * WorldModel.SHOT), "its robot takes one and a half times the hit", "(%.1f for 20)" % (had - _hp(e)))
	_check(who[0] == player, "from whoever shot")
	_check(p.hp.current_health == p.hp.max_health, "and the piece none")
	var gun := WeaponData.new()
	var most := 0.0
	var least := 99.0
	for c in WeaponData.DamageClass.values():
		gun.damage_class = c
		e.hp.current_health = e.hp.max_health
		_hurt(p, 10.0, gun)
		most = maxf(most, e.hp.max_health - _hp(e))
		least = minf(least, e.hp.max_health - _hp(e))
	_check(most > least * 1.2, "with the gun's own matchup against it", "(%.1f to %.1f for 10)" % [least, most])
	var counted := [0]
	GameState.model_kill.connect(func(n: int) -> void: counted[0] = n)
	_hurt(p, 400.0)
	_check(not e.hp.is_alive() and counted[0] == 1, "one shot dead through its piece is counted", "(%d)" % counted[0])
	var f := await _robot("android", Vector3(12, 0, 30))
	f.hp.apply_damage(9999.0, player)
	await _ticks(2)
	_check(counted[0] == 1, "one shot dead the common way is not")
	await _clear()

# ---------- (3) ----------

func _trust() -> void:
	print("-- how much it believes")
	await _deck()
	var e := await _robot("brute", Vector3(-24, 0, 18))
	e.hp.max_health = 5000.0
	e.hp.current_health = 5000.0
	e.hp.armor = 0.0
	var p := _piece(e)
	_hurt(p, 100.0)
	_check(is_equal_approx(model.confidence, 1.0 - 150.0 / WorldModel.BELIEVES), "150 of damage is 150 of its 500", "(%.0f %%)" % (model.confidence * 100.0))
	await _for(2.5)
	var before := model.confidence
	await _for(2.5)
	_check(is_equal_approx(before, 1.0 - 150.0 / WorldModel.BELIEVES) and model.confidence > before, "left alone for 3 s it comes back", "(%.0f %%)" % (model.confidence * 100.0))
	for i in 12:
		_hurt(p, 100.0)
	_check(model.lost > 0.0 and 5000.0 - _hp(e) < 760.0, "it cannot be shot at for ever", "(%.0f got through)" % (5000.0 - _hp(e)))
	var had := _hp(e)
	_hurt(p, 100.0)
	_check(_hp(e) == had, "a model that is lost hurts nobody")
	var stood := p.position
	e.global_position = Vector3(20, 0, 20)
	await _ticks(3)
	_check(p.position == stood, "and no longer knows where anybody is")
	model.lost = 0.05
	await _ticks(6)
	_check(model.confidence == 1.0 and p.position != stood, "after %d s it does" % WorldModel.RESYNC)
	_hurt(p, 10.0)
	_check(_hp(e) < had, "and is trusted again")
	await _clear()

# ---------- (4) ----------

func _grenade(kind: int, at: Vector3) -> RigidBody3D:
	var g := (player.grenade_kinds[kind]["scene"] as PackedScene).instantiate() as RigidBody3D
	_yard.add_child(g)
	g.global_position = at + Vector3(0, 0.6, 0)
	g.call("throw_grenade", Vector3(0, -2, 0), player)
	return g

func _bomb() -> void:
	print("-- a grenade on the board")
	await _deck()
	var spot := Vector3(-25, 0, 20)
	var e := await _robot("brute", spot + Vector3(8, 0, 0))
	var far := await _robot("brute", spot + Vector3(21, 0, 0))
	for b: EnemyBase in [e, far]:
		b.hp.max_health = 5000.0
		b.hp.current_health = 5000.0
	var g := _grenade(0, model.to_global(model.to_model(spot)))
	_check(await _until(func() -> bool: return model.falling.size() == 1, 1.0), "thrown on the board it is in the sky")
	if model.falling.is_empty():
		await _clear()
		return
	var big := model.falling[0]["big"] as RigidBody3D
	var land: Vector3 = model.falling[0]["at"]
	_check(land.distance_to(spot) < 3.0 and big.global_position.y > 50.0, "over the place it lay in", "(%.1f m off, %.0f m up)" % [land.distance_to(spot), big.global_position.y])
	var core := big.get_node("Core") as Node3D
	_check(core.scale.x > 20.0, "as much larger as the world is", "(%.1f times)" % core.scale.x)
	_check(not g.is_physics_processing(), "and the one on the table waits for it")
	_check(is_equal_approx(model.confidence, 1.0 - WorldModel.BOMB), "it costs %d %% of its confidence" % roundi(WorldModel.BOMB * 100.0))
	await _until(func() -> bool: return model.falling.is_empty(), 5.0)
	_check(5000.0 - _hp(e) > 70.0, "it goes off among robots 8 m from it", "(%.0f)" % (5000.0 - _hp(e)))
	_check(_hp(far) == 5000.0, "and not 21 m away")
	await _ticks(2)
	_check(not is_instance_valid(g), "the one on the table is gone too")
	# The other kinds.
	for kind in range(1, player.grenade_kinds.size()):
		model.confidence = 1.0
		e.global_position = spot + Vector3(9, 0, 0) # out of reach of one that is its usual size
		var name: String = player.grenade_kinds[kind]["name"]
		var had := _hp(e)
		_grenade(kind, model.to_global(model.to_model(spot)))
		await _until(func() -> bool: return model.falling.size() == 1, 1.0)
		await _until(func() -> bool: return model.falling.is_empty(), 6.0)
		var did := ""
		if e._emp_t > 0.0:
			did += "shut down "
		if e.hijacked:
			did += "taken "
		if e.global_position.distance_to(spot) < 5.0:
			did += "pulled in "
		if _hp(e) < had:
			did += "hurt "
		_check(did != "", "%s does what it does to a robot 9 m off" % name, "(%s)" % did.strip_edges())
		e._emp_t = 0.0
	# Beside the board, and on one that is lost.
	model.confidence = 1.0
	_grenade(0, Vector3(6, 0.2, 0))
	await _for(1.7)
	_check(model.falling.is_empty() and model.confidence == 1.0, "beside the table it is a grenade")
	model._spend(1.0)
	_grenade(0, model.to_global(model.to_model(spot)))
	await _for(1.8)
	_check(model.falling.is_empty(), "and on one that is lost")
	# On the table's own place in it.
	model.lost = 0.0
	model.confidence = 1.0
	player.global_position = Vector3(0, 0.05, 3.9)
	var hale := _hp(player)
	_grenade(0, model.to_global(model.to_model(Vector3.ZERO)))
	await _until(func() -> bool: return not model.falling.is_empty() and model.falling[0]["landed"], 4.0)
	_check(_hp(player) < hale, "in the middle of the board it comes down on whoever threw it", "(%.0f)" % (hale - _hp(player)))
	await _until(func() -> bool: return model.falling.is_empty(), 4.0)
	await _clear()

# ---------- (5) ----------

func _giant() -> void:
	print("-- somebody over the horizon")
	await _deck()
	player.global_position = Vector3(30, 0.05, 30)
	await _ticks(3)
	_check(model.giants.is_empty(), "nobody at the table, nobody in the sky")
	player.global_position = Vector3(1.0, 0.05, 4.0)
	await _for(1.0)
	var big: Node3D = model.giants.get(player)
	_check(big != null and big.visible, "whoever leans over it is")
	if big == null:
		await _clear()
		return
	var tall := (big as MeshInstance3D).get_aabb().size.y * big.global_transform.basis.get_scale().y
	_check(tall > 35.0 and tall < 45.0 and absf(big.global_position.y) < 0.1, "as tall as the scale has it, on the ground", "(%.0f m)" % tall)
	_check(Vector2(big.global_position.x, big.global_position.z).distance_to(Vector2(1.0, 4.0) / model.k) < 0.5, "where the table has them", "(%.0f, %.0f)" % [big.global_position.x, big.global_position.z])
	player.global_position = Vector3(20, 0.05, 20)
	await _for(1.2)
	_check(not big.visible, "and not once they have left")
	# On the board, on foot.
	var spot := Vector3(-30, 0, 12)
	var e := await _robot("brute", spot + Vector3(2.0, 0, 0))
	var far := await _robot("brute", spot + Vector3(12.0, 0, 0))
	var had := _hp(e)
	var had_far := _hp(far)
	player.global_position = model.to_global(model.to_model(spot)) + Vector3.UP * 0.3
	player.set_physics_process(true)
	var trod := await _until(func() -> bool: return _hp(e) < had, 1.5)
	_check(trod, "a step on the board is a step on the deck", "(%.0f)" % (had - _hp(e)))
	_check(_hp(far) == had_far, "and only there")
	had = _hp(e)
	await _for(1.2)
	_check(_hp(e) == had, "standing still is not a step")
	var stood := model.to_local(player.global_position)
	_check(player.is_on_floor() and stood.y > 0.7 and stood.distance_to(model.to_model(spot)) < 0.4, "the board carries them, and the piece next to them does not push", "(%.2f m up, %.2f m from where they landed)" % [stood.y, stood.distance_to(model.to_model(spot))])
	player.set_physics_process(false)
	await _clear()

# ---------- (6) ----------

func _pointer() -> void:
	print("-- the pointer")
	await _deck()
	var hand := model.pointer
	hand.rest = 0.0
	await _for(0.5)
	_check(not hand.busy(), "without the OVERSEER nobody moves it")
	var boss := LevelBuilder.enemy_scene("overseer").instantiate() as EnemyOverseer
	boss.position = Vector3(10, 0, -30)
	_yard.add_child(boss)
	_check(await _until(func() -> bool: return not boss._arriving, 8.0), "the OVERSEER is here")
	boss.set_physics_process(false)
	boss.hp.invulnerable = false
	# Somebody who stands there.
	hand.rest = 0.0
	player.global_position = Vector3(30, 0.05, 20)
	var e := await _robot("android", Vector3(31.5, 0, 21))
	_check(await _until(func() -> bool: return hand.state == GiantPointer.Is.HAND, 6.0), "it looks for the player and finds one")
	var had := _hp(player)
	var t := Time.get_ticks_msec()
	await _until(func() -> bool: return hand.state == GiantPointer.Is.PRESSED, 3.0)
	_check(had - _hp(player) > 25.0, "who stands still is clicked on", "(%.0f)" % (had - _hp(player)))
	_check(not is_instance_valid(e) or not e.hp.is_alive(), "and so is a robot")
	_check(boss.hp.is_alive(), "but not itself")
	# While it is down.
	var b := hand._body
	var eye := Vector3(30, 1.6, 40)
	await _ticks(3)
	var q := PhysicsRayQueryParameters3D.create(eye, hand.global_position + Vector3.UP * 4.0 + Vector3(0, 0, -6), 0b101)
	_check(HitShell.ray(get_world_3d().direct_space_state, q).get("collider") == b, "what a gun looks for finds the finger")
	var its := _hp(boss)
	b.hp.apply_damage(60.0, player)
	_check(_hp(boss) < its, "and that hurts the OVERSEER", "(%.0f)" % (its - _hp(boss)))
	await _until(func() -> bool: return not hand.busy(), 6.0)
	_check(b.collision_layer == 0, "gone, there is nothing to shoot at")
	# Somebody who walks on, at a walk.
	(player.get_node("Damageable") as Damageable).current_health = 100.0
	player.global_position = Vector3(-20, 0.05, 20)
	hand.come(player, 1)
	while hand.busy():
		await get_tree().physics_frame
		if hand.state == GiantPointer.Is.HAND:
			player.global_position.x -= 4.5 * get_physics_process_delta_time()
	_check(_hp(player) == 100.0, "who walks on when it turns into a hand is not")
	# A roof.
	player.global_position = Vector3(ROOF.x, 0.05, ROOF.z)
	hand.come(player, 1)
	var up := [0.0]
	while hand.busy():
		await get_tree().physics_frame
		if hand.state == GiantPointer.Is.PRESSED:
			up[0] = hand.at.y
	_check(_hp(player) == 100.0 and up[0] > 3.0, "nor is one under a roof", "(it pressed on %.1f m)" % up[0])
	# Twice when it is hurt.
	player.global_position = Vector3(30, 0.05, 20)
	hand.come(player, 2)
	var clicks := [0]
	hand.clicked.connect(func(_at: Vector3) -> void: clicks[0] += 1)
	await _until(func() -> bool: return not hand.busy(), 12.0)
	_check(clicks[0] == 2, "a double click is two", "(%d)" % clicks[0])
	# Cut off, and dead.
	hand.come(player, 1)
	await _for(0.4)
	boss.emp_disable(3.0)
	await _ticks(3)
	_check(not hand.busy(), "an EMP on the OVERSEER and it lets go")
	boss._emp_t = 0.0
	hand.come(player, 1)
	await _for(0.4)
	boss.hp.apply_damage(99999.0, player)
	await _ticks(3)
	_check(not hand.busy(), "and with the OVERSEER it is gone for good")
	hand.rest = 0.0
	await _for(1.0)
	_check(not hand.busy(), "it does not come back")
	print("       (%d ms of wall clock from hand to click)" % (Time.get_ticks_msec() - t))
	await _clear()

# ---------- (7) ----------

func _level() -> void:
	print("-- Skyhold Command")
	var lvl := (load("res://scenes/levels/level_overseer.tscn") as PackedScene).instantiate()
	add_child(lvl)
	_yard = lvl
	await _for(1.5)
	model = WorldModel.now
	_check(model != null and model.global_position == Vector3.ZERO, "the table stands in the middle of it")
	if model == null:
		return
	player = GameState.primary_player() as CharacterBody3D
	player.set_physics_process(false)
	(player.get_node("Damageable") as Damageable).invulnerable = true
	var solids := model.boxes + model.drums
	var out := solids.filter(func(t: Transform3D) -> bool: return not model.over_table(t.origin, 0.1))
	_check(solids.size() > 40 and out.is_empty(), "with the level on it and nothing beside it", "(%d solids, %d outside)" % [solids.size(), out.size()])
	var robots := get_tree().get_nodes_in_group("enemy").filter(func(e: Node) -> bool: return e is EnemyBase)
	_check(robots.size() >= 3 and model.pieces.size() == robots.size(), "a piece for every robot", "(%d of %d)" % [model.pieces.size(), robots.size()])
	var map := lvl.find_children("*", "NavigationRegion3D", true, false)[0].get_navigation_map() as RID
	await _until(func() -> bool: return NavigationServer3D.map_get_iteration_id(map) > 0, 5.0)
	var way := NavigationServer3D.map_get_path(map, Vector3(0, 0.2, 9), Vector3(0, 0.2, -5.5), true)
	var near := 99.0
	for i in range(1, way.size()):
		var c := Geometry3D.get_closest_point_to_segment(Vector3(0, way[i].y, 0), way[i - 1], way[i])
		near = minf(near, maxf(absf(c.x), absf(c.z)))
	_check(way.size() >= 3 and near > model.size * 0.5 and way[-1].distance_to(Vector3(0, 0.2, -5.5)) < 1.5, "the robots walk round it", "(%d points, %.1f m from its middle)" % [way.size(), near])
	# A real gun, at a robot nobody can see from here.
	for e: EnemyBase in robots:
		e.set_physics_process(false)
	var e := LevelBuilder.enemy_scene("brute").instantiate() as EnemyBase
	e.position = Vector3(-4, 0, -52)
	lvl.add_child(e)
	await _ticks(2)
	e.set_physics_process(false)
	await _for(0.4)
	player.global_position = Vector3(0.6, 0.05, 3.9)
	await _ticks(2)
	var cam := get_viewport().get_camera_3d()
	var seen := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(cam.global_position, e.global_position + Vector3.UP, 1))
	_check(not seen.is_empty(), "a robot %d m off with walls between" % roundi(e.global_position.distance_to(player.global_position)))
	var wm := player.find_children("*", "WeaponManager", true, false)[0] as WeaponManager
	var gun: Weapon = wm.current
	var had := _hp(e)
	for i in 3:
		_look(cam, _piece(e).global_position + Vector3.UP * 0.07)
		await _ticks(2)
		gun.try_fire(true, true, cam, player)
		gun.try_fire(false, true, cam, player)
		await _for(0.35)
	_check(_hp(e) < had, "is hit by a shot at its piece, with a real gun", "(%.0f with 3 rounds of the %s)" % [had - _hp(e), gun.data.display_name])
	# And a real throw.
	model.confidence = 1.0
	had = _hp(e)
	player.global_position = Vector3(-0.2, 0.05, -3.9)
	_look(cam, _piece(e).global_position + Vector3.UP * 0.35)
	await _ticks(2)
	player.grenade_type = 0
	player._grenade_cd = 0.0
	player._throw_grenade()
	_check(await _until(func() -> bool: return not model.falling.is_empty(), 1.5), "a grenade thrown at the board from its rim stays on it")
	if not model.falling.is_empty():
		var at: Vector3 = model.falling[0]["at"]
		await _until(func() -> bool: return model.falling.is_empty(), 6.0)
		_check(not is_instance_valid(e) or _hp(e) < had, "and does for the robot it was meant for", "(%.0f m from it)" % at.distance_to(Vector3(-4, 0, -52)))
	LevelIds.unload(lvl)
	await _ticks(3)

func _look(cam: Camera3D, at: Vector3) -> void:
	var head := player.get_node("Head") as Node3D
	var to := at - cam.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	head.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())
