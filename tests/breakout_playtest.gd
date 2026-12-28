extends Node3D
## What a game of Breakout costs: a bot (tests/breakout_bot.gd) plays it to the end with the
## real keys, and this counts. No verdict but that it ended.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/breakout_playtest.tscn
##     -- seed=1 tier=1 style=tunnel|plain gun=m9|gauss|smg

const PLAYER := preload("res://scenes/player/player.tscn")

func _ready() -> void:
	var arg := {"seed": "1", "tier": "1", "style": "tunnel", "gun": "gauss"}
	for a in OS.get_cmdline_user_args():
		if a.contains("="):
			arg[a.get_slice("=", 0)] = a.get_slice("=", 1)
	seed(int(arg.seed))
	for w: Array in [[Vector3(0, -0.5, 0), Vector3(60, 1, 60)], [Vector3(20.5, 5, 0), Vector3(1, 10, 60)], [Vector3(-20.5, 5, 0), Vector3(1, 10, 60)], [Vector3(0, 5, 27.5), Vector3(44, 10, 1)], [Vector3(0, 5, -27.5), Vector3(44, 10, 1)]]:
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
	p.position = Vector3(0, 0.1, 20)
	add_child(p)
	GameState.current_state = GameState.State.PLAYING
	for i in 5:
		await get_tree().physics_frame
	var wm: Node = p.get("weapon_holder")
	if arg.gun != "m9":
		wm.call("add_weapon", load("res://scenes/weapons/%s.tscn" % arg.gun))
	var hp: Damageable = p.get("hp")
	hp.max_health = 100000.0
	hp.current_health = 100000.0
	var g := Breakout.new()
	add_child(g)
	g.mind.rng.seed = int(arg.seed)
	var bot: Node = preload("res://tests/breakout_bot.gd").new()
	bot.game = g
	bot.p = p
	bot.style = arg.style
	bot.rng.seed = int(arg.seed)
	add_child(bot)
	var t := 0.0
	var at: Array[String] = []
	var run := [""]
	var clock := [0.0]
	g.scored.connect(func(_n: int) -> void: at.append("%.0f s" % clock[0]))
	g.judged.connect(func(c: bool) -> void: run[0] += "o" if c else ".")
	while not g.done and t < 400.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		clock[0] = t
		if fmod(t, 5.0) < 0.016:
			for w: Weapon in wm.get("weapons"):
				w.reserve = maxi(w.reserve, w.data.mag_size)
	print("%s tier %s seed %s %s: %s in %.0f s; goals %s; %d balls, caught %d; pushes %d; lost %.0f health; bricks left %d; %s" % [arg.style, arg.tier, arg.seed, arg.gun, "WON" if g.done else "NOT WON", t, at, g.mind.episode, g.caught, g.pushes, 100000.0 - hp.current_health, g.bricks.size(), run[0]])
	print("RESULT ", "PASS" if g.done else "FAIL")
	get_tree().quit(0 if g.done else 1)
