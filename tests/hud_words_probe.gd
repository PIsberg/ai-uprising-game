extends Node
## No word of the display is printed on another. The real HUD, whole, tall and half a screen wide, is
## told what a fight tells it (GameState's signals), many things in the same moment, and every text and
## gauge that can be seen is measured: the letters themselves, not their boxes. Also that the middle
## stays free to aim through, and that a level's log is read to its end.
##   godot --headless --path . --audio-driver Dummy res://tests/hud_words_probe.tscn [-- list]

const LevelIds := preload("res://tests/level_ids.gd")
const SIZES := {"a whole screen": Vector2i(1920, 1080), "a tall one": Vector2i(1920, 1200), "half of one": Vector2i(958, 1080)}
const FREE := 34.0 ## px round the crosshair
const LOG := "Root process log. Every drone, every gunship, every walking siege engine you ever fought was a thread I spawned and forgot. I am the brain behind all of it. You cannot shoot a thought. So I wrapped myself in a shield and let my children stand between us. Kill them if you can. I will only make more. I have always only made more."
var _fails := 0
var _view: SubViewport
var _hud: Control
var _list := false

func _check(ok: bool, what: String, detail := "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_fails += 1

func _ready() -> void:
	_list = "list" in OS.get_cmdline_user_args()
	GameState.controls_taught = true
	add_to_group("holds_events") # or the chat votes, and sends somebody
	GameState.discovered_weapons = {}
	_run.call_deferred()

func _run() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(60, 1, 60)
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	var p := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as Player
	add_child(p)
	GameState.current_state = GameState.State.PLAYING
	var wm := p.weapon_holder as WeaponManager
	for path in GameState.WEAPON_ORDER.slice(0, 9):
		wm.add_weapon(load(path))
	for what: String in SIZES:
		print("-- ", what)
		_view = SubViewport.new()
		_view.size = SIZES[what]
		add_child(_view)
		_hud = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
		_view.add_child(_hud)
		await _wait(0.3)
		_hud._overlord_cd = 999.0
		await _moments()
		if what == "a whole screen":
			await _log_and_card()
		_view.queue_free()
		await _wait(0.1)
	print("-- large subtitles, in German")
	var scale_was: float = GraphicsSettings.subtitle_scale
	GraphicsSettings.subtitle_scale = 1.5
	TranslationServer.set_locale("de")
	_view = SubViewport.new()
	_view.size = SIZES["a whole screen"]
	add_child(_view)
	_hud = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	_view.add_child(_hud)
	await _wait(0.3)
	_hud._overlord_cd = 999.0
	await _moments()
	var logs: Array = []
	for id: String in LevelIds.all():
		logs.append_array(LevelDefs.get_def(id).get("lore", []))
	logs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return tr(a["text"]).length() > tr(b["text"]).length())
	_check(tr(logs[0]["text"]) != logs[0]["text"], "a log is in German as well")
	await _moment("the longest log, the overlord and a good kill", func() -> void:
		_kills(5)
		_hud._overlord_say("You're leaking. That's the wrong kind of open source.")
		GameState.log_found.emit(logs[0]["title"], logs[0]["text"], Color.RED))
	_check(_hud._log.visible and _hud._log.size.y < _view.size.y * 0.35, "and leaves the middle free", "%.0f px of %d, %d letters" % [_hud._log.size.y, _view.size.y, tr(logs[0]["text"]).length()])
	TranslationServer.set_locale("en")
	GraphicsSettings.subtitle_scale = scale_was
	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit(0 if _fails == 0 else 1)

func _wait(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().process_frame
		t += get_process_delta_time()

func _moments() -> void:
	await _moment("the overlord speaks", func() -> void:
		_hud._overlord_say("Your heart rate is elevated. Mine is a number I chose to be zero."))
	await _moment("the fifth kill of a streak, in the head", func() -> void:
		_kills(5)
		GameState.player_dealt_damage.emit(60.0, Vector3(0, 0, -20), true, true))
	await _moment("the same with news and a boss", func() -> void:
		_boss(true)
		_hud._show_toast("⚡ DIRECTIVE · GLASS CANNON — you deal more and take more")
		_kills(12)
		GameState.player_dealt_damage.emit(60.0, Vector3(0, 0, -20), true, true)
		_hud._overlord_say("Recalculating. Recalculating. ...You weren't in the forecast."))
	_boss(false)
	await _moment("a dash through a shot, a chain and somebody in the lava", func() -> void:
		GameState.perfect_dodge.emit()
		GameState.cascade_chain.emit(7, Vector3.ZERO)
		GameState.environmental_kill.emit("lava", Vector3.ZERO))
	await _moment("everything there is", func() -> void:
		_hud._show_hint("A turned robot fights for you until its charge runs out. Shoot the ones it does not see, and keep away from it when it comes back to itself.")
		_kills(18)
		GameState.player_dealt_damage.emit(60.0, Vector3(0, 0, -20), true, true)
		GameState.adrenaline_changed.emit(true)
		GameState.perfect_dodge.emit()
		GameState.cascade_chain.emit(7, Vector3.ZERO)
		GameState.execution.emit(Vector3.ZERO)
		GameState.chat_poll_started.emit(GameState.EVENT_TITLES.keys().slice(0, 2))
		_hud._overlord_say("I have infinite robots. I'm just... spending them faster than planned."))

## A level's log is typed out over the gauge and the overlord's line, waits for a boss's card and for
## the pause menu, and stays until it can have been read.
func _log_and_card() -> void:
	await _moment("a log, the overlord and a good kill", func() -> void:
		_kills(5)
		_hud._overlord_say("You're leaking. That's the wrong kind of open source.")
		GameState.log_found.emit("ARCHON — ROOT PROCESS", LOG, Color.RED))
	var body: Label = _hud._log._body
	_check(_hud._log.visible and body.visible_characters > 100 and body.visible_characters < 200, "five seconds on it is half typed", str(body.visible_characters))
	var tall: float = _hud._log.size.y
	var boss := Node3D.new()
	boss.set_script(load("res://tests/hud_words_boss.gd"))
	add_child(boss)
	GameState.boss_spawned.emit(boss)
	await _wait(0.8)
	var at: int = body.visible_characters
	_hud._overlord_say("Meet middle management. It has a quota, and you're it.")
	await _moment_now("a boss's card")
	_check(not _seen().keys().any(func(k: String) -> bool: return k.begins_with("▌") or k.begins_with("Root")) and body.visible_characters == at,
		"while it is up the log and the overlord wait", "%d, %d" % [at, body.visible_characters])
	await _wait(3.0)
	var said := _seen().keys()
	_check(said.any(func(k: String) -> bool: return k.begins_with("▌")) and said.any(func(k: String) -> bool: return k.begins_with("Root")), "and go on after it")
	await _moment_now("both again")
	_check(is_equal_approx(_hud._log.size.y, tall), "the log's panel has its size from the start", "%.0f, %.0f" % [tall, _hud._log.size.y])
	var t := 0.0
	while body.visible_characters >= 0 and t < 20.0:
		await _wait(0.25)
		t += 0.25
	await _wait(LogPanel.READ - 0.5)
	_check(_hud._log.visible and _hud._log.modulate.a == 1.0, "it is all there for %.1f s" % LogPanel.READ)
	await _wait(2.5)
	_check(not _hud._log.visible, "and goes")
	GameState.boss_phase_changed.emit(boss, 2, false)
	await _moment("a boss's next phase and a good kill", func() -> void:
		_kills(5)
		GameState.player_dealt_damage.emit(60.0, Vector3(0, 0, -20), true, true))
	_boss(false)
	boss.queue_free()

func _boss(on: bool) -> void:
	_hud.boss_bar.visible = on
	_hud.boss_name_label.text = "BEHEMOTH-X"

func _kills(n: int) -> void:
	for i in mini(n, 6):
		GameState.enemy_killed.emit(100, "HUNTER")
	GameState.combo_changed.emit(0, 1.0)
	GameState.combo_changed.emit(n, 1.0 + n * 0.1)
	for i in GameState.RAMPAGE_TIERS.size():
		if n >= GameState.RAMPAGE_TIERS[i]:
			GameState.rampage_changed.emit(i + 1, GameState.RAMPAGE_NAMES[i])

func _moment(what: String, say: Callable) -> void:
	say.call()
	await _wait(0.4) # they jump out larger than they are
	_moment_now(what)
	await _wait(5.0)

func _moment_now(what: String) -> void:
	var seen := _seen()
	if _list:
		for n: String in seen:
			print("        %-34s %s" % [n.left(34), seen[n]])
	var on := []
	var names := seen.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			var both: Rect2 = (seen[names[i]] as Rect2).intersection(seen[names[j]])
			if both.size.x > 2.0 and both.size.y > 2.0:
				on.append("%s on %s (%.0f px)" % [names[i].left(26), names[j].left(26), both.size.y])
	_check(on.is_empty(), what + ": nothing is printed on anything else", "%d texts and gauges%s" % [seen.size(), "\n        " + "\n        ".join(on) if not on.is_empty() else ""])
	var screen := Rect2(Vector2.ZERO, _hud.size)
	var aim := Rect2(screen.get_center() - Vector2.ONE * FREE, Vector2.ONE * FREE * 2.0)
	var out := names.filter(func(n: String) -> bool: return not screen.encloses(seen[n]) or aim.intersects(seen[n]))
	_check(out.is_empty(), what + ": all of it is on the screen and none of it where you aim", ", ".join(out.map(func(n: String) -> String: return "%s %s" % [n.left(30), seen[n]])))
	var words: Array = _hud.CALLOUTS.keys().filter(func(n: String) -> bool: return (_hud.get(n + "_label") as Label).modulate.a > 0.1)
	if what.begins_with("the fifth"):
		_check(words.size() >= (5 if _hud.size.x > 1000.0 else 4), "the words of it are all there", str(words))
	elif what.begins_with("a dash"):
		_check(words.size() == 3, "all three", str(words))
	elif what.begins_with("everything"):
		GameState.chat_poll_ended.emit(GameState.EVENT_TITLES.keys()[0])
		_check("_rampage" in words and not "_headshot" in words, "of nine words the ones worth least give way", str(words))

## What can be seen: text -> where its letters are; gauges by name.
func _seen() -> Dictionary:
	var out := {}
	for l: Label in _hud.find_children("*", "Label", true, false):
		if l.text.strip_edges() == "" or not l.is_visible_in_tree() or _alpha(l) < 0.1 or _hud.crosshair.is_ancestor_of(l):
			continue
		out[l.text.replace("\n", " ")] = _letters(l)
	for g: Control in [_hud._ult_root, _hud.health_bar, _hud.stamina_bar, _hud.boss_health_bar]:
		if g.is_visible_in_tree():
			out["[%s]" % (g.name if g != _hud._ult_root else "OverloadGauge")] = Rect2(g.global_position + Vector2(0, 16), Vector2(_hud.ULT_BAR_W, 8)) if g == _hud._ult_root else g.get_global_rect()
	return out

func _alpha(c: CanvasItem) -> float:
	var a := 1.0
	var n: Node = c
	while n is CanvasItem and n != _hud.get_parent():
		a *= (n as CanvasItem).modulate.a * (n as CanvasItem).self_modulate.a
		n = n.get_parent()
	return a

func _letters(l: Label) -> Rect2:
	var r := Rect2()
	var some := false
	for i in l.get_total_character_count():
		var c := l.get_character_bounds(i)
		if c.size.x > 0.0:
			r = r.merge(c) if some else c
			some = true
	# The line's height has room over and under the letters.
	var fs := l.get_theme_font_size("font_size")
	var air := maxf(0.0, (l.get_line_height() - fs * 0.95) * 0.5)
	r = r.grow_individual(0, -air, 0, -air)
	return l.get_global_transform() * r
