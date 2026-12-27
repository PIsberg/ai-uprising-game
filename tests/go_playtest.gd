extends Node3D
## What a game against AlphaGo costs: a bot (tests/go_bot.gd) plays it to the end with the
## real keys, and this counts. No verdict but that it ended.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/go_playtest.tscn
##     -- seed=1 tier=1 skill=novice|good hands=1 gun=m9|gauss
##     -- sim=200      no scene: that many games by the rules and the clocks alone, for a
##                     player who places a stone every 3 to 7 s

const PLAYER := preload("res://scenes/player/player.tscn")

func _ready() -> void:
	var arg := {"seed": "1", "tier": "1", "skill": "novice", "hands": "1", "gun": "gauss", "show": "0", "cap": "240", "sim": "0"}
	for a in OS.get_cmdline_user_args():
		if a.contains("="):
			arg[a.get_slice("=", 0)] = a.get_slice("=", 1)
	seed(int(arg.seed))
	if int(arg.sim) > 0:
		_sim(int(arg.sim))
		return
	for w: Array in [[Vector3(0, -0.5, 0), Vector3(70, 1, 70)], [Vector3(24.5, 5, 0), Vector3(1, 10, 60)], [Vector3(-24.5, 5, 0), Vector3(1, 10, 60)], [Vector3(0, 5, 24.5), Vector3(50, 10, 1)], [Vector3(0, 5, -24.5), Vector3(50, 10, 1)]]:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w[1]
		cs.shape = bs
		body.add_child(cs)
		body.position = w[0]
		add_child(body)
	GameState.difficulty = int(arg.tier)
	var p := PLAYER.instantiate() as CharacterBody3D
	p.position = Vector3(2.2, 0.1, 21)
	add_child(p)
	GameState.set_state(GameState.State.PLAYING)
	for i in 5:
		await get_tree().physics_frame
	var wm: Node = p.get("weapon_holder")
	if arg.gun != "m9":
		wm.call("add_weapon", load("res://scenes/weapons/%s.tscn" % arg.gun))
	var hp: Damageable = p.get("hp")
	hp.max_health = 100000.0
	hp.current_health = 100000.0
	var g := AlphaGo.new()
	add_child(g)
	g.rng.seed = int(arg.seed)
	var bot: Node = preload("res://tests/go_bot.gd").new()
	bot.game = g
	bot.p = p
	bot.skill = arg.skill
	bot.hands = arg.hands == "1"
	bot.rng.seed = int(arg.seed)
	add_child(bot)
	g.on = false
	var t := 0.0
	var clock := [0.0]
	var lines: Array[String] = []
	var tally := {"white": 0, "god": 0, "opened": 0}
	GameState.hand_of_god.connect(func() -> void: tally["god"] += 1)
	g.let_go.connect(func(_i: int) -> void: tally["opened"] += 1)
	g.lost_game.connect(func() -> void: lines.append("lost at %.0f s with %d taken" % [clock[0], g.took]))
	g.placed.connect(func(i: int, c: int, n: int) -> void:
		tally["white"] += int(c == GoRules.WHITE)
		if arg.show == "1":
			print("%5.1f %s %s%s" % [clock[0], "it " if c == GoRules.BLACK else "you", GoRules.name_of(i), " takes %d" % n if n else ""]))
	g._begin()
	while not g.done and t < float(arg.cap):
		await get_tree().physics_frame
		t += 1.0 / 60.0
		clock[0] = t
		if fmod(t, 5.0) < 0.016:
			for w: Weapon in wm.get("weapons"):
				w.reserve = maxi(w.reserve, w.data.mag_size)
	print("%s hands=%s tier %s seed %s %s: %s in %.0f s; %s; moves %d, yours %d, hand opened %d, move 78 %d; took %d gave %d; lost %.0f health" % [arg.skill, arg.hands, arg.tier, arg.seed, arg.gun, "WON" if g.done else "NOT WON", t, lines, g.moves, tally["white"], tally["opened"], tally["god"], g.took, g.gave, 100000.0 - hp.current_health])
	if arg.show == "1":
		print("  bot: %s" % bot.why)
	print("RESULT ", "PASS" if g.done else "FAIL")
	get_tree().quit(0 if g.done else 1)

## Games by the clock: how often a player wins the first game, and how long until they win one.
func _sim(n: int) -> void:
	var rng := RandomNumberGenerator.new()
	for tier in 3:
		for skill in ["novice", "good"]:
			for every: float in [3.0, 4.5, 7.0]:
				rng.seed = 7
				var first := 0
				var times: Array[float] = []
				for k in n:
					var t := 0.0
					var games := 0
					while t < 500.0:
						games += 1
						var r := _one(rng, tier, skill, maxf(every, AlphaGo.GETS[tier]), games)
						t += r[1]
						if r[0]:
							break
						t += 4.0
					first += int(games == 1)
					times.append(t)
				times.sort()
				print("tier %d %-6s a stone every %.1f s: first game won %3d %%, won after %4.0f s (median), %4.0f s (9 in 10)" % [tier, skill, maxf(every, AlphaGo.GETS[tier]), 100 * first / n, times[n / 2], times[n * 9 / 10]])
	print("RESULT PASS")
	get_tree().quit(0)

## [won, s] of one game.
func _one(rng: RandomNumberGenerator, tier: int, skill: String, every: float, game: int) -> Array:
	var b := GoRules.start()
	for i in AlphaGo.STARS.slice(0, AlphaGo.handicap(tier, game)):
		b[i] = GoRules.WHITE
	var ko := -1
	var took := 0
	var gave := 0
	var t := 0.0
	var its := 0.0
	var mine := every
	while t < 600.0:
		if its <= mine:
			t = its
			var all := GoRules.ranked(b, GoRules.BLACK, ko, AlphaGo.LOSE[tier] - gave)
			if not all.is_empty():
				var k := 0
				if all.size() > 2 and rng.randf() < AlphaGo.slips(tier, game) and all[0][0] < AlphaGo.SURE:
					k = rng.randi_range(1, 2)
				var p := GoRules.play(b, all[k][1], GoRules.BLACK, ko)
				b = p["b"]
				ko = p["ko"]
				gave += (p["taken"] as PackedInt32Array).size()
				if gave >= AlphaGo.LOSE[tier]:
					return [false, t]
			its = t + AlphaGo.think_time(tier, game, took) + AlphaGo.place(all[0][1]).distance_to(AlphaGo.BOWL) / AlphaGo.SPEED[tier] + AlphaGo.AIMS[tier] + 1.1
		else:
			t = mine
			var i := -1
			if skill == "good":
				var all := GoRules.ranked(b, GoRules.WHITE, ko, AlphaGo.TAKE[tier] - took)
				i = all[0][1] if not all.is_empty() else -1
			else:
				i = _novice(b, ko, rng)
			if i >= 0:
				var p := GoRules.play(b, i, GoRules.WHITE, ko)
				if p["ok"]:
					b = p["b"]
					ko = p["ko"]
					took += (p["taken"] as PackedInt32Array).size()
					if took >= AlphaGo.TAKE[tier]:
						return [true, t]
			mine = t + every * rng.randf_range(0.8, 1.2)
	return [false, t]

func _novice(b: PackedInt32Array, ko: int, rng: RandomNumberGenerator) -> int:
	for i: int in GoRules.last_liberties(b, GoRules.BLACK):
		if GoRules.play(b, i, GoRules.WHITE, ko)["ok"]:
			return i
	for i: int in GoRules.last_liberties(b, GoRules.WHITE):
		if GoRules.play(b, i, GoRules.WHITE, ko)["ok"] and rng.randf() < 0.7:
			return i
	var out := []
	for i in 81:
		if b[i] == GoRules.BLACK:
			for n in GoRules.near(i):
				if b[n] == GoRules.EMPTY and GoRules.play(b, n, GoRules.WHITE, ko)["ok"]:
					out.append(n)
	return out[rng.randi() % out.size()] if not out.is_empty() else 40
