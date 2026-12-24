extends Node
## Screenshots of The Training Loop (windowed). Stages: spawn, corridor, gym (room 1),
## plate (your pupil on it, the door open), hands (room 2), lane, yard (room 3), gun
## (the invigilator firing on a pupil), exam, lines (three pupils about to fire),
## question, staff.
##   godot --path . --resolution 1600x900 res://tests/school_shot.tscn -- out=<dir> [only=gym,exam]

const LevelIds := preload("res://tests/level_ids.gd")

var out := "user://"
var only: PackedStringArray = []
var player: CharacterBody3D
var hall: SchoolHall
var loop: EpochLoop

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	_run.call_deferred()

func _wants(s: String) -> bool:
	return only.is_empty() or only.has(s)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout

func _stand(at: Vector3, look: Vector3) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	var d := look - (at + Vector3.UP * 1.6)
	player.rotation.y = atan2(-d.x, -d.z)
	(player.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _snap(name: String) -> void:
	if not _wants(name):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)

## A pupil that walks from a to b and fires at `mark` all the while.
func _tape(a: Vector3, b: Vector3, mark: Vector3, seconds: float) -> LifeTape:
	var t := LifeTape.new()
	var n := int(seconds * 60.0)
	for i in n:
		var at := a.lerp(b, clampf(float(i) / (n * 0.7), 0.0, 1.0))
		var d := mark - (at + Vector3.UP * 1.6)
		t.feet.append(at)
		t.aim.append(d.normalized())
		t.tall.append(1.6)
		if i % 18 == 17:
			t.shots.append({"tick": i, "from": at + Vector3.UP * 1.5, "dir": d.normalized(), "dmg": 20.0, "reach": 60.0})
	return t

func _teach(t: LifeTape) -> void:
	var one: Array[LifeTape] = [t]
	loop._tapes.append(one)
	loop._numbers.append(loop._numbers.size() + 1)
	loop._rec.clear() # you stood about: nothing worth learning

func _run() -> void:
	seed(7)
	var lvl := (load("res://scenes/levels/level_school.tscn") as PackedScene).instantiate()
	add_child(lvl)
	GameState.set_state(GameState.State.PLAYING)
	await _wait(2.5)
	player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	player.set("_god", true)
	hall = get_tree().get_first_node_in_group("school_hall") as SchoolHall
	loop = hall.loop
	await _snap("spawn")
	if _wants("corridor"):
		_stand(Vector3(3, 0.1, 94), Vector3(-2, 2.0, 84))
		await _wait(0.3)
		await _snap("corridor")
	if _wants("gym") or _wants("plate"):
		loop.enter(0)
		await _wait(1.2)
		_stand(Vector3(4, 0.1, 76), Vector3(-3, 1.6, 50))
		await _wait(0.2)
		await _snap("gym")
		_teach(_tape(Vector3(0, 0, 77), Vector3(-9, 0, 57), Vector3(0, 1.5, 44), 6.0))
		loop.ring("bell")
		await _wait(5.2)
		_stand(Vector3(-3, 0.1, 64), Vector3(-6, 1.2, 50))
		await _wait(0.2)
		await _snap("plate")
	if _wants("hands") or _wants("lane"):
		loop.enter(1)
		await _wait(1.5)
		_stand(Vector3(2.4, 0.1, 36), Vector3(-3, 1.8, 20))
		await _wait(0.4)
		await _snap("hands")
		_stand(Vector3(3, 0.1, 13.5), Vector3(12, 1.6, 8))
		hall.hands[1].notify_shield_hit(player)
		await _wait(0.4)
		await _snap("lane")
	if _wants("yard") or _wants("gun"):
		loop.enter(2)
		await _wait(0.5)
		_stand(Vector3(-2, 0.1, -3), Vector3(0, 2.6, -30))
		await _wait(0.6)
		await _snap("yard")
		_teach(_tape(Vector3(0, 0, -3), Vector3(-1, 0, -24), Vector3(0, 6.0, -35), 5.0))
		loop.ring("bell")
		await _wait(0.4)
		_stand(Vector3(3, 0.1, -9.0), Vector3(-1, 3.2, -30))
		await _wait(3.0)
		await _snap("gun")
	if _wants("exam") or _wants("lines") or _wants("question"):
		loop.enter(3)
		await _wait(0.5)
		_stand(Vector3(3, 0.1, -42.5), Vector3(-2, 2.6, -70))
		await _wait(0.6)
		await _snap("exam")
		_stand(Vector3(-9, 0.1, -58.5), Vector3(-19.5, 2.6, -60))
		await _wait(0.4)
		await _snap("question")
		for k in 3:
			_teach(_tape(Vector3(k * 3 - 3, 0, -43), Vector3(k * 8 - 8, 0, -64 - k * 4), Vector3(-19 + k * 18, 2.6, -62 - k * 8), 14.0))
		loop.ring("answer")
		await _wait(4.0)
		_stand(Vector3(2, 0.1, -48), Vector3(-1, 1.4, -66))
		await _wait(0.6)
		await _snap("lines")
	if _wants("staff"):
		loop.leave()
		_stand(Vector3(3.2, 0.1, -89), Vector3(-1.2, 1.5, -97))
		await _wait(0.5)
		await _snap("staff")
	LevelIds.unload(lvl)
	print("RESULT PASS")
	get_tree().quit()
