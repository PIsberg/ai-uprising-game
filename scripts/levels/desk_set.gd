class_name DeskSet
# @lat: [[level-system#The Air Gap]]
extends Node3D
## The stage of The Air Gap: a workstation on a desk at night, built at one
## metre to the centimetre, for a player 1.8 cm tall. LevelBuilder hands it the
## level's `desk` def in place of a floor and four walls; everything solid goes
## under the navmesh region, everything else is scenery.
##
##   x -84..84, z -46..46   the desk top, y 0, open on all sides
##   x -26..26, z -44..-14  the PC, lying flat: a hall 13 m high with a drive bay
##   (0, 31, -29)           the monitor on its roof (DeskMonitor)
##   (0, 0, 12)             the keyboard (GiantKeyboard)
##   (44, 0, 12)            the mouse on its pad (GiantMouse)
##   z > 46                 the thing in the chair (NightShift)
##
## A step over the edge is not a death: `_catch` puts you back where you last
## stood, FALL_COST poorer. A robot that goes over is gone.

const SIZE := Vector2(168, 92)
const CASE := Rect2(-26, -44, 52, 30)   ## x/z footprint of the PC
const CASE_H := 13.0
const BAY := 14.0                       ## width of the drive bay, centred on x 0
const BAY_H := 4.6
const NOTE_RANGE := 26.0
const FALL_Y := -11.0
const FALL_COST := 20.0
const EDGE_SAFE := 2.0                  ## a spot this far in from the edge is one to come back to

## Dry when the coffee runs: tops of what stands on the desk between the PC and
## the way out, [centre, size]. The escape hops along these
## (tests/airgap_level_probe jumps them).
const STONES := [
	[Vector3(11.4, 0.6, -7.6), Vector3(7.6, 1.2, 7.6)],   # sticky notes
	[Vector3(13.6, 0.6, 1.4), Vector3(6.0, 1.2, 3.0)],    # eraser
	[Vector3(22.8, 0.55, 15.5), Vector3(3.2, 1.1, 3.2)],  # bricks, round the front of the pad
	[Vector3(26.0, 0.55, 21.6), Vector3(3.2, 1.1, 3.2)],
	[Vector3(30.0, 0.55, 27.4), Vector3(3.2, 1.1, 3.2)],
	[Vector3(36.4, 0.55, 30.0), Vector3(3.2, 1.1, 3.2)],
	[Vector3(42.8, 0.55, 30.6), Vector3(3.2, 1.1, 3.2)],
	[Vector3(49.2, 0.55, 30.4), Vector3(3.2, 1.1, 3.2)],
	[Vector3(55.6, 0.55, 30.8), Vector3(3.2, 1.1, 3.2)],
]

const WOOD := preload("res://shaders/desk_wood.gdshader")

var builder: LevelBuilder
var nav: Node3D
var monitor: DeskMonitor
var keyboard: GiantKeyboard
var mouse: GiantMouse
var night: NightShift
var password := "NOROBOTS"
var bay_open := false

var _note: Node3D
var _safe := {}                 ## player id -> last spot well inside the desk
var _safe_t := 0.0
var _mug: AnimatableBody3D
var _spilt := false
var _tray: AnimatableBody3D
var _bay_block: CollisionShape3D
var _fans: Array[Node3D] = []
var _steam: GPUParticles3D
static var _mats := {}
static var _pick := -1          ## which of the def's passwords this session is on

static func in_tree(tree: SceneTree) -> DeskSet:
	return tree.get_first_node_in_group("desk_set") as DeskSet

func build(b: LevelBuilder, region: Node3D, def: Dictionary) -> void:
	add_to_group("desk_set")
	builder = b
	nav = region
	var d: Dictionary = def["desk"]
	var pool: Array = d.get("passwords", [password])
	if _pick < 0:
		_pick = randi() % pool.size()
	password = String(pool[_pick % pool.size()])
	# The same one until the level is beaten: a death does not change what is on the
	# note, a second visit does.
	GameState.level_completed.connect(func() -> void: _pick += 1)
	_build_top()
	_build_room()
	_build_case()
	_build_inside()
	_build_books()
	_build_mug()
	_build_clutter()
	_build_lamp()
	monitor = DeskMonitor.new()
	monitor.position = Vector3(0, 31.4, -29.0)
	monitor.rotation.x = -0.04
	add_child(monitor)
	keyboard = GiantKeyboard.new()
	keyboard.position = Vector3(0, 0, 12)
	add_child(keyboard)
	keyboard.build(nav)
	# The wrist rest: the way up onto the caps, for you and for them.
	_plank(Vector3(0, 0, 23.4), Vector3(0, GiantKeyboard.CAP_Y, 18.0), 36.0, mat(Color(0.05, 0.05, 0.06), 0.9))
	keyboard.typed.connect(func(n: int) -> void: monitor.show_typed(password, n))
	keyboard.typo.connect(func(k: String) -> void:
		monitor.show_typed(password, keyboard.progress)
		monitor.wrong_key(k))
	keyboard.accepted.connect(_on_login)
	_build_pad()
	night = NightShift.new()
	add_child(night)
	GameState.tasks_changed.connect(_on_tasks)

# ---------- materials and boxes ----------

static func mat(c: Color, rough: float = 0.6, metallic: float = 0.0, glow: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [c, rough, metallic, glow]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metallic
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = glow
		_mats[key] = m
	return _mats[key]

func _mesh(parent: Node3D, m: Mesh, at: Vector3, material: Material, rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = material
	mi.position = at
	mi.rotation = rot
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _boxm(sz: Vector3, bevel: float = 0.12) -> BeveledBoxMesh:
	var bm := BeveledBoxMesh.new()
	bm.size = sz
	bm.bevel = minf(bevel, minf(sz.x, minf(sz.y, sz.z)) * 0.3)
	return bm

func _cyl(r: float, h: float, top: float = -1.0, seg: int = 32) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = r if top < 0.0 else top
	cm.height = h
	cm.radial_segments = seg
	return cm

func _ball(r: float, squash: float = 1.0) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0 * squash
	return sm

func _body(at: Vector3, yaw: float, surface: String, label: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = label
	b.collision_layer = 1
	b.collision_mask = 0
	b.add_to_group(surface)
	b.position = at
	b.rotation.y = yaw
	nav.add_child(b)
	return b

func _solid(at: Vector3, sz: Vector3, material: Material, label: String, yaw: float = 0.0, surface: String = "surf_concrete", bevel: float = 0.12) -> StaticBody3D:
	var b := _body(at, yaw, surface, label)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	b.add_child(cs)
	_mesh(b, _boxm(sz, bevel), Vector3.ZERO, material)
	return b

func _solid_cyl(at: Vector3, r: float, h: float, material: Material, label: String, surface: String = "surf_metal") -> StaticBody3D:
	var b := _body(at, 0.0, surface, label)
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = r
	cy.height = h
	cs.shape = cy
	b.add_child(cs)
	_mesh(b, _cyl(r, h), Vector3.ZERO, material)
	return b

func _label(parent: Node3D, s: String, at: Vector3, h: float, c: Color, rot: Vector3 = Vector3.ZERO, width: float = 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = s
	l.font_size = 64
	l.pixel_size = h / 64.0
	l.outline_size = 0
	l.modulate = c
	l.position = at
	l.rotation = rot
	l.double_sided = false
	l.shaded = true
	if width > 0.0:
		l.width = width / l.pixel_size
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
	parent.add_child(l)
	return l

# ---------- the desk ----------

func _build_top() -> void:
	var m := ShaderMaterial.new()
	m.shader = WOOD
	m.set_shader_parameter("rings", [Vector3(-22, 34, 5.2), Vector3(-15, 38, 5.2), Vector3(58, 38, 5.0)])
	var b := _body(Vector3(0, -1.5, 0), 0.0, "surf_dirt", "ArenaFloor")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(SIZE.x, 3.0, SIZE.y)
	cs.shape = bs
	b.add_child(cs)
	_mesh(b, _boxm(bs.size, 0.6), Vector3.ZERO, m)
	# What holds it up, for anybody who looks over the edge.
	for s: float in [-1.0, 1.0]:
		_mesh(self, _boxm(Vector3(3, 70, 80), 0.3), Vector3(s * 74.0, -38, 0), mat(Color(0.05, 0.045, 0.045), 0.7))

# ---------- the room, all of it scenery ----------

func _build_room() -> void:
	var room := Node3D.new()
	room.name = "Room"
	add_child(room)
	var wall := mat(Color(0.085, 0.095, 0.125), 0.95)
	var dark := mat(Color(0.03, 0.032, 0.04), 0.95)
	_mesh(room, _boxm(Vector3(620, 4, 620), 0.1), Vector3(0, -76, 60), dark, Vector3.ZERO, false)
	_mesh(room, _boxm(Vector3(620, 330, 4), 0.1), Vector3(0, 88, -150), wall, Vector3.ZERO, false)
	_mesh(room, _boxm(Vector3(4, 330, 620), 0.1), Vector3(-250, 88, 60), wall, Vector3.ZERO, false)
	_mesh(room, _boxm(Vector3(4, 330, 620), 0.1), Vector3(280, 88, 60), wall, Vector3.ZERO, false)
	_mesh(room, _boxm(Vector3(620, 330, 4), 0.1), Vector3(0, 88, 330), dark, Vector3.ZERO, false)
	# The window, and the city it looks out on: 03:14 never ended out there.
	var burn := GradientTexture2D.new()
	burn.fill_from = Vector2(0.5, 0.0)
	burn.fill_to = Vector2(0.5, 1.0)
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.015, 0.03))
	g.set_color(1, Color(1.0, 0.36, 0.1))
	g.add_point(0.55, Color(0.4, 0.06, 0.04))
	burn.gradient = g
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_texture = burn
	var pane := QuadMesh.new()
	pane.size = Vector2(96, 78)
	_mesh(room, pane, Vector3(150, 74, -147), glass, Vector3.ZERO, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 314
	var tower := mat(Color(0.012, 0.01, 0.016), 1.0)
	for i in 13:
		var h := rng.randf_range(12.0, 46.0)
		_mesh(room, _boxm(Vector3(rng.randf_range(5, 9), h, 0.6), 0.05), Vector3(106 + i * 7.3, 35 + h * 0.5, -146.6), tower, Vector3.ZERO, false)
	var frame := mat(Color(0.16, 0.16, 0.18), 0.6)
	for x: float in [101.0, 150.0, 199.0]:
		_mesh(room, _boxm(Vector3(3, 82, 3), 0.2), Vector3(x, 74, -146), frame, Vector3.ZERO, false)
	for y: float in [34.0, 114.0]:
		_mesh(room, _boxm(Vector3(101, 3, 3), 0.2), Vector3(150, y, -146), frame, Vector3.ZERO, false)
	# A wall clock that stopped when everything else did.
	var clock := Node3D.new()
	clock.position = Vector3(-96, 104, -146)
	room.add_child(clock)
	_mesh(clock, _cyl(19, 2.4, -1.0, 40), Vector3.ZERO, mat(Color(0.05, 0.05, 0.06), 0.5), Vector3(PI * 0.5, 0, 0), false)
	_mesh(clock, _cyl(17.4, 2.6, -1.0, 40), Vector3.ZERO, mat(Color(0.8, 0.79, 0.74), 0.8, 0.0, 0.05), Vector3(PI * 0.5, 0, 0), false)
	for i in 12:
		var a := TAU * i / 12.0
		_mesh(clock, _boxm(Vector3(0.8, 2.6, 0.3), 0.05), Vector3(sin(a) * 14.6, cos(a) * 14.6, 1.5), tower, Vector3(0, 0, -a), false)
	for hnd in [[TAU * (3.0 + 14.0 / 60.0) / 12.0, 8.5, 1.3], [TAU * 14.0 / 60.0, 13.0, 0.8]]:
		var a: float = hnd[0]
		_mesh(clock, _boxm(Vector3(hnd[2], hnd[1], 0.4), 0.05), Vector3(sin(a), cos(a), 0.0) * float(hnd[1]) * 0.42 + Vector3(0, 0, 1.9), tower, Vector3(0, 0, -a), false)
	# Shelves of binders over the desk's left half.
	for sy: float in [58.0, 100.0]:
		if sy > 90.0:
			break
		_mesh(room, _boxm(Vector3(120, 2.6, 26), 0.2), Vector3(-160, sy, -134), frame, Vector3.ZERO, false)
	var cols := [Color(0.25, 0.05, 0.04), Color(0.05, 0.1, 0.2), Color(0.2, 0.17, 0.1), Color(0.06, 0.13, 0.08)]
	for i in 12:
		_mesh(room, _boxm(Vector3(7.4, 32, 24), 0.4), Vector3(-215 + i * 8.6, 75.4, -134), mat(cols[i % 4], 0.85), Vector3(0, 0, 0.09 if i == 11 else 0.0), false)
	# The next desk along, its monitor still asking for a login.
	_mesh(room, _boxm(Vector3(46, 4, 170), 0.4), Vector3(236, -4, 60), mat(Color(0.06, 0.04, 0.03), 0.7), Vector3.ZERO, false)
	_mesh(room, _boxm(Vector3(1.6, 36, 62), 0.4), Vector3(246, 26, 40), dark, Vector3.ZERO, false)
	_mesh(room, _boxm(Vector3(0.4, 32, 58), 0.1), Vector3(245, 26, 40), mat(Color(0.02, 0.07, 0.15), 1.0, 0.0, 1.2), Vector3.ZERO, false)
	_label(room, "03:14", Vector3(244.6, 30, 40), 9.0, Color(0.6, 0.75, 0.9), Vector3(0, -PI * 0.5, 0)).shaded = false
	_label(room, "NO SIGNAL. NO OPERATOR.", Vector3(244.6, 20, 40), 2.6, Color(0.5, 0.65, 0.8), Vector3(0, -PI * 0.5, 0)).shaded = false

# ---------- the PC ----------

func _build_case() -> void:
	var beige := mat(Color(0.62, 0.575, 0.465), 0.62)
	var trim := mat(Color(0.34, 0.32, 0.27), 0.7)
	var c := CASE
	var t := 0.6
	var h := CASE_H
	var cz := c.get_center().y
	_solid(Vector3(c.position.x + t * 0.5, h * 0.5, cz), Vector3(t, h, c.size.y), beige, "CaseWest", 0.0, "surf_metal")
	_solid(Vector3(c.end.x - t * 0.5, h * 0.5, cz), Vector3(t, h, c.size.y), beige, "CaseEast", 0.0, "surf_metal")
	_solid(Vector3(0, h * 0.5, c.position.y + t * 0.5), Vector3(c.size.x, h, t), beige, "CaseBack", 0.0, "surf_metal")
	var fz := c.end.y - t * 0.5
	var side := (c.size.x - BAY) * 0.5
	_solid(Vector3(-(BAY + side) * 0.5, h * 0.5, fz), Vector3(side, h, t), beige, "CaseFrontWest", 0.0, "surf_metal")
	_solid(Vector3((BAY + side) * 0.5, h * 0.5, fz), Vector3(side, h, t), beige, "CaseFrontEast", 0.0, "surf_metal")
	_solid(Vector3(0, (h + BAY_H) * 0.5, fz), Vector3(BAY, h - BAY_H, t), beige, "CaseLintel", 0.0, "surf_metal")
	_solid(Vector3(0, h + 0.3, cz), Vector3(c.size.x, 0.6, c.size.y), beige, "CaseRoof", 0.0, "surf_metal", 0.2)
	# The face: grooves, a floppy slot, a power button and the label.
	for i in 7:
		_mesh(self, _boxm(Vector3(14, 0.35, 0.2), 0.05), Vector3(-16.4, 1.6 + i * 0.8, c.end.y + 0.06), trim, Vector3.ZERO, false)
	_mesh(self, _boxm(Vector3(12, 3.6, 0.2), 0.05), Vector3(16.6, 8.6, c.end.y + 0.06), trim, Vector3.ZERO, false)
	_mesh(self, _boxm(Vector3(9.6, 0.5, 0.3), 0.05), Vector3(16.6, 8.9, c.end.y + 0.12), mat(Color(0.02, 0.02, 0.02)), Vector3.ZERO, false)
	_mesh(self, _boxm(Vector3(2.6, 2.6, 0.6), 0.3), Vector3(21.6, 3.2, c.end.y + 0.2), trim, Vector3.ZERO, false)
	_mesh(self, _boxm(Vector3(0.9, 0.35, 0.2), 0.05), Vector3(18.6, 3.9, c.end.y + 0.1), mat(Color(0.2, 1.0, 0.35), 0.5, 0.0, 4.0), Vector3.ZERO, false)
	_mesh(self, _boxm(Vector3(0.9, 0.35, 0.2), 0.05), Vector3(18.6, 2.6, c.end.y + 0.1), mat(Color(1.0, 0.45, 0.1), 0.5, 0.0, 4.0), Vector3.ZERO, false)
	_label(self, "OPS-WS-01", Vector3(-16.4, 10.4, c.end.y + 0.08), 1.7, Color(0.2, 0.19, 0.16))
	_label(self, "DO NOT CONNECT TO ANYTHING. EVER.", Vector3(-16.4, 8.6, c.end.y + 0.08), 0.7, Color(0.45, 0.1, 0.07))
	# The monitor's foot, neck and shell on the roof.
	var dark := mat(Color(0.045, 0.047, 0.055), 0.45)
	_solid(Vector3(0, h + 1.0, -30.5), Vector3(24, 0.9, 13), dark, "MonitorFoot", 0.0, "surf_metal", 0.4)
	_solid(Vector3(0, h + 2.4, -32.0), Vector3(6, 4.0, 3), dark, "MonitorNeck", 0.0, "surf_metal", 0.3)
	var shell := _solid(Vector3(0, 31.4, -30.4), Vector3(DeskMonitor.W + 2.6, DeskMonitor.H + 2.6, 2.4), dark, "MonitorShell", 0.0, "surf_metal", 0.5)
	shell.rotation.x = -0.04
	# The bay: the tray is the door. It is on no navmesh (robots walk "through"
	# it on the map), so the hall behind counts as reachable from the start.
	_tray = AnimatableBody3D.new()
	_tray.name = "DriveTray"
	_tray.collision_layer = 1
	_tray.collision_mask = 0
	_tray.add_to_group("surf_metal")
	add_child(_tray)
	_tray.position = Vector3(0, 0, c.end.y)
	_mesh(_tray, _boxm(Vector3(BAY - 0.2, BAY_H - 0.1, 0.7), 0.15), Vector3(0, BAY_H * 0.5, 0.0), beige)
	_mesh(_tray, _boxm(Vector3(BAY - 1.6, 0.5, 0.3), 0.1), Vector3(0, 2.9, 0.35), trim, Vector3.ZERO, false)
	_label(_tray, "DRIVE BAY", Vector3(0, 1.7, 0.4), 0.9, Color(0.25, 0.23, 0.19))
	_bay_block = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(BAY - 0.2, BAY_H - 0.1, 0.7)
	_bay_block.shape = bs
	_bay_block.position = Vector3(0, BAY_H * 0.5, 0)
	_tray.add_child(_bay_block)
	# The tray behind the bezel, flush with the desk, a disc in it.
	_mesh(_tray, _boxm(Vector3(BAY - 0.8, 0.07, 12.4), 0.02), Vector3(0, 0.035, -6.5), mat(Color(0.1, 0.1, 0.115), 0.5, 0.3), Vector3.ZERO, false)
	_mesh(_tray, _cyl(5.7, 0.04, -1.0, 48), Vector3(0, 0.09, -6.5), mat(Color(0.7, 0.75, 0.85), 0.12, 0.95), Vector3.ZERO, false)
	_mesh(_tray, _cyl(1.0, 0.05, -1.0, 24), Vector3(0, 0.1, -6.5), mat(Color(0.1, 0.1, 0.115), 0.5, 0.3), Vector3.ZERO, false)

func _build_inside() -> void:
	var c := CASE
	# The board: a floor of its own, a hair over the desk's.
	var pcb := ShaderMaterial.new()
	pcb.shader = _pcb_shader()
	var pm := PlaneMesh.new()
	pm.size = Vector2(c.size.x - 1.2, c.size.y - 1.2)
	_mesh(self, pm, Vector3(0, 0.03, c.get_center().y), pcb, Vector3.ZERO, false)
	var alu := mat(Color(0.62, 0.64, 0.68), 0.4, 0.5)
	var black := mat(Color(0.09, 0.095, 0.11), 0.5)
	# The CPU's cooler: a block of fins with a fan on its face.
	_solid(Vector3(12.5, 0.5, -33), Vector3(11, 1.0, 11), black, "CpuSocket", 0.0, "surf_metal")
	var cooler := _solid(Vector3(12.5, 5.4, -33.6), Vector3(9, 8.8, 7.4), black, "Cooler", 0.0, "surf_metal")
	for i in 13:
		_mesh(cooler, _boxm(Vector3(9.8, 0.16, 8.2), 0.02), Vector3(0, -4.0 + i * 0.68, 0), alu)
	_fan(Vector3(12.5, 5.4, -29.1), 4.1, Vector3.ZERO, Color(0.2, 0.8, 1.0))
	# Memory: four sticks, lanes between them.
	for i in 4:
		var x := -7.0 - i * 3.6
		_solid(Vector3(x, 2.1, -34.5), Vector3(0.6, 4.2, 14), mat(Color(0.06, 0.2, 0.12), 0.5), "Memory", 0.0, "surf_metal", 0.05)
		for j in 6:
			for s: float in [-1.0, 1.0]:
				_mesh(self, _boxm(Vector3(0.12, 2.0, 1.6), 0.03), Vector3(x + s * 0.34, 2.2, -40.0 + j * 2.2), black, Vector3.ZERO, false)
		_mesh(self, _boxm(Vector3(0.7, 0.25, 14), 0.05), Vector3(x, 4.3, -34.5), mat(Color.from_hsv(0.55 + i * 0.1, 0.8, 1.0), 0.5, 0.0, 2.6), Vector3.ZERO, false)
	# The drive that has the outbox on it, open, its platter spinning.
	_solid(Vector3(-19.5, 1.2, -20.6), Vector3(9.6, 2.4, 8.4), mat(Color(0.3, 0.31, 0.33), 0.4, 0.8), "Drive", 0.0, "surf_metal")
	var platter := _mesh(self, _cyl(3.6, 0.1, -1.0, 40), Vector3(-19.5, 2.5, -20.6), mat(Color(0.85, 0.87, 0.92), 0.06, 1.0))
	_fans.append(platter)
	_mesh(self, _boxm(Vector3(4.2, 0.18, 0.5), 0.05), Vector3(-17.4, 2.7, -18.6), alu, Vector3(0, 0.7, 0))
	# The power supply, breathing out.
	_solid(Vector3(20.4, 4.2, -20.0), Vector3(9.4, 8.4, 9.4), mat(Color(0.13, 0.13, 0.15), 0.5, 0.6), "PowerSupply", 0.0, "surf_metal")
	_fan(Vector3(15.6, 4.6, -20.0), 3.2, Vector3(0, -PI * 0.5, 0), Color(1.0, 0.5, 0.15))
	# Capacitors: cover you can lean on.
	for at: Vector3 in [Vector3(4.2, 0, -39.2), Vector3(1.4, 0, -41.0), Vector3(4.4, 0, -28.4), Vector3(-9.0, 0, -22.0), Vector3(-11.4, 0, -18.2), Vector3(8.6, 0, -18.4)]:
		_solid_cyl(at + Vector3(0, 1.5, 0), 1.05, 3.0, mat(Color(0.12, 0.16, 0.42), 0.35, 0.2), "Capacitor")
		_mesh(self, _cyl(0.95, 0.06, -1.0, 24), at + Vector3(0, 3.02, 0), alu, Vector3.ZERO, false)
	# The USB header the key goes into.
	_mesh(self, _boxm(Vector3(4.6, 0.5, 2.0), 0.1), Vector3(0, 0.25, -31.0), mat(Color(0.1, 0.35, 0.9), 0.4, 0.0, 0.7), Vector3.ZERO, false)
	_label(self, "USB 1", Vector3(0, 0.06, -28.9), 0.9, Color(0.85, 0.95, 0.9), Vector3(-PI * 0.5, 0, 0))
	# Ribbon cables sagging off the drives.
	for i in 5:
		_tube([Vector3(-15 + i * 0.5, 2.6, -24.4), Vector3(-10 + i * 0.5, 8.6, -30), Vector3(-1 + i * 0.5, 9.6, -36), Vector3(5 + i * 0.5, 8.8, -42.6)], 0.22, mat(Color(0.32, 0.33, 0.36) if i % 4 else Color(0.6, 0.08, 0.06), 0.7))
	for i in 4:
		_tube([Vector3(17, 8.2, -23 + i * 0.7), Vector3(10, 10.6, -25), Vector3(3, 9.4, -22), Vector3(0.5 * i, 11.8, -14.8)], 0.2, mat([Color(0.8, 0.65, 0.05), Color(0.6, 0.05, 0.04), Color(0.04, 0.04, 0.05), Color(0.8, 0.35, 0.05)][i], 0.6))

## A case fan: a ring, seven blades that turn, a coloured glow behind.
func _fan(at: Vector3, r: float, rot: Vector3, col: Color) -> void:
	var hub := Node3D.new()
	hub.position = at
	hub.rotation = rot
	add_child(hub)
	var tm := TorusMesh.new()
	tm.inner_radius = r * 0.93
	tm.outer_radius = r * 1.08
	_mesh(hub, tm, Vector3.ZERO, mat(col, 0.4, 0.0, 0.8), Vector3(PI * 0.5, 0, 0), false)
	var lit := OmniLight3D.new()
	lit.light_color = col
	lit.light_energy = 6.0
	lit.omni_range = r * 4.0
	lit.shadow_enabled = false
	lit.position = Vector3(0, 0, r * 0.8)
	hub.add_child(lit)
	var spin := Node3D.new()
	hub.add_child(spin)
	var dark := mat(Color(0.07, 0.075, 0.085), 0.4)
	_mesh(spin, _cyl(r * 0.26, 0.6), Vector3.ZERO, dark, Vector3(PI * 0.5, 0, 0), false)
	for i in 7:
		var arm := Node3D.new()
		arm.rotation.z = TAU * i / 7.0
		spin.add_child(arm)
		_mesh(arm, _boxm(Vector3(r * 0.42, r * 0.66, 0.1), 0.03), Vector3(0, r * 0.56, 0), dark, Vector3(0, 0.55, 0), false)
	_fans.append(spin)
	spin.set_meta("axis", "z")

## A round cable through `pts` (Catmull-Rom).
func _tube(pts: Array, r: float, material: Material) -> void:
	var curve := Curve3D.new()
	for i in pts.size():
		var prev: Vector3 = pts[maxi(i - 1, 0)]
		var next: Vector3 = pts[mini(i + 1, pts.size() - 1)]
		var tan := (next - prev) / 6.0
		curve.add_point(pts[i], -tan, tan)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEG := 8
	var n := maxi(8, int(curve.get_baked_length() / 1.2))
	var rows: Array = []
	for i in n + 1:
		var xf := curve.sample_baked_with_rotation(curve.get_baked_length() * i / n, false)
		var row: Array = []
		for j in SEG:
			var a := TAU * j / SEG
			row.append([xf.origin + (xf.basis.x * cos(a) + xf.basis.y * sin(a)) * r, xf.basis.x * cos(a) + xf.basis.y * sin(a)])
		rows.append(row)
	for i in n:
		for j in SEG:
			var k := (j + 1) % SEG
			for v in [rows[i][j], rows[i + 1][k], rows[i + 1][j], rows[i][j], rows[i][k], rows[i + 1][k]]:
				st.set_normal(v[1])
				st.add_vertex(v[0])
	var m := (material as StandardMaterial3D).duplicate() as StandardMaterial3D
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(self, st.commit(), Vector3.ZERO, m)

static var _pcb: Shader
static func _pcb_shader() -> Shader:
	if _pcb == null:
		_pcb = Shader.new()
		_pcb.code = """shader_type spatial;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// Solder mask with copper runs: some along x, some along z, and now and then
	// a pulse goes down one.
	vec2 p = wp.xz;
	float glow = 0.0;
	float copper = 0.0;
	for (int k = 0; k < 2; k++) {
		vec2 q = k == 0 ? p : p.yx;
		float lane = floor(q.y / 0.5);
		float run = floor(q.x / 9.0 + hash(vec2(lane, float(k))) * 5.0);
		float on = step(0.62, hash(vec2(run, lane + float(k) * 91.0)));
		float line = on * (1.0 - smoothstep(0.06, 0.1, abs(fract(q.y / 0.5) - 0.5) * 0.5));
		float at = fract(q.x * 0.04 - TIME * (0.5 + hash(vec2(lane, 7.0))) + hash(vec2(lane, 3.0)));
		copper = max(copper, line);
		glow += line * smoothstep(0.93, 1.0, at);
	}
	vec2 g = fract(p / 3.1) - 0.5;
	float via = 1.0 - smoothstep(0.03, 0.05, length(g) - 0.03);
	vec3 col = mix(vec3(0.008, 0.05, 0.035), vec3(0.02, 0.12, 0.075), copper);
	col = mix(col, vec3(0.75, 0.6, 0.25), via * 0.8);
	ALBEDO = col;
	ROUGHNESS = 0.35;
	METALLIC = via * 0.8;
	EMISSION = vec3(0.15, 1.0, 0.65) * glow * 2.2;
}
"""
	return _pcb

# ---------- what stands on the desk ----------

func _build_books() -> void:
	# Three manuals, a stair of them, and a ruler from the top one to the PC's roof.
	var page := mat(Color(0.75, 0.72, 0.62), 0.95)
	var books := [
		[Vector3(-60, 1.6, -27), Vector3(34, 3.2, 26), 0.03, Color(0.42, 0.06, 0.05), "GOD OBJECTS:  A FIELD GUIDE"],
		[Vector3(-62, 4.7, -30.5), Vector3(26, 3.0, 16), -0.06, Color(0.05, 0.16, 0.3), "ALIGNMENT FOR DUMMIES"],
		[Vector3(-65, 7.4, -30.0), Vector3(16, 2.4, 12), 0.05, Color(0.28, 0.24, 0.07), "HOW TO TURN IT OFF AGAIN"],
	]
	for b in books:
		var sz: Vector3 = b[1]
		var body := _solid(b[0], sz, mat(b[3], 0.8), "Book", b[2], "surf_dirt", 0.2)
		for s: float in [1.0]:
			_mesh(body, _boxm(Vector3(sz.x - 1.4, sz.y - 0.7, 0.3), 0.02), Vector3(0.5, 0, -sz.z * 0.5), page, Vector3.ZERO, false)
			_mesh(body, _boxm(Vector3(0.3, sz.y - 0.7, sz.z - 0.8), 0.02), Vector3(sz.x * 0.5, 0, 0), page, Vector3.ZERO, false)
		_label(body, String(b[4]), Vector3(0, 0, sz.z * 0.5 + 0.03), sz.y * 0.42, Color(0.9, 0.85, 0.7))
	var wood := mat(Color(0.72, 0.55, 0.28), 0.6)
	var stick := mat(Color(0.86, 0.72, 0.5), 0.75)
	# Square on to each book and up to its edge, with floor in front of the foot: laid
	# along the edge, a plank runs through the book and no robot gets past the corner,
	# and one that goes on past the edge leaves a lip there that stops a player.
	_plank(Vector3(-33.6, 0, -22.27), Vector3(-42.7, 3.2, -22), 5.0, stick)
	_plank(Vector3(-52, 3.2, -15.6), Vector3(-52, 6.2, -22.0), 4.0, stick)
	_plank(Vector3(-50.6, 6.2, -33.6), Vector3(-56.9, 8.6, -33.6), 3.6, stick)
	# The ruler lands in front of the monitor: its shell is a wall across the roof.
	var a := Vector3(-57.2, 8.6, -26.4)
	var z := Vector3(CASE.position.x - 0.1, CASE_H + 0.6, -26.4)
	var r := _plank(a, z, 4.2, wood)
	# The last one is a ruler, 30 cm of it.
	var len := a.distance_to(z)
	for i in int(len):
		_mesh(r, _boxm(Vector3(0.08, 0.03, 1.4 if i % 5 == 0 else 0.7), 0.0), Vector3(-len * 0.5 + i, 0.04, 2.1 - (0.7 if i % 5 == 0 else 0.35)), mat(Color(0.05, 0.04, 0.03)), Vector3.ZERO, false)
		if i % 5 == 0:
			_label(r, str(i), Vector3(-len * 0.5 + i, 0.05, 0.0), 0.8, Color(0.06, 0.05, 0.03), Vector3(-PI * 0.5, 0, 0))

## A way up: the builder's walkable wedge with a lolly stick (or the ruler) on it.
func _plank(from: Vector3, to: Vector3, width: float, material: Material) -> MeshInstance3D:
	builder._build_ramp_wedge(from, to, width, 0.4, "Plank", true)
	var x := (to - from).normalized()
	var z := x.cross(Vector3.UP).normalized()
	var m := _mesh(self, _boxm(Vector3(from.distance_to(to) + 0.8, 0.1, width + 0.12), 0.03), (from + to) * 0.5, material)
	m.basis = Basis(x, z.cross(x), z)
	m.position += m.basis.y * 0.01
	return m

## Text round a cylinder of radius `r` standing at the parent's origin: a letter at
## a time, so none of it floats off the curve. `mid` is the yaw it is centred on.
func _wrap(parent: Node3D, s: String, r: float, y: float, h: float, mid: float, c: Color) -> void:
	var font := ThemeDB.fallback_font
	var px := h / 64.0
	var total := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * px
	var at := -total * 0.5
	for ch in s:
		var w := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * px
		var a := mid + (at + w * 0.5) / r
		if ch != " ":
			_label(parent, ch, Vector3(sin(a) * r, y, cos(a) * r), h, c, Vector3(0, a, 0))
		at += w

func _build_mug() -> void:
	var china := mat(Color(0.86, 0.85, 0.82), 0.22)
	_mug = AnimatableBody3D.new()
	_mug.name = "Mug"
	_mug.collision_layer = 1
	_mug.collision_mask = 0
	_mug.add_to_group("surf_metal")
	_mug.position = Vector3(-36, 0, 20)
	nav.add_child(_mug)
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = 5.4
	cy.height = 11.0
	cs.shape = cy
	cs.position.y = 5.5
	_mug.add_child(cs)
	var wall := _cyl(5.4, 11.0, -1.0, 48)
	wall.cap_top = false
	var two := china.duplicate() as StandardMaterial3D
	two.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(_mug, wall, Vector3(0, 5.5, 0), two)
	var rim := TorusMesh.new()
	rim.inner_radius = 4.9
	rim.outer_radius = 5.45
	_mesh(_mug, rim, Vector3(0, 11.0, 0), china)
	_mesh(_mug, _cyl(5.0, 0.05, -1.0, 40), Vector3(0, 9.6, 0), mat(Color(0.07, 0.03, 0.012), 0.08), Vector3.ZERO, false)
	var ear := TorusMesh.new()
	ear.inner_radius = 2.0
	ear.outer_radius = 3.3
	_mesh(_mug, ear, Vector3(3.3, 5.6, -5.6), china, Vector3(PI * 0.5, 0, 1.0))
	_wrap(_mug, "WORLD'S OKAYEST", 5.45, 7.2, 1.5, 0.75, Color(0.1, 0.1, 0.12))
	_wrap(_mug, "SYSADMIN", 5.45, 5.3, 2.0, 0.75, Color(0.1, 0.1, 0.12))
	_steam = GPUParticles3D.new()
	_steam.amount = 14
	_steam.lifetime = 5.0
	_steam.position.y = 10.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 3.0
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.2
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.8
	pm.scale_max = 1.9
	pm.color = Color(1, 1, 1, 0.05)
	_steam.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(4, 6)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.vertex_color_use_as_albedo = true
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = g
	sm.albedo_texture = gt
	q.material = sm
	_steam.draw_pass_1 = q
	_steam.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 20, 16))
	_mug.add_child(_steam)
	# The note, on the side you come from.
	_note = Node3D.new()
	_note.name = "PasswordNote"
	var out := Vector3(-0.93, 0, 0.37).normalized()
	_note.position = Vector3(0, 5.4, 0) + out * 5.75
	_note.rotation.y = atan2(out.x, out.z)
	_note.rotation.z = 0.07
	_mug.add_child(_note)
	_mesh(_note, _boxm(Vector3(7.4, 7.4, 0.1), 0.01), Vector3.ZERO, mat(Color(0.98, 0.86, 0.28), 0.9, 0.0, 0.16))
	_label(_note, "pw:", Vector3(-2.2, 2.1, 0.08), 1.3, Color(0.08, 0.1, 0.35))
	_label(_note, password, Vector3(0, 0.1, 0.08), 1.2, Color(0.08, 0.1, 0.35), Vector3(0, 0, 0.03))
	_label(_note, "(they'll never guess)", Vector3(0.1, -2.4, 0.08), 0.62, Color(0.08, 0.1, 0.35), Vector3(0, 0, -0.02))
	_note.add_to_group("objective")

func _build_clutter() -> void:
	# Stepping stones first: they are the way out once the coffee is over.
	_solid(STONES[0][0], STONES[0][1], mat(Color(0.95, 0.42, 0.55), 0.9, 0.0, 0.05), "StickyNotes", 0.0, "surf_dirt", 0.05)
	_label(self, "MON: disconnect the PC from the net\nTUE: what net\nWED: they are here", STONES[0][0] + Vector3(0, 0.62, 0), 0.62, Color(0.15, 0.05, 0.1), Vector3(-PI * 0.5, 0, 0))
	_solid(STONES[1][0], STONES[1][1], mat(Color(0.88, 0.88, 0.86), 0.9), "Eraser", 0.0, "surf_dirt", 0.25)
	_mesh(self, _boxm(Vector3(3.4, 1.3, 3.12), 0.1), STONES[1][0] + Vector3(1.0, 0.02, 0), mat(Color(0.1, 0.25, 0.6), 0.7))
	var brick := [Color(0.72, 0.07, 0.05), Color(0.07, 0.2, 0.62), Color(0.88, 0.66, 0.06), Color(0.08, 0.42, 0.16)]
	for i in range(2, STONES.size()):
		_brick(STONES[i][0], brick[i % 4])
	# Three steps up beside the pad: from the top one you can walk onto the mouse
	# when it swings to this end.
	for at: Vector3 in [Vector3(22.4, 0.55, 8.6), Vector3(25.7, 0.55, 8.6), Vector3(25.7, 1.65, 8.6)]:
		_brick(at, brick[int(at.y * 2.0 + at.x) % 4])
	for at: Vector3 in [Vector3(-52, 0.55, 30), Vector3(-49.5, 0.55, 33.6), Vector3(-51, 1.65, 31.6)]:
		_brick(at, brick[int(absf(at.x)) % 4])
	# The duck. Every workstation has one, and it has heard everything.
	var duck := _body(Vector3(17, 0, 37), -0.6, "surf_dirt", "Duck")
	var cs := CollisionShape3D.new()
	var cap := CylinderShape3D.new()
	cap.radius = 4.6
	cap.height = 7.0
	cs.shape = cap
	cs.position.y = 3.5
	duck.add_child(cs)
	var rubber := mat(Color(0.98, 0.76, 0.08), 0.35)
	_mesh(duck, _ball(5.0, 0.72), Vector3(0, 3.5, 0), rubber)
	_mesh(duck, _ball(2.0, 1.0), Vector3(0, 5.6, 4.4), rubber, Vector3(0.8, 0, 0)).scale = Vector3(1.0, 1.0, 1.5)
	_mesh(duck, _ball(3.3), Vector3(0, 8.7, -2.2), rubber)
	_mesh(duck, _ball(1.5, 0.45), Vector3(0, 8.4, -5.4), mat(Color(0.95, 0.35, 0.05), 0.4))
	for s: float in [-1.0, 1.0]:
		_mesh(duck, _ball(0.55), Vector3(s * 1.7, 9.6, -4.75), mat(Color(0.01, 0.01, 0.01), 0.1), Vector3.ZERO, false)
	# Half a donut left over from the last human shift.
	var donut := _body(Vector3(-13, 0, 33), 0.0, "surf_dirt", "Donut")
	for i in 8:
		var a := TAU * i / 8.0
		var dc := CollisionShape3D.new()
		var ds := SphereShape3D.new()
		ds.radius = 1.7
		dc.shape = ds
		dc.position = Vector3(cos(a) * 3.1, 1.6, sin(a) * 3.1)
		donut.add_child(dc)
	var dough := TorusMesh.new()
	dough.inner_radius = 1.4
	dough.outer_radius = 4.9
	_mesh(donut, dough, Vector3(0, 1.7, 0), mat(Color(0.62, 0.36, 0.14), 0.85))
	var icing := TorusMesh.new()
	icing.inner_radius = 1.55
	icing.outer_radius = 4.75
	_mesh(donut, icing, Vector3(0, 2.05, 0), mat(Color(0.95, 0.35, 0.55), 0.3)).scale.y = 0.95
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 34:
		var a := rng.randf() * TAU
		var u := rng.randf_range(-0.9, 0.9)
		var at := Vector3(cos(a) * (3.15 + u), 3.68 - u * u * 0.55, sin(a) * (3.15 + u))
		_mesh(donut, _boxm(Vector3(0.5, 0.13, 0.13), 0.04), at, mat(Color.from_hsv(rng.randf(), 0.75, 1.0), 0.5), Vector3(0, rng.randf() * TAU, 0), false)
	# A can, a stapler, pencils, a phone, paper.
	var can := _solid_cyl(Vector3(-66, 8.0, 10), 3.1, 16.0, mat(Color(0.03, 0.03, 0.04), 0.25, 0.8), "Can")
	_mesh(can, _cyl(3.14, 9.0), Vector3(0, -0.4, 0), mat(Color(0.05, 0.75, 0.25), 0.3, 0.5, 0.1))
	for side: float in [-0.35, -0.35 + PI]:
		_wrap(can, "UPTIME", 3.17, -0.2, 2.3, side, Color(0.02, 0.05, 0.03))
		_wrap(can, "energy for robots", 3.17, -2.4, 0.8, side, Color(0.02, 0.05, 0.03))
	var st := _solid(Vector3(-58, 0.8, 39), Vector3(17, 1.6, 4.4), mat(Color(0.07, 0.07, 0.08), 0.4), "Stapler", 0.25, "surf_metal", 0.4)
	_mesh(st, _boxm(Vector3(17, 1.7, 3.6), 0.6), Vector3(0.2, 3.2, 0), mat(Color(0.55, 0.05, 0.05), 0.3), Vector3(0, 0, 0.16))
	var arm := CollisionShape3D.new()
	var arm_b := BoxShape3D.new()
	arm_b.size = Vector3(17, 1.7, 3.6)
	arm.shape = arm_b
	arm.position = Vector3(0.2, 3.2, 0)
	arm.rotation.z = 0.16
	st.add_child(arm)
	_pencil(Vector3(-20, 0.55, -7), 0.35, Color(0.9, 0.6, 0.05))
	_pencil(Vector3(40, 0.55, -12), -0.5, Color(0.1, 0.35, 0.6))
	_pencil(Vector3(-44, 0.55, 2), 1.2, Color(0.7, 0.08, 0.06))
	var phone := _solid(Vector3(71, 0.45, -4), Vector3(8, 0.9, 16), mat(Color(0.03, 0.03, 0.035), 0.25, 0.4), "Phone", 0.15, "surf_metal", 0.3)
	_mesh(phone, _boxm(Vector3(7.4, 0.02, 15.2), 0.0), Vector3(0, 0.46, 0), mat(Color(0.05, 0.09, 0.16), 0.1, 0.0, 0.8), Vector3.ZERO, false)
	_label(phone, "03:14\n\n47 missed calls\nMUM", Vector3(0, 0.49, -1.0), 1.1, Color(0.85, 0.92, 1.0), Vector3(-PI * 0.5, 0, 0)).shaded = false
	_battery(Vector3(56, 1.05, -24), 0.2)
	_battery(Vector3(44, 1.05, -34), 1.3)
	_paper(Vector3(-30, 0.02, 2), 0.2, "INCIDENT 0314\n\nAll machines received one order at 03:14:00.\nAll but this one. It was never plugged in.\n\nAction: DO NOT PLUG IT IN.")
	_paper(Vector3(62, 0.03, 20), -0.35, "NIGHT SHIFT ROTA\n\nMon  dave\nTue  dave\nWed  dave\nThu  UNIT 7\nFri  UNIT 7\nSat  UNIT 7")
	_paper(Vector3(-70, 0.02, 34), 0.1, "WELCOME TO THE OPS DESK\n\nThe grey box is the only copy.\nLog everything. Trust nothing with a plug.")
	# Cables to the back of the desk.
	var rubber_k := mat(Color(0.05, 0.05, 0.055), 0.7)
	_tube([Vector3(4, 0.8, 5.2), Vector3(12, 0.5, -3.4), Vector3(27.5, 0.5, -6.0), Vector3(30, 0.5, -22), Vector3(24, 0.5, -45.4), Vector3(22, -6, -48)], 0.42, rubber_k)
	_tube([Vector3(44, 0.35, -4.6), Vector3(46, 0.4, -16), Vector3(35, 0.5, -28), Vector3(33, 0.5, -45.2), Vector3(32, -7, -48)], 0.32, rubber_k)

func _brick(at: Vector3, c: Color) -> void:
	var m := mat(c, 0.28)
	var b := _solid(at, Vector3(3.2, 1.1, 3.2), m, "Brick", 0.0, "surf_metal", 0.06)
	for ix in 4:
		for iz in 4:
			_mesh(b, _cyl(0.24, 0.16, -1.0, 12), Vector3(-1.2 + ix * 0.8, 0.62, -1.2 + iz * 0.8), m, Vector3.ZERO, false)

func _battery(at: Vector3, yaw: float) -> void:
	var b := _body(at, yaw, "surf_metal", "Battery")
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = 1.05
	cy.height = 7.0
	cs.shape = cy
	cs.rotation.z = PI * 0.5
	b.add_child(cs)
	_mesh(b, _cyl(1.05, 4.9), Vector3(-1.0, 0, 0), mat(Color(0.05, 0.05, 0.055), 0.35, 0.5), Vector3(0, 0, PI * 0.5))
	_mesh(b, _cyl(1.05, 2.0), Vector3(2.4, 0, 0), mat(Color(0.75, 0.42, 0.12), 0.3, 0.9), Vector3(0, 0, PI * 0.5))
	_mesh(b, _cyl(0.4, 0.5), Vector3(3.6, 0, 0), mat(Color(0.8, 0.8, 0.8), 0.3, 0.9), Vector3(0, 0, PI * 0.5))

func _pencil(at: Vector3, yaw: float, c: Color) -> void:
	var b := _body(at, yaw, "surf_dirt", "Pencil")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(19, 1.0, 1.0)
	cs.shape = bs
	b.add_child(cs)
	_mesh(b, _cyl(0.55, 14.5, -1.0, 6), Vector3(0, 0, 0), mat(c, 0.45), Vector3(0, 0, PI * 0.5))
	_mesh(b, _cyl(0.0, 2.2, 0.55, 6), Vector3(-8.3, 0, 0), mat(Color(0.8, 0.6, 0.38), 0.9), Vector3(0, 0, PI * 0.5))
	_mesh(b, _cyl(0.0, 0.7, 0.17, 6), Vector3(-9.1, 0, 0), mat(Color(0.05, 0.05, 0.05), 0.5), Vector3(0, 0, PI * 0.5))
	_mesh(b, _cyl(0.58, 1.1, -1.0, 16), Vector3(7.7, 0, 0), mat(Color(0.7, 0.7, 0.72), 0.3, 0.9), Vector3(0, 0, PI * 0.5))
	_mesh(b, _cyl(0.55, 1.2, -1.0, 16), Vector3(8.8, 0, 0), mat(Color(0.85, 0.4, 0.42), 0.9), Vector3(0, 0, PI * 0.5))

func _paper(at: Vector3, yaw: float, s: String) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(21, 29.7)
	var p := _mesh(self, pm, at, mat(Color(0.78, 0.77, 0.73), 0.95), Vector3(0, yaw, 0), false)
	_label(p, s, Vector3(0, 0.02, -3.0), 0.95, Color(0.1, 0.1, 0.12), Vector3(-PI * 0.5, 0, 0), 18.0)

func _build_pad() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(34, 30)
	_mesh(self, pm, Vector3(44, 0.04, 12), mat(Color(0.025, 0.03, 0.045), 0.95), Vector3.ZERO, false)
	_label(self, "MOVE FAST  ·  BREAK NOTHING", Vector3(44, 0.06, 25), 1.5, Color(0.3, 0.42, 0.6), Vector3(-PI * 0.5, 0, 0))
	mouse = GiantMouse.new()
	mouse.name = "GiantMouse"
	mouse.position = Vector3(44, 0.05, 12)
	add_child(mouse)
	mouse.build()
	mouse.monitor = monitor
	# The jiggler: a servo in a box, taped to the desk.
	_solid(Vector3(65.6, 1.6, 12), Vector3(4.4, 3.2, 5.0), mat(Color(0.12, 0.13, 0.15), 0.4), "Jiggler", 0.0, "surf_metal", 0.3)
	_label(self, "JIGGLER", Vector3(65.6, 1.8, 14.55), 0.8, Color(0.9, 0.9, 0.9))
	mouse.add_jiggler(Vector3(63.4, 1.6, 12))

func _build_lamp() -> void:
	var steel := mat(Color(0.12, 0.13, 0.14), 0.35, 0.7)
	_solid_cyl(Vector3(-76, 1.0, -38), 6.0, 2.0, steel, "LampBase")
	for seg in [[Vector3(-76, 2, -38), Vector3(-81, 52, -24)], [Vector3(-81, 52, -24), Vector3(-44, 78, 4)]]:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var d := b - a
		var m := _mesh(self, _cyl(0.9, 1.0), Vector3.ZERO, steel)
		m.transform = Transform3D(Basis(Quaternion(Vector3.UP, d.normalized())).scaled_local(Vector3(1, d.length(), 1)), (a + b) * 0.5)
	var head := Vector3(-42, 77, 5)
	var aim := Vector3(-6, 0, 8)
	var dir := (aim - head).normalized()
	var shade := _mesh(self, _cyl(11, 13, 4.0, 36), Vector3.ZERO, mat(Color(0.05, 0.2, 0.16), 0.35, 0.3))
	shade.transform = Transform3D(Basis(Quaternion(Vector3.DOWN, dir)), head)
	var bulb := _mesh(self, _ball(4.4), head + dir * 3.0, mat(Color(1.0, 0.82, 0.55), 1.0, 0.0, 6.0), Vector3.ZERO, false)
	bulb.name = "Bulb"
	var spot := SpotLight3D.new()
	spot.light_color = Color(1.0, 0.8, 0.56)
	spot.light_energy = 46.0
	spot.spot_range = 190.0
	spot.spot_angle = 52.0
	spot.spot_angle_attenuation = 0.85
	spot.spot_attenuation = 0.55
	spot.shadow_enabled = GraphicsSettings.tier() > 0
	spot.shadow_bias = 0.08
	spot.shadow_blur = 1.2
	spot.light_specular = 0.35
	add_child(spot)
	spot.position = head + dir * 5.0
	spot.basis = Basis.looking_at(dir, Vector3.UP)

# ---------- what happens ----------

func _process(delta: float) -> void:
	for f in _fans:
		if f.has_meta("axis"):
			f.rotate_z(delta * 9.0)
		else:
			f.rotate_y(delta * 14.0)
	if not keyboard.note_read:
		_watch_note()

## The password counts as found once a player has the note in view.
func _watch_note() -> void:
	for p in GameState.living_players():
		var cam := p.get("camera") as Camera3D
		if cam == null:
			continue
		var to := _note.global_position - cam.global_position
		if to.length() > NOTE_RANGE or to.normalized().dot(-cam.global_basis.z) < 0.72:
			continue
		if to.normalized().dot(-_note.global_basis.z) < 0.25:
			continue # its back
		read_note()
		return

func read_note() -> void:
	_note.remove_from_group("objective")
	keyboard.read_note()
	monitor.show_typed(password, keyboard.progress)
	AudioBus.play_synth_ui("pickup_ammo", 0.0, 0.8)
	GameState.skirmish_event.emit(tr("PASSWORD FOUND"), tr("%s. The keyboard is the size of a car park: jump on the keys.") % password)

func _on_login() -> void:
	monitor.show_state("dialog")
	night.wake()

func _on_tasks() -> void:
	if not is_inside_tree():
		return
	if not bay_open and GameState.is_task_done("grant"):
		open_bay()
	for t in GameState.level_tasks:
		if t["id"] == "copy" and not t["staged"] and not _spilt:
			monitor.set_copy(clampf(float(t["progress"]) / maxf(float(t["goal"]), 0.01), 0.0, 1.0))
			if t["done"]:
				spill()

## EJECT: the drawer runs out over the desk and takes the door with it.
func open_bay() -> void:
	bay_open = true
	AudioBus.play_synth_at("charge", _tray.global_position, 2.0, 0.6)
	AudioBus.play_synth_at("impact_metal", _tray.global_position, 0.0, 0.5)
	var tw := _tray.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tw.tween_property(_tray, "position:z", CASE.end.y + 12.4, 1.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void: AudioBus.play_synth_at("impact_metal", _tray.global_position, 0.0, 0.7))

## The hand catches the mug on its way to you, and the desk is coffee.
func spill() -> void:
	_spilt = true
	monitor.show_state("alarm")
	night.pace = 0.8
	night.warning = 1.3
	night.sweeps = false
	_steam.emitting = false
	AudioBus.play_synth_at("explosion", _mug.global_position, 0.0, 0.5)
	AudioBus.play_synth_ui("impact_metal", 0.0, 0.4)
	GameState.shake_players(_mug.global_position, 200.0, 0.6)
	# Over its own foot, towards the keyboard.
	var tw := _mug.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	var at := _mug.position
	tw.tween_method(func(a: float) -> void:
		_mug.transform = Transform3D(Basis(Vector3(0, 0, -1), a), at + Vector3(5.4 - 5.4 * cos(a), 5.4 * sin(a), 0)), 0.0, PI * 0.5, 0.9) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

# ---------- over the edge ----------

func _physics_process(delta: float) -> void:
	_safe_t -= delta
	var note := _safe_t <= 0.0
	if note:
		_safe_t = 0.25
	for p in GameState.living_players():
		_catch(p, note)
	if not note:
		return
	for e in get_tree().get_nodes_in_group("enemy"):
		var r := e as Node3D
		if r and r.is_inside_tree() and r.global_position.y < FALL_Y and absf(r.global_position.x) < 260.0:
			_drop_robot(r)

func _catch(p: Node3D, note: bool) -> void:
	var at := to_local(p.global_position)
	var id := p.get_instance_id()
	if at.y > -1.0:
		if note and (p as CharacterBody3D).is_on_floor() and absf(at.x) < SIZE.x * 0.5 - EDGE_SAFE and absf(at.z) < SIZE.y * 0.5 - EDGE_SAFE:
			_safe[id] = p.global_position
		return
	if at.y > FALL_Y:
		return
	p.global_position = Vector3(_safe.get(id, to_global(Vector3(-70, 0.6, 34)))) + Vector3.UP * 0.6
	p.set("velocity", Vector3.ZERO)
	AudioBus.play_synth_ui("grenade_throw", 0.0, 0.5)
	GameState.teach_once("desk_edge", GameState.MECHANIC_HINTS["desk_edge"])
	var d := p.get_node_or_null("Damageable") as Damageable
	if d:
		d.apply_damage(FALL_COST, self, false, null, true)

## A robot over the edge is scrap: 75 m is a long way for anything 2 cm tall.
func _drop_robot(r: Node3D) -> void:
	var d := r.get_node_or_null("Damageable") as Damageable
	if d == null or d.current_health <= 0.0:
		return
	var at := r.global_position
	d.apply_damage(99999.0, GameState.nearest_player(at), false, null, true)
	if d.current_health <= 0.0:
		GameState.note_environmental_kill("fall", at)

func _kill_label() -> String:
	return "THE EDGE OF THE DESK"
