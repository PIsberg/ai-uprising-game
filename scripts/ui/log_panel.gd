class_name LogPanel
extends PanelContainer
## A recovered log (LoreTerminal), typed out over the bottom of the display while a machine reads it.
## The HUD owns it, so that it stands on the gauge and the overlord's line and not on top of them
## (tests/hud_words_probe), and holds it while a boss's card is up.

const CPS := 28.0  ## characters typed a second, about the pace of the voice
const READ := 3.5  ## s it stays once it is all there
const FADE := 1.2
const WIDE := 760.0

var lift := 0.0    ## px from the bottom of the display to the bottom of the panel
var held := false  ## something larger has the screen: it is not seen and does not go on

var _head: Label
var _body: Label
var _t := -1.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	self_modulate.a = 0.92
	visible = false
	var box := VBoxContainer.new()
	add_child(box)
	_head = Label.new()
	box.add_child(_head)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_theme_color_override("font_color", Color(0.92, 0.95, 0.94))
	# Typed, not set letter by letter: the lines break where they will, and the panel has its size.
	_body.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	box.add_child(_body)
	GameState.log_found.connect(say)

func say(title: String, text: String, accent: Color) -> void:
	_head.text = "▸ %s" % tr(title)
	_head.add_theme_color_override("font_color", accent)
	_body.text = tr(text)
	_body.add_theme_font_size_override("font_size", GraphicsSettings.subtitle_px(16))
	_t = 0.0
	visible = true
	_tick(0.0)

func _process(delta: float) -> void:
	if _t >= 0.0 and not get_tree().paused: # the HUD runs on behind the pause menu, the voice does not
		_tick(delta)

func _tick(delta: float) -> void:
	custom_minimum_size.x = minf(WIDE, (get_parent() as Control).size.x - 80.0)
	offset_bottom = -lift
	offset_top = -lift
	if held:
		modulate.a = 0.0
		return
	_t += delta
	var typed := _body.text.length() / CPS
	_body.visible_characters = int(_t * CPS) if _t < typed else -1
	modulate.a = clampf((typed + READ + FADE - _t) / FADE, 0.0, 1.0)
	if modulate.a <= 0.0:
		_t = -1.0
		visible = false
