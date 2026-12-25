class_name EchoSight
# @lat: [[level-system#Lights Out]]
extends Node3D
## A level with no lamps in it, and robots nobody gave eyes (def key `echo`).
##
## What makes a sound is what gets seen. Every positional sound in the game goes
## through AudioBus.play_synth_at, and here each one is a pulse that runs out from
## where it was made and leaves points on whatever it passes
## (shaders/echo_sight.gdshader): your steps, a robot's steps, a shell case, a
## press. PING (the ADVERSARIAL PATCH's key, which stands down) sends one 44 m out.
##
## The robots work the same way round. EnemyBase asks `senses` instead of using its
## optics: a robot knows where you are for a moment after it heard you, and at arm's
## length. So a step at a crouch carries 2.5 m, a walk 6, a run 15, a ping 24 and a
## shot 42, the ring you see for a step or a shot ends where the hearing does, and
## what hears you walks to where you WERE. Bangs you are not standing next to pull
## them away from you. A stamping press deafens everything within DEAF_REACH for
## DEAF_SEC: shoot when it lands.
##
## `lights_on` ends it, row by row from the north (WarFrames takes it from there).
## tests/echo_sight_probe, tests/lightsout_level_probe.

signal pinged(at: Vector3)
signal heard(robot: EnemyBase, at: Vector3)
signal row_on(z: float) ## the floodlights north of `z` are on now
signal lights_came_on

const ACTION := AdversarialPatch.ACTION ## rebinds and co-op copies come with it
const SHADER := preload("res://shaders/echo_sight.gdshader")
const LAYER := 1 << 19 ## of its own, so a reflection probe can leave it out

const PING_REACH := 44.0
const PING_SPEED := 36.0
const PING_HOLD := 5.5
const PING_HEARD := 24.0
const PING_COOLDOWN := 1.0

const CREEP := 2.5 ## metres each step carries
const WALK := 6.0
const RUN := 15.0
const LAND := 11.0
const SHOT := 42.0
const BLAST := 46.0

const SHOUT := 9.0         ## how far one tells another
const TOUCH := 3.2         ## no sound needed
const FIX_STEP := 0.7      ## s a robot knows where you are after a step
const FIX_SHOT := 1.5
const FORGET := 4.0        ## s at the spot with nothing more to hear, then it gives up
const GIVE_UP := 14.0      ## s without a sound, there or not
const DEAF_REACH := 30.0
const DEAF_SEC := 0.6

enum Tint {OWN, ROBOT, MACHINE, BELL, WAY, STRANGE}
const TINTS := [Color(0, 0, 0, 0), Color(1.0, 0.2, 0.07, 1), Color(1.0, 0.62, 0.16, 1),
	Color(1.0, 0.9, 0.35, 1), Color(0.3, 1.0, 0.45, 1), Color(0.85, 0.3, 1.0, 1)]
const LOUD_SLOTS := 10
const SOFT_SLOTS := 22

## The one in the running level, or null: every robot asks, so no group lookup.
static var now: EchoSight = null

var dark := true
var fall := 0.0             ## s it takes to get dark, and light again after dismiss
var loud_task := ""         ## a held console that everybody can hear
var rows: Array[float] = [] ## z of each row of floodlights, north first

var _quad: MeshInstance3D
var _fade: Tween
var _mat: ShaderMaterial
var _loud: Array = [] ## each [at, reach, born, speed, hold, tint]
var _soft: Array = []
var _flash: Array = [] ## each [at, reach, strength]
var _clock := 0.0
var _ready_at := 0.0
var _fix := {}   ## robot id -> clock until which it knows where you are
var _home := {}  ## robot id -> where it came from
var _rest := {}  ## robot id -> clock at which it takes a walk
var _lost := {}  ## robot id -> clock since when it has heard nothing
var _there := {} ## robot id -> clock at which it got to where the sound was
var _deaf: Array = [] ## each [where a press came down, clock until it is over]
var _tick := 0.0
var _hum_t := 0.0
var _last_progress := 0.0

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.render_priority = Material.RENDER_PRIORITY_MIN
	var t: Array = TINTS.map(func(c: Color) -> Vector4: return Vector4(c.r, c.g, c.b, c.a))
	_mat.set_shader_parameter("tints", t)
	_quad = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	_quad.mesh = q
	_quad.material_override = _mat
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quad.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_quad.custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	_quad.layers = LAYER
	add_child(_quad)
	if fall > 0.0:
		_dim(0.0, 1.0)
	AudioBus.sounded.connect(_on_sound)
	GameState.shot_registered.connect(_on_shot)
	_settle.call_deferred()

func _settle() -> void:
	if not is_inside_tree():
		return # left in the frame it was built
	# Only in a level built dark: one that gets dark later has taken its picture, and a new
	# mask makes it take another (ARCHON's brain hangs where the cathedral's probe does).
	if fall <= 0.0:
		for n in get_tree().root.find_children("*", "ReflectionProbe", true, false):
			(n as ReflectionProbe).cull_mask &= ~LAYER
	for n in get_tree().get_nodes_in_group("hazard"):
		if n is StampPress and not (n as StampPress).slammed.is_connected(_on_slam):
			(n as StampPress).slammed.connect(_on_slam.bind(n))

## The box a lamp still burns in (the airlock).
func set_lit_box(x0: float, z0: float, x1: float, z1: float) -> void:
	_mat.set_shader_parameter("lit_box", Vector4(x0, z0, x1, z1))

# ---------- what is seen ----------

## A sound you can see. `big` ones keep their own slots, so a room full of
## footsteps never wipes a ping.
func pulse(at: Vector3, reach: float, hold: float, tint: int = Tint.OWN, speed: float = 22.0, big: bool = false) -> void:
	if not dark:
		return
	var into := _loud if big else _soft
	into.append([at, reach, _clock, speed, hold, tint])
	if into.size() > (LOUD_SLOTS if big else SOFT_SLOTS):
		into.pop_front()

func flash(at: Vector3, reach: float, strength: float) -> void:
	for f in _flash: # a burst holds one light up; it does not strobe
		if (f[0] as Vector3).distance_to(at) < 6.0:
			f[0] = at
			f[1] = maxf(f[1], reach)
			f[2] = maxf(f[2], strength)
			return
	_flash.append([at, reach, strength])
	if _flash.size() > 4:
		_flash.pop_front()

## How plainly the last pulse shows this spot, 1 to 0 (the radar draws robots by it).
func shown(at: Vector3) -> float:
	if not dark:
		return 1.0
	var best := 0.0
	for p in _loud + _soft:
		var d := at.distance_to(p[0])
		if d < p[1]:
			var since: float = _clock - p[2] - d / p[3]
			if since >= 0.0:
				best = maxf(best, 1.0 - since / 1.4)
	return best

func _process(delta: float) -> void:
	_clock += delta
	if not dark:
		return
	for f in _flash:
		f[2] *= exp(-delta / 0.2)
	_flash = _flash.filter(func(f: Array) -> bool: return f[2] > 0.02)
	var live := func(p: Array) -> bool: return _clock - p[2] < p[1] / p[3] + p[4] * 5.0
	_loud = _loud.filter(live)
	_soft = _soft.filter(live)
	_hum(delta)
	_upload()

func _upload() -> void:
	var at := PackedVector4Array()
	var how := PackedVector4Array()
	for p in _loud + _soft:
		var o: Vector3 = p[0]
		at.append(Vector4(o.x, o.y, o.z, p[1]))
		how.append(Vector4(_clock - p[2], p[3], p[4], float(p[5])))
	_mat.set_shader_parameter("pulses", at.size())
	at.resize(LOUD_SLOTS + SOFT_SLOTS)
	how.resize(LOUD_SLOTS + SOFT_SLOTS)
	_mat.set_shader_parameter("pulse_at", at)
	_mat.set_shader_parameter("pulse_how", how)
	var bodies := PackedVector4Array()
	var tall := PackedFloat32Array()
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or bodies.size() >= 24:
			continue
		var o := e.global_position
		var s := _size_of(e)
		bodies.append(Vector4(o.x, o.y, o.z, s.x))
		tall.append(s.y)
	_mat.set_shader_parameter("bodies", bodies.size())
	bodies.resize(24)
	tall.resize(24)
	_mat.set_shader_parameter("body_at", bodies)
	_mat.set_shader_parameter("body_tall", tall)
	var fa := PackedVector4Array()
	var fe := PackedFloat32Array()
	for f in _flash:
		var o: Vector3 = f[0]
		fa.append(Vector4(o.x, o.y, o.z, f[1]))
		fe.append(f[2] * GraphicsSettings.flash_intensity)
	_mat.set_shader_parameter("flashes", fa.size())
	fa.resize(4)
	fe.resize(4)
	_mat.set_shader_parameter("flash_at", fa)
	_mat.set_shader_parameter("flash_e", fe)

static func _size_of(e: EnemyBase) -> Vector2:
	for c in e.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is CapsuleShape3D:
			var cap := (c as CollisionShape3D).shape as CapsuleShape3D
			return Vector2(cap.radius * 1.9 + 0.35, (c as Node3D).position.y + cap.height * 0.5 + 0.6)
	return Vector2(1.2, 2.6)

# ---------- the player ----------

func _physics_process(delta: float) -> void:
	for p in GameState.players():
		if p.get("_dead") != true and _pin(p).just_pressed(ACTION):
			ping(p)
			break
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.25
		_listen()

func _pin(p: Node) -> PlayerInput:
	var pi = p.get("input")
	return pi if pi is PlayerInput else PlayerInput.new()

## 0 = ready again.
func recharge() -> float:
	return maxf(0.0, _ready_at - _clock)

func ping(p: Node3D) -> bool:
	if not dark or recharge() > 0.0:
		return false
	_ready_at = _clock + PING_COOLDOWN
	var at := p.global_position + Vector3.UP * 1.2
	pulse(at, PING_REACH, PING_HOLD, Tint.OWN, PING_SPEED, true)
	AudioBus.play_synth_ui("sonar_ping", -5.0, 1.0)
	noise(p.global_position, PING_HEARD, p, FIX_STEP)
	pinged.emit(at)
	return true

func _on_shot() -> void:
	var p := GameState.primary_player() as Node3D
	if p == null:
		return
	var cam := p.get_viewport().get_camera_3d()
	var at := p.global_position + Vector3.UP * 1.4
	if cam:
		at = cam.global_position - cam.global_basis.z * 1.5
	flash(at, 15.0, 0.75)
	pulse(at, SHOT, 0.9, Tint.OWN, 60.0, true)
	noise(p.global_position, SHOT, p, FIX_SHOT)

func _player_near(at: Vector3) -> Node3D:
	for p in GameState.players():
		if (p as Node3D).global_position.distance_to(at) < 2.2:
			return p
	return null

func _on_sound(id: String, at: Vector3, db: float) -> void:
	if id == "explosion":
		flash(at, 26.0, 0.9)
		pulse(at, BLAST, 1.6, Tint.MACHINE, 48.0, true)
		noise(at, BLAST, null)
		return
	var p := _player_near(at)
	if id == "footstep":
		_step(p, at, db)
	elif id.begins_with("servo_step") or id == "rotor_whir" or id == "mech_step":
		pulse(at, 6.5, 0.7, Tint.ROBOT, 14.0)
	elif p == null and db > -18.0:
		pulse(at, clampf(remap(db, -18.0, 0.0, 3.0, 10.0), 3.0, 12.0), 0.6, Tint.MACHINE)

func _step(p: Node3D, at: Vector3, db: float) -> void:
	var carries := WALK
	if p and "velocity" in p:
		var v: Vector3 = p.get("velocity")
		var pace := Vector2(v.x, v.z).length()
		carries = CREEP if p.get("_is_crouching") == true else (RUN if pace > 7.0 else WALK)
		if db > -7.0: # a landing, a slide, a vault
			carries = maxf(carries, LAND)
	pulse(at, carries, 0.8 if carries < RUN else 1.2, Tint.OWN, 16.0)
	if p:
		noise(at, carries, p, FIX_STEP)

# ---------- the robots ----------

## A sound robots hear out to `reach` metres. `by` is the player who made it, and
## whoever hears it knows where they are for `hold` s; without one it is just a bang
## over there. Returns how many heard it.
func noise(at: Vector3, reach: float, by: Node3D, hold: float = FIX_STEP) -> int:
	var n := 0
	for r in get_tree().get_nodes_in_group("enemy"):
		var e := r as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD or deaf(e.global_position):
			continue
		if e.global_position.distance_to(at) > reach:
			continue
		var id := e.get_instance_id()
		if by:
			_fix[id] = maxf(_fix.get(id, 0.0), _clock + hold)
		_lost[id] = _clock
		_there.erase(id)
		e.hear(at, by)
		heard.emit(e, at)
		n += 1
	return n

## Whether a robot with no optics knows where `t` is right now (EnemyBase).
func senses(e: EnemyBase, t: Node3D) -> bool:
	var d := e.global_position.distance_to(t.global_position)
	if d <= TOUCH:
		return true
	if not t.is_in_group("player"):
		return d <= RUN # another machine never stops humming
	return _clock < _fix.get(e.get_instance_id(), -1.0)

func deaf(at: Vector3) -> bool:
	for d in _deaf:
		if _clock < d[1] and at.distance_to(d[0]) < DEAF_REACH:
			return true
	return false

func _on_slam(press: Node3D) -> void:
	_deaf = _deaf.filter(func(d: Array) -> bool: return _clock < d[1])
	_deaf.append([press.global_position, _clock + DEAF_SEC])
	pulse(press.global_position + Vector3.UP * 0.5, 24.0, 0.8, Tint.MACHINE, 34.0, true)

## Four times a second: who has lost you, and who is due for a walk.
func _listen() -> void:
	for r in get_tree().get_nodes_in_group("enemy"):
		var e := r as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD:
			continue
		var id := e.get_instance_id()
		if not _home.has(id):
			_home[id] = e.global_position
			_rest[id] = _clock + randf_range(1.0, 5.0)
		if e.state == EnemyBase.State.IDLE or e.state == EnemyBase.State.PATROL:
			if _clock > _rest[id] and not e.has_beat():
				_rest[id] = _clock + randf_range(5.0, 10.0)
				var a := randf() * TAU
				e.walk_to((_home[id] as Vector3) + Vector3(cos(a), 0, sin(a)) * randf_range(4.0, 11.0))
		elif _clock > _fix.get(id, 0.0):
			var there: float = Vector2(e.global_position.x, e.global_position.z).distance_to(
					Vector2(e._last_known_target_pos.x, e._last_known_target_pos.z))
			if not _lost.has(id):
				_lost[id] = _clock
			if there < 2.5 and not _there.has(id):
				_there[id] = _clock
			# Some sounds come from where no robot can stand.
			if _clock - _there.get(id, INF) > FORGET or _clock - _lost[id] > GIVE_UP:
				_lost.erase(id)
				_there.erase(id)
				e.lose_track()
				_rest[id] = _clock + randf_range(2.0, 5.0)

## What gives itself away. Asked every time: a stage's shards come with the stage.
func hum() -> Array:
	return get_tree().get_nodes_in_group("shard")

## A fuse hums every other second; a console being thrown is heard all over.
func _hum(delta: float) -> void:
	_hum_t -= delta
	if _hum_t > 0.0:
		return
	_hum_t = 1.6
	for n in hum():
		pulse(n.global_position + Vector3.UP * 0.8, 8.0, 0.9, Tint.BELL, 9.0)
	if loud_task != "" and is_instance_valid(GameState):
		for t in GameState.level_tasks:
			if String(t.get("id", "")) == loud_task and not t.get("done", false):
				var got := float(t.get("progress", 0.0))
				if got > _last_progress:
					for o in get_tree().get_nodes_in_group("objective"):
						if o is HoldConsole:
							pulse((o as Node3D).global_position + Vector3.UP, 32.0, 0.9, Tint.BELL, 26.0, true)
							noise((o as Node3D).global_position, 38.0, null)
				_last_progress = got

# ---------- the lights ----------

const ROW_SEC := 0.42

## Row by row from the north, then the dark is gone for good.
func lights_on() -> void:
	if not dark:
		return
	var tw := create_tween()
	tw.tween_interval(0.9) # the breaker has gone over and nothing has happened yet
	for i in rows.size():
		tw.tween_callback(_row.bind(rows[i]))
		tw.tween_interval(ROW_SEC)
	tw.tween_callback(_all_on)

## The lamps were never out (ArchonMemory): eyes work again at once, the picture after `fall`.
func dismiss() -> void:
	if now == self:
		now = null
	dark = false
	_dim(1.0, 0.0).tween_callback(queue_free)

func _dim(from: float, to: float) -> Tween:
	if _fade:
		_fade.kill()
	_mat.set_shader_parameter("dark", from)
	_fade = create_tween()
	_fade.tween_method(func(v: float) -> void: _mat.set_shader_parameter("dark", v), from, to, maxf(fall, 0.01))
	return _fade

func _row(z: float) -> void:
	_mat.set_shader_parameter("lit_z", z)
	row_on.emit(z)
	AudioBus.play_synth_at("impact_metal", Vector3(0, 8, z), 3.0, 0.5)

func _all_on() -> void:
	dark = false
	_quad.visible = false
	_loud.clear()
	_soft.clear()
	lights_came_on.emit()
