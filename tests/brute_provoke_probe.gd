extends Node3D
## Probe: what it takes to provoke a BRUTE's SHIELD RUSH, with the real guns
## (#482). 45 blocked damage set it off: one Breacher shell, one Maelstrom round,
## three from the M9 in 0.4 s, so "provoked" was a hair trigger on a 7 s timer.
## The count had no ceiling and forgot 6 a second, so one Devastator hit kept a
## BRUTE provoked for 47 s and it rushed long after the last shot. Now:
##   - every gun needs between half a second and 3 s of fire on the shield, and
##     three shots or more;
##   - one heavy hit, then nothing, never sets it off, also when the hit lands
##     while the last rush is still cooling down;
##   - it has forgotten all of it 5 s after the last shot;
##   - the shield shows it: a white-hot level climbs the slab as it heats, reaches
##     the top as it rushes, and sinks again when you stop;
##   - a shot that meets the slab on screen meets the robot: aimed at a 5 x 3 grid
##     over the slab from straight ahead, 10 of 15 went past it (the two outer corners
##     still do: the body is a capsule).
##   godot --headless --path . --audio-driver Dummy res://tests/brute_provoke_probe.tscn

const BRUTE := "res://scenes/enemies/brute.tscn"
const GUNS := ["pistol", "rifle", "shotgun", "magnum", "cascade", "sniper", "plasma", "devastator"]

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(160, 1, 160)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	for g: String in GUNS:
		await _gun(g)
	await _one_hit()
	await _level()
	await _slab()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## A brute at the origin facing a player 12 m off, awake and chasing it.
func _stage() -> Array:
	var b: EnemyBrute = (load(BRUTE) as PackedScene).instantiate()
	add_child(b)
	b.global_position = Vector3(0, 0.1, 0)
	var p := CharacterBody3D.new()
	p.add_to_group("player")
	p.collision_layer = 2
	var cs := CollisionShape3D.new()
	cs.shape = CapsuleShape3D.new()
	cs.position.y = 0.9
	p.add_child(cs)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 1e6
	p.add_child(d)
	add_child(p)
	d.current_health = 1e6
	p.global_position = Vector3(0, 0.05, -12)
	for i in 240:
		if b.target == p:
			break
		await get_tree().physics_frame
	b.hp.max_health = 1e6
	b.hp.current_health = 1e6
	b.stagger_threshold = 1e9
	return [b, p]

func _clear(s: Array) -> void:
	for n: Node in s:
		n.queue_free()
	for n in get_children():
		if n is Projectile:
			n.queue_free() # a bolt still in the air would heat the next brute
	await _ticks(4)

func _gun(g: String) -> void:
	var s := await _stage()
	var b: EnemyBrute = s[0]
	var p: CharacterBody3D = s[1]
	var cam := Camera3D.new()
	add_child(cam)
	var w: Weapon = (load("res://scenes/weapons/%s.tscn" % g) as PackedScene).instantiate()
	cam.add_child(w)
	await _ticks(20)
	var shots := [0]
	w.fired.connect(func(_w: Weapon) -> void: shots[0] += 1)
	w.mag = w.data.mag_size
	var t := 0
	while b.rush == EnemyBrute.Rush.NONE and t < 360:
		cam.global_position = p.global_position + Vector3(0, 1.6, 0)
		cam.look_at(b.global_position + Vector3.UP * 1.1) # its chest: the slab hangs to one side of the body that takes the hit
		w.try_fire(w._cooldown <= 0.0, true, cam, p) # a press per round, aimed
		await get_tree().physics_frame
		t += 1
	var sec := t / 60.0
	_check("%s: about a second of fire, three shots or more" % g, b.rush == EnemyBrute.Rush.TELL and sec >= 0.5 and sec <= 3.0 and shots[0] >= 3,
			"%d shots, %.2f s" % [shots[0], sec])
	cam.queue_free()
	await _clear(s)

## A Devastator round's worth on the shield, and then nothing.
func _one_hit() -> void:
	for cooling in [false, true]:
		var s := await _stage()
		var b: EnemyBrute = s[0]
		b.set("_rush_cd", 4.0 if cooling else 0.0)
		b.hp.apply_damage(330.0, s[1])
		var rushed := -1
		for i in 600:
			await get_tree().physics_frame
			# It walks up and slams meanwhile: hold it at a distance it could rush from.
			b.global_position = Vector3(0, b.global_position.y, 0)
			if b.rush != EnemyBrute.Rush.NONE:
				rushed = i
				break
		_check("one heavy hit%s and 10 s of quiet: no rush" % (" while the last rush cools down" if cooling else ""), rushed < 0,
				"" if rushed < 0 else "rushed %.1f s later" % (rushed / 60.0))
		await _clear(s)

func _height(b: EnemyBrute) -> float:
	var m := b.get_node_or_null("ShieldRig/ShieldHeat") as Node3D
	return m.scale.y if m and m.visible else 0.0

func _level() -> void:
	var s := await _stage()
	var b: EnemyBrute = s[0]
	_check("cold: nothing on the slab", _height(b) == 0.0)
	var seen: Array[float] = []
	for i in 40:
		if b.rush != EnemyBrute.Rush.NONE:
			break
		b.hp.apply_damage(20.0, s[1])
		await _ticks(12)
		seen.append(_height(b))
	var climbs := seen.size() >= 3
	for i in range(1, maxi(1, seen.size() - 1)):
		climbs = climbs and seen[i] > seen[i - 1]
	_check("the level climbs with every round", climbs, str(seen))
	_check("it is near the top the round before it rushes, and gone once orange says so", b.rush == EnemyBrute.Rush.TELL
			and seen.size() > 1 and seen[-2] > 0.75 and seen[-1] == 0.0, str(seen))
	await _clear(s)
	s = await _stage()
	b = s[0]
	for i in 3:
		b.hp.apply_damage(20.0, s[1])
		await _ticks(12)
	var hot := _height(b)
	await _ticks(300)
	_check("5 s of quiet and it is forgotten", hot > 0.4 and _height(b) == 0.0 and float(b.get("_provoked")) == 0.0, "%.2f to %.2f" % [hot, _height(b)])
	await _clear(s)

func _slab() -> void:
	var s := await _stage()
	var b: EnemyBrute = s[0]
	b.set_physics_process(false)
	await _ticks(2)
	var slab := b.get_node("ShieldRig/ShieldSlab") as MeshInstance3D
	var size: Vector3 = slab.mesh.get_aabb().size
	var eye: Vector3 = b.global_position - b.global_basis.z * 10.0 + Vector3.UP * 1.6
	var met := 0
	var rows: Array[String] = []
	for iy in 3:
		var row := ""
		for ix in 5:
			var at := slab.global_transform * Vector3((ix / 4.0 - 0.5) * size.x * 0.9, (0.5 - iy / 2.0) * size.y * 0.9, 0)
			var q := PhysicsRayQueryParameters3D.create(eye, eye + (at - eye) * 1.3, 4)
			var hit := get_world_3d().direct_space_state.intersect_ray(q)
			met += int(not hit.is_empty())
			row += "x" if not hit.is_empty() else "."
		rows.append(row)
	_check("a shot at the slab meets the robot, its two outer corners aside", met >= 13, "%d of 15: %s" % [met, " ".join(rows)])
	await _clear(s)
