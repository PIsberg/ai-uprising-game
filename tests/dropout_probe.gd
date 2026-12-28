extends Node3D
## Probe: DROPOUT (Dropout, GameState._event_dropout, Weapon.dropped/worth, EnemyBase.gain) with a
## real player, eight robots and a rack of guns on a bare floor.
##   robots  the next mask is known NOTICE s ahead; the share that is off is out of group "enemy",
##           out of the way of a shot, cannot be hurt and is still to be seen, and is itself again
##           when it is back; one that is on hurts a player HARM times as much
##   guns    neither trigger of a gun that is off does anything, one that is on does WORTH times the
##           damage; the gun in hand goes next if it is on; one with rounds is always on, whatever
##           the rack; the strip says so
##   lines   what a player does to one goes on to those it is joined to, once
##   ends    after MASKS everybody is back and counts once, every gun that destroyed something
##           pays, four of them are an achievement; and a level that is left puts it all back
##   godot --headless --path . --audio-driver Dummy res://tests/dropout_probe.tscn [-- only=robots,guns,lines,ends]

const PLAYER := preload("res://scenes/player/player.tscn")
const HUD := preload("res://scenes/ui/hud.tscn")
const GUNS := ["res://scenes/weapons/rifle.tscn", "res://scenes/weapons/shotgun.tscn", "res://scenes/weapons/tesla.tscn", "res://scenes/weapons/plasma.tscn"]
const KINDS := ["android", "drone", "gunner", "dog", "android", "android", "gunner", "android"]

var _ok := true
var _only: PackedStringArray = []
var _p: CharacterBody3D
var _wm: WeaponManager
var _hud: Control
var _d: Dropout
var _wide := 0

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

func _run() -> void:
	GameState.difficulty = 1
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	GameState.generalized.connect(func() -> void: _wide += 1)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(200, 1, 200)
	cs.shape = bs
	body.add_child(cs)
	body.position.y = -0.5
	add_child(body)
	_p = PLAYER.instantiate()
	add_child(_p)
	_wm = _p.get("weapon_holder")
	for g: String in GUNS:
		_wm.add_weapon(load(g), false)
	_hud = HUD.instantiate()
	add_child(_hud)
	await _frames(20)
	(_p.get("hp") as Damageable).max_health = 1.0e6
	(_p.get("hp") as Damageable).current_health = 1.0e6
	for part: String in ["robots", "guns", "lines", "ends"]:
		if _only.is_empty() or _only.has(part):
			print(part)
			await call("_" + part)
	print("RESULT ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)

## Eight robots that stand where they are put: their tick runs and moves nobody.
func _crowd() -> Array[EnemyBase]:
	var o: Array[EnemyBase] = []
	for i in KINDS.size():
		var e := LevelBuilder.enemy_scene(KINDS[i]).instantiate() as EnemyBase
		e.position = Vector3(-10.5 + 3.0 * i, 0.1, -16.0)
		add_child(e)
		o.append(e)
	await _frames(3)
	for e in o:
		e.move_speed = 0.0
		e._attack_timer = 1.0e6
		e.hp.max_health = 4000.0
		e.hp.current_health = 4000.0
	return o

func _clear() -> void:
	if is_instance_valid(_d):
		_d.queue_free()
	await _frames(2)
	for n in get_tree().get_nodes_in_group("enemy") + get_tree().get_nodes_in_group("enemy_phased"):
		n.queue_free()
	await _frames(3)

func _next_mask() -> void:
	var was := _d.mask
	_d._t = minf(_d._t, 0.05)
	await _until(func() -> bool: return _d.mask > was or _d.test_time, 1.0)

func _aim_ray(e: EnemyBase) -> Dictionary:
	var at := _d._heart(e)
	return HitShell.ray(get_world_3d().direct_space_state, PhysicsRayQueryParameters3D.create(at + Vector3(0, 0, 6), at - Vector3(0, 0, 3), 5))

func _robots() -> void:
	var all := await _crowd()
	_d = GameState._event_dropout()
	_check(_d != null and get_tree().get_nodes_in_group("enemy").size() == all.size(), "with eight robots about it brings none")
	GameState._event_dropout()
	await _frames(2)
	_check(get_tree().get_nodes_in_group("dropout").size() == 1, "one at a time")
	_check(_d.known and _d.mask == 0 and _d.out.is_empty(), "the first mask is known before it holds")
	_check(_d.next_out.size() == 4, "half of them are on it", str(_d.next_out.size()))
	var t0 := _d._t
	var going := _d.next_out.keys()
	await _until(func() -> bool: return _d.mask == 1, 3.0)
	_check(t0 > 1.5 and _d.mask == 1, "and holds %.1f s later" % Dropout.NOTICE)
	var off: Array[EnemyBase] = []
	var on: Array[EnemyBase] = []
	for e in all:
		if _d.out.has(e.get_instance_id()):
			off.append(e)
		else:
			on.append(e)
	going.sort()
	var gone := _d.out.keys()
	gone.sort()
	_check(going == gone, "for the ones it said")
	await _frames(2)
	_check(off.all(func(e: EnemyBase) -> bool: return not e.is_in_group("enemy") and e.is_in_group("enemy_phased")), "one that is off is nobody's target")
	_check(off.all(func(e: EnemyBase) -> bool: return e.visible and e._mesh_instances.any(func(m: MeshInstance3D) -> bool: return m.material_override == _d._ghost)), "and stands there as an outline")
	_check(off.all(func(e: EnemyBase) -> bool: return _aim_ray(e).get("collider") != e), "a shot goes through it")
	_check(on.all(func(e: EnemyBase) -> bool: return _aim_ray(e).get("collider") == e), "and meets one that is on")
	off[0].hp.apply_damage(500.0, _p)
	_check(off[0].hp.current_health == 4000.0, "nothing hurts it")
	var hp := _p.get("hp") as Damageable
	hp.invulnerable = false
	var took: Array[float] = []
	for worth in [1.0, on[0].gain]:
		on[0].gain = worth
		var was := hp.current_health
		hp.apply_damage(10.0, on[0])
		took.append(was - hp.current_health)
	_check(took[0] > 0.0 and is_equal_approx(took[1], took[0] * Dropout.HARM[1]), "one that is on hurts twice as much", str(took))
	_check(is_equal_approx(off[0].gain, 1.0), "and one that is off no more than ever")
	await _until(func() -> bool: return _d.known, 8.0)
	_check(_d.mask == 1 and _d._t > Dropout.NOTICE - 0.1 and _d._t <= Dropout.NOTICE, "the next is known as long before", "%.2f" % _d._t)
	_d.next_out.clear()
	await _until(func() -> bool: return _d.mask == 2, 3.0)
	await _frames(2)
	_check(off.all(func(e: EnemyBase) -> bool: return e.is_in_group("enemy") and not e.phased and not e.hp.invulnerable and e._mesh_instances.all(func(m: MeshInstance3D) -> bool: return m.material_override != _d._ghost)), "one that is back is itself again")
	_check(off.all(func(e: EnemyBase) -> bool: return _aim_ray(e).get("collider") == e), "and can be shot")
	_check(all.all(func(e: EnemyBase) -> bool: return is_equal_approx(e.gain, Dropout.HARM[1])), "and hurts as the others do")
	all[0].hijack(9.0)
	all[1].emp(4.0) if all[1].has_method("emp") else null
	all[2].remove_from_group("enemy")
	all[2].add_to_group("enemy")
	all[2].add_to_group("hvt")
	_check(not _d.fits(all[0]) and not _d.fits(all[2]), "one that is hijacked or marked is left alone")
	await _clear()
	_d = GameState._event_dropout()
	await _frames(3)
	_check(get_tree().get_nodes_in_group("enemy").size() == Dropout.FEW, "with nobody about it brings %d" % Dropout.FEW, str(get_tree().get_nodes_in_group("enemy").size()))
	await _clear()

func _cell(i: int) -> String:
	return (_hud._carousel_cells[i]["num"] as Label).text

func _guns() -> void:
	await _crowd()
	_wm._equip(0)
	await _frames(40)
	_d = GameState._event_dropout()
	var hand := _wm.current
	_check(hand.goes_next and not hand.is_off(), "the gun in hand is on the mask, and still shoots")
	var plain := hand.eff_damage()
	await _until(func() -> bool: return _d.mask == 1, 3.0)
	var n_off := _wm.weapons.filter(func(w: Weapon) -> bool: return w.dropped).size()
	_check(n_off == roundi(_wm.weapons.size() * Dropout.GUNS_OFF[1]), "half the rack is off", "%d of %d" % [n_off, _wm.weapons.size()])
	_check(hand.dropped and hand.is_off(), "the gun in hand with it")
	var cam := _p.get("camera") as Camera3D
	var shots := [0]
	hand.fired.connect(func(_w: Weapon) -> void: shots[0] += 1)
	var had := hand.mag
	hand._cooldown = 0.0
	for i in 20:
		hand.try_fire(i % 4 == 0, false, cam, _p)
		hand.try_alt_fire(i % 4 == 2, 0.1, cam, _p)
	_check(shots[0] == 0 and hand.mag == had, "neither of its triggers does anything")
	hand.dropped = false
	_check(is_equal_approx(hand.eff_damage(), plain), "and its damage is what it was")
	hand.dropped = true
	var ons := _wm.weapons.filter(func(w: Weapon) -> bool: return not w.dropped)
	_check(ons.all(func(w: Weapon) -> bool: return w.worth == Dropout.WORTH), "the others count double")
	var w0 := ons[0] as Weapon
	var twice := w0.eff_damage()
	w0.worth = 1.0
	_check(is_equal_approx(twice, w0.eff_damage() * 2.0), "in what they do", "%.1f and %.1f" % [w0.eff_damage(), twice])
	w0.worth = Dropout.WORTH
	_wm.masked.emit()
	var i_off := _wm.weapons.find(hand)
	var i_on := _wm.weapons.find(w0)
	_check(_cell(i_off).ends_with("×0") and _cell(i_on).ends_with("×2"), "the strip says which", "%s, %s" % [_cell(i_off), _cell(i_on)])
	_check(_d.slots_on(_wm).split(", ").has(str(i_on + 1)) and not _d.slots_on(_wm).split(", ").has(str(i_off + 1)), "and so does the word under the crosshair", _d.slots_on(_wm))
	# Forty masks: some gun with rounds is always on, and the one in hand never stays.
	var bad := 0
	var stayed := 0
	var short := 0
	for i in 40:
		_wm.current_index = i % _wm.weapons.size()
		var was_on := not _wm.current.dropped
		_d.mask = 1
		_d._draw_mask()
		if was_on and not _d.next_guns.has(_wm.current.get_instance_id()):
			stayed += 1
		_d._apply()
		if _wm.weapons.all(func(w: Weapon) -> bool: return w.dropped or w.is_fully_dry()):
			bad += 1
		if _wm.weapons.filter(func(w: Weapon) -> bool: return w.dropped).size() != n_off:
			short += 1
	_check(bad == 0, "one gun is always on")
	_check(short == 0, "and as many are off every time", "%d of 40 were not" % short)
	_check(stayed == 0, "a gun that is on and in hand always goes next")
	var small: Array[String] = []
	var whole := _wm.weapons.duplicate()
	for n in [1, 2]:
		_wm.weapons = whole.slice(0, n)
		_wm.current_index = 0
		for i in 12:
			_d.mask = 1
			_d._draw_mask()
			_d._apply()
			if _wm.weapons.all(func(w: Weapon) -> bool: return w.dropped):
				small.append("%d guns" % n)
	_check(small.is_empty(), "with one gun or two as well", str(small))
	var rounds: Array = []
	_wm.weapons = whole
	_wm.current_index = 0
	for w: Weapon in whole: # one gun is not empty
		rounds.append([w.mag, w.reserve])
		if w != whole[2]:
			w.mag = 0
			w.reserve = 0
	var lost := 0
	for i in 12:
		_d.mask = 1
		_d._draw_mask()
		_d._apply()
		if (whole[2] as Weapon).dropped:
			lost += 1
	_check(lost == 0, "and the only one with rounds in it stays on", "%d of 12 times it did not" % lost)
	for i in whole.size():
		whole[i].mag = rounds[i][0]
		whole[i].reserve = rounds[i][1]
	for w: Weapon in whole:
		w.dropped = w != whole[1]
	_wm._auto_switch_dry()
	_check(_wm.current == whole[1], "a gun that runs dry is not changed for one that is off")
	await _clear()

func _lines() -> void:
	var all := await _crowd()
	_d = GameState._event_dropout()
	await _until(func() -> bool: return _d.mask == 1, 3.0)
	await _frames(20)
	var a: EnemyBase = null
	for e in all:
		if not e.phased and not _d.joined(e).is_empty():
			a = e
			break
	_check(a != null and _d.links.all(func(l: Array) -> bool: return not l[0].phased and not l[1].phased), "lines join robots that are on, and no others", "%d lines" % _d.links.size())
	if a == null:
		await _clear()
		return
	var to := _d.joined(a)
	var before := {}
	for e in all:
		before[e.get_instance_id()] = e.hp.current_health
	a.hp.apply_damage(100.0, _p)
	var lost := func(e: EnemyBase) -> float: return before[e.get_instance_id()] - e.hp.current_health
	var got: float = lost.call(a)
	_check(got > 0.0 and to.all(func(e: EnemyBase) -> bool: return lost.call(e) > 0.0), "what is done to one goes on along its lines", "%.0f, and %s" % [got, to.map(func(e: EnemyBase) -> float: return lost.call(e))])
	_check(all.all(func(e: EnemyBase) -> bool: return e == a or to.has(e) or lost.call(e) == 0.0), "and no further")
	_check(to.all(func(e: EnemyBase) -> bool: return lost.call(e) <= got * Dropout.PASS * 1.5 + 0.1), "a share of it")
	for e in all:
		before[e.get_instance_id()] = e.hp.current_health
	a.hp.apply_damage(100.0, null)
	_check(to.all(func(e: EnemyBase) -> bool: return lost.call(e) == 0.0), "what no player did stays where it is")
	await _clear()

func _ends() -> void:
	var all := await _crowd()
	_wide = 0
	_d = GameState._event_dropout()
	var how := [0]
	_d.ended.connect(func() -> void: how[0] += 1)
	await _next_mask()
	_d.next_out.clear()
	for k in 4: # four robots, each by another gun
		var e := all[k]
		await _until(func() -> bool: return not e.phased or not is_instance_valid(_d), 0.1)
		if e.phased:
			_d._back(e.get_instance_id())
		e.hp.hit_weapon = _wm.weapons[k].data
		e.hp.current_health = 1.0
		e.hp.apply_damage(50.0, _p)
		if is_instance_valid(e) and e.hp:
			e.hp.hit_weapon = null
	_check(_d.guns_used.size() == 4 and _wide == 1, "four guns that destroyed something are an achievement", "%s, %d times" % [_d.guns_used, _wide])
	for i in Dropout.MASKS + 2:
		if _d.test_time:
			break
		await _next_mask()
	_check(_d.test_time and _d.mask == Dropout.MASKS and how[0] == 1, "after %d masks it is over" % Dropout.MASKS, str(_d.mask))
	await _frames(2)
	_check(get_tree().get_nodes_in_group("enemy_phased").is_empty(), "everybody is back")
	_check(all.all(func(e: Variant) -> bool: return not is_instance_valid(e) or is_equal_approx(e.gain, 1.0)), "and counts once")
	_check(_wm.weapons.all(func(w: Weapon) -> bool: return not w.dropped and not w.goes_next and w.worth == 1.0), "so do the guns")
	_check(_cell(0) == "1", "the strip is as it was", _cell(0))
	var id := _d.get_instance_id()
	await _until(func() -> bool: return not is_instance_id_valid(id), 4.0)
	_check(not is_instance_id_valid(id), "and nothing of it is left")
	await _clear()
	all = await _crowd()
	_d = GameState._event_dropout()
	var had := GameState.score
	_d.guns_used = {"a": 1, "b": 3}
	_d.mask = Dropout.MASKS
	_d._finish()
	_check(GameState.score - had == Dropout.PAY * 2, "each gun that did some work pays", "+%d" % (GameState.score - had))
	await _clear()
	all = await _crowd()
	_d = GameState._event_dropout()
	await _until(func() -> bool: return _d.mask == 1, 3.0)
	var off := _d.out.size()
	_d.queue_free()
	await _frames(3)
	_check(off > 0 and get_tree().get_nodes_in_group("enemy").size() == all.size() and all.all(func(e: EnemyBase) -> bool: return e.gain == 1.0 and not e.hp.invulnerable),
			"taken away in the middle, it leaves the robots as they were")
	_check(_wm.weapons.all(func(w: Weapon) -> bool: return not w.dropped and w.worth == 1.0), "and the guns")
	await _clear()
