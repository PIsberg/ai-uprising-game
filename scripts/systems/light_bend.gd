class_name LightBend
# @lat: [[level-system#The Hole in the Yard]]
extends RefCounted
## The way round a singularity. EventHorizon says where it is; the guns, the rounds and the
## lens (shaders/singularity.gdshader) all take this one way, so a shot hits what is seen
## through the lens, not what stands behind the crosshair.
##
## The guns load this: it must not name a robot, or what does. tests/event_horizon_probe.

static var on := false
static var at := Vector3.ZERO
static var hole := 1.0    ## m from the middle to the edge of the black
static var rim := 4.0     ## m from the middle to where nothing bends any more

const SHADOW := 2.598     ## a hole looks this many times as large as it is: half of 3 * sqrt(3)
const STRIDE := 0.16      ## of the way to the middle, per step
const STEPS := 44
const CORNER := 0.012     ## rad between two legs worth a corner
const SLOWEST := 0.3      ## of its speed, for a round at the edge

static func open(centre: Vector3, black: float, far: float) -> void:
	on = black > 0.05
	at = centre
	hole = black
	rim = far

static func shut() -> void:
	on = false

## How the heading of something at `p` (seen from the middle) turns per metre: light round a
## black hole, let go of between 0.6 of the rim and the rim. The shader has the same line.
static func turn(p: Vector3, v: Vector3) -> Vector3:
	var r := p.length()
	if r >= rim or r < 0.001:
		return Vector3.ZERO
	var h := p.cross(v)
	return p * (-1.5 * (hole / SHADOW) * h.length_squared() / pow(r, 5.0)) * (1.0 - smoothstep(0.6 * rim, rim, r))

## Where a shot from `from` along `dir` goes, as corners; empty when it goes straight.
static func path(from: Vector3, dir: Vector3, far: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not on:
		return out
	var rel := at - from
	var near := rel.dot(dir)
	var miss := (rel - dir * near).length()
	if miss >= rim or (near <= 0.0 and rel.length() >= rim):
		return out
	var gone := maxf(0.0, near - sqrt(rim * rim - miss * miss))
	if gone >= far:
		return out
	var core := hole / SHADOW
	var p := from + dir * gone - at
	var v := dir
	var last := dir
	out.append(from)
	for _i in STEPS:
		var r := p.length()
		if r < core * 1.05 or gone >= far or (r >= rim and p.dot(v) > 0.0):
			break
		var ds := maxf(r * STRIDE, 0.03)
		v += turn(p, v) * ds
		if last.angle_to(v) > CORNER:
			out.append(at + p)
			last = v.normalized()
		p += v * ds
		gone += ds * v.length()
	out.append(at + p)
	if p.length() >= core * 1.05 and gone < far:
		out.append(at + p + v.normalized() * (far - gone))
	return out

## Whether that way ends in the hole.
static func ends_in(way: PackedVector3Array) -> bool:
	return not way.is_empty() and way[way.size() - 1].distance_to(at) < hole / SHADOW * 1.4

## Whether `p` is past the edge.
static func eats(p: Vector3) -> bool:
	return on and p.distance_to(at) < hole * 0.8

## Whether the black stands between the two.
static func hides(a: Vector3, b: Vector3) -> bool:
	return on and Geometry3D.get_closest_point_to_segment(at, a, b).distance_to(at) < hole

## How fast time runs at `p`.
static func clock(p: Vector3) -> float:
	return lerpf(SLOWEST, 1.0, smoothstep(hole, rim, p.distance_to(at))) if on else 1.0

## The velocity of a round after `secs` of flight past it: turned, not sped up.
static func steer(p: Vector3, velocity: Vector3, secs: float) -> Vector3:
	var speed := velocity.length()
	var left := speed * secs
	if not on or speed < 0.1 or p.distance_to(at) > rim + left:
		return velocity
	var v := velocity / speed
	var q := p - at
	for _i in 24:
		if left <= 0.0:
			break
		var ds := minf(left, maxf(q.length() * STRIDE, 0.05))
		v = (v + turn(q, v) * ds).normalized()
		q += v * ds
		left -= ds
	return v * speed
