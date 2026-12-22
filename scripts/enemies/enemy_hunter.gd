class_name EnemyHunter
extends EnemyBase
## Sleek, fast skirmisher with shoulder cannons. Circle-strafes at mid range and
## fires rapid bolt bursts. The body kit (kit_hunter.glb) is its two moves: a
## pair of scythes carried swept back like wings, thrown forward to scissor shut
## on the blade dash, and two thrusters on gimbals that lean into the strafe.

@export var proj_speed: float = 46.0
@export var proj_damage: float = 7.0
@export var burst_count: int = 3

## BLADE DASH: on a cooldown, from mid range, it commits: a fast gap-closing dash that rakes
## the blades on arrival, then kicks back out to strafing bolt bursts. Rides
## the base lunge machinery, stretched into a real dash.
@export var dash_cooldown: float = 6.5
const DASH_CLIP := "CharacterArmature|Attack" ## the rig's rear-back-and-lunge, squeezed over the dash
const DASH_CLIP_T := 0.9
@export var rake_damage: float = 16.0

const SCYTHE_SWING := 2.55  ## rad from swept back, out past the side, to pointing ahead
const SCYTHE_SNAP := 0.4    ## rad further the blades close as they land
const SCYTHE_RATE := 5.5    ## 1/s forward: across the target about 0.2 s into the dash
const SCYTHE_FOLD := 1.8    ## 1/s back
const GIMBAL := 0.75        ## rad a full-speed strafe leans the nozzles

const PROJECTILE := preload("res://scenes/weapons/projectile_drone.tscn")

var _burst_left: int = 0
var _burst_t: float = 0.0
var _dash_cd: float = 0.0
var _slashes := {} ## "L"/"R" -> the MotionTrail of a dash in progress
var _raked: bool = false
var _kit: BodyKit
var _scythe: float = 0.0   ## 0 swept back, 1 pointing ahead
var _snap: float = 0.0     ## 1 as the blades land, easing off
var _thrust: float = 0.0   ## 0..1 flame
var _gimbal: float = 0.0


func _ready() -> void:
	max_health = 88.0   # heavier than a hound to match the bulky armoured tick-body it wears (still a fragile, kill-it-fast skirmisher)
	move_speed = 7.6
	turn_speed = 8.0
	sight_range = 38.0
	sight_angle_deg = 200.0
	attack_range = 26.0
	preferred_range = 16.0
	attack_cooldown = 1.6
	score_value = 120
	stagger_threshold = 45.0
	combat_strafe = true # circle-strafe skirmisher: stays mobile + banks into it (was a static plinker, unlike the stationary android)
	_dash_cd = randf_range(2.0, 5.0) # stagger a pack's first dashes
	super._ready()
	_kit = ($Model as RobotModel).body_kit


func _process(delta: float) -> void:
	_tick_kit(delta)


func _tick_kit(delta: float) -> void:
	if _kit == null or state == State.DEAD:
		return
	var dashing := _lunge_time > 0.0
	_snap = move_toward(_snap, 0.0, delta * 3.5)
	var out := dashing or _snap > 0.3
	_scythe = move_toward(_scythe, 1.0 if out else 0.0, delta * (SCYTHE_RATE if out else SCYTHE_FOLD))
	var swing := smoothstep(0.0, 1.0, _scythe) * SCYTHE_SWING + _snap * SCYTHE_SNAP
	var lv := global_transform.basis.inverse() * velocity
	var pace := clampf(Vector2(lv.x, lv.z).length() / maxf(move_speed, 0.1), 0.0, 1.0)
	_thrust = move_toward(_thrust, 1.0 if dashing else pace * 0.45, delta * 5.0)
	_gimbal = lerpf(_gimbal, -clampf(lv.x / maxf(move_speed, 0.1), -1.0, 1.0) * GIMBAL, 1.0 - exp(-8.0 * delta))
	var flick := _thrust * randf_range(0.85, 1.1)
	for s in [-1.0, 1.0]:
		var n: String = "L" if s < 0.0 else "R"
		_kit.turn("Scythe" + n, Vector3.UP, s * swing)
		_kit.lamp("Scythe" + n, 0.25 + _scythe * 1.6)
		_kit.turn("Thruster" + n, Vector3.UP, _gimbal)
		_kit.lamp("Thruster" + n, 0.2 + _thrust)
		_kit.flame("Flame" + n, flick)
		_slash(n, s, dashing)


## The sheet of light each scythe sweeps out through the dash.
func _slash(n: String, s: float, dashing: bool) -> void:
	var t: MotionTrail = _slashes.get(n) if is_instance_valid(_slashes.get(n)) else null
	if dashing and t == null:
		_slashes[n] = MotionTrail.blade(_kit.part("Scythe" + n), Color(1.0, 0.5, 0.14, 0.5),
				Vector3(0.28 * s, 0.1, 1.05), Vector3(1.16 * s, 0.34, 2.12), 0.16)
	elif not dashing and t:
		t.release()
		_slashes.erase(n)


func _drop_moves() -> void:
	_burst_left = 0
	_lunge_time = 0.0

func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return
	super._physics_process(delta)
	if base_owns_tick():
		return # nor does it start a dash
	if _burst_left > 0:
		_burst_t -= delta
		if _burst_t <= 0.0:
			_fire_one()
			_burst_left -= 1
			_burst_t = 0.1
	# Blade dash: commit from mid range, in combat, off cooldown.
	_dash_cd -= delta
	if _dash_cd <= 0.0 and state == State.ATTACK and _lunge_time <= 0.0 \
			and target and is_instance_valid(target):
		var gap := global_position.distance_to(target.global_position)
		if gap > 6.0 and gap < 18.0:
			_dash_cd = dash_cooldown
			_raked = false
			attack_lunge_speed = 20.0
			_attack_lunge()
			_lunge_time = 0.55 # stretch the base pounce into a truer dash
			if _visual_root and _visual_root.has_method("play_oneshot_over"):
				_visual_root.play_oneshot_over(DASH_CLIP, DASH_CLIP_T, 0.08)
			AudioBus.play_synth_at("grenade_throw", global_position, -6.0, 1.35)
	# The rake lands once per dash, the moment the blades reach the target.
	if _lunge_time > 0.0 and not _raked and target and is_instance_valid(target) \
			and global_position.distance_to(target.global_position) < 2.7:
		_raked = true
		var d = (target as Node).get_node_or_null("Damageable")
		if d and d.has_method("apply_damage"):
			d.apply_damage(rake_damage, self)
		_snap = 1.0  # the scythes close on it
		recoil = 1.0 # swing the blade clip
		AudioBus.play_synth_at("impact_metal", global_position, -2.0, 0.75)


func _perform_attack() -> void:
	if target == null or _burst_left > 0:
		return
	_burst_left = burst_count
	_burst_t = 0.0


func _fire_one() -> void:
	if target == null or not is_instance_valid(target):
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var origin: Vector3 = muzzle.global_position if muzzle else global_position + Vector3.UP
	var proj := PROJECTILE.instantiate()
	scene.add_child(proj)
	(proj as Node3D).global_position = origin
	var dir := (target.global_position + Vector3.UP * 0.5 - origin).normalized()
	dir = scatter_aim(dir, 2.5)
	if proj.has_method("launch"):
		proj.launch(dir * proj_speed, self, proj_damage, 0.0, 0.0)
	recoil = 1.0
	_muzzle_flash()
	next_barrel() # its gun has a barrel each side: alternate
