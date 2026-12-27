extends Node3D
## Renders the Construct's comic panel: a meadow that is still coming out of the noise, a robot the
## model is forgetting, and one it has forgotten. tools/comic_ink.py inks it into
## assets/comics/level_guardrails.png. Windowed:
##   godot --path . --resolution 1024x1024 res://tools/construct_panel.tscn -- out=<dir>
##   python tools/comic_ink.py <dir>/panel.png assets/comics/level_guardrails.png

const F := preload("res://scripts/systems/forgetful_field.gd")
## Rows 6 to 12 as seen from row 5, the left of the picture first. Small letters: not all there yet.
## g grass, s sand, w snow: a floor. G S W: a block. H: a wall of grass. .: noise
const PICTURE := [
	"...ggg.....",
	"..gggg.....",
	".Ggggg.gH..",
	".gggggg.HH.",
	"..gg.ggww..",
	"..Gg.ggwW..",
	"...ggggg...",
]
const FRESH := [Vector2i(7, 8), Vector2i(8, 8), Vector2i(8, 9), Vector2i(9, 9), Vector2i(5, 8), Vector2i(6, 9), Vector2i(3, 9), Vector2i(1, 8)]

func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	seed(5)
	var lvl: Node = (load("res://scenes/levels/level_guardrails.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	var player := GameState.primary_player() as Node3D
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(1.5).timeout
	for n in get_tree().get_nodes_in_group("enemy") + lvl.find_children("*", "EnemySpawner", true, false):
		n.queue_free()
	var w := ForgetfulWorld.now
	w._raise_gates()
	for g in w.gates:
		w._put(g, 6 if g.real else (1 if g == w.gates[1] else 9))
	w.set_process(false) # nobody looks away now
	var clock := 60.0
	for m in w._skins:
		m.set_shader_parameter("clock", clock)
	for r in PICTURE.size():
		for c in F.new().cols:
			var i := w.field.at(F.new().cols - 1 - c, r + 6) # from here +x is on the left
			var ch: String = PICTURE[r][c]
			w.field.kind[i] = {".": F.NOISE, "H": F.WALL}.get(ch, F.FLOOR if ch == ch.to_lower() else F.BLOCK)
			w.field.style[i] = {"s": F.SAND, "w": F.SNOW}.get(ch.to_lower(), F.GRASS)
			w.field.depth[i] = 1 + absi(c - 5) / 2
			w._born[i] = clock - (0.27 if Vector2i(c, r + 6) in FRESH else 9.0)
			w._show(i)
	var sheep := MeshInstance3D.new()
	sheep.mesh = ForgetfulWorld.sheep_mesh()
	add_child(sheep)
	sheep.global_position = Vector3(1.05, 0.26, -4.2)
	sheep.rotation.y = 0.45
	var e := LevelBuilder.enemy_scene("raptor").instantiate() as EnemyBase
	add_child(e)
	e.global_position = Vector3(-1.2, 3.5, -0.6)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().process_frame
	w._forget(e, 2)
	e.look_at(Vector3(0.6, 1.4, -9.0), Vector3.UP, true)
	for l in get_tree().root.find_children("*", "Control", true, false):
		(l as Control).modulate.a = 0.0
	for l in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	var cam := Camera3D.new()
	cam.far = 900.0
	cam.fov = 66.0
	add_child(cam)
	cam.global_position = Vector3(0.0, 1.55, -8.6)
	cam.look_at(Vector3(0, 2.5, 10))
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/panel.png" % out)
	for p: Array in [["gate", w.gates.filter(func(g: ForgetfulWorld.Gate) -> bool: return g.real)[0].global_position + Vector3(0, 1.7, 0)], ["raptor", e.global_position], ["sheep", sheep.global_position + Vector3(0, 1.3, -0.8)]]:
		print("anchor %s %s" % [p[0], cam.unproject_position(p[1]) / Vector2(get_viewport().get_visible_rect().size)])
	print("RESULT PASS")
	get_tree().quit()
