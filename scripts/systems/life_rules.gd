class_name LifeRules
# @lat: [[meta-systems#Game of Life]]
extends RefCounted
## Conway's Game of Life on a square board of n x n cells (1970), with two additions: only
## squares that are floor can live, and squares in `also` count as living neighbours without
## being cells (GameOfLife puts the players there). Outside the board nothing lives.
##   a living cell with two or three living neighbours lives on, any other dies
##   a dead one with exactly three is born
## A board is a PackedByteArray, 1 for a living cell. tests/game_of_life_probe.

## Small beginnings that grow for a long time, and one that walks.
const SEEDS := {
	"r_pentomino": [Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 2)],
	"acorn": [Vector2i(1, 0), Vector2i(3, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(4, 2), Vector2i(5, 2), Vector2i(6, 2)],
	"pi": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(2, 1), Vector2i(0, 2), Vector2i(2, 2)],
	"b_heptomino": [Vector2i(0, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2)],
	"thunderbird": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 2), Vector2i(1, 3), Vector2i(1, 4)],
	"glider": [Vector2i(1, 0), Vector2i(2, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2)],
}

static func step(b: PackedByteArray, n: int, ground: PackedByteArray, also: Array[int] = []) -> PackedByteArray:
	var near := PackedByteArray()
	near.resize(n * n)
	for i in b.size():
		if b[i]:
			_count(near, n, i)
	for i in also:
		if i >= 0 and i < b.size() and not b[i]:
			_count(near, n, i)
	var out := PackedByteArray()
	out.resize(n * n)
	for i in b.size():
		if ground[i] and (near[i] == 3 or (near[i] == 2 and b[i])):
			out[i] = 1
	return out

static func _count(near: PackedByteArray, n: int, i: int) -> void:
	var x := i % n
	@warning_ignore("integer_division")
	var y := i / n
	for v in range(maxi(y - 1, 0), mini(y + 2, n)):
		for u in range(maxi(x - 1, 0), mini(x + 2, n)):
			if u != x or v != y:
				near[v * n + u] += 1

## A seed turned and mirrored one of eight ways, about its middle.
static func turned(seed_name: String, way: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var mid := Vector2.ZERO
	for c: Vector2i in SEEDS[seed_name]:
		if way & 1:
			c.x = -c.x
		if way & 2:
			c.y = -c.y
		if way & 4:
			c = Vector2i(c.y, c.x)
		out.append(c)
		mid += Vector2(c)
	var m := Vector2i((mid / out.size()).round())
	for i in out.size():
		out[i] -= m
	return out
