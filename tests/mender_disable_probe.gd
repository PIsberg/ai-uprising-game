extends Node3D
## Probe: an EMP, a jailbreak or a HIJACK reaches the support drones. MENDER
## (and AEGIS, which flies its loop) replaced EnemyBase._physics_process
## without calling it, so every state the base runs first (thrown, EMP'd,
## jailbroken, hijacked, rogue, rewritten) never reached them: an EMP'd MENDER
## kept beam-healing, and a hijacked one kept healing robots and never burnt out.
##   - a MENDER healing a wounded android, EMP'd for 2.5 s: the android gains
##     nothing while it is out, and the healing resumes after;
##   - a jailbroken MENDER heals nothing either;
##   - a hijacked MENDER does not heal robots, and burns out at the end of its 4 s;
##   - an AEGIS warding an android, EMP'd: the ward drops (a shot lands).
##   - who a MENDER or an AEGIS is busy with is gone, not dead (eaten by a singularity, shattered):
##     it turns to the next one on that very tick. It stopped dead for up to 0.5 s, with an error each tick.
##   godot --headless --path . --audio-driver Dummy res://tests/mender_disable_probe.tscn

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

func _clear(nodes: Array) -> void:
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame

func _ally(at: Vector3) -> EnemyBase:
	var a: EnemyBase = (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate()
	a.position = at
	add_child(a)
	return a

func _drone(scene: String, at: Vector3) -> EnemyBase:
	var d: EnemyBase = (load(scene) as PackedScene).instantiate()
	d.position = at
	add_child(d)
	return d

## A MENDER beam-healing a wounded android, ready for a case. The ally is frozen
## (an EMP it never wakes from) so it stands still and cannot fight back.
func _setup(x: float) -> Array:
	var ally := _ally(Vector3(x, 0.5, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	ally.emp_disable(999.0)
	ally.hp.current_health = ally.hp.max_health * 0.3
	var m := _drone("res://scenes/enemies/mender.tscn", Vector3(x + 5, 0.5, 3))
	await _wait(3.0)
	return [ally, m]

func _run() -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(200, 1, 200)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	body.add_child(cs)
	add_child(body)
	var player := CharacterBody3D.new()
	player.add_to_group("player")
	player.collision_layer = 2
	var pcs := CollisionShape3D.new()
	pcs.shape = CapsuleShape3D.new()
	player.add_child(pcs)
	add_child(player)
	player.global_position = Vector3(0, 1.6, 60)
	GameState.set_state(GameState.State.PLAYING)

	# 1. EMP.
	var s1: Array = await _setup(-60.0)
	var ally: EnemyBase = s1[0]
	var m: EnemyBase = s1[1]
	var before: float = ally.hp.current_health
	_check("the MENDER heals before the EMP (the case is live)", before > ally.hp.max_health * 0.3 + 1.0, "%.1f of %.0f" % [before, ally.hp.max_health])
	ally.hp.current_health = ally.hp.max_health * 0.3
	before = ally.hp.current_health
	m.emp_disable(2.5)
	await _wait(2.0)
	var during: float = ally.hp.current_health - before
	_check("an EMP'd MENDER heals nothing", during < 0.5, "+%.1f HP in 2 s of EMP" % during)
	await _wait(2.5)
	var after: float = ally.hp.current_health - before - during
	_check("and heals again once it reboots", after > 1.0, "+%.1f HP" % after)
	await _clear([ally, m]) # a live MENDER flies to the next case's wounded android

	# 2. Jailbreak (rides the EMP path).
	var s2: Array = await _setup(-20.0)
	var ally2: EnemyBase = s2[0]
	var m2: EnemyBase = s2[1]
	ally2.hp.current_health = ally2.hp.max_health * 0.3
	var b2: float = ally2.hp.current_health
	m2.jailbreak(2.5)
	await _wait(2.0)
	_check("a jailbroken MENDER heals nothing", ally2.hp.current_health - b2 < 0.5, "+%.1f HP" % (ally2.hp.current_health - b2))
	await _clear([ally2, m2])

	# 3. HIJACK.
	var s3: Array = await _setup(20.0)
	var ally3: EnemyBase = s3[0]
	var m3: EnemyBase = s3[1]
	ally3.hp.current_health = ally3.hp.max_health * 0.3
	var b3: float = ally3.hp.current_health
	var took := m3.hijack(4.0, player)
	await _wait(2.0)
	_check("a hijacked MENDER does not heal robots", took and ally3.hp.current_health - b3 < 0.5, "took=%s, +%.1f HP" % [took, ally3.hp.current_health - b3])
	await _wait(3.5)
	var gone := not is_instance_valid(m3) or m3.state == EnemyBase.State.DEAD
	_check("and burns out when the hijack ends", gone, "state %s" % (str(m3.state) if is_instance_valid(m3) else "freed"))

	# 4. AEGIS under EMP. It wards the ally nearest the player, so no other may be left.
	await _clear([ally3, m3])
	var ally4 := _ally(Vector3(60, 0.5, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	ally4.emp_disable(999.0)
	var ag := _drone("res://scenes/enemies/aegis.tscn", Vector3(65, 0.5, 3))
	await _wait(3.0)
	var warded := ally4.hp.warded_by == ag
	ag.emp_disable(3.0)
	await _wait(1.0)
	_check("the AEGIS wards before the EMP (the case is live)", warded)
	_check("an EMP'd AEGIS drops its ward", ally4.hp.warded_by == null, "warded_by %s" % ally4.hp.warded_by)

	await _clear([ally4, ag])

	# 5. The one it is busy with goes without dying.
	for kind: String in ["mender", "aegis"]:
		var s5: Array = [_ally(Vector3(-60, 0.5, 20)), _ally(Vector3(-57, 0.5, 18))]
		await get_tree().physics_frame
		await get_tree().physics_frame
		for a: EnemyBase in s5:
			a.emp_disable(999.0)
			a.hp.current_health = a.hp.max_health * 0.1
		var d := _drone("res://scenes/enemies/%s.tscn" % kind, Vector3(-55, 0.5, 23))
		await _wait(1.5)
		var busy: EnemyBase = d.get("_heal_target")
		var other: EnemyBase = s5[1] if busy == s5[0] else s5[0]
		d.set("_retarget", 0.4) # it has just looked round, and will not again for a while
		if busy:
			busy.free()
		await get_tree().physics_frame
		await get_tree().physics_frame
		_check("%s: the one it was busy with is gone, and it turns to the other at once" % kind, busy != other and d.get("_heal_target") == other,
			str(d.get("_heal_target")))
		await _clear([other, d])

	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
