class_name BodyKit
extends RefCounted
## Bolt-on parts for a robot, hung on the bones of its animated model and moved
## by its own script, so the body shows what the robot is doing: the WARMECH's
## recoil spades, the HUNTER's scythes, the SNIPER's rails.
##
## A kit is a small GLB (assets/models/robots/kits, built by
## tools/blender/build_kits.py) named on the scene's RobotModel (`kit`). Its
## top-level nodes are the parts. Each carries the bone it rides in its glTF
## extras ({"bone": "Head"}), and is modelled where it sits on the robot
## standing in the first frame of its idle clip: the enemy's BODY frame, in
## metres, -Z ahead. RobotModel mounts it before it restyles materials and
## before EnemyBase collects meshes, so tint, hit flash, dissolve and culling
## treat a part like the rest of the robot, and a severed limb takes its parts
## along (its bone's scale collapses).
##
## A part's own origin is its hinge. `pose`, `turn` and `slide` move it from
## where it was modelled, in body axes at rest, so a script writes "0.4 m
## forward" whatever the bone, the rig's scale or the model's facing are.
## Visual only: no part has collision, and none moves a hitbox or a muzzle's
## line of fire.

const FORWARD := Vector3.FORWARD
const LAMP_STEP := 0.02 ## a lamp's level is written only when it moved this much

var parts := {}   ## name -> MeshInstance3D
var _rest := {}   ## name -> Transform3D
var _lamps := {}  ## "name/which" -> the level last written
var _flames := {} ## names `flame` has driven

## Hang `scene`'s parts on `model`. `idle` is applied first: it is the pose the
## parts were modelled against. Returns null when the model has no skeleton.
static func mount(model: Node3D, body: Node3D, scene: PackedScene, anim: AnimationPlayer, idle: String) -> BodyKit:
	var sk := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null or scene == null:
		return null
	if anim and anim.has_animation(idle):
		anim.play(idle)
		anim.seek(0.0, true)
	var kit := BodyKit.new()
	var src := scene.instantiate()
	var to_skel := sk.global_transform.affine_inverse() * body.global_transform
	var mounts := {} # bone -> the body frame at rest, riding that bone
	for part in src.get_children():
		var extras: Dictionary = part.get_meta(&"extras", {})
		var bone := String(extras.get("bone", ""))
		var idx := sk.find_bone(bone)
		if idx < 0:
			push_error("BodyKit: %s has no bone '%s' for %s" % [body.name, bone, part.name])
			continue
		if not mounts.has(bone):
			var att := BoneAttachment3D.new()
			att.name = "Kit_" + bone.replace(".", "_")
			att.bone_name = bone
			sk.add_child(att)
			var m := Node3D.new()
			m.name = "BodyFrame"
			m.transform = sk.get_bone_global_pose(idx).affine_inverse() * to_skel
			att.add_child(m)
			mounts[bone] = m
		src.remove_child(part)
		_disown(part)
		(mounts[bone] as Node3D).add_child(part)
		kit._register(part)
	src.free()
	return kit

static func _disown(n: Node) -> void:
	n.owner = null
	for c in n.get_children():
		_disown(c)

func _register(n: Node) -> void:
	if n is MeshInstance3D:
		parts[String(n.name)] = n
		_rest[String(n.name)] = (n as Node3D).transform
	for c in n.get_children():
		_register(c)

func has(part: String) -> bool:
	return is_instance_valid(parts.get(part))

func part(part_name: String) -> MeshInstance3D:
	return parts.get(part_name) as MeshInstance3D if has(part_name) else null

## Turn the part about its hinge by `turned`, move it by `offset` (m) and
## scale it, all from where it was modelled.
func pose(part_name: String, turned: Basis, offset := Vector3.ZERO, scaled := Vector3.ONE) -> void:
	if not has(part_name):
		return
	var r: Transform3D = _rest[part_name]
	(parts[part_name] as Node3D).transform = Transform3D(turned * r.basis * Basis.from_scale(scaled), r.origin + offset)

func turn(part_name: String, axis: Vector3, angle: float, offset := Vector3.ZERO) -> void:
	pose(part_name, Basis(axis, angle), offset)

func slide(part_name: String, offset: Vector3) -> void:
	pose(part_name, Basis.IDENTITY, offset)

## Metres (of the body's own scale) of free space ahead of `from` along `dir`,
## up to `reach`, for a part that would otherwise stand through a wall. The look
## starts `behind` m back, inside the robot: a ray that begins past a wall's face
## does not see it.
static func clear_ahead(body: Node3D, from: Vector3, dir: Vector3, reach: float, behind: float) -> float:
	var size := maxf(body.scale.z, 0.01)
	var q := PhysicsRayQueryParameters3D.create(from - dir * behind * size, from + dir * reach * size, 1)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(q)
	return reach if hit.is_empty() else ((hit["position"] as Vector3) - from).dot(dir) / size

## A jet's flame at `size` of its built length. The wreck puts it out (`douse`).
func flame(part_name: String, size: float) -> void:
	_flames[part_name] = true
	grow(part_name, size)

## RobotModel's power-down: a dead robot burns nothing.
func douse() -> void:
	for f: String in _flames:
		grow(f, 0.0)

## Scale a part about its hinge: hidden at nothing.
func grow(part_name: String, size: float) -> void:
	var mi := part(part_name)
	if mi == null:
		return
	mi.visible = size > 0.04
	if mi.visible:
		pose(part_name, Basis.IDENTITY, Vector3.ZERO, Vector3.ONE * size)

## How far the part has moved and turned from where it was modelled (probes).
func offset_of(part_name: String) -> Vector3:
	return (parts[part_name] as Node3D).position - (_rest[part_name] as Transform3D).origin if has(part_name) else Vector3.ZERO

func angle_of(part_name: String) -> float:
	if not has(part_name):
		return 0.0
	var a := (_rest[part_name] as Transform3D).basis.get_rotation_quaternion()
	return a.angle_to((parts[part_name] as Node3D).basis.get_rotation_quaternion())

## Set a lamp surface to `level` times the glow it was built with (0 = dark).
## `which` counts the part's lamp surfaces in the order they were built.
func lamp(part_name: String, level: float, which := 0) -> void:
	var mi := part(part_name)
	if mi == null or mi.mesh == null:
		return
	var key := "%s/%d" % [part_name, which]
	if absf(float(_lamps.get(key, -1.0)) - level) < LAMP_STEP:
		return
	_lamps[key] = level
	var n := 0
	for s in mi.mesh.get_surface_count():
		var built := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if built == null or not RobotModel._is_lamp(built):
			continue
		if n == which:
			# The override is RobotModel's own copy. A KillFx dissolve or the
			# quantizer's shader may stand in for it: leave those alone.
			var live := mi.get_surface_override_material(s) as BaseMaterial3D
			if live:
				live.emission_energy_multiplier = built.emission_energy_multiplier * level
			return
		n += 1

func lamp_level(part_name: String, which := 0) -> float:
	return float(_lamps.get("%s/%d" % [part_name, which], 1.0))

## A quality change rebuilt the materials: the next `lamp` writes again.
func forget_lamps() -> void:
	_lamps.clear()
