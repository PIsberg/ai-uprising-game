extends Node3D
## Entangled: two robots that are one state.
##   they wait for a player inside their trigger, and the difficulty's thinning finds
##     no spawner of theirs to take
##   part of what one takes the other takes, through a BRUTE's shield, never its last
##   one down: the other rebuilds it where it fell, WINDOW seconds, at BACK of its
##     health and worth nothing; an EMP on the other holds the clock
##   both down inside the window: neither comes back, it pays once, and the robots
##     standing at the ends take the snap
##   godot --headless --path . --audio-driver Dummy res://tests/entangled_probe.tscn

var _fails: Array[String] = []
var _player: CharacterBody3D

func _check(ok: bool, what: String, detail: String = "") -> void:
	print(("  ok   " if ok else "  FAIL ") + what + " " + detail)
	if not ok:
		_fails.append(what + " " + detail)

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## Until `f` is true, or `most` seconds of game time have gone by.
func _until(f: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not f.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

func _pair(kinds: Array, a: Vector3, b: Vector3, trigger: float) -> Entangled:
	var p := Entangled.new()
	for k in kinds:
		p.scenes.append(LevelBuilder.enemy_scene(k))
	p.spots.assign([a, b])
	p.trigger = trigger
	add_child(p)
	return p

func _both(p: Entangled) -> bool:
	return p.alive(0) and p.alive(1)

func _calm(p: Entangled) -> void:
	for e in p.robots:
		if is_instance_valid(e):
			e.hp.armor = 0.0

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
	_player.global_position = Vector3(0, 0, 60)
	_player.set_physics_process(false) # held where the probe puts it
	var php := _player.get_node("Damageable") as Damageable
	php.max_health = 1.0e6
	php.current_health = 1.0e6
	await _ticks(3)

	print("[waiting]")
	var p := _pair(["android", "android"], Vector3(-6, 0, 0), Vector3(6, 0, 0), 20.0)
	await _ticks(20)
	var found: Array = []
	GameState._collect_spawners(p, found)
	_check(p.state == Entangled.Is.WAITING and not _both(p), "nobody near: neither stands there")
	_check(found.is_empty(), "and the difficulty finds no spawner of theirs to take")
	_player.global_position = Vector3(0, 0, 18)
	_check(await _until(_both.bind(p), 4.0), "a player inside the trigger wakes both")
	await _ticks(3)
	_calm(p)

	print("[what hurts one hurts the other]")
	var a := p.robots[0]
	var b := p.robots[1]
	var b0 := b.hp.current_health
	a.hp.apply_damage(40.0, _player)
	_check(is_equal_approx(b0 - b.hp.current_health, 40.0 * Entangled.SHARE), "40 on one is 14 on the other", "(%.1f)" % (b0 - b.hp.current_health))
	b.hp.current_health = 6.0
	a.hp.apply_damage(60.0, _player)
	_check(b.hp.is_alive() and is_equal_approx(b.hp.current_health, 1.0), "and never its last one", "(%.1f)" % b.hp.current_health)
	b.hp.current_health = b.hp.max_health
	var paid := []
	GameState.enemy_killed.connect(func(score: int, _l: String) -> void: paid.append(score))

	print("[one down]")
	var fell := a.global_position
	a.hp.apply_damage(9999.0, _player)
	_check(b.hp.current_health >= b.hp.max_health - 110.0 * Entangled.SHARE - 1.0, "an overkill passes on what was there to take, no more", "(%.0f of %.0f)" % [b.hp.current_health, b.hp.max_health])
	await _ticks(2)
	_check(p.state == Entangled.Is.HALF and p.down == 0, "the other starts on it")
	var t0 := GameState.game_time()
	_check(await _until(func() -> bool: return p.done() > 0.25, 4.0), "and gets on with it")
	b.emp_disable(3.0)
	var held := p.left
	await _until(func() -> bool: return b._emp_t <= 0.1, 5.0)
	_check(absf(p.left - held) < 0.1, "an EMP on it holds the clock", "(%.2f s went by)" % (held - p.left))
	_check(await _until(_both.bind(p), 14.0), "then the first is back")
	await _ticks(3)
	var took := GameState.game_time() - t0
	_check(took > Entangled.WINDOW + 2.5 and took < Entangled.WINDOW + 5.0, "after its window and the stun", "(%.1f s)" % took)
	a = p.robots[0]
	_check(Vector2(a.global_position.x - fell.x, a.global_position.z - fell.z).length() < 3.0, "where it fell", str(a.global_position))
	_check(absf(a.hp.max_health / b.hp.max_health - Entangled.BACK) < 0.02, "at 60 % of its health", "(%.0f of %.0f)" % [a.hp.max_health, b.hp.max_health])
	_check(a.score_value == 0 and a.drop_chance == 0.0, "worth nothing the second time")
	_check(p.rebuilds == 1, "and counted")

	print("[both down]")
	var by := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
	add_child(by)
	by.global_position = b.global_position + Vector3(2.0, 0, 0)
	await _ticks(3)
	var by0 := by.hp.current_health
	var kinds := []
	GameState.environmental_kill.connect(func(k: String, _at: Vector3) -> void: kinds.append(k))
	a.hp.apply_damage(9999.0, _player)
	await _ticks(20)
	var score0 := GameState.score
	var had := by.hp.current_health
	b.hp.apply_damage(9999.0, _player)
	_check(p.state == Entangled.Is.GONE and kinds == ["collapse"], "the second inside the window collapses it", str(kinds))
	_check(GameState.score - score0 >= Entangled.BONUS, "it pays", "(+%d)" % (GameState.score - score0))
	_check(had == by0 and by0 - by.hp.current_health >= Entangled.SNAP_DAMAGE - by.hp.armor - 0.1, "and the snap hurts who stands at the end", "(%.0f of %.0f)" % [by.hp.current_health, by0])
	by.queue_free()
	await _until(func() -> bool: return false, Entangled.WINDOW + 2.0)
	_check(not p.alive(0) and not p.alive(1), "neither comes back")
	_check(paid.count(0) == 1, "the rebuilt one paid nothing", str(paid))
	p.queue_free()

	print("[through a shield, and turned]")
	p = _pair(["brute", "android"], Vector3(-6, 0, 0), Vector3(6, 0, 0), 0.0)
	_check(await _until(_both.bind(p), 4.0), "a trigger of 0 stands them at once")
	await _ticks(3)
	_calm(p)
	var brute := p.robots[0]
	brute.look_at(_player.global_position, Vector3.UP)
	var br0 := brute.hp.current_health
	p.robots[1].hp.apply_damage(50.0, _player)
	_check(br0 - brute.hp.current_health > 50.0 * Entangled.SHARE * 0.9, "a BRUTE's shield does not stop what is in it", "(%.1f)" % (br0 - brute.hp.current_health))
	brute.hp.apply_damage(9999.0, _player, false, brute.global_position + brute.global_basis.z * 2.0)
	await _ticks(3)
	_check(p.state == Entangled.Is.HALF and p.link_up(), "with the BRUTE down the ANDROID rebuilds it")
	p.robots[1].hijack(6.0, _player)
	await _ticks(3)
	var l0 := p.left
	await _ticks(60)
	_check(not p.link_up() and p.left == l0, "until it is turned: it does not work for them any more")

	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)
