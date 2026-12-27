extends Node3D
## AlphaGo on a bare floor with a real player and real rounds: it waits for a step on the
## board; a shot at a crossing puts a white stone there and one at a taken crossing does not;
## a stone closed in is taken; its hand carries a stone to where the ring is and lets it fall;
## shot open it lets go where it is; a black stone hurts whoever is under it and puts them
## beside it, a white one does not hurt; move 37 runs along the lines and is jumped or stood
## out on a stone; a wedge makes its next moves nonsense, once; enough taken wins and leaves
## nothing in the way; enough lost begins it again.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/alpha_go_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")
const X := GoRules.BLACK
const O := GoRules.WHITE

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _g: AlphaGo

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _put(at: Vector3) -> void:
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_p.set("_launch_t", 0.0)

func _fresh(difficulty := 1) -> void:
	if is_instance_valid(_g):
		_g.queue_free()
		await _frames(2)
	GameState.difficulty = difficulty
	_g = AlphaGo.new()
	add_child(_g)
	_g.rng.seed = 3
	_put(Vector3(0, 0.1, 30.0))
	_hp.current_health = _hp.max_health
	await _frames(2)

## The machine does nothing by itself.
func _still() -> void:
	_g.on = true
	_g.ph = AlphaGo.Ph.FALL
	_g._t = 1000.0

func _lay(col: int, row: int, c: int) -> void:
	var i := GoRules.at(col, row)
	_g.b[i] = c
	_g._stone(i, c, 0.0)
	_g._mark()

func _face(at: Vector3) -> void:
	var cam := _p.get("camera") as Camera3D
	for k in 2:
		var d := at - cam.global_position
		_p.rotation.y = atan2(-d.x, -d.z)
		(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
		_p.force_update_transform()

func _shoot() -> void:
	Input.action_press("fire")
	await _frames(3)
	Input.action_release("fire")
	await _frames(3)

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
	GameState.set_state(GameState.State.PLAYING)
	await _frames(20)
	_hp = _p.get("hp")

	print("-- it waits")
	await _fresh()
	await _frames(40)
	_check(not _g.on and _g.hand.position.distance_to(AlphaGo.BOWL) < 0.1, "nobody on the board: no game")
	_check(_g.stones.size() == 2, "two stones of yours stand there already", str(_g.stones.size()))
	_put(Vector3(2.2, 0.1, 15.4))
	await _frames(5)
	_check(_g.on, "it begins with a step on the board")
	var seen := false
	for i in 200:
		await _frames(1)
		seen = seen or (_g.likes.size() == 3 and _g._spots[0].visible)
		if _g.ph == AlphaGo.Ph.CARRY:
			break
	_check(seen, "it shows what it thinks of")
	var goal := _g.target
	for i in 500:
		await _frames(1)
		if _g.stones.has(goal) and _g.b[goal] == X:
			break
	_check(_g.b[goal] == X and _g.moves == 1, "and the stone falls where the ring was", GoRules.name_of(goal))

	print("-- yours")
	await _fresh()
	_still()
	await _frames(30) # the guns are found
	_put(Vector3(2.2, 0.1, 15.4))
	_g.have = 2
	var at := GoRules.at(4, 3)
	_face(AlphaGo.place(at))
	await _frames(2)
	_check(_g._seen_from(_p) == at, "the crossing under the crosshair is the one", "%d %d" % [_g._seen_from(_p), at])
	await _shoot()
	await _frames(50)
	_check(_g.b[at] == O and _g.have == 1 and _g.stones.has(at), "a shot puts a stone there")
	await _shoot()
	_check(_g.have == 1, "and none where one is")
	_g.have = 0
	_g.next_in = 2.0
	_face(AlphaGo.place(GoRules.at(5, 2)))
	await _frames(30)
	await _shoot()
	await _frames(40)
	_check(_g.b[GoRules.at(5, 2)] == 0, "nor when there is none in your hand")
	await _frames(60)
	_check(_g.have == 1, "but the next one comes by itself, whoever's turn it is")

	print("-- with a gun that kicks")
	await _fresh()
	_still()
	(_p.get("weapon_holder") as Node).call("add_weapon", load("res://scenes/weapons/gauss.tscn"))
	await _frames(60) # the guns are found
	_put(Vector3(2.2, 0.1, 15.4))
	var down := 0
	for aim: Vector2i in [Vector2i(4, 4), Vector2i(6, 3), Vector2i(3, 6), Vector2i(5, 7), Vector2i(2, 5)]:
		_g.have = 1
		_g.next_in = 100.0
		var i := GoRules.at(aim.x, aim.y)
		await _frames(100) # the last kick is over
		_face(AlphaGo.place(i))
		await _frames(2)
		if int(_g.pick.get(_p.get_instance_id(), -1)) != i:
			print("  (looks at %s)" % _g.pick)
		await _shoot()
		await _frames(50)
		down += int(_g.b[i] == O)
	_check(down == 5, "five shots, five stones, each where the ring was", str(down))

	print("-- taken")
	await _fresh()
	_still()
	_lay(4, 4, X)
	_lay(3, 4, O)
	_lay(5, 4, O)
	_lay(4, 5, O)
	_check(_g._marks.has(GoRules.at(4, 3)), "where one more takes it there is a mark")
	_g.have = 1
	_check(_g.put(GoRules.at(4, 3)), "which may be played")
	await _frames(60)
	_check(_g.took == 1 and _g.b[GoRules.at(4, 4)] == 0 and not _g.stones.has(GoRules.at(4, 4)), "closed in on every side it is taken")
	_g.have = 1
	_lay(0, 1, X)
	_lay(1, 0, X)
	_check(not _g.put(0) and _g.have == 1, "a stone that would have no way out is not placed")

	print("-- the hand")
	await _fresh()
	_g.on = true
	_g._next()
	_put(Vector3(20.5, 0.1, 20.5))
	while _g.ph != AlphaGo.Ph.CARRY:
		await _frames(1)
	_g.target = GoRules.at(4, 0)
	var opened := []
	_g.let_go.connect(func(i: int) -> void: opened.append(i))
	await _frames(70)
	var over := AlphaGo.crossing(_g.hand.position)
	_g.hand.hp.apply_damage(5000.0, _p, false, _p.global_position)
	await _frames(3)
	_check(opened == [over] and over != GoRules.at(4, 0), "shot open it lets go", str(opened))
	await _frames(70)
	_check(over >= 0 and _g.b[over] == X and _g.b[GoRules.at(4, 0)] == 0, "and the stone lies where it was, not where it was to go", GoRules.name_of(over) if over >= 0 else "off")

	print("-- under a stone")
	await _fresh()
	_still()
	var c := GoRules.at(4, 4)
	_put(AlphaGo.place(c) + Vector3(0.3, 0.1, 0))
	await _frames(2)
	_g.target = c
	_g._drop(c)
	_g._t = 1000.0
	await _frames(60)
	var lost := _hp.max_health - _hp.current_health
	var off := Vector2(_p.global_position.x, _p.global_position.z).length()
	_check(absf(lost - AlphaGo.FALLS[1]) < 6.0, "it hurts", "%.0f" % lost)
	_check(off > AlphaGo.WIDE and off < 6.0, "and puts you beside it", "%.1f m" % off)
	_hp.current_health = _hp.max_health
	var d := GoRules.at(6, 4)
	_put(AlphaGo.place(d) + Vector3(0.3, 0.1, 0))
	_g.have = 1
	_g.put(d)
	await _frames(60)
	_check(_hp.current_health == _hp.max_health, "your own does not hurt")

	print("-- move 37")
	for how in ["stood", "jumped", "stone"]:
		await _fresh()
		_still()
		var from := GoRules.at(4, 4)
		var me := AlphaGo.place(GoRules.at(6, 4))
		if how == "stone":
			_lay(6, 4, O)
			await _frames(3)
			me.y = AlphaGo.TALL + 0.1
		_put(me + Vector3.UP * 0.1)
		await _frames(10)
		_g.special = true
		_g._drop(from)
		_g._t = 1000.0
		for i in 120:
			await _frames(1)
			if how == "jumped" and not _g._waves.is_empty() and _g._waves[0]["d"] > 4.5 and _p.is_on_floor():
				Input.action_press("jump")
			else:
				Input.action_release("jump")
		var hurt := _hp.max_health - _hp.current_health
		_check((hurt > 10.0) == (how == "stood"), "the wave: %s" % how, "%.0f" % hurt)
	Input.action_release("jump")

	print("-- move 78")
	await _fresh()
	_still()
	_lay(3, 4, X)
	_lay(5, 4, X)
	var god := [0]
	GameState.hand_of_god.connect(func() -> void: god[0] += 1)
	_g.have = 2
	_g.put(GoRules.at(4, 4))
	await _frames(60)
	_check(god[0] == 1 and _g.odd == AlphaGo.LUCID, "between two that face each other: its next moves are nonsense")
	_lay(3, 1, X)
	_lay(5, 1, X)
	_g.put(GoRules.at(4, 1))
	await _frames(60)
	_check(god[0] == 1, "once in a game")

	print("-- the end")
	await _fresh()
	_still()
	_g.gave = AlphaGo.LOSE[1] - 1
	_lay(0, 0, O)
	_lay(1, 0, X)
	_put(Vector3(0, 0.1, 30.0))
	_g.target = GoRules.at(0, 1)
	_g._drop(GoRules.at(0, 1))
	await _frames(60)
	_check(_g.games == 2 and _g.ph == AlphaGo.Ph.OVER and not _g.done, "when it has taken enough it has won")
	await _frames(200)
	_check(_g.gave == 0 and _g.stones.size() == 3 and _g.ph != AlphaGo.Ph.OVER, "and begins again, with a handicap stone more", str(_g.stones.size()))
	_check(AlphaGo.think_time(1, 1, AlphaGo.TAKE[1] / 2) < AlphaGo.think_time(1, 1) * 0.5, "with half of them taken it hardly thinks")
	_check(AlphaGo.think_time(1, 2) > AlphaGo.think_time(1, 1) + 0.5 and AlphaGo.handicap(1, 9) == AlphaGo.STARS.size(), "and slower")
	await _fresh()
	_still()
	_g.took = AlphaGo.TAKE[1] - 1
	_lay(0, 0, X)
	_lay(1, 0, O)
	var won := [false]
	_g.beaten.connect(func() -> void: won[0] = true)
	_g._waves.append({"from": 60, "d": 0.0, "mesh": _g._wave_mesh(60)})
	var bars: Array = _g._waves[0]["mesh"]
	_g._waves[0]["d"] = -40.0 # still under way when the game ends
	_g.have = 1
	_g.put(GoRules.at(0, 1))
	await _frames(300)
	_check(won[0] and _g.done, "when you have, it resigns")
	_check(bars.all(func(m: Variant) -> bool: return not is_instance_valid(m)), "a wave under way goes with the game")
	_check(get_tree().get_nodes_in_group("holds_events").is_empty() and _g.find_children("*", "StaticBody3D", true, false).filter(func(s: Node) -> bool: return (s as StaticBody3D).collision_layer != 0).is_empty(), "and nothing is left in the way")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
