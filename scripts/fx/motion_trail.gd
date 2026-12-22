class_name MotionTrail
extends Trail3D
## A glowing ribbon behind something fast: an energy round, a scythe, a sword.
## Godot 4.8's Trail3D draws it; this adds the glow and lets it outlive what it
## follows.
##
## It is a sibling of what it follows, not a child: a round frees itself where it
## strikes and would take a child ribbon with it, and Trail3D clears itself when
## it is moved in the tree, so it cannot be handed over at that moment either.
## When the followed node goes, the ribbon stops growing, runs out and frees
## itself.
##
## `behind` makes a ribbon that faces the camera. `blade` makes one that keeps
## the blade's own plane: it spans the followed node's local `along` axis.

const SHADER := preload("res://shaders/motion_trail.gdshader")
const GROUP := &"motion_trail"

static var _mat: ShaderMaterial
static var _fade: Gradient
static var _taper: Curve

var _src: Node3D
var _offset := Transform3D.IDENTITY
var _left := -1.0 ## s until it frees itself, once what it follows is gone

## A ribbon `wide` m across that faces the camera, for a round or a thruster.
static func behind(src: Node3D, tint: Color, wide: float, life: float, at := Vector3.ZERO) -> MotionTrail:
	return _make(src, tint, wide, life, Transform3D(Basis.IDENTITY, at), MESH_ALIGNMENT_BILLBOARD)

## The sheet an edge sweeps out, from `root` to `tip` in `src`'s own space.
static func blade(src: Node3D, tint: Color, root: Vector3, tip: Vector3, life: float) -> MotionTrail:
	var x := (tip - root).normalized()
	var y := x.cross(Vector3.FORWARD if absf(x.dot(Vector3.FORWARD)) < 0.9 else Vector3.UP).normalized()
	var reach := (src.global_transform.basis * (tip - root)).length() if src.is_inside_tree() else root.distance_to(tip)
	var t := _make(src, tint, reach, life, Transform3D(Basis(x, y, x.cross(y)), (root + tip) * 0.5), MESH_ALIGNMENT_LOCAL)
	if t:
		t.width_curve = null # an edge leaves a sheet of one height
		t.min_section_length = 0.05
	return t

static func _make(src: Node3D, tint: Color, wide: float, life: float, offset: Transform3D, align: MeshAlignment) -> MotionTrail:
	if src == null or not src.is_inside_tree() or src.get_parent() == null:
		return null
	if _mat == null:
		_build_shared()
	var t := MotionTrail.new()
	t._src = src
	t._offset = offset
	t.top_level = true
	t.material_mode = MATERIAL_MODE_CUSTOM
	t.material = _mat
	t.mesh_alignment = align
	t.color = tint
	t.color_gradient = _fade
	t.width_curve = _taper
	t.width = wide
	t.lifetime = life
	t.min_section_length = 0.15
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t.process_priority = 100 # after the pose it follows is set
	t.add_to_group(GROUP)
	t._follow()
	src.get_parent().add_child(t)
	return t

static func _build_shared() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_fade = Gradient.new()
	_fade.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	_fade.colors = PackedColorArray([Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0.0)])
	_taper = Curve.new()
	_taper.add_point(Vector2(0.0, 1.0))
	_taper.add_point(Vector2(1.0, 0.15))

## Stop growing: what was drawn runs out, then the ribbon frees itself.
func release() -> void:
	if _left < 0.0:
		emitting = false
		_left = lifetime

func _follow() -> void:
	# Unscaled: a robot's bones carry its model's scale, and `width` is metres.
	global_transform = (_src.global_transform * _offset).orthonormalized()

func _process(delta: float) -> void:
	if _left < 0.0 and (not is_instance_valid(_src) or not _src.is_inside_tree()):
		release()
	if _left >= 0.0:
		_left -= delta
		if _left < 0.0:
			queue_free()
		return
	_follow()
