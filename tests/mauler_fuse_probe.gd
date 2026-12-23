extends Node3D
## Probe: can you get away from an overloading MAULER, and can you see how far to?
## (#502) A stand-in with the player's speeds (walk 5.5, sprint 9 m/s, 18 m/s2)
## is 8 m off when the MAULER overloads, on each tier's multipliers:
##   stand  - does nothing: takes the blast, once;
##   sprint - runs from the moment it overloads: never caught, no damage;
##   plant  - stands its ground and sprints a human 0.25 s after the robot stops
##            to blow: out in time on every tier. It used to go off the tick it
##            came within 2.4 m, at 8.5 m/s, with nothing on the floor;
##   walk   - walks away: printed, not asserted.
## While it overloads a FuseRing as wide as the blast runs with it, and closes
## as the fuse burns; it is gone with the robot.
##   godot --headless --path . --audio-driver Dummy res://tests/mauler_fuse_probe.tscn

const ACCEL := 18.0
const REACT := 0.25
const TIERS := ["EASY", "NORMAL", "HARD"]
var ok := true
var nav: NavigationRegion3D

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	ok = ok and cond

func _ready() -> void:
	nav = NavigationRegion3D.new()
	add_child(nav)
	var fmi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(90, 90)
	fmi.mesh = pm
	nav.add_child(fmi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	(cs.shape as BoxShape3D).size = Vector3(90, 1, 90)
	cs.position.y = -0.5
	body.add_child(cs)
	nav.add_child(body)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_MESH_INSTANCES
	nm.agent_radius = 0.5
	nm.cell_size = 0.25
	nav.navigation_mesh = nm
	nav.bake_navigation_mesh()
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	for i in 10:
		await get_tree().physics_frame
	for tier: String in TIERS:
		var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[GameState.Difficulty.get(tier)]
		for move: String in ["stand", "walk", "sprint", "plant"]:
			var r := await _charge(move, cfg)
			var said := "%.0f damage in %d hits, %.1f m off when it blew after %.2f s, planted %.2f s" % [r.dmg, r.hits, r.off, r.took, r.planted]
			match move:
				"stand":
					_check("%s: standing takes the blast once" % tier, r.dmg > 30.0 and r.hits == 1, said)
					_check("%s: a ring as wide as the blast runs with it and closes" % tier, r.ring and r.closes and r.gone)
				"walk":
					print("NOTE %s: walking away: %s" % [tier, said])
				_:
					_check("%s: %s gets out" % [tier, move], r.blew and r.dmg == 0.0, said)
	await _two()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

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

## Co-op: the ring speaks to both players, so the blast has to.
func _two() -> void:
	var a := _player(Vector3(0, 0.05, 2.5))
	var b := _player(Vector3(3.5, 0.05, 0))
	var c := _player(Vector3(-6.0, 0.05, 0))
	var m: EnemyMauler = (load("res://scenes/enemies/mauler.tscn") as PackedScene).instantiate()
	add_child(m)
	for i in 4:
		await get_tree().physics_frame
	m.target = a
	m._detonate()
	var took: Array[float] = []
	for p: Node in [a, b, c]:
		took.append(500.0 - (p.get_node("Damageable") as Damageable).current_health)
	_check("everyone inside the ring takes the blast, whoever it chased, and nobody outside", took == ([42.0, 42.0, 0.0] as Array[float]), str(took))

func _charge(move: String, cfg: Dictionary) -> Dictionary:
	var p := _player(Vector3(0, 0.05, 20))
	var hp := p.get_node("Damageable") as Damageable
	var out := {"dmg": 0.0, "hits": 0, "off": 0.0, "took": 0.0, "planted": 0.0, "blew": false, "ring": false, "closes": false, "gone": false}
	hp.damaged.connect(func(a: float, _s: Node) -> void: out.dmg += a; out.hits += 1)
	var m: EnemyMauler = (load("res://scenes/enemies/mauler.tscn") as PackedScene).instantiate()
	m.set("_reaction_mult", float(cfg["reaction_mult"]))
	m.set("_speed_mult", float(cfg["speed_mult"]))
	m.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	add_child(m)
	m.global_position = Vector3(0, 0.1, 28)
	for i in 4:
		await get_tree().physics_frame
	m.target = p
	m.set_state(EnemyBase.State.CHASE)
	m.hp.current_health = m.hp.max_health * 0.2
	var cue := -1 if move == "plant" else 0
	var ran := false
	var first := -1.0
	for f in 420:
		await get_tree().physics_frame
		if not is_instance_valid(m) or m.state == EnemyBase.State.DEAD:
			out.blew = true
			out.took = f / 60.0
			break
		var pace := Vector2(m.velocity.x, m.velocity.z).length()
		ran = ran or pace > 4.0
		var near := m.global_position.distance_to(p.global_position)
		out.off = near
		if ran and pace < 2.0:
			out.planted += 1.0 / 60.0
			if cue < 0:
				cue = f
		var ring := get_tree().get_first_node_in_group("fuse_ring") as FuseRing
		if ring:
			out.ring = is_equal_approx(ring.reach, m.overload_radius)
			var now := ring._fuse.scale.x
			if first < 0.0:
				first = now
			out.closes = now < first * 0.7 or out.closes
		var want := 0.0
		if move != "stand" and cue >= 0 and f - cue >= int(REACT * 60.0):
			want = 5.5 if move == "walk" else 9.0
		p.velocity = Vector3(0, 0, -move_toward(absf(p.velocity.z), want, ACCEL / 60.0))
		p.move_and_slide()
	for i in 6:
		await get_tree().physics_frame
	out.gone = get_tree().get_first_node_in_group("fuse_ring") == null
	if is_instance_valid(m):
		m.queue_free()
	p.queue_free()
	for i in 4:
		await get_tree().physics_frame
	return out
