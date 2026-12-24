extends Node3D
## Probe: LAST STAND's director (scripts/systems/horde_director.gd).
## (1) every kind of robot of its pool gets the difficulty's health, speed and cadence, and
##     WAVE_HEALTH more health for every wave after the first.
## (2) genes: a step of hull, legs and trigger is worth what GenePool.STEP says on each kind that
##     has one, a robot made bigger takes a shot where it is bigger, and one made smaller does not
##     where it is not; a child has its parent's kind and genes, one a step up, at most one down.
## (3) the pool: who hurt the player most breeds most, one parent to a kind, a robot that hurt
##     nobody is judged by how long it lived; the class of gun that did most of the work, and only
##     one that did 35% of it, does 40% less to the children and to nobody else; a wave costs its
##     budget and has children of every parent.
## (4) the lull, in the real level: three parents stand over the supplies, the last shot of the
##     wave does not count, one real shot takes one out, no second one does, and the next wave has
##     none of its kind bred from it; they are gone when the wave starts.
##   godot --headless --path . --audio-driver Dummy res://tests/horde_probe.tscn [-- only=scaling,genes,pool,lull]

const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _want(part: String) -> bool:
	return _only.is_empty() or part in _only

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	if _want("scaling"):
		await _scaling()
	if _want("genes"):
		await _genes()
	if _want("pool"):
		await _pool()
	if _want("lull"):
		await _lull()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## One robot as the director would send it: {hp, speed, cooldown}.
func _sent(entry: Array, wave: int, difficulty: int, genes := {}) -> Dictionary:
	var was := GameState.difficulty
	GameState.difficulty = difficulty
	var level := Node3D.new()
	add_child(level)
	var d := HordeDirector.new()
	d.best = 1 << 30 # never a record of the player's
	level.add_child(d)
	d.set_process(false)
	d.wave = wave
	var out := {}
	for i in 40: # one that came up elite says nothing about the wave
		var n := level.get_child_count()
		var g := GenePool.plain(entry)
		g.genes.merge(genes, true)
		d._spawn(g, Vector3(0, 3, 0))
		var e := level.get_child(n) as EnemyBase
		await get_tree().process_frame
		await get_tree().process_frame
		if e.elite == "":
			out = {"hp": e.hp.max_health, "speed": e.move_speed, "cooldown": e.attack_cooldown}
			break
		e.free()
	LevelIds.unload(level)
	await get_tree().process_frame
	GameState.difficulty = was
	return out

func _scaling() -> void:
	print("-- what the wave and the difficulty do to a robot")
	for entry: Array in HordeDirector.POOL:
		var path: String = entry[1]
		var easy := await _sent(entry, 1, 0)
		var late := await _sent(entry, 11, 0)
		var hard := await _sent(entry, 1, 2)
		var by_wave: float = late["hp"] / easy["hp"]
		var was := GameState.difficulty
		GameState.difficulty = 0
		var a: Dictionary = GameState.difficulty_config()
		GameState.difficulty = 2
		var b: Dictionary = GameState.difficulty_config()
		GameState.difficulty = was
		var want := {"hp": b["health_mult"] / a["health_mult"], "speed": b["speed_mult"] / a["speed_mult"], "cooldown": b["cooldown_mult"] / a["cooldown_mult"]}
		var right := want.keys().all(func(k: String) -> bool:
			return easy[k] <= 0.0 or absf(hard[k] / easy[k] - want[k]) < 0.02)
		_check(absf(by_wave - (1.0 + 10.0 * HordeDirector.WAVE_HEALTH)) < 0.02 and right, "%s" % path.get_file().get_basename(),
				"(%.0f hp in wave 1, x%.2f in wave 11; HARD: hp x%.2f, speed x%.2f, cooldown x%.2f)" % [easy["hp"], by_wave, hard["hp"] / easy["hp"],
				hard["speed"] / maxf(0.01, easy["speed"]), hard["cooldown"] / maxf(0.01, easy["cooldown"])])

# ---------- genes ----------

func _genes() -> void:
	print("-- what a gene does to a robot")
	for entry: Array in HordeDirector.POOL:
		var was := await _sent(entry, 1, 1)
		var now := await _sent(entry, 1, 1, {"hull": 3, "legs": 2, "trigger": 4})
		var got := [now["hp"] / was["hp"], now["speed"] / maxf(was["speed"], 0.001), now["cooldown"] / maxf(was["cooldown"], 0.001)]
		var want := [pow(GenePool.STEP["hull"], 3), pow(GenePool.STEP["legs"], 2), pow(GenePool.STEP["trigger"], 4)]
		var right: bool = absf(got[0] - want[0]) < 0.02 \
				and (was["speed"] <= 0.0 or absf(got[1] - want[1]) < 0.02) and (was["cooldown"] <= 0.0 or absf(got[2] - want[2]) < 0.02)
		_check(right, "%s" % String(entry[1]).get_file().get_basename(), "(hp x%.2f, speed x%.2f, cooldown x%.2f)" % got)
	print("-- a bigger robot is hit where it is bigger")
	var pool := GenePool.new()
	for entry: Array in HordeDirector.POOL:
		var tops := []
		var hits := []
		for hull in [0, GenePool.HIGH, GenePool.LOW]:
			var g := GenePool.plain(entry)
			g.genes["hull"] = hull
			var e := (load(g.path) as PackedScene).instantiate() as EnemyBase
			pool.dress(e, g)
			e.position = Vector3(0, 40, 0)
			add_child(e)
			e.set_physics_process(false)
			await get_tree().physics_frame
			await get_tree().physics_frame
			await get_tree().physics_frame
			tops.append(_top_of(e))
			hits.append(e.get_node_or_null("HitShell") != null)
			e.free()
			await get_tree().physics_frame
		_check(tops[1] > tops[0] * (1.0 + GenePool.BULK * GenePool.HIGH) - 0.06 and tops[2] <= tops[0] + 0.01,
				"%s" % String(entry[1]).get_file().get_basename(), "(a shot finds it up to %.2f m; four steps bigger %.2f, two smaller %.2f)" % tops)
	print("-- a child")
	var p := GenePool.plain(HordeDirector.POOL[9])
	p.genes = {"hull": 2, "legs": 4, "trigger": -2}
	var ups := {}
	var fine := true
	for i in 300:
		var c := p.child(3)
		var up := 0
		var down := 0
		for gene: String in GenePool.GENES:
			var by: int = c.genes[gene] - p.genes[gene]
			up += maxi(by, 0)
			down += maxi(-by, 0)
			if by > 0:
				ups[gene] = int(ups.get(gene, 0)) + 1
			fine = fine and c.genes[gene] <= GenePool.HIGH and c.genes[gene] >= GenePool.LOW
		fine = fine and up <= 1 and down <= 1 and c.path == p.path and c.cost == p.cost and c.age == p.age + 1 and c.hide == 3
	_check(fine and ups.keys().size() == 2, "is of its kind, one gene a step up and at most one down, inside the limits", "(300 children, up: %s)" % ups)
	_check(p.title() == "QUICK BRUTE" and GenePool.plain(HordeDirector.POOL[9]).title() == "BRUTE", "is called what it has become", "(%s)" % p.title())

## The highest point over a robot's feet at which a shot from the front meets it.
func _top_of(e: EnemyBase) -> float:
	var top := 0.0
	var space := get_world_3d().direct_space_state
	for i in 400:
		var y := i * 0.03
		var q := PhysicsRayQueryParameters3D.create(e.global_position + Vector3(0, y, -12), e.global_position + Vector3(0, y, 12), 4)
		if HitShell.ray(space, q).get("collider") == e:
			top = y
	return top

# ---------- the pool ----------

func _player(at: Vector3) -> CharacterBody3D:
	var p := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	add_child(p)
	p.global_position = at
	p.set_physics_process(false)
	return p

func _pool() -> void:
	print("-- who breeds")
	var player := _player(Vector3(0, 0, 60))
	var pd := player.get_node("Damageable") as Damageable
	pd.max_health = 1000.0
	pd.current_health = 1000.0
	var pool := GenePool.new()
	pool.watch_players()
	pool.watch_players() # a wave asks again: nobody is counted twice
	var kinds := {"skitter": 0, "drone": 1, "android": 2, "spider": 3, "seeker": 4}
	var bots := {}
	for k: String in kinds:
		for i in 2:
			var g := GenePool.plain(HordeDirector.POOL[kinds[k]])
			g.genes["hull"] = i
			var e := (load(g.path) as PackedScene).instantiate() as EnemyBase
			pool.dress(e, g)
			e.position = Vector3(bots.size() * 4.0, 0, 0)
			add_child(e)
			e.set_physics_process(false)
			bots["%s%d" % [k, i]] = e
	await get_tree().process_frame
	pd.apply_damage(30.0, bots["android0"])
	pd.apply_damage(12.0, bots["drone1"])
	pd.apply_damage(25.0, bots["drone0"])
	pd.apply_damage(8.0, bots["spider1"])
	pd.apply_damage(500.0, null) # the lava is nobody's child
	var lost := {}
	for life: GenePool.Life in pool._lives.values():
		if life.hurt > 0.0:
			lost["%s%d" % [life.genome.kind(), life.genome.genes["hull"]]] = snappedf(life.hurt, 0.1)
	_check(lost.keys().size() == 4 and lost["android0"] > lost["drone0"] and lost["drone0"] > lost["drone1"], "each hit goes to the one who landed it, once", str(lost))
	# the shotgun does 60% of the work, the rifle 25%, a grenade 15%
	var shred := WeaponData.new()
	shred.damage_class = WeaponData.DamageClass.SHRED
	shred.display_name = "Shotgun"
	var sawn := WeaponData.new()
	sawn.damage_class = WeaponData.DamageClass.SHRED
	sawn.display_name = "Sawn-off"
	var kinetic := WeaponData.new()
	kinetic.damage_class = WeaponData.DamageClass.KINETIC
	for hit: Array in [[sawn, 20.0], [shred, 40.0], [kinetic, 25.0], [null, 15.0]]:
		var a := (bots["android1"] as EnemyBase).hp
		a.max_health = 5000.0
		a.current_health = 5000.0
		a.hit_weapon = hit[0]
		a.apply_damage(hit[1], player)
		a.hit_weapon = null
	pool.close()
	var order := pool.parents.map(func(l: GenePool.Life) -> String: return "%s%d" % [l.genome.kind(), l.genome.genes["hull"]])
	_check(order == ["android0", "drone0", "spider1"], "the three kinds that hurt you most, the best of each, in that order", str(order))
	_check(pool.hide == WeaponData.DamageClass.SHRED and pool.hide_says() == "SHRED (Shotgun)", "the class that did most of it is bred against, by the name of its best gun", "(%s)" % pool.hide_says())
	var unlocked := HordeDirector.POOL.slice(0, 5)
	var count := {}
	var over := 0
	var childless := 0
	for i in 200:
		var wave := pool.breed(21, unlocked)
		var cost := 0
		for g in wave:
			cost += g.cost
			if g.age > 0:
				count[g.kind()] = int(count.get(g.kind(), 0)) + g.cost
				if g.hide != WeaponData.DamageClass.SHRED:
					childless += 100
			elif g.hide != -1:
				childless += 100
		over += int(cost > 21)
		for j in 3:
			childless += int(pool.children(j, wave) == 0)
	_check(over == 0 and childless == 0 and count["android"] > count["drone"] and count["drone"] > count["spider"],
			"the next wave keeps to its budget, every parent has children, the best has most", "(points of 21 per wave: %s)" % [count.keys().map(func(k: String) -> String: return "%s %.1f" % [k, count[k] / 200.0])])
	var line := pool.cull(0)
	var came := 0
	for i in 100:
		came += pool.breed(21, unlocked).filter(func(g: GenePool.Genome) -> bool: return g.kind() == "android").size()
	_check(line.genome.kind() == "android" and came == 0, "with the androids' parent out, no android comes at all", "(%d in 100 waves)" % came)
	print("-- the hide")
	for k: String in bots:
		(bots[k] as Node).queue_free()
	await get_tree().process_frame
	var dealt := []
	for against in [-1, WeaponData.DamageClass.SHRED]:
		for w: WeaponData in [shred, kinetic]:
			var g := GenePool.plain(HordeDirector.POOL[2])
			g.hide = against
			var e := (load(g.path) as PackedScene).instantiate() as EnemyBase
			pool.dress(e, g)
			add_child(e)
			e.set_physics_process(false)
			await get_tree().process_frame
			var had := e.hp.current_health
			e.hp.hit_weapon = w
			e.hp.apply_damage(20.0, player)
			e.hp.hit_weapon = null
			dealt.append(had - e.hp.current_health)
			e.queue_free()
	_check(absf(dealt[2] / dealt[0] - DamageMatrix.HIDE) < 0.01 and is_equal_approx(dealt[3], dealt[1]),
			"it takes that class at 60% and every other as before", "(shotgun %.1f, was %.1f; rifle %.1f, was %.1f)" % [dealt[2], dealt[0], dealt[3], dealt[1]])
	# nobody hurt you, and you had no favourite gun
	var calm := GenePool.new()
	for i in 4:
		var l := GenePool.Life.new()
		l.genome = GenePool.plain(HordeDirector.POOL[i])
		l.born = 0.0
		l.died = [12.0, 31.0, 4.0, 22.0][i]
		calm._lives[i] = l
	calm._done = {0: 30.0, 1: 30.0, 2: 25.0, -1: 15.0}
	calm.close()
	_check(calm.parents.map(func(l: GenePool.Life) -> String: return l.genome.kind()) == ["drone", "spider", "skitter"] and calm.hide == -1,
			"nobody hurt you: those who lived longest breed; no gun did 35%: no hide")
	player.queue_free()
	await get_tree().process_frame

# ---------- the lull ----------

func _lull() -> void:
	print("-- between two waves of the real level")
	var lvl := (load("res://scenes/levels/level_horde.tscn") as PackedScene).instantiate()
	add_child(lvl)
	for i in 10:
		await get_tree().process_frame
	var player := GameState.primary_player() as CharacterBody3D
	(player.get_node("Damageable") as Damageable).invulnerable = true
	var d := lvl.find_children("*", "HordeDirector", true, false)[0] as HordeDirector
	d.best = 1 << 30 # never a record of the player's
	var ages := []
	var culled := []
	GameState.line_culled.connect(func(age: int) -> void: culled.append(age))
	for wave in 3:
		d._lull = 0.05
		await _until(func() -> bool: return d.wave == wave + 1, 5.0)
		await _until(func() -> bool: return _sent_out(d) == 0 and d._alive > 0, 20.0)
		var bots := get_tree().get_nodes_in_group("enemy").filter(func(e: Node) -> bool: return e is EnemyBase and not (e as EnemyBase).hp.current_health <= 0.0)
		ages.append(bots.size())
		if wave == 1:
			_check(is_instance_valid(d.show) == false or d.show.done, "wave 2 is here and the row is gone or going")
		for i in 20: # a SPLITTER leaves two behind
			for e in get_tree().get_nodes_in_group("enemy"):
				if e is EnemyBase and (e as EnemyBase).hp.current_health > 0.0:
					(e as EnemyBase).hp.invulnerable = false
					(e as EnemyBase).hp.apply_damage(1.0e6, player)
			await _until(func() -> bool: return d._alive <= 0, 0.3)
			if d._alive <= 0:
				break
		if d._alive > 0:
			_check(false, "wave %d can be cleared" % (wave + 1), "(%d left)" % d._alive)
			break
		var kinds := d.pool.parents.map(func(l: GenePool.Life) -> String: return l.genome.kind())
		if d.show == null or not is_instance_valid(d.show):
			_check(kinds.size() < 2, "wave %d: nothing to choose between, nothing shown" % (wave + 1), str(kinds))
			continue
		var show := d.show
		var spent := func(g: Array) -> int: return g.reduce(func(a: int, x: GenePool.Genome) -> int: return a + x.cost, 0)
		_check(show.row.size() == kinds.size() and d._lull > HordeDirector.INTERMISSION and spent.call(d._next) <= d._budget(wave + 2),
				"wave %d: its parents stand over the supplies" % (wave + 1), "(%s, %.0f s to choose)" % [kinds, d._lull])
		var aim := func(i: int) -> Dictionary:
			var to: Vector3 = show.row[i].global_position + Vector3.UP * 1.2
			var from := to + show.global_transform.basis * Vector3(0, -0.4, -6.0)
			var q := PhysicsRayQueryParameters3D.create(from, to + (to - from), 5)
			q.exclude = [player.get_rid()]
			return HitShell.ray(get_world_3d().direct_space_state, q)
		await get_tree().physics_frame
		_check(aim.call(0).get("collider") != show.row[0], "the last shot of the wave goes through them")
		var tall := 0.0
		var small := 99.0
		await _until(func() -> bool: return show._t > GeneShow.RISE + 0.2, 4.0)
		await get_tree().physics_frame
		for p in show.row:
			var b := RobotModel.world_box(p.stage)
			tall = maxf(tall, b.size.y)
			small = minf(small, maxf(b.size.y, maxf(b.size.x, b.size.z)))
		_check(tall <= GeneShow.TALL + 0.3 and small > 2.2, "all of a size to read", "(tallest %.2f m, smallest %.2f m)" % [tall, small])
		var said := show.row.map(func(p: GeneShow.Parent) -> String: return p.title.text + " / " + p.lines.text.replace("\n", " / "))
		_check(show.row.all(func(p: GeneShow.Parent) -> bool: return p.kids > 0 and p.lines.text.contains(str(p.kids))), "each says what it did and how many it will have", "\n       " + "\n       ".join(said))
		var hit: Dictionary = aim.call(0)
		_check(hit.get("collider") == show.row[0], "a shot meets the one it is aimed at", str(hit.get("collider")))
		var score := GameState.score
		show.row[0].hp.apply_damage(10.0, player)
		show.row[1].hp.apply_damage(10.0, player)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var left := d.pool.parents.map(func(l: GenePool.Life) -> String: return l.genome.kind())
		_check(culled.size() == wave + 1 - int(ages.size() - wave - 1) and left == kinds.slice(1) and GameState.score == score,
				"it is out, the next shot takes nobody, and it is no kill", "(in the pool: %s)" % [left])
		_check(not d._next.any(func(g: GenePool.Genome) -> bool: return g.kind() == kinds[0]) and d._next.any(func(g: GenePool.Genome) -> bool: return g.age > 0),
				"the next wave has none of its kind, and has the others' children")
		_check(aim.call(1).get("collider") != show.row[1], "the row takes no more shots")
	_check(d.wave == 3, "three waves came and went", "(robots: %s)" % [ages])
	LevelIds.unload(lvl)
	await get_tree().process_frame

## Robots of the wave that are still on their way in.
func _sent_out(d: HordeDirector) -> int:
	return d._alive - get_tree().get_nodes_in_group("enemy").filter(func(e: Node) -> bool: return e is EnemyBase and (e as EnemyBase).hp.current_health > 0.0).size()

func _until(what: Callable, most: float) -> void:
	var t := 0.0
	while t < most and not what.call():
		await get_tree().process_frame
		t += get_process_delta_time()
