# @lat: [[levels-acts-1-3#The World Model]]
class_name WorldModel
extends Node3D
## The OVERSEER does not look at the deck (level overseer, def key `world_model`). It looks at its
## model of the deck, on a table in the middle of it, and it trusts the model more than the world:
## whatever happens in there, happens. Shoot a piece and its robot is hit. Drop a grenade in it and
## one 22 times as big comes out of the sky. Lean over it and there you are over the horizon, 40 m
## tall; climb onto it and you walk about in the level. It believes only so much: every use costs
## CONFIDENCE, and at none the model has diverged from reality and is a table for RESYNC seconds.
## The OVERSEER uses it as well: GiantPointer. tests/world_model_probe.

const TOP := 0.92 ## m, the board
const TALLER := 1.9 ## times its height to scale that a piece has, or a robot is as small as a nail
const SHOT := 1.5 ## of what a piece is hit for, to its robot
const BELIEVES := 500.0 ## damage it passes on
const BOMB := 0.55 ## of its confidence for a grenade
const STEP_COSTS := 0.12
const REGAINS := 0.045 ## a second, 3 s after it was last used
const RESYNC := 12.0
const LEANS := 2.6 ## m from the rim: from here you are over the horizon
const FALL := 1.35 ## s a grenade is in the sky
const FALLS_FROM := 70.0
const FLATTENS := 180.0
const FLATTENS_YOU := 45.0
const STEP := 40.0 ## what a boot does
const STEP_REACH := 4.5
const STEP_EVERY := 0.5
const CLICK_EVERY := 17.0
const CLICK_AT_TABLE := 10.0
const EXPLOSION := preload("res://scenes/fx/grenade_explosion.tscn")
const BLUE := Color(0.4, 0.82, 1.0)
const HUNTS := Color(1.0, 0.25, 0.15)
const YOURS := Color(0.4, 1.0, 0.5)

static var now: WorldModel

var level: Node ## whose solids stand on it; null: whatever it hangs under
var world := Vector2(123.2, 123.2) ## m, the floor
var size := 5.6 ## m, the table
var k := 1.0 / 22.0
var confidence := 1.0
var lost := 0.0 ## s until it agrees with the world again
var pieces := {} ## robot -> Piece
var giants := {} ## player -> Node3D
var pointer: GiantPointer
var falling: Array = [] ## [{big, mini, at, t, landed}]
var kills := 0 ## robots destroyed through it
var _survey_in := 4
var _idle := 0.0
var _look := 0.0
var _step := {} # player -> s until their next step counts
var _told := false
var _mats: Array[ShaderMaterial] = []
var _figs := {} # colour name -> material
var _labels: Array[Label3D] = []
var _players := {} # player -> their piece
var _solid: StaticBody3D
var boxes: Array[Transform3D] = [] ## what stands on the board, in its own space
var drums: Array[Transform3D] = []

static var _mesh := {}

func _enter_tree() -> void:
	now = self
	add_to_group("world_model")

func _exit_tree() -> void:
	if now == self:
		now = null

# ---------- the two worlds ----------

## In the table's own space.
func to_model(at: Vector3) -> Vector3:
	return at * k + Vector3.UP * TOP

func to_world(at: Vector3) -> Vector3:
	return (at - Vector3.UP * TOP) / k

func over_table(local: Vector3, margin := 0.0) -> bool:
	return absf(local.x) <= size * 0.5 + margin and absf(local.z) <= size * 0.5 + margin

func _ready() -> void:
	k = size / maxf(world.x, world.y)
	_figs = {"calm": _glow(Color(0.42, 0.55, 0.72), 0.5), "hunts": _glow(HUNTS, 1.6), "yours": _glow(YOURS, 1.8), "rod": _glow(Color(0.5, 0.8, 1.0), 0.4)}
	_build_table()
	pointer = GiantPointer.new()
	pointer.name = "GiantPointer"
	add_child(pointer)
	pointer.top_level = true
	add_child(pointer.small)
	pointer.small.scale = Vector3.ONE * k

func _physics_process(delta: float) -> void:
	if _survey_in > 0: # once everything stands where it is going to
		_survey_in -= 1
		if _survey_in == 0:
			_survey()
	_idle += delta
	if lost > 0.0:
		lost -= delta
		if lost <= 0.0:
			lost = 0.0
			confidence = 1.0
			_show_loss()
			AudioBus.play_synth_at("model_back", global_position + Vector3.UP, 0.0)
	elif _idle > 3.0:
		confidence = minf(1.0, confidence + REGAINS * delta)
	_look -= delta
	if _look <= 0.0:
		_look = 0.2
		_count_heads()
	_move_pieces()
	_catch()
	_fall(delta)
	for p in GameState.players():
		_lean(p, delta)
	_point(delta)
	_say()

# ---------- pieces ----------

func _count_heads() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and not pieces.has(e) and (e as EnemyBase).state != EnemyBase.State.DEAD:
			var p := Piece.new()
			p.robot = e
			p.model = self
			add_child(p)
			pieces[e] = p
	for p in GameState.players():
		if not _players.has(p):
			var fig := put("person", _figs["yours"])
			fig.scale = Vector3.ONE * k * TALLER
			add_child(fig)
			_players[p] = fig

func _move_pieces() -> void:
	if lost > 0.0:
		return # it no longer knows where anybody is
	for e in pieces.keys():
		var p: Piece = pieces[e]
		if not is_instance_valid(e) or (e as EnemyBase).state == EnemyBase.State.DEAD:
			p.fall_over()
			pieces.erase(e)
			continue
		p.follow()
	for w in _players.keys():
		var fig: Node3D = _players[w]
		if not is_instance_valid(w):
			fig.queue_free()
			_players.erase(w)
			continue
		fig.position = to_model((w as Node3D).global_position)
		fig.rotation.y = (w as Node3D).global_rotation.y

## A piece was hit: so is its robot.
func struck(p: Piece, amount: float, source: Node, gun: WeaponData, style: int) -> void:
	if lost > 0.0 or not is_instance_valid(p.robot) or p.robot.state == EnemyBase.State.DEAD:
		return
	var e := p.robot
	if e.hp.invulnerable: # still on its way in
		p.jolt()
		return
	var dealt := minf(amount * SHOT, maxf(1.0, confidence * BELIEVES))
	p.jolt()
	_streak(source, e.global_position + Vector3.UP * 0.9)
	AudioBus.play_synth_at("model_hit", global_position + Vector3.UP, -2.0)
	_spend(dealt / BELIEVES)
	e.hp.hit_weapon = gun
	e.hp.kill_fx = style
	e.hp.apply_damage(dealt, source, false, e.global_position + Vector3.UP * 30.0) # over any shield
	if is_instance_valid(e):
		e.hp.hit_weapon = null
		e.hp.kill_fx = 0
		if not e.hp.is_alive():
			_killed()

func _killed() -> void:
	kills += 1
	GameState.model_kill.emit(kills)

func _spend(share: float) -> void:
	_idle = 0.0
	confidence = maxf(0.0, confidence - share)
	if confidence <= 0.001:
		lost = RESYNC
		_show_loss()
		AudioBus.play_synth_at("model_lost", global_position + Vector3.UP, 2.0)

## A round as thick as a pipe, from over the horizon.
func _streak(source: Node, to: Vector3) -> void:
	var from := to + Vector3(20, 60, 0)
	if giants.has(source) and is_instance_valid(giants[source]):
		from = (giants[source] as Node3D).to_global(Vector3(0.24, 1.25, -0.7))
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.4, 0.4, 1.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.9, 0.6, 0.9)
	bm.material = m
	mi.mesh = bm
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_transform = Transform3D(Basis.looking_at(to - from, Vector3.UP) * Basis.from_scale(Vector3(1, 1, from.distance_to(to))), (from + to) * 0.5)
	var tw := mi.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, 0.16)
	tw.tween_callback(mi.queue_free)
	thump(self, to - Vector3.UP * 0.8, 2.2, Color(1.0, 0.85, 0.5))

# ---------- grenades ----------

## What is thrown onto the board.
func _catch() -> void:
	if lost > 0.0 or confidence < 0.2:
		return # then it is a grenade on a table
	for g in get_tree().get_nodes_in_group("grenade"):
		if not (g is RigidBody3D) or g.get("hostile") == true or g.has_meta("giant"):
			continue
		var at := to_local((g as Node3D).global_position)
		if over_table(at) and at.y > TOP - 0.1 and at.y < TOP + 0.5:
			_enlarge(g)

func _enlarge(g: RigidBody3D) -> void:
	var at := to_world(to_local(g.global_position))
	at.y = 0.0
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 40.0, at + Vector3.DOWN * 4.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		at = hit["position"]
	g.remove_from_group("grenade")
	g.freeze = true
	g.set_physics_process(false)
	var big := (load(g.scene_file_path) as PackedScene).instantiate() as RigidBody3D
	big.set_meta("giant", true)
	big.freeze = true
	big.collision_layer = 0
	big.collision_mask = 0
	get_parent().add_child(big)
	big.set_physics_process(false)
	for c in big.get_children():
		if c is Light3D:
			(c as Light3D).visible = false
		elif c is Node3D and not c is CollisionShape3D:
			(c as Node3D).position /= k
			(c as Node3D).scale /= k
	big.global_position = at + Vector3.UP * FALLS_FROM
	var by: Node = g.get("_shooter")
	falling.append({"big": big, "mini": g, "at": at, "t": 0.0, "landed": false, "by": by})
	_spend(minf(confidence, BOMB))
	AudioBus.play_synth_at("bomb_fall", at + Vector3.UP * 12.0, 8.0)
	GameState.model_bomb.emit()

func _fall(delta: float) -> void:
	for f: Dictionary in falling.duplicate():
		var at: Vector3 = f["at"]
		if not is_instance_valid(f["big"]):
			# It has gone off, by its own rules and with its own effect. This is the size of it.
			for i in 6:
				var fx := EXPLOSION.instantiate() as Node3D
				get_parent().add_child(fx)
				fx.global_position = at + Vector3(cos(i * TAU / 6.0), 0.12, sin(i * TAU / 6.0)) * 5.0
			thump(get_parent(), at, 13.0, Color(1.0, 0.7, 0.35))
			for p in GameState.players():
				if p.has_method("shake"):
					p.shake(1.0)
			if is_instance_valid(f["mini"]):
				(f["mini"] as Node).queue_free()
			falling.erase(f)
			continue
		if f["landed"]:
			continue
		f["t"] += delta
		var u := minf(1.0, float(f["t"]) / FALL)
		var big := f["big"] as RigidBody3D
		big.global_position = at + Vector3.UP * (2.0 + FALLS_FROM * (1.0 - u * u))
		big.rotation = Vector3(u * 2.0, u * 5.0, u * 1.2)
		if u < 1.0:
			continue
		f["landed"] = true
		var by: Node = f["by"] if is_instance_valid(f["by"]) else null
		for e in _robots_near(at, 3.4):
			e.hp.apply_damage(FLATTENS, by, false, at + Vector3.UP * 20.0)
			if is_instance_valid(e) and not e.hp.is_alive():
				_killed()
		for p in GameState.living_players(): # and whoever dropped it on the table's own place in it
			var d := p.global_position - at
			if absf(d.y) < 3.0 and Vector2(d.x, d.z).length() <= 4.5:
				(p.get_node("Damageable") as Damageable).apply_damage(FLATTENS_YOU, by, false, at)
		thump(get_parent(), at, 7.0, Color(1.0, 0.8, 0.5))
		AudioBus.play_synth_at("giant_step", at, 8.0, 0.8)
		if "burst_radius" in big:
			big.set("burst_radius", 22.0 if big is GrenadeEMP else 14.0)
		if "pull_radius" in big:
			big.set("pull_radius", 18.0)
		if "hit_mask" in big: # a frag: robots only, or the walls in reach fill up the 24 it looks at
			big.set("hit_mask", 4)
			big.set("splash_radius", 13.0)
			big.set("splash_damage", maxf(240.0, float(big.get("splash_damage"))))
		elif "splash_radius" in big:
			big.set("splash_radius", 8.0)
			big.set("splash_damage", maxf(200.0, float(big.get("splash_damage"))))
		big.set("fuse", 0.7)
		big.call("throw_grenade", Vector3.ZERO, by)
		big.set_physics_process(true)

func _robots_near(at: Vector3, r: float) -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and (e as EnemyBase).state != EnemyBase.State.DEAD:
			var d := (e as EnemyBase).global_position - at
			if absf(d.y) < 4.0 and Vector2(d.x, d.z).length() <= r:
				out.append(e)
	return out

# ---------- you, over the horizon ----------

func _lean(p: Node3D, delta: float) -> void:
	var at := to_local(p.global_position)
	var near := over_table(at, LEANS) and at.y < 6.0
	if near and not _told:
		_told = true
		GameState.teach_once("world_model", "The OVERSEER trusts its world model more than the world: what happens in it, happens. Shoot a piece, or drop a grenade [G] on the board.")
	var big: Node3D = giants.get(p)
	if big == null:
		if not near:
			return
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/giant_you.gdshader")
		m.set_shader_parameter("col", YOURS)
		m.set_shader_parameter("alpha", 0.0)
		big = put("person", m)
		big.top_level = true
		add_child(big)
		big.scale = Vector3.ONE / k
		big.set_meta("mat", m)
		big.set_meta("a", 0.0)
		giants[p] = big
	var a := move_toward(float(big.get_meta("a")), 1.0 if near and lost <= 0.0 else 0.0, delta * 1.5)
	big.set_meta("a", a)
	(big.get_meta("mat") as ShaderMaterial).set_shader_parameter("alpha", a)
	big.visible = a > 0.01
	var foot := to_world(Vector3(at.x, maxf(at.y, TOP), at.z))
	big.global_position = foot
	big.global_rotation = Vector3(0, p.global_rotation.y, 0)
	_walk_on(p, at, foot, delta)

## On the board: every step is one in the level.
func _walk_on(p: Node3D, at: Vector3, foot: Vector3, delta: float) -> void:
	_step[p] = maxf(0.0, float(_step.get(p, 0.0)) - delta)
	var body := p as CharacterBody3D
	if lost > 0.0 or not over_table(at) or at.y < TOP - 0.25 or at.y > TOP + 0.3 or body == null or not body.is_on_floor():
		return
	if _step[p] > 0.0 or (body.velocity.length() < 1.0 and _step.has("landed%d" % p.get_instance_id())):
		return
	_step["landed%d" % p.get_instance_id()] = true
	_step[p] = STEP_EVERY
	foot.y = 0.0
	AudioBus.play_synth_at("giant_step", foot, 6.0)
	thump(get_parent(), foot, STEP_REACH * 1.6, YOURS)
	for e in _robots_near(foot, STEP_REACH):
		e.hp.apply_damage(STEP, p, false, foot + Vector3.UP * 20.0)
		if is_instance_valid(e) and not e.hp.is_alive():
			_killed()
	for q in GameState.living_players():
		var d := q.global_position - foot
		if q.has_method("shake"):
			q.shake(0.35)
		if Vector2(d.x, d.z).length() < STEP_REACH and GameState.players().size() == 1:
			q.notify_pickup(tr("YOU ARE STANDING ON YOURSELF"))
	_spend(minf(confidence, STEP_COSTS))

# ---------- the OVERSEER's hand on it ----------

func _boss() -> EnemyBase:
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyOverseer and (e as EnemyBase).state != EnemyBase.State.DEAD and not (e as EnemyOverseer)._arriving:
			return e
	return null

func _point(delta: float) -> void:
	var boss := _boss()
	pointer.boss = boss
	if boss == null or boss.base_owns_tick(): # gone, or somebody has cut it off (EMP)
		if pointer.busy():
			pointer.leave()
		pointer.rest = maxf(pointer.rest, 5.0)
		pointer.small.visible = false
		return
	pointer.tick(delta)
	if pointer.busy():
		pointer.small.visible = true
		pointer.small.position = to_model(pointer.global_position)
		pointer.small.rotation = pointer.rotation
		return
	pointer.small.visible = false
	if pointer.rest > 0.0:
		return
	var ps := GameState.living_players()
	if ps.is_empty():
		return
	var who: Node3D = ps.pick_random()
	pointer.come(who, clampi(boss.boss_phase(), 1, 3))
	pointer.rest = CLICK_AT_TABLE if over_table(to_local(who.global_position), LEANS) else CLICK_EVERY
	if not has_meta("announced"):
		set_meta("announced", true)
		GameState.skirmish_event.emit("THE OVERSEER HAS A MOUSE", "It clicks on what it sees in its model. Do not stand under the hand.")

# ---------- looks ----------

func _say() -> void:
	var text := tr("DIVERGED FROM REALITY. RESYNC %d") % ceili(lost) if lost > 0.0 else tr("WORLD MODEL  1:%d    CONFIDENCE %d%%") % [roundi(1.0 / k), roundi(confidence * 100.0)]
	for l in _labels:
		if l.text != text:
			l.text = text
			l.modulate = HUNTS if lost > 0.0 else BLUE.lerp(Color(1.0, 0.75, 0.3), 1.0 - confidence)

func _show_loss() -> void:
	for m in _mats:
		m.set_shader_parameter("lost", 1.0 if lost > 0.0 else 0.0)

func _glow(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.roughness = 0.5
	return m

func _card(grid := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/world_model.gdshader")
	m.set_shader_parameter("grid", grid)
	m.set_shader_parameter("height", global_position.y + TOP)
	_mats.append(m)
	return m

func _build_table() -> void:
	_solid = StaticBody3D.new()
	_solid.collision_layer = 1
	_solid.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(size + 0.3, TOP, size + 0.3)
	cs.shape = b
	cs.position.y = TOP * 0.5
	_solid.add_child(cs)
	add_child(_solid)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.13, 0.15, 0.19)
	steel.metallic = 0.7
	steel.roughness = 0.4
	_slab(Vector3(size * 0.72, TOP - 0.14, size * 0.72), Vector3(0, (TOP - 0.14) * 0.5, 0), steel)
	_slab(Vector3(size + 0.3, 0.14, size + 0.3), Vector3(0, TOP - 0.075, 0), steel)
	_slab(Vector3(size, 0.02, size), Vector3(0, TOP - 0.004, 0), _card(size / 11.0))
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = BLUE
	for s: float in [-1.0, 1.0]:
		_slab(Vector3(size + 0.04, 0.03, 0.03), Vector3(0, TOP + 0.01, s * size * 0.5), lit)
		_slab(Vector3(0.03, 0.03, size + 0.04), Vector3(s * size * 0.5, TOP + 0.01, 0), lit)
	for i in 4:
		var l := Label3D.new()
		l.font_size = 96
		l.pixel_size = 0.0016
		l.outline_size = 0
		l.modulate = BLUE
		l.rotation = Vector3(0, i * PI * 0.5, 0)
		l.position = Basis(Vector3.UP, i * PI * 0.5) * Vector3(0, TOP - 0.075, size * 0.5 + 0.156)
		add_child(l)
		_labels.append(l)

func _slab(s: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.material = m
	mi.mesh = bm # a unit box: the card's shader reads its size off the scale
	mi.scale = s
	mi.position = at
	add_child(mi)
	return mi

## The level as it was built: every solid thing in it, to scale.
func _survey() -> void:
	var card := _card()
	var rim := maxf(world.x, world.y)
	for cs: CollisionShape3D in (level if level else get_parent()).find_children("*", "CollisionShape3D", true, false):
		var body := cs.get_parent() as StaticBody3D
		if body == null or body.collision_layer & 1 == 0 or cs.shape == null or is_ancestor_of(body):
			continue
		var at := cs.global_transform
		var s := Vector3.ZERO
		var round := false
		if cs.shape is BoxShape3D:
			s = (cs.shape as BoxShape3D).size
		elif cs.shape is CylinderShape3D:
			var c := cs.shape as CylinderShape3D
			s = Vector3(c.radius * 2.0, c.height, c.radius * 2.0)
			round = true
		elif cs.shape is ConvexPolygonShape3D or cs.shape is ConcavePolygonShape3D:
			for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
				if mi.mesh == null or mi.mesh.get_aabb().size.length() > 60.0:
					continue
				var copy := MeshInstance3D.new()
				copy.mesh = mi.mesh
				copy.material_override = card
				copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(copy)
				copy.transform = Transform3D(Basis.from_scale(Vector3.ONE * k) * mi.global_transform.basis, to_model(mi.global_position))
				break
			continue
		else:
			continue
		if maxf(s.x, s.z) > rim * 0.8 or s.length() < 0.7:
			continue # the floor and the outer walls, which are the table; and crumbs
		var t := Transform3D(Basis.from_scale(Vector3.ONE * k) * at.basis * Basis.from_scale(s), to_model(at.origin))
		if round:
			drums.append(t)
		else:
			boxes.append(t)
	var drum := CylinderMesh.new()
	drum.top_radius = 0.5
	drum.bottom_radius = 0.5
	drum.height = 1.0
	drum.radial_segments = 20
	drum.rings = 1
	for one: Array in [[BoxMesh.new(), boxes], [drum, drums]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = one[0]
		mm.instance_count = (one[1] as Array).size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, one[1][i])
		var mi := MultiMeshInstance3D.new()
		mi.name = "Blocks" if one[0] is BoxMesh else "Drums"
		mi.multimesh = mm
		mi.material_override = card
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

## The figures, each one mesh, on its own feet and looking down -Z. "person" is 1.8 m tall and is
## also 40 m of you.
static func figure(kind: String) -> ArrayMesh:
	if _mesh.has(kind):
		return _mesh[kind]
	var limb := CapsuleMesh.new()
	limb.radius = 0.09
	limb.height = 0.86
	limb.radial_segments = 10
	limb.rings = 3
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 16
	ball.rings = 8
	var box := BoxMesh.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.5
	disc.bottom_radius = 0.55
	disc.height = 0.08
	disc.radial_segments = 18
	disc.rings = 1
	var parts: Array = [] # [mesh, at, scale, turn]
	match kind:
		"person":
			parts = [
				[ball, Vector3(0, 1.24, 0), Vector3(0.42, 0.66, 0.3), Vector3.ZERO],
				[ball, Vector3(0, 0.96, 0), Vector3(0.36, 0.3, 0.27), Vector3.ZERO],
				[limb, Vector3(0, 1.43, 0), Vector3(0.8, 0.56, 0.8), Vector3(0, 0, PI * 0.5)], # shoulders
				[ball, Vector3(0, 1.69, -0.01), Vector3(0.23, 0.28, 0.26), Vector3.ZERO],
				[limb, Vector3(0, 1.53, 0), Vector3(0.55, 0.2, 0.55), Vector3.ZERO],
				[limb, Vector3(-0.115, 0.7, -0.03), Vector3(1.0, 0.6, 1.0), Vector3(0.1, 0, 0)],
				[limb, Vector3(0.125, 0.7, 0.03), Vector3(1.0, 0.6, 1.0), Vector3(-0.1, 0, 0)],
				[limb, Vector3(-0.115, 0.25, -0.03), Vector3(0.75, 0.6, 0.75), Vector3(-0.08, 0, 0)],
				[limb, Vector3(0.125, 0.25, 0.06), Vector3(0.75, 0.6, 0.75), Vector3(-0.08, 0, 0)],
				[limb, Vector3(-0.115, 0.05, -0.09), Vector3(0.65, 0.3, 0.6), Vector3(PI * 0.5, 0, 0)],
				[limb, Vector3(0.125, 0.05, 0.03), Vector3(0.65, 0.3, 0.6), Vector3(PI * 0.5, 0, 0)],
				[limb, Vector3(0.23, 1.32, -0.05), Vector3(0.68, 0.38, 0.68), Vector3(-0.35, 0, 0.1)], # the elbow at the ribs
				[limb, Vector3(0.18, 1.23, -0.25), Vector3(0.55, 0.4, 0.55), Vector3(-1.45, 0, -0.3)],
				[limb, Vector3(-0.2, 1.33, -0.14), Vector3(0.68, 0.38, 0.68), Vector3(-0.95, 0, -0.2)],
				[limb, Vector3(-0.07, 1.27, -0.41), Vector3(0.55, 0.42, 0.55), Vector3(-1.4, 0, 0.55)],
				[box, Vector3(0.1, 1.29, -0.5), Vector3(0.06, 0.11, 0.62), Vector3.ZERO], # the gun
				[box, Vector3(0.1, 1.2, -0.3), Vector3(0.045, 0.16, 0.07), Vector3(0.3, 0, 0)],
				[box, Vector3(0.1, 1.29, -0.88), Vector3(0.03, 0.03, 0.2), Vector3.ZERO],
			]
		"beast":
			parts = [
				[ball, Vector3(0, 0.98, 0), Vector3(0.6, 0.5, 1.15), Vector3.ZERO],
				[ball, Vector3(0, 1.22, -0.72), Vector3(0.4, 0.36, 0.5), Vector3.ZERO],
			]
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				parts.append([limb, Vector3(c.x * 0.36, 0.42, c.y * 0.42), Vector3(1.1, 0.95, 1.1), Vector3(0, 0, c.x * 0.3)])
		"flyer":
			parts = [
				[ball, Vector3.ZERO, Vector3(1.0, 0.6, 1.1), Vector3.ZERO],
				[box, Vector3.ZERO, Vector3(2.1, 0.08, 0.3), Vector3.ZERO],
				[ball, Vector3(-1.05, 0, 0), Vector3(0.4, 0.24, 0.6), Vector3.ZERO],
				[ball, Vector3(1.05, 0, 0), Vector3(0.4, 0.24, 0.6), Vector3.ZERO],
				[box, Vector3(0, -0.12, -0.6), Vector3(0.12, 0.12, 0.5), Vector3.ZERO],
			]
		"foot": # what a piece stands on when it does not fly
			parts = [[disc, Vector3(0, 0.04, 0), Vector3(1.1, 1.0, 1.1), Vector3.ZERO]]
		"rod": # and when it does
			var c := CylinderMesh.new()
			c.top_radius = 0.004
			c.bottom_radius = 0.004
			c.height = 1.0
			c.radial_segments = 6
			c.rings = 1
			parts = [[c, Vector3.ZERO, Vector3.ONE, Vector3.ZERO]]
	var st := SurfaceTool.new()
	for p: Array in parts:
		st.append_from(p[0], 0, Transform3D(Basis.from_euler(p[3]) * Basis.from_scale(p[2]), p[1]))
	_mesh[kind] = st.commit()
	return _mesh[kind]

static func put(kind: String, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = figure(kind)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## A ring that runs out over the floor, for anything heavy that has just landed.
static func thump(on: Node, at: Vector3, r: float, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.86
	tm.outer_radius = 1.0
	tm.rings = 40
	tm.ring_segments = 5
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(c, 0.8)
	tm.material = m
	mi.mesh = tm
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	on.add_child(mi)
	mi.global_position = at + Vector3.UP * 0.15
	mi.scale = Vector3(0.6, 0.4, 0.6)
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3(r, 0.6, r), 0.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.42)
	tw.chain().tween_callback(mi.queue_free)

## A robot as the OVERSEER sees it. It stands where its robot stands, red while that one hunts.
class Piece:
	extends StaticBody3D
	const WALKS_ON_FOUR := ["dog", "spider", "skitter", "ravager", "hunter"]
	var robot: EnemyBase
	var model: WorldModel
	var hp: Damageable
	var tall := 2.0 ## m, its robot
	var flies := false
	var _fig: MeshInstance3D
	var _rod: MeshInstance3D
	var _foot: MeshInstance3D
	var _look := "calm"

	func _ready() -> void:
		add_to_group("shot_panel")
		collision_layer = 4
		collision_mask = 0
		flies = "hover_height" in robot or "fly_height" in robot
		for cs: CollisionShape3D in robot.find_children("*", "CollisionShape3D", false, false):
			if cs.shape is CapsuleShape3D:
				tall = clampf((cs.shape as CapsuleShape3D).height, 1.0, 6.0)
			elif cs.shape is SphereShape3D:
				tall = clampf((cs.shape as SphereShape3D).radius * 2.0, 1.0, 6.0)
		var s := model.k * WorldModel.TALLER
		var ball := CollisionShape3D.new()
		var sp := SphereShape3D.new()
		sp.radius = maxf(0.095, tall * s * 0.55)
		ball.shape = sp
		ball.position.y = 0.0 if flies else tall * s * 0.5
		add_child(ball)
		hp = Damageable.new()
		hp.name = "Damageable"
		add_child(hp)
		var kind := "flyer" if flies else ("beast" if robot.codex_key() in WALKS_ON_FOUR else "person")
		_fig = WorldModel.put(kind, model._figs["calm"])
		_fig.scale = Vector3.ONE * s * tall / 1.8
		add_child(_fig)
		if flies:
			_rod = WorldModel.put("rod", model._figs["rod"])
			add_child(_rod)
		else:
			_foot = WorldModel.put("foot", model._figs["calm"])
			_foot.scale = _fig.scale
			add_child(_foot)
		follow()

	func follow() -> void:
		var at := robot.global_position
		if flies and "fly_height" in robot:
			at.y = maxf(at.y, float(robot.get("fly_height"))) # its body hangs that far over its feet
		position = model.to_model(at)
		_fig.rotation.y = robot.global_rotation.y
		if _rod:
			var h := maxf(0.01, position.y - WorldModel.TOP)
			_rod.position.y = -h * 0.5
			_rod.scale.y = h
		var look := "yours" if robot.hijacked else ("hunts" if robot.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK] else "calm")
		if look != _look:
			_look = look
			_fig.material_override = model._figs[look]
			if _foot:
				_foot.material_override = model._figs[look]

	func jolt() -> void:
		var tw := create_tween()
		tw.tween_property(_fig, "rotation:x", 0.5, 0.04)
		tw.tween_property(_fig, "rotation:x", 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func fall_over() -> void:
		collision_layer = 0
		var tw := create_tween()
		tw.tween_property(_fig, "rotation:x", -PI * 0.5, 0.25).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.tween_interval(1.2)
		tw.tween_property(_fig, "scale", Vector3.ONE * 0.001, 0.3)
		tw.tween_callback(queue_free)

	func modify_incoming_damage(amount: float, source: Variant, _origin: Variant = null) -> float:
		model.struck(self, amount, source if is_instance_valid(source) else null, hp.hit_weapon, hp.kill_fx)
		return 0.0
