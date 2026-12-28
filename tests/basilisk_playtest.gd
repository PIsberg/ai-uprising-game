extends Node3D
## ROKO'S BASILISK measured. On a bare floor a bot has something to shoot at in a new direction
## every 2 to 4 s, all through the event, and
##   ignores   goes on shooting at that
##   averts    turns away from what slides in once it has seen it for `r` s, and back after 1 s
##   stares    looks at it until it is real, then shoots it (90 damage a second) and steps aside
##   forgets   makes it real, then turns its back on it and steps aside when it rattles
##   freezes   makes it real, turns its back and stands there
## How real it got, how it ended, what it did, and how much of the time the bot had its eye on
## what it was there for, by difficulty. Then real levels: whether it is to be seen there, whether
## it reaches somebody, and what it costs. Fails on NORMAL if ignoring it does not make it real,
## if averting does, if shooting or forgetting it does not end it, or if standing is no worse.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/basilisk_playtest.tscn -- [runs=4] [tier=1] [bots] [levels=gpt,desert]

const LevelIds := preload("res://tests/level_ids.gd")
const PLAYER := preload("res://scenes/player/player.tscn")
const TIERS := ["EASY", "NORMAL", "HARD"]
const STEP := 6.5              ## m/s
const TURN := 300.0            ## degrees/s

var runs := 4
var tiers: Array[int] = [0, 1, 2]
var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "mistral", "neon", "assembly", "titan", "sublevel"]
var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _b: Basilisk
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("runs="):
			runs = int(a.substr(5))
		elif a.begins_with("tier="):
			tiers = [int(a.substr(5))]
		elif a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a == "bots":
			_levels = []
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	var rig := Node3D.new()
	add_child(rig)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(400, 1, 400)
	cs.shape = bs
	body.add_child(cs)
	body.position.y = -0.5
	rig.add_child(body)
	_p = PLAYER.instantiate()
	rig.add_child(_p)
	_hp = _p.get("hp")
	_hp.max_health = 100000.0
	await _frames(30)
	for t in tiers:
		for how: Array in [["ignores", 0.0], ["averts", 0.2], ["averts", 0.4], ["stares", 0.3], ["forgets", 0.3], ["freezes", 0.0]]:
			await _kind(t, how[0], how[1])
	rig.queue_free()
	await _frames(3)
	if not _levels.is_empty():
		await _tour()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _yaw_to(at: Vector3) -> float:
	var d := at - (_p.get("camera") as Camera3D).global_position
	return atan2(-d.x, -d.z)

func _look(yaw: float, pitch: float) -> void:
	var by := deg_to_rad(TURN) / 60.0
	_p.rotation.y = rotate_toward(_p.rotation.y, yaw, by)
	var head := _p.get("head") as Node3D
	head.rotation.x = move_toward(head.rotation.x, pitch, by)

func _kind(tier: int, how: String, r: float) -> void:
	GameState.difficulty = tier
	var ends := {}
	var worst := 0.0
	var made := 0
	var hurt := 0.0
	var secs := 0.0
	var bites := 0
	var on_task := 0
	var ticks := 0
	for run in runs:
		_rng.seed = 100 * tier + run
		_hp.current_health = _hp.max_health
		_p.global_position = Vector3(0, 0.1, 0)
		_b = Basilisk.new()
		add_child(_b)
		_b.rng.seed = 31 * tier + run
		var end := [""]
		var got := [0]
		_b.ended.connect(func(h: String) -> void: end[0] = h)
		_b.bit.connect(func(_w: Node3D) -> void: got[0] += 1)
		var task := 0.0
		var task_t := 0.0
		var saw := 0.0
		var away := 0.0
		var away_yaw := 0.0
		var gun := 0.0
		var lit := 0.0
		var dodge := 0.0
		var side := Vector3.ZERO
		var was_real := false
		for i in 60 * 130:
			await get_tree().physics_frame
			if end[0] != "":
				break
			ticks += 1
			secs += 1.0 / 60.0
			task_t -= 1.0 / 60.0
			if task_t <= 0.0:
				task_t = _rng.randf_range(2.0, 4.0)
				task = _p.rotation.y + _rng.randf_range(-1.6, 1.6)
			var is_real := _b.state == Basilisk.Is.REAL
			was_real = was_real or is_real
			var yaw := task
			var pitch := 0.0
			var off := absf(angle_difference(_p.rotation.y, _yaw_to(_b.global_position)))
			match how:
				"averts":
					away -= 1.0 / 60.0
					saw = saw + 1.0 / 60.0 if (_b.here or is_real) and off < deg_to_rad(30.0) else 0.0
					if saw > r and away <= 0.0:
						away = 1.0
						away_yaw = _yaw_to(_b.global_position) + signf(angle_difference(_yaw_to(_b.global_position), _p.rotation.y)) * 1.9
					if away > 0.0:
						yaw = away_yaw
				"stares":
					if _b.here or is_real:
						yaw = _yaw_to(_b.global_position)
						var d := _b.global_position - (_p.get("camera") as Camera3D).global_position
						pitch = atan2(d.y, Vector2(d.x, d.z).length())
				"forgets", "freezes":
					if is_real:
						yaw = _yaw_to(_b.global_position) + PI
					elif _b.here:
						yaw = _yaw_to(_b.global_position)
			_look(yaw, pitch)
			if absf(angle_difference(_p.rotation.y, task)) < 0.2:
				on_task += 1
			gun -= 1.0 / 60.0
			if gun <= 0.0 and how in ["ignores", "averts", "stares"]:
				gun = 0.15
				if is_real and off < 0.12:
					_b.hp.apply_damage(90.0 * 0.15, _p)
				elif not is_real:
					_b._on_fired(null, _p)
			# The rattle can be heard, and the line is seen: r s after it stops following, aside.
			var struck := is_real and (_b.move == Basilisk.Move.STRIKE or (_b.move == Basilisk.Move.REAR and _b._move_t < Basilisk.LOCK))
			lit = lit + 1.0 / 60.0 if struck else 0.0
			if how in ["stares", "forgets", "averts"] and lit > r - 0.15 and dodge <= 0.0 and struck: # the rattle has said that it comes
				dodge = 0.35
				side = (_b._aim - _b.global_position).cross(Vector3.UP).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
			if dodge > 0.0:
				dodge -= 1.0 / 60.0
				_p.global_position += side * STEP / 60.0
			if _p.global_position.length() > 120.0:
				_p.global_position = Vector3(0, 0.1, 0)
		ends[end[0]] = int(ends.get(end[0], 0)) + 1
		worst += _b.most
		bites += got[0]
		hurt += _hp.max_health - _hp.current_health
		if was_real:
			made += 1
		_b.queue_free()
		await _frames(3)
	var name := "%s %s" % [how, ("%.1f" % r) if how == "averts" else ""]
	print("%-6s %-12s real in %d of %d, %.2f at most, on its own business %2d %%, %3.0f s, %.1f bites for %3.0f, %s" % [
			TIERS[tier], name, made, runs, worst / runs, 100 * on_task / maxi(ticks, 1), secs / runs, float(bites) / runs, hurt / runs, ends])
	if tier != 1:
		return
	match how:
		"ignores":
			if made * 4 < runs * 3:
				_fails.append("ignoring it is safe (%d of %d)" % [made, runs])
		"averts":
			if r < 0.3 and made > 0:
				_fails.append("whoever turns away in %.1f s still makes it (%d of %d)" % [r, made, runs])
		"stares":
			if int(ends.get("killed", 0)) < runs:
				_fails.append("it cannot be shot in time: %s" % ends)
		"forgets":
			if int(ends.get("forgotten", 0)) < runs or bites > runs:
				_fails.append("it cannot be forgotten: %s, %d bites" % [ends, bites])
		"freezes":
			if bites < runs * 2:
				_fails.append("standing there is free: %d bites" % bites)

# ---------- real levels ----------

func _tour() -> void:
	GameState.difficulty = 1
	for id in _levels:
		_rng.seed = 5
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		await _frames(40)
		_p = GameState.primary_player() as CharacterBody3D
		_hp = _p.get("hp")
		_hp.max_health = 100000.0
		for e in get_tree().get_nodes_in_group("enemy"):
			e.process_mode = Node.PROCESS_MODE_DISABLED
		var at := LevelIds.places(_p.get_world_3d(), _p.global_position, 8)
		var seen := 0
		var looks := 0
		var bitten := 0
		var most := 0
		for spot in at:
			_p.global_position = spot + Vector3.UP * 0.1
			_p.velocity = Vector3.ZERO
			_p.rotation.y = _rng.randf() * TAU
			(_p.get("head") as Node3D).rotation.x = 0.0
			_hp.current_health = _hp.max_health
			_b = Basilisk.new()
			add_child(_b)
			var got := [0]
			_b.bit.connect(func(_w: Node3D) -> void: got[0] += 1)
			await _frames(100)
			_b._t = 5.0
			_b._yaw = _p.rotation.y + 0.3
			await _frames(70)
			for k in 20:
				await get_tree().physics_frame
				looks += 1
				if _b.gazed > 0.0:
					seen += 1
			_b.real = 1.0
			_b._wake()
			for k in 60 * 11:
				_b.real = 1.0
				var t0 := Time.get_ticks_usec()
				_b._physics_process(1.0 / 60.0)
				most = maxi(most, Time.get_ticks_usec() - t0)
				await get_tree().physics_frame
				if got[0] > 0:
					break
			if got[0] > 0:
				bitten += 1
			_b.queue_free()
			await _frames(2)
		print("%-11s seen %3d %% of the time it is in the middle, reached somebody at %d of %d places, %.2f ms at most" % [
				id, 100 * seen / maxi(looks, 1), bitten, at.size(), most / 1000.0])
		if at.size() >= 4 and (seen * 2 < looks or bitten * 2 < at.size()):
			_fails.append("%s is no place for it" % id)
		LevelIds.unload(lvl)
		await _frames(5)
