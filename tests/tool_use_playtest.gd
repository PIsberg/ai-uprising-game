extends Node
## A bot fights APEX ENDOFRAME in the real yard of GROK with the real keys and the guns the campaign has
## handed out by then, and says how it went and what the tool calls (ToolUse) had in it. A report, not a
## gate.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/tool_use_playtest.tscn --
##     seed=1 difficulty=1 skill=0.7   how often it does something about a call, and what it holds then
##     blunt                           it only shoots at ENDOFRAME
##     alone                           without ToolUse, and ENDOFRAME's armour as it was before it

const POOL := 100000.0
const LIMIT := 300.0
const FROM := Vector3(4.0, 0.3, 22.0)

var _p: CharacterBody3D
var _cam: Camera3D
var _head: Node3D
var _hp: Damageable
var _wm: WeaponManager
var _b: EnemyTerminator
var _u: ToolUse
var _rng := RandomNumberGenerator.new()
var _skill := 0.7
var _blunt := false
var _alone := false
var _on := false
var _t := 0.0
var _woke := -1.0
var _by := {}
var _log := {}
var _given := {}         ## gun: rounds it got
var _hurt_by := {}       ## gun: what it did with them
var _goal := Vector3.INF
var _goal_t := 0.0
var _path := PackedVector3Array()
var _path_t := 0.0
var _parry := 0          ## what it does about this call: 0 nothing, 1 a late reload, 2 the weakest gun
var _switch_t := 0.0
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
	GameState.current_level_path = "res://scenes/levels/level_grok.tscn"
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
		_by[who] = float(_by.get(who, 0.0)) + amount
		if by == _b and by != null and _u != null and not _u.held.is_empty():
			var g: String = _u.held[0].gun.data.display_name
			_hurt_by[g] = float(_hurt_by.get(g, 0.0)) + amount)
	for path: String in GameState.CAMPAIGN: # what the levels up to here put into your hands
		var id := path.get_file().get_basename().trim_prefix("level_")
		var w: Dictionary = LevelDefs.get_def(id).get("weapon", {})
		if w.has("scene"):
			_wm.add_weapon(load(w["scene"]))
		if id == "grok":
			break
	_u = lvl.find_children("*", "ToolUse", true, false)[0]
	if _alone:
		_u.queue_free()
		_u = null
	else:
		_u.called.connect(func(_w: Node3D) -> void:
			_count("calls")
			_parry = 0
			if not _blunt and _rng.randf() < _skill:
				_parry = 1 if _wm.current.mag < _wm.current.eff_mag_size() and _wm.current.reserve > 0 else 2)
		_u.took.connect(func(g: Weapon, n: int) -> void:
			var k: String = g.data.display_name
			_given[k] = (_given.get(k, []) as Array) + [n])
		_u.hung.connect(func(why: String) -> void:
			_count("hung " + why)
			print("  %5.1f s  hung: %s  (ENDOFRAME %d %%)" % [_since(), why, _share()]))
	_p.global_position = FROM
	print("PLAYTEST guns: %s" % ", ".join(_wm.weapons.map(func(w: Weapon) -> String: return w.data.display_name)))
	_on = true

func _since() -> float:
	return _t - maxf(0.0, _woke)

func _count(what: String) -> void:
	_log[what] = int(_log.get(what, 0)) + 1

func _share() -> int:
	return roundi(100.0 * _b.hp.current_health / _b.hp.max_health) if is_instance_valid(_b) else 0

func _physics_process(delta: float) -> void:
	if not _on:
		return
	_t += delta
	if not is_instance_valid(_b) and _woke < 0.0:
		for e in get_tree().get_nodes_in_group("enemy"):
			if e is EnemyTerminator and not (e as EnemyTerminator)._rising:
				_b = e
				_woke = _t
				print("  ENDOFRAME is here at %.0f s" % _t)
	if _t > LIMIT:
		_finish("TIMEOUT")
		return
	if _woke >= 0.0 and (not is_instance_valid(_b) or not _b.hp.is_alive()):
		_finish("DOWN")
		return
	_answer()
	_shoot(delta)
	_walk(delta)

# ---------- shooting ----------

## What it does with its own gun while ENDOFRAME pulls at it.
func _answer() -> void:
	Input.action_release("reload")
	if _u == null or _u.state != ToolUse.Is.CALLING or _parry == 0:
		return
	if _parry == 1 and _u._left < minf(0.45, _wm.current.eff_reload_time() - 0.2) and not _wm.current.is_reloading():
		Input.action_press("reload")
	elif _parry == 2 and _u._left < _u._whole - 0.4 and _wm.current_index != 0:
		_wm._equip(0)

func _clear(to: Vector3) -> bool:
	return _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(_cam.global_position, to, 1)).is_empty()

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## Where to shoot, or INF. A gun of yours that it holds comes first.
func _mark() -> Vector3:
	if is_instance_valid(_b):
		if _u != null and not _blunt and _u.state == ToolUse.Is.RESTING and not _u.held.is_empty():
			var at: Vector3 = _u.held[0].body.global_position
			if _clear(at):
				return at
		var chest := _b.global_position + Vector3.UP * 1.3
		if _clear(chest):
			return chest
	var best := Vector3.INF
	var near := 12.0 if is_instance_valid(_b) else 35.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == _b or not (e is EnemyBase) or not (e as EnemyBase).hp.is_alive() or (e as EnemyBase).hp.invulnerable:
			continue
		var at: Vector3 = (e as Node3D).global_position + Vector3.UP * 1.0
		if at.distance_to(_p.global_position) < near and _clear(at):
			near = at.distance_to(_p.global_position)
			best = at
	return best

func _shoot(delta: float) -> void:
	_switch_t -= delta
	var to := _mark()
	if to == Vector3.INF:
		Input.action_release("fire")
		return
	var off := to + Vector3(sin(_t * 3.1), cos(_t * 2.3), sin(_t * 1.7)) * 0.2 - _cam.global_position
	var yaw := atan2(-off.x, -off.z)
	_p.rotation.y = rotate_toward(_p.rotation.y, yaw, delta * 7.0)
	_head.rotation.x = clampf(rotate_toward(_head.rotation.x, atan2(off.y, Vector2(off.x, off.z).length()), delta * 6.0), -1.4, 1.4)
	if _switch_t <= 0.0 and not (_u != null and _u.state == ToolUse.Is.CALLING):
		_switch_t = 2.0
		_pick_gun(off.length())
	if absf(angle_difference(_p.rotation.y, yaw)) < 0.05 and fposmod(_t, 0.25) > 0.05 and not Input.is_action_pressed("reload"):
		Input.action_press("fire")
	else:
		Input.action_release("fire")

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
	Input.action_release("jump")
	var here := _p.global_position
	if not is_instance_valid(_b):
		_go(Vector3(19.6, 0, 19.6), false)
		return
	_goal_t -= delta
	if _goal_t <= 0.0 or here.distance_to(_goal) < 1.5:
		_goal_t = _rng.randf_range(1.2, 2.6)
		_goal = _spot()
	_go(_goal, false)

## Somewhere 7 to 16 m from it.
func _spot() -> Vector3:
	var here := _p.global_position
	var map := _p.get_world_3d().navigation_map
	for i in 14:
		var at := here + Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(4.0, 10.0)
		at = NavigationServer3D.map_get_closest_point(map, at)
		var far := _flat(at, _b.global_position)
		if far > 7.0 and far < 16.0 and at.y < here.y + 1.0:
			return at
	return NavigationServer3D.map_get_closest_point(map, _b.global_position + (here - _b.global_position).normalized().rotated(Vector3.UP, 0.6) * 11.0)

func _go(to: Vector3, fast: bool) -> void:
	var here := _p.global_position
	_path_t -= get_physics_process_delta_time()
	if _path_t <= 0.0 or _path.is_empty():
		_path_t = 0.5
		_path = NavigationServer3D.map_get_path(_p.get_world_3d().navigation_map, here, to, true)
	var at := to
	for c in _path:
		if _flat(c, here) > 1.0:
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
	for a in ["fire", "reload", "jump", "dash", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)
	print("PLAYTEST RESULT: %s  ENDOFRAME took %.1f s, %d %% left, you lost %.0f of 100s (%s)" % [how, _since(), _share(), POOL - _hp.current_health,
		", ".join(_by.keys().map(func(k: String) -> String: return "%s %d" % [k, _by[k]]))])
	print("  %s" % ", ".join(_log.keys().map(func(k: String) -> String: return "%s x%d" % [k, _log[k]])))
	print("  rounds it got: %s; what they did: %s" % [_given, _hurt_by])
	get_tree().quit()
