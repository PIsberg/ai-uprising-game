extends Node3D
## Probe: the K-9 HUNTER's POUNCE takes the difficulty tier (#509). Its rear-back
## tell (0.5 s), its leap (13 m/s) and its rest between pounces (3.5 s) were the
## same on EASY as on HARD, while everything else on EASY moves at 0.62 speed
## and reacts at half pace (the BRUTE rush's and SEEKER dive's bug, #482 #492).
## One real dog per tier, given the tier's multipliers before add_child the way
## EnemySpawner gives them, against a stand-in player 8 m out:
##   - the tell, counted in physics frames, is longer on EASY than NORMAL and
##     never under 0.85 of the authored windup on HARD;
##   - the leap is slower on EASY than NORMAL;
##   - the rest after it lands is longer on EASY than NORMAL.
##   godot --headless --path . --audio-driver Dummy res://tests/dog_tier_probe.tscn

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

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var m := {}
	var lane := -120.0
	for tier: int in [GameState.Difficulty.EASY, GameState.Difficulty.NORMAL, GameState.Difficulty.HARD]:
		var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[tier]
		lane += 60.0
		var player := CharacterBody3D.new()
		player.add_to_group("player")
		player.collision_layer = 2
		player.collision_mask = 1
		var pcs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.4
		cap.height = 1.8
		pcs.shape = cap
		pcs.position.y = 0.9
		player.add_child(pcs)
		var php := Damageable.new()
		php.name = "Damageable"
		php.max_health = 5000.0
		player.add_child(php)
		add_child(player)
		php.current_health = 5000.0
		player.global_position = Vector3(lane, 0.05, -8)
		var dog: EnemyDog = (load("res://scenes/enemies/dog.tscn") as PackedScene).instantiate()
		dog.set("_reaction_mult", float(cfg["reaction_mult"]))
		dog.set("_speed_mult", float(cfg["speed_mult"]))
		dog.set("_cooldown_mult", float(cfg["cooldown_mult"]))
		add_child(dog)
		dog.global_position = Vector3(lane, 0.1, 0)
		var r := {"tell": -1.0, "leap": 0.0, "rest": -1.0}
		var tell_frames := 0
		var was_pouncing := false
		for i in 900:
			await get_tree().physics_frame
			if dog._pounce_windup_t > 0.0:
				tell_frames += 1
			if dog._pouncing and not was_pouncing:
				r.tell = tell_frames / 60.0
				r.leap = Vector2(dog.velocity.x, dog.velocity.z).length()
			if was_pouncing and not dog._pouncing:
				r.rest = dog._pounce_cd
				break
			was_pouncing = dog._pouncing
		m[tier] = r
		dog.queue_free()
		player.queue_free()
		for i in 3:
			await get_tree().physics_frame
	var E: Dictionary = m[GameState.Difficulty.EASY]
	var N: Dictionary = m[GameState.Difficulty.NORMAL]
	var H: Dictionary = m[GameState.Difficulty.HARD]
	for k in ["tell", "leap", "rest"]:
		print("  %-5s EASY %5.2f  NORMAL %5.2f  HARD %5.2f" % [k, E[k], N[k], H[k]])
	_check("every tier's dog pounced and landed", E.rest >= 0.0 and N.rest >= 0.0 and H.rest >= 0.0)
	_check("EASY's tell is longer than NORMAL's", E.tell > N.tell + 0.1, "%.2f vs %.2f s" % [E.tell, N.tell])
	_check("HARD's tell keeps most of the authored 0.5 s", H.tell >= 0.5 * 0.85 - 0.02, "%.2f s" % H.tell)
	_check("EASY leaps slower than NORMAL", E.leap > 0.0 and E.leap < N.leap - 0.5, "%.1f vs %.1f m/s" % [E.leap, N.leap])
	_check("EASY rests longer than NORMAL", E.rest > N.rest + 0.5, "%.2f vs %.2f s" % [E.rest, N.rest])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
