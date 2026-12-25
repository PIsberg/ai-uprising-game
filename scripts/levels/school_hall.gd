class_name SchoolHall
# @lat: [[level-system#The Training Loop]]
extends BoxSet
## The school of The Training Loop (def key `school`), built in code instead of the
## def's walls: from the south a corridor, three classrooms, the exam hall and the
## staff room, 196 m in a line. EpochLoop runs the rooms; this says what each one is
## and when it is over:
##   0 ATTENDANCE     a door that is only open while somebody stands on the plate
##   1 SHOW OF HANDS  two hands, either side of a pane of glass, up at the same time
##   2 INVIGILATOR    a gun that watches one of you at a time, and a plate in its yard
##   3 FINAL EXAM     five questions, one an epoch, with everything you fired coming back
## Passing one completes its task. The blackboards quote what AIDirector has on you,
## and the last task burns that. tests/school_level_probe.

const TASKS: Array[String] = ["attendance", "hands", "invigilator", "exam"]
const SOUTH: Array[float] = [80.0, 40.0, 0.0, -40.0]   ## each room's south wall
const NORTH: Array[float] = [44.0, 4.0, -36.0, -84.0]
const WIDE: Array[float] = [14.0, 14.0, 14.0, 20.0]    ## half of it
const HIGH := 8.0
const WAY := 2.2               ## half a doorway
const WAY_H := 3.4
const QUICK_STUDY := 14        ## epochs, all rooms together (the least is about 11)

const CREAM := Color(0.8, 0.76, 0.64)
const GREEN := Color(0.17, 0.33, 0.27)
const SLATE := Color(0.07, 0.15, 0.12)
const WOOD := Color(0.42, 0.26, 0.13)
const CHALK := Color(0.92, 0.94, 0.88)
const AMBER := EpochLoop.AMBER

var loop: EpochLoop
var doors: Array[Door] = []
var plates: Array[Plate] = []       ## one in room 0, one in room 2
var hands: Array[Hand] = []
var questions: Array[Question] = []
var gun: Invigilator
var question := 0
var over := false
var _files: Array[Label3D] = []
var _exam_robots: Array = []
var _lane_robots: Array = []

func build(_b: LevelBuilder, region: Node3D, def: Dictionary) -> void:
	add_to_group("school_hall")
	nav = region
	var d: Dictionary = def["school"]
	_lane_robots = d.get("lanes", [])
	_exam_robots = d.get("exam", [])
	_shell()
	_corridor()
	_attendance()
	_hands()
	_yard()
	_exam()
	_staff_room()
	_flush()
	_make_loop()
	GameState.tasks_changed.connect(_on_tasks)

# ---------- the building ----------

static func _floor_mat(kind: int, a: Color, b: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/school_floor.gdshader")
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("a", a)
	m.set_shader_parameter("b", b)
	return m

func _shell() -> void:
	_block(Vector3(0, -0.5, 0), Vector3(46, 1.0, 200))
	var parquet := _floor_mat(0, Color(0.5, 0.29, 0.13), Color(0.66, 0.42, 0.21))
	var lino := _floor_mat(1, Color(0.2, 0.3, 0.27), Color(0.55, 0.53, 0.43))
	var dark_wood := _floor_mat(0, Color(0.24, 0.13, 0.07), Color(0.36, 0.2, 0.1))
	_draw_box(Vector3(0, -0.05, 91), Vector3(16.6, 0.1, 22), lino)
	_draw_box(Vector3(0, -0.05, 60), Vector3(28.6, 0.1, 40), parquet)
	_draw_box(Vector3(0, -0.05, 20), Vector3(28.6, 0.1, 40), parquet)
	_draw_box(Vector3(0, -0.05, -20), Vector3(28.6, 0.1, 40), lino)
	_draw_box(Vector3(0, -0.05, -70), Vector3(40.6, 0.1, 60), dark_wood)
	# The corridor and the staff room are low; the rooms between them are halls.
	_sides(8.0, 84.0, 98.0, 4.4)
	_wall(98.0, 98.6, 8.0, 4.4, false)
	_cross(80.0, 84.0, 14.0, HIGH)
	for i in 3:
		_sides(WIDE[i], NORTH[i], SOUTH[i], HIGH)
		_cross(NORTH[i] - 4.0, NORTH[i], maxf(WIDE[i], WIDE[i + 1]), HIGH)
	_sides(WIDE[3], NORTH[3], SOUTH[3], HIGH + 2.0)
	_cross(-88.0, -84.0, 20.0, HIGH + 2.0)
	_sides(9.0, -98.0, -88.0, 4.0)
	_wall(-98.6, -98.0, 9.0, 4.0, false)
	for i in 4:
		var door := Door.new()
		door.name = "SchoolDoor%d" % i
		door.position = Vector3(0, 0, NORTH[i] - 2.0)
		add_child(door)
		doors.append(door)

func _paint(at: Vector3, size: Vector3) -> void:
	# Cream over green gloss, and the rail between them at the height of a chair.
	_solid(at, size, mat(CREAM, 0.85))
	var low := Vector3(size.x + 0.04, 1.3, size.z + 0.04)
	_draw_box(Vector3(at.x, 0.65, at.z), low, mat(GREEN, 0.35))
	_draw_box(Vector3(at.x, 1.34, at.z), Vector3(size.x + 0.1, 0.09, size.z + 0.1), mat(WOOD, 0.5))

func _sides(half: float, z0: float, z1: float, h: float) -> void:
	var mid := (z0 + z1) * 0.5
	var long := z1 - z0
	for s: float in [-1.0, 1.0]:
		_paint(Vector3(s * (half + 0.3), h * 0.5, mid), Vector3(0.6, h, long))
	_solid(Vector3(0, h + 0.2, mid), Vector3(half * 2.0 + 1.2, 0.4, long), mat(Color(0.62, 0.6, 0.54), 0.95))
	var z := z0 + 4.0
	while z < z1:
		_draw_box(Vector3(0, h - 0.12, z), Vector3(half * 2.0, 0.24, 0.3), mat(WOOD, 0.6))
		z += 8.0

func _wall(z0: float, z1: float, half: float, h: float, way: bool = true) -> void:
	var mid := (z0 + z1) * 0.5
	var deep := z1 - z0
	if not way:
		_paint(Vector3(0, h * 0.5, mid), Vector3(half * 2.0 + 1.2, h, deep))
		return
	var w := half + 0.6 - WAY
	for s: float in [-1.0, 1.0]:
		_paint(Vector3(s * (WAY + w * 0.5), h * 0.5, mid), Vector3(w, h, deep))
	_solid(Vector3(0, (h + WAY_H) * 0.5, mid), Vector3(WAY * 2.0, h - WAY_H, deep), mat(CREAM, 0.85))

## The thick wall between two rooms, with the way through it.
func _cross(z0: float, z1: float, half: float, h: float) -> void:
	_wall(z0, z1, half, h)
	for z: float in [z0 - 0.05, z1 + 0.05]:
		for s: float in [-1.0, 1.0]:
			_draw_box(Vector3(s * (WAY + 0.12), WAY_H * 0.5, z), Vector3(0.24, WAY_H, 0.16), mat(WOOD, 0.45))
		_draw_box(Vector3(0, WAY_H + 0.12, z), Vector3(WAY * 2.0 + 0.48, 0.24, 0.16), mat(WOOD, 0.45))

func _lamp(at: Vector3, energy: float, reach: float, c: Color = Color(1.0, 0.9, 0.74), tube: float = 5.0) -> void:
	_draw_box(at + Vector3(0, 0.16, 0), Vector3(tube + 0.3, 0.14, 0.5), mat(BoxSet.DARK, 0.6))
	_draw_box(at + Vector3(0, 0.06, 0), Vector3(tube, 0.08, 0.3), mat(c, 0.5, 0.0, 3.4))
	var l := OmniLight3D.new()
	l.position = at + Vector3(0, -0.5, 0)
	l.light_color = c
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 0.8
	l.shadow_enabled = false
	add_child(l)

func _blackboard(at: Vector3, yaw: float, size: Vector2, text: String, px: int = 46) -> Label3D:
	var turn := Basis(Vector3.UP, yaw)
	_draw_box(at, Vector3(size.x + 0.24, size.y + 0.24, 0.1), mat(WOOD, 0.5), turn)
	_draw_box(at + turn.z * 0.04, Vector3(size.x, size.y, 0.08), mat(SLATE, 0.75), turn)
	_draw_box(at + turn * Vector3(0, -size.y * 0.5 - 0.1, 0.12), Vector3(size.x * 0.9, 0.05, 0.2), mat(WOOD, 0.5), turn)
	for i in 3:
		_draw_box(at + turn * Vector3(size.x * (0.3 - 0.07 * i), -size.y * 0.5 - 0.05, 0.14), Vector3(0.12, 0.03, 0.03), mat(CHALK, 0.9), turn)
	var l := Label3D.new()
	l.text = text
	l.font_size = px
	l.pixel_size = 0.0062
	l.outline_size = 0
	l.modulate = Color(CHALK, 0.9)
	l.line_spacing = 6.0
	l.width = size.x / 0.0062 * 0.94
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.position = at + turn.z * 0.095
	l.rotation.y = yaw
	add_child(l)
	return l

func _lines(keys: Array[String]) -> String:
	return "\n".join(keys.map(func(k: String) -> String: return SplitClock.keys(tr(k))))

## What the overlord knows about how you fight, in its own hand.
func _file_text() -> String:
	var d := AIDirector.dossier
	var out: Array[String] = [tr("SUBJECT: YOU")]
	out.append(tr("SEEN ON %d LEVELS. KILLED %d TIMES.") % [int(d["reads"]), int(d["deaths"])])
	var top: Array = AIDirector._dossier_top_weapon()
	if String(top[0]) != "":
		out.append(tr("LEANS ON: %s") % String(top[0]).to_upper())
	if AIDirector.dossier_known():
		var far := float(d["range_pref"])
		out.append(tr("KEEPS ITS DISTANCE") if far > 0.6 else (tr("FIGHTS UP CLOSE") if far < 0.35 else tr("STANDS IN BETWEEN")))
	out.append(tr("ALWAYS WALKS FORWARD. WE CAN USE THAT."))
	return "\n".join(out)

func _lockers(x: float, z: float, n: int, yaw: float) -> void:
	var turn := Basis(Vector3.UP, yaw)
	var c := mat(Color(0.28, 0.4, 0.44), 0.45, 0.4)
	_solid(Vector3(x, 1.05, z), Vector3(0.6 * n, 2.1, 0.55), c, turn)
	for i in n:
		var at := Vector3(x, 0, z) + turn * Vector3((float(i) - (n - 1) * 0.5) * 0.6, 0, 0)
		for f: float in [-1.0, 1.0]:
			_draw_box(at + turn * Vector3(0.29, 1.05, f * 0.28), Vector3(0.02, 2.0, 0.02), mat(DARK, 0.6), turn)
			for k in 3:
				_draw_box(at + turn * Vector3(0, 1.72 + k * 0.08, f * 0.28), Vector3(0.3, 0.025, 0.02), mat(DARK, 0.6), turn)
			_draw_box(at + turn * Vector3(0.2, 1.1, f * 0.3), Vector3(0.05, 0.14, 0.05), mat(STEEL, 0.3, 0.8), turn)

func _bench(at: Vector3, yaw: float) -> void:
	var turn := Basis(Vector3.UP, yaw)
	_solid(at + Vector3(0, 0.42, 0), Vector3(3.2, 0.1, 0.4), mat(WOOD.lightened(0.25), 0.4), turn)
	for s: float in [-1.0, 1.0]:
		_draw_box(at + turn * Vector3(s * 1.3, 0.19, 0), Vector3(0.12, 0.38, 0.36), mat(STEEL, 0.5, 0.5), turn)

# ---------- the rooms ----------

func _corridor() -> void:
	for z: float in [88.6, 94.0]:
		_lamp(Vector3(0, 4.1, z), 2.6, 13.0)
	_lockers(-7.6, 90.0, 9, PI * 0.5)
	_lockers(7.6, 92.0, 7, PI * 0.5)
	_bench(Vector3(6.9, 0, 86.4), PI * 0.5)
	_files.append(_blackboard(Vector3(-4.9, 2.3, 84.08), 0.0, Vector2(5.0, 2.5), _file_text(), 40))
	_blackboard(Vector3(4.9, 2.3, 84.08), 0.0, Vector2(4.6, 1.9), _lines(["PUPILS LEARN BY WATCHING.", "TODAY THEY WATCH YOU."]), 44)

func _attendance() -> void:
	for z: float in [52.0, 62.0, 72.0]:
		_lamp(Vector3(0, 7.4, z), 4.6, 21.0)
	# A court nobody plays on, a vaulting box, mats, bars, two hoops.
	var white := mat(Color(0.9, 0.9, 0.86), 0.5)
	var red := mat(Color(0.65, 0.16, 0.12), 0.5)
	for s: float in [-1.0, 1.0]:
		_draw_box(Vector3(s * 11.0, 0.006, 62.0), Vector3(0.09, 0.012, 30.0), white)
		_draw_box(Vector3(0, 0.006, 62.0 + s * 15.0), Vector3(22.0, 0.012, 0.09), white)
		_draw_box(Vector3(s * 4.0, 0.006, 62.0), Vector3(0.09, 0.012, 24.0), red)
		_hoop(Vector3(s * 13.6, 4.2, 62.0), -s)
	_draw_box(Vector3(0, 0.006, 62.0), Vector3(22.0, 0.012, 0.09), white)
	for i in 28:
		var a := TAU * i / 28.0
		_draw_box(Vector3(cos(a) * 2.6, 0.006, 62.0 + sin(a) * 2.6), Vector3(0.09, 0.012, 0.56), white, Basis(Vector3.UP, -a))
	for k in 4:
		_draw_box(Vector3(6.5, 0.2 + k * 0.3, 57.0), Vector3(1.7 - k * 0.1, 0.27, 0.8 - k * 0.06), mat(WOOD.lightened(0.3), 0.5))
	_draw_box(Vector3(6.5, 1.32, 57.0), Vector3(1.36, 0.14, 0.62), mat(Color(0.45, 0.3, 0.2), 0.8))
	_block(Vector3(6.5, 0.7, 57.0), Vector3(1.7, 1.4, 0.8))
	_draw_box(Vector3(6.5, 0.05, 53.4), Vector3(2.0, 0.1, 4.0), mat(Color(0.15, 0.28, 0.5), 0.9))
	for z: float in [66.0, 69.0, 72.0]:
		for k in 12:
			_draw_box(Vector3(-13.75, 0.4 + k * 0.24, z), Vector3(0.07, 0.05, 2.6), mat(WOOD.lightened(0.35), 0.4))
		for e: float in [-1.0, 1.0]:
			_draw_box(Vector3(-13.8, 1.75, z + e * 1.35), Vector3(0.16, 3.4, 0.1), mat(WOOD.lightened(0.2), 0.4))
	_bench(Vector3(12.8, 0, 72.0), PI * 0.5)
	_bench(Vector3(12.8, 0, 50.0), PI * 0.5)
	_blackboard(Vector3(-7.6, 3.0, 44.08), 0.0, Vector2(7.2, 3.0),
		_lines(["ROOM 1. ATTENDANCE", "1. STAND ON THE PLATE.", "2. RING THE BELL: [T]", "3. NOW THERE ARE TWO OF YOU."]), 48)
	plates.append(_plate(Vector3(-9.0, 0, 57.0), 42.0))

func _hoop(at: Vector3, face: float) -> void:
	_draw_box(at, Vector3(0.08, 1.1, 1.8), mat(Color(0.9, 0.9, 0.88), 0.4))
	_draw_box(at + Vector3(face * 0.05, -0.1, 0), Vector3(0.02, 0.45, 0.6), mat(Color(0.65, 0.16, 0.12), 0.5))
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.23
	t.outer_radius = 0.27
	ring.mesh = t
	ring.material_override = mat(ORANGE, 0.4, 0.3)
	ring.position = at + Vector3(face * 0.36, -0.36, 0)
	add_child(ring)

func _plate(at: Vector3, door_z: float) -> Plate:
	var p := Plate.new()
	p.position = at
	add_child(p)
	# Its wire runs along the floor to the door it holds.
	for leg: Array in [[Vector3((at.x) * 0.5, 0.012, at.z), Vector3(absf(at.x), 0.02, 0.12)],
			[Vector3(0, 0.012, (at.z + door_z) * 0.5), Vector3(0.12, 0.02, at.z - door_z)]]:
		p.wire(leg[0] - at, leg[1])
	return p

func _hands() -> void:
	for z: float in [12.0, 22.0, 34.0]:
		_lamp(Vector3(-7, 7.4, z), 3.6, 17.0)
		_lamp(Vector3(7, 7.4, z), 3.6, 17.0)
	# Glass down the middle, to the ceiling and into the doorway as far as the door:
	# you can watch, and that is all. The way round it is 32 m, longer than HOLD.
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.6, 0.85, 0.85, 0.14)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic_specular = 0.8
	_solid(Vector3(0, HIGH * 0.5, 20.0), Vector3(0.16, HIGH, 32.0), glass)
	_solid(Vector3(0, WAY_H * 0.5, 3.15), Vector3(0.16, WAY_H, 1.7), glass)
	for z in range(8, 37, 4):
		_draw_box(Vector3(0, HIGH * 0.5, z), Vector3(0.22, HIGH, 0.12), mat(STEEL, 0.4, 0.6))
	_draw_box(Vector3(0, 0.12, 19.15), Vector3(0.3, 0.24, 33.7), mat(STEEL, 0.4, 0.6))
	for s: float in [-1.0, 1.0]:
		# A blackboard wall in each lane hides its hand until you are past it.
		_solid(Vector3(s * 9.0, 1.9, 16.5), Vector3(10.0, 3.8, 0.4), mat(SLATE, 0.75))
		_draw_box(Vector3(s * 9.0, 3.84, 16.5), Vector3(10.1, 0.12, 0.5), mat(WOOD, 0.5))
		_draw_box(Vector3(s * 9.0, (HIGH + 3.9) * 0.5, 16.5), Vector3(10.0, HIGH - 3.9, 0.3), mat(CREAM, 0.85))
		_block(Vector3(s * 9.0, (HIGH + 3.9) * 0.5, 16.5), Vector3(10.0, HIGH - 3.9, 0.3))
		_solid(Vector3(s * 6.4, 0.55, 27.0), Vector3(3.4, 1.1, 0.7), mat(WOOD.lightened(0.15), 0.6))
		_solid(Vector3(s * 11.4, 0.55, 22.0), Vector3(2.4, 1.1, 0.7), mat(WOOD.lightened(0.15), 0.6))
		_bench(Vector3(s * 13.0, 0, 30.0), PI * 0.5)
		var h := Hand.new()
		h.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
		h.position = Vector3(s * 12.6, 0, 9.0)
		h.rotation.y = s * PI * 0.5
		add_child(h)
		hands.append(h)
	_draw_box(Vector3(0, 0.006, 36.2), Vector3(28.0, 0.012, 0.14), mat(YELLOW, 0.6))
	_blackboard(Vector3(-9.0, 2.35, 16.76), 0.0, Vector2(7.0, 2.2), _lines(["ROOM 2. SHOW OF HANDS", "SHOOT A HAND AND IT GOES UP."]), 48)
	_blackboard(Vector3(9.0, 2.35, 16.76), 0.0, Vector2(7.0, 2.2), _lines(["BOTH UP AT ONCE.", "NOBODY HAS TWO SIDES."]), 48)

func _yard() -> void:
	for z: float in [-8.0, -20.0, -31.0]:
		_lamp(Vector3(0, 7.4, z), 3.6, 19.0, Color(0.92, 0.95, 0.9))
	# Behind the screen you are safe, and you can see what is not.
	_solid(Vector3(0, 0.6, -6.0), Vector3(17.0, 1.2, 0.5), mat(WOOD.lightened(0.1), 0.6))
	var pane := StandardMaterial3D.new()
	pane.albedo_color = Color(0.6, 0.85, 0.85, 0.16)
	pane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pane.roughness = 0.05
	_solid(Vector3(0, 2.4, -6.0), Vector3(17.0, 2.4, 0.16), pane)
	for x in range(-8, 9, 4):
		_draw_box(Vector3(x, 2.4, -6.0), Vector3(0.14, 2.4, 0.3), mat(STEEL, 0.4, 0.6))
	_draw_box(Vector3(0, 3.66, -6.0), Vector3(17.2, 0.12, 0.4), mat(STEEL, 0.4, 0.6))
	# Lockers to stand behind, a hop apart.
	for c: Array in [[-10.0, -11.5, 4], [-5.0, -17.0, 4], [-10.0, -22.5, 4], [-4.8, -28.6, 5], [9.6, -11.5, 4], [4.4, -16.5, 4], [11.4, -29.5, 4]]:
		_lockers(c[0], c[1], c[2], 0.0)
	gun = Invigilator.new()
	gun.position = Vector3(0, 6.0, -34.9)
	gun.yard = Rect2(-14, -36, 28, 30)
	add_child(gun)
	_draw_box(Vector3(0, 6.0, -35.8), Vector3(1.0, 1.0, 1.6), mat(STEEL, 0.4, 0.6))
	_blackboard(Vector3(8.4, 2.6, -35.92), 0.0, Vector2(7.6, 2.4), _lines(["ROOM 3. SILENCE", "THE INVIGILATOR WATCHES ONE OF YOU.", "WHICH ONE?"]), 44)
	plates.append(_plate(Vector3(8.5, 0, -22.5), -38.0))
	# Whoever stands on this one is shot off it: a moment longer for the one by the lockers. It is
	# 17 m to the door, more than anybody runs in that time.
	plates[1].linger = 1.5

func _exam() -> void:
	var h := HIGH + 2.0
	for z: float in [-48.0, -62.0, -76.0]:
		for x: float in [-10.0, 10.0]:
			_lamp(Vector3(x, 8.6, z), 3.4, 18.0, Color(1.0, 0.84, 0.62), 3.4)
			_draw_box(Vector3(x, h - 0.6, z), Vector3(0.06, 1.6, 0.06), mat(DARK, 0.5))
	# Tall windows with the night behind them.
	for z: float in [-46.0, -53.0, -67.0, -74.0, -81.0]:
		for s: float in [-1.0, 1.0]:
			_draw_box(Vector3(s * 19.98, 5.2, z), Vector3(0.08, 6.0, 2.6), mat(Color(0.2, 0.3, 0.5), 0.2, 0.0, 0.7))
			for k: float in [-1.35, 0.0, 1.35]:
				_draw_box(Vector3(s * 19.92, 5.2, z + k), Vector3(0.14, 6.2, 0.12), mat(WOOD, 0.5))
			for y: float in [2.15, 4.2, 6.2, 8.25]:
				_draw_box(Vector3(s * 19.92, y, z), Vector3(0.14, 0.12, 2.8), mat(WOOD, 0.5))
	# Desks in rows, a sheet on each, and four pillars worth standing behind.
	var desk := mat(WOOD.lightened(0.22), 0.45)
	var iron := mat(DARK, 0.5, 0.5)
	for z: float in [-50.0, -55.5, -61.0, -66.5, -72.0, -77.5]:
		for x: float in [-16.0, -10.5, -5.0, 5.0, 10.5, 16.0]:
			_solid(Vector3(x, 0.76, z), Vector3(1.5, 0.08, 0.8), desk)
			_draw_box(Vector3(x, 0.4, z - 0.34), Vector3(1.4, 0.66, 0.05), desk)
			_draw_box(Vector3(x - 0.25, 0.805, z + 0.05), Vector3(0.3, 0.008, 0.42), mat(Color(0.92, 0.91, 0.86), 0.9), Basis(Vector3.UP, 0.1 * (int(x + z) % 3)))
			_block(Vector3(x, 0.4, z), Vector3(1.5, 0.76, 0.8))
			for s: float in [-1.0, 1.0]:
				_draw_box(Vector3(x + s * 0.68, 0.37, z), Vector3(0.06, 0.74, 0.7), iron)
			_draw_box(Vector3(x, 0.46, z + 0.95), Vector3(0.5, 0.06, 0.46), desk)
			_draw_box(Vector3(x, 0.78, z + 1.16), Vector3(0.5, 0.42, 0.05), desk)
			_draw_box(Vector3(x, 0.22, z + 0.95), Vector3(0.4, 0.44, 0.06), iron)
	for z: float in [-56.0, -72.0]:
		for s: float in [-1.0, 1.0]:
			_solid(Vector3(s * 7.8, h * 0.5, z + 2.7), Vector3(1.1, h, 1.1), mat(CREAM, 0.8))
			_draw_box(Vector3(s * 7.8, 0.65, z + 2.7), Vector3(1.16, 1.3, 1.16), mat(GREEN, 0.35))
	_blackboard(Vector3(0, 7.6, -83.92), 0.0, Vector2(11.0, 2.4), _lines(["FINAL EXAM", "FIVE QUESTIONS. LIVE ROUNDS. THE CLASS IS YOU."]), 56)
	for a: Array in [[Vector3(-19.6, 2.6, -60.0), PI * 0.5], [Vector3(19.6, 2.6, -60.0), -PI * 0.5],
			[Vector3(-8.5, 3.0, -83.6), 0.0], [Vector3(19.6, 2.6, -70.5), -PI * 0.5], [Vector3(-19.6, 2.6, -70.5), PI * 0.5]]:
		var q := Question.new()
		q.position = a[0]
		q.rotation.y = a[1]
		q.number = questions.size() + 1
		add_child(q)
		q.answered.connect(_on_answer)
		questions.append(q)

func _staff_room() -> void:
	_lamp(Vector3(0, 3.7, -93.0), 2.6, 12.0, Color(1.0, 0.8, 0.55))
	var c := mat(Color(0.33, 0.36, 0.34), 0.5, 0.5)
	for i in 7:
		for s: float in [-1.0, 1.0]:
			var z := -96.8 + i * 1.1
			_draw_box(Vector3(s * 8.5, 0.95, z), Vector3(0.9, 1.9, 0.9), c)
			for k in 4:
				_draw_box(Vector3(s * 8.03, 0.3 + k * 0.45, z), Vector3(0.04, 0.38, 0.8), mat(Color(0.4, 0.43, 0.4), 0.45, 0.5))
				_draw_box(Vector3(s * 8.0, 0.36 + k * 0.45, z), Vector3(0.05, 0.05, 0.22), mat(STEEL, 0.3, 0.8))
	for s: float in [-1.0, 1.0]:
		_block(Vector3(s * 8.5, 0.95, -93.5), Vector3(0.9, 1.9, 7.8))
	_files.append(_blackboard(Vector3(-4.4, 2.2, -97.92), 0.0, Vector2(5.2, 2.5), _file_text(), 40))

# ---------- the lessons ----------

func _make_loop() -> void:
	loop = EpochLoop.new()
	loop.name = "EpochLoop"
	loop.scene_of = LevelBuilder.enemy_scene
	for i in 4:
		var r := EpochLoop.Room.new()
		r.pad = Vector3(0, 0.05, SOUTH[i] - 2.6)
		r.seconds = [45.0, 45.0, 45.0, 40.0][i]
		r.keep = [3, 4, 6, 6][i]
		r.live = i == 3
		loop.rooms.append(r)
	loop.rooms[0].reset = plates[0].reset
	loop.rooms[1].reset = func() -> void:
		doors[1].open = false
		for h in hands:
			h.reset()
	loop.rooms[1].robots = func(_n: int) -> Array: return _lane_robots
	loop.rooms[2].reset = func() -> void:
		plates[1].reset()
		gun.reset()
	loop.rooms[3].reset = _ask
	loop.rooms[3].robots = func(_n: int) -> Array:
		return _exam_robots[mini(question, _exam_robots.size() - 1)] if not _exam_robots.is_empty() else []
	add_child(loop)
	gun.bodies = loop.bodies
	loop.passed.connect(func(i: int) -> void: GameState.complete_task(TASKS[i]))
	loop.began.connect(_on_began)
	loop.title = func() -> String:
		return tr("QUESTION %d OF %d") % [question + 1, questions.size()] if loop.room == 3 else tr("EPOCH %d") % loop.epoch

func _physics_process(delta: float) -> void:
	if loop == null or GameState.current_state != GameState.State.PLAYING:
		return
	var next := loop.room + 1
	if next < 4 and not over:
		for p in GameState.players():
			var at := (p as Node3D).global_position
			if at.z < SOUTH[next] - 0.4 and at.z > NORTH[next] and absf(at.x) < WIDE[next]:
				if next > 0:
					doors[next - 1].open = false
				loop.enter(next)
				return
	match loop.room:
		0:
			doors[0].open = plates[0].press(loop.bodies(), delta)
		1:
			if hands[0].up > 0.0 and hands[1].up > 0.0 and not doors[1].open:
				doors[1].open = true
				for h in hands:
					h.keep()
				AudioBus.play_synth_ui("combo_up", -6.0)
		2:
			doors[2].open = plates[1].press(loop.bodies(), delta)

func _on_began(room: int, epoch: int) -> void:
	if epoch == 1:
		GameState.teach_once("school_%d" % room, GameState.MECHANIC_HINTS["school_%d" % room])
		if room == 3:
			GameState.skirmish_event.emit("FINAL EXAM", "Everything you fire in here comes back at you.")
	elif room == 0 and epoch == 2:
		GameState.teach_once("school_pupil", GameState.MECHANIC_HINTS["school_pupil"])

## One question is lit at a time.
func _ask() -> void:
	for i in questions.size():
		questions[i].ask(i == question, i < question)

func _on_answer() -> void:
	question += 1
	if question < questions.size():
		loop.ring("answer")
		return
	over = true
	_ask()
	loop.leave()
	doors[3].open = true
	AudioBus.play_synth_ui("school_bell", -5.0)
	GameState.skirmish_event.emit("CLASS DISMISSED", tr("You passed in %d epochs.") % loop.total)
	if loop.total <= QUICK_STUDY:
		GameState.quick_study.emit()

func _on_tasks() -> void:
	if over and GameState.is_task_done("burn") and not _files.is_empty():
		for l in _files:
			l.text = tr("SUBJECT: ?")
		_files.clear()
		AIDirector.burn_dossier()
		GameState.skirmish_event.emit("FILE BURNED", "It has forgotten how you fight. It will have to watch you again.")

# ---------- things in the rooms ----------

## A slab that goes up into the wall.
class Door extends StaticBody3D:
	var open := false
	var share := 0.0
	var _slab: Node3D
	var _shape: CollisionShape3D

	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		_shape = CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(WAY * 2.0, WAY_H, 0.4)
		_shape.shape = bs
		_shape.position.y = WAY_H * 0.5
		add_child(_shape)
		_slab = Node3D.new()
		add_child(_slab)
		for part: Array in [[Vector3(0, WAY_H * 0.5, 0), Vector3(WAY * 2.0, WAY_H, 0.36), BoxSet.mat(GREEN.lightened(0.08), 0.4, 0.2)],
				[Vector3(0, 0.3, 0), Vector3(WAY * 2.0, 0.5, 0.4), BoxSet.mat(BoxSet.STEEL, 0.35, 0.7)],
				[Vector3(0, 1.15, 0), Vector3(WAY * 1.7, 0.1, 0.46), BoxSet.mat(BoxSet.STEEL, 0.3, 0.8)],
				[Vector3(0, 0, 0.0), Vector3(0.05, WAY_H * 2.0, 0.38), BoxSet.mat(BoxSet.DARK, 0.6)]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[1]
			mi.mesh = bm
			mi.position = part[0]
			mi.material_override = part[2]
			_slab.add_child(mi)

	func _physics_process(delta: float) -> void:
		var was := share
		share = move_toward(share, 1.0 if open else 0.0, delta * (3.4 if open else 5.0))
		if (was == 0.0 and share > 0.0) or (was == 1.0 and share < 1.0):
			AudioBus.play_synth_at("servo_step_heavy", global_position, 0.0, 0.7)
		_slab.position.y = share * (WAY_H - 0.1)
		_shape.disabled = share > 0.6

## Somebody has to stand on it.
class Plate extends Node3D:
	const R := 1.15
	var down := false
	var linger := 0.0 ## s it stays down after the last body has left it
	var _left := 0.0
	var _glow: StandardMaterial3D
	var _disc: MeshInstance3D

	func _init() -> void:
		_glow = StandardMaterial3D.new()
		_glow.albedo_color = Color(0.3, 0.2, 0.05)
		_glow.emission_enabled = true
		_glow.emission = AMBER
		_glow.emission_energy_multiplier = 0.25

	func _ready() -> void:
		_disc = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = R
		cm.bottom_radius = R + 0.08
		cm.height = 0.1
		_disc.mesh = cm
		_disc.material_override = _glow
		_disc.position.y = 0.05
		add_child(_disc)
		var rim := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = R + 0.06
		t.outer_radius = R + 0.22
		rim.mesh = t
		rim.material_override = BoxSet.mat(BoxSet.STEEL, 0.35, 0.7)
		add_child(rim)

	func wire(at: Vector3, size: Vector3) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = _glow
		mi.position = at
		add_child(mi)

	func reset() -> void:
		_left = 0.0
		_go(false, false)

	func press(by: Array[Node3D], delta: float) -> bool:
		var on := by.any(func(b: Node3D) -> bool:
			var d := b.global_position - global_position
			return Vector2(d.x, d.z).length() < R + 0.15 and absf(d.y) < 0.6)
		_left = linger if on else _left - delta
		_go(on or _left > 0.0)
		return down

	func _go(v: bool, heard: bool = true) -> void:
		if v == down:
			return
		down = v
		_glow.emission_energy_multiplier = 2.6 if v else 0.25
		_disc.position.y = 0.01 if v else 0.05
		if heard:
			AudioBus.play_synth_at("action_clack", global_position, 2.0, 0.6 if v else 0.45)

## A hand that goes up when it is shot and is down again a moment later.
class Hand extends StaticBody3D:
	const HOLD := 2.0
	var up := 0.0
	var _kept := false
	var _arm: Node3D
	var _glow: StandardMaterial3D

	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.invulnerable = true # a hit still reaches notify_shield_hit
		add_child(hp)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(2.2, 3.2, 0.8)
		cs.shape = bs
		cs.position.y = 1.6
		add_child(cs)
		_glow = StandardMaterial3D.new()
		_glow.albedo_color = Color(0.5, 0.46, 0.38)
		_glow.roughness = 0.6
		_glow.emission_enabled = true
		_glow.emission = AMBER
		_glow.emission_energy_multiplier = 0.12
		_part(self, Vector3(0, 0.45, 0), Vector3(1.5, 0.9, 0.9), BoxSet.mat(WOOD.lightened(0.15), 0.5))
		_arm = Node3D.new()
		_arm.position.y = 0.9
		_arm.rotation.x = 1.0
		add_child(_arm)
		_part(_arm, Vector3(0, 0.35, 0), Vector3(0.34, 0.7, 0.3), BoxSet.mat(BoxSet.STEEL, 0.4, 0.6))
		_part(_arm, Vector3(0, 1.0, 0), Vector3(0.95, 0.8, 0.24), _glow)
		for i in 4:
			_part(_arm, Vector3(-0.36 + i * 0.24, 1.75, 0), Vector3(0.19, [0.62, 0.78, 0.74, 0.56][i], 0.2), _glow)
		var thumb := _part(_arm, Vector3(0.62, 1.12, 0), Vector3(0.2, 0.56, 0.2), _glow)
		thumb.rotation.z = -0.6

	func _part(on: Node, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = at
		mi.material_override = m
		on.add_child(mi)
		return mi

	func reset() -> void:
		up = 0.0
		_kept = false

	func keep() -> void:
		_kept = true

	func notify_shield_hit(source: Variant) -> void:
		if source is EnemyBase:
			return
		if up <= 0.0:
			AudioBus.play_synth_at("pickup_ammo", global_position, 2.0, 1.2)
		up = HOLD

	func _physics_process(delta: float) -> void:
		if not _kept:
			up = maxf(0.0, up - delta)
		var on := up > 0.0
		_arm.rotation.x = move_toward(_arm.rotation.x, 0.0 if on else 1.0, delta * (9.0 if on else 4.0))
		_glow.emission_energy_multiplier = 1.6 * clampf(up / 0.5, 0.0, 1.0) + 0.12 if on else 0.12

## A question on the wall. It is answered with bullets, yours only.
class Question extends StaticBody3D:
	signal answered
	const NEED := 420.0
	const RATE := 200.0            ## no gun answers faster than this a second
	var number := 1
	var lit := false
	var got := 0.0
	var _budget := 0.0
	var _mark: Label3D
	var _bar: MeshInstance3D
	var _glow: StandardMaterial3D

	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1.0e9
		add_child(hp)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(3.2, 2.6, 0.3)
		cs.shape = bs
		add_child(cs)
		_glow = StandardMaterial3D.new()
		_glow.albedo_color = Color(0.3, 0.05, 0.03)
		_glow.emission_enabled = true
		_glow.emission = EpochLoop.RED
		for part: Array in [[Vector3.ZERO, Vector3(3.2, 2.6, 0.16), BoxSet.mat(SLATE, 0.7)],
				[Vector3(0, 1.32, 0.05), Vector3(3.4, 0.12, 0.24), _glow], [Vector3(0, -1.32, 0.05), Vector3(3.4, 0.12, 0.24), _glow],
				[Vector3(1.64, 0, 0.05), Vector3(0.12, 2.7, 0.24), _glow], [Vector3(-1.64, 0, 0.05), Vector3(0.12, 2.7, 0.24), _glow]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[1]
			mi.mesh = bm
			mi.position = part[0]
			mi.material_override = part[2]
			add_child(mi)
		_mark = Label3D.new()
		_mark.font_size = 220
		_mark.pixel_size = 0.0085
		_mark.outline_size = 0
		_mark.position = Vector3(0, 0.1, 0.12)
		add_child(_mark)
		_bar = MeshInstance3D.new()
		var b2 := BoxMesh.new()
		b2.size = Vector3(1, 0.16, 0.06)
		_bar.mesh = b2
		_bar.material_override = BoxSet.mat(CHALK, 0.8, 0.0, 1.2)
		add_child(_bar)
		ask(false, false)

	func ask(on: bool, was: bool) -> void:
		lit = on
		got = 0.0
		_mark.text = str(number) if was else "?"
		_mark.modulate = CHALK if on or was else Color(CHALK, 0.25)
		_glow.emission = Color(0.35, 0.9, 0.5) if was else EpochLoop.RED
		_glow.emission_energy_multiplier = 2.6 if on else (0.7 if was else 0.08)
		_draw_bar()

	func _draw_bar() -> void:
		var share := clampf(got / NEED, 0.0, 1.0)
		_bar.visible = share > 0.0
		_bar.scale.x = maxf(0.01, 2.9 * share)
		_bar.position = Vector3(-1.45 + 1.45 * share, -1.05, 0.12)

	func _physics_process(delta: float) -> void:
		_budget = minf(RATE * 0.35, _budget + RATE * delta)

	func modify_incoming_damage(amount: float, source: Variant, _origin: Variant = null) -> float:
		if not lit or not (source is Node and (source as Node).is_in_group("player")):
			return 0.0
		var take := minf(amount, _budget)
		_budget -= take
		got += take
		_draw_bar()
		if got >= NEED:
			lit = false
			answered.emit.call_deferred()
		return take
