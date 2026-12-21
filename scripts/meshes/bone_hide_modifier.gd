class_name BoneHideModifier
extends SkeletonModifier3D
## Folds bones away after every animation update, so a stock part the robot
## should not have (the REWARD MODEL's gun) is gone whatever clip plays.

var bones: PackedStringArray = []

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for b in bones:
		var i := sk.find_bone(b)
		if i >= 0:
			sk.set_bone_pose_scale(i, Vector3.ONE * 0.001)
