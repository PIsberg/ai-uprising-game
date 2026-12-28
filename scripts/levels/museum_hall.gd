class_name MuseumHall
# @lat: [[levels-act-5#The Hall of Solved Games]]
extends BoxSet
## The Hall of Solved Games (def key `museum`): a museum of every game a machine has taken
## from us, switched back on. From the south, in a line: the lobby, the board room where
## DeepBlue plays, a gallery, the arcade where Breakout runs, another gallery, the hall
## where AlphaGo sits, and the last room, with a plinth that is still empty. Built in code instead of the def's walls. Winning a game completes its task and opens the way on.
## tests/museum_level_probe plays it, tests/museum_shot (windowed) films it.

const LOBBY := Vector2(127.0, 105.0)     ## its south and its north wall
const BOARD := Vector2(101.0, 39.0)
const GALLERY := Vector2(35.0, 21.0)
const ARCADE := Vector2(17.0, -37.0)     ## Breakout.SOUTH and NORTH from its middle
const GALLERY2 := Vector2(-41.0, -53.0)
const GO := Vector2(-57.0, -105.0)
const LAST := Vector2(-109.0, -127.0)
const LOBBY_HALF := 11.0
const BOARD_HALF := 31.0
const GALLERY_HALF := 11.0
const ARCADE_HALF := 20.0
const GO_HALF := 25.0
const LAST_HALF := 11.0
const LOBBY_H := 7.0
const BOARD_H := 15.0
const GALLERY_H := 8.0
const ARCADE_H := 14.0
const GO_H := 13.0
const LAST_H := 8.0
const WAY := 3.0                         ## half a doorway
const WAY_H := 5.0

const LIME := Color(0.74, 0.69, 0.6)
const PANEL := Color(0.09, 0.13, 0.12)
const BRASS := Color(0.78, 0.55, 0.22)
const VELVET := Color(0.34, 0.02, 0.04)
const WALNUT := Color(0.2, 0.11, 0.06)
const IVORY := Color(0.86, 0.83, 0.76)
const SKY := Color(0.72, 0.84, 1.0)
const KAYA := Color(0.62, 0.42, 0.2)
const PAPER := Color(1.0, 0.87, 0.66)
const CEDAR := Color(0.1, 0.055, 0.03)
const TATAMI := Color(0.42, 0.42, 0.24)
const NIGHT := Color(0.018, 0.02, 0.034)

var chess: DeepBlue
var breakout: Breakout
var go: AlphaGo
var gates: Array[Gate] = []
var _sheet: Label3D
var _lines: Array[String] = []

func build(_b: LevelBuilder, region: Node3D, _def: Dictionary) -> void:
	add_to_group("museum_hall")
	nav = region
	for m: Material in [_wall_mat(), mat(PANEL, 0.4), mat(LIME.darkened(0.12), 0.9), mat(SKY, 0.5, 0.0, 1.1)]:
		_no_shadow[m] = true
	_shell()
	_lobby()
	_board_room()
	_gallery()
	_arcade()
	_gallery2()
	_go_hall()
	_last_room()
	_flush()

static func _wall_mat() -> StandardMaterial3D:
	return mat(LIME, 0.85)

# ---------- the building ----------

func _shell() -> void:
	_block(Vector3(0, -0.5, 0), Vector3(BOARD_HALF * 2.0 + 4.0, 1.0, 260.0))
	var stone := ShaderMaterial.new()
	stone.shader = preload("res://shaders/museum_floor.gdshader")
	for r: Array in [[LOBBY, LOBBY_HALF], [BOARD, BOARD_HALF], [GALLERY, GALLERY_HALF], [GALLERY2, GALLERY_HALF], [LAST, LAST_HALF]]:
		var z: Vector2 = r[0]
		_draw_box(Vector3(0, -0.05, (z.x + z.y) * 0.5), Vector3(float(r[1]) * 2.0, 0.1, z.x - z.y), stone)
	for z: Vector2 in [Vector2(BOARD.x, LOBBY.y), Vector2(GALLERY.x, BOARD.y), Vector2(ARCADE.x, GALLERY.y), Vector2(GALLERY2.x, ARCADE.y), Vector2(GO.x, GALLERY2.y), Vector2(LAST.x, GO.y)]:
		_draw_box(Vector3(0, -0.05, (z.x + z.y) * 0.5), Vector3(WAY * 2.0, 0.1, z.y - z.x), stone)
	_room(LOBBY, LOBBY_HALF, LOBBY_H)
	_room(BOARD, BOARD_HALF, BOARD_H)
	_room(GALLERY, GALLERY_HALF, GALLERY_H)
	_room(GALLERY2, GALLERY_HALF, GALLERY_H)
	_room(LAST, LAST_HALF, LAST_H)
	_end(LOBBY.x + 0.4, LOBBY_HALF, LOBBY_H)
	_cross(BOARD.x, LOBBY.y, BOARD_HALF, BOARD_H)
	_cross(GALLERY.x, BOARD.y, BOARD_HALF, BOARD_H)
	_cross(ARCADE.x, GALLERY.y, ARCADE_HALF, ARCADE_H)
	_cross(GALLERY2.x, ARCADE.y, ARCADE_HALF, ARCADE_H)
	_cross(GO.x, GALLERY2.y, GO_HALF, GO_H)
	_cross(LAST.x, GO.y, GO_HALF, GO_H)
	_end(LAST.y - 0.4, LAST_HALF, LAST_H)

## Two long walls, panelled to the height of a door, and a roof with glass in it.
func _room(z: Vector2, half: float, h: float) -> void:
	var mid := (z.x + z.y) * 0.5
	var long := z.x - z.y
	for s: float in [-1.0, 1.0]:
		_face(Vector3(s * (half + 0.4), h * 0.5, mid), Vector3(0.8, h, long))
	_block(Vector3(0, h + 0.3, mid), Vector3(half * 2.0 + 1.6, 0.6, long))
	# Coffers: a beam every 6 m, glass between them.
	var n := maxi(1, roundi(long / 6.0))
	var step := long / n
	var roof := mat(LIME.darkened(0.12), 0.9)
	for i in n + 1:
		_draw_box(Vector3(0, h - 0.1, z.y + i * step), Vector3(half * 2.0, 1.0, 0.7), roof)
	for x: float in [-1.0, 1.0]:
		_draw_box(Vector3(x * half * 0.8, h + 0.05, mid), Vector3(half * 0.4, 0.7, long), roof)
	for i in n:
		_draw_box(Vector3(0, h + 0.35, z.y + (i + 0.5) * step), Vector3(half * 1.2, 0.1, step - 0.7), mat(SKY, 0.5, 0.0, 1.1))
	for s: float in [-1.0, 1.0]:
		_draw_box(Vector3(s * (half - 0.12), h - 0.75, mid), Vector3(0.3, 0.3, long), mat(BRASS, 0.35, 0.8))

## A wall: limestone over dark panelling, with a brass rail between them.
func _face(at: Vector3, size: Vector3) -> void:
	_solid(at, size, _wall_mat())
	var foot := at.y - size.y * 0.5
	if foot > 0.1:
		return
	_draw_box(Vector3(at.x, 0.9, at.z), Vector3(size.x + 0.1, 1.8, size.z + 0.1), mat(PANEL, 0.4))
	_draw_box(Vector3(at.x, 1.84, at.z), Vector3(size.x + 0.18, 0.08, size.z + 0.18), mat(BRASS, 0.35, 0.8))
	_draw_box(Vector3(at.x, 0.12, at.z), Vector3(size.x + 0.2, 0.24, size.z + 0.2), mat(WALNUT, 0.5))

func _end(z: float, half: float, h: float) -> void:
	_face(Vector3(0, h * 0.5, z), Vector3(half * 2.0 + 1.6, h, 0.8))

## The thick wall between two rooms, with a way through it and a gate in the way.
func _cross(z0: float, z1: float, half: float, h: float) -> void:
	var mid := (z0 + z1) * 0.5
	var deep := z1 - z0
	var w := half + 0.8 - WAY
	for s: float in [-1.0, 1.0]:
		_face(Vector3(s * (WAY + w * 0.5), h * 0.5, mid), Vector3(w, h, deep))
	_solid(Vector3(0, (h + WAY_H) * 0.5, mid), Vector3(WAY * 2.0, h - WAY_H, deep), _wall_mat())
	for z: float in [z0 - 0.08, z1 + 0.08]:
		for s: float in [-1.0, 1.0]:
			_draw_box(Vector3(s * (WAY + 0.3), WAY_H * 0.5, z), Vector3(0.6, WAY_H, 0.3), mat(WALNUT, 0.4))
			_draw_box(Vector3(s * (WAY + 0.04), WAY_H * 0.5, z), Vector3(0.08, WAY_H, 0.36), mat(BRASS, 0.35, 0.8))
		_draw_box(Vector3(0, WAY_H + 0.35, z), Vector3(WAY * 2.0 + 1.6, 0.7, 0.4), mat(WALNUT, 0.4))
	var g := Gate.new()
	g.name = "MuseumGate%d" % (gates.size() + 1)
	g.position = Vector3(0, 0, mid)
	add_child(g)
	gates.append(g)

func _lamp(at: Vector3, energy: float, reach: float, c: Color = Color(1.0, 0.86, 0.66)) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = c
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 0.9
	l.shadow_enabled = false
	add_child(l)

func _sign(text: String, at: Vector3, yaw: float, px: float, c: Color = BRASS, wide := 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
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

## A column, turned on the lathe the pieces come from.
func _columns(at: Array[Vector3], h: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	ChessPiece._lathe(st, [Vector2(0.95, 0), Vector2(0.95, 0.3), Vector2(0.86, 0.36), Vector2(0.9, 0.6), Vector2(0.7, 0.74), Vector2(0.72, h * 0.4), Vector2(0.62, h - 1.3), Vector2(0.74, h - 1.2), Vector2(0.66, h - 1.05), Vector2(1.0, h - 0.6), Vector2(1.0, h)])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = st.commit()
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, Transform3D(Basis(), at[i]))
		_round(at[i] + Vector3(0, h * 0.5, 0), 0.85, h)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat(IVORY, 0.45)
	add_child(mi)

func _round(at: Vector3, r: float, h: float, turn: Basis = Basis.IDENTITY) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new()
	c.radius = r
	c.height = h
	cs.shape = c
	body.add_child(cs)
	body.transform = Transform3D(turn, at)
	nav.add_child(body)

func _shape(m: Mesh, at: Transform3D, look: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.transform = at
	mi.material_override = look
	add_child(mi)
	return mi

# ---------- what stands in it ----------

## A thing under glass, 1.8 m square, with its name on brass.
func _case(at: Vector3, yaw: float, title: String, text: String) -> Basis:
	var turn := Basis(Vector3.UP, yaw)
	_solid(at + Vector3(0, 0.45, 0), Vector3(1.8, 0.9, 1.8), mat(WALNUT, 0.4), turn)
	_block(at + Vector3(0, 1.8, 0), Vector3(1.7, 1.8, 1.7), turn)
	_draw_box(at + Vector3(0, 0.92, 0), Vector3(1.9, 0.06, 1.9), mat(BRASS, 0.35, 0.8), turn)
	_draw_box(at + Vector3(0, 0.955, 0), Vector3(1.66, 0.02, 1.66), mat(VELVET, 0.95), turn)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.7, 0.9, 1.0, 0.09)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.03
	glass.metallic_specular = 0.9
	var pane := BoxMesh.new()
	pane.size = Vector3(1.7, 1.75, 1.7)
	var mi := _shape(pane, Transform3D(turn, at + Vector3(0, 1.83, 0)), glass)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			_draw_box(at + turn * Vector3(x * 0.85, 1.83, z * 0.85), Vector3(0.04, 1.8, 0.04), mat(BRASS, 0.35, 0.8), turn)
	_draw_box(at + Vector3(0, 2.72, 0), Vector3(1.78, 0.05, 1.78), mat(BRASS, 0.35, 0.8), turn)
	_plaque(at + turn * Vector3(0, 0.5, 0.92), yaw, title, text)
	return turn

func _plaque(at: Vector3, yaw: float, title: String, text: String) -> void:
	var turn := Basis(Vector3.UP, yaw)
	_draw_box(at, Vector3(1.5, 0.62, 0.03), mat(BRASS.darkened(0.25), 0.4, 0.7), turn)
	_sign(tr(title), at + turn * Vector3(0, 0.2, 0.025), yaw, 0.00125, Color(0.05, 0.03, 0.01))
	_sign(tr(text), at + turn * Vector3(0, -0.08, 0.025), yaw, 0.0009, Color(0.08, 0.05, 0.02), 1.4)

func _lobby() -> void:
	for z: float in [122.0, 110.0]:
		_lamp(Vector3(0, 5.6, z), 2.2, 15.0)
	# The desk, and what is over the way in.
	_solid(Vector3(-6.6, 0.55, 117.0), Vector3(2.0, 1.1, 6.0), mat(WALNUT, 0.4))
	_draw_box(Vector3(-6.6, 1.13, 117.0), Vector3(2.2, 0.07, 6.2), mat(BRASS, 0.35, 0.8))
	_draw_box(Vector3(-6.4, 1.45, 118.4), Vector3(0.5, 0.5, 0.7), mat(DARK, 0.5))
	_sign(tr("HALL OF SOLVED GAMES"), Vector3(0, 6.05, LOBBY.y + 0.12), 0.0, 0.0078)
	_sign(tr("ADMISSION: ONE GAME"), Vector3(-5.35, 0.62, 117.0), PI * 0.5, 0.0024)
	# The Turk: a cabinet, a board on it, and somebody in a turban behind it.
	var t := _case(Vector3(5.6, 0, 119.0), -PI * 0.5, "THE TURK, 1770", "It beat Napoleon at chess. There was a man inside.")
	var at := Vector3(5.6, 0.96, 119.0)
	_draw_box(at + t * Vector3(0, 0.3, 0.2), Vector3(1.1, 0.6, 0.6), mat(WALNUT.lightened(0.1), 0.4), t)
	for x: float in [-0.27, 0.27]:
		_draw_box(at + t * Vector3(x, 0.3, 0.51), Vector3(0.48, 0.48, 0.02), mat(WALNUT.lightened(0.25), 0.4), t)
	for f in 8:
		for r in 8:
			_draw_box(at + t * Vector3((f - 3.5) * 0.06, 0.61, 0.2 + (r - 3.5) * 0.06), Vector3(0.06, 0.02, 0.06), mat(IVORY, 0.4) if (f + r) % 2 else mat(DARK, 0.4), t)
	var fig := WorldModel.put("person", mat(VELVET.lightened(0.1), 0.8))
	fig.transform = Transform3D(t.rotated(Vector3.UP, PI).scaled(Vector3.ONE * 0.78), at + t * Vector3(0, 0.02, -0.42))
	add_child(fig)
	var turban := SphereMesh.new()
	turban.radius = 0.17
	turban.height = 0.24
	_shape(turban, Transform3D(t, at + t * Vector3(0, 1.36, -0.42)), mat(IVORY, 0.9))
	# Backgammon, and draughts.
	t = _case(Vector3(5.6, 0, 111.5), -PI * 0.5, "TD-GAMMON, 1992", "It learned by playing itself, a million times over. Nobody showed it how.")
	at = Vector3(5.6, 0.97, 111.5)
	_draw_box(at + Vector3(0, 0.04, 0), Vector3(1.4, 0.08, 1.1), mat(WALNUT.lightened(0.12), 0.4), t)
	for i in 12:
		var x := (i - 5.5) * 0.1 + (0.05 if i > 5 else -0.05)
		for s: float in [-1.0, 1.0]:
			_draw_box(at + t * Vector3(x, 0.085, s * 0.27), Vector3(0.05, 0.01, 0.4), mat(VELVET.lightened(0.2), 0.7) if i % 2 else mat(IVORY, 0.7), t)
	for i in 14:
		_disc(at + t * Vector3(((i * 5) % 12 - 5.5) * 0.1, 0.11 + 0.03 * (i % 3), (0.42 if i % 2 else -0.42)), 0.045, mat(IVORY, 0.3) if i % 3 else mat(DARK, 0.3))
	for x: float in [-0.08, 0.1]:
		_draw_box(at + t * Vector3(x, 0.13, 0.05), Vector3(0.08, 0.08, 0.08), mat(IVORY, 0.3), t.rotated(Vector3.UP, x * 6.0))
	t = _case(Vector3(-6.4, 0, 109.0), PI * 0.5, "CHINOOK, 1994", "Champion of draughts. Later it proved that perfect play is always a draw.")
	at = Vector3(-6.4, 0.97, 109.0)
	for f in 8:
		for r in 8:
			var p := at + t * Vector3((f - 3.5) * 0.16, 0.02, (r - 3.5) * 0.16)
			_draw_box(p, Vector3(0.16, 0.04, 0.16), mat(DARK, 0.4) if (f + r) % 2 else mat(IVORY, 0.4), t)
			if (f + r) % 2 and (r < 2 or r > 5):
				_disc(p + Vector3(0, 0.04, 0), 0.06, mat(VELVET.lightened(0.3), 0.3) if r < 2 else mat(IVORY, 0.3))
	# Velvet rope to the gate.
	for s: float in [-1.0, 1.0]:
		for i in 4:
			var post := Vector3(s * 3.4, 0, 124.0 - i * 4.0)
			_draw_box(post + Vector3(0, 0.5, 0), Vector3(0.07, 1.0, 0.07), mat(BRASS, 0.3, 0.85))
			_draw_box(post + Vector3(0, 0.03, 0), Vector3(0.36, 0.06, 0.36), mat(BRASS, 0.3, 0.85))
			if i < 3:
				_draw_box(post + Vector3(0, 0.82, -1.0), Vector3(0.05, 0.06, 2.05), mat(VELVET, 0.9), Basis(Vector3.RIGHT, -0.13))
				_draw_box(post + Vector3(0, 0.82, -3.0), Vector3(0.05, 0.06, 2.05), mat(VELVET, 0.9), Basis(Vector3.RIGHT, 0.13))
	gates[0].open = true

func _disc(at: Vector3, r: float, look: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = 0.03
	c.radial_segments = 14
	c.rings = 1
	_shape(c, Transform3D(Basis(), at), look)

func _board_room() -> void:
	var mid := (BOARD.x + BOARD.y) * 0.5
	chess = DeepBlue.new()
	chess.name = "DeepBlue"
	chess.position = Vector3(0, 0, mid)
	add_child(chess)
	chess.wrote.connect(_on_wrote)
	chess.beaten.connect(_on_beaten)
	var at: Array[Vector3] = []
	for s: float in [-1.0, 1.0]:
		for i in 6:
			at.append(Vector3(s * 27.0, 0, BOARD.y + 5.5 + i * 10.2))
	_columns(at, BOARD_H - 0.4)
	for z: float in [90.0, 70.0, 50.0]:
		for x: float in [-20.0, 20.0]:
			_lamp(Vector3(x, 9.0, z), 2.6, 21.0)
	# Banners with the year, between the columns.
	for s: float in [-1.0, 1.0]:
		for z: float in [49.6, 69.9, 90.3]:
			_draw_box(Vector3(s * 30.85, 8.6, z), Vector3(0.08, 8.0, 3.4), mat(VELVET, 0.95))
			_draw_box(Vector3(s * 30.75, 12.7, z), Vector3(0.14, 0.14, 3.8), mat(BRASS, 0.3, 0.85))
			_draw_box(Vector3(s * 30.8, 4.72, z), Vector3(0.1, 0.24, 3.4), mat(BRASS, 0.3, 0.85))
			_sign("1997", Vector3(s * 30.78, 9.6, z), -s * PI * 0.5, 0.012)
	# Everybody who sat here before you.
	var white := mat(IVORY, 0.35)
	# (they lie between the columns: there is a way round the board).
	for m: Array in [[ChessPiece.K.KING, Vector3(-27.3, 0, 87.7), 0.12], [ChessPiece.K.KNIGHT, Vector3(27.2, 0, 77.6), 0.25], [ChessPiece.K.BISHOP, Vector3(27.5, 0, 67.6), -0.2],
			[ChessPiece.K.ROOK, Vector3(-27.0, 0, 57.0), -0.25], [ChessPiece.K.PAWN, Vector3(-26.6, 0, 70.4), 0.6], [ChessPiece.K.PAWN, Vector3(27.6, 0, 61.6), 2.7]]:
		_fallen(m[0], m[1], m[2], white)
	# The sheet its moves are written on.
	_draw_box(Vector3(0, 10.0, BOARD.y + 0.3), Vector3(17.0, 6.6, 0.4), mat(WALNUT, 0.4))
	_draw_box(Vector3(0, 10.0, BOARD.y + 0.5), Vector3(16.4, 6.0, 0.1), mat(Color(0.01, 0.02, 0.05), 0.25))
	_sign("DEEP BLUE", Vector3(-3.6, 12.1, BOARD.y + 0.58), 0.0, 0.011, Color(0.35, 0.65, 1.0))
	_sign(tr("200,000,000 POSITIONS A SECOND"), Vector3(-3.6, 10.9, BOARD.y + 0.58), 0.0, 0.0048, Color(0.35, 0.65, 1.0))
	_sign(tr("AND STILL ONE MOVE AT A TIME"), Vector3(-3.6, 8.2, BOARD.y + 0.58), 0.0, 0.0048, Color(0.3, 0.45, 0.7))
	_sheet = _sign("", Vector3(5.0, 9.95, BOARD.y + 0.58), 0.0, 0.0062, Color(0.75, 0.88, 1.0))
	_write(tr("WHITE TO MOVE"))

func _fallen(kind: int, at: Vector3, yaw: float, look: Material) -> void:
	var lies: float = ChessPiece.WIDE[kind]
	var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI * 0.5 - 0.06)
	var m := ChessPiece.mesh_of(kind)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.transform = Transform3D(turn, at + Vector3(0, lies * 0.8, 0))
	mi.set_surface_override_material(0, look)
	mi.set_surface_override_material(1, look)
	add_child(mi)
	var tall: float = ChessPiece.TALL[kind]
	_round(at + Vector3(0, lies * 0.7, 0) + turn * Vector3(0, tall * 0.5, 0), lies * 0.7, tall, turn)

func _write(line: String) -> void:
	_lines.append(line)
	while _lines.size() > 7:
		_lines.pop_front()
	_sheet.text = "\n".join(_lines)

func _on_wrote(line: String) -> void:
	if line == "#" and not _lines.is_empty():
		_lines[-1] += "#"
		_sheet.text = "\n".join(_lines)
		return
	_write(line)

func _on_beaten(_mate: bool) -> void:
	GameState.complete_task("chess")
	gates[1].open = true
	gates[2].open = true
	GameState.skirmish_event.emit("DEEP BLUE RESIGNS", "The next room is open.")

## Between two games: the quiz, and Othello.
func _gallery() -> void:
	_lamp(Vector3(0, 6.4, 28.0), 2.0, 14.0)
	var t := _case(Vector3(-6.6, 0, 28.0), PI * 0.5, "WATSON, 2011", "It won the quiz. Asked for an American city, it said Toronto.")
	var at := Vector3(-6.6, 0.97, 28.0)
	for i in 3: # two of us, and a globe between them
		var x := (i - 1) * 0.52
		_draw_box(at + t * Vector3(x, 0.26, 0.1), Vector3(0.42, 0.52, 0.34), mat(Color(0.1, 0.2, 0.55), 0.4), t)
		_draw_box(at + t * Vector3(x, 0.3, 0.28), Vector3(0.34, 0.16, 0.02), mat(Color(0.3, 0.6, 1.0), 0.4, 0.0, 1.2 if i == 1 else 0.25), t)
		if i != 1:
			var who := WorldModel.put("person", mat(LIME.darkened(0.3), 0.8))
			who.transform = Transform3D(t.rotated(Vector3.UP, PI).scaled(Vector3.ONE * 0.6), at + t * Vector3(x, 0.02, -0.35))
			add_child(who)
	var globe := SphereMesh.new()
	globe.radius = 0.21
	globe.height = 0.42
	_shape(globe, Transform3D(t, at + t * Vector3(0, 0.82, -0.1)), mat(Color(0.25, 0.55, 1.0), 0.3, 0.0, 1.4))
	t = _case(Vector3(6.6, 0, 28.0), -PI * 0.5, "LOGISTELLO, 1997", "Six games of Othello against the champion of the world. It won six.")
	at = Vector3(6.6, 0.97, 28.0)
	_draw_box(at + Vector3(0, 0.03, 0), Vector3(1.36, 0.06, 1.36), mat(Color(0.03, 0.22, 0.1), 0.7), t)
	for i in 9:
		_draw_box(at + t * Vector3((i - 4) * 0.16, 0.062, 0), Vector3(0.008, 0.004, 1.28), mat(DARK, 0.6), t)
		_draw_box(at + t * Vector3(0, 0.062, (i - 4) * 0.16), Vector3(1.28, 0.004, 0.008), mat(DARK, 0.6), t)
	for f in 8:
		for r in 8:
			if (f * 5 + r * 3) % 7 != 0:
				_disc(at + t * Vector3((f - 3.5) * 0.16, 0.08, (r - 3.5) * 0.16), 0.062, mat(DARK, 0.3) if (f * r + f) % 5 else mat(IVORY, 0.3))
	_sign("2013", Vector3(0, 6.35, GALLERY.y + 0.12), 0.0, 0.011, Color(0.3, 0.6, 1.0))

## Nothing in it is stone: it is the inside of a cabinet.
const SPRITES := [
	["..#..#..", ".######.", "##.##.##", "########", "#.####.#", "..#..#.."],
	["...##...", "..####..", ".#.##.#.", ".######.", "..#..#..", ".#.##.#."],
	["#......#", ".#.##.#.", ".######.", ".#.##.#.", ".######.", "#.#..#.#"],
]

func _arcade() -> void:
	var mid := (ARCADE.x + ARCADE.y) * 0.5
	var long := ARCADE.x - ARCADE.y
	var dark := mat(NIGHT, 0.35)
	_draw_box(Vector3(0, -0.05, mid), Vector3(ARCADE_HALF * 2.0, 0.1, long), mat(NIGHT, 0.22))
	for i in 11:
		_draw_box(Vector3((i - 5) * 4.0, 0.004, mid), Vector3(0.05, 0.008, long), mat(Color(0.06, 0.14, 0.42), 0.5, 0.0, 0.5))
	for i in 14:
		_draw_box(Vector3(0, 0.004, ARCADE.y + 1.0 + i * 4.0), Vector3(ARCADE_HALF * 2.0, 0.008, 0.05), mat(Color(0.06, 0.14, 0.42), 0.5, 0.0, 0.5))
	for s: float in [-1.0, 1.0]:
		_solid(Vector3(s * (ARCADE_HALF + 0.4), ARCADE_H * 0.5, mid), Vector3(0.8, ARCADE_H, long), dark)
		for y: float in [0.3, ARCADE_H - 0.6]:
			_draw_box(Vector3(s * (ARCADE_HALF - 0.05), y, mid), Vector3(0.1, 0.12, long), mat(Color(0.2, 0.5, 1.0), 0.5, 0.0, 2.2))
		for k in 5: # little machines on the walls, in lights
			var art: Array = SPRITES[(k + int(s > 0.0)) % 3]
			var c: Color = [Color(0.2, 0.9, 0.5), Color(0.95, 0.35, 0.6), Color(0.95, 0.75, 0.2)][(k + int(s > 0.0) * 2) % 3]
			for r in art.size():
				for f in 8:
					if art[r][f] == "#":
						_draw_box(Vector3(s * (ARCADE_HALF - 0.04), 9.4 - r * 0.6, ARCADE.x - 7.0 - k * 10.0 + (f - 3.5) * 0.6), Vector3(0.08, 0.54, 0.54), mat(c, 0.5, 0.0, 0.7))
	_solid(Vector3(0, ARCADE_H + 0.3, mid), Vector3(ARCADE_HALF * 2.0 + 1.6, 0.6, long), dark)
	# Its two ends: black on the way in, and a wall of light behind the bricks.
	for e: Array in [[ARCADE.x - 0.03, dark, ARCADE_H], [ARCADE.y + 0.03, dark, ARCADE_H], [ARCADE.y + 0.07, mat(Color(0.55, 0.75, 1.0), 0.5, 0.0, 0.8), WAY_H]]:
		for s: float in [-1.0, 1.0]:
			var w := ARCADE_HALF - WAY - 0.62
			_draw_box(Vector3(s * (WAY + 0.62 + w * 0.5), float(e[2]) * 0.5, e[0]), Vector3(w, e[2], 0.06), e[1])
		if e[2] > WAY_H:
			_draw_box(Vector3(0, (float(e[2]) + WAY_H + 0.72) * 0.5, e[0]), Vector3((WAY + 0.62) * 2.0, float(e[2]) - WAY_H - 0.72, 0.06), e[1])
	for z: float in [8.0, -6.0]:
		for x: float in [-13.0, 13.0]:
			_lamp(Vector3(x, 9.0, z), 1.1, 17.0, Color(0.45, 0.62, 1.0))
	_lamp(Vector3(0, 7.0, ARCADE.y + 9.0), 1.6, 20.0, Color(1.0, 0.7, 0.45))
	_sign(tr("DQN, 2013"), Vector3(0, 9.6, ARCADE.x - 0.1), PI, 0.016, Color(0.3, 0.6, 1.0))
	_sign(tr("It was shown the picture and the score, and told nothing else."), Vector3(0, 8.0, ARCADE.x - 0.1), PI, 0.0056, Color(0.5, 0.65, 0.9))
	breakout = Breakout.new()
	breakout.name = "Breakout"
	breakout.position = Vector3(0, 0, mid)
	add_child(breakout)
	breakout.beaten.connect(_on_breakout)

func _on_breakout() -> void:
	GameState.complete_task("breakout")
	gates[3].open = true
	gates[4].open = true
	GameState.skirmish_event.emit("GAME OVER", "It would like another million games. The next room is open.")

## Between the arcade and the board: one that said it was a boy, and one that cannot lose.
func _gallery2() -> void:
	var mid := (GALLERY2.x + GALLERY2.y) * 0.5
	_lamp(Vector3(0, 6.4, mid), 2.0, 13.0)
	var t := _case(Vector3(-6.6, 0, mid), PI * 0.5, "GOOSTMAN, 2014", "It told the judges it was a boy of thirteen. A third of them believed it.")
	var at := Vector3(-6.6, 0.97, mid)
	_draw_box(at + t * Vector3(0, 0.38, 0.05), Vector3(0.9, 0.7, 0.5), mat(LIME.darkened(0.15), 0.6), t)
	_draw_box(at + t * Vector3(0, 0.42, 0.31), Vector3(0.72, 0.5, 0.02), mat(Color(0.02, 0.06, 0.04), 0.3), t)
	_sign("> hi im 13", at + t * Vector3(0, 0.45, 0.325), PI * 0.5, 0.0011, Color(0.4, 1.0, 0.6))
	_draw_box(at + t * Vector3(0, 0.03, 0.55), Vector3(0.8, 0.05, 0.26), mat(LIME.darkened(0.3), 0.7), t)
	t = _case(Vector3(6.6, 0, mid), -PI * 0.5, "CEPHEUS, 2015", "It has solved a game of poker. In the long run nobody beats it. It is no fun.")
	at = Vector3(6.6, 0.97, mid)
	for k in 5:
		var lean := t * Basis(Vector3.UP, (k - 2) * -0.16)
		_draw_box(at + t * Vector3((k - 2) * 0.2, 0.36 - absf(k - 2) * 0.02, 0.1), Vector3(0.3, 0.44, 0.012), mat(IVORY, 0.4), lean)
		_draw_box(at + t * Vector3((k - 2) * 0.2, 0.38, 0.1) + lean * Vector3(0, 0, 0.009), Vector3(0.1, 0.1, 0.004), mat(VELVET.lightened(0.25), 0.4) if k % 2 else mat(DARK, 0.4), lean * Basis(Vector3.BACK, PI * 0.25))
	for k in 9:
		_disc(at + t * Vector3(0.5 - 0.13 * (k % 3), 0.03 + 0.03 * (k / 3), 0.55), 0.055, mat(VELVET.lightened(0.2), 0.4) if k % 2 else mat(BRASS, 0.4))
	_sign("2016", Vector3(0, 6.35, GALLERY2.y + 0.12), 0.0, 0.011, IVORY.lightened(0.1))

## Wood, straw and paper, and a board of 40 m to walk on.
func _go_hall() -> void:
	var mid := (GO.x + GO.y) * 0.5
	var long := GO.x - GO.y
	var wood := mat(CEDAR, 0.45)
	var paper := mat(PAPER, 0.9, 0.0, 0.55)
	_draw_box(Vector3(0, -0.055, mid), Vector3(GO_HALF * 2.0, 0.11, long), mat(TATAMI, 0.95))
	_draw_box(Vector3(0, -0.05, mid), Vector3(40.4, 0.104, 40.4), mat(KAYA, 0.38))
	for s: float in [-1.0, 1.0]:
		_solid(Vector3(s * (GO_HALF + 0.4), GO_H * 0.5, mid), Vector3(0.8, GO_H, long), wood)
		_draw_box(Vector3(s * (GO_HALF - 0.03), 5.4, mid), Vector3(0.06, 7.4, long), paper)
		for i in 25: # the frames of the screens
			_draw_box(Vector3(s * (GO_HALF - 0.1), 5.4, GO.y + i * 2.0), Vector3(0.12, 7.4, 0.26 if i % 4 == 0 else 0.08), wood)
		for k in 7:
			_draw_box(Vector3(s * (GO_HALF - 0.1), 1.7 + k * 1.235, mid), Vector3(0.12, 0.08, long), wood)
		_draw_box(Vector3(s * (GO_HALF - 0.12), 0.85, mid), Vector3(0.26, 1.7, long), wood)
		# The bowls: yours on this side, its on that.
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		ChessPiece._lathe(st, [Vector2(0.9, 0), Vector2(1.7, 0.5), Vector2(1.95, 1.2), Vector2(1.7, 1.8), Vector2(1.45, 1.8), Vector2(1.5, 1.45), Vector2(0.0, 1.45)])
		var yours := s > 0.0
		var at := Vector3(23.0 * s, 0, mid + (22.0 if yours else -22.0))
		_shape(st.commit(), Transform3D(Basis(), at), mat(WALNUT.lightened(0.06), 0.35))
		_round(at + Vector3(0, 0.9, 0), 1.8, 1.8)
		for k in 7:
			var stone := SphereMesh.new()
			stone.radius = 0.42
			stone.height = 0.34
			_shape(stone, Transform3D(Basis(), at + Vector3(cos(k * 1.05), 0, sin(k * 1.05)) * (0.85 if k else 0.0) + Vector3(0, 1.6 + 0.1 * (k % 2), 0)), mat(Color(0.9, 0.88, 0.82), 0.22) if yours else mat(Color(0.035, 0.037, 0.045), 0.28))
	_solid(Vector3(0, GO_H + 0.3, mid), Vector3(GO_HALF * 2.0 + 1.6, 0.6, long), wood)
	for i in 7:
		_draw_box(Vector3(0, GO_H - 0.45, GO.y + 3.0 + i * 7.0), Vector3(GO_HALF * 2.0, 0.9, 0.6), wood)
	# The rails its hand runs on.
	for s: float in [-1.0, 1.0]:
		_draw_box(Vector3(s * 21.6, AlphaGo.RAIL + 1.5, mid), Vector3(0.4, 0.4, long), mat(STEEL, 0.35, 0.8))
	# The two ends.
	for e: Array in [[GO.x - 0.03, PI], [GO.y + 0.03, 0.0]]:
		for s: float in [-1.0, 1.0]:
			var w := GO_HALF - WAY - 0.62
			var x := s * (WAY + 0.62 + w * 0.5)
			_draw_box(Vector3(x, GO_H * 0.5, e[0]), Vector3(w, GO_H, 0.06), wood)
			_draw_box(Vector3(x, 5.4, e[0]), Vector3(w - 0.6, 7.2, 0.12), paper)
			for k in 11:
				_draw_box(Vector3(x + (k - 5) * (w - 0.6) * 0.1, 5.4, e[0]), Vector3(0.08, 7.2, 0.2), wood)
			for k in 7:
				_draw_box(Vector3(x, 1.8 + k * 1.2, e[0]), Vector3(w - 0.6, 0.08, 0.2), wood)
		_draw_box(Vector3(0, (GO_H + WAY_H + 0.72) * 0.5, e[0]), Vector3((WAY + 0.62) * 2.0, GO_H - WAY_H - 0.72, 0.06), mat(PAPER.darkened(0.12), 0.9, 0.0, 0.35))
	for z: float in [14.0, -14.0]:
		for x: float in [-14.0, 14.0]:
			_lamp(Vector3(x, 9.6, mid + z), 2.1, 21.0, Color(1.0, 0.83, 0.6))
	_sign("4 : 1", Vector3(0, 8.6, GO.x - 0.1), PI, 0.016, Color(0.14, 0.09, 0.05))
	go = AlphaGo.new()
	go.name = "AlphaGo"
	go.position = Vector3(0, 0, mid)
	add_child(go)
	go.beaten.connect(_on_go)

func _on_go() -> void:
	GameState.complete_task("go")
	gates[5].open = true
	GameState.skirmish_event.emit("ALPHAGO RESIGNS", "That makes it four to two. The last room is open.")

func _last_room() -> void:
	for z: float in [LAST.x - 5.0, LAST.y + 5.0]:
		_lamp(Vector3(0, 6.4, z), 1.8, 13.0)
	var z0 := LAST.x - 6.0
	_case(Vector3(-6.6, 0, z0), PI * 0.5, "ROCK, PAPER, SCISSORS", "Open problem.")
	for x: float in [-0.45, 0.0, 0.45]: # a fist, a hand, two fingers
		_draw_box(Vector3(-6.6, 1.35, z0 - x), Vector3(0.16, 0.7, 0.16), mat(STEEL, 0.3, 0.8))
		_draw_box(Vector3(-6.6, 1.78, z0 - x), Vector3(0.22, 0.24, 0.26), mat(STEEL.lightened(0.2), 0.3, 0.8))
	for k in 4:
		_draw_box(Vector3(-6.6, 1.99, z0 + 0.09 - k * 0.06), Vector3(0.05, 0.24, 0.05), mat(STEEL.lightened(0.2), 0.3, 0.8))
	for k: float in [-0.5, 0.5]:
		_draw_box(Vector3(-6.6, 1.99, z0 + 0.45 + k * 0.1), Vector3(0.05, 0.26, 0.05), mat(STEEL.lightened(0.2), 0.3, 0.8), Basis(Vector3.RIGHT, k * 0.5))
	# The one that is still empty.
	var at := Vector3(0, 0, LAST.y + 5.5)
	var step := CylinderMesh.new()
	step.top_radius = 2.0
	step.bottom_radius = 2.1
	step.height = 0.3
	step.radial_segments = 40
	_shape(step, Transform3D(Basis(), at + Vector3(0, 0.15, 0)), mat(IVORY, 0.4))
	_round(at + Vector3(0, 0.15, 0), 2.05, 0.3)
	var rim := TorusMesh.new()
	rim.inner_radius = 1.98
	rim.outer_radius = 2.12
	_shape(rim, Transform3D(Basis.from_scale(Vector3(1, 0.6, 1)), at + Vector3(0, 0.29, 0)), mat(BRASS, 0.3, 0.85))
	_plaque(at + Vector3(0, 2.6, -5.0), 0.0, "YOU", "Not solved yet. Please do not touch.")

## Two leaves of brass that slide into the wall.
class Gate extends StaticBody3D:
	var open := false
	var share := 0.0
	var _leaves: Array[Node3D] = []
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
		for s: float in [-1.0, 1.0]:
			var leaf := Node3D.new()
			leaf.position.x = s * WAY * 0.5
			leaf.set_meta("side", s)
			add_child(leaf)
			_leaves.append(leaf)
			_bar(leaf, Vector3(0, WAY_H * 0.5, 0), Vector3(WAY, WAY_H, 0.16), BoxSet.mat(WALNUT, 0.4))
			for y: float in [0.3, 2.4, WAY_H - 0.3]:
				_bar(leaf, Vector3(0, y, 0), Vector3(WAY, 0.18, 0.24), BoxSet.mat(BRASS, 0.3, 0.85))
			for x: float in [-1.0, -0.33, 0.33, 1.0]:
				_bar(leaf, Vector3(x * (WAY * 0.5 - 0.1), WAY_H * 0.5, 0), Vector3(0.1, WAY_H, 0.22), BoxSet.mat(BRASS, 0.3, 0.85))

	func _bar(on: Node3D, at: Vector3, size: Vector3, m: Material) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = at
		mi.material_override = m
		on.add_child(mi)

	func _physics_process(delta: float) -> void:
		var was := share
		share = move_toward(share, 1.0 if open else 0.0, delta * 0.8)
		if was == 0.0 and share > 0.0:
			AudioBus.play_synth_at("lift_door", global_position + Vector3.UP * 2.0, 4.0, 0.6)
		if was == share:
			return
		var u := share * share * (3.0 - 2.0 * share)
		for l in _leaves:
			var s: float = l.get_meta("side")
			l.position.x = s * (WAY * 0.5 + u * (WAY - 0.06))
		_shape.disabled = share > 0.7
