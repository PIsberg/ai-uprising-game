extends Node3D
## Windowed: the lull of Last Stand (GeneShow) and what breeding does to a robot's looks.
##   godot --path . res://tests/horde_shot.tscn -- out=<dir> [only=row,far,out,wave,looks] [gpu=1]
## row    the three parents over the supplies, from 13 m
## far    the same from the spawn side, 30 m off
## out    one of them just shot
## wave   the next wave coming in, the HUD with its hide
## looks  one BRUTE as built, and bred to hull 4, legs 4 and trigger 4

const LevelIds := preload("res://tests/level_ids.gd")

var _dir := ""
var _only: PackedStringArray = []
var _gpu := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_dir = a.substr(4)
		elif a.begins_with("only="):
			_only = a.substr(5).split(",")
		elif a == "gpu=1":
			_gpu = true
	_run.call_deferred()

func _want(n: String) -> bool:
	return _only.is_empty() or n in _only

func _run() -> void:
	var lvl := (load("res://scenes/levels/level_horde.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _frames(30)
	var pl := GameState.primary_player() as CharacterBody3D
	(pl.get_node("Damageable") as Damageable).invulnerable = true
	var d := lvl.find_children("*", "HordeDirector", true, false)[0] as HordeDirector
	d.best = 1 << 30
	d.wave = 6
	d.set_process(false)
	_stand(pl, d.supply_center + Vector3(3, 0.1, 13), d.supply_center + Vector3(0, 4.0, 0))
	var kinds := [9, 3, 7] # brute, spider, mech
	for i in 3:
		var life := GenePool.Life.new()
		life.genome = GenePool.plain(HordeDirector.POOL[kinds[i]])
		life.genome.genes = [{"hull": 2, "legs": -1, "trigger": 1}, {"hull": 0, "legs": 3, "trigger": 0}, {"hull": 1, "legs": 0, "trigger": 0}][i]
		life.genome.age = [3, 4, 0][i]
		life.hurt = [64.0, 38.0, 12.0][i]
		d.pool._lives[i] = life
	d.pool._done = {WeaponData.DamageClass.SHRED: 400.0, WeaponData.DamageClass.KINETIC: 90.0}
	d.pool._guns = {WeaponData.DamageClass.SHRED: {"Breacher Shotgun": 400.0}}
	d._breed()
	d._lull = 9.0
	d._update_hud(tr("WAVE %d incoming in %d…  ·  BEST: %d") % [d.wave + 1, 9, 12])
	await _wait(1.6)
	if _want("row"):
		await _shot("row")
		if _gpu:
			await _cost("three parents up")
	if _want("far"):
		_stand(pl, d.supply_center + Vector3(-9, 0.1, 29), d.supply_center + Vector3(0, 3.0, 0))
		await _wait(0.6)
		await _shot("far")
		_stand(pl, d.supply_center + Vector3(3, 0.1, 13), d.supply_center + Vector3(0, 4.0, 0))
	d.show.row[1].hp.apply_damage(10.0, pl)
	await _wait(0.32)
	if _want("out"):
		await _shot("out")
	await _wait(0.6)
	if _gpu:
		d.show.close()
		await _wait(1.5)
		await _cost("without them")
	if _want("wave"):
		d.best = 12
		d.set_process(true)
		d._lull = 0.05
		await _wait(5.0)
		await _shot("wave")
		d.set_process(false)
	if _want("looks"):
		get_tree().call_group("enemy", "queue_free")
		await _frames(3)
		for i in 4:
			var g := GenePool.plain(HordeDirector.POOL[9])
			if i > 0:
				g.genes[GenePool.GENES[i - 1]] = 4
			var e := (load(g.path) as PackedScene).instantiate() as EnemyBase
			d.pool.dress(e, g)
			e.position = d.supply_center + Vector3(-4.5 + i * 3.0, 0.1, 1.0)
			lvl.add_child(e)
			e.set_physics_process(false)
			if i == 2: # a trail wants something to follow
				var tw := e.create_tween().set_loops()
				tw.tween_property(e, "position:z", -2.0, 0.35)
				tw.tween_property(e, "position:z", 2.0, 0.35)
		_stand(pl, d.supply_center + Vector3(0, 0.1, 9), d.supply_center + Vector3(0, 1.2, 0))
		await _wait(1.0)
		await _shot("looks")
	get_tree().quit()

func _stand(pl: CharacterBody3D, at: Vector3, look: Vector3) -> void:
	pl.set_physics_process(false)
	pl.global_position = at
	var head := pl.get_node("Head") as Node3D
	var to := look - head.global_position
	pl.rotation.y = atan2(-to.x, -to.z)
	head.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("SAVED ", n)

func _cost(what: String) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var ms := PackedFloat64Array()
	await _frames(20)
	for i in 60:
		await get_tree().process_frame
		ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	ms.sort()
	print("GPU %s: %.1f ms (median of 60 frames)" % [what, ms[30]])
