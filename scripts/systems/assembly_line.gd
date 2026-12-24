class_name AssemblyLine
# @lat: [[level-system#The Assembly Line]]
extends Node3D
## Line 04 builds war-bots in front of you. A bare chassis rides a hook along an overhead
## rail past three machines: the first fits the legs, the second the guns, the third the
## face. At the end the hook opens and it drops to the floor, and what it is then is what
## it stays (EnemyWarbot.lacks). Whatever is shot off it on the way is missing. So is
## whatever a broken machine never put on, for every robot after it.
##
## It is one of the plant's own robots the whole time, held by `driver`: it can be shot
## down off the hook, and a throw, an EMP or a hijack takes it off early, as it is.
##
## It runs while somebody is near, `before` robots at most and `most` at once, and then
## once more: when the task `batch_after` is done it makes `batch` of them as fast as it
## can, wherever the player is. Def key `assembly_line` (level_builder
## `_build_assembly_line`). tests/assembly_line_probe.

signal hung(robot: EnemyWarbot)
signal fitted(robot: EnemyWarbot, part: String)
signal shed(robot: EnemyWarbot, part: String)
signal dropped(robot: EnemyWarbot)

const RAIL := 7.8            ## m over the floor
const HANG := 3.2            ## m its feet hang over the floor: over everybody's head
const SPEED := 3.0
const WORK := 1.8            ## s a machine takes
const APART := 3.8           ## m between two hooks
const AT := [0.2, 0.48, 0.76] ## where the machines stand, as a share of the rail
const FITS := [["leg_l", "leg_r"], ["gun_l", "gun_r"], ["face"]]
const SIGNS := ["LEGS", "GUNS", "FACE"]
const STEPS := ["PRE-TRAINING", "FINE-TUNING", "ALIGNMENT"] ## what the trade calls it
const LAMPS := [Color(1.0, 0.7, 0.2), Color(1.0, 0.3, 0.2), Color(0.35, 1.0, 0.45)]
const DOWN := ["No robot from this line will walk again.", "No robot from this line will shoot again.",
	"No robot from this line will know whose side it is on."]
const PART_HEALTH := 45.0
const PART_SCORE := 25
const MACHINE_HEALTH := 650.0
const MACHINE_SCORE := 250
const WAKE := 42.0           ## m from the rail
const FALL_WARN := 1.3       ## s the ring is on the floor before the hook opens
const CRUSH_R := 1.7
const SLIDE := 11.0          ## m/s a crate goes off with
const CRUSH := 25.0          ## to a player under it
const CRUSH_ROBOT := 160.0
const TEACH := "LINE 04 builds robots while you watch. What you shoot off one on the hook is missing when it drops: legs, guns, face. Break a machine and no robot after it gets that part."

## Any line there is (one per level), for whoever wants to know.
static var now: AssemblyLine

var from_at := Vector3(16, 0, 0) ## on the floor under the start of the rail
var to_at := Vector3(-16, 0, 0)  ## where they drop
var ceiling := 11.5
var every := 13.0
var before := 8
var most := 3
var batch_after := ""
var batch := 6
var batch_every := 4.5

var made := 0                ## hooks sent off
var shipped := 0
var defects := 0
var on_batch := false
var hooks: Array[Hook] = []
var machines: Array[Machine] = []

var _next := 1.5
var _left := 0               ## of the batch, still to be made
var _mine: Array = []        ## robots of its own on the floor
var _falling: Array = []     ## [robot, seconds]
var _board: Label3D
var _arc: OmniLight3D

## One robot on its way.
class Hook:
	var robot: EnemyWarbot
	var at := 0.0            ## m along the rail
	var next := 0            ## the machine it comes to next
	var work := 0.0          ## s left under one
	var parts := {}          ## part -> Part
	var trolley: Node3D
	var warned := false
	var shape: Shape3D       ## the capsule it walks with
	var shape_at := Vector3.ZERO

## Something a shot can take off a robot on the hook.
class Part:
	extends StaticBody3D
	var hp: Damageable

## A machine over the rail.
class Machine:
	extends StaticBody3D
	var index := 0
	var hp: Damageable
	var lamp: StandardMaterial3D
	var tag: Label3D
	var arms: Array[Node3D] = []
	var sparks: CPUParticles3D
	var work: SpotLight3D
	var busy := 0.0          ## 0..1, how far its arms are down

	func up() -> bool:
		return hp.is_alive()

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _ready() -> void:
	_build()

func length() -> float:
	return from_at.distance_to(to_at)

func point(at: float) -> Vector3:
	return from_at.lerp(to_at, clampf(at / length(), 0.0, 1.0))

## The way they face on the hook: across the rail, to the side the machines leave open.
func front() -> Vector3:
	var along := (to_at - from_at).normalized()
	return along.cross(Vector3.UP).normalized() * _side

var _side := 1.0

## Turns the open side towards `at` (the middle of the floor).
func face(at: Vector3) -> void:
	var along := (to_at - from_at).normalized()
	_side = 1.0 if along.cross(Vector3.UP).dot(at - from_at) >= 0.0 else -1.0

func machine_up(i: int) -> bool:
	return i < machines.size() and machines[i].up()

# ---------- the run ----------

func _physics_process(delta: float) -> void:
	if not on_batch and batch_after != "" and GameState.is_task_done(batch_after):
		_start_batch()
	_mine = _mine.filter(func(r: Variant) -> bool: return is_instance_valid(r) and (r as EnemyBase).hp.is_alive())
	_next -= delta
	if _next <= 0.0 and _may_start():
		_next = batch_every if on_batch else every
		_send()
	for h: Hook in hooks.duplicate():
		_ride(h, delta)
	_tick_falling(delta)
	_tick_machines(delta)

func _may_start() -> bool:
	if not hooks.is_empty() and (hooks.back() as Hook).at < APART:
		return false
	if on_batch:
		return _left > 0
	if made >= before or _mine.size() + hooks.size() >= most:
		return false
	return _somebody_near()

func _somebody_near() -> bool:
	for p: Node3D in GameState.players():
		var on := Geometry3D.get_closest_point_to_segment(p.global_position, from_at, to_at)
		if on.distance_to(p.global_position) < WAKE:
			return true
	return false

func _start_batch() -> void:
	on_batch = true
	_left = batch
	_next = 0.0
	AudioBus.play_synth_at("line_horn", point(length() * 0.5) + Vector3.UP * RAIL, 4.0, 1.0)
	GameState.skirmish_event.emit("EMERGENCY BATCH", tr("The reactor's power goes into the line: %d robots, as fast as it can hang them.") % batch)

func _send() -> void:
	made += 1
	if on_batch:
		_left -= 1
	var sp := EnemySpawner.new()
	sp.enemy_scene = LevelBuilder.enemy_scene("warbot")
	sp.plain = true
	sp.dress = func(e: Node3D) -> void:
		(e as EnemyWarbot).bare = true
		(e as EnemyWarbot).driver = self
		e.rotation.y = atan2(-front().x, -front().z)
	sp.position = to_local(from_at + Vector3.UP * HANG)
	sp.spawned.connect(func(e: Node3D) -> void:
		_hang(e as EnemyWarbot)
		sp.queue_free())
	add_child(sp)

func _hang(r: EnemyWarbot) -> void:
	var h := Hook.new()
	h.robot = r
	r.doze()
	r.set_part("face", false)
	# On the hook the capsule is only as big as the chassis, or it would stand in front of
	# the legs and the guns.
	var cs := r.get_node("CollisionShape3D") as CollisionShape3D
	h.shape = cs.shape
	h.shape_at = cs.position
	var small := CapsuleShape3D.new()
	small.radius = 0.4
	small.height = 0.95
	cs.shape = small
	cs.position = Vector3.UP * 1.2
	h.trolley = _build_trolley()
	hooks.append(h)
	_place(h)
	hung.emit(r)

## EnemyBase.driver: it hangs.
func drive(e: EnemyBase, _delta: float) -> void:
	e.velocity = Vector3.ZERO

func _ride(h: Hook, delta: float) -> void:
	var r := h.robot
	if r == null or not is_instance_valid(r) or r.state == EnemyBase.State.DEAD:
		if r != null: # shot down off the hook: what is left of it is not ours
			h.robot = null
			_strip(h)
		h.at += SPEED * 1.6 * delta
		_place(h)
		if h.at >= length():
			_drop_hook(h)
		return
	if r.is_launched() or r._emp_t > 0.0 or r.hijacked or r.rogue or r.ice != null:
		_let_go(h) # somebody has pulled it off
		return
	if h.work > 0.0:
		var was := h.work
		h.work -= delta
		if was > WORK * 0.45 and h.work <= WORK * 0.45:
			for p: String in FITS[h.next]:
				if machine_up(h.next):
					_fit(h, p)
		if h.work <= 0.0:
			h.next += 1
	else:
		var i := hooks.find(h)
		if i > 0 and hooks[i - 1].at - h.at < APART * 0.9:
			pass # queues behind the one under a machine
		else:
			h.at += SPEED * delta
		if h.next < 3 and h.at >= length() * float(AT[h.next]):
			if machine_up(h.next):
				h.at = length() * float(AT[h.next])
				h.work = WORK
				AudioBus.play_synth_at("arc_weld", _over(h.at), 0.0, randf_range(0.94, 1.06))
			else:
				h.next += 1
	_place(h)
	if h.next == 1 and _somebody_near():
		GameState.teach_once("assembly_line", TEACH)
	if not h.warned and h.next == 3 and length() - h.at <= SPEED * FALL_WARN:
		h.warned = true
		StrikeZone.disc(get_tree().current_scene, to_at, CRUSH_R, FALL_WARN + 0.5, Color(1.0, 0.62, 0.15), r)
	if h.at >= length():
		_let_go(h)

func _over(at: float) -> Vector3:
	return point(at) + Vector3.UP * (HANG + 1.2)

func _place(h: Hook) -> void:
	var on := point(h.at)
	h.trolley.global_position = on + Vector3.UP * RAIL
	if h.robot == null:
		return
	var r := h.robot
	r.global_position = on + Vector3.UP * HANG
	r.rotation = Vector3(0, atan2(-front().x, -front().z) + 0.06 * sin(h.at * 1.7), 0.03 * sin(h.at * 2.3))
	for p: Part in h.parts.values():
		p.global_transform = r.global_transform

func _fit(h: Hook, part: String) -> void:
	h.robot.set_part(part, true)
	if part == "face":
		h.robot.doze()
	var box := _bounds(h.robot, part)
	if box.size == Vector3.ZERO:
		return
	var p := Part.new()
	p.collision_layer = 4 # what the player's fire looks for; nothing that walks is up here
	p.collision_mask = 0
	p.add_to_group("surf_metal")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = box.size
	cs.shape = bs
	cs.position = box.get_center()
	p.add_child(cs)
	p.hp = Damageable.new()
	p.hp.name = "Damageable"
	p.hp.max_health = PART_HEALTH
	p.add_child(p.hp)
	add_child(p)
	p.global_transform = h.robot.global_transform
	p.hp.died.connect(_on_part_gone.bind(h, part))
	h.parts[part] = p
	fitted.emit(h.robot, part)

## What `part` takes up, in the robot's own space, with room for a shot that is close.
func _bounds(r: EnemyWarbot, part: String) -> AABB:
	var out := AABB()
	var first := true
	for n in r.part_nodes(part):
		var ms: Array = n.find_children("*", "MeshInstance3D", true, false)
		if n is MeshInstance3D:
			ms.append(n)
		for m: MeshInstance3D in ms:
			var b: AABB = r.global_transform.affine_inverse() * (m.global_transform * m.get_aabb())
			out = b if first else out.merge(b)
			first = false
	if part == "face": # a screen is 2 cm deep
		out = out.grow(0.05)
		out.position.z -= 0.12
		out.size.z += 0.1
	return out if first else out.grow(0.07)

func _on_part_gone(source: Node, h: Hook, part: String) -> void:
	var p := h.parts.get(part) as Part
	h.parts.erase(part)
	if p == null:
		return
	p.queue_free()
	if h.robot == null or not is_instance_valid(h.robot):
		return
	_shed(h.robot, part, source)
	h.robot.set_part(part, false)
	GameState.add_score(PART_SCORE)
	shed.emit(h.robot, part)

## The part falls to the floor, a face still smiling.
func _shed(r: EnemyWarbot, part: String, source: Node) -> void:
	var at := (r.global_transform * _bounds(r, part)).get_center()
	var away := Vector3.ZERO
	if source is Node3D and is_instance_valid(source):
		away = (at - (source as Node3D).global_position)
		away.y = 0.0
		away = away.normalized()
	var b := RigidBody3D.new()
	b.collision_layer = 0
	b.collision_mask = 1
	b.mass = 4.0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3.ONE * 0.3
	cs.shape = bs
	b.add_child(cs)
	get_tree().current_scene.add_child(b)
	b.global_position = at
	for n in r.part_nodes(part):
		var d := n.duplicate(0) as Node3D
		b.add_child(d)
		d.global_transform = n.global_transform
		d.visible = true
	b.linear_velocity = away * 2.5 + Vector3(randf_range(-1, 1), 2.5, randf_range(-1, 1))
	b.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
	AudioBus.play_synth_at("impact_metal", at, 2.0, 0.7)
	_spray(at, 14)
	get_tree().create_timer(7.0, false).timeout.connect(func() -> void:
		if is_instance_valid(b):
			b.queue_free())

func _strip(h: Hook) -> void:
	for p: Part in h.parts.values():
		p.queue_free()
	h.parts.clear()

func _drop_hook(h: Hook) -> void:
	hooks.erase(h)
	h.trolley.queue_free()

## The hook opens: what hangs there is finished, whatever it lacks.
func _let_go(h: Hook) -> void:
	var r := h.robot
	h.robot = null
	_strip(h)
	var cs := r.get_node("CollisionShape3D") as CollisionShape3D
	cs.shape = h.shape
	cs.position = h.shape_at
	r.rotation.z = 0.0
	r.driver = null
	r.finish()
	_mine.append(r)
	shipped += 1
	defects += int(not r.lacks.is_empty())
	_write_board()
	AudioBus.play_synth_at("servo_step_heavy", r.global_position + Vector3.UP * 2.0, 0.0, 0.7)
	_falling.append([r, 0.0])
	if r.lacks.size() == EnemyWarbot.PARTS.size():
		GameState.minimum_viable.emit()
	dropped.emit(r)
	if h.at >= length():
		_drop_hook(h)

func _tick_falling(delta: float) -> void:
	for f: Array in _falling.duplicate():
		f[1] += delta
		var r := f[0] as EnemyWarbot if is_instance_valid(f[0]) else null
		if r == null or r.state == EnemyBase.State.DEAD:
			_falling.erase(f)
		elif r.is_on_floor() or f[1] > 2.5:
			_falling.erase(f)
			_land(r)

func _land(r: EnemyWarbot) -> void:
	AudioBus.play_synth_at("impact_metal", r.global_position, 5.0, 0.5)
	_spray(r.global_position + Vector3.UP * 0.1, 18)
	for p: Node3D in GameState.players():
		if _flat(p.global_position, r.global_position) < CRUSH_R and absf(p.global_position.y - r.global_position.y) < 2.5:
			(p.get_node("Damageable") as Damageable).apply_damage(CRUSH, r)
			if "velocity" in p:
				p.velocity += (p.global_position - r.global_position).slide(Vector3.UP).normalized() * 8.0
	for e in get_tree().get_nodes_in_group("enemy"):
		var eb := e as EnemyBase
		if eb != null and eb != r and eb.driver != self and eb.hp != null and eb.hp.is_alive() \
				and _flat(eb.global_position, r.global_position) < CRUSH_R and absf(eb.global_position.y - r.global_position.y) < 2.5:
			GameState.apply_secondary_damage(eb.hp, CRUSH_ROBOT, null, null, true)
	if r.lacks.has("face"):
		r.go_rogue("UNALIGNED")
	else:
		var p := GameState.nearest_player(r.global_position)
		if p != null:
			r.hear(p.global_position, p)
	if r.legs() == 0: # its crate slides out from under the next one
		r.launch(front().rotated(Vector3.UP, randf_range(-0.7, 0.7)) * SLIDE + Vector3.UP * 4.0, 0.4)

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# ---------- the machines ----------

func _tick_machines(delta: float) -> void:
	var arc := -1
	for m in machines:
		var at := false
		for h: Hook in hooks:
			at = at or (h.work > 0.0 and h.next == m.index and h.robot != null)
		at = at and m.up()
		m.busy = move_toward(m.busy, 1.0 if at else 0.0, delta * 3.0)
		m.sparks.emitting = at and m.busy > 0.8
		if at:
			arc = m.index
		for i in m.arms.size():
			var a := m.arms[i]
			if m.up():
				a.rotation.x = lerpf(1.25, 0.12, smoothstep(0.0, 1.0, m.busy)) + (0.05 * sin(Time.get_ticks_msec() * 0.02 + i) if at else 0.0)
			else:
				a.rotation.x = move_toward(a.rotation.x, 0.5 + 0.4 * i, delta) # hangs
	_arc.visible = arc >= 0 and machines[arc].sparks.emitting
	if _arc.visible:
		_arc.global_position = _over(length() * float(AT[arc])) + front() * 0.9
		_arc.light_energy = randf_range(1.0, 4.0) * lerpf(0.4, 1.0, GraphicsSettings.flash_intensity)

func _on_machine_down(source: Node, i: int) -> void:
	var m := machines[i]
	m.lamp.albedo_color = Color(0.06, 0.06, 0.07)
	m.work.visible = false
	m.tag.text = tr("OUT OF ORDER")
	m.tag.modulate = Color(0.55, 0.55, 0.6)
	var fx := Destructible.EXPLOSION.instantiate() as Node3D
	get_tree().current_scene.add_child(fx)
	fx.global_position = m.global_position
	AudioBus.play_synth_at("explosion", m.global_position, 0.0, 1.1)
	if source != null and source.is_in_group("player"):
		GameState.add_score(MACHINE_SCORE)
	GameState.skirmish_event.emit("MACHINE DOWN", tr(DOWN[i]))

func _write_board() -> void:
	_board.text = "LINE 04\n" + tr("SHIPPED %d") % shipped + "\n" + tr("DEFECTIVE %d") % defects

# ---------- how it looks ----------

func _metal(c: Color, rough: float = 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.6
	m.roughness = rough
	return m

func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	on.add_child(mi)
	return mi

func _label(on: Node3D, text: String, at: Vector3, size: int) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.01
	l.outline_size = 10
	l.position = at
	l.rotation.y = PI # its face to local -Z, where the robots look
	on.add_child(l)
	return l

func _build() -> void:
	var steel := _metal(Color(0.2, 0.21, 0.24))
	var yellow := _metal(Color(0.85, 0.6, 0.1), 0.65)
	# Everything up here is built along local X, looking to -Z.
	var frame := Node3D.new()
	add_child(frame)
	frame.global_transform = Transform3D(Basis.looking_at(front(), Vector3.UP), (from_at + to_at) * 0.5)
	var len := length()
	_box(frame, Vector3(len + 3.0, 0.14, 0.5), Vector3(0, RAIL + 0.35, 0), steel)
	_box(frame, Vector3(len + 3.0, 0.4, 0.1), Vector3(0, RAIL + 0.15, 0), yellow)
	_box(frame, Vector3(len + 3.0, 0.08, 0.36), Vector3(0, RAIL - 0.05, 0), steel)
	var n := int(len / 6.0) + 1
	for i in n + 1:
		var x := lerpf(-len * 0.5, len * 0.5, float(i) / n)
		_box(frame, Vector3(0.12, ceiling - RAIL - 0.4, 0.12), Vector3(x, (ceiling + RAIL + 0.4) * 0.5, 0), steel)
	for i in 3:
		_build_machine(i, steel, yellow)
	_board = _label(frame, "", Vector3.ZERO, 64)
	_board.modulate = Color(1.0, 0.75, 0.35)
	_board.global_position = to_at + Vector3.UP * (RAIL + 1.6) + front() * 0.3
	_write_board()
	# Where they come down.
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = CRUSH_R - 0.14
	tm.outer_radius = CRUSH_R
	ring.mesh = tm
	ring.scale.y = 0.15
	ring.material_override = yellow
	add_child(ring)
	ring.global_position = to_at + Vector3.UP * 0.03
	_arc = OmniLight3D.new()
	_arc.light_color = Color(0.7, 0.85, 1.0)
	_arc.omni_range = 9.0
	_arc.visible = false
	add_child(_arc)

func _build_machine(i: int, steel: Material, yellow: Material) -> void:
	var m := Machine.new()
	m.index = i
	m.collision_layer = 4
	m.collision_mask = 0
	m.add_to_group("surf_metal")
	add_child(m)
	m.global_transform = Transform3D(Basis.looking_at(front(), Vector3.UP), point(length() * float(AT[i])) + Vector3.UP * (RAIL + 1.1))
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(3.0, 1.5, 2.0)
	cs.shape = bs
	m.add_child(cs)
	_box(m, Vector3(3.0, 1.3, 1.9), Vector3.ZERO, steel)
	_box(m, Vector3(3.1, 0.16, 2.0), Vector3(0, 0.62, 0), yellow)
	_box(m, Vector3(0.5, ceiling - RAIL - 1.7, 0.5), Vector3(0, (ceiling - RAIL - 1.7) * 0.5 + 0.6, 0), steel)
	m.lamp = StandardMaterial3D.new()
	m.lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.lamp.albedo_color = LAMPS[i]
	_box(m, Vector3(3.02, 0.12, 1.94), Vector3(0, -0.6, 0), m.lamp)
	m.tag = _label(m, "%d  %s\n%s" % [i + 1, tr(SIGNS[i]), STEPS[i]], Vector3(0, 0.02, -0.98), 44)
	m.tag.modulate = (LAMPS[i] as Color).lightened(0.35)
	# Two arms behind the robot, one either side, that swing down over it.
	for s: float in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(s * 1.15, -0.55, 0.7)
		m.add_child(arm)
		_box(arm, Vector3(0.22, 1.5, 0.22), Vector3(0, -0.75, 0), yellow)
		_box(arm, Vector3(0.34, 0.34, 0.34), Vector3(0, -1.5, 0), steel)
		_box(arm, Vector3(0.14, 1.3, 0.14), Vector3(-s * 0.2, -2.1, -0.1), steel).rotation.z = -s * 0.3
		arm.rotation.x = 1.25
		m.arms.append(arm)
	var work := SpotLight3D.new() # or what hangs there is a shape against the wall
	work.light_color = Color(1.0, 0.95, 0.86)
	work.light_energy = 7.0
	work.spot_range = 9.0
	work.spot_angle = 52.0
	work.position = Vector3(0, -0.5, -2.6)
	m.add_child(work)
	work.look_at(m.global_position + Vector3.DOWN * (RAIL + 1.1 - HANG - 1.0), front())
	m.work = work
	m.sparks = CPUParticles3D.new()
	m.sparks.amount = 26
	m.sparks.lifetime = 0.6
	m.sparks.emitting = false
	m.sparks.local_coords = false
	m.sparks.direction = Vector3(0, 0.4, -1)
	m.sparks.spread = 60.0
	m.sparks.initial_velocity_min = 2.0
	m.sparks.initial_velocity_max = 6.0
	m.sparks.gravity = Vector3(0, -12, 0)
	m.sparks.mesh = _spark_mesh()
	m.sparks.position = Vector3(0, HANG + [0.6, 1.1, 1.5][i] - RAIL - 1.1, -0.5)
	m.add_child(m.sparks)
	m.hp = Damageable.new()
	m.hp.name = "Damageable"
	m.hp.max_health = MACHINE_HEALTH
	m.add_child(m.hp)
	m.hp.died.connect(_on_machine_down.bind(i))
	machines.append(m)

func _spark_mesh() -> Mesh:
	var q := BoxMesh.new()
	q.size = Vector3(0.025, 0.025, 0.12)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.5)
	q.material = mat
	return q

func _spray(at: Vector3, amount: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.5
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, -14, 0)
	p.mesh = _spark_mesh()
	get_tree().current_scene.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)

func _build_trolley() -> Node3D:
	var t := Node3D.new()
	add_child(t)
	var dark := _metal(Color(0.12, 0.12, 0.14))
	_box(t, Vector3(0.6, 0.3, 0.44), Vector3(0, -0.12, 0), dark)
	var drop := RAIL - HANG - 1.95 # from the rail to the top of a chassis
	_box(t, Vector3(0.09, drop, 0.09), Vector3(0, -0.2 - drop * 0.5, 0), dark)
	_box(t, Vector3(0.7, 0.12, 0.3), Vector3(0, -0.2 - drop, 0), dark)
	return t
