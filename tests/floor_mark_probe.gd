extends Node3D
## Probe: a warning on the floor lies on the floor the player stands on (#502).
## EnemyBase.spawn_ground_warning (every boss, the SENTINEL's shells, the
## WARMECH's leap) drew its ring 0.06 m over the world's zero wherever it was
## asked for: under a player on a deck it lit the storey below. The MAULER's
## ring found the floor but lay level, so on a ramp half of it was inside the
## slope and half hung in the air; so did an armed mine's (ReachRing).
##
## A deck 3 m up over a ground floor, a 25 degree ramp, and each ring asked for on
## both. The rim is sampled in the ring's own frame at eight points and each is
## measured against the floor it should lie on. A ring too wide for one slope
## (over 4 m) stays level.
##   godot --headless --path . --audio-driver Dummy res://tests/floor_mark_probe.tscn

const DECK := Vector3(0, 3, 0)
const RAMP_DEG := 25.0
const RAMP := Vector3(60, 4, 0) ## a point on the ramp's top face, its middle

var ok := true
var up := Vector3.UP ## the ramp's normal

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(200, 1, 80), Transform3D(Basis(), Vector3(0, -0.5, 0)))
	_box(Vector3(14, 0.4, 14), Transform3D(Basis(), DECK + Vector3.DOWN * 0.2))
	var tilt := Basis(Vector3.BACK, deg_to_rad(RAMP_DEG))
	up = tilt.y
	_box(Vector3(16, 0.4, 14), Transform3D(tilt, RAMP - up * 0.2))
	var e: EnemyMauler = (load("res://scenes/enemies/mauler.tscn") as PackedScene).instantiate()
	add_child(e)
	e.set_physics_process(false)
	e.global_position = Vector3(-60, 0, 0)
	for i in 3:
		await get_tree().physics_frame

	var r := _warn(e, DECK, 2.4)
	_check("a ground warning for a spot on a deck lies on the deck", _off(r, 2.4, DECK, Vector3.UP) < 0.15, "%.2f m off it" % _off(r, 2.4, DECK, Vector3.UP))
	r = _warn(e, DECK + Vector3.UP * 1.2, 2.4)
	_check("and on it still for a player in mid-jump", _off(r, 2.4, DECK, Vector3.UP) < 0.15, "%.2f m off it" % _off(r, 2.4, DECK, Vector3.UP))
	r = _warn(e, RAMP, 2.4)
	_check("on a ramp it lies along the slope", _off(r, 2.4, RAMP, up) < 0.15, "%.2f m off it" % _off(r, 2.4, RAMP, up))
	r = _warn(e, RAMP, 10.0)
	_check("a 10 m one stays level", r != null and r.global_basis.y.normalized().dot(Vector3.UP) > 0.999 and absf(r.global_position.y - RAMP.y) < 0.15, "at %.2f m" % (r.global_position.y if r else -1.0))
	r = _warn(e, Vector3(0, 0, 30), 2.4)
	_check("on the ground floor it lies where it did", _off(r, 2.4, Vector3(0, 0, 30), Vector3.UP) < 0.15, "%.2f m off it" % _off(r, 2.4, Vector3(0, 0, 30), Vector3.UP))

	var before := get_children()
	e.spawn_shockwave_ring(2.0, Color.RED, DECK + Vector3.UP * 0.1, false)
	var shock: Node3D = null
	for c in get_children():
		if not before.has(c):
			shock = c as Node3D
	_check("the shock ring of a slam on a deck runs over the deck", shock != null and absf(shock.global_position.y - DECK.y - 0.15) < 0.1, "at %.2f m" % (shock.global_position.y if shock else -1.0))

	# The MAULER's, for a player standing on the ramp.
	var player := CharacterBody3D.new()
	player.add_to_group("player")
	add_child(player)
	player.global_position = RAMP
	e.global_position = RAMP + tilt.x * -2.5
	e.target = player
	e._perform_attack()
	var ring := get_tree().get_first_node_in_group("telegraph_ring") as Node3D
	_check("the MAULER's ring lies along the ramp", _off(ring, EnemyMauler.POUND_RADIUS, RAMP, up) < 0.15, "%.2f m off it" % _off(ring, EnemyMauler.POUND_RADIUS, RAMP, up))

	# An armed mine's, 0.1 m over the slope.
	var mine := Node3D.new()
	add_child(mine)
	mine.global_position = RAMP + up * 0.1
	var mr := ReachRing.stand(mine, 2.5, Color.CYAN)
	_check("an armed mine's ring lies along the ramp", _off(mr, 2.5, RAMP, up) < 0.15, "%.2f m off it" % _off(mr, 2.5, RAMP, up))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## Ask for a warning at `at` and return the node it added to the scene.
func _warn(e: EnemyBase, at: Vector3, radius: float) -> Node3D:
	var before := get_children()
	e.spawn_ground_warning(at, radius, 5.0)
	for c in get_children():
		if not before.has(c):
			return c as Node3D
	return null

## The furthest any of eight points on the rim is from the plane through `on`.
func _off(ring: Node3D, radius: float, on: Vector3, normal: Vector3) -> float:
	if ring == null:
		return 99.0
	var worst := 0.0
	var b := ring.global_basis.orthonormalized()
	for i in 8:
		var a := TAU * i / 8.0
		worst = maxf(worst, absf((ring.global_position + b * Vector3(cos(a), 0, sin(a)) * radius - on).dot(normal)))
	return worst

func _box(size: Vector3, t: Transform3D) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	add_child(sb)
	sb.global_transform = t
