class_name ReachRing
extends MeshInstance3D
## A thin ring on the floor that shows how far something reaches: a nova's flash
## (burst) or an armed mine's trigger (stand). Unshaded, no shadow, no light.
## Group "reach_ring", meta "radius" (m). tests/nova_fire_probe, arc_mine_probe.

const WIDTH := 0.09 ## m of rim
const LIFT := 0.04 ## m over the floor

## A ring of `radius` round the floor under `at` that runs out to its full size
## in the first half of `secs`, then fades. Nothing over a void.
static func burst(host: Node3D, at: Vector3, radius: float, color: Color, secs: float) -> void:
	var scene := host.get_tree().current_scene
	var floor_y := floor_under(host, at)
	if scene == null or is_nan(floor_y):
		return
	var r := _make(radius, color)
	scene.add_child(r)
	r.global_position = Vector3(at.x, floor_y + LIFT, at.z)
	r.scale = Vector3(0.05, 0.15, 0.05)
	var tw := r.create_tween()
	tw.tween_property(r, "scale", Vector3(1.0, 0.15, 1.0), secs * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(r.material_override, "albedo_color:a", 0.0, secs * 0.5)
	tw.tween_callback(r.queue_free)

## The ring where a sphere of `reach` round `on` meets the floor below it, as a
## child of `on`. Null when the floor is out of reach.
static func stand(on: Node3D, reach: float, color: Color) -> ReachRing:
	var at := on.global_position
	var floor_y := floor_under(on, at)
	if is_nan(floor_y) or at.y - floor_y >= reach:
		return null
	var down := maxf(0.0, at.y - floor_y)
	var r := _make(sqrt(reach * reach - down * down), color)
	r.top_level = true # level with the floor, however the round lies
	on.add_child(r)
	r.global_transform = Transform3D(Basis.from_scale(Vector3(1.0, 0.15, 1.0)), Vector3(at.x, floor_y + LIFT, at.z))
	return r

## Height of the world under `at`, NAN when there is none within 8 m.
static func floor_under(host: Node3D, at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.1, at + Vector3.DOWN * 8.0, 1)
	var hit := host.get_world_3d().direct_space_state.intersect_ray(q)
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y

static func _make(radius: float, color: Color) -> ReachRing:
	var r := ReachRing.new()
	r.add_to_group("reach_ring")
	r.set_meta("radius", radius)
	var tm := TorusMesh.new()
	tm.inner_radius = radius - WIDTH
	tm.outer_radius = radius
	tm.rings = 48
	tm.ring_segments = 6
	r.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Deep in hue, or a pale gun colour washes out to white on a pale floor; a
	# little over 1, so it blooms on a dark one.
	var c := Color.from_hsv(color.h, maxf(color.s, 0.85), 1.0)
	m.albedo_color = Color(c.r * 1.3, c.g * 1.3, c.b * 1.3, 0.9)
	r.material_override = m
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return r
