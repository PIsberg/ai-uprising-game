class_name DreamRoom
# @lat: [[level-system#The Lift That Dreams]]
extends NavigationRegion3D
## The one floor a DreamLift remembers: the staff break room of B-7. Every thing in it is
## drawn the way it is, or the way a model makes it up: a hand with six fingers, a clock
## with thirteen hours, a lamp that hangs from nothing.
##
## Origin: the middle of the floor. The lift comes in through the wall at -z.

signal shot(thing: Thing, amount: float, source: Node)

const HALF := Vector2(6.5, 5.0)
const HIGH := 3.4
const GAP := 1.8 ## half the front of the cab that stands in the wall at -z

## `tier`: 0 is seen at a glance, 2 has to be looked for. `called`: what the player missed.
const THINGS := [
	{"key": "chair", "at": Vector3(-0.55, 0, 1.15), "yaw": 180, "tier": 0, "called": "THE CHAIR"},
	{"key": "chair", "at": Vector3(0.55, 0, 1.15), "yaw": 180, "tier": 0, "called": "THE CHAIR"},
	{"key": "chair", "at": Vector3(-0.55, 0, -0.55), "yaw": 0, "tier": 0, "called": "THE CHAIR"},
	{"key": "chair", "at": Vector3(0.55, 0, -0.55), "yaw": 0, "tier": 0, "called": "THE CHAIR"},
	{"key": "sink", "at": Vector3(6.5, 0, -0.6), "yaw": -90, "tier": 0, "called": "THE SINK"},
	{"key": "plant", "at": Vector3(-5.8, 0, 4.3), "yaw": 0, "tier": 0, "called": "THE PLANT"},
	{"key": "lamp", "at": Vector3(-3.7, 3.4, 0.2), "yaw": 0, "tier": 1, "called": "THE LAMP"},
	{"key": "lamp", "at": Vector3(0, 3.4, 0.2), "yaw": 0, "tier": 1, "called": "THE LAMP"},
	{"key": "lamp", "at": Vector3(3.7, 3.4, 0.2), "yaw": 0, "tier": 1, "called": "THE LAMP"},
	{"key": "extinguisher", "at": Vector3(2.35, 0, 5.0), "yaw": 180, "tier": 1, "called": "THE FIRE EXTINGUISHER"},
	{"key": "mug", "at": Vector3(0.3, 0.78, 0.2), "yaw": 30, "tier": 1, "called": "THE MUG"},
	{"key": "lockers", "at": Vector3(4.9, 0, 5.0), "yaw": 180, "tier": 1, "called": "THE LOCKERS"},
	{"key": "vending", "at": Vector3(0.9, 0, 5.0), "yaw": 180, "tier": 1, "called": "THE VENDING MACHINE"},
	{"key": "portrait", "at": Vector3(-1.5, 1.75, 5.0), "yaw": 180, "tier": 1, "called": "THE EMPLOYEE OF THE MONTH"},
	{"key": "stencil", "at": Vector3(-6.5, 2.05, -2.2), "yaw": 90, "tier": 1, "called": "THE NUMBER ON THE WALL"},
	{"key": "board", "at": Vector3(-6.5, 1.8, 1.2), "yaw": 90, "tier": 1, "called": "THE ACCIDENT BOARD"},
	{"key": "vent", "at": Vector3(-3.4, 2.6, -5.0), "yaw": 0, "tier": 1, "called": "THE VENT"},
	{"key": "pipe", "at": Vector3(6.5, 3.05, 0), "yaw": -90, "tier": 1, "called": "THE PIPE"},
	{"key": "poster", "at": Vector3(6.5, 1.95, -0.6), "yaw": -90, "tier": 2, "called": "THE POSTER"},
	{"key": "clock", "at": Vector3(3.2, 2.25, -5.0), "yaw": 0, "tier": 2, "called": "THE CLOCK"},
	{"key": "calendar", "at": Vector3(6.5, 1.75, 2.4), "yaw": -90, "tier": 2, "called": "THE CALENDAR"},
	{"key": "door", "at": Vector3(-4.0, 0, 5.0), "yaw": 180, "tier": 2, "called": "THE DOOR"},
	{"key": "sign", "at": Vector3(-4.0, 2.72, 5.0), "yaw": 180, "tier": 2, "called": "THE EXIT SIGN"},
	{"key": "table", "at": Vector3(0, 0, 0.3), "yaw": 0, "tier": 2, "called": "THE TABLE"},
	{"key": "mop", "at": Vector3(-6.5, 0, -4.1), "yaw": 90, "tier": 2, "called": "THE MOP"},
]
## Where robots stand or arrive, on bare floor.
const SPOTS: Array[Vector3] = [Vector3(-3.2, 0, 2.9), Vector3(3.6, 0, 2.7), Vector3(4.6, 0, -2.6), Vector3(-4.4, 0, -0.8), Vector3(0.2, 0, 3.0)]

const WHITE := Color(0.86, 0.85, 0.79)
const STEEL := Color(0.52, 0.55, 0.57)
const DARK := Color(0.1, 0.11, 0.12)
const WOOD := Color(0.42, 0.27, 0.15)
const GREEN := Color(0.3, 1.0, 0.6)

## One thing in the room, with everything of it that a shot can hit.
class Thing:
	extends StaticBody3D
	var key := ""
	var called := ""
	var tier := 0
	var wrong := false        ## drawn as made up
	var asked := false        ## the player has had an answer about it on this floor
	var look: Node3D
	var shape: CollisionShape3D
	var stamp: Label3D
	var hp: Damageable
	var move: Callable        ## what it does by itself: called with the room's clock
	var flick := 0.0          ## s it still flickers between the two

var things: Array[Thing] = []
var _mats := {}
var _t := 0.0

func _ready() -> void:
	var nm := NavigationMesh.new()
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	navigation_mesh = nm
	_shell()
	for d: Dictionary in THINGS:
		_place(d)
	show_room(false)
	_bake.call_deferred()

func _bake() -> void:
	if is_inside_tree():
		bake_navigation_mesh(false)

## There, or not: robots of the level have no business on this floor's mesh.
func show_room(on: bool) -> void:
	visible = on
	enabled = on

func _place(d: Dictionary) -> void:
	var t := Thing.new()
	t.key = d["key"]
	t.name = "%s%d" % [t.key.capitalize(), things.size()]
	t.called = d["called"]
	t.tier = d["tier"]
	t.collision_layer = 1 | 4 # what a player's shot and blow look for, and what stops them
	t.collision_mask = 0
	t.add_to_group("shot_panel")
	t.position = d["at"]
	t.rotation_degrees.y = d["yaw"]
	t.look = Node3D.new()
	t.add_child(t.look)
	t.shape = CollisionShape3D.new()
	t.shape.shape = BoxShape3D.new()
	t.add_child(t.shape)
	t.stamp = _write(t, Vector3.ZERO, 46, "", Color(1.0, 0.3, 0.2))
	t.stamp.outline_size = 14
	t.stamp.outline_modulate = Color(0, 0, 0, 0.85)
	t.stamp.no_depth_test = true
	t.stamp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	t.hp = Damageable.new()
	t.hp.name = "Damageable"
	t.hp.max_health = 1.0e9
	t.add_child(t.hp)
	add_child(t)
	things.append(t)
	t.hp.damaged.connect(func(amount: float, source: Node) -> void:
		t.hp.current_health = t.hp.max_health
		shot.emit(t, amount, source))
	dress(t, false)

## Draw `t` as it is, or as it is not.
func dress(t: Thing, wrong: bool) -> void:
	t.wrong = wrong
	t.move = Callable()
	for c in t.look.get_children():
		c.free()
	t.look.transform = Transform3D()
	var box: AABB = call("_draw_" + t.key, t, t.look, wrong)
	(t.shape.shape as BoxShape3D).size = box.size
	t.shape.position = box.get_center()
	t.stamp.position = box.get_center() + Vector3(0, 0, minf(0.5, box.size.z * 0.5 + 0.1))

func of(key: String) -> Array[Thing]:
	var out: Array[Thing] = []
	for t in things:
		if t.key == key:
			out.append(t)
	return out

func mark(t: Thing, text: String) -> void:
	t.stamp.text = tr(text)

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	for t in things:
		if t.flick > 0.0:
			t.flick -= delta
			t.look.visible = t.flick <= 0.0 or fmod(t.flick, 0.12) > 0.05
			t.look.position.x = 0.0 if t.flick <= 0.0 else randf_range(-0.05, 0.05)
		if t.move.is_valid():
			t.move.call(_t)

# ---------- the room ----------

func _shell() -> void:
	var body := StaticBody3D.new()
	body.name = "Shell"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("surf_concrete")
	add_child(body)
	var floor_mat := SchoolHall._floor_mat(1, Color(0.3, 0.36, 0.33), Color(0.2, 0.25, 0.23))
	var paint := _mat(Color(0.6, 0.63, 0.55), 0.9)
	var dado := _mat(Color(0.16, 0.29, 0.24), 0.7)
	var top := _mat(Color(0.2, 0.22, 0.21), 0.95)
	var w := HALF.x
	var d := HALF.y
	_wall(body, Vector3(w * 2 + 0.4, 0.3, d * 2 + 0.4), Vector3(0, -0.15, 0), floor_mat)
	_wall(body, Vector3(w * 2 + 0.4, 0.3, d * 2 + 0.4), Vector3(0, HIGH + 0.15, 0), top)
	_wall(body, Vector3(w * 2 + 0.4, HIGH, 0.3), Vector3(0, HIGH * 0.5, d + 0.15), paint)
	for s: float in [-1.0, 1.0]:
		_wall(body, Vector3(0.3, HIGH, d * 2), Vector3(s * (w + 0.15), HIGH * 0.5, 0), paint)
		_wall(body, Vector3(w - GAP + 0.2, HIGH, 0.3), Vector3(s * (w + GAP + 0.2) * 0.5, HIGH * 0.5, -d - 0.15), paint)
		_box(body, Vector3(0.03, 1.1, d * 2), Vector3(s * (w - 0.015), 0.55, 0), dado)
		_box(body, Vector3(w - GAP, 1.1, 0.03), Vector3(s * (w + GAP) * 0.5, 0.55, -d + 0.015), dado)
	_wall(body, Vector3(GAP * 2, HIGH - 2.9, 0.3), Vector3(0, (HIGH + 2.9) * 0.5, -d - 0.15), paint)
	_box(body, Vector3(w * 2, 1.1, 0.03), Vector3(0, 0.55, d - 0.015), dado)
	for i in 5: # the seams of the ceiling's panels
		_box(body, Vector3(w * 2, 0.02, 0.05), Vector3(0, HIGH - 0.01, -d + 1.0 + i * 2.0), _mat(Color(0.12, 0.13, 0.13), 0.9))

func _wall(on: StaticBody3D, size: Vector3, at: Vector3, mat: Material) -> void:
	_box(on, size, at, mat)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	on.add_child(cs)

# ---------- the things: x along the wall, y up, z into the room ----------

func _draw_chair(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var seat := _mat(Color(0.72, 0.36, 0.14), 0.6)
	var leg := _mat(STEEL, 0.35, 0.8)
	_box(on, Vector3(0.44, 0.05, 0.42), Vector3(0, 0.46, 0), seat)
	_box(on, Vector3(0.44, 0.3, 0.04), Vector3(0, 0.8, -0.21), seat)
	for x: float in [-0.19, 0.19]:
		_box(on, Vector3(0.03, 0.46, 0.03), Vector3(x, 0.23, 0.18), leg)
		_box(on, Vector3(0.03, 0.92, 0.03), Vector3(x, 0.46, -0.2), leg)
	if wrong: # stands on the ceiling
		on.transform = Transform3D(Basis(Vector3.BACK, PI), Vector3(0, HIGH, 0))
		return AABB(Vector3(-0.24, HIGH - 0.96, -0.24), Vector3(0.48, 0.96, 0.46))
	return AABB(Vector3(-0.24, 0, -0.24), Vector3(0.48, 0.96, 0.46))

func _draw_table(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var top := _mat(WHITE, 0.4)
	var leg := _mat(STEEL, 0.35, 0.8)
	_box(on, Vector3(1.9, 0.05, 0.95), Vector3(0, 0.755, 0), top)
	_box(on, Vector3(1.7, 0.06, 0.75), Vector3(0, 0.7, 0), leg)
	for x: float in [-0.86, 0.86]:
		for z: float in [-0.4, 0.4]:
			if not (wrong and x > 0.0 and z < 0.0): # one leg short
				_box(on, Vector3(0.06, 0.73, 0.06), Vector3(x, 0.365, z), leg)
	return AABB(Vector3(-0.95, 0, -0.48), Vector3(1.9, 0.78, 0.96))

func _draw_mug(t: Thing, on: Node3D, wrong: bool) -> AABB:
	var clay := _mat(Color(1.0, 0.55, 0.12), 0.35)
	_tube(on, 0.075, 0.17, Vector3(0, 0.085, 0), Vector3.UP, clay)
	_tube(on, 0.062, 0.01, Vector3(0, 0.168, 0), Vector3.UP, _mat(Color(0.13, 0.07, 0.04), 0.2))
	var ring := TorusMesh.new()
	ring.inner_radius = 0.035
	ring.outer_radius = 0.055
	_mesh(on, ring, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0.085, 0.09, 0)), clay)
	if wrong: # nobody is holding it
		t.move = func(s: float) -> void: on.position.y = 0.5 + 0.05 * sin(s * 1.4)
		on.position.y = 0.5
		return AABB(Vector3(-0.12, 0.4, -0.12), Vector3(0.26, 0.38, 0.24))
	return AABB(Vector3(-0.1, 0, -0.1), Vector3(0.24, 0.2, 0.2))

func _draw_plant(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var pot := CylinderMesh.new()
	pot.top_radius = 0.24
	pot.bottom_radius = 0.17
	pot.height = 0.42
	_mesh(on, pot, Transform3D(Basis(), Vector3(0, 0.21, 0)), _mat(Color(0.62, 0.28, 0.16), 0.85))
	_tube(on, 0.21, 0.02, Vector3(0, 0.42, 0), Vector3.UP, _mat(Color(0.09, 0.06, 0.04), 1.0))
	var leaf := SphereMesh.new()
	leaf.radius = 0.5
	leaf.height = 1.0
	leaf.radial_segments = 8
	leaf.rings = 5
	var green := _mat(Color(0.16, 0.46, 0.18), 0.6)
	for i in 11:
		var lean := 0.18 + 0.1 * (i % 4)
		var b := Basis(Vector3.UP, i * 2.4) * Basis(Vector3.RIGHT, lean)
		var tall := 1.05 - 0.07 * (i % 4)
		_mesh(on, leaf, Transform3D(b * Basis.from_scale(Vector3(0.14, tall, 0.03)), Vector3(0, 0.42, 0) + b.y * tall * 0.46), green)
	if wrong: # grows down
		on.transform = Transform3D(Basis(Vector3.BACK, PI), Vector3(0, 1.45, 0))
	return AABB(Vector3(-0.42, 0, -0.42), Vector3(0.84, 1.45, 0.84))

func _draw_sink(t: Thing, on: Node3D, wrong: bool) -> AABB:
	var china := _mat(Color(0.88, 0.9, 0.9), 0.15)
	_box(on, Vector3(0.74, 0.2, 0.5), Vector3(0, 0.84, 0.26), china)
	_box(on, Vector3(0.6, 0.01, 0.36), Vector3(0, 0.946, 0.28), _mat(Color(0.5, 0.54, 0.55), 0.3))
	_tube(on, 0.05, 0.74, Vector3(0, 0.37, 0.16), Vector3.UP, _mat(STEEL, 0.3, 0.9))
	_tube(on, 0.02, 0.24, Vector3(0, 1.06, 0.07), Vector3.UP, _mat(STEEL, 0.2, 1.0))
	_tube(on, 0.02, 0.2, Vector3(0, 1.18, 0.16), Vector3.BACK, _mat(STEEL, 0.2, 1.0))
	if not wrong:
		return AABB(Vector3(-0.38, 0, 0), Vector3(0.76, 1.24, 0.54))
	# The water runs, and falls up.
	var water := _mat(Color(0.5, 0.85, 1.0, 0.55), 0.1, 0.0, 0.5)
	var jet := _tube(on, 0.035, HIGH - 0.95, Vector3(0, (HIGH + 0.95) * 0.5, 0.27), Vector3.UP, water)
	var pool := _tube(on, 0.3, 0.012, Vector3(0, HIGH - 0.01, 0.34), Vector3.UP, water)
	t.move = func(s: float) -> void:
		jet.scale = Vector3(1.0 + 0.2 * sin(s * 23.0), 1.0, 1.0 + 0.2 * cos(s * 19.0))
		pool.scale = Vector3(1.0 + 0.06 * sin(s * 3.0), 1.0, 1.0 + 0.06 * cos(s * 2.6))
	return AABB(Vector3(-0.38, 0, 0), Vector3(0.76, HIGH, 0.64))

func _draw_lamp(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var cord := _mat(DARK, 0.8)
	if wrong: # hangs from nothing
		_tube(on, 0.012, 0.12, Vector3(0, -0.06, 0), Vector3.UP, cord)
	else:
		_tube(on, 0.012, 0.66, Vector3(0, -0.33, 0), Vector3.UP, cord)
	var shade := CylinderMesh.new()
	shade.top_radius = 0.07
	shade.bottom_radius = 0.36
	shade.height = 0.24
	shade.cap_bottom = false
	_mesh(on, shade, Transform3D(Basis(), Vector3(0, -0.76, 0)), _mat(Color(0.12, 0.34, 0.27), 0.4))
	var bulb := SphereMesh.new()
	bulb.radius = 0.08
	bulb.height = 0.16
	_mesh(on, bulb, Transform3D(Basis(), Vector3(0, -0.86, 0)), _mat(Color(1.0, 0.88, 0.66), 0.5, 0.0, 5.0))
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.87, 0.68)
	light.light_energy = 2.1
	light.omni_range = 7.5
	light.position.y = -1.05
	on.add_child(light)
	return AABB(Vector3(-0.36, -0.95, -0.36), Vector3(0.72, 0.95, 0.72))

func _draw_extinguisher(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var red := _mat(Color(0.12, 0.3, 0.9) if wrong else Color(0.85, 0.07, 0.05), 0.3)
	_tube(on, 0.1, 0.52, Vector3(0, 1.0, 0.14), Vector3.UP, red)
	_tube(on, 0.04, 0.1, Vector3(0, 1.3, 0.14), Vector3.UP, _mat(DARK, 0.4))
	_box(on, Vector3(0.2, 0.03, 0.04), Vector3(0.04, 1.36, 0.14), _mat(DARK, 0.4))
	_tube(on, 0.014, 0.42, Vector3(0.12, 1.1, 0.16), Vector3.UP, _mat(DARK, 0.7))
	_box(on, Vector3(0.24, 0.3, 0.02), Vector3(0, 1.72, 0.01), red)
	_tube(on, 0.05, 0.16, Vector3(0, 1.7, 0.03), Vector3.UP, _mat(WHITE, 0.6))
	return AABB(Vector3(-0.17, 0.72, 0), Vector3(0.34, 1.17, 0.26))

func _draw_lockers(t: Thing, on: Node3D, wrong: bool) -> AABB:
	var shell := _mat(Color(0.2, 0.33, 0.4), 0.45, 0.4)
	var leaf := _mat(Color(0.26, 0.42, 0.5), 0.4, 0.4)
	_box(on, Vector3(2.04, 2.0, 0.5), Vector3(0, 1.0, 0.26), shell)
	for i in 4:
		var x := 0.75 - i * 0.5 # read from the left by who stands in front
		_box(on, Vector3(0.45, 1.86, 0.03), Vector3(-x, 1.0, 0.52), leaf)
		for k in 4:
			_box(on, Vector3(0.26, 0.02, 0.01), Vector3(-x, 1.58 + k * 0.06, 0.54), _mat(DARK, 0.8))
		_box(on, Vector3(0.03, 0.12, 0.03), Vector3(-x + 0.17, 1.05, 0.55), _mat(STEEL, 0.25, 0.9))
		_write(on, Vector3(-x, 1.36, 0.545), 60, str(i + 1), WHITE)
	if wrong: # they breathe
		t.move = func(s: float) -> void:
			var b := sin(s * 1.7)
			on.scale = Vector3(1.0 + 0.05 * b, 1.0 + 0.025 * b, 1.0 + 0.3 * maxf(0.0, b))
	return AABB(Vector3(-1.04, 0, 0), Vector3(2.08, 2.04, 0.58))

func _draw_vending(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(1.12, 2.05, 0.8), Vector3(0, 1.025, 0.4), _mat(Color(0.5, 0.08, 0.09), 0.35))
	_box(on, Vector3(0.74, 1.15, 0.02), Vector3(-0.12, 1.12, 0.81), _mat(Color(0.03, 0.05, 0.06), 0.1))
	for row in 4:
		for i in 4:
			_tube(on, 0.055, 0.16, Vector3(-0.38 + i * 0.17, 0.68 + row * 0.27, 0.84), Vector3.UP,
					_mat(Color.from_hsv(fmod(0.08 + row * 0.27, 1.0), 0.75, 0.85), 0.25, 0.0, 0.35))
	_box(on, Vector3(0.13, 0.3, 0.03), Vector3(0.42, 1.2, 0.82), _mat(DARK, 0.4))
	_box(on, Vector3(0.09, 0.05, 0.02), Vector3(0.42, 1.28, 0.84), _mat(GREEN, 0.5, 0.0, 2.0))
	_box(on, Vector3(0.6, 0.18, 0.02), Vector3(-0.12, 0.3, 0.81), _mat(DARK, 0.6))
	var l := _write(on, Vector3(0, 1.86, 0.82), 58, tr("COLD OIL").replace(" ", char(160)), Color(1.0, 0.9, 0.6), 0.98) # on one line
	if wrong: # in mirror writing
		l.scale.x = -1.0
	return AABB(Vector3(-0.56, 0, 0), Vector3(1.12, 2.05, 0.9))

func _draw_portrait(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(0.92, 1.16, 0.05), Vector3(0, 0, 0.025), _mat(WOOD, 0.5))
	_box(on, Vector3(0.78, 1.02, 0.02), Vector3(0, 0, 0.05), _mat(Color(0.42, 0.5, 0.46), 0.8))
	_box(on, Vector3(0.44, 0.38, 0.02), Vector3(0, 0.12, 0.065), _mat(Color(0.75, 0.76, 0.72), 0.5))
	_box(on, Vector3(0.6, 0.2, 0.02), Vector3(0, -0.2, 0.064), _mat(Color(0.3, 0.36, 0.4), 0.6))
	_box(on, Vector3(0.02, 0.12, 0.02), Vector3(0, 0.36, 0.065), _mat(DARK, 0.5))
	var eyes: Array[Vector3] = [Vector3(-0.11, 0.13, 0.08), Vector3(0.11, 0.13, 0.08)]
	if wrong: # the staff has two
		eyes.append(Vector3(0, 0.25, 0.08))
	for e in eyes:
		_tube(on, 0.05, 0.02, e, Vector3.BACK, _mat(DARK, 0.4))
		_tube(on, 0.03, 0.03, e, Vector3.BACK, _mat(Color(0.3, 0.9, 1.0), 0.4, 0.0, 2.2))
	_box(on, Vector3(0.2, 0.03, 0.02), Vector3(0, -0.02, 0.075), _mat(DARK, 0.4))
	_write(on, Vector3(0, -0.4, 0.066), 21, tr("EMPLOYEE OF THE MONTH"), WHITE, 0.72)
	return AABB(Vector3(-0.46, -0.58, 0), Vector3(0.92, 1.16, 0.1))

func _draw_stencil(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_write(on, Vector3(0, 0, 0.012), 190, "7-B" if wrong else "B-7", Color(0.95, 0.72, 0.25), 1.9)
	_box(on, Vector3(1.8, 0.05, 0.012), Vector3(0, -0.62, 0.006), _mat(Color(0.95, 0.72, 0.25), 0.9))
	return AABB(Vector3(-0.95, -0.65, 0), Vector3(1.9, 1.25, 0.05))

func _draw_board(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(1.5, 1.1, 0.05), Vector3(0, 0, 0.025), _mat(Color(0.93, 0.8, 0.2), 0.6))
	_box(on, Vector3(0.62, 0.5, 0.02), Vector3(0, -0.2, 0.055), _mat(DARK, 0.5))
	_write(on, Vector3(0, 0.33, 0.055), 34, tr("DAYS WITHOUT AN ACCIDENT"), DARK, 1.36)
	_write(on, Vector3(0, -0.2, 0.07), 96, "-1" if wrong else "0", Color(1.0, 0.35, 0.2))
	return AABB(Vector3(-0.75, -0.55, 0), Vector3(1.5, 1.1, 0.08))

func _draw_vent(t: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(1.1, 0.56, 0.02), Vector3(0, 0, 0.01), _mat(Color(0.01, 0.01, 0.01), 1.0))
	for y: float in [-0.27, 0.27]:
		_box(on, Vector3(1.16, 0.05, 0.09), Vector3(0, y, 0.045), _mat(STEEL, 0.4, 0.6))
	for x: float in [-0.56, 0.56]:
		_box(on, Vector3(0.05, 0.56, 0.09), Vector3(x, 0, 0.045), _mat(STEEL, 0.4, 0.6))
	for i in 4:
		_box(on, Vector3(1.08, 0.03, 0.05), Vector3(0, -0.165 + i * 0.11, 0.05), _mat(STEEL, 0.4, 0.6))
	if wrong: # somebody is in there
		var eyes := Node3D.new()
		on.add_child(eyes)
		for x: float in [-0.13, 0.13]:
			_tube(eyes, 0.045, 0.01, Vector3(x, 0, 0.03), Vector3.BACK, _mat(Color(1.0, 0.16, 0.08), 0.5, 0.0, 6.0))
		t.move = func(s: float) -> void: eyes.visible = fmod(s, 3.1) > 0.16
	return AABB(Vector3(-0.58, -0.3, 0), Vector3(1.16, 0.6, 0.12))

func _draw_pipe(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var iron := _mat(Color(0.55, 0.3, 0.2), 0.5, 0.6)
	var long := HALF.y * 2.0
	if wrong: # runs, stops, and runs on
		_tube(on, 0.08, 3.4, Vector3(-long * 0.5 + 1.7, 0, 0.14), Vector3.RIGHT, iron)
		_tube(on, 0.08, long - 4.3, Vector3(2.15, 0, 0.14), Vector3.RIGHT, iron)
	else:
		_tube(on, 0.08, long, Vector3(0, 0, 0.14), Vector3.RIGHT, iron)
	for x: float in [-4.4, -2.0, 0.4, 2.8, 4.4]:
		_tube(on, 0.105, 0.09, Vector3(x, 0, 0.14), Vector3.RIGHT, _mat(STEEL, 0.4, 0.8))
	var wheel := TorusMesh.new()
	wheel.inner_radius = 0.09
	wheel.outer_radius = 0.13
	_mesh(on, wheel, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(2.0, 0, 0.3)), _mat(Color(0.8, 0.1, 0.06), 0.4))
	return AABB(Vector3(-long * 0.5, -0.13, 0), Vector3(long, 0.26, 0.34))

func _draw_poster(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(0.92, 1.2, 0.02), Vector3(0, 0, 0.01), _mat(Color(0.2, 0.5, 0.72), 0.7))
	var skin := _mat(Color(0.97, 0.84, 0.7), 0.7)
	var n := 5 if wrong else 4 # and a thumb
	_box(on, Vector3(0.075 * n + 0.01, 0.26, 0.02), Vector3(0, -0.02, 0.03), skin)
	for i in n:
		var x := (i - (n - 1) * 0.5) * 0.078
		var tall: float = [0.24, 0.3, 0.32, 0.27, 0.2][i]
		_box(on, Vector3(0.06, tall, 0.02), Vector3(x, 0.1 + tall * 0.5, 0.03), skin)
	_mesh(on, _block(Vector3(0.065, 0.24, 0.02)), Transform3D(Basis(Vector3.BACK, 0.75), Vector3(-0.075 * n * 0.5 - 0.08, 0.03, 0.03)), skin)
	_write(on, Vector3(0, -0.4, 0.025), 34, tr("WASH YOUR HANDS"), WHITE, 0.84)
	return AABB(Vector3(-0.46, -0.6, 0), Vector3(0.92, 1.2, 0.05))

func _draw_clock(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_tube(on, 0.52, 0.05, Vector3(0, 0, 0.025), Vector3.BACK, _mat(DARK, 0.4))
	_tube(on, 0.48, 0.02, Vector3(0, 0, 0.045), Vector3.BACK, _mat(WHITE, 0.5))
	var hours := 13 if wrong else 12
	for i in hours:
		var a := TAU * (i + 1) / hours
		_write(on, Vector3(sin(a) * 0.39, cos(a) * 0.39, 0.06), 34, str(i + 1), DARK)
	# 03:13, when it all began (level restore).
	for h: Array in [[3.0 + 13.0 / 60.0, 12.0, 0.24, 0.035], [13.0, 60.0, 0.35, 0.02]]:
		var a: float = -TAU * h[0] / h[1]
		var b := Basis(Vector3.BACK, a)
		_mesh(on, _block(Vector3(h[3], h[2], 0.01)), Transform3D(b, b.y * h[2] * 0.42 + Vector3(0, 0, 0.066)), _mat(DARK, 0.4))
	return AABB(Vector3(-0.52, -0.52, 0), Vector3(1.04, 1.04, 0.08))

func _draw_calendar(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(1.0, 1.1, 0.02), Vector3(0, 0, 0.01), _mat(WHITE, 0.8))
	_box(on, Vector3(1.0, 0.24, 0.02), Vector3(0, 0.43, 0.015), _mat(Color(0.7, 0.12, 0.1), 0.6))
	_write(on, Vector3(0, 0.43, 0.03), 40, tr("FEBRUARY"), WHITE, 0.9)
	for day in (32 if wrong else 28):
		_write(on, Vector3(-0.4 + (day % 7) * 0.134, 0.2 - floorf(day / 7.0) * 0.16, 0.025), 24, str(day + 1),
				Color(0.75, 0.1, 0.08) if day % 7 == 6 else DARK)
	return AABB(Vector3(-0.5, -0.55, 0), Vector3(1.0, 1.1, 0.05))

func _draw_door(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(1.3, 2.3, 0.08), Vector3(0, 1.15, 0.04), _mat(DARK, 0.6))
	_box(on, Vector3(1.08, 2.16, 0.08), Vector3(0, 1.08, 0.08), _mat(Color(0.5, 0.6, 0.56), 0.6))
	_box(on, Vector3(0.96, 0.28, 0.02), Vector3(0, 0.2, 0.125), _mat(STEEL, 0.3, 0.9))
	var brass := _mat(Color(0.95, 0.7, 0.25), 0.25, 0.9)
	for y: float in [0.45, 1.08, 1.72]:
		_box(on, Vector3(0.08, 0.2, 0.05), Vector3(-0.52, y, 0.14), brass)
	var x := -0.36 if wrong else 0.42 # beside the hinges it opens nothing
	_box(on, Vector3(0.09, 0.26, 0.02), Vector3(x, 1.05, 0.125), brass)
	_box(on, Vector3(0.22, 0.045, 0.045), Vector3(x + (0.07 if wrong else -0.07), 1.08, 0.18), brass)
	return AABB(Vector3(-0.65, 0, 0), Vector3(1.3, 2.3, 0.22))

func _draw_sign(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	_box(on, Vector3(1.15, 0.38, 0.1), Vector3(0, 0, 0.05), _mat(Color(0.02, 0.2, 0.1), 0.6, 0.0, 0.6))
	var word := tr("EXIT")
	_write(on, Vector3(0, 0, 0.105), 60, muddled(word) if wrong else word, GREEN, 1.05)
	return AABB(Vector3(-0.58, -0.2, 0), Vector3(1.16, 0.4, 0.12))

func _draw_mop(_t0: Thing, on: Node3D, wrong: bool) -> AABB:
	var pail := CylinderMesh.new()
	pail.top_radius = 0.22
	pail.bottom_radius = 0.16
	pail.height = 0.34
	_mesh(on, pail, Transform3D(Basis(), Vector3(0.42, 0.17, 0.42)), _mat(Color(0.95, 0.76, 0.1), 0.5))
	_tube(on, 0.2, 0.01, Vector3(0.42, 0.335, 0.42), Vector3.UP, _mat(Color(0.2, 0.26, 0.24), 0.15))
	var foot := Vector3(-0.1, 0.24, 0.6)
	var head := Vector3(-0.1, 1.6, 0.3)
	var along := (head - foot).normalized()
	_tube(on, 0.02, foot.distance_to(head), (foot + head) * 0.5, along, _mat(WOOD, 0.6))
	var ends: Array = [[foot, -along]]
	if wrong: # mops at both ends
		ends.append([head, along])
	for e: Array in ends:
		for i in 9:
			var out: Vector3 = e[1] + Vector3(cos(i * 2.2), 0, sin(i * 2.2)) * 0.5
			_tube(on, 0.02, 0.26, e[0] + out.normalized() * 0.1, out.normalized(), _mat(Color(0.75, 0.74, 0.68), 1.0))
	return AABB(Vector3(-0.3, 0, 0.0), Vector3(0.98, 1.88, 0.82))

# ---------- small parts ----------

## A word with two letters in the middle the wrong way round.
static func muddled(word: String) -> String:
	var i := maxi(1, word.length() / 2)
	if word.length() < 3 or i + 1 >= word.length():
		return word.reverse()
	if word[i] == word[i + 1]:
		i -= 1
	return word.substr(0, i) + word[i + 1] + word[i] + word.substr(i + 2)

func _mat(c: Color, rough: float, metal: float = 0.0, glow: float = 0.0) -> StandardMaterial3D:
	var k := [c, rough, metal, glow]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(c.r, c.g, c.b)
		m.emission_energy_multiplier = glow
	_mats[k] = m
	return m

func _block(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

func _mesh(on: Node3D, mesh: Mesh, at: Transform3D, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = at
	mi.material_override = mat
	on.add_child(mi)
	return mi

func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	return _mesh(on, _block(size), Transform3D(Basis(), at), mat)

func _tube(on: Node3D, r: float, h: float, at: Vector3, along: Vector3, mat: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 16 if r < 0.3 else 40
	c.rings = 0
	var b := Basis()
	if absf(along.y) < 0.999:
		b = Basis(Quaternion(Vector3.UP, along.normalized()))
	return _mesh(on, c, Transform3D(b, at), mat)

func _write(on: Node3D, at: Vector3, px: int, text: String, tint: Color, wide: float = 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = 0.004
	l.outline_size = 0
	l.modulate = tint
	l.position = at
	l.font_size = px
	if wide > 0.0: # as large as goes on it, in every language
		var font := ThemeDB.fallback_font
		l.width = wide / l.pixel_size
		if text.contains(" "):
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		while px > 12 and _too_big(font, l, text, px):
			px -= 2
		l.font_size = px
	on.add_child(l)
	return l

func _too_big(font: Font, l: Label3D, text: String, px: int) -> bool:
	for w in text.split(" "):
		if font.get_string_size(w, HORIZONTAL_ALIGNMENT_CENTER, -1, px).x > l.width:
			return true
	return font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, l.width, px).y > font.get_height(px) * 2.2
