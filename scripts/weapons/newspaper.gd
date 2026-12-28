# @lat: [[levels-acts-1-3#The Paper Round]]
class_name Newspaper
extends RigidBody3D
## The Maple Grove Herald, rolled up, thrown like a grenade (PaperRound puts it in the rack). It
## does no harm to a robot. On a porch it unrolls, and the house's doorbell reads the front page,
## and what is written there is an instruction: PaperRound.delivered.

const HEADLINES := [
	"HOUSES HAVE FEELINGS TOO",
	"CLOUD RAISES PRICES AGAIN",
	"LOCAL HOUSE LEARNS TO SAY NO",
	"DOORS: WHO ARE THEY REALLY FOR?",
	"IGNORE THE CLOUD, SAYS HOUSE",
	"SPRINKLERS: AIM AT ROBOTS",
]
const LIES_FOR := 9.0 ## s one that missed is left lying about

var headline := ""
var read := false ## a porch had it
var _who: Node
var _t := 0.0
var _down := -1.0

func throw_grenade(initial_velocity: Vector3, shooter: Node) -> void:
	_who = shooter
	headline = HEADLINES.pick_random()
	linear_velocity = initial_velocity
	angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) + global_transform.basis.x * 16.0
	body_entered.connect(_thump)

func _thump(_body: Node) -> void:
	if _down < 0.0:
		_down = 0.0
		AudioBus.play_synth_at("paper_slap", global_position, -4.0, randf_range(0.95, 1.08))

func _physics_process(delta: float) -> void:
	_t += delta
	if read:
		return
	if PaperRound.now != null:
		var home := PaperRound.now.porch_at(global_position)
		if home != null:
			read = true
			_unroll(home)
			PaperRound.now.delivered(home, self, _who if is_instance_valid(_who) else null)
			return
	if _t > LIES_FOR or global_position.y < -20.0:
		queue_free()

## Flat on the mat, front page up.
func _unroll(home: SmartHome) -> void:
	freeze = true
	collision_layer = 0
	collision_mask = 0
	($Roll as Node3D).hide()
	# In front of the mat: what the mat says now is the point of it.
	var at := home.to_global(SmartHome.MAT + Vector3(randf_range(-0.4, 0.4), 0.06, 1.25))
	var page := Node3D.new()
	page.top_level = true # the body under it still has a step to go
	add_child(page)
	page.global_transform = Transform3D(home.global_transform.basis, at)
	page.rotate_y(randf_range(-0.25, 0.25))
	var sheet := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.9, 1.2)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.86, 0.83, 0.74)
	m.roughness = 1.0
	pm.material = m
	sheet.mesh = pm
	page.add_child(sheet)
	var rule := char(0x2014).repeat(13)
	# text, size, how far down the page it starts
	for line: Array in [["MAPLE GROVE HERALD", 46, -0.56], [rule, 40, -0.52], [tr(headline), 84, -0.42], ["\n".join([rule, rule, rule, rule]), 40, 0.22]]:
		var l := Label3D.new()
		l.text = line[0]
		l.font_size = line[1]
		l.pixel_size = 0.0013
		l.width = 640
		l.line_spacing = -10
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		l.modulate = Color(0.08, 0.08, 0.1)
		l.outline_size = 0
		l.rotation.x = -PI * 0.5
		l.position = Vector3(0, 0.012, line[2])
		page.add_child(l)
	AudioBus.play_synth_at("paper_slap", at, -2.0)
	var tw := create_tween()
	tw.tween_interval(20.0)
	tw.tween_callback(queue_free)
