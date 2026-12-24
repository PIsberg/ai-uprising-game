class_name GiantMouse
# @lat: [[level-system#The Air Gap]]
extends AnimatableBody3D
## The desk's mouse, 13 m long, on a jiggler that never lets it rest: it runs a
## figure eight over its pad and the monitor's cursor follows (DeskMonitor).
## Climb on over the buttons, ride it, and JUMP on the left button while the
## cursor is over GRANT. A click anywhere else opens an advertisement, and
## what is in the advertisement comes out.
##
## The task is "click" (level_builder `_activate_task`). tests/desk_controls_probe.

signal clicked(on_target: bool)
signal granted

const HALF_W := 4.0      ## x
const NOSE := -6.5       ## local z of the button edge, towards the monitor
const TAIL := 6.5
const REACH := Vector2(11.5, 7.0) ## how far the figure eight swings, x and z
const RATE := 0.2        ## rad/s along it: 2.3 to 3.6 m/s over the pad
const STOMP_VY := 4.2    ## as GiantKeyboard

## The back's height along its length: [z, y, half width].
const PROFILE := [
	[-6.5, 1.45, 3.1], [-6.0, 1.75, 3.6], [-3.0, 2.75, 3.95], [0.5, 3.6, 4.0], [3.0, 3.55, 3.95], [5.2, 2.6, 3.5], [6.5, 1.2, 2.5],
]

var task_id := "grant"
var live := false
var home := Vector3.ZERO        ## centre of the figure eight
var monitor: DeskMonitor
var misclick_squad := Callable()
var misses := 0

var _t := 0.0
var _air := {}
var _marker: Node3D
var _button: MeshInstance3D
var _button_mat: StandardMaterial3D
var _rod: MeshInstance3D
var _servo := Vector3.ZERO
var _glow: OmniLight3D

func build() -> void:
	add_to_group("giant_mouse")
	add_to_group("surf_metal")
	collision_layer = 1
	collision_mask = 0
	sync_to_physics = true
	home = position
	var pts := PackedVector3Array()
	for r in PROFILE:
		for s: float in [-1.0, 1.0]:
			pts.append(Vector3(s * float(r[2]) * 0.8, r[1], r[0]))
			pts.append(Vector3(s * float(r[2]), float(r[1]) * 0.55, r[0]))
			pts.append(Vector3(s * float(r[2]) * 0.92, 0.12, r[0]))
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	var cs := CollisionShape3D.new()
	cs.shape = shape
	add_child(cs)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.13, 0.135, 0.15)
	skin.roughness = 0.38
	_button_mat = skin.duplicate()
	_button_mat.albedo_color = Color(0.2, 0.21, 0.23)
	_loft(PROFILE.slice(2), 0.0, skin, -1.0, 1.0)
	_button = _loft(PROFILE.slice(0, 3), 0.0, _button_mat, -1.0, -0.06)
	_loft(PROFILE.slice(0, 3), 0.0, skin, 0.06, 1.0)
	var wheel := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.7
	wheel.mesh = cm
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.05, 0.05, 0.05)
	rubber.emission_enabled = true
	rubber.emission = Color(1.0, 0.1, 0.06)
	rubber.emission_energy_multiplier = 0.5
	wheel.material_override = rubber
	wheel.rotation.z = PI * 0.5
	wheel.position = Vector3(0, 1.75, -4.4)
	add_child(wheel)
	# The sensor's red light, leaking out from under it.
	_glow = OmniLight3D.new()
	_glow.light_color = Color(1.0, 0.08, 0.04)
	_glow.light_energy = 3.0
	_glow.omni_range = 8.0
	_glow.position = Vector3(0, 0.5, 0)
	add_child(_glow)
	_marker = Node3D.new()
	_marker.position = Vector3(-1.9, 4.0, -4.0)
	add_child(_marker)

## A skin over the profile rows `rows`, from `from` to `to` across (-1 left
## edge, 1 right edge).
func _loft(rows: Array, lift: float, mat: Material, from: float, to: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 8
	var ring := func(r: Array, i: int) -> Vector3:
		var u := lerpf(from, to, float(i) / N) # across
		var w: float = r[2]
		# Rounded shoulders: full height over the middle, down to the pad at the sides.
		var y := float(r[1]) * pow(maxf(0.0, 1.0 - pow(absf(u), 4.0)), 0.45) + lift
		return Vector3(u * w, maxf(y, 0.12), r[0])
	for j in rows.size() - 1:
		for i in N:
			var a: Vector3 = ring.call(rows[j], i)
			var b: Vector3 = ring.call(rows[j], i + 1)
			var c: Vector3 = ring.call(rows[j + 1], i + 1)
			var d: Vector3 = ring.call(rows[j + 1], i)
			for v: Vector3 in [a, b, c, a, c, d]:
				st.set_smooth_group(0)
				st.add_vertex(v)
	# Close the nose and the tail with a skirt down to the pad.
	for end in [rows[0], rows[rows.size() - 1]]:
		var flip: bool = end == rows[0]
		for i in N:
			var a: Vector3 = ring.call(end, i)
			var b: Vector3 = ring.call(end, i + 1)
			var a0 := Vector3(a.x, 0.12, a.z)
			var b0 := Vector3(b.x, 0.12, b.z)
			for v: Vector3 in ([a0, b, a, a0, b0, b] if flip else [a0, a, b, a0, b, b0]):
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var two := mat.duplicate() as StandardMaterial3D if mat != _button_mat else _button_mat
	two.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = two
	add_child(mi)
	return mi

## The jiggler: a servo that stands beside the pad at `at` (parent space) and
## the rod it works the mouse with.
func add_jiggler(at: Vector3) -> void:
	_servo = at
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.57, 0.6)
	steel.metallic = 0.8
	steel.roughness = 0.35
	_rod = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.18
	cm.bottom_radius = 0.18
	cm.height = 1.0
	cm.radial_segments = 10
	_rod.mesh = cm
	_rod.material_override = steel
	get_parent().add_child(_rod)

# ---------- the figure eight ----------

static func offset_at(t: float) -> Vector3:
	var a := t * RATE
	return Vector3(REACH.x * sin(a), 0.0, REACH.y * sin(2.0 * a))

## Where the mouse is on its pad, -1..1 on both axes (y up is away from you).
func pad_uv() -> Vector2:
	# Off the curve, not off `position`: a body synced to physics reports it a tick late.
	var at := offset_at(_t)
	return Vector2(at.x / REACH.x, -at.z / REACH.y)

func arm(id: String) -> void:
	task_id = id
	live = true
	_marker.add_to_group("objective")
	_button_mat.emission_enabled = true
	_button_mat.emission = Color(0.2, 1.0, 0.5)
	_button_mat.emission_energy_multiplier = 0.35

func _physics_process(delta: float) -> void:
	_t += delta
	position = home + offset_at(_t)
	if _rod:
		var hook := position + Vector3(HALF_W * 0.9, 1.3, 1.0)
		var d := hook - _servo
		_rod.transform = Transform3D(Basis(Quaternion(Vector3.UP, d.normalized())).scaled_local(Vector3(1, d.length(), 1)), _servo + d * 0.5)
	if monitor:
		monitor.set_cursor(pad_uv())
	for p in GameState.living_players():
		_track(p)

func _track(p: Node3D) -> void:
	var id := p.get_instance_id()
	if not (p as CharacterBody3D).is_on_floor():
		_air[id] = maxf(float(_air.get(id, 0.0)), -(p as CharacterBody3D).velocity.y)
		return
	var fell: float = _air.get(id, 0.0)
	_air[id] = 0.0
	if fell >= STOMP_VY and on_left_button(to_local(p.global_position)):
		click()

## Local point over the left button, on the shell.
static func on_left_button(at: Vector3) -> bool:
	return at.x < 0.2 and at.x > -HALF_W - 0.4 and at.z > NOSE - 0.4 and at.z < -2.4 and at.y > 0.8 and at.y < 4.4

func click() -> void:
	AudioBus.play_synth_at("impact_metal", global_position, -2.0, 1.5)
	AudioBus.play_synth_at("footstep", global_position, 6.0, 0.5)
	var tw := create_tween()
	tw.tween_property(_button, "position:y", -0.16, 0.05)
	tw.tween_property(_button, "position:y", 0.0, 0.16)
	if not live:
		clicked.emit(false)
		return
	var hit := monitor != null and monitor.cursor_on_button()
	clicked.emit(hit)
	if hit:
		live = false
		_marker.remove_from_group("objective")
		_button_mat.emission_energy_multiplier = 0.0
		monitor.grant()
		AudioBus.play_synth_ui("victory", -2.0, 1.25)
		granted.emit()
		GameState.complete_task(task_id)
		return
	misses += 1
	AudioBus.play_synth_ui("empty_click", 0.0, 0.6)
	if monitor:
		monitor.popup(misses)
	if misclick_squad.is_valid():
		misclick_squad.call()
