extends Node3D
## Probe: BEHEMOTH-X and MANUS never land two different blows closer together than
## the player's dash can come back (#147, #73). Their close swings turn with the
## target, so the answer to one is the dash: 0.16 s of invulnerability, then
## 1.1 s of cooldown (player.gd). Each attack had its own cooldown and nothing
## kept them apart, so a smash was followed by a slam 0.53 to 0.65 s later, at
## full health too, and dodging the first meant taking the second.
##
## Every case is its own arena with its own stand-in player, held at a fixed
## distance and in sight, all run side by side. The blows are read from what the
## player's Damageable is told, so this sees any attack, however it is timed. The
## ticks of one squeeze and the two bursts of one eruption count as one blow.
##   godot --headless --path . --audio-driver Dummy res://tests/boss_blow_gap_probe.tscn

const SECONDS := 24.0
const CASES := [ # boss, tier, health, metres
	["smasher", "NORMAL", 1.0, 4.0], ["smasher", "EASY", 0.25, 4.0], ["smasher", "NORMAL", 0.25, 4.0], ["smasher", "HARD", 0.25, 4.0],
	["manus", "NORMAL", 1.0, 4.0], ["manus", "EASY", 0.25, 4.0], ["manus", "NORMAL", 0.25, 8.0], ["manus", "HARD", 0.25, 4.0], ["manus", "HARD", 0.25, 12.0],
]

var ok := true
var clock := 0.0

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _physics_process(delta: float) -> void:
	clock += delta

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	var probe_player := (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	var dash_back := float(probe_player.get("dash_cooldown"))
	probe_player.free()
	var arenas: Array[Dictionary] = []
	for i in CASES.size():
		arenas.append(_arena(CASES[i], Vector3(i * 400.0, 0, 0)))
	await get_tree().create_timer(3.0, false).timeout # the entrances
	for a in arenas:
		var e: EnemyBase = a.boss
		e.hp.invulnerable = false
		e.hp.current_health = e.hp.max_health * float(a.health)
		(a.hits as Array).clear()
	var until := clock + SECONDS
	while clock < until:
		await get_tree().physics_frame
		for a in arenas:
			var e: EnemyBase = a.boss
			e.target = a.player
			if e.state != EnemyBase.State.ATTACK:
				e.set_state(EnemyBase.State.ATTACK)
			(a.player as Node3D).global_position = Vector3(e.global_position.x, 0.05, e.global_position.z + float(a.dist))
			(a.player as CharacterBody3D).velocity = Vector3.ZERO
	for a in arenas:
		var blows := _blows(a.hits)
		var least := INF
		for i in range(1, blows.size()):
			least = minf(least, float(blows[i][0]) - float(blows[i - 1][1]))
		_check("%s: it keeps swinging" % a.label, blows.size() >= 5, "%d blows in %.0f s" % [blows.size(), SECONDS])
		_check("%s: the dash is back before the next blow" % a.label, least >= dash_back, "closest %.2f s apart, dash %.1f s" % [least, dash_back])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## [[first hit, last hit], ...]: hits of the same size less than 0.45 s apart are one blow.
func _blows(hits: Array) -> Array:
	var out: Array = []
	var last_amount := -1.0
	for h in hits:
		if not out.is_empty() and is_equal_approx(h[1], last_amount) and h[0] - out[-1][1] < 0.45:
			out[-1][1] = h[0]
		else:
			out.append([h[0], h[0]])
		last_amount = h[1]
	return out

func _arena(c: Array, at: Vector3) -> Dictionary:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300, 1, 300)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.global_position = at + Vector3.DOWN * 0.5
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
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1e8
	player.add_child(hp)
	add_child(player)
	hp.current_health = 1e8
	player.global_position = at + Vector3(0, 0.05, float(c[3]))
	var hits: Array = []
	hp.damaged.connect(func(amount: float, _src: Node) -> void: hits.append([clock, amount]))
	var e: EnemyBase = (load("res://scenes/enemies/%s.tscn" % c[0]) as PackedScene).instantiate()
	var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[GameState.Difficulty.get(c[1])]
	e.set("_reaction_mult", float(cfg["reaction_mult"]))
	e.set("_speed_mult", float(cfg["speed_mult"]))
	e.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	add_child(e)
	e.global_position = at + Vector3(0, 0.1, 0)
	e.rotation.y = PI
	return {"boss": e, "player": player, "hits": hits, "health": c[2], "dist": c[3],
			"label": "%s on %s at %.0f%% health, %.0f m away" % [String(e.get("boss_name")), c[1], float(c[2]) * 100.0, c[3]]}
