extends Node3D
## Lights Out can be played from the airlock and back to it, by the real player on
## its own feet: walks, sprints and keys go in through Input. On the way:
##   - the airlock is lit, the hall is dark, and the torch stays off;
##   - nobody hears a player who stands still, and a ping brings company;
##   - the three fuses can be walked to, the second one through a press on its beat;
##   - holding the breaker is heard all over the hall;
##   - the floodlights come on row by row, then the racked giants wake in order;
##   - on the run back, who looks at the rings and turns away from them gets
##     through, inside the clock, with the two that march behind; the nave's carts
##     are flat afterwards.
## Robots are taken off the floor before the walk (they are counted, and what they
## hear is measured first): the fight is not what this measures.
## Runs FAST times faster than the clock, with ticks as long as ever.
##   godot --headless --path . --audio-driver Dummy res://tests/lightsout_level_probe.tscn

const FAST := 6
const RUNNING := 2 # the run is read off what is drawn (a ring, a hand): at FAST there is too little of that
const KEYS := ["move_forward", "move_back", "move_left", "move_right", "sprint", "crouch", "jump"]

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _hall: DarkHall
var _cleared := false
var _robots := 0
var _hits := 0
var _quiet := [0]
var _rate := FAST

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _need(ok: bool, what: String) -> void:
	_check(ok, what)
	if not ok:
		_done()
		await get_tree().create_timer(1000.0).timeout

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * 60.0))

func _physics_process(_delta: float) -> void:
	Engine.time_scale = _rate # a hit-stop hands back 1.0
	if _cleared:
		for e in get_tree().get_nodes_in_group("enemy"):
			if not e.is_queued_for_deletion():
				e.queue_free()

func _pace(rate: int) -> void:
	_rate = rate
	Engine.physics_ticks_per_second = 60 * rate
	Engine.time_scale = rate

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _aim(at: Vector3) -> void:
	_p.rotation.y = atan2(-(at.x - _p.global_position.x), -(at.z - _p.global_position.z))

func _forward() -> void:
	_p.set("_dtap_act", "") # the double tap is read off the wall clock
	Input.action_press("move_forward")

func _walk(to: Vector3, limit: float, near: float = 0.7) -> bool:
	var t := 0.0
	while t < limit and _flat(_p.global_position, to) > near:
		_aim(to)
		_forward()
		await get_tree().physics_frame
		t += 1.0 / 60.0
	Input.action_release("move_forward")
	return _flat(_p.global_position, to) <= near

## On foot along the navmesh, the way anybody would find it.
func _go(to: Vector3) -> bool:
	var way := NavigationServer3D.map_get_path(get_world_3d().navigation_map, _p.global_position, to, true)
	if way.is_empty() or _flat(way[-1], to) > 1.6:
		print("  no way from %s to %s (ends %s)" % [_p.global_position, to, way[-1] if way.size() else null])
		return false
	for at in way:
		if not await _walk(at, 20.0):
			print("  stuck at %s on the way to %s" % [_p.global_position, at])
			return false
	return await _walk(to, 4.0, 1.4)

func _heard_now(ms: float) -> int:
	var who := {}
	var note := func(r: EnemyBase, _at: Vector3) -> void: who[r.get_instance_id()] = true
	_hall.echo.heard.connect(note)
	await _secs(ms)
	_hall.echo.heard.disconnect(note)
	return who.size()

func _ready() -> void:
	_pace(FAST)
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = FAST
	seed(5)
	await _frames(5)
	var def := LevelDefs.get_def("lightsout")
	var lvl: Node = (load("res://scenes/levels/level_lightsout.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(60)
	_p = GameState.primary_player() as CharacterBody3D
	_hp = _p.get("hp") as Damageable
	_hp.invulnerable = true
	_hall = get_tree().get_first_node_in_group("dark_hall") as DarkHall
	var echo := _hall.echo
	var portal := lvl.find_children("*", "Portal", true, false)[0] as Portal
	var out_ok := [false]
	portal.completed.connect(func() -> void: out_ok[0] = true)

	print("-- the airlock")
	_check(echo.dark and EchoSight.now == echo, "it is dark")
	_p.call("_toggle_flashlight")
	_check(not _p.call("flashlight_on"), "and the torch stays in the rack")
	_check(echo.hum().size() == 3, "three fuses hum (%d)" % echo.hum().size())
	_robots = get_tree().get_nodes_in_group("enemy").size()
	_check(_robots >= 12, "%d robots on the floor" % _robots)
	_check(await _heard_now(12.0) == 0, "none of them hears you standing there for 12 s")
	var hunting := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		hunting += int((e as EnemyBase).state != EnemyBase.State.IDLE)
	_check(hunting == 0, "or comes for you (%d)" % hunting)
	await _need(await _go(Vector3(0, 0, 44)), "out through the doorway")
	var near := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		near += int((e as Node3D).global_position.distance_to(_p.global_position) < EchoSight.PING_HEARD)
	var seen := echo.shown(Vector3(0, 0, 12))
	while echo.deaf(Vector3(0, 0, 20)):
		await get_tree().physics_frame
	echo._fix.clear()
	echo.ping(_p)
	var got := echo._fix.size()
	# Its light runs on drawn frames: take the best of a second round when it should come.
	var best := 0.0
	for i in int((32.0 / EchoSight.PING_SPEED + 1.0) * 60.0):
		await get_tree().physics_frame
		best = maxf(best, echo.shown(Vector3(0, 0, 12)))
	_check(seen < 0.1 and best > 0.7, "a ping lights up the nave (%.2f)" % best)
	_check(got <= near, "only those within %d m hear it (%d of %d)" % [int(EchoSight.PING_HEARD), got, _robots])
	while echo.deaf(Vector3(0, 0, 20)):
		await get_tree().physics_frame
	echo._fix.clear()
	GameState.shot_registered.emit()
	_check(echo._fix.size() > got, "a shot is heard further (%d know)" % echo._fix.size())
	_cleared = true
	await _frames(10)

	print("-- the fuses")
	await _need(await _go(Vector3(-31, 0, -5)), "walks to the first, behind the stamping line")
	await _frames(20)
	_check(GameState.level_tasks[0].get("progress", 0.0) >= 1.0, "and has it")
	var press: StampPress = null
	for pr in lvl.find_children("*", "StampPress", true, false):
		if absf((pr as Node3D).global_position.z - 2.0) < 1.0:
			press = pr
	_check(await _walk(Vector3(-28.4, 0, 2.0), 8.0, 0.4), "stands at a press")
	_hp.invulnerable = false
	_hp.current_health = _hp.max_health
	await press.slammed
	await _frames(2)
	_check(echo.deaf(Vector3(-10, 0, 10)) and not echo.deaf(Vector3(28, 0, 40)), "which deafens what is near it when it lands")
	await _secs(0.7)
	_check(await _walk(Vector3(-18.5, 0, 2.0), 3.0), "and walks through it on the beat")
	_check(_hp.current_health == _hp.max_health, "whole")
	_hp.invulnerable = true
	await _need(await _go(Vector3(24.8, 0, 17.6)), "walks to the second, in the parts store")
	await _need(await _go(Vector3(29, 0, -40)), "and to the third at its far end")
	await _frames(20)
	await _need(GameState.is_task_done("fuses"), "that is all of them")

	_check(_hall._shots == 1, "the hall has counted the shot (%d)" % _hall._shots)
	_hall._shots = 0 # taken back, for the other half of that

	print("-- the breaker")
	GameState.unheard.connect(func() -> void: _quiet[0] += 1)
	await _need(await _go(Vector3(0, 0, -55.0)), "walks to the breaker")
	var pulses := 0
	var t := 0.0
	while t < 20.0 and not GameState.is_task_done("breaker"):
		await get_tree().physics_frame
		t += 1.0 / 60.0
		for q in echo._loud:
			pulses += int(q[5] == EchoSight.Tint.BELL and q[1] > 30.0)
	await _need(GameState.is_task_done("breaker"), "stands there for %.0f s and it goes over" % t)
	_check(pulses > 0, "and it can be heard all over the hall")
	_check(_hall.lit and echo.dark, "nothing happens for a moment")
	_check(_quiet[0] == 1, "and with no shot fired it counts as a quiet one")

	print("-- the run")
	var start := GameState.game_time()
	var sleeping := func() -> int: return _hall.frames.filter(func(f: WarFrame) -> bool: return not f.awake()).size()
	_check(sleeping.call() == 16, "sixteen giants asleep")
	_hp.invulnerable = false
	_hp.max_health = 1000.0
	_hp.current_health = 1000.0
	for f: WarFrame in _hall.frames + _hall.marchers:
		f.struck.connect(func(_at: Vector3, hit: bool) -> void: _hits += int(hit))
	var tells := [0]
	var lit_at := 0.0
	var gap := 99.0
	var home := Vector3(0, 0, 54.5)
	_pace(RUNNING)
	Input.action_press("sprint")
	var guard := 0
	while _flat(_p.global_position, home) > 1.5 and guard < 60 * 60:
		guard += 1
		if lit_at == 0.0 and not echo.dark:
			lit_at = GameState.game_time() - start
		_steer(home, tells)
		await get_tree().physics_frame
		for m in _hall.marchers:
			if m.phase == WarFrame.Phase.MARCH:
				gap = minf(gap, _p.global_position.z - m.global_position.z)
	for k in KEYS:
		Input.action_release(k)
	_pace(FAST)
	var took := GameState.game_time() - start
	_check(lit_at > 0.0 and lit_at < 8.0, "every light is on after %.1f s" % lit_at)
	_check(sleeping.call() == 0, "and every giant awake")
	_check(took < 34.0, "back in the airlock in %.1f s of the 40" % took)
	_check(tells[0] >= 3, "%d of them swung at you" % tells[0])
	_check(_hits <= 2, "who turns away from the ring is missed: %d hits, %d damage" % [_hits, int(1000.0 - _hp.current_health)])
	_check(gap > 3.0 and gap < 50.0, "ahead of the two that march (closest %.0f m)" % gap)
	await _secs(6.0)
	_check(GameState.all_tasks_done(), "every task is done: left %s" % [GameState.incomplete_task_labels()])
	var was := _hp.current_health
	await _secs(12.0)
	_check(_hp.current_health == was, "nothing reaches into the airlock")
	_check(get_tree().get_nodes_in_group("crushable").is_empty(), "the carts in the nave are flat")
	for m in _hall.marchers:
		_check(m.global_position.z < DarkHall.LOCK_Z - 3.0 and m.phase != WarFrame.Phase.MARCH, "a marcher stopped at the airlock's wall (z %.0f)" % m.global_position.z)
	await _walk(def["exit"], 6.0, 0.4)
	for i in 300:
		await get_tree().physics_frame
		if out_ok[0]:
			break
	_check(out_ok[0], "the portal takes you out")
	_done()

## Home, but not under a ring that has stopped: of a few headings the one nearest to
## home that is out from under by the time the spike lands.
func _steer(home: Vector3, tells: Array) -> void:
	var rings: Array = []
	for f: WarFrame in _hall.frames + _hall.marchers:
		if f.phase == WarFrame.Phase.TELL_UP:
			if not f.has_meta("told") or f.get_meta("told") != f._aim_id():
				f.set_meta("told", f._aim_id())
				tells[0] += 1
			if f._t > WarFrame.FOLLOW + 0.15: # what a person has had time to see
				rings.append([f._aim, WarFrame.TELL + WarFrame.FALL - f._t])
	var to := home - _p.global_position
	to.y = 0.0
	to = to.normalized()
	var best := to
	var top := -INF
	# Out of breath a runner has 5.5 m/s, not 9: count on what there is.
	var pace := clampf(Vector2(_p.velocity.x, _p.velocity.z).length(), 4.5, 9.0)
	for a: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.4, -2.4, 3.1]:
		var d := to.rotated(Vector3.UP, a)
		var score := -absf(a)
		for r in rings:
			var there: Vector3 = _p.global_position + d * pace * float(r[1])
			# The deeper it would end up in the ring the worse: with a flat price for being
			# in it at all, a bot no way took out of it stood there choosing.
			var deep := (WarFrame.HIT_R + 0.8 - _flat(there, r[0])) / (WarFrame.HIT_R + 0.8)
			if deep > 0.0:
				score -= 4.0 + 10.0 * deep
		var ahead := _p.global_position + d * 2.5
		if absf(ahead.x) > 6.5 and ahead.z < 44.0:
			score -= 4.0 # into the racks
		if score > top:
			top = score
			best = d
	_aim(_p.global_position + best)
	_forward()
	Input.action_press("sprint")
