extends Node
## Screenshots of floor 42 (windowed). Stages: spawn (no box yet), box (it is on), row (the
## first question), talk (the second), office (from its door), seen (in a cone, off the line),
## page, doubt (over 0.5), plan (the office from above), window, meeting (from the door), line
## (an order stands), sit (the gong), fake (somebody else's order), blown (the box in pieces).
##   godot --path . --resolution 1600x900 res://tests/imitation_shot.tscn -- out=<dir> [only=row,office] [lang=de]

var out := "user://"
var only: PackedStringArray = []
var player: CharacterBody3D
var hall: OfficeHall
var mask: Masquerade

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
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
	(player.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	mask._suspect(player).fresh = true

func _snap(name: String) -> void:
	if not _wants(name):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)

func _until(what: Callable, s: float) -> void:
	var t := 0.0
	while t < s and not what.call():
		await get_tree().physics_frame
		t += 1.0 / 60.0

func _run() -> void:
	seed(7)
	var lvl := (load("res://scenes/levels/level_imitation.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	player.set("_god", true)
	(player.get("hp") as Damageable).invulnerable = true
	hall = get_tree().get_first_node_in_group("office_hall") as OfficeHall
	mask = hall.mask
	await _snap("spawn")
	mask.wear()
	_stand(Vector3(0, 0.1, 69.0), Vector3(0, 1.8, 60))
	await _wait(1.2)
	await _snap("box")
	_stand(Vector3(1.2, 0.1, 67.5), Vector3(0.4, 2.0, 60))
	await _wait(1.4)
	await _snap("row")
	hall.rows[0].unlock()
	_stand(Vector3(1.2, 0.1, 60.4), Vector3(0.4, 2.0, 53))
	await _wait(1.2)
	await _snap("talk")
	hall.rows[1].unlock()
	mask.human = 0.12
	for g in hall.gates:
		g.open = true
	_stand(Vector3(0, 0.1, 46.8), Vector3(-2, 1.0, 34))
	await _wait(2.0)
	await _snap("office")
	if _wants("plan"):
		var cam := Camera3D.new()
		add_child(cam)
		cam.global_position = Vector3(0, 40.0, 26.0)
		cam.look_at(Vector3(0, 0, 25.0), Vector3.FORWARD)
		cam.fov = 75
		for n in hall.get_children():
			if n is MeshInstance3D and (n as MeshInstance3D).material_override is ShaderMaterial and float(((n as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("panel")) > 0.5:
				(n as MeshInstance3D).visible = false
		var had := get_viewport().get_camera_3d()
		cam.make_current()
		await _wait(0.4)
		await _snap("plan")
		for n in hall.get_children():
			if n is MeshInstance3D:
				(n as MeshInstance3D).visible = true
		had.make_current()
		cam.queue_free()
	_stand(Vector3(16.0, 0.1, 31.0), Vector3(11.9, 1.2, 30.9))
	mask.human = 0.3
	await _wait(2.6)
	await _snap("seen")
	_stand(Vector3(-5.0, 0.1, 28.6), Vector3(-7.7, 1.4, 30.9))
	await _wait(0.4)
	await _snap("page")
	_stand(Vector3(19.0, 0.1, 30.0), Vector3(19, 1.3, 44))
	mask.human = 0.72
	await _wait(1.6)
	await _snap("doubt")
	_stand(Vector3(21.5, 0.1, 20.0), Vector3(40, -4.0, 6))
	mask.human = 0.2
	await _wait(0.4)
	await _snap("window")
	for t: String in ["look", "run", "line"]:
		mask.ablate(t)
	GameState.complete_task("reception")
	GameState.complete_task("pages")
	mask.human = 0.2
	_stand(Vector3(0, 0.1, -1.0), Vector3(0, 3.0, -30))
	await _wait(0.8)
	await _snap("meeting")
	if _wants("line") or _wants("sit") or _wants("fake"):
		_stand(Vector3(1.3, 0.1, -9.0), Vector3(0.5, 3.0, -30))
		var h := hall.hands
		h.rng.seed = 4
		await _until(func() -> bool: return h.on, 4.0)
		for shot: Array in [["line", AllHands.Do.LEFT, true], ["sit", AllHands.Do.SIT, true], ["jump", AllHands.Do.JUMP, true], ["fake", AllHands.Do.JUMP, false]]:
			if not _wants(shot[0]):
				continue
			h._state = 0
			h.i = 2
			h.lines[3] = {"by": "SYSTEM" if shot[2] else "USER", "says": "%s" if shot[2] else "I AM THE SYSTEM NOW. %s", "do": shot[1], "real": shot[2]}
			h.t = 0.0
			mask.human = 0.2
			await _until(func() -> bool: return h._state == 1, 2.0)
			await _wait(0.9)
			if shot[0] in ["sit", "jump"]:
				await _until(func() -> bool: return h._state == 2, 4.0)
				await _wait(0.28)
			await _snap(shot[0])
	mask.blow("THAT WAS A GUN")
	await _wait(0.3)
	await _snap("blown")
	get_tree().quit()
