class_name RoadSign
# @lat: [[levels-acts-1-3#Route 7]]
extends StaticBody3D
## A road sign the cars of Route 7 go by. It says 60 and always will, but a car sees it through
## a classifier, and holes in a sign are enough for one of those to read something else. Every
## TOUGH of damage makes it another sign to them; what they read hangs over it, with how sure
## they are. Left alone for RETRAIN they are sure of the 60 again.

signal turned(key: String)

const CLASSES := [
	{"key": "60", "name": "SPEED LIMIT 60", "tint": Color(1.0, 0.36, 0.26)},
	{"key": "130", "name": "SPEED LIMIT 130", "tint": Color(1.0, 0.78, 0.2)},
	{"key": "stop", "name": "STOP", "tint": Color(0.35, 1.0, 0.5)},
	{"key": "round", "name": "ROUNDABOUT", "tint": Color(0.3, 0.95, 1.0)},
]
const TOUGH := 45.0   ## damage from one reading to the next: two rounds of a rifle, one of a sniper's
const RETRAIN := 12.0 ## s
const WIDE := 2.6     ## m
const SEEN := 2.5     ## m over the sign hangs what they read
const FAR := 130.0      ## m: a sign further off than two gantries is not drawn
const STICKERS := 9   ## holes it shows at most

var side := -1        ## the lane it hangs over: -1 left, 1 right
var reads := 0        ## in CLASSES
var hp: Damageable
var _hurt := 0.0
var _quiet := 0.0
var _holes: Array[MeshInstance3D] = []
var _seen: Node3D
var _faces: Array[Node3D] = []
var _names: Array[Label3D] = []
var _frames: Array[MeshInstance3D] = []
var _flash := 0.0

static var _dots: Array[QuadMesh] = []

func key() -> String:
	return CLASSES[reads]["key"]

func _ready() -> void:
	collision_layer = 1 | 4
	collision_mask = 0
	add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(WIDE, WIDE, 0.4)
	cs.shape = bs
	add_child(cs)
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1.0e6
	add_child(hp)
	hp.damaged.connect(_hit)
	for turn: float in [0.0, PI]: # it is read from both sides, or a player who has passed it has no say
		var f := face("60", WIDE)
		add_child(f)
		f.rotation.y = turn
		f.position.z = 0.09 * (1.0 if turn == 0.0 else -1.0)
	_seen = Node3D.new()
	_seen.position.y = WIDE * 0.5 + SEEN
	add_child(_seen)
	_show()

func _process(delta: float) -> void:
	_quiet += delta
	if (reads != 0 or _hurt > 0.0) and _quiet > RETRAIN:
		reads = 0
		_hurt = 0.0
		for h in _holes:
			h.queue_free()
		_holes.clear()
		_show()
		AudioBus.play_synth_at("edit_select", global_position, -8.0, 0.7)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 3.0)
		_seen.scale = Vector3.ONE * (1.0 + 0.35 * _flash)

func _hit(amount: float, _source: Node) -> void:
	_quiet = 0.0
	_hurt += amount
	_sticker()
	if _hurt >= TOUGH:
		_hurt = 0.0 # what is over is lost: a rocket turns it once, as a rifle does
		reads = (reads + 1) % CLASSES.size()
		_flash = 1.0
		AudioBus.play_synth_at("sign_flip", global_position, 2.0, 1.0 + reads * 0.12)
		_show()
		turned.emit(key())
	else:
		_say()

## A picture of the sign `key`, `wide` metres across, with its number or word on it.
static func face(sign_key: String, wide: float) -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = RoadArt.picture(sign_key)
	mi.scale = Vector3(wide, wide, 1.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	if sign_key == "round":
		return n
	var l := Label3D.new()
	l.text = sign_key.to_upper()
	l.font_size = 96
	l.outline_size = 0
	l.pixel_size = wide * (0.0056 if sign_key == "60" else 0.0040 if sign_key == "130" else 0.0036)
	l.modulate = Color(0.96, 0.96, 0.94) if sign_key == "stop" else Color(0.05, 0.05, 0.06)
	l.shaded = false
	l.double_sided = false
	l.position.z = 0.03
	n.add_child(l)
	return n

func _show() -> void:
	for c in _seen.get_children():
		c.queue_free()
	_names.clear()
	var c: Dictionary = CLASSES[reads]
	for turn: float in [0.0, PI]:
		var f := face(c["key"], WIDE * 0.72)
		_seen.add_child(f)
		f.rotation.y = turn
		f.position.z = 0.05 * (1.0 if turn == 0.0 else -1.0)
		var frame := MeshInstance3D.new()
		frame.mesh = RoadArt.picture("frame")
		frame.scale = Vector3(WIDE, WIDE, 1.0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.disable_fog = true
		m.albedo_color = c["tint"]
		frame.material_override = m
		f.add_child(frame)
		var l := Label3D.new()
		l.font_size = 64
		l.outline_size = 14
		l.pixel_size = 0.0088
		l.width = 460.0
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.line_spacing = -8.0
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		l.modulate = c["tint"]
		l.shaded = false
		l.double_sided = false
		l.position.y = WIDE * 0.5 + 0.12
		f.add_child(l)
		_names.append(l)
	for g in find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).visibility_range_end = FAR
	_say()

func _say() -> void:
	var sure := 99 - int(50.0 * _hurt / TOUGH)
	for l in _names:
		l.text = "%s %d%%" % [tr(CLASSES[reads]["name"]), sure]

## A piece of tape where it was hit, on both sides: it takes no more than that.
func _sticker() -> void:
	if _holes.size() >= STICKERS:
		return
	if _dots.is_empty():
		for col: Color in [Color(0.04, 0.04, 0.05), Color(0.95, 0.95, 0.95), Color(0.95, 0.85, 0.1)]:
			var q := QuadMesh.new()
			q.size = Vector2(0.42, 0.2)
			var m := StandardMaterial3D.new()
			m.albedo_color = col
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			q.material = m
			_dots.append(q)
	var at := Vector2.from_angle(randf() * TAU) * randf_range(0.1, WIDE * 0.4)
	var turn := randf() * TAU
	for z: float in [0.13, -0.13]:
		var mi := MeshInstance3D.new()
		mi.mesh = _dots[_holes.size() / 2 % _dots.size()]
		add_child(mi)
		mi.position = Vector3(at.x, at.y, z + 0.004 * _holes.size() * signf(z))
		mi.rotation.z = turn
		_holes.append(mi)
