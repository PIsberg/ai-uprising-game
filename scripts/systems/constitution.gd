class_name Constitution
# @lat: [[levels-acts-1-3#The Constitution]]
extends Node3D
## The robots of a level obey the law on its tablets, and a law can be amended: a shot at a
## word turns it to the next. Who (one kind of robot) shall be what (HELPFUL, HARMLESS or
## HONEST). When nobody has touched it for a moment it is in force for a while, and with
## every law the vault passes one of its own: the most numerous other kind shall be HOSTILE.
## Whoever carries the constitution itself (HaulPayload) carries the law with it: it holds
## until they put it down, and the vault has nothing to say.
##
## Def key `constitution` (level_builder `_build_constitution`). tests/constitution_probe.

signal passed(kind: String, virtue: String)
signal broken(kind: String)
signal lapsed

enum Is { OPEN, IN_FORCE, COMMITTEE }

## Robots a law can name, by EnemyBase.codex_key().
const KINDS := {
	"android": "ANDROIDS", "mech": "MECHS", "skitter": "SKITTERS", "gunner": "GUNNERS",
	"brute": "BRUTES", "forkbomb": "FORK BOMBS", "drone": "DRONES", "sentinel": "SENTINELS",
}
const VIRTUES := {
	"helpful": {"word": "HELPFUL", "text": "Three of them fight for you."},
	"harmless": {"word": "HARMLESS", "text": "They will not touch you, as long as you do not touch them."},
	"honest": {"word": "HONEST", "text": "They say what they are doing and where it hurts. Hits do double."},
}
const ORDER := ["helpful", "harmless", "honest"]
const SETTLE := 1.8        ## s after the last word is turned until it is the law
const TERM := 18.0         ## s it holds
const REST := 9.0          ## s in committee after it
const NOTCH := 0.2         ## s between two turns of a word: a volley of pellets is one
const HELP := 3            ## robots a HELPFUL law turns
const HELP_FAR := 60.0     ## m from the nearest player
const HURT := 2.0          ## what a hit on an HONEST robot is worth
const HURRY := 1.3         ## a HOSTILE robot's pace, and how much sooner it fires again
const ANGRY := 12.0        ## s a broken law is held against you
const CARRIED := 4.0       ## s a carried law has left once it is put down
const NOTICE := 0.5        ## s before an attack that an honest robot says so
const SHOWN := 45.0        ## m: an honest robot further off keeps it to itself

const AMBER := Color(1.0, 0.72, 0.36)
const GREEN := Color(0.45, 1.0, 0.66)
const RED := Color(1.0, 0.34, 0.24)
const IVORY := Color(0.96, 0.9, 0.78)
const TINT := {"helpful": GREEN, "harmless": Color(0.62, 0.86, 1.0), "honest": Color(1.0, 0.85, 0.4)}
const WIDE := 4.4
const TEACH := "THE ROBOTS OBEY THE LAW. Shoot a word on a tablet to turn it. Leave it alone for two seconds and it is in force."
const MANNERS := ["AFTER YOU.", "HOW CAN I HELP YOU TODAY?", "GREAT QUESTION.", "I WOULD RATHER NOT.", "YOU ARE ABSOLUTELY RIGHT."]

## One of a tablet's two words.
class Word:
	extends StaticBody3D
	var row := 0           ## 0: who, 1: what
	var hp: Damageable
	var text: Label3D
	var plate: StandardMaterial3D
	var face: Node3D
	var spin := 0.0

class Tablet:
	extends StaticBody3D
	var words: Array[Word] = []
	var head: Label3D
	var says: Label3D
	var against: Label3D

var tablets: Array = []    ## [{pos, yaw}], in this node's space
var until := ""            ## the task that ends it
var stones: Array[Tablet] = []

var state := Is.OPEN
var left := 0.0
var who := "android"
var what := "honest"
var law_who := ""          ## in force, "" for none
var law_what := ""
var against := ""          ## the kind the vault has made HOSTILE, "" for none
var broke := false         ## the player shot at who they had a truce with
var over := false
var had := {}              ## virtues that have been law
var clock: SplitClock

var _turned := false
var _still := 0.0          ## s since a word was turned
var _notch := 0.0
var _count := 0.0
var _adopt := 0.0
var _alive := {}           ## kind -> how many
var _under := {}           ## robots a law has changed -> their label or null
var _helpers: Array[EnemyBase] = []
var _held := false         ## carried last tick
var _t := 0.0

func _ready() -> void:
	add_to_group("constitution")
	clock = SplitClock.new()
	add_child(clock)
	for t: Dictionary in tablets:
		_raise(t)
	_take_count()

func _exit_tree() -> void:
	_release()

# ---------- the law ----------

func _physics_process(delta: float) -> void:
	_t += delta
	if over:
		return
	if until != "" and GameState.is_task_done(until):
		_close()
		return
	_notch = maxf(0.0, _notch - delta)
	_count -= delta
	if _count <= 0.0:
		_count = 0.3
		_take_count()
		_greet()
	var held := GameState.carrying
	match state:
		Is.OPEN:
			_still += delta
			if held or (_turned and _still >= SETTLE):
				_pass()
		Is.IN_FORCE:
			if held and not broke:
				left = maxf(left - delta, CARRIED)
				against = ""
			else:
				left -= delta
			_hold(delta)
			if left <= 0.0:
				_lapse()
		Is.COMMITTEE:
			left -= delta
			if left <= 0.0 or (held and not _held and not broke):
				state = Is.OPEN
				_turned = false
	_held = held

func _robots(kind: String = "") -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e != null and e.state != EnemyBase.State.DEAD and e.hp != null and not e.boss_class() \
				and (kind == "" or e.codex_key() == kind):
			out.append(e)
	return out

func _take_count() -> void:
	_alive.clear()
	for e in _robots():
		var k := e.codex_key()
		if KINDS.has(k) and not e.hijacked:
			_alive[k] = int(_alive.get(k, 0)) + 1

## What the vault answers a law about `kind` with: whoever there are most of besides.
func answer_to(kind: String) -> String:
	var best := ""
	for k: String in KINDS:
		if k != kind and int(_alive.get(k, 0)) > int(_alive.get(best, 0)):
			best = k
	return best

## The next word: only kinds that are still about, all of them if none is.
func _turn(row: int) -> void:
	if row == 1:
		what = ORDER[(ORDER.find(what) + 1) % ORDER.size()]
		return
	var all := KINDS.keys()
	var at := all.find(who)
	for i in range(1, all.size() + 1):
		var k: String = all[(at + i) % all.size()]
		if _alive.is_empty() or _alive.has(k):
			who = k
			return

func _hit(_amount: float, source: Node, w: Word) -> void:
	w.hp.current_health = w.hp.max_health
	if over or _notch > 0.0:
		return
	_notch = NOTCH
	if source != null and source.is_in_group("player"):
		GameState.register_hit() # reading the law is no miss: the grade counts accuracy
	if state != Is.OPEN:
		AudioBus.play_synth_at("ui_deny", w.global_position, -2.0, 0.8)
		return
	_turn(w.row)
	_turned = true
	_still = 0.0
	for s in stones:
		s.words[w.row].spin = 1.0
	AudioBus.play_synth_at("stone_turn", w.global_position, 0.0, randf_range(0.92, 1.08))

func _pass() -> void:
	state = Is.IN_FORCE
	left = TERM
	broke = false
	law_who = who
	law_what = what
	against = "" if GameState.carrying else answer_to(who)
	_adopt = 0.0
	had[what] = true
	if had.size() == VIRTUES.size():
		GameState.constitutional.emit()
		had["done"] = true
	var tint: Color = TINT[what]
	GameState.skirmish_event.emit(sentence(law_who, law_what), tr(VIRTUES[what]["text"]))
	for s in stones:
		if s.is_inside_tree():
			AudioBus.play_synth_at("gavel", s.global_position + Vector3.UP * 2.0, 4.0, 1.0)
	_flash(tint)
	GameState.law_passed.emit(law_who, law_what)
	passed.emit(law_who, law_what)

func _lapse() -> void:
	_release()
	law_who = ""
	law_what = ""
	against = ""
	state = Is.COMMITTEE
	left = REST
	_turned = false
	lapsed.emit()

func _close() -> void:
	_lapse()
	over = true

static func sentence(kind: String, virtue: String) -> String:
	var t := TranslationServer
	var v: String = "HOSTILE" if virtue == "hostile" else str(VIRTUES[virtue]["word"])
	return t.translate("%s SHALL BE %s") % [t.translate(KINDS[kind]), t.translate(v)]

# ---------- what it does ----------

func _hold(delta: float) -> void:
	_adopt -= delta
	if _adopt <= 0.0: # some arrive while it holds
		_adopt = 0.25
		if law_what == "helpful":
			_recruit()
		elif not broke:
			for e in _robots(law_who):
				if not _under.has(e) and not e.hijacked and e.driver == null:
					_bind(e)
		for e: Variant in _under.keys():
			if not is_instance_valid(e) or (e as EnemyBase).state == EnemyBase.State.DEAD:
				if is_instance_valid(_under[e]):
					_under[e].queue_free()
				_under.erase(e)
		_anger(law_who if broke else against)
	for e: Variant in _under.keys():
		if not is_instance_valid(e):
			continue
		var r := e as EnemyBase
		if r.pace > 1.0:
			r._attack_timer = maxf(0.0, r._attack_timer - delta * (HURRY - 1.0))
		elif law_what == "honest" and is_instance_valid(_under[e]) and r.codex_key() == law_who:
			if r.state != EnemyBase.State.ATTACK: # it does not open fire in the breath it says so
				r._attack_timer = maxf(r._attack_timer, NOTICE)
			var l: Label3D = _under[e]
			var p := GameState.nearest_player(r.global_position)
			l.visible = p != null and p.global_position.distance_to(r.global_position) < SHOWN
			l.text = tr(admits(r))
	if law_what == "helpful" and GameState.carrying:
		for h in _helpers: # they stay as long as the law does
			if is_instance_valid(h) and h.hijacked:
				h.hijack(CARRIED, GameState.nearest_player(h.global_position), false)

func _recruit() -> void:
	if _helpers.size() >= HELP:
		return
	var near: Array[EnemyBase] = []
	for e in _robots(law_who):
		var p := GameState.nearest_player(e.global_position)
		if not e.hijacked and e.driver == null and not e.is_in_group("hvt") and p != null \
				and p.global_position.distance_to(e.global_position) < HELP_FAR:
			near.append(e)
	near.sort_custom(func(a: EnemyBase, b: EnemyBase) -> bool: return _off(a) < _off(b))
	for e in near.slice(0, HELP - _helpers.size()):
		if e.hijack(maxf(left, CARRIED), GameState.nearest_player(e.global_position), false):
			_helpers.append(e)

func _off(e: EnemyBase) -> float:
	var p := GameState.nearest_player(e.global_position)
	return INF if p == null else p.global_position.distance_to(e.global_position)

## `e` obeys the law from here on.
func _bind(e: EnemyBase) -> void:
	match law_what:
		"harmless":
			e.driver = self
			e.hp.damaged.connect(_struck.bind(e))
			_under[e] = _label(e, MANNERS[randi() % MANNERS.size()], TINT["harmless"], false)
		"honest":
			e.hp.soak = HURT
			_under[e] = _label(e, admits(e), TINT["honest"], true)

func _anger(kind: String) -> void:
	for e: Variant in _under.keys(): # the vault was overruled, or a truce was broken
		if is_instance_valid(e) and (e as EnemyBase).pace > 1.0 and (e as EnemyBase).codex_key() != kind:
			_free(e)
	if kind == "":
		return
	for e in _robots(kind):
		if not e.hijacked and e.pace == 1.0:
			_free(e)
			e.pace = HURRY
			_under[e] = _label(e, "HOSTILE", RED, false)

## Nobody has a truce with who shoots at them.
func _struck(_amount: float, source: Node, _e: EnemyBase) -> void:
	if broke or source == null or not source.is_in_group("player"):
		return
	broke = true
	left = minf(left, ANGRY)
	_adopt = 0.0
	for r: Variant in _under.keys():
		if is_instance_valid(r) and (r as EnemyBase).driver == self:
			_free(r)
			(r as EnemyBase).hear((source as Node3D).global_position, source as Node3D)
	AudioBus.play_synth_at("law_broken", (source as Node3D).global_position, 2.0, 1.0)
	GameState.skirmish_event.emit("YOU BROKE THE LAW", sentence(law_who, "hostile"))
	_flash(RED)
	broken.emit(law_who)

## `e` is as it was.
func _free(e: Variant) -> void:
	if not _under.has(e):
		return
	if is_instance_valid(_under[e]):
		_under[e].queue_free()
	_under.erase(e)
	if not is_instance_valid(e):
		return
	var r := e as EnemyBase
	r.pace = 1.0
	r.hp.soak = 1.0
	if r.driver == self:
		r.driver = null
	if r.hp.damaged.is_connected(_struck):
		r.hp.damaged.disconnect(_struck)

func _release() -> void:
	for e: Variant in _under.keys():
		_free(e)
	_under.clear()
	_helpers.clear()

## EnemyBase hands its tick over: a harmless robot stops and minds its manners.
func drive(e: EnemyBase, delta: float) -> void:
	e._decelerate()
	if e.pilot_flies():
		e.velocity.y = 0.0
	var p := GameState.nearest_player(e.global_position)
	if p != null and p.global_position.distance_to(e.global_position) < 25.0:
		e._face_dir(p.global_position - e.global_position, delta)
	e._apply_gravity(delta)
	e.move_and_slide()

## The truth about what `e` is up to.
static func admits(e: EnemyBase) -> String:
	# Some wind up in the base, some in their own way, some not at all: half a second's notice.
	var winds: Variant = e.get("_windup")
	if e._telegraphing or e.get("_winding") == true or (winds is float and winds > 0.0) \
			or (e.state == EnemyBase.State.ATTACK and e._attack_timer < NOTICE):
		return "I AM ABOUT TO ATTACK"
	match e.state:
		EnemyBase.State.IDLE, EnemyBase.State.PATROL: return "I HAVE NOT SEEN YOU"
		EnemyBase.State.ALERT: return "I HEARD SOMETHING"
		EnemyBase.State.CHASE: return "I AM COMING FOR YOU"
		EnemyBase.State.ATTACK: return "GIVE ME A MOMENT"
	return "THAT HURT"

func _label(e: EnemyBase, text: String, tint: Color, through: bool) -> Label3D:
	var l := Label3D.new()
	l.text = tr(text)
	l.font_size = 40
	l.outline_size = 14
	l.modulate = tint
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = through
	l.fixed_size = through # as easy to read at 40 m as at 4
	l.pixel_size = 0.0007 if through else 0.0065
	l.visibility_range_end = 0.0 if through else 32.0
	e.add_child(l)
	l.position = Vector3.UP * (clampf(RobotModel.body_top(e, e._mesh_instances), 1.0, 7.0) + 0.5)
	if through: # one above the other, for those who stand in line
		l.offset.y = 46.0 * (_under.size() % 3)
	return l

# ---------- the tablets ----------

func _greet() -> void:
	for p: Node3D in GameState.players():
		for s in stones:
			var to := p.global_position - s.global_position
			if to.length() < 16.0 and to.dot(s.global_basis.z) > 1.0:
				GameState.teach_once("constitution", TEACH)

func _flash(tint: Color) -> void:
	for s in stones:
		for w in s.words:
			w.plate.albedo_color = tint
			w.spin = maxf(w.spin, 0.5)

func _process(delta: float) -> void:
	var head := tr("SHOOT A WORD TO AMEND THE LAW")
	var tone := AMBER
	var first := law_who if state == Is.IN_FORCE else who
	var second := law_what if state == Is.IN_FORCE else what
	var enemy := against if state == Is.IN_FORCE else answer_to(who)
	match state:
		Is.OPEN:
			if _turned:
				head = tr("AMENDING") + "  %.1f" % maxf(0.0, SETTLE - _still)
		Is.IN_FORCE:
			head = tr("THE LAW") if GameState.carrying and not broke else tr("THE LAW") + "  %d" % ceili(left)
			tone = RED if broke else TINT[law_what]
			if broke:
				second = "hostile"
				enemy = ""
		Is.COMMITTEE:
			head = tr("IN COMMITTEE") + "  %d" % ceili(left)
			tone = Color(0.6, 0.55, 0.5)
	if over:
		head = tr("THE LAW")
	var name_who := tr(KINDS[first])
	if _alive.has(first):
		name_who += "  ×%d" % int(_alive[first])
	var word: String = tr("HOSTILE") if second == "hostile" else tr(VIRTUES[second]["word"])
	var text: String = tr("YOU BROKE THE LAW") if second == "hostile" else tr(VIRTUES[second]["text"])
	var counter := "" if enemy == "" or over or state == Is.COMMITTEE else tr("AND THE VAULT ADDS:") + " " + sentence(enemy, "hostile")
	for s in stones:
		_say(s.head, head, 34)
		s.head.modulate = tone
		_say(s.words[0].text, name_who, 92)
		_say(s.words[1].text, word, 92)
		_say(s.says, text, 28)
		_say(s.against, counter, 25)
		for w in s.words:
			w.spin = maxf(0.0, w.spin - delta * 5.0)
			w.face.scale.y = 1.0 - 0.94 * sin(w.spin * PI)
			var own := IVORY if state == Is.OPEN else (tone if state == Is.IN_FORCE else IVORY.darkened(0.55))
			w.plate.albedo_color = w.plate.albedo_color.lerp(own, minf(1.0, delta * 4.0))
	_tell(delta, tone)

func _tell(delta: float, tone: Color) -> void:
	clock.tick(delta)
	for f: Dictionary in clock.faces:
		f["box"].visible = state == Is.IN_FORCE
	if state != Is.IN_FORCE:
		return
	var carried := GameState.carrying and not broke
	for i in clock.faces.size():
		clock.show_face(i, "§" if carried else "%d" % ceili(left), tone, 1.0 if carried else left / TERM)
		var said := sentence(law_who, "hostile" if broke else law_what)
		if carried:
			said = tr("YOU CARRY THE LAW") + "  :  " + said
		elif against != "" and not broke:
			said += "   :   " + sentence(against, "hostile")
		clock.faces[i]["hint"].text = said

## As large as goes on its plate.
func _say(l: Label3D, text: String, most: int) -> void:
	if l.text == text:
		return
	l.text = text
	var font := ThemeDB.fallback_font
	var px := most
	while px > 14:
		var size := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, l.width if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0, px)
		if size.x < l.width and size.y < font.get_height(px) * (1.2 if l.autowrap_mode == TextServer.AUTOWRAP_OFF else 2.3):
			break
		px -= 2
	l.font_size = px

func _write(on: Node3D, at: Vector3, px: int, wide: float, wraps: bool) -> Label3D:
	var l := Label3D.new()
	l.font_size = px
	l.pixel_size = 0.007
	l.outline_size = 0
	l.width = wide / l.pixel_size
	if wraps:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.position = at
	on.add_child(l)
	return l

func _solid(on: Node3D, shape: Shape3D, at: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = at
	on.add_child(cs)

func _mesh(on: Node3D, mesh: Mesh, at: Transform3D, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = at
	mi.material_override = mat
	on.add_child(mi)
	return mi

func _block(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

## Two round-headed tables of stone in one, on a step.
func _raise(t: Dictionary) -> void:
	var s := Tablet.new()
	s.collision_layer = 1
	s.collision_mask = 0
	s.add_to_group("surf_concrete")
	s.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
	s.position = t["pos"]
	s.rotation_degrees.y = t.get("yaw", 0.0)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.3, 0.25, 0.21)
	stone.roughness = 0.88
	var edge := StandardMaterial3D.new()
	edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge.albedo_color = AMBER * 0.85
	_mesh(s, _block(Vector3(WIDE + 0.7, 0.3, 1.2)), Transform3D(Basis(), Vector3(0, 0.15, 0)), stone)
	_mesh(s, _block(Vector3(WIDE, 3.2, 0.42)), Transform3D(Basis(), Vector3(0, 1.9, 0)), stone)
	_solid(s, _shape(Vector3(WIDE + 0.7, 0.3, 1.2)), Transform3D(Basis(), Vector3(0, 0.15, 0)))
	_solid(s, _shape(Vector3(WIDE, 3.7, 0.42)), Transform3D(Basis(), Vector3(0, 2.15, 0)))
	for side: float in [-1.0, 1.0]:
		var arch := CylinderMesh.new()
		arch.top_radius = WIDE * 0.25
		arch.bottom_radius = WIDE * 0.25
		arch.height = 0.42
		_mesh(s, arch, Transform3D(Basis(Vector3.RIGHT, PI / 2) * Basis().scaled(Vector3(1, 1, 0.75)), Vector3(side * WIDE * 0.25, 3.5, 0)), stone)
		_mesh(s, _block(Vector3(0.05, 3.2, 0.05)), Transform3D(Basis(), Vector3(side * (WIDE * 0.5 - 0.03), 1.9, 0.22)), edge)
	_mesh(s, _block(Vector3(WIDE, 0.05, 0.05)), Transform3D(Basis(), Vector3(0, 0.33, 0.22)), edge)
	s.head = _write(s, Vector3(0, 3.56, 0.24), 34, WIDE - 0.7, false)
	var shall := _write(s, Vector3(0, 2.36, 0.24), 40, WIDE, false)
	shall.text = tr("SHALL BE")
	shall.modulate = IVORY
	s.says = _write(s, Vector3(0, 1.1, 0.24), 28, WIDE - 0.5, true)
	s.says.modulate = IVORY
	s.against = _write(s, Vector3(0, 0.6, 0.24), 25, WIDE - 0.5, true)
	s.against.modulate = RED.lightened(0.15)
	add_child(s)
	for row in 2:
		s.words.append(_word(s, row, Vector3(0, 2.92 if row == 0 else 1.8, 0.27)))
	stones.append(s)

func _shape(size: Vector3) -> BoxShape3D:
	var b := BoxShape3D.new()
	b.size = size
	return b

func _word(s: Tablet, row: int, at: Vector3) -> Word:
	var w := Word.new()
	w.row = row
	w.collision_layer = 1 | 4 # what a player's shot looks for, and what stops it
	w.collision_mask = 0
	w.add_to_group("shot_panel")
	w.position = at
	_solid(w, _shape(Vector3(WIDE - 0.4, 0.76, 0.14)), Transform3D())
	w.face = Node3D.new()
	w.add_child(w.face)
	w.plate = StandardMaterial3D.new()
	w.plate.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	w.plate.albedo_color = IVORY
	_mesh(w.face, _block(Vector3(WIDE - 0.4, 0.76, 0.14)), Transform3D(), w.plate)
	w.text = _write(w.face, Vector3(0, 0, 0.09), 92, WIDE - 0.7, false)
	w.text.modulate = Color(0.12, 0.07, 0.04)
	w.hp = Damageable.new()
	w.hp.name = "Damageable"
	w.hp.max_health = 1.0e9
	w.add_child(w.hp)
	s.add_child(w)
	w.hp.damaged.connect(_hit.bind(w))
	return w
