extends Node3D
## Probe: the OVERSEER's ROCKET BARRAGE takes the difficulty tier (#369).
## Its tell (0.7 s of Charging while it rears nose-up) and its rest between
## barrages (8.5 s, 2 s shorter each phase, never under 4.5 s) were constants,
## so EASY met HARD's barrage, as BEHEMOTH-X (#147), MANUS (#73) and the APEX
## ENDOFRAME's lance (#558) did before their fixes. For each tier's boss, given
## the tier's multipliers the way EnemySpawner gives them (before add_child):
##   - the tell, counted in physics frames from the barrage starting to the
##     rockets leaving, is longer on EASY than NORMAL, and HARD keeps the
##     authored 0.7 s (no tier makes it shorter);
##   - the rest after a barrage is longer on EASY than NORMAL, HARD keeps the
##     authored 8.5 s, and the phase-3 rest on EASY is still longer than HARD's;
##   - the first barrage waits longer on EASY than HARD's authored 4.5 s.
##   godot --headless --path . --audio-driver Dummy res://tests/overseer_tier_probe.tscn

const SCENE := "res://scenes/enemies/overseer.tscn"

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var tell := {}
	var rest := {}
	var rest3 := {}
	var first := {}
	for tier: int in [GameState.Difficulty.EASY, GameState.Difficulty.NORMAL, GameState.Difficulty.HARD]:
		var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[tier]
		var e: EnemyOverseer = (load(SCENE) as PackedScene).instantiate()
		e.set("preview", true)
		e.set("_reaction_mult", float(cfg["reaction_mult"]))
		e.set("_speed_mult", float(cfg["speed_mult"]))
		e.set("_cooldown_mult", float(cfg["cooldown_mult"]))
		add_child(e)
		first[tier] = float(e.get("_barrage_cd")) # as _ready left it
		e.set_physics_process(true) # preview skips the portal and parks it; the tell ticks in physics
		for i in 4:
			await get_tree().physics_frame
		# A target to rain on, so the barrage fires when the tell ends.
		var dummy := Node3D.new()
		add_child(dummy)
		dummy.global_position = e.global_position + Vector3(0, 0, -20)
		e.target = dummy
		e.call("_begin_barrage")
		rest[tier] = float(e.get("_barrage_cd"))
		var frames := 0
		while float(e.get("_barrage_windup")) > 0.0 and frames < 300:
			await get_tree().physics_frame
			frames += 1
		tell[tier] = frames / 60.0
		var hp: Node = e.get_node("Damageable")
		hp.set("current_health", float(hp.get("max_health")) * 0.1) # phase 3
		e.call("_begin_barrage")
		rest3[tier] = float(e.get("_barrage_cd"))
		e.queue_free()
		dummy.queue_free()
		for i in 3:
			await get_tree().physics_frame
	var E := GameState.Difficulty.EASY
	var N := GameState.Difficulty.NORMAL
	var H := GameState.Difficulty.HARD
	print("  tell  EASY %.2f  NORMAL %.2f  HARD %.2f s" % [tell[E], tell[N], tell[H]])
	print("  rest  EASY %.2f  NORMAL %.2f  HARD %.2f s (phase 3: %.2f / %.2f / %.2f)" % [rest[E], rest[N], rest[H], rest3[E], rest3[N], rest3[H]])
	print("  first EASY %.2f  NORMAL %.2f  HARD %.2f s" % [first[E], first[N], first[H]])
	_check("EASY's tell is longer than NORMAL's", tell[E] > tell[N] + 0.1, "%.2f vs %.2f s" % [tell[E], tell[N]])
	_check("HARD keeps the authored 0.7 s tell", absf(tell[H] - EnemyOverseer.BARRAGE_WINDUP) < 0.05, "%.2f s" % tell[H])
	_check("EASY rests longer than NORMAL", rest[E] > rest[N] + 1.0, "%.2f vs %.2f s" % [rest[E], rest[N]])
	_check("HARD keeps the authored 8.5 s rest", absf(rest[H] - 8.5) < 0.05, "%.2f s" % rest[H])
	_check("a phase-3 barrage on EASY still rests longer than on HARD", rest3[E] > rest3[H] + 1.0, "%.2f vs %.2f s" % [rest3[E], rest3[H]])
	_check("the first barrage waits longer on EASY", first[E] > first[H] + 1.0 and absf(first[H] - 4.5) < 0.05,
			"%.2f vs %.2f s" % [first[E], first[H]])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
