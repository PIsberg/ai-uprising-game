extends Node3D
## Groove: a level that runs on its own music.
##   the clock keeps to the song, and finds it again after the song ran on without it
##   robots attack on their beats: every shooter of the arcade's roster is timed
##   in the break nobody attacks and everybody dances but who is busy; on the drop
##     whoever has you in its sights fires at once
##   a shot on the beat hits harder, and harder for each in a row; one off it ends the run
##   a shock floor's turn is a bar, and the level gives the mix back when it goes
##   godot --headless --path . --audio-driver Dummy res://tests/groove_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
const SHOOTERS := {"gunslinger": 9.0, "gunner": 9.0, "raptor": 9.0, "android": 9.0, "drone": 9.0, "sniper": 9.0, "moe": 9.0,
	"breaker": 9.0, "server": 2.0, "hunter": 2.0, "mauler": 2.0, "brute": 2.0, "ravager": 2.0, "vacuum": 9.0} ## and from how far.
	# Not timed: a REAPER's saw bites for as long as it touches you, and a RONIN answers what you do.
const EARLY := 0.14 ## of a beat either side

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _g: Groove

func _check(ok: bool, what: String, detail: String = "") -> void:
	print(("  ok   " if ok else "  FAIL ") + what + " " + detail)
	if not ok:
		_fails.append(what + " " + detail)

func _ready() -> void:
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(f: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not f.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

func _solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := (LevelBuilder.enemy_scene(kind) as PackedScene).instantiate() as EnemyBase
	add_child(e)
	e.global_position = at
	e.look_at(Vector3(_p.global_position.x, at.y, _p.global_position.z))
	return e

func _clear() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	await _ticks(3)

func _done() -> void:
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _run() -> void:
	seed(6)
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.set_state(GameState.State.PLAYING)
	add_to_group("holds_events") # no surprise event picks one of these robots
	_solid(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(_p)
	_p.global_position = Vector3(0, 0.1, 0)
	_p.set_physics_process(false) # held where the probe puts it
	_hp = _p.get("hp") as Damageable
	_hp.max_health = 1.0e6
	_hp.current_health = 1.0e6
	await _song()
	_g.follow = false # from here on the tests turn the clock
	await _shots()
	await _robots()
	await _break()
	_floor()
	_g.queue_free()
	await _ticks(2)
	_check(Groove.now == null and AudioBus.beat_mix == AudioBus.Mix.OWN and is_equal_approx(AudioBus.record_speed, 1.0),
		"it gives the mix back when it goes")
	await _arcade()
	_done()

func _song() -> void:
	print("[the song]")
	AudioBus.play_music("music_techno")
	_g = Groove.new()
	add_child(_g)
	# The audio runs on the wall clock whatever pace the probe has, so the two are
	# measured apart: first that the theme says where it is ...
	_g.follow = false
	var t := 0
	while AudioBus.music_time() <= 0.0 and t < 600:
		OS.delay_msec(10)
		await get_tree().process_frame
		t += 1
	var a0 := AudioBus.music_time()
	var w0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - w0 < 2000000:
		await get_tree().process_frame
	var ran := fposmod(AudioBus.music_time() - a0, 7.5)
	var wall := float(Time.get_ticks_usec() - w0) / 1.0e6
	# The Dummy driver mixes in lumps, and falls behind on a loaded machine.
	_check(a0 > 0.0 and ran > wall * 0.6 and ran < wall * 1.2, "the theme says where it is", "(%.2f s of it in %.2f s)" % [ran, wall])
	# ... then that the clock keeps to a song in the probe's own time.
	var disc := [2.2]
	_g.song = func() -> float: return fposmod(disc[0], 7.5)
	_g.follow = true
	get_tree().physics_frame.connect(func() -> void: disc[0] += get_physics_process_delta_time())
	await _ticks(30)
	var worst := 0.0
	var from := _g.beats
	var t0 := GameState.game_time()
	while GameState.game_time() - t0 < 4.0:
		await get_tree().physics_frame
		worst = maxf(worst, absf(wrapf(disc[0] * 128.0 / 60.0 - _g.beats, -2.0, 2.0)))
	var rate := (_g.beats - from) / 4.0 * 60.0
	_check(absf(rate - 128.0) < 4.0, "it runs at its tempo", "(%.1f bpm)" % rate)
	_check(worst < 0.08, "and stays with it", "(%.3f of a beat off at worst)" % worst)
	var was := _g.beats
	disc[0] += 3.1 # the pause menu
	await _ticks(20)
	_check(_g.beats > was, "it never runs back")
	var off := absf(wrapf(disc[0] * 128.0 / 60.0 - _g.beats, -2.0, 2.0))
	_check(off < 0.08, "it finds the song again, on the right beat of the bar", "(%.3f off)" % off)

## Puts the clock `part` of a beat past a beat outside the break.
func _set_beat(b: float) -> void:
	_g.beats = b

func _shots() -> void:
	print("[your shots]")
	_g.set_physics_process(false)
	_set_beat(8.0)
	var a := _g.judge(_p)
	_check(is_equal_approx(a, 1.5), "on the beat a shot is worth half as much again", "(%.2f)" % a)
	_check(is_equal_approx(_g.judge(_p), 1.5), "two on one beat are one step of the run")
	var got := []
	for i in 5:
		_set_beat(9.0 + i + (0.08 if i % 2 else -0.08))
		got.append(_g.judge(_p))
	_check(got == [1.75, 2.0, 2.25, 2.5, 2.5], "each in a row is worth more, up to two and a half", str(got))
	_set_beat(14.5)
	_check(is_equal_approx(_g.judge(_p), 1.0), "off the beat it is worth what it always was")
	_set_beat(15.0)
	_check(is_equal_approx(_g.judge(_p), 1.5), "and the run starts over")
	# The real gun: what a robot loses to a round, on and off the beat.
	var e := _robot("brute", Vector3(0, 0, -6))
	await _ticks(4)
	e.set_physics_process(false)
	e.hp.max_health = 1.0e5
	e.hp.current_health = 1.0e5
	var hits: Array[float] = []
	e.hp.damaged.connect(func(n: float, _s: Node) -> void: hits.append(n))
	var wm: WeaponManager = null
	for n in _p.find_children("*", "Node3D", true, false):
		if n is WeaponManager:
			wm = n
	var gun := wm.current
	var cam := get_viewport().get_camera_3d()
	cam.look_at(e.global_position + Vector3.UP * 1.0)
	gun.set("_active_camera", cam)
	gun.set("_active_shooter", _p)
	for b: float in [20.5, 21.0]:
		_set_beat(b)
		gun.call("_do_shot")
		await _ticks(3)
	_check(hits.size() == 2 and hits[1] > hits[0] * 1.3, "a round on the beat takes more off a robot", str(hits))
	_check(is_equal_approx(float(gun.get("_groove")), 1.0), "and nothing of it stays in the gun")
	var pocket := [0]
	GameState.in_the_pocket.connect(func() -> void: pocket[0] += 1)
	for i in 7:
		_set_beat(24.0 + i)
		_g.judge(_p)
		GameState.player_dealt_damage.emit(10.0, Vector3.ZERO, true, false)
	_check(pocket[0] == 1, "five robots in one run is IN THE POCKET, once", "(%d)" % pocket[0])
	await _clear()
	_g.set_physics_process(true)

## One shooter at a time in front of the player: where in the beat do its shots leave?
func _robots() -> void:
	print("[theirs]")
	for kind: String in SHOOTERS:
		_g.phrase = 100000 # no break in this one
		_set_beat(1.0)
		var e := _robot(kind, Vector3(0, 0.1, -SHOOTERS[kind]))
		await _ticks(3)
		e.hp.max_health = 1.0e5
		e.hp.current_health = 1.0e5
		e.target = _p
		e.set_state(EnemyBase.State.CHASE)
		var phases: Array[float] = []
		var on: Array[int] = []
		var was := 0.0
		var end := GameState.game_time() + 25.0
		var parts: Array[int] = []
		var quiet := 0.0
		var hurt := [0]
		var hook := func(_n: float, _s: Node) -> void: hurt[0] += 1
		_hp.damaged.connect(hook)
		while GameState.game_time() < end and phases.size() < 5:
			await get_tree().physics_frame
			if not is_instance_valid(e):
				break
			quiet += get_physics_process_delta_time()
			# The first round of a burst is what is on the beat.
			if (e.recoil > 0.9 and was <= 0.9) or (hurt[0] > 0 and SHOOTERS[kind] < 6.0):
				hurt[0] = 0
				if quiet > 0.35:
					phases.append(snappedf(wrapf(_g.beats, -0.5, 0.5), 0.01))
					on.append(int(roundf(_g.beats)) % 4)
					parts.append(Groove.part(e)) # a MOE's temper changes its pace
				quiet = 0.0
			was = e.recoil
		_hp.damaged.disconnect(hook)
		var off := 0
		for ph in phases:
			off += int(absf(ph) > EARLY)
		var wrong := 0
		for i in on.size():
			wrong += int(parts[i] != 1 and on[i] % 2 != (1 if parts[i] == 2 else 0))
		# One in four may be a move of another kind; a RAPTOR's strafing runs are up to half.
		var slack := 2 if kind == "raptor" else 4
		_check(phases.size() >= 2 and off * slack <= phases.size(), "%s fires on the beat" % kind, "part %s wind-up %.2f: %s on %s" % [parts, e.wind_up(), phases, on])
		_check(wrong * 2 < on.size() or kind == "raptor", "and most of it on its own ones")
		await _clear()

func _break() -> void:
	print("[the break]")
	_g.phrase = 32
	_g.rest = 4
	_set_beat(24.0)
	var squad: Array[EnemyBase] = []
	for x: float in [-6.0, -2.0, 2.0, 6.0]:
		squad.append(_robot("gunslinger", Vector3(x, 0.1, -9)))
	var stunned := _robot("android", Vector3(12, 0.1, -9))
	var idler := _robot("android", Vector3(30, 0.1, 60))
	idler.set_state(EnemyBase.State.IDLE)
	await _ticks(3)
	for e in squad:
		e.hp.max_health = 1.0e5
		e.hp.current_health = 1.0e5
		e.target = _p
		e.set_state(EnemyBase.State.CHASE)
	await _until(func() -> bool: return _g.to_drop() < 5.0, 8.0)
	stunned.emp_disable(6.0)
	var marks := [0, 0]
	var had := _g.drops
	_g.rested.connect(func() -> void: marks[0] += 1)
	_g.dropped.connect(func() -> void: marks[1] += 1)
	await _until(func() -> bool: return _g.resting, 3.0)
	await _ticks(2)
	_check(squad.all(func(e: EnemyBase) -> bool: return e.driver == _g), "in the break they stop to dance")
	_check(idler.driver == _g, "and so does one that has seen nobody")
	_check(stunned.driver == null, "but not one that is stunned")
	_check(float(AudioBus.call("music_layer_db", "drums")) <= -50.0, "the drums are out")
	var fired := 0
	var turned := 0.0
	var yaw := squad[0].rotation.y
	while _g.resting:
		for e in squad:
			fired += int(e.recoil > 0.9)
		turned = maxf(turned, absf(angle_difference(yaw, squad[0].rotation.y)))
		await get_tree().physics_frame
	_check(fired == 0, "nobody fires in it", "(%d)" % fired)
	_check(turned > 0.4, "they turn to the beat", "(%.2f rad)" % turned)
	var at := {}
	var t0 := GameState.game_time()
	while GameState.game_time() - t0 < 0.3:
		for e in squad:
			if e.recoil > 0.9 and not at.has(e):
				at[e] = GameState.game_time() - t0
		await get_tree().physics_frame
	_check(at.size() == squad.size(), "on the drop everyone fires", "(%d of %d, %s s after it)" % [at.size(), squad.size(), at.values()])
	_check(squad.all(func(e: EnemyBase) -> bool: return e.driver == null) and idler.driver == null, "and has its own mind back")
	_check(marks == [1, 1] and _g.drops == had + 1, "one break, one drop", str(marks))
	await _clear()

func _floor() -> void:
	print("[the floor]")
	var f := ShockFloor.new()
	add_child(f)
	var seen := []
	for b: float in [0.1, 1.9, 2.1, 3.9, 4.1, 6.1]:
		f.set("_t", f.call("_beat_time", b))
		seen.append([f.active_group(), f.tile_state(0, 0) if f.active_group() == 0 else f.tile_state(1, 0)])
	var w := ShockFloor.Tile.WARN
	var z := ShockFloor.Tile.ZAP
	_check(seen == [[0, w], [0, w], [0, z], [0, z], [1, w], [1, z]], "two beats of glow, two of arc, then the other tiles", str(seen))
	f.queue_free()

func _arcade() -> void:
	print("[the arcade]")
	_p.queue_free()
	var lvl: Node = (load("res://scenes/levels/level_neon.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _ticks(20)
	_check(is_instance_valid(Groove.now), "Neon Arcade runs on its music")
	_check(AudioBus.get("_current_music_id") == "music_techno", "and on the theme the tempo is for")
	if is_instance_valid(Groove.now):
		Groove.now.follow = false
		Groove.now.beats = 27.5
		await _until(func() -> bool: return Groove.now.resting, 3.0)
		await _ticks(3)
		var n := 0
		var all := 0
		for e in get_tree().get_nodes_in_group("enemy"):
			all += 1
			n += int(e is EnemyBase and (e as EnemyBase).driver == Groove.now)
		_check(n >= 2 and n == all, "everybody in the arcade dances", "(%d of %d)" % [n, all])
	LevelIds.unload(lvl)
	await _ticks(3)
