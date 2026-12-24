extends Node3D
## Windowed: Restore Point 03:13 from the same spots in both of its times, one PNG
## per spot and time.
##   godot --path . res://tests/time_slip_shot.tscn -- out=<dir> only=hall,pad

const SHOTS := {
	"intake": [Vector3(-16, 0, -51), 180.0],
	"hall": [Vector3(-16, 0, -38.5), 180.0],
	"hall_back": [Vector3(-9, 0, -14), 20.0],
	"cradles": [Vector3(-24, 0, -30), 90.0],
	"coolant": [Vector3(-10, 0, -10.6), 180.0],
	"pad": [Vector3(-12, 0, -2.4), 180.0],
	"archive": [Vector3(-22, 0, 12), 200.0],
	"order": [Vector3(-10, 0, 40), 215.0],
	"east": [Vector3(16, 0, 34), 0.0],
	"east_melt": [Vector3(16, 0, -2), 0.0],
	"exit": [Vector3(12, 0, -36), -20.0],
}

func _ready() -> void:
	var out := "user://"
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
		elif a.begins_with("only="):
			only = a.trim_prefix("only=").split(",")
	var lvl: Node = (load("res://scenes/levels/level_restore.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	(player.get("hp") as Damageable).invulnerable = true
	await get_tree().create_timer(2.0).timeout
	var slip := TimeSlip.in_tree(get_tree())
	for id in SHOTS:
		if not only.is_empty() and not only.has(id):
			continue
		for ep in [TimeSlip.NOW, TimeSlip.PAST]:
			slip._go(ep)
			slip.clock = 23.4
			player.global_position = SHOTS[id][0] + Vector3.UP * 0.1
			player.rotation.y = deg_to_rad(SHOTS[id][1])
			player.set("velocity", Vector3.ZERO)
			await get_tree().create_timer(1.1).timeout
			slip.clock = 23.4
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.save_png("%s/%s_%s.png" % [out, id, "past" if ep == TimeSlip.PAST else "now"])
	print("RESULT PASS")
	get_tree().quit()
