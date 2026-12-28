class_name LossLandscape
# @lat: [[levels-act-5#The Loss Landscape]]
extends BoxSet
## THE LOSS LANDSCAPE (def key `descent`, level `descent`): a mountain range that is no place
## but a function (LossSurface). Its height is how wrong you are, and the way out is at the
## bottom, so a player does here what a model does in training.
##
## Hold crouch and the slope has you: the ground takes next to nothing off your speed, a turn
## keeps it, and what you have carries you up the other side. That is how one gets out of a
## local minimum. Who has stopped in one has to look for the saddle beside it, on foot.
## `carry` and `glide` have a player's legs meanwhile (Player.legs).
##
## The robots that roll here are optimizers: MOLTEN ORBs this drives (`drive`). SGD takes a
## noisy step every half second, MOMENTUM adds its steps up and cannot turn. Whoever has more
## speed when they meet wins: it hurts the other.
##
## Rings are learning rates: 3e-4 makes you faster, 1.0 throws you off the page.
## tests/descent_probe, tests/descent_playtest, tests/descent_shot.

signal left_minimum(i: int, speed: float)
signal rammed(robot: EnemyBase, speed: float)

const GRAVITY := 24.0
const SCRAPE := 0.5        ## m/s² the ground takes whatever the speed
const DRAG := 0.0045       ## and this much of its square
const PUSH := 9.0          ## m/s that legs alone get to
const SHOVE := 13.0        ## m/s²: how fast
const BRAKE := 17.0
const GRIP := 26.0         ## m/s² of a turn: the faster, the wider
const AIR := 6.0
const HOP := 8.0
const GLANCE := 0.8        ## of your speed is left when you run into something, or land on a face
const FASTEST := 48.0
const MARGIN := 0.06       ## closer to the ground than this is on it
const STALL := 3.5         ## m/s: slower than this in a minimum is stuck
const RATE := 10.0         ## m/s a 3e-4 gives
const RING := 2.6

## [s, x, m over the ground, the rate]
const RINGS: Array[Array] = [
	[40.0, -17.0, 1.6, "3e-4"], [76.0, 20.0, 1.6, "3e-4"], [90.0, -8.0, 1.6, "3e-4"],
	[118.0, -10.0, 3.4, "3e-4"], [158.0, 6.0, 1.6, "3e-4"], [184.0, -16.0, 1.6, "1.0"],
	[232.0, 10.0, 3.0, "3e-4"], [252.0, 12.0, 2.6, "3e-4"], [286.0, -14.0, 1.8, "3e-4"],
]
const SLABS: Array[Array] = [ # [s, x, turn]: cover, and something to ski round
	[70.0, -24.0, 0.3], [82.0, 6.0, -0.2], [100.0, 14.0, 0.5], [112.0, -24.0, 0.9],
	[148.0, -12.0, 0.1], [156.0, 18.0, -0.4], [168.0, -4.0, 0.2], [176.0, 22.0, 0.7],
	[186.0, 4.0, -0.3], [194.0, -22.0, 0.4], [234.0, -10.0, 0.6], [246.0, 26.0, 0.2],
	[292.0, 14.0, 0.4], [300.0, -20.0, -0.6],
]
const TEACH := "THE SLOPE IS THE SIGNAL. Hold (Ctrl) and it takes you: your speed carries you up the far side. Let go and you stand."
const TEACH_STUCK := "LOCAL MINIMUM: every way is up. Speed gets you over the wall, and beside every wall there is a saddle you can walk."
const TEACH_RAM := "Whoever is faster wins. Meet them at full speed and they come off worse."

class Skier:
	var on := false
	var ground := true
	var air := 0.0         ## s since the ground
	var kept := 0.0        ## m/s from before a dash
	var least := 99.0      ## the slowest since the start
	var stuck := 0.0

static var now: LossLandscape = null

var surface := LossSurface.new()
var best := 0.0            ## the furthest any player has come, in s
var out := [false, false]  ## the minima that are behind them
var stopped := false       ## in one of them, a player stood still
var plot: LossPlot
var wind: AudioStreamPlayer ## in the ears of who plays here, by their speed
var adam: AdamBoss         ## there once a player comes over the last rim

var _floor: StaticBody3D
var _skiers := {}          ## player's instance id -> Skier
var _balls := {}           ## robot's instance id -> {t, dir, awake, cd, kind}
var _rings: Array[Dictionary] = []
var _arrows: MultiMeshInstance3D
var _t := 0.0

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null
	for p in GameState.players():
		if p.get("legs") == self:
			p.legs = null

# ---------- the stage ----------

func build(_b: LevelBuilder, region: Node3D, _def: Dictionary) -> void:
	nav = region
	add_to_group("loss_landscape")
	add_to_group("holds_events") # no floor here is flat
	var skin := ShaderMaterial.new()
	skin.shader = preload("res://shaders/loss_surface.gdshader")
	skin.set_shader_parameter("top", LossSurface.TOP)
	skin.set_shader_parameter("ramp", _ramp())
	var mesh := surface.mesh()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = skin
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_floor = StaticBody3D.new()
	_floor.collision_layer = 1
	_floor.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	_floor.add_child(cs)
	add_child(_floor)
	var mid := LossSurface.START - LossSurface.LONG * 0.5
	for side: float in [-1.0, 1.0]: # the edge of the page
		_block(Vector3(side * (LossSurface.WIDE * 0.5 - 0.5), 60, mid), Vector3(1, 160, LossSurface.LONG))
	_block(Vector3(0, 60, LossSurface.START + 1.5), Vector3(LossSurface.WIDE, 160, 1))
	_block(Vector3(0, 60, LossSurface.START - LossSurface.LONG + 3.0), Vector3(LossSurface.WIDE, 160, 1))
	for e in SLABS:
		_slab(e[0], e[1], e[2])
	for e in RINGS:
		_ring(e)
	_signs()
	_flush()
	_field()
	_map()

## Where feet can go, for whoever asks the navmesh: a cell of 4 m wherever the slope is one a
## walker takes and no slab stands. Nobody walks up the cliff; a link leads down it.
func _map() -> void:
	const CELL := 4.0
	const STEEP := 0.92
	var nm := NavigationMesh.new()
	var at := PackedVector3Array()
	var known := {}
	for r in range(1, int(LossSurface.LONG / CELL) - 1):
		for c in range(0, int(LossSurface.WIDE / CELL)):
			var mid := Vector2(-LossSurface.WIDE * 0.5 + (c + 0.5) * CELL, (r + 0.5) * CELL) # x, s
			var free := SLABS.all(func(e: Array) -> bool: return absf(mid.x - float(e[1])) > 3.4 or absf(mid.y - float(e[0])) > 3.4)
			var poly := PackedInt32Array()
			for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var v := mid + k * CELL * 0.5
				free = free and absf(v.x) < LossSurface.WIDE * 0.5 - 1.5 and LossSurface.descent(v.x, LossSurface.START - v.y).length() < STEEP
				if not free:
					break
				if not known.has(v):
					known[v] = at.size()
					at.append(Vector3(v.x, surface.ground(v.x, LossSurface.START - v.y), LossSurface.START - v.y))
				poly.append(known[v])
			if free:
				nm.add_polygon(poly)
	nm.vertices = at
	var reg := NavigationRegion3D.new()
	reg.navigation_mesh = nm
	add_child(reg)
	for x: float in [-14.0, 0.0, 14.0]:
		var down := NavigationLink3D.new()
		down.bidirectional = false
		down.start_position = LossSurface.place(LossSurface.CLIFF.x - 4.0, x)
		down.end_position = LossSurface.place(LossSurface.CLIFF.y + 3.0, x)
		add_child(down)

## Blue at the bottom, over green, yellow, orange to red: how wrong.
static func _ramp() -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.16, 0.34, 0.56, 0.78, 1.0])
	g.colors = PackedColorArray([Color(0.25, 0.3, 1.0), Color(0.1, 0.75, 1.0), Color(0.2, 1.0, 0.55),
			Color(1.0, 0.85, 0.2), Color(1.0, 0.42, 0.12), Color(1.0, 0.12, 0.3)])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t

static func hue(y: float) -> Color:
	return _ramp().gradient.sample(clampf(y / LossSurface.TOP, 0.0, 1.0))

func _slab(s: float, x: float, turn: float) -> void:
	var at := LossSurface.place(s, x)
	var b := Basis(Vector3.UP, turn)
	_solid(at + Vector3.UP * 1.0, Vector3(4.2, 4.4, 0.8), BoxSet.mat(Color(0.05, 0.055, 0.075), 0.35, 0.6), b)
	var glow := BoxSet.mat(hue(at.y).lerp(Color.WHITE, 0.2), 0.5, 0.0, 1.6)
	for k in 5: # a matrix of weights: rows of cells, some lit
		for i in 9:
			if (k * 7 + i * 5 + int(s)) % 3 == 0:
				_draw_box(at + b * Vector3(-1.7 + i * 0.425, 0.75 + k * 0.5, 0.0), Vector3(0.26, 0.28, 0.84), glow, b)

func _ring(e: Array) -> void:
	var at := LossSurface.place(e[0], e[1], e[2])
	var hot: bool = e[3] == "1.0"
	var c := Color(1.0, 0.2, 0.15) if hot else Color(0.45, 1.0, 0.75)
	var n := Node3D.new()
	add_child(n)
	n.global_position = at
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = RING - 0.16
	tm.outer_radius = RING
	mi.mesh = tm
	mi.material_override = BoxSet.mat(c, 0.4, 0.0, 2.6)
	mi.rotation.x = PI * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	n.add_child(_text(String(e[3]), 110, c, Vector3(0, RING + 0.7, 0)))
	_rings.append({"at": at, "node": n, "rate": e[3], "off": 0.0})

func _text(what: String, size: int, c: Color, at: Vector3, face := true) -> Label3D:
	var l := Label3D.new()
	l.text = what
	l.font_size = size
	l.pixel_size = 0.009
	l.outline_size = size / 7
	l.modulate = c
	l.position = at
	if face:
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	return l

func _signs() -> void:
	var white := Color(0.92, 0.95, 1.0)
	for e: Array in [
		[13.0, -9.0, 4.0, "INITIALISATION\nLOSS 10.8 = ln(50257)", 90],
		[96.0, -10.0, 9.0, "LOCAL MINIMUM 1", 170],
		[127.0, -10.0, 6.5, "CONGRATULATIONS\nYOU HAVE CONVERGED", 90],
		[124.0, 27.0, 4.6, "SADDLE POINT", 110],
		[150.0, 0.0, 6.5, "VANISHING GRADIENT\nNEXT SIGNAL: 60 m", 120],
		[205.0, 0.0, 5.0, "EXPLODING GRADIENT\nPLEASE CLIP", 130],
		[236.0, 11.0, 11.0, "LOCAL MINIMUM 2", 170],
		[262.0, 11.0, 6.5, "GOOD ENOUGH FOR A PAPER", 90],
		[258.0, -27.0, 4.6, "SADDLE POINT", 110],
		[326.0, 0.0, 16.0, "GLOBAL MINIMUM", 220],
	]:
		var at := LossSurface.place(e[0], e[1], e[2])
		var said := "\n".join(Array(String(e[3]).split("\n")).map(func(l: String) -> String: return tr(l)))
		add_child(_text(said, e[4], hue(at.y - float(e[2])).lerp(white, 0.45), at))

## Arrows round the player that point downhill, longer where it is steep.
func _field() -> void:
	var pm := PrismMesh.new()
	pm.size = Vector3(0.34, 1.0, 0.03)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pm
	mm.instance_count = 15 * 15
	_arrows = MultiMeshInstance3D.new()
	_arrows.multimesh = mm
	_arrows.material_override = BoxSet.mat(Color(0.75, 0.9, 1.0), 0.5, 0.0, 0.9)
	_arrows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arrows.custom_aabb = AABB(Vector3(-60, -5, -210), Vector3(120, 90, 410))
	add_child(_arrows)

func _point_arrows() -> void:
	var p := GameState.living_players()
	if p.is_empty():
		return
	var mid: Vector3 = p[0].global_position
	var mm := _arrows.multimesh
	for i in mm.instance_count:
		var x := snappedf(mid.x, 4.0) + (i % 15 - 7) * 4.0
		var z := snappedf(mid.z, 4.0) + (i / 15 - 7) * 4.0
		var to := LossSurface.descent(x, z)
		var steep := to.length()
		if steep < 0.04 or not LossSurface.inside(x, z):
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), mid))
			continue
		var n := LossSurface.normal(x, z)
		var way := (to - n * to.dot(n)).normalized()
		var b := Basis(way.cross(n), way, n) # its tip downhill, flat on the ground
		mm.set_instance_transform(i, Transform3D(b.scaled_local(Vector3(1.0, 0.4 + 1.5 * minf(steep, 1.4), 1.0)),
				Vector3(x, surface.ground(x, z), z) + n * 0.07))

func _ready() -> void:
	plot = LossPlot.new()
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	layer.add_child(plot)
	wind = AudioStreamPlayer.new()
	wind.stream = AudioBus.synth("ambience_wind")
	wind.volume_db = -60.0
	wind.bus = "SFX"
	add_child(wind)
	wind.play()

# ---------- skis ----------

func skier(p: Node) -> Skier:
	var id := p.get_instance_id()
	if not _skiers.has(id):
		_skiers[id] = Skier.new()
	return _skiers[id]

## Asked by a player at the start of a tick. True: this has its legs, and `glide` moves it.
func carry(p: CharacterBody3D, delta: float) -> bool:
	var k := skier(p)
	if k.on and p._dash_time > 0.0:
		k.kept = maxf(k.kept, Vector2(p.velocity.x, p.velocity.z).length())
		return false
	if p._dash_time > 0.0 or p._grappling or p._wall_running or p._launch_t > 0.0 or not p.input.pressed("crouch"):
		if k.on:
			_step_off(p, k)
		return false
	if not k.on:
		k.on = true
		k.air = 0.0
		p.add_collision_exception_with(_floor) # its height is asked for, not bumped into
	if k.kept > 0.0: # a dash turns you; it does not slow you down
		var flat := Vector2(p.velocity.x, p.velocity.z)
		if flat.length() < k.kept and flat.length() > 0.1:
			var to := flat.normalized() * k.kept
			p.velocity = Vector3(to.x, p.velocity.y, to.y)
		k.kept = 0.0
	_steer(p, k, delta)
	return true

func _step_off(p: CharacterBody3D, k: Skier) -> void:
	k.on = false
	k.kept = 0.0
	p.remove_collision_exception_with(_floor)
	p.global_position.y = maxf(p.global_position.y, surface.ground(p.global_position.x, p.global_position.z) + 0.03)

func _steer(p: CharacterBody3D, k: Skier, delta: float) -> void:
	var at := p.global_position
	var v := p.velocity
	var dir: Vector2 = p.input.vector("move_left", "move_right", "move_forward", "move_back")
	var wish := (p.transform.basis * Vector3(dir.x, 0, dir.y)).limit_length(1.0)
	v.y -= GRAVITY * delta
	k.ground = at.y <= surface.ground(at.x, at.z) + MARGIN
	if k.ground:
		if k.air > 0.45:
			p.shake(0.12 + minf(0.3, k.air * 0.12))
			AudioBus.play_synth_at("footstep", at, 0.0, 0.7)
		var n := LossSurface.normal(at.x, at.z)
		var came := v.length()
		v = slope(v, n)
		if k.air > 0.1 and v.length() < came * GLANCE and v.length() > 0.2: # a landing turns you too
			v = v.normalized() * came * GLANCE
		k.air = 0.0
		var speed := v.length()
		v = v.move_toward(Vector3.ZERO, (SCRAPE + DRAG * speed * speed) * delta)
		if wish.length() > 0.1:
			var flat := Vector3(v.x, 0, v.z)
			var ahead := flat.normalized() if flat.length() > 0.5 else wish.normalized()
			var share := wish.dot(ahead)
			var side := ahead.cross(Vector3.UP).dot(wish) # > 0: to the right
			v = v.rotated(n, -side * minf(3.4, GRIP / maxf(speed, 1.0)) * delta)
			if share < -0.3:
				v = v.move_toward(Vector3.ZERO, BRAKE * delta)
			elif speed < PUSH:
				v += slope(wish, n) * SHOVE * delta
		if p.input.just_pressed("jump"):
			v.y += HOP
			k.ground = false
			k.air = 0.01
			AudioBus.play_synth_at("footstep", at, -4.0, 1.2)
	else:
		k.air += delta
		v += wish * AIR * delta
	p.velocity = v.limit_length(FASTEST)

## `v` without what goes into the ground.
static func slope(v: Vector3, n: Vector3) -> Vector3:
	return v - n * minf(0.0, v.dot(n))

## A ring that lies on the ground round `at`, `wide` across its band.
func hoop(at: Vector3, radius: float, wide: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 65:
		var a := TAU * i / 64.0
		for r: float in [radius - wide, radius]:
			var x := at.x + cos(a) * r
			var z := at.z + sin(a) * r
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(x, surface.ground(x, z) + 0.12, z))
	return st.commit()

## One more SGD, from `s`, `x`: ADAM sends for them.
func roll_in(s: float, x: float) -> EnemyBase:
	var e := (load(LevelBuilder.ENEMY_SCENES["orb"]) as PackedScene).instantiate() as EnemyOrb
	e.position = LossSurface.place(s, x, 0.1)
	get_parent().add_child(e)
	_adopt(e)
	_balls[e.get_instance_id()]["awake"] = true
	return e

## Moves a player `carry` has: against what stands about, and never under the ground.
func glide(p: CharacterBody3D, delta: float) -> void:
	var was := p.velocity.length()
	var v := _slip(p, p.velocity, delta)
	if v.length() < was * GLANCE and v.length() > 0.2: # a slab turns you, it does not stop you
		v = v.normalized() * was * GLANCE
	p.velocity = v

func _slip(body: CharacterBody3D, v: Vector3, delta: float, bounce := 0.0) -> Vector3:
	var hit := body.move_and_collide(v * delta)
	if hit:
		var n := hit.get_normal()
		v = v.slide(n) - n * minf(0.0, v.dot(n)) * bounce
		body.move_and_collide(hit.get_remainder().slide(n))
	var at := body.global_position
	at.y = maxf(at.y, surface.ground(at.x, at.z))
	body.global_position = at
	return v

# ---------- each tick ----------

func _physics_process(delta: float) -> void:
	_t += delta
	for p in GameState.players():
		if p.legs != self:
			p.legs = self
	for p in GameState.living_players():
		_follow(p, delta)
		_through_rings(p, delta)
	var live := GameState.living_players()
	_blow(live[0].velocity.length() if not live.is_empty() else 0.0, delta)
	for r in _rings:
		r["off"] = maxf(0.0, r["off"] - delta)
	for id: int in _balls.keys():
		if not is_instance_id_valid(id):
			_balls.erase(id)
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyOrb
		if e and e.driver == null and e.hp and e.hp.is_alive() and not e.hijacked and not e.boss_class():
			_adopt(e)
	if Engine.get_physics_frames() % 6 == 0:
		_point_arrows()

func _blow(speed: float, delta: float) -> void:
	var f := clampf((speed - 7.0) / 35.0, 0.0, 1.0)
	wind.volume_db = lerpf(wind.volume_db, lerpf(-50.0, -7.0, sqrt(f)), minf(1.0, delta * 6.0))
	wind.pitch_scale = 0.9 + 1.1 * f

func _follow(p: CharacterBody3D, delta: float) -> void:
	var k := skier(p)
	var at := p.global_position
	var s := LossSurface.s_of(at)
	var speed := p.velocity.length()
	if k.on: # a dash goes by the player's own legs, which this ground does not hold
		at.y = maxf(at.y, surface.ground(at.x, at.z))
		p.global_position = at
	if p == GameState.players()[0]:
		plot.write(LossSurface.loss(at.y), speed, delta)
	best = maxf(best, s)
	if s > 24.0:
		k.least = minf(k.least, speed)
	if s > 10.0 and s < 30.0:
		GameState.teach_once("descent_ski", TEACH)
	for i in 2:
		var floor_s: float = LossSurface.MINIMA[i][0]
		var wall_s: float = LossSurface.MINIMA[i][2]
		if s > floor_s - 13.0 and s < wall_s and absf(at.x - float(LossSurface.MINIMA[i][1])) < 22.0 and speed < STALL and not out[i]:
			k.stuck += delta
			if k.stuck > 1.2:
				stopped = true
				GameState.teach_once("descent_stuck", TEACH_STUCK)
		if s > wall_s + 16.0 and not out[i]:
			out[i] = true
			k.stuck = 0.0
			GameState.complete_task(["first", "second"][i])
			left_minimum.emit(i, speed)
	if s > LossSurface.CLIFF.y + 4.0:
		GameState.complete_task("cliff")
	if out[1] and adam == null and s > LossSurface.LAST.y - 34.0:
		adam = AdamBoss.new()
		adam.land = self
		add_child(adam)
		if not stopped:
			GameState.escape_velocity.emit()

func _through_rings(p: CharacterBody3D, _delta: float) -> void:
	var at := p.global_position + Vector3.UP * 0.9
	for r in _rings:
		var to: Vector3 = at - r["at"]
		if r["off"] > 0.0 or absf(to.z) > 1.0 + absf(p.velocity.z) * 0.02 or Vector2(to.x, to.y).length() > RING:
			continue
		r["off"] = 2.0
		if r["rate"] == "1.0":
			p.velocity += Vector3([-1.0, 1.0].pick_random() * 9.0, 19.0, 0.0)
			GameState.skirmish_event.emit("LEARNING RATE TOO HIGH", "That was not a step, that was a leap.")
			AudioBus.play_synth_at("grenade_throw", at, 4.0, 0.5)
			AudioBus.play_synth_at("tape_rewind", at, -6.0, 1.8)
		else:
			var v := p.velocity
			var flat := Vector3(v.x, 0, v.z)
			var way := v.normalized() if flat.length() > 2.0 else -p.global_basis.z
			p.velocity = (v + way * RATE).limit_length(FASTEST)
			AudioBus.play_synth_at("grenade_throw", at, 0.0, 0.8)
			AudioBus.play_synth_at("charge", at, -6.0, 1.7)
		p.set("_fov_kick", 10.0)

# ---------- optimizers ----------

func _adopt(e: EnemyOrb) -> void:
	e.driver = self
	e.add_collision_exception_with(_floor)
	var kinds := ["SGD", "MOMENTUM"]
	var kind: String = kinds[_balls.size() % 2]
	_balls[e.get_instance_id()] = {"t": 0.0, "dir": Vector3.ZERO, "awake": false, "cd": 0.0, "kind": kind}
	var l := _text(kind, 56, Color(1.0, 0.6, 0.25) if kind == "SGD" else Color(1.0, 0.35, 0.3), Vector3(0, 2.5, 0))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	e.add_child(l)

func kind_of(e: EnemyBase) -> String:
	return _balls.get(e.get_instance_id(), {}).get("kind", "")

func drive(e: EnemyBase, delta: float) -> void:
	var b: Dictionary = _balls[e.get_instance_id()]
	var p := GameState.nearest_player(e.global_position) as CharacterBody3D
	var to := Vector3.ZERO
	if p:
		to = p.global_position - e.global_position
		b["awake"] = b["awake"] or to.length() < 46.0 or e.hp.current_health < e.hp.max_health
	b["cd"] -= delta
	var v := e.velocity
	v.y -= GRAVITY * delta
	var at := e.global_position
	if at.y <= surface.ground(at.x, at.z) + MARGIN:
		var n := LossSurface.normal(at.x, at.z)
		var into := v.dot(n)
		if into < 0.0:
			v -= n * into * (1.35 if into < -5.0 else 1.0)
		v = v.move_toward(Vector3.ZERO, (0.8 + 0.012 * v.length_squared()) * delta)
		if b["awake"] and p:
			var way := Vector3(to.x, 0, to.z).normalized()
			b["t"] -= delta
			if b["kind"] == "SGD":
				if b["t"] <= 0.0: # a batch of one: roughly the right way
					b["t"] = 0.5
					b["dir"] = way.rotated(Vector3.UP, clampf(randfn(0.0, 0.75), -2.0, 2.0))
				v += slope(b["dir"], n) * 15.0 * delta
			else: # a step is what the last ones were, and a little of this one
				b["dir"] = (b["dir"] as Vector3).lerp(way, 1.0 - pow(0.35, delta))
				v += slope(b["dir"], n) * 13.0 * delta
		elif not b["awake"]:
			v = v.move_toward(Vector3.ZERO, 30.0 * delta) # nobody has started it yet
	e.velocity = _slip(e, v.limit_length(30.0), delta, 0.6)
	var flat := Vector3(e.velocity.x, 0, e.velocity.z)
	if flat.length() > 0.5:
		e.rotation.y = lerp_angle(e.rotation.y, atan2(-flat.x, -flat.z), minf(1.0, delta * 8.0))
	if p and b["cd"] <= 0.0:
		_meet(e, b, p)

## The two met: whoever brought more of the speed wins.
func _meet(e: EnemyBase, b: Dictionary, p: CharacterBody3D) -> void:
	var to := p.global_position + Vector3.UP * 0.9 - (e.global_position + Vector3.UP * 0.85)
	if to.length() > 1.75:
		return
	var way := to.normalized()
	var its := maxf(0.0, e.velocity.dot(way))
	var yours := maxf(0.0, -p.velocity.dot(way))
	var speed := its + yours
	if speed < 5.0:
		return
	b["cd"] = 0.7
	if yours > its and skier(p).on:
		p.velocity *= 0.85
		p.shake(0.35)
		e.velocity -= way * speed * 1.2 - Vector3.UP * 4.0
		AudioBus.play_synth_at("impact_metal", e.global_position, 2.0, 0.8)
		GameState.teach_once("descent_ram", TEACH_RAM)
		rammed.emit(e, yours)
		var orb := e as EnemyOrb
		var burst := orb.core_burst_damage
		orb.core_burst_damage = 0.0 # its core goes off behind you
		e.hp.apply_damage(speed * 8.0, p, false, p.global_position)
		orb.core_burst_damage = burst
		return
	e.velocity -= way * speed * 1.1
	p.velocity += (way * Vector3(1, 0, 1)).normalized() * speed * 0.5 + Vector3.UP * 3.5
	p.shake(0.6)
	AudioBus.play_synth_at("impact_metal", e.global_position, 0.0, 0.6)
	(p.get_node("Damageable") as Damageable).apply_damage(minf(36.0, 6.0 + its * 0.9), e, false, e.global_position)
