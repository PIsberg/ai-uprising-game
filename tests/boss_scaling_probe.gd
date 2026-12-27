extends Node3D
## EASY thins the robots of a level and HARD adds some (GameState.apply_level_scaling). Neither may
## touch a boss: EASY took BEHEMOTH-X out of the Crucible and MANUS out of the assembly hall, and
## HARD had two TITANs.
##   godot --headless --path . --audio-driver Dummy res://tests/boss_scaling_probe.tscn
## Every level of LevelDefs, with one real EnemySpawner per robot of its def.

const LevelIds := preload("res://tests/level_ids.gd")

var _fails := 0

func _check(ok: bool, what: String, more := "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", what, more])
	if not ok:
		_fails += 1

## The health mult a robot of `scene` gets from its spawner in level 24.
func _deep(scene: PackedScene) -> float:
	var was := GameState.current_level_path
	GameState.current_level_path = GameState.CAMPAIGN[23]
	var e := scene.instantiate()
	var s := EnemySpawner.new()
	s.enemy_scene = scene
	s.spawn_on_ready = false
	add_child(s)
	s._apply_difficulty(e)
	var mult: float = e._health_mult
	s.free()
	e.free()
	GameState.current_level_path = was
	return mult

func _ready() -> void:
	# A boss is a robot with a name for the bar.
	var bosses: Array[String] = []
	for type: String in LevelBuilder.ENEMY_SCENES:
		var scene := load(LevelBuilder.ENEMY_SCENES[type]) as PackedScene
		var e := scene.instantiate()
		var is_boss := e.get("boss_name") != null
		e.free()
		if is_boss:
			bosses.append(type)
		var s := EnemySpawner.new()
		s.enemy_scene = scene
		if GameState._is_boss_spawner(s) != is_boss:
			_check(false, "%s counts as a boss: %s" % [type, not is_boss])
		s.free()
		if GameState.is_boss_scene(LevelBuilder.ENEMY_SCENES[type]) != is_boss:
			_check(false, "%s counts as a boss for its spawner: %s" % [type, not is_boss])
		if is_boss: # no share of the ramp that keeps ordinary robots up with the player's guns
			_check(is_equal_approx(_deep(scene), float(GameState.difficulty_config().get("health_mult", 1.0))), "%s has its own health late in the campaign" % type, "x%.2f" % _deep(scene))
	_check(bosses.size() >= 7, "there are %d kinds of boss" % bosses.size(), ", ".join(bosses))
	var was := GameState.difficulty
	var seen := 0
	for id: String in LevelIds.all():
		var roster: Array = LevelDefs.get_def(id).get("enemies", [])
		var here := roster.filter(func(d: Dictionary) -> bool: return bosses.has(d.get("type", "")))
		if here.is_empty():
			continue
		seen += 1
		for diff: int in [GameState.Difficulty.EASY, GameState.Difficulty.HARD]:
			GameState.difficulty = diff
			var level := Node3D.new()
			for d: Dictionary in roster:
				var s := EnemySpawner.new()
				s.enemy_scene = LevelBuilder.enemy_scene(d["type"])
				s.spawn_on_ready = false
				s.trigger_radius = float(d.get("trigger", 0.0))
				level.add_child(s)
			GameState.apply_level_scaling(level)
			var left := {}
			for s in level.get_children():
				if not s.is_queued_for_deletion():
					var type: String = s.enemy_scene.resource_path.get_file().get_basename()
					left[type] = int(left.get(type, 0)) + 1
			var wrong: Array[String] = []
			for d: Dictionary in here:
				var file: String = LevelBuilder.ENEMY_SCENES[d["type"]].get_file().get_basename()
				var want := here.filter(func(o: Dictionary) -> bool: return o["type"] == d["type"]).size()
				if int(left.get(file, 0)) != want:
					wrong.append("%d of %s, not %d" % [int(left.get(file, 0)), d["type"], want])
			_check(wrong.is_empty(), "%s on %s: %s" % [id, GameState.difficulty_label(), ", ".join(here.map(func(d: Dictionary) -> String: return d["type"]))], ", ".join(wrong))
			LevelIds.unload(level)
	GameState.difficulty = was
	_check(seen >= 7, "%d levels have a boss" % seen)
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(0 if _fails == 0 else 1)
