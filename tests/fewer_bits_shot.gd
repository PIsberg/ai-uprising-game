extends Node
## Pictures of BEHEMOTH-X losing its bits (FewerBits) in the real Crucible, through the player's eyes:
##   godot --path . res://tests/fewer_bits_shot.tscn -- out=<dir> [only=fp32,ladle,melt,int8,int4,bit,smash,down] [lang=de]

const HERE := Vector3(29.0, 0, 26.0) ## open floor south-east of the core, under the crane

var _out := ""
var _only: PackedStringArray = []
var _lvl: Node
var _p: CharacterBody3D
var _q: FewerBits
var _b: EnemySmasher

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	_run.call_deferred()

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _shoot(what: String) -> void:
	if not _only.is_empty() and not _only.has(what):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/quant_%s.png" % [_out, what])
	print("SHOT ", what)

func _look(at: Vector3) -> void:
	var eye: Vector3 = (_p.get("camera") as Camera3D).global_position
	var to := at - eye
	_p.rotation.y = atan2(-to.x, -to.z)
	(_p.get("head") as Node3D).rotation.x = atan2(to.y, Vector2(to.x, to.z).length())

func drive(r: EnemyBase, _delta: float) -> void:
	r.velocity = Vector3.ZERO

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	_lvl = (load("res://scenes/levels/level_crucible.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	await _secs(1.5)
	_p = GameState.primary_player()
	_p.hp.invulnerable = true
	_q = _lvl.find_children("*", "FewerBits", true, false)[0]
	for s in _lvl.find_children("*", "EnemySpawner", true, false):
		s.process_mode = Node.PROCESS_MODE_DISABLED # nobody else in the picture
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var crane := get_tree().get_first_node_in_group("ladle_crane") as LadleCrane
	crane._cd = 999.0
	_b = (load("res://scenes/enemies/smasher.tscn") as PackedScene).instantiate()
	_lvl.add_child(_b)
	_b.global_position = HERE
	_p.global_position = HERE + Vector3(-9.0, 0.1, 11.0)
	_b.target = _p
	_b.driver = self
	_b.look_at(Vector3(_p.global_position.x, 0, _p.global_position.z), Vector3.UP)
	_look(HERE + Vector3.UP * 4.5)
	await _secs(3.0)
	_look(HERE + Vector3.UP * 4.5)
	_q._talk_t = 0.0
	await _secs(0.6)
	await _shoot("fp32")
	_look(crane.ladle_position())
	await _secs(0.4)
	await _shoot("ladle")
	var ladle := crane.ladle_position()
	crane.tip(_p)
	await _secs(0.36)
	_look(Vector3(ladle.x, 1.0, ladle.z))
	await _secs(0.2)
	await _shoot("pour")
	for n: int in [1, 2, 3]:
		_look(HERE + Vector3.UP * 4.5)
		_q._rest = 0.0
		_b.driver = null
		_q.cast_again()
		if n == 1:
			await _secs(0.24)
			await _shoot("melt")
			await _secs(0.3)
			await _shoot("melt2")
			await _secs(0.35)
			await _shoot("melt3")
		await _secs(1.6)
		_b.driver = self
		await _secs(1.0)
		_b.rotation.y = _b.rounded(_b.rotation.y)
		_q._talk_t = 0.0
		await _secs(0.5)
		await _shoot(["", "int8", "int4", "bit"][n])
		_b.driver = null
		_b.set_physics_process(false) # it would walk
		_b._begin_slam()
		await _secs(0.5)
		await _shoot(["", "slam8", "slam4", "slam2"][n])
		_b._slam_windup_t = 0.0
		_b.set_physics_process(true)
		_b.driver = self
	_b.hp.apply_damage(99999.0, _p, false, null, true)
	await _secs(0.35)
	await _shoot("down")
	print("RESULT PASS")
	get_tree().quit()
