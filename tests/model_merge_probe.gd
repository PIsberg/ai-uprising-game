extends Node3D
## Probe: THE MERGE (scripts/systems/model_merge.gd).
## (1) falls: what each kind leaves and where; a skitter leaves nothing, nor what falls in lava.
## (2) fetch: the nearest robot that is awake goes, bends down and is the more for it; not one
##     that sleeps, stands too high, is turned, is a boss or has its three.
## (3) gifts: a hull takes a fifth off a hit, a gun is ready sooner, legs go faster.
## (4) mine: a player walks over them and has them for 15 s, also from under a robot.
## (5) up: shot as a robot bends down they take it with them and pay, and what lies beside goes too.
## (6) mould: who is in it, and what is poured: all of it, or one skitter.
## (7) lies: they cool, the oldest goes when there are too many, and nothing stays behind.
## (8) level: the Crucible has it over its monolith, and overloading the heart pours it.
##   godot --headless --path . --audio-driver Dummy res://tests/model_merge_probe.tscn [-- only=falls,...]
## soak=<s> measures instead: the Crucible for so many seconds with somebody in it who brings a
## robot down every 3 s and leaves the weights lying: who comes for them, how long it takes, who
## gives up. Run it with --fixed-fps 60.

const LevelIds := preload("res://tests/level_ids.gd")
const PACE := 4

class Dummy:
	extends CharacterBody3D
	var hp: Damageable
	func _init() -> void:
		collision_layer = 2
		collision_mask = 1
		add_to_group("player")
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		cs.shape = cap
		cs.position.y = 0.9
		add_child(cs)
		hp = Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 100000.0
		add_child(hp)

var _fails: Array[String] = []
var _only: PackedStringArray = []
var _p: Dummy
var _m: ModelMerge

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, " ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

func _want(part: String) -> bool:
	if _only.is_empty() or _only.has(part):
		print("-- ", part)
		return true
	return false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a.begins_with("soak="):
			_soak(float(a.substr(5)))
			return
	_run()

func _until(what: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit and not what.call():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _secs(s: float) -> void:
	await _until(func() -> bool: return false, s)

func _solid(at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	b.position = at
	add_child(b)

func _floor() -> void:
	_solid(Vector3(0, -0.5, 0), Vector3(140, 1, 140))
	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-70, 0, -70), Vector3(-70, 0, 70), Vector3(70, 0, 70), Vector3(70, 0, -70)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = nm
	add_child(region)

func _pace() -> void: # after set_state, which puts the clock back to 1
	Engine.max_physics_steps_per_frame = 64
	Engine.physics_ticks_per_second = 60 * PACE
	Engine.time_scale = PACE

func _new() -> void:
	_p.global_position = Vector3(0, 0, -40)
	_p.hp.soak = 1.0
	_m = ModelMerge.new()
	_m.mould = Vector3(30, 0, 30)
	_m.out = Vector3(20, 0.2, 0)
	add_child(_m)
	await _secs(0.1)

func _clear() -> void:
	_m.queue_free()
	for g: String in ["enemy", "enemy_phased"]:
		for e in get_tree().get_nodes_in_group(g):
			e.queue_free()
	GameState.level_tasks = []
	await _secs(0.3)
	_pace()

func _robot(kind: String, at: Vector3, awake := true) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at + Vector3.UP * 0.1
	add_child(e)
	await _secs(0.35) # its numbers are written, and the merge has met it
	if awake:
		e.hear(_p.global_position, _p)
	return e

func _gone(w: Variant) -> bool:
	return not is_instance_valid(w) or w.gone

func _kill(e: EnemyBase) -> void:
	e.hp.apply_damage(99999.0, null, false, null, true)

func _run() -> void:
	seed(5)
	_floor()
	_p = Dummy.new()
	add_child(_p)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events")
	_pace()
	await _secs(0.3)
	if _want("falls"):
		await _falls()
	if _want("fetch"):
		await _fetch()
		await _who_not()
	if _want("gifts"):
		await _gifts()
	if _want("mine"):
		await _mine()
	if _want("up"):
		await _up()
	if _want("mould"):
		await _mould()
	if _want("lies"):
		await _lies()
	if _want("level"):
		await _level()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _soak(secs: float) -> void:
	var lvl := (load("res://scenes/levels/level_crucible.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events")
	await _secs(2.0)
	var m := lvl.get_node("ModelMerge") as ModelMerge
	var player := GameState.primary_player()
	(player.get("hp") as Damageable).invulnerable = true
	var n := {"fell": 0, "left": 0, "sent": 0, "merged": 0, "quit": 0}
	var ways: Array[float] = []
	var held := {}
	m.dropped.connect(func(_w: ModelMerge.Weights) -> void: n["left"] += 1)
	m.merged.connect(func(e: EnemyBase, _g: String) -> void:
		n["merged"] += 1
		if held.has(e.get_instance_id()):
			ways.append(GameState.game_time() - held[e.get_instance_id()]))
	var t := 0.0
	var next := 1.0
	var stops: Array = LevelDefs.get_def("crucible")["enemies"]
	var at := 0
	while t < secs:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for w in m.lying:
			if w.fetched() and not held.has(w.who.get_instance_id()):
				held[w.who.get_instance_id()] = GameState.game_time()
				n["sent"] += 1
		if t < next:
			continue
		next += 3.0
		var best: EnemyBase = null
		for x in get_tree().get_nodes_in_group("enemy"):
			var e := x as EnemyBase
			if e != null and e.hp.is_alive() and e.driver == null and not e.boss_class() and e.global_position.distance_to(player.global_position) < 25.0 \
					and (best == null or e.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
				best = e
		if best == null or int(t) % 15 < 3: # on to the next of them
			at = (at + 1) % stops.size()
			player.global_position = (stops[at]["pos"] as Vector3) + Vector3(4, 0.5, 4)
			player.set("velocity", Vector3.ZERO)
		if best != null:
			n["fell"] += 1
			_kill(best)
		for w in m.lying:
			n["quit"] = maxi(n["quit"], w.not_by.size())
	ways.sort()
	print("SOAK %.0f s: %s" % [secs, n])
	print("     %d in the mould: %s, %s" % [m.given.size(), ModelMerge.title(m.shape()), m.recipe()])
	print("     sent to merged: median %.1f s, longest %.1f" % [ways[ways.size() / 2] if not ways.is_empty() else 0.0, ways[-1] if not ways.is_empty() else 0.0])
	print("RESULT PASS")
	get_tree().quit()

func _falls() -> void:
	await _new()
	var said: Array[String] = []
	var note := func(text: String) -> void:
		if text == ModelMerge.TEACH:
			said.append(text)
	GameState.teach_hint.connect(note)
	var leaves := {"sentinel": "hull", "mauler": "hull", "hunter": "legs", "breaker": "legs", "gunner": "gun", "reaper": "gun"}
	var x := -30.0
	for kind: String in leaves:
		var e := await _robot(kind, Vector3(x, 0, 0), false)
		var at := e.global_position
		_kill(e)
		await _secs(0.05)
		var w: ModelMerge.Weights = _m.lying[-1] if not _m.lying.is_empty() else null
		_check(w != null and w.from == kind and w.gift == leaves[kind] and w.global_position.distance_to(Vector3(at.x, 0, at.z)) < 0.2,
			"a %s leaves its %s where it fell" % [kind, leaves[kind]], "" if w == null else "(%s of %s at %s)" % [w.gift, w.from, w.global_position])
		x += 10.0
	var n := _m.lying.size()
	_kill(await _robot("skitter", Vector3(-30, 0, 20), false))
	await _secs(0.05)
	_check(_m.lying.size() == n, "a skitter leaves nothing")
	var sea := LavaHazard.new()
	sea.size = Vector2(6, 6)
	add_child(sea)
	sea.global_position = Vector3(0, 0, 20)
	await _secs(0.1)
	_kill(await _robot("gunner", Vector3(0, 0, 20), false))
	await _secs(0.05)
	_check(_m.lying.size() == n, "and what falls into the lava stays there")
	sea.queue_free()
	_check(said.is_empty(), "far away nobody explains it")
	_p.global_position = Vector3(0, 0, 32)
	_kill(await _robot("reaper", Vector3(12, 0, 24), false))
	await _secs(0.05)
	_check(said == [ModelMerge.TEACH], "near a player it is said, once", "(%d)" % said.size())
	GameState.teach_hint.disconnect(note)
	await _clear()

func _fetch() -> void:
	await _new()
	var sleeper := await _robot("reaper", Vector3(4, 0, 0), false)
	var near := await _robot("hunter", Vector3(-7, 0, 0))
	var far := await _robot("gunner", Vector3(-15, 0, 4))
	var size := near.get_node("Model").scale.x as float
	var most := near.hp.max_health
	near.hp.current_health = most * 0.3
	sleeper.set_physics_process(false)
	sleeper.state = EnemyBase.State.IDLE # the others' alarm has woken it
	var w := _m.lay_down("mauler", 210.0, Vector3.ZERO)
	_check(await _until(func() -> bool: return w.fetched(), 2.0) and w.who == near and w.age >= ModelMerge.LAND,
		"the nearest that is awake comes for them", "(%s after %.1f s)" % [w.who.name if w.fetched() else "nobody", w.age])
	_check(near.driver == _m and far.driver == null and sleeper.driver == null, "and only that one")
	_check(is_instance_valid(w.ring) and w.line.visible, "the reach of them and who it is are to be seen")
	var bent := [-1.0]
	var ok := await _until(func() -> bool:
		if bent[0] < 0.0 and is_instance_valid(w) and w.bend > 0.0:
			bent[0] = GameState.game_time()
		return not _m.given.is_empty(), 8.0)
	_check(ok and GameState.game_time() - bent[0] > ModelMerge.BEND - 0.25, "it bends down over them for a second", "(%.2f s)" % (GameState.game_time() - bent[0]))
	_check(_m.lying.is_empty() and near.driver == null, "then they are gone and it fights on")
	_check(is_equal_approx(near.hp.max_health, most + ModelMerge.ADDS_MOST) and near.hp.current_health > most * 0.6,
		"with more health than it was built with", "(%d of %d, was %d)" % [near.hp.current_health, near.hp.max_health, most])
	_check(near.call_sign == "HUNTER + MAULER" and near.get_node("Model").scale.x > size * 1.05, "a new name, and larger", "(%s)" % near.call_sign)
	# Grown once and twice more: a shot meets it where it is drawn, from the side of its body too.
	near.get_node("HitShell").get_children().filter(func(c: Node) -> bool: return (c as CollisionShape3D).shape is BoxShape3D).map(func(c: Node) -> void: c.free())
	for i in 2:
		_m._swell(near, ModelMerge.SWELL)
	near.set_physics_process(false)
	await _secs(0.1)
	var cap := near.get_node("CollisionShape3D") as CollisionShape3D
	var r := (cap.shape as CapsuleShape3D).radius
	for k: float in [pow(ModelMerge.SWELL, 2.7), pow(ModelMerge.SWELL, 3.4)]:
		var side := near.to_global(cap.position * pow(ModelMerge.SWELL, 3.0)) + Vector3(r * k, 0, 0)
		var ray := PhysicsRayQueryParameters3D.create(side + Vector3(0, 0, 9), side - Vector3(0, 0, 9), 4)
		_check((HitShell.ray(get_world_3d().direct_space_state, ray).get("collider") == near) == (k < pow(ModelMerge.SWELL, 3.0)),
			"a shot %.2f m from its middle %s" % [r * k, "hits, for it has grown" if k < 1.33 else "goes by"], "(built %.2f)" % r)
	var l := near.get_node("Layers") as ModelMerge.Layers
	_check(l.gifts == ["hull"] and l.rings.size() == 1, "a ring round it says what it has")
	_check(_m.given == [{"gift": "hull", "from": "mauler"}], "and the mould has it too")
	await _clear()

func _who_not() -> void:
	await _new()
	var w := _m.lay_down("hunter", 70.0, Vector3.ZERO)
	var e := await _robot("reaper", Vector3(6, 0, 0))
	e.driver = self # held still: the question is who is asked
	_check(not _m.may_fetch(e, w), "nobody who is busy with something else is sent")
	e.driver = null
	_check(_m.may_fetch(e, w), "(this one could)")
	for i in ModelMerge.LAYERS:
		_check(_m.may_fetch(e, w), "nor one with %d is refused" % i)
		_m._put_on(e, "gun", "gunner")
	_check(not _m.may_fetch(e, w), "but one with three is full")
	_check(e.call_sign == "REAPER + GUNNER + GUNNER + GUNNER", "", "(%s)" % e.call_sign)
	var up := await _robot("reaper", Vector3(3, 0, 5))
	up.set_physics_process(false)
	up.global_position.y = 4.0
	_check(not _m.may_fetch(up, w), "nor does one come down from a deck")
	up.global_position = Vector3(ModelMerge.FETCH + 2.0, 0, 0)
	_check(not _m.may_fetch(up, w), "nor from the other end of the hall")
	var boss := await _robot("smasher", Vector3(-10, 0, 0))
	_check(boss.boss_class() and not _m.may_fetch(boss, w), "nor a boss")
	var mine := await _robot("gunner", Vector3(-5, 0, 3))
	mine.hijack(20.0, _p, false)
	_check(not _m.may_fetch(mine, w), "nor one that is yours")
	await _clear()
	await _new()
	for i in 4:
		await _robot("reaper", Vector3(-6 + 4 * i, 0, 6))
		_m.lay_down("gunner", 230.0, Vector3(-6 + 4 * i, 0, 0))
	var most := [0]
	await _until(func() -> bool:
		most[0] = maxi(most[0], _m.lying.filter(func(x: ModelMerge.Weights) -> bool: return x.fetched()).size())
		return _m.given.size() >= 3, 12.0)
	_check(most[0] == ModelMerge.GOING, "two at a time, the others keep fighting", "(%d)" % most[0])
	await _clear()

func _gifts() -> void:
	await _new()
	var e := await _robot("gunner", Vector3(0, 0, 0), false)
	e.set_physics_process(false)
	var was := e.hp.current_health
	e.hp.apply_damage(50.0, null, false, null, true)
	var plain := was - e.hp.current_health
	_m._put_on(e, "hull", "mauler")
	was = e.hp.current_health
	e.hp.apply_damage(50.0, null, false, null, true)
	_check(absf((was - e.hp.current_health) / plain - ModelMerge.HULL_SOAK) < 0.01, "a hull takes a fifth off a hit", "(%.1f of %.1f)" % [was - e.hp.current_health, plain])
	e._attack_timer = 5.0
	await _secs(1.0)
	_check(e._attack_timer == 5.0, "without a gun its next shot takes as long as ever")
	_m._put_on(e, "gun", "gunner")
	await _secs(1.0)
	_check(absf(e._attack_timer - (5.0 - ModelMerge.GUN_HASTE)) < 0.05, "with one it comes sooner", "(%.2f s off in a second, on top)" % (5.0 - e._attack_timer))
	_m._put_on(e, "legs", "hunter")
	_check(e.pace > 1.2, "and legs are legs", "(pace %.2f)" % e.pace)
	await _clear()

func _mine() -> void:
	await _new()
	_check(GameState.damage_mult() == 1.0 and GameState.move_speed_mult() == 1.0, "(nothing yet)")
	for g: Array in [["gunner", "gun"], ["hunter", "legs"], ["mauler", "hull"]]:
		_m.lay_down(g[0], 200.0, Vector3(0, 0, 5))
	_p.global_position = Vector3(0, 0, 0)
	await _secs(0.3)
	_check(GameState.merged.is_empty(), "five metres off is not on them")
	_p.global_position = Vector3(0, 0, 4)
	await _secs(0.1)
	_check(_m.lying.is_empty() and GameState.merged.size() == 3, "walked over, all three are the player's")
	_check(GameState.damage_mult() == GameState.MERGED_DAMAGE, "a gun hits harder", "(%.2f)" % GameState.damage_mult())
	_check(GameState.move_speed_mult() == GameState.MERGED_SPEED, "legs run", "(%.2f)" % GameState.move_speed_mult())
	var was := _p.hp.current_health
	_p.hp.apply_damage(100.0)
	_check(absf(was - _p.hp.current_health - 100.0 * ModelMerge.MY_HULL) < 0.1, "a hull holds", "(%.0f of 100)" % (was - _p.hp.current_health))
	_check(_m.given.is_empty(), "and none of it is in the mould")
	await _secs(ModelMerge.KEEP - 1.0)
	_check(GameState.merged.size() == 3, "for nearly fifteen seconds", "(%s)" % GameState.merged)
	await _secs(1.2)
	_check(GameState.merged.is_empty() and GameState.damage_mult() == 1.0 and _p.hp.soak == 1.0, "and no longer")
	# From under a robot that bends down.
	_p.global_position = Vector3(0, 0, -30)
	var e := await _robot("reaper", Vector3(6, 0, 0))
	var w := _m.lay_down("mauler", 210.0, Vector3.ZERO)
	await _until(func() -> bool: return w.bend > 0.2, 8.0)
	_check(e.driver == _m, "a robot bends down")
	_p.global_position = Vector3(-1, 0, 0)
	await _secs(0.1)
	_check(GameState.merged.has("hull") and e.driver == null and e.get_node_or_null("Layers") == null, "a player is quicker, and it goes without")
	GameState.player_died.emit()
	_check(GameState.merged.is_empty() and _p.hp.soak == 1.0, "death takes them off again")
	_m.lay_down("mauler", 210.0, _p.global_position)
	await _secs(0.1)
	_check(_p.hp.soak == ModelMerge.MY_HULL, "(once more)")
	await _clear()
	_check(GameState.merged.is_empty() and _p.hp.soak == 1.0, "and so does the end of the level")

func _up() -> void:
	await _new()
	var pays := [0]
	var note := func(kind: String, _at: Vector3) -> void: pays[0] += int(kind == "garbage")
	GameState.environmental_kill.connect(note)
	GameState.stat_garbage = 0
	var e := await _robot("mauler", Vector3(7, 0, 0))
	var w := _m.lay_down("gunner", 230.0, Vector3.ZERO)
	var by := _m.lay_down("hunter", 72.0, Vector3(-2.5, 0, 0))
	var off := _m.lay_down("hunter", 72.0, Vector3(-9, 0, 0))
	off.not_by[e.get_instance_id()] = true
	by.not_by[e.get_instance_id()] = true
	await _until(func() -> bool: return w.bend > 0.5, 8.0)
	_check(w.who == e and w.bend > 0.5, "it bends down")
	var was := e.hp.current_health
	w.hp.apply_damage(ModelMerge.TOUGH * 0.5, _p)
	_check(not _gone(w), "one round is not enough")
	w.hp.apply_damage(ModelMerge.TOUGH * 0.6, _p)
	_check(_gone(w) and was - e.hp.current_health > ModelMerge.HURT * 0.6, "the next sends them up under it", "(%.0f)" % (was - e.hp.current_health))
	_check(e.is_launched() and e.driver == null, "and it off its feet")
	_check(_gone(by) and not _gone(off), "what lies beside them goes too, what lies apart does not")
	_check(pays[0] == 1 and GameState.stat_garbage == 1, "garbage in: paid once", "(%d)" % pays[0])
	_check(_m.given.is_empty(), "nothing of it is in the mould")
	off.hp.apply_damage(99.0, _p)
	await _secs(0.1)
	_check(_gone(off) and pays[0] == 1, "with nobody coming for them it is only a bang")
	var c := _m.lay_down("gunner", 230.0, Vector3(0, 0, -36))
	c.hp.apply_damage(99.0, _p)
	_check(_p.hp.soak == 1.0 and GameState.merged.is_empty(), "", "")
	GameState.environmental_kill.disconnect(note)
	await _clear()

func _mould() -> void:
	await _new()
	_check(_m.shape() == "skitter" and _m._stage == null and _m._sign.text == tr("THE MOULD IS EMPTY"), "at first there is nothing in it")
	var give := func(from: String) -> void:
		_m.given.append({"gift": ModelMerge.gift_of(from), "from": from})
		_m._show_mould()
	give.call("gunner")
	_check(_m._shape == "gunner" and _m._stage != null, "one gunner's weights are a gunner")
	give.call("mauler")
	_check(_m._shape == "mauler", "equally many: the latest")
	give.call("gunner")
	give.call("hunter")
	_check(_m._shape == "gunner" and _m._sign.text.contains("GUNNER") and _m._sign.text.contains("×2"), "otherwise who there is most of", "(%s)" % _m._sign.text.replace("\n", " | "))
	await _secs(4.0)
	var gone: float = _m._holo.get_shader_parameter("gone")
	_check(absf(1.0 - gone - 4.0 / ModelMerge.FULL) < 0.02, "it fills from the feet up", "(%.2f)" % (1.0 - gone))
	var box := RobotModel.world_box(_m._stage)
	_check(box.size.y > 1.5 and box.size.y <= ModelMerge.TALL + 0.3 and absf(box.position.y - ModelMerge.MOULD_H) < 0.4, "a robot of its size over the monolith", "(%.1f m at %.1f)" % [box.size.y, box.position.y])
	for i in 5:
		give.call("smasher")
	_check(_m._shape == "mauler", "a colossus' weights make no second colossus")
	_m.given.resize(4)
	_m._show_mould()
	var plain := await _robot("gunner", Vector3(-30, 0, 0), false)
	GameState.level_tasks = [{"id": "heart", "label": "x", "done": false, "progress": 0.0, "goal": 1.0}]
	_m.pour = "heart"
	var w := _m.lay_down("mauler", 200.0, Vector3(0, 0, 10))
	await _secs(0.5)
	_check(not _m.done, "it waits for its task")
	var got: Array[EnemyBase] = []
	_m.poured.connect(func(e: EnemyBase) -> void: got.append(e))
	var word: Array[String] = []
	var note := func(title: String, text: String) -> void: word.append("%s: %s" % [title, text])
	GameState.skirmish_event.connect(note)
	GameState.level_tasks[0]["done"] = true
	await _until(func() -> bool: return not got.is_empty(), 5.0)
	await _secs(0.3)
	_check(got.size() == 1 and got[0].codex_key() == "gunner" and got[0].global_position.distance_to(_m.out) < 4.0, "then it is poured, there and once")
	_check(got[0].hp.max_health > plain.hp.max_health * 1.7, "with more health than any gunner", "(%d against %d)" % [got[0].hp.max_health, plain.hp.max_health])
	_check(got[0].attack_cooldown < plain.attack_cooldown * 0.8, "two guns' haste", "(%.2f s against %.2f)" % [got[0].attack_cooldown, plain.attack_cooldown])
	_check((got[0].get_node("Layers") as ModelMerge.Layers).rings.size() == 4 and got[0].call_sign == tr("MODEL SOUP"), "and four rings that say so")
	_check(got[0].state != EnemyBase.State.IDLE, "it knows where the players are")
	_check(word.size() == 1 and word[0].contains("GUNNER"), "the level says what it is", "(%s)" % ("" if word.is_empty() else word[0]))
	_check(_gone(w) and _m.lying.is_empty(), "and what still lay about is cleared away")
	_kill(plain)
	await _secs(0.1)
	_check(_m.lying.is_empty(), "nothing is left lying after it")
	await _clear()
	await _new()
	var score := GameState.score
	GameState.level_tasks = [{"id": "heart", "label": "x", "done": true, "progress": 0.0, "goal": 1.0}]
	_m.pour = "heart"
	got.clear()
	_m.poured.connect(func(e: EnemyBase) -> void: got.append(e))
	await _until(func() -> bool: return not got.is_empty(), 5.0)
	_check(got.size() == 1 and got[0].codex_key() == "skitter" and got[0].hp.max_health < ModelMerge.SMALL, "an empty mould pours one skitter")
	_check(GameState.score >= score + ModelMerge.EMPTY_BONUS and word[-1].contains(tr("NOTHING IN THE MOULD")), "and that is worth something", "(+%d)" % (GameState.score - score))
	GameState.skirmish_event.disconnect(note)
	await _clear()

func _lies() -> void:
	await _new()
	var w := _m.lay_down("gunner", 230.0, Vector3.ZERO)
	await _secs(ModelMerge.COOL - 1.0)
	_check(not _gone(w), "weights lie for a quarter of a minute")
	await _secs(1.3)
	_check(_gone(w) and _m.lying.is_empty(), "and are slag")
	var first := _m.lay_down("gunner", 230.0, Vector3(-20, 0, 0))
	for i in ModelMerge.MOST:
		_m.lay_down("gunner", 230.0, Vector3(-15 + i * 4, 0, 0))
	_check(_m.lying.size() == ModelMerge.MOST and _gone(first), "never more than %d" % ModelMerge.MOST, "(%d)" % _m.lying.size())
	var e := await _robot("reaper", Vector3(0, 0, 5))
	await _until(func() -> bool: return e.driver == _m, 3.0)
	_check(e.driver == _m, "(one is on its way)")
	_m.queue_free()
	await _secs(0.2)
	_check(is_instance_valid(e) and e.driver == null, "when the level goes, no robot is left waiting for orders")
	_m = ModelMerge.new()
	add_child(_m)
	# One that cannot get there gives up.
	for q in [Vector3(-3, 1.5, 0), Vector3(3, 1.5, 0), Vector3(0, 1.5, -3), Vector3(0, 1.5, 3)]:
		_solid(q + Vector3(0, 0, -30), Vector3(0.4 if q.x != 0.0 else 6.4, 3, 0.4 if q.z != 0.0 else 6.4))
	var shut := _m.lay_down("gunner", 230.0, Vector3(0, 0, -30))
	_p.global_position = Vector3(0, 0, 40)
	e.global_position = Vector3(0, 0.1, -20)
	await _until(func() -> bool: return not is_instance_valid(shut) or not shut.not_by.is_empty(), ModelMerge.PATIENCE + 4.0)
	_check(is_instance_valid(shut) and shut.not_by.has(e.get_instance_id()) and e.driver == null, "one that cannot get there gives up")
	await _clear()

func _level() -> void:
	_p.queue_free()
	await _secs(0.1)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	var def := LevelDefs.get_def("crucible")
	var lvl := (load("res://scenes/levels/level_crucible.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _secs(2.0)
	var m := lvl.get_node_or_null("ModelMerge") as ModelMerge
	_check(m != null, "the Crucible has it")
	var hero: Vector3 = def["hero"]["pos"]
	_check(m.mould.distance_to(hero) < 0.1 and m.pour == "heart" and GameState.has_task(m.pour), "over its monolith, and its heart pours it")
	var kinds := {}
	for e: Dictionary in def["enemies"]:
		kinds[e["type"]] = true
	var had := {}
	for k: String in kinds:
		had[ModelMerge.gift_of(k)] = true
	_check(had.size() == 3, "its robots leave all three kinds", "(%s)" % ", ".join(had.keys()))
	# Nothing hangs in the mould.
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.8, ModelMerge.TALL, 2.8)
	q.shape = box
	q.transform = Transform3D(Basis(), m.mould + Vector3.UP * (ModelMerge.MOULD_H + ModelMerge.TALL * 0.5))
	q.collision_mask = 1
	var in_it := get_world_3d().direct_space_state.intersect_shape(q, 4).map(func(h: Dictionary) -> String: return "%s at %s" % [(h["collider"] as Node3D).get_path(), (h["collider"] as Node3D).global_position])
	_check(in_it.is_empty(), "there is room for the mould", "(%s)" % ", ".join(in_it))
	_check(m._sign.global_position.y + 1.4 < LevelBuilder.room_height(def), "and for its sign under the roof", "(%.1f of %.1f m)" % [m._sign.global_position.y + 1.4, LevelBuilder.room_height(def)])
	var map := get_world_3d().navigation_map
	await _until(func() -> bool: return NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map, m.out).distance_to(m.out) < 1.5, 5.0)
	_check(NavigationServer3D.map_get_closest_point(map, m.out).distance_to(m.out) < 1.5, "what is poured comes out where it can walk")
	var player := GameState.primary_player()
	(player.get("hp") as Damageable).invulnerable = true
	# A real one falls beside the player, who takes it up, and the display says so.
	var foe: EnemyBase = null
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e != null and e.hp.max_health >= ModelMerge.SMALL and not e.boss_class() and not e._pos_in_hazard(e.global_position):
			foe = e
	var gift := ModelMerge.gift_of(foe.codex_key())
	print("     (a %s of %d robots)" % [foe.codex_key(), get_tree().get_nodes_in_group("enemy").size()])
	m._watch()
	_kill(foe)
	await _secs(0.2)
	_check(m.lying.size() == 1 and m.lying[0].gift == gift, "a robot of the level leaves its %s" % gift)
	player.global_position = m.lying[0].global_position + Vector3(0.5, 0.3, 0)
	await _secs(0.3)
	var hud := lvl.get_node("HUD")
	var lbl: Label = hud.get("_merged_lbl")
	_check(GameState.merged.has(gift) and lbl.visible and lbl.text.contains(tr(gift.to_upper())), "the player takes it up and reads so", "(%s)" % lbl.text)
	var before := get_tree().get_nodes_in_group("enemy").size()
	m.given = [{"gift": "hull", "from": "mauler"}, {"gift": "gun", "from": "reaper"}, {"gift": "hull", "from": "mauler"}]
	var got: Array[EnemyBase] = []
	m.poured.connect(func(e: EnemyBase) -> void: got.append(e))
	for id: String in ["ring1", "ring2", "heart"]:
		GameState.complete_task(id)
	await _until(func() -> bool: return not got.is_empty(), 6.0)
	_check(got.size() == 1 and got[0].codex_key() == "mauler", "the heart overloads, and the soup is poured", "(%d robots before)" % before)
	await _secs(1.0)
	_check(is_instance_valid(got[0]) and got[0].is_on_floor() and got[0].hp.is_alive(), "it stands on the floor")
	LevelIds.unload(lvl)
	await _secs(0.3)
	_check(GameState.merged.is_empty(), "and nothing of it follows the player out")
