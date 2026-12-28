class_name CrowdVote
# @lat: [[levels-acts-1-3#The Crowd Vote]]
extends Node3D
## The robots who watch the stream vote on the rules of the fight. A stadium screen hangs
## over the yard and asks them which of two rules to play by next, one that suits the player
## and one that suits them, and they lean to theirs. A hit on half of the screen is worth
## votes for what is written on it, whoever fires it. The winner holds for a while, then
## they are asked again, until the task `until` is done.
##
## Def key `crowd_vote` (level_builder `_build_crowd_vote`). tests/crowd_vote_probe.

signal asked(good: String, bad: String)
signal ruled(id: String, upset: bool) ## `upset`: the player's rule won
signal lifted(id: String)

enum Is { RESTING, ASKING, RULING }

const RULES := {
	"gravity": {"title": "LOW GRAVITY", "text": "You jump four times as high. What you throw stays up.", "good": true, "secs": 18.0},
	"slow": {"title": "SLOW NEWS DAY", "text": "Robots walk and shoot at half speed.", "good": true, "secs": 18.0},
	"argue": {"title": "CIVIL DISCOURSE", "text": "Four robots change sides. They argue until they burst.", "good": true, "secs": 16.0},
	"chain": {"title": "CHAIN REACTION", "text": "Every robot that falls goes off like a grenade.", "good": true, "secs": 20.0},
	"floor": {"title": "THE FLOOR IS LAVA", "text": "Get up on something. Anything.", "good": false, "secs": 15.0},
	"doxxed": {"title": "DOXXED", "text": "Your address has been posted. They are coming.", "good": false, "secs": 16.0},
	"verified": {"title": "VERIFIED ROBOTS", "text": "A blue check stops half of every hit.", "good": false, "secs": 18.0},
	"viral": {"title": "GOING VIRAL", "text": "Robots are half again as fast.", "good": false, "secs": 16.0},
}
const ASK := 12.0          ## s a poll is open
const REST := 7.0          ## s from the end of a rule to the next poll
const TICK := 0.5          ## s between two lots of the crowd's votes ...
const LOT := Vector2(8, 20) ## ... of this many
const LEAN := 0.75         ## of which go to the robots' own rule
const PER_DAMAGE := 0.5    ## votes for a point of damage to the screen
const UPSETS := 3          ## polls won against them for the achievement

const LIGHT := 0.25        ## gravity, as a share
const SLOW := 0.5
const VIRAL := 1.5
const SOAK := 0.5
const ARGUE := 4
const BLAST := 5.0         ## m
const BLAST_HURT := 70.0   ## to a robot beside it, half of that at the edge
const BLAST_BITE := 10.0   ## to a player in it
const LAVA_WARN := 3.0     ## s before the floor burns
const LAVA_BITE := 3.0     ## twice a second
const LAVA_UP := 0.5       ## m: feet above this are off the floor
const DOXX := 6            ## robots sent at a time
const DOXX_FAR := 70.0

const GOOD := Color(0.3, 1.0, 0.62)
const BAD := Color(1.0, 0.36, 0.2)
const HALF := 5.2          ## m, half the screen's width at its foot; a metre more at its top
const TALL := 5.8
const TEACH := "THE CHAT VOTES ON THE RULES. Two rules on the big screen, one good for you. Every hit on that half is a vote."
const EXPLOSION := preload("res://scenes/fx/enemy_explosion.tscn")
const LAVA := preload("res://shaders/floor_is_lava.gdshader")

## Half of one face.
class Ballot:
	extends StaticBody3D
	var side := 0          ## 0: the player's rule, 1: theirs
	var hp: Damageable
	var title: Label3D
	var text: Label3D
	var share: Label3D
	var back: StandardMaterial3D
	var bar: Node3D
	var hot := 0.0

var until := ""
var first := 25.0
var extent := Vector2(100, 100)          ## of the floor that can be lava
var treats: Array[String] = ["overclock", "health", "overdrive"] ## on its roof

var state := Is.RESTING
var left := 0.0
var good := ""
var bad := ""
var votes: Array[float] = [0.0, 0.0]
var rule := ""             ## in force, "" for none
var over := false
var upsets := 0
var clock: SplitClock
var ballots: Array[Ballot] = []

var _t := 0.0
var _due := 0.0
var _burn := 0.0
var _posted := 0.0
var _adopt := 0.0
var _pop := 0.0
var _bags := {true: [], false: []}
var _touched := {}         ## robots the rule in force has changed
var _light: Array[Node3D] = []
var _fuses: Array = []     ## [where, s left]
var _heads: Array[Label3D] = []
var _lava: ShaderMaterial
var _floor: MeshInstance3D
var _lamp: OmniLight3D

func _ready() -> void:
	left = first
	add_to_group("holds_events") # they vote on one thing at a time
	clock = SplitClock.new()
	add_child(clock)
	_build()

# ---------- the vote ----------

func _physics_process(delta: float) -> void:
	_t += delta
	if over:
		return
	if until != "" and GameState.is_task_done(until):
		_close()
		return
	left -= delta
	match state:
		Is.RESTING:
			if left <= 0.0:
				_ask()
		Is.ASKING:
			_due += delta
			while _due >= TICK:
				_due -= TICK
				votes[1 if randf() < LEAN else 0] += randf_range(LOT.x, LOT.y)
			if left <= 0.0:
				_rule(good if votes[0] > votes[1] else bad)
		Is.RULING:
			_hold(delta)
			if left <= 0.0:
				_lift()
	_burn_fuses(delta)

## Each rule comes up once before any comes up again.
func _draw_one(is_good: bool) -> String:
	var bag: Array = _bags[is_good]
	if bag.is_empty():
		for id: String in RULES:
			if RULES[id]["good"] == is_good:
				bag.append(id)
		bag.shuffle()
	return bag.pop_back()

func _ask() -> void:
	ask(_draw_one(true), _draw_one(false))

func ask(a: String, b: String) -> void:
	_lift()
	good = a
	bad = b
	votes = [0.0, 0.0]
	_due = 0.0
	state = Is.ASKING
	left = ASK
	AudioBus.play_synth_at("vote_open", global_position + Vector3.UP * TALL, 6.0, 1.0)
	GameState.teach_once("crowd_vote", TEACH)
	asked.emit(good, bad)

## Whether the poll goes the player's way as it stands.
func leads() -> bool:
	return votes[0] > votes[1]

func share() -> float:
	var all := votes[0] + votes[1]
	return 0.5 if all <= 0.0 else votes[0] / all

func _voted(amount: float, source: Node, b: Ballot) -> void:
	b.hp.current_health = b.hp.max_health
	if state != Is.ASKING or over:
		return
	votes[b.side] += amount * PER_DAMAGE
	b.hot = 1.0
	if source != null and source.is_in_group("player"):
		GameState.register_hit() # a vote is no miss: the grade counts accuracy
	if _t - _pop > 0.06:
		_pop = _t
		AudioBus.play_synth_at("vote_cast", b.global_position, 2.0, 0.8 + 0.6 * share())

func _rule(id: String) -> void:
	rule = id
	state = Is.RULING
	left = RULES[id]["secs"]
	_burn = 0.0
	_posted = 0.0
	_adopt = 0.0
	var upset: bool = RULES[id]["good"]
	if upset:
		upsets += 1
		if upsets == UPSETS:
			GameState.ratioed.emit()
	GameState.skirmish_event.emit(RULES[id]["title"], tr(RULES[id]["text"]))
	AudioBus.play_synth_at("crowd_boo" if upset else "crowd_cheer", global_position + Vector3.UP * TALL, 8.0, 1.0)
	if id == "argue":
		_argue()
	GameState.crowd_ruled.emit(id, upset)
	ruled.emit(id, upset)

## What the rule did ends with it.
func _lift() -> void:
	if rule == "":
		return
	var was := rule
	rule = ""
	state = Is.RESTING
	left = REST
	for n in _light:
		if is_instance_valid(n):
			n.set("gravity_scale", 1.0)
	_light.clear()
	for e: Variant in _touched.keys():
		if is_instance_valid(e):
			if was == "verified":
				(e as EnemyBase).hp.soak /= SOAK # by its share: ENDOFRAME has armour of its own (ToolUse)
			(e as EnemyBase).pace = 1.0
			if (e as EnemyBase).hp.died.is_connected(_fell):
				(e as EnemyBase).hp.died.disconnect(_fell)
		if is_instance_valid(_touched[e]):
			_touched[e].queue_free()
	_touched.clear()
	lifted.emit(was)

func _close() -> void:
	_lift()
	over = true
	remove_from_group("holds_events")

# ---------- the rules ----------

func _robots() -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and (e as EnemyBase).state != EnemyBase.State.DEAD and (e as EnemyBase).hp != null:
			out.append(e)
	return out

func _hold(delta: float) -> void:
	_adopt -= delta
	if _adopt <= 0.0: # some arrive while it holds
		_adopt = 0.25
		match rule:
			"gravity": _lighten()
			"verified", "chain", "slow", "viral": _mark()
	match rule:
		"floor": _burn_feet(delta)
		"doxxed": _post_address(delta)

func _lighten() -> void:
	for n: Node3D in _robots() + GameState.players():
		if not _light.has(n):
			n.set("gravity_scale", LIGHT)
			_light.append(n)

func _mark() -> void:
	for e in _robots():
		if _touched.has(e) or e.hijacked:
			continue
		_touched[e] = null
		match rule:
			"verified":
				e.hp.soak *= SOAK
				_touched[e] = _check(e)
			"chain": e.hp.died.connect(_fell.bind(e))
			"slow": e.pace = SLOW
			"viral": e.pace = VIRAL

## A blue check over its head.
func _check(e: EnemyBase) -> Label3D:
	var l := Label3D.new()
	l.text = "✓"
	l.font_size = 72
	l.pixel_size = 0.0062
	l.outline_size = 26
	l.modulate = Color.WHITE
	l.outline_modulate = Color(0.1, 0.55, 1.0)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	e.add_child(l)
	var top := 1.9
	for cs in e.get_children():
		if cs is CollisionShape3D and (cs as CollisionShape3D).shape != null:
			top = maxf(top, (cs as CollisionShape3D).position.y + (cs as CollisionShape3D).shape.get_debug_mesh().get_aabb().end.y)
	l.position = Vector3.UP * (top + 0.55)
	return l

func _fell(_source: Node, e: EnemyBase) -> void:
	_fuses.append([e.global_position + Vector3.UP * 0.6, 0.18]) # a beat apart, or a chain is one bang

func _burn_fuses(delta: float) -> void:
	for f in _fuses.duplicate():
		f[1] -= delta
		if f[1] <= 0.0:
			_fuses.erase(f)
			_blast(f[0])

func _blast(at: Vector3) -> void:
	var by := GameState.nearest_player(at)
	for e in _robots():
		var d := e.global_position.distance_to(at)
		if d < BLAST and not e.hijacked:
			GameState.apply_secondary_damage(e.hp, BLAST_HURT * (1.0 - 0.5 * d / BLAST), by, at)
	for p: Node3D in GameState.players():
		if (p.global_position + Vector3.UP * 0.9).distance_to(at) < BLAST * 0.6:
			(p.get_node("Damageable") as Damageable).apply_damage(BLAST_BITE, self)
	var fx := EXPLOSION.instantiate() as Node3D
	get_tree().current_scene.add_child(fx)
	fx.global_position = at
	ExplosionFX.detonate(fx, BLAST * 0.5, Color(1.0, 0.6, 0.2))

## The nearest who can be turned, to fight the rest and go off at the end.
func _argue() -> void:
	var p := GameState.nearest_player(global_position)
	if p == null:
		return
	var near := _robots().filter(func(e: EnemyBase) -> bool:
		return not e.boss_class() and not e.hijacked and e.driver == null and not e.is_in_group("hvt"))
	near.sort_custom(func(a: EnemyBase, b: EnemyBase) -> bool:
		return a.global_position.distance_squared_to(p.global_position) < b.global_position.distance_squared_to(p.global_position))
	for e: EnemyBase in near.slice(0, ARGUE):
		e.hijack(left, p, false)

func _burn_feet(delta: float) -> void:
	if float(RULES["floor"]["secs"]) - left < LAVA_WARN:
		return
	_burn -= delta
	if _burn > 0.0:
		return
	_burn = 0.5
	for p: Node3D in GameState.players():
		if on_floor(p):
			(p.get_node("Damageable") as Damageable).apply_damage(LAVA_BITE, self)
			AudioBus.play_synth_at("lava_burn", p.global_position, -4.0, 1.0)

static func on_floor(p: Node3D) -> bool:
	return p.global_position.y < LAVA_UP and p is CharacterBody3D and (p as CharacterBody3D).is_on_floor()

## Damageable's name for who did it.
func _kill_label() -> String:
	return "THE CHAT"

func _post_address(delta: float) -> void:
	_posted -= delta
	if _posted > 0.0:
		return
	_posted = 3.0
	for p: Node3D in GameState.players():
		var idle := _robots().filter(func(e: EnemyBase) -> bool:
			return e.state in [EnemyBase.State.IDLE, EnemyBase.State.PATROL] and not e.hijacked and e.global_position.distance_to(p.global_position) < DOXX_FAR)
		idle.sort_custom(func(a: EnemyBase, b: EnemyBase) -> bool:
			return a.global_position.distance_squared_to(p.global_position) < b.global_position.distance_squared_to(p.global_position))
		for e: EnemyBase in idle.slice(0, DOXX):
			e.hear(p.global_position, p)

# ---------- how it looks ----------

func _process(delta: float) -> void:
	var shown := Is.RESTING if over else state
	var col := Color(0.55, 0.6, 0.7)
	match shown:
		Is.ASKING: col = GOOD if leads() else BAD
		Is.RULING: col = GOOD if RULES[rule]["good"] else BAD
	for h in _heads:
		h.modulate = col.lightened(0.35)
		match shown:
			Is.ASKING: h.text = tr("CHAT DECIDES") + "  %d" % ceili(left)
			Is.RULING: h.text = tr("CHAT HAS SPOKEN") + "  %d" % ceili(left)
			_: h.text = "GROK" if over else tr("@GROK IS THIS TRUE")
	for b in ballots:
		_paint(b, shown, delta)
	_lamp.light_color = col
	_lamp.light_energy = 1.2 if shown == Is.RESTING else 3.0
	var hot := 0.0
	if rule == "floor":
		var gone := float(RULES["floor"]["secs"]) - left
		hot = clampf(gone / LAVA_WARN, 0.0, 1.0) * (0.35 if gone < LAVA_WARN else 1.0)
	var amount: float = _lava.get_shader_parameter("amount")
	amount = move_toward(amount, hot, delta * 2.0)
	_lava.set_shader_parameter("amount", amount)
	_floor.visible = amount > 0.0
	_tell(shown, delta)

func _paint(b: Ballot, shown: Is, delta: float) -> void:
	b.hot = move_toward(b.hot, 0.0, delta * 4.0)
	var own: Color = GOOD if b.side == 0 else BAD
	var id := ""
	if shown == Is.ASKING:
		id = good if b.side == 0 else bad
	elif shown == Is.RULING:
		id = rule
		own = GOOD if RULES[rule]["good"] else BAD
	b.back.albedo_color = own * (0.1 + 0.35 * b.hot * GraphicsSettings.flash_intensity) if id != "" else Color(0.03, 0.035, 0.045)
	var title := tr(RULES[id]["title"]) if id != "" else ""
	var text := tr(RULES[id]["text"]) if id != "" else ""
	if shown == Is.RULING: # one rule over both halves
		title = title if b.side == 0 else text
		text = ""
	if b.title.text != title or b.text.text != text:
		_fit(b.title, title, 84 if shown == Is.ASKING or b.side == 0 else 60, 2 if shown == Is.ASKING else 4)
		_fit(b.text, text, 33, 3)
	b.title.modulate = own.lightened(0.25)
	b.text.modulate = Color(1, 1, 1, 0.85)
	b.bar.visible = shown != Is.RESTING
	b.share.visible = shown == Is.ASKING
	if not b.bar.visible:
		return
	var full := share() if b.side == 0 else 1.0 - share()
	if shown == Is.RULING:
		full = clampf(2.0 * left / float(RULES[rule]["secs"]) - b.side, 0.0, 1.0)
	b.bar.scale.x = maxf(0.002, full)
	((b.bar.get_child(0) as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = own
	b.share.text = "%d%%" % roundi(full * 100.0)
	b.share.modulate = own.lightened(0.25)

## The same on the glass, for who has it behind them.
func _tell(shown: Is, delta: float) -> void:
	clock.tick(delta)
	var all := GameState.players()
	for i in mini(all.size(), clock.faces.size()):
		var f: Dictionary = clock.faces[i]
		f["box"].visible = shown != Is.RESTING
		if shown == Is.ASKING:
			clock.show_face(i, "%d" % ceili(left), GOOD if leads() else BAD, share())
			f["hint"].text = "%s %d%%   :   %s %d%%" % [tr(RULES[good]["title"]), roundi(share() * 100.0),
					tr(RULES[bad]["title"]), roundi((1.0 - share()) * 100.0)]
		elif shown == Is.RULING:
			var c: Color = GOOD if RULES[rule]["good"] else BAD
			clock.show_face(i, "%d" % ceili(left), c, left / float(RULES[rule]["secs"]))
			f["hint"].text = tr(RULES[rule]["title"])
			if rule == "floor" and on_floor(all[i]):
				f["hint"].text = tr("GET OFF THE FLOOR")

## As large as goes in `lines` lines with no word wider than its half.
func _fit(l: Label3D, text: String, most: int, lines: int) -> void:
	var font := ThemeDB.fallback_font
	var px := most
	while px > 18:
		var widest := 0.0
		for word in text.split(" "):
			widest = maxf(widest, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
		if widest < l.width - 8.0 and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, l.width, px).y < font.get_height(px) * (lines + 0.5):
			break
		px -= 3
	l.font_size = px
	l.text = text

func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m

func _slab(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = at
	mi.material_override = mat
	on.add_child(mi)
	return mi

func _write(on: Node3D, at: Vector3, px: int, wide: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = px
	l.pixel_size = 0.01
	l.outline_size = 0
	l.width = wide / l.pixel_size
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.line_spacing = -8.0
	l.position = at
	on.add_child(l)
	return l

func _build() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.09, 0.09, 0.11)
	steel.metallic = 0.7
	steel.roughness = 0.45
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("surf_metal")
	add_child(body)
	for part: Array in [[Vector3(HALF * 2.0 - 0.6, TALL, HALF * 2.0 - 0.6), TALL * 0.5], [Vector3(HALF * 2.0 + 2.6, 0.35, HALF * 2.0 + 2.6), TALL + 0.17], [Vector3(HALF * 2.0 + 0.4, 0.3, HALF * 2.0 + 0.4), -0.1]]:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = part[0]
		cs.shape = bs
		cs.position.y = part[1]
		body.add_child(cs)
		_slab(body, part[0], Vector3.UP * float(part[1]), steel)
	var fan := CylinderMesh.new()
	fan.top_radius = 1.0
	fan.bottom_radius = 0.8
	fan.height = 0.5
	fan.radial_segments = 20
	for i in 4: # it hangs on its own four fans
		var out := Vector3(1, 0, 1).rotated(Vector3.UP, PI * 0.5 * i) * (HALF + 1.9)
		var pod := MeshInstance3D.new()
		pod.mesh = fan
		pod.material_override = steel
		pod.position = out + Vector3.UP * (TALL + 0.1)
		add_child(pod)
		var jet := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.7
		cone.bottom_radius = 0.1
		cone.height = 1.6
		jet.mesh = cone
		var glow := _flat(Color(0.45, 0.75, 1.0, 0.28))
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		jet.material_override = glow
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.position = pod.position + Vector3.DOWN * 1.0
		add_child(jet)
	for i in 4:
		var face := Node3D.new() # leans out over who reads it
		face.position = Vector3(0, 0, HALF).rotated(Vector3.UP, PI * 0.5 * i)
		face.rotation = Vector3(atan2(1.0, TALL), PI * 0.5 * i, 0.0)
		add_child(face)
		_heads.append(_write(face, Vector3(0, TALL - 0.5, 0.16), 68, HALF * 2.0))
		_slab(face, Vector3(HALF * 2.0 + 0.9, 0.92, 0.12), Vector3(0, TALL - 0.5, 0.05), _flat(Color(0.02, 0.02, 0.03)))
		for side in 2:
			_ballot(face, side)
	_lamp = OmniLight3D.new()
	_lamp.omni_range = 24.0
	_lamp.shadow_enabled = false
	_lamp.position = Vector3.DOWN * 0.8
	add_child(_lamp)
	_floor = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = extent
	_floor.mesh = plane
	_lava = ShaderMaterial.new()
	_lava.shader = LAVA
	_lava.set_shader_parameter("amount", 0.0)
	_lava.render_priority = 5 # after the heat haze, whose copy of the screen has no lava in it
	_floor.material_override = _lava
	_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor.visible = false
	add_child(_floor)
	_floor.global_position = Vector3(0, 0.035, 0)
	for i in treats.size(): # for who gets up there
		var p := LevelBuilder.pickup_scene(treats[i]).instantiate() as Node3D
		p.position = Vector3(1.6 * (i - (treats.size() - 1) * 0.5), TALL + 0.45, 0)
		add_child(p)

func _ballot(face: Node3D, side: int) -> void:
	var b := Ballot.new()
	b.side = side
	b.collision_layer = 1 | 4 # enemy too, so a blast finds it as a bullet does
	b.collision_mask = 0
	b.add_to_group("shot_panel") # Damageable: scenery, no hit marker and no OVERLOAD for it
	var wide := HALF - 0.15
	var high := TALL - 1.12
	face.add_child(b)
	b.position = Vector3((-1.0 if side == 0 else 1.0) * (HALF * 0.5), high * 0.5 + 0.08, 0.1)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(wide, high, 0.3)
	cs.shape = bs
	b.add_child(cs)
	b.hp = Damageable.new()
	b.hp.name = "Damageable"
	b.hp.max_health = 1.0e6
	b.add_child(b.hp)
	b.hp.damaged.connect(_voted.bind(b))
	b.back = _flat(Color(0.03, 0.035, 0.045))
	_slab(b, Vector3(wide, high, 0.12), Vector3.ZERO, b.back)
	var top := high * 0.5
	b.title = _write(b, Vector3(0, top - 0.12, 0.1), 80, wide - 0.2)
	b.text = _write(b, Vector3(0, top - 2.2, 0.1), 34, wide - 0.5)
	for l: Label3D in [b.title, b.text]:
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	b.text.line_spacing = -2.0
	b.share = _write(b, Vector3(0, -top + 0.76, 0.1), 58, wide)
	b.bar = Node3D.new()
	b.bar.position = Vector3(-wide * 0.5 + 0.2, -high * 0.5 + 0.28, 0.1)
	b.add_child(b.bar)
	_slab(b.bar, Vector3(wide - 0.4, 0.26, 0.05), Vector3((wide - 0.4) * 0.5, 0, 0), _flat(Color.WHITE))
	ballots.append(b)
