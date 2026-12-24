extends "res://tools/airgap_panel.gd"
## Renders the comic panel of Lights Out: somebody in the nave as the far rows of
## floodlights come on, and what the columns were. tools/comic_ink.py inks it into
## assets/comics/level_lightsout.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/lightsout_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_lightsout.png

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_lightsout.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(1.5).timeout
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var hall := get_tree().get_first_node_in_group("dark_hall") as DarkHall
	hall.echo.dark = false
	hall.echo._quad.visible = false
	for l in hall._lamps:
		l.visible = l.global_position.z < -16.0
	for l in hall._signs:
		l.visible = false
	var env := (get_viewport().get_camera_3d().get_world_3d().environment) as Environment
	env.ambient_light_energy = 0.16
	for f in hall.frames + hall.marchers:
		f.wake()
		f.set_physics_process(false)
	hall.frames[8].phase = WarFrame.Phase.STAND
	await get_tree().create_timer(1.2).timeout
	# One of them has its leg up already.
	var f: WarFrame = hall.frames[7]
	f._ap.play("Kick")
	f._ap.pause()
	f._ap.seek(f._ap.get_animation("Kick").length * WarFrame.KICK_AT, true)
	var at := Vector3(-1.1, 0, 17.0)
	var man := _soldier()
	add_child(man)
	man.global_position = at
	man.rotation.y = -0.12
	var rim := OmniLight3D.new()
	rim.light_color = Color(0.6, 0.85, 1.0)
	rim.light_energy = 2.0
	rim.omni_range = 8.0
	add_child(rim)
	rim.global_position = at + Vector3(1.6, 3.0, -3.0)
	for s: float in [-1.0, 1.0]:
		var red := OmniLight3D.new()
		red.light_color = Color(1.0, 0.3, 0.12)
		red.light_energy = 5.0
		red.omni_range = 16.0
		add_child(red)
		red.global_position = Vector3(s * 5.0, 10.0, 7.0)
	var cam := Camera3D.new()
	cam.fov = 88.0
	add_child(cam)
	cam.global_position = at + Vector3(0.9, 0.7, 3.4)
	cam.look_at(Vector3(0.2, 9.4, 0))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	print("RESULT PASS")
	get_tree().quit()
