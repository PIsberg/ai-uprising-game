extends Node3D
## The rules and the machine of DeepBlue (ChessRules), on paper: what each piece attacks,
## that lines stop at the first man, where a black man may go, that it takes a person who
## stands in reach and with the least piece that can, that it answers a check, does not
## hang its queen, and that a smothered king is mate until somebody can take the knight.
##   godot --headless --path . --audio-driver Dummy res://tests/chess_rules_probe.tscn

const K := ChessRules.Kind

var _fails: Array[String] = []

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

## "e4" -> (4, 3)
static func sq(s: String) -> Vector2i:
	return Vector2i("abcdefgh".find(s[0]), int(s[1]) - 1)

static func board(s: String) -> Dictionary:
	var out := {}
	for w in s.split(" ", false):
		out[sq(w.substr(1))] = "PNBRQK".find(w[0])
	return out

func _hits(kind: int, at: String, men: Dictionary, white := true) -> String:
	var names := ChessRules.attacks(kind, sq(at), men, white).map(ChessRules.name_of)
	names.sort()
	return " ".join(names)

func _best(men: String, people: String) -> String:
	var r := ChessRules.ranked(board(men), board(people))
	return "" if r.is_empty() else ChessRules.name_of(r[0][1]) + ChessRules.name_of(r[0][2])

func _ready() -> void:
	print("-- what attacks what")
	_check(_hits(K.PAWN, "e4", {}) == "d5 f5", "a white pawn on e4: " + _hits(K.PAWN, "e4", {}))
	_check(_hits(K.PAWN, "e4", {}, false) == "d3 f3", "a black one: " + _hits(K.PAWN, "e4", {}, false))
	_check(_hits(K.PAWN, "a2", {}) == "b3", "on the edge it has one side")
	_check(_hits(K.KNIGHT, "a1", {}) == "b3 c2", "a knight in the corner")
	_check(ChessRules.attacks(K.KNIGHT, sq("d4"), {}, true).size() == 8, "and in the middle: 8")
	_check(ChessRules.attacks(K.KING, sq("d4"), {}, true).size() == 8, "a king: 8")
	_check(ChessRules.attacks(K.BISHOP, sq("d4"), {}, true).size() == 13, "a bishop on d4: 13")
	_check(ChessRules.attacks(K.ROOK, sq("d4"), {}, true).size() == 14, "a rook anywhere: 14")
	_check(ChessRules.attacks(K.QUEEN, sq("d4"), {}, true).size() == 27, "a queen on d4: 27")
	var men := board("Pd6 Rf4")
	var r := _hits(K.ROOK, "d4", men).split(" ")
	_check(r.has("d6") and not r.has("d7") and r.has("f4") and not r.has("g4") and r.has("a4"), "a line ends on the first man, him included")

	print("-- where a black man may go")
	_check(ChessRules.moves(sq("e5"), board("Pe5"), {}) == [sq("e4")], "a pawn: one ahead")
	_check(ChessRules.moves(sq("e5"), board("Pe5"), {sq("e4"): K.PAWN}).is_empty(), "not through a person")
	_check(ChessRules.moves(sq("e5"), board("Pe5"), {sq("d4"): K.PAWN}).has(sq("d4")), "it takes to the side")
	_check(not ChessRules.moves(sq("a8"), board("Ra8 Pa7"), {}).has(sq("a7")), "nobody takes his own")
	_check(ChessRules.moves(sq("a8"), board("Ra8 Pa7"), {}).size() == 7, "the rook has the 8th rank: 7")

	print("-- what the machine plays")
	_check(_best("Kg8 Ra8 Pd5", "Pe4") == "d5e4", "it takes whoever stands there: " + _best("Kg8 Ra8 Pd5", "Pe4"))
	_check(_best("Kg8 Qd8 Pc6", "Pd5") == "c6d5", "with the pawn, not with the queen: " + _best("Kg8 Qd8 Pc6", "Pd5"))
	var step := _best("Kg8 Pa7", "Rg1")
	_check(step.begins_with("g8") and step != "g8g7", "in check it steps aside: " + step)
	var block := _best("Kh8 Pg7 Ph7 Rd2", "Ra8")
	_check(block == "d2d8", "or puts a rook in between: " + block)
	var worth_it := ChessRules.ranked(board("Kh8 Qd6"), board("Re1"))
	var queen: Vector2i = worth_it[0][2]
	_check(worth_it[0][1] == sq("h8") or not ChessRules.attacks(K.ROOK, sq("e1"), {}, true).has(queen), "it does not leave its queen where you attack it")

	print("-- mate")
	var smother := board("Kh8 Rg8 Pg7 Ph7")
	_check(ChessRules.mated(smother, {sq("f7"): K.KNIGHT}), "a knight on f7 and the king among his own: mate")
	_check(not ChessRules.mated(smother, {sq("f7"): K.ROOK}), "a rook there is none")
	_check(not ChessRules.mated(board("Kh8 Rg8 Pg7 Ph7 Bc4"), {sq("f7"): K.KNIGHT}), "nor while a bishop can take the knight")
	_check(not ChessRules.mated(board("Kh8 Pg7 Ph7"), {sq("f7"): K.KNIGHT}), "nor with a square to go to")
	_check(ChessRules.mated(board("Kg8 Pf7 Pg7 Ph7"), {sq("a8"): K.ROOK}), "the back rank: mate")
	_check(ChessRules.mated(board("Kh8"), {sq("g6"): K.QUEEN, sq("h1"): K.ROOK}), "and two of you together")

	print("-- what a think costs")
	var full := {}
	for s: Array in DeepBlue.SETUP:
		full[Vector2i(s[1], s[2])] = s[0]
	var t0 := Time.get_ticks_usec()
	for i in 20:
		ChessRules.mated(full, {sq("e4"): K.QUEEN})
		ChessRules.ranked(full, {sq("e4"): K.QUEEN})
	var ms := (Time.get_ticks_usec() - t0) / 20000.0
	print("  %d moves, %.2f ms" % [ChessRules.ranked(full, {sq("e4"): K.QUEEN}).size(), ms])
	_check(ms < 40.0, "less than two frames, once a move") # 40: a loaded CI machine
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)
