class_name EnemySpider
extends EnemyBase
## Medium, fast, ground-hugging spider drone. Scuttles up to the player and bites
## in melee with a short lunge. Visuals are the imported "Trilobite" walker (a
## flat disc on two digitigrade legs; RobotModel on $Model drives the
## Run/Attack clips). The coil, the spring, the flight, the landing and the
## scuttle's freeze pose the chassis through CrawlerPounce (tests/
## crawler_pounce_probe): it used to go through all of them stiff as a
## board, with only the eye flaring.

## The body kit (kit_spider.glb, spider.tscn only): six more legs round the
## disc that walk in two alternating threes, fangs that spread for the pounce
## and close on the bite, and an abdomen that lifts. In the wind-up the front
## pair rears, a spider's own threat display; dead, the legs curl under.
const LEG_AZ := [28.0, 78.0, 148.0] ## deg from ahead, per pair (left, right)
const STRIDE := 1.5         ## m of ground per leg cycle
const LEG_SWING := 0.42     ## rad fore and aft at speed
const LEG_LIFT := 0.38      ## rad the swinging foot comes up
const REAR := 1.0           ## rad the front pair rears in the wind-up
const LEG_RATE := 16.0      ## 1/s
const CURL := -1.0          ## rad the legs fold under when it dies
const FANG_OPEN := 0.55
const FANG_SHUT := -0.2

@export var bite_damage: float = 20.0
@export var lunge_speed: float = 13.5

@export_group("Leap")
@export var leap_windup: float = 0.45 ## Telegraph time before it springs (your window to shoot).
@export var leap_cooldown: float = 3.2
@export var leap_min: float = 4.0 ## Won't leap closer than this…
@export var leap_max: float = 16.0 ## …or further than this.
@export var leap_h_speed: float = 13.0
@export var leap_up: float = 7.5

var _leaping: bool = false
var _leap_time: float = 0.0
var _windup: float = 0.0
var _leap_cd: float = 0.0

# Spider scuttle: real spiders dart, freeze to "assess", then dart again, rather
# than gliding in a straight line. This cycles a short fast dash and a brief
# motionless pause while it's pursuing at range (it still commits up close).
var _scuttle_t: float = 0.0
var _assessing: bool = false
var _frozen: bool = false ## this tick's assess freeze (the Look clip)
var _pounce: CrawlerPounce
var _kit: BodyKit
var _gait: float = randf() * TAU
var _leg_yaw := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _leg_lift := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _hold_yaw := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]  ## the wind-up, flight or death pose, eased into
var _hold_lift := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _walk: float = 0.0 ## 0 standing to 1 stepping, eased
var _fang: float = 0.0
var _tail: float = 0.0


func _ready() -> void:
	super._ready()
	# A darting harasser: tougher than it looks (takes a few hits now) and fast
	# enough that the challenge is tracking it as it strafes and leaps, not
	# out-damaging it.
	max_health = 42.0
	move_speed = 11.0
	turn_speed = 14.0
	sight_range = 34.0
	sight_angle_deg = 300.0 # many eyes — near-omnidirectional awareness
	attack_range = 2.6
	preferred_range = 1.3
	attack_cooldown = 0.8
	score_value = 120
	hp.max_health = max_health
	hp.current_health = max_health
	_pounce = CrawlerPounce.new(self)
	_kit = ($Model as RobotModel).body_kit if get_node_or_null("Model") is RobotModel else null

# Leap-pounce: scuttles up, crouches into a brief telegraphed windup, then springs
# in a ballistic arc at the player. The whole pounce is the threat — and the shot
# window. Falls back to the base ground AI when not leaping.
func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return
	_frozen = false
	if base_owns_tick(): # EMP'd, thrown, hijacked: no wind-up or pounce lands
		_windup = 0.0
		_leaping = false
		super._physics_process(delta)
		return
	_leap_cd = maxf(0.0, _leap_cd - delta)
	if _leaping:
		_apply_gravity(delta)
		move_and_slide()
		_update_hit_react(delta) # the pounce posture rides the Model node's nudges
		_leap_time += delta
		if (is_on_floor() and _leap_time > 0.2) or _leap_time > 2.5:
			_leaping = false
			_leap_cd = tier_rest(leap_cooldown)
			_bite_if_close()
		return
	if _windup > 0.0:
		_windup -= delta
		_decelerate()
		_face_target(delta)
		_apply_gravity(delta)
		move_and_slide()
		_update_hit_react(delta)
		if _windup <= 0.0:
			_launch_leap()
		return
	# Scuttle cadence: while pursuing at range, dart for a beat then freeze to
	# assess. Skip it up close (let it press the bite) and when not engaged.
	if target and is_instance_valid(target) and is_on_floor() \
			and (state == State.CHASE or state == State.ALERT) \
			and global_position.distance_to(target.global_position) > attack_range * 1.5:
		_scuttle_t -= delta
		if _scuttle_t <= 0.0:
			_assessing = not _assessing
			_scuttle_t = randf_range(0.18, 0.34) if _assessing else randf_range(0.45, 0.8)
		if _assessing:
			_frozen = true
			_decelerate()
			_face_target(delta)
			_apply_gravity(delta)
			move_and_slide()
			_update_hit_react(delta)
			# Still allow a leap to interrupt the freeze if the spacing is right.
			if _leap_cd <= 0.0:
				var ld := global_position.distance_to(target.global_position)
				if ld >= leap_min and ld <= leap_max and _can_see(target):
					_begin_windup()
			return
	super._physics_process(delta)
	# Consider springing from range.
	if target and _leap_cd <= 0.0 and is_on_floor():
		var dist := global_position.distance_to(target.global_position)
		if dist >= leap_min and dist <= leap_max and _can_see(target):
			_begin_windup()

func _begin_windup() -> void:
	_windup = tier_tell(leap_windup)
	AudioBus.play_synth_at("broadcast_blip", global_position, -2.0, 0.6)

func _launch_leap() -> void:
	if target == null:
		return
	_leaping = true
	_leap_time = 0.0
	var dir := target.global_position - global_position
	dir.y = 0.0
	dir = dir.normalized()
	velocity.x = dir.x * leap_h_speed
	velocity.z = dir.z * leap_h_speed
	velocity.y = leap_up
	AudioBus.play_synth_at("mech_step", global_position, 0.0, 1.6)

func _bite_if_close() -> void:
	if target == null:
		return
	if global_position.distance_to(target.global_position) <= attack_range * 1.6:
		var d = target.get_node_or_null("Damageable")
		if d:
			d.apply_damage(bite_damage, self)
		recoil = 1.0 # the Attack clip: the disc tips onto the bite
		AudioBus.play_synth_at("impact_metal", global_position, -1.0, 1.4)

## The phase the chassis is posed for (CrawlerPounce.tick).
func _pounce_phase() -> String:
	if _leaping:
		return "flight"
	if _windup > 0.0:
		return "windup"
	if _frozen:
		return "assess"
	return "ground"

func _tick_kit(delta: float) -> void:
	if _kit == null:
		return
	var lv := global_transform.basis.inverse() * velocity
	var speed := Vector2(lv.x, lv.z).length()
	var phase := "dead" if state == State.DEAD else _pounce_phase()
	var walk := clampf(speed / 4.0, 0.0, 1.0) if phase == "ground" else 0.0
	_gait = wrapf(_gait + speed / STRIDE * TAU * delta, 0.0, TAU)
	var ease_in := 1.0 - exp(-LEG_RATE * delta)
	# The poses ease in; the steps go on top as they are. Eased with the rest they
	# lagged behind their own cycle and swung a third of the arc at full speed.
	_walk = lerpf(_walk, walk, ease_in)
	for i in 6:
		var pair := i >> 1
		var s := -1.0 if i % 2 == 0 else 1.0
		var ph := _gait + (PI if (pair + i) % 2 == 0 else 0.0)
		var step_yaw := LEG_SWING * cos(ph) * _walk * (-1.0 if lv.z > 0.5 else 1.0) # + is toward the front
		var step_lift := LEG_LIFT * maxf(0.0, -sin(ph)) * _walk
		var yaw := 0.0
		var lift := 0.0
		match phase:
			"windup":
				lift = REAR if pair == 0 else -0.08 # braced on the rest
				yaw = 0.15 if pair == 0 else 0.0
			"flight":
				lift = 0.6 if pair == 0 else 0.35
				yaw = 0.3 if pair == 0 else -0.45 # reaching ahead, trailing behind
			"dead":
				lift = CURL
		_hold_yaw[i] = lerpf(_hold_yaw[i], yaw, ease_in)
		_hold_lift[i] = lerpf(_hold_lift[i], lift, ease_in)
		_leg_yaw[i] = float(_hold_yaw[i]) + step_yaw
		_leg_lift[i] = float(_hold_lift[i]) + step_lift
		var az := deg_to_rad(LEG_AZ[pair])
		var along := Vector3(sin(az) * s, 0.0, -cos(az))
		_kit.pose("Leg%d" % i, Basis(Vector3.UP, s * float(_leg_yaw[i])) * Basis(along.cross(Vector3.UP).normalized(), _leg_lift[i]))
	var open := FANG_OPEN if phase in ["windup", "flight"] else 0.0
	if recoil > 0.4:
		open = FANG_SHUT
	_fang = move_toward(_fang, open, delta * (14.0 if open < _fang else 5.0))
	_kit.turn("FangL", Vector3.UP, _fang)
	_kit.turn("FangR", Vector3.UP, -_fang)
	_tail = lerpf(_tail, 0.4 if phase == "windup" else 0.0, 1.0 - exp(-8.0 * delta))
	_kit.turn("Abdomen", Vector3.RIGHT, -_tail + 0.05 * sin(_gait * 2.0) * walk)
	if state == State.DEAD:
		return # RobotModel fades the lamps
	var hot := 1.0 if phase in ["windup", "flight"] else 0.0
	_kit.lamp("FangL", 0.3 + hot * 1.4)
	_kit.lamp("FangR", 0.3 + hot * 1.4)
	_kit.lamp("Eyes", 0.7 + hot)
	_kit.lamp("Abdomen", 0.5 + hot * 1.2)

func _process(delta: float) -> void:
	_tick_kit(delta)
	if state == State.DEAD:
		return
	if _pounce:
		_pounce.tick(delta, _pounce_phase())
	# Eye light flares bright during the windup — the tell to time your shot.
	var lamp := get_node_or_null("EyeLight") as OmniLight3D
	if lamp:
		var goal := 5.0 if _windup > 0.0 else 1.4
		lamp.light_energy = move_toward(lamp.light_energy, goal, delta * 30.0)


func _perform_attack() -> void:
	if target == null:
		return
	if global_position.distance_to(target.global_position) <= attack_range:
		var d = target.get_node_or_null("Damageable")
		if d:
			d.apply_damage(bite_damage, self)
		recoil = 1.0 # the Attack clip
		# Quick forward lunge on the bite.
		var dir := target.global_position - global_position
		dir.y = 0.0
		dir = dir.normalized()
		velocity.x = dir.x * lunge_speed
		velocity.z = dir.z * lunge_speed
		AudioBus.play_synth_at("impact_metal", global_position, -1.0, 1.4)
