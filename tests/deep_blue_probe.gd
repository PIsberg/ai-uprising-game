extends Node3D
## DeepBlue on a bare floor with a real player: it waits until somebody steps on the board,
## a piece can be hurt from the squares your form attacks and from nowhere else (bullets
## and grenades), whoever takes an officer moves like him, a pawn that crosses the board is
## a queen on either side, the move it shows is the move it makes and only hits who is still
## there, taking the piece that winds up costs it the move, its own squares are no shelter,
## and the king ends it, shot or mated.
##   godot --headless --path . --audio-driver Dummy res://tests/deep_blue_probe.tscn

const K := ChessRules.Kind

var _fails: Array[String] = []
var _b: DeepBlue
var _p: CharacterBody3D
var _hp: Damageable
var _news: Array[String] = []

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, " ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

func _ready() -> void:
	_run.call_deferred()

func _until(what: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _secs(s: float) -> void:
	await _until(func() -> bool: return false, s)

func _put(f: int, r: int) -> void:
	_p.global_position = _b.to_global(DeepBlue.place(Vector2i(f, r))) + Vector3.UP * 0.05
	_p.velocity = Vector3.ZERO
	_p.set("_launch_t", 0.0)

func _aim(at: Vector3) -> void:
	var d := at - (_p.get("camera") as Node3D).global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

## A new game with these men, and the player on (f, r); it does not move by itself for `wait` s.
func _game(men: Array, f: int, r: int, wait: float = 999.0) -> void:
	if _b:
		_b.free()
	_hp.current_health = _hp.max_health
	_b = DeepBlue.new()
	add_child(_b)
	_b.rng.seed = 4
	for s: Vector2i in _b.who.keys():
		(_b.who[s] as Node).free()
	_b.men.clear()
	_b.who.clear()
	for m: Array in men:
		_b._put(m[0], Vector2i(m[1], m[2]))
	_put(f, r)
	await _until(func() -> bool: return _b.on, 1.0)
	_b.left = wait
	await get_tree().physics_frame

func _shoot(at: Vector3, s: float) -> void:
	var t := 0.0
	while t < s:
		_aim(at)
		if fmod(t, 0.3) < 0.2:
			Input.action_press("fire")
		else:
			Input.action_release("fire")
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	Input.action_release("fire")

func _lost(m: ChessPiece) -> float:
	return m.hp.max_health - m.hp.current_health

func _run() -> void:
	GameState.difficulty = 2 # where it never plays its second best
	GameState.set_state(GameState.State.PLAYING)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position.y = -0.5
	add_child(floor_body)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	_p.position = Vector3(0, 0.1, 30)
	add_child(_p)
	await _secs(0.3)
	_hp = _p.get("hp")
	GameState.skirmish_event.connect(func(t: String, _d: String) -> void: _news.append(t))
	var seen := {"mate": 0, "promoted": 0}
	GameState.checkmate.connect(func() -> void: seen["mate"] += 1)
	GameState.promoted.connect(func() -> void: seen["promoted"] += 1)

	print("-- the board")
	_b = DeepBlue.new()
	add_child(_b)
	await _secs(1.0)
	_check(not _b.on and _b.men.size() == 13, "it waits while nobody is on the board")
	_check(not _b.is_in_group("holds_events"), "and holds up nothing")
	for m: ChessPiece in _b.who.values():
		if _b.square_of(m.global_position) != m.square:
			_check(false, "a piece stands on its square", str(m.square))
	m_hit(_b.who[Vector2i(3, 4)], 50.0)
	_check(_lost(_b.who[Vector2i(3, 4)]) == 0.0, "nor can it be hurt before the game")
	_put(4, 1)
	await _secs(0.2)
	_check(_b.on and _b.is_in_group("holds_events"), "a step on the board starts it")
	_check(_b.form_of(_p) == K.PAWN and _b.reach[_p].size() == 2, "as a pawn")

	print("-- what you can hurt")
	await _game([[K.KING, 7, 7], [K.PAWN, 3, 2], [K.PAWN, 4, 2], [K.ROOK, 0, 7]], 4, 1)
	var side: ChessPiece = _b.who[Vector2i(3, 2)]
	var ahead: ChessPiece = _b.who[Vector2i(4, 2)]
	_check(side.threatened and not ahead.threatened, "a pawn takes to the side, and that one is lit")
	await _shoot(ahead.global_position + Vector3.UP * 1.5, 0.9)
	_check(_lost(ahead) == 0.0, "rounds on the one ahead do nothing")
	await _shoot(side.global_position + Vector3.UP * 1.5, 0.9)
	_check(_lost(side) > 0.0, "rounds on the one to the side do", "%.0f" % _lost(side))
	var was := _lost(side)
	_put(6, 1)
	await _secs(0.1)
	await _shoot(side.global_position + Vector3.UP * 1.5, 0.6)
	_check(_lost(side) == was, "and not from another square")
	_put(4, 1)
	await _secs(0.1)
	var g := (load("res://scenes/weapons/grenade.tscn") as PackedScene).instantiate() as Node3D
	add_child(g)
	g.global_position = (side.global_position + ahead.global_position) * 0.5 + Vector3.UP * 0.4
	g.call("throw_grenade", Vector3.ZERO, _p)
	await _until(func() -> bool: return _lost(side) > was, 4.0)
	_check(_lost(side) > was and _lost(ahead) == 0.0, "a grenade between them picks the same one", "%.0f, %.0f" % [_lost(side), _lost(ahead)])

	print("-- taking")
	await _game([[K.KING, 7, 7], [K.KNIGHT, 3, 2], [K.PAWN, 5, 2], [K.ROOK, 0, 7]], 4, 1)
	m_hit(_b.who[Vector2i(5, 2)], 5000.0)
	await _secs(0.1)
	_check(_b.form_of(_p) == K.PAWN and _b.men.size() == 3, "taking a pawn leaves you one")
	m_hit(_b.who[Vector2i(3, 2)], 5000.0)
	await _secs(0.1)
	_check(_b.form_of(_p) == K.KNIGHT and _b.reach[_p].has(Vector2i(5, 3)), "taking a knight makes you one")
	_check(_b.men.size() == 2 and _b.taken_n == 2, "and both are off the board")

	print("-- its move")
	await _game([[K.KING, 7, 7], [K.ROOK, 3, 7]], 3, 1, 1.0)
	await _until(func() -> bool: return not _b.plan.is_empty(), 3.0)
	_check(_b.plan.get("takes", false) and _b.plan["to"] == Vector2i(3, 1), "the rook goes for who stands on its file")
	var notice := _b.left
	_check(notice > 0.7 and (_b.plan["piece"] as ChessPiece).striking, "and says so first", "%.2f s" % notice)
	await _until(func() -> bool: return _b.strikes > 0, 3.0)
	await _secs(0.7)
	_check(_hp.max_health - _hp.current_health >= DeepBlue.BITE[K.ROOK] * 0.5 and _b.strikes == 1, "who stays is hit once", "%.0f" % (_hp.max_health - _hp.current_health))
	_check(_b.square_of(_p.global_position) != Vector2i(3, 1), "and thrown off the square")
	await _game([[K.KING, 7, 7], [K.ROOK, 3, 7]], 3, 1, 1.0)
	await _until(func() -> bool: return not _b.plan.is_empty(), 3.0)
	await _secs(0.3)
	_put(5, 1)
	_b.period()
	await _until(func() -> bool: return _b.count > 19, 3.0)
	await _secs(0.7)
	_check(_b.strikes == 0 and _hp.current_health == _hp.max_health and _b.men.has(Vector2i(3, 1)), "who goes is not, and it moves there all the same")

	print("-- a tempo")
	await _game([[K.KING, 7, 7], [K.ROOK, 3, 7], [K.PAWN, 7, 6], [K.PAWN, 6, 6]], 3, 1, 1.0)
	_b.forms[_p] = K.ROOK
	_b._dirty = true
	await _until(func() -> bool: return not _b.plan.is_empty(), 3.0)
	_news.clear()
	m_hit(_b.plan["piece"], 5000.0)
	await _secs(0.1)
	_check(_b.plan.is_empty() and _b.left > _b.period() - 0.3 and _news.has("IT LOSES A TEMPO"), "taking the piece that winds up costs it the move", "%.1f s" % _b.left)

	print("-- one square, two of you")
	await _game([[K.KING, 7, 7], [K.PAWN, 3, 3], [K.PAWN, 4, 4]], 3, 3)
	_p.global_position += Vector3(1.9, 0, 0)
	await _secs(0.2)
	_check((_b.reach[_p] as Array).is_empty(), "beside a black man you attack nothing")
	await _secs(0.9)
	_check(_hp.current_health < _hp.max_health and _b.square_of(_p.global_position) != Vector2i(3, 3), "and he shoves you off", "%.0f" % (_hp.max_health - _hp.current_health))

	print("-- the last rank")
	await _game([[K.KING, 7, 5], [K.PAWN, 1, 1]], 5, 7)
	await _secs(0.1)
	_check(_b.form_of(_p) == K.QUEEN and seen["promoted"] == 1, "a pawn across the board is a queen")
	_put(6, 3)
	_b.left = 0.4
	_news.clear()
	_b.plan = {"piece": _b.who[Vector2i(1, 1)], "from": Vector2i(1, 1), "to": Vector2i(1, 0), "takes": false}
	await _until(func() -> bool: return _b.men.get(Vector2i(1, 0), -1) == K.QUEEN, 2.0)
	_check((_b.who[Vector2i(1, 0)] as ChessPiece).kind == K.QUEEN and _news.has("BLACK HAS A NEW QUEEN"), "and so is one of its own")

	print("-- the end")
	var ends := []
	await _game([[K.KING, 7, 7], [K.PAWN, 0, 6]], 7, 2)
	_b.beaten.connect(func(m: bool) -> void: ends.append(m))
	_b.forms[_p] = K.ROOK
	_b._dirty = true
	await _secs(0.1)
	m_hit(_b.king(), 5000.0)
	await _secs(0.1)
	_check(ends == [false] and _b.done and not _b.is_in_group("holds_events"), "the king shot down ends it")
	await _secs(3.5)
	_check(_b.men.is_empty(), "and the board is empty")
	# The corridor mate: rook on the last rank, the king behind his own pawns.
	await _game([[K.KING, 7, 7], [K.PAWN, 5, 6], [K.PAWN, 6, 6], [K.PAWN, 7, 6]], 1, 7)
	_b.beaten.connect(func(m: bool) -> void: ends.append(m))
	_b.forms[_p] = K.ROOK
	_b._dirty = true
	_b.left = 1.0
	await _until(func() -> bool: return _b.done, 3.0)
	_check(ends == [false, true] and seen["mate"] == 1, "a mate ends it without a shot")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func m_hit(m: ChessPiece, amount: float) -> void:
	m.hp.apply_damage(amount, _p, false, _p.global_position)
