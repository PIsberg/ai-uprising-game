extends Node
## Plays floor 42 with the real keys (imitation_level_probe, imitation_playtest). `style`:
## "careful" keeps to the yellow line and leaves it only when nobody looks, "plain" keeps to
## the line and never waits, "hasty" sprints straight at everything. In the meeting: "obeys"
## does what SYSTEM says, "copies" what the room does, `lag` s after it, "idle" nothing,
## "gullible" whatever anybody says.

signal finished

var hall: OfficeHall
var mask: Masquerade
var p: CharacterBody3D
var style := "careful"
var meeting := "obeys"
var lag := 0.3
var think := 1.6          ## s it takes over a question
var clock := 0.0
var worst := 0.0          ## the highest it has been read
var waits := 0.0          ## s spent waiting for somebody to look away
var note := ""

const TURN := 2.6         ## rad/s

func _ready() -> void:
	mask = hall.mask

func _physics_process(delta: float) -> void:
	clock += delta
	if mask.on:
		worst = maxf(worst, mask.human)

func _exit_tree() -> void:
	release()

func release() -> void:
	for a: String in ["move_forward", "move_left", "move_right", "sprint", "crouch", "jump"]:
		Input.action_release(a)

func _tick() -> void:
	await get_tree().physics_frame

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func face(to: Vector3, delta: float) -> bool:
	var d := to - p.global_position
	var want := atan2(-d.x, -d.z)
	var off := angle_difference(p.rotation.y, want)
	if style == "hasty":
		p.rotation.y = want
		return true
	p.rotation.y += clampf(off, -TURN * delta, TURN * delta)
	return absf(off) < 0.25

## A colleague on the line ahead goes first.
func _blocked() -> bool:
	if style == "hasty":
		return false
	for c in mask.crew:
		if not c.calm or not is_instance_valid(c.e):
			continue
		var to := c.e.global_position - p.global_position
		to.y = 0.0
		if to.length() < 2.6 and (-p.global_basis.z).dot(to.normalized()) > 0.6:
			return true
	return false

func walk(to: Vector3, near := 0.5, limit := 40.0) -> bool:
	var t := 0.0
	var dt := 1.0 / 60.0
	p.set("_dtap_act", "")
	while t < limit and _flat(p.global_position, to) > near:
		if not mask.on and mask.lost > 0:
			release()
			return false
		p.set("_dtap_act", "")
		var ready := face(to, dt)
		if ready and not _blocked():
			Input.action_press("move_forward")
			if style == "hasty":
				Input.action_press("sprint")
		else:
			Input.action_release("move_forward")
		await _tick()
		t += dt
	Input.action_release("move_forward")
	Input.action_release("sprint")
	if _flat(p.global_position, to) > near:
		note = "stuck at %s on the way to %s" % [p.global_position, to]
		for c in mask.crew:
			if c.calm and is_instance_valid(c.e) and _flat(c.e.global_position, p.global_position) < 4.0:
				note += ", by a colleague at %s going %d of %s (stuck %.1f)" % [c.e.global_position, c.leg, c.way, c.stuck]
	return _flat(p.global_position, to) <= near

func pause(s: float) -> void:
	var t := 0.0
	while t < s:
		await _tick()
		t += 1.0 / 60.0

## Would anybody see who stood there?
func _open(at: Vector3) -> bool:
	for c in mask.crew:
		if not c.calm or c.room != "office" or not is_instance_valid(c.e):
			continue
		var to := at - c.e.global_position
		to.y = 0.0
		if to.length() > Masquerade.SEES + 2.0:
			continue
		if absf(angle_difference(Masquerade._facing(c.e), atan2(to.x, to.z))) > Masquerade.HALF + 0.25:
			continue
		var a := Vector3(c.e.global_position.x, Masquerade.EYE, c.e.global_position.z)
		if p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, a + to, 1)).is_empty():
			return true
	return false

## Whoever sits next to it has only just looked round.
func _just_looked(at: Vector3) -> bool:
	for c in mask.crew:
		if c.calm and c.job == Masquerade.Job.DESK and is_instance_valid(c.e) and _flat(c.e.global_position, at) < 6.0:
			if fmod(c.t, c.every + Masquerade.SWIVEL) > 1.0:
				return false
	return true

func reception() -> bool:
	if not mask.on and not await walk(mask.boxes[0], 1.2):
		return false
	for r in hall.rows:
		if not await walk(Vector3(0, 0, r.position.z + 3.6), 0.7):
			return false
		var t := 0.0
		while not r.open and t < 60.0:
			var q := r.q
			await pause(think * randf_range(0.7, 1.6))
			if q != r.q or q.is_empty():
				t += think
				continue
			var lane: float = Turnstile.LANES[q["right"]]
			if not await walk(Vector3(lane, 0, r.position.z + 2.0), 0.4) or not await walk(Vector3(lane, 0, r.position.z + 0.7), 0.3, 3.0):
				if not mask.on:
					return false
			t += 3.0
			await pause(0.2)
		if not r.open:
			note = "no way through row %s" % r.name
			return false
		if not await walk(Vector3(p.global_position.x, 0, r.position.z - 1.8), 0.6):
			return false
	return await walk(Vector3(0, 0, 47.4), 0.7)

## Off the line at `from`, take what lies at `at`, and back.
func fetch(from: Vector3, at: Vector3) -> bool:
	if not await walk(from):
		return false
	if style == "careful":
		var t := 0.0
		while (_open(at) or _open(from.lerp(at, 0.5)) or _open(from.lerp(at, 0.8)) or not _just_looked(at)) and t < 60.0:
			await _tick()
			t += 1.0 / 60.0
		waits += t
	var had := hall.pages.size()
	if not await walk(at):
		return false
	await pause(OfficeHall.READ + 0.1)
	if hall.pages.size() != had - 1:
		note = "no page at %s" % at
		return false
	return await walk(from)

func office() -> bool:
	if not await walk(Vector3(0, 0, 44)):
		return false
	if not await fetch(Vector3(11.3, 0, 44), Vector3(11.3, 0, 38.8)):
		return false
	if not await walk(Vector3(0, 0, 44)):
		return false
	if not await fetch(Vector3(0, 0, 32.6), Vector3(-5.8, 0, 32.8)):
		return false
	if not await walk(Vector3(0, 0, 25)):
		return false
	if not await fetch(Vector3(-11.3, 0, 25), Vector3(-11.3, 0, 19.8)):
		return false
	if not await walk(Vector3(0, 0, 25)):
		return false
	return await walk(Vector3(0, 0, 3.4), 0.7)

func all_hands() -> bool:
	var h := hall.hands
	if not await walk(Vector3(0, 0, -3.0), 0.6) or not await walk(h.places[1], 0.5):
		return false
	h.said.connect(_do)
	while not h.done and mask.on:
		face(Vector3(p.global_position.x, 0, -40), 1.0 / 60.0)
		await _tick()
	h.said.disconnect(_do)
	return h.done

func _do(c: Dictionary) -> void:
	var real: bool = c["real"]
	var what: int = c["do"]
	if meeting == "idle" or what == AllHands.Do.NOTHING or (not real and meeting != "gullible"):
		return
	var h := hall.hands
	var at := h.gong + (lag if meeting == "copies" else -0.1)
	while h.t < at and h.on and h._state > 0:
		await _tick()
	match what:
		AllHands.Do.SIT:
			Input.action_press("crouch")
			await pause(0.25)
			Input.action_release("crouch")
		AllHands.Do.JUMP:
			Input.action_press("jump")
			await pause(0.1)
			Input.action_release("jump")
		_:
			var key := "move_left" if what == AllHands.Do.LEFT else "move_right"
			var to := p.global_position.x + (-1.0 if what == AllHands.Do.LEFT else 1.0) * AllHands.ROOM
			p.set("_dtap_act", "")
			Input.action_press(key)
			var t := 0.0
			while absf(p.global_position.x - to) > 0.45 and t < 1.2:
				await _tick()
				t += 1.0 / 60.0
			Input.action_release(key)

func play() -> bool:
	var ok: bool = await reception() and await office() and await all_hands()
	finished.emit()
	return ok
