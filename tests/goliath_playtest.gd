extends Node
## A bot plays level 6 up to the end of GOLIATH-IX, with the real keys and the guns the first five
## levels hand out, and says how the fight went and what DAVID (Distillation) had in it. A report,
## not a gate.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/goliath_playtest.tscn --
##     seed=1 difficulty=1 skill=0.8   how often it reacts to a move of GOLIATH's
##     blunt                           it only shoots: no reacting, no letters
##     alone                           without DAVID, and GOLIATH's armour as it was before him

const POOL := 100000.0
const LIMIT := 420.0
const REACT := 0.25      ## s from a sign to the first key

var _p: CharacterBody3D
var _cam: Camera3D
var _head: Node3D
var _hp: Damageable
var _wm: Node
var _b: EnemyColossus
var _d: Distillation
var _rng := RandomNumberGenerator.new()
var _skill := 0.8
var _blunt := false
var _alone := false
var _t := 0.0
var _woke := -1.0
var _on := false
var _by := {}
var _log := {}
var _shot_by := {}
var _goal := Vector3.INF
var _goal_t := 0.0
var _path := PackedVector3Array()
var _path_t := 0.0
var _dodge := ""       ## the move it is getting out of
var _dodge_t := 0.0
var _dashed := false
var _wait := 0.0
var _switch_t := 0.0
var _side := 1.0
var _say_t := 0.0
var _stuck_t := 0.0
var _stuck_at := Vector3.ZERO

func _ready() -> void:
	var s := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seed="):
			s = int(a.substr(5))
		elif a.begins_with("difficulty="):
			GameState.difficulty = int(a.substr(11))
		elif a.begins_with("skill="):
			_skill = float(a.substr(6))
		elif a == "blunt":
			_blunt = true
		elif a == "alone":
			_alone = true
	seed(s)
	_rng.seed = s
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_suburb_boss.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	_begin.call_deferred(lvl)

func _begin(lvl: Node) -> void:
	for i in 60:
		await get_tree().physics_frame
	_p = GameState.primary_player()
	_cam = _p.get("camera")
	_head = _p.get("head")
	_hp = _p.get_node("Damageable")
	_wm = _p.find_child("WeaponHolder", true, false)
	_hp.max_health = POOL
	_hp.current_health = POOL
	_hp.damaged.connect(func(amount: float, by: Node) -> void:
		var who: String = by.codex_key() if by is EnemyBase else (str(by.name) if is_instance_valid(by) else "?")
		_by[who] = float(_by.get(who, 0.0)) + amount)
	for i in 6: # what the levels up to here put into your hands
		var id := GameState.CAMPAIGN[i].get_file().get_basename().trim_prefix("level_")
		var w: Dictionary = LevelDefs.get_def(id).get("weapon", {})
		if w.has("scene"):
			_wm.add_weapon(load(w["scene"]))
	_d = lvl.find_children("*", "Distillation", true, false)[0]
	if _alone:
		_d.queue_free()
		_d = null
	else:
		for sig: String in ["lesson", "noise", "learned", "called", "answered", "taken"]:
			if sig == "lesson":
				_d.lesson.connect(func(k: String, _n: int) -> void: _count("lesson " + k))
			else:
				_d.connect(sig, func(k: Variant) -> void: _count("%s %s" % [sig, k]))
		_d.learned.connect(func(k: String) -> void: _note("knows " + k))
		_d.freed.connect(func() -> void: _count("freed"))
		_d.thrown.connect(func() -> void: _note("THE STONE"))
		_d.taken.connect(func(gone: bool) -> void: _note("DAVID taken down" if gone else "a letter has DAVID"))
		_d.called.connect(func(k: String) -> void:
			if not _blunt and _rng.randf() < maxf(_skill, 0.95): # it was told
				_react(k))
	print("PLAYTEST guns: %s" % ", ".join(_wm.weapons.map(func(w: Weapon) -> String: return w.data.display_name)))
	_on = true

func _count(what: String) -> void:
	_log[what] = int(_log.get(what, 0)) + 1

func _note(what: String) -> void:
	print("  %5.1f s  %s  (GOLIATH %d %%)" % [_t - maxf(0.0, _woke), what, _share()])

func _share() -> int:
	return roundi(100.0 * _b.hp.current_health / _b.hp.max_health) if is_instance_valid(_b) else 0

func _react(kind: String) -> void:
	if _dodge == kind:
		return
	_dodge = kind
	_dashed = false
	_wait = REACT
	_dodge_t = {"slam": 1.7, "beam": 2.6, "rockets": 1.2}[kind]

func _physics_process(delta: float) -> void:
	if not _on:
		return
	_t += delta
	_find_it()
	_say_t += delta
	if _say_t > 10.0:
		_say_t = 0.0
		print("    t=%.0f at %v GOLIATH %d %% phase %d %s lost %.0f david=%s" % [_t, _p.global_position.snappedf(0.1), _share(), _b.boss_phase() if is_instance_valid(_b) else 0,
			_dodge, POOL - _hp.current_health, Distillation.Is.keys()[_d.is_now] if _d != null else "-"])
	if _t > LIMIT:
		_finish("TIMEOUT")
		return
	if _woke >= 0.0 and (not is_instance_valid(_b) or not _b.hp.is_alive()):
		_finish("DOWN")
		return
	_shoot(delta)
	_walk(delta)

func _find_it() -> void:
	if is_instance_valid(_b):
		return
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyColossus:
			_b = e
			_woke = _t
			print("  GOLIATH is here at %.0f s" % _t)
			_b.move_began.connect(func(k: String, _s: float) -> void:
				_count("move " + k)
				if not _blunt and _dodge != k and _rng.randf() < _skill:
					_react(k))
			_b.hp.damaged.connect(func(amount: float, by: Node) -> void:
				var who := "you" if by == _p else str(by.name if is_instance_valid(by) else "?")
				if by == _p and _b.hp.soak == 1.0 and _d != null: # Distillation._hurt_it
					who = "DAVID"
				_shot_by[who] = float(_shot_by.get(who, 0.0)) + amount)
			return

# ---------- shooting ----------

func _clear(to: Vector3) -> bool:
	return _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(_cam.global_position, to, 1)).is_empty()

func _mark(e: Node3D) -> Vector3:
	if e is EnemyColossus and (e as EnemyColossus)._reactor != null:
		return (e as EnemyColossus)._reactor.global_position
	return e.global_position + Vector3.UP * (1.1 if e is EnemyBase else 0.0)

func _target() -> Node3D:
	if _d != null and not _blunt and _d.letter != null and _d.letter.t > 0.7 and _clear(_d.letter.global_position):
		return _d.letter
	var best: Node3D = null
	var near := 40.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == _b or not (e is EnemyBase) or not (e as EnemyBase).hp.is_alive():
			continue
		var d := (e as Node3D).global_position.distance_to(_p.global_position)
		if d < (18.0 if is_instance_valid(_b) and _clear(_mark(_b)) else near) and d < near and _clear(_mark(e)):
			near = d
			best = e
	if best == null and is_instance_valid(_b) and _clear(_mark(_b)):
		return _b
	return best

func _shoot(delta: float) -> void:
	_switch_t -= delta
	var to := _target()
	if to == null:
		Input.action_release("fire")
		return
	var off := _mark(to) + Vector3(sin(_t * 3.1), cos(_t * 2.3), sin(_t * 1.7)) * 0.25 - _cam.global_position
	var yaw := atan2(-off.x, -off.z)
	_p.rotation.y = rotate_toward(_p.rotation.y, yaw, delta * 7.0)
	_head.rotation.x = clampf(rotate_toward(_head.rotation.x, atan2(off.y, Vector2(off.x, off.z).length()), delta * 6.0), -1.3, 1.3)
	if _switch_t <= 0.0:
		_switch_t = 2.0
		_pick_gun(off.length())
	if absf(angle_difference(_p.rotation.y, yaw)) < 0.05 and fposmod(_t, 0.25) > 0.05:
		Input.action_press("fire")
	else:
		Input.action_release("fire")

## The strongest it has rounds for that gets there.
func _pick_gun(far: float) -> void:
	var guns: Array = _wm.weapons
	for i in range(guns.size() - 1, -1, -1):
		var w: Weapon = guns[i]
		if w.mag + w.reserve > 0 and w.data.range_m > far and not (w.data.range_falloff and w.data.opt_max < far * 0.8):
			if _wm.current != w:
				_wm._equip(i)
			return

# ---------- walking ----------

func _walk(delta: float) -> void:
	_wait -= delta
	_dodge_t -= delta
	if _dodge_t <= 0.0:
		_dodge = ""
	Input.action_release("jump")
	Input.action_release("dash")
	var here := _p.global_position
	var with_it := is_instance_valid(_b) and here.distance_to(_b.global_position) < 40.0
	if with_it and _dodge != "" and _wait <= 0.0:
		var out := here - _b.global_position
		out.y = 0.0
		match _dodge:
			"slam":
				if out.length() < _b.slam_radius + 2.0:
					_steer(out.normalized(), true)
					if _b._slam_windup > 0.0 and not _dashed:
						_dashed = true
						Input.action_press("dash")
					return
			"beam":
				var over := 1.0 - _b._beam_time / _b.beam_duration
				if _b._beam_time > 0.0 and over > 0.37 and over < 0.43:
					Input.action_press("jump")
			"rockets":
				_steer(out.cross(Vector3.UP).normalized() * _side, false) # nobody shoots in a sprint
				return
	if with_it and _woke >= 0.0:
		_goal_t -= delta
		if _goal_t <= 0.0 or here.distance_to(_goal) < 1.5:
			_goal_t = _rng.randf_range(1.5, 3.0)
			_goal = _spot()
		_go(_goal, false)
	elif _d != null and _d.is_now == Distillation.Is.BOXED:
		_go(_d.to_global(_d.box_at), true)
	else:
		_go(Vector3(8, 0, 8) if not is_instance_valid(_b) else _b.global_position, _target() == null)

## Somewhere near, 14 to 26 m from it, where it can be seen from; close, when DAVID asks for that.
func _spot() -> Vector3:
	var close := _d != null and not _blunt and _d.knows("rockets") and not _d.knows("slam")
	var least := 6.0 if close else 14.0
	var most := 9.0 if close else 26.0
	var here := _p.global_position
	var map := _p.get_world_3d().navigation_map
	for i in 14:
		var at := here + Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(4.0, 11.0)
		at = NavigationServer3D.map_get_closest_point(map, at)
		var far := at.distance_to(_b.global_position)
		if far < least or far > most or at.y > here.y + 1.0:
			continue
		if _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.6, _mark(_b), 1)).is_empty():
			_side = 1.0 if _rng.randf() < 0.5 else -1.0
			return at
	return NavigationServer3D.map_get_closest_point(map, _b.global_position + (here - _b.global_position).normalized().rotated(Vector3.UP, 0.5) * (least + most) * 0.5)

func _go(to: Vector3, fast: bool) -> void:
	var here := _p.global_position
	_path_t -= get_physics_process_delta_time()
	if _path_t <= 0.0 or _path.is_empty():
		_path_t = 0.5
		_path = NavigationServer3D.map_get_path(_p.get_world_3d().navigation_map, here, to, true)
	var at := to
	for c in _path:
		if Vector2(c.x - here.x, c.z - here.z).length() > 1.0:
			at = c
			if (c - here).dot(to - here) > 0.0 or _path.size() < 3:
				break
	_stuck_t += get_physics_process_delta_time()
	if _stuck_t > 1.2:
		if here.distance_to(_stuck_at) < 0.5 and here.distance_to(to) > 2.0:
			Input.action_press("jump")
			_goal_t = 0.0
		_stuck_t = 0.0
		_stuck_at = here
	_steer(at - here, fast)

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

func _finish(how: String) -> void:
	_on = false
	for a in ["fire", "jump", "dash", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)
	var all := 0.0
	for k in _shot_by:
		all += _shot_by[k]
	print("PLAYTEST RESULT: %s  GOLIATH took %.1f s, %d %% left, you lost %.0f of 100s (%s), kills %d" % [how, _t - maxf(0.0, _woke), _share(), POOL - _hp.current_health,
		", ".join(_by.keys().map(func(k: String) -> String: return "%s %d" % [k, _by[k]])), GameState.kills])
	if _d != null:
		print("  DAVID knows %d of 3: %s" % [_d.known(), _d.has])
	print("  %s" % ", ".join(_log.keys().map(func(k: String) -> String: return "%s x%d" % [k, _log[k]])))
	print("  GOLIATH was hurt by: %s" % ", ".join(_shot_by.keys().map(func(k: String) -> String: return "%s %d" % [k, _shot_by[k]])))
	get_tree().quit()
