class_name DeepLearner
# @lat: [[level-system#The Deep Learner]]
extends Node3D
## THE DEEP LEARNER (def key `deep_learner`): a machine that bores under open sand and
## goes where it hears feet.
##
## Running carries CARRY_RUN metres through the ground, a landing less, a walk twelve,
## a crouched step nothing, and a blast further than any of them. What robots walk with
## it hears too. It comes under the last loud thing it heard, shakes the ground there
## for a second, and comes up through it (BITE): whoever stands in the ring is hurt if
## they are a player and gone if they are a robot. Then it goes over in an arc and back
## down, in the open for about three seconds, and can be shot, best in the mouth.
##
## It only comes up through sand: not through rock, not beside a wall, not in the lava
## (open_at). It aims where a runner will be, so the ring opens ahead of them. So a player
## has four answers: walk, stand on something, turn when the ground shakes, or make it
## hear somebody else.

signal struck(at: Vector3)      ## it came up
signal swallowed(robot: Node)   ## and had one

enum Is { ROAM, HUNT, LISTEN, TELL, BREACH, REST, GONE }

const MOUND := preload("res://shaders/sand_mound.gdshader")

const CARRY_RUN := 45.0
const CARRY_LAND := 28.0
const CARRY_WALK := 12.0
const CARRY_BLAST := 70.0
const CARRY_ROBOT := 20.0
const CARRY_HEAVY := 30.0   ## a robot of HEAVY health or more
const HEAVY := 300.0
const FIRST_COURSE := 40.0  ## added to what a robot carries until it has come up once
const ROAM_SPEED := 5.0
const HUNT_SPEED := 12.0    ## a sprint is 9
const TELL := 1.15          ## s the ground shakes before it comes up
const LEAD := 0.85          ## of that time ahead of a runner it aims: the ring opens where they are going
const REACH := 3.4          ## m round the spot
const LAND_REACH := 2.6
const BITE := 45.0
const BITE_TIER := [0.7, 1.0, 1.3]
const BITE_ROBOT := 420.0
const LAND_SHARE := 0.45    ## of a bite, where it comes down
const MAST_BITE := 160.0    ## what it takes off an objective it is led into
const RISE_SPEED := 15.0    ## m/s along its arc
const LEAP := 13.0          ## m from where it comes up to where it goes down
const APEX := 7.0
const DEPTH := 22.0         ## m it goes down at both ends, more than it is long
const SEGMENTS := 10
const SPACING := 1.75
const REST_FOR := 7.0
const SULK := 15.0          ## s after a third of its health went
const LISTEN_FOR := 4.0
const LISTEN_REACH := 14.0  ## anything it hears within this while it listens is enough
const FORGET := 5.0         ## m a second a sound loses while it is on its way to it
const OPEN := 0.5          ## rad its jaws stand out
const MOUTH := 2.3          ## m round the jaws that count as in the mouth
const MOUTH_MULT := 2.0
const SWALLOW_MULT := 3.0   ## a blast in it
const FED := 5              ## robots for FEED FORWARD
const SCORE := 1500
const SAND_Y := 0.4         ## what is higher than this is not sand
const TEACH := "THE DEEP LEARNER hunts what it hears, and running feet carry 45 metres. Turn when the sand shakes. Walking carries 12 metres, crouching none, and it cannot bite through rock. Let it hear them instead."

## The one in the running level, or null.
static var now: DeepLearner = null

var extent := Vector2(60, 60)
var first := 18.0           ## s before it is there at all
var health := 2400.0
var sand: StandardMaterial3D ## the level's floor, for its mound

var state := Is.REST
var goal := Vector3.ZERO    ## what it is going for ...
var by: Node3D = null       ## ... and who made the sound, a player or a robot
var spot := Vector3.ZERO    ## where it comes up ...
var land := Vector3.ZERO    ## ... and goes down
var fed := 0
var breaches := 0
var hp: Damageable
var clock: SplitClock

var _left := 0.0
var _want := 0.0            ## how much it wants what it is going for: metres to spare
var _fresh := 0.0           ## s for which it still has them by their last step
var _led_by: Node3D = null  ## the player it last followed, who is paid for what it eats
var _led_t := 0.0
var _way := Vector3.RIGHT
var _roam := Vector3.ZERO
var _path: Curve3D
var _run := 0.0             ## m of the path the head has done
var _out := false
var _down := false
var _hurt_mark := 1.0
var _splash := [-1, Vector3.INF]
var _steps := {}            ## robot id -> s until it is asked for its step again
var _hull: Hull
var _parts: Array[MeshInstance3D] = []
var _shapes: Array[CollisionShape3D] = []
var _rotor: MeshInstance3D
var _mound: MeshInstance3D
var _mound_mat: ShaderMaterial
var _rise := 0.0
var _dust: GPUParticles3D
var _voice: AudioStreamPlayer3D
var _dying := -1.0

## What a shot hits: the drum and its rings, all one body.
class Hull extends AnimatableBody3D:
	var whose: DeepLearner
	func weakpoint_multiplier(at: Vector3) -> float:
		return MOUTH_MULT if whose and whose.in_mouth(at) else 1.0

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _ready() -> void:
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = health * [0.8, 1.0, 1.2][clampi(GameState.difficulty, 0, 2)]
	hp.current_health = hp.max_health
	add_child(hp)
	hp.damaged.connect(_on_damaged)
	hp.died.connect(_on_died)
	_build()
	clock = SplitClock.new()
	add_child(clock)
	AudioBus.sounded.connect(_on_sound)
	GameState.player_died.connect(func() -> void: # play goes on where they fell
		if state in [Is.HUNT, Is.LISTEN, Is.TELL]:
			_go(Is.REST))
	_left = first
	global_position = Vector3(extent.x * 0.35, 0, -extent.y * 0.1)
	_show_body(false)

func _kill_label() -> String:
	return "DEEP LEARNER"

# ---------- what it hears ----------

## The ground at `at` shook as far as `carries` metres off. It goes for the sound it has
## the most to spare of, and what it was after pales as it goes.
func hear(at: Vector3, carries: float, who: Node3D = null) -> bool:
	if state not in [Is.ROAM, Is.HUNT, Is.LISTEN] or at.y > 3.0:
		return false
	var spare := carries - Vector2(at.x - global_position.x, at.z - global_position.z).length()
	if spare <= 0.0 or (state == Is.HUNT and spare < _want and who != by):
		return false
	_want = spare
	_fresh = 0.6 # a pace, and a bit
	by = who
	goal = Vector3(at.x, 0, at.z)
	if who and who.is_in_group("player"):
		_led_by = who
		_led_t = 6.0
	if state == Is.LISTEN and spare > carries - LISTEN_REACH:
		_strike()
	elif state != Is.HUNT:
		_go(Is.HUNT)
		if _nearest_player(global_position, 60.0):
			GameState.teach_once("deep_learner", TEACH)
	return true

func _on_sound(id: String, at: Vector3, db: float) -> void:
	if id == "explosion":
		if at.y < 3.0:
			hear(at, CARRY_BLAST, _nearest_player(at, 60.0))
	elif id == "footstep":
		var p := _nearest_player(at, 2.2)
		if p == null or p.get("_is_crouching") == true or not on_sand(at):
			return
		var v: Vector3 = p.get("velocity")
		var carries := CARRY_RUN if Vector2(v.x, v.z).length() > 7.0 else CARRY_WALK
		if db > -7.0: # a landing, a slide, a vault
			carries = maxf(carries, CARRY_LAND)
		hear(at, carries, p)

func _nearest_player(at: Vector3, most: float) -> Node3D:
	var best: Node3D = null
	for p: Node3D in GameState.players():
		var d := p.global_position.distance_to(at)
		if d < most:
			most = d
			best = p
	return best

## Robots do not sound their steps through the bus one by one: they are asked.
func _ask_robots(delta: float) -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD or e.pilot_flies() or e.global_position.y > SAND_Y + 0.3:
			continue
		var id := e.get_instance_id()
		var t: float = _steps.get(id, randf() * 0.5) - delta
		if t <= 0.0:
			t = 0.5
			if Vector2(e.velocity.x, e.velocity.z).length() > 1.5 and on_sand(e.global_position):
				hear(e.global_position, (CARRY_HEAVY if e.hp.max_health >= HEAVY else CARRY_ROBOT)
					+ (FIRST_COURSE if breaches == 0 else 0.0), e)
		_steps[id] = t

# ---------- where it can come up ----------

## Sand under `at`, whatever stands round it.
func on_sand(at: Vector3) -> bool:
	return at.y < SAND_Y + 0.3 and _top(at) <= SAND_Y

## The height of the first solid thing below `at`'s sky.
func _top(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(at.x, 9.0, at.z), Vector3(at.x, -1.0, at.z), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit["position"].y) if hit else INF

## It has room to come up at `at`: sand for `room` metres round it, nothing over it.
func open_at(at: Vector3, room: float = 2.4) -> bool:
	if absf(at.x) > extent.x * 0.5 - 4.0 or absf(at.z) > extent.y * 0.5 - 4.0:
		return false
	if _top(at) > SAND_Y:
		return false
	for k in 8:
		if _top(at + Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 8.0) * room) > SAND_Y:
			return false
	for n in get_tree().get_nodes_in_group("hazard"):
		var bed := n as LavaHazard
		if bed:
			var l := bed.to_local(Vector3(at.x, bed.global_position.y, at.z))
			if absf(l.x) < bed.size.x * 0.5 + 1.0 and absf(l.z) < bed.size.y * 0.5 + 1.0:
				return false
	for n in get_tree().get_nodes_in_group("objective"): # nor through a breaker
		var o := n as Node3D
		if o and not (o is EnemyBase) and o.is_inside_tree() \
				and Vector2(o.global_position.x - at.x, o.global_position.z - at.z).length() < 3.0:
			return false
	return true

## The nearest such place to `at`, within 4.5 m; INF when it stands on rock.
func way_up(at: Vector3) -> Vector3:
	for r: float in [0.0, 1.5, 3.0, 4.5]:
		for k in (1 if r == 0.0 else 10):
			var p := Vector3(at.x, 0, at.z) + Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 10.0) * r
			if open_at(p):
				return p
	return Vector3.INF

# ---------- what it does ----------

func _go(to: Is) -> void:
	state = to
	_left = {Is.LISTEN: LISTEN_FOR, Is.REST: REST_FOR}.get(to, 0.0)

func _physics_process(delta: float) -> void:
	_led_t = maxf(0.0, _led_t - delta)
	_fresh = maxf(0.0, _fresh - delta)
	_left -= delta
	match state:
		Is.REST:
			_rise = move_toward(_rise, 0.0, delta * 1.5)
			if _left <= 0.0:
				_roam = global_position
				_go(Is.ROAM)
		Is.ROAM:
			if global_position.distance_to(_roam) < 2.0:
				_roam = Vector3(randf_range(-0.4, 0.4) * extent.x, 0, randf_range(-0.4, 0.4) * extent.y)
			_dig(_roam, ROAM_SPEED, 0.22, delta)
			_ask_robots(delta)
		Is.HUNT:
			_want -= FORGET * delta
			_dig(goal, HUNT_SPEED, 0.8, delta)
			_ask_robots(delta)
			if Vector2(goal.x - global_position.x, goal.z - global_position.z).length() < 3.0:
				if _want > 0.0:
					_strike()
				else:
					_go(Is.LISTEN)
			elif _want < -25.0:
				_go(Is.ROAM)
		Is.LISTEN:
			var round := goal + Vector3.RIGHT.rotated(Vector3.UP, _left * 1.1) * 4.0
			_dig(round, 5.5, 0.45, delta)
			_ask_robots(delta)
			if _left <= 0.0:
				_go(Is.ROAM)
		Is.TELL:
			global_position = global_position.lerp(spot, minf(1.0, 5.0 * delta))
			_rise = move_toward(_rise, 1.0, delta)
			_quake(global_position, 0.25, 18.0)
			if _left <= 0.0:
				_breach()
		Is.BREACH:
			_tick_breach(delta)
		Is.GONE:
			_tick_dying(delta)
	_place_mound()
	_voice.volume_db = lerpf(_voice.volume_db, {Is.ROAM: -20.0, Is.HUNT: -3.0, Is.LISTEN: -9.0, Is.TELL: 2.0,
		Is.BREACH: -2.0}.get(state, -60.0), minf(1.0, 3.0 * delta))
	_voice.pitch_scale = 1.25 if state == Is.TELL else (1.0 if state == Is.HUNT else 0.8)

func _process(delta: float) -> void:
	clock.tick(delta)
	var all := GameState.players()
	for i in mini(all.size(), clock.faces.size()):
		var f: Dictionary = clock.faces[i]
		var p := all[i] as Node3D
		var d := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z).length()
		var on := state in [Is.HUNT, Is.LISTEN, Is.TELL] and d < 60.0
		f["box"].visible = on
		if not on:
			continue
		var me := by == p
		var col := Color(1.0, 0.32, 0.16) if me else Color(0.95, 0.82, 0.58)
		clock.show_face(i, "%.0f m" % d, col, 1.0 - clampf(d / 45.0, 0.0, 1.0))
		f["hint"].text = tr("IT LISTENS") if state == Is.LISTEN else (tr("IT HEARS YOU") if me else tr("IT HEARS THEM"))
		f["hint"].modulate = col.lerp(Color.WHITE, 0.65) # small, over sand

## Towards `to` under the sand.
func _dig(to: Vector3, pace: float, rise: float, delta: float) -> void:
	var off := Vector3(to.x - global_position.x, 0, to.z - global_position.z)
	if off.length() > 0.2:
		_way = _way.slerp(off.normalized(), minf(1.0, 3.5 * delta)).normalized() if _way.dot(off.normalized()) > -0.98 else off.normalized()
		# Near its goal it goes straight for it, or it would circle it for ever.
		var ahead := off.normalized() if off.length() < 6.0 else _way
		global_position += ahead * minf(pace * delta, off.length())
	global_position.y = 0.0
	# It goes deeper where there is rock over it.
	_rise = move_toward(_rise, rise if on_sand(global_position) else 0.0, delta * 1.6)

## It is under it: the ground shakes where it will come up. A runner is led.
func _strike() -> void:
	var at := goal
	if is_instance_valid(by) and "velocity" in by and _fresh > 0.0:
		var v: Vector3 = by.get("velocity")
		at = Vector3(by.global_position.x, 0, by.global_position.z) + Vector3(v.x, 0, v.z) * LEAD * _tell()
	spot = way_up(at)
	if spot == Vector3.INF:
		spot = way_up(goal)
	if spot == Vector3.INF: # rock: it bumps its head on it, and goes round
		AudioBus.play_synth_at("impact_metal", global_position, 0.0, 0.4)
		_quake(global_position, 0.35, 16.0)
		_go(Is.LISTEN)
		return
	_go(Is.TELL)
	_left = _tell()
	StrikeZone.disc(get_tree().current_scene, spot, REACH, _left)

func _tell() -> float:
	return TELL * [1.25, 1.0, 0.85][clampi(GameState.difficulty, 0, 2)]

func _breach() -> void:
	breaches += 1
	land = _landing()
	_path = Curve3D.new()
	_path.bake_interval = 0.25
	var over := land - spot
	_path.add_point(spot + Vector3.DOWN * DEPTH)
	_path.add_point(spot, Vector3.DOWN * 3.0, Vector3.UP * APEX * 0.75)
	_path.add_point((spot + land) * 0.5 + Vector3.UP * APEX, -over * 0.28, over * 0.28)
	_path.add_point(land, Vector3.UP * APEX * 0.75, Vector3.DOWN * 3.0)
	_path.add_point(land + Vector3.DOWN * DEPTH)
	_run = DEPTH - 2.5
	StrikeZone.disc(get_tree().current_scene, land, LAND_REACH, (_path.get_baked_length() - DEPTH - _run) / RISE_SPEED)
	_out = false
	_down = false
	state = Is.BREACH
	_show_body(true)
	_pose_body()

## Where it goes down: on the way it was going if there is room, else the nearest side
## there is, else back where it came from.
func _landing() -> Vector3:
	for far: float in [LEAP, LEAP * 0.7]:
		for k in 12:
			var turn := TAU / 12.0 * ceilf(k * 0.5) * (1.0 if k % 2 else -1.0)
			var at := spot + Vector3(_way.x, 0, _way.z).normalized().rotated(Vector3.UP, turn) * far
			if open_at(at) and _clear_over(spot, at):
				return at
	return spot + _way * 0.6

func _clear_over(a: Vector3, b: Vector3) -> bool:
	var mid := (a + b) * 0.5 + Vector3.UP * (APEX + 1.0)
	var space := get_world_3d().direct_space_state
	for leg: Array in [[a + Vector3.UP, mid], [mid, b + Vector3.UP]]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(leg[0], leg[1], 1)):
			return false
	return true

func _tick_breach(delta: float) -> void:
	_run += RISE_SPEED * delta
	_rise = move_toward(_rise, 0.0, delta * 3.0)
	var total := _path.get_baked_length()
	if not _out and _run >= DEPTH:
		_out = true
		_bite(spot, REACH, 1.0)
		_burst(spot, 1.0)
		AudioBus.play_synth_at("borer_roar", spot, 6.0)
		_quake(spot, 0.9, 30.0)
		struck.emit(spot)
	if not _down and _run >= total - DEPTH:
		_down = true
		_bite(land, LAND_REACH, LAND_SHARE)
		_burst(land, 0.7)
		AudioBus.play_synth_at("explosion", land, 0.0, 0.6)
		_quake(land, 0.6, 24.0)
	_pose_body()
	if _run >= total + SEGMENTS * SPACING - DEPTH + 2.0:
		_show_body(false)
		global_position = Vector3(land.x, 0, land.z)
		_go(Is.REST)
		if hp.current_health < hp.max_health * (_hurt_mark - 1.0 / 3.0):
			_hurt_mark -= 1.0 / 3.0
			_left = SULK

## Everybody within `reach` of where it breaks the ground.
func _bite(at: Vector3, reach: float, share: float) -> void:
	for p: Node3D in GameState.players():
		var off := p.global_position - at
		if Vector2(off.x, off.z).length() > reach or off.y > 2.2:
			continue
		var d := p.get_node_or_null("Damageable") as Damageable
		if d:
			d.apply_damage(BITE * share * BITE_TIER[clampi(GameState.difficulty, 0, 2)], self)
		off.y = 0.0
		p.set("velocity", (p.get("velocity") as Vector3) * 0.3 + off.normalized() * 9.0 + Vector3.UP * 7.5)
	var pays: Node = _led_by if _led_t > 0.0 and is_instance_valid(_led_by) else null
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.state == EnemyBase.State.DEAD:
			continue
		var off := e.global_position - at
		if Vector2(off.x, off.z).length() > reach or off.y > 2.2:
			continue
		var where := e.global_position
		# No more than it has: a number over each of six robots is read as one.
		GameState.apply_secondary_damage(e.hp, minf(BITE_ROBOT * share, e.hp.current_health), pays if pays else self, at, true)
		if not e.hp.is_alive():
			fed += 1
			swallowed.emit(e)
			if pays:
				GameState.note_environmental_kill("swallow", where)
			if fed == FED:
				GameState.feed_forward.emit()
	for n in get_tree().get_nodes_in_group("objective_core"):
		var core := n as Node3D
		if Vector2(core.global_position.x - at.x, core.global_position.z - at.z).length() < reach + 1.0:
			var d := core.get_node_or_null("Damageable") as Damageable
			if d:
				GameState.apply_secondary_damage(d, MAST_BITE * share, pays if pays else self, at, true)

## Damageable asks: a blast finds each ring of it on its own, and is meant once.
func modify_incoming_damage(amount: float, _source: Node, origin: Variant) -> float:
	if state != Is.BREACH:
		return 0.0
	if origin == null:
		return amount
	var o: Vector3 = origin
	if _splash[0] == Engine.get_physics_frames() and (_splash[1] as Vector3).is_equal_approx(o):
		return 0.0
	_splash = [Engine.get_physics_frames(), o]
	return amount * (SWALLOW_MULT if in_mouth(o) else 1.0)

func in_mouth(at: Vector3) -> bool:
	return state == Is.BREACH and at.distance_to(_parts[0].global_position - _parts[0].global_basis.z * 1.4) < MOUTH

func _on_damaged(_amount: float, _source: Node) -> void:
	if randf() < 0.3:
		AudioBus.play_synth_at("impact_metal", _parts[0].global_position, -6.0, randf_range(0.5, 0.7))

func _on_died(_source: Node) -> void:
	state = Is.GONE
	_dying = 0.0
	GameState.add_score(SCORE)
	GameState.unlearned.emit()
	GameState.boss_killcam(tr("DEEP LEARNER"))

## It comes apart from the tail up, where it hangs.
func _tick_dying(delta: float) -> void:
	var before := int(_dying / 0.09)
	_dying += delta
	for i in range(before, int(_dying / 0.09)):
		var k := _parts.size() - 1 - i
		if k < 0:
			_show_body(false)
			set_physics_process(false)
			_voice.stop()
			clock.visible = false
			set_process(false)
			return
		if _parts[k].visible and _parts[k].global_position.y > -1.0:
			var at := Node3D.new()
			get_tree().current_scene.add_child(at)
			at.global_position = _parts[k].global_position
			ExplosionFX.detonate(at, 2.4 if k else 5.0)
			get_tree().create_timer(4.0, false).timeout.connect(at.queue_free)
			AudioBus.play_synth_at("explosion", at.global_position, -2.0, 0.8)
		_parts[k].visible = false

func _quake(at: Vector3, how: float, reach: float) -> void:
	for p: Node3D in GameState.players():
		var d := p.global_position.distance_to(at)
		if d < reach and p.has_method("shake"):
			p.call("shake", how * (1.0 - d / reach))

# ---------- what is seen ----------

func _show_body(on: bool) -> void:
	for m in _parts:
		m.visible = on
	for c in _shapes:
		c.disabled = not on

func _pose_body() -> void:
	var total := _path.get_baked_length()
	for i in _parts.size():
		var s := _run - i * SPACING - (0.5 if i else 0.0)
		var in_it := s > 0.4 and s < total - 0.4
		_parts[i].visible = in_it
		_shapes[i].disabled = not in_it
		if not in_it:
			continue
		var at := _path.sample_baked(s)
		var to := _path.sample_baked(minf(total, s + 0.4)) - _path.sample_baked(maxf(0.0, s - 0.4))
		var up := Vector3.FORWARD if absf(to.normalized().y) > 0.97 else Vector3.UP
		_parts[i].global_transform = Transform3D(Basis.looking_at(to, up), at)
		_shapes[i].global_transform = Transform3D(_parts[i].global_basis * Basis(Vector3.RIGHT, PI * 0.5), at)
	_rotor.rotation.z += 0.35
	if _parts[0].visible:
		global_position = _parts[0].global_position # where its damage numbers rise from

func _place_mound() -> void:
	_mound.visible = _rise > 0.03
	_mound.global_position = Vector3(global_position.x, 0.012, global_position.z)
	_mound.global_rotation = Vector3(0, atan2(-_way.x, -_way.z), 0)
	_mound_mat.set_shader_parameter("rise", _rise)
	_mound_mat.set_shader_parameter("shaking", 1.0 if state == Is.TELL else 0.0)
	if state == Is.TELL:
		_mound_mat.set_shader_parameter("strike", Vector4(spot.x, spot.z, REACH, 1.0 - clampf(_left / _tell(), 0.0, 1.0)))
	_dust.emitting = _rise > 0.35 and state != Is.BREACH
	_dust.global_position = _mound.global_position
	_voice.global_position = global_position

func _burst(at: Vector3, big: float) -> void:
	_rim(at, big)
	var p := _sand_spray(int(260 * big), 1.9, 13.0 * big, 24.0, 2.2)
	p.one_shot = true
	p.explosiveness = 0.92
	get_tree().current_scene.add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(4.0, false).timeout.connect(p.queue_free)

## The lip of sand it leaves round the hole, and the hole: both sink back in.
func _rim(at: Vector3, big: float) -> void:
	var root := Node3D.new()
	get_tree().current_scene.add_child(root)
	root.global_position = at
	var lip := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.5
	tm.outer_radius = 3.6
	tm.rings = 28
	tm.ring_segments = 10
	lip.mesh = tm
	lip.material_override = sand
	lip.scale = Vector3(1.0, 0.75, 1.0) * lerpf(0.8, 1.0, big)
	lip.position.y = -0.15
	root.add_child(lip)
	var hole := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(5.2, 5.2)
	hole.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.07, 0.04, 0.02)
	mat.albedo_texture = _puff()
	hole.material_override = mat
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hole.position.y = 0.03
	root.add_child(hole)
	var tw := root.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(lip, "position:y", -1.2, 6.0).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 6.0)
	tw.tween_callback(root.queue_free)

func _sand_spray(n: int, life: float, speed: float, spread: float, size: float = 1.4) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(8, n)
	p.lifetime = life
	p.visibility_aabb = AABB(Vector3(-14, -2, -14), Vector3(28, 20, 28))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	m.emission_ring_axis = Vector3.UP
	m.emission_ring_radius = 2.2
	m.emission_ring_inner_radius = 0.4
	m.emission_ring_height = 0.2
	m.direction = Vector3.UP
	m.spread = spread
	m.initial_velocity_min = speed * 0.35
	m.initial_velocity_max = speed
	m.gravity = Vector3(0, -12.0, 0)
	m.scale_min = 0.4
	m.scale_max = 1.5
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.75))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	m.color_ramp = ramp
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	var mat := StandardMaterial3D.new()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED # dust in the sun: lit from all round
	mat.albedo_color = (sand.albedo_color if sand else Color(0.9, 0.7, 0.45)).lightened(0.12)
	mat.albedo_texture = _puff()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = mat
	p.draw_pass_1 = q
	return p

static var _puff_tex: GradientTexture2D
static func _puff() -> GradientTexture2D:
	if _puff_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.85))
		g.set_color(1, Color(1, 1, 1, 0.0))
		_puff_tex = GradientTexture2D.new()
		_puff_tex.gradient = g
		_puff_tex.fill = GradientTexture2D.FILL_RADIAL
		_puff_tex.fill_from = Vector2(0.5, 0.5)
		_puff_tex.fill_to = Vector2(0.5, 0.0)
		_puff_tex.width = 64
		_puff_tex.height = 64
	return _puff_tex

func _build() -> void:
	_hull = Hull.new()
	_hull.name = "Hull"
	_hull.whose = self
	_hull.collision_layer = 4
	_hull.collision_mask = 0
	_hull.sync_to_physics = false
	_hull.top_level = true
	add_child(_hull)
	var steel := _metal(Color(0.62, 0.63, 0.68), 0.6, 0.42)
	var paint := _metal(Color(1.0, 0.62, 0.08), 0.1, 0.6)
	paint.albedo_texture = null # the plates' own grey made mud of it
	var hot := StandardMaterial3D.new()
	hot.albedo_color = Color(1.0, 0.5, 0.15)
	hot.emission_enabled = true
	hot.emission = Color(1.0, 0.42, 0.1)
	hot.emission_energy_multiplier = 3.0
	var ring_mesh := _ring_mesh(steel, paint, hot)
	for i in SEGMENTS + 1:
		var mi := MeshInstance3D.new()
		mi.name = "Ring%d" % i if i else "Head"
		mi.mesh = ring_mesh if i else _head_mesh(steel, paint, hot)
		mi.top_level = true
		add_child(mi)
		_parts.append(mi)
		# Thinner towards the tail.
		var thin := 1.0 - 0.45 * pow(float(i) / SEGMENTS, 1.6)
		if i:
			mi.scale = Vector3(thin, thin, 1.0)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 1.55 * thin if i else 1.9
		cyl.height = SPACING if i else 2.8
		cs.shape = cyl
		_hull.add_child(cs)
		_shapes.append(cs)
	_rotor = MeshInstance3D.new()
	_rotor.name = "Rotor"
	_rotor.mesh = _rotor_mesh(steel, hot)
	_rotor.position.z = -1.3
	_parts[0].add_child(_rotor)
	_mound = MeshInstance3D.new()
	_mound.name = "Mound"
	var pm := PlaneMesh.new()
	pm.size = Vector2(16, 22)
	pm.subdivide_width = 42
	pm.subdivide_depth = 66
	pm.center_offset = Vector3(0, 0, 5) # most of it is wake
	_mound.mesh = pm
	_mound.top_level = true
	_mound.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mound.custom_aabb = AABB(Vector3(-7, -0.5, -6), Vector3(14, 3, 22))
	_mound_mat = ShaderMaterial.new()
	_mound_mat.shader = MOUND
	if sand:
		_mound_mat.set_shader_parameter("tint", sand.albedo_color)
		_mound_mat.set_shader_parameter("grain", sand.albedo_texture)
		_mound_mat.set_shader_parameter("tile", sand.uv1_scale.x)
	_mound.material_override = _mound_mat
	add_child(_mound)
	_dust = _sand_spray(60, 1.4, 4.4, 50.0)
	_dust.top_level = true
	_dust.emitting = false
	add_child(_dust)
	_voice = AudioStreamPlayer3D.new()
	_voice.top_level = true
	_voice.stream = AudioBus.synth("borer_rumble")
	_voice.unit_size = 9.0
	_voice.max_distance = 70.0
	_voice.volume_db = -60.0
	_voice.bus = "SFX"
	add_child(_voice)
	_voice.play()

static func _metal(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.albedo_texture = load("res://assets/textures/pbr/MetalPlates006/MetalPlates006_1K-JPG_Color.jpg")
	m.normal_enabled = true
	m.normal_texture = load("res://assets/textures/pbr/MetalPlates006/MetalPlates006_1K-JPG_NormalGL.jpg")
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.6
	m.metallic = metal
	m.roughness = rough
	return m

## `parts`: [mesh, transform] by material, in one mesh with a surface for each.
static func _merge(by_mat: Array) -> ArrayMesh:
	var out: ArrayMesh = null
	for pair: Array in by_mat:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part: Array in pair[1]:
			st.append_from(part[0], 0, part[1])
		st.set_material(pair[0])
		out = st.commit(out)
	return out

static func _cyl(front: float, back: float, length: float, sides: int = 20) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = front
	c.bottom_radius = back
	c.height = length
	c.radial_segments = sides
	c.rings = 1
	return c

static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

## Along -Z, as everything here is drawn: a cylinder's own axis is Y.
static func _along(z: float, x: float = 0.0, y: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(x, y, z))

static func _round(k: int, of: int, r: float, z: float) -> Transform3D:
	var b := Basis(Vector3.BACK, TAU * k / of)
	return Transform3D(b, b * Vector3(0, r, 0) + Vector3(0, 0, z))

## A ring of its body: a drum, a collar, ribs, and a lamp line all the way round.
static func _ring_mesh(steel: Material, paint: Material, hot: Material) -> ArrayMesh:
	var a := [[_cyl(1.42, 1.42, SPACING * 0.86), _along(0.0)]]
	var b := [[_cyl(1.55, 1.55, 0.42), _along(-0.3)]]
	var c := [[_cyl(1.46, 1.46, 0.1), _along(0.42)]]
	for k in 8:
		b.append([_box(Vector3(0.34, 0.16, SPACING * 0.62)), _round(k, 8, 1.5, 0.16)])
		a.append([_box(Vector3(0.16, 0.34, 0.26)), _round(k, 8, 1.62, -0.3)])
	return _merge([[steel, a], [paint, b], [hot, c]])

## The shield, with jaws that stand open round it.
static func _head_mesh(steel: Material, paint: Material, hot: Material) -> ArrayMesh:
	var a := [[_cyl(1.5, 1.45, 0.7), _along(1.1)]]
	var b := [[_cyl(1.8, 1.5, 1.7), _along(-0.1)]]
	var c := [[_cyl(1.7, 1.7, 0.08), _along(-0.97)]] # the furnace behind the cutter
	for k in 6:
		# A jaw leans OPEN out from the rim, and its tooth back in.
		var t := _round(k, 6, 1.75 + 0.8 * sin(OPEN), -0.9 - 0.8 * cos(OPEN))
		t.basis = t.basis * Basis(Vector3.RIGHT, OPEN)
		b.append([_box(Vector3(0.95, 0.22, 1.7)), t])
		var tip := _round(k, 6, 1.75 + 1.6 * sin(OPEN) - 0.12, -0.9 - 1.6 * cos(OPEN) - 0.4)
		tip.basis = tip.basis * Basis(Vector3.RIGHT, -PI * 0.5 - 0.35)
		a.append([_cyl(0.02, 0.32, 1.1, 6), tip])
	return _merge([[steel, a], [paint, b], [hot, c]])

## The cutter in its throat.
static func _rotor_mesh(steel: Material, hot: Material) -> ArrayMesh:
	var a := [[_cyl(0.45, 0.62, 0.7), _along(-0.1)]]
	var c := [[_cyl(0.1, 0.32, 0.4, 10), _along(-0.62)]]
	for k in 5:
		a.append([_box(Vector3(0.42, 1.45, 0.24)), _round(k, 5, 0.95, 0.0)])
		for j in 3:
			var t := _round(k, 5, 0.62 + 0.42 * j, -0.32)
			t.basis = t.basis * Basis(Vector3.RIGHT, -PI * 0.5)
			a.append([_cyl(0.02, 0.17, 0.5, 6), t])
	return _merge([[steel, a], [hot, c]])
