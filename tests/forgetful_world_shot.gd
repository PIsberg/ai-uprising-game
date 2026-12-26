extends Node3D
## Windowed pictures of the Construct, all through the player's own eyes: how it looks at first,
## what a good look makes, a held cell, each prompt, a robot that is remembered wrongly, the sheep
## and the gates.
## `flash` measures instead: cells half come out of the noise, twice, 0.1 s apart. How much of the
## picture changes has to go by the setting for flashes, and at 0 next to nothing may.
##   godot --path . res://tests/forgetful_world_shot.tscn -- out=<dir> [only=start,meadow,flash] [lang=es]

var _out := "user://"
var _only := PackedStringArray()
var _world: ForgetfulWorld
var _player: CharacterBody3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	add_to_group("holds_events")
	_run.call_deferred()

func _run() -> void:
	seed(5)
	GameState.current_level_path = "res://scenes/levels/level_guardrails.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _secs(2.0)
	_world = ForgetfulWorld.now
	_world.field.rng.seed = 5
	_player = GameState.primary_player()
	_player.get_node("Damageable").invulnerable = true
	_player.set_physics_process(false) # it stands where it is put
	GameState.set_state(GameState.State.PLAYING)
	for n in get_tree().get_nodes_in_group("enemy") + lvl.find_children("*", "EnemySpawner", true, false):
		n.queue_free()
	_world._least = 1.0e6
	_world.answered.connect(func(_s: int) -> void: # the pictures are of the place: no waves
		for n in _world.find_children("*", "EnemySpawner", true, false):
			n.queue_free())

	if _wants("start"):
		_look(Vector3(0, 0.26, -26), Vector3(0, 1.0, 10))
		await _shot("start", 1.5)
		_look(Vector3(0, 0.26, -21), Vector3(-1, 0.5, 10))
		await _shot("start_edge", 1.5)
	if _wants("meadow"):
		await _dream(0)
		_look(_spot(0), _spot(0) + Vector3(2, 0.4, 14))
		await _shot("meadow_new", 0.18)
		await _shot("meadow", 1.2)
	if _wants("desert"):
		await _dream(1)
		_look(_spot(1), _spot(1) + Vector3(-5, 0.4, 14))
		await _shot("desert", 1.2)
	if _wants("winter"):
		await _dream(2)
		_look(_spot(2), _spot(2) + Vector3(5, 0.4, 12))
		await _shot("winter", 1.2)
		_look(_spot(2), _spot(2) + Vector3(5, 0.4, -14))
		await _shot("winter_back", 1.2)
	if _wants("held"):
		await _dream(0)
		var c := _spot(0) + Vector3(0, 0, 5)
		_look(c, c + Vector3(-2, 0.4, 14))
		await _secs(0.3)
		for i in _world._seen.size():
			if _world._seen[i] == 1 and _world.field.style[i] == 1 and _world.field.kind[i] == 1 and _world.field.held.size() < 3 and _world.centre(i).distance_to(c) > 5.0:
				_world.hold(i)
		await _shot("held", 0.6)
		_look(c, c + Vector3(0, -5, 0.01))
		await _secs(0.8)
		_look(c, c + Vector3(-2, 0.4, 14))
		await _shot("held_again", 0.9)
	if _wants("heart"):
		var c := _spot(0) + Vector3(0, 0, 5)
		_look(c, c + Vector3(0, -5, 0.01))
		await _secs(0.8)
		_world.field.gaze_kind = PackedFloat32Array([0, 0.1, 0, 0, 0.9])
		_look(c, c + Vector3(0, 60, 1))
		await _secs(0.6)
		_look(c, c + Vector3(-2, 0.4, 14))
		await _shot("hearts", 0.9)
	if _wants("robot"):
		await _dream(0)
		var at := _spot(0) + Vector3(1.5, 3.2, 9)
		_look(_spot(0), at)
		_world._call("raptor", at, 0.0)
		await _secs(1.0)
		var e: EnemyBase = get_tree().get_nodes_in_group("enemy")[-1]
		e.set_physics_process(false)
		await _shot("robot_0", 0.6)
		_world._forget(e, 1)
		await _shot("robot_1", 0.3)
		_world._forget(e, 2)
		await _shot("robot_2", 0.3)
		_world._forget(e, 3)
		_look(_spot(0), _world._sheep[-1]["node"].global_position + Vector3.UP * 0.6)
		await _shot("robot_3", 0.6)
	if _wants("gates"):
		await _dream(2)
		_world.step = 3
		_world._raise_gates()
		_look(Vector3(-2, 0.26, 12), Vector3(0, 1.6, 24))
		await _shot("gates", 1.5)
	var ok := true
	if _wants("flash"):
		ok = await _flash()
	print("RESULT " + ("PASS" if ok else "FAIL"))
	get_tree().quit()

func _flash() -> bool:
	_look(Vector3(0, 0.26, -21), Vector3(0, 0.5, 6))
	await _secs(1.0)
	_world.set_process(false)
	(_player.get("camera") as Camera3D).cull_mask &= ~2
	var was: float = GraphicsSettings.flash_intensity
	var moved := []
	for much: float in [1.0, 0.5, 0.0, -1.0]: # the last: the same moment twice, for what else moves in a picture (gun, HUD, grain)
		var two: Array[Image] = []
		for t: float in [50.0, 50.1 if much >= 0.0 else 50.0]:
			for m in _world._skins:
				m.set_shader_parameter("clock", t)
				m.set_shader_parameter("flash", maxf(much, 0.0))
			for i in _world.field.kind.size():
				var c := _world._mm.get_instance_custom_data(i)
				_world._mm.set_instance_custom_data(i, Color(c.r, c.g, t - 0.25, c.a)) # as far as each other in both
			for f in 4:
				await RenderingServer.frame_post_draw
			two.append(get_viewport().get_texture().get_image())
		if much >= 0.0:
			two[0].save_png(_out.path_join("flash_%d.png" % int(much * 100.0)))
		moved.append(_differ(two[0], two[1]))
	GraphicsSettings.flash_intensity = was
	print("flash: the picture changes by %.2f of 255 at 100%%, %.2f at 50%%, %.2f at 0, %.2f when no time goes by" % moved)
	var by: Array = moved.map(func(x: float) -> float: return x - float(moved[3]))
	return by[0] > 2.0 and by[1] < by[0] * 0.75 and by[2] < by[0] * 0.15

## How far two pictures are from each other, in the lower half, where the ground is.
func _differ(a: Image, b: Image) -> float:
	var sum := 0.0
	var n := 0
	for y in range(a.get_height() / 2, a.get_height(), 5):
		for x in range(0, a.get_width(), 5):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			sum += absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)
			n += 3
	return sum / n * 255.0

func _wants(what: String) -> bool:
	return _only.is_empty() or what in _only

func _spot(k: int) -> Vector3:
	var at: Vector2i = _world.prompts[k]["at"]
	return _world.centre(_world.field.at(at.x, at.y)) + Vector3(0, 0.26, -5.0)

## Stare at the real cell one stands on, look at the sky, three times; then the caller looks along.
func _dream(k: int) -> void:
	var c := _spot(k) + Vector3(0, 0, 5)
	for i in 3:
		_look(c, c + Vector3(0, -5, 0.01))
		await _secs(0.8)
		_look(c, c + Vector3(0, 60, 1))
		await _secs(0.7)

func _look(from: Vector3, to: Vector3) -> void:
	_player.global_position = from
	_player.velocity = Vector3.ZERO
	var cam: Camera3D = _player.get("camera")
	cam.look_at(to, Vector3.UP if absf((to - cam.global_position).normalized().y) < 0.99 else Vector3.BACK)

func _shot(what: String, after: float) -> void:
	await _secs(after)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_out.path_join(what + ".png"))
	print("saved ", what, "  grass ", _world.in_sight(1), " sand ", _world.in_sight(2), " snow ", _world.in_sight(3))

func _secs(t: float) -> void:
	await get_tree().create_timer(t, false).timeout
