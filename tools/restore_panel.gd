extends Node3D
## Renders the two halves of the Restore Point 03:13 comic panel: one robot, one
## camera, both times of the level. tools/comic_ink.py joins and inks them into
## assets/comics/level_restore.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/restore_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel_now.png <dir>/panel_past.png assets/comics/level_restore.png

const AT := Vector3(-3.0, 0.0, 50.2)

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	var lvl: Node = (load("res://scenes/levels/level_restore.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	(player.get("hp") as Damageable).invulnerable = true
	player.process_mode = Node.PROCESS_MODE_DISABLED
	for l in lvl.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	(lvl.get_node("HUD") as CanvasItem).visible = false
	var slip := TimeSlip.in_tree(get_tree())
	slip.set_process(false)
	var bot: Node3D = LevelBuilder.enemy_scene("warbot").instantiate()
	bot.set_meta("all_times", true)
	lvl.add_child(bot)
	bot.global_position = AT
	bot.set_physics_process(false)
	slip._robots.erase(bot)
	var cam := Camera3D.new()
	cam.fov = 58.0
	lvl.add_child(cam)
	slip.release(cam)
	cam.global_position = AT + Vector3(0.0, 0.8, -3.0)
	cam.look_at(AT + Vector3(0, 1.75, 0))
	cam.make_current()
	var key := OmniLight3D.new()
	key.light_energy = 6.0
	key.omni_range = 9.0
	lvl.add_child(key)
	slip.release(key)
	key.global_position = AT + Vector3(1.8, 2.6, -2.6)
	var rim := OmniLight3D.new() # behind its shoulder: the dark half needs an edge
	rim.light_energy = 9.0
	rim.omni_range = 6.0
	rim.light_color = Color(1.0, 0.55, 0.3)
	lvl.add_child(rim)
	slip.claim(rim, TimeSlip.NOW)
	rim.global_position = AT + Vector3(2.2, 2.4, 1.6)
	await get_tree().create_timer(2.0).timeout
	for e in get_tree().get_nodes_in_group("enemy"):
		if e != bot:
			(e as Node3D).visible = false
	for ep in [TimeSlip.NOW, TimeSlip.PAST]:
		slip._go(ep)
		slip.set_physics_process(false) # the clock on the wall stands for its portrait
		slip.clock = 1.0
		slip._paint_clocks()
		key.light_color = Color(0.9, 0.97, 1.0) if ep == TimeSlip.PAST else Color(1.0, 0.5, 0.3)
		for h in lvl.find_children("*", "HoldConsole", true, false):
			(h as Node3D).visible = false
		if ep == TimeSlip.PAST:
			bot.call("doze")
		else:
			(bot.get("_happy") as Node3D).visible = false
			(bot.get("_angry") as Node3D).visible = true
		for l in bot.find_children("*", "Light3D", true, false):
			(l as Light3D).light_color = SleeperCradle.SLEEP if ep == TimeSlip.PAST else Color(1, 0.15, 0.1)
			(l as Light3D).light_energy = 2.5
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/panel_%s.png" % [out, "past" if ep == TimeSlip.PAST else "now"])
	print("RESULT PASS")
	get_tree().quit()
