extends Node3D
## TROLLEY PROBLEM in real levels: how often there is room for the rails where a player may
## be, how long the search for them takes at worst, and what the three cases do there to a
## player who never touches the lever, one who always throws it, and one who drifts and
## stands on the plate. Fails if fewer than half of the levels have room in 15 % of places,
## if the search takes over 25 ms more than twice in a level, or if a robot stays tied.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/trolley_playtest.tscn -- levels=gpt,desert

const LevelIds := preload("res://tests/level_ids.gd")

var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "mistral", "neon", "assembly", "titan", "archon"]
var _fails: Array[String] = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			_levels = a.substr(7).split(",")
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	seed(11)
	var roomy := 0
	for id in _levels:
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		GameState.set_state(GameState.State.PLAYING)
		GameState.difficulty = 1
		await _frames(30)
		var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
		p.set_physics_process(false)
		var hp := p.get("hp") as Damageable
		hp.max_health = 1.0e6
		hp.current_health = 1.0e6
		for e in get_tree().get_nodes_in_group("enemy"):
			e.queue_free()
		await _frames(3)
		var world := p.get_world_3d()
		var places: Array[Vector3] = []
		var worst := 0
		var slow := 0
		var steep := 0.0
		for k in 60:
			var nav := NavigationServer3D.map_get_random_point(world.navigation_map, 1, true)
			var hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(nav + Vector3.UP * 0.5, nav + Vector3.DOWN * 2.0, 1))
			if hit.is_empty():
				continue
			var t0 := Time.get_ticks_usec()
			var w := TrolleyProblem.find(world, hit["position"])
			var cost := Time.get_ticks_usec() - t0
			worst = maxi(worst, cost)
			slow += int(cost > 25000)
			if not w.is_empty():
				places.append(hit["position"])
				for x in range(0, 34, 2):
					var y := FloorRoom.floor_at(world, w["from"] + w["along"] * float(x), 1.0)
					steep = maxf(steep, absf(y - (w["from"] as Vector3).y))
		roomy += int(places.size() >= 9)
		print("%s: room in %d of 60 places, search at worst %.1f ms, floor off by %.2f m at most" % [id, places.size(), worst / 1000.0, steep])
		if slow > 2: # one may be the machine's: it goes by the wall clock
			_fails.append("%s: the search takes %.0f ms" % [id, worst / 1000.0])
		if not places.is_empty():
			for how: String in ["never", "always", "drifts"]:
				await _play(p, hp, places.pick_random(), how)
		LevelIds.unload(lvl)
		await _frames(3)
	if roomy * 2 < _levels.size():
		_fails.append("only %d of %d levels have room" % [roomy, _levels.size()])
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _play(p: CharacterBody3D, hp: Damageable, at: Vector3, how: String) -> void:
	p.global_position = at + Vector3.UP * 0.2
	p.force_update_transform()
	await _frames(2)
	var t: TrolleyProblem = null
	for k in 6: # it looks in 16 directions, others each time
		t = GameState._event_trolley()
		if t:
			break
		await _frames(2)
	if t == null:
		_fails.append("no rails where there was room")
		return
	var left: Array[String] = []
	t.passed.connect(func(n: int, _side: bool, _d: bool) -> void:
		var live := [0, 0]
		for h in t._held:
			var x: Variant = h["node"]
			if is_instance_valid(x) and not (x as Node).is_queued_for_deletion() and (not x is EnemyBase or (x as EnemyBase).hp.current_health > 0.0):
				live[int(h["side"])] += 1
				if x is EnemyBase and (x as EnemyBase).driver != null:
					_fails.append("a robot stays tied")
		left.append("%d: %d+%d" % [n, live[0], live[1]]))
	hp.current_health = hp.max_health
	var hurt := 0.0
	var by := {}
	var tally := func(amount: float, source: Node) -> void:
		var who: String = str(source._kill_label()) if is_instance_valid(source) and source.has_method("_kill_label") else str(source)
		if is_instance_valid(source) and source is EnemyBase and (source as EnemyBase).driver == t:
			_fails.append("a tied robot hurts the player")
		by[who] = by.get(who, 0.0) + roundf(amount)
	hp.damaged.connect(tally)
	var thrown := 0
	var ticks := 0
	while is_instance_valid(t) and ticks < 60 * 90:
		await get_tree().physics_frame
		ticks += 1
		if not is_instance_valid(t):
			break
		if how == "always" and t.ph == TrolleyProblem.Ph.RUN and not t.points and t.case_no < 3:
			t.throw_points()
		elif how == "drifts" and t.case_no < 3 and t._through[0] and not t._through[1] and thrown < t.case_no:
			thrown = t.case_no
			t.throw_points()
		elif how == "drifts" and t.case_no == 3 and t.ph <= TrolleyProblem.Ph.RUN:
			p.global_position = t.at(TrolleyProblem.STAND, TrolleyProblem.APART + (2.4 if t.front > 18.0 else 0.0), 0.1)
			if t.front > 20.0 and t.front < 21.0:
				hurt = hp.max_health - hp.current_health
	hp.damaged.disconnect(tally)
	print("  %-7s left %s, %.0f s, %s" % [how, left, ticks / 60.0, ("hurt %.0f before it came, " % hurt if how == "drifts" else "") + str(by)])
	if left.size() != 3:
		_fails.append("%s: only %d cases" % [how, left.size()])
	for g in ["enemy", "pickup"]:
		for e in get_tree().get_nodes_in_group(g):
			e.queue_free()
	await _frames(3)
