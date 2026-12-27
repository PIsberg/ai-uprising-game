class_name Maximizer
# @lat: [[meta-systems#Paperclip Maximizer]]
extends CharacterBody3D
## The PAPERCLIP MAXIMIZER skirmish event: a small polite robot with one goal, which has
## nothing against anybody. It makes paperclips out of whatever is nearest: supplies and
## wrecks at first, robots once it is WANT_ROBOTS heavy, and from WANT_PLAYERS on it has
## worked out that there is iron in people too. Every meal makes it larger, tougher and
## faster, and at COPY_AT it builds another one of itself.
##   small    it hurts nobody. Shot at, it runs: switched off it could not make any
##   hungry   with nothing better near it bends the floor: slowly, but it never stops
##   fed      it eats your enemies for you
##   large    it comes for you, and for the rounds in your pockets
## So: delete it at once for a little, or let it clean up first and hope. What it pays
## (PAY + PER_KG x mass) and drops goes by what it has eaten. After LIFE it moves on.
## It is in group "maximizer" and in no group a robot is in: it is on nobody's side, no
## task counts it and no robot shoots at it. tests/maximizer_probe.

signal ate(what: String)
signal copied(other: Maximizer)

const LIFE := 100.0
const START := 1.0             ## mass it comes with
const WANT_ROBOTS := 3.0
const COPY_AT := 5.0
const COPY_MASS := 1.5         ## what a copy costs, and weighs
const COPIES := 3              ## of them at once, at most
const COPY_GAP := 12.0
const WANT_PLAYERS := 6.0
const FULL := 8.0
const MOST := 14.0            ## as heavy as one gets
const TOP_SPEED := 6.6         ## under a sprint
const MEAL := {"pickup": 1.0, "wreck": 1.0, "robot": 1.6, "player": 0.4, "floor": 0.4}
const FAR := 32.0              ## m it goes for something better than the floor
const BASE_HP: Array[float] = [70.0, 100.0, 130.0]   ## by difficulty
const KG_HP: Array[float] = [35.0, 50.0, 65.0]       ## more for each unit of mass
const BITE: Array[float] = [10.0, 16.0, 22.0]
const ROUNDS := 0.2            ## share of the spare rounds of every gun it takes with a bite
const BITE_GAP := 1.8
const SPEED := 4.4
const KG_SPEED := 0.3
const CHEW := {"pickup": 0.8, "wreck": 0.8, "robot": 0.8, "player": 0.01, "floor": 3.0} ## s a meal takes
const FLEE := 2.2
const PAY := 100
const PER_KG := 40
const WRECK_LIFE := 14.0       ## s a fallen robot is still worth the way
const STEEL := Color(0.78, 0.8, 0.84)
const LINES := {
	"hello": "It looks like you are trying to survive. Would you like help?",
	"pickup": "You were not using this.",
	"wreck": "Waste not.",
	"robot": "It would have wanted this.",
	"floor": "The floor will do.",
	"copy": "Two of me can bend twice as many.",
	"flee": "I cannot make paperclips if I am switched off.",
	"player": "There are four grams of iron in you. That is four paperclips.",
	"bye": "There is nothing left to bend here.",
}

var mass := START
var made := 0                  ## paperclips
var meals := {"pickup": 0, "wreck": 0, "robot": 0, "player": 0, "floor": 0}
var hp := Damageable.new()
var food := {}                 ## {kind, node, at}: what it is after
var rng := RandomNumberGenerator.new()

var _age := 0.0
var _chew := 0.0
var _bite := 0.0
var _flee := 0.0
var _flee_cd := 0.0
var _flee_from := Vector3.ZERO
var _look_cd := 0.0
var _copy_cd := COPY_GAP
var _skip := {}                ## instance id -> s it leaves that alone
var _seen := {}                ## instance id -> robot it has seen standing
var _wrecks: Array[Dictionary] = []
var _path := PackedVector3Array()
var _path_t := 0.0
var _slow_t := 0.0             ## s it has got nowhere
var _long_t := 0.0             ## s it has been after this meal
var _gone := false
var _model: Node3D
var _clip: Node3D
var _pupils: Array[MeshInstance3D] = []
var _red: StandardMaterial3D
var _shape: CapsuleShape3D
var _cs: CollisionShape3D
var _count: Label3D
var _bubble: Label3D
var _bubble_t := 0.0
var _hop := 0.0

static var _clip_mesh: ArrayMesh

func _init() -> void:
	hp.name = "Damageable"

func _ready() -> void:
	add_to_group("maximizer")
	rng.randomize()
	collision_layer = 4
	collision_mask = 1
	_cs = CollisionShape3D.new()
	_shape = CapsuleShape3D.new()
	_cs.shape = _shape
	add_child(_cs)
	hp.max_health = 1.0
	add_child(hp)
	hp.damaged.connect(_on_hurt)
	hp.died.connect(_on_died)
	_build()
	_grow(0.0)
	hp.current_health = hp.max_health
	_copy_cd = COPY_GAP * 0.5
	if get_tree().get_nodes_in_group("maximizer").size() == 1:
		say("hello")

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

func size() -> float:
	return 0.9 + 0.17 * mass

# ---------- what it looks like ----------

## The bent wire everybody knows, 1.13 m tall, standing on its lower loop.
static func clip_mesh() -> ArrayMesh:
	if _clip_mesh:
		return _clip_mesh
	var pts: Array[Vector3] = [Vector3(-0.1, 0.32, 0)]
	var arc := func(c: Vector3, r: float, from: float, to: float) -> void:
		for k in 9:
			var a := lerpf(from, to, k / 8.0)
			pts.append(c + Vector3(cos(a), sin(a), 0) * r)
	arc.call(Vector3(0, 0.8, 0), 0.1, PI, 0.0)
	arc.call(Vector3(-0.05, 0.18, 0), 0.15, 0.0, -PI)
	arc.call(Vector3(0, 0.93, 0), 0.2, PI, 0.0)
	pts.append(Vector3(0.2, 0.34, 0))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 6
	for i in pts.size():
		var d := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var n := d.cross(Vector3.BACK).normalized()
		for s in SIDES:
			var a := TAU * s / SIDES
			var o := n * cos(a) + Vector3.BACK * sin(a)
			st.set_normal(o)
			st.add_vertex(pts[i] + o * 0.034)
	for i in pts.size() - 1:
		for s in SIDES:
			var a := i * SIDES + s
			var b := i * SIDES + (s + 1) % SIDES
			for v: int in [a, b, a + SIDES, b, b + SIDES, a + SIDES]:
				st.add_index(v)
	_clip_mesh = st.commit()
	return _clip_mesh

static func steel() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = STEEL
	m.metallic = 0.9
	m.roughness = 0.24
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _part(on: Node3D, mesh: Mesh, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = m
	on.add_child(mi)
	return mi

func _build() -> void:
	_model = Node3D.new()
	add_child(_model)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.09, 0.1, 0.12)
	dark.roughness = 0.6
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.5, 0.22)
	brass.metallic = 0.85
	brass.roughness = 0.35
	var bed := BoxMesh.new()
	bed.size = Vector3(0.5, 0.14, 0.66)
	_part(_model, bed, Vector3(0, 0.2, 0.04), dark)
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.12
	wheel.bottom_radius = 0.12
	wheel.height = 0.09
	for x: float in [-0.27, 0.27]:
		for z: float in [-0.19, 0.27]:
			_part(_model, wheel, Vector3(x, 0.12, z), dark).rotation.z = PI * 0.5
	var spool := CylinderMesh.new()
	spool.top_radius = 0.17
	spool.bottom_radius = 0.17
	spool.height = 0.34
	_part(_model, spool, Vector3(0, 0.42, 0.22), brass).rotation.z = PI * 0.5
	_clip = Node3D.new()
	_clip.position = Vector3(0, 0.24, -0.12)
	_model.add_child(_clip)
	_part(_clip, clip_mesh(), Vector3.ZERO, steel())
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.97, 0.97, 0.95)
	white.roughness = 0.2
	_red = StandardMaterial3D.new()
	_red.albedo_color = Color(0.02, 0.02, 0.03)
	_red.emission_enabled = true
	_red.emission = Color(1.0, 0.03, 0.01)
	_red.emission_energy_multiplier = 0.0
	var ball := SphereMesh.new()
	ball.radius = 0.085
	ball.height = 0.17
	var dot := SphereMesh.new()
	dot.radius = 0.042
	dot.height = 0.084
	var brow := BoxMesh.new()
	brow.size = Vector3(0.15, 0.03, 0.03)
	for x: float in [-0.1, 0.1]:
		_part(_clip, ball, Vector3(x, 0.84, -0.07), white)
		_pupils.append(_part(_clip, dot, Vector3(x, 0.84, -0.13), _red))
		_part(_clip, brow, Vector3(x, 0.99, -0.09), dark).rotation.z = 0.25 * signf(-x)
	_count = _label(0.0045, 44, Color(0.6, 0.66, 0.75))
	_count.no_depth_test = true
	_bubble = _label(0.0042, 40, Color(0.74, 0.7, 0.5))
	_bubble.width = 620.0
	_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM

func _label(px: float, font: int, c: Color) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = px
	l.font_size = font
	l.outline_size = 10
	l.modulate = c
	add_child(l)
	return l

func say(line: String) -> void:
	_bubble.text = tr(LINES[line])
	_bubble_t = 4.0

## 4213 -> 4 213
static func grouped(n: int) -> String:
	var s := str(n)
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += " "
		out += s[i]
	return out

func _grow(by: float) -> void:
	mass = minf(mass + by, MOST)
	var was := hp.max_health
	hp.max_health = BASE_HP[tier()] + KG_HP[tier()] * mass
	hp.current_health = clampf(hp.current_health + maxf(0.0, hp.max_health - was), 1.0, hp.max_health)
	made = int(100.0 * pow(2.2, mass))
	var s := size()
	_model.scale = Vector3.ONE * s
	_shape.radius = minf(0.42 * s, 0.8)
	_shape.height = maxf(1.45 * s, _shape.radius * 2.0)
	_cs.position.y = _shape.height * 0.5
	_count.position.y = 1.5 * s + 0.25
	_bubble.position.y = _count.position.y + 0.3
	_red.emission_energy_multiplier = 1.1 if mass >= WANT_PLAYERS else 0.0
	_red.albedo_color = Color(0.7, 0.0, 0.0) if mass >= WANT_PLAYERS else Color(0.02, 0.02, 0.03)

# ---------- what it wants ----------

func _physics_process(delta: float) -> void:
	if _gone:
		return
	_age += delta
	if _age >= LIFE:
		_leave()
		return
	_bite -= delta
	_flee -= delta
	_flee_cd -= delta
	_copy_cd -= delta
	for id: int in _skip.keys():
		_skip[id] -= delta
		if _skip[id] <= 0.0:
			_skip.erase(id)
	_look_cd -= delta
	if _look_cd <= 0.0:
		_look_cd = 0.3
		_watch()
		if _chew <= 0.0:
			_choose()
	velocity.y = maxf(velocity.y - 22.0 * delta, -30.0) if not is_on_floor() else -1.0
	var to := Vector3.ZERO
	if _flee > 0.0:
		var away := global_position - _flee_from
		away.y = 0.0
		to = away.normalized().rotated(Vector3.UP, sin(_age * 5.0) * 0.7) * _speed() * 1.35
	elif _chew > 0.0:
		_chew -= delta
		if _chew <= 0.0:
			_swallow()
	elif not food.is_empty():
		var at := _food_at()
		if _can_reach(at, 0.0):
			_chew = CHEW[food["kind"]]
			if food["kind"] == "robot":
				(food["node"] as EnemyBase).emp_disable(_chew + 0.4) # it holds still for this
		else:
			to = _way(at, delta) * _speed()
	velocity.x = to.x
	velocity.z = to.z
	if to.length() > 0.5:
		rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), delta * 8.0)
	var was := global_position
	move_and_slide()
	# It gets nowhere, or the way ends under a deck with the meal on top: something else, then.
	if not food.is_empty() and _chew <= 0.0 and _flee <= 0.0:
		_slow_t = _slow_t + delta if global_position.distance_to(was) < _speed() * delta * 0.25 else 0.0
		_long_t += delta
		if _slow_t > 1.2 or _long_t > 15.0:
			_pass_over()
	if mass >= COPY_AT and _copy_cd <= 0.0 and get_tree().get_nodes_in_group("maximizer").size() < COPIES:
		_copy()

func _speed() -> float:
	return minf(SPEED + KG_SPEED * mass, TOP_SPEED)

func _reach() -> float:
	return 0.9 + 0.4 * size() + (0.5 if food.get("kind", "") in ["robot", "player"] else 0.0)

func _can_reach(at: Vector3, slack: float) -> bool:
	var d := at - global_position
	return Vector2(d.x, d.z).length() < _reach() + slack and absf(d.y) < 2.6 + size()

func _food_at() -> Vector3:
	var n: Variant = food["node"]
	return (n as Node3D).global_position if is_instance_valid(n) else food["at"]

## Who stood a moment ago and does not now is a wreck.
func _watch() -> void:
	var there := {}
	for e: Node in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase:
			there[e.get_instance_id()] = true
			_seen[e.get_instance_id()] = (e as EnemyBase).global_position
	for id: int in _seen.keys():
		var o := instance_from_id(id) as EnemyBase if is_instance_id_valid(id) else null
		if there.has(id) and o and o.state != EnemyBase.State.DEAD and o.hp.current_health > 0.0:
			continue
		if o == null or o.state == EnemyBase.State.DEAD:
			_wrecks.append({"id": id, "at": _seen[id], "until": _age + WRECK_LIFE})
		_seen.erase(id)
	_wrecks = _wrecks.filter(func(w: Dictionary) -> bool: return w["until"] > _age and not _skip.has(w["id"]))

## A robot that may be eaten: on its feet, of no use to a system, and nobody's boss.
func eats(e: EnemyBase) -> bool:
	return is_instance_valid(e) and e.state != EnemyBase.State.DEAD and e.hp.current_health > 0.0 \
			and e.driver == null and e.ice == null and not e.phased and not e.hijacked and e.pilot == null \
			and e.escort_goal == null and e.courier_goal == null and not e.is_bounty \
			and e.hp.floor_health <= 0.0 and not e.hp.invulnerable and e.hp.warded_by == null \
			and not e.boss_class() and not e.is_in_group("hvt") \
			and absf(e.global_position.y - global_position.y) < 2.5

func _choose() -> void:
	var best := INF
	var all: Array[Dictionary] = []
	for n in get_tree().get_nodes_in_group("pickup"):
		var p := n as Pickup
		if p and not p.is_queued_for_deletion() and p.kind in Pickup.MAGNET_KINDS:
			all.append({"kind": "pickup", "node": p, "at": p.global_position, "more": 0.0})
	for w in _wrecks:
		all.append({"kind": "wreck", "node": null, "at": w["at"], "id": w["id"], "more": 0.0})
	if mass >= WANT_ROBOTS:
		for n in get_tree().get_nodes_in_group("enemy"):
			if n is EnemyBase and eats(n):
				all.append({"kind": "robot", "node": n, "at": (n as Node3D).global_position, "more": 0.0})
	if mass >= WANT_PLAYERS and _bite <= 0.0:
		for p in GameState.living_players():
			all.append({"kind": "player", "node": p, "at": p.global_position, "more": 4.0})
	if food.get("kind", "") == "floor":
		all.append(food) # that spot it has begun with, not a new one every time
	else:
		var by := global_position + Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU) * 3.0
		all.append({"kind": "floor", "node": null, "id": 0, "more": -FAR,
				"at": NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, by)})
	food = {}
	for f in all:
		var id: int = f["id"] if f.has("id") else (f["node"] as Node).get_instance_id()
		if _skip.has(id) or absf(f["at"].y - global_position.y) > 6.0:
			continue
		var d: float = global_position.distance_to(f["at"]) - f["more"]
		if d < best:
			best = d
			f["id"] = id
			food = f

func _pass_over() -> void:
	if not food.is_empty():
		_skip[food["id"]] = 30.0 if food["kind"] != "floor" else 0.5
	food = {}
	_slow_t = 0.0
	_long_t = 0.0

func _way(at: Vector3, delta: float) -> Vector3:
	_path_t -= delta
	if _path_t <= 0.0:
		_path_t = 0.4
		_path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, global_position, at, true)
	var next := at
	while _path.size() > 0:
		if Vector2(_path[0].x - global_position.x, _path[0].z - global_position.z).length() < 0.45:
			_path.remove_at(0)
			continue
		next = _path[0]
		break
	var d := next - global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.05 else Vector3.ZERO

func _swallow() -> void:
	if food.is_empty():
		return
	var kind: String = food["kind"]
	var n: Variant = food["node"]
	var at := _food_at()
	var got := _can_reach(at, 1.6)
	var f := food
	food = {}
	_long_t = 0.0
	_skip[f["id"]] = 4.0 if kind != "floor" else 0.0 # if it gets away it is left alone for that long
	if not kind in ["wreck", "floor"] and (not is_instance_valid(n) or (n as Node).is_queued_for_deletion() or not got):
		return # it got away
	if kind != "floor":
		_skip[f["id"]] = 60.0
	match kind:
		"pickup":
			(n as Node).queue_free()
		"wreck":
			var o: Variant = instance_from_id(f["id"]) if is_instance_id_valid(f["id"]) else null
			if is_instance_valid(o) and o is Node3D:
				(o as Node3D).visible = false
		"robot":
			var e := n as EnemyBase
			if not eats(e):
				return
			_seen.erase(f["id"])
			e.hp.apply_damage(99999.0, self, false, global_position, true)
			if e.hp.current_health > 0.0:
				return
			e.visible = false
		"player":
			_skip.erase(f["id"])
			_bite = BITE_GAP
			_nibble(n)
	meals[kind] += 1
	if meals[kind] == 1 or (kind == "robot" and meals[kind] % 3 == 0):
		say(kind)
	var before := mass
	_grow(MEAL[kind])
	ClipHeap.of(self).drop(Vector3(at.x, global_position.y, at.z), int(8.0 + 6.0 * float(MEAL[kind])), 1.1)
	AudioBus.play_synth_at("clip_bend", global_position, 2.0, clampf(1.5 - mass * 0.07, 0.6, 1.5))
	if before < WANT_PLAYERS and mass >= WANT_PLAYERS:
		say("player")
		GameState.skirmish_event.emit("IT HAS DONE THE SUMS", "There is iron in people too. It is coming for you, and for your ammunition.")
	ate.emit(kind)

## Some health, a shove, and a fifth of the spare rounds of every gun.
func _nibble(p: Node3D) -> void:
	var d := p.get_node_or_null("Damageable") as Damageable
	if d:
		d.apply_damage(BITE[tier()], self, false, global_position + Vector3.UP)
	var out := p.global_position - global_position
	out.y = 0.0
	if p.has_method("launch"):
		p.launch(out.normalized() * 6.0 + Vector3.UP * 3.0, 0.2)
	var wm: Variant = p.get("weapon_holder")
	if wm == null:
		return
	var lost := 0
	for w: Weapon in (wm as Node).get("weapons"):
		var k := int(w.reserve * ROUNDS)
		w.reserve -= k
		lost += k
	if lost > 0 and p.has_method("notify_pickup"):
		p.notify_pickup(tr("%d ROUNDS ARE PAPERCLIPS NOW") % lost)

func _copy() -> void:
	_copy_cd = COPY_GAP
	var m := Maximizer.new()
	m.mass = COPY_MASS
	m._age = _age # they all go together
	var side := 1.0 if get_tree().get_nodes_in_group("maximizer").size() % 2 else -1.0
	get_parent().add_child(m)
	m.global_position = global_position + global_basis.x * side * (0.6 + size() * 0.5) + Vector3.UP * 0.2
	_grow(-COPY_MASS)
	hp.current_health = minf(hp.current_health, hp.max_health)
	say("copy")
	GameState.skirmish_event.emit("IT HAS BUILT ANOTHER ONE", "One goal, more hands.")
	copied.emit(m)

# ---------- its end ----------

func _on_hurt(_amount: float, source: Node) -> void:
	if _gone or mass >= WANT_PLAYERS or _flee_cd > 0.0 or not is_instance_valid(source) or not source is Node3D:
		return
	_flee = FLEE
	_flee_cd = 6.0
	_flee_from = (source as Node3D).global_position
	_chew = 0.0
	say("flee")

func _on_died(source: Node) -> void:
	if _gone:
		return
	_end()
	if not (is_instance_valid(source) and source.is_in_group("player")):
		return
	var pay := PAY + roundi(PER_KG * mass / 10.0) * 10
	GameState.add_score(pay)
	for k in clampi(int(mass / 2.5), 0, 4): # some of it is still whole
		var ps: PackedScene = EnemyBase.PICKUP_AMMO if k % 2 == 0 else EnemyBase.PICKUP_HEALTH
		var p := ps.instantiate() as Node3D
		var a := k * TAU / 4.0
		p.position = get_parent_node_3d().to_local(global_position + Vector3(cos(a), 0.0, sin(a)) * 1.3 + Vector3.UP * 0.4) if get_parent_node_3d() else global_position
		get_parent().add_child.call_deferred(p)
	if mass >= FULL:
		GameState.instrumental.emit()
	var left := get_tree().get_nodes_in_group("maximizer").size()
	GameState.skirmish_event.emit("MAXIMIZER DELETED", (tr("+%d. Its %s paperclips are nobody's now.") % [pay, grouped(made)]) if left == 0 else (tr("+%d. There are %d more.") % [pay, left]))

func _leave() -> void:
	say("bye")
	if get_tree().get_nodes_in_group("maximizer").size() == 1:
		GameState.skirmish_event.emit("IT HAS MOVED ON", tr("%s paperclips. It never had anything against you.") % grouped(made))
	_end()

func _end() -> void:
	_gone = true
	remove_from_group("maximizer")
	collision_layer = 0
	_count.visible = false
	var heap := ClipHeap.of(self)
	heap.drop(global_position, 40 + int(mass * 6.0), 1.6 + mass * 0.12)
	AudioBus.play_synth_at("clip_burst", global_position, 4.0)
	if get_tree().get_nodes_in_group("maximizer").is_empty():
		heap.fade()
	var tw := create_tween()
	tw.tween_property(_model, "scale", _model.scale * Vector3(1.3, 0.05, 1.3), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_interval(1.2)
	tw.tween_callback(queue_free)

## The death screen's "Taken down by".
func _kill_label() -> String:
	return "THE MAXIMIZER"

func _process(delta: float) -> void:
	_bubble_t -= delta
	_bubble.visible = _bubble_t > 0.0
	if _gone:
		return
	_count.text = tr("%s PAPERCLIPS") % grouped(made)
	var go := Vector2(velocity.x, velocity.z).length()
	_hop = fmod(_hop + delta * (2.0 + go * 0.5), TAU)
	var bend := sin(_hop * 2.0)
	if _chew > 0.0:
		bend = sin(_age * 40.0) # it is bending something
	_clip.rotation.x = -0.12 * minf(1.0, go / 4.0) + bend * 0.05
	_clip.rotation.z = bend * (0.25 if _chew > 0.0 else 0.08)
	_clip.scale = Vector3(1.0 - bend * 0.03, 1.0 + bend * 0.05, 1.0)
	# It looks at what it wants.
	var at := _food_at() if not food.is_empty() else global_position - global_basis.z * 4.0
	var d := (_clip.global_basis.inverse() * (at + Vector3.UP * 0.4 - _clip.global_position)).normalized()
	for i in _pupils.size():
		_pupils[i].position = Vector3(-0.1 + 0.2 * i, 0.84, -0.07) + Vector3(clampf(d.x, -0.7, 0.7), clampf(d.y, -0.6, 0.6), -1.0).normalized() * 0.062

## What they leave behind: one heap for all of them, at most MOST clips, the oldest first out.
class ClipHeap extends MultiMeshInstance3D:
	const MOST := 700
	var _next := 0

	static func of(who: Maximizer) -> ClipHeap:
		var h := who.get_tree().get_first_node_in_group("clip_heap") as ClipHeap
		if h == null:
			h = ClipHeap.new()
			h.add_to_group("clip_heap")
			who.get_parent().add_child(h)
		return h

	func _ready() -> void:
		top_level = true
		global_transform = Transform3D.IDENTITY
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Maximizer.clip_mesh()
		mm.instance_count = MOST
		mm.visible_instance_count = 0
		multimesh = mm
		material_override = Maximizer.steel()
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		custom_aabb = AABB(Vector3(-400, -50, -400), Vector3(800, 100, 800))

	func drop(at: Vector3, n: int, spread: float) -> void:
		for k in n:
			var a := randf() * TAU
			var o := Vector3(cos(a), 0, sin(a)) * sqrt(randf()) * spread
			var lie := Basis(Vector3.UP, randf() * TAU) * Basis(Vector3.RIGHT, -PI * 0.5 + randf_range(-0.12, 0.12))
			multimesh.set_instance_transform(_next, Transform3D(lie.scaled(Vector3.ONE * randf_range(0.17, 0.26)), at + o + Vector3.UP * randf_range(0.012, 0.05)))
			_next = (_next + 1) % MOST
			multimesh.visible_instance_count = mini(MOST, maxi(multimesh.visible_instance_count, _next if _next > 0 else MOST))

	func fade() -> void:
		remove_from_group("clip_heap")
		var tw := create_tween()
		tw.tween_interval(20.0)
		tw.tween_property(self, "position:y", -0.4, 3.0)
		tw.tween_callback(queue_free)
