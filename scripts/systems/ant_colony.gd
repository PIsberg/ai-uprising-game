class_name AntColony
# @lat: [[level-system#The Colony]]
extends Node3D
## THE COLONY of Relay Node 9. Its ants are SKITTERs that see nobody: they follow the trail a
## player's feet leave on the floor (AntTrail), and only bite who stands within NOTICE of them.
##
## A nest sends a scout. When it meets a trail it runs home and lays a line, and the rest of the
## nest comes back along it: shoot it before it is there and nobody comes. An ant that is shot is
## printed again. One is lost for good only where a player's trail has closed into a ring: every ant
## that gets there follows the one ahead of it, round and round, until it falls on its back. (Army
## ants do; it is called an ant mill.) A nest with no ants left falls, and that is the task.
##
## Once a nest has fallen the others send a DEBUGGER: a MENDER that flies out to the fullest ring,
## hangs over it for BREAK and opens it, unless it is shot down first.
##
## The robots' legs are the colony's (EnemyBase.driver) and it puts them on the line itself: no
## path, no push of the physics. Def key `colony` (level_builder `_build_colony`).
## tests/ant_colony_probe, tests/ant_trail_probe.

signal found(nest: Nest)                 ## a scout has met a trail
signal raided(nest: Nest, how_many: int) ## it got home, and so many come with it
signal ring_closed(ring: AntTrail.Ring)
signal spent(ant: Ant)                   ## one has fallen on its back
signal fell(nest: Nest)
signal debugged(ring: AntTrail.Ring)     ## the DEBUGGER has broken one

enum Does {SCOUT, REPORT, TRAIL, BITE, ROUND, LOST, HOME, BACK}

const KIND := "skitter"
const BROOD := 8           ## ants to a nest, times the difficulty's count
const RUN := 8.0           ## m/s on a trail, times the difficulty's speed
const STROLL := 4.6        ## a scout, looking
const SMELL := 2.6         ## m a scout is from a trail that finds it
const CAST := 5.0          ## m an ant that has lost it looks for the rest: a step's jump, not a sprint's
const NOTICE := 3.2        ## m it bites whoever is there from ...
const NOTICE_SCOUT := 1.3  ## ... and a scout, which would rather tell the others
const POUNCE := 1.8        ## s it has its own mind for that: it sees nobody, so then it has lost them
const LOOK := 1.0          ## s it stands and looks before it goes on
const GIVE_UP := 3.5       ## s after which it goes home
const TIRED := 12.0        ## s round and round
const ON_ITS_BACK := 2.2   ## s until it goes out
const PRINT := 9.0         ## s until one that was shot is there again
const APART := 0.85        ## m between two in a ring
const EVERY := 0.28        ## s between two that come out of a nest
const REST := 3.0          ## s between two scouts
const AFTER_RAID := 7.0
const OUTING := 25.0       ## s a scout is out at most
const PAY := 35            ## score of an ant that is shot ...
const PAY_AGAIN := 10      ## ... and of one that has been printed again
const DROPS := 0.06        ## what the first ones leave a supply with
const CIRCULAR := 10       ## ants in one ring at once
const SCAN := 0.2
const BUG_KIND := "mender"
const BUG_FROM := 2        ## ants a ring has to have for the DEBUGGER to come
const BUG_SPEED := 6.0     ## m/s, times the difficulty's speed
const BUG_HIGH := 2.7      ## m over the floor
const BREAK := 4.0         ## s it hangs over a ring until that is open
const BUG_AGAIN := 20.0    ## s after one has been shot
const GREEN := Color(0.4, 1.0, 0.6)
const TEACH_BUG := "THE DEBUGGER HAS FOUND YOUR LOOP. It opens the ring it hangs over and lets the ants out. Shoot it down first."
const TEACH_SCOUT := "A SCOUT HAS SMELLED YOUR TRAIL. If it gets home, the nest comes for you. Shoot the one with the ! and nobody comes."
const TEACH_RING := "ANTS FOLLOW YOUR TRAIL, NOT YOU. Run a ring back onto your own trail and leave it: they walk round in it until they drop."
const TEACH_PRINT := "A SHOT ANT IS PRINTED AGAIN. Only the ones that walk themselves to death in a ring are gone for good."
const AMBER := Color(1.0, 0.45, 0.1)

## An ant hill made of what a printer spits out.
class Nest:
	extends StaticBody3D
	const TALL := 1.3
	const WIDE := 1.7
	var index := 0
	var brood := 0             ## ants it has, out or in
	var size := 0              ## ... at the start
	var inside := 0
	var again := 0             ## of those inside, printed again
	var due: Array[float] = [] ## when the next ones are printed
	var rest := 2.0            ## s until it may send a scout
	var column: Array[Ant] = []## who is about to come out
	var gap := 0.0
	var face := Vector3.FORWARD
	var fallen := false
	var lamps: MultiMesh
	var text: Label3D
	var nozzle: Node3D
	var glow: OmniLight3D

	## Where they come out onto the floor.
	func door() -> Vector3:
		return global_position + face * (WIDE + 0.7)

	func top() -> Vector3:
		return global_position + Vector3.UP * TALL

class Ant:
	extends RefCounted
	var robot: EnemyBase
	var nest: Nest
	var does := Does.SCOUT
	var path := PackedVector3Array() ## walked first, whatever it does
	var leg := 0
	var trail: AntTrail = null
	var way := -1.0            ## m along the trail, or round the ring
	var ring: AntTrail.Ring = null
	var t := 0.0               ## s it has been doing this
	var tired := TIRED
	var haste := 1.0
	var lane := 0.0            ## m beside the line
	var again := false
	var line := PackedVector3Array() ## what a scout lays on its way home
	var flag: Label3D

## The marks on the floor: one draw, whatever lies there.
class Marks:
	extends MultiMeshInstance3D
	const MOST := 1600
	var _next := 0
	var _mat: ShaderMaterial

	func _init() -> void:
		var q := PlaneMesh.new()
		q.size = Vector2(0.62, 0.62)
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://shaders/ant_trail.gdshader")
		_mat.set_shader_parameter("life", AntTrail.LIFE)
		q.material = _mat
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_custom_data = true
		multimesh.mesh = q
		multimesh.instance_count = MOST
		for i in MOST:
			multimesh.set_instance_custom_data(i, Color(0, -1, 0))
		custom_aabb = AABB(Vector3(-200, -20, -200), Vector3(400, 60, 400))
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	func put(at: Vector3, dir: Vector3, up: Vector3, kind: int, way: float, now: float) -> int:
		var i := _next
		_next = (_next + 1) % MOST
		var z := -(dir - up * dir.dot(up))
		z = z.normalized() if z.length() > 0.01 else Vector3.BACK
		multimesh.set_instance_transform(i, Transform3D(Basis(up.cross(z), up, z), at + up * 0.035))
		multimesh.set_instance_custom_data(i, Color(now, kind, way))
		return i

	func turn(tags: PackedInt32Array, kind: int, now: float) -> void:
		for i in tags:
			if i >= 0:
				var c := multimesh.get_instance_custom_data(i)
				if c.g >= 0.0:
					multimesh.set_instance_custom_data(i, Color(now, kind, c.b))

	func at_time(now: float) -> void:
		_mat.set_shader_parameter("clock", now)

var nests_at: Array = []   ## Vector3, on the floor
var brood := BROOD
var task := ""             ## counts the nests that have fallen
var exact := false         ## as many ants as `brood` says, whatever the difficulty (probes)

var nests: Array[Nest] = []
var ants: Array[Ant] = []
var trails := {}           ## a player's instance id -> AntTrail
var now := 0.0
var printed := 0
var most_round := 0        ## the most there have been in one ring
var done := false
var cost_us := 0.0         ## of the last tick

var _players: Array[Node3D] = []
var debugger: EnemyBase = null
var _bug_t := 0.0          ## s until there is one, or over a ring until that is open
var _bug_ring: AntTrail.Ring = null
var _bug_path := PackedVector3Array()
var _bug_text: Label3D
var _stock: Array[EnemyBase] = [] ## in a nest: phased out, whichever nest it is
var _of := {}              ## a robot's instance id -> Ant
var _marks: Marks
var _gold: Array = []      ## [ring, its marks]
var _scan := 0.0
var _us := 0.0
var _speed := 1.0
var _scene: PackedScene

func _ready() -> void:
	add_to_group("ant_colony")
	var cfg: Dictionary = GameState.difficulty_config()
	_speed = float(cfg["speed_mult"])
	if not exact:
		brood = maxi(3, roundi(brood * float(cfg["enemy_count_mult"])))
	_scene = LevelBuilder.enemy_scene(KIND)
	_marks = Marks.new()
	add_child(_marks)
	for i in nests_at.size():
		_build(i, nests_at[i])
		for k in brood:
			_make()

# ---------- the clock of it ----------

func _physics_process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	now += delta
	_players = GameState.living_players()
	_marks.at_time(now)
	if not done:
		_feet()
	for n in nests:
		_tick_nest(n, delta)
	_send_debugger(delta)
	_scan -= delta
	if _scan <= 0.0:
		_scan = SCAN
		_look_round()
	cost_us = _us + float(Time.get_ticks_usec() - t0)
	_us = 0.0

func _feet() -> void:
	for p in _players:
		var id := p.get_instance_id()
		if not trails.has(id):
			trails[id] = AntTrail.new()
		var hit := _floor(p.global_position, 0.4, 0.45)
		if hit.is_empty():
			continue
		var t: AntTrail = trails[id]
		var n := t.pts.size()
		var ring := t.lay(hit["position"], now)
		if t.pts.size() == n:
			continue
		var dir := t.pts[n] - t.pts[n - 1] if t.cut[n] == 0 else -p.global_basis.z
		t.tag[n] = _marks.put(t.pts[n], dir, hit["normal"], 0, t.way[n], now)
		if ring != null:
			_close(t, ring)

func _close(t: AntTrail, ring: AntTrail.Ring) -> void:
	var tags := t.tags(ring.from, ring.to)
	_marks.turn(tags, 2, now)
	_gold.append([ring, tags])
	AudioBus.play_synth_at("ring_closed", ring.centre + Vector3.UP, 2.0, 1.0)
	ring_closed.emit(ring)

func _floor(at: Vector3, up := 1.0, down := 2.5) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(at + Vector3.UP * up, at + Vector3.DOWN * down, 1))

## Now and then: what is wiped, who has been let go, who has lost it.
func _look_round() -> void:
	var zones := get_tree().get_nodes_in_group("jam_zone")
	for t: AntTrail in trails.values():
		for z: JamZone in zones:
			_marks.turn(t.wipe(z.global_position, z.radius), 3, now)
		t.age(now)
	for i in range(_gold.size() - 1, -1, -1):
		if not _alive(_gold[i][0]):
			_marks.turn(_gold[i][1], 3, now)
			_gold.remove_at(i)
	for a: Ant in ants.duplicate():
		if not is_instance_valid(a.robot):
			_lose(a)
			continue
		var e := a.robot
		if a.does == Does.BACK:
			continue
		if e.hijacked or e.rogue:
			_lose(a)
			continue
		for z: JamZone in zones:
			if e.global_position.distance_to(z.global_position) < z.radius and a.does != Does.HOME and a.does != Does.BITE:
				_now(a, Does.LOST)
		match a.does:
			Does.BITE: _watch(a)
			Does.SCOUT: _sniff(a)
			Does.LOST: _cast(a)
	_file_up()

func _alive(ring: AntTrail.Ring) -> bool:
	return not ring.broken and trails.values().any(func(t: AntTrail) -> bool: return t.rings.has(ring))

# ---------- a nest ----------

func _tick_nest(n: Nest, delta: float) -> void:
	if n.fallen:
		return
	for i in range(n.due.size() - 1, -1, -1):
		if now >= n.due[i]:
			n.due.remove_at(i)
			n.inside += 1
			n.again += 1
			printed += 1
			_make()
			AudioBus.play_synth_at("ant_print", n.top(), -4.0, randf_range(0.9, 1.1))
			GameState.teach_once("ant_print", tr(TEACH_PRINT))
	n.nozzle.position.x = sin(now * 9.0) * 0.32 if not n.due.is_empty() else move_toward(n.nozzle.position.x, 0.0, delta)
	n.gap -= delta
	if not n.column.is_empty() and n.gap <= 0.0:
		n.gap = EVERY
		_out(n.column.pop_front())
	if done or NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) == 0:
		return
	var scouts := 0
	for a in ants:
		if a.nest == n and a.does in [Does.SCOUT, Does.REPORT]:
			scouts += 1
	n.rest -= delta
	if n.rest <= 0.0 and n.inside > 0 and n.column.is_empty() and scouts < _scouts():
		n.rest = REST
		var a := _take(n)
		a.path = PackedVector3Array([n.door()])
		_out(a)

## One at first, one more for every nest that is gone.
func _scouts() -> int:
	return 1 + nests.filter(func(n: Nest) -> bool: return n.fallen).size()

func _take(n: Nest) -> Ant:
	var a := Ant.new()
	a.nest = n
	a.again = n.again > 0
	n.inside -= 1
	n.again = maxi(0, n.again - 1)
	a.lane = randf_range(-0.28, 0.28)
	a.tired = TIRED * randf_range(0.85, 1.2)
	return a

func _out(a: Ant) -> void:
	if a.robot == null:
		if _stock.is_empty():
			_make()
		var e: EnemyBase = _stock.pop_back()
		e.global_position = a.nest.top()
		e.phase_in()
		e.driver = self
		e.score_value = PAY_AGAIN if a.again else PAY
		e.drop_chance = 0.0 if a.again else DROPS
		a.robot = e
		a.flag = e.get_node("Flag")
		_of[e.get_instance_id()] = a
		ants.append(a)
	_say(a)

## Robots nobody can see yet, made while the level loads: one takes 5 ms.
func _make() -> void:
	var e := _scene.instantiate() as EnemyBase
	e.driver = self
	add_child(e)
	e.add_to_group("no_bounty") # it may be back in its nest before anybody has claimed it
	var flag := Label3D.new()
	flag.name = "Flag"
	flag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	flag.font_size = 120
	flag.outline_size = 30
	flag.pixel_size = 0.006
	flag.position.y = 1.0
	flag.visible = false
	e.add_child(flag)
	var id := e.get_instance_id()
	e.hp.died.connect(func(_by: Node) -> void:
		if _of.has(id):
			_shot(_of[id]))
	e.phase_out()
	_stock.append(e)

## Home, up the hill and in.
func _in(a: Ant) -> void:
	a.nest.inside += 1
	a.nest.again += 1 if a.again else 0
	var e := a.robot
	_drop(a)
	e.hp.current_health = e.hp.max_health
	e.velocity = Vector3.ZERO
	e.phase_out()
	_stock.append(e)

func _drop(a: Ant) -> void:
	_leave_ring(a)
	ants.erase(a)
	if is_instance_valid(a.robot):
		_of.erase(a.robot.get_instance_id())

## Shot, or gone some other way: the nest prints another.
func _shot(a: Ant) -> void:
	if not ants.has(a):
		return
	_drop(a)
	if a.does != Does.BACK:
		a.nest.due.append(now + PRINT)

func _lose(a: Ant) -> void:
	var e = a.robot
	_shot(a)
	if is_instance_valid(e):
		e.driver = null
		a.flag.visible = false

func _raid(a: Ant) -> void:
	var n := a.nest
	var way_out := a.line.duplicate()
	way_out.reverse()
	way_out.insert(0, n.door())
	var how_many := n.inside
	for i in how_many:
		var b := _take(n)
		b.does = Does.TRAIL
		b.trail = a.trail
		b.way = a.way
		b.path = way_out.duplicate()
		n.column.append(b)
	n.rest = AFTER_RAID
	a.path = way_out
	a.leg = 0
	a.line = PackedVector3Array()
	_now(a, Does.TRAIL)
	AudioBus.play_synth_at("ant_raid", n.top(), 3.0, 1.0)
	GameState.teach_once("ant_ring", tr(TEACH_RING))
	raided.emit(n, how_many)

func _fall(n: Nest) -> void:
	n.fallen = true
	n.collision_layer = 0
	n.remove_from_group("objective")
	n.text.visible = false
	n.glow.visible = false
	AudioBus.play_synth_at("nest_falls", n.global_position + Vector3.UP, 4.0, 1.0)
	var blast := Node3D.new()
	blast.position = n.position + Vector3.UP * 0.5
	add_child(blast)
	ExplosionFX.detonate(blast, 2.0, AMBER)
	get_tree().create_timer(4.0, false).timeout.connect(blast.queue_free)
	var tw := n.create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector3(1.25, 0.12, 1.25), 1.1).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var gone := nests.filter(func(x: Nest) -> bool: return x.fallen).size()
	if task != "":
		GameState.set_task_progress(task, gone)
	fell.emit(n)
	if gone == nests.size():
		done = true
		for t: AntTrail in trails.values():
			_marks.turn(t.tags(-1.0, INF), 3, now)

# ---------- an ant ----------

func _now(a: Ant, does: Does) -> void:
	if a.does == Does.ROUND and does != Does.ROUND:
		_leave_ring(a)
	a.does = does
	a.t = 0.0
	_say(a)

func _say(a: Ant) -> void:
	if a.flag == null:
		return
	a.flag.visible = a.does in [Does.REPORT, Does.LOST]
	a.flag.text = "!" if a.does == Does.REPORT else "?"
	a.flag.modulate = AMBER if a.does == Does.REPORT else Color(0.7, 0.85, 1.0)

func _leave_ring(a: Ant) -> void:
	if a.ring != null:
		a.ring.ants -= 1
		a.way = a.ring.to # what comes after it is what it smells next
		a.ring = null

## EnemyBase calls this instead of the robot's own mind (EnemyBase.driver).
func drive(e: EnemyBase, delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if e == debugger:
		_debug(delta)
		return
	var a: Ant = _of.get(e.get_instance_id())
	if a == null:
		e.driver = null
		return
	a.t += delta
	match a.does:
		Does.SCOUT: _scout(a, delta)
		Does.REPORT: _report(a, delta)
		Does.TRAIL: _follow(a, delta)
		Does.ROUND: _round(a, delta)
		Does.LOST:
			e.velocity = Vector3.ZERO
			e.rotation.y += delta * 5.0 * (1.0 if a.lane > 0.0 else -1.0)
		Does.HOME:
			if _walk(a, RUN * _speed, delta):
				_in(a)
		Does.BACK:
			e.velocity = Vector3.ZERO
			if a.t > ON_ITS_BACK:
				e.hp.apply_damage(99999.0, null)
	if (a.does in [Does.SCOUT, Does.TRAIL, Does.HOME] or a.does == Does.LOST and a.t > LOOK) and is_instance_valid(e) and not e.is_queued_for_deletion():
		_bite(a)
	if is_instance_valid(e):
		e._update_hit_react(delta)
	_us += float(Time.get_ticks_usec() - t0)

## On along its path. True at the end of it.
func _walk(a: Ant, speed: float, delta: float) -> bool:
	var left := speed * delta
	var at := a.robot.global_position
	var dir := Vector3.ZERO
	while a.leg < a.path.size():
		var off := a.path[a.leg] - at
		off.y = 0.0
		var d := off.length()
		if d > left:
			dir = off / d
			at += dir * left
			break
		left -= d
		at += off
		a.leg += 1
	_put(a, at, dir, speed, delta)
	return a.leg >= a.path.size()

func _put(a: Ant, at: Vector3, dir: Vector3, speed: float, delta: float) -> void:
	var hit := _floor(at)
	if not hit.is_empty():
		at.y = (hit["position"] as Vector3).y
	a.robot.global_position = at
	a.robot.velocity = dir * speed
	a.robot._face_dir(dir, delta)

func _path_to(from: Vector3, to: Vector3) -> PackedVector3Array:
	return NavigationServer3D.map_get_path(get_world_3d().navigation_map, from, to, true)

func _go(a: Ant, to: Vector3) -> void:
	a.path = _path_to(a.robot.global_position, to)
	a.leg = 0

func _scout(a: Ant, delta: float) -> void:
	if not _walk(a, STROLL * _speed, delta):
		return
	if a.t > OUTING:
		_home(a)
		return
	# Towards whoever is there, but it does not know where that is.
	var n := a.nest
	var p := GameState.nearest_player(n.global_position)
	var to := p.global_position - n.global_position if p != null else n.face
	var turn := atan2(to.z, to.x) + randf_range(-1.1, 1.1)
	var at := n.global_position + Vector3(cos(turn), 0, sin(turn)) * randf_range(7.0, 15.0)
	_go(a, NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, at))

func _sniff(a: Ant) -> void:
	if a.leg == 0:
		return # still on the hill
	for t: AntTrail in trails.values():
		var w := t.nearest(a.robot.global_position, SMELL, now)
		if w < 0.0:
			continue
		a.trail = t
		a.way = w
		a.line = PackedVector3Array([t.place(w)["at"]])
		_go(a, a.nest.door())
		a.path.append(a.nest.top())
		_now(a, Does.REPORT)
		AudioBus.play_synth_at("ant_found", a.robot.global_position, 0.0, 1.0)
		GameState.teach_once("ant_scout", tr(TEACH_SCOUT))
		a.robot._think("scent")
		found.emit(a.nest)
		return

func _report(a: Ant, delta: float) -> void:
	var there := _walk(a, RUN * _speed, delta)
	var at := a.robot.global_position
	var last := a.line[-1]
	if a.leg < a.path.size() - 1 and at.distance_to(last) > AntTrail.STEP * 1.5:
		_marks.put(at, last - at, Vector3.UP, 1, 0.0, now)
		a.line.append(at)
	if there:
		_raid(a)

func _follow(a: Ant, delta: float) -> void:
	if a.leg < a.path.size():
		_walk(a, RUN * _speed, delta)
		return
	var ring := a.trail.ring_at(a.way)
	if ring != null:
		a.ring = ring
		ring.ants += 1
		a.way -= ring.from
		_now(a, Does.ROUND)
		return
	var p := a.trail.place(a.way)
	if not p["ok"]:
		_now(a, Does.LOST)
		return
	a.way += RUN * _speed * delta
	_glue(a, p, RUN * _speed, delta)

## Onto the line, from wherever a throw or an EMP has left it.
func _glue(a: Ant, p: Dictionary, speed: float, delta: float) -> void:
	var dir: Vector3 = p["dir"]
	var to: Vector3 = p["at"] + Vector3(-dir.z, 0, dir.x) * a.lane
	var at := a.robot.global_position
	var flat := Vector3(to.x - at.x, 0, to.z - at.z)
	at.y = to.y if absf(to.y - at.y) < 0.6 else at.y
	_put(a, at + flat.limit_length(speed * 2.0 * delta), dir, speed, delta)

func _round(a: Ant, delta: float) -> void:
	if a.ring.broken:
		_now(a, Does.LOST)
		return
	if a.t > a.tired:
		_drop_over(a)
		return
	var speed := RUN * _speed * a.haste * lerpf(1.0, 0.45, smoothstep(a.tired * 0.5, a.tired, a.t))
	a.way += speed * delta
	_glue(a, a.ring.place(a.way), speed, delta)

## Everybody follows the one ahead, and nobody walks into it.
func _file_up() -> void:
	var by := {}
	for a in ants:
		if a.does == Does.ROUND:
			by.get_or_add(a.ring, []).append(a)
	for ring: AntTrail.Ring in by:
		var walkers: Array = by[ring]
		if walkers.size() > most_round:
			if most_round < CIRCULAR and walkers.size() >= CIRCULAR:
				GameState.note_circular()
			most_round = walkers.size()
		walkers.sort_custom(func(x: Ant, y: Ant) -> bool: return fposmod(x.way, ring.length) < fposmod(y.way, ring.length))
		for i in walkers.size():
			var a: Ant = walkers[i]
			var ahead: Ant = walkers[(i + 1) % walkers.size()]
			var gap := fposmod(ahead.way - a.way, ring.length) if ahead != a else ring.length
			a.haste = 0.6 if gap < APART else 1.0
		if randf() < SCAN * 0.5:
			(walkers.pick_random() as Ant).robot._think("mill")

func _drop_over(a: Ant) -> void:
	_now(a, Does.BACK)
	var e := a.robot
	var n := a.nest
	n.brood -= 1
	_count(n)
	e.score_value = PAY_AGAIN
	e.drop_chance = 0.0
	var tw := e.create_tween().set_parallel()
	tw.tween_property(e, "rotation:z", PI * (1.0 if a.lane > 0.0 else -1.0), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(e, "position:y", e.position.y + 0.42, 0.3)
	AudioBus.play_synth_at("ant_spent", e.global_position, -2.0, randf_range(0.9, 1.15))
	GameState.note_walked(e.global_position)
	spent.emit(a)
	if n.brood <= 0:
		_fall(n)

func _bite(a: Ant) -> void:
	var at := a.robot.global_position
	var from := NOTICE_SCOUT if a.does == Does.SCOUT else NOTICE
	for p in _players:
		if not is_instance_valid(p):
			continue
		var off := p.global_position - at
		if absf(off.y) < 1.7 and off.length() < from:
			_now(a, Does.BITE)
			a.robot.velocity = Vector3.ZERO
			a.robot.driver = null
			a.robot.target = p
			a.robot.set_state(EnemyBase.State.CHASE)
			return

## It has the robot's own mind for a pounce, and then smells for where the trail goes on.
func _watch(a: Ant) -> void:
	a.t += SCAN # nobody calls drive meanwhile
	if a.t < POUNCE or not a.robot.is_on_floor():
		return
	a.robot.driver = self
	a.robot.target = null
	_now(a, Does.LOST)

func _cast(a: Ant) -> void:
	if a.t < LOOK:
		return
	if a.t > GIVE_UP or done:
		_home(a)
		return
	for t: AntTrail in trails.values():
		var w := t.nearest(a.robot.global_position, CAST, now, a.way + 0.5 if t == a.trail else -1.0)
		if w < 0.0:
			continue
		var at: Vector3 = t.place(w)["at"]
		_go(a, at)
		if a.path.is_empty() or a.path[-1].distance_to(at) > 1.2:
			continue
		a.trail = t
		a.way = w
		_now(a, Does.TRAIL)
		return

func _home(a: Ant) -> void:
	_go(a, a.nest.door())
	a.path.append(a.nest.top())
	_now(a, Does.HOME)

# ---------- the debugger ----------

func _send_debugger(delta: float) -> void:
	if is_instance_valid(debugger) and debugger.hp.is_alive():
		if debugger.hijacked or debugger.rogue:
			_bug_gone()
		return
	if debugger != null:
		_bug_gone()
	if done or _scouts() < 2:
		return
	_bug_t -= delta
	if _bug_t > 0.0 or _fullest() == null:
		return
	var from: Nest = null
	for n in nests:
		if not n.fallen and (from == null or n.global_position.distance_to(_fullest().centre) < from.global_position.distance_to(_fullest().centre)):
			from = n
	debugger = LevelBuilder.enemy_scene(BUG_KIND).instantiate() as EnemyBase
	debugger.driver = self
	debugger.call_sign = "DEBUGGER"
	debugger.position = from.position + Vector3.UP * (Nest.TALL + 1.2)
	add_child(debugger)
	_bug_text = Label3D.new()
	_bug_text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bug_text.font_size = 96
	_bug_text.outline_size = 24
	_bug_text.pixel_size = 0.005
	_bug_text.modulate = GREEN
	_bug_text.position.y = 1.15
	_bug_text.text = tr("DEBUGGER")
	debugger.add_child(_bug_text)
	_bug_ring = null
	AudioBus.play_synth_at("debugger", debugger.global_position, 2.0, 1.0)
	GameState.teach_once("ant_debugger", tr(TEACH_BUG))
	debugger._think("debug")

func _bug_gone() -> void:
	if is_instance_valid(debugger):
		debugger.driver = null
	debugger = null
	_bug_ring = null
	_bug_t = BUG_AGAIN

func _fullest() -> AntTrail.Ring:
	var best: AntTrail.Ring = null
	for t: AntTrail in trails.values():
		for r in t.rings:
			if r.ants >= BUG_FROM and (best == null or r.ants > best.ants):
				best = r
	return best

## Along the floor's own ways, so that no wall is in it, and over the ring.
func _debug(delta: float) -> void:
	var e := debugger
	if _bug_ring == null or _bug_ring.broken or _bug_ring.ants == 0:
		_bug_ring = _fullest()
		_bug_t = BREAK
		_bug_text.text = tr("DEBUGGER")
		if _bug_ring == null:
			e.velocity = Vector3.ZERO
			e.global_position.y += sin(now * 2.0) * 0.15 * delta
			return
		_bug_path = _path_to(e.global_position, _bug_ring.centre)
		_bug_path.append(_bug_ring.centre)
	var at := e.global_position
	var left := BUG_SPEED * _speed * delta
	while not _bug_path.is_empty():
		var off := _bug_path[0] - at
		off.y = 0.0
		if off.length() > left:
			at += off.normalized() * left
			e.velocity = off.normalized() * BUG_SPEED * _speed
			e._face_dir(off.normalized(), delta)
			break
		_bug_path.remove_at(0)
	at.y = move_toward(at.y, _bug_ring.centre.y + BUG_HIGH + sin(now * 2.0) * 0.12, 2.5 * delta)
	e.global_position = at
	if not _bug_path.is_empty():
		return
	e.velocity = Vector3.ZERO
	e.rotation.y += delta * 2.0
	_bug_t -= delta
	_bug_text.text = tr("BREAK IN %d") % ceili(maxf(_bug_t, 0.0))
	if _bug_t <= 0.0:
		var ring := _bug_ring
		ring.broken = true
		_bug_ring = null
		AudioBus.play_synth_at("gate_false", ring.centre + Vector3.UP, 1.0, 1.5)
		ReachRing.burst(self, ring.centre + Vector3.UP * 0.4, ring.length / TAU, GREEN, 0.5)
		debugged.emit(ring)

# ---------- what a nest looks like ----------

func _build(i: int, at: Vector3) -> void:
	var n := Nest.new()
	n.index = i
	n.size = brood
	n.brood = brood
	n.inside = brood
	n.rest = 2.0 + 1.5 * i
	n.name = "Nest%d" % (i + 1)
	n.position = at
	n.face = Vector3(-at.x, 0, -at.z).normalized() if Vector2(at.x, at.z).length() > 0.5 else Vector3.BACK
	n.collision_layer = 1
	n.collision_mask = 0
	n.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
	n.add_to_group("objective")
	var hull := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for k in 14:
		var a := TAU * k / 14.0
		pts.append(Vector3(cos(a) * Nest.WIDE, 0, sin(a) * Nest.WIDE))
		pts.append(Vector3(cos(a) * 0.55, Nest.TALL, sin(a) * 0.55))
	hull.points = pts
	var cs := CollisionShape3D.new()
	cs.shape = hull
	n.add_child(cs)
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + i
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.17, 0.13, 0.12)
	dark.metallic = 0.55
	dark.roughness = 0.5
	var layers := 6
	for k in layers: # printed one on the other, none of them quite where it should be
		var r := lerpf(Nest.WIDE, 0.62, float(k) / (layers - 1))
		var cm := CylinderMesh.new()
		cm.top_radius = r - 0.1
		cm.bottom_radius = r + 0.03
		cm.height = Nest.TALL / layers
		cm.radial_segments = 11
		cm.rings = 0
		cm.material = dark
		var mi := MeshInstance3D.new()
		mi.mesh = cm
		mi.position = Vector3(rng.randf_range(-0.07, 0.07), (k + 0.5) * Nest.TALL / layers, rng.randf_range(-0.07, 0.07))
		mi.rotation.y = rng.randf() * TAU
		n.add_child(mi)
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = AMBER * 1.6
	var mouth := CylinderMesh.new()
	mouth.top_radius = 0.4
	mouth.bottom_radius = 0.4
	mouth.height = 0.03
	mouth.radial_segments = 16
	mouth.material = hot
	var m := MeshInstance3D.new()
	m.mesh = mouth
	m.position.y = Nest.TALL + 0.01
	n.add_child(m)
	# The printer over it: two posts, a rail and a nozzle that runs while an ant is due.
	for x: float in [-0.75, 0.75]:
		n.add_child(_bar(Vector3(0.07, 1.5, 0.07), Vector3(x, Nest.TALL + 0.35, 0), dark))
	n.add_child(_bar(Vector3(1.57, 0.08, 0.08), Vector3(0, Nest.TALL + 1.1, 0), dark))
	n.nozzle = Node3D.new()
	n.nozzle.add_child(_bar(Vector3(0.2, 0.26, 0.2), Vector3(0, Nest.TALL + 0.98, 0), dark))
	n.nozzle.add_child(_bar(Vector3(0.06, 0.12, 0.06), Vector3(0, Nest.TALL + 0.8, 0), hot))
	n.add_child(n.nozzle)
	# A lamp for every ant it has.
	var lamp := SphereMesh.new()
	lamp.radius = 0.085
	lamp.height = 0.17
	lamp.radial_segments = 8
	lamp.rings = 4
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.vertex_color_use_as_albedo = true
	lamp.material = lit
	n.lamps = MultiMesh.new()
	n.lamps.transform_format = MultiMesh.TRANSFORM_3D
	n.lamps.use_colors = true
	n.lamps.mesh = lamp
	n.lamps.instance_count = brood
	for k in brood:
		var a := TAU * k / brood
		n.lamps.set_instance_transform(k, Transform3D(Basis(), Vector3(cos(a) * 1.2, Nest.TALL * 0.52, sin(a) * 1.2)))
	var lm := MultiMeshInstance3D.new()
	lm.multimesh = n.lamps
	lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(lm)
	n.glow = OmniLight3D.new()
	n.glow.light_color = AMBER
	n.glow.light_energy = 1.6
	n.glow.omni_range = 5.0
	n.glow.position.y = Nest.TALL + 0.6
	n.add_child(n.glow)
	n.text = Label3D.new()
	n.text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	n.text.font_size = 96
	n.text.outline_size = 24
	n.text.pixel_size = 0.006
	n.text.modulate = AMBER
	n.text.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	n.text.position.y = Nest.TALL + 1.35
	n.text.visibility_range_end = 45.0
	n.add_child(n.text)
	add_child(n)
	nests.append(n)
	_count(n)

static func _bar(size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = at
	return mi

func _count(n: Nest) -> void:
	for k in n.lamps.instance_count:
		n.lamps.set_instance_color(k, AMBER * 2.2 if k < n.brood else Color(0.08, 0.06, 0.06))
	n.text.text = "%s\n%s" % [tr("NEST %d") % (n.index + 1), tr("ANTS LEFT: %d") % n.brood]
