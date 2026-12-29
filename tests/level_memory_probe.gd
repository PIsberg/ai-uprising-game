# @lat: [[level-system#Procedural Generation#What a Level Keeps]]
extends Node
## Probe: a level holds what it needs, all of it, and lets go of what only older levels needed
## (LevelBuilder._let_go and _load_roster; docs/PERF_NOTES.md, "Smoother and lighter"):
##  * after a level is built every robot its def names, every one a system of it picks by itself,
##    and where events can happen every one those bring, is in memory: none is read from disk in
##    the middle of a fight. And none is that the level has no use for;
##  * a robot only the last level had is still there, one only the level before that had is gone,
##    out of the engine's own cache as well;
##  * the same level again finds its scenes and loads nothing;
##  * the font's glyph atlases do not add up from level to level, and a sign that outlives the
##    change is drawn again;
##  * a spawner that goes in the very frame it spawns leaves no robot outside every tree: freed
##    at once it takes the robot along, on its way out it still lands it.
##   godot --headless --path . --audio-driver Dummy res://tests/level_memory_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")

var _fails := 0
var _checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _build(id: String) -> Node:
	var lvl: Node = (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
	add_child(lvl)
	return lvl

func _leave(lvl: Node) -> void:
	LevelIds.unload(lvl)
	await _frames(4)

## Every value anywhere in `v` that is a kind of robot, but for the names of props.
func _named(v: Variant, out: Dictionary) -> void:
	if v is Dictionary:
		for k: Variant in v:
			_named(v[k], out)
	elif v is Array:
		for x: Variant in v:
			_named(x, out)
	elif v is String and LevelBuilder.ENEMY_SCENES.has(v):
		out[v] = true

func _atlases() -> float:
	var ts := TextServerManager.get_primary_interface()
	var bytes := 0
	for rid in ThemeDB.fallback_font.get_rids():
		for size: Vector2i in ts.font_get_size_cache_list(rid):
			for i in ts.font_get_texture_count(rid, size):
				bytes += ts.font_get_texture_image(rid, size, i).get_data_size()
	return bytes / 1048576.0

func _has_size(px: int) -> bool:
	var ts := TextServerManager.get_primary_interface()
	for rid in ThemeDB.fallback_font.get_rids():
		for size: Vector2i in ts.font_get_size_cache_list(rid):
			if size.x == px and ts.font_get_glyph_list(rid, size).size() > 0:
				return true
	return false

func _run() -> void:
	GameState.reset_run()
	await _rosters()
	await _letting_go()
	await _culled()
	print("%d checks, %d failed" % [_checks, _fails])
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(1 if _fails else 0)

## What no def says: the kinds a level's own system calls in.
func _picked() -> Dictionary:
	var wild := []
	for wave: Array in ForgetfulWorld.WAVES:
		wild += wave
	var horde := []
	for row: Array in HordeDirector.POOL:
		horde.append(LevelBuilder.ENEMY_SCENES.find_key(row[1]))
	return {"guardrails": wild, "horde": horde, "crucible": [ModelMerge.SPARE, ModelMerge.BIG],
		"hivemind": [AntColony.KIND, AntColony.BUG_KIND], "suburb": ["vacuum"], "suburb_boss": ["vacuum"],
		"imitation": ["sentinel"]} # OfficeHall hires them

func _rosters() -> void:
	var picked := _picked()
	var late := []
	var idle := []
	var kinds := 0
	var with_events := 0
	var most := 0.0
	var where := ""
	var levels := LevelIds.all()
	for id: String in levels:
		GameState.current_level_path = "res://scenes/levels/level_%s.tscn" % id
		var lvl := _build(id)
		await _frames(3)
		var want := {}
		_named(LevelDefs.get_def(id), want)
		_named(picked.get(id, []), want)
		if GameState.events_in(GameState.current_level_path):
			with_events += 1
			# What the events call in, whichever way: GameState.EVENT_IDS.
			_named([GameState.ROGUE_SQUAD, Dropout.SQUAD, PrisonersDilemma.ROBOTS, Runaround.ROBOT,
				TextToRobot.KINDS, TrolleyProblem.HEAVY, "android"], want)
		for kind: String in want:
			kinds += 1
			if not ResourceLoader.has_cached(LevelBuilder.ENEMY_SCENES[kind]):
				late.append("%s in %s" % [kind, id])
		for kind: String in LevelBuilder.ENEMY_SCENES:
			if LevelBuilder._scene_cache.has(LevelBuilder.ENEMY_SCENES[kind]) and not want.has(kind):
				idle.append("%s in %s" % [kind, id])
		var mb := _atlases()
		if mb > most:
			most = mb
			where = id
		await _leave(lvl)
	_check("every robot a level can call in is there once it is built", kinds > 250 and late.is_empty(),
			"%d in %d levels%s" % [kinds, levels.size(), "" if late.is_empty() else ", not: " + ", ".join(PackedStringArray(late))])
	_check("and none it has no use for", idle.is_empty() and with_events > 10 and with_events < levels.size(),
			"%d levels have events%s" % [with_events, "" if idle.is_empty() else ", idle: " + ", ".join(PackedStringArray(idle))])
	_check("glyph atlases do not add up", most > 1.0 and most < 40.0, "at most %.1f MB, in %s" % [most, where])

func _letting_go() -> void:
	# TERMINATOR stands in one of these alone. Found in the defs, so that a new roster moves it.
	var ids: Array = LevelIds.all()
	GameState.current_level_path = "" # without the robots of the events
	var only := {}
	for id: String in ids:
		only[id] = {}
		_named(LevelDefs.get_def(id), only[id])
	var first := ""
	var kind := ""
	var rest := []
	for id: String in ids:
		for k: String in only[id]:
			var others := ids.filter(func(o: String) -> bool: return o != id and not only[o].has(k))
			if others.size() >= 2 and not ResourceLoader.has_cached(LevelBuilder.ENEMY_SCENES[k]):
				first = id
				kind = k
				rest = others.slice(0, 2)
				break
		if kind != "":
			break
	_check("a robot to follow", kind != "", "%s of %s, then %s" % [kind, first, rest])
	if kind == "":
		return
	var path: String = LevelBuilder.ENEMY_SCENES[kind]
	var sign_3d := Label3D.new()
	sign_3d.text = "STILL HERE"
	sign_3d.font_size = 47 # a size no level has
	add_child(sign_3d)
	await _frames(3)
	_check("a sign of our own is drawn", _has_size(47))
	await _leave(_build(first))
	_check("in its own level it is loaded", ResourceLoader.has_cached(path))
	var held: int = LevelBuilder.scene_at(path).get_instance_id()
	await _leave(_build(first))
	_check("the same level again has the same scene", LevelBuilder.scene_at(path).get_instance_id() == held)
	await _leave(_build(rest[0]))
	_check("one level on it is still there", ResourceLoader.has_cached(path))
	await _leave(_build(rest[1]))
	_check("two levels on it is gone", not ResourceLoader.has_cached(path))
	_check("a sign that outlives a level is drawn again", _has_size(47))
	sign_3d.queue_free()
	await _frames(2)

func _culled() -> void:
	var orphans := Node.get_orphan_node_ids().size()
	for wait in [0, 1]: # the engine frees what is queued before the deferred call, or after it
		var stage := Node3D.new()
		add_child(stage)
		var sp := EnemySpawner.new()
		sp.enemy_scene = LevelBuilder.enemy_scene("android")
		stage.add_child(sp) # no delay: its robot is made in here
		if wait == 0:
			sp.free()
		else:
			sp.queue_free()
		await _frames(4)
		var robots := get_tree().get_nodes_in_group("enemy").size()
		var left := Node.get_orphan_node_ids().size() - orphans
		_check("a spawner %s in the frame it spawns" % ["freed", "queued to be freed"][wait], robots == wait and left == 0,
				"%d robots, %d nodes outside the tree" % [robots, left])
		LevelIds.unload(stage)
		await _frames(2)
