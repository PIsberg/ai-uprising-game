# @lat: [[levels-acts-1-3#Tool Use]]
class_name EnemyTerminator
extends EnemyBase
## Boss mech built around an imported glTF model (combat_robot.glb, a bipedal
## walker whose arms are rotary cannons). Heavily armored and fast, it hoses you
## with alternating bursts from the two cannons and charges a tracking green
## Optic Lance from its eye. The model is auto-fit at runtime: scaled to
## `target_height` and stood on the floor regardless of its authored
## scale/pivot. It has no rig: the GLB is cut offline into Body, gun arms,
## barrel clusters, thighs and shins (tools/blender/split_regions.py,
## cfg_combat_robot_limbs.json), and `_tick_rig` walks the legs the way it
## travels, pitches the cannons onto the target, spins the barrels through a
## burst and keeps the muzzles on the barrel tips. The script layers a heavy
## whole-body stomp bob + lean + recoil on the wrapper and a pulsing red eye light.
## At half health it OVERCLOCKS (its one phase, `boss_phase_marks`): faster on
## its feet, shorter gaps between longer bursts, the lance back sooner, the
## barrels spinning harder and the optic burning hot.
## The lance takes the difficulty tier through the robot's own multipliers
## (lance_cooldown, lance_windup): EASY rests it 12 s and charges 0.96 s, NORMAL
## 8.1 s and 0.69 s, HARD the authored 7.5 s and 0.6 s; overclocked that is 7.2,
## 4.9 and 4.5 s. It took no tier at all before (#369).

@export var hitscan_damage: float = 9.0
@export var burst_count: int = 6
@export var burst_interval: float = 0.08
@export var burst_spread_deg: float = 1.4
@export var tracer_scene: PackedScene
@export var muzzle_flash_scene: PackedScene
@export var target_height: float = 2.2   ## The model is scaled to this height (metres).
@export var model_yaw_deg: float = 180.0 ## Flip (0/180) if the model faces the wrong way.
@export var boss_name: String = "APEX ENDOFRAME" ## Shown on the HUD boss bar.
@export var boss_epithet: String = "ROTARY HUNTER-KILLER" ## Under the name on the intro card (BossPresence).
@export var preview: bool = false ## Codex/briefing showcase: idle on the spot, skip the eruption entrance (telegraph ring), boss bar + AI.

const ENTRANCE_FX := preload("res://scenes/fx/enemy_explosion.tscn")

# Eruption entrance: it starts buried this far under the deck, rumbles a beat
# (telegraph), then bursts up through the breaking floor and settles.
const RISE_DEPTH := 4.2
const TELEGRAPH_TIME := 0.75
const RISE_TIME := 0.9

# --- Optic Lance: a tracking green death-ray fired from the eye. It charges,
# then sweeps toward the player at a capped turn rate so you watch it close in;
# standing in it burns fast, but you can outrun it by strafing.
const BEAM_WINDUP := 0.6        ## eye charges green before firing
const BEAM_DURATION := 2.6      ## seconds the beam stays live
const BEAM_RANGE := 60.0
const BEAM_TICK := 0.18         ## damage cadence while it's on you
const BEAM_DAMAGE := 10.0
const BEAM_TURN := 1.5          ## rad/s sweep speed (ramps up when wounded)
const BEAM_COOLDOWN := 7.5
const BEAM_COLOR := Color(0.3, 1.0, 0.35)

@onready var _model: Node3D = $Model
@onready var _muzzle_l: Node3D = $MuzzleL
@onready var _muzzle_r: Node3D = $MuzzleR
@onready var _eye_glow: SpotLight3D = $EyeGlow
@onready var _eye: Node3D = $Eye

var _burst_remaining: int = 0
var _burst_timer: float = 0.0
var _fire_left_next: bool = false
var _walk_phase: float = 0.0
var _model_base_y: float = 0.0
var _entrance: float = 0.0          ## eye-blaze / power-up intensity, decays after the rise
# Rig (see _tick_rig).
const STRIDE := 2.6         ## Ground covered per full gait cycle (m).
const HIP_SWING := 0.42     ## Hip swing at full stride (rad).
const KNEE_FLEX := 0.6      ## Knee fold through the swing (rad).
const AIM_MAX := 0.6        ## Cannon pitch limit, up and down (rad).
const AIM_RATE := 2.5       ## Cannon pitch tracking (rad/s).
const SPIN_MAX := 30.0      ## Barrel spin while a burst is live (rad/s).
const SPIN_UP := 90.0       ## rad/s^2
const SPIN_DOWN := 14.0     ## rad/s^2
const KICK := 0.1           ## Cannon pitch kick per shot (rad).
const KICK_RECOVER := 1.2   ## rad/s
var _legs: Array = []  ## {"thigh", "shin", "hip", "knee", "side"}
var _guns: Array = []  ## {"arm", "barrel", "mesh", "muzzle", "shoulder", "axis", "tip", "side", "kick"}
var _rig_tried := false
var _stride_phase := 0.0
var _stride_amp := 0.0
var _stride_dir := Vector2(0.0, 1.0) ## travel direction (x right, y forward)
var _aim_pitch := 0.0
var _spin := 0.0
var _spin_angle := 0.0
# Eruption entrance state.
var _rising: bool = false
var _rise_t: float = 0.0
var _rise_target_y: float = 0.0     ## the floor height its feet settle at
var _breached: bool = false
var _telegraph: Node3D = null
# Optic Lance state.
var _beam: ElectricBeam = null
var _beam_windup: float = 0.0
var _beam_time: float = 0.0
var _beam_cd: float = BEAM_COOLDOWN * 0.5   ## first lance comes a few seconds in
var beam_cooldown: float = BEAM_COOLDOWN    ## the lance's live cooldown (OVERCLOCK shortens it)
var spin_max: float = SPIN_MAX              ## live barrel spin while bursting (OVERCLOCK raises it)
# OVERCLOCK: scales the live, already elite/difficulty-scaled stats once.
const OVERCLOCK_SPEED := 1.25
const OVERCLOCK_COOLDOWN := 0.7
const OVERCLOCK_BURST := 2
const OVERCLOCK_BEAM := 0.6
const OVERCLOCK_SPIN := 1.5
var _overclocked := false
var _beam_dir: Vector3 = Vector3.FORWARD

## The lance's rest on this tier. Only ever longer than authored: HARD's shorter
## cooldowns (0.75) and an elite's do not bring the lance back sooner.
func lance_cooldown() -> float:
	return beam_cooldown * clampf(_cooldown_mult, 1.0, 1.6)

## The green charge before the beam is live, stretched with the tier's reaction
## time (EASY's 2.0 is clamped to 1.6; never shorter than BEAM_WINDUP).
func lance_windup() -> float:
	return BEAM_WINDUP * clampf(_reaction_mult, 1.0, 1.6)
var _beam_tick_t: float = 0.0
var _beam_charge: float = 0.0               ## 0..1, drives the eye turning green

func _ready() -> void:
	super._ready()
	# Was 560 (toned down from 700 for FEEL — it hit too hard). But that left it
	# the weakest boss by ~3x, dying in ~5s — it read as an elite, not a boss.
	# Raise only the HP for a proper boss-length fight; its (already-toned) low
	# damage is unchanged, so it lasts longer without hitting harder.
	max_health = 900.0
	_beam_cd = lance_cooldown() * 0.5 # the tier's mults are set before add_child
	stagger_threshold = 200.0 # heavy boss: only big/sustained hits stagger it
	move_speed = 6.8
	turn_speed = 9.0
	sight_range = 40.0
	sight_angle_deg = 280.0 # relentless — sees you almost anywhere
	attack_range = 26.0
	preferred_range = 16.0
	attack_cooldown = 2.1  # slower burst cadence
	score_value = 1000
	hp.max_health = max_health
	hp.current_health = max_health
	hp.armor = 6.0
	# Off the signal, not an override, like the base's phase beat.
	hp.health_changed.connect(_check_overclock.unbind(2))
	flinch_knockback = 0.4 # near-immune to stagger
	# Deferred so the rig's bones have posed — the model is many bone-driven parts,
	# so the fit needs their posed world bounds, not rest-frame node transforms.
	# Hide it for that one frame so an unscaled flash never shows.
	if _model:
		_model.visible = false
	_fit_model.call_deferred()
	# Codex/briefing: stand idle on the dais — skip the eruption entrance (which
	# spawns a warning ring into the scene that would litter/stick in the viewer).
	# _fit_model (queued above) still runs to size + reveal the model.
	if preview:
		hp.invulnerable = true
		set_physics_process(false)
		return
	# Eruption entrance: bury it under the deck, then it bursts up through the
	# breaking floor. Invulnerable + held until it settles.
	_rise_target_y = global_position.y
	global_position.y -= RISE_DEPTH
	velocity = Vector3.ZERO
	_rising = true
	_rise_t = 0.0
	_breached = false
	_entrance = 1.0
	hp.invulnerable = true
	_do_entrance.call_deferred()

func _do_entrance() -> void:
	if not is_inside_tree(): # the level changed in the frame it spawned
		return
	GameState.announce_boss(self)
	AudioBus.play_synth_ui("eas_alert", -8.0)
	# A subterranean rumble building under the deck before it erupts.
	AudioBus.play_synth_at("mech_step", _breach_point(), 1.0, 0.5)
	_spawn_telegraph()

## Where the floor will break — directly above the buried boss, at deck level.
func _breach_point() -> Vector3:
	return Vector3(global_position.x, _rise_target_y, global_position.z)

## A pulsing fracture warning on the deck during the telegraph beat.
func _spawn_telegraph() -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.7
	tm.outer_radius = 2.7
	tm.rings = 24
	tm.ring_segments = 10
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.emission_enabled = true
	m.emission = Color(1.0, 0.32, 0.12)
	m.albedo_color = Color(1.0, 0.32, 0.12)
	tm.material = m
	ring.mesh = tm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(ring)
	ring.global_position = _breach_point() + Vector3(0, 0.06, 0)
	_telegraph = ring

## Telegraph rumble, then erupt up through the floor and settle.
func _process_rise(delta: float) -> void:
	_rise_t += delta
	velocity = Vector3.ZERO
	var buried_y := _rise_target_y - RISE_DEPTH
	if not _breached:
		# Buried: tremor in place, the warning ring pulses and tightens, dust ticks.
		global_position.y = buried_y + sin(_rise_t * 38.0) * 0.06
		var grow := clampf(_rise_t / TELEGRAPH_TIME, 0.0, 1.0)
		if _telegraph and is_instance_valid(_telegraph):
			var pulse := 0.6 + 0.4 * sin(_rise_t * 22.0)
			_telegraph.scale = Vector3.ONE * (1.0 - 0.25 * grow)
			var m := (_telegraph as MeshInstance3D).mesh.surface_get_material(0) as StandardMaterial3D
			if m:
				m.emission_energy_multiplier = 1.5 + 5.0 * grow * pulse
		# Building tremor handed to the player.
		for p in GameState.players():
			if p and p.has_method("shake"):
				p.shake(0.08 + 0.18 * grow)
		if _rise_t >= TELEGRAPH_TIME:
			_breach()
		return
	# Rising: punch up fast, easing into the settle.
	var t := clampf((_rise_t - TELEGRAPH_TIME) / RISE_TIME, 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - t, 3.0)
	global_position.y = buried_y + eased * RISE_DEPTH
	if t >= 1.0:
		_land_settle()

## The floor shatters and the boss erupts: debris, dust, crater, quake, hit-stop.
func _breach() -> void:
	_breached = true
	if _telegraph and is_instance_valid(_telegraph):
		_telegraph.queue_free()
	_telegraph = null
	var bp := _breach_point()
	var breach := FloorBreach.new()
	breach.radius = 2.9
	get_tree().current_scene.add_child(breach)
	breach.global_position = bp
	# Extra blast at the breach + a couple of scattered bursts.
	for i in 3:
		var fx := ENTRANCE_FX.instantiate()
		get_tree().current_scene.add_child(fx)
		(fx as Node3D).global_position = bp + Vector3(randf_range(-1.6, 1.6), 0.4, randf_range(-1.6, 1.6))
	AudioBus.play_synth_ui("eas_alert", -6.0)
	AudioBus.play_synth_at("explosion", bp, 6.0, 0.55)
	AudioBus.play_synth_at("mech_step", bp, 3.0, 0.7)
	GameState.hit_stop(0.12, 0.45)
	for p in GameState.players():
		if p and p.has_method("shake"):
			p.shake(2.2)

## Touchdown at deck level: a planted thud, then control returns.
func _land_settle() -> void:
	_rising = false
	global_position.y = _rise_target_y
	velocity = Vector3.ZERO
	hp.invulnerable = false
	AudioBus.play_synth_at("mech_step", global_position, 2.0, 0.85)
	for p in GameState.players():
		if p and p.has_method("shake"):
			p.shake(0.7)

## Scale the model to target_height and stand its feet at y=0, centred. The
## model is many bone-driven parts, so we merge every part's POSED world AABB
## (via global_transform, which reflects the skeleton) — a single part's local
## bounds would give a bogus fit. Run deferred so the rig has posed.
func _fit_model() -> void:
	if _model == null:
		return
	_model.scale = Vector3.ONE
	_model.rotation = Vector3.ZERO
	_model.position = Vector3.ZERO
	var meshes: Array = []
	_collect_model_meshes(_model, meshes)
	if meshes.is_empty():
		return
	var inv := _model.global_transform.affine_inverse()
	# Some imported mechs ship welded to a flat display slab. Measure each mesh in
	# MODEL space (post-transform) and hide any wide, flat, low-sitting slab so the
	# unit isn't standing on a floating grid in the level.
	var parts := {}
	var lowest := 1e9
	for mi in meshes:
		if mi.mesh == null:
			continue
		var p: AABB = inv * (mi.global_transform * mi.mesh.get_aabb())
		parts[mi] = p
		lowest = minf(lowest, p.position.y)
	for mi in parts:
		var p: AABB = parts[mi]
		var foot: float = maxf(p.size.x, p.size.z)
		var flat := p.size.y < foot * 0.16
		var low := p.position.y < lowest + maxf(0.2, p.size.y)
		if foot > 1.5 and flat and low:
			(mi as MeshInstance3D).visible = false
	var ab := AABB()
	var first := true
	for mi in parts:
		if not (mi as MeshInstance3D).visible:
			continue
		var part: AABB = parts[mi]
		if first:
			ab = part
			first = false
		else:
			ab = ab.merge(part)
	var h := ab.size.y
	if h > 0.001:
		var s := target_height / h
		_model.scale = Vector3(s, s, s)
		var c := ab.get_center()
		_model.position = Vector3(-c.x * s, -ab.position.y * s, -c.z * s)
	_model.rotation.y = deg_to_rad(model_yaw_deg)
	_model_base_y = _model.position.y
	_model.visible = true

func _collect_model_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node)
	for c in node.get_children():
		_collect_model_meshes(c, out)

func _process(delta: float) -> void:
	if state == State.DEAD:
		return
	# Eyes blaze through the eruption, then cool to their combat baseline.
	if not _rising and _entrance > 0.0:
		_entrance = maxf(0.0, _entrance - delta * 0.6)
	var speed := Vector2(velocity.x, velocity.z).length()
	_walk_phase += delta * (4.5 + speed * 1.8)
	var amp := clampf(speed / maxf(move_speed, 0.1), 0.0, 1.0)
	var prev_stride := _stride_phase
	_stride_phase = fposmod(_stride_phase + delta * speed / STRIDE * TAU, TAU)
	# The whole chassis rides the stride: it drops onto each planted foot, shifts
	# its weight over it, counter-twists, and hunches forward the faster it
	# closes; recoil rocks it back. The legs themselves are _tick_rig's.
	if _model:
		_model.position.y = _model_base_y - absf(sin(_stride_phase)) * amp * 0.05
		_model.rotation.x = amp * 0.10 - recoil * 0.12          # forward stomp hunch
		_model.rotation.z = sin(_stride_phase) * amp * 0.05     # lateral weight shift
		_model.rotation.y = deg_to_rad(model_yaw_deg) + sin(_stride_phase) * amp * 0.04  # torso counter-twist
	_tick_rig(delta)
	if _eye_glow:
		var flare := _entrance * 6.0 # eyes blaze brighter while powering up
		_eye_glow.light_energy = 4.0 + sin(_walk_phase * 2.5) * 1.5 + recoil * 6.0 + flare + _beam_charge * 10.0 + (4.0 if _overclocked else 0.0)
		# The optic shifts from its combat red to a hot green as the lance charges.
		_eye_glow.light_color = Color(1, 0.1, 0.1).lerp(BEAM_COLOR, _beam_charge)
	# A footfall boom as each foot plants (the stride's extremes).
	if amp > 0.15 and is_on_floor() and (cos(_stride_phase) > 0.0) != (cos(prev_stride) > 0.0):
		AudioBus.play_synth_at("mech_step", global_position, -2.0, randf_range(1.15, 1.3))

# ---------- rig: legs, gun arms, rotary barrels ----------

## Find the cut parts once _fit_model has scaled and revealed the model. Joints
## come from each part's body-frame bounds: the hip on top of the thigh, the
## knee on top of the shin, the shoulder at the gun arm's inboard edge, the
## barrel axis through the barrel cluster's centre.
func _setup_rig() -> void:
	if _model == null or not _model.visible:
		return
	_rig_tried = true
	var inv := global_transform.affine_inverse()
	var box := func(n: String) -> AABB:
		var mi := _model.find_child(n, true, false) as MeshInstance3D
		return inv * (mi.global_transform * mi.mesh.get_aabb()) if mi else AABB()
	for suffix in ["P", "N"]:
		var thigh := _model.find_child("Thigh" + suffix, true, false) as MeshInstance3D
		var shin := _model.find_child("Shin" + suffix, true, false) as MeshInstance3D
		var gun := _model.find_child("Gun" + suffix, true, false) as MeshInstance3D
		var barrel := _model.find_child("Barrel" + suffix, true, false) as MeshInstance3D
		if thigh == null or shin == null or gun == null or barrel == null:
			_legs.clear()
			_guns.clear()
			return
		var tb: AABB = box.call("Thigh" + suffix)
		var sb: AABB = box.call("Shin" + suffix)
		var side := signf(tb.get_center().x)
		_legs.append({"thigh": PartRig.entry(self, thigh), "shin": PartRig.entry(self, shin), "side": side,
			"hip": Vector3(tb.get_center().x, tb.end.y - 0.05, tb.get_center().z),
			"knee": Vector3(sb.get_center().x, sb.end.y - 0.05, sb.get_center().z)})
		var gb: AABB = box.call("Gun" + suffix)
		var bb: AABB = box.call("Barrel" + suffix)
		var inboard := gb.get_center().x - side * gb.size.x * 0.5
		# The tip, in the barrel mesh's own frame, so the muzzle follows the
		# barrel as drawn (chassis sway included).
		var tip := Vector3(bb.get_center().x, bb.get_center().y, bb.position.z)
		_guns.append({"arm": PartRig.entry(self, gun), "barrel": PartRig.entry(self, barrel), "mesh": barrel,
			"side": side, "kick": 0.0, "muzzle": _muzzle_l if side < 0.0 else _muzzle_r,
			"shoulder": Vector3(inboard, gb.get_center().y + gb.size.y * 0.2, gb.get_center().z + gb.size.z * 0.25),
			"axis": bb.get_center(),
			"tip": barrel.global_transform.affine_inverse() * global_transform * tip})

## Each frame: the legs step the way it is travelling (a strafe sidesteps),
## knees lifting each foot through its swing; the gun arms pitch onto the target
## and kick on each shot; the barrels spin up through a burst and wind down.
func _tick_rig(delta: float) -> void:
	if not _rig_tried:
		_setup_rig()
	if _legs.is_empty():
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	_stride_amp = move_toward(_stride_amp, clampf(speed / 3.0, 0.0, 1.0), delta * 4.0)
	# Travel direction in the body frame: forward runs pitch the hips, strafes
	# roll them, so each foot reaches the way it is going.
	var local := global_transform.basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	if speed > 0.1:
		_stride_dir = _stride_dir.lerp(Vector2(local.x, -local.z) / speed, minf(1.0, delta * 8.0))
	for leg in _legs:
		var side: float = leg["side"]
		var ph := _stride_phase + (0.0 if side > 0.0 else PI)
		var swing := sin(ph) * HIP_SWING * _stride_amp
		var hip_r := Basis(Vector3.RIGHT, swing * _stride_dir.y) * Basis(Vector3.BACK, swing * _stride_dir.x)
		var hip: Vector3 = leg["hip"]
		var thigh_lay := Transform3D(hip_r, hip - hip_r * hip)
		# The knee folds while the foot travels forward through the air.
		var flex := maxf(cos(ph), 0.0) * KNEE_FLEX * _stride_amp
		var knee: Vector3 = leg["knee"]
		PartRig.pose(leg["thigh"], thigh_lay)
		PartRig.pose(leg["shin"], thigh_lay * PartRig.turn(knee, Vector3.RIGHT, -flex))
	# Gun arms: pitch to the target's elevation from the shoulders.
	var want := 0.0
	if target != null and is_instance_valid(target) and state in [State.ALERT, State.CHASE, State.ATTACK]:
		var shoulder := global_transform * (_guns[0]["shoulder"] as Vector3)
		var to := target.global_position + Vector3.UP * 0.7 - shoulder
		want = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -AIM_MAX, AIM_MAX)
	_aim_pitch = move_toward(_aim_pitch, want, AIM_RATE * delta)
	# Barrels: spin up while a burst is live, wind down after.
	if _burst_remaining > 0:
		_spin = move_toward(_spin, spin_max, SPIN_UP * delta)
	else:
		_spin = move_toward(_spin, 0.0, SPIN_DOWN * delta)
	_spin_angle = fposmod(_spin_angle + _spin * delta, TAU)
	for g in _guns:
		g["kick"] = move_toward(float(g["kick"]), 0.0, KICK_RECOVER * delta)
		var sh: Vector3 = g["shoulder"]
		var arm_lay := PartRig.turn(sh, Vector3.RIGHT, _aim_pitch + float(g["kick"]))
		PartRig.pose(g["arm"], arm_lay)
		var spin := _spin_angle * float(g["side"]) # the pair counter-rotates
		PartRig.pose(g["barrel"], arm_lay * PartRig.turn(g["axis"], Vector3.BACK, spin))
		var muzzle: Node3D = g["muzzle"]
		if muzzle:
			muzzle.global_position = (g["mesh"] as MeshInstance3D).global_transform * (g["tip"] as Vector3)

func _drop_moves() -> void:
	_burst_remaining = 0 # counted down after super: an EMP'd APEX fired the rest of it

func _physics_process(delta: float) -> void:
	if _rising:
		_process_rise(delta)
		return
	_beam_cd = maxf(0.0, _beam_cd - delta)
	if base_owns_tick() and _beaming():
		_end_beam() # EMP'd or stunned by a HIJACK charge: the lance goes out
	# The lance owns the boss while it's charging/firing — planted, no bursts.
	if _beaming():
		_process_beam(delta)
		return
	super._physics_process(delta)
	if _burst_remaining > 0:
		_burst_timer -= delta
		if _burst_timer <= 0.0:
			_fire_one_shot()
			_burst_remaining -= 1
			_burst_timer = burst_interval

func _state_attack(delta: float) -> void:
	if target == null or not _can_see(target):
		set_state(State.CHASE)
		return
	_face_target(delta)
	var dist := global_position.distance_to(target.global_position)
	# Movement identity: unlike the planted siege bosses, the TERMINATOR is a fast,
	# agile hunter-killer — it circle-strafes the player at range, flanking and never
	# giving a clean shot, closing if you run and backing off if you crowd it. It
	# only plants for the Optic Lance windup (in _process_beam).
	if dist > preferred_range * 1.15:
		_move_toward(target.global_position, delta)   # run you down
	elif dist < preferred_range * 0.55:
		_move_toward(global_position + (global_position - target.global_position).normalized() * 4.0, delta) # give ground
	else:
		_combat_strafe(delta)                          # orbit and flank
	# Opening-seconds grace: still track/reposition, just don't start anything new.
	if GameState.attack_grace_active():
		return
	# Optic Lance when it's off cooldown and you're at a beam-able distance;
	# otherwise the dual-cannon burst.
	if _beam_cd <= 0.0 and dist >= 6.0 and dist <= BEAM_RANGE:
		_begin_beam()
		return
	if _attack_timer <= 0.0:
		_start_burst()
		_attack_timer = attack_interval()
		_bark_attack()

func _beaming() -> bool:
	return _beam_windup > 0.0 or _beam_time > 0.0

## Fire up the optic lance: a green charge, then a sweeping death-ray.
func _begin_beam() -> void:
	_beam_windup = lance_windup()
	_beam_time = 0.0
	_beam_tick_t = 0.0
	if target:
		_beam_dir = (target.global_position + Vector3.UP * 0.7 - _beam_origin()).normalized()
	if _beam == null:
		_beam = ElectricBeam.new()
		_beam.set_color(BEAM_COLOR)
		get_tree().current_scene.add_child(_beam)
	AudioBus.play_synth_at("plasma_fire", _beam_origin(), 2.0, 0.45)

func _beam_origin() -> Vector3:
	return _eye.global_position if _eye else global_position + Vector3.UP * 2.0

## Drive the charge + the tracking, damaging beam.
func _process_beam(delta: float) -> void:
	# Plant and keep turning the body toward the player so the sweep starts aimed.
	_decelerate()
	if not is_on_floor():
		_apply_gravity(delta)
	move_and_slide()
	if target and _can_see(target):
		_face_target(delta)

	var origin := _beam_origin()
	var aim_pt := (target.global_position + Vector3.UP * 0.7) if target else origin + _beam_dir
	var desired := (aim_pt - origin).normalized()

	# Charge phase: eye spins up green, beam not yet lethal.
	if _beam_windup > 0.0:
		_beam_windup -= delta
		_beam_charge = clampf(1.0 - _beam_windup / lance_windup(), 0.0, 1.0)
		_beam_dir = desired   # lock straight onto the player at ignition
		if _beam_windup <= 0.0:
			_beam_time = BEAM_DURATION
			AudioBus.play_synth_at("plasma_fire", origin, 4.0, 0.3)
		return

	# Firing: sweep the beam toward the player at a capped rate (faster when hurt).
	_beam_charge = 1.0
	_beam_time -= delta
	var ramp := 1.0 + (1.0 - hp.current_health / maxf(hp.max_health, 1.0)) * 1.2
	var max_step := BEAM_TURN * ramp * delta
	var ang := _beam_dir.angle_to(desired)
	if ang > 0.0001:
		_beam_dir = _beam_dir.slerp(desired, clampf(max_step / ang, 0.0, 1.0))

	# Trace the beam: world + player. Damage only when it actually lands on you.
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, origin + _beam_dir * BEAM_RANGE)
	q.collision_mask = 0b0000011
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	var end_point := origin + _beam_dir * BEAM_RANGE
	var on_player := false
	if not hit.is_empty():
		end_point = hit.position
		var col: Node = hit.collider
		on_player = col != null and col.is_in_group("player")
		_beam_tick_t -= delta
		if on_player and _beam_tick_t <= 0.0:
			var d: Node = col.get_node_or_null("Damageable")
			if d:
				d.apply_damage(BEAM_DAMAGE, self)
			_beam_tick_t = BEAM_TICK
	if _beam:
		_beam.update_beam(origin, end_point, true)
	if _beam_time <= 0.0:
		_end_beam()

func _end_beam() -> void:
	_beam_windup = 0.0
	_beam_time = 0.0
	_beam_charge = 0.0
	_beam_cd = lance_cooldown()
	if _beam:
		_beam.deactivate()

func _start_burst() -> void:
	_burst_remaining = burst_count
	_burst_timer = 0.0

func _fire_one_shot() -> void:
	if target == null or _muzzle_l == null or _muzzle_r == null:
		return
	recoil = 1.0
	var active := _muzzle_l if _fire_left_next else _muzzle_r
	_fire_left_next = not _fire_left_next
	for g in _guns:
		if g["muzzle"] == active:
			g["kick"] = KICK
	if muzzle_flash_scene:
		active.add_child(muzzle_flash_scene.instantiate())
	AudioBus.play_synth_at("drone_shot", active.global_position, -2.0, randf_range(0.85, 0.95))
	var origin := active.global_position
	var dir := (target.global_position + Vector3.UP * 0.7 - origin).normalized()
	# Inherent burst scatter + difficulty-driven inaccuracy.
	dir = scatter_aim(dir, burst_spread_deg)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 90.0)
	q.collision_mask = 0b0000011 # world + player
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	var end_point := origin + dir * 90.0
	if not hit.is_empty():
		end_point = hit.position
		var col: Node = hit.collider
		var d: Node = col.get_node_or_null("Damageable") if col else null
		if d:
			d.apply_damage(hitscan_damage, self)
	if tracer_scene:
		var tr := tracer_scene.instantiate()
		get_tree().current_scene.add_child(tr)
		if tr.has_method("setup"):
			tr.setup(origin, end_point)

func _perform_attack() -> void:
	_start_burst()

func _phase() -> int:
	return boss_phase()

func boss_phase_marks() -> Array:
	return [0.5]

## Crossing half health: OVERCLOCK, once. Scales the live stats (move_speed and
## attack_cooldown already carry elite/difficulty mults from _sync_stats), so a
## tougher APEX overclocks from where it stands. The roar, quake and banner are
## EnemyBase._boss_phase_beat's.
func _check_overclock() -> void:
	if _overclocked or boss_phase() < 2 or state == State.DEAD or hp.current_health <= 0.0:
		return
	_overclocked = true
	move_speed *= OVERCLOCK_SPEED
	attack_cooldown *= OVERCLOCK_COOLDOWN
	burst_count += OVERCLOCK_BURST
	beam_cooldown *= OVERCLOCK_BEAM
	_beam_cd = minf(_beam_cd, lance_cooldown() * 0.5)
	spin_max *= OVERCLOCK_SPIN
	AudioBus.play_synth_at("charge", global_position, 2.0, 1.6) # a rising overclock whine

func _on_died(source: Node) -> void:
	# Boss kill payoff: a camera kick + brief slow-mo before the base death.
	_beam_windup = 0.0
	_beam_time = 0.0
	_beam_charge = 0.0
	if is_instance_valid(_beam):
		_beam.queue_free()
		_beam = null
	for p in GameState.players():
		if p and p.has_method("shake"):
			p.shake(1.0)
	GameState.hit_stop(0.3, 0.45)
	super._on_died(source)

## Shoots on the tick its cooldown ends: no wind-up of the base's (Groove).
func wind_up() -> float:
	return 0.0
