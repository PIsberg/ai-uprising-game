extends RefCounted
## Comes down The Loss Landscape with the real keys. `how`:
##   tucks   holds crouch from the start and steers along LINE
##   walks   never does: down on foot, and out of each minimum by its saddle
##   stops   skis into the first minimum, stands there 3 s, tries the wall, then walks

const LINE: Array[Vector2] = [ # s, x: past the hill, through the rings
	Vector2(20, -6), Vector2(40, -17), Vector2(62, -15), Vector2(90, -8), Vector2(118, -10), Vector2(140, -4),
	Vector2(158, 6), Vector2(200, 6), Vector2(232, 10), Vector2(252, 12), Vector2(280, 6), Vector2(326, 0)]
const FEET: Array[Vector2] = [
	Vector2(20, -8), Vector2(54, -20), Vector2(84, 2), Vector2(100, 27), Vector2(154, 27), Vector2(170, 8), Vector2(206, 0),
	Vector2(230, -8), Vector2(236, -27), Vector2(290, -27), Vector2(304, -12), Vector2(326, 0)]

var p: CharacterBody3D
var how := "tucks"
var at := 0
var waited := 0.0
var off := 0.0             ## m beside LINE

func _init(player: CharacterBody3D, kind: String) -> void:
	p = player
	how = kind

func _key(a: String, down: bool) -> void:
	if down and not Input.is_action_pressed(a):
		Input.action_press(a)
	elif not down and Input.is_action_pressed(a):
		Input.action_release(a)

func let_go() -> void:
	for a in ["crouch", "move_forward", "move_left", "move_right", "move_back", "sprint", "jump"]:
		_key(a, false)

func tick(delta: float) -> void:
	var here := Vector2(LossSurface.s_of(p.global_position), p.global_position.x)
	var line := FEET if how == "walks" or (how == "stops" and waited > 9.0) else LINE
	at = 0
	while at < line.size() - 1 and line[at].x < here.x + (4.0 if line == FEET else 7.0):
		at += 1
	if line == FEET and absf(here.y) < 22.0 and here.x > 88.0 and here.x < 118.0:
		at = 3 # along the floor of the minimum to its saddle first
	if line == FEET and here.y > -22.0 and here.x > 224.0 and here.x < 254.0:
		at = 8
	var beside := off if line == LINE else 0.0
	var to := Vector3(line[at].y + beside - here.y, 0, here.x - line[at].x)
	if how == "stops" and here.x > 98.0 and here.x < 126.0 and waited < 9.0:
		waited += delta
		if waited < 3.0:
			let_go()
			return
		to = Vector3(0, 0, -1) # and then at the wall, running
	p.rotation.y = lerp_angle(p.rotation.y, atan2(-to.x, -to.z), minf(1.0, delta * 6.0))
	_key("move_forward", true)
	_key("crouch", line == LINE and not (how == "stops" and waited > 0.0))
	_key("sprint", line == FEET or waited > 0.0)
