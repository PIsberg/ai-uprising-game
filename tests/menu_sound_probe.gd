extends Node
## Probe: the menu sounds in the default theme (AudioBus._setup_theme_sounds).
## (1) every button, slider and list type resolves its hover, press and locked
##     sounds, on the bus the SFX slider scales;
## (2) pressing a button plays the press sound, a disabled one the locked sound,
##     and pointing at one the hover sound (heard on the bus);
## (3) every button of the main menu, the campaign map and the codices has them,
##     through whatever theme the scene sets;
## (4) the ticks are quiet: hover under press under -12 dB.
##   godot --headless --path . --audio-driver Dummy res://tests/menu_sound_probe.tscn

## A click of one level, so the peak on the bus says which sound was played.
func _tone(level: float) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 44100
	var d := PackedByteArray()
	d.resize(4410)
	for i in 2205:
		d.encode_s16(i * 2, int(level * 32767.0) * (1 if i % 40 < 20 else -1))
	w.data = d
	return w

var _cap: AudioEffectCapture

## The loudest sample on the SFX bus since the last call.
func _heard() -> float:
	await get_tree().create_timer(0.25).timeout
	var top := 0.0
	for f in _cap.get_buffer(_cap.get_frames_available()):
		top = maxf(top, absf(f.x))
	return top

var _fails := 0
var _pressed := 0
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

func _ready() -> void:
	_run.call_deferred()

func _peak_db(s: AudioStream) -> float:
	var w := s as AudioStreamWAV
	if w == null:
		return 0.0
	var top := 0
	var data := w.data
	for i in range(0, data.size() - 1, 2):
		top = maxi(top, absi(data.decode_s16(i)))
	return linear_to_db(maxf(top, 1) / 32768.0)

func _run() -> void:
	for i in 3:
		await get_tree().process_frame
	_check("the theme bus is SFX and exists", String(ProjectSettings.get_setting("audio/buses/gui_theme_bus")) == "SFX"
			and AudioServer.get_bus_index("SFX") >= 0)
	for c: Control in [Button.new(), CheckBox.new(), CheckButton.new(), OptionButton.new(), TextureButton.new()]:
		add_child(c)
		for s: String in ["hover_sound", "focus_sound", "pressed_sound", "pressed_disabled_sound"]:
			_check("%s has a %s" % [c.get_class(), s], c.has_theme_sound(s) and c.get_theme_sound(s) != null)
		c.queue_free()
	var sl := HSlider.new()
	add_child(sl)
	for s: String in ["focus_sound", "value_changed_sound", "value_change_rejected_sound", "drag_ended_sound"]:
		_check("HSlider has a %s" % s, sl.has_theme_sound(s) and sl.get_theme_sound(s) != null)
	sl.queue_free()
	await _presses()
	for path: String in ["main_menu", "campaign_map", "encyclopedia", "weapon_codex"]:
		var n: Node = load("res://scenes/ui/%s.tscn" % path).instantiate()
		add_child(n)
		for i in 6:
			await get_tree().process_frame
		var all := n.find_children("*", "BaseButton", true, false)
		var mute := all.filter(func(b: BaseButton) -> bool: return b.get_theme_sound("pressed_sound") == null or b.get_theme_sound("hover_sound") == null)
		_check("every button of %s clicks" % path, all.size() > 0 and mute.is_empty(), "(%d of %d mute)" % [mute.size(), all.size()])
		n.queue_free()
		await get_tree().process_frame
	var hover := _peak_db(AudioBus.synth("ui_hover"))
	var press := _peak_db(AudioBus.synth("ui_press"))
	_check("the ticks are quiet, hover under press", hover < press - 3.0 and press < -12.0 and hover > -45.0, "(hover %.1f dB, press %.1f dB)" % [hover, press])
	_done()

func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		get_viewport().push_input(e, true)
		await get_tree().process_frame

func _point(at: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.relative = Vector2(5, 5)
	get_viewport().push_input(m, true)
	await get_tree().process_frame

func _presses() -> void:
	var bus := AudioServer.get_bus_index("SFX")
	_cap = AudioEffectCapture.new()
	AudioServer.add_bus_effect(bus, _cap, 0)
	get_window().notification(Node.NOTIFICATION_WM_MOUSE_ENTER)
	var b := Button.new()
	b.pressed.connect(func() -> void: _pressed += 1)
	b.size = Vector2(200, 60)
	b.position = Vector2(100, 100)
	b.add_theme_sound_override("hover_sound", _tone(0.1))
	b.add_theme_sound_override("pressed_sound", _tone(0.3))
	b.add_theme_sound_override("pressed_disabled_sound", _tone(0.6))
	add_child(b)
	await get_tree().process_frame
	var mid := b.position + b.size * 0.5
	await _point(Vector2(10, 10))
	var got := await _heard()
	_check("silent before", got < 0.01, "(%.3f)" % got)
	await _point(mid)
	got = await _heard()
	_check("pointing at a button plays its hover sound", absf(got - 0.1) < 0.03, "(%.3f, wants 0.1)" % got)
	await _click(mid)
	got = await _heard()
	_check("a click plays the press sound", _pressed == 1 and absf(got - 0.3) < 0.06, "(%.3f, wants 0.3)" % got)
	b.disabled = true
	await _click(mid)
	got = await _heard()
	_check("a disabled button plays the locked sound", _pressed == 1 and absf(got - 0.6) < 0.1, "(%.3f, wants 0.6)" % got)
	b.queue_free()
	AudioServer.remove_bus_effect(bus, 0)
	await get_tree().process_frame
