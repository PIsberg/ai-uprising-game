extends Node3D
## SaveState: a high-value target keeps a save of itself.
##   it comes with one, which is no robot: nothing counts it, a player's shot meets it, nobody bumps into it
##   brought down it is put back there, with the health it had then; without one it dies for good
##   it makes the next standing still; hurt by 15 % of its health in that time (or stunned) the save is
##     corrupt, and what comes out of it falls apart and pays
##   the save can be shot; it has room for three; a HIJACK burns out for good; ice lets go of it
##   a flyer is put back in the air, a HIVE's shield and a BRUTE's do not save it from a corrupt save
##   every target of the campaign has one
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/save_state_probe.tscn

const Rows := preload("res://tests/level_ids.gd")

var _fails: Array[String] = []
var _player: CharacterBody3D
var _died := 0
var _words: Array[String] = []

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

## A target of `kind` at `at`, its own save made; `fights`: it has seen the player.
func _target(kind: String, at: Vector3, fights := false, room := SaveState.SAVES) -> SaveState:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	add_child(e)
	_died = 0
	e.hp.died.connect(func(_s: Node) -> void: _died += 1)
	var r := SaveState.new()
	r.robot = e
	r.room = room
	add_child(r)
	await _ticks(16)
	if fights:
		_wake(r)
	return r

func _wake(r: SaveState) -> void:
	r.robot.target = _player
	r.robot.set_state(EnemyBase.State.CHASE)

## It has waited long enough (one case below waits the whole of it).
func _soon(r: SaveState) -> void:
	r._since = SaveState.EVERY - 0.2

func _saves(r: SaveState) -> bool:
	return r._writing != null

func _gone(r: SaveState) -> void:
	if is_instance_valid(r):
		if is_instance_valid(r.robot):
			r.robot.queue_free()
		r.queue_free()
	await _ticks(3)

func _shot_at(at: Vector3, from: Vector3) -> Node:
	var q := PhysicsRayQueryParameters3D.create(from, at, 1 | 4)
	return HitShell.ray(get_world_3d().direct_space_state, q).get("collider") as Node

func _run() -> void:
	seed(4)
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(160, 1, 160)
	cs.shape = box
	floor_body.add_child(cs)
	add_child(floor_body)
	floor_body.global_position = Vector3(0, -0.5, 0)
	_player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_player)
	_player.global_position = Vector3(0, 0, 22)
	_player.set_physics_process(false) # held where the probe puts it
	(_player.get_node("Damageable") as Damageable).invulnerable = true
	GameState.environmental_kill.connect(func(kind: String, _at: Vector3) -> void: _words.append(kind))
	var medal := [0]
	GameState.corrupt_save.connect(func() -> void: medal[0] += 1)
	await _ticks(3)

	print("[it comes with a save]")
	var home := Vector3(0, 0, 0)
	var r := await _target("android", home)
	var e := r.robot
	var full := e.hp.max_health
	_check(r.save != null and not r.save.spoilt and r.room == 2, "one is there, two to go", "(%d)" % r.room)
	_check(r.save.global_position.distance_to(home) < 0.5, "where it stood")
	_check(not r.save.is_in_group("enemy") and r.save.is_in_group("shot_panel"), "it is no robot")
	e.global_position = Vector3(9, 0, 0)
	await _ticks(2)
	_check(_shot_at(r.save.global_position + Vector3.UP, _player.global_position + Vector3.UP) == r.save, "a shot meets it")
	_check(e.collision_mask & r.save.collision_layer == 0 and _player.collision_mask & r.save.collision_layer == 0, "and nobody bumps into it")
	_check(not r.save.find_children("*", "MeshInstance3D", true, false).is_empty(), "it looks like the robot", "(%d meshes)" % r.save.find_children("*", "MeshInstance3D", true, false).size())

	print("[brought down]")
	e.hp.apply_damage(full * 0.4, _player)
	e.hp.apply_damage(9999.0, _player)
	await _ticks(2)
	_check(_died == 0 and e.phased and not e.is_in_group("enemy"), "it is gone and has not died")
	_check(await _until(func() -> bool: return not e.phased, 1.0), "and back at once")
	_check(e.global_position.distance_to(home) < 0.6 and is_equal_approx(e.hp.current_health, full), "at its save, with the health of then", "(%s, %.0f of %.0f)" % [e.global_position, e.hp.current_health, full])
	_check(r.save == null and r.times == 1 and e.is_in_group("enemy"), "the save is used up")
	await _ticks(12)
	e.hp.apply_damage(9999.0, _player)
	await _ticks(2)
	_check(_died == 0 and is_equal_approx(e.hp.current_health, full), "nothing takes it for the first moments")
	await _ticks(int(SaveState.FRESH * 60.0) + 2)
	e.hp.apply_damage(9999.0, _player)
	await _ticks(2)
	_check(_died == 1, "without a save it dies")
	await _gone(r)

	print("[it saves]")
	r = await _target("android", home, true)
	e = r.robot
	r._drop_save()
	e.hp.apply_damage(e.hp.max_health * 0.3, _player)
	_check(await _until(_saves.bind(r), SaveState.EVERY + 1.0), "%.0f s without one and it makes the next" % SaveState.EVERY)
	await _ticks(30)
	var stood := e.global_position
	e.hp.apply_damage(e.hp.max_health * 0.1, _player)
	var t0 := GameState.game_time()
	var was := e.hp.current_health
	_check(await _until(func() -> bool: return r.save != null, 4.0), "in %.1f s" % (GameState.game_time() - t0 + 0.5))
	_check(e.global_position.distance_to(stood) < 0.4 and r.save.global_position.distance_to(e.global_position) < 0.1, "standing still", "(%.2f m)" % e.global_position.distance_to(stood))
	_check(not r.save.spoilt and is_equal_approx(r.save.health, was), "10 % of its health do not spoil it, and it is written down as it is", "(%.0f of %.0f)" % [r.save.health, e.hp.max_health])
	_check(e.driver == null, "and it fights on")
	e.hp.apply_damage(9999.0, _player)
	await _until(func() -> bool: return r.times == 1, 2.0)
	_check(is_equal_approx(e.hp.current_health, was), "that is what is put back", "(%.0f)" % e.hp.current_health)

	print("[hurt while it saves]")
	_wake(r)
	t0 = GameState.game_time()
	_check(await _until(_saves.bind(r), SaveState.EVERY + 1.0) and GameState.game_time() - t0 < SaveState.AGAIN + 0.5, "put back, it saves again soon", "(%.1f s)" % (GameState.game_time() - t0))
	e.hp.apply_damage(e.hp.max_health * 0.16, _player)
	await _ticks(2)
	_check(r.save != null and r.save.spoilt and e.driver == null, "16 % and the save is corrupt")
	var score := GameState.score
	_words.clear()
	e.hp.apply_damage(9999.0, _player)
	_check(await _until(func() -> bool: return r.times == 2, 2.0) and _died == 0, "it is put back all the same")
	e.hp.apply_damage(9999.0, _player)
	await _ticks(2)
	_check(_died == 0, "and has a moment to find out")
	_check(await _until(func() -> bool: return _died == 1, 2.0), "and falls apart")
	_check(_words == (["corrupt"] as Array[String]) and medal[0] == 1 and GameState.score >= score + GameState.CORRUPT_BONUS, "which pays", "(%s, +%d)" % [_words, GameState.score - score])
	await _gone(r)

	print("[stunned while it saves]")
	r = await _target("android", home, true)
	r._drop_save()
	r._begin()
	await _ticks(20)
	r.robot.emp_disable(1.0)
	await _ticks(2)
	_check(r.save != null and r.save.spoilt, "an EMP spoils it too")
	await _gone(r)

	print("[the save is shot]")
	r = await _target("android", home, true)
	var lost := [0]
	r.save_lost.connect(func() -> void: lost[0] += 1)
	r.save.hp.apply_damage(SaveState.TOUGH * 0.6, _player)
	_check(r.save != null and lost[0] == 0, "it takes %.0f" % SaveState.TOUGH)
	r.save.hp.apply_damage(SaveState.TOUGH * 0.6, _player)
	await _ticks(2)
	_check(r.save == null and lost[0] == 1, "and is gone")
	r.robot.hp.apply_damage(9999.0, _player)
	await _ticks(2)
	_check(_died == 1, "and the robot with the next hit")
	await _gone(r)

	print("[one blast takes both]")
	for robot_first: bool in [true, false]:
		r = await _target("android", home, true)
		for hp: Damageable in ([r.robot.hp, r.save.hp] if robot_first else [r.save.hp, r.robot.hp]):
			hp.apply_damage(9999.0, _player)
		_check(await _until(func() -> bool: return _died == 1, 2.0), "the robot dies, %s hit first" % ("itself" if robot_first else "its save"),
			"(%.0f left, invulnerable %s)" % [r.robot.hp.current_health, r.robot.hp.invulnerable] if _died == 0 else "")
		await _gone(r)

	print("[killed while it saves]")
	r = await _target("android", home, true)
	r._drop_save()
	r._begin()
	await _ticks(10)
	r.robot.hp.apply_damage(9999.0, _player)
	await _ticks(3)
	_check(_died == 1 and r._writing == null and get_children().filter(func(c: Node) -> bool: return c is SaveState.Save and not c.is_queued_for_deletion()).is_empty(), "a save that is not done saves nobody")
	await _gone(r)

	print("[it runs out]")
	r = await _target("android", home, true)
	for i in SaveState.SAVES:
		_wake(r)
		_soon(r)
		await _until(func() -> bool: return r.save != null, 6.0)
		r.robot.hp.apply_damage(9999.0, _player)
		await _until(func() -> bool: return r.times == i + 1, 2.0)
	_check(r.times == SaveState.SAVES and _died == 0, "put back %d times" % r.times)
	_wake(r)
	_soon(r)
	_check(not await _until(func() -> bool: return r._writing != null or r.save != null, 3.0), "and it makes no more")
	await _ticks(20)
	r.robot.hp.apply_damage(9999.0, _player)
	await _ticks(3)
	_check(_died == 1, "and that was the last")
	await _gone(r)

	print("[a HIJACK]")
	r = await _target("android", home, true)
	r.robot.hijack(2.0, _player)
	_check(r.robot.hijacked and await _until(func() -> bool: return _died == 1, 4.0) and r.times == 0, "burns out for good, save or no save")
	await _gone(r)

	print("[in the ice]")
	r = await _target("android", home, true)
	var ice := IceShell.freeze(r.robot, 8.0)
	await _ticks(10)
	r.robot.hp.apply_damage(9999.0, _player)
	_check(ice != null and await _until(func() -> bool: return r.times == 1, 2.0) and r.robot.ice == null and r.robot.can_process(), "it is put back without it")
	await _ticks(20)
	_check(r.robot.driver == null, "with its legs its own")
	await _gone(r)

	print("[a flyer]")
	r = await _target("raptor", Vector3(0, 4, 0), true)
	var hung := r.save.global_position
	r.robot.global_position = Vector3(8, 2, 3)
	r.robot.hp.apply_damage(9999.0, _player)
	await _until(func() -> bool: return r.times == 1, 2.0)
	_check(hung.y > 2.0 and r.robot.global_position.distance_to(hung) < 0.8, "is put back in the air", "(%s)" % r.robot.global_position)
	await _gone(r)

	print("[behind a shield]")
	for kind: String in ["hive", "brute"]:
		r = await _target(kind, home, true)
		r._drop_save()
		r._begin()
		r._finish(true)
		r.robot.hp.current_health = 1.0
		r.robot.hp.apply_damage(900.0, _player, false, r.robot.global_position + r.robot.global_basis.z * 3.0)
		_check(await _until(func() -> bool: return _died == 1, 3.0) and r.times == 1, "a corrupt save is the end of a %s" % kind.to_upper())
		await _gone(r)

	print("[the campaign]")
	var with: Array[String] = []
	for id: String in Rows.all():
		for t: Dictionary in LevelDefs.get_def(id).get("tasks", []):
			if t.get("type", "") == "assassinate" and int(t.get("saves", SaveState.SAVES)) > 0:
				with.append(id)
	_check(with.size() >= 6, "every target has one", "(%s)" % ", ".join(with))
	var lvl: Node = (load("res://scenes/levels/level_grok.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(lvl)
	await _ticks(30)
	var there := lvl.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n is SaveState)
	_check(there.size() == 1 and (there[0] as SaveState).save != null and (there[0] as SaveState).robot.is_in_group("hvt"), "and in GROK's arena it stands")
	Rows.unload(lvl)
	await _ticks(2)
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)
