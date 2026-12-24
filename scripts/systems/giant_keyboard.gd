class_name GiantKeyboard
# @lat: [[level-system#The Air Gap]]
extends Node3D
## A keyboard for somebody 1.8 cm tall: 61 keys, 2.4 m apart, and a password to
## type by JUMPING on them. A walk across the caps presses nothing; a landing
## presses the one under your feet. The right letter counts, a wrong one costs
## the letter before it and brings `typo_squad`, and ENTER signs in. The note
## with the password hangs on the coffee mug (DeskSet): until somebody has seen
## it the task asks for it. After `hint_after()` seconds without a letter the
## next key lights up and carries the waypoint.
##
## The task is "type_keys" (level_builder `_activate_task`). tests/desk_controls_probe.

signal key_pressed(label: String)   ## any key, typing or not
signal typed(count: int)            ## a right letter; `count` so far
signal typo(label: String)          ## a wrong one
signal accepted                     ## ENTER on a whole password

const PITCH := 2.4      ## key spacing, one unit of the layout
const GAP := 0.3        ## between caps (looks only)
const CAP_Y := 1.5      ## the caps' tops: ground level of the board
const PLATE_Y := 0.9    ## the lit plate under them
const TRAVEL := 0.3     ## how far a pressed key goes down
const STOMP_VY := 4.2   ## m/s down at touchdown that counts as a press; a hop lands at 7.5
const TYPO_COOLDOWN := 6.0

## The layout, a row at a time: [legend, width in units]. Every row is 15 units.
const ROWS := [
	[["ESC", 1.0], ["1", 1.0], ["2", 1.0], ["3", 1.0], ["4", 1.0], ["5", 1.0], ["6", 1.0], ["7", 1.0],
		["8", 1.0], ["9", 1.0], ["0", 1.0], ["-", 1.0], ["=", 1.0], ["BKSP", 2.0]],
	[["TAB", 1.5], ["Q", 1.0], ["W", 1.0], ["E", 1.0], ["R", 1.0], ["T", 1.0], ["Y", 1.0], ["U", 1.0],
		["I", 1.0], ["O", 1.0], ["P", 1.0], ["[", 1.0], ["]", 1.0], ["\\", 1.5]],
	[["CAPS", 1.75], ["A", 1.0], ["S", 1.0], ["D", 1.0], ["F", 1.0], ["G", 1.0], ["H", 1.0], ["J", 1.0],
		["K", 1.0], ["L", 1.0], [";", 1.0], ["'", 1.0], ["ENTER", 2.25]],
	[["SHIFT", 2.25], ["Z", 1.0], ["X", 1.0], ["C", 1.0], ["V", 1.0], ["B", 1.0], ["N", 1.0], ["M", 1.0],
		[",", 1.0], [".", 1.0], ["/", 1.0], ["SHIFT", 2.75]],
	[["CTRL", 1.25], ["META", 1.25], ["ALT", 1.25], ["", 6.25], ["ALT", 1.25], ["FN", 1.25], ["MENU", 1.25], ["CTRL", 1.25]],
]
## Keys that type nothing: no letter, no typo.
const SILENT := ["", "ESC", "TAB", "CAPS", "SHIFT", "CTRL", "META", "ALT", "FN", "MENU", "BKSP"]

const GLOW := preload("res://shaders/key_glow.gdshader")

var task_id := "login"
var text := ""              ## the password, upper case
var progress := 0
var live := false           ## the task is on and the password not in yet
var note_read := false
var typo_squad := Callable() ## called on a typo, at most once per TYPO_COOLDOWN
var keys: Array[Dictionary] = [] ## {label, rect (local x/z), key, cap, mat}

var _air := {}              ## player id -> fastest fall since it left the ground (0 on it)
var _since := 0.0           ## s since the last right letter
var _typo_cd := 0.0
var _hinted := -1
var _marker: Node3D         ## the waypoint, on the next key once it is hinted
var _glow_mat: ShaderMaterial
var _wake := 0.25

static var _cap_mat: StandardMaterial3D
static var _mod_mat: StandardMaterial3D

func size() -> Vector2:
	return Vector2(15.0 * PITCH, ROWS.size() * PITCH)

## Build the board; its bodies go under `nav` so robots path across the caps.
func build(nav: Node3D) -> void:
	add_to_group("giant_keyboard")
	var sz := size()
	if _cap_mat == null:
		_cap_mat = _mat(Color(0.82, 0.8, 0.74), 0.55)
		_mod_mat = _mat(Color(0.32, 0.33, 0.37), 0.55)
	var shell := _mat(Color(0.12, 0.12, 0.14), 0.4)
	# The case: a tub with a rim a little lower than the caps.
	_box(self, Vector3(0, PLATE_Y * 0.5, 0), Vector3(sz.x + 1.4, PLATE_Y, sz.y + 1.4), shell)
	for s: float in [-1.0, 1.0]:
		_box(self, Vector3(0, 0.66, s * (sz.y * 0.5 + 0.45)), Vector3(sz.x + 1.4, 1.32, 0.5), shell)
		_box(self, Vector3(s * (sz.x * 0.5 + 0.45), 0.66, 0), Vector3(0.5, 1.32, sz.y + 1.4), shell)
	var plate := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = sz
	plate.mesh = pm
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW
	plate.material_override = _glow_mat
	plate.position.y = PLATE_Y + 0.01
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plate)
	# One still body for the whole board. The caps only LOOK pressed: a key that
	# moved its collision came back up through the feet that pressed it.
	var bed := StaticBody3D.new()
	bed.name = "KeyboardBed"
	bed.collision_layer = 1
	bed.collision_mask = 0
	bed.add_to_group("surf_metal")
	for box: Vector3 in [Vector3(sz.x + 1.4, 1.32, sz.y + 1.4), Vector3(sz.x, CAP_Y, sz.y)]:
		var bs := BoxShape3D.new()
		bs.size = box
		var bc := CollisionShape3D.new()
		bc.shape = bs
		bc.position.y = box.y * 0.5
		bed.add_child(bc)
	nav.add_child(bed)
	bed.global_position = global_position
	var z := -sz.y * 0.5
	for row in ROWS:
		var x := -sz.x * 0.5
		for k in row:
			var w: float = float(k[1]) * PITCH
			_add_key(String(k[0]), Rect2(x, z, w, PITCH))
			x += w
		z += PITCH
	_marker = Node3D.new()
	_marker.name = "NextKey"
	add_child(_marker)

func _add_key(label: String, r: Rect2) -> void:
	var c := r.get_center()
	var key := Node3D.new()
	key.position = Vector3(c.x, CAP_Y, c.y)
	add_child(key)
	var cap := MeshInstance3D.new()
	var bm := BeveledBoxMesh.new()
	bm.size = Vector3(r.size.x - GAP, 0.62, r.size.y - GAP)
	bm.bevel = 0.14
	cap.mesh = bm
	cap.position.y = -0.31
	var base := _mod_mat if (label in SILENT and label != "") or label == "ENTER" else _cap_mat
	cap.material_override = base
	key.add_child(cap)
	if label != "":
		var l := Label3D.new()
		l.text = label
		l.font_size = 96
		l.pixel_size = 0.0125 if label.length() == 1 else 0.0062
		l.outline_size = 0
		l.modulate = Color(0.1, 0.1, 0.12) if base == _cap_mat else Color(0.92, 0.92, 0.95)
		l.rotation.x = -PI * 0.5
		l.position = Vector3(0, 0.012, 0.0)
		l.double_sided = false
		key.add_child(l)
	keys.append({"label": label, "rect": r, "key": key, "cap": cap, "mat": base})

func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _box(parent: Node3D, at: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BeveledBoxMesh.new()
	bm.size = sz
	bm.bevel = 0.08
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)

# ---------- the task ----------

func arm(password: String, id: String) -> void:
	text = password.to_upper()
	task_id = id
	live = true
	progress = 0
	_since = 0.0
	_wake = 1.0
	_relabel()

## Somebody has seen the note.
func read_note() -> void:
	if note_read:
		return
	note_read = true
	_since = 0.0
	if live:
		_marker.add_to_group("objective")
		_marker.position = Vector3(0, CAP_Y + 1.0, 0)
	_relabel()

func expected() -> String:
	return text[progress] if progress < text.length() else "ENTER"

func _relabel() -> void:
	if not live:
		return
	if not note_read:
		GameState.relabel_task(task_id, tr("Find the night shift's password. Somebody always writes it down"))
		return
	var shown := ""
	for i in text.length():
		shown += (text[i] if i < progress else "_") + " "
	if progress >= text.length():
		GameState.relabel_task(task_id, tr("Jump on ENTER"))
	else:
		GameState.relabel_task(task_id, tr("Jump on the keys to type %s:  %s") % [text, shown.strip_edges()])

## Seconds without a right letter before the next key shows itself.
static func hint_after() -> float:
	return [0.5, 6.0, 12.0][clampi(GameState.difficulty, 0, 2)]

# ---------- feet ----------

## The key under a local point, or {} off the board.
func key_at(x: float, z: float) -> Dictionary:
	for k in keys:
		if (k["rect"] as Rect2).has_point(Vector2(x, z)):
			return k
	return {}

## World centre of the first key with this legend, at cap height.
func key_position(label: String) -> Vector3:
	for k in keys:
		if k["label"] == label:
			var c: Vector2 = (k["rect"] as Rect2).get_center()
			return to_global(Vector3(c.x, CAP_Y, c.y))
	return global_position

func _physics_process(delta: float) -> void:
	_typo_cd = maxf(0.0, _typo_cd - delta)
	_glow_mat.set_shader_parameter("wake", _wake)
	for p in GameState.living_players():
		_track(p)
	if not live or not note_read:
		return
	_since += delta
	if _since >= hint_after() and _hinted != progress:
		_hint(progress)

## A landing presses the key under it. The fall is read off the tick before the
## touchdown, since the landing zeroes it.
func _track(p: Node3D) -> void:
	var id := p.get_instance_id()
	if not (p as CharacterBody3D).is_on_floor():
		_air[id] = maxf(float(_air.get(id, 0.0)), -(p as CharacterBody3D).velocity.y)
		return
	_touch(p)

## Feet on the board after a fall of `_air` m/s.
func _touch(p: Node3D) -> void:
	var id := p.get_instance_id()
	var fell: float = _air.get(id, 0.0)
	_air[id] = 0.0
	if fell < STOMP_VY:
		return
	var at := to_local(p.global_position)
	if absf(at.y - CAP_Y) > 0.6:
		return
	var k := key_at(at.x, at.z)
	if not k.is_empty():
		p.call("shake", 0.1)
		press(k)

func press(k: Dictionary) -> void:
	_dip(k)
	var label: String = k["label"]
	key_pressed.emit(label)
	if not live or label in SILENT:
		return
	if label == expected():
		_right()
	elif note_read or label != "ENTER":
		_wrong(label)

func _right() -> void:
	if not note_read:
		read_note() # guessed it, or remembered it from last time
	_since = 0.0
	_unhint()
	if progress >= text.length():
		live = false
		_marker.remove_from_group("objective")
		AudioBus.play_synth_at("victory", global_position, -2.0, 1.2)
		accepted.emit()
		GameState.complete_task(task_id)
		return
	progress += 1
	AudioBus.play_synth_at("pickup_ammo", global_position, 0.0, 0.8 + 0.07 * progress)
	typed.emit(progress)
	_relabel()

func _wrong(label: String) -> void:
	progress = maxi(0, progress - 1)
	_since = 0.0
	_unhint()
	AudioBus.play_synth_ui("empty_click", 0.0, 0.5)
	AudioBus.play_synth_at("radio_static", global_position, 0.0, 0.8)
	typo.emit(label)
	_relabel()
	GameState.teach_once("typo", GameState.MECHANIC_HINTS["typo"])
	var red := create_tween()
	red.tween_method(func(v: float) -> void: _glow_mat.set_shader_parameter("alarm", v), 1.0, 0.0, 1.4)
	if _typo_cd <= 0.0 and typo_squad.is_valid():
		_typo_cd = TYPO_COOLDOWN
		typo_squad.call()

func _dip(k: Dictionary) -> void:
	var key: Node3D = k["key"]
	AudioBus.play_synth_at("footstep", key.global_position, 6.0, 0.55)
	AudioBus.play_synth_at("impact_metal", key.global_position, -9.0, 1.9)
	var tw := key.create_tween()
	tw.tween_property(key, "position:y", CAP_Y - TRAVEL, 0.05)
	tw.tween_property(key, "position:y", CAP_Y, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

# ---------- the hint ----------

func _hint(i: int) -> void:
	_unhint()
	_hinted = i
	for k in keys:
		if k["label"] == expected():
			var m := (k["mat"] as StandardMaterial3D).duplicate() as StandardMaterial3D
			m.emission_enabled = true
			m.emission = Color(0.25, 1.0, 0.55)
			(k["cap"] as MeshInstance3D).material_override = m
			var tw := (k["cap"] as Node).create_tween().set_loops()
			tw.tween_property(m, "emission_energy_multiplier", 1.6, 0.5)
			tw.tween_property(m, "emission_energy_multiplier", 0.35, 0.5)
			k["tween"] = tw
			var c: Vector2 = (k["rect"] as Rect2).get_center()
			_marker.position = Vector3(c.x, CAP_Y + 1.0, c.y)
			return

func _unhint() -> void:
	_hinted = -1
	for k in keys:
		if k.has("tween"):
			(k["tween"] as Tween).kill()
			k.erase("tween")
			(k["cap"] as MeshInstance3D).material_override = k["mat"]
	_marker.position = Vector3(0, CAP_Y + 1.0, 0)
