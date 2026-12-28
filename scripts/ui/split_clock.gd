# @lat: [[level-system#The Training Loop]]
# @lat: [[level-system#Cold Fronts]]
class_name SplitClock
extends CanvasLayer
## A clock for each player in the middle of their half of the screen, above the
## meters and the subtitles and below the crosshair: digits, a bar and a line under
## it. Under the clocks lies the tape-tear wipe that covers a jump in time
## (TimeSlip, EpochLoop).

const WIPE := preload("res://shaders/time_slip_wipe.gdshader")
const BAR_W := 200.0

var faces: Array = []  ## one per player: {box, digits, bar, hint, note}
var wipe: ColorRect
var wiped := 1.0       ## 0..1 through the wipe, 1 when there is none

func _init() -> void:
	layer = 5
	wipe = ColorRect.new()
	wipe.set_anchors_preset(Control.PRESET_FULL_RECT)
	wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = WIPE
	wipe.material = m
	wipe.visible = false
	add_child(wipe)

func start_wipe(tint: Color) -> void:
	wiped = 0.0
	wipe.material.set_shader_parameter("tint", tint)

## `warning` 0..1 shakes the edges of the picture before a jump nobody asked for.
func tick(delta: float, warning: float = 0.0) -> void:
	visible = GameState.current_state == GameState.State.PLAYING
	fit()
	wiped = minf(1.0, wiped + delta / 0.55)
	wipe.visible = wiped < 1.0 or warning > 0.0
	if wipe.visible:
		wipe.material.set_shader_parameter("progress", wiped)
		wipe.material.set_shader_parameter("warning", warning)
		wipe.material.set_shader_parameter("flash", GraphicsSettings.flash_intensity)

func fit() -> void:
	var n := maxi(1, GameState.players().size())
	if faces.size() == n:
		return
	for f in faces:
		f["box"].queue_free()
	faces.clear()
	for i in n:
		faces.append(_build_face((float(i) + 0.5) / float(n)))

func _build_face(across: float) -> Dictionary:
	var box := Control.new()
	box.anchor_left = across
	box.anchor_right = across
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var digits := _label(box, Rect2(-160, -348, 320, 44), 32)
	var back := ColorRect.new()
	back.color = Color(0, 0, 0, 0.45)
	back.position = Vector2(-BAR_W * 0.5, -302)
	back.size = Vector2(BAR_W, 5)
	box.add_child(back)
	var bar := ColorRect.new()
	bar.position = back.position
	bar.size = back.size
	box.add_child(bar)
	var hint := _label(box, Rect2(-320, -294, 640, 26), 16)
	return {"box": box, "digits": digits, "bar": bar, "hint": hint, "note": 0.0}

func _label(parent: Control, r: Rect2, px: int) -> Label:
	var l := Label.new()
	l.position = r.position
	l.size = r.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l

func show_face(i: int, digits: String, col: Color, share: float) -> void:
	var f: Dictionary = faces[i]
	f["digits"].text = digits
	f["digits"].modulate = col
	f["bar"].color = col
	f["bar"].size.x = BAR_W * clampf(share, 0.0, 1.0)

## "[T]" and the like as the key or button this player has: the HUD's own swap
## (loaded late: its scripts reach back here through the player). Player two is
## always on a pad, whatever player one last touched.
static func keys(text: String, on_pad: bool = false) -> String:
	var hud := load("res://scripts/ui/hud.gd") as Script
	var was = hud.get("pad_active")
	if on_pad:
		hud.set("pad_active", true)
	var out: String = hud.call("fill_keys", text)
	hud.set("pad_active", was)
	return out
