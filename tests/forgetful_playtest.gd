extends Node
## Playtest bot of the Construct: the real player, driven with its real keys through the whole
## level against its robots. It walks over what is there, stares at good ground and looks up when
## there is no way on, holds the best far cell with [T], shoots what comes near, and finds the
## gate that does not move by looking away from it. Dies as a player does: back to the checkpoint.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/forgetful_playtest.tscn [-- seed=3 diff=1 never_hold]
## Gates: the level completes, in under TIME_LIMIT and with no more than MOST_DEATHS deaths.

const F := preload("res://scripts/systems/forgetful_field.gd")
const TIME_LIMIT := 900.0
const MOST_DEATHS := 6

var _w: ForgetfulWorld
var _p: CharacterBody3D
var _hp: Damageable
var _cam: Camera3D
var _head: Node3D
var _deaths := 0
var _shots := 0.0
var _looks := 0
var _never_hold := false
var _talk := false
var _lost := {}
var _t0 := 0.0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	var s := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seed="):
			s = int(a.substr(5))
		elif a.begins_with("diff="):
			GameState.difficulty = int(a.substr(5))
		elif a == "never_hold":
			_never_hold = true
		elif a == "talk":
			_talk = true
	seed(s)
	GameState.current_level_path = "res://scenes/levels/level_guardrails.tscn"
	GameState.unlocked_weapons.assign(["res://scenes/weapons/pistol.tscn", "res://scenes/weapons/rifle.tscn", "res://scenes/weapons/shotgun.tscn"])
	GameState.equipped_weapon = "res://scenes/weapons/rifle.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	await _secs(1.0)
	GameState.set_state(GameState.State.PLAYING)
	_w = ForgetfulWorld.now
	_w.field.rng.seed = s
	_p = GameState.primary_player()
	_hp = _p.get("hp")
	_cam = _p.get("camera")
	_head = _p.get_node("Head")
	_t0 = GameState.game_time()
	_hp.damaged.connect(func(amount: float, source: Variant) -> void:
		if _talk and source == _w:
			var c := _w.cell_at(_p.global_position)
			_say("  burns at %s in cell %d/%d, HP %.0f, speed %.1f" % [_p.global_position.snappedf(0.1), c % 11, c / 11, _hp.current_health, _p.velocity.length()])
		var who := GameState.last_killer if source == null else ("NOISE" if source == _w else String((source as Node).name).rstrip("0123456789@"))
		_lost[who] = float(_lost.get(who, 0.0)) + amount)
	_say("starts, difficulty %d, seed %d" % [GameState.difficulty, s])
	for k in _w.prompts.size():
		await _answer(k)
		if _late():
			break
		_say("%s done after %d looks, HP %.0f" % [_w.prompts[k]["id"], _looks, _hp.current_health])
	if not _late():
		await _through()
	var done := GameState.is_task_done("gate")
	_say("gate %s" % ("found" if done else "NOT found"))
	while done and not _late() and GameState.current_state != GameState.State.LEVEL_COMPLETE:
		await _step(LevelDefs.get_def("guardrails")["exit"])
	_let_go()
	var over := GameState.current_state == GameState.State.LEVEL_COMPLETE
	print("CONSTRUCT PLAYTEST t=%.0fs deaths=%d kills=%d sheep=%d looks=%d lost=%s" % [_now(), _deaths, GameState.kills, _w.turned, _looks, _lost])
	print("RESULT " + ("PASS" if over and _deaths <= MOST_DEATHS else "FAIL"))
	get_tree().quit()

func _say(what: String) -> void:
	print("[%5.1fs] %s" % [_now(), what])

func _now() -> float:
	return GameState.game_time() - _t0

func _late() -> bool:
	return _now() > TIME_LIMIT or _deaths > MOST_DEATHS + 2

func _secs(t: float) -> void:
	await get_tree().create_timer(t, false).timeout

func _let_go() -> void:
	for a in ["move_forward", "sprint", "jump", "fire"]:
		Input.action_release(a)

func _aim(at: Vector3) -> void:
	var d := at - _cam.global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	_head.rotation.x = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.5, 1.5)

## Dead: a player presses the button.
func _up() -> void:
	if _hp.is_alive():
		return
	_let_go()
	_deaths += 1
	_say("DIED (%s), death %d" % [GameState.last_killer, _deaths])
	await _secs(1.0)
	if GameState.has_checkpoint():
		GameState.respawn_at_checkpoint()
	else:
		_hp.current_health = _hp.max_health
		_p.global_position = Vector3(0, 0.4, -26)
	await _secs(0.3)

# ---------- fighting ----------

func _near(reach: float) -> EnemyBase:
	var best: EnemyBase = null
	var bd := reach
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or not e.hp.is_alive():
			continue
		var d := e.global_position.distance_to(_p.global_position)
		var q := PhysicsRayQueryParameters3D.create(_cam.global_position, e.global_position + Vector3.UP * 0.5, 1)
		if d < bd and _p.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			bd = d
			best = e
	return best

func _fight(most: float) -> void:
	var until := _now() + most
	while _now() < until and _hp.is_alive():
		var e := _near(17.0)
		if e == null:
			break
		_aim(e.global_position + Vector3(0, 0.55, 0))
		Input.action_press("fire")
		await _secs(0.1)
	Input.action_release("fire")

# ---------- walking ----------

func _way(from: int, to: int) -> Array[int]:
	var cost := {from: 0.0}
	var back := {}
	var open: Array[int] = [from]
	while not open.is_empty():
		var i: int = open.reduce(func(a: int, b: int) -> int: return a if cost[a] <= cost[b] else b)
		open.erase(i)
		if i == to:
			break
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var c := i % _w.field.cols + d.x
			var r := i / _w.field.cols + d.y
			if not _w.field.inside(c, r):
				continue
			var n := _w.field.at(c, r)
			var k: int = _w.field.kind[n]
			var much: float = [5.0, 1.0, 2.5, 60.0, 1.0][k]
			if k == F.NOISE and _w.field.kind[i] == F.NOISE:
				much = 30.0
			if not cost.has(n) or cost[i] + much < cost[n]:
				cost[n] = cost[i] + much
				back[n] = i
				if not n in open:
					open.append(n)
	var out: Array[int] = [to]
	while back.has(out[0]) and out[0] != from:
		out.push_front(back[out[0]])
	return out

## A tenth of a second towards a place, over what there is.
func _step(goal: Vector3) -> void:
	await _up()
	var here := _w.cell_at(_p.global_position)
	var to := _w.cell_at(goal)
	var next := goal
	var jump := false
	if here >= 0 and to >= 0 and here != to:
		var way := _way(here, to)
		var n := way[1] if way.size() > 1 else to
		next = _w.centre(n)
		var k: int = _w.field.kind[n]
		if k == F.NOISE and way.size() > 2:
			if _w.field.kind[way[2]] in [F.NOISE, F.WALL] and _w.field.kind[here] != F.NOISE:
				await _look_again(goal + Vector3(0, 1.6, 0)) # there is no way on: another one, please
				return
			next = _w.centre(way[2])
			k = F.NOISE
		if k == F.WALL:
			await _look_again(goal + Vector3(0, 1.6, 0))
			return
		var edge := _p.global_position - _w.centre(here)
		var along := (next - _p.global_position) * Vector3(1, 0, 1)
		jump = k in [F.NOISE, F.BLOCK] and edge.dot(along.normalized()) > 1.0
	_aim(next + Vector3(0, 1.6, 0))
	Input.action_press("move_forward")
	if jump or (goal - _p.global_position).length() > 6.0:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")
	if jump and _p.is_on_floor():
		Input.action_press("jump")
	await _secs(0.1)
	Input.action_release("jump")

func _go(goal: Vector3, within := 1.0) -> void:
	var tries := 0
	while not _late() and tries < 600:
		tries += 1
		var off := (goal - _p.global_position) * Vector3(1, 0, 1)
		if off.length() < within:
			break
		if tries % 12 == 0 and _near(14.0) != null:
			_let_go()
			await _fight(2.5)
		await _step(goal)
	_let_go()
	await _secs(0.35) # who runs slides

## Good ground, the sky, and up again.
func _look_again(ahead: Vector3) -> void:
	_let_go()
	await _fight(3.0)
	_looks += 1
	if _talk:
		var c := _w.cell_at(_p.global_position)
		_say("  looks again from %d/%d (kind %d), held %d, HP %.0f" % [c % 11, c / 11, _w.field.kind[c], _w.field.held.size(), _hp.current_health])
	_aim(_p.global_position + Vector3(0, -3, 0) - _p.global_basis.z * 0.1)
	await _secs(0.9)
	if _looks % 2 == 0: # a wall beside one is still in view then
		_aim(_cam.global_position + Vector3(0, 20, 0) - _p.global_basis.z)
	else:
		_aim(_cam.global_position * 2.0 - Vector3(ahead.x, _cam.global_position.y, ahead.z))
	await _secs(0.5)
	_aim(ahead)
	await _secs(0.1)

## Hurt, and there is a heart about: take it, and on the way stare at it for more of them.
func _mend() -> void:
	for n in 6:
		if _hp.current_health > 60.0 or not _hp.is_alive() or _near(14.0) != null:
			return
		var best := -1
		for i in _w._seen.size():
			if _w.field.kind[i] == F.AID and _w.field.away[i] < 0.4 \
					and (best < 0 or _w.centre(i).distance_to(_p.global_position) < _w.centre(best).distance_to(_p.global_position)):
				best = i
		if best < 0 or _w.centre(best).distance_to(_p.global_position) > 14.0:
			return
		await _go(_w.centre(best), 0.9)

# ---------- the prompts ----------

func _answer(k: int) -> void:
	var p: Dictionary = _w.prompts[k]
	var s := ForgetfulWorld.WORDS.find(p["style"])
	var spot := _w.centre(_w.field.at(p["at"].x, p["at"].y))
	var way := Vector3(0, 0, 14.0 if p["at"].y < 9 else -14.0)
	while not GameState.is_task_done(p["id"]) and not _late():
		await _up()
		await _mend()
		await _go(spot)
		await _fight(4.0)
		if _w.in_noise(_p.global_position) or _w.cell_at(_p.global_position) != _w.cell_at(spot):
			continue # shoved off it, or slid
		await _look_again(spot + way)
		_aim(spot + way + Vector3([-4.0, 4.0, 0.0][_looks % 3], 0.8, 0))
		await _secs(0.9)
		if _talk:
			_say("  sees %d of %d from %s" % [_w.in_sight(s), int(p["cells"]), _p.global_position.snappedf(0.1)])
		if GameState.is_task_done(p["id"]) or _never_hold:
			continue
		var best := -1
		for i in _w._seen.size():
			if _w._seen[i] == 1 and _w.field.style[i] == s and _w.field.kind[i] != F.NOISE and not _w.field.fixed(i):
				var d := _w.centre(i).distance_to(spot)
				if d > 6.0 and d < 17.0 and (best < 0 or d > _w.centre(best).distance_to(spot)) and _can_point_at(i):
					best = i
		if best < 0:
			continue
		_aim(_top(best))
		await _secs(0.05)
		Input.action_press(AdversarialPatch.ACTION)
		await _secs(0.05)
		Input.action_release(AdversarialPatch.ACTION)
		await _secs(0.05)

func _top(i: int) -> Vector3:
	return _w.centre(i) + Vector3(0, ForgetfulWorld.HIGH[_w.field.kind[i]], 0)

func _can_point_at(i: int) -> bool:
	var far := (_top(i) - _cam.global_position) * 1.1
	var hit := _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(_cam.global_position, _cam.global_position + far, 1))
	return not hit.is_empty() and _w.cell_at((hit["position"] as Vector3) - (hit["normal"] as Vector3) * 0.1) == i

# ---------- the gates ----------

func _through() -> void:
	while not GameState.is_task_done("gate") and not _late():
		await _up()
		await _go(_w.centre(_w.field.at(5, 10)), 3.0)
		await _fight(4.0)
		if _w.gates.is_empty():
			await _secs(0.2)
			continue
		var stood := {}
		for g in _w.gates:
			stood[g.slot] = true
		for turn in 6:
			_aim(_cam.global_position + Vector3(0, 0, -10))
			await _secs(0.8)
			_aim(Vector3(0, 1.8, 24))
			await _secs(0.4)
			var now := {}
			for g in _w.gates:
				if stood.has(g.slot):
					now[g.slot] = true
			stood = now
			if stood.size() <= 1:
				break
		if stood.size() == 1:
			var slot: int = stood.keys()[0]
			_say("it is the one in column %d" % slot)
			await _go(_w.centre(_w.field.at(slot, 12)), 1.0)
			await _go(_w.centre(_w.field.at(slot, 13)) + Vector3(0, 0, 0.5), 0.6)
