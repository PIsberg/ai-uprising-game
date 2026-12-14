extends Node3D
## Probe: the pause menu pauses gameplay timers. SceneTree.create_timer runs
## through a pause unless it is made with process_always = false, and 90 timers
## in the game's scripts were made with the default. So, in the pause menu:
## a spawner's delayed robot still warped in, the Swarm Launcher's SALVO kept
## rippling rounds out of the magazine, the respawn grace ran out, boss attack
## sequences and horde waves ran on (#395 follow-up).
##   - a spawner with a 0.5 s delay, paused at once for 1.5 s, has spawned
##     nothing; unpaused, its robot arrives;
##   - a SALVO started and then paused for 1 s spends no more rounds; unpaused,
##     it carries on;
##   - every create_timer call under scripts/ outside the UI, editor and
##     cutscene code passes process_always explicitly (a convention check, so
##     a new gameplay timer cannot quietly take the run-through-pause default).
##   godot --headless --path . --audio-driver Dummy res://tests/pause_timers_probe.tscn

var ok := true
const SKIP_DIRS := ["res://scripts/ui", "res://scripts/editor", "res://scripts/cutscene"]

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

func _robots() -> int:
	return get_tree().get_nodes_in_group("enemy").size()

func _run() -> void:
	var holder := Node3D.new() # gameplay lives under a pausable node
	holder.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(holder)
	var floor_body := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(80, 1, 80)
	fcs.shape = fb
	floor_body.add_child(fcs)
	floor_body.position = Vector3(0, -0.5, 0)
	holder.add_child(floor_body)
	for i in 20:
		await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)

	# 1. A delayed spawn.
	var n0 := _robots()
	var sp := EnemySpawner.new()
	sp.enemy_scene = LevelBuilder.enemy_scene("android")
	sp.spawn_on_ready = true
	sp.spawn_delay = 0.5
	holder.add_child(sp)
	sp.global_position = Vector3(10, 0.1, 0)
	get_tree().paused = true
	await _real(1.5)
	var while_paused := _robots() - n0
	get_tree().paused = false
	for i in 12:
		await _real(0.25)
	var after := _robots() - n0
	_check("a spawner's delayed robot does not arrive in the pause menu", while_paused == 0, "%d spawned while paused" % while_paused)
	_check("and arrives once play resumes", after >= 1, "%d" % after)

	# 2. A SALVO.
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.global_position = Vector3(0, 1.5, 0)
	var w: Weapon = (load("res://scenes/weapons/swarm.tscn") as PackedScene).instantiate()
	holder.add_child(w)
	await get_tree().process_frame
	w.mag = w.data.mag_size
	w._cooldown = 0.0
	w.try_alt_fire(true, 1.0 / 60.0, cam, null)
	w.try_alt_fire(false, 1.0 / 60.0, cam, null)
	var started := w.mag
	get_tree().paused = true
	await _real(1.0)
	var paused_mag := w.mag
	get_tree().paused = false
	await _real(1.0)
	_check("a SALVO spends no rounds in the pause menu", paused_mag == started, "%d -> %d while paused (mag %d)" % [started, paused_mag, w.data.mag_size])
	_check("and carries on once play resumes", w.mag < paused_mag, "%d -> %d" % [paused_mag, w.mag])

	# 3. Convention: every gameplay create_timer says whether it runs in pause.
	var bare: Array = []
	_scan("res://scripts", bare)
	_check("every gameplay create_timer passes process_always", bare.is_empty(), "%d bare: %s" % [bare.size(), ", ".join(bare.slice(0, 8))])

	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

func _scan(dir: String, out: Array) -> void:
	if dir in SKIP_DIRS:
		return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			var path := dir + "/" + f
			var lines := FileAccess.get_file_as_string(path).split("\n")
			for i in lines.size():
				var line: String = lines[i]
				var at := line.find("create_timer(")
				if at < 0 or line.strip_edges().begins_with("#"):
					continue
				if _arg_count(line, at + "create_timer(".length()) < 2:
					out.append("%s:%d" % [path.trim_prefix("res://scripts/"), i + 1])
	for d in DirAccess.get_directories_at(dir):
		_scan(dir + "/" + d, out)

## Top-level arguments in the call whose "(" ends just before index `from`.
func _arg_count(line: String, from: int) -> int:
	var depth := 0
	var n := 1
	for i in range(from, line.length()):
		var c := line[i]
		if c == "(":
			depth += 1
		elif c == ")":
			if depth == 0:
				return n
			depth -= 1
		elif c == "," and depth == 0:
			n += 1
	return n
