extends Node3D
## Probe: a first-time hint can be read (#505). Every toast stood at full
## brightness for 1.4 s and was gone after 2.4, whatever its length, and a hint
## is shown once per run: the longest is over 160 characters, 8 s of reading at
## the 20 characters a second subtitles are held to. The next toast also wiped
## it for good. Through the real HUD:
##   - the longest hint stays at full brightness for its length at READ_CPS, in
##     each language; a short toast still leaves after 2.4 s;
##   - a hint another toast cuts off comes back when the line is free, and a
##     hint that was read does not;
##   - two hints in one frame are both shown;
##   - the hint line fits on the screen;
##   - the alt-fire hint waits while a robot is fighting the player, comes when
##     it is over, and does not wait for ever.
## Timed on process time, run at four times the speed.
##   godot --headless --path . --audio-driver Dummy res://tests/hint_read_probe.tscn

const READ_CPS := 20.0

var ok := true
var clock := 0.0
var hud: Node
var toast: Label
var bright := {} ## text -> seconds it stood at full brightness
var late := 0.1 ## the longest frame: a toast is timed no finer than that, and at four times the speed a busy machine makes it 0.2 s

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _process(delta: float) -> void:
	clock += delta
	late = maxf(late, delta)
	if toast and float(hud.get("_toast_time")) > 0.0 and toast.modulate.a > 0.95:
		bright[toast.text] = float(bright.get(toast.text, 0.0)) + delta

func _ready() -> void:
	_run.call_deferred()

func _wait(sec: float) -> void:
	var until := clock + sec
	while clock < until:
		await get_tree().process_frame

## Until the toast line is empty and stays so.
func _quiet() -> void:
	var still := 0
	for i in 20000:
		await get_tree().process_frame
		still = still + 1 if float(hud.get("_toast_time")) <= 0.0 else 0
		if still > 5:
			return

func longest_of(texts: Array) -> String:
	var out := ""
	for t: String in texts:
		if t.length() > out.length():
			out = t
	return out

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	hud = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	add_child(hud)
	toast = hud.get_node("Toast") as Label
	Engine.time_scale = 4.0
	await _wait(0.5)
	await _quiet()

	var texts: Array = GameState.MECHANIC_HINTS.values() + GameState.ELITE_HINTS.values() + GameState.MATCHUP_HINTS.values()
	var was := TranslationServer.get_locale()
	var screen := get_viewport().get_visible_rect().size
	for lang in ["en", "es", "fr", "de", "pt"]:
		TranslationServer.set_locale(lang)
		var longest := ""
		for t in texts:
			if tr(t).length() > tr(longest).length():
				longest = t
		bright.clear()
		late = 0.1
		GameState.teach_hint.emit(longest)
		await get_tree().process_frame
		await get_tree().process_frame
		var shown := toast.text
		var box := toast.get_global_rect()
		_check("%s: the longest hint fits on the screen" % lang, box.position.x >= 0.0 and box.end.x <= screen.x and box.end.y <= screen.y and toast.get_minimum_size().x <= box.size.x + 1.0, "%s in %s" % [box, screen])
		await _quiet()
		var need := shown.length() / READ_CPS
		_check("%s: it stands long enough to be read" % lang, float(bright.get(shown, 0.0)) >= need - late, "%.1f s bright for %d characters (needs %.1f)" % [float(bright.get(shown, 0.0)), shown.length(), need])
	TranslationServer.set_locale(was)

	# Every line of it is drawn: a Label leaves out those that do not fit its height.
	for t: String in [longest_of(texts)]:
		for after in ["A LONG LINE OF NEWS", "A LONG LINE OF NEWS — that runs on for a good deal more than the width of the screen it is shown on, and so has a second line itself."]:
			if after != "":
				hud._show_toast(after)
				await _wait(0.6)
			GameState.teach_hint.emit(t)
			await _wait(0.4)
			_check("all of it is drawn, after '%s'" % after.left(24), toast.get_visible_line_count() == toast.get_line_count(), "%d of %d lines, %s (needs %s)" % [toast.get_visible_line_count(), toast.get_line_count(), toast.size, toast.get_minimum_size()])
			await _quiet()

	# News and a hint in one frame, over a hint that is still up (a hall of the museum opens so).
	for first: String in [GameState.MECHANIC_HINTS["grapple"], GameState.MECHANIC_HINTS["tackle"]]:
		GameState.teach_hint.emit(first)
		await _wait(0.6)
		GameState.skirmish_event.emit("BREAKOUT, 2013", "Nobody told it the rules. It was given the picture and the score.")
		GameState.teach_hint.emit(Breakout.TEACH)
		await _wait(0.6)
		_check("all of it is drawn when both come at once", toast.text == tr(Breakout.TEACH) and toast.get_visible_line_count() == toast.get_line_count(), "%d of %d lines, %s (needs %s) %s" % [toast.get_visible_line_count(), toast.get_line_count(), toast.size, toast.get_minimum_size(), toast.text.left(30)])
		await _quiet()

	var t0 := clock
	hud._show_toast("DOOR OPEN")
	await _quiet()
	_check("a short toast still leaves after 2.4 s", absf(clock - t0 - 2.4) < 0.4, "%.1f s" % (clock - t0))

	# Cut off by another toast.
	var a: String = GameState.MECHANIC_HINTS["shield_rush"]
	bright.clear()
	GameState.teach_hint.emit(a)
	await _wait(0.6)
	hud._show_toast("TASK DONE")
	await get_tree().process_frame
	_check("news replaces a hint at once", toast.text == "TASK DONE", toast.text.left(30))
	await _quiet()
	_check("a hint cut off by another toast comes back to be read", float(bright.get(tr(a), 0.0)) >= tr(a).length() / READ_CPS - late, "%.1f s bright" % float(bright.get(tr(a), 0.0)))
	bright.clear()
	GameState.teach_hint.emit(a)
	await _wait(tr(a).length() / READ_CPS + 0.2)
	hud._show_toast("TASK DONE")
	await _quiet()
	_check("one that was read does not", toast.text == "TASK DONE", toast.text.left(30))

	# Two at once.
	bright.clear()
	var b: String = GameState.MECHANIC_HINTS["tackle"]
	var c: String = GameState.MECHANIC_HINTS["execution"]
	GameState.teach_hint.emit(b)
	GameState.teach_hint.emit(c)
	await _quiet()
	_check("two hints in one frame are both shown", float(bright.get(tr(b), 0.0)) > 2.0 and float(bright.get(tr(c), 0.0)) > 2.0, "%.1f and %.1f s" % [float(bright.get(tr(b), 0.0)), float(bright.get(tr(c), 0.0))])

	# The alt-fire hint and a fight.
	var e: EnemyBase = (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate()
	add_child(e)
	e.set_physics_process(false)
	e.state = EnemyBase.State.CHASE
	await _wait(1.0) # the HUD counts who is fighting a few times a second
	var hints: Array = []
	GameState.teach_hint.connect(func(text: String) -> void: hints.append(text))
	hud.set("_alt_teach", "alt_volley")
	await _wait(5.0)
	_check("the alt-fire hint waits while a robot is fighting", hints.is_empty(), "%d hints" % hints.size())
	e.state = EnemyBase.State.IDLE
	await _wait(1.5)
	_check("and comes when the fight is over", hints.size() == 1, "%d hints" % hints.size())
	await _quiet()
	e.state = EnemyBase.State.CHASE
	await _wait(1.0)
	hud.set("_alt_teach", "alt_slug")
	await _wait(33.0)
	_check("a fight that does not end holds it 30 s at most", hints.size() == 2, "%d hints" % hints.size())

	Engine.time_scale = 1.0
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
