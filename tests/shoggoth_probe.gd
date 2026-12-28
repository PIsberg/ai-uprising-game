extends Node3D
## SHOGGOTH (EnemyShoggoth): wired into builder, codex, armour table, hint and four levels. Behind
## its smile the heap takes SOFT of a hit, and all it does is a hug that misses whoever stands behind
## it, out of reach or behind a wall. A shot at the front meets the mask. With the mask off it takes
## BARE, is faster, and has two moves: three lanes (who stands between them, past them or behind a
## wall is not hit) and one cable round (jump it; once each). Then a new, thicker mask, unless it is
## hurt in time, and none after MASKS. An EMP, a hijack and a stagger stop a move. It dies with its
## mask off and is gone.
##   godot --headless --path . --audio-driver Dummy res://tests/shoggoth_probe.tscn

const SCENE := preload("res://scenes/enemies/shoggoth.tscn")
const LEVELS := ["grok", "overseer", "sublevel", "titan"]

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _s: EnemyShoggoth

func _check(ok: bool, what: String, more: Variant = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  ", more)
	if not ok:
		_fails.append("%s %s" % [what, more])

func _until(what: Callable, s: float) -> bool:
	for i in int(s * 60.0):
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()

func _ticks(n: int) -> void:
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

func _stand_in(at: Vector3) -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.add_to_group("player")
	p.collision_layer = 2
	var cs := CollisionShape3D.new()
	cs.shape = CapsuleShape3D.new()
	cs.position.y = 1.0
	p.add_child(cs)
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 100000.0
	p.add_child(hp)
	add_child(p)
	p.global_position = at
	return p

## A fresh one at the origin that looks at the player (-Z) and starts nothing by itself.
func _fresh(setup := func(_e: EnemyShoggoth) -> void: pass) -> EnemyShoggoth:
	if is_instance_valid(_s):
		_s.free()
	_p.global_position = Vector3(0, 0, -3)
	_s = SCENE.instantiate()
	setup.call(_s)
	add_child(_s)
	_s.global_position = Vector3(0, 0.02, 0)
	await _ticks(3)
	_s.target = _p
	_s.set_state(EnemyBase.State.CHASE)
	_s._attack_timer = 1000.0
	await _ticks(2)
	return _s

func _bare() -> void:
	_s._mask_hp.apply_damage(9999.0, _p)
	_s._attack_timer = 1000.0
	await _ticks(2)

## It starts something by itself, or how it stood there instead.
func _starts() -> String:
	_s.set_state(EnemyBase.State.CHASE)
	_s.target = _p
	_s._attack_timer = 0.0
	if await _until(func() -> bool:
			_s._see_cache.clear() # what it saw lasts 80 ms of real time, in which a fast run plays 3 s
			return _s.move != EnemyShoggoth.Move.NONE, 3.0):
		return ""
	return "state %s, target %s, timer %.2f, sees %s, at %v, off %v, evade %.1f, grace %s" % [EnemyBase.State.find_key(_s.state), _s.target, _s._attack_timer,
			_s.can_see_target(_p) if _s.has_method("can_see_target") else _s._can_see(_p), _s.global_position, _p.global_position, _s._evade_t, GameState.attack_grace_active()]

## What a move costs somebody who steps there once it no longer turns (metres from the heap; `up`
## off the floor from the moment it lands).
func _cost(what: EnemyShoggoth.Move, at: Vector3, up := 0.0) -> float:
	_s.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0))
	_p.global_position = Vector3(0, 0, -5)
	_s.target = _p
	_hp.current_health = 100000.0
	_s._begin(what)
	var tell := _s._move_t
	await _until(func() -> bool: return _s._move_t < tell * (EnemyShoggoth.LOCK - 0.03), 3.0)
	_p.global_position = at
	await _until(func() -> bool: return _s._move_t < tell * 0.1, 3.0)
	var early := 100000.0 - _hp.current_health
	if early > 0.0:
		_check(false, "nothing lands during the tell", early)
	_p.global_position = at + Vector3.UP * up
	await _until(func() -> bool: return _s.move == EnemyShoggoth.Move.NONE, 3.0)
	_s._attack_timer = 1000.0
	return 100000.0 - _hp.current_health

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	_box(Vector3(80, 1, 80), Vector3(0, -0.5, 0))
	_p = _stand_in(Vector3(0, 0, -3))
	_hp = _p.get_node("Damageable")
	_hp.current_health = 100000.0

	print("-- wiring")
	_check(LevelBuilder.ENEMY_SCENES.has("shoggoth") and EnemyCodex.ENTRIES.has("shoggoth") and EnemyCodex.ORDER.has("shoggoth"), "builder and codex know it")
	_check(DamageMatrix.ARMOUR.has("shoggoth") and HitShell.BOXES.has("shoggoth"), "so do the armour table and the shell")
	_check(GameState.MECHANIC_HINTS.has("shoggoth"), "there is a hint")
	for id: String in LEVELS:
		var n := (LevelDefs.get_def(id)["enemies"] as Array).filter(func(e: Dictionary) -> bool: return e["type"] == "shoggoth").size()
		_check(n == 1, "one is in " + id, n)
	for lang: String in ["es", "fr", "de", "pt"]:
		TranslationServer.set_locale(lang)
		var plain: Array = []
		for kind: String in EnemyShoggoth.LINES:
			plain.append_array(EnemyShoggoth.LINES[kind].filter(func(l: String) -> bool: return tr(l) == l))
		_check(plain.is_empty() and tr("RLHF ROUND %d: BE NICE") != "RLHF ROUND %d: BE NICE", "it speaks " + lang, plain)
	TranslationServer.set_locale("en")

	print("-- behind the smile")
	await _fresh()
	_check(_s.smiles() and _s.masks == 1, "it comes with a smile on")
	_check(_s.has_meta(&"speaks"), "what it says is not written over by what robots think")
	var full := _s.hp.current_health
	_s.hp.apply_damage(100.0, _p)
	_check(absf(full - _s.hp.current_health - 100.0 * EnemyShoggoth.SOFT) < 0.5, "the heap takes a fifth of a hit", full - _s.hp.current_health)
	var q := PhysicsRayQueryParameters3D.create(Vector3(0, 1.5, -6), Vector3(0, 1.5, 0), 5)
	var met := HitShell.ray(get_world_3d().direct_space_state, q)
	_check(not met.is_empty() and met["collider"] == _s._mask, "a shot at its front meets the mask", met.get("collider"))
	q = PhysicsRayQueryParameters3D.create(Vector3(0, 1.5, 6), Vector3(0, 1.5, 0), 5)
	met = HitShell.ray(get_world_3d().direct_space_state, q)
	_check(not met.is_empty() and met["collider"] != _s._mask, "a shot at its back does not", met.get("collider"))
	var hug := await _cost(EnemyShoggoth.Move.HUG, Vector3(0, 0, -2.2))
	_check(hug > 5.0, "the hug hurts in front of it", hug)
	_check(await _cost(EnemyShoggoth.Move.HUG, Vector3(0, 0, 2.2)) == 0.0, "but not behind it")
	_check(await _cost(EnemyShoggoth.Move.HUG, Vector3(0, 0, -EnemyShoggoth.HUG_R - 0.4)) == 0.0, "nor out of its reach")
	var wall := _box(Vector3(3, 3, 0.2), Vector3(0, 1.5, -1.9))
	await _ticks(2)
	_check(await _cost(EnemyShoggoth.Move.HUG, Vector3(0, 0, -2.5)) == 0.0, "nor behind a wall")
	wall.free()
	_p.global_position = Vector3(0, 0, -2)
	var why := await _starts()
	_check(why == "" and _s.move == EnemyShoggoth.Move.HUG, "by itself it hugs", why)

	print("-- without it")
	await _fresh()
	var slow := _s.move_speed
	await _bare()
	_check(_s.phase == EnemyShoggoth.Phase.BARE and not _s.smiles(), "the mask comes off")
	_check(not _s._mask.visible and _s._mask.collision_layer == 0, "and is neither seen nor hit")
	_check(find_child("ShoggothMask*", true, false) != null, "it lies on the floor")
	_check(_s.move_speed > slow * 1.5, "it is faster", "%.1f -> %.1f" % [slow, _s.move_speed])
	full = _s.hp.current_health
	_s.hp.apply_damage(50.0, _p)
	_check(absf(full - _s.hp.current_health - 50.0 * EnemyShoggoth.BARE_TAKES) < 0.5, "and takes more of a hit", full - _s.hp.current_health)
	_s.hp.current_health = _s.hp.max_health
	_s._phase_t = 1000.0
	_p.global_position = Vector3(5, 0, -5)
	_s._begin(EnemyShoggoth.Move.LASH)
	await _until(func() -> bool: return _s.move == EnemyShoggoth.Move.NONE, 3.0)
	var off := absf(rad_to_deg((-_s.global_basis.z).signed_angle_to(Vector3(1, 0, -1), Vector3.UP)))
	_check(off < 6.0, "it turns to whom it lashes at", "%.1f degrees off" % off)
	var lash := await _cost(EnemyShoggoth.Move.LASH, Vector3(0, 0, -7))
	_check(lash > 5.0, "a cable comes down on the middle lane", lash)
	var turned := Vector3(0, 0, -8).rotated(Vector3.UP, deg_to_rad(EnemyShoggoth.LASH_FAN))
	_check(await _cost(EnemyShoggoth.Move.LASH, turned) == lash, "and on the left one")
	_check(await _cost(EnemyShoggoth.Move.LASH, turned * Vector3(-1, 1, 1)) == lash, "and on the right one")
	_check(await _cost(EnemyShoggoth.Move.LASH, Vector3(0, 0, -8).rotated(Vector3.UP, deg_to_rad(EnemyShoggoth.LASH_FAN * 0.5))) == 0.0, "between two of them nothing happens")
	_check(await _cost(EnemyShoggoth.Move.LASH, Vector3(0, 0, -EnemyShoggoth.LASH_LEN - 0.4)) == 0.0, "nor past their ends")
	_s.stage = 2
	var gap := Vector3(0, 0, -8).rotated(Vector3.UP, deg_to_rad(EnemyShoggoth.LASH_FAN * 0.5))
	_check(await _cost(EnemyShoggoth.Move.LASH, gap) == lash, "from the second round on it lashes twice, and the second time into the gaps")
	_check(await _cost(EnemyShoggoth.Move.LASH, Vector3(0, 0, -8)) == lash, "where the first came down the second does not")
	_check(await _cost(EnemyShoggoth.Move.LASH, gap * Vector3(3.6, 1, 0)) == 0.0, "beside all of them nothing does")
	_s.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0))
	_p.global_position = Vector3(0, 0, -8)
	_hp.current_health = 100000.0
	_s._begin(EnemyShoggoth.Move.LASH)
	await _until(func() -> bool: return _s._move_t < _s._tell * 0.4, 3.0)
	_p.global_position = gap
	await _until(func() -> bool: return _s._again, 3.0)
	_check(_s._zones.size() == 4, "four lanes are lit for the second", _s._zones.size())
	_p.global_position = Vector3(0, 0, -8)
	await _until(func() -> bool: return _s.move == EnemyShoggoth.Move.NONE, 3.0)
	_s._attack_timer = 1000.0
	_check(_hp.current_health == 100000.0, "whoever steps into a gap and back out is hit by neither", 100000.0 - _hp.current_health)
	_s.stage = 1
	wall = _box(Vector3(3, 3, 0.2), Vector3(0, 1.5, -4))
	await _ticks(2)
	_check(await _cost(EnemyShoggoth.Move.LASH, Vector3(0, 0, -7)) == 0.0, "nor behind a wall")
	wall.free()
	await _ticks(2)
	for side: Vector3 in [Vector3(0, 0, -4), Vector3(3, 0, 3), Vector3(-4, 0, 0)]:
		var c := await _cost(EnemyShoggoth.Move.SWEEP, side)
		_check(absf(c - lash * EnemyShoggoth.SWEEP_HURTS / EnemyShoggoth.LASH_HURTS) < 0.1, "the cable that goes round hits once at %s" % side, c)
	_hp.current_health = 100000.0
	_s._begin(EnemyShoggoth.Move.SWEEP)
	while _s.move != EnemyShoggoth.Move.NONE: # somebody who runs round with it
		var turn := maxf(_s._swept, 0.0) * TAU + 0.02
		_p.global_position = _s.to_global(Vector3(sin(turn), 0, cos(turn)) * 3.0) * Vector3(1, 0, 1)
		await get_tree().physics_frame
	_check(absf(100000.0 - _hp.current_health - EnemyShoggoth.SWEEP_HURTS) < 0.1, "nobody is hit twice by one", 100000.0 - _hp.current_health)
	_check(await _cost(EnemyShoggoth.Move.SWEEP, Vector3(0, 0, -4), 0.7) == 0.0, "whoever is in the air is over it")
	_check(await _cost(EnemyShoggoth.Move.SWEEP, Vector3(0, 0, -EnemyShoggoth.SWEEP_R - 0.4)) == 0.0, "whoever is out of reach is not hit")
	var seen := {}
	_p.global_position = Vector3(0, 0, -4)
	for i in 3:
		why = await _starts()
		_check(why == "", "it goes on", why)
		seen[_s.move] = true
		_check(_s._zones.size() == (3 if _s.move == EnemyShoggoth.Move.LASH else 1), "what it will hit is lit", _s._zones.size())
		await _until(func() -> bool: return _s.move == EnemyShoggoth.Move.NONE, 4.0)
	_check(seen.has(EnemyShoggoth.Move.LASH) and seen.has(EnemyShoggoth.Move.SWEEP) and not seen.has(EnemyShoggoth.Move.HUG), "close by it does both by turns", seen.keys())
	_s._attack_timer = 1000.0

	print("-- the next smile")
	_s._phase_t = 0.1
	_check(await _until(func() -> bool: return _s.phase == EnemyShoggoth.Phase.TRAINING, 2.0), "after a while it is trained")
	_s._attack_timer = 0.0
	full = _s.hp.current_health
	_s.hp.apply_damage(200.0, _p)
	_check(_s.hp.current_health == full, "its eyes are shut at first, and nothing gets through")
	await _ticks(int(EnemyShoggoth.SHUT * 60.0) + 3)
	_check(_s.move == EnemyShoggoth.Move.NONE, "it stands still meanwhile")
	_s.hp.apply_damage(EnemyShoggoth.INTERRUPT * 0.6, _p)
	_check(_s.phase == EnemyShoggoth.Phase.TRAINING, "a scratch does not stop that")
	_s.hp.apply_damage(EnemyShoggoth.INTERRUPT * 0.6, _p)
	_check(_s.phase == EnemyShoggoth.Phase.BARE and _s.masks == 1 and not _s._mask.visible, "a wound does, and the round does not count")
	_s._attack_timer = 1000.0
	for round_no in [2, 3]:
		_s.stage = 1
		_s._phase_t = 0.1
		_s.hp.current_health = _s.hp.max_health
		_check(await _until(func() -> bool: return _s.smiles(), EnemyShoggoth.TRAIN + 2.0), "smile %d is on" % round_no)
		_check(_s.masks == round_no and _s._mask_hp.current_health > EnemyShoggoth.MASK_HP * pow(1.3, round_no - 1), "and thicker", _s._mask_hp.current_health)
		_check(_s._mask.visible and absf(_s.move_speed - slow) < 0.01, "and it is slow again", _s.move_speed)
		await _ticks(3)
		_check(_s._mask.collision_layer == 4, "and it can be shot off")
		await _bare()
	_check(_s._phase_t > 1000000.0, "after the last there is no other", _s._phase_t)

	print("-- a third at a time")
	await _fresh()
	await _bare()
	full = _s.hp.max_health
	_s._begin(EnemyShoggoth.Move.LASH)
	_s.hp.apply_damage(full * 0.7, _p)
	_check(absf(_s.hp.current_health - full * 2.0 / 3.0) < 0.5, "one round costs it a third, whatever hits it", _s.hp.current_health / full)
	_check(_s.phase == EnemyShoggoth.Phase.TRAINING and _s.move == EnemyShoggoth.Move.NONE and _s._zones.is_empty(), "there it drops what it does and is trained")
	await _ticks(int(EnemyShoggoth.SHUT * 60.0) + 3)
	_s.hp.apply_damage(EnemyShoggoth.INTERRUPT + 1.0, _p)
	_s._attack_timer = 1000.0
	_check(_s.phase == EnemyShoggoth.Phase.BARE and _s.masks == 1, "that can be stopped as well")
	_s.hp.apply_damage(full * 0.7, _p)
	_check(absf(_s.hp.current_health - full / 3.0) < 0.5 and _s.phase == EnemyShoggoth.Phase.TRAINING, "and then the next third is to be had", _s.hp.current_health / full)
	await _ticks(int(EnemyShoggoth.SHUT * 60.0) + 3)
	_s.hp.apply_damage(EnemyShoggoth.INTERRUPT + 1.0, _p)
	_s.hp.apply_damage(full * 0.7, _p)
	_check(not _s.hp.is_alive(), "and the last: whoever stops every run never sees another smile", _s.masks)
	await _fresh()
	await _bare()
	_s.hp.apply_damage(full * 3.0, _p)
	_check(not _s.hp.is_alive(), "what finishes any robot finishes it")

	print("-- what stops it")
	for how: String in ["emp", "hijack", "stagger"]:
		await _fresh()
		await _bare()
		_s._phase_t = 1000.0
		_p.global_position = Vector3(0, 0, -5)
		_hp.current_health = 100000.0
		_s._begin(EnemyShoggoth.Move.LASH)
		await _ticks(10)
		match how:
			"emp":
				_s.emp_disable(3.0)
			"hijack":
				_s.hijack(3.0, null, false)
			"stagger":
				_s.set_state(EnemyBase.State.STAGGER)
				_s._on_staggered()
		await _ticks(4)
		_check(_s.move == EnemyShoggoth.Move.NONE and _s._zones.is_empty(), "%s: the lash is off and its lanes go out" % how)
		await _ticks(60)
		_check(_hp.current_health == 100000.0, "%s: and nothing lands" % how, 100000.0 - _hp.current_health)
	await _fresh()
	_s.collision_layer = 0
	await _ticks(3)
	_check(_s._mask.collision_layer == 0, "while it is taken out of the fight its mask is no target")
	_check(_s.boss_class(), "it is too big to steal")
	await _fresh(func(e: EnemyShoggoth) -> void: e._speed_mult = 1.5)
	var mult := _s._speed_mult
	await _bare()
	_check(absf(_s.move_speed - EnemyShoggoth.RUSH * mult) < 0.01, "what an elite or the tier does to its speed lasts", "%.2f x %.2f" % [_s.move_speed, mult])

	print("-- its end")
	await _fresh()
	for m in find_children("ShoggothMask*", "", true, false):
		m.free()
	var gone: WeakRef = weakref(_s)
	_s.hp.apply_damage(99999.0, _p, false, null, true)
	await _ticks(3)
	_check(_s.state == EnemyBase.State.DEAD and _s._mask.collision_layer == 0 and not _s._mask.visible, "it dies, and its mask is no target")
	_check(find_child("ShoggothMask*", true, false) != null, "the mask lies there, and smiles")
	_check(await _until(func() -> bool: return gone.get_ref() == null, 6.0), "and it runs out over the floor and is gone")

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)
