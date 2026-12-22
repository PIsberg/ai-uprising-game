extends Node3D
## Probe: an EMP stops an attack already begun. Many robots run their own moves
## (a leap, a slam, a burst, a throw, a charged shot) ahead of or after
## EnemyBase._physics_process, so the base's EMP, hijack and throw states never
## reached a move in flight: the timer ran on under the EMP and the leap, slam,
## beam or burst still landed on you. A few also STARTED one there (HUNTER's
## dash, ENFORCER's laser, SERVER's cleaver, RONIN's slug).
## Each case starts the robot's wind-up toward a stand-in player 4 m away and
## EMPs it on the same frame; the player must take nothing while it is out.
## The boss cases are the stun a HIJACK charge gives a boss (an emp_disable).
##   godot --headless --path . --audio-driver Dummy res://tests/emp_windup_probe.tscn

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().create_timer(0.25, false).timeout
		t += 0.25

func _player(at: Vector3) -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.add_to_group("player")
	p.collision_layer = 2
	var cs := CollisionShape3D.new()
	cs.shape = CapsuleShape3D.new()
	cs.position.y = 0.9
	p.add_child(cs)
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 100000.0
	p.add_child(hp)
	add_child(p)
	p.global_position = at
	hp.current_health = 100000.0
	return p

## Start the wind-up named by `how` on `e` (aimed at `p`).
func _wind(e: EnemyBase, how: String, p: Node3D) -> void:
	e.target = p
	e.state = EnemyBase.State.ATTACK
	match how:
		"leap":
			e.call("_begin_windup")
		"pounce":
			e.set("_pounce_windup_t", e.call("pounce_tell"))
		"brute":
			e.set("_windup", e.get("windup_time"))
		"beam":
			e.call("_begin_beam")
		"slam":
			e.call("_begin_slam")
		"eruption": # MANUS, through the floor under a player it cannot reach
			e.call("_begin_spike")
		"grab":
			e.call("_begin_grab")
		"blink": # PROMETHEUS-0's beam, charging after the blink
			e.set("_blink_beam_delay", 0.55)
		"cannons": # the APEX ENDOFRAME's burst, no lance first
			e.set("_beam_cd", 99.0)
			e.call("_start_burst")
		"spin": # a burst, a charge or a throw begun in _perform_attack that counts on after super
			e.call("_perform_attack")
		"burst":
			if "_phase" in e:
				e.set("_phase", 2) # VACUUM, up on its legs
			e.set("_burst_left", 4)
			e.set("_burst_t", 0.0)
		"charge":
			e.set("_charging", true)
			e.set("_charge", 0.4)
		"throw":
			e.set("_throw_t", 0.3)
		"barrage":
			e.set("_barrage_tell", 0.4)
			e.set("_barrage_windup", 0.4)
		"slug": # RONIN's quick-draw, begun by its own tick; no dash first
			e.set("_slug_cd", 0.0)
			e.set("_dash_cd", 99.0)
		"dash": # the HUNTER's own, off cooldown
			e.set("_dash_cd", 0.0)
		"ram": # ROLLER, which ran a copy of the base tick: the takeover tried on it is a hijack
			e.set("_ram_windup_t", 0.35)
		"ride": # LEECH, on the player's back
			e.call("latch", p)
		"overload": # MAULER, its core about to go at arm's length
			e.call("_begin_overload")
		"own": # begun by their own tick: ENFORCER's laser, SERVER's cleaver
			for cd in ["_laser_cd", "_cleaver_cd"]:
				if cd in e:
					e.set(cd, 0.0)

## The player's damage over 2.5 s after the wind-up starts, EMP'd on the same
## frame when `emp`.
func _case(scene: String, how: String, x: float, dist: float, emp: bool) -> float:
	var p := _player(Vector3(x, 0.1, dist))
	var e: EnemyBase = (load(scene) as PackedScene).instantiate()
	e.position = Vector3(x, 0.5, 0)
	add_child(e)
	for i in 6:
		await get_tree().physics_frame
	while not e.is_physics_processing(): # PROMETHEUS-0 and the OVERSEER arrive through a gate
		await get_tree().physics_frame
	e.rotation.y = PI # toward the player
	for k in ["_wake", "_entrance"]:
		if k in e:
			e.set(k, 0.0)
	if "_rising" in e and bool(e.get("_rising")):
		e.call("_land_settle") # up out of its buried entrance, at deck level
	if "_descending" in e: # GOLIATH-IX drops in from the sky
		e.set("_descending", false)
		e.global_position.y = 0.1
	e.hp.invulnerable = false
	# A leap or pounce lands about one ballistic reach out: stand there.
	var g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity")) * float(e.get("gravity_scale"))
	if how == "leap":
		p.global_position.z = float(e.get("leap_h_speed")) * 2.0 * float(e.get("leap_up")) / g
	elif how == "pounce":
		p.global_position.z = float(e.call("pounce_speed")) * 2.0 * float(e.get("pounce_up")) / g
	if how == "fuse": # a SEEKER that finds the player at arm's length, once physics knows it too
		e.set_physics_process(false)
		p.global_position = e.global_position + Vector3(0, 0, 1.2)
		for i in 3:
			await get_tree().physics_frame
		e.set_physics_process(true)
	var php: Damageable = p.get_node("Damageable")
	var before := php.current_health
	_wind(e, how, p)
	if emp:
		if how == "ram":
			e.hijack(5.0)
		else:
			e.emp_disable(3.0)
		if how in ["beam", "blink"]: # a thin sweep can miss by luck: see that it is out
			for i in 12:
				await get_tree().physics_frame
			for left in ["_beam_time", "_beam_windup", "_blink_beam_delay"]:
				if left in e and float(e.get(left)) > 0.0:
					_check("%s: the EMP puts its beam out" % scene.get_file().get_basename(), false, "%s %.2f s" % [left, e.get(left)])
	await _wait(2.5)
	var took := before - php.current_health
	if is_instance_valid(e): # a SEEKER goes with its blast
		e.queue_free()
	p.queue_free()
	await get_tree().physics_frame
	return took

## A VACUUM still a disc on the floor runs its own tick instead of the base's.
func _disc() -> void:
	var gone := {}
	for emp: bool in [false, true]:
		var p := _player(Vector3(0, 0.1, 30))
		var e: EnemyBase = (load("res://scenes/enemies/vacuum.tscn") as PackedScene).instantiate()
		e.position = Vector3(0, 0.5, 0)
		add_child(e)
		await _wait(0.5)
		if emp:
			e.emp_disable(4.0)
			await _wait(0.5) # rolls to a stop
		var at := e.global_position
		var far := 0.0
		for i in 8:
			await _wait(0.25)
			far = maxf(far, Vector2(e.global_position.x - at.x, e.global_position.z - at.z).length())
		gone[emp] = far
		e.queue_free()
		p.queue_free()
		await get_tree().physics_frame
	_check("vacuum: the disc roams the floor (the case is live)", gone[false] > 0.5, "%.2f m" % gone[false])
	_check("vacuum: an EMP'd disc stays put", gone[true] < 0.1, "%.2f m" % gone[true])

func _run() -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2000, 1, 60) # the cases run from x = -290 up, their EMP'd twins 340 m along
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	body.add_child(cs)
	add_child(body)
	GameState.set_state(GameState.State.PLAYING)
	GameState.difficulty = GameState.Difficulty.NORMAL
	# [scene, wind-up, player distance]: each control (no EMP) must land.
	var cases := [
		["res://scenes/enemies/ravager.tscn", "leap", 4.0],
		["res://scenes/enemies/skitter.tscn", "leap", 4.0],
		["res://scenes/enemies/spider.tscn", "leap", 4.0],
		["res://scenes/enemies/dog.tscn", "pounce", 4.0],
		["res://scenes/enemies/brute.tscn", "brute", 4.0],
		["res://scenes/enemies/optic.tscn", "beam", 4.0],
		["res://scenes/enemies/terminator.tscn", "beam", 4.0],
		["res://scenes/enemies/terminator.tscn", "cannons", 8.0],
		["res://scenes/enemies/smasher.tscn", "slam", 4.0],
		["res://scenes/enemies/manus.tscn", "slam", 4.0],
		["res://scenes/enemies/manus.tscn", "eruption", 12.0],
		["res://scenes/enemies/manus.tscn", "grab", 8.0],
		["res://scenes/enemies/gunner.tscn", "spin", 6.0],
		["res://scenes/enemies/warmech.tscn", "spin", 8.0],
		["res://scenes/enemies/colossus.tscn", "beam", 12.0],
		["res://scenes/enemies/colossus.tscn", "slam", 4.0],
		["res://scenes/enemies/titan.tscn", "beam", 12.0],
		["res://scenes/enemies/titan.tscn", "slam", 4.0],
		["res://scenes/enemies/titan.tscn", "blink", 12.0],
		["res://scenes/enemies/android.tscn", "spin", 8.0],
		["res://scenes/enemies/howitzer.tscn", "spin", 16.0],
		["res://scenes/enemies/hunter.tscn", "spin", 5.0],
		["res://scenes/enemies/hunter.tscn", "dash", 8.0],
		["res://scenes/enemies/mech.tscn", "burst", 14.0],
		["res://scenes/enemies/raptor.tscn", "burst", 10.0],
		["res://scenes/enemies/alien.tscn", "charge", 10.0],
		["res://scenes/enemies/sniper.tscn", "spin", 14.0],
		["res://scenes/enemies/sentinel.tscn", "throw", 8.0],
		["res://scenes/enemies/bowler.tscn", "throw", 10.0],
		["res://scenes/enemies/overseer.tscn", "barrage", 12.0],
		["res://scenes/enemies/enforcer.tscn", "own", 8.0],
		["res://scenes/enemies/ronin.tscn", "slug", 13.0], # he draws beyond 9 m only, and walks in
		["res://scenes/enemies/roller.tscn", "ram", 5.0],
		["res://scenes/enemies/leech.tscn", "ride", 4.0],
		["res://scenes/enemies/mauler.tscn", "overload", 2.0],
		["res://scenes/enemies/server.tscn", "own", 9.0],
		["res://scenes/enemies/breaker.tscn", "spin", 1.8],
		["res://scenes/enemies/vacuum.tscn", "burst", 8.0],
		["res://scenes/enemies/seeker.tscn", "fuse", 50.0],
	]
	var x := -290.0
	for c in cases:
		var name := String(c[0]).get_file().get_basename()
		# Side by side, out of each other's sight.
		var took := {}
		for emp: bool in [false, true]:
			(func() -> void: took[emp] = await _case(c[0], c[1], x + (340.0 if emp else 0.0), c[2], emp)).call()
		while took.size() < 2:
			await get_tree().physics_frame
		x += 20.0
		var control: float = took[false]
		for retry in 4: # rockets and slugs scatter: one barrage may bracket a still player
			if control > 0.5:
				break
			control = await _case(c[0], c[1], x, c[2], false)
		var held: float = took[true]
		_check("%s: the %s lands without an EMP (the case is live)" % [name, c[1]], control > 0.5, "player took %.1f" % control)
		_check("%s: %s %s lands nothing" % [name, "a hijacked" if c[1] == "ram" else "an EMP'd", c[1]], held < 0.5, "player took %.1f" % held)
	await _disc()
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
