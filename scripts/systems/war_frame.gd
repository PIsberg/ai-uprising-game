class_name WarFrame
# @lat: [[level-system#Lights Out]]
extends Node3D
## One of the 13 m frames asleep in the racks of Lights Out (DarkHall). In the dark
## its two spike stilts are columns. Once the lights are on it wakes, and anybody
## walking the nave gets the spike: it swings the leg up over them and topples its
## whole weight onto it.
##
## The raised leg is the warning, and so is the ring on the floor: the ring follows
## for FOLLOW s, a step ahead of whoever runs, stops, and the spike lands on it TELL s
## after it first showed: stop, or turn. Two
## of them have no rack: `march` walks them down the nave behind you.
## Visual and damage only, no body: the hall's racks are what you bump into.
## tests/war_frame_probe.

enum Phase {SLEEP, STAND, TELL_UP, FALL, STUCK, RISE, MARCH}

signal struck(at: Vector3, hit: bool)

const MODEL := preload("res://assets/models/robots/Stan.fbx")
const SKIN := preload("res://assets/models/robots/Stan_Texture.png")
const SIZE := 2.0
# Measured off the Kick clip at SIZE: the standing foot, and the other at the top of
# its swing. Tip the frame about the first until the second is on the floor.
const PIVOT_Z := -0.79
const KICK_AT := 0.68      ## share of the clip where the foot is highest
const FOOT := Vector3(-2.03, 4.6, 6.61)
const TIP := 0.545         ## radians of tipping that bring FOOT down
const REACH := 7.86        ## metres in front of the rack it then lands

const NEAR := 5.0
const FAR := 15.5
const TURN := 0.75         ## radians it can turn from its rack
const TELL := 1.2
const FOLLOW := 0.5
const FALL := 0.14
const STUCK := 0.6
const RISE := 0.8
const REST := 2.4
const APART := 0.45        ## s between two of them starting a swing: a rhythm, not a wall of rings
const HIT_R := 2.5
const HIT := 34.0
const ROBOT_HIT := 900.0
const STEP_R := 3.0
const STEP_HIT := 26.0
const EYE := Color(1.0, 0.16, 0.05)

var phase := Phase.SLEEP
var number := 0
var _t := 0.0
var _rest := 0.0
var _slide := 0.0
var _slide_to := 0.0
var _yaw := 0.0
var _yaw_to := 0.0
var _aim := Vector3.ZERO
var _walker: Node3D
var _tip: Node3D
var _ap: AnimationPlayer
var _sk: Skeleton3D
var _eyes: StandardMaterial3D
var _eye_light: OmniLight3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _pace := 0.0
var _step := 0
var _swings := 0
static var _last_swing := -10.0
var _until := 0.0
var _from := Vector3.ZERO
var _lane := 0.0
var fence := INF ## no spike comes down south of this z: the airlock holds

func _ready() -> void:
	add_to_group("war_frame")
	_walker = Node3D.new()
	add_child(_walker)
	_tip = Node3D.new()
	_tip.position.z = PIVOT_Z
	_walker.add_child(_tip)
	var m := MODEL.instantiate() as Node3D
	m.scale = Vector3.ONE * SIZE
	m.position.z = -PIVOT_Z
	_tip.add_child(m)
	var skin := StandardMaterial3D.new()
	skin.albedo_texture = SKIN
	skin.albedo_color = Color(0.62, 0.66, 0.68)
	skin.metallic = 0.35
	skin.roughness = 0.55
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = skin
	_ap = m.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_sk = m.find_child("Skeleton3D", true, false) as Skeleton3D
	_make_eyes()
	_make_ring()
	_nod()

## Asleep: standing, arms hanging, chin on its chest.
func _nod() -> void:
	_ap.play("Idle")
	_ap.seek(0.0, true)
	_ap.stop(true)
	for b: Array in [["Neck", 0.35], ["Head", 0.45], ["Chest", 0.12]]:
		var i := _sk.find_bone(b[0])
		if i >= 0:
			_sk.set_bone_pose_rotation(i, _sk.get_bone_pose_rotation(i) * Quaternion(Vector3.RIGHT, b[1]))

func _make_eyes() -> void:
	_eyes = StandardMaterial3D.new()
	_eyes.albedo_color = Color(0.02, 0.02, 0.02) # shaded: an unshaded one has no emission
	_eyes.roughness = 0.2
	_eyes.emission_enabled = true
	_eyes.emission = EYE
	_eyes.emission_energy_multiplier = 0.0
	var on := BoneAttachment3D.new()
	on.bone_name = "Head"
	_sk.add_child(on)
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 16
	ball.rings = 8
	for s: float in [-1.0, 1.0]:
		var e := MeshInstance3D.new()
		e.mesh = ball
		e.material_override = _eyes
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.set_meta("side", s)
		on.add_child(e)
	_eye_light = OmniLight3D.new()
	_eye_light.light_color = EYE
	_eye_light.omni_range = 9.0
	_eye_light.light_energy = 0.0
	_eye_light.visible = false
	on.add_child(_eye_light)
	_seat_eyes.call_deferred(on)

## The two lenses sit in the head's own sockets, whatever way its bone points.
func _seat_eyes(on: BoneAttachment3D) -> void:
	if not is_instance_valid(on) or not on.is_inside_tree():
		return
	for c in on.get_children():
		var n := c as Node3D
		n.global_basis = global_basis.orthonormalized() * Basis.from_scale(Vector3.ONE * 0.66)
		var side: float = n.get_meta("side", 0.0)
		n.global_position = on.global_position + global_basis * Vector3(side * 0.55, 0.78, 0.98)

func _make_ring() -> void:
	_ring = MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = HIT_R - 0.22
	t.outer_radius = HIT_R
	t.rings = 40
	t.ring_segments = 6
	_ring.mesh = t
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(1.0, 0.25, 0.08, 0.9)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(1.0, 0.25, 0.08)
	_ring_mat.emission_energy_multiplier = 2.6
	_ring.material_override = _ring_mat
	_ring.scale.y = 0.25
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.top_level = true
	_ring.visible = false
	add_child(_ring)

# ---------- waking ----------

func wake() -> void:
	if phase != Phase.SLEEP:
		return
	phase = Phase.STAND
	_rest = randf_range(0.2, 0.9)
	_eye_light.visible = true
	var tw := create_tween()
	tw.tween_property(_eyes, "emission_energy_multiplier", 6.0, 0.12)
	tw.parallel().tween_property(_eye_light, "light_energy", 5.0, 0.12)
	tw.tween_property(_eyes, "emission_energy_multiplier", 0.4, 0.1)
	tw.tween_property(_eyes, "emission_energy_multiplier", 4.0, 0.3)
	_ap.play("Idle", 0.9)
	_ap.seek(randf() * 2.0)
	AudioBus.play_synth_at("servo_step_heavy", global_position + Vector3.UP * 8.0, 2.0, 0.6)

## Down the nave to `z`, `pace` metres a second, in the lane at `x`: it is in it
## after the first ten metres.
func march(z: float, pace: float, x: float = INF) -> void:
	wake()
	phase = Phase.MARCH
	_until = z
	_pace = pace
	_from = global_position
	_lane = x if is_finite(x) else global_position.x
	_step = 0
	_t = 0.0
	_ap.play("Walk", 0.4, pace / 13.0) # the clip covers 13 m/s at this size

func awake() -> bool:
	return phase != Phase.SLEEP

# ---------- the spike ----------

func _prey() -> Node3D:
	return GameState.nearest_player(global_position)

## The mark `t` seconds from now is within the leg's reach and the rack's turn.
func can_reach(at: Vector3) -> bool:
	var o := to_local(Vector3(at.x, global_position.y, at.z))
	var d := Vector2(o.x, o.z).length()
	return at.z < fence and o.z > 0.0 and d > NEAR and d < FAR and absf(atan2(o.x, o.z)) < TURN

func _track(at: Vector3) -> void:
	_aim = Vector3(at.x, global_position.y, at.z)
	var o := to_local(_aim)
	var d := Vector2(o.x, o.z).length()
	var ahead := sqrt(maxf(1.0, d * d - FOOT.x * FOOT.x))
	_slide_to = ahead - REACH
	_yaw_to = atan2(o.x, o.z) - atan2(FOOT.x, ahead)

func tell_time() -> float:
	return TELL

## A number per swing.
func _aim_id() -> int:
	return _swings

func _physics_process(delta: float) -> void:
	_t += delta
	match phase:
		Phase.STAND:
			_rest -= delta
			_ease_home(delta)
			var p := _prey()
			var free: bool = absf(GameState.game_time() - _last_swing) > APART
			if _rest <= 0.0 and free and p and p.get("_dead") != true and can_reach(p.global_position):
				_raise(p)
		Phase.TELL_UP:
			var p := _prey()
			if _t < FOLLOW and p:
				var v: Vector3 = p.get("velocity") if "velocity" in p else Vector3.ZERO
				# Where you will be when it lands: to run straight on is to run under it.
				for lead: float in [1.0, 0.6, 0.0]:
					var to := p.global_position + Vector3(v.x, 0, v.z) * (TELL + FALL - _t) * lead
					if can_reach(to):
						_track(to)
						break
			var k := clampf(_t / (TELL * 0.7), 0.0, 1.0)
			_ap.seek(_ap.get_animation("Kick").length * KICK_AT * ease(k, 0.6), true)
			_place(delta * 7.0)
			_ring.global_position = _aim + Vector3.UP * 0.12
			_ring_mat.albedo_color.a = 0.35 + 0.6 * (1.0 if _t > FOLLOW else 0.5 + 0.5 * sin(_t * 30.0))
			if _t >= TELL:
				_go(Phase.FALL)
		Phase.FALL:
			_place(1.0)
			_tip.rotation.x = TIP * pow(clampf(_t / FALL, 0.0, 1.0), 2.0)
			if _t >= FALL:
				_land()
		Phase.STUCK:
			if _t >= STUCK:
				_go(Phase.RISE)
		Phase.RISE:
			var k := clampf(_t / RISE, 0.0, 1.0)
			_tip.rotation.x = TIP * (1.0 - smoothstep(0.0, 1.0, k))
			_ap.seek(_ap.get_animation("Kick").length * KICK_AT * (1.0 - smoothstep(0.3, 1.0, k)), true)
			if k >= 1.0:
				_rest = REST
				_ap.play("Idle", 0.3)
				_go(Phase.STAND)
		Phase.MARCH:
			_tramp(delta)

func _go(p: Phase) -> void:
	phase = p
	_t = 0.0

func _raise(p: Node3D) -> void:
	_swings += 1
	_last_swing = GameState.game_time()
	_track(p.global_position)
	_go(Phase.TELL_UP)
	_ap.play("Kick")
	_ap.pause()
	_ring.visible = true
	AudioBus.play_synth_at("charge", global_position + Vector3.UP * 4.0, 2.0, 0.55)

func _place(k: float) -> void:
	k = clampf(k, 0.0, 1.0)
	_slide = lerpf(_slide, _slide_to, k)
	_yaw = lerpf(_yaw, _yaw_to, k)
	_walker.rotation.y = _yaw
	_walker.position = Vector3(sin(_yaw), 0, cos(_yaw)) * _slide

func _ease_home(delta: float) -> void:
	_slide_to = 0.0
	_yaw_to = 0.0
	_place(delta * 1.2)

func _land() -> void:
	_tip.rotation.x = TIP
	_go(Phase.STUCK)
	_ring.visible = false
	struck.emit(_aim, _blow(_aim, HIT_R, HIT))

## Everything under it. True when it was a player.
func _blow(at: Vector3, r: float, dmg: float) -> bool:
	AudioBus.play_synth_at("impact_metal", at, 5.0, 0.35)
	AudioBus.play_synth_at("mech_step", at, 4.0, 0.4)
	GameState.shake_players(at, 30.0, 0.6)
	_dust(at)
	var hit := false
	for p in GameState.players():
		var o: Vector3 = p.global_position - at
		if Vector2(o.x, o.z).length() < r and o.y < 3.5 and p.get("_dead") != true:
			var d := p.get_node_or_null("Damageable") as Damageable
			if d:
				d.apply_damage(dmg, self, false, at + Vector3.UP, true)
			if "velocity" in p:
				var out := Vector3(o.x, 0, o.z).normalized() if Vector2(o.x, o.z).length() > 0.2 else global_basis.z
				p.set("velocity", out * 9.0 + Vector3.UP * 5.0)
			hit = true
	for e in get_tree().get_nodes_in_group("enemy"):
		var n := e as Node3D
		if n == null or Vector2(n.global_position.x - at.x, n.global_position.z - at.z).length() > r + 0.6:
			continue
		var d := n.get_node_or_null("Damageable") as Damageable
		if d and d.current_health > 0.0:
			d.apply_damage(ROBOT_HIT, GameState.primary_player(), false, at + Vector3.UP * 3.0, true)
			if d.current_health <= 0.0:
				GameState.note_environmental_kill("impact", n.global_position)
	for c in get_tree().get_nodes_in_group("crushable"):
		var n := c as Node3D
		if Vector2(n.global_position.x - at.x, n.global_position.z - at.z).length() < r + 0.8:
			n.call("crush")
	return hit

func _tramp(delta: float) -> void:
	var dir := signf(_until - global_position.z)
	global_position.z += dir * _pace * delta
	var over := clampf(absf(global_position.z - _from.z) / 10.0, 0.0, 1.0)
	var was := global_position.x
	global_position.x = lerpf(_from.x, _lane, smoothstep(0.0, 1.0, over))
	rotation.y = atan2(global_position.x - was, dir * _pace * delta) if delta > 0.0 else rotation.y
	# A foot comes down twice a cycle of the slowed clip.
	var cycle := _ap.get_animation("Walk").length / maxf(0.05, _pace / 13.0)
	if int(_t / (cycle * 0.5)) > _step:
		_step += 1
		var side := FOOT.x if _step % 2 == 0 else -FOOT.x
		var hit := _blow(to_global(Vector3(side, 0, 1.2)), STEP_R, STEP_HIT)
		struck.emit(global_position, hit)
	if absf(_until - global_position.z) < 0.2:
		_ap.play("Idle", 0.5)
		_go(Phase.STAND)

func _dust(at: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 26
	p.lifetime = 0.9
	p.direction = Vector3.UP
	p.spread = 85.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 8.0
	p.gravity = Vector3(0, -9, 0)
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.4
	var m := SphereMesh.new()
	m.radial_segments = 6
	m.rings = 3
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(0.55, 0.54, 0.5)
	m.material = mt
	p.mesh = m
	p.top_level = true
	add_child(p)
	p.global_position = at + Vector3.UP * 0.1
	p.emitting = true
	p.finished.connect(p.queue_free)

func _kill_label() -> String:
	return "WAR-FRAME"
