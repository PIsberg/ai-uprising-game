extends Node3D
## DROPOUT measured. On a bare floor with eight robots that are replaced as they fall, a bot with
## five guns shoots at the nearest one for as long as the event lasts, and
##   no event   shoots with its rifle, and there is no event
##   best gun   the same with the gun that does most at that distance
##   sticks     does the same through the event
##   changes    takes a gun that is on, `r` s after the one in its hand is marked or goes off, and
##              shoots at robots that are on
##   leans      the same, at the robot with the most lines
## Damage done (in guns' worth), robots destroyed and damage taken, a minute of it, by difficulty.
## Then real levels: how many robots are in it, what it costs, and that everything is put back.
## Fails on NORMAL if changing is not worth it, if sticking leaves one with next to nothing, or if
## the event hurts far more than the same fight without it.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/dropout_playtest.tscn -- [runs=3] [tier=1] [bots] [levels=gpt,desert]   (3 runs of every tier take 6 minutes)

const LevelIds := preload("res://tests/level_ids.gd")
const PLAYER := preload("res://scenes/player/player.tscn")
const TIERS := ["EASY", "NORMAL", "HARD"]
const GUNS := ["res://scenes/weapons/rifle.tscn", "res://scenes/weapons/shotgun.tscn", "res://scenes/weapons/tesla.tscn", "res://scenes/weapons/magnum.tscn"]
const KINDS := ["android", "drone", "gunner", "dog", "android", "android", "gunner", "drone"]
const TURN := 260.0            ## degrees/s

var runs := 3
var tiers: Array[int] = [0, 1, 2]
var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "neon", "assembly", "titan", "sublevel", "hivemind"]
var _fails: Array[String] = []
var _p: CharacterBody3D
var _wm: WeaponManager
var _hp: Damageable
var _rng := RandomNumberGenerator.new()
var _done := 0.0
var _kills := 0
var _took := 0.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("runs="):
			runs = int(a.substr(5))
		elif a.begins_with("tier="):
			tiers = [int(a.substr(5))]
		elif a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a == "bots":
			_levels = []
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	var rig := Node3D.new()
	add_child(rig)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(300, 1, 300)
	cs.shape = bs
	body.add_child(cs)
	body.position.y = -0.5
	rig.add_child(body)
	_p = PLAYER.instantiate()
	rig.add_child(_p)
	_wm = _p.get("weapon_holder")
	_hp = _p.get("hp")
	for g: String in GUNS:
		_wm.add_weapon(load(g), false)
	await _frames(30)
	_hp.max_health = 1.0e7
	_hp.damaged.connect(func(n: float, _s: Node) -> void: _took += n)
	for t in tiers:
		var by := {}
		for how: Array in [["no event", 0.0], ["best gun", 0.0], ["sticks", 0.0], ["changes", 0.4], ["changes", 0.9], ["leans", 0.4]]:
			by["%s %.1f" % how] = await _kind(t, how[0], how[1])
		if t == 1:
			_judge(by)
	rig.queue_free()
	await _frames(3)
	if not _levels.is_empty():
		await _tour()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _judge(by: Dictionary) -> void:
	var none: Array = by["best gun 0.0"]
	var sticks: Array = by["sticks 0.0"]
	var changes: Array = by["changes 0.4"]
	if changes[0] < sticks[0] * 1.35:
		_fails.append("changing guns is not worth it: %.0f against %.0f" % [changes[0], sticks[0]])
	if sticks[0] < by["no event 0.0"][0] * 0.3:
		_fails.append("one gun gets one nowhere: %.0f against %.0f" % [sticks[0], by["no event 0.0"][0]])
	if changes[2] > none[2] * 1.7:
		_fails.append("it hurts too much: %.0f against %.0f" % [changes[2], none[2]])

func _put(i: int) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(KINDS[i]).instantiate() as EnemyBase
	var a := TAU * i / KINDS.size() + _rng.randf_range(-0.2, 0.2)
	e.position = _p.global_position + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(11.0, 18.0) + Vector3.UP * 0.1
	add_child(e)
	e.hp.damaged.connect(func(n: float, s: Node) -> void:
		if s == _p:
			_done += n)
	e.hp.died.connect(func(_s: Node) -> void: _kills += 1)
	return e

## The gun that does most at 11 m, of those `may` lets through; -1 if there is none.
func _best(may: Callable) -> int:
	var best := -1
	var most := 0.0
	for i in _wm.weapons.size():
		var w := _wm.weapons[i]
		var dps := w.data.damage * maxi(1, w.data.pellets) * w.data.fire_rate * w._range_mult(11.0)
		if may.call(w) and dps > most:
			most = dps
			best = i
	return best

func _kind(tier: int, how: String, r: float) -> Array:
	GameState.difficulty = tier
	_done = 0.0
	_kills = 0
	_took = 0.0
	var secs := 0.0
	var dead_hand := 0.0
	for run in runs:
		_rng.seed = 40 * tier + run
		seed(40 * tier + run)
		_p.global_position = Vector3(0, 0.1, 0)
		_hp.current_health = _hp.max_health
		for w in _wm.weapons:
			w.mag = w.eff_mag_size()
			w.reserve = 100000
			w._reloading = false
		_wm._equip(_best(func(_w: Weapon) -> bool: return true) if how == "best gun" else 1)
		var all: Array = []
		for i in KINDS.size():
			all.append(_put(i))
		await _frames(20)
		var d: Dropout = null
		if how not in ["no event", "best gun"]:
			d = GameState._event_dropout()
			d.rng.seed = 7 * run + tier
		var wait := 0.0
		var t := 0.0
		while t < 42.0 and not (d != null and d.test_time):
			await get_tree().physics_frame
			t += 1.0 / 60.0
			for i in all.size():
				if not is_instance_valid(all[i]) or not (all[i] as EnemyBase).hp.is_alive():
					all[i] = _put(i)
			_hp.current_health = _hp.max_health
			var cur := _wm.current
			if cur.is_off():
				dead_hand += 1.0 / 60.0
			# another gun
			if how in ["changes", "leans"] and _wm._equip_timer <= 0.0 and (cur.dropped or cur.goes_next):
				wait += 1.0 / 60.0
				if wait >= r:
					var best := _best(func(w: Weapon) -> bool:
						var stays: bool = not d.next_guns.has(w.get_instance_id()) if d.known else not w.dropped
						return w != cur and stays and not (w.dropped and d._t > 0.5))
					if best >= 0:
						_wm._equip(best)
						wait = 0.0
			else:
				wait = 0.0
			# whom
			var target: EnemyBase = null
			var near := 1.0e9
			for e: EnemyBase in all:
				if e.phased or not e.hp.is_alive():
					continue
				var worth := e.global_position.distance_to(_p.global_position)
				if how == "leans":
					worth -= 9.0 * d.joined(e).size()
				if worth < near:
					near = worth
					target = e
			if target == null:
				continue
			var cam := _p.get("camera") as Camera3D
			var to := target.global_position + Vector3.UP * 0.8 - cam.global_position
			var by := deg_to_rad(TURN) / 60.0
			_p.rotation.y = rotate_toward(_p.rotation.y, atan2(-to.x, -to.z), by)
			var head := _p.get("head") as Node3D
			head.rotation.x = move_toward(head.rotation.x, atan2(to.y, Vector2(to.x, to.z).length()), by)
			if _wm._equip_timer <= 0.0 and (-cam.global_basis.z).angle_to(to) < 0.07:
				_wm.current.try_fire(true, false, cam, _p)
		secs += t
		if d != null:
			d.queue_free()
		for e in get_tree().get_nodes_in_group("enemy") + get_tree().get_nodes_in_group("enemy_phased"):
			e.queue_free()
		await _frames(4)
	var m := 60.0 / maxf(secs, 1.0)
	print("%-6s %-12s %5.0f damage, %4.1f robots, %4.0f taken a minute, %2.0f %% of it with a dead gun in hand" % [
			TIERS[tier], "%s %s" % [how, ("%.1f" % r) if r > 0.0 else ""], _done * m, _kills * m, _took * m, 100.0 * dead_hand / maxf(secs, 1.0)])
	return [_done * m, _kills * m, _took * m]

# ---------- real levels ----------

func _tour() -> void:
	GameState.difficulty = 1
	for id in _levels:
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		await _frames(40)
		_p = GameState.primary_player() as CharacterBody3D
		_hp = _p.get("hp")
		_hp.max_health = 1.0e7
		_hp.current_health = 1.0e7
		var had := get_tree().get_nodes_in_group("enemy").size()
		var phased := get_tree().get_nodes_in_group("enemy_phased").size()
		var d := GameState._event_dropout()
		if d == null:
			print("%-11s none here" % id)
			LevelIds.unload(lvl)
			await _frames(5)
			continue
		await _frames(3)
		var brought := get_tree().get_nodes_in_group("enemy").size() - had
		var most := 0
		var sum := 0
		var n := 0
		var units := 0
		for k in 60 * 14:
			var t0 := Time.get_ticks_usec()
			d._physics_process(0.0)
			d._process(0.0)
			var us := Time.get_ticks_usec() - t0
			most = maxi(most, us)
			sum += us
			n += 1
			await get_tree().physics_frame
			units = maxi(units, d._units.size() + d.out.size())
			_hp.current_health = _hp.max_health
		d._finish()
		await _frames(2)
		var left := get_tree().get_nodes_in_group("enemy_phased").size()
		var painted := 0
		for e in get_tree().get_nodes_in_group("enemy"):
			for m: MeshInstance3D in e.find_children("*", "MeshInstance3D", true, false):
				if m.material_override == d._ghost:
					painted += 1
		print("%-11s %2d robots in it (%d brought), %.2f ms at most, %.3f on average" % [id, units, brought, most / 1000.0, sum / 1000.0 / n])
		if units < Dropout.FEW - 1:
			_fails.append("%s: %d robots in it" % [id, units])
		if left > phased or painted > 0:
			_fails.append("%s: %d robots left off, %d meshes left painted" % [id, left - phased, painted])
		LevelIds.unload(lvl)
		await _frames(5)
