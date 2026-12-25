class_name Watermark
extends Node3D
# @lat: [[level-system#Watermark]]
## A picture that is being edited, over water that is not (def key `watermark`, level
## `water_world`). What runs the basin is an image model, and it edits what the player sees.
##
## It CUTS robots OUT: a selection closes round one, and 1.4 s later it is in no picture any
## more, on no radar, and shoots all the same. Hurt it while the selection stands and the edit
## is called off. It GENERATES robots that are not there: they do no harm, and whoever shoots one
## has told the model what works, so that it cuts out a real one at once.
##
## The water is not in the model's picture. It shows every robot that is there (WaterMirror) and
## none that is not. A blast in it throws up a column that washes the edits off.

signal cut(robot: Node3D)
signal called_off(robot: Node3D)
signal made(fake: Node3D)
signal washed(how_many: int)

static var now: Watermark = null

const CUT := 1.4           ## s a selection stands before the edit is made
const FIRST := 3.0         ## s into the first fight at which the model starts
const EVERY := [7.5, 6.0, 4.5] ## s between two edits, by difficulty ...
const IN_TIDE := 0.65      ## ... and this much of it while the tide is up
const OUT_MOST := [1, 2, 3]   ## robots cut out at a time, by difficulty; one more in the tide
const FAKE_MOST := [1, 2, 3]  ## generated ones
const OUT_LASTS := 20.0    ## s one stays out of the picture
const REST := 10.0         ## s before the same robot is cut out again ...
const REST_WASHED := 16.0  ## ... and after a wash
const BLINK := 0.7         ## s one that is hit shows
const SIGHT := 36.0        ## m from a player at which the model edits
const WASH := 7.0          ## m round a blast in the water, and as high as WASH_HIGH
const WASH_HIGH := 9.0
const WASH_SHARK := 4.5    ## m round a shark that falls back in
const BLAST_DB := 4.0      ## a grenade's blast or a bigger one; a robot that bursts is quieter
const SHARK_DB := -10.0
const SKIN := 0.1          ## m a bed's surface stands over the bed
## Not cut out: one dives into you and goes off, the other is under the water as it is.
const LEAVE := ["seeker", "shark"]
const MODELS := ["fishbot", "raptor", "whirlwind", "breaker"] ## what it can generate
const PINK := Color(1.0, 0.36, 0.8)

class Edit:
	var of: EnemyBase = null   ## the robot, or for a fake the one it is made after
	var fake := false
	var at := Vector3.ZERO
	var t := 0.0
	var frame: SelectionFrame

class Gone:
	var of: EnemyBase
	var left := 0.0
	var blink := 0.0
	var things: Array[VisualInstance3D] = [] ## what it draws ...
	var masks: Array[int] = []  ## ... and the layers each was drawn on

var base := SKIN             ## m, where the basin's water stands
var mirror: WaterMirror
var gone: Array[Gone] = []
var edits: Array[Edit] = []
var fakes: Array[Forgery] = []
var _next := FIRST
var _turn_out := true
var _look := 0.0
var _rest := {}              ## robot's id: game time from which it may be cut out again
var _known := {}
var _told := {}
var _layer: CanvasLayer
var _panels: Array[LayersPanel] = []

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null
	for g in gone:
		_paint_back(g)
	gone.clear()

func _ready() -> void:
	mirror = WaterMirror.new()
	mirror.name = "WaterMirror"
	mirror.level = base
	add_child(mirror)
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	AudioBus.sounded.connect(_on_sound)

# ---------- what others ask ----------

## The picture leaves this one out: no radar shows it either.
func hides(robot: Node) -> bool:
	return _gone_of(robot) != null

## The tide is coming or up: the model hurries.
func is_late() -> bool:
	return get_tree().get_nodes_in_group("flood_surge").any(func(f: Node) -> bool:
		return (f as FloodSurge).phase != FloodSurge.Phase.DRAINED)

func most_out() -> int:
	return OUT_MOST[clampi(GameState.difficulty, 0, 2)] + int(is_late())

func most_fake() -> int:
	return FAKE_MOST[clampi(GameState.difficulty, 0, 2)] + int(is_late())

func _gone_of(robot: Node) -> Gone:
	for g in gone:
		if g.of == robot:
			return g
	return null

## m, the surface of the highest water there is: the tide's, once it is up.
func water() -> float:
	var top := base
	for f in get_tree().get_nodes_in_group("flood_surge"):
		for b in (f as FloodSurge)._live:
			if is_instance_valid(b) and b.water:
				top = maxf(top, b.global_position.y + SKIN)
	return top

## Straight under this point there is water and no deck.
func over_water(at: Vector3) -> bool:
	var top := mirror.level
	if at.y < top:
		return false
	var q := PhysicsRayQueryParameters3D.create(at, Vector3(at.x, top + 0.02, at.z), 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# ---------- the model at work ----------

func _physics_process(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = 0.2
		_survey()
	_tick_edits(delta)
	_tick_gone(delta)
	if GameState.current_state != GameState.State.PLAYING or not _fighting():
		return
	_next -= delta
	if _next > 0.0:
		return
	_next = EVERY[clampi(GameState.difficulty, 0, 2)] * (IN_TIDE if is_late() else 1.0)
	for i in 2: # by turns, and the other one if there is no room for this one
		var out := _turn_out
		_turn_out = not _turn_out
		if out and _out_count() < most_out():
			var e := _pick()
			if e:
				cut_out(e)
				return
		elif not out and _fake_count() < most_fake():
			if generate():
				return
	_next = 1.0

func _survey() -> void:
	mirror.level = water()
	var added := 0
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or not e.is_node_ready():
			continue
		if added < 2 and not mirror.has(e): # a few at a time: a wave comes in at once
			mirror.add(e)
			added += 1
	for g in gone: # what it has put on since: smoke, a decal, a flash
		if g.blink <= 0.0:
			_paint_out(g)
	fakes = fakes.filter(func(f) -> bool: return is_instance_valid(f) and not f.is_queued_for_deletion())

func _near(at: Vector3) -> float:
	var d := INF
	for p: Node3D in GameState.players():
		d = minf(d, p.global_position.distance_to(at))
	return d

func _awake(e: EnemyBase) -> bool:
	return e != null and e.hp != null and e.hp.is_alive() and e.ice == null \
		and (e.state == EnemyBase.State.CHASE or e.state == EnemyBase.State.ATTACK)

func _fighting() -> bool:
	for n in get_tree().get_nodes_in_group("enemy"):
		if _awake(n as EnemyBase) and _near((n as Node3D).global_position) < SIGHT:
			return true
	return false

func _out_count() -> int:
	return gone.size() + edits.filter(func(d: Edit) -> bool: return not d.fake).size()

func _fake_count() -> int:
	return fakes.size() + edits.filter(func(d: Edit) -> bool: return d.fake).size()

func can_cut(e: EnemyBase) -> bool:
	if not _awake(e) or e.hijacked or e.codex_key() in LEAVE or hides(e):
		return false
	if edits.any(func(d: Edit) -> bool: return d.of == e and not d.fake):
		return false
	if GameState.game_time() < float(_rest.get(e.get_instance_id(), -INF)) or _near(e.global_position) > SIGHT:
		return false
	return over_water(e.global_position)

## The one to cut out next: the task's own robot if it can be had, else the nearest.
func _pick() -> EnemyBase:
	var best: EnemyBase = null
	var least := INF
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if not can_cut(e):
			continue
		var d := _near(e.global_position) - (100.0 if e.is_in_group("objective") else 0.0)
		if d < least:
			least = d
			best = e
	return best

## A selection closes round this robot; it is out of the picture when it is done.
func cut_out(e: EnemyBase) -> void:
	var d := Edit.new()
	d.of = e
	d.frame = _frame(tr("remove: %s") % _name_of(e).to_lower(), e.global_position, _size_of(e), Color.WHITE)
	edits.append(d)
	if not _known.has(e.get_instance_id()):
		_known[e.get_instance_id()] = true
		e.hp.damaged.connect(_on_hit.bind(e))
		e.hp.died.connect(_on_died.bind(e))
	AudioBus.play_synth_at("edit_select", e.global_position, 2.0)

## It makes one up, over open water where it can be found out. False if there is no room for it.
func generate() -> bool:
	var like: Array[EnemyBase] = []
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if _awake(e) and e.codex_key() in MODELS and e.elite == "" and not hides(e) and _near(e.global_position) < SIGHT:
			like.append(e)
	if like.is_empty():
		return false
	var e: EnemyBase = like[randi() % like.size()]
	for i in 8:
		var a := randf() * TAU
		var at := e.global_position + Vector3(cos(a), 0, sin(a)) * randf_range(4.0, 7.0)
		at.y = clampf(at.y, mirror.level + 2.2, mirror.level + 5.0)
		if not over_water(at) or not _free(at):
			continue
		var d := Edit.new()
		d.fake = true
		d.of = e
		d.at = at
		d.frame = _frame(tr("add: %s, photorealistic, 8k") % _name_of(e).to_lower(), at, _size_of(e), PINK)
		edits.append(d)
		AudioBus.play_synth_at("edit_select", at, 0.0, 1.25)
		return true
	return false

func _free(at: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = 1.3
	q.shape = s
	q.transform.origin = at
	q.collision_mask = 0b0000101
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func _tick_edits(delta: float) -> void:
	for d: Edit in edits.duplicate():
		var ok := is_instance_valid(d.of) and d.of.hp.is_alive()
		if not ok:
			_drop(d)
			continue
		d.t += delta
		if not d.fake:
			d.at = d.of.global_position
		d.frame.global_position = d.at + Vector3.UP * 0.8
		d.frame.show_done(d.t / CUT)
		if d.t < CUT:
			continue
		edits.erase(d)
		d.frame.close()
		if d.fake:
			_make(d)
		else:
			_take_out(d.of)

func _drop(d: Edit) -> void:
	edits.erase(d)
	d.frame.close(false)

func _take_out(e: EnemyBase) -> void:
	var g := Gone.new()
	g.of = e
	g.left = OUT_LASTS
	gone.append(g)
	_paint_out(g)
	mirror.mark(e, 1.0)
	e._think("erased")
	AudioBus.play_synth_at("edit_erase", e.global_position, 2.0)
	_tell("out", tr("PAINTED OUT"), tr("The basin's model takes robots out of the picture. The water still has them."))
	cut.emit(e)

func _make(d: Edit) -> void:
	var f := Forgery.new()
	f.like(d.of)
	get_tree().current_scene.add_child(f)
	f.global_position = d.at
	f.life = Forgery.LASTS
	f.shot.connect(_on_fake_shot)
	fakes.append(f)
	_tell("fake", tr("GENERATED"), tr("What has no reflection is not there. Shoot one, and the model learns from it."))
	made.emit(f)

func _tick_gone(delta: float) -> void:
	for g: Gone in gone.duplicate():
		if not is_instance_valid(g.of):
			gone.erase(g)
			continue
		g.left -= delta
		if g.left <= 0.0 or g.of.hijacked:
			bring_back(g.of, REST)
			continue
		if g.blink > 0.0:
			g.blink -= delta
			if g.blink <= 0.0:
				_paint_out(g)

## Back into the picture, and left alone for `rest` seconds.
func bring_back(e: EnemyBase, rest: float) -> void:
	var g := _gone_of(e)
	if g == null:
		return
	gone.erase(g)
	_paint_back(g)
	mirror.mark(e, 0.0)
	_rest[e.get_instance_id()] = GameState.game_time() + rest

func _paint_out(g: Gone) -> void:
	var all: Array[Node] = g.of.find_children("*", "VisualInstance3D", true, false)
	for n in all:
		var v := n as VisualInstance3D
		if v.layers != 0:
			g.things.append(v)
			g.masks.append(v.layers)
			v.layers = 0

func _paint_back(g: Gone) -> void:
	for i in g.things.size():
		if is_instance_valid(g.things[i]):
			g.things[i].layers = g.masks[i]
	g.things.clear()
	g.masks.clear()

# ---------- what a player does about it ----------

func _on_hit(_amount: float, _source: Node, e: EnemyBase) -> void:
	for d: Edit in edits.duplicate():
		if d.of == e and not d.fake:
			_drop(d)
			_rest[e.get_instance_id()] = GameState.game_time() + REST
			AudioBus.play_synth_at("edit_cancel", e.global_position, 2.0)
			called_off.emit(e)
	var g := _gone_of(e)
	if g:
		g.blink = BLINK
		_paint_back(g)

func _on_died(source: Node, e: EnemyBase) -> void:
	if not hides(e):
		return
	bring_back(e, INF)
	if is_instance_valid(source) and source.is_in_group("player"):
		GameState.note_unpictured(e.global_position)

func _on_fake_shot(f: Forgery) -> void:
	_tell("shot", tr("THANK YOU FOR YOUR FEEDBACK"), tr("That robot was generated. The model takes out a real one for it."))
	AudioBus.play_synth_at("edit_learn", f.global_position, 2.0)
	if _out_count() < most_out():
		var e := _pick()
		if e:
			cut_out(e)

func _on_sound(id: String, at: Vector3, db: float) -> void:
	if id != "explosion" or at.y > mirror.level + 1.2:
		return
	if db >= BLAST_DB and over_water(Vector3(at.x, maxf(at.y, mirror.level) + 0.3, at.z)):
		wash(at, WASH)
	elif is_equal_approx(db, SHARK_DB):
		wash(at, WASH_SHARK)

## Water comes up round `at`: what was edited near it is as it was.
func wash(at: Vector3, reach: float) -> int:
	var n := 0
	var wet := func(p: Vector3) -> bool:
		return Vector2(p.x - at.x, p.z - at.z).length() < reach and p.y - mirror.level < WASH_HIGH
	for g: Gone in gone.duplicate():
		if is_instance_valid(g.of) and wet.call(g.of.global_position):
			_drip(g.of.global_position)
			bring_back(g.of, REST_WASHED)
			n += 1
	for d: Edit in edits.duplicate():
		if wet.call(d.at):
			_drop(d)
			n += 1
	for f in fakes:
		if is_instance_valid(f) and wet.call(f.global_position):
			_drip(f.global_position)
			f.shatter(false)
			n += 1
	if reach >= WASH:
		_column(Vector3(at.x, mirror.level, at.z), reach)
	if n > 0:
		_tell("wash", tr("WASHED OFF"), tr("The picture does not hold in water. A blast in it clears what is over it."))
		washed.emit(n)
	return n

# ---------- how it shows ----------

func _tell(what: String, title: String, text: String) -> void:
	if _told.has(what):
		return
	_told[what] = true
	GameState.skirmish_event.emit(title, text)

func _name_of(e: EnemyBase) -> String:
	return tr(str(EnemyCodex.get_entry(e.codex_key()).get("name", e.codex_key().to_upper())))

func _size_of(e: EnemyBase) -> float:
	return 2.6 * maxf(e.scale.x, 1.0) * (1.25 if e.codex_key() in ["breaker", "whirlwind"] else 1.0)

func _frame(says: String, at: Vector3, size: float, tint: Color) -> SelectionFrame:
	var f := SelectionFrame.new(says, size, tint)
	add_child(f)
	f.global_position = at + Vector3.UP * 0.8
	return f

## Rows for the panel: what is out of the picture, how long still, and whether it is about to shoot.
func rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g in gone:
		if is_instance_valid(g.of):
			out.append({"name": _name_of(g.of), "left": g.left / OUT_LASTS, "hot": maxf(g.of.recoil, 1.0 if g.of._telegraphing else 0.0)})
	return out

func _process(_delta: float) -> void:
	_layer.visible = GameState.current_state == GameState.State.PLAYING
	var n := maxi(1, get_tree().get_nodes_in_group("player").size())
	if _panels.size() != n:
		for o in _panels:
			o.queue_free()
		_panels.clear()
		for i in n:
			var o := LayersPanel.new()
			o.place(float(i + 1) / float(n))
			_layer.add_child(o)
			_panels.append(o)
	var r := rows()
	for o in _panels:
		o.show_rows(r)

func _drip(at: Vector3) -> void:
	_spray(at, 26, 0.7, 3.0, 0.9)

## The water a blast throws up: a ring, and a wall of drops as high as it washes.
func _column(at: Vector3, reach: float) -> void:
	_spray(at, 150, reach * 0.4, 13.5, 1.5)
	_spray(at, 70, reach * 0.75, 7.0, 1.1)
	AudioBus.play_synth_at("water_column", at, 5.0)

func _spray(at: Vector3, count: int, wide: float, up: float, secs: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = count
	p.lifetime = secs
	p.explosiveness = 0.92
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = wide
	p.direction = Vector3.UP
	p.spread = 16.0
	p.initial_velocity_min = up * 0.45
	p.initial_velocity_max = up
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 2.2
	var q := SphereMesh.new()
	q.radius = 0.07
	q.height = 0.24
	q.radial_segments = 6
	q.rings = 3
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.72, 0.92, 1.0, 0.55)
	q.material = m
	p.mesh = q
	p.position = Vector3(at.x, at.y, at.z)
	p.emitting = true
	p.finished.connect(p.queue_free)
	add_child(p)
