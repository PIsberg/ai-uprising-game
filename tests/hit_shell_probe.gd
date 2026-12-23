extends Node3D
## Probe: a shot at the part of a robot that stands outside its movement capsule
## meets the robot (HitShell), and nothing but a shot does.
##   - A Magnum round, a Tesla beam and a plasma bolt aimed at a SENTINEL's head
##     each hurt it (all three flew through), and the Magnum's pays the headshot
##     that its belly used to; the same for the MAULER.
##   - A sniper round through two heads in line hits each once.
##   - A rocket on the head hurts it once, not once per shape.
##   - Every box in HitShell.BOXES belongs to a scene and answers from the front
##     and the side with the robot as the collider.
##   - A dead, cloaked or hijacked robot's shell lets a shot by.
##   - The shell does not walk: a SENTINEL fits under a bar at its head's height.
##   godot --headless --path . --audio-driver Dummy res://tests/hit_shell_probe.tscn

const DIST := 9.0
var ok := true
var cam: Camera3D
var me: CharacterBody3D

func _check(what: String, good: bool, detail := "") -> void:
	ok = ok and good
	print("%s %s %s" % ["PASS" if good else "FAIL", what, detail])

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _robot(id: String, at: Vector3) -> EnemyBase:
	var e: EnemyBase = (load("res://scenes/enemies/%s.tscn" % id) as PackedScene).instantiate()
	add_child(e)
	e.global_position = at
	e.rotation.y = PI # face the camera at +Z
	e.set_physics_process(false)
	await _ticks(3)
	e.hp.max_health = 1e6
	e.hp.current_health = 1e6
	return e

## Fire `gun` once at `at`; what each of `robots` took, hit by hit.
func _shoot(gun: String, at: Vector3, robots: Array, held := 1) -> Array:
	cam.global_position = Vector3(at.x, at.y, DIST)
	cam.look_at(at)
	var w: Weapon = (load("res://scenes/weapons/%s.tscn" % gun) as PackedScene).instantiate()
	cam.add_child(w)
	await _ticks(20)
	w.mag = w.data.mag_size
	w.data = w.data.duplicate()
	w.data.spread_deg = 0.0
	var took := []
	for r: EnemyBase in robots:
		var hits := []
		took.append(hits)
		r.hp.damaged.connect(func(a: float, _s: Node) -> void: hits.append(a))
	for i in held:
		w.try_fire(true, true, cam, me)
		await _ticks(1)
	w.try_fire(false, true, cam, me)
	await _ticks(40)
	for r: EnemyBase in robots:
		for c in r.hp.damaged.get_connections():
			if (c["callable"] as Callable).is_custom():
				r.hp.damaged.disconnect(c["callable"])
	w.queue_free()
	await _ticks(2)
	return took

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	cam = Camera3D.new()
	add_child(cam)
	me = CharacterBody3D.new()
	me.collision_layer = 0
	add_child(me)
	for id: String in ["sentinel", "mauler"]:
		var e := await _robot(id, Vector3.ZERO)
		var head := e.global_position + Vector3.UP * e.head_y()
		var crown: Array = (await _shoot("magnum", head, [e]))[0]
		var belly: Array = (await _shoot("magnum", Vector3(0, 1.2, 0), [e]))[0]
		_check("%s: a Magnum round at its head hurts it" % id, crown.size() == 1, str(crown))
		_check("%s: and pays the headshot its belly does not" % id, crown.size() == 1 and belly.size() == 1
				and crown[0] > belly[0] * 1.3, "%s against %s" % [crown, belly])
		_check("%s: a Tesla beam at its head hurts it" % id, not (await _shoot("tesla", head, [e], 20))[0].is_empty())
		_check("%s: a plasma bolt at its head hurts it" % id, not (await _shoot("plasma", head, [e]))[0].is_empty())
		var blank: Array[String] = []
		for gun: String in ["plasma", "omega", "swarm", "tempest", "devastator"]:
			if (await _shoot(gun, head, [e]))[0].is_empty():
				blank.append(gun)
		_check("%s: so does every gun that throws a round" % id, blank.is_empty(), str(blank))
		if id == "sentinel":
			var rocket: Array = (await _shoot("devastator", head, [e]))[0]
			_check("a rocket on its head hurts it once", rocket.size() == 1, str(rocket))
			var two := await _robot(id, Vector3(0, 0, -5))
			var through := await _shoot("sniper", head, [e, two])
			_check("a round through two heads hits each once", through[0].size() == 1 and through[1].size() == 1, str(through))
			two.free()
			for off: int in [0, 2]:
				e.collision_layer = off
				var q := PhysicsRayQueryParameters3D.create(head + Vector3(0, 0, 9), head - Vector3(0, 0, 9), 5)
				_check("on layer %d its shell lets a shot by" % off, HitShell.ray(get_world_3d().direct_space_state, q).is_empty())
			e.collision_layer = 4
			var bar := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			cs.shape = BoxShape3D.new()
			(cs.shape as BoxShape3D).size = Vector3(6, 0.5, 0.5)
			bar.add_child(cs)
			add_child(bar)
			bar.global_position = Vector3(0, 2.6, 3)
			await _ticks(2)
			_check("it walks under a bar at its head's height", not e.test_move(e.global_transform.translated(Vector3.UP * 0.1), Vector3(0, 0, 6)))
			bar.free()
		e.free()
	# A round hurts through its blast, and a blast finds robots by their capsule: on
	# the biggest shell every gun's blast still reaches it.
	var o := await _robot("overseer", Vector3.ZERO)
	await _ticks(150) # through its gate
	o.global_position = Vector3.ZERO
	var corner: Array[String] = []
	for gun: String in ["plasma", "omega", "swarm", "tempest", "devastator"]:
		var n: int = (await _shoot(gun, o.global_position + Vector3(1.75, 7.6, 0), [o]))[0].size()
		if n == 0:
			corner.append(gun)
	_check("a round on the far corner of the OVERSEER's hull hurts it", corner.is_empty(), "nothing from %s" % [corner])
	o.free()
	var bad: Array[String] = []
	for id: String in HitShell.BOXES:
		if not ResourceLoader.exists("res://scenes/enemies/%s.tscn" % id):
			bad.append(id + " (no scene)")
			continue
		var e := await _robot(id, Vector3.ZERO)
		for b: Array in HitShell.BOXES[id]:
			for d: Vector3 in [Vector3(0, 0, 1), Vector3(1, 0, 0)]:
				var c: Vector3 = e.global_transform * (b[0] as Vector3)
				var q := PhysicsRayQueryParameters3D.create(c + d * 9.0, c, 5)
				if HitShell.ray(get_world_3d().direct_space_state, q).get("collider") != e:
					bad.append(id)
		e.free()
		await _ticks(1)
	_check("all %d shells answer as their robot, front and side" % HitShell.BOXES.size(), bad.is_empty(), str(bad))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
