extends Node3D
## Probe: what stands in a robot's way is in its map. The navmesh is baked from what hangs under
## the level's NavigationRegion3D; whatever a system builds beside it is invisible to the bake, and
## robots walk into it and stay there until they are shaken loose (EnemyBase's stuck recovery).
## (1) every level: no solid at least 0.55 m wide and deep stands on floor that the navmesh says is free.
##     A system's own solid gets there by the group "nav_solid" (LevelBuilder._carve_solids).
## (2) an ANDROID walks from one side of a robot's tank, a core and a phone to the other by itself, in
##     the time that the way round it takes.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/nav_solids_probe.tscn [-- only=<level>]

const LevelIds := preload("res://tests/level_ids.gd")
## Not in the way of a robot, or not for long: script or node name -> why.
const FREE := {
	"ConvoyRide": "the flatbed moves",
	"StampPress": "it goes up and down, and robots are meant to be under it",
	"DriveTray": "it slides in and out",
	"GiantMouse": "the hand moves it",
	"TargetDummy": "nobody walks on the range",
	"SchoolDoor": "it opens",
	"MuseumGate": "it opens",
	"ChessPiece": "it goes from square to square",
	"AlphaGo": "its stones come and go, and no robot plays",
	"Breakout": "its bricks go, and no robot is behind them",
	"ForgetfulWorld": "its cells come and go, and every robot there flies",
}
## The past is on 03:13's side of TimeSlip, and the navmesh is NOW's on purpose.
const PAST := ["restore"]

var ok := true
var _one := ""

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_one = a.substr(5)
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	var looked := 0
	for id: String in LevelIds.all(PAST):
		if _one != "" and id != _one:
			continue
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		await _ticks(40)
		var found := _hidden(lvl)
		looked += found[0]
		_check((found[1] as Array).is_empty(), id, ", ".join(found[1]))
		if id == "mistral":
			await _walk(lvl, (lvl.find_children("*", "ExpertRouter", true, false)[0] as ExpertRouter).experts[1].tank, "a tank", Vector3(0, 0, 3.4))
		elif id == "hivemind":
			await _walk(lvl, lvl.find_children("*", "ObjectiveCore", true, false)[0], "a core", Vector3(0, 0, 3.0))
		elif id == "uplink":
			await _walk(lvl, lvl.find_children("*", "ContextWindow", true, false)[0].find_children("*", "StaticBody3D", false, false)[3], "a phone", Vector3(0, 0, 2.6))
		LevelIds.unload(lvl)
		await _ticks(3)
	_check(looked > 20 or _one != "", "solids beside the navmesh looked at", "(%d)" % looked)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## [how many solids stand beside the region, those of them that the navmesh runs through]
func _hidden(lvl: Node) -> Array:
	var regions := lvl.find_children("*", "NavigationRegion3D", true, false)
	if regions.is_empty():
		return [0, []]
	var region := regions[0] as NavigationRegion3D
	var map := region.get_navigation_map()
	var n := 0
	var bad: Array[String] = []
	for b: StaticBody3D in lvl.find_children("*", "StaticBody3D", true, false):
		if b.collision_layer & 1 == 0 or region.is_ancestor_of(b) or _free(b, lvl):
			continue
		for cs: CollisionShape3D in b.find_children("*", "CollisionShape3D", false, false):
			if cs.shape == null or cs.disabled:
				continue
			var own := cs.shape.get_debug_mesh().get_aabb()
			var box: AABB = cs.global_transform * own
			if box.position.y > 1.2 or box.end.y < 0.45 or minf(own.size.x, own.size.z) < 0.35 or maxf(own.size.x, own.size.z) < 0.55:
				continue
			n += 1
			var at := box.get_center()
			at.y = maxf(box.position.y, 0.0) + 0.1
			var p := NavigationServer3D.map_get_closest_point(map, at)
			if Vector2(p.x - at.x, p.z - at.z).length() < 0.2 and absf(p.y - at.y) < 0.6:
				bad.append("%s %.1f x %.1f m at (%.0f, %.0f)" % [_whose(b, lvl), own.size.x, own.size.z, at.x, at.z])
	return [n, bad]

func _whose(b: Node, lvl: Node) -> String:
	var n := b
	while n != null and n != lvl:
		var s := n.get_script() as Script
		if s and s.get_global_name() != &"":
			return s.get_global_name()
		n = n.get_parent()
	return String(b.name)

func _free(b: Node, lvl: Node) -> bool:
	var n := b
	while n != null and n != lvl:
		var s := n.get_script() as Script
		if FREE.has(String(n.name).rstrip("0123456789")) or (s and FREE.has(String(s.get_global_name()))):
			return true
		n = n.get_parent()
	return false

## From one side of `solid` to the other, along `way`, by an ANDROID with nothing else on its mind.
func _walk(lvl: Node, solid: Node3D, name: String, way: Vector3) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	for s in lvl.find_children("*", "EnemySpawner", true, false):
		s.queue_free()
	await _ticks(2)
	var worst := 0.0
	for i in 4:
		var side := way if i % 2 == 0 else -way
		var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
		e.position = solid.global_position + side
		e.position.y = 0.05
		lvl.add_child(e)
		await _ticks(3)
		e.driver = self
		_goal = solid.global_position - side
		_goal.y = 0.0
		var t := 0.0
		while t < 12.0 and Vector2(e.global_position.x - _goal.x, e.global_position.z - _goal.z).length() > 1.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
		worst = maxf(worst, t)
		e.queue_free()
		await _ticks(2)
	_check(worst < 2.1, "an ANDROID gets to the other side of %s" % name, "(the slowest of 4 took %.1f s)" % worst)

var _goal := Vector3.ZERO

func drive(robot: EnemyBase, delta: float) -> void:
	robot._move_toward(_goal, delta)
	robot._apply_gravity(delta)
	robot.move_and_slide()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
