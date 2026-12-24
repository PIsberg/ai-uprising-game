extends Node3D
## Probe: LAST STAND's director (scripts/systems/horde_director.gd).
## (1) every kind of robot of its pool gets the difficulty's health, speed and cadence, and
##     WAVE_HEALTH more health for every wave after the first.
##   godot --headless --path . --audio-driver Dummy res://tests/horde_probe.tscn [-- only=scaling]

const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _want(part: String) -> bool:
	return _only.is_empty() or part in _only

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	if _want("scaling"):
		await _scaling()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## One robot as the director would send it: {hp, speed, cooldown}.
func _sent(path: String, wave: int, difficulty: int) -> Dictionary:
	var was := GameState.difficulty
	GameState.difficulty = difficulty
	var level := Node3D.new()
	add_child(level)
	var d := HordeDirector.new()
	d.best = 1 << 30 # never a record of the player's
	level.add_child(d)
	d.set_process(false)
	d.wave = wave
	var out := {}
	for i in 40: # one that came up elite says nothing about the wave
		var n := level.get_child_count()
		d._spawn(path, Vector3(0, 3, 0))
		var e := level.get_child(n) as EnemyBase
		await get_tree().process_frame
		await get_tree().process_frame
		if e.elite == "":
			out = {"hp": e.hp.max_health, "speed": e.move_speed, "cooldown": e.attack_cooldown}
			break
		e.free()
	LevelIds.unload(level)
	await get_tree().process_frame
	GameState.difficulty = was
	return out

func _scaling() -> void:
	print("-- what the wave and the difficulty do to a robot")
	for entry: Array in HordeDirector.POOL:
		var path: String = entry[1]
		var easy := await _sent(path, 1, 0)
		var late := await _sent(path, 11, 0)
		var hard := await _sent(path, 1, 2)
		var by_wave: float = late["hp"] / easy["hp"]
		var was := GameState.difficulty
		GameState.difficulty = 0
		var a: Dictionary = GameState.difficulty_config()
		GameState.difficulty = 2
		var b: Dictionary = GameState.difficulty_config()
		GameState.difficulty = was
		var want := {"hp": b["health_mult"] / a["health_mult"], "speed": b["speed_mult"] / a["speed_mult"], "cooldown": b["cooldown_mult"] / a["cooldown_mult"]}
		var right := want.keys().all(func(k: String) -> bool:
			return easy[k] <= 0.0 or absf(hard[k] / easy[k] - want[k]) < 0.02)
		_check(absf(by_wave - (1.0 + 10.0 * HordeDirector.WAVE_HEALTH)) < 0.02 and right, "%s" % path.get_file().get_basename(),
				"(%.0f hp in wave 1, x%.2f in wave 11; HARD: hp x%.2f, speed x%.2f, cooldown x%.2f)" % [easy["hp"], by_wave, hard["hp"] / easy["hp"],
				hard["speed"] / maxf(0.01, easy["speed"]), hard["cooldown"] / maxf(0.01, easy["cooldown"])])
