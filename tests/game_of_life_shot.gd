extends Node
## Screenshots of the GAME OF LIFE event in a real level (windowed): sown, early, grown, a
## cell shot, from above, dying out.
##   godot --path . --resolution 1600x900 res://tests/game_of_life_shot.tscn -- out=<dir> [level=gpt] [only=sown]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var level := "gpt"
var only: PackedStringArray = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("level="):
			level = a.substr(6)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/life_%s_%s.png" % [out, level, n])
	print("shot ", n)

func _until_gen(g: GameOfLife, n: int, beat: float) -> void:
	while is_instance_valid(g) and g.ph != GameOfLife.Ph.OVER and (g.gen < n or g._t < GameOfLife.GEN[g.tier()] * beat):
		await get_tree().process_frame

func _run() -> void:
	seed(5)
	var lvl := (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
	(p.get("hp") as Damageable).max_health = 9000.0
	(p.get("hp") as Damageable).current_health = 9000.0
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var at := GameState._event_point_near_player(20.0)
	for k in 40: # somewhere with room for one
		if GameOfLife.fits(p.get_world_3d(), at):
			break
		at = GameState._event_point_near_player(12.0 + k)
	p.global_position = at + Vector3.UP * 0.6
	await _wait(0.6)
	(p.get("head") as Node3D).rotation.x = -0.24
	var g := GameState._event_life()
	if g == null:
		print("no room here")
		get_tree().quit(1)
		return
	await _wait(0.35)
	await _snap("lay")
	while g.ph != GameOfLife.Ph.HOLD:
		await get_tree().process_frame
	await _wait(0.6)
	await _snap("sown")
	await _until_gen(g, 3, 0.55)
	await _snap("early")
	await _until_gen(g, 16, 0.75)
	print("floor ", g.ground.count(1), " of ", GameOfLife.N * GameOfLife.N, ", alive ", g.alive())
	await _snap("grown")
	var cam := Camera3D.new()
	cam.position = g.position + Vector3(0, 7.5, 12)
	add_child(cam)
	cam.look_at(g.position)
	cam.make_current()
	await _wait(0.2)
	await _snap("above")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
