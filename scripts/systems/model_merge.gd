class_name ModelMerge
# @lat: [[level-system#The Merge]]
extends Node3D
## MODEL MERGING. A robot that falls leaves its weights on the floor, and whoever takes them up has
## them: its HULL, its GUN or its LEGS. A robot comes for them, bends down over them for BEND and
## is the more for it as long as it stands; a player walks over them and is for KEEP seconds. Or
## shoots them: they go up, best under a robot that has just bent down.
##
## What the robots took goes into the mould over the monolith as well, and when the `pour` task is
## done the foundry pours it: one robot in the shape of whoever they took most from, with all of it
## in it. Def key `model_merge` (level_builder `_build_model_merge`). tests/model_merge_probe.

signal dropped(w: Weights)
signal merged(robot: EnemyBase, gift: String)
signal taken(gift: String)
signal went_up(w: Weights, robots: int)
signal poured(robot: EnemyBase)

## Whose weights are what (EnemyBase.codex_key); anybody else's are a GUN.
const GIFTS := {
	"hull": {"word": "HULL", "tint": Color(0.35, 0.8, 1.0),
		"who": ["sentinel", "mauler", "ravager", "smasher", "brute", "roller", "warbot", "mech", "enforcer", "terminator"]},
	"gun": {"word": "GUN", "tint": Color(1.0, 0.35, 0.75), "who": []},
	"legs": {"word": "LEGS", "tint": Color(0.5, 1.0, 0.4),
		"who": ["hunter", "vacuum", "breaker", "whirlwind", "dog", "ripper", "spider", "drone"]},
}
const SMALL := 40.0        ## health under which a robot leaves nothing: a skitter is no model
const MOST := 8            ## lying at once
const COOL := 16.0         ## s until weights nobody comes for are slag
const LAND := 1.0          ## s before a robot sees what lies there
const FETCH := 20.0        ## m it comes for them
const CLIMB := 2.5         ## m up or down it does
const GOING := 2           ## robots on their way at once: the rest go on fighting
const PATIENCE := 8.0      ## s one tries to get there
const REACH := 1.8         ## m
const BEND := 1.1          ## s it takes to take them up
const LAYERS := 3          ## a robot carries at most
const HULL_SOAK := 0.8     ## of a hit gets through, for each hull
const GUN_HASTE := 0.4     ## sooner again, for each gun
const LEGS_PACE := 0.25    ## faster, for each pair of legs
const HEALS := 0.4         ## of its health that taking weights up gives back
const ADDS := 0.5          ## of the fallen one's health that is added to its own ...
const ADDS_MOST := 80.0    ## ... and no more
const SWELL := 1.1
const TAKE := 1.7          ## m: a player
const KEEP := 15.0         ## s
const MY_HULL := 0.6       ## of a hit gets through to a player with a hull
const TOUGH := 30.0        ## health of what lies there: a rifle needs two
const BLAST := 4.0         ## m
const HURT := 110.0        ## in the middle of it, half at the edge
const FULL := 6            ## layers that fill the mould
const MOULD_H := 6.9       ## m over the floor
const TALL := 2.8
const AMBER := Color(1.0, 0.62, 0.2)
const SPARE := "skitter"   ## what comes out of an empty mould
const BIG := "mauler"      ## what comes out when they had most from somebody too big for it
const TOO_BIG := ["smasher"]
const EMPTY_BONUS := 500
const TEACH := "WHAT FALLS LEAVES ITS WEIGHTS: a hull, a gun or legs. Walk over them and they are yours for 15 s. A robot that gets there first keeps them. Shoot them as it bends down."

## What one robot left.
class Weights:
	extends StaticBody3D
	var gift := "gun"
	var from := ""            ## EnemyBase.codex_key of who left them
	var hull := 0.0           ## the health it had
	var hp: Damageable
	var left := COOL
	var age := 0.0
	var who: EnemyBase = null ## coming for them
	var way := 0.0            ## s it has been on its way
	var bend := 0.0           ## s it has bent over them
	var not_by := {}          ## instance ids of who gave up on them
	var stack: Node3D
	var ring: FuseRing = null
	var line: MeshInstance3D
	var text: Label3D
	var gone := false

	func fetched() -> bool:
		return who != null and is_instance_valid(who)

## The layers one robot has taken up: a ring for each.
class Layers:
	extends Node3D
	var robot: EnemyBase
	var gifts: Array[String] = []
	var names: PackedStringArray = []
	var rings: Array[MeshInstance3D] = []
	var _t := 0.0

	func how_many(gift: String) -> int:
		return gifts.count(gift)

	func _process(delta: float) -> void:
		_t += delta
		for i in rings.size():
			rings[i].rotation = Vector3(0.22 * sin(_t * 1.7 + i * 2.0), _t * (1.4 if i % 2 == 0 else -1.4), 0.22 * cos(_t * 1.7 + i * 2.0))

var pour := ""             ## the task that ends it
var out := Vector3.ZERO    ## where what is poured comes out
var mould := Vector3.ZERO  ## the floor under it

var lying: Array[Weights] = []
var given: Array = []      ## [{gift, from}]: what robots have taken up, in order
var done := false

var _known := {}           ## instance ids of the robots it listens to
var _strong: Array[Layers] = []
var _scan := 0.0
var _soft := false         ## players' hits are softened
var _shape := ""           ## the kind the mould shows
var _pivot: Node3D
var _stage: Node3D
var _holo: ShaderMaterial
var _hoop: MeshInstance3D
var _sign: Label3D
var _set := 0              ## frames until the model has found its size
var _fill := 0.0
var _t := 0.0
var _mats := {}

func _ready() -> void:
	add_to_group("model_merge")
	for g: String in GIFTS:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = GIFTS[g]["tint"]
		_mats[g] = m
	_build_mould()
	GameState.player_died.connect(_lose_mine)

func _exit_tree() -> void:
	_lose_mine()
	for w in lying:
		if is_instance_valid(w):
			_call_off(w)

static func gift_of(kind: String) -> String:
	for g: String in GIFTS:
		if (GIFTS[g]["who"] as Array).has(kind):
			return g
	return "gun"

static func title(kind: String) -> String:
	return str(EnemyCodex.get_entry(kind).get("name", kind.to_upper()))

# ---------- what falls ----------

func _physics_process(delta: float) -> void:
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.25
		if not done and pour != "" and GameState.has_task(pour) and GameState.is_task_done(pour):
			_pour()
		_watch()
		_send()
	for w: Weights in lying.duplicate():
		_tick(w, delta)
	_haste(delta)
	_wear_off(delta)

func _watch() -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e != null and e.hp != null and not _known.has(e.get_instance_id()):
			_known[e.get_instance_id()] = true
			e.hp.died.connect(_fell.bind(e))

func _fell(_source: Node, e: EnemyBase) -> void:
	if done or e.hp.max_health < SMALL:
		return
	var hit := ReachRing.floor_under(self, e.global_position)
	if hit.is_empty() or e._pos_in_hazard(hit["position"]): # back into the sea it came from
		return
	lay_down(e.codex_key(), e.hp.max_health, hit["position"])

func lay_down(from: String, hull: float, at: Vector3) -> Weights:
	if lying.size() >= MOST:
		for w in lying: # the oldest that nobody is coming for
			if not w.fetched():
				_remove(w)
				break
	var w := Weights.new()
	w.gift = gift_of(from)
	w.from = from
	w.hull = hull
	w.collision_layer = 4 # what a player's shot looks for; nobody bumps into it
	w.collision_mask = 0
	w.add_to_group("shot_panel")
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.55
	cyl.height = 1.1
	cs.shape = cyl
	cs.position.y = 0.55
	w.add_child(cs)
	w.hp = Damageable.new()
	w.hp.name = "Damageable"
	w.hp.max_health = TOUGH
	w.add_child(w.hp)
	w.hp.damaged.connect(func(_a: float, by: Node) -> void:
		if by != null and by.is_in_group("player"):
			GameState.register_hit()) # no miss: the grade counts accuracy
	w.hp.died.connect(func(by: Node) -> void: _go_up(w, by))
	_dress(w)
	add_child(w)
	w.global_position = at
	lying.append(w)
	AudioBus.play_synth_at("weights_land", at + Vector3.UP * 0.5, 0.0, randf_range(0.94, 1.06))
	var p := GameState.nearest_player(at)
	if p != null and p.global_position.distance_to(at) < 30.0:
		GameState.teach_once("model_merge", TEACH)
	dropped.emit(w)
	return w

func _tick(w: Weights, delta: float) -> void:
	if w.gone:
		return
	w.age += delta
	if w.who != null and not is_instance_valid(w.who):
		_call_off(w)
	if w.fetched():
		if not w.who.hp.is_alive() or w.who.hijacked or w.who.driver != self: # it fell, or has other cares
			_call_off(w)
		elif w.bend >= BEND:
			_merge(w.who, w)
			return
		else:
			w.way += delta
			if w.way > PATIENCE and w.bend <= 0.0:
				w.not_by[w.who.get_instance_id()] = true
				_call_off(w)
	else:
		w.left -= delta
		if w.left <= 0.0:
			_remove(w)
			return
	for p: Node3D in GameState.players():
		var off := p.global_position - w.global_position
		var d: Damageable = p.get("hp")
		if absf(off.y) < 2.0 and Vector2(off.x, off.z).length() < TAKE and d != null and d.is_alive():
			_take(w)
			return

func _remove(w: Weights) -> void:
	if w.gone:
		return
	w.gone = true
	_call_off(w)
	lying.erase(w)
	w.queue_free()

# ---------- a robot takes them up ----------

func _layers(e: EnemyBase) -> Layers:
	return e.get_node_or_null("Layers") as Layers

## Awake, on its feet and with room for more: whoever sleeps or is far off has not seen them.
func may_fetch(e: EnemyBase, w: Weights) -> bool:
	if e == null or e.hp == null or not e.hp.is_alive() or e.base_owns_tick() or e.boss_class() or e.pilot_flies() \
			or e.hp.max_health < SMALL or not e.state in [EnemyBase.State.ALERT, EnemyBase.State.CHASE, EnemyBase.State.ATTACK] \
			or w.not_by.has(e.get_instance_id()):
		return false
	var l := _layers(e)
	if l != null and l.gifts.size() >= LAYERS:
		return false
	var off := e.global_position - w.global_position
	return absf(off.y) < CLIMB and Vector2(off.x, off.z).length() < FETCH

func _send() -> void:
	var going := lying.filter(func(w: Weights) -> bool: return w.fetched()).size()
	for w in lying:
		if going >= GOING:
			return
		if w.fetched() or w.age < LAND:
			continue
		var best: EnemyBase = null
		for n in get_tree().get_nodes_in_group("enemy"):
			var e := n as EnemyBase
			if may_fetch(e, w) and (best == null or e.global_position.distance_to(w.global_position) < best.global_position.distance_to(w.global_position)):
				best = e
		if best != null:
			_go_for(w, best)
			going += 1

func _go_for(w: Weights, e: EnemyBase) -> void:
	w.who = e
	w.way = 0.0
	w.bend = 0.0
	e.driver = self
	w.ring = FuseRing.under(w, BLAST, GIFTS[w.gift]["tint"])
	w.line.visible = true
	e._think("merge")

func _call_off(w: Weights) -> void:
	if w.fetched() and w.who.driver == self:
		w.who.driver = null
	w.who = null
	w.bend = 0.0
	if is_instance_valid(w.ring):
		w.ring.queue_free()
	w.ring = null
	w.line.visible = false

## EnemyBase hands its tick over: it goes there and bends down, and has no eye for anybody.
func drive(e: EnemyBase, delta: float) -> void:
	var w: Weights = null
	for x in lying:
		if x.who == e:
			w = x
	if w == null:
		e.driver = null
		return
	var off := w.global_position - e.global_position
	off.y = 0.0
	if off.length() > REACH:
		w.bend = 0.0
		e._move_toward(w.global_position, delta)
	else:
		e._decelerate()
		if off.length() > 0.1:
			e._face_dir(off.normalized(), delta)
		if w.bend == 0.0:
			AudioBus.play_synth_at("arc_weld", w.global_position + Vector3.UP * 0.5, -2.0, 1.25)
		w.bend += delta
	e._apply_gravity(delta)
	e.move_and_slide()

func _merge(e: EnemyBase, w: Weights) -> void:
	var at := w.global_position
	_remove(w)
	e.hp.max_health += minf(w.hull * ADDS, ADDS_MOST)
	e.hp.current_health = minf(e.hp.max_health, e.hp.current_health + e.hp.max_health * HEALS)
	e.hp.health_changed.emit(e.hp.current_health, e.hp.max_health)
	_put_on(e, w.gift, w.from)
	_swell(e, SWELL)
	given.append({"gift": w.gift, "from": w.from})
	_show_mould()
	ReachRing.burst(self, at + Vector3.UP * 0.4, 3.0, GIFTS[w.gift]["tint"], 0.5)
	AudioBus.play_synth_at("weights_merge", at + Vector3.UP, 1.0, 1.0)
	merged.emit(e, w.gift)

func _put_on(e: EnemyBase, gift: String, from: String) -> void:
	var l := _layers(e)
	if l == null:
		l = Layers.new()
		l.name = "Layers"
		l.robot = e
		l.names.append(title(e.codex_key()))
		e.add_child(l)
		l.position.y = maxf(0.7, (e.head_y() - e.global_position.y) * 0.55)
		e.hp.died.connect(func(_by: Node) -> void: l.queue_free())
		_strong.append(l)
	l.gifts.append(gift)
	if from != "":
		l.names.append(title(from))
		e.call_sign = " + ".join(l.names)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	var wide := 0.75 + 0.16 * l.rings.size()
	tm.inner_radius = wide
	tm.outer_radius = wide + 0.07
	tm.rings = 24
	tm.ring_segments = 5
	ring.mesh = tm
	ring.material_override = _mats[gift]
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.add_child(ring)
	l.rings.append(ring)
	match gift:
		"hull": e.hp.soak *= HULL_SOAK
		"legs": e.pace += LEGS_PACE

func _swell(e: EnemyBase, k: float) -> void:
	var model := e.get_node_or_null("Model") as Node3D
	if model:
		model.scale *= k
		HitShell.grow(e, k)

## A second gun: it is ready again sooner.
func _haste(delta: float) -> void:
	for i in range(_strong.size() - 1, -1, -1):
		if not is_instance_valid(_strong[i]) or not is_instance_valid(_strong[i].robot):
			_strong.remove_at(i)
			continue
		var e := _strong[i].robot
		var guns := _strong[i].how_many("gun")
		if guns > 0 and not e.base_owns_tick():
			e._attack_timer = maxf(0.0, e._attack_timer - delta * GUN_HASTE * guns)

# ---------- a player does ----------

func _take(w: Weights) -> void:
	var at := w.global_position
	_remove(w)
	GameState.merged[w.gift] = KEEP
	GameState.merged_changed.emit(GameState.merged)
	ReachRing.burst(self, at + Vector3.UP * 0.4, 2.2, GIFTS[w.gift]["tint"], 0.4)
	AudioBus.play_synth_at("weights_up", at + Vector3.UP, 0.0, 1.0)
	taken.emit(w.gift)

func _wear_off(delta: float) -> void:
	if not GameState.merged.is_empty():
		for g: String in GameState.merged.keys():
			GameState.merged[g] -= delta
			if GameState.merged[g] <= 0.0:
				GameState.merged.erase(g)
				AudioBus.play_synth_ui("empty_click", -8.0, 0.6)
		GameState.merged_changed.emit(GameState.merged)
	if GameState.merged.has("hull") != _soft:
		_soften(not _soft)

func _soften(on: bool) -> void:
	_soft = on
	for p: Node in GameState.players():
		var d: Damageable = p.get("hp")
		if d != null:
			d.soak = MY_HULL if on else 1.0

func _lose_mine() -> void:
	if not GameState.merged.is_empty():
		GameState.merged.clear()
		GameState.merged_changed.emit(GameState.merged)
	if _soft:
		_soften(false)

# ---------- nobody does ----------

func _go_up(w: Weights, by: Node) -> void:
	if w.gone:
		return
	var at := w.global_position + Vector3.UP * 0.5
	var under := w.fetched() and w.who.global_position.distance_to(w.global_position) < BLAST
	_remove(w)
	var fx := Node3D.new()
	add_child(fx)
	fx.global_position = at
	ExplosionFX.detonate(fx, BLAST * 0.5, GIFTS[w.gift]["tint"])
	get_tree().create_timer(2.5, false).timeout.connect(fx.queue_free)
	AudioBus.play_synth_at("explosion", at, 0.0, 1.15)
	var hit := 0
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.hp == null or not e.hp.is_alive():
			continue
		var d := (e.global_position + Vector3.UP * 0.5).distance_to(at)
		if d > BLAST:
			continue
		hit += 1
		GameState.apply_secondary_damage(e.hp, HURT * lerpf(1.0, 0.5, d / BLAST), by, at)
		BlastPush.throw(e, at, 1.0 - d / BLAST, by)
	for o: Weights in lying.duplicate(): # and what lies beside it
		if not o.gone and o.global_position.distance_to(at) < BLAST:
			o.hp.apply_damage(HURT, by)
	if under and by != null and by.is_in_group("player"):
		GameState.note_garbage(at)
	went_up.emit(w, hit)

# ---------- the mould ----------

## Who the robots took most from: the latest of those they took equally often from.
func shape() -> String:
	var best := ""
	var most := 0
	for i in range(given.size() - 1, -1, -1):
		var k: String = given[i]["from"]
		var n := given.filter(func(g: Dictionary) -> bool: return g["from"] == k).size()
		if n > most:
			best = k
			most = n
	if best == "":
		return SPARE
	return BIG if best in TOO_BIG else best

func count(gift: String) -> int:
	return given.filter(func(g: Dictionary) -> bool: return g["gift"] == gift).size()

func recipe() -> String:
	var parts := PackedStringArray()
	for g: String in GIFTS:
		if count(g) > 0:
			parts.append("%s ×%d" % [tr(GIFTS[g]["word"]), count(g)])
	return "  ".join(parts)

func _build_mould() -> void:
	_holo = ShaderMaterial.new()
	_holo.shader = preload("res://shaders/gene_holo.gdshader")
	_holo.set_shader_parameter("col", AMBER)
	_holo.set_shader_parameter("gone", 1.0)
	_holo.set_shader_parameter("tall", TALL)
	_hoop = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.5
	tm.outer_radius = 1.58
	tm.rings = 40
	tm.ring_segments = 6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = AMBER
	_hoop.mesh = tm
	_hoop.material_override = m
	_hoop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hoop.position = mould + Vector3.UP * (MOULD_H - 0.1)
	add_child(_hoop)
	_pivot = Node3D.new()
	_pivot.position = mould + Vector3.UP * MOULD_H
	add_child(_pivot)
	_holo.set_shader_parameter("foot", _pivot.global_position.y)
	_sign = Label3D.new()
	_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign.font_size = 96
	_sign.outline_size = 24
	_sign.pixel_size = 0.006
	_sign.modulate = AMBER
	_sign.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_sign.position = mould + Vector3.UP * (MOULD_H + TALL + 0.15)
	add_child(_sign)
	_show_mould()

func _show_mould() -> void:
	_fill = clampf(float(given.size()) / FULL, 0.0, 1.0)
	_sign.text = tr("THE MOULD IS EMPTY") if given.is_empty() else "%s\n%s" % [tr("IN THE MOULD: %s") % title(shape()), recipe()]
	if given.is_empty() or shape() == _shape:
		return
	_shape = shape()
	if _stage != null:
		_stage.queue_free()
	_stage = GeneShow.hologram(LevelBuilder.enemy_scene(_shape), _holo)
	_pivot.add_child(_stage)
	_set = 4

func _process(delta: float) -> void:
	_t += delta
	_pivot.rotation.y += delta * 0.5
	if _set > 0: # RobotModel finds a chassis' size over its first frames
		_set -= 1
		GeneShow.fit(_stage, TALL, 2.6)
	var now: float = _holo.get_shader_parameter("gone")
	_holo.set_shader_parameter("gone", move_toward(now, 1.0 - _fill * 0.999, delta * 0.35))
	for w in lying:
		_show(w)

# ---------- the pour ----------

func _pour() -> void:
	done = true
	for w: Weights in lying.duplicate():
		_remove(w)
	_fill = 0.0
	var kind := shape()
	var at := mould + Vector3.UP * 2.0
	AudioBus.play_synth_at("weights_merge", at, 6.0, 0.5)
	AudioBus.play_synth_at("explosion", at, 2.0, 0.5)
	if given.is_empty():
		_sign.text = tr("THE MOULD IS EMPTY")
		GameState.add_score(EMPTY_BONUS)
		GameState.skirmish_event.emit("NOTHING IN THE MOULD", tr("You left them no weights to pour. What comes out is one skitter. +%d") % EMPTY_BONUS)
	else:
		_sign.text = tr("POURED")
		GameState.skirmish_event.emit("MODEL SOUP", tr("The foundry pours what they took up: %s with %s.") % [title(kind), recipe()])
	var sp := EnemySpawner.new()
	sp.enemy_scene = LevelBuilder.enemy_scene(kind)
	sp.plain = true # an elite twist on top of all that is one too many
	sp.spawn_on_ready = true
	sp.spawn_delay = 0.6
	sp.dress = _brew
	sp.position = out
	sp.spawned.connect(func(e: Node3D) -> void:
		_came(e as EnemyBase)
		sp.queue_free())
	add_child(sp)

## Before it enters the tree: a kind writes its own numbers in its _ready.
func _brew(e: EnemyBase) -> void:
	if given.is_empty():
		return
	e._health_mult *= 1.5 + 0.25 * mini(count("hull"), 4)
	e._cooldown_mult *= pow(0.85, mini(count("gun"), 4))
	e._speed_mult *= pow(1.08, mini(count("legs"), 4))

func _came(e: EnemyBase) -> void:
	if e == null:
		return
	if not given.is_empty():
		for g: Dictionary in given.slice(-5): # what it can do is in its numbers: these are to be seen
			_put_on(e, g["gift"], "")
		e.hp.soak = 1.0
		e.pace = 1.0
		_strong.pop_back()
		e.call_sign = tr("MODEL SOUP")
		e.score_value = 300 + 100 * mini(given.size(), 5)
		_swell(e, 1.2 + 0.05 * mini(given.size(), 6))
	var p := GameState.nearest_player(e.global_position)
	if p != null:
		e.hear(p.global_position, p)
	poured.emit(e)

# ---------- what is seen of them ----------

func _dress(w: Weights) -> void:
	var tint: Color = GIFTS[w.gift]["tint"]
	w.stack = Node3D.new()
	w.add_child(w.stack)
	for i in 4: # plates of a casting, every other one still hot
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.42 - 0.05 * i
		c.bottom_radius = 0.42 - 0.05 * i
		c.height = 0.13
		c.radial_segments = 6
		c.rings = 1
		m.mesh = c
		m.position.y = 0.3 + 0.19 * i
		m.rotation.y = i * 0.35
		m.material_override = _mats[w.gift] if i % 2 == 0 else preload("res://assets/materials/metal_dark.tres")
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w.stack.add_child(m)
	var beam := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 0.02
	bc.bottom_radius = 0.12
	bc.height = 3.4
	bc.radial_segments = 8
	bc.rings = 1
	beam.mesh = bc
	beam.position.y = 2.6
	beam.material_override = _glow(tint, 0.35)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.stack.add_child(beam)
	w.line = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.05, 0.05, 1.0)
	w.line.mesh = lm
	w.line.material_override = _glow(tint, 0.7)
	w.line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.line.visible = false
	w.line.top_level = true
	w.add_child(w.line)
	w.text = Label3D.new()
	w.text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	w.text.font_size = 72
	w.text.outline_size = 20
	w.text.pixel_size = 0.005
	w.text.modulate = tint
	w.text.text = "%s\n%s" % [tr(GIFTS[w.gift]["word"]), title(w.from)]
	w.text.position.y = 1.65
	w.text.visibility_range_end = 40.0
	w.add_child(w.text)

static func _glow(tint: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(tint.r, tint.g, tint.b, alpha)
	return m

func _show(w: Weights) -> void:
	w.stack.rotation.y = _t * (0.8 + 7.0 * w.bend / BEND)
	w.stack.position.y = 0.05 * sin(_t * 2.0) + 0.5 * w.bend / BEND
	# The last 4 s it blinks out, slower at first.
	w.stack.visible = w.left > 4.0 or fposmod(w.left * (3.0 if w.left > 1.5 else 6.0), 1.0) > 0.35
	if not w.fetched():
		return
	if is_instance_valid(w.ring):
		w.ring.follow(w.global_position, 1.0 - w.bend / BEND)
	var a := w.global_position + Vector3.UP * 0.6
	var b := w.who.global_position + Vector3.UP * 0.9
	var far := a.distance_to(b)
	if far > 0.3 and absf((b - a).normalized().y) < 0.98:
		w.line.global_transform = Transform3D(Basis.looking_at(b - a).scaled_local(Vector3(1, 1, far)), (a + b) * 0.5)
