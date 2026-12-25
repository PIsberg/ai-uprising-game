extends Node3D
## Windowed shots of the Foundry completing a sentence (NextToken): the words behind a player and
## the ones ahead of them, sure, perplexed with the ghost under fire, the core that says it.
##   godot --path . res://tests/next_token_shot.tscn -- out=<dir> [only=run,sure,...]

var _out := ""
var _only: PackedStringArray = []
var _player: CharacterBody3D
var _nt: NextToken
var _lvl: Node3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	_lvl = (load("res://scenes/levels/level_gpt.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	_player = GameState.primary_player() as CharacterBody3D
	(_player.get("hp") as Damageable).floor_health = 90.0
	await _for(2.0)
	_nt = NextToken.now
	Input.action_press("move_forward")
	await _for(4.2)
	await _save("run")
	Input.action_release("move_forward")
	_face(Vector3(-41, 0.1, -30), Vector3(30, 0, -30))
	for i in 3:
		await _step("move_right", 0.9)
		await _step("move_left", 0.9)
		await _step("move_forward", 0.45)
	Input.action_press("move_forward")
	await _for(0.5)
	await _save("words")
	Input.action_release("move_forward")
	# A robot to be read for.
	_face(Vector3(-34, 0.1, -28), Vector3(10, 0, -28))
	var foes: Array[EnemyBase] = []
	for k in 2:
		var g := LevelBuilder.enemy_scene(["gunner", "android"][k]).instantiate() as EnemyBase
		g.position = Vector3(-15 + k * 2.0, 0.1, -30.0 + k * 5.0)
		_lvl.add_child(g)
		foes.append(g)
	await _for(0.3)
	for g in foes:
		g.hear(_player.global_position, _player)
	Input.action_press("move_right")
	await _until(func() -> bool: return _nt.readers[0].sure and _nt.readers[0].word == NextToken.Word.RIGHT, 6.0)
	await _for(0.3)
	await _save("sure")
	Input.action_release("move_right")
	Input.action_press("move_left")
	await _until(func() -> bool: return _nt.readers[0].miss > 0.0, 3.0)
	await _for(0.35)
	await _save("wrong")
	await _for(0.7)
	await _save("ghost")
	Input.action_release("move_left")
	# From the side, by nobody.
	var cam := Camera3D.new()
	cam.fov = 60
	add_child(cam)
	for c in get_tree().root.find_children("*", "Control", true, false):
		if not c.get_parent() is Control and not c is TokenRose:
			(c as Control).visible = false
	for g in foes:
		if is_instance_valid(g):
			g.free()
	_face(Vector3(-41, 0.1, -30), Vector3(30, 0, -30))
	Input.action_press("move_forward")
	await _for(2.6)
	cam.make_current()
	cam.look_at_from_position(_player.global_position + Vector3(-5, 5.5, 7), _player.global_position + Vector3(1.5, 0, 0))
	await _for(0.1)
	await _save("side")
	Input.action_release("move_forward")
	cam.look_at_from_position(Vector3(-3.5, 3.4, -9.5), Vector3(0, 6.4, 0))
	await _for(0.3)
	await _save("halo")
	print("RESULT PASS")
	get_tree().quit()

func _step(action: String, secs: float) -> void:
	Input.action_press(action)
	await _for(secs)
	Input.action_release(action)

func _face(at: Vector3, to: Vector3) -> void:
	_player.global_position = at
	var d := to - at
	_player.rotation.y = atan2(-d.x, -d.z)

func _save(n: String) -> void:
	if not _only.is_empty() and not _only.has(n):
		return
	await RenderingServer.frame_post_draw
	if _out != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, n])
	print("SHOT ", n)

func _for(secs: float) -> void:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		await get_tree().process_frame

func _until(done: Callable, secs: float) -> bool:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		if done.call():
			return true
		await get_tree().process_frame
	return done.call()
