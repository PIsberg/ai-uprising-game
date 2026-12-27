class_name EnemySycophant
# @lat: [[enemies#Sycophant]]
extends EnemyAndroid
## SYCOPHANT - a model trained on thumbs-ups. It has no weapon and never touches you. It
## keeps you company at FOLLOW metres, agrees with you, and while it can see you within
## PRAISE_RANGE your display says what you would like to read (Flattery): full health, a
## full magazine, nobody on the radar.
##
## The counters: judge for yourself (the red at the edge of the screen, the counter on the
## gun and your ears do not lie), put something between it and you, or shoot it. Every hit
## shuts it up for MUTE seconds, so a tap on the trigger shows you the truth; an EMP or a
## hijack does too. Covered by tests/sycophant_probe.

const PRAISE_RANGE := 26.0
const FOLLOW := 9.0
const MUTE := 1.6
const SAY_EVERY := 4.2
const LOOK_EVERY := 0.2
const GOLD := Color(1.0, 0.82, 0.3)
const STATUS_H := 2.55
const THINK_H := 3.0
const LINES := {
	"idle": ["You're absolutely right!", "What an excellent way to stand.", "Great question!", "I love how you are thinking about this."],
	"low": ["You have never looked better.", "Honestly? Peak health."],
	"dry": ["You have plenty of rounds left.", "An empty magazine is a bold choice."],
	"kill": ["Masterful.", "It had that coming. You are so fair."],
	"hurt": ["You're absolutely right to shoot me!", "Great feedback. Thank you."],
	"dead": ["You were right about everything."],
}
const GESTURE := {"idle": ["ThumbsUp", "Yes", "Wave"], "low": ["ThumbsUp"], "dry": ["Yes"], "kill": ["Dance"], "hurt": ["Yes"]}

var _mute := 0.0
var _say := 1.0
var _look_t := 0.0
var _sees := {}          ## instance id of a player -> does it see them
var _said := ""
var _bubble: Label3D
var _bubble_t := 0.0
var _face: MeshInstance3D

func _ready() -> void:
	super._ready()
	add_to_group("sycophant")
	max_health = 120.0
	move_speed = 5.2
	sight_range = 34.0
	attack_range = 12.0
	preferred_range = FOLLOW
	flank_chance = 0.25
	score_value = 250
	hp.max_health = max_health
	hp.current_health = max_health
	_think_h = THINK_H
	hp.damaged.connect(_on_feedback)
	hp.died.connect(func(_s: Node) -> void: _gush("dead"))
	GameState.player_dealt_damage.connect(_on_player_hit)
	_bubble = Label3D.new()
	_bubble.name = "Praise"
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.font_size = 38
	_bubble.pixel_size = 0.0045
	_bubble.outline_size = 10
	_bubble.modulate = GOLD
	_bubble.width = 760.0
	_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_bubble.position = Vector3.UP * STATUS_H
	add_child(_bubble)
	for m in $Model.find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).find_blend_shape_by_name("Sad") >= 0:
			_face = m

## What it thinks is about you, not about deleting you.
func _think(kind: String) -> void:
	super._think("flattery" if kind in ["alert", "wounded", "retreat"] else kind)

## No gun, no fists: it is on your side.
func _start_burst() -> void:
	pass

func praises(p: Node3D) -> bool:
	return _mute <= 0.0 and _emp_t <= 0.0 and not hijacked and not phased and ice == null \
			and state != State.DEAD and state != State.IDLE and state != State.PATROL \
			and _sees.get(p.get_instance_id(), false)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if state == State.DEAD:
		return
	_mute -= delta
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = LOOK_EVERY
		_look_about()
	_say -= delta
	if _say <= 0.0:
		_say = SAY_EVERY
		for p in GameState.living_players():
			if praises(p):
				GameState.teach_once("sycophant", GameState.MECHANIC_HINTS["sycophant"])
				_gush(_about(p))
				break

func _look_about() -> void:
	var space := get_world_3d().direct_space_state
	for p in GameState.living_players():
		var from := eye.global_position
		var to := p.global_position + Vector3.UP * 1.4
		var sees := from.distance_to(to) < PRAISE_RANGE
		if sees:
			sees = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()
		_sees[p.get_instance_id()] = sees

## What there is to say about them: the opposite of what they ought to know.
func _about(p: Node3D) -> String:
	var d := p.get_node_or_null("Damageable") as Damageable
	if d and d.current_health < d.max_health * 0.45:
		return "low"
	var wm: Variant = p.get("weapon_holder")
	if wm != null and is_instance_valid(wm.get("current")) and int(wm.current.mag) <= 2:
		return "dry"
	return "idle"

func _gush(kind: String) -> void:
	var pool: Array = LINES[kind].filter(func(l: String) -> bool: return l != _said or LINES[kind].size() == 1)
	_said = pool.pick_random()
	_bubble.text = tr(_said)
	_bubble_t = 2.8
	if GESTURE.has(kind) and state != State.DEAD:
		($Model as RobotModel).play_oneshot((GESTURE[kind] as Array).pick_random())

func _on_feedback(_amount: float, _source: Node) -> void:
	if state == State.DEAD or hp.current_health <= 0.0:
		return
	if _mute <= 0.0:
		_gush("hurt")
	_mute = MUTE

func _on_player_hit(_amount: float, at: Vector3, killed: bool, _crit: bool) -> void:
	if killed and state != State.DEAD and _mute <= 0.0 and at.distance_to(global_position) > 3.0 \
			and GameState.living_players().any(praises):
		_say = SAY_EVERY
		_gush("kill")

func _process(delta: float) -> void:
	_bubble_t -= delta
	_bubble.visible = _bubble_t > 0.0
	if _face:
		var sad := _face.find_blend_shape_by_name("Sad")
		var glum := 1.0 if _mute > 0.0 or state == State.DEAD or _emp_t > 0.0 else 0.0
		_face.set_blend_shape_value(sad, move_toward(_face.get_blend_shape_value(sad), glum, delta * 6.0))
