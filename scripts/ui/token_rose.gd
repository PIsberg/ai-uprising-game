# @lat: [[levels-acts-1-3#Autocomplete]]
class_name TokenRose
extends Control
## What the Foundry thinks you do next, round the crosshair (NextToken): four arcs, one for
## each way you can go, as thick as they are likely, and the word under them. Red is sure,
## violet is perplexed. (tests/next_token_probe, tests/next_token_shot)

const AT := 92.0      ## px from the middle
const ARC := 0.95     ## rad each arc is wide
const WAYS := {NextToken.Word.RUN: -PI * 0.5, NextToken.Word.RIGHT: 0.0, NextToken.Word.BACK: PI * 0.5, NextToken.Word.LEFT: PI}

var word: Label
var _r: NextToken.Reader
var _shown: Array[float] = []

func _init() -> void:
	name = "TokenRose"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shown.resize(NextToken.WORDS.size())
	_shown.fill(0.0)
	word = Label.new()
	word.position = Vector2(-180, 108)
	word.size = Vector2(360, 30)
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	word.add_theme_font_size_override("font_size", 20)
	word.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	word.add_theme_constant_override("outline_size", 7)
	add_child(word)

func place(across: float) -> void:
	anchor_left = across
	anchor_right = across
	anchor_top = 0.5
	anchor_bottom = 0.5

func tint() -> Color:
	if _r.miss > 0.0:
		return NextToken.VIOLET
	return NextToken.RED if _r.sure and _r.heard else NextToken.GREEN

func show_odds(r: NextToken.Reader) -> void:
	_r = r
	for i in _shown.size():
		_shown[i] = lerpf(_shown[i], r.odds[i], 0.25)
	if r.miss > 0.0:
		word.text = "%.1f" % r.miss # how long it still shoots at who you would have been
	else:
		word.text = "%s %d%%" % [tr(NextToken.WORDS[r.word]), roundi(r.odds[r.word] * 100.0)]
	word.modulate = Color(tint(), 1.0 if r.miss > 0.0 or (r.sure and r.heard) else (0.6 if r.heard else 0.3))
	queue_redraw()

func _draw() -> void:
	if _r == null:
		return
	for w: int in WAYS:
		var p := _shown[w]
		var mid: float = WAYS[w]
		var here := w == _r.word
		var col := tint() if here or _r.miss > 0.0 else NextToken.GREEN
		var a := (0.12 + 0.75 * p) * (1.0 if _r.heard else 0.35) if _r.miss <= 0.0 else 0.75 * _r.miss / NextToken.LOST
		var r := AT + (4.0 * sin(Time.get_ticks_msec() * 0.03 + mid) if _r.miss > 0.0 else 0.0)
		var thick := 2.0 + 11.0 * p
		draw_arc(Vector2.ZERO, r, mid - ARC * 0.5, mid + ARC * 0.5, 14, Color(0, 0, 0, a * 0.45), thick + 3.0, true)
		draw_arc(Vector2.ZERO, r, mid - ARC * 0.5, mid + ARC * 0.5, 14, Color(col, a), thick, true)
