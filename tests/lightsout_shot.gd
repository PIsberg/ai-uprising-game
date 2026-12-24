extends Node
## Screenshots of Lights Out (windowed). Stages: lock (the airlock), step (your own
## footsteps), ping (one ping down the nave), look (the same, looking up), store,
## line (a press comes down), shot (a muzzle flash), fuse, rows (the floodlights
## half way), reveal (all on), awake, spike (one of them reaching over you), march.
##   godot --path . --resolution 1600x900 res://tests/lightsout_shot.tscn -- out=<dir> [only=ping,rows]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var only: PackedStringArray = []
var player: CharacterBody3D
var cam: Camera3D
var hall: DarkHall

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wants(s: String) -> bool:
	return only.is_empty() or only.has(s)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout

func _stand(at: Vector3, look: Vector3) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	var d := look - (at + Vector3.UP * 1.6)
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	for k in ["_pitch", "pitch"]:
		if k in player:
			player.set(k, pitch)
	var head := player.get_node_or_null("Head") as Node3D
	(head if head else cam as Node3D).rotation.x = pitch

func _snap(name: String) -> void:
	if not _wants(name):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)

func _run() -> void:
	seed(7)
	var lvl := (load("res://scenes/levels/level_lightsout.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _wait(2.5)
	player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	player.set("_god", true)
	cam = get_viewport().get_camera_3d()
	hall = get_tree().get_first_node_in_group("dark_hall") as DarkHall
	var echo := hall.echo
	await _snap("lock")
	if _wants("step"):
		_stand(Vector3(0, 0.1, 44), Vector3(2, 1, 30))
		await _wait(0.3)
		for i in 3:
			AudioBus.play_synth_at("footstep", player.global_position, -9.0)
			await _wait(0.4)
		await _snap("step")
	if _wants("ping"):
		_stand(Vector3(0, 0.1, 40), Vector3(0, 1.4, 10))
		await _wait(2.0)
		echo.ping(player)
		await _wait(0.6)
		await _snap("ping")
		await _wait(1.0)
		get_viewport().get_texture().get_image().save_png("%s/ping2.png" % out)
	if _wants("look"):
		_stand(Vector3(2, 0.1, 22), Vector3(-10, 8.0, 14))
		await _wait(1.5)
		echo.ping(player)
		await _wait(0.9)
		await _snap("look")
	if _wants("store"):
		_stand(Vector3(16, 0.1, 27), Vector3(30, 1.4, 10))
		await _wait(1.5)
		echo.ping(player)
		await _wait(0.8)
		await _snap("store")
	if _wants("line"):
		_stand(Vector3(-17, 0.1, 10), Vector3(-26, 1.6, 0))
		for n in lvl.find_children("*", "StampPress", true, false):
			(n as StampPress).slammed.connect(func() -> void: set_meta("slam", true))
		remove_meta("slam") if has_meta("slam") else null
		while not has_meta("slam"):
			await get_tree().process_frame
		await _wait(0.25)
		await _snap("line")
	if _wants("shot"):
		_stand(Vector3(3, 0.1, 6), Vector3(-6, 2.0, -10))
		await _wait(3.0)
		GameState.shot_registered.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		await _snap("shot")
	if _wants("fuse"):
		_stand(Vector3(-31, 0.1, 4), Vector3(-31, 0.8, -5))
		await _wait(2.4)
		await _snap("fuse")
	if _wants("rows") or _wants("reveal") or _wants("awake") or _wants("spike") or _wants("face") or _wants("march"):
		for e in get_tree().get_nodes_in_group("enemy"):
			e.queue_free()
		_stand(Vector3(0, 0.1, -50), Vector3(0, 5.0, -10))
		await _wait(1.0)
		hall.lit = true
		echo.lights_on()
		await _wait(0.9 + 0.42 * 3.5)
		await _snap("rows")
		await _wait(2.2)
		await _snap("reveal")
		await _wait(2.6)
		_stand(Vector3(0, 0.1, -26), Vector3(9, 8.0, -8))
		await _wait(0.1)
		await _snap("awake")
		if _wants("face"):
			var f0 := hall.frames[7]
			var c := Camera3D.new()
			add_child(c)
			c.global_position = f0.global_position + f0.global_basis * Vector3(2.0, 11.0, 7.5)
			c.look_at(f0.global_position + Vector3(0, 11.4, 0))
			c.current = true
			await _wait(0.05)
			await _snap("face")
			c.queue_free()
			cam.current = true
		for f in hall.frames:
			if f.phase == WarFrame.Phase.STAND:
				f._rest = 9.0
		_stand(Vector3(1, 0.1, 14), Vector3(10, 5.0, 4))
		var f := hall.frames[9]
		f.phase = WarFrame.Phase.STAND
		f._rest = 0.0
		await _wait(0.95)
		await _snap("spike")
		await _wait(0.4)
		get_viewport().get_texture().get_image().save_png("%s/spike2.png" % out)
		if _wants("march"):
			_stand(Vector3(0, 0.1, hall.marchers[0].global_position.z + 24.0), hall.marchers[0].global_position + Vector3(0, 6, 0))
			await _wait(0.4)
			await _snap("march")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
