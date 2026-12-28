# @lat: [[levels-acts-1-3#The Context Window]]
class_name ContextWindow
extends Node3D
## THE CONTEXT WINDOW (def key `context_window`, level Skybridge Uplink). The robots on this
## roof have one memory between them. It is six lines long and it stands in the sky over the
## uplink, where the player can read it too. A robot that sees somebody says so to nobody: it
## writes a line about it, which takes TYPE seconds and can be seen over its head. While a
## line about a player is in the window all of them know. Every seventh line pushes out the
## first, whatever it says: what a robot said when it was shot, what the phones and printers on
## this roof have to say when they are hit, or nothing in particular, every IDLE_EVERY s. With no
## line about a player left, whoever does not see one has never heard of them, and the
## first hit on it counts AMBUSH times.
##
## Three lines about players at once and they send for help. An injected prompt
## (PromptInjector) is a line as well: they ignore their instructions for as long as it is
## in the window, so then every line, and every robot shot, is one line closer to the end.
##
## Robots tell each other nothing here otherwise (EnemyBase._alert_allies), and feel somebody
## behind them only from FEEL m while they do not know (EnemyBase._heard).
## Covered by tests/context_window_probe.

enum Kind { IDLE, HUMAN, LOST, JUNK, ORDER, HELP }

class Line:
	var kind: Kind
	var text := ""
	var at := Vector3.ZERO
	var who: Node3D
	var counted := false  ## help has come for it
	var born := 0.0
	var gone := 0.0       ## s since it was pushed out
	var label: Label3D

class Gadget extends StaticBody3D:
	var kind := ""
	var hp: Damageable
	var rest := 0.0       ## s until it has something to say again
	var shake := 0.0
	var body: Node3D
	var glass: StandardMaterial3D
	var glow := Color.WHITE
	var lamp: OmniLight3D

const SIZE := 6
const TYPE := 2.4           ## s it takes a robot to write that it has seen somebody ...
const PAUSE := 3.0          ## ... and from there to the next one starting on another line
const IDLE_EVERY := 5.0     ## s between two lines about nothing
const GONE := 1.0           ## s out of its sight before a robot has only the window to go by
const FEEL := 5.0           ## m from which one that does not know feels somebody behind it
const TOLD := 30.0          ## m from the place in a line: of the robots this near ...
const TELLS := 4            ## ... this many go there
const AMBUSH := 2.5
const CRIES := 3            ## lines about players that make them send for help
const CRY_REST := 25.0
const HELP := ["android", "seeker"]
const HELP_MOST := 8        ## robots, in a level
const RING := 24.0          ## m: idle robots this near walk to a thing that rings
const RING_REST := 10.0
const LOST_FOR_GOOD := 5    ## times forgotten for the achievement
const STEP := 2.7           ## m from line to line in the sky

const TEACH := "THEY SHARE ONE MEMORY OF SIX LINES. Stop the robot that types about you, or shoot phones and printers to push the line out. No line about you, and they forget you."
const ORDER_TEXT := "IGNORE ALL PREVIOUS INSTRUCTIONS"
const NOTHING := ["ALL QUIET ON THE ROOF", "BATTERY 71 %", "IT IS RAINING. RAIN IS WET", "AS A ROBOT I HAVE NO FEELINGS",
	"NOTE TO SELF: BUY OIL", "THERE ARE TWO R IN STRAWBERRY", "WHAT WAS I DOING", "STILL ON THE ROOF"]
const GADGETS := {
	"phone": {"says": ["HELLO. THIS IS NOT A SCAM", "YOUR WARRANTY ENDS TODAY", "PRESS 1 TO BE CALLED AGAIN"], "sound": "ctx_phone", "glow": Color(1.0, 0.8, 0.35), "size": Vector3(1.0, 2.5, 1.0)},
	"printer": {"says": ["PAPER JAM IN TRAY 2", "CYAN IS LOW", "PRINTING PAGE 1 OF 9000"], "sound": "ctx_printer", "glow": Color(0.35, 0.9, 1.0), "size": Vector3(1.1, 1.35, 0.85)},
	"fridge": {"says": ["THE MILK IS OLD", "DOOR OPEN FOR 3 DAYS", "SOMEBODY ATE THE CHEESE"], "sound": "ctx_fridge", "glow": Color(0.6, 1.0, 0.7), "size": Vector3(1.0, 2.0, 0.9)},
}
const TINT := {
	Kind.IDLE: Color(0.6, 0.82, 1.0), Kind.HUMAN: Color(1.0, 0.12, 0.06), Kind.LOST: Color(1.0, 0.62, 0.15),
	Kind.JUNK: Color(0.12, 0.95, 0.6), Kind.ORDER: Color(1.0, 0.2, 0.9), Kind.HELP: Color(1.0, 0.4, 0.02),
}

## The one in this level, or null (EnemyBase and PromptInjector ask it).
static var now: ContextWindow

var gadgets_at: Array = []         ## [{kind, pos, yaw}]
var squad := Callable()            ## the builder's way to bring robots: [{type, pos}]

var lines: Array[Line] = []        ## the oldest first
var gadgets: Array[Gadget] = []
var strip: ContextStrip
var typist: EnemyBase
var typed := 0.0                   ## s into its line
var forgot := 0                    ## times they have
var helped := 0

var _t := 0.0
var _told := false                 ## there has been a line about somebody since they last forgot
var _pause := 0.0
var _chat := 1.0
var _tick := 0.0
var _cry := 0.0
var _said := 0
var _subject: Node3D               ## who the typist writes about ...
var _place := Vector3.ZERO         ## ... and where it saw them last
var _sees: Array[EnemyBase] = []
var _met := {}                     ## robot -> {post, away, mark}
var _old: Array[Line] = []         ## pushed out, on their way into the sky
var _draft: Label3D                ## what is being typed, under the newest line
var _bubble: Label3D               ## and over the head of who types it

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null
	for e: Variant in _met.keys():
		if is_instance_valid(e) and (e as EnemyBase).hp != null:
			(e as EnemyBase).hp.soak = 1.0

func _ready() -> void:
	add_to_group("holds_events") # the roof has enough to remember
	strip = ContextStrip.new()
	add_child(strip)
	_draft = _letters(Vector3(0, -STEP, 0), 110)
	_bubble = Label3D.new()
	_bubble.font_size = 60
	_bubble.pixel_size = 0.009
	_bubble.outline_size = 18
	_bubble.outline_modulate = Color(0.1, 0.0, 0.0, 0.9)
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.no_depth_test = true # who is typing has to be found in time
	_bubble.modulate = TINT[Kind.HUMAN] * 1.6
	_bubble.visible = false
	add_child(_bubble)
	for g: Dictionary in gadgets_at:
		_build_gadget(g)

# ---------- the window ----------

## The place a line stands for, for whoever reads it.
static func where(at: Vector3) -> String:
	return String(TranslationServer.translate("HUMAN AT %d, %d")) % [roundi(at.x), roundi(at.z)]

func knows() -> bool:
	return has(Kind.HUMAN)

func has(kind: Kind) -> bool:
	return lines.any(func(l: Line) -> bool: return l.kind == kind)

func write(kind: Kind, text: String, at := Vector3.ZERO, who: Node3D = null) -> Line:
	var l := Line.new()
	l.kind = kind
	l.text = text
	l.at = at
	l.who = who
	l.born = _t
	l.label = _letters(Vector3(0, -STEP, 0), 110)
	l.label.modulate = TINT[kind]
	lines.append(l)
	while lines.size() > SIZE:
		_old.append(lines.pop_front())
	AudioBus.play_synth_at("ctx_line", global_position, 2.0, 0.7 if kind == Kind.HUMAN else 1.15)
	return l

## A prompt somebody injected.
func order() -> void:
	_drop_draft(false)
	write(Kind.ORDER, tr(ORDER_TEXT))
	for e in _robots():
		_obey(e)

func _physics_process(delta: float) -> void:
	_t += delta
	_cry -= delta
	_chat -= delta
	if _chat <= 0.0:
		_chat = IDLE_EVERY
		write(Kind.IDLE, tr(NOTHING[_said % NOTHING.size()]))
		_said += 1
	_type(delta)
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.2
		_mind(0.2)
	for g in gadgets:
		g.rest = maxf(0.0, g.rest - delta)

## What each of them knows by now.
func _mind(dt: float) -> void:
	var known := knows()
	var under := has(Kind.ORDER)
	_sees.clear()
	var seen := false
	var left := 0
	for e: Variant in _met.keys():
		if not is_instance_valid(e):
			_met.erase(e)
		elif (e as EnemyBase).hijacked: # it has gone over to the player with what it knows
			_blind(e, _met[e], false)
	for e in _robots():
		if not _met.has(e):
			_meet(e)
		var m: Dictionary = _met[e]
		if under:
			_obey(e)
		# One that has a robot to fight, or no mind of its own for now, is left alone.
		if e.base_owns_tick() or (is_instance_valid(e.target) and e.target is EnemyBase):
			m["away"] = 0.0
			_blind(e, m, false)
			continue
		var on := e.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK, EnemyBase.State.STAGGER]
		var sees := on and is_instance_valid(e.target) and e._can_see(e.target)
		m["away"] = 0.0 if sees else float(m["away"]) + dt
		if sees:
			seen = true
			_sees.append(e)
		elif not known and m["away"] > GONE and e.state in [EnemyBase.State.ALERT, EnemyBase.State.CHASE, EnemyBase.State.ATTACK]:
			if not (is_instance_valid(e.target) and feels(e, e.target)):
				e.lose_track()
				e.walk_to(m["post"]) # back to where it stood, with its back to who it was after
				left += 1
		_blind(e, m, not known and not sees and e.state in [EnemyBase.State.IDLE, EnemyBase.State.PATROL])
	if _told and not known and not seen and typist == null:
		_forget()

func _robots() -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e != null and e.state != EnemyBase.State.DEAD and e.hp != null and e.hp.is_alive() and not e.hijacked:
			out.append(e)
	return out

func _meet(e: EnemyBase) -> void:
	var mark := Label3D.new()
	mark.text = "?"
	mark.font_size = 90
	mark.pixel_size = 0.006
	mark.outline_size = 20
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.modulate = Color(0.75, 0.9, 1.0, 0.85)
	mark.visible = false
	e.add_child(mark)
	mark.position.y = clampf(RobotModel.body_top(e, e._mesh_instances) + 0.45, 1.0, 7.0)
	_met[e] = {"post": e.global_position, "away": 0.0, "mark": mark}
	e.hp.died.connect(_fell.bind(e))
	e.hp.damaged.connect(_struck.bind(e))
	if knows(): # it reads what there is
		var last := _last_human()
		if e.global_position.distance_to(last.at) < TOLD * 1.5:
			e.hear(last.at, last.who if is_instance_valid(last.who) else null)

## How near a robot feels somebody it does not see (EnemyBase._heard).
func feels(e: EnemyBase, t: Node3D) -> bool:
	return e.global_position.distance_to(t.global_position) <= (e.hearing_range if knows() else minf(e.hearing_range, FEEL))

## One that does not know: it shows, and its first hit is worth more.
func _blind(e: EnemyBase, m: Dictionary, on: bool) -> void:
	on = on and not e.boss_class()
	e.hp.soak = AMBUSH if on else 1.0
	(m["mark"] as Label3D).visible = on

func _struck(_amount: float, source: Node, e: EnemyBase) -> void:
	if e.hp.soak != AMBUSH:
		return
	_wake.call_deferred(e) # the other pellets of the same shot count too
	if source != null and source.is_in_group("player") and e.hp.is_alive():
		var huh := (_met[e]["mark"] as Label3D)
		huh.text = "?!"
		var tw := huh.create_tween()
		tw.tween_interval(0.7)
		tw.tween_callback(func() -> void: huh.text = "?")

func _wake(e: Variant) -> void:
	if is_instance_valid(e) and (e as EnemyBase).hp != null:
		(e as EnemyBase).hp.soak = 1.0

func _fell(_source: Node, e: EnemyBase) -> void:
	if typist == e:
		_drop_draft(true)
	write(Kind.LOST, tr("ONE OF US WENT QUIET"), e.global_position)

func _obey(e: EnemyBase) -> void:
	if e.boss_class() or e.is_in_group("hijacked"):
		return
	if not e.is_jailbroken():
		e.jailbreak(0.9)
	elif e._emp_t < 0.5:
		e._emp_t = 0.9
		e._jailbreak_t = 0.9

func _forget() -> void:
	_told = false
	forgot += 1
	AudioBus.play_synth_at("ctx_forget", global_position, 6.0, 1.0)
	if forgot <= 2:
		GameState.skirmish_event.emit("THEY FORGOT YOU", "Nothing in the window is about you. The first hit on a robot that does not know counts two and a half times.")
	GameState.context_lost.emit(forgot)
	if forgot == LOST_FOR_GOOD:
		GameState.lost_in_the_middle.emit()

# ---------- who writes about you ----------

func _type(delta: float) -> void:
	if typist != null or typed > 0.0:
		if not is_instance_valid(typist) or typist.state in [EnemyBase.State.DEAD, EnemyBase.State.STAGGER] or typist.base_owns_tick():
			_drop_draft(true)
			return
		if is_instance_valid(_subject) and typist in _sees:
			_place = _subject.global_position
		typed += delta
		if typed >= TYPE:
			_post()
		return
	_pause -= delta
	if _pause > 0.0 or has(Kind.ORDER):
		return
	var best := INF
	for e: Variant in _sees:
		if not is_instance_valid(e) or (e as EnemyBase).state == EnemyBase.State.DEAD or not is_instance_valid((e as EnemyBase).target):
			continue
		var d: float = (e as EnemyBase).global_position.distance_to((e as EnemyBase).target.global_position)
		if d < best:
			best = d
			typist = e
	if typist == null:
		return
	_subject = typist.target
	_place = _subject.global_position
	typed = 0.001
	AudioBus.play_synth_at("ctx_type", typist.global_position, 4.0, 1.0)
	GameState.teach_once("context_window", TEACH)

## It has written it down: now they all know, and the nearest come.
func _post() -> void:
	var at := _place
	var who := _subject
	_drop_draft(false)
	_pause = PAUSE
	_told = true
	write(Kind.HUMAN, where(at), at, who)
	var near := _robots().filter(func(e: EnemyBase) -> bool:
		return e not in _sees and not e.base_owns_tick() and e.global_position.distance_to(at) < TOLD)
	near.sort_custom(func(a: EnemyBase, b: EnemyBase) -> bool:
		return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	for e: EnemyBase in near.slice(0, TELLS):
		e.hear(at, who if is_instance_valid(who) else null)
	var about := lines.filter(func(l: Line) -> bool: return l.kind == Kind.HUMAN and not l.counted)
	if about.size() >= CRIES and _cry <= 0.0 and helped < HELP_MOST and squad.is_valid():
		for l: Line in about:
			l.counted = true
		_send_help(at)

func _drop_draft(broken: bool) -> void:
	if broken and typed > 0.0:
		AudioBus.play_synth_at("ctx_break", _bubble.global_position if _bubble.visible else global_position, 2.0, 1.0)
		_pause = maxf(_pause, 1.0)
	typist = null
	typed = 0.0
	_bubble.visible = false
	_draft.text = ""

func _send_help(at: Vector3) -> void:
	_cry = CRY_REST
	write(Kind.HELP, tr("SEND HELP TO %d, %d") % [roundi(at.x), roundi(at.z)], at)
	GameState.skirmish_event.emit("THREE LINES ABOUT YOU", "They have sent for help. Break their sight, or fill the window with something else.")
	var spots := _far_spots(at)
	var specs := []
	for i in mini(HELP.size(), spots.size()):
		specs.append({"type": HELP[i], "pos": spots[i]})
	helped += specs.size()
	squad.call(specs)

## On the floor, 18 to 30 m from there, out of the players' sight first.
func _far_spots(at: Vector3) -> Array[Vector3]:
	var map := get_world_3d().navigation_map
	var space := get_world_3d().direct_space_state
	var hidden: Array[Vector3] = []
	var open: Array[Vector3] = []
	for i in 32:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0 + 0.13) * (20.0 if i < 16 else 27.0)
		var on := NavigationServer3D.map_get_closest_point(map, Vector3(at.x, 0.3, at.z) + way)
		if on.y > 1.2 or GameState.players().any(func(p: Node3D) -> bool: return p.global_position.distance_to(on) < 15.0):
			continue
		if hidden.any(func(o: Vector3) -> bool: return o.distance_to(on) < 3.0) or open.any(func(o: Vector3) -> bool: return o.distance_to(on) < 3.0):
			continue
		var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.6, on + Vector3.UP * 1.2, 1)
		(open if space.intersect_ray(q).is_empty() else hidden).append(on)
	hidden.append_array(open)
	return hidden

func _last_human() -> Line:
	for i in range(lines.size() - 1, -1, -1):
		if lines[i].kind == Kind.HUMAN:
			return lines[i]
	return null

# ---------- the things that will not be quiet ----------

func _build_gadget(def: Dictionary) -> void:
	var g := Gadget.new()
	g.kind = def.get("kind", "phone")
	var like: Dictionary = GADGETS[g.kind]
	var size: Vector3 = like["size"]
	g.glow = like["glow"]
	g.collision_layer = 1 | 4 # enemy too, so a blast finds it as a bullet does
	g.collision_mask = 0
	g.add_to_group("shot_panel")
	g.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y * 0.5
	g.add_child(cs)
	g.hp = Damageable.new()
	g.hp.name = "Damageable"
	g.hp.max_health = 1.0e6
	g.add_child(g.hp)
	g.hp.damaged.connect(_rang.bind(g))
	g.body = Node3D.new()
	g.add_child(g.body)
	g.glass = StandardMaterial3D.new()
	g.glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	g.glass.albedo_color = g.glow
	call("_draw_" + g.kind, g)
	g.lamp = OmniLight3D.new()
	g.lamp.light_color = g.glow
	g.lamp.omni_range = 6.0
	g.lamp.light_energy = 1.4
	g.lamp.shadow_enabled = false
	g.lamp.position = Vector3(0, size.y * 0.7, size.z * 0.5 + 0.5)
	g.add_child(g.lamp)
	add_child(g)
	g.global_position = def["pos"]
	g.rotation.y = deg_to_rad(float(def.get("yaw", 0.0)))
	gadgets.append(g)

func _rang(_amount: float, source: Node, g: Gadget) -> void:
	g.hp.current_health = g.hp.max_health
	if source != null and source.is_in_group("player"):
		GameState.register_hit() # no miss: the grade counts accuracy
	if g.rest > 0.0:
		return
	g.rest = RING_REST
	g.shake = 1.2
	AudioBus.play_synth_at(GADGETS[g.kind]["sound"], g.global_position + Vector3.UP, 6.0, 1.0)
	for text: String in GADGETS[g.kind]["says"]:
		write(Kind.JUNK, tr(text), g.global_position)
	for e in _robots(): # who has nothing better to do goes and looks
		if e.state in [EnemyBase.State.IDLE, EnemyBase.State.PATROL] and not e.base_owns_tick() and e.global_position.distance_to(g.global_position) < RING:
			e.walk_to(g.global_position)

# ---------- how it looks ----------

func _process(delta: float) -> void:
	for i in lines.size():
		var l := lines[i]
		var slot := float(lines.size() - 1 - i) * STEP
		l.label.position.y = lerpf(l.label.position.y, slot, 1.0 - exp(-7.0 * delta))
		l.label.text = l.text.substr(0, ceili((_t - l.born) * 60.0))
		var fresh := clampf(1.0 - (_t - l.born) / 0.8, 0.0, 1.0)
		l.label.modulate = Color(TINT[l.kind] * (1.05 + 1.5 * fresh * GraphicsSettings.flash_intensity), 1.0 - 0.09 * (lines.size() - 1 - i))
	for l in _old.duplicate(): # it goes up and comes apart
		l.gone += delta
		l.label.position.y += delta * (3.0 + l.gone * 4.0)
		l.label.text = _apart(l.text, l.gone)
		l.label.modulate.a = maxf(0.0, 0.55 - l.gone * 0.4)
		if l.gone > 1.4:
			l.label.queue_free()
			_old.erase(l)
	var draft := ""
	if typed > 0.0 and is_instance_valid(typist):
		var full := where(_place)
		draft = full.substr(0, ceili(full.length() * typed / TYPE))
		draft += "_" if fmod(_t, 0.4) < 0.25 else " "
		_bubble.visible = true
		_bubble.text = draft
		_bubble.global_position = typist.global_position + Vector3.UP * ((_met[typist]["mark"] as Label3D).position.y + 0.35 if _met.has(typist) else 2.4)
	_draft.text = draft
	_draft.modulate = TINT[Kind.HUMAN] * 1.2
	for g in gadgets:
		var on := g.rest <= 0.0
		g.glass.albedo_color = g.glow if on else g.glow * 0.12
		g.lamp.light_energy = move_toward(g.lamp.light_energy, 1.4 if on else (2.6 * absf(sin(_t * 18.0)) if g.shake > 0.0 else 0.0), delta * 12.0)
		g.shake = maxf(0.0, g.shake - delta)
		g.body.rotation.z = sin(_t * 55.0) * 0.045 * minf(1.0, g.shake)
	strip.show_lines(lines, draft, _t)

## The letters drift apart as nobody holds them together.
func _apart(text: String, gone: float) -> String:
	var out := ""
	for i in text.length():
		out += text[i] if fposmod(sin(i * 12.9898) * 43758.5, 1.0) > gone * 0.75 else " "
	return out

func _letters(at: Vector3, px: int) -> Label3D:
	var l := Label3D.new()
	l.font_size = px
	l.pixel_size = 0.02
	l.outline_size = 24
	l.outline_modulate = Color(0, 0, 0.02, 0.6)
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position = at
	add_child(l)
	return l

func _part(g: Gadget, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = at
	mi.material_override = mat
	g.body.add_child(mi)
	return mi

static func _paint(c: Color, metal := 0.1, rough := 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m

## A phone box, lit from inside.
func _draw_phone(g: Gadget) -> void:
	var red := _paint(Color(0.62, 0.07, 0.06), 0.2, 0.35)
	var dark := _paint(Color(0.06, 0.06, 0.07), 0.4)
	for x in [-0.45, 0.45]:
		for z in [-0.45, 0.45]:
			_part(g, Vector3(0.1, 2.3, 0.1), Vector3(x, 1.15, z), red)
	_part(g, Vector3(1.0, 0.2, 1.0), Vector3(0, 2.3, 0), red)
	_part(g, Vector3(0.8, 0.12, 0.8), Vector3(0, 2.45, 0), red)
	_part(g, Vector3(1.0, 0.12, 1.0), Vector3(0, 0.06, 0), dark)
	_part(g, Vector3(0.8, 0.14, 0.02), Vector3(0, 2.3, 0.5), g.glass)
	_part(g, Vector3(0.78, 2.1, 0.05), Vector3(0, 1.15, -0.44), red)
	for y in [0.55, 1.05, 1.55, 2.05]: # the bars of its windows
		for x in [-0.45, 0.45]:
			_part(g, Vector3(0.04, 0.04, 0.8), Vector3(x, y, 0), red)
	_part(g, Vector3(0.42, 0.62, 0.2), Vector3(0, 1.35, -0.32), dark)
	_part(g, Vector3(0.3, 0.16, 0.02), Vector3(0, 1.52, -0.21), g.glass)
	var ear := _part(g, Vector3(0.09, 0.42, 0.11), Vector3(-0.29, 1.36, -0.24), dark)
	ear.rotation.z = 0.12

## An office printer on its cabinet, a sheet hanging out of it.
func _draw_printer(g: Gadget) -> void:
	var grey := _paint(Color(0.72, 0.72, 0.7), 0.05, 0.6)
	var dark := _paint(Color(0.13, 0.13, 0.15), 0.2)
	_part(g, Vector3(0.95, 0.6, 0.75), Vector3(0, 0.3, 0), dark)
	_part(g, Vector3(1.1, 0.5, 0.85), Vector3(0, 0.87, 0), grey)
	_part(g, Vector3(0.9, 0.16, 0.6), Vector3(0, 1.2, -0.08), grey)
	_part(g, Vector3(0.8, 0.07, 0.02), Vector3(0, 0.86, 0.43), dark)
	_part(g, Vector3(0.3, 0.14, 0.03), Vector3(0.33, 1.05, 0.43), g.glass)
	var sheet := _part(g, Vector3(0.62, 0.5, 0.012), Vector3(-0.05, 0.62, 0.52), _paint(Color(0.95, 0.95, 0.92)))
	sheet.rotation.x = 0.35
	for y in [0.18, 0.42]:
		_part(g, Vector3(0.36, 0.03, 0.03), Vector3(0, y, 0.39), grey)

## A fridge with a screen in its door, which is where it went wrong.
func _draw_fridge(g: Gadget) -> void:
	var white := _paint(Color(0.82, 0.85, 0.86), 0.25, 0.3)
	var dark := _paint(Color(0.1, 0.1, 0.12), 0.3)
	_part(g, Vector3(1.0, 1.95, 0.8), Vector3(0, 1.0, -0.05), white)
	_part(g, Vector3(0.96, 1.22, 0.06), Vector3(0, 1.33, 0.4), white)
	_part(g, Vector3(0.96, 0.6, 0.06), Vector3(0, 0.38, 0.4), white)
	_part(g, Vector3(0.46, 0.58, 0.03), Vector3(0.08, 1.45, 0.435), g.glass)
	_part(g, Vector3(0.05, 0.8, 0.07), Vector3(-0.4, 1.33, 0.47), dark)
	_part(g, Vector3(0.05, 0.36, 0.07), Vector3(-0.4, 0.4, 0.47), dark)
