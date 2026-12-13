extends Node3D
## Probe: where a PALM Cannon SHOVE lands a robot (#547). palm_shove_probe reads
## the throw on sleeping androids; it never lets one land. #547 asks whether a
## shove off a deck or into a hazard bed works, and whether it counts as an
## environmental kill. With the real gun and real, awake androids:
##   - a robot 4 m in front on an 8 m deck that ends 1.5 m behind it is thrown
##     off, falls, dies of the fall and pays an environmental kill ("fall");
##   - a robot 4 m in front on the floor, a lava bed starting 3 m behind it,
##     lands in the bed, melts and pays an environmental kill ("lava");
##   - a robot 4 m in front with open floor behind it lands clean and lives.
##   godot --headless --path . --audio-driver Dummy res://tests/palm_shove_land_probe.tscn

const GUN := "res://scenes/weapons/salvage_palm.tscn"
const ANDROID := "res://scenes/enemies/android.tscn"

var ok := true
var w: Weapon
var cam: Camera3D
var shooter: Node3D
var alt := false
var clock := 0.0
var kills: Array = [] ## [kind, pos]

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _process(delta: float) -> void:
	clock += delta
	if w == null:
		return
	w.try_alt_fire(alt, delta, cam, shooter)
	w.try_fire(false, false, cam, shooter)

func _wait(sec: float) -> void:
	var until := clock + sec
	while clock < until:
		await get_tree().process_frame

func _box(size: Vector3, pos: Vector3) -> void:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	add_child(b)
	b.global_position = pos

func _robot(pos: Vector3) -> Node3D:
	var e := (load(ANDROID) as PackedScene).instantiate() as Node3D
	add_child(e)
	e.global_position = pos
	return e

## Stand at `at` (feet) facing -Z, tap SHOVE once, then watch `e` for `sec`.
func _shove_and_watch(at: Vector3, e: Node3D, sec: float) -> Dictionary:
	cam.global_position = at + Vector3(0, 1.6, 0)
	shooter.global_position = at
	w._cooldown = 0.0
	w.mag = w.data.mag_size
	kills.clear()
	await _wait(0.3) # let the robot settle on its feet
	alt = true
	await _wait(0.06)
	alt = false
	var low := 999.0
	var until := clock + sec
	while clock < until and is_instance_valid(e):
		await get_tree().process_frame
		low = minf(low, e.global_position.y)
		if not (e.get_node("Damageable") as Damageable).is_alive() and not kills.is_empty():
			break
	var alive := is_instance_valid(e) and (e.get_node("Damageable") as Damageable).is_alive()
	return {"alive": alive, "low": low, "kinds": kills.map(func(k: Array) -> String: return k[0]),
		"pos": e.global_position if is_instance_valid(e) else Vector3.ZERO}

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	GameState.environmental_kill.connect(func(kind: String, p: Vector3) -> void: kills.append([kind, p]))
	_box(Vector3(300, 1, 300), Vector3(0, -0.5, 0))
	shooter = Node3D.new()
	shooter.add_to_group("player")
	add_child(shooter)
	cam = Camera3D.new()
	add_child(cam)
	var scene := (load(GUN) as PackedScene).instantiate()
	cam.add_child(scene)
	await get_tree().process_frame
	await _wait(0.4)
	w = scene as Weapon

	# A deck 8 m up, its edge 1.5 m behind the robot.
	_box(Vector3(8, 1, 9.5), Vector3(0, 7.5, -0.75)) # top y 8, z +4 .. -5.5
	var on_deck := _robot(Vector3(0, 8.05, -4))
	var r1 := await _shove_and_watch(Vector3(0, 8.0, 0), on_deck, 5.0)
	_check("shoved off an 8 m deck it falls to the floor", r1.low < 1.0, "lowest y %.1f" % r1.low)
	_check("and dies of the fall", not r1.alive)
	_check("which pays an environmental kill (fall)", "fall" in r1.kinds, str(r1.kinds))

	# A lava bed on the floor, 3 m behind the robot (z -7 .. -17).
	var bed := LavaHazard.new()
	bed.size = Vector2(8, 10)
	add_child(bed)
	bed.global_position = Vector3(60, 0, -12)
	await _wait(0.2)
	var by_lava := _robot(Vector3(60, 0.05, -4))
	var r2 := await _shove_and_watch(Vector3(60, 0, 0), by_lava, 8.0)
	_check("shoved toward a lava bed it lands in it", r2.pos.z < -7.0 or not r2.alive, "at z %.1f" % r2.pos.z)
	_check("and melts", not r2.alive)
	_check("which pays an environmental kill (lava)", "lava" in r2.kinds, str(r2.kinds))

	# Open floor behind: a clean landing.
	var open := _robot(Vector3(-60, 0.05, -4))
	var r3 := await _shove_and_watch(Vector3(-60, 0, 0), open, 3.0)
	_check("on open floor it lands clean and lives", r3.alive and r3.kinds.is_empty(), "%s, %s" % [r3.alive, r3.kinds])
	print("  landed: deck run low y %.1f; lava run z %.1f; open run z %.1f" % [r1.low, r2.pos.z, r3.pos.z])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
