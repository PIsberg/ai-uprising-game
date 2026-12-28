class_name StrikeZone
extends Node3D
## A lit piece of floor where a blow is about to land, filling up as the wind-up
## runs out: a sector for a swing (it turns with the robot, as the swing does), a
## lane for a lunge (it points at the target), a disc for a slam or an eruption
## (EnemyBase.spawn_ground_warning). A 10 m boss rears its claw above the top of
## the screen; the floor is what a player at its feet can see.
##
## The zone goes out when its robot dies or the base class takes the tick over
## (an EMP, a hijack: the blow is lost). A disc for something already in the air
## has no robot and stays. Group "strike_zone". (tests/smasher_tell_probe)

const LIFT := 0.07 ## m over the floor
const EDGE := 0.14 ## m of outline
const FLASH := 0.06 ## s it flares as the blow lands
const FADE := 0.12

enum Shape { DISC, SECTOR, LANE }

var robot: EnemyBase = null: ## whose blow it is; null when nothing can call it off
	set(who):
		robot = who
		_owned = is_instance_valid(who)
var _owned := false ## a freed robot reads as null, so this remembers there was one
var _shape := Shape.DISC
var _follow := false
var _reach := 0.0 ## a sector's radius, a lane's length (m)
var _half := 0.0  ## a sector's half angle (rad), a lane's half width (m)
var ahead := false ## a lane that goes where the robot faces, not at its target
var _turn := 0.0
var _t := 0.0
var _dur := 1.0
var _fill: MeshInstance3D
var _fill_mat: StandardMaterial3D

## `turn` (rad) puts it that far round from where the robot faces.
static func sector(on: EnemyBase, reach: float, arc_deg: float, dur: float, col: Color = Color(1.0, 0.22, 0.15), turn := 0.0) -> StrikeZone:
	var z := _front(on, Shape.SECTOR, reach, deg_to_rad(arc_deg) * 0.5, dur, col)
	if z and turn != 0.0:
		z._turn = turn
		z._place()
	return z

## With a `turn` (rad) it goes that far round from where the robot faces, not at its target.
static func lane(on: EnemyBase, length: float, half_width: float, dur: float, col: Color = Color(1.0, 0.22, 0.15), turn := NAN) -> StrikeZone:
	var z := _front(on, Shape.LANE, length, half_width, dur, col)
	if z and not is_nan(turn):
		z.ahead = true
		z._turn = turn
		z._place()
	return z

static func _front(on: EnemyBase, shape: Shape, reach: float, half: float, dur: float, col: Color) -> StrikeZone:
	var scene := on.get_tree().current_scene
	if scene == null:
		return null
	var z := StrikeZone.new()
	z.robot = on
	z._shape = shape
	z._follow = true
	z._reach = reach
	z._half = half
	z._dur = maxf(dur, 0.01)
	scene.add_child(z)
	z._build(col)
	z._place()
	return z

## A disc that fills in while its rim runs out to `radius` over `dur`, then flashes as the
## blow lands. `who` is the robot whose blow it is, null when nothing can call it off.
static func disc(parent: Node, center: Vector3, radius: float, dur: float, col: Color = Color(1.0, 0.22, 0.15), who: EnemyBase = null) -> StrikeZone:
	if parent == null:
		return null
	var root := StrikeZone.new()
	root.robot = who
	parent.add_child(root)
	ReachRing.lay(root, center, radius, 0.06) # on a deck or a ramp, not at the world's zero
	# Filling disc.
	var plate := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius; cm.bottom_radius = radius; cm.height = 0.02; cm.radial_segments = 40
	plate.mesh = cm
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dm.albedo_color = Color(col.r, col.g, col.b, 0.0)
	plate.material_override = dm
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(plate)
	# Rim that expands out to the full radius as the strike charges.
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius * 0.9; tm.outer_radius = radius; tm.rings = 40; tm.ring_segments = 6
	rim.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.emission_enabled = true
	rmat.albedo_color = col; rmat.emission = col; rmat.emission_energy_multiplier = 3.5
	rim.material_override = rmat
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.position = Vector3(0, 0.02, 0)
	rim.scale = Vector3(0.06, 1.0, 0.06)
	root.add_child(rim)
	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(dm, "albedo_color:a", 0.34, dur)
	tw.tween_property(rim, "scale", Vector3.ONE, dur * 0.92).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.set_parallel(false)
	tw.tween_property(dm, "albedo_color:a", 0.7, 0.06) # impact flash
	tw.tween_property(dm, "albedo_color:a", 0.0, 0.12)
	tw.tween_callback(root.queue_free)
	return root

func _ready() -> void:
	add_to_group("strike_zone")

func _physics_process(delta: float) -> void:
	if _owned and (not is_instance_valid(robot) or robot.state == EnemyBase.State.DEAD or robot.base_owns_tick()):
		queue_free()
		return
	if not _follow:
		return # a disc runs on its own tween
	_t += delta
	if _t < _dur:
		_place()
		var k := _t / _dur
		_fill.scale = Vector3(1.0 if _shape == Shape.LANE else k, 1.0, k)
		_fill_mat.albedo_color.a = 0.16 + 0.2 * k
	elif _t < _dur + FLASH:
		_fill.scale = Vector3.ONE
		_fill_mat.albedo_color.a = 0.7
	elif _t < _dur + FLASH + FADE:
		_fill_mat.albedo_color.a = 0.7 * (1.0 - (_t - _dur - FLASH) / FADE)
	else:
		queue_free()

## Under the robot, pointing where the blow will go.
func _place() -> void:
	var at := robot.global_position
	var yaw := robot.global_rotation.y + _turn
	if _shape == Shape.LANE and not ahead and is_instance_valid(robot.target):
		var to: Vector3 = robot.target.global_position - at
		if Vector2(to.x, to.z).length() > 0.05:
			yaw = atan2(-to.x, -to.z)
	var hit := ReachRing.floor_under(robot, at)
	var on: Vector3 = hit.get("position", at)
	global_transform = Transform3D(Basis(Vector3.UP, yaw), on + Vector3.UP * LIFT)

## True when the zone covers `spot` (its height does not count), `grace` metres
## wider than drawn.
func covers(spot: Vector3, grace: float = 0.0) -> bool:
	var p := global_transform.affine_inverse() * spot
	var flat := Vector2(p.x, -p.z)
	if _shape == Shape.LANE:
		return flat.y >= -grace and flat.y <= _reach + grace and absf(flat.x) <= _half + grace
	var r := flat.length()
	if r > _reach + grace:
		return false
	var over := absf(atan2(flat.x, flat.y)) - _half
	return over <= 0.0 or r * sin(minf(over, PI * 0.5)) <= grace

func _build(col: Color) -> void:
	var rim := PackedVector2Array() # x right, y ahead; the outline, closed
	if _shape == Shape.LANE:
		rim = PackedVector2Array([Vector2(-_half, 0), Vector2(-_half, _reach), Vector2(_half, _reach), Vector2(_half, 0)])
	else:
		rim.append(Vector2.ZERO)
		var n := maxi(8, int(_half * 14.0))
		for i in n + 1:
			var a := lerpf(-_half, _half, float(i) / n)
			rim.append(Vector2(sin(a), cos(a)) * _reach)
	_fill = MeshInstance3D.new()
	var tris := PackedVector3Array()
	for i in range(1, rim.size() - 1):
		for q: Vector2 in [rim[0], rim[i], rim[i + 1]]:
			tris.append(Vector3(q.x, 0, -q.y))
	_fill.mesh = _mesh(tris)
	_fill_mat = _mat(Color(col.r, col.g, col.b, 0.16))
	_fill_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_fill.material_override = _fill_mat
	var line := MeshInstance3D.new()
	tris = PackedVector3Array()
	for i in rim.size():
		var a := rim[i]
		var b := rim[(i + 1) % rim.size()]
		var side := (b - a).normalized().orthogonal() * EDGE * 0.5
		for q: Vector2 in [a - side, a + side, b + side, a - side, b + side, b - side]:
			tris.append(Vector3(q.x, 0.01, -q.y))
	line.mesh = _mesh(tris)
	line.material_override = _mat(Color(col.r * 1.3, col.g * 1.3, col.b * 1.3, 0.9))
	for m: MeshInstance3D in [_fill, line]:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)

static func _mesh(tris: PackedVector3Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = tris
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m

static func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	return m
