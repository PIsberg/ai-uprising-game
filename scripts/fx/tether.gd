# @lat: [[enemies#Entangled Pairs]]
class_name Tether
extends MeshInstance3D
## A beam drawn between two points: a unit cylinder laid onto the line by `span`,
## one colour at each end (shaders/tether.gdshader). Visual only: whoever owns it
## decides what it does (Entangled, TwinDebate).

static var _mesh: CylinderMesh = null
var _mat: ShaderMaterial

static func make(a: Color, b: Color) -> Tether:
	if _mesh == null:
		_mesh = CylinderMesh.new()
		_mesh.top_radius = 1.0
		_mesh.bottom_radius = 1.0
		_mesh.height = 1.0
		_mesh.radial_segments = 8
		_mesh.rings = 0
		_mesh.cap_top = false
		_mesh.cap_bottom = false
	var t := Tether.new()
	t.mesh = _mesh
	t._mat = ShaderMaterial.new()
	t._mat.shader = preload("res://shaders/tether.gdshader")
	t.material_override = t._mat
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t.top_level = true # its ends are world points
	t.visible = false
	t.paint(a, b)
	return t

func paint(a: Color, b: Color) -> void:
	_mat.set_shader_parameter("col_a", a)
	_mat.set_shader_parameter("col_b", b)

## How bright it is, which way its beads run (-1 back, 0 both ways, 1 on) and the
## flash of a hit going through it.
func charge(power: float, flow: float = 0.0, jolt: float = 0.0) -> void:
	_mat.set_shader_parameter("power", power)
	_mat.set_shader_parameter("flow", flow)
	_mat.set_shader_parameter("jolt", jolt)

## Lay it from `a` to `b`, `width` m thick.
func span(a: Vector3, b: Vector3, width: float) -> void:
	var line := b - a
	var len := line.length()
	visible = len > 0.05
	if not visible:
		return
	var y := line / len
	var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
	var r := width * 0.5
	global_transform = Transform3D(Basis(x * r, line, x.cross(y) * r), (a + b) * 0.5)
	_mat.set_shader_parameter("len", len)
