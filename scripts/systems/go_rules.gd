class_name GoRules
# @lat: [[levels-act-5#The Hall of Solved Games#AlphaGo, 2016]]
extends RefCounted
## Go on 9 x 9 crossings, without a scene. A position is a PackedInt32Array of 81: 0 empty,
## 1 black (the machine), 2 white (the player). A stone, or a group of stones of one colour
## that touch along the lines, lives as long as one crossing beside it is empty (a liberty);
## without one it is taken off. No stone may be put where it would have none itself, and a
## single stone just taken is not taken straight back (ko). `ranked` is what AlphaGo and
## tests/go_bot play by: it looks at one move and what it does to every group beside it.
## tests/go_rules_probe.

const N := 9
const EMPTY := 0
const BLACK := 1
const WHITE := 2
const WIN := 100.0        ## what the last capture of a game is worth

static var _near: Array[PackedInt32Array] = []

static func start() -> PackedInt32Array:
	var b := PackedInt32Array()
	b.resize(N * N)
	return b

static func at(col: int, row: int) -> int:
	return row * N + col

## The crossings beside `i`.
static func near(i: int) -> PackedInt32Array:
	if _near.is_empty():
		for k in N * N:
			var out := PackedInt32Array()
			if k % N > 0:
				out.append(k - 1)
			if k % N < N - 1:
				out.append(k + 1)
			if k >= N:
				out.append(k - N)
			if k < N * (N - 1):
				out.append(k + N)
			_near.append(out)
	return _near[i]

## [its stones, its liberties] of the group that `i` belongs to.
static func group(b: PackedInt32Array, i: int) -> Array[PackedInt32Array]:
	var c := b[i]
	var seen := {i: true}
	var stones := PackedInt32Array([i])
	var free := PackedInt32Array()
	var k := 0
	while k < stones.size():
		for n in near(stones[k]):
			if seen.has(n):
				continue
			seen[n] = true
			if b[n] == c:
				stones.append(n)
			elif b[n] == EMPTY:
				free.append(n)
		k += 1
	return [stones, free]

## What putting `c` on `i` makes of the position: {ok, b, taken, ko}. `ko` is the crossing
## nobody may play on next, or -1.
static func play(b: PackedInt32Array, i: int, c: int, ko: int = -1) -> Dictionary:
	if i < 0 or i >= N * N or b[i] != EMPTY or i == ko:
		return {"ok": false, "b": b, "taken": PackedInt32Array(), "ko": ko}
	var after := b.duplicate()
	after[i] = c
	var taken := PackedInt32Array()
	for n in near(i):
		if after[n] == 3 - c:
			var g := group(after, n)
			if g[1].is_empty():
				for s in g[0]:
					after[s] = EMPTY
					taken.append(s)
	var own := group(after, i)
	if own[1].is_empty():
		return {"ok": false, "b": b, "taken": PackedInt32Array(), "ko": ko}
	var next := -1
	if taken.size() == 1 and own[0].size() == 1 and own[1].size() == 1:
		next = taken[0]
	return {"ok": true, "b": after, "taken": taken, "ko": next}

## What `c` gets from playing on `i`, or -INF if it may not. `need`: how many more it has to take.
static func worth(b: PackedInt32Array, i: int, c: int, ko: int, need: int) -> float:
	if b[i] != EMPTY or i == ko:
		return -INF
	var saved := 0
	var beside := 0
	for n in near(i):
		if b[n] == c:
			beside += 1
			var g := group(b, n)
			if g[1].size() == 1:
				saved += g[0].size()
	if beside == near(i).size():
		return -6.0 # an eye of its own
	var p := play(b, i, c, ko)
	if not p["ok"]:
		return -INF
	var after: PackedInt32Array = p["b"]
	var took: int = (p["taken"] as PackedInt32Array).size()
	var v := took * 10.0 + (WIN if took >= need else 0.0)
	var own := group(after, i)
	if own[1].size() == 1:
		v -= 2.0 + own[0].size() * 6.0
	else:
		v += saved * 7.0
		if own[1].size() == 2:
			v -= 0.8
	var met := {}
	for n in near(i):
		if after[n] != 3 - c or met.has(n):
			continue
		var g := group(after, n)
		for s in g[0]:
			met[s] = true
		if g[1].size() == 1:
			v += 3.0 + g[0].size() * 1.5
		elif g[1].size() == 2:
			v += 1.4 + g[0].size() * 0.3
		else:
			v += 0.5
	var col := i % N
	var row := i / N
	var edge := mini(mini(col, N - 1 - col), mini(row, N - 1 - row))
	v += [-1.6, -0.3, 0.3, 0.4, 0.3][edge]
	for d: Vector2i in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var o := Vector2i(col, row) + d
		if o.x >= 0 and o.x < N and o.y >= 0 and o.y < N and after[at(o.x, o.y)] != EMPTY:
			v += 0.35
	return v

## Every move `c` has as [worth, crossing], the best first.
static func ranked(b: PackedInt32Array, c: int, ko: int, need: int) -> Array:
	var out := []
	for i in N * N:
		var v := worth(b, i, c, ko, need)
		if v > -INF:
			out.append([v, i])
	out.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	return out

## White on `i` between two black stones that face each other, with room on both other sides:
## the wedge of move 78.
static func wedges(b: PackedInt32Array, i: int, c: int) -> bool:
	var col := i % N
	var row := i / N
	if col > 0 and col < N - 1 and b[i - 1] == 3 - c and b[i + 1] == 3 - c:
		return (row == 0 or b[i - N] != 3 - c) and (row == N - 1 or b[i + N] != 3 - c)
	if row > 0 and row < N - 1 and b[i - N] == 3 - c and b[i + N] == 3 - c:
		return (col == 0 or b[i - 1] != 3 - c) and (col == N - 1 or b[i + 1] != 3 - c)
	return false

## The crossings where one more stone takes a group of `c`.
static func last_liberties(b: PackedInt32Array, c: int) -> Dictionary:
	var out := {} # crossing -> stones that go
	var met := {}
	for i in N * N:
		if b[i] != c or met.has(i):
			continue
		var g := group(b, i)
		for s in g[0]:
			met[s] = true
		if g[1].size() == 1:
			out[g[1][0]] = int(out.get(g[1][0], 0)) + g[0].size()
	return out

## As the players of the game write it: A to J without I, from the near side.
static func name_of(i: int) -> String:
	return "%s%d" % ["ABCDEFGHJ"[i % N], i / N + 1]
