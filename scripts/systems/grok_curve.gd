class_name GrokCurve
# @lat: [[enemies#Elite Affixes]]
extends Node3D
## The GROKKING elite (Elite._finalize hangs one on the robot), after Power et al., 2022: a small
## network knew its examples by heart in no time, was useless at anything else for a long while,
## and then, long after anybody would have switched it off, understood.
##
## You are its examples. While it sees you, steps go by, and FIRING times as fast while anybody
## shoots. Until it has STEPS of them it only knows things by heart: it aims CLUMSY degrees wide
## and its hits count LAME. The plot over its head shows both curves, what it knows by heart and
## what it understands. When the second one goes up it aims at where you will be and hits GOT
## times as hard; only a turn after it has shot helps. A wall between you stops the steps; an EMP wipes them, before and
## after. A robot of its side that you HIJACK after that aims as well for you.
## tests/grokking_probe.

signal understood

const STEPS: Array[float] = [32.0, 24.0, 18.0]
const FIRING := 3.0
const FIRED := 0.4               ## s after a shot that count as firing
const CLUMSY := 22.0             ## degrees
const BLINK := 0.5               ## of its spread, for what hits at once: there is no lead to get wrong
const LAME := 0.5
const GOT := 1.3
const WARN := 0.75               ## of its steps: from here on it can be heard
const SIZE := Vector2(1.45, 0.78)
const PALE := Color(0.92, 0.95, 1.0)
const RED := Color(1.0, 0.22, 0.14)

var steps := 0.0
var got := false
var _since := 0.0                ## s since it understood
var _fire_t := 0.0
var _tick := 0
var _mat: ShaderMaterial
var _plot: MeshInstance3D
var _word: Label3D

func _robot() -> EnemyBase:
	return get_parent() as EnemyBase

func need() -> float:
	return STEPS[clampi(GameState.difficulty, 0, 2)]

## 0 to 1: how far along the run is.
func part() -> float:
	return 1.0 if got else clampf(steps / need(), 0.0, 1.0)

func _ready() -> void:
	_robot().curve = self
	_robot().hp.died.connect(func(_s: Node) -> void: hide())
	GameState.shot_registered.connect(func() -> void: _fire_t = FIRED)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/grok_curve.gdshader")
	_plot = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = SIZE
	_plot.mesh = q
	_plot.material_override = _mat
	_plot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plot.extra_cull_margin = 1.0
	add_child(_plot)
	_word = Label3D.new()
	_word.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_word.font_size = 34
	_word.pixel_size = 0.0045
	_word.outline_size = 9
	_word.position.y = SIZE.y * 0.5 + 0.12
	add_child(_word)
	_show()

## There is nothing to understand for a robot that does not aim.
static func fits(e: EnemyBase) -> bool:
	return "projectile_speed" in e or "proj_speed" in e or "hitscan_damage" in e

## Whom it learns from: the player it is after, while it has them in view.
func sees() -> bool:
	var e := _robot()
	return e.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK] and is_instance_valid(e.target) and e.target.is_in_group("player") and e._can_see(e.target)

func _physics_process(delta: float) -> void:
	var e := _robot()
	if e.state == EnemyBase.State.DEAD:
		return
	_fire_t -= delta
	if e._emp_t > 0.0:
		if steps > 0.0 or got:
			_wipe()
	elif got:
		_since += delta
	elif sees():
		steps += delta * (FIRING if _fire_t > 0.0 else 1.0)
		var tick := int((part() - WARN) / (1.0 - WARN) * 6.0)
		if part() > WARN and tick != _tick:
			AudioBus.play_synth_at("captcha_tick", global_position, 2.0, 0.8 + 0.08 * tick)
		_tick = tick
		if steps >= need():
			_understand()
	_show()

func _understand() -> void:
	got = true
	_since = 0.0
	var e := _robot()
	AudioBus.play_synth_at("overlord_glitch", global_position, 2.0, 1.5)
	e.spawn_shockwave_ring(2.6, RED, e.global_position, false)
	understood.emit()

func _wipe() -> void:
	steps = 0.0
	got = false
	_tick = 0

# ---------- what it makes of its shots (EnemyBase.scatter_aim, harm) ----------

func spread(deg: float) -> float:
	if not got:
		return deg + CLUMSY
	return 0.0 if _speed() > 1.0 else deg * BLINK

## Of what it shoots, m/s; 0 for what is there at once.
func _speed() -> float:
	var e := _robot()
	var s: Variant = e.get("projectile_speed") if "projectile_speed" in e else e.get("proj_speed")
	return float(s) if s != null else 0.0

## Where they will be when it gets there, as long as they go on as they do now.
func lead(dir: Vector3) -> Vector3:
	var e := _robot()
	if not got or e.muzzle == null or not is_instance_valid(e.target) or not "velocity" in e.target:
		return dir
	var speed := _speed()
	if speed < 1.0:
		return dir
	var far := e.muzzle.global_position.distance_to(e.target.global_position)
	var goes: Vector3 = e.target.velocity
	return (dir * far + Vector3(goes.x, 0.0, goes.z) * far / speed).normalized()

func harm() -> float:
	return GOT if got else LAME

# ---------- the plot ----------

func _show() -> void:
	_mat.set_shader_parameter("run", part())
	_mat.set_shader_parameter("got", clampf(_since / 0.5, 0.0, 1.0) if got else 0.0)
	var blink := part() > WARN and not got and fmod(GameState.game_time() * 4.0, 1.0) < 0.5
	_word.text = tr("TEST %d %%") % (100 if got else 2 + int(part() * 3.0))
	_word.modulate = RED if got or blink else PALE
