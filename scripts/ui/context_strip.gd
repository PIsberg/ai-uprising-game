# @lat: [[levels-acts-1-3#The Context Window]]
class_name ContextStrip
extends CanvasLayer
## The robots' memory (ContextWindow) on the glass, for who has the sky over the uplink
## behind them: its six lines under the kill feed, the newest at the bottom, and under
## them what one of them is typing right now. One for each player's part of the screen.

const WIDE := 330.0
const TOP := 474.0
const ROW := 23.0
const DIM := Color(0.62, 0.7, 0.8, 0.75)
const CALM := Color(0.45, 1.0, 0.65)

var faces: Array = []  ## one per player: {box, head, rows, draft}

func _init() -> void:
	layer = 5

func fit() -> void:
	var n := maxi(1, GameState.players().size())
	if faces.size() == n:
		return
	for f: Dictionary in faces:
		f["box"].queue_free()
	faces.clear()
	for i in n:
		faces.append(_build(float(i + 1) / n))

func _build(right: float) -> Dictionary:
	var box := ColorRect.new()
	box.color = Color(0.01, 0.015, 0.03, 0.5)
	box.anchor_left = right
	box.anchor_right = right
	box.offset_left = -WIDE - 20.0
	box.offset_right = -20.0
	box.offset_top = TOP
	box.offset_bottom = TOP + ROW * (ContextWindow.SIZE + 2) + 10.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var rows: Array[Label] = []
	for i in ContextWindow.SIZE + 2:
		var l := Label.new()
		l.position = Vector2(10, 4 + ROW * i)
		l.size = Vector2(WIDE - 20.0, ROW)
		l.clip_text = true
		l.add_theme_font_size_override("font_size", 15 if i else 14)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		l.add_theme_constant_override("outline_size", 4)
		box.add_child(l)
		rows.append(l)
	return {"box": box, "rows": rows}

func show_lines(lines: Array, draft: String, t: float) -> void:
	visible = GameState.current_state == GameState.State.PLAYING
	fit()
	var state := "YOU ARE NOT IN IT"
	var tint := CALM
	for line: ContextWindow.Line in lines:
		if line.kind == ContextWindow.Kind.ORDER:
			state = "THEY FOLLOW NO ORDERS"
			tint = ContextWindow.TINT[line.kind].lightened(0.35)
			break
		if line.kind == ContextWindow.Kind.HUMAN:
			state = "YOU ARE IN IT"
			tint = ContextWindow.TINT[line.kind].lightened(0.3)
	for f: Dictionary in faces:
		var rows: Array[Label] = f["rows"]
		rows[0].text = tr("THEIR MEMORY") + "  ·  " + tr(state)
		rows[0].modulate = tint
		for i in ContextWindow.SIZE:
			var l := rows[1 + i]
			var at := i - (ContextWindow.SIZE - lines.size()) # the newest is always in the bottom row
			if at < 0:
				l.text = ""
				continue
			var line: ContextWindow.Line = lines[at]
			l.text = line.text
			var quiet := line.kind in [ContextWindow.Kind.IDLE, ContextWindow.Kind.JUNK]
			l.modulate = DIM if quiet else ContextWindow.TINT[line.kind].lightened(0.25)
			if t - line.born < 0.4:
				l.modulate = l.modulate.lightened(0.5)
		rows[ContextWindow.SIZE + 1].text = draft
		rows[ContextWindow.SIZE + 1].modulate = ContextWindow.TINT[ContextWindow.Kind.HUMAN].lightened(0.25)
