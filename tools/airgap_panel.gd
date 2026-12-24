extends Node3D
## Renders The Air Gap's comic panel: a soldier 1.8 cm tall on the night shift's
## keyboard, and the night shift. tools/comic_ink.py inks it into
## assets/comics/level_airgap.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/airgap_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_airgap.png

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_airgap.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(1.5).timeout
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var set := DeskSet.in_tree(get_tree())
	set.read_note()
	set.keyboard.press(set.keyboard.key_at(set.keyboard.key_position("H").x, 0.0))
	GameState.complete_task("login")
	await get_tree().create_timer(3.2).timeout
	var n := set.night
	n.set_physics_process(false) # awake, and the hand where the picture wants it
	n._ring.visible = false
	n.hand.position = Vector3(-14, 14.5, 27)
	n.hand.rotation = Vector3(0.62, -0.5, -0.25)
	n._pose_arm()
	n._eye_mat.emission_energy_multiplier = 1.3
	var face := OmniLight3D.new()
	face.light_color = Color(1.0, 0.72, 0.45)
	face.light_energy = 14.0
	face.omni_range = 60.0
	add_child(face)
	face.global_position = Vector3(14, 44, 30)
	var palm := OmniLight3D.new()
	palm.light_color = Color(1.0, 0.5, 0.3)
	palm.light_energy = 10.0
	palm.omni_range = 26.0
	add_child(palm)
	palm.global_position = Vector3(-8, 13, 14)
	var at := set.keyboard.key_position("G") + Vector3(0.6, 0, 0)
	var man := _soldier()
	add_child(man)
	man.global_position = at
	man.rotation.y = PI - 0.25
	man.scale = Vector3.ONE * 1.25
	var rim := OmniLight3D.new()
	rim.light_color = Color(1.0, 0.45, 0.25)
	rim.light_energy = 5.0
	rim.omni_range = 7.0
	add_child(rim)
	rim.global_position = at + Vector3(1.4, 3.0, 2.2)
	var key := OmniLight3D.new()
	key.light_color = Color(0.55, 0.8, 1.0)
	key.light_energy = 4.0
	key.omni_range = 9.0
	add_child(key)
	key.global_position = at + Vector3(-3.0, 2.5, -4.0)
	var cam := Camera3D.new()
	cam.far = 900.0
	cam.fov = 82.0
	add_child(cam)
	cam.global_position = at + Vector3(-1.9, 0.75, -4.6)
	cam.look_at(Vector3(2, 21, 60))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	print("RESULT PASS")
	get_tree().quit()

## Somebody seen from behind: boots, pack, helmet, rifle.
func _soldier() -> Node3D:
	var root := Node3D.new()
	var cloth := _mat(Color(0.2, 0.26, 0.24))
	var gear := _mat(Color(0.09, 0.1, 0.12))
	var lamp := _mat(Color(0.3, 0.8, 1.0), 3.0)
	for s: float in [-1.0, 1.0]:
		_limb(root, Vector3(0.13 * s, 0.9, 0), Vector3(0.24 * s, 0.08, -0.05 * s), 0.1, cloth)
		_box(root, Vector3(0.25 * s, 0.06, -0.09 * s), Vector3(0.15, 0.12, 0.32), gear)
	_box(root, Vector3(0, 1.2, 0), Vector3(0.46, 0.62, 0.28), cloth)
	_box(root, Vector3(0, 1.24, 0.24), Vector3(0.4, 0.5, 0.22), gear)
	_box(root, Vector3(0.0, 1.38, 0.36), Vector3(0.18, 0.04, 0.02), lamp)
	_limb(root, Vector3(-0.27, 1.42, 0), Vector3(-0.38, 1.12, -0.12), 0.075, cloth)
	_limb(root, Vector3(-0.38, 1.12, -0.12), Vector3(-0.1, 1.2, -0.45), 0.065, cloth)
	_limb(root, Vector3(0.27, 1.42, 0), Vector3(0.4, 1.14, -0.05), 0.075, cloth)
	_limb(root, Vector3(0.4, 1.14, -0.05), Vector3(0.12, 1.16, -0.3), 0.065, cloth)
	_box(root, Vector3(0.0, 1.24, -0.5), Vector3(0.07, 0.13, 0.95), gear)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.34
	head.mesh = sm
	head.material_override = gear
	head.position = Vector3(0, 1.72, 0)
	root.add_child(head)
	return root

func _mat(c: Color, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.7
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m

func _box(to: Node3D, at: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BeveledBoxMesh.new()
	bm.size = sz
	bm.bevel = minf(sz.x, minf(sz.y, sz.z)) * 0.25
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	to.add_child(mi)

func _limb(to: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = a.distance_to(b) + r * 2.0
	mi.mesh = cm
	mi.material_override = mat
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, (b - a).normalized())), (a + b) * 0.5)
	to.add_child(mi)
