extends Node3D
## Route 7 (level `convoy`), the traffic: what a hole in a sign makes the cars read, what each
## reading makes them do, and what a player can do about a taxi. In the built level, with the
## ride's own waves off and its schedule done, so the only cars are the ones a case sends.
##   godot --headless --path . --audio-driver Dummy res://tests/route7_probe.tscn [-- only=stop]

var ride: ConvoyRide
var player: Node3D
var truck: AnimatableBody3D
var fails := 0
var braked := 0 ## GameState.phantom_braking

func _ready() -> void:
	add_to_group("holds_events")
	_run.call_deferred()

func _check(what: String, ok: bool, note := "") -> void:
	if not ok:
		fails += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", what, "  (%s)" % note if note != "" else ""])

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

## True once `cond` holds; false when it has not within `s` seconds of the game.
func _until(cond: Callable, s: float) -> bool:
	var t := 0.0
	while t < s:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return false

## An empty road with the hauler at `z`, every sign a 60.
func _fresh(z: float) -> void:
	for c in ride.cars:
		c.free()
	ride.cars.clear()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for s in ride.signs:
		s.reads = 0
		s._hurt = 0.0
		s._show()
	ride._piles = {-1: Vector2(0, -99), 1: Vector2(0, -99)}
	await _put_truck(z)
	for i in 4:
		await get_tree().physics_frame
		player.global_position = Vector3(0, 1.9, z + 2.0)
		player.set("velocity", Vector3.ZERO)

## A body that syncs to physics takes no jump: the ride would write its old place back. At the
## start of a tick, when what the last one moved has been told.
func _put_truck(z: float) -> void:
	await get_tree().physics_frame
	truck.sync_to_physics = false
	truck.global_position.z = z
	truck.sync_to_physics = true

func _sign(z: float, side: int) -> RoadSign:
	for s in ride.signs:
		if s.side == side and is_equal_approx(s.global_position.z, z):
			return s
	return null

func _turn(s: RoadSign, to: String) -> void:
	while s.key() != to:
		s.hp.apply_damage(RoadSign.TOUGH, player)

func _run() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.substr(5)
	GameState.current_level_path = "res://scenes/levels/level_convoy.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _secs(1.0)
	ride = lvl.get_node("ConvoyRide")
	truck = ride.hauler()
	player = GameState.primary_player()
	(player.get_node("Damageable") as Damageable).invulnerable = true
	GameState.set_state(GameState.State.PLAYING)
	GameState.phantom_braking.connect(func() -> void: braked += 1)
	ride._wave_t = 1.0e6
	ride._t = 10.0
	for p in ride._platforms:
		p["swarmed"] = true
		p["spent"] = true
	_schedule()
	ride._traffic_i = ConvoyRide.TRAFFIC.size()
	for what: String in ["signs", "taxi", "stop", "alone", "fast", "round", "lidar", "foot", "hull"]:
		if only == "" or only == what:
			await call("_case_" + what)
	print("RESULT ", "PASS" if fails == 0 else "FAIL")
	get_tree().quit()

## Every car of the schedule comes to its first sign when the hauler has just gone under it: whoever
## looked at it on the way up has had time for it, and it is still in sight.
func _schedule() -> void:
	var bad := PackedStringArray()
	for row: Array in ConvoyRide.TRAFFIC:
		var best := -999.0
		for s in ride.signs:
			if s.side == row[1] and s.global_position.z < row[0] + ConvoyRide.BEHIND - RoboCar.READS:
				best = maxf(best, s.global_position.z)
		var secs: float = (row[0] + ConvoyRide.BEHIND - RoboCar.READS - best) / (ride.speed + RoboCar.GAIN)
		var past: float = best - (row[0] - secs * ride.speed)
		if past < 4.0 or past > 40.0:
			bad.append("%s at %.0f with the hauler %.0f m on" % [row, best, past])
	_check("each car comes to a sign the hauler has just passed", bad.is_empty(), ", ".join(bad))

func _case_signs() -> void:
	await _fresh(260.0)
	var s := _sign(226.0, -1)
	var read := []
	var on := func(k: String) -> void: read.append(k)
	s.turned.connect(on)
	_check("a new sign is a 60", s.key() == "60")
	s.hp.apply_damage(RoadSign.TOUGH * 0.6, player)
	_check("one round leaves it a 60 they are less sure of", s.key() == "60" and s._names[0].text.contains("69%"), s._names[0].text)
	s.hp.apply_damage(RoadSign.TOUGH * 0.6, player)
	for i in 3:
		s.hp.apply_damage(RoadSign.TOUGH, player)
	_check("holes make it 130, STOP, ROUNDABOUT and 60 again", read == ["130", "stop", "round", "60"], str(read))
	s.hp.apply_damage(900.0, player)
	_check("a rocket turns it once", s.key() == "130")
	s.turned.disconnect(on)
	var space := truck.get_world_3d().direct_space_state
	for from: float in [30.0, -30.0]:
		var hit := HitShell.ray(space, PhysicsRayQueryParameters3D.create(s.global_position + Vector3(4.0, -5.0, from), s.global_position, 1 | 4))
		_check("a shot from %s meets it" % ["the way up" if from > 0.0 else "behind"], hit.get("collider") == s, str(hit.get("collider")))
	s._quiet = RoadSign.RETRAIN - 0.2
	_check("it is not a 60 again before its time", s.key() == "130")
	await _until(func() -> bool: return s.key() == "60", 3.0)
	_check("left alone it is a 60 again", s.key() == "60" and s._holes.is_empty())

func _case_taxi() -> void:
	await _fresh(200.0)
	var c := ride._send(-1, "taxi", ["android"])
	var e: EnemyBase = c.crew[0]
	var there := []
	c.arrived.connect(func(x: EnemyBase) -> void: there.append(x))
	await _until(func() -> bool: return c.state == RoboCar.Is.BESIDE, 15.0)
	_check("a taxi draws up beside the hauler", c.state == RoboCar.Is.BESIDE and absf(c.at.z - truck.global_position.z - 1.4) < 1.0)
	_check("its fare sits in it and holds its fire", c.aboard() == [e] and e.driver == c)
	await _until(func() -> bool: return not there.is_empty(), 6.0)
	await _secs(0.3)
	var rel := e.global_position - truck.global_position
	_check("the fare gets out on the deck", there == [e] and absf(rel.x) < 3.2 and rel.y > 0.9 and absf(rel.z) < 7.0, str(rel))
	_check("and is its own robot from there", e.driver == null and e.hp.is_alive())
	_check("the taxi goes on, empty", c.state == RoboCar.Is.LEAVING and c.crew.is_empty())

## The whole joke: a STOP in the middle of a motorway, and a column that trusts itself.
func _case_stop() -> void:
	await _fresh(150.0)
	_turn(_sign(142.0, -1), "stop")
	var was := GameState.score
	var kinds := ["android", "gunslinger", "android", "gunslinger"]
	var cs: Array[RoboCar] = []
	var fares: Array[EnemyBase] = []
	for k: String in kinds:
		cs.append(ride._send(-1, "taxi", [k]))
		fares.append(cs[-1].crew[0])
	var hurt := fares[0].hp.current_health
	var gaps := []
	for i in 3:
		gaps.append(cs[i + 1].at.z - cs[i].at.z - RoboCar.LONG["taxi"])
	_check("a column drives bumper to bumper", gaps.all(func(g: float) -> bool: return absf(g - RoboCar.GAP) < 0.1), str(gaps))
	braked = 0
	await _until(func() -> bool: return cs[0].turned_by == "stop", 12.0)
	var from := cs[0].at.z
	var out := await _until(func() -> bool: return cs.all(func(c: RoboCar) -> bool: return is_instance_valid(c) and c.state == RoboCar.Is.WRECK), 4.0)
	_check("a STOP makes a pile of all four", out, str(cs.map(func(c: RoboCar) -> String: return RoboCar.Is.keys()[c.state] if is_instance_valid(c) else "gone")))
	_check("within a braking distance of the sign", from - cs[0].at.z < 5.0, "%.1f m" % (from - cs[0].at.z))
	_check("whoever was aboard is hurt", not is_instance_valid(fares[0]) or fares[0].hp.current_health <= hurt - RoboCar.THROWN + 0.1)
	_check("it pays, and four in a row is PHANTOM BRAKING", GameState.score > was and braked == 1, "score %d, braked %d" % [GameState.score - was, braked])
	await _secs(0.4)

func _case_alone() -> void:
	await _fresh(150.0)
	_turn(_sign(142.0, 1), "stop")
	var c := ride._send(1, "taxi", ["gunslinger"])
	var e: EnemyBase = c.crew[0]
	await _until(func() -> bool: return c.state == RoboCar.Is.STOOD, 14.0)
	var at := c.at.z
	_check("a car by itself stops at a STOP", c.state == RoboCar.Is.STOOD and c.crew.is_empty())
	await _until(func() -> bool: return not is_instance_valid(e) or at - e.global_position.z > 3.0, 2.0)
	_check("its fare does not", not is_instance_valid(e) or at - e.global_position.z > 3.0)
	await _until(func() -> bool: return at - c.at.z > 5.0, RoboCar.STAND + 3.0)
	_check("three seconds later it drives on", at - c.at.z > 5.0 and c.state == RoboCar.Is.LEAVING)

func _case_fast() -> void:
	await _fresh(250.0) # well before the toll, whose bar would stop it
	_turn(_sign(226.0, -1), "130")
	var c := ride._send(-1, "taxi", ["android"])
	var e: EnemyBase = c.crew[0]
	var there := []
	c.arrived.connect(func(x: EnemyBase) -> void: there.append(x))
	await _until(func() -> bool: return c.turned_by == "130", 12.0)
	var one := [c] # a lambda that holds the car itself complains once it is freed
	await _until(func() -> bool: return not is_instance_valid(one[0]) or truck.global_position.z - one[0].at.z > 30.0, 6.0)
	_check("at 130 a taxi goes by, its fare aboard", is_instance_valid(c) and c.state == RoboCar.Is.FLOORED and there.is_empty() and c.aboard() == [e])
	var left := await _until(func() -> bool: return not is_instance_valid(one[0]), 6.0)
	await get_tree().process_frame
	_check("and both are gone for good", left and not is_instance_valid(e) and ride.cars.is_empty(), "car gone %s, fare gone %s" % [left, not is_instance_valid(e)])

func _case_round() -> void:
	for side: int in [-1, 1]:
		await _fresh(150.0)
		_turn(_sign(142.0, side), "round")
		var cs: Array[RoboCar] = []
		for k: String in ["android", "dog", "gunslinger"]:
			cs.append(ride._send(side, "taxi", [k]))
		await _until(func() -> bool: return cs.all(func(c: RoboCar) -> bool: return is_instance_valid(c) and c._angle > 2.0), 24.0)
		var say := "the left" if side < 0 else "the right"
		_check("%s: three cars go round and none hit another" % say, cs.all(func(c: RoboCar) -> bool: return is_instance_valid(c) and c.state == RoboCar.Is.CIRCLING),
			str(cs.map(func(c: RoboCar) -> String: return RoboCar.Is.keys()[c.state] if is_instance_valid(c) else "gone")))
		if fails > 0:
			return
		var near := 99.0
		var off := 0.0
		var out := 0.0
		var t := 0.0
		while t < 3.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			for i in 3:
				off = maxf(off, absf(cs[i].at.distance_to(cs[0]._centre) - RoboCar.TURN))
				out = maxf(out, absf(cs[i].at.x))
				for j in i:
					near = minf(near, cs[i].at.distance_to(cs[j].at))
		_check("%s: a quarter of the circle apart" % say, near > 4.4, "%.1f m" % near)
		_check("%s: on the circle and on the road" % say, off < 0.3 and out < 9.0, "%.2f m off it, %.1f m out" % [off, out])
		if side > 0: # a sign that has healed does not make the next one drive into them
			var s := _sign(142.0, side)
			s.reads = 0
			var z := 142.0 + 34.0
			await _put_truck(z - ConvoyRide.BEHIND)
			await get_tree().physics_frame
			await get_tree().physics_frame
			var late := ride._send(side, "taxi", ["android"])
			var e: EnemyBase = late.crew[0]
			await _until(func() -> bool: return late.vel < 0.05, 8.0)
			_check("a car that reads 60 waits before the roundabout", late.state == RoboCar.Is.COMING and late.vel < 0.05 and cs.all(func(c: RoboCar) -> bool: return is_instance_valid(c) and c.state == RoboCar.Is.CIRCLING),
				"%s at %.1f, %.1f m/s, truck %.1f, %s" % [RoboCar.Is.keys()[late.state], late.at.z, late.vel, truck.global_position.z, cs.map(func(c: RoboCar) -> String: return RoboCar.Is.keys()[c.state] if is_instance_valid(c) else "gone")])
			ride._straggler_t = 99.0 # the ride clears away who is this far behind it
			await _until(func() -> bool: return late.crew.is_empty(), RoboCar.STUCK + 1.5)
			await _secs(1.2)
			_check("until its fare has had enough and walks", late.crew.is_empty() and is_instance_valid(e) and e.driver == null and Vector2(e.global_position.x - late.at.x, e.global_position.z - late.at.z).length() > 1.0,
				"%s, fare at %s, car at %s" % [RoboCar.Is.keys()[late.state], e.global_position if is_instance_valid(e) else "gone", late.at])
			ride._straggler_t = 0.0

func _case_lidar() -> void:
	await _fresh(250.0)
	var c := ride._send(-1, "taxi", ["gunslinger"])
	var e: EnemyBase = c.crew[0]
	await _until(func() -> bool: return c.at.z - truck.global_position.z < 14.0, 12.0)
	var eye: Vector3 = (player.get("camera") as Camera3D).global_position
	var hit := HitShell.ray(truck.get_world_3d().direct_space_state, PhysicsRayQueryParameters3D.create(eye, eye + (c.lidar.global_position - eye) * 1.05, 1 | 4))
	_check("from the deck a shot meets the lidar on its mast", hit.get("collider") == c.lidar, str(hit.get("collider")))
	(c.lidar.get_node("Damageable") as Damageable).apply_damage(RoboCar.LIDAR, player)
	await _until(func() -> bool: return c.state == RoboCar.Is.PARKED, 9.0)
	_check("blind, a taxi pulls over and stays", c.state == RoboCar.Is.PARKED and absf(absf(c.at.x) - RoboCar.SHOULDER) < 0.6, "%s at x %.1f" % [RoboCar.Is.keys()[c.state], c.at.x])
	_check("its fare is on foot", c.crew.is_empty() and is_instance_valid(e) and e.driver == null)

func _case_foot() -> void:
	await _fresh(250.0)
	var c := ride._send(1, "taxi", ["android"])
	var at := Vector3(6.6, 0.2, c.at.z - 16.0)
	var stood := false
	var near := 99.0
	var t := 0.0
	while t < 4.0:
		player.global_position = at
		player.set("velocity", Vector3.ZERO)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		near = minf(near, c.at.z - RoboCar.LONG["taxi"] * 0.5 - at.z)
		stood = stood or c.vel < 0.01
	_check("a taxi stops for a person on the road", stood and near > 1.0, "%.1f m before them" % near)
	player.global_position = Vector3(0, 1.9, truck.global_position.z + 2.0)
	await _until(func() -> bool: return c.vel > 6.0, 3.0)
	_check("and drives on when they are off it", c.vel > 6.0)

func _case_hull() -> void:
	await _fresh(250.0)
	var c := ride._send(-1, "truck", ["gunner", "android"])
	_check("a gun-truck's crew has its own mind", c.crew.size() == 2 and c.crew.all(func(e: EnemyBase) -> bool: return e.driver == null))
	await _secs(0.5)
	c.hp.apply_damage(RoboCar.HEALTH["truck"] - 1.0, player)
	_check("a truck takes %d" % int(RoboCar.HEALTH["truck"]), c.state == RoboCar.Is.COMING)
	c.hp.apply_damage(2.0, player)
	_check("and is a wreck after that", c.state == RoboCar.Is.WRECK and c.vel == 0.0 and not is_instance_valid(c.lidar) or c.lidar.is_queued_for_deletion())
	await _secs(0.3)
