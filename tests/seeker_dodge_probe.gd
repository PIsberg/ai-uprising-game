extends Node3D
## Probe: does the advice about the SEEKER's dive work? (#492) A stand-in with the
## real walk speed and ground acceleration (player.gd 5.5 m/s, 18 m/s2) meets one
## dive per move, on each tier's multipliers, from 8, 6 and 4 m:
##   stand, strafe - does nothing, or walks on in a straight line: takes the blast;
##   step, reverse - from standing or strafing, changes direction a human 0.25 s
##          after the line is fixed and lights up (DiveLane): dodges from 8 and
##          6 m on every tier. From 4 m it takes a dash: printed, not asserted;
##   late_step, late_reverse - the same 0.25 s after it launches, which is what
##          the codex used to say. It never worked and still does not: printed.
## The lit lane is there from the lock on, lies along the dive and is as wide as
## the dive can hurt. A hit costs 18 to 24.
##   godot --headless --path . --audio-driver Dummy res://tests/seeker_dodge_probe.tscn

const SEEKER := "res://scenes/enemies/seeker.tscn"
const WALK := 5.5    ## player.gd walk_speed
const ACCEL := 18.0  ## player.gd acceleration (on the floor)
const REACT := 0.25  ## seconds from cue to the first frame of the move
const TIERS := ["EASY", "NORMAL", "HARD"]
const MOVES := ["stand", "strafe", "step", "reverse", "late_step", "late_reverse"]
const DISTS := [8.0, 6.0, 4.0]

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4800, 1, 200)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	_run.call_deferred()

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	await get_tree().create_timer(3.5).timeout
	var x := -2300.0
	var lanes := 0
	var dives := 0
	for tier in TIERS:
		var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[GameState.Difficulty.get(tier)]
		for move: String in MOVES:
			var row := "NOTE %-6s %-12s" % [tier, move]
			for d: float in DISTS:
				x += 40.0
				var r := await _dive(Vector3(x, 0, 0), d, move, cfg)
				row += "  %.0fm: %4.1f dmg, closest %.2f" % [d, r.dmg, r.closest]
				if move in ["stand", "strafe"]:
					_check("%s, %.0f m: %s is hit" % [tier, d, move], r.dmg >= 18.0 and r.dmg <= 24.0, "%.1f" % r.dmg)
				elif move in ["step", "reverse"] and d >= 6.0:
					_check("%s, %.0f m: %s when the line lights up dodges" % [tier, d, move], r.dmg == 0.0, "closest %.2f m" % r.closest)
				lanes += int(r.lane)
				dives += 1
			print(row)
	# Shot down as it arms: the floor goes dark with it.
	var bot: EnemySeeker = (load(SEEKER) as PackedScene).instantiate()
	add_child(bot)
	bot.global_position = Vector3(x + 40.0, 1, 0)
	bot.target = bot
	bot._dive = EnemySeeker.Dive.ARM
	bot._dive_aim = bot.global_position + Vector3(0, 0, 8)
	bot._lock_line()
	var lit := get_tree().get_nodes_in_group("dive_lane").size()
	bot.hp.apply_damage(1e4, self)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("shot down, its lane goes dark", lit == 1 and get_tree().get_nodes_in_group("dive_lane").is_empty(), "%d lit" % lit)
	_check("every dive lit its lane along the line it flew", lanes == dives and dives > 50, "%d of %d" % [lanes, dives])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _dive(at: Vector3, dist: float, move: String, cfg: Dictionary) -> Dictionary:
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
	var bot: EnemySeeker = (load(SEEKER) as PackedScene).instantiate()
	bot.set("_reaction_mult", float(cfg["reaction_mult"]))
	bot.set("_speed_mult", float(cfg["speed_mult"]))
	bot.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	add_child(bot)
	bot.global_position = at + Vector3(0, 1.0, 0)
	var out := {"dmg": 0.0, "closest": 99.0, "lane": false}
	var lane: DiveLane = null
	var moving := move == "strafe" or move.ends_with("reverse")
	if moving:
		player.velocity.x = WALK
	var cued := -1
	var frame := 0
	while frame < 420:
		await get_tree().physics_frame
		frame += 1
		var alive := is_instance_valid(bot) and not bot.is_queued_for_deletion()
		if alive:
			if lane == null and bot._dive == EnemySeeker.Dive.ARM:
				lane = get_tree().get_first_node_in_group("dive_lane") as DiveLane
			if bot._dive == EnemySeeker.Dive.DIVE:
				if is_instance_valid(lane):
					var along := (-lane.global_basis.z).dot(Vector3(bot._dive_dir.x, 0, bot._dive_dir.z).normalized())
					out.lane = along > 0.99 and is_equal_approx((lane.mesh as PlaneMesh).size.x, EnemySeeker.DIVE_FUSE * 2.0)
				out.closest = minf(out.closest, bot.global_position.distance_to(player.global_position))
			if cued < 0 and ((not move.begins_with("late") and bot._dive == EnemySeeker.Dive.ARM and bot._dive_t <= EnemySeeker.DIVE_COMMIT) or bot._dive == EnemySeeker.Dive.DIVE):
				cued = frame
		var vx := WALK if moving else 0.0
		if cued >= 0 and frame - cued >= int(REACT * 60.0):
			if move.ends_with("step"):
				vx = WALK
			elif move.ends_with("reverse"):
				vx = -WALK
		player.velocity = Vector3(move_toward(player.velocity.x, vx, ACCEL / 60.0), 0.0, 0.0)
		player.move_and_slide()
		if not alive or bot._dive == EnemySeeker.Dive.RECOVER:
			break
	out.dmg = 500.0 - hp.current_health
	if is_instance_valid(bot):
		bot.queue_free()
	player.queue_free()
	for n in get_tree().get_nodes_in_group("dive_lane"):
		n.queue_free()
	for i in 4:
		await get_tree().physics_frame
	return out
