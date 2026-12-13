extends Node3D
## Probe: GOLIATH-IX (EnemyColossus) and PROMETHEUS-0 (EnemyTitan, which extends
## it) take the difficulty tier (#369). Their own attack timers were constants:
## artillery every 2.6 s (0.5 s shorter a phase), the chest beam every 6 s, the
## seismic slam every 5.5 s after a 0.5 s leap, the titan's blink every 7 s and
## its post-blink beam after a 0.55 s charge, on EASY as on HARD. The rule the
## other bosses follow (BEHEMOTH-X #147, MANUS #73, APEX lance #558, OVERSEER):
## rests stretch with the tier's cooldowns and tells with its reaction time,
## clamped to 1.0..1.6, so HARD keeps the authored numbers. For each tier's
## boss, given the tier's multipliers before add_child:
##   - every rest is longer on EASY than NORMAL and authored on HARD;
##   - the slam's leap, counted in physics frames from the jump to the impact,
##     is longer on EASY and 0.5 s on HARD;
##   - the titan's post-blink charge is longer on EASY and 0.55 s on HARD;
##   - the opening waits stretch too (EASY's first artillery after HARD's).
##   godot --headless --path . --audio-driver Dummy res://tests/colossus_tier_probe.tscn

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	_run.call_deferred()

func _boss(path: String, cfg: Dictionary) -> EnemyColossus:
	var e: EnemyColossus = (load(path) as PackedScene).instantiate()
	e.set("preview", true) # no planetfall / fold-in cinematic
	e.set("_reaction_mult", float(cfg["reaction_mult"]))
	e.set("_speed_mult", float(cfg["speed_mult"]))
	e.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	add_child(e)
	return e

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var m := {}
	for tier: int in [GameState.Difficulty.EASY, GameState.Difficulty.NORMAL, GameState.Difficulty.HARD]:
		var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[tier]
		var r := {}
		var e := _boss("res://scenes/enemies/colossus.tscn", cfg)
		r.first_art = float(e.get("_artillery_cd"))
		e.set_physics_process(true) # the slam's leap ticks in physics
		var dummy := Node3D.new()
		add_child(dummy)
		dummy.global_position = e.global_position + Vector3(0, 0, -30)
		e.target = dummy
		e.call("_fire_artillery")
		r.art = float(e.get("_artillery_cd"))
		e.call("_begin_slam")
		r.slam = float(e.get("_slam_cd"))
		var frames := 0
		while float(e.get("_slam_windup")) > 0.0 and frames < 240:
			await get_tree().physics_frame
			frames += 1
		r.leap = frames / 60.0
		e.call("_begin_beam")
		await get_tree().physics_frame
		r.beam = float(e.get("_beam_cd"))
		e.set("_beam_time", 0.0)
		e.queue_free()
		# PROMETHEUS-0: wounded into phase 2, the player out of its kill band.
		var t := _boss("res://scenes/enemies/titan.tscn", cfg)
		r.first_blink = float(t.get("_blink_cd"))
		var hp: Node = t.get_node("Damageable")
		hp.set("current_health", float(hp.get("max_health")) * 0.5)
		t.target = dummy
		dummy.global_position = t.global_position + Vector3(0, 0, -60)
		t.set("_blink_cd", 0.0)
		var blinked: bool = t.call("_try_blink", 60.0)
		Engine.time_scale = 1.0 # the blink's hit-stop
		r.blinked = blinked
		r.blink = float(t.get("_blink_cd"))
		r.charge = float(t.get("_blink_beam_delay"))
		t.queue_free()
		dummy.queue_free()
		for i in 3:
			await get_tree().physics_frame
		m[tier] = r
	var E: Dictionary = m[GameState.Difficulty.EASY]
	var N: Dictionary = m[GameState.Difficulty.NORMAL]
	var H: Dictionary = m[GameState.Difficulty.HARD]
	for k in ["first_art", "art", "slam", "leap", "beam", "first_blink", "blink", "charge"]:
		print("  %-11s EASY %5.2f  NORMAL %5.2f  HARD %5.2f s" % [k, E[k], N[k], H[k]])
	_check("the titan blinked on every tier", E.blinked and N.blinked and H.blinked)
	for k in ["art", "slam", "beam", "blink"]:
		_check("%s rest: EASY longer than NORMAL" % k, E[k] > N[k] + 0.05, "%.2f vs %.2f s" % [E[k], N[k]])
	_check("HARD keeps the authored rests", absf(H.art - 2.6) < 0.01 and absf(H.slam - 5.5) < 0.01
			and absf(H.beam - 6.0) < 0.05 and absf(H.blink - 7.0) < 0.01, "%s" % [[H.art, H.slam, H.beam, H.blink]])
	_check("the slam's leap: EASY longer than NORMAL", E.leap > N.leap + 0.1, "%.2f vs %.2f s" % [E.leap, N.leap])
	_check("HARD keeps the 0.5 s leap", absf(H.leap - 0.5) < 0.05, "%.2f s" % H.leap)
	_check("the post-blink charge: EASY longer than NORMAL", E.charge > N.charge + 0.1, "%.2f vs %.2f s" % [E.charge, N.charge])
	_check("HARD keeps the 0.55 s charge", absf(H.charge - 0.55) < 0.01, "%.2f s" % H.charge)
	_check("the opening waits stretch on EASY", E.first_art > H.first_art + 0.5 and E.first_blink > H.first_blink + 1.0,
			"artillery %.2f vs %.2f s, blink %.2f vs %.2f s" % [E.first_art, H.first_art, E.first_blink, H.first_blink])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
