# @lat: [[enemies#Collisions and Hijacking]]
class_name FuseRing
extends Node3D
## The reach and the clock of a bomb that walks: a hijacked robot's overload
## (#434). One ring on the floor as wide as the blast, one that closes from it to
## the middle as the time runs out, both under the robot wherever it goes.
## In the hijack's colour and not the red of the robots' own floor warnings:
## this one never hurts the player.
## Visual only. Group "fuse_ring". (tests/hijack_overload_probe)

const LIFT := 0.05 ## m over the floor

var reach := 6.0
var _rim: ReachRing
var _fuse: ReachRing

static func under(robot: Node3D, far: float, color: Color) -> FuseRing:
	var r := FuseRing.new()
	r.reach = far
	r.top_level = true # flat on the floor, however the robot leans
	r.add_to_group("fuse_ring")
	r._rim = ReachRing._make(far, color)
	r._fuse = ReachRing._make(far, color)
	r.add_child(r._rim)
	r.add_child(r._fuse)
	robot.add_child(r)
	r.follow(robot.global_position, 1.0)
	return r

## `left`: the share of the time that is left, 1 to 0.
func follow(at: Vector3, left: float) -> void:
	var hit := ReachRing.floor_under(self, at)
	var drop := maxf(0.0, at.y - (hit["position"] as Vector3).y) if not hit.is_empty() else reach
	visible = drop < reach # over a void, or flying higher than the blast reaches down
	if not visible:
		return
	ReachRing.lay(self, at, reach, LIFT)
	var on_floor := sqrt(reach * reach - drop * drop) / reach # the blast is a ball
	_rim.scale = Vector3(on_floor, 0.15, on_floor)
	var f := on_floor * clampf(left, 0.02, 1.0)
	_fuse.scale = Vector3(f, 0.15, f)
