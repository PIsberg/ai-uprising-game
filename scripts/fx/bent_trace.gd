class_name BentTrace
# @lat: [[level-system#The Hole in the Yard]]
extends MeshInstance3D
## A shot that went round a singularity (LightBend.path): one ribbon along its corners, that
## the round runs down and that fades behind it. A straight tracer would cut through the hole.

const SPEED := 150.0 ## m/s, as a straight tracer's bolt
const FADE := 0.35
const LIVE := 24     ## of them at once

static var _shader: Shader

static func spawn(host: Node, way: PackedVector3Array, color: Color, width: float) -> BentTrace:
	if host == null or way.size() < 2 or host.get_tree().get_node_count_in_group("bent_trace") >= LIVE:
		return null
	var t := BentTrace.new()
	t.add_to_group("bent_trace")
	host.add_child(t)
	t._draw_way(way, color, width)
	return t

func _draw_way(way: PackedVector3Array, color: Color, width: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else way[0] + Vector3.UP
	global_position = way[0]
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var far := 0.0
	for i in way.size():
		var on := (way[mini(i + 1, way.size() - 1)] - way[maxi(i - 1, 0)]).normalized()
		var side := on.cross(eye - way[i])
		side = side.normalized() if side.length() > 0.001 else Vector3.RIGHT
		if i > 0:
			far += way[i].distance_to(way[i - 1])
		for s: float in [-1.0, 1.0]:
			verts.append(way[i] - way[0] + side * s * width * 0.5)
			uvs.append(Vector2(far, s * 0.5 + 0.5))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	mesh = m
	if _shader == null:
		_shader = load("res://shaders/bent_trace.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("tint", color)
	mat.render_priority = 1 # over the lens it goes round
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var secs := far / SPEED
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("head", v), 0.0, far, secs)
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("fade", v), 1.0, 0.0, FADE)
	tw.tween_callback(queue_free)
