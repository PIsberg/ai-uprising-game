extends Node3D
## Windowed pictures of a target and its save (SaveState) in the real levels, through the player's
## own eyes: the save it comes with, the target saving, a corrupt save, the moment it is put back.
##   godot --path . res://tests/save_state_shot.tscn -- out=<dir> [levels=grok,neon] [only=home,saving] [lang=es]

var _out := "user://"
var _only := PackedStringArray()
var _levels := PackedStringArray(["grok"])
var _p: CharacterBody3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a.begins_with("lang="):
			TranslationServer.set_locale(a.substr(5))
	add_to_group("holds_events")
	_run.call_deferred()

func _wants(what: String) -> bool:
	return _only.is_empty() or _only.has(what)

func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _until(what: Callable, limit: float) -> void:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

## From `far` m off, on the side the way is free.
func _look_at(to: Vector3, far: float) -> void:
	var space := get_world_3d().direct_space_state
	var best := to + Vector3(0, 0, far)
	var free := -1.0
	for i in 16:
		var dir := Vector3(sin(TAU * i / 16.0), 0, cos(TAU * i / 16.0))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(to + Vector3.UP, to + Vector3.UP + dir * (far + 1.0), 1))
		var d: float = far + 1.0 if hit.is_empty() else to.distance_to(hit["position"])
		if d > free:
			free = d
			best = to + dir * minf(far, d - 0.6)
	best.y = maxf(0.02, to.y - 1.0)
	_p.global_position = best
	var off := to + Vector3.UP * 0.9 - (best + Vector3.UP * 1.6)
	_p.rotation.y = atan2(-off.x, -off.z)
	_p.head.rotation.x = atan2(off.y, Vector2(off.x, off.z).length())

func _shot(name_: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join("save_state_%s.png" % name_))
	print("saved ", name_)

func _run() -> void:
	seed(5)
	for id in _levels:
		GameState.current_level_path = "res://scenes/levels/level_%s.tscn" % id
		var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
		get_tree().root.add_child(lvl)
		await _secs(1.0)
		for t: Dictionary in LevelDefs.get_def(id)["tasks"]: # it may be a later stage
			if t["type"] == "assassinate" and t.has("after"):
				lvl._go_live(t)
		await _secs(1.5)
		_p = GameState.primary_player()
		_p.get_node("Damageable").invulnerable = true
		_p.set_physics_process(false)
		GameState.set_state(GameState.State.PLAYING)
		var r: SaveState = null
		for n in lvl.find_children("*", "Node3D", true, false):
			if n is SaveState:
				r = n
		for n in get_tree().get_nodes_in_group("enemy") + lvl.find_children("*", "EnemySpawner", true, false):
			if n != r.robot:
				n.queue_free()
		var e := r.robot
		await _until(func() -> bool: return r.save != null, 2.0)
		var home := r.save.global_position
		e.set_physics_process(false)
		e.global_position = home + Vector3(2.6, 0.0, 0.6)
		_look_at(home + Vector3(1.0, 0, 0), 7.0)
		await _secs(0.6)
		if _wants("home"):
			await _shot(id + "_home")
		e.set_physics_process(true)
		r._drop_save()
		e.global_position = home
		r._begin()
		var takes := SaveState._takes()
		_look_at(home, 6.0)
		await _until(func() -> bool: return r._t > takes * 0.55, 4.0)
		if _wants("saving"):
			await _shot(id + "_saving")
		r._finish(true)
		e.set_physics_process(false)
		e.global_position = home + Vector3(-2.6, 0.0, 0.6)
		await _secs(0.4)
		_look_at(home - Vector3(1.0, 0, 0), 7.0)
		if _wants("corrupt"):
			await _shot(id + "_corrupt")
		e.set_physics_process(true)
		e.hp.apply_damage(9999.0, _p)
		await _until(func() -> bool: return r._away > 0.0 and r._away < 0.3, 2.0)
		if _wants("gone"):
			await _shot(id + "_gone")
		await _until(func() -> bool: return r.times == 1 and r._dying < 0.5, 2.0)
		if _wants("back"):
			await _shot(id + "_back")
		preload("res://tests/level_ids.gd").unload(lvl)
		await _secs(0.5)
	print("RESULT PASS")
	get_tree().quit()
