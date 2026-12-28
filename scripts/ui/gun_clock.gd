# @lat: [[weapons#Alt-Fire]]
class_name GunClock
extends Control
## What the gun in hand is busy with, as a ring round the crosshair: a reload
## filling up, the rest after an alt-fire running out, a CHARGE building. The gun
## knew all three to the frame and the HUD drew none, so after a SALVO the trigger
## was dead for 1.25 s with nothing to say so (#537).
## It fills clockwise from the top and pops as the gun comes back. A press the gun
## refuses meanwhile knocks the ring. Reads Weapon.clock_kind and clock_share.
## Built by the HUD beside the crosshair, not in it: that one pulses red on an
## empty magazine. (tests/gun_clock_probe)

const RADIUS := 44.0 ## px, outside the widest spread ticks (38)
const WIDTH := 3.0
const POP_TIME := 0.16 ## s
const KNOCK_TIME := 0.14 ## s
const REFUSED := Color(1.0, 0.62, 0.2)
const FULL := 0.999

var share := 0.0 ## what is drawn, 0 to 1
var kind := Weapon.Clock.NONE
var tint := Color.WHITE
var _pop := 0.0
var _knock := 0.0
var _gun: Weapon = null

func _init() -> void:
	name = "GunClock"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER)
	visible = false

func hold(w: Weapon) -> void:
	if w == _gun:
		return
	if is_instance_valid(_gun) and _gun.refused.is_connected(_on_refused):
		_gun.refused.disconnect(_on_refused)
	_gun = w
	kind = Weapon.Clock.NONE # another gun's clock running out is not this one coming back
	_pop = 0.0
	_knock = 0.0
	if w:
		w.refused.connect(_on_refused)

func _on_refused() -> void:
	_knock = KNOCK_TIME

func tick(delta: float, color: Color) -> void:
	tint = color
	var now := Weapon.Clock.NONE
	if is_instance_valid(_gun):
		now = _gun.clock_kind()
	if now != Weapon.Clock.NONE:
		share = _gun.clock_share()
		_pop = 0.0
	elif kind == Weapon.Clock.RELOAD or kind == Weapon.Clock.REST:
		share = 1.0
		_pop = POP_TIME
		if kind == Weapon.Clock.REST: # a reload ends on its own rack of the action
			AudioBus.play_synth_ui("empty_click", -14.0, 2.1)
	kind = now
	_pop = maxf(0.0, _pop - delta)
	_knock = maxf(0.0, _knock - delta)
	visible = kind != Weapon.Clock.NONE or _pop > 0.0
	if visible:
		queue_redraw()

func _draw() -> void:
	var from := -PI * 0.5
	if kind == Weapon.Clock.NONE: # back: one ring opening as it fades
		var out := 1.0 - _pop / POP_TIME
		draw_arc(Vector2.ZERO, RADIUS + 9.0 * out, 0.0, TAU, 64, Color(tint, 0.8 * (1.0 - out)), WIDTH, true)
		return
	var knock := _knock / KNOCK_TIME
	var r := RADIUS - 4.0 * knock
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 64, Color(0, 0, 0, 0.35), WIDTH + 2.0, true)
	var col := tint.lerp(REFUSED, knock)
	if kind == Weapon.Clock.CHARGE:
		# Under the notch a release looses nothing.
		var n := Vector2.from_angle(from + TAU * Weapon.CHARGE_LEAST)
		draw_line(n * (r - 5.0), n * (r + 5.0), Color(tint, 0.9), 2.0, true)
		col.a = 0.45 if share < Weapon.CHARGE_LEAST else 0.95
		if share >= FULL:
			draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 64, Color(tint, 0.6), 1.5, true)
	else:
		col.a = 0.85
	if share > 0.005:
		draw_arc(Vector2.ZERO, r, from, from + TAU * share, maxi(4, int(64 * share)), col, WIDTH, true)
