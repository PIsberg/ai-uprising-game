# @lat: [[levels-acts-1-3#The Paper Round]]
class_name PaperRound
extends Node3D
## Maple Grove (levels suburb and suburb_boss, def key `paper_round`). Its houses are smart homes,
## and they are the cloud's: what stands in front of one is reported, and what stands on its lawn is
## watered with the current on. But a doorbell reads what it is shown. Yellow boxes in the street
## hold the Maple Grove Herald: a rolled paper goes in the hand like a grenade, and thrown onto a
## porch it makes the house change sides. It puts a parcel out for you, and its lawn hurts robots.
## The cloud wants its houses back and sends a robot to a door to reset it; shoot that one. When
## two thirds of the street are yours the homeowners' association votes, and the rest go with it.
## tests/paper_round_probe.

const PAPER := preload("res://scenes/weapons/newspaper.tscn")
const PARCELS := [preload("res://scenes/pickups/health_pack.tscn"), preload("res://scenes/pickups/ammo_box.tscn")]
const NAME := "NEWS" ## of the kind in the player's grenade rack
const CARRIES := 5
const ENOUGH := 0.66
const PARTY := 9.0 ## s every lawn in the street runs when it is won
const VACUUMS := 3
const VACUUM_FOR := 45.0
const RESET_FIRST := 25.0
const RESET_EVERY := 20.0
const RESET_FROM := 50.0 ## m the cloud's technician comes from at most
const RESET_TIME := 5.0
const DOES_RESETS := ["android", "gunner", "hunter", "brute", "mech"]
const SCORE := 75
const ARM := 26.0 ## m a paper finds its door from, with the crosshair on it
const ARM_WIDE := deg_to_rad(5.0) ## ... to each side of the door's middle, and below the mat
const ARM_HIGH := deg_to_rad(14.0) ## ... and over the door, where who knows how papers fall aims

static var now: PaperRound

var houses: Array = [] ## [{"at": front wall's foot, "to": the way to the street, "wide"}], set by the builder
var stands_at: Array = [] ## Vector3s
var homes: Array[SmartHome] = []
var stands: Array[PaperStand] = []
var won := false
var tech: EnemyBase ## the robot on its way to a door
var tech_home: SmartHome
var tech_t := 0.0 ## s it has been at it
var _tag: Label3D
var _reset_in := RESET_FIRST
var _parcel := 0
var _given := {} # player -> index of the kind in their rack
var _held := {} # player -> the kind they had before

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	_call_off()
	if now == self:
		now = null

func _ready() -> void:
	LevelBuilder.enemy_scene("vacuum") # they come in the middle of a fight: read it now
	for i in houses.size():
		var h: Dictionary = houses[i]
		var home := SmartHome.new()
		home.name = "Home%d" % i
		home.number = 11 + i * 2 + int(i % 2 == 0)
		home.wide = h["wide"]
		home.position = h["at"]
		var to: Vector3 = h["to"]
		home.rotation.y = atan2(to.x, to.z)
		add_child(home)
		homes.append(home)
	for at: Vector3 in stands_at:
		var s := PaperStand.new()
		s.position = at
		s.street = self
		add_child(s)
		stands.append(s)
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.font_size = 64
	_tag.pixel_size = 0.005
	_tag.outline_size = 16
	_tag.no_depth_test = true
	_tag.modulate = Color(1.0, 0.6, 0.3)
	_tag.visible = false
	add_child(_tag)

func yours() -> int:
	return homes.filter(func(h: SmartHome) -> bool: return h.of == SmartHome.Of.YOU).size()

func enough() -> int:
	return ceili(homes.size() * ENOUGH)

func porch_at(at: Vector3) -> SmartHome:
	for h in homes:
		if h.of == SmartHome.Of.CLOUD and h.has_porch(at):
			return h
	return null

## The house that wants a paper and whose door lies along `look` from `eye`, or null. A paper falls
## short of a door the crosshair is on from 14 m already, and the ring is seen from everywhere:
## Newspaper.throw_grenade asks this and throws as high as it takes.
func door_in_line(eye: Vector3, look: Vector3) -> SmartHome:
	var best := ARM_WIDE
	var found: SmartHome
	var up := atan2(look.y, Vector2(look.x, look.z).length())
	for h in homes:
		var door := h.to_global(SmartHome.DOOR) - eye
		var mat := h.to_global(SmartHome.MAT) - eye
		var flat := Vector2(door.x, door.z)
		if h.of != SmartHome.Of.CLOUD or flat.length() > ARM:
			continue
		var wide := absf(flat.angle_to(Vector2(look.x, look.z)))
		if wide < best and up < atan2(door.y, flat.length()) + ARM_HIGH \
				and up > atan2(mat.y, Vector2(mat.x, mat.z).length()) - ARM_WIDE:
			best = wide
			found = h
	return found

## A doorbell has told on somebody who has no paper to answer it with.
func told_on(who: Node) -> void:
	if "grenade_kinds" in who and papers(who) <= 0:
		GameState.teach_once("paper_find", "That doorbell told the robots where you are. Take a newspaper from a yellow box, throw it at the door, and the house is on your side.")

func _physics_process(delta: float) -> void:
	var players := GameState.living_players()
	var robots := get_tree().get_nodes_in_group("enemy").filter(func(e: Node) -> bool:
		return e is EnemyBase and EnemyBase.side_of(e) == 0 and (e as EnemyBase).state != EnemyBase.State.DEAD)
	var in_hand := false
	for p in GameState.players():
		in_hand = _has_paper_out(p) or in_hand
	for h in homes:
		h.tick(delta, players, robots)
		h.aim_here(in_hand)
	_send_someone(delta, robots)

# ---------- papers ----------

## The kind goes at the end of the rack, once.
func _rack(p: Node) -> int:
	if not _given.has(p):
		var kinds: Array = p.grenade_kinds
		var i := kinds.find_custom(func(k: Dictionary) -> bool: return k["name"] == NAME)
		if i < 0:
			i = kinds.size()
			kinds.append({"type": i, "scene": PAPER, "name": NAME, "color": Color(1.0, 0.93, 0.7), "max": CARRIES,
				"title": "MAPLE GROVE HERALD", "empty": "OUT OF PAPERS"})
		while p.grenade_counts.size() <= i: # a checkpoint's counts may be shorter
			p.grenade_counts.append(0)
		_given[p] = i
		p.threw.connect(_threw)
	return _given[p]

func papers(p: Node) -> int:
	return p.grenade_counts[_rack(p)]

func _has_paper_out(p: Node) -> bool:
	return _given.has(p) and p.grenade_type == _given[p] and p.grenade_counts[_given[p]] > 0

func hand_out(p: Node) -> bool:
	var i := _rack(p)
	if p.grenade_counts[i] >= CARRIES:
		return false
	p.add_grenade(CARRIES, i)
	if p.grenade_type != i:
		_held[p] = p.grenade_type
		p.grenade_type = i
		p._sync_grenades()
	p.notify_pickup(tr("MAPLE GROVE HERALD"))
	GameState.teach_once("paper_round", "Smart homes read whatever lands on their porch. Throw a paper [G] at a front door and the house is on your side.")
	return true

## The last one is thrown: back to what was in the hand before.
func _threw(p: Node, scene: PackedScene, _at: Vector3, _v: Vector3) -> void:
	if scene == PAPER and p.grenade_counts[_given[p]] <= 0 and _held.has(p):
		p.grenade_type = _held[p]
		_held.erase(p)
		p._sync_grenades.call_deferred()

func delivered(home: SmartHome, paper: Newspaper, who: Node) -> void:
	home.take()
	GameState.add_score(SCORE)
	GameState.home_won.emit(yours())
	var parcel := (PARCELS[_parcel % PARCELS.size()] as PackedScene).instantiate() as Node3D
	_parcel += 1
	get_parent().add_child(parcel)
	parcel.global_position = home.to_global(Vector3(-1.3, 0.0, 2.3))
	if is_instance_valid(who) and who.has_method("notify_pickup"):
		who.notify_pickup("%s\n%s" % [tr("NO. %d READS: %s") % [home.number, tr(paper.headline)],
				tr("YOUR HOUSES: %d OF %d") % [yours(), homes.size()]])
	if yours() >= enough():
		_win(who)

# ---------- the cloud wants them back ----------

func _send_someone(delta: float, robots: Array) -> void:
	if won:
		return
	if tech != null:
		if not is_instance_valid(tech) or tech.state == EnemyBase.State.DEAD or tech.driver != self or tech_home.of != SmartHome.Of.YOU:
			_call_off()
		else:
			_tag.visible = true
			_tag.global_position = tech.global_position + Vector3.UP * 2.9
			_tag.text = tr("RESETTING NO. %d") % tech_home.number + ("  %d%%" % int(100.0 * tech_t / RESET_TIME) if tech_t > 0.0 else "")
		return
	if yours() == 0:
		return
	_reset_in -= delta
	if _reset_in > 0.0:
		return
	_reset_in = 2.0 # look again soon if there is nobody
	var best := RESET_FROM
	for e: EnemyBase in robots:
		if e.codex_key() not in DOES_RESETS or e.base_owns_tick() or e.ice != null or e.is_in_group("hvt") or e.boss_class():
			continue
		if e.target != null and e.global_position.distance_to(e.target.global_position) < 14.0:
			continue # it has its hands full
		for h in homes:
			var d := h.global_position.distance_to(e.global_position)
			if h.of == SmartHome.Of.YOU and d < best:
				best = d
				tech = e
				tech_home = h
	if tech == null:
		return
	tech_t = 0.0
	tech.driver = self
	tech.hp.damaged.connect(_tech_hit)
	AudioBus.play_synth_at("home_update", tech.global_position, -2.0)
	GameState.teach_once("home_reset", "The cloud has sent a robot to reset one of your houses. Hit it before it is done.")

## EnemyBase.driver: to the door, and five seconds with its hand on the button.
func drive(e: EnemyBase, delta: float) -> void:
	var goal := tech_home.to_global(Vector3(0.9, 0, 1.3))
	var to := goal - e.global_position
	to.y = 0.0
	if to.length() > 1.1 and tech_t <= 0.0:
		e._move_toward(goal, delta)
	else:
		e.velocity.x = 0.0
		e.velocity.z = 0.0
		e._face_dir(tech_home.global_position - e.global_position, delta)
		if int(tech_t) != int(tech_t + delta):
			AudioBus.play_synth_at("home_update", e.global_position, -4.0, 1.0 + 0.1 * tech_t)
		tech_t += delta
	e._apply_gravity(delta)
	e.move_and_slide()
	e._update_hit_react(delta)
	if tech_t >= RESET_TIME:
		tech_home.lose()
		_call_off()

## Somebody shot it: it has other things to think about now. The lawn alone does not stop it.
func _tech_hit(_amount: float, source: Node) -> void:
	if is_instance_valid(source) and source.is_in_group("player"):
		_call_off()

func _call_off() -> void:
	if is_instance_valid(tech):
		if tech.driver == self:
			tech.driver = null
		if tech.hp and tech.hp.damaged.is_connected(_tech_hit):
			tech.hp.damaged.disconnect(_tech_hit)
	tech = null
	tech_home = null
	tech_t = 0.0
	_reset_in = RESET_EVERY
	if is_instance_valid(_tag):
		_tag.visible = false

# ---------- the street is yours ----------

func _win(who: Node) -> void:
	won = true
	_call_off()
	GameState.skirmish_event.emit("THE HOMEOWNERS' ASSOCIATION HAS VOTED", "Robots are in breach of section 4: no parking on the lawns.")
	GameState.street_won.emit()
	AudioBus.play_synth_ui("hoa_vote", 0.0)
	for i in homes.size():
		get_tree().create_timer(0.2 + 0.22 * i, false).timeout.connect(_follows.bind(i))
	for i in mini(VACUUMS, homes.size()):
		_send_vacuum(homes[i * homes.size() / VACUUMS], who)

func _follows(i: int) -> void:
	homes[i].take()
	homes[i].run(PARTY - 0.22 * i)

## Every house has one, and they have been waiting for this.
func _send_vacuum(from: SmartHome, who: Node) -> void:
	var v := LevelBuilder.enemy_scene("vacuum").instantiate() as EnemyBase
	v.position = from.to_global(Vector3(0, 0.3, 2.6))
	get_parent().add_child.call_deferred(v)
	await v.ready
	await get_tree().physics_frame
	if is_instance_valid(v):
		v.hijack(VACUUM_FOR, who if is_instance_valid(who) else null, false)

## A yellow box in the street with the paper in it.
class PaperStand:
	extends Area3D
	const RESTOCK := 7.0
	var street: PaperRound
	var full := true
	var _t := 0.0
	var _stack: Node3D
	var _lamp: StandardMaterial3D

	func _ready() -> void:
		add_to_group("paper_stand")
		collision_layer = 0
		collision_mask = 2
		var cs := CollisionShape3D.new()
		var cap := CylinderShape3D.new()
		cap.radius = 1.5
		cap.height = 2.4
		cs.shape = cap
		cs.position.y = 1.2
		add_child(cs)
		var solid := StaticBody3D.new()
		solid.collision_layer = 1
		solid.collision_mask = 0
		solid.add_to_group("nav_solid") # robots walk round it (LevelBuilder)
		var bs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(0.6, 1.15, 0.55)
		bs.shape = b
		bs.position.y = 0.575
		solid.add_child(bs)
		add_child(solid)
		var yellow := StandardMaterial3D.new()
		yellow.albedo_color = Color(0.95, 0.72, 0.08)
		yellow.roughness = 0.45
		_part(Vector3(0.6, 0.85, 0.55), Vector3(0, 0.62, 0), yellow)
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.08, 0.08, 0.1)
		_part(Vector3(0.5, 0.2, 0.45), Vector3(0, 0.1, 0), dark)
		_part(Vector3(0.44, 0.4, 0.02), Vector3(0, 0.78, 0.275), dark)
		_lamp = StandardMaterial3D.new()
		_lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_lamp.albedo_color = Color(1.0, 0.93, 0.7)
		_part(Vector3(0.62, 0.05, 0.57), Vector3(0, 1.07, 0), _lamp)
		_stack = Node3D.new()
		_stack.position = Vector3(0, 1.1, 0)
		add_child(_stack)
		var paper := StandardMaterial3D.new()
		paper.albedo_color = Color(0.86, 0.83, 0.74)
		for i in 4:
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.065
			cm.bottom_radius = 0.065
			cm.height = 0.42
			cm.radial_segments = 10
			cm.material = paper
			mi.mesh = cm
			mi.rotation.z = PI * 0.5
			mi.position = Vector3(0, 0.06 + 0.115 * (i / 3), (i % 3 - 1) * 0.14 if i < 3 else 0.0)
			_stack.add_child(mi)
		for side: float in [0.0, PI]:
			var l := Label3D.new()
			l.text = "HERALD"
			l.font_size = 64
			l.pixel_size = 0.002
			l.outline_size = 0
			l.modulate = Color(0.1, 0.08, 0.05)
			l.rotation.y = side
			l.position = Vector3(0, 0.36, 0.28 if side == 0.0 else -0.28)
			add_child(l)

	func _part(size: Vector3, at: Vector3, mat: Material) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = mat
		mi.mesh = bm
		mi.position = at
		add_child(mi)

	func _physics_process(delta: float) -> void:
		if not full:
			_t -= delta
			if _t > 0.0:
				return
			full = true
			_stack.show()
			_lamp.albedo_color = Color(1.0, 0.93, 0.7)
		for b in get_overlapping_bodies():
			if b.is_in_group("player") and "grenade_kinds" in b and street.hand_out(b):
				full = false
				_t = RESTOCK
				_stack.hide()
				_lamp.albedo_color = Color(0.25, 0.22, 0.15)
				AudioBus.play_synth_at("paper_take", global_position + Vector3.UP, 0.0)
				return
