extends Node3D
## Probe: the leapers', the OPTIC's and the spin-up gunners' tells and rests
## take the difficulty tier. RAVAGER, SPIDER and SKITTER leaps (wind-up and
## cooldown), the OPTIC cutting beam (charge and cooldown) and the GUNNER and
## WARMECH spin-ups ran their own timers at the authored length on every tier,
## while the rest of an EASY robot reacts at about half pace: the DOG's, DRONE's,
## MAULER's and SEEKER's bug (#509 #485 #502 #492). One robot per tier, given the
## tier's multipliers before add_child the way EnemySpawner gives them, its
## wind-up started toward a stand-in player:
##   - the tell, counted in physics frames, is longer on EASY than NORMAL and
##     never under 0.85 of the authored one on HARD;
##   - the rest after the move (leapers and OPTIC) is longer on EASY than NORMAL.
##   godot --headless --path . --audio-driver Dummy res://tests/tier_tells_probe.tscn

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600, 1, 200)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	_run.call_deferred()

## [scene, kind, authored tell]: kind "leap" (_begin_windup, _windup, _leaping,
## _leap_cd), "beam" (_begin_beam, _beam_windup, _beam_cd) or "spin"
## (_perform_attack, _winding).
const CASES := [
	["ravager", "leap", 0.5],
	["spider", "leap", 0.45],
	["skitter", "leap", 0.16],
	["optic", "beam", 0.7],
	["gunner", "spin", 0.6],
	["warmech", "spin", 0.7],
]

func _measure(scene: String, kind: String, tier: int, x: float) -> Dictionary:
	var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[tier]
	var player := CharacterBody3D.new()
	player.add_to_group("player")
	player.collision_layer = 2
	var pcs := CollisionShape3D.new()
	pcs.shape = CapsuleShape3D.new()
	pcs.position.y = 0.9
	player.add_child(pcs)
	var php := Damageable.new()
	php.name = "Damageable"
	php.max_health = 100000.0
	player.add_child(php)
	add_child(player)
	php.current_health = 100000.0
	player.global_position = Vector3(x, 0.05, 10)
	var e: EnemyBase = (load("res://scenes/enemies/%s.tscn" % scene) as PackedScene).instantiate()
	e.set("_reaction_mult", float(cfg["reaction_mult"]))
	e.set("_speed_mult", float(cfg["speed_mult"]))
	e.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	add_child(e)
	e.global_position = Vector3(x, 0.1, 0)
	for i in 6:
		await get_tree().physics_frame
	e.target = player
	e.state = EnemyBase.State.ATTACK
	match kind:
		"leap":
			e.call("_begin_windup")
		"beam":
			e.call("_begin_beam")
		"spin":
			e.call("_perform_attack")
	var r := {"tell": -1.0, "rest": -1.0}
	var frames := 0
	var was_air := false
	for i in 600:
		await get_tree().physics_frame
		match kind:
			"leap":
				if float(e.get("_windup")) > 0.0:
					frames += 1
				var air := bool(e.get("_leaping"))
				if air and r.tell < 0.0:
					r.tell = (frames + 1) / 60.0
				if was_air and not air:
					r.rest = float(e.get("_leap_cd"))
				was_air = air
			"beam":
				if float(e.get("_beam_windup")) > 0.0:
					frames += 1
				elif r.tell < 0.0:
					r.tell = (frames + 1) / 60.0
				if r.tell >= 0.0 and not e.call("_beaming"):
					r.rest = float(e.get("_beam_cd"))
			"spin":
				if bool(e.get("_winding")):
					frames += 1
				elif r.tell < 0.0 and frames > 0:
					r.tell = (frames + 1) / 60.0
		if r.tell >= 0.0 and (kind == "spin" or r.rest >= 0.0):
			break
	e.queue_free()
	player.queue_free()
	for i in 3:
		await get_tree().physics_frame
	return r

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var x := -260.0
	for c in CASES:
		var m := {}
		for tier: int in [GameState.Difficulty.EASY, GameState.Difficulty.NORMAL, GameState.Difficulty.HARD]:
			m[tier] = await _measure(c[0], c[1], tier, x)
			x += 30.0
		var E: Dictionary = m[GameState.Difficulty.EASY]
		var N: Dictionary = m[GameState.Difficulty.NORMAL]
		var H: Dictionary = m[GameState.Difficulty.HARD]
		print("  %-8s tell EASY %.2f NORMAL %.2f HARD %.2f | rest EASY %.2f NORMAL %.2f" % [c[0], E.tell, N.tell, H.tell, E.rest, N.rest])
		_check("%s: EASY's tell is longer than NORMAL's" % c[0], N.tell > 0.0 and E.tell > N.tell + 0.04, "%.2f vs %.2f s" % [E.tell, N.tell])
		_check("%s: HARD's tell keeps most of the authored %.2f s" % [c[0], c[2]], H.tell >= float(c[2]) * 0.85 - 0.02, "%.2f s" % H.tell)
		if c[1] != "spin":
			_check("%s: EASY rests longer than NORMAL" % c[0], N.rest > 0.0 and E.rest > N.rest + 0.2, "%.2f vs %.2f s" % [E.rest, N.rest])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
