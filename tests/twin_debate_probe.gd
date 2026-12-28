extends Node3D
## TwinDebate: THE ADVOCATE and THE CRITIC, and the beam they swing.
##   one bar for both, with the names on it
##   they lay a ring round the player where the floor is clear and nowhere else
##   a player who stands still in it is burnt once a pass; one who jumps the amber
##     beam and ducks the red one, on real feet through Input, is not burnt at all;
##     behind a wall the beam does not reach
##   after the last pass they stand spent; an EMP on either end stops a swing
##   closing it before either came back is the HUNG JURY
## Then GEMINI: it goes live when the purge is survived, in a yard with room for the
## widest ring, and the way out opens when it is closed.
##   godot --headless --path . --audio-driver Dummy res://tests/twin_debate_probe.tscn

var _fails: Array[String] = []
var _p: CharacterBody3D
var _burns := 0
var _dodge := false          ## the bot reads the beam and answers it
var _debate: TwinDebate = null
var _held := 0.0

func _check(ok: bool, what: String, detail: String = "") -> void:
	print(("  ok   " if ok else "  FAIL ") + what + " " + detail)
	if not ok:
		_fails.append(what + " " + detail)

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(f: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not f.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

## The bot: it looks at nothing but how far off the beam is and what colour it has.
func _physics_process(delta: float) -> void:
	Engine.time_scale = 1.0 # no hit-stop in here
	_held = maxf(0.0, _held - delta)
	if _held <= 0.0:
		Input.action_release("jump")
	if not _dodge or not is_instance_valid(_debate) or _debate.beat != TwinDebate.Beat.SWING:
		Input.action_release("crouch")
		return
	var due := _debate.ahead_of(_p.global_position) / _debate.spin()
	var passed := (PI / _debate.spin()) - due
	var duck := _debate.script_now()[mini(_debate.verse, _debate.script_now().length() - 1)] == "D"
	if duck and (due < 0.5 or passed < 0.25):
		Input.action_press("crouch")
	else:
		Input.action_release("crouch")
	if not duck and due < 0.28 and _p.is_on_floor() and _held <= 0.0:
		Input.action_press("jump")
		_held = 0.1

## Could an event come now, were this an ordinary level? One without a name has none at all, and the
## stage would not be what holds them off.
func _events_open() -> bool:
	var was := GameState.current_level_path
	GameState.current_level_path = "res://scenes/levels/level_gpt.tscn"
	var open := GameState._events_allowed_here()
	GameState.current_level_path = was
	return open

func _box(pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	body.global_position = pos
	return body

func _hook(p: CharacterBody3D) -> void:
	var hp := p.get_node("Damageable") as Damageable
	hp.max_health = 1.0e6
	hp.current_health = 1.0e6
	hp.damaged.connect(func(_a: float, src: Node) -> void:
		if src is TwinDebate:
			_burns += 1)

func _swing_starts() -> bool:
	return await _until(func() -> bool: return _debate.beat == TwinDebate.Beat.SWING, 40.0)

func _swing_ends() -> bool:
	return await _until(func() -> bool: return _debate.beat != TwinDebate.Beat.SWING, 40.0)

func _run() -> void:
	seed(9)
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(0, -0.5, 0), Vector3(120, 1, 120))
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-30, 0, -30), Vector3(-30, 0, 30), Vector3(30, 0, 30), Vector3(30, 0, -30)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = nm
	add_child(region)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_p.global_position = Vector3(0, 0.1, 8)
	_hook(_p)
	await _ticks(10)
	var bosses := []
	GameState.boss_spawned.connect(func(b: Node) -> void: bosses.append(b))
	var jury := [0]
	GameState.hung_jury.connect(func() -> void: jury[0] += 1)

	print("[the two of them]")
	_debate = TwinDebate.new()
	var war := LevelBuilder.enemy_scene("warbot")
	_debate.scenes = [war, war]
	_debate.spots.assign([Vector3(-6, 0, -8), Vector3(6, 0, -8)])
	add_child(_debate)
	_check(await _until(func() -> bool: return not bosses.is_empty(), 5.0) and bosses[0] == _debate, "they announce themselves as one")
	await _ticks(5)
	var sum := _debate.robots[0].hp.max_health + _debate.robots[1].hp.max_health
	_check(is_equal_approx(_debate.hp.max_health, sum) and is_equal_approx(_debate.hp.current_health, sum), "one bar holds both", "(%.0f of %.0f)" % [_debate.hp.current_health, sum])
	_check(not _events_open(), "no skirmish event walks in on them")
	_check(_debate.robots[0]._kill_label() == "THE ADVOCATE" and _debate.robots[1]._kill_label() == "THE CRITIC", "each has its name")

	print("[standing still in it]")
	_check(await _swing_starts(), "they swing")
	var c := _debate.centre
	_check(_p.global_position.distance_to(c) < _debate.radius and _p.global_position.distance_to(c) > 1.5, "round the player, not over their head", "(%.1f m off the middle of a %.1f m ring)" % [_p.global_position.distance_to(c), _debate.radius])
	_burns = 0
	var said := _debate.script_now()
	_check(await _swing_ends(), "the swing ends")
	_check(_burns == said.length(), "somebody standing in it is burnt once a pass", "(%d in %s)" % [_burns, said])
	_check(_debate.beat == TwinDebate.Beat.SPENT, "and then they are spent")
	var stood := [_debate.robots[0].global_position, _debate.robots[1].global_position]
	await _ticks(int(TwinDebate.SPENT_FOR * 60.0) - 30)
	var moved := maxf(_debate.robots[0].global_position.distance_to(stood[0]), _debate.robots[1].global_position.distance_to(stood[1]))
	_check(moved < 0.5 and not _debate.hot(), "standing where they stopped, the beam cold", "(%.2f m)" % moved)

	print("[answering it]")
	_dodge = true
	for n in 3:
		_check(await _swing_starts(), "swing %d" % (n + 2))
		_burns = 0
		said = _debate.script_now()
		await _swing_ends()
		_check(_burns == 0 and _debate.verse >= said.length(), "jumped and ducked all of it", "(%d burns in %s)" % [_burns, said])
	_dodge = false

	print("[stopped]")
	_check(await _swing_starts(), "one more")
	await _ticks(20)
	_debate.robots[0].emp_disable(2.0)
	await _ticks(3)
	_check(_debate.beat == TwinDebate.Beat.TALK and not _debate.hot() and _debate.robots[1].driver == null, "an EMP on one end stops it")

	print("[no room]")
	_check(_debate._find_ring(Vector3(0, 0, 0), Vector3(0, 0, -5)), "there is a ring to lay in the open")
	var pen := [_box(Vector3(0, 1, 3), Vector3(8, 2, 0.4)), _box(Vector3(0, 1, -3), Vector3(8, 2, 0.4)), _box(Vector3(4, 1, 0), Vector3(0.4, 2, 6)), _box(Vector3(-4, 1, 0), Vector3(0.4, 2, 6))]
	await _ticks(2)
	_check(not _debate._find_ring(Vector3(0, 0, 0), Vector3(0, 0, -5)), "and none between four walls")
	for w in pen:
		w.queue_free()
	await _ticks(2)

	print("[behind something]")
	_debate.centre = Vector3.ZERO
	_debate._high = TwinDebate.KNEE
	_debate._at = [Vector3(-8, 0, 0), Vector3(8, 0, 0)]
	_p.set_physics_process(false)
	_p.global_position = Vector3.ZERO
	_check(_debate.touches(_p), "the beam goes through somebody on its line")
	var w1 := _box(Vector3(-2, 1, 0), Vector3(0.4, 2, 2))
	await _ticks(1)
	_debate._at = [Vector3(-8, 0, 0), Vector3(8, 0, 0)]
	_check(_debate.touches(_p), "one wall leaves the other end's half of it")
	var w2 := _box(Vector3(2, 1, 0), Vector3(0.4, 2, 2))
	await _ticks(1)
	_debate._at = [Vector3(-8, 0, 0), Vector3(8, 0, 0)]
	_debate._high = TwinDebate.KNEE
	_check(not _debate.touches(_p), "two walls shut it out")
	w1.queue_free()
	w2.queue_free()
	_p.set_physics_process(true)

	print("[closed]")
	await _ticks(5)
	_debate.robots[0].hp.apply_damage(9999.0, _p)
	await _ticks(3)
	_check(_debate.state == Entangled.Is.HALF and _debate.hp.current_health > 0.0 and _debate.hp.current_health <= _debate.robots[1].hp.max_health, "with one down the bar is the other's", "(%.0f)" % _debate.hp.current_health)
	_debate.robots[1].hp.apply_damage(9999.0, _p)
	await _ticks(2)
	_check(_debate.state == Entangled.Is.GONE and not _debate.hp.is_alive(), "with both down it is empty")
	_check(jury[0] == 1, "neither came back: HUNG JURY")
	_check(_events_open(), "and the events may come again")
	_debate.queue_free()
	_p.queue_free()
	region.queue_free()
	await _ticks(60)
	await _gemini()

	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _gemini() -> void:
	print("[gemini]")
	const LevelIds := preload("res://tests/level_ids.gd")
	var lvl: Node = (load("res://scenes/levels/level_gemini.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _ticks(30)
	_p = get_tree().get_first_node_in_group("player")
	_hook(_p)
	_p.set_physics_process(false) # held where the probe puts it
	var pairs := get_tree().get_nodes_in_group("entangled")
	_check(pairs.size() == 2, "two pairs wait in the level", "(%d)" % pairs.size())
	var map := get_viewport().world_3d.navigation_map
	for q: Entangled in pairs:
		for at in q.spots:
			var on := NavigationServer3D.map_get_closest_point(map, at)
			_check(Vector2(on.x - at.x, on.z - at.z).length() < 0.4 and absf(on.y - at.y) < 0.6, "one stands on open floor", str(at))
	_check(get_tree().get_first_node_in_group("entangled") != null and not GameState.is_task_done("debate"), "the debate is on the checklist, staged")
	GameState.complete_task("shards")
	await _ticks(5)
	var debates := func() -> Array: return get_tree().get_nodes_in_group("entangled").filter(func(n: Node) -> bool: return n is TwinDebate)
	_check(debates.call().is_empty(), "the shards alone do not open it")
	GameState.complete_task("survive")
	await _ticks(5)
	_check(debates.call().size() == 1, "surviving the purge does")
	_debate = debates.call()[0]
	_p.global_position = (_debate.spots[0] + _debate.spots[1]) * 0.5 + Vector3(0, 0, 3)
	_check(await _until(func() -> bool: return _debate.alive(0) and _debate.alive(1), 6.0), "both are there")
	var yard := _debate._find_ring(NavigationServer3D.map_get_closest_point(map, _p.global_position), _p.global_position)
	_check(yard and _debate.radius == TwinDebate.RINGS[0], "the yard has room for the widest ring", "(%.1f m)" % _debate.radius)
	var walls := get_tree().get_nodes_in_group("breachable").filter(func(n: Node) -> bool: return n is FirewallBarrier and "debate" in (n as FirewallBarrier).opens_on)
	_check(walls.size() == 1 and not (walls[0] as FirewallBarrier).is_open, "the way out is shut")
	_debate.robots[0].hp.apply_damage(9999.0, _p)
	await _ticks(2)
	_debate.robots[1].hp.apply_damage(9999.0, _p)
	await _ticks(10)
	_check(GameState.is_task_done("debate"), "closing it is the task")
	_check(walls.size() == 1 and (walls[0] as FirewallBarrier).is_open, "and opens the way out")
	await LevelIds.unload(lvl)
