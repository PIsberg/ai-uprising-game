extends Node3D
## Probe: MATADOR (#482). A SHIELD RUSH passed through the BRUTE's own squad as if
## it were not there, and stopped at a crate no harder than at a wall. The run is
## now something you can aim:
##   - a robot on the line is thrown off it, hurt, and a kill is an environmental
##     one of kind "rush"; one beside the line, one behind it, a flyer and a boss
##     are left alone, and each is hit once a run;
##   - a BRUTE that is only walking throws nobody;
##   - breakable cover and barrels at the end of the line go to pieces, the BRUTE
##     hangs open as after a wall, and the shrapnel spares the player behind;
##   - the first robot bowled over teaches it, once.
## Timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/brute_bowl_probe.tscn

const BRUTE := "res://scenes/enemies/brute.tscn"
const ANDROID := "res://scenes/enemies/android.tscn"
const DRONE := "res://scenes/enemies/drone.tscn"
const BOSS := "res://scenes/enemies/warmech.tscn"

var ok := true
var _kills: Array[String] = []
var _hints: Array[String] = []

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	GameState.environmental_kill.connect(func(k: String, _p: Vector3) -> void: _kills.append(k))
	GameState.teach_hint.connect(func(t: String) -> void: _hints.append(t))
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(160, 1, 160)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position.y = -0.5
	add_child(floor_body)
	await _case_squad()
	await _case_kill()
	await _case_walking()
	await _case_cover()
	await _case_barrel()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## A robot that stands where it is put until something throws it.
func _still(scene: String, at: Vector3) -> CharacterBody3D:
	var e := (load(scene) as PackedScene).instantiate() as CharacterBody3D
	add_child(e)
	e.global_position = at
	e.set("move_speed", 0.0)
	e.set("sight_range", 0.0)
	e.set("close_sense_range", 0.0)
	return e

func _brute(at: Vector3) -> EnemyBrute:
	var b: EnemyBrute = (load(BRUTE) as PackedScene).instantiate()
	add_child(b)
	b.global_position = at
	return b

## The last instant of the tell, facing -Z: the next tick runs.
func _rush(b: EnemyBrute) -> void:
	b.velocity = Vector3.ZERO
	b.rotation = Vector3.ZERO
	b.target = null
	b.state = EnemyBase.State.CHASE
	b.set("_rush_cd", 0.0)
	b.set("_rush_t", 0.0)
	b.rush = EnemyBrute.Rush.TELL

func _hp(n: Node) -> float:
	return (n.get_node("Damageable") as Damageable).current_health

func _clear(nodes: Array) -> void:
	for n in nodes:
		if is_instance_valid(n):
			(n as Node).queue_free()
	await _frames(4)

func _case_squad() -> void:
	var b := _brute(Vector3(0, 0.1, 0))
	var ahead := _still(ANDROID, Vector3(0.3, 0.1, -5))
	var beside := _still(ANDROID, Vector3(4.0, 0.1, -5))
	var behind := _still(ANDROID, Vector3(0.0, 0.1, 3.0))
	var boss := _still(BOSS, Vector3(-0.6, 0.1, -9))
	boss.set("score_value", 3000)
	var all: Array = [b, ahead, beside, behind, boss]
	await _frames(20)
	for e: Node in [ahead, beside, behind, boss]:
		(e.get_node("Damageable") as Damageable).max_health = 5000.0
		(e.get_node("Damageable") as Damageable).current_health = 5000.0
	var at_boss := boss.global_position
	_rush(b)
	var flew := false
	var hits := [0]
	(ahead.get_node("Damageable") as Damageable).damaged.connect(func(_a: float, _s: Node) -> void: hits[0] += 1)
	var first := 0.0
	for i in 100:
		await get_tree().physics_frame
		flew = flew or ahead.call("is_launched")
		if first == 0.0:
			first = 5000.0 - _hp(ahead)
	_check("a robot on the line is thrown", flew, "now at %s" % ahead.global_position)
	_check("and hurt", first > 20.0 and first < 80.0, "%.0f damage" % first)
	_check("once", hits[0] == 1, "%d hit(s)" % hits[0])
	_check("off the line, not down it", absf(ahead.global_position.x) > 1.2, "%.1f m to the side" % absf(ahead.global_position.x))
	_check("robots beside and behind are left alone", _hp(beside) == 5000.0 and _hp(behind) == 5000.0)
	_check("a boss is left alone", _hp(boss) == 5000.0 and boss.global_position.distance_to(at_boss) < 1.0)
	_check("the BRUTE ran on", b.global_position.z < -8.0, "to z %.1f" % b.global_position.z)
	_check("the first one teaches it", _hints.count(String(GameState.MECHANIC_HINTS.get("matador", "?"))) == 1, "%d hint(s)" % _hints.size())
	await _clear(all)

func _case_kill() -> void:
	_kills.clear()
	var b := _brute(Vector3(0, 0.1, 0))
	var weak := _still(ANDROID, Vector3(0.0, 0.1, -5))
	var flyer := _still(DRONE, Vector3(0.0, 1.2, -8))
	await _frames(20)
	(weak.get_node("Damageable") as Damageable).current_health = 5.0
	flyer.set_physics_process(false)
	flyer.global_position = Vector3(0.0, 1.2, -8)
	var fhp := _hp(flyer)
	var score := GameState.score
	_rush(b)
	await _frames(70)
	_check("a kill counts as one of the rush's", _kills.count("rush") == 1, str(_kills))
	_check("and pays", GameState.score > score, "+%d" % (GameState.score - score))
	_check("a flyer is left alone", is_instance_valid(flyer) and _hp(flyer) == fhp)
	_check("the lesson is not repeated", _hints.count(String(GameState.MECHANIC_HINTS.get("matador", "?"))) == 1)
	await _clear([b, weak, flyer])

func _case_walking() -> void:
	var b := _brute(Vector3(0, 0.1, 0))
	var near := _still(ANDROID, Vector3(0.0, 0.1, -1.2))
	await _frames(10)
	var h := _hp(near)
	b.velocity = Vector3(0, 0, -4)
	await _frames(40)
	_check("a BRUTE that walks throws nobody", _hp(near) == h and not near.call("is_launched"))
	await _clear([b, near])

func _player(at: Vector3) -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.add_to_group("player")
	p.collision_layer = 2
	p.collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cs.shape = cap
	cs.position.y = 1.0
	p.add_child(cs)
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 500.0
	p.add_child(d)
	add_child(p)
	p.global_position = at
	return p

func _case_cover() -> void:
	var size := Vector3(3, 1.6, 1.2)
	var cover := BreakableCover.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	cover.setup(size, mesh, StandardMaterial3D.new(), Color.CYAN)
	add_child(cover)
	cover.global_position = Vector3(0, 0.8, -8)
	var broken := [false]
	cover.shattered.connect(func(_c: BreakableCover) -> void: broken[0] = true)
	var hidden := _player(Vector3(0, 0.05, -10))
	var squad := _still(ANDROID, Vector3(1.4, 0.1, -9.8))
	var b := _brute(Vector3(0, 0.1, 0))
	await _frames(20)
	squad.set_physics_process(false) # or it wakes at the noise and shoots the player itself
	(squad.get_node("Damageable") as Damageable).current_health = 100.0
	var before := _hp(squad)
	_rush(b)
	var open := false
	for i in 60:
		await get_tree().physics_frame
		open = open or b.shield_open()
	_check("cover at the end of the line is smashed", broken[0])
	_check("and the BRUTE hangs open", open)
	_check("the player behind it is not hurt", _hp(hidden) == 500.0, "%.0f of 500" % _hp(hidden))
	_check("a robot behind it is", not is_instance_valid(squad) or _hp(squad) < before)
	await _clear([b, hidden, squad, cover if is_instance_valid(cover) else null])

func _case_barrel() -> void:
	var barrel := Destructible.new()
	barrel.explode = true
	var d := Damageable.new()
	d.name = "Damageable"
	d.max_health = 40.0
	barrel.add_child(d)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.5
	cyl.height = 1.6
	cs.shape = cyl
	cs.position.y = 0.8
	barrel.add_child(cs)
	add_child(barrel)
	barrel.global_position = Vector3(0, 0, -7)
	var b := _brute(Vector3(0, 0.1, 0))
	await _frames(20)
	var h := _hp(b)
	_rush(b)
	await _frames(60)
	_check("a barrel on the line goes off", not is_instance_valid(barrel))
	_check("in the BRUTE's face", not is_instance_valid(b) or _hp(b) < h, "%.0f lost" % (h - (_hp(b) if is_instance_valid(b) else 0.0)))
	await _clear([b])
