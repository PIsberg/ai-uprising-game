class_name AntTrail
# @lat: [[level-system#The Colony]]
extends RefCounted
## What one player's feet leave on the floor of Relay Node 9, for ants to follow (AntColony): a
## point every STEP or a little more, each with the time it was laid. Where the feet come back to their own trail a
## RING closes: whoever follows the trail onto that stretch goes round it from then on. Plain
## geometry, no nodes: tests/ant_trail_probe.
##
## Places on it are given as metres from its beginning ("way"), which stay the same as the old end
## of it is forgotten.

const STEP := 0.6        ## m between two points
const LIFE := 26.0       ## s a point can be smelled
const GAP := 3.0         ## m: feet that come down further off begin a new piece
const RING_MIN := 14.0   ## m round: in a smaller one they would tread on each other
const RING_MAX := 70.0
const CLOSE := 1.0       ## m from the old trail is on it
const LEVEL := 1.0       ## m higher or lower is another floor
const ROUND := 0.45      ## 4 pi area / length^2: 1 for a circle, 0.79 for a square, 0.44 for 5 by 1
const MOST := 6          ## rings kept

class Ring:
	extends RefCounted
	var pts := PackedVector3Array()
	var way := PackedFloat32Array() ## m from pts[0]
	var length := 0.0
	var centre := Vector3.ZERO
	var from := 0.0          ## the stretch of the trail it is
	var to := 0.0
	var born := 0.0
	var ants := 0            ## going round in it: as long as somebody does, it lasts
	var broken := false

	## Where `u` metres round are, and which way it goes there.
	func place(u: float) -> Dictionary:
		var d := fposmod(u, length)
		var i := clampi(way.bsearch(d, false) - 1, 0, pts.size() - 1)
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var seg := (way[i + 1] if i + 1 < way.size() else length) - way[i]
		return {"at": a.lerp(b, clampf((d - way[i]) / maxf(seg, 0.001), 0.0, 1.0)), "dir": (b - a).normalized()}

	## How far round the point nearest to `at` is.
	func nearest(at: Vector3) -> float:
		var best := 0
		for i in pts.size():
			if pts[i].distance_squared_to(at) < pts[best].distance_squared_to(at):
				best = i
		return way[best]

var pts := PackedVector3Array()
var born := PackedFloat32Array()
var way := PackedFloat32Array()
var cut := PackedByteArray()    ## 1: nothing leads here from the point before
var gone := PackedByteArray()   ## 1: wiped
var tag := PackedInt32Array()   ## for whoever draws it (AntColony: the mark on the floor)
var rings: Array[Ring] = []
var closed_ever := 0

var _after := 0.0               ## way: the next ring begins after the last one
var _last_way := 0.0

## Feet on the floor at `p`. The ring that closes there, or null.
func lay(p: Vector3, now: float) -> Ring:
	var n := pts.size()
	var far := pts[n - 1].distance_to(p) if n > 0 else INF
	if far < STEP:
		if gone[n - 1] == 0:
			born[n - 1] = now # whoever stands there is there still
		return null
	var fresh := n == 0 or far > GAP
	_last_way += GAP if fresh else far
	pts.append(p)
	born.append(now)
	way.append(_last_way)
	cut.append(1 if fresh else 0)
	gone.append(0)
	tag.append(-1)
	return null if fresh else _close(n, now)

func _close(n: int, now: float) -> Ring:
	var p := pts[n]
	var j := n - 1
	while j >= 0 and way[n] - way[j] <= RING_MAX and way[j] >= _after:
		if gone[j] == 1 or cut[j + 1] == 1:
			return null
		if way[n] - way[j] >= RING_MIN and absf(pts[j].y - p.y) < LEVEL and _off(p, pts[j], pts[j + 1]) <= CLOSE:
			var r := _ring(j + 1, n)
			if r != null:
				r.born = now
				rings.append(r)
				closed_ever += 1
				_after = way[n]
				if rings.size() > MOST:
					for old in rings:
						if old.ants == 0:
							old.broken = true
							rings.erase(old)
							break
				return r
		j -= 1
	return null

static func _off(p: Vector3, a: Vector3, b: Vector3) -> float:
	var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z))
	return q.distance_to(Vector2(p.x, p.z))

## The points i..n as a ring, or null when they are there and back rather than round.
func _ring(i: int, n: int) -> Ring:
	var r := Ring.new()
	var area := 0.0
	for k in range(i, n + 1):
		var a := pts[k]
		var b := pts[k + 1] if k < n else pts[i]
		area += a.x * b.z - b.x * a.z
		r.pts.append(a)
		r.way.append(r.length)
		r.length += a.distance_to(b)
		r.centre += a
	r.centre /= r.pts.size()
	if 2.0 * TAU * absf(area) * 0.5 / (r.length * r.length) < ROUND:
		return null
	r.from = way[i]
	r.to = way[n]
	return r

## The tags of the points between two ways.
func tags(from: float, to: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(way.bsearch(from), pts.size()):
		if way[i] > to:
			break
		out.append(tag[i])
	return out

## Where the trail is at `w`: {ok, at, dir}. Not ok: past either end, or a piece is missing there.
func place(w: float) -> Dictionary:
	var i := way.bsearch(w)
	if pts.is_empty() or i >= pts.size() or w < way[0] - 0.01:
		return {"ok": false, "at": pts[-1] if not pts.is_empty() else Vector3.ZERO, "dir": Vector3.ZERO}
	if i == 0 or cut[i] == 1:
		return {"ok": gone[i] == 0 and way[i] - w < 0.01, "at": pts[i], "dir": Vector3.ZERO}
	if gone[i] == 1 or gone[i - 1] == 1:
		return {"ok": false, "at": pts[i - 1], "dir": Vector3.ZERO}
	var a := pts[i - 1]
	var b := pts[i]
	return {"ok": true, "at": a.lerp(b, (w - way[i - 1]) / (way[i] - way[i - 1])), "dir": (b - a).normalized()}

## Past the last point: where the feet are.
func at_end(w: float) -> bool:
	return not pts.is_empty() and w >= way[-1]

## The way of the nearest point past `after` that can be smelled from `at`, or -1.
func nearest(at: Vector3, reach: float, now: float, after := -1.0) -> float:
	var best := -1.0
	var bd := reach
	for i in pts.size():
		if gone[i] == 1 or way[i] <= after or now - born[i] > LIFE or absf(pts[i].y - at.y) > 1.5:
			continue
		var d := Vector2(pts[i].x - at.x, pts[i].z - at.z).length()
		if d < bd:
			bd = d
			best = way[i]
	return best

## The ring whose stretch `w` is on.
func ring_at(w: float) -> Ring:
	for r in rings:
		if not r.broken and w >= r.from and w <= r.to:
			return r
	return null

## Takes away what lies within `reach` of `at`, and any ring that runs through there. Their tags.
func wipe(at: Vector3, reach: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in pts.size():
		if gone[i] == 0 and pts[i].distance_to(at) < reach:
			gone[i] = 1
			out.append(tag[i])
	for r: Ring in rings.duplicate():
		for p in r.pts:
			if p.distance_to(at) < reach:
				r.broken = true
				rings.erase(r)
				break
	return out

## Forgets what nobody can smell any more. Call it now and then.
func age(now: float) -> void:
	var n := 0
	while n < born.size() and now - born[n] > LIFE:
		n += 1
	if n >= 24 or n == born.size():
		pts = pts.slice(n)
		born = born.slice(n)
		way = way.slice(n)
		cut = cut.slice(n)
		gone = gone.slice(n)
		tag = tag.slice(n)
	for r: Ring in rings.duplicate():
		if r.broken:
			rings.erase(r)
		elif r.ants <= 0 and now - r.born > LIFE:
			r.broken = true
			rings.erase(r)
