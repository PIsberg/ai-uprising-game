extends "res://tools/airgap_panel.gd"
## Renders the comic panel of The Loss Landscape: somebody skiing down a slope that is a
## function, and what gets to the bottom faster beside them. tools/comic_ink.py inks it into
## assets/comics/level_descent.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/descent_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_descent.png

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(1.5).timeout
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var land := LossLandscape.now
	land.process_mode = Node.PROCESS_MODE_DISABLED
	land._arrows.visible = false
	for l in land.find_children("*", "Label3D", true, false):
		(l as Label3D).visible = false
	var at := LossSurface.place(66.0, -8.0)
	var man := _soldier()
	add_child(man)
	man.global_position = at + Vector3(0, 0.02, 0)
	man.rotation = Vector3(-0.3, -0.3, -0.34) # into the turn
	man.scale = Vector3.ONE * 1.2
	var ball := (load(LevelBuilder.ENEMY_SCENES["orb"]) as PackedScene).instantiate() as Node3D
	ball.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(ball)
	ball.global_position = LossSurface.place(75.0, 0.5, -0.2)
	ball.rotation = Vector3(0, 0.75, 0)
	(ball.get_node("Model") as Node3D).scale = Vector3.ONE * 2.9
	for l: Array in [[Vector3(-2.2, 2.6, 2.6), Color(0.7, 0.88, 1.0), 6.0, 7.0], [Vector3(2.2, 2.0, -1.0), Color(1.0, 0.5, 0.2), 7.0, 6.0], [Vector3(5.0, 6.5, -4.0), Color(1.0, 0.7, 0.45), 14.0, 12.0]]:
		var o := OmniLight3D.new()
		o.light_color = l[1]
		o.light_energy = l[2]
		o.omni_range = l[3]
		add_child(o)
		o.global_position = at + l[0]
	var spray := _mat(Color(0.8, 0.97, 1.0), 2.4)
	for i in 16: # what the edge throws up
		var f := i / 15.0
		_box(self, at + Vector3(-0.35 - f * 1.5, 0.12 + 1.5 * f * (1.2 - f), 0.2 + f * 0.9 + 0.2 * sin(i * 2.4)), Vector3.ONE * (0.16 - 0.09 * f), spray)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 900.0
	add_child(cam)
	cam.global_position = LossSurface.place(61.2, -7.0, 1.5)
	cam.look_at(LossSurface.place(82.0, -3.2, 5.6))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	print("RESULT PASS")
	get_tree().quit()
