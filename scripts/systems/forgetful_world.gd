class_name ForgetfulWorld
# @lat: [[levels-act-5#The Construct]]
extends BoxSet
## THE CONSTRUCT (def key `forgetful`, level `guardrails`): a world a model dreams while it is
## looked at. It has no memory. What has been out of everybody's sight for ForgetfulField.FORGET
## is made up anew when it comes back into view, out of what was looked at last.
##
## So looking is what a player does here. Stare at grass, look up, and there is more grass; every
## copy is worse than the one before it, and where they are too bad there is noise, which burns.
## [T] holds a cell: it stays, and copies of it start from good again. Three prompts ask for a
## view full of GRASS, of SAND and of SNOW, from the one real cell of each. Then there are three
## gates, and the model has made up two of them: the real one is where it was when you look again.
##
## Robots are no better remembered. One that is out of sight for LOSE seconds is whole when it is
## next seen; the third time the model has lost the thread, and it is a sheep.
##
## ForgetfulField has the rule, shaders/dream_cell the look. tests/forgetful_world_probe.

signal made(cells: PackedInt32Array)
signal holding(cell: int, what: String)
signal answered(style: int)
signal regenerated(robot: EnemyBase, times: int)
signal lost(thing: Node3D)
signal false_gate(at: Vector3)
signal through

const CELL := 4.0
const COLS := 11
const ROWS := 15
const BANK := 2            ## rows at either end that are real
const HIGH := [0.0, 0.26, 1.3, 3.4, 0.26] ## m each kind stands (NOISE FLOOR BLOCK WALL AID)
const KEEP := [0.74, 0.68, 0.64]  ## by difficulty: how good a copy is
const HOLD := [4, 3, 3]           ## cells held at once
const BURN := [4.0, 5.0, 7.0]     ## each BURN_EVERY in the noise
const BURN_EVERY := 0.35
const TAG_REACH := 45.0
const LOSE := 3.5          ## s out of sight till a robot is forgotten
const LOST_AT := 3         ## times till it is something else
const STARE_COS := 0.75    ## it learns from what is within 41 degrees of the crosshair
const FULL_FOR := 0.7      ## s a view has to be full for a prompt
const HEALS := 10.0        ## a heart
const LEAST := [1, 1, 2]   ## robots there are always, while there is something left to do
const TRICKLE := 12.0      ## s between two of those
const SLOTS: Array[int] = [1, 3, 5, 7, 9] ## columns a gate can stand in
const GATE_ROW := 13
const GATE_HURTS := 18.0
const SHEEP_STAYS := 25.0
const WORDS := ["LAB", "GRASS", "SAND", "SNOW"]
const TINTS: Array[Color] = [Color(0.8, 0.84, 0.88), Color(0.36, 0.72, 0.25), Color(0.93, 0.78, 0.42), Color(0.82, 0.93, 1.0)]
const NOISE_TINT := Color(0.62, 0.3, 0.5)
const PIN := Color(1.0, 0.85, 0.2)
const LILAC := Color(0.62, 0.3, 1.0)
const WAVES := [ # what a finished prompt brings: a meadow has birds
	["drone", "drone"],
	["seeker", "drone", "drone"],
	["raptor", "seeker", "drone"],
]
const TEACH := "NOTHING HERE LASTS. What leaves your view is made up anew, out of what you looked at last. Stare at good ground, then look up. [T] holds a piece for good, three at a time."
const TEACH_NOISE := "⚠ NOISE burns. The model ran out of ideas there: a copy of a copy of a copy. Look away, stare at good ground, look again."
const TEACH_HEART := "A HEART is ground like any other. Stare at one, look up, and there are more of them."
const TEACH_ROBOT := "It was damaged. You looked away, and the model only remembered that there was a robot. Three times out of sight, and it forgets even that."
const TEACH_GATES := "THREE GATES, and the model made up two of them. It forgets where it put them. Look away, look again: the real one has not moved."

## A gate; the false ones are somewhere else each time.
class Gate:
	extends Node3D
	var slot := 0
	var real := false
	var away := 0.0

static var now: ForgetfulWorld = null

var field := ForgetfulField.new(COLS, ROWS)
var prompts: Array = []     ## [{id, style, cells, at: Vector2i}]
var gate_task := ""
var gates: Array[Gate] = []
var turned := 0             ## robots that are sheep now
var step := 0               ## the prompt that is up; prompts.size(): the gates

var _clock := 0.0
var _seen := PackedByteArray()
var _weight := PackedFloat32Array()
var _under := PackedByteArray()
var _views: Array = []      ## one of [inverse, tan x, tan y] for each player
var _awake := {}            ## instance ids of the players that were up the last time
var _mm: MultiMesh
var _hearts: MultiMesh
var _shapes: Array[CollisionShape3D] = []
var _boxes: Array = []
var _born := PackedFloat32Array()
var _skins: Array[ShaderMaterial] = []
var _pins: Array[Node3D] = []
var _signs: Array[Node3D] = []
var _full := 0.0
var _count := -1
var _burn := 0.0
var _tick := 0.0
var _least := 4.0
var _robots := {}           ## instance id -> {seen, away, times}
var _sheep: Array = []      ## [{node, left}]
var _wave_done := {}
var _layer: CanvasLayer
var _panels: Array[GazePanel] = []
var _hush := 0.0

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

# ---------- the stage ----------

func build(_b: LevelBuilder, region: Node3D, def: Dictionary) -> void:
	nav = region
	add_to_group("forgetful")
	add_to_group("no_walkers") # nor does a nemesis that walks (EnemySpawner)
	add_to_group("holds_events") # it sends its own robots, and they fly: a floor like this has no map
	var d: Dictionary = def["forgetful"]
	gate_task = d.get("gate", "")
	field.keep = KEEP[clampi(GameState.difficulty, 0, 2)]
	field.rng.randomize()
	for i in COLS:
		for r: int in [0, 1, ROWS - 2, ROWS - 1]:
			field.make_real(field.at(i, r), ForgetfulField.FLOOR, ForgetfulField.LAB)
	for p: Dictionary in d.get("prompts", []):
		var at: Vector2i = p["at"]
		prompts.append(p)
		field.make_real(field.at(at.x, at.y), ForgetfulField.FLOOR, WORDS.find(String(p["style"])))
	_ground()
	_cells()
	_sky()
	_flush()
	for p: Dictionary in prompts:
		_easel(p)
	for i in HOLD.max():
		_pins.append(_pin_frame())
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)

func centre(i: int) -> Vector3:
	return Vector3((float(i % COLS) - (COLS - 1) * 0.5) * CELL, 0.0, (float(i / COLS) - (ROWS - 1) * 0.5) * CELL)

func cell_at(p: Vector3) -> int:
	var c := roundi(p.x / CELL + (COLS - 1) * 0.5)
	var r := roundi(p.z / CELL + (ROWS - 1) * 0.5)
	return field.at(c, r) if field.inside(c, r) else -1

func _ground() -> void:
	_block(Vector3(0, -0.5, 0), Vector3(COLS * CELL, 1.0, ROWS * CELL)) # what the robots' map is made of
	var sea := StaticBody3D.new() # and whoever walks off the edge stands in noise
	sea.collision_layer = 1
	sea.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(260, 1, 260)
	cs.shape = bs
	sea.add_child(cs)
	sea.position.y = -0.53
	add_child(sea)
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = _latent()
	mi.position.y = 0.01
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _latent(tint := Color(1, 1, 1, 0), glow := 1.0, upright := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/latent_noise.gdshader")
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("upright", upright)
	_skins.append(m)
	return m

func _cells() -> void:
	var n := COLS * ROWS
	_seen.resize(n)
	_weight.resize(n)
	_under.resize(n)
	_born.resize(n)
	_born.fill(-9.0)
	for k in ForgetfulField.KINDS:
		var bs := BoxShape3D.new()
		bs.size = Vector3(CELL, maxf(HIGH[k], 0.1), CELL)
		_boxes.append(bs)
	var bm := BoxMesh.new()
	bm.subdivide_width = 3
	bm.subdivide_height = 2
	bm.subdivide_depth = 3
	var skin := ShaderMaterial.new()
	skin.shader = preload("res://shaders/dream_cell.gdshader")
	var sheet := pixels()
	skin.set_shader_parameter("atlas", ImageTexture.create_from_image(sheet))
	skin.set_shader_parameter("mean", _means(sheet))
	_skins.append(skin)
	bm.material = skin
	_mm = _many(bm, n, true)
	_hearts = _many(_heart(), n, false)
	for i in n:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		body.add_child(cs)
		body.position = centre(i)
		add_child(body)
		_shapes.append(cs)
		_show(i)

func _many(mesh: Mesh, n: int, custom: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = n
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.custom_aabb = AABB(Vector3(-24, -4, -34), Vector3(48, 12, 68))
	add_child(mi)
	return mm

## The textures, 16 pixels to the metre: a column for each style, and in it the top, the upper
## metre of a side, and what is under that.
static func pixels() -> Image:
	var img := Image.create(16 * ForgetfulField.STYLES, 48, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 313
	var top := [Color(0.8, 0.83, 0.86), Color(0.33, 0.62, 0.2), Color(0.9, 0.77, 0.46), Color(0.92, 0.96, 1.0)]
	var side := [Color(0.62, 0.66, 0.71), Color(0.47, 0.32, 0.2), Color(0.83, 0.67, 0.38), Color(0.62, 0.8, 0.95)]
	for s in ForgetfulField.STYLES:
		for row in 3:
			for y in 16:
				for x in 16:
					var c: Color = top[s] if row == 0 else side[s]
					var g := rng.randf_range(-0.09, 0.09)
					match s:
						ForgetfulField.LAB:
							g *= 0.25
							if x == 0 or y == 0:
								c = c.darkened(0.3)
							elif x in [2, 13] and y in [2, 13]:
								c = c.darkened(0.18)
						ForgetfulField.GRASS:
							if row == 1 and y < 3 + int(rng.randf() < 0.5) + int(x % 5 == 2):
								c = top[s]
							elif row > 0 and rng.randf() < 0.08:
								c = Color(0.55, 0.52, 0.48)
							elif row == 0 and rng.randf() < 0.012:
								c = Color(1.0, 0.9, 0.35) # a dandelion
						ForgetfulField.SAND:
							g *= 0.6
							if row > 0 and y in [4, 9, 13]:
								c = c.darkened(0.16)
						ForgetfulField.SNOW:
							g *= 0.4
							if row == 1 and y < 5 + int(rng.randf() < 0.5):
								c = top[s]
							elif row > 0 and (x + y) % 7 == 0:
								c = c.lightened(0.35)
					img.set_pixel(s * 16 + x, row * 16 + y, Color(c.r + g, c.g + g, c.b + g).clamp())
	return img

func _means(img: Image) -> PackedColorArray:
	var out := PackedColorArray()
	for s in ForgetfulField.STYLES:
		for row in 3:
			var c := Vector3.ZERO
			for y in 16:
				for x in 16:
					var p := img.get_pixel(s * 16 + x, row * 16 + y)
					c += Vector3(p.r, p.g, p.b)
			c /= 256.0
			out.append(Color(c.x, c.y, c.z))
	return out

func _heart() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in 6:
		var line: String = [".11.11.", "1111111", "1111111", ".11111.", "..111..", "...1..."][y]
		for x in 7:
			if line[x] == "1":
				var bm := BoxMesh.new()
				bm.size = Vector3(0.1, 0.1, 0.16)
				st.append_from(bm, 0, Transform3D(Basis(), Vector3((x - 3) * 0.1, (5 - y) * 0.1, 0)))
	st.set_material(mat(Color(1.0, 0.16, 0.2), 0.5, 0.0, 1.2))
	return st.commit()

## Clouds out of boxes, and a sun with corners.
func _sky() -> void:
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color(0.97, 0.98, 1.0)
	white.disable_fog = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 26:
		var a := rng.randf() * TAU
		var far := rng.randf_range(60.0, 190.0)
		var at := Vector3(sin(a) * far, rng.randf_range(44.0, 62.0), cos(a) * far)
		for k in 3:
			_draw_box(at + Vector3(rng.randf_range(-9, 9), 0.0, rng.randf_range(-7, 7)), Vector3(rng.randi_range(2, 5) * 4.0, 3.0, rng.randi_range(1, 4) * 4.0), white)
	var sun := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(42, 42)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(2.4, 2.1, 1.3)
	m.disable_fog = true
	q.material = m
	sun.mesh = q
	sun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sun)
	sun.look_at_from_position(Vector3(130, 210, 230), Vector3.ZERO, Vector3.UP, true)

## A picture frame behind a real cell: what the prompt asks for, 16 pixels across.
func _easel(p: Dictionary) -> void:
	var s := WORDS.find(String(p["style"]))
	var i := field.at(p["at"].x, p["at"].y)
	var n := Node3D.new()
	n.position = centre(i) + Vector3(0, HIGH[1], 0)
	add_child(n)
	var gold := mat(Color(0.75, 0.55, 0.2), 0.4, 0.8)
	var out := 1.0 if n.position.x > 0.0 else -1.0 # it hangs at the side that is nearer to the edge
	for e: Array in [[Vector3(0, 1.3, -0.95), Vector3(0.14, 2.3, 0.14)], [Vector3(0, 1.3, 0.95), Vector3(0.14, 2.3, 0.14)],
			[Vector3(0, 2.4, 0), Vector3(0.16, 0.2, 2.1)], [Vector3(0, 0.62, 0), Vector3(0.16, 0.2, 2.1)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = e[1]
		mi.mesh = bm
		mi.material_override = gold
		mi.position = (e[0] as Vector3) + Vector3(out * 1.8, 0, 0)
		n.add_child(mi)
	var picture := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.8, 1.6)
	picture.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(pixels().get_region(Rect2i(s * 16, 0, 16, 16)))
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission_texture = m.albedo_texture
	m.emission_energy_multiplier = 0.35
	picture.material_override = m
	picture.position = Vector3(out * 1.8, 1.5, 0)
	picture.rotation.y = PI * 0.5
	n.add_child(picture)
	var l := Label3D.new()
	l.text = tr(WORDS[s])
	l.font_size = 72
	l.outline_size = 20
	l.pixel_size = 0.007
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.modulate = TINTS[s]
	l.position = Vector3(out * 1.8, 2.95, 0)
	n.add_child(l)
	_signs.append(n)

## Round a cell that is held.
func _pin_frame() -> Node3D:
	var n := Node3D.new()
	var m := mat(PIN, 0.5, 0.0, 2.2)
	for e: Array in [[Vector3(0, 0, -1.95), Vector3(4, 0.08, 0.1)], [Vector3(0, 0, 1.95), Vector3(4, 0.08, 0.1)],
			[Vector3(-1.95, 0, 0), Vector3(0.1, 0.08, 4)], [Vector3(1.95, 0, 0), Vector3(0.1, 0.08, 4)],
			[Vector3(-1.95, 0.5, -1.95), Vector3(0.1, 1.0, 0.1)], [Vector3(1.95, 0.5, -1.95), Vector3(0.1, 1.0, 0.1)],
			[Vector3(-1.95, 0.5, 1.95), Vector3(0.1, 1.0, 0.1)], [Vector3(1.95, 0.5, 1.95), Vector3(0.1, 1.0, 0.1)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = e[1]
		mi.mesh = bm
		mi.material_override = m
		mi.position = e[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
	n.visible = false
	add_child(n)
	return n

func _show(i: int) -> void:
	var k := field.kind[i]
	var h: float = HIGH[k]
	var p := centre(i)
	_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(CELL, maxf(h, 0.01), CELL)), Vector3(p.x, h * 0.5 if h > 0.0 else -2.0, p.z)))
	_mm.set_instance_custom_data(i, Color(float(field.style[i]), clampf(field.depth[i] / 7.0, 0.0, 1.0), _born[i], fposmod(sin(i * 12.99 + _born[i]) * 437.5, 1.0)))
	var cs := _shapes[i]
	cs.disabled = h <= 0.0
	if h > 0.0:
		cs.shape = _boxes[k]
		cs.position.y = h * 0.5
	_hearts.set_instance_transform(i, Transform3D(Basis(), p + Vector3(0, 0.75, 0)) if k == ForgetfulField.AID else Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -3, 0)))

# ---------- looking ----------

func _process(delta: float) -> void:
	_clock += delta
	for m in _skins:
		m.set_shader_parameter("clock", _clock)
		m.set_shader_parameter("flash", GraphicsSettings.flash_intensity)
	_hush = maxf(0.0, _hush - delta)
	var here := GameState.living_players()
	if here.is_empty():
		_awake.clear()
	if here.is_empty() or GameState.current_state != GameState.State.PLAYING:
		return
	look(here, delta)
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.1
		_mind_robots(0.1)
		_mind_sheep(0.1)
		_mind_loot()
		_mind_gates(0.1)
		_ask(0.1)
		_hearts_taken(here)
		_show_panels()
	_send_some(delta)

## What everybody sees between them; and what comes back into view is made anew.
func look(here: Array[Node3D], delta: float) -> void:
	_seen.fill(0)
	_weight.fill(0.0)
	_under.fill(0)
	_views.clear()
	var awake := {}
	for p in here:
		awake[p.get_instance_id()] = true
		if not _awake.has(p.get_instance_id()):
			_ground_for(p)
		var cam: Camera3D = p.get("camera")
		if cam != null:
			_views.append(_view_of(cam))
			_see(_views[-1], cam.global_position)
		_stands(p.global_position, 0.65, ForgetfulField.MINE)
	_awake = awake
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as Node3D
		if e != null and e.global_position.y < HIGH[ForgetfulField.WALL] + 0.5:
			_stands(e.global_position, 1.0)
	for n in get_tree().get_nodes_in_group("pickup"):
		_stands((n as Node3D).global_position, 0.0)
	var new := field.look(_seen, _weight, _under, delta)
	if new.is_empty():
		return
	for i in new:
		_born[i] = _clock
		_show(i)
	if _hush <= 0.0 and new.size() >= 6:
		_hush = 0.35
		AudioBus.play_synth_at("dream_in", centre(new[new.size() / 2]) + Vector3.UP, clampf(-16.0 + new.size() * 0.15, -16.0, -7.0), randf_range(0.85, 1.15))
	made.emit(new)

## Whoever comes back to a checkpoint comes back to a floor, whatever is dreamt there by now.
func _ground_for(p: Node3D) -> void:
	var i := cell_at(p.global_position)
	if i < 0 or fixed_floor(i):
		return
	_floor_at(i)

func fixed_floor(i: int) -> bool:
	return field.kind[i] in [ForgetfulField.FLOOR, ForgetfulField.AID]

func _floor_at(i: int) -> void:
	field.kind[i] = ForgetfulField.FLOOR
	field.style[i] = _dearest()
	field.depth[i] = 2
	_born[i] = _clock
	_show(i)

static func _view_of(cam: Camera3D) -> Array:
	var size := cam.get_viewport().get_visible_rect().size
	var ty := tan(deg_to_rad(cam.fov) * 0.5)
	return [cam.global_transform.affine_inverse(), ty * size.x / maxf(size.y, 1.0), ty]

static func _in_view(v: Array, p: Vector3, spare := 0.0) -> bool:
	var l: Vector3 = (v[0] as Transform3D) * p
	return l.z < 0.0 and absf(l.x) <= -l.z * float(v[1]) + spare and absf(l.y) <= -l.z * float(v[2]) + spare

func sees(p: Vector3, spare := 0.0) -> bool:
	for v: Array in _views:
		if _in_view(v, p, spare):
			return true
	return false

func _see(v: Array, eye: Vector3) -> void:
	var inv: Transform3D = v[0]
	var tx: float = v[1]
	var ty: float = v[2]
	var cx := 1.0 / sqrt(1.0 + tx * tx)
	var cy := 1.0 / sqrt(1.0 + ty * ty)
	for i in _seen.size():
		var h: float = HIGH[field.kind[i]]
		var p := centre(i) + Vector3(0, h * 0.5, 0)
		var l := inv * p
		var r := 2.9 + h * 0.4
		if l.z > r:
			continue
		var ox := (absf(l.x) + l.z * tx) * cx # m outside of the side of the picture
		var oy := (absf(l.y) + l.z * ty) * cy
		if ox > r or oy > r:
			continue
		var share := 1.0
		if ox > -r or oy > -r or l.z > -r:
			var inside := 0
			for dx: float in [-2.0, 0.0, 2.0]:
				for dz: float in [-2.0, 0.0, 2.0]:
					inside += int(_in_view(v, p + Vector3(dx, h * 0.5, dz), 0.1))
					if h > 1.0:
						inside += int(_in_view(v, p + Vector3(dx, -h * 0.5, dz), 0.1))
			if inside == 0:
				continue
			share = inside / (18.0 if h > 1.0 else 9.0)
		_seen[i] = 1
		var d := maxf(l.length(), 0.01)
		var mid := clampf((-l.z / d - STARE_COS) / (1.0 - STARE_COS), 0.0, 1.0)
		if mid > 0.0: # it learns from what is in the middle of the picture
			_weight[i] += mid * mid * share * (absf(eye.y - h) + h * 1.6) / (d * (d * d + 2.0)) # floor is seen aslant, a wall is not

func _stands(p: Vector3, wide: float, who := 1) -> void:
	for dx: float in [-wide, wide]:
		for dz: float in [-wide, wide]:
			var i := cell_at(p + Vector3(dx, 0, dz))
			if i >= 0:
				_under[i] = maxi(_under[i], who)

# ---------- holding ----------

func _physics_process(delta: float) -> void:
	if GameState.current_state != GameState.State.PLAYING:
		return
	for p in GameState.living_players():
		var pi: PlayerInput = p.get("input")
		if pi != null and pi.just_pressed(AdversarialPatch.ACTION):
			tag(p)
	_burn += delta
	if _burn >= BURN_EVERY:
		_burn = 0.0
		for p in GameState.living_players():
			if in_noise(p.global_position):
				(p.get("hp") as Damageable).apply_damage(BURN[clampi(GameState.difficulty, 0, 2)], self)
				GameState.teach_once("forgetful_noise", TEACH_NOISE)

func in_noise(feet: Vector3) -> bool:
	if feet.y > 0.2:
		return false
	var i := cell_at(feet)
	return i < 0 or field.kind[i] == ForgetfulField.NOISE

func most_held() -> int:
	return HOLD[clampi(GameState.difficulty, 0, 2)]

func tag(p: Node3D) -> void:
	var cam: Camera3D = p.get("camera")
	var from := cam.global_position
	var to := from - cam.global_basis.z * TAG_REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var i := cell_at((hit["position"] as Vector3) - (hit["normal"] as Vector3) * 0.1) if not hit.is_empty() else -1
	hold(i)

func hold(i: int) -> String:
	var before := field.held.duplicate()
	var what := field.hold(i, most_held()) if i >= 0 else ""
	if what == "":
		AudioBus.play_synth_ui("empty_click", -10.0, 1.3)
		return what
	for j: int in before:
		if not j in field.held:
			_show(j)
	_show(i)
	for k in _pins.size():
		_pins[k].visible = k < field.held.size()
		if _pins[k].visible:
			_pins[k].position = centre(field.held[k]) + Vector3(0, HIGH[field.kind[field.held[k]]] + 0.05, 0)
	AudioBus.play_synth_at("pin_hold" if what == "held" else "pin_drop", centre(i) + Vector3.UP, 0.0)
	holding.emit(i, what)
	return what

func _hearts_taken(here: Array[Node3D]) -> void:
	for p in here:
		var i := cell_at(p.global_position)
		if i < 0 or field.kind[i] != ForgetfulField.AID or p.global_position.y > 1.2:
			continue
		var off := p.global_position - centre(i)
		var hp: Damageable = p.get("hp")
		if Vector2(off.x, off.z).length() < 1.3 and hp.current_health < hp.max_health:
			hp.heal(HEALS)
			field.kind[i] = ForgetfulField.FLOOR
			_show(i)
			GameState.teach_once("forgetful_heart", TEACH_HEART)
			AudioBus.play_synth_at("pickup_health", p.global_position + Vector3.UP, -4.0, 1.3)

# ---------- the prompts ----------

## How many cells of a style anybody has in view.
func in_sight(s: int) -> int:
	var n := 0
	for i in _seen.size():
		if _seen[i] == 1 and field.kind[i] != ForgetfulField.NOISE and field.style[i] == s:
			n += 1
	return n

func _ask(delta: float) -> void:
	if step < prompts.size() and GameState.is_task_done(prompts[step]["id"]):
		step += 1
	for i in _signs.size():
		var up := i == step
		if up != _signs[i].is_in_group("objective"):
			if up:
				_signs[i].add_to_group("objective")
				GameState.teach_once("forgetful", TEACH)
			else:
				_signs[i].remove_from_group("objective")
	if step >= prompts.size():
		if gates.is_empty() and gate_task != "" and not GameState.is_task_done(gate_task):
			_raise_gates()
		return
	var p: Dictionary = prompts[step]
	var n := in_sight(WORDS.find(String(p["style"])))
	var want := int(p["cells"])
	_full = _full + delta if n >= want else 0.0
	if _full >= FULL_FOR:
		_full = 0.0
		_answer(p)
	elif n != _count:
		_count = n
		GameState.set_task_progress(p["id"], minf(n, want - 0.01))

func _answer(p: Dictionary) -> void:
	var s := WORDS.find(String(p["style"]))
	GameState.complete_task(p["id"])
	AudioBus.play_synth_ui("prompt_met", -4.0, 1.0)
	var c := centre(field.at(p["at"].x, p["at"].y))
	for i in (WAVES[mini(step, WAVES.size() - 1)] as Array).size():
		var a := TAU * i / 5.0
		_call(WAVES[mini(step, WAVES.size() - 1)][i], c + Vector3(sin(a) * 13.0, 4.5, cos(a) * 13.0 + 6.0), 3.0 + i * 0.8)
	answered.emit(s)

func _call(type: String, at: Vector3, delay: float) -> void:
	var sp := EnemySpawner.new()
	sp.enemy_scene = LevelBuilder.enemy_scene(type)
	sp.spawn_delay = delay
	sp.position = Vector3(clampf(at.x, -19.0, 19.0), at.y, clampf(at.z, -26.0, 27.0))
	add_child(sp)

## The model leaves nobody alone for long.
func _send_some(delta: float) -> void:
	if step == 0 and _count <= 0 and _clock < 20.0:
		return
	if gate_task != "" and GameState.is_task_done(gate_task):
		return
	_least -= delta
	if _least > 0.0:
		return
	_least = TRICKLE
	if get_tree().get_nodes_in_group("enemy").size() < LEAST[clampi(GameState.difficulty, 0, 2)]:
		var p := GameState.nearest_player(Vector3.ZERO)
		var a := randf() * TAU
		_call(["drone", "seeker"].pick_random(), p.global_position + Vector3(sin(a) * 15.0, 5.0, cos(a) * 15.0), 0.1)

# ---------- robots, forgotten ----------

func _mind_robots(delta: float) -> void:
	for id: int in _robots.keys():
		if not is_instance_id_valid(id):
			_robots.erase(id)
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.hp == null or not e.hp.is_alive() or e.boss_class() or e.hijacked:
			continue
		var id := e.get_instance_id()
		if not _robots.has(id):
			_robots[id] = {"seen": false, "away": 0.0, "times": 0}
		var m: Dictionary = _robots[id]
		if sees(e.global_position + Vector3.UP * 0.7, 0.8):
			m["seen"] = true
			m["away"] = 0.0
			continue
		m["away"] += delta
		if m["seen"] and m["away"] >= LOSE:
			m["seen"] = false
			m["times"] += 1
			_forget(e, m["times"])

func _forget(e: EnemyBase, times: int) -> void:
	if times >= LOST_AT:
		_make_sheep(e)
		return
	var hurt := e.hp.current_health < e.hp.max_health
	e.hp.current_health = e.hp.max_health
	e.hp.health_changed.emit(e.hp.current_health, e.hp.max_health)
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skin.albedo_color = Color(NOISE_TINT, 0.22 * times)
	for g in e.find_children("*", "MeshInstance3D", true, false):
		(g as MeshInstance3D).material_overlay = skin
	if hurt:
		GameState.teach_once("forgetful_robot", TEACH_ROBOT)
		AudioBus.play_synth_at("regenerated", e.global_position, -2.0)
	regenerated.emit(e, times)

func _make_sheep(e: EnemyBase) -> void:
	var at := e.global_position
	_robots.erase(e.get_instance_id())
	e.queue_free() # there never was one
	turned += 1
	var i := cell_at(at)
	if i < 0:
		return
	if field.kind[i] == ForgetfulField.NOISE:
		_floor_at(i)
	var s := MeshInstance3D.new()
	s.mesh = sheep_mesh()
	s.position = centre(i) + Vector3(0, HIGH[field.kind[i]], 0)
	s.rotation.y = randf() * TAU
	add_child(s)
	_sheep.append({"node": s, "left": SHEEP_STAYS, "met": false})
	var up := LevelBuilder.pickup_scene("ammo" if turned % 2 == 1 else "health").instantiate() as Node3D
	up.position = s.position + Vector3(1.1, 0.5, 0.4)
	add_child(up)
	GameState.note_forgotten(at)
	lost.emit(s)

func _dearest() -> int:
	var best := 0
	for s in ForgetfulField.STYLES:
		if field.gaze_style[s] > field.gaze_style[best]:
			best = s
	return best

static var _wool: ArrayMesh

static func sheep_mesh() -> Mesh:
	if _wool == null:
		var st := {}
		var white := mat(Color(0.93, 0.92, 0.88), 1.0)
		var face := mat(Color(0.78, 0.62, 0.52), 1.0)
		var black := mat(Color(0.05, 0.05, 0.06), 0.4)
		for e: Array in [[Vector3(0, 0.95, 0), Vector3(0.85, 0.75, 1.25), white], [Vector3(0, 1.32, -0.78), Vector3(0.5, 0.5, 0.5), face],
				[Vector3(0, 1.5, -0.7), Vector3(0.56, 0.3, 0.42), white],
				[Vector3(-0.15, 1.36, -1.04), Vector3(0.1, 0.1, 0.03), black], [Vector3(0.15, 1.36, -1.04), Vector3(0.1, 0.1, 0.03), black],
				[Vector3(-0.26, 0.3, -0.42), Vector3(0.22, 0.6, 0.22), face], [Vector3(0.26, 0.3, -0.42), Vector3(0.22, 0.6, 0.22), face],
				[Vector3(-0.26, 0.3, 0.42), Vector3(0.22, 0.6, 0.22), face], [Vector3(0.26, 0.3, 0.42), Vector3(0.22, 0.6, 0.22), face]]:
			if not st.has(e[2]):
				st[e[2]] = SurfaceTool.new()
				st[e[2]].begin(Mesh.PRIMITIVE_TRIANGLES)
				st[e[2]].set_material(e[2])
			var bm := BoxMesh.new()
			bm.size = e[1]
			(st[e[2]] as SurfaceTool).append_from(bm, 0, Transform3D(Basis(), e[0]))
		_wool = ArrayMesh.new()
		for m: Material in st:
			(st[m] as SurfaceTool).commit(_wool)
	return _wool

func _mind_sheep(delta: float) -> void:
	for k in range(_sheep.size() - 1, -1, -1):
		var s: Dictionary = _sheep[k]
		var n: Node3D = s["node"]
		s["left"] -= delta
		if not s["met"] and sees(n.global_position + Vector3.UP):
			s["met"] = true
			AudioBus.play_synth_at("sheep", n.global_position + Vector3.UP, 2.0, randf_range(0.9, 1.1))
		if s["left"] <= 0.0 and not sees(n.global_position + Vector3.UP, 1.5):
			n.queue_free()
			_sheep.remove_at(k)

## What lies there keeps its cell, and has a floor: who shoots a robot down over the noise gets a
## stepping stone.
func _mind_loot() -> void:
	for n in get_tree().get_nodes_in_group("pickup"):
		var at := (n as Node3D).global_position
		var i := cell_at(at)
		if i >= 0 and at.y < 2.0 and field.kind[i] == ForgetfulField.NOISE:
			_floor_at(i)

# ---------- the gates ----------

func _raise_gates() -> void:
	var slots := SLOTS.duplicate()
	slots.shuffle()
	for i in 3:
		var g := Gate.new()
		g.real = i == 0
		_dress_gate(g)
		add_child(g)
		_put(g, slots[i])
		gates.append(g)
	GameState.teach_once("forgetful_gates", TEACH_GATES)

func _put(g: Gate, slot: int) -> void:
	g.slot = slot
	g.away = 0.0
	g.position = centre(field.at(slot, GATE_ROW)) + Vector3(0, HIGH[1], 0)

func _dress_gate(g: Gate) -> void:
	var dark := mat(Color(0.1, 0.07, 0.17), 0.35, 0.2)
	for y in 5:
		for x: float in ([-1.5, 1.5] if y in [1, 2, 3] else [-1.5, -0.5, 0.5, 1.5]):
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(1, 1, 1) if y > 0 else Vector3(1, 0.2, 1)
			mi.mesh = bm
			mi.material_override = dark
			mi.position = Vector3(x, float(y) - 0.3 if y > 0 else 0.1, 0)
			g.add_child(mi)
	var skin := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 3)
	skin.mesh = q
	skin.material_override = _latent(Color(LILAC, 0.9), 1.5, true)
	skin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skin.position.y = 1.7
	g.add_child(skin)
	var l := OmniLight3D.new()
	l.light_color = LILAC
	l.light_energy = 1.6
	l.omni_range = 6.0
	l.position = Vector3(0, 1.8, -0.8)
	g.add_child(l)

func _mind_gates(delta: float) -> void:
	if gates.is_empty():
		return
	for g in gates:
		g.away = 0.0 if sees(g.global_position + Vector3.UP * 1.8, 1.6) else g.away + delta
		if not g.real and g.away > ForgetfulField.FORGET:
			var free: Array[int] = []
			for s in SLOTS:
				var spot := centre(field.at(s, GATE_ROW)) + Vector3.UP * 2.0
				if gates.all(func(o: Gate) -> bool: return o.slot != s) and not sees(spot, 1.6):
					free.append(s)
			if not free.is_empty():
				_put(g, free.pick_random())
		for p in GameState.living_players():
			var off := p.global_position - g.global_position
			if absf(off.x) < 1.05 and absf(off.z) < 0.75 and off.y < 3.0:
				_enter(g, p)
				return

func _enter(g: Gate, p: Node3D) -> void:
	if g.real:
		for o in gates:
			o.queue_free()
		gates.clear()
		AudioBus.play_synth_ui("prompt_met", -2.0, 1.25)
		GameState.complete_task(gate_task)
		through.emit()
		return
	var at := g.global_position
	(p.get("hp") as Damageable).apply_damage(GATE_HURTS, self)
	AudioBus.play_synth_at("gate_false", at + Vector3.UP, 2.0)
	ReachRing.burst(self, at + Vector3.UP * 0.4, 4.0, NOISE_TINT, 0.5)
	for i in 2:
		_call("seeker", at + Vector3(-6.0 + 12.0 * i, 5.0, -7.0), 0.3)
	var slots := SLOTS.duplicate()
	slots.erase(g.slot)
	slots.shuffle()
	for i in 3: # a new deal: what was known about the others is worth nothing
		_put(gates[i], slots[i])
	false_gate.emit(at)

# ---------- what a player is shown ----------

func _show_panels() -> void:
	var n := maxi(1, GameState.players().size())
	if _panels.size() != n:
		for o in _panels:
			o.queue_free()
		_panels.clear()
		for i in n:
			var o := GazePanel.new()
			o.place(float(i + 1) / n)
			_layer.add_child(o)
			_panels.append(o)
	for o in _panels:
		o.show_gaze(field.gaze_style, field.gaze_noise, field.held.size(), most_held())

func _kill_label() -> String:
	return "LATENT NOISE"
