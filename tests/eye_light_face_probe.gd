extends Node3D
## A robot's EyeLight must not light its own face from point-blank (#565).
##
## The EyeLight is an omni light (no shadows) that throws the robot's menace
## colour on the floor and walls around it. Placed a few centimetres in front of
## a face plate, it lit that plate so hard that the REAPER's whole head read as a
## red lantern in play and its eye slits washed out. A light inside the head
## lights nothing outside it: every outer surface faces away from it.
##
## For the robots whose models this repository builds from primitives
## (tools/blender/build_*.py), after the model is fitted: no triangle of
## the robot's own meshes within NEAR metres of the light may both face it and
## be on the outside of the model. "Outside" means a ray along the triangle's
## normal leaves the robot without meeting another of its triangles; a face
## buried inside another primitive (a skull inside a hood) is lit and never
## seen, so it does not count. Headless, logic only.
##
## Downloaded models are not held to it, by a look call per robot (#569). Six
## of them fail it (alien passes, 55.5 cm2): breaker 133, leech 462, reward 596,
## whirlwind 644, sniper 984, fishbot 1147. Each was shot in a level it fights
## in at 5 and 12 m with its EyeLight where it is and moved back until it lit no
## outer face (enemy_in_level_shot --eye_move, one process): breaker, leech,
## reward and whirlwind look the same either way, the fishbot's fins and eye
## ring lose the cyan glow that makes it read, and the sniper's dome glow is the
## lamp its charge brightens (enemy_sniper.gd). None reads as the REAPER's did,
## a dark face plate whose eye slits washed out, so none was moved.
## -- ids=a,b measures any robots instead of BUILT (slow on dense meshes: the
## fishbot and whirlwind take minutes each).

const BUILT := ["reaper", "gunslinger", "howitzer"]

const NEAR := 0.2
## Small trim (teeth tops, a hood's inner rim) catches some light from any spot
## inside a detailed head; a face plate in front of the light is far more.
const MAX_LIT_CM2 := 60.0
const SETTLE_FRAMES := 8

var _fails: Array[String] = []

func _ready() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)
	var ids: Array = BUILT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("ids="):
			ids = Array(a.trim_prefix("ids=").split(","))
	var checked := 0
	for id in ids:
		var f: String = id + ".tscn"
		var e := (load("res://scenes/enemies/" + f) as PackedScene).instantiate() as Node3D
		add_child(e)
		for i in SETTLE_FRAMES:
			await get_tree().physics_frame
		var el := e.find_child("EyeLight", true, false) as OmniLight3D
		if el != null and el.light_energy > 0.0:
			checked += 1
			var lit := _facing_near(e, el.global_position)
			print("%s: %.1f cm2 of outer surface within %.2f m faces its EyeLight" % [f.get_basename(), lit, NEAR])
			if lit > MAX_LIT_CM2:
				_fails.append("%s: %.1f cm2 of outer surface within %.2f m faces its EyeLight (max %.0f)" % [f.get_basename(), lit, NEAR, MAX_LIT_CM2])
		e.queue_free()
		await get_tree().process_frame
	print("checked %d of %d robots with an EyeLight" % [checked, ids.size()])
	for m in _fails:
		print("FAIL ", m)
	print("RESULT ", "PASS" if _fails.is_empty() and checked > 0 else "FAIL")
	get_tree().quit()

## Area (cm2) of the outer triangles of the robot's visible meshes whose centre
## lies within NEAR of the light and whose outward side faces it.
func _facing_near(robot: Node, light: Vector3) -> float:
	var tris := PackedVector3Array()
	for node in robot.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var xf := mi.global_transform
		for p in mi.mesh.get_faces():
			tris.append(xf * p)
	var area := 0.0
	for i in range(0, tris.size() - 2, 3):
		var a := tris[i]
		var b := tris[i + 1]
		var c := tris[i + 2]
		var centre := (a + b + c) / 3.0
		if centre.distance_to(light) > NEAR:
			continue
		# Godot's front faces wind clockwise: the outward normal is (c-a)x(b-a).
		var normal := (c - a).cross(b - a)
		if normal.length_squared() < 1e-12:
			continue
		normal = normal.normalized()
		if normal.dot(light - centre) <= 0.0:
			continue
		if _escapes(tris, i, centre + normal * 0.002, normal):
			area += (c - a).cross(b - a).length() * 0.5
	return area * 10000.0

## Whether a ray from `from` along `dir` meets none of the robot's triangles
## (other than the one it starts on) within a metre.
func _escapes(tris: PackedVector3Array, skip: int, from: Vector3, dir: Vector3) -> bool:
	for j in range(0, tris.size() - 2, 3):
		if j == skip:
			continue
		var hit = Geometry3D.ray_intersects_triangle(from, dir, tris[j], tris[j + 1], tris[j + 2])
		if hit != null and from.distance_to(hit) < 1.0:
			return false
	return true
