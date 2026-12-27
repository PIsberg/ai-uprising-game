extends Node
## Screenshots of the Hall of Solved Games (windowed). Stages: lobby, cases, board (before
## the game), game (from white's side), rook (as one, at a file), red (the square under you
## is next), pieces (all six), mate, gallery, arcade (before it), rally, burn (a hot ball at
## the wall), lost (a ball the paddle has never seen), over (it is beaten), gallery2, go
## (before it), think (its three moves), hand (it carries one, your ghost stone), wave (move
## 37), taken (yours in atari, its about to go), resign, last.
##   godot --path . --resolution 1600x900 res://tests/museum_shot.tscn -- out=<dir> [only=game,red]

const LevelIds := preload("res://tests/level_ids.gd")
const K := ChessRules.Kind

var out := "user://"
var only: PackedStringArray = []
var player: CharacterBody3D
var hall: MuseumHall

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wants(s: String) -> bool:
	return only.is_empty() or only.has(s)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout

func _stand(at: Vector3, look: Vector3) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	var d := look - (at + Vector3.UP * 1.6)
	player.rotation.y = atan2(-d.x, -d.z)
	(player.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _snap(name: String) -> void:
	if not _wants(name):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)

func _run() -> void:
	seed(7)
	var lvl := (load("res://scenes/levels/level_museum.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	player.set("_god", true)
	(player.get("hp") as Damageable).invulnerable = true
	hall = get_tree().get_first_node_in_group("museum_hall") as MuseumHall
	await _snap("lobby")
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	if _wants("cases"):
		_stand(Vector3(1.5, 0.1, 115.5), Vector3(5.6, 1.5, 113.5))
		await _wait(0.3)
		await _snap("cases")
	var b := hall.chess
	b.rng.seed = 3
	var mid := b.global_position
	if _wants("board"):
		_stand(mid + Vector3(6, 0.1, 27), mid + Vector3(-2, 3.0, -8))
		await _wait(0.4)
		await _snap("board")
	if _wants("game") or _wants("rook") or _wants("red"):
		_stand(mid + DeepBlue.place(Vector2i(4, 1)), mid + Vector3(-4, 2.0, -12))
		await _wait(3.0)
		await _snap("game")
		b.forms[player] = K.ROOK
		_stand(mid + DeepBlue.place(Vector2i(2, 0)), mid + DeepBlue.place(Vector2i(2, 5)) + Vector3.UP * 2)
		b._dirty = true
		await _wait(0.8)
		await _snap("rook")
		b.forms[player] = K.QUEEN
		_stand(mid + DeepBlue.place(Vector2i(4, 3)) + Vector3(0, 0, 1.5), mid + DeepBlue.place(Vector2i(3, 5)) + Vector3.UP * 1.0)
		b._dirty = true
		for i in 600:
			await get_tree().physics_frame
			if not b.plan.is_empty() and b.plan["takes"]:
				break
		await _wait(0.5)
		await _snap("red")
	if _wants("pieces"):
		b.set_physics_process(false)
		b.on = true
		var i := 0
		for s: Vector2i in b.who:
			(b.who[s] as Node3D).visible = false
		for k in 6:
			var p := ChessPiece.new()
			p.kind = k
			p.board = b
			p.position = Vector3(-10.0 + k * 4.0, 0, 6)
			p.threatened = k == 4
			p.striking = k == 1
			b.add_child(p)
			i += 1
		_stand(mid + Vector3(0, 0.1, 18.5), mid + Vector3(0, 2.4, 6))
		await _wait(0.8)
		await _snap("pieces")
	if _wants("mate"):
		b.set_physics_process(true)
		b._where()
		b.on = true
		b.taken(b.king(), player)
		_stand(mid + Vector3(3, 0.1, 2), b.king().global_position if b.king() else mid + DeepBlue.place(Vector2i(6, 7)) + Vector3.UP * 2)
		await _wait(1.2)
		await _snap("mate")
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	hall.gates[1].open = true
	hall.gates[2].open = true
	hall.gates[3].open = true
	hall.gates[4].open = true
	hall.gates[5].open = true
	if _wants("gallery"):
		_stand(Vector3(0, 0.1, 33.6), Vector3(0, 2.0, 21))
		await _wait(2.0)
		await _snap("gallery")
	var g := hall.breakout
	var at := g.global_position
	if _wants("arcade") or _wants("rally") or _wants("burn") or _wants("lost") or _wants("over"):
		_stand(at + Vector3(4, 0.1, 23), at + Vector3(0, 3.4, -20))
		await _wait(0.6)
		await _snap("arcade")
		g._begin()
		await _wait(4.5)
		g._wait = 0.0
		g.ball.visible = true
		# What it would know after a few balls.
		for i in 5:
			var ball := PackedVector3Array()
			for k in 21:
				ball.append(Vector3(-8.0 + i * 4.0 + k * 0.2, 2.0, (20 - k) * 0.1))
			g.mind.watch(ball)
			g.mind.dream(260)
			g.history.append(i % 3 > 0)
		g._panel.learned(g.history)
		g.ball.position = Vector3(3, 1.5, 6)
		g.ball.v = Vector3(-3, 0, 12)
		await _wait(0.25)
		await _snap("rally")
		for s in [Vector2i(5, 0), Vector2i(5, 1), Vector2i(4, 0), Vector2i(7, 0)]:
			if g.bricks.has(s):
				g._break(s)
		g.mind.speed = 0.0
		g.paddle.position.x = -9.0
		g._behind = true
		g.ball.position = Vector3(2.0, 1.5, -11.0)
		g.ball.v = Vector3(0, 0, -25.0)
		_stand(at + Vector3(5, 0.1, 4), at + Vector3(2, 2.2, -20))
		await _wait(0.22)
		await _snap("burn")
		g.ball.position = Vector3(-14, 1.5, 0)
		g.ball.v = Vector3(12, 0, -9)
		g._behind = false
		_stand(at + Vector3(-4, 0.1, 6), at + Vector3(-8, 2.0, -14))
		await _wait(0.4)
		await _snap("lost")
		g.goals = 2
		g._score()
		await _wait(0.5)
		_stand(at + Vector3(0, 0.1, 10), at + Vector3(0, 3.0, -20))
		await _snap("over")
	g.done = true # it throws back who stands behind its paddle
	if _wants("gallery2"):
		_stand(Vector3(0, 0.1, -40.4), Vector3(0, 2.0, -53))
		await _wait(2.0)
		await _snap("gallery2")
	var w := hall.go
	var o := w.global_position
	if _wants("go") or _wants("think") or _wants("hand") or _wants("wave") or _wants("taken") or _wants("resign"):
		w.rng.seed = 4
		_stand(o + Vector3(5, 0.1, 23), o + Vector3(-1, 3.2, -16))
		await _wait(0.8)
		await _snap("go")
		w._begin()
		for c: Array in [[40, 1], [31, 2], [41, 1], [50, 2], [22, 1], [47, 1], [38, 2], [30, 1], [57, 2], [58, 1]]:
			w.b[c[0]] = c[1]
			w._stone(c[0], c[1], 0.0)
		w._mark()
		_stand(o + Vector3(6.5, 0.1, 17), o + Vector3(-1, 1.0, -6))
		while w.likes.is_empty():
			await get_tree().physics_frame
		await _wait(0.4)
		await _snap("think")
		while w.ph != AlphaGo.Ph.AIM:
			await get_tree().physics_frame
		_stand(w.to_global(AlphaGo.place(w.target)) + Vector3(5.5, 0.1, 7.5), w.to_global(AlphaGo.place(w.target)) + Vector3(-0.5, 4.0, 0))
		w._t = 1.0
		await _wait(0.3)
		await _snap("hand")
		w.special = true
		w._drop(w.target)
		_stand(w.to_global(AlphaGo.place(w.target)) + Vector3(9, 0.1, 11), w.to_global(AlphaGo.place(w.target)) + Vector3(0, 1.0, 0))
		await _wait(1.05)
		await _snap("wave")
		w._t = 100.0
		w.ph = AlphaGo.Ph.FALL
		w.have = 2
		_stand(o + AlphaGo.place(49) + Vector3(2, 0.1, 12), o + AlphaGo.place(32))
		await _wait(0.5)
		await _snap("taken")
		w._won()
		_stand(o + Vector3(0, 0.1, 12), o + Vector3(0, 5.0, -20))
		await _wait(0.9)
		await _snap("resign")
	if _wants("last"):
		await _wait(1.0)
		_stand(Vector3(3, 0.1, -111), Vector3(0, 1.6, -130))
		await _wait(1.0)
		await _snap("last")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
