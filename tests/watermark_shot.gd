extends Node3D
## Windowed shots of the basin's edited picture (Watermark), and a measurement: that the water
## shows a robot the picture leaves out, where a mirror would, and does not show a generated one.
##   godot --path . res://tests/watermark_shot.tscn -- out=<dir> [only=agree,cut,...] [lang=es]

var _out := ""
var _only: PackedStringArray = []
var _player: CharacterBody3D
var _w: Watermark
var _lvl: Node3D
var _ok := true

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _want(n: String) -> bool:
	return _only.is_empty() or n in _only

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	_lvl = (load("res://scenes/levels/level_water_world.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	_player = GameState.primary_player() as CharacterBody3D
	(_player.get("hp") as Damageable).invulnerable = true
	_w = Watermark.now
	_w._next = 1.0e6
	await _for(3.0)
	var big: EnemyBase = null
	for n in get_tree().get_nodes_in_group("enemy"):
		(n as Node).process_mode = Node.PROCESS_MODE_DISABLED
		if n is EnemyBase and n.is_in_group("objective"):
			big = n
		elif n is Node3D:
			(n as Node3D).global_position.y = -60.0
	var fish: Array[EnemyBase] = []
	for kind: String in ["fishbot", "fishbot", "fishbot", "breaker"]:
		var e := (LevelBuilder.enemy_scene(kind) as PackedScene).instantiate() as EnemyBase
		e.position = Vector3(-28, 3, -14)
		get_tree().current_scene.add_child(e)
		fish.append(e)
	await _for(0.4)
	for e in fish:
		e.process_mode = Node.PROCESS_MODE_DISABLED
	# Out over the water south of the first island, in a row before the player.
	_put(fish[0], Vector3(-25, 3.4, -13))
	_put(fish[1], Vector3(-20, 3.0, -11))
	_put(fish[2], Vector3(-15.5, 3.8, -13))
	_put(fish[3], Vector3(-28, 4.4, -6))
	_put(big, Vector3(-10, 40, 0))
	_stand(Vector3(-20, 1.7, -17.2), Vector3(-20, 0.9, -10))
	await _for(1.0)
	if _want("agree"):
		await _agree(fish[1])
	if _want("cut"):
		_w.cut_out(fish[1])
		await _for(0.75)
		await _save("cut")
		await _for(1.6)
		await _save("out")
	if _want("fake"):
		_w.mirror.level = _w.water()
		var d := Watermark.Edit.new()
		d.fake = true
		d.of = fish[0]
		d.at = Vector3(-17.5 * 1.4, 3.2, -10.5 * 1.4)
		d.frame = _w._frame(tr("add: %s, photorealistic, 8k") % _w._name_of(fish[0]).to_lower(), d.at, 2.6, Watermark.PINK)
		_w.edits.append(d)
		await _for(0.9)
		await _save("making")
		await _for(1.0)
		await _save("fake")
	if _want("wash"):
		_w.wash(Vector3(-19 * 1.4, 0.1, -11 * 1.4), Watermark.WASH)
		await _for(0.45)
		await _save("wash")
		await _for(1.5)
	if _want("big"):
		_put(big, Vector3(-20, 4.0, -9))
		_w.cut_out(big)
		await _for(2.4)
		_stand(Vector3(-20, 1.7, -17.2), Vector3(-20, 0.2, -10))
		await _for(0.5)
		await _save("big")
	print("RESULT " + ("PASS" if _ok else "FAIL"))
	get_tree().quit()

## The robot's image in a colour that nothing else here has: it has to lie where a mirror at the
## water's height puts it. Then the robot itself is cut out: the water keeps it.
func _agree(e: EnemyBase) -> void:
	_hide_glass()
	var cam := get_viewport().get_camera_3d()
	get_tree().paused = true
	var id := e.get_instance_id()
	var im: WaterMirror.Twin = _w.mirror.images[id]
	var middle := e.global_position + Vector3.UP * 0.7
	var level := _w.mirror.level
	var should := cam.unproject_position(Vector3(middle.x, 2.0 * level - middle.y, middle.z))
	var pink := ShaderMaterial.new() # nothing else in the basin is of this colour
	pink.shader = WaterMirror.SHADER
	pink.render_priority = 100
	pink.set_shader_parameter("colour", Color.BLACK)
	pink.set_shader_parameter("glow_colour", Color(3, 0, 3))
	for r in im.rids:
		RenderingServer.instance_geometry_set_material_override(r, pink.get_rid())
	for out: bool in [false, true]:
		if out:
			var g := Watermark.Gone.new()
			g.of = e
			g.left = 20.0
			_w.gone.append(g)
			_w._paint_out(g)
		var with := await _grab()
		var sum := Vector2.ZERO
		var n := 0
		for y in range(0, with.get_height(), 4):
			for x in range(0, with.get_width(), 4):
				var a := with.get_pixel(x, y)
				if a.r > 0.6 and a.b > 0.6 and a.g < 0.45:
					sum += Vector2(x, y)
					n += 1
		var got := sum / maxf(n, 1.0) * get_viewport().get_visible_rect().size.y / float(with.get_height())
		var off := got.distance_to(should) / get_viewport().get_visible_rect().size.y
		_check(n > 60 and off < 0.05, "the water shows it where a mirror would, %s" % ("cut out" if out else "in the picture"), "%d samples, %.3f of the picture's height off" % [n, off])
	for r in im.rids:
		RenderingServer.instance_geometry_set_material_override(r, RID())
	_w.bring_back(e, 0.0)
	get_tree().paused = false
	_show_glass()

func _check(ok: bool, what: String, more: String = "") -> void:
	_ok = _ok and ok
	print("  %s %s  (%s)" % ["ok  " if ok else "FAIL", what, more])

func _grab() -> Image:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()

func _put(n: Node, at: Vector3) -> void:
	var e := n as EnemyBase
	e.state = EnemyBase.State.CHASE
	e.global_position = Vector3(at.x * 1.4, at.y, at.z * 1.4)
	e.look_at(Vector3(-20 * 1.4, e.global_position.y, -17 * 1.4))

func _hide_glass() -> void:
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).offset = Vector2(99999, 0)

func _show_glass() -> void:
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).offset = Vector2.ZERO

func _stand(at: Vector3, to: Vector3) -> void:
	_face(Vector3(at.x * 1.4, at.y, at.z * 1.4), Vector3(to.x * 1.4, to.y, to.z * 1.4))

func _face(at: Vector3, to: Vector3) -> void:
	_player.global_position = at
	_player.velocity = Vector3.ZERO
	var cam := _player.find_children("*", "Camera3D", true, false)[0] as Camera3D
	var d := to - (at + Vector3.UP * 1.6)
	_player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	(cam.get_parent() as Node3D).rotation.x = pitch
	if _player.get("_pitch") != null:
		_player.set("_pitch", pitch)

func _for(s: float) -> void:
	var end := GameState.game_time() + s
	while GameState.game_time() < end:
		await get_tree().process_frame

func _save(n: String) -> void:
	await RenderingServer.frame_post_draw
	if _out != "":
		get_viewport().get_texture().get_image().save_png(_out + "/" + n + ".png")
	print("saved ", n)
