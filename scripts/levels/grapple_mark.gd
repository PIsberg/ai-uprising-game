class_name GrappleMark
extends Node3D
## The sign on a platform only the hook reaches (#521; a `platforms` entry with
## `"grapple": true`). Level 1's pad is on the screen from the second the game
## starts, 47 m off, and was one more grey slab. It now carries the hook's own
## sign, the blue diamond the HUD shows under the crosshair when the hook
## reaches: turning over the pad, with a lit lip, and chevrons climbing the
## pad's sides and four cords up from the street.
##
## It flares when the crosshair is on the pad and the hook reaches it, calls out
## a few times to a player walking by, and goes quiet for good once somebody has
## stood on the pad. Nothing in it is solid.
## Group "grapple_mark". (tests/grapple_mark_probe)

const BLUE := Color(0.35, 0.9, 1.0) ## the HUD's grapple mark
const SIGN_UP := 3.0 ## m from the pad to the diamond
const CALL_IN := 32.0 ## m
const CALL_EVERY := 6.0 ## s
const CALLS := 4
const LOOK_EVERY := 0.1

var _box: AABB ## the pad, in the world
var _strips: ShaderMaterial
var _lip: StandardMaterial3D
var _gem: StandardMaterial3D ## the diamond: a deeper blue, so its light does not wash out to white
var _sign: MeshInstance3D
var _lit := false
var _found := false
var _look := 0.0
var _call := 0.0
var _calls := 0
var _power := 1.0
var _climb := 0.0

## Put one on the pad whose centre is `at`, standing over a floor at y 0.
static func dress(on: Node3D, at: Vector3, size: Vector3) -> GrappleMark:
	var m := GrappleMark.new()
	m.name = "GrappleMark"
	m.position = at + Vector3.UP * size.y * 0.5
	on.add_child(m)
	m.add_to_group("grapple_mark")
	m._box = AABB(m.global_position - Vector3(size.x * 0.5, size.y, size.z * 0.5), size)
	m._build(size, at.y - size.y * 0.5)
	return m

## The hook reaches it and the crosshair is on it.
func is_lit() -> bool:
	return _lit

## Somebody has been up.
func is_found() -> bool:
	return _found

func _build(size: Vector3, drop: float) -> void:
	_lip = StandardMaterial3D.new()
	_lip.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lip.albedo_color = BLUE
	_lip.emission_enabled = true
	_lip.emission = BLUE
	_lip.emission_energy_multiplier = 2.0
	_strips = ShaderMaterial.new()
	_strips.shader = preload("res://shaders/grapple_mark.gdshader")
	_strips.set_shader_parameter("color", BLUE)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI * 0.5)
		var wide := size.x if side % 2 == 0 else size.z
		var out := (size.z if side % 2 == 0 else size.x) * 0.5 + 0.04
		_strip(st, turn, Vector3(0, 0, out), wide - 0.3, -size.y, 0.0)
		# A cord at each side's right end: one a corner.
		_strip(st, turn, Vector3(wide * 0.5 - 0.2, 0, out - 0.05), 0.14, -size.y - drop + 0.1, -size.y)
		var edge := BoxMesh.new()
		edge.size = Vector3(wide + 0.1, 0.09, 0.09)
		_add(edge, _lip).transform = Transform3D(turn, turn * Vector3(0, -0.03, out))
	_add(st.commit(), _strips)
	var gem := SphereMesh.new() # four sides and one ring: an octahedron
	gem.radial_segments = 4
	gem.rings = 1
	gem.radius = 0.75
	gem.height = 2.2
	_gem = StandardMaterial3D.new()
	_gem.albedo_color = Color(0.02, 0.2, 0.4)
	_gem.metallic = 0.3
	_gem.roughness = 0.25
	_gem.emission_enabled = true
	_gem.emission = Color(0.05, 0.55, 1.0)
	_sign = _add(gem, _gem)
	_sign.position.y = SIGN_UP

func _add(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)
	return mi

func _strip(st: SurfaceTool, turn: Basis, mid: Vector3, wide: float, lo: float, hi: float) -> void:
	for c: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 0), Vector2(1, 1), Vector2(-1, 1)]:
		var at := Vector3(c.x * wide * 0.5, lerpf(lo, hi, c.y), 0)
		st.set_uv2(Vector2(at.x, at.y))
		st.add_vertex(turn * (mid + at))

func _process(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = LOOK_EVERY
		_watch()
	var want := 0.0 if _found else (2.0 if _lit else 1.0)
	_power = move_toward(_power, want, delta * 5.0)
	_climb = fposmod(_climb + delta * (1.1 if _power <= 1.0 else 3.2), 1.4)
	_strips.set_shader_parameter("power", _power)
	_strips.set_shader_parameter("climb", _climb)
	_lip.emission_energy_multiplier = 0.4 + 1.6 * _power
	_lip.albedo_color = BLUE * (0.35 + 0.65 * minf(_power, 1.0))
	_gem.emission_energy_multiplier = 0.9 + 0.5 * maxf(_power - 1.0, 0.0)
	_sign.visible = _power > 0.02
	_sign.scale = Vector3.ONE * maxf(0.02, minf(_power, 1.0) + maxf(_power - 1.0, 0.0) * 0.35)
	_sign.rotation.y += delta * (1.2 + 5.0 * maxf(_power - 1.0, 0.0))

func _watch() -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	var cam := get_viewport().get_camera_3d()
	if p == null or cam == null or _found:
		_lit = false
		return
	var top := _box.end.y
	if p.global_position.y > top - 0.2 and p.global_position.y < top + 0.5 \
			and _box.grow(0.3).has_point(Vector3(p.global_position.x, top, p.global_position.z)):
		_found = true
		_lit = false
		AudioBus.play_synth_at("pickup_health", global_position, -8.0, 0.8)
		return
	var from := cam.global_position
	var reach: float = p.get("grapple_range") if p.get("grapple_range") != null else 0.0
	var was := _lit
	_lit = p.get("_grapple_valid") == true and _box.grow(0.15).intersects_segment(from, from - cam.global_basis.z * reach) != null
	if _lit and not was:
		AudioBus.play_synth_at("broadcast_blip", global_position, -6.0, 1.8)
	_call -= LOOK_EVERY
	if _call <= 0.0 and _calls < CALLS and not _lit and from.distance_to(global_position) < CALL_IN \
			and GameState.current_state == GameState.State.PLAYING:
		_call = CALL_EVERY
		_calls += 1
		AudioBus.play_synth_at("broadcast_blip", global_position, -8.0, 1.3)
