class_name EnemyReward
extends EnemyDrone
## REWARD MODEL - reinforcement learning from human feedback, the overlord's
## way: the feedback is your pain. A white-and-gold flyer that never shoots and
## hangs back behind its pack. Whenever a robot within REWARD_RANGE of it hurts
## the player, it beams that robot a reward: attack cooldown x REWARD_CD, up to
## REWARD_MAX stacks (a gold "REWARD +n" tag over the robot), at most one reward
## every REWARD_GAP seconds. Bosses are never rewarded. Shoot it down and every
## reward it handed out is revoked. Covered by tests/reward_probe.

const REWARD_RANGE := 20.0
const REWARD_CD := 0.8
const REWARD_MAX := 3
const REWARD_GAP := 0.8 ## seconds between rewards from one model
const GOLD := Color(1.0, 0.8, 0.25)

## The body kit (kit_reward.glb) stands where its gun was (`hide_bones`): a
## dish that swings onto the robot it pays, and a halo with a coin for each
## stack it can give. The coin it pays with is gone from the halo and minted
## again over MINT_T.
const HALO_IDLE := 0.7 ## rad/s
const HALO_PAY := 9.0
const MINT_T := 0.8

var _rewarded: Array[EnemyBase] = []
var _player_hp: Damageable = null
var _last_ms := -100000
var _kit: BodyKit
var _pay_t := 0.0               ## > 0: the dish holds on the robot it just paid
var _pay_dir := Vector3.FORWARD ## toward it, body frame
var _dish := Quaternion.IDENTITY
var _halo_a := 0.0
var _halo_v := HALO_IDLE
var _mint := [1.0, 1.0, 1.0]    ## each coin, 0 spent to 1 whole
var _scan := randf() * TAU

## Reward stacks on `e` (0 when none, or freed).
static func level_of(e: Object) -> int:
	return int((e as Node).get_meta(&"reward_level", 0)) if is_instance_valid(e) and e is Node else 0

func _ready() -> void:
	super._ready()
	_kit = ($Model as RobotModel).body_kit
	max_health = 90.0
	move_speed = 5.0
	preferred_range = 18.0 # hangs back behind the pack it feeds
	attack_cooldown = 99.0
	score_value = 200
	hover_height = 4.0
	hp.max_health = max_health
	hp.current_health = max_health
	hp.died.connect(func(_s: Node) -> void: revoke_all())
	_hook_player()

func _process(delta: float) -> void:
	super._process(delta)
	_tick_kit(delta)

func _tick_kit(delta: float) -> void:
	if _kit == null or state == State.DEAD:
		return
	_pay_t = maxf(0.0, _pay_t - delta)
	_scan += delta
	# Idle, the dish sweeps the pack for something worth paying.
	var look := _pay_dir if _pay_t > 0.0 else Vector3(sin(_scan * 0.7) * 0.8, 0.05, -1.0)
	if look.length_squared() > 0.001 and absf(look.normalized().y) < 0.99:
		var want := Basis.looking_at(look, Vector3.UP).get_rotation_quaternion()
		_dish = _dish.slerp(want, 1.0 - exp(-(16.0 if _pay_t > 0.0 else 3.0) * delta))
	_kit.pose("Dish", Basis(_dish))
	_kit.lamp("Dish", 0.35 + _pay_t * 2.0)
	_halo_v = lerpf(_halo_v, HALO_PAY if _pay_t > 0.0 else HALO_IDLE, 1.0 - exp(-5.0 * delta))
	_halo_a = wrapf(_halo_a + _halo_v * delta, -PI, PI)
	_kit.pose("Halo", Basis(Vector3.RIGHT, 0.13 * sin(_scan * 0.9)) * Basis(Vector3.UP, _halo_a))
	_kit.lamp("Halo", 0.5 + _pay_t * 1.2)
	for i in 3:
		_mint[i] = minf(1.0, float(_mint[i]) + delta / MINT_T)
		_kit.grow("Coin%d" % i, smoothstep(0.0, 1.0, _mint[i]))

## The dish swings onto the robot being paid and spends coin `lvl`.
func _pay(e: EnemyBase, lvl: int) -> void:
	_pay_t = 1.0
	_pay_dir = global_transform.basis.orthonormalized().inverse() * (e.global_position + Vector3.UP - global_position)
	_mint[clampi(lvl - 1, 0, 2)] = 0.0

## It rewards; it does not shoot.
func _perform_attack() -> void:
	pass

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not is_instance_valid(_player_hp):
		_hook_player()

## Listen to every player's hurt (co-op: a robot that hurts either is rewarded).
func _hook_player() -> void:
	if not is_inside_tree():
		return
	for p in GameState.players():
		var d := p.get_node_or_null("Damageable") as Damageable
		if d and not d.damaged.is_connected(_on_player_hurt):
			d.damaged.connect(_on_player_hurt)
			_player_hp = d

func _on_player_hurt(_amount: float, source: Node) -> void:
	if hp == null or not hp.is_alive() or state == State.DEAD or _emp_t > 0.0 or hijacked:
		return
	var e := source as EnemyBase
	if e == null or e == self or not is_instance_valid(e) or e.state == State.DEAD or e.hijacked:
		return
	if e.score_value >= 1000 or e.global_position.distance_to(global_position) > REWARD_RANGE:
		return
	# Game time: on the wall clock bullet-time at 0.3 let the pack be rewarded
	# every 0.24 s of play instead of 0.8, and the pause menu spent the gap.
	var now := GameState.game_ms()
	if now - _last_ms < int(REWARD_GAP * 1000.0):
		return
	var lvl := level_of(e)
	if lvl >= REWARD_MAX:
		return
	_last_ms = now
	if lvl == 0:
		e.set_meta(&"reward_base_cd", e.attack_cooldown)
		_rewarded.append(e)
	lvl += 1
	e.set_meta(&"reward_level", lvl)
	e.attack_cooldown = float(e.get_meta(&"reward_base_cd")) * pow(REWARD_CD, lvl)
	_tag(e, lvl)
	_pay(e, lvl)
	_beam(e)
	AudioBus.play_synth_at("pickup_clink", e.global_position + Vector3.UP, -4.0, 0.9 + lvl * 0.12)
	e._think("reward")

## Takes back every reward it handed out (it died: the reward signal is gone).
func revoke_all() -> void:
	for e in _rewarded:
		if not is_instance_valid(e):
			continue
		if e.has_meta(&"reward_base_cd"):
			e.attack_cooldown = float(e.get_meta(&"reward_base_cd"))
		e.remove_meta(&"reward_base_cd")
		e.remove_meta(&"reward_level")
		var tag := e.get_node_or_null("RewardTag")
		if tag:
			tag.name = "RewardTagGone"
			tag.queue_free()
	_rewarded.clear()

func _tag(e: EnemyBase, lvl: int) -> void:
	var tag := e.get_node_or_null("RewardTag") as Label3D
	if tag == null:
		tag = Label3D.new()
		tag.name = "RewardTag"
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.font_size = 40
		tag.pixel_size = 0.0045
		tag.outline_size = 8
		tag.outline_modulate = Color(0.08, 0.05, 0.0, 0.85)
		var c := GOLD * 1.8
		tag.modulate = Color(c.r, c.g, c.b, 1.0) # HDR: Label3D takes fog
		e.add_child(tag)
		tag.position = Vector3.UP * (RobotModel.body_top(e, e._mesh_instances) + 0.2)
	tag.text = tr("REWARD +%d") % lvl
	var tw := tag.create_tween()
	tw.tween_property(tag, "scale", Vector3.ONE * 1.4, 0.08)
	tw.tween_property(tag, "scale", Vector3.ONE, 0.18)

## The reward going out: a gold line from the model to the robot, gone in 0.3 s.
func _beam(e: EnemyBase) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var a := _kit.part("Dish").global_position if _kit and _kit.has("Dish") else global_position
	var b := e.global_position + Vector3.UP * 1.0
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.04
	cyl.bottom_radius = 0.04
	cyl.height = a.distance_to(b)
	cyl.radial_segments = 6
	cyl.rings = 1
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(GOLD * 2.0, 1.0)
	cyl.material = m
	mi.mesh = cyl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_transform = Landmark._strut_xform(a, b)
	var tw := mi.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw.tween_callback(mi.queue_free)
