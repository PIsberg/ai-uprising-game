extends Node3D
## The PRISONER'S DILEMMA measured. First by its rules alone (no scene): ways a player might play
## it, against 2000 draws of four prisoners each: points, health lost and won, friends at the end,
##   quiet    never shoots           shoots   all four at every bell
##   answers  TIT FOR TAT with each  reads    the same, but goes on shooting one that has talked
##                                            three times running, and leaves alone who has not
##   takes    quiet, but shoots whoever has never answered a shot
## Then what the search for four places finds in real levels and costs. Fails if there is no
## dilemma (one that never looks does as well as one that reads), or if few places have room.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/dilemma_playtest.tscn -- [rules] [levels=gpt,desert]

const LevelIds := preload("res://tests/level_ids.gd")
const Q := DilemmaRules.QUIET
const T := DilemmaRules.TALK
const TIERS := ["EASY", "NORMAL", "HARD"]
const DRAWS := 2000

var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "neon", "assembly", "titan", "sublevel", "hivemind"]
var _fails: Array[String] = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a == "rules":
			_levels = []
	_run.call_deferred()

func _play(how: String, its: Array[int], my: Array[int]) -> int:
	match how:
		"quiet":
			return Q
		"shoots":
			return T
		"answers":
			return DilemmaRules.move("tit_for_tat", my, its)
		"reads":
			var n := its.size()
			if n >= 3 and its[n - 1] == T and its[n - 2] == T and its[n - 3] == T:
				return T
			return Q
		"takes":
			var n := its.size()
			if n >= 3 and its[n - 1] == T and its[n - 2] == T and its[n - 3] == T:
				return T
			if n < 2:
				return T if n == 1 else Q # one shot, to see
			return T if its.slice(2).count(T) == 0 and n >= 3 else Q
	return Q

func _run() -> void:
	seed(3)
	for tier in 3:
		var by := {}
		for how: String in ["quiet", "shoots", "answers", "reads", "takes"]:
			var points := 0.0
			var hurt := 0.0
			var healed := 0.0
			var friends := 0.0
			for k in DRAWS:
				var rest: Array = DilemmaRules.KINDS.keys().filter(func(w: String) -> bool: return w not in ["tit_for_tat", "hawk"])
				rest.shuffle()
				var bells := randi_range(PrisonersDilemma.BELLS.x, PrisonersDilemma.BELLS.y)
				for way: String in ["tit_for_tat", "hawk", rest[0], rest[1]]:
					var its: Array[int] = []
					var my: Array[int] = []
					for b in bells:
						var x := _play(how, its, my)
						var y := DilemmaRules.move(way, its, my)
						its.append(y)
						my.append(x)
						points += DilemmaRules.pay(x, y)
						if y == T:
							hurt += PrisonersDilemma.HURT_QUIET[tier] if x == Q else PrisonersDilemma.HURT_BOTH[tier]
						elif x == Q:
							healed += PrisonersDilemma.HEAL
					friends += int(its[-1] == Q and my[-1] == Q)
			by[how] = [points / DRAWS, hurt / DRAWS, healed / DRAWS, friends / DRAWS]
			print("%-6s %-8s %4.0f points, %4.0f health lost, %4.0f won, %.1f of 4 leave as friends" % [TIERS[tier], how, points / DRAWS, hurt / DRAWS, healed / DRAWS, friends / DRAWS])
		if by["reads"][1] >= by["quiet"][1] * 0.85:
			_fails.append("%s: reading them saves nothing" % TIERS[tier])
		if tier > 0 and by["quiet"][2] - by["quiet"][1] > -25.0:
			_fails.append("%s: never answering costs nothing" % TIERS[tier])
		if by["shoots"][3] > 0.5 or by["shoots"][1] < by["reads"][1]:
			_fails.append("%s: shooting everybody is the best way" % TIERS[tier])
	if not _levels.is_empty():
		await _tour()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _tour() -> void:
	GameState.difficulty = 1
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	var all := 0
	var fit := 0
	for id in _levels:
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		for i in 40:
			await get_tree().physics_frame
		var p := GameState.primary_player() as CharacterBody3D
		var world := p.get_world_3d()
		var got := 0
		var n := 0
		var most := 0
		for at in LevelIds.places(world, p.global_position, 24):
			n += 1
			var t0 := Time.get_ticks_usec()
			var s := PrisonersDilemma.find(world, at, Vector3.FORWARD.rotated(Vector3.UP, n * 1.7))
			most = maxi(most, Time.get_ticks_usec() - t0)
			got += int(s.size() == 4)
		all += n
		fit += got
		print("%-11s room at %2d of %2d places, %.1f ms at most" % [id, got, n, most / 1000.0])
		LevelIds.unload(lvl)
		for i in 5:
			await get_tree().physics_frame
	print("%d of %d places have room" % [fit, all])
	if fit < all * 0.35:
		_fails.append("few places have room: %d of %d" % [fit, all])
