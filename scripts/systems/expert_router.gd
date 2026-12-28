class_name ExpertRouter
# @lat: [[levels-acts-1-3#The Expert Router]]
extends Node3D
## A mixture of experts, the size of a room. Eight robots stand frozen in tanks; once the
## coolant is gone the router keeps two of them awake, and which two depends on the gun in
## the player's hand: robots that keep their distance for a short gun, robots that rush for
## a long one. Change guns and after `TELL` it changes its mind: the two that no longer fit
## freeze where they stand (IceShell: ice takes double and breaks to a shove) and two
## others thaw. Nobody is ever out of reach, but the player decides who is a statue.
##
## The core behind it (ObjectiveCore.warden) is closed until all of them are down. Def key
## `experts` (level_builder `_build_experts`). tests/expert_router_probe.

signal rerouted(reach: Reach)
signal woke(robot: EnemyBase)
signal held(robot: EnemyBase)
signal beaten

enum Reach { SHORT, LONG } ## of the gun in the player's hand
enum Is { ASLEEP, AWAKE, HELD, DOWN }

const SHORT_OF := 30.0   ## m: a gun that loses damage from nearer than this is a short one
const TELL := 1.2        ## s from another gun to another pair
const COOL := 4.0        ## s it then keeps to
const NEXT := 2.2        ## s from one falling to another waking
const AWAKE := 2
const HEAD_H := 5.0
const TANK_R := 1.7
const TANK_H := 4.0
const FOR := [Color(1.0, 0.6, 0.2), Color(0.3, 0.85, 1.0)] ## by Reach
const ERRORS := 4        ## statues broken for the achievement
const TEACH := "The router wakes the two robots that fit the gun in your hand: shooters for a short gun, rushers for a long one. Change guns and they freeze where they stand. Ice breaks."

class Expert:
	var robot: EnemyBase
	var against := Reach.SHORT
	var kind := ""
	var is_now := Is.ASLEEP
	var ice: IceShell
	var out := false           ## its tank is open
	var tank: StaticBody3D
	var glass: MeshInstance3D
	var ring: StandardMaterial3D
	var wire: StandardMaterial3D
	var beam: MeshInstance3D

	func alive() -> bool:
		return is_now != Is.DOWN and robot != null and is_instance_valid(robot) and robot.hp.is_alive()

var after: Array = []          ## the tasks that let it start
var core_id := "core"
var tanks: Array = []          ## [{"pos", "type", "against": "short"|"long"}]
## What the player holds; a probe puts its own here.
var reads: Callable

var on := false
var done := false
var reach := Reach.LONG
var experts: Array[Expert] = []
var errors := 0
var clock: SplitClock

var _tell := 0.0
var _cool := 0.0
var _next := 0.0
var _t := 0.0
var _core: ObjectiveCore
var _head: MeshInstance3D
var _head_mat: StandardMaterial3D
var _sign: Label3D

func _ready() -> void:
	clock = SplitClock.new()
	add_child(clock)
	_build_head()
	for i in tanks.size():
		_build_tank(i, tanks[i])

## Whether the core behind it is closed (ObjectiveCore).
func core_closed() -> bool:
	return not done

func core_hit() -> void:
	GameState.teach_once("expert_router", TEACH)

static func reach_of(gun: Resource) -> Reach:
	return Reach.SHORT if gun.get("range_falloff") and float(gun.get("opt_max")) < SHORT_OF else Reach.LONG

func _read() -> Reach:
	if reads.is_valid():
		return reads.call()
	var p := GameState.nearest_player(global_position)
	var rack: Node = p.get_node_or_null("Head/Camera3D/WeaponHolder") if p != null else null
	var gun: Object = rack.get("current") if rack != null else null
	if gun == null or not is_instance_valid(gun) or gun.get("data") == null:
		return reach
	return reach_of(gun.get("data"))

func alive() -> Array[Expert]:
	return experts.filter(func(x: Expert) -> bool: return x.alive())

func awake() -> Array[Expert]:
	return experts.filter(func(x: Expert) -> bool: return x.is_now == Is.AWAKE and x.alive() and not x.robot.hijacked)

## Who it would have awake for `r`: those made for it, or whoever is left.
func _fitting(r: Reach) -> Array[Expert]:
	var up := alive()
	var fit := up.filter(func(x: Expert) -> bool: return x.against == r)
	return up if fit.is_empty() else fit

# ---------- the gate ----------

func _physics_process(delta: float) -> void:
	_t += delta
	if done:
		return
	_find_core()
	if not on:
		if _all_in() and after.all(func(id: Variant) -> bool: return GameState.is_task_done(str(id))):
			_start()
		return
	_cool = maxf(0.0, _cool - delta)
	_next = maxf(0.0, _next - delta)
	for x in experts:
		if x.is_now != Is.DOWN and not x.alive():
			_down(x)
		elif x.is_now == Is.HELD and x.ice == null:
			_freeze(x) # it was in the air, or somebody else had it
	if alive().is_empty():
		_beaten()
		return
	var want := _read()
	if want == reach:
		_tell = 0.0
	elif _cool <= 0.0:
		if _tell == 0.0:
			AudioBus.play_synth_at("router_switch", _head.global_position, 2.0, 1.0)
		_tell += delta
		if _tell >= TELL:
			_route(want)
	if _next <= 0.0 and _tell == 0.0:
		_fill()

func _all_in() -> bool:
	return experts.size() == tanks.size() and experts.all(func(x: Expert) -> bool: return x.robot != null)

func _start() -> void:
	on = true
	add_to_group("holds_events") # no skirmish event walks in on it
	reach = _read()
	_cool = COOL
	GameState.skirmish_event.emit("MIXTURE OF EXPERTS", tr("Eight robots, two awake. The router picks them by the gun in your hand."))
	AudioBus.play_synth_at("router_switch", _head.global_position, 4.0, 0.7)

func _find_core() -> void:
	if _core != null:
		return
	for c in get_tree().get_nodes_in_group("objective_core"):
		if (c as ObjectiveCore).task_id == core_id:
			_core = c
			_core.warden = self

func _route(r: Reach) -> void:
	reach = r
	_tell = 0.0
	_cool = COOL
	var fit := _fitting(r)
	for x in awake():
		if not fit.has(x):
			x.is_now = Is.HELD
			_freeze(x)
			held.emit(x.robot)
	_next = 0.0
	_fill()
	GameState.teach_once("expert_router", TEACH)
	rerouted.emit(r)

## Tops up to two: who has not been out yet first.
func _fill() -> void:
	var fit := _fitting(reach)
	while awake().size() < mini(AWAKE, fit.size()):
		var rest := fit.filter(func(x: Expert) -> bool: return x.is_now == Is.ASLEEP)
		if rest.is_empty():
			rest = fit.filter(func(x: Expert) -> bool: return x.is_now == Is.HELD)
		if rest.is_empty():
			return
		_wake(rest[0])

func _wake(x: Expert) -> void:
	x.is_now = Is.AWAKE
	if not x.out:
		_open(x)
	if x.ice != null and is_instance_valid(x.ice):
		x.ice.thaw()
	x.ice = null
	x.robot.hp.invulnerable = false
	if x.robot.is_in_group("enemy_phased"):
		x.robot.remove_from_group("enemy_phased")
		x.robot.add_to_group("enemy")
	var p := GameState.nearest_player(x.robot.global_position)
	if p != null:
		x.robot.hear(p.global_position, p)
	woke.emit(x.robot)

func _freeze(x: Expert) -> void:
	if x.robot.hijacked: # it is the player's for now
		return
	x.ice = IceShell.freeze(x.robot, INF)

func _down(x: Expert) -> void:
	if x.is_now == Is.HELD:
		errors += 1
		if errors == ERRORS:
			GameState.routing_error.emit()
	x.is_now = Is.DOWN
	x.ice = null
	_next = NEXT

func _beaten() -> void:
	done = true
	remove_from_group("holds_events")
	_find_core()
	GameState.skirmish_event.emit("NOBODY LEFT TO ASK", tr("The router has no experts. Its core is open."))
	AudioBus.play_synth_at("router_switch", _head.global_position, 4.0, 0.45)
	beaten.emit()

# ---------- the robots ----------

func _spawn(x: Expert, at: Vector3) -> void:
	var sp := EnemySpawner.new()
	sp.enemy_scene = LevelBuilder.enemy_scene(x.kind)
	sp.plain = true
	var look := global_position - at
	sp.dress = func(e: Node3D) -> void: e.rotation.y = atan2(-look.x, -look.z)
	sp.position = to_local(at + Vector3.UP * 0.3)
	sp.spawned.connect(func(e: Node3D) -> void:
		_dock(x, e as EnemyBase, at)
		sp.queue_free())
	add_child(sp)

## Asleep behind glass: not on anybody's list, and nothing can be done to it.
func _dock(x: Expert, e: EnemyBase, at: Vector3) -> void:
	e.global_position = at + Vector3.UP * 0.3 # a spawner moves a robot out of what is solid
	x.tank.add_collision_exception_with(e) # or the glass pushes it out
	e.add_collision_exception_with(x.tank)
	e.hp.invulnerable = true
	e.remove_from_group("enemy")
	e.add_to_group("enemy_phased")
	x.ice = IceShell.freeze(e, INF)
	x.robot = e

# ---------- how it looks ----------

func _process(delta: float) -> void:
	_head.rotation.y += delta * (3.5 if _tell > 0.0 else 0.5)
	_head.position.y = HEAD_H + 0.12 * sin(_t * 1.6)
	var col: Color = FOR[reach]
	if _tell > 0.0: # wavers between the two
		col = (FOR[reach] as Color).lerp(FOR[1 - reach], 0.5 - 0.5 * cos(_t * 14.0))
	_head_mat.albedo_color = col if on and not done else Color(0.16, 0.19, 0.23)
	_write()
	for x in experts:
		var c: Color = FOR[x.against]
		match x.is_now:
			Is.ASLEEP: c = c * 0.35
			Is.HELD: c = c * 0.2
			Is.DOWN: c = Color(0.04, 0.05, 0.06)
		x.ring.albedo_color = c
		x.wire.albedo_color = c if on else c * 0.5
		if x.out and x.glass.scale.y > 0.02:
			x.glass.scale.y = maxf(0.01, x.glass.scale.y - delta * 1.8)
			x.glass.position.y = 0.25 + TANK_H * 0.5 * x.glass.scale.y
			x.glass.visible = x.glass.scale.y > 0.02
		_aim_beam(x)
	clock.tick(delta)
	for i in clock.faces.size():
		if _tell > 0.0 and not done:
			clock.show_face(i, "%.1f" % maxf(0.0, TELL - _tell), FOR[1 - reach], 1.0 - _tell / TELL)
			clock.faces[i]["hint"].text = tr("REROUTING")
			clock.faces[i]["box"].visible = true
		else:
			clock.faces[i]["box"].visible = false

func _write() -> void:
	if done:
		_sign.text = tr("NOBODY LEFT TO ASK")
	elif not on:
		_sign.text = "8 x 7B\n" + tr("TOO COLD TO THINK")
	else:
		_sign.text = tr("YOU HOLD A SHORT GUN") if reach == Reach.SHORT else tr("YOU HOLD A LONG GUN")
		_sign.text += "\n" + tr("%d AWAKE, %d LEFT") % [awake().size(), alive().size()]
	_sign.modulate = (FOR[reach] as Color).lightened(0.4) if on else Color(0.6, 0.75, 0.85)

## A thread of light from the router to whoever it has awake.
func _aim_beam(x: Expert) -> void:
	x.beam.visible = on and x.is_now == Is.AWAKE and x.alive()
	if not x.beam.visible:
		return
	var from := _head.global_position
	var to := x.robot.global_position + Vector3.UP * 1.9
	x.beam.global_transform = Transform3D(Basis.looking_at(to - from, Vector3.UP).scaled_local(Vector3(1, 1, from.distance_to(to))), (from + to) * 0.5)

func _glow(c: Color, add: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if add:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m

func _mesh(on_node: Node3D, mesh: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = mat
	on_node.add_child(mi)
	return mi

func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 32
	return c

func _build_head() -> void:
	var gem := SphereMesh.new()
	gem.radius = 0.75
	gem.height = 1.7
	gem.radial_segments = 4
	gem.rings = 1
	_head_mat = _glow(Color(0.16, 0.19, 0.23))
	_head = _mesh(self, gem, Vector3.UP * HEAD_H, _head_mat)
	_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sign = Label3D.new()
	_sign.font_size = 56
	_sign.pixel_size = 0.008
	_sign.outline_size = 14
	_sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_sign.no_depth_test = true # the lab's cables run right across it
	_sign.visibility_range_end = 45.0
	_sign.position = Vector3.UP * (HEAD_H + 1.7)
	add_child(_sign)

func _build_tank(i: int, spec: Dictionary) -> void:
	var x := Expert.new()
	x.kind = spec["type"]
	x.against = Reach.SHORT if str(spec["against"]) == "short" else Reach.LONG
	experts.append(x)
	var at: Vector3 = spec["pos"]
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.13, 0.16, 0.2)
	steel.metallic = 0.7
	steel.roughness = 0.4
	var t := StaticBody3D.new()
	t.collision_layer = 1
	t.collision_mask = 0
	t.add_to_group("surf_metal")
	t.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
	add_child(t)
	t.global_position = at
	x.tank = t
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = TANK_R
	cyl.height = TANK_H + 0.25
	cs.shape = cyl
	cs.position.y = (TANK_H + 0.25) * 0.5
	t.add_child(cs)
	_mesh(t, _cyl(TANK_R + 0.15, 0.25), Vector3.UP * 0.125, steel)
	_mesh(t, _cyl(TANK_R + 0.1, 0.35), Vector3.UP * (TANK_H + 0.42), steel)
	for a in 3: # what holds the lid up, behind the robot and beside it
		var turn := PI * 0.5 * (a + 1)
		var back := (at - global_position).slide(Vector3.UP).normalized().rotated(Vector3.UP, turn - PI)
		var post := BoxMesh.new()
		post.size = Vector3(0.14, TANK_H, 0.14)
		_mesh(t, post, back * (TANK_R + 0.05) + Vector3.UP * (TANK_H * 0.5 + 0.25), steel)
	var ice := StandardMaterial3D.new()
	ice.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ice.albedo_color = Color(0.55, 0.85, 1.0, 0.13)
	ice.roughness = 0.05
	ice.metallic_specular = 0.9
	ice.rim_enabled = true
	ice.rim = 0.8
	x.glass = _mesh(t, _cyl(TANK_R, TANK_H), Vector3.UP * (0.25 + TANK_H * 0.5), ice)
	x.glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	x.ring = _glow(FOR[x.against])
	var tor := TorusMesh.new()
	tor.inner_radius = TANK_R + 0.05
	tor.outer_radius = TANK_R + 0.2
	_mesh(t, tor, Vector3.UP * 0.27, x.ring)
	_mesh(t, tor, Vector3.UP * (TANK_H + 0.22), x.ring)
	var to := (global_position - at).slide(Vector3.UP)
	var plate := Label3D.new()
	plate.text = tr("EXPERT %d") % (i + 1) + "\n" + (tr("WAKES FOR SHORT GUNS") if x.against == Reach.SHORT else tr("WAKES FOR LONG GUNS"))
	plate.font_size = 36
	plate.pixel_size = 0.0062
	plate.outline_size = 8
	plate.modulate = (FOR[x.against] as Color).lightened(0.3)
	t.add_child(plate)
	plate.position = to.normalized() * (TANK_R + 0.25) + Vector3.UP * (TANK_H + 0.95)
	plate.rotation.y = atan2(to.x, to.z)
	# The wire it is asked by.
	x.wire = _glow(FOR[x.against])
	var run := BoxMesh.new()
	run.size = Vector3(0.1, 0.02, maxf(0.1, to.length() - TANK_R - 1.6))
	var w := _mesh(self, run, Vector3.ZERO, x.wire)
	w.global_transform = Transform3D(Basis.looking_at(to.normalized(), Vector3.UP), at + to.normalized() * (TANK_R + run.size.z * 0.5) + Vector3.UP * 0.03)
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ray := BoxMesh.new()
	ray.size = Vector3(0.045, 0.045, 1.0)
	x.beam = _mesh(self, ray, Vector3.ZERO, _glow(Color(FOR[x.against], 0.55), true))
	x.beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	x.beam.visible = false
	_spawn(x, at)

func _open(x: Expert) -> void:
	x.out = true
	(x.tank.get_child(0) as CollisionShape3D).set_deferred("disabled", true)
	AudioBus.play_synth_at("servo_step_heavy", x.tank.global_position + Vector3.UP * 2.0, 4.0, 0.6)
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.7
	p.amount = 24
	p.lifetime = 1.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.0
	p.direction = Vector3.UP
	p.spread = 90.0
	p.gravity = Vector3(0, -0.6, 0)
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 2.4
	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 12
	puff.rings = 6
	var m := _glow(Color(0.85, 0.95, 1.0, 0.07))
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff.material = m
	p.mesh = puff
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	x.tank.add_child(p)
	p.position = Vector3.UP * 1.2
	p.emitting = true
	p.finished.connect(p.queue_free)
