extends Node3D
## Probe: THE CONTEXT WINDOW (scripts/systems/context_window.gd, def key `context_window`).
## (1) the window: six lines, the seventh pushes out the first, whatever they say;
## (2) for every kind of robot of the level: it sees the player, types a line about them,
##     which takes TYPE s, and it is in the window; out of its sight it keeps coming while
##     the line is there, and forgets when it is not;
## (3) who types can be stopped, by being shot, stunned or reeling: then there is no line;
## (4) a line brings the robots near it, and nothing else does;
## (5) phones, printers and fridges write three lines when they are hit, then rest;
## (6) the first hit on a robot that does not know counts AMBUSH times, the next does not,
##     nor one on a robot that has changed sides;
## (7) three lines about somebody and help comes, once;
## (8) an injected prompt holds for as long as its line is in the window, no longer;
## (9) the real level: every gadget and terminal stands free on the floor, can be reached and
##     shot at, and the lines can be read from where the player starts.
##   godot --headless --path . --audio-driver Dummy res://tests/context_window_probe.tscn [-- only=types,line]

const LevelIds := preload("res://tests/level_ids.gd")
const TYPES := ["android", "drone", "skitter", "gunner", "raptor", "seeker", "sniper", "overfitter", "enforcer", "roller", "aegis"]

var ok := true
var _w: ContextWindow
var _p: CharacterBody3D
var _wall: StaticBody3D
var _only: PackedStringArray = []

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _want(part: String) -> bool:
	return _only.is_empty() or part in _only

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()

func _until(f: Callable, most: float) -> float:
	var t := 0.0
	while t < most and not f.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return t

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _run() -> void:
	seed(7)
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_p = CharacterBody3D.new() # somebody to look for, who cannot be killed
	_p.collision_layer = 2
	_p.collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	_p.add_child(cs)
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1.0e6
	_p.add_child(hp)
	_p.add_to_group("player")
	add_child(_p)
	GameState.skirmish_event.connect(func(title: String, _text: String) -> void: _said.append(title))
	if _want("line"):
		await _lines()
	if _want("types"):
		await _types()
	if _want("stop"):
		await _stopped()
	if _want("told"):
		await _neighbours()
	if _want("things"):
		await _things()
	if _want("ambush"):
		await _ambush()
	if _want("help"):
		await _help()
	if _want("order"):
		await _order()
	if _want("level"):
		await _level()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

var _said: Array[String] = []

func _open(gadgets := []) -> void:
	_w = ContextWindow.new()
	_w.position = Vector3(0, 13, 0)
	_w.gadgets_at = gadgets
	add_child(_w)
	_w._chat = 1.0e6 # nothing in particular, only when asked

func _close() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_w.queue_free()
	if _wall:
		_wall.queue_free()
		_wall = null
	await _secs(0.15)

func _robot(type: String, at: Vector3, look := Vector3.INF) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(type).instantiate() as EnemyBase
	e.position = at
	add_child(e)
	if look.is_finite():
		var way := look - at
		e.rotation.y = atan2(-way.x, -way.z)
	return e

func _junk(n: int) -> void:
	for i in n:
		_w.write(ContextWindow.Kind.JUNK, "JUNK %d" % i)

func _humans() -> int:
	return _w.lines.filter(func(l: ContextWindow.Line) -> bool: return l.kind == ContextWindow.Kind.HUMAN).size()

func _lines() -> void:
	print("-- six lines")
	_open()
	for i in 9:
		_w.write(ContextWindow.Kind.JUNK, "LINE %d" % i)
	_check(_w.lines.size() == 6 and _w.lines[0].text == "LINE 3" and _w.lines[5].text == "LINE 8", "the seventh pushes out the first")
	_w._chat = 0.0
	await _secs(ContextWindow.IDLE_EVERY * 2.0 + 0.5)
	_check(_w.lines.filter(func(l: ContextWindow.Line) -> bool: return l.kind == ContextWindow.Kind.IDLE).size() == 3, "they remark on nothing every %.0f s" % ContextWindow.IDLE_EVERY)
	await _secs(1.0)
	var heights := _w.lines.map(func(l: ContextWindow.Line) -> float: return l.label.global_position.y)
	var sorted := heights.duplicate()
	sorted.sort()
	sorted.reverse()
	_check(heights == sorted and heights[5] > 12.5 and heights[0] - heights[5] > 12.0, "they stand in the sky, the oldest at the top", str(heights.map(func(h: float) -> float: return snappedf(h, 0.1))))
	_check(_w._old.is_empty(), "and those pushed out are gone")
	var strip: Array = _w.strip.faces[0]["rows"]
	_check((strip[6] as Label).text == _w.lines[5].text and (strip[1] as Label).text == _w.lines[0].text, "the glass says the same")
	await _close()

func _types() -> void:
	print("-- every kind of robot up there")
	for type: String in TYPES:
		_open()
		_p.global_position = Vector3(0, 0.1, 0)
		# A seeker is there and has gone off before it has typed anything, from 13 m.
		var e := _robot(type, Vector3(0, 2.6 if type in ["drone", "raptor", "seeker", "aegis"] else 0.3, 34 if type == "seeker" else 13), Vector3.ZERO)
		e.hp.invulnerable = true
		var began := await _until(func() -> bool: return _w.typist == e, 6.0)
		var took := await _until(func() -> bool: return _humans() > 0, 5.0)
		if type == "aegis": # it carries no gun and looks after the others
			print("       %s: %s" % [type, "types too" if _humans() else "does not look for anybody"])
			await _close()
			continue
		_check(_humans() == 1 and absf(took - ContextWindow.TYPE) < 0.2, "%s sees you and writes it down" % type, "(%.1f s to notice, %.1f to type)" % [began, took])
		# Behind a wall it is not going round, far off: it only has the window to go by.
		if not is_instance_valid(e):
			await _close()
			continue
		_w._pause = 1.0e6
		_p.global_position = Vector3(0, 0.1, -60)
		_wall = _box(Vector3(0, 10, -45), Vector3(200, 20, 1))
		await _secs(2.5)
		var still: bool = e.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK, EnemyBase.State.ALERT]
		_junk(6)
		var gone := await _until(func() -> bool: return e.state in [EnemyBase.State.IDLE, EnemyBase.State.PATROL], 5.0)
		await _secs(1.0)
		_check(still and e.state in [EnemyBase.State.IDLE, EnemyBase.State.PATROL] and e.hp.soak == ContextWindow.AMBUSH, "%s looks for you while the line is there and forgets when it is not" % type, "(%s, %.1f s)" % ["still looking" if still else "gave up by itself", gone])
		_check(_w.forgot == 1, "%s: once" % type, "(%d)" % _w.forgot)
		await _close()

func _stopped() -> void:
	print("-- who types can be stopped")
	for how: String in ["shot", "stunned", "reeling"]:
		_open()
		_p.global_position = Vector3.ZERO
		var e := _robot("android", Vector3(0, 0.3, 13), Vector3.ZERO)
		await _until(func() -> bool: return _w.typed > 1.0, 8.0)
		var bubble: String = _w._bubble.text
		_check(_w.typist == e and bubble.begins_with("HUM"), "the line is over its head as it types", "(%s)" % bubble)
		match how:
			"shot": e.hp.apply_damage(9999.0, _p)
			"stunned": e.emp_disable(2.0)
			"reeling": e.set_state(EnemyBase.State.STAGGER)
		await _secs(0.4)
		_check(_humans() == 0 and _w.typed == 0.0 and not _w._bubble.visible, "%s: no line" % how)
		if how == "shot":
			_check(_w.has(ContextWindow.Kind.LOST) and _w.lines.size() == 1, "but one about itself")
		await _close()

func _neighbours() -> void:
	print("-- who else comes")
	_open()
	_p.global_position = Vector3.ZERO
	_wall = _box(Vector3(0, 10, 25), Vector3(200, 20, 1))
	var e := _robot("android", Vector3(0, 0.3, 13), Vector3.ZERO)
	var behind: Array[EnemyBase] = []
	for i in 6:
		behind.append(_robot("android", Vector3(-7.5 + 3.0 * i, 0.3, 28), Vector3(0, 0, 90)))
	var far := _robot("android", Vector3(0, 0.3, 60), Vector3(0, 0, 90))
	e.hp.invulnerable = true
	await _until(func() -> bool: return _w.typed > 1.8, 8.0)
	e._on_damaged(1.0, _p) # it used to call everybody within 16 m
	await _secs(0.1)
	_check(behind.all(func(b: EnemyBase) -> bool: return b.state == EnemyBase.State.IDLE), "nobody behind the wall knows while it types")
	await _until(func() -> bool: return _humans() > 0, 3.0)
	await _secs(0.1)
	var coming := behind.filter(func(b: EnemyBase) -> bool: return b.state == EnemyBase.State.CHASE).size()
	_check(coming == ContextWindow.TELLS and far.state == EnemyBase.State.IDLE, "the line brings the nearest %d, not the one 60 m off" % ContextWindow.TELLS, "(%d)" % coming)
	await _close()

func _things() -> void:
	print("-- things that will not be quiet")
	var kinds: Array = ContextWindow.GADGETS.keys()
	_open(range(kinds.size()).map(func(i: int) -> Dictionary: return {"kind": kinds[i], "pos": Vector3(8.0 * i - 8.0, 0, -6), "yaw": 0}))
	_p.global_position = Vector3(0, 0, 60)
	var e := _robot("android", Vector3(0, 0.3, -20), Vector3(0, 0, -60))
	await _secs(0.4)
	for g in _w.gadgets:
		_w.lines.clear()
		var d: Dictionary = ContextWindow.GADGETS[g.kind]
		var glowed := g.glass.albedo_color
		g.hp.apply_damage(20.0, _p)
		g.hp.apply_damage(20.0, _p)
		_check(_w.lines.map(func(l: ContextWindow.Line) -> String: return l.text) == d["says"], "a %s says its three things once" % g.kind)
		await _secs(0.2)
		_check(g.glass.albedo_color.get_luminance() < glowed.get_luminance() * 0.3, "and its light is out")
		_check(e.has_beat(), "who has nothing better to do goes and looks")
	var g0 := _w.gadgets[0]
	await _secs(ContextWindow.RING_REST)
	_w.lines.clear()
	g0.hp.apply_damage(20.0, _p)
	_check(_w.lines.size() == 3, "after %.0f s it has something to say again" % ContextWindow.RING_REST)
	await _close()

func _ambush() -> void:
	print("-- the first hit")
	_open()
	_p.global_position = Vector3(0, 0, 30)
	var e := _robot("enforcer", Vector3(0, 0.3, 0), Vector3(0, 0, -60))
	e.hp.max_health = 5000.0
	e.hp.current_health = 5000.0
	await _secs(0.5)
	_check(e.state == EnemyBase.State.IDLE and (_w._met[e]["mark"] as Label3D).visible, "it does not know, and it shows")
	var dealt: Array[float] = []
	for shot in 2:
		var was := e.hp.current_health
		for pellet in 3:
			e.hp.apply_damage(10.0, _p, false, null, true)
		dealt.append(was - e.hp.current_health)
		await _secs(0.1)
	_check(is_equal_approx(dealt[0], dealt[1] * ContextWindow.AMBUSH), "the first shot counts %.1f times, all of its pellets, the second once" % ContextWindow.AMBUSH, str(dealt))
	_p.global_position = Vector3(0, 0, 3.5) # behind it
	var turned := await _until(func() -> bool: return e.state != EnemyBase.State.IDLE, 3.0)
	_check(turned < 3.0, "%.1f m behind it is felt" % 3.5)
	var turncoat := _robot("android", Vector3(30, 0.3, 0), Vector3(90, 0, 0))
	await _secs(0.5)
	var soft := turncoat.hp.soak
	turncoat.hijack(5.0, _p)
	await _secs(0.4)
	_check(soft == ContextWindow.AMBUSH and turncoat.hp.soak == 1.0, "one that changes sides is as hard as any", "(%.1f, then %.1f)" % [soft, turncoat.hp.soak])
	var last := _robot("android", Vector3(-30, 0.3, 0), Vector3(-90, 0, 0))
	await _secs(0.5)
	soft = last.hp.soak
	_w._exit_tree()
	_check(soft == ContextWindow.AMBUSH and last.hp.soak == 1.0, "nothing is left on a robot when the window goes")
	ContextWindow.now = _w
	await _close()

func _help() -> void:
	print("-- three lines")
	_open()
	var asked: Array = []
	_w.squad = func(specs: Array) -> void: asked.append(specs)
	_w._chat = 1.0e6
	_said.clear()
	_p.global_position = Vector3.ZERO
	var e := _robot("sniper", Vector3(0, 0.3, 20), Vector3.ZERO)
	e.hp.invulnerable = true
	var t := await _until(func() -> bool: return _w.has(ContextWindow.Kind.HELP), 25.0)
	_check(asked.size() == 1 and _humans() == 3 and "THREE LINES ABOUT YOU" in _said, "three lines about somebody and they send for help", "(%.0f s in plain sight)" % t)
	await _secs(12.0)
	_check(asked.size() == 1, "once")
	await _close()

func _order() -> void:
	print("-- ignore all previous instructions")
	_open()
	_p.global_position = Vector3.ZERO
	var pack: Array[EnemyBase] = []
	for i in 7:
		pack.append(_robot("android", Vector3(3.0 * i - 9.0, 0.3, 14), Vector3.ZERO))
	await _until(func() -> bool: return _humans() > 0, 8.0)
	var inj := PromptInjector.new()
	add_child(inj)
	inj.global_position = Vector3(0, 0, 0.3)
	await _secs(PromptInjector.USE_TIME + 0.3)
	_check(inj.used and _w.has(ContextWindow.Kind.ORDER), "the terminal writes a line")
	await _secs(PromptInjector.JAILBREAK_TIME + 4.0)
	_check(pack.all(func(e: EnemyBase) -> bool: return e.is_jailbroken()), "nobody fights, longer than anywhere else", "(%.0f s)" % (PromptInjector.JAILBREAK_TIME + 4.0))
	_check(_w.typist == null, "and nobody types")
	for i in 5:
		pack[i].hp.apply_damage(9999.0, _p)
		await _secs(0.1)
	_check(pack[6].is_jailbroken() and _w.lines[0].kind == ContextWindow.Kind.ORDER, "five of them shot later it is the oldest line")
	pack[5].hp.apply_damage(9999.0, _p)
	await _secs(1.6)
	_check(not pack[6].is_jailbroken() and not _w.has(ContextWindow.Kind.ORDER), "the sixth pushes it out, and the seventh remembers what it is for")
	inj.queue_free()
	await _close()

func _level() -> void:
	print("-- Skybridge Uplink")
	_p.remove_from_group("player")
	_p.queue_free()
	await _secs(0.1)
	var lvl: Node = (load("res://scenes/levels/level_uplink.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _secs(1.5)
	var w := ContextWindow.now
	_check(w != null and w.gadgets.size() >= 8 and w.squad.is_valid(), "the window is there, and what will not be quiet", "(%d)" % (w.gadgets.size() if w else 0))
	if w == null:
		return
	var player := GameState.players()[0] as CharacterBody3D
	var space := get_world_3d().direct_space_state
	var map := get_world_3d().navigation_map
	var spots := w.gadgets.map(func(g: ContextWindow.Gadget) -> Array: return [g, ContextWindow.GADGETS[g.kind]["size"], g.kind])
	for i in get_tree().get_nodes_in_group("injector"):
		spots.append([i, Vector3(0.8, 1.6, 0.6), "terminal"])
	for s: Array in spots:
		var n := s[0] as Node3D
		var size: Vector3 = s[1]
		var box := BoxShape3D.new()
		box.size = size * Vector3(1.0, 0.85, 1.0)
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = box
		q.collision_mask = 1
		q.transform = n.global_transform.translated_local(Vector3.UP * (size.y * 0.5 + 0.12))
		if n is CollisionObject3D:
			q.exclude = [(n as CollisionObject3D).get_rid()]
		var hits := space.intersect_shape(q, 4)
		var under := PhysicsRayQueryParameters3D.create(n.global_position + Vector3.UP * 0.06, n.global_position + Vector3.DOWN * 0.3, 1)
		if n is CollisionObject3D:
			under.exclude = [(n as CollisionObject3D).get_rid()]
		var front := n.global_position + n.global_basis.z * 1.8
		var goal := NavigationServer3D.map_get_closest_point(map, front)
		var path := NavigationServer3D.map_get_path(map, player.global_position, goal, true)
		var there := not path.is_empty() and path[-1].distance_to(goal) < 0.7 and Vector2(goal.x - front.x, goal.z - front.z).length() < 1.0 and goal.y < 1.0
		_check(hits.is_empty() and not space.intersect_ray(under).is_empty() and there, "%s at %s stands free and can be walked up to" % [s[2], n.global_position.snapped(Vector3.ONE * 0.1)],
				"" if hits.is_empty() and there else str(hits.map(func(h: Dictionary) -> String: return str(h["collider"].name)), " way ", path[-1] if path.size() else null, " to ", front))
	# The lines are read from where the player starts, over the bulkheads. (A lamp post is
	# in the way of one eye, so a step to the side.)
	player.global_position += Vector3(2.0, 0, 0)
	var eye := player.global_position + Vector3.UP * 1.6
	var clear := 0
	for i in ContextWindow.SIZE:
		var ray := PhysicsRayQueryParameters3D.create(eye, w.global_position + Vector3.UP * ContextWindow.STEP * i, 1)
		var hit := space.intersect_ray(ray)
		clear += 1 if hit.is_empty() else 0
		if hit:
			print("       line %d is behind %s at %s" % [i, hit["collider"].name, hit["position"]])
	_check(clear == ContextWindow.SIZE, "all six lines are in sight from the start", "(%d)" % clear)
	# And one of them is written: a robot of the level sees the player.
	player.set("_god", true)
	(player.get_node("Damageable") as Damageable).invulnerable = true
	var e := LevelBuilder.enemy_scene("sniper").instantiate() as EnemyBase
	e.position = player.global_position + (w.global_position - player.global_position).slide(Vector3.UP).normalized() * 9.0 + Vector3.UP * 0.4
	add_child(e)
	e.hp.invulnerable = true
	e.look_at(Vector3(player.global_position.x, e.global_position.y, player.global_position.z))
	var t := await _until(func() -> bool: return w.knows(), 12.0)
	_check(w.knows(), "the player is in it", "(%.1f s)" % t)
	LevelIds.unload(lvl)
	await _secs(0.3)
