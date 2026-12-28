# @lat: [[enemies#Archetype Roster]]
class_name DiveLane
extends MeshInstance3D
## The strip of floor a SEEKER is about to dive along, lit from the moment its
## line is fixed (EnemySeeker.DIVE_COMMIT) until it has flown it: chevrons run
## the way it will fly, and the strip is as wide as its dive can hurt. A line
## drawn through the air would be seen end-on by the one player it matters to.
## Visual only. Group "dive_lane". (tests/seeker_dodge_probe)

const LIFT := 0.04 ## m over the floor
const REACH_DOWN := 6.0 ## m: over a deeper drop there is no floor to light

const CODE := "shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform float metres = 10.0;
uniform float fade = 1.0;
void fragment() {
	float side = abs(UV.x - 0.5) * 2.0;
	float chevron = step(0.55, fract(UV.y * metres * 0.7 - side * 0.6 + TIME * 5.0));
	float edge = smoothstep(0.9, 0.94, side);
	ALBEDO = mix(vec3(1.0, 0.16, 0.05), vec3(1.0, 0.55, 0.3), edge);
	ALPHA = fade * max(edge * 0.95, chevron * 0.55 + 0.12);
}"

static var _shader: Shader

## Light the floor under the line `from`..`to`, `wide` metres across, for
## `seconds`. Null where there is no floor under one of its ends.
static func light(world: Node3D, from: Vector3, to: Vector3, wide: float, seconds: float) -> DiveLane:
	var scene := world.get_tree().current_scene
	var a: Variant = _floor(world, from)
	var b: Variant = _floor(world, to)
	if scene == null or a == null or b == null or (b as Vector3).distance_to(a) < 0.5:
		return null
	var way: Vector3 = b - a
	var lane := DiveLane.new()
	lane.add_to_group("dive_lane")
	var quad := PlaneMesh.new()
	quad.size = Vector2(wide, way.length())
	lane.mesh = quad
	lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("metres", way.length())
	lane.material_override = mat
	scene.add_child(lane)
	lane.global_transform = Transform3D(Basis.looking_at(way.normalized()), (a + b) * 0.5 + Vector3.UP * LIFT)
	var tw := lane.create_tween()
	tw.tween_interval(seconds)
	tw.tween_method(func(f: float) -> void: mat.set_shader_parameter("fade", f), 1.0, 0.0, 0.15)
	tw.tween_callback(lane.queue_free)
	return lane

static func _floor(world: Node3D, at: Vector3) -> Variant:
	var q := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * REACH_DOWN, 1)
	return world.get_world_3d().direct_space_state.intersect_ray(q).get("position")
