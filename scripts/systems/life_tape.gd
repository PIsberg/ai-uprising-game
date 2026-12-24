class_name LifeTape
# @lat: [[level-system#The Training Loop]]
extends RefCounted
## What one player did in one epoch of the school: where they stood, how tall and
## where they looked, a line per physics tick, and every shot and throw at the tick
## it happened. A Pupil plays it back.

var feet := PackedVector3Array()
var aim := PackedVector3Array()    ## unit vectors out of the eye
var tall := PackedFloat32Array()   ## the eye over the feet
var shots: Array[Dictionary] = []  ## {tick, from, dir, dmg, reach}
var throws: Array[Dictionary] = [] ## {tick, scene, at, vel}

func ticks() -> int:
	return feet.size()

func note(p: Node3D) -> void:
	var cam := p.get_node_or_null("Head/Camera3D") as Node3D
	feet.append(p.global_position)
	aim.append(-cam.global_basis.z.normalized() if cam else -p.global_basis.z)
	tall.append(cam.global_position.y - p.global_position.y if cam else 1.6)

## One trigger pull: every pellet of it goes where the crosshair was.
func shot(w: Weapon) -> void:
	var cam := w._active_camera
	if cam == null or w.data == null:
		return
	shots.append({"tick": ticks(), "from": cam.global_position, "dir": -cam.global_basis.z.normalized(),
		"dmg": w.eff_damage() * maxi(1, w.data.pellets), "reach": minf(w.data.range_m, 90.0)})

func thrown(scene: PackedScene, at: Vector3, vel: Vector3) -> void:
	throws.append({"tick": ticks(), "scene": scene, "at": at, "vel": vel})
