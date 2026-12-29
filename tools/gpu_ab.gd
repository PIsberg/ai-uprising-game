extends Node
## What does one thing in the picture cost on the GPU, and does the picture need it? Builds a
## level at HIGH (tier=N), stops the game, and switches each knob off, on, off, on in ONE process
## from the player's own eye: off against off is the noise, and nothing before the measurement
## differs (docs/PERF_NOTES.md, "Graphics tiers", has what goes wrong between two processes).
## Prints the median GPU ms saved by switching it off and the share of pixels that moved. Windowed.
##   godot --path . tools/gpu_ab.tscn -- levels=neon,desert knobs=post,postmip,probe2 [size=1920x1080 | size=full] [scale=1.0] [tier=2] [frames=60] [burn=20] [out=<dir>]
## `views=N` also looks from N places a player can walk to, all over the level, for the pixels
## (the ms are the player's own view): one view that does not change proves nothing for a level.
## `laps=1` times each once. Without `knobs` it runs them all. A knob that finds nothing to switch in a level says so.

const LevelIds := preload("res://tests/level_ids.gd")
const KNOBS := ["ssao", "ssr", "fog", "glow", "msaa", "probe", "probe2", "post", "postmip", "flare", "hud", "particles",
	"shafts", "decals", "lamps", "lampshadow", "sun", "sunshadow", "sunpcss", "sunblend", "sunsplits", "sunfar", "softq", "robots"]
## A canvas shader that asks for screen mipmaps has the engine build them for the whole screen.
const MIP := "hint_screen_texture, filter_linear_mipmap"

var _opts := {"levels": "neon", "knobs": "", "size": "1920x1080", "scale": "1.0", "tier": "2", "frames": "60", "burn": "20", "out": "", "views": "0", "laps": "3"}
var _rid: RID
var _views: Array[Transform3D] = []
var _eye: Camera3D
var _own: Camera3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2 and _opts.has(kv[0]):
			_opts[kv[0]] = kv[1]
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _run() -> void:
	await _frames(2) # the saved window mode is applied deferred
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if _opts["size"] != "full":
		var wh: PackedStringArray = _opts["size"].split("x")
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(int(wh[0]), int(wh[1]))
	GraphicsSettings.quality = clampi(int(_opts["tier"]), 0, 3) as GraphicsSettings.Quality
	GraphicsSettings.render_scale = clampf(float(_opts["scale"]), 0.5, 1.0)
	GraphicsSettings._apply_viewport()
	_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_rid, true)
	var ids: PackedStringArray = String(_opts["levels"]).split(",")
	for i in ids.size():
		await _level(ids[i], i == 0)
	print("AB done")
	get_tree().quit()

func _level(id: String, first: bool) -> void:
	var path := "res://scenes/levels/level_%s.tscn" % id
	GameState.current_level_path = path
	GameState.reset_level_stats()
	GameState.set_state(GameState.State.PLAYING)
	var lvl: Node = (load(path) as PackedScene).instantiate()
	add_child(lvl)
	await _frames(120)
	_find_views(lvl)
	get_tree().paused = true
	Engine.time_scale = 0.0
	if first: # the first half minute runs faster than the throttled steady state
		var until := Time.get_ticks_msec() + int(float(_opts["burn"]) * 1000.0)
		while Time.get_ticks_msec() < until:
			await get_tree().process_frame
	print("AB %s, tier %d, window %s, render scale %.2f: %.2f ms GPU, %.0f MB video memory" % [id, GraphicsSettings.quality, get_window().size,
		get_viewport().scaling_3d_scale, await _median(), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	var knobs: Array = KNOBS if _opts["knobs"] == "" else Array(_opts["knobs"].split(","))
	for k: String in knobs:
		await _knob(id, k, lvl)
	Engine.time_scale = 1.0
	get_tree().paused = false
	_eye.queue_free()
	LevelIds.unload(lvl)
	await _frames(5)

func _find_views(lvl: Node) -> void:
	_views.clear()
	_eye = Camera3D.new()
	add_child(_eye)
	_own = get_viewport().get_camera_3d()
	if _own:
		_eye.fov = _own.fov
		_eye.far = _own.far
	var player := lvl.find_child("Player", true, false) as Node3D
	if player and int(_opts["views"]) > 0:
		seed(7) # the same places every time
		var i := 0
		for at in LevelIds.places(player.get_world_3d(), player.global_position, int(_opts["views"])):
			_views.append(Transform3D(Basis(Vector3.UP, i * 2.4) * Basis(Vector3.RIGHT, -0.12), at + Vector3.UP * 1.65))
			i += 1

func _median() -> float:
	var ms: Array[float] = []
	for i in int(_opts["frames"]):
		await RenderingServer.frame_post_draw
		ms.append(RenderingServer.viewport_get_measured_render_time_gpu(_rid))
	ms.sort()
	return ms[ms.size() / 2]

func _shot() -> Image:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img

func _knob(id: String, knob: String, lvl: Node) -> void:
	var switch := _switch(knob, lvl)
	if not switch.is_valid():
		print("AB   %-10s nothing to switch" % knob)
		return
	var on: Array[float] = []
	var off: Array[float] = []
	var shots: Array[Image] = []
	for lap in int(_opts["laps"]):
		switch.call(true)
		await _frames(8)
		on.append(await _median())
		if lap == 0:
			shots.append(await _shot())
		switch.call(false)
		await _frames(8)
		off.append(await _median())
		if lap == 0:
			shots.append(await _shot())
			switch.call(true)
			await _frames(8)
			shots.append(await _shot())
	on.sort()
	off.sort()
	var mid := on.size() / 2
	print("AB   %-10s costs %6.2f ms   (with %.2f..%.2f, without %.2f..%.2f)   pixels moved %.2f%% (noise %.2f%%), by %.2f/255 on average (%.2f)" % [
		knob, on[mid] - off[mid], on[0], on[-1], off[0], off[-1], _changed(shots[0], shots[1]), _changed(shots[0], shots[2]),
		_mean(shots[0], shots[1]), _mean(shots[0], shots[2])])
	_keep(id, knob, "own", shots)
	var moved := PackedStringArray()
	for v in _views.size():
		_eye.global_transform = _views[v]
		_eye.make_current()
		shots.clear()
		await _frames(30) # SSR and FSR2 look at the frames before, and those were somewhere else
		for on_now: bool in [true, false, true]:
			switch.call(on_now)
			await _frames(6)
			shots.append(await _shot())
		moved.append("%.2f/%.2f" % [_changed(shots[0], shots[1]), _changed(shots[0], shots[2])])
		_keep(id, knob, str(v), shots)
	if not moved.is_empty():
		print("AB   %-10s   from %d other places, pixels moved %%/noise %%: %s" % ["", moved.size(), "  ".join(moved)])
	switch.call(true)
	if _own:
		_own.make_current()
	await _frames(4)

func _keep(id: String, knob: String, view: String, shots: Array[Image]) -> void:
	if _opts["out"] == "":
		return
	DirAccess.make_dir_recursive_absolute(_opts["out"])
	shots[0].save_png("%s/%s_%s_%s_with.png" % [_opts["out"], id, knob, view])
	shots[1].save_png("%s/%s_%s_%s_without.png" % [_opts["out"], id, knob, view])

## func(on: bool), or an invalid Callable when the level has none of it.
func _switch(knob: String, lvl: Node) -> Callable:
	var env: Environment = null
	for we: WorldEnvironment in lvl.find_children("*", "WorldEnvironment", true, false):
		env = we.environment
	match knob:
		"ssao", "ssr", "glow":
			var p := knob + "_enabled"
			return (func(on: bool) -> void: env.set(p, on)) if env and env.get(p) else Callable()
		"fog":
			return (func(on: bool) -> void: env.volumetric_fog_enabled = on) if env and env.volumetric_fog_enabled else Callable()
		"msaa":
			var was := get_viewport().msaa_3d
			return (func(on: bool) -> void: get_viewport().msaa_3d = was if on else Viewport.MSAA_DISABLED) if was else Callable()
		"probe":
			return _hide(lvl.find_children("*", "ReflectionProbe", true, false))
		"probe2": # the one LevelBuilder._build_gi adds at HIGH over the room's own
			var two := lvl.find_children("*", "ReflectionProbe", true, false)
			return _hide(two.slice(1)) if two.size() > 1 else Callable()
		"post":
			return _hide([_overlay(lvl)])
		"postmip":
			var o := _overlay(lvl)
			if o == null or not (o.material as ShaderMaterial).shader.code.contains(MIP):
				return Callable()
			return _swap(o, func(code: String) -> String: return code.replace(MIP, "hint_screen_texture, filter_linear"))
		"flare":
			var o := _overlay(lvl)
			return _swap(o, func(code: String) -> String: return code.replace("int samples = 8;", "int samples = 0;")) if o else Callable()
		"hud":
			return _hide(get_tree().root.find_children("*", "CanvasLayer", true, false).filter(func(c: Node) -> bool: return c.name != "PostFX"))
		"particles":
			return _hide(get_tree().root.find_children("*", "GPUParticles3D", true, false) + get_tree().root.find_children("*", "CPUParticles3D", true, false))
		"shafts":
			return _hide(get_tree().get_nodes_in_group("light_shaft_meshes"))
		"decals":
			return _hide(lvl.find_children("*", "Decal", true, false))
		"lamps":
			return _hide(lvl.find_children("*", "OmniLight3D", true, false) + lvl.find_children("*", "SpotLight3D", true, false) + lvl.find_children("*", "AreaLight3D", true, false))
		"lampshadow":
			return _shadows(["OmniLight3D", "SpotLight3D", "AreaLight3D"], lvl)
		"sunshadow":
			return _shadows(["DirectionalLight3D"], lvl)
		"sun":
			return _hide(lvl.find_children("*", "DirectionalLight3D", true, false))
		"sunpcss": # a sun with a size gets its penumbra searched for, pixel by pixel
			return _sun(lvl, "light_angular_distance", 0.0)
		"sunblend":
			return _sun(lvl, "directional_shadow_blend_splits", false)
		"sunsplits":
			return _sun(lvl, "directional_shadow_mode", DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
		"sunfar":
			return _sun(lvl, "directional_shadow_max_distance", 70.0)
		"softq": # the filter of every shadow, one step down
			var q := int(GraphicsSettings.quality)
			var steps := [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_ULTRA]
			var lower := int(steps[maxi(q - 1, 0)])
			return func(on: bool) -> void:
				RenderingServer.directional_soft_shadow_filter_set_quality(steps[q] if on else lower)
				RenderingServer.positional_soft_shadow_filter_set_quality(steps[q] if on else lower)
		"robots":
			return _hide(get_tree().get_nodes_in_group("enemy"))
	push_error("gpu_ab: unknown knob '%s'" % knob)
	return Callable()

func _overlay(lvl: Node) -> ColorRect:
	for o in lvl.find_children("Overlay", "ColorRect", true, false):
		if o.get_parent().name == "PostFX":
			return o
	return null

func _hide(nodes: Array) -> Callable:
	var up := nodes.filter(func(n: Node) -> bool: return n != null and n.get("visible"))
	return (func(on: bool) -> void:
		for n: Node in up:
			n.set("visible", on)) if not up.is_empty() else Callable()

func _shadows(kinds: Array, lvl: Node) -> Callable:
	var lit: Array = []
	for k: String in kinds:
		lit.append_array(lvl.find_children("*", k, true, false).filter(func(l: Light3D) -> bool: return l.shadow_enabled))
	return (func(on: bool) -> void:
		for l: Light3D in lit:
			l.shadow_enabled = on) if not lit.is_empty() else Callable()

func _sun(lvl: Node, p: String, to: Variant) -> Callable:
	var lit := lvl.find_children("*", "DirectionalLight3D", true, false).filter(func(l: DirectionalLight3D) -> bool: return l.visible and l.shadow_enabled and l.get(p) != to)
	if lit.is_empty():
		return Callable()
	var was: Variant = lit[0].get(p)
	return func(on: bool) -> void:
		for l: DirectionalLight3D in lit:
			l.set(p, was if on else to)

func _swap(o: ColorRect, change: Callable) -> Callable:
	var mat := o.material as ShaderMaterial
	var was := mat.shader
	var other := Shader.new()
	other.code = change.call(was.code)
	return func(on: bool) -> void: mat.shader = was if on else other

## Share of pixels that moved by more than 6/255.
func _changed(a: Image, b: Image) -> float:
	var da := a.get_data()
	var db := b.get_data()
	var n := 0
	var seen := 0
	for px in range(0, da.size() / 3, 7):
		seen += 1
		if maxi(absi(da[px * 3] - db[px * 3]), absi(da[px * 3 + 1] - db[px * 3 + 1])) > 6:
			n += 1
	return 100.0 * n / seen

func _mean(a: Image, b: Image) -> float:
	var da := a.get_data()
	var db := b.get_data()
	var sum := 0
	var seen := 0
	for i in range(0, da.size(), 7):
		seen += 1
		sum += absi(da[i] - db[i])
	return float(sum) / seen
