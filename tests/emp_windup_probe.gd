extends Node3D
## Probe: an EMP stops a wind-up already begun. Nine robots run their own moves
## (a leap, a pounce, a slam, a beam) ahead of EnemyBase._physics_process, and
## GUNNER and WARMECH count their spin-up and burst down after it, so the base's
## EMP, hijack and throw states never reached a move in flight: the timer ran on
## under the EMP and the leap, slam, beam or burst still landed on you.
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
		"spin": # GUNNER and WARMECH spin up in _perform_attack, then fire after super
			e.call("_perform_attack")

## The player's damage over 2.5 s after the wind-up starts, EMP'd on the same
## frame when `emp`.
func _case(scene: String, how: String, x: float, dist: float, emp: bool) -> float:
	var p := _player(Vector3(x, 0.1, dist))
	var e: EnemyBase = (load(scene) as PackedScene).instantiate()
	e.position = Vector3(x, 0.5, 0)
	add_child(e)
	for i in 6:
		await get_tree().physics_frame
	for k in ["_wake", "_entrance"]:
		if k in e:
			e.set(k, 0.0)
	if "_rising" in e and bool(e.get("_rising")):
		e.call("_land_settle") # up out of its buried entrance, at deck level
	e.hp.invulnerable = false
	# A leap or pounce lands about one ballistic reach out: stand there.
	var g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity")) * float(e.get("gravity_scale"))
	if how == "leap":
		p.global_position.z = float(e.get("leap_h_speed")) * 2.0 * float(e.get("leap_up")) / g
	elif how == "pounce":
		p.global_position.z = float(e.call("pounce_speed")) * 2.0 * float(e.get("pounce_up")) / g
	var php: Damageable = p.get_node("Damageable")
	var before := php.current_health
	_wind(e, how, p)
	if emp:
		e.emp_disable(3.0)
	await _wait(2.5)
	var took := before - php.current_health
	e.queue_free()
	p.queue_free()
	await get_tree().physics_frame
	return took

func _run() -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(600, 1, 60) # the cases run from x = -180 to 240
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
		["res://scenes/enemies/smasher.tscn", "slam", 4.0],
		["res://scenes/enemies/manus.tscn", "slam", 4.0],
		["res://scenes/enemies/gunner.tscn", "spin", 6.0],
		["res://scenes/enemies/warmech.tscn", "spin", 8.0],
	]
	var x := -180.0
	for c in cases:
		var name := String(c[0]).get_file().get_basename()
		var control: float = await _case(c[0], c[1], x, c[2], false)
		x += 20.0
		var held: float = await _case(c[0], c[1], x, c[2], true)
		x += 20.0
		_check("%s: the %s lands without an EMP (the case is live)" % [name, c[1]], control > 0.5, "player took %.1f" % control)
		_check("%s: an EMP'd %s lands nothing" % [name, c[1]], held < 0.5, "player took %.1f" % held)
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
