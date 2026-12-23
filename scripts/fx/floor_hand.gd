class_name FloorHand
extends Node3D
## MANUS's other hand: five servo fingers that come up through the deck round a
## ring and shut on whatever stands in it (EnemyManus._begin_grab). They rise
## open while the ring warns, snap to at the end of it, and either sink with
## their catch or stay clenched on nothing for as long as the arm is stuck.
## Visual only: the grab asks its own ring who is inside.
## Group "floor_hand". (tests/manus_grab_probe)

const FINGERS := 5
const JOINTS := [1.15, 0.95, 0.75] ## m of each segment, root to tip
const OPEN := [-0.35, 0.5, 0.55]   ## rad each joint leans in, spread to catch
const SHUT := [0.85, 0.75, 0.75]
const SNAP := 0.07 ## s
const SINK := 0.28 ## s
const DEPTH := 3.0 ## m they start under the floor

var robot: EnemyBase = null
var _knuckles: Array[Node3D] = [] ## every joint, finger by finger
var _lamp: StandardMaterial3D
var _bed: Node3D
var _sinking := false

## A hand round `radius` metres of floor under `at`, fully up after `tell` s.
static func reach(on: EnemyBase, at: Vector3, radius: float, tell: float) -> FloorHand:
	var scene := on.get_tree().current_scene
	if scene == null:
		return null
	var h := FloorHand.new()
	h.robot = on
	scene.add_child(h)
	ReachRing.lay(h, at, radius, 0.0)
	var to := on.global_position - at
	h._build(radius, atan2(to.x, to.z) + PI / FINGERS) # a gap towards the arm: its core stays in sight
	h._bed.position.y = -DEPTH
	var tw := h.create_tween()
	tw.tween_property(h._bed, "position:y", 0.0, tell * 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return h

func _ready() -> void:
	add_to_group("floor_hand")

## The arm is gone or has lost its blow (an EMP, a hijack): so has the hand.
func _physics_process(_delta: float) -> void:
	if not is_instance_valid(robot) or robot.state == EnemyBase.State.DEAD or robot.base_owns_tick():
		sink()

## Shut the fingers, hold them so for `hold` seconds, then sink.
func shut(hold: float) -> void:
	if _sinking:
		return
	var tw := create_tween().set_parallel(true)
	for i in _knuckles.size():
		tw.tween_property(_knuckles[i], "rotation:x", float(SHUT[i % JOINTS.size()]), SNAP)
	tw.tween_property(_lamp, "emission_energy_multiplier", 9.0, SNAP)
	tw.chain().tween_property(_lamp, "emission_energy_multiplier", 1.5, maxf(hold - SNAP, 0.01))
	tw.chain().tween_callback(sink)

func sink() -> void:
	if _sinking:
		return
	_sinking = true
	remove_from_group("floor_hand")
	var tw := create_tween()
	tw.tween_property(_bed, "position:y", -DEPTH, SINK).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(queue_free)

func _build(radius: float, first: float) -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.42, 0.45, 0.5)
	steel.metallic = 0.45
	steel.roughness = 0.4
	_lamp = StandardMaterial3D.new()
	_lamp.albedo_color = Color(1.0, 0.45, 0.1)
	_lamp.emission_enabled = true
	_lamp.emission = Color(1.0, 0.45, 0.1)
	_lamp.emission_energy_multiplier = 3.5
	_bed = Node3D.new()
	add_child(_bed)
	for f in FINGERS:
		var a := first + TAU * float(f) / FINGERS
		var root := Node3D.new()
		root.position = Vector3(sin(a), 0.0, cos(a)) * radius
		root.rotation.y = a + PI # its +Z looks at the middle, so leaning in is +X
		_bed.add_child(root)
		var on := root
		for j in JOINTS.size():
			var length: float = JOINTS[j]
			var wide := 0.42 - 0.09 * j
			var joint := Node3D.new()
			if j > 0:
				joint.position.y = JOINTS[j - 1]
			joint.rotation.x = OPEN[j]
			on.add_child(joint)
			_knuckles.append(joint)
			var bone := CylinderMesh.new()
			bone.radial_segments = 6
			bone.rings = 1
			bone.bottom_radius = wide * 0.5
			bone.top_radius = 0.02 if j == JOINTS.size() - 1 else wide * 0.38
			bone.height = length
			_part(joint, bone, steel, length * 0.5)
			var knuckle := SphereMesh.new()
			knuckle.radius = wide * 0.52
			knuckle.height = wide * 1.04
			knuckle.radial_segments = 10
			knuckle.rings = 5
			_part(joint, knuckle, _lamp, 0.0)
			on = joint

func _part(on: Node3D, mesh: PrimitiveMesh, mat: Material, y: float) -> void:
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position.y = y
	on.add_child(mi)
