extends Node
## A bot fights a SHOGGOTH in one of its levels with the real keys and the guns the campaign has
## handed out by then, a few times over, and says how long it took and what it cost. A report, not a
## gate; "careful" ought to pay less than "plain".
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/shoggoth_playtest.tscn --
##     level=grok tier=1 n=4 seed=1 gun=AR-7   (the first gun with that in its name; without it the
##                         best one for the distance)
##     drill               60 s against a bare one that cannot be hurt, from 6 to 9 m and from 3 to 4.5:
##                         what its moves cost each way
##     how=plain,careful   plain walks round it and shoots; careful steps out of the lanes, jumps the
##                         cable, and shoots at a training run until it stops

const POOL := 100000.0
const LIMIT := 150.0
const REACT := 0.28      ## s from a sign to the first key
const KEYS := ["fire", "jump", "sprint", "move_left", "move_right", "move_forward", "move_back"]

var _p: CharacterBody3D
var _cam: Camera3D
var _head: Node3D
var _hp: Damageable
var _wm: Node
var _s: EnemyShoggoth
var _lvl: Node
var _careful := false
var _t := 0.0
var _saw := EnemyShoggoth.Move.NONE
var _react := 0.0
var _side := 1.0
var _side_t := 0.0
var _switch_t := 0.0
var _moves := {}
var _hits := {}
var _masks := 1
var _stops := 0
var _was := EnemyShoggoth.Phase.MASKED
var _on := false
var _drill := false
var _close := false
var _gun := ""
var _woke := -1.0        ## when the two met
var _verbose := false    ## "-- verbose": where both are, every 5 s
var _stuck_t := 0.0
var _stuck_at := Vector3.ZERO

func _ready() -> void:
	var level := "grok"
	var n := 4
	var hows: PackedStringArray = ["plain", "careful"]
	seed(1)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("level="):
			level = a.substr(6)
		elif a.begins_with("tier="):
			GameState.difficulty = int(a.substr(5))
		elif a.begins_with("n="):
			n = int(a.substr(2))
		elif a.begins_with("seed="):
			seed(int(a.substr(5)))
		elif a.begins_with("gun="):
			_gun = a.substr(4)
		elif a == "drill":
			_drill = true
		elif a == "verbose":
			_verbose = true
		elif a.begins_with("how="):
			hows = a.substr(4).split(",")
	_play.call_deferred(level, n, hows)

func _play(level: String, n: int, hows: PackedStringArray) -> void:
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_%s.tscn" % level
	_lvl = (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(_lvl)
	for i in 60:
		await get_tree().physics_frame
	_p = GameState.primary_player()
	_cam = _p.get("camera")
	_head = _p.get("head")
	_hp = _p.get_node("Damageable")
	_wm = _p.find_child("WeaponHolder", true, false)
	_hp.max_health = POOL
	_hp.damaged.connect(func(amount: float, by: Node) -> void:
		if _verbose and by == _s:
			var o := (_p.global_position - _s.global_position) * Vector3(1, 0, 1)
			print("      hit %s again %s at %.1f m, %.1f degrees, speed %.1f, lanes %s" % [EnemyShoggoth.Move.find_key(_s.move), _s._again, o.length(), rad_to_deg((-_s.global_basis.z).signed_angle_to(o, Vector3.UP)), _p.velocity.length(), _s._lanes])
		var k: String = EnemyShoggoth.Move.find_key(_s.move) if by == _s and by != null else "other"
		_hits[k] = float(_hits.get(k, 0.0)) + amount)
	for path: String in GameState.CAMPAIGN: # what the levels up to here put into your hands
		var id := path.get_file().get_basename().trim_prefix("level_")
		if id == level:
			break
		var w: Dictionary = LevelDefs.get_def(id).get("weapon", {})
		if w.has("scene"):
			_wm.add_weapon(load(w["scene"]))
	var home := Vector3.INF
	for e: Dictionary in LevelDefs.get_def(level)["enemies"]:
		if e["type"] == "shoggoth":
			home = e["pos"]
	home = NavigationServer3D.map_get_closest_point(_p.get_world_3d().navigation_map, home) + Vector3.UP * 0.1
	add_to_group("holds_events") # a duel
	print("PLAYTEST SHOGGOTH in %s, tier %d, guns %s" % [level, GameState.difficulty, ", ".join(_wm.weapons.map(func(w: Weapon) -> String: return w.data.display_name))])
	for how in hows:
		_careful = how == "careful"
		if _drill:
			for near: bool in [false, true]:
				_close = near
				await _fight(home)
				var made := 0
				for k: String in _moves:
					made += _moves[k]
				var cost := float(_hits.get("LASH", 0.0)) + float(_hits.get("SWEEP", 0.0))
				print("  DRILL %s, %s: %d moves in %.0f s cost %.0f, %.1f each  %s %s" % [how, "close" if near else "far", made, _t, cost, cost / maxi(1, made), _moves, _hits])
			continue
		var secs := 0.0
		var lost := 0.0
		for i in n:
			var r: Dictionary = await _fight(home)
			print("  %s %d: %s after %.1f s, you lost %.0f %s, masks %d, runs stopped %d, moves %s" % [how, i + 1, r["end"], r["s"], r["lost"], _hits, _masks, _stops, _moves])
			secs += r["s"]
			lost += r["lost"]
		print("  %s: %.1f s and %.0f health a fight" % [how.to_upper(), secs / n, lost / n])
	print("RESULT PASS")
	get_tree().quit()

func _fight(home: Vector3) -> Dictionary:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.free()
	_s = null
	var map := _p.get_world_3d().navigation_map
	_p.global_position = NavigationServer3D.map_get_closest_point(map, home + (Vector3.ZERO - home).normalized() * 12.0) + Vector3.UP * 0.2
	_p.velocity = Vector3.ZERO
	_hp.current_health = POOL
	for w: Weapon in _wm.weapons:
		w.reserve = 400
	_s = (load("res://scenes/enemies/shoggoth.tscn") as PackedScene).instantiate()
	_s.position = home
	_lvl.add_child(_s)
	_moves = {}
	_hits = {}
	_masks = 1
	_stops = 0
	_was = EnemyShoggoth.Phase.MASKED
	_t = 0.0
	_woke = -1.0
	for i in _wm.weapons.size():
		if _gun != "" and (_wm.weapons[i] as Weapon).data.display_name.contains(_gun):
			_wm._equip(i)
			break
	_on = true
	if _drill:
		await get_tree().physics_frame
		_s.hp.invulnerable = true
		_s._unmask(_p)
		_s.stage = 2
		_s._phase_t = INF
	while _t < (60.0 if _drill else LIMIT) and is_instance_valid(_s) and _s.hp.is_alive():
		await get_tree().physics_frame
	_on = false
	for a: String in KEYS:
		Input.action_release(a)
	return {"end": "DOWN" if not is_instance_valid(_s) or not _s.hp.is_alive() else "STILL UP (%d %%)" % roundi(100.0 * _s.hp.current_health / _s.hp.max_health), "s": _t - maxf(0.0, _woke), "lost": POOL - _hp.current_health}

func _physics_process(delta: float) -> void:
	if not _on or not is_instance_valid(_s) or not _s.hp.is_alive():
		return
	_t += delta
	for e in get_tree().get_nodes_in_group("enemy"):
		if e != _s:
			e.free()
	if _woke < 0.0 and (_s.hp.current_health < _s.hp.max_health or _s._mask_hp.current_health < _s._mask_hp.max_health or _s.state == EnemyBase.State.ATTACK):
		_woke = _t
	_masks = maxi(_masks, _s.masks)
	if _was == EnemyShoggoth.Phase.TRAINING and _s.phase == EnemyShoggoth.Phase.BARE:
		_stops += 1
	_was = _s.phase
	if _s.move != _saw:
		_saw = _s.move
		_react = REACT
		if _saw != EnemyShoggoth.Move.NONE:
			var k: String = EnemyShoggoth.Move.find_key(_saw)
			_moves[k] = int(_moves.get(k, 0)) + 1
	_react -= delta
	if _verbose and fposmod(_t, 5.0) < delta:
		print("    t=%.1f %s off %.1f you %v it %v %s %s hp %.0f mask %.0f lost %.0f with %s" % [_t, EnemyShoggoth.Move.find_key(_s.move), rad_to_deg((-_s.global_basis.z).signed_angle_to((_p.global_position - _s.global_position) * Vector3(1, 0, 1), Vector3.UP)), _p.global_position.snappedf(0.1), _s.global_position.snappedf(0.1), EnemyBase.State.find_key(_s.state),
				EnemyShoggoth.Phase.find_key(_s.phase), _s.hp.current_health, _s._mask_hp.current_health, POOL - _hp.current_health, _wm.current.data.display_name])
	_shoot(delta)
	_walk(delta)

func _shoot(delta: float) -> void:
	var to := _s._mask.global_position if _s.smiles() else _s.global_position + Vector3.UP * 1.2
	var clear := _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(_cam.global_position, to, 1)).is_empty()
	var off := to + Vector3(sin(_t * 3.1), cos(_t * 2.3), sin(_t * 1.7)) * 0.22 - _cam.global_position
	var yaw := atan2(-off.x, -off.z)
	_p.rotation.y = rotate_toward(_p.rotation.y, yaw, delta * 7.0)
	_head.rotation.x = clampf(rotate_toward(_head.rotation.x, atan2(off.y, Vector2(off.x, off.z).length()), delta * 6.0), -1.4, 1.4)
	if _drill:
		return
	_switch_t -= delta
	if _switch_t <= 0.0 and _gun == "":
		_switch_t = 2.0
		for i in range(_wm.weapons.size() - 1, -1, -1):
			var w: Weapon = _wm.weapons[i]
			if w.mag + w.reserve > 0 and w.data.range_m > off.length() and not (w.data.range_falloff and w.data.opt_max < off.length() * 0.8):
				if _wm.current != w:
					_wm._equip(i)
				break
	if clear and absf(angle_difference(_p.rotation.y, yaw)) < 0.05 and fposmod(_t, 0.25) > 0.05:
		Input.action_press("fire")
	else:
		Input.action_release("fire")

func _walk(delta: float) -> void:
	Input.action_release("jump")
	var out := (_p.global_position - _s.global_position) * Vector3(1, 0, 1)
	var far := out.length()
	var data: WeaponData = _wm.current.data
	var close := _close if _drill else data.range_falloff and data.opt_max < 9.0
	_side_t -= delta
	if _side_t <= 0.0:
		_side_t = randf_range(1.5, 3.5)
		_side = -_side
	_stuck_t += delta
	if _stuck_t > 0.8:
		if _p.global_position.distance_to(_stuck_at) < 0.6:
			_side = -_side
			_side_t = 2.0
		_stuck_t = 0.0
		_stuck_at = _p.global_position
	if _careful and _s.move != EnemyShoggoth.Move.NONE and _react <= 0.0:
		match _s.move:
			EnemyShoggoth.Move.HUG:
				_steer(out, true)
				return
			EnemyShoggoth.Move.LASH:
				if far < EnemyShoggoth.LASH_LEN + 0.5 and _s._move_t < (_s._tell - REACT if _s._again else _s._tell * EnemyShoggoth.LOCK - 0.1):
					# To the middle between two lanes, the nearer one.
					var off := rad_to_deg((-_s.global_basis.z).signed_angle_to(out, Vector3.UP))
					var goal := (roundf(off / EnemyShoggoth.LASH_FAN) if _s._again else floorf(off / EnemyShoggoth.LASH_FAN) + 0.5) * EnemyShoggoth.LASH_FAN
					var left := out.normalized().cross(Vector3.UP) * -1.0
					var need := deg_to_rad(goal - off) * far - _p.velocity.dot(left) * 0.15 # it brakes in time
					_steer(left * signf(need) if absf(need) > 0.2 else Vector3.ZERO, true)
					return
			EnemyShoggoth.Move.SWEEP:
				if far < EnemyShoggoth.SWEEP_R:
					if _s._swept >= 0.0:
						var d := _s.to_local(_p.global_position)
						var ahead := fposmod(atan2(d.x, d.z), TAU) - _s._swept * TAU
						if ahead > 0.0 and ahead < 1.7:
							Input.action_press("jump")
					_steer(out, true)
					return
	var want := out.cross(Vector3.UP) * _side
	want += out * ((0.7 if far < 3.0 else -0.7 if far > 4.5 else 0.0) if close else (0.7 if far < 6.0 else -0.7 if far > 9.0 else 0.0))
	_steer(want, false)

func _steer(dir: Vector3, fast: bool) -> void:
	dir.y = 0.0
	var v := _p.global_basis.inverse() * dir.normalized() if dir.length() > 0.3 else Vector3.ZERO
	for k: Array in [["move_right", v.x], ["move_left", -v.x], ["move_back", v.z], ["move_forward", -v.z]]:
		if k[1] > 0.05:
			Input.action_press(k[0], k[1])
		else:
			Input.action_release(k[0])
	if fast:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")
