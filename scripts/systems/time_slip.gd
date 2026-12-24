# @lat: [[level-system#Time Slip]]
class_name TimeSlip
extends Node3D
## TIME SLIP: one level that exists at two times. NOW is the ruin the robots hold;
## 03:13 is the same building one minute before the order went out, intact, white
## and asleep. The slip key ([T] / d-pad left, the ADVERSARIAL PATCH's key, which
## stands down here) swaps the player between them on the spot.
##
## The rule everything follows: THE OTHER TIME IS FROZEN. A node belongs to one
## time (claim) or to both. The time you are not in is hidden and its processing
## is off, which also takes its bodies out of the physics world, so robots, rounds
## in flight, a live grenade and a half-hacked console wait exactly as you left them.
## Robots belong to NOW; whatever enters the scene mid-play belongs to the time it
## appeared in.
##
## 03:13 is on a clock. `budget` seconds are left before 03:14:00; it runs only while
## you are there, refills in NOW, and every sleeper broken in its cradle
## (SleeperCradle) costs CRADLE_COST more. Run it out and the order goes out: you
## are thrown back to the spot you slipped in from and the nearest robots wake.
##
## A slip into something solid nudges you up to NUDGE metres, else it is refused; so
## is one over a molten bed. Once `collapse_on` completes, time comes loose: it flips
## by itself every FLIP_EVERY seconds with FLIP_WARN of warning, and the key is dead.
##
## The navmesh is NOW's alone: past solids stay outside the navigation region.
## Built by LevelBuilder from the def key `time_slip`. tests/time_slip_probe.

enum { NOW, PAST }

signal slipped(epoch: int)
signal denied(reason: String)
signal unmade(count: int)
signal overran

const ACTION := AdversarialPatch.ACTION ## rebinds and co-op copies come with it
const COOLDOWN := 0.8
const MIN_CLOCK := 3.0        ## seconds the clock must hold before it lets you in
const REFILL := 2.0           ## clock seconds regained per second in NOW
const CRADLE_COST := 5.0
const LOCKOUT := 4.0          ## dead key after an overrun
const NUDGE := 1.0
const FLIP_NUDGE := 3.0       ## a flip you did not ask for may move you further
const DOWNED_NUDGE := 6.0     ## a downed player is moved clear of anything
const FLIP_EVERY := 4.5
const FLIP_WARN := 1.2
const BODY_R := 0.4           ## the player's capsule, a little fat
const BODY_H := 1.8
const WAKE_ON_OVERRUN := 2
const WAKE_RANGE := 34.0
const ATTACK_DELAY := 0.6     ## a robot that thaws needs this long to fire
const COL_PAST := Color(0.45, 0.95, 1.0)
const COL_NOW := Color(1.0, 0.36, 0.2)
const WIPE := preload("res://shaders/time_slip_wipe.gdshader")

var budget: float = 30.0
var collapse_on: String = ""
var reports: Dictionary = {}  ## task id -> [title, text], toasted when it completes
var clock: float = 30.0
var epoch: int = NOW
var lockout: float = 0.0
var collapsing: bool = false
var unmade_count: int = 0

var _nodes: Array = [[], []]   ## per epoch: nodes that exist only then
var _blocks: Array = [[], []]  ## per epoch: [CollisionShape3D, AABB] a player cannot stand in
var _molten: Array = [[], []]  ## per epoch: [LavaHazard, Rect2 (x, z)]
var _robots: Array = []
var _doomed: Array = []        ## NOW robots whose sleeper was broken: gone on return
var _anchor: Dictionary = {}   ## player instance id -> where they slipped in from
var _cool: float = 0.0
var _flip_t: float = 0.0
var _armed: bool = false
var _reported: Dictionary = {}
var _we: WorldEnvironment
var _env_now: Environment
var _env_past: Environment
var _shell: Dictionary = {}    ## MeshInstance3D -> what it wears at 03:13
var _clocks: Array[Label3D] = []
var _hud: CanvasLayer
var _faces: Array = []         ## one clock per player: {box, digits, bar, hint, note}
var _wipe: ColorRect
var _wipe_t: float = 1.0
var _tick_s: int = -1
var _teach_t: float = 0.0

func _init() -> void:
	add_to_group("time_slip")

static func in_tree(tree: SceneTree) -> TimeSlip:
	return tree.get_first_node_in_group("time_slip") as TimeSlip if tree else null

func _ready() -> void:
	clock = budget
	AdversarialPatch.register_action()
	_build_hud()
	GameState.player_died.connect(_on_player_died)
	GameState.tasks_changed.connect(_on_tasks)

## The level is built: from here on, what enters the scene belongs to the time it
## appeared in. Until now nothing was watched, so the level itself is in both.
func arm() -> void:
	if _armed:
		return
	_armed = true
	_teach_t = 2.0
	var roots: Array = [get_parent()]
	var cs := get_tree().current_scene
	if cs != null and cs != get_parent():
		roots.append(cs)
	for r: Node in roots:
		r.child_entered_tree.connect(_on_entered)
		for c in r.get_children():
			if c is EnemyBase:
				_robots.append(c)
			elif c is EnemySpawner:
				claim(c, NOW)

# ---------- what exists when ----------

## `n` exists only in `ep`. Its solid boxes and molten beds are remembered, so a
## slip can tell what is there without the bodies being in the physics world.
func claim(n: Node, ep: int) -> void:
	release(n)
	_nodes[ep].append(n)
	for s in ([n] if n is CollisionShape3D else []) + n.find_children("*", "CollisionShape3D", true, false):
		var cs := s as CollisionShape3D
		var body := cs.get_parent() as StaticBody3D
		if body == null or not (cs.shape is BoxShape3D) or body.collision_layer & 129 == 0:
			continue
		var sz := (cs.shape as BoxShape3D).size
		_blocks[ep].append([cs, cs.global_transform * AABB(-sz * 0.5, sz)])
	if n is LavaHazard:
		var lz: Vector2 = (n as LavaHazard).size
		var at := (n as Node3D).global_position
		_molten[ep].append([n, Rect2(at.x - lz.x * 0.5, at.z - lz.y * 0.5, lz.x, lz.y)])
	_set_on(n, ep == epoch)

## `n` exists in both times.
func release(n: Node) -> void:
	for ep in 2:
		if n in _nodes[ep]:
			_nodes[ep].erase(n)
			_set_on(n, true)

func _set_on(n: Node, on: bool) -> void:
	if not is_instance_valid(n):
		return
	if n is EnemyBase:
		if on:
			(n as EnemyBase).phase_in(ATTACK_DELAY)
		else:
			(n as EnemyBase).phase_out()
		return
	if on and n.has_meta("slip_off"):
		var was: Array = n.get_meta("slip_off")
		n.remove_meta("slip_off")
		n.process_mode = was[0]
		if "visible" in n:
			n.set("visible", was[1])
	elif not on and not n.has_meta("slip_off"):
		n.set_meta("slip_off", [n.process_mode, bool(n.get("visible")) if "visible" in n else true])
		n.process_mode = Node.PROCESS_MODE_DISABLED
		if "visible" in n:
			n.set("visible", false)

func _on_entered(n: Node) -> void:
	if not (n is Node3D) or n.is_in_group("player") or n.has_meta("slip_off"):
		return
	if n is EnemyBase:
		if not (n in _robots):
			_robots.append(n)
			if epoch == PAST:
				_set_on.call_deferred(n, false)
	elif n is EnemySpawner:
		claim.call_deferred(n, NOW)
	elif not (n in _nodes[0]) and not (n in _nodes[1]):
		_nodes[epoch].append(n)

## The walls and the floor wear these materials at 03:13 and their own NOW.
func set_shell(mats: Dictionary) -> void:
	_shell = mats

func set_environments(we: WorldEnvironment, past: Environment) -> void:
	_we = we
	_env_now = we.environment
	_env_past = past

## A wall clock: the real time at 03:13, stopped at 03:14:00 ever since.
func add_clock(l: Label3D) -> void:
	_clocks.append(l)
	_paint_clocks()

# ---------- where you can stand ----------

## "" when a player at `pos` fits in `ep`, else why not ("solid" / "molten").
func blocked(pos: Vector3, ep: int) -> String:
	for b in _blocks[ep]:
		var cs := b[0] as CollisionShape3D if is_instance_valid(b[0]) else null
		if cs == null or cs.disabled or cs.is_queued_for_deletion():
			continue
		var box: AABB = b[1]
		if pos.y + BODY_H <= box.position.y or pos.y + 0.05 >= box.end.y:
			continue
		var dx := maxf(maxf(box.position.x - pos.x, pos.x - box.end.x), 0.0)
		var dz := maxf(maxf(box.position.z - pos.z, pos.z - box.end.z), 0.0)
		if dx * dx + dz * dz < BODY_R * BODY_R:
			return "solid"
	if pos.y < 3.0:
		for m in _molten[ep]:
			if is_instance_valid(m[0]) and (m[1] as Rect2).has_point(Vector2(pos.x, pos.z)):
				return "molten"
	return ""

## Where a player standing at `p` lands in `ep`: the same spot, the nearest clear
## one within `reach`, or INF.
func landing(p: Node3D, ep: int, reach: float) -> Vector3:
	var at := p.global_position
	if blocked(at, ep) == "":
		return at
	var r := 0.25
	while r <= reach + 0.01:
		for i in 16:
			var a := TAU * float(i) / 16.0
			var q := at + Vector3(cos(a), 0.0, sin(a)) * r
			if blocked(q, ep) == "" and _open_both(p, at, q):
				return q
		r += 0.25
	return Vector3.INF

## Nothing that stands in BOTH times is at `q` or on the way there.
func _open_both(p: Node3D, from: Vector3, q: Vector3) -> bool:
	var skip: Array[RID] = []
	if p is CollisionObject3D:
		skip.append((p as CollisionObject3D).get_rid())
	for b in _blocks[epoch]:
		if is_instance_valid(b[0]) and (b[0] as Node).get_parent() is CollisionObject3D:
			skip.append(((b[0] as Node).get_parent() as CollisionObject3D).get_rid())
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(from + Vector3.UP, q + Vector3.UP, 129, skip)
	if not space.intersect_ray(ray).is_empty():
		return false
	var cap := CapsuleShape3D.new()
	cap.radius = BODY_R - 0.05
	cap.height = BODY_H - 0.2
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = cap
	sq.transform = Transform3D(Basis.IDENTITY, q + Vector3.UP * (BODY_H * 0.5 + 0.1))
	sq.collision_mask = 129
	sq.exclude = skip
	return space.intersect_shape(sq, 1).is_empty()

# ---------- slipping ----------

## The key. Every player slips together or nobody does.
func request_slip() -> bool:
	if collapsing or _cool > 0.0:
		return false
	var to := PAST if epoch == NOW else NOW
	if to == PAST and lockout > 0.0:
		return _deny("locked", "03:13 IS SEALED FOR %d s", int(ceil(lockout)))
	if to == PAST and clock < MIN_CLOCK:
		return _deny("clock", "NOT ENOUGH TIME LEFT AT 03:13")
	for p in GameState.players():
		if p.get("linked_out") == true:
			return _deny("linked", "UNLINK FIRST")
	var spots := {}
	for p in GameState.players():
		# A partner who is down cannot step clear, so they never hold the other back.
		var down: bool = p.get("downed") == true
		var at := landing(p, to, DOWNED_NUDGE if down else NUDGE)
		if at == Vector3.INF:
			var why := blocked((p as Node3D).global_position, to)
			return _deny(why, "MOLTEN IN THE PRESENT" if why == "molten" else ("SOMETHING STANDS HERE AT 03:13" if to == PAST else "SOMETHING STANDS HERE NOW"), -1, p)
		spots[p] = at
	if to == PAST:
		_anchor.clear()
		for p in GameState.players():
			_anchor[p.get_instance_id()] = (p as Node3D).global_position
	for p in spots:
		(p as Node3D).global_position = spots[p]
	_go(to)
	return true

## `who` is the player whose spot it is about; null is everyone.
func _deny(reason: String, text: String, arg: int = -1, who: Node = null) -> bool:
	_fit_faces()
	var ps := GameState.players()
	for i in _faces.size():
		var mine: bool = who == null or i >= ps.size() or ps[i] == who
		_faces[i]["hint"].text = (tr(text) % arg if arg >= 0 else tr(text)) if mine else tr("YOUR PARTNER CANNOT SLIP THERE")
		_faces[i]["note"] = 1.8
	AudioBus.play_synth_ui("ui_deny", -6.0)
	denied.emit(reason)
	return false

func _go(to: int) -> void:
	if to == epoch:
		return
	epoch = to
	_cool = COOLDOWN
	for ep in 2:
		_nodes[ep] = _nodes[ep].filter(func(n) -> bool: return is_instance_valid(n))
	_robots = _robots.filter(func(n) -> bool: return is_instance_valid(n))
	for n in _nodes[1 - to]:
		_set_on(n, false)
	for n in _nodes[to]:
		_set_on(n, true)
	for r in _robots:
		_set_on(r, to == NOW)
	for m in _shell:
		if is_instance_valid(m):
			m.material_override = _shell[m] if to == PAST else null
	if _we:
		_we.environment = _env_past if to == PAST else _env_now
		GraphicsSettings.apply_to_environment(_we.environment, bool(_we.get_meta("open_sky", true)))
	_paint_clocks()
	_wipe_t = 0.0
	_wipe.material.set_shader_parameter("tint", COL_PAST if to == PAST else COL_NOW)
	AudioBus.play_synth_ui("tape_rewind", -5.0, 1.5 if to == PAST else 0.85)
	if to == NOW:
		_unmake_doomed.call_deferred()
	slipped.emit(to)

func _physics_process(delta: float) -> void:
	if GameState.current_state != GameState.State.PLAYING:
		return
	if _teach_t > 0.0:
		_teach_t -= delta
		if _teach_t <= 0.0:
			GameState.teach_once("time_slip", GameState.MECHANIC_HINTS["time_slip"])
	_cool = maxf(0.0, _cool - delta)
	lockout = maxf(0.0, lockout - delta)
	if collapsing:
		_tick_collapse(delta)
	elif epoch == PAST:
		clock = maxf(0.0, clock - delta)
		if clock <= 0.0:
			_overrun()
	elif lockout <= 0.0:
		clock = minf(budget, clock + REFILL * delta)
	for p in GameState.players():
		if p.get("_dead") != true and _pin(p).just_pressed(ACTION):
			request_slip()
			break

func _pin(p: Node) -> PlayerInput:
	var pi = p.get("input")
	return pi if pi is PlayerInput else PlayerInput.new()

## 03:14:00. Back to where you came in from, and it was heard.
func _overrun() -> void:
	for p in GameState.players():
		var at = _anchor.get(p.get_instance_id())
		if at != null:
			(p as Node3D).global_position = at
			if "velocity" in p:
				p.set("velocity", Vector3.ZERO)
	_go(NOW)
	lockout = LOCKOUT
	clock = 0.0
	AudioBus.play_synth_ui("eas_alert", -4.0, 1.0)
	GameState.skirmish_event.emit("03:14:00", "The order went out. You were thrown back, and they heard it.")
	_wake_near()
	overran.emit()

func _wake_near() -> void:
	var p := GameState.primary_player() as Node3D
	if p == null:
		return
	var near: Array = _nodes[NOW].filter(func(n) -> bool:
		return is_instance_valid(n) and n is EnemySpawner and not n._spawned and not n._pending \
				and n.global_position.distance_to(p.global_position) < WAKE_RANGE)
	near.sort_custom(func(a, b) -> bool:
		return a.global_position.distance_squared_to(p.global_position) < b.global_position.distance_squared_to(p.global_position))
	for i in mini(WAKE_ON_OVERRUN, near.size()):
		near[i]._spawn_after(0.4 * float(i))

func _on_player_died() -> void:
	# The checkpoint stands in the present, and it hands back a full clock.
	_go(NOW)
	clock = budget
	lockout = 0.0
	_flip_t = 0.0

# ---------- the sleepers ----------

## A sleeper was broken in its cradle: the robot it would have become is gone.
func unmake(spawner: EnemySpawner, robot: Node) -> void:
	unmade_count += 1
	clock = maxf(0.0, clock - CRADLE_COST)
	if robot != null and is_instance_valid(robot):
		_doomed.append(robot)
	elif is_instance_valid(spawner):
		spawner.queue_free()
		GameState.add_kill(150, "UNMADE")
	GameState.teach_once("unmade", GameState.MECHANIC_HINTS["unmade"])
	unmade.emit(unmade_count)
	if get_tree().get_nodes_in_group("sleeper_cradle").all(func(c) -> bool: return c.is_broken):
		GameState.paradox.emit()

func _unmake_doomed() -> void:
	var by := GameState.primary_player()
	for r in _doomed:
		if is_instance_valid(r) and r is EnemyBase and (r as EnemyBase).hp.is_alive():
			var hp: Damageable = (r as EnemyBase).hp
			hp.invulnerable = false
			hp.floor_health = 0.0
			KillFx.tag(hp, KillFx.DISINTEGRATE)
			hp.apply_damage(1.0e7, by, false, null, true)
	_doomed.clear()

# ---------- time comes loose ----------

func _on_tasks() -> void:
	for id in reports:
		if not _reported.has(id) and GameState.is_task_done(String(id)):
			_reported[id] = true
			GameState.skirmish_event.emit(reports[id][0], reports[id][1])
	if collapse_on != "" and not collapsing and not _reported.has("_collapse") and GameState.is_task_done(collapse_on):
		_reported["_collapse"] = true
		start_collapse.call_deferred()

func start_collapse() -> void:
	collapsing = true
	_flip_t = 0.0
	flip(NOW)
	GameState.teach_once("collapse", GameState.MECHANIC_HINTS["collapse"])

func stop_collapse() -> void:
	collapsing = false
	flip(NOW)

## A slip nobody asked for: never refused, only nudged further.
func flip(to: int) -> void:
	if to == epoch:
		return
	for p in GameState.players():
		var at := landing(p, to, FLIP_NUDGE)
		if at != Vector3.INF:
			(p as Node3D).global_position = at
	_go(to)

func _tick_collapse(delta: float) -> void:
	var was := _flip_t
	_flip_t += delta
	var warn_at := FLIP_EVERY - FLIP_WARN
	if was < warn_at and _flip_t >= warn_at:
		AudioBus.play_synth_ui("charge", -8.0, 1.2)
	if _flip_t >= FLIP_EVERY:
		_flip_t = 0.0
		flip(PAST if epoch == NOW else NOW)

## 0..1 while a flip is on its way.
func flip_warning() -> float:
	return clampf((_flip_t - (FLIP_EVERY - FLIP_WARN)) / FLIP_WARN, 0.0, 1.0) if collapsing else 0.0

# ---------- the clock on screen ----------

static func stamp(left: float) -> String:
	if left <= 0.0:
		return "03:14:00"
	return "03:13:%02d" % clampi(60 - int(ceil(left)), 0, 59)

func _paint_clocks() -> void:
	for l in _clocks:
		if is_instance_valid(l):
			l.text = stamp(clock) if epoch == PAST and not collapsing else "03:14:00"
			l.modulate = COL_PAST if epoch == PAST else COL_NOW

## The HUD's own swap of a key token for the live binding (loaded late: the HUD's
## scripts reach back here through the player).
func _fill_keys(text: String, on_pad: bool = false) -> String:
	var hud := load("res://scripts/ui/hud.gd") as Script
	var was = hud.get("pad_active")
	if on_pad: # player two is always on one, whatever player one last touched
		hud.set("pad_active", true)
	var out: String = hud.call("fill_keys", text)
	hud.set("pad_active", was)
	return out

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 5
	add_child(_hud)
	_wipe = ColorRect.new()
	_wipe.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = WIPE
	_wipe.material = m
	_wipe.visible = false
	_hud.add_child(_wipe)
	_fit_faces()

## A clock for each player, in the middle of their half of the screen.
func _fit_faces() -> void:
	var n := maxi(1, GameState.players().size())
	if _faces.size() == n:
		return
	for f in _faces:
		f["box"].queue_free()
	_faces.clear()
	for i in n:
		_faces.append(_build_face((float(i) + 0.5) / float(n)))

func _build_face(across: float) -> Dictionary:
	var box := Control.new()
	box.anchor_left = across
	box.anchor_right = across
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(box)
	# Above the meters and the subtitles, below the crosshair.
	var digits := _label(box, Rect2(-160, -348, 320, 44), 32)
	var back := ColorRect.new()
	back.color = Color(0, 0, 0, 0.45)
	back.position = Vector2(-100, -302)
	back.size = Vector2(200, 5)
	box.add_child(back)
	var bar := ColorRect.new()
	bar.position = back.position
	bar.size = back.size
	box.add_child(bar)
	var hint := _label(box, Rect2(-320, -294, 640, 26), 16)
	return {"box": box, "digits": digits, "bar": bar, "hint": hint, "note": 0.0}

func _label(parent: Control, r: Rect2, px: int) -> Label:
	var l := Label.new()
	l.position = r.position
	l.size = r.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l

func _process(delta: float) -> void:
	_hud.visible = GameState.current_state == GameState.State.PLAYING
	_fit_faces()
	if _wipe_t < 1.0:
		_wipe_t = minf(1.0, _wipe_t + delta / 0.55)
	var warn := flip_warning()
	_wipe.visible = _wipe_t < 1.0 or warn > 0.0
	if _wipe.visible:
		_wipe.material.set_shader_parameter("progress", _wipe_t)
		_wipe.material.set_shader_parameter("warning", warn)
		_wipe.material.set_shader_parameter("flash", GraphicsSettings.flash_intensity)
	var past := epoch == PAST
	var col := COL_PAST if past else COL_NOW
	if past and not collapsing and clock < 8.0:
		col = COL_PAST.lerp(Color(1.0, 0.25, 0.2), 0.5 + 0.5 * sin(clock * TAU * 2.0))
	var left := 1.0 - _flip_t / FLIP_EVERY if collapsing else clock / budget
	for i in _faces.size():
		var f: Dictionary = _faces[i]
		f["digits"].text = "03:14:00" if collapsing else (stamp(clock) if past else tr("PRESENT"))
		f["digits"].modulate = col
		f["bar"].color = col
		f["bar"].size.x = 200.0 * clampf(left, 0.0, 1.0)
		f["note"] = maxf(0.0, float(f["note"]) - delta)
		if f["note"] <= 0.0:
			f["hint"].text = tr("TIME IS COMING LOOSE") if collapsing \
					else _fill_keys(tr("[T] BACK TO THE PRESENT") if past else tr("[T] SLIP TO 03:13"), i > 0)
	var s := int(ceil(clock))
	if past and s != _tick_s:
		_tick_s = s
		_paint_clocks()
		if not collapsing and s <= 8:
			AudioBus.play_synth_ui("broadcast_blip", -10.0, 1.3)
