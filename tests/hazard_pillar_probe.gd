extends Node3D
## Probe: the construct's hazard pillars leave the robots on the floor (level
## "guardrails", GenerativeZone). A pillar is 3.2 m of solid block that rises in a
## quarter of a second, and it came up on any cell of the field: under a robot it
## carried it to the top, off the navmesh, where a walker stays for good.
## brute_rush_levels_probe met it about 1 run in 60. Checks, with real BRUTEs:
##   - standing on a cell, with every free cell raised around it, it stays down;
##   - SHIELD RUSHes over a cell whose pillar is due at any frame of the crossing
##     never end on top of it;
##   - the cell is only spared while a robot is on it, and a flyer spares none;
##   - the gate's pad does not lie on the field.
## Timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/hazard_pillar_probe.tscn

const BRUTE := "res://scenes/enemies/brute.tscn"
const COLS := 9
const ROWS := 8
const ROUNDS := 6
const GATE_COL := 2 ## the one cell of each lane that may be raised under a rush
const GATE_FIRST := 36 ## physics frame of the rush the first pillar is due at
## The rise is a tween, so its first step is a frame long: about 1.2 m at this
## rate, where up is the shortest way out of the block. An uncapped headless run
## (small steps) or 20 fps (2.3 m) pushes the robot out sideways instead.
const FPS := 48
const LIFTED := 0.6 ## metres over the floor that only the top of a pillar explains

var ok := true
var _zone: GenerativeZone
var _per_frame := 0 ## pillars to raise in each _process

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

## The zone raises its pillars from _process, and it matters: the tween's first
## step falls in the same frame, so physics never meets the pillar while it is low.
func _process(_delta: float) -> void:
	for i in _per_frame:
		_zone._spawn_hazard()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	seed(589)
	Engine.max_fps = FPS
	GameState.set_state(GameState.State.PLAYING)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)
	_zone = GenerativeZone.new()
	_zone.field_size = Vector2(COLS, ROWS) * _zone.cell
	_zone.max_hazards = COLS * ROWS
	add_child(_zone)
	_zone.set_process(false) # the probe raises the pillars itself
	await _frames(3)

	_field_is_bare()
	await _standing()
	await _rushing()

	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _brute(at: Vector3) -> EnemyBrute:
	var b: EnemyBrute = (load(BRUTE) as PackedScene).instantiate()
	add_child(b)
	b.global_position = at + Vector3.UP * 0.1
	return b

## Raise every cell that may be raised.
func _fill() -> void:
	_per_frame = COLS * ROWS
	await get_tree().process_frame
	await get_tree().process_frame
	_per_frame = 0

func _clear() -> void:
	for r in ROWS:
		for c in COLS:
			_zone._clear_pillar(c, r)
			if _zone._state[r][c] == GenerativeZone.HAZARD:
				_zone._state[r][c] = GenerativeZone.UNSTABLE

## Only an anchored cell may have a slab on it. The gate's pad was a square as
## deep as the field is wide, so the last rows wore its blue "safe" floor, and
## burned whoever stepped on it.
func _field_is_bare() -> void:
	var covered := 0
	for r in ROWS:
		for c in COLS:
			var at := _zone._cell_world(r, c)
			var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN, 1)
			var hit := get_world_3d().direct_space_state.intersect_ray(q)
			if _zone._state[r][c] == GenerativeZone.UNSTABLE and not hit.is_empty() and (hit["position"] as Vector3).y > 0.1:
				covered += 1
	_check("no safe-looking slab lies on an unstable cell", covered == 0, "%d covered" % covered)

func _standing() -> void:
	var b := _brute(_zone._cell_world(4, 4))
	var flyer := _brute(_zone._cell_world(6, 6))
	flyer.process_mode = Node.PROCESS_MODE_DISABLED
	flyer.global_position.y = 3.0 # a stand-in for a flyer: off the floor over a cell
	await _frames(20)
	await _fill()
	_check("a robot's own cell is spared", not _zone._pillar.has("4,4"), "%d pillar(s) up" % _zone._pillar.size())
	_check("a robot in the air spares nothing", _zone._pillar.has("6,6"))
	await _frames(40)
	_check("it is still on the floor", b.global_position.y < LIFTED, "%.2f m up" % b.global_position.y)
	b.queue_free()
	flyer.queue_free()
	await _frames(2)
	await _fill()
	_check("the cell is raised once the robot has gone", _zone._pillar.has("4,4"))
	_clear()
	await _frames(2)

func _rushing() -> void:
	var lifted: Array[String] = []
	var raised := 0
	var ran := 0
	var lanes := ROWS - 2
	for round_i in ROUNDS:
		# Shut every cell; each lane's gate cell opens at its own frame below.
		for r in ROWS:
			for c in COLS:
				_zone._state[r][c] = GenerativeZone.ANCHORED
		var all: Array[EnemyBrute] = []
		for r in range(2, ROWS):
			all.append(_brute(_zone._cell_world(r, 0) - Vector3(1.5, 0, 0)))
		await _frames(20)
		for b in all:
			b.velocity = Vector3.ZERO
			b.look_at(b.global_position + Vector3.RIGHT, Vector3.UP)
			b.target = null
			b.state = EnemyBase.State.CHASE
			b.set("_rush_cd", 0.0)
			b.set("_rush_t", 0.0)
			b.rush = EnemyBrute.Rush.TELL
		var top := {}
		var went := {}
		_per_frame = 1
		for i in 110:
			await get_tree().physics_frame
			for lane in lanes:
				if i == GATE_FIRST + lane * ROUNDS + round_i:
					_zone._state[lane + 2][GATE_COL] = GenerativeZone.UNSTABLE
			for b in all:
				if b.rush == EnemyBrute.Rush.RUSH:
					went[b] = true
				top[b] = maxf(float(top.get(b, 0.0)), b.global_position.y)
		_per_frame = 0
		raised += _zone._pillar.size()
		ran += went.size()
		for b in all:
			if float(top[b]) > LIFTED:
				lifted.append("pillar due at frame %d: %.1f m up" % [GATE_FIRST + all.find(b) * ROUNDS + round_i, top[b]])
			b.queue_free()
		_clear()
		await _frames(2)
	_check("the rushes ran while pillars rose", ran == ROUNDS * lanes and raised == ROUNDS * lanes, "%d ran, %d pillars, of %d" % [ran, raised, ROUNDS * lanes])
	_check("no rushing robot was lifted by a pillar", lifted.is_empty(), "%d lifted: %s" % [lifted.size(), "; ".join(lifted.slice(0, 6))])
