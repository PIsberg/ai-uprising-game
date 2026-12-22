extends Node3D
## Bakes enemies' models, posed as they stand in the game, into OBJ files for
## Blender: the reference a body kit (tools/blender/build_kits.py) is modelled
## against. Every number is in the enemy's BODY frame, metres, written in the
## primkit axes (Blender x, y, z = body x, -z, y), and the bones' origins go in
## a .json next to each OBJ. The pose is the first frame of the idle clip, the
## same one BodyKit.mount measures its bones in.
##   godot --headless --path . res://tools/pose_dump.tscn -- enemies=sniper,mauler out=C:/tmp/ref

func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var out: String = args.get("out", "user://pose_dump")
	DirAccess.make_dir_recursive_absolute(out)
	for id in String(args.get("enemies", "sniper")).split(","):
		await _dump(id, out)
	get_tree().quit()

func _dump(id: String, out: String) -> void:
	var e := (load("res://scenes/enemies/%s.tscn" % id) as PackedScene).instantiate() as Node3D
	var model := e.get_node("Model") as RobotModel
	model.set("kit", null) # the bare robot
	add_child(e)
	e.set_physics_process(false)
	e.set_process(false)
	model.set_physics_process(false)
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim and anim.has_animation(model.anim_idle):
		anim.play(model.anim_idle)
		anim.seek(0.0, true)
		anim.pause()
	await get_tree().process_frame
	var to_body := e.global_transform.affine_inverse()
	var f := FileAccess.open("%s/%s.obj" % [out, id], FileAccess.WRITE)
	var base := 1
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var pts := PackedVector3Array()
			if sk and mi.skin and arr[Mesh.ARRAY_BONES] != null:
				var binds: Array[Transform3D] = []
				for b in mi.skin.get_bind_count():
					var bi := mi.skin.get_bind_bone(b)
					if bi < 0:
						bi = sk.find_bone(mi.skin.get_bind_name(b))
					binds.append(to_body * sk.global_transform * sk.get_bone_global_pose(bi) * mi.skin.get_bind_pose(b))
				var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
				var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
				var n := bones.size() / v.size()
				for i in v.size():
					var p := Vector3.ZERO
					for k in n:
						if w[i * n + k] > 0.0:
							p += (binds[bones[i * n + k]] * v[i]) * w[i * n + k]
					pts.append(p)
			else:
				for p in v:
					pts.append(to_body * mi.global_transform * p)
			f.store_line("o %s_%d" % [mi.name, si])
			for p in pts:
				f.store_line("v %.5f %.5f %.5f" % [p.x, -p.z, p.y])
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			for t in range(0, idx.size(), 3):
				f.store_line("f %d %d %d" % [base + idx[t], base + idx[t + 2], base + idx[t + 1]])
			base += v.size()
	f.close()
	var bj := {}
	for sk: Skeleton3D in model.find_children("*", "Skeleton3D", true, false):
		for b in sk.get_bone_count():
			var p := (to_body * sk.global_transform * sk.get_bone_global_pose(b)).origin
			bj[sk.get_bone_name(b)] = [snappedf(p.x, 0.001), snappedf(-p.z, 0.001), snappedf(p.y, 0.001)]
	var j := FileAccess.open("%s/%s.json" % [out, id], FileAccess.WRITE)
	j.store_string(JSON.stringify({"bones": bj, "clips": anim.get_animation_list() if anim else []}, "\t"))
	j.close()
	print("DUMPED ", id)
	e.free()
