extends Node3D
## Floor 42 played from the lift to the portal by one real player with real keys, twice.
## Quietly (tests/imitation_bot.gd, careful): into the box, two turnstiles, the three pages, the
## all-hands meeting, and out without a shot or a robot on the player's heels. By force: no box,
## every room shot empty, and that opens the same doors; no room knows of the last one's fight.
## Also the plan: whoever sits by a page has it in view once in a round and not while they work,
## the rounds keep to the yellow lines, and robots find the way through the doors.
## What it asks of a player is measured by tests/imitation_playtest, the rules by masquerade_probe.
##   godot --headless --path . --audio-driver Dummy res://tests/imitation_level_probe.tscn [-- only=plan,quiet,force]

const Bot := preload("res://tests/imitation_bot.gd")
const LevelIds := preload("res://tests/level_ids.gd")
const FAST := 4

var _fails: Array[String] = []
var _only: PackedStringArray = []
var _lvl: Node
var _p: CharacterBody3D
var _hall: OfficeHall
var _out := false
var _met := 0

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(what: Callable, s: float) -> bool:
	var t := 0.0
	while t < s and not what.call():
		await get_tree().physics_frame
		t += 1.0 / 60.0
	return what.call()

func _physics_process(_delta: float) -> void:
	Engine.time_scale = FAST # a hit-stop hands back 1.0
	_met = maxi(_met, get_tree().get_nodes_in_group("enemy").size())

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	Engine.physics_ticks_per_second = 60 * FAST
	Engine.max_physics_steps_per_frame = 64
	seed(4)
	await _frames(5)
	GameState.difficulty = 1
	for part: String in ["plan", "quiet", "force"]:
		if _only.is_empty() or _only.has(part):
			print("-- ", part)
			await _open()
			await call("_" + part)
			await LevelIds.unload(_lvl)
			await _frames(3)
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _open() -> void:
	_met = 0
	_out = false
	_lvl = (load("res://scenes/levels/level_imitation.tscn") as PackedScene).instantiate()
	add_child(_lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(60)
	_p = GameState.primary_player() as CharacterBody3D
	_hall = get_tree().get_first_node_in_group("office_hall") as OfficeHall
	(_lvl.find_children("*", "Portal", true, false)[0] as Portal).completed.connect(func() -> void: _out = true)

func _plan() -> void:
	var map := get_world_3d().navigation_map
	for leg: Array in [["the lobby", Vector3(0, 0, 53), Vector3(0, 0, 44)], ["the office", Vector3(0, 0, 44), Vector3(0, 0, 4)], ["the meeting", Vector3(0, 0, -4), Vector3(0, 0, -26)]]:
		var way := NavigationServer3D.map_get_path(map, leg[1], leg[2], true)
		_check(way.size() > 0 and Masquerade._flat(way[-1], leg[2]) < 1.5, "robots find their way through %s" % leg[0])
	var m := _hall.mask
	m.wear()
	m.acting = true # it may look, but counts nothing
	for page: Array in OfficeHall.PAGES:
		var at: Vector3 = page[2]
		var by: Masquerade.Clerk = null
		for c in m.crew:
			if c.job == Masquerade.Job.DESK and (by == null or Masquerade._flat(c.at, at) < Masquerade._flat(by.at, at)):
				by = c
		_check(Masquerade._flat(by.at, at) < 5.0, "%s has somebody %.1f m from it" % [page[1], Masquerade._flat(by.at, at)])
		_p.global_position = at + Vector3((-1.0 if at.x < by.at.x else 1.0) * 0.2, 0.02, 0.9)
		var saw := 0
		var working := 0
		var n := int((by.every + Masquerade.SWIVEL) * 60.0)
		await _frames(int((by.every + Masquerade.SWIVEL - fmod(by.t, by.every + Masquerade.SWIVEL)) * 60.0) + 2)
		for i in n:
			await get_tree().physics_frame
			if m.sees(by, _p):
				saw += 1
				working += 1 if i > 20 and i < by.every * 60.0 else 0
		_check(saw > 20 and working == 0, "... who sees whoever takes it for %.1f s of %.1f, and never while at work" % [saw / 60.0, n / 60.0])
	var off := 0.0
	var gone := {}
	_p.global_position = Vector3(23, 0.02, 24)
	for i in 60 * 40:
		await get_tree().physics_frame
		for c in m.crew:
			if c.job == Masquerade.Job.ROUNDS:
				var v := Vector2(c.e.global_position.x, c.e.global_position.z)
				var near := 99.0
				for l: Array in m.lines:
					near = minf(near, v.distance_to(Geometry2D.get_closest_point_to_segment(v, l[0], l[1])))
				off = maxf(off, near)
				if not gone.has(c):
					gone[c] = 0.0
				gone[c] += c.e.velocity.length() / 60.0
	_check(off < 0.6, "the rounds keep to the lines (%.2f m off at most)" % off)
	_check(gone.size() == 3 and gone.values().min() > 45.0, "and never stand still for long: %s m in 40 s" % [gone.values().map(func(x: float) -> int: return int(x))])

func _quiet() -> void:
	(_p.get("hp") as Damageable).invulnerable = true
	for i in 2:
		_hall.rows[i].rng.seed = i + 3
	_hall.hands.rng.seed = 3
	var bot := Bot.new()
	bot.hall = _hall
	bot.p = _p
	add_child(bot)
	_check(not _hall.gates[0].open and not GameState.is_task_done("reception"), "the door of reception is shut")
	_check(await bot.reception(), "past reception " + bot.note)
	_check(GameState.is_task_done("reception") and _hall.gates[0].open and not _hall.gates[1].open, "which opens the office and not the meeting")
	_check(await bot.office(), "round the office for the pages " + bot.note)
	_check(GameState.is_task_done("pages") and _hall.gates[1].open and _hall.mask.gone.size() == 3, "it no longer knows %s" % [_hall.mask.gone.keys()])
	_check(await bot.all_hands(), "through the meeting: %d right, %d wrong %s" % [_hall.hands.right, _hall.hands.wrong, bot.note])
	_check(GameState.is_task_done("allhands") and _hall.gates[2].open and GameState.all_tasks_done(), "every task is done: left %s" % [GameState.incomplete_task_labels()])
	_check(_hall.mask.lost == 0 and _met == 0, "one box, and not one robot in arms (read %.2f at worst, %.0f s)" % [bot.worst, bot.clock])
	await _frames(120)
	_check(_hall.mask.crew.filter(func(c: Masquerade.Clerk) -> bool: return c.job == Masquerade.Job.CROWD and absf(c.e.global_position.x) < 3.0).is_empty(), "the crowd makes way")
	_check(await _way_out(bot), "and out by the lift " + bot.note)
	_check(_hall.mask.lost == 0, "still a robot, as far as anybody can tell")
	bot.release()
	bot.queue_free()

## Past the platform and through the last door to the portal, on foot along the navmesh.
func _way_out(bot: Node) -> bool:
	var to: Vector3 = LevelDefs.get_def("imitation")["exit"]
	for at in NavigationServer3D.map_get_path(get_world_3d().navigation_map, _p.global_position, to, true):
		if not await bot.walk(at, 0.6, 12.0):
			print("  ", bot.note)
			return false
	await bot.walk(to, 0.4, 3.0)
	return await _until(func() -> bool: return _out, 7.0)

func _shoot_empty(room: String) -> int:
	var m := _hall.mask
	var n := 0
	var gun: Node = _p.weapon_holder.current
	gun.emit_signal("fired", gun)
	await _frames(3)
	for c in m.crew:
		if c.room == room and is_instance_valid(c.e) and not c.calm:
			n += 1 if c.e.is_in_group("enemy") else 0
			c.e.hp.apply_damage(99999.0, _p)
	await _frames(5)
	return n

func _force() -> void:
	(_p.get("hp") as Damageable).invulnerable = true
	var m := _hall.mask
	_check(not m.on, "without a box")
	_check(await _shoot_empty("lobby") == 3 and m.calm_in("office") == 7 and m.calm_in("meeting") == 9, "a shot in the lobby is one in the lobby")
	await _frames(60)
	_check(_hall.rows[0].open and _hall.rows[1].open, "with nobody left the turnstiles stand open")
	_p.global_position = Vector3(0, 0.02, 53)
	await _frames(10)
	_check(GameState.is_task_done("reception") and _hall.gates[0].open, "and so does the office")
	_p.global_position = Vector3(0, 0.02, 40)
	await _frames(5)
	_check(await _shoot_empty("office") == 7, "seven more in the office")
	for page: Array in OfficeHall.PAGES:
		_p.global_position = page[2] + Vector3(0.3, 0.02, 1.0)
		# Until it is read, not a number of ticks: on a busy machine the frames it is read in
		# are fewer than the ticks, and 100 of those were not enough.
		var left := _hall.pages.size()
		await _until(func() -> bool: return _hall.pages.size() < left, 10.0)
	_check(GameState.is_task_done("pages") and _hall.gates[1].open, "the pages are still worth having: they open the meeting")
	_p.global_position = Vector3(0, 0.02, -4)
	await _frames(5)
	_check(await _shoot_empty("meeting") == 9, "nine in the meeting")
	await _frames(5)
	_check(GameState.is_task_done("allhands") and GameState.all_tasks_done() and _hall.gates[2].open, "which is over without them")
	_check(await _until(func() -> bool: return m.hostile_in() == 0, 2.0), "nobody is left")
