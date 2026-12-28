# @lat: [[level-system#What ARCHON Remembers]]
class_name SnowGlobe
extends StaticBody3D
## One level in a glass ball, as ARCHON remembers it (ArchonMemory, which moves it).
## The glass is milky while ARCHON's shield is up and lets shots through; `open` clears
## it, and then it can be broken.

const GLASS := preload("res://shaders/snow_globe.gdshader")
const R := 1.05
const HEALTH := 260.0

var kind := ""
var tint := Color.WHITE
var slot := 0.0            ## its place on the ring, rad
var open := false:         ## it can be hit
	set(v):
		open = v
		collision_layer = 4 if v else 0
		hp.invulnerable = not v
		if not v:
			is_next = false
var taken := false         ## its rule runs
var is_next := false
var near := 0.0            ## 0..1 of the way in
var hp := Damageable.new()

var _t := 0.0
var _size := 0.0
var _hit := 0.0
var _clear := 0.0
var _glow := 0.0
var _cap: SphereShape3D
var _body: Node3D
var _inside: Node3D
var _mat: ShaderMaterial
var _ring: StandardMaterial3D
var _name: Label3D
var _beam: Tether
var _parts: Array[Node3D] = []

func _init() -> void:
	hp.name = "Damageable"
	hp.max_health = HEALTH
	hp.invulnerable = true

func _ready() -> void:
	add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
	collision_layer = 0
	collision_mask = 0
	add_child(hp)
	hp.damaged.connect(_on_hit)
	var cs := CollisionShape3D.new()
	_cap = SphereShape3D.new()
	_cap.radius = R
	cs.shape = _cap
	add_child(cs)
	_body = Node3D.new()
	add_child(_body)
	_inside = Node3D.new()
	_body.add_child(_inside)
	var ball := SphereMesh.new()
	ball.radius = R
	ball.height = R * 2.0
	_mat = ShaderMaterial.new()
	_mat.shader = GLASS
	_mat.set_shader_parameter("tint", tint)
	_mesh(_body, ball, _mat, Vector3.ZERO)
	# The foot it stands on, with a ring of light in the colour of its level.
	var foot := CylinderMesh.new()
	foot.top_radius = R * 0.62
	foot.bottom_radius = R * 0.82
	foot.height = 0.34
	_mesh(_body, foot, BoxSet.mat(Color(0.13, 0.1, 0.09), 0.35, 0.5), Vector3(0, -R * 0.94, 0))
	var hoop := TorusMesh.new()
	hoop.inner_radius = R * 0.72
	hoop.outer_radius = R * 0.8
	_ring = StandardMaterial3D.new()
	_ring.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mesh(_body, hoop, _ring, Vector3(0, -R * 0.86, 0))
	_name = Label3D.new()
	_name.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name.font_size = 72
	_name.outline_size = 20
	_name.pixel_size = 0.0062
	_name.position = Vector3(0, -R * 1.62, 0)
	_name.modulate = tint.lerp(Color.WHITE, 0.45)
	_body.add_child(_name)
	_beam = Tether.make(tint, tint.lerp(Color.WHITE, 0.6))
	add_child(_beam)
	call("_fill_" + kind)

func arrive() -> void:
	_size = 0.0

func label(text: String) -> void:
	_name.text = text

## A beam from here into ARCHON while its rule runs.
func feed(to: Vector3) -> void:
	if to == Vector3.INF or near < 0.6:
		_beam.visible = false
		return
	_beam.span(global_position, to, 0.34)
	_beam.charge(0.75 + 0.25 * sin(_t * 5.0), 1.0, _hit)

func _on_hit(_amount: float, source: Node) -> void:
	_hit = 1.0
	if source != null and source.is_in_group("player"):
		GameState.register_hit() # the grade counts accuracy, and this was no miss
	AudioBus.play_synth_at("impact_stone", global_position, 0.0, 1.9)

func broken() -> bool:
	return hp.current_health <= 0.0

func _process(delta: float) -> void:
	_t += delta
	_hit = move_toward(_hit, 0.0, delta * 5.0)
	_size = move_toward(_size, 1.0, delta * 1.6)
	_clear = move_toward(_clear, 1.0 if open or taken else 0.0, delta * 2.5)
	var want := 1.6 if taken else (0.9 + 0.9 * absf(sin(_t * 4.5)) if is_next else 0.35)
	_glow = lerpf(_glow, want, 1.0 - exp(-delta * 8.0))
	var s := smoothstep(0.0, 1.0, _size) * (1.0 + 0.28 * near)
	_body.scale = Vector3.ONE * maxf(s, 0.01)
	_cap.radius = R * maxf(s, 0.01)
	_mat.set_shader_parameter("cloud", 1.0 - _clear)
	_mat.set_shader_parameter("crack", clampf(1.0 - hp.current_health / hp.max_health, 0.0, 1.0))
	_mat.set_shader_parameter("glow", _glow + _hit * GraphicsSettings.flash_intensity)
	_ring.albedo_color = tint * (0.4 + 1.6 * _glow)
	if not broken():
		call("_move_" + kind, delta)

## The foot falls, the glass flies.
func burst() -> void:
	open = false
	remove_from_group("shot_panel")
	_beam.visible = false
	_inside.visible = false
	_name.visible = false
	for c in _body.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).material_override == _mat:
			c.visible = false
	AudioBus.play_synth_at("ice_break", global_position, 4.0, 1.35)
	_shards()
	var tw := create_tween()
	tw.tween_property(_body, "position:y", -3.2, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_body, "rotation", Vector3(1.4, 2.0, 0.6), 0.7)
	tw.tween_callback(func() -> void: AudioBus.play_synth_at("impact_wood", global_position + Vector3.DOWN * 3.0, 0.0, 0.7))
	tw.tween_interval(2.0)
	tw.tween_callback(queue_free)

func _shards() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 46
	p.lifetime = 1.4
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 8.0
	p.gravity = Vector3(0, -12.0, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	p.emission_sphere_radius = R
	p.particle_flag_align_y = true # they fly point first
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.5
	var shard := PrismMesh.new()
	shard.size = Vector3(0.16, 0.24, 0.02)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(tint.lerp(Color.WHITE, 0.6), 0.55)
	m.emission_enabled = true
	m.emission = tint
	m.emission_energy_multiplier = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	shard.material = m
	p.mesh = shard
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = true

func _mesh(parent: Node3D, mesh: Mesh, m: Material, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	parent.add_child(mi)
	return mi

func _box(at: Vector3, size: Vector3, m: Material, parent: Node3D = null) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(parent if parent else _inside, b, m, at)

func _ball(at: Vector3, r: float, m: Material, parent: Node3D = null) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 24
	s.rings = 12
	return _mesh(parent if parent else _inside, s, m, at)

## Ground that fills the bottom of the ball.
func _ground(m: Material, top: float = -0.42) -> void:
	var c := CylinderMesh.new()
	c.top_radius = sqrt(R * R - top * top) * 0.95
	c.bottom_radius = R * 0.5
	c.height = 0.4
	_mesh(_inside, c, m, Vector3(0, top - 0.2, 0))

func _toward_you() -> float:
	var p := GameState.nearest_player(global_position)
	if p == null:
		return 0.0
	var d := p.global_position - global_position
	return atan2(-d.x, -d.z)

# ---------- THE HOLLOW: the eye, on you ----------

func _fill_eye() -> void:
	var m := ShaderMaterial.new()
	m.shader = AttentionHead.SKIN
	_parts.append(_ball(Vector3.ZERO, 0.78, m))

func _move_eye(_delta: float) -> void:
	var m := _parts[0].material_override as ShaderMaterial
	m.set_shader_parameter("open", 1.0 if taken else 0.35 + 0.25 * sin(_t * 0.9))
	m.set_shader_parameter("looking", 1.0 if taken else 0.0)
	_parts[0].rotation.y = lerp_angle(_parts[0].rotation.y, _toward_you(), 0.08)

# ---------- FROSTBREAK: a hut, firs and snow ----------

func _fill_cold() -> void:
	var snow := BoxSet.mat(Color(0.9, 0.95, 1.0), 0.9, 0.0, 0.25)
	var fir := BoxSet.mat(Color(0.05, 0.2, 0.16), 0.9)
	_ground(snow)
	for t: Array in [[Vector3(-0.42, 0, 0.18), 0.62], [Vector3(-0.2, 0, -0.42), 0.8], [Vector3(0.5, 0, -0.3), 0.55]]:
		for i in 2:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.2 - 0.05 * i
			cone.height = float(t[1]) * 0.55
			cone.radial_segments = 8
			_mesh(_inside, cone, fir, (t[0] as Vector3) + Vector3(0, -0.42 + float(t[1]) * (0.28 + 0.32 * i), 0))
	_box(Vector3(0.18, -0.27, 0.22), Vector3(0.42, 0.3, 0.34), BoxSet.mat(Color(0.3, 0.17, 0.1), 0.8))
	var roof := PrismMesh.new()
	roof.size = Vector3(0.52, 0.2, 0.42)
	_mesh(_inside, roof, snow, Vector3(0.18, -0.02, 0.22))
	_box(Vector3(0.18, -0.27, 0.395), Vector3(0.12, 0.12, 0.02), BoxSet.mat(Color(1.0, 0.7, 0.25), 0.5, 0.0, 5.0))
	var p := CPUParticles3D.new()
	p.amount = 44
	p.lifetime = 3.0
	p.preprocess = 3.0
	p.local_coords = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.62
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.02
	p.initial_velocity_max = 0.12
	p.gravity = Vector3(0, -0.09, 0)
	var flake := SphereMesh.new()
	flake.radius = 0.017
	flake.height = 0.034
	flake.radial_segments = 6
	flake.rings = 3
	flake.material = BoxSet.mat(Color.WHITE, 1.0, 0.0, 1.5)
	p.mesh = flake
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_inside.add_child(p)
	_parts.append(p)

func _move_cold(delta: float) -> void:
	_inside.rotation.y += delta * 0.35
	(_parts[0] as CPUParticles3D).speed_scale = 3.0 if taken else 1.0

# ---------- NEON ARCADE: a record and its bars ----------

func _fill_beat() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.74
	disc.bottom_radius = 0.74
	disc.height = 0.05
	var plate := Node3D.new()
	_inside.add_child(plate)
	_parts.append(plate)
	_mesh(plate, disc, BoxSet.mat(Color(0.03, 0.03, 0.05), 0.2, 0.6), Vector3(0, -0.4, 0))
	for r: float in [0.34, 0.5, 0.64]:
		var groove := TorusMesh.new()
		groove.inner_radius = r
		groove.outer_radius = r + 0.018
		groove.ring_segments = 4
		_mesh(plate, groove, BoxSet.mat(Color(0.2, 0.2, 0.26), 0.3, 0.4), Vector3(0, -0.375, 0))
	var middle := CylinderMesh.new()
	middle.top_radius = 0.2
	middle.bottom_radius = 0.2
	middle.height = 0.06
	_mesh(plate, middle, BoxSet.mat(tint, 0.4, 0.0, 2.0), Vector3(0, -0.39, 0))
	_box(Vector3(0.1, -0.35, 0), Vector3(0.1, 0.02, 0.05), BoxSet.mat(Color.WHITE, 0.4, 0.0, 2.0), plate)
	for i in 9:
		var a := TAU * float(i) / 9.0
		var c := tint if i % 2 == 0 else Color(0.2, 0.95, 1.0)
		var b := _box(Vector3(cos(a) * 0.5, 0, sin(a) * 0.5), Vector3(0.1, 1.0, 0.1), BoxSet.mat(c, 0.4, 0.0, 2.6))
		_parts.append(b)

func _move_beat(delta: float) -> void:
	_parts[0].rotation.y -= delta * 3.4
	var beat := Groove.now.beats if Groove.now != null else _t * 1.6
	for i in range(1, _parts.size()):
		var high := 0.12 + 0.6 * pow(1.0 - fposmod(beat + float(i * 2 % 3) * 0.5, 1.0), 2.0) * (0.5 + 0.5 * absf(sin(float(i) * 2.4 + floorf(beat))))
		_parts[i].scale.y = high
		_parts[i].position.y = -0.36 + high * 0.5

# ---------- LIGHTS OUT: something in there ----------

func _fill_dark() -> void:
	_ball(Vector3.ZERO, 0.97, BoxSet.mat(Color(0.004, 0.004, 0.006), 1.0))
	var head := Node3D.new()
	_inside.add_child(head)
	_parts.append(head)
	for s: float in [-1.0, 1.0]:
		var e := _ball(Vector3(s * 0.24, 0.12, -0.93), 0.085, BoxSet.mat(Color(1.0, 0.12, 0.05), 0.5, 0.0, 6.0), head)
		_parts.append(e)
	for i in 2:
		var hoop := TorusMesh.new()
		hoop.inner_radius = 0.985
		hoop.outer_radius = 1.0
		hoop.rings = 40
		hoop.ring_segments = 4
		_parts.append(_mesh(_inside, hoop, BoxSet.mat(Color(0.3, 0.95, 1.0), 0.5, 0.0, 2.2), Vector3.ZERO))

func _move_dark(_delta: float) -> void:
	_parts[0].rotation.y = lerp_angle(_parts[0].rotation.y, _toward_you(), 0.05)
	var lid := 0.08 if fposmod(_t, 3.7) < 0.14 else 1.0
	_parts[1].scale.y = lid
	_parts[2].scale.y = lid
	# A ping goes down over it, from pole to pole.
	for i in 2:
		var h := 1.0 - 2.0 * fposmod(_t * 0.4 + 0.5 * float(i), 1.0)
		var r := sqrt(maxf(0.0, 1.0 - h * h))
		_parts[3 + i].position.y = h * 0.985
		_parts[3 + i].scale = Vector3(maxf(r, 0.01), 1.0, maxf(r, 0.01))

# ---------- GROK: what does not stay down ----------

func _fill_light() -> void:
	_ground(BoxSet.mat(Color(0.5, 0.48, 0.44), 0.95), -0.5)
	for c: Array in [[Vector3(-0.3, -0.5, 0.2), 0.16], [Vector3(0.35, -0.5, -0.1), 0.22], [Vector3(0.0, -0.5, -0.45), 0.12]]:
		var rim := TorusMesh.new()
		rim.inner_radius = float(c[1]) * 0.7
		rim.outer_radius = float(c[1])
		rim.ring_segments = 6
		_mesh(_inside, rim, BoxSet.mat(Color(0.62, 0.6, 0.55), 0.95), c[0])
	# A cow, for scale.
	var cow := Node3D.new()
	_inside.add_child(cow)
	_parts.append(cow)
	var hide := BoxSet.mat(Color(0.93, 0.92, 0.9), 0.8, 0.0, 0.3)
	var spot := BoxSet.mat(Color(0.08, 0.07, 0.07), 0.8)
	var pink := BoxSet.mat(Color(0.95, 0.6, 0.6), 0.8, 0.0, 0.2)
	_box(Vector3.ZERO, Vector3(0.5, 0.28, 0.24), hide, cow)
	_box(Vector3(0.08, 0.05, 0.0), Vector3(0.18, 0.2, 0.25), spot, cow)
	_box(Vector3(-0.17, 0.1, 0.0), Vector3(0.1, 0.1, 0.25), spot, cow)
	_box(Vector3(0.34, 0.12, 0.0), Vector3(0.2, 0.18, 0.18), hide, cow)
	_box(Vector3(0.45, 0.07, 0.0), Vector3(0.06, 0.09, 0.15), pink, cow)
	_box(Vector3(-0.08, -0.17, 0.0), Vector3(0.12, 0.07, 0.12), pink, cow)
	for x: float in [-0.19, 0.19]:
		for z: float in [-0.08, 0.08]:
			_box(Vector3(x, -0.24, z), Vector3(0.06, 0.22, 0.06), hide, cow)
	for i in 3:
		_parts.append(_box(Vector3.ZERO, Vector3.ONE * (0.1 + 0.03 * i), BoxSet.mat(tint, 0.5, 0.0, 1.2)))

func _move_light(delta: float) -> void:
	_inside.rotation.y += delta * 0.2
	_parts[0].position = Vector3(0, 0.1 + 0.16 * sin(_t * 0.8), 0)
	_parts[0].rotation = Vector3(0.5 * sin(_t * 0.5), _t * 0.3, _t * 0.42)
	for i in range(1, 4):
		var a := _t * 0.25 + TAU * float(i) / 3.0
		_parts[i].position = Vector3(cos(a) * 0.62, 0.3 * sin(_t * 0.7 + float(i) * 2.0), sin(a) * 0.62)
		_parts[i].rotation = Vector3(_t * 0.6, _t * 0.4 + float(i), 0)
