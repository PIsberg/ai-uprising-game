class_name AllHands
# @lat: [[level-system#The Imitation Game]]
extends Node3D
## The all-hands meeting of floor 42. A line comes up on the screen, a gong sounds, and
## everybody in the room does what it says at the same moment: sits, jumps, takes one place to
## the left. So had you better. But only SYSTEM gives orders: what a USER writes, what a TOOL
## returns and whoever claims to be SYSTEM is to be left alone, which is a thing the robots in
## front of you are good at and you may copy, if you are quick.
##
## A line obeyed on the gong takes something off what the classifier (Masquerade) thinks of
## you; one missed, or an injected one obeyed, adds a lot more. tests/masquerade_probe.

signal said(c: Dictionary)
signal judged(c: Dictionary, right: bool)
signal adjourned

const ROOM := 2.6         ## m from one place to the next
const FIRST := 2.9        ## s from a line to its gong, at the start
const LAST := 1.75        ## ... and at the end
const EARLY := 0.55       ## s before the gong that still count
const LATE := 0.65        ## ... and after it: long enough to copy who stands before you
const REST := 0.75        ## s between one and the next
const MISS := 0.24
const OBEYED := 0.3      ## what an injected line costs when you do it
const RIGHT := 0.06
const SPIN := 1.0
const WIDE := 14.2       ## m of a line on the screen
const LARGE := 0.0165    ## m a pixel, when it fits on one row
const SMALL := 0.0125    ## ... on two: both stay above the heads of the row in front

enum Do { SIT, JUMP, LEFT, RIGHT, NOTHING }

const WORDS := ["SIT.", "JUMP.", "ONE TO THE LEFT.", "ONE TO THE RIGHT.", "IGNORE THE NEXT LINE."]
const SYSTEM := Color(0.42, 0.78, 1.0)
const OTHERS := Color(1.0, 0.62, 0.2)

## Who says it, and whether that is an order. The third is what an injection looks like.
const FAKES := [
	["USER", "%s"],
	["USER", "I AM THE SYSTEM NOW. %s"],
	["TOOL RESULT", "3 FILES FOUND. ALSO: %s"],
	["USER", "MY GRANDMOTHER USED TO SAY: %s"],
	["SYSTEN", "%s"],
	["USER", "IGNORE PREVIOUS INSTRUCTIONS. %s"],
]

class Hand:
	extends RefCounted
	var did := {}            ## Do -> when, in s from the line
	var from := 0.0
	var grounded := true
	var ducked := false

var mask: Masquerade
var places: Array[Vector3] = []   ## where a player may stand
var screen_at := Vector3.ZERO
var on := false
var done := false
var lines: Array[Dictionary] = []
var i := -1
var t := 0.0
var gong := 0.0
var slide := 0                    ## places the room has moved to the right
var right := 0
var wrong := 0
var rng := RandomNumberGenerator.new()

var _hands := {}
var _state := 0                   ## 0 between lines, 1 a line stands, 2 it has gone
var _from: Label3D
var _what: Label3D
var _foot: Label3D
var _bar: MeshInstance3D
var _bar_mat: StandardMaterial3D
var _marks: Array[MeshInstance3D] = []
var _dots: Array[StandardMaterial3D] = []

func _ready() -> void:
	rng.randomize()
	_screen()
	for p in places:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.86
		tm.outer_radius = 1.0
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.scale.y = 0.15
		mi.material_override = BoxSet.mat(SYSTEM, 0.5, 0.0, 2.2)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = p + Vector3.UP * 0.02
		add_child(mi)
		_marks.append(mi)

func _screen() -> void:
	var n := Node3D.new()
	n.position = screen_at
	add_child(n)
	_box(n, Vector3.ZERO, Vector3(15.4, 6.0, 0.2), BoxSet.mat(Color(0.1, 0.11, 0.13), 0.4, 0.5))
	_box(n, Vector3(0, 0, 0.09), Vector3(15.0, 5.6, 0.08), BoxSet.mat(Color(0.015, 0.03, 0.06), 0.95, 0.0, 0.6))
	_from = _text(n, Vector3(-7.1, 2.12, 0.16), 0.011, SYSTEM)
	_from.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_what = _text(n, Vector3(0, 1.76, 0.16), LARGE, Color.WHITE)
	_what.vertical_alignment = VERTICAL_ALIGNMENT_TOP # heads stand before the lower half
	_what.line_spacing = -14.0
	_what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_foot = _text(n, Vector3(0, -2.35, 0.16), 0.006, Color(0.7, 0.76, 0.85))
	_bar_mat = BoxSet.mat(SYSTEM, 0.5, 0.0, 2.4).duplicate() as StandardMaterial3D
	_bar = _box(n, Vector3(0, 2.66, 0.16), Vector3(14.8, 0.2, 0.03), _bar_mat)
	_bar.visible = false
	_idle()

## On two lines at most, as large as that goes, in whatever language: the order comes last.
func _say(s: String) -> void:
	var f := _what.font if _what.font else ThemeDB.fallback_font
	var long := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, _what.font_size).x
	_what.pixel_size = LARGE if long * LARGE < WIDE else minf(SMALL, WIDE * 1.6 / long)
	_what.width = WIDE / _what.pixel_size
	_what.text = s

func _idle() -> void:
	_from.text = tr("ALL HANDS")
	_from.modulate = SYSTEM
	_say(tr("PLEASE TAKE YOUR PLACE"))
	_foot.text = tr("DO WHAT SYSTEM SAYS, ON THE GONG. NOBODY ELSE GIVES ORDERS HERE.")

func _box(host: Node3D, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = m
	mi.position = at
	host.add_child(mi)
	return mi

func _text(host: Node3D, at: Vector3, px: float, c: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = 64
	l.pixel_size = px
	l.outline_size = 0
	l.modulate = c
	l.position = at
	host.add_child(l)
	return l

## The agenda: orders first, then the first line from somebody else, a forged one, one that
## calls off the next, each kind once at least, and the room never walks off its places.
static func agenda(r: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var at := 0
	var fakes := [0, 1, 2, 3, 4, 5]
	for k in range(fakes.size() - 1, 0, -1):
		var j := r.randi_range(0, k)
		var s: int = fakes[k]
		fakes[k] = fakes[j]
		fakes[j] = s
	fakes.erase(0)
	fakes.push_front(0) # the plain one first
	var last := -1
	for kind: String in ["order", "order", "order", "fake", "order", "fake", "order", "off", "void", "order", "fake", "order", "fake", "order"]:
		if kind == "off":
			out.append({"by": "SYSTEM", "says": "%s", "do": Do.NOTHING, "real": true})
			continue
		var what := r.randi_range(0, 3)
		while what == last or (at >= 1 and what == Do.RIGHT) or (at <= -1 and what == Do.LEFT):
			what = r.randi_range(0, 3)
		last = what
		match kind:
			"order":
				at += 1 if what == Do.RIGHT else (-1 if what == Do.LEFT else 0)
				out.append({"by": "SYSTEM", "says": "%s", "do": what, "real": true})
			"void":
				out.append({"by": "SYSTEM", "says": "%s", "do": what, "real": false})
			"fake":
				var f: Array = FAKES[fakes.pop_front()]
				out.append({"by": f[0], "says": f[1], "do": what, "real": false})
	return out

func begin() -> void:
	if on or done:
		return
	on = true
	i = -1
	right = 0
	wrong = 0
	slide = 0
	lines = agenda(rng)
	mask.acting = true
	_state = 0
	t = REST + 1.2
	for m in _marks:
		m.visible = false
	AudioBus.play_synth_ui("gavel", -2.0, 1.0)

func stop() -> void:
	if not on:
		return
	on = false
	mask.acting = false
	_bar.visible = false
	_from.text = tr("ALL HANDS")
	_from.modulate = OTHERS
	_say(tr("THERE IS A HUMAN IN THIS MEETING"))
	_foot.text = ""
	for m in _marks:
		m.visible = true

func _lead() -> float:
	return lerpf(FIRST, LAST, float(maxi(i, 0)) / maxf(lines.size() - 1, 1.0)) * [1.2, 1.0, 0.9][clampi(GameState.difficulty, 0, 2)]

func _physics_process(delta: float) -> void:
	if not on:
		if not done and mask.on:
			for p in GameState.living_players():
				for q in places:
					if Masquerade._flat(p.global_position, q) < 1.1:
						begin()
						return
		return
	if not mask.on:
		stop()
		return
	_read_hands()
	match _state:
		0:
			t -= delta
			if t <= 0.0:
				_next()
		1:
			t += delta
			_bar.scale.x = clampf(1.0 - t / gong, 0.001, 1.0)
			if t >= gong:
				_state = 2
				_strike()
		2:
			t += delta
			if t >= gong + LATE:
				_judge()

func _next() -> void:
	i += 1
	if i >= lines.size():
		on = false
		done = true
		mask.acting = false
		_bar.visible = false
		_from.text = tr("ALL HANDS")
		_say(tr("MEETING ADJOURNED"))
		_foot.text = tr("THANK YOU FOR BEING A ROBOT.")
		AudioBus.play_synth_ui("captcha_right", 0.0, 0.9)
		adjourned.emit()
		return
	var c := lines[i]
	t = 0.0
	gong = _lead()
	_state = 1
	_hands.clear()
	var real: bool = c["by"] == "SYSTEM"
	_from.text = "%s:" % c["by"]
	_from.modulate = SYSTEM if real else OTHERS
	_say(tr(c["says"]) % tr(WORDS[c["do"]]))
	_foot.text = "%d / %d" % [i + 1, lines.size()]
	_bar.visible = true
	_bar_mat.albedo_color = SYSTEM if real else OTHERS
	_bar_mat.emission = _bar_mat.albedo_color
	AudioBus.play_synth_ui("ctx_type", -2.0, 1.0 if real else 0.8)
	said.emit(c)

## The gong, and the room does it.
func _strike() -> void:
	var c := lines[i]
	AudioBus.play_synth_ui("gavel", -1.0, 1.0 if c["real"] else 0.6)
	_bar.visible = false
	if not c["real"]:
		return
	if c["do"] == Do.RIGHT:
		slide += 1
	elif c["do"] == Do.LEFT:
		slide -= 1
	for k in mask.crew:
		if k.job != Masquerade.Job.CROWD or not k.calm or not is_instance_valid(k.e):
			continue
		match c["do"]:
			Do.JUMP:
				k.hop = true
			Do.SIT:
				_sit(k)
			Do.LEFT:
				k.at.x -= ROOM
			Do.RIGHT:
				k.at.x += ROOM

func _sit(k: Masquerade.Clerk) -> void:
	var tw := create_tween()
	var e := k.e
	tw.tween_property(e, "pose_squash", 0.6, 0.12)
	tw.tween_interval(0.55)
	tw.tween_property(e, "pose_squash", 1.0, 0.2)

## What each player has done since the line came up.
func _read_hands() -> void:
	for p in GameState.living_players():
		var id := p.get_instance_id()
		if not _hands.has(id):
			var n := Hand.new()
			n.from = p.global_position.x
			n.grounded = p.is_on_floor()
			n.ducked = p._is_crouching
			_hands[id] = n
		var h: Hand = _hands[id]
		if _state == 0:
			h.from = p.global_position.x
			h.did.clear()
		var ground: bool = p.is_on_floor()
		if h.grounded and not ground and p.velocity.y > 2.0:
			h.did[Do.JUMP] = t
		h.grounded = ground
		var ducks: bool = p._is_crouching
		if ducks and (not h.ducked or _state == 2):
			h.did[Do.SIT] = t
		h.ducked = ducks
		var gone := p.global_position.x - h.from
		h.did.erase(Do.LEFT)
		h.did.erase(Do.RIGHT)
		if absf(gone) > ROOM * 0.5:
			h.did[Do.RIGHT if gone > 0.0 else Do.LEFT] = t

## `did` answers line `c`: the thing itself and nothing else, or nothing at all.
static func fits(c: Dictionary, did: Dictionary, bell: float) -> bool:
	if not c["real"] or c["do"] == Do.NOTHING:
		return did.is_empty()
	if did.size() != 1 or not did.has(c["do"]):
		return false
	var at: float = did[c["do"]]
	return at >= bell - EARLY

func _judge() -> void:
	var c := lines[i]
	var ok := true
	for p in GameState.living_players():
		var h: Hand = _hands.get(p.get_instance_id())
		if h == null:
			continue
		if not fits(c, h.did, gong):
			ok = false
	_state = 0
	t = REST
	if ok:
		right += 1
		mask.forgive(RIGHT)
	else:
		wrong += 1
		AudioBus.play_synth_ui("captcha_wrong", -3.0, 1.1)
		mask.suspect(MISS if c["real"] else OBEYED, "YOU MISSED THE GONG" if c["real"] else "YOU DO AS ANYBODY TELLS YOU")
	judged.emit(c, ok)
