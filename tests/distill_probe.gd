extends Node3D
## Probe: DAVID learns from GOLIATH-IX (Distillation, def key `distill`, level suburb_boss), with
## the real boss, whose moves are called by hand, and a player who stands where the case needs one.
## [box]     he waits in it until somebody is near;
## [lesson]  a move at you that he sees and that misses is a lesson, one that hits is noise, one he
##           cannot see is nothing, a slam that could not have reached you is nothing;
## [knows]   after NEED he knows it, calls the next one ahead of time, and every one you dodge from
##           then on he does back: health off GOLIATH past its armour, the slam trips it;
## [letter]  comes for what he knows, carries him off, and he is back later a lesson poorer; shot
##           down it lets him go;
## [stone]   knowing all three, with GOLIATH nearly down, he ends it, and that pays and is the medal;
## [level]   level 6 has him, near the start and on open ground.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/distill_probe.tscn [-- only=stone]

const LevelIds := preload("res://tests/level_ids.gd")
const SEES := Vector3(0, 0, 24)

class Dummy extends CharacterBody3D:
	var camera: Camera3D
	var hp: Damageable
	func _init() -> void:
		collision_layer = 2
		collision_mask = 1
		add_to_group("player")
		var cs := CollisionShape3D.new()
		var c := CapsuleShape3D.new()
		c.radius = 0.4
		c.height = 1.8
		cs.shape = c
		cs.position.y = 0.9
		add_child(cs)
		hp = Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 100000.0
		add_child(hp)
		camera = Camera3D.new()
		camera.position.y = 1.6
		add_child(camera)

var ok := true
var _only: PackedStringArray = []
var _p: Dummy
var _d: Distillation
var _b: EnemyColossus
var _words: Array[String] = []
var _said := {}

func _check(cond: bool, what: String, detail := "") -> void:
	print("  %s %s %s" % ["ok  " if cond else "FAIL", what, detail])
	if not cond:
		ok = false

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(pred: Callable, seconds: float) -> bool:
	var t := 0.0
	while t < seconds:
		if pred.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return pred.call()

func _want(what: String) -> bool:
	if not _only.is_empty() and not _only.has(what):
		return false
	print("-- ", what)
	return true

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.set_state(GameState.State.PLAYING)
	var fl := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(200, 1, 200)
	cs.shape = bs
	fl.add_child(cs)
	fl.position.y = -0.5
	add_child(fl)
	_p = Dummy.new()
	add_child(_p)
	GameState.environmental_kill.connect(func(kind: String, _at: Vector3) -> void: _words.append(kind))
	_run.call_deferred()

func _run() -> void:
	if _want("box"):
		await _the_box()
	if _want("lesson"):
		await _lessons()
	if _want("knows"):
		await _knows()
	if _want("letter"):
		await _letters()
	if _want("stone"):
		await _stone()
	if _want("level"):
		await _level()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## A fresh DAVID beside a fresh GOLIATH that does nothing by itself.
func _new(out_of_box := true) -> void:
	if is_instance_valid(_d):
		_d.queue_free()
	if is_instance_valid(_b):
		_b.queue_free()
	await _ticks(2)
	_said = {"lesson": [], "noise": [], "learned": [], "called": [], "answered": [], "taken": [], "freed": 0, "thrown": 0}
	_p.global_position = SEES
	_p.hp.current_health = _p.hp.max_health
	_b = (load("res://scenes/enemies/colossus.tscn") as PackedScene).instantiate()
	_b.preview = true # no fall from the sky, and it stands still
	add_child(_b)
	_b.hp.invulnerable = false
	_b.target = _p
	_b.state = EnemyBase.State.CHASE
	_d = Distillation.new()
	_d.box_at = Vector3(0, 0, 28)
	_d.tough = 0.6
	add_child(_d)
	for s: String in ["lesson", "noise", "learned", "called", "answered", "taken"]:
		if s == "lesson":
			_d.lesson.connect(func(k: String, _n: int) -> void: _said["lesson"].append(k))
		else:
			_d.connect(s, func(k: Variant) -> void: _said[s].append(k))
	_d.freed.connect(func() -> void: _said["freed"] += 1)
	_d.thrown.connect(func() -> void: _said["thrown"] += 1)
	if out_of_box:
		await _until(func() -> bool: return _d._boss != null and _d.is_now == Distillation.Is.WITH, 3.0)
		await _ticks(40)

## GOLIATH makes a move; it hits, or it does not.
func _move(kind: String, hits := false) -> void:
	match kind:
		"rockets":
			_b.move_began.emit("rockets", 0.6)
		"slam":
			_b.move_began.emit("slam", 0.5)
		"beam":
			_b.move_began.emit("beam", 0.6)
	await _ticks(6)
	if hits:
		_p.hp.apply_damage(14.0, _b)
	await _ticks(50)

func _teach(kinds: Array) -> void:
	for k: String in kinds:
		_d.has[k] = Distillation.NEED[k]

func _the_box() -> void:
	await _new(false)
	_p.global_position = Vector3(0, 0, 60)
	await _ticks(30)
	_check(_d.is_now == Distillation.Is.BOXED and not _d.david.visible, "he waits in his box")
	await _move("rockets")
	_check(_said["lesson"].is_empty(), "and learns nothing in there")
	_p.global_position = Vector3(0, 0, 33)
	await _ticks(60)
	_check(_d.is_now == Distillation.Is.WITH and _d.david.visible, "somebody comes: he is out")
	var off := _p.camera.to_local(_d.david.global_position)
	_check(off.z < -1.5 and off.x < -0.6 and off.length() < 4.0, "he flies at the left edge of what you see", str(off.snappedf(0.1)))
	var clear: Vector3 = _d.david.global_position
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(8, 6, 0.4)
	cs.shape = bs
	wall.add_child(cs)
	add_child(wall)
	wall.global_position = Vector3(0, 3, 31.6)
	await _ticks(60)
	_check(_d.david.global_position.z > 31.8 and clear.z < 31.6, "never in a wall", "z %.1f, without it %.1f" % [_d.david.global_position.z, clear.z])
	wall.queue_free()
	_p.global_position = Vector3(60, 0, 33)
	await _ticks(3)
	_check(_d.david.global_position.distance_to(_p.global_position) < 6.0, "and is there at once when you are put somewhere else")

func _lessons() -> void:
	await _new()
	_check(_d._sees_it, "he sees it across the open")
	_check(is_equal_approx(_b.hp.soak, 0.6), "GOLIATH's armour is the level's")
	await _move("rockets")
	_check(_said["lesson"] == ["rockets"] and _d.has["rockets"] == 1, "a volley that misses is a lesson", str(_said["lesson"]))
	await _move("rockets", true)
	_check(_d.has["rockets"] == 1 and _said["noise"] == ["rockets"], "one that hits is noise")
	_p.hp.apply_damage(5.0, null)
	_b.move_began.emit("rockets", 0.6)
	await _ticks(5)
	_p.hp.apply_damage(5.0, null)
	await _ticks(50)
	_check(_d.has["rockets"] == 2, "what somebody else does to you is not GOLIATH's")
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(60, 30, 1)
	cs.shape = bs
	wall.add_child(cs)
	add_child(wall)
	wall.global_position = Vector3(0, 10, 12)
	await _ticks(20)
	await _move("rockets")
	_check(not _d._sees_it and _d.has["rockets"] == 2, "behind a house he sees nothing")
	bs.size = Vector3(60, 1.2, 1) # a footbridge across its chest
	var chest := _d._chest()
	var way := _d.david.global_position.lerp(chest, 0.5)
	wall.global_position = way
	wall.rotation.x = 0.0
	await _ticks(20)
	_check(_d._sees_it, "past a footbridge he does, as you do")
	wall.queue_free()
	await _ticks(20)
	await _move("slam")
	_check(_d.has["slam"] == 0, "a slam 24 m away was never at you")
	_p.global_position = Vector3(0, 0, _b.slam_radius - 2.0)
	await _ticks(20)
	await _move("slam")
	_check(_d.has["slam"] == 1, "one you ran out of is a lesson")
	var note := _d.notes()
	_check(note.contains("●●○○") and note.contains("●○") and not note.contains(tr("BEAM")), "his notes say so, and no word of what it has not shown", note.replace("\n", " / "))
	# The real thing: each of its moves says so itself.
	var began: Array[String] = []
	_b.move_began.connect(func(k: String, _s: float) -> void: began.append(k))
	_b._fire_artillery()
	_b._begin_slam()
	_b._begin_beam()
	_check(began == (["rockets", "slam", "beam"] as Array[String]), "GOLIATH's own moves are what he hears of", str(began))
	_b._drop_moves()
	GameState.difficulty = 0
	await _new()
	await _move("beam")
	_check(_d.knows("beam") and _said["learned"] == ["beam"], "on EASY, where it rests longer, one beam is enough")
	GameState.difficulty = 1

func _knows() -> void:
	await _new()
	for i in 4:
		await _move("rockets")
	_check(_d.knows("rockets") and _said["learned"] == ["rockets"], "four and he knows ROCKETS")
	_check(_said["answered"].is_empty(), "he has not done one yet")
	var was := _b.hp.current_health
	await _move("rockets")
	await _ticks(60)
	var off := (was - _b.hp.current_health) / _b.hp.max_health
	_check(_said["answered"] == ["rockets"] and absf(off - Distillation.ANSWER["rockets"]) < 0.002, "the next one you dodge comes back", "%.1f %%" % (off * 100.0))
	_check(is_equal_approx(_b.hp.soak, 0.6), "and the armour is as it was")
	was = _b.hp.current_health
	await _move("rockets", true)
	await _ticks(60)
	_check(_said["answered"].size() == 1 and is_equal_approx(_b.hp.current_health, was), "one that hits you does not")
	# Ahead of time.
	_b.state = EnemyBase.State.ATTACK
	_b._artillery_cd = 3.0
	_b._slam_cd = 9.0
	_b._beam_cd = 9.0
	await _ticks(5)
	_b._artillery_cd = 0.8
	await _ticks(5)
	_check(_said["called"].is_empty(), "rockets he does not call: everybody sees them")
	_b._artillery_cd = 99.0
	_check(await _until(func() -> bool: return _d._asked == 1, Distillation.ASKS_AFTER + 6.0) and Distillation.CLOSER.has(_d._bubble.text), "who only knows ROCKETS asks you to stand close")
	_p.global_position = Vector3(0, 0, 8)
	_b._slam_cd = 0.5
	await _ticks(5)
	_check(_said["called"].is_empty(), "a move he does not know he does not call")
	_teach(["slam"])
	_b._slam_cd = 3.0
	await _ticks(5)
	_check(_said["called"].is_empty(), "nor one that is 3 s away")
	_b._slam_cd = 0.8
	await _ticks(3)
	_check(_said["called"] == ["slam"] and not get_tree().get_nodes_in_group("strike_zone").is_empty(), "a slam he knows has its ring on the floor 0.8 s before GOLIATH moves")
	await _ticks(20)
	_check(_said["called"].size() == 1, "and he says so once")
	_b._slam_cd = 9.0
	was = _b.hp.current_health
	await _move("slam")
	_check(_said["answered"].back() == "slam" and _b._emp_t > 0.0 and was - _b.hp.current_health > _b.hp.max_health * Distillation.ANSWER["slam"] * 0.95, "his slam trips it")
	_teach(["beam"])
	_p.global_position = SEES
	await _until(func() -> bool: return _b._emp_t <= 0.0, 4.0)
	await _ticks(60)
	was = _b.hp.current_health
	await _move("beam")
	await _ticks(60)
	off = (was - _b.hp.current_health) / _b.hp.max_health
	_check(_said["answered"].back() == "beam" and absf(off - Distillation.ANSWER["beam"]) < 0.002, "his beam is thin and it counts", "%.1f %%" % (off * 100.0))

func _letters() -> void:
	await _new()
	_b.state = EnemyBase.State.ATTACK
	_b._artillery_cd = 99.0
	_b._slam_cd = 99.0
	_d._letter_t = 99.0
	await _ticks(10)
	_check(_d.letter == null, "nobody writes to somebody who knows nothing")
	_teach(["rockets"])
	_check(await _until(func() -> bool: return _d.letter != null, 1.0), "who knows a move gets a letter")
	_check(_d.letter.is_in_group("shot_panel") and _d.letter.collision_layer == 4 and not _d.letter.is_in_group("enemy"), "it is no robot")
	await _ticks(75) # out from in front of GOLIATH
	var eye := _p.camera.global_position
	var q := PhysicsRayQueryParameters3D.create(eye, eye + (_d.letter.global_position - eye) * 1.2, 0b101)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	_check(hit.get("collider") == _d.letter, "a shot meets it")
	_check(await _until(func() -> bool: return _d.is_now == Distillation.Is.HELD, 12.0), "it gets to him")
	_check(_said["taken"] == [false], "and has him")
	var up: float = _d.david.global_position.y
	await _ticks(60)
	_check(_d.david.global_position.y > up + 2.5, "it goes up with him first")
	await _ticks(int((Distillation.CLIMBS - 1.0) * 60.0) + 5)
	await _move("rockets")
	_check(_said["answered"].is_empty(), "he does nothing in there")
	var at: Vector3 = _d.david.global_position
	await _ticks(60)
	_check(_d.david.global_position.distance_to(_b.global_position) < at.distance_to(_b.global_position) - 1.5, "it carries him to GOLIATH")
	_d.letter.hp.apply_damage(200.0, _p)
	await _ticks(2)
	_check(_d.is_now == Distillation.Is.WITH and _said["freed"] == 1 and _d.letter == null, "shot down it lets him go")
	_check(_d.has["rockets"] == 4, "with all he knows")
	_d.send_letter()
	await _ticks(20)
	_d.letter.hp.apply_damage(200.0, _p)
	await _ticks(2)
	_check(_d.letter == null and _said["freed"] == 1 and _said["taken"].size() == 1, "one shot on its way never has him")
	_d.send_letter()
	_p.global_position = Vector3(0, 0, 5) # as near to GOLIATH as can be
	await _until(func() -> bool: return _d.is_now == Distillation.Is.HELD, 12.0)
	var since := 0.0
	while _d.is_now == Distillation.Is.HELD and since < 30.0:
		await get_tree().physics_frame
		since += get_physics_process_delta_time()
	_check(_d.is_now == Distillation.Is.GONE, "one that nobody shoots takes him down")
	_check(since > 4.0, "and beside GOLIATH, too, there is time to shoot it", "%.1f s" % since)
	_p.global_position = SEES
	_check(not _d.david.visible and _d.has["rockets"] == 3 and not _d.knows("rockets"), "and a lesson with him")
	await _move("rockets")
	_check(_d.has["rockets"] == 3, "he learns nothing while he is away")
	_check(await _until(func() -> bool: return _d.is_now == Distillation.Is.WITH, Distillation.TAKEN_DOWN + 1.0), "there is a mirror")
	await _ticks(30)
	_check(_d.david.visible and _d.david.global_position.distance_to(_p.global_position) < 5.0, "and he is with you again")

func _stone() -> void:
	await _new()
	_teach(["rockets", "slam", "beam"])
	_b.hp.current_health = _b.hp.max_health * 0.3
	await _ticks(20)
	_check(_d.is_now == Distillation.Is.WITH, "at 30 % he waits")
	_b.hp.current_health = _b.hp.max_health * 0.14
	_d.has["beam"] = 1
	await _ticks(20)
	_check(_d.is_now == Distillation.Is.WITH, "with one lesson missing he waits")
	_d.has["beam"] = 2
	var medal := [0]
	GameState.one_stone.connect(func() -> void: medal[0] += 1)
	var score := GameState.score
	_words.clear()
	await _ticks(5)
	_check(_d.is_now == Distillation.Is.STONE, "with all of it he takes a run-up")
	_check(await _until(func() -> bool: return _said["thrown"] == 1, 5.0), "and flies")
	await _ticks(3)
	_check(not is_instance_valid(_b) or not _b.hp.is_alive(), "GOLIATH is down")
	_check(_words == (["stone"] as Array[String]) and medal[0] == 1 and GameState.score >= score + GameState.STONE_BONUS, "which pays", "(%s, +%d)" % [_words, GameState.score - score])
	_check(await _until(func() -> bool: return _d.is_now == Distillation.Is.WITH, 6.0), "he gets up again")
	await _ticks(60)
	_check(_d.david.global_position.distance_to(_p.global_position) < 5.0 and not _d.is_in_group("holds_events"), "and comes back")
	# Somebody is faster.
	await _new()
	_teach(["rockets", "slam", "beam"])
	_d.send_letter()
	await _until(func() -> bool: return _d.is_now == Distillation.Is.HELD, 12.0)
	_b.hp.apply_damage(99999.0, _p)
	await _ticks(5)
	_check(_d.is_now == Distillation.Is.WITH and _d.letter == null, "GOLIATH down by a gun while a letter has him: the letter goes with it")

func _level() -> void:
	if is_instance_valid(_d):
		_d.queue_free()
	_p.queue_free()
	await _ticks(3)
	var lvl: Node = (load("res://scenes/levels/level_suburb_boss.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _ticks(60)
	var ds := lvl.find_children("*", "Distillation", true, false)
	_check(ds.size() == 1, "level 6 has him")
	if ds.size() == 1:
		var d: Distillation = ds[0]
		var pl := GameState.primary_player()
		var box := d.to_global(d.box_at)
		var far := pl.global_position.distance_to(box)
		_check(far > Distillation.OPENS * 0.5 and far < 14.0, "his box is near the start", "%.1f m" % far)
		var sh := PhysicsShapeQueryParameters3D.new()
		var s := BoxShape3D.new()
		s.size = Vector3(1.6, 1.0, 1.6)
		sh.shape = s
		sh.transform.origin = box + Vector3.UP * 0.8
		sh.collision_mask = 1
		_check(get_viewport().world_3d.direct_space_state.intersect_shape(sh).is_empty(), "and nothing stands in it")
		pl.global_position = box + Vector3(1.5, 0.5, 0)
		await _ticks(30)
		_check(d.is_now == Distillation.Is.WITH, "the real player lets him out")
	for l: String in Distillation.NOISE + Distillation.BLIND + Distillation.KNOWN.values() + [Distillation.HELLO, Distillation.TEACH, Distillation.TEACH_LETTER, \
			Distillation.SPOTTED, Distillation.ALL_OF_IT, Distillation.HAS_ME, Distillation.THANKS, Distillation.BACK_AGAIN, Distillation.LAST_WORDS, Distillation.ONE_STONE, Distillation.IT_FELL]:
		TranslationServer.set_locale("de")
		if tr(l) == l:
			_check(false, "German has a row for: " + l)
		TranslationServer.set_locale("en")
	LevelIds.unload(lvl)
	await _ticks(5)
