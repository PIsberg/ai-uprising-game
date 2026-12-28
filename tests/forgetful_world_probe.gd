extends Node
## Probe: the Construct (scripts/systems/forgetful_world.gd, level `guardrails`), with the real
## player's camera and the real level, its clock turned by hand: a view that leaves and comes back,
## [T], the noise, the three prompts and their odds, robots that are forgotten, hearts, the gates,
## two players, a checkpoint that has been dreamt away.
##   godot --headless --path . --audio-driver Dummy res://tests/forgetful_world_probe.tscn

const F := preload("res://scripts/systems/forgetful_field.gd")

var _fail: Array[String] = []
var _w: ForgetfulWorld
var _p: CharacterBody3D
var _hp: Damageable
var _unlocked := 0
var _tries := 90 # looks with nothing held for each prompt, and a third as many with two pieces

func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fail.append(what)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	seed(3)
	GameState.difficulty = GameState.Difficulty.NORMAL
	GameState.current_level_path = "res://scenes/levels/level_guardrails.tscn"
	var lvl := (load(GameState.current_level_path) as PackedScene).instantiate()
	add_child(lvl)
	for i in 10:
		await get_tree().process_frame
	GameState.set_state(GameState.State.PLAYING)
	_w = ForgetfulWorld.now
	_p = GameState.primary_player()
	_hp = _p.get("hp")
	_w.set_process(false)
	_w.set_physics_process(false)
	_w.field.rng.seed = 3
	_w._least = 1.0e6
	_p.set_physics_process(false)
	GameState.object_permanence.connect(func() -> void: _unlocked += 1)
	await _clear()

	_built(lvl)
	_flicker()
	await _away()
	await _holding()
	await _noise()
	_odds()
	await _prompts()
	await _robots()
	_hearts()
	await _two()
	await _back()
	await _gates()
	print("RESULT " + ("PASS" if _fail.is_empty() else "FAIL"))
	get_tree().quit(0 if _fail.is_empty() else 1)

# ---------- hands ----------

func _look(from: Vector3, to: Vector3) -> void:
	_p.global_position = from
	_p.velocity = Vector3.ZERO
	var cam: Camera3D = _p.get("camera")
	cam.look_at(to, Vector3.UP if absf((to - cam.global_position).normalized().y) < 0.99 else Vector3.BACK)

func _turn(secs: float) -> void:
	for i in ceili(secs / 0.05):
		_w._process(0.05)

func _cell(c: int, r: int) -> Vector3:
	return _w.centre(_w.field.at(c, r)) + Vector3(0, 0.26, 0)

func _sky(at: Vector3) -> void:
	_look(at, at + Vector3(0, 60, 1))

## Stares at the ground at `at`, then at the sky, then along `to`.
func _dream(at: Vector3, to: Vector3) -> void:
	_look(at, at + Vector3(0, -5, 0.01))
	_turn(1.0)
	_sky(at)
	_turn(0.5)
	_look(at, to)
	_turn(0.05)

func _clear() -> void:
	for n in find_children("*", "EnemySpawner", true, false): # the level's own as well: a cell under a robot is not made anew, and is missing from the odds
		n.queue_free()
	for n in get_tree().get_nodes_in_group("enemy"):
		n.queue_free()
	for i in 3:
		await get_tree().process_frame

func _put(i: int, kind: int, style: int) -> void:
	_w.field.kind[i] = kind
	_w.field.style[i] = style
	_w.field.depth[i] = 1
	_w.field.away[i] = 0.0
	_w._show(i)

# ---------- cases ----------

func _built(lvl: Node) -> void:
	var tasks := GameState.level_tasks.map(func(t: Dictionary) -> String: return t["id"])
	_check(tasks == ["meadow", "desert", "winter", "gate"], "three prompts and a gate (%s)" % [tasks])
	for p: Dictionary in _w.prompts:
		var goal: float = GameState.level_tasks.filter(func(t: Dictionary) -> bool: return t["id"] == p["id"])[0]["goal"]
		var i := _w.field.at(p["at"].x, p["at"].y)
		_check(is_equal_approx(goal, p["cells"]), "%s: the display counts to what the world asks for (%d)" % [p["id"], p["cells"]])
		_check(_w.field.real[i] == 1 and _w.field.style[i] == ForgetfulWorld.WORDS.find(p["style"]), "%s: one real piece of it" % p["id"])
	_check(_w.cell_at(_p.global_position) >= 0 and _w.field.real[_w.cell_at(_p.global_position)] == 1, "the player starts on something real")
	var far := lvl.find_children("NameTag", "Label3D", true, false).filter(func(l: Label3D) -> bool: return l.text == "GROUND TRUTH")
	_check(far.size() == 1 and (far[0] as Label3D).global_position.z > 100.0, "one thing past the noise that is nobody's dream")
	_check(get_tree().get_first_node_in_group("no_walkers") == _w, "a nemesis that walks stays away (nemesis_probe)")
	_check(_p.get_node_or_null("AdversarialPatch") != null and lvl.find_child("GenerativeZone*", true, false) == null, "a whole player, and nothing left of the old zone")

## A cell comes out of squares that change their colour 12 times a second, all over the view of who
## turns round: that has to go by the player's setting for flashes.
func _flicker() -> void:
	var was: float = GraphicsSettings.flash_intensity
	for much: float in [0.0, 0.4, 1.0]:
		GraphicsSettings.flash_intensity = much
		_turn(0.05)
		var off := _w._skins.filter(func(m: ShaderMaterial) -> bool: return m.get_shader_parameter("flash") != much)
		_check(off.is_empty() and _w._skins.size() >= 2, "flashes at %d%%: the noise flickers that much (%d of %d skins do not)" % [much * 100.0, off.size(), _w._skins.size()])
	GraphicsSettings.flash_intensity = was
	for path: String in ["res://shaders/latent_noise.gdshader", "res://shaders/dream_cell.gdshader"]:
		var code: String = (load(path) as Shader).code
		_check(code.count("floor(clock") == 1 and code.contains("step(0.001, flash) * floor(clock"), "%s: at 0 its squares stand still" % path.get_file())

func _away() -> void:
	_look(_cell(5, 1), Vector3(0, 1, 10))
	_turn(1.0)
	var before := _w.field.kind.duplicate()
	var looks := [_w.field.style.duplicate(), _w._born.duplicate()]
	_turn(4.0)
	_check(before == _w.field.kind and looks == [_w.field.style, _w._born], "nothing changes while it is looked at")
	var front := _w.field.at(5, 6)
	_check(_w._seen[front] == 1 and _w._seen[_w.field.at(5, 0)] == 0, "it knows what is in view and what is behind")
	_look(_cell(5, 1), Vector3(0, 1, -40))
	_turn(0.5)
	_check(_w._seen[front] == 0, "turned round, the other way is out of view")
	_look(_cell(5, 1), Vector3(0, 1, 10))
	_turn(0.05)
	var other := 0
	for i in before.size():
		other += int(before[i] != _w.field.kind[i] or _w._born[i] != looks[1][i])
	_check(other > 60, "and it is another place when one turns back (%d cells)" % other)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var wrong := 0
	for i in _w.field.kind.size(): # what is drawn is what is there
		var c := _w.centre(i)
		var hit := _w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(c + Vector3(0.9, 8, 0.9), c + Vector3(0.9, -0.3, 0.9), 1))
		var top := maxf((hit.get("position", Vector3.ZERO) as Vector3).y, 0.0)
		wrong += int(absf(top - ForgetfulWorld.HIGH[_w.field.kind[i]]) > 0.03)
	_check(wrong == 0, "every cell is as high as it is drawn (%d are not)" % wrong)

func _holding() -> void:
	var at := _cell(5, 1)
	var i := _w.field.at(5, 3)
	_put(i, F.FLOOR, F.LAB)
	_put(_w.field.at(5, 2), F.FLOOR, F.LAB) # nothing in the line of fire
	_look(at, _w.centre(i) + Vector3(0, 0.26, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_w.set_physics_process(true)
	Input.action_press(AdversarialPatch.ACTION)
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release(AdversarialPatch.ACTION)
	await get_tree().physics_frame
	_check(_w.field.held == ([i] as Array[int]), "[T] holds the cell one aims at (%s)" % [_w.field.held])
	_check(_p.get_node("AdversarialPatch").active == false, "and the patch stays in the pocket")
	_check(_w._pins[0].visible and _w._pins[0].position.distance_to(_w.centre(i)) < 0.4, "it has a frame round it")
	_w.set_physics_process(false)
	var style := _w.field.style[i]
	for k in 12:
		_look(at, Vector3(0, 1, -40))
		_turn(0.5)
		_look(at, Vector3(0, 1, 10))
		_turn(0.05)
	_check(_w.field.kind[i] == F.FLOOR and _w.field.style[i] == style, "a dozen times out of sight, and it is there")
	_put(_w.field.at(4, 3), F.NOISE, F.LAB)
	_check(_w.hold(_w.field.at(4, 3)) == "" and _w.hold(-1) == "", "there is nothing to hold in the noise")
	for c in [6, 7, 8]:
		_put(_w.field.at(c, 3), F.BLOCK, F.LAB)
		_w.hold(_w.field.at(c, 3))
	_check(_w.field.held.size() == 3 and not i in _w.field.held, "three at a time on NORMAL: the oldest goes")
	_check(_w._pins[2].visible and not _w._pins[3].visible and _w._pins[2].position.y > 1.2, "and the frames are where they are")
	for h in _w.field.held.duplicate():
		_w.hold(h)
	_check(_w.field.held.is_empty() and not _w._pins[0].visible, "asked for again, they are let go")

func _noise() -> void:
	var i := _w.field.at(5, 4)
	_put(i, F.NOISE, F.LAB)
	var c := _w.centre(i)
	_check(_w.in_noise(c) and not _w.in_noise(c + Vector3(0, 0.9, 0)), "feet in it burn, a jump over it does not")
	_put(i, F.FLOOR, F.LAB)
	_check(not _w.in_noise(_cell(5, 4)), "nor does a floor")
	_check(_w.in_noise(Vector3(30, 0.0, 0)) and _w.in_noise(Vector3(0, 0, -33)), "and there is nothing but noise round the field")
	_put(i, F.NOISE, F.LAB)
	_hp.floor_health = 0.0
	_hp.current_health = _hp.max_health
	_p.global_position = c
	_w._burn = 0.0
	_w.set_physics_process(true)
	var t0 := GameState.game_time()
	while GameState.game_time() - t0 < 1.6:
		_p.global_position = c
		await get_tree().physics_frame
	_w.set_physics_process(false)
	var lost := _hp.max_health - _hp.current_health
	_check(lost >= 10.0 and lost <= 30.0, "a second and a half in it costs %.0f HP" % lost)
	_hp.current_health = _hp.max_health

## The goals of the prompts are set by these. Of 500 tries each, looking alone did for grass in 11%,
## for sand in 0.2% and for snow in none, two held pieces in 100, 68 and 63%. The bounds are where
## honest odds fail once in 20 000 draws (90 looks that all miss the grass: 0.888^90).
func _odds() -> void:
	for k in 3:
		var p: Dictionary = _w.prompts[k]
		var at := _cell(p["at"].x, p["at"].y)
		var along := at + Vector3(0, 0.4, 14.0 if p["at"].y < 9 else -14.0)
		var s := ForgetfulWorld.WORDS.find(p["style"])
		var got := [0, 0]
		for held in [0, 2]:
			for t in (_tries if held == 0 else _tries / 3):
				_blank()
				for h in held + 1:
					_dream_by_hand(at, along + Vector3([-4.0, 4.0, 0.0][h % 3], 0, 0))
					if h < held:
						_hold_far(at, s)
				got[int(held > 0)] += int(_w.in_sight(s) >= int(p["cells"]))
		print("       %s: %d of %d with nothing held, %d of %d with two" % [p["id"], got[0], _tries, got[1], _tries / 3])
		_check(got[1] >= 8, "%s can be done by who holds two pieces" % p["id"])
		if k == 0:
			_check(got[0] >= 1, "the first can be done by looking alone")
		else:
			_check(got[0] <= 4, "%s cannot, not by looking alone" % p["id"])
	for h in _w.field.held.duplicate():
		_w.hold(h)

## As if nothing had been looked at yet. Without it a try starts from what the last one left round the
## feet, walls breed walls, and the same 60 tries came to 30 or to 46.
func _blank() -> void:
	var f := _w.field
	for h in f.held.duplicate():
		f.let_go(h)
	for i in f.kind.size():
		if f.real[i] == 0:
			f.kind[i] = F.NOISE
			f.depth[i] = F.DEEPEST
			f.away[i] = 99.0
	f.gaze_kind = PackedFloat32Array([0, 1, 0, 0, 0])
	f.gaze_style = PackedFloat32Array([1, 0, 0, 0])
	f.gaze_noise = 0.0

## Only the looking, without prompts, robots or gates.
func _dream_by_hand(at: Vector3, to: Vector3) -> void:
	var me: Array[Node3D] = [_p]
	_look(at, at + Vector3(0, -5, 0.01))
	for i in 16:
		_w.look(me, 0.05)
	_sky(at)
	for i in 10:
		_w.look(me, 0.05)
	_look(at, to)
	_w.look(me, 0.05)

func _hold_far(at: Vector3, s: int) -> void:
	var best := -1
	for i in _w._seen.size():
		if _w._seen[i] == 1 and _w.field.style[i] == s and _w.field.kind[i] != F.NOISE and not _w.field.fixed(i):
			var d := _w.centre(i).distance_to(at)
			if d > 6.0 and d < 17.0 and (best < 0 or d > _w.centre(best).distance_to(at)):
				best = i
	if best >= 0:
		_w.field.hold(best, 9)

func _prompts() -> void:
	_check(_w.step == 0 and not GameState.is_task_done("meadow"), "nothing is done yet")
	_fill(F.SAND, 40)
	_turn(1.5)
	_check(not GameState.is_task_done("desert") and not GameState.is_task_done("meadow"), "sand does not answer a prompt for grass")
	for k in 3:
		var p: Dictionary = _w.prompts[k]
		var s := ForgetfulWorld.WORDS.find(p["style"])
		_check(_w._signs[k].is_in_group("objective"), "%s: its picture is what the marker points to" % p["id"])
		_fill(s, int(p["cells"]) - 1)
		_turn(1.5)
		_check(not GameState.is_task_done(p["id"]), "%s: %d cells are one short" % [p["id"], _w.in_sight(s)])
		_fill(s, int(p["cells"]))
		_turn(0.4)
		_check(not GameState.is_task_done(p["id"]), "%s: a glimpse is not a view" % p["id"])
		_turn(0.6)
		_check(GameState.is_task_done(p["id"]), "%s: %d are enough" % [p["id"], _w.in_sight(s)])
		var called := _w.find_children("*", "EnemySpawner", true, false).filter(func(n: Node) -> bool: return not n.is_queued_for_deletion()).size()
		_check(called == (ForgetfulWorld.WAVES[k] as Array).size(), "%s: and %d robots come" % [p["id"], called])
		await _clear()
		_turn(0.15)
	_check(_w.step == 3 and _w.gates.size() == 3, "then three gates stand there")

## A view with exactly so many cells of a style; the rest of it is noise.
func _fill(s: int, n: int) -> void:
	_look(_cell(5, 1), Vector3(0, 1, 10))
	_turn(0.05)
	var here := _w.in_sight(s)
	for i in _w._seen.size():
		if _w._seen[i] == 0 or _w.field.real[i] == 1:
			continue
		if _w.field.kind[i] != F.NOISE and _w.field.style[i] == s:
			here -= 1
		_put(i, F.NOISE, F.LAB)
	for i in _w._seen.size():
		if here >= n:
			break
		if _w._seen[i] == 1 and _w.field.real[i] == 0:
			_put(i, F.FLOOR, s)
			here += 1

func _robot(type: String, at: Vector3) -> EnemyBase:
	var e := LevelBuilder.enemy_scene(type).instantiate() as EnemyBase
	add_child(e)
	e.global_position = at
	e.set_physics_process(false)
	return e

func _robots() -> void:
	for g in _w.gates:
		g.queue_free()
	_w.gates.clear()
	var task := _w.gate_task
	_w.gate_task = "" # they come later
	var at := _cell(5, 1)
	var there := _cell(5, 5) + Vector3(0, 3, 0)
	var e := _robot("drone", there)
	await get_tree().process_frame
	await get_tree().process_frame
	var full := e.hp.max_health
	e.hp.apply_damage(full * 0.5, _p)
	_look(at, there)
	_turn(6.0)
	_check(e.hp.current_health < full * 0.8, "a robot in view stays as it was shot")
	_look(at, Vector3(0, 1, -40))
	_turn(2.8)
	_look(at, there)
	_turn(0.2)
	_check(e.hp.current_health < full * 0.8, "it is not forgotten in three seconds")
	_look(at, Vector3(0, 1, -40))
	_turn(3.8)
	_check(is_equal_approx(e.hp.current_health, e.hp.max_health), "in four it is, and then it is whole again")
	_turn(8.0)
	_check(_w._robots[e.get_instance_id()]["times"] == 1, "who is not seen again is not forgotten again")
	var score := GameState.score
	var kills := GameState.kills
	for i in 2:
		_look(at, there)
		_turn(0.2)
		_look(at, Vector3(0, 1, -40))
		_turn(3.8)
	_check(e.is_queued_for_deletion() and _w.turned == 1 and _w._sheep.size() == 1, "the third time there never was a robot")
	_check(GameState.score > score and GameState.kills == kills, "that is points, and no kill")
	var s: Node3D = _w._sheep[0]["node"]
	_check(Vector2(s.position.x - there.x, s.position.z - there.z).length() < 3.0 and _w.field.kind[_w.cell_at(s.position)] != F.NOISE \
			and is_equal_approx(s.position.y, ForgetfulWorld.HIGH[_w.field.kind[_w.cell_at(s.position)]]), "a sheep stands where it was, on something")
	var gifts := get_tree().get_nodes_in_group("pickup").filter(func(n: Node3D) -> bool: return n.global_position.distance_to(s.global_position) < 3.0)
	_check(gifts.size() == 1, "with something to pick up beside it")
	var over := _w.field.at(8, 4)
	_put(over, F.NOISE, F.LAB)
	var loot := LevelBuilder.pickup_scene("ammo").instantiate() as Node3D
	add_child(loot)
	loot.global_position = _w.centre(over) + Vector3(0, 0.6, 0)
	_look(at, Vector3(0, 1, 10))
	_turn(0.15)
	_check(_w.fixed_floor(over), "what is dropped over the noise brings a floor with it")
	var since: float = _w._born[over]
	for i in 4:
		_look(at, Vector3(0, 1, -40))
		_turn(0.5)
		_look(at, Vector3(0, 1, 10))
		_turn(0.15)
	_check(_w.fixed_floor(over) and _w._born[over] == since, "the same one while it lies there: nothing grows over it")
	loot.queue_free()
	await get_tree().process_frame
	for i in 2:
		var o := _robot("seeker", there + Vector3(4 * i - 2, 0, 0))
		await get_tree().process_frame
		_w._forget(o, 3)
	_check(_unlocked == 1, "three of them are an achievement")
	var boss := _robot("brute", there)
	await get_tree().process_frame
	boss._health_mult = 50.0
	_look(at, there)
	_turn(0.2)
	_look(at, Vector3(0, 1, -40))
	_turn(4.5)
	_check(not _w._robots.has(boss.get_instance_id()), "nobody forgets a boss")
	boss.queue_free()
	_w.gate_task = task
	await _clear()

func _hearts() -> void:
	var i := _w.field.at(4, 3)
	_put(i, F.AID, F.LAB)
	_hp.current_health = _hp.max_health
	_p.global_position = _cell(4, 3)
	_turn(0.15)
	_check(_w.field.kind[i] == F.AID, "a heart stays there for who needs it")
	_hp.current_health = 40.0
	_turn(0.15)
	_check(is_equal_approx(_hp.current_health, 40.0 + ForgetfulWorld.HEALS) and _w.field.kind[i] == F.FLOOR, "and heals once")
	_hp.current_health = _hp.max_health
	var seen := [0, 0]
	for run in 2:
		for t in 12:
			_put(i, F.AID if run == 1 else F.FLOOR, F.LAB)
			_look(_cell(4, 3) + Vector3(0, 0, -4), _w.centre(i))
			_turn(1.0)
			_sky(_cell(4, 3) + Vector3(0, 0, -4))
			_turn(0.5)
			_look(_cell(4, 3) + Vector3(0, 0, -4), Vector3(0, 1, 10))
			_w.look([_p] as Array[Node3D], 0.05)
			for j in _w._seen.size():
				seen[run] += int(_w._seen[j] == 1 and _w.field.kind[j] == F.AID)
	_check(seen[1] > seen[0] * 3, "who stares at a heart gets hearts (%d for %d)" % [seen[1], seen[0]])
	_hp.current_health = _hp.max_health

func _two() -> void:
	var at := _cell(5, 1)
	var other := Camera3D.new() # a second pair of eyes, that looks the other way
	add_child(other)
	var them := Node3D.new()
	them.set_script(preload("res://tests/forgetful_eyes.gd"))
	them.camera = other
	add_child(them)
	them.global_position = _cell(5, 1)
	other.global_position = _cell(5, 1) + Vector3(0, 1.6, 0)
	other.look_at(Vector3(0, 1, 10))
	other.fov = 85.0
	_look(at, Vector3(0, 1, 10))
	_w.look([_p, them] as Array[Node3D], 0.05)
	var before := _w._born.duplicate()
	_look(at, Vector3(0, 1, -40))
	for i in 20:
		_w.look([_p, them] as Array[Node3D], 0.05)
	_look(at, Vector3(0, 1, 10))
	_w.look([_p, them] as Array[Node3D], 0.05)
	_check(before == _w._born, "what one of two still looks at stays for both")
	them.queue_free()
	other.queue_free()
	await get_tree().process_frame

func _back() -> void:
	_look(_cell(6, 6), Vector3(0, 1, 20))
	_put(_w.field.at(6, 6), F.FLOOR, F.LAB)
	GameState.set_checkpoint()
	_look(_cell(5, 1), Vector3(0, 1, -40))
	_turn(0.5)
	_put(_w.field.at(6, 6), F.WALL, F.LAB)
	_hp.apply_damage(1.0e5, null)
	await get_tree().process_frame
	_turn(0.1)
	_check(not _hp.is_alive(), "dead")
	GameState.respawn_at_checkpoint()
	_turn(0.05)
	_check(_hp.is_alive() and _w.cell_at(_p.global_position) == _w.field.at(6, 6) and _w.fixed_floor(_w.field.at(6, 6)), "back at the checkpoint there is a floor, whatever was dreamt there")
	_p.set_physics_process(false)

func _gates() -> void:
	_turn(0.15)
	_check(_w.gates.size() == 3, "the gates are back")
	var real: ForgetfulWorld.Gate = _w.gates.filter(func(g: ForgetfulWorld.Gate) -> bool: return g.real)[0]
	var slots := func() -> Array: return _w.gates.map(func(g: ForgetfulWorld.Gate) -> int: return g.slot)
	var at := _cell(5, 9)
	_look(at, Vector3(0, 1.5, 24))
	_turn(0.3)
	var was: Array = slots.call()
	_turn(3.0)
	_check(slots.call() == was, "watched, they stand")
	var moved := 0
	var stood := true
	var apart := true
	for i in 12:
		var home := real.slot
		_look(at, Vector3(0, 1, -40))
		_turn(0.8)
		_look(at, Vector3(0, 1.5, 24))
		_turn(0.2)
		stood = stood and real.slot == home
		var now: Array = slots.call()
		apart = apart and now[0] != now[1] and now[1] != now[2] and now[0] != now[2]
		moved += int(now != was)
		was = now
	_check(stood and moved >= 9, "looked away from, the false ones are elsewhere (%d of 12 times) and the real one is not" % moved)
	_check(apart, "and never two in one place")
	var dead: ForgetfulWorld.Gate = _w.gates.filter(func(g: ForgetfulWorld.Gate) -> bool: return not g.real)[0]
	_look(dead.global_position + Vector3(0, 0, -0.4), dead.global_position + Vector3(0, 1, 5))
	_hp.current_health = _hp.max_health
	_hp.invulnerable = false
	_p.set("_invuln", 0.0)
	var here := dead.global_position
	_turn(0.1)
	_check(_hp.current_health < _hp.max_health - 5.0, "through a false one: %.0f HP" % (_hp.max_health - _hp.current_health))
	_check(not GameState.is_task_done("gate") and _w.gates.all(func(g: ForgetfulWorld.Gate) -> bool: return g.global_position.distance_to(here) > 1.0), "and all three are somewhere else")
	_check(_w.find_children("*", "EnemySpawner", true, false).size() == 2, "and two robots come")
	_look(real.global_position + Vector3(0, 0, -0.4), real.global_position + Vector3(0, 1, 5))
	_turn(0.1)
	_check(GameState.is_task_done("gate") and _w.gates.is_empty(), "through the real one, and that was it")
	await _clear()
