extends Node3D
## Probe: gameplay deadlines run on the game's clock, not the wall clock
## (GameState.game_time, advanced in its pausable _process, so time scale slows
## it and a pause stops it). Before, three of them counted real milliseconds:
##   - the opening-seconds attack grace (GameState.start_attack_grace) ran out
##     behind the pause menu, so pausing as a level opened gave the robots a
##     free first volley;
##   - an ATTENTION head's 0.3 s gaze hold (Attention.hold);
##   - a ROLLBACK's 14 s checkpoint on a fallen robot.
## Checks: the clock itself (1 s of play, 1 s paused, 1 s at time scale 0.25);
## the grace lasts through 2 s of pause and 2 s of slow-mo and then lapses; the
## attention hold survives a pause; a ROLLBACK's checkpoint survives a 15 s
## pause (one second over its TTL) and is still picked.
##   godot --headless --path . --audio-driver Dummy res://tests/game_clock_probe.tscn

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

## Real seconds, whatever the pause or the time scale.
func _real(s: float) -> void:
	# A loop on the clock, not one SceneTreeTimer: a long frame hands a timer a
	# delta longer than the whole wait, which then returns at once (tests/README).
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame

func _paused(s: float) -> void:
	get_tree().paused = true
	await _real(s)
	get_tree().paused = false

func _scaled(scale: float, s: float) -> void:
	Engine.time_scale = scale
	await _real(s)
	Engine.time_scale = 1.0

func _run() -> void:
	var floor_body := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(80, 1, 80)
	fcs.shape = fb
	floor_body.add_child(fcs)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)
	for i in 20: # past the first frames' load hitch, which fires a fresh timer at once
		await get_tree().process_frame

	# 1. The clock.
	var t0: float = GameState.game_time()
	await _real(1.0)
	var played := GameState.game_time() - t0
	t0 = GameState.game_time()
	await _paused(1.0)
	var paused := GameState.game_time() - t0
	t0 = GameState.game_time()
	await _scaled(0.25, 1.0)
	var slow := GameState.game_time() - t0
	_check("1 s of play is 1 s of game time", absf(played - 1.0) < 0.15, "%.2f s" % played)
	_check("1 s paused is none", paused < 0.02, "%.3f s" % paused)
	_check("1 s at time scale 0.25 is a quarter", absf(slow - 0.25) < 0.06, "%.2f s" % slow)

	# 2. The attack grace.
	GameState.start_attack_grace(1.0)
	await _paused(2.0)
	_check("the attack grace lasts through 2 s of pause", GameState.attack_grace_active())
	await _scaled(0.25, 2.0)
	_check("and through 2 s at time scale 0.25 (0.5 s of play)", GameState.attack_grace_active())
	await _real(0.9)
	_check("and lapses once its second of play is up", not GameState.attack_grace_active())

	# 3. The ATTENTION hold.
	Attention.hold()
	await _paused(1.0)
	_check("an ATTENTION gaze hold survives a 1 s pause", Attention.is_attended())
	await _real(0.6)
	_check("and ends 0.3 s of play after the gaze breaks", not Attention.is_attended())

	# 4. A ROLLBACK's checkpoint.
	var rb: EnemyRollback = (load("res://scenes/enemies/rollback.tscn") as PackedScene).instantiate()
	rb.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(rb)
	rb.global_position = Vector3(0, 0.1, 0)
	var bot: EnemyBase = (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate()
	bot.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(bot)
	bot.global_position = Vector3(4, 0.1, 0)
	await get_tree().process_frame
	rb._on_watched_died(null, bot)
	var had := not rb.pick_checkpoint().is_empty()
	await _paused(EnemyRollback.CHECKPOINT_TTL + 1.0)
	_check("a ROLLBACK's checkpoint outlives a pause one second over its TTL", had and not rb.pick_checkpoint().is_empty(), "had %s" % had)
	rb.queue_free()
	bot.queue_free()

	# The level timer (the debrief's time, the par SPEED BONUS, the personal
	# board) counts the time you play, slow motion at the rate you live it, but
	# not the pause menu: on the wall clock a pause cost the speed bonus.
	# Up to four tries: a frame of more than 0.13 s, which a busy machine has now and then, is
	# cut short by the engine for the game and not for this probe.
	var lt := -1.0
	for attempt in 4:
		GameState.reset_level_stats()
		await _real(1.0)
		await _paused(2.0)
		await _scaled(0.5, 1.0)
		lt = float(GameState.call("level_elapsed"))
		if absf(lt - 2.0) < 0.2:
			break
	_check("the level timer counts 2 s of play and skips a 2 s pause", absf(lt - 2.0) < 0.2, "%.2f s" % lt)

	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
