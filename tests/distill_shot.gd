extends Node
## Pictures of DAVID (Distillation) in the real level 6, through the player's eyes:
##   godot --path . res://tests/distill_shot.tscn -- out=<dir> [only=box,hello,notes,call,sling,letter,held,runup,down] [lang=de]

var _out := ""
var _only: PackedStringArray = []
var _lvl: Node
var _p: CharacterBody3D
var _d: Distillation
var _b: EnemyColossus

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	_run.call_deferred()

func _wants(what: String) -> bool:
	return _only.is_empty() or _only.has(what)

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _shoot(what: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/distill_%s.png" % [_out, what])
	print("SHOT ", what)

func _look(at: Vector3) -> void:
	var eye: Vector3 = (_p.get("camera") as Camera3D).global_position
	var to := at - eye
	_p.rotation.y = atan2(-to.x, -to.z)
	(_p.get("head") as Node3D).rotation.x = atan2(to.y, Vector2(to.x, to.z).length())

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	_lvl = (load("res://scenes/levels/level_suburb_boss.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	await _secs(1.5)
	_p = GameState.primary_player()
	_p.hp.invulnerable = true
	_d = _lvl.find_children("*", "Distillation", true, false)[0]
	for s in _lvl.find_children("*", "EnemySpawner", true, false):
		s.process_mode = Node.PROCESS_MODE_DISABLED # nobody else in the picture
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var box := _d.to_global(_d.box_at)
	if _wants("box"):
		_look(box)
		await _secs(0.5)
		await _shoot("box")
	_p.global_position = box + Vector3(-2.6, 0.2, -1.6)
	_look(box + Vector3(0, 0.3, 0))
	await _secs(1.2)
	if _wants("hello"):
		await _shoot("hello")
	# GOLIATH in the plaza, and you before it.
	_b = (load("res://scenes/enemies/colossus.tscn") as PackedScene).instantiate()
	_b.preview = true
	_lvl.add_child(_b)
	_b.global_position = Vector3(30.8, 0, 30.8)
	_b.hp.invulnerable = false
	_p.global_position = Vector3(17, 0.2, 15)
	_b.target = _p
	_b.look_at(Vector3(_p.global_position.x, 0, _p.global_position.z), Vector3.UP, true)
	_look(_b.global_position + Vector3.UP * 6.0)
	await _secs(1.5)
	_look(_b.global_position + Vector3.UP * 6.0)
	_d.has = {"rockets": 3, "slam": 1, "beam": 0}
	_b.move_began.emit("rockets", 0.3)
	await _secs(0.8)
	if _wants("notes"):
		await _shoot("notes")
	_d.has = {"rockets": 4, "slam": 2, "beam": 1}
	_d._bubble_left = 0.0
	_b.state = EnemyBase.State.ATTACK
	if _wants("call"):
		_p.global_position = Vector3(25, 0.2, 23)
		_look(_b.global_position + Vector3.UP * 3.0)
		_b._artillery_cd = 999.0
		await _secs(0.4)
		_b._slam_cd = 0.6
		await _secs(0.35)
		await _shoot("call")
		_b._slam_cd = 999.0
		_p.global_position = Vector3(17, 0.2, 15)
		_look(_b.global_position + Vector3.UP * 6.0)
		await _secs(3.2)
		_d.has["beam"] = 2
		_b.hp.current_health = _b.hp.max_health * 0.6
		_look(_b.global_position + Vector3.UP * 2.0)
		_b._beam_cd = 0.6
		await _secs(0.35)
		await _shoot("call_beam")
		_b._beam_cd = 999.0
		_d.has["beam"] = 1
		_look(_b.global_position + Vector3.UP * 6.0)
		await _secs(1.0)
	_d._bubble_left = 0.0
	if _wants("sling"):
		_d._answers.append("rockets")
		await _secs(0.42)
		await _shoot("sling")
		await _secs(1.0)
		_d._answers.append("beam")
		await _secs(0.25)
		await _shoot("beam")
		await _secs(1.0)
	if _wants("letter") or _wants("held"):
		_d.send_letter()
		await _secs(1.1)
		_look(_d.letter.global_position)
		await _secs(0.4)
		if _wants("letter"):
			await _shoot("letter")
		while _d.is_now != Distillation.Is.HELD:
			await get_tree().physics_frame
		await _secs(1.6)
		_look(_d.letter.global_position)
		await _secs(0.2)
		if _wants("held"):
			await _shoot("held")
		_d.letter.hp.apply_damage(200.0, _p)
		_look(_b.global_position + Vector3.UP * 6.0)
		await _secs(3.2)
	if _wants("runup") or _wants("down"):
		_d.has = {"rockets": 4, "slam": 2, "beam": 2}
		_b.hp.current_health = _b.hp.max_health * 0.1
		await _secs(1.2)
		if _wants("runup"):
			await _shoot("runup")
		var t := 0.0
		while _d.is_now == Distillation.Is.STONE and t < 4.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
		await _secs(0.12)
		if _wants("down"):
			await _shoot("down")
		await _secs(4.5)
		if _wants("down"):
			await _shoot("after")
	get_tree().quit()
