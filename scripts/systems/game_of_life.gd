class_name GameOfLife
# @lat: [[meta-systems#Game of Life]]
extends Node3D
## The GAME OF LIFE skirmish event: a board of N x N squares lights up on the floor round the
## player, and Conway's cells live on it by their own four rules (LifeRules). Nobody steers
## them.
##   green    a living cell: it burns whoever stands in it
##   amber    a square where one is born next; the amber closes in as the generation runs out
##   shrinks  a cell that is about to die by itself
## The next generation is always shown, so it can be read and stood clear of. A player counts
## as a living neighbour wherever they stand, and moves the amber with every step; robots do
## not, and are not burned either: they are not alive.
## Any shot kills the living cell it is aimed at, and a blast all those near it; whether that
## helps is up to the rules (one cell shot out of a block of four grows back). It is sown
## SOWINGS times, the next time once the board is empty or after SOW_EVERY generations on top
## of what still lives. Empty after the last it pays; else it stands still after LAST more.
## Squares that are no floor (walls, crates, lava) stay dead. tests/game_of_life_probe.

signal generation(n: int)
signal ended(won: bool)

enum Ph { LAY, HOLD, RUN, OVER }

const N := 21
const CELL := 1.5
const GEN: Array[float] = [1.15, 0.95, 0.78]    ## s a generation lasts, by difficulty
const BURN: Array[float] = [8.0, 13.0, 18.0]
const BURN_GAP := 0.7
const HOP := 0.45              ## m above the floor from which a cell does not reach you
const SOWINGS := 3
const SOWN: Array[int] = [1, 2, 3]              ## seeds of the first sowing; one more each time
const SOW_EVERY := 24
const LAST := 30
const HOLD := 1.8              ## s it holds its breath after a sowing
const CLEAR := 4               ## squares between a seed and any player, at least
const ENOUGH := 0.5            ## share of the board that has to be floor
const LEFT := 12.0             ## s without anybody on it until it goes on alone
const PAY := 200
const QUICK := 5               ## more for every generation it did not get
const HALTED := 30             ## empty for good before this generation: HALTING PROBLEM
const REACH := 60.0            ## m a shot at a cell carries
const TALL := 0.34

var b := PackedByteArray()
var next := PackedByteArray()
var ground := PackedByteArray()   ## 1 where there is floor
var gen := 0
var sown := 0
var shot := 0                  ## cells the players killed
var ph := Ph.LAY
var rng := RandomNumberGenerator.new()

var _order: Array[int] = []
var _laid := 0
var _nav_y := 0.0
var _t := 0.0
var _clock := 0.0
var _sown_at := 0
var _stand: Array[int] = []
var _heights := PackedFloat32Array()
var _since := PackedFloat32Array()  ## the clock when a square last changed
var _shown := PackedByteArray()     ## what is drawn there: living, living next
var _aims := {}                ## player's instance id -> [eye, direction] a tick ago
var _guns := {}
var _gun_t := 0.0
var _burnt := {}               ## player's instance id -> s until it burns again
var _away := 0.0
var _last := Vector3.ZERO
var _pads: MultiMesh
var _cells: MultiMesh
var _pad_mat: ShaderMaterial
var _cell_mat: ShaderMaterial
var _signs: Array[Label3D] = []

## Is there room for a board round `at`? Asked at 25 places of it.
static func fits(world: World3D, at: Vector3) -> bool:
	var got := 0
	var y := _nav_height(world, at)
	for v in 5:
		for u in 5:
			got += int(_floor_near(world, at + Vector3(u - 2, 0, v - 2) * CELL * N * 0.22, y))
	return got >= 25 * ENOUGH

## How high the navmesh lies there: up to half a metre above the floor it was baked from.
static func _nav_height(world: World3D, at: Vector3) -> float:
	if NavigationServer3D.map_get_regions(world.navigation_map).is_empty():
		return at.y
	return NavigationServer3D.map_get_closest_point(world.navigation_map, at).y

## Navmesh at the height of `y`. A world without one (some probes) has no say.
static func _floor_near(world: World3D, at: Vector3, y: float) -> bool:
	var map := world.navigation_map
	if NavigationServer3D.map_get_regions(map).is_empty():
		return true
	var on := NavigationServer3D.map_get_closest_point(map, at)
	return Vector2(on.x - at.x, on.z - at.z).length() < 0.5 and absf(on.y - y) < 0.3

func _ready() -> void:
	add_to_group("game_of_life")
	rng.randomize()
	b.resize(N * N)
	next.resize(N * N)
	ground.resize(N * N)
	_heights.resize(N * N)
	_since.resize(N * N)
	_since.fill(-9.0)
	_shown.resize(N * N)
	_shown.fill(255)
	for i in N * N:
		_order.append(i)
	_order.sort_custom(func(i: int, j: int) -> bool: return _off(i).length_squared() < _off(j).length_squared())
	_nav_y = _nav_height(get_world_3d(), global_position)
	_build()
	AudioBus.sounded.connect(_on_sound)

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

## The middle of square `i`, from the middle of the board, in squares.
func _off(i: int) -> Vector2:
	@warning_ignore("integer_division")
	return Vector2(i % N - N / 2, i / N - N / 2)

## Where square `i` lies, in the world.
func place(i: int) -> Vector3:
	var o := _off(i) * CELL
	return Vector3(global_position.x + o.x, _heights[i], global_position.z + o.y)

## The square `at` lies in, or -1.
func square(at: Vector3) -> int:
	@warning_ignore("integer_division")
	var x := roundi((at.x - global_position.x) / CELL) + N / 2
	@warning_ignore("integer_division")
	var y := roundi((at.z - global_position.z) / CELL) + N / 2
	return y * N + x if x >= 0 and y >= 0 and x < N and y < N else -1

func alive() -> int:
	return b.count(1)

# ---------- what is seen ----------

func _build() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * CELL * 0.97
	_pad_mat = ShaderMaterial.new()
	_pad_mat.shader = preload("res://shaders/life_pad.gdshader")
	_pads = _many(quad, _pad_mat)
	var box := BoxMesh.new()
	box.size = Vector3(CELL * 0.88, TALL, CELL * 0.88)
	_cell_mat = ShaderMaterial.new()
	_cell_mat.shader = preload("res://shaders/life_cell.gdshader")
	_cell_mat.set_shader_parameter("half_size", box.size * 0.5)
	_cells = _many(box, _cell_mat)
	for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var l := Label3D.new() # one on each side: the middle is where the player stands
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.pixel_size = 0.009
		l.font_size = 64
		l.outline_size = 14
		l.modulate = Color(0.4, 0.85, 0.6)
		l.position = side * N * CELL * 0.5 + Vector3.UP * 3.0
		add_child(l)
		_signs.append(l)

func _many(mesh: Mesh, m: Material) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = N * N
	for i in N * N:
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		mm.set_instance_custom_data(i, Color(0, 0, -9.0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-N * CELL * 0.5, -2, -N * CELL * 0.5), Vector3(N * CELL, 5, N * CELL))
	add_child(mi)
	return mm

func _show(i: int, changed: bool) -> void:
	if changed:
		_since[i] = _clock
	var what := b[i] + next[i] * 2
	if what == _shown[i] and not changed:
		return
	_shown[i] = what
	_pads.set_instance_custom_data(i, Color(next[i], b[i], 0.0, _off(i).length() / (N * 0.71)))
	_cells.set_instance_custom_data(i, Color(b[i], 1.0 - next[i], _since[i], 0.0))

func _process(_delta: float) -> void:
	var beat := clampf(_t / GEN[tier()], 0.0, 1.0) if ph == Ph.RUN else 0.0
	for m: ShaderMaterial in [_pad_mat, _cell_mat]:
		m.set_shader_parameter("beat", beat)
	_cell_mat.set_shader_parameter("clock", _clock)
	_pad_mat.set_shader_parameter("drawn", float(_laid) / (N * N))
	var says := tr("GENERATION %d") % gen + "\n" + tr("POPULATION %d") % alive()
	for l in _signs:
		l.text = says
		l.visible = ph == Ph.RUN or ph == Ph.HOLD

# ---------- the board ----------

func _physics_process(delta: float) -> void:
	if ph == Ph.OVER:
		return
	_clock += delta
	if ph == Ph.LAY:
		_lay()
		return
	_watch(delta)
	if ph == Ph.OVER:
		return
	_t += delta
	if ph == Ph.HOLD and _t >= HOLD:
		ph = Ph.RUN
		_t = 0.0
	elif ph == Ph.RUN and _t >= GEN[tier()]:
		_t = 0.0
		_generation()

## Asks the floor, a few squares a tick and from the middle outwards.
func _lay() -> void:
	var space := get_world_3d().direct_space_state
	var room := PhysicsShapeQueryParameters3D.new()
	var air := BoxShape3D.new()
	air.size = Vector3(CELL * 0.6, 1.0, CELL * 0.6)
	room.shape = air
	room.collision_mask = 1
	for k in 9:
		if _laid >= N * N:
			_sow()
			return
		var i := _order[_laid]
		_laid += 1
		_heights[i] = global_position.y
		var at := place(i)
		if not _floor_near(get_world_3d(), at, _nav_y):
			continue
		# The baker lays navmesh inside a crate as well: there has to be room above, too.
		room.transform.origin = at + Vector3.UP * 0.95
		if not space.intersect_shape(room, 1).is_empty():
			continue
		var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, at + Vector3.DOWN * 1.0, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or absf(hit["position"].y - global_position.y) > 0.4:
			continue
		ground[i] = 1
		_heights[i] = hit["position"].y
		var here := to_local(place(i))
		_pads.set_instance_transform(i, Transform3D(Basis.IDENTITY, here + Vector3.UP * 0.03))
		_cells.set_instance_transform(i, Transform3D(Basis.IDENTITY, here + Vector3.UP * 0.01))
		_show(i, false)

## Seeds where no player is near; what lives there already stays.
func _sow() -> void:
	sown += 1
	_sown_at = gen
	var names := LifeRules.SEEDS.keys()
	var want := SOWN[tier()] + sown - 1
	for k in want:
		for go in 60:
			if _seed_at(names[rng.randi() % names.size()], rng.randi() % (N * N), rng.randi() % 8):
				break
	_refresh()
	ph = Ph.HOLD
	_t = 0.0
	AudioBus.play_synth_at("edit_select", global_position, 2.0, 0.6)
	if sown > 1:
		GameState.skirmish_event.emit("IT IS SOWN AGAIN", tr("Sowing %d of %d.") % [sown, SOWINGS])

func _seed_at(kind: String, mid: int, way: int) -> bool:
	var all: Array[int] = []
	@warning_ignore("integer_division")
	var m := Vector2i(mid % N, mid / N)
	for c in LifeRules.turned(kind, way):
		var at := m + c
		if at.x < 1 or at.y < 1 or at.x >= N - 1 or at.y >= N - 1:
			return false
		var i := at.y * N + at.x
		if not ground[i] or b[i]:
			return false
		for p in GameState.living_players():
			var s := square(p.global_position)
			if s >= 0 and (_off(s) - _off(i)).length() < CLEAR:
				return false
		all.append(i)
	for i in all:
		b[i] = 1
		_show(i, true)
	return true

func _refresh() -> void:
	next = LifeRules.step(b, N, ground, _stand)
	for i in N * N:
		if ground[i]:
			_show(i, false)

func _generation() -> void:
	var was := b
	b = next
	gen += 1
	next = LifeRules.step(b, N, ground, _stand)
	for i in N * N:
		if ground[i]:
			_show(i, b[i] != was[i])
			if was[i] and not b[i]:
				_last = place(i)
	var pop := alive()
	AudioBus.play_synth_at("captcha_tick", global_position, -6.0, clampf(0.6 + pop * 0.012, 0.6, 1.8))
	generation.emit(gen)
	if pop == 0:
		_empty()
	elif sown < SOWINGS and gen - _sown_at >= SOW_EVERY:
		_sow()
	elif sown >= SOWINGS and gen - _sown_at >= LAST:
		GameState.skirmish_event.emit("IT STANDS STILL", "Nobody programmed what you just saw. Four rules did.")
		_end(false)

## A cell shot or blown out of the board. The amber moves at once.
func kill(i: int) -> bool:
	if i < 0 or not b[i] or ph == Ph.OVER or ph == Ph.LAY:
		return false
	b[i] = 0
	shot += 1
	_last = place(i)
	_show(i, true)
	_refresh()
	AudioBus.play_synth_at("hit_tick", _last, 0.0, 0.8)
	if alive() == 0:
		_empty()
	return true

func _empty() -> void:
	if sown < SOWINGS:
		_sow()
		return
	var pay := PAY + QUICK * maxi(0, SOW_EVERY * (SOWINGS - 1) + LAST - gen)
	GameState.add_score(pay)
	for k in 3:
		var ps: PackedScene = EnemyBase.PICKUP_HEALTH if k == 1 else EnemyBase.PICKUP_AMMO
		var p := ps.instantiate() as Node3D
		var a := k * TAU / 3.0
		p.position = (get_parent() as Node3D).to_local(_last + Vector3(cos(a), 0.0, sin(a)) * 0.9 + Vector3.UP * 0.4) if get_parent() is Node3D else _last
		get_parent().add_child.call_deferred(p)
	GameState.skirmish_event.emit("EXTINCT", tr("+%d. Generation %d was the last.") % [pay, gen])
	AudioBus.play_synth_ui("combo_up", -2.0, 0.9)
	if gen < HALTED:
		GameState.halted.emit()
	_end(true)

func _end(won: bool) -> void:
	ph = Ph.OVER
	remove_from_group("game_of_life")
	ended.emit(won)
	var tw := create_tween()
	tw.tween_method(func(g: float) -> void:
		_pad_mat.set_shader_parameter("gone", g)
		_cell_mat.set_shader_parameter("gone", g), 0.0, 1.0, 1.4)
	tw.tween_callback(queue_free)

# ---------- who is on it ----------

func _watch(delta: float) -> void:
	_listen(delta)
	var stand: Array[int] = []
	for p in GameState.living_players():
		var id := p.get_instance_id()
		_burnt[id] = _burnt.get(id, 0.0) - delta
		var i := square(p.global_position)
		if i < 0:
			continue
		var up := p.global_position.y - _heights[i]
		if absf(up) > 2.5:
			continue
		stand.append(i)
		if b[i] and up < HOP and _burnt[id] <= 0.0:
			_burnt[id] = BURN_GAP
			var d := p.get_node_or_null("Damageable") as Damageable
			if d:
				d.apply_damage(BURN[tier()], self, false, place(i))
			AudioBus.play_synth_at("lava_burn", place(i), -2.0, 1.3)
	_away = 0.0 if not stand.is_empty() else _away + delta
	if _away > LEFT:
		GameState.skirmish_event.emit("IT GOES ON WITHOUT YOU", "Nobody is looking at it now. It does not mind.")
		_end(false)
		return
	if stand != _stand:
		_stand = stand
		_refresh()

## The players' guns, and where each player looks: a shot goes by the look of the tick
## before, since the gun has kicked the camera by the time it says that it fired.
func _listen(delta: float) -> void:
	_gun_t -= delta
	for p in GameState.living_players():
		if _gun_t <= 0.0:
			var wm: Variant = p.get("weapon_holder")
			if wm != null:
				for w: Node in (wm as Node).get("weapons"):
					if not _guns.has(w.get_instance_id()):
						_guns[w.get_instance_id()] = true
						w.connect("fired", _on_fired.bind(p))
		var cam := p.get("camera") as Camera3D
		if cam:
			_aims[p.get_instance_id()] = [cam.global_position, -cam.global_basis.z]
	if _gun_t <= 0.0:
		_gun_t = 0.4

func _on_fired(_w: Node, p: Node3D) -> void:
	if not is_instance_valid(p) or not _aims.has(p.get_instance_id()):
		return
	var aim: Array = _aims[p.get_instance_id()]
	kill(aimed(aim[0], aim[1], p as CollisionObject3D))

## The first living cell on the way of a shot, or -1: a wall or a robot in front takes it.
func aimed(eye: Vector3, dir: Vector3, who: CollisionObject3D) -> int:
	if dir.y > -0.01:
		return -1
	var from := maxf(0.0, (global_position.y + TALL + 0.1 - eye.y) / dir.y)
	var to := minf(REACH, (global_position.y - 0.4 - eye.y) / dir.y)
	if to <= from:
		return -1
	var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * to, 1 | 4)
	if who:
		q.exclude = [who.get_rid()]
	var hit := HitShell.ray(get_world_3d().direct_space_state, q)
	if not hit.is_empty():
		to = minf(to, eye.distance_to(hit["position"]) + 0.05)
	var t := from
	while t <= to:
		var at := eye + dir * t
		var i := square(at)
		if i >= 0 and b[i] and at.y < _heights[i] + TALL and at.y > _heights[i] - 0.1:
			return i
		t += 0.12
	return -1

## Blasts go by their sound, as the DEEP LEARNER's do: a robot that bursts takes the cells
## under it along, a grenade those round it, an OVERLOAD a third of the board.
func _on_sound(id: String, at: Vector3, db: float) -> void:
	if id != "explosion" or ph == Ph.LAY or ph == Ph.OVER or absf(at.y - global_position.y) > 3.0:
		return
	var r := 1.3 if db < 4.0 else (3.2 if db < 6.0 else 6.0)
	var all: Array[int] = []
	for i in N * N:
		if b[i] and Vector2(place(i).x - at.x, place(i).z - at.z).length() < r:
			all.append(i)
	for i in all:
		if ph != Ph.OVER and b[i]:
			kill(i)

## The death screen's "Taken down by".
func _kill_label() -> String:
	return "THE GAME OF LIFE"
