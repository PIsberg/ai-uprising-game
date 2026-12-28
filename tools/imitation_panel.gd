extends "res://tools/airgap_panel.gd"
## Renders the comic panel of The Imitation Game: somebody in a cardboard box, on the yellow
## line, past robots at work who look round. tools/comic_ink.py inks it into
## assets/comics/level_imitation.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/imitation_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_imitation.png

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_imitation.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.global_position = Vector3(-12, 0, 40)
	await get_tree().create_timer(1.0).timeout
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	var hall := get_tree().get_first_node_in_group("office_hall") as OfficeHall
	var mask := hall.mask
	mask.process_mode = Node.PROCESS_MODE_DISABLED
	for l in hall.find_children("*", "Label3D", true, false):
		(l as Label3D).visible = false
	for c in mask.crew:
		c.cone.visible = false
	var at := Vector3(0, 0, 30.0)
	var spots := [[Vector3(1.75, 0, 26.0), -0.35], [Vector3(-4.2, 0, 21.0), 0.4], [Vector3(6.5, 0, 17.0), -0.5]]
	var n := 0
	for c in mask.crew:
		if c.room == "office" and n < spots.size() and (n != 1 or c.job == Masquerade.Job.ROUNDS):
			c.e.global_position = spots[n][0]
			c.e.rotation.y = float(spots[n][1]) + PI
			n += 1
	# Whoever it is: two boots, and a box with a slot.
	var man := Node3D.new()
	add_child(man)
	man.global_position = at
	man.rotation.y = 0.42
	var gear := _mat(Color(0.09, 0.1, 0.12))
	for s: float in [-1.0, 1.0]:
		_limb(man, Vector3(0.14 * s, 0.6, 0), Vector3(0.17 * s, 0.1, -0.16 * s), 0.1, _mat(Color(0.2, 0.26, 0.24)))
		_box(man, Vector3(0.17 * s, 0.07, 0.08 - 0.16 * s), Vector3(0.16, 0.14, 0.34), gear)
	var card := _mat(Color(0.72, 0.5, 0.28))
	var side := MeshInstance3D.new() # _box rounds its edges by a quarter, and this is a box
	var bm := BoxMesh.new()
	bm.size = Vector3(0.98, 1.16, 0.9)
	side.mesh = bm
	side.material_override = card
	side.position = Vector3(0, 1.06, 0)
	man.add_child(side)
	for s: float in [-1.0, 1.0]:
		var flap := Node3D.new()
		flap.position = Vector3(s * 0.49, 1.64, 0)
		flap.rotation.z = -s * 0.5
		man.add_child(flap)
		_box(flap, Vector3(s * 0.17, 0, 0), Vector3(0.36, 0.02, 0.86), card)
	_box(man, Vector3(0, 1.38, 0.452), Vector3(0.56, 0.13, 0.01), _mat(Color(0.01, 0.01, 0.012)))
	for s: float in [-1.0, 1.0]:
		_box(man, Vector3(s * 0.11, 1.38, 0.458), Vector3(0.07, 0.05, 0.004), _mat(Color(1.0, 0.95, 0.85), 1.6))
	var l := Label3D.new()
	l.text = "DEFINITELY\nA ROBOT"
	l.font_size = 64
	l.pixel_size = 0.0024
	l.outline_size = 0
	l.modulate = Color(0.1, 0.06, 0.04)
	l.position = Vector3(0, 0.98, 0.46)
	man.add_child(l)
	for k: Array in [[Vector3(-2.4, 2.8, 3.0), Color(1.0, 0.8, 0.55), 6.0, 8.0], [Vector3(2.6, 2.2, -1.6), Color(0.45, 0.75, 1.0), 7.0, 7.0], [Vector3(0.0, 3.4, -6.5), Color(0.6, 0.85, 1.0), 7.0, 9.0]]:
		var o := OmniLight3D.new()
		o.light_color = k[1]
		o.light_energy = k[2]
		o.omni_range = k[3]
		add_child(o)
		o.global_position = at + k[0]
	var cam := Camera3D.new()
	cam.fov = 58.0
	cam.far = 900.0
	add_child(cam)
	cam.global_position = at + Vector3(1.25, 0.8, 2.75)
	cam.look_at(at + Vector3(0.05, 1.5, -1.6))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	print("RESULT PASS")
	get_tree().quit()
