# @lat: [[enemies#Archetype Roster]]
class_name EnemyMauler
extends EnemyBase
## Heavy melee brawler: closes in and slams with both fists. Slow but very tough.
## The slam is a GROUND POUND (_tick_pound): in reach it marks the floor where
## its target stands with a red ring, holds its ground for POUND_WINDUP, then
## brings both fists down on the mark. Whoever is still inside POUND_RADIUS
## takes slam_damage and is thrown outward; if nobody is, the fists stay
## buried for POUND_STUCK. It used to land the instant the cooldown ran out, on
## anything inside 5 m. tests/mauler_pound_probe.
## Visuals from a real robot model in mauler.tscn. Through the windup the body
## coils and throws both fists overhead (POUND_CLIP, see the constants).
##
## Signature move: OVERLOAD. Critically damaged it stops fighting fair — the
## core glows red-hot, it charges you at speed, and a few seconds later it
## DETONATES (kamikaze). Kill it before it closes, or run. A ring as wide as the
## blast runs with it and closes with the fuse; when it reaches you it plants and
## blows PRIME seconds later (tests/mauler_fuse_probe).

@export var slam_damage: float = 34.0
@export var overload_at: float = 0.35 ## health fraction that trips the overload
@export var overload_fuse: float = 3.0
@export var overload_damage: float = 42.0
@export var overload_radius: float = 4.5
## In reach it stops and blows this much later, stretched with the tier like the
## pound: EASY 1.65 s, NORMAL 1.27 s, HARD 0.94 s. It went off the tick it came
## within 2.4 m, at up to 8.5 m/s, and nothing showed how far the blast went:
## whoever stood their ground and ran when it arrived was hit on NORMAL and HARD
## (#502).
const PRIME := 1.1
const PRIME_REACH := 3.0 ## m

## The body kit (kit_mauler.glb): a piston gauntlet over each fist, drawn back
## and heating through the windup, that fires as the pound lands and stays out
## while the fists are stuck; and a boiler on its back whose doors swing open on
## the furnace when it overloads.
const RAM_AXIS := {"L": Vector3(-0.337, -0.592, -0.732), "R": Vector3(0.259, -0.732, -0.630)} ## elbow to fist at rest, body frame
const RAM_BACK := 0.1   ## m drawn back at the end of the windup
const RAM_OUT := 0.4    ## m the strike drives it
const DOOR_OPEN := 2.0  ## rad

const POUND_WINDUP := 0.75 ## s between the ring appearing and the fists landing
const POUND_RADIUS := 2.0 ## m around the mark: a walking player (5.5 m/s) clears it in 0.36 s
const POUND_STUCK := 0.9 ## s the fists stay buried after a pound that hit nobody
## The body's tell (#502), cut from the model's Jump clip: it crouches for
## COIL_END clip seconds, throws both fists up to 3.3 m (its head stands at
## 2.2) and comes down on them at FISTS_DOWN. The crouch is stretched over the
## windup's first part and the swing takes its last POUND_SWING seconds, so the
## fists are overhead about 0.2 s before they land. The ring was the only
## warning before: the robot stood in its idle pose until the hit.
const POUND_CLIP := "Jump"
const COIL_END := 0.133 ## clip s: the bottom of the crouch
const FISTS_DOWN := 0.576 ## clip s: both palms at 0.5 m, feet back on the floor
const POUND_SWING := 0.35 ## s before the slam at which the fists start up
const RING_COLOR := Color(1.0, 0.22, 0.08)
var _windup_len := POUND_WINDUP ## this pound's windup, for the ring's fill

## The windup on this tier, stretched with the robot's reaction time like the
## BRUTE's tell (#482 #502): EASY 1.2 s, NORMAL 0.86 s, HARD 0.64 s (never under
## 0.85 of POUND_WINDUP; a walking player still clears the ring in 0.36 s).
func pound_windup() -> float:
	return POUND_WINDUP * clampf(_reaction_mult, 0.85, 1.6)

enum Pound { NONE, WINDUP, STUCK }
var pound := Pound.NONE
var _pound_t: float = 0.0
var _pound_at := Vector3.ZERO ## the mark: fixed when the windup starts
var _swung := false ## this windup's fists have started up
var _ring: Node3D ## the floor telegraph, a child of the scene so it stays on the mark
var _ring_fill: MeshInstance3D

var _kit: BodyKit
var _ram: float = 0.0   ## m along the forearm, + toward the target
var _ram_fire: float = 0.0
var _doors: float = 0.0
var _overloading: bool = false
var _fuse_t: float = 0.0
var _primed := false ## planted, about to blow
var _fuse_ring: FuseRing
var _glow_light: OmniLight3D


func _ready() -> void:
	max_health = 210.0
	move_speed = 5.0
	turn_speed = 5.5
	sight_range = 32.0
	sight_angle_deg = 180.0
	attack_range = 3.6
	preferred_range = 1.8
	attack_cooldown = 1.5
	attack_lunge_speed = 9.0
	score_value = 175
	stagger_threshold = 130.0
	super._ready()
	_kit = ($Model as RobotModel).body_kit
	hp.died.connect(_drop_ring.unbind(1))
	hp.died.connect(func(_s: Node) -> void:
		if is_instance_valid(_fuse_ring):
			_fuse_ring.queue_free())
	tree_exiting.connect(_drop_ring)


func _physics_process(delta: float) -> void:
	if state != State.DEAD and _tick_pound(delta):
		_tick_overload(delta)
		return
	if _primed and state != State.DEAD and not base_owns_tick():
		_decelerate()
		_apply_gravity(delta)
		move_and_slide()
		_tick_overload(delta)
		return
	super._physics_process(delta)
	if state == State.DEAD:
		return
	_tick_overload(delta)

func _process(delta: float) -> void:
	_tick_kit(delta)

func _tick_kit(delta: float) -> void:
	if _kit == null or state == State.DEAD:
		return
	var heat := 0.0
	if pound == Pound.WINDUP:
		heat = clampf(1.0 - _pound_t / maxf(_windup_len, 0.01), 0.0, 1.0)
	_ram_fire = maxf(0.0, _ram_fire - delta)
	if _ram_fire > 0.0 or pound == Pound.STUCK:
		_ram = move_toward(_ram, RAM_OUT, delta * 12.0)
	else:
		_ram = move_toward(_ram, -RAM_BACK * heat, delta * 1.2)
	_doors = move_toward(_doors, 1.0 if _overloading else 0.0, delta * 3.0)
	for n: String in RAM_AXIS:
		_kit.slide("Ram" + n, (RAM_AXIS[n] as Vector3) * _ram)
		_kit.lamp("Ram" + n, maxf(0.08 + heat * 1.5, _ram_fire * 5.0))
	_kit.turn("FlapL", Vector3.UP, -DOOR_OPEN * _doors)
	_kit.turn("FlapR", Vector3.UP, DOOR_OPEN * _doors)
	var roar := 0.0
	if _overloading: # the furnace beats with the core's pulse, faster as the fuse burns
		var t := overload_fuse - _fuse_t
		roar = 1.0 + 0.8 * absf(sin(t * (6.0 + t * 4.0)))
	_kit.lamp("Boiler", maxf(0.3 + heat * 0.5, roar))       # the furnace
	_kit.lamp("Boiler", maxf(0.12 + heat * 0.8, roar), 1)   # the stacks

func _tick_overload(delta: float) -> void:
	if not _overloading and hp and hp.current_health / hp.max_health <= overload_at:
		_begin_overload()
	if is_instance_valid(_fuse_ring):
		_fuse_ring.visible = not hijacked # turned, its blast is no threat to the player
		if not hijacked:
			_fuse_ring.follow(global_position, _fuse_t / overload_fuse)
	if _emp_t > 0.0 or _launch_t > 0.0:
		return # an EMP or a throw holds the fuse where it was, as with the SEEKER's
	if _overloading:
		_fuse_t -= delta
		# Rising red pulse + accelerating beeps sell the countdown.
		if _glow_light:
			_glow_light.light_energy = 3.0 + 4.0 * absf(sin((overload_fuse - _fuse_t) * (6.0 + (overload_fuse - _fuse_t) * 4.0)))
		var close := target != null and is_instance_valid(target) \
			and global_position.distance_to(target.global_position) <= PRIME_REACH
		if close and not _primed:
			_primed = true
			var prime := PRIME * clampf(_reaction_mult, 0.85, 1.5)
			_fuse_t = minf(_fuse_t, prime)
			_pose(0.0, COIL_END, prime, 0.1) # it crouches over the furnace
			AudioBus.play_synth_at("charge", global_position, 4.0, 0.8)
		if _fuse_t <= 0.0:
			_detonate()

func _begin_overload() -> void:
	_overloading = true
	_fuse_t = overload_fuse
	# a wounded mauler RUNS. Multiply the LIVE move_speed, not _speed_mult — the
	# latter is folded into move_speed once at spawn (_sync_stats) and never re-read,
	# so a runtime bump to it does nothing. The _overloading latch makes this one-shot.
	move_speed *= 1.7
	_glow_light = OmniLight3D.new()
	_glow_light.light_color = Color(1.0, 0.2, 0.1)
	_glow_light.omni_range = 6.0
	add_child(_glow_light)
	_glow_light.position = Vector3(0, 1.2, 0)
	if not hijacked: # that one hurts robots, and rings itself in blue
		_fuse_ring = FuseRing.under(self, overload_radius, RING_COLOR)
	AudioBus.play_synth_at("overlord_glitch", global_position, -2.0, 0.7)

func _detonate() -> void:
	if state == State.DEAD:
		return
	AudioBus.play_synth_at("explosion", global_position, 0.0, 0.9)
	# Everyone inside the ring, not only the one it chased (co-op).
	var caught: Array[Node3D] = []
	if not hijacked:
		caught = GameState.players()
	if is_instance_valid(target) and not caught.has(target):
		caught.append(target)
	for who: Node3D in caught:
		if global_position.distance_to(who.global_position) > overload_radius:
			continue
		var d = who.get_node_or_null("Damageable")
		if d:
			d.apply_damage(overload_damage, self)
		if who.has_method("shake"):
			who.shake(0.6)
	hp.apply_damage(hp.max_health * 10.0, self) # takes itself out in the blast

## The base calls this in reach and off cooldown. It does not hit: it marks the
## floor under the target and starts the windup. An overloading MAULER does not
## pound at all (its charge ends in the blast).
func _perform_attack() -> void:
	if _overloading or pound != Pound.NONE or target == null or not is_instance_valid(target):
		return
	if global_position.distance_to(target.global_position) > attack_range * 1.1:
		return
	pound = Pound.WINDUP
	_windup_len = pound_windup()
	_pound_t = _windup_len
	_pound_at = _floor_under(target.global_position)
	_spawn_ring()
	_swung = false
	_pose(0.0, COIL_END, _windup_len - POUND_SWING, 0.1)
	AudioBus.play_synth_at("mech_step", global_position, 2.0, 0.5) # a low growl as it coils
	# Rock back onto its heels: the coil before the fists come down.
	var back := global_position - _pound_at
	back.y = 0.0
	if back.length() > 0.05:
		velocity += back.normalized() * 2.0

## True when nothing else has the body: an EMP, a throw, a stagger, the reward
## hack, a courier run and the overload all cancel a pound.
func _pound_free() -> bool:
	return not _overloading and _emp_t <= 0.0 and _launch_t <= 0.0 and reward_hack == "" \
			and courier_goal == null and state != State.STAGGER

## Drives the GROUND POUND. Returns true on a tick it moved the body itself.
func _tick_pound(delta: float) -> bool:
	if pound == Pound.NONE:
		return false
	if not _pound_free():
		_end_pound()
		return false
	_pound_t -= delta
	_decelerate()
	_apply_gravity(delta)
	move_and_slide()
	match pound:
		Pound.WINDUP:
			# It faces the mark, not the target: stepping out is off its line too.
			var to := _pound_at - global_position
			to.y = 0.0
			_face_dir(to.normalized(), delta)
			if is_instance_valid(_ring_fill):
				var k := clampf(1.0 - _pound_t / _windup_len, 0.02, 1.0)
				_ring_fill.scale = Vector3(k, 1.0, k)
			if not _swung and _pound_t <= POUND_SWING:
				_swung = true
				_pose(COIL_END, FISTS_DOWN, POUND_SWING, 0.0)
				AudioBus.play_synth_at("charge", global_position, -4.0, 1.5) # the fists go up
			if _pound_t <= 0.0:
				_slam()
		Pound.STUCK:
			if _pound_t <= 0.0:
				_end_pound()
	return true

## The fists land on the mark. Anyone still inside the ring is hit and thrown
## outward; a pound that hits nobody leaves the fists buried.
func _slam() -> void:
	_drop_ring()
	_ram_fire = 0.3
	var hit := false
	if target != null and is_instance_valid(target):
		var off := target.global_position - _pound_at
		if Vector2(off.x, off.z).length() <= POUND_RADIUS and absf(off.y) < 2.0:
			hit = true
			var d = target.get_node_or_null("Damageable")
			if d:
				d.apply_damage(slam_damage, self)
			if target is CharacterBody3D:
				var away := target.global_position - global_position
				away.y = 0.0
				(target as CharacterBody3D).velocity += away.normalized() * 8.0 + Vector3.UP * 2.5
			if target.has_method("shake"):
				target.shake(0.45)
	# Heave forward onto the mark (stopping short of standing on it).
	var to := _pound_at - global_position
	to.y = 0.0
	if to.length() > 1.4:
		var v := to.normalized() * attack_lunge_speed
		velocity.x = v.x
		velocity.z = v.z
	recoil = 1.0
	spawn_shockwave_ring(POUND_RADIUS, RING_COLOR, _pound_at + Vector3.UP * 0.1, false)
	AudioBus.play_synth_at("impact_metal", _pound_at, 2.0, 0.55)
	AudioBus.play_synth_at("explosion", _pound_at, -8.0, 1.4)
	_attack_timer = attack_cooldown
	if hit:
		pound = Pound.NONE # the clip's last frames stand it back up
	else:
		pound = Pound.STUCK
		_pound_t = POUND_STUCK
		# Bent over its buried fists: the clip all but stopped where they landed.
		_pose(FISTS_DOWN, FISTS_DOWN + 0.02, POUND_STUCK + 0.5, 0.0)

func _end_pound() -> void:
	pound = Pound.NONE
	_drop_ring()
	if _visual_root and _visual_root.has_method("release_hold"):
		_visual_root.release_hold()

## Plays POUND_CLIP from clip second `from` to `to` over `seconds`, held
## against idle and walk. A model without the clip does nothing.
func _pose(from: float, to: float, seconds: float, blend: float) -> void:
	if _visual_root and _visual_root.has_method("play_oneshot"):
		_visual_root.play_oneshot(POUND_CLIP, blend, (to - from) / maxf(seconds, 0.05), from)

## The floor under `at` (world layer), or `at` itself over a void.
func _floor_under(at: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.6, at - Vector3.UP * 4.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else at

## The telegraph: a red rim of POUND_RADIUS on the floor at the mark, and a
## disc inside it that grows to the rim as the windup runs out. Unshaded, so
## the heat is in the albedo (values over 1 bloom).
func _spawn_ring() -> void:
	_drop_ring()
	var parent := get_tree().current_scene if get_tree().current_scene else get_parent()
	if parent == null:
		return
	_ring = Node3D.new()
	_ring.add_to_group("telegraph_ring")
	_ring.set_meta("radius", POUND_RADIUS)
	parent.add_child(_ring)
	ReachRing.lay(_ring, _pound_at, POUND_RADIUS, 0.04)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = POUND_RADIUS - 0.14
	tm.outer_radius = POUND_RADIUS
	rim.mesh = tm
	rim.scale = Vector3(1.0, 0.15, 1.0)
	rim.material_override = _ring_material(Color(RING_COLOR.r * 3.0, RING_COLOR.g * 3.0, RING_COLOR.b * 3.0, 0.95))
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.add_child(rim)
	_ring_fill = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = POUND_RADIUS - 0.14
	cm.bottom_radius = POUND_RADIUS - 0.14
	cm.height = 0.02
	_ring_fill.mesh = cm
	_ring_fill.scale = Vector3(0.02, 1.0, 0.02)
	_ring_fill.material_override = _ring_material(Color(RING_COLOR.r * 1.6, RING_COLOR.g * 1.6, RING_COLOR.b * 1.6, 0.38))
	_ring_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.add_child(_ring_fill)

func _ring_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	return m

func _drop_ring() -> void:
	if is_instance_valid(_ring):
		_ring.queue_free()
	_ring = null
	_ring_fill = null

## The fists land when the ring on the floor is full (Groove).
func wind_up() -> float:
	return super.wind_up() + pound_windup()
