extends Node3D
## Windowed: TRANSFER LEARNING as the player sees it, the map and any level by any rule it takes.
##   godot --path . res://tests/transfer_shot.tscn -- out=<dir> [only=map,debrief,gemini_dark,...]
## map            the intel of a cleared sector, a rule picked, some already beaten
## debrief        the end of such a replay
## <level>_<rule> 16 m from the robots nearest to the start, while the rule does what it does

var _dir := ""
var _only: PackedStringArray = []
var _ended := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_dir = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _want(n: String) -> bool:
	return _only.is_empty() or n in _only

func _run() -> void:
	if _want("map"):
		await _map()
	for id: String in RuleBook.TAKES:
		for kind: String in RuleBook.takes(id):
			if _want("%s_%s" % [id, kind]):
				await _level(id, kind)
	get_tree().quit()

func _map() -> void:
	GameState.clear_save()
	GameState.max_level_reached = 14
	GameState.level_transfers = {"01": ["eye", "beat"], "gemini": ["dark"], "uplink": ["eye", "cold", "beat", "dark"], "mistral": ["light"]}
	var layer := CanvasLayer.new()
	add_child(layer)
	var map: Control = (load("res://scenes/ui/campaign_map.tscn") as PackedScene).instantiate()
	layer.add_child(map)
	map.set_anchors_preset(Control.PRESET_FULL_RECT)
	await _wait(0.5)
	map.call("_relayout")
	map.set("_sel", 2)
	map.call("_set_intel", 2)
	map.call("_pick_rule", "cold")
	await _wait(0.5)
	await _shot("map")
	layer.queue_free()
	GameState.level_transfers = {}

func _level(id: String, kind: String) -> void:
	GameState.transfer = {"level": id, "rule": kind, "score": 0}
	var path := "res://scenes/levels/level_%s.tscn" % id
	GameState.current_level_path = path
	var lvl := (load(path) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(40)
	var pl := GameState.primary_player() as CharacterBody3D
	(pl.get_node("Damageable") as Damageable).invulnerable = true
	var map := pl.get_world_3d().navigation_map
	var best := PackedVector3Array()
	var way := 1.0e6
	var goal: Node3D = null
	for e: Node3D in get_tree().get_nodes_in_group("enemy"):
		var road := NavigationServer3D.map_get_path(map, pl.global_position, e.global_position, true)
		var far := 0.0
		for i in road.size() - 1:
			far += road[i].distance_to(road[i + 1])
		if far > 8.0 and far < way:
			way = far
			best = road
			goal = e
	if goal != null:
		var left := way - 16.0
		var at := best[0]
		for i in best.size() - 1:
			var leg := best[i].distance_to(best[i + 1])
			at = best[i].lerp(best[i + 1], clampf(left / maxf(leg, 0.01), 0.0, 1.0))
			left -= leg
			if left <= 0.0:
				break
		_stand(pl, at + Vector3.UP * 0.1, goal.global_position + Vector3.UP * 1.2)
	match kind:
		"eye":
			await _until(func() -> bool: return AttentionHead.now.looking(), 60.0)
			await _wait(1.2)
		"cold":
			await _until(func() -> bool: return ColdFront.now.phase == ColdFront.Phase.BLOW and ColdFront.now.along(pl.global_position) - ColdFront.now.edge < 14.0, 60.0)
		"beat":
			await _wait(4.0)
		"dark":
			await _wait(3.0)
			EchoSight.now.ping(pl)
			await _wait(0.9)
		"light":
			await _wait(4.0)
	await _shot("%s_%s" % [id, kind])
	if _want("debrief") and not _ended:
		_ended = true
		GameState.stat_shots = 100
		GameState.stat_hits = 62
		GameState.on_level_complete()
		await _wait(1.5)
		await _shot("debrief")
	GameState.transfer = {}
	lvl.queue_free()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _frames(6)

func _stand(pl: CharacterBody3D, at: Vector3, to: Vector3) -> void:
	pl.global_position = at
	pl.velocity = Vector3.ZERO
	var d := to - (at + Vector3.UP * 1.6)
	pl.rotation.y = atan2(-d.x, -d.z)
	var head := pl.get_node_or_null("Head") as Node3D
	if head:
		head.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout

func _until(f: Callable, most: float) -> void:
	var t := 0.0
	while not f.call() and t < most:
		await get_tree().process_frame
		t += get_process_delta_time()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("SAVED ", n)
