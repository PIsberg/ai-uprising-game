extends Node3D
## Probe: the ribbons fast things leave (scripts/fx/motion_trail.gd, Trail3D).
## (1) a round in flight drags a ribbon as long as it flew in TRAIL_LIFE, beside
##     it in the tree and not under it;
## (2) the round goes: the ribbon stays, runs out, and frees itself;
## (3) a parked round's ribbon runs out (a stuck mine glows alone);
## (4) the HUNTER's real dash sweeps one sheet per scythe, each lying along its
##     blade, and both are gone after it; none before the dash;
## (5) each of the RONIN's cuts sweeps a sheet that lies along the blade;
## (6) a drone's streak follows it, and goes with it.
##   godot --headless --path . --audio-driver Dummy res://tests/motion_trail_probe.tscn

var _fails := 0
var _checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])

func _done() -> void:
	print("%d checks, %d failed" % [_checks, _fails])
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(1 if _fails else 0)

func _trails() -> Array:
	var out := []
	for t in get_tree().get_nodes_in_group(MotionTrail.GROUP):
		if is_instance_valid(t) and not t.is_queued_for_deletion():
			out.append(t)
	return out

func _wait(s: float) -> void:
	var left := s
	while left > 0.0:
		await get_tree().process_frame
		left -= get_process_delta_time()

func _ready() -> void:
	process_priority = 1000
	_run.call_deferred()

## A trail grows when a frame is about to be drawn, and a headless run draws none.
func _process(delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		RenderingServer.force_draw(false, delta)
	late.emit()

## After every other node's _process: the pose a frame is drawn with.
signal late

func _round() -> Node3D:
	var p := load("res://scenes/weapons/projectile_plasma.tscn").instantiate() as Node3D
	add_child(p)
	p.global_position = Vector3(0, 40, 0)
	p.launch(Vector3(20, 0, 0), self, 1.0, 0.0, 0.0)
	return p

func _run() -> void:
	await _rounds()
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	cs.shape = box
	cs.position.y = -0.5
	floor_body.add_child(cs)
	var nav := NavigationRegion3D.new()
	add_child(nav)
	nav.add_child(floor_body)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.navigation_mesh = nm
	nav.bake_navigation_mesh(false)
	var player := CharacterBody3D.new()
	player.add_to_group("player")
	player.collision_layer = 2
	player.collision_mask = 1
	var pc := CollisionShape3D.new()
	pc.shape = CapsuleShape3D.new()
	pc.position.y = 1.0
	player.add_child(pc)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 1e9
	player.add_child(d)
	add_child(player)
	for i in 10:
		await get_tree().physics_frame
	await _hunter(player)
	await _ronin(player)
	await _drone()
	_done()

func _rounds() -> void:
	var p := _round()
	await _wait(0.6)
	var t := _trails()
	_check("a round in flight drags one ribbon", t.size() == 1, str(t.size()))
	if t.size() != 1:
		return
	var tr: MotionTrail = t[0]
	var want: float = 20.0 * p.TRAIL_LIFE
	var got := tr.get_current_length()
	_check("as long as it flew in TRAIL_LIFE", got > want * 0.7 and got < want * 1.4, "(%.2f m, want about %.2f)" % [got, want])
	_check("beside the round, not under it", tr.get_parent() == p.get_parent())
	p.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check("the round went, its ribbon stays", is_instance_valid(tr) and tr.get_current_length() > 1.0)
	await _wait(tr.lifetime + 0.3 if is_instance_valid(tr) else 0.6)
	_check("and runs out and frees itself", _trails().is_empty(), str(_trails().size()))
	p = _round()
	await _wait(0.3)
	p.set_physics_process(false)
	await _wait(0.8)
	t = _trails()
	_check("a parked round's ribbon runs out", t.size() == 1 and t[0].get_current_length() < 0.3,
			"(%.2f m)" % (t[0].get_current_length() if t.size() == 1 else -1.0))
	p.queue_free()
	await _wait(0.8)

## The angle between a sheet's height (its X) and the blade it follows, degrees.
func _off(t: MotionTrail, blade: Node3D, along: Vector3) -> float:
	var a := t.global_basis.x.normalized()
	var b := (blade.global_basis * along).normalized()
	return rad_to_deg(acos(clampf(absf(a.dot(b)), 0.0, 1.0)))

func _hunter(player: Node3D) -> void:
	player.global_position = Vector3(0, 0.1, -13)
	var h := load("res://scenes/enemies/hunter.tscn").instantiate() as EnemyBase
	add_child(h)
	h.global_position = Vector3(0, 0.1, 0)
	h.set("_dash_cd", 1.0)
	for i in 10:
		await get_tree().physics_frame
	h.target = player
	h.set_state(EnemyBase.State.CHASE)
	_check("the HUNTER sweeps nothing before it dashes", _trails().is_empty(), str(_trails().size()))
	for i in 600:
		await get_tree().physics_frame
		if float(h.get("_lunge_time")) > 0.0:
			break
	await _wait(0.2)
	var sheets := _trails().filter(func(t: MotionTrail) -> bool: return t.mesh_alignment == LineBase3D.MESH_ALIGNMENT_LOCAL)
	_check("the dash sweeps a sheet per scythe", sheets.size() == 2, str(sheets.size()))
	for t: MotionTrail in sheets:
		var s := signf((t.get("_src") as Node3D).name.ends_with("R") as int - 0.5)
		var off := _off(t, t.get("_src"), Vector3(0.88 * s, 0.24, 1.07))
		_check("it lies along the blade", off < 3.0, "(%.1f deg off, %.1f m)" % [off, t.get_current_length()])
		_check("and is metres long", t.get_current_length() > 1.0)
	for i in 240:
		await get_tree().physics_frame
		if float(h.get("_lunge_time")) <= 0.0:
			break
	h.set("_dash_cd", 99.0)
	await _wait(0.6)
	sheets = _trails().filter(func(t: MotionTrail) -> bool: return t.mesh_alignment == LineBase3D.MESH_ALIGNMENT_LOCAL)
	_check("gone after the dash", sheets.is_empty(), str(sheets.size()))
	h.queue_free()
	await _wait(0.6)

func _ronin(player: Node3D) -> void:
	player.global_position = Vector3(0, 0.1, -2.4)
	var r := load("res://scenes/enemies/ronin.tscn").instantiate() as EnemyBase
	add_child(r)
	r.global_position = Vector3(0, 0.1, 0)
	for i in 10:
		await get_tree().physics_frame
	r.target = player
	r.set_state(EnemyBase.State.CHASE)
	var longest := 0.0
	var worst := 0.0
	var idle := 0
	for i in 900:
		await late
		var c := float(r.get("_combo_t"))
		var t: Variant = r.get("_trail")
		if is_instance_valid(t):
			longest = maxf(longest, t.get_current_length())
			worst = maxf(worst, _off(t, r.get("_blade"), Vector3.UP))
		elif c < 0.0:
			idle += 1
		if longest > 0.0 and c < 0.0:
			break
	_check("the RONIN's cut sweeps a sheet", longest > 0.5, "(%.2f m)" % longest)
	_check("along the blade, all the way", worst < 12.0, "(%.1f deg off at worst)" % worst)
	_check("and none with the blade at rest", idle > 0)
	r.queue_free()
	await _wait(0.6)

func _drone() -> void:
	var dr := load("res://scenes/enemies/drone.tscn").instantiate() as EnemyBase
	add_child(dr)
	dr.set_physics_process(false)
	var x := 0.0
	while x < 6.0:
		await get_tree().process_frame
		x += 10.0 * get_process_delta_time()
		dr.global_position = Vector3(x, 6, 0)
	var t := _trails()
	_check("a swooping drone streaks", t.size() == 1 and t[0].get_current_length() > 2.0,
			"(%d, %.2f m)" % [t.size(), t[0].get_current_length() if t.size() else 0.0])
	dr.queue_free()
	await _wait(0.9)
	_check("and the streak goes with it", _trails().is_empty(), str(_trails().size()))
