extends Node3D
## Probe: can a player who does what the hint says dodge the BRUTE's SHIELD RUSH?
## (#482 asked whether the 0.7 s tell at a 1.8 rad/s turn makes a sidestep
## "readable and reliable enough".) The hint says "Step off its line when its shield turns orange". A stand-in
## player with the real walk speed and ground acceleration (player.gd 5.5 m/s,
## 18 m/s2) provokes a BRUTE, then walks sideways, starting a human 0.25 s after
## a cue, and keeps walking. Two cues, on each tier's multipliers
## (GameState.DIFFICULTY_CONFIG), at ranges from RUSH_MIN-ish to RUSH_MAX:
##   tell - it moves when the shield turns orange (what the hint teaches). The brute
##          turns to follow it through the tell, so the step itself does not
##          dodge; being already at full speed sideways when the run locks does.
##          Asserted: dodges at every range on every tier.
##   run  - it only moves once the brute is running. Measured and printed, not
##          asserted: at short range on the faster tiers nobody reacts in time,
##          which is what the tell is for.
## One fresh brute per rush, timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/brute_dodge_probe.tscn

const BRUTE := "res://scenes/enemies/brute.tscn"
const WALK := 5.5    ## player.gd walk_speed
const ACCEL := 18.0  ## player.gd acceleration (on the floor)
const REACT := 0.25  ## seconds from cue to the first frame of the step
const DISTS := [6.0, 10.0, 16.0]
const TIERS := ["EASY", "NORMAL", "HARD"]

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1600, 1, 200) # 18 rushes, 40 m apart along x
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	_run.call_deferred()

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	var table: Array[String] = []
	var x := -760.0
	for tier in TIERS:
		var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[GameState.Difficulty.get(tier)]
		var row := "%-6s" % tier
		for cue in ["tell", "run"]:
			for d: float in DISTS:
				x += 40.0 # a fresh patch of floor for every rush
				var r: Dictionary = await _rush(Vector3(x, 0, 0), d, cue, cfg)
				row += "  %s %4.1fm %s" % [cue, d, "HIT " if r.hit else "miss"]
				if cue == "tell":
					_check("%s, %.0f m: stepping off the line at the tell dodges" % [tier, d], not r.hit,
							"closest %.2f m, tell %.2f s, run %.1f m/s" % [r.closest, r.tell, r.speed])
				else:
					print("NOTE %s, %.0f m, stepping only once it runs: %s (closest %.2f m)" % [tier, d, "hit" if r.hit else "dodged", r.closest])
		table.append(row)
	for line in table:
		print(line)
	# The step works from the tell and not, up close, from the run: the hint has
	# to name the tell, or it teaches the move at the moment it fails.
	_check("the hint names the cue that dodges (the shield turning orange)",
			"orange" in String(GameState.MECHANIC_HINTS.get("shield_rush", "")), String(GameState.MECHANIC_HINTS.get("shield_rush", "")))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## One provoked rush at `dist`; the stand-in steps sideways REACT after `cue`.
func _rush(at: Vector3, dist: float, cue: String, cfg: Dictionary) -> Dictionary:
	var brute: EnemyBrute = (load(BRUTE) as PackedScene).instantiate()
	add_child(brute)
	brute.global_position = at + Vector3(0, 0.1, 0)
	brute.set("_reaction_mult", float(cfg["reaction_mult"]))
	brute.set("_speed_mult", float(cfg["speed_mult"]))
	brute.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	var player := CharacterBody3D.new()
	player.add_to_group("player")
	player.collision_layer = 2
	player.collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	player.add_child(cs)
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 500.0
	player.add_child(hp)
	add_child(player)
	hp.current_health = 500.0
	player.global_position = at + Vector3(0, 0.05, -dist)
	for i in 241:
		if brute.target == player:
			break
		await get_tree().physics_frame
	brute.hp.apply_damage(50.0, player)
	_provoke(brute)
	var out := {"hit": false, "closest": 99.0, "tell": 0.0, "speed": 0.0}
	var cued := -1
	var frame := 0
	var tell_frames := 0
	var ran := false
	while frame < 360:
		await get_tree().physics_frame
		frame += 1
		if brute.rush == EnemyBrute.Rush.TELL:
			tell_frames += 1
		if cued < 0 and ((cue == "tell" and brute.rush == EnemyBrute.Rush.TELL) or (cue == "run" and brute.rush == EnemyBrute.Rush.RUSH)):
			cued = frame
		if brute.rush == EnemyBrute.Rush.RUSH:
			ran = true
			out.speed = maxf(out.speed, Vector2(brute.velocity.x, brute.velocity.z).length())
			var flat := player.global_position - brute.global_position
			flat.y = 0.0
			out.closest = minf(out.closest, flat.length())
		var target_vx := WALK if cued >= 0 and frame - cued >= int(REACT * 60.0) else 0.0
		player.velocity = Vector3(move_toward(player.velocity.x, target_vx, ACCEL / 60.0), 0.0, 0.0)
		player.move_and_slide()
		if hp.current_health < 500.0 - 1.0:
			out.hit = true
		if ran and brute.rush != EnemyBrute.Rush.RUSH:
			break
	out.tell = tell_frames / 60.0
	_check("%s rush at %.0f m ran" % [cue, dist], ran)
	brute.queue_free()
	player.queue_free()
	for i in 4:
		await get_tree().physics_frame
	return out

## Hot enough to rush, at once: what it takes with a real gun is brute_provoke_probe.
func _provoke(brute: EnemyBrute) -> void:
	brute.set("_provoked", EnemyBrute.RUSH_PROVOKE)
	brute.set("_provoke_hold", EnemyBrute.PROVOKE_HOLD)
