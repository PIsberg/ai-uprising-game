extends Node3D
## Probe: you can tell a BRUTE that is about to strike from one that is being shot
## (#482). Its shield flares white-hot blue on every round it blocks, and the
## SHIELD RUSH's tell was that same flare: fire is what provokes the rush, so the
## shield was already lit when the tell came, and the hint said to watch for it.
## The shield now turns orange for the rush and the slam's coil, and goes dark
## while it hangs open. Checked on the shader and on the plain material (LOW).
##
## The slam is dodged by stepping round it: it comes down in front, on a line
## fixed when the coil starts. It used to ask for distance alone, so a player who
## had flanked the BRUTE was hit through its back. Its coil follows the tier.
##   godot --headless --path . --audio-driver Dummy res://tests/brute_tell_probe.tscn

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 200)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	var had := GraphicsSettings.robot_triplanar_enabled
	for shader: bool in [true, false]:
		GraphicsSettings.robot_triplanar_enabled = shader
		await _looks("shader" if shader else "plain", Vector3(-60 if shader else -20, 0, 0))
	GraphicsSettings.robot_triplanar_enabled = had
	var x := 20.0
	for c in [["ahead of it", 0.0, true], ["ahead and to the side", 50.0, true], ["behind it", 180.0, false], ["at its back quarter", 130.0, false]]:
		var took := await _slam(Vector3(x, 0, 0), c[1])
		_check("a slam %s a player %s" % ["hits" if c[2] else "spares", c[0]], (took > 0.0) == bool(c[2]), "took %.0f" % took)
		x += 20.0
	for tier in ["EASY", "NORMAL", "HARD"]:
		var react := float(GameState.DIFFICULTY_CONFIG[GameState.Difficulty.get(tier)]["reaction_mult"])
		var e := await _brute(Vector3(x, 0, 0))
		e._reaction_mult = react
		var p := _player(Vector3(x, 0.05, -2.5))
		e.target = p
		e._perform_attack()
		var want := e.windup_time * clampf(react, 0.85, 1.6)
		_check("%s: the slam's coil follows the tier" % tier, absf(float(e.get("_windup")) - want) < 0.01, "%.2f s, want %.2f" % [e.get("_windup"), want])
		e.queue_free()
		p.queue_free()
		x += 20.0
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## The shield's colours: at rest, under fire, in the tell, open, and after.
func _looks(path: String, at: Vector3) -> void:
	var e := await _brute(at)
	var p := _player(at + Vector3(0, 0.05, -10))
	e.target = p
	var calm := _look(e)
	var shot := calm
	for i in 12: # an AR-7's worth of blocked rounds, too light to provoke it
		e.hp.apply_damage(1.0, p)
		await _ticks(5)
		shot = _look(e)
	_check("%s: being shot leaves the shield its colour" % path, _hue_gap(calm, shot) < 0.05, "%s to %s" % [calm, shot])
	e.set("_provoked", EnemyBrute.RUSH_PROVOKE + 5.0)
	e.state = EnemyBase.State.CHASE
	for i in 60:
		if e.rush == EnemyBrute.Rush.TELL:
			break
		await _ticks(1)
	await _ticks(4)
	_check("%s: it is in the tell" % path, e.rush == EnemyBrute.Rush.TELL)
	var tell := _look(e)
	_check("%s: the tell is another colour than being shot" % path, _hue_gap(shot, tell) > 0.3, "%s to %s" % [shot, tell])
	e.emp_disable(0.3)
	await _ticks(6)
	_check("%s: an EMP in the tell gives it its colour back" % path, _hue_gap(calm, _look(e)) < 0.05, str(_look(e)))
	await _ticks(24)
	e.call("_hang_open", 1.0)
	await _ticks(4)
	var open := _look(e)
	_check("%s: hanging open it is dark" % path, open.v < calm.v * 0.5, "%.2f, at rest %.2f" % [open.v, calm.v])
	e.call("_end_rush")
	e.set("_rush_cd", 99.0)
	await _ticks(6)
	_check("%s: and blue again after" % path, _hue_gap(calm, _look(e)) < 0.05 and absf(_look(e).v - calm.v) < 0.05, str(_look(e)))
	p.global_position = e.global_position - e.global_basis.z * 2.5
	e._perform_attack()
	await _ticks(4)
	_check("%s: the slam's coil has the tell's colour" % path, _hue_gap(tell, _look(e)) < 0.05, str(_look(e)))
	e.queue_free()
	p.queue_free()

## What the shield's glowing rim, the sheet in front of the slab on both paths, looks like.
func _look(e: EnemyBrute) -> Color:
	var rim := e.get_node("ShieldRig/ShieldRim") as MeshInstance3D
	var slab := e.get_node("ShieldRig/ShieldSlab") as MeshInstance3D
	var m := rim.material_override as StandardMaterial3D
	if slab.material_override is ShaderMaterial:
		var c: Color = _as_color(slab.material_override.get_shader_parameter("shield_color"))
		_check("the slab and its rim agree", _hue_gap(c, m.emission) < 0.05 or c.v < 0.3, "%s, %s" % [c, m.emission])
	return Color(m.emission.r, m.emission.g, m.emission.b) if m.emission_energy_multiplier > 1.0 else m.emission * m.emission_energy_multiplier

static func _as_color(v: Variant) -> Color:
	return v if v is Color else Color(v.x, v.y, v.z)

static func _hue_gap(a: Color, b: Color) -> float:
	var d := absf(a.h - b.h)
	return minf(d, 1.0 - d)

## Damage a player `deg` round from the BRUTE's front takes, 2.5 m out: it
## coils at one standing ahead, who then steps there.
func _slam(at: Vector3, deg: float) -> float:
	var e := await _brute(at)
	var p := _player(at + Vector3(0, 0.05, -2.5))
	e.target = p
	e.rotation.y = 0.0
	e._perform_attack()
	p.global_position = at + Vector3(0, 0.05, 0) + Vector3(0, 0, -2.5).rotated(Vector3.UP, deg_to_rad(deg))
	var hp := p.get_node("Damageable") as Damageable
	for i in 60:
		p.global_position = e.global_position + Vector3(0, 0.05, -2.5).rotated(Vector3.UP, deg_to_rad(deg))
		await _ticks(1)
		if float(e.get("_windup")) <= 0.0:
			break
	await _ticks(2)
	var took := hp.max_health - hp.current_health
	e.queue_free()
	p.queue_free()
	return took

func _brute(at: Vector3) -> EnemyBrute:
	var e: EnemyBrute = (load("res://scenes/enemies/brute.tscn") as PackedScene).instantiate()
	e.position = at + Vector3(0, 0.1, 0)
	add_child(e)
	await _ticks(4)
	return e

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
	hp.max_health = 500.0
	p.add_child(hp)
	add_child(p)
	hp.current_health = 500.0
	p.global_position = at
	return p

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
