class_name FloorRoom
# @lat: [[meta-systems#Event Places]]
extends RefCounted
## Is there floor here, and room on it? For what an event lays out over some length of a
## level (GameOfLife's board, TrolleyProblem's rails, TextToRobot's desk). The navmesh alone does not say so: the
## baker lays it inside hollow crates as well, and up to half a metre above the floor it was
## baked from. tests/game_of_life_probe, tests/trolley_probe, tests/text_to_robot_probe.

## How high the navmesh lies at `at`. A world without one (some probes) has no say.
static func nav_height(world: World3D, at: Vector3) -> float:
	if NavigationServer3D.map_get_regions(world.navigation_map).is_empty():
		return at.y
	return NavigationServer3D.map_get_closest_point(world.navigation_map, at).y

## Navmesh at `at`, as high as `nav_y`. Quick, and not enough by itself.
static func level_with(world: World3D, at: Vector3, nav_y: float) -> bool:
	if NavigationServer3D.map_get_regions(world.navigation_map).is_empty():
		return true
	var on := NavigationServer3D.map_get_closest_point(world.navigation_map, at)
	return Vector2(on.x - at.x, on.z - at.z).length() < 0.5 and absf(on.y - nav_y) < 0.3

## The height of the floor under `at`, or NAN: nothing solid within `wide` / 2 of it from
## 0.45 to 1.45 m up, and a floor at most `off` higher or lower than `at`.
static func floor_at(world: World3D, at: Vector3, wide: float, off := 0.4) -> float:
	var space := world.direct_space_state
	var room := PhysicsShapeQueryParameters3D.new()
	var air := BoxShape3D.new()
	air.size = Vector3(wide, 1.0, wide)
	room.shape = air
	room.collision_mask = 1
	room.transform.origin = at + Vector3.UP * 0.95
	if not space.intersect_shape(room, 1).is_empty():
		return NAN
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN, 1))
	if hit.is_empty() or absf(hit["position"].y - at.y) > off:
		return NAN
	return hit["position"].y
