extends Node3D
## The keyboard and the mouse of The Air Gap, a rule at a time (the whole mission
## is tests/airgap_level_probe). The keyboard: every letter of every password is
## on it, a hard landing presses the key under the feet and a step does not, a
## key without a letter is no typo, a typo takes one letter and calls its squad
## once per TYPO_COOLDOWN, ENTER counts only on a whole password, the next key
## lights itself after hint_after() s, sooner on EASY. The mouse: the cursor goes
## where it goes, GRANT is under it long enough to be jumped for on every pass,
## and only a click there counts.
##   godot --headless --path . --audio-driver Dummy res://tests/desk_controls_probe.tscn

var _fails: Array[String] = []

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails.append(what)

## A player as far as the props go: a body that falls and lands when told to.
class Feet extends CharacterBody3D:
	func shake(_a: float) -> void:
		pass

func _ready() -> void:
	await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)
	GameState.reset_tasks()
	var was := GameState.difficulty
	await _keyboard()
	await _mouse()
	GameState.difficulty = was
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _keyboard() -> void:
	print("-- the keyboard")
	var kb := GiantKeyboard.new()
	add_child(kb)
	kb.build(self)
	for pw: String in LevelDefs.get_def("airgap")["desk"]["passwords"]:
		var there := true
		for c in pw:
			there = there and not kb.key_at(kb.key_position(c).x, kb.key_position(c).z).is_empty() \
				and kb.key_at(kb.key_position(c).x, kb.key_position(c).z)["label"] == c
		_check(there and pw.length() == 8, "%s can be typed" % pw)
	GameState.register_task("login", "x")
	var squads := [0]
	kb.typo_squad = func() -> void: squads[0] += 1
	kb.arm("ab", "login")
	_check(kb.text == "AB" and kb.expected() == "A", "it asks for the first letter")
	_land(kb, "A", 2.0)
	_check(kb.progress == 0, "a step onto a key is no press")
	kb.read_note()
	_land(kb, "A", 7.5)
	_check(kb.progress == 1, "a jump on it is")
	_land(kb, "SHIFT", 7.5)
	_check(kb.progress == 1 and squads[0] == 0, "SHIFT types nothing and costs nothing")
	_land(kb, "ENTER", 7.5)
	_check(not GameState.is_task_done("login") and kb.progress == 0 and squads[0] == 1, "ENTER on half a password is a typo, with company")
	_land(kb, "A", 7.5)
	_land(kb, "Q", 7.5)
	_check(kb.progress == 0 and squads[0] == 1, "a second one straight after costs its letter and calls nobody")
	kb._typo_cd = 0.0
	_land(kb, "Q", 7.5)
	_check(kb.progress == 0 and squads[0] == 2, "with nothing typed there is nothing to lose")
	for d in 3:
		GameState.difficulty = d
		kb._unhint()
		kb._since = 0.0
		var t := 0.0
		while kb._hinted < 0 and t < 30.0:
			kb._physics_process(0.1)
			t += 0.1
		_check(absf(t - GiantKeyboard.hint_after()) < 0.25, "difficulty %d lights the next key after %.1f s" % [d, t])
	_check(kb._marker.position.x == kb.key_position("A").x, "and the waypoint stands on it")
	GameState.difficulty = 1
	_land(kb, "A", 7.5)
	_check(kb._hinted < 0, "the light goes out with the letter")
	_land(kb, "B", 7.5)
	_land(kb, "ENTER", 7.5)
	_check(GameState.is_task_done("login") and not kb.live, "A, B, ENTER signs in")
	_land(kb, "Q", 7.5)
	_check(squads[0] == 2, "after that it is a keyboard again")
	kb.queue_free()
	await get_tree().process_frame

## One landing on a key at `fall` m/s, straight into the board's own tracking.
func _land(kb: GiantKeyboard, label: String, fall: float) -> void:
	var f := Feet.new()
	add_child(f)
	f.global_position = kb.key_position(label)
	kb._air[f.get_instance_id()] = fall
	kb._touch(f)
	f.free()

func _mouse() -> void:
	print("-- the mouse")
	var mon := DeskMonitor.new()
	add_child(mon)
	var m := GiantMouse.new()
	add_child(m)
	m.build()
	m.monitor = mon
	mon.show_state("dialog")
	GameState.register_task("grant", "x")
	m.arm("grant")
	# Two whole eights at 60 Hz: how long is GRANT under the cursor, how often?
	var passes: Array[float] = []
	var over := 0.0
	var gap := 0.0
	var worst := 0.0
	var turn := TAU / GiantMouse.RATE
	for i in int(turn * 2.0 * 60.0):
		m._physics_process(1.0 / 60.0)
		if mon.cursor_on_button():
			over += 1.0 / 60.0
			worst = maxf(worst, gap)
			gap = 0.0
		else:
			gap += 1.0 / 60.0
			if over > 0.0:
				passes.append(over)
				over = 0.0
	if passes.is_empty():
		_check(false, "the cursor crosses GRANT")
		return
	var shortest: float = passes.min()
	_check(shortest > 1.0, "GRANT is under the cursor for %.1f s at least, longer than a jump (0.63 s)" % shortest)
	_check(worst < 18.0, "and comes round again within %.1f s" % worst)
	_check(absf(mon.cursor.x - DeskMonitor.BUTTON.get_center().x - m.pad_uv().x * DeskMonitor.CURSOR_REACH.x) < 0.01, "the cursor is where the mouse is")
	var ads := [0]
	m.misclick_squad = func() -> void: ads[0] += 1
	while mon.cursor_on_button():
		m._physics_process(1.0 / 60.0)
	m.click()
	_check(m.misses == 1 and ads[0] == 1 and not GameState.is_task_done("grant"), "a click beside it opens an advertisement")
	while not mon.cursor_on_button():
		m._physics_process(1.0 / 60.0)
	_check(GiantMouse.on_left_button(Vector3(-1.9, 2.4, -4.2)) and not GiantMouse.on_left_button(Vector3(1.9, 2.4, -4.2)), "the left button is the left one")
	m.click()
	_check(GameState.is_task_done("grant") and mon.state == "copy", "a click on it is granted")
	m.click()
	_check(m.misses == 1, "and later clicks are only clicks")
