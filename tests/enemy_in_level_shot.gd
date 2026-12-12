extends Node3D
## Windowed look check: one robot in a real level's lighting, at the ranges it
## fights from (#554, #565). Builds the level, parks the player, clears the
## level's own robots out of the way, and stands the subject on the floor in
## front of an eye-height camera at each distance, facing the camera and turned
## 135 degrees away. Headless gives black frames.
##   godot --path . res://tests/enemy_in_level_shot.tscn -- --out=<abs dir> \
##       --level=neon --enemy=reaper --dist=5,14,24
## --enemy  a scene name under res://scenes/enemies/
## --dist   metres from the camera, comma-separated
## --eye_move=x,y,z  A/B the EyeLight's place (#569): every pose is shot with
##          the light where the scene has it, then moved by this offset in the
##          robot's own frame (+z is back), in one process, so the pair differs
##          by the move alone. The moved frame ends in _moved.
## Frames: <out>/<enemy>_<level>_<dist>m_<front|turned>[_moved].png, 1920 wide.

const OUT_WIDTH := 1920

var _cam: Camera3D

func _ready() -> void:
	var out_dir := ProjectSettings.globalize_path("user://enemy_in_level")
	var level := "neon"
	var enemy := "reaper"
	var dists: Array = [5.0, 14.0, 24.0]
	var eye_move := Vector3.ZERO
	var ab := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--level="):
			level = a.substr(8)
		elif a.begins_with("--enemy="):
			enemy = a.substr(8)
		elif a.begins_with("--dist="):
			dists = []
			for d in a.substr(7).split(",", false):
				dists.append(maxf(float(d), 1.0))
		elif a.begins_with("--eye_move="):
			var p := a.substr(11).split(",")
			eye_move = Vector3(float(p[0]), float(p[1]), float(p[2]))
			ab = true
	DirAccess.make_dir_recursive_absolute(out_dir)
	_cam = Camera3D.new()
	_cam.fov = 72.0
	# The player camera's auto-exposure, so brightness reads as in play.
	var ca := CameraAttributesPractical.new()
	ca.auto_exposure_enabled = true
	ca.auto_exposure_min_sensitivity = 50.0
	ca.auto_exposure_max_sensitivity = 400.0
	ca.auto_exposure_scale = 0.38
	_cam.attributes = ca
	add_child(_cam)

	var lvl: Node = (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	var player := lvl.find_child("Player", false, false) as Node3D
	var spawn: Vector3 = player.global_position if player else Vector3(16, 2, 16)
	if player:
		player.process_mode = Node.PROCESS_MODE_DISABLED
		player.global_position = spawn + Vector3(0, 300, 0)
		player.visible = false
	# Short timer loops: one long SceneTreeTimer stalls autoload ticking.
	for i in 10:
		await get_tree().create_timer(0.3).timeout
	for en in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(en):
			en.queue_free()
	var pcam := lvl.find_child("Camera3D", true, false) as Camera3D
	if pcam:
		pcam.current = false
	_cam.current = true

	# The longest clear sightline from the spawn at eye height.
	var eye := Vector3(spawn.x, _floor_y(spawn) + 1.6, spawn.z)
	var far: float = dists.max()
	var best_dir := Vector3(0, 0, -1)
	var best_len := -1.0
	for deg in range(0, 360, 15):
		var d := Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(float(deg)))
		var l := _clear_len(eye, d, far + 6.0)
		if l > best_len + 0.5:
			best_len = l
			best_dir = d
	print("SIGHTLINE ", level, " clear=", snappedf(best_len, 0.1))

	var e: Node3D = (load("res://scenes/enemies/%s.tscn" % enemy) as PackedScene).instantiate()
	add_child(e)
	for i in 4:
		await get_tree().physics_frame
	e.remove_from_group("enemy")
	e.set_physics_process(false)
	var el := e.find_child("EyeLight", true, false) as Node3D
	var el_local := e.to_local(el.global_position) if el else Vector3.ZERO
	var variants: Array = [""]
	if ab and el:
		variants = ["", "_moved"]
	for want in dists:
		# A subject behind the end of the sightline would stand inside a wall.
		var dist := minf(float(want), best_len - 2.0)
		if dist < float(want):
			print("CLAMPED ", want, " m to ", snappedf(dist, 0.1), " m: the sightline ends there")
		var at := eye + best_dir * dist
		at.y = _floor_y(at)
		e.global_position = at
		for pose in ["front", "turned"]:
			var face := Vector3(eye.x, at.y, eye.z)
			e.look_at(face, Vector3.UP)
			if pose == "turned":
				e.rotate_y(deg_to_rad(135.0))
			_cam.global_position = eye
			_cam.look_at(at + Vector3(0, 1.2, 0), Vector3.UP)
			for v in variants:
				if el:
					el.global_position = e.to_global(el_local + (eye_move if v == "_moved" else Vector3.ZERO))
				for i in 14:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var img := get_viewport().get_texture().get_image()
				if img.get_width() > OUT_WIDTH:
					img.resize(OUT_WIDTH, int(round(float(img.get_height()) * OUT_WIDTH / img.get_width())), Image.INTERPOLATE_LANCZOS)
				img.save_png("%s/%s_%s_%sm_%s%s.png" % [out_dir, enemy, level, str(roundi(dist)), pose, v])
				print("SAVED ", enemy, " ", dist, " ", pose, v)
	print("RESULT PASS")
	get_tree().quit()

func _clear_len(from: Vector3, dir: Vector3, cap: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * cap, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return cap if hit.is_empty() else from.distance_to(hit["position"])

func _floor_y(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 2, 0), at + Vector3(0, -20, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return 0.0 if hit.is_empty() else (hit["position"] as Vector3).y
