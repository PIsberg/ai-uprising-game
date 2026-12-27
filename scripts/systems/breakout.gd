class_name Breakout
# @lat: [[level-system#The Hall of Solved Games#Breakout, 2013]]
extends Node3D
## Breakout from the inside (level `museum`). A square ball of light goes up and down a hall
## of 40 x 54 m; at the far end a paddle guards a wall of bricks, and behind the bricks is the
## score. You have no paddle, you have guns: a shot pushes the ball where it goes, and a ball
## hit on its left side goes to the right. Put it through the wall and against the score three
## times (two on EASY, four on HARD). The paddle is moved by PaddleMind, which begins with nothing and learns from every
## ball: it gets good at what you do, and has no idea about what you have not done yet.
##   the ball hits you      it hurts, and comes off you
##   it gets past you       the machine is paid: a brick is put back
##   you hit it hard        from 21 m/s it burns, and goes through a brick instead of off it
##   it is past the paddle  it is out of your hands: nothing you shoot moves it
## -z is the far end. tests/paddle_mind_probe, tests/breakout_probe.

signal began
signal judged(caught: bool)      ## a ball reached the paddle's line
signal broke(left: int)
signal scored(n: int)
signal beaten

const HALF := 20.0               ## of the hall's width
const SOUTH := 27.0              ## the wall behind the player
const LINE := -14.0              ## where the paddle moves
const BRICKS := -19.0            ## the front of the first row
const NORTH := -27.0             ## the score
const COLS := 10
const ROWS := 3
const BRICK := Vector2(4.0, 1.8) ## across and deep
const TALL: Array[float] = [2.6, 3.7, 4.8]
const COLOURS: Array[Color] = [Color(0.95, 0.75, 0.12), Color(0.95, 0.42, 0.08), Color(0.9, 0.1, 0.12)]
const R := 1.1                   ## half the ball
const PADDLE := Vector3(6.0, 2.4, 1.2)
const KEEP_OUT := -9.0           ## no player north of this while it plays
const GOALS: Array[int] = [2, 3, 4]               ## that win, by difficulty
const BASE: Array[float] = [13.0, 15.5, 18.0]     ## m/s of a rally, by difficulty
const REACH: Array[float] = [7.5, 9.0, 10.5]      ## m/s of the paddle
const DULL: Array[float] = [0.1, 0.15, 0.2]       ## how much chance goes with each ball
const BITE: Array[float] = [14.0, 22.0, 30.0]
const TOP := 28.0                ## m/s, whatever you do to it
const HOT := 21.0                ## m/s from which it goes through a brick and does not turn
const COOLS := 5.0               ## m/s it loses to each of those
const DREAMS := 260
const TEACH := "SHOOT THE BALL: it goes where your shot pushes it. Hit it on its left side and it goes right. Get it through the bricks and against the wall behind them."
const TEACH_HOT := "Hit it again as it flies away from you: a BURNING ball goes straight through a brick."
const TEACH_LEARN := "⚠ IT LEARNS from every ball you play. Do something it has not seen: another side, another angle, later."

var on := false
var done := false
var ball: Ball
var paddle: Paddle
var mind := PaddleMind.new()
var bricks := {}                 ## (column, row) -> Brick
var goals := 0
var enough := 3                  ## goals that win
var caught := 0
var missed := 0
var history: Array[bool] = []
var pushes := 0

var _flight := PackedVector3Array()
var _tick := 0.0
var _go := 0
var _wait := 0.0                 ## s until the ball is served
var _dreams := 0
var _behind := false             ## the ball is past the paddle
var _hurt := {}
var _gone: Array[Vector2i] = []  ## bricks in the order they went
var _mmi: Dictionary = {}
var _panel: Panel3D
var _late := 0.0

func _ready() -> void:
	add_to_group("breakout")
	var d := clampi(GameState.difficulty, 0, 2)
	mind.rng.randomize()
	enough = GOALS[d]
	mind.speed = REACH[d]
	mind.dull = DULL[d]
	mind.half = PADDLE.x * 0.5 + R * 0.7
	mind.edge = HALF - PADDLE.x * 0.5
	for r in ROWS:
		for c in COLS:
			_brick(Vector2i(c, r))
	paddle = Paddle.new()
	paddle.position = Vector3(0, 0, LINE)
	add_child(paddle)
	ball = Ball.new()
	ball.game = self
	ball.position = Vector3(0, 1.5, 0)
	add_child(ball)
	ball.visible = false
	_panel = Panel3D.new()
	_panel.mind = mind
	_panel.enough = enough
	_panel.position = Vector3(0, 9.0, NORTH + 0.3)
	add_child(_panel)
	_line()

func base() -> float:
	return BASE[clampi(GameState.difficulty, 0, 2)]

## It gets faster with every ball, as it did in the arcade: in the end each one burns.
func rally() -> float:
	return base() * (1.0 + minf(0.45, 0.02 * mind.episode))

static func brick_at(s: Vector2i) -> Vector3:
	return Vector3((s.x - COLS * 0.5 + 0.5) * BRICK.x, 0.0, BRICKS - (s.y + 0.5) * BRICK.y)

func _brick(s: Vector2i) -> void:
	var b := Brick.new()
	b.row = s.y
	b.position = brick_at(s)
	add_child(b)
	bricks[s] = b

# ---------- the game ----------

func _physics_process(delta: float) -> void:
	_dream()
	if done:
		return
	if not on:
		for p in GameState.living_players():
			var at := to_local(p.global_position)
			if at.z < SOUTH - 5.0 and absf(at.x) < HALF and at.y > -2.0 and at.y < 10.0:
				_begin()
				break
		return
	_guard_line()
	for w: Variant in _hurt.keys():
		_hurt[w] -= delta
		if _hurt[w] <= 0.0:
			_hurt.erase(w)
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			_serve()
		return
	_steer(delta)
	var steps := maxi(1, ceili(ball.v.length() * delta / 0.5))
	for i in steps:
		_move(delta / steps)
		if done or _wait > 0.0:
			return
	# It settles back to the speed of the rally, and always gets somewhere.
	var v := ball.v
	var s := v.length()
	v *= lerpf(s, clampf(s, rally(), maxf(rally() * 1.2, HOT)), 1.0 - exp(-delta * 0.5)) / maxf(s, 0.01)
	if absf(v.z) < rally() * 0.45:
		v.z = (signf(v.z) if v.z != 0.0 else 1.0) * rally() * 0.45
	ball.v = v

func _begin() -> void:
	on = true
	_wait = 2.2
	add_to_group("holds_events")
	GameState.skirmish_event.emit("BREAKOUT, 2013", "Nobody told it the rules. It was given the picture and the score.")
	GameState.teach_once("breakout", TEACH)
	began.emit()

func _serve() -> void:
	ball.visible = true
	ball.position = Vector3(mind.rng.randf_range(-5.0, 5.0), 1.5, -2.0)
	ball.v = Vector3(mind.rng.randf_range(-4.0, 4.0), 0, base() * 0.8)
	_behind = false
	_flight.clear()
	AudioBus.play_synth_at("pong_wall", ball.global_position, 2.0, 0.7)

## Players stay on their half: whoever climbs over the paddle's line is put back.
func _guard_line() -> void:
	for p in GameState.living_players():
		var at := to_local(p.global_position)
		if at.z < KEEP_OUT and at.y < 9.0 and p.has_method("launch"):
			p.launch(global_basis.z * 13.0 + Vector3.UP * 3.0, 0.25)
			if not _hurt.has(p):
				_hurt[p] = 0.6
				AudioBus.play_synth_at("pong_wall", p.global_position, 0.0, 0.5)

func _steer(delta: float) -> void:
	var b := ball.position
	_tick -= delta
	if _tick <= 0.0:
		_tick += PaddleMind.TICK
		if ball.v.z < 0.0 and not _behind:
			var t := (b.z - LINE) / -ball.v.z
			_flight.append(Vector3(b.x, ball.v.x, t))
			_go = mind.act(b.x - paddle.position.x, ball.v.x, t)
		elif not _behind:
			_go = 0 if absf(paddle.position.x) < 0.6 else -int(signf(paddle.position.x)) # back to the middle
		else:
			_go = 0
	paddle.lost = mind.lost and ball.v.z < 0.0 and not _behind
	paddle.look = b
	paddle.position.x = clampf(paddle.position.x + _go * mind.speed * delta, -mind.edge, mind.edge)

func _move(dt: float) -> void:
	var was := ball.position
	var p := was + ball.v * dt
	var edge := HALF - R
	if absf(p.x) > edge:
		p.x = signf(p.x) * edge
		ball.v.x = -ball.v.x
		_blip("pong_wall", 1.0)
	if p.z > SOUTH - R and ball.v.z > 0.0:
		p.z = SOUTH - R
		ball.v.z = -maxf(absf(ball.v.z), rally() * 0.8)
		_past_you()
	if ball.v.z < 0.0 and was.z >= LINE and p.z < LINE and not _behind:
		if _at_the_paddle(p):
			p.z = LINE
	if ball.v.z > 0.0 and p.z > LINE and _behind: # it comes back out: the paddle lets it by
		_behind = false
		_flight.clear()
	ball.position = p
	if p.z < BRICKS + R:
		_at_the_bricks()
	if ball.position.z < NORTH + R and ball.v.z < 0.0:
		ball.position.z = NORTH + R
		ball.v.z = -ball.v.z
		_score()
	for w in GameState.living_players():
		_at_a_player(w)

func _at_the_paddle(p: Vector3) -> bool:
	var off := p.x - paddle.position.x
	var hit := absf(off) <= mind.half
	_flight.append(Vector3(p.x, ball.v.x, 0.0))
	mind.watch(_flight.duplicate())
	_flight.clear()
	_dreams = DREAMS
	history.append(hit)
	if hit:
		caught += 1
		ball.v.z = -ball.v.z * 1.04
		ball.v.x = clampf(ball.v.x * 0.4 + off / mind.half * 9.0, -13.0, 13.0)
		paddle.flash = 1.0
		_blip("pong_paddle", 1.0)
	else:
		missed += 1
		_behind = true
	if mind.episode == 2:
		GameState.teach_once("breakout_hot", TEACH_HOT)
	elif mind.episode == 5:
		GameState.teach_once("breakout_learn", TEACH_LEARN)
	judged.emit(hit)
	return hit

func _at_the_bricks() -> void:
	var p := ball.position
	for s: Vector2i in bricks.keys():
		var b: Vector3 = brick_at(s)
		var d := Vector2(p.x - b.x, p.z - b.z)
		var into := Vector2(BRICK.x * 0.5 + R * 0.8, BRICK.y * 0.5 + R) - d.abs()
		if into.x <= 0.0 or into.y <= 0.0:
			continue
		var fast := ball.v.length()
		if fast >= HOT:
			ball.v *= (fast - COOLS) / fast
			_break(s)
			return
		# Off the side it is least deep in.
		if into.y <= into.x:
			ball.v.z = absf(ball.v.z) * (signf(d.y) if d.y != 0.0 else 1.0)
			ball.position.z = b.z + (BRICK.y * 0.5 + R) * (signf(d.y) if d.y != 0.0 else 1.0)
		else:
			ball.v.x = absf(ball.v.x) * (signf(d.x) if d.x != 0.0 else 1.0)
			ball.position.x = b.x + (BRICK.x * 0.5 + R * 0.8) * (signf(d.x) if d.x != 0.0 else 1.0)
		_break(s)
		return

func _break(s: Vector2i) -> void:
	var b: Brick = bricks[s]
	bricks.erase(s)
	_gone.append(s)
	b.pop()
	_blip("pong_brick", 1.0 + 0.12 * s.y)
	GameState.add_score(10 * (s.y + 1))
	broke.emit(bricks.size())

## Nobody sent it back.
func _past_you() -> void:
	_blip("pong_wall", 0.8)
	if _gone.is_empty():
		return
	var s: Vector2i = _gone.pop_back()
	_brick(s)
	(bricks[s] as Brick).grow()
	AudioBus.play_synth_at("pong_paid", to_global(brick_at(s)) + Vector3.UP * 2.0, 4.0)
	_panel.say(tr("REWARD +1"))

func _score() -> void:
	goals += 1
	_blip("pong_score", 0.9 + 0.12 * goals)
	_panel.goals = goals
	WorldModel.thump(self, ball.global_position, 4.0, Color.WHITE)
	GameState.add_score(150)
	scored.emit(goals)
	if goals < enough:
		_wait = 1.8 # and another one is served
		ball.visible = false
		return
	done = true
	remove_from_group("holds_events")
	ball.visible = false
	ball.collision_layer = 0
	paddle.die()
	for s: Vector2i in bricks:
		(bricks[s] as Brick).pop(0.05 * absf(s.x - 4.5) + 0.1 * s.y)
	bricks.clear()
	GameState.add_kill(900, "DQN")
	if mind.episode <= 12:
		GameState.sample_efficient.emit()
	beaten.emit()

func _at_a_player(w: Node3D) -> void:
	if _hurt.has(w):
		return
	var d := to_local(w.global_position) - ball.position
	if absf(d.y + 0.6) > 1.9 or Vector2(d.x, d.z).length() > R + 0.45:
		return
	_hurt[w] = 0.7
	var hp := w.get_node_or_null("Damageable") as Damageable
	if hp:
		hp.apply_damage(BITE[clampi(GameState.difficulty, 0, 2)], ball, false, ball.global_position)
	if w.has_method("launch"):
		var away := Vector3(ball.v.x, 0, ball.v.z).normalized()
		w.launch(global_basis * away * 9.0 + Vector3.UP * 3.5, 0.2)
	ball.v = Vector3(-d.x, 0, -d.z).normalized() * base()
	_blip("pong_paddle", 0.7)

## A hit on the ball: along the shot, and off to the side of where it was hit.
func push(from: Vector3, aim: Vector3, amount: float) -> void:
	if not on or done or _wait > 0.0:
		return
	if ball.position.z < LINE:
		_blip("pong_wall", 0.4)
		return
	var dir := to_local(ball.global_position) - to_local(from)
	dir.y = 0.0
	if dir.length() < 0.1:
		return
	dir = dir.normalized()
	if aim != Vector3.ZERO:
		var a := global_basis.inverse() * aim
		a.y = 0.0
		a = a.normalized()
		var side := Vector3.UP.cross(dir) # to the left of whoever looks along dir
		var far := (ball.global_position - from).length()
		var off := clampf(a.dot(side) * far / R, -1.0, 1.0)
		dir = (dir - side * off * 0.9).normalized()
	ball.v = (ball.v + dir * clampf(amount * 0.3, 2.0, 16.0)).limit_length(TOP)
	ball.v.y = 0.0
	ball.flash = 1.0
	pushes += 1
	_blip("pong_paddle", 1.3)

func _blip(id: String, pitch: float) -> void:
	AudioBus.play_synth_at(id, ball.global_position, 4.0, pitch)

## Its nights: what it saw by day, over and over, a few in every tick.
func _dream() -> void:
	if _dreams <= 0:
		return
	var n := mini(_dreams, 14)
	_dreams -= n
	mind.dream(n)
	if _dreams <= 0:
		_panel.learned(history)

func _line() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(HALF * 2.0, 0.4)
	mi.mesh = pm
	mi.material_override = BoxSet.mat(Color(0.95, 0.2, 0.2), 0.5, 0.0, 2.0)
	mi.position = Vector3(0, 0.02, KEEP_OUT)
	add_child(mi)

# ---------- what is in it ----------

class Ball extends AnimatableBody3D:
	var game: Breakout
	var v := Vector3.ZERO
	var flash := 0.0
	var hp := Damageable.new()
	var _m: StandardMaterial3D
	var _mi: MeshInstance3D
	var _l := OmniLight3D.new()

	func _init() -> void:
		hp.name = "Damageable"
		sync_to_physics = false

	func _ready() -> void:
		add_to_group("shot_panel") # no robot
		collision_layer = 4
		collision_mask = 0
		hp.max_health = 1000000.0
		add_child(hp)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3.ONE * R * 2.0
		cs.shape = b
		add_child(cs)
		_mi = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * R * 2.0
		_mi.mesh = bm
		_m = StandardMaterial3D.new()
		_m.albedo_color = Color.WHITE
		_m.emission_enabled = true
		_m.emission = Color(0.95, 0.97, 1.0)
		_mi.material_override = _m
		add_child(_mi)
		_l.light_energy = 2.5
		_l.omni_range = 11.0
		add_child(_l)

	func modify_incoming_damage(amount: float, source: Variant, origin: Variant = null) -> float:
		var from: Variant = origin
		var aim := Vector3.ZERO
		if is_instance_valid(source) and source is Node3D and (source as Node).is_in_group("player"):
			var cam := (source as Node).get("camera") as Camera3D
			if cam:
				from = cam.global_position
				aim = -cam.global_basis.z
		if from is Vector3:
			game.push(from, aim, amount)
			if aim != Vector3.ZERO:
				GameState.report_player_hit(amount, global_position, false)
		return 0.0

	func _kill_label() -> String:
		return "THE BALL"

	func _process(delta: float) -> void:
		flash = maxf(0.0, flash - delta * 5.0)
		var c := Color(0.95, 0.97, 1.0)
		if position.z < Breakout.LINE:
			c = Color(0.45, 0.5, 0.62)
		if v.length() >= Breakout.HOT:
			c = Color(1.0, 0.42, 0.06)
		_m.emission = _m.emission.lerp(c, minf(1.0, delta * 14.0))
		_l.light_color = _m.emission
		_m.emission_energy_multiplier = 1.6 + flash * 4.0

class Paddle extends AnimatableBody3D:
	var look := Vector3.ZERO
	var lost := false
	var dead := false
	var flash := 0.0
	var _m: StandardMaterial3D
	var _eyes: Array[MeshInstance3D] = []
	var _what: Label3D

	func _ready() -> void:
		sync_to_physics = false
		collision_layer = 1
		collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = PADDLE
		cs.shape = bs
		cs.position.y = PADDLE.y * 0.5 + 0.2
		add_child(cs)
		_m = StandardMaterial3D.new()
		_m.albedo_color = Color(0.1, 0.35, 0.95)
		_m.emission_enabled = true
		_m.emission = Color(0.12, 0.4, 1.0)
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = PADDLE
		body.mesh = bm
		body.position.y = PADDLE.y * 0.5 + 0.2
		body.material_override = _m
		add_child(body)
		for s: float in [-1.0, 1.0]:
			var e := MeshInstance3D.new()
			var em := BoxMesh.new()
			em.size = Vector3(0.7, 0.9, 0.1)
			e.mesh = em
			e.position = Vector3(s * 0.8, PADDLE.y * 0.5 + 0.45, PADDLE.z * 0.5 + 0.03)
			e.material_override = BoxSet.mat(Color.WHITE, 0.5, 0.0, 1.5)
			add_child(e)
			var pupil := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.32, 0.4, 0.06)
			pupil.mesh = pm
			pupil.material_override = BoxSet.mat(Color(0.01, 0.01, 0.03), 0.5)
			pupil.position.z = 0.06
			e.add_child(pupil)
			_eyes.append(pupil)
		_what = Label3D.new()
		_what.text = "?"
		_what.font_size = 160
		_what.pixel_size = 0.012
		_what.position = Vector3(0, PADDLE.y + 1.5, 0.4)
		_what.modulate = Color(1.0, 0.85, 0.3)
		add_child(_what)

	## It looks at the floor, and goes into it.
	func die() -> void:
		dead = true
		collision_layer = 0
		var tw := create_tween()
		tw.tween_interval(1.6)
		tw.tween_property(self, "position:y", -PADDLE.y - 0.6, 1.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(hide)

	func _process(delta: float) -> void:
		flash = maxf(0.0, flash - delta * 4.0)
		_what.visible = lost and not dead
		var d := look - position
		var at := Vector2(clampf(d.x * 0.03, -0.18, 0.18), 0.0)
		if dead:
			at = Vector2(0, -0.24)
			_m.emission_energy_multiplier = lerpf(_m.emission_energy_multiplier, 0.05, minf(1.0, delta * 2.0))
		else:
			_m.emission_energy_multiplier = 0.9 + flash * 3.0
		for e in _eyes:
			e.position.x = lerpf(e.position.x, at.x, minf(1.0, delta * 10.0))
			e.position.y = lerpf(e.position.y, at.y, minf(1.0, delta * 10.0))

class Brick extends StaticBody3D:
	var row := 0
	var _mi: MeshInstance3D

	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		var tall := TALL[row]
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(BRICK.x, tall, BRICK.y)
		cs.shape = b
		cs.position.y = tall * 0.5
		add_child(cs)
		_mi = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(BRICK.x - 0.16, tall, BRICK.y - 0.16)
		_mi.mesh = bm
		_mi.position.y = tall * 0.5
		_mi.material_override = BoxSet.mat(COLOURS[row], 0.5, 0.0, 0.55)
		add_child(_mi)

	func pop(after: float = 0.0) -> void:
		collision_layer = 0
		var tw := create_tween()
		if after > 0.0:
			tw.tween_interval(after)
		tw.tween_property(_mi, "scale", Vector3(1.25, 0.02, 1.25), 0.16)
		tw.tween_callback(queue_free)

	func grow() -> void:
		_mi.scale = Vector3(1.0, 0.02, 1.0)
		create_tween().tween_property(_mi, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK)

## What it knows, on the wall over the score: a cell for each thing it can see, blue where it
## would go left, amber where right, grey where it stays, black where it has never been.
class Panel3D extends Node3D:
	const COLS_P := PaddleMind.VX * PaddleMind.TZ
	var mind: PaddleMind
	var enough := 3
	var goals := 0:
		set(v):
			goals = v
			_words()
	var _img: Image
	var _tex: ImageTexture
	var _text: Label3D
	var _said: Label3D
	var _hist: Array[bool] = []
	var _shown := 0.0

	func _ready() -> void:
		_img = Image.create(COLS_P, PaddleMind.DX, false, Image.FORMAT_RGB8)
		_img.fill(Color(0.015, 0.018, 0.03))
		_tex = ImageTexture.create_from_image(_img)
		var back := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(26.0, 6.4, 0.2)
		back.mesh = bm
		back.material_override = BoxSet.mat(Color(0.012, 0.014, 0.022), 0.4)
		add_child(back)
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(14.0, 5.13)
		mi.mesh = qm
		mi.position = Vector3(-5.4, 0, 0.13)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = _tex
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mi.material_override = m
		add_child(mi)
		_text = _label(Vector3(2.6, 0.55, 0.14), 0.0088, Color(0.85, 0.92, 1.0))
		_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_said = _label(Vector3(0, 4.0, 0.14), 0.012, Color(1.0, 0.85, 0.3))
		_said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_words()

	func _label(at: Vector3, px: float, c: Color) -> Label3D:
		var l := Label3D.new()
		l.font_size = 96
		l.pixel_size = px
		l.outline_size = 0
		l.modulate = c
		l.position = at
		add_child(l)
		return l

	func say(t: String) -> void:
		_said.text = t
		_shown = 2.0

	func _process(delta: float) -> void:
		_shown -= delta
		_said.visible = _shown > 0.0

	func learned(history: Array[bool]) -> void:
		_hist = history.slice(-8)
		for i in PaddleMind.DX * COLS_P:
			var dx := i / COLS_P
			var c := Color(0.015, 0.018, 0.03)
			if mind.seen[i] > 0:
				var b := mind.best(i)
				c = Color(0.12, 0.42, 1.0) if b < 0 else (Color(1.0, 0.6, 0.12) if b > 0 else Color(0.42, 0.45, 0.5))
				c = c * (0.45 + 0.55 * minf(1.0, mind.seen[i] / 200.0))
			_img.set_pixel(i % COLS_P, dx, c)
		_tex.update(_img)
		_words()

	func _words() -> void:
		var got := _hist.reduce(func(n: int, b: bool) -> int: return n + int(b), 0) as int if not _hist.is_empty() else 0
		_text.text = "%s %d\n%s %d %%\n%s %s\n%s %d / %d" % [tr("EPISODE"), mind.episode, tr("CHANCE"), roundi(mind.epsilon() * 100.0),
				tr("CAUGHT"), ("%d / %d" % [got, _hist.size()]) if not _hist.is_empty() else "-", tr("SCORE"), goals, enough]
