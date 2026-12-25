extends Node3D
## Vents, junction boxes, pipes and status panels of an interior hang on its outer walls,
## not in mid-air across the room (LevelBuilder._facility_wall_fittings). The batched
## parts (slats, lamps) take the same places; a headless MultiMesh keeps no transforms.

func _ready() -> void:
	var lb := LevelBuilder.new()
	var fs := Vector2(60, 90)
	lb._facility_wall_fittings(fs, 1.0)
	var all := 0
	var loose := 0
	var walls := {}
	for c in lb.get_children():
		if not c is MeshInstance3D:
			continue
		all += 1
		var p := (c as MeshInstance3D).position
		var x := fs.x * 0.5 - absf(p.x)
		var z := fs.y * 0.5 - absf(p.z)
		if minf(x, z) < 0.3 or minf(x, z) > 0.8 or maxf(x, z) < 1.0:
			loose += 1
			print("  in mid-air: ", p)
		else:
			walls["x%d" % signi(int(p.x)) if x < z else "z%d" % signi(int(p.z))] = true
	print("%d fittings, %d not on a wall, walls %s" % [all, loose, walls.keys()])
	var ok := all >= 20 and loose == 0 and walls.size() == 4
	lb.free()
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
