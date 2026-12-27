extends Node
## Probe: the trail a player leaves in Relay Node 9 and the ring that closes on it (AntTrail), as
## plain geometry: no level, no robots.
## (1) laid: a point every 0.6 m, none on the spot, and following it leads to where the feet are.
## (2) rings: a circle, a square, a figure of eight and a ring that nearly meets close once a lap;
##     one too small, too big, too thin (there and back) or with a floor between does not.
## (3) fight: a minute of somebody who strafes, backs off and turns, forty times: how often a ring
##     closes that nobody meant to run.
## (4) breaks: a jump of more than 3 m, a wipe, and age, for the trail and for a ring.
##   godot --headless --path . --audio-driver Dummy res://tests/ant_trail_probe.tscn

var _fails: Array[String] = []

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, " ", more)
	if not ok:
		_fails.append(what)

## Feet at 7 m/s through the corners of `way`, a tick at a time.
func _walk(t: AntTrail, way: Array, from := 0.0, speed := 7.0) -> float:
	var now := from
	var at: Vector3 = way[0]
	t.lay(at, now)
	for k in range(1, way.size()):
		var to: Vector3 = way[k]
		while at.distance_to(to) > 0.001:
			at = at.move_toward(to, speed / 60.0)
			now += 1.0 / 60.0
			t.lay(at, now)
	return now

func _circle(r: float, laps := 1.0, centre := Vector3.ZERO, climb := 0.0) -> Array:
	var out := []
	for i in int(48 * laps) + 1:
		var a := TAU * i / 48.0
		out.append(centre + Vector3(cos(a) * r, climb * i / 48.0, sin(a) * r))
	return out

func _rings_of(way: Array) -> Array:
	var t := AntTrail.new()
	_walk(t, way)
	return t.rings

func _ready() -> void:
	print("-- laid")
	var t := AntTrail.new()
	var now := _walk(t, [Vector3.ZERO, Vector3(12, 0, 0), Vector3(12, 0, 9)])
	_check(t.pts.size() >= 29 and t.pts.size() <= 36, "a point every 0.6 m or a little more", "(%d in 21 m)" % t.pts.size())
	var had := t.pts.size()
	for i in 200:
		t.lay(Vector3(12, 0, 9), now)
	_check(t.pts.size() - had <= 1, "none for standing still")
	var w := t.nearest(Vector3(5, 0, 1.2), 2.0, now)
	_check(w >= 0.0 and t.place(w).at.distance_to(Vector3(5, 0, 0)) < 0.5, "it is found from the side")
	_check(t.nearest(Vector3(5, 0, 3.0), 2.0, now) < 0.0, "not from 3 m off")
	_check(t.nearest(Vector3(5, 4, 0), 2.0, now) < 0.0, "nor from a floor above")
	var walked := 0.0
	while t.place(w).ok and walked < 60.0:
		w += 0.1
		walked += 0.1
	_check(t.at_end(w) and t.pts[-1].distance_to(Vector3(12, 0, 9)) < 0.6 and absf(walked - 16.0) < 1.0, "and leads to the feet", "(%.1f m)" % walked)

	print("-- rings")
	for c: Array in [
			["a circle of 4 m", _circle(4.0, 1.1), 1], ["two laps of it", _circle(4.0, 2.1), 2],
			["a square of 6 m", [Vector3.ZERO, Vector3(6, 0, 0), Vector3(6, 0, 6), Vector3(0, 0, 6), Vector3(0, 0, -2)], 1],
			["8 by 4 m", [Vector3.ZERO, Vector3(8, 0, 0), Vector3(8, 0, 4), Vector3(0, 0, 4), Vector3(0, 0, -2)], 1],
			["a ring that stops 0.3 m short", [Vector3.ZERO, Vector3(7, 0, 0), Vector3(7, 0, 7), Vector3(0.8, 0, 7), Vector3(0.8, 0, 0.3)], 1],
			["an eight", _circle(4.0, 1.0) + _circle(-4.0, 1.05, Vector3(8, 0, 0)), 2],
			["a circle of 1.9 m, too small", _circle(1.9, 1.1), 0], ["one of 12.5 m, too big", _circle(12.5, 1.1), 0],
			["there and back", [Vector3.ZERO, Vector3(14, 0, 0), Vector3(14, 0, 0.7), Vector3(0, 0, 0.7), Vector3(-3, 0, 0)], 0],
			["12 m by 1.4 m", [Vector3.ZERO, Vector3(12, 0, 0), Vector3(12, 0, 1.4), Vector3(0, 0, 1.4), Vector3(0, 0, -2)], 0],
			["a spiral stair", _circle(4.0, 2.0, Vector3.ZERO, 3.0), 0],
		]:
		var got: int = _rings_of(c[1]).size()
		_check(got == c[2], "%s: %d" % [c[0], c[2]], "(%d)" % got)
	var ring: AntTrail.Ring = _rings_of(_circle(4.0, 1.1))[0]
	_check(absf(ring.length - TAU * 4.0) < 1.5 and ring.centre.length() < 0.5, "it is as long as it was run", "(%.1f m)" % ring.length)
	var u := 0.0
	var worst := 0.0
	var turned := 0.0
	var last := ring.place(0.0).at as Vector3
	for i in 200:
		u += ring.length * 2.0 / 200.0
		var p: Vector3 = ring.place(u).at
		worst = maxf(worst, absf(Vector2(p.x, p.z).length() - 4.0))
		turned += Vector2(last.x, last.z).angle_to(Vector2(p.x, p.z))
		last = p
	_check(worst < 0.4 and absf(turned - TAU * 2.0) < 0.3, "and goes round and round", "(%.2f m off, %.1f turns)" % [worst, turned / TAU])

	print("-- followed")
	t = AntTrail.new()
	now = _walk(t, [Vector3(-20, 0, 0), Vector3(4, 0, 0)] + _circle(4.0, 1.1) + [Vector3(30, 0, 12)])
	_check(t.rings.size() == 1, "a way in, a ring and a way out")
	ring = t.rings[0]
	_check(t.ring_at(10.0) == null and t.ring_at((ring.from + ring.to) * 0.5) == ring and t.ring_at(ring.to + 3.0) == null, "who is on its stretch is in it, who is past it is not")

	print("-- a fight")
	var by_chance := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for run in 40:
		t = AntTrail.new()
		var at := Vector3.ZERO
		var foe := Vector3(0, 0, -14)
		now = 0.0
		var dir := Vector3.RIGHT
		var rest := 0.0
		for i in 60 * 60:
			rest -= 1.0 / 60.0
			if rest <= 0.0: # sideways to whoever shoots, now and then forward or back
				rest = rng.randf_range(0.35, 1.4)
				var to := (foe - at).normalized()
				var side := Vector3(-to.z, 0, to.x) * (1.0 if rng.randf() < 0.5 else -1.0)
				dir = (side + to * rng.randf_range(-0.7, 0.7)).normalized()
				if rng.randf() < 0.12:
					foe = at + Vector3(rng.randf_range(-16, 16), 0, rng.randf_range(-16, 16))
			at += dir * 5.5 / 60.0
			now += 1.0 / 60.0
			t.lay(at, now)
		by_chance += t.closed_ever
	_check(by_chance / 40.0 < 2.0, "a ring nobody meant closes less than twice a minute", "(%.2f, n = 40 minutes)" % (by_chance / 40.0))

	print("-- breaks")
	t = AntTrail.new()
	now = _walk(t, [Vector3.ZERO, Vector3(6, 0, 0)])
	now = _walk(t, [Vector3(11, 0, 0), Vector3(16, 0, 0)], now)
	w = t.nearest(Vector3(1, 0, 0), 1.0, now)
	while t.place(w).ok:
		w += 0.1
	_check(not t.at_end(w), "a jump of 5 m is a gap in it")
	t = AntTrail.new()
	var three_quarters := _circle(4.0, 0.6)
	now = _walk(t, three_quarters)
	now = _walk(t, _circle(4.0, 1.2).slice(38), now)
	_check(t.rings.is_empty(), "and no ring closes over a gap")
	t = AntTrail.new()
	now = _walk(t, _circle(4.0, 1.1))
	ring = t.rings[0]
	var n := t.wipe(Vector3(-4, 0, 0), 2.0)
	_check(n.size() > 3 and ring.broken, "a wipe takes %d points and the ring with it" % n.size())
	_check(t.nearest(Vector3(-4, 0, 0), 1.5, now) < 0.0 and t.nearest(Vector3(4, 0, 0), 1.5, now) >= 0.0, "and nothing outside it")
	_check(t.wipe(Vector3(-4, 0, 0), 2.0).is_empty(), "what is gone is not wiped twice")
	t = AntTrail.new()
	now = _walk(t, _circle(4.0, 1.1))
	t.age(now + AntTrail.LIFE * 0.5)
	_check(t.rings.size() == 1 and t.nearest(Vector3(4, 0, 0), 1.0, now + AntTrail.LIFE * 0.5) >= 0.0, "after half its life it is there")
	t.rings[0].ants = 3
	t.age(now + AntTrail.LIFE + 1.0)
	_check(t.pts.is_empty() and t.rings.size() == 1, "after all of it the trail is gone, a ring somebody walks is not")
	t.rings[0].ants = 0
	t.age(now + AntTrail.LIFE + 1.0)
	_check(t.rings.is_empty(), "and goes with the last of them")
	now = _walk(t, [Vector3(2, 0, 2), Vector3(9, 0, 2)], now + 40.0)
	_check(t.nearest(Vector3(8, 0, 2), 1.0, now) >= 0.0, "a new one begins after that")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	get_tree().quit(0 if _fails.is_empty() else 1)
