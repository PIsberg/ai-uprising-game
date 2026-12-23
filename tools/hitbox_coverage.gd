extends Node3D
## How much of what you see of a robot can you shoot? Renders every enemy scene
## alone on a clear background, from the front, a front quarter and the side at
## chest height, and casts a ray through every visible pixel on a grid against
## the enemy layer, as a hitscan does. Prints, per robot:
##   solid  share of its visible pixels whose shot meets it, per view;
##   head   the same for the pixels in the band that pays a headshot;
##   air    share of the shots that meet it where there is nothing to see;
##   box    the shape that takes the hits;
##   fit    with fit=1, up to three boxes (centre, size, in the robot's space) over
##          the part that lets shots through, for HitShell.BOXES.
## Pixels fainter than ALPHA (glows, shield bubbles) do not count as visible.
## Needs a window.
##   godot --path . res://tools/hitbox_coverage.tscn -- [only=brute,hunter] [out=<abs dir>] [fit=1]
## With out= each view is saved with the pixels that let a shot through in red.

const SIDE := 480
const STEP := 4
const ALPHA := 0.6
const VIEWS := [0.0, 45.0, 90.0]

var _out := ""
var _only: PackedStringArray = []
var _fit := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.trim_prefix("only=").split(",")
		elif a.begins_with("out="):
			_out = a.trim_prefix("out=")
		elif a == "fit=1":
			_fit = true
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	var sub := SubViewport.new()
	sub.size = Vector2i(SIDE, SIDE)
	sub.transparent_bg = true
	sub.own_world_3d = true
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub)
	var stage := Node3D.new()
	sub.add_child(stage)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	stage.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(cam)
	cam.make_current()
	for f in DirAccess.get_files_at("res://scenes/enemies"):
		if not f.ends_with(".tscn"):
			continue
		var id := f.get_basename()
		if not _only.is_empty() and not _only.has(id):
			continue
		await _robot(sub, stage, cam, id)
	print("DONE")
	get_tree().quit()

func _robot(sub: SubViewport, stage: Node3D, cam: Camera3D, id: String) -> void:
	var e: Node3D = (load("res://scenes/enemies/%s.tscn" % id) as PackedScene).instantiate()
	stage.add_child(e)
	e.position = Vector3.ZERO
	for i in 12:
		await get_tree().process_frame
	e.set_physics_process(false)
	e.position = Vector3.ZERO
	e.rotation = Vector3.ZERO
	e.visible = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	var top: float = maxf(1.0, RobotModel.body_top(e, e.get("_mesh_instances") if "_mesh_instances" in e else []))
	for c in e.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape: # ARCHON and the flyers are built round their shape
			top = maxf(top, (c as CollisionShape3D).position.y + (c as CollisionShape3D).shape.get_debug_mesh().get_aabb().end.y)
	var span := maxf(top * 1.5, 2.6)
	var head_y: float = e.call("head_y") if e.has_method("head_y") else -99.0
	var head_r := float(e.get("head_radius")) if "head_radius" in e else 0.0
	var head_seen := 0
	var head_met := 0
	var boxes: Array[String] = []
	for c in e.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape and not (c as CollisionShape3D).disabled:
			var ab: AABB = (c as CollisionShape3D).shape.get_debug_mesh().get_aabb()
			boxes.append("%.2fx%.2fx%.2f at y %.2f" % [ab.size.x, ab.size.y, ab.size.z, (c as CollisionShape3D).position.y])
	var solid: Array[String] = []
	var seen_all := 0
	var met_all := 0
	var air := 0
	var grids := {} # view -> cells: 0 nothing there, 1 seen and hit, 2 seen and missed
	for yaw: float in VIEWS:
		var dir := Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, 0, -1) # robots face -Z
		cam.size = span
		cam.position = Vector3(0, top * 0.5, 0) + dir * 30.0
		cam.look_at(Vector3(0, top * 0.5, 0))
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := sub.get_texture().get_image()
		img = sub.get_texture().get_image() # the first read of a new texture can be partly blank (godot#126824)
		var space := stage.get_world_3d().direct_space_state
		var seen := 0
		var met := 0
		var grid := PackedByteArray()
		for y in range(0, SIDE, STEP):
			for x in range(0, SIDE, STEP):
				var vis := img.get_pixel(x, y).a >= ALPHA
				var from := cam.project_ray_origin(Vector2(x + 0.5, y + 0.5))
				var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(Vector2(x, y)) * 80.0, 4)
				var hit := not HitShell.ray(space, q).is_empty()
				grid.append(0 if not vis else (1 if hit else 2))
				seen += int(vis)
				met += int(vis and hit)
				air += int(hit and not vis)
				if vis and absf(from.y - head_y) <= head_r:
					head_seen += 1
					head_met += int(hit)
				if _out != "" and vis and not hit:
					img.fill_rect(Rect2i(x, y, STEP - 1, STEP - 1), Color.RED)
		grids[yaw] = grid
		seen_all += seen
		met_all += met
		solid.append("%3.0f" % (100.0 * met / maxi(1, seen)))
		if _out != "":
			img.save_png("%s/%s_%d.png" % [_out, id, int(yaw)])
	print("BOX %-12s solid %3.0f%%  (front, quarter, side: %s)  head %3.0f%% at %.2f +-%.2f  air %3.0f%%  top %.1f  %s" % [id, 100.0 * met_all / maxi(1, seen_all),
			", ".join(solid), 100.0 * head_met / maxi(1, head_seen), head_y, head_r, 100.0 * air / maxi(1, air + met_all), top, "; ".join(boxes)])
	if _fit:
		_boxes(id, grids[0.0], grids[90.0], span, top * 0.5)
	e.queue_free()
	for i in 3:
		await get_tree().process_frame

## The best boxes over the missed cells: on the front view the rectangle with the
## most missed cells for the empty ones it takes in, then how deep the robot is
## behind it from the side. Repeats on what is left.
func _boxes(id: String, front: PackedByteArray, side: PackedByteArray, span: float, mid: float) -> void:
	var n := SIDE / STEP
	var cell := span / n
	var out: Array[String] = []
	var seen := front.size() - front.count(0)
	for k in 3:
		var best := 0.0
		var r := Rect2i()
		for y0 in n:
			var col := PackedFloat32Array()
			col.resize(n)
			for y1 in range(y0, n):
				var run := 0.0
				var start := 0
				for x in n:
					var c := front[y1 * n + x]
					col[x] += 1.0 if c == 2 else (-1.5 if c == 0 else 0.0)
					if run <= 0.0:
						run = 0.0
						start = x
					run += col[x]
					if run > best:
						best = run
						r = Rect2i(start, y0, x - start + 1, y1 - y0 + 1)
		if best < seen * 0.05:
			break
		var deep := 0.0
		var run2 := 0.0
		var from := 0
		var z := Vector2i.ZERO
		for x in n:
			var sum := 0.0
			for y in range(r.position.y, r.end.y):
				sum += -1.5 if side[y * n + x] == 0 else 1.0
			if run2 <= 0.0:
				run2 = 0.0
				from = x
			run2 += sum
			if run2 > deep:
				deep = run2
				z = Vector2i(from, x + 1)
		# The front view looks along +Z (screen right is -X), the side view along +X (screen right is +Z).
		var c3 := Vector3(-((r.position.x + r.end.x) * 0.5 - n * 0.5), n * 0.5 - (r.position.y + r.end.y) * 0.5, (z.x + z.y) * 0.5 - n * 0.5) * cell
		var s3 := Vector3(r.size.x, r.size.y, maxi(2, z.y - z.x)) * cell
		out.append("[%s, %s]" % [_v(c3 + Vector3.UP * mid), _v(s3)])
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				front[y * n + x] = 1 if front[y * n + x] != 0 else 0
	print("FIT	\"%s\": [%s]," % [id, ", ".join(out)])

func _v(v: Vector3) -> String:
	return "Vector3(%.2f, %.2f, %.2f)" % [v.x, v.y, v.z]
