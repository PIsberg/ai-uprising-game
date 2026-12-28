class_name LossPlot
# @lat: [[levels-act-5#The Loss Landscape]]
extends Control
## A player's loss while they come down The Loss Landscape, the way a training run is watched:
## a curve on the right of the screen, its last value, and the speed as the step size.

const SIZE := Vector2(250, 132)
const EVERY := 0.2
const MOST := 420          ## points; then every second one goes

var values := PackedFloat32Array()
var speed := 0.0

var _next := 0.0
var _every := EVERY

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -SIZE.x - 18.0
	offset_right = -18.0
	offset_top = -SIZE.y * 0.5 + 10.0
	offset_bottom = SIZE.y * 0.5 + 10.0

func write(loss: float, v: float, delta: float) -> void:
	speed = v
	_next -= delta
	if _next > 0.0:
		return
	_next = _every
	values.append(loss)
	if values.size() > MOST:
		var half := PackedFloat32Array()
		for i in range(0, values.size(), 2):
			half.append(values[i])
		values = half
		_every *= 2.0
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.03, 0.04, 0.07, 0.62))
	var font := get_theme_default_font()
	draw_string(font, Vector2(10, 18), tr("train/loss"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.8, 0.9))
	if values.is_empty():
		return
	var last := values[-1]
	draw_string(font, Vector2(130, 20), "%.2f" % last, HORIZONTAL_ALIGNMENT_RIGHT, 110, 18, Color(1.0, 0.62, 0.2))
	var box := Rect2(10, 28, SIZE.x - 20, SIZE.y - 52)
	for k in 4:
		var y := box.position.y + box.size.y * k / 3.0
		draw_line(Vector2(box.position.x, y), Vector2(box.end.x, y), Color(1, 1, 1, 0.09))
	if values.size() > 1:
		var pts := PackedVector2Array()
		for i in values.size():
			pts.append(box.position + Vector2(box.size.x * i / (values.size() - 1.0),
					box.size.y * (1.0 - clampf(values[i] / LossSurface.RAW, 0.0, 1.0))))
		draw_polyline(pts, Color(1.0, 0.55, 0.15), 2.0, true)
		draw_circle(pts[-1], 3.5, Color(1.0, 0.8, 0.5))
	draw_string(font, Vector2(10, SIZE.y - 8), tr("step %.0f m/s") % speed, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.8, 0.9))
