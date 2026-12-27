extends Node3D
## The toll of Route 7 (level `convoy`): the hauler stops before it, a CAPTCHA of nine squares
## is answered with a gun, the last question is where the human is, and the ride ends at the
## interchange. In the built level, with the pursuit and the schedule off.
##   godot --headless --path . --audio-driver Dummy res://tests/route7_toll_probe.tscn

var ride: ConvoyRide
var toll: TollGate
var player: Node3D
var truck: AnimatableBody3D
var fails := 0
var refused := 0
var passed := []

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

func _until(cond: Callable, s: float) -> bool:
	var t := 0.0
	while t < s:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return false

## A body that syncs to physics takes no jump: the ride would write its old place back. At the
## start of a tick, when what the last one moved has been told.
func _put(z: float) -> void:
	await get_tree().physics_frame
	truck.sync_to_physics = false
	truck.global_position.z = z
	truck.sync_to_physics = true
	for i in 3:
		await get_tree().physics_frame
		player.global_position = Vector3(0, 1.9, z + 2.0)
		player.set("velocity", Vector3.ZERO)

## A shot at `t`, and the time until the next one counts as another.
func _shoot(t: TollGate.Tile, damage := 25.0) -> void:
	t.hp.apply_damage(damage, player)
	await _secs(TollGate.AGAIN + 0.1)

func _answer() -> void:
	for t in toll.tiles:
		if t.right:
			await _shoot(t)

func _hand_in() -> void:
	await _shoot(toll.verify)
	await _secs(TollGate.THINK)

func _sweep_cars() -> void:
	for c in ride.cars:
		c.free()
	ride.cars.clear()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()

func _run() -> void:
	GameState.current_level_path = "res://scenes/levels/level_convoy.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _secs(1.0)
	ride = lvl.get_node("ConvoyRide")
	toll = ride.toll
	truck = ride.hauler()
	player = GameState.primary_player()
	(player.get_node("Damageable") as Damageable).invulnerable = true
	GameState.set_state(GameState.State.PLAYING)
	toll.refused.connect(func() -> void: refused += 1)
	toll.passed.connect(func(n: int) -> void: passed.append(n))
	ride._wave_t = 1.0e6
	ride._t = 10.0
	ride._traffic_i = ConvoyRide.TRAFFIC.size()
	ride._toll_t = 1.0e6
	for p in ride._platforms:
		p["swarmed"] = true
		p["spent"] = true
	await _stops()
	await _asks()
	await _answers()
	await _traffic()
	await _human()
	await _home()
	print("RESULT ", "PASS" if fails == 0 else "FAIL")
	get_tree().quit()

func _stops() -> void:
	_check("three tasks, the road first", GameState.is_task_done("road") == false and toll.closed and not toll.awake)
	await _put(80.0)
	await _secs(0.5)
	_check("from 50 m it asks nothing yet", not toll.awake)
	await _until(func() -> bool: return toll.awake, 3.0)
	_check("nearer it does", toll.awake and toll.asks in RoadArt.THINGS)
	await _until(func() -> bool: return ride.hauler_speed() == 0.0, 16.0)
	var z := truck.global_position.z
	await _secs(2.0)
	_check("the hauler waits before the bar", not ride.is_rolling() and absf(z - ConvoyRide.TOLL_Z) < 0.3 and absf(truck.global_position.z - z) < 0.01, "at %.2f" % z)
	_check("that is the road done", GameState.is_task_done("road") and not GameState.is_task_done("toll"))
	# from the open half of the deck: the canopy over the other is there to hide under, and right
	# behind the cab the cab is in the way of the lowest row
	var space := truck.get_world_3d().direct_space_state
	var blind := []
	for t: TollGate.Tile in toll.tiles + [toll.verify]:
		var seen := 0
		for x: float in [0.3, 1.2, 2.2]:
			for back: float in [-1.0, 1.0, 4.0]:
				var eye := truck.global_position + Vector3(x, 2.85, back)
				var hit := HitShell.ray(space, PhysicsRayQueryParameters3D.create(eye, eye + (t.global_position - eye) * 1.1, 1 | 4))
				if hit.get("collider") == t:
					seen += 1
		if seen < 9:
			blind.append("%s from %d of 9" % [t.key, seen])
	_check("each square and VERIFY can be hit from all over the open half of the deck", blind.is_empty(), str(blind))

## What it may ask, 60 times over.
func _asks() -> void:
	var bad := []
	var was := toll.asks
	var things := {}
	for i in 60:
		toll._ask()
		things[toll.asks] = true
		var n := toll.tiles.filter(func(t: TollGate.Tile) -> bool: return t.right).size()
		var poles := toll.tiles.filter(func(t: TollGate.Tile) -> bool: return t.either).size()
		if toll.asks == was:
			bad.append("%s twice" % was)
		if n < 3 or n > 4:
			bad.append("%d of %s" % [n, toll.asks])
		if poles != (1 if toll.asks == "lights" else 0):
			bad.append("%d poles at %s" % [poles, toll.asks])
		if toll.tiles.any(func(t: TollGate.Tile) -> bool: return t.key == "" or t.pic.mesh == null or t.picked):
			bad.append("an empty square")
		was = toll.asks
	_check("60 questions: 3 or 4 of 9 are right, and never the same thing twice running", bad.is_empty(), str(bad))
	var wide := []
	for loc in ["en", "es", "fr", "de", "pt"]:
		TranslationServer.set_locale(loc)
		for word: String in RoadArt.THINGS.values() + ["HUMANS", "LOCATION SHARED", "MACHINES DRIVE ON"]:
			toll._headline(tr(word))
			await get_tree().process_frame
			if toll._what.get_aabb().size.y > 1.2 or toll._what.get_aabb().size.x > TollGate.TILE * 3.0 + 0.5:
				wide.append("%s %s %s" % [loc, tr(word), toll._what.get_aabb().size])
	TranslationServer.set_locale("en")
	toll._ask()
	_check("its heading is one line in each language", wide.is_empty(), ", ".join(wide))
	_check("it asks for each of the %d things" % RoadArt.THINGS.size(), things.size() == RoadArt.THINGS.size(), str(things.keys()))

func _answers() -> void:
	var right := toll.tiles.filter(func(t: TollGate.Tile) -> bool: return t.right)
	var a: TollGate.Tile = right[0]
	a.hp.apply_damage(9.0, player) # a fan of pellets
	for i in 4:
		right[1].hp.apply_damage(9.0, player)
	await _secs(TollGate.BURST + 0.05)
	_check("a fan of pellets ticks the square that got the most", not a.picked and right[1].picked)
	right[1].hp.apply_damage(9.0, player)
	await _secs(0.15)
	_check("the rest of a burst does not take it back", right[1].picked)
	await _secs(TollGate.AGAIN)
	await _shoot(right[1])
	_check("a second shot does", not right[1].picked)
	var asked := toll.asks
	await _hand_in()
	_check("nothing ticked is not handed in", refused == 0 and toll.asks == asked and toll._foot.text == "PLEASE SELECT ALL MATCHING IMAGES", toll._foot.text)
	await _shoot(right[0])
	await _hand_in()
	_check("one of them alone is refused, and something else asked", refused == 1 and toll.closed and toll.round_n == 0 and toll.asks != asked)
	await _answer()
	for t in toll.tiles:
		if not t.right and not t.either:
			await _shoot(t)
			break
	await _hand_in()
	_check("one square too many is refused", refused == 2 and toll.round_n == 0)
	toll._ask()
	while toll.asks != "lights":
		toll._ask()
	await _answer()
	for t in toll.tiles:
		if t.either:
			await _shoot(t)
	await _hand_in()
	_check("the right ones pass, with the pole or without", refused == 2 and passed == [1] and toll.closed, "refused %d, passed %s" % [refused, passed])

func _traffic() -> void:
	_sweep_cars()
	var s: RoadSign = null
	for x in ride.signs:
		if x.side == -1 and is_equal_approx(x.global_position.z, 58.0):
			s = x
	s.hp.apply_damage(RoadSign.TOUGH, player)
	var c := ride._send(-1, "taxi", ["android"])
	await _until(func() -> bool: return c.state == RoboCar.Is.WRECK, 12.0)
	var bar := ConvoyRide.TOLL_Z - TollGate.BAR
	_check("a taxi at 130 ends at the bar", c.state == RoboCar.Is.WRECK and absf(c.at.z - bar) < 6.0, "%s at %.1f" % [RoboCar.Is.keys()[c.state], c.at.z])
	# machines are let through
	var d := ride._send(1, "taxi", ["dog"])
	var from := [d]
	var through := await _until(func() -> bool: return is_instance_valid(from[0]) and from[0].at.z < bar - 8.0, 26.0)
	_check("one at 60 brings its fare and is let through", through and d.crew.is_empty())
	# a wreck beside the hauler: what comes after waits, and no more than TOLL_QUEUE of them
	_sweep_cars()
	var w := ride._send(-1, "taxi", ["android"])
	await _until(func() -> bool: return w.state == RoboCar.Is.BESIDE, 16.0)
	w.hp.apply_damage(9999.0, player)
	var most := 0
	var walked := false
	for i in 14:
		ride._toll_n = 0 # the left lane again
		ride._toll_t = 0.0
		await _secs(2.0)
		most = maxi(most, ride.cars.filter(func(x: RoboCar) -> bool: return x.side == -1).size())
		walked = walked or ride.cars.any(func(x: RoboCar) -> bool: return x != w and x.state == RoboCar.Is.LEAVING and x.crew.is_empty())
	_check("behind a wreck they queue, %d at most" % ConvoyRide.TOLL_QUEUE, most == ConvoyRide.TOLL_QUEUE, "%d" % most)
	_check("without running into it", ride.cars.filter(func(x: RoboCar) -> bool: return x.state == RoboCar.Is.WRECK).size() == 1)
	_check("and their fares get out and walk", walked)
	ride._toll_t = 1.0e6
	_sweep_cars()

func _human() -> void:
	var keys := {}
	for t in toll.tiles:
		keys[t.key] = true
	_check("the last question: one HUMAN among eight robots", toll.asks == "human" and keys.size() == 9 and toll.tiles.filter(func(t: TollGate.Tile) -> bool: return t.right).size() == 1, str(keys.keys()))
	for t in toll.tiles:
		if not t.right:
			await _shoot(t)
			break
	await _hand_in()
	_check("a robot is no human", refused == 3 and toll.closed and toll.asks == "human")
	await _answer()
	await _hand_in()
	_check("the human is, and the bar goes up", passed == [1, 2] and not toll.closed and refused == 3)
	_check("that is the toll done", GameState.is_task_done("toll") and not GameState.is_task_done("home"))
	await _secs(3.0)
	_check("the hauler goes on", truck.global_position.z < ConvoyRide.TOLL_Z - 2.0 and toll._bar_up >= 1.0, "at %.1f" % truck.global_position.z)

func _home() -> void:
	await _put(ride.end_z + 6.0)
	await _until(func() -> bool: return ride.is_over(), 12.0)
	_check("the interchange ends it", ride.is_over() and GameState.is_task_done("home"))
	var c := ride._send(1, "taxi", ["android"])
	var one := [c]
	var gone := await _until(func() -> bool: return not is_instance_valid(one[0]) or one[0].state == RoboCar.Is.LEAVING, 20.0)
	_check("a car that comes after that drives on by", gone)
	await _secs(0.2)
