class_name ArchonMemory
# @lat: [[level-system#What ARCHON Remembers]]
extends Node3D
## ARCHON remembers the levels you beat, and what it remembers is so (def key `memories`).
##
## Five snow globes go round it, a level in each. With every wave it takes one in, and the
## cathedral follows that level's rule until the next: the eye over the Hollow, the cold of
## Frostbreak, the beat of the Neon Arcade, the dark of Lights Out, the gravity GROK's chat
## votes for. In its last phase it takes two. Each is the level's own system, so each cuts
## both ways as it did there: robots burn, freeze, dance and lose you. And a cold front
## that finds ARCHON with its shield down freezes it with its shield down.
##
## While the shield is down the globes can be shot. Break one and ARCHON has forgotten that
## level for good, at the price of the seconds that were not spent on the core.
## tests/archon_memory_probe.

signal took(kinds: Array)     ## what runs from this wave on
signal forgot(kind: String)

const KINDS := {
	"eye": {"level": "THE HOLLOW", "color": Color(0.62, 0.38, 1.0),
		"text": "The eye opens. In its light, stand still."},
	"cold": {"level": "FROSTBREAK", "color": Color(0.55, 0.85, 1.0),
		"text": "The wind freezes what it finds in the open. ARCHON is in the open."},
	"beat": {"level": "NEON ARCADE", "color": Color(1.0, 0.25, 0.75),
		"text": "They fire on the beat. Shoot on it and you hit harder."},
	"dark": {"level": "LIGHTS OUT", "color": Color(1.0, 0.24, 0.12),
		"text": "You see what makes a sound. So do they."},
	"light": {"level": "GROK", "color": Color(0.98, 0.86, 0.45),
		"text": "A quarter of the gravity. Jump."},
}
## What the dark cannot be paired with: a light that looks, and a floor that glows.
const ALONE := {"dark": ["eye", "beat"]}
const TEACH := "SNOW GLOBES: each is a level ARCHON remembers, and its rule. Break one while the shield is down and that rule is gone for good. The one that says NEXT is next."

const ORBIT := 7.4        ## m from the middle of ARCHON
const NEAR := 5.6         ## ... for the ones it has taken in
const HIGH := 3.7
const TURN := 0.17        ## rad/s
const GRAVITY := 0.25     ## of the usual
const SCORE := 150
const SOFTLY := 1.2       ## s for the dark to fall and to lift

var bpm := 96.0           ## of the level's own music
var extent := Vector2(100, 100)
var heading := Vector3(0, 0, -1) ## where the eye opens

var boss: EnemyArchon = null
var globes := {}          ## kind -> SnowGlobe, for as long as it is whole
var running: Array[String] = []
var deck: Array[String] = [] ## the first of them is next

var _systems := {}        ## kind -> the level's system
var _light: Array = []    ## bodies whose gravity is turned down
var _look := 0.0
var _turn := 0.0
var _over := false

func _ready() -> void:
	add_to_group("holds_events") # it has enough to remember
	add_to_group("flood_surge")  # the eye keeps shut while a front is on its way (coming)
	for k: String in KINDS:
		deck.append(k)
	deck.shuffle()
	if deck[0] == "dark": # see where you are first
		deck.push_back(deck.pop_front())
	for i in deck.size():
		var g := SnowGlobe.new()
		g.name = "Globe_" + deck[i]
		g.kind = deck[i]
		g.tint = KINDS[deck[i]]["color"]
		g.slot = float(i) / float(deck.size()) * TAU
		g.visible = false
		add_child(g)
		g.hp.max_health *= float(GameState.difficulty_config().get("health_mult", 1.0))
		g.hp.current_health = g.hp.max_health
		g.hp.died.connect(func(_s: Node) -> void: _forget(g.kind))
		globes[g.kind] = g

func _exit_tree() -> void:
	_weigh()

## The attention head asks (group flood_surge): one thing to run from at a time.
func coming() -> bool:
	return "cold" in running and ColdFront.now != null and ColdFront.now.phase != ColdFront.Phase.CALM

func adopt(b: EnemyArchon) -> void:
	boss = b
	global_position = Vector3(b.global_position.x, 0.0, b.global_position.z)
	b.shield_up.connect(_on_wave)
	b.laid_bare.connect(_on_bare)
	b.hp.died.connect(func(_s: Node) -> void: _end())
	for k: String in globes:
		globes[k].visible = true
		globes[k].arrive()

# ---------- what it takes in ----------

## What the next wave brings, `n` of them at most.
func next(n: int) -> Array[String]:
	var out: Array[String] = []
	for k in deck:
		if out.size() >= n:
			break
		if out.all(func(o: String) -> bool: return not clash(o, k)):
			out.append(k)
	return out

static func clash(a: String, b: String) -> bool:
	return b in ALONE.get(a, []) or a in ALONE.get(b, [])

func at_once(phase: int) -> int:
	return 2 if phase >= 3 else 1

func _on_wave(_n: int) -> void:
	if _over:
		return
	take(next(at_once(boss.boss_phase())))

func take(kinds: Array[String]) -> void:
	for k in running.duplicate():
		if k not in kinds:
			_stop(k)
	var names: Array = []
	var texts: Array = []
	for k in kinds:
		deck.erase(k)
		deck.append(k)
		names.append(tr(KINDS[k]["level"]))
		texts.append(tr(KINDS[k]["text"]))
		if k not in running:
			running.append(k)
			_start(k)
	for k: String in globes:
		globes[k].open = false
		globes[k].label(tr(KINDS[k]["level"]))
	if not kinds.is_empty():
		GameState.skirmish_event.emit(tr("ARCHON REMEMBERS %s") % " + ".join(names), " ".join(texts))
		AudioBus.play_synth_ui("overlord_glitch", -5.0, 0.8)
	took.emit(kinds)

func _on_bare() -> void:
	if _over:
		return
	for k: String in globes:
		globes[k].open = true
	mark_next()
	GameState.teach_once("archon_memory", TEACH)

func mark_next() -> void:
	var coming_up := next(at_once(boss.boss_phase() if boss else 1))
	for k: String in globes:
		globes[k].is_next = k in coming_up
		globes[k].label(tr("NEXT: %s") % tr(KINDS[k]["level"]) if k in coming_up else tr(KINDS[k]["level"]))

func _forget(kind: String) -> void:
	var g: SnowGlobe = globes.get(kind)
	if g == null:
		return
	globes.erase(kind)
	deck.erase(kind)
	g.burst()
	if _over:
		return
	if kind in running:
		_stop(kind)
	GameState.add_score(SCORE)
	GameState.skirmish_event.emit(tr("ARCHON FORGETS %s") % tr(KINDS[kind]["level"]), tr("That rule is gone for good."))
	GameState.memory_broken.emit(KINDS.size() - globes.size())
	forgot.emit(kind)
	mark_next()

## With ARCHON goes all it knew.
func _end() -> void:
	if _over:
		return
	_over = true
	remove_from_group("holds_events")
	for k in running.duplicate():
		_stop(k)
	for k: String in globes.keys():
		await get_tree().create_timer(0.22, false).timeout
		if not is_inside_tree():
			return
		globes[k].hp.invulnerable = false
		globes[k].hp.apply_damage(1.0e6)

# ---------- the rules ----------

func _start(kind: String) -> void:
	var s: Node3D = null
	match kind:
		"eye":
			var a := AttentionHead.new()
			a.heading = heading
			a.first = 7.0
			a.every = 13.0
			s = a
		"cold":
			var c := ColdFront.new()
			c.extent = extent
			c.first = 2.5
			c.every = 25.0
			s = c
		"beat":
			var g := Groove.new()
			g.extent = extent
			g.bpm = bpm
			s = g
		"dark":
			var e := EchoSight.new()
			e.fall = SOFTLY
			s = e
	if s:
		s.name = "Memory_" + kind
		_systems[kind] = s
		get_parent().add_child(s)

func _stop(kind: String) -> void:
	running.erase(kind)
	if kind == "light":
		_weigh()
	var s: Node = _systems.get(kind)
	_systems.erase(kind)
	if s != null and is_instance_valid(s):
		s.call("dismiss")

## What was light is as heavy as it ever was.
func _weigh() -> void:
	for b in _light:
		if is_instance_valid(b):
			b.set("gravity_scale", 1.0)
	_light.clear()

func _lighten() -> void:
	for b: Node in GameState.players() + get_tree().get_nodes_in_group("enemy"):
		if b not in _light and "gravity_scale" in b:
			b.set("gravity_scale", GRAVITY)
			_light.append(b)

# ---------- the ring ----------

func _physics_process(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = 0.25
		if boss == null and not _over:
			for n in get_tree().get_nodes_in_group("enemy"):
				if n is EnemyArchon:
					adopt(n)
					break
		if "light" in running:
			_lighten()
	if boss == null:
		return
	_turn += TURN * delta
	for c in get_children():
		if c is SnowGlobe:
			_place(c, delta)

func _place(g: SnowGlobe, delta: float) -> void:
	var on := g.kind in running
	g.near = move_toward(g.near, 1.0 if on else 0.0, delta * 1.2)
	var a := g.slot + _turn
	var r := lerpf(ORBIT, NEAR, smoothstep(0.0, 1.0, g.near))
	g.position = Vector3(cos(a) * r, HIGH + sin(_turn * 5.0 + g.slot * 3.0) * 0.22, sin(a) * r)
	g.taken = on
	g.feed(boss.brain_at() if is_instance_valid(boss) and on else Vector3.INF)
