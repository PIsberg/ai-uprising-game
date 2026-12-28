class_name ChessPiece
# @lat: [[levels-act-5#The Hall of Solved Games]]
extends AnimatableBody3D
## One black man of DeepBlue's, 3 to 6 m of obsidian turned on a lathe. It is solid, it
## looks at whoever is nearest, and a shot only hurts it while the one who fires it attacks
## the square it stands on (DeepBlue.may_take). The outlines are drawn on the HUD as well.

const K := ChessRules.Kind
const TALL: Array[float] = [3.0, 4.2, 4.5, 3.8, 5.3, 6.0]
const WIDE: Array[float] = [0.95, 1.1, 1.1, 1.2, 1.3, 1.35] ## its foot
const HEALTH: Array[float] = [230.0, 480.0, 480.0, 680.0, 1050.0, 1500.0]
const STONE := Color(0.022, 0.028, 0.045)
const IDLE := Color(0.16, 0.42, 1.0)
const YOURS := Color(0.55, 1.0, 0.95)    ## you can take it
const STRIKES := Color(1.0, 0.12, 0.06)  ## it is coming

## Half the outline of each, (radius, height), from the foot up.
const TURNED := {
	K.PAWN: [Vector2(0.95, 0), Vector2(0.95, 0.2), Vector2(0.8, 0.32), Vector2(0.84, 0.46), Vector2(0.62, 0.66), Vector2(0.43, 1.1), Vector2(0.33, 1.75), Vector2(0.38, 1.88), Vector2(0.62, 1.95), Vector2(0.6, 2.05), Vector2(0.34, 2.12)],
	K.KNIGHT: [Vector2(1.1, 0), Vector2(1.1, 0.22), Vector2(0.92, 0.36), Vector2(0.96, 0.52), Vector2(0.8, 0.7), Vector2(0.86, 0.98), Vector2(0, 1.02)],
	K.BISHOP: [Vector2(1.1, 0), Vector2(1.1, 0.22), Vector2(0.92, 0.36), Vector2(0.96, 0.52), Vector2(0.66, 0.78), Vector2(0.44, 1.5), Vector2(0.34, 2.6), Vector2(0.4, 2.74), Vector2(0.68, 2.82), Vector2(0.66, 2.94), Vector2(0.36, 3.02)],
	K.ROOK: [Vector2(1.2, 0), Vector2(1.2, 0.24), Vector2(1.0, 0.4), Vector2(1.04, 0.56), Vector2(0.78, 0.82), Vector2(0.64, 1.5), Vector2(0.62, 2.5), Vector2(0.92, 2.78), Vector2(0.98, 2.86), Vector2(0.98, 3.4), Vector2(0.74, 3.4), Vector2(0.74, 3.1), Vector2(0, 3.1)],
	K.QUEEN: [Vector2(1.3, 0), Vector2(1.3, 0.24), Vector2(1.08, 0.4), Vector2(1.12, 0.58), Vector2(0.74, 0.9), Vector2(0.48, 1.8), Vector2(0.4, 3.2), Vector2(0.48, 3.34), Vector2(0.76, 3.42), Vector2(0.74, 3.54), Vector2(0.48, 3.62), Vector2(0.86, 4.6), Vector2(0.7, 4.62), Vector2(0.34, 4.5), Vector2(0.3, 4.72)],
	K.KING: [Vector2(1.35, 0), Vector2(1.35, 0.26), Vector2(1.12, 0.42), Vector2(1.16, 0.6), Vector2(0.78, 0.94), Vector2(0.52, 1.9), Vector2(0.44, 3.5), Vector2(0.52, 3.64), Vector2(0.82, 3.72), Vector2(0.8, 3.84), Vector2(0.52, 3.92), Vector2(0.84, 4.86), Vector2(0.62, 5.02), Vector2(0.2, 5.12), Vector2(0, 5.14)],
}
## The balls on top: [height, radius, how much taller than wide].
const BALLS := {K.PAWN: [2.52, 0.48, 1.0], K.BISHOP: [3.62, 0.52, 1.34], K.QUEEN: [4.98, 0.3, 1.0]}
## The knight's head from the side, nose to the right.
const HORSE: Array[Vector2] = [Vector2(-0.82, 0.96), Vector2(0.78, 0.96), Vector2(0.66, 1.35), Vector2(0.5, 1.75), Vector2(0.58, 2.08), Vector2(0.92, 2.2), Vector2(1.24, 2.12), Vector2(1.44, 2.34), Vector2(1.42, 2.62), Vector2(1.12, 2.94), Vector2(0.8, 3.36), Vector2(0.6, 3.64), Vector2(0.46, 4.18), Vector2(0.24, 3.78), Vector2(-0.14, 3.66), Vector2(-0.54, 3.3), Vector2(-0.84, 2.7), Vector2(-0.94, 2.0), Vector2(-0.9, 1.4)]
## The height of its eye, and how far out it sits.
const EYE: Array[Vector2] = [Vector2(2.56, 0.44), Vector2(3.02, 0.0), Vector2(3.55, 0.5), Vector2(3.14, 0.96), Vector2(3.9, 0.6), Vector2(4.2, 0.62)]

static var _meshes := {}

var kind := K.PAWN
var square := Vector2i.ZERO
var board: DeepBlue
var hp := Damageable.new()
var fallen := false
var threatened := false      ## somebody attacks its square
var striking := false
var _body: Node3D
var _fig: MeshInstance3D
var _lit: StandardMaterial3D
var _flash := 0.0
var _t := 0.0

func _init() -> void:
	hp.name = "Damageable"
	sync_to_physics = false

func _ready() -> void:
	add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
	collision_layer = 1
	collision_mask = 0
	add_child(hp)
	hp.damaged.connect(_on_hit)
	hp.died.connect(func(by: Node) -> void: board.taken(self, by))
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = CylinderShape3D.new()
	add_child(cs)
	_body = Node3D.new()
	add_child(_body)
	_lit = StandardMaterial3D.new()
	_lit.albedo_color = Color.BLACK
	_lit.emission_enabled = true
	_fig = MeshInstance3D.new()
	_body.add_child(_fig)
	become(kind)
	_body.rotation.y = 0.95 if kind == K.KNIGHT else 0.0
	_t = randf() * 9.0

## A pawn that gets to the other side is a queen.
func become(k: int) -> void:
	kind = k
	var health: float = HEALTH[k] * float(GameState.difficulty_config()["health_mult"])
	hp.max_health = health
	hp.current_health = health
	var cs := get_node("Shape") as CollisionShape3D
	(cs.shape as CylinderShape3D).radius = WIDE[k] * 0.82
	(cs.shape as CylinderShape3D).height = TALL[k]
	cs.position.y = TALL[k] * 0.5
	_fig.mesh = mesh_of(k)
	_fig.set_surface_override_material(0, stone())
	_fig.set_surface_override_material(1, _lit)

static func stone() -> StandardMaterial3D:
	var m := BoxSet.mat(STONE, 0.16, 0.25)
	m.clearcoat_enabled = true
	m.clearcoat = 0.6
	return m

func modify_incoming_damage(amount: float, source: Variant, _origin: Variant = null) -> float:
	if fallen:
		return 0.0
	if not board.may_take(self, source):
		board.bounced(self, source)
		return 0.0
	return amount

func _on_hit(amount: float, source: Node) -> void:
	_flash = 1.0
	if is_instance_valid(source) and source.is_in_group("player"):
		GameState.report_player_hit(amount, global_position + Vector3.UP * TALL[kind] * 0.7, not hp.is_alive())

func _kill_label() -> String:
	return "BLACK " + ChessRules.NAMES[kind]

func eye() -> Vector3:
	return global_position + Vector3.UP * EYE[kind].x

func _process(delta: float) -> void:
	_t += delta
	_flash = maxf(0.0, _flash - delta * 5.0)
	if fallen:
		return
	var p := GameState.nearest_player(global_position)
	if p and board.on:
		var d := p.global_position - global_position
		var aside := 0.95 if kind == K.KNIGHT else 0.0 # a horse seen from the front is a plank
		_body.rotation.y = lerp_angle(_body.rotation.y, atan2(d.x, d.z) + aside, minf(1.0, delta * 3.0))
	var c := IDLE
	var e := (1.5 + 0.4 * sin(_t * 1.7)) if board.on else 0.35
	if striking:
		c = STRIKES
		e = 5.0
	elif threatened:
		c = YOURS
		e = 3.2 + 1.2 * sin(_t * 9.0)
	_lit.emission = c.lerp(Color.WHITE, _flash * 0.8)
	_lit.emission_energy_multiplier = e + _flash * 6.0
	_body.position.y = lerpf(_body.position.y, 0.55 if striking else 0.0, minf(1.0, delta * 8.0))
	_body.rotation.x = lerpf(_body.rotation.x, -0.12 if striking else 0.0, minf(1.0, delta * 8.0))

## The king goes down on his side.
func topple(away: Vector3) -> void:
	fallen = true
	collision_layer = 0
	_lit.emission_energy_multiplier = 0.0
	var side := Vector3.UP.cross(away.normalized()) if away.length() > 0.1 else Vector3.RIGHT
	var from := _body.transform.basis.orthonormalized()
	var tw := create_tween()
	tw.tween_method(func(a: float) -> void: _body.transform = Transform3D(Basis(side, a) * from, Vector3(0, WIDE[kind] * 0.6 * sin(a), 0)), 0.0, PI * 0.5, 1.3) \
			.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

# ---------- the lathe ----------

static func mesh_of(k: int) -> ArrayMesh:
	if _meshes.has(k):
		return _meshes[k]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_lathe(st, TURNED[k])
	if BALLS.has(k):
		var b: Array = BALLS[k]
		_lathe(st, _ball(b[0], b[1], b[2]))
	match k:
		K.KNIGHT:
			_horse(st)
		K.BISHOP:
			_lathe(st, _ball(4.38, 0.12, 1.0))
		K.ROOK:
			for i in 6:
				var a := TAU * (i + 0.5) / 6.0
				_box(st, Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * 0.86, 3.58, sin(a) * 0.86)), Vector3(0.24, 0.4, 0.5))
		K.QUEEN:
			for i in 8:
				var a := TAU * i / 8.0
				var s := SphereMesh.new()
				s.radius = 0.13
				s.height = 0.26
				s.radial_segments = 10
				s.rings = 5
				_append(st, s, Transform3D(Basis(), Vector3(cos(a) * 0.8, 4.7, sin(a) * 0.8)))
		K.KING:
			_box(st, Transform3D(Basis(), Vector3(0, 5.55, 0)), Vector3(0.2, 0.9, 0.2))
			_box(st, Transform3D(Basis(), Vector3(0, 5.66, 0)), Vector3(0.62, 0.2, 0.2))
	var out := st.commit()
	# What is lit: a ring round the foot, one under the head, and an eye.
	var lit := SurfaceTool.new()
	lit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var foot: float = WIDE[k]
	_lathe(lit, [Vector2(foot * 0.99, 0.09), Vector2(foot + 0.025, 0.1), Vector2(foot + 0.025, 0.15), Vector2(foot * 0.99, 0.16)])
	var e: Vector2 = EYE[k]
	if k == K.KNIGHT:
		for s: float in [-1.0, 1.0]:
			_box(lit, Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(s * 0.42, e.x + 0.2, 0.72)), Vector3(0.1, 0.12, 0.42))
	elif k == K.BISHOP:
		_box(lit, Transform3D(Basis(Vector3.BACK, 0.6), Vector3(0.1, e.x + 0.16, e.y - 0.05)), Vector3(0.7, 0.07, 0.16))
	elif k == K.ROOK:
		_box(lit, Transform3D(Basis(), Vector3(0, e.x, e.y)), Vector3(0.5, 0.11, 0.1))
		for y in 9: # the disks of a cabinet
			for x in 3:
				_box(lit, Transform3D(Basis(), Vector3((x - 1) * 0.2, 1.3 + y * 0.13, 0.62)), Vector3(0.1, 0.03, 0.06))
	else:
		_box(lit, Transform3D(Basis(), Vector3(0, e.x, e.y)), Vector3(0.52, 0.1, 0.12))
	lit.commit(out)
	_meshes[k] = out
	return out

static func _ball(y: float, r: float, tall: float) -> Array:
	var out := []
	for i in 13:
		var a := lerpf(-1.1, PI * 0.5, i / 12.0)
		out.append(Vector2(maxf(0.0, cos(a) * r), y + sin(a) * r * tall))
	return out

## Turns an outline round the axis; edges sharper than 40 degrees stay edges.
static func _lathe(st: SurfaceTool, line: Array) -> void:
	const N := 30
	var normals: Array[Vector2] = []
	for i in line.size() - 1:
		var d: Vector2 = (line[i + 1] - line[i])
		normals.append(Vector2(d.y, -d.x).normalized())
	for i in normals.size():
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var na := normals[i]
		var nb := normals[i]
		if i > 0 and normals[i - 1].dot(normals[i]) > 0.76:
			na = (normals[i - 1] + normals[i]).normalized()
		if i < normals.size() - 1 and normals[i + 1].dot(normals[i]) > 0.76:
			nb = (normals[i + 1] + normals[i]).normalized()
		for j in N:
			var u := TAU * j / N
			var v := TAU * (j + 1) / N
			var quad := [[a, na, u], [b, nb, v], [b, nb, u], [a, na, u], [a, na, v], [b, nb, v]] # clockwise from outside
			for q: Array in quad:
				var c := cos(q[2])
				var s := sin(q[2])
				st.set_normal(Vector3(q[1].x * c, q[1].y, q[1].x * s))
				st.set_uv(Vector2(q[2] / TAU, q[0].y))
				st.add_vertex(Vector3(q[0].x * c, q[0].y, q[0].x * s))

static func _box(st: SurfaceTool, at: Transform3D, size: Vector3) -> void:
	var b := BoxMesh.new()
	b.size = size
	_append(st, b, at)

## SurfaceTool.append_from brings an index, and then only what is indexed is drawn: the
## lathe's corners are not.
static func _append(st: SurfaceTool, m: PrimitiveMesh, at: Transform3D) -> void:
	var a := m.get_mesh_arrays()
	for i: int in a[Mesh.ARRAY_INDEX]:
		st.set_normal(at.basis * (a[Mesh.ARRAY_NORMAL][i] as Vector3))
		st.set_uv(a[Mesh.ARRAY_TEX_UV][i])
		st.add_vertex(at * (a[Mesh.ARRAY_VERTEX][i] as Vector3))

## The head cut out of a plank and chamfered: it looks along +z, as every other eye does.
static func _horse(st: SurfaceTool) -> void:
	var outline := PackedVector2Array(HORSE)
	var tris := Geometry2D.triangulate_polygon(outline)
	var mid := Vector2(0.1, 2.3)
	var to3 := func(p: Vector2, x: float) -> Vector3: return Vector3(x, p.y, p.x)
	var face := func(a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
		var n := (b - a).cross(c - a).normalized()
		if n.dot(out) > 0.0: # Godot's front is clockwise
			var t := b
			b = c
			c = t
		else:
			n = -n
		for v: Vector3 in [a, b, c]:
			st.set_normal(n)
			st.set_uv(Vector2(v.z, v.y))
			st.add_vertex(v)
	for s: float in [-1.0, 1.0]:
		var inner: Array[Vector2] = []
		for p in outline:
			inner.append(p + (mid - p) * 0.13)
		for i in range(0, tris.size(), 3):
			face.call(to3.call(inner[tris[i]], s * 0.42), to3.call(inner[tris[i + 1]], s * 0.42), to3.call(inner[tris[i + 2]], s * 0.42), Vector3(s, 0, 0))
		for i in outline.size():
			var j := (i + 1) % outline.size()
			var o := (outline[i] + outline[j]) * 0.5
			var e := outline[j] - outline[i]
			var n2 := Vector2(e.y, -e.x).normalized() # the outline runs anticlockwise
			var slope := Vector3(s * 0.8, n2.y, n2.x)
			var p0: Vector3 = to3.call(outline[i], s * 0.24)
			var p1: Vector3 = to3.call(outline[j], s * 0.24)
			var q0: Vector3 = to3.call(inner[i], s * 0.42)
			var q1: Vector3 = to3.call(inner[j], s * 0.42)
			face.call(p0, p1, q1, slope)
			face.call(p0, q1, q0, slope)
			if s > 0.0:
				var m0: Vector3 = to3.call(outline[i], -0.24)
				var m1: Vector3 = to3.call(outline[j], -0.24)
				var flat := Vector3(0, n2.y, n2.x)
				face.call(p0, p1, m1, flat)
				face.call(p0, m1, m0, flat)

# ---------- the same, flat ----------

## Its outline as polygons, in metres with y up, for a sign or the HUD.
static func outline_of(k: int) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if k == K.KNIGHT:
		out.append(_mirrored([Vector2(1.1, 0), Vector2(1.1, 0.22), Vector2(0.92, 0.36), Vector2(0.96, 0.52), Vector2(0.8, 0.7), Vector2(0.86, 1.02)]))
		out.append(PackedVector2Array(HORSE))
		return out
	out.append(_mirrored(TURNED[k]))
	if BALLS.has(k):
		var b: Array = BALLS[k]
		out.append(_mirrored(_ball(b[0], b[1], b[2])))
	match k:
		K.BISHOP:
			out.append(_mirrored(_ball(4.38, 0.16, 1.0)))
		K.ROOK:
			for x: float in [-0.74, 0.0, 0.74]:
				out.append(_rect(Vector2(x, 3.56), Vector2(0.4, 0.44)))
		K.QUEEN:
			for x: float in [-0.84, -0.42, 0.42, 0.84]:
				out.append(_rect(Vector2(x, 4.72), Vector2(0.2, 0.3)))
		K.KING:
			out.append(_rect(Vector2(0, 5.5), Vector2(0.24, 0.96)))
			out.append(_rect(Vector2(0, 5.64), Vector2(0.72, 0.24)))
	return out

static func _rect(at: Vector2, size: Vector2) -> PackedVector2Array:
	var h := size * 0.5
	return PackedVector2Array([at - h, at + Vector2(h.x, -h.y), at + h, at + Vector2(-h.x, h.y)])

static func _mirrored(half: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in half:
		if out.is_empty() or out[-1].distance_to(p) > 0.001:
			out.append(p)
	for i in range(half.size() - 1, -1, -1):
		var p: Vector2 = half[i]
		if p.x > 0.001:
			out.append(Vector2(-p.x, p.y))
	return out
