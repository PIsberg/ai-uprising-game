class_name Transfer
# @lat: [[level-system#Transfer Learning]]
extends Node3D
## TRANSFER LEARNING: a cleared level by another level's rule (GameState.transfer, picked on the
## campaign map). The rule is that level's own system, so it cuts both ways here as it did there,
## and the level keeps its own. RuleBook says what goes where. tests/transfer_probe.

const SOFTLY := 1.2       ## s for the dark to fall and to lift
const SAID := 2.5         ## s into the level until it is announced: after the level's own words

var kind := ""
var rule: Node3D = null

## The system behind `kind`, ready to be put into a level. All of them have a dismiss().
static func make(which: String, extent: Vector2, bpm: float, heading: Vector3) -> Node3D:
	var s: Node3D = null
	match which:
		"eye":
			var a := AttentionHead.new()
			a.heading = heading
			s = a
		"cold":
			var c := ColdFront.new()
			c.extent = extent
			s = c
		"beat":
			var g := Groove.new()
			g.extent = extent
			g.bpm = bpm
			s = g
		"dark":
			var e := EchoSight.new()
			e.fall = SOFTLY
			s = e
		"light":
			s = Lightness.new()
	return s

func _ready() -> void:
	add_to_group("flood_surge") # an eye keeps shut while a front is on its way (coming)
	add_child(rule)
	await get_tree().create_timer(SAID, false).timeout
	if not is_inside_tree():
		return
	GameState.skirmish_event.emit(tr("TRANSFER LEARNING: %s") % tr(RuleBook.KINDS[kind]["level"]), tr(RuleBook.lent_text(kind)))
	if kind == "dark":
		GameState.teach_once("echo_ping", GameState.MECHANIC_HINTS["echo_ping"])

## The attention head asks: one thing to run from at a time, whichever of the two is the level's own.
func coming() -> bool:
	return ColdFront.now != null and ColdFront.now.phase != ColdFront.Phase.CALM
