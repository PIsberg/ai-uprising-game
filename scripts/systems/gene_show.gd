# @lat: [[level-system#The Gene Pool]]
class_name GeneShow
extends Node3D
## The parents of the next wave of Last Stand (GenePool), put up over the supply point between
## two waves: three robots of light in a row, what each took from you, what it passes on and how
## many children it will have. One shot at one of them takes its kind out of the next wave.

signal culled(i: int)

const GAP := 5.6 ## m between two of them
const FOOT := 2.0 ## over a player's head
const TALL := 3.2
const WIDE := 4.4
const LINE := 0.42 ## m, a line of what is written over them
const RISE := 0.8 ## s before a shot counts: the last round of the wave is still in the air
const COLOR := Color(0.45, 0.85, 1.0)
const OUT := Color(1.0, 0.35, 0.25)

class Parent:
	extends StaticBody3D
	var hp: Damageable
	var stage: Node3D ## the robot's model, scaled to fit
	var mat: ShaderMaterial
	var title: Label3D
	var lines: Label3D
	var ring: MeshInstance3D
	var kids := 0
	var says := "" ## all but how many children

var pool: GenePool
var generation := 0
var row: Array[Parent] = []
var done := false ## one has been shot, or the wave is here
var _heading: Label3D
var _t := 0.0
var _set := 0 # frames until the models have found their size

func _ready() -> void:
	for i in pool.parents.size():
		_place(i)
	_heading = _text(Vector3(0, FOOT + TALL + 0.4 + LINE * 6.5, 0), 64, Color(1, 1, 1))
	_heading.text = tr("GENERATION %d") % generation
	if pool.hide >= 0:
		_heading.text += "\n" + tr("A hide against %s") % pool.hide_says()
		_heading.modulate = DamageMatrix.CLASS_COLORS[pool.hide].lerp(Color.WHITE, 0.25)
	_set = 4
	AudioBus.play_synth_at("gene_show", global_position + Vector3.UP * FOOT, 0.0)

func _place(i: int) -> void:
	var g := pool.parents[i].genome
	var p := Parent.new()
	p.name = "Parent%d" % i
	p.collision_layer = 0 # until it is up
	p.collision_mask = 0
	p.add_to_group("shot_panel")
	p.position = Vector3(((pool.parents.size() - 1) * 0.5 - i) * GAP, FOOT, 0) # the best on the player's left
	add_child(p)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.2, TALL + 0.2, 2.4)
	cs.shape = box
	cs.position.y = TALL * 0.5
	p.add_child(cs)
	p.hp = Damageable.new()
	p.hp.name = "Damageable"
	p.hp.max_health = 1.0
	p.add_child(p.hp)
	p.hp.died.connect(func(_src: Node) -> void: _shot(i))
	p.mat = ShaderMaterial.new()
	p.mat.shader = preload("res://shaders/gene_holo.gdshader")
	p.mat.set_shader_parameter("col", COLOR)
	p.mat.set_shader_parameter("gone", 1.0)
	p.mat.set_shader_parameter("foot", global_position.y + FOOT)
	p.mat.set_shader_parameter("tall", TALL + 0.2)
	p.stage = hologram(LevelBuilder.scene_at(g.path), p.mat)
	p.add_child(p.stage)
	p.ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.22
	tm.outer_radius = 1.3
	tm.rings = 32
	tm.ring_segments = 6
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = COLOR
	tm.material = rm
	p.ring.mesh = tm
	p.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.ring.position.y = -0.12
	p.add_child(p.ring)
	p.title = _text(Vector3.ZERO, 54, COLOR, p)
	p.title.text = g.title()
	p.lines = _text(Vector3(0, TALL + 0.4, 0), 31, Color(0.92, 0.96, 1.0), p)
	var life := pool.parents[i]
	p.says = (tr("TOOK %d OF YOUR HEALTH") % roundi(life.hurt)) if life.hurt >= 1.0 else (tr("LIVED %d SECONDS") % roundi(life.lived()))
	if g.marks() != "":
		p.says += "\n" + g.marks()
	if g.age >= 2:
		p.says += "\n" + tr("%d GENERATIONS OLD") % g.age
	row.append(p)

func _text(at: Vector3, size: int, tint: Color, on: Node3D = self) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = size * 2
	l.pixel_size = 0.005
	l.outline_size = 20
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM # it grows up, away from the robot
	l.modulate = tint
	l.position = at
	on.add_child(l)
	return l

## How many children each of those still in the pool will have.
func tell(wave: Array[GenePool.Genome]) -> void:
	var i := 0
	for p in row:
		if p.hp.current_health <= 0.0:
			continue
		p.kids = pool.children(i, wave)
		p.lines.text = p.says + "\n" + tr("%d IN THE NEXT WAVE") % p.kids
		p.title.position.y = p.lines.position.y + LINE * (p.lines.text.count("\n") + 1) + 0.12
		i += 1

func _process(delta: float) -> void:
	if _set > 0:
		_set -= 1
		for p in row:
			fit(p.stage, TALL, WIDE) # RobotModel finds a chassis' size over its first frames
	var before := _t
	_t += delta
	if _t < RISE + 0.1:
		for p in row:
			p.mat.set_shader_parameter("gone", 1.0 - smoothstep(0.1, RISE, _t))
	if before < RISE and _t >= RISE and not done:
		for p in row:
			p.collision_layer = 4 # what a player's shot looks for; nobody bumps into it

## The looks of a robot and nothing else, in `mat`: no brain, no health, no group.
static func hologram(scene: PackedScene, mat: Material) -> Node3D:
	var stage := Node3D.new()
	var robot := scene.instantiate()
	var model := robot.get_node_or_null("Model") as Node3D
	if model:
		robot.remove_child(model)
		model.owner = null
		stage.add_child(model)
		for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			m.material_override = mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for l: Light3D in model.find_children("*", "Light3D", true, false):
			l.visible = false
	robot.free()
	return stage

## Makes it `tall` and no wider than `wide`, its feet on its parent's origin.
static func fit(stage: Node3D, tall: float, wide: float) -> void:
	stage.transform = Transform3D.IDENTITY
	var box := (stage.get_parent() as Node3D).global_transform.affine_inverse() * RobotModel.world_box(stage)
	var k := minf(tall / maxf(box.size.y, 0.1), wide / maxf(maxf(box.size.x, box.size.z), 0.1))
	stage.scale = Vector3.ONE * k
	var mid := box.get_center()
	stage.position = Vector3(-mid.x, -box.position.y, -mid.z) * k

func _shot(i: int) -> void:
	if done:
		return
	done = true
	for p in row:
		p.set_deferred("collision_layer", 0) # one a generation
	var p := row[i]
	p.mat.set_shader_parameter("col", OUT)
	(p.ring.mesh as TorusMesh).material.albedo_color = OUT
	p.title.modulate = OUT
	p.title.text = tr("OUT OF THE POOL")
	p.lines.text = ""
	p.title.position.y = p.lines.position.y
	_melt(p, 0.7)
	AudioBus.play_synth_at("gene_cull", p.global_position + Vector3.UP, 2.0)
	culled.emit(i)

func _melt(p: Parent, time: float) -> void:
	var tw := p.create_tween()
	tw.tween_method(func(v: float) -> void: p.mat.set_shader_parameter("gone", v), 0.001, 1.0, time)
	tw.tween_callback(p.stage.hide)

## The wave is here: they go, and the row with them.
func close() -> void:
	done = true
	for p in row:
		p.collision_layer = 0
		if p.hp.current_health > 0.0:
			_melt(p, 0.6)
	var tw := create_tween()
	tw.tween_interval(0.7)
	tw.tween_callback(queue_free)
