class_name Entangled
# @lat: [[enemies#Entangled Pairs]]
extends Node3D
## Two robots that are one state. A beam joins them wherever they stand, so one
## always points at the other. Part of what hurts one hurts the other (SHARE), and
## when one goes down the other rebuilds it on the spot: a ghost is printed from
## the floor up while a ring closes under it, and at the end of WINDOW seconds it
## is back, at BACK of its health and worth nothing. Bring down the second before
## that and the state collapses: neither comes back, and the snap at both ends
## hurts the robots standing round them.
##
## The clock is the other half's work, so it stands still while that half cannot do
## it: stunned by an EMP or turned by a HIJACK.
##
## Off the robots' own signals (hp.died, hp.damaged), never their methods: several
## subclasses override those without super.
## Def key `entangled` (level_builder `_build_entangled`). tests/entangled_probe.

signal broke(survivor: EnemyBase)   ## one half is down and the other is rebuilding it
signal rebuilt(robot: EnemyBase)    ## it is back
signal collapsed                    ## both are down for good

enum Is { WAITING, WHOLE, HALF, GONE }

const SHARE := 0.35        ## of what one takes, the other takes too (never the last of it)
const WINDOW := 8.0        ## s to rebuild a half on NORMAL
const WINDOW_TIER := [1.5, 1.0, 0.75] ## EASY, NORMAL, HARD
const BACK := 0.6          ## of its health, when it comes back
const BONUS := 200         ## points for a collapse
const SNAP_REACH := 5.0    ## m round both ends
const SNAP_DAMAGE := 60.0
const BLUE := Color(0.10, 0.42, 1.0)
const ROSE := Color(1.0, 0.14, 0.58)
const COLORS := [BLUE, ROSE]
const CHEST := 1.1         ## m, where the beam meets a robot that walks
const TEACH_TEXT := "ENTANGLED: two robots, one state. What hurts one hurts the other. Down one and its twin rebuilds it where it fell, unless you down that one too before the ring closes."

var scenes: Array[PackedScene] = []  ## what the two are
var spots: Array[Vector3] = []       ## where they stand
var trigger := 0.0                   ## m from the middle that wakes them; 0 = at once
var window := WINDOW

var state := Is.WAITING
var robots: Array[EnemyBase] = [null, null]
var down := -1                       ## which half is being rebuilt, -1 when neither
var left := 0.0                      ## s until it is back
var rebuilds := 0                    ## how many times one came back

var _coming := [false, false]        ## called in, not standing yet
var _had := [0.0, 0.0]               ## health before the hit being dealt
var _at: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _passing := false
var _jolt := 0.0
var _tether: Tether
var _ghost: TwinGhost = null
var _said := 0

func _ready() -> void:
	add_to_group("entangled")
	window *= float(WINDOW_TIER[clampi(GameState.difficulty, 0, WINDOW_TIER.size() - 1)])
	_tether = Tether.make(BLUE, ROSE)
	add_child(_tether)
	for i in 2:
		_at[i] = spots[i]
	if trigger <= 0.0:
		wake.call_deferred()

func wake() -> void:
	if state != Is.WAITING:
		return
	state = Is.WHOLE
	for i in 2:
		_call_in(i)

func alive(i: int) -> bool:
	var e := robots[i]
	return is_instance_valid(e) and e.hp != null and e.hp.is_alive()

## Whether the half still standing can rebuild the other now.
func link_up() -> bool:
	if down < 0 or not alive(1 - down):
		return false
	var e := robots[1 - down]
	return e._emp_t <= 0.0 and not e.hijacked and not e.rogue

## 0..1 of the way back for the half that is down.
func done() -> float:
	return 1.0 - clampf(left / window, 0.0, 1.0) if down >= 0 else 0.0

# ---------- in and out ----------

func _call_in(i: int, again: bool = false) -> void:
	_coming[i] = true
	var sp := EnemySpawner.new()
	sp.enemy_scene = scenes[i]
	sp.plain = true # an elite twist or a nemesis on one half is not the same state twice
	sp.spawn_on_ready = true
	sp.spawn_delay = 0.05
	sp.dress = _dress.bind(i, again)
	sp.position = _at[i]
	sp.spawned.connect(func(e: Node3D) -> void:
		_arrived(e as EnemyBase, i, again)
		sp.queue_free())
	add_child(sp)

## Before it enters the tree: what must be on it when its _ready runs.
func _dress(e: EnemyBase, _i: int, again: bool) -> void:
	if again:
		e._health_mult *= BACK
		e.drop_chance = 0.0

func _arrived(e: EnemyBase, i: int, again: bool) -> void:
	_coming[i] = false
	robots[i] = e
	if e == null:
		return
	if again:
		e.score_value = 0 # paid for once (after _ready, which writes it)
	_had[i] = e.hp.current_health
	_mark(e, i)
	e.hp.damaged.connect(_hurt.bind(i))
	e.hp.died.connect(_lost.bind(i))
	if again:
		rebuilds += 1
		AudioBus.play_synth_at("overlord_glitch", e.global_position, -2.0, 1.3)
		ReachRing.burst(self, e.global_position + Vector3.UP * 0.5, 3.0, COLORS[i], 0.5)
		rebuilt.emit(e)

## Two linked rings over its head: the sign of a pair, blue and rose on both.
func _mark(e: EnemyBase, _i: int) -> void:
	var pivot := Node3D.new()
	pivot.name = "TwinMark"
	pivot.position.y = e.head_y() - e.global_position.y + 0.55
	e.add_child(pivot)
	for k in 2:
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.13
		tm.outer_radius = 0.185
		tm.rings = 20
		tm.ring_segments = 8
		mi.mesh = tm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = (COLORS[k] as Color) * 1.3
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position.x = 0.1 * (1.0 if k == 0 else -1.0)
		mi.rotation = Vector3(PI * 0.5, 0.0, 0.5 if k == 0 else -0.5)
		pivot.add_child(mi)
	var tw := pivot.create_tween().set_loops()
	tw.tween_property(pivot, "rotation:y", TAU, 3.0).as_relative()
	e.hp.died.connect(func(_s: Node) -> void: pivot.queue_free())

# ---------- the rule ----------

## Pass a share of what one took on to the other: never its last point of health,
## or one shot could bring down both.
func _hurt(amount: float, source: Node, i: int) -> void:
	var was: float = _had[i]
	if is_instance_valid(robots[i]):
		_had[i] = robots[i].hp.current_health
	if _passing or state != Is.WHOLE or not alive(1 - i):
		return
	var o := robots[1 - i]
	var share := minf(minf(amount, was) * SHARE, o.hp.current_health - 1.0)
	if share < 0.5:
		return
	_jolt = 1.0
	_passing = true
	# From behind it: a BRUTE's shield stops what comes at it, not what is in it.
	GameState.apply_secondary_damage(o.hp, share, source, o.global_position + o.global_basis.z, true)
	_passing = false
	_had[1 - i] = o.hp.current_health

func _lost(source: Node, i: int) -> void:
	if state == Is.GONE:
		return
	if down >= 0 and down != i:
		_collapse(source)
		return
	down = i
	left = window
	_said = ceili(left)
	state = Is.HALF
	_ghost = TwinGhost.make(COLORS[i])
	add_child(_ghost)
	_ghost.global_position = _floor_under(_at[i])
	AudioBus.play_synth_at("charge", _at[i], 0.0, 0.7)
	broke.emit(robots[1 - i] if is_instance_valid(robots[1 - i]) else null)

## It comes back where it fell, on the floor (a drone is rebuilt at the height it flew).
func _rebuild() -> void:
	var i := down
	_drop_ghost()
	down = -1
	state = Is.WHOLE
	_call_in(i, true)

func _collapse(source: Node) -> void:
	state = Is.GONE
	down = -1
	_drop_ghost()
	_tether.visible = false
	var by: Node = source if is_instance_valid(source) and source.is_in_group("player") \
			else GameState.nearest_player(_at[0])
	for i in 2:
		_snap(_at[i], i, by)
	GameState.note_collapse((_at[0] + _at[1]) * 0.5, BONUS)
	collapsed.emit()

## The end of a beam lets go: whoever stands there takes it.
func _snap(at: Vector3, i: int, by: Node) -> void:
	ReachRing.burst(self, at + Vector3.UP * 0.5, SNAP_REACH, COLORS[i], 0.6)
	AudioBus.play_synth_at("arccoil_fire", at, 0.0, 0.8 + 0.25 * i)
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e in robots or e.hp == null or not e.hp.is_alive() \
				or e.global_position.distance_to(at) > SNAP_REACH:
			continue
		GameState.apply_secondary_damage(e.hp, SNAP_DAMAGE, by, at)

func _drop_ghost() -> void:
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null

func _floor_under(at: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.6, at + Vector3.DOWN * 12.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else at

# ---------- every tick ----------

func _physics_process(delta: float) -> void:
	match state:
		Is.WAITING:
			var mid := (spots[0] + spots[1]) * 0.5
			for p in GameState.players():
				if Vector2(p.global_position.x - mid.x, p.global_position.z - mid.z).length() <= trigger:
					wake()
					break
		Is.WHOLE:
			_keep_track()
		Is.HALF:
			_keep_track()
			if state == Is.HALF:
				_count_down(delta)
	_teach()

## Where each stands and what health it has; a half that left the world without
## dying (swept away with its room) counts as down.
func _keep_track() -> void:
	for i in 2:
		if alive(i):
			_at[i] = robots[i].global_position
			_had[i] = robots[i].hp.current_health
		elif not _coming[i] and down != i and not is_instance_valid(robots[i]):
			_lost(null, i)

func _count_down(delta: float) -> void:
	if link_up():
		left -= delta
	_ghost.show_done(done(), maxf(left, 0.0), not link_up())
	var n := ceili(left)
	if n < _said:
		_said = n
		if n > 0 and n <= 5:
			AudioBus.play_synth_at("broadcast_blip", _ghost.global_position, -4.0, 0.9 + 0.12 * (5 - n))
	if left <= 0.0:
		_rebuild()

func _teach() -> void:
	if state != Is.WHOLE or not (alive(0) and alive(1)):
		return
	for i in 2:
		var p := GameState.nearest_player(_at[i])
		if p and p.global_position.distance_to(_at[i]) < 24.0:
			GameState.teach_once("entangled", TEACH_TEXT)
			return

## Drawn on frames, between where the two are drawn.
func _process(delta: float) -> void:
	_jolt = move_toward(_jolt, 0.0, delta * 4.0)
	_draw_link()

## Where the beam meets half `i`.
func hold_point(i: int) -> Vector3:
	if not alive(i):
		return _ghost.global_position + Vector3.UP * CHEST if is_instance_valid(_ghost) else _at[i] + Vector3.UP * CHEST
	var e := robots[i]
	var up := minf(CHEST, maxf(e.head_y() - e.global_position.y - 0.2, 0.0))
	return e.get_global_transform_interpolated().origin + Vector3.UP * up

func _draw_link() -> void:
	if state == Is.WHOLE and alive(0) and alive(1):
		_tether.paint(BLUE, ROSE)
		_tether.charge(0.8, 0.0, _jolt)
		_tether.span(hold_point(0), hold_point(1), 0.07 + 0.05 * _jolt)
	elif state == Is.HALF and alive(1 - down):
		# From the one that works to the one it works on, thicker as it gets there.
		var c: Color = COLORS[down]
		_tether.paint(c, c)
		_tether.charge(1.2 if link_up() else 0.15, 1.0)
		_tether.span(hold_point(1 - down), hold_point(down), 0.09 + 0.09 * done())
	else:
		_tether.visible = false
