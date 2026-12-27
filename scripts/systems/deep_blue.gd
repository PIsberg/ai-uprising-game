class_name DeepBlue
# @lat: [[level-system#The Hall of Solved Games]]
extends Node3D
## Chess against a machine that waits for nobody (level `museum`). Thirteen black men on
## squares of 5 m, and every time the clock strikes the machine makes its best move, by the
## rules (ChessRules). You are white, all of it, and you walk where you like: but you attack
## only what your piece attacks from the square you stand on, and only what you attack can be
## hurt. You begin as a pawn. Take a man and you move like him; or cross the board to the
## last rank and be a queen.
##   red     a black man attacks this square
##   cyan    you do
##   the square that pulses is where its next move goes. If that is where you stand, go
## Two do not fit on one square: beside a black man you attack nothing, and he shoves.
## The king ends it: shot down, or mated. A man taken while he winds up costs it the move.
## tests/chess_rules_probe, tests/deep_blue_probe.

signal began
signal wrote(line: String)          ## a move, as they write them down
signal formed(who: Node, kind: int)
signal struck(who: Node, piece: ChessPiece)
signal beaten(mate: bool)

const K := ChessRules.Kind
const SQ := 5.0
const OFF := Vector2i(-1, -1)
const SETUP := [
	[K.ROOK, 0, 7], [K.QUEEN, 3, 7], [K.ROOK, 5, 7], [K.KING, 6, 7],
	[K.PAWN, 0, 6], [K.PAWN, 5, 6], [K.PAWN, 6, 6], [K.PAWN, 7, 6],
	[K.KNIGHT, 2, 5], [K.BISHOP, 4, 5], [K.KNIGHT, 5, 5],
	[K.PAWN, 2, 4], [K.PAWN, 3, 4],
]
const PERIOD: Array[float] = [4.6, 3.5, 2.9]   ## s from one move to the next, by difficulty
const NOTICE: Array[float] = [1.7, 1.35, 1.1]  ## s a move is shown before it is made
const BLITZ := 0.72                            ## of both once the king is half down or five are left
const SLOPPY: Array[float] = [0.35, 0.1, 0.0]  ## how often it plays its second best
const BITE: Array[float] = [24.0, 32.0, 32.0, 38.0, 46.0, 32.0]
const BITE_TIER: Array[float] = [0.65, 1.0, 1.25]
const SHOVE := 8.0                             ## what a man does to who stands on his square
const SHOVE_AFTER := 0.7                       ## s they have to leave it
const POINTS: Array[int] = [80, 200, 200, 320, 600, 1500]
const TEACH := "You move like a PAWN: you can only hurt what stands on a square your piece attacks (the brackets). Take a piece and you move like it."
const TEACH_RED := "⚠ RED SQUARES are attacked. The one that pulses is the next move. Be somewhere else when the clock strikes."

var on := false
var done := false
var men := {}                 ## square -> Kind
var who := {}                 ## square -> ChessPiece
var forms := {}               ## player -> Kind
var at := {}                  ## player -> square, OFF when not on the board
var reach := {}               ## player -> the squares they attack
var plan := {}                ## {piece, from, to, takes}: the move it is about to make
var left := 0.0               ## s to its next move
var count := 19               ## the move they are at
var taken_n := 0
var strikes := 0
var clock: SplitClock
var rng := RandomNumberGenerator.new()

var _moving := {}             ## {piece, a, b, t, dur, leap, bit: Array}
var _dirty := true
var _red := {}                ## squares black attacks
var _heat: Image
var _tex: ImageTexture
var _now := PackedFloat32Array()
var _mat: ShaderMaterial
var _icons: Array[PieceIcon] = []
var _clank := 0.0
var _awake := 0.0
var _beside := {}             ## player -> s on a square with a man on it

func _ready() -> void:
	add_to_group("deep_blue")
	rng.randomize()
	_build_board()
	for s: Array in SETUP:
		_put(s[0], Vector2i(s[1], s[2]))
	clock = SplitClock.new()
	add_child(clock)

func _put(kind: int, square: Vector2i) -> ChessPiece:
	var p := ChessPiece.new()
	p.kind = kind
	p.square = square
	p.board = self
	p.position = place(square)
	add_child(p)
	men[square] = kind
	who[square] = p
	_dirty = true
	return p

## Its middle, in the board's own space. White's side is south, +z.
static func place(square: Vector2i) -> Vector3:
	return Vector3((square.x - 3.5) * SQ, 0.0, (3.5 - square.y) * SQ)

func square_of(world: Vector3) -> Vector2i:
	var p := to_local(world)
	var s := Vector2i(floori(p.x / SQ + 4.0), floori(4.0 - p.z / SQ))
	return s if ChessRules.on_board(s) and p.y > -1.0 and p.y < 7.0 else OFF

func form_of(p: Node) -> int:
	return int(forms.get(p, K.PAWN))

func king() -> ChessPiece:
	var s := ChessRules.king_at(men)
	return who.get(s)

## Where each of ours stands, for the rules.
func people() -> Dictionary:
	var out := {}
	for p: Node in at.keys():
		if is_instance_valid(p) and at[p] != OFF and not men.has(at[p]):
			out[at[p]] = form_of(p)
	return out

func fast() -> bool:
	var k := king()
	return men.size() <= 5 or (k != null and k.hp.current_health < k.hp.max_health * 0.5)

func period() -> float:
	return PERIOD[clampi(GameState.difficulty, 0, 2)] * (BLITZ if fast() else 1.0)

func notice() -> float:
	return NOTICE[clampi(GameState.difficulty, 0, 2)] * (BLITZ if fast() else 1.0)

# ---------- the game ----------

func _physics_process(delta: float) -> void:
	_clank = maxf(0.0, _clank - delta)
	if done:
		return
	_where()
	if not on:
		if at.values().any(func(s: Vector2i) -> bool: return s != OFF):
			_begin()
		return
	for p: Node in at.keys():
		if at[p] != OFF and (at[p] as Vector2i).y == 7 and form_of(p) == K.PAWN:
			_become(p, K.QUEEN)
			GameState.skirmish_event.emit("PROMOTED", "A pawn that crosses the board is a queen. Nobody took that rule out.")
			GameState.promoted.emit()
	if _dirty:
		_look()
	if not _moving.is_empty():
		_travel(delta)
	else:
		_shove(delta)
	left -= delta
	if plan.is_empty() and left <= notice():
		_think()
	elif not plan.is_empty() and left <= 0.0:
		_play()

func _begin() -> void:
	on = true
	left = period() + 2.5
	add_to_group("holds_events")
	AudioBus.play_synth_at("chess_tock", global_position + Vector3.UP * 3.0, 6.0, 0.7)
	GameState.skirmish_event.emit("DEEP BLUE, 1997", "It moves when the clock strikes. You are white. All of it.")
	GameState.teach_once("deep_blue", TEACH)
	began.emit()

func _where() -> void:
	for p in GameState.players():
		var s := OFF
		if not (p.has_method("is_down") and p.is_down()):
			s = square_of(p.global_position)
		if s != at.get(p, OFF) or not at.has(p):
			at[p] = s
			_dirty = true
	for p: Variant in at.keys():
		if not is_instance_valid(p):
			at.erase(p)
			_dirty = true

func _look() -> void:
	_dirty = false
	_red.clear()
	for s: Vector2i in men:
		for a in ChessRules.attacks(int(men[s]), s, men, false):
			_red[a] = true
	reach.clear()
	for p: Node in at.keys():
		var mine: Array[Vector2i] = []
		if at[p] != OFF and not men.has(at[p]):
			mine = ChessRules.attacks(form_of(p), at[p], men, true)
		reach[p] = mine
	for s: Vector2i in who:
		(who[s] as ChessPiece).threatened = reach.values().any(func(r: Array) -> bool: return r.has(s))
	if at.keys().any(func(p: Node) -> bool: return _red.has(at[p])):
		GameState.teach_once("deep_blue_red", TEACH_RED)

func _think() -> void:
	var ours := people()
	if ChessRules.mated(men, ours):
		_mate()
		return
	var best := ChessRules.ranked(men, ours, rng)
	if best.is_empty():
		left = period()
		return
	var pick: Array = best[0]
	if best.size() > 1 and rng.randf() < SLOPPY[clampi(GameState.difficulty, 0, 2)]:
		pick = best[1]
	plan = {"piece": who[pick[1]], "from": pick[1], "to": pick[2], "takes": ours.has(pick[2])}
	(plan["piece"] as ChessPiece).striking = plan["takes"]
	AudioBus.play_synth_at("chess_tock", (plan["piece"] as Node3D).global_position + Vector3.UP * 2.0, 4.0 if plan["takes"] else -2.0, 1.25 if plan["takes"] else 1.0)

func _play() -> void:
	var p: ChessPiece = plan["piece"]
	var from: Vector2i = plan["from"]
	var to: Vector2i = plan["to"]
	var takes: bool = people().has(to)
	plan = {}
	left = period()
	count += 1
	men.erase(from)
	who.erase(from)
	men[to] = p.kind
	who[to] = p
	p.square = to
	p.striking = false
	_dirty = true
	var leap := p.kind == K.KNIGHT
	_moving = {"piece": p, "a": place(from), "b": place(to), "t": 0.0, "leap": leap, "bit": [],
		"dur": 0.6 if leap else clampf(0.22 + 0.06 * Vector2(to - from).length(), 0.28, 0.6)}
	if not leap:
		AudioBus.play_synth_at("chess_slide", p.global_position, 2.0, randf_range(0.92, 1.08))
	var line := "%d... %s%s%s" % [count, _letter(p.kind, from, takes), "x" if takes else "", ChessRules.name_of(to)]
	_look()
	if ChessRules.attacks(p.kind, to, men, false).any(func(s: Vector2i) -> bool: return at.values().has(s)):
		line += "+"
	wrote.emit(line)

func _letter(kind: int, from: Vector2i, takes: bool) -> String:
	return ("abcdefgh"[from.x] if takes else "") if kind == K.PAWN else ChessRules.LETTER[kind]

func _travel(delta: float) -> void:
	var p: ChessPiece = _moving["piece"]
	if not is_instance_valid(p) or p.fallen:
		_moving = {}
		return
	_moving["t"] += delta
	var u := minf(1.0, float(_moving["t"]) / float(_moving["dur"]))
	var pos: Vector3 = (_moving["a"] as Vector3).lerp(_moving["b"], u * u * (3.0 - 2.0 * u))
	if _moving["leap"]:
		pos.y = 5.5 * 4.0 * u * (1.0 - u)
	p.position = pos
	for w in GameState.living_players():
		var d := w.global_position - p.global_position
		if absf(d.y) < 3.0 and Vector2(d.x, d.z).length() < ChessPiece.WIDE[p.kind] + 0.55 and not _moving["leap"]:
			_bite(p, w)
	if u < 1.0:
		return
	# It lands on all of its square.
	for w in GameState.living_players():
		if square_of(w.global_position) == p.square and to_local(w.global_position).y < 3.0:
			_bite(p, w)
	_moving = {}
	AudioBus.play_synth_at("chess_land", p.global_position, 5.0, lerpf(1.15, 0.8, p.kind / 5.0))
	WorldModel.thump(self, to_global(place(p.square)), SQ * 0.72, ChessPiece.IDLE)
	for w in GameState.players():
		if w.has_method("shake") and w.global_position.distance_to(p.global_position) < 14.0:
			w.shake(0.35)
	if p.kind == K.PAWN and p.square.y == 0:
		p.become(K.QUEEN)
		men[p.square] = K.QUEEN
		_dirty = true
		GameState.skirmish_event.emit("BLACK HAS A NEW QUEEN", "Its pawns can cross the board as well.")

func _bite(p: ChessPiece, w: Node3D) -> void:
	if (_moving["bit"] as Array).has(w):
		return
	(_moving["bit"] as Array).append(w)
	var hp := w.get_node_or_null("Damageable") as Damageable
	if hp:
		hp.apply_damage(BITE[p.kind] * BITE_TIER[clampi(GameState.difficulty, 0, 2)], p, false, p.global_position)
	strikes += 1
	struck.emit(w, p)
	_away(p, w) # nobody stands inside a rook

func _away(p: ChessPiece, w: Node3D) -> void:
	if not w.has_method("launch"):
		return
	var away := w.global_position - to_global(place(p.square))
	away.y = 0.0
	away = away.normalized() if away.length() > 0.2 else global_basis.z
	w.launch(away * 11.0 + Vector3.UP * 4.0, 0.3)

## No black move goes to a square with a black man on it, so it would be the one safe place.
func _shove(delta: float) -> void:
	for w in GameState.living_players():
		var p: ChessPiece = who.get(at.get(w, OFF))
		if p == null:
			_beside.erase(w)
			continue
		_beside[w] = float(_beside.get(w, 0.0)) + delta
		if _beside[w] < SHOVE_AFTER:
			continue
		_beside[w] = 0.0
		var hp := w.get_node_or_null("Damageable") as Damageable
		if hp:
			hp.apply_damage(SHOVE * BITE_TIER[clampi(GameState.difficulty, 0, 2)], p, false, p.global_position)
		AudioBus.play_synth_at("chess_land", p.global_position, 0.0, 1.3)
		_away(p, w)

# ---------- yours ----------

## Whether what `source` does to it counts.
func may_take(p: ChessPiece, source: Variant) -> bool:
	return on and not done and is_instance_valid(source) and (reach.get(source, []) as Array).has(p.square)

func bounced(p: ChessPiece, source: Variant) -> void:
	if _clank > 0.0:
		return
	_clank = 0.12
	AudioBus.play_synth_at("ricochet", p.eye(), -8.0, randf_range(0.7, 0.9))
	if on and is_instance_valid(source) and (source as Node).is_in_group("player"):
		GameState.teach_once("deep_blue_stone", "It is stone to you from here. Stand where your piece attacks its square.")

func taken(p: ChessPiece, by: Node) -> void:
	if done or p.fallen:
		return
	men.erase(p.square)
	who.erase(p.square)
	taken_n += 1
	_dirty = true
	GameState.add_kill(POINTS[p.kind], "BLACK " + ChessRules.NAMES[p.kind])
	AudioBus.play_synth_at("chess_take", p.global_position + Vector3.UP, 6.0, lerpf(1.2, 0.8, p.kind / 5.0))
	if p.kind == K.KING:
		_win(p, false, by)
		return
	p.fallen = true
	p.collision_layer = 0
	Shards.burst(self, p)
	if plan.get("piece") == p:
		plan = {}
		left = period()
		GameState.skirmish_event.emit("IT LOSES A TEMPO", "You took the piece it was about to move.")
	if _moving.get("piece") == p:
		_moving = {}
	if p.kind != K.PAWN and by != null and by.is_in_group("player"):
		_become(by, p.kind)
	_drop(p)
	p.queue_free()

func _become(p: Node, kind: int) -> void:
	forms[p] = kind
	_dirty = true
	AudioBus.play_synth_ui("combo_up", -4.0, 0.8 + kind * 0.08)
	if p.has_method("notify_pickup"):
		p.notify_pickup(tr("YOU MOVE LIKE A %s") % tr(ChessRules.NAMES[kind]))
	formed.emit(p, kind)

func _drop(p: ChessPiece) -> void:
	var what: PackedScene = EnemyBase.PICKUP_AMMO if taken_n % 2 == 1 else EnemyBase.PICKUP_HEALTH
	var it := what.instantiate() as Node3D
	get_parent().add_child(it)
	it.global_position = p.global_position + Vector3(0, 0.3, 0)

func _mate() -> void:
	var k := king()
	wrote.emit("#")
	GameState.skirmish_event.emit("CHECKMATE", "No shot needed. It saw that nine moves ago.")
	GameState.checkmate.emit()
	GameState.add_kill(POINTS[K.KING], "BLACK KING")
	_win(k, true, null)

func _win(k: ChessPiece, mate: bool, by: Node) -> void:
	done = true
	plan = {}
	_moving = {}
	remove_from_group("holds_events")
	var from := (by as Node3D).global_position if by is Node3D else to_global(Vector3(0, 0, SQ * 4.0))
	k.topple(k.global_position - from)
	wrote.emit("1-0")
	_red.clear()
	reach.clear()
	for s: Vector2i in who:
		var p: ChessPiece = who[s]
		p.fallen = true
		p.collision_layer = 0
		p._lit.emission_energy_multiplier = 0.0
		var tw := p.create_tween()
		tw.tween_interval(0.4 + 0.12 * absf(s.x - k.square.x) + 0.12 * absf(s.y - k.square.y))
		tw.tween_property(p, "position:y", -ChessPiece.TALL[p.kind] - 0.3, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(p.queue_free)
	men.clear()
	who.clear()
	beaten.emit(mate)

# ---------- looks ----------

func _process(delta: float) -> void:
	_awake = move_toward(_awake, 1.0 if on and not done else 0.0, delta * 1.2)
	_mat.set_shader_parameter("awake", _awake)
	_warm(delta)
	clock.tick(delta)
	for i in clock.faces.size():
		_face(i)

func _warm(delta: float) -> void:
	if _awake <= 0.0 and not on:
		return
	var goal := {}
	for p: Node in reach:
		for s: Vector2i in reach[p]:
			goal[s] = true
	var to: Vector2i = plan.get("to", OFF)
	var stood := at.values()
	var k := minf(1.0, delta * 10.0)
	for r in 8:
		for f in 8:
			var s := Vector2i(f, r)
			var i := (r * 8 + f) * 4
			_now[i] = lerpf(_now[i], float(_red.has(s)), k)
			_now[i + 1] = lerpf(_now[i + 1], float(goal.has(s)), k)
			_now[i + 2] = lerpf(_now[i + 2], (1.0 if plan["takes"] else 0.45) if s == to else 0.0, minf(1.0, k * 2.0))
			_now[i + 3] = lerpf(_now[i + 3], float(stood.has(s)), k)
			_heat.set_pixel(f, 7 - r, Color(_now[i], _now[i + 1], _now[i + 2], _now[i + 3]))
	_tex.update(_heat)

func _face(i: int) -> void:
	var f: Dictionary = clock.faces[i]
	var ps := GameState.players()
	var p: Node = ps[i] if i < ps.size() else null
	var show: bool = on and not done and p != null and at.get(p, OFF) != OFF
	if not f.has("icon"):
		var icon := PieceIcon.new()
		icon.position = Vector2(0, -352)
		(f["box"] as Control).add_child(icon)
		f["icon"] = icon
	(f["box"] as Control).visible = show
	if not show:
		return
	var icon: PieceIcon = f["icon"]
	icon.kind = form_of(p)
	var here: bool = not plan.is_empty() and plan["takes"] and plan["to"] == at[p]
	var c := ChessPiece.STRIKES if here else (Color(1.0, 0.75, 0.7) if _red.has(at[p]) else Color.WHITE)
	clock.show_face(i, tr("YOU ARE A %s") % tr(ChessRules.NAMES[icon.kind]), c, left / maxf(0.1, period()))
	f["hint"].text = tr("IT TAKES YOU ON %s") % ChessRules.name_of(at[p]) if here else ""

func _build_board() -> void:
	_now.resize(256)
	_heat = Image.create(8, 8, false, Image.FORMAT_RGBA8)
	_tex = ImageTexture.create_from_image(_heat)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/chess_board.gdshader")
	_mat.set_shader_parameter("heat", _tex)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(SQ * 8.0, SQ * 8.0)
	mi.mesh = pm
	mi.material_override = _mat
	mi.position.y = 0.015
	add_child(mi)
	var half := SQ * 4.0
	for s: float in [-1.0, 1.0]:
		_strip(Vector3(0, 0.02, s * (half + 0.6)), Vector3(half * 2.0 + 2.4, 0.04, 1.2))
		_strip(Vector3(s * (half + 0.6), 0.02, 0), Vector3(1.2, 0.04, half * 2.0))
		for i in 8:
			_mark("abcdefgh"[i], Vector3((i - 3.5) * SQ, 0.05, s * (half + 0.6)))
			_mark(str(i + 1), Vector3(s * (half + 0.6), 0.05, (3.5 - i) * SQ))

func _strip(pos: Vector3, size: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = BoxSet.mat(Color(0.16, 0.09, 0.05), 0.3)
	mi.position = pos
	add_child(mi)

func _mark(t: String, pos: Vector3) -> void:
	var l := Label3D.new()
	l.text = t
	l.font_size = 110
	l.pixel_size = 0.0062
	l.outline_size = 0
	l.modulate = Color(0.86, 0.72, 0.42)
	l.position = pos
	l.rotation.x = -PI * 0.5
	add_child(l)

## The outline of a piece on the HUD.
class PieceIcon extends Control:
	const PX := 13.0
	var kind := 0:
		set(v):
			if v != kind:
				kind = v
				_pop = 1.0
				queue_redraw()
	var _pop := 0.0

	func _process(delta: float) -> void:
		if _pop > 0.0:
			_pop = maxf(0.0, _pop - delta * 2.5)
			scale = Vector2.ONE * (1.0 + 0.7 * _pop * _pop)

	func _draw() -> void:
		for poly in ChessPiece.outline_of(kind):
			var px := PackedVector2Array()
			for v in poly:
				px.append(Vector2(v.x, -v.y) * PX)
			draw_colored_polygon(px, Color(0.97, 0.97, 0.93))
			px.append(px[0])
			draw_polyline(px, Color(0.05, 0.06, 0.1, 0.9), 1.5, true)

## What is left of a man: splinters of the stone he was.
class Shards extends MultiMeshInstance3D:
	const N := 46
	var _v: PackedVector3Array = []
	var _t := 0.0

	static func burst(on: Node3D, p: ChessPiece) -> void:
		var s := Shards.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var pm := PrismMesh.new()
		pm.size = Vector3(0.34, 0.5, 0.28)
		pm.material = ChessPiece.stone()
		mm.mesh = pm
		mm.instance_count = N
		s.multimesh = mm
		var tall: float = ChessPiece.TALL[p.kind]
		for i in N:
			var a := randf() * TAU
			var h := randf() * tall
			var r := randf() * ChessPiece.WIDE[p.kind] * 0.7
			var b := Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU).scaled(Vector3.ONE * randf_range(0.5, 1.7))
			mm.set_instance_transform(i, Transform3D(b, Vector3(cos(a) * r, h, sin(a) * r)))
			s._v.append(Vector3(cos(a) * randf_range(2.0, 8.0), randf_range(1.0, 7.0), sin(a) * randf_range(2.0, 8.0)))
		s.position = p.position
		s.custom_aabb = AABB(Vector3(-10, -1, -10), Vector3(20, 12, 20))
		on.add_child(s)

	func _process(delta: float) -> void:
		_t += delta
		if _t > 1.8:
			queue_free()
			return
		for i in N:
			var x := multimesh.get_instance_transform(i)
			_v[i].y -= 18.0 * delta
			x.origin += _v[i] * delta
			if x.origin.y < 0.1:
				x.origin.y = 0.1
				_v[i] = Vector3(_v[i].x * 0.5, absf(_v[i].y) * 0.3, _v[i].z * 0.5)
			else:
				x.basis = x.basis.rotated(Vector3(1, 0.3, 0.6).normalized(), delta * 7.0)
			if _t > 1.2:
				x.basis = x.basis.scaled(Vector3.ONE * (1.0 - minf(1.0, delta * 5.0)))
			multimesh.set_instance_transform(i, x)
