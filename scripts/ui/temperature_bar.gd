# @lat: [[level-system#Temperature]]
class_name TemperatureBar
extends Control
## The forge's temperature as a player sees it: the slider of a model's playground, with the two
## ends marked where its robots change (Temperature). (tests/temperature_probe, tests/temperature_shot)

const WIDE := 300.0
const COLD := Color(0.45, 0.8, 1.0)
const HOT := Color(1.0, 0.42, 0.14)
const PLAIN := Color(0.86, 0.88, 0.86)

var word: Label
var _shown := 1.0
var _beat := 0.0

func _init() -> void:
	name = "TemperatureBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	word = Label.new()
	word.position = Vector2(-WIDE * 0.5 - 60.0, -34)
	word.size = Vector2(WIDE + 120.0, 26)
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	word.add_theme_font_size_override("font_size", 17)
	word.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	word.add_theme_constant_override("outline_size", 7)
	add_child(word)

func place(across: float) -> void:
	anchor_left = across
	anchor_right = across
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_top = -236.0
	offset_bottom = -236.0

static func tint_of(t: float) -> Color:
	if t < 1.0:
		return PLAIN.lerp(COLD, smoothstep(0.9, Temperature.COLD, t))
	return PLAIN.lerp(HOT, smoothstep(1.1, Temperature.HOT, t))

func show_value(t: float, says: String, beat: float) -> void:
	_shown = t
	_beat = beat
	word.text = says
	word.modulate = tint_of(t)
	queue_redraw()

func _draw() -> void:
	var a := Vector2(-WIDE * 0.5, 0)
	var x := func(t: float) -> Vector2: return a + Vector2(WIDE * t / Temperature.MOST, 0)
	draw_line(a + Vector2(-2, 0), a + Vector2(WIDE + 2, 0), Color(0, 0, 0, 0.6), 8.0)
	draw_line(a, a + Vector2(WIDE, 0), Color(0.5, 0.52, 0.52, 0.7), 3.0)
	draw_line(a, x.call(Temperature.COLD), Color(COLD, 0.8), 3.0)
	draw_line(x.call(Temperature.HOT), a + Vector2(WIDE, 0), Color(HOT, 0.8), 3.0)
	var knob: Vector2 = x.call(_shown)
	draw_circle(knob, 10.0 + _beat * 7.0, Color(0, 0, 0, 0.6))
	draw_circle(knob, 7.5 + _beat * 6.0, tint_of(_shown))
