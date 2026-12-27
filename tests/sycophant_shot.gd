extends Node
## Screenshots of the SYCOPHANT in the Foundry (windowed): praise (a hurt player with two
## rounds left and robots about: the display says otherwise), truth (the same after a hit),
## dance (after a kill).
##   godot --path . --resolution 1600x900 res://tests/sycophant_shot.tscn -- out=<dir> [only=praise]

const LevelIds := preload("res://tests/level_ids.gd")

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

func _snap(n: String) -> void:
	if not only.is_empty() and not only.has(n):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/syc_%s.png" % [out, n])
	print("shot ", n)

func _run() -> void:
	seed(5)
	var lvl := (load("res://scenes/levels/level_gpt.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	p.set_physics_process(false)
	var ahead := -p.global_basis.z
	var side := p.global_basis.x
	var s := (load("res://scenes/enemies/sycophant.tscn") as PackedScene).instantiate() as EnemySycophant
	s.position = p.global_position + ahead * 4.2 + Vector3.UP * 0.1
	lvl.add_child(s)
	for k: float in [-1.0, 1.0]:
		var a := (load("res://scenes/enemies/android.tscn") as PackedScene).instantiate() as EnemyBase
		a.position = p.global_position + ahead * 13.0 + side * k * 5.0
		lvl.add_child(a)
		a.set_physics_process(false)
	var hp := p.get("hp") as Damageable
	hp.current_health = 22.0
	hp.health_changed.emit(22.0, hp.max_health)
	var gun := (p.get("weapon_holder") as Node).get("current") as Weapon
	gun.mag = 2
	gun.ammo_changed.emit(gun.mag, gun.reserve)
	await _wait(2.0)
	s.set_physics_process(false)
	s._gush("low")
	await _wait(0.6)
	await _snap("praise")
	s.hp.apply_damage(5.0, p, false, p.global_position)
	await _wait(0.5)
	await _snap("truth")
	s._mute = 0.0
	s._gush("kill")
	await _wait(0.7)
	await _snap("dance")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
