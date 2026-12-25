extends Node3D
## Windowed shots of the Crucible's merge (ModelMerge): the three kinds of weights on the floor, a
## robot on its way to them and bent down over them, one with three layers, what the player reads
## with all three, the mould empty and half full, and what is poured.
##   godot --path . res://tests/model_merge_shot.tscn -- out=<dir> [only=weights,...] [lang=es]

var _out := ""
var _only: PackedStringArray = []
var _player: CharacterBody3D
var _m: ModelMerge
var _lvl: Node3D
var _cam: Camera3D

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
	add_to_group("holds_events")
	_lvl = (load("res://scenes/levels/level_crucible.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	_player = GameState.primary_player() as CharacterBody3D
	(_player.get("hp") as Damageable).invulnerable = true
	_m = _lvl.get_node("ModelMerge")
	_cam = Camera3D.new()
	_cam.fov = 60
	add_child(_cam)
	await _for(1.5)
	for n in _lvl.find_children("*", "Node3D", true, false):
		if n is EnemySpawner:
			n.free()
	for n in get_tree().get_nodes_in_group("enemy"):
		n.queue_free()
	var yard := Vector3(-14, 0, -24) # the slag yard
	_stand(yard + Vector3(0, 0.1, 6.5), yard)
	await _for(0.4)
	_m.lay_down("mauler", 210.0, yard + Vector3(-2.6, 0, 0))
	_m.lay_down("gunner", 230.0, yard + Vector3(0, 0, -0.6))
	_m.lay_down("hunter", 72.0, yard + Vector3(2.6, 0, 0))
	await _for(0.7)
	await _save("weights")
	for w: ModelMerge.Weights in _m.lying.duplicate():
		if w.gift != "hull":
			_m._remove(w)
	var e := _robot("reaper", yard + Vector3(4.5, 0.1, -3))
	await _for(0.4)
	e.hear(_player.global_position, _player)
	await _until(func() -> bool: return e.driver == _m, 4.0)
	await _for(0.25)
	await _save("coming")
	await _until(func() -> bool: return not _m.lying.is_empty() and _m.lying[0].bend > 0.45, 6.0)
	await _save("bending")
	await _until(func() -> bool: return _m.lying.is_empty(), 4.0)
	await _for(0.2)
	await _save("merged")
	_m._put_on(e, "gun", "gunner")
	_m._put_on(e, "legs", "hunter")
	_m._swell(e, 1.21)
	e.driver = self
	await _for(0.3)
	await _save("three")
	e.queue_free()
	for k: String in ["mauler", "gunner", "hunter"]:
		_m.lay_down(k, 100.0, _player.global_position)
	await _for(0.5)
	await _save("mine")
	# The mould, from the floor of the hall and from the player's eyes.
	_hide_glass()
	_cam.make_current()
	_cam.look_at_from_position(Vector3(11, 3.0, 13), Vector3(0, 7.4, 0))
	_m.given.clear()
	_m._show_mould()
	await _for(0.5)
	await _save("mould_empty")
	for k: String in ["gunner", "mauler", "mauler", "hunter"]:
		_m.given.append({"gift": ModelMerge.gift_of(k), "from": k})
	_m._show_mould()
	await _for(3.5)
	await _save("mould")
	_show_glass()
	_cam.clear_current()
	_stand(Vector3(-15.5, 0.1, 15), Vector3(0, 7, 0))
	await _for(0.4)
	await _save("mould_seen")
	_stand(_m.out + Vector3(5, 0.1, 9), _m.out)
	_m._pour()
	await _until(func() -> bool: return get_tree().get_nodes_in_group("enemy").any(func(n: Node) -> bool: return n.get_node_or_null("Layers") != null), 5.0)
	await _for(0.5)
	await _save("soup")
	print("RESULT PASS")
	get_tree().quit()

## EnemyBase.driver: it stands for its picture.
func drive(e: EnemyBase, delta: float) -> void:
	e._decelerate()
	e._face_dir((_player.global_position - e.global_position).normalized(), delta)
	e.move_and_slide()

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	_lvl.add_child(e)
	return e

func _hide_glass() -> void:
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).offset = Vector2(99999, 0)

func _show_glass() -> void:
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).offset = Vector2.ZERO

func _stand(at: Vector3, to: Vector3) -> void:
	_player.global_position = at
	_player.velocity = Vector3.ZERO
	var d := to - at
	_player.rotation.y = atan2(-d.x, -d.z)
	var cam := _player.get_viewport().get_camera_3d()
	if cam and _player.is_ancestor_of(cam):
		var head := cam.get_parent() as Node3D
		head.rotation.x = clampf(atan2(d.y - 1.6, Vector2(d.x, d.z).length()), -0.6, 0.6)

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
