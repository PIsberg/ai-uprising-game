class_name ClassifierPanel
# @lat: [[levels-act-4#The Imitation Game]]
extends Control
## What the classifier on floor 42 makes of you (Masquerade): two bars that add up to one, how
## many robots are looking, and the tells it knows. The one that counts at this moment is lit;
## one whose page you took is struck out.

const SIZE := Vector2(236, 214)
const SHOWN := ["run", "look", "line", "jump", "dash", "sneak", "aim", "push"]
const INK := Color(0.86, 0.9, 0.96)
const HOT := Color(1.0, 0.3, 0.18)
const COOL := Color(0.42, 0.78, 1.0)

var human := 0.0
var tell := ""
var gone := {}
var eyes := 0
var plugged := false
var verdict := ""

var _shown := 0.0
var _flash := 0.0
var _left := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -SIZE.x - 18.0
	offset_right = -18.0
	offset_top = -SIZE.y * 0.5 + 30.0
	offset_bottom = SIZE.y * 0.5 + 30.0

func read(p: float, what: String, without: Dictionary, looking: int, charging: bool) -> void:
	human = p
	if what != "":
		tell = what
		_flash = 0.5
	gone = without
	eyes = looking
	plugged = charging
	verdict = ""

## The box is gone: the last word stays up for a while.
func show_verdict(p: float, why: String) -> void:
	human = p
	verdict = why
	_left = 4.0

func _process(delta: float) -> void:
	if not visible:
		return
	_shown = move_toward(_shown, human, delta * 1.6)
	_flash = maxf(0.0, _flash - delta)
	if verdict != "":
		_left -= delta
		if _left <= 0.0:
			visible = false
	queue_redraw()

func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.03, 0.04, 0.07, 0.82))
	if _flash > 0.0 or verdict != "":
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(HOT, 0.8), false, 2.0)
	_bar(font, 10.0, tr("HUMAN"), _shown, HOT)
	_bar(font, 36.0, tr("ROBOT"), 1.0 - _shown, COOL)
	var y := 78.0
	if verdict != "":
		draw_multiline_string(font, Vector2(10, y + 8), verdict, HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 20, 17, 4, HOT)
		return
	var line := tr("CHARGING") if plugged else (tr("SEEN BY %d") % eyes if eyes > 0 else tr("NOBODY IS LOOKING"))
	draw_string(font, Vector2(10, y), line, HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 20, 14, Color(0.5, 1.0, 0.6) if plugged else (Color(1.0, 0.78, 0.3) if eyes > 0 else Color(INK, 0.6)))
	y += 20.0
	for t: String in SHOWN:
		var word := tr(String(Masquerade.TELLS[t]["says"]))
		var lit := t == tell and _flash > 0.0
		var ink := HOT if lit else Color(INK, 0.32 if gone.has(t) else 0.78)
		draw_string(font, Vector2(18, y), word, HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 28, 13, ink)
		if gone.has(t):
			var w := minf(font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, SIZE.x - 28)
			draw_line(Vector2(17, y - 4.5), Vector2(19 + w, y - 4.5), Color(INK, 0.7), 1.5)
		if lit:
			draw_rect(Rect2(9, y - 9, 4, 10), HOT)
		y += 14.5

func _bar(font: Font, y: float, word: String, share: float, c: Color) -> void:
	draw_string(font, Vector2(10, y + 14), word, HORIZONTAL_ALIGNMENT_LEFT, 66, 14, INK)
	draw_rect(Rect2(78, y + 3, 104, 13), Color(1, 1, 1, 0.09))
	draw_rect(Rect2(78, y + 3, 104 * clampf(share, 0.0, 1.0), 13), c)
	draw_string(font, Vector2(186, y + 15), "%.2f" % share, HORIZONTAL_ALIGNMENT_RIGHT, 40, 15, INK)
