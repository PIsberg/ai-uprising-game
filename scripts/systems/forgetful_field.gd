class_name ForgetfulField
# @lat: [[level-system#The Construct]]
extends RefCounted
## The rule of the Construct, without a thing drawn: a floor of cells that a model makes up, and
## that it has forgotten as soon as nobody looks.
##
## What comes back into view is made anew. What it is comes from what was stared at last
## (gaze_kind, gaze_style): who stares at grass and looks up sees more grass, who stares at a
## wall sees walls. How well it is made comes from the nearest piece of its own style: each step
## from there is a copy of a copy (depth), and what is too bad is NOISE. Only what is real, or
## held, is no copy.
##
## ForgetfulWorld looks, draws and burns. tests/forgetful_field_probe measures the odds.

enum { NOISE, FLOOR, BLOCK, WALL, AID }
enum { LAB, GRASS, SAND, SNOW }

const STYLES := 4
const KINDS := 5
const FORGET := 0.4       ## s out of sight till a cell is forgotten
const STARE := 0.3        ## s it takes for what is in view to be what it thinks of
const PRIOR := [0.0, 0.55, 0.15, 0.1, 0.2] ## what it comes up with by itself: kinds ...
const OWN_WILL := 0.18    ## ... and how much of that is in all it makes
const STRAY := 0.012      ## the chance, for each step from the original, that a copy has another style
const DEEPEST := 12
const MINE := 2           ## in `under`: a player stands there. It is never worse than a first copy to them, or who walks far from all that is real stands in noise for good
const MUCH := [1.0, 1.0, 1.5, 2.5, 1.0] ## how much of a picture a kind fills

var cols := 11
var rows := 15
var kind := PackedInt32Array()
var style := PackedInt32Array()
var depth := PackedInt32Array()   ## copies away from something real
var away := PackedFloat32Array()  ## s out of sight
var real := PackedByteArray()     ## 1: no model made this
var held: Array[int] = []         ## cells a player holds, the oldest first
var gaze_kind := PackedFloat32Array()  ## shares of what has been looked at, without the noise
var gaze_style := PackedFloat32Array()
var gaze_noise := 0.0
var keep := 0.72          ## of a copy is as good as what it was copied from
var rng := RandomNumberGenerator.new()

func _init(wide := 11, deep := 15) -> void:
	cols = wide
	rows = deep
	var n := cols * rows
	kind.resize(n)
	style.resize(n)
	depth.resize(n)
	away.resize(n)
	real.resize(n)
	kind.fill(NOISE)
	depth.fill(DEEPEST)
	away.fill(99.0)
	gaze_kind.resize(KINDS)
	gaze_kind[FLOOR] = 1.0
	gaze_style.resize(STYLES)
	gaze_style[LAB] = 1.0

func at(c: int, r: int) -> int:
	return r * cols + c

func inside(c: int, r: int) -> bool:
	return c >= 0 and c < cols and r >= 0 and r < rows

## Something that is there whether anybody looks or not.
func make_real(i: int, k: int, s: int) -> void:
	kind[i] = k
	style[i] = s
	depth[i] = 0
	real[i] = 1

## It stays as it is while nobody looks.
func fixed(i: int) -> bool:
	return real[i] == 1 or i in held

## Holds a cell, or lets it go again. The oldest goes when `most` are held already.
## Returns what became of it: "held", "let go", or "" where there is nothing to hold.
func hold(i: int, most: int) -> String:
	if i in held:
		let_go(i)
		return "let go"
	if real[i] == 1 or kind[i] == NOISE:
		return ""
	while held.size() >= most:
		let_go(held[0])
	held.append(i)
	depth[i] = 0
	return "held"

func let_go(i: int) -> void:
	held.erase(i)
	depth[i] = 1

## One look. `seen`: 1 for each cell in anybody's view, `weight`: how much it is stared at,
## `under`: 1 where somebody stands (it is as good as seen, and nothing grows there), MINE for a player.
## Returns the cells it has made anew.
func look(seen: PackedByteArray, weight: PackedFloat32Array, under: PackedByteArray, delta: float) -> PackedInt32Array:
	var made := PackedInt32Array()
	for i in kind.size():
		if seen[i] == 1 and away[i] > FORGET and under[i] == 0 and not fixed(i):
			made.append(i)
	_think(seen, weight, made, delta)
	if not made.is_empty():
		_copy(made, under)
	for i in away.size():
		away[i] = 0.0 if seen[i] == 1 or under[i] > 0 else away[i] + delta
	return made

## What is in view, bit by bit, becomes what it thinks of.
func _think(seen: PackedByteArray, weight: PackedFloat32Array, made: PackedInt32Array, delta: float) -> void:
	var kinds := PackedFloat32Array()
	kinds.resize(KINDS)
	var styles := PackedFloat32Array()
	styles.resize(STYLES)
	var all := 0.0
	var new := {}
	for i in made:
		new[i] = true
	for i in kind.size():
		if seen[i] == 0 or new.has(i):
			continue
		var w := weight[i] * float(MUCH[kind[i]])
		all += w
		kinds[kind[i]] += w
		if kind[i] != NOISE:
			styles[style[i]] += w
	if all <= 0.0: # the sky
		return
	var k := 1.0 - exp(-delta / STARE)
	var solid := all - kinds[NOISE]
	gaze_noise = lerpf(gaze_noise, kinds[NOISE] / all, k)
	if solid <= all * 0.02: # nothing but noise in sight: it keeps to what it knew
		return
	kinds[NOISE] = 0.0
	for j in KINDS:
		gaze_kind[j] = lerpf(gaze_kind[j], kinds[j] / solid, k)
	for j in STYLES:
		gaze_style[j] = lerpf(gaze_style[j], styles[j] / solid, k)

## First what each cell is to be, then how far it is from something of that style.
func _copy(made: PackedInt32Array, under: PackedByteArray) -> void:
	var new := PackedByteArray()
	new.resize(kind.size())
	var wanted := {} # style -> the cells that are to have it
	for i in made:
		new[i] = 1
		style[i] = _draw(gaze_style, [], 0.0)
		if not wanted.has(style[i]):
			wanted[style[i]] = PackedInt32Array()
		wanted[style[i]].append(i)
	for s: int in wanted:
		var far := _steps(s, new, under)
		for i: int in wanted[s]:
			depth[i] = far[i]
			_make(i, under[i] > 0)

## For each cell, how many copies it is from the nearest original of a style.
func _steps(s: int, new: PackedByteArray, under: PackedByteArray) -> PackedInt32Array:
	var far := PackedInt32Array()
	far.resize(kind.size())
	far.fill(DEEPEST)
	var rings: Array[PackedInt32Array] = []
	for d in DEEPEST + 1:
		rings.append(PackedInt32Array())
	for i in kind.size():
		if new[i] == 0 and style[i] == s and kind[i] != NOISE and depth[i] < DEEPEST \
				and (away[i] <= FORGET or under[i] > 0 or fixed(i)):
			far[i] = depth[i] if under[i] != MINE else mini(depth[i], 1)
			rings[far[i]].append(i)
	for d in DEEPEST:
		for i in rings[d]:
			if far[i] < d:
				continue
			var c := i % cols
			var r := i / cols
			for y in range(maxi(r - 1, 0), mini(r + 2, rows)):
				for x in range(maxi(c - 1, 0), mini(c + 2, cols)):
					var n := y * cols + x
					if far[n] > d + 1:
						far[n] = d + 1
						rings[d + 1].append(n)
	return far

func good(d: int) -> float:
	return pow(keep, d) * (1.0 - 0.6 * gaze_noise)

func _make(i: int, flat: bool) -> void:
	if rng.randf() > good(depth[i]):
		kind[i] = NOISE
		return
	kind[i] = _draw(gaze_kind, PRIOR, OWN_WILL)
	if flat and kind[i] in [BLOCK, WALL]:
		kind[i] = FLOOR
	if rng.randf() < STRAY * depth[i]:
		style[i] = rng.randi() % STYLES

func _draw(shares: PackedFloat32Array, own: Array, much: float) -> int:
	var all := 0.0
	var p: Array[float] = []
	for j in shares.size():
		p.append(shares[j] * (1.0 - much) + (float(own[j]) * much if not own.is_empty() else 0.0))
		all += p[j]
	var x := rng.randf() * all
	for j in p.size():
		x -= p[j]
		if x <= 0.0 and p[j] > 0.0:
			return j
	return 1 if own.size() > 0 else 0
