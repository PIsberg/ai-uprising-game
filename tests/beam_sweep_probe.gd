extends Node3D
## Probe: the sweeping chest beam of GOLIATH-IX and PROMETHEUS-0 (EnemyColossus) goes where its
## target stands. It was aimed as if that were always 20 m away and looked for a hit ten times a
## second, 1.3 m apart: whoever stood still was hit at 15 m and nowhere else.
## [reach]  standing still between 8 and 44 m every sweep hits, and never for more than 45;
## [jump]   the real player who jumps as it comes is not hit, and who stands there is;
## [cover]  a wall is cover;
## [seen]   it is drawn all the way to where it lands, and is gone when it ends or an EMP hits it;
## [bent]   past a singularity it goes the way light goes (LightBend).
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/beam_sweep_probe.tscn

const BOSSES := ["colossus", "titan"]
const MOST := 45.0

var ok := true

func _check(cond: bool, what: String, detail := "") -> void:
	print("  %s %s %s" % ["ok  " if cond else "FAIL", what, detail])
	if not cond:
		ok = false

func _box(size: Vector3, at: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _ready() -> void:
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(400, 1, 400), Vector3(0, -0.5, 0))
	_run.call_deferred()

func _boss(kind: String) -> EnemyColossus:
	var b: EnemyColossus = (load("res://scenes/enemies/%s.tscn" % kind) as PackedScene).instantiate()
	b.preview = true
	add_child(b)
	return b

func _stand_in(at: Vector3) -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.collision_layer = 2
	p.add_to_group("player")
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	p.add_child(cs)
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1000.0
	p.add_child(hp)
	add_child(p)
	p.global_position = at
	return p

## One sweep at `p`; `each` is called every tick with the share of the sweep that is over.
func _sweep(b: EnemyColossus, p: Node3D, each := Callable()) -> float:
	var hp := p.get_node("Damageable") as Damageable
	hp.current_health = hp.max_health
	var was := hp.current_health
	var to := p.global_position - b.global_position
	b.rotation.y = atan2(to.x, to.z)
	b.target = p
	b._begin_beam()
	while b._beam_time > 0.0:
		b._tick_beam(1.0 / 60.0)
		if each.is_valid():
			each.call(1.0 - b._beam_time / b.beam_duration)
		await get_tree().physics_frame
	return was - hp.current_health

func _run() -> void:
	for kind: String in BOSSES:
		print("-- ", kind)
		var b := _boss(kind)
		await get_tree().physics_frame
		var worst := 0.0
		var missed := PackedStringArray()
		for d: float in [8.0, 12.0, 16.0, 20.0, 26.0, 34.0, 44.0]:
			for i in 3:
				var p := _stand_in(Vector3(0, 0, d).rotated(Vector3.UP, i * 2.1 + d))
				await get_tree().physics_frame
				await get_tree().physics_frame
				var hurt: float = await _sweep(b, p)
				worst = maxf(worst, hurt)
				if hurt <= 0.0:
					missed.append("%.0f m" % d)
				p.queue_free()
		_check(missed.is_empty(), "standing still is hit from 8 to 44 m", "missed: %s" % ", ".join(missed))
		_check(worst <= MOST, "a sweep is no more than %.0f" % MOST, "%.0f" % worst)
		await _seen(b)
		b.queue_free()
		await get_tree().physics_frame
	await _jump()
	await _bent()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _drawn(b: EnemyColossus) -> int:
	return b._beam_rays.filter(func(r: Tether) -> bool: return r.visible).size()

func _seen(b: EnemyColossus) -> void:
	var p := _stand_in(Vector3(0, 0, 26))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var ends: Array[float] = []
	await _sweep(b, p, func(_t: float) -> void:
		if b._beam_time <= 0.0:
			return
		if _drawn(b) == 0:
			ends.append(INF)
			return
		ends.append(b._beam_end.distance_to(p.global_position + Vector3.UP * EnemyColossus.BEAM_LOW)))
	_check(not ends.has(INF) and ends.min() < 1.0, "it is drawn all the way, and passes through who stands there", "nearest %.2f m" % ends.min())
	_check(_drawn(b) == 0, "and is gone when it ends")
	var wall := _box(Vector3(14, 6, 0.6), Vector3(0, 3, 22))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(await _sweep(b, p) <= 0.0, "a wall is cover")
	wall.queue_free()
	b._begin_beam()
	b._tick_beam(0.05)
	var lit := _drawn(b)
	b._drop_moves()
	_check(lit > 0 and _drawn(b) == 0, "an EMP puts it out")
	p.queue_free()
	await get_tree().physics_frame

## The real player, with the real jump key.
func _jump() -> void:
	print("-- jump")
	var b := _boss("colossus")
	var p := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	add_child(p)
	p.global_position = Vector3(0, 0.1, 26)
	for i in 40:
		await get_tree().physics_frame
	for d: float in [10.0, 26.0]:
		p.global_position = Vector3(0, 0.1, d)
		p.velocity = Vector3.ZERO
		for i in 30:
			await get_tree().physics_frame
		_check(await _sweep(b, p) > 0.0, "at %.0f m who stands there is hit" % d)
		for i in 60:
			await get_tree().physics_frame
		var hurt: float = await _sweep(b, p, func(t: float) -> void:
			if t > 0.36 and t < 0.42: # a quarter of a second before it is there
				Input.action_press("jump")
			else:
				Input.action_release("jump"))
		Input.action_release("jump")
		_check(hurt <= 0.0, "and who jumps it is not", "%.0f" % hurt)
	p.queue_free()
	b.queue_free()
	await get_tree().physics_frame

func _bent() -> void:
	print("-- bent")
	var b := _boss("titan")
	var p := _stand_in(Vector3(0, 0, 30))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var origin: Vector3 = b._muzzle_core.global_position
	LightBend.open(origin.lerp(p.global_position, 0.5) + Vector3.RIGHT * 1.0, 1.4, 5.0)
	var most := [0]
	await _sweep(b, p, func(_t: float) -> void: most[0] = maxi(most[0], _drawn(b)))
	LightBend.shut()
	_check(most[0] > 3, "past a singularity it has corners", "%d" % most[0])
	await _sweep(b, p, func(_t: float) -> void: most[0] = _drawn(b) if _t < 0.9 else most[0])
	_check(most[0] == 1, "and elsewhere none")
	b.queue_free()
	p.queue_free()
