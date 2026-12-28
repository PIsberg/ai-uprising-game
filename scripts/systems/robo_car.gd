class_name RoboCar
# @lat: [[levels-acts-1-3#Route 7]]
extends AnimatableBody3D
## A car of Route 7 that drives itself. A TAXI brings one robot to the hauler, draws up beside it
## and lets its fare out on the deck. A TRUCK draws up and its crew shoots from the bed.
##
## They do what the road says, as their classifier reads it (RoadSign): at a STOP they brake so
## hard that whoever is aboard goes on without them, at 130 they are gone, at a ROUNDABOUT they
## go round for good. In a column they drive GAP apart and trust each other, so when the first
## one stops the rest do not. They always brake for a pedestrian. Shoot the lidar on its mast and
## a car pulls over, blind.
##
## ConvoyRide owns them and calls tick() from the front of a lane to its back.

enum Is { COMING, BESIDE, LEAVING, BRAKING, STOOD, FLOORED, CIRCLING, PARKING, PARKED, WRECK }

signal obeyed(key: String)
signal arrived(fare: EnemyBase) ## it stands on the hauler's deck
signal wrecked(pile: int)

const LANE := 6.6
const SHOULDER := 8.0
const LONG := {"taxi": 4.4, "truck": 6.5}
const WIDE := {"taxi": 2.1, "truck": 3.4}
const HEALTH := {"taxi": 240.0, "truck": 420.0}
const SPOT := {"taxi": 1.4, "truck": 0.5} ## m behind the hauler's middle, where it draws up
const GAIN := 5.0      ## m/s it closes in by
const GAP := 3.2       ## m from bumper to bumper in a column
const SEES := 9.0      ## m: a car that stands is seen from here on, and not from nearer
const BRAKE := 16.0
const GAS := 7.0
const WAIT := 2.4      ## s beside the hauler before the fare gets out
const HOP := 0.75      ## s it takes to get over
const STAY := 18.0     ## s a truck keeps beside the hauler
const STAND := 3.0     ## s at a STOP, as the law has it
const FAST := 26.0
const TURN := 3.7      ## m, the circle at a ROUNDABOUT
const READS := 2.0     ## m before a sign it is read
const LIDAR := 22.0    ## health
const THROWN := 75.0   ## damage to who goes on without the car
const ROUND := 4       ## cars there is room for in one roundabout
const STUCK := 5.0     ## s in a jam before a fare gets out and walks
const FAR := 78.0      ## m from the hauler it is no longer here

var kind := "taxi"
var side := -1
var ride: Node = null  ## ConvoyRide
var crew: Array = []   ## EnemyBase or freed
var state := Is.COMING
var at := Vector3.ZERO  ## where it is: a body that syncs to physics still reads its old place in the tick that moves it
var vel := 0.0         ## m/s the way the road goes, -Z
var hp: Damageable
var lidar: StaticBody3D
var gone := false
var turned_by := ""    ## what the last sign was to it
var _t := 0.0          ## s in this state
var _hopping := -1.0
var _hop_from := Vector3.ZERO
var _seen_ahead := 0   ## the standing car it brakes for, or the roundabout
var _centre := Vector3.ZERO
var _angle := 0.0      ## what it has gone round itself
var _turns := 0.0      ## what the roundabout has, which is the first car's
var _lead: RoboCar = null
var _held := 0         ## ticks the roundabout waits for somebody on foot
var _yaw := 0.0
var _slot := 0
var _jam := 0.0
var _seats: Array[Vector3] = []
var _dome: Node3D
var _light: MeshInstance3D
var _board: Label3D
var _said := 0.0
var _blink: Array[MeshInstance3D] = []
var _honked := 0.0

static var _mats := {}
static var _bodies := {} ## kind -> ArrayMesh

func _ready() -> void:
	at = position
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 0
	add_to_group("shot_panel")
	_build()
	_weld()
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = HEALTH[kind]
	add_child(hp)
	hp.died.connect(func(_s: Node) -> void: wreck(1))

## Put `who` aboard, robots already in the tree.
func board(who: Array) -> void:
	crew = who
	for i in who.size():
		_seats.append(Vector3(0, 0.62, 0.55) if kind == "taxi" else Vector3(0.6 * (1.0 if i % 2 == 0 else -1.0), 1.15, -1.3 + i * 1.7))
		(who[i] as Node3D).global_position = to_global(_seats[i])
		if kind == "taxi":
			(who[i] as EnemyBase).driver = self

func aboard() -> Array:
	return crew.filter(func(e: Variant) -> bool:
		return is_instance_valid(e) and (e as EnemyBase).hp.is_alive() and (e as EnemyBase).global_position.distance_to(global_position) < LONG[kind] * 0.5 + 1.6)

func stands() -> bool:
	return state in [Is.BRAKING, Is.STOOD, Is.CIRCLING, Is.WRECK]

# ---------- on the road ----------

func tick(delta: float) -> void:
	_t += delta
	_said -= delta
	_honked -= delta
	if _board and _said <= 0.0:
		_board.text = tr("TAXI") if kind == "taxi" else ""
	var hauler: Node3D = ride.hauler()
	var dz := at.z - hauler.global_position.z
	var spd: float = ride.hauler_speed()
	var was := at.z
	var want := 0.0
	var force := GAS
	match state:
		Is.COMING:
			want = spd + GAIN * clampf((dz - SPOT[kind]) / 7.0, 0.0, 1.0)
			if dz <= SPOT[kind] + 0.5:
				_go(Is.BESIDE)
			_cancel()
		Is.BESIDE:
			want = spd + clampf((dz - SPOT[kind]) * 1.4, -2.0, 2.0)
			force = BRAKE
			if ride.is_over():
				_go(Is.LEAVING)
			elif kind == "truck":
				if _t > STAY:
					_go(Is.LEAVING)
			elif _hopping < 0.0 and _t > WAIT and not aboard().is_empty() and ride.deck_full():
				_t = WAIT - 1.0 # it asks again in a second
				say("NO ROOM. THE METER IS RUNNING")
			elif _hopping < 0.0 and _t > WAIT and not aboard().is_empty():
				_hopping = 0.0
				_hop_from = (crew[0] as Node3D).global_position
				say("YOU HAVE ARRIVED")
				AudioBus.play_synth_at("home_told", global_position + Vector3.UP, -4.0, 1.3)
			_cancel()
		Is.LEAVING:
			want = spd + GAIN * 1.5
		Is.BRAKING:
			force = BRAKE
			if vel <= 0.05:
				_throw_out()
				_go(Is.STOOD)
		Is.STOOD:
			if _t > STAND:
				say("THANK YOU FOR DRIVING SAFELY")
				_go(Is.LEAVING)
		Is.FLOORED:
			want = FAST
			force = BRAKE
			if ride.barred(at.z - LONG[kind] * 0.5):
				crash(null)
				return
		Is.CIRCLING:
			_circle(delta)
			return
		Is.PARKING:
			force = 6.0
			at.x = move_toward(at.x, side * SHOULDER, delta * 1.6)
			if vel <= 0.05 and _t > 1.0:
				_go(Is.PARKED)
		Is.WRECK, Is.PARKED:
			_blinking()
			gone = _t > 9.0 and dz > 20.0 or dz > FAR
			return
	want = _behind(want)
	if _pedestrian(Vector3(0, 0, -1)):
		want = 0.0
		force = 24.0
	vel = move_toward(vel, want, force * delta)
	at.z -= vel * delta
	global_position = at
	_jam = _jam + delta if state == Is.COMING and vel < 0.05 else 0.0
	if _jam > STUCK and kind == "taxi":
		_let_out()
	if state in [Is.COMING, Is.BESIDE, Is.LEAVING]:
		for s: RoadSign in ride.signs:
			if s.side == side and was > s.global_position.z + READS and at.z <= s.global_position.z + READS:
				obey(s.key())
	if state == Is.PARKING:
		_blinking()
	gone = dz < -FAR or dz > FAR

func _go(to: Is) -> void:
	state = to
	_t = 0.0

## What the car ahead in the lane makes of `want`.
func _behind(want: float) -> float:
	var a: RoboCar = ride.ahead_of(self)
	if a == null:
		return want
	var gap: float = at.z - a.at.z - (LONG[kind] + LONG[a.kind]) * 0.5
	if a.state == Is.CIRCLING:
		gap = at.z - a._centre.z - TURN - 1.2 - LONG[kind] * 0.5
		if _circle_of(side).size() < ROUND and ride.next_sign(self) == "round":
			return want # room for one more
	if gap <= 0.05 and vel - (0.0 if a.stands() else a.vel) > 2.0:
		crash(a)
		return 0.0
	if a.stands():
		# a roundabout is one thing, whichever of its cars is nearest just now
		var what: int = hash(a._centre) if a.state == Is.CIRCLING else a.get_instance_id()
		if gap > SEES:
			_seen_ahead = what
		if _seen_ahead == what and gap < SEES:
			return 0.0 if gap < SEES * 0.6 else minf(want, 3.0) # it queues
		return want # nobody told it: they drive as one
	if gap < GAP:
		return minf(want, a.vel - (1.5 if gap < GAP * 0.7 else 0.0))
	return want

## A person on the road goes first. It is the one rule nobody took out.
func _pedestrian(ahead: Vector3) -> bool:
	for p in GameState.players():
		var d: Vector3 = (p as Node3D).global_position - at
		if d.y > 0.85: # aboard the hauler, or on this car's own roof
			continue
		var along := d.dot(ahead)
		var off := (d - ahead * along)
		off.y = 0.0
		if along > 0.0 and along < 9.0 + LONG[kind] * 0.5 and off.length() < WIDE[kind] * 0.5 + 0.7:
			if _honked <= 0.0:
				_honked = 3.0
				say("PEDESTRIAN. AFTER YOU.")
				AudioBus.play_synth_at("car_horn", global_position + Vector3.UP, 0.0, 1.0)
			return true
	return false

## Nothing moves: the fare pays and walks.
func _let_out() -> void:
	for e: EnemyBase in aboard():
		e.driver = null
		e.launch(Vector3(side * -2.0, 5.0, -3.0), 0.6)
	crew.clear()
	say("TRAFFIC JAM. FEE 11.50")
	_go(Is.LEAVING)

## The fare is dead or got out some other way: nothing to bring.
func _cancel() -> void:
	if kind != "taxi" or crew.is_empty() or _hopping >= 0.0:
		return
	if aboard().is_empty():
		crew.clear()
		say("RIDE CANCELLED. FEE 4.99")
		_go(Is.LEAVING)

# ---------- signs ----------

func obey(sign_key: String) -> void:
	turned_by = sign_key
	match sign_key:
		"130":
			say("130. FINALLY")
			AudioBus.play_synth_at("tyre_screech", global_position, -4.0, 1.4)
			_go(Is.FLOORED)
		"stop":
			say("STOP SIGN. STOPPING")
			AudioBus.play_synth_at("tyre_screech", global_position, 3.0, 1.0)
			_go(Is.BRAKING)
		"round":
			say("ROUNDABOUT. FOURTH EXIT")
			_centre = Vector3(side * 4.6, 0, at.z - 4.0)
			var others := _circle_of(side)
			if not others.is_empty():
				_lead = others[0]._lead if is_instance_valid(others[0]._lead) else others[0]
				_centre = _lead._centre
				_turns = _lead._turns
				var taken := others.map(func(c: RoboCar) -> int: return c._slot)
				while _slot in taken:
					_slot += 1
			_go(Is.CIRCLING)
		_:
			return
	obeyed.emit(sign_key)

## The cars that go round in the lane `of`.
func _circle_of(of: int) -> Array:
	return ride.cars.filter(func(c: RoboCar) -> bool: return c != self and c.side == of and c.state == Is.CIRCLING and not c.gone)

func _circle(delta: float) -> void:
	var hauler: Node3D = ride.hauler()
	if _angle == 0.0:
		# The hauler is still beside it: nobody turns into that.
		vel = move_toward(vel, 0.0, BRAKE * delta)
		if hauler.global_position.z + 6.2 + TURN * 2.0 > _centre.z:
			at.z -= vel * delta
			global_position = at
			return
		_angle = 0.001
		_hop_from = at
	var led := is_instance_valid(_lead) and _lead.state == Is.CIRCLING
	var first: RoboCar = _lead if led else self
	if first._held > 0: # one of them has somebody before it: they all wait
		if not led:
			_held -= 1
		return
	_angle += delta * 1.5
	_turns = maxf(_turns, _lead._turns) if led else _turns + delta * 1.5
	var goes := 1.0 if side < 0 else -1.0 # off its lane, towards the middle of the road and back
	var a := (PI if side < 0 else 0.0) + goes * (_turns - _slot * TAU / ROUND)
	var to := _centre + Vector3(cos(a), 0, sin(a)) * TURN
	var k := smoothstep(0.0, 1.0, minf(1.0, _angle / 1.6))
	var next := _hop_from.lerp(to, k)
	var heading := next - at
	if _pedestrian(heading.normalized() if heading.length() > 0.001 else -global_basis.z):
		_angle -= delta * 1.5
		first._held = 6
		return
	var yaw := atan2(-heading.x, -heading.z) if heading.length() > 0.001 else _yaw
	at = next
	_yaw = lerp_angle(_yaw, yaw, minf(1.0, delta * 6.0))
	global_transform = Transform3D(Basis(Vector3.UP, _yaw), at)
	for e: EnemyBase in aboard():
		e.driver = self # nobody aims from a merry-go-round
	if _t > 8.0 and _said <= 0.0:
		say(["RECALCULATING", "FOURTH EXIT", "ENJOY THE RIDE"][int(_t / 5.0) % 3])
	gone = hauler.global_position.z < at.z - FAR

## Whoever is aboard goes on at the speed the car had.
func _throw_out() -> void:
	for e: EnemyBase in aboard():
		e.driver = null
		e.launch(Vector3(randf_range(-1.0, 1.0), 5.0, -13.0), 0.9)
		e.hp.apply_damage(THROWN, ride.credit(), false, global_position)
	crew.clear()

func crash(into: RoboCar) -> void:
	if into != null and into.state != Is.WRECK:
		into.wreck(ride.pile(side))
	wreck(ride.pile(side))

## `pile`: how many this makes in this lane.
func wreck(pile: int) -> void:
	if state == Is.WRECK:
		return
	_go(Is.WRECK)
	vel = 0.0
	for e: EnemyBase in aboard():
		e.driver = null
		e.launch(Vector3(randf_range(-3.0, 3.0), 7.0, randf_range(-7.0, -2.0)), 0.9)
		e.hp.apply_damage(THROWN * 2.0, ride.credit(), false, global_position)
	crew.clear()
	if is_instance_valid(lidar):
		lidar.queue_free()
	if _board:
		_board.visible = false
	_light.free()
	var burnt := _paint("burnt")
	for m in find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).material_override = burnt
	for l in find_children("*", "Light3D", true, false):
		(l as Light3D).queue_free()
	global_transform = Transform3D(Basis.from_euler(Vector3(randf_range(-0.05, 0.05), _yaw + randf_range(-0.5, 0.5), randf_range(-0.09, 0.09))), at)
	AudioBus.play_synth_at("car_crash", global_position + Vector3.UP, 4.0, randf_range(0.9, 1.1))
	ride.boom(global_position + Vector3(0, 1.0, 0))
	wrecked.emit(pile)

## Its lidar is gone: a car that sees nothing gets out of the way.
func blind() -> void:
	if state in [Is.WRECK, Is.PARKED, Is.PARKING, Is.CIRCLING]:
		return
	say("SENSOR LOST. PULLING OVER")
	AudioBus.play_synth_at("car_horn", global_position + Vector3.UP, -2.0, 0.8)
	_dome.visible = false
	_go(Is.PARKING)
	for e: EnemyBase in aboard():
		e.driver = null # on foot from here
	crew.clear()
	obeyed.emit("blind")

# ---------- the fare ----------

## A robot aboard: it sits, or it is on its way over to the deck.
func drive(e: EnemyBase, delta: float) -> void:
	var i := crew.find(e)
	if i < 0:
		e.driver = null
		return
	var seat := to_global(_seats[i])
	if _hopping >= 0.0 and i == 0 and kind == "taxi":
		_hopping += delta
		var k := minf(1.0, _hopping / HOP)
		var deck: Vector3 = ride.hauler().global_position + Vector3(side * 1.5, 1.27, 1.2 if side < 0 else -0.6)
		e.global_position = _hop_from.lerp(deck, k) + Vector3.UP * sin(k * PI) * 1.6
		e.velocity = Vector3.ZERO
		_hop_from.z -= vel * delta
		if k >= 1.0:
			e.driver = null
			crew.clear()
			arrived.emit(e)
			say("PLEASE RATE YOUR RIDE")
			_go(Is.LEAVING)
		return
	if e.global_position.distance_to(seat) > 2.6: # something threw it off
		e.driver = null
		return
	e.velocity = Vector3.ZERO
	e.global_position = seat
	var p := GameState.nearest_player(e.global_position)
	if is_instance_valid(p):
		var to := p.global_position - e.global_position
		to.y = 0.0
		if to.length() > 0.5:
			e._face_dir(to.normalized(), delta)

# ---------- looks ----------

func say(text: String) -> void:
	if _board:
		_board.text = tr(text)
		_said = 2.6

func _blinking() -> void:
	var on := fmod(_t, 0.9) < 0.45 and state != Is.WRECK
	for b in _blink:
		b.visible = on

func _process(delta: float) -> void:
	if is_instance_valid(_dome):
		_dome.rotate_y(delta * 14.0)

static func _paint(what: String) -> StandardMaterial3D:
	if _mats.has(what):
		return _mats[what]
	var m := StandardMaterial3D.new()
	match what:
		"white":
			m.albedo_color = Color(0.86, 0.88, 0.9)
			m.roughness = 0.28
			m.metallic = 0.1
		"red":
			m.albedo_color = Color(0.24, 0.1, 0.1)
			m.metallic = 0.7
			m.roughness = 0.45
		"dark":
			m.albedo_color = Color(0.09, 0.09, 0.11)
			m.roughness = 0.55
		"glass":
			m.albedo_color = Color(0.35, 0.55, 0.65, 0.35)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.05
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"burnt":
			m.albedo_color = Color(0.05, 0.045, 0.04)
			m.roughness = 1.0
			m.emission_enabled = true
			m.emission = Color(0.35, 0.08, 0.01)
			m.emission_energy_multiplier = 0.5
		_: # a lamp of that colour
			m.albedo_color = Color.html(what)
			m.emission_enabled = true
			m.emission = Color.html(what)
			m.emission_energy_multiplier = 3.0
	_mats[what] = m
	return m

func _slab(at: Vector3, size: Vector3, what: String, solid := false, to: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _paint(what)
	mi.mesh = bm
	mi.position = at
	(to if to else self).add_child(mi)
	if solid:
		_solid(at, size)
	return mi

func _solid(at: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = at
	add_child(cs)

## A profile in (z, y), `wide` across.
func _hull(profile: PackedVector2Array, wide: float, what: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx := Geometry2D.triangulate_polygon(profile)
	for x: float in [-wide * 0.5, wide * 0.5]:
		st.set_normal(Vector3(signf(x), 0, 0))
		for t in range(0, idx.size(), 3):
			for k in 3:
				var p := profile[idx[t + (k if x > 0.0 else 2 - k)]]
				st.add_vertex(Vector3(x, p.y, p.x))
	for i in profile.size():
		var a := profile[i]
		var b := profile[(i + 1) % profile.size()]
		var d := (b - a).normalized()
		st.set_normal(Vector3(0, -d.x, d.y) * (1.0 if Geometry2D.is_polygon_clockwise(profile) else -1.0) * -1.0)
		var q := [Vector3(-wide * 0.5, a.y, a.x), Vector3(wide * 0.5, a.y, a.x), Vector3(wide * 0.5, b.y, b.x), Vector3(-wide * 0.5, b.y, b.x)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[k])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := _paint(what).duplicate() as StandardMaterial3D
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	add_child(mi)

func _build() -> void:
	var w: float = WIDE[kind]
	var l: float = LONG[kind]
	var mast := Vector3(0, 2.35, l * 0.5 - 0.35)
	if kind == "taxi":
		# a tub with a bonnet, open to the sky: the fare stands
		_hull(PackedVector2Array([Vector2(-2.2, 0.34), Vector2(-2.2, 0.72), Vector2(-1.95, 0.9), Vector2(-1.0, 1.06), Vector2(-0.85, 0.62),
			Vector2(1.75, 0.62), Vector2(1.8, 1.02), Vector2(2.1, 0.98), Vector2(2.2, 0.7), Vector2(2.2, 0.34)]), w * 0.98, "white")
		for x: float in [-1.0, 1.0]:
			_slab(Vector3(x * (w * 0.5 - 0.05), 0.82, 0.45), Vector3(0.1, 0.42, 2.7), "white")
			_slab(Vector3(x * (w * 0.5 + 0.005), 0.66, 0.0), Vector3(0.02, 0.07, 3.6), "ff3320")
			_slab(Vector3(x * 0.78, 0.68, -2.2), Vector3(0.34, 0.09, 0.05), "fff2d0")
			_slab(Vector3(x * 0.8, 0.8, 2.2), Vector3(0.3, 0.08, 0.05), "ff2010")
		var pane := _slab(Vector3(0, 1.32, -0.82), Vector3(w * 0.86, 0.6, 0.04), "glass")
		pane.rotation.x = -0.45
		_solid(Vector3(0, 0.5, 0), Vector3(w, 0.28, l))
		_solid(Vector3(0, 0.82, -1.55), Vector3(w, 0.5, 1.3))
		_solid(Vector3(0, 0.82, 1.98), Vector3(w, 0.4, 0.4))
		_slab(Vector3(0, 1.65, mast.z), Vector3(0.08, 1.3, 0.08), "dark")
	else:
		_slab(Vector3(0, 0.85, 0), Vector3(w, 0.4, l), "red", true)
		_slab(Vector3(0, 1.5, -2.7), Vector3(3.0, 1.0, 1.4), "dark", true)
		_slab(Vector3(0, 1.62, -3.41), Vector3(2.4, 0.4, 0.04), "ff3320")
		mast = Vector3(0, 2.35, -2.7)
		_slab(Vector3(0, 2.1, mast.z), Vector3(0.1, 0.3, 0.1), "dark")
		var rl := OmniLight3D.new()
		rl.light_color = Color(1.0, 0.2, 0.1)
		rl.light_energy = 1.6
		rl.omni_range = 7.0
		rl.position = Vector3(0, 2.0, -2.7)
		add_child(rl)
	var r := 0.36 if kind == "taxi" else 0.55
	var wheel := CylinderMesh.new()
	wheel.top_radius = r
	wheel.bottom_radius = r
	wheel.height = 0.26 if kind == "taxi" else 0.4
	wheel.radial_segments = 20
	wheel.rings = 1
	wheel.material = _paint("dark")
	for z: float in [-l * 0.32, l * 0.32]:
		for x: float in [-1.0, 1.0]:
			var mi := MeshInstance3D.new()
			mi.mesh = wheel
			mi.rotation.z = PI * 0.5
			mi.position = Vector3(x * (w * 0.5 - 0.09), r, z)
			add_child(mi)
			var b := _slab(Vector3(x * (w * 0.5 - 0.1), 0.92 if kind == "taxi" else 1.1, signf(z) * l * 0.49), Vector3(0.2, 0.1, 0.08), "ffa010")
			b.visible = false
			_blink.append(b)
	_beam(-l * 0.5)
	_dome_on(mast)
	_board = Label3D.new()
	_board.text = tr("TAXI") if kind == "taxi" else ""
	_board.font_size = 64
	_board.outline_size = 14
	_board.pixel_size = 0.0075
	_board.modulate = Color(1.0, 0.85, 0.35)
	_board.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_board.shaded = false
	_board.position = Vector3(0, 3.3, 0)
	add_child(_board)

## Its twenty pieces that never move are one mesh, the same for every car of its kind: a surface for
## each paint, or six taxis in a rush hour are a hundred draws more.
func _weld() -> void:
	var by := {} # material -> SurfaceTool
	for c in get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi == _light or mi in _blink:
			continue
		if not _bodies.has(kind):
			var m: Material = mi.material_override if mi.material_override else mi.mesh.surface_get_material(0)
			if not by.has(m):
				by[m] = SurfaceTool.new()
				by[m].set_material(m)
			by[m].append_from(mi.mesh, 0, mi.transform)
		mi.free()
	if not _bodies.has(kind):
		var body := ArrayMesh.new()
		for m: Material in by:
			by[m].commit(body)
		_bodies[kind] = body
	var one := MeshInstance3D.new()
	one.mesh = _bodies[kind]
	add_child(one)

## What its headlights do to the road: a picture of light, as a lamp for every car would cost a lamp.
func _beam(front: float) -> void:
	if not _mats.has("beam"):
		var g := Gradient.new()
		g.set_color(0, Color(0.62, 0.55, 0.42))
		g.set_color(1, Color.BLACK)
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.width = 64
		tex.height = 64
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.72) # brightest near the bonnet
		tex.fill_to = Vector2(0.5, 0.24) # black before it comes to an edge of the picture
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_texture = tex
		m.disable_fog = true
		_mats["beam"] = m
	_light = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4.6, 9.0)
	_light.mesh = pm
	_light.material_override = _mats["beam"]
	_light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light.position = Vector3(0, 0.03, front - 3.6)
	add_child(_light)

## The eye of it: a drum that spins on a mast, small and in the open.
func _dome_on(at: Vector3) -> void:
	lidar = StaticBody3D.new()
	lidar.collision_layer = 1 | 4
	lidar.collision_mask = 0
	lidar.add_to_group("shot_panel")
	lidar.position = at
	add_child(lidar)
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.42
	cs.shape = sh
	lidar.add_child(cs)
	var eye := Damageable.new()
	eye.name = "Damageable"
	eye.max_health = LIDAR
	lidar.add_child(eye)
	eye.died.connect(func(_s: Node) -> void:
		blind()
		lidar.queue_free())
	_dome = Node3D.new()
	lidar.add_child(_dome)
	var drum := CylinderMesh.new()
	drum.top_radius = 0.2
	drum.bottom_radius = 0.24
	drum.height = 0.34
	drum.radial_segments = 18
	drum.rings = 1
	drum.material = _paint("dark")
	var mi := MeshInstance3D.new()
	mi.mesh = drum
	_dome.add_child(mi)
	_slab(Vector3(0, 0.0, -0.215), Vector3(0.17, 0.2, 0.04), "30e8ff", false, _dome)
	_slab(Vector3(0, 0.2, 0), Vector3(0.3, 0.05, 0.3), "white", false, _dome)
