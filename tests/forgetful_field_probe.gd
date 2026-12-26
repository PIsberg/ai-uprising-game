extends Node
## Probe: the rule of the Construct (scripts/systems/forgetful_field.gd), without a level: what is
## seen stays, what is out of sight is made anew out of what was stared at, a copy is as good as
## its distance from the nearest original of its own style allows, and what is held is an original.
##   godot --headless --path . --audio-driver Dummy res://tests/forgetful_field_probe.tscn

const F := preload("res://scripts/systems/forgetful_field.gd")

var _fail: Array[String] = []

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fail.append(what)

func _ready() -> void:
	_stays()
	_forgets()
	_stares()
	_copies()
	_alone()
	_holds()
	print("RESULT " + ("PASS" if _fail.is_empty() else "FAIL"))
	get_tree().quit(0 if _fail.is_empty() else 1)

func _field() -> ForgetfulField:
	var f := F.new(11, 15)
	f.rng.seed = 11
	for c in 11:
		f.make_real(f.at(c, 0), F.FLOOR, F.LAB)
	f.make_real(f.at(5, 7), F.FLOOR, F.GRASS)
	return f

func _all(v: int) -> PackedByteArray:
	var a := PackedByteArray()
	a.resize(165)
	a.fill(v)
	return a

func _weights(on: Array[int]) -> PackedFloat32Array:
	var w := PackedFloat32Array()
	w.resize(165)
	for i in on:
		w[i] = 1.0
	return w

## Stares at one cell for a while, with nothing else in view.
func _stare(f: ForgetfulField, i: int, secs := 1.5) -> void:
	var seen := _all(0)
	seen[i] = 1
	for k in int(secs / 0.05):
		f.look(seen, _weights([i]), _all(0), 0.05)

func _open(f: ForgetfulField) -> PackedInt32Array:
	return f.look(_all(1), _weights([]), _all(0), 0.05)

func _stays() -> void:
	var f := _field()
	_check(_open(f).size() == 165 - 12, "the first look makes everything that is not real")
	var before := [f.kind.duplicate(), f.style.duplicate(), f.depth.duplicate()]
	var made := 0
	for i in 200:
		made += _open(f).size()
	_check(made == 0 and before == [f.kind, f.style, f.depth], "10 s of looking changes nothing")

func _forgets() -> void:
	var f := _field()
	_open(f)
	for i in 7: # 0.35 s
		f.look(_all(0), _weights([]), _all(0), 0.05)
	_check(_open(f).is_empty(), "a third of a second out of sight, and it is still known")
	for i in 10:
		f.look(_all(0), _weights([]), _all(0), 0.05)
	var under := _all(0)
	under[80] = 1
	var was := [f.kind[80], f.style[80]]
	var new := f.look(_all(1), _weights([]), under, 0.05)
	_check(new.size() == 165 - 13, "half a second, and all of it is made anew (%d)" % new.size())
	_check(not 80 in new and was == [f.kind[80], f.style[80]], "but for where somebody stands")
	_check(f.style[f.at(5, 7)] == F.GRASS and f.depth[f.at(5, 7)] == 0 and f.kind[3] == F.FLOOR, "and what is real")

func _stares() -> void:
	var f := _field()
	_check(f.gaze_style[F.LAB] == 1.0, "before anything is looked at it thinks of the lab")
	_stare(f, f.at(5, 7), 0.15)
	_check(f.gaze_style[F.GRASS] > 0.2 and f.gaze_style[F.GRASS] < 0.6, "a glance is not enough (%.2f)" % f.gaze_style[F.GRASS])
	_stare(f, f.at(5, 7), 1.0)
	_check(f.gaze_style[F.GRASS] > 0.95, "a second of staring at grass, and grass is all it thinks of (%.2f)" % f.gaze_style[F.GRASS])
	f.look(_all(0), _weights([]), _all(0), 0.6)
	_check(f.gaze_style[F.GRASS] > 0.95, "looking at the sky does not take that away")
	var walls := [0, 0]
	for run in 2:
		for t in 40:
			var g := _field()
			g.rng.seed = t
			g.kind[g.at(5, 7)] = F.WALL if run == 1 else F.FLOOR
			_stare(g, g.at(5, 7))
			_open(g)
			for i in 165:
				walls[run] += int(g.kind[i] == F.WALL)
	_check(walls[1] > walls[0] * 6, "who stares at a wall gets walls (%d for %d)" % [walls[1], walls[0]])
	var good := [0, 0]
	for run in 2:
		for t in 40:
			var g := _field()
			g.rng.seed = t
			_stare(g, g.at(5, 7))
			if run == 1:
				g.gaze_noise = 1.0
			_open(g)
			for i in 165:
				good[run] += int(g.kind[i] != F.NOISE and g.real[i] == 0)
	_check(good[1] < good[0] * 0.55, "and who stares at the noise gets noise (%d good cells for %d)" % [good[1], good[0]])

func _copies() -> void:
	var near := [0, 0, 0, 0, 0]
	var there := [0, 0, 0, 0, 0]
	var labs := 0
	for t in 120:
		var f := _field()
		f.rng.seed = t
		f.keep = 0.68
		_stare(f, f.at(5, 7))
		_open(f)
		for i in 165:
			if f.real[i] == 1:
				continue
			var d := maxi(absi(i % 11 - 5), absi(i / 11 - 7))
			if d < 5:
				there[d] += 1
				near[d] += int(f.kind[i] != F.NOISE)
			labs += int(i / 11 == 1 and f.kind[i] != F.NOISE and f.style[i] == F.GRASS)
	for d in [1, 2, 4]:
		var share: float = float(near[d]) / float(there[d])
		_check(absf(share - pow(0.68, d)) < 0.06, "%d steps from the real grass %.0f%% of the cells are good (%.0f%%)" % [d, share * 100.0, pow(0.68, d) * 100.0])
	_check(labs < 120 * 11 * 0.2, "real lab next to it does nothing for grass (%d of %d)" % [labs, 120 * 11])

## Far from everything real: seven steps from the grass, on a cell of it.
func _alone() -> void:
	var good := [0, 0]
	for run in 2:
		for t in 60:
			var f := _field()
			f.rng.seed = t
			f.keep = 0.68
			var i := f.at(5, 14)
			f.kind[i] = F.FLOOR
			f.style[i] = F.GRASS
			f.depth[i] = 7
			f.away[i] = 0.0
			f.make_real(f.at(5, 7), F.FLOOR, F.LAB)
			var under := _all(0)
			under[i] = F.MINE if run == 1 else 1
			var seen := _all(0)
			seen[i] = 1
			for k in 30:
				f.look(seen, _weights([i]), under, 0.05)
			f.look(_all(1), _weights([]), under, 0.05)
			for n in [f.at(4, 14), f.at(6, 14), f.at(5, 13)]:
				good[run] += int(f.kind[n] != F.NOISE)
	_check(good[0] < 20 and good[1] > 60, "seven copies from the grass there is a way on, but for a player only (%d and %d of 180 cells beside)" % [good[1], good[0]])

func _holds() -> void:
	var f := _field()
	for t in 200:
		f.look(_all(0), _weights([]), _all(0), 0.6)
		_stare(f, f.at(5, 7))
		_open(f)
		if f.kind[f.at(5, 10)] == F.FLOOR and f.style[f.at(5, 10)] == F.GRASS:
			break
	var i := f.at(5, 10)
	_check(f.depth[i] == 3, "a cell three steps away is a copy of a copy of a copy")
	_check(f.hold(i, 3) == "held" and f.depth[i] == 0, "held, it is as good as real")
	_check(f.hold(f.at(5, 7), 3) == "" and f.held.size() == 1, "what is real needs no holding")
	var noise := -1
	for j in 165:
		if f.kind[j] == F.NOISE:
			noise = j
	_check(f.hold(noise, 3) == "", "and noise cannot be held")
	var good := [0, 0]
	for run in 2:
		for t in 60:
			f.rng.seed = t
			f.look(_all(0), _weights([]), _all(0), 0.6)
			_stare(f, f.at(5, 7))
			_open(f)
			for c in 11:
				for r in range(11, 15):
					good[run] += int(f.kind[f.at(c, r)] != F.NOISE)
		_check(run == 1 or f.kind[i] == F.FLOOR, "it stays through 60 looks away")
		f.held.clear()
	_check(good[0] > good[1] * 1.7, "and copies beyond it start from good again (%d for %d)" % [good[0], good[1]])
	var some: Array[int] = []
	for j in 165:
		if f.kind[j] != F.NOISE and f.real[j] == 0 and some.size() < 4:
			some.append(j)
	for j in some:
		f.hold(j, 3)
	_check(f.held == some.slice(1), "a fourth one lets the oldest go")
	_check(f.hold(some[2], 3) == "let go" and f.held.size() == 2 and f.depth[some[2]] == 1, "and a held one asked for again is let go")
