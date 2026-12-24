class_name Invigilator
# @lat: [[level-system#The Training Loop]]
extends StaticBody3D
## The gun that watches the test yard. It looks along the yard, takes the first body
## it sees, you or a pupil, and does not let go of it: a charge you can hear, then a
## round every GAP until that body is down or has been out of sight for FORGET
## seconds. It cannot be hurt, and it takes being shot personally: whoever hit it
## last is who it turns to, if it can see them. So one of you can keep it busy.
## tests/school_level_probe.

signal locked(on: Node3D)
signal lost

const CHARGE := 0.7
const GAP := 0.2
const HIT := 11.0
const FORGET := 1.0
const SWEEP := 0.55             ## radians it looks to each side of the middle
const EYE := Color(1.0, 0.2, 0.12)
const CALM := Color(1.0, 0.72, 0.2)

var yard := Rect2()             ## x, z it can reach
var bodies := Callable()        ## func() -> Array[Node3D]
var target: Node3D
var charge := 0.0
var fired := 0
var _gap := 0.0
var _unseen := 0.0
var _seen_for := {}             ## body -> seconds in view
var _t := 0.0
var _head: Node3D
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _eye_mat: StandardMaterial3D

func _ready() -> void:
	add_to_group("invigilator")
	collision_layer = 1
	collision_mask = 0
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.invulnerable = true # its hits still reach notify_shield_hit
	add_child(hp)
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 1.0
	cs.shape = sp
	add_child(cs)
	_build()

func _build() -> void:
	_head = Node3D.new()
	add_child(_head)
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color(0.1, 0.02, 0.01)
	_eye_mat.emission_enabled = true
	_eye_mat.emission = CALM
	_eye_mat.emission_energy_multiplier = 3.0
	var hull := BoxSet.mat(Color(0.2, 0.22, 0.25), 0.4, 0.6)
	var ball := SphereMesh.new()
	ball.radius = 0.82
	ball.height = 1.64
	_part(ball, Vector3.ZERO, hull)
	var eye := SphereMesh.new()
	eye.radius = 0.4
	eye.height = 0.8
	_part(eye, Vector3(0, 0, -0.56), _eye_mat)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.4
	rim.outer_radius = 0.56
	_part(rim, Vector3(0, 0, -0.68), BoxSet.mat(BoxSet.DARK, 0.4, 0.5)).rotation.x = PI * 0.5
	for s: float in [-1.0, 1.0]:
		var tube := CylinderMesh.new()
		tube.top_radius = 0.12
		tube.bottom_radius = 0.12
		tube.height = 1.7
		_part(tube, Vector3(s * 0.72, -0.35, -0.8), BoxSet.mat(BoxSet.DARK, 0.35, 0.7)).rotation.x = PI * 0.5
	# It has its cap on: a flat board, a tassel.
	var board := BoxMesh.new()
	board.size = Vector3(1.9, 0.08, 1.9)
	_part(board, Vector3(0, 0.92, 0), BoxSet.mat(Color(0.05, 0.05, 0.07), 0.8)).rotation.y = PI * 0.25
	var cap := CylinderMesh.new()
	cap.top_radius = 0.62
	cap.bottom_radius = 0.7
	cap.height = 0.36
	_part(cap, Vector3(0, 0.72, 0), BoxSet.mat(Color(0.05, 0.05, 0.07), 0.8))
	var tassel := BoxMesh.new()
	tassel.size = Vector3(0.09, 0.6, 0.09)
	_part(tassel, Vector3(0.95, 0.62, -0.6), BoxSet.mat(BoxSet.YELLOW, 0.7))
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.05, 1.0)
	_beam = MeshInstance3D.new()
	_beam.mesh = bm
	_beam.top_level = true
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam.material_override = _beam_mat
	add_child(_beam)

func _part(m: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = at
	mi.material_override = mat
	_head.add_child(mi)
	return mi

func reset() -> void:
	target = null
	charge = 0.0
	_unseen = 0.0
	_seen_for.clear()

## Whoever shoots it gets its attention.
func notify_shield_hit(source: Variant) -> void:
	if source is Node3D and source != target and _sees(source):
		_take(source)

func _alive(b: Variant) -> bool:
	return is_instance_valid(b) and b.get("_dead") != true and b.get("broken") != true

func _sees(b: Node3D) -> bool:
	var p := b.global_position
	if not yard.has_point(Vector2(p.x, p.z)):
		return false
	var low := 0.62 if b.get("_is_crouching") == true or (b is Pupil and (b as Pupil)._body.scale.y < 0.8) else 1.0
	for y: float in [1.0, 1.55]:
		var q := PhysicsRayQueryParameters3D.create(global_position, p + Vector3.UP * y * low, 1, [get_rid()])
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return true
	return false

func _take(b: Node3D) -> void:
	target = b
	charge = 0.0
	_unseen = 0.0
	AudioBus.play_synth_at("charge", global_position, 0.0, 1.5)
	locked.emit(b)

func _physics_process(delta: float) -> void:
	_t += delta
	if not bodies.is_valid():
		return
	var seen: Array[Node3D] = []
	for b: Node3D in bodies.call():
		if _sees(b):
			seen.append(b)
			_seen_for[b] = float(_seen_for.get(b, 0.0)) + delta
		else:
			_seen_for.erase(b)
	if target != null and not _alive(target):
		target = null
		lost.emit()
	if target == null:
		# The one that has been in the open longest; of two, the nearer.
		var best: Node3D = null
		for b in seen:
			if best == null or float(_seen_for[b]) > float(_seen_for[best]) + 0.001 \
					or (is_equal_approx(_seen_for[b], _seen_for[best]) and b.global_position.distance_to(global_position) < best.global_position.distance_to(global_position)):
				best = b
		if best:
			_take(best)
	if target == null:
		_look(global_position + Vector3(sin(_t * 0.9) * 14.0, -global_position.y, 17.0 + 6.0 * cos(_t * 0.53)), CALM, 0.18, delta)
		return
	if target in seen:
		_unseen = 0.0
		charge = minf(CHARGE, charge + delta)
	else:
		_unseen += delta
		if _unseen >= FORGET:
			target = null
			lost.emit()
			return
	var chest := target.global_position + Vector3.UP * 1.0
	var hot := charge / CHARGE
	_look(chest, CALM.lerp(EYE, hot), 0.25 + 0.5 * hot, delta)
	_gap -= delta
	if charge >= CHARGE and _unseen == 0.0 and _gap <= 0.0:
		_gap = GAP
		_shoot(chest)

func _shoot(at: Vector3) -> void:
	fired += 1
	var side := _head.global_basis.x * (0.72 if fired % 2 == 0 else -0.72)
	var from := global_position + side - _head.global_basis.z * 1.6 - _head.global_basis.y * 0.35
	Pupil.streak(get_parent(), from, at, EYE, 0.12)
	AudioBus.play_synth_at("chaingun_fire", from, -2.0, 0.8)
	var hp := target.get_node_or_null("Damageable") as Damageable
	if hp:
		hp.apply_damage(HIT, self, false, global_position)

func _look(at: Vector3, c: Color, strength: float, delta: float) -> void:
	var to := Basis.looking_at(at - global_position, Vector3.UP)
	_head.global_basis = Basis(_head.global_basis.get_rotation_quaternion().slerp(to.get_rotation_quaternion(), minf(1.0, delta * 9.0)))
	_eye_mat.emission = c
	var end := at
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + (at - global_position) * 1.2, 1, [get_rid()])
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if not h.is_empty():
		end = h["position"]
	_beam.global_transform = Transform3D(Basis.looking_at(end - global_position, Vector3.UP), (global_position + end) * 0.5)
	_beam.scale = Vector3(1, 1, global_position.distance_to(end))
	_beam_mat.albedo_color = Color(c, strength)
