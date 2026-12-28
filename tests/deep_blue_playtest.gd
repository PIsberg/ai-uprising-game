extends Node
## A bot (tests/chess_bot.gd) plays DeepBlue in the museum with the guns the campaign has
## handed out by then, and says how the game went. A report, not a gate.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/deep_blue_playtest.tscn --
##     seed=1 difficulty=1 late=0.35   s it takes to see where the next move goes
##     blind                           it never looks at the board

const POOL := 100000.0
const LIMIT := 420.0

func _ready() -> void:
	var s := 1
	var bot: Node = preload("res://tests/chess_bot.gd").new()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seed="):
			s = int(a.substr(5))
		elif a.begins_with("difficulty="):
			GameState.difficulty = int(a.substr(11))
		elif a.begins_with("late="):
			bot.late = float(a.substr(5))
		elif a == "blind":
			bot.blind = true
	seed(s)
	bot.rng.seed = s
	GameState.set_state(GameState.State.PLAYING)
	GameState.current_level_path = "res://scenes/levels/level_museum.tscn"
	add_child((load(GameState.current_level_path) as PackedScene).instantiate())
	for i in 60:
		await get_tree().physics_frame
	var p := GameState.primary_player() as CharacterBody3D
	var hp: Damageable = p.get("hp")
	hp.max_health = POOL
	hp.current_health = POOL
	var wm: Node = p.get("weapon_holder")
	for path in GameState.CAMPAIGN:
		var id := path.get_file().get_basename().trim_prefix("level_")
		if id == "museum":
			break
		var w: Dictionary = LevelDefs.get_def(id).get("weapon", {})
		if w.has("scene"):
			wm.add_weapon(load(w["scene"]))
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var b: DeepBlue = (get_tree().get_first_node_in_group("museum_hall") as MuseumHall).chess
	b.rng.seed = s
	p.global_position = b.to_global(Vector3(2, 0.1, 24))
	bot.board = b
	bot.p = p
	add_child(bot)
	var t := [0.0, -1.0]
	var bites := {}
	b.began.connect(func() -> void: t[1] = t[0])
	b.formed.connect(func(_w: Node, k: int) -> void: print("  %5.1f s  a %s" % [t[0] - t[1], ChessRules.NAMES[k]]))
	var by := {}
	hp.damaged.connect(func(amount: float, who: Node) -> void:
		var n := (who as ChessPiece)._kill_label() if who is ChessPiece else "%s with %s" % [who.name if is_instance_valid(who) else &"nobody", (wm.current as Weapon).data.display_name]
		by[n] = float(by.get(n, 0.0)) + amount)
	b.struck.connect(func(_w: Node, m: ChessPiece) -> void:
		var n := ChessRules.NAMES[m.kind]
		bites[n] = int(bites.get(n, 0)) + 1)
	var lines: Array[String] = []
	b.wrote.connect(func(l: String) -> void: lines.append(l))
	var how := ["TIMEOUT"]
	b.beaten.connect(func(mate: bool) -> void: how[0] = "MATE" if mate else "KING SHOT")
	while not b.done and t[0] < LIMIT:
		await get_tree().physics_frame
		t[0] += 1.0 / 60.0
		for e in get_tree().get_nodes_in_group("enemy"): # the lobby is not what this measures
			e.queue_free()
		if fmod(t[0], 15.0) < 0.016:
			for w: Weapon in wm.weapons: # it does not walk to the ammunition
				w.reserve = maxi(w.reserve, w.data.mag_size * 2)
	bot.stop()
	print("PLAYTEST RESULT: %s  %.0f s, %d moves, %d taken, %d left, you lost %.0f (struck: %s; %s), last %s" % [how[0], t[0] - maxf(0.0, t[1]), b.count - 19, b.taken_n, b.men.size(),
		POOL - hp.current_health, ", ".join(bites.keys().map(func(k: String) -> String: return "%s x%d" % [k, bites[k]])), by, " ".join(lines.slice(-6))])
	get_tree().quit()
