extends Node3D
## Windowed shots of who is still at work in Sector 45 (DayShift): each at its work, a loudspeaker
## calling, the order going over the street, one that has heard, one that helps, the farewell.
##   godot --path . res://tests/day_shift_shot.tscn -- out=<dir> [only=sweep,traffic,...]

var _out := ""
var _only: PackedStringArray = []
var _lvl: Node3D
var _cam: Camera3D
var _player: CharacterBody3D
var _shift: DayShift

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	_lvl = (load("res://scenes/levels/level_01.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	_player = GameState.primary_player() as CharacterBody3D
	(_player.get("hp") as Damageable).floor_health = 90.0
	_cam = Camera3D.new()
	_cam.fov = 70
	add_child(_cam)
	for h in _lvl.find_children("*", "CanvasLayer", true, false):
		(h as CanvasLayer).visible = false
	await _for(2.5)
	_shift = _lvl.find_children("*", "DayShift", true, false)[0]
	await _shot("roof", func() -> void:
		var p0 := _player.global_position
		_from(p0 + Vector3.UP * 1.6, _shift.workers[0].e.global_position + Vector3.UP * 1.5))
	for i in _shift.workers.size():
		var w: DayShift.Worker = _shift.workers[i]
		await _shot(w.work + str(i), func() -> void:
			w.talk = 0.0
			_look_at(w.e, 4.6))
	var h: DayShift.Horn = _shift.posts[1]
	await _shot("calling", func() -> void:
		_shift._call(h)
		h.left = 2.4
		_from(h.global_position + Vector3(-9, 2.4, -7), h.global_position + Vector3(0, 2.6, 0)))
	await _shot("order", func() -> void:
		h.left = 0.0
		_from(h.global_position + Vector3(-12, 5.0, -9), h.global_position + Vector3(0, 1.0, 0)), 0.55)
	await _shot("heard", func() -> void: _look_at(_shift.workers[1].e, 6.0), 0.5)
	var b: DayShift.Horn = _shift.posts[2]
	await _shot("down", func() -> void:
		b.hp.apply_damage(100.0, _player)
		_from(b.global_position + Vector3(-3, 3.6, -4), b.global_position + Vector3(0, 4.2, 0)), 0.8)
	for i in [0, 3]:
		_shift.posts[i].hp.apply_damage(100.0, _player)
	await _shot("bye", func() -> void:
		_player.global_position = _shift.bye_at + Vector3(-6, 0.2, -7)
		_shift.leaving = true
		for w in _shift.workers:
			if w.spared:
				_shift._see_off(w)
				w.e.global_position = w.to + Vector3.UP * 0.1
		_from(_shift.bye_at + Vector3(-9.5, 2.6, -10.5), _shift.bye_at + Vector3(0, 1.4, 0)), 2.6)
	print("RESULT PASS")
	get_tree().quit()

func _look_at(e: Node3D, off: float) -> void:
	var top := 1.1 if e is EnemySpider else (3.4 if e is EnemyMech else 1.6)
	var f := Vector3.ZERO
	for a in [0.7, -0.7, 0.2, 1.4, -1.4, 2.2, -2.2, 3.1]: # where there is a clear view of it
		f = -e.global_basis.z.rotated(Vector3.UP, a)
		var q := PhysicsRayQueryParameters3D.create(e.global_position + Vector3.UP * top, e.global_position + Vector3.UP * top + f * off * 1.8, 1)
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			break
	_player.global_position = e.global_position + f * 9.0 + Vector3.UP * 0.3
	_from(e.global_position + f * off * (1.7 if e is EnemyMech else 1.0) + Vector3.UP * top, e.global_position + Vector3.UP * top * 0.62)

func _from(at: Vector3, to: Vector3) -> void:
	_cam.make_current()
	_cam.look_at_from_position(at, to)

func _shot(n: String, prepare: Callable, wait: float = 0.7) -> void:
	if not _only.is_empty() and not _only.has(n):
		return
	prepare.call()
	for h in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(h as CanvasLayer).visible = false
	for c in get_tree().root.find_children("*", "Control", true, false):
		if not c.get_parent() is Control:
			(c as Control).visible = false
	await _for(wait)
	if _out != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, n])
	print("SHOT ", n)

func _for(secs: float) -> void:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		await get_tree().process_frame
