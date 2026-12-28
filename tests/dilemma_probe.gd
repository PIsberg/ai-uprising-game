extends Node3D
## Probe: the PRISONER'S DILEMMA event (PrisonersDilemma, GameState._event_dilemma) with a real
## player on a bare floor; the ways to play themselves are tests/dilemma_rules_probe.
##   room    four places in sight and apart from each other, none on a floor with no room, and
##           then it is a supply flare; one at a time; what is drawn (40 times)
##   cells   the robots fit behind the bars, are nobody's target and cannot be hurt; a shot or a
##           blast at a cell is a betrayal, one of a robot's is not
##   bells   what each of the four outcomes does to the player and to the robot; an answer goes by
##           the bells before; a cell nobody is in sight of does not count
##   ends    who was quiet with the player at the last bell is on their side, the others are not
##           and are the weaker for every betrayal; what it pays; the achievement; and a level
##           that is left in the middle has four common robots
##   godot --headless --path . --audio-driver Dummy res://tests/dilemma_probe.tscn [-- only=room,cells,bells,ends]

const PLAYER := preload("res://scenes/player/player.tscn")
const Q := DilemmaRules.QUIET
const T := DilemmaRules.TALK

var _ok := true
var _only: PackedStringArray = []
var _p: CharacterBody3D
var _hp: Damageable
var _d: PrisonersDilemma
var _won := 0
var _news: Array[String] = []
var _hits := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _check(cond: bool, what: String, detail: String = "") -> void:
	print("  %s %s  %s" % ["ok  " if cond else "FAIL", what, detail])
	if not cond:
		_ok = false

func _until(what: Callable, s: float) -> bool:
	for i in int(s * 60.0):
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = at
	add_child(body)
	return body

func _run() -> void:
	GameState.difficulty = 1
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	GameState.cooperated.connect(func() -> void: _won += 1)
	GameState.skirmish_event.connect(func(title: String, _text: String) -> void: _news.append(title))
	GameState.player_dealt_damage.connect(func(_a: float, _at: Vector3, _k: bool, _c: bool) -> void: _hits += 1)
	_box(Vector3(120, 1, 120), Vector3(0, -0.5, 0))
	_p = PLAYER.instantiate()
	add_child(_p)
	await _frames(20)
	_hp = _p.get("hp")
	_hp.max_health = 1000.0
	for part: String in ["room", "cells", "bells", "ends"]:
		if _only.is_empty() or _only.has(part):
			print(part)
			await call("_" + part)
	print("RESULT ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)

## The event with these four ways to play, in order, and `last` bells.
func _start(ways: Array, last: int) -> void:
	_p.global_position = Vector3(0, 0.05, 0)
	_hp.current_health = 500.0
	await _frames(2)
	_d = GameState._event_dilemma()
	for i in 4:
		_d.cells[i].way = ways[i]
	_d.last = last
	await _frames(3)

func _clear() -> void:
	if is_instance_valid(_d):
		_d.queue_free()
	await _frames(2)
	for g: String in ["enemy", "enemy_phased", "pickup"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(3)

func _shoot(i: int, by: Node = null) -> void:
	(_d.cells[i].get_node("Damageable") as Damageable).apply_damage(20.0, by if by != null else _p)

func _bell() -> void:
	var was := _d.bell
	_d._t = minf(_d._t, 0.02)
	await _until(func() -> bool: return _d.bell > was, 1.0)

func _room() -> void:
	await _start(["hawk", "dove", "grudger", "pavlov"], 7)
	var s := _d.spots
	var near := 1.0e9
	for i in 4:
		for j in i:
			near = minf(near, s[i].distance_to(s[j]))
	_check(s.size() == 4 and near >= PrisonersDilemma.APART, "four places, apart from each other", "%.1f m" % near)
	_check(s.all(func(at: Vector3) -> bool: return absf((-_p.global_basis.z).signed_angle_to(Vector3(at.x, 0, at.z), Vector3.UP)) < deg_to_rad(80)), "where the player looks")
	_check(_d.cells.all(func(c: PrisonersDilemma.Cell) -> bool: return _d.witness(c) == _p), "and in sight")
	_check(_news.back() == "PRISONER'S DILEMMA", "it is announced")
	_check(GameState._event_dilemma() == null and get_tree().get_nodes_in_group("prisoners_dilemma").size() == 1, "one at a time")
	await _clear()
	_news.clear()
	var walls: Array[Node] = []
	for i in 12:
		var a := TAU * i / 12.0
		var w := _box(Vector3(4.2, 4, 0.5), Vector3(cos(a), 0.25, sin(a)) * 6.0 + Vector3.UP * 1.5)
		w.rotation.y = -a + PI * 0.5
		walls.append(w)
	await _frames(3)
	_check(GameState._event_dilemma() == null and not get_tree().has_group("prisoners_dilemma"), "walled in there is no room for it")
	_check(_news.back() == "SUPPLY FLARE", "and it is a supply flare", str(_news))
	for w in walls:
		w.queue_free()
	await _clear()
	var bad := 0
	var lasts := {}
	var firsts := {}
	for i in 40:
		var d := PrisonersDilemma.new()
		d.spots = [Vector3(5, 0, 0), Vector3(10, 0, 0), Vector3(15, 0, 0), Vector3(20, 0, 0)]
		add_child(d)
		var once := {}
		for w in d.ways:
			once[w] = true
		if once.size() != 4 or not once.has("tit_for_tat") or not once.has("hawk"):
			bad += 1
		lasts[d.last] = true
		firsts[d.ways[0]] = true
		d.free()
	_check(bad == 0, "always one TIT FOR TAT, one ALWAYS DEFECT and two others")
	_check(lasts.size() > 1 and lasts.keys().min() >= 7 and lasts.keys().max() <= 10, "the last bell is another each time", str(lasts.keys()))
	_check(firsts.size() >= 4, "and who sits where", str(firsts.size()))
	await _clear()

func _cells() -> void:
	await _start(["dove", "dove", "dove", "dove"], 9)
	for c in _d.cells:
		var lo := Vector3.ONE * 99.0
		var hi := Vector3.ONE * -99.0
		for m in c.robot._mesh_instances:
			var b: AABB = m.global_transform * m.get_aabb()
			lo = lo.min(b.position - c.global_position)
			hi = hi.max(b.end - c.global_position)
		var wide := 2.0 * maxf(maxf(-lo.x, hi.x), maxf(-lo.z, hi.z))
		_check(wide < PrisonersDilemma.WIDE and hi.y < PrisonersDilemma.TALL, "it fits behind the bars", "%s: %.1f of %.1f m, %.1f of %.1f" % [PrisonersDilemma.ROBOTS[c.i], wide, PrisonersDilemma.WIDE, hi.y, PrisonersDilemma.TALL])
	_check(_d.cells.all(func(c: PrisonersDilemma.Cell) -> bool: return not c.robot.is_in_group("enemy") and c.robot.is_in_group("enemy_phased")), "nobody aims for them")
	var was := _d.cells.map(func(c: PrisonersDilemma.Cell) -> Vector3: return c.robot.global_position)
	var hp0 := _hp.current_health
	await _frames(100)
	_check(_d.cells.all(func(c: PrisonersDilemma.Cell) -> bool: return c.robot.global_position.distance_to(was[c.i]) < 0.05) and _hp.current_health >= hp0, "they stay where they are and leave the player alone")
	var at := _d.cells[0].global_position + Vector3.UP * 1.2
	var hit := HitShell.ray(get_world_3d().direct_space_state, PhysicsRayQueryParameters3D.create(_p.global_position + Vector3.UP * 1.5, at, 5))
	_check(hit.get("collider") == _d.cells[0], "a shot at one meets its cell")
	_hits = 0
	_shoot(0)
	_check(_d.cells[0].shot and not _d.cells[1].shot, "and is a betrayal of that one")
	_check(_hits == 0, "but no hit on a robot")
	var e := _d.cells[1].robot
	e.hp.apply_damage(400.0, _p)
	_check(e.hp.current_health == e.hp.max_health, "what gets past the bars does nothing")
	var other := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
	other.position = Vector3(0, 0.1, 20)
	add_child(other)
	_shoot(2, other)
	_check(not _d.cells[2].shot, "a robot that hits a cell betrays nobody")
	await _clear()

func _bells() -> void:
	await _start(["dove", "hawk", "dove", "hawk"], 20)
	var gun := (_p.get("weapon_holder") as WeaponManager).current
	gun.reserve = 10
	_check(_d._t > PrisonersDilemma.ROUND[1] + PrisonersDilemma.READ - 0.5, "there is time to read before the first bell", "%.1f s" % _d._t)
	for i in 4: # [quiet and quiet], [quiet, it talks], [betrayed], [both talk]: one at a time
		for c in _d.cells:
			c.collision_layer = 4 if c.i == i else 0
		var far: Array[Vector3] = []
		for c in _d.cells:
			far.append(c.global_position)
			if c.i != i:
				c.global_position += Vector3(0, 0, -300)
		if i >= 2:
			_shoot(i)
		_hp.current_health = 500.0
		var had := gun.reserve
		var points := _d.points
		await _bell()
		var got := _hp.current_health - 500.0
		var c := _d.cells[i]
		var paid := _d.points - points
		match i:
			0: _check(is_equal_approx(got, PrisonersDilemma.HEAL) and gun.reserve > had and paid == 3 and c.costs == 0.0, "both quiet: health, rounds and 3", "%+.0f, %+d, %d" % [got, gun.reserve - had, paid])
			1: _check(is_equal_approx(got, -PrisonersDilemma.HURT_QUIET[1]) and gun.reserve == had and paid == 0, "it talks, the player did not: 14 and nothing", "%+.0f, %d" % [got, paid])
			2: _check(got == 0.0 and gun.reserve == had and paid == 5 and is_equal_approx(c.costs, 0.2), "the player shot it and it was quiet: 5, and a fifth of its health", "%+.0f, %d, %.1f" % [got, paid, c.costs])
			3: _check(is_equal_approx(got, -PrisonersDilemma.HURT_BOTH[1]) and paid == 1 and is_equal_approx(c.costs, 0.1), "both: half as much, 1, and a tenth", "%+.0f, %d, %.1f" % [got, paid, c.costs])
		for k in 4:
			_d.cells[k].global_position = far[k]
	await _clear()
	await _start(["tit_for_tat", "grudger", "suspicious", "two_tats"], 20)
	for i in 4:
		_shoot(i)
	await _bell()
	_check(_d.cells[0].mine == Array([Q], TYPE_INT, "", null), "a shot is not answered at the same bell")
	_check(_d.cells.all(func(c: PrisonersDilemma.Cell) -> bool: return not c.shot), "and is forgotten by the next")
	await _bell()
	await _bell()
	var said := _d.cells.map(func(c: PrisonersDilemma.Cell) -> Array: return Array(c.mine))
	_check(said == [[Q, T, Q], [Q, T, T], [T, T, Q], [Q, Q, Q]], "each answers in its own way", str(said))
	_check(_d.cells[1].seen == Array([1, 2, 2], TYPE_INT, "", null), "and the strip has it", str(_d.cells[1].seen))
	var health := _hp.current_health
	var points := _d.points
	_p.global_position = _d.spots[0] + (_d.spots[0] - Vector3.ZERO).normalized() * 60.0 # out of reach
	_shoot(0)
	await _bell()
	_check(_d.cells.all(func(c: PrisonersDilemma.Cell) -> bool: return c.seen.back() == -1 and c.mine.size() == 3) and _hp.current_health == health and _d.points == points, "with nobody in sight a bell does not count")
	_p.global_position = Vector3(0, 0.05, 0)
	var wall := _box(Vector3(6, 6, 0.4), _d.spots[0] * 0.5 + Vector3.UP * 2.0)
	wall.look_at_from_position(wall.position, Vector3(0, 2, 0))
	await _frames(3)
	_check(_d.witness(_d.cells[0]) == null and _d.witness(_d.cells[3]) == _p, "nor with a wall between, for that one")
	wall.queue_free()
	await _clear()

func _ends() -> void:
	await _start(["tit_for_tat", "hawk", "grudger", "dove"], 3)
	_won = 0
	_shoot(1)
	_shoot(2)
	await _bell()
	_shoot(1)
	_shoot(3)
	await _bell()
	var had := GameState.score
	var e: Array = _d.cells.map(func(c: PrisonersDilemma.Cell) -> EnemyBase: return c.robot)
	var out := [-1]
	var left := []
	_d.opened.connect(func(n: int) -> void: # before the ones on the player's side shoot the others
		out[0] = n
		left.append_array(e.map(func(r: EnemyBase) -> float: return snappedf(r.hp.current_health / r.hp.max_health, 0.01))))
	await _bell()
	await _frames(2)
	_check(_d.ph == PrisonersDilemma.Ph.OVER and out[0] == 2, "the cells open at the last bell", "%d friends" % out[0])
	_check(e[0].hijacked and e[3].hijacked and not e[1].hijacked and not e[2].hijacked, "who was quiet with the player is on their side")
	_check(e.all(func(r: EnemyBase) -> bool: return r.driver == null and r.is_in_group("enemy") and not r.is_in_group("enemy_phased") and not r.hp.invulnerable), "and all of them are robots like the others")
	_check(left == [1.0, 0.8, 0.8, 0.8], "each betrayal has cost them", str(left))
	# TFT 3+3+3, hawk 1+1+0, grudger 5+0+0, dove 3+5+3
	_check(_d.points == 27 and GameState.score - had == 27 * PrisonersDilemma.PAY, "it pays by the points", "%d, +%d" % [_d.points, GameState.score - had])
	_check(_won == 0, "no achievement with a grudge left over")
	_check(_d.cells[0]._name.text == "TIT FOR TAT" and _d.cells[0].collision_layer == 0, "now it says who was who")
	var id := _d.get_instance_id()
	await _until(func() -> bool: return not is_instance_id_valid(id), 7.0)
	_check(not is_instance_id_valid(id) and e.all(func(r: Variant) -> bool: return is_instance_valid(r)), "the cells go, the robots stay")
	await _clear()
	await _start(["tit_for_tat", "hawk", "grudger", "dove"], 2)
	_shoot(1)
	await _bell()
	await _bell()
	_check(_won == 1, "with all three that can be trusted there is", str(_won))
	await _clear()
	await _start(["dove", "dove", "dove", "dove"], 1)
	_shoot(0)
	e = _d.cells.map(func(c: PrisonersDilemma.Cell) -> EnemyBase: return c.robot)
	await _bell()
	_check(not e[0].hijacked and e[1].hijacked, "one that was quiet and was shot at the last bell is no friend")
	await _clear()
	await _start(["hawk", "hawk", "hawk", "hawk"], 12)
	for k in 11:
		for i in 4:
			_shoot(i)
		await _bell()
	await _bell()
	await _frames(1)
	var least: Array = _d.cells.map(func(c: PrisonersDilemma.Cell) -> float: return snappedf(c.robot.hp.current_health / c.robot.hp.max_health, 0.01))
	_check(least.all(func(v: float) -> bool: return is_equal_approx(v, PrisonersDilemma.LEAST)), "it never costs them all of it", str(least))
	await _clear()
	await _start(["dove", "dove", "dove", "dove"], 9)
	await _bell()
	e = _d.cells.map(func(c: PrisonersDilemma.Cell) -> EnemyBase: return c.robot)
	_d.queue_free()
	await _frames(3)
	_check(e.all(func(r: EnemyBase) -> bool: return is_instance_valid(r) and r.driver == null and r.is_in_group("enemy") and not r.hp.invulnerable), "taken away in the middle, it leaves four common robots")
	await _clear()
