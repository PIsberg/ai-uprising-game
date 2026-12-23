extends Node3D
## Probe: the DRONE's STRAFING RUN (EnemyDrone._tick_run). Its dive used to be
## a swoop with the ordinary shots still coming; now the dive is the attack:
##   - the plain drone strafes, a subclass built on it (QUANTIZER) does not;
##   - when a dive starts the eye flares and nothing is fired for STRAFE_LEAD;
##   - then exactly STRAFE_SHOTS rounds leave the muzzle, STRAFE_GAP apart;
##   - their lines meet the floor in a row walking at the player: the first
##     STRAFE_SHORT short, each one nearer, the last on the player;
##   - no ordinary shot is fired during the dive (the run is all it fires);
##   - out of a dive it fires its ordinary single shots at the player again;
##   - the eye's warning takes the difficulty tier (#485): STRAFE_LEAD was 0.25 s
##     on EASY as on HARD. With EASY's reaction multiplier the first round comes
##     later than with NORMAL's, and HARD keeps at least 0.85 of STRAFE_LEAD.
##   - the row is seen before it falls (#485): from the first tick of the warning a
##     laser runs from the eye to the floor at the row's near end, walks at the
##     player, is where each round then lands, and is out with the dive or an EMP;
##   - it is heard before it falls (#485): a siren rides on the diving drone, its
##     climb of more than an octave ends as the first round leaves on every tier, it goes
##     quiet with the dive, an EMP or a kill, and it is not the hum;
##   - six drones whose dives come due together start them one after the other.
## Timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/drone_strafe_probe.tscn

var ok := true
var shots: Array = [] ## [frame, origin, velocity] per projectile added
var frame := 0

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(160, 1, 160)
	cs.shape = box
	sb.add_child(cs)
	sb.position.y = -0.5
	add_child(sb)
	_run.call_deferred()

func _physics_process(_delta: float) -> void:
	frame += 1

func _on_node(n: Node) -> void:
	if n.has_method("launch") and n is Node3D:
		_note.call_deferred(n, frame)

func _note(n: Node3D, at: int) -> void:
	if is_instance_valid(n):
		shots.append([at, n.global_position, n.get("_velocity")])

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var q: Node = (load("res://scenes/enemies/quantizer.tscn") as PackedScene).instantiate()
	add_child(q)
	q.global_position = Vector3(40, 3, 40)
	var drone: EnemyDrone = (load("res://scenes/enemies/drone.tscn") as PackedScene).instantiate()
	add_child(drone)
	drone.global_position = Vector3(0, 2.5, 0)
	var player := CharacterBody3D.new()
	player.add_to_group("player")
	player.collision_layer = 2
	var pcs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	pcs.shape = cap
	pcs.position.y = 0.9
	player.add_child(pcs)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 5000.0
	player.add_child(d)
	add_child(player)
	d.current_health = 5000.0
	player.global_position = Vector3(0, 0, -11)
	await get_tree().physics_frame
	_check("the plain drone strafes", drone._strafing)
	_check("a subclass built on it does not", not q.get("_strafing"))
	q.queue_free()
	# Into the fight, with the dive held off.
	drone._dive_timer = 999.0
	for i in 600:
		await get_tree().physics_frame
		if drone.state == EnemyBase.State.ATTACK:
			break
	_check("the drone is fighting the player", drone.state == EnemyBase.State.ATTACK and drone.target == player)
	get_tree().node_added.connect(_on_node)
	# Ordinary fire, no dive.
	shots.clear()
	for i in 90:
		await get_tree().physics_frame
	await get_tree().process_frame
	var plain := shots.size()
	var on_player := shots.all(func(s) -> bool: return _line_miss(s, player) < 1.2)
	_check("out of a dive it fires single shots at the player", plain >= 2 and on_player, "%d shots" % plain)
	# The dive.
	var eye: OmniLight3D = drone.get_node("Eye/EyeLight")
	var calm := eye.light_energy
	shots.clear()
	drone._attack_timer = 0.0
	drone._dive_timer = 0.0
	var start := frame
	var flare := 0.0
	for i in 4:
		await get_tree().physics_frame
		await get_tree().process_frame
		flare = maxf(flare, eye.light_energy)
	_check("a dive starts", drone._diving)
	_check("the eye flares before any round", flare > 3.5 and shots.is_empty(), "%.1f against %.1f calm, %d rounds" % [flare, calm, shots.size()])
	var tip0 := _tip()
	var off := 0.0
	var seen_shots := 0
	while drone._diving and frame - start < 120:
		await get_tree().physics_frame
		await get_tree().process_frame
		if shots.size() > seen_shots:
			seen_shots = shots.size()
			if seen_shots < EnemyDrone.STRAFE_SHOTS: # the last is at the chest, scattered
				off = maxf(off, _tip().distance_to(_floor_point(shots[seen_shots - 1])))
	await get_tree().process_frame
	var near := Vector2(tip0.x - player.global_position.x, tip0.z - player.global_position.z).length()
	_check("the laser is on the row's near end before any round", absf(near - EnemyDrone.STRAFE_SHORT) < 0.8, "%.1f m short" % near)
	_check("the rounds land where it points", seen_shots == EnemyDrone.STRAFE_SHOTS and off < 0.9, "%.2f m off at most" % off)
	for i in 4:
		await get_tree().physics_frame
	_check("and it is out after the dive", _tip() == Vector3.INF)
	_check("the run is exactly STRAFE_SHOTS rounds", shots.size() == EnemyDrone.STRAFE_SHOTS, str(shots.size()))
	if shots.size() == EnemyDrone.STRAFE_SHOTS:
		var first: float = (shots[0][0] - start) / 60.0
		_check("nothing is fired for STRAFE_LEAD", absf(first - EnemyDrone.STRAFE_LEAD) < 0.07, "first round at %.2f s" % first)
		var gaps_ok := true
		for i in range(1, shots.size()):
			if absf((shots[i][0] - shots[i - 1][0]) / 60.0 - EnemyDrone.STRAFE_GAP) > 0.05:
				gaps_ok = false
		_check("the rounds are STRAFE_GAP apart", gaps_ok, str(shots.map(func(s) -> int: return s[0] - start)))
		var miss: Array = shots.map(func(s) -> float: return _floor_miss(s, player))
		var walking := true
		for i in range(1, miss.size()):
			if i < miss.size() - 1 and miss[i] >= miss[i - 1] - 0.5:
				walking = false
		_check("the first lands STRAFE_SHORT short", absf(miss[0] - EnemyDrone.STRAFE_SHORT) < 0.8, "%.1f m" % miss[0])
		_check("each lands nearer than the last", walking, str(miss))
		var last_miss := _line_miss(shots[shots.size() - 1], player)
		_check("the last is on the player", last_miss < 1.2, "%.1f m off the chest" % last_miss)
		# Short of the player on the drone's side, not past them.
		var p0 := _floor_point(shots[0])
		_check("the row starts on the drone's side of the player", p0.z > player.global_position.z + 1.5, "z %.1f" % p0.z)
	# The tier (#485): the same drone dives again under each tier's reaction
	# multiplier (read when a dive starts), the first round timed from the start.
	var lead := {}
	var late := 0.0
	_siren_checks()
	for tier: int in [GameState.Difficulty.EASY, GameState.Difficulty.NORMAL, GameState.Difficulty.HARD]:
		drone._reaction_mult = float(GameState.DIFFICULTY_CONFIG[tier]["reaction_mult"])
		while drone._diving:
			await get_tree().physics_frame
		await get_tree().process_frame
		shots.clear()
		drone._attack_timer = 999.0
		drone._dive_timer = 0.0
		var t0 := frame
		var top := -1.0 # s from the dive's start to the top of the siren's climb
		while (drone._diving or frame - t0 < 3) and frame - t0 < 120:
			await get_tree().physics_frame
			var s: AudioStreamPlayer3D = drone.get("_siren")
			if top < 0.0 and s and s.playing:
				top = (frame - t0) / 60.0 + (EnemyDrone.STRAFE_LEAD - s.get_playback_position()) / s.pitch_scale
		await get_tree().process_frame
		lead[tier] = (shots[0][0] - t0) / 60.0 if not shots.is_empty() else -1.0
		drone._dive_timer = 999.0
		late = maxf(late, absf(top - lead[tier]) if top >= 0.0 else INF)
		var s: AudioStreamPlayer3D = drone.get("_siren")
		_check("tier %d: the siren is quiet after the dive" % tier, s != null and not s.playing)
	_check("the siren tops out as the first round leaves, on every tier", late < 0.08, "%.2f s off at most" % late)
	while drone._diving:
		await get_tree().physics_frame
	drone._dive_timer = 0.0
	for i in 4:
		await get_tree().physics_frame
	var lit := _tip() != Vector3.INF
	var siren: AudioStreamPlayer3D = drone.get("_siren")
	var loud := siren != null and siren.playing
	drone.emp_disable(1.0)
	for i in 4:
		await get_tree().physics_frame
	_check("an EMP puts it out", lit and _tip() == Vector3.INF, "lit before: %s" % lit)
	_check("and silences the siren", loud and not siren.playing, "heard before: %s" % loud)
	for i in 90:
		await get_tree().physics_frame
	while drone._diving:
		await get_tree().physics_frame
	drone._dive_timer = 999.0
	var E := GameState.Difficulty.EASY
	var N := GameState.Difficulty.NORMAL
	var H := GameState.Difficulty.HARD
	print("  lead EASY %.2f  NORMAL %.2f  HARD %.2f s" % [lead[E], lead[N], lead[H]])
	_check("EASY's eye warns longer than NORMAL's", lead[N] > 0.0 and lead[E] > lead[N] + 0.07, "%.2f vs %.2f s" % [lead[E], lead[N]])
	_check("HARD keeps most of STRAFE_LEAD", lead[H] >= EnemyDrone.STRAFE_LEAD * 0.85 - 0.03, "%.2f s" % lead[H])
	get_tree().node_added.disconnect(_on_node)
	# A pack (#485): six drones whose dives all come due on the same tick.
	drone._dive_timer = 999.0
	var six: Array = []
	for i in 6:
		var e: EnemyDrone = (load("res://scenes/enemies/drone.tscn") as PackedScene).instantiate()
		add_child(e)
		var a := TAU * i / 6.0
		e.global_position = player.global_position + Vector3(cos(a) * 11.0, 2.5, sin(a) * 11.0)
		e.target = player
		e.set_state(EnemyBase.State.ATTACK)
		e._dive_timer = 999.0
		six.append(e)
	for i in 30:
		await get_tree().physics_frame
	for e in six:
		e._dive_timer = 0.0
	var dived := {} # drone -> frame its first dive started
	var from := frame
	while dived.size() < 6 and frame - from < 60 * 6:
		await get_tree().physics_frame
		for e in six:
			if e.state != EnemyBase.State.ATTACK:
				e.set_state(EnemyBase.State.ATTACK)
			if e._diving and not dived.has(e):
				dived[e] = frame
	var starts: Array = dived.values()
	starts.sort()
	var nearest := INF
	for i in range(1, starts.size()):
		nearest = minf(nearest, (starts[i] - starts[i - 1]) / 60.0)
	_check("six drones due at once all get their dive", starts.size() == 6, "%d in %.1f s" % [starts.size(), (frame - from) / 60.0])
	# Whatever the clock reads: a second claim on the same tick is refused.
	var both := 0
	var clock_was: float = GameState._game_time
	for i in 2000:
		GameState._game_time = 1.0 + i * 0.01637 # (t + 0.5) - t rounds up just below 4, 8, 16, 32
		EnemyDrone._next_run.clear()
		var first: bool = six[0]._run_free()
		if first and six[1]._run_free():
			both += 1
	GameState._game_time = clock_was
	_check("two never claim the same run, whatever the clock reads", both == 0, "%d of 2000 times" % both)
	_check("one after the other, so the rows can be read", nearest > 0.45, "%.2f s between the closest two" % nearest)
	# A kill in mid-dive.
	var dead: EnemyDrone = six[0]
	dead._diving = false
	EnemyDrone._next_run.clear()
	for e in six:
		e._dive_timer = 999.0
	dead._dive_timer = 0.0
	for i in 4:
		await get_tree().physics_frame
	siren = dead.get("_siren")
	loud = siren != null and siren.playing
	dead.hp.apply_damage(9999.0, player)
	_check("a kill silences it", loud and (not is_instance_valid(siren) or not siren.playing), "heard before: %s" % loud)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## The siren itself: a climb of more than an octave up to STRAFE_LEAD, then down.
func _siren_checks() -> void:
	var s := AudioBus.synth("drone_dive") as AudioStreamWAV
	_check("the dive has a sound of its own", s != null)
	if s == null:
		return
	var foot := _pitch(s, 0.02, 0.06)
	var top := _pitch(s, EnemyDrone.STRAFE_LEAD - 0.04, EnemyDrone.STRAFE_LEAD)
	var end := _pitch(s, 0.55, 0.6)
	_check("it climbs to the first round and falls after it", top > foot * 2.2 and end < top * 0.75, "%.0f, %.0f, %.0f Hz" % [foot, top, end])
	_check("where a laptop can play it", foot > 200.0, "%.0f Hz at its lowest" % foot)

## Pitch between two times, from the strongest autocorrelation lag (150 Hz to 2 kHz).
func _pitch(s: AudioStreamWAV, from: float, to: float) -> float:
	var a := int(from * s.mix_rate)
	var n := int((to - from) * s.mix_rate)
	var best := 0.0
	var at := 1
	var scores := PackedFloat32Array()
	for lag in range(s.mix_rate / 2000, s.mix_rate / 150):
		var sum := 0.0
		for i in range(0, n, 2):
			sum += s.data.decode_s16((a + i) * 2) * float(s.data.decode_s16((a + i + lag) * 2))
		scores.append(sum)
		best = maxf(best, sum)
	for i in range(1, scores.size() - 1): # the first peak near the best: a multiple of the period scores as well
		if scores[i] > best * 0.85 and scores[i] >= scores[i - 1] and scores[i] >= scores[i + 1]:
			at = i + s.mix_rate / 2000
			break
	return s.mix_rate / float(at)

## Where the laser ends, INF while none is lit.
func _tip() -> Vector3:
	for n in get_tree().get_nodes_in_group("aim_laser"):
		if (n as Node3D).is_visible_in_tree():
			return (n.get_node("Tip") as Node3D).global_position
	return Vector3.INF

## Where a round's line meets the floor.
func _floor_point(s: Array) -> Vector3:
	var o: Vector3 = s[1]
	var v: Vector3 = s[2]
	if v.y >= -0.001:
		return o + v.normalized() * 100.0
	return o + v * (-o.y / v.y)

## Metres a round's line passes from the player's chest.
func _line_miss(s: Array, player: Node3D) -> float:
	var o: Vector3 = s[1]
	var v: Vector3 = (s[2] as Vector3).normalized()
	var to := player.global_position + Vector3.UP * 0.8 - o
	return (to - v * to.dot(v)).length()

## Metres between that point and the player's feet.
func _floor_miss(s: Array, player: Node3D) -> float:
	var p := _floor_point(s)
	return Vector2(p.x - player.global_position.x, p.z - player.global_position.z).length()
