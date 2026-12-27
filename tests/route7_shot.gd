extends Node3D
## Windowed pictures of Route 7: the signs and what the cars read, a taxi beside the hauler, a
## pile-up, the roundabout, the toll and its CAPTCHA. One run of the real ride, sped up between them.
##   godot --path . res://tests/route7_shot.tscn -- out=<dir> [only=sign,taxi] [lang=es]

var _out := "user://"
var _only := PackedStringArray()
var _ride: ConvoyRide
var _player: Node3D
var _cam: Camera3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	add_to_group("holds_events")
	_run.call_deferred()

func _run() -> void:
	GameState.current_level_path = "res://scenes/levels/level_convoy.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _secs(2.0)
	_ride = lvl.get_node("ConvoyRide")
	_ride._wave_t = 1.0e6 # the road by itself
	for p in _ride._platforms:
		p["swarmed"] = true
		p["spent"] = true
	_player = GameState.primary_player()
	_player.get_node("Damageable").invulnerable = true
	_cam = Camera3D.new()
	_cam.fov = 75.0
	add_child(_cam)
	GameState.set_state(GameState.State.PLAYING)

	if _wants("sign"):
		await _until(func() -> bool: return not _ride.cars.is_empty())
		await _eyes("sign_60", Vector3(-6.6, 8.6, 226))
		_shoot_sign(0, 1)
		await _eyes("sign_130", Vector3(-6.6, 8.6, 226))
		_shoot_sign(0, 1)
		await _until(func() -> bool: return _any(RoboCar.Is.BRAKING, RoboCar.Is.STOOD) != null)
		var c := _any(RoboCar.Is.BRAKING, RoboCar.Is.STOOD)
		await _from("sign_stop", c.global_position + Vector3(5, 3.2, -9), c.global_position + Vector3(0, 2.5, 0))
	if _wants("taxi"):
		var c: RoboCar = null
		await _jump(212.0)
		await _until(func() -> bool: return _ride.signs[0].key() == "60")
		c = _ride._send(-1, "taxi", ["android"])
		await _until(func() -> bool: return c.state == RoboCar.Is.BESIDE and c._t > 0.8)
		await _from("taxi_beside", c.global_position + Vector3(-1.5, 3.4, -8.5), c.global_position + Vector3(1.2, 1.4, 0))
		await _eyes("taxi_eyes", c.global_position + Vector3(0, 1.4, 0))
		await _until(func() -> bool: return c._hopping > 0.3)
		await _from("taxi_hop", c.global_position + Vector3(-3, 3.4, 8.5), c.global_position + Vector3(1.8, 1.8, 0))
	if _wants("round"):
		await _jump(150.0)
		for s in _ride.signs:
			if is_equal_approx(s.global_position.z, 142.0) and s.side == -1:
				for i in 3:
					s.hp.apply_damage(60.0, _player)
		var cs := []
		for k in ["android", "dog", "gunslinger"]:
			cs.append(_ride._send(-1, "taxi", [k]))
		await _until(func() -> bool: return cs.all(func(x: Variant) -> bool: return is_instance_valid(x) and x._angle > 2.5))
		await _from("round", cs[0]._centre + Vector3(9, 9, 13), cs[0]._centre + Vector3(0, 1.5, 0))
	if _wants("toll"):
		await _jump(58.0)
		await _eyes("toll_far", Vector3(0, 9, 9))
		await _until(func() -> bool: return not _ride.is_rolling())
		await _secs(0.5)
		_ride.toll.asks = ""
		await _eyes("toll_ask", Vector3(0, 9.5, 9))
		for t in _ride.toll.tiles:
			if t.right:
				t.hp.apply_damage(10.0, _player)
				await _secs(0.2)
		await _eyes("toll_ticked", Vector3(0, 9.5, 9))
		_ride.toll.verify.hp.apply_damage(10.0, _player)
		await _secs(1.4)
		await _eyes("toll_humans", Vector3(0, 9.5, 9))
		for t in _ride.toll.tiles:
			if t.right:
				t.hp.apply_damage(10.0, _player)
				await _secs(0.2)
		_ride.toll.verify.hp.apply_damage(10.0, _player)
		await _secs(2.6)
		await _eyes("toll_open", Vector3(0, 8.0, 9))
	if _wants("pile"):
		for t in 4: # through the toll without its questions
			if _ride.toll.closed:
				_ride.toll.round_n = TollGate.ROUNDS
				_ride.toll._open()
		await _jump(-190.0)
		var s: RoadSign = _ride.signs[_ride.signs.size() - 2]
		await _until(func() -> bool: return _ride.cars.size() >= 4)
		for i in 2:
			s.hp.apply_damage(60.0, _player)
		await _until(func() -> bool: return s.key() == "stop" and _ride._piles[-1].x >= 2)
		await _from("pile_1", Vector3(-1.0, 3.6, -238), Vector3(-6.6, 1.2, -218))
		await _secs(0.5)
		await _from("pile_2", Vector3(-1.0, 3.6, -238), Vector3(-6.6, 1.2, -218))
	print("RESULT PASS")
	get_tree().quit()

func _any(a: RoboCar.Is, b: RoboCar.Is) -> RoboCar:
	for c in _ride.cars:
		if c.state in [a, b]:
			return c
	return null

func _shoot_sign(i: int, times: int) -> void:
	for k in times:
		_ride.signs[i].hp.apply_damage(60.0, _player)

## On to where the hauler is at `z`, instead of waiting for the road to pass.
func _jump(z: float) -> void:
	var truck := _ride.hauler() as AnimatableBody3D
	if truck.global_position.z <= z:
		return
	var on := _player.global_position - truck.global_position
	_ride._t = 10.0
	while _ride._traffic_i < ConvoyRide.TRAFFIC.size() and z < ConvoyRide.TRAFFIC[_ride._traffic_i][0]:
		_ride._traffic_i += 1
	await get_tree().physics_frame
	truck.sync_to_physics = false # or the ride writes its old place back
	truck.global_position.z = z
	truck.sync_to_physics = true
	for i in 3:
		await get_tree().physics_frame
		_player.global_position = truck.global_position + on
		_player.set("velocity", Vector3.ZERO)

func _wants(what: String) -> bool:
	return _only.is_empty() or what in _only

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().process_frame
		t += get_process_delta_time()

func _until(cond: Callable) -> void:
	var t := 0.0
	while not cond.call() and t < 90.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	if t >= 90.0:
		print("FAIL waited too long")

## What the player sees from where they stand, looking at `at`.
func _eyes(name_: String, at: Vector3) -> void:
	var cam: Camera3D = _player.get("camera")
	var d := at - cam.global_position
	_player.rotation.y = atan2(-d.x, -d.z)
	(_player.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	cam.current = true
	await _snap(name_)

func _from(name_: String, at: Vector3, to: Vector3) -> void:
	_cam.global_position = at
	_cam.look_at(to)
	_cam.current = true
	await _snap(name_)
	(_player.get("camera") as Camera3D).current = true

func _snap(name_: String) -> void:
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [_out, name_], 0.9)
	print("SAVED ", name_)
