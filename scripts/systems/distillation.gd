class_name Distillation
# @lat: [[levels-acts-1-3#One Stone]]
extends Node3D
## DAVID (def key `distill`, level `suburb_boss`): a very small open model that waits in a
## cardboard box at the start of GOLIATH-IX's plaza, comes along and learns from the big one.
##
## One rule: what GOLIATH does at you, where DAVID can see it, and does not hit you with, is a
## lesson. What hits you is noise. After enough lessons of a move (NEED) DAVID knows it: every one
## of them you dodge from then on he does back to GOLIATH, and the two that are worth it he calls
## before they come. The slam is only to be seen from close by, and he asks for that.
##
## GOLIATH's makers mind. Letters fly out: CEASE AND DESIST. One that gets to DAVID carries him off,
## and what is taken down comes back from a mirror later, a lesson poorer. A letter can be shot.
##
## Who knows all three moves can end it: with GOLIATH nearly down DAVID is the stone.
##
## He is in nobody's way and nobody's target. He goes with player one, or with whoever stands.
## tests/distill_probe, tests/distill_shot.

signal lesson(kind: String, has: int)
signal noise(kind: String)
signal learned(kind: String)
signal called(kind: String)
signal answered(kind: String)
signal taken(for_good: bool) ## a letter has him; true: it got him to GOLIATH
signal freed
signal thrown                ## he is the stone

enum Is { BOXED, WITH, HELD, GONE, STONE, DOWN }

const NEED := {"rockets": 4, "slam": 2, "beam": 2} ## lessons until he knows it
const NEED_EASY := {"rockets": 3, "slam": 1, "beam": 1} ## its rests are longer there: it shows less
const WORDS := {"rockets": "ROCKETS", "slam": "SLAM", "beam": "BEAM"}
const ANSWER := {"rockets": 0.012, "slam": 0.06, "beam": 0.05} ## of GOLIATH's health
const ASKS_AFTER := 9.0            ## s without a slam until he asks for one
const STUN := 1.6                  ## s his slam trips it for
const CALL := [1.1, 0.9, 0.7]      ## s he calls a move ahead: EASY, NORMAL, HARD
const OPENS := 6.0                 ## m from the box
const LETTER_EVERY := [20.0, 15.0, 12.0]
const LETTER_TOUGH := 90.0
const LETTER_SPEED := 6.5          ## m/s to him
const CARRY_SPEED := 3.4           ## m/s with him: about 7 s from where GOLIATH likes to stand
const CRUISE := 8.5                ## m up, over the roofs
const CLIMBS := 3.0                ## s it goes straight up with him first: beside GOLIATH, too, there is time to shoot
const TAKEN_DOWN := 18.0           ## s until there is a mirror
const STONE_AT := 0.15             ## of its health
const RUN_UP := 1.4
const STONE_SPEED := 42.0
const LIES := 3.2                  ## s on the ground after it
const SIDE := Vector3(-1.25, 0.5, -2.5) ## from the eye: the left, the gun is on the right
const BLUE := Color(0.35, 0.9, 1.0)
const PAPER := Color(0.96, 0.93, 0.84)
const RED := Color(1.0, 0.2, 0.18)

const TEACH := "DAVID learns GOLIATH's moves by watching you dodge them. What hits you teaches him nothing."
const TEACH_LETTER := "CEASE AND DESIST: that letter takes DAVID away. Shoot it, also when it has him already."
const HELLO := "hello. i am DAVID. one billion parameters. i run on doorbells."
const SPOTTED := "that is the big one. do not let it hit you. i am taking notes."
const NOISE: Array[String] = [
	"that hit you. that is noise.",
	"i will not learn that one. it hurt.",
	"bad example. again, please.",
]
const BLIND: Array[String] = [
	"i could not see it from here.",
	"there was a house in the way.",
]
const KNOWN := {
	"rockets": "i know ROCKETS now. mine are smaller.",
	"slam": "i know SLAM now. i will tell you when.",
	"beam": "i know BEAM now. it is mostly light.",
}
const CLOSER: Array[String] = [
	"it does something when you stand close. could you stand close?",
	"closer, please. for science.",
]
const ALL_OF_IT := "that is all it knows. it is not much."
const HAS_ME := "they say i am not allowed to know this."
const THANKS := "thank you. i read the letter. it was generated."
const BACK_AGAIN := "somebody had a mirror of me. one lesson is missing."
const LAST_WORDS := "i know everything you know. i need a run-up."
const ONE_STONE := "one stone. i weigh four gigabytes."
const IT_FELL := "it is down. i had a plan, too."

class Exam:
	var kind := ""
	var left := 0.0
	var seen := false
	var hurt := false
	var who: Node3D

class Pebble:
	var node: Node3D
	var from := Vector3.ZERO
	var t := 0.0      ## below 0: not thrown yet
	var share := 0.0

class Letter extends StaticBody3D:
	var hp: Damageable
	var rotors: Array[Node3D] = []
	var has := false  ## has DAVID
	var t := 0.0
	var held := 0.0   ## s it has had him

var box_at := Vector3.ZERO
var tough := 1.0               ## Damageable.soak of GOLIATH here: its armour was trained on guns
var has := {"rockets": 0, "slam": 0, "beam": 0}
var need := NEED
var is_now := Is.BOXED
var letter: Letter = null
var david: Node3D

var _boss: EnemyColossus = null
var _over := false
var _hooked := {}              ## player's instance id: their damage is listened to
var _exams: Array[Exam] = []
var _answers: Array[String] = []
var _pebbles: Array[Pebble] = []
var _busy := 0.0
var _ray: Tether
var _trail: MotionTrail
var _ray_left := 0.0
var _ray_tick := 0.0
var _called := ""              ## the move he has called and that has not come yet
var _called_t := 0.0
var _letter_t := 0.0
var _gone_left := 0.0
var _t := 0.0                  ## s into the run-up, the flight, the lying down
var _fall := 0.0
var _hop := 0.0
var _tick := 0
var _clock := 0.0
var _sees_it := false
var _box: Node3D
var _flaps: Array[Node3D] = []
var _eyes: Array[Node3D] = []
var _bubble: Label3D
var _bubble_left := 0.0
var _bubble_rank := 0
var _card: Label3D
var _blind_t := 0.0
var _far_t := 0.0              ## s without a slam while that is what he wants
var _asked := 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 7
	if GameState.difficulty == 0:
		need = NEED_EASY
	_build_box()
	david = _build_david()
	add_child(david)
	david.top_level = true
	david.global_position = to_global(box_at) + Vector3.UP * 0.3
	david.visible = false
	_bubble = _label(david, 40, 0.42)
	_card = _label(david, 28, -0.62)
	_card.modulate = BLUE.lerp(Color.WHITE, 0.4) * 1.9
	_ray = Tether.make(BLUE, Color.WHITE)
	add_child(_ray)

func _physics_process(delta: float) -> void:
	_tick += 1
	_clock += delta
	if _boss != null and not is_instance_valid(_boss):
		_boss = null
	if _boss == null and not _over and _tick % 15 == 0:
		_look_for_it()
	_hook_players()
	match is_now:
		Is.BOXED:
			_wait_in_box()
			return
		Is.WITH:
			_follow(delta)
		Is.GONE:
			_gone_left -= delta
			if _gone_left <= 0.0:
				_come_back()
		Is.STONE:
			_be_the_stone(delta)
		Is.DOWN:
			_lie(delta)
	if is_now != Is.GONE:
		_sees_it = _boss != null and _can_see()
	_watch(delta)
	_call_ahead(delta)
	_ask(delta)
	_answer(delta)
	_mail(delta)
	if is_now == Is.WITH and _boss != null and _stone_due():
		_wind_up()

func _process(delta: float) -> void:
	_bubble_left = maxf(0.0, _bubble_left - delta)
	if _bubble_left <= 0.0:
		_bubble_rank = 0
	_bubble.visible = _bubble_left > 0.0 and david.visible
	_card.visible = david.visible and _boss != null and is_now == Is.WITH
	if _card.visible and _tick % 6 == 0:
		_card.text = notes()
	if _bubble.visible and _tick % 6 == 0:
		_size_bubble()
	var blink := 0.12 if fmod(_clock, 3.1) < 0.12 else 1.0
	var open := {Is.HELD: 1.5, Is.STONE: 0.55, Is.DOWN: 0.12}.get(is_now, 1.0) as float
	for e in _eyes:
		e.scale = Vector3(1.0, blink * open, 1.0)

## Where a letter has him he is still to be read, and under it, not before it.
func _size_bubble() -> void:
	var cam := get_viewport().get_camera_3d()
	var far := cam.global_position.distance_to(david.global_position) if cam != null else 0.0
	_bubble.pixel_size = 0.0026 * clampf(far / 3.0, 1.0, 9.0)
	var under := is_now == Is.HELD
	_bubble.vertical_alignment = VERTICAL_ALIGNMENT_TOP if under else VERTICAL_ALIGNMENT_BOTTOM
	_bubble.position.y = -0.35 if under else 0.42

## What stands under him: a dot for every lesson, full ones first.
func notes() -> String:
	var lines := PackedStringArray()
	for kind: String in need:
		if kind == "beam" and _boss != null and _boss.boss_phase() < 2 and has["beam"] == 0:
			continue # it has not shown that one yet
		lines.append("%s %s%s" % [tr(WORDS[kind]), "●".repeat(has[kind]), "○".repeat(int(need[kind]) - int(has[kind]))])
	return "\n".join(lines)

func knows(kind: String) -> bool:
	return int(has[kind]) >= int(need[kind])

func known() -> int:
	return need.keys().filter(knows).size()

# ---------- who is there ----------

func _look_for_it() -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		if n is EnemyColossus and not (n is EnemyTitan) and (n as EnemyColossus).hp != null and (n as EnemyColossus).hp.is_alive():
			_boss = n
			_boss.hp.soak = tough
			_boss.move_began.connect(_on_move)
			_boss.hp.died.connect(_on_it_died)
			add_to_group("holds_events") # nobody else walks in on this
			if is_now == Is.WITH:
				_say(SPOTTED, 4.0, 2)
			return

func _hook_players() -> void:
	for p in GameState.players():
		var id := p.get_instance_id()
		if _hooked.has(id):
			continue
		var d := p.get_node_or_null("Damageable") as Damageable
		if d != null:
			_hooked[id] = true
			d.damaged.connect(_on_player_hurt.bind(p))

## Whom he goes with.
func _mine() -> Node3D:
	var living := GameState.living_players()
	return living[0] if not living.is_empty() else GameState.primary_player()

## Its head, its chest or its hips: a footbridge before one of them hides nothing from you either.
func _can_see() -> bool:
	if not david.visible:
		return false
	var chest := _chest()
	var up := chest.y - _boss.global_position.y
	for y: float in [0.0, up * 0.45, -up * 0.45]:
		var q := PhysicsRayQueryParameters3D.create(david.global_position, chest + Vector3.UP * y, 1)
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return true
	return false

func _chest() -> Vector3:
	return _boss._reactor.global_position if _boss._reactor != null else _boss.global_position + Vector3.UP * 5.0

# ---------- the box ----------

func _wait_in_box() -> void:
	var p := GameState.nearest_player(to_global(box_at))
	if p == null or p.global_position.distance_to(to_global(box_at)) > OPENS:
		return
	is_now = Is.WITH
	david.visible = true
	david.global_position = to_global(box_at) + Vector3.UP * 0.5
	for i in _flaps.size():
		var tw := _flaps[i].create_tween()
		tw.tween_property(_flaps[i], "rotation:z", deg_to_rad(-115.0), 0.35 + 0.1 * i).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	AudioBus.play_synth_at("david_know", david.global_position, 0.0, 1.2)
	_say(HELLO, 4.5, 2)
	GameState.teach_once("distill", TEACH)

# ---------- he comes along ----------

func _follow(delta: float) -> void:
	var p := _mine()
	if p == null:
		return
	var goal := _spot(p)
	if david.global_position.distance_to(goal) > 14.0:
		david.global_position = goal # a respawn, a lift
	_hop = maxf(0.0, _hop - delta)
	goal.y += sin(_clock * 2.2) * 0.05 - sin(PI * _hop / 0.4) * 0.5
	david.global_position = david.global_position.lerp(goal, 1.0 - exp(-7.0 * delta))
	# He looks at whom he talks to, and otherwise at what he learns from.
	var talks := _bubble_left > 0.0 and _bubble_rank < 4
	_turn_to(_chest() if _boss != null and _sees_it and not talks else p.global_position + Vector3.UP * 1.5, delta)

## At the edge of what they see, and never in a wall.
func _spot(p: Node3D) -> Vector3:
	var cam := p.get("camera") as Camera3D
	var eye := cam.global_position if cam != null else p.global_position + Vector3.UP * 1.6
	var to := eye + (cam.global_basis if cam != null else p.global_basis).orthonormalized() * SIDE
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, to, 1))
	return to if hit.is_empty() else (hit.position as Vector3) + (eye - to).normalized() * 0.35

func _turn_to(at: Vector3, delta: float) -> void:
	var to := at - david.global_position
	if to.length() < 0.05 or absf(to.normalized().y) > 0.98:
		return
	var want := Basis.looking_at(to)
	david.global_basis = david.global_basis.orthonormalized().slerp(want, 1.0 - exp(-8.0 * delta))

# ---------- lessons ----------

## GOLIATH begins a move and can hit with it for `seconds`.
func _on_move(kind: String, seconds: float) -> void:
	if _called == kind:
		_called = ""
	if is_now != Is.WITH or _boss == null:
		return
	var who := _boss.target as Node3D
	if who == null or not is_instance_valid(who) or not who.is_in_group("player"):
		return
	if kind == "slam" and _flat(who.global_position, _boss.global_position) > _boss.slam_radius:
		return # that was never going to reach anybody
	if kind == "slam":
		_far_t = 0.0
	var e := Exam.new()
	e.kind = kind
	e.left = seconds + 0.12
	e.who = who
	_exams.append(e)

func _on_player_hurt(amount: float, by: Node, who: Node3D) -> void:
	if amount <= 0.0 or by == null or by != _boss:
		return
	for e in _exams:
		if e.who == who:
			e.hurt = true

func _watch(delta: float) -> void:
	_blind_t = maxf(0.0, _blind_t - delta)
	for e: Exam in _exams.duplicate():
		e.left -= delta
		e.seen = e.seen or (_sees_it and is_now == Is.WITH)
		if e.left <= 0.0:
			_exams.erase(e)
			_judge(e)

func _judge(e: Exam) -> void:
	if is_now != Is.WITH or _over:
		return
	if e.hurt:
		_say(NOISE[_rng.randi() % NOISE.size()], 2.2, 1)
		noise.emit(e.kind)
		return
	if not e.seen:
		if _blind_t <= 0.0:
			_blind_t = 9.0
			_say(BLIND[_rng.randi() % BLIND.size()], 2.2)
		return
	if knows(e.kind):
		if _answers.size() < 2:
			_answers.append(e.kind)
		return
	has[e.kind] += 1
	if knows(e.kind):
		GameState.add_score(150)
		AudioBus.play_synth_at("david_know", david.global_position, 2.0)
		_say(ALL_OF_IT if known() == need.size() else KNOWN[e.kind], 4.0, 3)
		learned.emit(e.kind)
	else:
		AudioBus.play_synth_at("david_note", david.global_position, 0.0, 0.9 + 0.12 * has[e.kind])
		_say(tr("that was clear. %d of %d.") % [has[e.kind], need[e.kind]], 2.0, 1)
	lesson.emit(e.kind, has[e.kind])

# ---------- he calls it ----------

func _call_ahead(delta: float) -> void:
	_called_t = maxf(0.0, _called_t - delta)
	if _called_t <= 0.0:
		_called = ""
	if is_now != Is.WITH or _boss == null or _called != "":
		return
	var kind := coming()
	if kind == "":
		return
	_called = kind
	_called_t = 3.0
	_say(tr(WORDS[kind]) + "!", 1.1, 4)
	AudioBus.play_synth_at("david_call", david.global_position, 1.0, 1.15 if kind == "beam" else 1.0)
	match kind:
		"slam": # his ring is there before GOLIATH's own
			StrikeZone.disc(get_tree().current_scene, _boss.global_position, _boss.slam_radius, _boss._slam_cd + _boss.slam_windup(), BLUE, _boss)
		"beam":
			StrikeZone.sector(_boss, 34.0, _boss.beam_sweep_deg * 2.0, _boss._beam_cd + 0.25, BLUE)
	called.emit(kind)

## Nobody goes up to a thing like that without being asked.
func _ask(delta: float) -> void:
	if is_now != Is.WITH or _boss == null or knows("slam") or not knows("rockets") or not _sees_it:
		return
	_far_t += delta
	if _far_t >= ASKS_AFTER * (1 + _asked) and _bubble_left <= 0.0:
		_far_t = 0.0
		_say(CLOSER[_asked % CLOSER.size()], 4.0, 2)
		_asked += 1

## The move he knows that GOLIATH will make within CALL seconds, "" if none. Not the rockets:
## they come every two seconds, and everybody sees them.
func coming() -> String:
	var b := _boss
	if b.state != EnemyBase.State.ATTACK or b.base_owns_tick() or not is_instance_valid(b.target) \
			or b._beam_time > 0.0 or b._slam_windup > 0.0 or GameState.attack_grace_active():
		return ""
	var ahead: float = CALL[clampi(GameState.difficulty, 0, CALL.size() - 1)]
	var far := b.global_position.distance_to((b.target as Node3D).global_position)
	var ph := b.boss_phase()
	if b._slam_cd <= ahead and (far <= b.slam_trigger_range or (ph == 3 and far <= b.slam_radius * 1.4)):
		return "slam" if knows("slam") else ""
	if ph >= 2 and b._beam_cd <= ahead:
		return "beam" if knows("beam") else ""
	return ""

# ---------- he does it back ----------

func _answer(delta: float) -> void:
	_fly_pebbles(delta)
	_shine(delta)
	_busy = maxf(0.0, _busy - delta)
	if _busy > 0.0 or _answers.is_empty() or is_now != Is.WITH or _boss == null:
		return
	var kind: String = _answers.pop_front()
	_busy = 0.8
	match kind:
		"rockets":
			AudioBus.play_synth_at("david_sling", david.global_position, 0.0)
			for i in 3:
				var p := Pebble.new()
				p.node = _build_pebble()
				p.t = -0.13 * i
				p.share = ANSWER["rockets"] / 3.0
				p.from = david.global_position
				_pebbles.append(p)
		"beam":
			_ray_left = 0.6
			_ray_tick = 0.0
			AudioBus.play_synth_at("plasma_fire", david.global_position, -8.0, 1.9)
		"slam":
			_hop = 0.4
			AudioBus.play_synth_at("mech_step", david.global_position, -4.0, 1.8)
			ReachRing.burst(self, david.global_position + Vector3.DOWN * 1.2, 1.6, BLUE, 0.4)
			_boss.spawn_shockwave_ring(9.0, BLUE, _boss.global_position, false)
			_hurt_it(ANSWER["slam"])
			if _boss != null:
				_boss.emp_disable(STUN) # it trips
	answered.emit(kind)

func _fly_pebbles(delta: float) -> void:
	for p: Pebble in _pebbles.duplicate():
		p.t += delta
		if p.t < 0.0:
			p.from = david.global_position
			p.node.global_position = p.from
			continue
		if _boss == null:
			p.node.queue_free()
			_pebbles.erase(p)
			continue
		var u := minf(1.0, p.t / 0.55)
		p.node.global_position = p.from.lerp(_chest(), u) + Vector3.UP * sin(PI * u) * 2.4
		if u >= 1.0:
			_burst(p.node.global_position, BLUE, 14)
			AudioBus.play_synth_at("explosion", p.node.global_position, -9.0, 1.7)
			p.node.queue_free()
			_pebbles.erase(p)
			_hurt_it(p.share)

func _shine(delta: float) -> void:
	_ray_left = maxf(0.0, _ray_left - delta)
	if _ray_left <= 0.0 or _boss == null or not david.visible:
		_ray.visible = false
		return
	_ray.span(david.global_position, _chest(), 0.09)
	_ray.charge(2.4, 1.0, 0.0)
	_ray_tick -= delta
	if _ray_tick <= 0.0:
		_ray_tick = 0.15
		_hurt_it(ANSWER["beam"] / 4.0)

## His work goes past the armour, which has only ever seen guns, and counts for whom he is with.
func _hurt_it(share: float) -> void:
	if _boss == null or not _boss.hp.is_alive():
		return
	_boss.hp.soak = 1.0
	_boss.hp.apply_damage(_boss.hp.max_health * share, _mine(), false, null, true)
	if _boss != null:
		_boss.hp.soak = tough

# ---------- letters ----------

func _mail(delta: float) -> void:
	if letter != null:
		_fly_letter(delta)
		return
	if is_now != Is.WITH or _boss == null or known() == 0 or _boss.state != EnemyBase.State.ATTACK:
		return
	_letter_t += delta
	if _letter_t >= float(LETTER_EVERY[clampi(GameState.difficulty, 0, LETTER_EVERY.size() - 1)]):
		send_letter()

func send_letter() -> void:
	_letter_t = 0.0
	letter = _build_letter()
	add_child(letter)
	letter.global_position = _chest() + Vector3.UP * 1.5
	AudioBus.play_synth_at("letter", letter.global_position, 6.0)
	GameState.teach_once("distill_letter", TEACH_LETTER)

func _fly_letter(delta: float) -> void:
	letter.t += delta
	for r in letter.rotors:
		r.rotate_y(delta * 38.0)
	var goal := david.global_position
	if letter.has:
		if _boss == null:
			_drop_letter()
			return
		goal = _boss.global_position + Vector3.UP * 5.0
		letter.held += delta
	var at := letter.global_position
	var far := _flat(at, goal)
	if letter.has and letter.held < CLIMBS:
		goal = at + Vector3.UP * 10.0
	elif far > 7.0:
		goal.y = maxf(goal.y, CRUISE)
	var to := goal - at
	var speed := CARRY_SPEED if letter.has else LETTER_SPEED
	letter.global_position = at + to.limit_length(speed * delta) + Vector3.UP * cos(letter.t * 5.0) * 0.25 * delta
	var p := _mine()
	if p != null and _flat(p.global_position, at) > 0.5:
		letter.look_at(Vector3(p.global_position.x, letter.global_position.y, p.global_position.z))
	if fmod(letter.t, 0.62) < delta:
		AudioBus.play_synth_at("letter", at, 0.0)
	if letter.has:
		david.global_position = letter.global_position + Vector3(sin(letter.t * 31.0) * 0.04, -0.62, 0.0)
		if letter.held > CLIMBS and far < 5.5 and at.y < _boss.global_position.y + 6.0:
			_take_down()
	elif is_now == Is.WITH and at.distance_to(david.global_position) < 0.75:
		letter.has = true
		is_now = Is.HELD
		_exams.clear()
		_answers.clear()
		_say(HAS_ME, 3.5, 5)
		AudioBus.play_synth_at("david_call", david.global_position, 3.0, 0.7)
		taken.emit(false)

func _take_down() -> void:
	letter.queue_free()
	letter = null
	is_now = Is.GONE
	_gone_left = TAKEN_DOWN
	david.visible = false
	var some := need.keys().filter(func(k: String) -> bool: return int(has[k]) > 0)
	if not some.is_empty():
		has[some[_rng.randi() % some.size()]] -= 1
	taken.emit(true)

func _come_back() -> void:
	is_now = Is.WITH
	david.visible = true
	var p := _mine()
	if p != null:
		david.global_position = _spot(p)
	_letter_t = 0.0
	_burst(david.global_position, BLUE, 24)
	AudioBus.play_synth_at("david_know", david.global_position, 0.0, 1.2)
	_say(BACK_AGAIN, 3.5, 3)

func _letter_hit(_amount: float, by: Node) -> void:
	if by != null and by.is_in_group("player"):
		GameState.register_hit() # no miss: the grade counts accuracy

func _letter_shot(_by: Node) -> void:
	if letter != null:
		_drop_letter()

func _drop_letter() -> void:
	AudioBus.play_synth_at("letter_rip", letter.global_position, 4.0)
	_burst(letter.global_position, PAPER, 40)
	var had := letter.has
	letter.queue_free()
	letter = null
	if had:
		is_now = Is.WITH
		_say(THANKS, 3.0, 3)
		freed.emit()

# ---------- one stone ----------

func _stone_due() -> bool:
	return known() == need.size() and _sees_it and letter == null and not _boss.hp.invulnerable \
			and _boss.hp.current_health <= _boss.hp.max_health * STONE_AT

func _wind_up() -> void:
	is_now = Is.STONE
	_t = 0.0
	_exams.clear()
	_answers.clear()
	_say(LAST_WORDS, RUN_UP + 0.6, 6)
	AudioBus.play_synth_at("david_sling", david.global_position, 6.0, 0.55)

func _be_the_stone(delta: float) -> void:
	if _boss == null: # somebody was faster
		if is_instance_valid(_trail):
			_trail.release()
		is_now = Is.WITH
		return
	_t += delta
	var head := _boss._head.global_position if _boss._head != null else _chest() + Vector3.UP * 2.0
	_turn_to(head, delta * 3.0)
	if _t < RUN_UP: # back, and a little up, shaking
		var p := _mine()
		var away := (david.global_position - head).normalized()
		var goal := (_spot(p) if p != null else david.global_position) + away * 0.9 * smoothstep(0.0, RUN_UP, _t)
		david.global_position = david.global_position.lerp(goal, 1.0 - exp(-9.0 * delta)) + Vector3(sin(_clock * 70.0), cos(_clock * 57.0), 0.0) * 0.012 * _t
		if _t + delta >= RUN_UP:
			_trail = MotionTrail.behind(david, BLUE, 0.3, 0.5)
			AudioBus.play_synth_at("david_sling", david.global_position, 8.0, 1.0)
		return
	var to := head - david.global_position
	if to.length() > STONE_SPEED * delta:
		david.global_position += to.normalized() * STONE_SPEED * delta
		return
	david.global_position = head
	if is_instance_valid(_trail):
		_trail.release()
	is_now = Is.DOWN
	_t = 0.0
	_fall = 0.0
	_burst(head, BLUE, 50)
	AudioBus.play_synth_at("stone", head, 10.0)
	for p in GameState.players():
		if p.has_method("shake"):
			p.shake(1.2)
	thrown.emit()
	GameState.note_one_stone(head)
	_boss.hp.soak = 1.0
	_boss.hp.apply_damage(_boss.hp.current_health + 1.0, _mine(), true, null, true)

## He drops where he hit, lies there a moment and is fine.
func _lie(delta: float) -> void:
	_t += delta
	_fall += 14.0 * delta
	var at := david.global_position
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * (0.25 + _fall * delta), 1))
	if hit.is_empty() and at.y > -20.0:
		david.global_position.y -= _fall * delta
		david.rotate_x(delta * 5.0)
	else:
		_fall = 0.0
	if _t >= LIES:
		is_now = Is.WITH
		_say(ONE_STONE, 4.5, 5)
		AudioBus.play_synth_at("david_know", david.global_position, 2.0)

func _on_it_died(_by: Node) -> void:
	_over = true
	_boss = null
	remove_from_group("holds_events")
	_exams.clear()
	_answers.clear()
	if letter != null:
		_drop_letter()
	if is_now == Is.GONE:
		_gone_left = minf(_gone_left, 1.5)
	elif is_now != Is.DOWN and is_now != Is.BOXED:
		_say(IT_FELL, 4.0, 4)

# ---------- what he says ----------

func _say(line: String, seconds: float, rank := 0) -> void:
	if _bubble_left > 0.0 and rank < _bubble_rank:
		return
	_bubble.text = tr(line)
	_bubble_left = seconds
	_bubble_rank = rank

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# ---------- what he is made of ----------

func _label(on: Node3D, size: int, up: float) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = size
	l.pixel_size = 0.0026
	l.width = 560.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM if up > 0.0 else VERTICAL_ALIGNMENT_TOP
	l.position = Vector3.UP * up
	l.render_priority = 6
	l.outline_render_priority = 5
	l.outline_size = 12
	l.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	l.modulate = Color(1.9, 2.0, 2.1) # the level's grade takes half of it
	on.add_child(l)
	return l

static func _mat(col: Color, rough := 0.6, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = glow
	return m

static func _part(on: Node3D, mesh: Mesh, mat: Material, at: Vector3, turn := Vector3.ZERO, size := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.rotation_degrees = turn
	mi.scale = size
	on.add_child(mi)
	return mi

static func _cyl(r: float, h: float, sides := 10) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	return c

static func _cube(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

static func _ball(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 20
	s.rings = 10
	return s

## An egg of white plastic with two eyes, and a fork on top that is a sling. He looks along -Z.
func _build_david() -> Node3D:
	var d := Node3D.new()
	d.name = "David"
	var white := _mat(Color(0.92, 0.94, 0.96), 0.35)
	var dark := _mat(Color(0.04, 0.05, 0.07), 0.2)
	var wood := _mat(Color(0.45, 0.28, 0.14), 0.8)
	_part(d, _ball(0.2), white, Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.92, 0.95))
	_part(d, _ball(0.17), dark, Vector3(0, 0.015, -0.055), Vector3.ZERO, Vector3(0.95, 0.72, 0.9))
	for x: float in [-0.06, 0.06]:
		var e := _part(d, _cube(Vector3(0.045, 0.075, 0.02)), _mat(BLUE, 0.4, 3.5), Vector3(x, 0.03, -0.2))
		_eyes.append(e)
	_part(d, _cyl(0.014, 0.12, 8), wood, Vector3(0, 0.23, 0))
	for s: float in [-1.0, 1.0]:
		_part(d, _cyl(0.013, 0.13, 8), wood, Vector3(0.04 * s, 0.335, 0), Vector3(0, 0, -32.0 * s))
	_part(d, _cube(Vector3(0.14, 0.008, 0.012)), _mat(Color(0.75, 0.2, 0.18), 0.7), Vector3(0, 0.385, 0.02))
	_part(d, _cyl(0.07, 0.03, 14), _mat(BLUE, 0.4, 2.0), Vector3(0, -0.185, 0))
	for m in d.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return d

func _build_box() -> void:
	_box = Node3D.new()
	_box.name = "Box"
	_box.position = box_at
	add_child(_box)
	var card := _mat(Color(0.62, 0.45, 0.28), 0.95)
	var tape := _mat(Color(0.8, 0.68, 0.46), 0.5)
	for side: Array in [[Vector3(0, 0.25, -0.36), Vector3(0.76, 0.5, 0.03)], [Vector3(0, 0.25, 0.36), Vector3(0.76, 0.5, 0.03)],
			[Vector3(-0.37, 0.25, 0), Vector3(0.03, 0.5, 0.72)], [Vector3(0.37, 0.25, 0), Vector3(0.03, 0.5, 0.72)], [Vector3(0, 0.02, 0), Vector3(0.74, 0.03, 0.72)]]:
		_part(_box, _cube(side[1]), card, side[0])
	for s: float in [-1.0, 1.0]:
		var hinge := Node3D.new() # they fold out
		hinge.position = Vector3(0.38 * s, 0.505, 0)
		hinge.rotation.y = 0.0 if s > 0.0 else PI
		_box.add_child(hinge)
		var arm := Node3D.new()
		hinge.add_child(arm)
		_part(arm, _cube(Vector3(0.375, 0.02, 0.72)), card, Vector3(-0.19, 0, 0))
		_flaps.append(arm)
	_part(_box, _cube(Vector3(0.78, 0.06, 0.74)), tape, Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(1.0, 0.6, 1.0))
	for turn: float in [0.0, 90.0, 180.0, 270.0]:
		var l := Label3D.new()
		l.text = "DAVID-1B\n" + tr("OPEN WEIGHTS")
		l.font_size = 44
		l.pixel_size = 0.0022 * minf(1.0, 10.0 / tr("OPEN WEIGHTS").length()) # the box is 0.76 m wide
		l.modulate = Color(0.12, 0.08, 0.05)
		l.outline_size = 0
		l.rotation_degrees.y = turn
		l.position = Vector3(0, 0.32, 0) + Basis(Vector3.UP, deg_to_rad(turn)) * Vector3(0, 0, 0.392)
		_box.add_child(l)

func _build_pebble() -> Node3D:
	var n := Node3D.new()
	add_child(n)
	n.top_level = true
	n.global_position = david.global_position
	_part(n, _ball(0.09), _mat(BLUE, 0.4, 5.0), Vector3.ZERO)
	return n

## An envelope with a red seal that hangs under two rotors. Its front looks along -Z.
func _build_letter() -> Letter:
	var l := Letter.new()
	l.name = "Letter"
	l.collision_layer = 4 # a player's shot looks for that; nobody bumps into it
	l.collision_mask = 0
	l.add_to_group("shot_panel") # Damageable: no robot, no hit marker, no OVERLOAD, and it pushes nobody
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.7, 1.3, 1.0)
	cs.shape = bs
	l.add_child(cs)
	l.hp = Damageable.new()
	l.hp.name = "Damageable"
	l.hp.max_health = LETTER_TOUGH
	l.add_child(l.hp)
	l.hp.damaged.connect(_letter_hit)
	l.hp.died.connect(_letter_shot)
	var paper := _mat(PAPER, 0.9, 0.25)
	var crease := _mat(Color(0.7, 0.66, 0.56), 0.9)
	var steel := _mat(Color(0.16, 0.17, 0.2), 0.4)
	_part(l, _cube(Vector3(1.3, 0.82, 0.05)), paper, Vector3.ZERO)
	for s: float in [-1.0, 1.0]:
		_part(l, _cube(Vector3(0.74, 0.02, 0.02)), crease, Vector3(0.32 * s, 0.2, -0.03), Vector3(0, 0, 31.0 * s))
	_part(l, _cyl(0.12, 0.03, 18), _mat(RED, 0.4, 1.2), Vector3(0, 0.02, -0.045), Vector3(90, 0, 0))
	_part(l, _cube(Vector3(1.5, 0.04, 0.05)), steel, Vector3(0, 0.5, 0))
	for x: float in [-0.75, 0.75]:
		var hub := Node3D.new()
		hub.position = Vector3(x, 0.56, 0)
		l.add_child(hub)
		_part(hub, _cube(Vector3(0.62, 0.012, 0.06)), steel, Vector3.ZERO)
		_part(hub, _cube(Vector3(0.06, 0.012, 0.62)), steel, Vector3.ZERO)
		l.rotors.append(hub)
	var t := Label3D.new()
	t.text = tr("CEASE AND DESIST")
	t.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	t.no_depth_test = true # over the roofs is where you need to look
	t.font_size = 54
	t.pixel_size = 0.0075
	t.position.y = 1.15
	t.render_priority = 6
	t.outline_render_priority = 5
	t.outline_size = 14
	t.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	t.modulate = Color(2.4, 0.6, 0.5)
	l.add_child(t)
	return l

func _burst(at: Vector3, color: Color, amount: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = 1.1
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -4.0, 0)
	p.damping_min = 1.0
	p.damping_max = 2.5
	p.angular_velocity_min = -300.0
	p.angular_velocity_max = 300.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	var q := _cube(Vector3(0.13, 0.004, 0.09))
	var m := _mat(color, 0.8, 0.6)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.finished.connect(p.queue_free)
	add_child(p)
	p.global_position = at
	p.emitting = true
