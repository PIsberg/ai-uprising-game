# @lat: [[enemies#Hit Shell]]
class_name HitShell
extends StaticBody3D
## The parts of a robot that stand outside its movement capsule, made solid to
## shots and to nothing else. The capsule is what walks: widen or raise it and
## the robot jams in doorways it used to pass. But it was also all a bullet
## could hit, and it ended at a SENTINEL's chest: a 3.9 m robot over a 1.95 m
## capsule, so every shot at its head flew through (tools/hitbox_coverage.tscn
## measured 25% of the SENTINEL's picture solid, 29% of the MAULER's).
##
## The shell sits on a layer of its own (LAYER), so blasts, melee, traps and
## shoves still find each robot once, by its capsule. A direct shot looks for it
## through ray(), which hands back the robot as the collider.

const LAYER := 1 << 8 ## physics layer 9, "enemy_shell"
## robot scene -> boxes [centre, size] in its own space, from
## tools/hitbox_coverage.tscn -- fit=1. Heads, shoulders and backs; not thin arms.
const BOXES := {
	"android": [[Vector3(0, 1.85, 0.05), Vector3(0.57, 0.51, 0.54)]],
	"bowler": [[Vector3(0, 2.28, 0.18), Vector3(1.58, 0.66, 0.81)]],
	"brute": [[Vector3(0, 2.05, 0.16), Vector3(1.41, 0.62, 0.72)]],
	"diffusion": [[Vector3(0, 2.33, 0), Vector3(1.64, 0.46, 1.44)]],
	"forkbomb": [[Vector3(0, 1.23, 0.18), Vector3(1.5, 0.48, 0.8)]],
	"gunner": [[Vector3(0, 2.37, -0.1), Vector3(1.6, 0.54, 1.2)]],
	"hunter": [[Vector3(0, 1.53, 0.38), Vector3(2.1, 1.61, 2.31)]],
	"mauler": [[Vector3(0, 2.53, 0), Vector3(1.73, 1.17, 1.73)],
		[Vector3(0.82, 0.61, -0.32), Vector3(0.87, 1.3, 0.91)],
		[Vector3(-0.91, 0.74, -0.3), Vector3(0.61, 1.21, 0.87)]],
	"sycophant": [[Vector3(0, 1.83, 0), Vector3(1.25, 0.85, 1.25)]],
	"shoggoth": [[Vector3(0, 0.95, 0), Vector3(1.75, 1.7, 1.75)]],
	"optic": [[Vector3(0, 1.27, 0.23), Vector3(1.04, 0.84, 1.15)]],
	"overfitter": [[Vector3(0, 1.92, 0.75), Vector3(1.34, 0.31, 1.18)]],
	"overseer": [[Vector3(0, 6.33, 0.16), Vector3(3.86, 3.44, 3.33)]],
	"raptor": [[Vector3(0, 0.64, 0.3), Vector3(1.97, 0.41, 1.3)]],
	"ravager": [[Vector3(0, 1.76, 0.02), Vector3(2.99, 1.03, 2.18)],
		[Vector3(0, 2.16, 0), Vector3(1.65, 1.92, 2.14)]],
	"reward": [[Vector3(0, 0.95, -0.11), Vector3(0.69, 0.93, 0.39)]],
	"ripper": [[Vector3(0, 1.29, 0.18), Vector3(1.71, 0.52, 0.91)]],
	"rollback": [[Vector3(0, 2.38, 0.05), Vector3(2.45, 1.99, 1.39)]],
	"sentinel": [[Vector3(0, 3.02, 0), Vector3(2.01, 1.32, 1.96)],
		[Vector3(0.96, 0.86, -0.37), Vector3(0.44, 1.23, 0.93)],
		[Vector3(-1.06, 0.93, -0.34), Vector3(0.44, 1.08, 0.88)]],
	"skitter": [[Vector3(0, 0.54, 0.09), Vector3(0.67, 0.22, 0.35)]],
	"sniper": [[Vector3(0, 1.27, 0), Vector3(1.35, 0.39, 1.0)]],
	"spider": [[Vector3(0, 1.1, 0.64), Vector3(1.24, 0.63, 1.32)]],
	"terminator": [[Vector3(0, 1.31, -0.1), Vector3(1.3, 0.47, 0.6)]],
	"warbot": [[Vector3(0, 1.25, 0.02), Vector3(1.63, 0.83, 1.06)]],
	"warmech": [[Vector3(0, 2.34, 0.1), Vector3(2.7, 1.59, 2.03)]],
}

## Give `robot` its shell, if its scene has one.
static func fit(robot: CollisionObject3D) -> void:
	var boxes: Array = BOXES.get(robot.scene_file_path.get_file().get_basename(), [])
	if boxes.is_empty():
		return
	var shell := HitShell.new()
	shell.name = "HitShell"
	shell.collision_layer = LAYER
	shell.collision_mask = 0
	for b: Array in boxes:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[1]
		cs.shape = box
		cs.position = b[0]
		shell.add_child(cs)
	robot.add_child(shell)

## Its picture has been made `k` times as big (GenePool; ModelMerge, more than once): so is
## what a shot can hit. A robot with no shell of its own gets one, as big as its body has grown to.
static func grow(robot: CollisionObject3D, k: float) -> void:
	var shell := robot.get_node_or_null("HitShell") as HitShell
	if shell == null:
		if k <= 1.0:
			return # still all inside its own capsule
		shell = HitShell.new()
		shell.name = "HitShell"
		shell.collision_layer = LAYER
		shell.collision_mask = 0
		robot.add_child(shell)
	for cs: CollisionShape3D in shell.find_children("*", "CollisionShape3D", false, false):
		_scale(cs.shape, k) # one shape to one robot (fit, and below)
		cs.position *= k
	if k <= 1.0 or shell.has_meta("body"):
		return
	shell.set_meta("body", true) # from here on its body grows with the boxes
	for own: CollisionShape3D in robot.find_children("*", "CollisionShape3D", false, false):
		if own.shape == null:
			continue
		var big := own.shape.duplicate() as Shape3D
		if not _scale(big, k):
			continue
		var cs := CollisionShape3D.new()
		cs.shape = big
		cs.transform = own.transform
		cs.position *= k
		shell.add_child(cs)

static func _scale(s: Shape3D, k: float) -> bool:
	if s is BoxShape3D:
		(s as BoxShape3D).size *= k
	elif s is SphereShape3D:
		(s as SphereShape3D).radius *= k
	elif s is CapsuleShape3D:
		var c := s as CapsuleShape3D
		if k > 1.0: # the height before the radius, which may not pass half of it
			c.height *= k
		c.radius *= k
		if k < 1.0:
			c.height *= k
	else:
		return false
	return true

## A direct shot: the first thing `q` meets, a robot's shell counting as the robot
## (that is the `collider` and `rid` in the answer). A shell takes a shot only
## when the shot looks for the layer its robot is on now, so one that is dead,
## cloaked, burrowed or hijacked is passed like its capsule; excluding the robot
## excludes its shell.
static func ray(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D) -> Dictionary:
	var wants := q.collision_mask
	if wants & 4 == 0:
		return space.intersect_ray(q)
	q.collision_mask = wants | LAYER
	var out := {}
	while true:
		out = space.intersect_ray(q)
		var shell := out.get("collider") as HitShell
		if shell == null:
			break
		var robot := shell.get_parent() as CollisionObject3D
		if robot.collision_layer & wants and not q.exclude.has(robot.get_rid()):
			out["collider"] = robot
			out["rid"] = robot.get_rid()
			break
		q.exclude = q.exclude + [shell.get_rid()]
	q.collision_mask = wants
	return out
