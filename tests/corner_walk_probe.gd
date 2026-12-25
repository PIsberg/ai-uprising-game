extends Node3D
## Probe: every robot gets round a corner. The navmesh hands a robot a way made of corners, and a
## corner is ticked off when the robot's origin is within 0.6 m of it, measured in three dimensions:
## a robot whose capsule ends well above its origin (PROMETHEUS-0, 0.6 m) stood on the first corner
## of its way for the whole fight.
## A 14 m high wall, the robot on one side and what it is sent to on the other: it has to be there
## in the time that the way takes at its own speed, and some.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/corner_walk_probe.tscn [-- only=<type>]

const START := Vector3(-8, 0.1, -7)
const GOAL := Vector3(-8, 0.1, 7)
const WALL_END := 6.0
## Not sent anywhere: type -> why.
const STAYS := {
	"archon": "it is the middle of its level",
	"manus": "it is bolted to the floor",
}

var ok := true
var _one := ""
var _sent := {} ## type -> the robot on its way
var _limit := {}

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_one = a.substr(5)
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	var region := NavigationRegion3D.new()
	region.navigation_mesh = NavigationMesh.new()
	region.navigation_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	region.navigation_mesh.agent_radius = 0.5
	region.navigation_mesh.agent_height = 1.75
	region.navigation_mesh.cell_size = 0.25
	region.navigation_mesh.cell_height = 0.25
	add_child(region)
	_box(region, Vector3(0, -0.5, 0), Vector3(60, 1, 60))
	_box(region, Vector3((WALL_END - 30.0) * 0.5, 7, 0), Vector3(WALL_END + 30.0, 14, 1))
	region.bake_navigation_mesh(false)
	var map := region.get_navigation_map()
	var way := PackedVector3Array()
	for i in 300: # the map takes the region over in its own time
		await get_tree().physics_frame
		way = NavigationServer3D.map_get_path(map, START, GOAL, true)
		if way.size() > 3:
			break
	var far := 0.0
	for i in way.size() - 1:
		far += way[i].distance_to(way[i + 1])
	_check(way.size() > 3 and far > 28.0, "the way goes round the wall", "(%d corners, %.0f m)" % [way.size(), far])
	if not ok:
		print("RESULT FAIL")
		get_tree().quit(1)
		return
	# All at once: robots walk through each other, and one by one it takes six minutes.
	for f in DirAccess.get_files_at("res://scenes/enemies"):
		var id := f.get_basename()
		if not f.ends_with(".tscn") or (_one != "" and id != _one) or STAYS.has(id):
			continue
		var e := (load("res://scenes/enemies/%s.tscn" % id) as PackedScene).instantiate() as EnemyBase
		if e == null:
			continue
		e.position = START
		add_child(e)
		e.driver = self
		_sent[id] = e
	await _ticks(5)
	for id: String in _sent:
		_limit[id] = 5.0 + far / maxf((_sent[id] as EnemyBase).chase_speed(), 0.5) * 1.6
	var t := 0.0
	var next := 0.0
	while not _sent.is_empty():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for id: String in _sent.keys():
			var e := _sent[id] as EnemyBase
			var left := Vector2(e.global_position.x - GOAL.x, e.global_position.z - GOAL.z).length()
			if _one != "" and t > next:
				next += 0.5
				print("    t=%.1f %s v %s" % [t, e.global_position.snappedf(0.1), e.velocity.snappedf(0.1)])
			if left <= 2.5 or t > _limit[id]:
				_check(left <= 2.5, id, "(%.1f s of %.1f, %.1f m/s%s)" % [t, _limit[id], e.chase_speed(), "" if left <= 2.5 else ", stands at %s, %.1f m from it" % [e.global_position.snappedf(0.1), left]])
				_sent.erase(id)
				e.queue_free()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## Somebody else has its legs: all it does is walk.
func drive(robot: EnemyBase, delta: float) -> void:
	robot._move_toward(GOAL, delta)
	robot._apply_gravity(delta)
	robot.move_and_slide()

func _box(host: Node, at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = at
	host.add_child(b)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
