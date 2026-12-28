extends Node3D
## Probe: NextToken, the Foundry that completes your sentence.
## model: it learns a habit, unlearns it, and its odds add up to one · words: what the real player
## does with the real keys is taken down as that · aim: a gunner's rounds find a player who does what
## is expected of them, and none finds one who does not · wrong: only in a fight and only when it
## was sure; it pays, its robots go slow and soft, and are themselves again after · floor: the
## sentence stands behind a player and ahead of them · deep: it needs less to be sure in the
## purge · level: the real one has it, and says so round the core.
##   godot --headless --path . --audio-driver Dummy res://tests/next_token_probe.tscn [-- only=aim,wrong]

const PLAYER := preload("res://scenes/player/player.tscn")
const LevelIds := preload("res://tests/level_ids.gd")
const W := NextToken.Word

var ok := true
var _only: PackedStringArray = []
var player: CharacterBody3D
var nt: NextToken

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
	seed(7)
	_box(Vector3(0, -0.5, 0), Vector3(300, 1, 300))
	for part: String in ["model", "words", "aim", "others", "wrong", "floor", "deep"]:
		if _only.is_empty() or _only.has(part):
			await call("_" + part)
	if _only.is_empty() or _only.has("level"):
		await _level()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _model() -> void:
	var m := NextToken.Model.new()
	var before := m.next(m.past)
	var all := 0.0
	for x in before:
		all += x
	_check(absf(all - 1.0) < 0.001, "its odds add up to one before it has read a word", "(%.3f)" % all)
	for i in 8:
		for w: int in [W.LEFT, W.LEFT, W.RIGHT]:
			m.read(w)
	m.read(W.LEFT)
	m.read(W.LEFT)
	var p := m.next(m.past)
	_check(NextToken.likeliest(p) == W.RIGHT and p[W.RIGHT] > 0.7, "left, left, right eight times over: after two lefts it expects right", "(%.2f)" % p[W.RIGHT])
	all = 0.0
	for x in p:
		all += x
	_check(absf(all - 1.0) < 0.001, "and they still add up", "(%.3f)" % all)
	# The same three steps, thirty times with one end and then with another.
	var old := NextToken.Model.new()
	for i in 30:
		for w: int in [W.LEFT, W.LEFT, W.LEFT, W.RIGHT]:
			old.read(w)
	var n := 0
	while n < 40:
		n += 1
		for w: int in [W.LEFT, W.LEFT, W.LEFT]:
			old.read(w)
		if NextToken.likeliest(old.next(old.past)) == W.BACK:
			break
		old.read(W.BACK)
	_check(n <= 9, "a new habit replaces the old one", "(after %d times)" % n)
	# Somebody who throws dice is worth nothing to it.
	var dice := NextToken.Model.new()
	var sure := 0
	for i in 200:
		dice.read(randi() % 4)
		var q := dice.next(dice.past)
		if i > 40 and q[NextToken.likeliest(q)] >= NextToken.SURE:
			sure += 1
	_check(sure < 40, "of somebody who throws dice it is seldom sure", "(%d of 160)" % sure)

func _words() -> void:
	await _start()
	for c: Array in [["move_forward", W.RUN], ["move_back", W.BACK], ["move_left", W.LEFT], ["move_right", W.RIGHT]]:
		player.rotation.y = randf() * TAU
		Input.action_press(c[0])
		await _for(0.5)
		_check(NextToken.doing(player) == c[1], "%s is%s" % [c[0], NextToken.WORDS[c[1]]], "(%s )" % NextToken.WORDS[NextToken.doing(player)])
		Input.action_release(c[0])
		await _for(0.5)
	_check(NextToken.doing(player) == W.WAIT, "standing is wait")
	Input.action_press("crouch")
	await _for(0.3)
	_check(NextToken.doing(player) == W.DUCK, "crouching is duck")
	Input.action_release("crouch")
	await _for(0.4)
	var got: Array[int] = []
	var note := func(_r: NextToken.Reader, w: int) -> void: got.append(w)
	nt.wrote.connect(note)
	Input.action_press("move_forward")
	await _for(1.0)
	Input.action_press("jump")
	await _ticks(2)
	Input.action_release("jump")
	await _for(1.0)
	Input.action_release("move_forward")
	_check(got.has(W.JUMP) and got.has(W.RUN) and got.size() >= 4 and got.size() <= 5, "a jump in a run is a word of its own", str(got))
	nt.wrote.disconnect(note)
	var was := TranslationServer.get_locale()
	TranslationServer.set_locale("es")
	_check(range(NextToken.WORDS.size()).all(func(i: int) -> bool: return tr(NextToken.WORDS[i]) != NextToken.WORDS[i]), "it reads Spanish too", str(NextToken.WORDS.map(func(w: String) -> String: return tr(w))))
	TranslationServer.set_locale(was)
	await _stop()

## A gunner's rounds, one every six ticks for `secs`, while `during` moves the player.
func _under_fire(g: EnemyBase, secs: float) -> Array:
	var hp := player.get("hp") as Damageable
	var hits := [0, 0]
	var count := func(_a: float, _s: Node) -> void: hits[0] += 1
	hp.damaged.connect(count)
	var n := 0
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		g.global_position = Vector3(player.global_position.x, 0.05, -16.0)
		if n % 6 == 0:
			hits[1] += 1
			g.call("_fire_one")
		n += 1
		hp.current_health = hp.max_health
		await get_tree().physics_frame
	await _for(0.8)
	hp.damaged.disconnect(count)
	return hits

func _gunner() -> EnemyBase:
	var g := (load("res://scenes/enemies/gunner.tscn") as PackedScene).instantiate() as EnemyBase
	g.position = Vector3(0, 0.05, -16)
	add_child(g)
	g.set_physics_process(false)
	g.target = player
	g.state = EnemyBase.State.ATTACK
	return g

func _aim() -> void:
	# Along a line for 3 s, with nobody reading and with the Foundry.
	var share := []
	var was: int = GameState.difficulty
	for tier in [1, 0, 1, 2]:
		var reads: bool = not share.is_empty()
		GameState.difficulty = tier
		await _start(reads)
		player.global_position = Vector3(-40, 0.05, 0)
		player.rotation.y = 0.0
		var g := _gunner()
		Input.action_press("move_right")
		await _for(2.6)
		if reads:
			_check(nt.readers[0].sure and nt.readers[0].word == W.RIGHT, "two and a half seconds to the right and it is sure of it", "(%.2f)" % nt.readers[0].odds[W.RIGHT])
		var h := await _under_fire(g, 3.0)
		share.append(float(h[0]) / h[1])
		Input.action_release("move_right")
		if reads and tier == 1:
			# Once more, and this time they stop dead: who aims at them would hit.
			await _for(1.0)
			player.global_position = Vector3(-40, 0.05, 0)
			Input.action_press("move_right")
			await _until(func() -> bool: return nt.readers[0].sure and nt.readers[0].word == W.RIGHT and nt.readers[0].rest <= 0.0, 6.0)
			await _for(0.3)
			Input.action_release("move_right")
			_check(await _until(func() -> bool: return nt.readers[0].miss > 0.0, 1.0), "stopping dead surprises it")
			var gap := 0.0
			h = await _under_fire(g, NextToken.LOST - 0.9)
			gap = nt.readers[0].ghost.distance_to(player.global_position)
			# The first of them leaves while the ghost is still beside the player.
			_check(h[0] <= 2 and h[1] > 12, "and its rounds go where they would have been", "(%d of %d hit, the ghost is %.0f m off)" % [h[0], h[1], gap])
			await _until(func() -> bool: return nt.readers[0].miss <= 0.0, 4.0)
			h = await _under_fire(g, 1.5)
			_check(h[0] >= 2, "and once it has read on they find who stands there", "(%d of %d)" % h)
		g.free()
		await _stop()
	_check(share[0] < 0.15, "a gunner alone misses who runs across", "(%d%%)" % roundi(share[0] * 100.0))
	GameState.difficulty = was
	_check(share[2] > 0.35 and share[3] > share[1] and share[1] < 0.5, "with the Foundry it hits them, and more the harder the game",
		"(%d, %d and %d%%)" % share.slice(1).map(func(x: float) -> int: return roundi(x * 100.0)))

## The OPTIC's beam and the SERVER's cleaver do not go through scatter_aim.
func _others() -> void:
	await _start()
	var r := nt.readers[0]
	player.global_position = Vector3(0, 0.05, 0)
	var s := (load("res://scenes/enemies/server.tscn") as PackedScene).instantiate() as EnemyServer
	s.position = Vector3(0, 0.05, -14)
	add_child(s)
	s.set_physics_process(false)
	s.target = player
	await _ticks(3)
	player.velocity = Vector3(6, 0, 0)
	_check(absf(_thrown_at(s).x) < 0.5, "a SERVER throws at who stands there")
	r.sure = true
	var lead := _thrown_at(s).x
	_check(lead > 2.0 and lead < 7.0, "while the Foundry is sure it throws where they will be", "(%.1f m ahead)" % lead)
	r.ghost = Vector3(8, 0.05, 0)
	r.miss = NextToken.LOST
	_check(absf(_thrown_at(s).x - 8.0) < 0.5, "and perplexed at who they would have been", "(%.1f m)" % _thrown_at(s).x)
	s.free()
	# A GROKKING elite that has understood them reads no predictions: it leads once, not twice.
	var g := (load("res://scenes/enemies/gunner.tscn") as PackedScene).instantiate() as EnemyGunner
	Elite.apply(g, "grokking")
	g.position = Vector3(0, 0.05, -14)
	add_child(g)
	g.set_physics_process(false)
	g.target = player
	await _ticks(3)
	g.curve.got = true
	for lost: float in [0.0, NextToken.LOST]:
		r.sure = true
		r.miss = lost
		player.velocity = Vector3(6, 0, 0)
		var from := g.muzzle.global_position
		var dir := g.scatter_aim((player.global_position + Vector3.UP - from).normalized())
		var x := from.x + dir.x * (player.global_position.z - from.z) / dir.z
		var there := 6.0 * from.distance_to(player.global_position) / g.proj_speed
		_check(absf(x - there) < 0.4, "a robot that has grokked goes by itself, not by the Foundry", "(%.1f m ahead, %.1f to go)" % [x, there])
	g.free()
	var o := (load("res://scenes/enemies/optic.tscn") as PackedScene).instantiate() as EnemyOptic
	o.position = Vector3(0, 0.05, -10)
	add_child(o)
	o.set_physics_process(false)
	o.target = player
	await _ticks(3)
	var hp := player.get("hp") as Damageable
	for perplexed in [true, false]:
		hp.current_health = hp.max_health
		r.ghost = Vector3(8, 0.05, 0)
		o._begin_beam()
		while o._beaming():
			player.velocity = Vector3.ZERO
			r.miss = 1.0 if perplexed else 0.0
			o._process_beam(1.0 / 60.0)
		var hurt := hp.max_health - hp.current_health
		if perplexed:
			_check(hurt == 0.0 and rad_to_deg(o._beam_dir.angle_to(Vector3(8, 0, 10))) < 6.0, "a perplexed OPTIC cuts at who they would have been", "(%.1f)" % hurt)
		else:
			_check(hurt > 1.0, "one that is not cuts who stands there", "(%.1f)" % hurt)
	o.free()
	await _stop()

## Where on the player's line (z = 0) the cleaver `s` throws now comes down, but for its fall.
func _thrown_at(s: EnemyServer) -> Vector3:
	s._release_cleaver()
	var c := get_children().filter(func(n: Node) -> bool: return n is ThrownCleaver)[0] as ThrownCleaver
	var at := c.global_position + c.velocity * (-c.global_position.z / c.velocity.z)
	c.free()
	return at

func _wrong() -> void:
	await _start()
	var r := nt.readers[0]
	Input.action_press("move_right")
	await _for(2.6)
	Input.action_release("move_right")
	Input.action_press("move_left")
	await _for(0.6)
	_check(r.miss <= 0.0, "with nobody in the fight it does not matter")
	Input.action_release("move_left")
	var g := _gunner()
	var far := _gunner()
	far.global_position = Vector3(0, 0.05, -70)
	var had := g.hp.current_health
	g.hp.apply_damage(10.0, null)
	var plain := had - g.hp.current_health
	Input.action_press("move_right")
	await _until(func() -> bool: return r.sure and r.word == W.RIGHT and r.heard and r.rest <= 0.0, 12.0)
	var score := GameState.score
	var pays := [0]
	var note := func(kind: String, _at: Vector3) -> void: pays[0] += int(kind == "perplexed")
	GameState.environmental_kill.connect(note)
	await _for(0.3)
	Input.action_release("move_right")
	Input.action_press("move_left")
	await _until(func() -> bool: return r.miss > 0.0, 1.0)
	_check(r.miss > 0.0 and pays[0] == 1 and GameState.score - score == GameState.PERPLEXED_BONUS, "in one it does, and it pays", "(%d)" % (GameState.score - score))
	_check(is_equal_approx(g.pace, NextToken.SLOW) and is_equal_approx(g.hp.soak, NextToken.SOFT), "the robot that read along is slow and easy to hurt")
	_check(is_equal_approx(far.pace, 1.0), "one 70 m off never noticed")
	had = g.hp.current_health
	g.hp.apply_damage(10.0, null)
	_check(had - g.hp.current_health >= plain * 2.0, "a hit does at least twice what it did", "(%.0f, %.0f)" % [plain, had - g.hp.current_health])
	_check(r.body != null and r.body.visible, "who they would have been runs on")
	for i in 5: # left, right, left, right: it cannot be surprised every step
		Input.action_release("move_left")
		Input.action_press("move_right")
		await _for(0.45)
		Input.action_release("move_right")
		Input.action_press("move_left")
		await _for(0.45)
	_check(pays[0] == 1, "it has to have read on before it can be surprised again", "(%d)" % pays[0])
	Input.action_release("move_left")
	_check(is_equal_approx(g.pace, 1.0) and is_equal_approx(g.hp.soak, 1.0) and not r.body.visible, "and then everything is as it was")
	GameState.environmental_kill.disconnect(note)
	g.free()
	far.free()
	await _stop()

func _floor() -> void:
	await _start()
	player.global_position = Vector3(0, 0.05, 60)
	player.rotation.y = 0.0
	var r := nt.readers[0]
	Input.action_press("move_forward")
	await _for(4.0)
	var behind := r.tiles.filter(func(t: NextToken.Tile) -> bool: return t.visible and t.global_position.z > player.global_position.z - 1.0)
	_check(behind.size() >= 6 and behind.all(func(t: NextToken.Tile) -> bool: return t.ink.text == " run"), "what they did stands on the floor behind them", "(%d words)" % behind.size())
	var ahead := r.ahead.filter(func(t: NextToken.Tile) -> bool: return t.visible)
	_check(ahead.size() == 3 and ahead.all(func(t: NextToken.Tile) -> bool: return t.ink.text.begins_with(" run ") and t.global_position.z < player.global_position.z + 3.0), "what they will do ahead", str(ahead.map(func(t: NextToken.Tile) -> String: return t.ink.text)))
	_check(nt.share(r) > 0.5 and nt.perplexity(r) < 2.0, "somebody who only runs is easy to read", "(%d%%, perplexity %.1f)" % [roundi(nt.share(r) * 100.0), nt.perplexity(r)])
	await _for(4.0)
	_check(r.tiles.size() == 14, "it uses the same paper again")
	Input.action_release("move_forward")
	await _stop()

func _deep() -> void:
	GameState.reset_tasks()
	GameState.register_task("weights", "w")
	GameState.register_task("purge", "p")
	await _start()
	nt.deep_after = "weights"
	nt.deep_until = "purge"
	await _ticks(2)
	_check(not nt.deep and is_equal_approx(nt.sure_at(), NextToken.SURE), "until the weights are out it needs 60%")
	GameState.complete_task("weights")
	await _ticks(2)
	_check(nt.deep and nt.sure_at() < NextToken.SURE and nt.beat() < NextToken.BEAT, "in the purge it reads faster and needs less")
	GameState.complete_task("purge")
	await _ticks(2)
	_check(not nt.deep, "after it no longer")
	GameState.reset_tasks()
	await _stop()

func _level() -> void:
	var lvl := (load("res://scenes/levels/level_gpt.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _for(1.5)
	var n := NextToken.now
	_check(n != null and n.readers.size() == 1, "the Foundry reads its player")
	_check(n._says.size() == 3 and n._says[0].text != "" and n._says[1].text != "", "and says round the core what it expects", str(n._says.map(func(l: Label3D) -> String: return l.text)))
	var space := get_world_3d().direct_space_state
	var free := 0
	for i in 16:
		var q := PhysicsRayQueryParameters3D.create(n._halo.global_position + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0) * 2.5, n._halo.global_position + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0) * 12.0, 1)
		free += int(space.intersect_ray(q).is_empty())
	_check(free >= 10, "where it can be read from most of the hall", "(%d of 16)" % free)
	_check(n.deep_after != "" and GameState.level_tasks.any(func(t: Dictionary) -> bool: return t.get("id", "") == n.deep_after) and GameState.level_tasks.any(func(t: Dictionary) -> bool: return t.get("id", "") == n.deep_until), "its two tasks are the level's")
	LevelIds.unload(lvl)
	await _ticks(3)
	_check(NextToken.now == null, "with the level it goes")

func _start(reads := true) -> void:
	player = PLAYER.instantiate()
	add_child(player)
	(player.get("hp") as Damageable).floor_health = 40.0
	if reads:
		nt = NextToken.new()
		add_child(nt)
	await _ticks(3)

func _stop() -> void:
	for a in ["move_left", "move_right", "move_forward", "move_back", "jump", "crouch"]:
		Input.action_release(a)
	if is_instance_valid(nt):
		nt.free()
	player.free()
	await _ticks(2)

func _box(at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = at
	add_child(b)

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
