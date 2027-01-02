extends Node3D
## Probe: a blast is heard, and felt, where it is.
## The blast scenes played their sound and kicked the camera in _ready, and whoever makes one adds it
## to the scene first and puts it in its place after: so every grenade, rocket and robot in the game
## went off at the middle of the map for the ears, the camera, the image warp and whoever listens
## (the Deep Learner came for it, the dark lit up there).
##   - a grenade, a robot that goes up, a rocket, a plasma round and a Tempest bolt each sound
##     within 1.5 m of where they are, 40 m from the middle of the map;
##   - the grenade shakes the camera of who stands 4 m from it and rings their ears, and does
##     neither to who stands at the middle of the map;
##   - a robot's end shakes the camera near it;
##   - a plasma round's burst does neither and is no "explosion" to those who listen for one: it was
##     a blast to the Deep Learner and to the dark, and there is one for every shot a robot fires;
##   - a limb or a head coming off 1.5 m away deafens nobody and is no "explosion" either: it rang the
##     ears like a grenade, drew robots in the dark, and its -10 dB is how the WATERMARK knows the shark;
##   - a quiet blast rings less than a loud one at the same distance, and a loud one no more than full.
##   godot --headless --path . --audio-driver Dummy res://tests/blast_place_probe.tscn

const FAR := Vector3(40, 0, 0)

var ok := true
var heard: Array = []
var player: CharacterBody3D

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _for(s: float) -> void:
	var end := GameState.game_time() + s
	while GameState.game_time() < end:
		await get_tree().physics_frame

## The most the camera was shaken and the ears rang in the next `s` seconds.
func _felt(s: float) -> Array:
	var shake := 0.0
	var ring := 0.0
	var end := GameState.game_time() + s
	while GameState.game_time() < end:
		await get_tree().process_frame
		shake = maxf(shake, player._shake_amount)
		ring = maxf(ring, AudioBus._shock)
	return [shake, ring]

func _still(at: Vector3) -> void:
	player.global_position = at
	await _for(0.2)
	player._shake_amount = 0.0
	AudioBus._shock = 0.0
	heard.clear()

## Where the first of these sounds came from, or INF.
func _place(ids: Array) -> Vector3:
	for h: Array in heard:
		if ids.has(h[0]):
			return h[1]
	return Vector3.INF

func _near(ids: Array, at: Vector3, what: String) -> void:
	var p := _place(ids)
	_check(p.distance_to(at) < 1.5, "%s is heard where it is" % what, "(%s, it was at %s)" % [p.snappedf(0.1), at.snappedf(0.1)])

func _run() -> void:
	add_to_group("holds_events")
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	body.add_child(shape)
	body.position.y = -0.5
	add_child(body)
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(player)
	AudioBus.suppress_world_sfx = false
	GameState.set_state(GameState.State.PLAYING)
	AudioBus.sounded.connect(func(id: String, at: Vector3, db: float) -> void: heard.append([id, at, db]))
	(player.get_node("Damageable") as Damageable).invulnerable = true
	await _for(0.5)

	for near: bool in [true, false]:
		await _still(FAR + Vector3(4, 0.1, 0) if near else Vector3(0, 0.1, 0))
		var g := (load("res://scenes/weapons/grenade.tscn") as PackedScene).instantiate() as Node3D
		g.position = FAR + Vector3.UP * 0.3
		add_child(g)
		g.call("throw_grenade", Vector3.ZERO, player)
		var felt: Array = await _felt(2.2)
		if near:
			_near(["explosion"], FAR, "a grenade")
			_check(felt[0] > 0.3 and felt[1] > 0.5, "who stands 4 m from it is shaken, and their ears ring", "(%.2f, %.2f)" % felt)
		else:
			_check(felt[0] < 0.05 and felt[1] == 0.0, "who stands at the middle of the map, 40 m off, is not", "(%.2f, %.2f)" % felt)

	await _still(FAR + Vector3(4, 0.1, 0))
	var e := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
	e.position = FAR + Vector3.UP * 0.1
	add_child(e)
	await _for(0.4)
	await _still(FAR + Vector3(4, 0.1, 0))
	var where := e.global_position + Vector3.UP * 0.9
	e.hp.apply_damage(9999.0, player, false, where)
	var gone: Array = await _felt(1.0)
	_near(["explosion"], where, "a robot that goes up")
	_check(gone[0] > 0.2, "and it shakes who stands near", "(%.2f)" % gone[0])

	for r: Array in [["rocket", 4.0, ["explosion"]], ["plasma", 1.2, ["round_burst", "explosion"]]]:
		await _still(FAR + Vector3(4, 0.1, 0))
		var p := (load("res://scenes/weapons/projectile_%s.tscn" % r[0]) as PackedScene).instantiate() as Node3D
		add_child(p)
		p.global_position = FAR + Vector3(0, 1.5, 3)
		p.call("launch", Vector3(0, -10, -20), null, 10.0, r[1], 10.0)
		var hit: Array = await _felt(0.8)
		_near(r[2], FAR, "a %s round" % r[0])
		if r[1] < 3.0:
			_check(hit[0] < 0.05 and hit[1] == 0.0 and _place(["explosion"]) == Vector3.INF, "it neither shakes nor deafens, and is no blast", "(%.2f, %.2f)" % hit)
		else:
			_check(hit[0] > 0.3 and hit[1] > 0.5, "it is felt as a grenade is", "(%.2f, %.2f)" % hit)

	for part: String in ["a limb", "a head"]:
		await _still(FAR + Vector3(1.5, 0.1, 0))
		var r := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
		r.position = FAR + Vector3.UP * 0.1
		add_child(r)
		await _for(0.3)
		await _still(FAR + Vector3(1.5, 0.1, 0))
		var off := true
		if part == "a limb":
			off = r._dismember_limb(Vector3.LEFT, true)
		else:
			r._decapitate(Vector3.LEFT)
		var torn: Array = await _felt(0.15) # the robot itself goes up later
		_check(off and _place(["part_crack"]).distance_to(FAR) < 2.5, "%s coming off is heard" % part, str(heard))
		_check(torn[1] == 0.0 and _place(["explosion"]) == Vector3.INF, "and it deafens nobody and is no blast", "(%.2f)" % torn[1])
		r.queue_free()
		await _for(0.9)

	var rings: Array[float] = []
	for db: float in [8.0, 0.0, -6.0, -10.0]:
		await _still(FAR + Vector3(4, 0.1, 0))
		AudioBus.play_synth_at("explosion", FAR + Vector3.UP * 1.6, db)
		rings.append(AudioBus._shock)
	_check(rings[0] == rings[1] and rings[1] > 0.5, "a blast at 0 dB rings in full, and a louder one no more", str(rings))
	_check(rings[2] < rings[1] * 0.6 and rings[3] < rings[2], "a quieter one rings less, by how loud it is", str(rings))

	await _still(FAR + Vector3(4, 0.1, 0))
	var s := LightningStrike.new()
	s.sound_id = "thunder"
	add_child(s)
	s.global_position = FAR
	await _for(0.3)
	_near(["thunder"], FAR, "a bolt from the sky")

	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
