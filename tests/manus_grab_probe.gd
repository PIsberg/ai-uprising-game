extends Node
## Probe: MANUS's grab is the ring it draws (#73). It lit 2.4 m of floor and then
## took whoever stood within 16 m, so leaving the ring did nothing. Now a second
## hand comes up through the deck round the ring and shuts:
##   - standing in it, the player is caught, and the ring stays where they stood;
##   - walking out a quarter of a second after it lights is enough on every tier;
##   - a hand that shuts on nothing is stuck: MANUS starts no blow, its core takes
##     OPEN_MULT more, and the first one teaches it; after that it fights on;
##   - a catch leaves it neither stuck nor open;
##   - the fingers stand round the ring while it warns, are gone afterwards, and
##     go down with an EMP.
## Timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/manus_grab_probe.tscn

const MANUS := "res://scenes/enemies/manus.tscn"
const REACT := 15 ## frames before the player moves
const WALK := 5.5

var ok := true
var _hints: Array[String] = []
var _player: CharacterBody3D

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	GameState.teach_hint.connect(func(t: String) -> void: _hints.append(t))
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	cs.shape = box
	floor_body.add_child(cs)
	add_child(floor_body)
	floor_body.global_position = Vector3(0, -0.5, 0)
	_player = CharacterBody3D.new()
	_player.add_to_group("player")
	_player.collision_layer = 2
	_player.collision_mask = 1
	var pcs := CollisionShape3D.new()
	pcs.shape = CapsuleShape3D.new()
	pcs.position.y = 1.0
	_player.add_child(pcs)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 5000.0
	_player.add_child(d)
	add_child(_player)
	await _caught()
	for tier: int in [GameState.Difficulty.EASY, GameState.Difficulty.NORMAL, GameState.Difficulty.HARD]:
		await _walks_out(tier)
	await _stuck()
	await _emp()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## MANUS awake, turned to a player 10 m ahead, every blow but the grab far off.
func _stage(tier: int = GameState.Difficulty.HARD) -> EnemyManus:
	_player.global_position = Vector3(0, 0.05, -10)
	_player.velocity = Vector3.ZERO
	var m: EnemyManus = (load(MANUS) as PackedScene).instantiate()
	var cfg: Dictionary = GameState.DIFFICULTY_CONFIG[tier]
	m.set("_cooldown_mult", float(cfg["cooldown_mult"]))
	m.set("_reaction_mult", float(cfg["reaction_mult"]))
	add_child(m)
	m.global_position = Vector3.ZERO
	await _frames(100)
	m.target = _player
	_quiet(m)
	m.call("_begin_grab")
	return m

func _quiet(m: EnemyManus) -> void:
	for cd: String in ["_sweep_cd", "_slam_cd", "_spike_cd", "_grab_cd"]:
		m.set(cd, 60.0)

func _hands() -> Array:
	return get_tree().get_nodes_in_group("floor_hand")

func _fold(m: EnemyManus) -> void:
	m.queue_free()
	await _frames(60)

func _caught() -> void:
	var m := await _stage()
	await _frames(10)
	_check("the hand is up while it warns", _hands().size() == 1, "%d" % _hands().size())
	var far := 99.0
	if not _hands().is_empty():
		var h := _hands()[0] as Node3D
		far = Vector2(h.global_position.x, h.global_position.z + 10.0).length()
	_check("round where the player stood", far < 0.3, "%.2f m off" % far)
	var caught := false
	for i in 90:
		await get_tree().physics_frame
		caught = caught or m.get("_grabbed") == _player
	_check("standing in the ring is caught", caught)
	_check("a catch does not leave it stuck", not m.call("is_stuck") if m.has_method("is_stuck") else false)
	await _frames(60)
	_check("the fingers are gone", _hands().is_empty(), "%d left" % _hands().size())
	await _fold(m)

func _walks_out(tier: int) -> void:
	var m := await _stage(tier)
	var caught := false
	for i in 120:
		if i >= REACT and i < REACT + 60: # sideways, at a walk, up to speed in 0.3 s
			_player.velocity = Vector3(minf(WALK, (i - REACT) * 0.3), 0, 0)
			_player.move_and_slide()
		await get_tree().physics_frame
		caught = caught or m.get("_grabbed") != null
	_check("walking out of the ring is enough on %s" % GameState.Difficulty.keys()[tier], not caught)
	await _fold(m)

func _stuck() -> void:
	_hints.clear()
	GameState._taught.erase("manus_grab")
	var m := await _stage()
	var core := (m.get_node("WeakSpot/Core") as Node3D).global_position
	var plain := m.weakpoint_multiplier(core)
	await _frames(3)
	_player.global_position = Vector3(8, 0.05, -10)
	var stuck_at := -1
	var stuck_for := 0
	var most := 0.0
	var began := false
	for i in 240:
		await get_tree().physics_frame
		if m.has_method("is_stuck") and m.call("is_stuck"):
			if stuck_at < 0:
				stuck_at = i
				for cd: String in ["_sweep_cd", "_slam_cd", "_spike_cd"]:
					m.set(cd, 0.0) # it would strike at once if it could
			stuck_for += 1
			most = maxf(most, m.weakpoint_multiplier((m.get_node("WeakSpot/Core") as Node3D).global_position))
			began = began or m.get("_sweep_windup_t") > 0.0 or m.get("_slam_windup_t") > 0.0 or m.get("_spike_cd") > 0.0
	_check("a hand that shuts on nothing is stuck", stuck_at > 0, "at frame %d" % stuck_at)
	_check("for long enough to use", stuck_for >= 90 and stuck_for < 200, "%.2f s" % (stuck_for / 60.0))
	_check("it starts no blow meanwhile", stuck_at > 0 and not began)
	_check("and the core takes more", most > plain * 1.3, "x%.2f, x%.2f as a rule" % [most, plain])
	_check("the first one teaches it", _hints.count(String(GameState.MECHANIC_HINTS.get("manus_grab", "?"))) == 1, "%d hint(s)" % _hints.size())
	_check("then it fights on", stuck_at > 0 and (m.get("_sweep_windup_t") > 0.0 or m.get("_slam_windup_t") > 0.0 or m.get("_spike_cd") > 0.0))
	await _fold(m)

func _emp() -> void:
	var m := await _stage()
	await _frames(10)
	var up := _hands().size()
	m.emp_disable(1.0)
	await _frames(40)
	_check("an EMP takes the hand down", up == 1 and _hands().is_empty(), "%d up, %d left" % [up, _hands().size()])
	_check("and it is not stuck for it", m.has_method("is_stuck") and not m.call("is_stuck"))
	await _fold(m)
