class_name IceShell
# @lat: [[enemies#Frozen Robots]]
extends Node3D
## A robot frozen solid where it stood (ColdFront). For `left` seconds everything
## about it stops: legs, guns, clocks, the head that follows you. What stops hangs
## in the air falls, so a flyer comes down and mostly breaks.
##
## Ice is brittle. Whatever hurts it hurts it twice, a shove (melee) breaks it
## outright, and when it breaks the splinters hurt the robots round it, which breaks
## the ones that are frozen too. A boss-class robot is held half as long and no shove
## breaks it, but the cold is one of the few things that holds it at all.
##
## The robot is stopped by switching its processing off with its bodies left in the
## physics world, so shots still find it. It gets two ticks with this as its driver
## first: that is when a robot drops the attack it had in flight.

const SKIN := preload("res://shaders/ice_skin.gdshader")
const BRITTLE := 2.0       ## what hurts it counts this many times
const TOUGH := 0.5         ## of the time, for a boss-class robot
const GRIP := 2            ## ticks before it stands still
const NOVA := 4.0          ## m the splinters fly
const NOVA_DAMAGE := 35.0
const NOVA_AFTER := 0.09   ## s from one breaking to the next: a chain can be watched
const GRAVITY := 24.0
const FALL_FREE := 5.0     ## m/s it can land at whole
const FALL_DAMAGE := 8.0   ## per m/s above that
const SLOW_START := 0.9    ## s before a thawed robot attacks again

var robot: EnemyBase
var left := 5.0
var tough := false

var _age := 0.0
var _ticks := 0
var _stopped := false
var _landed := false
var _broken := false
var _echo := false
var _fall := 0.0
var _cracks := 0.0
var _hit := 0.0
var _mode := Node.PROCESS_MODE_INHERIT
var _bodies: Array = []    ## [body, its disable_mode]
var _mat: ShaderMaterial

## Freezes `e`, or returns null when something else has hold of it.
static func freeze(e: EnemyBase, seconds: float) -> IceShell:
	if e.ice != null or e.driver != null or e.phased or e.cold_proof or e.state == EnemyBase.State.DEAD:
		return null
	if e.hp == null or not e.hp.is_alive() or e.get_parent() == null:
		return null
	var s := IceShell.new()
	s.robot = e
	s.tough = e.boss_class() or e.is_in_group("hvt")
	s.left = seconds * (TOUGH if s.tough else 1.0)
	e.get_parent().add_child(s)
	return s

## The ice on `n`, if it is a frozen robot.
static func on(n: Object) -> IceShell:
	return (n as EnemyBase).ice as IceShell if n is EnemyBase and (n as EnemyBase).ice != null else null

## Whether a shove breaks it.
func brittle() -> bool:
	return not tough and not _broken

func _ready() -> void:
	robot.ice = self
	robot.driver = self
	global_position = robot.global_position
	_mat = ShaderMaterial.new()
	_mat.shader = SKIN
	robot.wear(_mat)
	robot.hp.damaged.connect(_on_hurt)
	robot.hp.died.connect(_on_died)
	AudioBus.play_synth_at("ice_creak", robot.global_position + Vector3.UP, -3.0, randf_range(0.9, 1.15))

## EnemyBase.driver: nothing moves.
func drive(e: EnemyBase, _delta: float) -> void:
	e.velocity = Vector3.ZERO

func _physics_process(delta: float) -> void:
	if not is_instance_valid(robot) or robot.is_queued_for_deletion():
		queue_free()
		return
	if _broken:
		return
	_age += delta
	_ticks += 1
	left -= delta
	global_position = robot.global_position
	if _ticks == GRIP:
		_stop()
	if _stopped and not _landed:
		_drop(delta)
	if left <= 0.0 and not _broken:
		_thaw()

func _process(delta: float) -> void:
	_hit = move_toward(_hit, 0.0, delta * 5.0)
	# It closes over the robot in a third of a second and lets go over the last half.
	_mat.set_shader_parameter("cover", clampf(minf(_age / 0.35, left / 0.5), 0.0, 1.0))
	_mat.set_shader_parameter("crack", clampf(_cracks + (0.5 if left < 1.0 else 0.0), 0.0, 1.0))
	_mat.set_shader_parameter("hit", _hit * GraphicsSettings.flash_intensity)

func _stop() -> void:
	_stopped = true
	robot.end_hit_flash()
	_mode = robot.process_mode
	for b in [robot] + robot.find_children("*", "CollisionObject3D", true, false):
		_bodies.append([b, (b as CollisionObject3D).disable_mode])
		(b as CollisionObject3D).disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
	robot.process_mode = Node.PROCESS_MODE_DISABLED

func _drop(delta: float) -> void:
	_fall = minf(_fall + GRAVITY * delta, 30.0)
	if robot.move_and_collide(Vector3.DOWN * _fall * delta) == null:
		return
	_landed = true
	if _fall > FALL_FREE:
		AudioBus.play_synth_at("impact_stone", robot.global_position, 0.0, 0.8)
		GameState.apply_secondary_damage(robot.hp, (_fall - FALL_FREE) * FALL_DAMAGE, null, null, true)

func _on_hurt(amount: float, source: Node) -> void:
	if _broken:
		return
	if robot.hp.current_health <= 0.0:
		_let_go() # its death is played by the robot: give it its clocks back first
		return
	if _echo or amount <= 0.0:
		return
	_cracks += amount * BRITTLE / maxf(1.0, robot.hp.max_health)
	_hit = 1.0
	_echo = true
	# From behind: a shield it holds up is ice too.
	GameState.apply_secondary_damage(robot.hp, amount * (BRITTLE - 1.0), source,
		robot.global_position + robot.global_basis.z, true)
	_echo = false

func _let_go() -> void:
	if not _stopped:
		return
	_stopped = false
	for b in _bodies:
		if is_instance_valid(b[0]):
			b[0].disable_mode = b[1]
	_bodies.clear()
	robot.process_mode = _mode

## Lets go now (ExpertRouter); a broken one has nothing to let go of.
func thaw() -> void:
	if not _broken:
		_thaw()

func _thaw() -> void:
	_release()
	robot._attack_timer = maxf(robot._attack_timer, SLOW_START)
	robot._think("thaw")
	AudioBus.play_synth_at("ice_creak", robot.global_position + Vector3.UP, -8.0, 1.5)
	queue_free()

func _release() -> void:
	_let_go()
	robot.wear(null)
	if robot.driver == self:
		robot.driver = null
	if robot.ice == self:
		robot.ice = null

func _on_died(source: Node) -> void:
	if _broken:
		return
	_broken = true
	robot.wear(null)
	var at := robot.global_position + Vector3.UP * 1.0
	GameState.note_shatter(at)
	AudioBus.play_synth_at("ice_break", at, 2.0, randf_range(0.85, 1.15))
	_splinters(at)
	var by: Node = source if is_instance_valid(source) else null
	var me := robot
	get_tree().create_timer(NOVA_AFTER, false).timeout.connect(func() -> void: _nova(at, by, me))
	get_tree().create_timer(2.0, false).timeout.connect(queue_free)

func _nova(at: Vector3, source: Node, me: Node) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not (e is EnemyBase) or e == me or (e as EnemyBase).hp == null or not (e as EnemyBase).hp.is_alive():
			continue
		var body := (e as Node3D).global_position + Vector3.UP
		if body.distance_to(at) <= NOVA:
			GameState.apply_secondary_damage((e as EnemyBase).hp, NOVA_DAMAGE,
				source if is_instance_valid(source) else null, at)

func _splinters(at: Vector3) -> void:
	var big := clampf(robot.hp.max_health / 150.0, 0.7, 1.8)
	for kind in 2: # splinters, then the mist they leave
		var p := CPUParticles3D.new()
		p.one_shot = true
		p.explosiveness = 0.95
		p.amount = 30 if kind == 0 else 10
		p.lifetime = 1.2 if kind == 0 else 0.8
		p.direction = Vector3.UP
		p.spread = 80.0
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.6 * big
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if kind == 0:
			p.initial_velocity_min = 3.0
			p.initial_velocity_max = 9.0
			p.gravity = Vector3(0, -16.0, 0)
			p.particle_flag_align_y = true # they fly point first
			p.scale_amount_min = 0.5 * big
			p.scale_amount_max = 1.7 * big
			var shard := PrismMesh.new()
			shard.size = Vector3(0.15, 0.34, 0.07)
			m.albedo_color = Color(0.72, 0.9, 1.0, 0.85)
			m.roughness = 0.08
			m.emission_enabled = true
			m.emission = Color(0.35, 0.65, 0.95)
			m.emission_energy_multiplier = 0.5
			shard.material = m
			p.mesh = shard
		else:
			p.initial_velocity_min = 0.6
			p.initial_velocity_max = 2.2
			p.gravity = Vector3.ZERO
			p.scale_amount_min = 0.6 * big
			p.scale_amount_max = 1.6 * big
			var puff := SphereMesh.new()
			puff.radius = 0.4
			puff.height = 0.8
			puff.radial_segments = 14
			puff.rings = 7
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(0.9, 0.96, 1.0, 0.09)
			puff.material = m
			p.mesh = puff
		add_child(p)
		p.global_position = at
		p.emitting = true

func _exit_tree() -> void:
	if not _broken and is_instance_valid(robot) and robot.ice == self:
		_release()
