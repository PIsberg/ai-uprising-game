extends Node
## The Loss Landscape as a player sees it (windowed): from the start, on the way, in the first
## minimum, at its saddle, on the plateau, over the cliff, in the second, in the last.
##   godot --path . --resolution 1600x900 res://tests/descent_shot.tscn -- out=<dir> [only=start,cliff]

const LevelIds := preload("res://tests/level_ids.gd")
const VIEWS := { # name: [s, x, up, looks at s, x, up]
	"start": [6.0, 0.0, 0.0, 60.0, 0.0, 4.0],
	"slope": [44.0, -16.0, 0.0, 100.0, -8.0, 4.0],
	"above": [60.0, 30.0, 30.0, 140.0, -6.0, 0.0],
	"first": [104.0, -10.0, 0.0, 130.0, -4.0, 8.0],
	"saddle": [100.0, 24.0, 0.0, 130.0, 27.0, 3.0],
	"plateau": [142.0, 0.0, 0.0, 200.0, 0.0, 2.0],
	"cliff": [207.0, 0.0, 0.0, 262.0, 4.0, 2.0],
	"second": [240.0, 10.0, 0.0, 264.0, 6.0, 8.0],
	"last": [276.0, 0.0, 0.0, 326.0, 0.0, 0.0],
	"back": [326.0, 0.0, 0.0, 240.0, 0.0, 26.0],
}

var out := "user://"
var only: PackedStringArray = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _run() -> void:
	var lvl := (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.0)
	var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
	(p.get("hp") as Damageable).invulnerable = true
	p.set_physics_process(false)
	for n: String in VIEWS:
		if not only.is_empty() and not only.has(n):
			continue
		var v: Array = VIEWS[n]
		var from := LossSurface.place(v[0], v[1], v[2] + 0.1)
		var to := LossSurface.place(v[3], v[4], v[5]) - (from + Vector3.UP * 1.6)
		p.global_position = from
		p.rotation.y = atan2(-to.x, -to.z)
		(p.get("head") as Node3D).rotation.x = atan2(to.y, Vector2(to.x, to.z).length())
		await _wait(0.9)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/descent_%s.png" % [out, n])
		print("shot ", n)
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
