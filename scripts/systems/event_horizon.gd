class_name EventHorizon
# @lat: [[level-system#The Hole in the Yard]]
extends Node3D
## A singularity over the middle of a level (def key `event_horizon`, level `titan`).
##
## Three rules, for everybody. It BENDS: shots and rounds go round it the way the light does,
## so what is seen through the lens is what a shot hits (LightBend, the lens shader). It SLOWS:
## near it robots walk and shoot at less than half their pace, and rounds hang in the air.
## And it FEEDS: every EVERY seconds with somebody near it draws breath, and then pulls at
## everything inside its ring. A player outruns it or crouches; a robot walks against it as
## well as it can. Between meals it takes only what has no hold on the floor: what was thrown,
## stunned or staggered. Whatever falls in is gone, and it grows by that.
##
## A boss near it cannot fold space (EnemyTitan asks `holds`) and takes half as much again.
## One that goes over the edge is spat out on the far side, short of an eighth of its health.
##
## It swells while the task `swells` runs and collapses when the task `dies` is done.
## tests/event_horizon_probe.

signal fed(who: Node3D)       ## it had a robot
signal spat(who: Node3D)      ## a player or a boss came back out
signal turned(phase: int)

static var now: EventHorizon = null

enum Is { CALM, DRAWING, FEEDING, GONE }

const LENS := preload("res://shaders/singularity.gdshader")
const FLOOR := preload("res://shaders/singularity_floor.gdshader")
const BLAST := preload("res://scenes/fx/grenade_explosion.tscn")

const HIGH := 3.1                  ## m over the floor
const HOLE := Vector2(1.6, 2.9)    ## m of black: new, and as large as it gets
const REACH := Vector2(12.0, 20.0) ## m of floor it pulls at
const RIM := 4.0                   ## black holes across, from the middle to where nothing bends
const EVERY := 20.0                ## s between meals
const DRAW := 2.4
const FEED := 4.5
const PULL := 7.5                  ## m/s at the edge on what stands (a player walks 5.5, sprints 9)
const LOOSE := 6.5                 ## ... on what does not, at any time
const HEAVY := 0.35                ## a boss' share of it
const BOSS := 1000                 ## score_value from which it is one
const COMPANY := 24.0              ## m outside its ring somebody has to be for it to feed
const SLOW := 0.4                  ## a robot's pace at the edge
const FALL := 0.8                  ## s from the edge to the middle
const BITE := 35.0                 ## what it costs a player
const THROW := Vector2(13.0, 9.0)  ## m/s out and up
const STRIPPED := 1.5
const GULP := 0.125                ## of a boss' health
const MEAL := 0.05                 ## it grows by this per robot, up to FAT
const FAT := 0.5
const SWELL := 0.5                 ## ... and by this over the task it swells with
const SPARE := 2.0
const BLOW := 140.0                ## the end of it, to robots inside the ring
const WARM := Color(1.0, 0.5, 0.18)
const COLD := Color(0.62, 0.5, 1.0)
const TEACH := "SINGULARITY: it pulls in what is thrown, stunned or staggered near it. When the ring glows it feeds on everybody: sprint out, or crouch and hold on. Your shots bend round it: aim at what you see."

var swells := "survive"
var dies := "anchor"

var phase: int = Is.CALM
var eaten := 0                     ## robots
var mass := 0.0                    ## 0 to 1

var _left := EVERY * 0.5
var _size := 0.0                   ## 0 to 1, how far it has opened
var _falling := {}                 ## robot -> [age, bearing, how far off, height, who is paid, process mode]
var _paced := {}
var _spare := {}
var _bits: Array = []
var _look := 0.0
var _feed := 0.0                   ## what is drawn of it, 0 to 1
var _told := 0
var _lens: MeshInstance3D
var _glass: ShaderMaterial
var _ring: MeshInstance3D
var _streaks: ShaderMaterial
var _lamp: OmniLight3D
var _rocks: MultiMeshInstance3D
var _orbits: Array = []
var _voice: AudioStreamPlayer3D

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null
		LightBend.shut()

func _ready() -> void:
	position.y += HIGH
	_glass = ShaderMaterial.new()
	_glass.shader = LENS
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 32
	ball.rings = 16
	_lens = _part(ball, _glass)
	_lens.name = "Lens"
	_glass.set_shader_parameter("floor_y", global_position.y - HIGH)
	_glass.set_shader_parameter("axis", Vector3(0.16, 1.0, 0.1).normalized())
	var low := GraphicsSettings.is_low()
	_glass.set_shader_parameter("steps", 24 if low else 34)
	_glass.set_shader_parameter("looks", 4 if low else 9)
	_streaks = ShaderMaterial.new()
	_streaks.shader = FLOOR
	_streaks.set_shader_parameter("tint", WARM)
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	_ring = _part(plane, _streaks)
	_ring.name = "Ring"
	_ring.position.y = 0.05 - HIGH
	_lamp = OmniLight3D.new()
	_lamp.light_color = WARM
	_lamp.shadow_enabled = false
	add_child(_lamp)
	_make_rocks()
	# Robots walk round it: no body of it is in anybody's way, but the navmesh leaves it out.
	var body := StaticBody3D.new()
	body.add_to_group("nav_solid")
	body.collision_layer = 0
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new()
	c.radius = HOLE.y + 1.6
	c.height = 2.0
	cs.shape = c
	body.add_child(cs)
	body.position.y = 1.0 - HIGH
	add_child(body)
	_lens.visible = false # until the level's reflection probes have taken their picture
	_measure()

func _part(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(m)
	return m

func hole() -> float:
	return lerpf(HOLE.x, HOLE.y, mass) * _size

func reach() -> float:
	return lerpf(REACH.x, REACH.y, mass) * _size

## Whether it has a hold on somebody there.
func holds(who: Node3D) -> bool:
	return phase != Is.GONE and flat(who.global_position) < reach()

## How far off `at` is over the floor.
func flat(at: Vector3) -> float:
	return Vector2(at.x - global_position.x, at.z - global_position.z).length()

## Its grip at `d` metres: 1 at the edge, 0 at the ring.
func grip(d: float) -> float:
	return pow(clampf(1.0 - (d - hole()) / maxf(0.1, reach() - hole()), 0.0, 1.0), 0.7)

# ---------- what it does ----------

func _physics_process(delta: float) -> void:
	if GameState.current_state != GameState.State.PLAYING:
		return
	if phase != Is.GONE:
		_size = move_toward(_size, 1.0, delta / 1.5)
		mass = clampf(minf(FAT, MEAL * eaten) + SWELL * _swelling(), 0.0, 1.0)
		if dies != "" and GameState.has_task(dies) and GameState.is_task_done(dies):
			collapse()
	_measure()
	_fall_in(delta)
	if phase == Is.GONE:
		return
	_eat_on_time(delta)
	_pull_players(delta)
	_pull_robots(delta)
	_pull_bits(delta)

func _measure() -> void:
	LightBend.open(global_position, hole(), hole() * RIM)

## How far the task it swells with has come, 0 to 1.
func _swelling() -> float:
	for t in GameState.level_tasks:
		if t["id"] == swells:
			return 1.0 if t["done"] else clampf(float(t["progress"]) / maxf(0.1, float(t["goal"])), 0.0, 1.0)
	return 0.0

func _eat_on_time(delta: float) -> void:
	if phase == Is.CALM and not _company():
		return
	_left -= delta
	if _left > 0.0:
		return
	match phase:
		Is.CALM:
			_go(Is.DRAWING, DRAW)
			_play("hole_draw", 2.0)
			if _told < 2:
				_told += 1
				GameState.skirmish_event.emit(tr("THE SINGULARITY FEEDS"), tr("Out of the ring, or crouch and hold on."))
			GameState.teach_once("event_horizon", tr(TEACH))
		Is.DRAWING:
			_go(Is.FEEDING, FEED)
			_play("hole_feed", 4.0)
		Is.FEEDING:
			_go(Is.CALM, EVERY)

func _go(to: int, secs: float) -> void:
	phase = to
	_left = secs
	turned.emit(to)

func _company() -> bool:
	return GameState.players().any(func(p: Node3D) -> bool: return flat(p.global_position) < reach() + COMPANY)

## Toward it over the floor.
func _way(from: Vector3) -> Vector3:
	var to := global_position - from
	to.y = 0.0
	return to.normalized() if to.length() > 0.05 else Vector3.ZERO

func _over_edge(at: Vector3) -> bool:
	return flat(at) < hole() + 0.5 and at.y > global_position.y - HIGH - 1.0 and at.y < global_position.y + hole() + 0.6

func _pull_players(delta: float) -> void:
	for p in GameState.players():
		var hp := p.get_node_or_null("Damageable") as Damageable
		if hp == null or not hp.is_alive():
			continue
		_spare[p] = maxf(0.0, float(_spare.get(p, 0.0)) - delta)
		if _over_edge(p.global_position):
			if _spare[p] <= 0.0:
				_spit_out(p, hp)
		elif phase == Is.FEEDING and "wind_velocity" in p:
			p.set("wind_velocity", (p.get("wind_velocity") as Vector3) + _way(p.global_position) * PULL * grip(flat(p.global_position)))

## Not even a black hole keeps a player.
func _spit_out(p: Node3D, hp: Damageable) -> void:
	_spare[p] = SPARE
	var out := -_way(p.global_position)
	if out == Vector3.ZERO:
		out = Vector3.FORWARD
	hp.apply_damage(BITE, self)
	if p.has_method("launch"):
		p.call("launch", out * THROW.x + Vector3.UP * THROW.y, 0.7)
	if p.has_method("shake"):
		p.call("shake", 1.0)
	_play("hole_eat", 2.0, 0.8)
	GameState.skirmish_event.emit(tr("SPAT OUT"), tr("It did not like you."))
	spat.emit(p)

func _pull_robots(delta: float) -> void:
	var far := reach()
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD or _falling.has(e) or e.ice != null or not e.visible:
			continue
		var d := flat(e.global_position)
		var big := e.score_value >= BOSS
		if d >= far:
			_let_go(e)
			continue
		_paced[e] = true
		e.pace = lerpf(SLOW, 1.0, smoothstep(hole(), far, d))
		if big:
			if e.hp.soak == 1.0:
				e.hp.soak = STRIPPED
				GameState.skirmish_event.emit(tr("%s IS IN THE WELL") % tr(_name_of(e)),
					tr("It cannot fold space this close, and its armour comes off in strips."))
		if _over_edge(e.global_position + Vector3.UP * 0.5):
			if big:
				_gulp(e)
			else:
				_take(e)
			continue
		var speed := 0.0
		if loose(e):
			speed = LOOSE
		if phase == Is.FEEDING:
			speed = maxf(speed, PULL)
		if speed <= 0.0:
			continue
		var step := _way(e.global_position) * speed * grip(d) * (HEAVY if big else 1.0) * delta
		if e.is_launched() or "hover_height" in e:
			step.y = clampf(global_position.y - 1.0 - e.global_position.y, -1.0, 1.0) * speed * 0.4 * grip(d) * delta
		e.move_and_collide(step)

## No hold on the floor.
static func loose(e: EnemyBase) -> bool:
	return e.is_launched() or e.stun_share() > 0.0 and not e.is_hardened() or e.state == EnemyBase.State.STAGGER

func _let_go(e: EnemyBase) -> void:
	if not _paced.has(e):
		return
	_paced.erase(e)
	e.pace = 1.0
	if e.score_value >= BOSS:
		e.hp.soak = 1.0

static func _name_of(e: EnemyBase) -> String:
	return String(e.get("boss_name")) if e.get("boss_name") else "THE BOSS"

## A robot goes over the edge: from here on it is the hole's.
func _take(e: EnemyBase) -> void:
	var at := e.global_position
	# Whoever threw it, stunned it or hurt it is paid.
	var who: Node3D = null
	if loose(e) or e.was_thrown() or e.hp.current_health < e.hp.max_health:
		who = _nearest_player(at)
	e._drop_moves()
	e.end_hit_flash()
	_falling[e] = [0.0, atan2(at.z - global_position.z, at.x - global_position.x), maxf(0.3, flat(at)), at.y, who, e.process_mode]
	e.hp.invulnerable = true
	e.process_mode = Node.PROCESS_MODE_DISABLED
	_play("hole_eat", 1.0, randf_range(0.9, 1.15))

## Round and round, longer and thinner, and gone.
func _fall_in(delta: float) -> void:
	for e in _falling.keys():
		if not is_instance_valid(e) or e.is_queued_for_deletion():
			_falling.erase(e)
			continue
		var f: Array = _falling[e]
		f[0] += delta / FALL
		var k: float = minf(1.0, f[0])
		f[1] += delta * lerpf(3.0, 15.0, k)
		var off: float = f[2] * (1.0 - k * k)
		var at := global_position + Vector3(cos(f[1]) * off, 0.0, sin(f[1]) * off)
		at.y = lerpf(f[3], global_position.y - 0.4, smoothstep(0.0, 1.0, k))
		e.global_position = at
		var model := e.get_node_or_null("Model") as Node3D
		if off > 0.15:
			e.look_at(Vector3(global_position.x, at.y, global_position.z), Vector3.UP)
		if model:
			var thin := lerpf(1.0, 0.12, k)
			model.scale = Vector3(thin, thin, 1.0 + 2.4 * sin(PI * minf(1.0, k * 1.15)) * (1.0 - k * 0.5))
		if k >= 1.0:
			_falling.erase(e)
			_finish(e, f[4], f[5])

func _finish(e: EnemyBase, who, mode: int) -> void:
	_paced.erase(e)
	eaten += 1
	e.process_mode = mode as Node.ProcessMode
	e.visible = false
	e.hp.invulnerable = false
	e.hp.floor_health = 0.0
	var paid: Node = who if is_instance_valid(who) else self
	var host := e.get_parent()
	var had := host.get_child_count()
	GameState.apply_secondary_damage(e.hp, e.hp.current_health + 1.0, paid, global_position, true)
	for i in range(had, host.get_child_count()):
		if host.get_child(i) is Pickup:
			_give_back(host.get_child(i) as Pickup)
	if paid != self:
		GameState.note_environmental_kill("singularity", global_position)
	_feed = 1.4
	fed.emit(e)
	if eaten == GameState.SPAGHETTI:
		GameState.spaghetti_code.emit()

## What a robot had on it comes out again: nobody could fetch it from under there.
func _give_back(p: Pickup) -> void:
	var who := _nearest_player(global_position)
	var out := -_way(who.global_position) if who else Vector3.FORWARD
	out = (out if out != Vector3.ZERO else Vector3.FORWARD).rotated(Vector3.UP, randf_range(-0.9, 0.9))
	var to := global_position + out * reach() * randf_range(0.7, 0.85)
	var under := ReachRing.floor_under(self, to)
	to.y = (under["position"] as Vector3).y if not under.is_empty() else global_position.y - HIGH
	p.global_position = global_position
	var top := global_position + Vector3.UP * 2.0
	var tw := p.create_tween()
	tw.tween_method(func(k: float) -> void:
		p.global_position = global_position.lerp(top.lerp(to, k), smoothstep(0.0, 0.5, k)) if k < 0.5 else top.lerp(to, k) + Vector3.UP * sin((k - 0.5) * TAU) * 0.6, 0.0, 1.0, 0.7)

## A boss over the edge comes out again on the far side of everybody.
func _gulp(e: EnemyBase) -> void:
	var by := _nearest_player(e.global_position)
	_let_go(e) # an eighth is an eighth
	GameState.apply_secondary_damage(e.hp, e.hp.max_health * GULP, by if by else self, global_position, true)
	var to := _far_side(by)
	if e.has_method("fold_to"):
		e.call("fold_to", to)
	else:
		e.global_position = to
	_play("hole_eat", 4.0, 0.55)
	GameState.skirmish_event.emit(tr("%s FELL INTO ITSELF") % tr(_name_of(e)), tr("It came out on the other side, with less of it."))
	spat.emit(e)

func _far_side(from: Node3D) -> Vector3:
	var out := Vector3.FORWARD
	if from:
		out = _way(from.global_position)
	if out == Vector3.ZERO:
		out = Vector3.FORWARD
	var to := global_position + out * (reach() + 5.0)
	to.y = global_position.y - HIGH
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		var on_mesh := NavigationServer3D.map_get_closest_point(map, to)
		if on_mesh.distance_to(to) < 8.0:
			to = on_mesh
	return to + Vector3.UP * 0.3

func _nearest_player(at: Vector3) -> Node3D:
	return GameState.nearest_player(at) as Node3D

## Grenades and the bits of robots: they bend, and they fall in.
func _pull_bits(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = 0.2
		_bits.clear()
		for host in [get_tree().current_scene, get_parent()]:
			if host:
				for c in host.get_children():
					if c is RigidBody3D and c not in _bits:
						_bits.append(c)
	for b in _bits:
		if not is_instance_valid(b) or b.is_queued_for_deletion() or b.freeze:
			continue
		var to: Vector3 = global_position - b.global_position
		var d := to.length()
		if d > reach():
			continue
		if d < hole() + 0.4:
			if b.is_in_group("grenade"):
				_play("hole_eat", -4.0, 1.5)
			b.queue_free()
			continue
		b.sleeping = false
		var k := grip(d) # near it stronger than the gravity, or nothing would come off the floor
		b.linear_velocity += to / d * (28.0 * k + 70.0 * k * k * k * k) * (1.7 if phase == Is.FEEDING else 1.0) * delta

## The end of it: what it holds together lets go.
func collapse() -> void:
	if phase == Is.GONE:
		return
	_go(Is.GONE, 0.0)
	for e in _paced.keys():
		if is_instance_valid(e):
			_let_go(e)
	_play("hole_draw", 6.0, 1.6)
	var tw := create_tween()
	tw.tween_property(self, "_size", 0.0, 1.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(_burst)

func _burst() -> void:
	LightBend.shut()
	_lens.visible = false
	_ring.visible = false
	_rocks.visible = false
	var floor_at := global_position - Vector3.UP * HIGH
	ReachRing.burst(self, floor_at + Vector3.UP, REACH.y, COLD, 0.9)
	var fx := BLAST.instantiate()
	get_parent().add_child(fx)
	(fx as Node3D).global_position = global_position
	_play("explosion", 8.0, 0.5)
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD or flat(e.global_position) > REACH.y:
			continue
		var out := -_way(e.global_position)
		GameState.apply_secondary_damage(e.hp, BLOW, _nearest_player(e.global_position), global_position, true)
		if e.hp.is_alive() and e.score_value < BOSS:
			e.launch(out * 9.0 + Vector3.UP * 7.0, 1.0)
	for p in GameState.players():
		if p.has_method("shake"):
			p.call("shake", 1.2)
	_lamp.light_color = COLD
	_lamp.light_energy = GraphicsSettings.flash_energy(24.0)
	var tw := create_tween()
	tw.tween_property(_lamp, "light_energy", 0.0, 1.2)
	GameState.skirmish_event.emit(tr("THE SINGULARITY IS GONE"), tr("Nothing here is bent any more."))

# ---------- what is seen ----------

func _process(delta: float) -> void:
	var want := 0.0
	match phase:
		Is.DRAWING: want = 0.45 * (1.0 - _left / DRAW)
		Is.FEEDING: want = 1.0
	_feed = move_toward(_feed, want, delta * 1.8)
	if phase == Is.GONE and not _lens.visible:
		return
	_lens.visible = _size > 0.02
	_lens.scale = Vector3.ONE * maxf(0.01, hole() * RIM)
	_glass.set_shader_parameter("hole", hole())
	_glass.set_shader_parameter("rim", hole() * RIM)
	_glass.set_shader_parameter("feed", clampf(_feed, 0.0, 1.0))
	_glass.set_shader_parameter("bright", lerpf(1.0, 1.35, _feed) * lerpf(0.7, 1.0, GraphicsSettings.flash_intensity))
	_ring.scale = Vector3(maxf(0.01, reach()), 1.0, maxf(0.01, reach()))
	_streaks.set_shader_parameter("feed", _feed)
	_streaks.set_shader_parameter("hole", hole() / maxf(0.1, reach()))
	_lamp.light_energy = lerpf(2.4, 5.5, _feed) * _size
	_lamp.omni_range = reach() * 1.1
	_turn_rocks(delta)

const ROCKS := 44

func _make_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 314
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.17
	mesh.radial_segments = 5
	mesh.rings = 2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.13, 0.13, 0.16)
	mat.roughness = 0.85
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = ROCKS
	for i in ROCKS:
		_orbits.append([rng.randf(), rng.randf() * TAU, rng.randf_range(0.5, 1.9), rng.randf_range(-0.5, 0.5),
			Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5).normalized()])
	_rocks = MultiMeshInstance3D.new()
	_rocks.name = "Rocks"
	_rocks.multimesh = mm
	_rocks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocks.custom_aabb = AABB(Vector3.ONE * -REACH.y, Vector3.ONE * REACH.y * 2.0)
	add_child(_rocks)

## Rubble on its way down: slowly at the ring, fast at the edge.
func _turn_rocks(delta: float) -> void:
	for i in ROCKS:
		var o: Array = _orbits[i]
		o[0] += delta * (0.035 + 0.16 * _feed) * (0.6 + 0.8 * float(i % 7) / 6.0)
		if o[0] >= 1.0:
			o[0] -= 1.0
		var k: float = o[0]
		var off := lerpf(reach() * 0.8, hole() * 0.6, k * k)
		o[1] += delta * 5.5 / maxf(0.8, off) * lerpf(1.0, 1.8, _feed)
		var up := lerpf(float(o[3]) * 3.4, float(o[3]) * hole(), k)
		var size: float = o[2] * smoothstep(0.0, 0.08, k) * (1.0 - smoothstep(0.92, 1.0, k)) * _size
		var spin := Basis(o[4], o[1] * 2.3).scaled(Vector3.ONE * maxf(0.001, size))
		_rocks.multimesh.set_instance_transform(i, Transform3D(spin, Vector3(cos(o[1]) * off, up, sin(o[1]) * off)))

func _play(id: String, db: float, pitch: float = 1.0) -> void:
	AudioBus.play_synth_at(id, global_position, db, pitch)
