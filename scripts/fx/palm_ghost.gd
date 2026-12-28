# @lat: [[weapons#Alt-Fire]]
class_name PalmGhost
extends Node3D
## What the PALM Cannon's SHOVE looks like (#547): it hit everything in a cone
## and nothing drew the cone. The wedge it covers runs out across the floor, and
## over it a hand of light as tall as a door goes out palm first, growing with
## the cone, to the shove's reach. A wall in front stops the hand there, and
## keeps its print.
## Visual only. Group "palm_ghost". (tests/palm_shove_probe)

const OUT := 0.24 ## s to the end of the reach
const GONE := 0.26 ## s to fade
const SPAN := 0.55 ## the hand's width as a share of the cone's where it is
const RIM := 0.1 ## m, the wedge's edge
const FINGERS := [[-0.62, 0.8], [-0.24, 1.0], [0.08, 1.06], [0.4, 0.92], [1.2, 0.72]] ## angle off straight up, length
const HAND_WIDE := 1.5 ## m across the fingers as modelled

var reach := 6.0
var stop := 6.0 ## m to the wall, or the reach
var hand: Node3D
var wedge: MeshInstance3D
var _half := 35.0
var _age := 0.0
var _color := Color.CYAN
var _skin: ShaderMaterial
var _edge: StandardMaterial3D
var _on_wall := false

static func push(host: Node3D, from: Vector3, fwd: Vector3, far: float, half_deg: float, color: Color) -> void:
	var root := host.get_tree().current_scene
	if root == null:
		return
	var g := PalmGhost.new()
	g.reach = far
	g._half = half_deg
	g._color = Color.from_hsv(color.h, maxf(color.s, 0.7), 1.0)
	g.add_to_group("palm_ghost")
	root.add_child(g)
	g.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), from)
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * far, 1)
	var hit := g.get_world_3d().direct_space_state.intersect_ray(q)
	g.stop = far if hit.is_empty() else from.distance_to(hit["position"])
	g._on_wall = not hit.is_empty() and absf((hit["normal"] as Vector3).y) < 0.5
	g._build()
	if g._on_wall:
		g._print_on(hit["position"], hit["normal"])

func _build() -> void:
	_edge = PalmFx._glow(_color, 2.0, 0.9)
	wedge = MeshInstance3D.new()
	wedge.mesh = _sector()
	wedge.material_override = _edge
	wedge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wedge)
	var under := ReachRing.floor_under(self, global_position)
	wedge.visible = not under.is_empty()
	if wedge.visible:
		wedge.global_position = (under["position"] as Vector3) + Vector3.UP * 0.05
	_skin = ShaderMaterial.new()
	_skin.shader = preload("res://shaders/palm_ghost.gdshader")
	_skin.set_shader_parameter("color", _color)
	hand = Node3D.new()
	add_child(hand)
	var palm := CapsuleMesh.new()
	palm.radius = 0.38
	palm.height = 0.8
	_piece(palm, Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 0.4)), Vector3.ZERO))
	for f: Array in FINGERS:
		# Three joints a finger, a machine's: the gun is a stilt MECH's hand.
		var turn := Basis(Vector3.BACK, -float(f[0]))
		var up := 0.4
		for joint: Array in [[0.32, 0.1], [0.25, 0.088], [0.2, 0.076]]:
			var c := CapsuleMesh.new()
			c.height = float(joint[0]) * float(f[1])
			c.radius = joint[1]
			_piece(c, Transform3D(turn, turn * Vector3(0, up + c.height * 0.5, 0)))
			up += c.height + 0.015
	_tick(0.0)

func _piece(mesh: Mesh, at: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _skin
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = at
	hand.add_child(mi)

## The outline of the cone on the ground, for a reach of 1 m: two sides and the arc.
func _sector() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := deg_to_rad(_half)
	var thin := RIM / reach
	var steps := 20
	for i in steps:
		var a := lerpf(-half, half, float(i) / steps)
		var b := lerpf(-half, half, float(i + 1) / steps)
		_quad(st, _at(a, 1.0 - thin), _at(a, 1.0), _at(b, 1.0), _at(b, 1.0 - thin))
	for side: float in [-1.0, 1.0]:
		var across := Vector3(cos(half), 0, side * sin(half)) * thin
		var near := _at(half * side, 0.12)
		var far := _at(half * side, 1.0)
		_quad(st, near, far, far - across * side, near - across * side)
	return st.commit()

static func _at(a: float, r: float) -> Vector3:
	return Vector3(sin(a), 0, -cos(a)) * r

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)

## The shoved wall keeps the hand, as it keeps a bolt's (PalmFx.Brand), larger.
func _print_on(at: Vector3, normal: Vector3) -> void:
	var b := PalmFx.Brand.new()
	b.name = "PalmBrand"
	b.set_meta("sig_fx", "shove_print")
	b.color = _color
	b.transform = Transform3D(PalmFx._basis_on(normal, -normal).scaled_local(Vector3(2.2, 1.0, 2.2)), at + normal * 0.03)
	get_parent().add_child(b)

func _process(delta: float) -> void:
	_tick(delta)
	if _age >= OUT + GONE:
		queue_free()

func _tick(delta: float) -> void:
	_age += delta
	var k := clampf(_age / OUT, 0.0, 1.0)
	k = 1.0 - (1.0 - k) * (1.0 - k)
	var left := 1.0 - clampf((_age - OUT) / GONE, 0.0, 1.0)
	wedge.scale = Vector3.ONE * maxf(0.05, k) * reach
	_edge.albedo_color.a = 0.9 * left
	_edge.emission_energy_multiplier = 2.0 * left
	var d := minf(lerpf(0.7, reach, k), stop - 0.1)
	hand.position = Vector3(0, 0, -d)
	hand.scale = Vector3.ONE * maxf(0.3, 2.0 * d * tan(deg_to_rad(_half)) * SPAN / HAND_WIDE)
	_skin.set_shader_parameter("power", left * smoothstep(0.0, 0.25, k))
