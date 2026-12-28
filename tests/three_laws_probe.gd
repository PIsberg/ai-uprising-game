extends Node
## Probe: the numbers behind the RUNAROUND event (ThreeLaws), and nothing else. An order said once and
## a calm robot balance on the ring; there the two pulls are equal; two more orders leave it outside
## the pool and three do not; damage pushes it out, and it gets over that; harm to a human counts by
## what they had, for a while, for each by themselves, and nothing the other two laws do changes it.
##   godot --headless --path . --audio-driver Dummy res://tests/three_laws_probe.tscn

var _ok := true

func _check(cond: bool, what: String, detail: String = "") -> void:
	print("  %s %s  %s" % ["ok  " if cond else "FAIL", what, detail])
	if not cond:
		_ok = false

func _ready() -> void:
	var l := ThreeLaws.new()
	_check(is_equal_approx(l.balance(), ThreeLaws.HOME), "said once, to a calm robot: the ring", "%.2f m" % l.balance())
	for k: Vector2 in [Vector2(1, 1), Vector2(2, 1), Vector2(1, 1.8), Vector2(3, 2)]:
		l.pull = k.x
		l.push = k.y
		_check(is_equal_approx(l.pull, l.push * pow(ThreeLaws.HOME / l.balance(), 2.0)), "there both pull equally hard", "%s: %.2f m" % [k, l.balance()])
	l = ThreeLaws.new()
	var at: Array[float] = []
	for i in 3:
		l.order()
		at.append(l.balance())
	_check(at[0] > at[1] and at[1] > Runaround.POOL and at[2] < Runaround.POOL, "the third order is the one that sends it in", str(at))
	l = ThreeLaws.new()
	l.hurt(40.0)
	_check(l.balance() > ThreeLaws.HOME and l.balance() < ThreeLaws.BOLTS, "a hit sends it further out", "%.2f m" % l.balance())
	for i in 600:
		l.tick(1.0 / 60.0)
	_check(is_equal_approx(l.balance(), ThreeLaws.HOME), "and it gets over it", "%.2f m after 10 s" % l.balance())
	for i in 6:
		l.hurt(20.0)
	_check(l.balance() > ThreeLaws.BOLTS, "six in a row and it does not come back", "%.2f m" % l.balance())
	l = ThreeLaws.new()
	l.need = 0.3
	l.harm(1, 29.0)
	_check(l.first(1, 71.0) < 1.0 and l.first(1, 71.0) > 0.9, "29 of 100 is not enough", "%.2f" % l.first(1, 71.0))
	l.harm(1, 1.0)
	_check(l.first(1, 70.0) >= 1.0, "30 are")
	_check(l.first(2, 70.0) == 0.0, "another human's harm is their own")
	l.harm(2, 12.0)
	_check(l.first(2, 28.0) >= 1.0, "for somebody with 40 it is 12")
	l.pull = 0.01
	l.push = 50.0
	_check(l.first(1, 70.0) >= 1.0, "however afraid it is")
	for i in 60:
		l.tick(1.0 / 30.0)
	l.harm(1, 5.0)
	_check(l.first(1, 65.0) >= 1.0, "two seconds later it still counts")
	for i in 33:
		l.tick(1.0 / 30.0)
	_check(l.first(1, 65.0) > 0.0 and l.first(1, 65.0) < 0.5, "after three only what came later", "%.2f" % l.first(1, 65.0))
	print("RESULT ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)
