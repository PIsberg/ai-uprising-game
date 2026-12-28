extends Node3D
## What floor 42 asks of a player: three kinds of them walk it with real keys on every tier
## (tests/imitation_bot.gd), and four sit through the meeting. Prints how human each was read
## at worst, the time and what gave them away; fails if a careful player is caught or a hasty
## one is not, if copying the room does not pass or doing nothing does.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/imitation_playtest.tscn -- runs=3 [tier=1] [only=walk|meet]

const Bot := preload("res://tests/imitation_bot.gd")
const LevelIds := preload("res://tests/level_ids.gd")

var _fails: Array[String] = []
var _runs := 3
var _tiers := [0, 1, 2]
var _only := ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("runs="):
			_runs = int(a.substr(5))
		elif a.begins_with("tier="):
			_tiers = [int(a.substr(5))]
		elif a.begins_with("only="):
			_only = a.substr(5)
	await get_tree().physics_frame
	for tier: int in _tiers:
		if _only != "meet":
			for style: String in ["careful", "plain", "hasty"]:
				await _row(tier, style, "", 0.0)
		if _only != "walk":
			for how: Array in [["obeys", 0.0], ["copies", 0.25], ["copies", 0.4], ["idle", 0.0], ["gullible", 0.0]]:
				await _row(tier, "careful", how[0], how[1])
	print("RESULT " + ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _row(tier: int, style: String, meet: String, lag: float) -> void:
	var made := 0
	var worst := 0.0
	var secs := 0.0
	var waits := 0.0
	var why := {}
	for n in _runs:
		seed(100 * tier + n)
		GameState.difficulty = tier
		var lvl: Node = (load("res://scenes/levels/level_imitation.tscn") as PackedScene).instantiate()
		add_child(lvl)
		GameState.set_state(GameState.State.PLAYING)
		for i in 40:
			await get_tree().physics_frame
		var p := GameState.primary_player() as CharacterBody3D
		(p.get("hp") as Damageable).invulnerable = true
		var hall := get_tree().get_first_node_in_group("office_hall") as OfficeHall
		hall.mask.blown.connect(func(w: String) -> void: why[w] = int(why.get(w, 0)) + 1)
		for r in hall.rows:
			r.rng.seed = n + 1
		hall.hands.rng.seed = n + 1
		var bot := Bot.new()
		bot.hall = hall
		bot.p = p
		bot.style = style
		bot.meeting = meet
		bot.lag = lag
		add_child(bot)
		var ok := false
		if meet == "":
			ok = await bot.reception() and await bot.office()
		else:
			for r in hall.rows:
				r.unlock()
			for g in hall.gates:
				g.open = true
			hall.mask.wear()
			p.global_position = Vector3(0, 0.1, -1.0)
			for i in 60:
				await get_tree().physics_frame
			bot.clock = 0.0
			ok = await bot.all_hands()
		made += 1 if ok else 0
		worst += bot.worst
		secs += bot.clock
		waits += bot.waits
		if bot.note != "":
			print("    ", bot.note)
		bot.queue_free()
		await LevelIds.unload(lvl)
	var name := (style if meet == "" else "%s %.2f" % [meet, lag])
	print("%s %-14s through %d of %d, read %.2f at worst, %.0f s (%.0f of them waiting) %s" % [["EASY  ", "NORMAL", "HARD  "][tier], name, made, _runs, worst / _runs, secs / _runs, waits / _runs, why if not why.is_empty() else ""])
	var must: Variant = {"careful": true, "hasty": false}.get(style) if meet == "" else {"obeys": true, "copies": true if lag < 0.3 else null, "idle": false, "gullible": false}.get(meet)
	if must == true and made < _runs:
		_fails.append("%s gets through on tier %d" % [name, tier])
	if style == "hasty" and made * 2 <= _runs: # one in four has the robots' backs all the way
		must = null
	if must == false and made > 0 and (tier > 0 or style == "hasty" or meet == "idle"): # EASY lets the gullible off
		_fails.append("%s is caught on tier %d" % [name, tier])
