class_name Temperature
extends Node3D
# @lat: [[level-system#Temperature]]
## A level with a temperature (def key `temperature`, level `lava_world`), and it is the one a
## language model is sampled at. 1.0 is how the forge runs. Bottles hang over the sea: a blue one
## shot open cools it, a red one heats it, and it drifts back by itself.
##
## COLD (under 0.5) it is greedy: always the likeliest thing. The sea sets into plates of basalt a
## player can walk on, and every robot does the same as every other: they fire together, once
## every 1.6 seconds, and none of them misses.
## HOT (over 1.35) it is creative: robots shoot wide, and now and then one makes something up and
## turns on the others. The sea spits.
##
## Each plate has a melting point of its own, higher toward the shore, glows before it goes, and
## takes with it whoever still stands there. (tests/temperature_probe, tests/temperature_shot)

signal burst(cold: bool, at: Vector3)
signal volley
signal dreamed(robot: EnemyBase)

const COLD := 0.5
const HOT := 1.35
const MOST := 2.0
const DRIFT := 0.035      ## a second, back to where it rests
const EASE := 1.1         ## a second, how fast it gets where a bottle sends it
const COOLS := 0.9        ## what a blue bottle takes
const HEATS := 0.7        ## what a red one gives
const FURY := 1.5         ## where it rests while the forge is furious
const REGROW := 18.0      ## s until a bottle hangs there again
const VOLLEY := 1.6       ## s between two of the robots' volleys in the cold
const HOLD := 0.01        ## s a robot waits before it asks again
const AIM_COLD := [0.4, 0.0, 0.0]   ## of their spread, by difficulty
const AIM_HOT := 2.0
const DREAM_EVERY := 3.0  ## s between two robots that make something up
const DREAM := 3.6        ## s it does; under EnemyBase.OVERLOAD_MIN_LIFE, so it never ends in a blast
const SPIT_EVERY := 0.85  ## s between two gouts at a player ...
const SPIT_FURY := 0.55   ## ... and while the forge is furious
const SPIT_AIR := 1.4     ## s a gout is in the air, and its place on the floor is lit
const SPIT_REACH := 1.9   ## m
const SPIT_HURTS := 16.0
const ICE := Color(0.55, 0.86, 1.0)

const RADIUS := 1.35      ## m, a column from its middle to a corner
const HIGH := 1.05        ## m the plates stand over the floor, under the catwalks
const LOW := 0.5          ## m, the outer row: a step up from the shore
const PER_PLATE := 34.0   ## m2
const MAX_PLATES := 320   ## the shader's array
const SPREAD := 24.0      ## m/s the cold goes out from where the bottle fell
const RISE := 0.7
const WARN := 0.9         ## s at full glow before it sinks
const SINK := 0.8
const NEAR := 0.1         ## of temperature under its melting point where a plate begins to glow

static var now: Temperature = null

enum Is { DOWN, RISING, UP, GOING, SINKING }

class Plate:
	extends RefCounted
	var state := Is.DOWN
	var t := 0.0
	var melts := 0.6
	var mid := Vector3.ZERO
	var reach := 0.0
	var cols := PackedVector3Array() ## x, top, z of each column
	var body: StaticBody3D
	var hot := 0.0

class Bottle:
	extends RefCounted
	var cold := true
	var hook: Node3D      ## the end of the arm
	var body: StaticBody3D
	var back := 0.0

class Gout:
	extends RefCounted
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var t := 0.0
	var ball: MeshInstance3D

var stations: Array = []  ## Vector3 on the floor, where a mast with two bottles stands
var gauge := Vector3.INF  ## where the thermometer stands
var fury_after: Array = [] ## the tasks after which the forge runs hot by itself ...
var fury_until := ""       ## ... until this one is done
var sky: WorldEnvironment

var value := 1.0
var goal := 1.0
var beds: Array[LavaHazard] = []
var plates: Array[Plate] = []
var bottles: Array[Bottle] = []
var gouts: Array[Gout] = []
var dreams := {}           ## robot -> s left
var fury := false

var _from := Vector3.ZERO  ## where the last blue bottle fell
var _mesh: MultiMeshInstance3D
var _rock: ShaderMaterial
var _up := PackedVector4Array()
var _clock := 0.0
var _step := 1.0 / 60.0
var _dream := 1.0
var _spit := 0.8
var _look := 0.0
var _glow := 0.0           ## the volley's flash
var _iced: Array[EnemyBase] = []
var _told_cold := false
var _told_hot := false
var _was_cold := false
var _was_hot := false
var _layer: CanvasLayer
var _bars: Array[TemperatureBar] = []
var _mercury: MeshInstance3D
var _mercury_mat: StandardMaterial3D
var _hum: Label3D
var _ambient := Color.WHITE
var _fog := Color.WHITE
var _skied := 1.0          ## the value the sky was last painted for

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _ready() -> void:
	add_to_group("temperature")
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	for at: Vector3 in stations:
		_raise_mast(at)
	if gauge.is_finite():
		_raise_gauge()
	if sky != null and sky.environment != null:
		_ambient = sky.environment.ambient_light_color
		_fog = sky.environment.fog_light_color
	if not beds.is_empty():
		_lay_plates()

func is_cold() -> bool:
	return value < COLD

func is_hot() -> bool:
	return value > HOT

func rest() -> float:
	return FURY if fury else 1.0

# ---------- what it does ----------

func _physics_process(delta: float) -> void:
	_step = delta
	goal = move_toward(goal, rest(), DRIFT * delta)
	value = move_toward(value, goal, EASE * delta)
	_run_plates(delta)
	_run_bottles(delta)
	_run_gouts(delta)
	_run_dreams(delta)
	_look -= delta
	if _look <= 0.0:
		_look = 0.25
		_see()
	if is_cold():
		var was := fposmod(_clock, VOLLEY)
		_clock += delta
		var at := fposmod(_clock, VOLLEY)
		if was < VOLLEY - 0.5 and at >= VOLLEY - 0.5 and not _iced.is_empty():
			AudioBus.play_synth_ui("volley_ready", -8.0)
		if at < was:
			_glow = 1.0
			volley.emit()
	_glow = move_toward(_glow, 0.0, delta * 3.0)

func _see() -> void:
	var was := fury
	fury = not fury_after.is_empty() and fury_after.all(func(id: String) -> bool: return GameState.is_task_done(id)) \
		and not GameState.is_task_done(fury_until)
	if fury and not was:
		goal = maxf(goal, FURY)
	for h in get_tree().get_nodes_in_group("hazard"):
		var bed := h as LavaHazard
		if bed == null or bed.water:
			continue
		bed.heat = 0.3 + 0.7 * value if value < 1.0 else 1.0 + 0.55 * (value - 1.0)
		if bed in beds:
			bed.over = LOW - 0.15 if _mesh != null and _mesh.visible else INF
		else:
			bed.crusted = value < COLD # a flood sets, and has nothing to walk on but itself
	var cold := is_cold()
	if cold != _was_cold:
		_was_cold = cold
		_clock = 0.0
		if cold and not _told_cold:
			_told_cold = true
			GameState.skirmish_event.emit(tr("TEMPERATURE 0"), tr("The sea sets: walk on it. Its robots all fire at once now, and none of them misses."))
	_ice_eyes(cold)
	var hot := is_hot()
	if hot != _was_hot:
		_was_hot = hot
		if hot and not _told_hot:
			_told_hot = true
			GameState.skirmish_event.emit(tr("TEMPERATURE 2"), tr("Its robots make things up and turn on each other. The sea spits: mind the lit floor."))

## In the cold they all look the same, and think it.
func _ice_eyes(cold: bool) -> void:
	for i in range(_iced.size() - 1, -1, -1):
		var e := _iced[i]
		if not is_instance_valid(e):
			_iced.remove_at(i)
		elif not cold:
			_tint(e, Color.TRANSPARENT)
			_iced.remove_at(i)
	if not cold:
		return
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e in _iced or e.hijacked or not e.target:
			continue
		_iced.append(e)
		_tint(e, ICE)
		e._think("greedy")

func _tint(e: EnemyBase, tint: Color) -> void:
	for m in e.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(tint)

## Asked by every robot on every tick, with what is left of its pause: in the cold its shot waits
## for the others', in the heat it may take its time. (EnemyBase._physics_process)
func cue(e: EnemyBase, left: float) -> float:
	if left > 0.0 or not (is_cold() or is_hot()):
		return left
	if is_cold():
		return 0.0 if fposmod(_clock + e.wind_up(), VOLLEY) < _step * 1.01 else HOLD
	return 0.0 if randf() < _step / 0.5 else HOLD

## How much of its spread a robot keeps.
func spread() -> float:
	if is_cold():
		return AIM_COLD[clampi(GameState.difficulty, 0, 2)]
	return AIM_HOT if is_hot() else 1.0

# ---------- robots that make things up ----------

func _run_dreams(delta: float) -> void:
	for e: Variant in dreams.keys():
		if not is_instance_valid(e):
			dreams.erase(e)
			continue
		dreams[e] -= delta
		if dreams[e] <= 0.0 or not (e as EnemyBase).hijacked:
			dreams.erase(e)
			if (e as EnemyBase).hijacked:
				(e as EnemyBase)._cleanup_hijack()
				(e as EnemyBase).state = EnemyBase.State.CHASE
	if not is_hot():
		return
	_dream -= delta
	if _dream > 0.0:
		return
	_dream = DREAM_EVERY
	var who: Array[EnemyBase] = []
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e and _may_dream(e):
			who.append(e)
	if not who.is_empty():
		_send_off(who.pick_random())

## Awake, no boss, and with somebody of its own near enough to be mistaken for a player.
func _may_dream(e: EnemyBase) -> bool:
	if e.hijacked or e.rogue or e.ice != null or e.driver != null or e.boss_class() or not e.hp.is_alive() \
			or not e.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK]:
		return false
	return get_tree().get_nodes_in_group("enemy").any(func(o: Node) -> bool:
		return o != e and o is EnemyBase and (o as EnemyBase).hp.is_alive() and (o as Node3D).global_position.distance_to(e.global_position) < 18.0)

func _send_off(e: EnemyBase) -> void:
	if e.hijack(DREAM + 0.2, null, false):
		dreams[e] = DREAM
		e._think("creative")
		dreamed.emit(e)

## A robot that was making things up has hit another (EnemyBase._hijack_zap).
func note_zap(by: EnemyBase, foe: Node3D) -> void:
	var d := foe.get_node_or_null("Damageable") as Damageable
	if dreams.has(by) and d != null and not d.is_alive():
		GameState.note_hallucinated(foe.global_position)

# ---------- the sea spits ----------

func _run_gouts(delta: float) -> void:
	for i in range(gouts.size() - 1, -1, -1):
		var g := gouts[i]
		g.t += delta
		var u := g.t / SPIT_AIR
		if u >= 1.0:
			gouts.remove_at(i)
			_land(g)
			continue
		g.ball.global_position = g.from.lerp(g.to, u) + Vector3.UP * 4.0 * 7.0 * u * (1.0 - u)
		g.ball.scale = Vector3.ONE * (0.7 + 0.3 * sin(g.t * 19.0) + 0.3 * u)
	if not is_hot() or beds.is_empty():
		return
	_spit -= delta
	if _spit > 0.0:
		return
	_spit = (SPIT_FURY if fury else SPIT_EVERY) * randf_range(0.75, 1.25)
	for p in get_tree().get_nodes_in_group("player"):
		spit_at(p as Node3D)

func spit_at(p: Node3D) -> void:
	if p == null or not p.is_inside_tree():
		return
	var v: Vector3 = p.get("velocity") if "velocity" in p else Vector3.ZERO
	var aim := p.global_position + Vector3(v.x, 0, v.z) * SPIT_AIR * randf_range(0.0, 0.8) \
		+ Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 1.8
	var q := PhysicsRayQueryParameters3D.create(aim + Vector3.UP * 3.0, aim + Vector3.DOWN * 6.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var from := _nearest_sea(p.global_position)
	if from.distance_to(p.global_position) > 26.0:
		return
	var g := Gout.new()
	g.from = from
	g.to = hit["position"]
	g.ball = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.42
	s.height = 0.84
	s.radial_segments = 12
	s.rings = 7
	g.ball.mesh = s
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.2, 0.04, 0.01)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.36, 0.06)
	m.emission_energy_multiplier = 4.0
	g.ball.material_override = m
	g.ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(g.ball)
	g.ball.global_position = from
	gouts.append(g)
	StrikeZone.disc(self, g.to, SPIT_REACH, SPIT_AIR, Color(1.0, 0.45, 0.1))
	AudioBus.play_synth_at("sea_spits", from, -3.0, randf_range(0.9, 1.15))

## The nearest point of the sea that is at least 3 m in from its shore.
func _nearest_sea(at: Vector3) -> Vector3:
	var best := Vector3.INF
	for b in beds:
		var l := b.to_local(at)
		var h := b.size * 0.5 - Vector2(3.0, 3.0)
		var p := b.to_global(Vector3(clampf(l.x, -h.x, h.x) + randf_range(-2, 2), 0.1, clampf(l.z, -h.y, h.y) + randf_range(-2, 2)))
		if p.distance_squared_to(at) < best.distance_squared_to(at) or not best.is_finite():
			best = p
	return best

func _land(g: Gout) -> void:
	g.ball.queue_free()
	_splash(g.to, Color(1.0, 0.45, 0.1), 16, 4.5)
	AudioBus.play_synth_at("lava_burn", g.to, -5.0, randf_range(0.9, 1.1))
	for n in get_tree().get_nodes_in_group("player") + get_tree().get_nodes_in_group("enemy"):
		var b := n as Node3D
		var d := b.get_node_or_null("Damageable") as Damageable if b else null
		if d == null or not d.is_alive():
			continue
		var off := b.global_position - g.to
		if Vector2(off.x, off.z).length() > SPIT_REACH + 0.3 or off.y > 1.9 or off.y < -1.2:
			continue
		d.apply_damage(SPIT_HURTS * (1.0 if b.is_in_group("player") else 3.0), self if b.is_in_group("player") else null)

func _splash(at: Vector3, col: Color, n: int, speed: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = n
	p.lifetime = 0.8
	p.direction = Vector3.UP
	p.spread = 62.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.0, 0)
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.3
	var s := SphereMesh.new()
	s.radius = 0.09
	s.height = 0.18
	s.radial_segments = 6
	s.rings = 3
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	s.material = m
	p.mesh = s
	add_child(p)
	p.global_position = at + Vector3.UP * 0.1
	p.emitting = true
	get_tree().create_timer(1.2, false).timeout.connect(p.queue_free)

# ---------- the bottles ----------

func _run_bottles(delta: float) -> void:
	for b in bottles:
		if b.back <= 0.0:
			continue
		b.back -= delta
		if b.back <= 0.0:
			_hang(b)

func _raise_mast(at: Vector3) -> void:
	var steel := BoxSet.mat(Color(0.16, 0.15, 0.15), 0.6, 0.7)
	var mast := StaticBody3D.new()
	mast.collision_layer = 1
	mast.collision_mask = 0
	mast.position = at
	add_child(mast)
	var c := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.2
	cs.height = 7.0
	c.shape = cs
	c.position.y = 3.5
	mast.add_child(c)
	_rod(mast, Vector3(0, 3.5, 0), 0.17, 7.0, steel)
	_rod(mast, Vector3(0, 0.6, 0), 0.5, 1.2, steel)
	var arm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(4.4, 0.2, 0.24)
	arm.mesh = bm
	arm.material_override = steel
	arm.position.y = 6.9
	arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mast.add_child(arm)
	mast.rotation.y = randf_range(-0.5, 0.5)
	for side in 2:
		var b := Bottle.new()
		b.cold = side == 0
		b.hook = Node3D.new()
		b.hook.position = Vector3(-1.9 if side == 0 else 1.9, 6.8, 0)
		mast.add_child(b.hook)
		bottles.append(b)
		_hang(b)

func _rod(under: Node3D, at: Vector3, r: float, h: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = m
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # over a sea that glows, nobody misses it
	under.add_child(mi)

func _hang(b: Bottle) -> void:
	b.back = 0.0
	b.body = StaticBody3D.new()
	b.body.collision_layer = 4
	b.body.collision_mask = 0
	b.body.add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD
	b.hook.add_child(b.body)
	var c := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.75 # kinder than it looks
	cs.height = 2.3
	c.shape = cs
	b.body.add_child(c)
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1.0
	b.body.add_child(hp)
	hp.died.connect(func(_who: Node) -> void: _open(b))
	var col := TemperatureBar.COLD if b.cold else TemperatureBar.HOT
	var skin := StandardMaterial3D.new()
	skin.albedo_color = col * 0.55
	skin.metallic = 0.5
	skin.roughness = 0.35
	skin.emission_enabled = true
	skin.emission = col
	skin.emission_energy_multiplier = 0.9
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.46
	cap.height = 1.8
	mi.mesh = cap
	mi.material_override = skin
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.body.add_child(mi)
	var steel := BoxSet.mat(Color(0.3, 0.3, 0.31), 0.4, 0.8)
	_rod(b.body, Vector3(0, 1.0, 0), 0.16, 0.3, steel)
	_rod(b.body, Vector3(0, 1.75, 0), 0.025, 1.4, steel)
	_rod(b.body, Vector3(0, 0.0, 0), 0.475, 0.16, steel)
	var sign_ := Label3D.new()
	sign_.text = "-" if b.cold else "+"
	sign_.font_size = 200
	sign_.pixel_size = 0.006
	sign_.outline_size = 24
	sign_.modulate = Color.WHITE
	sign_.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign_.position.y = 0.05
	sign_.no_depth_test = false
	sign_.render_priority = 1
	sign_.offset = Vector2.ZERO
	b.body.add_child(sign_)
	sign_.position = Vector3(0, -1.45, 0)
	b.body.position.y = -0.6
	var tw := b.body.create_tween()
	tw.tween_property(b.body, "position:y", -2.6, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _open(b: Bottle) -> void:
	var at := b.body.global_position
	b.body.queue_free()
	b.body = null
	b.back = REGROW
	if b.cold:
		_from = at
	goal = clampf(goal - COOLS if b.cold else goal + HEATS, 0.0, MOST)
	_splash(at, TemperatureBar.COLD if b.cold else TemperatureBar.HOT, 34, 9.0)
	AudioBus.play_synth_at("bottle_cold" if b.cold else "bottle_hot", at, 4.0)
	burst.emit(b.cold, at)

# ---------- the plates ----------

## Columns over every bed, gathered into plates round points strewn over it.
func _lay_plates() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1789
	var all: Array[Transform3D] = []
	var own: Array[Color] = []
	var hex := _hex_shape()
	for b in beds:
		var n := maxi(1, roundi(b.size.x * b.size.y / PER_PLATE))
		var seeds: Array[Vector2] = []
		var across := maxi(1, roundi(sqrt(n * b.size.x / b.size.y)))
		var along := maxi(1, roundi(float(n) / across))
		for i in across:
			for k in along:
				seeds.append(Vector2((i + 0.5 + rng.randf_range(-0.3, 0.3)) / across - 0.5, (k + 0.5 + rng.randf_range(-0.3, 0.3)) / along - 0.5) * b.size)
		var mine: Array[Plate] = []
		for s in seeds:
			var p := Plate.new()
			var edge := minf(b.size.x * 0.5 - absf(s.x), b.size.y * 0.5 - absf(s.y)) / (minf(b.size.x, b.size.y) * 0.5)
			p.melts = 0.68 - 0.22 * clampf(edge, 0.0, 1.0) + rng.randf_range(-0.03, 0.03) # the middle goes first
			mine.append(p)
		var row := 0
		var z := -b.size.y * 0.5 + 0.9
		while z <= b.size.y * 0.5 - 0.9:
			var x := -b.size.x * 0.5 + 0.9 + (RADIUS * sqrt(3.0) * 0.5 if row % 2 == 1 else 0.0)
			while x <= b.size.x * 0.5 - 0.9:
				var best := 0
				for i in seeds.size():
					if seeds[i].distance_squared_to(Vector2(x, z)) < seeds[best].distance_squared_to(Vector2(x, z)):
						best = i
				var rim := minf(b.size.x * 0.5 - absf(x), b.size.y * 0.5 - absf(z))
				var w := b.to_global(Vector3(x, 0, z))
				mine[best].cols.append(Vector3(w.x, LOW if rim < 2.2 else HIGH, w.z))
				x += RADIUS * sqrt(3.0)
			z += RADIUS * 1.5
			row += 1
		for p in mine:
			if p.cols.is_empty() or plates.size() >= MAX_PLATES:
				continue
			for c in p.cols:
				p.mid += Vector3(c.x, 0, c.z) / p.cols.size()
			for c in p.cols:
				p.reach = maxf(p.reach, Vector2(c.x - p.mid.x, c.z - p.mid.z).length() + RADIUS)
				all.append(Transform3D(Basis(Vector3.UP, b.global_rotation.y), Vector3(c.x, 0, c.z)))
				own.append(Color(plates.size(), rng.randf(), c.y + rng.randf_range(-0.035, 0.0)))
			p.body = StaticBody3D.new()
			p.body.collision_layer = 0
			p.body.collision_mask = 0
			add_child(p.body)
			p.body.global_position = p.mid
			for c in p.cols:
				var o := p.body.create_shape_owner(p.body)
				p.body.shape_owner_add_shape(o, hex[int(c.y > (LOW + HIGH) * 0.5)])
				p.body.shape_owner_set_transform(o, Transform3D(Basis.IDENTITY, Vector3(c.x, 0, c.z) - p.mid))
			plates.append(p)
	_up.resize(MAX_PLATES)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _hex_mesh()
	mm.instance_count = all.size()
	for i in all.size():
		mm.set_instance_transform(i, all[i])
		mm.set_instance_custom_data(i, own[i])
	_rock = ShaderMaterial.new()
	_rock.shader = preload("res://shaders/basalt.gdshader")
	_rock.set_shader_parameter("noise_tex", FlameMaterial.noise())
	_rock.set_shader_parameter("plate", _up)
	_mesh = MultiMeshInstance3D.new()
	_mesh.multimesh = mm
	_mesh.material_override = _rock
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.visible = false
	add_child(_mesh)

static func _corner(i: int) -> Vector2:
	return Vector2(sin(TAU * i / 6.0), cos(TAU * i / 6.0))

## The columns' colliders: a low one and a high one.
func _hex_shape() -> Array[ConvexPolygonShape3D]:
	var out: Array[ConvexPolygonShape3D] = []
	for h: float in [LOW, HIGH]:
		var pts := PackedVector3Array()
		for i in 6:
			var c := _corner(i) * RADIUS * 1.01
			pts.append(Vector3(c.x, h, c.y))
			pts.append(Vector3(c.x, h - 0.45, c.y))
		var s := ConvexPolygonShape3D.new()
		s.points = pts
		out.append(s)
	return out

func _hex_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RADIUS * 0.985
	for i in 6:
		var a := _corner(i)
		var b := _corner(i + 1)
		for v: Vector2 in [Vector2.ZERO, b, a]:
			st.set_normal(Vector3.UP)
			st.set_uv(v)
			st.set_uv2(Vector2(1, 0))
			st.add_vertex(Vector3(v.x * r, 0, v.y * r))
		var out := (a + b).normalized()
		for q: Array in [[a, 0.0], [b, 0.0], [b, -1.3], [a, 0.0], [b, -1.3], [a, -1.3]]:
			var v: Vector2 = q[0]
			st.set_normal(Vector3(out.x, 0, out.y))
			st.set_uv(v)
			st.set_uv2(Vector2.ZERO)
			st.add_vertex(Vector3(v.x * r, q[1], v.y * r))
	return st.commit()

func _run_plates(delta: float) -> void:
	if plates.is_empty():
		return
	var any := false
	for i in plates.size():
		var p := plates[i]
		match p.state:
			Is.DOWN:
				if value < p.melts - NEAR * 0.8:
					p.t += delta
					if p.t >= Vector2(p.mid.x - _from.x, p.mid.z - _from.z).length() / SPREAD:
						p.state = Is.RISING
						p.t = 0.0
						if i % 5 == 0:
							AudioBus.play_synth_at("crust_rise", p.mid, -2.0, randf_range(0.85, 1.15))
				else:
					p.t = 0.0
			Is.RISING:
				p.t += delta
				p.hot = 1.0 - p.t / RISE
				if p.t >= RISE:
					p.state = Is.UP
					_bear(p)
			Is.UP:
				p.hot = clampf(1.0 - (p.melts - value) / NEAR, 0.0, 1.0)
				if value >= p.melts:
					p.state = Is.GOING
					p.t = -randf() * 0.35
					AudioBus.play_synth_at("crust_crack", p.mid, -1.0, randf_range(0.85, 1.2))
			Is.GOING:
				p.t += delta
				p.hot = 1.0
				if p.t >= WARN:
					p.state = Is.SINKING
					p.t = 0.0
					_drop(p)
			Is.SINKING:
				p.t += delta
				if p.t >= SINK:
					p.state = Is.DOWN
					p.t = 0.0
		var up := 0.0
		match p.state:
			Is.RISING:
				up = maxf(0.01, p.t / RISE)
			Is.UP:
				up = 1.0
			Is.GOING:
				up = 1.0 - 0.05 * absf(sin(p.t * 38.0)) * clampf(p.t / WARN, 0.0, 1.0)
			Is.SINKING:
				up = 1.0 - p.t / SINK
		any = any or up > 0.0
		_up[i] = Vector4(up, p.hot, clampf(1.0 - value / COLD, 0.0, 1.0), 0.0)
	if any or _mesh.visible:
		_rock.set_shader_parameter("plate", _up)
	_mesh.visible = any

## It holds from now on; whoever stood in the sea there is carried up with it.
func _bear(p: Plate) -> void:
	p.body.collision_layer = 1
	for n in get_tree().get_nodes_in_group("player") + get_tree().get_nodes_in_group("enemy"):
		var b := n as CharacterBody3D
		if b == null:
			continue
		var top := top_at(p, b.global_position)
		if top > b.global_position.y and b.global_position.y > -1.0:
			b.global_position.y = top + 0.03
			b.velocity.y = maxf(b.velocity.y, 0.0)

## Its height under a point, or -INF beside it.
func top_at(p: Plate, at: Vector3) -> float:
	var best := -INF
	if Vector2(at.x - p.mid.x, at.z - p.mid.z).length() > p.reach:
		return best
	for c in p.cols:
		if Vector2(at.x - c.x, at.z - c.z).length() <= RADIUS * 0.95:
			best = maxf(best, c.y)
	return best

## It lets go, and a robot that stood on it is in the sea by no will of its own: it melts.
func _drop(p: Plate) -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e and e.is_on_floor() and top_at(p, e.global_position) > -INF and absf(e.global_position.y - HIGH) < 0.8:
			e._throw_grace_t = EnemyBase.THROWN_GRACE
	p.body.collision_layer = 0

## The plate under a point that would carry somebody there, or null.
func plate_at(at: Vector3) -> Plate:
	for p in plates:
		if p.state in [Is.UP, Is.GOING] and top_at(p, at) > -INF:
			return p
	return null

# ---------- how it shows ----------

func says() -> String:
	var word := tr("GREEDY") if is_cold() else (tr("CREATIVE") if is_hot() else "")
	return tr("TEMPERATURE %.1f") % value + ("  ·  " + word if word != "" else "")

func _process(_delta: float) -> void:
	_layer.visible = GameState.current_state == GameState.State.PLAYING
	var n := maxi(1, get_tree().get_nodes_in_group("player").size())
	if _bars.size() != n:
		for o in _bars:
			o.queue_free()
		_bars.clear()
		for i in n:
			var o := TemperatureBar.new()
			o.place((float(i) + 0.5) / float(n))
			_layer.add_child(o)
			_bars.append(o)
	for o in _bars:
		o.show_value(value, says(), _glow)
	if _mercury:
		var h := 0.4 + 9.0 * value / MOST
		_mercury.scale.y = h
		_mercury.position.y = 1.4 + h * 0.5
		var col := TemperatureBar.tint_of(value)
		_mercury_mat.albedo_color = col
		_mercury_mat.emission = col
		_mercury_mat.emission_energy_multiplier = 1.6 + _glow * 3.0
		_hum.text = "%.1f" % value
		_hum.modulate = col
	if sky != null and sky.environment != null and not is_equal_approx(_skied, value):
		_skied = value
		var cold := clampf((0.9 - value) / 0.6, 0.0, 1.0)
		var hot := clampf((value - 1.1) / 0.6, 0.0, 1.0)
		sky.environment.ambient_light_color = _ambient.lerp(Color(0.5, 0.72, 1.0), cold * 0.7).lerp(Color(1.0, 0.45, 0.2), hot * 0.5)
		sky.environment.fog_light_color = _fog.lerp(Color(0.12, 0.2, 0.3), cold * 0.7).lerp(Color(0.6, 0.2, 0.06), hot * 0.5)

## A thermometer as tall as a house, with the two words where they begin.
func _raise_gauge() -> void:
	var g := StaticBody3D.new()
	g.collision_layer = 1
	g.collision_mask = 0
	g.position = gauge
	add_child(g)
	var c := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.9
	cs.height = 11.4
	c.shape = cs
	c.position.y = 5.7
	g.add_child(c)
	var steel := BoxSet.mat(Color(0.14, 0.14, 0.15), 0.5, 0.7)
	_rod(g, Vector3(0, 0.7, 0), 1.3, 1.4, steel)
	_rod(g, Vector3(0, 11.2, 0), 0.85, 0.35, steel)
	_mercury_mat = StandardMaterial3D.new()
	_mercury_mat.emission_enabled = true
	_mercury = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = 1.0
	cm.radial_segments = 16
	_mercury.mesh = cm
	_mercury.material_override = _mercury_mat
	_mercury.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(_mercury)
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.7, 0.85, 0.95, 0.12)
	glass.roughness = 0.05
	glass.metallic_specular = 0.9
	_rod(g, Vector3(0, 6.2, 0), 0.78, 9.8, glass)
	for i in 5:
		var y := 1.8 + 9.0 * i / 4.0
		_rod(g, Vector3(0, y, 0), 0.82, 0.07, steel)
	for side in 2:
		var turn := Basis(Vector3.UP, PI * side)
		for q: Array in [["0.0  " + tr("GREEDY"), 1.8, TemperatureBar.COLD], ["1.0", 6.3, TemperatureBar.PLAIN], ["2.0  " + tr("CREATIVE"), 10.8, TemperatureBar.HOT]]:
			var l := _label(q[0], 110, q[2])
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			l.double_sided = false
			l.transform = Transform3D(turn, turn * Vector3(1.1, q[1], 0.0))
			g.add_child(l)
	_hum = _label("1.0", 320, TemperatureBar.PLAIN)
	_hum.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hum.position.y = 12.9
	g.add_child(_hum)

func _label(text: String, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = size / 5
	l.pixel_size = 0.005
	l.modulate = col
	return l
