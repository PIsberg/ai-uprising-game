class_name AttentionHead
# @lat: [[level-system#The Attention Head]]
extends Node3D
## THE ATTENTION HEAD (def key `attention`): an eye the size of a moon that opens over
## the level, and while it looks, whatever moves in its light is burned.
##
## It opens (WARN seconds), looks (LOOK), shuts, and comes back EVERY seconds later.
## What it can see is what its light falls on (sees): behind something solid there is
## shade, and in the shade anyone may move. In the light a body that moves fills its
## measure in under half a second, and then a beam comes down on it.
##
## Robots know. One that is lit stands where it is and goes on shooting (hold, asked by
## EnemyBase), so for four seconds everybody is where they were. What still moves is
## what cannot help it: a dog or a skitter that leaps, a robot in mid-charge, and one
## that a shove, a blast or an OVERLOAD has thrown. The last is the player's to arrange.

signal opened            ## it looks
signal shut
signal burned(who: Node3D)

enum Is { SHUT, OPENING, LOOKING }

const SKIN := preload("res://shaders/attention_head.gdshader")

const FAR := 210.0        ## m off
const ELEVATION := 31.0   ## degrees over the horizon: in view of who looks straight ahead, and a 4 m wall throws 6.6 m of shade
const BESIDE := 32.0      ## degrees to the left of the landmark, whose sign it would hide
const RADIUS := 44.0
const SOON := 6.0         ## s before it looks the clock comes up
const STILL := 0.8        ## m/s that is still standing still
const STILL_ROBOT := 1.3
const FILL := 0.45        ## s of walking till it strikes ...
const FILL_ROBOT := 0.28
const EBB := 0.9          ## ... and of standing till it has forgotten
const SPARE := 1.1        ## s it leaves somebody alone after a strike; a thrown robot it does not
const BURN := 24.0
const BURN_TIER := [0.7, 1.0, 1.35]
const BURN_ROBOT := 340.0
const MOVED := 3          ## thrown robots burned for ATTENTION IS ALL YOU NEED
const LIGHT := Color(0.86, 0.8, 1.0)
const LIGHT_ENERGY := 4.5
const DIM := 0.6          ## of the level's own light goes while it looks: the shade has to be seen
const TEACH := "THE ATTENTION HEAD opens twice a minute and burns whatever moves in its light. Stand still, or stay in the shade. Robots that shoot know it, robots that leap do not. Shove one, or blast it off its feet, while it looks."

## The one in the running level, or null.
static var now: AttentionHead = null

var first := 25.0
var every := 28.0
var warn := 2.6
var look := 4.5
var heading := Vector3(0.7, 0, 0.7) ## over the ground, towards it

var state := Is.SHUT
var clock: SplitClock
var measure := {}       ## player -> 0..1 of what it takes to be struck
var lit := {}           ## player -> it sees them
var moved := 0          ## thrown robots it has burned

var _left := 0.0
var _to := Vector3.UP
var _was := {}          ## body -> where it was last tick
var _spare := {}        ## player -> s
var _robot_lit := {}    ## robot id -> it stands in the light
var _robot_seen := {}   ## robot id -> 0..1
var _robot_spare := {}  ## robot id -> s it is left alone
var _ask := 0
var _eye: MeshInstance3D
var _mat: ShaderMaterial
var _sun: DirectionalLight3D
var _open := 0.0
var _gaze := Vector2.ZERO
var _gaze_to := Vector2.ZERO
var _wander := 0.0
var _voice: AudioStreamPlayer
var _env: Environment
var _ambient := 0.0
var _others := {}       ## the level's own suns -> their energy
var _dimmed := 0.0

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _kill_label() -> String:
	return "ATTENTION HEAD"

func _ready() -> void:
	_left = first
	heading.y = 0.0
	heading = heading.rotated(Vector3.UP, deg_to_rad(BESIDE))
	_to = heading.normalized().rotated(heading.normalized().cross(Vector3.UP), deg_to_rad(ELEVATION))
	_eye = MeshInstance3D.new()
	_eye.name = "Eye"
	var s := SphereMesh.new()
	s.radius = RADIUS
	s.height = RADIUS * 2.0
	s.radial_segments = 64
	s.rings = 32
	_eye.mesh = s
	_mat = ShaderMaterial.new()
	_mat.shader = SKIN
	_eye.material_override = _mat
	_eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_eye)
	_eye.position = _to * FAR
	_eye.look_at_from_position(_eye.position, Vector3.ZERO)
	_sun = DirectionalLight3D.new()
	_sun.name = "Gaze"
	_sun.light_color = LIGHT
	_sun.light_energy = 0.0
	_sun.shadow_enabled = true # not for looks: the shade is where it cannot see
	_sun.shadow_opacity = 1.0
	_sun.shadow_contact_shadows_allow = false # the level's own sun alone, where a level asks
	_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_sun.directional_shadow_max_distance = 90.0
	_sun.visible = false
	add_child(_sun)
	_sun.look_at_from_position(Vector3.ZERO, -_to)
	for n in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		_env = (n as WorldEnvironment).environment
		_ambient = _env.ambient_light_energy if _env else 0.0
	for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		if n != _sun:
			_others[n] = (n as DirectionalLight3D).light_energy
	_voice = AudioStreamPlayer.new()
	_voice.stream = AudioBus.synth("eye_look")
	_voice.bus = "SFX"
	_voice.volume_db = -60.0
	add_child(_voice)
	clock = SplitClock.new()
	add_child(clock)
	GameState.player_died.connect(func() -> void: _shut(every * 0.5)) # play goes on where they fell

# ---------- what it sees ----------

## Its light falls on `at` (a body's feet): nothing solid between that chest and it.
func sees(at: Vector3) -> bool:
	var from := at + Vector3.UP * 1.1
	var q := PhysicsRayQueryParameters3D.create(from, from + _to * 140.0, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func looking() -> bool:
	return state == Is.LOOKING

## `e` stands in its light while it looks: no moment for a hop.
static func watches(e: EnemyBase) -> bool:
	return now != null and now.state == Is.LOOKING and now._robot_lit.get(e.get_instance_id(), false)

## EnemyBase asks every tick, between making up its mind and moving. A robot in the
## light does not walk. One that is staggered or in a move of its own cannot help it.
func hold(e: EnemyBase) -> void:
	if e.state == EnemyBase.State.STAGGER or not watches(e):
		return
	e.velocity.x = 0.0
	e.velocity.z = 0.0
	if e.pilot_flies():
		e.velocity.y = 0.0

# ---------- the round ----------

func _physics_process(delta: float) -> void:
	_left -= delta
	if state != Is.SHUT and _flooding():
		_shut(8.0) # one thing to run from at a time
	match state:
		Is.SHUT:
			if _left <= warn and not _flooding():
				state = Is.OPENING
				_left = warn
				AudioBus.play_synth_ui("eye_open", -4.0)
				GameState.teach_once("attention_head", TEACH)
		Is.OPENING:
			if _left <= 0.0:
				_start()
		Is.LOOKING:
			_judge(delta)
			if _left <= 0.0:
				_shut(every)

func _flooding() -> bool:
	for n in get_tree().get_nodes_in_group("flood_surge"):
		if n.call("coming"):
			return true
	return false

## It shuts and is not seen again (ArchonMemory).
func dismiss() -> void:
	if state != Is.SHUT:
		_shut(INF)
	set_physics_process(false)
	clock.visible = false
	get_tree().create_timer(1.2, false).timeout.connect(queue_free)

func _start() -> void:
	state = Is.LOOKING
	_left = look
	measure.clear()
	_robot_seen.clear()
	_robot_spare.clear()
	_was.clear()
	_ask = 0
	for n in get_tree().get_nodes_in_group("enemy"):
		if n is EnemyBase:
			_robot_lit[n.get_instance_id()] = sees((n as Node3D).global_position)
	opened.emit()

func _shut(again: float) -> void:
	state = Is.SHUT
	_left = again
	measure.clear()
	_robot_lit.clear()
	AudioBus.play_synth_ui("eye_shut", -8.0)
	shut.emit()

## m/s of `body` since the last tick; a teleport is not a walk.
func _speed(body: Node3D, delta: float) -> float:
	var at := body.global_position
	var from: Vector3 = _was.get(body.get_instance_id(), at)
	_was[body.get_instance_id()] = at
	var d := at.distance_to(from)
	return 0.0 if d > 4.0 else d / delta

func _judge(delta: float) -> void:
	for p: Node3D in GameState.players():
		var hp := p.get_node_or_null("Damageable") as Damageable
		var v := _speed(p, delta)
		_spare[p] = maxf(0.0, float(_spare.get(p, 0.0)) - delta)
		lit[p] = sees(p.global_position)
		var m: float = measure.get(p, 0.0)
		if lit[p] and v > STILL and _spare[p] <= 0.0 and hp and hp.is_alive():
			# A crouched step takes twice as long to notice as a walk, a sprint less.
			m += delta / FILL * clampf(v / 5.5, 0.4, 1.4)
		else:
			m -= delta / EBB
		if m >= 1.0:
			m = 0.0
			_spare[p] = SPARE
			_strike(p.global_position, 1.0)
			hp.apply_damage(BURN * BURN_TIER[clampi(GameState.difficulty, 0, 2)], self)
			if p.has_method("shake"):
				p.call("shake", 0.5)
			burned.emit(p)
		measure[p] = clampf(m, 0.0, 1.0)
	_ask += 1
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD or e.hijacked or e.ice != null:
			continue
		var id := e.get_instance_id()
		var v := _speed(e, delta)
		if not _robot_lit.has(id) or (_ask + id) % 6 == 0:
			_robot_lit[id] = sees(e.global_position)
		var m: float = _robot_seen.get(id, 0.0)
		_robot_spare[id] = maxf(0.0, float(_robot_spare.get(id, 0.0)) - delta)
		m += delta / FILL_ROBOT if v > STILL_ROBOT and _robot_lit[id] and _robot_spare[id] <= 0.0 else -delta / EBB
		if m >= 1.0:
			m = 0.0
			if not e.was_thrown(): # or it burns for the stagger the last strike gave it
				_robot_spare[id] = SPARE
			_burn(e)
		_robot_seen[id] = maxf(0.0, m)

func _burn(e: EnemyBase) -> void:
	var at := e.global_position
	var thrown := e.was_thrown()
	var who := _nearest_player(at) if thrown else null
	_strike(at, 1.6)
	GameState.apply_secondary_damage(e.hp, minf(BURN_ROBOT, e.hp.current_health), who if who else self, at + _to * 3.0, true)
	burned.emit(e)
	if thrown and not e.hp.is_alive():
		GameState.note_environmental_kill("attention", at)
		moved += 1
		if moved == MOVED:
			GameState.all_you_need.emit()

func _nearest_player(at: Vector3) -> Node3D:
	var best: Node3D = null
	var most := INF
	for p: Node3D in GameState.players():
		var d := p.global_position.distance_to(at)
		if d < most:
			most = d
			best = p
	return best

# ---------- what is seen ----------

func _process(delta: float) -> void:
	var want := 0.0
	if state == Is.OPENING:
		want = lerpf(0.12, 1.0, smoothstep(0.0, 1.0, 1.0 - _left / warn))
	elif state == Is.LOOKING:
		want = 1.0
	_open = move_toward(_open, want, delta * (2.2 if want < _open else 1.4))
	_mat.set_shader_parameter("open", _open)
	_mat.set_shader_parameter("looking", move_toward(float(_mat.get_shader_parameter("looking") if _mat.get_shader_parameter("looking") != null else 0.0), 1.0 if state == Is.LOOKING else 0.0, delta * 3.0))
	var glare := smoothstep(0.35, 1.0, _open)
	_sun.light_energy = LIGHT_ENERGY * glare
	_sun.visible = glare > 0.01
	if glare != _dimmed:
		_dimmed = glare
		if _env:
			_env.ambient_light_energy = _ambient * (1.0 - DIM * glare)
		for l in _others.keys():
			if is_instance_valid(l):
				l.light_energy = _others[l] * (1.0 - DIM * glare)
	_look_about(delta)
	_say(delta)
	_draw_clock(delta)

## It looks at who is nearest to being struck, else round the level.
func _look_about(delta: float) -> void:
	var who: Node3D = null
	var most := 0.15
	for p in measure.keys():
		if is_instance_valid(p) and measure[p] > most:
			most = measure[p]
			who = p
	_wander -= delta
	if who:
		var l := who.global_position / 60.0
		var side := heading.normalized().cross(Vector3.UP)
		_gaze_to = Vector2(-l.dot(side), -0.16 + l.dot(heading.normalized()) * -0.2).limit_length(0.3)
	elif _wander <= 0.0:
		_wander = randf_range(0.35, 0.9)
		_gaze_to = Vector2(randf_range(-0.26, 0.26), randf_range(-0.2, 0.08))
	_gaze = _gaze.lerp(_gaze_to, 1.0 - exp(-delta * 12.0))
	_mat.set_shader_parameter("gaze", _gaze)
	_mat.set_shader_parameter("focus", most if who else 0.0)

func _say(delta: float) -> void:
	var on := state == Is.LOOKING
	if on and not _voice.playing:
		_voice.play()
	_voice.volume_db = move_toward(_voice.volume_db, -10.0 if on else -60.0, delta * (120.0 if on else 60.0))
	if _voice.playing and _voice.volume_db < -55.0 and not on:
		_voice.stop()

func _draw_clock(delta: float) -> void:
	clock.tick(delta)
	var all := GameState.players()
	for i in mini(all.size(), clock.faces.size()):
		var f: Dictionary = clock.faces[i]
		var p := all[i] as Node3D
		var till := _left if state != Is.SHUT else _left - warn
		var total := till + (warn if state == Is.SHUT else 0.0)
		f["box"].visible = state != Is.SHUT or total < SOON
		if not f["box"].visible:
			continue
		if state != Is.LOOKING:
			clock.show_face(i, "%.1f" % maxf(0.0, total), Color(0.8, 0.74, 1.0), total / SOON)
			f["hint"].text = tr("IT OPENS")
			f["hint"].modulate = Color(0.9, 0.86, 1.0)
			continue
		var m: float = measure.get(p, 0.0)
		var free: bool = not lit.get(p, true)
		var col := Color(0.5, 1.0, 0.68) if free else Color(1.0, 0.92, 0.6).lerp(Color(1.0, 0.25, 0.2), clampf(m * 1.6, 0.0, 1.0))
		clock.show_face(i, "%.1f" % maxf(0.0, _left), col, m)
		f["hint"].text = tr("IN THE SHADE") if free else tr("DO NOT MOVE")
		f["hint"].modulate = col.lerp(Color.WHITE, 0.4)

## A beam from the pupil to `at`.
func _strike(at: Vector3, wide: float) -> void:
	AudioBus.play_synth_at("eye_burn", at, 4.0, randf_range(0.94, 1.06))
	var scene := get_tree().current_scene
	var beam := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.9 * wide
	c.bottom_radius = 0.16 * wide
	c.height = FAR
	c.radial_segments = 12
	c.rings = 1
	beam.mesh = c
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.albedo_color = Color(0.9, 0.8, 1.0, 0.9)
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(beam)
	var y := _to
	var x := y.cross(Vector3.FORWARD).normalized()
	beam.global_transform = Transform3D(Basis(x, y, x.cross(y)), at + _to * FAR * 0.5)
	var tw := beam.create_tween()
	tw.tween_property(beam, "scale", Vector3(0.05, 1.0, 0.05), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.tween_callback(beam.queue_free)
	var hit := Node3D.new()
	scene.add_child(hit)
	hit.global_position = at + Vector3.UP * 0.4
	ExplosionFX.detonate(hit, 1.1 * wide, LIGHT)
	get_tree().create_timer(3.0, false).timeout.connect(hit.queue_free)
