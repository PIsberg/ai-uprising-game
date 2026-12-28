# @lat: [[levels-act-5#On the Beat]]
class_name BeatRing
extends Control
## The beat, round the crosshair (Groove): two brackets that close on it and are there
## on the beat. A shot on it turns them gold and writes what it was worth. In the break
## the beats left until the drop stand over it as pips. Outside GunClock's ring.
## (tests/groove_probe, tests/groove_shot)

const NEAR := 56.0   ## px from the middle, on the beat
const FAR := 104.0   ## and half a beat away from it
const ARC := 0.62    ## rad each side of level
const PINK := Color(1.0, 0.45, 0.92)
const GOLD := Color(1.0, 0.82, 0.3)
const HOT_FOR := 0.45 ## beats a shot on the beat stays gold

var worth: Label
var word: Label
var _g: Groove
var _hot := 0.0
var _said := -10.0   ## the beat the last word was written on

func _init() -> void:
	name = "BeatRing"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	worth = _label(26, Rect2(-120, 60, 240, 32))
	word = _label(46, Rect2(-300, -190, 600, 60))

func place(across: float) -> void:
	anchor_left = across
	anchor_right = across
	anchor_top = 0.5
	anchor_bottom = 0.5

func _label(size_px: int, r: Rect2) -> Label:
	var l := Label.new()
	l.position = r.position
	l.size = r.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	add_child(l)
	return l

## `run`: beats hit in a row. `hot`: when the last of them was, in beats.
func show_beat(g: Groove, run: int, hot: float) -> void:
	_g = g
	_hot = clampf(1.0 - (g.beats - hot) / HOT_FOR, 0.0, 1.0)
	worth.visible = run > 0
	if run > 0:
		var most := run >= Groove.RUN_MOST
		worth.text = "x%.2f" % (Groove.MULT + Groove.MULT_STEP * (mini(run, Groove.RUN_MOST) - 1))
		worth.modulate = Color(GOLD, 0.6 + 0.4 * _hot) if most else Color(1.0, 0.9, 0.8, 0.5 + 0.5 * _hot)
	if g.resting:
		word.text = tr("BREAK")
		word.modulate = Color(PINK, 0.95)
	elif g.drops > 0 and fposmod(g.beats, float(g.phrase)) < 2.0:
		word.text = tr("DROP")
		word.modulate = Color(GOLD, clampf(2.0 - fposmod(g.beats, float(g.phrase)), 0.0, 1.0))
	else:
		word.text = ""
	queue_redraw()

func _draw() -> void:
	if _g == null:
		return
	# 1 on the beat, 0 half-way between two: it closes in and springs back.
	var into := fposmod(_g.beats, 1.0)
	var r := lerpf(FAR, NEAR, into * into) if into > 0.12 else lerpf(NEAR, FAR, into / 0.12 * 0.2)
	var a := 0.3 + 0.65 * into * into if into > 0.12 else 0.95
	var col := PINK.lerp(GOLD, _hot)
	for s: float in [0.0, PI]:
		draw_arc(Vector2.ZERO, r, s - ARC * 0.5, s + ARC * 0.5, 12, Color(0, 0, 0, a * 0.5), 7.0, true)
		draw_arc(Vector2.ZERO, r, s - ARC * 0.5, s + ARC * 0.5, 12, Color(col, a), 4.0, true)
		# Where they close to.
		draw_arc(Vector2.ZERO, NEAR, s - ARC * 0.5, s + ARC * 0.5, 12, Color(col, 0.22 + 0.5 * _hot), 1.5, true)
	if _g.resting:
		var left := int(ceilf(_g.to_drop()))
		for i in _g.rest:
			var at := Vector2((i - (_g.rest - 1) * 0.5) * 26.0, -112.0)
			draw_circle(at, 8.0, Color(0, 0, 0, 0.5))
			draw_circle(at, 6.0, Color(GOLD if left == 1 else PINK, 0.95 if i < left else 0.18))
