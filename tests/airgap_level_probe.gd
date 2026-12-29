extends Node3D
## The Air Gap can be played from the note to the portal, by the real player on
## its own feet: walks, jumps and keys go in through Input, nothing teleports it
## between objectives. On the way:
##   - the password only counts once the note has been in view;
##   - walking over the caps types nothing, a jump does, a wrong key costs a letter;
##   - the mouse can be boarded, ridden and clicked, and only over GRANT;
##   - the drawer opens the PC, the key goes in, the outbox copies;
##   - the coffee covers the desk and the way out over what stands clear of it is
##     dry, inside the clock.
## Robots are taken off the desk as they appear (they are counted): the fight is
## not what this measures. The hand hunts all the way, except on the mouse, where
## the player shoots it off first; nobody dies of it here.
## Four minutes of play: it runs FAST times faster than the clock with ticks as long
## as ever (Engine.time_scale and the tick rate go up together).
##   godot --headless --path . --audio-driver Dummy res://tests/airgap_level_probe.tscn

const FAST := 6

var _fails: Array[String] = []
var _p: CharacterBody3D
var _set: DeskSet
var _robots := 0
var _wet := 0.0
var _knocked := false ## by the hand: the way back up is not the way out

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

## A leg the rest of the mission stands on: without it there is nothing to measure.
func _need(ok: bool, what: String) -> void:
	_check(ok, what)
	if not ok:
		_done()
		await get_tree().create_timer(1000.0).timeout

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _ready() -> void:
	Engine.physics_ticks_per_second = 60 * FAST
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = FAST
	await _frames(5)
	var def := LevelDefs.get_def("airgap")
	var lvl: Node = (load("res://scenes/levels/level_airgap.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(30)
	_p = GameState.primary_player() as CharacterBody3D
	(_p.get("hp") as Damageable).invulnerable = true
	_set = DeskSet.in_tree(get_tree())
	var kb := _set.keyboard
	var portal := lvl.find_children("*", "Portal", true, false)[0] as Portal
	var out_ok := [false]
	portal.completed.connect(func() -> void: out_ok[0] = true)

	print("-- the note")
	_check(not kb.note_read and _task_label("login").contains("password"), "at the spawn nobody has read the note (%s)" % _task_label("login"))
	_check(await _walk(Vector3(-54, 0, 27), 12.0), "walks towards the mug")
	_look(_set._note.global_position)
	await _frames(20)
	_check(kb.note_read and _task_label("login").contains(_set.password), "in view, it is read: %s" % _task_label("login"))

	print("-- the password")
	_check(await _walk(Vector3(-46, 0, 34), 8.0) and await _walk(Vector3(-24, 0, 27), 12.0) and await _walk(Vector3(-4, 0, 27), 12.0), "round the mug to the front of the keyboard")
	await _need(await _walk(Vector3(-4, 1.5, 17), 6.0) and _p.global_position.y > 1.3, "up the wrist rest onto the caps (y %.2f)" % _p.global_position.y)
	await _walk(kb.key_position("R"), 5.0)
	await _walk(kb.key_position("M"), 5.0)
	_check(kb.progress == 0, "walking over the caps types nothing")
	for i in kb.text.length():
		await _press(kb.text[i])
		if kb.progress != i + 1:
			_check(false, "%s types (progress %d of %d, at %s)" % [kb.text[i], kb.progress, i + 1, _p.global_position])
			break
	await _need(kb.progress == kb.text.length(), "a jump on each key types %s" % kb.text)
	_check(_robots >= 6, "and letters bring company (%d robots so far)" % _robots)
	_check(_set.night.phase == NightShift.Phase.ASLEEP, "the night shift sleeps through it")
	await _press("Q")
	_check(kb.progress == kb.text.length() - 1, "a wrong key costs a letter (%d left)" % kb.progress)
	await _press(kb.expected())
	await _press("ENTER")
	await _need(GameState.is_task_done("login"), "ENTER logs in")
	_check(_set.monitor.state == "dialog", "the dialog is up")
	_check(_set.night.phase != NightShift.Phase.ASLEEP, "and it wakes")

	print("-- the mouse")
	var m := _set.mouse
	_check(await _walk(Vector3(16.6, 1.5, 8.6), 14.0), "to the right end of the caps")
	_check(await _walk(Vector3(24, 0, 1), 8.0), "and down to the pad")
	var aboard := false
	m.live = false # or the landing on the way up can grant it, by luck
	for i in 8:
		if await _chase_nose():
			aboard = await _board()
			if aboard:
				break
	m.live = true
	await _need(aboard, "catches the mouse on foot and climbs over its nose")
	var spot := Vector3(-1.9, 0, -4.2)
	_burn_hand()
	await _on_mouse(spot, 6.0)
	_check(GiantMouse.on_left_button(m.to_local(_p.global_position)), "stands on the left button (%s)" % m.to_local(_p.global_position))
	await _settle()
	var stood := m.to_local(_p.global_position)
	var was := m.global_position
	var ran := 0.0
	for i in 120:
		_burn_hand() # or it sweeps the player off in the middle of this
		await get_tree().physics_frame
		ran += m.global_position.distance_to(was)
		was = m.global_position
	_check(ran > 3.0 and m.to_local(_p.global_position).distance_to(stood) < 0.6, "and rides it (%.1f m in 2 s, %.2f m off its spot)" % [ran, m.to_local(_p.global_position).distance_to(stood)])
	var before := _robots
	# The cursor is off the button where the mouse turns round, and there it can turn
	# out from under a jump: a landing beside the button is no click, so jump again.
	for go in 5:
		while absf(_set.monitor.cursor.x) < 14.0:
			await _on_mouse(spot, 0.1)
		before = _robots
		await _jump_on_mouse(spot)
		if m.misses > 0:
			break
	await _frames(150) # they pour in over a second
	_check(m.misses == 1 and not GameState.is_task_done("grant"), "a click off the button is a pop-up (%d)" % m.misses)
	_check(_robots > before, "with something in it")
	var clicked := false
	var tries := 0
	for i in 60 * 60:
		_burn_hand()
		await _on_mouse(spot, 0.02)
		# The feet come down 0.68 s after the key: jump if the cursor is over GRANT
		# then, and a little before and after.
		var over := _flat(_p.global_position, m.to_global(spot)) < 0.8
		for ahead: float in [0.5, 0.68, 0.9]:
			var to := GiantMouse.offset_at(m._t + ahead)
			var cur := Vector2(to.x / GiantMouse.REACH.x, -to.z / GiantMouse.REACH.y) * DeskMonitor.CURSOR_REACH
			over = over and absf(cur.x) < DeskMonitor.BUTTON.size.x * 0.5 and absf(cur.y) < DeskMonitor.BUTTON.size.y * 0.5
		if over:
			tries += 1
			await _tap_jump()
			await _land()
			await _frames(4)
			clicked = GameState.is_task_done("grant")
			if clicked:
				break
	await _need(clicked, "a click on GRANT is granted (jump %d)" % tries)
	_check(tries == 1, "the first one timed for it")

	print("-- the key")
	await _frames(110)
	_check(_set.bay_open and _set._tray.position.z > DeskSet.CASE.end.y + 12.0, "the drawer is out")
	var haul := lvl.find_children("*", "HaulPayload", true, false)[0] as HaulPayload
	for at: Vector3 in [Vector3(62, 0, 4), Vector3(62, 0, -20), Vector3(62, 0, -34)]:
		_check(await _walk(at, 20.0), "walks to %s" % at)
	await _frames(10)
	await _need(haul.carried, "shoulders the USB key")
	for at: Vector3 in [Vector3(62, 0, -18), Vector3(52, 0, -5), Vector3(24, 0, -13), Vector3(17, 0, -12.7), Vector3(3, 0, -12.7), Vector3(0, 0, -25)]:
		_check(await _walk(at, 25.0), "carries it to %s" % at)
		if not haul.carried and not haul.delivered:
			await _walk(haul.global_position, 6.0) # the hand knocked it loose
			await _walk(at, 12.0)
	await _frames(10)
	await _need(GameState.is_task_done("carry"), "it goes in")

	print("-- the copy")
	_check(_set.night.prey() == null, "the hand cannot find you in here")
	var t := 0.0
	while t < 60.0 and not GameState.is_task_done("copy"):
		if _p.global_position.distance_to(Vector3(0, 0, -25)) > 3.0:
			await _walk(Vector3(0, 0, -25), 2.0)
		await get_tree().physics_frame
		t += 1.0 / 60.0
	await _need(GameState.is_task_done("copy"), "the outbox copies in %.0f s" % t)
	_check(_set.monitor.state == "alarm" and _set._spilt, "the screen goes red and the mug goes over")

	print("-- the run")
	var start := GameState.game_time()
	_check(await _walk(Vector3(3.0, 0, -12.6), 8.0), "to the mouth of the bay")
	var way: Array[Vector3] = []
	# Not left to the walk: a lucky one gets over a gap with hardly a wet foot.
	var clear := true
	for i in DeskSet.STONES.size():
		var stone: Array = DeskSet.STONES[i]
		clear = clear and stone[0].y + stone[1].y * 0.5 > 1.0
		if i > 2: # the bricks; the keyboard lies between the first of them and the eraser
			clear = clear and _flat(stone[0], DeskSet.STONES[i - 1][0]) < 8.0
	_check(clear, "note, eraser and bricks stand clear of the coffee, each brick a jump from the last")
	for i in DeskSet.STONES.size():
		if i == 2: # over the keyboard's corner between the eraser and the bricks
			way.append(kb.key_position("O") * Vector3(1, 0, 1) + Vector3(0, 1.5, -1.0))
			way.append(Vector3(16.8, 1.5, 15.4))
		way.append(DeskSet.STONES[i][0] + Vector3(0, DeskSet.STONES[i][1].y * 0.5, 0))
	var slams := [0]
	var hits := [0]
	_set.night.slammed.connect(func(at: Vector3) -> void:
		slams[0] += 1
		if _flat(at, _p.global_position) < NightShift.HIT_R:
			hits[0] += 1
			_knocked = true
			_burn_hand.call_deferred()) # hit once, anybody shoots it off before going on
	var again := 0
	var first := 0.0 # wet by the first stone: the coffee is on its way while it starts
	for top in way:
		for go in 4: # knocked off by the hand, it climbs back
			var hit_so_far: int = hits[0]
			# A hit as it lands throws it off a moment later: then it is not there yet.
			if await _hop(top) and hits[0] == hit_so_far:
				_knocked = false
				if top == way[0]:
					first = _wet
				break
			again += 1 # by itself: what it is wet for then counts
			if go == 3:
				_check(false, "gets onto %s (is at %s)" % [top, _p.global_position])
	# This one looks at its feet and not at the ring: night_shift_probe has the dodging.
	_check(hits[0] <= 2, "the hand does not stop who keeps moving: %d of %d slams hit, %d hops taken again" % [hits[0], slams[0], again])
	# The measure itself, on the last brick: a moment in the coffee has to show.
	var dry_at := _p.global_position
	var wet_so_far := _wet
	_p.global_position = Vector3(50, 0.1, 20)
	await _frames(20)
	_check(_wet > wet_so_far + 0.1, "standing in the coffee does count as wet (%.1f s)" % (_wet - wet_so_far))
	_wet = wet_so_far
	_p.global_position = dry_at
	await _frames(10)
	await _hop(Vector3(62.5, 0, 30.4))
	_check(await _walk(Vector3(70, 0, 30), 6.0), "and the far corner is dry")
	var took := GameState.game_time() - start
	_check(took < 60.0 * 0.7, "in %.1f s of the 60" % took)
	_check(_wet < 1.0 and _wet - first < 0.3, "in the coffee for %.2f s of it, %.2f past the note: note, eraser, keys and bricks are one dry way out" % [_wet, _wet - first])
	for i in 240:
		await get_tree().physics_frame
		if GameState.all_tasks_done() and not portal._locked:
			break
	_check(GameState.all_tasks_done(), "every task is done: left %s" % [GameState.incomplete_task_labels()])
	for go in 6: # the hand can still knock you back from it
		await _walk(def["exit"], 4.0)
		for i in 60:
			await get_tree().physics_frame
			if out_ok[0]:
				break
		if out_ok[0]:
			break
		print("  not out yet, at %s" % _p.global_position)
	_check(out_ok[0], "the portal takes you out")

	_done()

func _task_label(id: String) -> String:
	for t in GameState.level_tasks:
		if t["id"] == id:
			return String(t["label"])
	return ""

# ---------- its feet ----------

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _physics_process(delta: float) -> void:
	Engine.time_scale = FAST # a hit-stop hands back 1.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if not e.has_meta("counted"):
			e.set_meta("counted", true)
			_robots += 1
			e.queue_free()
	if not _knocked and _p and _set and _set._spilt and _p.is_on_floor() and _p.global_position.y < 0.5:
		for bed in get_tree().get_nodes_in_group("hazard"):
			if bed is LavaHazard and (bed as Area3D).overlaps_body(_p):
				_wet += delta

func _look(at: Vector3) -> void:
	var to := at - (_p.get("camera") as Camera3D).global_position
	_p.rotation.y = atan2(-to.x, -to.z)
	(_p.get("head") as Node3D).rotation.x = atan2(to.y, Vector2(to.x, to.z).length())

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _aim(at: Vector3) -> void:
	_p.rotation.y = atan2(-(at.x - _p.global_position.x), -(at.z - _p.global_position.z))

## On foot, straight at it. True once there.
func _walk(to: Vector3, limit: float) -> bool:
	var t := 0.0
	while t < limit:
		# Let go in time to stop there: friction is 14 m/s2.
		var v := Vector2(_p.velocity.x, _p.velocity.z).length()
		var d := _flat(_p.global_position, to)
		if d < 0.45 and v < 0.6:
			break
		_aim(to)
		if d > 0.3 + v * v / 28.0:
			_forward()
		else:
			Input.action_release("move_forward")
		await get_tree().physics_frame
		t += 1.0 / 60.0
	Input.action_release("move_forward")
	await _frames(4)
	return _flat(_p.global_position, to) < 0.8

## The key, held. The dash's double tap is read off the wall clock, which stands
## nearly still at --fixed-fps: without this every second press would be one.
func _forward() -> void:
	_p.set("_dtap_act", "")
	Input.action_press("move_forward")

func _tap_jump() -> void:
	Input.action_press("jump")
	await _frames(3)
	Input.action_release("jump")

func _land() -> void:
	for i in 180:
		await get_tree().physics_frame
		if _p.is_on_floor():
			return

func _press(label: String) -> void:
	await _walk(_set.keyboard.key_position(label), 8.0)
	await _tap_jump()
	await _land()
	await _frames(14)

## Run to the edge of what it stands on, jump, and come down on `to`: in the air it
## lets go as soon as what speed it has will carry it there.
func _hop(to: Vector3) -> bool:
	var t := 0.0
	var far := _flat(_p.global_position, to) > 6.5
	var jumped := false
	var flew := false
	var y := _p.global_position.y
	while t < 6.0:
		_aim(to)
		var d := _flat(_p.global_position, to)
		var v := Vector2(_p.velocity.x, _p.velocity.z).length()
		var on := _p.is_on_floor()
		flew = flew or (jumped and not on)
		if flew and on:
			break
		# Walked there, with nothing to jump over. Without this it paced round the spot until the
		# time was up, and now and then off the keyboard's edge into the coffee, for 6 s of it.
		if on and not jumped and d < 0.8 and absf(_p.global_position.y - to.y) < 0.5:
			break
		var go := true
		if on and not jumped:
			if far:
				Input.action_press("sprint")
			var fwd := -_p.global_basis.z
			var space := get_world_3d().direct_space_state
			var ahead := _p.global_position + fwd * 0.6 + Vector3.UP * 0.4
			var gone := space.intersect_ray(PhysicsRayQueryParameters3D.create(ahead, ahead + Vector3.DOWN * 0.9, 1)).is_empty()
			var foot := _p.global_position + Vector3.UP * 0.5
			var wall := not space.intersect_ray(PhysicsRayQueryParameters3D.create(foot, foot + fwd * 1.6, 1)).is_empty()
			if gone or (to.y > y + 0.4 and wall):
				jumped = true
				_tap_jump()
		else:
			var left := (_p.velocity.y + sqrt(maxf(0.0, _p.velocity.y * _p.velocity.y + 48.0 * (_p.global_position.y - to.y)))) / 24.0
			go = v * left < d
		if go:
			_forward()
		else:
			Input.action_release("move_forward")
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not on:
			Input.action_release("sprint")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await _frames(6)
	return _flat(_p.global_position, to) < 4.3 and absf(_p.global_position.y - to.y) < 0.5

## Keep pace in front of the mouse's nose. True once close enough to jump.
func _chase_nose() -> bool:
	var m := _set.mouse
	for i in 60 * 14:
		var at := m.to_global(Vector3(1.8, 0, -8.4)) + (m.position - m.home).normalized() * 0.2
		_aim(at)
		if _flat(_p.global_position, at) > 0.5:
			_forward()
		else:
			Input.action_release("move_forward")
			if _p.is_on_floor():
				return true
		await get_tree().physics_frame
	Input.action_release("move_forward")
	return false

## What a rifle does to the hand in a few seconds, in one: it stays away for
## STUNG s, as long as the cursor takes to come round to GRANT again.
func _burn_hand() -> void:
	if not _set.night.hp.invulnerable:
		_set.night.hp.apply_damage(_set.night.hp.max_health + 1.0, _p)

func _board() -> bool:
	var m := _set.mouse
	_forward()
	_tap_jump()
	for i in 70:
		_aim(m.to_global(Vector3(1.8, 0, -2.0)))
		await get_tree().physics_frame
		if i > 10 and _p.is_on_floor() and m.to_local(_p.global_position).z > -5.0:
			break
	Input.action_release("move_forward")
	await _frames(5)
	var l := m.to_local(_p.global_position)
	return l.y > 1.0 and absf(l.x) < 4.2 and _p.is_on_floor()

## Walk about on the moving shell to a local spot, and stay there for `hold` s.
func _on_mouse(spot: Vector3, hold: float) -> void:
	var m := _set.mouse
	var t := 0.0
	while t < hold:
		var at := m.to_global(spot)
		if _flat(_p.global_position, at) > 0.35:
			_aim(at)
			_forward()
		else:
			Input.action_release("move_forward")
			if hold < 1.0:
				break
			elif t > 1.0:
				break
		await get_tree().physics_frame
		t += 1.0 / 60.0
	Input.action_release("move_forward")
	await get_tree().physics_frame

## Until its own speed is spent: friction takes 0.4 s of a walk.
func _settle() -> void:
	for i in 60:
		if Vector2(_p.velocity.x, _p.velocity.z).length() < 0.2:
			return
		await get_tree().physics_frame

func _jump_on_mouse(spot: Vector3) -> void:
	await _on_mouse(spot, 0.3)
	await _settle()
	await _tap_jump()
	for i in 90:
		await get_tree().physics_frame
		if _p.is_on_floor():
			break
	await _frames(4)
