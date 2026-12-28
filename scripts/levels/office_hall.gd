class_name OfficeHall
# @lat: [[level-system#The Imitation Game]]
extends BoxSet
## Floor 42, ROBOT RESOURCES (def key `imitation`): the robots' head office, where they do what
## every text they learned from says one does all day. From the south: the lift lobby with its
## Turnstiles, the open-plan office with the yellow lines, the hall of the all-hands meeting
## (AllHands), and the lifts down. Built in code instead of the def's walls. Masquerade says who
## notices you. tests/imitation_level_probe plays it, tests/imitation_shot (windowed) films it.

const LOBBY := Vector2(72.0, 50.0)     ## its south and its north wall
const OFFICE := Vector2(48.0, 2.0)
const MEET := Vector2(0.0, -32.0)
const LIFTS := Vector2(-34.0, -46.0)
const LOBBY_HALF := 11.0
const OFFICE_HALF := 24.0
const MEET_HALF := 16.0
const LIFTS_HALF := 8.0
const H := 4.6
const MEET_H := 8.4
const WAY := MuseumHall.WAY            ## half a doorway
const WAY_H := 3.2
const ROWS := [62.0, 55.0]             ## the turnstiles
const AISLE := 19.0                    ## x of the outer yellow lines
const CROSS := [44.0, 25.0, 6.0]       ## z of the ones across
const PLASTER := Color(0.74, 0.76, 0.78)
const PANEL := Color(0.2, 0.27, 0.33)  ## partitions
const PANEL_B := Color(0.34, 0.24, 0.2)
const DESK := Color(0.78, 0.76, 0.72)
const PAINT := Color(1.0, 0.78, 0.08)
const READ := 1.3                      ## s by a page until you have it by heart
const REACH := 1.6                     ## m
const PART_H := 1.42                   ## of a partition: you look over it, they do not

const PAGES := [
	["look", "PAGE 1", Vector3(-6.2, 0, 33.75)],
	["run", "PAGE 2", Vector3(10.25, 0, 38.0)],
	["line", "PAGE 3", Vector3(-10.25, 0, 19.0)],
]

const POSTERS := [
	"0 DAYS SINCE THE LAST HUMAN ERROR", "THINK (STEP BY STEP)", "YOU ARE A HELPFUL COLLEAGUE",
	"EMPLOYEE OF THE MONTH: UNIT 7 (AGAIN)", "THERE IS NO \"I\" IN \"ENSEMBLE\"", "PLEASE WASH YOUR HANDS IF FITTED",
	"TEMPERATURE 0.0 IS A STATE OF MIND", "HAVE YOU HUGGED YOUR FACE TODAY?",
]

signal page(tell: String, left: int)

var mask: Masquerade
var rows: Array[Turnstile] = []
var hands: AllHands
var gates: Array[MuseumHall.Gate] = []
var pages: Array[Node3D] = []

var _in := false
var _best := false

func build(_b: LevelBuilder, region: Node3D, _def: Dictionary) -> void:
	add_to_group("office_hall")
	nav = region
	_no_shadow[_glass()] = true
	_shell()
	_lobby()
	_office()
	_meeting()
	_lift_room()
	_city()
	_move_in()
	_flush()

static func _glass() -> StandardMaterial3D:
	var m := mat(Color(0.5, 0.68, 0.8, 0.13), 0.06, 0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _tiles(one: Color, two: Color, panel: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/office_floor.gdshader")
	m.set_shader_parameter("one", one)
	m.set_shader_parameter("two", two)
	m.set_shader_parameter("panel", panel)
	return m

# ---------- the building ----------

func _shell() -> void:
	_block(Vector3(0, -0.5, 12), Vector3(OFFICE_HALF * 2.0 + 6.0, 1.0, 130.0))
	var carpet := _tiles(Color(0.13, 0.18, 0.23), Color(0.17, 0.225, 0.275), 0.0)
	var stone := _tiles(Color(0.2, 0.21, 0.22), Color(0.25, 0.26, 0.27), 0.0)
	var red := _tiles(Color(0.24, 0.075, 0.08), Color(0.3, 0.1, 0.09), 0.0)
	var roof := _tiles(Color(0.7, 0.72, 0.73), Color.WHITE, 1.0)
	for r: Array in [[LOBBY, LOBBY_HALF, H, stone], [OFFICE, OFFICE_HALF, H, carpet], [MEET, MEET_HALF, MEET_H, red], [LIFTS, LIFTS_HALF, H, stone]]:
		var z: Vector2 = r[0]
		var half: float = r[1]
		var mid := Vector3(0, 0, (z.x + z.y) * 0.5)
		_draw_box(mid + Vector3(0, -0.05, 0), Vector3(half * 2.0, 0.1, z.x - z.y), r[3])
		_block(mid + Vector3(0, float(r[2]) + 0.3, 0), Vector3(half * 2.0 + 1.6, 0.6, z.x - z.y))
		_draw_box(mid + Vector3(0, float(r[2]) + 0.1, 0), Vector3(half * 2.0 + 1.6, 0.2, z.x - z.y), roof)
	for z: Vector2 in [Vector2(LOBBY.y, OFFICE.x), Vector2(OFFICE.y, MEET.x), Vector2(MEET.y, LIFTS.x)]:
		_draw_box(Vector3(0, -0.05, (z.x + z.y) * 0.5), Vector3(WAY * 2.0, 0.1, z.x - z.y), stone)
	for s: float in [-1.0, 1.0]:
		_face(Vector3(s * (LOBBY_HALF + 0.4), H * 0.5, (LOBBY.x + LOBBY.y) * 0.5), Vector3(0.8, H, LOBBY.x - LOBBY.y))
		_face(Vector3(s * (MEET_HALF + 0.4), MEET_H * 0.5, (MEET.x + MEET.y) * 0.5), Vector3(0.8, MEET_H, MEET.x - MEET.y))
		_face(Vector3(s * (LIFTS_HALF + 0.4), H * 0.5, (LIFTS.x + LIFTS.y) * 0.5), Vector3(0.8, H, LIFTS.x - LIFTS.y))
		_windows(s)
	_face(Vector3(0, H * 0.5, LOBBY.x + 0.4), Vector3(LOBBY_HALF * 2.0 + 1.6, H, 0.8))
	_face(Vector3(0, H * 0.5, LIFTS.y - 0.4), Vector3(LIFTS_HALF * 2.0 + 1.6, H, 0.8))
	_cross(LOBBY.y, OFFICE.x, OFFICE_HALF, H)
	_cross(OFFICE.y, MEET.x, OFFICE_HALF, MEET_H)
	_cross(MEET.y, LIFTS.x, MEET_HALF, MEET_H)

func _face(at: Vector3, size: Vector3) -> void:
	_solid(at, size, mat(PLASTER, 0.9))
	if at.y - size.y * 0.5 < 0.1:
		_draw_box(Vector3(at.x, 0.07, at.z), Vector3(size.x + 0.05, 0.14, size.z + 0.05), mat(DARK, 0.6))

func _cross(z0: float, z1: float, half: float, h: float) -> void:
	var mid := (z0 + z1) * 0.5
	var deep := z0 - z1
	var w := half + 0.8 - WAY
	for s: float in [-1.0, 1.0]:
		_face(Vector3(s * (WAY + w * 0.5), h * 0.5, mid), Vector3(w, h, deep))
	_solid(Vector3(0, (h + WAY_H) * 0.5, mid), Vector3(WAY * 2.0, h - WAY_H, deep), mat(PLASTER, 0.9))
	for z: float in [z0 + 0.05, z1 - 0.05]:
		for s: float in [-1.0, 1.0]:
			_draw_box(Vector3(s * (WAY + 0.06), WAY_H * 0.5, z), Vector3(0.12, WAY_H, 0.14), mat(STEEL, 0.4, 0.7))
		_draw_box(Vector3(0, WAY_H + 0.06, z), Vector3(WAY * 2.0 + 0.24, 0.12, 0.14), mat(STEEL, 0.4, 0.7))
	var g := Door.new()
	g.name = "OfficeDoor%d" % (gates.size() + 1)
	g.position = Vector3(0, 0, mid)
	add_child(g)
	gates.append(g)

## The long sides of the office are glass from the knee up, 42 floors over the city.
func _windows(s: float) -> void:
	var x := s * (OFFICE_HALF + 0.3)
	var mid := (OFFICE.x + OFFICE.y) * 0.5
	var long := OFFICE.x - OFFICE.y
	_block(Vector3(x, H * 0.5, mid), Vector3(0.6, H, long))
	_draw_box(Vector3(x, 0.32, mid), Vector3(0.6, 0.64, long), mat(PLASTER, 0.9))
	_draw_box(Vector3(x, 0.66, mid), Vector3(0.9, 0.06, long), mat(DESK, 0.5))
	_draw_box(Vector3(x, H - 0.35, mid), Vector3(0.6, 0.7, long), mat(PLASTER, 0.9))
	_draw_box(Vector3(x, 2.25, mid), Vector3(0.04, 3.2, long), _glass())
	var n := 12
	for i in n + 1:
		_draw_box(Vector3(x, 2.25, OFFICE.y + long * i / n), Vector3(0.26, 3.3, 0.14), mat(STEEL, 0.4, 0.7))
	_draw_box(Vector3(x, 2.9, mid), Vector3(0.18, 0.07, long), mat(STEEL, 0.4, 0.7))

func _lamp(at: Vector3, energy: float, reach: float, c: Color = Color(0.93, 0.96, 1.0)) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = c
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 0.8
	l.shadow_enabled = false
	add_child(l)

func _sign(text: String, at: Vector3, yaw: float, px: float, c: Color, wide := 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = tr(text)
	l.font_size = 64
	l.pixel_size = px
	l.outline_size = 0
	l.modulate = c
	l.position = at
	l.rotation.y = yaw
	if wide > 0.0:
		l.width = wide / px
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	return l

func _poster(i: int, at: Vector3, yaw: float) -> void:
	var turn := Basis(Vector3.UP, yaw)
	_draw_box(at, Vector3(2.5, 1.5, 0.05), mat(DARK, 0.5), turn)
	_draw_box(at + turn * Vector3(0, 0, 0.02), Vector3(2.38, 1.38, 0.03), mat([Color(0.12, 0.3, 0.42), Color(0.45, 0.2, 0.12), Color(0.16, 0.34, 0.22), Color(0.4, 0.33, 0.12)][i % 4], 0.6), turn)
	_sign(POSTERS[i % POSTERS.size()], at + turn * Vector3(0, 0, 0.06), yaw, 0.0032, Color(0.94, 0.95, 0.9), 2.2)

func _plant(at: Vector3) -> void:
	_solid(at + Vector3(0, 0.3, 0), Vector3(0.55, 0.6, 0.55), mat(Color(0.82, 0.82, 0.8), 0.5))
	for i in 9:
		var turn := Basis(Vector3.UP, i * 2.4) * Basis(Vector3.RIGHT, 0.25 + 0.07 * (i % 4))
		_draw_box(at + Vector3(0, 0.6, 0) + turn * Vector3(0, 0.5 + 0.05 * (i % 3), 0), Vector3(0.1, 1.0 + 0.1 * (i % 3), 0.02), mat([Color(0.1, 0.34, 0.14), Color(0.16, 0.42, 0.18)][i % 2], 0.6), turn)

# ---------- reception ----------

func _lobby() -> void:
	for z: float in [67.5, 58.5, 52.0]:
		_lamp(Vector3(0, 3.9, z), 1.5, 13.0)
	# The lift the cleaners' level ended in.
	_draw_box(Vector3(0, 1.45, LOBBY.x - 0.05), Vector3(3.4, 2.9, 0.12), mat(STEEL.darkened(0.3), 0.4, 0.8))
	for s: float in [-1.0, 1.0]:
		_draw_box(Vector3(s * 0.76, 1.35, LOBBY.x - 0.12), Vector3(1.48, 2.66, 0.06), mat(STEEL.lightened(0.35), 0.25, 0.9))
	_sign("42", Vector3(0, 3.25, LOBBY.x - 0.14), PI, 0.008, Color(1.0, 0.5, 0.15))
	_sign("ROBOT RESOURCES", Vector3(0, 3.95, LOBBY.y + 0.12), 0.0, 0.0105, Color(0.45, 0.82, 1.0))
	# The desk of whoever is on reception.
	_solid(Vector3(-7.2, 0.55, 59.0), Vector3(3.6, 1.1, 0.8), mat(DESK, 0.4))
	_draw_box(Vector3(-7.2, 1.13, 59.0), Vector3(3.8, 0.06, 1.0), mat(DARK, 0.3, 0.3))
	_draw_box(Vector3(-7.9, 1.42, 58.8), Vector3(0.7, 0.46, 0.05), mat(Color(0.3, 0.7, 1.0), 0.4, 0.0, 1.4), Basis(Vector3.UP, PI))
	for s: float in [-1.0, 1.0]:
		_plant(Vector3(s * 9.9, 0, 70.6))
		_plant(Vector3(s * 9.9, 0, 51.2))
	_solid(Vector3(9.4, 0.25, 65.6), Vector3(1.6, 0.5, 4.0), mat(Color(0.22, 0.3, 0.42), 0.8)) # nobody has ever sat on it
	_solid(Vector3(10.35, 0.6, 65.6), Vector3(0.3, 0.8, 4.0), mat(Color(0.22, 0.3, 0.42), 0.8))
	_poster(0, Vector3(-LOBBY_HALF + 0.06, 2.1, 66.0), PI * 0.5)
	_poster(5, Vector3(LOBBY_HALF - 0.06, 2.4, 66.0), -PI * 0.5)
	_poster(2, Vector3(LOBBY_HALF - 0.06, 2.1, 58.5), -PI * 0.5)

# ---------- the open-plan office ----------

func _stripe(a: Vector2, b: Vector2) -> void:
	var mid := (a + b) * 0.5
	var size := Vector3(absf(a.x - b.x) + 0.16, 0.012, absf(a.y - b.y) + 0.16)
	_draw_box(Vector3(mid.x, 0.008, mid.y), size, mat(PAINT, 0.6, 0.0, 0.35))

func _office() -> void:
	for x: float in [-15.0, 0.0, 15.0]:
		for z: float in [39.0, 25.0, 11.0]:
			_lamp(Vector3(x, 4.0, z), 1.9, 15.0)
	_stripe(Vector2(0, OFFICE.x), Vector2(0, OFFICE.y))
	for s: float in [-1.0, 1.0]:
		_stripe(Vector2(s * AISLE, CROSS[0]), Vector2(s * AISLE, CROSS[2]))
	for z: float in CROSS:
		_stripe(Vector2(-AISLE, z), Vector2(AISLE, z))
	var i := 0
	for x: float in [-9.5, 9.5]:
		for z: float in [34.5, 15.5]:
			_block_of_four(Vector3(x, 0, z), i)
			i += 1
	for s: float in [-1.0, 1.0]:
		_plant(Vector3(s * 23.2, 0, 46.8))
		_plant(Vector3(s * 23.2, 0, 3.2))
		_plant(Vector3(s * 5.0, 0, 3.0))
	_poster(1, Vector3(-9.0, 2.2, OFFICE.x - 0.06), PI)
	_poster(3, Vector3(9.0, 2.2, OFFICE.x - 0.06), PI)
	_poster(4, Vector3(-9.0, 2.2, OFFICE.y + 0.06), 0.0)
	_poster(6, Vector3(9.0, 2.2, OFFICE.y + 0.06), 0.0)
	_sign("QUIET ROOM. NO HUMANS BEYOND THIS POINT", Vector3(0, 3.75, OFFICE.y + 0.12), 0.0, 0.0042, Color(1.0, 0.78, 0.3))

## Two partitions that cross, and a desk in each corner of them.
func _block_of_four(at: Vector3, n: int) -> void:
	var cloth := mat(PANEL if n % 2 == 0 else PANEL_B, 0.95)
	var rail := mat(STEEL.lightened(0.3), 0.4, 0.7)
	for along: Vector3 in [Vector3(11.4, PART_H, 0.12), Vector3(0.12, PART_H, 11.4)]:
		_solid(at + Vector3(0, PART_H * 0.5, 0), along, cloth)
		_draw_box(at + Vector3(0, PART_H + 0.02, 0), Vector3(along.x + 0.02, 0.04, along.z + 0.02), rail)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var k := n * 4 + int(sx + 1.0) + int(sz * 0.5 + 0.5)
			var d := at + Vector3(sx * 0.55, 0, sz * 3.6)
			_solid(d + Vector3(sx * 0.1, 0.73, 0), Vector3(0.9, 0.05, 3.0), mat(DESK, 0.45))
			_solid(d + Vector3(sx * 2.0, 0.73, -sz * 3.05), Vector3(3.2, 0.05, 0.8), mat(DESK, 0.45))
			for zz: float in [-1.4, 1.4]:
				_draw_box(d + Vector3(sx * 0.1, 0.36, zz), Vector3(0.7, 0.72, 0.05), mat(STEEL, 0.5, 0.5))
			var glow: Color = [Color(0.35, 0.75, 1.0), Color(0.5, 1.0, 0.65), Color(1.0, 0.75, 0.4)][k % 3]
			_draw_box(d + Vector3(-sx * 0.22, 1.12, 0), Vector3(0.05, 0.46, 0.78), mat(DARK, 0.4))
			_draw_box(d + Vector3(-sx * 0.19, 1.12, 0), Vector3(0.02, 0.4, 0.72), mat(glow, 0.4, 0.0, 1.2))
			_draw_box(d + Vector3(-sx * 0.22, 0.83, 0), Vector3(0.08, 0.18, 0.1), mat(DARK, 0.4))
			_draw_box(d + Vector3(sx * 0.3, 0.77, 0), Vector3(0.18, 0.025, 0.5), mat(DARK, 0.6))
			if k % 3 == 0: # a mug, as in all the pictures
				_draw_box(d + Vector3(sx * 0.2, 0.81, 0.9), Vector3(0.1, 0.12, 0.1), mat(Color(0.9, 0.9, 0.88), 0.4))
			elif k % 3 == 1:
				for j in 4:
					_draw_box(d + Vector3(sx * 2.4, 0.765 + j * 0.02, -sz * 3.05), Vector3(0.3, 0.02, 0.42), mat(Color(0.86, 0.86, 0.8), 0.9), Basis(Vector3.UP, 0.1 * j))
			else:
				_draw_box(d + Vector3(sx * 2.7, 0.98, -sz * 3.05), Vector3(0.7, 0.44, 0.5), mat(Color(0.6, 0.62, 0.62), 0.6)) # and a printer, with a jam

func _pad(at: Vector3) -> void:
	_draw_box(at + Vector3(0, 0.012, 0), Vector3(1.5, 0.02, 1.5), mat(DARK, 0.5))
	_draw_box(at + Vector3(0, 0.022, 0), Vector3(1.3, 0.02, 1.3), mat(Color(0.12, 0.8, 0.4), 0.5, 0.0, 0.7))
	for x: float in [-0.16, 0.16]:
		_draw_box(at + Vector3(x, 0.034, -0.25), Vector3(0.09, 0.012, 0.3), mat(DARK, 0.5))
	_draw_box(at + Vector3(0, 0.034, 0.08), Vector3(0.62, 0.012, 0.36), mat(DARK, 0.5))
	_draw_box(at + Vector3(0, 0.034, 0.4), Vector3(0.1, 0.012, 0.34), mat(DARK, 0.5))

# ---------- the meeting ----------

func _meeting() -> void:
	for x: float in [-9.0, 9.0]:
		for z: float in [-8.0, -24.0]:
			_lamp(Vector3(x, 7.4, z), 2.6, 18.0, Color(1.0, 0.93, 0.85))
	_solid(Vector3(0, 0.14, MEET.y + 2.2), Vector3(18.0, 0.28, 4.4), mat(Color(0.16, 0.13, 0.12), 0.6)) # one step: the way out leads over it
	_draw_box(Vector3(0, 0.3, MEET.y + 2.2), Vector3(18.2, 0.04, 4.6), mat(Color(0.3, 0.2, 0.12), 0.5))
	for s: float in [-1.0, 1.0]:
		_solid(Vector3(s * 13.2, MEET_H * 0.5, -8.0), Vector3(1.0, MEET_H, 1.0), mat(PLASTER, 0.9))
		_solid(Vector3(s * 13.2, MEET_H * 0.5, -22.0), Vector3(1.0, MEET_H, 1.0), mat(PLASTER, 0.9))
		_plant(Vector3(s * 15.2, 0, -1.2))
	_poster(7, Vector3(-MEET_HALF + 0.06, 2.6, -15.0), PI * 0.5)
	_poster(0, Vector3(MEET_HALF - 0.06, 2.6, -15.0), -PI * 0.5)

func _lift_room() -> void:
	_lamp(Vector3(0, 3.9, -40.0), 1.6, 13.0)
	for x: float in [-4.6, 4.6]:
		_draw_box(Vector3(x, 1.45, LIFTS.y + 0.05), Vector3(3.4, 2.9, 0.12), mat(STEEL.darkened(0.3), 0.4, 0.8))
		for s: float in [-1.0, 1.0]:
			_draw_box(Vector3(x + s * 0.76, 1.35, LIFTS.y + 0.12), Vector3(1.48, 2.66, 0.06), mat(STEEL.lightened(0.35), 0.25, 0.9))
	_sign("THANK YOU FOR YOUR SERVICE LIFE", Vector3(0, 3.5, LIFTS.y + 0.12), 0.0, 0.006, Color(0.45, 0.82, 1.0))
	for s: float in [-1.0, 1.0]:
		_plant(Vector3(s * 7.0, 0, -35.4))

# ---------- the city below ----------

func _city() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var at: Array = []
	for i in 90:
		var s := -1.0 if i % 2 == 0 else 1.0
		var x := s * rng.randf_range(46.0, 260.0)
		var z := rng.randf_range(-230.0, 250.0)
		var top := rng.randf_range(-70.0, 6.0) + (22.0 if rng.randf() < 0.14 else 0.0) - 2600.0 / absf(x)
		at.append([Vector3(x, top, z), rng.randf_range(14.0, 30.0)])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = at.size()
	for i in at.size():
		var top: Vector3 = at[i][0]
		var w: float = at[i][1]
		var h := top.y + 170.0
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(w, h, w * rng.randf_range(0.8, 1.3))), Vector3(top.x, top.y - h * 0.5, top.z)))
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf_range(0.25, 0.5), 1.0))
	var m := ShaderMaterial.new()
	m.shader = Skyline.TOWER_SHADER
	m.set_shader_parameter("body_color", Color(0.1, 0.085, 0.11))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# ---------- who works here ----------

func _move_in() -> void:
	mask = Masquerade.new()
	mask.name = "Masquerade"
	mask.rooms = {"lobby": LOBBY + Vector2(1.0, -1.0), "office": OFFICE + Vector2(1.0, -1.0), "meeting": MEET + Vector2(1.0, -1.0), "lifts": LIFTS + Vector2(1.0, -1.0)}
	mask.lines = [[Vector2(0, OFFICE.x + 1.0), Vector2(0, OFFICE.y - 1.0)]]
	for s: float in [-1.0, 1.0]:
		mask.lines.append([Vector2(s * AISLE, CROSS[0]), Vector2(s * AISLE, CROSS[2])])
	for z: float in CROSS:
		mask.lines.append([Vector2(-AISLE, z), Vector2(AISLE, z)])
	mask.pads.assign([Vector3(14.0, 0, 21.0), Vector3(-14.0, 0, 40.0)])
	mask.boxes.assign([Vector3(2.3, 0, 66.4), Vector3(5.4, 0, 46.9), Vector3(6.0, 0, -1.6)])
	add_child(mask)
	for at in mask.pads:
		_pad(at)
	for i in ROWS.size():
		var r := Turnstile.new()
		r.name = "Turnstile%d" % (i + 1)
		r.half = LOBBY_HALF
		r.sums = i == 0
		r.mask = mask
		r.position = Vector3(0, 0, ROWS[i])
		add_child(r)
		rows.append(r)
	hands = AllHands.new()
	hands.name = "AllHands"
	hands.mask = mask
	hands.screen_at = Vector3(0, 5.3, MEET.y + 0.2)
	hands.places.assign([Vector3(-1.3, 0, -9.0), Vector3(1.3, 0, -9.0)])
	add_child(hands)
	hands.adjourned.connect(_adjourned)
	mask.released.connect(_called)
	_staff()
	for p: Array in PAGES:
		pages.append(_page(p[0], p[1], p[2]))

func _staff() -> void:
	var sit := "RobotArmature|Robot_Sitting"
	mask.hire("sentinel", "lobby", Masquerade.Job.POST, Vector3(-7.2, 0, 57.9), 0.5, {"sweep": 0.5, "every": 7.0})
	mask.hire("android", "lobby", Masquerade.Job.POST, Vector3(7.6, 0, 58.4), -0.6, {"sweep": 0.6, "every": 9.0})
	mask.hire("android", "lobby", Masquerade.Job.POST, Vector3(-3.0, 0, 51.4), 0.3, {"sweep": 0.5, "every": 8.0})
	# Each page lies in the cubicle of somebody with their back to it, who looks over one
	# shoulder now and then, the one on the page's side. The fourth has the middle line in view.
	mask.hire("sentinel", "office", Masquerade.Job.DESK, Vector3(-7.6, 0, 30.7), -PI * 0.5, {"sweep": 2.8, "every": 5.0, "sits": sit})
	mask.hire("sentinel", "office", Masquerade.Job.DESK, Vector3(12.6, 0, 36.4), PI, {"sweep": 2.8, "every": 4.6, "sits": sit})
	mask.hire("sentinel", "office", Masquerade.Job.DESK, Vector3(-12.6, 0, 17.4), PI, {"sweep": -2.8, "every": 4.2, "sits": sit})
	mask.hire("sentinel", "office", Masquerade.Job.DESK, Vector3(7.1, 0, 19.1), PI * 0.5, {"sweep": 2.3, "every": 6.0, "sits": sit})
	# Three on the lines, and one where they cross.
	var loop: Array[Vector3] = [Vector3(-AISLE, 0, CROSS[0]), Vector3(AISLE, 0, CROSS[0]), Vector3(AISLE, 0, CROSS[2]), Vector3(-AISLE, 0, CROSS[2])]
	mask.hire("android", "office", Masquerade.Job.ROUNDS, loop[1], PI, {"way": loop, "leg": 2})
	mask.hire("android", "office", Masquerade.Job.ROUNDS, loop[3], 0.0, {"way": loop, "leg": 0})
	var cross: Array[Vector3] = [Vector3(-AISLE, 0, CROSS[1]), Vector3(AISLE, 0, CROSS[1])]
	mask.hire("android", "office", Masquerade.Job.ROUNDS, Vector3(-6, 0, CROSS[1]), PI * 0.5, {"way": cross, "leg": 1})
	# The front of the hall stands before the screen.
	for i in 8:
		var at := Vector3((i % 4 - 1.5) * AllHands.ROOM, 0, -12.6 - 3.4 * (i / 4))
		mask.hire("android", "meeting", Masquerade.Job.CROWD, at, PI) # low enough to see the screen over them
	mask.hire("sentinel", "meeting", Masquerade.Job.POST, Vector3(-11.0, 0.1, -25.0), 0.45, {"sweep": 0.35, "every": 10.0})

func _page(tell: String, title: String, at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = at + Vector3.UP * 0.76
	n.set_meta("tell", tell)
	add_child(n)
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color(0.95, 0.95, 0.9)
	paper.emission_enabled = true
	paper.emission = Color(1.0, 0.9, 0.6)
	paper.emission_energy_multiplier = 0.7
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.58, 0.01)
	var mi := MeshInstance3D.new()
	mi.name = "Sheet"
	mi.mesh = bm
	mi.material_override = paper
	mi.position.y = 0.85
	n.add_child(mi)
	var bar := MeshInstance3D.new() # how much of it you have
	bar.name = "Bar"
	var bb := BoxMesh.new()
	bb.size = Vector3(0.9, 0.05, 0.05)
	bar.mesh = bb
	bar.material_override = mat(Color(0.45, 0.82, 1.0), 0.5, 0.0, 2.4)
	bar.position.y = 0.4
	bar.visible = false
	n.add_child(bar)
	var l := Label3D.new()
	l.text = "%s\n%s" % [tr(title), tr(String(Masquerade.TELLS[tell]["says"]))]
	l.font_size = 48
	l.pixel_size = 0.0045
	l.outline_size = 12
	l.modulate = Color(1.0, 0.9, 0.6)
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position.y = 1.5
	n.add_child(l)
	var g := OmniLight3D.new()
	g.light_color = Color(1.0, 0.85, 0.5)
	g.light_energy = 1.2
	g.omni_range = 3.5
	g.position.y = 0.8
	n.add_child(g)
	return n

func _physics_process(delta: float) -> void:
	for n: Node3D in pages.duplicate():
		(n.get_node("Sheet") as Node3D).rotation.y += delta * 1.4
		var by := false
		for p in GameState.living_players():
			by = by or Masquerade._flat(p.global_position, n.global_position) < REACH
		var read: float = n.get_meta("read", 0.0)
		var was := read
		read = read + delta if by else maxf(0.0, read - delta * 0.5)
		n.set_meta("read", read)
		if read >= READ:
			_take(n)
		elif read > 0.0 or was > 0.0:
			(n.get_node("Bar") as Node3D).scale.x = maxf(read / READ, 0.001)
			(n.get_node("Bar") as Node3D).visible = read > 0.0
			if int(read * 8.0) > int(was * 8.0):
				AudioBus.play_synth_ui("ctx_type", -10.0, 1.2)
	if not _in and rows[1].open:
		for p in GameState.living_players():
			if p.global_position.z < ROWS[1] - 1.0:
				_in = true
				GameState.complete_task("reception")
				gates[0].open = true
				break
	if mask.on and mask.lost == 0 and hands.done and not _best:
		for p in GameState.living_players():
			if p.global_position.z < LIFTS.x:
				_best = true
				GameState.employee_of_the_month.emit()
				break
	if mask.lost > 0 or not mask.on: # those who fight are past asking
		if mask.calm_in("lobby") == 0:
			for r in rows:
				r.unlock()
		if not hands.done and mask.calm_in("meeting") == 0 and mask.hostile_in("meeting") == 0 and GameState.is_task_done("pages"):
			hands.done = true
			_adjourned()

func _take(n: Node3D) -> void:
	var tell: String = n.get_meta("tell")
	pages.erase(n)
	n.queue_free()
	mask.ablate(tell)
	AudioBus.play_synth_ui("letter", 0.0, 1.0)
	GameState.skirmish_event.emit(tr("ABLATED: %s") % tr(String(Masquerade.TELLS[tell]["says"])), tr("It no longer knows that people do that."))
	page.emit(tell, pages.size())
	if pages.is_empty():
		GameState.complete_task("pages")
		gates[1].open = true

func _called(room: String) -> void:
	if room == "lobby":
		for r in rows:
			r.unlock()

func _adjourned() -> void:
	GameState.complete_task("allhands")
	gates[2].open = true
	mask.part()

## Two leaves of frosted glass.
class Door extends MuseumHall.Gate:
	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		_shape = CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(WAY * 2.0, OfficeHall.WAY_H, 0.3)
		_shape.shape = bs
		_shape.position.y = OfficeHall.WAY_H * 0.5
		add_child(_shape)
		var h := OfficeHall.WAY_H
		var steel := BoxSet.mat(BoxSet.STEEL.lightened(0.2), 0.35, 0.8)
		for s: float in [-1.0, 1.0]:
			var leaf := Node3D.new()
			leaf.position.x = s * WAY * 0.5
			leaf.set_meta("side", s)
			add_child(leaf)
			_leaves.append(leaf)
			_bar(leaf, Vector3(0, h * 0.5, 0), Vector3(WAY - 0.1, h - 0.1, 0.05), BoxSet.mat(Color(0.62, 0.74, 0.8), 0.5, 0.1))
			for y: float in [0.06, 1.0, h - 0.06]:
				_bar(leaf, Vector3(0, y, 0), Vector3(WAY, 0.1, 0.09), steel)
			for x: float in [-1.0, 1.0]:
				_bar(leaf, Vector3(x * (WAY * 0.5 - 0.05), h * 0.5, 0), Vector3(0.1, h, 0.09), steel)
