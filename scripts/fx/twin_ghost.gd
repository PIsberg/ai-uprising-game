# @lat: [[enemies#Entangled Pairs]]
class_name TwinGhost
extends Node3D
## Where one half of an Entangled pair went down, while the other is rebuilding it:
## its shape printed from the feet up, a ring on the floor that closes with it, and
## the seconds left over it. `show_done` moves all three.

const HEIGHT := 1.9
const RING := 1.7 ## m, radius of the ring on the floor

var _body_mat: ShaderMaterial
var _ring_mat: ShaderMaterial
var _count: Label3D
var _shown := -1

static func make(color: Color) -> TwinGhost:
	var g := TwinGhost.new()
	g._build(color)
	return g

func _build(color: Color) -> void:
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = preload("res://shaders/twin_ghost.gdshader")
	_body_mat.set_shader_parameter("col", color)
	_body_mat.set_shader_parameter("height", HEIGHT)
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.42
	cm.height = HEIGHT
	cm.radial_segments = 20
	cm.rings = 5
	body.mesh = cm
	body.material_override = _body_mat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.position.y = HEIGHT * 0.5
	add_child(body)
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = preload("res://shaders/resync_ring.gdshader")
	_ring_mat.set_shader_parameter("col", color)
	var ring := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * RING * 2.0
	ring.mesh = pm
	ring.material_override = _ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = 0.05
	add_child(ring)
	_count = Label3D.new()
	_count.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_count.no_depth_test = true # behind a wall is where you need to know
	_count.font_size = 96
	_count.pixel_size = 0.008
	_count.outline_size = 18
	_count.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	_count.modulate = color.lerp(Color.WHITE, 0.2) * 1.4 # HDR: Label3D takes fog
	_count.position.y = HEIGHT + 0.75
	add_child(_count)

## `done` 0..1 of the way back, `left` seconds to go; `held` while the clock stands
## still (the half that rebuilds it is stunned or was turned).
func show_done(done: float, left: float, held: bool) -> void:
	_body_mat.set_shader_parameter("done", done)
	_ring_mat.set_shader_parameter("done", done)
	var n := ceili(left)
	if n != _shown:
		_shown = n
		_count.text = str(n)
		_count.scale = Vector3.ONE * (1.5 if n <= 3 else 1.0)
	_count.modulate.a = 0.35 if held else 1.0
