class_name TrolleyProblem
# @lat: [[meta-systems#Trolley Problem]]
extends Node3D
## The TROLLEY PROBLEM skirmish event: the ethics board wants to know. Rails unroll over the
## floor in front of the player, straight on and off to a side line, and a tram rings its
## bell at their end. Shoot the LEVER and it takes the other line, as often as you like until
## it has passed the points. Three cases:
##   1  five supplies on the one line, an overclock on the other: what it misses is yours
##   2  five androids, or one heavy: whoever it misses comes for you
##   3  four robots that have joined you, or you: the lever is locked, and the points only
##      stay over while you stand on the plate, on the side line. Get off it in time
## The tram stops for nobody: whoever is on its line is hit, lured robots and players too.
## Points thrown while it stands on them take its rear along the other line, and it drifts
## down both (MULTI-TRACK DRIFTING). Robots on the rails are held by `driver` until it has
## passed. tests/trolley_probe.

signal passed(case: int, side: bool, drifted: bool)
signal ended

enum Ph { LAY, BELL, RUN, REST, OVER }

const LONG := 34.0
const FORK := 10.0             ## m along the rails: the points
const JOIN := 17.0             ## where the side line runs straight again
const APART := 5.0
const STAND := 25.0            ## where those stand it is about
const LEVER := Vector2(9.0, -3.0)
const BASE := 4.4              ## m between the tram's two axles
const HALF := Vector2(3.2, 1.25)
const START := 5.2             ## where its front axle waits
const PULL := 12.0             ## m/s²
const SPEED: Array[float] = [8.0, 9.5, 11.0]    ## by difficulty
const BELL: Array[float] = [10.0, 8.5, 7.0]     ## s it rings before it goes
const HIT: Array[float] = [35.0, 55.0, 75.0]    ## what it costs a player
const BOSS_HIT := 400.0
const TIED := 0.25             ## share of a shot that reaches a robot on the rails
const ALLY := 22.0             ## s the four of case 3 fight for you
const PLATE := 1.25
const REST := 2.8
const PAY := 150
const STOOD := 200             ## more for whoever stood on the plate
const HEAVY: Array[String] = ["brute", "mech", "mech"]
const ON := Color(1.0, 0.78, 0.3)
const OFF := Color(0.2, 0.26, 0.34)

var along := Vector3.RIGHT
var across := Vector3.BACK     ## towards the side line
var case_no := 0
var ph := Ph.LAY
var points := false            ## over: to the side line
var front := START             ## m along: the front axle
var front_side := false
var rear_side := false
var pulled := 0                ## of cases 1 and 2, those that went down the side line
var drifts := 0
var stood := false
var lever: Lever

var _t := 0.0
var _v := 0.0
var _ring := 0.0
var _through := [false, false] ## front, rear axle past the points
var _held: Array[Dictionary] = []  ## {node, side, yours}
var _struck := {}              ## instance ids this run has hit
var _tram: Node3D
var _rails: Array[StandardMaterial3D] = []
var _counts: Array[Label3D] = []
var _plate: MeshInstance3D
var _plate_mat: StandardMaterial3D
var _track: Node3D

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

# ---------- where there is room for it ----------

## How far the side line lies off the straight one at `x`.
static func off(side: bool, x: float) -> float:
	return APART * smoothstep(FORK, JOIN, x) if side else 0.0

## Room for the rails with their beginning at `from`? The cheap questions first, since most
## ways are out at one of them: is there a floor at the far ends, and is a line blocked
## anywhere. The navmesh is asked last (it takes 20 times as long as a ray).
static func room(world: World3D, from: Vector3, way: Vector3, over: Vector3, nav_y: float) -> bool:
	var space := world.direct_space_state
	for a: Vector2 in [Vector2(LONG, 0), Vector2(LONG, APART), Vector2.ZERO, LEVER]:
		var p := from + way * a.x + over * a.y
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN * 0.3, 1)).is_empty():
			return false
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	q.shape = box
	q.collision_mask = 1
	for side: bool in [false, true]: # as high off the floor as FloorRoom looks
		var x0 := JOIN if side else 0.0
		box.size = Vector3(LONG - x0, 1.0, 2.6)
		q.transform = Transform3D(Basis(way, Vector3.UP, way.cross(Vector3.UP)),
				from + way * (LONG + x0) * 0.5 + over * (APART if side else 0.0) + Vector3.UP * 0.95)
		if not space.intersect_shape(q, 1).is_empty():
			return false
	var asks: Array[Vector2] = [Vector2(LONG, 0), Vector2(LONG, APART), LEVER]
	var x := 0.0
	while x <= LONG:
		asks.append(Vector2(x, -1.2))
		asks.append(Vector2(x, 1.2))
		if x > FORK:
			asks.append(Vector2(x, off(true, x) + 1.2))
		x += 2.0
	for a in asks:
		if is_nan(FloorRoom.floor_at(world, from + way * a.x + over * a.y, 1.0, 0.25)):
			return false
	for i in range(0, asks.size(), 2):
		if not FloorRoom.level_with(world, from + way * asks[i].x + over * asks[i].y, nav_y):
			return false
	return true

## Somewhere near `at` (on the floor) for the rails, the lever on the near side of them:
## {from, along, across}, or {} if there is none.
static func find(world: World3D, at: Vector3) -> Dictionary:
	var nav_y := FloorRoom.nav_height(world, at)
	var turn := randf() * TAU
	for away: Vector2 in [Vector2(6, 6), Vector2(12, 6), Vector2(18, 7), Vector2(2, 5), Vector2(9, 12)]:
		for i in 16:
			var way := Vector3.RIGHT.rotated(Vector3.UP, turn + TAU * i / 16.0)
			for mirror: float in [1.0, -1.0]:
				var over := way.cross(Vector3.UP) * mirror
				var from := at - way * away.x + over * away.y
				if room(world, from, way, over, nav_y):
					return {"from": from, "along": way, "across": over}
	return {}

func at(x: float, z: float, up := 0.0) -> Vector3:
	return global_position + along * x + across * z + Vector3.UP * up

# ---------- what it is made of ----------

func _ready() -> void:
	add_to_group("trolley_problem")
	_track = Node3D.new()
	add_child(_track)
	for side: bool in [false, true]:
		var m := _glow(OFF)
		_rails.append(m)
		var from := FORK if side else 0.0
		for g: float in [-0.72, 0.72]:
			var mi := MeshInstance3D.new()
			mi.mesh = _rail(side, from, g)
			mi.material_override = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_track.add_child(mi)
	_sleepers()
	for side: bool in [false, true]:
		var l := Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.font_size = 160
		l.pixel_size = 0.009
		l.outline_size = 26
		add_child(l)
		l.global_position = at(STAND, off(side, STAND), 4.0)
		_counts.append(l)
	_plate_mat = _glow(Color(0.3, 1.0, 0.5))
	_plate = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = PLATE - 0.16
	tm.outer_radius = PLATE
	_plate.mesh = tm
	_plate.material_override = _plate_mat
	_plate.visible = false
	add_child(_plate)
	_plate.global_position = at(STAND, APART, 0.07)
	lever = Lever.new()
	lever.of = self
	add_child(lever)
	lever.global_position = at(LEVER.x, LEVER.y)
	_tram = _build_tram()
	add_child(_tram)
	_tram.visible = false
	_light_points()

static func _glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _rail(side: bool, from: float, gauge: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var x := from
	while x <= LONG + 0.01:
		var z := off(side, x)
		var slope := (off(side, x + 0.1) - off(side, x - 0.1)) / 0.2
		var n := Vector2(-slope, 1.0).normalized() # square to the line
		for w: float in [-0.07, 0.07]:
			st.set_normal(Vector3.UP)
			st.add_vertex(to_local(at(x + n.x * (gauge + w), z + n.y * (gauge + w), 0.09)))
		x += 0.5
	return st.commit()

func _sleepers() -> void:
	var all: Array[Transform3D] = []
	for side: bool in [false, true]:
		var x := FORK + 2.5 if side else 0.0
		while x <= LONG:
			var slope := (off(side, x + 0.1) - off(side, x - 0.1)) / 0.2
			var way := (along + across * slope).normalized()
			all.append(Transform3D(Basis(way, Vector3.UP, way.cross(Vector3.UP)), to_local(at(x, off(side, x), 0.03))))
			x += 1.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(0.24, 0.05, 2.1)
	mm.mesh = bm
	mm.instance_count = all.size()
	for i in all.size():
		mm.set_instance_transform(i, all[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.16, 0.12, 0.1)
	wood.roughness = 0.9
	mi.material_override = wood
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track.add_child(mi)

## An old tram, its front towards +X.
func _build_tram() -> Node3D:
	var n := Node3D.new()
	var paint := func(c: Color, metal := 0.1, rough := 0.45) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = metal
		m.roughness = rough
		return m
	var box := func(size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = pos
		mi.material_override = m
		n.add_child(mi)
		return mi
	var green: StandardMaterial3D = paint.call(Color(0.05, 0.23, 0.17))
	var cream: StandardMaterial3D = paint.call(Color(0.86, 0.79, 0.6))
	var dark: StandardMaterial3D = paint.call(Color(0.05, 0.05, 0.06), 0.4, 0.6)
	var warm := _glow(Color(1.0, 0.83, 0.5))
	var l := HALF.x * 2.0
	var w := HALF.y * 2.0
	box.call(Vector3(l - 0.5, 0.35, w - 0.5), Vector3(0, 0.45, 0), dark)
	box.call(Vector3(l, 0.95, w), Vector3(0, 1.05, 0), green)
	box.call(Vector3(l + 0.02, 0.1, w + 0.02), Vector3(0, 1.55, 0), cream)
	box.call(Vector3(l - 0.16, 0.95, w - 0.16), Vector3(0, 2.05, 0), warm)
	for k in 8: # posts between the windows
		for z: float in [-1.0, 1.0]:
			box.call(Vector3(0.14, 1.0, 0.1), Vector3(-HALF.x + 0.1 + k * (l - 0.2) / 7.0, 2.05, z * (HALF.y - 0.05)), cream)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, -0.33, 0.33, 1.0]:
			box.call(Vector3(0.1, 1.0, 0.12), Vector3(x * (HALF.x - 0.05), 2.05, z * (HALF.y - 0.06)), cream)
	box.call(Vector3(l + 0.2, 0.16, w + 0.16), Vector3(0, 2.6, 0), cream)
	box.call(Vector3(l - 1.4, 0.3, w - 0.9), Vector3(0, 2.8, 0), green)
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.38
	wheel.bottom_radius = 0.38
	wheel.height = 0.14
	for x: float in [-BASE * 0.5, BASE * 0.5]:
		for z: float in [-0.76, 0.76]:
			var mi := MeshInstance3D.new()
			mi.mesh = wheel
			mi.position = Vector3(x, 0.42, z)
			mi.rotation.x = PI * 0.5
			mi.material_override = dark
			n.add_child(mi)
	var lamp := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.4
	lamp.mesh = sm
	lamp.position = Vector3(HALF.x + 0.02, 1.1, 0)
	lamp.material_override = _glow(Color(1.6, 1.5, 1.2))
	n.add_child(lamp)
	var beam := SpotLight3D.new()
	beam.position = Vector3(HALF.x + 0.3, 1.2, 0)
	beam.rotation = Vector3(-0.06, -PI * 0.5, 0)
	beam.light_color = Color(1.0, 0.92, 0.72)
	beam.light_energy = 6.0
	beam.spot_range = 18.0
	beam.spot_angle = 26.0
	n.add_child(beam)
	for turn: float in [1.0, -1.0]:
		var sign_box: MeshInstance3D = box.call(Vector3(0.08, 0.42, 1.7), Vector3(turn * (HALF.x + 0.12), 2.86, 0), dark)
		var t := Label3D.new()
		t.text = "AUTOPILOT"
		t.font_size = 64
		t.pixel_size = 0.0046
		t.outline_size = 0
		t.modulate = Color(1.0, 0.72, 0.2)
		t.position = Vector3(turn * 0.05, 0, 0)
		t.rotation.y = turn * PI * 0.5
		sign_box.add_child(t)
	return n

func _light_points() -> void:
	_rails[0].albedo_color = OFF if points else ON
	_rails[1].albedo_color = ON if points else OFF
	lever.lean(points)

# ---------- the cases ----------

func _case() -> void:
	case_no += 1
	ph = Ph.BELL
	_t = 0.0
	_ring = 0.0
	_v = 0.0
	front = START
	front_side = false
	rear_side = false
	points = false
	_through = [false, false]
	_struck.clear()
	_held.clear()
	_tram.visible = true
	_place_tram()
	lever.locked = case_no == 3
	_plate.visible = case_no == 3
	_light_points()
	match case_no:
		1:
			for k in 5:
				_supply(EnemyBase.PICKUP_AMMO if k % 2 == 0 else EnemyBase.PICKUP_HEALTH, STAND + (k - 2) * 1.3, false)
			_supply(GameState.EVENT_PICKUP_OVERCLOCK, STAND, true)
			_say("CASE 1", "Five supplies, or one overclock. What it misses is yours.", "5", "1")
		2:
			for k in 5:
				_robot("android", STAND + (k - 2) * 1.7, false, false)
			_robot(HEAVY[tier()], STAND, true, false)
			_say("CASE 2", "Five of them, or one big one. Whoever it misses comes for you.", "5", "1")
		3:
			for k in 4:
				_robot("android", STAND + (k - 1.5) * 1.9, false, true)
			_say("CASE 3", "Four that have joined you, or you. Stand on the plate and it comes your way instead.", "4", tr("YOU"))

func _say(title: String, text: String, straight: String, side: String) -> void:
	GameState.skirmish_event.emit(title, text)
	_counts[0].text = straight
	_counts[1].text = side
	for l in _counts:
		l.visible = true

func _supply(what: PackedScene, x: float, side: bool) -> void:
	var p := what.instantiate() as Pickup
	get_parent().add_child(p)
	p.global_position = at(x, off(side, x), 0.4)
	p.remove_from_group("pickup") # nobody's yet: neither a player's nor a maximizer's
	p.set_deferred("monitoring", false)
	p.set_process(false)
	_held.append({"node": p, "side": side, "yours": false})

func _robot(type: String, x: float, side: bool, yours: bool) -> void:
	var e := (load(LevelBuilder.ENEMY_SCENES[type]) as PackedScene).instantiate() as EnemyBase
	e.position = (get_parent() as Node3D).to_local(at(x, off(side, x), 0.1)) if get_parent() is Node3D else at(x, off(side, x), 0.1)
	get_parent().add_child(e)
	e.driver = self
	e.hp.soak *= TIED
	if yours: # green all over: they have joined you
		var m := _glow(Color(0.2, 1.0, 0.45, 0.3))
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		e.wear(m)
	_held.append({"node": e, "side": side, "yours": yours})

## The robots on the rails stand still and look at what is coming.
func drive(robot: EnemyBase, delta: float) -> void:
	var to := at(front, 0.0) - robot.global_position
	robot.rotation.y = lerp_angle(robot.rotation.y, atan2(-to.x, -to.z), delta * 4.0)
	robot.velocity = Vector3(0, -1.0 if robot.is_on_floor() else robot.velocity.y - 22.0 * delta, 0)
	robot.move_and_slide()

func _let_go(h: Dictionary) -> void:
	var n: Variant = h["node"]
	if not is_instance_valid(n):
		return
	if n is Pickup:
		(n as Pickup).add_to_group("pickup")
		(n as Pickup).set_deferred("monitoring", true)
		(n as Pickup).set_process(true)
		return
	var e := n as EnemyBase
	if e.driver == self:
		e.driver = null
		e.hp.soak /= TIED
		if h["yours"] and e.hp.current_health > 0.0:
			e.wear(null)
			e.hijack(ALLY, GameState.nearest_player(e.global_position), false)

## Throws the points. Nothing happens once both axles are past them.
func throw_points() -> void:
	if ph != Ph.BELL and ph != Ph.RUN:
		return
	points = not points
	_light_points()
	AudioBus.play_synth_at("router_switch", lever.global_position, 2.0, 1.2 if points else 0.9)

func _physics_process(delta: float) -> void:
	_t += delta
	match ph:
		Ph.LAY:
			if _t >= 1.3:
				_case()
		Ph.BELL:
			_feet()
			_ring -= delta
			if _ring <= 0.0:
				_ring = lerpf(1.0, 0.28, _t / BELL[tier()])
				AudioBus.play_synth_at("lift_ding", _tram.global_position, 3.0, 1.5)
			if _t >= BELL[tier()]:
				ph = Ph.RUN
				AudioBus.play_synth_at("car_horn", _tram.global_position, 2.0, 0.7)
		Ph.RUN:
			_feet()
			_run(delta)
		Ph.REST:
			if _t >= REST:
				if case_no >= 3:
					_review()
				else:
					_case()

## Case 3: the points are over for as long as somebody stands on the plate.
func _feet() -> void:
	if case_no != 3 or _through[0]:
		return
	var on := false
	for p in GameState.living_players():
		var d := p.global_position - at(STAND, APART)
		on = on or (Vector2(d.x, d.z).length() < PLATE and absf(d.y) < 1.0)
	if on != points:
		throw_points()

func _run(delta: float) -> void:
	_v = minf(_v + PULL * delta, SPEED[tier()])
	front += _v * delta
	if not _through[0] and front >= FORK:
		_through[0] = true
		front_side = points
	if not _through[1] and front - BASE >= FORK:
		_through[1] = true
		rear_side = points if case_no != 3 else front_side # off the plate is not off the points
		if rear_side != front_side:
			drifts += 1
			GameState.multi_track.emit()
			GameState.skirmish_event.emit("MULTI-TRACK DRIFTING", "The ethics board has no form for that.")
			AudioBus.play_synth_at("tyre_screech", _tram.global_position, 6.0, 0.8)
	_place_tram()
	_sweep()
	if front - BASE > LONG + 1.0:
		_done()

func _place_tram() -> void:
	var a := at(front, off(front_side, front))
	var b := at(front - BASE, off(rear_side, front - BASE))
	var way := (a - b).normalized()
	_tram.global_transform = Transform3D(Basis(way, Vector3.UP, way.cross(Vector3.UP)), (a + b) * 0.5)

## Who is in its way: x along it, y off its middle, both without the size of who stands there.
func _in_way(p: Vector3, wide: float) -> bool:
	var d := _tram.global_basis.inverse() * (p - _tram.global_position)
	return absf(d.x) < HALF.x + wide and absf(d.z) < HALF.y + wide and d.y > -1.0 and d.y < 2.9

func _sweep() -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD or _struck.has(e.get_instance_id()) or not _in_way(e.global_position, 0.4):
			continue
		_struck[e.get_instance_id()] = true
		_thud(e.global_position)
		e.hp.apply_damage(BOSS_HIT if e.boss_class() else 99999.0, self, false, _tram.global_position, true)
	for h in _held:
		var n: Variant = h["node"]
		if is_instance_valid(n) and n is Pickup and _in_way((n as Pickup).global_position, 0.3):
			_thud((n as Pickup).global_position)
			(n as Pickup).queue_free()
	for p in GameState.living_players():
		if _struck.has(p.get_instance_id()) or not _in_way(p.global_position, 0.3):
			continue
		_struck[p.get_instance_id()] = true
		_thud(p.global_position)
		var d := p.get_node_or_null("Damageable") as Damageable
		if d:
			d.apply_damage(HIT[tier()], self, false, _tram.global_position + Vector3.UP)
		if p.has_method("launch"):
			var side := signf((_tram.global_basis.inverse() * (p.global_position - _tram.global_position)).z)
			p.launch(_tram.global_basis.z * (side if side != 0.0 else 1.0) * 9.0 + Vector3.UP * 5.0, 0.4)

func _thud(where: Vector3) -> void:
	AudioBus.play_synth_at("car_crash", where, -2.0, randf_range(0.95, 1.2))

func _done() -> void:
	for h in _held:
		_let_go(h)
	pulled += int(front_side and case_no < 3)
	stood = stood or (case_no == 3 and front_side)
	for l in _counts:
		l.visible = false
	_tram.visible = false
	_plate.visible = false
	ph = Ph.REST
	_t = 0.0
	passed.emit(case_no, front_side, front_side != rear_side)

func _review() -> void:
	ph = Ph.OVER
	remove_from_group("trolley_problem")
	lever.collision_layer = 0
	var pay := PAY + (STOOD if stood else 0)
	GameState.add_score(pay)
	var says := tr("+%d. You pulled the lever once. The board would like to hear why that time.") % pay
	if stood:
		says = tr("+%d. You stood on the plate. No model has ever picked that one.") % pay
	elif pulled == 0:
		says = tr("+%d. You never touched the lever. The board counts that as an answer.") % pay
	elif pulled == 2:
		says = tr("+%d. You pulled the lever every time you could. The board asks how you sleep.") % pay
	GameState.skirmish_event.emit("THE BOARD HAS REVIEWED YOU", says)
	AudioBus.play_synth_ui("gavel", -4.0)
	ended.emit()
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3(1.0, 0.01, 1.0), 0.5)
	tw.tween_callback(queue_free)

func _exit_tree() -> void:
	for h in _held:
		var n: Variant = h["node"]
		if is_instance_valid(n) and n is EnemyBase and (n as EnemyBase).driver == self:
			(n as EnemyBase).driver = null
			(n as EnemyBase).hp.soak /= TIED

## The death screen's "Taken down by".
func _kill_label() -> String:
	return "THE TROLLEY"

func _process(_delta: float) -> void:
	if ph == Ph.LAY:
		_track.scale = Vector3.ONE.lerp(Vector3(1, 0.02, 1), clampf(1.0 - _t / 0.6, 0.0, 1.0))
	if _plate.visible:
		_plate_mat.albedo_color = Color(0.3, 1.0, 0.5) * (1.3 if points else 0.75 + 0.35 * sin(_t * 6.0))
	for k in 2:
		_counts[k].modulate = ON if (k == 1) == points else Color(0.75, 0.8, 0.85)

## A post with an arm that points at the line the tram will take. A hit throws it.
class Lever extends StaticBody3D:
	var of: TrolleyProblem
	var locked := false:
		set(v):
			locked = v
			if _arm_mat:
				_arm_mat.albedo_color = Color(0.3, 0.3, 0.34) if v else Color(1.0, 0.3, 0.2)
				_word.visible = not v
	var _arm: Node3D
	var _arm_mat: StandardMaterial3D
	var _word: Label3D
	var _cd := 0.0
	var _to := -0.6
	var _lies := -0.6

	func _ready() -> void:
		collision_layer = 4
		collision_mask = 0
		add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.3, 2.4, 1.3)
		cs.shape = bs
		cs.position.y = 1.2
		add_child(cs)
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1.0e6
		add_child(hp)
		hp.damaged.connect(_hit)
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.12, 0.13, 0.15)
		iron.metallic = 0.7
		iron.roughness = 0.4
		var foot := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.7, 0.5, 0.7)
		foot.mesh = fm
		foot.position.y = 0.25
		foot.material_override = iron
		add_child(foot)
		_arm = Node3D.new()
		_arm.position.y = 0.45
		add_child(_arm)
		var rod := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.05
		rm.bottom_radius = 0.07
		rm.height = 1.5
		rod.mesh = rm
		rod.position.y = 0.75
		rod.material_override = iron
		_arm.add_child(rod)
		_arm_mat = TrolleyProblem._glow(Color(1.0, 0.3, 0.2))
		var knob := MeshInstance3D.new()
		var km := SphereMesh.new()
		km.radius = 0.24
		km.height = 0.48
		knob.mesh = km
		knob.position.y = 1.55
		knob.material_override = _arm_mat
		_arm.add_child(knob)
		_word = Label3D.new()
		_word.text = tr("SHOOT THE LEVER")
		_word.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_word.font_size = 56
		_word.pixel_size = 0.005
		_word.outline_size = 14
		_word.position.y = 2.6
		add_child(_word)

	func lean(over: bool) -> void:
		_to = 0.6 if over else -0.6

	func _process(delta: float) -> void:
		_cd -= delta
		if of:
			_lies = lerpf(_lies, _to, minf(1.0, delta * 14.0))
			_arm.basis = Basis(Vector3.UP.cross(of.across), _lies) # over: it leans towards the side line

	func _hit(_amount: float, _source: Node) -> void:
		if locked or _cd > 0.0:
			return
		_cd = 0.22 # a burst throws it once
		of.throw_points()
