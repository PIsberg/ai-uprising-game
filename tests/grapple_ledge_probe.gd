extends Node3D
## Probe: a tether fired at the lip of a ledge lands the player on it (#521).
## Level 1's GRAPPLE PAD hangs 5 m over the street with no ramp. The winch
## reeled toward the point the ray hit and let go 2.6 m short of it, the feet
## still below the edge: with nothing held, a shot from the street dropped the
## player back in it, and near the pad's corner so did one with forward held.
##
## The real player on a floor, a 6.3 x 0.7 x 6.3 m pad (the one in the
## level) with its top at 5.6 m.
##
## From 6, 11 and 15 m out it fires at the pad's face and at its underside up
## to 2 m behind the edge, once with forward held and once with nothing held, and
## must end up standing on top. Three shots must stay as they were, the tether
## biting where it hit: at a tall wall, just under the rim of a wall as thin as
## the arena's own (it must not help anyone over it), and at the middle of the
## underside (that is a swing).
##
## Nothing in play taught the hook. Looking at a ledge it can pull you onto, 3 m
## or more up, teaches it once; looking at the wall or the floor does not.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/grapple_ledge_probe.tscn

const TOP := 5.6
const THICK := 0.7
const HALF := 3.15

var ok := true
var player: CharacterBody3D

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _box(pos: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	add_child(b)
	b.global_position = pos

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_box(Vector3(0, TOP - THICK * 0.5, 0), Vector3(HALF * 2.0, THICK, HALF * 2.0))
	_box(Vector3(60, 12, -20), Vector3(30, 24, 1))
	_box(Vector3(-60, 3, -20), Vector3(30, 6, 1)) # as thick as the arena's own walls
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(player)
	player.global_position = Vector3(0, 0.05, 20)
	await _ticks(30)
	var hints: Array = []
	GameState.teach_hint.connect(func(t: String) -> void: hints.append(t))
	var said: String = GameState.MECHANIC_HINTS.get("grapple", "?")
	await _look(Vector3(60, 0.05, 0), Vector3(60, 9.0, -19.5))
	await _look(Vector3(60, 0.05, 0), Vector3(60, 0.0, -5.0))
	_check("a wall and the floor do not teach the hook", hints.count(said) == 0, str(hints))
	await _look(Vector3(0, 0.05, HALF + 11.0), Vector3(0, TOP - 0.2, HALF))
	await _look(Vector3(0, 0.05, HALF + 8.0), Vector3(0, TOP - 0.2, HALF))
	_check("a ledge overhead teaches it, once", hints.count(said) == 1, str(hints))
	var landed := 0
	var shots := 0
	for held: bool in [true, false]:
		for aim: Array in [
			["the lip", Vector3(0, TOP - 0.1, HALF)],
			["the bottom of the edge", Vector3(0, TOP - THICK + 0.04, HALF)],
			["the underside 0.8 m in", Vector3(0, TOP - THICK, HALF - 0.8)],
			["the underside 2.0 m in", Vector3(0, TOP - THICK, HALF - 2.0)],
			["the edge off centre", Vector3(2.6, TOP - THICK * 0.5, HALF)]]:
			for out: float in [6.0, 11.0, 15.0]:
				shots += 1
				var end: Vector3 = await _shoot(Vector3(0, 0.05, HALF + out), aim[1], 0, held)
				var on: bool = end.y > TOP - 0.1 and absf(end.x) < HALF and absf(end.z) < HALF - 0.2
				landed += int(on)
				_check("%s, from %.0f m, %s: lands on the pad" % [aim[0], out, "forward held" if held else "hands off"], on, "(ends %.1v)" % end)
	print("  %d of %d shots land on the pad" % [landed, shots])
	# What must not change.
	var wall := Vector3(60, 9.0, -19.5)
	await _shoot(Vector3(60, 0.05, 0), wall, 2)
	_check("on a tall wall the tether bites where it hit", (player.get("_grapple_point") as Vector3).distance_to(wall) < 0.1, "%.2v" % player.get("_grapple_point"))
	var rim := Vector3(-60, 5.7, -19.5)
	await _shoot(Vector3(-60, 0.05, 0), rim, 2)
	_check("and just under the rim of a 1 m wall, which is no ledge", (player.get("_grapple_point") as Vector3).distance_to(rim) < 0.1, "%.2v" % player.get("_grapple_point"))
	var mid := Vector3(0, TOP - THICK, 0)
	await _shoot(Vector3(0, 0.05, HALF + 5.0), mid, 2)
	_check("and at the middle of the pad's underside too", (player.get("_grapple_point") as Vector3).distance_to(mid) < 0.1, "%.2v" % player.get("_grapple_point"))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## Stand at `from` and look at `to` for a second.
func _look(from: Vector3, to: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = from
	await _ticks(5)
	_aim(to)
	await _ticks(60)

func _aim(to: Vector3) -> void:
	var d := to - (player.get("camera") as Camera3D).global_position
	player.rotation.y = atan2(-d.x, -d.z)
	(player.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

## Stand at `from`, fire the tether at `to`, holding forward if `held`. Where the player
## is once back on a floor (or after 4 s); with `stop`, that many ticks after.
func _shoot(from: Vector3, to: Vector3, stop: int = 0, held: bool = true) -> Vector3:
	if player.get("_grappling"):
		player.call("_end_grapple")
	player.velocity = Vector3.ZERO
	player.global_position = from
	player.set("_stamina", player.get("max_stamina"))
	player.set("_stamina_exhausted", false)
	player.set("_grapple_cd", 0.0)
	await _ticks(20)
	_aim(to)
	await _ticks(3)
	Input.action_press("grapple")
	await _ticks(2)
	Input.action_release("grapple")
	if stop > 0:
		await _ticks(stop)
		return player.global_position
	if held:
		Input.action_press("move_forward")
	var flown := false
	for i in 240:
		await get_tree().physics_frame
		flown = flown or not player.is_on_floor()
		if flown and player.is_on_floor() and not player.get("_grappling"):
			break
	Input.action_release("move_forward")
	return player.global_position

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
