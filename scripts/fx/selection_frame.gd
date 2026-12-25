class_name SelectionFrame
extends MeshInstance3D
## An image editor's selection in the air: marching ants round what is being edited, the prompt
## typed over it, and noise that thickens inside until the edit is made (Watermark).

const SHADER := preload("res://shaders/marching_ants.gdshader")

var says := ""
var size := 2.6
var _mat: ShaderMaterial
var _text: Label3D

func _init(prompt: String = "", wide: float = 2.6, tint: Color = Color.WHITE) -> void:
	says = prompt
	size = wide
	var q := QuadMesh.new()
	q.size = Vector2(wide, wide) * 1.1
	mesh = q
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = wide
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.render_priority = 20
	_mat.set_shader_parameter("size", wide * 1.1)
	_mat.set_shader_parameter("tint", tint)
	material_override = _mat
	_text = Label3D.new()
	_text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_text.no_depth_test = true
	_text.double_sided = false
	_text.font_size = 44
	_text.outline_size = 14
	_text.pixel_size = 0.0075
	_text.modulate = tint
	_text.position.y = wide * 0.55 + 0.28
	_text.render_priority = 21
	_text.outline_render_priority = 20
	add_child(_text)

## `k`: how much of the edit is done, 0 to 1.
func show_done(k: float) -> void:
	_text.text = says.left(ceili(says.length() * clampf(k * 2.2, 0.0, 1.0))) + ("_" if fposmod(k * 9.0, 1.0) < 0.5 else " ")
	_mat.set_shader_parameter("noise", smoothstep(0.15, 1.0, k))
	_mat.set_shader_parameter("close_in", 1.0 - smoothstep(0.0, 0.25, k))

## The edit is made and the noise clears, or it is called off and all of it goes at once.
func close(made: bool = true) -> void:
	_text.visible = false
	var tw := create_tween()
	if made:
		_mat.set_shader_parameter("ants", 0.0)
		tw.tween_method(func(v: float) -> void: _mat.set_shader_parameter("noise", v), 1.0, 0.0, 0.45)
	else:
		_mat.set_shader_parameter("noise", 0.0)
		tw.tween_property(self, "scale", Vector3.ONE * 1.35, 0.12)
	tw.tween_callback(queue_free)
