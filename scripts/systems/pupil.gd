class_name Pupil
# @lat: [[level-system#The Training Loop]]
extends StaticBody3D
## A training robot that does what you did: it plays a LifeTape back tick by tick,
## walks where you walked, looks where you looked and fires when you fired.
##
## In a classroom (`live` false) it is on your side. Robots take it for a person
## (group "player_phantom", the players' layer), so it draws fire, and its rounds hit
## robots and targets but never you. It has learned to aim: a round that passes
## within AIM_HELP of a robot finds it, since the robot is never quite where it was.
## A round that was meant for a target on the wall goes to that target.
## In the exam (`live` true) it is on nobody's. Its rounds are for you, yours can
## break it, and half a second before each one the line it will take is drawn.
##
## At the end of its tape it stands where you stopped. EpochLoop drives it.

signal broke

const MODEL := preload("res://assets/models/robots/RobotExpressive.glb")
const TALL := 0.4               ## the rig is 4.6 m of robot
const HEALTH := 100.0
const LEAD := 30                ## ticks a round is drawn before it is fired
const LIVE_HIT := 9.0
const LIVE_GAP := 7             ## ticks between two live rounds
const LIVE_BLAST := 40.0        ## a grenade of the exam, at its middle
const AIM_HELP := deg_to_rad(8.0)
const ROBOT_FIRE := 0.35        ## a robot's round does this much of itself to a pupil
const TEACHER := Color(1.0, 0.72, 0.2)
const EXAM := Color(1.0, 0.2, 0.12)

var tape: LifeTape
var number := 1
var live := false
var broken := false
var tick := 0
var fired := 0
var hits := 0                   ## live rounds that found a player
var hp: Damageable
var _shot := 0
var _throw := 0
var _last_live := -99
var _body: Node3D
var _anim: AnimationPlayer
var _gun: Node3D
var _lines: MeshInstance3D
var _line_mesh: ImmediateMesh
var _cap: CollisionShape3D
var _speed := 0.0
var _done := false

func _ready() -> void:
	add_to_group("pupil")
	collision_mask = 0
	if live:
		collision_layer = 4 # the players do not collide with it; their rounds do
	else:
		add_to_group("player_phantom")
		collision_layer = 2
	_cap = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.8
	_cap.shape = cap
	_cap.position.y = 0.9
	add_child(_cap)
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = HEALTH
	add_child(hp)
	hp.died.connect(func(_s: Node) -> void: _break())
	_build()
	if tape and tape.ticks() > 0:
		_stand(0)

func color() -> Color:
	return EXAM if live else TEACHER

func _build() -> void:
	_body = Node3D.new()
	add_child(_body)
	var m := MODEL.instantiate() as Node3D
	m.scale = Vector3.ONE * TALL
	m.rotation.y = PI # the rig faces +Z
	_body.add_child(m)
	_anim = m.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for n in m.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var was := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if was and was.resource_name == "Main":
				mi.set_surface_override_material(i, BoxSet.mat(color().lerp(Color(0.9, 0.9, 0.86), 0.35), 0.55))
	# A bib with its number, front and back, and something to point.
	for s: float in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = str(number)
		l.font_size = 96
		l.pixel_size = 0.0034
		l.outline_size = 18
		l.modulate = Color(0.08, 0.08, 0.1)
		l.outline_modulate = Color.WHITE
		l.position = Vector3(0, 0.86, -s * 0.3)
		l.rotation.y = 0.0 if s < 0.0 else PI
		_body.add_child(l)
	_gun = Node3D.new()
	_gun.position = Vector3(0.36, 1.05, -0.1)
	_body.add_child(_gun)
	for part: Array in [[Vector3(0, 0, -0.26), Vector3(0.09, 0.13, 0.62), BoxSet.mat(BoxSet.DARK, 0.4, 0.5)],
			[Vector3(0, -0.12, 0.0), Vector3(0.07, 0.2, 0.1), BoxSet.mat(BoxSet.DARK, 0.6)],
			[Vector3(0, 0, -0.6), Vector3(0.06, 0.06, 0.08), BoxSet.mat(color(), 0.4, 0.0, 4.0)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[1]
		mi.mesh = bm
		mi.position = part[0]
		mi.material_override = part[2]
		_gun.add_child(mi)
	_line_mesh = ImmediateMesh.new()
	_lines = MeshInstance3D.new()
	_lines.mesh = _line_mesh
	_lines.top_level = true
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lines.extra_cull_margin = 100.0
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	lm.vertex_color_use_as_albedo = true
	_lines.material_override = lm
	add_child(_lines)

func _stand(i: int) -> void:
	var at := tape.feet[i]
	var before := global_position
	global_position = at
	var d := tape.aim[i]
	_body.rotation.y = atan2(-d.x, -d.z)
	_gun.rotation.x = asin(clampf(d.y, -1.0, 1.0))
	# The eye sits at 1.6 m on your feet and lower when you crouch.
	_body.scale.y = clampf(tape.tall[i] / 1.6, 0.5, 1.05)
	_cap.scale.y = clampf(tape.tall[i] / 1.6, 0.5, 1.0)
	_cap.position.y = 0.9 * _cap.scale.y
	var v := (at - before) * float(Engine.physics_ticks_per_second)
	_speed = lerpf(_speed, minf(Vector2(v.x, v.z).length(), 14.0), 0.2)

## One physics tick of the tape.
func step() -> void:
	if broken or _done or tape == null:
		return
	if tick < tape.ticks():
		_stand(tick)
	else:
		_speed = 0.0
	while _shot < tape.shots.size() and int(tape.shots[_shot]["tick"]) <= tick:
		_fire(tape.shots[_shot])
		_shot += 1
	while _throw < tape.throws.size() and int(tape.throws[_throw]["tick"]) <= tick:
		_toss(tape.throws[_throw])
		_throw += 1
	_draw_ahead()
	_play("Running" if _speed > 5.0 else ("Walking" if _speed > 0.6 else "Idle"))
	tick += 1

func _play(clip: String) -> void:
	if _anim and _anim.current_animation != clip and _anim.has_animation(clip):
		_anim.play(clip, 0.15)

# ---------- its rounds ----------

func _fire(s: Dictionary) -> void:
	var from: Vector3 = s["from"]
	var dir: Vector3 = s["dir"]
	var to := from + dir * float(s["reach"])
	var space := get_world_3d().direct_space_state
	fired += 1
	if live:
		if tick - _last_live < LIVE_GAP:
			return
		_last_live = tick
		var q := PhysicsRayQueryParameters3D.create(from, to, 3)
		q.hit_from_inside = true # standing where you stood is standing in it
		var h := space.intersect_ray(q)
		if not h.is_empty():
			to = h["position"] if (h["normal"] as Vector3) != Vector3.ZERO else from + dir * 0.4
			var who := h["collider"] as Node
			if who.is_in_group("player"):
				var d := who.get_node_or_null("Damageable") as Damageable
				if d:
					hits += 1
					d.apply_damage(LIVE_HIT, self, false, from)
	else:
		var h := HitShell.ray(space, PhysicsRayQueryParameters3D.create(from, to, 5, [get_rid()]))
		var n: Node = null if h.is_empty() else h["collider"] as Node
		while n and n.get_node_or_null("Damageable") == null:
			n = n.get_parent()
		var mark: EnemyBase = null if n else _robot_near(space, from, dir, float(s["reach"]))
		if mark:
			n = mark
			to = _middle(mark)
		elif not h.is_empty():
			to = h["position"]
		if n:
			(n.get_node("Damageable") as Damageable).apply_damage(float(s["dmg"]), self, false, from)
	var barrel := _gun.global_transform * Vector3(0, 0, -0.62)
	streak(get_parent(), barrel if barrel.distance_to(to) > 0.5 else from, to, color())
	AudioBus.play_synth_at("drone_shot", barrel, -9.0, 1.25)

func _middle(e: EnemyBase) -> Vector3:
	return e.global_position + Vector3.UP * 1.0

## The robot nearest the line, inside AIM_HELP of it and in the open.
func _robot_near(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, reach: float) -> EnemyBase:
	var best: EnemyBase = null
	var least := AIM_HELP
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or not is_instance_valid(e) or e.hp == null or not e.hp.is_alive():
			continue
		var to := _middle(e) - from
		if to.length() > reach or dir.angle_to(to) > least:
			continue
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, _middle(e), 1)).is_empty():
			continue
		least = dir.angle_to(to)
		best = e
	return best

func _toss(t: Dictionary) -> void:
	var g := (t["scene"] as PackedScene).instantiate()
	if live and "hit_mask" in g: # players are never in the blast of their own
		g.hit_mask |= 2
		g.splash_damage = LIVE_BLAST
		g.damage = 0.0
	get_tree().current_scene.add_child(g)
	(g as Node3D).global_position = t["at"]
	if g.has_method("throw_grenade"):
		g.throw_grenade(t["vel"], self)

## The rounds of the next half second, each brighter the nearer it is.
func _draw_ahead() -> void:
	_line_mesh.clear_surfaces()
	if not live:
		return
	var i := _shot
	var any := false
	while i < tape.shots.size() and int(tape.shots[i]["tick"]) <= tick + LEAD:
		var s := tape.shots[i]
		if not s.has("end"):
			var to: Vector3 = s["from"] + s["dir"] * float(s["reach"])
			var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(s["from"], to, 1))
			s["end"] = h["position"] if not h.is_empty() else to
		if not any:
			_line_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			any = true
		var near := 1.0 - float(int(s["tick"]) - tick) / float(LEAD)
		_ribbon(s["from"], s["end"], 0.02 + 0.03 * near, Color(color(), 0.15 + 0.65 * near * near))
		i += 1
	if any:
		_line_mesh.surface_end()

func _ribbon(a: Vector3, b: Vector3, half: float, c: Color) -> void:
	var d := (b - a).normalized()
	var side := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized() * half
	for w: Vector3 in [side, d.cross(side).normalized() * half]:
		for v: Vector3 in [a - w, a + w, b + w, a - w, b + w, b - w]:
			_line_mesh.surface_set_color(c)
			_line_mesh.surface_add_vertex(v)

## A round in the air for a tenth of a second.
static func streak(parent: Node, a: Vector3, b: Vector3, c: Color, thick: float = 0.05) -> void:
	if parent == null or a.distance_to(b) < 0.05:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(thick, thick, a.distance_to(b))
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var up := Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT
	mi.global_transform = Transform3D(Basis.looking_at(b - a, up), (a + b) * 0.5)
	var tw := mi.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, 0.12)
	tw.tween_callback(mi.queue_free)

# ---------- the end of it ----------

func modify_incoming_damage(amount: float, source: Variant, _origin: Variant = null) -> float:
	return amount * ROBOT_FIRE if source is EnemyBase else amount

func _break() -> void:
	broken = true
	remove_from_group("player_phantom")
	collision_layer = 0
	_line_mesh.clear_surfaces()
	_play("Death")
	AudioBus.play_synth_at("impact_metal", global_position, 0.0, 0.8)
	broke.emit()

## Class is over: it puts the gun away and waves you off.
func dismiss(i: int) -> void:
	_done = true
	remove_from_group("player_phantom")
	collision_layer = 0
	_line_mesh.clear_surfaces()
	if broken:
		return
	_gun.visible = false
	_play(["Wave", "ThumbsUp", "Dance", "Yes"][i % 4])

## The death screen's "Taken down by" name and its tip key.
func _kill_label() -> String:
	return "YOUR PUPIL"
