extends Node3D
## TEXT TO ROBOT measured. The duel, on a bare floor: a bot that sees the prompt `r` s late and
## fires every 0.3 s wants GIANT TITANIUM WAR MECH, FRIENDLY or TINY CARDBOARD DOG, SLEEPY, and
##   once      turns each word once and looks away
##   answers   keeps its eye on the word that is set next
##   silences  shoots the engineer first, for as long as it talks
## How many words it gets, by difficulty. And 12 real levels: how often there is room, what the
## search and the specks cost, and one robot of each made there. Fails if looking away gets half
## of the contested words on NORMAL, if answering in 0.3 s gets fewer than 8 of 10, or if fewer
## than half of the levels have room in 15 % of places.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/text_to_robot_playtest.tscn -- [duel] [levels=gpt,desert]

const LevelIds := preload("res://tests/level_ids.gd")
const PLAYER := preload("res://scenes/player/player.tscn")

var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "mistral", "neon", "assembly", "titan", "archon"]
var _fails: Array[String] = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a == "duel":
			_levels = []
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _sweep() -> void:
	for g in ["text_to_robot", "enemy", "hijacked", "pickup"]:
		for x in get_tree().get_nodes_in_group(g):
			x.remove_from_group(g)
			x.queue_free()
	await _frames(3)

func _run() -> void:
	seed(11)
	GameState._event_cd = 1.0e9
	await _duel()
	if not _levels.is_empty():
		await _tour()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

# ---------- the duel ----------

func _duel() -> void:
	var rig := Node3D.new()
	add_child(rig)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(60, 0.5, 60)
	cs.shape = bs
	body.add_child(cs)
	body.position.y = -0.25
	rig.add_child(body)
	var p := PLAYER.instantiate() as CharacterBody3D
	rig.add_child(p)
	p.global_position = Vector3(0, 0.1, 12)
	GameState.set_state(GameState.State.PLAYING)
	for tier in 3:
		GameState.difficulty = tier
		for how: Array in [["once", 0.3], ["answers", 0.2], ["answers", 0.3], ["answers", 0.45], ["silences", 0.3]]:
			var got := 0
			var fought := 0
			var whole := 0
			for k in 6:
				var want: Array = [0, 0, 0, 2] if k % 2 == 0 else [1, 1, 1, 1]
				var n := await _one(p, how[0], how[1], want)
				var asks := want.filter(func(w: int) -> bool: return w != 0).size()
				got += n - (4 - asks) # his own words nobody has to fight for
				fought += asks
				whole += int(n == 4)
			print("%s %-8s sees it %.2f s late: %d of %d contested words, %d of 6 prompts whole" % [["easy", "normal", "hard"][tier], how[0], how[1], got, fought, whole])
			if tier == 1 and how[0] == "once" and got * 2 >= fought:
				_fails.append("looking away is enough: %d of %d" % [got, fought])
			if tier == 1 and how[0] == "answers" and how[1] == 0.3 and got * 10 < fought * 8:
				_fails.append("answering is not enough: %d of %d" % [got, fought])
	await _sweep()
	rig.queue_free()
	await _frames(3)

func _one(p: Node, how: String, late: float, want: Array) -> int:
	await _sweep()
	var t := TextToRobot.new()
	add_child(t)
	while t.ph == TextToRobot.Ph.LAY:
		await get_tree().physics_frame
	var seen: Array[Array] = [] # what the board said, a frame each
	var gun := 0.0
	var on := -1
	var turned := {}
	while t.ph == TextToRobot.Ph.SAMPLE:
		await get_tree().physics_frame
		seen.append(t.words.map(func(w: TextToRobot.Word) -> int: return w.n))
		gun -= 1.0 / 60.0
		if gun > 0.0 or seen.size() < int(late * 60.0) + 1:
			continue
		if how == "silences" and t.writer.quiet <= 0.0:
			gun = 0.1 + (0.35 if on != 9 else 0.0)
			on = 9
			(t.writer.get_node("Damageable") as Damageable).apply_damage(18.0, p)
			continue
		var i := t.due()
		if how == "once":
			i = -1
			for k in 4:
				if not turned.has(k) and want[k] != t.words[k].n:
					i = k
					break
		if i < 0:
			continue
		if i != on: # the crosshair has to get there
			on = i
			gun = 0.35
			continue
		var there: int = t.words[i].n if how == "once" else seen[seen.size() - 1 - int(late * 60.0)][i]
		if there == want[i]:
			continue
		(t.words[i].get_node("Damageable") as Damageable).apply_damage(18.0, p)
		gun = maxf(0.3, late) # and see what it did
		if t.words[i].n == want[i]:
			turned[i] = true
	var n := 0
	for i in 4:
		n += int(t.words[i].n == want[i])
	return n

# ---------- the levels ----------

func _tour() -> void:
	GameState.difficulty = 1
	var roomy := 0
	for id in _levels:
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		GameState.set_state(GameState.State.PLAYING)
		await _frames(30)
		var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
		p.set_physics_process(false)
		var hp := p.get("hp") as Damageable
		hp.max_health = 1.0e6
		hp.current_health = 1.0e6
		await _sweep()
		var world := p.get_world_3d()
		var places: Array[Vector3] = []
		var worst := 0
		var slow := 0
		var asked := LevelIds.places(world, p.global_position, 60)
		for at in asked:
			var t0 := Time.get_ticks_usec()
			var w := TextToRobot.find(world, at)
			var cost := Time.get_ticks_usec() - t0
			worst = maxi(worst, cost)
			slow += int(cost > 25000)
			if not w.is_empty():
				places.append(at)
		roomy += int(places.size() * 100 >= asked.size() * 15)
		if slow > 2: # one may be the machine's: it goes by the wall clock
			_fails.append("%s: the search takes %.0f ms" % [id, worst / 1000.0])
		var made: Array[String] = []
		for mood in 3:
			if places.is_empty():
				break
			made.append(await _make(p, places.pick_random(), mood))
		print("%s: room in %d of %d places, search at worst %.1f ms; %s" % [id, places.size(), asked.size(), worst / 1000.0, "; ".join(made)])
		LevelIds.unload(lvl)
		await _frames(3)
	if roomy * 2 < _levels.size():
		_fails.append("only %d of %d levels have room" % [roomy, _levels.size()])

## One robot of that mood, giant: is it where it was made, and does it do what it says?
func _make(p: CharacterBody3D, at: Vector3, mood: int) -> String:
	await _sweep()
	p.global_position = at + Vector3.UP * 0.2
	p.force_update_transform()
	await _frames(2)
	var t: TextToRobot = null
	for k in 6:
		t = GameState._event_prompt()
		if t:
			break
		await _frames(2)
	if t == null:
		_fails.append("no prompt where there was room")
		return "none"
	var most := 0
	while t.ph == TextToRobot.Ph.LAY:
		var t0 := Time.get_ticks_usec()
		await get_tree().physics_frame
		most = maxi(most, Time.get_ticks_usec() - t0)
	t.writer.quiet = 1000.0
	t.words[TextToRobot.MOOD].put(mood)
	t._t = 1000.0
	while t.ph != TextToRobot.Ph.LIVE:
		await get_tree().physics_frame
	var e := t.robot
	var from := e.global_position
	await _frames(240)
	if not is_instance_valid(e):
		_fails.append("it did not live four seconds")
		return "dead"
	var under := e.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(e.global_position + Vector3.UP, e.global_position + Vector3.DOWN * 30.0, 1))
	if under.is_empty(): # down a ramp is no fall
		_fails.append("it fell out of the level, from %s to %s" % [t.global_position, e.global_position])
	if mood == 1 and e.global_position.distance_to(from) > 0.5:
		_fails.append("a sleeper went %.1f m" % e.global_position.distance_to(from))
	if mood == 2 and not e.hijacked:
		_fails.append("a friend is none")
	return "%s went %.1f m, %.0f ms for the specks" % [TextToRobot.WORDS[3][mood], e.global_position.distance_to(from), most / 1000.0]
