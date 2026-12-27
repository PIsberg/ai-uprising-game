extends Node
## A bot fights BEHEMOTH-X in the real Crucible with the real keys and the guns the campaign has
## handed out by then, and says how it went and what the ladle (FewerBits) had in it. A report, not
## a gate.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/fewer_bits_playtest.tscn --
##     seed=1 difficulty=1 skill=0.8   how often it reacts to a blow
##     blunt                           it only shoots at BEHEMOTH and never at the ladle
##     alone                           without FewerBits, and the armour as it was before it

const POOL := 100000.0
const LIMIT := 420.0
const REACT := 0.25      ## s from a sign to the first key
const FROM := Vector3(22.0, 0.3, 26.0)

var _p: CharacterBody3D
var _cam: Camera3D
var _head: Node3D
var _hp: Damageable
var _wm: Node
var _b: EnemySmasher
var _q: FewerBits
var _crane: LadleCrane
var _rng := RandomNumberGenerator.new()
var _skill := 0.8
var _blunt := false
var _alone := false
var _on := false
var _t := 0.0
var _woke := -1.0
var _by := {}
var _log := {}
var _at := {}            ## s spent at each cast
var _blows := [0, 0, 0, 0]
var _hits := [0, 0, 0, 0]
var _goal := Vector3.INF
var _goal_t := 0.0
var _path := PackedVector3Array()
var _path_t := 0.0
var _wind := false
var _heeds := false
var _wait := 0.0
var _dashed := false
var _switch_t := 0.0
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
	GameState.current_level_path = "res://scenes/levels/level_crucible.tscn"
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
		if by == _b and by != null:
			_hits[_cast()] += 1
		var who: String = by.codex_key() if by is EnemyBase else (str(by.name) if is_instance_valid(by) else "?")
		_by[who] = float(_by.get(who, 0.0)) + amount)
	for path: String in GameState.CAMPAIGN: # what the levels up to here put into your hands
		var id := path.get_file().get_basename().trim_prefix("level_")
		if id == "crucible":
			break
		var w: Dictionary = LevelDefs.get_def(id).get("weapon", {})
		if w.has("scene"):
			_wm.add_weapon(load(w["scene"]))
	_q = lvl.find_children("*", "FewerBits", true, false)[0]
	_crane = get_tree().get_first_node_in_group("ladle_crane")
	_crane.poured.connect(func(_a: Vector3) -> void: _count("pours"))
	if _alone:
		_q.queue_free()
		_q = null
	else:
		_q.cast_down.connect(func(n: int) -> void:
			_count("casts")
			print("  %5.1f s  %s  (BEHEMOTH %d %%)" % [_t - maxf(0.0, _woke), FewerBits.CASTS[n]["bits"], _share()]))
	_p.global_position = FROM
	print("PLAYTEST guns: %s" % ", ".join(_wm.weapons.map(func(w: Weapon) -> String: return w.data.display_name)))
	_on = true

func _cast() -> int:
	return _q.at if _q != null else 0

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
			if e is EnemySmasher:
				_b = e
				_woke = _t
				print("  BEHEMOTH is here at %.0f s" % _t)
	if is_instance_valid(_b) and _q != null:
		_at[_q.at] = float(_at.get(_q.at, 0.0)) + delta
	_say_t += delta
	if _say_t > 10.0:
		_say_t = 0.0
		print("    t=%.0f at %v BEHEMOTH %d %% %d ways lost %.0f ladle %s" % [_t, _p.global_position.snappedf(0.1), _share(), _b.ways if is_instance_valid(_b) else 0, POOL - _hp.current_health, "full" if _crane.is_full() else "empty"])
	if _t > LIMIT:
		_finish("TIMEOUT")
		return
	if _woke >= 0.0 and (not is_instance_valid(_b) or not _b.hp.is_alive()):
		_finish("DOWN")
		return
	_shoot(delta)
	_walk(delta)

# ---------- shooting ----------

func _clear(to: Vector3) -> bool:
	return _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(_cam.global_position, to, 1)).is_empty()

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## Where to shoot, or INF. The ladle when it hangs over BEHEMOTH.
func _mark() -> Vector3:
	if is_instance_valid(_b) and _q != null and not _blunt and _q.at < 3 and _q._rest <= 0.0 and _crane.is_full():
		var l := _crane.ladle_position() + Vector3.DOWN * 0.6
		if _flat(l, _b.global_position) < 3.2 and _clear(l):
			return l
	var best := Vector3.INF
	var near := 14.0 if is_instance_valid(_b) else 40.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == _b or not (e is EnemyBase) or not (e as EnemyBase).hp.is_alive():
			continue
		var at: Vector3 = (e as Node3D).global_position + Vector3.UP * 1.1
		if at.distance_to(_p.global_position) < near and _clear(at):
			near = at.distance_to(_p.global_position)
			best = at
	if best == Vector3.INF and is_instance_valid(_b):
		var chest := _b.global_position + Vector3.UP * 4.5
		if _clear(chest):
			return chest
	return best

func _shoot(delta: float) -> void:
	_switch_t -= delta
	var to := _mark()
	if to == Vector3.INF:
		Input.action_release("fire")
		return
	var off := to + Vector3(sin(_t * 3.1), cos(_t * 2.3), sin(_t * 1.7)) * 0.25 - _cam.global_position
	var yaw := atan2(-off.x, -off.z)
	_p.rotation.y = rotate_toward(_p.rotation.y, yaw, delta * 7.0)
	_head.rotation.x = clampf(rotate_toward(_head.rotation.x, atan2(off.y, Vector2(off.x, off.z).length()), delta * 6.0), -1.4, 1.4)
	if _switch_t <= 0.0:
		_switch_t = 2.0
		_pick_gun(off.length())
	if absf(angle_difference(_p.rotation.y, yaw)) < 0.05 and fposmod(_t, 0.25) > 0.05:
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
	_wait -= delta
	Input.action_release("jump")
	Input.action_release("dash")
	var here := _p.global_position
	if not is_instance_valid(_b):
		_go(Vector3(11.2, 0, 13.0), false)
		return
	var winds := _b.winding()
	if winds and not _wind:
		if _flat(here, _b.global_position) < 13.0:
			_blows[_cast()] += 1
		_heeds = not _blunt and _rng.randf() < _skill
		_wait = REACT
		_dashed = false
	_wind = winds
	if winds and _heeds and _wait <= 0.0:
		var out := here - _b.global_position
		out.y = 0.0
		if _b.ways == 0:
			if _b._slam_windup_t > 0.0 and out.length() < _b.slam_radius + 1.5:
				_steer(out, true)
				_dash()
				return
			if out.length() < _b.smash_range + 9.0:
				_steer(out.cross(Vector3.UP) * (1.0 if (-_b.global_basis.z).signed_angle_to(out, Vector3.UP) < 0.0 else -1.0) + out * 0.3, true)
				if out.length() < _b.smash_range:
					_dash()
				return
		elif out.length() < FewerBits.LANE + 1.0:
			var gap := _gap(out)
			if gap != 0.0:
				_steer(out.cross(Vector3.UP) * -signf(gap), true)
				if absf(gap) * out.length() > 2.5:
					_dash()
				return
			_steer(Vector3.ZERO, false) # between two: stand
			return
	_goal_t -= delta
	if _goal_t <= 0.0 or here.distance_to(_goal) < 1.5:
		_goal_t = _rng.randf_range(1.5, 3.0)
		_goal = _spot()
	_go(_goal, false)

func _dash() -> void:
	if not _dashed:
		_dashed = true
		Input.action_press("dash")

## How far round (rad, with its sign) to the next place no blow of its goes, 0 when standing in one.
func _gap(out: Vector3) -> float:
	var off := (-_b.global_basis.z).signed_angle_to(out, Vector3.UP)
	var step := TAU / _b.ways
	var from := wrapf(off, -step * 0.5, step * 0.5)
	var half := deg_to_rad(float(EnemySmasher.WAY_ARC[_b.ways]) * 0.5) + 0.07
	return 0.0 if absf(from) > half else (half - absf(from)) * (1.0 if from >= 0.0 else -1.0)

## Somewhere under the crane, 7 to 14 m from it.
func _spot() -> Vector3:
	var here := _p.global_position
	var map := _p.get_world_3d().navigation_map
	for i in 14:
		var at := here + Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(4.0, 11.0)
		at = NavigationServer3D.map_get_closest_point(map, at)
		var far := _flat(at, _b.global_position)
		if far < 7.0 or far > 15.0 or at.y > here.y + 1.0 or at.x < _crane.span_x.x or at.z < _crane.span_z.x:
			continue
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
	for a in ["fire", "jump", "dash", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)
	print("PLAYTEST RESULT: %s  BEHEMOTH took %.1f s, %d %% left, you lost %.0f of 100s (%s)" % [how, _t - maxf(0.0, _woke), _share(), POOL - _hp.current_health,
		", ".join(_by.keys().map(func(k: String) -> String: return "%s %d" % [k, _by[k]]))])
	print("  blows with you in reach, and hits, at each: %s %s" % [_blows, _hits])
	print("  %s; s at FP32, INT8, INT4, 1 BIT: %s" % [", ".join(_log.keys().map(func(k: String) -> String: return "%s x%d" % [k, _log[k]])), [0, 1, 2, 3].map(func(c: int) -> int: return roundi(float(_at.get(c, 0.0))))])
	get_tree().quit()
