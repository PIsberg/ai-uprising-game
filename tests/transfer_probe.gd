extends Node
## TRANSFER LEARNING: a cleared level by another level's rule (RuleBook, Transfer,
## GameState.transfer), picked on the campaign map.
##   the map offers rules for a cleared sector alone, [T] goes through them, and deploying
##     takes the picked one along; it does not follow the cursor to the next sector
##   the replay is outside the campaign: neither the front, Continue nor the board moves, and
##     TRY AGAIN costs what it had earned, not the run
##   clearing it is written down and paid once, all five rules make the achievement, and the
##     way on is back to the map; another level ends it
##   a quarter of the gravity is for all, who come later too, and is given back
## Then every level by every rule it takes, on the real thing:
##   the system the rule needs is there and none of the same kind already is
##   eye and wind have the sky; the beat is the song's; a jump stays under a roof
##   from everywhere in the open there is a lee in the time the warning gives
##   it can be stopped again, and what it changed is as before
##   godot --headless --path . --audio-driver Dummy res://tests/transfer_probe.tscn   # -- levels=grok,titan | only=book,map,run,light,back
## With `--fixed-fps 60 ... -- soak=20 [levels=...]` it fights 20 s in every level by every rule
## instead, and prints what fell and what hit: for whoever changes one of the five.

const LevelIds := preload("res://tests/level_ids.gd")
const PATH := "user://transfer_probe_records.cfg"
const GRID := 6.0 ## m between the places asked about

var _fails: Array[String] = []
var _soak := 0.0

func _check(ok: bool, what: String, detail: String = "") -> void:
	print(("  ok   " if ok else "  FAIL ") + what + (" " + detail if detail != "" else ""))
	if not ok:
		_fails.append(what + " " + detail)

func _ready() -> void:
	add_to_group("holds_events")
	_run.call_deferred()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _path(id: String) -> String:
	return "res://scenes/levels/level_%s.tscn" % id

func _run() -> void:
	var levels: Array = []
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			levels = Array(a.trim_prefix("levels=").split(","))
		elif a.begins_with("only="):
			only = Array(a.trim_prefix("only=").split(","))
		elif a.begins_with("soak="):
			_soak = float(a.trim_prefix("soak="))
	if _soak > 0.0:
		for id: String in RuleBook.TAKES:
			for kind: String in RuleBook.takes(id):
				if levels.is_empty() or id in levels:
					await _fight(id, kind)
		_done()
		return
	var parts := {"book": _book, "map": _map, "run": _state, "light": _light, "back": _there_and_back}
	GameState.board_path = PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	for id: String in RuleBook.TAKES:
		if (levels.is_empty() and only.is_empty()) or id in levels:
			await _level(id)
	for part: String in parts: # the way there and back last: it changes the scene
		if (levels.is_empty() and only.is_empty()) or part in only:
			await (parts[part] as Callable).call()
	_done()

func _done() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	print("RESULT %s" % ("PASS" if _fails.is_empty() else "FAIL"))
	for f in _fails:
		print("  - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)

# ---------- what goes where ----------

const HOME := {"eye": "attention", "cold": "cold_front", "beat": "groove", "dark": "dark_hall", "light": "crowd_vote"}

func _book() -> void:
	print("[THE BOOK]")
	var campaign: Array = GameState.campaign().map(func(p: String) -> String: return GameState.level_id_from_path(p))
	var stray: Array = RuleBook.TAKES.keys().filter(func(id: String) -> bool: return id not in campaign)
	_check(stray.is_empty(), "every level in it is one of the campaign's", str(stray))
	var lent := {}
	var own: Array[String] = []
	for id: String in RuleBook.TAKES:
		var def := LevelDefs.get_def(id)
		for kind: String in RuleBook.takes(id):
			lent[kind] = int(lent.get(kind, 0)) + 1
			if def.has(HOME[kind]):
				own.append("%s has %s" % [id, kind])
	_check(own.is_empty(), "no level is lent what it has", str(own))
	_check(lent.size() == RuleBook.KINDS.size(), "each rule is lent somewhere", str(lent))
	_check(RuleBook.takes("archon").is_empty() and RuleBook.takes("no such level").is_empty(), "and some levels take none")

# ---------- the map ----------

func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	return e

func _map() -> void:
	print("[THE MAP]")
	GameState.clear_save()
	GameState.level_bests.clear()
	GameState.level_transfers.clear()
	var ids: Array = GameState.campaign().map(func(p: String) -> String: return GameState.level_id_from_path(p))
	GameState.max_level_reached = 4
	var map: Control = (load("res://scenes/ui/campaign_map.tscn") as PackedScene).instantiate()
	add_child(map)
	await _ticks(3)
	_check(map.rules_of(0) == RuleBook.takes(ids[0]) and not map.rules_of(0).is_empty(), "a cleared sector offers what it takes", str(map.rules_of(0)))
	_check(map.rules_of(4).is_empty() and map.rules_of(5).is_empty(), "the front and what lies past it do not")
	_check(not (map._rule_box as Control).visible, "so the cursor on the front shows no rules")
	map._set_intel(1)
	var rules: Array = map.rules_of(1)
	var row: Node = map._rule_row
	_check((map._rule_box as Control).visible and row.get_child_count() == rules.size() and map._rule == "", "one button for each, and none picked", "(%d of %d)" % [row.get_child_count(), rules.size()])
	map._unhandled_input(_key(KEY_T))
	_check(map._rule == rules[0] and (row.get_child(0) as Button).button_pressed and (map._rule_go as Control).visible, "[T] picks the first")
	_check((map._rule_text as Label).text.contains(tr(RuleBook.lent_text(rules[0]))) and (map._rule_text as Label).text.contains(str(GameState.TRANSFER_BONUS)), "and says what it does and pays", (map._rule_text as Label).text)
	for i in rules.size():
		map._unhandled_input(_key(KEY_T))
	_check(map._rule == "", "after the last the sector's own again")
	(row.get_child(0) as Button).pressed.emit()
	_check(map._rule == rules[0], "a click picks too")
	map._set_intel(2)
	_check(map._rule == "", "a pick does not follow the cursor to another sector")
	GameState.level_transfers = {ids[1]: [rules[0]]}
	map._set_intel(1)
	_check((row.get_child(0) as Button).text.begins_with("✓") and not (row.get_child(1) as Button).text.begins_with("✓"), "what was cleared by a rule is ticked")
	map._pick_rule(rules[0])
	_check(not (map._rule_text as Label).text.contains(str(GameState.TRANSFER_BONUS)), "and pays no second time")
	GameState.level_bests[ids[4]] = "B"
	_check(map.rules_of(4) == RuleBook.takes(ids[4]), "the last sector counts as cleared by its rank")
	map.queue_free()
	await _ticks(2)
	GameState.level_transfers.clear()
	GameState.level_bests.clear()

# ---------- outside the campaign ----------

func _state() -> void:
	print("[THE RUN]")
	var heard: Array = []
	var hear := func(n: int) -> void: heard.append(n)
	GameState.transferred.connect(hear)
	GameState.level_index = 6
	GameState.max_level_reached = 6
	GameState.score = 500
	GameState.save_progress()
	var a: String = "gpt"
	# As go_to_level leaves it, without the change of scene: that would free this probe.
	GameState.transfer = {"level": a, "rule": "beat", "score": 500}
	GameState.current_level_path = _path(a)
	_check(GameState.transfer_rule(a) == "beat" and GameState.transfer_rule("titan") == "", "the rule is that level's and no other's")
	GameState.score = 900
	GameState.save_progress()
	var cf := ConfigFile.new()
	cf.load(GameState.SAVE_PATH)
	_check(int(cf.get_value("run", "score", -1)) == 500, "nothing is saved on the way", str(cf.get_value("run", "score", -1)))
	GameState.level_boards.clear()
	var r: Dictionary = GameState.grade_level()
	var st: Dictionary = r["stats"]
	_check(st.get("transfer") == "beat" and st.get("transfer_new") == true and not st.has("board_place"), "a clear says by which rule, and is on no board")
	_check(GameState.level_transfers.get(a) == ["beat"] and GameState.score == 900 + GameState.TRANSFER_BONUS and heard == [1], "it is written down and paid", "%d %s" % [GameState.score, heard])
	r = GameState.grade_level()
	_check((r["stats"] as Dictionary).get("transfer_new") == false and GameState.score == 900 + GameState.TRANSFER_BONUS, "once")
	cf = ConfigFile.new()
	cf.load(GameState.SAVE_PATH)
	_check(int(cf.get_value("run", "score", -1)) == 900 + GameState.TRANSFER_BONUS and int(cf.get_value("run", "level_index", -1)) == 6, "the save has the score, and stands where it stood")
	GameState.level_transfers.clear()
	GameState._load_level_transfers()
	_check(GameState.level_transfers.get(a) == ["beat"], "it is there after a restart")
	for k: String in ["eye", "cold", "dark", "light"]:
		GameState.note_transfer("mistral", k)
	_check(heard == [1, 2, 3, 4, 5], "each rule counts once however many levels", str(heard))
	_check(Achievements.is_unlocked("transfer_learning"), "all five are TRANSFER LEARNING")
	_check(Telemetry._mode() == "transfer", "the telemetry keeps it apart from the campaign's runs")
	GameState.transferred.disconnect(hear)

	var hud := preload("res://scenes/ui/hud.tscn").instantiate()
	add_child(hud)
	await _ticks(2)
	GameState.level_index = 6
	hud._last_stats = st
	hud._last_grade = "B"
	hud._on_level_completed()
	_check(hud.win_continue.text == tr("Campaign map  ▸") and not hud._auto_advance_armed, "the way on is the map, in your own time", hud.win_continue.text)
	_check((hud._highlights_label as Label).text.contains(tr("NEON ARCADE")), "and the debrief names the rule", (hud._highlights_label as Label).text)
	hud.queue_free()
	await _ticks(2)

	GameState.load_progress()
	_check(not GameState.is_transfer(), "Continue is the campaign's own")

## The whole way, with the scenes that go with it: map, briefing, level, TRY AGAIN, clear, map.
func _there_and_back() -> void:
	print("[THERE AND BACK]")
	var tree := get_tree()
	var ids: Array = GameState.campaign().map(func(p: String) -> String: return GameState.level_id_from_path(p))
	var at := ids.find("gemini")
	GameState.clear_save()
	GameState.level_transfers.clear()
	GameState.level_index = 9
	GameState.max_level_reached = 9
	GameState.score = 700
	GameState.upgrades.clear()
	GameState.save_progress()
	tree.current_scene = null # or the first change of scene takes this probe with it
	tree.change_scene_to_file("res://scenes/ui/campaign_map.tscn")
	await _scene("campaign_map")
	var map := tree.current_scene
	map._set_intel(at)
	map._pick_rule("beat")
	map._on_node_pressed(at)
	_check(GameState.transfer.get("rule") == "beat" and GameState.level_index == 9, "deploying takes the picked rule along, and the front stays", str(GameState.transfer))
	var rolled := 0
	for i in 12: # each of them had 6 in 10 to roll one
		GameState.go_to_level(_path("gemini"), false, "beat")
		rolled += int(GameState.directive_id != "")
	_check(rolled == 0, "no directive on top of it", "%d of 12" % rolled)
	GameState.score = 600 # bought something on the way
	GameState.load_level(_path("gemini"), false)
	await _scene("level_gemini")
	_check(Groove.now != null and GameState.level_index == 9, "the level is there with the rule")
	GameState.score += 250
	GameState.load_level(_path("gemini"))
	await _ticks(2)
	await _scene("level_gemini")
	_check(GameState.score == 600 and Groove.now != null, "TRY AGAIN costs what the replay had earned, and has the rule again", str(GameState.score))
	GameState.score += 100
	GameState.on_level_complete()
	await _ticks(4)
	GameState.advance_level()
	await _scene("campaign_map")
	map = tree.current_scene
	_check(GameState.level_index == 9 and GameState.score == 700 + GameState.TRANSFER_BONUS and not GameState.is_transfer(), "cleared, it is back on the map with what it earned", "%d %d" % [GameState.level_index, GameState.score])
	map._set_intel(at)
	_check((map._rule_row.get_node("beat") as Button).text.begins_with("✓"), "and the rule is ticked there")
	GameState.transfer = {"level": "gemini", "rule": "beat"}
	GameState.load_level(_path("range"))
	_check(not GameState.is_transfer(), "another level ends it")
	await _scene("level_range")
	GameState.transfer = {"level": "gemini", "rule": "beat"}
	tree.change_scene_to_file("res://scenes/ui/main_menu.tscn")
	await _scene("main_menu")
	_check(not GameState.is_transfer(), "and so does the main menu")

func _scene(name: String) -> void:
	for i in 400:
		await get_tree().create_timer(0.1, true, false, true).timeout
		var s := get_tree().current_scene
		if s != null and s.scene_file_path.get_file().get_basename() == name and s.is_node_ready():
			await _ticks(3)
			return
	_check(false, "comes to " + name, str(get_tree().current_scene))

# ---------- the gravity ----------

func _light() -> void:
	print("[LIGHT]")
	var bodies: Array[Node3D] = []
	for i in 2:
		var e := (LevelBuilder.enemy_scene("android") as PackedScene).instantiate() as Node3D
		bodies.append(e)
	var l := Transfer.make("light", Vector2(40, 40), 0.0, Vector3.FORWARD)
	add_child(l)
	add_child(bodies[0])
	await _ticks(20)
	add_child(bodies[1])
	await _ticks(20)
	_check(bodies.all(func(b: Node3D) -> bool: return is_equal_approx(b.get("gravity_scale"), Lightness.GRAVITY)), "a quarter for who is here and who comes later")
	l.call("dismiss")
	_check(bodies.all(func(b: Node3D) -> bool: return is_equal_approx(b.get("gravity_scale"), 1.0)), "and the whole of it after")
	for b in bodies:
		b.queue_free()
	await _ticks(2)

# ---------- every level by every rule it takes ----------

func _system(kind: String) -> Node:
	match kind:
		"eye": return AttentionHead.now
		"cold": return ColdFront.now
		"beat": return Groove.now
		"dark": return EchoSight.now
	var all := get_tree().root.find_children("*", "Lightness", true, false)
	return null if all.is_empty() else all[0]

func _level(id: String) -> void:
	print("[%s]" % id)
	var takes := RuleBook.takes(id)
	var def := LevelDefs.get_def(id)
	GameState.transfer = {"level": id, "rule": takes[0], "score": 0}
	GameState.current_level_path = _path(id)
	var lvl: Node = (load(_path(id)) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(3)
	var t := lvl.find_child("Transfer", true, false) as Transfer
	_check(t != null and _system(takes[0]) != null and t.is_ancestor_of(_system(takes[0])), "%s: the map's rule comes with it" % id)
	var p := GameState.primary_player() as CharacterBody3D
	if t == null or p == null:
		_check(false, "%s: nobody to play it" % id)
		LevelIds.unload(lvl)
		await _ticks(4)
		return
	(p.get("hp") as Damageable).invulnerable = true
	var map := p.get_world_3d().navigation_map
	for i in 80: # the map is made beside the game
		if NavigationServer3D.map_get_closest_point(map, p.global_position).distance_to(p.global_position) < 3.0:
			break
		await _ticks(1)
	var song: String = def.get("music", LevelBuilder.LEVEL_MUSIC.get(id, "music_techno"))
	for kind: String in takes:
		if kind != takes[0]:
			t.rule = Transfer.make(kind, def.get("floor_size", Vector2(60, 60)), AudioBus.music_bpm(song), Landmark.heading_for(def))
			t.kind = kind
			_check(_system(kind) == null, "%s: %s is not there of itself" % [id, kind])
			t.add_child(t.rule)
		await _ticks(6)
		_check(_system(kind) == t.rule, "%s by %s" % [id, RuleBook.KINDS[kind]["level"]])
		match kind:
			"eye":
				_check(def.get("open_sky", false), "%s: the eye has a sky to open in" % id)
			"cold":
				_check(def.get("open_sky", false), "%s: the wind has a sky to come from" % id)
				_shelter(id, t.rule as ColdFront, map, p)
			"beat":
				_check((t.rule as Groove).bpm > 60.0 and is_equal_approx((t.rule as Groove).bpm, AudioBus.music_bpm(song)), "%s: the beat is its song's" % id, "(%s, %.0f)" % [song, (t.rule as Groove).bpm])
			"dark":
				_check((def.get("lava", []) as Array).is_empty(), "%s: nothing burns underfoot in the dark" % id)
			"light":
				_check(not def.get("open_sky", false), "%s: a roof to jump under" % id)
		var gone := t.rule
		gone.call("dismiss")
		for i in 40:
			if _system(kind) == null:
				break
			await get_tree().create_timer(0.25, false).timeout
		_check(_system(kind) == null, "%s: %s can be stopped" % [id, kind])
	GameState.transfer = {}
	LevelIds.unload(lvl)
	await _ticks(4)

## `_soak` s of a fight: the player goes from robot to robot, hurts the nearest and is hurt back.
func _fight(id: String, kind: String) -> void:
	GameState.transfer = {"level": id, "rule": kind, "score": 0}
	GameState.current_level_path = _path(id)
	var lvl: Node = (load(_path(id)) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _ticks(60)
	var p := GameState.primary_player() as CharacterBody3D
	var hp := p.get("hp") as Damageable
	hp.floor_health = 1.0
	var n := {"hits": 0, "hurt": 0.0, "down": 0}
	hp.damaged.connect(func(amount: float, _from: Variant = null) -> void:
		n["hits"] += 1
		n["hurt"] += amount)
	GameState.enemy_killed.connect(func(_pts: int, _label: String) -> void: n["down"] += 1)
	var map := p.get_world_3d().navigation_map
	var end := GameState.game_time() + _soak
	var t := 0
	while GameState.game_time() < end:
		await _ticks(1)
		t += 1
		hp.current_health = hp.max_health
		var near: Node3D = null
		for e: Node3D in get_tree().get_nodes_in_group("enemy"):
			if near == null or e.global_position.distance_to(p.global_position) < near.global_position.distance_to(p.global_position):
				near = e
		if near == null:
			continue
		if t % 90 == 1 and near.global_position.distance_to(p.global_position) > 14.0:
			var road := NavigationServer3D.map_get_path(map, near.global_position, p.global_position, true)
			for i in range(1, road.size()):
				if road[i].distance_to(near.global_position) > 9.0:
					p.global_position = road[i - 1].lerp(road[i], clampf(9.0 / maxf(road[i - 1].distance_to(road[i]), 9.0), 0.0, 1.0)) + Vector3.UP * 0.2
					break
		if t % 20 == 0:
			GameState.register_shot()
			(near.get("hp") as Damageable).apply_damage(24.0, p)
	print("  %s by %s: %d down, hit %d times for %.0f" % [id, kind, n["down"], n["hits"], n["hurt"]])
	_check(_system(kind) != null and n["hits"] > 0, "%s by %s: they fight under it" % [id, kind]) # none may fall: a HIVE's shield
	GameState.transfer = {}
	LevelIds.unload(lvl)
	await _ticks(6)

## From wherever a player can stand in the wind, a lee within the time the warning gives.
func _shelter(id: String, f: ColdFront, map: RID, p: CharacterBody3D) -> void:
	var spots: Array[Vector3] = []
	var half := f.extent * 0.5 - Vector2(2, 2)
	var across := int(half.x * 2.0 / GRID)
	var along := int(half.y * 2.0 / GRID)
	for i in (across + 1) * (along + 1):
		var at := Vector3(-half.x + half.x * 2.0 * (i % (across + 1)) / across, 0.2,
			-half.y + half.y * 2.0 * floorf(float(i) / (across + 1)) / along)
		var on := NavigationServer3D.map_get_closest_point(map, at)
		if on.y > 0.6 or Vector2(on.x - at.x, on.z - at.z).length() > 0.3:
			continue
		var road := NavigationServer3D.map_get_path(map, p.global_position, on, true)
		if road.size() > 1 and road[road.size() - 1].distance_to(on) < 0.6:
			spots.append(on)
	var late: Array[String] = []
	var worst := 0.0
	var open := 0
	var keep := f.wind
	for w: Vector3 in f.winds:
		f.wind = w.normalized()
		for s in spots:
			if f.lee(s):
				continue
			open += 1
			var way := _nearest_lee(f, map, s)
			worst = maxf(worst, way)
			var time := ColdFront.WARN_FOR + (f.along(s) + f.reach()) / ColdFront.SPEED
			if way / 5.5 > time - 1.0:
				late.append("(%.0f, %.0f) %.0f m" % [s.x, s.z, minf(way, 999.0)])
	f.wind = keep
	_check(spots.size() > 40 and late.is_empty(), "%s: whoever walks at the warning makes it" % id,
		"(%d places, %d times in the open, farthest lee %.0f m%s)" % [spots.size(), open, worst, "" if late.is_empty() else "; too far from " + ", ".join(late.slice(0, 8)) + " and %d in all" % late.size()])

## m on foot from `s` to the nearest place out of the wind.
func _nearest_lee(f: ColdFront, map: RID, s: Vector3) -> float:
	var best := 1.0e6
	for step in 20:
		var ring := 2.0 * (step + 1)
		if ring > best:
			break
		var round := int(PI * ring)
		for k in round:
			var a := TAU * float(k) / round
			var at := s + Vector3(cos(a), 0, sin(a)) * ring
			var on := NavigationServer3D.map_get_closest_point(map, at)
			if on.y > 0.6 or Vector2(on.x - at.x, on.z - at.z).length() > 0.5 or not f.lee(on):
				continue
			var path := NavigationServer3D.map_get_path(map, s, on, true)
			if path.size() < 2 or path[path.size() - 1].distance_to(on) > 0.6:
				continue
			var way := 0.0
			for i in path.size() - 1:
				way += path[i].distance_to(path[i + 1])
			best = minf(best, way)
	return best
