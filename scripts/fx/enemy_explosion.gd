extends Node3D
## A robot going up, or (`of_a_round`) the small burst where a plasma round lands.

var of_a_round := false ## it neither kicks the camera nor is a blast to those who listen for one

func _ready() -> void:
	# Fireball core + shockwave ring + light pop + proximity kick. The scene's
	# particle systems layer debris/sparks on top of it.
	ExplosionFX.detonate(self, 2.0, Color(1.0, 0.62, 0.25), not of_a_round)
	_sound.call_deferred()
	# Wait for the flash + embers to finish before freeing.
	var death_timer := create_tween()
	death_timer.tween_interval(0.9)
	death_timer.tween_callback(queue_free)

## Not in _ready: whoever makes a blast adds it to the scene and puts it in its place after, so there
## it still lies at the middle of the map.
func _sound() -> void:
	if of_a_round:
		AudioBus.play_synth_at("round_burst", global_position, -9.0, randf_range(1.2, 1.4))
	else:
		AudioBus.play_synth_at("explosion", global_position, 3.0)
