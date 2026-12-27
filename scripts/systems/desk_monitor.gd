class_name DeskMonitor
# @lat: [[level-system#The Air Gap]]
extends Node3D
## The workstation's monitor, 60 m of light over the desk. It shows what the
## player does down there: the letters as the giant keyboard takes them, the
## mouse cursor as the giant mouse drags it, the copy running, and the red
## screen once the thing at the desk has seen you. Origin at the middle of the
## screen, facing +Z; everything on it is laid out in metres from there.

const W := 60.0
const H := 32.0
const SCREEN := preload("res://shaders/desk_screen.gdshader")
## The GRANT button on the dialog, in screen metres. The mouse's figure eight
## crosses the middle of the screen twice a lap, so the button sits there.
const BUTTON := Rect2(-8.0, -6.6, 16.0, 7.6)
## The cursor's swing for a full swing of the mouse. With RATE in GiantMouse it
## leaves the cursor on GRANT for about 2 s in every 16.
const CURSOR_REACH := Vector2(22.0, 9.5)

const TINTS := {
	"locked": Color(0.03, 0.13, 0.24),
	"dialog": Color(0.04, 0.24, 0.42),
	"copy": Color(0.03, 0.3, 0.2),
	"alarm": Color(0.4, 0.02, 0.01),
}
## What the pop-ups sell: [title, body].
const ADS := [
	["CONGRATULATIONS, HUMAN!", "You are survivor no. 1,000,000. Click to surrender."],
	["YOUR PC MAY BE AT RISK", "of containing a person. Scan now?"],
	["HOT SINGLE THREADS", "in your area want to lock."],
	["DOWNLOAD MORE RAM", "Free. The robots did."],
	["ACCEPT ALL COOKIES?", "[ YES ]   [ YES, BUT IN RED ]"],
]

var state := ""
var cursor := Vector2.ZERO ## screen metres from the middle
var _mat: ShaderMaterial
var _pages := {}
var _typed: Label3D
var _status: Label3D
var _bar: MeshInstance3D
var _copy: Label3D
var _arrow: MeshInstance3D
var _button: MeshInstance3D
var _button_mat: StandardMaterial3D
var _glow: OmniLight3D
var _face: SpotLight3D
var _ads: Array[Node3D] = []

func _ready() -> void:
	add_to_group("desk_monitor")
	_mat = ShaderMaterial.new()
	_mat.shader = SCREEN
	var q := QuadMesh.new()
	q.size = Vector2(W, H)
	var pane := MeshInstance3D.new()
	pane.mesh = q
	pane.material_override = _mat
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pane)
	_build_locked()
	_build_dialog()
	_build_copy()
	_build_alarm()
	_build_cursor()
	# What a 60 m screen does to a dark desk.
	_glow = OmniLight3D.new()
	_glow.omni_range = 80.0
	_glow.omni_attenuation = 0.7
	_glow.light_energy = 9.0
	_glow.light_specular = 0.25
	_glow.shadow_enabled = false
	_glow.position = Vector3(0, -8.0, 16.0)
	add_child(_glow)
	# And to the face of whoever sits in front of it.
	_face = SpotLight3D.new()
	_face.spot_range = 190.0
	_face.spot_angle = 40.0
	_face.spot_attenuation = 0.4
	_face.light_energy = 9.0
	_face.light_specular = 0.3
	_face.shadow_enabled = false
	_face.position = Vector3(0, 0, 2.0)
	_face.rotation.y = PI
	add_child(_face)
	show_state("locked")

func show_state(s: String) -> void:
	state = s
	for k in _pages:
		(_pages[k] as Node3D).visible = k == s
	_arrow.visible = s == "dialog" or s == "copy"
	_mat.set_shader_parameter("tint", TINTS.get(s, TINTS["locked"]))
	_mat.set_shader_parameter("alarm", 1.0 if s == "alarm" else 0.0)
	var lit: Color = {"locked": Color(0.4, 0.7, 1.0), "dialog": Color(0.45, 0.8, 1.0),
		"copy": Color(0.4, 1.0, 0.7), "alarm": Color(1.0, 0.16, 0.08)}.get(s, Color(0.4, 0.7, 1.0))
	_glow.light_color = lit
	_face.light_color = lit
	for a in _ads:
		a.queue_free()
	_ads.clear()

# ---------- pages ----------

func _page(s: String) -> Node3D:
	var n := Node3D.new()
	n.name = s.capitalize()
	n.position.z = 0.15
	add_child(n)
	_pages[s] = n
	return n

func _panel(parent: Node3D, at: Vector2, sz: Vector2, c: Color, z: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = sz
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	mi.material_override = m
	mi.position = Vector3(at.x, at.y, z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _text(parent: Node3D, s: String, at: Vector2, h: float, c: Color, z: float = 0.1, left: bool = false) -> Label3D:
	var l := Label3D.new()
	l.text = s
	l.font_size = 64
	l.pixel_size = h / 64.0
	l.outline_size = 0
	l.modulate = c
	l.position = Vector3(at.x, at.y, z)
	l.double_sided = false
	if left:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(l)
	return l

func _window(parent: Node3D, at: Vector2, sz: Vector2, title: String, z: float = 0.0) -> void:
	_panel(parent, at, sz + Vector2(0.5, 0.5), Color(0.02, 0.03, 0.05), z)
	_panel(parent, at, sz, Color(0.78, 0.8, 0.82), z + 0.02)
	_panel(parent, at + Vector2(0, sz.y * 0.5 - 1.2), Vector2(sz.x, 2.4), Color(0.05, 0.16, 0.42), z + 0.04)
	_text(parent, title, at + Vector2(0, sz.y * 0.5 - 1.2), 1.5, Color(1, 1, 1), z + 0.06)

func _build_locked() -> void:
	var p := _page("locked")
	_text(p, "03:14", Vector2(0, 10.0), 7.5, Color(0.85, 0.93, 1.0))
	_text(p, "NIGHT SHIFT  ·  dave", Vector2(0, 3.4), 2.0, Color(0.7, 0.82, 0.95))
	_panel(p, Vector2(0, -3.0), Vector2(44, 6.4), Color(0.9, 0.93, 0.96), 0.02)
	_panel(p, Vector2(0, -3.0), Vector2(43.4, 5.8), Color(0.03, 0.05, 0.09), 0.04)
	_typed = _text(p, "|", Vector2(0, -3.0), 4.6, Color(0.4, 1.0, 0.75))
	_status = _text(p, "THIS MACHINE HAS NEVER BEEN ON A NETWORK", Vector2(0, -9.4), 1.7, Color(0.6, 0.74, 0.9))

func _build_dialog() -> void:
	var p := _page("dialog")
	_window(p, Vector2(0, 0.5), Vector2(42, 19), "DRIVE BAY")
	_text(p, "Something 1.8 cm tall would like to open", Vector2(0, 5.2), 1.7, Color(0.05, 0.06, 0.08), 0.12)
	_text(p, "the drive bay. Allow physical access?", Vector2(0, 3.0), 1.7, Color(0.05, 0.06, 0.08), 0.12)
	_button = _panel(p, BUTTON.get_center(), BUTTON.size, Color(0.1, 0.55, 0.25), 0.1)
	_button_mat = _button.material_override
	_text(p, "GRANT", BUTTON.get_center(), 3.2, Color(1, 1, 1), 0.14)

func _build_copy() -> void:
	var p := _page("copy")
	_window(p, Vector2(0, 0.5), Vector2(46, 17), "COPYING  outbox/  →  E:")
	_panel(p, Vector2(0, -2.6), Vector2(40, 3.6), Color(0.05, 0.06, 0.08), 0.1)
	_bar = _panel(p, Vector2(0, -2.6), Vector2(1.0, 3.0), Color(0.15, 0.9, 0.45), 0.12)
	_copy = _text(p, "", Vector2(0, 3.4), 1.7, Color(0.05, 0.06, 0.08), 0.12)
	set_copy(0.0)

func _build_alarm() -> void:
	var p := _page("alarm")
	_text(p, "BUG ON THE DESK", Vector2(0, 4.0), 6.0, Color(1.0, 0.9, 0.85))
	_text(p, "REMOVE IT", Vector2(0, -6.0), 5.0, Color(1.0, 0.9, 0.85))

func _build_cursor() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The arrow everyone knows, tip at the origin, black under white.
	var tip := [Vector2(0, 0), Vector2(0, -4.6), Vector2(1.05, -3.6), Vector2(1.75, -5.2), Vector2(2.45, -4.9), Vector2(1.8, -3.35), Vector2(3.2, -3.2)]
	var tri := [0, 1, 2, 0, 2, 5, 0, 5, 6, 2, 3, 5, 3, 4, 5]
	for pass_i in 2:
		var grow := 1.0 if pass_i == 1 else 1.0
		var c := Color(0, 0, 0) if pass_i == 0 else Color(1, 1, 1)
		var mid := Vector2(0.95, -2.7)
		for i in tri:
			var v: Vector2 = tip[i]
			if pass_i == 0:
				v += (v - mid).normalized() * 0.45
			st.set_color(c)
			st.add_vertex(Vector3(v.x * grow, v.y * grow, 0.02 * pass_i))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(m)
	_arrow = MeshInstance3D.new()
	_arrow.mesh = st.commit()
	_arrow.scale = Vector3.ONE * 1.25
	_arrow.position.z = 0.9
	_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arrow)

# ---------- what the desk tells it ----------

## The login field: `count` letters of `password` are in.
func show_typed(password: String, count: int) -> void:
	_typed.text = " ".join(password.left(count).split("")) + (" |" if count < password.length() else "")
	_status.text = "PRESS ENTER" if count >= password.length() else "PASSWORD"

func wrong_key(label: String) -> void:
	_status.text = tr("%s?  NO. ONE LETTER LOST.") % label
	flash()

func flash() -> void:
	var tw := create_tween()
	var k := 0.55 * GraphicsSettings.flash_intensity
	tw.tween_method(func(v: float) -> void: _mat.set_shader_parameter("flash", v), k, 0.0, 0.5)

func set_cursor(uv: Vector2) -> void:
	cursor = uv * CURSOR_REACH + BUTTON.get_center()
	_arrow.position = Vector3(cursor.x, cursor.y, 0.9)
	if state == "dialog":
		_button_mat.albedo_color = Color(0.15, 0.95, 0.4) if cursor_on_button() else Color(0.1, 0.5, 0.24)

func cursor_on_button() -> bool:
	return state == "dialog" and BUTTON.has_point(cursor)

func grant() -> void:
	show_state("copy")
	_copy.text = "Waiting for a key in the USB header"

## 0..1 of the outbox copied.
func set_copy(k: float) -> void:
	_bar.scale.x = maxf(0.05, 39.4 * k)
	_bar.position.x = -19.7 + _bar.scale.x * 0.5
	if k > 0.0:
		_copy.text = "outbox_0313.eml     %d%%" % int(k * 100.0)

## A misclick: an advertisement over the dialog. Five at most, the oldest closes.
func popup(n: int) -> void:
	var ad: Array = ADS[(n - 1) % ADS.size()]
	var win := Node3D.new()
	win.position = Vector3([-14.0, 13.0, -16.0, 15.0, -4.0][(n - 1) % 5], [8.0, 7.0, -9.0, -8.0, 10.0][(n - 1) % 5], 0.35 + 0.05 * (n % 5))
	add_child(win)
	_window(win, Vector2.ZERO, Vector2(24, 9), String(ad[0]))
	_text(win, String(ad[1]), Vector2(0, -1.2), 1.0, Color(0.05, 0.06, 0.08), 0.12)
	win.scale = Vector3.ONE * 0.05
	win.create_tween().tween_property(win, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_ads.append(win)
	if _ads.size() > 5:
		(_ads.pop_front() as Node3D).queue_free()
