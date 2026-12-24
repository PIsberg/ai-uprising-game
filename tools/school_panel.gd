extends "res://tools/airgap_panel.gd"
## Renders the comic panel of The Training Loop: the exam, and a class that has all
## learned from one person. tools/comic_ink.py inks it into
## assets/comics/level_school.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/school_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_school.png

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_school.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(1.5).timeout
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var at := Vector3(0.0, 0, -69.0)
	var n := 1
	for p: Vector3 in [Vector3(-3.3, 0, -73.3), Vector3(-1.9, 0, -75.6), Vector3(1.1, 0, -74.6), Vector3(3.0, 0, -72.9), Vector3(2.6, 0, -76.8)]:
		var t := LifeTape.new()
		var eye := p + Vector3.UP * 1.45
		var d := (at + Vector3(0, 1.25, 0) - eye).normalized()
		for i in 3:
			t.feet.append(p)
			t.aim.append(d)
			t.tall.append(1.6)
		t.shots.append({"tick": 6, "from": eye + d * 0.7, "dir": d, "dmg": 1.0, "reach": eye.distance_to(at) - 1.0})
		var q := Pupil.new()
		q.tape = t
		q.number = n
		q.live = true
		add_child(q)
		q.step()
		n += 1
	var man := _soldier()
	add_child(man)
	man.global_position = at
	man.rotation.y = -0.1
	for l: Array in [[Vector3(1.8, 3.0, 1.2), Color(0.6, 0.85, 1.0), 2.4, 7.0], [Vector3(0, 3.4, -5.0), Color(1.0, 0.35, 0.2), 5.0, 11.0]]:
		var o := OmniLight3D.new()
		o.light_color = l[1]
		o.light_energy = l[2]
		o.omni_range = l[3]
		add_child(o)
		o.global_position = at + l[0]
	var cam := Camera3D.new()
	cam.fov = 66.0
	add_child(cam)
	cam.global_position = at + Vector3(1.0, 1.0, 2.7)
	cam.look_at(Vector3(0.0, 2.5, -84.0))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	print("RESULT PASS")
	get_tree().quit()
