# @lat: [[weapons#Cascade]]
class_name Cascade
extends RefCounted
## The CX-4 CASCADE's chain detonation, the early answer to a horde. A cascade
## round PRIMES the robot it hits (a CascadeCharge child that listens to the
## robot's Damageable.died). If the robot dies to anything inside PRIME_TIME, it
## detonates a beat later: every live hostile within the radius is primed one
## generation deeper and takes the blast. A robot that blast kills detonates in
## turn, so one kill in a packed pack pops the pack. Each generation hits DECAY
## times softer, and MAX_GEN caps the depth, so a long line of robots does not
## all go off one shot.
##
## The gun's alt-fire (trip) sets off every live charge without waiting for a
## death: the robot is inside its own blast, so it takes it and is primed one
## generation deeper like its neighbours.
##
## The blast goes through GameState.apply_secondary_damage (score, leech and
## OVERLOAD like any hit, not counted as a fresh hit) and only ever reaches the
## "enemy" group, so it can't hurt the player directly. It also sets off any
## explosive prop in range (a barrel's own blast can hurt the player, as always). Bosses (BOSS_HP) are never primed:
## their deaths are set pieces. When a chain of two or more pops settles,
## GameState.note_cascade reports its length. Covered by tests/cascade_probe.
##
## Robots are duck-typed, never named as EnemyBase, for the same load-order reason
## as WeaponMods: weapon.gd loads this class.

const PRIME_TIME := 2.5 ## seconds a hit keeps the robot primed
const POP_DELAY := 0.12 ## death -> detonation, so a chain reads as pop-pop-pop
const DECAY := 0.8      ## each generation's blast is this much of the last one's
const MAX_GEN := 6
const SETTLE := 0.6     ## seconds after the last pop before the chain is reported
const BOSS_HP := 500.0  ## same tell as EnemyBase.HIJACK_BOSS_HP
const COLOR := Color(0.55, 0.95, 1.0)
const PROP_MULT := 10.0 ## an explosive prop in range always goes off
const FUSE_RADIUS := 0.55 ## metres: the hex fuse ring round a primed robot
const FUSE_BLINK := Vector2(0.5, 0.08) ## blink period fresh, and about to expire
const LINK_TIME := 0.22 ## seconds a chain link arc holds before it is gone
const LINK_SEGS := 6

## One chain reaction: how many robots have popped and when the last one did.
class Chain extends RefCounted:
	var pops := 0
	var serial := 0
	var robots := {} ## instance ids: one that is set off and then dies goes off twice
	var origin := Vector3.ZERO

static func _hp(n: Node) -> Damageable:
	return n.get_node_or_null("Damageable") as Damageable

static func _hostile(n) -> bool:
	if not is_instance_valid(n) or not (n is Node3D) or not (n as Node).is_in_group("enemy") \
			or not (n as Node).has_method("hijack") or n.get("hijacked"):
		return false
	var d := _hp(n)
	return d != null and d.is_alive()

static func is_primed(robot: Node) -> bool:
	if not is_instance_valid(robot):
		return false
	var c := robot.get_node_or_null("CascadeCharge") as CascadeCharge
	return c != null and c.live()

## Prime `robot` so its death detonates for `damage` over `radius`. A fresh hit
## re-arms the clock and keeps the stronger of the two charges.
static func prime(robot: Node, damage: float, radius: float, source: Node, gen: int = 0, chain: Chain = null) -> void:
	if gen > MAX_GEN or damage <= 0.0 or not _hostile(robot):
		return
	var d := _hp(robot)
	if d.max_health >= BOSS_HP:
		return
	var c := robot.get_node_or_null("CascadeCharge") as CascadeCharge
	if c == null:
		c = CascadeCharge.new()
		c.name = "CascadeCharge"
		robot.add_child(c)
		d.died.connect(c._on_died)
	if not c.live() or damage >= c.damage:
		c.damage = damage
		c.radius = radius
		c.gen = gen
		c.chain = chain if chain != null else Chain.new()
	c.source = source
	c.left = PRIME_TIME
	c.mark()

## Every live charge in the scene: what a trip would set off, and what the HUD's
## alt-fire tag counts (Weapon.alt_live).
static func charges(tree: SceneTree) -> Array[CascadeCharge]:
	var out: Array[CascadeCharge] = []
	if tree == null:
		return out
	for e in tree.get_nodes_in_group("enemy"):
		if not _hostile(e):
			continue
		var c := (e as Node).get_node_or_null("CascadeCharge") as CascadeCharge
		if c != null and c.live():
			out.append(c)
	return out

## Set off every live charge in the scene now, POP_DELAY apart so they read as
## pop-pop-pop, as one chain: together they are one chain reaction (#545).
## Returns how many went off.
static func trip(tree: SceneTree) -> int:
	var n := 0
	var chain := Chain.new()
	for c in charges(tree):
		c.chain = chain
		if c.pop(POP_DELAY * (n + 1)):
			n += 1
	return n

## The blast at `pos`: prime everything in range one generation deeper, then hit it.
static func _detonate(tree: SceneTree, pos: Vector3, damage: float, radius: float, source: Node, gen: int, chain: Chain, robot: int) -> void:
	chain.robots[robot] = true
	chain.pops = chain.robots.size()
	chain.serial += 1
	if chain.serial == 1:
		chain.origin = pos
	_blast_fx(tree, pos, radius, gen)
	var src = source if is_instance_valid(source) else null
	var victims: Array = []
	for e in tree.get_nodes_in_group("enemy"):
		if _hostile(e) and (e as Node3D).global_position.distance_to(pos) <= radius:
			victims.append(e)
	for e in victims:
		prime(e, damage * DECAY, radius, src, gen + 1, chain)
		_link_fx(tree, pos, (e as Node3D).global_position)
	for e in victims:
		if is_instance_valid(e):
			GameState.apply_secondary_damage(_hp(e), damage, src, pos)
	# Explosive props in range go off too (Destructible.explode: barrels, gas
	# canisters, cars), and their blasts kill and so pop more primed robots.
	# Plain props (crates, fences) are left standing.
	for p in tree.get_nodes_in_group("destructible"):
		if is_instance_valid(p) and p.get("explode") and (p as Node3D).global_position.distance_to(pos) <= radius:
			GameState.apply_secondary_damage(_hp(p), damage * PROP_MULT, src, pos)
	var mine := chain.serial
	tree.create_timer(SETTLE, false).timeout.connect(func() -> void:
			if chain.serial == mine and chain.pops >= 2:
				GameState.note_cascade(chain.pops, chain.origin))

## A cyan shock shell that swells to the blast radius and fades, a flash, and a
## crack pitched up each generation so a long chain climbs.
static func _blast_fx(tree: SceneTree, pos: Vector3, radius: float, gen: int) -> void:
	AudioBus.play_synth_at("explosion", pos, -4.0 - gen, 1.35 + 0.12 * gen)
	var scene := tree.current_scene
	if scene == null:
		return
	var root := Node3D.new()
	scene.add_child(root)
	root.global_position = pos + Vector3.UP * 1.0
	var shell := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 20
	sm.rings = 10
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(COLOR, 0.55)
	sm.material = m
	shell.mesh = sm
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.scale = Vector3.ONE * 0.3
	root.add_child(shell)
	var light := OmniLight3D.new()
	light.light_color = COLOR
	light.light_energy = 6.0
	light.omni_range = radius * 1.6
	root.add_child(light)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(shell, "scale", Vector3.ONE * radius, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.32)
	tw.tween_property(light, "light_energy", 0.0, 0.3)
	tw.chain().tween_callback(root.queue_free)

## A jagged cyan arc from a detonation to a robot it primes, so a chain reads as
## a chain: the spark visibly jumps from the wreck to the next robot in line.
## Drawn as an ArcBolt (glowing segments, not a one-pixel line), bowed upward
## and fading over LINK_TIME.
static func _link_fx(tree: SceneTree, a: Vector3, b: Vector3) -> void:
	var scene := tree.current_scene
	if scene == null:
		return
	var from := a + Vector3.UP * 1.0
	var to := b + Vector3.UP * 1.0
	var dist := from.distance_to(to)
	if dist < 0.2:
		return
	var bolt := ArcBolt.make(LINK_SEGS, 0.035, COLOR)
	bolt.set_meta("sig_fx", "cascade_link")
	scene.add_child(bolt)
	bolt.global_position = from
	bolt.zap(from, to, 0.35 * minf(dist * 0.15, 1.0))
	var tw := bolt.create_tween()
	tw.tween_method(bolt.set_alpha, 1.0, 0.0, LINK_TIME)
	tw.tween_callback(bolt.queue_free)

## The prime itself: lives on the robot, glows while live, detonates on death.
class CascadeCharge extends Node3D:
	var damage := 0.0
	var radius := 0.0
	var gen := 0
	var source: Node = null
	var chain: Cascade.Chain = null
	## Game seconds of prime left, counted down in _process: bullet-time slows
	## it and a pause stops it. It was wall-clock milliseconds, so 3 s of the
	## pause menu, or the ADRENALINE surge's slow-mo, spent a prime the player
	## had not had the game time to use (#372).
	var left := 0.0
	var _glow: OmniLight3D
	## A hexagonal ring round the chassis that spins and blinks faster as the
	## prime runs out: the player reads which robots are primed, and for how long.
	var fuse: MeshInstance3D = null
	var _fuse_mat: StandardMaterial3D
	var _blink := 0.0

	func live() -> bool:
		return left > 0.0

	## A cyan pilot light on the chassis: the player can see which robots are primed.
	func mark() -> void:
		if _glow == null:
			_glow = OmniLight3D.new()
			_glow.light_color = Cascade.COLOR
			_glow.omni_range = 2.2
			_glow.position = Vector3.UP * 1.1
			add_child(_glow)
		_glow.light_energy = 2.2
		_glow.visible = true
		if fuse == null:
			var tm := TorusMesh.new()
			tm.inner_radius = Cascade.FUSE_RADIUS - 0.035
			tm.outer_radius = Cascade.FUSE_RADIUS
			tm.rings = 6 # six segments round: a hexagon
			tm.ring_segments = 4
			_fuse_mat = StandardMaterial3D.new()
			_fuse_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_fuse_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_fuse_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			_fuse_mat.albedo_color = Color(Cascade.COLOR, 0.9)
			_fuse_mat.emission_enabled = true
			_fuse_mat.emission = Cascade.COLOR
			_fuse_mat.emission_energy_multiplier = 5.0
			tm.material = _fuse_mat
			fuse = MeshInstance3D.new()
			fuse.name = "Fuse"
			fuse.mesh = tm
			fuse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fuse.position = Vector3.UP * 1.1
			add_child(fuse)
		fuse.visible = true
		_blink = 0.0

	## Seconds per blink right now: FUSE_BLINK.x fresh, toward FUSE_BLINK.y at expiry.
	func fuse_period() -> float:
		return lerpf(Cascade.FUSE_BLINK.y, Cascade.FUSE_BLINK.x, clampf(left / Cascade.PRIME_TIME, 0.0, 1.0))

	func _process(delta: float) -> void:
		left = maxf(0.0, left - delta)
		if _glow and _glow.visible and not live():
			_glow.visible = false
		if fuse == null or not fuse.visible:
			return
		if not live():
			fuse.visible = false
			return
		var period := fuse_period()
		_blink = fmod(_blink + delta / period, 1.0)
		fuse.rotate_y(delta * TAU / (period * 4.0))
		var on := 1.0 if _blink < 0.55 else 0.25
		_fuse_mat.albedo_color.a = 0.9 * on
		_fuse_mat.emission_energy_multiplier = 5.0 * on

	func _on_died(_src: Node) -> void:
		pop(Cascade.POP_DELAY)

	## Spend the charge: detonate where the robot is now, `delay` seconds on.
	## Returns whether there was a live charge to spend.
	func pop(delay: float) -> bool:
		if not live() or chain == null:
			return false
		left = 0.0 # one detonation per charge
		if _glow:
			_glow.visible = false
		if fuse:
			fuse.visible = false
		var tree := get_tree()
		if tree == null:
			return false
		var pos := (get_parent() as Node3D).global_position
		var robot := get_parent().get_instance_id()
		var dmg := damage
		var r := radius
		var src := source
		var g := gen
		var ch := chain
		tree.create_timer(delay, false).timeout.connect(func() -> void:
				Cascade._detonate(tree, pos, dmg, r, src, g, ch, robot))
		return true
