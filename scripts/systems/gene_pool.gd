# @lat: [[level-system#The Gene Pool]]
class_name GenePool
extends RefCounted
## LAST STAND breeds its robots. A wave is a generation: the three kinds that did best against
## the players are the parents of the next one, and "best" is what they took off the players'
## health, or, for one that never landed a hit, how long it lived. Their children are of their
## kind and have their genes, one a step up and, half the time, another a step down. And every
## child has a hide against the class of gun that did most of the killing last time.
## So the player breeds them: who is left standing to shoot at you comes back in numbers, and
## the gun you never change stops working. HordeDirector runs it, GeneShow puts the parents up
## between waves for one of them to be shot out of the pool (tests/horde_probe).

const GENES := ["hull", "legs", "trigger"]
## One step of a gene: health, speed, time between attacks.
const STEP := {"hull": 1.18, "legs": 1.08, "trigger": 0.92}
const LOW := -2
const HIGH := 4
const BULK := 0.06 ## how much bigger a step of hull makes a robot
const BRED := 0.65 ## of a wave's budget goes to the parents' children, the rest is new
const WEIGHTS := [3.0, 2.0, 1.0] ## how the parents share that, best first
const PARENTS := 3
const HIDE_FROM := 0.35 ## of the damage a class has to have done to be bred against
const LIVED_WORTH := 0.2 ## a second alive, in points of a player's health
const LIVED_MOST := 60.0

## What a robot is made of.
class Genome:
	extends RefCounted
	var path := ""
	var cost := 1
	var genes := {"hull": 0, "legs": 0, "trigger": 0}
	var hide := -1 ## a WeaponData.DamageClass, or none
	var age := 0 ## generations its line has come through

	func kind() -> String:
		return path.get_file().get_basename()

	func child(against: int) -> Genome:
		var c := Genome.new()
		c.path = path
		c.cost = cost
		c.genes = genes.duplicate()
		c.age = age + 1
		c.hide = against
		var order := GENES.duplicate()
		order.shuffle()
		c._step(order[0], 1)
		if randf() < 0.5:
			c._step(order[1], -1)
		return c

	func _step(gene: String, by: int) -> void:
		genes[gene] = clampi(int(genes[gene]) + by, LOW, HIGH)

	## Its name in the kill feed and on the death screen: "QUICK BRUTE" once it has bred so far
	## that you would notice.
	func title() -> String:
		var best := ""
		for g: String in GENES:
			if genes[g] >= 2 and (best == "" or genes[g] > genes[best]):
				best = g
		var called := kind().to_upper()
		match best:
			"hull": return TranslationServer.translate("BULKY %s") % called
			"legs": return TranslationServer.translate("QUICK %s") % called
			"trigger": return TranslationServer.translate("HASTY %s") % called
		return called

	## "HULL +2  LEGS -1", or nothing for one as it was built.
	func marks() -> String:
		var out := PackedStringArray()
		for g: String in GENES:
			if genes[g] != 0:
				out.append("%s %+d" % [TranslationServer.translate(g.to_upper()), genes[g]])
		return "  ".join(out)

## What became of one robot.
class Life:
	extends RefCounted
	var genome: Genome
	var hurt := 0.0 ## off the players' health
	var born := 0.0
	var died := -1.0

	func lived() -> float:
		return (died if died >= 0.0 else GameState.game_time()) - born

	func worth() -> float:
		return hurt + minf(lived(), LIVED_MOST) * LIVED_WORTH

var parents: Array[Life] = [] ## of the next generation, best first
var hide := -1 ## the class its children have a hide against
var out := "" ## the kind shot out of the pool: none of the next wave is one
var _lives := {} # robot's instance id -> Life
var _done := {} # damage class (-1: no gun) -> what the players did with it this wave
var _guns := {} # damage class -> {gun's name: the same}
var _hide_gun := ""
var _watched := {} # player's Damageable id -> true

## A robot as it is built, nothing bred yet.
static func plain(entry: Array) -> Genome:
	var g := Genome.new()
	g.path = entry[1]
	g.cost = entry[2]
	return g

## One off the line: no two are quite alike, so there is something to choose between.
static func fresh(entry: Array) -> Genome:
	var g := plain(entry)
	var order := GENES.duplicate()
	order.shuffle()
	g._step(order[0], 1)
	g._step(order[1], -1)
	return g

# ---------- a wave ----------

## Before its _ready, like Elite.apply: a kind writes its own numbers there.
func dress(robot: EnemyBase, g: Genome) -> void:
	robot._health_mult *= pow(STEP["hull"], g.genes["hull"])
	robot._speed_mult *= pow(STEP["legs"], g.genes["legs"])
	robot._cooldown_mult *= pow(STEP["trigger"], g.genes["trigger"])
	robot.hide_class = g.hide
	robot.ready.connect(_awake.bind(robot, g))

func _awake(robot: EnemyBase, g: Genome) -> void:
	robot.call_sign = g.title() # after _ready, which files the robot in the codex by its name
	var grown: float = 1.0 + BULK * g.genes["hull"]
	var model := robot.get_node_or_null("Model") as Node3D
	if model and not is_equal_approx(grown, 1.0):
		model.scale *= grown
		HitShell.grow(robot, grown)
	if g.genes["legs"] >= 2:
		MotionTrail.behind(robot, Color(0.35, 0.9, 1.0, 0.55), 0.16, 0.12 * g.genes["legs"], Vector3(0, 0.35, 0))
	if g.genes["trigger"] >= 2:
		var hot := OmniLight3D.new()
		hot.light_color = Color(1.0, 0.45, 0.12)
		hot.light_energy = 0.8 * g.genes["trigger"]
		hot.omni_range = 3.5
		hot.shadow_enabled = false
		hot.position = Vector3(0, 1.2, 0)
		robot.add_child(hot)
	var life := Life.new()
	life.genome = g
	life.born = GameState.game_time()
	_lives[robot.get_instance_id()] = life
	robot.hp.damaged.connect(_robot_hit.bind(robot))
	robot.hp.died.connect(func(_src: Node) -> void: life.died = GameState.game_time())

## Whose health counts. Asked at every wave: a second player may have come in.
func watch_players() -> void:
	for p in GameState.players():
		var d := p.get_node_or_null("Damageable") as Damageable
		if d and not _watched.has(d.get_instance_id()):
			_watched[d.get_instance_id()] = true
			d.damaged.connect(_player_hit)

func _player_hit(amount: float, source: Node) -> void:
	if is_instance_valid(source) and _lives.has(source.get_instance_id()):
		(_lives[source.get_instance_id()] as Life).hurt += amount

func _robot_hit(amount: float, source: Node, robot: EnemyBase) -> void:
	if not is_instance_valid(source) or not source.is_in_group("player"):
		return
	var w: WeaponData = robot.hp.hit_weapon # still tagged, inside the hit that says so
	var with := w.damage_class if w else -1
	_done[with] = float(_done.get(with, 0.0)) + amount
	if w:
		var guns: Dictionary = _guns.get_or_add(with, {})
		guns[w.display_name] = float(guns.get(w.display_name, 0.0)) + amount

# ---------- between waves ----------

## The wave is over: who breeds, and against what.
func close() -> void:
	var best := {} # one parent of a kind, or three skitters would breed skitters for ever
	for life: Life in _lives.values():
		var kind := life.genome.kind()
		if not best.has(kind) or life.worth() > (best[kind] as Life).worth():
			best[kind] = life
	parents.assign(best.values())
	parents.sort_custom(func(a: Life, b: Life) -> bool: return a.worth() > b.worth())
	parents = parents.slice(0, PARENTS)
	hide = -1
	out = ""
	var all := 0.0
	for c: int in _done:
		all += _done[c]
	for c: int in _done:
		if c >= 0 and _done[c] >= all * HIDE_FROM and (hide < 0 or _done[c] > _done[hide]):
			hide = c
	_hide_gun = ""
	var guns: Dictionary = _guns.get(hide, {})
	for gun: String in guns:
		if _hide_gun == "" or guns[gun] > guns[_hide_gun]:
			_hide_gun = gun
	_lives.clear()
	_done.clear()
	_guns.clear()

## "SHRED (SX-12 Breacher)": the class, and the gun of yours it is about.
func hide_says() -> String:
	var name := String(TranslationServer.translate(DamageMatrix.CLASS_NAMES[hide]))
	return "%s (%s)" % [name, _hide_gun] if _hide_gun != "" else name

## Shot out of the pool: its line ends here, and the next wave does without its kind.
func cull(i: int) -> Life:
	out = parents[i].genome.kind()
	return parents.pop_at(i)

## The next wave, for `budget`, from the parents and from `unlocked` (HordeDirector.POOL rows).
func breed(budget: int, unlocked: Array) -> Array[Genome]:
	var wave: Array[Genome] = []
	var new_ones := unlocked.filter(func(e: Array) -> bool: return String(e[1]).get_file().get_basename() != out)
	var left := budget
	var share := 0.0
	for i in parents.size():
		share += WEIGHTS[i]
	for i in parents.size():
		var g := parents[i].genome
		var n := maxi(1, int(budget * BRED * WEIGHTS[i] / share / g.cost))
		for j in mini(n, left / g.cost):
			wave.append(g.child(hide))
			left -= g.cost
	while left > 0:
		var e: Array = new_ones.pick_random()
		if e[2] > left and not wave.is_empty():
			break
		wave.append(fresh(e))
		left -= e[2]
	wave.shuffle()
	return wave

## How many of `wave` are children of parent `i`.
func children(i: int, wave: Array[Genome]) -> int:
	var p := parents[i].genome
	return wave.filter(func(g: Genome) -> bool: return g.age == p.age + 1 and g.path == p.path).size()
