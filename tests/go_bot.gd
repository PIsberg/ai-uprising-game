extends Node
## Plays AlphaGo with the real keys: walks round the stones, looks at a crossing and shoots,
## shoots at the hand while it carries, gets out from under the ring and jumps the wave. For
## tests/go_playtest and tests/museum_level_probe.

var game: AlphaGo
var p: CharacterBody3D
var skill := "novice"   ## good: plays the best move it sees; novice: gold, then red, then beside any black stone
var hands := true       ## shoots at the hand
var late := 0.4         ## s before it does anything about what it sees
var rng := RandomNumberGenerator.new()

var why := {}           ## what kept it from placing a stone, in s

var _goal := -1         ## the crossing it wants to play on
var _goal_t := 0.0
var _t := 0.0
var _gun_t := 0.0
var _seen_ph := 0.0
var _stuck := 0.0
var _was := Vector3.ZERO
var _side := Vector3.ZERO

func stop() -> void:
	set_physics_process(false)
	for a in ["fire", "jump", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)

func _exit_tree() -> void:
	stop()

func _choose() -> int:
	var b := game.b
	var need: int = AlphaGo.TAKE[game.tier()] - game.took
	if skill == "good":
		var all := GoRules.ranked(b, GoRules.WHITE, game.ko, need)
		return all[0][1] if not all.is_empty() else -1
	var gold := GoRules.last_liberties(b, GoRules.BLACK)
	for i: int in gold:
		if GoRules.play(b, i, GoRules.WHITE, game.ko)["ok"]:
			return i
	var red := GoRules.last_liberties(b, GoRules.WHITE)
	for i: int in red:
		if GoRules.play(b, i, GoRules.WHITE, game.ko)["ok"] and rng.randf() < 0.7:
			return i
	var out := []
	for i in 81:
		if b[i] == GoRules.BLACK:
			for n in GoRules.near(i):
				if b[n] == GoRules.EMPTY and GoRules.play(b, n, GoRules.WHITE, game.ko)["ok"]:
					out.append(n)
	return out[rng.randi() % out.size()] if not out.is_empty() else 40

func _note(what: String, delta: float) -> void:
	why[what] = snappedf(why.get(what, 0.0) + delta, 0.01)

func _press(name: String, how: bool, strength := 1.0) -> void:
	if how:
		Input.action_press(name, strength)
	else:
		Input.action_release(name)

func _physics_process(delta: float) -> void:
	Input.action_release("fire")
	Input.action_release("jump")
	if game.done or GameState.current_state != GameState.State.PLAYING:
		stop()
		return
	_t += delta
	_goal_t -= delta
	_gun_t -= delta
	var me := game.to_local(p.global_position)
	if game.have > 0 and game.ph != AlphaGo.Ph.OVER:
		if _goal < 0 or game.b[_goal] != GoRules.EMPTY or _goal_t <= 0.0:
			_goal = _choose()
			_goal_t = 3.0
	else:
		_goal = -1
	# Where it stands: a few metres off what it wants to play on, and not under the ring.
	var to := me
	if _goal >= 0:
		var at := AlphaGo.place(_goal)
		var off := me - at
		off.y = 0.0
		if off.length() > 9.0 or off.length() < 2.6:
			to = at + (off.normalized() if off.length() > 0.3 else Vector3.BACK) * 6.0
	var danger := game.target if game.ph == AlphaGo.Ph.CARRY or game.ph == AlphaGo.Ph.AIM or game.ph == AlphaGo.Ph.FALL else -1
	if danger >= 0:
		_seen_ph += delta
		var away := me - AlphaGo.place(danger)
		away.y = 0.0
		if _seen_ph > late and away.length() < 3.4:
			to = me + (away.normalized() if away.length() > 0.2 else Vector3.RIGHT) * 5.0
	else:
		_seen_ph = 0.0
	to.x = clampf(to.x, -21.0, 21.0)
	to.z = clampf(to.z, -20.0, 21.0)
	var go := to - me
	go.y = 0.0
	if go.length() > 0.8:
		_stuck = _stuck + delta if p.global_position.distance_to(_was) < 0.03 else 0.0
		if _stuck > 0.15:
			Input.action_press("jump")
			_side = Vector3.UP.cross(go.normalized()) * (1.0 if rng.randf() < 0.5 else -1.0)
	_was = p.global_position
	_side = _side.lerp(Vector3.ZERO, delta * 1.5)
	var v := p.global_basis.inverse() * (game.global_basis * (go.normalized() + _side).normalized()) if go.length() > 0.8 else Vector3.ZERO
	for k: Array in [["move_right", v.x], ["move_left", -v.x], ["move_back", v.z], ["move_forward", -v.z]]:
		_press(k[0], k[1] > 0.05, clampf(k[1], 0.0, 1.0))
	for w in game._waves: # over the wave
		var d := me - AlphaGo.place(w["from"])
		var along := maxf(absf(d.x), absf(d.z))
		if minf(absf(d.x), absf(d.z)) < 2.0 and along - float(w["d"]) < 4.6 and along > float(w["d"]):
			Input.action_press("jump")
	# What it looks at.
	var hand := game.hand
	var look := Vector3.ZERO
	var ready_goal := _goal >= 0 and Vector2(me.x - AlphaGo.place(_goal).x, me.z - AlphaGo.place(_goal).z).length() < 13.0
	var at_hand := false
	if ready_goal:
		look = game.to_global(AlphaGo.place(_goal))
	elif hands and hand.holds and _seen_ph > late:
		look = hand.global_position + Vector3.UP * (AlphaGo.HOLD + 1.2)
		at_hand = true
	else:
		_note("too far" if _goal >= 0 else "no stone", delta)
		return
	var cam: Camera3D = p.get("camera")
	var head: Node3D = p.get("head")
	var dir := look - cam.global_position
	var yaw := atan2(-dir.x, -dir.z)
	p.rotation.y = rotate_toward(p.rotation.y, yaw, delta * 6.0)
	head.rotation.x = clampf(rotate_toward(head.rotation.x, atan2(dir.y, Vector2(dir.x, dir.z).length()), delta * 5.0), -1.4, 1.4)
	var wm: Node = p.get("weapon_holder")
	if _gun_t <= 0.0:
		_gun_t = 2.0
		for i in range(wm.weapons.size() - 1, -1, -1):
			var w: Weapon = wm.weapons[i]
			if w.data.splash_radius == 0.0 and w.mag + w.reserve > 0 and w.data.range_m > 25.0 and not (w.data.range_falloff and w.data.opt_max < 14.0):
				if wm.current != w:
					wm._equip(i)
				break
	if absf(angle_difference(p.rotation.y, yaw)) > 0.05:
		_note("turning" if not at_hand else "turning to the hand", delta)
		return
	if at_hand:
		if fposmod(_t, 0.25) > 0.05:
			Input.action_press("fire")
	elif game._seen_from(p) == _goal:
		_note("aimed", delta)
		if fposmod(_t, 0.8) > 0.06: # held: some guns charge
			Input.action_press("fire")
	else:
		_note("looks elsewhere", delta)
