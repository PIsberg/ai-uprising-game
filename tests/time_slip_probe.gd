extends Node3D
## TIME SLIP (TimeSlip, SleeperCradle, EnemyBase.phase_out): one level at two times.
## On a flat floor with a stand-in player:
##   - what is claimed for one time is seen, processed and solid only in it;
##   - a robot stands still, unseen and out of the "enemy" group while you are at
##     03:13, takes no damage there, still counts as standing for the exit portal,
##     and picks up where it was; one that spawns meanwhile waits too;
##   - a grenade in the air waits for you in the time you threw it in;
##   - a slip into something solid nudges you beside it or is refused, never
##     through what stands in both times; one over the melt is refused;
##   - the clock runs only at 03:13 and refills in the present; run out, it throws
##     you back to where you slipped in, wakes the nearest robots, locks the key;
##   - breaking a sleeper costs clock and removes its present self, whether that
##     one is still waiting to spawn or already fighting;
##   - dying brings you back to the present with a full clock;
##   - once time is loose it flips by itself, warns first, and the key is dead;
##   - the ADVERSARIAL PATCH gives up its key to the slip;
##   - the full-screen flash and the warning strobe follow Flash Intensity;
##   - with two players: both slip or neither does, and each is told whose spot is
##     blocked; a downed partner is moved clear instead of holding the other back;
##     03:14 puts each back where they came in; each half of the screen has a clock.
##   godot --headless --path . --audio-driver Dummy res://tests/time_slip_probe.tscn

const ANDROID := preload("res://scenes/enemies/android.tscn")
const GUNNER := preload("res://scenes/enemies/gunner.tscn")

var _fails: Array[String] = []
var _slip: TimeSlip
var _player: CharacterBody3D
var _denied: Array[String] = []

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _seconds(s: float) -> void:
	await _frames(int(ceil(s * Engine.physics_ticks_per_second)))

func _box(at: Vector3, size: Vector3, layer: int = 1) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.position = at
	add_child(b)
	return b

func _hit(at: Vector3) -> bool:
	var q := PhysicsPointQueryParameters3D.new()
	q.position = at
	q.collision_mask = 129
	return not get_world_3d().direct_space_state.intersect_point(q, 1).is_empty()

func _to(ep: int) -> void:
	if _slip.epoch != ep:
		_slip.clock = _slip.budget
		_slip._cool = 0.0
		_slip.lockout = 0.0
		_check(_slip.request_slip(), "slip to %s" % ("03:13" if ep == TimeSlip.PAST else "the present"))
	await _frames(3)

func _ready() -> void:
	await _frames(5)
	var prev_state = GameState.current_state
	GameState.current_state = GameState.State.PLAYING
	add_to_group("holds_events") # no surprise event picks one of these robots
	_box(Vector3(0, -0.5, 0), Vector3(160, 1, 160))
	_player = CharacterBody3D.new()
	_player.add_to_group("player")
	_player.collision_layer = 2
	var pcs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	pcs.shape = cap
	pcs.position.y = 0.9
	_player.add_child(pcs)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 1.0e9
	_player.add_child(d)
	add_child(_player)
	_slip = TimeSlip.new()
	_slip.budget = 6.0
	add_child(_slip)
	_slip.denied.connect(func(r: String) -> void: _denied.append(r))
	var now_wall := _box(Vector3(10, 1.5, 0), Vector3(2, 3, 2))
	var past_wall := _box(Vector3(-10, 1.5, 0), Vector3(2, 3, 2))
	_slip.claim(now_wall, TimeSlip.NOW)
	_slip.claim(past_wall, TimeSlip.PAST)
	_slip.arm()
	await _frames(3)
	await _two_times(now_wall, past_wall)
	await _landing()
	await _robots()
	await _in_flight()
	await _clock()
	await _cradles()
	await _death()
	await _collapse()
	await _flash_setting()
	await _two_players()
	await _patch_key()
	GameState.current_state = prev_state
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _two_times(now_wall: Node3D, past_wall: Node3D) -> void:
	print("-- two times")
	_check(now_wall.visible and _hit(now_wall.position), "a NOW wall stands in the present")
	_check(not past_wall.visible and not _hit(past_wall.position), "a 03:13 wall does not")
	await _to(TimeSlip.PAST)
	_check(not now_wall.visible and not _hit(now_wall.position), "at 03:13 the NOW wall is gone")
	_check(past_wall.visible and _hit(past_wall.position), "and the 03:13 wall is solid")
	await _to(TimeSlip.NOW)
	_check(_hit(now_wall.position) and not _hit(past_wall.position), "back again, both as they were")

func _landing() -> void:
	print("-- where you land")
	_player.global_position = Vector3(-9.2, 0, 0) # 0.2 inside the 03:13 wall's face
	await _to(TimeSlip.PAST)
	_check(_player.global_position.distance_to(Vector3(-9.2, 0, 0)) <= TimeSlip.NUDGE + 0.05 and _slip.blocked(_player.global_position, TimeSlip.PAST) == "",
		"a step inside a wall nudges you out of it (%s)" % _player.global_position)
	await _to(TimeSlip.NOW)
	var thick := _box(Vector3(-30, 1.5, 0), Vector3(8, 3, 8))
	_slip.claim(thick, TimeSlip.PAST)
	_player.global_position = Vector3(-30, 0, 0)
	_denied.clear()
	_slip.clock = _slip.budget
	await _seconds(TimeSlip.COOLDOWN)
	_check(not _slip.request_slip() and _denied == ["solid"] and _slip.epoch == TimeSlip.NOW, "deep inside one it is refused (%s)" % [_denied])
	thick.free()
	# A wall in BOTH times between you and the clear side.
	var past_block := _box(Vector3(30, 1.5, 0), Vector3(3.2, 3, 8))
	_slip.claim(past_block, TimeSlip.PAST)
	var both := _box(Vector3(31.75, 1.5, 0), Vector3(0.1, 3, 8))
	await _frames(2)
	_player.global_position = Vector3(31.3, 0, 0)
	_denied.clear()
	_check(not _slip.request_slip() and _denied == ["solid"], "never nudged through a wall that stands in both")
	past_block.free()
	both.free()
	var melt := LavaHazard.new()
	melt.size = Vector2(6, 6)
	melt.position = Vector3(0, 0, 30)
	add_child(melt)
	_slip.claim(melt, TimeSlip.NOW)
	_player.global_position = Vector3(0, 0, 0)
	await _to(TimeSlip.PAST)
	_player.global_position = Vector3(0, 0, 30)
	_denied.clear()
	await _seconds(TimeSlip.COOLDOWN)
	_check(not _slip.request_slip() and _denied == ["molten"], "over the melt it is refused (%s)" % [_denied])
	var hp: Damageable = _player.get_node("Damageable")
	var before := hp.current_health
	await _seconds(0.8)
	_check(hp.current_health == before, "the melt does not burn at 03:13")
	_player.global_position = Vector3.ZERO
	await _to(TimeSlip.NOW)
	melt.queue_free()

func _robots() -> void:
	print("-- robots")
	var e := ANDROID.instantiate() as EnemyBase
	e.position = Vector3(0, 0.1, -12)
	add_child(e)
	await _seconds(0.5)
	_check(e.is_in_group("enemy"), "an android stands in the present")
	await _to(TimeSlip.PAST)
	var at := e.global_position
	var hp := e.hp.current_health
	_check(not e.is_in_group("enemy") and not e.visible, "at 03:13 it is out of sight and out of the enemy group")
	_check(not _hit(e.global_position + Vector3.UP), "and nothing solid is left of it")
	var portal := Portal.new()
	portal.position = Vector3(60, 1.5, 60)
	add_child(portal)
	_check(int(portal.call("_alive_enemies")) == 1, "the exit still counts it")
	portal.queue_free()
	var late := ANDROID.instantiate() as EnemyBase
	late.position = Vector3(5, 0.1, -12)
	add_child(late)
	await _seconds(0.8)
	_check(e.global_position == at and e.hp.current_health == hp, "it has not moved")
	_check(late.phased and not late.visible, "one that arrives meanwhile waits in the present")
	await _to(TimeSlip.NOW)
	_check(e.is_in_group("enemy") and e.visible and late.is_in_group("enemy") and late.visible, "both are back when you are")
	_check(e._attack_timer > 0.0, "and need a moment before they fire")
	e.queue_free()
	late.queue_free()
	await _frames(2)

func _in_flight() -> void:
	print("-- in flight")
	var ball := RigidBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = SphereShape3D.new()
	ball.add_child(cs)
	ball.position = Vector3(20, 12, 20)
	add_child(ball)
	await _frames(6)
	await _to(TimeSlip.PAST)
	var y := ball.global_position.y
	await _seconds(0.6)
	_check(absf(ball.global_position.y - y) < 0.01 and not ball.visible, "something thrown hangs in the time it was thrown in")
	await _to(TimeSlip.NOW)
	await _seconds(0.3)
	_check(ball.visible and ball.global_position.y < y - 0.05, "and falls on when you return")
	ball.queue_free()

func _clock() -> void:
	print("-- the clock")
	_player.global_position = Vector3(3, 0, 3)
	_slip.clock = 4.0
	await _seconds(0.5)
	_check(_slip.clock > 4.5, "it refills in the present (%.2f)" % _slip.clock)
	_slip.clock = TimeSlip.MIN_CLOCK - 0.5
	_denied.clear()
	_check(not _slip.request_slip() and _denied == ["clock"], "too little of it left and 03:13 is shut")
	_check(TimeSlip.stamp(30.0) == "03:13:30" and TimeSlip.stamp(0.2) == "03:13:59" and TimeSlip.stamp(0.0) == "03:14:00", "it reads as the time it is")
	var sp := EnemySpawner.new()
	sp.enemy_scene = ANDROID
	sp.spawn_on_ready = false
	sp.trigger_radius = 2.0
	sp.position = Vector3(3, 0.5, -14)
	add_child(sp)
	await _frames(3)
	await _to(TimeSlip.PAST)
	_player.global_position = Vector3(3, 0, -14) # on top of the spawner: it must not see you
	await _seconds(0.5)
	_check(not sp._spawned and not sp._pending, "a present-day ambush does not trip at 03:13")
	_player.global_position = Vector3(3, 0, 12)
	_slip.clock = 0.3
	await _seconds(0.6)
	_check(_slip.epoch == TimeSlip.NOW, "03:14:00 throws you out")
	_check(_player.global_position.distance_to(Vector3(3, 0, 3)) < 0.2, "to where you slipped in (%s)" % _player.global_position)
	_check(_slip.lockout > 0.0, "the key is locked for a while")
	await _seconds(1.5)
	_check(sp._spawned, "and it was heard: the nearest robot wakes")
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	sp.queue_free()
	_player.global_position = Vector3.ZERO

func _cradle(at: Vector3, trigger: float) -> SleeperCradle:
	var sp := EnemySpawner.new()
	sp.enemy_scene = GUNNER
	sp.spawn_on_ready = false
	sp.trigger_radius = trigger
	sp.position = at + Vector3(0, 0.5, 3)
	add_child(sp)
	var c := SleeperCradle.new()
	c.enemy_scene = GUNNER
	c.spawner = sp
	c.slip = _slip
	c.position = at
	add_child(c)
	_slip.claim(c, TimeSlip.PAST)
	return c

func _cradles() -> void:
	print("-- sleepers")
	var a := _cradle(Vector3(-20, 0, -20), 1.0)
	var b := _cradle(Vector3(20, 0, -20), 90.0)
	await _seconds(1.5)
	_check(not a.visible and get_tree().get_nodes_in_group("enemy").size() == 1, "one present self is up, the sleepers are not seen")
	var awake := b.robot
	_check(awake != null and is_instance_valid(awake), "and its cradle knows which one it is")
	a.hp.apply_damage(1.0, _player)
	await _to(TimeSlip.PAST)
	_check(a.visible and is_instance_valid(a.sleeper) and get_tree().get_nodes_in_group("enemy").is_empty(), "asleep at 03:13, in no enemy count")
	var kills := GameState.kills
	var clock := _slip.clock
	var count := [0]
	_slip.unmade.connect(func(n: int) -> void: count[0] = n)
	a.hp.apply_damage(500.0, _player)
	await _frames(3)
	_check(count[0] == 1 and _slip.clock < clock - TimeSlip.CRADLE_COST + 0.5, "breaking one is counted and costs clock (%.1f -> %.1f)" % [clock, _slip.clock])
	_check(not is_instance_valid(a.spawner), "its present self will never spawn")
	_check(GameState.kills == kills + 1, "and is yours")
	_slip.clock = _slip.budget
	b.hp.apply_damage(500.0, _player)
	await _frames(3)
	_check(is_instance_valid(awake) and (awake as EnemyBase).hp.is_alive(), "one already awake is untouched while you are here")
	_check(_slip.epoch == TimeSlip.PAST, "there was clock for two")
	await _to(TimeSlip.NOW)
	await _frames(5)
	_check(not is_instance_valid(awake) or not (awake as EnemyBase).hp.is_alive(), "and comes apart the moment you are back")
	_check(GameState.kills == kills + 2, "yours too")
	await _seconds(1.5)
	a.queue_free()
	b.queue_free()

func _death() -> void:
	print("-- death")
	await _to(TimeSlip.PAST)
	_slip.clock = 1.0
	GameState.player_died.emit()
	await _frames(2)
	_check(_slip.epoch == TimeSlip.NOW and _slip.clock == _slip.budget, "dying at 03:13 brings you back to the present, clock full")
	GameState.current_state = GameState.State.PLAYING

func _collapse() -> void:
	print("-- time comes loose")
	GameState.reset_tasks()
	GameState.register_task("w", "w")
	GameState.register_task("other", "other")
	_slip.collapse_on = "w"
	await _to(TimeSlip.PAST)
	GameState.complete_task("w")
	await _frames(4)
	_check(_slip.collapsing and _slip.epoch == TimeSlip.NOW, "the task done, you are thrown into the present")
	_slip._cool = 0.0
	_check(not _slip.request_slip(), "the key is dead")
	var flips := [0]
	var warned := [false]
	_slip.slipped.connect(func(_e: int) -> void: flips[0] += 1)
	for i in int((TimeSlip.FLIP_EVERY * 2.0 + 0.5) * 4.0):
		await _seconds(0.25)
		warned[0] = warned[0] or (flips[0] == 0 and _slip.flip_warning() > 0.0)
	_check(flips[0] == 2 and warned[0], "it flips by itself, warned (%d flips)" % flips[0])
	_player.global_position = Vector3(-10, 0, 0) # dead centre of the 2 m past wall
	_slip.flip(TimeSlip.NOW)
	_slip.flip(TimeSlip.PAST)
	await _frames(2)
	_check(_slip.epoch == TimeSlip.PAST and _slip.blocked(_player.global_position, TimeSlip.PAST) == "", "and never leaves you in a wall (%s)" % _player.global_position)
	_slip.stop_collapse()
	await _frames(2)
	_check(_slip.epoch == TimeSlip.NOW and not _slip.collapsing, "until it is over")
	_player.global_position = Vector3.ZERO

func _patch_key() -> void:
	print("-- the shared key")
	var patch := AdversarialPatch.new()
	patch.name = "AdversarialPatch"
	_player.add_child(patch)
	await _frames(2)
	_slip.clock = _slip.budget
	_slip._cool = 0.0
	Input.action_press(TimeSlip.ACTION)
	await _frames(2)
	Input.action_release(TimeSlip.ACTION)
	await _frames(2)
	_check(_slip.epoch == TimeSlip.PAST and not patch.active, "[T] slips, the patch stays off")
	_slip.free()
	Input.action_press(TimeSlip.ACTION)
	await _frames(2)
	Input.action_release(TimeSlip.ACTION)
	_check(patch.active, "on a level with one time it is the patch's again")

func _flash_setting() -> void:
	print("-- Flash Intensity")
	var was := GraphicsSettings.flash_intensity
	for v in [0.0, 0.4, 1.0]:
		GraphicsSettings.flash_intensity = v
		await _to(TimeSlip.NOW if _slip.epoch == TimeSlip.PAST else TimeSlip.PAST)
		await get_tree().process_frame
		await get_tree().process_frame
		var got = (_slip._wipe.material as ShaderMaterial).get_shader_parameter("flash")
		_check(got is float and is_equal_approx(got, v), "at %.1f the wipe flashes %s" % [v, got])
	GraphicsSettings.flash_intensity = was
	await _to(TimeSlip.NOW)

func _two_players() -> void:
	print("-- two players")
	_slip.stop_collapse()
	var p2 := _player.duplicate() as CharacterBody3D
	add_child(p2)
	var a := Vector3(4, 0, 20)
	var b := Vector3(-40, 0, 20)
	var block := _box(Vector3(-40, 1.5, 20), Vector3(5, 3, 5))
	_slip.claim(block, TimeSlip.PAST)
	_player.global_position = a
	p2.global_position = b
	_slip.clock = _slip.budget
	_slip.lockout = 0.0
	await _seconds(TimeSlip.COOLDOWN)
	_denied.clear()
	var went := _slip.request_slip()
	_check(not went and _slip.epoch == TimeSlip.NOW and _player.global_position.distance_to(a) < 0.1 and p2.global_position.distance_to(b) < 0.1,
		"one of them blocked, nobody goes")
	var hints: Array = _slip.get("_faces").map(func(f: Dictionary) -> String: return f["hint"].text) if _slip.get("_faces") is Array else []
	_check(hints == [tr("YOUR PARTNER CANNOT SLIP THERE"), tr("SOMETHING STANDS HERE AT 03:13")], "each is told whose spot it is (%s)" % [hints])
	p2.set_script(load("res://tests/downed_stub.gd"))
	p2.set("downed", true)
	went = _slip.request_slip()
	await _frames(2)
	_check(went and _slip.blocked(p2.global_position, TimeSlip.PAST) == "", "a downed partner is moved clear, not in the way (%s)" % p2.global_position)
	_player.global_position = a + Vector3(6, 0, 0)
	_slip.clock = 0.1
	await _seconds(0.4)
	_check(_slip.epoch == TimeSlip.NOW and _player.global_position.distance_to(a) < 0.2 and p2.global_position.distance_to(b) < 0.2,
		"03:14 puts each back where they came in (%s, %s)" % [_player.global_position, p2.global_position])
	var w := get_viewport().get_visible_rect().size.x
	var mids: Array = _slip.get("_faces").map(func(f: Dictionary) -> float: return f["digits"].get_global_rect().get_center().x / w) if _slip.get("_faces") is Array else []
	_check(mids.size() == 2 and absf(mids[0] - 0.25) < 0.02 and absf(mids[1] - 0.75) < 0.02, "a clock in the middle of each half (%s)" % [mids])
	p2.free()
	block.free()
	_slip.lockout = 0.0
	_slip.clock = _slip.budget
	_player.global_position = Vector3.ZERO
	await _seconds(TimeSlip.COOLDOWN)
	_check(_slip.get("_faces") is Array and _slip.get("_faces").size() == 1, "and one again alone")
