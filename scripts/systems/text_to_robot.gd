class_name TextToRobot
# @lat: [[meta-systems#Text to Robot]]
extends Node3D
## The TEXT TO ROBOT skirmish event: a prompt hangs in the air, and under it a cloud of noise is
## being made into what it says, in 50 steps. Shoot a word and it says something else. A word
## counts from the step it is set at, and they are set as an image model settles things: how big
## first, then what it is, then what it is made of, and last of all its mood. Beside it sits the
## PROMPT ENGINEER, who types every word back to what it had in mind, always to GIANT TITANIUM WAR
## MECH, ANGRY, and once more in the last moment; shot often enough it is silent for a while.
## What comes out is a robot like any other of its kind, in that size, of that stuff, and
## ANGRY, SLEEPY (until somebody comes near or hits it) or FRIENDLY (it fights for the player).
## tests/text_to_robot_probe.

signal sampled(robot: EnemyBase)
signal ended

enum Ph { LAY, SAMPLE, FORM, LIVE, OVER }
enum { SIZE, STUFF, KIND, MOOD }

const WORDS: Array[Array] = [ ## the first of each is what the engineer wants
	["GIANT", "TINY", "NORMAL"],
	["TITANIUM", "CARDBOARD", "GLASS"],
	["WAR MECH", "DOG", "ANDROID"],
	["ANGRY", "SLEEPY", "FRIENDLY"],
]
const KINDS: Array[String] = ["mech", "dog", "android"]
const STEPS := 50
const SET_AT: Array[int] = [14, 36, 25, 47]          ## the step each word counts from
const TIME: Array[float] = [25.0, 21.0, 18.0]        ## s for all the steps, by difficulty
const EVERY: Array[float] = [3.4, 2.6, 2.0]          ## s between two words of the engineer's
const TELL: Array[float] = [0.9, 0.7, 0.55]          ## s a word blinks before it is typed over
const LAST: Array[float] = [0.85, 0.65, 0.5]         ## s before a word is set: its last chance, and yours
const QUIET: Array[float] = [6.0, 5.0, 4.0]          ## s it is silent when it has been shot
const NERVE: Array[float] = [70.0, 110.0, 150.0]     ## damage that takes
const BIG: Array[float] = [1.4, 0.55, 1.0]
const HULL: Array[float] = [1.8, 0.4, 1.0]           ## health, by size
const LEGS: Array[float] = [0.85, 1.35, 1.0]
const SOAK: Array[float] = [0.6, 2.2, 3.5]           ## of a shot, by stuff
const COAT: Array[Color] = [Color(0.8, 0.86, 0.95), Color(0.8, 0.6, 0.38), Color(0.55, 0.9, 1.0)]
const ANGER := 1.25                                  ## its pace
const DROWSY := 0.6
const ALLY := 30.0
const WAKES := 5.0                                   ## m: nearer than that it wakes up
const SHARDS := 3.2                                  ## m round glass that breaks
const CUT := 14.0
const FORM := 1.1
const SPECKS := 1500
const A_TICK := 180                                  ## specks: a robot's at once took 40 ms
const ASIDE := 5.2                                   ## m from the noise to the engineer
const TALL := 5.7                                    ## m of air it needs
const HALF := 4.0                                    ## m from the middle of the prompt to its end
const PAY := 60                                      ## for the robot, and as much for every word of the engineer's
const HINT := "Shoot a word of the prompt and it says something else. Each word counts from the moment its line runs out."

var side := Vector3.RIGHT      ## towards the engineer
var high := 7.0                ## m of the upper line of words
var ph := Ph.LAY
var words: Array[Word] = []
var writer: Writer
var robot: EnemyBase
var step := 0

var _t := 0.0
var _next := 1.2               ## s until the engineer types again
var _tell := -1.0
var _at := -1                  ## the word it is about to type over
var _jolt := 0.0
var _board: Node3D
var _title: Label3D
var _foot: Label3D
var _clouds: Array[MultiMeshInstance3D] = []
var _mat: ShaderMaterial
var seats: Array[PackedVector3Array] = [[], [], []] ## where the specks belong, by kind
var _puppets: Array[Node3D] = []
var _skins: Array[Sampler] = [null, null, null]
var _swap := {}
var _awake := false
var _zzz: Label3D
var _clock := 0.0

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

# ---------- where there is room for it ----------

## Near `at` (on the floor), in sight of it, with room for a giant and for a desk beside it:
## {at, side, high}, or {}.
static func find(world: World3D, at: Vector3) -> Dictionary:
	var space := world.direct_space_state
	var nav_y := FloorRoom.nav_height(world, at)
	var eye := at + Vector3.UP * 1.6
	var turn := randf() * TAU
	for away: float in [13.0, 11.0, 15.0, 9.0]:
		for i in 14:
			var p := at + Vector3.RIGHT.rotated(Vector3.UP, turn + TAU * i / 14.0) * away
			var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.UP * 9.0, 1))
			var air: float = 9.0 if up.is_empty() else up["position"].y - at.y
			if air < TALL or not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, p + Vector3.UP * 2.5, 1)).is_empty():
				continue
			if is_nan(FloorRoom.floor_at(world, p, 3.0)) or not FloorRoom.level_with(world, p, nav_y):
				continue
			var high := minf(air - 0.9, 7.0)
			if not _clear_round(space, Vector3(p.x, at.y + high - 0.6, p.z)):
				continue
			var over := (p - at).normalized().cross(Vector3.UP)
			for m: float in [1.0, -1.0]:
				var q := p + over * m * ASIDE
				if is_nan(FloorRoom.floor_at(world, q, 1.6)) or not FloorRoom.level_with(world, q, nav_y):
					continue
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, q + Vector3.UP * 1.4, 1)).is_empty():
					return {"at": Vector3(p.x, FloorRoom.floor_at(world, p, 3.0), p.z), "side": over * m, "high": high}
	return {}

## The board turns to whoever is nearest, so it needs its half width free on every side.
static func _clear_round(space: PhysicsDirectSpaceState3D, c: Vector3) -> bool:
	for i in 12:
		var to := c + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 12.0) * (HALF + 0.2)
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(c, to, 1)).is_empty():
			return false
	return true

# ---------- what it is made of ----------

func _ready() -> void:
	add_to_group("text_to_robot")
	_board = Node3D.new()
	_board.position.y = high
	add_child(_board)
	for i in WORDS.size():
		var w := Word.new()
		w.of = self
		w.i = i
		w.position = Vector3(-1.95 if i % 2 == 0 else 1.95, 0.0 if i < 2 else -1.3, 0)
		_board.add_child(w)
		words.append(w)
	_title = _label(_board, Vector3(0, 0.85, 0), 40, Color(0.7, 0.75, 0.85))
	_title.text = "> " + tr("a highly detailed robot, 4k:")
	_foot = _label(_board, Vector3(0, -2.05, 0), 34, Color(0.6, 0.64, 0.72))
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/denoise_points.gdshader")
	_mat.set_shader_parameter("mid", global_position + Vector3.UP * 1.9)
	_mat.set_shader_parameter("flash", GraphicsSettings.flash_intensity)
	writer = Writer.new()
	writer.of = self
	add_child(writer)
	writer.position = side * ASIDE
	for k in KINDS.size():
		var stage := GeneShow.hologram(load(LevelBuilder.ENEMY_SCENES[KINDS[k]]), null)
		add_child(stage)
		stage.scale = Vector3.ONE * 0.999 # a model may fit itself over its first frames
		for m: VisualInstance3D in stage.find_children("*", "VisualInstance3D", true, false):
			m.layers = 0
		_puppets.append(stage)
		_clouds.append(null)
	_face(1.0)
	_say_foot()

static func _label(on: Node, at: Vector3, font: int, c: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = font
	l.pixel_size = 0.0075
	l.outline_size = 10
	l.modulate = c
	l.position = at
	on.add_child(l)
	return l

## Letters of `most` metres a pixel, or as small as `wide` metres ask for.
static func _fit(l: Label3D, wide: float, most: float) -> void:
	var now := ThemeDB.fallback_font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x
	l.pixel_size = minf(most, wide / maxf(now, 1.0))

func _make_cloud(k: int) -> void:
	seats[k] = _skins[k].out
	_skins[k] = null
	_puppets[k].queue_free()
	_puppets[k] = null
	var rng := RandomNumberGenerator.new()
	rng.seed = 42 + k
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	mm.mesh = q
	mm.instance_count = seats[k].size()
	mm.custom_aabb = AABB(Vector3(-9, -6, -9), Vector3(18, 16, 18))
	for i in seats[k].size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, seats[k][i]))
		mm.set_instance_custom_data(i, Color(rng.randfn(), rng.randfn(), rng.randfn(), rng.randf()))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = _mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	add_child(node)
	_clouds[k] = node

# ---------- the prompt ----------

## What the prompt says at `i`: the number of the word.
func says(i: int) -> int:
	return words[i].n

## The word that is set next, or -1.
func due() -> int:
	var best := -1
	for i in SET_AT.size():
		if step < SET_AT[i] and (best < 0 or SET_AT[i] < SET_AT[best]):
			best = i
	return best

## s until word `i` is set.
func left(i: int) -> float:
	return SET_AT[i] * TIME[tier()] / STEPS - _t

## A shot at word `i`: the next of its kind.
func shot(i: int) -> void:
	if ph != Ph.SAMPLE or step >= SET_AT[i]:
		return
	words[i].put((words[i].n + 1) % WORDS[i].size())
	AudioBus.play_synth_at("router_switch", words[i].global_position, 0.0, 1.3)
	_changed()
	if words[i].n != 0 and randf() < 0.4:
		writer.say(["That is not what I typed.", "Do not touch my prompt.", "I am an artist."].pick_random())

func _changed() -> void:
	_jolt = maxf(_jolt, 0.35) # some of the noise comes back with another word
	_show()

func _show() -> void:
	for k in _clouds.size():
		if _clouds[k]:
			_clouds[k].visible = k == says(KIND) and ph < Ph.LIVE
	_mat.set_shader_parameter("coat", COAT[says(STUFF)])

## The engineer: one word at a time, the one that is set next.
func _type(delta: float) -> void:
	if writer.quiet > 0.0:
		_tell = -1.0
		_at = -1
		_next = maxf(_next, 0.5)
		return
	if _at >= 0:
		_tell -= delta
		if step >= SET_AT[_at]:
			_at = -1
		elif _tell <= 0.0:
			words[_at].put(0)
			AudioBus.play_synth_at("ctx_type", writer.global_position + Vector3.UP, 4.0, 0.8)
			_changed()
			_at = -1
			_next = EVERY[tier()]
		return
	_next -= delta
	var i := due()
	if i < 0 or says(i) == 0:
		return
	var wait := left(i) - TELL[tier()] - LAST[tier()] # until it has to begin
	if (wait <= 0.0 and wait > -0.2) or (_next <= 0.0 and wait > 0.0):
		_at = i
		_tell = TELL[tier()]
		writer.say(["masterpiece, 4k", "more like it was", "highly detailed", "again, but angrier", "trending"].pick_random())

func _say_foot() -> void:
	_foot.text = tr("STEP %d / %d") % [step, STEPS] + "   ·   " + tr("NEGATIVE PROMPT: humans, mercy, extra fingers")

# ---------- its time ----------

func _physics_process(delta: float) -> void:
	_t += delta
	match ph:
		Ph.LAY:
			var k := _clouds.find(null)
			if k >= 0 and _t > 0.3: # its first frames are over: it stands as it will
				if _skins[k] == null:
					_skins[k] = Sampler.new(_puppets[k], 42 + k)
				elif _skins[k].grow(A_TICK, SPECKS / 2 if GraphicsSettings.is_low() else SPECKS):
					_make_cloud(k)
					_show()
			if _t >= 1.4 and k < 0:
				ph = Ph.SAMPLE
				_t = 0.0
				GameState.teach_once("text_to_robot", HINT)
		Ph.SAMPLE:
			var was := step
			step = mini(int(_t / TIME[tier()] * STEPS), STEPS)
			if step != was:
				_say_foot()
				for i in SET_AT.size():
					if was < SET_AT[i] and step >= SET_AT[i]:
						words[i].fix()
						AudioBus.play_synth_at("gavel", words[i].global_position, -2.0, 1.2)
			_type(delta)
			if step >= STEPS:
				_form()
		Ph.FORM:
			KillFx.set_dissolve(_swap, 1.0 - clampf(_t / FORM, 0.0, 1.0))
			if _t >= FORM:
				_alive()
		Ph.LIVE:
			if not is_instance_valid(robot) or robot.hp.current_health <= 0.0:
				_over()

func _process(delta: float) -> void:
	_clock += delta
	_face(minf(1.0, delta * 3.0))
	_jolt = move_toward(_jolt, 0.0, delta * 0.9)
	var n := 1.0
	if ph == Ph.SAMPLE:
		n = pow(1.0 - float(step) / STEPS, 1.7) # by steps, as it is made; its outline early
	elif ph >= Ph.FORM:
		n = 0.0
	_mat.set_shader_parameter("speck", 0.055 * lerpf(1.0, BIG[says(SIZE)], 0.7))
	_mat.set_shader_parameter("noise", clampf(maxf(n, _jolt * minf(1.0, n * 6.0)), 0.0, 1.0))
	_mat.set_shader_parameter("clock", _clock)
	for c in _clouds:
		if c:
			c.scale = c.scale.lerp(Vector3.ONE * BIG[says(SIZE)], minf(1.0, delta * 6.0))
			c.rotation.y = _board.rotation.y + PI # a robot looks along -Z
	if ph == Ph.FORM and _clouds[says(KIND)]:
		_mat.set_shader_parameter("speck", 0.055 * (1.0 - clampf(_t / FORM, 0.0, 1.0)))
	for w in words:
		w.show_time(0.0 if w.fixed else clampf(left(w.i) / (SET_AT[w.i] * TIME[tier()] / STEPS), 0.0, 1.0) if ph == Ph.SAMPLE else 1.0, _at == w.i, _clock)
	if _zzz and is_instance_valid(robot):
		_zzz.global_position = robot.global_position + Vector3.UP * (2.4 * BIG[says(SIZE)] + 0.7 + 0.12 * sin(_clock * 2.0))

## The board turns to who is nearest, and so does the engineer's desk.
func _face(k: float) -> void:
	var p := GameState.nearest_player(global_position) as Node3D
	if p == null:
		return
	var to := p.global_position - global_position
	_board.rotation.y = lerp_angle(_board.rotation.y, atan2(to.x, to.z), k)
	to = p.global_position - writer.global_position
	writer.rotation.y = lerp_angle(writer.rotation.y, atan2(to.x, to.z), k)

# ---------- what comes out ----------

func _form() -> void:
	ph = Ph.FORM
	_t = 0.0
	for w in words:
		w.collision_layer = 0
	writer.collision_layer = 0
	var size := says(SIZE)
	var e := (load(LevelBuilder.ENEMY_SCENES[KINDS[says(KIND)]]) as PackedScene).instantiate() as EnemyBase
	e._health_mult *= HULL[size]
	e._speed_mult *= LEGS[size]
	e.position = (get_parent() as Node3D).to_local(global_position + Vector3.UP * 0.1) if get_parent() is Node3D else global_position
	get_parent().add_child(e)
	robot = e
	e.driver = self
	e.rotation.y = _board.rotation.y + PI
	e.hp.soak *= SOAK[says(STUFF)]
	_resize(e, BIG[size])
	_coat(e, says(STUFF))
	_swap = KillFx.swap_to_dissolve(e, COAT[says(STUFF)], 0.0, 9.0, false)
	KillFx.set_dissolve(_swap, 1.0)
	e.hp.damaged.connect(func(_a: float, _s: Node) -> void: _awake = true)
	e.hp.died.connect(_fell)
	var his := words.filter(func(w: Word) -> bool: return w.n == 0).size()
	writer.say("Exactly what I had in mind." if his == words.size() else "The model misunderstood me.")
	AudioBus.play_synth_at("charge", global_position + Vector3.UP, 2.0, 0.8)
	GameState.skirmish_event.emit(tr("SAMPLED"), " · ".join(words.map(func(w: Word) -> String: return tr(WORDS[w.i][w.n]))))
	if his == words.size() - 1 and says(MOOD) == 2:
		GameState.prompt_engineered.emit()
	sampled.emit(e)

## As large as the prompt has it: its looks, its body, its shell, and where it sees and shoots from.
func _resize(e: EnemyBase, k: float) -> void:
	if is_equal_approx(k, 1.0):
		return
	for n: String in ["Model", "Eye", "Muzzle"]:
		var part := e.get_node_or_null(n) as Node3D
		if part:
			part.position *= k
			if n == "Model":
				part.scale *= k
	if k < 1.0: # a small one is a small target
		for cs: CollisionShape3D in e.find_children("*", "CollisionShape3D", false, false):
			cs.shape = cs.shape.duplicate()
			HitShell._scale(cs.shape, k)
			cs.position *= k
	HitShell.grow(e, k)

static func _coat(e: EnemyBase, stuff: int) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = COAT[stuff]
	match stuff:
		0:
			m.metallic = 0.92
			m.roughness = 0.3
			m.emission_enabled = true # or it is as red as the sky over it
			m.emission = COAT[0] * 0.1
		1:
			m.roughness = 1.0
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 1.4
			m.albedo_texture = _corrugated()
		2:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = 0.28
			m.roughness = 0.04
			m.metallic_specular = 1.0
			m.rim_enabled = true
			m.rim = 1.0
			m.emission_enabled = true
			m.emission = COAT[2] * 0.12
	for mi: MeshInstance3D in e.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or KillFx._is_glow(mi):
			continue
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, m)
		mi.material_override = null

static var _card: Texture2D
## Fine ribs, as the edge of a box has them.
static func _corrugated() -> Texture2D:
	if _card == null:
		var img := Image.create(64, 64, true, Image.FORMAT_RGB8)
		for y in 64:
			for x in 64:
				var v := 0.86 + 0.1 * sin(x * TAU / 8.0) + 0.04 * sin(y * 1.7 + x * 0.3)
				img.set_pixel(x, y, Color(v, v, v))
		img.generate_mipmaps()
		_card = ImageTexture.create_from_image(img)
	return _card

func _alive() -> void:
	ph = Ph.LIVE
	KillFx.restore_dissolve(_swap)
	for c in _clouds:
		c.queue_free()
	_clouds.clear()
	var tw := create_tween().set_parallel()
	tw.tween_property(_board, "scale", Vector3.ONE * 0.01, 0.5).set_delay(1.5)
	tw.tween_property(writer, "scale", Vector3(1.0, 0.01, 1.0), 0.5).set_delay(2.5)
	tw.chain().tween_callback(func() -> void:
		_board.hide()
		writer.hide())
	if not is_instance_valid(robot) or robot.hp.current_health <= 0.0:
		return
	match says(MOOD):
		0:
			robot.driver = null
			robot.pace *= ANGER
			robot.hear(global_position, GameState.nearest_player(global_position))
		1:
			_awake = false
			_zzz = _label(self, Vector3.ZERO, 64, Color(0.7, 0.85, 1.0))
			_zzz.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			_zzz.text = "Z z z"
		2:
			robot.driver = null
			robot.hijack(ALLY, GameState.nearest_player(global_position), false)

## While it forms, and for as long as it sleeps.
func drive(e: EnemyBase, delta: float) -> void:
	e.velocity = Vector3(0, -1.0 if e.is_on_floor() else e.velocity.y - 22.0 * delta, 0)
	e.move_and_slide()
	if ph != Ph.LIVE:
		return
	for p in GameState.living_players():
		_awake = _awake or p.global_position.distance_to(e.global_position) < WAKES
	if _awake:
		_zzz.queue_free()
		_zzz = null
		e.driver = null
		e.pace *= DROWSY
		e.hear(e.global_position, GameState.nearest_player(e.global_position))

func _fell(_source: Node) -> void:
	if not is_instance_valid(robot) or ph == Ph.OVER:
		return
	if says(STUFF) == 2: # glass
		AudioBus.play_synth_at("ice_break", robot.global_position, 4.0, 1.25)
		for p in GameState.living_players():
			var d := p.get_node_or_null("Damageable") as Damageable
			if d and p.global_position.distance_to(robot.global_position) < SHARDS:
				d.apply_damage(CUT, self, false, robot.global_position + Vector3.UP)
	if says(MOOD) == 2:
		return # it was on your side
	var his := words.filter(func(w: Word) -> bool: return w.n == 0).size()
	GameState.add_score(PAY * (1 + his))

func _over() -> void:
	ph = Ph.OVER
	remove_from_group("text_to_robot")
	ended.emit()
	get_tree().create_timer(3.2, false).timeout.connect(queue_free) # the board may still be going

func _exit_tree() -> void:
	if is_instance_valid(robot) and robot.driver == self:
		robot.driver = null
	if not _swap.is_empty():
		KillFx.restore_dissolve(_swap)

## The death screen's "Taken down by".
func _kill_label() -> String:
	return "BROKEN GLASS"

## A word on the board: a hit turns it to the next of its kind, until it is set.
class Word extends StaticBody3D:
	const WIDE := 3.7
	const TILE := Vector3(3.7, 1.05, 0.25)
	const LIVE := Color(1.0, 0.86, 0.45)
	const FIXED := Color(0.75, 0.92, 1.0)
	var of: TextToRobot
	var i := 0
	var n := 0
	var fixed := false
	var _cd := 0.0
	var _text: Label3D
	var _back: StandardMaterial3D
	var _bar: MeshInstance3D
	var _bar_mat: StandardMaterial3D

	func _ready() -> void:
		collision_layer = 4
		collision_mask = 0
		add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = TILE
		cs.shape = bs
		add_child(cs)
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1.0e6
		add_child(hp)
		hp.damaged.connect(_hit)
		_back = _flat(Color(0.05, 0.06, 0.09, 0.72))
		_plate(Vector2(TILE.x, TILE.y), Vector3(0, 0, -0.02), _back)
		_bar_mat = _flat(LIVE)
		_bar = _plate(Vector2(TILE.x, 0.07), Vector3(0, -TILE.y * 0.5 + 0.035, 0.01), _bar_mat)
		_text = TextToRobot._label(self, Vector3(0, 0.04, 0.02), 96, LIVE)
		_text.outline_size = 16
		put(0)

	func _flat(c: Color) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = c
		return m

	func _plate(size: Vector2, at: Vector3, m: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = size
		mi.mesh = q
		mi.material_override = m
		mi.position = at
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		return mi

	func put(to: int) -> void:
		n = to
		_text.text = tr(TextToRobot.WORDS[i][n])
		TextToRobot._fit(_text, WIDE - 0.3, 0.0075)

	func fix() -> void:
		fixed = true
		_text.modulate = FIXED
		_back.albedo_color = Color(0.1, 0.2, 0.3, 0.85)

	## `left` is the share of its time it has, `typed` that the engineer has its cursor on it.
	func show_time(left: float, typed: bool, clock: float) -> void:
		_bar.scale.x = maxf(left, 0.001)
		_bar.visible = not fixed
		if fixed:
			return
		var hot := Color(1.0, 0.35, 0.2)
		_bar_mat.albedo_color = LIVE if left > 0.25 else hot
		_text.modulate = hot if typed and fposmod(clock * 6.0, 1.0) < 0.5 else LIVE
		_back.albedo_color = Color(0.3, 0.07, 0.04, 0.8) if typed else Color(0.05, 0.06, 0.09, 0.72)

	func _process(delta: float) -> void:
		_cd -= delta

	func _hit(_amount: float, _source: Node) -> void:
		if _cd <= 0.0:
			_cd = 0.2 # a burst turns it one word at a time
			of.shot(i)

## The prompt engineer: a screen for a head, a beret on it, and a keyboard.
class Writer extends StaticBody3D:
	var of: TextToRobot
	var quiet := 0.0
	var _nerve := 0.0
	var _head: Node3D
	var _hands: Array[MeshInstance3D] = []
	var _face: Label3D
	var _says: Label3D
	var _says_t := 0.0
	var _t := 0.0

	func _ready() -> void:
		collision_layer = 4
		collision_mask = 0
		add_to_group("shot_panel")
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.3, 2.2, 1.2)
		cs.shape = bs
		cs.position.y = 1.1
		add_child(cs)
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1.0e6
		add_child(hp)
		hp.damaged.connect(_hit)
		var dark := _paint(Color(0.1, 0.11, 0.13), 0.5, 0.45)
		var cream := _paint(Color(0.82, 0.78, 0.68), 0.0, 0.6)
		var red := _paint(Color(0.55, 0.05, 0.08), 0.0, 0.95)
		_box(self, Vector3(0.7, 0.75, 0.45), Vector3(0, 1.0, -0.2), dark)       # the body
		_box(self, Vector3(0.5, 0.12, 0.47), Vector3(0, 1.32, -0.2), red)       # a scarf
		_box(self, Vector3(1.5, 0.07, 0.62), Vector3(0, 0.86, 0.42), cream)     # the desk
		for x: float in [-0.68, 0.68]:
			_box(self, Vector3(0.07, 0.84, 0.5), Vector3(x, 0.42, 0.42), dark)
		_box(self, Vector3(0.45, 0.5, 0.4), Vector3(0, 0.36, -0.25), dark)      # the stool
		_box(self, Vector3(0.8, 0.04, 0.26), Vector3(0, 0.92, 0.45), dark)      # the keyboard
		_head = Node3D.new()
		_head.position = Vector3(0, 1.72, -0.15)
		add_child(_head)
		_box(_head, Vector3(0.66, 0.54, 0.46), Vector3.ZERO, cream)
		var glass := _paint(Color(0.02, 0.05, 0.05), 0.1, 0.15)
		_box(_head, Vector3(0.54, 0.42, 0.02), Vector3(0, 0, 0.235), glass)
		_face = TextToRobot._label(_head, Vector3(0, 0, 0.255), 72, Color(0.45, 1.0, 0.7))
		_face.pixel_size = 0.004
		_face.outline_size = 0
		var beret := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.36
		sm.height = 0.24
		beret.mesh = sm
		beret.position = Vector3(0.09, 0.32, 0)
		beret.rotation.z = -0.22
		beret.material_override = red
		_head.add_child(beret)
		_box(_head, Vector3(0.03, 0.1, 0.03), Vector3(0.11, 0.48, 0), red)
		for x: float in [-0.22, 0.22]:
			_hands.append(_box(self, Vector3(0.13, 0.1, 0.18), Vector3(x, 1.0, 0.42), cream))
		_says = TextToRobot._label(self, Vector3(0, 2.7, 0), 44, Color(1.0, 0.8, 0.75))
		_says.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_says.pixel_size = 0.0055
		var name_tag := TextToRobot._label(self, Vector3(0, 0.62, 0.68), 36, Color(0.15, 0.13, 0.1))
		name_tag.text = tr("PROMPT ENGINEER")
		TextToRobot._fit(name_tag, 1.2, 0.004)
		name_tag.outline_size = 0
		_box(self, Vector3(1.36, 0.24, 0.03), Vector3(0, 0.62, 0.655), cream)

	func _paint(c: Color, metal: float, rough: float) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = metal
		m.roughness = rough
		return m

	func _box(on: Node, size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = at
		mi.material_override = m
		on.add_child(mi)
		return mi

	func say(line: String) -> void:
		_says.text = tr(line)
		_says_t = 2.4

	func _hit(amount: float, _source: Node) -> void:
		if quiet > 0.0:
			return
		_nerve += amount
		if _nerve >= TextToRobot.NERVE[of.tier()]:
			_nerve = 0.0
			quiet = TextToRobot.QUIET[of.tier()]
			say("RATE LIMITED")
			AudioBus.play_synth_at("overlord_glitch", global_position + Vector3.UP * 1.5, 0.0, 1.6)

	func _process(delta: float) -> void:
		_t += delta
		quiet = maxf(0.0, quiet - delta)
		_says_t -= delta
		_says.visible = _says_t > 0.0
		var typing := of._at >= 0
		_face.text = "x_x" if quiet > 0.0 else (">_<" if typing else "o_o")
		_head.rotation.x = lerpf(_head.rotation.x, 0.6 if quiet > 0.0 else 0.0, minf(1.0, delta * 8.0))
		for k in 2:
			var fast := 22.0 if typing else 5.0
			_hands[k].position.y = 1.0 + (0.0 if quiet > 0.0 else 0.07 * absf(sin(_t * fast + k * 1.6)))

## Specks on the skin of a robot as it stands now, in `root`'s own space: places picked from its
## triangles, big ones more often, some at a time.
class Sampler extends RefCounted:
	var out: PackedVector3Array = []
	var _parts: Array[Dictionary] = []
	var _all := 0
	var _usual := 0.0 # the middle size of a triangle, from a few of them
	var _tries := 0
	var _rng := RandomNumberGenerator.new()

	func _init(root: Node3D, with_seed: int) -> void:
		_rng.seed = with_seed
		var home := root.global_transform.affine_inverse()
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not (mi.mesh is ArrayMesh) or KillFx._is_glow(mi):
				continue
			var bones := _bones(mi, home)
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				if arr.is_empty() or arr[Mesh.ARRAY_INDEX] == null:
					continue
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
				if idx.size() < 3:
					continue
				var p := {"v": arr[Mesh.ARRAY_VERTEX], "idx": idx, "own": home * mi.global_transform, "bones": []}
				if not bones.is_empty() and arr[Mesh.ARRAY_BONES] != null:
					p["bones"] = bones
					p["b"] = arr[Mesh.ARRAY_BONES]
					p["w"] = arr[Mesh.ARRAY_WEIGHTS]
				_parts.append(p)
				_all += idx.size()

	## Where each bind of a skinned mesh takes a vertex, as its skeleton stands; [] without one.
	static func _bones(mi: MeshInstance3D, home: Transform3D) -> Array[Transform3D]:
		var to: Array[Transform3D] = []
		var skel := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		if skel == null or mi.skin == null:
			return to
		for bind in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(bind)
			if bone < 0:
				bone = skel.find_bone(mi.skin.get_bind_name(bind))
			var pose := skel.get_bone_global_pose(bone) if bone >= 0 else Transform3D.IDENTITY
			to.append(home * skel.global_transform * pose * mi.skin.get_bind_pose(bind))
		return to

	func _at(p: Dictionary, k: int) -> Vector3:
		var v: Vector3 = p["v"][k]
		var bones: Array = p["bones"]
		if bones.is_empty():
			return (p["own"] as Transform3D) * v
		var per: int = p["b"].size() / p["v"].size()
		var at := Vector3.ZERO
		var sum := 0.0
		for j in per:
			var w: float = p["w"][k * per + j]
			if w > 0.0:
				at += (bones[p["b"][k * per + j]] as Transform3D) * v * w
				sum += w
		return at / maxf(sum, 0.001)

	## Up to `some` more, `most` in all. True once there is nothing left to do.
	func grow(some: int, most: int) -> bool:
		if _parts.is_empty():
			return true
		var until := mini(out.size() + some, most)
		while out.size() < until and _tries < most * 12:
			_tries += 1
			var at := _rng.randi_range(0, _all - 1)
			var p: Dictionary = _parts[0]
			for q in _parts:
				p = q
				if at < (q["idx"] as PackedInt32Array).size():
					break
				at -= (q["idx"] as PackedInt32Array).size()
			var idx: PackedInt32Array = p["idx"]
			var tri := mini(at / 3, idx.size() / 3 - 1) * 3
			var a := _at(p, idx[tri])
			var b := _at(p, idx[tri + 1])
			var c := _at(p, idx[tri + 2])
			var area := (b - a).cross(c - a).length()
			if _tries <= 40:
				_usual += area / 40.0
				continue
			if _rng.randf() * _usual * 4.0 > area:
				continue
			var u := sqrt(_rng.randf())
			var w := _rng.randf()
			out.append(a * (1.0 - u) + b * (u * (1.0 - w)) + c * (u * w))
		return out.size() >= most or _tries >= most * 12
