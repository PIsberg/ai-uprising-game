extends Node3D
## APEX ENDOFRAME calls the gun in the player's hand (ToolUse), and the rack that lends it
## (WeaponManager.lend, give_back).
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/tool_use_probe.tscn [-- only=empty]

const LevelIds := preload("res://tests/level_ids.gd")
const PLAYER := preload("res://scenes/player/player.tscn")
const BOSS := preload("res://scenes/enemies/terminator.tscn")
const GUN := "res://scenes/weapons/%s.tscn"

var _fails := 0
var _only := PackedStringArray()
var _p: CharacterBody3D
var _wm: WeaponManager
var _hp: Damageable
var _b: EnemyTerminator
var _u: ToolUse
var _log: Array[String] = []

func _check(ok: bool, what: String, more := "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", what, more])
	if not ok:
		_fails += 1

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(what: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit:
		if what.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return what.call()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	GameState.difficulty = GameState.Difficulty.NORMAL
	_block(Vector3(0, -0.5, 0), Vector3(300, 1, 300))
	for part: String in ["rack", "call", "cover", "use", "empty", "loose", "two", "gone", "guns", "emp", "vote", "last", "level"]:
		if not _only.is_empty() and not _only.has(part):
			continue
		print("-- ", part)
		await call("_" + part)
		await _clear_up()
	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit(0 if _fails == 0 else 1)

func _block(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	body.global_position = at
	return body

## A player with these guns, the last of them in hand.
func _someone(guns: Array) -> void:
	_p = PLAYER.instantiate()
	add_child(_p)
	_p.global_position = Vector3(0, 0.1, 0)
	_wm = _p.find_child("WeaponHolder", true, false)
	_hp = _p.get_node("Damageable")
	_hp.max_health = 100000.0
	_hp.current_health = 100000.0
	await _ticks(3)
	for g: String in guns:
		_wm.add_weapon(load(GUN % g))
	for w: Weapon in _wm.weapons.duplicate(): # no more than those
		if not guns.has(w.scene_file_path.get_file().get_basename()):
			_wm.weapons.erase(w)
			w.queue_free()
	_wm._watch_rack = _wm.weapons.size()
	_wm.current_index = -1
	_hand(String(guns[-1]))
	await _ticks(2)

func _gun(g: String) -> Weapon:
	for w: Weapon in _wm.weapons + _wm.lent:
		if is_instance_valid(w) and w.scene_file_path == GUN % g:
			return w
	return null

func _hand(g: String) -> void:
	_wm._equip(_wm.weapons.find(_gun(g)))

func _names(of: Array) -> String:
	return " ".join(of.map(func(w: Weapon) -> String: return w.scene_file_path.get_file().get_basename()))

## ENDOFRAME 14 m before them, risen, and the rule.
func _boss() -> void:
	_u = ToolUse.new()
	add_child(_u)
	_log.clear()
	_u.called.connect(func(_w: Node3D) -> void: _log.append("called"))
	_u.took.connect(func(g: Weapon, n: int) -> void: _log.append("took %s %d" % [g.scene_file_path.get_file().get_basename(), n]))
	_u.hung.connect(func(why: String) -> void: _log.append("hung " + why))
	_u.returned.connect(func(g: Weapon) -> void: _log.append("back " + g.scene_file_path.get_file().get_basename()))
	_b = BOSS.instantiate()
	add_child(_b)
	_b.global_position = Vector3(0, 0.05, -14)
	_b._rise_target_y = 0.05
	await _until(func() -> bool: return not _b._rising and _u.boss == _b, 5.0)
	_b.target = _p
	_b.set_state(EnemyBase.State.ATTACK)

func _calls(limit := 6.0) -> bool:
	_u._next = 0.0
	_b.target = _p
	return await _until(func() -> bool: return _u.state == ToolUse.Is.CALLING, limit)

func _has_it(limit := 4.0) -> bool:
	return await _until(func() -> bool: return _u.state != ToolUse.Is.CALLING, limit)

func _clear_up() -> void:
	for n in [_u, _b, _p]:
		if is_instance_valid(n):
			n.queue_free()
	_u = null
	_b = null
	_p = null
	GameState.difficulty = GameState.Difficulty.NORMAL
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _ticks(5)

# ---------- the rack ----------

func _rack() -> void:
	await _someone(["pistol", "rifle", "shotgun"])
	var says: Array[String] = []
	_wm.weapon_lent.connect(func(w: Weapon) -> void: says.append("lent " + _names([w])))
	_wm.weapon_back.connect(func(w: Weapon) -> void: says.append("back " + _names([w])))
	var gun := _gun("shotgun")
	gun.mag = 4
	gun.reload_started.connect(func(_w: Weapon) -> void: says.append("reload"))
	var n := _wm.lend(gun)
	_check(n == 4 and _names(_wm.weapons) == "pistol rifle" and _names(_wm.lent) == "shotgun", "a lent gun is out of the rack with what is in it", "%d, %s" % [n, _names(_wm.weapons)])
	_check(_wm.current == _gun("rifle") and _wm.current.visible and not gun.visible, "and the next best is in your hand", _names([_wm.current]))
	await _ticks(240)
	_check(gun.mag == 4 and not gun.is_reloading(), "nobody fills it up meanwhile", str(gun.mag))
	_check(_wm.weapons.size() == 2 and _wm._watch_ok and _wm.current == _gun("rifle"), "the watchdog has nothing against it")
	gun.reserve = 5
	_check(not _wm.add_weapon(load(GUN % "shotgun")) and _wm.weapons.size() == 2 and gun.reserve == gun.data.reserve_max, "one more of it on the floor is ammo for it, no second one", "%d, %d" % [_wm.weapons.size(), gun.reserve])
	gun.reserve = 5
	var box := (load("res://scenes/pickups/ammo_box.tscn") as PackedScene).instantiate() as Pickup
	add_child(box)
	box._on_body_entered(_p)
	_check(gun.reserve > 5, "a box of ammo has some for it too", str(gun.reserve))
	_wm.give_back(gun)
	_check(_names(_wm.weapons) == "pistol rifle shotgun" and _wm.lent.is_empty() and _wm.current == _gun("rifle"), "it comes back into its slot, not into your hand", _names(_wm.weapons))
	_check(await _until(func() -> bool: return gun.mag == gun.eff_mag_size(), 5.0), "and is filled up there", str(gun.mag))
	_check(says == (["lent shotgun", "back shotgun", "reload"] as Array[String]), "the HUD hears of both, and of a reload when it is back", str(says))
	var rifle := _gun("rifle")
	rifle.mag = 11
	rifle.start_reload()
	await _ticks(10)
	_check(rifle.is_reloading() and _wm.lend(rifle) == 0, "in the middle of a reload there is nothing in it")
	_wm.give_back(rifle, true)
	_check(rifle.mag == rifle.eff_mag_size() and not rifle.is_reloading(), "given back full it is full")
	_wm.give_back(rifle, true)
	_check(_wm.weapons.size() == 3, "twice is once")
	_wm.lend(_gun("shotgun"))
	_wm.lend(_gun("rifle"))
	_check(_wm.lend(_gun("pistol")) == -1 and _names(_wm.weapons) == "pistol" and _wm.current == _gun("pistol"), "the last one stays", _names(_wm.weapons))

# ---------- the rule ----------

func _call() -> void:
	await _someone(["pistol", "rifle", "shotgun"])
	await _boss()
	_check(is_equal_approx(_b.hp.max_health, 900.0 * _u.bulk) and _b.hp.current_health == _b.hp.max_health, "ENDOFRAME has more to lose", str(_b.hp.max_health))
	_check(await _until(func() -> bool: return _u.state == ToolUse.Is.CALLING, ToolUse.FIRST + 4.0), "its first call comes by itself")
	await _ticks(10)
	_check(_b.driver == _u and _b.velocity.length() < 0.1 and _u._cord.visible, "it stands and pulls")
	var t := _u._left
	_hand("pistol")
	_check(t > 1.0, "there is time to look at your hand", "%.2f s left" % t)
	await _ticks(20)
	_check(_wm.pull.z < -0.001, "you see the gun go", str(_wm.pull))
	_check(await _has_it() and _log.has("took pistol 14"), "it gets what you hold at the end, not at the start", str(_log))
	_check(_wm.pull == Vector3.ZERO and not _u._cord.visible, "and lets go of your hand")
	_check(_b.driver == null, "then it is on its feet again")
	var calls: Array[float] = []
	for d in 3:
		GameState.difficulty = d
		calls.append(ToolUse._tier(ToolUse.CALL))
	_check(calls[0] > calls[1] and calls[1] > calls[2] and calls[2] >= 1.2, "less time on HARD", str(calls))

func _cover() -> void:
	await _someone(["pistol", "shotgun"])
	await _boss()
	_check(await _calls(), "it calls")
	await _ticks(12)
	var wall := _block(Vector3(0, 2, -2), Vector3(12, 5, 0.5))
	await _ticks(12)
	_check(_u.state == ToolUse.Is.CALLING, "a moment behind a wall is not enough")
	await _ticks(20)
	_check(_u.state == ToolUse.Is.RESTING and _wm.weapons.size() == 2 and _b.driver == null and _b.hp.soak == 1.0, "out of its sight the call times out", str(_log))
	_check(_wm.pull == Vector3.ZERO, "your gun is still again")
	_u._next = 0.0
	await _ticks(60)
	_check(_u.state == ToolUse.Is.RESTING, "and through a wall it cannot call")
	wall.queue_free()

func _use() -> void:
	await _someone(["pistol", "shotgun"])
	_gun("pistol").mag = 9
	_hand("pistol")
	await _boss()
	_check(await _calls() and await _has_it() and _log.has("took pistol 9"), "it has a pistol with nine rounds", str(_log))
	var hurt := [0, 0.0]
	_hp.damaged.connect(func(a: float, by: Node) -> void:
		if by == _b and absf(a - _b.hitscan_damage) > 0.01: # not from its own cannons
			hurt[0] += 1
			hurt[1] += a)
	var own := [false, false]
	var rounds: Array[int] = []
	var t := 0.0
	while not _log.has("back pistol") and t < 10.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not _u.held.is_empty() and (rounds.is_empty() or rounds[-1] != _u.held[0].rounds):
			rounds.append(_u.held[0].rounds)
		own[0] = own[0] or _b._beaming()
		own[1] = own[1] or _b._burst_remaining > 0
	_check(rounds == (range(9, 0, -1) as Array) or str(rounds) == "[9, 8, 7, 6, 5, 4, 3, 2, 1]", "it fires them one by one", str(rounds))
	_check(hurt[0] >= 2 and hurt[0] <= 9, "at somebody who stands still some hit", "%d for %.0f" % [hurt[0], hurt[1]])
	_check(absf(hurt[1] / maxf(1.0, hurt[0]) - ToolUse.does(_gun("pistol"), 14.0).x) < 1.0, "each for what a pistol does", "%.1f" % (hurt[1] / maxf(1.0, hurt[0])))
	_check(not own[0] and own[1], "its lance is quiet meanwhile, its cannons are not", str(own))
	_check(t > 2.0 and t < 6.0, "no longer than the magazine lasts", "%.1f s" % t)
	_check(_wm.weapons.size() == 2 and _gun("pistol").is_reloading() and _gun("pistol").mag == 0 and _u.held.is_empty(), "then you have it back, shot empty, and it is loading", str(_gun("pistol").mag))
	_check(_u._next > ToolUse.REST - 1.0, "and there is a rest", "%.1f" % _u._next)
	# Somebody who runs: its aim is slower than they are.
	_hp.current_health = 100000.0
	hurt[0] = 0
	_gun("pistol").mag = 40 # its aim scatters: fourteen rounds are luck
	_gun("pistol")._reloading = false
	_hand("pistol")
	_check(await _calls() and await _has_it(), "again")
	t = 0.0
	var shot := 0
	while not _u.held.is_empty() and t < 13.0:
		t += 1.0 / 60.0
		shot = 40 - _u.held[0].rounds
		_p.global_position.x = 5.0 - absf(fposmod(t * 8.0, 20.0) - 10.0) # 8 m/s, there and back
		await get_tree().physics_frame
	_check(shot > 20 and hurt[0] < shot * 0.4, "at somebody who runs few do", "%d of %d" % [hurt[0], shot])
	# Hidden for good: it does not wait for ever.
	await _until(func() -> bool: return _wm.lent.is_empty(), 2.0)
	_p.global_position = Vector3(0, 0.1, 0)
	_hand("pistol")
	_gun("pistol").mag = 14
	_gun("pistol")._reloading = false
	_log.clear()
	_check(await _calls() and await _has_it(), "and again")
	var wall := _block(Vector3(0, 2, -2), Vector3(60, 9, 0.5))
	_b.driver = self # it stays where it is
	_check(await _until(func() -> bool: return _log.has("back pistol"), ToolUse.HOLD + 1.5), "it gives up on somebody it cannot see")
	_check(_gun("pistol").mag >= 5, "with the rounds that are left", str(_gun("pistol").mag))
	wall.queue_free()

## Its driver while a probe wants it to stand.
func drive(r: EnemyBase, _delta: float) -> void:
	r.velocity = Vector3.ZERO

func _empty() -> void:
	await _someone(["pistol", "rifle"])
	await _boss()
	var rifle := _gun("rifle")
	rifle.mag = 12
	_u._next = 0.0
	await _ticks(60)
	_check(_u.state == ToolUse.Is.RESTING, "a gun that is half empty it does not call")
	rifle.mag = 25
	var words: Array[String] = []
	var word := func(k: String, _at: Vector3) -> void: words.append(k)
	GameState.environmental_kill.connect(word)
	var score := GameState.score
	_check(await _calls(), "it calls the rifle")
	rifle.start_reload()
	await _until(func() -> bool: return _u._left < 0.3, 4.0)
	rifle.mag = 12
	rifle._reloading = false
	rifle.start_reload()
	await _has_it()
	_check(_log.has("took rifle 0") and _log.has("hung empty") and _u.state == ToolUse.Is.HUNG, "late it gets one without a magazine", str(_log))
	_check(is_equal_approx(_b.hp.soak, ToolUse.OPEN["empty"]) and _b.driver == _u, "and stands there open", str(_b.hp.soak))
	_check(words.has("bad_call") and GameState.score >= score + GameState.BAD_CALL_BONUS, "which is worth something", "%s, %d" % [words, GameState.score - score])
	GameState.environmental_kill.disconnect(word)
	var at := _b.global_position
	var before := _hp.current_health
	var t := 0.0
	while _u.state == ToolUse.Is.HUNG and t < 9.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
	_check(absf(t - float(ToolUse.HANGS["empty"])) < 0.3 and _b.global_position.distance_to(at) < 0.3, "for as long as it takes", "%.1f s" % t)
	_check(_hp.current_health == before, "without a shot", str(before - _hp.current_health))
	_check(is_equal_approx(_b.hp.soak, 1.0) and _b.driver == null, "then it is itself again")
	_check(await _until(func() -> bool: return _log.has("back rifle"), 2.0) and _wm.weapons.size() == 2, "and you have your rifle")
	_check(await _until(func() -> bool: return rifle.mag == rifle.eff_mag_size(), 4.0), "which loads by itself")
	# A salvage gun: nobody told it about those.
	_wm.take_salvage(load(GUN % "salvage_palm"))
	_log.clear()
	_check(await _calls() and await _has_it(), "it calls a robot's own gun")
	_check(_log.has("hung unknown") and _wm.current != null and _wm.current.salvage, "and does not know it", str(_log))

func _loose() -> void:
	await _someone(["pistol", "rifle"])
	await _boss()
	_check(await _calls() and await _has_it() and _u.held.size() == 1, "it has the rifle")
	await _ticks(100)
	var h: ToolUse.Held = _u.held[0]
	var left := h.rounds
	var near := h.body.global_position.distance_to(_b.global_position + Vector3.UP * 2.45)
	_check(near > 0.9 and near < 1.6 and left < 30, "beside its head", "%.1f m, %d rounds" % [near, left])
	# With a real shot from the player's camera.
	var cam: Camera3D = _p.get("camera")
	_p.look_at(Vector3(h.body.global_position.x, _p.global_position.y, h.body.global_position.z), Vector3.UP)
	var hits := [0]
	h.hp.damaged.connect(func(_a: float, _by: Node) -> void: hits[0] += 1)
	for i in 6:
		cam.look_at(h.body.global_position, Vector3.UP)
		await get_tree().process_frame
		_wm.current._do_hitscan(cam.global_position, (h.body.global_position - cam.global_position).normalized())
		if hits[0] > 0:
			break
	_check(hits[0] > 0 or not _u.held.has(h), "it can be shot", str(hits[0]))
	left = h.rounds
	h.hp.apply_damage(1000.0, _p)
	_check(_log.has("hung loose") and _u.held.is_empty() and is_equal_approx(_b.hp.soak, ToolUse.OPEN["loose"]), "shot loose it leaves it open", str(_log))
	_check(await _until(func() -> bool: return _log.has("back rifle"), 2.0) and _wm.weapons.size() == 2 and _gun("rifle").mag >= left, "and is yours with what is left in it", "%d of %d" % [_gun("rifle").mag, left])
	_check(await _until(func() -> bool: return _u.state == ToolUse.Is.RESTING, 4.0) and is_equal_approx(_b.hp.soak, 1.0), "for a while")

func _two() -> void:
	await _someone(["pistol", "rifle", "shotgun"])
	await _boss()
	_check(_u.limit() == 1, "one at a time")
	_b.hp.current_health = _b.hp.max_health * 0.45
	_b.hp.health_changed.emit(_b.hp.current_health, _b.hp.max_health)
	_check(_u.limit() == 2, "two past half its health")
	_check(await _calls(), "it calls")
	var most := 0
	var t := 0.0
	while t < 9.0 and most < 2:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		most = maxi(most, _u.held.size())
	_check(most == 2 and _wm.weapons.size() == 1, "and has two of three", str(_log))
	if most == 2:
		_check(_u.held[0].side != _u.held[1].side, "one on either side")
	var calls := _log.count("called")
	await _ticks(90)
	_check(_log.count("called") == calls, "the last is yours", str(_log))
	await _until(func() -> bool: return _wm.weapons.size() == 3, 20.0)
	_check(_wm.weapons.size() == 3, "both come home", str(_log))

func _gone() -> void:
	await _someone(["pistol", "rifle", "shotgun"])
	await _boss()
	_check(await _calls() and await _has_it() and _wm.weapons.size() == 2, "it has one")
	await _ticks(70)
	_b.hp.apply_damage(99999.0, _p, false, null, true)
	await _ticks(2)
	_check(_wm.weapons.size() == 3 and _wm.lent.is_empty() and _gun("shotgun").mag == _gun("shotgun").eff_mag_size(), "it falls: you have it back, full", _names(_wm.weapons))
	_b.queue_free()
	_u.queue_free()
	await _ticks(5)
	_hand("shotgun")
	await _boss()
	_check(await _calls() and await _has_it() and _wm.weapons.size() == 2, "another has one")
	_u.queue_free()
	await _ticks(3)
	_check(_wm.weapons.size() == 3 and _wm.lent.is_empty(), "the rule ends: you have it back", _names(_wm.weapons))
	_check(_wm.pull == Vector3.ZERO, "and nothing pulls")
	_b.queue_free()
	await _ticks(3)
	await _boss()
	_check(await _calls() and await _has_it(), "a third")
	_b.free()
	await _ticks(20)
	_check(_wm.weapons.size() == 3, "freed without falling: you have it back", _names(_wm.weapons))

## Every gun there is can be taken, seen and fired.
func _guns() -> void:
	var all: Array = []
	for path: String in GameState.ALL_WEAPONS + ["res://scenes/weapons/magnum.tscn", "res://scenes/weapons/sniper.tscn"]:
		all.append(path.get_file().get_basename())
	await _someone(all)
	await _boss()
	var worst := 0.0
	var bad: Array[String] = []
	for g: String in all:
		var w := _gun(g)
		for far: float in [2.0, 8.0, 20.0, 40.0]:
			var d := ToolUse.does(w, far)
			worst = maxf(worst, d.x / d.y)
		_b.global_position = Vector3(0, 0.05, -14)
		_hand(g)
		w.mag = w.eff_mag_size()
		w._reloading = false
		_log.clear()
		_b.set_state(EnemyBase.State.ATTACK)
		var there := await _calls()
		w.mag = 1
		if not there or not await _has_it() or not _log.has("took %s 1" % g):
			bad.append("%s not taken: %s" % [g, _log])
			continue
		var look := _u.held[0].body.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.is_visible_in_tree())
		if look.is_empty():
			bad.append(g + " cannot be seen")
		if look.any(func(m: MeshInstance3D) -> bool: return m.get_parent().name == "Hands" or m.find_parent("Hands") != null):
			bad.append(g + " with somebody's arms on it")
		if not await _until(func() -> bool: return _log.has("back " + g), 6.0):
			bad.append(g + " not fired")
	_check(bad.is_empty(), "all %d of them" % all.size(), str(bad))
	_check(worst <= ToolUse._tier(ToolUse.DPS) + 0.01 and worst > 20.0, "none does more than another could", "%.0f a second" % worst)
	var sg := _gun("shotgun")
	var sn := _gun("sniper")
	_check(ToolUse.does(sg, 30.0).x < ToolUse.does(sg, 5.0).x * 0.7, "a shotgun does less far away", "%.0f, %.0f" % [ToolUse.does(sg, 5.0).x, ToolUse.does(sg, 30.0).x])
	_check(ToolUse.does(sn, 3.0).x < ToolUse.does(sn, 30.0).x * 0.8, "nor a long gun close by", "%.0f, %.0f" % [ToolUse.does(sn, 3.0).x, ToolUse.does(sn, 30.0).x])

func _emp() -> void:
	await _someone(["pistol", "rifle"])
	await _boss()
	_check(await _calls(), "it calls")
	await _ticks(10)
	_b.emp_disable(2.0)
	await _ticks(3)
	_check(_u.state == ToolUse.Is.RESTING and _wm.weapons.size() == 2 and _wm.pull == Vector3.ZERO, "an EMP ends a call")
	await _clear_up() # one that was stunned a moment ago shrugs off the next (is_hardened)
	await _someone(["pistol", "rifle"])
	await _boss()
	_check(await _calls() and await _has_it(), "another has your rifle")
	await _ticks(70)
	var before: int = _u.held[0].rounds
	_b.emp_disable(1.5)
	await _ticks(60)
	_check(_u.held[0].rounds >= before - 1, "and stops its hand", "%d, %d" % [before, _u.held[0].rounds])

## The chat may vote it a blue check (CrowdVote) at any moment.
func _vote() -> void:
	await _someone(["pistol", "rifle"])
	await _boss()
	var v := CrowdVote.new()
	v.first = 9999.0
	add_child(v)
	await _ticks(2)
	v.rule = "verified"
	v._mark()
	_check(is_equal_approx(_b.hp.soak, CrowdVote.SOAK), "a blue check halves what is left", str(_b.hp.soak))
	_u._hang("loose")
	_check(is_equal_approx(_b.hp.soak, ToolUse.OPEN["loose"] * CrowdVote.SOAK), "open too", str(_b.hp.soak))
	v._lift()
	_check(is_equal_approx(_b.hp.soak, ToolUse.OPEN["loose"]), "the check goes and it is open", str(_b.hp.soak))
	_u._wake()
	_check(is_equal_approx(_b.hp.soak, 1.0), "and shuts to what it was", str(_b.hp.soak))
	v.rule = "slow"
	v._mark()
	v._lift()
	_check(is_equal_approx(_b.hp.soak, 1.0), "a rule about something else leaves it alone", str(_b.hp.soak))
	v.queue_free()

func _last() -> void:
	await _someone(["pistol"])
	await _boss()
	_u._next = 0.0
	await _ticks(180)
	_check(not _log.has("called") and _wm.weapons.size() == 1, "nobody is left without a gun", str(_log))

func _level() -> void:
	GameState.current_level_path = "res://scenes/levels/level_grok.tscn"
	var lvl: Node = (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _ticks(20)
	var found := lvl.find_children("*", "ToolUse", true, false)
	_check(found.size() == 1, "GROK's yard has it")
	var there: Array = LevelDefs.get_def("grok")["enemies"].filter(func(e: Dictionary) -> bool: return e["type"] == "terminator")
	_check(there.size() == 1, "and one ENDOFRAME")
	GameState.current_level_path = ""
	LevelIds.unload(lvl)
	await _ticks(5)
