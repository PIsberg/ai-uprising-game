extends Node
## Probe: overlapping slow-motion beats (GameState.hit_stop). Each freeze keeps
## its own scale and its own real-time end; time runs at the slowest one still
## live and returns to 1.0 only when none is. Before, the newest freeze owned
## the restore, so a kill's 0.07 s micro-freeze (combat_hitstop) snapped a
## 3 s NETWORK BREACH scan, an ADRENALINE bullet-time or a boss-death beat
## back to full speed the moment it ended (#395).
##   - a kill's micro-freeze inside a 0.3 beat runs at 0.06, then the beat
##     carries on at 0.3, and ends at 1.0 after its own second;
##   - end_hit_stop(id) ends one freeze now (the breach scan's early exit) and
##     leaves a slower beat under it running;
##   - a kill's micro-freeze during the boss kill-cam leaves the kill-cam
##     running (it took the token and cancelled it);
##   - a menu clears every freeze.
##   godot --headless --path . --audio-driver Dummy res://tests/hit_stop_probe.tscn

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _real(s: float) -> void:
	# A loop on the clock, not one SceneTreeTimer: a long frame hands a timer a
	# delta longer than the whole wait, which then returns at once (tests/README).
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame

func _run() -> void:
	for i in 20:
		await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)
	Engine.time_scale = 1.0

	# 1. A beat with a kill's micro-freeze inside it.
	GameState.hit_stop(0.3, 1.0)
	await _real(0.1)
	GameState.combat_hitstop(0.06, 0.07)
	var during := Engine.time_scale
	await _real(0.2)
	var after_kill := Engine.time_scale
	await _real(0.9)
	var after_all := Engine.time_scale
	_check("a kill's micro-freeze inside the beat runs at the slower scale", is_equal_approx(during, 0.06), "%.2f" % during)
	_check("the beat carries on at 0.3 once the micro-freeze ends", is_equal_approx(after_kill, 0.3), "%.2f" % after_kill)
	_check("and time is back to 1.0 when the beat's own second is up", is_equal_approx(after_all, 1.0), "%.2f" % after_all)

	# 2. Ending one freeze early (the breach scan's exit).
	var has_end := GameState.has_method("end_hit_stop")
	_check("GameState can end one freeze early", has_end)
	if has_end:
		var scan = GameState.call("hit_stop", 0.3, 3.0)
		await _real(0.1)
		GameState.call("end_hit_stop", scan)
		_check("ending the scan's freeze snaps time back now", is_equal_approx(Engine.time_scale, 1.0), "%.2f" % Engine.time_scale)
		GameState.hit_stop(0.25, 1.0) # a boss-death beat
		scan = GameState.call("hit_stop", 0.3, 3.0)
		await _real(0.1)
		GameState.call("end_hit_stop", scan)
		_check("and leaves a slower beat under it running", is_equal_approx(Engine.time_scale, 0.25), "%.2f" % Engine.time_scale)
		await _real(1.1)

	# 3. A kill during the boss kill-cam.
	GameState.boss_killcam("PROBE")
	await _real(0.15)
	GameState.combat_hitstop(0.06, 0.07)
	await _real(0.2) # 0.35 s in: still inside KILLCAM_HOLD
	_check("a kill's micro-freeze during the boss kill-cam leaves it running", is_equal_approx(Engine.time_scale, GameState.KILLCAM_SCALE), "%.2f" % Engine.time_scale)
	for i in 10:
		await _real(0.25)
	_check("and the kill-cam still lands at 1.0", is_equal_approx(Engine.time_scale, 1.0), "%.2f" % Engine.time_scale)

	# 4. A menu clears them all.
	GameState.hit_stop(0.2, 2.0)
	GameState.set_state(GameState.State.MENU)
	var in_menu := Engine.time_scale
	GameState.set_state(GameState.State.PLAYING)
	await _real(0.1)
	_check("a menu clears every freeze", is_equal_approx(in_menu, 1.0) and is_equal_approx(Engine.time_scale, 1.0), "menu %.2f, after %.2f" % [in_menu, Engine.time_scale])

	Engine.time_scale = 1.0
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
