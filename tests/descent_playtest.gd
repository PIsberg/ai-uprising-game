extends Node3D
## The Loss Landscape skied by a bot with the real keys (tests/descent_bot.gd), against the
## clock: how fast it is at each stage, whether its speed takes it out of both minima, and
## what the robots do to it. `how` is tucks, walks or stops; without it all three.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/descent_playtest.tscn -- how=tucks [empty] [norings] [off=6] [seed=3]
## `off` keeps the bot that many metres beside its line: how forgiving the slope is.

const LevelIds := preload("res://tests/level_ids.gd")
const Bot := preload("res://tests/descent_bot.gd")
const STAGES := [24.0, 60.0, 94.0, 106.0, 127.0, 143.0, 170.0, 202.0, 230.0, 242.0, 262.0, 278.0, 300.0, 322.0]

var _hows: PackedStringArray = ["tucks", "walks", "stops"]
var _empty := false
var _bare := false
var _trace := false
var _off := 0.0
var _fails: Array[String] = []

func _ready() -> void:
	seed(3)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("how="):
			_hows = a.substr(4).split(",")
		elif a == "empty":
			_empty = true
		elif a == "norings":
			_bare = true
		elif a == "trace":
			_trace = true
		elif a.begins_with("off="):
			_off = float(a.substr(4))
		elif a.begins_with("seed="):
			seed(int(a.substr(5)))
	_run.call_deferred()

func _run() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	for how in _hows:
		var lvl := (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
		add_child(lvl)
		GameState.set_state(GameState.State.PLAYING)
		GameState.difficulty = 1
		GameState.current_level_path = "res://scenes/levels/level_descent.tscn"
		for i in 60:
			await get_tree().physics_frame
		var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
		var hp := p.get("hp") as Damageable
		hp.max_health = 1.0e5
		hp.current_health = 1.0e5
		var by := {}
		hp.damaged.connect(func(amount: float, source: Node) -> void:
			var who: String = str(source._kill_label()) if is_instance_valid(source) and source.has_method("_kill_label") else str(source)
			by[who] = by.get(who, 0.0) + roundf(amount))
		var land := LossLandscape.now
		if _bare:
			land._rings.clear()
		var rams := [0]
		land.rammed.connect(func(_e: EnemyBase, _v: float) -> void: rams[0] += 1)
		var bot := Bot.new(p, how)
		bot.off = _off
		var least := [99.0, 0.0]
		var t := 0.0
		var next := 0
		var log_line := ""
		var low := 0.0
		while t < 200.0 and not (how == "tucks" and land.stopped) and LossSurface.s_of(p.global_position) < 322.0:
			await get_tree().physics_frame
			t += 1.0 / 60.0
			bot.tick(1.0 / 60.0)
			if _empty and Engine.get_physics_frames() % 10 == 0: # they come in over the first seconds
				for e in get_tree().get_nodes_in_group("enemy"):
					e.queue_free()
			var s := LossSurface.s_of(p.global_position)
			if _trace and Engine.get_physics_frames() % 10 == 0:
				print("   s %.0f x %.0f up %.1f v %.0f" % [s, p.global_position.x, p.global_position.y - land.surface.ground(p.global_position.x, p.global_position.z), p.velocity.length()])
			if s > 24.0 and p.velocity.length() < least[0]:
				least = [p.velocity.length(), s]
			low = minf(low, p.global_position.y - land.surface.ground(p.global_position.x, p.global_position.z))
			while next < STAGES.size() and s >= STAGES[next]:
				log_line += " %d:%.0fs/%.0fm/s" % [STAGES[next], t, p.velocity.length()]
				next += 1
		bot.let_go()
		var there := LossSurface.s_of(p.global_position) >= 322.0
		print("%-6s %s in %.0f s, least speed %.1f at %.0f, stuck %s, under the ground %.2f, rams %d, hurt %s" % [how, "there" if there else "NOT there, s %.0f x %.0f" % [LossSurface.s_of(p.global_position), p.global_position.x], t, least[0], least[1], land.stopped, -low, rams[0], by])
		print("      ", log_line)
		if not there:
			_fails.append("%s does not get there" % how)
		if how == "tucks" and land.stopped:
			_fails.append("who holds the tuck gets stuck")
		if how == "stops" and not land.stopped:
			_fails.append("who stops is not stuck")
		LevelIds.unload(lvl)
		for i in 5:
			await get_tree().physics_frame
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
