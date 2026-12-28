# @lat: [[levels-act-6#Fewer Bits]]
# @lat: [[enemies#Archetype Roster]]
class_name EnemySmasher
extends EnemyBase
## BEHEMOTH-X — a colossal humanoid war-mech (the poster machine): towering steel
## chassis, heavy pauldrons, a blazing red chest reactor and visor, and two
## oversized fists. Unlike the artillery colossus, this one is a pure MELEE
## SMASHER: it charges the player down, hammers with an overhead fist-smash, and
## ground-slams a shockwave when you crowd it. Bring the boss bar + an entrance.
##
## Visuals: the high-detail "rusty_claws_robot" — a battered, clawed humanoid
## hulk (RobotModel auto-fits it to 10 m on $Model). It has no rig: the GLB is
## cut offline into Body / ArmP / ArmN / LegP / LegN
## (tools/blender/split_regions.py, cfg_rusty_claws_limbs.json) and
## `_tick_limbs` swings each limb about its joint: a heavy stride with the claws
## counter-swinging, and a pose per attack beat (a claw reared overhead for the
## smash, both overhead for the slam, cocked back then swept for the rake). The
## pulsing Reactor weak-point and the red visor spotlight are scene markers
## layered on top.

@export var boss_name: String = "BEHEMOTH-X"   ## Shown on the HUD boss bar.
@export var boss_epithet: String = "FOUNDRY BERSERKER" ## Under the name on the intro card (BossPresence).
@export var preview: bool = false ## Codex/briefing showcase: idle on the spot, skip the wake-roar entrance, boss bar + AI.

@export_group("Smash")
@export var smash_damage: float = 40.0
@export var smash_range: float = 9.0      ## Reach of the overhead fist-smash.
@export var smash_arc_deg: float = 70.0   ## Frontal cone the smash sweeps.
@export var smash_cooldown: float = 2.4
@export var smash_windup: float = 0.5

@export_group("Slam")
@export var slam_damage: float = 52.0
@export var slam_radius: float = 10.0
@export var slam_trigger_range: float = 7.0
@export var slam_cooldown: float = 6.0
@export var slam_windup: float = 0.55

@export_group("Charge")
@export var charge_speed: float = 13.0    ## Lunge speed used to close on a distant target.

@export_group("Claw Rake")
## Signature move that matches the clawed chassis: a rearing, screeching LUNGE that
## rakes its talons through you as it closes — a fast, mobile mid-range gap-closer
## distinct from the planted overhead hammer and the point-blank ground slam. This
## is what makes BEHEMOTH-X a berserker, not just a siege fist.
@export var rake_damage: float = 34.0
@export var rake_range: float = 18.0      ## Furthest distance it will commit a lunge-rake from.
@export var rake_reach: float = 4.6       ## Talon reach that connects mid-lunge.
@export var rake_arc_deg: float = 90.0    ## Frontal cone the rake sweeps.
@export var rake_speed: float = 23.0
@export var rake_cooldown: float = 5.5
@export var rake_windup: float = 0.42

@onready var _reactor: MeshInstance3D = $Reactor
@onready var _eye_light: SpotLight3D = $Head/Eye/EyeLight
@onready var _head: Node3D = $Head

var _glow_mat: StandardMaterial3D
var _walk_phase: float = 0.0
var _last_phase: int = 1

## Cooldown scale per phase (index = phase - 1), as on MANUS: a wounded BEHEMOTH
## swings, slams and rakes sooner. Until 2026-10-08 its phases only brightened
## the glow (tests/boss_phase_probe).
const PHASE_CD_MULT := [1.0, 0.8, 0.62]

var _smash_cd: float = 1.0
var _slam_cd: float = 3.0
var _smash_windup_t: float = 0.0
var _slam_windup_t: float = 0.0
var _rake_cd: float = 3.5
var _rake_windup_t: float = 0.0
var _rake_lunge_t: float = 0.0
var _rake_dir: Vector3 = Vector3.FORWARD
var _rake_hit: bool = false

## How many ways it can face and strike; 0 is any. Fewer once it was cast again with fewer bits
## (FewerBits): then its blows go along those ways, and between them is a place to stand.
var ways := 0:
	set(n):
		ways = n
		axis = 0
		rotation.y = rounded(rotation.y)
## With two ways: which of the two lines across the floor it is on, 0 or 1. Every blow changes it.
var axis := 0
var haste := 1.0 ## its cooldowns times this: fewer bits, quicker answers
const WAY_ARC := {8: 30.0, 4: 44.0, 2: 64.0} ## deg of floor a blow takes along one way

signal turned ## it snapped round to another of its ways

# Brief invulnerable "wake" roar before it engages.
var _wake: float = 1.4

# ---- limbs (see _tick_limbs) ----
const STRIDE := 6.0      ## Ground covered per full gait cycle (m).
const LEG_SWING := 0.34  ## Hip swing at full stride (rad).
const ARM_SWING := 0.5   ## Shoulder counter-swing at full stride (rad).
const STANCE := 0.07     ## Legs planted wide while it winds up a blow (rad).
## Shoulder poses per attack beat, (pitch, splay): pitch turns the arm about
## the body X axis (+ swings the claw forward and up, PI is straight overhead),
## splay rolls it outward.
const POSE_BRACE := Vector2(0.55, 0.2)        ## the off claw braced forward
const POSE_SMASH_UP := Vector2(3.4, 0.25)     ## right claw reared back over the head
const POSE_SMASH_DOWN := Vector2(0.95, 0.05)  ## ...hammered down in front
const POSE_SLAM_UP := Vector2(3.3, 0.35)      ## both claws overhead
const POSE_SLAM_DOWN := Vector2(0.45, 0.25)   ## ...pounded into the deck
const POSE_RAKE_BACK := Vector2(-0.9, 0.7)    ## cocked back and spread wide
const POSE_RAKE_SWEEP := Vector2(1.45, -0.3)  ## swept forward, talons crossing
const STRIKE_HOLD := 0.45 ## Seconds a strike pose holds before the stride takes over.
var _limbs: Array = [] ## {"entry", "pivot", "side" (-1 left, +1 right), "arm"}
var _limbs_tried := false
var _gait_phase := 0.0
var _gait_amp := 0.0
var _arm_pose: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO] ## held attack pose, [left, right]
var _pose_w := 0.0 ## 0 = the stride drives the arms, 1 = the attack pose does
var _strike_t := 0.0
var _strike_kind := ""
var _frame_t := 0.0

func _ready() -> void:
	super._ready()
	max_health = 3600.0
	stagger_threshold = 100000.0  # a behemoth is never stunlocked by small-arms
	move_speed = 3.0
	turn_speed = 2.2
	sight_range = 80.0
	sight_angle_deg = 300.0
	attack_range = 12.0
	preferred_range = 4.0          # it WANTS to be in your face
	attack_cooldown = smash_cooldown
	score_value = 3200
	head_radius = 0.65
	hp.max_health = max_health
	hp.current_health = max_health
	hp.armor = 8.0
	flinch_knockback = 0.0
	if eye == null:
		eye = get_node_or_null("Head/Eye")
	_glow_mat = preload("res://assets/materials/glow_red.tres").duplicate() as StandardMaterial3D
	if _reactor:
		_reactor.material_override = _glow_mat
	# Codex/briefing: idle on the dais — skip the wake-roar entrance + AI.
	if preview:
		_wake = 0.0
		hp.invulnerable = true
		set_physics_process(false)
		return
	hp.invulnerable = true
	_do_entrance.call_deferred()

## WAKE-SLAM entrance: BEHEMOTH-X boots up — reactor flares, a warning ring
## blooms on the foundry deck — then it rears and HAMMERS the floor, a molten
## double shock ring blasting out with a hit-stop. Unique to the melee behemoth
## (GOLIATH drops, PROMETHEUS folds, GROK erupts — BEHEMOTH quakes the deck).
func _do_entrance() -> void:
	if not is_inside_tree(): # the level changed in the frame it spawned
		return
	GameState.announce_boss(self)
	AudioBus.play_synth_ui("eas_alert", -6.0)
	# Beat 1 — it wakes: a subterranean rumble, the reactor flares white-hot, and
	# a molten warning ring charges on the deck under it.
	AudioBus.play_synth_at("mech_step", global_position, 3.0, 0.3)
	AudioBus.play_synth_at("servo_step_heavy", global_position, 2.0, 0.4)
	spawn_ground_warning(global_position, 6.5, 0.55, Color(1.0, 0.4, 0.12))
	recoil = 1.0 # spikes the reactor emission (see _process glow driver)
	for p in GameState.players():
		if p.has_method("shake"):
			p.shake(0.5)
	await get_tree().create_timer(0.55, false).timeout
	if state == State.DEAD:
		return
	# Beat 2 — WAKE-SLAM: it hammers the deck. Twin molten shock rings blast out,
	# a hard hit-stop and shake sell the impact.
	AudioBus.play_synth_at("explosion", global_position, 7.0, 1.0)
	AudioBus.play_synth_at("impact_metal", global_position, 3.0, 0.85)
	spawn_shockwave_ring(9.5, Color(1.0, 0.42, 0.14))
	spawn_shockwave_ring(5.0, Color(1.0, 0.6, 0.2))
	recoil = 1.0
	GameState.hit_stop(0.1, 0.5)
	for p in GameState.players():
		if p.has_method("shake"):
			p.shake(1.5)

func _phase() -> int:
	return boss_phase()

func boss_phase_marks() -> Array:
	return [0.66, 0.33]

## The phase's scale times the tier's. The tier only ever lengthens: HARD's
## shorter cooldowns (0.75) and an elite's do not stack onto the wounded x0.62,
## so HARD keeps the authored cadence. Until #147 no tier reached these three
## cooldowns at all (they are the boss's own, not attack_cooldown), and EASY met
## the same 1.49 s wounded smash as HARD; it is 2.38 s there now, 1.61 on NORMAL.
func _cd_mult() -> float:
	return float(PHASE_CD_MULT[_phase() - 1]) * clampf(_cooldown_mult, 1.0, 1.6) * haste

## A windup stretched with the tier's reaction time (EASY's 2.0 is clamped to
## 1.6: a 0.5 s smash windup is 0.8 s there, 0.58 on NORMAL; never shorter than
## authored). The ground warning and the reared pose last as long.
func _windup(authored: float) -> float:
	return authored * clampf(_reaction_mult, 1.0, 1.6)

# ---------- fewer ways to face ----------

## The nearest way to `yaw` that it has.
func rounded(yaw: float) -> float:
	if ways == 0:
		return yaw
	var step := TAU / ways
	var off := PI * 0.5 * axis if ways == 2 else 0.0
	return wrapf(roundf((yaw - off) / step) * step + off, -PI, PI)

func winding() -> bool:
	return _smash_windup_t > 0.0 or _slam_windup_t > 0.0 or _rake_windup_t > 0.0 or _rake_lunge_t > 0.0

## With few ways it does not turn, it snaps, and never while a blow is on its way: where the floor
## was lit is where it comes down.
func _face_dir(dir: Vector3, delta: float) -> void:
	if ways == 0:
		super(dir, delta)
		return
	if dir.length_squared() < 0.001 or winding():
		return
	var want := atan2(-dir.x, -dir.z)
	var on_way := absf(angle_difference(rotation.y, rounded(rotation.y))) < 0.01
	if on_way and absf(angle_difference(rotation.y, want)) < PI / ways + 0.08:
		return # a little past the middle between two ways, or it flickers there
	var yaw := rounded(want)
	if absf(angle_difference(rotation.y, yaw)) > 0.01:
		rotation.y = yaw
		turned.emit()

func _arc(authored: float) -> float:
	return minf(authored, WAY_ARC[ways]) if ways > 0 else authored

## The ways a blow goes, as turns from where it faces: ahead, with two ways behind it too, and the
## slam along all of them.
func lanes(slam := false) -> Array[float]:
	var out: Array[float] = [0.0]
	for i in range(1, ways if slam or ways == 2 else 0):
		out.append(TAU / ways * i)
	return out

## Whether a blow meets what is `to` away on the floor.
func _meets(to: Vector3, reach: float, arc_deg: float, slam := false) -> bool:
	to.y = 0.0
	if to.length() > reach:
		return false
	var off := (-global_transform.basis.z).signed_angle_to(to, Vector3.UP)
	return lanes(slam).any(func(turn: float) -> bool: return absf(angle_difference(off, turn)) <= deg_to_rad(arc_deg * 0.5))

func _light_lanes(reach: float, arc_deg: float, dur: float, slam := false) -> void:
	for turn in lanes(slam):
		StrikeZone.sector(self, reach, arc_deg, dur, Color(1.0, 0.22, 0.15), turn)

func _struck() -> void:
	if ways == 2:
		axis = 1 - axis

## How far a slam reaches: along a few ways it runs further than all round.
func slam_reach() -> float:
	return slam_radius * (1.0 if ways == 0 else 1.3)

func _process(delta: float) -> void:
	if state == State.DEAD:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	_walk_phase += delta * (2.0 + speed * 1.0)
	track_node_to_target(_head, delta, 60.0, 24.0, 3.0)
	var rage := 1.0 + float(_phase() - 1) * 0.8
	if _glow_mat:
		_glow_mat.emission_energy_multiplier = (4.0 + sin(_walk_phase * 2.0) * 1.5 + recoil * 7.0 + damage_heat * 6.0 + (5.0 if is_enraged() else 0.0)) * rage
	if _eye_light:
		_eye_light.light_energy = (3.0 + sin(_walk_phase * 2.5) * 1.0 + _wake * 4.0) * rage
	_tick_limbs(delta)

# ---------- limbs: stride + claw choreography ----------

## Find the limb parts and their joints once RobotModel's fit has landed (it
## hides the mesh until then). The offline cut runs through the shoulders and
## hips, so the top of each part's bounds is its joint.
func _setup_limbs() -> void:
	var model := get_node_or_null("Model")
	var body := model.find_child("Body", true, false) as MeshInstance3D if model else null
	if body == null or not body.is_visible_in_tree():
		return
	_limbs_tried = true
	var inv := rig_frame().affine_inverse()
	for n in ["ArmP", "ArmN", "LegP", "LegN"]:
		var mi := model.find_child(n, true, false) as MeshInstance3D
		if mi == null:
			continue
		var box: AABB = inv * (mi.global_transform * mi.mesh.get_aabb())
		var c := box.get_center()
		_limbs.append({"entry": PartRig.entry(self, mi), "side": signf(c.x), "arm": n.begins_with("Arm"),
			"pivot": Vector3(c.x, box.end.y - 0.3, c.z)})

## Each frame: the stride (cadence from ground speed, legs in opposition, each
## arm with the opposite leg, a footfall boom per planted foot) and, while an
## attack beat is under way, the claws eased into that beat's pose.
func _tick_limbs(delta: float) -> void:
	if not _limbs_tried:
		_setup_limbs()
	if _limbs.is_empty():
		return
	if ways > 0: # fewer frames, too: 16, 8 and 4 a second
		_frame_t += delta
		if _frame_t < 0.5 / ways:
			return
		delta = _frame_t
		_frame_t = 0.0
	var speed := Vector2(velocity.x, velocity.z).length()
	var prev := _gait_phase
	_gait_phase = fposmod(_gait_phase + delta * speed / STRIDE * TAU, TAU)
	_gait_amp = move_toward(_gait_amp, clampf(speed / 2.5, 0.0, 1.0), delta * 3.0)
	if _gait_amp > 0.2 and is_on_floor() and (sin(_gait_phase) > 0.0) != (sin(prev) > 0.0):
		AudioBus.play_synth_at("mech_step", global_position, 1.0, randf_range(0.55, 0.7))
	_strike_t = maxf(0.0, _strike_t - delta)
	var beat := _attack_beat()
	# +swing carries the right leg and the left arm forward.
	var swing := sin(_gait_phase) * _gait_amp
	var stride: Array[Vector2] = [Vector2(swing * ARM_SWING, 0.0), Vector2(-swing * ARM_SWING, 0.0)]
	if beat.is_empty():
		_pose_w = move_toward(_pose_w, 0.0, delta * 3.0)
	else:
		if _pose_w < 0.05: # ease in from wherever the stride has the arms
			_arm_pose = stride.duplicate()
		var k := 1.0 - exp(-float(beat[2]) * delta)
		_arm_pose[0] = _arm_pose[0].lerp(beat[0], k)
		_arm_pose[1] = _arm_pose[1].lerp(beat[1], k)
		_pose_w = move_toward(_pose_w, 1.0, delta * float(beat[2]))
	var planted := 0.0 if beat.is_empty() else STANCE
	for limb in _limbs:
		var side: float = limb["side"]
		var r: Basis
		if limb["arm"]:
			var i := 0 if side < 0.0 else 1
			var a: Vector2 = stride[i].lerp(_arm_pose[i], _pose_w)
			r = Basis(Vector3.RIGHT, a.x) * Basis(Vector3.BACK, a.y * side)
		else:
			r = Basis(Vector3.RIGHT, swing * LEG_SWING * side) * Basis(Vector3.BACK, planted * side)
		var pivot: Vector3 = limb["pivot"]
		PartRig.pose(limb["entry"], Transform3D(r, pivot - r * pivot))

## [left pose, right pose, ease rate] for the attack beat under way, or [] when
## none is: windups ease in, strikes snap.
func _attack_beat() -> Array:
	if _smash_windup_t > 0.0:
		return [POSE_BRACE, POSE_SMASH_UP, 9.0]
	if _slam_windup_t > 0.0:
		return [POSE_SLAM_UP, POSE_SLAM_UP, 9.0]
	if _rake_windup_t > 0.0:
		return [POSE_RAKE_BACK, POSE_RAKE_BACK, 12.0]
	if _rake_lunge_t > 0.0:
		return [POSE_RAKE_SWEEP, POSE_RAKE_SWEEP, 22.0]
	if _strike_t > 0.0:
		match _strike_kind:
			"smash":
				return [POSE_BRACE, POSE_SMASH_DOWN, 30.0]
			"slam":
				return [POSE_SLAM_DOWN, POSE_SLAM_DOWN, 30.0]
	return []

func _physics_process(delta: float) -> void:
	if _wake > 0.0:
		_wake -= delta
		velocity.x = move_toward(velocity.x, 0.0, 6.0)
		velocity.z = move_toward(velocity.z, 0.0, 6.0)
		_apply_gravity(delta)
		move_and_slide()
		if _wake <= 0.0:
			hp.invulnerable = false
		return
	if base_owns_tick(): # EMP'd or stunned by a HIJACK charge: the wind-up in flight is lost
		_rake_windup_t = 0.0
		_rake_lunge_t = 0.0
		_smash_windup_t = 0.0
		_slam_windup_t = 0.0
		if _visual_root:
			_visual_root.rotation.x = _visual_base_rot.x
		super._physics_process(delta)
		return
	# Phase change: the reactor flares (the roar, quake and banner are
	# EnemyBase._boss_phase_beat's).
	var ph := _phase()
	if ph != _last_phase:
		_last_phase = ph
		recoil = 1.0
	_smash_cd = maxf(0.0, _smash_cd - delta)
	_slam_cd = maxf(0.0, _slam_cd - delta)
	_rake_cd = maxf(0.0, _rake_cd - delta)
	# Claw-rake windup: rear back on its heels, talons raised, then launch.
	if _rake_windup_t > 0.0:
		_rake_windup_t -= delta
		_decelerate()
		_face_target(delta)
		if _visual_root:
			_visual_root.rotation.x = _visual_base_rot.x + 0.4 * minf(1.0, (_windup(rake_windup) - _rake_windup_t) * 4.0)
		if _rake_windup_t <= 0.0:
			_launch_rake()
		_apply_gravity(delta)
		move_and_slide()
		return
	# Claw-rake lunge: surge forward, talons out, raking anything in the arc.
	if _rake_lunge_t > 0.0:
		_rake_lunge_t -= delta
		if _visual_root:
			_visual_root.rotation.x = _visual_base_rot.x - 0.45 # lean into the slash
		_apply_gravity(delta)
		move_and_slide()
		_rake_check()
		if _rake_lunge_t <= 0.0:
			if _visual_root:
				_visual_root.rotation.x = _visual_base_rot.x
			velocity.x = 0.0
			velocity.z = 0.0
			_struck()
		return
	# Resolve in-flight windups.
	if _smash_windup_t > 0.0:
		_smash_windup_t -= delta
		_decelerate()
		_face_target(delta)
		if _smash_windup_t <= 0.0:
			_do_smash()
		_apply_gravity(delta)
		move_and_slide()
		return
	if _slam_windup_t > 0.0:
		_slam_windup_t -= delta
		_decelerate()
		if _slam_windup_t <= 0.0:
			_do_slam()
		_apply_gravity(delta)
		move_and_slide()
		return
	super._physics_process(delta)

func _state_attack(delta: float) -> void:
	if target == null or not _can_see(target):
		set_state(State.CHASE)
		return
	_face_target(delta)
	var dist := global_position.distance_to(target.global_position)
	# Crowded -> ground slam. In reach -> overhead smash. Otherwise charge in.
	# Opening-seconds grace: still charge into range, just don't land a hit yet.
	if not GameState.attack_grace_active():
		if _slam_cd <= 0.0 and dist <= slam_trigger_range and book_blow(_windup(slam_windup)):
			_begin_slam()
			_bark_attack()
			return
		if _smash_cd <= 0.0 and dist <= smash_range and book_blow(_windup(smash_windup)):
			_begin_smash()
			_bark_attack()
			return
		# Mid-range: lunge-rake to close the gap WITH a hit, instead of a plain charge.
		if _rake_cd <= 0.0 and dist > smash_range and dist <= rake_range and book_blow(_windup(rake_windup), RAKE_LUNGE):
			_begin_rake()
			_bark_attack()
			return
	if dist > smash_range * 0.85:
		_charge(delta)
	else:
		_decelerate()

## Barrel toward the target at charge speed to close melee distance fast.
func _charge(delta: float) -> void:
	var dir := target.global_position - global_position
	dir.y = 0.0
	if dir.length() < 0.05:
		return
	dir = dir.normalized()
	if ways > 0: # along its way, as a rook goes, and quicker
		dir = -global_transform.basis.z * (2.0 - haste)
	velocity.x = move_toward(velocity.x, dir.x * charge_speed, 18.0 * delta)
	velocity.z = move_toward(velocity.z, dir.z * charge_speed, 18.0 * delta)

# ---------- signature: claw rake lunge ----------

const RAKE_LUNGE := 0.42 ## s the lunge can connect

func _begin_rake() -> void:
	_rake_windup_t = _windup(rake_windup)
	_rake_cd = rake_cooldown * _cd_mult()
	_rake_hit = false
	recoil = 1.0
	AudioBus.play_synth_at("charge", global_position, -2.0, 1.3) # a rising shriek
	AudioBus.play_synth_at("overlord_glitch", global_position, -8.0, 1.6)
	# The strip of floor the lunge runs over, as wide as the talons reach.
	var lane := StrikeZone.lane(self, rake_speed * RAKE_LUNGE + rake_reach, rake_reach * sin(deg_to_rad(_arc(rake_arc_deg) * 0.5)), _rake_windup_t)
	if lane:
		lane.ahead = ways > 0

func _launch_rake() -> void:
	if target == null or not is_instance_valid(target):
		_rake_lunge_t = 0.0
		return
	var dir := target.global_position - global_position
	dir.y = 0.0
	if dir.length() < 0.05:
		return
	_rake_dir = dir.normalized() if ways == 0 else -global_transform.basis.z
	velocity = _rake_dir * rake_speed
	_rake_lunge_t = RAKE_LUNGE
	AudioBus.play_synth_at("mech_step", global_position, 3.0, 0.6)
	_claw_slash_fx()

## Checks the rake arc once per lunge frame; connects a single big talon hit.
func _rake_check() -> void:
	if _rake_hit:
		return
	for p in GameState.players():
		var to: Vector3 = (p as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() <= rake_reach and rad_to_deg(_rake_dir.angle_to(to)) <= _arc(rake_arc_deg) * 0.5:
			_rake_hit = true
			var d := p.get_node_or_null("Damageable")
			if d:
				d.apply_damage(rake_damage, self)
			if p.has_method("shake"):
				p.shake(0.9)
			if to.length() > 0.1 and "velocity" in p:
				p.velocity += to.normalized() * 11.0 + Vector3.UP * 3.5 # flung by the swipe
			AudioBus.play_synth_at("impact_metal", (p as Node3D).global_position, 0.0, 0.7)
			_claw_slash_fx()

## Three glowing talon streaks fanned across the swing — the visible claw slash.
func _claw_slash_fx() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.35, 0.2, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.25, 0.12)
	mat.emission_energy_multiplier = 7.0
	var centre := global_position - global_transform.basis.z * 3.2 + Vector3.UP * 4.2
	var right := global_transform.basis.x
	for i in 3:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.14, 5.5, 0.14) # a long thin slash streak
		bm.material = mat
		mi.mesh = bm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		scene.add_child(mi)
		mi.global_position = centre + right * (float(i) - 1.0) * 1.0
		mi.rotation = Vector3(0, 0, deg_to_rad(28.0)) # diagonal rake
		mi.rotation.y = rotation.y
		var tw := mi.create_tween().set_parallel(true)
		tw.tween_property(mi, "transparency", 1.0, 0.24) # fade the streak out
		tw.tween_property(mi, "scale", Vector3(1, 1.25, 1), 0.24)
		tw.chain().tween_callback(mi.queue_free)

# ---------- overhead fist-smash ----------

func _begin_smash() -> void:
	_smash_windup_t = _windup(smash_windup)
	_smash_cd = smash_cooldown * _cd_mult()
	recoil = 1.0  # flares the reactor
	AudioBus.play_synth_at("charge", global_position, -4.0, 0.7)
	# The claw goes up past the top of the screen for a player at its feet: the
	# floor says where it comes down.
	_light_lanes(smash_range, _arc(smash_arc_deg), _smash_windup_t)

func _do_smash() -> void:
	_strike_kind = "smash"
	_strike_t = STRIKE_HOLD
	AudioBus.play_synth_at("explosion", global_position, 2.0, 0.7)
	AudioBus.play_synth_at("mech_step", global_position, 3.0, 0.5)
	var fx := EXPLOSION.instantiate()
	get_tree().current_scene.add_child(fx)
	(fx as Node3D).global_position = global_position - global_transform.basis.z * smash_range * 0.5 + Vector3.UP * 0.5
	for p in GameState.players():
		# Frontal cone: the player must be ahead and within reach to eat the hammer.
		var to: Vector3 = (p as Node3D).global_position - global_position
		to.y = 0.0
		if _meets(to, smash_range, _arc(smash_arc_deg)):
			var d := p.get_node_or_null("Damageable")
			if d:
				d.apply_damage(smash_damage, self)
			if p.has_method("shake"):
				p.shake(0.9)
			if to.length() > 0.1 and "velocity" in p:
				p.velocity += to.normalized() * 9.0 + Vector3.UP * 3.0  # knock them back
	_struck()

# ---------- ground slam ----------

func _begin_slam() -> void:
	_slam_windup_t = _windup(slam_windup)
	_slam_cd = slam_cooldown * _cd_mult()
	recoil = 1.0
	AudioBus.play_synth_at("mech_step", global_position, 3.0, 0.4)
	if ways == 0:
		spawn_ground_warning(global_position, slam_radius, _slam_windup_t)
	else:
		_light_lanes(slam_reach(), _arc(360.0), _slam_windup_t, true)

func _do_slam() -> void:
	_strike_kind = "slam"
	_strike_t = STRIKE_HOLD
	AudioBus.play_synth_at("explosion", global_position, 4.0, 0.5)
	var fx := EXPLOSION.instantiate()
	get_tree().current_scene.add_child(fx)
	(fx as Node3D).global_position = global_position
	for p in GameState.players():
		var to: Vector3 = (p as Node3D).global_position - global_position
		if to.length() <= slam_reach() and (ways == 0 or _meets(to, slam_reach(), _arc(360.0), true)):
			var d := p.get_node_or_null("Damageable")
			if d:
				d.apply_damage(slam_damage, self)
			if p.has_method("shake"):
				p.shake(1.1)
	_struck()

# ---------- death ----------

func _on_died(source: Node) -> void:
	for p in GameState.players():
		if p.has_method("shake"):
			p.shake(1.5)
	GameState.hit_stop(0.25, 0.5)
	_spawn_death_explosions.call_deferred()
	super._on_died(source)

func _spawn_death_explosions() -> void:
	for i in 6:
		if not is_inside_tree():
			return
		var fx := EXPLOSION.instantiate()
		get_tree().current_scene.add_child(fx)
		(fx as Node3D).global_position = global_position + Vector3(randf_range(-3, 3), randf_range(0.5, 9.0), randf_range(-3, 3))
		AudioBus.play_synth_at("explosion", global_position, 2.0, randf_range(0.5, 0.8))
		await get_tree().create_timer(0.18, false).timeout
