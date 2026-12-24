extends Node
## Every script under scripts/ compiles. A member added to a base class that one of
## its subclasses already has (EnemyBase._beat and the FISHBOT's) breaks that
## subclass alone: the level that spawns it logs a parse error and goes on without
## the robot, and nothing that does not spawn it notices.
##   godot --headless --path . res://tests/scripts_compile_probe.tscn

func _ready() -> void:
	var bad: Array[String] = []
	var n := 0
	var dirs: Array[String] = ["res://scripts"]
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for s in DirAccess.get_directories_at(d):
			dirs.append(d.path_join(s))
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				n += 1
				var g := load(d.path_join(f)) as GDScript
				if g == null or not g.can_instantiate():
					bad.append(d.path_join(f))
	for b in bad:
		print("  FAIL %s does not compile" % b)
	print("  %s %d scripts compile" % ["ok  " if n > 200 and bad.is_empty() else "FAIL", n - bad.size()])
	print("RESULT PASS" if n > 200 and bad.is_empty() else "RESULT FAIL")
	get_tree().quit()
