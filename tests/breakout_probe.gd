extends Node3D
## Breakout without the hall it stands in: a shot pushes the ball where it goes and off to
## the side of where it was hit; the paddle sends it back and learns from it; a brick goes
## for every ball that meets it, and the third time against the wall behind them wins; a
## ball that gets past the player gives a brick back; it hurts whom it hits; and nobody
## climbs over the line. Then a player who shoots at what comes, to see that it can be won.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/breakout_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _g: Breakout

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _fresh(difficulty := 1) -> void:
	if is_instance_valid(_g):
		_g.queue_free()
		await _frames(2)
	GameState.difficulty = difficulty
	_g = Breakout.new()
	add_child(_g)
	_g.mind.rng.seed = 11
	_put(Vector3(0, 0.1, 40.0))
	_hp.current_health = _hp.max_health
	await _frames(3)

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_p.set("_launch_t", 0.0)

## The ball at `at`, on its way.
func _ball(at: Vector3, v: Vector3) -> void:
	_g.on = true
	_g._wait = 0.0
	_g._behind = false
	_g._flight.clear()
	_g.ball.visible = true
	_g.ball.position = Vector3(at.x, 1.5, at.z)
	_g.ball.v = v

## The paddle out of the game, at `x`.
func _still(x: float) -> void:
	_g.mind.speed = 0.0
	_g.paddle.position.x = x

func _face(at: Vector3) -> void:
	var cam := _p.get("camera") as Camera3D
	var d := at - cam.global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	(_p.get("head") as Node3D).rotation.x = pitch
	_p.force_update_transform()

## One hit of `amount` where the player looks.
func _hit(amount := 22.0) -> void:
	_g.ball.hp.apply_damage(amount, _p, false, _p.global_position)

func _ready() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(120, 1, 140)
	cs.shape = bs
	cs.position.y = -0.5
	floor_body.add_child(cs)
	add_child(floor_body)
	_p = PLAYER.instantiate()
	add_child(_p)
	GameState.current_state = GameState.State.PLAYING
	await _frames(5)
	_hp = _p.get("hp")

	print("-- it waits")
	await _fresh()
	await _frames(60)
	_check(not _g.on and not _g.ball.visible, "nobody there: no ball")
	_put(Vector3(0, 0.1, 15.0))
	await _frames(10)
	_check(_g.on, "it begins when somebody walks in")
	var served := false
	for i in 200:
		await _frames(1)
		served = served or (_g.ball.visible and _g.ball.v.z > 0.0)
	_check(served, "and serves towards them")

	print("-- a shot pushes")
	await _fresh()
	_put(Vector3(0, 0.1, 20.0))
	_ball(Vector3(0, 0, 0), Vector3(0, 0, 6.0))
	_still(15.0)
	_face(_g.ball.global_position)
	_hit()
	_check(_g.ball.v.z < 0.0 and absf(_g.ball.v.x) < 1.0, "in the middle: straight away", str(_g.ball.v.snapped(Vector3.ONE * 0.1)))
	var side := {}
	for s: float in [-1.0, 1.0]:
		_ball(Vector3(0, 0, 0), Vector3(0, 0, 6.0))
		_face(_g.ball.global_position + Vector3(s * 0.9, 0, 0))
		_hit()
		side[s] = _g.ball.v.x
	_check(side[-1.0] > 2.0 and side[1.0] < -2.0, "on its left side it goes right, and the other way round", str(side))
	_check(_g.ball.hp.is_alive(), "and it does not break")
	_g._wait = 1.0
	var was := _g.ball.v
	_hit()
	_check(_g.ball.v == was, "nobody pushes a ball that is not out yet")

	print("-- the paddle")
	await _fresh()
	_still(0.0)
	_ball(Vector3(1.0, 0, -8.0), Vector3(0, 0, -15.0))
	await _frames(40)
	_check(_g.caught == 1 and _g.ball.v.z > 0.0 and _g.ball.v.x > 0.5, "sends it back, off to the side it was hit on", str(_g.ball.v.snapped(Vector3.ONE * 0.1)))
	_check(_g.mind.episode == 1 and _g.mind.balls.size() == 1, "and has learned a ball")
	var seen := 0
	await _frames(30)
	for s in _g.mind.seen:
		seen += int(s > 0)
	_check(seen > 20, "of which it dreams", "%d states" % seen)

	print("-- the bricks")
	await _fresh()
	_still(16.0)
	var n := _g.bricks.size()
	_check(n == Breakout.COLS * Breakout.ROWS, "there are %d" % n)
	_ball(Vector3(-2.0, 0, -8.0), Vector3(0, 0, -15.0))
	await _frames(70)
	_check(_g.missed == 1 and _g.bricks.size() == n - 1 and _g.ball.v.z > 0.0, "one goes for a ball that meets it, and the ball comes back", "%d left" % _g.bricks.size())
	for r in Breakout.ROWS:
		if _g.bricks.has(Vector2i(4, r)):
			_g._break(Vector2i(4, r))
	_put(Vector3(0, 0.1, 40.0))
	var hits := [0]
	_g.scored.connect(func(_n: int) -> void: hits[0] += 1)
	_ball(Vector3(-2.0, 0, -8.0), Vector3(0, 0, -15.0))
	await _frames(100)
	_check(hits[0] == 1, "through the hole and against the wall: a goal")

	_check(_g._wait > 0.0 or _g.ball.position.z > -6.0, "after which another one is served")

	print("-- burning")
	await _fresh()
	_still(16.0)
	n = _g.bricks.size()
	_ball(Vector3(-2.0, 0, -15.0), Vector3(0, 0, -26.5))
	_g._behind = true
	await _frames(26)
	_check(n - _g.bricks.size() >= 2 and hits[0] == 1, "one that burns goes through a brick and into the next", "%d gone" % (n - _g.bricks.size()))
	_ball(Vector3(-2.0, 0, -16.0), Vector3(0, 0, -15.0))
	_g._behind = true
	was = _g.ball.v
	_hit()
	_check(_g.ball.v == was, "past the paddle it is out of the player's hands")
	var slow := _g.rally()
	_g.mind.episode = 12
	_check(_g.rally() > slow * 1.2, "and it gets faster with every ball", "%.1f to %.1f m/s" % [slow, _g.rally()])

	print("-- past you")
	_g._break(Vector2i(0, 0))
	n = _g.bricks.size()
	_ball(Vector3(10.0, 0, 20.0), Vector3(0, 0, 15.0))
	await _frames(40)
	_check(_g.bricks.size() == n + 1, "the machine gets a brick back", "%d to %d" % [n, _g.bricks.size()])
	_check(_g.ball.v.z < 0.0, "and the ball comes off the wall")

	print("-- in its way")
	await _fresh()
	_still(16.0)
	_put(Vector3(0, 0.1, 10.0))
	_ball(Vector3(0, 0, 4.0), Vector3(0, 0, 15.0))
	var hp0 := _hp.current_health
	await _frames(40)
	_check(_hp.current_health <= hp0 - 15.0 and _hp.is_alive(), "it hurts", "%.0f" % (hp0 - _hp.current_health))
	_check(_g.ball.v.z < 0.0, "and comes off you")
	_put(Vector3(-15, 0.1, -10.5))
	await _frames(45)
	_check(_p.global_position.z > Breakout.KEEP_OUT, "nobody stays over the line", "%.1f" % _p.global_position.z)

	print("-- the end")
	await _fresh()
	_still(16.0)
	var won := [false]
	_g.beaten.connect(func() -> void: won[0] = true)
	for i in _g.enough:
		for r in Breakout.ROWS:
			if _g.bricks.has(Vector2i(4, r)):
				_g._break(Vector2i(4, r))
		_ball(Vector3(-2.0, 0, -8.0), Vector3(0, 0, -15.0))
		await _frames(75)
	_check(won[0] and _g.done, "three goals win")
	await _frames(90)
	_check(_g.bricks.is_empty() and get_tree().get_nodes_in_group("holds_events").is_empty(), "the wall falls and the room is let go")
	_check(_g.find_children("*", "StaticBody3D", true, false).filter(func(b: Node) -> bool: return (b as StaticBody3D).collision_layer & 1 != 0).is_empty(), "nothing is left in the way")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
