# @lat: [[weapons#Alt-Fire]]
class_name ThermalScope
extends Node3D
## The MK-VII Longshot's thermal scope (#533). Its PUNCH-THROUGH slug crosses two
## walls and nothing said what stood behind them. Down the sights, with a slug's
## rounds in the magazine, a robot behind a wall the slug can cross glows through
## it, brightest under the crosshair. The scope asks Weapon.walls_between, which
## measures a wall as the slug does, so it never shows one the slug cannot reach.
##
## A silhouette is a second set of mesh instances kept HERE, on the robot's own
## meshes, skins and skeleton: nothing is added to the robot, whose death and
## dissolve effects go through all of its meshes.
## Robots are duck-typed, never named: naming EnemyBase from a class the weapons
## load closes a script load cycle (BlastPush).
## Group "thermal_ghost". (tests/thermal_scope_probe)

const REACH := 70.0 ## m
const CONE := 10.0 ## degrees round the crosshair
const ON_LINE := 0.7 ## m from the line of aim that counts as under the crosshair
const MOST := 5 ## robots at once
const LOOK_EVERY := 0.1 ## s between looks: each is a few rays a robot
const FADE := 7.0 ## per second
const PIECES := 12 ## silhouette pieces built a frame: a RONIN has about 100
const SHADER := preload("res://shaders/thermal_ghost.gdshader")

static var _mat: ShaderMaterial

var _seen := {} ## robot -> {"pairs": [[ghost, source]], "todo": sources without one yet, "want": float, "shown": float, "heat": float}
var _next := 0.0

## Called every frame with the gun in hand. `aiming`: well into the sights.
func look(gun: Weapon, cam: Camera3D, aiming: bool, delta: float) -> void:
	_next -= delta
	var live := aiming and cam != null and gun != null and gun.data != null \
			and gun.data.alt_mode == WeaponData.AltMode.PUNCH and gun.mag >= gun.alt_cost()
	if not live and _seen.is_empty():
		return
	if not live or _next <= 0.0:
		_next = LOOK_EVERY
		var found := _find(gun, cam) if live else {}
		for r in _seen.keys():
			_seen[r]["want"] = 0.0
		var built := false
		for r: Node3D in found: # nearest the crosshair first
			if not _seen.has(r):
				if built:
					continue # the next look's: each is a walk through all of its nodes
				built = true
				if _seen.is_empty():
					AudioBus.play_synth_ui("ui_hover", -4.0, 0.6)
				_seen[r] = {"pairs": [], "todo": _sources(r), "want": 1.0, "shown": 0.0, "heat": 0.0}
			_seen[r]["want"] = 1.0
			_seen[r]["heat"] = found[r]
	var left := PIECES
	for r in _seen.keys():
		if is_instance_valid(r):
			left -= _build(_seen[r], left)
		if not _follow(r, delta):
			_drop(r)

func shows(e: Node) -> bool:
	return _seen.has(e) and float(_seen[e]["want"]) > 0.0

func count() -> int:
	return _seen.size()

## Metres the silhouette of `e` is from it, or -1 without one.
func offset_of(e: Node) -> float:
	if not _seen.has(e) or (_seen[e]["pairs"] as Array).is_empty():
		return -1.0
	var pair: Array = _seen[e]["pairs"][0]
	return (pair[0] as Node3D).global_position.distance_to((pair[1] as Node3D).global_position)

## The robots the slug would reach through a wall: robot -> 1 on the line of aim,
## 0 at the edge of the cone.
func _find(gun: Weapon, cam: Camera3D) -> Dictionary:
	var out := {}
	var eye := cam.global_position
	var ahead := -cam.global_basis.z
	var near: Array = []
	for n in get_tree().get_nodes_in_group("enemy"):
		var r := n as CollisionObject3D
		if r == null or not _alive(r) or r.collision_layer & 4 == 0:
			continue # hijacked, or a cloud: the slug would not stop at it either
		var to := r.global_position + Vector3.UP - eye
		var far := to.length()
		if far < REACH and far > 1.0 and rad_to_deg(ahead.angle_to(to)) <= CONE:
			near.append([far * sin(ahead.angle_to(to)), r])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for pair: Array in near:
		var r: Node3D = pair[1]
		if gun.walls_between(eye, r.global_position + Vector3.UP) > 0:
			out[r] = clampf(1.0 - (float(pair[0]) - ON_LINE) / 3.0, 0.0, 1.0)
			if out.size() >= MOST:
				break
	return out

func _alive(r: Node) -> bool:
	var hp := r.get_node_or_null("Damageable")
	return hp != null and hp.is_alive()

## The meshes of a robot that its silhouette copies.
func _sources(r: Node3D) -> Array:
	return r.find_children("*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool:
		return (n as MeshInstance3D).mesh != null and (n as MeshInstance3D).is_visible_in_tree())

## Give up to `most` of a robot's meshes their silhouette; how many got one.
func _build(s: Dictionary, most: int) -> int:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
	var made := 0
	var todo: Array = s["todo"]
	while made < most and not todo.is_empty():
		var n: Variant = todo.pop_back()
		if not is_instance_valid(n):
			continue
		var src := n as MeshInstance3D
		var g := MeshInstance3D.new()
		g.mesh = src.mesh
		g.skin = src.skin
		g.material_override = _mat
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		g.add_to_group("thermal_ghost")
		add_child(g)
		var bones := src.get_node_or_null(src.skeleton) as Skeleton3D
		g.skeleton = g.get_path_to(bones) if bones else NodePath("")
		(s["pairs"] as Array).append([g, src])
		made += 1
	return made

## Keep a silhouette on its robot; false when it has faded or the robot is gone.
func _follow(r: Variant, delta: float) -> bool:
	if not is_instance_valid(r) or not _alive(r):
		return false
	var s: Dictionary = _seen[r]
	s["shown"] = move_toward(s["shown"], s["want"], delta * FADE)
	if s["want"] == 0.0 and s["shown"] == 0.0:
		return false
	for pair: Array in s["pairs"]:
		if not is_instance_valid(pair[1]):
			return false
		var g := pair[0] as MeshInstance3D
		g.global_transform = (pair[1] as Node3D).global_transform
		g.set_instance_shader_parameter("shown", s["shown"])
		g.set_instance_shader_parameter("heat", s["heat"])
	return not (s["pairs"] as Array).is_empty() or not (s["todo"] as Array).is_empty()

func _drop(r: Variant) -> void:
	for pair: Array in _seen[r]["pairs"]:
		(pair[0] as Node).queue_free()
	_seen.erase(r)
