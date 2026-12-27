extends Node
## Screenshots of the Hall of Solved Games (windowed). Stages: lobby, cases, board (before
## the game), game (from white's side), rook (as one, at a file), red (the square under you
## is next), pieces (all six), mate, last.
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
	if _wants("last"):
		b.set_physics_process(true)
		b._where()
		b.on = true
		b.taken(b.king(), player)
		_stand(mid + Vector3(3, 0.1, 2), b.king().global_position if b.king() else mid + DeepBlue.place(Vector2i(6, 7)) + Vector3.UP * 2)
		await _wait(1.2)
		await _snap("mate")
		_stand(Vector3(3, 0.1, 33), Vector3(0, 1.6, 14))
		await _wait(1.0)
		await _snap("last")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
