extends Node
## What does each level hold in memory, and does it give it back? Boots into nothing, then for
## every level: builds it, lets it settle, prints the engine's heap, node, object and resource
## counts (and video memory in a window), frees it the way the tests do and prints what stayed.
## `left` is the heap against the reading before the level: caches the next level uses again
## (scripts, enemy and prop scenes, sounds) are in it, so look at a second lap (laps=2): what a
## level adds then, it leaks.
##   godot --headless --path . --audio-driver Dummy tools/memory_census.tscn [-- levels=01,neon laps=2]
##   godot --path . tools/memory_census.tscn -- levels=neon tier=2      # with video memory
## `sounds=0` does not wait for the synth (it changes the heap, not the video memory).
## `hold=S` keeps the last level up S seconds for tools/remote_profile.gd vram=N to look at.
## Findings live in docs/PERF_NOTES.md.

const LevelIds := preload("res://tests/level_ids.gd")
const MB := 1048576.0

var _opts := {"levels": "", "laps": "1", "settle": "3", "hold": "0", "tier": "", "size": "", "scale": "", "sounds": "1"}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2 and _opts.has(kv[0]):
			_opts[kv[0]] = kv[1]
	_run.call_deferred()

func _wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await get_tree().create_timer(0.25).timeout
		t += 0.25

func _heap() -> float:
	return OS.get_static_memory_usage() / MB

func _line(what: String, before: float) -> void:
	var p := func(m: int) -> int: return int(Performance.get_monitor(m))
	print("MEM %-22s heap %7.1f MB (%+7.1f) nodes %6d objects %7d resources %5d orphans %4d | video %7.1f MB: textures %7.1f buffers %6.1f" % [
		what, _heap(), _heap() - before, p.call(Performance.OBJECT_NODE_COUNT), p.call(Performance.OBJECT_COUNT),
		p.call(Performance.OBJECT_RESOURCE_COUNT), p.call(Performance.OBJECT_ORPHAN_NODE_COUNT),
		p.call(Performance.RENDER_VIDEO_MEM_USED) / MB, p.call(Performance.RENDER_TEXTURE_MEM_USED) / MB,
		p.call(Performance.RENDER_BUFFER_MEM_USED) / MB])

func _run() -> void:
	if DisplayServer.get_name() != "headless":
		if _opts["size"] != "":
			var wh: PackedStringArray = _opts["size"].split("x")
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
		if _opts["tier"] != "":
			GraphicsSettings.quality = clampi(int(_opts["tier"]), 0, 3) as GraphicsSettings.Quality
		if _opts["scale"] != "":
			GraphicsSettings.render_scale = clampf(float(_opts["scale"]), 0.5, 1.0)
		GraphicsSettings._apply_viewport()
		print("MEM window %s, tier %d, render scale %.2f" % [DisplayServer.window_get_size(), GraphicsSettings.quality, GraphicsSettings.render_scale])
	_line("boot", _heap())
	var t0 := Time.get_ticks_msec()
	var b := _heap()
	while _opts["sounds"] != "0" and not SoundSynth.is_all_ready():
		await _wait(0.25)
	_line("sounds built (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0), b)
	var ids: Array = LevelIds.all() if _opts["levels"] == "" else Array(_opts["levels"].split(","))
	var laps := int(_opts["laps"])
	for lap in laps:
		for i in ids.size():
			var id := String(ids[i])
			var before := _heap()
			var path := "res://scenes/levels/level_%s.tscn" % id
			GameState.current_level_path = path
			GameState.reset_level_stats()
			GameState.set_state(GameState.State.PLAYING)
			var t := Time.get_ticks_usec()
			var lvl: Node = (load(path) as PackedScene).instantiate()
			add_child(lvl)
			var built := (Time.get_ticks_usec() - t) / 1000.0
			await _wait(float(_opts["settle"]))
			_line("%s built in %.0f ms" % [id, built], before)
			if lap == laps - 1 and i == ids.size() - 1:
				await _wait(float(_opts["hold"]))
			LevelIds.unload(lvl)
			await _wait(1.0)
			_line("%s left" % id, before)
	print("MEM done")
	get_tree().quit()
