extends Node
## The Air Gap in pictures: a list of camera spots over the built level, each
## saved as a PNG. Needs a window.
##   godot --path . res://tests/airgap_shot.tscn -- out=<dir> [only=desk,note] [stage=play]
## stage: start (default), login, grant, copy, spill: how far the mission is.

const VIEWS := {
	"desk": [Vector3(-70, 44, 40), Vector3(4, 2, 2), 70.0],
	"spawn": [Vector3(-74, 1.7, 34), Vector3(-38, 5, 20), 80.0],
	"note": [Vector3(-52, 1.7, 26), Vector3(-41, 5.2, 22), 80.0],
	"keys": [Vector3(-22, 3.4, 26), Vector3(0, 2, 8), 80.0],
	"on_keys": [Vector3(-8, 3.4, 15), Vector3(4, 14, -29), 85.0],
	"mouse": [Vector3(26, 4.0, 26), Vector3(46, 2, 8), 80.0],
	"giant": [Vector3(-10, 3.2, 10), Vector3(0, 34, 70), 90.0],
	"bay": [Vector3(3, 1.7, 2), Vector3(0, 3, -20), 80.0],
	"inside": [Vector3(3, 1.7, -17), Vector3(-6, 4, -36), 85.0],
	"inside2": [Vector3(-23, 1.7, -28), Vector3(10, 4, -26), 85.0],
	"books": [Vector3(-32, 1.7, -8), Vector3(-56, 7, -26), 80.0],
	"roof": [Vector3(-22, 15.4, -20), Vector3(30, 4, 20), 85.0],
	"run": [Vector3(12, 3.0, -8), Vector3(30, 1, 28), 80.0],
	"exit": [Vector3(55, 2.9, 30), Vector3(72, 2, 30), 80.0],
	"window": [Vector3(30, 1.7, 40), Vector3(110, 40, -140), 80.0],
}

func _ready() -> void:
	var a := _args()
	var out := String(a.get("out", "user://"))
	DirAccess.make_dir_recursive_absolute(out)
	var only: PackedStringArray = String(a.get("only", "")).split(",", false)
	var stage := String(a.get("stage", "start"))
	var lvl: Node = (load("res://scenes/levels/level_airgap.tscn") as PackedScene).instantiate()
	add_child(lvl)
	await _wait(1.5)
	var set := DeskSet.in_tree(get_tree())
	var p := GameState.primary_player()
	if a.has("calm"):
		for e in get_tree().get_nodes_in_group("enemy"):
			e.queue_free()
	(p.get_node("Damageable") as Damageable).invulnerable = true
	if stage in ["login", "grant", "copy", "spill"]:
		set.read_note()
		set.keyboard.progress = 5
		set.monitor.show_typed(set.password, 5)
	if stage in ["grant", "copy", "spill"]:
		GameState.complete_task("login")
		set.monitor.show_state("dialog")
		set.night.wake()
	if stage in ["copy", "spill"]:
		set.monitor.grant()
		set.open_bay()
		set.monitor.set_copy(0.6)
	if stage == "spill":
		set.spill()
	await _wait(float(a.get("settle", "2.5")))
	if not a.has("hud"):
		for l in get_tree().root.find_children("*", "Control", true, false):
			if l.get_script() and (l.get_script() as Script).resource_path.ends_with("hud.gd"):
				(l as Control).modulate.a = 0.0
	var cam := Camera3D.new()
	cam.far = 900.0
	add_child(cam)
	cam.current = true
	for k: String in VIEWS:
		if not only.is_empty() and not only.has(k):
			continue
		var v: Array = VIEWS[k]
		cam.global_position = v[0]
		cam.look_at(v[1])
		cam.fov = v[2]
		cam.current = true
		await _wait(0.5)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [out, stage, k])
		print("shot ", k)
	print("RESULT PASS")
	get_tree().quit()

func _args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		out[kv[0]] = kv[1] if kv.size() > 1 else ""
	return out

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
