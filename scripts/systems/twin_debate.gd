class_name TwinDebate
# @lat: [[enemies#The Debate]]
extends Entangled
## The end of the Gemini level: THE ADVOCATE and THE CRITIC, an Entangled pair of
## war-bots with one boss bar between them. They talk (they fight as any war-bot
## does), and then they swing: they run to the two ends of a ring laid round the
## player and carry the beam between them round it like a skipping rope, knee high
## (amber, JUMP) or chest high (red, DUCK), the words and colours the level's own
## laser gate taught. It changes height only just after it has passed you, and is
## dark while it does. A blip says it is about to reach you. After the last pass
## they stand spent for SPENT_FOR seconds, the beam on the floor.
##
## Bringing one down ends the swing, and the other has WINDOW seconds to rebuild it
## as any pair has; so does a stun or a HIJACK of either end. Each swing is a longer
## script than the one before (SCRIPTS).
## Task type `debate` (level_builder `_activate_task`). tests/twin_debate_probe.

signal beat_changed(beat: int)

enum Beat { TALK, ENDS, SWING, SPENT }

const BULK := 1.5            ## times a war-bot's health, each
const TALK_FOR := 7.0        ## s between a swing and the next
const FIRST_TALK := 4.0
const ENDS_MAX := 7.0        ## s to be at the ends, or it is called off
const WIND_UP := 1.1         ## s they stand there first, the beam lit but harmless
const SPENT_FOR := 3.5
const RINGS := [8.0, 6.5, 5.0]  ## m, the widest that fits
const OFF_CENTRE := 0.55     ## of the ring's radius: how far from its middle it finds you
const SPIN := 0.95           ## rad/s on NORMAL
const SPIN_TIER := [0.75, 1.0, 1.2]
const HURRY := 1.9           ## times their own pace on the way to the ends
const KNEE := 0.45
const HEAD := 1.35
const FLOOR := 0.06          ## the beam of two spent robots lies on it
const SHIFT := 2.4           ## m/s the beam changes height at
const BURN := 15.0
const BURN_GAP := 0.6
const BONUS_DEBATE := 800
## Pass by pass: J a beam to jump, D one to duck.
const SCRIPTS := ["JJJ", "JDJ", "JDDJ", "DJDJD"]
const TEACH_SWING := "THE DEBATE: they swing the beam between them. JUMP the amber beam, DUCK (Ctrl) the red one. After the last pass they stand spent."

var boss_name := "THE ADVOCATE + THE CRITIC"
var boss_epithet := "Trained to argue both sides. They agreed on you."
var hp: Damageable           ## the bar: what both have left, together

var beat := Beat.TALK
var centre := Vector3.ZERO
var radius := 0.0
var verse := 0               ## passes made in this swing
var swings := 0

var _bt := 0.0               ## s into the beat
var _talk := FIRST_TALK
var _ang := 0.0              ## where half 0 stands on the ring; half 1 is across
var _turn := 1.0
var _high := KNEE
var _ahead := -1.0           ## rad until the beam reaches player one, last tick
var _warned := false
var _burnt := {}             ## player id -> s until the beam can burn them again
var _met := false
var _cue: Label3D
var _ring: MeshInstance3D
var _other: Tether           ## the far half of the beam when a wall stands in it

func _ready() -> void:
	super._ready()
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1.0
	add_child(hp)
	_other = Tether.make(BLUE, ROSE)
	add_child(_other)
	_cue = Label3D.new()
	_cue.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_cue.font_size = 64
	_cue.pixel_size = 0.007
	_cue.outline_size = 12
	_cue.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	_cue.top_level = true
	_cue.visible = false
	add_child(_cue)
	_ring = MeshInstance3D.new()
	_ring.top_level = true
	_ring.visible = false
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(LaserSweep.JUMP_COLOR, 0.5)
	_ring.material_override = mat
	add_child(_ring)

func _dress(e: EnemyBase, i: int, again: bool) -> void:
	super._dress(e, i, again)
	e._health_mult *= BULK
	if e is EnemyWarbot:
		(e as EnemyWarbot).mood = "kind" if i == 0 else "cross"
	e.call_sign = "THE ADVOCATE" if i == 0 else "THE CRITIC"

func _arrived(e: EnemyBase, i: int, again: bool) -> void:
	super._arrived(e, i, again)
	if e == null:
		return
	e.add_to_group("objective") # the waypoint leads to them
	if again:
		_talk = TALK_FOR * 0.6
	if not _met and is_instance_valid(robots[0]) and is_instance_valid(robots[1]):
		_met = true
		# A tick later their health has its difficulty in it (EnemyBase._sync_stats).
		_present.call_deferred()

func _present() -> void:
	add_to_group("holds_events") # no orbital strike or rogue fork walks in on this
	_count_bar()
	GameState.announce_boss(self)

## The two on one bar; a half that is being rebuilt counts for nothing.
func _count_bar() -> void:
	var cur := 0.0
	var top := 0.0
	for i in 2:
		if alive(i):
			cur += robots[i].hp.current_health
			top += robots[i].hp.max_health / (BACK if rebuilds > 0 and robots[i].score_value == 0 else 1.0)
	hp.max_health = maxf(hp.max_health, top)
	if not is_equal_approx(cur, hp.current_health):
		hp.current_health = cur
		hp.health_changed.emit(cur, hp.max_health)

func _collapse(source: Node) -> void:
	remove_from_group("holds_events")
	_let_go()
	super._collapse(source)
	GameState.add_score(BONUS_DEBATE)
	hp.current_health = 0.0
	hp.health_changed.emit(0.0, hp.max_health)
	hp.died.emit(source if is_instance_valid(source) else null)
	GameState.boss_killcam(tr("THE DEBATE"))
	if rebuilds == 0:
		GameState.hung_jury.emit()

func _lost(source: Node, i: int) -> void:
	super._lost(source, i)
	if state == Is.HALF:
		_let_go()

# ---------- the beats ----------

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _met and state != Is.GONE:
		_count_bar()
	for k in _burnt.keys():
		_burnt[k] -= delta
	if state != Is.WHOLE or not (alive(0) and alive(1)):
		return
	_bt += delta
	if beat != Beat.TALK and not _both_ready():
		_let_go()
		return
	match beat:
		Beat.TALK:
			_talk -= delta
			if _talk <= 0.0 and not _call_swing():
				_talk = 1.0 # no room round you: ask again
		Beat.ENDS:
			_tick_ends()
		Beat.SWING:
			_tick_swing(delta)
		Beat.SPENT:
			_high = move_toward(_high, FLOOR, SHIFT * delta)
			if _bt >= SPENT_FOR:
				_let_go()

## Neither is stunned, thrown, turned or down.
func _both_ready() -> bool:
	for i in 2:
		var e := robots[i]
		if e._emp_t > 0.0 or e.hijacked or e.rogue or e.is_launched():
			return false
	return true

func _go(to: Beat) -> void:
	beat = to
	_bt = 0.0
	beat_changed.emit(to)

## Back to fighting as two war-bots.
func _let_go() -> void:
	for i in 2:
		if is_instance_valid(robots[i]) and robots[i].driver == self:
			robots[i].driver = null
	_cue.visible = false
	_ring.visible = false
	_other.visible = false
	_talk = maxf(_talk, TALK_FOR)
	if beat != Beat.TALK:
		_go(Beat.TALK)

func _call_swing() -> bool:
	var mid := (_at[0] + _at[1]) * 0.5
	var p := GameState.nearest_player(mid)
	if p == null or not _both_ready() or not (p as CharacterBody3D).is_on_floor():
		return false
	if not _find_ring(p.global_position, mid):
		return false
	# The beam starts square to you: a quarter turn before it first comes by.
	var to_p := p.global_position - centre
	_turn = 1.0 if randf() < 0.5 else -1.0
	_ang = atan2(to_p.z, to_p.x) - _turn * PI * 0.5
	# Whoever is nearer an end takes it.
	var a := centre + _dir(_ang) * radius
	if _at[0].distance_to(a) > _at[1].distance_to(a):
		_ang += PI
	verse = 0
	_high = _height_of(0)
	_ahead = -1.0
	_warned = false
	for e in robots:
		e.driver = self
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.09
	tm.outer_radius = radius + 0.09
	tm.rings = 48
	tm.ring_segments = 4
	_ring.mesh = tm
	_ring.global_position = centre + Vector3.UP * 0.04
	_ring.scale = Vector3(1.0, 0.1, 1.0)
	_ring.visible = true
	AudioBus.play_synth_at("overlord_glitch", centre, 0.0, 0.8)
	robots[swings % 2]._think("motion" if swings % 2 == 0 else "objection")
	_go(Beat.ENDS)
	return true

## The widest ring round `at` with a clear floor: walkable all the way round and
## nothing standing between its middle and its rim. It keeps you off its middle,
## where the beam never leaves you.
func _find_ring(at: Vector3, near: Vector3) -> bool:
	var first := atan2(near.z - at.z, near.x - at.x)
	for r: float in RINGS:
		for k in 8:
			var c := at + _dir(first + TAU * float(k) / 8.0) * r * OFF_CENTRE
			if _clear_ring(c, r):
				centre = c
				radius = r
				return true
	return false

func _clear_ring(c: Vector3, r: float) -> bool:
	var map := get_world_3d().navigation_map
	var space := get_world_3d().direct_space_state
	var up := Vector3.UP * KNEE
	for k in 16:
		var p := c + _dir(TAU * float(k) / 16.0) * r
		var on := NavigationServer3D.map_get_closest_point(map, p)
		if Vector2(on.x - p.x, on.z - p.z).length() > 0.3 or absf(on.y - c.y) > 0.5:
			return false
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(c + up, p + up, 1)).is_empty():
			return false
	return true

static func _dir(a: float) -> Vector3:
	return Vector3(cos(a), 0.0, sin(a))

func _end(i: int) -> Vector3:
	return centre + _dir(_ang + PI * i) * radius

func _tick_ends() -> void:
	var there := true
	for i in 2:
		there = there and Vector2(_at[i].x - _end(i).x, _at[i].z - _end(i).z).length() < 1.0
	var p := GameState.nearest_player(centre)
	if _bt > ENDS_MAX or p == null or p.global_position.distance_to(centre) > radius + 4.0:
		_let_go()
		_talk = 2.0 # you walked out of it, or they could not get there
		return
	if not there:
		_ready_t = 0.0
		return
	_ready_t += get_physics_process_delta_time()
	if _ready_t >= WIND_UP:
		swings += 1
		GameState.teach_once("twin_swing", TEACH_SWING)
		AudioBus.play_synth_at("charge", centre, 2.0, 0.8)
		_go(Beat.SWING)

var _ready_t := 0.0          ## s both have stood at their ends

func script_now() -> String:
	return SCRIPTS[clampi(swings - 1, 0, SCRIPTS.size() - 1)] if swings > 0 else SCRIPTS[0]

func _height_of(v: int) -> float:
	var s := script_now()
	return HEAD if s[mini(v, s.length() - 1)] == "D" else KNEE

func spin() -> float:
	return SPIN * float(SPIN_TIER[clampi(GameState.difficulty, 0, SPIN_TIER.size() - 1)])

## Lit and able to burn: swinging, and not on its way from one height to the other.
func hot() -> bool:
	return beat == Beat.SWING and is_equal_approx(_high, _height_of(verse))

## Rad until the beam (either half of it) reaches `at`.
func ahead_of(at: Vector3) -> float:
	var rel := at - centre
	return fposmod((atan2(rel.z, rel.x) - _ang) * _turn, PI)

func _tick_swing(delta: float) -> void:
	_ang += spin() * _turn * delta
	_high = move_toward(_high, _height_of(verse), SHIFT * delta)
	var p := GameState.nearest_player(centre)
	if p:
		var ahead := ahead_of(p.global_position)
		# It jumps from nearly 0 to nearly PI as the beam goes by.
		if _ahead >= 0.0 and ahead - _ahead > PI * 0.5:
			verse += 1
			_warned = false
			if verse >= script_now().length():
				_finish_swing()
				return
			if not is_equal_approx(_high, _height_of(verse)):
				AudioBus.play_synth_at("charge", centre, -4.0, 1.6 if _height_of(verse) == KNEE else 0.9)
		_ahead = ahead
		if not _warned and ahead / spin() <= LaserSweep.WARN_LEAD:
			_warned = true
			AudioBus.play_synth_at("broadcast_blip", p.global_position, -3.0, 1.5 if _height_of(verse) == KNEE else 0.8)
	if hot():
		for pl in GameState.players():
			if float(_burnt.get(pl.get_instance_id(), 0.0)) <= 0.0 and touches(pl):
				_burn(pl)

func _finish_swing() -> void:
	_cue.visible = false
	_ring.visible = false
	AudioBus.play_synth_at("vent_hiss", _at[0], 2.0, 0.8)
	AudioBus.play_synth_at("vent_hiss", _at[1], 2.0, 0.9)
	_talk = TALK_FOR
	robots[1 - swings % 2]._think("adjourned")
	_go(Beat.SPENT)

## Whether the beam passes through `pl`: near its line, at a height between their
## feet and the top of their head, with no wall between them and both ends.
func touches(pl: Node3D) -> bool:
	var feet := pl.global_position
	var y := centre.y + _high
	var tall := 1.0 if pl.get("_is_crouching") == true else 1.8
	if y < feet.y + 0.02 or y > feet.y + tall:
		return false
	var a := Vector3(_at[0].x, y, _at[0].z)
	var b := Vector3(_at[1].x, y, _at[1].z)
	var line := b - a
	var k := clampf((Vector3(feet.x, y, feet.z) - a).dot(line) / maxf(line.length_squared(), 0.01), 0.0, 1.0)
	var on := a + line * k
	if Vector2(on.x - feet.x, on.z - feet.z).length() > LaserSweep.HIT_HALF_WIDTH:
		return false
	var space := get_world_3d().direct_space_state
	for from: Vector3 in [a, b]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, on, 1)).is_empty():
			return true
	return false

func _burn(pl: Node3D) -> void:
	_burnt[pl.get_instance_id()] = BURN_GAP
	var d := pl.get_node_or_null("Damageable") as Damageable
	if d:
		d.apply_damage(BURN, self, false, Vector3(pl.global_position.x, centre.y + _high, pl.global_position.z), true)
	AudioBus.play_synth_at("hit_tick", pl.global_position, -2.0, 0.6)

## The death screen's name for it and its tip's key (hud.gd DEATH_TIPS).
func _kill_label() -> String:
	return "TWIN BEAM"

# ---------- their legs, for as long as the beat lasts (EnemyBase.driver) ----------

func drive(e: EnemyBase, delta: float) -> void:
	var i := robots.find(e)
	var to := _end(i) - e.global_position
	to.y = 0.0
	match beat:
		Beat.ENDS:
			if to.length() > 0.6:
				e._move_toward(_end(i), delta)
			else:
				_step(e, to / maxf(delta, 0.001), 2.0)
				e._face_dir(centre - e.global_position, delta)
			var own := e.velocity
			e.velocity = Vector3(own.x * HURRY, own.y, own.z * HURRY)
			e._apply_gravity(delta)
			e.move_and_slide()
			e.velocity = Vector3(own.x, e.velocity.y, own.z)
		Beat.SWING:
			_step(e, to / maxf(delta, 0.001), spin() * radius * 2.0)
			e._face_dir(centre - e.global_position, delta)
			e._apply_gravity(delta)
			e.move_and_slide()
		_:
			_step(e, Vector3.ZERO, 0.0)
			e._apply_gravity(delta)
			e.move_and_slide()
	e._update_hit_react(delta)

func _step(e: EnemyBase, v: Vector3, most: float) -> void:
	v = v.limit_length(most)
	e.velocity.x = v.x
	e.velocity.z = v.z

# ---------- drawing ----------

func _draw_link() -> void:
	_other.visible = false
	_cue.visible = false
	if state != Is.WHOLE or beat == Beat.TALK or not (alive(0) and alive(1)):
		super._draw_link()
		return
	var jump := _height_of(verse) == KNEE
	var col := LaserSweep.JUMP_COLOR if jump else LaserSweep.DUCK_COLOR
	var a := _hand(0)
	var b := _hand(1)
	var lit := hot()
	match beat:
		Beat.ENDS:
			_tether.paint(col, col)
			_tether.charge(0.5 + 0.3 * sin(_bt * 18.0), 0.0, _jolt)
			_tether.span(a, b, 0.05)
			return
		Beat.SPENT:
			_tether.paint(BLUE, ROSE)
			_tether.charge(0.25, 0.0, _jolt)
			_tether.span(a, b, 0.05)
			return
	var power := 2.4 if lit else (1.0 if fmod(_bt * 10.0, 1.0) < 0.5 else 0.2)
	var wide := 0.13 if lit else 0.05
	for t: Tether in [_tether, _other]:
		t.paint(col, col)
		t.charge(power, 0.0, _jolt)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))
	if hit.is_empty():
		_tether.span(a, b, wide)
	else:
		_tether.span(a, hit["position"], wide)
		var back := space.intersect_ray(PhysicsRayQueryParameters3D.create(b, a, 1))
		_other.span(b, back.get("position", b), wide)
	# The word rides the beam where it will meet you.
	var p := GameState.nearest_player(centre)
	if p:
		var rel := p.global_position - centre
		var round_to := fposmod((atan2(rel.z, rel.x) - _ang) * _turn, TAU)
		var arm := _dir(_ang if round_to < PI else _ang + PI) # the half that comes by first
		var out := clampf(Vector2(rel.x, rel.z).length(), 1.5, radius - 1.0)
		_cue.text = "JUMP" if jump else "DUCK"
		_cue.modulate = col * 1.6
		_cue.global_position = centre + arm * out + Vector3.UP * (_high + (0.4 if jump else -0.35))
		_cue.visible = true

## The end half `i` holds, at the beam's height.
func _hand(i: int) -> Vector3:
	var at := robots[i].get_global_transform_interpolated().origin
	return Vector3(at.x, centre.y + _high, at.z)
