extends Node3D
## Probe: Watermark, the basin whose model edits what the player sees, over water it cannot edit.
## mirror: every mesh of a robot is drawn once more in the water, and goes with it · cuts: a robot
## that is cut out is on no layer and no radar, shoots all the same and comes back · called_off: a
## hit while the selection stands · blink: a hit shows it for a moment · kill: found in the water,
## it pays · limits: how many at a time, and who is never cut out · fakes: a generated robot has no
## image, does no harm, bursts on one hit and costs a real one · wash: a grenade in the water, and
## not one on a deck or a robot that bursts · splash: a shark that falls back in washes too, a limb
## that comes off as loud does not · tide: the mirror rises with the flood · level: the
## real basin, and from how much of it a robot over it can be found in the water. That the image is
## where a mirror would put it takes a window: tests/watermark_shot -- only=agree.
##   godot --headless --path . --audio-driver Dummy res://tests/watermark_probe.tscn [-- only=cuts,fakes]

const PLAYER := preload("res://scenes/player/player.tscn")
const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []
var player: CharacterBody3D
var php: Damageable
var w: Watermark
var bed: LavaHazard

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	add_to_group("holds_events") # no rogue robot, no strike from orbit in the middle of a part
	seed(4)
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_box(Vector3(0, 0.8, 20), Vector3(12, 1.6, 12)) # the player's deck, 1.6 m over the water
	for part: String in ["mirror", "cuts", "called_off", "blink", "kill", "limits", "fakes", "wash", "splash", "tide"]:
		if _only.is_empty() or _only.has(part):
			print("[%s]" % part)
			await call("_" + part)
	if _only.is_empty() or _only.has("level"):
		print("[level]")
		await _level()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _mirror() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(0, 3.0, 8))
	var s := await _robot("shark", Vector3(8, 0.0, 8))
	await _for(0.6)
	var meshes := e.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return (m as MeshInstance3D).mesh != null)
	var im: WaterMirror.Twin = w.mirror.images.get(e.get_instance_id())
	_check(im != null and im.rids.size() == meshes.size() and meshes.size() > 3, "each mesh of a robot is in the water too", "(%d)" % meshes.size())
	_check(w.mirror.has(s), "a shark's as well, for when it leaps")
	_check(absf(w.mirror.level - 0.1) < 0.001, "the mirror lies on the water", "(%.2f m)" % w.mirror.level)
	_check(e.find_children("*", "MeshInstance3D", true, false).size() == meshes.size(), "and no node was added to the robot")
	e.free()
	await _ticks(2)
	_check(w.mirror.images.size() == 1, "its image goes with it")
	await _stop([s])

func _cuts() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(0, 3.0, 8))
	var drawn := _layers(e)
	var things := e.find_children("*", "VisualInstance3D", true, false)
	var seen := func() -> float: # the share that is drawn; a muzzle flash of before is no more
		var still := things.filter(func(v) -> bool: return is_instance_valid(v))
		return float(still.filter(func(v) -> bool: return v.layers != 0).size()) / maxf(still.size(), 1.0)
	w.cut_out(e)
	await _for(1.0)
	_check(not w.hides(e) and seen.call() == 1.0, "for 1.4 s it stands in a selection and can be seen")
	await _for(0.6)
	_check(w.hides(e) and seen.call() == 0.0 and drawn > 3, "then nothing of it is drawn", "(%d things before)" % drawn)
	_check(is_equal_approx((w.mirror.images[e.get_instance_id()] as WaterMirror.Twin).truth, 1.0), "and the water shows it the brighter")
	var smoke := MeshInstance3D.new()
	smoke.mesh = BoxMesh.new()
	e.add_child(smoke)
	await _for(0.4)
	_check(smoke.layers == 0, "nor what it puts on after that")
	var hurt := [0]
	php.damaged.connect(func(_a: float, who: Node) -> void: hurt[0] += int(who == e))
	await _until(func() -> bool: return hurt[0] > 0, 9.0)
	_check(hurt[0] > 0, "it shoots at the player all the same")
	_check(w.rows().size() == 1 and w.rows()[0]["name"] != "", "and the panel has a row for it", "(%s)" % (w.rows()[0]["name"] if w.rows().size() else ""))
	w.gone[0].left = 0.1
	await _for(0.4)
	_check(not w.hides(e) and seen.call() == 1.0 and smoke.layers == 1, "after its time it is back, all of it")
	_check(not w.can_cut(e), "and is left alone for a while")
	w.cut_out(e)
	await _for(1.6)
	var hidden := w.hides(e)
	w.free()
	_check(hidden and seen.call() == 1.0, "a model that goes leaves nobody hidden")
	w = null
	await _stop([e])

func _called_off() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(0, 3.0, 8))
	e.hp.max_health = 500.0
	e.hp.current_health = 500.0
	var off := [0]
	w.called_off.connect(func(_r: Node3D) -> void: off[0] += 1)
	w.cut_out(e)
	await _for(0.9)
	e.hp.apply_damage(5.0, player)
	await _for(1.2)
	_check(off[0] == 1 and not w.hides(e) and w.edits.is_empty(), "a hit while the selection stands calls the edit off")
	_check(not w.can_cut(e), "and that one is safe from it for a while")
	await _stop([e])

func _blink() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(0, 3.0, 8))
	e.hp.max_health = 500.0
	e.hp.current_health = 500.0
	w.cut_out(e)
	await _for(1.7)
	var before := _layers(e)
	e.hp.apply_damage(5.0, player)
	await _for(0.2)
	var hit := _layers(e)
	await _for(0.9)
	_check(before == 0 and hit > 3 and _layers(e) == 0 and w.hides(e), "a hit shows it, and it is gone again", "(%d, %d, %d)" % [before, hit, _layers(e)])
	await _stop([e])

func _kill() -> void:
	await _start()
	var words: Array[String] = []
	var note := func(kind: String, _at: Vector3) -> void: words.append(kind)
	GameState.environmental_kill.connect(note)
	for gone: bool in [false, true]:
		var e := await _robot("android", Vector3(3, 1.6, 18)) # its body lies there for 2 s; a flyer's is gone at once
		w.cut_out(e)
		await _for(1.6)
		if not gone:
			w.bring_back(e, 0.0)
		words.clear()
		var score := GameState.score
		e.hp.apply_damage(1.0e4, player)
		await _ticks(2)
		var paid := words.has("unpictured")
		_check(paid == gone, "one that %s" % ("was cut out pays for having been found" if gone else "could be seen pays as ever"), "(+%d)" % (GameState.score - score))
		var unseen := 0
		var secs := 0.0
		while secs < 1.2 and is_instance_valid(e) and not e.is_queued_for_deletion():
			unseen = maxi(unseen, e.find_children("*", "VisualInstance3D", true, false).size() - _layers(e))
			secs += get_physics_process_delta_time()
			await get_tree().physics_frame
		_check(unseen == 0 and secs > Watermark.BLINK + 0.1, "and is seen to fall, to the end", "(for %.1f s)" % secs)
		if is_instance_valid(e):
			e.free()
	GameState.environmental_kill.disconnect(note)
	await _stop([])

func _limits() -> void:
	var was: int = GameState.difficulty
	for tier in 3:
		GameState.difficulty = tier
		await _start()
		var bots: Array[EnemyBase] = []
		for i in 6:
			bots.append(await _robot("fishbot", Vector3(-9.0 + 3.6 * i, 3.0, 4)))
		var diver := await _robot("seeker", Vector3(14, 6.0, -8))
		diver.process_mode = Node.PROCESS_MODE_DISABLED
		var over_deck := await _robot("fishbot", Vector3(0, 5.0, 19))
		var most := 0
		var fake := 0
		var wrong := 0
		var end := GameState.game_time() + 9.0
		while GameState.game_time() < end:
			for b in bots:
				if is_instance_valid(b):
					b.hp.current_health = b.hp.max_health
			if is_instance_valid(over_deck):
				over_deck.global_position = Vector3(0, 5.0, 19)
			w._next = minf(w._next, 0.3) # it would like to all the time
			await get_tree().physics_frame
			php.current_health = php.max_health
			most = maxi(most, w.gone.size())
			fake = maxi(fake, w._fake_count())
			for g in w.gone:
				wrong += int(is_instance_valid(g.of) and g.of == over_deck)
		var name_of: String = ["EASY", "NORMAL", "HARD"][tier]
		_check(most == tier + 1 and fake >= 1 and fake <= tier + 1, "on %s it keeps %d out of the picture at most" % [name_of, tier + 1], "(%d, and %d made up)" % [most, fake])
		_check(wrong == 0 and w._awake(over_deck) and not w.can_cut(over_deck), "never one with a deck under it")
		_check(w._awake(diver) and w.over_water(diver.global_position) and w._near(diver.global_position) < Watermark.SIGHT and not w.can_cut(diver), "nor one that dives at you, though it is over open water")
		await _stop(bots + [over_deck, diver])
	GameState.difficulty = was

func _fakes() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(-3, 3.0, 8))
	e.hp.invulnerable = true
	e.process_mode = Node.PROCESS_MODE_DISABLED
	e.global_position = Vector3(0, 4.0, 13) # half of what is round it is deck
	var dry := 0
	for i in 40:
		if w.generate():
			dry += int(not w.over_water(w.edits[-1].at))
			w.edits[-1].frame.free()
			w.edits.clear()
		else:
			dry += 100
	_check(dry == 0, "40 of 40 would be over open water, beside a deck")
	e.global_position = Vector3(-3, 3.0, 8)
	e.process_mode = Node.PROCESS_MODE_INHERIT
	var made: Array[Node3D] = []
	w.made.connect(func(f: Node3D) -> void: made.append(f))
	_check(w.generate() and w.edits.size() == 1 and w.edits[0].fake, "it asks for one more")
	await _for(1.7)
	_check(made.size() == 1 and w.over_water(made[0].global_position), "and gets it, over open water")
	var f: Forgery = made[0]
	await _for(0.5)
	_check(not w.mirror.images.has(f.get_instance_id()) and w.mirror.images.size() == 1, "the water knows nothing of it")
	_check(not f.is_in_group("enemy") and f.is_in_group("generated"), "it is no robot, and the radar has it")
	var alike := f._visual.find_children("*", "MeshInstance3D", true, false).size()
	_check(alike >= e._visual_root.find_children("*", "MeshInstance3D", true, false).size() and _layers(f) > 3, "it looks the part", "(%d meshes)" % alike)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	var hurt := [0]
	php.damaged.connect(func(_a: float, s: Node) -> void: hurt[0] += int(s == f))
	var rounds := [0]
	var stopped := [0]
	var saw := func(n: Node) -> void:
		if n is Projectile:
			rounds[0] += 1
			n.tree_exiting.connect(func() -> void: # it ends where it hits something
				stopped[0] += int((n as Node3D).global_position.distance_to(player.global_position + Vector3.UP * 0.9) < 1.4))
	get_tree().node_added.connect(saw)
	var way := 0.0
	var last := f.global_position
	var end := GameState.game_time() + 7.0
	while GameState.game_time() < end:
		await get_tree().physics_frame
		way += f.global_position.distance_to(last)
		last = f.global_position
	get_tree().node_added.disconnect(saw)
	_check(rounds[0] >= 3 and hurt[0] == 0 and stopped[0] == 0, "it shoots, and its rounds go through who they meet", "(%d rounds, %d stopped)" % [rounds[0], stopped[0]])
	_check(way > 8.0, "it does not hang there like a picture", "(%.0f m in 7 s)" % way)
	# With a real gun. The model learns that it worked.
	e.process_mode = Node.PROCESS_MODE_INHERIT
	e.global_position = Vector3(-6, 3.0, 6)
	e.set_state(EnemyBase.State.CHASE)
	e.target = player
	var gun := (load("res://scenes/weapons/pistol.tscn") as PackedScene).instantiate() as Weapon
	add_child(gun)
	await _ticks(2)
	gun.data = gun.data.duplicate()
	gun.data.spread_deg = 0.0
	var shots := 0
	while is_instance_valid(f) and not f._gone and shots < 6:
		gun._cooldown = 0.0
		gun._bloom = 0.0
		gun.mag = 10
		gun._active_shooter = player
		var eye := player.global_position + Vector3.UP * 1.6
		gun._do_hitscan(eye, eye.direction_to(f._shape.global_position))
		shots += 1
		await _ticks(3)
	gun.free()
	_check(not is_instance_valid(f) or f._gone, "a round bursts it", "(%d fired)" % shots)
	_check(w.edits.size() == 1 and w.edits[0].of == e and not w.edits[0].fake, "and a real one is taken out for it at once")
	# Its model may die: the picture of it stays.
	made.clear()
	w.edits[0].frame.free()
	w.edits.clear()
	w.generate()
	await _for(1.7)
	e.free()
	await _for(0.5)
	_check(made.size() == 1 and is_instance_valid(made[0]) and not made[0].get("_gone"), "what it is made after may fall, it stays")
	await _stop([])

func _wash() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(-3, 3.0, 5))
	e.hp.invulnerable = true
	var far := await _robot("fishbot", Vector3(14, 3.0, 5))
	far.hp.invulnerable = true
	var spare := await _robot("fishbot", Vector3(10, 3.0, -6)) # the model could take this one
	spare.hp.invulnerable = true
	for r: EnemyBase in [e, far]:
		w.cut_out(r)
	w.generate()
	await _for(1.7)
	for r: EnemyBase in [e, far, spare]:
		r.process_mode = Node.PROCESS_MODE_DISABLED
	e.global_position = Vector3(-3, 3.0, 5)
	far.global_position = Vector3(14, 3.0, 5)
	spare.global_position = Vector3(10, 3.0, -6)
	_check(w.gone.size() == 2 and w.fakes.size() == 1, "two are out, and one is made up")
	# A robot that bursts low over the water, and a grenade on the deck.
	AudioBus.play_synth_at("explosion", Vector3(-3, 0.3, 5), 3.0)
	await _ticks(2)
	var g := (load("res://scenes/weapons/grenade.tscn") as PackedScene).instantiate() as Node3D
	g.position = Vector3(-3, 1.8, 15)
	add_child(g)
	g.call("throw_grenade", Vector3.ZERO, player)
	await _for(1.9)
	_check(w.gone.size() == 2, "a robot that bursts does not wash them off, nor a grenade on a deck")
	var fake: Forgery = w.fakes[0]
	fake.global_position = Vector3(1, 3.0, 3)
	fake.process_mode = Node.PROCESS_MODE_DISABLED
	g = (load("res://scenes/weapons/grenade.tscn") as PackedScene).instantiate() as Node3D
	g.position = Vector3(-2, 0.4, 4)
	add_child(g)
	g.call("throw_grenade", Vector3.ZERO, player)
	await _for(1.8)
	_check(not w.hides(e) and _layers(e) > 3, "a grenade in the water does, for who is over it")
	_check(w.hides(far), "and not for who is farther off", "(17 m)")
	_check(not is_instance_valid(fake) or fake._gone, "what was made up runs off the same way")
	_check(w._out_count() == 1 and w.can_cut(spare), "and that teaches the model nothing")
	_check(not w.can_cut(e), "whoever was washed is left alone")
	await _stop([e, far, spare])

## The model told the shark by how loud its splash is, and a limb coming off is as loud.
func _splash() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(-3, 3.0, 5))
	e.hp.invulnerable = true
	w.cut_out(e)
	await _for(1.7)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	e.global_position = Vector3(-3, 3.0, 5)
	var a := await _robot("android", Vector3(-2, 0.1, 5))
	a.process_mode = Node.PROCESS_MODE_DISABLED
	_check(a._dismember_limb(Vector3.LEFT, true), "a robot in the water under it loses an arm")
	await _ticks(2)
	_check(w.hides(e), "and that washes nothing off")
	var s := await _robot("shark", Vector3(-1, 0.0, 5))
	s.process_mode = Node.PROCESS_MODE_DISABLED
	s.call("_splash")
	await _ticks(2)
	_check(not w.hides(e), "a shark that falls back in does, for who is over it")
	await _stop([e, a, s])

func _tide() -> void:
	await _start()
	var e := await _robot("fishbot", Vector3(0, 6.0, 8))
	var most := w.most_out()
	var fs := FloodSurge.new()
	fs.warn_seconds = 0.3
	fs.rise_seconds = 0.4
	fs.beds = [{"pos": Vector3(0, 1.65, 0), "size": Vector2(60, 60), "water": true, "dmg": 0.0}]
	add_child(fs)
	await _for(1.6)
	_check(absf(w.mirror.level - 1.75) < 0.01, "the mirror rises with the tide", "(%.2f m)" % w.mirror.level)
	_check(w.is_late() and w.most_out() == most + 1, "the model keeps one more out")
	_check(w.over_water(Vector3(0, 4, 20)), "a deck under water counts as water")
	w._next = 0.01
	await _until(func() -> bool: return not w.edits.is_empty(), 1.0)
	_check(not w.edits.is_empty() and w._next < Watermark.EVERY[1] * 0.7, "the next edit comes sooner", "(%.1f s, else %.1f)" % [w._next, Watermark.EVERY[1]])
	fs.free()
	await _for(0.5)
	_check(absf(w.mirror.level - 0.1) < 0.01 and not w.is_late(), "and it falls with it")
	await _stop([e])

func _level() -> void:
	var lvl := (load("res://scenes/levels/level_water_world.tscn") as PackedScene).instantiate() as Node3D
	add_child(lvl)
	await _for(1.5)
	var n := Watermark.now
	_check(n != null and absf(n.base - 0.1) < 0.001, "the basin has the model and its water")
	var def := LevelDefs.get_def("water_world")
	var decks: Array = def["platforms"].filter(func(d: Dictionary) -> bool: return d["pos"].y < 5.0)
	var space := get_world_3d().direct_space_state
	# Robots as they start, over open water; eyes all over the decks. Between the two lies the
	# point of the water where the one is seen from the other: is it water, and in sight?
	# If not from where the eye is, then from a few steps away: a deck is 3.6 m wide or more.
	var worst := 1.0
	var all := 0
	var good := 0
	var near := 0
	for s: Dictionary in def["enemies"]:
		if s["type"] in Watermark.LEAVE or not n.over_water(s["pos"]):
			continue
		var bot: Vector3 = s["pos"] + Vector3.UP * 0.6
		var from: Array[Vector3] = []
		var seen: Array[Vector3] = []
		for d: Dictionary in decks:
			var size: Vector3 = d["size"]
			for i in 7:
				for k in 7:
					var eye: Vector3 = d["pos"] + Vector3(size.x * (i / 6.0 - 0.5) * 0.94, size.y * 0.5 + 1.6, size.z * (k / 6.0 - 0.5) * 0.94)
					if eye.distance_to(bot) > 24.0 or eye.distance_to(bot) < 5.0:
						continue
					from.append(eye)
					var f := (eye.y - n.base) / (eye.y + bot.y - 2.0 * n.base)
					var at := Vector3(lerpf(eye.x, bot.x, f), n.base, lerpf(eye.z, bot.z, f))
					var q := PhysicsRayQueryParameters3D.create(eye, at + Vector3.UP * 0.05, 1)
					if space.intersect_ray(q).is_empty() and n.over_water(at + Vector3.UP * 0.05):
						seen.append(eye)
		var close := from.filter(func(a: Vector3) -> bool: return seen.any(func(b: Vector3) -> bool: return a.distance_to(b) < 4.0)).size()
		all += from.size()
		good += seen.size()
		near += close
		worst = minf(worst, float(close) / maxf(from.size(), 1))
	_check(float(near) / all > 0.75 and worst > 0.6, "a robot over the basin can be found in the water within 4 m of wherever one stands", "(%.0f%% of %d places, %.0f%% for the worst robot; %.0f%% without a step)" % [100.0 * near / all, all, 100.0 * worst, 100.0 * good / all])
	var hvt := get_tree().get_nodes_in_group("objective").filter(func(x: Node) -> bool: return x is EnemyBase)
	_check(hvt.size() == 1, "the leviathan is there")
	if hvt.size() == 1:
		var big: EnemyBase = hvt[0]
		var me := GameState.primary_player() as Node3D
		var spots: Array[Vector3] = [] # over open water, nearest first
		for far in range(8, 30, 2):
			for k in 12:
				var at := me.global_position + Vector3(far, 0, 0).rotated(Vector3.UP, TAU * k / 12.0) + Vector3.UP * 3.0
				if n.over_water(at):
					spots.append(at)
		var other := await _robot_at("fishbot", spots[0], me)
		for r: Array in [[other, spots[0]], [big, spots[-1]]]:
			r[0].process_mode = Node.PROCESS_MODE_DISABLED
			r[0].global_position = r[1]
			r[0].target = me
			r[0].set_state(EnemyBase.State.CHASE)
		await _ticks(2)
		_check(n.can_cut(other) and n.can_cut(big) and n._pick() == big, "and it is the first to be cut out, with another nearer by", "(%.0f m, %.0f m)" % [n._near(big.global_position), n._near(other.global_position)])
		other.free()
	LevelIds.unload(lvl)
	await _ticks(3)
	_check(Watermark.now == null, "with the level it goes")

# ---------- help ----------

func _start() -> void:
	player = PLAYER.instantiate()
	player.position = Vector3(0, 1.65, 17)
	add_child(player)
	php = player.get("hp")
	php.floor_health = 40.0
	bed = LavaHazard.new()
	bed.water = true
	bed.size = Vector2(60, 60)
	add_child(bed)
	w = Watermark.new()
	add_child(w)
	w._next = 1.0e6 # by itself it edits nothing, but in [limits]
	GameState.stat_unpictured = 0
	await _ticks(4)

func _stop(bots: Array) -> void:
	for b in bots:
		if is_instance_valid(b):
			b.free()
	for f in get_tree().get_nodes_in_group("generated"):
		f.free()
	if w:
		w.free()
	bed.free()
	player.free()
	await _ticks(3)

## Awake, and looking at the player.
func _robot(kind: String, at: Vector3) -> EnemyBase:
	return await _robot_at(kind, at, player)

func _robot_at(kind: String, at: Vector3, who: Node3D) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	add_child(e)
	e.look_at(Vector3(who.global_position.x, at.y, who.global_position.z))
	await _ticks(3)
	e.target = who
	e.set_state(EnemyBase.State.CHASE)
	return e

## How many things of it are drawn.
func _layers(e: Node) -> int:
	return e.find_children("*", "VisualInstance3D", true, false).filter(func(v: Node) -> bool: return (v as VisualInstance3D).layers != 0).size()

func _box(at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = at
	add_child(b)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(secs: float) -> void:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		await get_tree().physics_frame

func _until(done: Callable, secs: float) -> bool:
	var end := GameState.game_time() + secs
	while GameState.game_time() < end:
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()
