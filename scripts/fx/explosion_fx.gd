class_name ExplosionFX
extends Object
## Shared explosion "anim" layer: the particle systems in the explosion scenes
## provide the debris/smoke, this adds the read — a hot expanding fireball
## core, a ground shockwave ring, a popping (not just fading) light, and a
## proximity camera kick. Everything is built and tweened in code so both
## explosion scenes (and any future ones) stay in sync.

## `size` ~ the blast's visual radius in metres. Call from the FX root's _ready. `kicks`: it shakes
## the players near it and bends their picture. That waits for the end of the frame: in the root's
## _ready it has yet to be put in its place, and would be felt by who stands at the middle of the map.
static func detonate(root: Node3D, size: float = 2.2, color: Color = Color(1.0, 0.62, 0.25), kicks := true) -> void:
	_flash(root, size)
	_fireball(root, size, color)
	_fire_column(root, size, color)         # a pillar of fire punches upward
	_shockwave(root, size, color, 0.0, 1.0)
	_shockwave(root, size, Color(1.0, 0.95, 0.85), 0.06, 1.35) # trailing white pressure ring
	_embers(root, size, color)
	_sparks(root, size, color)              # a fast bright spark shower
	_debris(root, size, color)              # heavy tumbling chunks
	_smoke(root, size)                      # boiling aftermath plume
	_light_pop(root)
	if kicks:
		_kick_player.call_deferred(root, size)

## An instantaneous oversized white blink — the eye can't track the detonation
## frame, so a single bright pop reads as raw energy before the fireball forms.
static func _flash(root: Node3D, size: float) -> void:
	var fl := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	# HDR-bright additive sear (>1): on an HDR display this is genuine peak
	# brightness, and everywhere it punches well past the glow threshold so the
	# detonation frame blooms hard instead of just reading as plain white.
	mat.albedo_color = Color(3.0, 3.0, 2.8, 1)
	sm.material = mat
	fl.mesh = sm
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fl.scale = Vector3.ONE * size * 1.6
	root.add_child(fl)
	var tw := fl.create_tween().set_parallel(true)
	tw.tween_property(fl, "scale", Vector3.ONE * size * 2.1, 0.12)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.12).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(fl.queue_free)

## A spray of hot ember darts hurled outward — the shrapnel read that turns a
## glowing puff into a detonation. One burst, dies with the FX root.
static func _embers(root: Node3D, size: float, color: Color) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = int(clampf(14.0 * size, 14.0, 60.0))
	p.lifetime = 0.55
	p.explosiveness = 0.95
	p.spread = 180.0
	p.initial_velocity_min = 5.0 * size
	p.initial_velocity_max = 11.0 * size
	p.gravity = Vector3(0, -16.0, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	# Tumble the shrapnel and burn it down to a streak — 4.7's richer per-particle
	# scale/rotation makes the darts read as spinning sparks, not sliding dashes.
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -900.0
	p.angular_velocity_max = 900.0
	p.scale_amount_curve = _ember_taper_curve()
	var dart := BoxMesh.new()
	dart.size = Vector3(0.05, 0.05, 0.16) # stretched -> reads as a streak
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.85, 0.5)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 6.0
	dart.material = m
	p.mesh = dart
	root.add_child(p)

## A short-lived smoke plume that boils up where the fireball was — the aftermath
## that tells you something just died here.
static func _smoke(root: Node3D, size: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = int(clampf(8.0 * size, 8.0, 28.0))
	p.lifetime = 1.1
	p.explosiveness = 0.7
	p.spread = 60.0
	p.direction = Vector3.UP
	p.initial_velocity_min = 1.2 * size
	p.initial_velocity_max = 2.6 * size
	p.gravity = Vector3(0, 1.2, 0) # buoyant — rises and slows
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size * 0.9
	p.scale_amount_curve = _ramp_up_curve()
	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 6
	puff.rings = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.12, 0.11, 0.1, 0.55)
	puff.material = m
	p.mesh = puff
	root.add_child(p)

## Particle scale curve that grows from small to full — smoke billowing out.
static func _ramp_up_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.3))
	c.add_point(Vector2(1.0, 1.0))
	return c

## Embers pop to full size then shrink to a dying spark over their lifetime.
static func _ember_taper_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(0.65, 0.7))
	c.add_point(Vector2(1.0, 0.0))
	return c

## The fireball (shaders/explosion_fireball.gdshader): a boiling ball that is
## white-hot where it faces you and cools through the blast colour to charred red
## at the rim. It balloons out in 0.18 s while `burn` runs 0 -> 1 over
## FIREBALL_LIFE, eating it away into tongues of fire. It used to be a sphere
## with white-hot albedo and 18x emission, which rendered as a flat white dome.
## Covered by tests/explosion_fireball_probe.
const FIREBALL_SHADER: Shader = preload("res://shaders/explosion_fireball.gdshader")
const FIREBALL_LIFE := 0.42

static func _fireball(root: Node3D, size: float, color: Color) -> void:
	var ball := MeshInstance3D.new()
	ball.name = "Fireball"
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 28 # enough vertices for the boil to displace
	sm.rings = 14
	ball.mesh = sm
	var mat := ShaderMaterial.new()
	mat.shader = FIREBALL_SHADER
	mat.set_shader_parameter("tint", color)
	mat.set_shader_parameter("seed", randf() * 100.0)
	mat.set_shader_parameter("burn", 0.0)
	ball.material_override = mat
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.scale = Vector3.ONE * 0.25
	ball.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0) # no two blasts boil alike
	root.add_child(ball)
	var tw := ball.create_tween().set_parallel(true)
	tw.tween_property(ball, "scale", Vector3.ONE * size * 1.15, 0.18) 		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(b: float) -> void: mat.set_shader_parameter("burn", b), 0.0, 1.0, FIREBALL_LIFE) 		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ball.queue_free)

## A flattened ring racing outward at ankle height — sells the pressure wave.
## `delay` staggers a trailing ring; `reach` scales how far it races out.
static func _shockwave(root: Node3D, size: float, color: Color, delay: float = 0.0, reach: float = 1.0) -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(color.r, color.g, color.b, 0.0)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.2
	tm.material = mat
	ring.mesh = tm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(0.3, 0.08, 0.3)
	ring.position = Vector3(0, 0.15, 0)
	root.add_child(ring)
	var tw := ring.create_tween().set_parallel(true)
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.chain()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.5, 0.02) # snap in
	tw.tween_property(ring, "scale", Vector3(size * 1.7 * reach, 0.05, size * 1.7 * reach), 0.34) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(mat, "albedo_color:a", 0.0, 0.3) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ring.queue_free)

## A pillar of fire that punches straight up out of the blast, then peels apart —
## turns a flat ground pop into a real detonation column.
static func _fire_column(root: Node3D, size: float, color: Color) -> void:
	var col := MeshInstance3D.new()
	col.name = "FireColumn"
	var cyl := CylinderMesh.new()
	cyl.top_radius = size * 0.14
	cyl.bottom_radius = size * 0.34
	cyl.height = 1.0
	cyl.radial_segments = 16
	cyl.rings = 6 # vertices for the boil; the tall stretch turns it into flame streaks
	col.mesh = cyl
	# The fireball's shader: a flat additive cone read as a beige pillar next to it.
	var mat := ShaderMaterial.new()
	mat.shader = FIREBALL_SHADER
	mat.set_shader_parameter("tint", color)
	mat.set_shader_parameter("seed", randf() * 100.0)
	mat.set_shader_parameter("burn", 0.05)
	col.material_override = mat
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	col.scale = Vector3(1.0, 0.2, 1.0)
	col.position = Vector3(0, 0.2, 0)
	root.add_child(col)
	var tw := col.create_tween().set_parallel(true)
	# Shoot up and taper; the pivot rises with it so it grows FROM the ground.
	tw.tween_property(col, "scale", Vector3(1.2, size * 1.6, 1.2), 0.22) 		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(col, "position:y", size * 0.9, 0.22).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(b: float) -> void: mat.set_shader_parameter("burn", b), 0.05, 1.0, 0.32) 		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(col.queue_free)

## A shower of tiny, very fast, very bright sparks — the sharp high-frequency
## detail that makes a blast read as violent, not soft.
static func _sparks(root: Node3D, size: float, color: Color) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = int(clampf(22.0 * size, 22.0, 90.0))
	p.lifetime = 0.4
	p.explosiveness = 1.0
	p.spread = 180.0
	p.initial_velocity_min = 9.0 * size
	p.initial_velocity_max = 20.0 * size
	p.gravity = Vector3(0, -24.0, 0)
	p.damping_min = 4.0
	p.damping_max = 10.0
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.0
	p.scale_amount_curve = _ember_taper_curve()
	var spark := BoxMesh.new()
	spark.size = Vector3(0.035, 0.035, 0.32) # long thin tracer
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.95, 0.7)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.9, 0.6).lerp(color, 0.4)
	m.emission_energy_multiplier = 10.0
	spark.material = m
	p.mesh = spark
	root.add_child(p)

## Heavier, slower tumbling chunks blown out of the blast — mass the sparks lack.
static func _debris(root: Node3D, size: float, color: Color) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = int(clampf(5.0 * size, 5.0, 20.0))
	p.lifetime = 0.9
	p.explosiveness = 0.9
	p.spread = 80.0
	p.direction = Vector3.UP
	p.initial_velocity_min = 4.0 * size
	p.initial_velocity_max = 8.0 * size
	p.gravity = Vector3(0, -22.0, 0)
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -700.0
	p.angular_velocity_max = 700.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.5
	var chunk := BoxMesh.new()
	chunk.size = Vector3(0.16, 0.12, 0.14)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.09, 0.08, 0.08)
	m.roughness = 1.0
	m.emission_enabled = true
	m.emission = color * 0.5
	m.emission_energy_multiplier = 0.8
	chunk.material = m
	p.mesh = chunk
	root.add_child(p)

## Light pops UP for two frames before decaying — a flash, not a dimmer switch.
static func _light_pop(root: Node3D) -> void:
	var light := root.get_node_or_null("Light") as OmniLight3D
	if light == null:
		return
	var peak := light.light_energy
	# Accessibility: rides the flash-intensity slider (0 = no strobe pop at all).
	var gs := root.get_node_or_null("/root/GraphicsSettings")
	if gs != null:
		peak = gs.flash_energy(peak)
	light.light_energy = peak * 0.4
	var tw := light.create_tween()
	tw.tween_property(light, "light_energy", peak * 1.6, 0.05)
	tw.tween_property(light, "light_energy", 0.0, 0.45) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)

## Distance-scaled camera kick so nearby blasts physically land.
static func _kick_player(root: Node3D, size: float) -> void:
	if not root.is_inside_tree():
		return
	for p in GameState.players():
		if p.has_method("shake"):
			_kick_one(root, size, p)

static func _kick_one(root: Node3D, size: float, p: Node3D) -> void:
	var reach := size * 6.0
	var d := (p as Node3D).global_position.distance_to(root.global_position)
	if d >= reach:
		return
	var falloff := clampf(1.0 - d / reach, 0.0, 1.0)
	p.shake(falloff * clampf(size / 3.0, 0.35, 0.85))
	# The pressure wave also bends the image itself: a refraction ring that
	# expands from the blast's own screen position, so you read WHERE it went
	# off, not just that something shook. No-ops on tiers with Advanced
	# Post-Process off (see Player.add_screen_shock).
	if p.has_method("add_screen_shock"):
		p.add_screen_shock(root.global_position, falloff * clampf(size / 2.6, 0.4, 1.0))
