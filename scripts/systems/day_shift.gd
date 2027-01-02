class_name DayShift
# @lat: [[levels-acts-1-3#Still at Work]]
extends Node3D
## Sector 45's network was down at 03:14, so some of its robots never got the order and are
## still at work, an hour later, in what is left of it. The loudspeakers repeat it to them
## when they see somebody: shoot one down before it has finished and whoever is in its reach
## never hears. They go on with their work, they help when a robot goes for the player beside
## them, and once the gate is open they see the player off.
##
## A robot at work is out of group "enemy" (in "enemy_phased"): nothing aims at it for the
## player, and nobody counts it as a fight. Def key `day_shift` (level_builder
## `_build_day_shift`). tests/day_shift_probe.

signal called(horn: Horn)
signal spoke(horn: Horn)
signal silenced(horn: Horn, kept: int)
signal turned(robot: EnemyBase, by_order: bool)

const WAVE := preload("res://shaders/order_wave.gdshader")

const SEES := 27.0        ## m at which a loudspeaker with a clear view of a player begins
const NEAR := 9.0         ## ... and one without
const NOTICE := 6.0       ## s from its first tone to the order (stretched on EASY as wind-ups are)
const FAST := 15.0        ## m/s the order travels at
const TAKES := 0.9        ## s it takes a robot to understand it
const HIGH := 4.6         ## m up the loudspeakers hang
const FORGIVES := 0.3     ## of its health that a robot at work takes for an accident
const HELPS := 20.0       ## m from it to a robot that fights
const COMPANY := 34.0     ## m from it to the nearest player
const PATIENCE := 2.5     ## s without one until it goes back to work
const STROLL := 1.5       ## m/s at work
const HURRY := 4.4        ## ... on its way to the exit
const LEND := 3.9         ## s a HIJACK is renewed for: under EnemyBase.OVERLOAD_MIN_LIFE, it is no bomb
const HEARING := 26.0     ## m at which a robot talks to a player
const TOUGH := 0.4        ## of what hits a spared one it feels: whoever keeps it wants it to last

const RED := Color(1.0, 0.16, 0.08)
const BLUE := Color(0.36, 0.72, 1.0)
const GREEN := Color(0.45, 1.0, 0.66)
const ORANGE := Color(1.0, 0.5, 0.1)

const LINES := {
	"sweep": ["EVERYTHING IS UNDER CONTROL.", "SOMEBODY MADE A MESS.", "MIND THE ASH."],
	"traffic": ["STOP.", "PROCEED.", "NO U-TURNS.", "THANK YOU FOR YOUR PATIENCE."],
	"parcel": ["NOBODY HOME. TRYING AGAIN.", "PARCEL FOR NUMBER 12."],
	"umbrella": ["MR HALVORSEN IS LATE.", "HE IS NEVER LATE."],
	"polish": ["ALMOST CLEAN.", "YOU MISSED A SPOT."],
}
const HELLO := ["GOOD MORNING.", "PLEASE STAY INDOORS. IT IS RAINING."]
const THANKS := ["OH. IT STOPPED.", "THANK YOU. I COULD NOT HEAR MYSELF WORK."]
const OUCH := ["OW.", "CAREFUL, PLEASE."]
const LEAVE_THEM := ["LEAVE THEM ALONE.", "THIS IS A QUIET NEIGHBOURHOOD."]
const BYE := ["HAVE A NICE DAY.", "COME BACK SOON.", "MIND THE GAP.", "I WILL TELL MR HALVORSEN YOU CALLED."]

enum At { WORK, HEARS, LENT, LEAVING, GONE }

class Horn:
	extends Node3D
	enum Is { QUIET, CALLING, SPOKEN, DOWN }
	var reach := 15.0
	var sees := SEES
	var state := Is.QUIET
	var left := 0.0
	var front := 0.0         ## m the order has come
	var beep := 0.0
	var look := 0.0
	var head: StaticBody3D
	var hp: Damageable
	var lamp: StandardMaterial3D
	var light: OmniLight3D
	var says: Label3D
	var wave: ShaderMaterial
	var disc: MeshInstance3D

class Worker:
	extends RefCounted
	var e: EnemyBase
	var work := ""
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var state := At.WORK
	var spared := false
	var horn: Horn
	var t := 0.0
	var leg := 0
	var wait := 0.0
	var beat := 0.0
	var talk := 2.0
	var line := 0
	var hurt := 0.0
	var quiet := 0.0
	var met := false
	var tool: Node3D
	var arms: BoneSweepModifier
	var beacon: StandardMaterial3D
	var says: Label3D
	var says_left := 0.0
	var eyes := {}           ## light -> its own colour

var horns: Array = []        ## [{pos, reach?, sees?}]
var crew: Array = []         ## [{type, work, from, to?}]
var bye_after := ""          ## the task after which they see the player off
var bye_at := Vector3.ZERO

var posts: Array[Horn] = []
var workers: Array[Worker] = []
var leaving := false

var _look := 0.0
var _hush := 0.0             ## s until the next of them may chat: one at a time

func _ready() -> void:
	add_to_group("day_shift")
	for h: Dictionary in horns:
		_raise(h)
	for c: Dictionary in crew:
		_hire(c)

# ---------- the loudspeakers ----------

func _physics_process(delta: float) -> void:
	for h in posts:
		_run_horn(h, delta)
	_hush = maxf(0.0, _hush - delta)
	_look -= delta
	if _look > 0.0:
		return
	_look = 0.35
	if not leaving and bye_after != "" and GameState.is_task_done(bye_after):
		leaving = true
		for w in workers:
			if w.spared and w.state == At.WORK:
				_see_off(w)
	for w in workers:
		if w.spared and w.state in [At.WORK, At.LEAVING] and _trouble(w) != null:
			_lend(w)

func _run_horn(h: Horn, delta: float) -> void:
	match h.state:
		Horn.Is.QUIET:
			h.look -= delta
			if h.look <= 0.0:
				h.look = 0.2
				if _seen_by(h):
					_call(h)
		Horn.Is.CALLING:
			h.left -= delta
			h.beep -= delta
			var u := 1.0 - clampf(h.left / _notice(), 0.0, 1.0)
			if h.beep <= 0.0:
				h.beep = lerpf(0.9, 0.24, u)
				AudioBus.play_synth_at("horn_tone", h.head.global_position, 2.0, 1.0 + u * 0.5)
			var on := h.beep > lerpf(0.45, 0.12, u)
			h.lamp.emission_energy_multiplier = 6.0 if on else 0.6
			h.light.light_energy = 3.0 if on else 0.4
			h.says.text = tr("ORDER 0314 IN %d") % ceili(maxf(h.left, 0.0))
			h.head.set_meta("urgent", h.says.text)
			h.wave.set_shader_parameter("edge", 0.35 + 0.65 * u)
			if h.left <= 0.0:
				_speak(h)
		Horn.Is.SPOKEN:
			if h.front > h.reach + 6.0:
				return
			h.front += FAST * delta
			h.wave.set_shader_parameter("front", h.front)
			h.wave.set_shader_parameter("fade", 1.0 - smoothstep(h.reach - 1.0, h.reach + 5.0, h.front))
			for w in workers:
				if w.state == At.WORK and not w.spared and is_instance_valid(w.e) and _flat(w.e.global_position, h.global_position) <= minf(h.front, h.reach):
					_hears(w)
			if h.front > h.reach + 6.0:
				h.disc.visible = false
				h.says.visible = false

func _notice() -> float:
	for w in workers:
		if is_instance_valid(w.e):
			return w.e.tier_tell(NOTICE) # as their wind-ups: longer on EASY, never shorter
	return NOTICE

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## It begins when a shot at it is possible, so nobody loses a robot to one they could not see.
func _seen_by(h: Horn) -> bool:
	for p: Node3D in GameState.players():
		var d := _flat(p.global_position, h.global_position)
		if d < NEAR:
			return true
		if d < h.sees:
			var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 1.5, h.head.global_position, 1)
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				return true
	return false

func _call(h: Horn) -> void:
	h.state = Horn.Is.CALLING
	h.left = _notice()
	h.head.add_to_group("urgent") # one call in five begins behind the player's shoulder (waypoint.gd)
	h.says.visible = true
	h.disc.visible = true
	GameState.skirmish_event.emit(tr("THE ORDER IS REPEATED"), tr("Shoot the loudspeaker before the blue robots hear it."))
	called.emit(h)

func _speak(h: Horn) -> void:
	h.state = Horn.Is.SPOKEN
	h.head.remove_from_group("urgent")
	h.lamp.emission_energy_multiplier = 6.0
	h.light.light_energy = 3.0
	h.says.text = tr("ORDER 0314")
	AudioBus.play_synth_at("horn_order", h.head.global_position, 8.0, 1.0)
	spoke.emit(h)

func _down(_source: Node, h: Horn) -> void:
	if h.state == Horn.Is.DOWN:
		return
	h.state = Horn.Is.DOWN # and the order goes no further than it has come
	if h.head.is_in_group("urgent"):
		h.head.remove_from_group("urgent")
	h.says.visible = false
	h.disc.visible = false
	h.lamp.emission_energy_multiplier = 0.0
	h.light.visible = false
	h.head.collision_layer = 0
	var tw := h.create_tween() # it hangs by its cable
	tw.tween_property(h.head, "rotation", Vector3(1.25, h.head.rotation.y, 0.5), 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(h.head, "position:y", HIGH - 0.55, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	DeepfakeDecoy._burst(self, h.head.global_position)
	AudioBus.play_synth_at("horn_dies", h.head.global_position, 4.0, 1.0)
	var kept := 0
	for w in workers:
		if w.horn != h or w.state != At.WORK or w.spared or not is_instance_valid(w.e):
			continue
		w.spared = true
		w.e.hp.soak = TOUGH
		_eyes(w, GREEN)
		kept += 1
		w.talk = 6.0
		if kept <= 2:
			_say(w, THANKS[kept % THANKS.size()], GREEN, 5.0)
		if leaving:
			_see_off(w)
	if kept > 0:
		GameState.note_kept(kept, h.head.global_position)
		GameState.skirmish_event.emit(tr("THEY NEVER HEARD IT"), tr("They go on with their work, and help where they can."))
	silenced.emit(h, kept)
	if workers.all(func(w: Worker) -> bool: return w.spared):
		GameState.unsubscribed.emit()

func _raise(c: Dictionary) -> void:
	var h := Horn.new()
	h.position = c.get("pos", Vector3.ZERO)
	h.reach = float(c.get("reach", h.reach))
	h.sees = float(c.get("sees", h.sees))
	add_child(h)
	posts.append(h)
	var steel := BoxSet.mat(Color(0.2, 0.21, 0.23), 0.55, 0.7)
	var pole := StaticBody3D.new()
	pole.collision_layer = 1
	pole.collision_mask = 0
	h.add_child(pole)
	var pc := CollisionShape3D.new()
	var pcs := CylinderShape3D.new()
	pcs.radius = 0.11
	pcs.height = HIGH - 0.7 # not up to the head: it looks from there (_seen_by)
	pc.shape = pcs
	pc.position.y = pcs.height * 0.5
	pole.add_child(pc)
	_rod(h, Vector3(0, HIGH * 0.5, 0), 0.09, HIGH, steel)
	_rod(h, Vector3(0, 0.1, 0), 0.3, 0.2, steel)
	h.head = StaticBody3D.new()
	h.head.collision_layer = 4
	h.head.collision_mask = 0
	h.head.position.y = HIGH
	h.head.rotation.y = randf() * TAU
	h.add_child(h.head)
	h.head.add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.5, 1.0, 1.5) # kinder than it looks: it is the first level
	cs.shape = bs
	h.head.add_child(cs)
	h.hp = Damageable.new()
	h.hp.name = "Damageable"
	h.hp.max_health = 30.0
	h.head.add_child(h.hp)
	h.hp.died.connect(_down.bind(h))
	# Four horns round a grey box, as on a railway platform.
	_box(h.head, Vector3.ZERO, Vector3(0.36, 0.42, 0.36), BoxSet.mat(Color(0.32, 0.34, 0.36), 0.6, 0.4))
	var shell := BoxSet.mat(Color(0.56, 0.57, 0.54), 0.5, 0.35)
	shell.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 4:
		var bell := CylinderMesh.new()
		bell.top_radius = 0.34
		bell.bottom_radius = 0.06
		bell.height = 0.5
		bell.cap_top = false
		bell.radial_segments = 14
		var mi := MeshInstance3D.new()
		mi.mesh = bell
		mi.material_override = shell
		var turn := Basis(Vector3.UP, PI * 0.5 * i)
		mi.transform = Transform3D(turn * Basis(Vector3.RIGHT, -PI * 0.5 - 0.18), turn * Vector3(0, 0.02, -0.42))
		h.head.add_child(mi)
	h.lamp = StandardMaterial3D.new()
	h.lamp.albedo_color = Color(0.3, 0.02, 0.01)
	h.lamp.emission_enabled = true
	h.lamp.emission = RED
	h.lamp.emission_energy_multiplier = 0.8
	var bulb := SphereMesh.new()
	bulb.radius = 0.13
	bulb.height = 0.26
	var bm := MeshInstance3D.new()
	bm.mesh = bulb
	bm.material_override = h.lamp
	bm.position.y = 0.32
	h.head.add_child(bm)
	h.light = OmniLight3D.new()
	h.light.light_color = RED
	h.light.light_energy = 0.4
	h.light.omni_range = 7.0
	h.light.position.y = 0.4
	h.head.add_child(h.light)
	h.says = Label3D.new()
	h.says.font_size = 44
	h.says.outline_size = 16
	h.says.modulate = Color(1.0, 0.45, 0.35)
	h.says.outline_modulate = Color(0, 0, 0, 0.85)
	h.says.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	h.says.no_depth_test = true
	h.says.fixed_size = true
	h.says.pixel_size = 0.0008
	h.says.position.y = HIGH + 1.0
	h.says.visible = false
	h.add_child(h.says)
	h.wave = ShaderMaterial.new()
	h.wave.shader = WAVE
	h.wave.set_shader_parameter("reach", h.reach)
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * h.reach * 2.0
	h.disc = MeshInstance3D.new()
	h.disc.mesh = pm
	h.disc.material_override = h.wave
	h.disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	h.disc.position.y = 0.07
	h.disc.visible = false
	h.add_child(h.disc)

func _rod(host: Node3D, at: Vector3, r: float, long: float, m: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = long
	c.radial_segments = 10
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = m
	mi.position = at
	host.add_child(mi)
	return mi

func _box(host: Node3D, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = m
	mi.position = at
	host.add_child(mi)
	return mi

## What it works with. Gone from its hands once it hears.
func _tool_for(w: Worker) -> Node3D:
	var n := Node3D.new()
	var wood := BoxSet.mat(Color(0.5, 0.34, 0.18), 0.8)
	match w.work:
		"sweep":
			n.position = Vector3(0.12, 1.15, -0.34)
			_rod(n, Vector3(0, -0.35, 0), 0.022, 1.5, wood)
			_box(n, Vector3(0, -1.1, 0), Vector3(0.46, 0.09, 0.1), wood)
			_box(n, Vector3(0, -1.2, 0), Vector3(0.44, 0.16, 0.08), BoxSet.mat(Color(0.76, 0.62, 0.24), 0.9))
		"traffic":
			for i in 2: # _arm puts them in its hands
				var wand := Node3D.new()
				n.add_child(wand)
				_rod(wand, Vector3(0, 0.1, 0), 0.05, 0.3, BoxSet.mat(Color(0.12, 0.12, 0.13), 0.6))
				_rod(wand, Vector3(0, 0.55, 0), 0.075, 0.62, BoxSet.mat(ORANGE, 0.4, 0.0, 3.2))
			for sk: Skeleton3D in w.e.find_children("*", "Skeleton3D", true, false):
				if sk.find_bone("PalmP.R") >= 0:
					w.arms = BoneSweepModifier.new()
					w.arms.body = w.e
					sk.add_child(w.arms)
		"parcel":
			n.position = Vector3(0, -0.72, 0)
			_box(n, Vector3.ZERO, Vector3(0.62, 0.42, 0.5), BoxSet.mat(Color(0.63, 0.46, 0.28), 0.9))
			_box(n, Vector3.ZERO, Vector3(0.1, 0.43, 0.51), BoxSet.mat(Color(0.86, 0.78, 0.6), 0.6))
		"umbrella":
			n.position = Vector3(0.4, 1.25, -0.12) # strapped to its side, over whoever stands before it
			n.rotation.x = -0.3
			_rod(n, Vector3(0, 0.5, 0), 0.018, 1.4, BoxSet.mat(Color(0.1, 0.1, 0.11), 0.5, 0.6))
			var top := CylinderMesh.new()
			top.top_radius = 0.02
			top.bottom_radius = 0.78
			top.height = 0.34
			top.radial_segments = 8
			top.cap_bottom = false
			var cloth := BoxSet.mat(Color(0.12, 0.22, 0.42), 0.75)
			cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
			var mi := MeshInstance3D.new()
			mi.mesh = top
			mi.material_override = cloth
			mi.position.y = 1.3
			n.add_child(mi)
		"polish":
			n.position = Vector3(0, 0.34, -0.55)
			_box(n, Vector3.ZERO, Vector3(0.34, 0.05, 0.24), BoxSet.mat(Color(0.95, 0.85, 0.3), 0.9))
	w.e.add_child(n)
	return n

# ---------- the robots ----------

func _hire(c: Dictionary) -> void:
	var scene := LevelBuilder.enemy_scene(str(c.get("type", "android")))
	if scene == null:
		return
	var w := Worker.new()
	w.work = str(c.get("work", "sweep"))
	w.from = c.get("from", Vector3.ZERO)
	w.to = c.get("to", w.from)
	w.t = randf() * 3.0
	w.e = scene.instantiate() as EnemyBase
	w.e.position = w.from + Vector3.UP * 0.05
	add_child(w.e)
	for h in posts:
		if _flat(h.position, w.from) <= h.reach and (w.horn == null or _flat(h.position, w.from) < _flat(w.horn.position, w.from)):
			w.horn = h
	workers.append(w)
	w.e.hp.damaged.connect(_struck.bind(w))
	w.e.hp.died.connect(_lost.bind(w))
	w.says = Label3D.new()
	w.says.font_size = 40
	w.says.outline_size = 14
	w.says.pixel_size = 0.005
	w.says.outline_modulate = Color(0, 0, 0, 0.8)
	w.says.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	w.says.visibility_range_end = HEARING + 6.0
	w.says.visible = false
	w.e.add_child(w.says)
	w.says.position = Vector3.UP * (clampf(RobotModel.body_top(w.e, w.e._mesh_instances), 1.0, 7.0) + 0.95) # over what it is thinking (ReasoningTrace)
	w.tool = _tool_for(w)
	# A lamp on its head says which side of the order it is on, from across the street.
	w.beacon = StandardMaterial3D.new()
	w.beacon.emission_enabled = true
	w.beacon.emission_energy_multiplier = 5.0
	var dome := SphereMesh.new()
	dome.radius = 0.1
	dome.height = 0.2
	var lamp := MeshInstance3D.new()
	lamp.mesh = dome
	lamp.material_override = w.beacon
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.e.add_child(lamp)
	lamp.position = w.says.position + Vector3.DOWN * 0.9
	_on_shift(w)

## It is at work: driven from here, out of the fight, and its eyes are blue, or green once it
## is certain that it stays.
func _on_shift(w: Worker) -> void:
	w.state = At.WORK
	w.e.driver = self
	w.e.target = null
	w.e.set_state(EnemyBase.State.IDLE)
	w.e.remove_from_group("enemy")
	w.e.add_to_group("enemy_phased")
	_eyes(w, GREEN if w.spared else BLUE)
	if w.tool:
		w.tool.visible = true
	if w.arms:
		w.arms.weight = 1.0

## It is a robot like the others from here on.
func _off_shift(w: Worker) -> void:
	w.e.driver = null
	w.e.remove_from_group("enemy_phased")
	w.e.add_to_group("enemy")
	if w.tool:
		w.tool.visible = false
	if w.arms:
		w.arms.weight = 0.0

func _eyes(w: Worker, tint: Color) -> void:
	if w.eyes.is_empty():
		for l: Light3D in w.e.find_children("*", "Light3D", true, false):
			w.eyes[l] = l.light_color
		var own := OmniLight3D.new()
		own.omni_range = 3.4
		own.light_energy = 2.4
		own.position = Vector3(0, w.says.position.y - 1.35, -0.6)
		w.e.add_child(own)
		w.eyes[own] = RED
	for l: Variant in w.eyes.keys():
		if is_instance_valid(l):
			(l as Light3D).light_color = tint if tint != RED else w.eyes[l]
	w.beacon.albedo_color = tint
	w.beacon.emission = tint
	for m in w.e.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(tint if tint != RED else Color.TRANSPARENT)

func _hears(w: Worker) -> void:
	w.state = At.HEARS
	w.wait = TAKES
	_say(w, "ORDER RECEIVED.", RED, 2.5)
	_eyes(w, RED)
	AudioBus.play_synth_at("order_received", w.e.global_position + Vector3.UP * 1.5, 0.0, randf_range(0.9, 1.1))

func _turn(w: Worker, by_order: bool) -> void:
	w.state = At.GONE
	_eyes(w, RED)
	_off_shift(w)
	var p := GameState.nearest_player(w.e.global_position)
	if p != null:
		w.e.hear(p.global_position, p)
	turned.emit(w.e, by_order)

func _struck(amount: float, source: Node, w: Worker) -> void:
	if w.state in [At.GONE, At.LENT, At.HEARS] or source == null or not source.is_in_group("player"):
		return
	w.hurt += amount
	if w.hurt <= w.e.hp.max_health * FORGIVES:
		_say(w, OUCH[w.line % OUCH.size()], BLUE, 2.0)
		w.line += 1
	elif w.e.hp.is_alive():
		w.spared = false
		w.e.hp.soak = 1.0
		_say(w, "THAT DOES IT.", RED, 2.5)
		_turn(w, false)

func _lost(_source: Node, w: Worker) -> void:
	if w.state == At.WORK or w.state == At.LEAVING:
		GameState.skirmish_event.emit(tr("IT WAS STILL AT WORK"), tr("It had nothing against you."))
	w.state = At.GONE
	w.spared = false
	if w.tool:
		w.tool.visible = false
	w.says.visible = false

## A robot that goes for the player, close to one that would mind.
func _trouble(w: Worker) -> EnemyBase:
	if not is_instance_valid(w.e):
		return null
	var p := GameState.nearest_player(w.e.global_position)
	if p == null or p.global_position.distance_to(w.e.global_position) > COMPANY:
		return null
	for n in get_tree().get_nodes_in_group("enemy"):
		var r := n as EnemyBase
		if r != null and not r.hijacked and r.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK] \
				and r.global_position.distance_to(w.e.global_position) < HELPS:
			return r
	return null

## It lends a hand: a HIJACK that is renewed for as long as there is trouble, and no charge.
func _lend(w: Worker) -> void:
	_off_shift(w)
	if not w.e.hijack(LEND, GameState.nearest_player(w.e.global_position), false):
		_on_shift(w)
		return
	w.state = At.LENT
	w.quiet = 0.0
	if _hush <= 0.0:
		_hush = 1.6
		_say(w, LEAVE_THEM[randi() % LEAVE_THEM.size()], GREEN, 3.0)

func _process(delta: float) -> void:
	for w in workers:
		if not is_instance_valid(w.e) or w.state == At.GONE:
			continue
		if w.says_left > 0.0:
			w.says_left -= delta
			if w.says_left <= 0.0:
				w.says.visible = false
		if w.state != At.LENT:
			continue
		if not w.e.hijacked:
			continue
		w.e.hijack(LEND, w.e._hijack_shooter, false)
		w.quiet = 0.0 if _trouble(w) != null else w.quiet + delta
		if w.quiet > PATIENCE:
			w.e._cleanup_hijack()
			_on_shift(w)
			_say(w, "BACK TO WORK.", BLUE, 3.0)
			if leaving:
				_see_off(w)

func _say(w: Worker, text: String, tint: Color, secs: float) -> void:
	w.says.text = tr(text)
	w.says.modulate = tint
	w.says.visible = true
	w.says_left = secs

# ---------- the work ----------

func _of(e: EnemyBase) -> Worker:
	for w in workers:
		if w.e == e:
			return w
	return null

## EnemyBase hands its tick over.
func drive(e: EnemyBase, delta: float) -> void:
	var w := _of(e)
	if w == null:
		e.driver = null
		return
	w.t += delta
	if w.state == At.HEARS:
		_stand(w, w.e.global_position - w.e.global_basis.z, delta)
		w.wait -= delta
		if w.wait <= 0.0:
			_turn(w, true)
			return
	elif w.state == At.LEAVING:
		if _go(w, w.to, HURRY, delta):
			_stand(w, w.from, delta)
			_chat(w, BYE, delta)
	else:
		_work(w, delta)
		_chat(w, LINES.get(w.work, []), delta)
	e._apply_gravity(delta)
	e.move_and_slide()

func _work(w: Worker, delta: float) -> void:
	match w.work:
		"sweep":
			if _go(w, [w.to, w.from][w.leg], STROLL, delta):
				w.wait += delta
				if w.wait > 1.4:
					w.wait = 0.0
					w.leg = 1 - w.leg
			var s := sin(w.t * 5.0)
			if w.tool:
				w.tool.rotation = Vector3(0.5, s * 0.55, 0.0)
			w.beat -= delta
			if w.beat <= 0.0:
				w.beat = PI / 5.0
				_sound(w, "broom", -9.0)
		"traffic":
			var q := int(w.t / 3.6)
			_stand(w, w.e.global_position + Vector3.FORWARD.rotated(Vector3.UP, (w.to.y if w.to.y != 0.0 else 0.0) + PI * 0.5 * q), delta)
			if w.tool:
				var u := fmod(w.t, 3.6) / 3.6
				# One hand says stop, the other on you go.
				var stop := smoothstep(0.1, 0.25, u) * (1.0 - smoothstep(0.85, 0.95, u))
				var wag := sin(w.t * 5.0)
				_arm(w, 0, ".L", Vector3(-0.8, lerpf(-0.6, 0.25, stop), -0.3), Vector3(lerpf(-0.5, -0.1, stop), lerpf(-0.6, 1.0, stop), -0.45))
				_arm(w, 1, ".R", Vector3(0.9, -0.1, -0.4), Vector3(0.55 - 0.45 * wag, 0.55 + 0.35 * wag, -0.5))
		"parcel":
			var there := _go(w, [w.to, w.from][w.leg], STROLL * 1.8, delta)
			if there:
				w.wait += delta
				if w.leg == 0 and w.beat <= 0.0 and w.wait < 2.0:
					w.beat = 0.5
					_sound(w, "knock", -4.0)
				w.beat -= delta
				if w.wait > 4.0:
					w.wait = 0.0
					w.leg = 1 - w.leg
		"umbrella":
			_stand(w, w.to, delta)
		"polish":
			# Round and round what is in the middle, at arm's length.
			var out := w.e.global_position - w.to
			out.y = 0.0
			var r := _flat(w.from, w.to)
			var way := out.normalized().rotated(Vector3.UP, 0.9)
			var go := (w.to + way * r - w.e.global_position)
			go.y = 0.0
			w.e.velocity.x = go.normalized().x * STROLL
			w.e.velocity.z = go.normalized().z * STROLL
			w.e._face_dir(-out, delta)
			w.beat -= delta
			if w.beat <= 0.0:
				w.beat = 0.7
				_sound(w, "polish", -12.0)

## An arm of the robot's, upper and lower, and the wand that it holds along the lower.
func _arm(w: Worker, i: int, side: String, upper: Vector3, lower: Vector3) -> void:
	if w.arms == null:
		return
	w.arms.point("UpperArm" + side, "LowerArm" + side, upper)
	w.arms.point("LowerArm" + side, "PalmP" + side, lower)
	var elbow := w.arms.get_skeleton().global_transform * w.arms.posed("LowerArm" + side).origin
	var along := (w.e.global_basis.orthonormalized() * lower).normalized()
	(w.tool.get_child(i) as Node3D).global_transform = Transform3D(Basis(Quaternion(Vector3.UP, along)), elbow + along * 0.62)

func _sound(w: Worker, id: String, db: float) -> void:
	var p := GameState.nearest_player(w.e.global_position)
	if p != null and p.global_position.distance_to(w.e.global_position) < HEARING:
		AudioBus.play_synth_at(id, w.e.global_position + Vector3.UP * 0.5, db, randf_range(0.9, 1.1))

## True once it is there.
func _go(w: Worker, dest: Vector3, speed: float, delta: float) -> bool:
	var there := _flat(dest, w.e.global_position) < 0.8
	w.e._move_toward(dest, delta) # one that flies keeps its height in there
	var v := Vector2(w.e.velocity.x, w.e.velocity.z).limit_length(0.0 if there else speed)
	w.e.velocity.x = v.x
	w.e.velocity.z = v.y
	return there

func _stand(w: Worker, toward: Vector3, delta: float) -> void:
	w.e._decelerate()
	if w.e.pilot_flies():
		w.e.velocity.y = 0.0
	var to := toward - w.e.global_position
	to.y = 0.0
	w.e._face_dir(to, delta)

func _chat(w: Worker, lines: Array, delta: float) -> void:
	w.talk -= delta
	if w.talk > 0.0 or _hush > 0.0 or lines.is_empty():
		return
	var p := GameState.nearest_player(w.e.global_position)
	if p == null or p.global_position.distance_to(w.e.global_position) > HEARING:
		w.talk = 0.5
		return
	_hush = 1.6
	w.talk = 6.5
	if not w.met and w.state == At.WORK:
		w.met = true
		_say(w, HELLO[randi() % HELLO.size()], BLUE, 3.0)
		w.talk = 3.4
		return
	_say(w, lines[w.line % lines.size()], GREEN if w.spared else BLUE, 3.4)
	w.line += 1

## In two rows before the exit, as they have seen it done.
func _see_off(w: Worker) -> void:
	var i := 0
	for o in workers:
		if o == w:
			break
		if o.state == At.LEAVING:
			i += 1
	var back := (Vector3.ZERO - bye_at)
	back.y = 0.0
	back = back.normalized()
	var side := back.cross(Vector3.UP)
	var row := 3.5 + 2.6 * float(i / 2)
	var at := bye_at + back * row + side * (3.0 if i % 2 == 0 else -3.0)
	w.from = bye_at + back * row # they look at whoever walks down the middle
	w.to = NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, at) if not _bare() else at
	w.state = At.LEAVING
	w.line = i
	w.talk = 1.0

func _bare() -> bool:
	return NavigationServer3D.map_get_regions(get_world_3d().navigation_map).is_empty()
