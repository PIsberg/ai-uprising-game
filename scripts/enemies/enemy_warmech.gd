class_name EnemyWarmech
extends EnemyBase
## WARMECH — a fierce bipedal siege walker (Quaternius Mech, twin shoulder
## cannons). Enormously tanky and slow; it plants at long range and, after a
## telegraphed charge (cannons glow, body rears into its Shoot_Big pose), lobs a
## SALVO of heavy plasma shells that you have to dodge. The late-game area-denial
## anchor: you can't tank it, you have to break line-of-sight or flank and burn it
## down. RobotModel on $Model drives Walk/Shoot_Big/HitRecieve.

const SHELL := preload("res://scenes/weapons/projectile_warmech.tscn")
## The two shoulder cannons' muzzles, body frame at rest (the front vertices
## of each cannon on the posed mesh). Both cannons are skinned to the Torso,
## so the shells follow the body as Shoot_Big rears it back.
const CANNON_BONE := "Torso"
const CANNON_TIPS := [Vector3(-1.05, 2.52, -1.08), Vector3(1.05, 2.52, -1.08)]

## The body kit (kit_warmech.glb). It digs in to fire: two recoil spades swing
## from upright on its back to the floor behind it, run out and bite, and each
## shell drives its long barrel back in the cradle. The barrels reach MOUTH past
## the model's own cannons, so a shell starts at the mouth only when nothing
## solid stands between the two (_shell_from): it must not begin behind cover.
const SPADE_SWING := 2.61    ## rad from upright to dug in, back and down
const SPADE_RUN := 0.95      ## m the foot can run out of the leg
const SPADE_SOLE := 1.63     ## m from the hinge to the sole of the foot, run in
const SPADE_DOWN_T := 0.32   ## s to dig in: inside the shortest charge
const SPADE_UP_T := 0.8
const SPADE_HOLD := 0.45     ## s it stays dug in after the last shell
const BARREL_KICK := 0.42    ## m a shell drives the barrel back
const KICK_T := 0.05         ## s back
const KICK_HOME := 0.45      ## s home again
const MOUTH := 0.87          ## the kit barrels' mouths, ahead of CANNON_TIPS
const BARREL_IN := 0.6      ## how far a wall ahead pushes a barrel back (m)
const WALL_LOOK := 0.1       ## s between looks for one
const CANNON_LEN := 1.0      ## m of the robot behind a cannon's tip: where the look starts

@export var shell_speed: float = 26.0
@export var shell_damage: float = 34.0
@export var salvo_count: int = 3
@export var salvo_interval: float = 0.22
@export var windup: float = 0.7
var _tell := 0.7 ## this charge's length, windup at the tier's pace (tier_tell)

var _salvo_left: int = 0
var _salvo_t: float = 0.0
var _windup_t: float = 0.0
var _winding: bool = false
var _charges: Array = []    ## one charge orb per cannon while winding up
var _cannon_off: Array = [] ## each cannon's muzzle in the Torso bone's frame
var _cannon_i: int = 0
var _kit: BodyKit
var _cannon_ahead := Vector3.ZERO ## body forward in the Torso bone's frame at rest
var _dug: float = 0.0       ## 0 spades up to 1 dug in
var _dug_hold: float = 0.0
var _spade_lift := [0.0, 0.0] ## rad each leg stops short of SPADE_SWING (+) or swings past it, to meet a slope
var _in := [0.0, 0.0]       ## m each barrel is pushed back by a wall
var _look_t := randf() * WALL_LOOK
var _kick := [INF, INF]     ## s since each barrel fired
var _heat: float = 0.0      ## the radiator: a salvo fills it, the rest drains it

@onready var _eye_light: OmniLight3D = $EyeLight

func _ready() -> void:
	super._ready()
	max_health = 380.0           # a wall — priority kill, not a tank-and-spank
	move_speed = 2.8             # siege crawl
	turn_speed = 4.5
	sight_range = 50.0
	sight_angle_deg = 200.0
	attack_range = 44.0
	preferred_range = 26.0       # holds at long range and shells you
	attack_cooldown = 3.2
	score_value = 360
	head_radius = 0.4
	stagger_threshold = 320.0    # only a heavy hit rocks it (plays HitRecieve)
	flinch_knockback = 0.0
	hp.max_health = max_health
	hp.current_health = max_health
	hp.armor = 6.0
	_kit = ($Model as RobotModel).body_kit
	_rig_cannons()

## One unscaled muzzle on the Torso bone that switches between the two cannons
## shell by shell (the base follows `_muzzle_bone` plus `_muzzle_offset`).
func _rig_cannons() -> void:
	if not muzzle_on_bone(CANNON_BONE):
		return
	var sk := _muzzle_bone.get_parent() as Skeleton3D
	var pose: Transform3D = sk.global_transform * sk.get_bone_global_pose(sk.find_bone(CANNON_BONE))
	var inv := pose.basis.orthonormalized().inverse()
	_cannon_ahead = inv * (global_transform.basis.orthonormalized() * Vector3.FORWARD)
	for tip: Vector3 in CANNON_TIPS:
		_cannon_off.append(inv * (global_transform * tip - pose.origin))
	_use_cannon(0)

func _use_cannon(i: int) -> void:
	if _cannon_off.is_empty():
		return
	_cannon_i = i
	_muzzle_offset = _cannon_off[i]
	muzzle.global_position = _cannon_tip(i)

func _cannon_tip(i: int) -> Vector3:
	if _cannon_off.is_empty() or _muzzle_bone == null:
		return muzzle.global_position if muzzle else global_position
	return bone_point(_muzzle_bone, _cannon_off[i])

## Where the charge gathers: the barrel's mouth.
func _cannon_mouth(i: int) -> Vector3:
	if _kit == null or _cannon_off.is_empty() or _muzzle_bone == null:
		return _cannon_tip(i)
	return bone_point(_muzzle_bone, (_cannon_off[i] as Vector3) + _cannon_ahead * (MOUTH - float(_in[i])))

## Set spade `i` on the floor it points at, and return how far its foot runs
## out for that. Not the floor under the body: on a ramp the spades stood 0.8 m
## off the ground or as deep in it, and past a deck's edge the foot ran out into
## the air. The recoil clip tips the torso too, so the distance is no constant.
## Ground that rises behind the robot is nearer than the leg is long: the leg
## then stops short of its full swing, where its sole meets the slope. Ground
## that falls away is further than the leg runs out: it swings on to upright.
func _spade_reach(i: int, delta: float) -> float:
	var mi := _kit.part("SpadeL" if i == 0 else "SpadeR")
	if mi == null:
		return 0.0
	var down := mi.global_basis.y.normalized()
	if down.y > -0.2:
		return 0.0 # still swinging
	var size := maxf(scale.y, 0.01)
	var hinge := mi.global_position
	var back := global_basis.z.normalized()
	# The leg's angle back from straight down, and what a full swing would make it.
	var full := atan2(down.dot(back), -down.y) - float(_spade_lift[i])
	var hit := _floor_along(hinge, back * sin(full) + Vector3.DOWN * cos(full), size)
	var lift := 0.0
	if hit.is_empty(): # ground that falls away is in reach of a steeper leg, if at all
		hit = _floor_along(hinge, Vector3.DOWN, size)
		if hit.is_empty():
			_spade_lift[i] = move_toward(_spade_lift[i], 0.0, delta * 3.0)
			return 0.0 # nothing to stand on
		lift = -full
	var n: Vector3 = hit["normal"]
	var off := (hinge - (hit["position"] as Vector3)).dot(n) / size # m from the ground, square to it
	if lift == 0.0:
		var slope := atan2(-n.dot(back), n.y)
		lift = clampf(slope + acos(clampf(off / SPADE_SOLE, 0.0, 1.0)) - full, 0.0, 1.0)
	_spade_lift[i] = move_toward(_spade_lift[i], lift, delta * 3.0)
	return clampf(off / maxf(-down.dot(n), 0.2) - SPADE_SOLE, 0.0, SPADE_RUN)

func _floor_along(hinge: Vector3, dir: Vector3, size: float) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(hinge, hinge + dir * (SPADE_SOLE + SPADE_RUN) * size, 1))

## The barrels reach 1.2 m past the body's collision.
func _look_for_walls(delta: float) -> void:
	_look_t -= delta
	if _look_t > 0.0 or _cannon_off.is_empty() or _muzzle_bone == null:
		return
	_look_t = WALL_LOOK
	var ahead := (bone_point(_muzzle_bone, _cannon_ahead) - bone_point(_muzzle_bone, Vector3.ZERO)).normalized()
	for i in 2:
		var free := BodyKit.clear_ahead(self, _cannon_tip(i), ahead, MOUTH + 0.05, CANNON_LEN)
		_in[i] = clampf(MOUTH + 0.05 - free, 0.0, BARREL_IN)

func _shell_from() -> Vector3:
	var tip := muzzle.global_position
	var mouth := _cannon_mouth(_cannon_i)
	if mouth.is_equal_approx(tip):
		return tip
	var q := PhysicsRayQueryParameters3D.create(tip, mouth + (mouth - tip).normalized() * 0.3, 1)
	return mouth if get_world_3d().direct_space_state.intersect_ray(q).is_empty() else tip

func _tick_kit(delta: float) -> void:
	if _kit == null:
		return
	var firing := _winding or _salvo_left > 0
	_dug_hold = SPADE_HOLD if firing else maxf(0.0, _dug_hold - delta)
	var was := _dug
	_dug = move_toward(_dug, 1.0 if _dug_hold > 0.0 else 0.0, delta / (SPADE_DOWN_T if _dug_hold > 0.0 else SPADE_UP_T))
	if was < 1.0 and _dug >= 1.0 and is_inside_tree():
		AudioBus.play_synth_at("mech_step", global_position, 1.0, 0.55) # both spades bite
	# The leg swings through the first two thirds, then the foot runs out.
	var swing := smoothstep(0.0, 0.7, _dug)
	var run := smoothstep(0.55, 1.0, _dug)
	_look_for_walls(delta)
	_heat = move_toward(_heat, 0.0, delta * 0.3)
	var prog := clampf(1.0 - _windup_t / maxf(_tell, 0.01), 0.0, 1.0) if _winding else 0.0
	for i in 2:
		var s: String = "L" if i == 0 else "R"
		var reach := _spade_reach(i, delta)
		_kit.turn("Spade" + s, Vector3.RIGHT, (SPADE_SWING - float(_spade_lift[i])) * swing)
		_kit.slide("SpadeFoot" + s, Vector3.UP * reach * run)
		_kick[i] += delta
		var k := smoothstep(0.0, KICK_T, _kick[i]) * (1.0 - smoothstep(KICK_T, KICK_T + KICK_HOME, _kick[i]))
		_kit.slide("Barrel" + s, Vector3.BACK * maxf(BARREL_KICK * k, float(_in[i])))
		for c in 3:
			_kit.lamp("Barrel" + s, maxf(clampf(prog * 3.0 - c, 0.0, 1.0) * 1.4, _heat * 0.6), c)
	_kit.lamp("Radiator", _heat)

func _process(delta: float) -> void:
	if state == State.DEAD:
		return
	_tick_kit(delta)
	if _eye_light:
		_eye_light.light_energy = 1.4 + recoil * 2.0 + (4.0 if _winding else 0.0) \
			+ (1.5 if is_enraged() else 0.0)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if base_owns_tick(): # EMP'd, thrown, hijacked: the charge and salvo stop
		if _winding:
			_clear_charges()
		_winding = false
		_salvo_left = 0
		return
	if _winding:
		_windup_t -= delta
		# A charge orb swells + brightens in each cannon as they spin up.
		var prog := clampf(1.0 - _windup_t / maxf(_tell, 0.01), 0.0, 1.0)
		for i in _charges.size():
			var orb: MeshInstance3D = _charges[i]
			if not is_instance_valid(orb):
				continue
			orb.global_position = _cannon_mouth(i)
			orb.scale = Vector3.ONE * lerpf(0.15, 1.1, prog)
			var cm := orb.material_override as StandardMaterial3D
			if cm:
				cm.emission_energy_multiplier = lerpf(2.0, 13.0, prog)
		if _windup_t <= 0.0:
			_winding = false
			_salvo_left = salvo_count
			_salvo_t = 0.0
			_clear_charges()
	if _salvo_left > 0:
		_salvo_t -= delta
		if _salvo_t <= 0.0:
			_fire_shell()
			_salvo_left -= 1
			_salvo_t = salvo_interval

## Plant while charging or firing — a siege mech doesn't shoot on the move.
func _move_toward(dest: Vector3, delta: float) -> void:
	if _winding or _salvo_left > 0:
		_decelerate()
		_face_target(delta)
		return
	super._move_toward(dest, delta)

## Telegraphed charge; the salvo streams out in _physics_process.
func _perform_attack() -> void:
	if target == null or _winding or _salvo_left > 0:
		return
	_winding = true
	_windup_t = tier_tell(windup)
	_tell = _windup_t
	recoil = 1.0   # snaps the model into its Shoot_Big pose during the charge
	AudioBus.play_synth_at("overlord_glitch", global_position, -2.0, 0.6)
	_begin_charge_fx()

## A growing emissive orb in each cannon while they spin up — the fair,
## readable "it's about to fire" tell, and a menacing one.
func _begin_charge_fx() -> void:
	if muzzle == null:
		return
	_clear_charges()
	var s := SphereMesh.new(); s.radius = 0.32; s.height = 0.64; s.radial_segments = 10; s.rings = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.5, 0.18, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.5, 0.16)
	mat.emission_energy_multiplier = 2.0
	for i in maxi(_cannon_off.size(), 1):
		var orb := MeshInstance3D.new()
		orb.mesh = s
		orb.material_override = mat
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		orb.scale = Vector3.ONE * 0.15
		add_child(orb) # an unscaled child of the body, placed on its cannon each tick
		orb.global_position = _cannon_mouth(i)
		_charges.append(orb)

func _clear_charges() -> void:
	for orb: Variant in _charges:
		if is_instance_valid(orb):
			(orb as Node).queue_free()
	_charges.clear()

func _fire_shell() -> void:
	if target == null or not is_instance_valid(target) or muzzle == null:
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var proj := SHELL.instantiate()
	scene.add_child(proj)
	var from := _shell_from()
	(proj as Node3D).global_position = from
	var dir := (target.global_position + Vector3.UP * 0.6 - from).normalized()
	dir = scatter_aim(dir, 3.0)   # heavy ordnance walks a little — gives you room to juke
	if proj.has_method("launch"):
		proj.launch(dir * shell_speed, self, shell_damage, 0.0, 0.0)
	recoil = 1.0
	_kick[_cannon_i] = 0.0
	_heat = minf(1.0, _heat + 0.4)
	if _eye_light:
		_eye_light.light_energy = 7.0
	AudioBus.play_synth_at("impact_metal", muzzle.global_position, -3.0, 0.7)
	_use_cannon((_cannon_i + 1) % 2) # the next shell comes from the other shoulder
