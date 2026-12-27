extends Node3D
## A boss as far as the display is concerned (tests/hud_words_probe).

var boss_name := "BEHEMOTH-X"
var boss_epithet := "BUILT TO TEAR DOWN WHAT IT WAS BUILT IN"

func _init() -> void:
	var hp := Damageable.new()
	hp.name = "Damageable"
	add_child(hp)

func boss_phase_marks() -> Array:
	return [0.66, 0.33]
