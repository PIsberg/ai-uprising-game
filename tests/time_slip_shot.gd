extends Node3D
## Windowed: Restore Point 03:13 from the same spots in both of its times, one PNG
## per spot and time.
##   godot --path . res://tests/time_slip_shot.tscn -- out=<dir> only=hall,pad
## `coop` splits the screen for two players. `flash=0,1` prints the mean brightness
## of the picture frame by frame through a slip at each Flash Intensity instead.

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
	var flash: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
		elif a.begins_with("only="):
			only = a.trim_prefix("only=").split(",")
		elif a == "coop":
			PlayerInput.setup_coop(0, 1)
		elif a.begins_with("flash="):
			flash = a.trim_prefix("flash=").split(",")
	var lvl: Node = (load("res://scenes/levels/level_restore.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	(player.get("hp") as Damageable).invulnerable = true
	await get_tree().create_timer(2.0).timeout
	var slip := TimeSlip.in_tree(get_tree())
	if not flash.is_empty():
		player.global_position = SHOTS["intake"][0] + Vector3.UP * 0.1
		player.rotation.y = deg_to_rad(SHOTS["intake"][1])
		for v in flash:
			GraphicsSettings.flash_intensity = float(v)
			for ep in [TimeSlip.PAST, TimeSlip.NOW]:
				var lum: Array = [await _brightness()]
				slip._go(ep)
				var t0 := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t0 < 900:
					lum.append(await _brightness())
				print("FLASH %s to %s: %s" % [v, "03:13" if ep == TimeSlip.PAST else "now", " ".join(lum.map(func(x: float) -> String: return "%.2f" % x))])
		print("RESULT PASS")
		get_tree().quit()
		return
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

func _brightness() -> float:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	while img.get_width() > 32: # halving averages; one resize to 1x1 samples the middle
		img.shrink_x2()
	var sum := 0.0
	for y in img.get_height():
		for x in img.get_width():
			sum += img.get_pixel(x, y).get_luminance()
	return sum / float(img.get_width() * img.get_height())
