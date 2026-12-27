extends Node
## Pictures of APEX ENDOFRAME calling a gun (ToolUse) in the real yard of GROK, through the player's
## eyes:
##   godot --path . res://tests/tool_use_shot.tscn -- out=<dir> [only=call,has,hang,two] [gun=sniper] [lang=de]

const HERE := Vector3(19.6, 0.05, 19.6)

var _out := ""
var _only: PackedStringArray = []
var _gun := "shotgun"
var _lvl: Node
var _p: CharacterBody3D
var _wm: WeaponManager
var _u: ToolUse
var _b: EnemyTerminator

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("gun="):
			_gun = a.substr(4)
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	_run.call_deferred()

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _until(what: Callable, limit: float) -> void:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _shoot(what: String) -> void:
	if not _only.is_empty() and not _only.has(what):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/tool_%s.png" % [_out, what])
	print("SHOT ", what)

func _look(at: Vector3) -> void:
	var eye: Vector3 = (_p.get("camera") as Camera3D).global_position
	var to := at - eye
	_p.rotation.y = atan2(-to.x, -to.z)
	(_p.get("head") as Node3D).rotation.x = atan2(to.y, Vector2(to.x, to.z).length())

func _hand(g: String) -> Weapon:
	_wm.add_weapon(load("res://scenes/weapons/%s.tscn" % g))
	for i in _wm.weapons.size():
		if _wm.weapons[i].scene_file_path.get_file() == g + ".tscn":
			_wm._equip(i)
	return _wm.current

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	_lvl = (load("res://scenes/levels/level_grok.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	await _secs(1.5)
	_p = GameState.primary_player()
	_p.hp.invulnerable = true
	_wm = _p.find_child("WeaponHolder", true, false)
	_u = _lvl.find_children("*", "ToolUse", true, false)[0]
	for s in _lvl.find_children("*", "EnemySpawner", true, false):
		s.process_mode = Node.PROCESS_MODE_DISABLED # nobody else in the picture
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_b = (load("res://scenes/enemies/terminator.tscn") as PackedScene).instantiate()
	_lvl.add_child(_b)
	_b.global_position = HERE
	_b._rise_target_y = HERE.y
	for i in 16: # where it can be seen from
		var at := HERE + Vector3(0, 0.1, 9.5).rotated(Vector3.UP, TAU * i / 16.0)
		if _u._clear(HERE + Vector3.UP * 2.0, at + Vector3.UP * 0.8) and not _u._clear(at + Vector3.UP, at + Vector3.DOWN * 0.5):
			_p.global_position = at
			break
	_hand("pistol")
	_hand("rifle")
	var gun := _hand(_gun)
	await _until(func() -> bool: return _u.boss != null, 6.0)
	_b.target = _p
	_b.set_state(EnemyBase.State.ATTACK)
	_u._next = 0.0
	await _until(func() -> bool: return _u.state == ToolUse.Is.CALLING, 6.0)
	var face := func() -> void: _look(_b.global_position + Vector3.UP * 1.9)
	face.call()
	await _secs(1.0)
	face.call()
	await _shoot("call")
	await _until(func() -> bool: return _u.state != ToolUse.Is.CALLING, 4.0)
	_u.held[0].left = 99.0
	await _secs(0.9)
	face.call()
	await _shoot("has")
	await _until(func() -> bool: return gun.mag < 5, 4.0)
	face.call()
	await _shoot("fires")
	_u.held[0].rounds = 1
	await _until(func() -> bool: return _u.held.is_empty(), 6.0)
	await _secs(0.6)
	gun = _hand("rifle")
	gun.mag = 30
	gun._reloading = false
	_u._next = 0.0
	await _until(func() -> bool: return _u.state == ToolUse.Is.CALLING, 6.0)
	await _until(func() -> bool: return _u._left < 0.2, 4.0)
	gun.mag = 4
	gun.start_reload()
	await _until(func() -> bool: return _u.state == ToolUse.Is.HUNG, 4.0)
	await _secs(1.2)
	face.call()
	await _shoot("hang")
	await _until(func() -> bool: return _wm.weapons.size() == 3 or _wm.weapons.size() > 3 and _wm.lent.is_empty(), 8.0)
	_b.hp.current_health = _b.hp.max_health * 0.45
	_b.hp.health_changed.emit(_b.hp.current_health, _b.hp.max_health)
	_hand(_gun)
	for w: Weapon in _wm.weapons:
		w.mag = w.eff_mag_size()
		w._reloading = false
	_u._next = 0.0
	await _until(func() -> bool: return _u.held.size() == 2, 12.0)
	await _secs(1.0)
	face.call()
	await _shoot("two")
	print("RESULT done")
	get_tree().quit()
