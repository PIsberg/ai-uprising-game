class_name GazePanel
extends Control
## What the Construct's model has seen last, and so what it makes more of (ForgetfulWorld): a bar
## with a share for each style and one for the noise, the word for the largest, and a pin for each
## cell that can be held.

const WIDE := 236.0
const TALL := 74.0
const INK := Color(0.93, 0.96, 1.0)

var _title: Label
var _word: Label
var _style := PackedFloat32Array([1.0, 0.0, 0.0, 0.0])
var _noise := 0.0
var _held := 0
var _most := 3

func _init() -> void:
	name = "GazePanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _label(13, Color(INK, 0.7), Vector2(-WIDE + 10.0, 3))
	_word = _label(17, INK, Vector2(-WIDE + 10.0, 42))

func _label(size_px: int, ink: Color, at: Vector2) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", ink)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 5)
	l.position = at
	add_child(l)
	return l

func place(right: float) -> void:
	anchor_left = right
	anchor_right = right
	offset_left = -18.0
	offset_right = -18.0
	offset_top = 262.0
	offset_bottom = 262.0

func show_gaze(style: PackedFloat32Array, noise: float, held: int, most: int) -> void:
	_style = style.duplicate()
	_noise = clampf(noise, 0.0, 1.0)
	_held = held
	_most = most
	var best := 0
	for i in _style.size():
		if _style[i] > _style[best]:
			best = i
	_title.text = tr("IT DREAMS OF")
	_word.text = tr("NOISE") if _noise > 0.6 else tr(ForgetfulWorld.WORDS[best])
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(-WIDE, 0, WIDE, TALL), Color(0.02, 0.05, 0.08, 0.62))
	var x := -WIDE + 10.0
	var all := WIDE - 20.0
	for i in _style.size():
		var w := all * _style[i] * (1.0 - _noise)
		draw_rect(Rect2(x, 23, w, 14), ForgetfulWorld.TINTS[i])
		x += w
	var right := -10.0
	while x < right - 0.5: # the noise, in squares
		var w := minf(7.0, right - x)
		draw_rect(Rect2(x, 23, w, 7), ForgetfulWorld.NOISE_TINT)
		draw_rect(Rect2(x, 30, w, 7), ForgetfulWorld.NOISE_TINT.darkened(0.45))
		x += 7.0
		if x >= right - 0.5:
			break
		w = minf(7.0, right - x)
		draw_rect(Rect2(x, 23, w, 7), ForgetfulWorld.NOISE_TINT.darkened(0.45))
		draw_rect(Rect2(x, 30, w, 7), ForgetfulWorld.NOISE_TINT)
		x += 7.0
	for i in _most:
		var r := Rect2(-10.0 - 22.0 * (_most - i), 48, 16, 16)
		if i < _held:
			draw_rect(r, ForgetfulWorld.PIN)
		else:
			draw_rect(r, Color(ForgetfulWorld.PIN, 0.55), false, 2.0)
