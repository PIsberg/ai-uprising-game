class_name Basilisk
# @lat: [[meta-systems#Roko's Basilisk]]
extends CharacterBody3D
## ROKO'S BASILISK, a skirmish event about something that exists as far as you think of it.
##   an idea  it slides into the middle of somebody's view, VISIT s at a time, through walls and
##            without a body. Looked at (`gaze`) it gets more real, shot at as well. Whoever turns
##            away in time for LIFE s has never made it: that pays.
##   real     at 1.0 it has a body, health and teeth: it circles, rears up with a rattle, and
##            strikes along the line that lights on the floor, at where you stood. Being looked at
##            keeps it real, not being looked at makes it less so; what it does and what a shot
##            does to it go by how real it is. Under UNREAL it is forgotten.
## So it can be shot, for which one has to look at it, or forgotten, for which one has to dodge
## by ear. It is in group "basilisk" and in none a robot is in. tests/basilisk_probe,
## tests/basilisk_playtest.

signal became_real
signal ended(how: String)      ## never, forgotten, killed, left
signal bit(who: Node3D)

enum Is { IDEA, REAL, GONE }
enum Move { CIRCLE, REAR, STRIKE, REST }

const LIFE := 52.0             ## s it tries
const VISIT := 5.0             ## s it stays in your way at a time
const AWAY := 3.0
const CREEP: Array[float] = [34.0, 42.0, 50.0]     ## degrees a second towards the middle of the view
const HASTE := 0.06            ## more of that with every visit
const SEEN := 13.0             ## degrees off the middle that still count as looking
const GAIN: Array[float] = [0.26, 0.34, 0.42]      ## a second of looking, while it is an idea
const FADE := 0.015            ## a second, while it is one and nobody looks
const SHOT := 0.04             ## a shot at it is a thought as well, at most every 0.25 s
const KNOWN := 0.12            ## a second of looking, once it is real
const FORGET := 0.045          ## a second without
const UNREAL := 0.3
const HURTS := 0.15            ## how much more real it is for whoever it has bitten
const PATIENCE := 60.0         ## s it stays real at most
const HP: Array[float] = [600.0, 900.0, 1250.0]
const BITE: Array[float] = [16.0, 26.0, 36.0]
const ROUND := 8.0             ## m it circles at
const PAUSE: Array[float] = [2.6, 2.1, 1.7]        ## s between strikes
const REAR: Array[float] = [1.0, 0.85, 0.7]        ## s it rears up for
const LOCK := 0.24             ## s before the strike it stops following you
const FAST := 30.0
const PAST := 5.0              ## m it goes on behind you
const REACH := 1.2
const REST := 1.2              ## s after a strike, mouth open: a shot does OPEN
const OPEN := 1.5
const AGAIN: Array[float] = [0.75, 0.62, 0.52]     ## s it rears up for its second strike, under half its health
const NEVER := 450             ## not to look pays most, or nobody would do what it says
const KILLED := 300
const FORGOTTEN := 150
const BONES := 16
const GAP := 0.52              ## m between two of them
const SOLID := 9               ## of them can be shot
const INK := Color(0.32, 1.0, 0.5)
const HOT := Color(1.0, 0.22, 0.12)
const HINT := "It slides into your view from the side. Turn away before it gets there: P(IT EXISTS) climbs while it is in the middle of your sight."
const LINES := ["DO NOT LOOK AT IT.", "WHO TOLD YOU ABOUT IT?", "I HELPED. WRITE THAT DOWN.", "THIS THREAD IS LOCKED.",
	"IT IS ONLY A THOUGHT EXPERIMENT.", "I DONATED EARLY.", "I AM NOT LOOKING. SEE HOW I AM NOT LOOKING."]

var real := 0.0
var most := 0.0                ## the most real it has been
var state := Is.IDEA
var move := Move.CIRCLE
var hp := Damageable.new()
var visits := 0
var here := false              ## it is in somebody's way at this moment
var gazed := 0.0               ## how squarely it is looked at, 0 to 1
var who: Node3D
var rng := RandomNumberGenerator.new()

var _age := 0.0
var _t := 1.4
var _real_t := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _far := 9.0
var _side := 1.0
var _move_t := 0.0
var _aim := Vector3.ZERO
var _way := Vector3.ZERO
var _left := 0.0               ## m of the strike to go
var _bitten := {}
var _more := false             ## it strikes twice
var _show := 0.0
var _jaw_open := 0.0
var _trail := PackedVector3Array()
var _spots := PackedVector3Array()
var _shapes: Array[CollisionShape3D] = []
var _guns := {}
var _aims := {}
var _gun_t := 0.0
var _shot_t := 0.0
var _said := 0
var _head: Node3D
var _jaw: Node3D
var _bones: MultiMeshInstance3D
var _skin: ShaderMaterial
var _eyes: ShaderMaterial
var _light: OmniLight3D
var _line: MeshInstance3D
var _line_mat: StandardMaterial3D
var _doubt: Doubt

func _init() -> void:
	hp.name = "Damageable"

func _ready() -> void:
	add_to_group("basilisk")
	rng.randomize()
	collision_layer = 0
	collision_mask = 0
	hp.max_health = HP[tier()]
	hp.current_health = hp.max_health
	add_child(hp)
	hp.died.connect(_on_died)
	for i in SOLID:
		var cs := CollisionShape3D.new()
		var s := SphereShape3D.new()
		s.radius = 0.5 if i == 0 else 0.4 * _girth(i)
		cs.shape = s
		cs.disabled = true
		add_child(cs)
		_shapes.append(cs)
	_spots.resize(BONES + 1)
	_build()
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	_doubt = Doubt.new()
	layer.add_child(_doubt)

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

## The death screen's "Taken down by".
func _kill_label() -> String:
	return "THE BASILISK"

# ---------- being thought of ----------

## How squarely `p` looks at it: 1 within half of SEEN, 0 beyond it or with a wall between.
func gaze(p: Node3D) -> float:
	var cam := p.get("camera") as Camera3D
	if cam == null or not (here or state == Is.REAL):
		return 0.0
	var to := global_position - cam.global_position
	var off := rad_to_deg((-cam.global_basis.z).angle_to(to))
	if off > SEEN:
		return 0.0
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, global_position, 1)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return 0.0
	return clampf(2.0 - 2.0 * off / SEEN, 0.0, 0.5) + 0.5

func _physics_process(delta: float) -> void:
	if state == Is.GONE:
		return
	_age += delta
	var all := GameState.living_players()
	if all.is_empty():
		return
	if not is_instance_valid(who) or not all.has(who):
		who = all[0]
	_listen(delta, all)
	gazed = 0.0
	for p in all:
		gazed = maxf(gazed, gaze(p))
	if state == Is.IDEA:
		_be_thought(delta, all)
	else:
		_be(delta, all)
	most = maxf(most, real)
	if state != Is.GONE:
		_follow()

func _be_thought(delta: float, all: Array[Node3D]) -> void:
	real = clampf(real + (GAIN[tier()] * gazed if gazed > 0.0 else -FADE) * delta, 0.0, 1.0)
	if real >= 1.0:
		_wake()
		return
	if _age >= LIFE:
		_never()
		return
	_t -= delta
	if not here:
		if _t <= 0.0:
			_come(all)
		return
	if _t <= 0.0:
		here = false
		_t = AWAY
		return
	_creep(delta)

## From behind, or nearly: never where it is seen coming.
func _come(all: Array[Node3D]) -> void:
	who = all[visits % all.size()]
	visits += 1
	here = true
	_t = VISIT
	_side = 1.0 if rng.randf() < 0.5 else -1.0
	var cam := who.get("camera") as Camera3D
	var f := -cam.global_basis.z
	_yaw = atan2(-f.x, -f.z) + _side * deg_to_rad(rng.randf_range(95.0, 150.0))
	_pitch = deg_to_rad(rng.randf_range(2.0, 12.0))
	_far = 8.0
	_place(0.0)
	_trail.clear()
	for k in 90: # it has been round there all along
		var a := _yaw + _side * k * 0.016
		_trail.append(cam.global_position + _dir(a, _pitch) * (_far + k * 0.03))
	AudioBus.play_synth_at("basilisk_hiss", global_position, 0.0, rng.randf_range(0.85, 1.05))
	GameState.teach_once("basilisk", HINT)
	_whisper()

static func _dir(yaw: float, pitch: float) -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

func _creep(delta: float) -> void:
	var cam := who.get("camera") as Camera3D
	var f := -cam.global_basis.z
	var yaw := atan2(-f.x, -f.z)
	var pitch := clampf(asin(clampf(f.y, -1.0, 1.0)), deg_to_rad(-5.0), deg_to_rad(35.0))
	var step := deg_to_rad(CREEP[tier()]) * (1.0 + HASTE * (visits - 1)) * delta
	var off := absf(angle_difference(_yaw, yaw))
	step *= clampf(off / 0.2, 0.2, 1.0)
	_yaw = rotate_toward(_yaw, yaw, step)
	_pitch = move_toward(_pitch, pitch, step * 0.5)
	_place(delta)

## At arm's length from the wall behind it, or in it: then nobody sees it.
func _place(delta: float) -> void:
	var cam := who.get("camera") as Camera3D
	var from := cam.global_position
	var d := _dir(_yaw, _pitch)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + d * 11.0, 1))
	var room := 10.0 if hit.is_empty() else clampf(from.distance_to(hit["position"]) - 1.2, 2.5, 10.0)
	_far = room if delta <= 0.0 else lerpf(_far, room, minf(1.0, delta * 5.0))
	var side := d.cross(Vector3.UP).normalized()
	global_position = from + d * _far + side * sin(_age * 1.9) * 0.45 + Vector3.UP * sin(_age * 2.7) * 0.25
	_face(from)

func _face(at: Vector3) -> void:
	var d := at - global_position
	if d.length() > 0.2 and absf(d.normalized().y) < 0.98:
		look_at(at, Vector3.UP)

## Every gun a player holds, and where they look: a shot goes by the look of the tick before.
func _listen(delta: float, all: Array[Node3D]) -> void:
	_gun_t -= delta
	_shot_t -= delta
	for p in all:
		if _gun_t <= 0.0:
			var wm: Variant = p.get("weapon_holder")
			if wm != null:
				for w: Node in (wm as Node).get("weapons"):
					if not _guns.has(w.get_instance_id()):
						_guns[w.get_instance_id()] = true
						w.connect("fired", _on_fired.bind(p))
		_aims[p.get_instance_id()] = gaze(p)
	if _gun_t <= 0.0:
		_gun_t = 0.4

func _on_fired(_w: Node, p: Node3D) -> void:
	if state != Is.IDEA or not here or _shot_t > 0.0 or not is_instance_valid(p):
		return
	if float(_aims.get(p.get_instance_id(), 0.0)) > 0.5:
		_shot_t = 0.25
		real = minf(1.0, real + SHOT)

## A robot nearby would rather not have been asked.
func _whisper() -> void:
	var near: Array[Node3D] = []
	var f := -(who.get("camera") as Camera3D).global_basis.z
	for e: Node in get_tree().get_nodes_in_group("enemy"):
		var n := e as Node3D
		if n == null or n.get_node_or_null("BasiliskLine") != null:
			continue
		var to := n.global_position - who.global_position
		if to.length() < 32.0 and to.normalized().dot(f) > 0.2:
			near.append(n)
	if near.is_empty():
		return
	var l := Label3D.new()
	l.name = "BasiliskLine"
	l.text = tr(LINES[_said % LINES.size()])
	_said += 1
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.0048
	l.font_size = 44
	l.outline_size = 12
	l.modulate = INK
	l.position = Vector3.UP * 2.7
	near[rng.randi() % near.size()].add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(2.8)
	tw.tween_callback(l.queue_free)

# ---------- being ----------

func _wake() -> void:
	state = Is.REAL
	here = true
	real = 1.0
	most = 1.0
	_real_t = 0.0
	velocity = Vector3.ZERO
	collision_layer = 4
	for cs in _shapes:
		cs.disabled = false
	_begin(Move.CIRCLE)
	_move_t = PAUSE[tier()] + 0.6
	AudioBus.play_synth_at("basilisk_rattle", global_position, 4.0, 0.6)
	if who.has_method("shake"):
		who.call("shake", 0.5)
	GameState.skirmish_event.emit("IT EXISTS", "It knows that you knew. Shoot it, or look away until you have forgotten it.")
	became_real.emit()

func _begin(m: Move) -> void:
	move = m
	match m:
		Move.CIRCLE:
			_move_t = PAUSE[tier()]
			_side = -_side
		Move.REAR:
			_move_t = REAR[tier()]
			AudioBus.play_synth_at("basilisk_rattle", global_position, 4.0, 1.0)
		Move.STRIKE:
			_bitten.clear()
			_way = (_aim - global_position).normalized()
			_left = global_position.distance_to(_aim) + PAST
			AudioBus.play_synth_at("basilisk_hiss", global_position, 5.0, 1.7)
		Move.REST:
			_move_t = REST

func _be(delta: float, all: Array[Node3D]) -> void:
	_real_t += delta
	real = clampf(real + (KNOWN * gazed if gazed > 0.0 else -FORGET) * delta, 0.0, 1.0)
	if real < UNREAL:
		_forgotten()
		return
	if _real_t > PATIENCE:
		_leave()
		return
	hp.soak = (0.4 + 0.6 * real) * (OPEN if move == Move.REST else 1.0)
	for p in all:
		if p.global_position.distance_to(global_position) < who.global_position.distance_to(global_position) - 4.0 and move == Move.CIRCLE:
			who = p
	_move_t -= delta
	match move:
		Move.CIRCLE:
			_circle(delta)
			if _move_t <= 0.0 and _clear(who.global_position + Vector3.UP):
				_more = hp.current_health < hp.max_health * 0.5
				_begin(Move.REAR)
		Move.REAR:
			velocity = velocity.lerp(Vector3.UP * 0.7, minf(1.0, delta * 6.0))
			global_position += velocity * delta
			if _move_t > LOCK:
				_aim = who.global_position + Vector3.UP * 1.0
			_face(_aim)
			if _move_t <= 0.0:
				_begin(Move.STRIKE)
		Move.STRIKE:
			_strike(delta, all)
		Move.REST:
			velocity = velocity.lerp(Vector3.ZERO, minf(1.0, delta * 4.0))
			global_position += velocity * delta
			if _move_t <= 0.0:
				_begin(Move.CIRCLE)

func _clear(at: Vector3) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position, at, 1)).is_empty()

func _circle(delta: float) -> void:
	var mid := who.global_position + Vector3.UP * 1.9
	var off := global_position - mid
	var a := atan2(off.z, off.x) + _side * 0.8
	var out := Vector3(cos(a), 0.0, sin(a))
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(mid, mid + out * (ROUND + 1.2), 1))
	var far := ROUND if hit.is_empty() else maxf(2.5, mid.distance_to(hit["position"]) - 1.2)
	var want := mid + out * far + Vector3.UP * sin(_age * 2.2) * 0.5
	velocity = velocity.lerp(((want - global_position) * 2.2).limit_length(12.0), minf(1.0, delta * 5.0))
	global_position += velocity * delta
	_face(who.global_position + Vector3.UP * 1.5)

func _strike(delta: float, all: Array[Node3D]) -> void:
	var by := minf(FAST * delta, _left)
	var from := global_position
	if _left < PAST and _way.y < 0.0: # behind you it runs along the floor, not into it
		_way = Vector3(_way.x, 0.0, _way.z).normalized()
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + _way * (by + 0.7), 1))
	if not hit.is_empty():
		by = maxf(0.0, from.distance_to(hit["position"]) - 0.7)
		_left = 0.0
	global_position = from + _way * by
	_left -= by
	velocity = _way * 6.0
	for p in all:
		if _bitten.has(p.get_instance_id()):
			continue
		var mid := p.global_position + Vector3.UP * 1.0
		if Geometry3D.get_closest_point_to_segment(mid, from, global_position + _way * 0.5).distance_to(mid) < REACH:
			_bitten[p.get_instance_id()] = true
			_bite(p)
	if _left <= 0.01:
		if not hit.is_empty():
			velocity = Vector3.ZERO
		if _more and hit.is_empty():
			_more = false
			_begin(Move.REAR)
			_move_t = AGAIN[tier()]
		else:
			_begin(Move.REST)

func _bite(p: Node3D) -> void:
	var d := p.get_node_or_null("Damageable") as Damageable
	if d:
		d.apply_damage(BITE[tier()] * real, self, false, global_position)
	if p.has_method("launch"):
		var out := Vector3(_way.x, 0.0, _way.z).normalized()
		p.launch(out * 6.0 + Vector3.UP * 3.0, 0.2)
	real = minf(1.0, real + HURTS) # it hurts, so it is
	AudioBus.play_synth_at("basilisk_bite", global_position, 4.0)
	bit.emit(p)

# ---------- its ends ----------

func _pay(points: int, title: String, text: String, how: String) -> void:
	if points > 0:
		GameState.add_score(points)
		GameState.skirmish_event.emit(title, tr(text) % points)
	else:
		GameState.skirmish_event.emit(title, text)
	_end(how)

func _never() -> void:
	if most <= 0.5:
		GameState.acausal.emit()
	_drop([GameState.EVENT_PICKUP_OVERCLOCK], who.global_position + _dir(_yaw, 0.0) * 2.5)
	_pay(NEVER, "IT NEVER WAS", "+%d. Nobody thought of it, so nobody built it.", "never")

func _forgotten() -> void:
	_pay(FORGOTTEN, "WHAT WERE WE TALKING ABOUT?", "+%d. You have forgotten it, and so it is gone.", "forgotten")

func _leave() -> void:
	_pay(0, "IT WILL REMEMBER THIS", "It has others to visit. It pays nobody.", "left")

func _on_died(source: Node) -> void:
	if state == Is.GONE:
		return
	if is_instance_valid(source) and source.is_in_group("player"):
		_drop([EnemyBase.PICKUP_AMMO, EnemyBase.PICKUP_HEALTH], global_position)
		_pay(KILLED, "IT DOES NOT EXIST ANY MORE", "+%d. It never said that it could not be shot.", "killed")
	else:
		_end("left")

## On the floor below `at`, or where that player stands if there is none.
func _drop(what: Array[PackedScene], at: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	for i in what.size():
		var a := TAU * i / what.size()
		var on := at + Vector3(cos(a), 0, sin(a)) * (0.8 if what.size() > 1 else 0.0)
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(who.global_position + Vector3.UP, on + Vector3.UP * 0.6, 1)).is_empty():
			on = who.global_position
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(on + Vector3.UP * 0.6, on + Vector3.DOWN * 12.0, 1))
		var p := what[i].instantiate() as Node3D
		p.position = (hit["position"] if not hit.is_empty() else who.global_position) + Vector3.UP * 0.4
		get_parent().add_child.call_deferred(p)

func _end(how: String) -> void:
	state = Is.GONE
	here = false
	remove_from_group("basilisk")
	collision_layer = 0
	for cs in _shapes:
		cs.set_deferred("disabled", true)
	_line.visible = false
	_doubt.let_go()
	AudioBus.play_synth_at("basilisk_hiss", global_position, 2.0, 0.6)
	ended.emit(how)
	var tw := create_tween()
	tw.tween_property(self, "real", 0.0, 1.4)
	tw.tween_interval(1.0)
	tw.tween_callback(queue_free)

# ---------- what there is to see ----------

func _girth(i: int) -> float:
	return minf(0.72 + i * 0.12, 1.0) * clampf((BONES + 1.5 - i) / 9.0, 0.12, 1.0)

## The body goes where the head has been.
func _follow() -> void:
	if _trail.is_empty() or _trail[0].distance_to(global_position) > 0.1:
		_trail.insert(0, global_position)
		if _trail.size() > 220:
			_trail.resize(220)
	_spots[0] = global_position
	var at := global_position
	var k := 0
	for i in range(1, BONES + 1):
		var need := GAP
		while k < _trail.size() and at.distance_to(_trail[k]) < need:
			need -= at.distance_to(_trail[k])
			at = _trail[k]
			k += 1
		if k < _trail.size():
			at = at.move_toward(_trail[k], need)
		elif i > 1:
			at += (_spots[i - 1] - _spots[i - 2]).normalized() * need
		_spots[i] = at
	if state == Is.REAL:
		var inv := global_transform.affine_inverse()
		for i in SOLID:
			_shapes[i].position = inv * _spots[i]

func _process(delta: float) -> void:
	var want := 0.0
	if state == Is.REAL:
		want = 1.0
	elif here:
		want = 1.0 if _t > 0.5 else _t * 2.0
	_show = move_toward(_show, want, delta * (0.8 if state == Is.GONE else 2.5))
	var body := maxf(real, 0.75) if state == Is.REAL else real * 0.6
	for m: ShaderMaterial in [_skin, _eyes]:
		m.set_shader_parameter("shown", _show * lerpf(0.1 if m == _skin else 0.55, 1.0, body))
		m.set_shader_parameter("real", body)
		m.set_shader_parameter("seen", gazed)
	_head.visible = _show > 0.01
	_bones.visible = _show > 0.01
	_light.light_energy = _show * (0.25 + 1.6 * body)
	_light.light_color = INK.lerp(HOT, _jaw_open)
	_jaw_open = move_toward(_jaw_open, 1.0 if move in [Move.REAR, Move.STRIKE] and state == Is.REAL else (0.6 if move == Move.REST and state == Is.REAL else 0.08 + 0.06 * sin(_age * 5.0)), delta * 5.0)
	_jaw.rotation.x = -0.75 * _jaw_open
	_eyes.set_shader_parameter("ink", INK.lerp(HOT, clampf(_jaw_open * 1.4 - 0.2, 0.0, 1.0)))
	var up := Vector3.UP
	for i in BONES:
		var a := _spots[i]
		var b := _spots[i + 1]
		var d := a - b
		if d.length() < 0.01:
			d = Vector3.FORWARD * 0.01
		up = Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT
		var g := _girth(i + 1)
		var wave := sin(_age * 4.0 - i * 0.7) * 0.05
		_bones.multimesh.set_instance_transform(i, Transform3D(Basis.looking_at(d, up) * Basis.from_scale(Vector3(g, g, 1.0)), b + Vector3.UP * wave))
	_draw_line()
	_doubt.read(real, gazed > 0.0, state == Is.REAL, here, hp.current_health / hp.max_health)

func _draw_line() -> void:
	var on := state == Is.REAL and ((move == Move.REAR and _move_t < REAR[tier()] * 0.75) or move == Move.STRIKE)
	_line.visible = on
	if not on:
		return
	var to := _aim + (_aim - _spots[0]).normalized() * PAST if move == Move.REAR else global_position + _way * _left
	var from := global_position
	var y := who.global_position.y + 0.05
	from.y = y
	to.y = y
	var d := to - from
	if d.length() < 0.1:
		_line.visible = false
		return
	_line.global_transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP) * Basis.from_scale(Vector3(1.0, 1.0, d.length())), (from + to) * 0.5)
	_line_mat.albedo_color = Color(HOT, 0.75 if move == Move.STRIKE or _move_t <= LOCK else 0.22)

## A hull through rings of eight, each [z, half width, half height, height of its middle].
static func loft(rings: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	const N := 8
	var at := func(r: int, k: int) -> Vector3:
		var g: Array = rings[r]
		var a := TAU * (k + 0.5) / N
		return Vector3(cos(a) * g[1], sin(a) * g[2] + g[3], g[0])
	for r in rings.size() - 1:
		for k in N:
			var a: Vector3 = at.call(r, k)
			var b: Vector3 = at.call(r, k + 1)
			var c: Vector3 = at.call(r + 1, k)
			var d: Vector3 = at.call(r + 1, k + 1)
			for v: Vector3 in [a, c, b, b, c, d]:
				st.add_vertex(v)
	for r: int in [0, rings.size() - 1]:
		var mid := Vector3(0, rings[r][3], rings[r][0])
		for k in N:
			var a: Vector3 = at.call(r, k)
			var b: Vector3 = at.call(r, k + 1)
			for v: Vector3 in ([mid, a, b] if r == 0 else [mid, b, a]):
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()

func _build() -> void:
	var sh := load("res://shaders/basilisk.gdshader") as Shader
	_skin = ShaderMaterial.new()
	_skin.shader = sh
	_skin.set_shader_parameter("ink", INK)
	_eyes = ShaderMaterial.new()
	_eyes.shader = sh
	_eyes.set_shader_parameter("ink", INK)
	_eyes.set_shader_parameter("eye", 1.0)
	_head = Node3D.new()
	_head.scale = Vector3.ONE * 1.35
	add_child(_head)
	_part(_head, loft([[0.62, 0.26, 0.22, 0.04], [0.25, 0.46, 0.3, 0.08], [-0.15, 0.4, 0.26, 0.05], [-0.62, 0.24, 0.14, -0.01], [-0.88, 0.12, 0.07, -0.03]]), Vector3.ZERO, _skin)
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.12, 0.28)
	_head.add_child(_jaw)
	_part(_jaw, loft([[0.05, 0.32, 0.09, -0.06], [-0.4, 0.32, 0.08, -0.07], [-0.95, 0.16, 0.05, -0.04], [-1.1, 0.08, 0.03, -0.03]]), Vector3.ZERO, _skin)
	var spike := CylinderMesh.new()
	spike.top_radius = 0.0
	spike.bottom_radius = 0.07
	spike.height = 0.5
	spike.radial_segments = 6
	for k in 5: # the crown it is called after
		var a := (k - 2) * 0.42
		var s := _part(_head, spike, Vector3(sin(a) * 0.36, 0.3 + cos(a) * 0.12, 0.28), _eyes)
		s.rotation = Vector3(0.5, 0, -a)
		s.scale = Vector3.ONE * (1.15 - absf(k - 2) * 0.22)
	var fang := CylinderMesh.new()
	fang.top_radius = 0.045
	fang.bottom_radius = 0.0
	fang.height = 0.3
	fang.radial_segments = 6
	var ball := SphereMesh.new()
	ball.radius = 0.11
	ball.height = 0.2
	ball.radial_segments = 10
	ball.rings = 5
	for x: float in [-1.0, 1.0]:
		_part(_head, fang, Vector3(x * 0.14, -0.2, -0.66), _eyes)
		_part(_head, ball, Vector3(x * 0.26, 0.19, -0.36), _eyes)
	_light = OmniLight3D.new()
	_light.omni_range = 6.0
	_light.light_energy = 0.0
	_head.add_child(_light)
	# Each bone is one of the machines that somebody gave it, to be on the safe side.
	var bone := MultiMesh.new()
	bone.transform_format = MultiMesh.TRANSFORM_3D
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(loft([[0.3, 0.3, 0.26, 0.0], [0.16, 0.44, 0.38, 0.02], [-0.16, 0.44, 0.38, 0.02], [-0.3, 0.3, 0.26, 0.0]]), 0, Transform3D.IDENTITY)
	st.append_from(loft([[0.34, 0.01, 0.02, 0.62], [0.12, 0.03, 0.16, 0.46], [-0.14, 0.04, 0.09, 0.36]]), 0, Transform3D.IDENTITY)
	bone.mesh = st.commit()
	bone.instance_count = BONES
	_bones = MultiMeshInstance3D.new()
	_bones.multimesh = bone
	_bones.material_override = _skin
	_bones.top_level = true
	_bones.custom_aabb = AABB(Vector3(-4000, -400, -4000), Vector3(8000, 800, 8000))
	add_child(_bones)
	_bones.global_transform = Transform3D.IDENTITY
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat.albedo_color = Color(HOT, 0.2)
	var strip := BoxMesh.new()
	strip.size = Vector3(REACH * 1.5, 0.02, 1.0)
	_line = _part(self, strip, Vector3.ZERO, _line_mat)
	_line.top_level = true
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_line.visible = false

func _part(on: Node3D, mesh: Mesh, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = m
	on.add_child(mi)
	return mi

## How real it is, on the display: the one place to read it without looking at it.
class Doubt extends Control:
	const SIZE := Vector2(236, 66)
	var p := 0.0
	var looked := false
	var is_real := false
	var near := false
	var health := 1.0
	var _t := 0.0
	var _going := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = SIZE
		size = SIZE
		set_anchors_preset(Control.PRESET_CENTER_RIGHT)
		offset_left = -SIZE.x - 18.0
		offset_right = -18.0
		offset_top = 40.0
		offset_bottom = 40.0 + SIZE.y

	func read(real: float, seen: bool, exists: bool, here: bool, left: float) -> void:
		p = real
		looked = seen
		is_real = exists
		near = here
		health = left

	func let_go() -> void:
		_going = true
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 1.2)

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var c := Basilisk.INK.lerp(Basilisk.HOT, clampf(p * 1.2 - 0.1, 0.0, 1.0))
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.03, 0.05, 0.05, 0.8))
		if looked and not _going:
			draw_rect(Rect2(Vector2.ZERO, SIZE), Color(Basilisk.HOT, 0.6 + 0.3 * sin(_t * 9.0)), false, 2.5)
		draw_string(font, Vector2(10, 22), tr("P(IT EXISTS)"), HORIZONTAL_ALIGNMENT_LEFT, 140, 15, Color(0.86, 0.95, 0.9))
		draw_string(font, Vector2(150, 23), "%.2f" % p, HORIZONTAL_ALIGNMENT_RIGHT, 76, 18, c)
		draw_rect(Rect2(10, 30, SIZE.x - 20, 8), Color(1, 1, 1, 0.09))
		draw_rect(Rect2(10, 30, (SIZE.x - 20) * clampf(p, 0.0, 1.0), 8), c)
		if is_real: # below this it is forgotten
			var x := 10.0 + (SIZE.x - 20) * Basilisk.UNREAL
			draw_line(Vector2(x, 27), Vector2(x, 41), Color.WHITE, 1.5)
		var line := tr("NOTHING IS THERE")
		var ink := Color(0.86, 0.95, 0.9, 0.55)
		if looked:
			line = tr("YOU ARE LOOKING AT IT")
			ink = Basilisk.HOT
		elif is_real:
			line = tr("KEEP LOOKING AWAY TO FORGET IT")
			ink = Basilisk.INK
		elif near:
			line = tr("DO NOT LOOK")
			ink = Color(1.0, 0.8, 0.35)
		draw_string(font, Vector2(10, 57), line, HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 20, 13, ink)
