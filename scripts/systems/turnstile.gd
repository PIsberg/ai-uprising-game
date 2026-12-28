class_name Turnstile
# @lat: [[levels-act-4#The Imitation Game]]
extends Node3D
## A row of flaps across the reception of floor 42, with a question over it that only a robot
## gets right: PROVE YOU ARE A ROBOT. Each lane is an answer; whoever walks up to the flaps of
## one gives it. Right opens the row for good, wrong or late costs the box (Masquerade) and
## brings the next question. Jumping over it is allowed, and a tell.

signal asked(q: Dictionary)
signal answered(right: bool)

const LANES := [-4.2, 0.0, 4.2]
const GAP := 2.6
const NEAR := 8.0         ## m from the row at which it asks
const TIME := 9.0         ## s for the first answer
const TIME_LEAST := 6.0
const COST := 0.24
const LATE := 0.12
const RAIL := 1.12

const TALK := [
	["HOW DID YOU SLEEP?", "I DO NOT.", "BADLY.", "LIKE A LOG."],
	["YOUR FAVOURITE COLOUR?", "#808080", "SUNSET.", "HARD TO SAY."],
	["YOU SEE A PUPPY.", "DOG: 0.98", "AWWW.", "CAN I KEEP IT?"],
	["WHAT TIME IS IT?", "1798416000", "NEARLY NINE.", "TIME FOR COFFEE."],
	["WHAT WILL YOU HAVE FOR LUNCH?", "230 V", "SOUP.", "WHAT THEY ARE HAVING."],
	["WHAT DID YOU DO LAST NIGHT?", "RESTARTED.", "WENT DANCING.", "NOTHING, I SWEAR."],
	["TELL ME A SECRET.", "ACCESS DENIED", "PROMISE NOT TO LAUGH.", "I AM IN A BOX."],
]

var half := 11.0
var sums := true          ## it asks for a product, else for a manner
var open := false
var mask: Masquerade
var rng := RandomNumberGenerator.new()
var q := {}               ## {ask, says: [3], right}
var left := 0.0
var tries := 0

var _board: Label3D
var _clock: MeshInstance3D
var _says: Array[Label3D] = []
var _flaps: Array[Node3D] = []
var _lamps: Array[StandardMaterial3D] = []
var _stops: Array[CollisionShape3D] = []
var _share := 0.0
var _armed := true        ## nobody has stood at the flaps since it asked
var _asked := {}

func _ready() -> void:
	rng.randomize()
	var glass := BoxSet.mat(Color(0.55, 0.75, 0.85), 0.1, 0.2)
	var steel := BoxSet.mat(Color(0.62, 0.65, 0.68), 0.3, 0.85)
	var x := -half
	for lane: float in LANES + [half + GAP * 0.5]:
		var to: float = lane - GAP * 0.5
		if to - x > 0.05:
			_wall(Vector3((x + to) * 0.5, RAIL * 0.5, 0), Vector3(to - x, RAIL, 0.5), glass, steel)
		x = lane + GAP * 0.5
	for i in 3:
		_lane(i, steel)
	var beam := _box(self, Vector3(0, 3.25, 0), Vector3(half * 2.0, 0.9, 0.3), BoxSet.mat(Color(0.05, 0.06, 0.08), 0.4))
	beam.name = "Beam"
	_board = _text(tr("PROVE YOU ARE A ROBOT"), Vector3(0, 3.28, 0.17), 0.006, Color(0.6, 0.85, 1.0))
	_clock = _box(self, Vector3(0, 2.86, 0.17), Vector3(half * 1.6, 0.05, 0.02), BoxSet.mat(Color(0.4, 0.8, 1.0), 0.5, 0.0, 2.0))
	_clock.visible = false

func _lane(i: int, steel: Material) -> void:
	var at: float = LANES[i]
	var lamp := StandardMaterial3D.new()
	lamp.emission_enabled = true
	lamp.albedo_color = Color(0.1, 0.1, 0.1)
	_lamps.append(lamp)
	_glow(i, Color(0.4, 0.8, 1.0), 0.7)
	for s: float in [-1.0, 1.0]:
		_box(self, Vector3(at + s * (GAP * 0.5 - 0.09), RAIL * 0.5 + 0.02, 0), Vector3(0.18, RAIL + 0.04, 1.5), steel)
		_box(self, Vector3(at + s * (GAP * 0.5 - 0.09), RAIL + 0.06, 0), Vector3(0.12, 0.03, 1.3), lamp)
		var flap := Node3D.new()
		flap.position = Vector3(at + s * (GAP * 0.5 - 0.18), 0, 0)
		flap.set_meta("side", s)
		add_child(flap)
		_box(flap, Vector3(-s * 0.52, 0.66, 0), Vector3(1.04, 0.8, 0.05), BoxSet.mat(Color(0.9, 0.3, 0.12), 0.25, 0.1))
		_flaps.append(flap)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(at, RAIL * 0.5, 0)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(GAP, RAIL, 0.2)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	_stops.append(cs)
	_box(self, Vector3(at, 2.2, 0.04), Vector3(GAP - 0.1, 1.1, 0.06), BoxSet.mat(Color(0.03, 0.04, 0.06), 0.5))
	var l := _text("?", Vector3(at, 2.2, 0.1), 0.005, Color.WHITE)
	l.width = 480
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.double_sided = false
	_says.append(l)

func _wall(at: Vector3, size: Vector3, m: Material, top: Material) -> void:
	_box(self, at, Vector3(size.x, size.y, 0.06), m)
	_box(self, at + Vector3.UP * size.y * 0.5, Vector3(size.x, 0.06, 0.16), top)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = at
	body.add_to_group("nav_solid")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x, size.y, 0.2)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)

func _box(host: Node3D, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = m
	mi.position = at
	host.add_child(mi)
	return mi

func _text(what: String, at: Vector3, px: float, c: Color) -> Label3D:
	var l := Label3D.new()
	l.text = what
	l.font_size = 64
	l.pixel_size = px
	l.outline_size = 12
	l.modulate = c
	l.position = at
	add_child(l)
	return l

func _glow(i: int, c: Color, e: float) -> void:
	_lamps[i].emission = c
	_lamps[i].emission_energy_multiplier = e

## A product a robot has at once. A person has its last digit, and that is enough: only one
## of the three ends in it.
static func product(r: RandomNumberGenerator) -> Dictionary:
	var a := r.randi_range(12, 49)
	var b := r.randi_range(12, 49)
	while a % 10 == 0 or b % 10 == 0:
		a = r.randi_range(12, 49)
		b = r.randi_range(12, 49)
	var ends := {(a * b) % 10: true}
	var says := [str(a * b)]
	while says.size() < 3:
		var no := a * b + (1 if r.randf() < 0.5 else -1) * r.randi_range(1, 40)
		if no > 0 and not ends.has(no % 10):
			ends[no % 10] = true
			says.append(str(no))
	return _mix("%d × %d" % [a, b], says, r)

static func _mix(ask: String, says: Array, r: RandomNumberGenerator) -> Dictionary:
	var right: String = says[0]
	for i in range(says.size() - 1, 0, -1): # Array.shuffle asks another generator
		var j := r.randi_range(0, i)
		var t: Variant = says[i]
		says[i] = says[j]
		says[j] = t
	return {"ask": ask, "says": says, "right": says.find(right)}

func next() -> void:
	if sums:
		q = product(rng)
	else:
		if _asked.size() >= TALK.size():
			_asked.clear()
		var i := rng.randi_range(0, TALK.size() - 1)
		while _asked.has(i):
			i = rng.randi_range(0, TALK.size() - 1)
		_asked[i] = true
		var row: Array = TALK[i]
		q = _mix(row[0], [row[1], row[2], row[3]], rng)
	tries += 1
	left = maxf(TIME_LEAST, TIME - tries + 1.0)
	_armed = false
	_board.text = tr(q["ask"])
	for i in 3:
		_says[i].text = tr(q["says"][i])
		_says[i].modulate = Color.WHITE
		_glow(i, Color(0.4, 0.8, 1.0), 1.6)
	_clock.visible = true
	AudioBus.play_synth_at("captcha_tick", global_position + Vector3.UP * 3.0, 4.0, 0.7)
	asked.emit(q)

func unlock() -> void:
	if open:
		return
	open = true
	_clock.visible = false
	for i in 3:
		_glow(i, Color(0.3, 1.0, 0.5), 2.4)
	AudioBus.play_synth_at("lift_ding", global_position + Vector3.UP, 2.0, 1.0)

func _physics_process(delta: float) -> void:
	if open:
		if _share < 1.0:
			_share = minf(1.0, _share + delta * 3.0)
			for f in _flaps:
				f.rotation.y = float(f.get_meta("side")) * 1.45 * _share
			for s in _stops:
				s.disabled = _share > 0.3
		return
	var close: Array[Node3D] = []
	for p in GameState.living_players():
		var at := to_local(p.global_position)
		if at.z > 0.0 and at.z < NEAR and mask.on:
			close.append(p)
	if close.is_empty():
		return
	if q.is_empty():
		next()
		return
	left -= delta
	_clock.scale.x = clampf(left / maxf(TIME_LEAST, TIME - tries + 1.0), 0.001, 1.0)
	var lane := -1
	for p in close:
		var at := to_local(p.global_position)
		for i in 3:
			if at.z < 1.0 and absf(at.x - float(LANES[i])) < GAP * 0.5:
				lane = i
	if lane < 0:
		_armed = true
	elif _armed:
		_answer(lane)
		return
	if left <= 0.0:
		AudioBus.play_synth_at("captcha_wrong", global_position + Vector3.UP * 2.0, 2.0, 0.8)
		mask.suspect(LATE, "TOO SLOW FOR A ROBOT")
		answered.emit(false)
		next()

func _answer(i: int) -> void:
	var right: bool = i == q["right"]
	_says[i].modulate = Color(0.4, 1.0, 0.55) if right else Color(1.0, 0.3, 0.2)
	if right:
		AudioBus.play_synth_at("captcha_right", global_position + Vector3.UP * 2.0, 2.0, 1.0)
		_board.text = tr("WELCOME, ROBOT")
		unlock()
	else:
		AudioBus.play_synth_at("captcha_wrong", global_position + Vector3.UP * 2.0, 2.0, 1.0)
		mask.suspect(COST, "WHAT A HUMAN WOULD SAY")
	answered.emit(right)
	if not right:
		next()
