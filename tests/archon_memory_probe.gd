extends Node3D
## Probe: WHAT ARCHON REMEMBERS (scripts/systems/archon_memory.gd, snow_globe.gd).
## (1) rules: each of the five is its level's rule while it runs, and leaves nothing behind.
## (2) deck: every memory comes up before any comes again, the dark never first and never with
##     what it cannot go with; one at a time, two in the last phase.
## (3) globes: shots go through them while the shield is up; with it down one breaks, its rule
##     ends there and then and never comes back; the next one says so; all five are counted.
## (4) phases: no exposure goes past the next phase, whatever hits it.
## (5) ice: a front that finds ARCHON bare holds it bare, and the clock with it; behind its
##     shield it feels nothing.
## (6) end: with ARCHON goes all of it.
## (7) level: the Mind Cathedral has them, the ring is clear of its walls, and nobody in the
##     nave is far from shelter or shade.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/archon_memory_probe.tscn [-- only=rules,...]

const LevelIds := preload("res://tests/level_ids.gd")

var ok := true
var _only: PackedStringArray = []
var _yard: Node3D
var _env: Environment
var _sun: DirectionalLight3D
var player: CharacterBody3D
var mem: ArchonMemory
var boss: EnemyArchon

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	GameState.current_state = GameState.State.PLAYING
	_run.call_deferred()

func _run() -> void:
	for part: String in ["rules", "deck", "globes", "phases", "ice", "end", "level"]:
		if _only.is_empty() or part in _only:
			await call("_" + part)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _for(s: float) -> void:
	var end := GameState.game_time() + s
	while GameState.game_time() < end:
		await get_tree().physics_frame

func _until(what: Callable, most: float) -> bool:
	var end := GameState.game_time() + most
	while not what.call():
		if GameState.game_time() > end:
			return false
		await get_tree().physics_frame
	return true

# ---------- a stage ----------

func _stage(with_boss: bool) -> void:
	_yard = Node3D.new()
	add_child(_yard)
	var floor_ := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(120, 1, 120)
	cs.shape = bs
	cs.position.y = -0.5
	floor_.add_child(cs)
	_yard.add_child(floor_)
	var we := WorldEnvironment.new()
	_env = Environment.new()
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_energy = 0.65
	we.environment = _env
	_yard.add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.light_energy = 0.78
	_yard.add_child(_sun)
	_yard.add_child(ReflectionProbe.new())
	player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	_yard.add_child(player)
	player.set_physics_process(false)
	player.global_position = Vector3(20, 0.05, 20)
	(player.get("hp") as Damageable).floor_health = 50.0 # it lives through all of this
	mem = ArchonMemory.new()
	mem.extent = Vector2(100, 100)
	_yard.add_child(mem)
	if with_boss:
		boss = (load("res://scenes/enemies/archon.tscn") as PackedScene).instantiate() as EnemyArchon
		boss.position = Vector3(0, 0.5, 0)
		_yard.add_child(boss)
		await _until(func() -> bool: return boss._wave_index > 0, 6.0)
	await _ticks(4)

func _strike() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()
	_yard.queue_free()
	boss = null
	await _for(0.4)

func _robot(kind: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(kind).instantiate() as EnemyBase
	e.position = at
	_yard.add_child(e)
	return e

## The last of the legion is down: the shield breaks.
func _bare() -> bool:
	await _until(func() -> bool: return not boss._spawning and boss._wave_live, 9.0)
	for m in boss._minions:
		if is_instance_valid(m):
			m.queue_free()
	return await _until(func() -> bool: return boss._mode == EnemyArchon.Mode.EXPOSED, 2.0)

func _only_kind(k: String) -> Array[String]:
	var out: Array[String] = []
	if k != "":
		out.append(k)
	return out

# ---------- the parts ----------

func _rules() -> void:
	await _stage(false)
	var said: Array = []
	var hear := func(t: String, _d: String) -> void: said.append(t)
	GameState.skirmish_event.connect(hear)

	mem.take(_only_kind("eye"))
	_check(await _until(func() -> bool: return AttentionHead.now != null and AttentionHead.now.looking(), 12.0), "eye: it opens over the cathedral")
	await _for(0.5)
	var dim := _env.ambient_light_energy
	mem.take(_only_kind(""))
	await _for(2.0)
	_check(AttentionHead.now == null and dim < 0.5 and is_equal_approx(_env.ambient_light_energy, 0.65) and is_equal_approx(_sun.light_energy, 0.78),
		"eye: gone, and the light is the level's own again", "(ambient %.2f while it looked, %.2f after)" % [dim, _env.ambient_light_energy])

	mem.take(_only_kind("cold"))
	var e := _robot("android", Vector3(-10, 0.05, 0))
	await _ticks(4)
	_check(await _until(func() -> bool: return e.ice != null, 20.0), "cold: a front comes over and freezes a robot in the open")
	_check(mem.coming(), "cold: the eye is told that one is on its way")
	await _until(func() -> bool: return float(player.get("_frost")) > 0.3, 6.0)
	var frost: float = player.get("_frost")
	mem.take(_only_kind(""))
	await _until(func() -> bool: return ColdFront.now == null, 16.0)
	_check(ColdFront.now == null and frost > 0.3 and is_zero_approx(player.get("_frost")), "cold: it blows over, and you are warm", "(%.2f chilled before)" % frost)
	e.queue_free()

	mem.take(_only_kind("beat"))
	var d := _robot("android", Vector3(10, 0.05, 0))
	await _ticks(4)
	_check(Groove.now != null and GameState.groove != null and is_equal_approx(Groove.now.bpm, 96.0), "beat: the robots play to ARCHON's own music")
	Groove.now.follow = false
	Groove.now.beats = 27.5
	var dances: bool = await _until(func() -> bool: return d.driver == Groove.now and Groove.now != null, 3.0)
	mem.take(_only_kind(""))
	await _ticks(4)
	_check(dances and not d.base_owns_tick() and GameState.groove == null and Groove.now == null, "beat: it stops in the middle of a dance, and who danced has its legs back")
	d.queue_free()
	await _ticks(2)

	var glass := _yard.find_children("*", "ReflectionProbe", false, false)[0] as ReflectionProbe
	var mask := glass.cull_mask
	mem.take(_only_kind("dark"))
	var s := _robot("android", Vector3(0, 0.05, 20))
	await _ticks(10)
	var blind := not s._compute_can_see(player) if s.has_method("_compute_can_see") else false
	mem.take(_only_kind(""))
	await _ticks(2)
	s.look_at(Vector3(player.global_position.x, s.global_position.y, player.global_position.z))
	var sees := s._compute_can_see(player)
	await _for(1.6)
	_check(blind and sees and EchoSight.now == null and get_tree().root.find_children("*", "EchoSight", true, false).is_empty(),
		"dark: a robot does not see you standing there, and does as soon as it is over", "(blind %s, sees %s)" % [blind, sees])

	# A new mask makes a reflection probe take a new picture, and there is ARCHON in it now:
	# the whole cathedral was cyan after the first dark.
	_check(glass.cull_mask == mask, "dark: the reflections are the ones the level was built with")

	mem.take(_only_kind("light"))
	await _for(0.4)
	var later := _robot("skitter", Vector3(6, 0.05, 6))
	await _for(0.4)
	var all_light := is_equal_approx(player.get("gravity_scale"), 0.25) and is_equal_approx(s.gravity_scale, 0.25) and is_equal_approx(later.gravity_scale, 0.25)
	mem.take(_only_kind(""))
	await _for(0.4)
	_check(all_light and is_equal_approx(player.get("gravity_scale"), 1.0) and is_equal_approx(s.gravity_scale, 1.0) and is_equal_approx(later.gravity_scale, 1.0),
		"light: a quarter of the gravity for all, who come later too, and then the whole of it")
	var named := said.filter(func(t: String) -> bool: return t.begins_with("ARCHON REMEMBERS"))
	_check(named.size() == 5, "each is announced", str(named))
	GameState.skirmish_event.disconnect(hear)
	await _strike()

func _deck() -> void:
	var clashes := 0
	var dark_first := 0
	var firsts := {}
	var most := 0
	var fewest := 9
	for i in 200:
		var m := ArchonMemory.new()
		add_child(m)
		firsts[m.deck[0]] = true
		dark_first += int(m.deck[0] == "dark")
		var seen := {}
		for w in 5:
			var one := m.next(1)
			for k in one:
				seen[k] = true
				m.deck.erase(k)
				m.deck.append(k)
		fewest = mini(fewest, seen.size())
		for w in 6:
			var two := m.next(2)
			most = maxi(most, two.size())
			if two.size() != 2 or ArchonMemory.clash(two[0], two[1]):
				clashes += 1
			for k in two:
				m.deck.erase(k)
				m.deck.append(k)
		m.free()
	_check(fewest == 5, "in five waves all five come up", str(fewest))
	_check(dark_first == 0 and firsts.size() == 4, "any but the dark can come first", str(firsts.keys()))
	_check(clashes == 0 and most == 2, "two at once never spoil each other", "(%d of 1200)" % clashes)
	_check(ArchonMemory.clash("dark", "eye") and ArchonMemory.clash("eye", "dark") and not ArchonMemory.clash("cold", "eye"), "the eye and the dark do")

## What a round from `from` at `at` meets.
func _meets(from: Vector3, at: Vector3) -> Object:
	var q := PhysicsRayQueryParameters3D.create(from, from + (at - from) * 1.2, 1 | 4)
	return HitShell.ray(get_world_3d().direct_space_state, q).get("collider")

func _globes() -> void:
	await _stage(true)
	_check(mem.boss == boss and mem.running.size() == 1, "the first wave takes one in", str(mem.running))
	await _for(2.0)
	var first := mem.running[0]
	var near: SnowGlobe = mem.globes[first]
	var others := mem.globes.values().filter(func(g: SnowGlobe) -> bool: return g != near)
	_check(near.global_position.distance_to(boss.brain_at()) + 0.8 < (others[0] as SnowGlobe).global_position.distance_to(boss.brain_at()) and near._beam.visible,
		"its globe is nearer, and has a beam into ARCHON")
	var out := (near.global_position - boss.global_position) * Vector3(1, 0, 1)
	var from := near.global_position + out.normalized() * 14.0
	var through := _meets(from, near.global_position)
	near.hp.apply_damage(1.0e5, player)
	_check(through != near and not near.broken(), "with the shield up a round goes through a globe")
	_check(await _bare(), "the legion is down and the shield with it")
	await _ticks(3)
	var said_next := mem.globes.values().filter(func(g: SnowGlobe) -> bool: return g.is_next)
	_check(said_next.size() == 1 and (said_next[0] as SnowGlobe).kind == mem.deck[0] and (said_next[0] as SnowGlobe)._name.text.begins_with("NEXT"), "the next one says so", mem.deck[0])
	out = (near.global_position - boss.global_position) * Vector3(1, 0, 1)
	from = near.global_position + out.normalized() * 14.0
	_check(_meets(from, near.global_position) == near, "now a round meets it")
	var broken: Array = []
	var count := func(n: int) -> void: broken.append(n)
	GameState.memory_broken.connect(count)
	var score := GameState.score
	near.hp.apply_damage(SnowGlobe.HEALTH * 0.6, player)
	var cracked := not near.broken()
	near.hp.apply_damage(SnowGlobe.HEALTH * 2.0, player)
	await _ticks(2)
	_check(cracked and first not in mem.running and first not in mem.deck and broken == [1] and GameState.score == score + 150,
		"it breaks, and its rule ends there and then", first)
	await _until(func() -> bool: return boss._wave_index == 2, 9.0)
	_check(mem.running.size() == 1 and mem.running[0] != first, "the next wave takes in another", str(mem.running))
	var came_back := false
	for i in 12:
		mem.take(mem.next(2))
		came_back = came_back or first in mem.running
	_check(not came_back and _systems_of(first) == 0, "what it has forgotten never comes back")
	await _bare()
	for g: SnowGlobe in mem.globes.values():
		g.hp.apply_damage(1.0e5, player)
	await _ticks(2)
	_check(broken == [1, 2, 3, 4, 5] and mem.running.is_empty() and mem.globes.is_empty(), "all five can go", str(broken))
	await _until(func() -> bool: return boss._wave_index == 3, 9.0)
	_check(boss._wave_index == 3 and mem.running.is_empty(), "and ARCHON fights on with nothing to go by")
	GameState.memory_broken.disconnect(count)
	await _strike()

func _systems_of(kind: String) -> int:
	return _yard.find_children("Memory_" + kind + "*", "Node3D", false, false).filter(func(n: Node) -> bool: return not n.is_queued_for_deletion()).size()

func _phases() -> void:
	await _stage(true)
	var at: Array = []
	var waves: Array = []
	for i in 3:
		if not await _bare():
			break
		waves.append(boss._wave_index)
		boss.hp.apply_damage(1.0e5, player)
		boss.hp.apply_damage(1.0e5, player)
		if boss.hp.is_alive():
			at.append(snappedf(boss.hp.current_health / boss.hp.max_health, 0.01))
			await _ticks(3)
			_check(boss.hp.invulnerable and boss._wave_index == i + 2 and boss.boss_phase() == i + 2, "phase %d is over and the shield is up again" % (i + 1), "(wave %d, phase %d)" % [boss._wave_index, boss.boss_phase()])
			if i == 1:
				_check(mem.running.size() == 2, "the last phase takes in two", str(mem.running))
	_check(at == [0.67, 0.34] and not boss.hp.is_alive(), "whatever hits it, it takes three exposures", str(at))
	await _strike()

func _ice() -> void:
	await _stage(true)
	_check(IceShell.freeze(boss, 5.0) == null, "ice does not take hold of ARCHON behind its shield")
	mem.take(_only_kind(""))
	await _bare()
	var stood := boss.position.y
	var front := ColdFront.new()
	front.extent = Vector2(40, 40)
	front.winds = [Vector3.RIGHT]
	front.first = 0.0
	_yard.add_child(front)
	await _ticks(3)
	front._left = 0.0 # it comes at once
	_check(await _until(func() -> bool: return boss.ice != null, 5.0), "a front that finds it bare freezes it")
	await _ticks(4)
	var left := boss._expose_timer
	var health := boss.hp.current_health
	boss.hp.apply_damage(100.0, player)
	var took := health - boss.hp.current_health
	await _for(1.0)
	_check(boss.ice != null and is_equal_approx(boss._expose_timer, left) and took > 150.0, "its clock stands still, and what hits it counts twice", "(%.0f of 100)" % took)
	_check(not boss._mesh_instances.is_empty() and boss._mesh_instances[0].material_overlay != null, "the ice can be seen on it")
	var low := boss.position.y
	await _until(func() -> bool: return boss.ice == null, 5.0)
	await _for(2.5)
	_check(low < stood - 0.5 and is_equal_approx(boss.position.y, stood), "it came down with the ice and rises again", "(%.1f, %.1f, %.1f)" % [stood, low, boss.position.y])
	front.queue_free()
	await _strike()

func _end() -> void:
	await _stage(true)
	mem.take(["cold", "light"] as Array[String])
	await _for(0.5)
	await _bare()
	boss.hp.floor_health = 0.0
	boss.hp.apply_damage(1.0e5, player)
	_check(await _until(func() -> bool: return mem.globes.is_empty(), 4.0), "with ARCHON its globes break one after the other")
	_check(is_equal_approx(player.get("gravity_scale"), 1.0) and mem.running.is_empty(), "and its rules are over")
	await _for(6.0)
	_check(ColdFront.now == null and mem.get_child_count() == 0 and not mem.is_in_group("holds_events"), "nothing of it is left", str(mem.get_children()))
	await _strike()

func _level() -> void:
	var lvl := (load("res://scenes/levels/level_archon.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(lvl)
	get_tree().current_scene = lvl
	await _for(1.0)
	var m := lvl.find_child("ArchonMemory", true, false) as ArchonMemory
	_check(m != null and m.globes.size() == 5, "the Mind Cathedral has the five")
	if m == null:
		return
	var space := get_world_3d().direct_space_state
	var ball := SphereShape3D.new()
	ball.radius = SnowGlobe.R * 1.28
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = ball
	q.collision_mask = 1
	var touched := {}
	for r: float in [ArchonMemory.ORBIT, ArchonMemory.NEAR]:
		for i in 48:
			for h: float in [-0.25, 0.25]:
				q.transform.origin = Vector3(cos(TAU * i / 48.0) * r, ArchonMemory.HIGH + h, sin(TAU * i / 48.0) * r)
				for hit in space.intersect_shape(q, 4):
					touched[(hit["collider"] as Node).name] = true
	_check(touched.is_empty(), "the ring meets no wall", str(touched.keys()))
	# From anywhere in the nave: how far to a place out of the wind, and out of the light.
	var front := ColdFront.new()
	front.extent = m.extent
	lvl.add_child(front)
	var eye := AttentionHead.new()
	eye.heading = m.heading
	lvl.add_child(eye)
	await _ticks(2)
	var free: Array[Vector3] = []
	var point := PhysicsPointQueryParameters3D.new()
	for x in range(-34, 35, 2):
		for z in range(-34, 35, 2):
			point.position = Vector3(x, 1.0, z)
			if space.intersect_point(point, 1).is_empty():
				free.append(Vector3(x, 0.05, z))
	for wind: Vector3 in [Vector3.RIGHT, Vector3.LEFT]:
		front.wind = wind
		_check_near(free, free.filter(func(p: Vector3) -> bool: return front.lee(p)), "a lee from the wind to %s" % wind, 25.0)
	_check_near(free, free.filter(func(p: Vector3) -> bool: return not eye.sees(p)), "shade", 25.0)
	front.queue_free()
	eye.queue_free()
	var p := GameState.primary_player() as CharacterBody3D
	p.global_position = Vector3(14, 0.1, 6)
	(p.get("hp") as Damageable).floor_health = 50.0
	_check(await _until(func() -> bool: return not m.running.is_empty(), 14.0), "ARCHON wakes and remembers", str(m.running))
	(p.get("hp") as Damageable).floor_health = 0.0
	get_tree().current_scene = self
	LevelIds.unload(lvl)
	await _for(0.3)

func _check_near(all: Array[Vector3], good: Array, what: String, most: float) -> void:
	var worst := 0.0
	var at := Vector3.ZERO
	for a in all:
		var d := INF
		for g: Vector3 in good:
			d = minf(d, a.distance_squared_to(g))
		if d > worst:
			worst = d
			at = a
	_check(sqrt(worst) <= most, "nobody in the nave is further than %d m from %s" % [int(most), what], "(%.0f m at (%d, %d))" % [sqrt(worst), int(at.x), int(at.z)])
