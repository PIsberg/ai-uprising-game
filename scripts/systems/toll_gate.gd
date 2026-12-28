class_name TollGate
# @lat: [[levels-acts-1-3#Route 7]]
extends Node3D
## The toll plaza of Route 7. Machines drive through. Whoever is no machine has to say so: a
## CAPTCHA nine squares wide hangs over the lane, a shot at a square ticks it, a shot at VERIFY
## hands it in, and the bar stays down until ROUNDS of them are right. The last one asks for
## squares with HUMANS in them, and is what the machines wanted to know.
##
## ConvoyRide stops the hauler in front of it (`stop_z`) while `closed`.

signal passed(n: int)
signal refused
signal opened

const ROUNDS := 2
const AHEAD := 21.0     ## m from where the hauler's middle stands to the board
const BAR := 10.6       ## ... and to the bar
const TILE := 2.5
const EDGE := 0.14
const FOOT := 6.5       ## m, the lower edge of the board: over the hauler's cab from its deck
const BURST := 0.07     ## s of hits that count as one shot
const AGAIN := 0.35     ## s without a hit before the same square can be turned back
const SEEN := 160.0     ## m: from further off its squares are not drawn, only the board
const THINK := 0.9      ## s it takes to be judged
const BLUE := Color(0.1, 0.42, 0.93)

class Tile:
	extends StaticBody3D
	var key := ""
	var right := false      ## it is what was asked for
	var either := false     ## the pole of a traffic light: nobody knows
	var picked := false
	var hp: Damageable
	var pic: MeshInstance3D
	var tick: MeshInstance3D
	var last := -99.0       ## when it was hit

var stop_z := 0.0
var closed := true
var awake := false
var round_n := 0
var asks := ""              ## what it asks for: a key of RoadArt.THINGS, or "human"
var tiles: Array[Tile] = []
var verify: Tile
var _t := 0.0
var _sum := {}              ## instance id of a tile -> damage in this burst
var _burst := -1.0
var _judge := -1.0
var _was := ""
var _title: Label3D
var _what: Label3D
var _foot: Label3D
var _button: Label3D
var _bars: Array[Node3D] = []
var _bar_up := 0.0
var _lamp: StandardMaterial3D
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	_build()
	_blank()

## Within sight: the first question goes up.
func wake() -> void:
	if awake:
		return
	awake = true
	_ask()

func _physics_process(delta: float) -> void:
	_t += delta
	if _burst >= 0.0:
		_burst += delta
		if _burst >= BURST:
			_burst = -1.0
			_shot()
	if _judge >= 0.0:
		_judge += delta
		if _judge >= THINK:
			_judge = -1.0
			_verdict()
	if not closed and _bar_up < 1.0:
		_bar_up = minf(1.0, _bar_up + delta / 1.1)
		for i in _bars.size():
			_bars[i].rotation.z = (1.0 if i == 0 else -1.0) * smoothstep(0.0, 1.0, _bar_up) * 1.4

func _process(delta: float) -> void:
	for t in tiles:
		var to := 0.8 if t.picked else 1.0
		var s := move_toward(t.pic.scale.x / TILE, to, delta * 2.4)
		t.pic.scale = Vector3(TILE * s, TILE * s, 1.0)
		t.tick.visible = t.picked

# ---------- shots ----------

func _hit(amount: float, _source: Node, t: Tile) -> void:
	if not awake or not closed or _judge >= 0.0:
		return
	_sum[t.get_instance_id()] = _sum.get(t.get_instance_id(), 0.0) + amount
	if _burst < 0.0:
		_burst = 0.0

## One shot, a fan of pellets or a blast: it means the square that got the most of it.
func _shot() -> void:
	var best: Tile = null
	var most := 0.0
	for t: Tile in tiles + [verify]:
		if _sum.get(t.get_instance_id(), 0.0) > most:
			most = _sum[t.get_instance_id()]
			best = t
	_sum.clear()
	if best == null:
		return
	var held := _t - best.last < AGAIN
	best.last = _t
	if held:
		return # the same burst goes on
	if best == verify and not tiles.any(func(t: Tile) -> bool: return t.picked):
		_foot.text = tr("PLEASE SELECT ALL MATCHING IMAGES") # a stray round hands nothing in
		return
	if best == verify:
		_judge = 0.0
		_foot.text = tr("CHECKING...")
		AudioBus.play_synth_at("captcha_tick", verify.global_position, 4.0, 0.8)
		return
	best.picked = not best.picked
	AudioBus.play_synth_at("captcha_tick", best.global_position, 4.0, 1.15 if best.picked else 0.95)

func _verdict() -> void:
	for t in tiles:
		if t.picked != t.right and not t.either:
			_foot.text = tr("PLEASE TRY AGAIN. A HUMAN WOULD KNOW THIS.")
			_glow(Color(1.0, 0.15, 0.1))
			AudioBus.play_synth_at("captcha_wrong", verify.global_position, 6.0, 1.0)
			refused.emit()
			_ask(false)
			return
	round_n += 1
	_glow(Color(0.2, 1.0, 0.45))
	AudioBus.play_synth_at("captcha_right", verify.global_position, 6.0, 1.0)
	passed.emit(round_n)
	if round_n >= ROUNDS:
		_open()
	else:
		_ask()

func _open() -> void:
	closed = false
	_blank()
	_title.text = tr("THANK YOU. HUMAN CONFIRMED.")
	_headline(tr("LOCATION SHARED"))
	_button.text = tr("GO")
	AudioBus.play_synth_at("lift_door", global_position + Vector3(0, 1.5, AHEAD - BAR), 2.0, 0.8)
	opened.emit()

# ---------- questions ----------

func _ask(clear := true) -> void:
	if round_n >= ROUNDS - 1:
		asks = "human"
	else:
		var from := RoadArt.THINGS.keys()
		from.erase(_was)
		asks = from[_rng.randi() % from.size()]
	_was = asks
	var keys: Array[String] = []
	var right := 1 if asks == "human" else _rng.randi_range(3, 4)
	for i in right:
		keys.append(asks)
	if asks == "human":
		var guises := range(RoadArt.GUISES)
		for g: int in guises:
			keys.append("robot%d" % g)
	else:
		if asks == "lights":
			keys.append("pole")
		var rest := RoadArt.THINGS.keys() + RoadArt.FILLERS
		rest.erase(asks)
		var n := 0
		while keys.size() < 9:
			var j := _rng.randi_range(n, rest.size() - 1)
			keys.append(rest[j])
			rest[j] = rest[n]
			n += 1
	for i in range(keys.size() - 1, 0, -1): # shuffled with its own dice
		var j := _rng.randi_range(0, i)
		var k := keys[i]
		keys[i] = keys[j]
		keys[j] = k
	for i in 9:
		var t := tiles[i]
		t.key = keys[i]
		t.right = keys[i] == asks
		t.either = keys[i] == "pole"
		t.picked = false
		t.pic.mesh = RoadArt.picture(keys[i], 0 if asks == "human" else _rng.randi_range(0, 3))
		t.pic.visible = true
	_title.text = tr("Select all squares with")
	_headline(tr("HUMANS" if asks == "human" else RoadArt.THINGS[asks]))
	_button.text = tr("VERIFY")
	if clear:
		_foot.text = tr("Does the pole count? We are still arguing.") if asks == "lights" else tr("SHOOT A SQUARE TO TICK IT")

func _blank() -> void:
	for t in tiles:
		t.picked = false
		t.pic.visible = false
	_title.text = tr("ROUTE 7 TOLL")
	_headline(tr("MACHINES DRIVE ON"))
	_foot.text = tr("HUMANS: HAVE YOUR PROOF READY") if closed else ""
	_button.text = ""

## The big word, as large as fits on one line in the language it is in.
func _headline(text: String) -> void:
	_what.text = text
	var long := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _what.font_size).x
	var wide := TILE * 3.0 + EDGE * 4.0 - 0.4
	_what.pixel_size = minf(0.68 / _what.font_size, wide * 0.96 / maxf(long, 1.0))
	_what.width = wide / _what.pixel_size

func _glow(c: Color) -> void:
	_lamp.albedo_color = c
	_lamp.emission = c
	var tw := create_tween()
	tw.tween_interval(0.9)
	tw.tween_property(_lamp, "emission", BLUE, 0.4)
	tw.parallel().tween_property(_lamp, "albedo_color", BLUE, 0.4)

# ---------- looks ----------

func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_fog = true
	return m

func _slab(to: Node3D, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = m
	mi.mesh = bm
	mi.position = at
	to.add_child(mi)
	return mi

func _write(to: Node3D, at: Vector3, size: float, wide: float, c: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = 72
	l.outline_size = 0
	l.pixel_size = size / 72.0
	l.width = wide / l.pixel_size
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.modulate = c
	l.shaded = false
	l.double_sided = false
	l.position = at
	to.add_child(l)
	return l

func _tile(at: Vector3, size: Vector2) -> Tile:
	var t := Tile.new()
	t.collision_layer = 1 | 4
	t.collision_mask = 0
	t.add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
	add_child(t)
	t.position = at
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x, size.y, 0.4)
	cs.shape = bs
	t.add_child(cs)
	t.hp = Damageable.new()
	t.hp.name = "Damageable"
	t.hp.max_health = 1.0e6
	t.add_child(t.hp)
	t.hp.damaged.connect(_hit.bind(t))
	return t

func _build() -> void:
	var wide := TILE * 3.0 + EDGE * 4.0
	var white := _flat(Color(0.93, 0.94, 0.95))
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.22, 0.24, 0.28)
	steel.metallic = 0.8
	steel.roughness = 0.35
	var bottom := FOOT + 1.35
	var top := bottom + TILE * 3.0 + EDGE * 4.0
	# the board
	_slab(self, Vector3(0, (FOOT + top + 1.75) * 0.5, -0.12), Vector3(wide + 0.3, top + 1.75 - FOOT + 0.3, 0.2), white)
	_slab(self, Vector3(0, (FOOT + top + 1.75) * 0.5, -0.27), Vector3(wide + 0.34, top + 1.75 - FOOT + 0.34, 0.1), steel) # its back
	_lamp = StandardMaterial3D.new()
	_lamp.albedo_color = BLUE
	_lamp.emission_enabled = true
	_lamp.emission = BLUE
	_lamp.emission_energy_multiplier = 1.0
	_slab(self, Vector3(0, top + 0.85, 0.0), Vector3(wide, 1.65, 0.08), _lamp)
	_title = _write(self, Vector3(0, top + 1.32, 0.06), 0.36, wide - 0.4, Color.WHITE)
	_what = _write(self, Vector3(0, top + 0.62, 0.06), 0.68, wide - 0.4, Color.WHITE)
	for i in 9:
		var t := _tile(Vector3((i % 3 - 1) * (TILE + EDGE), top - EDGE - TILE * 0.5 - int(i / 3.0) * (TILE + EDGE), 0.02), Vector2(TILE, TILE))
		_slab(t, Vector3(0, 0, -0.02), Vector3(TILE, TILE, 0.04), _flat(Color(0.78, 0.8, 0.82)))
		t.pic = MeshInstance3D.new()
		t.pic.mesh = RoadArt.picture("tree")
		t.pic.position.z = 0.03
		t.pic.scale = Vector3(TILE, TILE, 1.0)
		t.add_child(t.pic)
		t.tick = MeshInstance3D.new()
		t.tick.mesh = RoadArt.picture("tick")
		t.tick.scale = Vector3(0.62, 0.62, 1.0)
		t.tick.position = Vector3(-TILE * 0.36, TILE * 0.36, 0.2)
		t.tick.visible = false
		t.add_child(t.tick)
		for g: GeometryInstance3D in t.find_children("*", "GeometryInstance3D", true, false):
			g.visibility_range_end = SEEN
		tiles.append(t)
	verify = _tile(Vector3(wide * 0.5 - 1.55, FOOT + 0.62, 0.02), Vector2(2.9, 1.0))
	_slab(verify, Vector3.ZERO, Vector3(2.9, 1.0, 0.08), _lamp)
	_button = _write(verify, Vector3(0, 0, 0.06), 0.52, 2.8, Color.WHITE)
	_foot = _write(self, Vector3(-1.5, FOOT + 0.62, 0.02), 0.32, wide - 3.4, Color(0.25, 0.28, 0.32))
	# what it hangs from, and the plaza
	for x: float in [-11.0, 11.0]:
		_slab(self, Vector3(x, 8.3, -0.4), Vector3(0.5, 16.6, 0.5), steel)
	_slab(self, Vector3(0, 16.5, -0.4), Vector3(22.4, 0.5, 0.5), steel)
	_slab(self, Vector3(0, 9.6, -0.42), Vector3(22.0, 0.3, 0.3), steel)
	var stripe := _flat(Color(0.9, 0.1, 0.08))
	for s: float in [-1.0, 1.0]: # a booth on each side of the hauler's lane, and half a bar from it
		var booth := StaticBody3D.new()
		booth.collision_layer = 1
		booth.collision_mask = 0
		booth.add_to_group("nav_solid")
		add_child(booth)
		booth.position = Vector3(4.05 * s, 0, AHEAD - BAR)
		_slab(booth, Vector3(0, 1.4, 0), Vector3(0.9, 2.8, 2.2), steel)
		_slab(booth, Vector3(0, 1.8, 0), Vector3(0.94, 0.9, 1.7), _flat(Color(0.95, 0.75, 0.4)))
		_slab(booth, Vector3(0, 2.95, 0), Vector3(1.2, 0.16, 2.6), stripe)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.9, 3.0, 2.2)
		cs.shape = bs
		cs.position.y = 1.5
		booth.add_child(cs)
		var bar := Node3D.new()
		add_child(bar)
		bar.position = Vector3(3.6 * s, 1.35, AHEAD - BAR)
		for i in 6:
			_slab(bar, Vector3(-s * (0.3 + i * 0.6), 0, 0), Vector3(0.6, 0.16, 0.12), white if i % 2 == 0 else stripe)
		_bars.append(bar)
