extends Node3D
## Probe: THE HOLE IN THE YARD (scripts/systems/event_horizon.gd, light_bend.gd).
## (1) bends: no hole, no bend; past one a path turns toward it, more the nearer it goes, and
##     one aimed into the black ends there. A round flies the way the light goes.
## (2) shot: a real gun hits a robot behind the hole where the lens shows it and misses along
##     the straight line; what stands on this side is shot straight; a kill round the corner
##     is a GRAVITY ASSIST, a straight one is not.
## (3) rounds: slow near it, gone without a bang in it.
## (4) sight: a robot does not see through the black.
## (5) feeds: only with somebody near, after a warning; then it drags a standing player and
##     robots in, and a crouched player stays. Between meals only what has no hold on the
##     floor moves.
## (6) falls: a stunned robot goes in and is paid for, what it carried comes out again, an
##     untouched one pays nothing; a grenade is gone; a player is bitten and thrown out.
## (7) boss: PROMETHEUS near it cannot blink and takes half as much again; over the edge it
##     loses an eighth and comes out on the far side.
## (8) end: it swells with its task and goes with the anchor, and nothing stays behind.
## (9) level: the Singularity Core has it, robots walk round it, and nothing a player needs
##     lies inside its largest ring's inner half.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/event_horizon_probe.tscn [-- only=bends,...]

const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []
var _yard: Node3D
var player: CharacterBody3D
var hole: EventHorizon

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	for part: String in ["bends", "shot", "rounds", "sight", "feeds", "falls", "boss", "end", "level"]:
		if _only.is_empty() or part in _only:
			await call("_" + part)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(s: float) -> void:
	var end := GameState.game_time() + s
	while GameState.game_time() < end:
		await get_tree().physics_frame

func _until(what: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not what.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

# ---------- a stage ----------

func _stage(at: Vector3 = Vector3(-9, 0.05, 0)) -> void:
	_yard = Node3D.new()
	add_child(_yard)
	var floor_ := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(160, 1, 160)
	cs.shape = bs
	cs.position.y = -0.5
	floor_.add_child(cs)
	_yard.add_child(floor_)
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	player.position = at
	_yard.add_child(player)
	hole = EventHorizon.new()
	hole.swells = "swelling"
	hole.dies = "holding"
	_yard.add_child(hole)
	hole._left = 1.0e6 # it feeds when the probe says so
	await _until(func() -> bool: return hole._size >= 1.0, 3.0)
	await _ticks(2)

func _strike() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_yard.queue_free()
	GameState.level_tasks.clear()
	await _for(0.3)

func _robot(kind: String, at: Vector3, still := true) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	_yard.add_child(e)
	if still:
		e.driver = self # stands where it is put
	return e

## EnemyBase.driver: it stands there.
func drive(e: EnemyBase, delta: float) -> void:
	e.velocity.x = 0.0
	e.velocity.z = 0.0
	e._apply_gravity(delta)
	e.move_and_slide()

# ---------- the parts ----------

func _bends() -> void:
	var from := Vector3(-12, 3, 0)
	LightBend.shut()
	_check(LightBend.path(from, Vector3.RIGHT, 60.0).is_empty(), "without a hole nothing bends")
	LightBend.open(Vector3(0, 3, 0), 2.0, 8.0)
	_check(LightBend.path(from, Vector3.LEFT, 60.0).is_empty(), "nor what goes away from it")
	_check(LightBend.path(Vector3(-12, 3, 8.5), Vector3.RIGHT, 60.0).is_empty(), "nor what passes outside its rim")
	var turned: Array = []
	for z: float in [2.4, 3.2, 4.5, 6.5]:
		var way := LightBend.path(Vector3(-12, 3, z), Vector3.RIGHT, 60.0)
		var last := way[way.size() - 2].direction_to(way[way.size() - 1])
		turned.append(snappedf(rad_to_deg(Vector3.RIGHT.angle_to(last)), 0.1))
		if not (last.z < 0.0 and absf(last.y) < 0.001):
			_check(false, "it turns toward the hole and no other way", str(last))
		var length := 0.0
		for i in way.size() - 1:
			length += way[i].distance_to(way[i + 1])
		if absf(length - 60.0) > 1.5:
			_check(false, "bent or not, a shot goes as far as it goes", "(%.1f of 60 m)" % length)
	_check(turned[0] > turned[1] and turned[1] > turned[2] and turned[2] > turned[3] and turned[0] > 45.0 and turned[2] > 5.0, "the nearer it goes the more it turns", str(turned))
	_check(LightBend.ends_in(LightBend.path(Vector3(-12, 3, 1.4), Vector3.RIGHT, 60.0)) and not LightBend.ends_in(LightBend.path(Vector3(-12, 3, 2.4), Vector3.RIGHT, 60.0)), "aimed at the black it ends in the black, beside it it does not")
	# A round takes the same way as a shot.
	var p := Vector3(-12, 3, 3.2)
	var v := Vector3.RIGHT * 30.0
	for i in 200:
		v = LightBend.steer(p, v, 1.0 / 60.0)
		p += v / 60.0
	var shot := LightBend.path(Vector3(-12, 3, 3.2), Vector3.RIGHT, 60.0)
	var apart := rad_to_deg(v.angle_to(shot[shot.size() - 1] - shot[shot.size() - 2]))
	_check(apart < 5.0 and is_equal_approx(v.length(), 30.0), "a round goes the way a shot goes", "(%.1f degrees apart)" % apart)
	LightBend.shut()

## The heading from `from` whose path comes nearest to `to`: all of it lies in the plane of
## the two and the hole.
func _seen_at(from: Vector3, to: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var least := INF
	var straight := from.direction_to(LightBend.at)
	var axis := straight.cross(from.direction_to(to)).normalized()
	for i in range(-600, 600):
		var dir := straight.rotated(axis, float(i) * 0.0014)
		var way := LightBend.path(from, dir, 60.0)
		if way.is_empty() or LightBend.ends_in(way):
			continue
		for k in way.size() - 1:
			var d := Geometry3D.get_closest_point_to_segment(to, way[k], way[k + 1]).distance_to(to)
			if d < least:
				least = d
				best = dir
	return best if least < 0.25 else Vector3.ZERO

func _shot() -> void:
	await _stage(Vector3(-9, 0.05, 0.4))
	player.set_physics_process(false)
	var said: Array = []
	var hear := func(kind: String, _at: Vector3) -> void: said.append(kind)
	GameState.environmental_kill.connect(hear)
	var cam := player.find_children("*", "Camera3D", true, false)[0] as Camera3D
	var gun := load("res://scenes/weapons/pistol.tscn").instantiate() as Weapon
	_yard.add_child(gun)
	await _ticks(3)
	gun.data = gun.data.duplicate()
	gun.data.spread_deg = 0.0
	hole.global_position.y = 1.6 # level with the eye: it is about the way round, not up
	await _ticks(2)
	var eye := cam.global_position
	var foe := _robot("android", Vector3(9, 0.05, 0.5))
	await _ticks(4)
	var chest := foe.global_position + Vector3.UP * 1.0
	# Straight at it is into the hole.
	_fire(gun, cam, eye.direction_to(chest))
	_check(foe.hp.current_health == foe.hp.max_health, "straight at a robot behind it is a shot into the hole")
	var dir := _seen_at(eye, chest)
	_check(dir != Vector3.ZERO, "there is a way round it")
	_fire(gun, cam, dir)
	_check(foe.hp.current_health < foe.hp.max_health, "a shot at where the lens shows the robot hits it", "(%.0f degrees off the straight line)" % rad_to_deg(dir.angle_to(eye.direction_to(chest))))
	_check(get_tree().get_node_count_in_group("bent_trace") > 0, "and leaves a bent trace")
	foe.hp.current_health = 1.0
	_fire(gun, cam, dir)
	_check(not foe.hp.is_alive() and said.count("assist") == 1, "a kill round the corner is a GRAVITY ASSIST", str(said))
	# On this side of it: where it seems to be, and no assist.
	var near := _robot("android", Vector3(-1.5, 0.05, 2.5))
	await _ticks(4)
	near.global_position = Vector3(-1.5, near.global_position.y, 2.5)
	var there := near.global_position + Vector3.UP * 1.0
	var off := INF
	var bent := LightBend.path(eye, eye.direction_to(there), 60.0)
	for i in bent.size() - 1:
		off = minf(off, Geometry3D.get_closest_point_to_segment(there, bent[i], bent[i + 1]).distance_to(there))
	near.hp.current_health = 1.0
	_fire(gun, cam, eye.direction_to(near.global_position + Vector3.UP * 1.0))
	_check(not near.hp.is_alive() and said.count("assist") == 1, "what stands on this side of it is shot straight", "(the bent way goes %.2f m past it) %s" % [off, said])
	# The Tesla's beam goes the same way, and is drawn along it.
	gun.queue_free()
	gun = load("res://scenes/weapons/tesla.tscn").instantiate() as Weapon
	_yard.add_child(gun)
	cam.global_position = Vector3(-6.0, 1.6, 0.4)
	eye = cam.global_position
	gun.global_position = eye + Vector3(0.0, -0.2, 0.2)
	foe = _robot("android", Vector3(4.5, 0.05, 0.5))
	await _ticks(4)
	foe.global_position = Vector3(4.5, foe.global_position.y, 0.5)
	await _ticks(1)
	chest = foe.global_position + Vector3.UP * 1.0
	_zap(gun, cam, eye.direction_to(chest))
	_check(foe.hp.current_health == foe.hp.max_health, "a beam straight at a robot behind it ends in the hole")
	dir = _seen_at(eye, chest)
	foe.hp.current_health = foe.hp.max_health
	_zap(gun, cam, dir)
	_check(dir != Vector3.ZERO and foe.hp.current_health < foe.hp.max_health, "at where the lens shows the robot it burns it")
	var way := LightBend.path(eye, dir, 60.0)
	var worst := 0.0
	var drawn := 0
	for m: MeshInstance3D in gun._beam.find_children("*", "MeshInstance3D", true, false):
		if m.visible and m.mesh is CylinderMesh:
			drawn += 1
			var least := INF
			for i in way.size() - 1:
				least = minf(least, Geometry3D.get_closest_point_to_segment(m.global_position, way[i], way[i + 1]).distance_to(m.global_position))
			if m.global_position.x > -3.0: # nearer the eye it comes from the muzzle
				worst = maxf(worst, least)
	_check(drawn > 3 and worst < 0.35, "and is drawn along that way", "(%d pieces, %.2f m off it at most)" % [drawn, worst])
	foe.hp.current_health = 1.0
	_zap(gun, cam, dir)
	_check(not foe.hp.is_alive() and said.count("assist") == 2, "a kill with it round the corner is one too", str(said))
	gun._beam_wanted = false
	gun._update_beam(1.0 / 60.0)
	_check(gun._beam.find_children("*", "MeshInstance3D", true, false).all(func(m: MeshInstance3D) -> bool: return not m.visible), "and nothing of it is left when the trigger is let go")
	GameState.environmental_kill.disconnect(hear)
	await _strike()

func _zap(gun: Weapon, cam: Camera3D, dir: Vector3) -> void:
	cam.look_at(cam.global_position + dir, Vector3.UP)
	gun.mag = 50
	gun._cooldown = 0.0
	gun._beam_tick = 0.0
	gun._beam_wanted = true
	gun._active_camera = cam
	gun._active_shooter = player
	gun._update_beam(1.0 / 60.0)

func _fire(gun: Weapon, cam: Camera3D, dir: Vector3) -> void:
	cam.look_at(cam.global_position + dir, Vector3.UP)
	gun._cooldown = 0.0
	gun._bloom = 0.0
	gun.mag = 10
	gun._active_shooter = player
	gun._do_hitscan(cam.global_position, dir)

func _rounds() -> void:
	await _stage(Vector3(-40, 0.05, 0))
	var took: Array = []
	for z: float in [30.0, 3.6]:
		var r := Projectile.new()
		r.collision_layer = 0
		r.collision_mask = 0
		_yard.add_child(r)
		r.global_position = Vector3(-10, EventHorizon.HIGH, z)
		r.launch(Vector3.RIGHT * 20.0, null, 10.0, 0.0, 0.0)
		var t := GameState.game_time()
		var box := [r]
		await _until(func() -> bool: return not is_instance_valid(box[0]) or box[0].global_position.x > 10.0, 6.0)
		took.append(snappedf(GameState.game_time() - t, 0.01))
		if z < 5.0:
			_check(is_instance_valid(r) and r.global_position.z < 0.0, "a round past it comes out on the other side", "(%s)" % (str(r.global_position) if is_instance_valid(r) else "gone"))
		if is_instance_valid(r):
			r.queue_free()
	_check(absf(took[0] - 1.0) < 0.1 and took[1] > took[0] + 0.2, "it hangs in the air on the way", "(%.2f s for 20 m, %.2f far from it)" % [took[1], took[0]])
	var into := Projectile.new()
	into.collision_layer = 0
	into.collision_mask = 0
	_yard.add_child(into)
	into.global_position = Vector3(-8, EventHorizon.HIGH, 0)
	into.launch(Vector3.RIGHT * 20.0, null, 10.0, 4.0, 50.0)
	var before := _yard.get_child_count() + get_child_count()
	var gone := [into]
	_check(await _until(func() -> bool: return not is_instance_valid(gone[0]), 1.5) and _yard.get_child_count() + get_child_count() <= before, "one into it is gone, without a bang")
	await _strike()

func _sight() -> void:
	await _stage(Vector3(-10, 0.05, 0))
	player.set_physics_process(false)
	hole.global_position.y = 1.6
	await _ticks(2)
	var e := _robot("android", Vector3(10, 0.05, 0))
	await _ticks(3)
	e.look_at(Vector3(-10, e.global_position.y, 0))
	_check(not e._compute_can_see(player), "a robot does not see through the black")
	e.global_position = Vector3(10, 0.05, 7)
	e.look_at(Vector3(-10, e.global_position.y, 0))
	await _ticks(2)
	_check(e._compute_can_see(player), "past it it does")
	await _strike()

func _feed_now() -> bool:
	hole._go(EventHorizon.Is.CALM, 0.0)
	return await _until(func() -> bool: return hole.phase == EventHorizon.Is.FEEDING, 5.0)

func _feeds() -> void:
	await _stage(Vector3(-60, 0.05, 0))
	var calls := []
	var note := func(p: int) -> void: calls.append([p, GameState.game_time()])
	hole.turned.connect(note)
	hole._left = 0.5
	await _for(2.0)
	_check(calls.is_empty(), "with nobody near it does not feed")
	player.global_position = Vector3(-7, 0.05, 0)
	var idle := _robot("android", Vector3(6.5, 0.05, 0))
	var held := _robot("android", Vector3(0, 0.05, 6.5))
	await _until(func() -> bool: return hole.phase == EventHorizon.Is.DRAWING, 2.0)
	held.emp_disable(0.7)
	var at := [player.global_position.x, idle.global_position.x, held.global_position.z]
	await _until(func() -> bool: return hole.phase == EventHorizon.Is.FEEDING, 5.0)
	_check(calls.size() == 2 and calls[1][1] - calls[0][1] > 2.0, "it draws breath for %.1f s first" % (calls[1][1] - calls[0][1]))
	_check(absf(player.global_position.x - at[0]) < 0.1 and absf(idle.global_position.x - at[1]) < 0.1, "until then nothing on its feet moves")
	_check(at[2] - held.global_position.z > 0.8, "a stunned robot does", "(%.1f m)" % (at[2] - held.global_position.z))
	await _for(0.5)
	_check(player.global_position.x - at[0] > 1.0 and at[1] - idle.global_position.x > 1.0, "then it drags in what stands", "(a player %.1f m, a robot %.1f m in 0.5 s)" % [player.global_position.x - at[0], at[1] - idle.global_position.x])
	_check(idle.pace < 0.8, "and near it a robot is slow", "(pace %.2f)" % idle.pace)
	# Outside its ring nothing happens, and a crouched player holds on.
	player.global_position = Vector3(-7, 0.05, 0)
	player.velocity = Vector3.ZERO
	Input.action_press("crouch")
	await _ticks(3)
	var from := player.global_position.x
	await _for(0.5)
	Input.action_release("crouch")
	_check(player.global_position.x - from < 0.7, "a crouched player holds on", "(%.1f m)" % (player.global_position.x - from))
	player.global_position = Vector3(-(hole.reach() + 0.8), 0.05, 0)
	await _for(0.3) # on its feet again
	from = player.global_position.x
	await _for(0.4)
	_check(absf(player.global_position.x - from) < 0.15, "outside the ring nobody has to", "(%.2f m)" % (player.global_position.x - from))
	_check(await _until(func() -> bool: return hole.phase == EventHorizon.Is.CALM, 6.0), "it is over after a while")
	await _strike()

func _falls() -> void:
	await _stage(Vector3(-13, 0.05, 0))
	player.set_physics_process(false)
	var paid: Array = []
	var pay := func(kind: String, _at: Vector3) -> void: paid.append(kind)
	GameState.environmental_kill.connect(pay)
	var had: Array = []
	hole.fed.connect(func(e: Node3D) -> void: had.append(e))
	var e := _robot("android", Vector3(5, 0.05, 0))
	e.drop_chance = 1.0e6
	await _ticks(3)
	var mass := hole.mass
	e.emp_disable(6.0)
	_check(await _until(func() -> bool: return had.size() == 1, 5.0), "a stunned robot falls in")
	_check(paid == ["singularity"] and not e.hp.is_alive(), "and whoever stunned it is paid", str(paid))
	await _ticks(2)
	_check(hole.eaten == 1 and hole.mass > mass and hole.reach() > EventHorizon.REACH.x + 0.1, "it grows by it", "(reach %.1f m)" % hole.reach())
	await _for(1.0)
	var drops := _yard.get_children().filter(func(n: Node) -> bool: return n is Pickup)
	_check(not drops.is_empty() and drops.all(func(d: Node3D) -> bool: return hole.flat(d.global_position) > hole.hole() + 3.0 and d.global_position.y < 0.6), "what it carried comes out again, onto the floor", str(drops.map(func(d: Node3D) -> Vector3: return d.global_position.snappedf(0.1))))
	# Dragged in on its own feet, never touched: nobody's.
	_robot("android", Vector3(4, 0.05, 0))
	await _ticks(3)
	await _feed_now()
	await _until(func() -> bool: return had.size() == 2, 6.0)
	_check(had.size() == 2 and paid.size() == 1, "one it caught by itself pays nothing", str(paid))
	hole._go(EventHorizon.Is.CALM, 1.0e6)
	var g := (load("res://scenes/weapons/grenade.tscn") as PackedScene).instantiate() as RigidBody3D
	_yard.add_child(g)
	g.global_position = Vector3(-6, 3, 0)
	g.call("throw_grenade", Vector3(3, 1, 0), player)
	g.set("fuse", 30.0)
	var thrown := [g]
	_check(await _until(func() -> bool: return not is_instance_valid(thrown[0]), 5.0), "a grenade near it falls in too")
	# A player.
	player.set_physics_process(true)
	var hp := player.get("hp") as Damageable
	var health := hp.current_health
	player.global_position = Vector3(-1.2, 0.05, 0)
	_check(await _until(func() -> bool: return hp.current_health < health, 1.0), "a player over the edge is bitten", "(%.0f)" % (health - hp.current_health))
	await _for(1.2)
	_check(hole.flat(player.global_position) > 6.0 and hp.is_alive(), "and thrown out", "(%.1f m off)" % hole.flat(player.global_position))
	_check(health - hp.current_health <= EventHorizon.BITE * 1.6, "once", "(%.0f)" % (health - hp.current_health))
	GameState.environmental_kill.disconnect(pay)
	await _strike()

func _boss() -> void:
	await _stage(Vector3(-22, 0.05, 0))
	player.set_physics_process(false)
	(player.get("hp") as Damageable).floor_health = 50.0
	var boss := _robot("titan", Vector3(6, 0.05, 0)) as EnemyTitan
	await _until(func() -> bool: return boss.visible and not boss.hp.invulnerable and boss.is_physics_processing() and boss._entrance <= 0.0, 10.0)
	boss.global_position = Vector3(6, 0.05, 0)
	boss.velocity = Vector3.ZERO
	await _ticks(3)
	boss.target = player
	boss.hp.current_health = boss.hp.max_health * 0.5
	boss._blink_cd = 0.0
	var dist := boss.global_position.distance_to(player.global_position)
	_check(not boss._try_blink(dist) and boss.hp.soak == EventHorizon.STRIPPED, "near it PROMETHEUS cannot fold space, and its armour comes off", "(soak %.1f)" % boss.hp.soak)
	boss.global_position = Vector3(22, 0.05, 0)
	await _ticks(3)
	_check(boss.hp.soak == 1.0 and boss.pace == 1.0, "away from it it is as it was")
	boss._blink_cd = 0.0
	_check(boss._try_blink(44.0), "and folds again")
	var out: Array = []
	hole.spat.connect(func(who: Node3D) -> void: out.append(who))
	boss.global_position = Vector3(1.0, 0.05, 0)
	var health := boss.hp.current_health
	await _until(func() -> bool: return not out.is_empty(), 1.0)
	_check(out == [boss] and is_equal_approx(health - boss.hp.current_health, boss.hp.max_health * EventHorizon.GULP), "over the edge it loses an eighth of itself", "(%.0f of %.0f)" % [health - boss.hp.current_health, boss.hp.max_health])
	_check(boss.hp.is_alive() and boss.global_position.x > hole.reach(), "and comes out on the far side of the player", "(x %.1f)" % boss.global_position.x)
	await _strike()

func _task(id: String, progress: float, goal: float, done: bool) -> void:
	GameState.level_tasks = GameState.level_tasks.filter(func(t: Dictionary) -> bool: return t["id"] != id)
	GameState.level_tasks.append({"id": id, "label": id, "progress": progress, "goal": goal, "done": done})

func _end() -> void:
	await _stage(Vector3(-14, 0.05, 0))
	player.set_physics_process(false)
	_task("swelling", 0.0, 45.0, false)
	_task("holding", 0.0, 1.0, false)
	await _ticks(2)
	var small := hole.reach()
	_task("swelling", 45.0, 45.0, true)
	await _ticks(2)
	_check(hole.reach() > small + 3.0 and hole.phase == EventHorizon.Is.CALM, "it swells with its task", "(%.1f m to %.1f m)" % [small, hole.reach()])
	var near := _robot("brute", Vector3(9, 0.05, 0))
	await _ticks(4)
	_check(near.pace < 1.0, "a robot in it is slow")
	var health := near.hp.current_health
	_task("holding", 1.0, 1.0, true)
	_check(await _until(func() -> bool: return not hole._lens.visible, 4.0), "with its anchor it goes")
	await _ticks(2)
	_check(not LightBend.on and near.pace == 1.0 and near.hp.current_health < health, "nothing bends, nothing is slow, and what stood round it is blown away")
	hole._go(EventHorizon.Is.GONE, 0.0)
	await _for(1.0)
	var from := near.global_position
	near.emp_disable(3.0)
	await _for(1.0)
	_check(near.global_position.distance_to(from) < 0.3, "and nothing pulls")
	_yard.remove_child(hole)
	_check(EventHorizon.now == null, "with the level it is gone")
	hole.queue_free()
	await _strike()

func _level() -> void:
	var lvl := (load("res://scenes/levels/level_titan.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(lvl)
	get_tree().current_scene = lvl
	await _for(1.5)
	var h := EventHorizon.now
	_check(h != null and h.swells == "survive" and h.dies == "anchor" and GameState.has_task("survive") and GameState.has_task("anchor"), "the Singularity Core has its singularity, and the tasks it lives by")
	if h == null:
		return
	# Robots walk round it, however large.
	var map := lvl.get_viewport().find_world_3d().navigation_map
	var worst := INF
	var paths := 0
	for i in 8:
		var a := TAU * i / 8.0
		var from := NavigationServer3D.map_get_closest_point(map, h.global_position + Vector3(cos(a) * 13.0, -2.5, sin(a) * 13.0))
		var to := NavigationServer3D.map_get_closest_point(map, h.global_position - Vector3(cos(a) * 13.0, 2.5, sin(a) * 13.0))
		var way := NavigationServer3D.map_get_path(map, from, to, true)
		if way.size() < 2:
			continue
		paths += 1
		for k in way.size() - 1:
			var c := Geometry3D.get_closest_point_to_segment(Vector3(h.global_position.x, way[k].y, h.global_position.z), way[k], way[k + 1])
			worst = minf(worst, h.flat(c))
	_check(paths >= 6 and worst > EventHorizon.HOLE.y + 0.6, "a robot's way leads round it", "(%d ways, %.1f m at the nearest)" % [paths, worst])
	var inside: Array = []
	for n in lvl.find_children("*", "", true, false):
		if (n is Pickup or n is ObjectiveCore or n.is_in_group("exit") or n is HoldConsole) and h.flat((n as Node3D).global_position) < EventHorizon.REACH.y * 0.5:
			inside.append(n.name)
	_check(inside.is_empty(), "nothing a player needs lies in the inner half of it", str(inside))
	var p := GameState.primary_player() as CharacterBody3D
	_check(h.flat(p.global_position) > EventHorizon.REACH.y + 10.0, "nobody starts near it", "(%.0f m)" % h.flat(p.global_position))
	# The way over it stays a way.
	_check(h.global_position.y + EventHorizon.HOLE.y < 7.0, "the sky-bridge passes over the black")
	get_tree().current_scene = self
	LevelIds.unload(lvl)
	await _for(0.3)
	_check(EventHorizon.now == null and not LightBend.on, "and leaving the level leaves nothing bent")
