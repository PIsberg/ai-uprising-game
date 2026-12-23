class_name AimLaser
extends Node3D
## A thin red line from a robot's eye to where its next round goes, with a dot on
## what it meets: the DRONE's strafing run (#485), whose only warning was one
## small light growing brighter 11 m off.
## It is lit by the tick that aims it and goes out by itself when those ticks
## stop, so a stun, a death or a lost target needs no clean-up.
## Visual only. Group "aim_laser". (tests/drone_strafe_probe)

const FAR := 40.0 ## m
const HOLD := 2 ## physics ticks it outlives its last aim()
const WIDE := 0.022 ## m
const COLOR := Color(1.0, 0.1, 0.06)

var _line: MeshInstance3D
var _tip: MeshInstance3D
var _mat: StandardMaterial3D
var _idle := 0

static func on(robot: Node3D) -> AimLaser:
	var l := AimLaser.new()
	l.top_level = true
	l.add_to_group("aim_laser")
	l._mat = StandardMaterial3D.new()
	l._mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	l._mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA # not additive: a pale floor would wash it out
	var rod := CylinderMesh.new()
	rod.top_radius = WIDE
	rod.bottom_radius = WIDE
	rod.height = 1.0
	rod.radial_segments = 6
	rod.rings = 0
	l._line = l._part("Line", rod)
	var dot := CylinderMesh.new()
	dot.top_radius = 0.16
	dot.bottom_radius = 0.16
	dot.height = 0.02
	dot.radial_segments = 20
	dot.rings = 0
	l._tip = l._part("Tip", dot)
	robot.add_child(l)
	l.visible = false
	return l

func _part(called: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = called
	mi.mesh = mesh
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

## Lit this tick, from `from` through `through` to whatever is behind it.
## `heat` 0 to 1: how soon it fires.
func aim(from: Vector3, through: Vector3, heat: float) -> void:
	var way := (through - from).normalized()
	if way == Vector3.ZERO:
		return
	var q := PhysicsRayQueryParameters3D.create(from, from + way * FAR, 1 | 2)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var to: Vector3 = hit.get("position", from + way * FAR)
	var normal: Vector3 = hit.get("normal", -way)
	_line.global_transform = Transform3D(_up_along(way) * Basis.from_scale(Vector3(1.0, maxf(0.01, from.distance_to(to)), 1.0)), (from + to) * 0.5)
	_tip.global_transform = Transform3D(_up_along(normal), to + normal * 0.03)
	_mat.albedo_color = Color(COLOR.r * 1.6, COLOR.g, COLOR.b, lerpf(0.45, 0.95, clampf(heat, 0.0, 1.0)))
	_idle = 0
	visible = true

func _physics_process(_delta: float) -> void:
	_idle += 1
	if _idle > HOLD:
		visible = false

static func _up_along(v: Vector3) -> Basis:
	if v.dot(Vector3.UP) < -0.999:
		return Basis(Vector3.RIGHT, PI)
	return Basis(Quaternion(Vector3.UP, v))
