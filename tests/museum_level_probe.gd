extends Node3D
## The Hall of Solved Games played from the lobby to the portal by one real player on
## foot: the gate behind the board stays shut until the king is down, a bot
## (tests/chess_bot.gd) wins the game with the real keys from a pawn on, the task is done
## and the gate opens; two more do the same with Breakout and AlphaGo; the last plinth is held and the portal takes you out. The men have a
## third of their health and the player a lot of his own: what a game costs is measured by
## tests/deep_blue_playtest, and the rules by tests/deep_blue_probe.
##   godot --headless --path . --audio-driver Dummy res://tests/museum_level_probe.tscn

const FAST := 5
const GUNS := 2 # guns run on drawn frames, and at FAST there are too few of those

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _hall: MuseumHall
var _rate := FAST
var _clear := false
var _met := {}

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _need(ok: bool, what: String) -> void:
	_check(ok, what)
	if not ok:
		_done()
		await get_tree().create_timer(1000.0).timeout

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(what: Callable, s: float) -> bool:
	var t := 0.0
	while t < s and not what.call():
		await get_tree().physics_frame
		t += 1.0 / 60.0
	return what.call()

func _pace(rate: int) -> void:
	_rate = rate
	Engine.physics_ticks_per_second = 60 * rate
	Engine.time_scale = rate

func _physics_process(_delta: float) -> void:
	Engine.time_scale = _rate # a hit-stop hands back 1.0
	for e in get_tree().get_nodes_in_group("enemy"):
		_met[e.get_instance_id()] = true
		if _clear and not e.is_queued_for_deletion():
			e.queue_free()

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _walk(to: Vector3, limit: float, near := 0.6) -> bool:
	var t := 0.0
	while t < limit and _flat(_p.global_position, to) > near:
		var d := to - _p.global_position
		_p.rotation.y = atan2(-d.x, -d.z)
		_p.set("_dtap_act", "") # the double tap is read off the wall clock
		Input.action_press("move_forward")
		await get_tree().physics_frame
		t += 1.0 / 60.0
	Input.action_release("move_forward")
	return _flat(_p.global_position, to) <= near

## On foot along the navmesh, the way anybody would find it.
func _go(to: Vector3) -> bool:
	var way := NavigationServer3D.map_get_path(get_world_3d().navigation_map, _p.global_position, to, true)
	if way.is_empty() or _flat(way[-1], to) > 1.6:
		print("  no way from %s to %s (ends %s)" % [_p.global_position, to, way[-1] if way.size() else null])
		return false
	for at in way:
		if not await _walk(at, 14.0):
			print("  stuck at %s on the way to %s" % [_p.global_position, at])
			return false
	return await _walk(to, 3.0)

func _ready() -> void:
	_pace(FAST)
	Engine.max_physics_steps_per_frame = 64
	seed(5)
	await _frames(5)
	GameState.difficulty = 1
	var def := LevelDefs.get_def("museum")
	var lvl: Node = (load("res://scenes/levels/level_museum.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(90)
	_p = GameState.primary_player() as CharacterBody3D
	_hp = _p.get("hp")
	_hall = get_tree().get_first_node_in_group("museum_hall") as MuseumHall
	var b := _hall.chess
	var portal := lvl.find_children("*", "Portal", true, false)[0] as Portal
	var out := [false]
	portal.completed.connect(func() -> void: out[0] = true)

	print("-- the lobby")
	await _until(func() -> bool: return _met.size() >= 2, 12.0)
	_check(_met.size() >= 2, "somebody guards it (%d)" % _met.size())
	_clear = true
	_hp.max_health = 5000.0
	_hp.current_health = 5000.0
	var way := NavigationServer3D.map_get_path(get_world_3d().navigation_map, _p.global_position, Vector3(0, 0, 70), true)
	_check(way.size() > 0 and _flat(way[-1], Vector3(0, 0, 70)) < 1.5, "robots find the way to the board")
	await _need(await _go(Vector3(0, 0, 96.0)), "walks into the board room")
	_check(not b.on, "the game waits")

	print("-- chess, 1997")
	await _walk(Vector3(-23.8, 0, 92.0), 12.0)
	_check(await _walk(Vector3(-23.8, 0, 47.0), 14.0, 1.0), "there is a way round the board")
	await _walk(Vector3(0, 0, 46.0), 9.0, 1.0)
	_check(not b.on, "and nobody has to play to take it")
	_check(not await _walk(Vector3(0, 0, 33.0), 2.5) and not _hall.gates[1].open, "but it ends at a gate")
	await _need(await _walk(Vector3(-23.8, 0, 46.5), 9.0, 1.0) and await _walk(Vector3(-23.8, 0, 92.0), 14.0, 1.0) and await _walk(Vector3(2, 0, 93.0), 9.0, 1.0), "back to white's side")
	_pace(GUNS)
	for m: ChessPiece in b.who.values():
		m.hp.current_health *= 0.33
	(_p.get("weapon_holder") as Node).call("add_weapon", load("res://scenes/weapons/gauss.tscn"))
	b.rng.seed = 5
	var bot: Node = preload("res://tests/chess_bot.gd").new()
	bot.board = b
	bot.p = _p
	add_child(bot)
	var forms := []
	b.formed.connect(func(_w: Node, k: int) -> void: forms.append(ChessRules.NAMES[k]))
	var t := 0.0
	while not b.done and t < 240.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if fmod(t, 10.0) < 0.016:
			for w: Weapon in (_p.get("weapon_holder") as Node).get("weapons"):
				w.reserve = maxi(w.reserve, w.data.mag_size)
	bot.stop()
	bot.queue_free()
	await _need(b.done, "a pawn beats Deep Blue in %.0f s and %d moves, by way of %s" % [t, b.count - 19, forms])
	_check(GameState.is_task_done("chess") and _hall.gates[1].open, "the task is done and the gate opens")
	_check(_hall._sheet.text.ends_with("1-0"), "it is in the books: %s" % _hall._sheet.text.replace("\n", " "))
	_pace(FAST)
	_met.clear()
	await _until(func() -> bool: return b.men.is_empty() and _hall.gates[1].share == 1.0, 6.0)
	await _frames(150)

	print("-- the gallery")
	await _need(await _walk(Vector3(-23.8, 0, _p.global_position.z), 12.0, 1.0) and await _walk(Vector3(-23.8, 0, 45.0), 14.0, 1.0) and await _walk(Vector3(0, 0, 44.6), 9.0, 0.8), "to the gate")
	await _need(await _walk(Vector3(0, 0, 31.0), 6.0), "and through it")
	_check(_met.size() >= 2, "where somebody waits (%d)" % _met.size())
	var g := _hall.breakout
	_check(not g.on and not _hall.gates[3].open, "the next game waits")
	await _need(await _walk(Vector3(0, 0, 12.0), 8.0), "into the arcade")

	print("-- Breakout, 2013")
	await _frames(30)
	_check(g.on, "it begins")
	_pace(GUNS)
	g.mind.rng.seed = 5
	var hand: Node = preload("res://tests/breakout_bot.gd").new()
	hand.game = g
	hand.p = _p
	hand.rng.seed = 5
	add_child(hand)
	_met.clear()
	t = 0.0
	while not g.done and t < 300.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if fmod(t, 10.0) < 0.016:
			for w: Weapon in (_p.get("weapon_holder") as Node).get("weapons"):
				w.reserve = maxi(w.reserve, w.data.mag_size)
	hand.stop()
	hand.queue_free()
	await _need(g.done, "the paddle is beaten in %.0f s and %d balls, of which it caught %d" % [t, g.mind.episode, g.caught])
	_check(GameState.is_task_done("breakout") and _hall.gates[3].open, "the task is done and the gate opens")
	_pace(FAST)
	await _until(func() -> bool: return _hall.gates[3].share == 1.0 and not g.paddle.visible, 8.0)
	await _frames(150)

	print("-- the second gallery")
	await _need(await _walk(Vector3(0, 0, -28.0), 12.0, 1.0) and await _walk(Vector3(0, 0, -46.0), 9.0, 1.0), "over where the bricks were, and through the gate")
	_check(_met.size() >= 2, "where somebody waits (%d)" % _met.size())
	var go := _hall.go
	_check(not go.on and not _hall.gates[5].open, "the next game waits")
	await _need(await _walk(Vector3(0, 0, -59.5), 8.0, 0.8), "into the hall with the board")

	print("-- AlphaGo, 2016")
	await _walk(Vector3(-22.6, 0, -59.6), 9.0, 1.0)
	_check(await _walk(Vector3(-22.6, 0, -99.0), 14.0, 1.0) and await _walk(Vector3(-19.8, 0, -101.6), 5.0) and await _walk(Vector3(0, 0, -102.6), 9.0, 1.0), "there is a way round the board")
	_check(not go.on, "and nobody has to play to take it")
	_check(not await _walk(Vector3(0, 0, -112.0), 2.5), "but it ends at a gate")
	_pace(GUNS)
	go.rng.seed = 5
	var white: Node = preload("res://tests/go_bot.gd").new()
	white.game = go
	white.p = _p
	white.skill = "good"
	white.rng.seed = 5
	await _walk(Vector3(2.2, 0, -96.0), 6.0, 1.0)
	add_child(white)
	_check(go.on, "it begins with a step on it")
	_met.clear()
	t = 0.0
	while not go.done and t < 420.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if fmod(t, 10.0) < 0.016:
			for w: Weapon in (_p.get("weapon_holder") as Node).get("weapons"):
				w.reserve = maxi(w.reserve, w.data.mag_size)
	white.stop()
	white.queue_free()
	await _need(go.done, "it resigns after %.0f s, in game %d" % [t, go.games])
	_check(GameState.is_task_done("go") and _hall.gates[5].open, "the task is done and the gate opens")
	_pace(FAST)
	await _until(func() -> bool: return _hall.gates[5].share == 1.0, 8.0)
	await _frames(300)

	print("-- the last room")
	await _need(await _walk(Vector3(0, 0, -103.0), 16.0, 1.0) and await _walk(Vector3(0, 0, -113.0), 9.0, 1.0), "over the bare board and through the gate")
	_check(_met.size() >= 2, "where somebody waits (%d)" % _met.size())
	await _need(await _walk(Vector3(0, 0, -121.5), 6.0), "onto the plinth")
	await _until(func() -> bool: return GameState.is_task_done("plinth"), 20.0)
	await _need(GameState.is_task_done("plinth"), "which is held")
	_check(GameState.all_tasks_done(), "every task is done: left %s" % [GameState.incomplete_task_labels()])
	await _walk(def["exit"], 5.0, 0.4)
	await _until(func() -> bool: return out[0], 7.0)
	_check(out[0], "the portal takes you out")
	_done()
