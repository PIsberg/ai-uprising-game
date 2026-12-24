extends Node3D
## AttentionHead: the eye that burns whatever moves in its light.
##   the clock is up 6 s before it looks; a surge or a death shuts it
##   who stands in the light is left alone, who walks is struck, a crouched step takes
##     longer, one step is forgiven, and in the shade anyone may walk
##   10 robot types that walk without it stand where they are while they are lit; the
##     three that leap do not, and burn; one in the shade walks on
##   a thrown robot is burned, for the player who threw it, and three are ATTENTION IS
##     ALL YOU NEED; the player's own (hijacked) are left alone
## Then the Hollow: light and shade both, and how far the shade is.
##   godot --headless --path . --audio-driver Dummy res://tests/attention_head_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
## The Hollow's robots, and others that move in ways of their own.
## (A mender only goes where somebody is hurt.)
const TYPES := ["alien", "android", "quantizer", "brute", "gunner", "sniper", "drone", "gunslinger",
	"hunter", "warbot"]
const LEAPERS := ["skitter", "dog", "ravager"]

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _w: AttentionHead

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

func _solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := (LevelBuilder.enemy_scene(kind) as PackedScene).instantiate() as EnemyBase
	add_child(e)
	e.global_position = at
	return e

func _clear() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _ticks(3)

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

## It looks for as long as it does, with the player walking `v` for `secs` of it.
## Returns how often they were struck.
func _look_at_walk(from: Vector3, v: Vector3, secs: float) -> int:
	var hits := [0]
	var count := func(who: Node3D) -> void: hits[0] += int(who == _p)
	_w.burned.connect(count)
	_p.global_position = from
	_w._spare.clear()
	_w._start()
	var at := from
	while _w.looking():
		if secs > 0.0:
			secs -= get_physics_process_delta_time()
			at += v * get_physics_process_delta_time()
		_p.global_position = at
		_p.rotation.y += 0.1 # turning is not walking
		await get_tree().physics_frame
	_w.burned.disconnect(count)
	return hits[0]

func _wake(e: EnemyBase) -> void:
	await _ticks(6)
	e.set("target", _p)
	e.hear(_p.global_position, _p)

## How far a robot of `kind` gets from where it was in the four seconds of a look, with
## the eye on it or not, and how often it was burned. The player circles 20 m off, out
## of anybody's ease.
func _roam_of(kind: String, watched: bool) -> Array:
	_p.global_position = Vector3(-34, 0, -4)
	var e := _robot(kind, Vector3(-14, 0.1, -4))
	await _wake(e)
	e.hp.max_health = 5000.0
	e.hp.current_health = 5000.0
	await _ticks(100)
	var struck := [0]
	var count := func(_who: Node3D) -> void: struck[0] += 1
	_w.burned.connect(count)
	if watched:
		_w._start()
	await _ticks(40) # a stride, a lunge or a landing it was in the middle of
	var from := e.global_position
	var most := 0.0
	for i in 225:
		most = maxf(most, Vector2(e.global_position.x - from.x, e.global_position.z - from.z).length())
		await get_tree().physics_frame
	_w.burned.disconnect(count)
	await _until(func() -> bool: return not _w.looking(), 6.0)
	await _clear()
	return [most, struck[0]]

func _run() -> void:
	seed(5)
	add_to_group("holds_events") # a surprise event turns a robot rogue or sends it running
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.set_state(GameState.State.PLAYING)
	_solid(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_solid(Vector3(0, 4, 30), Vector3(1, 8, 40)) # a wall across its heading, from z 10 to 50
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-60, 0, -60), Vector3(-1, 0, -60), Vector3(60, 0, -60),
		Vector3(-60, 0, 9), Vector3(-1, 0, 9), Vector3(60, 0, 9), Vector3(-60, 0, 60), Vector3(-1, 0, 60)])
	nm.add_polygon(PackedInt32Array([0, 1, 4, 3]))
	nm.add_polygon(PackedInt32Array([1, 2, 5, 4]))
	nm.add_polygon(PackedInt32Array([3, 4, 7, 6]))
	region.navigation_mesh = nm
	add_child(region)
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_p.set_physics_process(false)
	_hp = _p.get("hp") as Damageable
	_hp.max_health = 1000.0
	_hp.current_health = 1000.0
	_w = AttentionHead.new()
	_w.heading = Vector3(1, 0, 0).rotated(Vector3.UP, -deg_to_rad(AttentionHead.BESIDE))
	_w.first = 7.5
	add_child(_w)

	print("[the round]")
	await _ticks(10)
	var face: Dictionary = _w.clock.faces[0]
	_check(not face["box"].visible, "nothing on the screen while it is far off")
	await _until(func() -> bool: return face["box"].visible, 3.0)
	var up := GameState.game_time()
	await _until(func() -> bool: return _w.state == AttentionHead.Is.OPENING, 8.0)
	var opening := GameState.game_time()
	await _until(_w.looking, 4.0)
	_check(absf(GameState.game_time() - up - AttentionHead.SOON) < 0.4 and GameState.game_time() - opening > 2.3, "the clock is up 6 s before it looks, and the lid takes over two of them", "(%.1f, %.1f)" % [GameState.game_time() - up, GameState.game_time() - opening])
	var t0 := GameState.game_time()
	await _until(func() -> bool: return not _w.looking(), 8.0)
	_check(absf(GameState.game_time() - t0 - _w.look) < 0.2 and _w._left > 20.0, "it looks for four and a half, and is gone for most of a minute's half")

	print("[a player]")
	_check(_w.sees(Vector3(-10, 0, 0)) and _w.sees(Vector3(-20, 0, 30)) and not _w.sees(Vector3(-2, 0, 30)), "light in the open, shade behind a wall")
	var walk := Vector3(0, 0, 5.5)
	var n: int = await _look_at_walk(Vector3(-10, 0, -10), Vector3.ZERO, 0.0)
	_check(n == 0, "who stands still and looks about is left alone")
	var had := _hp.current_health
	n = await _look_at_walk(Vector3(-10, 0, -20), walk, 9.0)
	_check(n >= 2 and n <= 4, "who walks on in the light is struck", "(%d times)" % n)
	_check(is_equal_approx(had - _hp.current_health, n * AttentionHead.BURN), "for so much each", "(%.0f)" % (had - _hp.current_health))
	n = await _look_at_walk(Vector3(-10, 0, -10), walk, 0.25)
	_check(n == 0, "a step too many is forgiven")
	n = await _look_at_walk(Vector3(-10, 0, -10), Vector3(0, 0, 2.4), 0.6)
	_check(n == 0, "and a crouched one gets further")
	n = await _look_at_walk(Vector3(-2, 0, 20), walk, 9.0)
	_check(n == 0, "in the shade anyone may walk")

	print("[robots]")
	_p.global_position = Vector3(-10, 0, 0)
	_hp.max_health = 1.0e6
	_hp.current_health = 1.0e6
	for kind: String in TYPES + LEAPERS:
		# Without it first: a robot that stands anyway proves nothing.
		var free := await _roam_of(kind, false)
		var held := await _roam_of(kind, true)
		var note := "(%.1f m without it, %.2f m under it, burned %d times)" % [free[0], held[0], held[1]]
		if kind in LEAPERS:
			_check(held[1] >= 1, "%s cannot help itself" % kind, note)
		else:
			_check(free[0] > 0.7 and held[0] < free[0] * 0.3 and held[1] <= 1, "%s stands where it is" % kind, note)
	# What it does to one it strikes: neither the stagger it gives nor the shield it heats
	# may get that robot burned again (a brute in 1 look of 4 rushed for it, and burned on).
	var slid := _robot("brute", Vector3(-14, 0.1, -4))
	await _wake(slid)
	slid.hp.max_health = 5000.0
	slid.hp.current_health = 5000.0
	var strikes := [0]
	var tally := func(_who: Node3D) -> void: strikes[0] += 1
	_w.burned.connect(tally)
	_w._start()
	var at := slid.global_position
	for i in 78: # 1.3 s
		at.x -= 4.0 * get_physics_process_delta_time()
		slid.global_position = at
		slid.rotation.y = atan2(-_w._to.x, -_w._to.z) # the shield towards the light
		await get_tree().physics_frame
	_check(strikes[0] == 1, "one that slides on is struck once, not again for the stagger", "(%d)" % strikes[0])
	_check(slid.get("_provoked") == 0.0, "and its shield is not provoked by a light")
	for i in 3:
		_w._burn(slid)
		await _ticks(20)
	_check(slid.get("_provoked") == 0.0 and slid.get("rush") == 0, "however often it burns")
	_w.burned.disconnect(tally)
	await _until(func() -> bool: return not _w.looking(), 6.0)
	await _clear()
	var went := {}
	for watched: bool in [false, true]:
		var shy := _robot("brute", Vector3(-5, 0.1, 44))
		_p.global_position = Vector3(-5, 0, 14)
		await _wake(shy)
		await _ticks(30)
		if watched:
			_w._start()
		var set_off := shy.global_position
		var most := 0.0
		for i in 240:
			most = maxf(most, shy.global_position.distance_to(set_off))
			await get_tree().physics_frame
		went[watched] = most
		await _until(func() -> bool: return not _w.looking(), 6.0)
		await _clear()
	_check(went[true] > 2.0 and went[true] > went[false] * 0.6, "one in the shade walks on", "(%.1f m, %.1f without it)" % [went[true], went[false]])

	print("[make them move]")
	_p.global_position = Vector3(-14, 0, 0)
	var words := []
	GameState.environmental_kill.connect(func(kind: String, _a: Vector3) -> void: words.append(kind))
	var all := [0]
	GameState.all_you_need.connect(func() -> void: all[0] += 1)
	var score := GameState.score
	var trio: Array[EnemyBase] = []
	for k in 3:
		trio.append(_robot("android", Vector3(-10, 0.1, -6 + k * 6)))
	var mine := _robot("android", Vector3(-20, 0.1, 0))
	await _ticks(20)
	mine.hijack(60.0)
	_w._start()
	await _ticks(20)
	for e in trio:
		e.launch(Vector3(5, 5, 0), 0.8)
	mine.launch(Vector3(-5, 5, 0), 0.8)
	await _ticks(50)
	_check(trio.all(func(e: Variant) -> bool: return not is_instance_valid(e) or not (e as EnemyBase).hp.is_alive()), "three thrown into its look are burned")
	_check(words.count("attention") == 3 and GameState.score > score, "and paid for", str(words))
	_check(all[0] == 1, "ATTENTION IS ALL YOU NEED, once")
	_check(is_instance_valid(mine) and mine.hp.is_alive(), "a hijacked one is left alone")
	await _clear()

	print("[one thing at a time]")
	_w._start()
	GameState.player_died.emit()
	_check(_w.state == AttentionHead.Is.SHUT and _w._left > 10.0, "a death shuts it")
	GameState.set_state(GameState.State.PLAYING)
	_w._start()
	var surge := FloodSurge.new()
	surge.beds = [{"pos": Vector3(60, 0, 60), "size": Vector2(4, 4)}]
	surge.task_id = "never"
	add_child(surge)
	await _ticks(4)
	_check(_w.state == AttentionHead.Is.SHUT, "so does a surge that is on its way")
	_w._left = 0.5
	await _ticks(20)
	_check(_w.state == AttentionHead.Is.SHUT, "and it stays shut till the beds stand")
	await _until(func() -> bool: return not surge.coming(), 8.0)
	_check(await _until(func() -> bool: return _w.state == AttentionHead.Is.OPENING, 10.0), "then it comes")
	_w.queue_free()
	surge.queue_free()
	_p.queue_free()
	await _ticks(3)
	await _hollow()
	_done()

func _hollow() -> void:
	print("[the Hollow]")
	var lvl: Node = (load("res://scenes/levels/level_alien.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var w := AttentionHead.now
	_check(w != null, "it hangs there")
	if w == null:
		return
	var mark := lvl.find_child("Landmark", true, false) as Node3D
	var flat := Vector3(w._to.x, 0, w._to.z).normalized()
	var off := rad_to_deg(flat.angle_to(Vector3(mark.global_position.x, 0, mark.global_position.z).normalized())) if mark else -1.0
	_check(absf(off - AttentionHead.BESIDE) < 2.0, "beside the dish, not over its sign", "(%.0f degrees)" % off)
	var half: Vector2 = LevelDefs.get_def("alien")["floor_size"] * 0.5
	var spots: Array[Vector3] = []
	var shade: Array[Vector3] = []
	var space := get_world_3d().direct_space_state
	for x in range(-int(half.x) + 3, int(half.x) - 2, 4):
		for z in range(-int(half.y) + 3, int(half.y) - 2, 4):
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 1.6, z), Vector3(x, -1, z), 1))
			if hit.is_empty() or hit["position"].y > 0.4:
				continue
			spots.append(Vector3(x, 0, z))
			if not w.sees(Vector3(x, 0, z)):
				shade.append(Vector3(x, 0, z))
	var ways: Array[float] = []
	for s in spots:
		var d := INF
		for c in shade:
			d = minf(d, s.distance_to(c))
		ways.append(d)
	ways.sort()
	_check(shade.size() > spots.size() * 0.08 and shade.size() < spots.size() * 0.6, "light and shade both", "(%d of %d places in the shade)" % [shade.size(), spots.size()])
	print("  to the nearest shade: median %.0f m, nine in ten %.0f, farthest %.0f" % [ways[ways.size() / 2], ways[int(ways.size() * 0.9)], ways[-1]])
	LevelIds.unload(lvl)
	await _ticks(3)
