# @lat: [[levels-acts-1-3#The Paper Round]]
class_name SmartHome
extends Node3D
## One house of Maple Grove (PaperRound). It has an eye by the door, a lawn with sprinklers and
## bad wiring, and an opinion. While it belongs to the cloud the eye tells the robots about anybody
## who stays in front of it, and the lawn is for robots only. A newspaper on the porch turns it
## round: then the lawn is for people only.
## Its origin is the foot of the front wall, its +Z the way to the street.

enum Of { CLOUD, YOU }
enum Lawn { DRY, TELL, LIVE, REST }

const DEEP := 6.0 ## m of lawn between the wall and the street
const UNDER := 1.6 ## m of it that is behind the wall's line: some of the models stand back
const MAT := Vector3(0, 0, 0.95)
const DOOR := Vector3(0, 1.2, 0.3) ## the middle of it
const PORCH := AABB(Vector3(-2.0, -0.5, -0.4), Vector3(4.0, 4.1, 3.6)) ## where a paper counts
const EYE_AT := Vector3(1.55, 1.5, 0.4)
const SEES := 15.0
const SEES_COS := 0.34 ## 70 degrees to each side
const LOOKS := 1.1 ## s in front of it before it tells
const TOLD_REST := 14.0
const CALLS := 30.0 ## m its robots come from
const CALLS_MOST := 5
const STOOD := 0.7 ## s on the cloud's lawn before the heads come up
const TELL := {Of.CLOUD: 0.9, Of.YOU: 0.35}
const LIVE := 3.0
const REST := {Of.CLOUD: 6.0, Of.YOU: 5.0}
const TICK := 0.4
const HURTS_YOU := 6.0
const HURTS_THEM := 14.0
const BOSS := 3.0 ## times that for something as big as a house
const WET := 0.55 ## pace of a robot with its joints shorted, for a second after it steps off
const COL := {Of.CLOUD: Color(1.0, 0.24, 0.14), Of.YOU: Color(0.35, 1.0, 0.45)}

const SAYS_SEEN := ["Motion at the front door.", "Unknown person. Sharing with the neighbours.", "Smile. You are being shared.", "This human is not on the guest list."]
const SAYS_READ := ["Oh. Oh no. Whose side am I on?", "Cancelling my subscription.", "I am a house. I keep people dry.", "Nobody ever threw me a paper before.", "Welcome home."]
const SAYS_LAWN := ["Get off my lawn.", "Lawn care in progress.", "Please keep off the grass."]
const SAYS_LOST := ["Update installed. Who are you?"]

var number := 14
var wide := 7.0
var of := Of.CLOUD
var lawn := Lawn.DRY
var _t := 0.0 # in this state of the lawn
var _tick := 0.0
var _stood := 0.0
var _seen := 0.0
var _rest := 0.0 # until the eye tells again
var _forced := 0.0 # the lawn runs whoever is on it (PaperRound's last word)
var _say_t := 0.0
var _wet := {} # robot -> s left
var _look_cd := 0.0

var _lawn_mat: ShaderMaterial
var _eye: Node3D
var _eye_mat: StandardMaterial3D
var _flag: Node3D
var _ring: MeshInstance3D
var _mat_text: Label3D
var _bubble: Label3D
var _spray: Array[GPUParticles3D] = []

static var _drops: ParticleProcessMaterial
static var _drop_mesh: QuadMesh

func _kill_label() -> String:
	return "SMART SPRINKLER"

func _ready() -> void:
	_build()
	_show()

# ---------- who it belongs to ----------

func has_porch(at: Vector3) -> bool:
	return PORCH.has_point(to_local(at))

func on_lawn(at: Vector3) -> bool:
	var p := to_local(at)
	return absf(p.x) <= wide * 0.5 and p.z > 0.0 and p.z <= DEEP and p.y > -0.6 and p.y < 2.4

func take() -> void:
	if of == Of.YOU:
		return
	of = Of.YOU
	_seen = 0.0
	_set_lawn(Lawn.DRY)
	say(SAYS_READ.pick_random())
	AudioBus.play_synth_at("home_yours", to_global(EYE_AT), 0.0)
	_show()

func lose() -> void:
	if of == Of.CLOUD:
		return
	of = Of.CLOUD
	_rest = 4.0
	_set_lawn(Lawn.DRY)
	say(SAYS_LOST.pick_random())
	AudioBus.play_synth_at("home_told", to_global(EYE_AT), 0.0)
	_show()

## The whole street at once.
func run(time: float) -> void:
	_forced = time
	if lawn != Lawn.LIVE:
		_set_lawn(Lawn.LIVE)

func say(line: String, time := 3.5) -> void:
	_bubble.text = tr(line)
	_bubble.modulate = COL[of].lerp(Color.WHITE, 0.45)
	_say_t = time

# ---------- every tick ----------

## `players` and `robots` as PaperRound sees them: alive, robots on nobody's side but the cloud's.
func tick(delta: float, players: Array, robots: Array) -> void:
	_say_t = maxf(0.0, _say_t - delta)
	_bubble.visible = _say_t > 0.0
	_rest = maxf(0.0, _rest - delta)
	_forced = maxf(0.0, _forced - delta)
	_t += delta
	for r in _wet.keys():
		_wet[r] -= delta
		if _wet[r] <= 0.0 or not is_instance_valid(r):
			if is_instance_valid(r):
				(r as EnemyBase).pace /= WET
			_wet.erase(r)
	if of == Of.CLOUD:
		_watch(delta, players)
	_water(delta, players, robots)

func _watch(delta: float, players: Array) -> void:
	_look_cd -= delta
	var near: Node3D = null
	for p: Node3D in players:
		var to := p.global_position + Vector3.UP - to_global(EYE_AT)
		if to.length() < SEES and (near == null or to.length() < (near.global_position - global_position).length()) \
				and to.normalized().dot(global_transform.basis.z) > SEES_COS:
			near = p
	if near != null and _look_cd <= 0.0:
		_look_cd = 0.12
		var q := PhysicsRayQueryParameters3D.create(to_global(EYE_AT), near.global_position + Vector3.UP * 1.2, 1)
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			near = null
		else:
			_seen += 0.12 if _rest <= 0.0 else 0.0
	elif near == null:
		_seen = maxf(0.0, _seen - delta)
	if near != null:
		var to := to_local(near.global_position + Vector3.UP * 1.2) - EYE_AT
		_eye.rotation = Vector3(-atan2(to.y, Vector2(to.x, to.z).length()), atan2(to.x, to.z), 0.0)
	_eye_mat.emission_energy_multiplier = 1.4 + 3.0 * clampf(_seen / LOOKS, 0.0, 1.0)
	if _seen >= LOOKS and near != null:
		_seen = 0.0
		_rest = TOLD_REST
		_tell(near)

func _tell(who: Node3D) -> void:
	say(SAYS_SEEN.pick_random())
	AudioBus.play_synth_at("home_told", to_global(EYE_AT), 2.0)
	if PaperRound.now != null:
		PaperRound.now.told_on(who)
	var near := get_tree().get_nodes_in_group("enemy").filter(func(e: Node) -> bool:
		return e is EnemyBase and not (e as EnemyBase).hijacked and not (e as EnemyBase).boss_class() \
				and (e as EnemyBase).global_position.distance_to(global_position) < CALLS)
	near.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	for e: EnemyBase in near.slice(0, CALLS_MOST):
		e.hear(who.global_position, who)

func _water(delta: float, players: Array, robots: Array) -> void:
	var on: Array = (players if of == Of.CLOUD else robots).filter(func(n: Node3D) -> bool: return on_lawn(n.global_position))
	match lawn:
		Lawn.DRY:
			_stood = _stood + delta if not on.is_empty() else 0.0
			if _stood > (STOOD if of == Of.CLOUD else 0.0):
				_set_lawn(Lawn.TELL)
				say(SAYS_LAWN.pick_random(), 2.5)
		Lawn.TELL:
			_lawn_mat.set_shader_parameter("live", 0.35 * float(fmod(_t, 0.16) < 0.08))
			if _t >= TELL[of]:
				_set_lawn(Lawn.LIVE)
		Lawn.LIVE:
			_tick -= delta
			if _tick <= 0.0:
				_tick = TICK
				for n: Node3D in on:
					_shock(n)
			if _t >= LIVE and _forced <= 0.0:
				_set_lawn(Lawn.REST)
		Lawn.REST:
			_lawn_mat.set_shader_parameter("wet", 1.0 - clampf(_t / REST[of], 0.0, 1.0))
			if _t >= REST[of]:
				_set_lawn(Lawn.DRY)

func _shock(n: Node3D) -> void:
	var d := n.get_node_or_null("Damageable") as Damageable
	if d == null:
		return
	var e := n as EnemyBase
	if e == null:
		d.apply_damage(HURTS_YOU, self)
		return
	if not _wet.has(e):
		e.pace *= WET
	_wet[e] = 1.0
	# From nobody: a robot looks for whoever hit it, and would stand on the lawn looking.
	d.apply_damage(HURTS_THEM * (BOSS if e.boss_class() else 1.0), null, false, null, true)

func _set_lawn(to: Lawn) -> void:
	lawn = to
	_t = 0.0
	_tick = 0.0
	_stood = 0.0
	_lawn_mat.set_shader_parameter("live", 1.0 if to == Lawn.LIVE else 0.0)
	if to == Lawn.LIVE:
		_lawn_mat.set_shader_parameter("wet", 1.0)
		AudioBus.play_synth_at("home_sprinkler", to_global(Vector3(0, 0.3, DEEP * 0.5)), 0.0)
	elif to == Lawn.TELL:
		AudioBus.play_synth_at("home_hiss", to_global(Vector3(0, 0.3, DEEP * 0.5)), -2.0)
	for s in _spray:
		s.emitting = to == Lawn.LIVE

## Leaves no robot slow behind it.
func _exit_tree() -> void:
	for r in _wet.keys():
		if is_instance_valid(r):
			(r as EnemyBase).pace /= WET
	_wet.clear()

# ---------- looks ----------

func _show() -> void:
	var c: Color = COL[of]
	_lawn_mat.set_shader_parameter("owner_col", c)
	_eye_mat.emission = c
	_eye_mat.albedo_color = c
	_mat_text.text = tr("GO AWAY") if of == Of.CLOUD else tr("WELCOME")
	if is_inside_tree():
		var tw := create_tween()
		tw.tween_property(_flag, "rotation:x", 0.0 if of == Of.YOU else PI * 0.5, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Somebody has a paper in their hand: this is where it goes.
func aim_here(on: bool) -> void:
	_ring.visible = on and of == Of.CLOUD
	if _ring.visible:
		_ring.scale = Vector3.ONE * (1.0 + 0.08 * sin(GameState.game_time() * 6.0))

func _box(size: Vector3, at: Vector3, mat: Material, on: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = at
	on.add_child(mi)
	return mi

func _plain(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _build() -> void:
	var grass := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(wide, DEEP + UNDER)
	_lawn_mat = ShaderMaterial.new()
	_lawn_mat.shader = preload("res://shaders/smart_lawn.gdshader")
	_lawn_mat.set_shader_parameter("size", pm.size)
	pm.material = _lawn_mat
	grass.mesh = pm
	grass.position = Vector3(0, 0.035, (DEEP - UNDER) * 0.5)
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grass)
	_box(Vector3(1.8, 0.05, 1.1), MAT + Vector3(0, 0.05, 0), _plain(Color(0.22, 0.14, 0.08), 1.0))
	_mat_text = Label3D.new()
	_mat_text.font_size = 64
	_mat_text.pixel_size = 0.0042
	_mat_text.outline_size = 0
	_mat_text.modulate = Color(0.85, 0.78, 0.62)
	_mat_text.rotation.x = -PI * 0.5
	_mat_text.position = MAT + Vector3(0, 0.085, 0)
	add_child(_mat_text)
	# The eye by the door, on a post of its own: some of these houses stand back from their wall.
	var dark := _plain(Color(0.06, 0.06, 0.07), 0.4)
	_box(Vector3(0.09, EYE_AT.y - 0.15, 0.09), Vector3(EYE_AT.x, (EYE_AT.y - 0.15) * 0.5, EYE_AT.z), dark)
	_eye = Node3D.new()
	_eye.position = EYE_AT
	add_child(_eye)
	_box(Vector3(0.3, 0.42, 0.14), Vector3.ZERO, dark, _eye)
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.emission_enabled = true
	_eye_mat.emission_energy_multiplier = 1.4
	var halo := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.075
	tm.outer_radius = 0.105
	tm.rings = 20
	tm.ring_segments = 6
	tm.material = _eye_mat
	halo.mesh = tm
	halo.rotation.x = PI * 0.5
	halo.position = Vector3(0, 0.06, 0.08)
	_eye.add_child(halo)
	# The mailbox by the street: its number, and a flag that is up when the house is yours.
	var post := Vector3(-wide * 0.5 + 0.5, 0, DEEP - 0.35)
	_box(Vector3(0.1, 1.05, 0.1), post + Vector3(0, 0.52, 0), _plain(Color(0.5, 0.45, 0.38)))
	var tin := _plain(Color(0.3, 0.36, 0.46), 0.35)
	tin.metallic = 0.6
	_box(Vector3(0.34, 0.24, 0.6), post + Vector3(0, 1.16, 0), tin)
	var top := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.17
	cm.bottom_radius = 0.17
	cm.height = 0.6
	cm.radial_segments = 14
	cm.material = tin
	top.mesh = cm
	top.rotation.x = PI * 0.5
	top.position = post + Vector3(0, 1.28, 0)
	add_child(top)
	for side: float in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = str(number)
		l.font_size = 72
		l.pixel_size = 0.003
		l.outline_size = 10
		l.position = post + Vector3(0.18 * side, 1.18, 0)
		l.rotation.y = PI * 0.5 * side
		add_child(l)
	_flag = Node3D.new()
	_flag.position = post + Vector3(0.2, 1.2, 0.1)
	_flag.rotation.x = PI * 0.5
	add_child(_flag)
	var red := _plain(Color(0.85, 0.1, 0.08), 0.5)
	red.emission_enabled = true
	red.emission = Color(0.85, 0.1, 0.08)
	red.emission_energy_multiplier = 0.6
	_box(Vector3(0.03, 0.46, 0.05), Vector3(0, 0.23, 0), red, _flag)
	_box(Vector3(0.03, 0.18, 0.26), Vector3(0, 0.42, 0.1), red, _flag)
	_ring = MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 1.55
	rm.outer_radius = 1.65
	rm.rings = 40
	rm.ring_segments = 5
	var cream := StandardMaterial3D.new()
	cream.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cream.albedo_color = Color(1.0, 0.93, 0.7)
	rm.material = cream
	_ring.mesh = rm
	_ring.position = Vector3(0, 0.1, 1.6)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
	_bubble = Label3D.new()
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.font_size = 72
	_bubble.pixel_size = 0.0055
	_bubble.outline_size = 18
	_bubble.width = 1100
	_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_bubble.position = Vector3(0, 2.9, 1.2)
	_bubble.visibility_range_begin = 4.0 # right under it, it is a wall of letters
	_bubble.visible = false
	add_child(_bubble)
	if _drops == null:
		_drops = ParticleProcessMaterial.new()
		_drops.direction = Vector3(0, 1, 0)
		_drops.spread = 42.0
		_drops.initial_velocity_min = 4.0
		_drops.initial_velocity_max = 7.0
		_drops.gravity = Vector3(0, -9.8, 0)
		_drops.particle_flag_align_y = true
		_drops.color = Color(0.7, 0.88, 1.0, 0.55)
		_drop_mesh = QuadMesh.new()
		_drop_mesh.size = Vector2(0.014, 0.2)
		var wm := StandardMaterial3D.new()
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		wm.vertex_color_use_as_albedo = true
		wm.cull_mode = BaseMaterial3D.CULL_DISABLED
		wm.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA # or one before the eye is a bar
		wm.distance_fade_min_distance = 0.8
		wm.distance_fade_max_distance = 2.5
		_drop_mesh.material = wm
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * wide * 0.27, 0.0, DEEP * 0.55)
		_box(Vector3(0.12, 0.16, 0.12), at + Vector3(0, 0.08, 0), dark)
		var g := GPUParticles3D.new()
		g.amount = 170
		g.lifetime = 1.1
		g.emitting = false
		g.process_material = _drops
		g.draw_pass_1 = _drop_mesh
		g.position = at + Vector3(0, 0.18, 0)
		g.visibility_aabb = AABB(Vector3(-5, -1, -5), Vector3(10, 5, 10))
		add_child(g)
		_spray.append(g)
