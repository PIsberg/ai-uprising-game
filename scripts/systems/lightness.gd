class_name Lightness
# @lat: [[level-system#Transfer Learning]]
extends Node3D
## A quarter of the gravity for whoever is here, and for whoever comes later, until it is
## dismissed. GROK's chat votes for it, ARCHON remembers it, a replay can borrow it.

const GRAVITY := 0.25     ## of the usual

var _light: Array = []    ## bodies whose gravity is turned down
var _look := 0.0

func _physics_process(delta: float) -> void:
	_look -= delta
	if _look > 0.0:
		return
	_look = 0.25
	for b: Node in GameState.players() + get_tree().get_nodes_in_group("enemy"):
		if b not in _light and "gravity_scale" in b:
			b.set("gravity_scale", GRAVITY)
			_light.append(b)

func _exit_tree() -> void:
	_weigh()

func dismiss() -> void:
	_weigh()
	queue_free()

## What was light is as heavy as it ever was.
func _weigh() -> void:
	for b in _light:
		if is_instance_valid(b):
			b.set("gravity_scale", 1.0)
	_light.clear()
	set_physics_process(false)
