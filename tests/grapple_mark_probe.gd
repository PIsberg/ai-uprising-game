extends Node3D
## Probe: a pad you can only reach with the hook says so (#521). Level 1's
## GRAPPLE PAD was a plain grey slab 5 m up, and a new player had no reason to
## look at it. A platform with `"grapple": true` now gets a GrappleMark: a lip in
## the blue of the hook's own crosshair mark, and beads climbing to it from the
## street. In the built level, with the real player:
##   - the marked pad has one mark, sitting on it, with nothing solid in it;
##   - it is seen from the way through the level: walking the navmesh path from
##     the spawn by way of the objective to the exit, the mark is ahead of the player and in the
##     open for at least SEEN_FOR metres;
##   - it flares while the crosshair is on it and the hook reaches, not else;
##   - it goes quiet for good once the player has stood on the pad.
## Timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/grapple_mark_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
const SEEN_FOR := 15.0 ## m of the route
const AHEAD := 50.0 ## degrees either side of the walking direction: on the screen at 16:10
const FAR := 60.0 ## m

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _quiet() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.process_mode = Node.PROCESS_MODE_DISABLED
		if e is CollisionObject3D:
			(e as CollisionObject3D).collision_layer = 0

func _look(p: CharacterBody3D, at: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	var d := at - cam.global_position
	p.rotation.y = atan2(-d.x, -d.z)
	(p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

## Metres of the walk with the pad's lip ahead and in the open, and the first of them.
func _seen_from(path: PackedVector3Array, pad: Vector3, half: float) -> Vector2:
	var space := get_world_3d().direct_space_state
	var seen := 0.0
	var walked := 0.0
	var first := -1.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var n := maxi(1, int(ceil(a.distance_to(b))))
		for k in n:
			var at := a.lerp(b, float(k) / n)
			var step := a.distance_to(b) / n
			walked += step
			var eye := at + Vector3.UP * 1.3
			var to := pad - eye
			var dir := b - a
			var off := Vector2(dir.x, dir.z).angle_to(Vector2(to.x, to.z))
			if to.length() > FAR or absf(rad_to_deg(off)) > AHEAD:
				continue
			var open := 0
			for c: Vector3 in [Vector3(half, 0, half), Vector3(-half, 0, half), Vector3(half, 0, -half), Vector3(-half, 0, -half)]:
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, pad + c * 1.05, 1)).is_empty():
					open += 1
			if open >= 1:
				seen += step
				if first < 0.0:
					first = walked
	return Vector2(seen, first)

func _run() -> void:
	seed(7)
	var lvl: Node = (load("res://scenes/levels/level_01.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _frames(150)
	_quiet()
	var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
	p.set("_god", true)
	GameState.set_state(GameState.State.PLAYING)
	var def := LevelDefs.get_def("01")
	var pad: Dictionary = {}
	for e: Dictionary in def["platforms"]:
		if e.get("grapple", false):
			pad = e
	var top: Vector3 = pad["pos"] + Vector3.UP * (pad["size"] as Vector3).y * 0.5
	var half: float = (pad["size"] as Vector3).x * 0.5
	var map := get_world_3d().navigation_map
	var stops: Array = [p.global_position, def["tasks"][0]["pos"], def["exit"]]
	var path := PackedVector3Array()
	for i in 2:
		path.append_array(NavigationServer3D.map_get_path(map, NavigationServer3D.map_get_closest_point(map, stops[i]), NavigationServer3D.map_get_closest_point(map, stops[i + 1]), true))
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	var seen := _seen_from(path, top, half)
	_check("the way through the level walks into sight of it", seen.x >= SEEN_FOR, "%.0f m of %.0f m, first after %.0f m" % [seen.x, length, seen.y])
	var marks := get_tree().get_nodes_in_group("grapple_mark")
	_check("the pad has one mark", marks.size() == 1, "%d" % marks.size())
	if marks.is_empty():
		_done(lvl)
		return
	var m := marks[0] as GrappleMark
	_check("it sits on the pad's lip", m.global_position.distance_to(top) < 0.05, "%s, pad top %s" % [m.global_position, top])
	_check("nothing in it is solid", m.find_children("*", "CollisionObject3D", true, false).is_empty())
	# From the street, 11 m out.
	p.global_position = Vector3(top.x - 9.0, 0.2, top.z + 9.0)
	p.velocity = Vector3.ZERO
	await _frames(20)
	_look(p, Vector3(top.x - 9.0, 1.0, top.z + 40.0))
	await _frames(40)
	_check("calm with the crosshair elsewhere", not m.is_lit())
	_look(p, top + Vector3(-half, -0.2, half))
	await _frames(40)
	_check("it flares when the hook reaches it", m.is_lit(), "reach %s" % p.get("_grapple_valid"))
	p.global_position = Vector3(top.x - 40.0, 0.2, top.z + 40.0)
	await _frames(20)
	_look(p, top + Vector3(-half, -0.2, half))
	await _frames(40)
	_check("not from out of the hook's reach", not m.is_lit())
	_check("still calling before anyone has been up", not m.is_found())
	p.velocity = Vector3.ZERO
	p.global_position = top + Vector3.UP * 0.1
	await _frames(40)
	_check("quiet once the player has stood on it", m.is_found())
	_done(lvl)

func _done(lvl: Node) -> void:
	LevelIds.unload(lvl)
	await _frames(3)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
