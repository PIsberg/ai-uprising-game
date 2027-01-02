extends Node3D
## Probe: DayShift, the robots of Sector 45 that never got the 03:14 order.
## work: they do it, hurt nobody and are nobody's target · horn: a loudspeaker begins when a shot
## at it is possible, not before, counts, and the order travels: near ones hear first, who is out
## of its reach never does, and shot down on its last word it reaches no further · kept: shot
## down in time nobody hears, and it pays · hurt: a scratch is
## forgiven, more is not · help: they go for a robot that goes for the player, twice, go back to
## work, and it is no HIJACK charge · bye: once the gate is open they stand by the exit · level:
## the real one: everybody on the floor, in reach of one loudspeaker, and each can be seen and hit.
##   godot --headless --path . --audio-driver Dummy res://tests/day_shift_probe.tscn [-- only=horn,help]

const PLAYER := preload("res://scenes/player/player.tscn")
const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []
var player: CharacterBody3D
var said: Array = []

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	GameState.environmental_kill.connect(func(kind: String, _at: Vector3) -> void: said.append(kind))
	# Robots on foot need a navmesh to walk at all.
	var region := NavigationRegion3D.new()
	region.navigation_mesh = NavigationMesh.new()
	region.navigation_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	region.navigation_mesh.cell_size = 0.25
	region.navigation_mesh.cell_height = 0.25
	add_child(region)
	_box(Vector3(0, -0.5, 0), Vector3(160, 1, 160)).reparent(region)
	region.bake_navigation_mesh(false)
	for i in 300:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_path(region.get_navigation_map(), Vector3.ZERO, Vector3(9, 0, 9), true).size() > 1:
			break
	player = PLAYER.instantiate()
	add_child(player)
	(player.get("hp") as Damageable).floor_health = 40.0
	for part: String in ["work", "horn", "kept", "hurt", "help", "bye"]:
		if _only.is_empty() or _only.has(part):
			await call("_" + part)
	player.free()
	region.free()
	await _ticks(2)
	if _only.is_empty() or _only.has("level"):
		await _level()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _shift(horns: Array, crew: Array, after := "") -> DayShift:
	said.clear()
	var d := DayShift.new()
	d.horns = horns
	d.crew = crew
	d.bye_after = after
	d.bye_at = Vector3(0, 0, 40)
	add_child(d)
	return d

func _work() -> void:
	player.global_position = Vector3(0, 0.05, 60)
	var d := _shift([], [
		{"type": "android", "work": "sweep", "from": Vector3(-6, 0, 0), "to": Vector3(-6, 0, 8)},
		{"type": "mech", "work": "traffic", "from": Vector3(8, 0, 0)},
		{"type": "drone", "work": "parcel", "from": Vector3(14, 0, 0), "to": Vector3(14, 0, 9)},
		{"type": "spider", "work": "polish", "from": Vector3(22, 0, 0), "to": Vector3(20, 0, 0)},
		{"type": "android", "work": "umbrella", "from": Vector3(28, 0, 0), "to": Vector3(28, 0, 9)},
	])
	await _ticks(3)
	var most := {}
	var turns := {}
	var high := 0.0
	var yaw := d.workers[1].e.rotation.y
	var end := GameState.game_time() + 9.0
	while GameState.game_time() < end:
		await get_tree().physics_frame
		for w in d.workers:
			most[w.work] = maxf(most.get(w.work, 0.0), DayShift._flat(w.e.global_position, w.from))
		var arms := d.workers[1].arms
		high = maxf(high, (arms.get_skeleton().global_basis * arms.posed("LowerArm.L").basis.y).normalized().y)
		turns[int(round(rad_to_deg(angle_difference(yaw, d.workers[1].e.rotation.y)) / 90.0))] = true
	_check(most["sweep"] > 6.5 and most["sweep"] < 9.0, "one sweeps up and down the street", "(%.1f m)" % most["sweep"])
	_check(turns.size() >= 3, "one directs the traffic, a quarter turn at a time", str(turns.keys()))
	_check(high > 0.7, "and raises an arm for it", "(%.1f up)" % high)
	_check(most["parcel"] > 7.5, "one flies its parcel to the door", "(%.1f m)" % most["parcel"])
	_check(most["polish"] > 3.0 and most["polish"] < 5.5, "one goes round a car", "(%.1f m)" % most["polish"])
	_check(most["umbrella"] < 0.6, "one waits")
	player.global_position = Vector3(-2, 0.05, 4)
	var hp := player.get("hp") as Damageable
	var had := hp.current_health
	await _for(3.0)
	_check(is_equal_approx(hp.current_health, had), "none of them minds the player")
	_check(d.workers.all(func(w: DayShift.Worker) -> bool: return not w.e.is_in_group("enemy")), "and nothing aims at them for the player")
	_check(d.workers.all(func(w: DayShift.Worker) -> bool: return w.beacon.emission == DayShift.BLUE), "a blue lamp says so")
	d.free()
	await _ticks(2)

func _horn() -> void:
	var wall := _box(Vector3(0, 6, 14), Vector3(60, 12, 1))
	player.global_position = Vector3(0, 0.05, 20)
	var d := _shift([{"pos": Vector3.ZERO, "reach": 15.0}], [
		{"type": "android", "work": "umbrella", "from": Vector3(3, 0, 0), "to": Vector3(3, 0, 9)},
		{"type": "android", "work": "umbrella", "from": Vector3(13, 0, 0), "to": Vector3(13, 0, 9)},
		{"type": "android", "work": "umbrella", "from": Vector3(-19, 0, 0), "to": Vector3(-19, 0, 9)},
	])
	var h := d.posts[0]
	var times: Array[float] = []
	d.turned.connect(func(_e: EnemyBase, by_order: bool) -> void:
		if by_order:
			times.append(GameState.game_time()))
	await _for(1.0)
	_check(h.state == DayShift.Horn.Is.QUIET, "a loudspeaker the player cannot see is quiet")
	wall.free()
	_check(await _until(func() -> bool: return h.state == DayShift.Horn.Is.CALLING, 1.0), "it begins when they can")
	var from := GameState.game_time()
	_check(h.says.visible and h.disc.visible, "and shows how long and how far")
	await _ticks(2)
	_check(h.head.is_in_group("urgent") and h.head.get_meta("urgent", "") == h.says.text and h.says.text != "", "and the display points at it, with what it counts", str(h.head.get_meta("urgent", "")))
	_check(await _until(func() -> bool: return h.state == DayShift.Horn.Is.SPOKEN, 12.0), "then it repeats the order")
	var took := GameState.game_time() - from
	_check(took > 5.7 and took < 10.0, "after its notice", "(%.1f s)" % took)
	_check(times.is_empty(), "until then nobody hears")
	_check(not h.head.is_in_group("urgent"), "once it has spoken nothing points at it")
	from = GameState.game_time()
	await _until(func() -> bool: return times.size() == 2, 5.0)
	await _for(1.5)
	_check(times.size() == 2 and times[0] - from > 0.8 and times[1] - times[0] > 0.4, "the near one hears first",
		str(times.map(func(t: float) -> String: return "%.1f s" % (t - from))))
	var w := d.workers[0]
	_check(w.e.is_in_group("enemy") and w.e.driver == null and w.e.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK]
		and not w.tool.visible and w.beacon.emission == DayShift.RED, "it puts down what it holds and is a robot like the others")
	_check(d.workers[2].state == DayShift.At.WORK and d.workers[2].horn == null, "who is out of its reach goes on")
	d.free()
	await _ticks(2)
	d = _shift([{"pos": Vector3.ZERO, "reach": 15.0}], [
		{"type": "android", "work": "umbrella", "from": Vector3(2, 0, 0), "to": Vector3(2, 0, 9)},
		{"type": "android", "work": "umbrella", "from": Vector3(14, 0, 0), "to": Vector3(14, 0, 9)},
	])
	await _until(func() -> bool: return d.workers[0].state == DayShift.At.HEARS, 12.0)
	d.posts[0].hp.apply_damage(100.0, player)
	await _for(2.5)
	_check(d.workers[0].state == DayShift.At.GONE and d.workers[1].spared, "shot down on its last word, the order comes no further")
	d.free()
	await _ticks(2)

func _kept() -> void:
	player.global_position = Vector3(0, 0.05, 20)
	var won := [0]
	var count := func() -> void: won[0] += 1
	GameState.unsubscribed.connect(count)
	var d := _shift([{"pos": Vector3.ZERO}, {"pos": Vector3(60, 0, 0)}], [
		{"type": "android", "work": "umbrella", "from": Vector3(3, 0, 0), "to": Vector3(3, 0, 9)},
		{"type": "spider", "work": "polish", "from": Vector3(-6, 0, 0), "to": Vector3(-4, 0, 0)},
		{"type": "android", "work": "umbrella", "from": Vector3(63, 0, 0), "to": Vector3(63, 0, 9)},
	])
	var h := d.posts[0]
	await _until(func() -> bool: return h.state == DayShift.Horn.Is.CALLING, 2.0)
	await _for(1.0)
	var score := GameState.score
	# With the gun that a new game starts with, from where the player stands.
	await _ticks(2)
	var gun := (load("res://scenes/weapons/pistol.tscn") as PackedScene).instantiate() as Weapon
	add_child(gun)
	await _ticks(2)
	gun.data = gun.data.duplicate()
	gun.data.spread_deg = 0.0
	var eye := player.global_position + Vector3.UP * 1.6
	var shots := 0
	while h.state == DayShift.Horn.Is.CALLING and shots < 6:
		gun._cooldown = 0.0
		gun._bloom = 0.0
		gun.mag = 10
		gun._active_shooter = player
		gun._do_hitscan(eye, eye.direction_to(h.head.global_position))
		shots += 1
		await _ticks(2)
	gun.free()
	_check(h.state == DayShift.Horn.Is.DOWN and shots <= 3, "a loudspeaker comes down", "(%d shots of the sidearm)" % shots)
	_check(not h.head.is_in_group("urgent"), "and nothing points at it any more")
	await _for(3.0)
	_check(d.workers[0].spared and d.workers[1].spared and d.workers[0].state == DayShift.At.WORK, "and nobody hears it")
	_check(d.workers[0].beacon.emission == DayShift.GREEN and d.workers[2].beacon.emission == DayShift.BLUE, "their lamps turn green")
	var hp := d.workers[0].e.hp
	var had := hp.current_health
	hp.apply_damage(10.0, null)
	_check(had - hp.current_health > 0.1 and had - hp.current_health < 6.0, "and they last longer", "(%.1f of 10)" % (had - hp.current_health))
	_check(GameState.score - score == 2 * GameState.KEPT_BONUS and said == ["kept"], "it pays for each", "(%d) %s" % [GameState.score - score, said])
	_check(won[0] == 0, "one more has not been kept from it yet")
	d.posts[1].hp.apply_damage(100.0, player)
	await _ticks(2)
	_check(won[0] == 1, "all of them: UNSUBSCRIBED")
	GameState.unsubscribed.disconnect(count)
	d.free()
	await _ticks(2)

func _hurt() -> void:
	player.global_position = Vector3(0, 0.05, 20)
	var d := _shift([], [
		{"type": "android", "work": "umbrella", "from": Vector3(3, 0, 0), "to": Vector3(3, 0, 9)},
		{"type": "android", "work": "umbrella", "from": Vector3(-3, 0, 0), "to": Vector3(-3, 0, 9)},
	])
	await _ticks(3)
	var w := d.workers[0]
	w.e.hp.apply_damage(w.e.hp.max_health * 0.2, player)
	await _for(0.5)
	_check(w.state == DayShift.At.WORK, "a stray shot is an accident")
	w.e.hp.apply_damage(w.e.hp.max_health * 0.2, player)
	await _ticks(2)
	_check(w.state == DayShift.At.GONE and w.e.is_in_group("enemy"), "a second one is not")
	_check(d.workers[1].state == DayShift.At.WORK, "the others have seen nothing")
	d.free()
	await _ticks(2)

func _help() -> void:
	player.global_position = Vector3(0, 0.05, 6)
	var d := _shift([{"pos": Vector3(0, 0, -6)}], [{"type": "android", "work": "umbrella", "from": Vector3(3, 0, 0), "to": Vector3(3, 0, 9)}])
	await _ticks(3)
	d.posts[0].hp.apply_damage(100.0, player)
	var w := d.workers[0]
	var charges: int = GameState.level_hijacks
	for turn in 2:
		var foe := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
		foe.position = Vector3(9, 0.05, 3)
		add_child(foe)
		await _ticks(2)
		foe.hp.current_health = foe.hp.max_health * 0.4
		foe.hear(player.global_position, player)
		_check(await _until(func() -> bool: return w.state == DayShift.At.LENT and w.e.hijacked, 1.5), "it helps when a robot goes for the player", "(turn %d)" % (turn + 1))
		var box := [foe]
		_check(await _until(func() -> bool: return not is_instance_valid(box[0]) or not box[0].hp.is_alive(), 25.0), "until that is over")
		_check(await _until(func() -> bool: return w.state == DayShift.At.WORK, 6.0), "and goes back to work")
		_check(w.e.driver == d and not w.e.hijacked and w.e.is_in_group("enemy_phased") and w.e.hp.is_alive(), "as it was")
	_check(GameState.level_hijacks == charges, "no HIJACK charge is counted for it")
	d.free()
	await _ticks(2)

func _bye() -> void:
	player.global_position = Vector3(0, 0.05, 20)
	GameState.reset_tasks()
	GameState.register_task("gate", "The gate")
	var d := _shift([{"pos": Vector3.ZERO}, {"pos": Vector3(50, 0, 0)}], [
		{"type": "android", "work": "sweep", "from": Vector3(3, 0, 0), "to": Vector3(3, 0, 9)},
		{"type": "mech", "work": "traffic", "from": Vector3(-5, 0, 0)},
		{"type": "android", "work": "umbrella", "from": Vector3(52, 0, 0), "to": Vector3(52, 0, 9)},
	], "gate")
	await _ticks(3)
	d.posts[0].hp.apply_damage(100.0, player)
	await _for(1.0)
	_check(d.workers[0].state == DayShift.At.WORK, "they stay until the gate is open")
	GameState.complete_task("gate")
	_check(await _until(func() -> bool:
		return d.workers.slice(0, 2).all(func(w: DayShift.Worker) -> bool: return DayShift._flat(w.e.global_position, d.bye_at) < 9.0), 20.0), "then they come to the exit")
	await _for(1.0)
	var a := d.workers[0].e.global_position
	var b := d.workers[1].e.global_position
	_check(signf(a.x) != signf(b.x) and absf(a.x) > 1.8 and absf(b.x) > 1.8, "one on either side of the way out", "(%.1f, %.1f)" % [a.x, b.x])
	_check(d.workers[2].state == DayShift.At.WORK, "who may still hear the order does not")
	GameState.reset_tasks()
	d.free()
	await _ticks(2)

func _level() -> void:
	var lvl := (load("res://scenes/levels/level_01.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _for(1.5)
	var d := lvl.find_children("*", "DayShift", true, false)[0] as DayShift
	var p := GameState.primary_player() as Node3D
	_check(d.workers.size() == 7 and d.posts.size() == 4, "Sector 45 has seven robots at work and four loudspeakers")
	_check(d.posts.all(func(h: DayShift.Horn) -> bool: return h.state == DayShift.Horn.Is.QUIET), "nobody hears anything before the player has moved")
	var map := get_viewport().find_world_3d().navigation_map
	var off: Array = []
	for w in d.workers:
		for at: Vector3 in ([w.from, w.to] if w.work in ["sweep", "parcel"] else [w.from]):
			var n := NavigationServer3D.map_get_closest_point(map, at)
			if DayShift._flat(n, at) > 0.6 or n.y > 1.0:
				off.append("%s %s" % [w.work, at.snappedf(0.1)])
	_check(off.is_empty(), "all of them have room for their work", str(off))
	_check(d.workers.all(func(w: DayShift.Worker) -> bool: return w.horn != null), "all of them are in reach of a loudspeaker")
	# From where on the ground can each be seen, and from how many of those hit?
	var space := get_world_3d().direct_space_state
	for h in d.posts:
		var seen := 0
		var all := 0
		for i in 32:
			for r: float in [8.0, 12.0, minf(h.sees, 18.0) - 1.0]:
				var g: Vector3 = h.global_position + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 32.0) * r
				var n: Vector3 = NavigationServer3D.map_get_closest_point(map, g)
				if DayShift._flat(n, g) > 0.5 or n.y > 1.0:
					continue
				all += 1
				var q := PhysicsRayQueryParameters3D.create(g + Vector3.UP * 1.6, h.head.global_position, 5)
				var hit := space.intersect_ray(q)
				if not hit.is_empty() and hit["collider"] == h.head:
					seen += 1
		_check(all > 30 and seen > all * 0.6, "loudspeaker %d can be shot from most places round it" % d.posts.find(h), "(%d of %d)" % [seen, all])
	var spawn := DayShift._flat(p.global_position, d.posts[0].global_position)
	_check(spawn > d.posts[0].sees + 2.0, "the first of them waits until the player comes down", "(%.0f m)" % spawn)
	LevelIds.unload(lvl)
	await _ticks(3)

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = at
	add_child(b)
	return b

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(secs: float) -> void:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		await get_tree().physics_frame

func _until(done: Callable, secs: float) -> bool:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()
