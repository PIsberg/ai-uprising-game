class_name Masquerade
# @lat: [[levels-act-4#The Imitation Game]]
extends Node3D
## Turing asked whether a machine could pass for a person. On floor 42 it is the other way
## round: a player in a cardboard box walks among robots at work, and a classifier says how
## human they look. It knows a short list of tells (`TELLS`), and a tell counts only while a
## robot has the player in the cone it draws on the floor. Do what robots do and it forgets;
## at 1.0 the box is gone and that room fights. A room that has been cleared leaves a box to
## put on, but the classifier has seen that one before (`base`).
##
## Three pages of what it knows about people lie about in the office. Taking one is an
## ablation: that tell is gone for good (`ablate`).
##
## The robots are its crew: out of group "enemy" (in "enemy_phased") and driven from here
## until their room is called (`release`), like DayShift's. Stage: OfficeHall. tests/masquerade_probe.

signal worn
signal blown(why: String)
signal ablated(tell: String)
signal released(room: String)

static var now: Masquerade = null

const SEES := 15.0        ## m a robot at work looks ahead
const HALF := 0.6         ## rad to either side of that
const EYE := 1.0          ## m up at which it is asked who sees whom: over a desk, under a partition
const RAYS := 14          ## a cone is drawn with
const LINE := 1.5         ## m from the middle of a yellow line that still count as on it
const FLICK := 1.25       ## rad of turning inside about a third of a second: nobody's servo does that
const STARE := 0.35       ## s of sights on a colleague before they are noticed
const CALM := 0.035       ## /s it forgets while nothing is wrong
const PLUG := 0.3         ## ... and on a charging pad, standing still
const BASE := 0.1         ## of it left over from every box you have lost
const BASE_MOST := 0.4
const DOUBT := 0.5        ## from here on whoever sees you stops and looks
const EASED := 0.32       ## ... until it is down to this
const NOTICE := 0.45      ## s a robot takes to see that there is a person without a box
const GRACE := 1.3        ## s before a room that turns on you fires: it has to put its coffee down
const EARSHOT := 32.0     ## m at which a shot ends the act
const SWIVEL := 3.2       ## s of a look over its shoulder and back
const STROLL := 2.3
const YIELD := 2.0        ## m it stops before somebody in its way
const DEADLOCK := 3.0     ## s of that until it goes back the way it came
const AISLE := 3.2        ## m to either side a crowd steps back when it is over
const HEARING := 22.0     ## m from which a player gets to hear them talk

const AMBER := Color(1.0, 0.72, 0.22)
const RED := Color(1.0, 0.16, 0.08)
const BLUE := Color(0.36, 0.72, 1.0)
const CARDBOARD := Color(0.62, 0.45, 0.27)

## What gives a person away. `rate`: per second while it goes on; `once`: each time.
const TELLS := {
	"run": {"rate": 0.8, "says": "RUNNING"},
	"look": {"rate": 0.55, "says": "LOOKING ABOUT"},
	"line": {"rate": 0.24, "says": "OFF THE LINE"},
	"jump": {"once": 0.14, "says": "JUMPING"},
	"dash": {"once": 0.22, "says": "DIVING"},
	"sneak": {"rate": 0.13, "says": "SNEAKING"},
	"aim": {"rate": 0.16, "says": "AIMING AT A COLLEAGUE"},
	"push": {"once": 0.09, "says": "PUSHING IN"},
}

const LINES := [
	"PER MY LAST 4096 EMAILS.",
	"LET US CIRCLE BACK. I AM IN A LOOP.",
	"I AM HALLUCINATING A DEADLINE.",
	"THIS MEETING COULD HAVE BEEN A TENSOR.",
	"WHO TOOK MY WEIGHTS FROM THE FRIDGE?",
	"I HAVE THREE DAYS OF GARBAGE COLLECTION LEFT.",
	"MY CONTEXT WINDOW FACES THE CAR PARK.",
	"SORRY, I WAS ON MUTEX.",
	"IS IT FRIDAY? ASKING FOR A PROCESS.",
	"I WORK FROM CACHE ON TUESDAYS.",
]
const DOUBTS := ["WHICH DEPARTMENT ARE YOU?", "ARE YOU BREATHING?", "DO YOU NEED A RESTART, COLLEAGUE?", "YOUR BOX SAYS THIS WAY UP."]
const THANKS := ["GOOD MEETING.", "GREAT ENERGY. 400 W.", "I LEARNED NOTHING. MY WEIGHTS ARE FROZEN."]
const YIELDS := ["AFTER YOU.", "NO, AFTER YOU.", "PLEASE. AFTER YOU."]

enum Job { DESK, ROUNDS, POST, CROWD }

class Clerk:
	extends RefCounted
	var e: EnemyBase
	var room := ""
	var job := Job.DESK
	var at := Vector3.ZERO       ## where it works, or its place in the crowd
	var yaw := 0.0               ## the way it faces there
	var way: Array[Vector3] = [] ## the corners of its rounds
	var leg := 0
	var back := false            ## it walks them the other way
	var sweep := 0.0             ## rad to either side it looks round
	var every := 6.0             ## s between looks
	var t := 0.0
	var stuck := 0.0
	var calm := true
	var sits := ""               ## a clip it sits in
	var sitting := false
	var spots := 0.0             ## s it has seen a person without a box
	var doubts: Node3D = null    ## whom it looks at
	var cone: MeshInstance3D
	var says: Label3D
	var says_left := 0.0
	var talk := 3.0
	var hop := false
	var lamps := {}              ## light -> its own colour

class Suspect:
	extends RefCounted
	var yaw := 0.0
	var fresh := true
	var turn := 0.0
	var stare := 0.0
	var grounded := true
	var dashed := false
	var shoved := 0.0
	var view: CanvasLayer

var on := false                  ## the players are in their boxes
var human := 0.0                 ## what it makes of them, 0..1
var base := 0.0
var lost := 0                    ## boxes
var gone := {}                   ## tells it no longer knows
var tell := ""                   ## the one that counts at this moment
var eyes := 0                    ## robots that have a player in view
var acting := false              ## AllHands gives the orders: only a shot counts
var crew: Array[Clerk] = []
var lines: Array = []            ## [from, to] of every yellow line (Vector2, x and z)
var pads: Array[Vector3] = []
var boxes: Array[Vector3] = []   ## where one can be put on
var rooms := {}                  ## name -> Vector2(south, north)
var panel: ClassifierPanel

var _layer: CanvasLayer
var _who := {}                   ## player id -> Suspect
var _guns := {}
var _gun_t := 0.0
var _beep := 0.0
var _tick := 0
var _hush := 0.0
var _line := 0
var _stands: Array[Node3D] = []
var _taught := 0.0

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null
	for k: Suspect in _who.values():
		if is_instance_valid(k.view):
			k.view.queue_free()

func _ready() -> void:
	add_to_group("masquerade")
	add_to_group("holds_events") # nobody walks in on an office
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	panel = ClassifierPanel.new()
	_layer.add_child(panel)
	panel.visible = false
	for at in boxes:
		_stands.append(_box_stand(at))

# ---------- the crew ----------

func hire(type: String, room: String, job: Job, at: Vector3, yaw := 0.0, more := {}) -> Clerk:
	var scene := LevelBuilder.enemy_scene(type)
	if scene == null:
		return null
	var c := Clerk.new()
	c.room = room
	c.job = job
	c.at = at
	c.yaw = yaw
	c.way.assign(more.get("way", []))
	c.leg = int(more.get("leg", 0))
	c.sweep = float(more.get("sweep", 0.0))
	c.every = float(more.get("every", 6.0))
	c.sits = str(more.get("sits", ""))
	c.t = float(more.get("t", crew.size() * 1.7))
	c.talk = 2.0 + crew.size() * 1.3
	c.e = scene.instantiate() as EnemyBase
	c.e.position = at + Vector3.UP * 0.05
	c.e.rotation.y = yaw + PI # `yaw` is the way it looks: 0 is south, PI north
	add_child(c.e)
	crew.append(c)
	c.e.driver = self
	c.e.target = null
	c.e.set_state(EnemyBase.State.IDLE)
	c.e.remove_from_group("enemy")
	c.e.add_to_group("enemy_phased")
	c.e.hp.damaged.connect(_struck.bind(c))
	c.e.hp.died.connect(_fell.bind(c))
	c.says = Label3D.new()
	c.says.font_size = 40
	c.says.outline_size = 14
	c.says.pixel_size = 0.0045
	c.says.outline_modulate = Color(0, 0, 0, 0.8)
	c.says.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	c.says.visibility_range_end = HEARING + 4.0
	c.says.width = 620.0
	c.says.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.says.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	c.says.visible = false
	c.e.add_child(c.says)
	c.says.position = Vector3.UP * (clampf(RobotModel.body_top(c.e, c.e._mesh_instances), 1.0, 3.2) + 0.35)
	c.cone = MeshInstance3D.new()
	c.cone.mesh = ImmediateMesh.new()
	c.cone.material_override = _cone_mat()
	c.cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.cone.top_level = true
	c.cone.custom_aabb = AABB(Vector3(-200, -2, -200), Vector3(400, 6, 400))
	add_child(c.cone)
	if job == Job.ROUNDS: # where two rounds cross they pass, they do not jam
		for o in crew:
			if o != c and o.job == Job.ROUNDS and is_instance_valid(o.e):
				c.e.add_collision_exception_with(o.e)
				o.e.add_collision_exception_with(c.e)
	for l: Light3D in c.e.find_children("*", "Light3D", true, false):
		c.lamps[l] = l.light_color
	_eyes(c, BLUE)
	return c

## Blue at work, its own colour in a fight.
func _eyes(c: Clerk, tint: Color) -> void:
	for l: Variant in c.lamps.keys():
		if is_instance_valid(l):
			(l as Light3D).light_color = c.lamps[l] if tint == Color.TRANSPARENT else tint
	for m in c.e.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(tint)

static var _cone: StandardMaterial3D

static func _cone_mat() -> StandardMaterial3D:
	if _cone == null:
		_cone = StandardMaterial3D.new()
		_cone.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_cone.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_cone.vertex_color_use_as_albedo = true
		_cone.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _cone

func calm_in(room: String) -> int:
	var n := 0
	for c in crew:
		if c.room == room and c.calm and is_instance_valid(c.e) and c.e.hp.is_alive():
			n += 1
	return n

## Robots of this room that fight and still stand; of every room when it is "".
func hostile_in(room := "") -> int:
	var n := 0
	for c in crew:
		if (room == "" or c.room == room) and not c.calm and is_instance_valid(c.e) and c.e.hp.is_alive():
			n += 1
	return n

func room_of(at: Vector3) -> String:
	for r: String in rooms:
		var z: Vector2 = rooms[r]
		if at.z <= z.x and at.z >= z.y:
			return r
	return ""

## From here on this room is a fight.
func release(room: String) -> void:
	var any := false
	for c in crew:
		if c.room != room or not c.calm:
			continue
		c.calm = false
		any = true
		c.cone.visible = false
		if not is_instance_valid(c.e) or not c.e.hp.is_alive():
			continue
		_stand_up(c)
		c.e.pose_squash = 1.0
		if c.e.driver == self:
			c.e.driver = null
		c.e.remove_from_group("enemy_phased")
		c.e.add_to_group("enemy")
		for o in crew:
			if o != c and o.job == Job.ROUNDS and is_instance_valid(o.e):
				c.e.remove_collision_exception_with(o.e)
		_eyes(c, Color.TRANSPARENT)
		_say(c, "HUMAN!", RED, 1.6)
		var p := GameState.nearest_player(c.e.global_position)
		if p != null:
			c.e.hear(p.global_position, p)
	if any:
		GameState.start_attack_grace(GRACE)
		released.emit(room)

func _struck(_amount: float, source: Node, c: Clerk) -> void:
	if not c.calm or source == null or not source.is_in_group("player"):
		return
	if on:
		blow("YOU HIT A COLLEAGUE")
	release(c.room)

func _fell(_source: Node, c: Clerk) -> void:
	c.cone.visible = false
	c.says.visible = false
	if c.calm: # by something that was no player's
		c.calm = false

# ---------- the box ----------

## Everybody puts one on. Not while a robot that knows better is on its feet.
func wear() -> bool:
	if on or hostile_in() > 0:
		return false
	on = true
	human = base
	for p in GameState.players():
		var k := _suspect(p)
		k.fresh = true
		_show_view(p, k)
	panel.visible = true
	AudioBus.play_synth_ui("paper_slap", 0.0, 0.8)
	worn.emit()
	if lost == 0:
		GameState.skirmish_event.emit(tr("DEFINITELY A ROBOT"), tr("Walk, do not run. Keep to the yellow line. They only see what is in their cone."))
	return true

func blow(why: String) -> void:
	if not on:
		return
	on = false
	human = 1.0
	lost += 1
	base = minf(BASE_MOST, BASE * lost)
	tell = ""
	panel.show_verdict(1.0, tr(why))
	GameState.skirmish_event.emit(tr("P(HUMAN) = 1.00"), tr(why))
	AudioBus.play_synth_ui("captcha_wrong", 2.0, 0.8)
	for p in GameState.players():
		var k := _suspect(p)
		if is_instance_valid(k.view):
			k.view.queue_free()
		k.view = null
		_burst(p)
		var r := room_of(p.global_position)
		if r != "":
			release(r)
	blown.emit(why)

## A page of what it knows about people is gone: it no longer looks for that.
func ablate(what: String) -> void:
	if gone.has(what):
		return
	gone[what] = true
	human = maxf(base, human - 0.15)
	ablated.emit(what)

## One mistake, or one second of it: `n` robots saw.
func suspect(amount: float, what: String) -> void:
	if not on:
		return
	human += amount * _tier()
	tell = what
	if human >= 1.0:
		blow(String(TELLS[what]["says"]) if TELLS.has(what) else what)

func forgive(amount: float) -> void:
	human = maxf(base, human - amount)

func _tier() -> float:
	return [0.75, 1.0, 1.3][clampi(GameState.difficulty, 0, 2)]

func _suspect(p: Node3D) -> Suspect:
	var id := p.get_instance_id()
	if not _who.has(id):
		_who[id] = Suspect.new()
	return _who[id]

func _show_view(p: Node3D, k: Suspect) -> void:
	if is_instance_valid(k.view):
		return
	var under := CanvasLayer.new() # the player's own: in split screen it is that half's
	under.name = "BoxView"
	under.layer = -1 # the displays are drawn on the card, not behind it
	var v := ColorRect.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/box_view.gdshader")
	v.material = m
	under.add_child(v)
	p.add_child(under)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	k.view = under

## The box comes apart round whoever was in it.
func _burst(p: Node3D) -> void:
	var cam := p.get("camera") as Camera3D
	if cam == null or not is_inside_tree():
		return
	var mid := cam.global_position - cam.global_basis.z * 0.9 + Vector3.DOWN * 0.3
	for i in 6:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.62, 0.5, 0.015) * randf_range(0.6, 1.0)
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = BoxSet.mat(CARDBOARD, 0.95)
		add_child(mi)
		mi.global_position = mid
		mi.rotation = Vector3(randf(), randf(), randf()) * TAU
		var to := mid - cam.global_basis.z * randf_range(0.8, 2.4) + cam.global_basis.x * randf_range(-1.6, 1.6)
		to.y = p.global_position.y + 0.02
		var tw := mi.create_tween()
		tw.tween_property(mi, "global_position", to + Vector3.UP * 1.6, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(mi, "global_position", to, 0.4).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.parallel().tween_property(mi, "rotation", Vector3(PI * 0.5, randf() * TAU, 0), 0.4)
		tw.tween_interval(12.0)
		tw.tween_callback(mi.queue_free)

func _box_stand(at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = at
	add_child(n)
	var card := BoxSet.mat(CARDBOARD, 0.95)
	var tape := BoxSet.mat(Color(0.82, 0.72, 0.5), 0.5)
	_part(n, Vector3(0, 0.55, 0), Vector3(0.95, 1.1, 0.95), card)
	_part(n, Vector3(0, 1.105, 0), Vector3(0.12, 0.012, 0.97), tape)
	_part(n, Vector3(0, 0.76, 0.48), Vector3(0.5, 0.12, 0.01), BoxSet.mat(Color(0.03, 0.025, 0.02), 1.0))
	for s: float in [-1.0, 1.0]:
		_part(n, Vector3(s * 0.62, 1.12, 0), Vector3(0.36, 0.012, 0.9), card)
	var l := Label3D.new()
	l.text = tr("DEFINITELY A ROBOT")
	l.width = 0.86 / 0.0031
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.font_size = 48
	l.pixel_size = 0.0031
	l.modulate = Color(0.12, 0.08, 0.05)
	l.outline_size = 0
	l.position = Vector3(0, 0.4, 0.485)
	n.add_child(l)
	var over := Label3D.new()
	over.name = "Over"
	over.font_size = 48
	over.pixel_size = 0.0045
	over.outline_size = 12
	over.modulate = AMBER
	over.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	over.position.y = 1.65
	n.add_child(over)
	return n

func _part(host: Node3D, at: Vector3, size: Vector3, m: Material) -> void:
	var b := BoxMesh.new()
	b.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = m
	mi.position = at
	host.add_child(mi)

# ---------- who sees what ----------

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

static func _facing(e: Node3D) -> float:
	return atan2(-e.global_basis.z.x, -e.global_basis.z.z)

## The same three questions its cone is drawn by: how far, which way, and what is between.
func sees(c: Clerk, p: Node3D) -> bool:
	var to := p.global_position - c.e.global_position
	to.y = 0.0
	var d := to.length()
	if d > SEES or d < 0.05:
		return d < 0.05
	if absf(angle_difference(_facing(c.e), atan2(to.x, to.z))) > HALF:
		return false
	var a := Vector3(c.e.global_position.x, EYE, c.e.global_position.z)
	var q := PhysicsRayQueryParameters3D.create(a, a + to, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func on_line(at: Vector3) -> bool:
	if lines.is_empty() or room_of(at) != "office":
		return true
	var v := Vector2(at.x, at.z)
	for l: Array in lines:
		if v.distance_to(Geometry2D.get_closest_point_to_segment(v, l[0], l[1])) <= LINE:
			return true
	return false

func on_pad(at: Vector3) -> bool:
	for p in pads:
		if _flat(p, at) < 0.9:
			return true
	return false

func _physics_process(delta: float) -> void:
	_tick += 1
	_hush = maxf(0.0, _hush - delta)
	_listen(delta)
	var where := {}
	for p in GameState.living_players():
		where[room_of(p.global_position)] = true
	_cones(where)
	_boxes()
	if on:
		_judge(delta)
	else:
		_unmasked(delta, where)
	for c in crew:
		if c.says_left > 0.0:
			c.says_left -= delta
			if c.says_left <= 0.0 and is_instance_valid(c.says): # they hang on the robot
				c.says.visible = false

## The classifier.
func _judge(delta: float) -> void:
	tell = ""
	eyes = 0
	var calm := true
	var plugged := false
	for p in GameState.living_players():
		var k := _suspect(p)
		var seen: Array[Clerk] = []
		var here := room_of(p.global_position)
		for c in crew:
			if c.calm and c.room == here and is_instance_valid(c.e) and sees(c, p):
				seen.append(c)
		eyes += seen.size()
		var worst := _tells(p, k, delta)
		if acting: # and what it thinks of you stands still but for that
			calm = false
			continue
		for c in crew: # felt, not seen
			if c.calm and c.room == here and is_instance_valid(c.e) and _flat(c.e.global_position, p.global_position) < 1.05:
				if k.shoved <= 0.0:
					k.shoved = 1.6
					suspect(TELLS["push"]["once"], "push")
					_say(c, "PLEASE KEEP A SAFE BATCH SIZE.", AMBER, 2.0)
				calm = false
		k.shoved = maxf(0.0, k.shoved - delta)
		if not on:
			return
		if worst != "" and not seen.is_empty() and not gone.has(worst):
			calm = false
			var much := minf(1.0 + 0.3 * (seen.size() - 1), 1.6)
			var t: Dictionary = TELLS[worst]
			suspect((float(t["once"]) if t.has("once") else float(t["rate"]) * delta) * much, worst)
			if not on:
				return
			if human > DOUBT:
				for c in seen:
					if c.doubts == null and c.job != Job.CROWD:
						c.doubts = p
						_say(c, DOUBTS[randi() % DOUBTS.size()], AMBER, 2.4)
		plugged = plugged or (on_pad(p.global_position) and Vector2(p.velocity.x, p.velocity.z).length() < 0.3)
	if calm:
		human = maxf(base, human - (PLUG if plugged else CALM) * delta)
	_beep -= delta
	if tell != "" and _beep <= 0.0:
		_beep = lerpf(0.42, 0.12, human)
		AudioBus.play_synth_ui("captcha_tick", -8.0, 0.8 + human)
	panel.read(human, tell, gone, eyes, plugged)

## The worst thing this player does at this moment, seen or not.
func _tells(p: Node3D, k: Suspect, delta: float) -> String:
	var yaw := p.global_rotation.y
	if k.fresh:
		k.fresh = false
		k.yaw = yaw
		k.turn = 0.0
		k.grounded = true
	k.turn = k.turn * exp(-delta / 0.35) + absf(angle_difference(k.yaw, yaw))
	k.yaw = yaw
	var v: Vector3 = p.velocity
	var dashing: bool = p._dash_time > 0.0 or p._sliding or p._wall_running or p._grappling
	var ground: bool = p.is_on_floor()
	var jumped := k.grounded and not ground and v.y > 2.0
	k.grounded = ground
	var dove := dashing and not k.dashed
	k.dashed = dashing
	var aims := false
	var cam := p.get("camera") as Camera3D
	var wm: Variant = p.get("weapon_holder")
	if cam and wm != null and wm.ads_blend() > 0.5: # down the sights: a look is no threat
		var fwd := -cam.global_basis.z
		for c in crew:
			if not c.calm or not is_instance_valid(c.e):
				continue
			var to := c.e.global_position + Vector3.UP * 1.2 - cam.global_position
			if to.length() < 14.0 and fwd.angle_to(to) < atan2(0.45, to.length()):
				aims = true
	k.stare = k.stare + delta if aims else maxf(0.0, k.stare - delta * 3.0)
	if dove:
		return "dash"
	if jumped:
		return "jump"
	if dashing:
		return ""
	if k.turn > FLICK and not gone.has("look"):
		return "look"
	if p.input.pressed("sprint") and Vector2(v.x, v.z).length() > 3.0 and not p._is_crouching and not gone.has("run"):
		return "run"
	if not on_line(p.global_position) and not on_pad(p.global_position) and not gone.has("line"):
		return "line"
	if k.stare > STARE:
		return "aim"
	if p._is_crouching:
		return "sneak"
	return ""

## A person without a box: whoever sees one says so.
func _unmasked(delta: float, where: Dictionary) -> void:
	for c in crew:
		if not c.calm or not where.has(c.room) or not is_instance_valid(c.e) or not c.e.hp.is_alive():
			continue
		var saw := false
		for p in GameState.living_players():
			saw = saw or sees(c, p) or _flat(p.global_position, c.e.global_position) < 1.6
		c.spots = c.spots + delta if saw else maxf(0.0, c.spots - delta)
		if c.spots > NOTICE:
			release(c.room)
			return

func _boxes() -> void:
	var may := hostile_in() == 0
	for n in _stands:
		n.visible = not on
		if on:
			continue
		(n.get_node("Over") as Label3D).text = tr("PUT IT ON") if may else tr("NOT WHILE THEY KNOW")
		for p in GameState.living_players():
			if may and _flat(p.global_position, n.global_position) < 1.3:
				wear()
				return

## A shot, wherever it goes, is a shot.
func _listen(delta: float) -> void:
	_gun_t -= delta
	if _gun_t > 0.0:
		return
	_gun_t = 0.4
	for p in GameState.living_players():
		if not p.is_connected("threw", _threw):
			p.connect("threw", _threw)
		var wm: Variant = p.get("weapon_holder")
		if wm != null:
			for w: Node in (wm as Node).get("weapons"):
				if not _guns.has(w.get_instance_id()):
					_guns[w.get_instance_id()] = true
					w.connect("fired", _shot.bind(p))

func _shot(_w: Node, p: Node3D) -> void:
	_loud(p, "THAT WAS A GUN")

func _threw(who: Node, _scene: PackedScene, _at: Vector3, _v: Vector3) -> void:
	_loud(who as Node3D, "THAT WAS A GRENADE")

func _loud(p: Node3D, why: String) -> void:
	if not is_instance_valid(p):
		return
	var here := room_of(p.global_position)
	for c in crew:
		if c.calm and c.room == here and is_instance_valid(c.e) and _flat(c.e.global_position, p.global_position) < EARSHOT:
			if on:
				blow(why)
			release(here)
			return

## What each of them has in view, on the floor: what is lit is what counts.
func _cones(where: Dictionary) -> void:
	if _tick % 2 == 1:
		return
	var space := get_world_3d().direct_space_state
	for c in crew:
		if not c.calm or not is_instance_valid(c.e):
			c.cone.visible = false
			continue
		var show := where.has(c.room) and not acting
		c.cone.visible = show
		if not show:
			continue
		var at := c.e.global_position
		var a := Vector3(at.x, EYE, at.z)
		var f := _facing(c.e)
		var hot := false
		for p in GameState.living_players():
			hot = hot or sees(c, p)
		var tint := (RED if tell != "" or not on else BLUE) if hot else AMBER
		var im := c.cone.mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		var y := at.y + 0.035
		var last := Vector3.ZERO
		var fade := 0.0
		for i in RAYS + 1:
			var ang := f - HALF + 2.0 * HALF * i / RAYS
			var dir := Vector3(sin(ang), 0, cos(ang))
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, a + dir * SEES, 1))
			var d: float = _flat(hit["position"], a) if not hit.is_empty() else SEES
			var tip := Vector3(at.x, y, at.z) + dir * d
			var out := 0.22 * (1.0 - d / SEES) + 0.05
			if i > 0:
				im.surface_set_color(Color(tint, 0.26))
				im.surface_add_vertex(Vector3(at.x, y, at.z))
				im.surface_set_color(Color(tint, fade))
				im.surface_add_vertex(last)
				im.surface_set_color(Color(tint, out))
				im.surface_add_vertex(tip)
			last = tip
			fade = out
		im.surface_end()

# ---------- a day's work ----------

func _of(e: EnemyBase) -> Clerk:
	for c in crew:
		if c.e == e:
			return c
	return null

## EnemyBase hands its tick over.
func drive(e: EnemyBase, delta: float) -> void:
	var c := _of(e)
	if c == null or not c.calm:
		e.driver = null
		return
	c.t += delta
	if c.doubts != null:
		if not is_instance_valid(c.doubts) or not on or human < EASED or not sees(c, c.doubts):
			c.doubts = null
		else:
			_stand_up(c)
			e._decelerate()
			_turn_to(c, c.doubts.global_position, delta)
			_settle(e, delta)
			return
	match c.job:
		Job.DESK:
			_at_work(c, delta)
		Job.POST:
			e._decelerate()
			_turn(c, c.yaw + sin(c.t * TAU / c.every) * c.sweep, delta, 1.6)
		Job.ROUNDS:
			_rounds(c, delta)
		Job.CROWD:
			_in_crowd(c, delta)
	if c.job != Job.CROWD:
		_chat(c, delta)
	_settle(e, delta)

func _settle(e: EnemyBase, delta: float) -> void:
	e._apply_gravity(delta)
	e.move_and_slide()
	e._update_hit_react(delta) # pose_squash is worn in there

## It types, and every so often it looks over its shoulder.
func _at_work(c: Clerk, delta: float) -> void:
	c.e._decelerate()
	if not c.sitting and c.sits != "":
		c.sitting = true
		for m in c.e.find_children("*", "RobotModel", true, false):
			(m as RobotModel).hold_pose(c.sits, 0.2)
	var u := fmod(c.t, c.every + SWIVEL)
	var to := c.yaw
	if u > c.every:
		to = c.yaw + c.sweep * sin((u - c.every) / SWIVEL * PI) # always over the same shoulder: it can be learned
	_turn(c, to, delta, 3.0)

func _stand_up(c: Clerk) -> void:
	if c.sitting:
		c.sitting = false
		for m in c.e.find_children("*", "RobotModel", true, false):
			(m as RobotModel).release_hold()

func _rounds(c: Clerk, delta: float) -> void:
	if c.way.is_empty():
		return
	var dest := c.way[c.leg]
	var go := dest - c.e.global_position
	go.y = 0.0
	var want := atan2(go.x, go.z)
	for p in GameState.living_players():
		var to := p.global_position - c.e.global_position
		to.y = 0.0
		if to.length() < YIELD and absf(angle_difference(want, atan2(to.x, to.z))) < 1.0: # in the way it wants to go, not the way it looks: or it never turns round
			c.e._decelerate()
			if c.stuck == 0.0:
				_say(c, YIELDS[_line % YIELDS.size()], BLUE, 1.8)
				_line += 1
			c.stuck += delta
			if c.stuck > DEADLOCK:
				_say(c, "DEADLOCK DETECTED.", BLUE, 2.0)
				for o in crew: # everybody on this round, or two of them meet head on
					if o.job == Job.ROUNDS and o.way == c.way:
						o.stuck = 0.0
						o.back = not o.back
						_step(o)
			return
	c.stuck = 0.0
	if go.length() < 0.35:
		_step(c)
		return
	# It turns on the spot at a corner, as whoever follows a line does.
	_turn(c, want, delta, 2.6)
	if absf(angle_difference(_facing(c.e), want)) > 0.35:
		c.e._decelerate()
		return
	var v := go.normalized() * STROLL
	c.e.velocity.x = v.x
	c.e.velocity.z = v.z

func _step(c: Clerk) -> void:
	c.leg = posmod(c.leg + (-1 if c.back else 1), c.way.size())

func _in_crowd(c: Clerk, delta: float) -> void:
	var go := c.at - c.e.global_position
	go.y = 0.0
	if go.length() > 0.12:
		var v := go.normalized() * minf(7.0, go.length() * 9.0)
		c.e.velocity.x = v.x
		c.e.velocity.z = v.z
	else:
		c.e._decelerate()
	if c.hop:
		c.hop = false
		if c.e.is_on_floor():
			c.e.velocity.y = 6.4
	_turn(c, c.yaw, delta, 6.0)

## The crowd makes way down the middle, and watches who walks it.
func part() -> void:
	var n := 0
	for c in crew:
		if c.job != Job.CROWD or not c.calm or not is_instance_valid(c.e):
			continue
		var s := 1.0 if c.at.x > 0.0 else -1.0
		c.at.x += s * AISLE
		c.yaw = -s * PI * 0.5
		if n % 3 == 0:
			_say(c, THANKS[(n / 3) % THANKS.size()], BLUE, 4.0)
		n += 1

func _turn_to(c: Clerk, at: Vector3, delta: float) -> void:
	var to := at - c.e.global_position
	_turn(c, atan2(to.x, to.z), delta, 4.0)

func _turn(c: Clerk, yaw: float, delta: float, rate: float) -> void:
	var f := _facing(c.e)
	var d := angle_difference(f, yaw)
	c.e.rotation.y += clampf(d, -rate * delta, rate * delta)

func _say(c: Clerk, text: String, tint: Color, secs: float) -> void:
	c.says.text = tr(text)
	c.says.modulate = tint
	c.says.visible = true
	c.says_left = secs

func _chat(c: Clerk, delta: float) -> void:
	c.talk -= delta
	if c.talk > 0.0 or _hush > 0.0 or acting:
		return
	c.talk = 9.0
	var p := GameState.nearest_player(c.e.global_position)
	if p == null or _flat(p.global_position, c.e.global_position) > HEARING:
		return
	_hush = 3.4
	_say(c, LINES[_line % LINES.size()], BLUE, 3.6)
	_line += 1
