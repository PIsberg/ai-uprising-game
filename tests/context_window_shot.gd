extends Node3D
## Windowed: THE CONTEXT WINDOW over the Uplink, its gadgets, and a robot that types.
##   godot --path . res://tests/context_window_shot.tscn -- --out=<dir> [--only=start,sky,typing,things,order,forgot,cost]

var _out := "user://"
var _only: PackedStringArray = []
var _p: CharacterBody3D
var _w: ContextWindow

func _want(n: String) -> bool:
	return _only.is_empty() or n in _only

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7).split(",")
	_run.call_deferred()

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().process_frame
		t += get_process_delta_time()

func _look(tag: String, from: Vector3, to: Vector3) -> void:
	_p.global_position = from
	_p.velocity = Vector3.ZERO
	var cam := _p.get("camera") as Camera3D
	for i in 14:
		_p.rotation.y = atan2(-(to.x - from.x), -(to.z - from.z))
		await get_tree().process_frame
		cam.look_at(to)
	cam.look_at(to)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(tag + ".png"))
	print("saved ", tag)

func _run() -> void:
	var lvl: Node = (load("res://scenes/levels/level_uplink.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.current_state = GameState.State.PLAYING
	await _secs(2.0)
	_w = ContextWindow.now
	_p = GameState.players()[0] as CharacterBody3D
	_p.set("_god", true)
	(_p.get_node("Damageable") as Damageable).invulnerable = true
	var start := _p.global_position
	var sky := _w.global_position + Vector3.UP * 6.0
	if _want("cost"):
		_w.visible = false
		await _cost("without the lines", start)
		_w.visible = true
		await _cost("with them", start)
	if _want("start"):
		await _secs(12.0)
		await _look("start", start + Vector3(2, 0, 0), sky)
	if _want("typing"):
		_w._chat = 100.0
		var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
		e.position = Vector3(-30, 0.4, -46)
		add_child(e)
		e.hp.invulnerable = true
		e.look_at(Vector3(-46, 0.4, -46))
		_p.global_position = Vector3(-43, 0.1, -46)
		while _w.typed < 1.5:
			await get_tree().process_frame
			_p.global_position = Vector3(-43, 0.1, -46)
		await _look("typing", Vector3(-43, 0.1, -46), Vector3(-30, 2.6, -46))
		await _secs(2.0)
		await _look("written", Vector3(-43, 0.1, -46), sky)
		e.queue_free()
	if _want("sky"):
		for g in _w.gadgets.slice(1, 3):
			g.hp.apply_damage(10.0, _p)
			await _secs(0.4)
		await _look("sky_near", Vector3(9, 0.1, 24), sky)
		await _look("sky_side", Vector3(-46, 0.1, 30), sky)
	if _want("things"):
		for i in 3:
			var g: ContextWindow.Gadget = _w.gadgets[i]
			g.rest = 0.0
			await _secs(0.3)
			await _look("thing_%s" % g.kind, g.global_position + g.global_basis.z * 3.0 + g.global_basis.x * 1.2 + Vector3.UP * 0.1, g.global_position + Vector3.UP * 1.2)
	if _want("order"):
		_w.order()
		await _look("order", Vector3(20, 0.1, 10), sky)
	if _want("forgot"):
		for i in 6:
			_w.write(ContextWindow.Kind.JUNK, tr("CYAN IS LOW"))
		var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
		e.position = Vector3(-33, 0.4, -46)
		add_child(e)
		await _secs(0.5)
		e.rotation.y = -PI * 0.5
		await _look("forgot", Vector3(-41, 0.1, -46), Vector3(-33, 1.6, -46))
	get_tree().quit()

func _cost(what: String, at: Vector3) -> void:
	_p.global_position = at
	_p.look_at(Vector3(0, at.y, 0))
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	await _secs(2.0)
	var ms: Array[float] = []
	for i in 90:
		await get_tree().process_frame
		ms.append(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
	ms.sort()
	print("GPU %s %.1f ms" % [what, ms[ms.size() / 2]])
