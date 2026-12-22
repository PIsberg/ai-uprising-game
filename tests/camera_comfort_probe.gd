extends Node3D
## Probe: the Screen Shake setting quiets every jolt of the view, not only the
## gun's (#350: is the FOV punch comfortable?). At 0 the shake and a shot's punch
## were gone, but a dash still threw the view 9 degrees wider, an OVERLOAD 16 and
## a melee 6, and a landing still dropped the camera: the moves wrote the kick
## themselves, past the setting. A player who turns this down is one it makes ill.
##
## The real player on a floor, standing still: each move is made at 1, 0.5 and 0,
## and the furthest the view gets from the field of view it had is measured, and
## for a 5 m drop how far the camera dips.
##   godot --headless --path . --audio-driver Dummy res://tests/camera_comfort_probe.tscn

var ok := true
var player: CharacterBody3D

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.position.y = -0.5
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(player)
	player.global_position = Vector3(0, 0.05, 0)
	await _ticks(30)
	var had := GraphicsSettings.screen_shake
	var at := {}
	for s: float in [1.0, 0.5, 0.0]:
		GraphicsSettings.screen_shake = s
		at[s] = {
			"a shot": await _widest(func() -> void: player.call("fov_punch", 6.0)),
			"an OVERLOAD": await _widest(func() -> void: player.call("_unleash_overload")),
			"a dash": await _widest(func() -> void: player.set("_fov_kick", 9.0)), # what _handle_dash writes
			"a landing": await _drop(),
		}
	GraphicsSettings.screen_shake = had
	for k: String in at[1.0]:
		var unit := "m" if k == "a landing" else "degrees"
		_check("%s jolts the view at full Screen Shake" % k, at[1.0][k] > (0.04 if unit == "m" else 2.0), "%.2f %s" % [at[1.0][k], unit])
		_check("%s jolts it half as far at half" % k, absf(at[0.5][k] - at[1.0][k] * 0.5) < at[1.0][k] * 0.15, "%.2f %s" % [at[0.5][k], unit])
		_check("%s does not at none" % k, at[0.0][k] < (0.005 if unit == "m" else 0.05), "%.2f %s" % [at[0.0][k], unit])
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## The most `move` widens the view over the half second after it.
func _widest(move: Callable) -> float:
	await _ticks(60)
	var cam: Camera3D = player.get("camera")
	var rest := cam.fov
	move.call()
	var most := 0.0
	for i in 30:
		await get_tree().physics_frame
		most = maxf(most, cam.fov - rest)
	return most

## How far the camera dips under its own height as a 5 m drop lands.
func _drop() -> float:
	await _ticks(60)
	var cam: Camera3D = player.get("camera")
	var rest := cam.position.y
	player.global_position.y = 5.0
	player.velocity = Vector3.ZERO
	var dip := 0.0
	for i in 120:
		await get_tree().physics_frame
		dip = maxf(dip, rest - cam.position.y)
	return dip

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
