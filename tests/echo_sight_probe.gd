extends Node3D
## The dark of Lights Out (EchoSight), with a real player and real robots on a bare
## floor: a robot 10 m off, looking straight at you, does not see you, and does the
## moment the dark is taken away; what your feet carry (a crouch, a walk, a run) is
## what it hears; it goes to where the sound was and not to where you went, gives up
## there and goes back to walking about; a bang elsewhere pulls it off your trail; a
## shot in the wake of a press is not heard and one after it is; the ping key pings
## and the patch stays off; each sound leaves its pulse and its place on the radar;
## the torch is refused until the lights are on.
## Runs FAST times faster than the clock, with ticks as long as ever, and never more than FAST of
## them to a frame: the echo keeps its time on frames, and a slow machine that caught up with 64
## ticks in one of them jumped a second past what was to be looked at.
##   godot --headless --path . --audio-driver Dummy res://tests/echo_sight_probe.tscn

const FAST := 6
const MOVES := ["move_forward", "move_back", "move_left", "move_right", "sprint", "crouch", "jump"]

var _fails: Array[String] = []
var _p: CharacterBody3D
var _echo: EchoSight
var _bot: EnemyBase
var _heard := 0

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * 60.0))

func _physics_process(_delta: float) -> void:
	Engine.time_scale = FAST # a hit-stop hands back 1.0
	if is_instance_valid(_bot):
		_bot._see_cache.clear() # it goes by the wall's clock, 85 ms: here that is half a second or five

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO

func _spawn(kind: String, at: Vector3, face: Vector3) -> EnemyBase:
	if is_instance_valid(_bot):
		_bot.free()
	_bot = (load("res://scenes/enemies/%s.tscn" % kind) as PackedScene).instantiate()
	_bot.position = at
	add_child(_bot)
	var d := face - at
	_bot.rotation.y = atan2(-d.x, -d.z)
	_bot.hp.invulnerable = true
	await _frames(2)
	_echo._rest[_bot.get_instance_id()] = 1.0e9 # stands where it is put
	_echo._home[_bot.get_instance_id()] = at
	_heard = 0
	return _bot

## Walk sideways past the robot for `s` seconds with `held` pressed too, and say how often it heard.
func _pass_by(held: String, s: float) -> int:
	for k in MOVES:
		Input.action_release(k)
	_p.rotation.y = 0.0
	_p.set("_dtap_act", "")
	if held != "":
		Input.action_press(held)
	await _frames(20)
	_heard = 0
	Input.action_press("move_right")
	await _secs(s)
	Input.action_release("move_right")
	if held != "":
		Input.action_release(held)
	return _heard

func _ready() -> void:
	Engine.physics_ticks_per_second = 60 * FAST
	Engine.max_physics_steps_per_frame = FAST
	await get_tree().process_frame
	seed(11)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(160, 1, 160)
	cs.shape = bs
	floor_body.add_child(cs)
	add_child(floor_body)
	floor_body.position.y = -0.5
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-70, 0, -70), Vector3(-70, 0, 70), Vector3(70, 0, 70), Vector3(70, 0, -70)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nm
	add_child(region)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	var hp: Damageable = _p.get("hp")
	hp.invulnerable = true
	_put(Vector3(0, 0.1, 0))
	await _frames(30)

	print("-- with eyes, for comparison")
	_echo = EchoSight.new()
	await _spawn_plain(Vector3(0, 0, -10))
	await _secs(1.0)
	_check(_bot.state != EnemyBase.State.IDLE, "in an ordinary level a robot 10 m off sees you")

	print("-- in the dark")
	add_child(_echo)
	_echo.heard.connect(func(r: EnemyBase, _at: Vector3) -> void:
		if r == _bot:
			_heard += 1)
	_check(EchoSight.now == _echo, "the level's dark is the one robots ask")
	await _spawn("android", Vector3(0, 0, -10), Vector3.ZERO)
	await _secs(2.0)
	_check(_bot.state == EnemyBase.State.IDLE, "it looks straight at you and does nothing while you stand still")
	await _spawn("android", Vector3(0, 0, -2.6), Vector3.ZERO)
	await _secs(1.0)
	_check(_bot.state != EnemyBase.State.IDLE, "at arm's length it needs no sound")

	print("-- feet")
	var start := Vector3(-3, 0.1, 0)
	for c: Array in [["crouch", 4.5, false], ["", 4.5, true], ["", 9.0, false], ["sprint", 9.0, true], ["sprint", 22.0, false]]:
		_put(start)
		await _spawn("android", Vector3(0, 0, -c[1]), Vector3(0, 0, -60))
		var n: int = await _pass_by(c[0], 1.2)
		var how: String = {"crouch": "creeping", "": "walking", "sprint": "running"}[c[0]]
		_check((n > 0) == c[2], "%s past at %.1f m: %s (%d steps heard)" % [how, c[1], "heard" if c[2] else "not heard", n])

	print("-- it goes to the sound, not to you")
	_put(Vector3(0, 0.1, 0))
	await _spawn("android", Vector3(0, 0, -16), Vector3(0, 0, -60))
	_echo.noise(Vector3(0, 0, 0), 20.0, _p, 0.1)
	await _frames(2)
	_check(_bot.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK] and _bot._last_known_target_pos.length() < 0.1, "a noise 16 m off sets it walking there")
	await _secs(1.0)
	_put(Vector3(26, 0.1, 14)) # and gone, without a sound
	await _secs(2.0)
	_check(_bot._last_known_target_pos.distance_to(Vector3.ZERO) < 1.0, "it does not know you left")
	var near := 99.0
	for i in 8 * 60:
		await get_tree().physics_frame
		near = minf(near, Vector2(_bot.global_position.x, _bot.global_position.z).length())
	_check(near < 4.0, "it comes to where the sound was (%.1f m)" % near)
	await _secs(6.0)
	_check(_bot.state == EnemyBase.State.IDLE, "hears nothing more and gives up")
	var from := _bot.global_position
	var walked := 0.0 # the farthest it got: where it is when the time is up can be on its way back
	for i in 15 * 60: # it may stand for 5 s before it sets off
		await get_tree().physics_frame
		walked = maxf(walked, _bot.global_position.distance_to(from))
		if walked > 2.0 and i > 9 * 60:
			break
	_check(walked > 2.0, "then it walks its round again (%.1f m)" % walked)
	_check(_bot.state == EnemyBase.State.IDLE, "without having noticed anything")

	print("-- a bang somewhere else")
	_put(Vector3(0, 0.1, 0))
	await _spawn("android", Vector3(0, 0, -18), Vector3(0, 0, -60))
	_echo.noise(Vector3(0, 0, 0), 20.0, _p, 0.2)
	await _secs(1.2)
	AudioBus.play_synth_at("explosion", Vector3(24, 0, -18), 0.0)
	_check(_bot._last_known_target_pos.distance_to(Vector3(24, 0, -18)) < 0.1, "an explosion calls it off your trail")

	print("-- on the beat")
	var press := StampPress.new()
	add_child(press)
	press.global_position = Vector3(12, 0, -10)
	_echo._settle()
	await _spawn("android", Vector3(0, 0, -14), Vector3(0, 0, -60))
	await press.slammed
	await _frames(2)
	_heard = 0
	GameState.shot_registered.emit()
	_check(_heard == 0, "a shot as the press comes down is not heard")
	var deaf_at := _echo._clock
	await _secs(EchoSight.DEAF_SEC * 0.5)
	while _echo.deaf(_bot.global_position) and _echo._clock - deaf_at < 1.5: # on the echo's own clock
		await get_tree().physics_frame
	GameState.shot_registered.emit()
	_check(_heard == 1, "one after it is")
	press.free()

	print("-- the ping")
	await _secs(6.0)
	_put(Vector3(0, 0.1, 0)) # it walked before, how far is a matter of the frames
	await _spawn("android", Vector3(0, 0, -20), Vector3(0, 0, -60))
	_check(_echo.shown(_bot.global_position) == 0.0, "nothing shows it")
	Input.action_press(EchoSight.ACTION)
	for i in 2: # held over a whole frame
		await get_tree().process_frame
	Input.action_release(EchoSight.ACTION)
	for i in 30: # a drawn frame sends it, and several ticks can go by between two
		if _heard > 0:
			break
		await get_tree().physics_frame
	var last: Array = _echo._loud.back()
	_check(last[1] == EchoSight.PING_REACH and _echo._clock - last[2] < 0.5, "the key sends one out")
	_check((_p.get_node("AdversarialPatch") as AdversarialPatch).active == false, "and puts no patch on")
	_check(_heard == 1, "20 m away it is heard")
	_check(not _echo.ping(_p), "the next one has to wait")
	# The echo keeps its own time, on drawn frames, and one long frame can go past the moment:
	# look at it with that clock stopped there.
	while _echo._clock - last[2] < 20.0 / EchoSight.PING_SPEED + 0.1:
		await get_tree().physics_frame
	var clock := _echo._clock
	_echo._clock = last[2] + 20.0 / EchoSight.PING_SPEED + 0.1
	_check(_echo.shown(_bot.global_position) > 0.7, "the echo shows the robot when it gets there")
	_echo._clock = clock
	await _secs(2.0)
	_check(_echo.shown(Vector3(-20, 0, 0)) == 0.0, "and not for long: it walks out of that picture")
	_check(_echo.ping(_p), "a second later it is ready again")

	print("-- the lights")
	_p.call("_toggle_flashlight")
	_check(not _p.call("flashlight_on"), "no torch in the dark")
	_echo.rows = [-20.0, 0.0, 20.0]
	var lit: Array[float] = []
	var over := _echo._clock
	_echo.row_on.connect(func(_z: float) -> void: lit.append(_echo._clock - over))
	_echo.lights_on()
	var slowest := 0.0 # frame: nothing is seen more exactly than that
	while _echo.dark and _echo._clock - over < 8.0:
		var was := _echo._clock
		await get_tree().physics_frame
		slowest = maxf(slowest, _echo._clock - was)
	_check(lit.size() == 3 and lit[0] > 0.8, "the breaker is over and for a moment nothing happens (%s s)" % [lit])
	_check(lit[-1] - lit[0] > EchoSight.ROW_SEC * 1.5 - slowest and not _echo.dark and not _echo._quad.visible, "then row by row, and the dark is gone")
	_p.call("_toggle_flashlight")
	_check(_p.call("flashlight_on"), "a torch is allowed now")
	await _spawn("android", Vector3(0, 0, -10), Vector3.ZERO)
	await _secs(1.5)
	_check(_bot.state == EnemyBase.State.IDLE, "the lights gave the robots no eyes")
	_echo.free()
	_check(EchoSight.now == null, "and with the level gone they have them back")
	_done()

func _spawn_plain(at: Vector3) -> void:
	_bot = (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate()
	_bot.position = at
	add_child(_bot)
	_bot.rotation.y = PI
	await _frames(2)

func _done() -> void:
	for k in MOVES:
		Input.action_release(k)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	print("RESULT PASS" if _fails.is_empty() else "RESULT FAIL (%d)" % _fails.size())
	get_tree().quit(0 if _fails.is_empty() else 1)
