# @lat: [[level-system#Watermark]]
class_name LayersPanel
extends Control
## The layers of the basin's picture as an image editor lists them: a row for every robot that is
## switched off in it, the time it stays so, and a red flare when it shoots (Watermark).

const WIDE := 236.0
const ROW := 27.0
const MOST := 5
const INK := Color(0.82, 0.93, 1.0)
const HOT := Color(1.0, 0.28, 0.2)

var _rows: Array[Dictionary] = []
var _title: Label
var _names: Array[Label] = []

func _init() -> void:
	name = "LayersPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _label(13, Color(INK, 0.65))
	_title.position = Vector2(-WIDE + 10.0, 3)
	for i in MOST:
		var l := _label(15, INK)
		l.position = Vector2(-WIDE + 40.0, 21.0 + ROW * i)
		l.size.x = WIDE - 48.0
		l.clip_text = true
		_names.append(l)

func _label(size_px: int, ink: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", ink)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 5)
	add_child(l)
	return l

func place(right: float) -> void:
	anchor_left = right
	anchor_right = right
	offset_left = -18.0
	offset_right = -18.0
	offset_top = 262.0
	offset_bottom = 262.0

func show_rows(rows: Array[Dictionary]) -> void:
	_rows = rows.slice(0, MOST)
	visible = not _rows.is_empty()
	if not visible:
		return
	_title.text = tr("LAYERS")
	for i in MOST:
		_names[i].visible = i < _rows.size()
		if i < _rows.size():
			_names[i].text = _rows[i]["name"]
			_names[i].modulate = Color.WHITE.lerp(HOT, clampf(float(_rows[i]["hot"]), 0.0, 1.0))
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(-WIDE, 0, WIDE, 26.0 + ROW * _rows.size()), Color(0.02, 0.05, 0.08, 0.62))
	for i in _rows.size():
		var y := 21.0 + ROW * i
		var hot := clampf(float(_rows[i]["hot"]), 0.0, 1.0)
		if hot > 0.0:
			draw_rect(Rect2(-WIDE + 2.0, y, WIDE - 4.0, ROW - 2.0), Color(HOT, 0.4 * hot))
		var c := Vector2(-WIDE + 22.0, y + 12.0)
		var ink := INK.lerp(HOT, hot)
		draw_arc(c + Vector2(0, 5), 11.0, PI * 1.2, PI * 1.8, 12, ink, 1.8, true) # an eye ...
		draw_arc(c - Vector2(0, 5), 11.0, PI * 0.2, PI * 0.8, 12, ink, 1.8, true)
		draw_circle(c, 2.6, ink)
		draw_line(c + Vector2(-8, 7), c + Vector2(8, -7), ink, 2.0, true)       # ... struck through
		draw_rect(Rect2(-WIDE + 40.0, y + ROW - 4.0, (WIDE - 48.0) * clampf(float(_rows[i]["left"]), 0.0, 1.0), 2.0), Color(ink, 0.55))
