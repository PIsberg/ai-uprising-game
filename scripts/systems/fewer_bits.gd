class_name FewerBits
# @lat: [[level-system#Fewer Bits]]
extends Node3D
## BEHEMOTH-X is cast again with fewer bits (def key `fewer_bits`, level `crucible`).
##
## One rule: molten metal takes half of its precision. A pool that the ladle poured (LadleCrane) and
## that BEHEMOTH walks into melts it, and it comes out of the floor again in larger cubes: FP32,
## INT8, INT4, 1 BIT. With every cast it is quicker and softer, and has fewer ways to face: eight,
## four, two (EnemySmasher.ways). Its blows go along those, the floor shows them, and between them
## is a place to stand.
##
## The ladle hunts the player by itself, and BEHEMOTH hunts the player too: let one find the other.
## Who does not want to wait shoots the ladle.
##
## The cubes are taken from its own mesh when the level loads (`cells`), one MultiMesh per limb and
## cast, and ride on its limbs. Its real surface goes to `layers` 0 meanwhile.
## tests/fewer_bits_probe, tests/fewer_bits_shot, tests/fewer_bits_playtest.

signal cast_down(n: int) ## it was cast again; n: an index into CASTS

const MODEL := "res://assets/models/robots/rusty_claws_robot.glb"
const FIT := 10.0 ## m tall in the game (RobotModel.fit_height in smasher.tscn)
const PARTS := ["Body", "ArmP", "ArmN", "LegP", "LegN"]
const CASTS := [
	{"bits": "FP32", "name": "BEHEMOTH-X", "ways": 0, "haste": 1.0, "cube": 0.0, "shades": 0.0, "soak": 0.22},
	{"bits": "INT8", "name": "BEHEMOTH", "ways": 8, "haste": 0.85, "cube": 0.36, "shades": 9.0, "soak": 0.28},
	{"bits": "INT4", "name": "BEHE", "ways": 4, "haste": 0.7, "cube": 0.85, "shades": 3.0, "soak": 0.36},
	{"bits": "1 BIT", "name": "B", "ways": 2, "haste": 0.55, "cube": 1.9, "shades": 1.0, "soak": 0.5},
]
const LOSES := 0.1         ## of its health, with every cast
const SINKS := 0.4         ## s until it is a puddle
const LIES := 0.35
const RISES := 0.75
const MOLTEN_SOAK := 1.2   ## hits count that much while it is liquid
const RESTS := 3.5         ## s after a cast in which it wades through a pool
const CAST_SCORE := 150
const TALKS := 5.0         ## s between two things it says
const LANE := 13.0         ## m of floor that show a way
const LANE_BLUE := Color(0.12, 0.6, 1.0)
const TOUCH := 2.2         ## m past a pool's edge that its feet reach
const HOIST_AT := 7.0      ## m from the ladle: it goes up out of its way
const TEACH := "FP32: BEHEMOTH-X is exact, and tough. Lead it through what the ladle pours, or shoot the ladle."
const TEACH_WAYS := "INT8: fewer bits. It only strikes in eight directions now. Stand between them."

static var _cells := {}    ## part's name: an array per cast of [centres, pictures' places]
static var _cube := {}     ## the size of a cube in the part's own units, per cast

var tough := 0.22          ## Damageable.soak while it has all its bits
var boss: EnemySmasher = null
var at := 0                ## index into CASTS
var crane: LadleCrane = null

var _t := 0.0
var _molten := 0.0         ## s left of a cast
var _next := 0
var _swapped := true
var _rest := 0.0
var _mats: Array[ShaderMaterial] = [null]
var _looks: Array = [[]]   ## per cast the MultiMeshInstance3Ds
var _skin: Array[MeshInstance3D] = []
var _skin_layers: Array[int] = []
var _lanes: MeshInstance3D
var _says: Label3D
var _talk_t := 2.0
var _flash := 0.0
var _hot := 0.0

func _ready() -> void:
	add_to_group("fewer_bits")
	take_cells()

# ---------- the cubes ----------

## Which cubes its surface goes through, for each cast: 60 ms, so when the level loads.
static func take_cells() -> void:
	if not _cells.is_empty():
		return
	var root := (load(MODEL) as PackedScene).instantiate() as Node3D
	var parts := {}
	var tall := AABB()
	for n: String in PARTS:
		var mi := root.find_child(n, true, false) as MeshInstance3D
		if mi == null:
			continue
		var xf := mi.transform
		var up := mi.get_parent()
		while up != root and up is Node3D:
			xf = (up as Node3D).transform * xf
			up = up.get_parent()
		var box := xf * mi.mesh.get_aabb()
		tall = box if parts.is_empty() else tall.merge(box)
		parts[n] = [mi, xf.basis.get_scale().x]
	var fit := FIT / maxf(tall.size.y, 0.001)
	for n: String in parts:
		var mi: MeshInstance3D = parts[n][0]
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var per := [[]]
		for c in range(1, CASTS.size()):
			var size: float = float(CASTS[c]["cube"]) / (fit * float(parts[n][1]))
			_cube[c] = size
			var has := {}
			for i in range(0, v.size(), 3):
				var cell := Vector3i((v[i] / size).floor())
				if not has.has(cell):
					has[cell] = uv[i] if i < uv.size() else Vector2.ZERO
			var at_: PackedVector3Array = []
			var pic: PackedVector2Array = []
			for cell: Vector3i in has.keys():
				at_.append((Vector3(cell) + Vector3.ONE * 0.5) * size)
				pic.append(has[cell])
			per.append([at_, pic])
		_cells[n] = per
	root.free()

func _dress(b: EnemySmasher) -> void:
	_mats = [null]
	_looks = [[]]
	_skin.clear()
	_skin_layers.clear()
	var model := b.get_node("Model")
	var tex: Texture2D = null
	for n: String in PARTS:
		var mi := model.find_child(n, true, false) as MeshInstance3D
		if mi == null or not _cells.has(n):
			continue
		_skin.append(mi)
		_skin_layers.append(mi.layers)
		var m := mi.mesh.surface_get_material(0)
		if tex == null and m is BaseMaterial3D:
			tex = (m as BaseMaterial3D).albedo_texture
	for c in range(1, CASTS.size()):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/voxel_robot.gdshader")
		mat.set_shader_parameter("albedo_tex", tex)
		mat.set_shader_parameter("shades", float(CASTS[c]["shades"]))
		_mats.append(mat)
		var cube := BoxMesh.new()
		cube.size = Vector3.ONE * float(_cube[c]) * 0.97
		var look: Array[MultiMeshInstance3D] = []
		for mi in _skin:
			var cells: Array = _cells[String(mi.name)][c]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = cube
			mm.instance_count = (cells[0] as PackedVector3Array).size()
			for i in mm.instance_count:
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cells[0][i]))
				var pic: Vector2 = cells[1][i]
				mm.set_instance_custom_data(i, Color(pic.x, pic.y, fposmod(sin(i * 12.9898) * 43758.5453, 1.0), 0.0))
			var node := MultiMeshInstance3D.new()
			node.name = "Cubes%d" % c
			node.multimesh = mm
			node.material_override = mat
			node.extra_cull_margin = 4.0 # a puddle is wider than what it was
			node.visible = false
			mi.add_child(node)
			look.append(node)
		_looks.append(look)

## Puts on the look of cast `n`, 0 its own.
func _wear(n: int) -> void:
	for i in _skin.size():
		if is_instance_valid(_skin[i]):
			_skin[i].layers = _skin_layers[i] if n == 0 else 0
	for c in _looks.size():
		for node: MultiMeshInstance3D in _looks[c]:
			if is_instance_valid(node):
				node.visible = c == n

# ---------- the rule ----------

func _physics_process(delta: float) -> void:
	_t += delta
	if not is_instance_valid(boss):
		boss = null
		if int(_t * 60.0) % 10 == 0:
			_look_for_it()
		return
	if boss.state == EnemyBase.State.DEAD:
		return
	if crane == null:
		crane = get_tree().get_first_node_in_group("ladle_crane") as LadleCrane
	else:
		crane.hoist = _flat(boss.global_position, crane.ladle_position()) < HOIST_AT
	if _molten > 0.0:
		_melt(delta)
		return
	_rest = maxf(0.0, _rest - delta)
	if _rest <= 0.0 and not boss.hp.invulnerable:
		for pool: Node3D in get_tree().get_nodes_in_group("ladle_pool"):
			if _flat(pool.global_position, boss.global_position) < _wide(pool) + TOUCH:
				pool.remove_from_group("ladle_pool")
				pool.queue_free() # it is in BEHEMOTH now
				cast_again()
				break
	_talk(delta)

func _process(delta: float) -> void:
	if boss == null or not is_instance_valid(boss):
		return
	_flash = maxf(0.0, _flash - delta * 6.0)
	_hot = maxf(0.0, _hot - delta * 0.45) if _molten <= 0.0 else _hot
	for c in range(1, _mats.size()):
		_mats[c].set_shader_parameter("foot", boss.global_position)
		_mats[c].set_shader_parameter("hot", _hot)
		_mats[c].set_shader_parameter("flash", _flash)
	if _lanes and is_instance_valid(_lanes):
		var turn: float = PI * 0.5 * boss.axis if boss.ways == 2 else 0.0
		_lanes.visible = _molten <= 0.0 and boss.state != EnemyBase.State.DEAD
		_lanes.global_transform = Transform3D(Basis(Vector3.UP, turn), boss.global_position + Vector3.UP * 0.05)

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

static func _wide(pool: Node3D) -> float:
	return (pool as LavaHazard).size.x * 0.5 if pool is LavaHazard else 2.2

func _look_for_it() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		var b := e as EnemySmasher
		if b == null or b.preview or b.state == EnemyBase.State.DEAD or not b._limbs_tried:
			continue # its limbs are found when its model stands
		boss = b
		at = 0
		_molten = 0.0
		_rest = 0.0
		_dress(b)
		b.hp.soak = tough
		b.hp.damaged.connect(func(_a: float, _by: Node) -> void: _flash = GraphicsSettings.flash_intensity)
		b.hp.died.connect(_on_it_died)
		b.turned.connect(func() -> void: AudioBus.play_synth_at("quant_step", b.global_position, -3.0, 0.6 + 0.1 * b.ways))
		_build_says()
		GameState.teach_once("fewer_bits", TEACH)
		return

## BEHEMOTH takes up molten metal. With one bit left there is nothing to take but itself.
func cast_again() -> void:
	var by := GameState.nearest_player(boss.global_position)
	_next = mini(at + 1, CASTS.size() - 1)
	_molten = SINKS + LIES + RISES
	_swapped = false
	_hot = 1.0
	boss.hp.soak = MOLTEN_SOAK
	if boss.driver == null:
		boss.driver = self # out of it until it stands again
	if at == 0:
		_wear(1) # in the small cubes at once: hot as it is nobody sees a seam
	AudioBus.play_synth_at("quant_cast", boss.global_position + Vector3.UP * 3.0, 6.0, 1.15 - 0.15 * _next)
	for p in GameState.players():
		if p.has_method("shake"):
			p.shake(0.6)
	boss.hp.soak = 1.0
	boss.hp.apply_damage(boss.hp.max_health * LOSES, by, false, null, true)
	boss.hp.soak = MOLTEN_SOAK

func _melt(delta: float) -> void:
	_molten -= delta
	var gone := SINKS + LIES + RISES - _molten
	if not _swapped and gone >= SINKS:
		_swapped = true
		_become(_next)
	var k := clampf(gone / SINKS, 0.0, 1.0)
	if gone > SINKS + LIES:
		var u := clampf((gone - SINKS - LIES) / RISES, 0.0, 1.0)
		k = 1.0 - ease(u, 0.35)
	for c in range(1, _mats.size()):
		_mats[c].set_shader_parameter("melt", k)
	if _molten <= 0.0:
		_molten = 0.0
		_rest = RESTS
		if boss.driver == self:
			boss.driver = null
		boss.hp.soak = float(CASTS[at]["soak"])
		boss.spawn_shockwave_ring(7.0, Color(1.0, 0.5, 0.16))
		AudioBus.play_synth_at("impact_metal", boss.global_position, 4.0, 1.3 - 0.2 * at)

## Its tick while it is molten (EnemyBase.driver): it lies there.
func drive(e: EnemyBase, delta: float) -> void:
	e.velocity.x = 0.0
	e.velocity.z = 0.0
	e._apply_gravity(delta)
	e.move_and_slide()

func _become(n: int) -> void:
	var fresh := n != at
	at = n
	var c: Dictionary = CASTS[n]
	_wear(n)
	boss.ways = int(c["ways"])
	boss.haste = float(c["haste"])
	boss.boss_name = "%s · %s" % [c["name"], c["bits"]]
	boss.hp.health_changed.emit(boss.hp.current_health, boss.hp.max_health) # the bar reads the name again
	if boss._reactor:
		var red := BoxMesh.new()
		red.size = Vector3.ONE * maxf(0.8, float(c["cube"]))
		boss._reactor.mesh = red
	_build_lanes()
	_talk_t = 0.6
	if not fresh:
		return
	GameState.add_score(CAST_SCORE)
	if n == 1:
		GameState.teach_once("fewer_bits_ways", TEACH_WAYS)
	cast_down.emit(n)

func _on_it_died(_by: Node) -> void:
	if _lanes and is_instance_valid(_lanes):
		_lanes.queue_free()
	if _says and is_instance_valid(_says):
		_says.queue_free()
	if crane:
		crane.hoist = false
	if at == CASTS.size() - 1 and is_instance_valid(boss):
		GameState.note_rounding_error(boss.global_position)
	if at > 0 and is_instance_valid(boss):
		_fall_apart()

# ---------- what shows it ----------

## The ways it has, on the floor round it. With two ways the line changes with every blow.
func _build_lanes() -> void:
	if _lanes == null or not is_instance_valid(_lanes):
		_lanes = MeshInstance3D.new()
		_lanes.name = "Ways"
		_lanes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = true
		_lanes.material_override = m
		add_child(_lanes)
	var half := deg_to_rad(float(EnemySmasher.WAY_ARC[boss.ways]) * 0.5)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for w in boss.ways:
		var mid := TAU / boss.ways * w
		for s in 6:
			var a := mid - half + half * 2.0 * s / 6.0
			var b := mid - half + half * 2.0 * (s + 1) / 6.0
			for q: Vector2 in [Vector2(a, 2.6), Vector2(a, LANE), Vector2(b, LANE), Vector2(a, 2.6), Vector2(b, LANE), Vector2(b, 2.6)]:
				st.set_color(LANE_BLUE * (0.3 if q.y < LANE else 0.03))
				st.add_vertex(Vector3(-sin(q.x) * q.y, 0.0, -cos(q.x) * q.y))
		for side: float in [-1.0, 1.0]: # its edge, 0.14 m wide: past that you are safe
			var out := Vector3(-sin(mid + half * side), 0.0, -cos(mid + half * side))
			var wide := out.cross(Vector3.UP) * 0.14 * side
			for q: Array in [[2.6, 0.0], [LANE, 0.0], [LANE, 1.0], [2.6, 0.0], [LANE, 1.0], [2.6, 1.0]]:
				st.set_color(LANE_BLUE * (1.5 if q[0] < LANE else 0.1))
				st.add_vertex(out * float(q[0]) + wide * float(q[1]) + Vector3.UP * 0.01)
	_lanes.mesh = st.commit()

func _build_says() -> void:
	if _says and is_instance_valid(_says):
		_says.queue_free()
	_says = Label3D.new()
	_says.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_says.no_depth_test = true
	_says.font_size = 48
	_says.pixel_size = 0.009
	_says.outline_size = 14
	_says.outline_modulate = Color(0, 0, 0, 0.85)
	_says.render_priority = 6
	_says.outline_render_priority = 5
	_says.modulate = Color(2.2, 0.7, 0.5)
	add_child(_says)

## What it knows about you, in as many digits as it has bits for.
func _talk(delta: float) -> void:
	if _says == null or not is_instance_valid(_says):
		return
	_says.global_position = boss.global_position + Vector3.UP * 5.6 - boss.global_transform.basis.z * 2.8
	_talk_t -= delta
	if _talk_t < TALKS - 2.6:
		_says.modulate.a = move_toward(_says.modulate.a, 0.0, delta * 3.0)
		_says.outline_modulate.a = _says.modulate.a * 0.85
	if _talk_t <= 0.0 and is_instance_valid(boss.target) and boss.target.is_in_group("player"):
		_talk_t = TALKS
		_says.text = reads(at, _flat(boss.global_position, boss.target.global_position), 62.0 + fposmod(_t * 7.31, 90.0), boss.axis)
		_says.font_size = 48 if at < 3 else 120
		_says.modulate.a = 1.0
		_says.outline_modulate.a = 0.85

static func reads(cast: int, far: float, pulse: float, bit := 0) -> String:
	match cast:
		0:
			return TranslationServer.translate("HUMAN. PULSE %.3f. DISTANCE %.5f m.") % [pulse, far]
		1:
			return TranslationServer.translate("HUMAN. PULSE %d. DISTANCE %d m.") % [roundi(pulse), roundi(far)]
		2:
			return TranslationServer.translate("HUMAN. DISTANCE %d m.") % (roundi(far / 8.0) * 8)
	return str(bit)

## Cubes all over the foundry.
func _fall_apart() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = [0, 160, 70, 26][at]
	p.lifetime = 2.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(1.8, 4.0, 1.4)
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 12.0
	p.gravity = Vector3(0, -16.0, 0)
	p.angular_velocity_min = -300.0
	p.angular_velocity_max = 300.0
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * float(CASTS[at]["cube"]) * 0.8
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.46, 0.42) if at < 3 else Color(0.95, 0.93, 0.88)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.35, 0.1)
	m.emission_energy_multiplier = 0.6
	cube.material = m
	p.mesh = cube
	p.finished.connect(p.queue_free)
	add_child(p)
	p.global_position = boss.global_position + Vector3.UP * 5.0
	p.emitting = true
