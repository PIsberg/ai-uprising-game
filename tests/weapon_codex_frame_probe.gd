extends Node
## Every gun of the weapon codex stays inside its preview box through a whole
## turn (#590), and is not a speck in it either: the corners of each mesh are
## projected through the codex's own camera at 24 angles. And it is the gun the
## player holds (Weapon.REAL_MODELS), without the hands: the codex drew the grey
## boxes that stand in for it in the weapon's scene file.
## Run headless: res://tests/weapon_codex_frame_probe.tscn

var _fails := 0

func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _ready() -> void:
	print("=== WEAPON CODEX FRAME PROBE ===")
	for path in GameState.WEAPON_ORDER:
		GameState.discovered_weapons[path] = true # in memory only: nothing is saved
	var codex: Node = load("res://scenes/ui/weapon_codex.tscn").instantiate()
	add_child(codex)
	for i in 4:
		await get_tree().process_frame
	codex.set_process(false) # hold the turn and the recoil: the probe turns it
	var cam: Camera3D = codex.get("_cam")
	var table: Node3D = codex.get("_turntable")
	var guns: Array = codex.get("_weapons")
	var tan_half := tan(deg_to_rad(cam.fov) * 0.5)
	_check(guns.size() >= 14, "%d guns" % guns.size())
	for g in guns:
		codex.call("_step", 1)
		await get_tree().process_frame
		var model: Node3D = codex.get("_model")
		var top := -INF
		var low := INF
		for k in 24:
			table.rotation.y = TAU * k / 24.0
			var to_cam := cam.get_camera_transform().affine_inverse() # with its v_offset
			for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				if mi.mesh == null or not mi.is_visible_in_tree():
					continue
				var box := mi.mesh.get_aabb()
				for c in 8:
					var p := to_cam * (mi.global_transform * box.get_endpoint(c))
					var y := p.y / (-p.z * tan_half)
					top = maxf(top, y)
					low = minf(low, y)
		var id: String = (codex.get("_weapons") as Array)[int(codex.get("_index"))]["id"]
		var glb: String = Weapon.REAL_MODELS[id]["glb"]
		var real := false
		for n in model.find_children("*", "Node3D", true, false):
			if (n as Node3D).scene_file_path == glb and (n as Node3D).is_visible_in_tree():
				real = true
		var hands := model.find_children("*", "ViewmodelHands", true, false)
		_check(real and (hands.is_empty() or not (hands[0] as Node3D).visible), "%-12s is %s, on its own" % [id, glb.get_file()])
		_check(top <= 1.0 and low >= -1.0 and top - low >= 0.9,
				"%-12s reaches from %.2f to %.2f of the box's half height" % [id, low, top])
	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit(0 if _fails == 0 else 1)
