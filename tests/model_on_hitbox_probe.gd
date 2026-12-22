extends Node3D
## Probe: the robot you see is where the robot you can hit is. For every enemy
## on a skinned model, a shot at its face, head and body (the Eye, Head and
## Body bones as posed) from the front, the side and the front quarter meets
## its collision shape. The forks of the Quaternius gunner stand 0.54
## units ahead of their origin (1.5 m at the HUNTER's scale), so the HUNTER's and the DIFFUSION's hitboxes stood
## behind their backs, and the RAVAGER's model was scaled to 5 m over a 2.4 m
## capsule: of nine shots each, the HUNTER and the RAVAGER took none, the
## DIFFUSION three and the FISHBOT six.
##   godot --headless --path . --audio-driver Dummy res://tests/model_on_hitbox_probe.tscn

const BONES := ["Eye", "Head", "Body"]
const FROM := [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-0.7, 0, -0.7)]
var ok := true

func _ready() -> void:
	var seen := 0
	for f in DirAccess.get_files_at("res://scenes/enemies"):
		var path := "res://scenes/enemies/" + f.trim_suffix(".remap")
		if not path.ends_with(".tscn"):
			continue
		var n := (load(path) as PackedScene).instantiate()
		if not (n is EnemyBase) or not (n as EnemyBase).boss_phase_marks().is_empty():
			n.free() # bosses move their own hit volumes (tests/boss_*_probe)
			continue
		var e := n as EnemyBase
		add_child(e)
		e.set_physics_process(false)
		for i in 6:
			await get_tree().physics_frame
		var sk := e.find_child("Skeleton3D", true, false) as Skeleton3D
		if sk and BONES.all(func(b: String) -> bool: return sk.find_bone(b) >= 0):
			seen += 1
			var hit := 0
			var missed := []
			for b: String in BONES:
				var p := (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b))).origin
				for d: Vector3 in FROM:
					var q := PhysicsRayQueryParameters3D.create(p + d * 15.0, p - d * 1.0)
					q.collision_mask = 4
					if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
						missed.append("%s from %s" % [b, d])
					else:
						hit += 1
			var good := missed.size() <= 1 # a ray may slip past one shoulder
			ok = ok and good
			print("%s %s: %d/9 aimed shots meet the hitbox %s" % ["PASS" if good else "FAIL", f, hit, missed])
		e.free()
	if seen < 6:
		ok = false
		print("FAIL only %d robots had the bones this probe aims at" % seen)
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit()
