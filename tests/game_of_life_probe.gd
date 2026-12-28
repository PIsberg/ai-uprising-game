extends Node3D
## GAME OF LIFE (GameOfLife, LifeRules, GameState._event_life). The rules on their own: a
## blinker blinks, a block stands, a glider walks one square down its diagonal in four
## generations, walls and the edge stay dead, and a neighbour that is no cell counts. Then
## the event with a real player, a real gun and a robot on a walled, baked floor: the board
## lies on floor only, nothing is sown next to a player, what is shown as next is what comes,
## a player's step changes it and a robot's does not, cells burn who stands in them (not who
## jumps, not robots), shots and blasts kill cells unless something is in the way, three
## sowings, what it pays, and that it ends by itself.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/game_of_life_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")
const ANDROID := preload("res://scenes/enemies/android.tscn")
const N := GameOfLife.N

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _g: GameOfLife
var _news: Array[String] = []

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _slab(on: Node, size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	body.add_child(mi)
	body.position = at
	on.add_child(body)

# ---------- the rules ----------

func _board(cells: Array[Vector2i], n: int = 12) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n * n)
	for c in cells:
		b[c.y * n + c.x] = 1
	return b

func _full(n: int = 12) -> PackedByteArray:
	var f := PackedByteArray()
	f.resize(n * n)
	f.fill(1)
	return f

func _rules() -> void:
	print("-- the rules")
	var lying := _board([Vector2i(4, 5), Vector2i(5, 5), Vector2i(6, 5)])
	var up := _board([Vector2i(5, 4), Vector2i(5, 5), Vector2i(5, 6)])
	_check(LifeRules.step(lying, 12, _full()) == up and LifeRules.step(up, 12, _full()) == lying, "a blinker blinks")
	var block := _board([Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 5), Vector2i(5, 5)])
	_check(LifeRules.step(block, 12, _full()) == block, "a block stands")
	var three := block.duplicate()
	three[4 * 12 + 4] = 0
	_check(LifeRules.step(three, 12, _full()) == block, "and grows back when one of it is shot")
	var beside := LifeRules.step(block, 12, _full(), [3 * 12 + 3])
	_check(beside[4 * 12 + 4] == 0 and beside[4 * 12 + 3] == 1 and beside[3 * 12 + 4] == 1 and beside.count(1) == 5,
			"somebody at its corner is one too many for that cell, and the third for two others")
	var by_count := ""
	for alive in 2:
		for n in 9: # n neighbours round the middle of a board
			var c := _board([])
			c[5 * 12 + 5] = alive
			var ring := [52, 53, 54, 64, 66, 76, 77, 78]
			for k in n:
				c[ring[k]] = 1
			by_count += str(LifeRules.step(c, 12, _full())[5 * 12 + 5])
	_check(by_count == "000100000" + "001100000", "born with three neighbours, living on with two or three, and with no other number", by_count)
	var glider: Array[Vector2i] = []
	var later: Array[Vector2i] = []
	for c: Vector2i in LifeRules.SEEDS["glider"]:
		glider.append(c + Vector2i(3, 3))
		later.append(c + Vector2i(4, 4))
	var b := _board(glider)
	for k in 4:
		b = LifeRules.step(b, 12, _full())
	_check(b == _board(later), "a glider walks down its diagonal")
	var walled := _full()
	walled[4 * 12 + 5] = 0
	_check(LifeRules.step(lying, 12, walled).count(1) == 2, "nothing is born in a wall")
	var edge := _board([Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(11, 1)])
	_check(LifeRules.step(edge, 12, _full()) == _board([Vector2i(0, 1), Vector2i(1, 1)]), "and nothing comes round the edge")
	var ways := {}
	for way in 8:
		var s := LifeRules.turned("acorn", way)
		s.sort()
		ways[str(s)] = s.size()
	_check(ways.size() == 8 and ways.values().all(func(k: int) -> bool: return k == 7), "a seed is sown eight ways round")

# ---------- the board ----------

## A board with nothing on it whose clock does not run.
func _fresh(at := Vector3(0, 0.1, 0)) -> void:
	for n in get_tree().get_nodes_in_group("game_of_life"):
		n.remove_from_group("game_of_life")
		n.queue_free()
	_p.global_position = at
	_p.velocity = Vector3.ZERO
	_hp.current_health = _hp.max_health
	await _frames(3)
	_g = GameState._event_life()
	while _g.ph == GameOfLife.Ph.LAY:
		await get_tree().physics_frame
	_g.b.fill(0)
	_g._refresh()
	_g.ph = GameOfLife.Ph.RUN
	_g._t = -1000.0

func _live(at: Vector2i) -> int:
	var i := at.y * N + at.x
	_g.b[i] = 1
	_g._refresh()
	return i

func _face(at: Vector3) -> void:
	var cam := _p.get("camera") as Camera3D
	for k in 2:
		var d := at - cam.global_position
		_p.rotation.y = atan2(-d.x, -d.z)
		(_p.get("head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
		_p.force_update_transform()

func _shoot() -> void:
	await _frames(2)
	Input.action_press("fire")
	await _frames(3)
	Input.action_release("fire")
	await _frames(20)

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	_rules()
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.5
	region.navigation_mesh = nm
	add_child(region)
	_slab(region, Vector3(60, 1, 60), Vector3(0, -0.5, 0))
	_slab(region, Vector3(4, 3, 4), Vector3(9, 1.5, 9))    # a crate on the board
	_slab(region, Vector3(60, 4, 1), Vector3(0, 2, -13))   # a wall across it
	region.bake_navigation_mesh(false)
	await _frames(5)
	_p = PLAYER.instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	_hp.max_health = 5000.0
	GameState.difficulty = 1
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_gpt.tscn"
	GameState._bounty_cd = 1000.0
	GameState.skirmish_event.connect(func(t: String, _d: String) -> void: _news.append(t))
	await _frames(20)

	print("-- the event")
	_check(GameState.EVENT_IDS.has("life") and GameState.EVENT_TITLES.has("life"), "it is among the events")
	GameState._run_event("life")
	var all := get_tree().get_nodes_in_group("game_of_life")
	_check(all.size() == 1 and _news.has("GAME OF LIFE"), "a board is laid, and it is said")
	GameState._run_event("life")
	_check(get_tree().get_nodes_in_group("game_of_life").size() == 1 and _news.back() == "SUPPLY FLARE", "never a second: a flare instead")
	_p.global_position = Vector3(28, 0.1, 28)
	_check(not GameOfLife.fits(get_world_3d(), _p.global_position), "in a corner there is no room for one")
	var near := 99.0
	var sown := 0
	var off := 0
	for k in 12:
		await _fresh_sown()
		sown = maxi(sown, _g.alive())
		for i in N * N:
			if _g.b[i]:
				near = minf(near, (_g._off(i) - _g._off(_g.square(_p.global_position))).length())
				off += int(_g.ground[i] == 0)
	_check(near >= GameOfLife.CLEAR and off == 0 and sown > 8, "sown on the floor, and %d squares from the player at least" % GameOfLife.CLEAR, "%.1f, %d cells" % [near, sown])
	await _fresh()
	_check(_g.ground[_g.square(Vector3(9, 0, 9))] == 0 and _g.ground[_g.square(Vector3(-9, 0, 9))] == 1, "a crate is no floor", "%d %d" % [_g.ground[_g.square(Vector3(9, 0, 9))], _g.ground[_g.square(Vector3(-9, 0, 9))]])
	_check(_g.ground[_g.square(Vector3(0, 0, -13))] == 0, "and a wall is none")

	print("-- what is shown is what comes")
	_g.b.fill(0)
	for c in LifeRules.turned("r_pentomino", 0):
		_g.b[(c.y + 5) * N + c.x + 5] = 1
	_g._refresh()
	var right := 0
	for k in 12:
		var said := _g.next
		_g._generation()
		right += int(_g.b == said)
	_check(right == 12 and _g.alive() > 8, "twelve generations, each as shown before", "%d right, %d cells" % [right, _g.alive()])
	await _fresh()
	_live(Vector2i(13, 10))
	_live(Vector2i(13, 11))
	_check(_g.next.count(1) == 0, "two cells far from anybody die")
	_p.global_position = _g.place(10 * N + 12) + Vector3.UP * 0.05
	await _frames(3)
	_check(_g.next.count(1) >= 3, "with a player beside them they do not", "%d next" % _g.next.count(1))
	_p.global_position = Vector3(-9, 0.1, 9)
	var bot := ANDROID.instantiate() as EnemyBase
	bot.position = _g.place(10 * N + 12) + Vector3.UP * 0.05
	add_child(bot)
	bot.set_physics_process(false)
	await _frames(3)
	_check(_g.next.count(1) == 0, "a robot beside them is nobody")

	print("-- what burns")
	var i := _live(Vector2i(4, 15))
	_g.b[_g.square(bot.global_position)] = 1
	_g._refresh()
	await _frames(60)
	_check(_hp.current_health == _hp.max_health, "beside a cell nobody burns")
	_p.global_position = _g.place(i) + Vector3.UP * 0.02
	await _frames(5)
	var lost := _hp.max_health - _hp.current_health
	_check(lost > 5.0 and lost < 20.0, "in one a player does", "%.0f" % lost)
	await _frames(60)
	_check(_hp.max_health - _hp.current_health > lost * 1.5, "again and again")
	_check(bot.hp.current_health == bot.hp.max_health, "a robot does not")
	_p.set_physics_process(false)
	_p.global_position = _g.place(i) + Vector3.UP * 0.8
	await _frames(3)
	lost = _hp.current_health
	await _frames(60)
	_check(_hp.current_health >= lost, "nor who is above it")
	_p.set_physics_process(true)

	print("-- shots")
	bot.global_position = Vector3(-20, 0.1, 20)
	await _fresh()
	i = _live(Vector2i(10, 14))
	var far := _live(Vector2i(10, 18))
	_face(_g.place(i) + Vector3.UP * 0.2)
	await _shoot()
	_check(_g.b[i] == 0 and _g.b[far] == 1 and _g.shot == 1, "a shot kills the cell it is aimed at", "%d shot" % _g.shot)
	i = _live(Vector2i(10, 14))
	bot.global_position = _g.place(12 * N + 10) + Vector3.UP * 0.05
	await _frames(3)
	_face(_g.place(i) + Vector3.UP * 0.2)
	await _shoot()
	_check(_g.b[i] == 1 and bot.hp.current_health < bot.hp.max_health, "a robot in the way takes it")
	bot.queue_free()
	var behind := _g.aimed(Vector3(9, 1.7, 5), Vector3(0, -0.12, 1).normalized(), null)
	_g.b[_g.square(Vector3(9, 0, 13.5))] = 1
	_check(behind == -1 and _g.aimed(Vector3(9, 1.7, 5), Vector3(0, -0.18, 1).normalized(), null) == -1, "nor does one go through a crate")
	await _fresh()
	for c in 21:
		_g.b[4 * N + c] = 1
	_g._refresh()
	var before := _g.alive()
	AudioBus.play_synth_at("explosion", _g.place(4 * N + 10), 4.0)
	_check(before - _g.alive() == 5, "a grenade takes those within 3 m", "%d" % (before - _g.alive()))
	AudioBus.play_synth_at("explosion", _g.place(4 * N + 2), 0.0)
	_check(before - _g.alive() == 6, "a robot that bursts the one under it", "%d" % (before - _g.alive()))

	print("-- its end")
	await _fresh()
	_news.clear()
	var halted := [0]
	GameState.halted.connect(func() -> void: halted[0] += 1)
	var had := GameState.score
	for k in 3:
		_g.b.fill(0)
		i = _live(Vector2i(3, 3))
		_g.kill(i)
		if k < 2:
			_check(_g.ph == GameOfLife.Ph.HOLD and _g.sown == k + 2 and _g.alive() > 0, "emptied, it is sown again: %d" % _g.sown)
	_check(_g.ph == GameOfLife.Ph.OVER and _news.back() == "EXTINCT", "but not a fourth time")
	_check(GameState.score - had >= GameOfLife.PAY + 300 and halted[0] == 1, "that pays, and more for being quick", "+%d" % (GameState.score - had))
	var g := _g
	await _frames(110)
	_check(not is_instance_valid(g), "and it is gone")

	await _fresh()
	_news.clear()
	_g.sown = 1
	_g._sown_at = 0
	_g.b.fill(0)
	_block()
	for k in GameOfLife.SOW_EVERY:
		_g._generation()
	_check(_g.sown == 2 and _g.alive() > 8, "what stands still is sown over", "%d cells" % _g.alive())
	_g.sown = GameOfLife.SOWINGS
	_g._sown_at = _g.gen
	_g.b.fill(0)
	_block()
	_g.ph = GameOfLife.Ph.RUN
	had = GameState.score
	for k in GameOfLife.LAST:
		if _g.ph == GameOfLife.Ph.RUN:
			_g._generation()
	_check(_g.ph == GameOfLife.Ph.OVER and _news.back() == "IT STANDS STILL" and GameState.score == had, "after the last it ends by itself, and pays nothing")

	await _fresh()
	_block()
	_p.global_position = Vector3(25, 0.1, 25)
	await _frames(int(GameOfLife.LEFT * 60.0) + 30)
	_check(_news.back() == "IT GOES ON WITHOUT YOU" and not get_tree().has_group("game_of_life"), "left alone it goes")

	print("-- on its own clock")
	_p.global_position = Vector3(0, 0.1, 0)
	await _frames(5)
	_g = GameState._event_life()
	var t := 0
	while _g.gen < 5 and t < 1200:
		await get_tree().physics_frame
		t += 1
	var want := GameOfLife.HOLD + 5.0 * GameOfLife.GEN[1] + 0.8
	_check(absf(t / 60.0 - want) < 1.0, "five generations take their time", "%.1f s for %.1f" % [t / 60.0, want])

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _block() -> void:
	for c: Vector2i in [Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 5), Vector2i(5, 5)]:
		_live(c)

## A board as it is sown, its clock not begun.
func _fresh_sown() -> void:
	for n in get_tree().get_nodes_in_group("game_of_life"):
		n.remove_from_group("game_of_life")
		n.queue_free()
	_p.global_position = Vector3(0, 0.1, 0)
	await _frames(2)
	_g = GameState._event_life()
	while _g.ph == GameOfLife.Ph.LAY:
		await get_tree().physics_frame
