class_name DreamLift
# @lat: [[level-system#The Lift That Dreams]]
extends Node3D
## A lift that remembers one floor and makes up the rest. Its doors open on the same break
## room (DreamRoom) every time, and one thing in it is hallucinated, or nothing is. Shoot
## the thing, or get back in. Being wrong brings robots, missing one costs a floor. On the
## last floor everything is made up but one thing.
##
## It never moves. There are two cabs, the one in the level and one like it `stage` metres
## behind its back where the room stands, and who is in the lift changes from one to the
## other while the doors are shut.
##
## Def key `dream_lift` builds it (level_builder `_build_dream_lift`), the task type of the
## same name starts it. tests/dream_lift_probe.

signal opened(floor_no: int)
signal answered(right: bool, key: String)
signal arrived

enum Is { SHUT, WAITING, RIDING, ROOM, DONE }

const FLOORS := 7
const RIDE := 3.6          ## s from the doors' closing to their opening
const SWAP := 1.5          ## s into it, when the doors are shut, the floor changes
const STAY := 0.9          ## s everybody has to be in before it leaves
const QUIET := 0.6         ## s after an answer in which a shot is not another
const HINT := 45.0         ## s on a clean floor until what is made up gives itself away
const GUARDS: Array[int] = [0, 0, 1, 2, 2, 3, 3] ## robots a floor comes with
const CREW: Array[String] = ["vacuum", "roller", "optic", "skitter", "android"]
const FAR := 42.0          ## m the players see while they ride: the level is behind the wall

const AMBER := Color(1.0, 0.75, 0.35)
const GREEN := Color(0.45, 1.0, 0.62)
const RED := Color(1.0, 0.36, 0.26)
const TEACH := "THE LIFT REMEMBERS ONE FLOOR AND MAKES UP THE REST. Shoot what is made up. If nothing is, get back in."

## A lift cab with its doors at +z.
class Cab:
	extends Node3D
	const WIDE := 1.6      ## half of it inside
	const WAY := 0.86      ## half its doorway
	const HIGH := 2.9
	var open := 0.0
	var want := 0.0
	var leaves: Array[StaticBody3D] = []
	var inside: Label3D    ## over the doors, for who is in it
	var outside: Label3D   ## and for who stands before it
	var lamp: OmniLight3D

	func build() -> void:
		var steel := StandardMaterial3D.new()
		steel.albedo_color = Color(0.4, 0.42, 0.42)
		steel.metallic = 0.7
		steel.roughness = 0.38
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.13, 0.15, 0.15)
		dark.roughness = 0.6
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = Color(1.0, 0.94, 0.8)
		var trim := StandardMaterial3D.new()
		trim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		trim.albedo_color = AMBER * 0.8
		var hull := StaticBody3D.new()
		hull.name = "Hull"
		hull.collision_layer = 1
		hull.collision_mask = 0
		hull.add_to_group("surf_metal")
		hull.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
		add_child(hull)
		_wall(hull, Vector3(WIDE * 2 + 0.4, 0.06, WIDE * 2 + 0.4), Vector3(0, 0.0, 0), dark)
		_wall(hull, Vector3(WIDE * 2 + 0.4, 0.2, WIDE * 2 + 0.4), Vector3(0, HIGH + 0.1, 0), dark)
		_wall(hull, Vector3(WIDE * 2 + 0.4, HIGH, 0.2), Vector3(0, HIGH * 0.5, -WIDE - 0.1), steel)
		for s: float in [-1.0, 1.0]:
			_wall(hull, Vector3(0.2, HIGH, WIDE * 2), Vector3(s * (WIDE + 0.1), HIGH * 0.5, 0), steel)
			_wall(hull, Vector3(WIDE + 0.2 - WAY, HIGH, 0.2), Vector3(s * (WIDE + 0.2 + WAY) * 0.5, HIGH * 0.5, WIDE + 0.1), steel)
			_box(hull, Vector3(0.05, 2.4, 0.03), Vector3(s * (WAY + 0.03), 1.2, WIDE + 0.21), trim)
			_box(hull, Vector3(0.06, 0.06, WIDE * 1.7), Vector3(s * (WIDE - 0.09), 1.0, 0), dark) # a rail
			var leaf := StaticBody3D.new()
			leaf.collision_layer = 1
			leaf.collision_mask = 0
			leaf.add_to_group("surf_metal")
			_wall(leaf, Vector3(WAY + 0.02, 2.4, 0.08), Vector3.ZERO, steel)
			_box(leaf, Vector3(0.03, 2.4, 0.085), Vector3(-s * WAY * 0.5, 0, 0), dark)
			add_child(leaf)
			leaves.append(leaf)
		_wall(hull, Vector3(WAY * 2, HIGH - 2.4, 0.2), Vector3(0, (HIGH + 2.4) * 0.5, WIDE + 0.1), steel)
		_box(hull, Vector3(1.8, 0.03, 1.8), Vector3(0, HIGH - 0.01, 0), glow)
		inside = _write(Vector3(0, 2.64, WIDE - 0.02), 180.0, 34)
		outside = _write(Vector3(0, 2.64, WIDE + 0.22), 0.0, 34)
		var rule := _write(Vector3(0, 1.75, -WIDE + 0.02), 0.0, 40)
		rule.text = tr(TEACH)
		rule.modulate = AMBER
		rule.width = 2.6 / rule.pixel_size
		rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lamp = OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.93, 0.8)
		lamp.light_energy = 1.3
		lamp.omni_range = 4.0
		lamp.position.y = 2.3
		add_child(lamp)
		tick(0.0)

	func _write(at: Vector3, yaw: float, px: int) -> Label3D:
		var l := Label3D.new()
		l.pixel_size = 0.004
		l.font_size = px
		l.outline_size = 0
		l.position = at
		l.rotation_degrees.y = yaw
		add_child(l)
		return l

	func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = size
		mi.mesh = b
		mi.position = at
		mi.material_override = mat
		on.add_child(mi)

	func _wall(on: StaticBody3D, size: Vector3, at: Vector3, mat: Material) -> void:
		_box(on, size, at, mat)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = size
		cs.shape = b
		cs.position = at
		on.add_child(cs)

	func say(text: String, tint: Color) -> void:
		for l: Label3D in [inside, outside]:
			l.modulate = tint
			if l.text == text:
				continue
			l.text = text
			var px := 34
			while px > 12 and ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, px).x * l.pixel_size > WIDE * 1.75:
				px -= 1
			l.font_size = px

	func tick(delta: float) -> void:
		open = move_toward(open, want, delta * 1.6)
		var e := smoothstep(0.0, 1.0, open)
		for i in 2:
			var s := -1.0 if i == 0 else 1.0
			leaves[i].position = Vector3(s * (WAY * 0.5 + e * (WAY - 0.02)), 1.2, WIDE - 0.05)

	func holds(at: Vector3) -> bool:
		var l := to_local(at)
		return absf(l.x) < WIDE and l.z > -WIDE and l.z < WIDE - 0.3 and l.y > -0.6 and l.y < HIGH

var stage := 170.0             ## m behind the lift's back
var scenes := {}               ## kind of robot -> its scene
var task := ""                 ## the checklist entry it completes
var label := ""

var state := Is.SHUT
var cab: Cab                   ## in the level
var far: Cab                   ## before the room
var room: DreamRoom
var rng := RandomNumberGenerator.new()
var plan: Array[String] = []   ## what is wrong on each floor: a key, "" for nothing, "*" for all but one
var floor_at := 0
var wrong: DreamRoom.Thing     ## the answer, null if there is none
var solved := false
var mistakes := 0
var wall := 0.0                ## s this floor has been clean and unanswered

var _home := true              ## the players are in the level
var _ride_t := 0.0
var _swapped := false
var _stay := 0.0
var _left := false             ## somebody has been out of the lift on this floor
var _quiet := 0.0
var _hits := {}                ## Thing -> damage since the last tick
var _robots: Array[EnemyBase] = []
var _coming := 0
var _extra := 0
var _gone := -1.0              ## s since the last floor was seen through
var _eyes := {}                ## camera -> how far it saw
var _marks: Array[Node] = []   ## the level's objectives, off the players' displays meanwhile
var _tick := 0.0
var _tune: AudioStreamPlayer

func _ready() -> void:
	add_to_group("dream_lift")
	answered.connect(func(right: bool, _key: String) -> void: GameState.lift_answered.emit(right))
	cab = Cab.new()
	cab.name = "Cab"
	add_child(cab)
	cab.build()
	far = Cab.new()
	far.name = "Far"
	far.position = Vector3(0, 0, -stage)
	add_child(far)
	far.build()
	room = DreamRoom.new()
	room.name = "DreamRoom"
	room.position = far.position + Vector3(0, 0, Cab.WIDE + 0.2 + DreamRoom.HALF.y)
	add_child(room)
	room.shot.connect(_shot)
	far.visible = false
	_tune = AudioStreamPlayer.new()
	_tune.bus = "SFX"
	_tune.volume_db = -21.0
	add_child(_tune)
	cab.say(tr("OUT OF ORDER"), RED)

func _exit_tree() -> void:
	_look(false)

## The task is on: the doors open.
func arm(id: String, text: String) -> void:
	if state != Is.SHUT:
		return
	task = id
	label = text
	state = Is.WAITING
	cab.want = 1.0
	cab.add_to_group("objective")
	cab.say(tr("EVERYBODY IN"), GREEN)
	AudioBus.play_synth_at("lift_ding", cab.global_position + Vector3.UP * 2.0, 2.0)

## What each floor has wrong with it. The first is the room as it is; one of the middle
## ones is too, and says nothing about it.
func _draw_up() -> void:
	plan.clear()
	plan.append("")
	for tier: int in [0, 1, 1, 2, 2]:
		plan.append(_pick(tier))
	plan[rng.randi_range(3, 5)] = ""
	plan.append("*")

func _pick(tier: int) -> String:
	var keys := {}
	for t in room.things:
		if t.tier == tier and not plan.has(t.key):
			keys[t.key] = true
	return keys.keys()[rng.randi() % keys.size()]

func _physics_process(delta: float) -> void:
	cab.tick(delta)
	far.tick(delta)
	match state:
		Is.WAITING:
			for p: Node3D in GameState.players():
				if p.global_position.distance_to(cab.global_position) < 9.0:
					GameState.teach_once("dream_lift", TEACH)
			if _all_in(cab, delta):
				_draw_up()
				floor_at = 0
				add_to_group("holds_events")
				_go()
		Is.RIDING:
			_ride(delta)
		Is.ROOM:
			_mind(delta)

func _in(c: Cab) -> bool:
	var ps := GameState.living_players()
	for p in ps:
		if not c.holds(p.global_position):
			return false
	return not ps.is_empty()

func _all_in(c: Cab, delta: float) -> bool:
	var clear := _in(c)
	for n in get_tree().get_nodes_in_group("enemy"):
		if clear and n is EnemyBase and (n as EnemyBase).state != EnemyBase.State.DEAD and c.holds((n as Node3D).global_position):
			clear = false
	_stay = _stay + delta if clear else 0.0
	return _stay >= STAY

# ---------- the ride ----------

func _go() -> void:
	state = Is.RIDING
	_ride_t = 0.0
	_swapped = false
	_stay = 0.0
	var c := cab if _home else far
	c.want = 0.0
	for each: Cab in [cab, far]:
		each.say("· · ·", AMBER)
	AudioBus.play_synth_at("lift_door", c.global_position + Vector3.UP, 0.0)

func _ride(delta: float) -> void:
	_ride_t += delta
	if not _swapped:
		if _ride_t < SWAP:
			return
		if not _in(cab if _home else far): # somebody stepped out as they closed
			(cab if _home else far).want = 1.0
			state = Is.WAITING if _home else Is.ROOM
			return
		_swapped = true
		if _home:
			_carry(cab, far)
			_home = false
			far.visible = true
			room.show_room(true)
			cab.remove_from_group("objective")
			_look(true)
			_furnish()
		elif floor_at >= plan.size():
			_empty()
			_carry(far, cab)
			_home = true
			far.visible = false
			room.show_room(false)
			_look(false)
		else:
			_furnish()
		GameState.shake_players((cab if _home else far).global_position, 6.0, 0.25)
		AudioBus.play_synth_at("lift_ride", (cab if _home else far).global_position + Vector3.UP * 2.0, -2.0)
	if _ride_t < RIDE:
		return
	(cab if _home else far).want = 1.0
	AudioBus.play_synth_at("lift_ding", (cab if _home else far).global_position + Vector3.UP * 2.0, 0.0, 1.0 if _home else 1.0 - 0.05 * floor_at)
	if _home:
		_arrive()
	else:
		state = Is.ROOM
		_left = false
		_music()
		if floor_at == plan.size() - 1:
			GameState.skirmish_event.emit("EVERYTHING HERE IS MADE UP", "One thing is real. Shoot that.")
		opened.emit(floor_at)

## From one cab to the same place in the other: with the doors shut nobody can tell.
func _carry(from: Cab, to: Cab) -> void:
	for p in GameState.players():
		if from.holds(p.global_position):
			p.global_position += to.global_position - from.global_position
		else: # down, and left behind
			p.global_position = to.global_position + Vector3.UP * 0.2

func _look(near: bool) -> void:
	if near:
		for n in get_tree().get_nodes_in_group("objective"):
			n.remove_from_group("objective")
			_marks.append(n)
		for p in GameState.players():
			var c := p.get("camera") as Camera3D
			if c != null:
				_eyes[c] = c.far
				c.far = FAR
		return
	for c: Variant in _eyes.keys():
		if is_instance_valid(c):
			(c as Camera3D).far = _eyes[c]
	_eyes.clear()
	for n: Variant in _marks:
		if is_instance_valid(n):
			(n as Node).add_to_group("objective")
	_marks.clear()

func _music() -> void:
	if _tune.stream == null:
		_tune.stream = AudioBus.synth("lift_muzak")
	_tune.pitch_scale = 1.0 - 0.035 * floor_at if floor_at < plan.size() - 1 else 0.62
	if not _tune.playing:
		_tune.play()

## The room for this floor.
func _furnish() -> void:
	_empty()
	var key := plan[floor_at]
	var pool := room.things if key == "" or key == "*" else room.of(key)
	wrong = null if key == "" else pool[rng.randi() % pool.size()]
	if key == "*": # one of a kind, or the others give it away
		while room.of(wrong.key).size() > 1:
			wrong = pool[rng.randi() % pool.size()]
	for t in room.things:
		var made_up := (t != wrong) if key == "*" else (t == wrong)
		if t.wrong != made_up:
			room.dress(t, made_up)
		t.asked = false
		t.look.visible = true
		t.flick = 0.0
		room.mark(t, "")
	solved = false
	wall = 0.0
	_hits.clear()
	_send(GUARDS[mini(floor_at, GUARDS.size() - 1)] + _extra, false)
	_extra = 0
	_told()

func _empty() -> void:
	for e: Variant in _robots:
		if is_instance_valid(e):
			(e as Node).queue_free()
	_robots.clear()

func _arrive() -> void:
	state = Is.DONE
	remove_from_group("holds_events")
	_tune.stop()
	cab.say("B-7", AMBER)
	GameState.skirmish_event.emit("THE LIFT NEVER MOVED", "There is one floor. It made up the others.")
	if mistakes == 0:
		GameState.nothing_made_up.emit()
	if task != "":
		GameState.relabel_task(task, label)
		GameState.complete_task(task)
	arrived.emit()

# ---------- a floor ----------

func alive() -> int:
	var n := _coming
	for e: Variant in _robots:
		if is_instance_valid(e) and (e as EnemyBase).state != EnemyBase.State.DEAD and not (e as EnemyBase).hijacked:
			n += 1
	return n

func last_floor() -> bool:
	return floor_at == plan.size() - 1

func _mind(delta: float) -> void:
	_quiet = maxf(0.0, _quiet - delta)
	if not _left and not _in(far):
		_left = true
	var dirty := alive() > 0
	if not _hits.is_empty():
		var best: DreamRoom.Thing = null
		for t: DreamRoom.Thing in _hits: # a blast and a spread of pellets are one answer
			if best == null or _hits[t] > _hits[best]:
				best = t
		_hits.clear()
		if not dirty and not solved and _quiet <= 0.0 and not best.asked:
			_answer(best)
			dirty = alive() > 0
	if _gone >= 0.0:
		_unravel(delta)
	if dirty:
		far.say(tr("CLEAN THE FLOOR FIRST") + "  %d" % alive(), RED)
	elif solved:
		far.say(tr("CORRECT. GET BACK IN."), GREEN)
	elif floor_at == 0:
		far.say(tr("THIS IS THE ROOM. REMEMBER IT AND GET BACK IN."), AMBER)
	elif last_floor():
		far.say(tr("ONE THING HERE IS REAL. SHOOT IT."), AMBER)
	else:
		far.say(tr("WHAT IS MADE UP HERE?"), AMBER)
		wall += delta
		_give_away(delta)
	if _left and not dirty and _all_in(far, delta) and (solved or not last_floor()):
		_judge()

## A shot is an answer once the floor is clean: a stray one in a fight is not.
func _shot(t: DreamRoom.Thing, amount: float, source: Node) -> void:
	if state == Is.ROOM and source != null and source.is_in_group("player"):
		_hits[t] = float(_hits.get(t, 0.0)) + amount

func _answer(t: DreamRoom.Thing) -> void:
	_quiet = QUIET
	t.asked = true
	var right := t == wrong
	GameState.register_hit() # an answer is no miss: the grade counts accuracy
	if right:
		solved = true
		t.flick = 0.7
		AudioBus.play_synth_at("lift_glitch", t.global_position, 3.0)
		if last_floor():
			_gone = 0.0
			GameState.skirmish_event.emit("THAT ONE WAS REAL", t.called)
		else:
			room.dress(t, false)
			GameState.skirmish_event.emit("HALLUCINATION REMOVED", t.called)
	else:
		mistakes += 1
		room.mark(t, "MADE UP" if last_floor() else "REAL")
		AudioBus.play_synth_at("lift_wrong", t.global_position, 2.0)
		GameState.skirmish_event.emit("THAT ONE IS MADE UP" if last_floor() else "THAT ONE IS REAL", "And so is this.")
		_send(1 + (1 if floor_at >= 3 else 0), true)
	answered.emit(right, t.key)

## Everybody is back in: that is an answer too.
func _judge() -> void:
	if wrong != null and not solved:
		mistakes += 1
		_extra = 1
		GameState.skirmish_event.emit("YOU MISSED ONE", wrong.called)
		AudioBus.play_synth_at("lift_wrong", far.global_position + Vector3.UP, 0.0)
		answered.emit(false, "")
		plan[floor_at] = "" # another like it
		plan[floor_at] = _pick(wrong.tier)
	else:
		if wrong == null and floor_at > 0:
			GameState.skirmish_event.emit("CORRECT", "Nothing was wrong.")
			answered.emit(true, "")
		floor_at += 1
	if _told_floor() != "":
		_told()
	_go()

## After a while what is made up crackles, and later it flickers.
func _give_away(delta: float) -> void:
	_tick -= delta
	if wall < HINT or _tick > 0.0 or wrong == null:
		return
	_tick = 3.5
	AudioBus.play_synth_at("lift_glitch", wrong.global_position, -6.0, 1.3)
	if wall > HINT * 1.6:
		wrong.flick = 0.5

## Seen through: the room goes, one thing after the other.
func _unravel(delta: float) -> void:
	var before := _gone
	_gone += delta
	for i in room.things.size():
		var at := 0.8 + i * 0.09
		if before < at and _gone >= at and room.things[i] != wrong:
			room.things[i].look.visible = false
			room.things[i].move = Callable()
			room.mark(room.things[i], "")
			if i % 3 == 0:
				AudioBus.play_synth_at("lift_glitch", room.things[i].global_position, -8.0, 1.5)
	if _gone > 4.0:
		_gone = -1.0

func _told_floor() -> String:
	return "" if task == "" else "%s   %d / %d" % [tr(label), mini(floor_at + 1, plan.size()), plan.size()]

func _told() -> void:
	if task != "":
		GameState.relabel_task(task, _told_floor())

func _send(n: int, late: bool) -> void:
	var spots := DreamRoom.SPOTS.duplicate()
	var p := GameState.nearest_player(room.global_position)
	if late and p != null: # not on top of whoever asked
		var at := room.to_local(p.global_position)
		spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(at) > b.distance_to(at))
	for i in mini(n, spots.size()):
		var kind := CREW[(floor_at + i + mistakes) % CREW.size()]
		if not scenes.has(kind):
			continue
		var sp := EnemySpawner.new()
		sp.enemy_scene = scenes[kind]
		sp.plain = true
		sp.spawn_on_ready = true
		sp.spawn_delay = 0.35 + 0.4 * i if late else 0.0
		sp.position = room.position + spots[i] + Vector3.UP * 0.2
		_coming += 1
		sp.spawned.connect(func(e: Node3D) -> void:
			_coming -= 1
			if e is EnemyBase:
				_robots.append(e as EnemyBase)
			sp.queue_free())
		add_child(sp)
