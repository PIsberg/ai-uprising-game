class_name ToolUse
# @lat: [[levels-acts-1-3#Tool Use]]
extends Node3D
## APEX ENDOFRAME calls tools: the gun in your hand is one (def key `tool_use`, level `grok`).
##
## One rule: whatever you hold when a call goes through is what it shoots you with. It gets the rounds
## that are in it and no more, and the gun does for it what it does for you: from a shotgun most
## pellets miss at 25 m, a long gun does half at 3. Its cannons go on meanwhile, its lance does not.
##
## So look at what is in your hand. It only calls a gun that is well filled, but in the middle of a
## reload there is no magazine in it: a call that gets one of those hangs, and ENDOFRAME stands there
## open until it gives up. Out of its sight a call times out. A gun it holds hangs in the air beside
## its head, shows with a red line where it aims, and can be shot loose. Past half its health it calls
## two at a time. No gun is ever lost: it comes back when it is empty, when it is shot loose, after
## HOLD seconds, and when ENDOFRAME falls.
## tests/tool_use_probe, tests/tool_use_shot, tests/tool_use_playtest.

signal called(who: Node3D)
signal took(gun: Weapon, rounds: int)
signal hung(why: String)               ## "empty", "loose" or "unknown"
signal returned(gun: Weapon)

enum Is { RESTING, CALLING, HUNG }

# Per difficulty: EASY, NORMAL, HARD.
const CALL := [2.2, 1.6, 1.25]         ## s it pulls before it has the gun
const AIM := [4.2, 5.8, 7.2]           ## m/s its aim follows you: you walk 6 and run 9
const DPS := [18.0, 30.0, 40.0]        ## the most a gun does to you in a second, whichever it is

const FIRST := 3.0                     ## s from its first sight of you to its first call
const REST := 7.0                      ## s from a gun's return to the next call ...
const REST_HOT := 4.5                  ## ... past half its health
const RETRY := 3.0                     ## s after a call that timed out
const FILLED := 0.6                    ## of the magazine, or it does not call
const REACH := 32.0                    ## m
const HIDDEN := 0.35                   ## s out of its sight until a call times out
const SETTLE := 0.8                    ## s it aims before the first round
const ON_YOU := 0.8                    ## m from you to its aim, or a slow gun waits ...
const NEAR_YOU := 2.5                  ## ... and a fast one
const HOLD := 12.0                     ## s it keeps a gun at most
const GUN_HP := 150.0                  ## to shoot one loose
const HANGS := {"empty": 4.5, "loose": 2.5, "unknown": 2.0} ## s it stands open
const OPEN := {"empty": 3.0, "loose": 2.0, "unknown": 2.0} ## times what a hit does to it meanwhile
const FLY := 0.4                       ## s a gun is in the air, either way
const LONG := 1.25                     ## m a gun is when it holds it
const BOLT := 26.0                     ## m/s of a round that flies
const LOOSE_SCORE := 100
const GREEN := Color(0.3, 1.0, 0.35)
const RED := Color(1.0, 0.2, 0.12)
const PROJECTILE := preload("res://scenes/weapons/projectile_drone.tscn")
const TEACH := "TOOL CALL: APEX ENDOFRAME takes the gun in your hand and fires the rounds that are in it. Get hidden, hold a small one, or be in the middle of a reload."

## A gun it has.
class Held:
	var gun: Weapon
	var wm: WeaponManager
	var who: Node3D
	var side := 1.0
	var rounds := 0
	var aim := Vector3.ZERO
	var wait := SETTLE
	var left := HOLD
	var age := 0.0
	var clicks := 0
	var from := Vector3.ZERO
	var full := false
	var body: StaticBody3D
	var hp: Damageable
	var cord: Tether                   ## from its optic
	var line: Tether                   ## where it aims
	var says: Label3D

var bulk := 5.0                        ## times ENDOFRAME's health here: it fell in 8 to 12 s
var boss: EnemyTerminator = null
var state := Is.RESTING
var held: Array[Held] = []

var _going: Array[Held] = []           ## on their way back
var _next := FIRST
var _left := 0.0
var _whole := 1.0                      ## s of the call that runs
var _hidden := 0.0
var _who: Node3D = null
var _arm := 1.0
var _cord: Tether
var _says: Label3D
var _t := 0.0

func _ready() -> void:
	add_to_group("tool_use")
	process_priority = 5 # after ENDOFRAME, whose model it bends
	_cord = Tether.make(GREEN, GREEN)
	add_child(_cord)
	_says = _label(44)
	add_child(_says)

static func _tier(of: Array) -> float:
	return float(of[clampi(GameState.difficulty, 0, of.size() - 1)])

# ---------- the rule ----------

func _physics_process(delta: float) -> void:
	_t += delta
	_fly_home(delta)
	if not is_instance_valid(boss):
		boss = null
		if not held.is_empty():
			_give_all_back()
		if int(_t * 60.0) % 10 == 0:
			_look_for_it()
		return
	if boss.state == EnemyBase.State.DEAD or boss.hp.invulnerable:
		return
	for h: Held in held.duplicate():
		_use(h, delta)
	if state != Is.RESTING or not held.is_empty():
		boss._beam_cd = maxf(boss._beam_cd, 1.6)
	match state:
		Is.RESTING:
			_next -= delta
			if _next <= 0.0 and _may_call():
				_call(boss.target)
		Is.CALLING: _pull(delta)
		Is.HUNG:
			_left -= delta
			if _left <= 0.0:
				_wake()

func _look_for_it() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		var b := e as EnemyTerminator
		if b == null or b.preview or b._rising or b.state == EnemyBase.State.DEAD:
			continue
		boss = b
		state = Is.RESTING
		_next = FIRST
		_arm = 1.0
		b.hp.max_health *= bulk
		b.hp.current_health *= bulk
		b.hp.health_changed.emit(b.hp.current_health, b.hp.max_health)
		b.hp.died.connect(_on_it_died)
		return

## How many guns it has at once.
func limit() -> int:
	return 2 if boss.boss_phase() >= 2 else 1

func _rest() -> float:
	return REST_HOT if limit() > 1 else REST

## A level's vote or a gene may stand on the same number: take our share of it out and put another in.
func _armour(to: float) -> void:
	boss.hp.soak *= to / _arm
	_arm = to

static func rack_of(who: Node3D) -> WeaponManager:
	return who.get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponManager if is_instance_valid(who) else null

static func _chest(who: Node3D) -> Vector3:
	return who.global_position + Vector3.UP * 0.8

static func _lives(who: Node3D) -> bool:
	if not is_instance_valid(who):
		return false
	var d := who.get_node_or_null("Damageable") as Damageable
	return d != null and d.is_alive()

func _clear(from: Vector3, to: Vector3) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()

## Something else has it: an EMP, a throw, ice.
func _is_out() -> bool:
	return boss._emp_t > 0.0 or boss._launch_t > 0.0 or boss.hijacked or boss.ice != null

func _may_call() -> bool:
	var who := boss.target
	if held.size() >= limit() or boss.base_owns_tick() or boss._beaming() or boss._burst_remaining > 0 or GameState.attack_grace_active():
		return false
	if not _lives(who) or not who.is_in_group("player") or boss.global_position.distance_to(who.global_position) > REACH:
		return false
	var wm := rack_of(who)
	if wm == null or wm.current == null or wm.weapons.size() < 2 or not _clear(boss._beam_origin(), _chest(who)):
		return false
	var gun := wm.current
	return gun.salvage or not gun.is_reloading() and gun.mag >= gun.eff_mag_size() * FILLED

func _call(who: Node3D) -> void:
	state = Is.CALLING
	_who = who
	_whole = _tier(CALL)
	_left = _whole
	_hidden = 0.0
	boss.driver = self
	AudioBus.play_synth_at("tool_call", boss._beam_origin(), 5.0, 1.6 / _whole)
	GameState.teach_once("tool_use", TEACH)
	called.emit(who)

func _pull(delta: float) -> void:
	var wm := rack_of(_who)
	if _is_out() or not _lives(_who) or wm == null or wm.current == null or wm.weapons.size() < 2:
		_call_off()
		return
	_hidden = 0.0 if _clear(boss._beam_origin(), _chest(_who)) else _hidden + delta
	if _hidden > HIDDEN:
		_call_off()
		_say("TIMED OUT", 1.4)
		return
	_left -= delta
	var k := 1.0 - clampf(_left / _whole, 0.0, 1.0)
	wm.pull = Vector3(randf_range(-0.006, 0.006) * k, randf_range(-0.006, 0.006) * k, -0.13 * k * k)
	if _left <= 0.0:
		_take(wm)

func _call_off() -> void:
	_let_go_of_hand()
	state = Is.RESTING
	_next = RETRY
	if boss.driver == self:
		boss.driver = null

func _let_go_of_hand() -> void:
	var wm := rack_of(_who)
	if wm:
		wm.pull = Vector3.ZERO
	_cord.visible = false

func _take(wm: WeaponManager) -> void:
	_let_go_of_hand()
	var gun := wm.current
	if gun.salvage: # a robot's own gun is on nobody's list
		_hang("unknown")
		return
	var from := gun.muzzle.global_position if gun.muzzle else _chest(_who)
	var rounds := wm.lend(gun)
	if rounds < 0:
		_call_off()
		return
	var h := Held.new()
	h.gun = gun
	h.wm = wm
	h.who = _who
	h.rounds = rounds
	h.from = from
	h.side = 1.0 if held.is_empty() or held[0].side < 0.0 else -1.0
	h.aim = _chest(_who).lerp(boss.global_position, 0.3) + Vector3.DOWN * 0.8 # it comes up to you from the floor
	_build(h)
	held.append(h)
	AudioBus.play_synth_at("tool_take", from, 5.0)
	took.emit(gun, rounds)
	if rounds == 0:
		_hang("empty")
		GameState.note_bad_call(boss.global_position)
		return
	state = Is.RESTING
	_next = 0.6 # the second of two; with one it waits for that to come home
	if boss.driver == self:
		boss.driver = null

func _hang(why: String) -> void:
	state = Is.HUNG
	_left = float(HANGS[why])
	boss.driver = self
	_armour(float(OPEN[why]))
	_say({"empty": "NO MAGAZINE", "loose": "TOOL LOST", "unknown": "UNKNOWN TOOL"}[why], _left)
	AudioBus.play_synth_at("tool_hang", boss._beam_origin(), 5.0)
	hung.emit(why)

func _wake() -> void:
	state = Is.RESTING
	_next = _rest()
	_armour(1.0)
	if boss.driver == self:
		boss.driver = null
	for h: Held in held.duplicate():
		if h.rounds <= 0:
			_send_back(h)

## Its tick while it calls or hangs (EnemyBase.driver): it stands.
func drive(e: EnemyBase, delta: float) -> void:
	e.velocity.x = 0.0
	e.velocity.z = 0.0
	e._apply_gravity(delta)
	e.move_and_slide()
	if state == Is.CALLING and is_instance_valid(e.target):
		e._face_target(delta)

# ---------- a gun it has ----------

## What a round of a gun does to a player `far` m away, and the seconds until the next.
static func does(gun: Weapon, far: float) -> Vector2:
	var d := gun.data
	var every := maxf(1.0 / maxf(d.fire_rate, 0.1), 0.09)
	var raw := d.damage * maxi(1, d.pellets) + d.splash_damage
	return Vector2(minf(6.0 + raw * 0.12, _tier(DPS) * every) * gun._range_mult(far), every)

func _place(h: Held) -> Vector3:
	var b := boss.global_transform.basis.orthonormalized()
	return boss.global_position + b * Vector3(1.25 * h.side, 2.45 + 0.06 * sin(_t * 3.0 + h.side), -0.15)

static func _tip(h: Held) -> Vector3:
	return h.body.global_transform * Vector3(0, 0, -LONG * 0.5)

func _use(h: Held, delta: float) -> void:
	h.age += delta
	var at := _place(h)
	h.body.global_position = h.from.lerp(at, ease(h.age / FLY, 0.4)) if h.age < FLY else at
	if not is_instance_valid(h.gun) or not _lives(h.who):
		_send_back(h)
		return
	if h.rounds <= 0: # it pulls the trigger all the same
		if h.age > FLY + 0.45 * h.clicks and h.clicks < 5:
			h.clicks += 1
			AudioBus.play_synth_at("empty_click", at, 6.0, 0.8)
		return
	if state == Is.HUNG or _is_out():
		return
	h.left -= delta
	if h.left <= 0.0:
		_send_back(h)
		return
	var chest := _chest(h.who)
	h.aim = h.aim.move_toward(chest, _tier(AIM) * delta)
	if h.aim.distance_to(at) > 0.3:
		h.body.look_at(h.aim, Vector3.UP)
	if h.age < FLY:
		return
	h.wait -= delta * boss.pace
	var slow := h.gun.data.fire_rate < 3.0
	if h.wait <= 0.0 and h.aim.distance_to(chest) < (ON_YOU if slow else NEAR_YOU) and _clear(_tip(h), chest):
		_shoot(h)

func _shoot(h: Held) -> void:
	var d := h.gun.data
	var from := _tip(h)
	var does_it := does(h.gun, from.distance_to(_chest(h.who)))
	h.wait = does_it.y
	var hurt := does_it.x / held.size() / maxi(1, d.pellets)
	var dir := boss.scatter_aim((h.aim - from).normalized())
	for i in maxi(1, d.pellets): # apart as far as yours are: that is why a shotgun is a gun for near
		var axis := Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5)
		_round(h, from, dir.rotated(axis.normalized(), randf() * deg_to_rad(d.spread_deg)), hurt)
	if d.muzzle_flash_scene:
		var fx := d.muzzle_flash_scene.instantiate() as Node3D
		h.body.add_child(fx)
		fx.position = Vector3(0, 0, -LONG * 0.5)
	var s := h.gun._resolve_sound(d.fire_sound, d.sound_id + "_fire" if d.sound_id != "" else "")
	if s:
		AudioBus.play_at(s, from, 0.0)
	h.rounds -= 1
	h.gun.mag = h.rounds
	if h.rounds <= 0:
		_send_back(h)

func _round(h: Held, from: Vector3, dir: Vector3, hurt: float) -> void:
	var d := h.gun.data
	if d.damage_type == WeaponData.DamageType.PROJECTILE:
		var p := PROJECTILE.instantiate()
		p.trail_color = d.tracer_color
		get_tree().current_scene.add_child(p)
		p.global_position = from
		p.launch(dir * BOLT, boss, hurt, 0.0, 0.0)
		return
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 90.0, 0b11)
	q.exclude = [boss.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var to: Vector3 = hit.get("position", from + dir * 90.0)
	var hp := (hit["collider"] as Node).get_node_or_null("Damageable") if not hit.is_empty() else null
	if hp:
		hp.apply_damage(hurt, boss)
	var tracer: PackedScene = d.tracer_scene if d.tracer_scene else boss.tracer_scene
	if tracer:
		var tr := tracer.instantiate()
		get_tree().current_scene.add_child(tr)
		tr.setup(from, to, d.tracer_color)

func _knocked_loose(h: Held) -> void:
	if not held.has(h) or not is_instance_valid(boss) or boss.state == EnemyBase.State.DEAD:
		return
	GameState.add_score(LOOSE_SCORE)
	_send_back(h)
	if state == Is.CALLING:
		_let_go_of_hand()
	if state != Is.HUNG:
		_hang("loose")

func _send_back(h: Held) -> void:
	held.erase(h)
	h.body.collision_layer = 0
	h.cord.visible = false
	h.line.visible = false
	h.says.visible = false
	h.from = h.body.global_position
	h.age = 0.0
	_going.append(h)
	_next = _rest()

func _fly_home(delta: float) -> void:
	for h: Held in _going.duplicate():
		h.age += delta
		if h.age < FLY and is_instance_valid(h.who):
			h.body.global_position = h.from.lerp(_chest(h.who) + Vector3.UP * 0.3, h.age / FLY)
			h.body.rotate_y(delta * 14.0)
			continue
		_going.erase(h)
		_hand_back(h)

func _hand_back(h: Held) -> void:
	h.body.queue_free()
	if not is_instance_valid(h.wm) or not h.wm.is_inside_tree() or not is_instance_valid(h.gun):
		return
	h.wm.give_back(h.gun, h.full)
	AudioBus.play_synth_ui("tool_back", -6.0)
	returned.emit(h.gun)

func _give_all_back() -> void:
	for h: Held in held + _going:
		h.full = true
		_hand_back(h)
	held.clear()
	_going.clear()

func _on_it_died(_by: Node) -> void:
	_let_go_of_hand()
	_give_all_back()
	state = Is.RESTING
	_says.visible = false

func _exit_tree() -> void:
	var wm := rack_of(_who)
	if wm:
		wm.pull = Vector3.ZERO
	for h: Held in held + _going:
		if is_instance_valid(h.wm) and h.wm.is_inside_tree() and not h.wm.is_queued_for_deletion() and is_instance_valid(h.gun):
			h.wm.give_back(h.gun, true)
	held.clear()
	_going.clear()

# ---------- what shows it ----------

func _process(_delta: float) -> void:
	if boss == null or not is_instance_valid(boss) or boss.state == EnemyBase.State.DEAD:
		return
	var eye := boss._beam_origin()
	if state == Is.CALLING:
		var wm := rack_of(_who)
		if wm and wm.current:
			var k := 1.0 - clampf(_left / _whole, 0.0, 1.0)
			var gun := wm.current
			_cord.span(eye, gun.muzzle.global_position if gun.muzzle else _chest(_who), 0.03 + 0.07 * k)
			_cord.charge(0.7 + 2.3 * k, -1.0, 0.0)
			_says.text = "tool_call: %s (%d)" % [gun.data.display_name, 0 if gun.is_reloading() else gun.mag]
			_says.modulate = Color(0.7, 2.2, 0.8)
			_says.visible = true
			_left_to_say = 0.0
	elif state == Is.HUNG and boss._model:
		boss._model.rotation.x = 0.34 + 0.03 * sin(_t * 23.0) # it stoops over what it cannot make out
	_says.global_position = boss.global_position + Vector3.UP * 3.5
	if state != Is.CALLING:
		_left_to_say -= _delta
		_says.visible = _left_to_say > 0.0
	for h in held:
		h.cord.span(eye, h.body.global_position, 0.05)
		h.cord.charge(1.3 if h.rounds > 0 else 0.4, 1.0, 0.0)
		h.says.global_position = h.body.global_position + Vector3.UP * 0.42
		h.says.text = "%s x%d" % [h.gun.data.display_name, h.rounds]
		var aims := h.rounds > 0 and h.age > FLY and state != Is.HUNG
		h.line.visible = aims
		if aims:
			var tip := _tip(h)
			var way := (h.aim - tip).normalized()
			var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(tip, tip + way * 60.0, 1))
			h.line.span(tip, hit.get("position", tip + way * 60.0), 0.022)
			h.line.charge(1.0 + 1.6 * clampf(1.0 - h.wait / SETTLE, 0.0, 1.0), 0.0, 0.0)

var _left_to_say := 0.0
func _say(text: String, secs: float) -> void:
	_says.text = tr(text)
	_says.modulate = Color(2.4, 0.9, 0.3)
	_left_to_say = secs

static func _label(size: int) -> Label3D:
	var l := Label3D.new()
	l.top_level = true
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = size
	l.pixel_size = 0.0075
	l.outline_size = 14
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.render_priority = 6
	l.outline_render_priority = 5
	l.visible = false
	return l

## The gun as it lies in a pickup, on a body that can be shot.
func _build(h: Held) -> void:
	h.body = StaticBody3D.new()
	h.body.collision_layer = 4
	h.body.collision_mask = 0
	h.body.top_level = true
	h.body.add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 0.6, LONG + 0.2)
	cs.shape = box
	h.body.add_child(cs)
	h.hp = Damageable.new()
	h.hp.name = "Damageable"
	h.hp.max_health = GUN_HP
	h.body.add_child(h.hp)
	var look := (load(h.gun.scene_file_path) as PackedScene).instantiate() as Weapon
	h.body.add_child(look)
	var long: float = Weapon.REAL_MODELS.get(h.gun.scene_file_path.get_file().get_basename(), {}).get("len", 0.6)
	look.scale = Vector3.ONE * (LONG / long)
	look.position = Vector3(0, 0, -(0.18 - long * 0.5)) * (LONG / long)
	h.cord = Tether.make(GREEN, GREEN)
	h.line = Tether.make(RED, RED)
	h.says = _label(34)
	h.says.modulate = Color(2.2, 0.8, 0.6)
	h.says.visible = true
	h.body.add_child(h.cord)
	h.body.add_child(h.line)
	h.body.add_child(h.says)
	var glow := OmniLight3D.new()
	glow.light_color = GREEN
	glow.light_energy = 1.6
	glow.omni_range = 2.6
	glow.position = Vector3(0, 0.5, -0.5)
	h.body.add_child(glow)
	add_child(h.body)
	look.lay_down()
	h.body.global_position = h.from
	h.hp.damaged.connect(func(_a: float, _by: Node) -> void:
		AudioBus.play_synth_at("impact_metal", h.body.global_position, 2.0, 1.5)
		look.position.y = 0.06)
	h.hp.died.connect(func(_by: Node) -> void: _knocked_loose(h))
