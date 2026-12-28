extends Node
## Probe: the rules of the PRISONER'S DILEMMA event (DilemmaRules), against what is known of them:
## the four payoffs make it a dilemma; each of the seven ways to play answers a given history as
## it should; and round robin over them comes out as it did for Axelrod: TIT FOR TAT beats nobody
## it meets and still ends above ALWAYS DEFECT.
##   godot --headless --path . --audio-driver Dummy res://tests/dilemma_rules_probe.tscn

const Q := DilemmaRules.QUIET
const T := DilemmaRules.TALK

var _ok := true

func _check(cond: bool, what: String, detail: String = "") -> void:
	print("  %s %s  %s" % ["ok  " if cond else "FAIL", what, detail])
	if not cond:
		_ok = false

func _ready() -> void:
	var r := DilemmaRules.pay(Q, Q)
	var s := DilemmaRules.pay(Q, T)
	var t := DilemmaRules.pay(T, Q)
	var p := DilemmaRules.pay(T, T)
	_check(t > r and r > p and p > s, "talking pays more whatever the other does", "%d > %d > %d > %d" % [t, r, p, s])
	_check(2 * r > t + s, "and taking turns at it pays less than keeping quiet")
	# [way, what it answers to yours = QQ, QT, TQ, TT, ""], its own moves made by itself
	var want := {
		"tit_for_tat": [Q, T, Q, T, Q],
		"two_tats": [Q, Q, Q, T, Q],
		"grudger": [Q, T, T, T, Q],
		"pavlov": [Q, T, T, Q, Q],
		"suspicious": [Q, T, Q, T, T],
		"dove": [Q, Q, Q, Q, Q],
		"hawk": [T, T, T, T, T],
	}
	_check(want.size() == DilemmaRules.KINDS.size() and DilemmaRules.KINDS.keys().all(func(k: String) -> bool: return want.has(k)), "seven ways to play")
	for kind: String in want:
		var got: Array[int] = []
		for h: Array in [[Q, Q], [Q, T], [T, Q], [T, T], []]:
			var yours: Array[int] = []
			var mine: Array[int] = []
			for m: int in h:
				mine.append(DilemmaRules.move(kind, mine, yours))
				yours.append(m)
			got.append(DilemmaRules.move(kind, mine, yours))
		_check(got == Array(want[kind], TYPE_INT, "", null), DilemmaRules.KINDS[kind], str(got))
	var sum := {}
	var beaten := 0
	for a: String in DilemmaRules.KINDS:
		for b: String in DilemmaRules.KINDS:
			var o := DilemmaRules.play(a, b, 200)
			sum[a] = int(sum.get(a, 0)) + o[0]
			if a == "tit_for_tat" and o[0] > o[1]:
				beaten += 1
	print("  ", sum)
	_check(beaten == 0, "TIT FOR TAT never gets more than the one it plays against")
	_check(sum["tit_for_tat"] > sum["hawk"], "and more than ALWAYS DEFECT over all of them", "%d and %d" % [sum["tit_for_tat"], sum["hawk"]])
	_check(DilemmaRules.play("hawk", "dove", 10) == Array([50, 0], TYPE_INT, "", null), "who never answers is taken for everything")
	print("RESULT ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)
