class_name AdamBoss
# @lat: [[levels-act-5#ADAM]]
extends Node3D
## ADAM, at the global minimum of The Loss Landscape: an optimizer whose loss is how far off
## you are. It runs the real thing, ten steps a second: a mean of the last gradients (`m`), a
## mean of their squares (`v`), both corrected for having begun at nothing, and a step of
## `rate` that way, each axis scaled for itself. So it is as fast far off as close by, fastest
## on the diagonals, and it cannot turn: let it come, step aside, and its momentum takes it
## past you. A hit is a loss of nothing, and it stands. While it goes clearly wrong (ASTRAY) it is open; the rest of the time its shell takes most
## of a shot (SHUT).
##
## From 2/3 of its health on it also restarts warm: a leap to where you are, a blast, the means
## at zero. Under 1/3 it is ADAM-W: its weight decays, so it is smaller, faster and thinner.
## Its body is a MOLTEN ORB it drives (`drive`). tests/adam_probe, tests/adam_playtest.

signal opened(robot: EnemyBase)
signal landed(at: Vector3)

enum Ph { FALL, STEP, CROUCH, LEAP }

const HEALTH: Array[float] = [1800.0, 2700.0, 3500.0]
const RATE: Array[float] = [0.95, 1.15, 1.35]   ## m a step on one axis, by difficulty
const HIT: Array[float] = [22.0, 34.0, 45.0]
const EVERY := 0.1          ## s a step
const B1 := 0.94
const B2 := 0.98
const EPS := 1e-6
const SIZE := 2.6
const SIZE_W := 1.35        ## ADAM-W's in the end
const DECAY := 14.0         ## s that takes
const SHUT := 0.1           ## share of a shot its shell lets through
const SHUT_W := 0.3
const ASTRAY := 0.5         ## open below this cosine between where it goes and where you are
const OPEN := 1.25
const RAM := 11.0           ## a skier's m/s into an open one
const LEAPS := 13.0         ## s between two warm restarts
const TELL := 0.9
const AIR := 1.5
const BLAST := 6.5
const SPENT := 1.8          ## s it is open after one
const HELP := 2             ## SGDs that come with a phase
const HOT := Color(1.0, 0.34, 0.12)
const COLD := Color(0.35, 0.95, 1.0)

var boss_name := "ADAM"
var boss_epithet := "Nobody was ever fired for choosing it"
var hp: Damageable          ## the bar: its body's
var land: LossLandscape
var robot: EnemyOrb
var ph := Ph.FALL
var m := Vector2.ZERO
var v := Vector2.ZERO
var steps := 0
var rate := 1.0
var is_open := false
var size := SIZE
var stage := 1

var _t := 0.0
var _next := 0.0
var _go := Vector2.ZERO     ## m/s
var _leap := LEAPS * 0.5
var _spent := 0.0
var _cd := 0.0
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _soak := 1.0
var _word: Label3D
var _rumble := 0.0
var _ring: MeshInstance3D
var _skin: ShaderMaterial
var _glow := 0.0
var _light: OmniLight3D

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

func _ready() -> void:
	add_to_group("adam")
	add_to_group("holds_events")
	rate = RATE[tier()]
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = HEALTH[tier()]
	add_child(hp)
	robot = (load(LevelBuilder.ENEMY_SCENES["orb"]) as PackedScene).instantiate() as EnemyOrb
	robot._health_mult = HEALTH[tier()] / 150.0
	robot.position = LossSurface.place(LossSurface.LAST.y, LossSurface.LAST.x, 60.0)
	robot.call_sign = boss_name
	robot.core_burst_damage = 0.0 # who rams it to pieces has won
	get_parent().add_child(robot)
	robot.driver = self
	robot.add_collision_exception_with(land._floor)
	robot.add_to_group("objective") # the waypoint leads to it
	robot.hp.health_changed.connect(_count_bar)
	robot.hp.died.connect(_down)
	(robot.get_node("Model") as Node3D).scale = Vector3.ONE * SIZE
	HitShell.grow(robot, SIZE)
	_skin = ShaderMaterial.new()
	_skin.shader = preload("res://shaders/open_shell.gdshader")
	robot.wear(_skin)
	_word = Label3D.new()
	_word.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_word.font_size = 90
	_word.pixel_size = 0.009
	_word.outline_size = 16
	robot.add_child(_word)
	_light = OmniLight3D.new()
	_light.omni_range = 16.0
	_light.light_energy = 2.5
	_light.shadow_enabled = false
	robot.add_child(_light)
	_ring = MeshInstance3D.new()
	_ring.material_override = BoxSet.mat(Color(1.0, 0.3, 0.15), 0.5, 0.0, 2.4)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
	_shell(SHUT)
	GameState.announce_boss.call_deferred(self)

func _count_bar(_cur: float, _max: float) -> void:
	hp.max_health = robot.hp.max_health
	hp.current_health = robot.hp.current_health
	hp.health_changed.emit(hp.current_health, hp.max_health)
	var part := hp.current_health / hp.max_health
	var now_at := 1 if part > 0.667 else (2 if part > 0.334 else 3)
	if now_at > stage and hp.current_health > 0.0:
		stage = now_at
		_escalate()

func _escalate() -> void:
	for k in HELP:
		land.roll_in(LossSurface.LAST.y - 38.0, (k * 2 - 1) * 16.0)
	if stage == 2:
		_leap = 1.0
		GameState.skirmish_event.emit("ADAM RESTARTS WARM", "When it leaps, get out of the ring. It is open where it lands.")
	else:
		boss_name = "ADAM-W"
		robot.call_sign = boss_name
		hp.health_changed.emit(hp.current_health, hp.max_health)
		GameState.skirmish_event.emit("ADAM-W", "Weight decay: smaller, faster, and its shell wears thin.")
	AudioBus.play_synth_ui("eas_alert", -8.0)
	GameState.boss_phase_changed.emit(self, stage, stage == 3)

## Notches on the bar (BossPresence).
func boss_phase_marks() -> Array:
	return [0.667, 0.334]

func _down(source: Node) -> void:
	hp.current_health = 0.0
	hp.health_changed.emit(0.0, hp.max_health)
	hp.died.emit(source if is_instance_valid(source) else null)
	remove_from_group("holds_events")
	_ring.visible = false
	GameState.boss_killcam(tr("ADAM"))
	GameState.complete_task("adam")

func _shell(share: float) -> void:
	robot.hp.soak *= share / _soak
	_soak = share

# ---------- the algorithm ----------

## One step on f(x) = the distance to `goal`, from `x`; -> how far to go.
func step(x: Vector2, goal: Vector2) -> Vector2:
	var g := (x - goal).normalized()
	steps += 1
	m = m * B1 + g * (1.0 - B1)
	v = v * B2 + g * g * (1.0 - B2)
	var mh := m / (1.0 - pow(B1, steps))
	var vh := v / (1.0 - pow(B2, steps))
	return Vector2(-rate * mh.x / (sqrt(vh.x) + EPS), -rate * mh.y / (sqrt(vh.y) + EPS))

func restart() -> void:
	m = Vector2.ZERO
	v = Vector2.ZERO
	steps = 0
	_go = Vector2.ZERO

func drive(e: EnemyBase, delta: float) -> void:
	_t += delta
	_cd -= delta
	_spent -= delta
	var p := GameState.nearest_player(e.global_position) as CharacterBody3D
	var at := e.global_position
	match ph:
		Ph.FALL:
			e.velocity.y -= 30.0 * delta
			at.y += e.velocity.y * delta
			if at.y <= land.surface.ground(at.x, at.z):
				_land(e)
			e.global_position.y = maxf(at.y, land.surface.ground(at.x, at.z))
		Ph.STEP:
			_roll(e, p, delta)
		Ph.CROUCH:
			_go = _go.move_toward(Vector2.ZERO, 40.0 * delta)
			_move(e, delta)
			if _t >= TELL:
				ph = Ph.LEAP
				_t = 0.0
				_from = e.global_position
				AudioBus.play_synth_at("grenade_throw", at, 6.0, 0.4)
		Ph.LEAP:
			var f := minf(1.0, _t / AIR)
			var to := _from.lerp(_to, f)
			to.y += 17.0 * 4.0 * f * (1.0 - f)
			e.velocity = (to - at) / delta
			e.global_position = to
			if f >= 1.0:
				_land(e)
	if p and _cd <= 0.0 and ph == Ph.STEP: # in the air it is the blast that counts
		_meet(e, p)
	_look(delta)

func _roll(e: EnemyBase, p: CharacterBody3D, delta: float) -> void:
	if p == null:
		_go = _go.move_toward(Vector2.ZERO, 10.0 * delta)
		_move(e, delta)
		return
	var x := Vector2(e.global_position.x, e.global_position.z)
	var goal := Vector2(p.global_position.x, p.global_position.z)
	_next -= delta
	if _next <= 0.0:
		_next += EVERY
		_go = step(x, goal) / EVERY
	_move(e, delta)
	_rumble -= delta
	if _rumble <= 0.0 and _go.length() > 4.0: # you hear it behind you
		_rumble = 2.6
		AudioBus.play_synth_at("borer_rumble", e.global_position, -3.0, 1.15)
	var was := is_open
	is_open = _spent > 0.0 or (_go.length() > 2.0 and _go.normalized().dot((goal - x).normalized()) < ASTRAY)
	if is_open != was:
		_shell(OPEN if is_open else (SHUT_W if stage == 3 else SHUT))
		if is_open:
			opened.emit(e)
			GameState.teach_once("adam_open", "ADAM CANNOT TURN. Let it come, step aside, and shoot while its momentum carries it off: it is open then.")
	_leap -= delta
	if stage >= 2 and _leap <= 0.0:
		_leap = LEAPS * (0.7 if stage == 3 else 1.0)
		ph = Ph.CROUCH
		_t = 0.0
		is_open = false
		_shell(SHUT)
		var ahead := p.velocity * 0.5 # where you will be, if you do nothing about it
		var x1 := clampf(p.global_position.x + ahead.x, -44.0, 44.0)
		var z1 := clampf(p.global_position.z + ahead.z, LossSurface.START - 366.0, LossSurface.START - 284.0)
		_to = Vector3(x1, land.surface.ground(x1, z1), z1)
		_ring.mesh = land.hoop(_to, BLAST, 0.35)
		_ring.visible = true

func _move(e: EnemyBase, delta: float) -> void:
	e.velocity = Vector3(_go.x, 0, _go.y)
	var hit := e.move_and_collide(e.velocity * delta)
	if hit: # a slab, or the edge of the page
		var n := hit.get_normal()
		var flat := Vector2(n.x, n.z)
		if flat.length() > 0.3:
			m -= flat.normalized() * m.dot(flat.normalized()) # the wall has a say in the gradient
			e.move_and_collide(hit.get_remainder().slide(n))
	var at := e.global_position
	for p in GameState.living_players(): # round them, not over them
		var away: Vector3 = (at - p.global_position) * Vector3(1, 0, 1)
		var short := 0.85 * size + 0.45 - away.length()
		if short > 0.0 and away.length() > 0.01:
			at += away.normalized() * short
	at.y = land.surface.ground(at.x, at.z)
	e.global_position = at
	if _go.length() > 0.5:
		e.rotation.y = lerp_angle(e.rotation.y, atan2(-_go.x, -_go.y), minf(1.0, delta * 8.0))

func _land(e: EnemyBase) -> void:
	ph = Ph.STEP
	_t = 0.0
	_ring.visible = false
	e.velocity = Vector3.ZERO
	restart()
	_spent = SPENT
	var at := e.global_position
	AudioBus.play_synth_at("explosion", at, 4.0, 0.5)
	e.spawn_shockwave_ring(BLAST, HOT, at, false)
	for p in GameState.living_players():
		var d: float = p.global_position.distance_to(at)
		p.shake(clampf(1.0 - d / 40.0, 0.0, 0.8))
		if d < BLAST:
			(p.get_node("Damageable") as Damageable).apply_damage(HIT[tier()], e, false, at)
			p.velocity += (p.global_position - at).normalized() * 9.0 + Vector3.UP * 6.0
	landed.emit(at)

func _meet(e: EnemyBase, p: CharacterBody3D) -> void:
	var to := p.global_position + Vector3.UP * 0.9 - (e.global_position + Vector3.UP * 0.85 * size)
	if to.length() > 0.85 * size + 0.9:
		return
	var way := to.normalized()
	var its := maxf(0.0, e.velocity.dot(way))
	var yours := maxf(0.0, -p.velocity.dot(way))
	if is_open and yours > 12.0 and land.skier(p).on:
		_cd = 1.0
		p.velocity *= 0.8
		p.shake(0.5)
		AudioBus.play_synth_at("impact_metal", e.global_position, 4.0, 0.6)
		land.rammed.emit(e, yours)
		e.hp.apply_damage(yours * RAM, p, false, p.global_position)
		return
	if its < 4.0:
		return
	_cd = 1.2
	restart() # it has what it wanted: a loss of nothing leaves nothing to overshoot with
	p.velocity += (way * Vector3(1, 0, 1)).normalized() * 12.0 + Vector3.UP * 5.0
	p.shake(0.9)
	AudioBus.play_synth_at("impact_metal", e.global_position, 3.0, 0.5)
	(p.get_node("Damageable") as Damageable).apply_damage(HIT[tier()], e, false, e.global_position)

# ---------- what it looks like ----------

func _look(delta: float) -> void:
	if stage == 3 and size > SIZE_W:
		var was := size
		size = maxf(SIZE_W, size - (SIZE - SIZE_W) / DECAY * delta)
		(robot.get_node("Model") as Node3D).scale = Vector3.ONE * size
		HitShell.grow(robot, size / was)
	var c := COLD if is_open else HOT
	_glow = lerpf(_glow, 1.7 if is_open else 0.25, minf(1.0, delta * 10.0))
	_skin.set_shader_parameter("tint", c)
	_skin.set_shader_parameter("strength", _glow)
	_light.light_color = c
	_light.position.y = size * 1.9
	_word.position.y = size * 1.9 + 1.0
	_word.modulate = c.lerp(Color.WHITE, 0.3)
	_word.text = "%s\n%s" % [boss_name, tr("OVERSHOOT") if is_open else "β1 %.2f · lr %.2f" % [B1, rate]]
	if _ring.visible:
		_ring.transparency = 0.5 + 0.5 * sin(_t * 18.0) if ph == Ph.LEAP else 0.2
	if stage == 3:
		rate = RATE[tier()] * lerpf(1.0, 1.25, inverse_lerp(SIZE, SIZE_W, size))
