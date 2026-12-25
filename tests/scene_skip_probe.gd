extends Node
## Probe: what ends a cutscene, and what leaving the window does (#582).
## (1) Alt, Alt+Enter, Alt+Tab, Shift, Win+Shift+S, the volume and Print keys and
##     the mouse wheel leave the comic intro, the briefing, the cutscene player,
##     the victory transmission and the credits running; Space, a click and a pad
##     button end each;
## (2) the click that brings the window back does not end it, a later click does;
## (3) while the player is in another window the scenes wait;
## (4) a level pauses when its window is left, stays paused on the way back, and
##     one that finishes loading behind another window starts paused.
##   godot --headless --path . --audio-driver Dummy res://tests/scene_skip_probe.tscn

var _fails := 0
var _checks := 0
var _held := {} ## the scenes, kept so their scripts outlive an instance freed mid-await

func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])

func _done() -> void:
	print("%d checks, %d failed" % [_checks, _fails])
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(1 if _fails else 0)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _key(code: Key, mods := "") -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.alt_pressed = "alt" in mods
	k.ctrl_pressed = "ctrl" in mods
	k.meta_pressed = "meta" in mods
	k.shift_pressed = "shift" in mods
	k.pressed = true
	return k

func _mouse(btn: MouseButton) -> InputEventMouseButton:
	var m := InputEventMouseButton.new()
	m.button_index = btn
	m.pressed = true
	return m

func _pad() -> InputEventJoypadButton:
	var b := InputEventJoypadButton.new()
	b.button_index = JOY_BUTTON_A
	b.pressed = true
	return b

## Press and let go, through the engine's own input path.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var up: InputEvent = e.duplicate()
	up.set("pressed", false)
	Input.parse_input_event(up)
	Input.flush_buffered_events()

func _focus(on: bool) -> void:
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN if on else NOTIFICATION_APPLICATION_FOCUS_OUT)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _open(id: String) -> Node:
	var n: Node
	if id == "transmission":
		n = VictoryTransmission.new()
	else:
		if not _held.has(id):
			_held[id] = load(SCENES[id])
		n = (_held[id] as PackedScene).instantiate()
	add_child(n)
	await _frames(3)
	if id == "transmission":
		n.set("_phase", 3) # its "press any key" beat
	elif id == "credits":
		n.set("_t", 2.0) # past its opening grace
	return n

const SCENES := {
	"comic intro": "res://scenes/cutscene/comic_intro.tscn",
	"briefing": "res://scenes/cutscene/level_comic_briefing.tscn",
	"cutscene player": "res://scenes/cutscene/intro_cutscene.tscn",
	"credits": "res://scenes/ui/credits.tscn",
}
const ALL := ["comic intro", "briefing", "cutscene player", "transmission", "credits"]

func _ended(id: String, n: Node) -> bool:
	match id:
		"cutscene player": return n.get("_skipped")
		"transmission": return n.get("_phase") == 4
		_: return n.get("_done")

## Where the scene's own clock is, for the ones that keep it in a member.
func _clock(id: String, n: Node) -> float:
	match id:
		"cutscene player": return n.get("_shot_time")
		"transmission": return n.get("_pt")
		"credits": return n.get("_t")
	return 0.0

func _run() -> void:
	# The credits change the scene when they end: give them one to change that is not this probe.
	var stand_in := Node.new()
	get_tree().root.add_child(stand_in)
	get_tree().current_scene = stand_in
	GameState.current_level_path = GameState.CAMPAIGN[0]
	var stays := {
		"Alt": _key(KEY_ALT, "alt"), "Alt+Tab": _key(KEY_TAB, "alt"), "Alt+Enter": _key(KEY_ENTER, "alt"),
		"Shift": _key(KEY_SHIFT, "shift"), "Ctrl": _key(KEY_CTRL, "ctrl"), "Win+Shift+S": _key(KEY_S, "meta shift"),
		"Print": _key(KEY_PRINT), "volume up": _key(KEY_VOLUMEUP), "the mouse wheel": _mouse(MOUSE_BUTTON_WHEEL_DOWN),
	}
	var ends := {"Space": _key(KEY_SPACE), "Shift+A": _key(KEY_A, "shift"), "a click": _mouse(MOUSE_BUTTON_LEFT), "a pad's A": _pad()}
	var mode := GraphicsSettings.window_mode
	for id: String in ALL:
		var n := await _open(id)
		var wrong: PackedStringArray = []
		for what: String in stays:
			_send(stays[what])
			if _ended(id, n):
				wrong.append(what)
				n.free()
				n = await _open(id)
		_check("%s: runs on through %d presses that are not for it" % [id, stays.size()], wrong.is_empty(), "ended by " + ", ".join(wrong) if wrong else "")
		_focus(false)
		await _frames(2)
		var at := _clock(id, n)
		await _wait(0.4)
		if id in ["cutscene player", "transmission", "credits"]:
			_check("%s: waits while the player is in another window" % id, is_equal_approx(_clock(id, n), at), "%.2f -> %.2f" % [at, _clock(id, n)])
		_focus(true)
		_send(_mouse(MOUSE_BUTTON_LEFT))
		_check("%s: the click that brings the window back does not end it" % id, not _ended(id, n))
		await _wait(0.5)
		if id == "transmission" and not _ended(id, n):
			n.set("_phase", 3)
		if id in ["cutscene player", "credits"]:
			_check("%s: goes on once the window is back" % id, _clock(id, n) > at or _ended(id, n))
		n.free()
		for what: String in ends:
			n = await _open(id)
			if id == "credits":
				# Ending is a scene change: one press is enough, with the last of them.
				if what != "Space":
					n.free()
					continue
			_send(ends[what])
			_check("%s: %s ends it" % [id, what], _ended(id, n))
			n.free()
	if GraphicsSettings.window_mode != mode:
		GraphicsSettings.set_window_mode(mode)
	await _holds()
	await _level_pauses()
	_done()

## The two scenes whose clock is a local: they end by themselves, so run them
## fast behind another window and see that they do not.
func _holds() -> void:
	var intro := await _open("comic intro")
	var over := [false]
	_focus(false)
	(func() -> void:
		await intro.call("_wait", 0.3)
		over[0] = true).call()
	await _wait(0.8)
	_check("comic intro: a panel waits for the player", not over[0])
	_focus(true)
	await _wait(0.6)
	_check("comic intro: and the next comes when they are back", over[0])
	intro.free()
	var brief := await _open("briefing")
	_focus(false)
	Engine.time_scale = 8.0
	await _wait(1.5) # 12 s of its clock, it holds for 5.2
	_check("briefing: does not start the level behind another window", not brief.get("_done"))
	_focus(true)
	for i in 80: # 0.7 s of ours at that speed, more when the machine is busy
		if brief.get("_done"):
			break
		await _wait(0.1)
	Engine.time_scale = 1.0
	_check("briefing: starts it once the player has had their 5.2 s", brief.get("_done"))
	brief.free()

func _hud() -> Control:
	var h: Control = load("res://scenes/ui/hud.tscn").instantiate()
	h.set("pause_when_left", true) # off in a run a tool drives, such as this one
	add_child(h)
	return h

func _level_pauses() -> void:
	var st := GameState.State
	GameState.set_state(st.PLAYING)
	var plain: Control = load("res://scenes/ui/hud.tscn").instantiate()
	add_child(plain)
	await _frames(2)
	_focus(false)
	await _frames(2)
	_check("a run started from tests/ or tools/ plays on unattended", GameState.current_state == st.PLAYING)
	_focus(true)
	plain.free()
	var hud := _hud()
	await _frames(2)
	_check("a level with the window in front plays", GameState.current_state == st.PLAYING and not get_tree().paused)
	_focus(false)
	await _frames(2)
	_check("leaving the window pauses it", GameState.current_state == st.PAUSED and get_tree().paused)
	_check("with the pause menu up", (hud.get("pause_menu") as Control).visible)
	_focus(true)
	await _frames(2)
	_check("coming back does not resume it", GameState.current_state == st.PAUSED)
	GameState.set_state(st.GAME_OVER)
	_focus(false)
	await _frames(2)
	_check("the game-over screen stays what it is", GameState.current_state == st.GAME_OVER)
	_focus(true)
	GameState.set_state(st.PLAYING)
	get_tree().paused = true # the opening broadcast holds the tree and plays on it
	_focus(false)
	await _frames(2)
	_check("the opening broadcast's own pause is left alone", GameState.current_state == st.PLAYING)
	hud.free()
	get_tree().paused = false
	hud = _hud() # still away
	await _frames(3)
	_check("a level that loads behind another window starts paused", GameState.current_state == st.PAUSED)
	_focus(true)
	hud.free()
	GameState.set_state(st.MENU)
	GameState.intro_played = false
	var cast: Node = load("res://scenes/ui/broadcast_intro.tscn").instantiate()
	add_child(cast)
	await _frames(2)
	_focus(false)
	var at: float = cast.get("_pt")
	await _wait(0.4)
	_check("the opening broadcast waits too", is_equal_approx(cast.get("_pt"), at), "%.2f -> %.2f" % [at, cast.get("_pt")])
	_focus(true)
	cast.free()
	get_tree().paused = false
