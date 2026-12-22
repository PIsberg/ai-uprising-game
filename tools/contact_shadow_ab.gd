extends Node3D
## Do contact shadows show in a level, and what do they cost there? (#583)
## Builds each level at HIGH, stands four robots with thin legs in the sun, and
## switches the sun's contact shadows off, on, off, on in ONE process from one
## camera with the game's time stopped: off against off is the noise (two runs of
## a shot differ by more than the feature does). Prints the median GPU time of
## each and how much of the picture changed, and saves a sheet per level:
## off | on | the difference x8, cropped to the robots' feet. Windowed.
##   godot --path . --resolution 1920x1080 res://tools/contact_shadow_ab.tscn -- levels=desert,frostbreak out=C:/tmp/cs [frames=90]
## `levels` defaults to every open-sky level.

const LevelIds := preload("res://tests/level_ids.gd")
const ROBOTS := ["spider", "dog", "sniper", "android"]
const GAP := 2.6 ## m between two robots
const CROP := Vector2i(1500, 480)

var _cam: Camera3D

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var out: String = args.get("out", "user://contact_shadow_ab")
	DirAccess.make_dir_recursive_absolute(out)
	var frames := int(args.get("frames", "90"))
	GraphicsSettings.quality = GraphicsSettings.Quality.HIGH
	Engine.max_fps = 0
	get_window().mode = Window.MODE_WINDOWED # the saved window mode is full screen at the display's own size
	get_window().size = Vector2i(1920, 1080)
	get_viewport().scaling_3d_scale = 1.0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var ids: Array = String(args["levels"]).split(",") if args.has("levels") else \
			LevelIds.all().filter(func(id: String) -> bool: return bool(LevelDefs.get_def(id).get("open_sky", false)))
	for id: String in ids:
		await _level(id, out, frames)
	get_tree().quit()

func _level(id: String, out: String, frames: int) -> void:
	var lvl: Node = load("res://scenes/levels/level_%s.tscn" % id).instantiate()
	add_child(lvl)
	for i in 40:
		await get_tree().physics_frame
	var suns := lvl.find_children("*", "DirectionalLight3D", true, false).filter(
			func(l: DirectionalLight3D) -> bool: return l.shadow_enabled and l.visible and l.light_energy > 0.0)
	if suns.is_empty():
		print("LEVEL %-12s no shadowed sun" % id)
		LevelIds.unload(lvl)
		await get_tree().process_frame
		return
	var sun: DirectionalLight3D = suns[0]
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await get_tree().physics_frame
	var spot := _sunny_spot(lvl, sun)
	if spot.is_empty():
		print("LEVEL %-12s no open ground in the sun" % id)
		LevelIds.unload(lvl)
		await get_tree().process_frame
		return
	var at: Vector3 = spot["at"]
	var side: Vector3 = spot["side"]
	var toward: Vector3 = spot["toward"]
	var cast: Array[Node] = []
	for i in ROBOTS.size():
		var e := (load("res://scenes/enemies/%s.tscn" % ROBOTS[i]) as PackedScene).instantiate() as Node3D
		add_child(e)
		e.set_physics_process(false)
		e.global_position = at + side * GAP * (i - (ROBOTS.size() - 1) * 0.5)
		e.look_at(e.global_position + toward)
		for l in e.find_children("*", "OmniLight3D", true, false): # its own glow hides the ground under it
			(l as Light3D).visible = false
		cast.append(e)
	for hud in lvl.find_children("*", "Control", true, false):
		if (hud as Control).get_parent() is CanvasLayer or (hud as Control).get_parent() is not Control:
			(hud as Control).visible = false
	_cam = Camera3D.new()
	_cam.fov = 50.0
	add_child(_cam)
	_cam.global_position = at + toward * 8.0 + Vector3.UP * 2.4
	_cam.look_at(at + Vector3.UP * 0.3)
	_cam.make_current()
	for i in 90: # shaders compile, exposure and the idle clips settle
		await get_tree().process_frame
	get_tree().paused = true
	Engine.time_scale = 0.0
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cam.make_current()
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var gpu := {}
	var shot := {}
	for run: String in ["off", "on", "off2", "on2"]:
		sun.shadow_contact_shadows_allow = run.begins_with("on")
		for i in 40:
			await get_tree().process_frame
		var ms: Array[float] = []
		for i in frames:
			await get_tree().process_frame
			ms.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		ms.sort()
		gpu[run] = ms[ms.size() / 2]
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		var c := Vector2i(_cam.unproject_position(at + Vector3.UP * 0.4) * Vector2(img.get_size()) / get_viewport().get_visible_rect().size)
		var r := Rect2i(c - CROP / 2, CROP).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		shot[run] = img.get_region(r)
	var cost: float = (gpu["on"] + gpu["on2"] - gpu["off"] - gpu["off2"]) * 0.5
	print("LEVEL %-12s %dx%d gpu off %.2f %.2f on %.2f %.2f ms  cost %+.2f ms  changed %.3f%% (noise %.3f%%)  darkest change %d (noise %d)" % [id, get_window().size.x, get_window().size.y,
			gpu["off"], gpu["off2"], gpu["on"], gpu["on2"], cost, _changed(shot["off"], shot["on"]), _changed(shot["off"], shot["off2"]),
			_worst(shot["off"], shot["on"]), _worst(shot["off"], shot["off2"])])
	var w: int = shot["off"].get_width()
	var h: int = shot["off"].get_height()
	var sheet := Image.create(w, h * 3, false, Image.FORMAT_RGB8)
	sheet.blit_rect(shot["off"], Rect2i(0, 0, w, h), Vector2i.ZERO)
	sheet.blit_rect(shot["on"], Rect2i(0, 0, w, h), Vector2i(0, h))
	var a: PackedByteArray = shot["off"].get_data()
	var b: PackedByteArray = shot["on"].get_data()
	for i in a.size():
		a[i] = mini(255, absi(a[i] - b[i]) * 8)
	sheet.blit_rect(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, a), Rect2i(0, 0, w, h), Vector2i(0, h * 2))
	sheet.save_png("%s/%s.png" % [out, id])
	Engine.time_scale = 1.0
	get_tree().paused = false
	for e in cast:
		e.queue_free()
	_cam.queue_free()
	LevelIds.unload(lvl)
	for i in 5:
		await get_tree().process_frame

## Share of pixels that moved by more than 6/255.
func _changed(a: Image, b: Image) -> float:
	var da := a.get_data()
	var db := b.get_data()
	var n := 0
	for px in da.size() / 3:
		if maxi(absi(da[px * 3] - db[px * 3]), absi(da[px * 3 + 1] - db[px * 3 + 1])) > 6:
			n += 1
	return 100.0 * n / (da.size() / 3)

func _worst(a: Image, b: Image) -> int:
	var da := a.get_data()
	var db := b.get_data()
	var d := 0
	for i in da.size():
		d = maxi(d, absi(da[i] - db[i]))
	return d

## Flat open ground near the player's start where the row of robots stands in the
## sun, with the light from the side and the camera's line free.
func _sunny_spot(lvl: Node, sun: DirectionalLight3D) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var to_sun := sun.global_basis.z.normalized()
	var across := Vector3(to_sun.x, 0, to_sun.z).normalized() # the shadows run along this
	if across.length() < 0.5:
		across = Vector3.RIGHT
	var players := get_tree().get_nodes_in_group("player").filter(func(p: Node) -> bool: return lvl.is_ancestor_of(p))
	var from: Vector3 = (players[0] as Node3D).global_position if not players.is_empty() else Vector3.ZERO
	for p in players:
		(p as Node3D).visible = false
		(p as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var rng := RandomNumberGenerator.new()
	rng.seed = 583
	for i in 4000:
		var d := 3.0 + i * 0.015
		var a := rng.randf() * TAU
		var top := from + Vector3(cos(a) * d, 6.0, sin(a) * d)
		var at := _ground(space, top)
		if at == Vector3.INF:
			continue
		for toward: Vector3 in [across.cross(Vector3.UP), Vector3.UP.cross(across)]:
			var ok := true
			for k in 9:
				var g := _ground(space, at + across * GAP * 0.45 * (k - 4) + Vector3.UP * 3.0)
				if g == Vector3.INF or absf(g.y - at.y) > 0.05 or _hits(space, g + Vector3.UP * 0.15, to_sun * 80.0):
					ok = false
					break
			if ok and not _hits(space, at + Vector3.UP * 0.6, toward * 8.0) and not _hits(space, at + across * 3.5 + Vector3.UP * 0.6, toward * 8.0) \
					and not _hits(space, at - across * 3.5 + Vector3.UP * 0.6, toward * 8.0):
				return {"at": at, "side": across, "toward": toward}
	return {}

func _ground(space: PhysicsDirectSpaceState3D, top: Vector3) -> Vector3:
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 14.0, 1))
	return hit["position"] if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.99 else Vector3.INF

func _hits(space: PhysicsDirectSpaceState3D, a: Vector3, d: Vector3) -> bool:
	return not space.intersect_ray(PhysicsRayQueryParameters3D.create(a, a + d, 1)).is_empty()
