extends Node
## Probe: Alt+Enter (GraphicsSettings._input, the ui_toggle_fullscreen action).
## (1) it flips windowed and back to the full-screen kind the player last used;
## (2) the Enter in it reaches no menu (the campaign map launches the selected
##     level on it, the armory and photo mode act on it); a bare Enter does;
## (3) holding the keys flips once; it works while the game is paused;
## (4) the settings menu's picker follows it; the engine's own shortcut is off.
##   godot --headless --path . --audio-driver Dummy res://tests/fullscreen_key_probe.tscn

var _fails := 0
var _checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])

func _done() -> void:
	print("%d checks, %d failed" % [_checks, _fails])
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(1 if _fails else 0)

var _presses := 0
var _accepts := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

## What the campaign map, the armory and photo mode listen to.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		_accepts += 1

func _enter(alt: bool, echo := false) -> void:
	var downs: Array = [true] if echo else [true, false]
	for down: bool in downs:
		var k := InputEventKey.new()
		k.keycode = KEY_ENTER
		k.physical_keycode = KEY_ENTER
		k.alt_pressed = alt
		k.pressed = down
		k.echo = echo
		Input.parse_input_event(k)
		Input.flush_buffered_events()
		await get_tree().process_frame

func _run() -> void:
	var was := GraphicsSettings.window_mode
	var wm := GraphicsSettings.WindowMode
	_check("the engine's own shortcut is off", not ProjectSettings.get_setting("display/window/size/enable_toggle_fullscreen_shortcut"))
	var b := Button.new()
	b.pressed.connect(func() -> void: _presses += 1)
	add_child(b)
	b.grab_focus()
	await get_tree().process_frame
	await _enter(false)
	_check("a bare Enter presses the focused button", _presses == 1, str(_presses))
	for full: int in [wm.FULLSCREEN, wm.BORDERLESS]:
		GraphicsSettings.set_window_mode(full)
		_presses = 0
		await _enter(true)
		_check("Alt+Enter leaves %s for a window" % GraphicsSettings.WINDOW_MODE_LABELS[full], GraphicsSettings.window_mode == wm.WINDOWED)
		await _enter(true)
		_check("and goes back to it", int(GraphicsSettings.window_mode) == full, str(GraphicsSettings.window_mode))
		_check("without pressing the focused button", _presses == 0, str(_presses))
	await _enter(true, true)
	_check("a held key does not flip again", GraphicsSettings.window_mode == wm.BORDERLESS)
	get_tree().paused = true
	await _enter(true)
	_check("it works in the pause menu", GraphicsSettings.window_mode == wm.WINDOWED)
	get_tree().paused = false
	b.queue_free()
	var menu: Node = load("res://scenes/ui/main_menu.tscn").instantiate()
	add_child(menu)
	for i in 6:
		await get_tree().process_frame
	var pick: OptionButton = null
	for o: OptionButton in menu.find_children("*", "OptionButton", true, false):
		if o.item_count == wm.size() and o.get_item_text(0) == tr(GraphicsSettings.WINDOW_MODE_LABELS[0]):
			pick = o
	_check("the menu has the picker", pick != null)
	if pick:
		await _enter(true)
		_check("the picker follows the key", pick.selected == int(GraphicsSettings.window_mode) and pick.selected != int(wm.WINDOWED), str(pick.selected))
	menu.queue_free()
	await get_tree().process_frame
	await _enter(true)
	_check("and the key still works with the menu gone", GraphicsSettings.window_mode == wm.WINDOWED)
	_accepts = 0
	await _enter(true)
	_check("no menu sees the Enter in it", _accepts == 0, str(_accepts))
	await _enter(false)
	_check("a bare Enter they do", _accepts == 1, str(_accepts))
	GraphicsSettings.set_window_mode(was)
	_done()
