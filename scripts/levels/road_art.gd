class_name RoadArt
# @lat: [[levels-acts-1-3#Route 7]]
extends RefCounted
## Flat pictures for the road: what is on its signs and in the squares of its CAPTCHA. Each
## is one mesh of coloured triangles in a square of 1 x 1 m that looks along +Z, so it is
## crisp from any distance, one draw call, and the same on a machine without a screen.

## The things a CAPTCHA asks for, each with the word it asks with.
const THINGS := {
	"lights": "TRAFFIC LIGHTS",
	"bus": "BUSES",
	"bike": "BICYCLES",
	"hydrant": "FIRE HYDRANTS",
	"zebra": "CROSSWALKS",
}
## What fills the other squares besides those.
const FILLERS := ["tree", "house", "mailbox", "cone", "boat"]
const GUISES := 8 ## robots who would like to pass for people: "robot0" to "robot7"

static var _made := {}
static var _mat: StandardMaterial3D

## Triangles, layer upon layer.
class Pen:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var _z := 0.0

	func poly(pts: PackedVector2Array, col: Color) -> void:
		_z += 0.0012
		var idx := Geometry2D.triangulate_polygon(pts)
		for i in idx:
			verts.append(Vector3(pts[i].x, pts[i].y, _z))
			cols.append(col)

	## A box by its middle, turned by `turn` radians.
	func box(x: float, y: float, w: float, h: float, col: Color, turn := 0.0) -> void:
		var pts := PackedVector2Array()
		for c: Vector2 in [Vector2(-w, -h), Vector2(w, -h), Vector2(w, h), Vector2(-w, h)]:
			pts.append(Vector2(x, y) + (c * 0.5).rotated(turn))
		poly(pts, col)

	func disc(x: float, y: float, r: float, col: Color, from := 0.0, to := TAU, flat := 1.0) -> void:
		var pts := PackedVector2Array()
		var n := maxi(6, int(28.0 * absf(to - from) / TAU))
		for i in n + (0 if is_equal_approx(to - from, TAU) else 1):
			var a := lerpf(from, to, float(i) / n)
			pts.append(Vector2(x + cos(a) * r, y + sin(a) * r * flat))
		poly(pts, col)

	func ring(x: float, y: float, r: float, wide: float, col: Color, from := 0.0, to := TAU) -> void:
		var n := maxi(4, int(28.0 * absf(to - from) / TAU))
		for i in n:
			var a := lerpf(from, to, float(i) / n)
			var b := lerpf(from, to, float(i + 1) / n)
			var c := Vector2(x, y)
			poly(PackedVector2Array([c + Vector2.from_angle(a) * (r - wide), c + Vector2.from_angle(a) * r,
				c + Vector2.from_angle(b) * r, c + Vector2.from_angle(b) * (r - wide)]), col)
			_z -= 0.0012 # one layer, not one for each piece of it
		_z += 0.0012

	func line(a: Vector2, b: Vector2, wide: float, col: Color) -> void:
		var d := b - a
		box((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, d.length(), wide, col, d.angle())

	func done() -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_COLOR] = cols
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(0, RoadArt.paint())
		return m

static func paint() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.disable_fog = true
	return _mat

## The picture `key`; `look` (0 to 3) picks the weather it was taken in and how the thing stands.
static func picture(key: String, look := 0) -> ArrayMesh:
	var id := "%s/%d" % [key, look]
	if not _made.has(id):
		var p := Pen.new()
		if key in ["60", "130", "stop", "round"]:
			_sign(p, key)
		elif key == "frame": # the corners of the box a machine draws round what it knows
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				p.box(c.x * 0.41, c.y * 0.5, 0.2, 0.022, Color.WHITE)
				p.box(c.x * 0.5, c.y * 0.41, 0.022, 0.2, Color.WHITE)
		elif key == "tick":
			p.disc(0, 0, 0.5, Color(0.1, 0.45, 0.95))
			p.line(Vector2(-0.24, 0.0), Vector2(-0.06, -0.19), 0.1, Color.WHITE)
			p.line(Vector2(-0.09, -0.2), Vector2(0.27, 0.2), 0.1, Color.WHITE)
		elif key == "human" or key.begins_with("robot"):
			_portrait(p, key)
		else:
			_view(p, look)
			_thing(p, key, look)
			_grain(p, id)
		_made[id] = p.done()
	return _made[id]

# ---------- signs ----------

static func _sign(p: Pen, key: String) -> void:
	match key:
		"60", "130":
			p.disc(0, 0, 0.5, Color(0.8, 0.05, 0.06))
			p.disc(0, 0, 0.39, Color(0.96, 0.96, 0.94))
		"stop":
			var pts := PackedVector2Array()
			var inner := PackedVector2Array()
			for i in 8:
				pts.append(Vector2.from_angle(PI / 8.0 + i * PI / 4.0) * 0.5)
				inner.append(Vector2.from_angle(PI / 8.0 + i * PI / 4.0) * 0.46)
			p.poly(pts, Color(0.96, 0.96, 0.94))
			p.poly(inner, Color(0.8, 0.05, 0.06))
		"round":
			p.disc(0, 0, 0.5, Color(0.96, 0.96, 0.94))
			p.disc(0, 0, 0.47, Color(0.06, 0.25, 0.75))
			for i in 3: # three arrows after each other, the way the traffic goes
				var from := i * TAU / 3.0
				p.ring(0, 0, 0.3, 0.075, Color(0.96, 0.96, 0.94), from, from + 1.35)
				var tip := from + 1.35
				var at := Vector2.from_angle(tip) * 0.2625
				var on := Vector2.from_angle(tip + PI * 0.5)
				p.poly(PackedVector2Array([at + Vector2.from_angle(tip) * 0.095, at + on * 0.15, at - Vector2.from_angle(tip) * 0.095]), Color(0.96, 0.96, 0.94))

# ---------- the squares ----------

const SKIES := [Color(0.55, 0.74, 0.92), Color(0.86, 0.66, 0.5), Color(0.72, 0.76, 0.8), Color(0.42, 0.55, 0.75)]
const GROUNDS := [Color(0.4, 0.42, 0.44), Color(0.35, 0.33, 0.35), Color(0.47, 0.48, 0.49), Color(0.3, 0.33, 0.37)]

static func _view(p: Pen, look: int) -> void:
	p.box(0, 0, 1, 1, SKIES[look % 4])
	var far := (SKIES[look % 4] as Color).darkened(0.28)
	for i in 5: # houses far off
		var h := 0.16 + 0.17 * absf(sin(i * 2.7 + look * 1.9))
		p.box(-0.4 + i * 0.2, -0.16 + h * 0.5, 0.19, h, far.darkened(0.07 * (i % 2)))
	p.box(0, -0.33, 1, 0.34, GROUNDS[look % 4])

## The specks of a photo that was sent too many times.
static func _grain(p: Pen, id: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	for i in 34:
		var dark := rng.randf() < 0.5
		p.box(rng.randf_range(-0.48, 0.48), rng.randf_range(-0.48, 0.48), 0.012, 0.012, Color(0.2, 0.2, 0.22) if dark else Color(0.85, 0.86, 0.88))

static func _thing(p: Pen, key: String, look: int) -> void:
	var m := -1.0 if look % 2 == 1 else 1.0 # looks the other way in every second one
	var dark := Color(0.1, 0.11, 0.12)
	match key:
		"lights":
			var x := 0.12 * m
			p.box(x, -0.2, 0.05, 0.5, Color(0.2, 0.22, 0.24))
			p.box(x, 0.17, 0.24, 0.56, dark)
			var on := look % 3
			for i in 3:
				var c: Color = [Color(1.0, 0.14, 0.1), Color(1.0, 0.72, 0.1), Color(0.15, 0.95, 0.4)][i]
				p.disc(x, 0.34 - i * 0.17, 0.066, c if i == on else c.darkened(0.6))
		"pole": # of a traffic light. The light is in the next square
			p.box(0.33 * m, 0.02, 0.05, 0.96, Color(0.2, 0.22, 0.24))
			p.box(0.45 * m, 0.42, 0.1, 0.16, dark)
		"bus":
			var c: Color = [Color(0.85, 0.16, 0.12), Color(0.95, 0.72, 0.1), Color(0.15, 0.42, 0.72), Color(0.2, 0.6, 0.35)][look % 4]
			p.box(0, 0.0, 0.86, 0.46, c)
			p.box(0, 0.09, 0.8, 0.16, Color(0.75, 0.87, 0.95))
			for i in 4:
				p.box(-0.3 + i * 0.2, 0.09, 0.022, 0.16, c)
			p.box(0.36 * m, -0.05, 0.1, 0.3, c.darkened(0.35))
			for wx: float in [-0.26, 0.26]:
				p.disc(wx, -0.23, 0.085, dark)
				p.disc(wx, -0.23, 0.035, Color(0.7, 0.72, 0.74))
		"bike":
			var f := Color(0.75, 0.1, 0.12) if look < 2 else Color(0.1, 0.3, 0.6)
			var a := Vector2(-0.24, -0.17)
			var b := Vector2(0.24, -0.17)
			for w: Vector2 in [a, b]:
				p.ring(w.x, w.y, 0.18, 0.03, dark)
				for i in 4:
					p.line(w - Vector2.from_angle(i * PI / 4.0) * 0.16, w + Vector2.from_angle(i * PI / 4.0) * 0.16, 0.006, Color(0.75, 0.77, 0.8))
			var seat := Vector2(-0.09 * m, 0.12)
			var bar := Vector2(0.16 * m, 0.14)
			var mid := Vector2(-0.02 * m, -0.17)
			var back := a if m > 0.0 else b
			var fore := b if m > 0.0 else a
			for l: Array in [[back, seat], [seat, bar], [bar, mid], [mid, seat], [back, mid], [bar, fore]]:
				p.line(l[0], l[1], 0.03, f)
			p.box(seat.x, seat.y + 0.03, 0.13, 0.035, dark)
			p.line(bar, bar + Vector2(0.02 * m, 0.1), 0.026, dark)
			p.line(bar + Vector2(-0.05 * m, 0.11), bar + Vector2(0.09 * m, 0.09), 0.028, dark)
		"hydrant":
			var c := Color(0.86, 0.14, 0.1) if look != 2 else Color(0.95, 0.72, 0.08)
			p.box(0, -0.31, 0.32, 0.06, c.darkened(0.25))
			p.box(0, -0.1, 0.23, 0.4, c)
			p.disc(0, 0.1, 0.14, c.lightened(0.08), 0.0, PI)
			p.box(0, 0.255, 0.06, 0.05, c.darkened(0.2))
			p.box(0, 0.1, 0.3, 0.035, c.darkened(0.25))
			p.box(0, -0.03, 0.4, 0.1, c.darkened(0.12))
			p.disc(0, -0.03, 0.075, c.lightened(0.12))
			p.disc(0, -0.03, 0.035, c.darkened(0.4))
		"zebra":
			p.box(0, -0.2, 1, 0.6, Color(0.2, 0.21, 0.23))
			for i in 6:
				var x := -0.42 + i * 0.17
				p.poly(PackedVector2Array([Vector2(x - 0.05 + 0.1 * m, -0.46), Vector2(x + 0.05 + 0.1 * m, -0.46), Vector2(x + 0.04, 0.02), Vector2(x - 0.04, 0.02)]), Color(0.93, 0.93, 0.9))
		"tree":
			p.box(0.05 * m, -0.18, 0.08, 0.36, Color(0.35, 0.24, 0.15))
			for c: Vector3 in [Vector3(0, 0.16, 0.22), Vector3(-0.14, 0.06, 0.16), Vector3(0.18, 0.05, 0.16)]:
				p.disc(c.x + 0.05 * m, c.y, c.z, Color(0.2, 0.45, 0.2).lightened(0.12 * absf(c.x)))
		"house":
			p.box(0, -0.12, 0.62, 0.38, Color(0.88, 0.8, 0.66))
			p.poly(PackedVector2Array([Vector2(-0.4, 0.07), Vector2(0.4, 0.07), Vector2(0, 0.34)]), Color(0.55, 0.2, 0.16))
			p.box(0.14 * m, -0.18, 0.13, 0.26, Color(0.3, 0.2, 0.14))
			p.box(-0.14 * m, -0.08, 0.16, 0.14, Color(0.55, 0.75, 0.88))
		"mailbox":
			p.box(0, -0.24, 0.05, 0.3, Color(0.4, 0.3, 0.22))
			p.box(0, 0.03, 0.42, 0.22, Color(0.2, 0.32, 0.6))
			p.disc(0, 0.14, 0.21, Color(0.2, 0.32, 0.6), 0.0, PI, 0.5)
			p.box(0.23 * m, 0.16, 0.03, 0.18, Color(0.85, 0.15, 0.1))
		"cone":
			p.box(0, -0.3, 0.46, 0.06, Color(0.9, 0.36, 0.06))
			p.poly(PackedVector2Array([Vector2(-0.17, -0.27), Vector2(0.17, -0.27), Vector2(0.03, 0.26), Vector2(-0.03, 0.26)]), Color(0.98, 0.42, 0.08))
			p.poly(PackedVector2Array([Vector2(-0.115, -0.08), Vector2(0.115, -0.08), Vector2(0.08, 0.05), Vector2(-0.08, 0.05)]), Color(0.95, 0.95, 0.95))
		"boat":
			p.box(0, -0.33, 1, 0.34, Color(0.16, 0.34, 0.5))
			p.poly(PackedVector2Array([Vector2(-0.34, -0.1), Vector2(0.34, -0.1), Vector2(0.22, -0.26), Vector2(-0.24, -0.26)]), Color(0.92, 0.92, 0.9))
			p.box(0, 0.12, 0.03, 0.44, Color(0.4, 0.3, 0.2))
			p.poly(PackedVector2Array([Vector2(0.03 * m, -0.04), Vector2(0.27 * m, -0.04), Vector2(0.03 * m, 0.32)]), Color(0.95, 0.88, 0.75))

# ---------- people ----------

## Passport photos: one person, and eight robots with an idea of what a person looks like.
static func _portrait(p: Pen, key: String) -> void:
	p.box(0, 0, 1, 1, Color(0.78, 0.83, 0.86))
	var dark := Color(0.09, 0.09, 0.1)
	if key == "human":
		var skin := Color(0.86, 0.64, 0.5)
		p.disc(0, -0.62, 0.42, Color(0.2, 0.26, 0.24), 0.0, PI)
		p.box(0, -0.2, 0.15, 0.16, skin.darkened(0.14))
		p.disc(0, 0.06, 0.2, skin, 0.0, TAU, 1.28)
		p.disc(0, 0.17, 0.215, Color(0.26, 0.16, 0.1), 0.0, PI, 0.95) # hair
		p.disc(-0.12, 0.17, 0.09, Color(0.26, 0.16, 0.1))
		p.disc(0.13, 0.17, 0.08, Color(0.26, 0.16, 0.1))
		for x: float in [-0.075, 0.075]:
			p.disc(x, 0.07, 0.03, Color(0.97, 0.97, 0.95), 0.0, TAU, 0.75)
			p.disc(x, 0.068, 0.014, Color(0.2, 0.3, 0.28))
			p.box(x, 0.118, 0.075, 0.014, Color(0.26, 0.16, 0.1), 0.12 * signf(x))
		p.box(0, 0.01, 0.022, 0.075, skin.darkened(0.12))
		p.line(Vector2(-0.055, -0.075), Vector2(0.06, -0.062), 0.016, Color(0.6, 0.3, 0.27))
		p.line(Vector2(0.09, 0.0), Vector2(0.13, -0.05), 0.01, Color(0.68, 0.36, 0.3)) # a scratch: it has been a long night
		return
	var n := key.to_int()
	var metal: Color = [Color(0.6, 0.63, 0.67), Color(0.72, 0.7, 0.62), Color(0.5, 0.56, 0.62), Color(0.68, 0.66, 0.7)][n % 4]
	p.box(0, -0.42, 0.62, 0.2, [Color(0.3, 0.2, 0.2), Color(0.2, 0.25, 0.4), Color(0.45, 0.4, 0.2)][n % 3])
	p.box(0, -0.25, 0.12, 0.2, metal.darkened(0.4))
	p.box(0, 0.03, 0.42, 0.44, metal)
	p.box(0, 0.03, 0.36, 0.38, metal.lightened(0.12))
	var eye: Color = [Color(1.0, 0.2, 0.12), Color(1.0, 0.6, 0.1), Color(0.2, 0.85, 1.0)][n % 3]
	if n % 3 == 1: # one wide visor
		p.box(0, 0.09, 0.3, 0.07, dark)
		p.box(0.04, 0.09, 0.09, 0.05, eye)
	else:
		for x: float in [-0.095, 0.095]:
			p.disc(x, 0.09, 0.056, dark)
			p.disc(x, 0.09, 0.032, eye)
	for i in 4:
		p.box(-0.075 + i * 0.05, -0.09, 0.02, 0.05, dark) # a grille for a mouth
	match n:
		0: # a moustache
			for s: float in [-1.0, 1.0]:
				p.disc(0.06 * s, -0.035, 0.07, Color(0.25, 0.16, 0.1), 0.0, TAU, 0.45)
		1: # a wig
			p.disc(0, 0.2, 0.28, Color(0.95, 0.8, 0.35), 0.0, PI, 0.75)
			for s: float in [-1.0, 1.0]:
				p.box(0.25 * s, 0.03, 0.1, 0.4, Color(0.95, 0.8, 0.35))
		2: # a bowler
			p.box(0, 0.25, 0.5, 0.045, dark)
			p.disc(0, 0.27, 0.18, dark, 0.0, PI)
		3: # glasses, a nose
			for s: float in [-1.0, 1.0]:
				p.ring(0.095 * s, 0.09, 0.09, 0.018, dark)
			p.disc(0, 0.0, 0.055, Color(0.95, 0.7, 0.58))
		4: # a beard
			p.disc(0, -0.06, 0.2, Color(0.42, 0.24, 0.12), PI, TAU, 1.1)
			p.box(0, -0.09, 0.12, 0.03, Color(0.9, 0.5, 0.45))
		5: # lipstick, a hat with a flower
			p.disc(0, -0.09, 0.075, Color(0.85, 0.1, 0.2), 0.0, TAU, 0.5)
			p.box(0, 0.26, 0.56, 0.05, Color(0.95, 0.9, 0.8))
			p.disc(0, 0.28, 0.17, Color(0.95, 0.9, 0.8), 0.0, PI)
			p.disc(0.15, 0.3, 0.05, Color(0.95, 0.35, 0.5))
		6: # a paper bag with a smile
			p.box(0, 0.06, 0.48, 0.54, Color(0.76, 0.6, 0.4))
			for x: float in [-0.095, 0.095]:
				p.disc(x, 0.1, 0.045, dark)
				p.disc(x, 0.1, 0.02, eye)
			p.ring(0, 0.02, 0.15, 0.025, dark, PI * 1.15, PI * 1.85)
		7: # a name badge
			p.box(0.0, 0.26, 0.3, 0.05, Color(0.75, 0.1, 0.1))
			p.box(0.12, -0.4, 0.3, 0.13, Color(0.96, 0.96, 0.96))
			p.box(0.12, -0.36, 0.3, 0.05, Color(0.8, 0.12, 0.12))
			for i in 3:
				p.box(0.03 + i * 0.09, -0.42, 0.06, 0.02, dark)
