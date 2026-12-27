extends Node
## GoRules without a scene: what a group and its liberties are, that a stone without one is
## taken and one that would have none may not be put, ko, what is a wedge, and what the
## ranking prefers: the capture, then to save its own, then to threaten. And what one look at
## the whole board costs.
##   godot --headless --path . --audio-driver Dummy res://tests/go_rules_probe.tscn

var _fails: Array[String] = []

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

## A position from rows, the far one first: x black, o white.
func _pos(rows: Array) -> PackedInt32Array:
	var b := GoRules.start()
	for r in rows.size():
		var line: String = rows[r]
		for c in line.length():
			b[GoRules.at(c, rows.size() - 1 - r)] = {"x": 1, "o": 2}.get(line[c], 0)
	return b

func _ready() -> void:
	var X := GoRules.BLACK
	var O := GoRules.WHITE
	var b := _pos(["....", ".xx.", "...."])
	var g := GoRules.group(b, GoRules.at(1, 1))
	_check(g[0].size() == 2 and g[1].size() == 6, "two that touch are one group with six liberties", "%d, %d" % [g[0].size(), g[1].size()])
	_check(GoRules.group(_pos(["x"]), 0)[1].size() == 2, "a stone in the corner has two")
	_check(GoRules.group(_pos([".x", "x."]), GoRules.at(1, 1))[0].size() == 1, "corners do not join")

	b = _pos([".o..", "oxo.", "...."])
	var p := GoRules.play(b, GoRules.at(1, 0), O)
	_check(p["ok"] and p["taken"] == PackedInt32Array([GoRules.at(1, 1)]) and p["b"][GoRules.at(1, 1)] == 0, "the fourth side takes it")
	b = _pos([".oo.", "oxxo", ".o.."])
	p = GoRules.play(b, GoRules.at(2, 0), O)
	_check((p["taken"] as PackedInt32Array).size() == 2, "and two at once")
	b = _pos([".o.", "o.o", ".o."])
	_check(not GoRules.play(b, GoRules.at(1, 1), X)["ok"], "no stone where it would have no liberty")
	_check(GoRules.play(b, GoRules.at(1, 1), O)["ok"], "unless it joins its own")
	b = _pos([".xo.", "x.xo", ".xo."])
	p = GoRules.play(b, GoRules.at(1, 1), O)
	_check(p["ok"] and (p["taken"] as PackedInt32Array).size() == 1, "or takes one")
	_check(p["ko"] == GoRules.at(2, 1) and not GoRules.play(p["b"], p["ko"], X, p["ko"])["ok"], "which is not taken straight back")
	_check(GoRules.play(p["b"], p["ko"], X, -1)["ok"], "but is a move later")

	_check(GoRules.wedges(_pos(["...", "x.x", "..."]), GoRules.at(1, 1), O), "between two that face each other is a wedge")
	_check(not GoRules.wedges(_pos([".x.", "x.x", "..."]), GoRules.at(1, 1), O) and not GoRules.wedges(_pos(["...", "x..", "..."]), GoRules.at(1, 1), O), "between three, or beside one, is not")
	_check(GoRules.last_liberties(_pos([".o.", "oxo", "..."]), X) == {GoRules.at(1, 0): 1}, "the last liberty is where one more stone takes it")

	# What it wants.
	b = _pos([".........", "..x......", ".xo......", "..x..x...", "....oxo..", ".........", "........."])
	var best: Array = GoRules.ranked(b, X, -1, 5)
	_check(best[0][1] == GoRules.at(3, 4), "it takes what it can take", GoRules.name_of(best[0][1]))
	b = _pos([".........", ".........", "...o.....", "..oxo....", ".........", ".........", "........."])
	best = GoRules.ranked(b, X, -1, 5)
	_check(best[0][1] == GoRules.at(3, 2), "it runs with what would be taken", GoRules.name_of(best[0][1]))
	_check(GoRules.worth(b, GoRules.at(3, 2), O, -1, 1) > GoRules.WIN, "the last capture is worth the game")
	b = _pos([".........", ".........", ".........", "...xo....", "....x....", ".........", "........."])
	best = GoRules.ranked(b, X, -1, 5)
	_check(best[0][1] in [GoRules.at(4, 4), GoRules.at(5, 3)], "it threatens", GoRules.name_of(best[0][1]))
	b = _pos([".x.", "x.x", ".x."])
	_check(GoRules.worth(b, GoRules.at(1, 1), X, -1, 5) < 0.0, "it does not fill its own eye")

	b = GoRules.start()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for k in 34:
		var i := rng.randi_range(0, 80)
		var q := GoRules.play(b, i, 1 + k % 2)
		if q["ok"]:
			b = q["b"]
	var t := Time.get_ticks_usec()
	for k in 10:
		GoRules.ranked(b, X, -1, 5)
	print("  a look at the whole board: %.2f ms" % ((Time.get_ticks_usec() - t) / 10000.0))

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
