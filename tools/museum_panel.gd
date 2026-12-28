extends "res://tools/airgap_panel.gd"
## Renders the comic panel of the Hall of Solved Games: somebody alone on the white side of
## a chessboard, and what stands on the other. tools/comic_ink.py inks it into
## assets/comics/level_museum.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/museum_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_museum.png

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_museum.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(1.5).timeout
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var b := (get_tree().get_first_node_in_group("museum_hall") as MuseumHall).chess
	b.process_mode = Node.PROCESS_MODE_DISABLED
	for s: Vector2i in b.who:
		(b.who[s] as Node3D).visible = false
	var man_at := b.to_global(DeepBlue.place(Vector2i(4, 2)))
	const K := ChessRules.Kind
	# Placed for the picture, not by the rules: the knight comes down on whoever stands there.
	for m: Array in [[K.KNIGHT, Vector3(1.9, 1.3, -3.6), 1.25, true], [K.KING, Vector3(-3.0, 0, -9.0), 1.35, false], [K.QUEEN, Vector3(5.6, 0, -9.5), 1.2, false],
			[K.ROOK, Vector3(-7.4, 0, -10.0), 1.1, false], [K.PAWN, Vector3(-4.4, 0, -4.6), 1.0, false], [K.BISHOP, Vector3(1.2, 0, -12.0), 1.1, false]]:
		var p := ChessPiece.new()
		p.kind = m[0]
		p.board = b
		add_child(p)
		p.global_position = man_at + m[1]
		p.scale = Vector3.ONE * float(m[2])
		p.set_process(false)
		p._lit.emission = ChessPiece.STRIKES if m[3] else ChessPiece.IDLE
		p._lit.emission_energy_multiplier = 4.0
		var d: Vector3 = man_at - p.global_position
		p._body.rotation.y = atan2(d.x, d.z) + (-0.95 if m[0] == K.KNIGHT else 0.0)
		if m[3]:
			p._body.rotation.z = 0.12
	b._mat.set_shader_parameter("awake", 1.0)
	b._heat.fill(Color(0, 0, 0, 0))
	for s: Array in [[4, 2, Color(1, 0, 1, 1)], [2, 2, Color(1, 0, 0, 0)], [5, 3, Color(1, 0, 0, 0)], [4, 3, Color(1, 0, 0, 0)], [3, 2, Color(1, 0, 0, 0)]]:
		b._heat.set_pixel(s[0], 7 - int(s[1]), s[2])
	b._tex.update(b._heat)
	var man := _soldier()
	add_child(man)
	man.global_position = man_at
	man.rotation.y = 0.1
	for l: Array in [[Vector3(2.2, 3.2, 2.0), Color(0.75, 0.88, 1.0), 2.6, 8.0], [Vector3(-1.5, 4.5, 0.5), Color(0.5, 0.7, 1.0), 7.0, 14.0], [Vector3(6.0, 6.0, -8.0), Color(1.0, 0.8, 0.55), 6.0, 18.0]]:
		var o := OmniLight3D.new()
		o.light_color = l[1]
		o.light_energy = l[2]
		o.omni_range = l[3]
		add_child(o)
		o.global_position = man_at + l[0]
	var cam := Camera3D.new()
	cam.fov = 60.0
	add_child(cam)
	cam.global_position = man_at + Vector3(0.9, 0.45, 4.0)
	cam.look_at(man_at + Vector3(0.55, 2.35, -4.0))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	print("RESULT PASS")
	get_tree().quit()
