extends Node3D
## Probe: the body kits (scripts/enemies/body_kit.gd) sit where they were
## modelled, and each moves with the attack it stands for.
## (1) every enemy with a `kit`: all of the GLB's parts are mounted, each
##     within 6 cm of where it was modelled in the body frame, and all are among
##     the meshes that flash and dissolve; a severed limb takes its part along;
## (2) SNIPER: the charge runs the live barrel's rails out, cover they would
##     reach past holds them back, and it stops the shot;
## (3) WARMECH: the spades stand on the floor when the salvo starts, on a ramp
##     either way too but not in the air past a deck's edge, and fold away after
##     it; cover ahead pushes the barrels back and shells start this side of it;
## (4) HUNTER: the scythes point back at rest and ahead in the blade dash, and
##     its thrusters go out when it dies;
## (5) RAVAGER: jets burn on take-off, the ram drives down on the slam;
## (6) ROLLBACK: the reels turn one way recording and the other restoring;
## (7) REWARD MODEL: no gun; the dish turns to the robot it pays, a coin goes;
## (8) SPIDER: legs step in two alternating threes, through their full arc at
##     any speed, rear in the wind-up, curl
##     in death; the FORK BOMB, the same script without a kit, still runs;
## (9) MAULER: the gauntlets draw back and fire with the pound, and the furnace
##     doors open when it overloads.
##   godot --headless --path . --audio-driver Dummy res://tests/body_kit_probe.tscn

var ok := true
var _nav: NavigationRegion3D
var _player: CharacterBody3D
var _hurt := 0.0

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## Game seconds, whatever the frame rate: physics ticks.
func _secs(t: float) -> void:
	await _ticks(int(t * Engine.physics_ticks_per_second))

func _stage() -> void:
	_nav = NavigationRegion3D.new()
	add_child(_nav)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	mi.mesh = pm
	_nav.add_child(mi)
	_nav.add_child(_block(Vector3(80, 1, 80), Vector3(0, -0.5, 0)))
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_MESH_INSTANCES
	nm.agent_radius = 0.5
	_nav.navigation_mesh = nm
	_nav.bake_navigation_mesh()
	_player = CharacterBody3D.new()
	_player.add_to_group("player")
	_player.collision_layer = 2
	_player.collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.7
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	_player.add_child(cs)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 1.0e9
	_player.add_child(d)
	add_child(_player)
	d.damaged.connect(func(amount: float, _s: Node) -> void: _hurt += amount)

func _block(size: Vector3, at: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	sb.add_child(cs)
	sb.position = at
	return sb

## `id` at the origin facing -Z, the player `gap` m ahead of it.
func _spawn(id: String, gap: float) -> EnemyBase:
	_player.global_position = Vector3(0, 0.05, -gap)
	var e := (load("res://scenes/enemies/%s.tscn" % id) as PackedScene).instantiate() as EnemyBase
	add_child(e)
	e.global_position = Vector3(0, 0.05, 0)
	await _ticks(12)
	e.target = _player
	return e

func _kit(e: EnemyBase) -> BodyKit:
	return (e.get_node("Model") as RobotModel).body_kit

func _drop(e: Node) -> void:
	e.queue_free()
	await _ticks(3)

## Vertices of a part as drawn, in the robot's own frame.
func _verts(e: Node3D, part: String) -> PackedVector3Array:
	var mi := _kit(e as EnemyBase).part(part)
	var out := PackedVector3Array()
	var t := e.global_transform.affine_inverse() * mi.global_transform
	for s in mi.mesh.get_surface_count():
		for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			out.append(t * v)
	return out

func _run() -> void:
	_stage()
	await _ticks(10)
	await _mounting()
	await _sniper()
	await _warmech()
	await _hunter()
	await _ravager()
	await _rollback()
	await _reward()
	await _spider()
	await _mauler()
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit()

func _mounting() -> void:
	var seen := 0
	for f in DirAccess.get_files_at("res://scenes/enemies"):
		if not f.trim_suffix(".remap").ends_with(".tscn"):
			continue
		var n := (load("res://scenes/enemies/" + f.trim_suffix(".remap")) as PackedScene).instantiate()
		var model := n.get_node_or_null("Model") as RobotModel
		if model == null or model.kit == null:
			n.free()
			continue
		seen += 1
		var e := n as EnemyBase
		add_child(e)
		e.set_physics_process(false)
		e.set_process(false)
		model.set_physics_process(false)
		var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		anim.play(model.anim_idle)
		anim.seek(0.0, true)
		anim.pause()
		await _ticks(3)
		await get_tree().process_frame
		var src := model.kit.instantiate()
		var made := src.find_children("*", "MeshInstance3D", true, false)
		var missing := []
		var off := 0.0
		var dull := []
		for m: MeshInstance3D in made:
			var mi := model.body_kit.part(m.name)
			if mi == null:
				missing.append(m.name)
				continue
			if mi not in e._mesh_instances:
				dull.append(m.name)
			var want := Vector3.ZERO
			var p: Node = m
			while p != src:
				want += (p as Node3D).position
				p = p.get_parent()
			off = maxf(off, e.to_local(mi.global_position).distance_to(want))
		_check("%s: every part mounted where it was modelled" % f, missing.is_empty() and made.size() >= 6 and off < 0.06,
				"%d parts, missing %s, worst %.3f m off" % [made.size(), missing, off])
		_check("%s: the parts flash and dissolve with the body" % f, dull.is_empty(), str(dull))
		if f.begins_with("mauler"):
			var sk := model.find_child("Skeleton3D", true, false) as Skeleton3D
			sk.set_bone_pose_scale(sk.find_bone("LowerArm.L"), Vector3.ONE * 0.001)
			await _ticks(3)
			await get_tree().process_frame
			var sz := model.body_kit.part("SleeveL").global_basis.get_scale().x
			var other := model.body_kit.part("SleeveR").global_basis.get_scale().x
			_check("a severed arm takes its gauntlet along", sz < 0.02 and other > 0.9, "scale %.3f, other arm %.2f" % [sz, other])
		src.free()
		await _drop(e)
	_check("all eight kits are in use", seen == 8, "%d" % seen)

func _sniper() -> void:
	var e := await _spawn("sniper", 14.0) as EnemySniper
	for walled: bool in [false, true]:
		var wall: Node3D = null
		if walled: # between the barrels' fronts (1.0 m) and the run-out rails' (2.4 m)
			wall = _block(Vector3(6, 6, 0.1), Vector3(0, 3, -1.6))
			add_child(wall)
			await _ticks(3)
		e.set_state(EnemyBase.State.IDLE)
		e.global_position = Vector3(0, 0.05, 0)
		e.rotation = Vector3.ZERO
		e.velocity = Vector3.ZERO
		_hurt = 0.0
		e._charging = false
		e.target = _player
		e._perform_attack()
		var live := "RailL" if e._barrel_i == 0 else "RailR"
		var idle := "RailR" if e._barrel_i == 0 else "RailL"
		var out := 0.0
		var still := 0.0
		var tip := 0.0
		if walled:
			await _secs(0.5) # it has seen the wall by now
		for i in int(e.charge_time * 60.0) + 30:
			await _ticks(1)
			if walled and e._charging: # the shot's own recoil clip throws the stock guns past it
				for rail: String in ["RailL", "RailR"]:
					for v in _verts(e, rail):
						tip = maxf(tip, -v.z)
			e.global_position = Vector3(0, e.global_position.y, 0) # hold it on its mark
			e.rotation = Vector3.ZERO
			if e._charging:
				out = maxf(out, -_kit(e).offset_of(live).z)
				still = maxf(still, absf(_kit(e).offset_of(idle).z))
		if walled:
			_check("SNIPER: cover stops the shot though the rails reach past it", _hurt == 0.0, "took %.0f" % _hurt)
			_check("SNIPER: its rails stay on its side of that cover", tip < 1.6, "reach %.2f m, the wall is at 1.55" % tip)
			wall.queue_free()
		else:
			_check("SNIPER: the charge runs the live barrel's rails out", out > 0.5 and still < 0.1, "live %.2f m, other %.2f m" % [out, still])
			_check("SNIPER: the shot lands in the open", _hurt > 0.0, "took %.0f" % _hurt)
		await _secs(0.8)
	await _drop(e)

func _warmech() -> void:
	var shells: Array[Vector3] = []
	var on_added := func(n: Node) -> void:
		if n.scene_file_path.ends_with("projectile_warmech.tscn"):
			(func() -> void:
				if is_instance_valid(n):
					shells.append((n as Node3D).global_position)).call_deferred()
	get_tree().node_added.connect(on_added)
	for walled: bool in [false, true]:
		var e := await _spawn("warmech", 26.0) as EnemyWarmech
		var up := _kit(e).angle_of("SpadeL")
		var wall: Node3D = null
		if walled: # between the cannons (1.1 m) and the kit barrels' mouths (1.95 m)
			wall = _block(Vector3(8, 8, 0.1), Vector3(0, 4, -1.6))
			add_child(wall)
			await _secs(0.5)
		# For how long at a stretch the mouths are in the wall. The robot looks for one
		# every WALL_LOOK s, and a frame that hitches (the first shell loading) moves
		# the pose on after the kit was set: 7 cm in for a moment, on 1 run in 6.
		var mouth := 0.0
		var stretch := 0.0
		var longest := 0.0
		shells.clear()
		e._perform_attack()
		var sole := 99.0
		for i in 240:
			await _ticks(1)
			e.global_position = Vector3(0, e.global_position.y, 0)
			e.rotation = Vector3.ZERO
			if walled:
				var now := 0.0
				for v in _verts(e, "BarrelL") + _verts(e, "BarrelR"):
					now = maxf(now, -v.z)
				mouth = maxf(mouth, now)
				stretch = stretch + 1.0 / Engine.physics_ticks_per_second if now >= 1.6 else 0.0
				longest = maxf(longest, stretch)
			if not shells.is_empty():
				break
		if walled:
			_check("WARMECH: its barrels stay on its side of that cover", longest <= 0.2, "reach %.2f m, the wall is at 1.55, past it for %.2f s" % [mouth, longest])
			_check("WARMECH: no shell starts beyond cover", not shells.is_empty() and shells[0].z > -1.6, str(shells))
			wall.queue_free()
			await _drop(e)
			continue
		var worst := 0.0
		for s: String in ["SpadeFootL", "SpadeFootR"]:
			sole = 99.0
			for v in _verts(e, s):
				sole = minf(sole, v.y)
			worst = maxf(worst, absf(sole + 0.12)) # the spikes sink 0.21 m
		_check("WARMECH: both spades are dug in when it fires", worst < 0.25, "spikes end %.2f m from the floor" % sole)
		_check("WARMECH: a shell leaves the barrel's mouth", not shells.is_empty() and shells[0].z < -1.6, str(shells))
		e.target = null
		e._salvo_left = 0
		e.set_state(EnemyBase.State.IDLE)
		await _secs(2.0)
		_check("WARMECH: the spades fold away after the salvo", up < 0.01 and _kit(e).angle_of("SpadeL") < 0.05, "%.2f rad" % _kit(e).angle_of("SpadeL"))
		await _drop(e)
	get_tree().node_added.disconnect(on_added)
	await _spades()

## The spades find the floor behind the body, whatever is under its feet.
func _spades() -> void:
	for deg: float in [18.0, -18.0]: # + rises behind it, - falls away
		var ramp := _block(Vector3(8, 1, 14), Vector3.ZERO)
		ramp.rotation.x = -deg_to_rad(deg)
		ramp.position = Vector3(0, 6, 0) - ramp.basis.y * 0.5
		add_child(ramp)
		var e := await _dig_in(Vector3(0, 6.3, 0))
		var worst := 0.0
		var off := 0.0
		for s: String in ["SpadeFootL", "SpadeFootR"]:
			var sole := 99.0
			for v in _verts(e, s):
				var w := e.global_transform * v
				sole = minf(sole, w.y - (6.0 + w.z * tan(deg_to_rad(deg))))
			off = sole if absf(sole + 0.12) > worst else off
			worst = maxf(worst, absf(sole + 0.12))
		_check("WARMECH: the spades stand on a ramp that %s behind it" % ("rises" if deg > 0.0 else "falls"), worst < 0.25, "spikes end %.2f m from it" % off)
		ramp.queue_free()
		await _drop(e)
	var deck := _block(Vector3(8, 1, 6), Vector3(0, 5.5, -2.2)) # ends 0.8 m behind it
	add_child(deck)
	var on_edge := await _dig_in(Vector3(0, 6.05, 0))
	var hang := maxf(_kit(on_edge).offset_of("SpadeFootL").y, _kit(on_edge).offset_of("SpadeFootR").y)
	_check("WARMECH: with the deck's edge at its back no foot runs out into the air", hang < 0.05, "%.2f m" % hang)
	deck.queue_free()
	await _drop(on_edge)

## A WARMECH at `at`, facing -Z, held in its charge with the spades down.
func _dig_in(at: Vector3) -> EnemyWarmech:
	var e := await _spawn("warmech", 26.0) as EnemyWarmech
	e.global_position = at
	e._perform_attack()
	e._windup_t = 60.0
	e._tell = 60.0
	for i in 90:
		await _ticks(1)
		e.global_position = Vector3(0, e.global_position.y, 0)
		e.rotation = Vector3.ZERO
	return e

func _hunter() -> void:
	var e := await _spawn("hunter", 12.0) as EnemyHunter
	var rear := -99.0
	for v in _verts(e, "ScytheL"):
		rear = maxf(rear, v.z)
	e._dash_cd = 0.0
	e.set_state(EnemyBase.State.ATTACK)
	var ahead := 99.0
	var flame := false
	for i in 150:
		await _ticks(1)
		if e._lunge_time > 0.0:
			flame = flame or _kit(e).part("FlameL").visible
			for v in _verts(e, "ScytheL"):
				ahead = minf(ahead, v.z)
	_check("HUNTER: the scythes lie back at rest and point ahead in the dash", rear > 1.2 and ahead < -1.5,
			"rest %.2f m behind, dash %.2f m ahead" % [rear, -ahead])
	e._lunge_time = 0.4
	await _ticks(6)
	var lit := _kit(e).part("FlameL").visible
	e.hp.apply_damage(1.0e6, null)
	await _ticks(6)
	_check("HUNTER: the thrusters burn in the dash and go out when it dies", flame and lit and not _kit(e).part("FlameL").visible)
	await _drop(e)

func _ravager() -> void:
	var e := await _spawn("ravager", 70.0) as EnemyRavager # out of its sight
	_check("RAVAGER: the jets are out at rest", not _kit(e).part("BlastL").visible)
	_player.global_position = Vector3(0, 0.05, -12)
	e._begin_windup()
	var burn := false
	var cocked := 0.0
	var drive := 0.0
	for i in 60 * 4:
		await _ticks(1)
		if e._leaping:
			burn = burn or _kit(e).part("BlastL").scale.x > 0.6
			cocked = maxf(cocked, _kit(e).offset_of("Ram").y)
		drive = minf(drive, _kit(e).offset_of("Ram").y)
		if drive < -0.4:
			break
	_check("RAVAGER: the jets burn on take-off", burn)
	_check("RAVAGER: the ram cocks in the air and drives down on the slam", cocked > 0.1 and drive < -0.4, "+%.2f m, %.2f m" % [cocked, drive])
	await _drop(e)

func _rollback() -> void:
	var e := await _spawn("rollback", 14.0) as EnemyRollback
	e.set_physics_process(false)
	var turns := []
	for back: bool in [false, true]:
		e.channeling = back
		await _secs(0.6)
		await get_tree().process_frame # before anybody's _process
		var t0 := e._reel_a
		var b0 := _kit(e).part("ReelL").basis
		var dt := get_process_delta_time()
		await get_tree().process_frame
		# signed turn about the reel's own axle in one frame, per second: no two frames are as long
		var d := (_kit(e).part("ReelL").basis * b0.inverse()).get_rotation_quaternion()
		turns.append(d.get_axis().z * d.get_angle() / dt if t0 != e._reel_a else 0.0)
	_check("ROLLBACK: the reels record one way and rewind the other, faster", turns[0] > 0.0 and turns[1] < 0.0 and absf(turns[1]) > turns[0] * 4.0, str(turns))
	e.channeling = false
	await _drop(e)

func _reward() -> void:
	var e := await _spawn("reward", 14.0) as EnemyReward
	var sk := e.find_child("Skeleton3D", true, false) as Skeleton3D
	var gone := false
	for i in 5: # the modifier's pose stands only while the frame is drawn
		await sk.skeleton_updated
		gone = gone or sk.get_bone_global_pose(sk.find_bone("Gun")).basis.get_scale().x < 0.01 * sk.get_bone_global_pose(sk.find_bone("Head")).basis.get_scale().x
	_check("REWARD MODEL: the gun it never fired is folded away", gone)
	var paid := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
	add_child(paid)
	paid.global_position = Vector3(7, 0.05, 2)
	await _ticks(3)
	e.set_physics_process(false)
	paid.set_physics_process(false)
	e.velocity = Vector3.ZERO # or it hangs there banked into the turn it was in, and the dish with it
	e._on_player_hurt(5.0, paid)
	var spent := false
	var to := (paid.global_position + Vector3.UP - e.global_position).normalized()
	var miss := 180.0
	for i in 24: # it turns with the drawn frames, and away again once it has paid
		await _ticks(1)
		spent = spent or not _kit(e).part("Coin0").visible or _kit(e).part("Coin0").scale.x < 0.5
		miss = minf(miss, rad_to_deg((-_kit(e).part("Dish").global_basis.z.normalized()).angle_to(to)))
	_check("REWARD MODEL: the dish turns to the robot it pays", miss < 15.0, "%.0f deg off" % miss)
	_check("REWARD MODEL: the payment spends a coin", spent)
	await _drop(paid)
	await _drop(e)

func _spider() -> void:
	var e := await _spawn("spider", 70.0) as EnemySpider # out of its sight
	e.set_physics_process(false)
	e._frozen = false
	e.velocity = Vector3(0, 0, -6)
	var top := [0.0, 0.0]
	var both := 0.0
	for i in 60:
		await _ticks(1)
		var a: float = e._leg_lift[0] # front left
		var b: float = e._leg_lift[1] # front right: the other three
		top[0] = maxf(top[0], a)
		top[1] = maxf(top[1], b)
		both = maxf(both, minf(a, b))
	_check("SPIDER: the legs step in turn", top[0] > 0.2 and top[1] > 0.2 and both < 0.2, "lifts %.2f %.2f, together %.2f" % [top[0], top[1], both])
	for speed: float in [4.0, 11.0]: # a stalk and its top speed
		e.velocity = Vector3(0, 0, -speed)
		await _secs(0.4)
		var arc := 0.0
		for i in 60:
			await _ticks(1)
			arc = maxf(arc, absf(e._leg_yaw[2]))
		_check("SPIDER: the legs swing their full arc at %.0f m/s" % speed, arc > EnemySpider.LEG_SWING * 0.8, "%.2f of %.2f rad" % [arc, EnemySpider.LEG_SWING])
	e.velocity = Vector3.ZERO
	e._windup = 5.0
	await _secs(0.5)
	var toe := -99.0
	for v in _verts(e, "Leg0"):
		toe = maxf(toe, -v.z)
	_check("SPIDER: the front pair rears in the wind-up", _kit(e).angle_of("Leg0") > 0.8 and _kit(e).angle_of("Leg4") < 0.3 and toe > 1.2,
			"front %.2f rad, back %.2f rad, reach %.2f m" % [_kit(e).angle_of("Leg0"), _kit(e).angle_of("Leg4"), toe])
	e._windup = 0.0
	e.hp.apply_damage(1.0e6, null)
	await _secs(0.5)
	_check("SPIDER: the legs curl under when it dies", is_instance_valid(e) and e._leg_lift[0] < -0.7 and e._leg_lift[5] < -0.7)
	if is_instance_valid(e):
		await _drop(e)
	var fork := await _spawn("forkbomb", 8.0)
	await _secs(0.4)
	_check("FORK BOMB: the same script runs without a kit", _kit(fork) == null and is_instance_valid(fork))
	await _drop(fork)

func _mauler() -> void:
	var e := await _spawn("mauler", 2.0) as EnemyMauler
	var axis: Vector3 = EnemyMauler.RAM_AXIS["L"]
	e.set_state(EnemyBase.State.ATTACK)
	e._perform_attack()
	var lo := 0.0
	var hi := 0.0
	for i in 150:
		await _ticks(1)
		var at := _kit(e).offset_of("RamL").dot(axis)
		if e.pound == EnemyMauler.Pound.WINDUP and hi < 0.05:
			lo = minf(lo, at)
		hi = maxf(hi, at)
	_check("MAULER: the gauntlets draw back, then fire with the pound", lo < -0.06 and hi > 0.3, "%.2f m back, %.2f m out" % [lo, hi])
	_player.global_position = Vector3(0, 0.05, -30)
	_check("MAULER: the furnace is shut while it is whole", _kit(e).angle_of("FlapL") < 0.05)
	e.hp.apply_damage(e.hp.max_health * 0.9, null)
	await _secs(0.7)
	_check("MAULER: the furnace doors open when it overloads", e._overloading and _kit(e).angle_of("FlapL") > 1.5, "%.2f rad" % _kit(e).angle_of("FlapL"))
	await _drop(e)
