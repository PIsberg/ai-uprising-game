class_name DilemmaRules
# @lat: [[meta-systems#Prisoner's Dilemma]]
extends RefCounted
## The iterated prisoner's dilemma and seven ways to play it, most of them from Robert Axelrod's
## tournaments of 1980. A way to play sees nothing but the moves made so far, its own and the
## other's. tests/dilemma_rules_probe.

enum { QUIET, TALK }

## What a round is worth to whoever made the first move against the second. TALK is worth more
## whatever the other does (5 over 3, 1 over 0), and two who both do it get 1 instead of 3.
const PAYS: Array[Array] = [[3, 0], [5, 1]]

const KINDS := {
	"tit_for_tat": "TIT FOR TAT",
	"two_tats": "TIT FOR TWO TATS",
	"grudger": "GRUDGER",
	"pavlov": "PAVLOV",
	"suspicious": "SUSPICIOUS TIT FOR TAT",
	"dove": "ALWAYS COOPERATE",
	"hawk": "ALWAYS DEFECT",
}

static func pay(mine: int, yours: int) -> int:
	return PAYS[mine][yours]

## The next move of a player of `kind`, after its own moves `mine` and the other's `yours`.
static func move(kind: String, mine: Array[int], yours: Array[int]) -> int:
	match kind:
		"hawk":
			return TALK
		"dove":
			return QUIET
		"suspicious":
			return TALK if yours.is_empty() else yours[-1]
		"grudger":
			return TALK if yours.has(TALK) else QUIET
		"two_tats":
			return TALK if yours.size() > 1 and yours[-1] == TALK and yours[-2] == TALK else QUIET
		"pavlov": # stays with what did well, changes what did not
			return QUIET if yours.is_empty() or mine[-1] == yours[-1] else TALK
	return QUIET if yours.is_empty() else yours[-1]

## `n` rounds of `a` against `b`: what each got.
static func play(a: String, b: String, n: int) -> Array[int]:
	var am: Array[int] = []
	var bm: Array[int] = []
	var got: Array[int] = [0, 0]
	for i in n:
		var x := move(a, am, bm)
		var y := move(b, bm, am)
		am.append(x)
		bm.append(y)
		got[0] += pay(x, y)
		got[1] += pay(y, x)
	return got
