extends Node3D
## Windowed portraits of enemies for judging a model change: each one stands
## alone in a lit studio and is shot from four sides into one contact sheet
## (front three-quarter, side, rear three-quarter, front).
##   godot --path . res://tools/robot_portrait.tscn -- enemies=sniper,mauler out=C:/tmp/shots [kit=0] [pose=<phase>]
## `kit=0` strips the body kit (the before picture), `hitbox=1` draws the
## collision shape, `slope=18` tilts the floor under it (deg, + rises behind it).
## `pose` names phases from POSES below ("rest+charge"): the
## state a fight would have put the robot in, with its kit settled there.

const CELL := Vector2i(640, 640)
## Phases to hold a robot in: the fields a fight would have set. "clip" plays
## that clip and stops `at` seconds in.
const POSES := {
	"sniper": {"charge": {"_charging": true, "_charge_t": 1.2, "_barrel_i": 1}},
	"warmech": {"planted": {"_winding": true, "_windup_t": 0.1, "clip": "RobotArmature|Shoot_Big", "at": 0.15}},
	"hunter": {"dash": {"_lunge_time": 0.3, "clip": "CharacterArmature|Attack", "at": 0.45}, "strafe": {"_lunge_time": 0.0, "velocity": Vector3(7, 0, 0)}},
	"ravager": {"leap": {"_leaping": true, "_leap_time": 0.1, "velocity": Vector3(0, 6, -12), "clip": "CharacterArmature|Jump", "at": 0.35},
		"slam": {"_leaping": false, "_ram_t": 0.4, "velocity": Vector3.ZERO, "clip": "CharacterArmature|Jump", "at": 0.02}},
	"rollback": {"restore": {"channeling": true, "_channel_t": 1.2, "restores_left": 2}},
	"reward": {"pay": {"_pay_t": 1.0, "_pay_dir": Vector3(0.8, -0.3, -0.5)}},
	"spider": {"coil": {"_windup": 0.2}, "pounce": {"_windup": 0.0, "_leaping": true, "velocity": Vector3(0, 4, -12), "clip": "Hanging", "at": 1.0}},
	"mauler": {"cocked": {"pound": 1, "_pound_t": 0.2, "clip": "Jump", "at": 0.3}, "overload": {"pound": 0, "_overloading": true, "_fuse_t": 1.0, "clip": "Idle", "at": 0.0}},
}
## Bones that are IK handles, not body.
const HANDLES := ["PT", "Pole", "IK", "Root", "Bone"]

func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var out: String = args.get("out", "user://portraits")
	DirAccess.make_dir_recursive_absolute(out)
	# The window itself, not a SubViewport: reading a SubViewport back came out
	# striped with the previous picture on an Intel Arc.
	var win := get_window()
	win.size = CELL
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.msaa_3d = Viewport.MSAA_4X
	win.scaling_3d_scale = 1.0
	var vp := Node3D.new() # the stage, off the scene origin where one-shot effects first draw
	vp.position = Vector3(40, 0, 40)
	add_child(vp)
	_studio(vp, float(args.get("slope", "0")))
	var cam := Camera3D.new()
	cam.fov = 32.0
	vp.add_child(cam)
	cam.make_current()
	for id in String(args.get("enemies", "sniper")).split(","):
		var e := (load("res://scenes/enemies/%s.tscn" % id) as PackedScene).instantiate() as EnemyBase
		if args.get("kit", "1") == "0":
			(e.get_node("Model") as RobotModel).set("kit", null)
		vp.add_child(e)
		e.set_physics_process(false)
		for i in 8:
			await get_tree().process_frame
		if args.has("hitbox"):
			_show_hitbox(e)
		for phase in String(args.get("pose", "rest")).split("+"):
			if phase != "rest" and not POSES.get(id, {}).has(phase):
				continue
			if phase != "rest":
				await _hold(e, id, phase)
			for i in 6:
				await get_tree().process_frame
			var box := _bounds(e)
			var mid := box.get_center()
			var r := box.size.length() * float(args.get("zoom", "1.55"))
			var sheet := Image.create(CELL.x * 2, CELL.y * 2, false, Image.FORMAT_RGBA8)
			var k := 0
			for d: Vector3 in [Vector3(0.75, 0.35, -1), Vector3(1, 0.12, 0), Vector3(-0.7, 0.5, 1), Vector3(0, 0.1, -1)]:
				cam.look_at_from_position(mid + d.normalized() * r, mid, Vector3.UP)
				for i in 3:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var img := win.get_texture().get_image()
				var side := mini(img.get_width(), img.get_height()) # the window may not be square
				img = img.get_region(Rect2i((img.get_size() - Vector2i(side, side)) / 2, Vector2i(side, side)))
				img.resize(CELL.x, CELL.y)
				img.convert(Image.FORMAT_RGBA8)
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(k % 2, k / 2) * CELL)
				k += 1
			var path := "%s/%s_%s.png" % [out, id, phase]
			sheet.save_png(path)
			print("PORTRAIT ", path)
		e.queue_free()
		await get_tree().process_frame
	get_tree().quit()

func _hold(e: EnemyBase, id: String, phase: String) -> void:
	var model := e.get_node("Model") as RobotModel
	model.set_physics_process(false) # locomotion would take the clip back
	e.set_process(false)
	var want: Dictionary = POSES.get(id, {}).get(phase, {})
	if want.has("clip"):
		var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		anim.play(want["clip"])
		anim.seek(want["at"], true)
		anim.pause()
	await get_tree().process_frame # the bones take the pose: a kit may measure from them
	await get_tree().process_frame
	for i in 90: # a second and a half of the kit's own easing, its timers held
		for f: String in want:
			if f not in ["clip", "at"]:
				e.set(f, want[f])
		e.call("_tick_kit", 1.0 / 60.0)

## World bounds of the robot as posed: its body bones, or its meshes unrigged.
func _bounds(e: Node3D) -> AABB:
	var ab := AABB(e.global_position, Vector3.ZERO)
	var sk := e.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk:
		for b in sk.get_bone_count():
			var nm := sk.get_bone_name(b)
			if HANDLES.any(func(h: String) -> bool: return nm.contains(h)):
				continue
			ab = ab.expand((sk.global_transform * sk.get_bone_global_pose(b)).origin)
		ab = ab.grow(0.25)
		for mi: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
			if mi.get_parent().name == "BodyFrame" and mi.is_visible_in_tree(): # a body kit's part
				ab = ab.merge(mi.global_transform * mi.mesh.get_aabb())
		return ab
	for mi: MeshInstance3D in e.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh and mi.is_visible_in_tree():
			ab = ab.merge(mi.global_transform * mi.mesh.get_aabb())
	return ab

func _studio(root: Node, slope: float) -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.23, 0.28)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.78, 0.9)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	we.environment = env
	root.add_child(we)
	for s in [[Vector3(-45, 155, 0), 1.7, Color(1, 0.96, 0.9)], [Vector3(-20, -30, 0), 0.9, Color(0.6, 0.75, 1)]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = s[0]
		sun.light_energy = s[1]
		sun.light_color = s[2]
		sun.shadow_enabled = s[1] > 1.0
		root.add_child(sun)
	var fl := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.32, 0.36)
	pm.material = m
	mi.mesh = pm
	fl.add_child(mi)
	var cs := CollisionShape3D.new() # a WARMECH's spades look for it
	var slab := BoxShape3D.new()
	slab.size = Vector3(60, 1, 60)
	cs.shape = slab
	cs.position.y = -0.5
	fl.add_child(cs)
	fl.rotation_degrees.x = -slope
	root.add_child(fl)

## `hitbox=1`: the collision shape as a green ghost, to see whether the body
## you shoot at is where the model stands.
func _show_hitbox(e: Node3D) -> void:
	for c: CollisionShape3D in e.find_children("*", "CollisionShape3D", false, false):
		var mi := MeshInstance3D.new()
		mi.mesh = c.shape.get_debug_mesh()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.2, 1.0, 0.4)
		m.no_depth_test = true
		mi.material_override = m
		c.add_child(mi)
