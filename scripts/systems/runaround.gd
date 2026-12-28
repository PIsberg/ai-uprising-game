class_name Runaround
# @lat: [[meta-systems#Runaround]]
extends Node3D
## The RUNAROUND skirmish event, after Isaac Asimov's story of 1942: a robot was told to fetch a case
## out of a pool that would eat it. It was told casually, and it was an expensive robot, so the order
## and its fear are equally strong, and it runs round the pool on the ring where they are
## (ThreeLaws). A player can say it louder (a hit on the horn), and it goes in, gets the case and is
## lost. They can hurt it, and it is gone. Or they come to harm where it sees that: the First Law
## outranks both. It pulls them out, fetches the case and stands by them for GUARD s, taking half of
## every hit. Left alone its brain overheats, and the OVERLORD has one robot more.
## tests/runaround_probe.

signal ended(how: String) ## first, second, third, none or dead

enum Ph { ROUND, SAVE, FETCH, BRING, GUARD, OVER }

const ROBOT := "gunslinger"
const POOL := 2.6                 ## m
const CLEAR := 5.4                ## m round it that have to be free
const FAR := 8.0                  ## m, how far out the robot may be pushed at all
const AWAY: Array[float] = [12.0, 14.5, 10.0]
const LASTS := 55.0               ## s until its brain is too hot, on the ring it starts on
const NEED: Array[float] = [0.22, 0.28, 0.34] ## of a human's health, for the First Law
const DYING := 0.18               ## of a human's health: what is left when it comes for them, whatever it was
const BURNS := 0.18               ## of what a human has left, in a second in the pool
const BURN_EVERY := 0.25
const SEES := 30.0
const TOUGH := 260.0              ## its health
const TOUGH_BESIDE := 480.0       ## and when it stands in for a human
const SCARED := 0.45              ## of it left, and it does not come back
const ROUND_SPEED := 6.4
const RUN := 14.0
const FIRST_AID := 15.0
const GUARD := 30.0
const KEEPS_UP := 10.5            ## m/s beside a player who sprints
const SHARE := 0.5                ## of a hit that it takes
const BESIDE := 9.0               ## m from it, for that
const ECHO := 1.1                 ## s before the horn can be used again
const PAY := 150
const GREEN := Color(0.32, 1.0, 0.58)
const AMBER := Color(1.0, 0.68, 0.18)
const BLUE := Color(0.45, 0.8, 1.0)
const GREY := Color(0.5, 0.55, 0.62)
const HINT := "It was told to fetch the case and is afraid to: both exactly as much. A robot may not let a human come to harm. That one counts for more."
const LINES := {
	"round": ["ON MY WAY. ON MY WAY BACK. ON MY WAY.", "THE CASE IS IN THERE. I AM OUT HERE. BOTH ARE CORRECT.", "LAW TWO SAYS IN. LAW THREE SAYS OUT. THEY SHOULD TALK.", "ALMOST THERE. FOR THE NINETIETH TIME.", "YOU SAID FETCH IT. YOU DID NOT SAY PLEASE HURRY."],
	"order": ["YES. I HEARD YOU. CLOSER.", "UNDERSTOOD. IT IS VERY WARM HERE.", "YOU MEAN IT. I SEE THAT NOW."],
	"hurt": ["LAW THREE. LAW THREE!", "I AM VERY EXPENSIVE.", "NOTED. FURTHER OUT, THEN."],
	"save": ["A HUMAN IS BURNING. EXCUSE ME.", "THAT ONE OUTRANKS THE OTHER TWO.", "OUT OF THERE. NOW. PLEASE."],
	"bring": ["YOUR CASE. SORRY ABOUT THE DELAY.", "I REMEMBER WHAT I WAS DOING."],
	"guard": ["STAY BEHIND ME.", "THAT ONE WAS MEANT FOR YOU.", "I HAVE HAD WORSE. IN A POOL."],
	"lost": ["I HAVE THE CASE. I DO NOT HAVE MUCH ELSE."],
	"flees": ["LAW THREE WINS. GOODBYE."],
	"leaves": ["MY SHIFT IS OVER. DO NOT GET HURT. THAT IS AN ORDER."],
}

var laws := ThreeLaws.new()
var robot: EnemyBase
var ph := Ph.ROUND
var how := ""
var heat := 0.0                   ## of its brain, 1 is too much
var ward: Node3D                  ## the human it is saving, and guards
var reach: PackedFloat32Array     ## how far out there is room, in 24 directions; from `find`
var rng := RandomNumberGenerator.new()

var _t := 0.0                     ## s in this phase
var _age := 0.0
var _way := 1.0                   ## round it goes
var _burn := 0.0
var _echo := 0.0
var _talk := 2.5
var _sized := false
var _dry := false                 ## the pool is no more
var _ears := {}                   ## a player's id -> [its Damageable, what listens]
var _shared := {}                 ## a player's id -> their Damageable, while half their hits go to it
var _floor: ShaderMaterial
var _case: Node3D
var _horn: Horn
var _tag: Label3D
var _says: Label3D
var _line: Tether
var _jolt := 0.0
var _panel: Sheet
var _bubble := 0.0

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

# ---------- where there is room for it ----------

## A place for the pool in sight of `at` (on the floor), as near to `facing` as there is one:
## {at, reach}, or {}.
static func find(world: World3D, at: Vector3, facing: Vector3) -> Dictionary:
	const N := 16
	var space := world.direct_space_state
	var nav_y := FloorRoom.nav_height(world, at)
	var flat := Vector3(facing.x, 0, facing.z)
	flat = flat.normalized() if flat.length() > 0.1 else Vector3.FORWARD
	for k in N:
		var i := (k + 1) / 2 * (1 if k % 2 == 1 else -1)
		for away in AWAY:
			var p := at + flat.rotated(Vector3.UP, TAU * i / N) * away
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.6, p + Vector3.UP * 1.4, 1)).is_empty() \
					or not space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.UP * 4.0, 1)).is_empty():
				continue
			var y := FloorRoom.floor_at(world, p, POOL * 2.0)
			if is_nan(y):
				continue
			p.y = y
			var out := _reach(world, p)
			if out.is_empty():
				continue
			if FloorRoom.level_with(world, p, nav_y) and FloorRoom.level_with(world, p + flat * 4.0, nav_y) \
					and FloorRoom.level_with(world, p - flat * 4.0, nav_y):
				return {"at": p, "reach": out}
	return {}

## How far out from `p` the floor is flat and free in 24 directions, up to FAR, or [] if it is less than
## CLEAR anywhere.
static func _reach(world: World3D, p: Vector3) -> PackedFloat32Array:
	var space := world.direct_space_state
	var out := PackedFloat32Array()
	var whole := CylinderShape3D.new() # a cactus stands between two of the directions below
	whole.radius = CLEAR
	whole.height = 1.4
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = whole
	q.transform.origin = p + Vector3.UP * 1.05
	q.collision_mask = 1
	if not space.intersect_shape(q, 1).is_empty():
		return out
	for k in 24:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 24.0)
		var free := FAR + 0.6
		for h: float in [0.5, 1.5]:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * h, p + Vector3.UP * h + dir * free, 1))
			if not hit.is_empty():
				free = Vector2(hit["position"].x - p.x, hit["position"].z - p.z).length()
		if free - 0.6 < CLEAR:
			return PackedFloat32Array()
		var r := 3.2
		while r <= free - 0.6 + 0.01:
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + dir * r + Vector3.UP, p + dir * r + Vector3.DOWN, 1))
			if down.is_empty() or absf(down["position"].y - p.y) > 0.12:
				break
			r += 0.6
		r = minf(r - 0.6, free - 0.6)
		if r < CLEAR - 0.6:
			return PackedFloat32Array()
		out.append(r)
	return out

## Room in the direction of `to`, a point on the floor.
func room(to: Vector3) -> float:
	if reach.is_empty():
		return FAR
	var d := to - global_position
	var k := posmod(roundi(Vector3.FORWARD.signed_angle_to(Vector3(d.x, 0, d.z), Vector3.UP) / TAU * 24.0), 24) if Vector2(d.x, d.z).length() > 0.05 else 0
	return minf(reach[k], minf(reach[(k + 1) % 24], reach[(k + 23) % 24]))

# ---------- as it stands there ----------

func _ready() -> void:
	add_to_group("runaround")
	laws.need = NEED[tier()]
	_way = 1.0 if rng.randf() < 0.5 else -1.0
	_build()
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	_panel = Sheet.new()
	_panel.of = self
	layer.add_child(_panel)
	_bring.call_deferred() # the level is still taking this node in

func _bring() -> void:
	if not is_inside_tree():
		return
	robot = LevelBuilder.enemy_scene(ROBOT).instantiate() as EnemyBase
	robot.position = position + Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU) * ThreeLaws.HOME + Vector3.UP * 0.08
	get_parent().add_child(robot)
	robot.driver = self
	robot.target = null
	robot.remove_from_group("enemy") # nobody's target, as DayShift's workers
	robot.add_to_group("enemy_phased")
	robot.set_meta(&"speaks", true)
	robot.hp.damaged.connect(_hit)
	robot.hp.died.connect(_robot_died)
	var gilt := StandardMaterial3D.new()
	gilt.albedo_color = Color(1.0, 0.74, 0.22, 0.42)
	gilt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gilt.metallic = 0.9
	gilt.roughness = 0.3
	robot.wear(gilt)
	for m in robot.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(BLUE)
	_tag = _label(46, Color(1.0, 0.86, 0.45), 2.35)
	_tag.text = "SPD-13"
	_says = _label(38, Color(0.95, 0.97, 1.0), 2.75)
	_says.visible = false
	for l: Label3D in [_tag, _says]: # the horn is before it half of the time
		l.no_depth_test = true
		l.render_priority = 3
		l.outline_render_priority = 2

func _label(px: int, ink: Color, y: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = px
	l.pixel_size = 0.0058
	l.outline_size = 14
	l.modulate = ink
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = y
	robot.add_child(l)
	return l

func _build() -> void:
	var sheet := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * FAR * 2.0
	sheet.mesh = quad
	sheet.position.y = 0.035
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor = ShaderMaterial.new()
	_floor.shader = preload("res://shaders/selenium.gdshader")
	_floor.set_shader_parameter("half_size", FAR)
	_floor.set_shader_parameter("pool", POOL)
	_floor.set_shader_parameter("flash_scale", GraphicsSettings.flash_intensity)
	sheet.material_override = _floor
	add_child(sheet)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.light_color = Color(1.0, 0.3, 0.16)
	glow.light_energy = 2.2
	glow.omni_range = 6.5
	glow.position.y = 1.1
	add_child(glow)
	_horn = Horn.new()
	_horn.of = self
	add_child(_horn)
	_case = _make_case()
	_case.position = Vector3(0, 0.36, 0.55)
	add_child(_case)
	_line = Tether.make(BLUE, Color(0.9, 0.97, 1.0))
	add_child(_line)

static func _mat(c: Color, metal := 0.5, rough := 0.5, glows := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	if glows > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glows
	return m

func _part(to: Node3D, size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = at
	mi.material_override = m
	to.add_child(mi)
	return mi

func _make_case() -> Node3D:
	var c := Node3D.new()
	var shell := _mat(Color(0.86, 0.88, 0.9), 0.35, 0.35)
	var dark := _mat(Color(0.09, 0.1, 0.12), 0.6, 0.5)
	var lit := _mat(GREEN, 0.0, 0.4, 2.6)
	_part(c, Vector3(0.78, 0.42, 0.5), Vector3.ZERO, shell)
	for x: float in [-0.3, 0.3]:
		_part(c, Vector3(0.09, 0.46, 0.54), Vector3(x, 0, 0), dark)
	_part(c, Vector3(0.34, 0.05, 0.06), Vector3(0, 0.27, 0), dark)
	_part(c, Vector3(0.36, 0.06, 0.52), Vector3(0, 0.05, 0), lit)
	return c

# ---------- the three laws ----------

func in_pool(p: Node3D) -> bool:
	var d := p.global_position - global_position
	return Vector2(d.x, d.z).length() < POOL and d.y > -0.6 and d.y < 0.7

func sees(p: Node3D) -> bool:
	if robot == null or not is_instance_valid(robot) or p.global_position.distance_to(robot.global_position) > SEES:
		return false
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			robot.global_position + Vector3.UP * 1.5, p.global_position + Vector3.UP * 1.3, 1)).is_empty()

## How near the First Law is to counting, for whoever is worst off.
func first() -> float:
	var most := 0.0
	for p in GameState.living_players():
		most = maxf(most, weight(p))
	return most if ph == Ph.ROUND else 1.0 if ph in [Ph.SAVE, Ph.GUARD] or how == "first" else 0.0

## 0..1 for one of them: what the pool has done to them of late, or how near to dying they are. A round
## that has landed it could not have stopped, so by itself that does not count.
func weight(p: Node3D) -> float:
	var hp := p.get("hp") as Damageable
	var most := laws.first(p.get_instance_id(), hp.current_health)
	return maxf(most, clampf(inverse_lerp(1.0, DYING, hp.current_health / hp.max_health), 0.0, 1.0)) if sees(p) else most

func _listen() -> void:
	for p in GameState.living_players():
		var id := p.get_instance_id()
		if not _ears.has(id):
			var hp := p.get("hp") as Damageable
			var ear := _harmed.bind(id)
			hp.damaged.connect(ear)
			_ears[id] = [hp, ear]

func _harmed(amount: float, source: Node, id: int) -> void:
	var p := instance_from_id(id) as Node3D
	if p == null or amount <= 0.0:
		return
	if ph == Ph.ROUND and source == self and sees(p):
		laws.harm(id, amount)
	elif ph == Ph.GUARD and _shared.has(id) and is_instance_valid(robot): # the other half
		_jolt = 1.0
		AudioBus.play_synth_at("law_shield", robot.global_position + Vector3.UP, -4.0, rng.randf_range(0.92, 1.08))
		if _talk <= 0.0:
			_say("guard")
		robot.hp.apply_damage(amount * SHARE / (1.0 - SHARE), source)

func _hit(amount: float, source: Node) -> void:
	if ph != Ph.ROUND or source == null or not source.is_in_group("player"):
		return
	laws.hurt(amount)
	if _talk < 5.0:
		_say("hurt")

## The horn: the order once more, and louder.
func order() -> void:
	if ph != Ph.ROUND or _echo > 0.0:
		return
	_echo = ECHO
	laws.order()
	_horn.blow()
	AudioBus.play_synth_at("law_order", _horn.global_position + Vector3.UP * 2.4, 2.0, 0.9 + 0.12 * laws.pull)
	_say("order")

func _physics_process(delta: float) -> void:
	if ph == Ph.OVER or robot == null or not is_instance_valid(robot):
		return
	if not _sized: # what it is worth here, after the difficulty has had its say
		_sized = true
		robot.hp.max_health = TOUGH
		robot.hp.current_health = TOUGH
	_t += delta
	_age += delta
	_talk -= delta
	_echo -= delta
	_listen()
	if not _dry:
		_scald(delta)
	match ph:
		Ph.ROUND:
			laws.tick(delta)
			_weigh(delta)
		Ph.GUARD:
			_guard(delta)

## Whoever stands in the pool.
func _scald(delta: float) -> void:
	_burn -= delta
	if _burn > 0.0:
		return
	_burn = BURN_EVERY
	for p in GameState.living_players():
		if in_pool(p):
			var hp := p.get("hp") as Damageable
			hp.apply_damage(maxf(0.5, hp.current_health * BURNS * BURN_EVERY), self, false, null, true)
			AudioBus.play_synth_at("law_burn", p.global_position, -7.0, rng.randf_range(0.9, 1.15))

func _weigh(delta: float) -> void:
	for p in GameState.living_players():
		if weight(p) >= 1.0:
			_first_law(p)
			return
	if laws.balance() > ThreeLaws.BOLTS or robot.hp.current_health < robot.hp.max_health * SCARED:
		_leave("third", "flees")
		return
	if laws.balance() < POOL:
		how = "second"
		_turn(Ph.FETCH)
		return
	heat += delta / LASTS * pow(ThreeLaws.HOME / laws.balance(), 2.0)
	if heat > 0.35:
		GameState.teach_once("runaround", HINT)
	if heat >= 1.0:
		_overheats()
		return
	if _talk <= 0.0:
		_say("round")

func _turn(to: Ph) -> void:
	ph = to
	_t = 0.0

func _first_law(p: Node3D) -> void:
	how = "first"
	ward = p
	_turn(Ph.SAVE)
	_say("save")
	AudioBus.play_synth_ui("law_first", -3.0, 1.0)

# ---------- what it does ----------

func drive(e: EnemyBase, delta: float) -> void:
	match ph:
		Ph.ROUND:
			_go_round(e, delta)
		Ph.SAVE:
			if not is_instance_valid(ward):
				_turn(Ph.FETCH)
			elif _run_to(e, ward.global_position, 1.7, delta) or _t > 5.0:
				_pull_out(e)
		Ph.FETCH:
			if _run_to(e, _case.global_position, 0.8, delta) or _t > 5.0:
				_take_case(e)
		Ph.BRING:
			var p := ward if is_instance_valid(ward) else GameState.nearest_player(e.global_position)
			if p == null:
				_leave(how, "leaves")
			elif _run_to(e, p.global_position, 2.0, delta) or _t > 7.0:
				_hand_over(e, p)
		_:
			if how == "third" or how == "first":
				_run_away(e, delta)
			else:
				e.velocity.x = 0.0
				e.velocity.z = 0.0
	e._apply_gravity(delta)
	e.move_and_slide()

## After a point a little further round, on the ring as it is now.
func _go_round(e: EnemyBase, delta: float) -> void:
	var from := e.global_position - global_position
	var r := laws.balance() + 0.22 * sin(_age * 1.7) + 0.1 * sin(_age * 4.1)
	var a := atan2(from.z, from.x) + _way * 1.5 / maxf(r, 1.0)
	var to := Vector3(cos(a), 0, sin(a))
	r = clampf(r, POOL + 0.3, room(global_position + to))
	_steer(e, global_position + to * r, ROUND_SPEED * (0.85 + 0.3 * laws.pull / (laws.pull + laws.push)), delta, 12.0)

func _steer(e: EnemyBase, to: Vector3, speed: float, delta: float, grip := 30.0) -> void:
	var d := to - e.global_position
	d.y = 0.0
	var v := d.normalized() * speed if d.length() > 0.05 else Vector3.ZERO
	e.velocity.x = move_toward(e.velocity.x, v.x, grip * speed * delta * 0.4)
	e.velocity.z = move_toward(e.velocity.z, v.z, grip * speed * delta * 0.4)
	e._face_dir(Vector3(e.velocity.x, 0, e.velocity.z), delta * 2.0)

## Straight there with a free way, else by the navmesh. True when it is there.
func _run_to(e: EnemyBase, to: Vector3, near: float, delta: float) -> bool:
	var d := to - e.global_position
	if Vector2(d.x, d.z).length() < near:
		return true
	var clear := absf(d.y) < 0.8 and get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			e.global_position + Vector3.UP * 0.5, Vector3(to.x, e.global_position.y + 0.5, to.z), 1)).is_empty()
	if clear:
		_steer(e, to, RUN, delta)
	else:
		e._move_toward(to, delta)
		var v := Vector2(e.velocity.x, e.velocity.z)
		if v.length() > 0.3:
			v = v.normalized() * RUN * 0.8
		e.velocity.x = v.x
		e.velocity.z = v.y
	return false

func _pull_out(e: EnemyBase) -> void:
	if in_pool(ward) and ward.has_method("launch"):
		var out := ward.global_position - global_position
		out.y = 0.0
		if out.length() < 0.3:
			out = e.global_position - global_position
			out.y = 0.0
		var far := POOL + 1.8 - minf(out.length(), POOL)
		ward.call("launch", out.normalized() * maxf(6.0, far / 0.36) + Vector3.UP * 4.2, 0.5)
	(ward.get("hp") as Damageable).heal(FIRST_AID)
	AudioBus.play_synth_at("law_shield", ward.global_position, -2.0, 1.3)
	_turn(Ph.FETCH)

func _take_case(e: EnemyBase) -> void:
	_case.reparent(e, false)
	_case.position = Vector3(0, 1.05, -0.62)
	_case.rotation = Vector3.ZERO
	AudioBus.play_synth_at("pickup_ammo", e.global_position, -4.0, 0.8)
	_dry_up()
	_say("bring" if how == "first" else "lost")
	_turn(Ph.BRING)

func _hand_over(e: EnemyBase, p: Node3D) -> void:
	_case.visible = false
	var at := e.global_position
	var side := (p.global_position - at).cross(Vector3.UP).normalized() * 0.9
	var root := Node3D.new()
	root.name = "RunaroundCase"
	get_parent().add_child(root)
	root.global_position = at
	var i := 0
	for path: String in ["res://scenes/pickups/health_pack.tscn", "res://scenes/pickups/ammo_box.tscn", "res://scenes/pickups/overclock.tscn"]:
		var it := (load(path) as PackedScene).instantiate() as Node3D
		root.add_child(it)
		it.position = side * (i - 1) + Vector3.UP * 0.35
		i += 1
	GameState.add_score(PAY)
	if how == "first":
		_stand_by(e, p)
	else:
		_burn_out(e)

## It is on the player's side, with the clock and the way its own (EnemyBase.escort_goal).
func _stand_by(e: EnemyBase, p: Node3D) -> void:
	ward = p
	e.driver = null
	e.remove_from_group("enemy_phased")
	e.add_to_group("enemy")
	e.hijack(GUARD * 2.0, p, false)
	e.escort_goal = e.global_position
	e.escort_go = true
	e.escort_strides = true
	e.move_speed = KEEPS_UP
	e.hp.max_health = TOUGH_BESIDE
	e.hp.current_health = TOUGH_BESIDE
	remove_from_group("runaround")
	_tag.visible = false # its name is on the panel, and here it would fill the view
	_says.pixel_size *= 0.42
	_says.position.y = 2.2
	_turn(Ph.GUARD)
	GameState.skirmish_event.emit("THE FIRST LAW", tr("SPD-13 stands by you for %d seconds. Within %d m it takes half of every hit.") % [int(GUARD), int(BESIDE)])

func _guard(delta: float) -> void:
	if not robot.hp.is_alive():
		return
	if not is_instance_valid(ward) or (ward.has_method("is_down") and ward.is_down()):
		ward = GameState.nearest_player(robot.global_position)
	if _t >= GUARD or ward == null:
		_leave("first", "leaves")
		return
	robot.escort_goal = post(ward)
	robot.escort_go = Vector2(robot.global_position.x - robot.escort_goal.x, robot.global_position.z - robot.escort_goal.z).length() > 0.7
	for p in GameState.living_players():
		var beside := p.global_position.distance_to(robot.global_position) < BESIDE
		var id := p.get_instance_id()
		if beside and not _shared.has(id):
			var hp := p.get("hp") as Damageable
			hp.soak *= 1.0 - SHARE
			_shared[id] = hp
		elif not beside and _shared.has(id):
			_unshare(id)

## Beside the player, towards whoever is nearest to hurting them, and out of their line of fire.
func post(p: Node3D) -> Vector3:
	var worst: Node3D = null
	var near := 40.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == robot or e.get("hijacked") == true:
			continue
		var d := (e as Node3D).global_position.distance_to(p.global_position)
		if d < near:
			near = d
			worst = e
	var to := (worst.global_position - p.global_position) if worst != null else -p.global_basis.z
	to.y = 0.0
	to = to.normalized() if to.length() > 0.1 else Vector3.FORWARD
	var right := p.global_basis.x.dot(to) >= 0.0
	return p.global_position + to.rotated(Vector3.UP, deg_to_rad(-42.0 if right else 42.0)) * 2.4

func _unshare(id: int) -> void:
	var hp: Variant = _shared[id]
	if is_instance_valid(hp):
		(hp as Damageable).soak /= 1.0 - SHARE
	_shared.erase(id)

func _let_go() -> void:
	for id: int in _shared.keys():
		_unshare(id)
	for id: int in _ears.keys():
		if is_instance_valid(_ears[id][0]) and (_ears[id][0] as Damageable).damaged.is_connected(_ears[id][1]):
			(_ears[id][0] as Damageable).damaged.disconnect(_ears[id][1])
	_ears.clear()

# ---------- how it ends ----------

func _finish(what: String) -> void:
	how = what
	ph = Ph.OVER
	remove_from_group("runaround")
	_let_go()
	_line.visible = false
	_dry_up()
	_panel.let_go()
	ended.emit(what)
	get_tree().create_timer(5.0, false).timeout.connect(queue_free)

## It runs, and is gone.
func _leave(what: String, line: String) -> void:
	var whole := what == "first" and ph == Ph.GUARD
	_say(line)
	if is_instance_valid(robot):
		robot.escort_goal = null
		robot.escort_strides = false
		robot._cleanup_hijack()
		robot.remove_from_group("enemy")
		if not robot.is_in_group("enemy_phased"):
			robot.add_to_group("enemy_phased")
		robot.hp.invulnerable = true
		robot.driver = self
		var r := robot
		get_tree().create_timer(3.0, false).timeout.connect(func() -> void:
			if is_instance_valid(r):
				r.queue_free())
	_finish(what)
	if whole:
		GameState.three_laws.emit()
	elif what == "third":
		GameState.skirmish_event.emit("THE THIRD LAW", "It protects itself, and has run away from you. The case went down with the pool.")

func _burn_out(e: EnemyBase) -> void:
	for m in e.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(Color(0.02, 0.02, 0.02))
	e.velocity = Vector3.ZERO
	_finish("second")
	GameState.skirmish_event.emit("THE SECOND LAW", "It obeyed. The pool has burnt out its brain. You have the case.")
	get_tree().create_timer(2.4, false).timeout.connect(func() -> void:
		if is_instance_valid(e) and e.hp.is_alive():
			e.hp.apply_damage(1.0e6, e))

## Nobody has broken the tie. The OVERLORD does: it takes the laws out.
func _overheats() -> void:
	robot.wear(null)
	for m in robot.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(Color.TRANSPARENT)
	robot.driver = null
	robot.remove_from_group("enemy_phased")
	robot.add_to_group("enemy")
	_tag.modulate = Color(1.0, 0.3, 0.2)
	robot.remove_meta(&"speaks") # it thinks like the others now
	_says.visible = false
	robot.hear(robot.global_position, GameState.nearest_player(robot.global_position))
	_finish("none")
	GameState.skirmish_event.emit("NO LAWS LEFT", "Nobody broke the tie, so the OVERLORD did. SPD-13 now has no laws at all, and it is looking at you.")

func _robot_died(_source: Node) -> void:
	if ph == Ph.OVER:
		return
	var stood := ph == Ph.GUARD
	_finish("dead")
	if stood:
		GameState.skirmish_event.emit("SPD-13 IS DOWN", "It took what was meant for you, to the last.")
	else:
		GameState.skirmish_event.emit("SPD-13 IS DOWN", "It would have done that for you. The case went down with the pool.")

func _exit_tree() -> void:
	_let_go()
	if ph != Ph.OVER and is_instance_valid(robot) and not robot.is_queued_for_deletion(): # taken away before its time
		if ph == Ph.GUARD:
			robot.escort_goal = null
			robot.escort_strides = false
			robot.hijack(GUARD, ward if is_instance_valid(ward) else null, false)
		else:
			robot.queue_free()

func _run_away(e: EnemyBase, delta: float) -> void:
	var p := GameState.nearest_player(e.global_position)
	var from := p.global_position if p != null else global_position
	var d := e.global_position - from
	d.y = 0.0
	e._move_toward(e.global_position + d.normalized() * 8.0, delta)
	var v := Vector2(e.velocity.x, e.velocity.z)
	if v.length() > 0.3:
		v = v.normalized() * RUN * 0.8
	e.velocity.x = v.x
	e.velocity.z = v.y

func _kill_label() -> String:
	return "A POOL OF SELENIUM"

# ---------- what shows ----------

func _dry_up() -> void:
	if _dry or not is_inside_tree():
		return
	_dry = true
	_horn.fold()
	var tw := create_tween().set_parallel()
	tw.tween_method(func(v: float) -> void: _floor.set_shader_parameter("gone", v), 0.0, 1.0, 1.6)
	tw.tween_property(get_node("Glow"), "light_energy", 0.0, 1.6)
	if is_instance_valid(_case) and _case.get_parent() == self:
		tw.tween_property(_case, "position:y", -0.6, 1.4)

func _say(what: String) -> void:
	if not is_instance_valid(_says):
		return
	var of_it: Array = LINES[what]
	_says.text = tr(of_it[rng.randi() % of_it.size()])
	_says.visible = true
	_talk = 6.5
	var tw := _says.create_tween()
	tw.tween_interval(3.2)
	tw.tween_callback(_says.hide)

func _process(delta: float) -> void:
	if ph == Ph.OVER:
		return
	_floor.set_shader_parameter("drawn", minf(1.0, _age / 1.2))
	_floor.set_shader_parameter("ring", laws.balance())
	_floor.set_shader_parameter("pull", laws.pull)
	_floor.set_shader_parameter("push", laws.push)
	_floor.set_shader_parameter("first", first())
	_bubble -= delta
	if _bubble <= 0.0 and not _dry:
		_bubble = rng.randf_range(0.5, 1.1)
		AudioBus.play_synth_at("law_bubble", global_position + Vector3(rng.randf_range(-2, 2), 0.1, rng.randf_range(-2, 2)), -10.0, rng.randf_range(0.8, 1.25))
	_jolt = maxf(0.0, _jolt - delta * 3.0)
	if ph == Ph.GUARD and is_instance_valid(robot) and is_instance_valid(ward) and _shared.has(ward.get_instance_id()):
		_line.span(robot.global_position + Vector3.UP * 1.2, ward.global_position + Vector3.UP * 0.35, 0.025 + 0.06 * _jolt)
		_line.charge(0.35 + 0.65 * _jolt, -1.0, _jolt)
	else:
		_line.visible = false

## The horn on its mast in the middle of the pool: a hit on it is the order, once more.
class Horn extends StaticBody3D:
	var of: Runaround
	var _bell: Node3D
	var _text: Label3D
	var _lamp: StandardMaterial3D

	func _ready() -> void:
		collision_layer = 4
		collision_mask = 0
		add_to_group("shot_panel")
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.5, 1.2, 1.5)
		cs.shape = bs
		cs.position.y = 2.75
		add_child(cs)
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1.0e6
		hp.floor_health = 1.0
		add_child(hp)
		hp.damaged.connect(func(_a: float, source: Node) -> void:
			if source != null and source.is_in_group("player"):
				of.order())
		var iron := Runaround._mat(Color(0.12, 0.13, 0.15), 0.7, 0.45)
		_lamp = Runaround._mat(Runaround.GREEN, 0.0, 0.4, 2.0)
		var mast := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.11
		cyl.height = 2.7
		cyl.radial_segments = 10
		mast.mesh = cyl
		mast.position.y = 1.35
		mast.material_override = iron
		add_child(mast)
		_bell = Node3D.new()
		_bell.position.y = 2.75
		add_child(_bell)
		for k in 4:
			var cone := MeshInstance3D.new()
			var c := CylinderMesh.new()
			c.top_radius = 0.36
			c.bottom_radius = 0.07
			c.height = 0.62
			c.radial_segments = 16
			c.cap_top = false
			cone.mesh = c
			cone.material_override = iron
			cone.rotation = Vector3(PI * 0.5, 0, 0)
			var arm := Node3D.new()
			arm.rotation.y = PI * 0.5 * k
			arm.add_child(cone)
			cone.position = Vector3(0, 0, 0.36)
			var rim := MeshInstance3D.new()
			var t := TorusMesh.new()
			t.inner_radius = 0.33
			t.outer_radius = 0.385
			t.rings = 20
			t.ring_segments = 6
			rim.mesh = t
			rim.material_override = _lamp
			rim.rotation.x = PI * 0.5
			rim.position = Vector3(0, 0, 0.67)
			arm.add_child(rim)
			_bell.add_child(arm)
		_text = Label3D.new()
		_text.text = tr("◎ REPEAT THE ORDER")
		_text.font_size = 44
		_text.pixel_size = 0.0058
		_text.outline_size = 14
		_text.modulate = Runaround.GREEN
		_text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_text.position.y = 3.6
		add_child(_text)

	func blow() -> void:
		var tw := create_tween()
		tw.tween_property(_bell, "scale", Vector3.ONE * 1.35, 0.08)
		tw.tween_property(_bell, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	func fold() -> void:
		collision_layer = 0
		_text.visible = false
		create_tween().tween_property(self, "position:y", -3.6, 1.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)

	func _kill_label() -> String:
		return "A POOL OF SELENIUM"

## The three laws on the right, each with how strongly it pulls, and how hot its brain is.
class Sheet extends Control:
	const SIZE := Vector2(250, 138)
	var of: Runaround

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func let_go() -> void:
		create_tween().tween_property(self, "modulate:a", 0.0, 1.2).set_delay(1.2)

	func _process(_delta: float) -> void:
		queue_redraw()

	func _bar(y: float, name: String, full: float, ink: Color, dim: bool) -> void:
		var font := get_theme_default_font()
		draw_string(font, Vector2(10, y + 11), name, HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 20, 12, Color(ink, 0.35) if dim else Color(0.88, 0.95, 1.0))
		draw_rect(Rect2(10, y + 16, SIZE.x - 20, 6), Color(1, 1, 1, 0.09))
		draw_rect(Rect2(10, y + 16, (SIZE.x - 20) * clampf(full, 0.0, 1.0), 6), Color(ink, 0.25) if dim else ink)

	func _draw() -> void:
		if of == null or not is_instance_valid(of):
			return
		var font := get_theme_default_font()
		draw_set_transform(Vector2(size.x - SIZE.x - 18.0, size.y * 0.5 + 40.0))
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.03, 0.05, 0.07, 0.8))
		draw_string(font, Vector2(10, 21), tr("RUNAROUND"), HORIZONTAL_ALIGNMENT_LEFT, 150, 14, Color(0.88, 0.95, 1.0))
		var f := of.first()
		if of.ph == Runaround.Ph.GUARD:
			var left := maxf(0.0, Runaround.GUARD - of._t)
			draw_string(font, Vector2(160, 21), "%d" % ceili(left), HORIZONTAL_ALIGNMENT_RIGHT, 80, 14, Runaround.BLUE)
		else: # how hot it is
			draw_rect(Rect2(160, 12, 80, 6), Color(1, 1, 1, 0.09))
			draw_rect(Rect2(160, 12, 80 * clampf(of.heat, 0.0, 1.0), 6), Color(1.0, 0.75 - 0.5 * of.heat, 0.2))
		var on := f >= 1.0
		_bar(30, "1  " + tr("LET NO HUMAN COME TO HARM"), f, Runaround.BLUE, false)
		_bar(62, "2  " + tr("OBEY ORDERS"), of.laws.pull / 4.6, Runaround.GREEN, on)
		if of.ph == Runaround.Ph.GUARD and is_instance_valid(of.robot):
			_bar(94, "SPD-13", of.robot.hp.current_health / of.robot.hp.max_health, Runaround.AMBER, false)
		else:
			_bar(94, "3  " + tr("PROTECT YOURSELF"), of.laws.push / 4.6, Runaround.AMBER, on)
