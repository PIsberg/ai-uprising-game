class_name NightShift
# @lat: [[level-system#The Air Gap]]
extends Node3D
## The robot that works the desk of The Air Gap. It is an ordinary size; you are
## 1.8 cm tall, so what reaches the desk is a head 74 m across, two shoulders
## and one hand 15 m long. It sleeps on the job until `wake()`. Then
## the hand hunts: it hovers over somebody, a ring on the desk closes round the
## spot, and it comes down flat. Every third time it brushes crumbs instead: a
## lane lights up across the desk and the hand sweeps along it.
##
## Nothing under a roof is found (the case, any overhang), and a sweep breaks on
## whatever solid stands between you and it. Robots under the hand are flattened
## like anybody else, and the kill is yours: bait it. The hand can be shot
## (`HAND_HP`): burn it and it goes back over the edge for `STUNG` seconds.
## tests/night_shift_probe.

signal locked(at: Vector3)   ## the ring stopped following: it lands there
signal slammed(at: Vector3)
signal swept(z: float)
signal stung

enum Phase { ASLEEP, WAKING, SEEK, LOCK, SLAM, REST, LIFT, LANE, SWEEP, STUNG }

const MODEL := preload("res://assets/models/robots/RobotExpressive.glb")
const SCALE := 26.0            ## the rig is mostly head: 74 m of it across at this size
const SEAT := Vector3(6.0, -34.0, 78.0) ## its chair: the chin clears the desk, the face hangs over its edge
const LEAN := 18.0             ## how far it leans after its hand, left and right
const REST_AT := Vector3(-30.0, 0.0, 41.0) ## the hand asleep, by the mug
const UPPER := 46.0            ## arm lengths; past both it telescopes
const FORE := 48.0

const HOVER_H := 24.0          ## over the surface while it hunts
const SEEK_SPEED := 15.0       ## m/s it follows somebody
const HIT_R := 5.6             ## flattened inside this
const HIT := 44.0              ## at the middle; half of it past HIT_R * 0.6
const ON_YOU := 1.5            ## the ring stops once its middle is this close to somebody
const ROBOT_HIT := 320.0
const SWEEP_W := 4.2           ## half the lane
const SWEEP_HIT := 26.0
const SWEEP_SPEED := 52.0
const HAND_HP := 520.0
const STUNG := 16.0
const PLAYER_ONLY := 128       ## the layer only a player's body meets (FirewallBarrier)

## Where the hand can reach: the desk in front of the machine and beside it.
var reach := Rect2(-80, -36, 160, 80)
var out_of_reach := Rect2(-27, -46, 54, 32) ## the case and its roof, under the monitor

var phase: Phase = Phase.ASLEEP
var hp: Damageable
var hand: AnimatableBody3D
var pace := 1.0                ## < 1 hunts faster (the run out)
var sweeps := true             ## off on the run out: the lane is the only dry way there is
var warning := 1.0             ## stretches the ring's time (the run out, brick to brick)
var _t := 0.0
var _n := 0                    ## attacks so far: every third is a sweep
var _prey: Node3D
var _mark := Vector3.ZERO      ## surface point the hand is over
var _from := Vector3.ZERO
var _lane := 0.0
var _dir := -1.0
var _hit_this := {}            ## who the current sweep has already had
var _shape: CollisionShape3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _lane_mesh: MeshInstance3D
var _lane_mat: StandardMaterial3D
var _shoulder := Vector3(-28, 10, 80) ## where its own left arm would start
var _upper: MeshInstance3D
var _fore: MeshInstance3D
var _elbow: MeshInstance3D
var _body: Node3D
var _skel: Skeleton3D
var _head := -1
var _arm := -1
var _face: MeshInstance3D
var _eye_mat: StandardMaterial3D
var _eyes: OmniLight3D
var _gaze := 0.0               ## 0 asleep, 1 looking at you
var _look := Vector3.ZERO
var _knuckles: StandardMaterial3D
var _fingers: Array[Node3D] = []

func _ready() -> void:
	add_to_group("night_shift")
	_build_body()
	_build_hand()
	_build_marks()
	_mark = REST_AT
	hand.position = REST_AT + Vector3(0, 1.5, 0)
	_pose_arm()
	GameState.player_died.connect(_on_player_died)

# ---------- its body ----------

func _build_body() -> void:
	_body = MODEL.instantiate() as Node3D
	add_child(_body)
	_body.scale = Vector3.ONE * SCALE
	_body.position = SEAT
	_body.rotation.y = PI # the rig faces +Z; the desk is the other way
	for mi in _body.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		m.extra_cull_margin = 60.0
	var anim := _body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim and anim.has_animation("Sitting"):
		anim.play("Sitting")
		anim.seek(anim.get_animation("Sitting").length, true)
		anim.pause()
	_skel = _body.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skel:
		_head = _skel.find_bone("Head_2")
		# Its left arm is the one you meet, and that one is built here.
		_arm = _skel.find_bone("UpperArm.L")
		if _arm >= 0:
			_skel.set_bone_pose_scale(_arm, Vector3.ONE * 0.001)
	_face = _body.find_child("Head", true, false) as MeshInstance3D
	if _face:
		for i in _face.mesh.get_surface_count():
			var m := _face.mesh.surface_get_material(i) as StandardMaterial3D
			if m and m.resource_name == "Black":
				_eye_mat = m.duplicate()
				_eye_mat.emission_enabled = true
				_eye_mat.albedo_color = Color(0.42, 0.05, 0.02) # some of it shaded, or the eye is a flat cut-out
				_eye_mat.emission = Color(1.0, 0.1, 0.02)
				_eye_mat.emission_energy_multiplier = 0.0
				_face.set_surface_override_material(i, _eye_mat)
	_eyes = OmniLight3D.new()
	_eyes.light_color = Color(1.0, 0.25, 0.1)
	_eyes.light_energy = 0.0
	_eyes.omni_range = 46.0
	add_child(_eyes)

func head_position() -> Vector3:
	if _skel and _head >= 0:
		return _skel.global_transform * _skel.get_bone_global_pose(_head).origin
	return to_global(SEAT + Vector3(0, 120, 0))

# ---------- its hand ----------

func _metal(c: Color, rough: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metallic
	return m

func _build_hand() -> void:
	hand = AnimatableBody3D.new()
	hand.name = "Hand"
	hand.sync_to_physics = false
	hand.collision_layer = 4 | PLAYER_ONLY # shots find it, players cannot walk through it
	hand.collision_mask = 0
	add_child(hand)
	_shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(9.4, 2.8, 14.5)
	_shape.shape = bs
	_shape.position = Vector3(0, 0.2, -2.6)
	hand.add_child(_shape)
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = HAND_HP * float(GameState.difficulty_config()["health_mult"])
	hp.invulnerable = true # until it hunts
	hand.add_child(hp)
	hp.damaged.connect(_on_hand_hit)
	hp.died.connect(func(_s: Node) -> void: _sting())
	var paint := _metal(Color(0.79, 0.57, 0.21), 0.55, 0.25)
	var grey := _metal(Color(0.2, 0.2, 0.21), 0.6, 0.4)
	_knuckles = _metal(Color(0.1, 0.1, 0.1), 0.4, 0.2)
	_knuckles.emission_enabled = true
	_knuckles.emission = Color(1.0, 0.35, 0.1)
	_knuckles.emission_energy_multiplier = 0.0
	_part(hand, Vector3(0, 0.3, 0), Vector3(9.0, 2.4, 8.0), grey, 0.5)
	_part(hand, Vector3(0, 1.5, 0.6), Vector3(7.6, 0.9, 6.0), paint, 0.35)
	for i in 4:
		var x := -3.4 + i * 2.27
		var f := Node3D.new()
		f.position = Vector3(x, 0.4, -3.8)
		hand.add_child(f)
		_fingers.append(f)
		_part(f, Vector3(0, 0, -1.7), Vector3(1.9, 1.9, 3.2), grey, 0.45)
		_part(f, Vector3(0, 0.95, -0.3), Vector3(1.6, 0.35, 1.2), _knuckles, 0.12)
		var tip := Node3D.new()
		tip.position = Vector3(0, 0, -3.3)
		tip.rotation.x = -0.22
		f.add_child(tip)
		var reach_z: float = [2.6, 3.4, 3.1, 2.3][i]
		_part(tip, Vector3(0, -0.05, -reach_z * 0.5), Vector3(1.75, 1.7, reach_z), paint, 0.45)
	var thumb := Node3D.new()
	thumb.position = Vector3(4.6, 0.1, 0.6) # a left hand, palm down
	thumb.rotation.y = -0.75
	hand.add_child(thumb)
	_part(thumb, Vector3(0, 0, -2.2), Vector3(2.0, 1.9, 4.8), grey, 0.45)
	_part(hand, Vector3(0, 0.8, 4.6), Vector3(5.6, 3.4, 2.2), paint, 0.5)
	_upper = _limb(3.4, paint)
	_fore = _limb(2.9, grey)
	_elbow = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 4.2
	sm.height = 8.4
	_elbow.mesh = sm
	_elbow.material_override = grey
	add_child(_elbow)

func _part(parent: Node3D, at: Vector3, sz: Vector3, mat: Material, bevel: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BeveledBoxMesh.new()
	bm.size = sz
	bm.bevel = bevel
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)

func _limb(r: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = 1.0
	cm.radial_segments = 20
	mi.mesh = cm
	mi.material_override = mat
	add_child(mi)
	return mi

## Two bones from the shoulder to the wrist, elbow up and out.
func _pose_arm() -> void:
	if _skel and _arm >= 0:
		_shoulder = to_local(_skel.global_transform * _skel.get_bone_global_pose(_arm).origin)
	var a := _shoulder
	var b := hand.position + hand.basis * Vector3(0, 0.8, 5.0)
	var d := b - a
	var l := maxf(d.length(), 4.0)
	var stretch := maxf(1.0, l / ((UPPER + FORE) * 0.97))
	var up := UPPER * stretch
	var low := FORE * stretch
	var along := (up * up - low * low + l * l) / (2.0 * l)
	var high := sqrt(maxf(0.0, up * up - along * along))
	var fwd := d.normalized()
	var side := (Vector3.UP * 0.4 + Vector3.LEFT)
	side = (side - fwd * side.dot(fwd)).normalized()
	var e := a + fwd * along + side * high
	_elbow.position = e
	_span(_upper, a, e)
	_span(_fore, e, b)

func _span(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	if d.length() < 0.1:
		return
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, d.normalized())).scaled_local(Vector3(1, d.length(), 1)), (a + b) * 0.5)

func _build_marks() -> void:
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 6
	_ring.mesh = tm
	_ring_mat = _mark_material()
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.93
	cm.bottom_radius = 0.93
	cm.height = 0.02
	disc.mesh = cm
	disc.material_override = _ring_mat
	disc.transparency = 0.72
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.add_child(disc)
	_ring.visible = false
	add_child(_ring)
	_lane_mesh = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, SWEEP_W * 2.0)
	_lane_mesh.mesh = pm
	_lane_mat = _mark_material()
	_lane_mesh.material_override = _lane_mat
	_lane_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lane_mesh.visible = false
	add_child(_lane_mesh)

func _mark_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(1.0, 0.6, 0.1, 0.5)
	return m

# ---------- waking and hunting ----------

func wake() -> void:
	if phase != Phase.ASLEEP:
		return
	_set_phase(Phase.WAKING)
	AudioBus.play_synth_ui("overlord_glitch", 0.0, 0.4)
	AudioBus.play_synth_ui("mech_step", 2.0, 0.35)
	GameState.shake_players(global_position, 400.0, 0.5)
	GameState.skirmish_event.emit(tr("THE NIGHT SHIFT IS AWAKE"), tr("Its hand lands where the ring closes. Get out from under it, or get under something."))
	GameState.teach_once("night_shift", GameState.MECHANIC_HINTS["night_shift"])

func _set_phase(p: Phase) -> void:
	phase = p
	_t = 0.0
	_ring.visible = p == Phase.SEEK or p == Phase.LOCK
	_lane_mesh.visible = p == Phase.LANE
	_from = hand.position

## Seconds the ring stands still before the hand lands. More on EASY, less on
## HARD, and more for somebody who cannot run (a haul's carrier).
func lock_time() -> float:
	var base: float = [1.8, 1.35, 1.1][clampi(GameState.difficulty, 0, 2)]
	return base * warning * (1.4 if GameState.carrying else 1.0)

func lane_time() -> float:
	return [2.2, 1.7, 1.4][clampi(GameState.difficulty, 0, 2)] * (1.3 if GameState.carrying else 1.0)

func seek_time() -> float:
	return [3.4, 2.4, 1.7][clampi(GameState.difficulty, 0, 2)] * pace

## Somebody the hand can get at: on the desk, in reach, nothing over their head.
func prey() -> Node3D:
	var best: Node3D = null
	var bd := INF
	for p in GameState.living_players():
		if not exposed(p.global_position):
			continue
		var d := Vector2(p.global_position.x - hand.global_position.x, p.global_position.z - hand.global_position.z).length()
		if d < bd:
			bd = d
			best = p
	return best

func exposed(at: Vector3) -> bool:
	var l := to_local(at)
	var flat := Vector2(l.x, l.z)
	if not reach.has_point(flat) or out_of_reach.has_point(flat) or l.y < -2.0:
		return false
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.9, at + Vector3.UP * 40.0, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## The surface under a point: the desk, or whatever stands on it there.
func _surface(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(at.x, at.y + 1.2, at.z), Vector3(at.x, -1.0, at.z), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit["position"].y) if not hit.is_empty() else 0.0

func _physics_process(delta: float) -> void:
	_t += delta
	_look_at_prey(delta)
	match phase:
		Phase.ASLEEP:
			# Slow breath of a robot that is not supposed to need one.
			hand.position.y = REST_AT.y + 1.5 + 0.12 * sin(_t * 0.9)
		Phase.WAKING:
			var k := smoothstep(0.6, 2.4, _t)
			hand.position = _from.lerp(REST_AT + Vector3(0, HOVER_H, -6), k)
			if _t > 2.6:
				hp.invulnerable = false
				_set_phase(Phase.SEEK)
		Phase.SEEK:
			_seek(delta)
		Phase.LOCK:
			var k := clampf(_t / lock_time(), 0.0, 1.0)
			hand.position = Vector3(_mark.x, _mark.y + HOVER_H + 5.0 * k, _mark.z + 2.6)
			_ring.scale = Vector3.ONE * lerpf(HIT_R * 1.7, HIT_R, k)
			_ring_mat.albedo_color = Color(1.0, 0.12, 0.05, 0.45 + 0.45 * k)
			if _t >= lock_time():
				_set_phase(Phase.SLAM)
		Phase.SLAM:
			var k := clampf(_t / 0.16, 0.0, 1.0)
			hand.position = _from.lerp(Vector3(_mark.x, _mark.y + 1.3, _mark.z + 2.6), k * k)
			if k >= 1.0:
				_land()
				_set_phase(Phase.REST)
		Phase.REST:
			if _t > 1.7:
				_set_phase(Phase.LIFT)
		Phase.LIFT:
			hand.position = _from + Vector3(0, HOVER_H * smoothstep(0.0, 1.0, _t / 0.9), 0)
			if _t >= 0.9:
				_set_phase(Phase.SEEK)
		Phase.LANE:
			var x := (reach.end.x + 6.0) * -_dir
			hand.position = hand.position.lerp(Vector3(x, 1.7, _lane + 1.5), 1.0 - exp(-6.0 * delta))
			hand.rotation.z = lerp_angle(hand.rotation.z, _dir * 1.25, 1.0 - exp(-6.0 * delta))
			_lane_mat.albedo_color = Color(1.0, 0.3, 0.05, 0.16 + 0.26 * (0.5 + 0.5 * sin(_t * 9.0)))
			if _t >= lane_time():
				_hit_this.clear()
				AudioBus.play_synth_at("grenade_throw", hand.global_position, 6.0, 0.4)
				_set_phase(Phase.SWEEP)
		Phase.SWEEP:
			hand.position.x += _dir * SWEEP_SPEED * delta
			_brush()
			if hand.position.x * _dir > reach.end.x + 4.0:
				hand.rotation.z = 0.0
				swept.emit(_lane)
				_set_phase(Phase.LIFT)
		Phase.STUNG:
			var k := smoothstep(0.0, 1.2, _t)
			hand.position = _from.lerp(REST_AT + Vector3(4, 10, 26), k)
			hand.rotation.z = lerp_angle(hand.rotation.z, 0.0, 0.1)
			if _t >= STUNG:
				hp.current_health = hp.max_health
				hp.invulnerable = false
				_set_phase(Phase.SEEK)
	# It is only in the way once it is down: in the air it is out of reach of feet.
	hand.collision_layer = (4 | PLAYER_ONLY) if phase == Phase.REST or phase == Phase.ASLEEP else 4
	_curl(delta)
	if phase != Phase.ASLEEP:
		_body.position.x = lerpf(_body.position.x, SEAT.x + clampf(hand.position.x * 0.45, -LEAN, LEAN), 1.0 - exp(-1.6 * delta))
	_pose_arm()

func _seek(delta: float) -> void:
	_prey = prey()
	if _prey == null:
		# Nobody in the open: it drifts back and drums its fingers in the air.
		_ring.visible = false
		_t = minf(_t, seek_time() * 0.5)
		var idle := Vector3(20.0 * sin(GameState.game_time() * 0.4), HOVER_H, 30.0)
		hand.position = hand.position.move_toward(idle, SEEK_SPEED * delta)
		_mark = Vector3(hand.position.x, 0, hand.position.z)
		return
	_ring.visible = true
	var at := to_local(_prey.global_position)
	var flat := Vector3(at.x, 0, at.z)
	_mark = Vector3(_mark.x, 0, _mark.z).move_toward(flat, SEEK_SPEED * delta)
	_mark.y = _surface(to_global(Vector3(_mark.x, at.y, _mark.z)))
	hand.position = hand.position.lerp(Vector3(_mark.x, _mark.y + HOVER_H, _mark.z + 2.6), 1.0 - exp(-5.0 * delta))
	_ring.position = _mark + Vector3(0, 0.12, 0)
	_ring.scale = Vector3.ONE * HIT_R * 1.7
	_ring_mat.albedo_color = Color(1.0, 0.65, 0.12, 0.3)
	if _t < seek_time() or Vector2(_mark.x - at.x, _mark.z - at.z).length() > ON_YOU:
		return
	_n += 1
	if sweeps and _n % 3 == 0:
		_start_lane(at)
	else:
		_set_phase(Phase.LOCK)
		_ring.position = _mark + Vector3(0, 0.12, 0)
		AudioBus.play_synth_at("charge", to_global(_mark), 2.0, 0.6)
		locked.emit(to_global(_mark))

func _land() -> void:
	var at := to_global(_mark)
	AudioBus.play_synth_at("explosion", at, 2.0, 0.45)
	AudioBus.play_synth_at("mech_step", at, 6.0, 0.35)
	GameState.shake_players(at, 70.0, 0.9)
	_dust(at)
	for p in GameState.living_players():
		var off := p.global_position - at
		var flat := Vector2(off.x, off.z).length()
		if flat > HIT_R or absf(off.y) > 3.0:
			continue
		var d := p.get_node_or_null("Damageable") as Damageable
		if d:
			d.apply_damage(HIT if flat < HIT_R * 0.6 else HIT * 0.5, self, false, at + Vector3.UP * 6.0, true)
		_throw(p, Vector3(off.x, 0, off.z), 9.0)
	_flatten(at)
	slammed.emit(at)

## Robots under the hand. The kill goes to whoever it was after.
func _flatten(at: Vector3) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		var r := e as Node3D
		if r == null or not r.is_inside_tree():
			continue
		var off := r.global_position - at
		if Vector2(off.x, off.z).length() > HIT_R + 0.8 or off.y > 4.0 or off.y < -1.5:
			continue
		_crush(r, at)

func _crush(r: Node3D, at: Vector3) -> void:
	var d := r.get_node_or_null("Damageable") as Damageable
	if d == null or d.current_health <= 0.0:
		return
	var by: Node = _prey if is_instance_valid(_prey) else GameState.primary_player()
	d.apply_damage(ROBOT_HIT, by, false, at + Vector3.UP * 6.0, true)
	if d.current_health <= 0.0:
		GameState.note_environmental_kill("hand", r.global_position)

func _throw(p: Node3D, dir: Vector3, v: float) -> void:
	if not ("velocity" in p):
		return
	var out := dir.normalized() if dir.length() > 0.2 else Vector3.RIGHT
	p.set("velocity", out * v + Vector3.UP * 5.0)

func _dust(at: Vector3) -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.82
	tm.outer_radius = 1.0
	ring.mesh = tm
	var mat := _mark_material()
	mat.albedo_color = Color(0.75, 0.66, 0.52, 0.5)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_position = at + Vector3.UP * 0.3
	ring.scale = Vector3(5, 3, 5)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(17, 1.5, 17), 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.7)
	tw.chain().tween_callback(ring.queue_free)

# ---------- brushing crumbs ----------

func _start_lane(at: Vector3) -> void:
	_lane = clampf(at.z, reach.position.y + SWEEP_W + 26.0, reach.end.y - SWEEP_W)
	_dir = 1.0 if at.x < 0.0 else -1.0
	_set_phase(Phase.LANE)
	_lane_mesh.scale.x = reach.size.x
	_lane_mesh.position = Vector3(0, 0.1, _lane)
	AudioBus.play_synth_ui("charge", -4.0, 0.5)

## Damage whoever the hand passes this tick, unless something solid stands
## between them and it.
func _brush() -> void:
	var x := hand.position.x
	for p in GameState.living_players():
		if _hit_this.has(p):
			continue
		var at := to_local(p.global_position)
		if absf(at.x - x) > 5.0 or absf(at.z - _lane) > SWEEP_W or at.y > 3.6 or at.y < -1.0:
			continue
		_hit_this[p] = true
		var chest := p.global_position + Vector3.UP * 1.0
		var q := PhysicsRayQueryParameters3D.create(chest, chest + Vector3(-_dir * 6.0, 0, 0), 1)
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue # behind the mug, a book, a brick
		var d := p.get_node_or_null("Damageable") as Damageable
		if d:
			d.apply_damage(SWEEP_HIT, self, false, chest - Vector3(_dir * 4.0, 0, 0), true)
		_throw(p, Vector3(_dir, 0, 0), 15.0)
	for e in get_tree().get_nodes_in_group("enemy"):
		var r := e as Node3D
		if r == null or _hit_this.has(r) or not r.is_inside_tree():
			continue
		var at := to_local(r.global_position)
		if absf(at.x - x) > 5.0 or absf(at.z - _lane) > SWEEP_W or at.y > 4.0 or at.y < -1.0:
			continue
		_hit_this[r] = true
		_crush(r, hand.global_position)

# ---------- being shot ----------

func _on_hand_hit(_amount: float, _source: Node) -> void:
	_knuckles.emission_energy_multiplier = 6.0

func _sting() -> void:
	hp.invulnerable = true
	hand.rotation.z = 0.0
	AudioBus.play_synth_ui("overlord_glitch", 0.0, 0.7)
	GameState.add_score(250)
	GameState.skirmish_event.emit(tr("IT PULLED ITS HAND BACK"), tr("Move while it shakes it off."))
	stung.emit()
	_set_phase(Phase.STUNG)

func _on_player_died() -> void:
	if phase in [Phase.ASLEEP, Phase.STUNG, Phase.WAKING]:
		return
	hand.rotation.z = 0.0
	_set_phase(Phase.LIFT)

# ---------- looking the part ----------

func _look_at_prey(delta: float) -> void:
	var want := 0.0 if phase == Phase.ASLEEP else 1.0
	_gaze = move_toward(_gaze, want, delta * 0.7)
	if _skel == null or _head < 0:
		return
	var target: Vector3 = _prey.global_position if is_instance_valid(_prey) else global_position
	_look = _look.lerp(target, 1.0 - exp(-2.5 * delta))
	var head := head_position()
	var to := (_look - head)
	var yaw := clampf(atan2(to.x, -to.z), -0.9, 0.9)
	var pitch := clampf(atan2(-to.y, Vector2(to.x, to.z).length()), 0.0, 0.75)
	# Asleep it hangs forward and to one side; awake it is looking for you.
	var nod := lerpf(0.55 + 0.03 * sin(_t * 0.9), pitch * 0.8, _gaze)
	var q := Quaternion(Vector3(1, 0, 0), nod) * Quaternion(Vector3(0, 1, 0), -yaw * _gaze + 0.25 * (1.0 - _gaze))
	_skel.set_bone_pose_rotation(_head, _skel.get_bone_rest(_head).basis.get_rotation_quaternion() * q)
	_eyes.global_position = head + Vector3(0, 0, -20)
	_eyes.light_energy = 7.0 * _gaze
	if _eye_mat:
		_eye_mat.emission_energy_multiplier = 0.55 * _gaze
	if _face:
		_face.set("blend_shapes/Angry", _gaze)
		_face.set("blend_shapes/Sad", 0.7 * (1.0 - _gaze))
	_knuckles.emission_energy_multiplier = lerpf(_knuckles.emission_energy_multiplier, 1.4 if phase == Phase.REST else 0.0, 1.0 - exp(-6.0 * delta))

func _curl(delta: float) -> void:
	# Spread flat to slap, half closed while it hunts, drumming when bored.
	var c := 0.0
	match phase:
		Phase.SEEK, Phase.LIFT, Phase.WAKING:
			c = 0.5
		Phase.LOCK:
			c = -0.12
		Phase.ASLEEP:
			c = 0.12
		Phase.STUNG:
			c = 0.9
	for i in _fingers.size():
		var drum := 0.25 * maxf(0.0, sin(_t * 7.0 - i * 0.8)) if phase == Phase.SEEK and _prey == null else 0.0
		_fingers[i].rotation.x = lerp_angle(_fingers[i].rotation.x, -(c + drum), 1.0 - exp(-10.0 * delta))

## The death screen's "Taken down by" name and its tip key (hud.gd DEATH_TIPS).
func _kill_label() -> String:
	return "NIGHT SHIFT"
