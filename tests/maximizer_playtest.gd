extends Node
## How a PAPERCLIP MAXIMIZER does in the real levels when nobody stops it: it is put down
## where the event would put it, the player stands still and cannot be killed, and every
## 20 s this says what they weigh and have eaten. It fails if none came, or if they ate
## nothing for 20 s: then one is stuck on its way.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/maximizer_playtest.tscn
##     -- levels=gpt,claude,desert [seed=1]

const LevelIds := preload("res://tests/level_ids.gd")

var _ok := true

func _ready() -> void:
	var levels := "gpt,02,desert,grok".split(",")
	var with_seed := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			levels = a.substr(7).split(",")
		elif a.begins_with("seed="):
			with_seed = int(a.substr(5))
	for id in levels:
		seed(with_seed)
		await _one(id)
	print("RESULT ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _one(id: String) -> void:
	var path := "res://scenes/levels/level_%s.tscn" % id
	if not ResourceLoader.exists(path):
		print("%s: no such level" % id)
		_ok = false
		return
	GameState.current_level_path = path
	var lvl := (load(path) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(150)
	var p := GameState.primary_player() as Node3D
	(p.get_node("Damageable") as Damageable).invulnerable = true
	var robots := get_tree().get_nodes_in_group("enemy").size()
	var line := "%s, %d robots:" % [id, robots]
	var m: Maximizer = GameState._event_maximizer()
	if m == null:
		var at := GameState._event_point_near_player(16.0)
		var map := (p as Node3D).get_world_3d().navigation_map
		_ok = false
		print(line, " no floor for one here: asked at %s, floor at %s, player at %s, map round %d, regions %d, there already %s" % [at, NavigationServer3D.map_get_closest_point(map, at), p.global_position, NavigationServer3D.map_get_iteration_id(map), NavigationServer3D.map_get_regions(map).size(), get_tree().has_group("maximizer")])
	else:
		var ate := {"pickup": 0, "wreck": 0, "robot": 0, "player": 0, "floor": 0}
		var angry := [0]
		var count := func(o: Maximizer) -> void: o.ate.connect(func(w: String) -> void: ate[w] += 1)
		count.call(m)
		m.copied.connect(count)
		var hungry := false
		for k in 5:
			var before: int = ate.values().reduce(func(a: int, b: int) -> int: return a + b)
			for t in 39:
				await _frames(30)
				if angry[0] == 0 and get_tree().get_nodes_in_group("maximizer").any(func(o: Node) -> bool: return float(o.get("mass")) >= Maximizer.WANT_PLAYERS):
					angry[0] = k * 20 + t / 2
			var w := get_tree().get_nodes_in_group("maximizer").map(func(o: Node) -> String: return "%.1f" % o.get("mass"))
			if int(ate.values().reduce(func(a: int, b: int) -> int: return a + b)) == before:
				for o: Maximizer in get_tree().get_nodes_in_group("maximizer"):
					print("  stuck at %s, after %s, chew %.1f, flee %.1f, slow %.1f, long %.1f, speed %s, way %s, floor %s, skips %d" % [o.global_position, o.food, o._chew, o._flee, o._slow_t, o._long_t, o.velocity, o._path.slice(0, 3), o.is_on_floor(), o._skip.size()])
			hungry = hungry or int(ate.values().reduce(func(a: int, b: int) -> int: return a + b)) == before
			line += "  %d s [%s]" % [(k + 1) * 20, ", ".join(w)]
		print(line, "  after players from %d s, ate " % angry[0], ate)
		_ok = _ok and not hungry
	LevelIds.unload(lvl)
	await _frames(10)
	for g in ["maximizer", "clip_heap", "pickup"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(5)
