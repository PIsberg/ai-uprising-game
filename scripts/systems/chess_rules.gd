# @lat: [[levels-act-5#The Hall of Solved Games]]
class_name ChessRules
extends RefCounted
## The rules DeepBlue plays by, and the machine that plays them: which squares a piece
## attacks, where a black one may go, and which of its moves is best against people who
## stand on the board and do not wait for their turn. No nodes: tests/chess_rules_probe.
##
## A square is (file, rank), (0, 0) is a1. White is the player, who walks north (up the
## ranks); `men` is where the black pieces stand: square -> Kind.

enum Kind { PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING }

const NAMES: Array[String] = ["PAWN", "KNIGHT", "BISHOP", "ROOK", "QUEEN", "KING"]
const LETTER: Array[String] = ["", "N", "B", "R", "Q", "K"]
const VALUE: Array[int] = [1, 3, 3, 5, 9, 100]
const STRAIGHT: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const SLANTED: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
const LEAPS: Array[Vector2i] = [Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, -1), Vector2i(1, -2),
	Vector2i(-1, -2), Vector2i(-2, -1), Vector2i(-2, 1), Vector2i(-1, 2)]

const CAPTURES := 1000.0   ## of a person
const LEFT_IN_CHECK := -800.0
const HANGS := 9.0         ## a pawn's worth of a piece left where somebody attacks it
const AIMS := 26.0         ## at the square somebody stands on, for the next move
const CROWDS := 5.0        ## at a square beside it
const MARCHES := 2.2       ## a rank further for a pawn

static func on_board(s: Vector2i) -> bool:
	return s.x >= 0 and s.x < 8 and s.y >= 0 and s.y < 8

## "e4"
static func name_of(s: Vector2i) -> String:
	return "abcdefgh"[s.x] + str(s.y + 1)

## The squares a piece on `at` attacks. A line ends on the first man it meets, that one included.
static func attacks(kind: int, at: Vector2i, men: Dictionary, white: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	match kind:
		Kind.PAWN:
			for f: int in [-1, 1]:
				var s := at + Vector2i(f, 1 if white else -1)
				if on_board(s):
					out.append(s)
		Kind.KNIGHT:
			for l in LEAPS:
				if on_board(at + l):
					out.append(at + l)
		Kind.KING:
			for l in STRAIGHT + SLANTED:
				if on_board(at + l):
					out.append(at + l)
		_:
			if kind != Kind.BISHOP:
				_lines(at, STRAIGHT, men, out)
			if kind != Kind.ROOK:
				_lines(at, SLANTED, men, out)
	return out

static func _lines(at: Vector2i, ways: Array[Vector2i], men: Dictionary, out: Array[Vector2i]) -> void:
	for w in ways:
		var s := at + w
		while on_board(s):
			out.append(s)
			if men.has(s):
				break
			s += w

## Where the black man on `at` may go. A pawn goes straight on and takes to the side.
static func moves(at: Vector2i, men: Dictionary, people: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if int(men[at]) == Kind.PAWN:
		var on := at + Vector2i(0, -1)
		if on_board(on) and not men.has(on) and not people.has(on):
			out.append(on)
		for s in attacks(Kind.PAWN, at, men, false):
			if people.has(s):
				out.append(s)
		return out
	for s in attacks(int(men[at]), at, men, false):
		if not men.has(s):
			out.append(s)
	return out

static func king_at(men: Dictionary) -> Vector2i:
	for s: Vector2i in men:
		if int(men[s]) == Kind.KING:
			return s
	return Vector2i(-1, -1)

## Whether somebody of `people` (square -> their Kind) attacks `square`.
static func attacked(square: Vector2i, men: Dictionary, people: Dictionary) -> bool:
	for p: Vector2i in people:
		if attacks(int(people[p]), p, men, true).has(square):
			return true
	return false

## Every move of black's with what it is worth: [[value, from, to], ...], best first.
static func ranked(men: Dictionary, people: Dictionary, rng: RandomNumberGenerator = null) -> Array:
	var out := []
	for from: Vector2i in men:
		for to in moves(from, men, people):
			var v := worth(men, people, from, to)
			if rng:
				v += rng.randf() * 4.0
			out.append([v, from, to])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	return out

static func worth(men: Dictionary, people: Dictionary, from: Vector2i, to: Vector2i) -> float:
	var kind := int(men[from])
	var after := men.duplicate()
	after.erase(from)
	after[to] = kind
	var left := people
	var v := 0.0
	if people.has(to):
		left = people.duplicate()
		left.erase(to)
		v += CAPTURES - VALUE[kind] # with the least it can do it with
	var king := king_at(after)
	for p: Vector2i in left:
		var reach := attacks(int(left[p]), p, after, true)
		if reach.has(king):
			v += LEFT_IN_CHECK
		for s in reach:
			if after.has(s) and s != king:
				v -= HANGS * VALUE[int(after[s])]
	for s in attacks(kind, to, after, false):
		for p: Vector2i in left:
			if s == p:
				v += AIMS
			elif maxi(absi(s.x - p.x), absi(s.y - p.y)) == 1:
				v += CROWDS
	if kind == Kind.PAWN:
		v += MARCHES * (7 - to.y) + (40.0 if to.y == 0 else 0.0)
	elif kind == Kind.KING:
		v -= 14.0 # it stays at home unless it has to
	return v

## The king is attacked, and nothing black can do ends that: not a step, not a man in
## between, not taking whoever does it.
static func mated(men: Dictionary, people: Dictionary) -> bool:
	var king := king_at(men)
	if king.x < 0 or not attacked(king, men, people):
		return false
	for from: Vector2i in men:
		for to in moves(from, men, people):
			var after := men.duplicate()
			after.erase(from)
			after[to] = men[from]
			var left := people
			if people.has(to):
				left = people.duplicate()
				left.erase(to)
			if not attacked(king_at(after), after, left):
				return false
	return true
