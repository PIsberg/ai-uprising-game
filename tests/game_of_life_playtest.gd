extends Node3D
## GAME OF LIFE in real levels, played by the rules alone (the clock is not waited for): how
## often a level has room for a board where a player may be, and what the board does with
## four kinds of player on it:
##   stands   does nothing
##   steps    goes to a square next to theirs where nothing lives or is born
##   shoots   the same, and kills the nearest cell once a generation
##   learns   the same, and shoots the one that leaves the fewest next
## Prints for each: the most cells, how often it burned, and whether and when it was empty for
## good. Fails if a level has room in fewer than 15 % of places, if stepping does not help, or
## if shooting does not.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/game_of_life_playtest.tscn -- levels=gpt,desert games=6

const LevelIds := preload("res://tests/level_ids.gd")
const N := GameOfLife.N

var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "mistral"]
var _games := 5
var _fails: Array[String] = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a.begins_with("games="):
			_games = int(a.substr(6))
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	seed(11)
	var burnt := {}
	var empty := {}
	var games := {}
	for id in _levels:
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		GameState.set_state(GameState.State.PLAYING)
		GameState.difficulty = 1
		await _frames(30)
		var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
		p.set_physics_process(false)
		(p.get("hp") as Damageable).max_health = 1.0e6
		(p.get("hp") as Damageable).current_health = 1.0e6
		for e in get_tree().get_nodes_in_group("enemy"):
			e.queue_free()
		await _frames(3)
		var places: Array[Vector3] = []
		var asked := LevelIds.places(p.get_world_3d(), p.global_position, 60)
		for at in asked:
			if GameOfLife.fits(p.get_world_3d(), at):
				places.append(at)
		print("%s: room in %d of %d places" % [id, places.size(), asked.size()])
		if places.size() * 100 < asked.size() * 15:
			_fails.append("%s has no room for a board" % id)
		if places.is_empty():
			LevelIds.unload(lvl)
			await _frames(3)
			continue
		for how: String in ["stands", "steps", "shoots", "learns"]:
			var most := 0
			var burns := 0
			var ends: Array[int] = []
			var floors := 0
			for k in _games:
				p.global_position = places[(k * 7) % places.size()] + Vector3.UP * 0.3
				p.force_update_transform()
				await _frames(2)
				var g := GameState._event_life()
				if g == null:
					continue
				while g.ph == GameOfLife.Ph.LAY:
					await get_tree().physics_frame
				g.set_physics_process(false)
				floors += g.ground.count(1)
				var out := _play(g, p, how)
				most = maxi(most, out[0])
				burns += out[1]
				if out[2] >= 0:
					ends.append(out[2])
				games[how] = games.get(how, 0) + 1
				g.remove_from_group("game_of_life")
				g.queue_free()
				await _frames(1)
			burnt[how] = burnt.get(how, 0) + burns
			empty[how] = empty.get(how, 0) + ends.size()
			print("  %-7s most %3d cells, burned %3d times, empty for good %d of %d %s, floor %d" % [how, most, burns, ends.size(), _games, ends, floors / maxi(1, _games)])
		LevelIds.unload(lvl)
		await _frames(3)
	print("all: burned ", burnt, "  empty ", empty, "  games ", games)
	if burnt["steps"] * 4 > burnt["stands"]:
		_fails.append("stepping aside does not help")
	if empty["learns"] <= empty["stands"] or empty["learns"] * 2 < games["learns"]:
		_fails.append("shooting does not help")
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

## -> [most cells, burns, the last generation or -1 if it was never empty for good]
func _play(g: GameOfLife, p: CharacterBody3D, how: String) -> Array:
	var most := 0
	var burns := 0
	while g.ph != GameOfLife.Ph.OVER:
		g.ph = GameOfLife.Ph.RUN
		var here := g.square(p.global_position)
		if how != "stands" and here >= 0:
			var best := here
			for v in range(-1, 2):
				for u in range(-1, 2):
					var to := here + v * N + u
					if absi(to % N - here % N) > 1 or to < 0 or to >= N * N or not g.ground[to] or g.b[to]:
						continue
					var there: Array[int] = [to]
					if LifeRules.step(g.b, N, g.ground, there)[to] == 0 and (g.b[best] or g.next[here]):
						best = to
						g.next[here] = 0
			p.global_position = g.place(best)
			p.force_update_transform()
		if how in ["shoots", "learns"]:
			_shoot(g, p, how == "learns")
			if g.ph == GameOfLife.Ph.OVER:
				break
			g.ph = GameOfLife.Ph.RUN
		g._stand = [g.square(p.global_position)]
		g._refresh()
		g._generation()
		most = maxi(most, g.alive())
		var i := g.square(p.global_position)
		burns += int(i >= 0 and g.b[i] == 1)
	return [most, burns, g.gen if g.alive() == 0 else -1]

func _shoot(g: GameOfLife, p: CharacterBody3D, clever: bool) -> void:
	var all: Array[int] = []
	for i in N * N:
		if g.b[i]:
			all.append(i)
	all.sort_custom(func(i: int, j: int) -> bool: return g.place(i).distance_to(p.global_position) < g.place(j).distance_to(p.global_position))
	if all.is_empty():
		return
	var pick := all[0]
	if clever:
		var few := 9999
		for i: int in all.slice(0, 10):
			var b := g.b.duplicate()
			b[i] = 0
			var left := LifeRules.step(b, N, g.ground, [g.square(p.global_position)]).count(1)
			if left < few:
				few = left
				pick = i
	g.kill(pick)
