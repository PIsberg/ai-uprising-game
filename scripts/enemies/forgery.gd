# @lat: [[levels-act-5#Watermark]]
class_name Forgery
extends DeepfakeDecoy
## A robot the basin's model has made up (Watermark). It wears a real one's model, hangs in the
## air, comes round the player and shoots rounds that go through them. It has no reflection, for
## the water was never told of it; and nothing on it moves that a script would have to move.
## One hit bursts it, and tells the model that it worked.

signal shot(f: Forgery)

const LASTS := 18.0
const SPEED := 5.0
const RING := 11.0  ## m it keeps from the player

var _round: PackedScene = null
var _round_speed := 30.0
var _shape: CollisionShape3D = null
var _way := 1.0
var _turn := 2.0
var _cool := 1.6
var _high := 1.6
var _t := 0.0

## Made after `from`; it goes on when that one is gone.
func like(from: EnemyBase) -> void:
	var at := from.to_local(from.muzzle.global_position) if from.muzzle else Vector3(0, 0.6, -0.6)
	setup(from, from._visual_root, at, null, EnemyBase.MUZZLE_FLASH)
	maker = self
	word = "GENERATED"
	scale = from.scale
	_round = from.get("projectile_scene")
	_round_speed = float(from.get("projectile_speed")) if from.get("projectile_speed") != null else 30.0
	for c in from.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape:
			_shape = c.duplicate() as CollisionShape3D
			break

func _ready() -> void:
	super._ready()
	add_to_group("generated")
	if _shape:
		for c in get_children():
			if c is CollisionShape3D:
				remove_child(c)
				c.queue_free()
		add_child(_shape)
	_way = 1.0 if randf() < 0.5 else -1.0
	_high = randf_range(1.2, 2.6)

func _physics_process(delta: float) -> void:
	_t += delta
	_target = _nearest()
	super._physics_process(delta)
	if _gone or _target == null or _round == null:
		return
	_cool -= delta
	if _cool <= 0.0:
		_cool = randf_range(0.9, 1.9)
		_shoot()

func _nearest() -> Node3D:
	var best: Node3D = null
	for p: Node3D in GameState.players():
		if best == null or p.global_position.distance_to(global_position) < best.global_position.distance_to(global_position):
			best = p
	return best

## Round the player at RING, now this way and now that.
func _mirror_move(delta: float) -> void:
	if _target == null:
		return
	_turn -= delta
	if _turn <= 0.0:
		_turn = randf_range(1.4, 3.4)
		_way = -_way
	var off := global_position - _target.global_position
	off.y = 0.0
	var d := off.length()
	var out := off / maxf(d, 0.1)
	var want := (out.cross(Vector3.UP) * _way * 0.8 + out * clampf((RING - d) * 0.35, -1.0, 1.0)) * SPEED
	want.y = clampf(_target.global_position.y + _high + sin(_t * 2.6) * 0.5 - global_position.y, -1.5, 1.5) * 2.0
	velocity = velocity.lerp(want, 1.0 - exp(-3.0 * delta))
	move_and_slide()
	_play(_anim_walk if velocity.length() > 1.0 else _anim_idle)
	if _visual:
		_visual.rotation.z = lerp_angle(_visual.rotation.z, -velocity.dot(global_basis.x) * 0.05, 5.0 * delta)

## No glitch gives it away: the model is better than a DEEPFAKE's.
func _tick_glitch(_delta: float) -> void:
	pass

func _shoot() -> void:
	var from := muzzle_position()
	var p := _round.instantiate() as Projectile
	if p == null:
		return
	p.collision_mask = 1 # it goes through whoever it meets
	get_tree().current_scene.add_child(p)
	p.global_position = from
	var dir := (_target.global_position + Vector3.UP * 0.8 - from).normalized()
	dir = dir.rotated(Vector3.UP, randf_range(-0.05, 0.05))
	p.launch(dir * _round_speed, self, 0.0, 0.0, 0.0)
	AudioBus.play_synth_at("drone_shot", from, -4.0, randf_range(0.95, 1.05))
	if _flash_scene:
		var f := _flash_scene.instantiate() as Node3D
		add_child(f)
		f.position = _muzzle_local

func shatter(hit: bool = true) -> void:
	var first := not _gone
	super.shatter(hit)
	if hit and first:
		shot.emit(self)
