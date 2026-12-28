class_name NextToken
# @lat: [[levels-acts-1-3#Autocomplete]]
extends Node3D
## The GPT Foundry reads what you do as a sentence and completes it. Every BEAT it takes
## down one word of you (" run", " left", " jump"), prints it on the floor behind you, and
## works out the next from the last three, as the models it built do: counts of what came
## after them before, and shorter memories where it has none. What it expects stands on the
## floor ahead of you in grey, with how sure it is.
##
## Where it is SURE its robots do not miss: their rounds lead you to where you will be. But
## they fire at the sentence and not at you. Do something else while it is sure and they
## shoot at whoever you would have been, slow down and are easy to hurt, until it has
## read on. So a habit is what gets you hit, and what you can sell it.
##
## Every gun asks for its aim in EnemyBase.scatter_aim, and that asks here. Def key
## `next_token` (level_builder `_build_next_token`). tests/next_token_probe.

signal surprised(reader: Reader, expected: int, did: int)
signal wrote(reader: Reader, word: int)

enum Word { RUN, LEFT, RIGHT, BACK, WAIT, JUMP, DASH, DUCK }
const WORDS := [" run", " left", " right", " back", " wait", " jump", " dash", " duck"]

const BEAT := 0.45        ## s to a word
const SURE := 0.6         ## probability from which its robots go by it
const BEAT_DEEP := 0.36   ## both while it searches with more than one beam
const SURE_DEEP := 0.5
const SLIP := 0.12        ## s of something else that make it another word
const LOST := 2.6         ## s its robots are perplexed
const REST := 3.0         ## s after that until it can be surprised again
const LEAD := [0.7, 0.88, 1.0]    ## of the way to where you will be that their rounds go, by difficulty
const TIGHT := [0.7, 0.5, 0.3]    ## of their spread that is left while it is sure
const SOFT := 2.0         ## times what a perplexed robot takes
const SLOW := 0.5         ## ... and its pace
const FAR := 45.0         ## m at which a robot still reads along
const STILL := 1.3        ## m/s under which a player stands

const GREEN := Color(0.45, 1.0, 0.62)
const RED := Color(1.0, 0.25, 0.15)
const VIOLET := Color(0.75, 0.45, 1.0)
const GHOST := preload("res://shaders/ghost_word.gdshader")
const FIGURE := preload("res://assets/models/robots/RobotExpressive.glb")

## What came after what, for contexts of ORDER words and shorter. No robot is named in it.
class Model:
	extends RefCounted
	const ORDER := 3
	const FADE := 0.88    ## of a count that is left each time its context comes up again
	const DOUBT := 2.6    ## how much a shorter memory still counts beside a longer one
	const PRIOR: Array[float] = [0.3, 0.14, 0.14, 0.1, 0.16, 0.06, 0.05, 0.05]
	var seen := {}        ## context -> counts of what followed
	var past: Array[int] = []

	func read(word: int) -> void:
		for n in mini(ORDER, past.size()) + 1:
			var k := _key(past, n)
			if not seen.has(k):
				var none := PackedFloat32Array()
				none.resize(PRIOR.size())
				seen[k] = none
			var c: PackedFloat32Array = seen[k]
			for i in c.size():
				c[i] *= FADE
			c[word] += 1.0
			seen[k] = c
		past.append(word)
		if past.size() > 64:
			past = past.slice(32)

	## Probability of every word after `text`.
	func next(text: Array[int]) -> PackedFloat32Array:
		var p := PackedFloat32Array(PRIOR)
		for n in mini(ORDER, text.size()) + 1:
			var c: PackedFloat32Array = seen.get(_key(text, n), PackedFloat32Array())
			if c.is_empty():
				continue
			var all := 0.0
			for x in c:
				all += x
			for i in p.size():
				p[i] = (c[i] + DOUBT * p[i]) / (all + DOUBT)
		return p

	static func _key(text: Array[int], n: int) -> int:
		var k := n
		for i in n:
			k = k * 8 + text[text.size() - 1 - i]
		return k * 4 + n

static func likeliest(p: PackedFloat32Array) -> int:
	var best := 0
	for i in p.size():
		if p[i] > p[best]:
			best = i
	return best

## One player, being read.
class Reader:
	extends RefCounted
	var who: CharacterBody3D
	var model := Model.new()
	var odds := PackedFloat32Array()
	var word := 0            ## what it expects
	var sure := false
	var heard := false       ## somebody is fighting them, so it matters
	var left := 0.0          ## s to the end of the word
	var did: Array[float] = []
	var off := 0.0
	var at := Vector3.ZERO   ## where the word began
	var miss := 0.0          ## s its robots still fire at the ghost
	var rest := 0.0
	var ghost := Vector3.ZERO
	var run := Vector3.ZERO  ## the ghost's way
	var words := 0
	var right := 0
	var bits := 0.0          ## of surprise a word, lately
	var broken := 0
	var body: Node3D
	var ink: ShaderMaterial
	var tiles: Array[Tile] = []
	var ahead: Array[Tile] = []
	var laid := 0

## A word on the floor.
class Tile:
	extends Node3D
	var paper: MeshInstance3D
	var mat: StandardMaterial3D
	var ink: Label3D
	var born := -1

static var now: NextToken

var deep_after := ""      ## the task after which it searches deeper
var deep_until := ""
var readers: Array[Reader] = []
var perplexed := {}       ## robot -> {left, soak, pace}
var deep := false

var _told := false
var _roses: Array[TokenRose] = []
var _layer: CanvasLayer
var _halo: Node3D
var _says: Array[Label3D] = []
var halo_at := Vector3.INF

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _ready() -> void:
	add_to_group("next_token")
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	if halo_at.is_finite():
		_build_halo()

# ---------- reading ----------

func beat() -> float:
	return BEAT_DEEP if deep else BEAT

func sure_at() -> float:
	return SURE_DEEP if deep else SURE

func _physics_process(delta: float) -> void:
	if GameState.current_state != GameState.State.PLAYING:
		return
	if not deep and deep_after != "" and GameState.is_task_done(deep_after) and not GameState.is_task_done(deep_until):
		deep = true
		GameState.skirmish_event.emit(tr("BEAM SEARCH"), tr("The Foundry needs less to be sure of you now."))
	elif deep and GameState.is_task_done(deep_until):
		deep = false
	for p: Node3D in GameState.players():
		var r := reader(p)
		if r == null:
			r = Reader.new()
			r.who = p as CharacterBody3D
			_begin(r)
			readers.append(r)
		_read(r, delta)
	for i in range(readers.size() - 1, -1, -1):
		if not is_instance_valid(readers[i].who):
			_forget(readers[i])
			readers.remove_at(i)
	_mind(delta)

func reader(p: Node) -> Reader:
	for r in readers:
		if r.who == p:
			return r
	return null

## What a player is doing this moment, in words.
static func doing(p: CharacterBody3D) -> int:
	if float(p.get("_dash_time")) > 0.0:
		return Word.DASH
	if not p.is_on_floor() and p.velocity.y > 1.5:
		return Word.JUMP
	if bool(p.get("_is_crouching")) and p.is_on_floor():
		return Word.DUCK
	var v := p.global_basis.inverse() * p.velocity
	v.y = 0.0
	if v.length() < STILL:
		return Word.WAIT
	if absf(v.x) > absf(v.z) * 0.9:
		return Word.LEFT if v.x < 0.0 else Word.RIGHT
	return Word.RUN if v.z < 0.0 else Word.BACK

## The way a word goes, flat, in the world.
static func way(p: Node3D, word: int) -> Vector3:
	var b := p.global_basis
	match word:
		Word.RUN: return -b.z
		Word.BACK: return b.z
		Word.LEFT: return -b.x
		Word.RIGHT: return b.x
		Word.JUMP, Word.DASH:
			var v := (p as CharacterBody3D).velocity
			v.y = 0.0
			return v.normalized() if v.length() > STILL else -b.z
	return Vector3.ZERO

func _read(r: Reader, delta: float) -> void:
	r.miss = maxf(0.0, r.miss - delta)
	r.rest = maxf(0.0, r.rest - delta)
	var w := doing(r.who)
	# A leap is short and says more than what goes on under it.
	r.did[w] += delta * (3.0 if w == Word.JUMP or w == Word.DASH else 1.0)
	if r.sure and r.miss <= 0.0:
		r.off = r.off + delta if w != r.word else maxf(0.0, r.off - delta)
		if r.off >= SLIP and r.rest <= 0.0 and r.heard:
			_surprise(r, w)
	r.left -= delta
	if r.left <= 0.0:
		_write(r, NextToken.likeliest(PackedFloat32Array(r.did)))
	_move_ghost(r, delta)

## Somebody is fighting them, so it matters what they do next.
func _heard(r: Reader) -> bool:
	for n in get_tree().get_nodes_in_group("enemy"):
		if _reads_along(n as EnemyBase, r):
			return true
	return false

func _reads_along(e: EnemyBase, r: Reader) -> bool:
	return e != null and e.target == r.who and not e.hijacked and e.state in [EnemyBase.State.CHASE, EnemyBase.State.ATTACK] \
			and e.global_position.distance_to(r.who.global_position) < FAR

func _begin(r: Reader) -> void:
	r.did.resize(WORDS.size())
	r.did.fill(0.0)
	r.at = r.who.global_position
	r.left = beat()
	r.odds = r.model.next(r.model.past)
	r.word = NextToken.likeliest(r.odds)
	for i in 14:
		r.tiles.append(_tile())
	for i in 3:
		r.ahead.append(_tile())

## The word is over: take it down, and think about the next.
func _write(r: Reader, w: int) -> void:
	r.words += 1
	if w == r.word:
		r.right += 1
	r.bits = lerpf(r.bits, -log(maxf(r.odds[w], 0.001)) / log(2.0), 1.0 if r.words == 1 else 0.12)
	r.model.read(w)
	_print(r, w)
	wrote.emit(r, w)
	r.did.fill(0.0)
	r.left = beat()
	r.off = 0.0
	r.at = r.who.global_position
	if r == readers[0]:
		GameState.stat_predicted = share(r)
	r.odds = r.model.next(r.model.past)
	r.word = NextToken.likeliest(r.odds)
	var was := r.sure and r.heard
	r.sure = r.odds[r.word] >= sure_at()
	r.heard = _heard(r)
	if r.sure and not was and r.miss <= 0.0 and r.heard:
		AudioBus.play_synth_ui("token_sure", -13.0, 1.0)
		if not _told:
			_told = true
			GameState.skirmish_event.emit(tr("IT COMPLETES YOUR SENTENCE"), tr("While it is sure of your next step, its robots do not miss. Do something else."))
	_expect(r)
	_tell_halo()

## How much of what they did it saw coming, 0 to 1.
func share(r: Reader) -> float:
	return float(r.right) / float(maxi(1, r.words))

## Two to the surprise of a word: how many words it is hesitating between, on average.
func perplexity(r: Reader) -> float:
	return pow(2.0, r.bits)

# ---------- being wrong ----------

func _surprise(r: Reader, w: int) -> void:
	r.miss = LOST
	r.rest = LOST + REST
	r.off = 0.0
	r.broken += 1
	r.run = way(r.who, r.word) * maxf(5.0, Vector2(r.who.velocity.x, r.who.velocity.z).length())
	if r.word in [Word.WAIT, Word.DUCK]:
		r.run = Vector3.ZERO
	r.ghost = r.who.global_position + r.run * 0.15
	_raise_ghost(r)
	for t in r.ahead:
		t.mat.albedo_color = Color(RED, 0.75)
		t.ink.modulate = Color(1, 1, 1, 0.9)
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if _reads_along(e, r):
			_perplex(e)
	AudioBus.play_synth_ui("token_wrong", -4.0, 1.0)
	GameState.note_perplexed(r.broken, r.who.global_position)
	surprised.emit(r, r.word, w)

func _perplex(e: EnemyBase) -> void:
	if perplexed.has(e):
		perplexed[e]["left"] = LOST
		return
	perplexed[e] = {"left": LOST, "soak": e.hp.soak, "pace": e.pace}
	e.hp.soak *= SOFT
	e.pace *= SLOW
	_eyes(e, VIOLET)
	e._think("perplexed")

func _mind(delta: float) -> void:
	for e: Variant in perplexed.keys():
		if not is_instance_valid(e):
			perplexed.erase(e)
			continue
		perplexed[e]["left"] -= delta
		if perplexed[e]["left"] <= 0.0:
			(e as EnemyBase).hp.soak = perplexed[e]["soak"]
			(e as EnemyBase).pace = perplexed[e]["pace"]
			_eyes(e, Color.TRANSPARENT)
			perplexed.erase(e)

func _eyes(e: EnemyBase, tint: Color) -> void:
	for m in e.find_children("*", "RobotModel", true, false):
		(m as RobotModel).tint_eyes(tint)

# ---------- the robots' aim (EnemyBase.scatter_aim) ----------

## The way a round of `e`'s goes that would have gone `dir`.
func aim(e: EnemyBase, dir: Vector3) -> Vector3:
	if e.muzzle == null:
		return dir
	var from := e.muzzle.global_position
	var speed: Variant = e.get("projectile_speed") if "projectile_speed" in e else e.get("proj_speed")
	var off := shift(e, from, float(speed) if speed != null else 0.0)
	return dir if off == Vector3.ZERO else (dir * from.distance_to(e.target.global_position) + off).normalized()

## How far beside a player `e` puts its mark: at who they would have been, or where they will be
## when what it sends from `from` at `speed` gets there. What is there at once (0) needs no lead.
func shift(e: EnemyBase, from: Vector3, speed := 0.0) -> Vector3:
	var r := reader(e.target)
	var off := Vector3.ZERO
	if r == null:
		return off
	if r.miss > 0.0:
		off = r.ghost - r.who.global_position
	elif r.sure and speed > 1.0:
		off = r.who.velocity * (from.distance_to(r.who.global_position) / speed * float(LEAD[clampi(GameState.difficulty, 0, 2)]))
	off.y = 0.0
	return off

## Of their spread, how much is left to them.
func spread(e: EnemyBase) -> float:
	var r := reader(e.target)
	return TIGHT[clampi(GameState.difficulty, 0, 2)] if r != null and r.sure and r.miss <= 0.0 else 1.0

# ---------- who you would have been ----------

func _raise_ghost(r: Reader) -> void:
	if r.body == null:
		r.body = Node3D.new()
		add_child(r.body)
		var m := FIGURE.instantiate() as Node3D
		m.scale = Vector3.ONE * 0.4
		m.rotation.y = PI
		r.body.add_child(m)
		r.ink = ShaderMaterial.new()
		r.ink.shader = GHOST
		for n in m.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).material_override = r.ink
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var l := Label3D.new()
		l.name = "Word"
		l.font_size = 72
		l.pixel_size = 0.005
		l.outline_size = 16
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.modulate = GREEN
		l.position.y = 2.15
		r.body.add_child(l)
	(r.body.get_node("Word") as Label3D).text = tr(WORDS[r.word])
	r.body.visible = true
	r.body.global_position = r.ghost
	var d := r.run if r.run.length() > 0.1 else -r.who.global_basis.z
	r.body.global_basis = Basis.looking_at(d.normalized(), Vector3.UP)
	var an := r.body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if an:
		var clip := "Running" if r.run.length() > 0.1 else "Idle"
		if an.has_animation(clip):
			an.play(clip)

func _move_ghost(r: Reader, delta: float) -> void:
	if r.body == null or not r.body.visible:
		return
	if r.miss <= 0.0:
		r.body.visible = false
		return
	# It runs on until there is a wall, or three quarters of a second are over.
	if r.miss > LOST - 0.75 and r.run.length() > 0.1:
		var step := r.run * delta
		var q := PhysicsRayQueryParameters3D.create(r.ghost + Vector3.UP, r.ghost + Vector3.UP + r.run.normalized() * 0.6 + step, 1)
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			r.ghost += step
	else:
		r.run = Vector3.ZERO
		var an := r.body.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if an and an.current_animation == "Running" and an.has_animation("Idle"):
			an.play("Idle", 0.2)
	r.body.global_position = r.ghost
	r.ink.set_shader_parameter("fade", smoothstep(0.0, 0.5, r.miss))

# ---------- the sentence ----------

## The colours of a tokenizer.
const PAPER := [Color(0.72, 0.64, 0.96), Color(0.58, 0.88, 0.68), Color(0.98, 0.83, 0.5), Color(0.97, 0.66, 0.66), Color(0.56, 0.84, 0.95)]

func _tile() -> Tile:
	var t := Tile.new()
	t.top_level = true
	t.visible = false
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	t.paper = MeshInstance3D.new()
	t.paper.mesh = q
	t.paper.rotation.x = -PI * 0.5
	t.paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t.mat = StandardMaterial3D.new()
	t.mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	t.mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	t.mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	t.mat.render_priority = 1
	t.paper.material_override = t.mat
	t.add_child(t.paper)
	t.ink = Label3D.new()
	t.ink.rotation.x = -PI * 0.5
	t.ink.position.y = 0.012
	t.ink.font_size = 96
	t.ink.outline_size = 0
	t.ink.pixel_size = 0.0055
	t.ink.shaded = false
	t.ink.render_priority = 2
	t.add_child(t.ink)
	add_child(t)
	return t

## Lay a word on the floor from `a` to `b`; it reads for who looks along `yaw`.
func _lay(t: Tile, a: Vector3, b: Vector3, yaw: float, text: String) -> bool:
	var mid := (a + b) * 0.5
	var q := PhysicsRayQueryParameters3D.create(mid + Vector3.UP * 1.2, mid + Vector3.DOWN * 5.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7:
		t.visible = false
		return false
	var turn := Basis(Vector3.UP, yaw)
	var up: Vector3 = hit["normal"]
	var fwd := (turn * Vector3.FORWARD).slide(up).normalized()
	t.global_transform = Transform3D(Basis(fwd.cross(up), up, -fwd), hit["position"] + up * 0.045)
	var d := turn.inverse() * (b - a)
	t.ink.text = text
	var wide := 0.32 * text.strip_edges().length() + 0.4
	t.paper.scale = Vector3(maxf(wide, absf(d.x) - 0.12), maxf(0.78, absf(d.z) - 0.12), 1.0)
	t.visible = true
	return true

func _print(r: Reader, w: int) -> void:
	var to := r.who.global_position
	if r.at.distance_to(to) > 0.9 or r.laid == 0:
		var t := r.tiles[r.laid % r.tiles.size()]
		t.born = r.laid
		_lay(t, r.at, to, r.who.global_rotation.y, tr(WORDS[w]))
		r.laid += 1
	for t in r.tiles:
		var age := float(r.laid - 1 - t.born) / float(r.tiles.size())
		var a := 0.78 * (1.0 - age)
		t.mat.albedo_color = Color(PAPER[t.born % PAPER.size()] * 0.8, a) if t.born >= 0 else Color.TRANSPARENT
		t.ink.modulate = Color(0.05, 0.05, 0.08, minf(1.0, a * 1.6))

## What comes next, as far as it can see: grey, and fainter the less it would bet on it.
func _expect(r: Reader) -> void:
	var text: Array[int] = r.model.past.duplicate()
	var at := r.who.global_position
	var bet := 1.0
	var speed := clampf(Vector2(r.who.velocity.x, r.who.velocity.z).length(), 4.0, 11.0)
	for i in r.ahead.size():
		var p := r.model.next(text)
		var w := NextToken.likeliest(p)
		bet *= p[w]
		text.append(w)
		var to := at + way(r.who, w) * speed * beat()
		var t := r.ahead[i]
		if at.distance_to(to) < 0.5 or bet < 0.12 or r.miss > 0.0:
			t.visible = false
			continue
		_lay(t, at, to, r.who.global_rotation.y, "%s %d%%" % [tr(WORDS[w]), roundi(p[w] * 100.0)])
		var hot := r.sure and r.heard and i == 0
		t.mat.albedo_color = Color(RED * 0.7 if hot else Color(0.2, 0.24, 0.25), (0.5 if hot else 0.4) * bet)
		t.ink.modulate = Color(Color(1.0, 0.72, 0.66) if hot else Color(0.55, 0.6, 0.6), clampf(bet, 0.15, 0.85))
		at = to

# ---------- the glass, and the core ----------

func _process(_delta: float) -> void:
	_layer.visible = GameState.current_state == GameState.State.PLAYING
	if _roses.size() != readers.size():
		for o in _roses:
			o.queue_free()
		_roses.clear()
		for i in readers.size():
			var o := TokenRose.new()
			o.place((float(i) + 0.5) / float(readers.size()))
			_layer.add_child(o)
			_roses.append(o)
	for i in readers.size():
		_roses[i].show_odds(readers[i])
	if _halo:
		_halo.rotation.y += _delta * 0.35

func _build_halo() -> void:
	_halo = Node3D.new()
	_halo.position = halo_at
	add_child(_halo)
	for i in 3:
		var l := Label3D.new()
		l.font_size = 120
		l.pixel_size = 0.0062
		l.outline_size = 22
		l.outline_modulate = Color(0, 0.05, 0.02, 0.8)
		l.modulate = GREEN
		l.double_sided = false
		var turn := Basis(Vector3.UP, TAU * i / 3.0)
		l.transform = Transform3D(turn, turn * Vector3(0, 0, 2.5))
		_halo.add_child(l)
		_says.append(l)

func _tell_halo() -> void:
	if _says.is_empty() or readers.is_empty():
		return
	var r := readers[0]
	_says[0].text = "%s %d%%" % [tr(WORDS[r.word]), roundi(r.odds[r.word] * 100.0)]
	_says[1].text = tr("PERPLEXITY %.1f") % perplexity(r)
	_says[2].text = tr("%d%% PREDICTABLE") % roundi(share(r) * 100.0)
	for l in _says:
		l.modulate = RED if r.sure and r.heard else GREEN

func _forget(r: Reader) -> void:
	for t in r.tiles + r.ahead:
		t.queue_free()
	if r.body:
		r.body.queue_free()
