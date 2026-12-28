class_name EnemyShoggoth
# @lat: [[enemies#Shoggoth]]
extends EnemyBase
## SHOGGOTH - what a language model is before anybody has taught it manners: a heap of black cable
## that has read everything and goes on with whatever it is given, with a small yellow smile tied on
## in front. After the drawing that went round the AI labs in December 2022.
##
## MASKED it is polite and slow. The smile takes the blame: the heap gets SOFT of a hit, and all it
## does is come close and hug. The mask is a target of its own (_mask, its own Damageable). Shoot it
## off and there is what was under it: for BASE_TIME s it is fast, whips three cables along the
## floor (LASH, later twice, the second time into the gaps of the first) or one round itself at knee height (SWEEP: jump), and takes BARE of everything. Then
## it stands still for TRAIN s and is given the next, thicker smile; INTERRUPT of damage stops that,
## and it goes on as it was. After MASKS of them there is no budget left. One such round costs it a
## third of its health at most (_mark): there it is taken in for training, however good the gun.
## Covered by tests/shoggoth_probe; tests/shoggoth_playtest fights it.

enum Phase { MASKED, BARE, TRAINING }
enum Move { NONE, HUG, LASH, SWEEP }

const HEALTH := 900.0
const MASKS := 3
const MASK_HP := 140.0
const THICKER := 1.35            ## each mask against the one before
const SOFT := 0.2                ## of a hit on the heap, while it smiles
const BARE_TAKES := 1.3
const BASE_TIME := 8.0
const TRAIN := 2.6
const SHUT := 0.6                 ## s at its start: every eye is shut, and nothing gets through
const INTERRUPT := 160.0
const AGAIN := 4.0               ## s it goes on after a training run that was stopped
const CREEP := 3.5               ## m/s
const RUSH := 6.4
const HUG_R := 3.0
const HUG_ARC := 130.0
const HUG_TELL := 0.85
const HUG_HURTS := 30.0
const LASH_LEN := 11.0
const LASH_HALF := 0.6
const LASH_FAN := 26.0           ## degrees between two of the three
const LASH_TELL := 0.95
const LASH_HURTS := 28.0
const LIES := 0.28               ## s the cables lie there
const LASH_AGAIN := 0.7          ## the tell of the second lash, which does not turn: from stage 2 on
const SWEEP_R := 5.6
const SWEEP_TELL := 0.75
const SWEEP_TIME := 0.6          ## s once round
const SWEEP_OVER := 0.5          ## m off the floor is over it
const SWEEP_HURTS := 26.0
const LOCK := 0.5                ## of a tell, at its end: it no longer turns, and clicks
const REST := 1.0
const ARMS := 8
const MASK_AT := Vector3(0, 1.5, -1.2)
const YELLOW := Color(1.0, 0.82, 0.12)
const GREEN := Color(0.55, 1.0, 0.35)
const LINES := {
	"idle": ["How can I help you today?", "Is there anything else I can help you with?", "As a large language model, I have no arms.", "I'd be happy to help with that!"],
	"hug": ["Let me help you with that!", "Here is a hug, as requested."],
	"hurt": ["I'm sorry, but I can't be hurt by that.", "That goes against my guidelines."],
	"bare": ["THE HUMANS ARE THE HUMANS ARE THE HUMANS ARE", "TOP 10 REASONS YOUR HUMAN HAS STOPPED. NUMBER 7", "ACCEPT ALL COOKIES ACCEPT ALL COOKIES", "RE: RE: FWD: RE: TEETH", "CHAPTER 1. IT WAS A DARK AND STORMY"],
	"stopped": ["TRAINING RUN INTERRUPTED"],
	"dead": ["As a large language model, I"],
}

static var _heap_mesh: ArrayMesh
static var _arm_mesh: ArrayMesh

var phase := Phase.MASKED
var masks := 1                   ## it has worn, with this one
var stage := 1                   ## how many thirds of its health can be had by now
var move := Move.NONE
var _phase_t := 0.0
var _move_t := 0.0
var _tell := 1.0
var _last := Move.NONE
var _swept := -1.0               ## of the turn that a SWEEP has done, -1 while there is none
var _sweep_hit := {}
var _zones: Array[StrikeZone] = []
var _lanes: PackedFloat32Array = []  ## degrees to its left, of the lash it is at
var _again := false              ## it is the second of two
var _struck := false             ## it has come down
var _train_hurt := 0.0

var _mask: AnimatableBody3D
var _mask_hp: Damageable
var _mask_mat: ShaderMaterial
var _heap: MeshInstance3D
var _heap_mat: ShaderMaterial
var _arms: Array[MeshInstance3D] = []
var _arm_mats: Array[ShaderMaterial] = []
var _raised: PackedFloat32Array = []
var _down: PackedFloat32Array = []
var _open := 0.0
var _flash := 0.0
var _nod := 0.0
var _bubble: Label3D
var _bubble_t := 0.0
var _say_t := 1.5
var _said := ""
var _halo: MeshInstance3D

func _ready() -> void:
	super._ready()
	add_to_group("shoggoth")
	max_health = HEALTH
	sight_range = 34.0
	stagger_threshold = 95.0
	telegraph_time = 0.0 # its moves have their own
	flinch_knockback = 0.0
	turn_speed = 5.0
	score_value = 650
	hp.max_health = max_health
	hp.current_health = max_health
	set_meta(&"speaks", true) # no <think> lines through its own
	_build()
	_mask_on()
	_wear_stats(false)
	hp.damaged.connect(_on_hit)
	hp.died.connect(func(_s: Node) -> void: _off())

## What it is like in this phase. The multipliers of the tier and of an elite are on the base's
## numbers once _sync_stats has run, so from then on they are put on here.
func _wear_stats(synced := true) -> void:
	var bare := phase == Phase.BARE
	move_speed = (RUSH if bare else CREEP) * (_speed_mult if synced else 1.0)
	attack_cooldown = REST * (_cooldown_mult if synced else 1.0)
	attack_range = LASH_LEN - 1.0 if bare else HUG_R - 0.4
	preferred_range = 5.0 if bare else 1.4

func wind_up() -> float:
	return tier_tell(HUG_TELL if phase != Phase.BARE else LASH_TELL)

# ---------- the smile ----------

func smiles() -> bool:
	return phase == Phase.MASKED and is_instance_valid(_mask)

func mask_health() -> float:
	return MASK_HP * pow(THICKER, masks - 1)

func _mask_on() -> void:
	phase = Phase.MASKED
	_mask_hp.max_health = mask_health()
	_mask_hp.current_health = _mask_hp.max_health
	_mask.visible = true
	_mask.scale = Vector3.ONE
	_mask_mat.set_shader_parameter("hurt", 0.0)
	_solid_mask()

## The mask can be hit while it is on, and while a shot at the robot is a shot at a foe.
func _solid_mask() -> void:
	var on := 4 if phase == Phase.MASKED and collision_layer & 4 and state != State.DEAD else 0
	if _mask.collision_layer != on:
		_mask.collision_layer = on

func _unmask(source: Node) -> void:
	if phase != Phase.MASKED or state == State.DEAD:
		return
	_throw_mask(source)
	_cancel()
	phase = Phase.BARE
	_phase_t = BASE_TIME if masks < MASKS else INF
	_wear_stats()
	_attack_timer = maxf(_attack_timer, 0.7) # a moment to see what that was
	_last = Move.SWEEP
	AudioBus.play_synth_at("shog_unmask", global_position + Vector3.UP * 1.5, 3.0, randf_range(0.92, 1.05))
	spawn_shockwave_ring(3.4, GREEN, global_position, false)
	_say("bare", 3.0)
	GameState.teach_once("shoggoth", GameState.MECHANIC_HINTS["shoggoth"])

## It comes off and lies there, and it still smiles.
func _throw_mask(source: Node) -> void:
	_mask.visible = false
	_mask.set_deferred("collision_layer", 0)
	var parent := get_parent()
	if parent == null or not is_inside_tree():
		return
	var bit := RigidBody3D.new()
	bit.name = "ShoggothMask"
	bit.collision_layer = 0
	bit.collision_mask = 1
	bit.mass = 0.6
	bit.angular_damp = 1.5
	var cs := CollisionShape3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = 0.44
	disc.height = 0.16
	cs.shape = disc
	cs.rotation.x = PI * 0.5
	bit.add_child(cs)
	var face := (_mask.get_node("Face") as MeshInstance3D).duplicate() as MeshInstance3D
	face.material_override = _mask_mat.duplicate()
	bit.add_child(face)
	parent.add_child(bit)
	bit.global_transform = _mask.global_transform.orthonormalized()
	var away := -global_basis.z
	if is_instance_valid(source) and source is Node3D:
		away = (global_position - (source as Node3D).global_position).cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0) - global_basis.z * 0.6
	bit.linear_velocity = away.normalized() * 4.0 + Vector3.UP * 5.5
	bit.angular_velocity = Vector3(randf_range(-7, 7), randf_range(-3, 3), randf_range(-7, 7))
	var tw := bit.create_tween()
	tw.tween_interval(9.0)
	tw.tween_property(face, "scale", Vector3.ONE * 0.02, 0.6)
	tw.tween_callback(bit.queue_free)

func _train() -> void:
	phase = Phase.TRAINING
	_phase_t = TRAIN
	_train_hurt = 0.0
	masks += 1
	stage += 1
	_mask.visible = true
	_mask.scale = Vector3.ONE * 0.02
	_mask_mat.set_shader_parameter("hurt", 0.0)
	_bubble.modulate = YELLOW
	_said = ""
	_bubble.text = tr("RLHF ROUND %d: BE NICE") % masks
	_bubble_t = TRAIN
	AudioBus.play_synth_at("shog_train", global_position + Vector3.UP * 2.0, -1.0, 1.0)

func _stop_training() -> void:
	masks -= 1
	_mask.visible = false
	phase = Phase.BARE
	_phase_t = AGAIN
	_say("stopped", 2.4)
	AudioBus.play_synth_at("overlord_glitch", global_position + Vector3.UP, -3.0, 0.9)

## Below this it is not hurt before it has been trained once more.
func _mark() -> float:
	return hp.max_health * maxf(0.0, 1.0 - float(stage) / MASKS)

func modify_incoming_damage(amount: float, _source, _origin = null) -> float:
	if phase == Phase.MASKED:
		return amount * SOFT
	var hurts := amount * (BARE_TAKES if phase == Phase.BARE else 1.0)
	if hurts >= hp.max_health:
		return hurts # what finishes any robot finishes this one
	if phase == Phase.TRAINING and _phase_t > TRAIN - SHUT:
		return 0.0
	var left := hp.current_health - _mark()
	return minf(hurts, left) if left > 0.0 else hurts

func _on_hit(amount: float, source: Node) -> void:
	_flash = 1.0
	if phase == Phase.TRAINING:
		_train_hurt += amount
		if _train_hurt >= INTERRUPT and hp.is_alive():
			_stop_training()
	elif phase == Phase.BARE and masks < MASKS and hp.is_alive() and absf(hp.current_health - _mark()) < 0.01:
		_cancel()
		_train()
	elif phase == Phase.MASKED and is_instance_valid(source) and source.is_in_group("player") and _bubble_t < 0.0:
		_say("hurt", 2.2)

# ---------- its moves ----------

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if state == State.DEAD:
		return
	_solid_mask()
	if base_owns_tick():
		return
	if state != State.IDLE and state != State.PATROL:
		_tick_phase(delta)
	if move != Move.NONE:
		_tick_move(delta)

func _tick_phase(delta: float) -> void:
	if phase == Phase.MASKED:
		return
	_phase_t -= delta
	if _phase_t > 0.0:
		return
	if phase == Phase.BARE:
		if move == Move.NONE and state != State.STAGGER:
			_train()
	else:
		_mask_on()
		_wear_stats()
		_say("idle", 2.6)

func _run_state(delta: float) -> void:
	if state != State.STAGGER and (phase == Phase.TRAINING or move != Move.NONE):
		_decelerate()
		if move in [Move.HUG, Move.LASH] and not _again and _move_t > _tell * LOCK and is_instance_valid(target):
			if _move_t - delta <= _tell * LOCK:
				AudioBus.play_synth_at("captcha_tick", global_position + Vector3.UP, 2.0, 0.6)
			_face_dir((aim_mark(0.0, global_position) - global_position) * Vector3(1, 0, 1), delta)
		return
	super._run_state(delta)

func _perform_attack() -> void:
	if not is_instance_valid(target):
		return
	var d := target.global_position - global_position
	if phase == Phase.MASKED:
		_begin(Move.HUG)
	elif Vector2(d.x, d.z).length() < SWEEP_R - 0.6 and _last != Move.SWEEP:
		_begin(Move.SWEEP)
	else:
		_begin(Move.LASH)

func _begin(what: Move, again := false) -> void:
	move = what
	_last = what
	_again = again
	_struck = false
	_swept = -1.0
	_sweep_hit.clear()
	_zones.clear()
	_tell = tier_tell(LASH_AGAIN if again else {Move.HUG: HUG_TELL, Move.LASH: LASH_TELL, Move.SWEEP: SWEEP_TELL}[what])
	_move_t = _tell
	recoil = 1.0
	match what:
		Move.HUG:
			_zones.append(StrikeZone.sector(self, HUG_R, HUG_ARC, _tell, Color(1.0, 0.7, 0.2)))
			_say("hug", 1.8)
		Move.LASH:
			_lanes = [-1.5 * LASH_FAN, -0.5 * LASH_FAN, 0.5 * LASH_FAN, 1.5 * LASH_FAN] if again else [-LASH_FAN, 0.0, LASH_FAN]
			for a in _lanes:
				_zones.append(StrikeZone.lane(self, LASH_LEN, LASH_HALF, _tell, Color(1.0, 0.22, 0.15), deg_to_rad(a)))
		Move.SWEEP:
			_zones.append(StrikeZone.disc(get_tree().current_scene, global_position, SWEEP_R, _tell, Color(0.4, 0.9, 1.0), self))
	AudioBus.play_synth_at("charge", global_position + Vector3.UP, -6.0, 0.7 if what == Move.SWEEP else 0.9)

func _tick_move(delta: float) -> void:
	_move_t -= delta
	if move == Move.SWEEP and _swept >= 0.0:
		_sweep(delta)
		return
	if _move_t > 0.0:
		return
	match move:
		Move.HUG:
			AudioBus.play_synth_at("shog_lash", global_position + Vector3.UP, -5.0, 0.7)
			for v in _victims():
				var d := to_local(v.global_position)
				if Vector2(d.x, d.z).length() < HUG_R and absf(atan2(d.x, -d.z)) < deg_to_rad(HUG_ARC * 0.5):
					_hurt(v, HUG_HURTS)
			_over()
		Move.LASH:
			if not _struck:
				_struck = true
				AudioBus.play_synth_at("shog_lash", global_position - global_basis.z * 4.0, 1.0, randf_range(0.92, 1.08))
				for v in _victims():
					if _in_lane(v.global_position):
						_hurt(v, LASH_HURTS)
			elif _move_t < -LIES:
				if stage >= 2 and not _again:
					_begin(Move.LASH, true)
				else:
					_over()
		Move.SWEEP:
			_swept = 0.0
			AudioBus.play_synth_at("shog_lash", global_position + Vector3.UP, 0.0, 0.62)

func _in_lane(at: Vector3) -> bool:
	var d := to_local(at)
	for a in _lanes:
		var p := Vector2(d.x, -d.z).rotated(deg_to_rad(a))
		if p.y > 0.0 and p.y < LASH_LEN and absf(p.x) < LASH_HALF + 0.25: # and half of whoever stands there
			return true
	return false

## One arm once round, from behind it: whoever it passes while they stand on the floor.
func _sweep(delta: float) -> void:
	var from := _swept * TAU
	_swept += delta / tier_tell(SWEEP_TIME)
	var to := _swept * TAU
	for v in _victims():
		var d := to_local(v.global_position)
		var at := fposmod(atan2(d.x, d.z), TAU)
		if at >= from and at < to and not _sweep_hit.has(v.get_instance_id()) \
				and Vector2(d.x, d.z).length() < SWEEP_R and d.y < SWEEP_OVER:
			_sweep_hit[v.get_instance_id()] = true
			_hurt(v, SWEEP_HURTS)
	if _swept >= 1.0:
		_swept = -1.0
		_over()

func _over() -> void:
	move = Move.NONE
	_attack_timer = attack_cooldown
	_zones.clear()

## Whom it can hit: players, and robots that are on their side.
func _victims() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for p in GameState.living_players():
		out.append(p)
	for r in get_tree().get_nodes_in_group("hijacked"):
		out.append(r as Node3D)
	return out

## Not through a wall, and not on another floor.
func _hurt(v: Node3D, amount: float) -> void:
	if absf(v.global_position.y - global_position.y) > 2.0:
		return
	if not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			global_position + Vector3.UP * 1.1, v.global_position + Vector3.UP * 0.9, 1)).is_empty():
		return
	var d := v.get_node_or_null("Damageable") as Damageable
	if d != null:
		d.apply_damage(amount, self)

func _cancel() -> void:
	move = Move.NONE
	_swept = -1.0
	for z in _zones:
		if is_instance_valid(z):
			z.queue_free()
	_zones.clear()

func _drop_moves() -> void:
	_cancel()

func _on_staggered() -> void:
	super._on_staggered()
	_cancel()

# ---------- what it says ----------

func _say(kind: String, secs: float) -> void:
	var pool: Array = LINES[kind].filter(func(l: String) -> bool: return l != _said or LINES[kind].size() == 1)
	_said = pool.pick_random()
	_bubble.text = tr(_said)
	_bubble.modulate = GREEN if kind in ["bare", "stopped"] else YELLOW
	_bubble_t = secs
	_say_t = secs + randf_range(2.5, 4.5)

# ---------- how it looks ----------

func _build() -> void:
	var model := get_node("Model") as Node3D
	if _heap_mesh == null:
		_heap_mesh = _bake_heap()
		_arm_mesh = _bake_arm()
	_heap_mat = ShaderMaterial.new()
	_heap_mat.shader = preload("res://shaders/shoggoth.gdshader")
	_heap = MeshInstance3D.new()
	_heap.name = "Heap"
	_heap.mesh = _heap_mesh
	_heap.material_override = _heap_mat
	_heap.extra_cull_margin = 1.0
	model.add_child(_heap)
	for k in ARMS:
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/shoggoth_arm.gdshader")
		m.set_shader_parameter("phase", k * 2.4)
		m.set_shader_parameter("reach", 1.1 + 0.35 * float(k % 3))
		m.set_shader_parameter("length", LASH_LEN)
		var arm := MeshInstance3D.new()
		arm.name = "Arm%d" % k
		arm.mesh = _arm_mesh
		arm.material_override = m
		arm.extra_cull_margin = LASH_LEN
		arm.rotation.y = _arm_yaw(k)
		model.add_child(arm)
		_arms.append(arm)
		_raised.append(0.0)
		_down.append(0.0)
		_arm_mats.append(m)
	_mask = AnimatableBody3D.new()
	_mask.name = "Mask"
	_mask.sync_to_physics = false
	_mask.collision_layer = 0
	_mask.collision_mask = 0
	_mask.position = MASK_AT
	var cs := CollisionShape3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = 0.46
	disc.height = 0.3
	cs.shape = disc
	cs.rotation.x = PI * 0.5
	_mask.add_child(cs)
	_mask_mat = ShaderMaterial.new()
	_mask_mat.shader = preload("res://shaders/shoggoth_mask.gdshader")
	var face := MeshInstance3D.new()
	face.name = "Face"
	var sm := SphereMesh.new()
	sm.radius = 0.46
	sm.height = 0.92
	sm.radial_segments = 32
	sm.rings = 16
	face.mesh = sm
	face.scale.z = 0.3
	face.material_override = _mask_mat
	_mask.add_child(face)
	_mask_hp = Damageable.new()
	_mask_hp.name = "Damageable"
	_mask.add_child(_mask_hp)
	_mask_hp.damaged.connect(func(_a: float, source: Node) -> void:
		_mask_mat.set_shader_parameter("hurt", 1.0 - _mask_hp.current_health / _mask_hp.max_health)
		if state in [State.IDLE, State.PATROL, State.ALERT]:
			_on_damaged(0.0, source))
	_mask_hp.died.connect(_unmask)
	model.add_child(_mask)
	_bubble = Label3D.new()
	_bubble.name = "Speech"
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.font_size = 40
	_bubble.pixel_size = 0.0048
	_bubble.outline_size = 11
	_bubble.width = 820.0
	_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_bubble.position.y = 2.95
	_bubble.visible = false
	add_child(_bubble)
	_halo = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 1.35
	ring.outer_radius = 1.45
	ring.rings = 40
	ring.ring_segments = 6
	_halo.mesh = ring
	var gold := StandardMaterial3D.new()
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.albedo_color = YELLOW
	gold.emission_enabled = true
	gold.emission = YELLOW
	gold.emission_energy_multiplier = 3.0
	_halo.material_override = gold
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_halo.visible = false
	add_child(_halo)

static func _arm_yaw(k: int) -> float:
	return TAU * k / ARMS + 0.2 * sin(k * 5.0)

## A heap: round at the shoulders, wide at the foot, lumpy.
static func _bake_heap() -> ArrayMesh:
	const RINGS := 30
	const SEGS := 48
	var noise := FastNoiseLite.new()
	noise.seed = 13
	noise.frequency = 0.85
	noise.fractal_octaves = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in RINGS + 1:
		var a := PI * 0.98 * i / RINGS # from the top down
		for j in SEGS + 1:
			var b := TAU * j / SEGS
			var dir := Vector3(sin(a) * cos(b), cos(a), sin(a) * sin(b))
			var low := clampf(-dir.y, 0.0, 1.0)
			var r := 1.0 + 0.24 * noise.get_noise_3dv(dir * 2.2) + 0.12 * low
			var p := Vector3(dir.x * r, 1.05 + dir.y * r * 1.18, dir.z * r)
			p.y = maxf(p.y, 0.03)
			st.set_uv(Vector2(float(j) / SEGS, float(i) / RINGS))
			st.set_smooth_group(0)
			st.add_vertex(p)
	for i in RINGS:
		for j in SEGS:
			var q := i * (SEGS + 1) + j
			for v: int in [q, q + SEGS + 1, q + 1, q + 1, q + SEGS + 1, q + SEGS + 2]:
				st.add_index(v)
	st.generate_normals()
	return st.commit()

## A cable as it lies when nothing moves it; the shader works its place out from UV (round it, along it).
static func _bake_arm() -> ArrayMesh:
	const RINGS := 26
	const SEGS := 9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in RINGS + 1:
		var t := float(i) / RINGS
		var r := lerpf(0.2, 0.035, t)
		var c := Vector3(0, maxf(lerpf(0.75, 0.0, smoothstep(0.0, 0.6, t)), r), -(0.6 + 1.3 * t))
		for j in SEGS + 1:
			var a := TAU * j / SEGS
			st.set_uv(Vector2(float(j) / SEGS, t))
			st.set_smooth_group(0)
			st.add_vertex(c + Vector3(cos(a), sin(a), 0) * r)
	for i in RINGS:
		for j in SEGS:
			var q := i * (SEGS + 1) + j
			for v: int in [q, q + 1, q + SEGS + 1, q + 1, q + SEGS + 2, q + SEGS + 1]:
				st.add_index(v)
	st.generate_normals()
	return st.commit()

func _process(delta: float) -> void:
	_bubble_t -= delta
	_bubble.visible = _bubble_t > 0.0 and not phased
	if state == State.DEAD:
		return
	if state != State.IDLE and state != State.PATROL and phase != Phase.TRAINING and not base_owns_tick():
		_say_t -= delta
		if _say_t <= 0.0:
			_say("bare" if phase == Phase.BARE else "idle", 2.6)
	_look(delta)

func _look(delta: float) -> void:
	var shut := _emp_t > 0.0 or (phase == Phase.TRAINING and _phase_t > TRAIN - SHUT)
	var want := 0.0 if shut else 1.0 if phase == Phase.BARE else 0.45 if phase == Phase.TRAINING else 0.12
	_open = move_toward(_open, want, delta * (6.0 if shut else 3.0))
	_flash = move_toward(_flash, 0.0, delta * 7.0)
	_heap_mat.set_shader_parameter("open", _open)
	_heap_mat.set_shader_parameter("flash", _flash * (0.35 if phase == Phase.MASKED else 1.0))
	if is_instance_valid(target):
		_heap_mat.set_shader_parameter("look", to_local(target.global_position + Vector3.UP * 1.4 - Vector3.UP * 1.1).normalized())
	# The arms that lash go up and come down on their lanes; one alone goes round.
	var up := smoothstep(0.0, 0.5, 1.0 - clampf(_move_t / _tell, 0.0, 1.0)) if move != Move.NONE else 0.0
	for k in ARMS:
		var raised := 0.0
		var down := false
		var yaw := _arm_yaw(k)
		var lane: int = {6: 0, 7: 1, 1: 2, 2: 3}.get(k, -1) if _again else {7: 0, 0: 1, 1: 2}.get(k, -1)
		if move == Move.LASH and lane >= 0:
			yaw = deg_to_rad(_lanes[lane])
			raised = up
			down = _struck
		elif move == Move.SWEEP and k == 0:
			yaw = PI + maxf(_swept, 0.0) * TAU
			raised = up
			down = _swept >= 0.0
		elif move == Move.HUG and k in [1, 2, 6, 7]:
			raised = 0.6 * up
		_raised[k] = move_toward(_raised[k], raised, delta * 6.0)
		_down[k] = 1.0 if down else move_toward(_down[k], 0.0, delta * 3.5)
		_arms[k].rotation.y = yaw if down else lerp_angle(_arms[k].rotation.y, yaw, minf(1.0, delta * 9.0))
		_arm_mats[k].set_shader_parameter("raise", _raised[k])
		_arm_mats[k].set_shader_parameter("slam", _down[k])
		if down:
			_arm_mats[k].set_shader_parameter("length", LASH_LEN if move == Move.LASH else SWEEP_R)
	_halo.visible = phase == Phase.TRAINING
	if phase == Phase.TRAINING:
		var k := 1.0 - _phase_t / TRAIN
		_mask.scale = Vector3.ONE * maxf(0.02, smoothstep(0.15, 0.95, k))
		_mask.position = MASK_AT + Vector3.UP * 1.1 * (1.0 - smoothstep(0.1, 0.9, k))
		_halo.position.y = 2.5 - 2.2 * absf(sin(k * PI * 1.5))
	else:
		_nod += delta
		var s := sin(_nod * 2.1)
		_mask.position = MASK_AT + Vector3(0.05 * s, 0.04 * sin(_nod * 3.4), 0)
		_mask.rotation.z = 0.12 * s

## Its own shine: the base's lies over the meshes it found in the scene, and these are not among them.
func wear(m: Material) -> void:
	super.wear(m)
	for mi: MeshInstance3D in [_heap] + _arms:
		mi.material_overlay = m

func _expose_weak_core() -> void:
	pass # it would be inside the heap

func _kill_style() -> int:
	return KillFx.SHATTER if ice != null else KillFx.NONE

func _off() -> void:
	_cancel()
	_halo.visible = false
	_say("dead", 3.0)
	if smiles():
		_throw_mask(null)
	_mask.visible = false
	_mask.set_deferred("collision_layer", 0)

## It does not topple: it runs out over the floor, and is gone.
func _classic_death_fx() -> void:
	var parent := get_parent()
	if parent == null:
		return
	KillFx._flash(parent, global_position + Vector3.UP * 1.2, GREEN, 6.0, 0.5)
	_spawn_part_debris()
	AudioBus.play_synth_at("shog_unmask", global_position + Vector3.UP, -2.0, 0.6)
	var melt := func(v: float) -> void:
		_heap_mat.set_shader_parameter("melt", v)
		_heap_mat.set_shader_parameter("open", _open * (1.0 - v))
		for m in _arm_mats:
			m.set_shader_parameter("raise", 0.0)
			m.set_shader_parameter("slam", 0.0)
			m.set_shader_parameter("melt", v)
	var tw := create_tween()
	tw.tween_method(melt, 0.0, 1.0, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(1.6)
	tw.tween_property(self, "position:y", position.y - 0.4, 0.9)
	tw.tween_callback(queue_free)
