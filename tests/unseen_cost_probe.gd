# @lat: [[level-system#Procedural Generation#Paying Only for What Shows]]
extends Node
## Probe: a level does not pay on the GPU for what nobody can see in it (docs/PERF_NOTES.md,
## "Smoother and lighter"). In every level, at HIGH:
##  * the sun is off where it cannot get in, and on everywhere else. Its shadow maps and their
##    filter cost 3 to 8 ms at 1080p, under a roof too. In a roofed level this looks from all over
##    the floor towards the sun, past what is drawn and casts a shadow (not the colliders: a glass
##    roof has one): a level without env "sunlit" has to be shut on every one of those lines, and
##    one with it has to let the sun in somewhere, or the key only costs time;
##  * screen-space reflections are off where a level says nothing shows them (env "ssr": false),
##    also after the graphics tier is changed in play, and on in every other;
##  * the reflection probes fit in the atlas, which is allocated whole with the first of them:
##    8.4 MB a slot, and the engine's own 64 slots were half of all video memory.
##   godot --headless --path . --audio-driver Dummy res://tests/unseen_cost_probe.tscn [-- levels=neon,museum]

const LevelIds := preload("res://tests/level_ids.gd")
const FAR := 160.0

var _fails := 0
var _checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			only = a.trim_prefix("levels=").split(",")
	var slots := int(ProjectSettings.get_setting("rendering/reflections/reflection_atlas/reflection_count"))
	_check("reflection slots", slots <= 8, "%d, and each takes memory whether or not a probe uses it" % slots)
	var was := GraphicsSettings.quality
	var roofed := 0
	for id: String in LevelIds.all():
		if id == "01" or (not only.is_empty() and not only.has(id)):
			continue # 01 is a scene made by hand, with a sky
		var def: Dictionary = LevelDefs.get_def(id)
		var env: Dictionary = def.get("env", {})
		var open: bool = def.get("open_sky", false)
		var sunlit: bool = env.get("sunlit", false)
		GraphicsSettings.quality = GraphicsSettings.Quality.HIGH
		var lvl: Node3D = load("res://scenes/levels/level_%s.tscn" % id).instantiate()
		add_child(lvl)
		await get_tree().process_frame
		var probes := lvl.find_children("*", "ReflectionProbe", true, false).size()
		_check(id + " reflections", probes <= slots, "%d probes in %d slots" % [probes, slots])
		_ssr(id, lvl, env.get("ssr", true))
		var sun := _sun(lvl)
		if sun == null:
			_check(id, false, "has no sun at all")
		elif is_zero_approx(sun.light_energy):
			_check(id, not sun.visible, "its sun has no light in it, and is %s" % ("ON" if sun.visible else "off"))
		elif open:
			_check(id, sun.visible, "under the sky, the sun is %s" % ("on" if sun.visible else "OFF"))
		else:
			roofed += 1
			_check(id, sun.visible == sunlit, "roofed, sunlit %s, the sun is %s" % [sunlit, "on" if sun.visible else "off"])
			var from := _floor_points(lvl)
			var to := sun.global_transform.basis.z.normalized()
			var walls := _casters(lvl)
			var lit := 0
			var where := AABB()
			for p in from:
				if not _shaded(p, to, walls):
					where = where.expand(p) if lit else AABB(p, Vector3.ZERO)
					lit += 1
			_check(id + " points", from.size() >= 20, "%d on the floor, %d meshes that cast" % [from.size(), walls.size()])
			if sunlit:
				_check(id + " lets it in", lit > 0, "%d of %d points see it" % [lit, from.size()])
			else:
				_check(id + " is shut", lit == 0, "%d of %d points see it%s" % [lit, from.size(), "" if lit == 0 else ", between %s and %s" % [where.position, where.end]])
		LevelIds.unload(lvl)
		await get_tree().process_frame
	GraphicsSettings.quality = was
	if only.is_empty():
		_check("roofed levels looked at", roofed >= 11, str(roofed))
	print("%d checks, %d failed" % [_checks, _fails])
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(1 if _fails else 0)

func _ssr(id: String, lvl: Node, wanted: bool) -> void:
	var we := lvl.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment
	var seen := []
	for q: int in [GraphicsSettings.Quality.HIGH, GraphicsSettings.Quality.MEDIUM, GraphicsSettings.Quality.ULTRA, GraphicsSettings.Quality.HIGH]:
		GraphicsSettings.quality = q as GraphicsSettings.Quality
		if not seen.is_empty(): # the first is how the level was built
			GraphicsSettings.apply_to_environment(we.environment, bool(we.get_meta("open_sky", false)))
		seen.append(we.environment.ssr_enabled)
	_check(id + " ssr", seen == [wanted, false, wanted, wanted], "HIGH, MEDIUM, ULTRA, back: %s" % [seen])

## The builder's own: a storm's lightning is a directional light too, and starts dark.
func _sun(lvl: Node) -> DirectionalLight3D:
	for n in lvl.get_children():
		if n is DirectionalLight3D and (n as DirectionalLight3D).shadow_enabled:
			return n
	return null

## Chest height over the middle and the corners of every piece of ground-floor navmesh. The top
## of the roof is navmesh as well, so only what lies low counts.
func _floor_points(lvl: Node) -> PackedVector3Array:
	var out := PackedVector3Array()
	for r: NavigationRegion3D in lvl.find_children("*", "NavigationRegion3D", true, false):
		var nm := r.navigation_mesh
		if nm == null:
			continue
		var v := nm.get_vertices()
		for i in nm.get_polygon_count():
			var poly := nm.get_polygon(i)
			var mid := Vector3.ZERO
			for k in poly:
				mid += v[k]
			mid /= poly.size()
			if mid.y > 2.5:
				continue
			out.append(r.global_transform * mid + Vector3.UP)
			for k in poly:
				out.append(r.global_transform * mid.lerp(v[k], 0.8) + Vector3.UP)
	# A few hundred will do; which ones does not depend on the run.
	var step := maxi(1, out.size() / 400)
	var some := PackedVector3Array()
	for i in range(0, out.size(), step):
		some.append(out[i])
	return some

## [bounds in the world, world to mesh, triangles] of everything drawn that casts a shadow.
func _casters(lvl: Node) -> Array:
	var out := []
	for r: NavigationRegion3D in lvl.find_children("*", "NavigationRegion3D", true, false):
		r.visible = true # a room that is hidden until somebody gets there (the lift of B-7)
	for mi: MeshInstance3D in lvl.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree() or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var box := mi.global_transform * mi.get_aabb()
		if box.size.x * box.size.z < 4.0:
			continue # no roof
		var tm := mi.mesh.generate_triangle_mesh()
		if tm:
			out.append([box, mi.global_transform.affine_inverse(), tm])
	return out

func _shaded(p: Vector3, to: Vector3, walls: Array) -> bool:
	for w: Array in walls:
		if (w[0] as AABB).intersects_segment(p, p + to * FAR) == null:
			continue
		var back: Transform3D = w[1]
		if not (w[2] as TriangleMesh).intersect_ray(back * p, (back.basis * to).normalized()).is_empty():
			return true
	return false
