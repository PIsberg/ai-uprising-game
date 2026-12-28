extends Node3D
## The RUNAROUND event measured. On a bare floor two ANDROIDs shoot at a player who runs from side to
## side and gets 6 health a second back, all through the event, and
##   waits     takes no notice of it
##   orders    hits the horn three times
##   steps in  runs into the pool and stays until it is pulled out
##   fights    takes no notice of it either, but shoots back (45 a second), at robots that can fall
## How it ended, what the pool cost, and what the robots did to the player in a second, before and with
## SPD-13 beside them. Then 12 levels: how many places have room and what the search costs. Fails if
## it comes to somebody who is not dying and whom the pool has not touched, and on NORMAL if an ordinary
## fight brings it, if stepping in does not or costs more than half of their health, or if SPD-13 beside
## them is worth less than a quarter of the harm.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/runaround_playtest.tscn -- [runs=8] [tier=1] [bots] [levels=gpt,desert]

const LevelIds := preload("res://tests/level_ids.gd")
const PLAYER := preload("res://scenes/player/player.tscn")
const TIERS := ["EASY", "NORMAL", "HARD"]

var runs := 8
var tiers: Array[int] = [0, 1, 2]
var _levels: PackedStringArray = ["gpt", "desert", "grok", "claude", "uplink", "frostbreak", "suburb", "mistral", "neon", "assembly", "titan", "sublevel"]
var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _rng := RandomNumberGenerator.new()
var _lost := 0.0       ## health, to anything
var _pool := 0.0       ## and of that to the pool
var _deaths := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("runs="):
			runs = int(a.substr(5))
		elif a.begins_with("tier="):
			tiers = [int(a.substr(5))]
		elif a.begins_with("levels="):
			_levels = a.substr(7).split(",")
		elif a == "bots":
			_levels = []
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameState._event_cd = 1.0e9
	GameState.set_state(GameState.State.PLAYING)
	var rig := Node3D.new()
	add_child(rig)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(200, 1, 200)
	cs.shape = bs
	body.add_child(cs)
	body.position.y = -0.5
	rig.add_child(body)
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([Vector3(-99, 0, -99), Vector3(-99, 0, 99), Vector3(99, 0, 99), Vector3(99, 0, -99)])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	rig.add_child(region)
	_p = PLAYER.instantiate()
	rig.add_child(_p)
	_hp = _p.get("hp")
	_hp.floor_health = 1.0
	_hp.damaged.connect(func(amount: float, source: Node) -> void:
		_lost += amount
		if source is Runaround:
			_pool += amount)
	await _frames(30)
	for t in tiers:
		for how: String in ["waits", "orders", "steps in", "fights"]:
			await _kind(t, how)
	rig.queue_free()
	await _frames(3)
	if not _levels.is_empty():
		await _tour()
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

## With the keys: robots lead and miss by how fast a player goes, and one that is put somewhere stands still.
func _go(dir: Vector3) -> void:
	var by := _p.global_basis.inverse() * dir
	for k: Array in [["move_right", by.x], ["move_left", -by.x], ["move_back", by.z], ["move_forward", -by.z]]:
		if k[1] > 0.3:
			Input.action_press(k[0], clampf(k[1], 0.0, 1.0))
		else:
			Input.action_release(k[0])

## The nearest of them, SPD-13 as well once it is one of them.
func _shoot(amount: float) -> void:
	var near: EnemyBase = null
	for e in get_tree().get_nodes_in_group("enemy"):
		var b := e as EnemyBase
		if b != null and not b.hijacked and b.hp.is_alive() and (near == null
				or b.global_position.distance_to(_p.global_position) < near.global_position.distance_to(_p.global_position)):
			near = b
	if near != null:
		near.hp.apply_damage(amount, _p)

func _kind(tier: int, how: String) -> void:
	GameState.difficulty = tier
	var ends := {}
	var cost := 0.0
	var before := Vector2.ZERO ## health lost to robots, s
	var guarded := Vector2.ZERO
	var fell := 0
	var came := 0              ## to somebody whom the pool had done nothing
	var best := 0.0            ## the most health that one of them had
	for run in runs:
		seed(100 * tier + run)
		_rng.seed = 100 * tier + run
		_p.global_position = Vector3(0, 0.05, 0)
		_p.velocity = Vector3.ZERO
		_p.rotation.y = PI # towards them; the pool lies the same way
		_hp.current_health = _hp.max_health
		_pool = 0.0
		_lost = 0.0
		_mark = 0.0
		for i in 2:
			var e := LevelBuilder.enemy_scene("android").instantiate() as EnemyBase
			e.position = Vector3(-7.0 + 14.0 * i, 0.1, 22.0)
			add_child(e)
			if how != "fights":
				e.hp.floor_health = 1.0 # SPD-13 shoots them too: the same two all through
		var r := GameState._event_runaround()
		var end := [""]
		r.ended.connect(func(h: String) -> void: end[0] = h)
		var side := 1.0
		var turn := 0.0
		var saved := false
		var gun := 1.0
		for i in 60 * 100:
			await get_tree().physics_frame
			var was := _lost - _pool
			if end[0] != "":
				break
			_hp.current_health = minf(_hp.max_health, _hp.current_health + 6.0 / 60.0) # med-kits, cover
			if _hp.current_health <= 1.0:
				fell += 1
				_hp.current_health = _hp.max_health
			turn -= 1.0 / 60.0
			if turn <= 0.0:
				turn = _rng.randf_range(0.6, 1.3)
				side = -side
			var dir := Vector3(side, 0, 0)
			if how == "steps in" and r.ph == Runaround.Ph.ROUND and i > 180:
				var to := r.global_position + Vector3(1.0, 0, 0) - _p.global_position
				to.y = 0.0
				dir = to.normalized() if to.length() > 0.3 else Vector3.ZERO
			elif absf(_p.global_position.x) > 8.0:
				dir.x = -signf(_p.global_position.x)
			if r.ph == Runaround.Ph.SAVE and not saved:
				saved = true
				if _pool == 0.0:
					came += 1
					best = maxf(best, _hp.current_health / _hp.max_health)
			gun -= 1.0 / 60.0
			if how == "fights" and gun <= 0.0:
				gun = 0.15
				_shoot(45.0 * 0.15)
			if how == "orders" and i > 180 and r.ph == Runaround.Ph.ROUND:
				r.order()
			_go(dir)
			if r.ph == Runaround.Ph.ROUND:
				before += Vector2(0, 1.0 / 60.0)
			elif r.ph == Runaround.Ph.GUARD:
				guarded += Vector2(0, 1.0 / 60.0)
			if r.ph == Runaround.Ph.ROUND:
				before.x += was - _mark
			elif r.ph == Runaround.Ph.GUARD:
				guarded.x += was - _mark
			_mark = was
		var name: String = end[0] if end[0] != "" else "open"
		if name == "dead" and r.how == "dead" and r._t > 0.0 and guarded.y > 0.0:
			name = "fell beside them"
		ends[name] = int(ends.get(name, 0)) + 1
		cost += _pool
		_go(Vector3.ZERO)
		r.queue_free()
		for g: String in ["enemy", "enemy_phased", "pickup"]:
			for n in get_tree().get_nodes_in_group(g):
				n.queue_free()
		await _frames(5)
	var b := before.x / maxf(0.01, before.y)
	var g := guarded.x / maxf(0.01, guarded.y)
	if came > 0:
		print("       it came %d times to somebody the pool had not touched, with %.0f %% left at most" % [came, 100.0 * best])
	if best > Runaround.DYING + 0.02:
		_fails.append("%s, %s: it came to somebody with %.0f %% left" % [TIERS[tier], how, 100.0 * best])
	print("%-6s %-8s %s after %4.1f s, the pool cost %2.0f, robots %4.1f a second%s, down %d times" % [TIERS[tier], how, ends, before.y / runs, cost / runs, b,
			", with SPD-13 %4.1f for %2.0f s" % [g, guarded.y / runs] if guarded.y > 1.0 else "", fell])
	if tier != 1:
		return
	match how:
		"fights":
			if came * 3 > runs:
				_fails.append("an ordinary fight breaks the tie by itself: %d of %d" % [came, runs])
		"orders":
			if int(ends.get("second", 0)) < runs - 1:
				_fails.append("three orders do not send it in: %s" % ends)
		"steps in":
			if ends.has("none") or ends.has("second") or ends.has("third") or ends.has("open"):
				_fails.append("stepping in does not break the tie: %s" % ends)
			if cost / runs > 50.0:
				_fails.append("the pool costs %.0f" % (cost / runs))
			if g > b * 0.75:
				_fails.append("SPD-13 is no help: %.1f a second without, %.1f with it" % [b, g])

var _mark := 0.0

func _tour() -> void:
	GameState.difficulty = 1
	var all := 0
	var fit := 0
	for id in _levels:
		var lvl := (load("res://scenes/levels/level_%s.tscn" % id) as PackedScene).instantiate()
		add_child(lvl)
		await _frames(40)
		var p := GameState.primary_player() as CharacterBody3D
		var world := p.get_world_3d()
		var got := 0
		var n := 0
		var most := 0
		for at in LevelIds.places(world, p.global_position, 24):
			n += 1
			var t0 := Time.get_ticks_usec()
			var s := Runaround.find(world, at, Vector3.FORWARD.rotated(Vector3.UP, n * 1.7))
			most = maxi(most, Time.get_ticks_usec() - t0)
			got += int(not s.is_empty())
		all += n
		fit += got
		print("%-11s room at %2d of %2d places, %.1f ms at most" % [id, got, n, most / 1000.0])
		LevelIds.unload(lvl)
		await _frames(5)
	print("%d of %d places have room" % [fit, all])
	if fit < all * 0.35:
		_fails.append("few places have room: %d of %d" % [fit, all])
