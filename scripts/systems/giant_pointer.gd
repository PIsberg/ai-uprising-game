# @lat: [[levels-acts-1-3#The World Model]]
class_name GiantPointer
extends Node3D
## The OVERSEER's mouse (WorldModel). It has a model of the level and a pointer to use it with, and
## what it clicks on in the model it clicks on in the level: an arrow the size of a house comes
## over the roofs and follows a player, turns into a hand, and the finger comes down where they
## stood when it did. Walk out from under it, or stand under something. While it is pressed down it
## can be shot, and that hurts the OVERSEER.

signal clicked(at: Vector3)

enum Is { AWAY, OVER, HAND, DOWN, PRESSED, UP }

const PIXEL := 0.95 ## m
const DEEP := 1.5
const OVER := 1.5 ## s it follows
const HAND := 0.75 ## s between the hand and the click: a walk out of it is 3.2 m
const DOWN := 0.14
const PRESSED := 1.7
const UP := 0.7
const SPEED := 11.0 ## m/s over the roofs
const HIGH := 7.0 ## m over what it is about to click on
const REACH := 3.2
const HURTS := 38.0
const CRUSHES := 160.0 ## a robot
const ROOF := 14.0 ## m over a head that it looks for something to land on
const LEAN := 0.95 ## rad the pointer leans away, so that whoever it is after sees an arrow and not a slab
const PRESS := 0.22 ## and the finger while it presses

## Drawn as they are on every desk: X the outline, o the white. The outline is red and not
## black, or the night sky takes it and the hand is an umbrella.
const ARROW := [
	"X...........", "XX..........", "XoX.........", "XooX........", "XoooX.......", "XooooX......",
	"XoooooX.....", "XooooooX....", "XoooooooX...", "XooooooooX..", "XoooooXXXXX.", "XooXooX.....",
	"XoX.XooX....", "XX..XooX....", "X....XooX...", ".....XooX...", "......XX....",
]
const FINGER := [
	".....XX..........", "....XooX.........", "....XooX.........", "....XooX.........", "....XooX.........",
	"....XooXXX.......", "....XooXooXXX....", "....XooXooXooXX..", "....XooXooXooXoX.", "XXX.XooXooXooXooX",
	"XooXXooooooooXooX", "XoooXoooooooooooX", ".XooXoooooooooooX", "..XoXoooooooooooX", "..XoooooooooooooX",
	"...XooooooooooooX", "...XoooooooooooX.", "....XooooooooooX.", "....XooooooooooX.", ".....XooooooooX..",
	".....XooooooooX..", ".....XXXXXXXXXX..",
]

var state := Is.AWAY
var rest := 10.0
var on: Node3D ## whom it is after
var at := Vector3.ZERO ## the floor under its tip
var clicks := 1 ## in this visit
var boss: EnemyBase
var small: Node3D ## the one over the model; WorldModel puts it there
var _t := 0.0
var _left := 0
var _tip := 0.0 # height of the tip over `at`
var _arrow: Array[MultiMeshInstance3D] = []
var _hand: Array[MultiMeshInstance3D] = []
var _body: PointerBody
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _white: StandardMaterial3D

func _kill_label() -> String:
	return "MOUSE POINTER"

func _ready() -> void:
	_white = StandardMaterial3D.new()
	_white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_white.vertex_color_use_as_albedo = true
	small = Node3D.new()
	for one: Array in [[ARROW, Vector2(0.5, 0.0), _arrow], [FINGER, Vector2(6.0, 0.0), _hand]]:
		var mm := _pixels(one[0], one[1])
		for big: bool in [true, false]:
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = _white
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visible = false
			(self if big else small).add_child(mi)
			(one[2] as Array[MultiMeshInstance3D]).append(mi)
	_body = PointerBody.new()
	_body.pointer = self
	add_child(_body)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = REACH - 0.14
	tm.outer_radius = REACH
	tm.rings = 48
	tm.ring_segments = 5
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.material = _ring_mat
	_ring.mesh = tm
	_ring.top_level = true
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)

## A picture of `rows` with its tip at the origin and the rest of it over that, one box a pixel.
static func _pixels(rows: Array, tip: Vector2) -> MultiMesh:
	var spots: Array = []
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if row[x] != ".":
				spots.append([Vector3((x - tip.x) * PIXEL, (y + 0.5 - tip.y) * PIXEL, 0.0), row[x] == "X"])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3(PIXEL, PIXEL, DEEP)
	mm.mesh = bm
	mm.instance_count = spots.size()
	for i in spots.size():
		# The outline stands a little proud, so that it is one from the side as well.
		var s := Vector3(1, 1, 1.12) if spots[i][1] else Vector3.ONE
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(s), spots[i][0]))
		mm.set_instance_color(i, Color(0.95, 0.16, 0.08) if spots[i][1] else Color(0.95, 0.96, 1.0))
	return mm

func busy() -> bool:
	return state != Is.AWAY

## `who` gets clicked on, `times` times.
func come(who: Node3D, times: int) -> void:
	on = who
	clicks = times
	_left = times
	at = _under(who.global_position)
	at += Vector3(18, 0, -10) # from the side, over the roofs
	_tip = HIGH + 5.0
	_to(Is.OVER)
	AudioBus.play_synth_at("pointer_move", who.global_position + Vector3.UP * 8.0, 2.0)

func leave() -> void:
	_to(Is.AWAY)

func _to(s: Is) -> void:
	state = s
	_t = 0.0
	for a in _arrow:
		a.visible = s == Is.OVER or s == Is.UP
	for h in _hand:
		h.visible = s == Is.HAND or s == Is.DOWN or s == Is.PRESSED
	_body.awake(s == Is.PRESSED)
	_ring.visible = s in [Is.OVER, Is.HAND, Is.DOWN]
	_ring_mat.albedo_color = Color(1.0, 0.85, 0.35) if s == Is.OVER else Color(1.0, 0.15, 0.1)

func tick(delta: float) -> void:
	_t += delta
	if state == Is.AWAY:
		rest = maxf(0.0, rest - delta)
		return
	match state:
		Is.OVER:
			if not is_instance_valid(on):
				leave()
				return
			var goal := _under(on.global_position)
			at = at.move_toward(goal, SPEED * delta * (2.5 if at.distance_to(goal) > 6.0 else 1.0))
			_tip = move_toward(_tip, HIGH, 9.0 * delta)
			if _t >= OVER and Vector2(at.x - goal.x, at.z - goal.z).length() < 1.2:
				at = _under(at)
				_to(Is.HAND)
				AudioBus.play_synth_at("pointer_hand", at + Vector3.UP * 3.0, 4.0)
		Is.HAND:
			_tip = HIGH + sin(minf(1.0, _t / HAND) * PI) * 1.2
			if _t >= HAND:
				_to(Is.DOWN)
		Is.DOWN:
			_tip = HIGH * (1.0 - minf(1.0, _t / DOWN))
			if _t >= DOWN:
				_click()
				_to(Is.PRESSED)
		Is.PRESSED:
			_tip = 0.0
			if _t >= (PRESSED if _left <= 1 else 0.45):
				_left -= 1
				_to(Is.UP)
		Is.UP:
			_tip = (HIGH if _left > 0 else 40.0) * smoothstep(0.0, UP, _t)
			if _t >= UP:
				if _left > 0 and is_instance_valid(on):
					_to(Is.OVER) # a double click, and he aims in between
					_t = OVER - 0.7
				else:
					leave()
					return
	_place()

func _place() -> void:
	global_position = at + Vector3.UP * _tip
	_ring.global_position = at + Vector3.UP * 0.12
	_ring.scale = Vector3.ONE * (1.0 if state != Is.OVER else 1.0 + 0.12 * sin(_t * 9.0))
	# It leans away from whoever it is after, whichever way they look.
	var way := Vector3.BACK
	if is_instance_valid(on):
		way = -on.global_transform.basis.z
		way.y = 0.0
	if way.length() > 0.1 and state in [Is.OVER, Is.HAND, Is.UP]:
		var yaw := atan2(-way.x, -way.z)
		rotation.y = lerp_angle(rotation.y, yaw, 0.12)
	var lean := PRESS if state in [Is.DOWN, Is.PRESSED] else LEAN
	rotation.x = lerp_angle(rotation.x, -lean, 0.3)

## Where a finger from above ends up over `p`: the floor, or whatever roof there is.
func _under(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * ROOF, p + Vector3.DOWN * 3.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else Vector3(p.x, 0.0, p.z)

func _click() -> void:
	AudioBus.play_synth_at("mouse_click", at + Vector3.UP, 8.0)
	for p in GameState.living_players():
		var d := p.global_position - at
		if absf(d.y) < 2.2 and Vector2(d.x, d.z).length() <= REACH:
			(p.get_node("Damageable") as Damageable).apply_damage(HURTS, self, false, at)
		if p.has_method("shake"):
			p.shake(clampf(1.4 - p.global_position.distance_to(at) / 40.0, 0.0, 1.0))
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and e != boss:
			var d: Vector3 = (e as EnemyBase).global_position - at
			if absf(d.y) < 2.2 and Vector2(d.x, d.z).length() <= REACH:
				(e as EnemyBase).hp.apply_damage(CRUSHES, null)
	WorldModel.thump(get_parent(), at, REACH * 2.2, Color(1.0, 1.0, 1.0))
	clicked.emit(at)

## Somebody shoots the hand while it is down.
func struck(amount: float, source: Node, gun: WeaponData) -> void:
	if not is_instance_valid(boss) or boss.state == EnemyBase.State.DEAD:
		return
	boss.hp.hit_weapon = gun
	boss.hp.apply_damage(amount, source, false, at)
	if is_instance_valid(boss):
		boss.hp.hit_weapon = null
	_white.albedo_color = Color(1.0, 0.45, 0.4)
	var tw := create_tween()
	tw.tween_property(_white, "albedo_color", Color.WHITE, 0.15)

## The hand while it is pressed down: solid to shots and nothing else.
class PointerBody:
	extends StaticBody3D
	var pointer: GiantPointer
	var hp: Damageable

	func _ready() -> void:
		add_to_group("shot_panel")
		collision_layer = 0
		collision_mask = 0
		for b: Array in [[Vector3(0, 4.5, 0), Vector3(3.6, 9.0, DEEP)], [Vector3(3.6, 13.0, 0), Vector3(12.0, 9.0, DEEP)]]:
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = b[1]
			cs.shape = box
			cs.position = b[0]
			add_child(cs)
		hp = Damageable.new()
		hp.name = "Damageable"
		add_child(hp)

	func awake(on: bool) -> void:
		collision_layer = 4 if on else 0

	func modify_incoming_damage(amount: float, source: Variant, _origin: Variant = null) -> float:
		pointer.struck(amount, source if is_instance_valid(source) else null, hp.hit_weapon)
		return 0.0
