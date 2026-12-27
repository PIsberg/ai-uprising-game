class_name LossSurface
# @lat: [[level-system#The Loss Landscape]]
extends RefCounted
## The ground of The Loss Landscape: a function of two numbers, whose height is how wrong you
## are. `height` is the function, `ground` what is built of it (a sheet of triangles, which is
## what feet and skis stand on), `normal` its slope, `loss` the height as a training log
## would have it. Everything goes by `s`, the metres from the start: down a slope with a hill
## in it, through a first minimum, over a plateau and a cliff, through a second, into the
## last. Each minimum has a wall too steep to walk behind it, and a saddle beside that.
## tests/descent_probe.

const WIDE := 116.0        ## m across
const LONG := 392.0
const START := 190.0       ## z where s is 0
const STEP := 2.0          ## m of a cell
const TOP := 62.0
const COLS := int(WIDE / STEP) + 1
const ROWS := int(LONG / STEP) + 1
const RAW := 10.8          ## ln(50257): what a model that knows nothing scores

## [s of its floor, x of its floor, s of the wall behind it, x of the saddle]
const MINIMA: Array[Array] = [[106.0, -10.0, 127.0, 27.0], [242.0, 11.0, 262.0, -27.0]]
const PLATEAU := Vector2(140.0, 202.0)
const CLIFF := Vector2(206.0, 226.0)
const LAST := Vector2(0.0, 326.0)  ## x and s of the global minimum
const BOWL := 44.0                 ## its radius

var _h := PackedFloat32Array()

func _init() -> void:
	_h.resize(COLS * ROWS)
	for r in ROWS:
		for c in COLS:
			_h[r * COLS + c] = height(c * STEP - WIDE * 0.5, START + 2.0 - r * STEP)

static func _dip(dx: float, ds: float, wx: float, ws: float) -> float:
	return exp(-(dx * dx) / (wx * wx) - (ds * ds) / (ws * ws))

static func height(x: float, z: float) -> float:
	var s := START - z
	var y := TOP - 34.0 * smoothstep(12.0, 94.0, s)
	y += 8.0 * _dip(x - 3.0, s - 54.0, 10.0, 13.0)
	y += 0.7 * sin(s * 0.4 + x * 0.12) * cos(x * 0.31) * smoothstep(18.0, 34.0, s) * (1.0 - smoothstep(78.0, 94.0, s))
	y -= 4.0 * _dip(x - MINIMA[0][1], s - MINIMA[0][0], 17.0, 12.0)
	y += _wall(x, s, 0, 9.0)
	y -= 1.5 * smoothstep(PLATEAU.x, PLATEAU.y, s)
	y -= 25.0 * smoothstep(CLIFF.x, CLIFF.y, s)
	y -= 4.0 * _dip(x - MINIMA[1][1], s - MINIMA[1][0], 16.0, 11.0)
	y += _wall(x, s, 1, 9.0)
	y -= 19.5 * (1.0 - smoothstep(7.0, BOWL, Vector2(x - LAST.x, s - LAST.y).length()))
	var side := maxf(0.0, absf(x) - 27.0)
	y += 0.028 * side * side * (1.0 + 0.24 * sin(s * 0.11 + signf(x)) + 0.12 * sin(s * 0.23 + x * 0.1))
	y += 0.05 * pow(maxf(0.0, s - 366.0), 2.0) # and the far end
	return y

## The step up behind a minimum: 14 m long and steep, but over 50 m at the saddle.
static func _wall(x: float, s: float, i: int, up: float) -> float:
	var at: float = MINIMA[i][2]
	var easy := exp(-pow((x - float(MINIMA[i][3])) / 10.0, 2.0))
	var half := 7.0 + 18.0 * easy
	return up * smoothstep(at - half, at + half, s) + 2.6 * (1.0 - easy) * exp(-pow((s - at - 8.0) / 6.0, 2.0))

## The point `s` metres down the way, `x` across, `up` over the ground.
static func place(s: float, x: float, up := 0.0) -> Vector3:
	return Vector3(x, height(x, START - s) + up, START - s)

static func loss(y: float) -> float:
	return 0.02 + RAW * pow(clampf(y / TOP, 0.0, 1.5), 1.3)

static func s_of(at: Vector3) -> float:
	return START - at.z

static func inside(x: float, z: float) -> bool:
	return absf(x) < WIDE * 0.5 - 0.1 and START - z > -1.9 and START - z < LONG - 2.1

func vertex(c: int, r: int) -> Vector3:
	return Vector3(c * STEP - WIDE * 0.5, _h[r * COLS + c], START + 2.0 - r * STEP)

## The height of the sheet itself: two triangles to a cell, as `mesh` cuts them.
func ground(x: float, z: float) -> float:
	var u := clampf((x + WIDE * 0.5) / STEP, 0.0, COLS - 1.001)
	var v := clampf((START + 2.0 - z) / STEP, 0.0, ROWS - 1.001)
	var c := int(u)
	var r := int(v)
	u -= c
	v -= r
	var a := _h[r * COLS + c]
	var b := _h[r * COLS + c + 1]
	var d := _h[(r + 1) * COLS + c]
	var e := _h[(r + 1) * COLS + c + 1]
	if u + v <= 1.0:
		return a + (b - a) * u + (d - a) * v
	return e + (d - e) * (1.0 - u) + (b - e) * (1.0 - v)

static func normal(x: float, z: float) -> Vector3:
	const D := 0.6
	return Vector3(height(x - D, z) - height(x + D, z), 2.0 * D, height(x, z - D) - height(x, z + D)).normalized()

## Downhill, as long as the slope is steep: what an optimizer goes by.
static func descent(x: float, z: float) -> Vector3:
	var n := normal(x, z)
	return Vector3(n.x, 0.0, n.z) / maxf(n.y, 0.05)

func mesh() -> ArrayMesh:
	var at := PackedVector3Array()
	var up := PackedVector3Array()
	var ix := PackedInt32Array()
	for r in ROWS:
		for c in COLS:
			var p := vertex(c, r)
			at.append(p)
			up.append(normal(p.x, p.z))
			if c < COLS - 1 and r < ROWS - 1:
				var i := r * COLS + c
				ix.append_array([i, i + COLS, i + 1, i + 1, i + COLS, i + COLS + 1])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = at
	a[Mesh.ARRAY_NORMAL] = up
	a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m
