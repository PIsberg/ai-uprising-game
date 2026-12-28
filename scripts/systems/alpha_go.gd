class_name AlphaGo
# @lat: [[levels-act-5#The Hall of Solved Games#AlphaGo, 2016]]
extends Node3D
## Go against the machine that won it (level `museum`), on a board you walk on: 9 x 9
## crossings 4.4 m apart. It is black. A hand on a rail under the ceiling carries each of its
## stones out and lets it fall, and a stone is 1.1 m of slate, 3.4 m across. You are white:
## shoot at an empty crossing and a stone of yours falls there. It waits for its turn; you do
## not: you get a stone every few seconds, faster than it moves, and can hold two. Surround a black stone or a group on every side and it is taken;
## so are yours. Whoever has taken enough first has won. If that is the machine, the board is
## cleared and it begins again with a handicap, as Go has always done it: one more stone of
## yours stands there, and half of its processors are off, so it thinks longer and slips more.
##   the hand       can be shot. When it has had enough it lets go, wherever it is by then:
##                  the machine has played a move it did not want
##   its thoughts   lie on the board before it moves: the three moves it likes, in per cent
##   byo-yomi       once you have taken half of what you need its clock has run down: it hardly
##                  thinks any more, and the stones come faster
##   move 37        every sixth is one nobody would play: it goes in with a wave along
##                  the lines, which is jumped over or stood out on a stone
##   move 78        a white stone between two black ones that face each other. It has not seen
##                  that coming, and its next three moves are nonsense (once in a game)
## The rules are GoRules. -z is the far side. tests/alpha_go_probe, tests/go_playtest.

signal began
signal placed(i: int, colour: int, taken: int)
signal let_go(i: int)          ## the hand was shot open
signal lost_game
signal beaten

const N := GoRules.N
const STEP := 4.4
const TALL := 1.1
const WIDE := 1.7              ## half a stone
const RAIL := 9.0              ## height of the hand's rail
const HOLD := 6.0              ## height of a stone in it
const BOWL := Vector3(-12.5, 0, -21.5)        ## where the hand waits, beside the panel
const THINK: Array[float] = [2.4, 1.7, 1.5]   ## s it lies there thinking, by difficulty
const SPEED: Array[float] = [10.0, 13.0, 16.0] ## m/s of the hand
const AIMS: Array[float] = [1.3, 0.95, 0.7]   ## s it hangs over a crossing before it lets go
const GETS: Array[float] = [2.8, 3.4, 3.8]    ## s from one stone of yours to the next
const GRIP: Array[float] = [100.0, 160.0, 230.0]
const HOLDS_ON := 1.12         ## how much more it takes each time it has been shot open
const TAKE: Array[int] = [4, 6, 7]            ## black stones that win
const LOSE: Array[int] = [7, 6, 5]            ## white ones that lose
const SLIPS: Array[float] = [0.5, 0.3, 0.1] ## how often it plays its second or third move
const SURE := 7.0              ## a move worth this much it never misses
const HUNTS: Array[float] = [0.5, 1.4, 2.4]   ## what a crossing with a person on it is worth
const FALLS: Array[float] = [24.0, 34.0, 44.0] ## under a stone
const WAVE: Array[float] = [14.0, 20.0, 26.0]
const WAVE_SPEED := 15.0
const WAVE_REACH := 4          ## crossings it runs each way
const HANDICAP: Array[int] = [3, 2, 1]        ## stones of yours at the start of the first game
const STARS: Array[int] = [20, 60, 24, 56, 40] ## where they stand
const SLOWER := 1.8            ## s more it thinks for each game it has won
const HURRY := 0.35            ## of its time to think, once half of those are taken: byo-yomi. Not
                               ## from the third game on, so that nobody is stuck here
const RARE := 6                ## every so many stones is a move 37
const GPUS := 280              ## what it had in Seoul
const HAND_MAX := 2
const LUCID := 3               ## moves of nonsense after move 78
const TEACH := "SHOOT AN EMPTY CROSSING: your stone falls there. Close a black stone in on all four sides and it is yours."
const TEACH_HAND := "THE HAND can be shot. Hit it hard enough and it lets go where it is, not where it wanted to."
const TEACH_ATARI := "◆ GOLD is where one more stone takes one of its groups. RED is where it takes yours."

enum Ph { WAIT, THINK, CARRY, AIM, FALL, OVER }

var on := false
var done := false
var ph := Ph.WAIT
var b := GoRules.start()
var ko := -1
var stones := {}               ## crossing -> Stone
var hand: Hand
var have := 1                  ## white stones to place
var next_in := 0.0             ## s until there is one more
var took := 0                  ## black ones taken
var gave := 0                  ## white ones it took
var moves := 0
var games := 1
var target := -1
var special := false           ## the next stone is a move 37
var likes := []                ## [[per cent, crossing], ...]
var odd := 0                   ## moves of nonsense left
var wedged := false
var fumbles := 0
var win := 0.5
var pick := {}                 ## player -> the crossing they look at, or -1
var rng := RandomNumberGenerator.new()
var clock: SplitClock

var _t := 0.0
var _since37 := 0
var _look := 0
var _found := []
var _marks := {}
var _guns := {}
var _gun_t := 0.0
var _gap := 0.0
var _waves: Array[Dictionary] = []
var _hurt := {}
var _text: Label3D
var _spots: Array[MeshInstance3D] = []
var _pct: Array[Label3D] = []
var _ring: MeshInstance3D
var _ghosts := {}

func _ready() -> void:
	add_to_group("alpha_go")
	rng.randomize()
	_draw_board()
	hand = Hand.new()
	hand.game = self
	add_child(hand)
	clock = SplitClock.new()
	clock.visible = false
	add_child(clock)
	for k in 3:
		var m := _flat(1.5, Color(0.25, 0.75, 1.0, 0.5))
		_spots.append(m)
		var l := Label3D.new()
		l.font_size = 72
		l.pixel_size = 0.011
		l.outline_size = 14
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.modulate = Color(0.6, 0.9, 1.0)
		l.visible = false
		add_child(l)
		_pct.append(l)
	_ring = _flat(2.0, Color(1.0, 0.25, 0.15, 0.7), 1.55)
	_reset()

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

static func place(i: int) -> Vector3:
	return Vector3((i % N - 4) * STEP, 0.0, (4 - i / N) * STEP)

## The crossing nearest to a place on the board, or -1 off it.
static func crossing(p: Vector3) -> int:
	var c := roundi(p.x / STEP) + 4
	var r := 4 - roundi(p.z / STEP)
	return GoRules.at(c, r) if c >= 0 and c < N and r >= 0 and r < N else -1

## White stones on the board at the start of game `k`.
static func handicap(difficulty: int, k: int) -> int:
	return mini(STARS.size(), HANDICAP[difficulty] + k - 1)

static func think_time(difficulty: int, k: int, taken := 0) -> float:
	return (THINK[difficulty] + SLOWER * mini(k - 1, 4)) * (HURRY if taken * 2 >= TAKE[difficulty] and k <= 2 else 1.0)

static func slips(difficulty: int, k: int) -> float:
	return minf(0.7, SLIPS[difficulty] + 0.12 * (k - 1))

func _draw_board() -> void:
	var line := BoxSet.mat(Color(0.07, 0.045, 0.02), 0.6)
	for k in N:
		for turn in 2:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(STEP * (N - 1) + 0.1, 0.012, 0.1) if turn else Vector3(0.1, 0.012, STEP * (N - 1) + 0.1)
			mi.mesh = bm
			mi.material_override = line
			mi.position = Vector3(0, 0.008, (k - 4) * STEP) if turn else Vector3((k - 4) * STEP, 0.008, 0)
			add_child(mi)
	for i in [20, 24, 40, 56, 60]:
		var mi := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.3
		c.bottom_radius = 0.3
		c.height = 0.014
		mi.mesh = c
		mi.material_override = line
		mi.position = place(i) + Vector3.UP * 0.009
		add_child(mi)
	for e: Array in [[Vector3(17.0, 5.0, 0.3), -23.55, BoxSet.mat(Color(0.55, 0.38, 0.14), 0.35, 0.8)], [Vector3(16.6, 4.6, 0.3), -23.5, BoxSet.mat(Color(0.02, 0.018, 0.02), 0.25)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = e[0]
		mi.mesh = bm
		mi.material_override = e[2]
		mi.position = Vector3(0, 7.4, e[1])
		add_child(mi)
	_text = Label3D.new()
	_text.font_size = 96
	_text.pixel_size = 0.0098
	_text.outline_size = 0
	_text.modulate = Color(0.95, 0.88, 0.72)
	_text.position = Vector3(0, 7.4, -23.33)
	_text.width = 1640.0
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_text)

## A flat disc or ring on the board.
func _flat(r: float, c: Color, hole := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if hole > 0.0:
		var t := TorusMesh.new()
		t.inner_radius = hole
		t.outer_radius = r
		t.rings = 40
		t.ring_segments = 6
		mi.mesh = t
		mi.scale.y = 0.12
	else:
		var d := CylinderMesh.new()
		d.top_radius = r
		d.bottom_radius = r
		d.height = 0.01
		d.radial_segments = 32
		mi.mesh = d
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi

func _reset() -> void:
	b = GoRules.start()
	ko = -1
	for i: int in stones.keys():
		(stones[i] as Stone).go(0.02 * (i % N + i / N))
	stones.clear()
	have = 1
	next_in = GETS[tier()]
	took = 0
	gave = 0
	moves = 0
	_since37 = 0
	special = false
	odd = 0
	wedged = false
	win = 0.5
	_calm()
	for i in STARS.slice(0, handicap(tier(), games)):
		b[i] = GoRules.WHITE
		_stone(i, GoRules.WHITE, 0.0)
	_mark()

func _stone(i: int, colour: int, from: float) -> Stone:
	var s := Stone.new()
	s.colour = colour
	s.position = place(i) + Vector3.UP * from
	add_child(s)
	stones[i] = s
	return s

# ---------- the game ----------

func _physics_process(delta: float) -> void:
	if done:
		clock.visible = false
		return
	if not on:
		for p in GameState.living_players():
			var at := to_local(p.global_position)
			if absf(at.x) < STEP * 4.2 and absf(at.z) < STEP * 4.2 and absf(at.y) < 4.0: # over its outer line
				_begin()
				break
		return
	_gap -= delta
	if ph != Ph.OVER and have < HAND_MAX:
		next_in -= delta
		if next_in <= 0.0:
			next_in = GETS[tier()]
			have += 1
			AudioBus.play_synth_at("chess_tock", to_global(Vector3(0, 2, 0)), -4.0, 1.5)
	for w: Variant in _hurt.keys():
		_hurt[w] -= delta
		if _hurt[w] <= 0.0:
			_hurt.erase(w)
	_aim(delta)
	_roll(delta)
	_t -= delta
	match ph:
		Ph.THINK:
			_think()
			if _t <= 0.0 and _look >= N * N:
				_choose()
		Ph.CARRY:
			if hand.go_to(place(target), SPEED[tier()], delta):
				ph = Ph.AIM
				_t = AIMS[tier()]
		Ph.AIM:
			if _t <= 0.0:
				_drop(target)
		Ph.FALL:
			if _t <= 0.0:
				_next()
		Ph.OVER:
			if _t <= 0.0:
				_reset()
				_next()
	_show()

func _begin() -> void:
	on = true
	clock.visible = true
	add_to_group("holds_events")
	GameState.skirmish_event.emit("ALPHAGO, 2016", "It has played itself 30 million times. You are the change of scenery.")
	GameState.teach_once("go", TEACH)
	began.emit()
	_next()

func _next() -> void:
	ph = Ph.THINK
	_t = think_time(tier(), games, took)
	_look = 0
	_found.clear()
	likes.clear()
	target = -1

## It looks at a few crossings in every tick.
func _think() -> void:
	hand.go_to(BOWL, 16.0, get_physics_process_delta_time())
	for k in 9:
		if _look >= N * N:
			break
		var v := GoRules.worth(b, _look, GoRules.BLACK, ko, TAKE_ITS())
		if v > -INF:
			if _someone_on(_look):
				v += HUNTS[tier()]
			_found.append([v + rng.randf() * 0.6, _look])
		_look += 1
		if _look == N * N:
			_found.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
			_weigh()

func TAKE_ITS() -> int:
	return LOSE[tier()] - gave

func _someone_on(i: int) -> bool:
	for p in GameState.living_players():
		if crossing(to_local(p.global_position)) == i:
			return true
	return false

## Its three best moves and how sure it is of each.
func _weigh() -> void:
	if odd > 0:
		_found.shuffle()
	likes.clear()
	var sum := 0.0
	for k in mini(3, _found.size()):
		var w := exp((_found[k][0] - _found[0][0]) * 0.45)
		likes.append([w, _found[k][1]])
		sum += w
	for l: Array in likes:
		l[0] = l[0] / sum

func _choose() -> void:
	if likes.is_empty(): # nowhere to go: it passes
		_next()
		return
	var k := 0
	if likes.size() > 1 and rng.randf() < slips(tier(), games) and _found[0][0] < SURE:
		k = rng.randi_range(1, likes.size() - 1)
	target = likes[k][1]
	_since37 += 1
	special = false
	if _since37 >= RARE and odd <= 0:
		_since37 = 0
		special = true
		target = _odd_one()
		GameState.skirmish_event.emit("MOVE 37", "One in ten thousand would play it. JUMP when it lands.")
		AudioBus.play_synth_at("go_37", hand.global_position, 6.0)
	hand.take(GRIP[tier()] * pow(HOLDS_ON, fumbles), special)
	ph = Ph.CARRY

## Where nobody would look for it: free, in the middle, and as near to a person as may be.
func _odd_one() -> int:
	var best := target
	var near := INF
	for e: Array in _found:
		var i: int = e[1]
		if e[0] < -1.0 or i % N < 2 or i % N > 6 or i / N < 2 or i / N > 6:
			continue
		for p in GameState.living_players():
			var d := to_local(p.global_position).distance_to(place(i)) + absf(e[0]) * 0.2
			if d < near:
				near = d
				best = i
	return best

## The hand opens over `i`.
func _drop(i: int) -> void:
	hand.open()
	if i < 0 or b[i] != GoRules.EMPTY or not GoRules.play(b, i, GoRules.BLACK, ko)["ok"]:
		ph = Ph.FALL # it is lost: off the board, or on top of another
		_t = 0.8
		hand.lose()
		_after(-1)
		return
	target = i
	var s := _stone(i, GoRules.BLACK, HOLD)
	s.gold = special
	s.fall(func() -> void: _landed(i, GoRules.BLACK))
	b[i] = 3 # nobody else's while it falls
	ph = Ph.FALL
	_t = 1.1

## Its hand was shot open: the stone goes down where it was.
func shot_open() -> void:
	if ph != Ph.CARRY and ph != Ph.AIM:
		return
	fumbles += 1
	var i := crossing(hand.position)
	special = false
	GameState.add_score(60)
	if i != target:
		GameState.skirmish_event.emit("FAT FINGER", "It did not want to play there.")
	let_go.emit(i)
	_drop(i)

func _landed(i: int, colour: int) -> void:
	if b[i] == 3:
		b[i] = GoRules.EMPTY
	var p := GoRules.play(b, i, colour, ko)
	if not p["ok"]: # the position has changed under it
		if stones.has(i):
			(stones[i] as Stone).go(0.0)
			stones.erase(i)
		_mark()
		return
	var wedge := colour == GoRules.WHITE and not wedged and GoRules.wedges(b, i, colour)
	b = p["b"]
	ko = p["ko"]
	moves += 1
	var at := to_global(place(i))
	AudioBus.play_synth_at("go_stone", at, 8.0, 0.8 if colour == GoRules.BLACK else 1.1)
	WorldModel.thump(self, at + Vector3.UP * 0.1, 3.4, Color(0.9, 0.85, 0.7))
	_under(i, colour)
	var gone: PackedInt32Array = p["taken"]
	for k in gone.size():
		var s := gone[k]
		if stones.has(s):
			(stones[s] as Stone).go(0.12 * k)
			stones.erase(s)
	if not gone.is_empty():
		AudioBus.play_synth_at("chess_take", at, 6.0)
		if colour == GoRules.WHITE:
			var half: bool = took * 2 < TAKE[tier()]
			took += gone.size()
			if half and took * 2 >= TAKE[tier()] and took < TAKE[tier()] and games <= 2:
				GameState.skirmish_event.emit("BYO-YOMI", "Its clock has run down. From now on it hardly thinks.")
				AudioBus.play_synth_at("chess_tock", at, 8.0, 0.7)
			GameState.add_score(120 * gone.size())
		else:
			gave += gone.size()
	if colour == GoRules.BLACK:
		if special:
			_waves.append({"from": i, "d": 0.0, "mesh": _wave_mesh(i)})
		_after(i)
	elif wedge:
		wedged = true
		odd = LUCID
		GameState.add_score(200)
		GameState.skirmish_event.emit("MOVE 78", "It did not see that coming. Its next moves make no sense.")
		AudioBus.play_synth_at("go_78", at, 6.0)
		GameState.hand_of_god.emit()
	_mark()
	if moves == 3:
		GameState.teach_once("go_hand", TEACH_HAND)
	elif not _marks.is_empty():
		GameState.teach_once("go_atari", TEACH_ATARI)
	placed.emit(i, colour, gone.size())
	if took >= TAKE[tier()]:
		_won()
	elif gave >= LOSE[tier()]:
		_lost()

## A move of its is over.
func _after(_i: int) -> void:
	if odd > 0:
		odd -= 1
	special = special and ph == Ph.FALL

## No wave outlives its game.
func _calm() -> void:
	for w in _waves:
		for m: Node in w["mesh"]:
			m.queue_free()
	_waves.clear()

func _won() -> void:
	done = true
	_calm()
	remove_from_group("holds_events")
	for s in _spots + _marks.values() + _ghosts.values():
		(s as Node3D).visible = false
	for l in _pct:
		l.visible = false
	_ring.visible = false
	hand.die()
	for i: int in stones:
		(stones[i] as Stone).go(0.5 + 0.05 * (i % N + i / N))
	stones.clear()
	_text.text = tr("ALPHAGO RESIGNS") + "\n" + tr("The result \"W+Resign\" was added to the game information.")
	GameState.add_kill(1200, "ALPHAGO")
	beaten.emit()

func _lost() -> void:
	games += 1
	ph = Ph.OVER
	_t = 3.0
	hand.lose()
	GameState.skirmish_event.emit("B+RESIGN", tr("Again, with a handicap: one stone more for you, and it runs on %d GPUs.") % (GPUS >> mini(games - 1, 6)))
	AudioBus.play_synth_at("captcha_wrong", to_global(Vector3(0, 3, 0)), 8.0)
	for p in GameState.living_players():
		var at := to_local(p.global_position)
		if absf(at.x) < 24.0 and absf(at.z) < 24.0:
			_strike(p, FALLS[tier()], p.global_position + Vector3.UP * 3.0)
	lost_game.emit()

func _strike(p: Node3D, amount: float, from: Vector3) -> void:
	if _hurt.has(p):
		return
	_hurt[p] = 0.6
	var hp := p.get_node_or_null("Damageable") as Damageable
	if hp:
		hp.apply_damage(amount, self, false, from)

func _kill_label() -> String:
	return "ALPHAGO"

## Whoever stands where a stone comes down: under a black one it hurts; either way they are
## put beside it.
func _under(i: int, colour: int) -> void:
	for p in GameState.living_players():
		var d := to_local(p.global_position) - place(i)
		if d.y > TALL + 1.2 or Vector2(d.x, d.z).length() > WIDE + 0.35:
			continue
		if colour == GoRules.BLACK:
			_strike(p, FALLS[tier()], to_global(place(i)) + Vector3.UP * 3.0)
		var out := Vector3(d.x, 0, d.z)
		out = out.normalized() if out.length() > 0.2 else Vector3(1, 0, 1).normalized()
		for turn: float in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4, PI]: # to a corner that is free
			var o := out.rotated(Vector3.UP, turn)
			var to := place(i) + o * (WIDE + 0.75)
			if not _blocked(to):
				p.global_position = to_global(Vector3(to.x, maxf(0.1, d.y), to.z))
				break
		if p.has_method("launch"):
			p.launch(global_basis * out * 4.0 + Vector3.UP * 2.0, 0.15)

func _blocked(at: Vector3) -> bool:
	for i: int in stones:
		var o := place(i)
		if Vector2(at.x - o.x, at.z - o.z).length() < WIDE + 0.4:
			return true
	return false

# ---------- move 37 ----------

func _wave_mesh(i: int) -> Array:
	var out := []
	for k in 4:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.6, 0.45, 0.3)
		mi.mesh = bm
		mi.material_override = BoxSet.mat(Color(1.0, 0.72, 0.2), 0.4, 0.0, 3.0)
		mi.position = place(i) + Vector3.UP * 0.25
		mi.rotation.y = k * PI * 0.5
		add_child(mi)
		out.append(mi)
	return out

func _roll(delta: float) -> void:
	for w in _waves.duplicate():
		w["d"] += WAVE_SPEED * delta
		var from := place(w["from"])
		for k in 4:
			var dir := Vector3.FORWARD.rotated(Vector3.UP, k * PI * 0.5)
			(w["mesh"][k] as Node3D).position = from + dir * float(w["d"]) + Vector3.UP * 0.25
			for p in GameState.living_players():
				var d := to_local(p.global_position) - from
				var along := d.dot(dir)
				if d.y < 0.55 and absf(along - float(w["d"])) < 0.6 and (d - dir * along).slide(Vector3.UP).length() < 1.5:
					_strike(p, WAVE[tier()], to_global(from))
		if w["d"] > WAVE_REACH * STEP:
			for m: Node in w["mesh"]:
				m.queue_free()
			_waves.erase(w)

# ---------- your stones ----------

## Where each player looks, and their shots.
func _aim(delta: float) -> void:
	_gun_t -= delta
	if _gun_t <= 0.0:
		_gun_t = 0.4
		for p in GameState.living_players():
			var wm := p.get("weapon_holder") as Node
			if wm == null:
				continue
			for w: Node in wm.get("weapons"):
				if not _guns.has(w.get_instance_id()):
					_guns[w.get_instance_id()] = true
					w.connect("fired", _on_fired.bind(p))
	for p in GameState.living_players():
		pick[p.get_instance_id()] = _seen_from(p)

func _seen_from(p: Node3D) -> int:
	var cam := p.get("camera") as Camera3D
	if cam == null:
		return -1
	var o := to_local(cam.global_position)
	var d := global_basis.inverse() * -cam.global_basis.z
	if d.y > -0.02:
		return -1
	var at := o + d * (o.y / -d.y)
	var i := crossing(at)
	if i < 0 or b[i] != GoRules.EMPTY or Vector2(at.x - place(i).x, at.z - place(i).z).length() > 1.9:
		return -1
	return i

func _on_fired(_w: Node, p: Node3D) -> void:
	if not on or done or ph == Ph.OVER or have <= 0 or _gap > 0.0 or not is_instance_valid(p):
		return
	# Where the ring was, not where they look now: the gun has kicked the camera already.
	var i: int = pick.get(p.get_instance_id(), -1)
	if i >= 0 and b[i] == GoRules.EMPTY:
		put(i)

## A white stone onto `i`, if it may stand there.
func put(i: int) -> bool:
	if have <= 0 or b[i] != GoRules.EMPTY:
		return false
	_gap = 0.45
	if not GoRules.play(b, i, GoRules.WHITE, ko)["ok"]:
		AudioBus.play_synth_at("captcha_wrong", to_global(place(i)), 0.0)
		return false
	have -= 1
	b[i] = 3
	_stone(i, GoRules.WHITE, 7.0).fall(func() -> void: _landed(i, GoRules.WHITE))
	return true

# ---------- what is shown ----------

## Gold where a black group can be taken, red where a white one can.
func _mark() -> void:
	for m: MeshInstance3D in _marks.values():
		m.queue_free()
	_marks.clear()
	for c in [GoRules.WHITE, GoRules.BLACK]:
		var last := GoRules.last_liberties(b, c)
		for i: int in last:
			if _marks.has(i):
				(_marks[i] as Node).queue_free()
			var m := _flat(0.95, Color(1.0, 0.78, 0.15, 0.9) if c == GoRules.BLACK else Color(1.0, 0.12, 0.08, 0.75))
			m.position = place(i) + Vector3.UP * 0.03
			m.visible = true
			_marks[i] = m
	var mine := GoRules.last_liberties(b, GoRules.BLACK).size()
	var its := GoRules.last_liberties(b, GoRules.WHITE).size()
	var v := (gave / float(LOSE[tier()]) - took / float(TAKE[tier()])) * 3.0 + (its - mine) * 0.5 + 1.4
	win = 1.0 / (1.0 + exp(-v))

func _show() -> void:
	var beat := 0.5 + 0.5 * sin(GameState.game_time() * 7.0)
	for k in 3:
		var there := ph == Ph.THINK and k < likes.size()
		_spots[k].visible = there
		_pct[k].visible = there
		if there:
			var share: float = likes[k][0]
			_spots[k].position = place(likes[k][1]) + Vector3.UP * 0.025
			_spots[k].scale = Vector3.ONE * (0.45 + 0.55 * share)
			_pct[k].position = place(likes[k][1]) + Vector3.UP * 1.0
			_pct[k].text = "%.1f %%" % (share * 100.0) if odd <= 0 else "?? %"
	_ring.visible = ph == Ph.CARRY or ph == Ph.AIM
	if _ring.visible:
		_ring.position = place(target) + Vector3.UP * 0.05
		(_ring.material_override as StandardMaterial3D).albedo_color = Color(1.0, 0.72, 0.15, 0.6 + 0.4 * beat) if special else Color(1.0, 0.2, 0.12, 0.45 + 0.5 * beat)
	clock.tick(0.0)
	var who := GameState.players()
	var tid := {}
	for i in mini(who.size(), clock.faces.size()):
		var p: Node3D = who[i]
		var id := p.get_instance_id()
		tid[id] = true
		var at: int = pick.get(id, -1)
		if not _ghosts.has(id):
			_ghosts[id] = _flat(WIDE, Color(1, 1, 1, 0.4), WIDE - 0.3)
		var g: MeshInstance3D = _ghosts[id]
		g.visible = at >= 0 and have > 0
		var hint := ""
		var c := Color(0.95, 0.95, 0.9)
		if at >= 0 and have > 0:
			g.position = place(at) + Vector3.UP * 0.06
			var r := GoRules.play(b, at, GoRules.WHITE, ko)
			if not r["ok"]:
				c = Color(1.0, 0.3, 0.2)
				hint = tr("NOT THERE: IT WOULD HAVE NO WAY OUT")
			elif not (r["taken"] as PackedInt32Array).is_empty():
				c = Color(1.0, 0.8, 0.2)
				hint = tr("TAKES %d") % (r["taken"] as PackedInt32Array).size()
			elif not wedged and GoRules.wedges(b, at, GoRules.WHITE):
				c = Color(0.5, 1.0, 0.8)
				hint = tr("BETWEEN THE TWO OF THEM")
			(g.material_override as StandardMaterial3D).albedo_color = Color(c, 0.5 + 0.3 * beat)
		var words := tr("YOUR STONE") if have == 1 else (tr("YOUR STONE") + " x%d" % have if have > 1 else tr("NO STONE"))
		clock.show_face(i, words, c if have > 0 else Color(0.6, 0.6, 0.65), 1.0 if have >= HAND_MAX else 1.0 - next_in / GETS[tier()])
		clock.faces[i]["hint"].text = hint if hint != "" else tr("TAKEN %d OF %d") % [took, TAKE[tier()]]
	for id: int in _ghosts.keys():
		if not tid.has(id):
			(_ghosts[id] as Node).queue_free()
			_ghosts.erase(id)
	if ph != Ph.OVER:
		_text.text = "%s\n%s %.1f %%\n%s %d / %d     %s %d / %d" % [tr("MOVE %d") % moves, tr("IT WINS WITH"), win * 100.0 if odd <= 0 else rng.randf() * 100.0,
				tr("YOU"), took, TAKE[tier()], tr("IT"), gave, LOSE[tier()]]

# ---------- what is in it ----------

class Stone extends AnimatableBody3D:
	var colour := GoRules.BLACK
	var gold := false
	var _mi: MeshInstance3D
	static var _mesh: SphereMesh

	func _ready() -> void:
		sync_to_physics = false
		collision_layer = 1
		collision_mask = 0
		var cs := CollisionShape3D.new()
		var c := CylinderShape3D.new()
		c.radius = AlphaGo.WIDE
		c.height = AlphaGo.TALL
		cs.shape = c
		cs.position.y = AlphaGo.TALL * 0.5
		add_child(cs)
		if _mesh == null:
			_mesh = SphereMesh.new()
			_mesh.radius = 1.0
			_mesh.height = 2.0
			_mesh.radial_segments = 40
			_mesh.rings = 18
		_mi = MeshInstance3D.new()
		_mi.mesh = _mesh
		_mi.scale = Vector3(AlphaGo.WIDE * 1.04, AlphaGo.TALL * 0.54, AlphaGo.WIDE * 1.04)
		_mi.position.y = AlphaGo.TALL * 0.5
		_mi.material_override = BoxSet.mat(Color(0.035, 0.037, 0.045), 0.28) if colour == GoRules.BLACK else BoxSet.mat(Color(0.9, 0.88, 0.82), 0.22)
		add_child(_mi)
		if gold:
			_mi.material_override = BoxSet.mat(Color(0.95, 0.68, 0.18), 0.25, 0.8, 0.4)

	func fall(then: Callable) -> void:
		collision_layer = 0
		var h := position.y
		var tw := create_tween()
		tw.tween_property(self, "position:y", 0.0, sqrt(h / 22.0)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func() -> void:
			collision_layer = 1
			then.call())

	func go(after: float) -> void:
		collision_layer = 0
		var tw := create_tween()
		tw.tween_interval(maxf(0.01, after))
		tw.tween_property(self, "position:y", 3.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_mi, "rotation:x", 2.4, 0.5)
		tw.tween_property(self, "scale", Vector3.ONE * 0.02, 0.24)
		tw.tween_callback(queue_free)

## What puts its stones down: a trolley on a rail, a cable, and three fingers. The person who
## did it in 2016 did not have to take the bullets.
class Hand extends AnimatableBody3D:
	var game: AlphaGo
	var hp := Damageable.new()
	var holds := false
	var flash := 0.0
	var _fingers: Array[Node3D] = []
	var _held: MeshInstance3D
	var _beam: MeshInstance3D
	var _bar: MeshInstance3D
	var _lamp: StandardMaterial3D
	var _dead := false

	func _init() -> void:
		hp.name = "Damageable"
		sync_to_physics = false

	func _ready() -> void:
		add_to_group("shot_panel") # no robot
		collision_layer = 0
		collision_mask = 0
		hp.max_health = 1000.0
		add_child(hp)
		hp.damaged.connect(func(amount: float, _source: Variant) -> void:
			flash = 1.0
			GameState.report_player_hit(amount, global_position + Vector3.UP * AlphaGo.HOLD, false))
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(3.6, 2.6, 3.6)
		cs.shape = box
		cs.position.y = AlphaGo.HOLD + 1.2
		add_child(cs)
		var steel := BoxSet.mat(Color(0.62, 0.64, 0.68), 0.3, 0.85)
		var dark := BoxSet.mat(Color(0.1, 0.11, 0.13), 0.5, 0.4)
		_mesh(self, Vector3(0, AlphaGo.RAIL + 0.5, 0), Vector3(1.8, 0.7, 1.4), dark)
		_mesh(self, Vector3(0, AlphaGo.HOLD + 2.6, 0), Vector3(0.5, 1.8, 0.5), steel)
		_mesh(self, Vector3(0, AlphaGo.HOLD + 1.7, 0), Vector3(1.7, 0.5, 1.7), dark)
		_lamp = StandardMaterial3D.new()
		_lamp.albedo_color = Color(0.2, 0.7, 1.0)
		_lamp.emission_enabled = true
		_lamp.emission = Color(0.2, 0.7, 1.0)
		_lamp.emission_energy_multiplier = 2.0
		_mesh(self, Vector3(0, AlphaGo.HOLD + 1.7, 0), Vector3(1.8, 0.16, 1.8), _lamp)
		for k in 3:
			var f := Node3D.new()
			f.position = Vector3(0, AlphaGo.HOLD + 1.5, 0)
			f.rotation.y = k * TAU / 3.0
			add_child(f)
			var j := Node3D.new()
			f.add_child(j)
			_mesh(j, Vector3(0, -0.15, 1.1), Vector3(0.34, 0.3, 1.7), steel)
			_mesh(j, Vector3(0, -0.85, 1.85), Vector3(0.34, 1.4, 0.26), steel)
			_mesh(j, Vector3(0, -1.5, 1.7), Vector3(0.4, 0.2, 0.5), dark)
			_fingers.append(j)
		_held = MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 1.0
		s.height = 2.0
		_held.mesh = s
		_held.scale = Vector3(AlphaGo.WIDE, AlphaGo.TALL * 0.54, AlphaGo.WIDE)
		_held.position.y = AlphaGo.HOLD + AlphaGo.TALL * 0.5
		_held.visible = false
		add_child(_held)
		_beam = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(43.0, 0.5, 0.7)
		_beam.mesh = bm
		_beam.material_override = dark
		_beam.top_level = true
		add_child(_beam)
		_bar = _mesh(self, Vector3(0, AlphaGo.HOLD + 3.9, 0), Vector3(2.4, 0.14, 0.14), BoxSet.mat(Color(1.0, 0.35, 0.2), 0.5, 0.0, 1.5))
		_bar.visible = false
		position = AlphaGo.BOWL

	func _mesh(on: Node3D, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = at
		mi.material_override = m
		on.add_child(mi)
		return mi

	func go_to(at: Vector3, speed: float, delta: float) -> bool:
		var d := at - position
		d.y = 0.0
		var step := minf(d.length(), speed * delta)
		position += d.normalized() * step
		return d.length() - step < 0.02

	func take(grip: float, gold: bool) -> void:
		holds = true
		collision_layer = 4
		hp.max_health = grip
		hp.current_health = grip
		hp.floor_health = 0.5
		_held.visible = true
		_held.material_override = BoxSet.mat(Color(0.95, 0.68, 0.18), 0.25, 0.8, 0.4) if gold else BoxSet.mat(Color(0.035, 0.037, 0.045), 0.28)

	func open() -> void:
		holds = false
		collision_layer = 0
		_held.visible = false

	func lose() -> void:
		open()
		AudioBus.play_synth_at("chess_land", global_position + Vector3.UP * AlphaGo.HOLD, 2.0, 1.3)

	func die() -> void:
		open()
		_dead = true

	func _kill_label() -> String:
		return "THE HAND"

	func _physics_process(_delta: float) -> void:
		if holds and hp.current_health <= 1.0:
			game.shot_open()

	func _process(delta: float) -> void:
		flash = maxf(0.0, flash - delta * 5.0)
		var wide := 0.0 if holds else 0.55
		for f in _fingers:
			f.rotation.x = lerpf(f.rotation.x, -wide, minf(1.0, delta * 12.0))
		_beam.global_position = game.to_global(Vector3(0, AlphaGo.RAIL + 1.05, position.z))
		_bar.visible = holds and hp.current_health < hp.max_health
		_bar.scale.x = clampf(hp.current_health / hp.max_health, 0.02, 1.0)
		var c := Color(1.0, 0.7, 0.15) if game.special and holds else (Color(0.9, 0.2, 1.0) if game.odd > 0 else Color(0.2, 0.7, 1.0))
		_lamp.emission = c
		_lamp.albedo_color = c
		_lamp.emission_energy_multiplier = 0.1 if _dead else 2.0 + flash * 5.0
