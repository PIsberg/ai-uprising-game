extends Node
## Plays a game against DeepBlue with the real keys: looks at the board as a player does,
## a moment late, goes to a square it can attack something from and shoots that. For
## tests/deep_blue_playtest and tests/museum_level_probe.

var board: DeepBlue
var p: CharacterBody3D
var late := 0.35      ## s from a sign on the board to what it does about it
var blind := false    ## does not look at the red squares nor at the next move
var goal := Vector2i(4, 1)
var target: ChessPiece
var rng := RandomNumberGenerator.new()

var _seen := {}
var _seen_t := 0.0
var _step := Vector3.ZERO
var _step_t := 0.0
var _think_t := 0.0
var _t := 0.0
var _gun_t := 0.0

func stop() -> void:
	set_physics_process(false)
	for a in ["fire", "jump", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)

func _exit_tree() -> void:
	stop()

func _physics_process(delta: float) -> void:
	if board.done or GameState.current_state != GameState.State.PLAYING:
		for a in ["fire", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
			Input.action_release(a)
		return
	_t += delta
	# What it knows of the next move is `late` s old.
	if board.plan.is_empty():
		_seen = {}
		_seen_t = 0.0
	else:
		_seen_t += delta
		if _seen_t >= late and not blind:
			_seen = board.plan
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = 0.2
		_choose()
	_walk()
	_shoot(delta)

func _choose() -> void:
	var here: Vector2i = board.at.get(p, DeepBlue.OFF)
	var form := board.form_of(p)
	var best := -INF
	var pick := goal
	target = null
	var next: Vector2i = _seen.get("to", DeepBlue.OFF)
	var busy: Vector2i = _seen.get("from", DeepBlue.OFF)
	for r in 8:
		for f in 8:
			var s := Vector2i(f, r)
			if board.men.has(s):
				continue
			var far := p.global_position.distance_to(board.to_global(DeepBlue.place(s)))
			var v := -far * 0.45 + (1.5 if s == goal else 0.0)
			if s == next:
				v -= 100.0
			elif not blind and board._red.has(s):
				v -= 3.0
			if form == DeepBlue.K.PAWN:
				v += r * 0.8 # on to the last rank
			var most := 0.0
			var what: ChessPiece = null
			for a in ChessRules.attacks(form, s, board.men, true):
				if not board.who.has(a):
					continue
				var m: ChessPiece = board.who[a]
				var w: float = [3.0, 6.0, 6.0, 7.0, 9.0, 11.0][m.kind] * (1.4 - 0.6 * m.hp.current_health / m.hp.max_health)
				if a == busy:
					w += 3.0
				if w > most:
					most = w
					what = m
			v += most
			if v > best:
				best = v
				pick = s
				if s == here:
					target = what
	if pick != here:
		target = null
		var most := -1.0
		for a: Vector2i in board.reach.get(p, []): # and shoots on the way
			if board.who.has(a) and ChessRules.VALUE[board.men[a]] > most:
				most = ChessRules.VALUE[board.men[a]]
				target = board.who[a]
	if pick != goal:
		_step = Vector3.ZERO
	goal = pick

func _walk() -> void:
	var to := board.to_global(DeepBlue.place(goal)) + _step
	var dir := to - p.global_position
	dir.y = 0.0
	for s: Vector2i in board.who: # round whoever stands in the way
		var off: Vector3 = (board.who[s] as Node3D).global_position - p.global_position
		off.y = 0.0
		var along := off.dot(dir.normalized())
		if along < 0.0 or along > minf(6.0, dir.length()):
			continue
		var side := off - dir.normalized() * along
		if side.length() < 2.7:
			var out := -side.normalized() if side.length() > 0.1 else dir.normalized().cross(Vector3.UP)
			dir = dir.normalized() * maxf(along, 0.4) + side + out * 3.0
			break
	var v := p.global_basis.inverse() * dir.normalized() if dir.length() > 0.5 else Vector3.ZERO
	for k: Array in [["move_right", v.x], ["move_left", -v.x], ["move_back", v.z], ["move_forward", -v.z]]:
		if k[1] > 0.05:
			Input.action_press(k[0], k[1])
		else:
			Input.action_release(k[0])
	if target == null and dir.length() > 3.0:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")

func _shoot(delta: float) -> void:
	_gun_t -= delta
	_step_t -= delta
	Input.action_release("fire")
	var cam: Camera3D = p.get("camera")
	var head: Node3D = p.get("head")
	var at := board.to_global(DeepBlue.place(goal)) + Vector3.UP * 1.4
	if is_instance_valid(target) and not target.fallen:
		at = target.global_position + Vector3.UP * ChessPiece.TALL[target.kind] * 0.6
	var off := at - cam.global_position
	if off.length() < 0.5:
		return
	var yaw := atan2(-off.x, -off.z)
	p.rotation.y = rotate_toward(p.rotation.y, yaw, delta * 7.0)
	head.rotation.x = clampf(rotate_toward(head.rotation.x, atan2(off.y, Vector2(off.x, off.z).length()), delta * 6.0), -1.3, 1.3)
	if not is_instance_valid(target) or target.fallen:
		return
	var wm: Node = p.get("weapon_holder")
	if _gun_t <= 0.0:
		_gun_t = 2.0
		for i in range(wm.weapons.size() - 1, -1, -1):
			var w: Weapon = wm.weapons[i]
			if w.data.splash_radius == 0.0 and w.mag + w.reserve > 0 and w.data.range_m > off.length() and not (w.data.range_falloff and w.data.opt_max < off.length() * 0.8):
				if wm.current != w:
					wm._equip(i)
				break
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, at, 1)
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider != target:
		if _step_t <= 0.0: # somebody is in the way: a step aside, on the same square
			_step_t = 0.6
			_step = Vector3(rng.randf_range(-1.9, 1.9), 0, rng.randf_range(-1.9, 1.9))
		return
	if absf(angle_difference(p.rotation.y, yaw)) < 0.05 and fposmod(_t, 0.25) > 0.05:
		Input.action_press("fire")
