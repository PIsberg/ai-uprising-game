extends Node
## PaddleMind without a scene: from nothing it learns to catch the balls it is played, by
## replaying them; it learns the habit of who plays (a ball that always breaks to the same
## side late) and not only where the ball is; it is lost on one it never saw; and what a
## night's dreaming costs.
##   godot --headless --path . --audio-driver Dummy res://tests/paddle_mind_probe.tscn

var _fails: Array[String] = []
var _rng := RandomNumberGenerator.new()

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, " ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

## A ball from 32 m off: at `breaks` s before it is there somebody pushes it by `push` m/s.
func _ball(push: float, breaks: float = 0.8, vz: float = 15.5, drift: float = 3.0) -> PackedVector3Array:
	var x := _rng.randf_range(-9.0, 9.0)
	var vx := _rng.randf_range(-drift, drift)
	var z := 32.0
	var out := PackedVector3Array()
	var done := false
	while z > 0.0:
		if not done and z / vz <= breaks:
			done = true
			vx += push
		out.append(Vector3(x, vx, z / vz))
		x += vx * PaddleMind.TICK
		z -= vz * PaddleMind.TICK
		if absf(x) > 18.9:
			x = signf(x) * 37.8 - x
			vx = -vx
	out.append(Vector3(x, vx, 0.0))
	return out

func _lot(push: float, n: int = 30, breaks: float = 0.8, vz: float = 15.5) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for i in n:
		out.append(_ball(push, breaks, vz))
	return out

func _learn(m: PaddleMind, push: float, n: int) -> void:
	for i in n:
		m.watch(_ball(push))
		m.dream(260)

func _ready() -> void:
	var start: Array[float] = []
	var after: Array[float] = []
	var habit: Array[float] = []
	var other: Array[float] = []
	var both: Array[float] = []
	for s in 6:
		_rng.seed = s
		var m := PaddleMind.new()
		m.rng.seed = s
		var easy := _lot(0.0)
		start.append(m.grade(easy))
		_learn(m, 0.0, 8)
		after.append(m.grade(easy))
		# Somebody who always breaks to the left.
		m = PaddleMind.new()
		m.rng.seed = s
		_learn(m, -11.0, 9)
		habit.append(m.grade(_lot(-11.0)))
		other.append(m.grade(_lot(11.0)))
		_learn(m, 11.0, 9)
		both.append(m.grade(_lot(11.0)))
	var mean := func(a: Array[float]) -> float: return a.reduce(func(x: float, y: float) -> float: return x + y, 0.0) / a.size()
	print("  catches: nothing learned %.2f; straight balls after 8 %.2f; breaking left after 9 %.2f, the same to the right %.2f, after 9 of those %.2f" % [mean.call(start), mean.call(after), mean.call(habit), mean.call(other), mean.call(both)])
	_check(mean.call(start) < 0.45, "it begins with nothing")
	_check(mean.call(after) > mean.call(start) + 0.3 and mean.call(after) > 0.75, "and catches straight balls after eight")
	_check(mean.call(habit) > mean.call(other) + 0.2, "it learns a habit: the same ball to the other side gets past it")
	_check(mean.call(both) > mean.call(other) + 0.1, "until it has seen enough of those")

	var m := PaddleMind.new()
	m.rng.seed = 3
	_check(m.epsilon() == 1.0, "every move is chance at first")
	_learn(m, 0.0, 8)
	_check(m.epsilon() < 0.1, "and next to none is after eight", "%.2f" % m.epsilon())
	m.act(1.0, 0.0, 1.0)
	_check(not m.lost, "it knows a ball like those it saw")
	m.act(-6.0, 14.0, 0.3)
	_check(m.lost, "and is lost on one that drifts as none did")
	_check(m.balls.size() == PaddleMind.MEMORY, "it keeps %d of them" % PaddleMind.MEMORY)
	var t := Time.get_ticks_usec()
	m.dream(260)
	print("  a night of 260 dreams: %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
