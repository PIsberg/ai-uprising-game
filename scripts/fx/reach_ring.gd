# @lat: [[weapons#Alt-Fire]]
class_name ReachRing
extends MeshInstance3D
## A thin ring on the floor that shows how far something reaches: a nova's flash
## (burst) or an armed mine's trigger (stand). lay() also puts the robots' own
## floor warnings on the floor. Unshaded, no shadow, no light.
## Group "reach_ring", meta "radius" (m). tests/nova_fire_probe, arc_mine_probe, floor_mark_probe.

const WIDTH := 0.09 ## m of rim
const LIFT := 0.04 ## m over the floor

## A ring of `radius` round the floor under `at` that runs out to its full size
## in the first half of `secs`, then fades. Nothing over a void.
static func burst(host: Node3D, at: Vector3, radius: float, color: Color, secs: float) -> void:
	var scene := host.get_tree().current_scene
	if scene == null or floor_under(host, at).is_empty():
		return
	var r := _make(radius, color)
	scene.add_child(r)
	lay(r, at, radius, LIFT)
	r.scale = Vector3(0.05, 0.15, 0.05)
	var tw := r.create_tween()
	tw.tween_property(r, "scale", Vector3(1.0, 0.15, 1.0), secs * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(r.material_override, "albedo_color:a", 0.0, secs * 0.5)
	tw.tween_callback(r.queue_free)

## The ring where a sphere of `reach` round `on` meets the floor below it, as a
## child of `on`. Null when the floor is out of reach.
static func stand(on: Node3D, reach: float, color: Color) -> ReachRing:
	var at := on.global_position
	var hit := floor_under(on, at)
	if hit.is_empty():
		return null
	var n: Vector3 = hit["normal"]
	var down := maxf(0.0, (at - (hit["position"] as Vector3)).dot(n)) # along the slope's normal
	if down >= reach:
		return null
	var r := _make(sqrt(reach * reach - down * down), color)
	r.top_level = true # flat on the floor, however the round lies
	on.add_child(r)
	r.global_transform = Transform3D(_upright(n) * Basis.from_scale(Vector3(1.0, 0.15, 1.0)), at - n * (down - LIFT))
	return r

const FLOOR_REACH := 30.0 ## m: a boss that hovers rings the floor below it too
const TILT_MAX := 4.0 ## m: a wider ring reaches past the slope it is centred on, and stays level

## Puts `node`, a floor mark of `radius`, on the floor under `at`, `lift` over
## it, tilted to the slope there. Over a void it is left at `at`. Call it with
## the node in the tree and before scaling it. (tests/floor_mark_probe)
static func lay(node: Node3D, at: Vector3, radius: float, lift: float) -> void:
	var hit := floor_under(node, at)
	var on: Vector3 = hit.get("position", at)
	var n: Vector3 = hit.get("normal", Vector3.UP) if radius <= TILT_MAX else Vector3.UP
	node.global_transform = Transform3D(_upright(n), on + n * lift)

## The world under `at` (intersect_ray's answer), empty when there is none within
## FLOOR_REACH. It starts 0.6 m up: feet on a slope can be a little inside it.
static func floor_under(host: Node3D, at: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.6, at + Vector3.DOWN * FLOOR_REACH, 1)
	return host.get_world_3d().direct_space_state.intersect_ray(q)

static func _upright(n: Vector3) -> Basis:
	return Basis(Quaternion(Vector3.UP, n)) if n.dot(Vector3.UP) > 0.3 else Basis()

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
