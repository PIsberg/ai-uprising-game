class_name DarkHall
# @lat: [[level-system#Lights Out]]
extends Node3D
## The hall of Lights Out (def key `dark_hall`), built in code instead of the def's
## walls: 72 x 124 m and 17 high. A lit airlock at the south end, a nave between two
## rows of racks, a stamping line behind the west row and a parts store behind the
## east one, the main breaker at the far north. It is a normal lit room the whole
## time; EchoSight is what hides it.
##
## The racks hold WarFrames. In the dark they are columns. Finishing the `breaker`
## task turns the floodlights on row by row from the north, and then they wake in the
## same order, with the two from the breaker wall walking down the nave behind you.
## tests/lightsout_level_probe.

const HALF := Vector2(36.0, 62.0)
const HIGH := 17.0
const NAVE := 10.5                    ## x of the racks
const ROWS: Array[float] = [-44.0, -32.0, -20.0, -8.0, 4.0, 16.0, 28.0, 40.0]
const LOCK_Z := 49.0                  ## the airlock's inner wall
const LOCK_X := 11.0
const LINE_X := -24.0                 ## the conveyor
const PRESSES: Array[float] = [-27.0, 2.0, 30.0]
const WAKE_GAP := 0.34
const MARCH_PACE := 6.6                ## quicker than a walk, slower than a sprint
const LANE_X := 4.2                   ## where the two that march walk

signal awake

var nav: Node3D
var echo: EchoSight
var frames: Array[WarFrame] = []
var marchers: Array[WarFrame] = []
var lit := false
var _shots := 0 ## fired before the lights came on
var _batches := {} ## material -> Array of [size, transform]
var _lamps: Array[Light3D] = []
var _signs: Array[Label3D] = []
var _presses: Array[StampPress] = []
var _tick := 0.0

func build(b: LevelBuilder, region: Node3D, def: Dictionary) -> void:
	add_to_group("dark_hall")
	nav = region
	var d: Dictionary = def["dark_hall"]
	_shell()
	_airlock()
	_racks()
	_line(b)
	_store()
	_breaker_wall()
	_roof()
	_flush()
	echo = EchoSight.new()
	echo.name = "EchoSight"
	echo.loud_task = String(d.get("breaker", "breaker"))
	for i in ROWS.size():
		echo.rows.append(ROWS[i] + 6.0 if i < ROWS.size() - 1 else HALF.y + 4.0)
	add_child(echo)
	echo.set_lit_box(-LOCK_X, LOCK_Z + 0.4, LOCK_X, HALF.y)
	echo.row_on.connect(func(z: float) -> void:
		for l in _signs:
			l.visible = l.visible or l.position.z < z)
	echo.lights_came_on.connect(_wake_all)
	GameState.tasks_changed.connect(_on_tasks)
	GameState.shot_registered.connect(func() -> void: _shots += int(not lit))
	echo.heard.connect(func(_r: EnemyBase, _at: Vector3) -> void: _teach("echo_ears"))
	for p in _presses:
		p.slammed.connect(_on_slam.bind(p))

# ---------- boxes ----------

static var _mats := {}

static func mat(c: Color, rough: float = 0.7, metallic: float = 0.0, glow: float = 0.0) -> StandardMaterial3D:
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

const WHITE := Color(0.78, 0.8, 0.8)
const FLOOR := Color(0.34, 0.36, 0.38)
const STEEL := Color(0.3, 0.33, 0.37)
const ORANGE := Color(0.95, 0.42, 0.08)
const YELLOW := Color(0.95, 0.76, 0.1)
const DARK := Color(0.1, 0.11, 0.13)

## Drawn only. Every box of one colour ends up in one mesh.
func _draw_box(at: Vector3, size: Vector3, m: Material, turn: Basis = Basis.IDENTITY) -> void:
	if not _batches.has(m):
		_batches[m] = []
	_batches[m].append([size, Transform3D(turn, at)])

## Drawn and solid.
func _solid(at: Vector3, size: Vector3, m: Material, turn: Basis = Basis.IDENTITY) -> StaticBody3D:
	_draw_box(at, size, m, turn)
	return _block(at, size, turn)

func _block(at: Vector3, size: Vector3, turn: Basis = Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.transform = Transform3D(turn, at)
	nav.add_child(body)
	return body

func _flush() -> void:
	for m: Material in _batches:
		# One mesh per 40 m of hall, so the far end is culled when you face away.
		var cells := {}
		for e: Array in _batches[m]:
			var c := int(floor((e[1] as Transform3D).origin.z / 40.0))
			if not cells.has(c):
				cells[c] = SurfaceTool.new()
				(cells[c] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
			var bm := BoxMesh.new()
			bm.size = e[0]
			(cells[c] as SurfaceTool).append_from(bm, 0, e[1])
		for c: int in cells:
			var mi := MeshInstance3D.new()
			mi.mesh = (cells[c] as SurfaceTool).commit()
			mi.material_override = m
			add_child(mi)
	_batches.clear()

# ---------- the hall ----------

func _shell() -> void:
	var w := mat(WHITE, 0.85)
	_solid(Vector3(0, -0.5, 0), Vector3(HALF.x * 2.0, 1.0, HALF.y * 2.0), mat(FLOOR, 0.42, 0.1))
	_solid(Vector3(0, HIGH + 0.5, 0), Vector3(HALF.x * 2.0, 1.0, HALF.y * 2.0), mat(STEEL, 0.9))
	for s: float in [-1.0, 1.0]:
		_solid(Vector3(s * (HALF.x + 0.5), HIGH * 0.5, 0), Vector3(1.0, HIGH, HALF.y * 2.0 + 2.0), w)
		_solid(Vector3(0, HIGH * 0.5, s * (HALF.y + 0.5)), Vector3(HALF.x * 2.0, HIGH, 1.0), w)
		# Ribs, a kick rail and a cable tray: a blank wall gives an echo nothing to hold.
		var z := -HALF.y + 4.0
		while z < HALF.y:
			_draw_box(Vector3(s * (HALF.x - 0.2), HIGH * 0.5, z), Vector3(0.4, HIGH, 0.5), mat(STEEL, 0.6, 0.4))
			z += 8.0
		_draw_box(Vector3(s * (HALF.x - 0.15), 0.5, 0), Vector3(0.3, 0.16, HALF.y * 2.0), mat(YELLOW, 0.6))
		_draw_box(Vector3(s * (HALF.x - 0.5), 5.4, 0), Vector3(0.8, 0.2, HALF.y * 2.0), mat(STEEL, 0.5, 0.6))
		_draw_box(Vector3(s * (HALF.x - 0.45), 5.65, 0), Vector3(0.3, 0.26, HALF.y * 2.0), mat(DARK, 0.8))
	# Lanes painted for vehicles that never needed them.
	for s: float in [-1.0, 1.0]:
		_draw_box(Vector3(s * 7.0, 0.008, -2.0), Vector3(0.22, 0.016, 100.0), mat(YELLOW, 0.7))
	for z in range(-46, 46, 6):
		_draw_box(Vector3(0, 0.008, z), Vector3(0.3, 0.016, 2.6), mat(WHITE, 0.7))

## A small room with a lamp, a bench and a rack for the torches nobody gets to keep.
func _airlock() -> void:
	var w := mat(WHITE, 0.8)
	var h := 4.6
	var depth := HALF.y - LOCK_Z
	var mid := LOCK_Z + depth * 0.5
	for s: float in [-1.0, 1.0]:
		_solid(Vector3(s * (LOCK_X + 0.3), h * 0.5, mid), Vector3(0.6, h, depth), w)
		_solid(Vector3(s * (LOCK_X * 0.5 + 1.4), h * 0.5, LOCK_Z), Vector3(LOCK_X - 2.8, h, 0.6), w)
		_draw_box(Vector3(s * 2.9, h * 0.5, LOCK_Z), Vector3(0.24, h, 0.9), mat(YELLOW, 0.5))
	_solid(Vector3(0, h + 0.2, mid), Vector3(LOCK_X * 2.0 + 1.2, 0.4, depth + 0.6), mat(STEEL, 0.9))
	_draw_box(Vector3(0, 4.0, LOCK_Z), Vector3(5.6, 1.2, 0.7), w)
	_solid(Vector3(-9.4, 0.45, 55.0), Vector3(1.4, 0.9, 5.0), mat(STEEL, 0.5, 0.5))
	_draw_box(Vector3(-10.6, 2.0, 55.0), Vector3(0.2, 1.4, 4.4), mat(DARK, 0.8))
	for i in 6:
		_draw_box(Vector3(-10.4, 2.0, 53.4 + i * 0.65), Vector3(0.18, 0.5, 0.14), mat(ORANGE, 0.5))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 4.0, 56.0)
	lamp.light_color = Color(1.0, 0.86, 0.66)
	lamp.light_energy = 3.2
	lamp.omni_range = 16.0
	lamp.shadow_enabled = false
	add_child(lamp)
	_draw_box(Vector3(0, 4.38, 56.0), Vector3(4.0, 0.08, 0.5), mat(Color(1.0, 0.9, 0.74), 0.5, 0.0, 3.0))
	_board(Vector3(0, 3.98, LOCK_Z + 0.42), "LIGHTS-OUT FACILITY", 0.0, 52, Color(0.1, 0.1, 0.12))
	_board(Vector3(6.6, 2.5, LOCK_Z + 0.36), "NO LAMPS INSIDE.\nNO STAFF INSIDE.\nTHEY HEAR YOU.", 0.0, 44, Color(0.75, 0.16, 0.06))

func _board(at: Vector3, text: String, yaw: float, size: int, c: Color) -> void:
	var l := Label3D.new()
	l.text = "\n".join(Array(text.split("\n")).map(func(s: String) -> String: return tr(s)))
	l.font_size = size
	l.pixel_size = 0.008
	l.outline_size = 0
	l.modulate = c
	l.position = at
	l.rotation.y = yaw
	add_child(l)
	if at.z < LOCK_Z: # text is drawn over the dark, so it waits for its row
		l.visible = false
		_signs.append(l)

func _racks() -> void:
	var o := mat(ORANGE, 0.5, 0.3)
	var steel := mat(STEEL, 0.5, 0.6)
	var n := 0
	for z in ROWS:
		for s: float in [-1.0, 1.0]:
			n += 1
			var x := s * NAVE
			var back := x + s * 3.0
			# A pad, two posts behind it, arms round the waist and the neck.
			_draw_box(Vector3(x + s * 0.6, 0.03, z), Vector3(6.0, 0.06, 6.6), mat(DARK, 0.7, 0.3)) # flush: a kerb in the dark is a trap
			_block(Vector3(x + s * 0.4, 3.0, z), Vector3(2.6, 6.0, 5.4))
			for e: float in [-1.0, 1.0]:
				_solid(Vector3(back, 7.4, z + e * 3.0), Vector3(0.7, 14.8, 0.7), o)
				_draw_box(Vector3(x + s * 1.6, 6.6, z + e * 1.5), Vector3(3.0, 0.4, 0.4), steel)
			for y: float in [3.4, 8.2, 14.4]:
				_draw_box(Vector3(back, y, z), Vector3(0.5, 0.5, 6.0), o)
			_draw_box(Vector3(back, 11.0, z), Vector3(0.5, 0.24, 7.4), steel, Basis(Vector3.RIGHT, 0.86))
			_draw_box(Vector3(back, 11.0, z), Vector3(0.5, 0.24, 7.4), steel, Basis(Vector3.RIGHT, -0.86))
			_board(Vector3(back - s * 0.3, 4.4, z), "WF-%02d" % n, -s * PI * 0.5, 150, DARK)
			var f := WarFrame.new()
			f.number = n
			f.position = Vector3(x, 0.06, z)
			f.rotation.y = -s * PI * 0.5
			f.fence = LOCK_Z - 1.0
			add_child(f)
			frames.append(f)
			# Between racks: something to stand behind, not all of it the same.
			if z < ROWS[-1]:
				match (n * 7) % 5:
					0, 3:
						_crates(Vector3(x + s * 0.4, 0, z + 6.0), n)
					1:
						_solid(Vector3(x, 0.7, z + 6.0), Vector3(3.4, 1.4, 1.2), steel)
	# Two carts left standing in the nave.
	for c: Vector3 in [Vector3(-3.4, 0, 22.0), Vector3(3.6, 0, -14.0)]:
		var cart := Cart.new()
		cart.position = c
		add_child(cart)
		cart.block = _block(c + Vector3(0, 0.5, 0), Vector3(2.0, 1.0, 3.6))
		for part: Array in [[Vector3(0, 0.75, 0), Vector3(2.0, 0.5, 3.6), o], [Vector3(0, 1.3, 0), Vector3(1.4, 0.6, 2.6), steel],
				[Vector3(0, 0.25, -1.3), Vector3(1.8, 0.5, 0.5), mat(DARK, 0.9)], [Vector3(0, 0.25, 1.3), Vector3(1.8, 0.5, 0.5), mat(DARK, 0.9)]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[1]
			mi.mesh = bm
			mi.material_override = part[2]
			mi.position = part[0]
			cart.add_child(mi)

## A cart, until a frame treads on it.
class Cart extends Node3D:
	var block: Node

	func _ready() -> void:
		add_to_group("crushable")

	func crush() -> void:
		remove_from_group("crushable")
		scale = Vector3(1.25, 0.16, 1.12)
		if is_instance_valid(block):
			block.queue_free()
		AudioBus.play_synth_at("impact_metal", global_position, 4.0, 0.5)

func _crates(at: Vector3, seed_n: int) -> void:
	var a := mat(Color(0.42, 0.45, 0.4), 0.8)
	var c := mat(Color(0.5, 0.43, 0.32), 0.85)
	_solid(at + Vector3(0, 0.8, 0), Vector3(2.4, 1.6, 2.0), a, Basis(Vector3.UP, 0.1 * (seed_n % 3)))
	if seed_n % 2 == 0:
		_solid(at + Vector3(0.2, 2.1, 0.1), Vector3(1.5, 1.0, 1.4), c, Basis(Vector3.UP, 0.4))

# ---------- the stamping line ----------

func _line(b: LevelBuilder) -> void:
	var steel := mat(STEEL, 0.4, 0.7)
	var belt := mat(DARK, 0.95)
	var stops: Array[float] = [-56.0]
	for z in PRESSES:
		stops.append(z - 3.4)
		stops.append(z + 3.4)
	stops.append(44.0)
	for i in range(0, stops.size(), 2):
		var a: float = stops[i]
		var z1: float = stops[i + 1]
		var mid := (a + z1) * 0.5
		_solid(Vector3(LINE_X, 0.6, mid), Vector3(3.0, 1.2, z1 - a), steel)
		_draw_box(Vector3(LINE_X, 1.22, mid), Vector3(2.5, 0.06, z1 - a - 0.2), belt)
		var z := a + 2.2
		var k := i
		while z < z1 - 1.6:
			_part(Vector3(LINE_X, 1.25, z), k)
			z += 3.1
			k += 1
	for z in PRESSES:
		var p := StampPress.new()
		p.size = Vector2(4.6, 5.0)
		# Longer along the line than across it: its posts stand on the line, and the
		# way through is across.
		p.clearance = 4.2
		p.period = 3.0
		p.damage = 60.0
		p.position = Vector3(LINE_X, 0, z)
		nav.add_child(p)
		_presses.append(p)
	for z: float in [-40.0, -14.0, 16.0]:
		_crates(Vector3(-32.6, 0, z), int(absf(z)))
	_solid(Vector3(-17.6, 0.8, -36.0), Vector3(1.4, 1.6, 5.0), mat(ORANGE, 0.6, 0.2))
	_solid(Vector3(-17.6, 0.8, 22.0), Vector3(1.4, 1.6, 5.0), mat(ORANGE, 0.6, 0.2))

## What the line makes: arms, heads, shins, waiting for the next blow.
func _part(at: Vector3, k: int) -> void:
	var m := mat(Color(0.2, 0.42, 0.36), 0.5, 0.4)
	var g := mat(WHITE, 0.5, 0.3)
	match k % 3:
		0:
			_draw_box(at + Vector3(0, 0.45, 0), Vector3(1.3, 0.9, 1.0), g)
			_draw_box(at + Vector3(-0.3, 0.55, 0.52), Vector3(0.36, 0.36, 0.1), mat(DARK, 0.3))
			_draw_box(at + Vector3(0.3, 0.55, 0.52), Vector3(0.36, 0.36, 0.1), mat(DARK, 0.3))
		1:
			_draw_box(at + Vector3(0, 0.3, 0), Vector3(0.7, 0.6, 2.0), m, Basis(Vector3.UP, 0.3))
			_draw_box(at + Vector3(0.3, 0.3, 1.1), Vector3(0.4, 0.4, 0.8), g, Basis(Vector3.UP, 0.3))
		2:
			_draw_box(at + Vector3(0, 0.35, 0), Vector3(1.8, 0.7, 0.7), m, Basis(Vector3.UP, -0.2))

# ---------- the parts store ----------

func _store() -> void:
	var o := mat(ORANGE, 0.5, 0.3)
	var steel := mat(STEEL, 0.5, 0.5)
	var i := 0
	for z: float in [40.0, 31.0, 22.0, 13.0, 4.0, -5.0, -14.0, -23.0]:
		var x := 20.5 if i % 2 == 0 else 29.0
		var long := 9.0
		_block(Vector3(x, 2.8, z), Vector3(long, 5.6, 1.5))
		for e: float in [-1.0, 0.0, 1.0]:
			_draw_box(Vector3(x + e * long * 0.49, 2.8, z), Vector3(0.16, 5.6, 1.5), o)
		for y: float in [0.2, 1.7, 3.2, 4.7]:
			_draw_box(Vector3(x, y, z), Vector3(long, 0.12, 1.5), steel)
			var bx := x - long * 0.42
			var k := i + int(y * 3.0)
			while bx < x + long * 0.42:
				if k % 4 != 3:
					var s := Vector3(0.9 + 0.3 * (k % 3), 0.6 + 0.2 * (k % 4), 1.1)
					_draw_box(Vector3(bx, y + 0.06 + s.y * 0.5, z), s, mat(Color(0.5, 0.43, 0.32), 0.85) if k % 2 == 0 else mat(Color(0.22, 0.34, 0.42), 0.8))
				bx += 1.45
				k += 1
		i += 1
	_crates(Vector3(32.0, 0, 36.0), 4)
	_crates(Vector3(17.0, 0, 8.6), 5)
	_crates(Vector3(33.0, 0, -9.0), 8)

func _breaker_wall() -> void:
	var g := mat(Color(0.24, 0.28, 0.3), 0.5, 0.5)
	_solid(Vector3(0, 3.2, -60.6), Vector3(13.0, 6.4, 2.6), g)
	_draw_box(Vector3(0, 6.6, -60.4), Vector3(13.4, 0.5, 3.0), mat(YELLOW, 0.6))
	for i in 7:
		_draw_box(Vector3(-4.8 + i * 1.6, 3.4, -59.2), Vector3(0.9, 3.8, 0.24), mat(DARK, 0.5, 0.4))
		_draw_box(Vector3(-4.8 + i * 1.6, 2.4 if i != 3 else 4.6, -58.95), Vector3(0.3, 0.7, 0.3), mat(ORANGE, 0.4))
	_board(Vector3(0, 5.9, -59.24), "MAIN LIGHTING. DO NOT USE.", 0.0, 60, YELLOW)
	for s: float in [-1.0, 1.0]:
		var f := WarFrame.new()
		f.number = 0
		f.position = Vector3(s * 13.0, 0.0, -57.0)
		f.fence = LOCK_Z - 1.0
		add_child(f)
		marchers.append(f)
		_block(Vector3(s * 13.0, 3.0, -57.2), Vector3(5.4, 6.0, 2.4))

func _roof() -> void:
	var steel := mat(STEEL, 0.6, 0.5)
	for z in ROWS:
		_draw_box(Vector3(0, HIGH - 0.6, z), Vector3(HALF.x * 2.0, 0.5, 0.5), steel)
		_draw_box(Vector3(0, HIGH - 1.8, z), Vector3(HALF.x * 2.0, 0.3, 0.4), steel)
		for k in 18:
			_draw_box(Vector3(-HALF.x + 2.0 + k * 4.0, HIGH - 1.2, z), Vector3(0.2, 1.7, 0.2), steel, Basis(Vector3.BACK, 0.7 if k % 2 == 0 else -0.7))
		for x: float in [0.0, -24.0, 24.0]:
			_draw_box(Vector3(x, HIGH - 2.2, z), Vector3(3.2, 0.3, 1.2), mat(DARK, 0.6))
			_draw_box(Vector3(x, HIGH - 2.38, z), Vector3(2.9, 0.06, 1.0), mat(Color(0.94, 0.98, 1.0), 0.5, 0.0, 4.0))
			var l := SpotLight3D.new()
			l.position = Vector3(x, HIGH - 2.5, z)
			l.rotation.x = -PI * 0.5
			l.spot_angle = 66.0
			l.spot_range = 27.0
			l.spot_attenuation = 0.7
			l.light_color = Color(0.93, 0.97, 1.0)
			l.light_energy = 9.0 if x == 0.0 else 7.0
			l.shadow_enabled = x == 0.0 and int(absf(z)) % 24 == 20
			l.light_volumetric_fog_energy = 0.5
			add_child(l)
			_lamps.append(l)
	for z: float in [-26.0, 10.0, 34.0]:
		for x: float in [-30.0, 30.0]:
			_draw_box(Vector3(x, HIGH - 4.0, z), Vector3(0.9, 0.9, 30.0), mat(WHITE, 0.5, 0.4))

# ---------- one line each, when it matters ----------

func _teach(key: String) -> void:
	GameState.teach_once(key, GameState.MECHANIC_HINTS[key])

func _physics_process(delta: float) -> void:
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.5
	for p in GameState.players():
		var z: float = (p as Node3D).global_position.z
		if echo.dark and z < LOCK_Z - 1.0:
			_teach("echo_ping")

func _on_slam(p: StampPress) -> void:
	for q in GameState.players():
		if echo.dark and (q as Node3D).global_position.distance_to(p.global_position) < 20.0:
			_teach("echo_press")

# ---------- the end ----------

func _on_tasks() -> void:
	if lit:
		return
	for t in GameState.level_tasks:
		if String(t.get("id", "")) == echo.loud_task and t.get("done", false):
			lit = true
			echo.lights_on()
			if _shots == 0:
				GameState.unheard.emit()

func _wake_all() -> void:
	GameState.skirmish_event.emit("WAR-FRAMES ONLINE", "The columns have eyes. Run.")
	AudioBus.play_synth_ui("eas_alert", -8.0, 0.8)
	var tw := create_tween()
	for i in frames.size():
		tw.tween_callback(frames[i].wake)
		if i % 2 == 1:
			tw.tween_interval(WAKE_GAP)
	var go := create_tween()
	go.tween_interval(1.0)
	go.tween_callback(func() -> void:
		for m in marchers:
			m.march(LOCK_Z - 5.0, MARCH_PACE, signf(m.position.x) * LANE_X))
	_teach("war_frame")
	awake.emit()
