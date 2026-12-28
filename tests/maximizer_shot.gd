extends Node
## Screenshots of the PAPERCLIP MAXIMIZER in a real level (windowed): hello (new, from
## near), meal (it bends something), large (it has eaten, and looks at you), three (copies
## and a floor of clips), burst (deleted).
##   godot --path . --resolution 1600x900 res://tests/maximizer_shot.tscn -- out=<dir> [level=gpt] [only=hello]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var only: PackedStringArray = []
var level := "gpt"
var p: CharacterBody3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
		elif a.begins_with("level="):
			level = a.substr(6)
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, false).timeout

func _look(at: Vector3, to: Vector3) -> void:
	p.global_position = at
	p.velocity = Vector3.ZERO
	var d := to - (at + Vector3.UP * 1.6)
	p.rotation.y = atan2(-d.x, -d.z)
	(p.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/max_%s.png" % [out, n])
	print("shot ", n)

func _run() -> void:
	seed(5)
	var lvl := (load("res://scenes/levels/level_%s.tscn" % level) as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	p = get_tree().get_first_node_in_group("player") as CharacterBody3D
	(p.get("hp") as Damageable).invulnerable = true
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	var at := p.global_position - p.global_basis.z * 5.0
	var m: Maximizer = GameState._event_maximizer(at)
	m.set_physics_process(false)
	await _wait(0.3)
	at = m.global_position
	var from := at + (p.global_position - at).normalized() * 3.0
	from.y = at.y + 0.1
	m.rotation.y = atan2(-(from - at).x, -(from - at).z)
	_look(from, at + Vector3.UP * 1.1)
	await _wait(0.5)
	await _snap("hello")
	m._chew = 10.0
	m.say("pickup")
	Maximizer.ClipHeap.of(m).drop(at, 30, 1.2)
	await _wait(0.4)
	await _snap("meal")
	m._chew = 0.0
	m._grow(7.0)
	m.say("player")
	Maximizer.ClipHeap.of(m).drop(at, 200, 4.0)
	from = at + (from - at).normalized() * 5.5
	from.y = at.y + 0.1
	_look(from, at + Vector3.UP * 1.8)
	await _wait(0.4)
	await _snap("large")
	m._copy()
	m._copy()
	for o: Maximizer in get_tree().get_nodes_in_group("maximizer"):
		o.set_physics_process(false)
		if o != m:
			o.rotation.y = m.rotation.y
	Maximizer.ClipHeap.of(m).drop(at, 300, 6.0)
	await _wait(0.4)
	await _snap("three")
	m.hp.apply_damage(99999.0, p, false, p.global_position)
	await _wait(0.1)
	await _snap("burst")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
