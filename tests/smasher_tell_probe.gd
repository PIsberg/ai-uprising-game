extends Node3D
## Probe: a close swing shows on the floor where it will land (#369, #73).
## BEHEMOTH-X rears a claw overhead before its smash, and it stands 10 m tall:
## measured with the player's own camera at the default 85 degrees, looking level,
## 0 % of the raised claw is on screen from 4 m away and 7 % from 6 m, inside the
## smash's 9 m reach. The claw rake and MANUS's sweep had no more than a glow.
## Each now lights its zone (StrikeZone).
##
## The zone is held to the blow itself: a stand-in player is put at 24 spots
## around the boss, the blow is dealt, and every spot it hurts must be inside the
## zone and every spot it spares outside (0.4 m of grace at the edge). It must be
## on the player's screen when the arm is not, turn with the boss while it tracks,
## stand for the wind-up and no longer, and go out with an EMP, as the slam's ring
## must, which used to fill to the end over a blow that never came. A robot freed
## in its wind-up takes the zone with it.
##   godot --headless --path . --audio-driver Dummy res://tests/smasher_tell_probe.tscn

const FOV := 85.0 ## the default setting

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	GameState.difficulty = GameState.Difficulty.NORMAL
	_floor()
	var smasher := _boss("smasher", Vector3(0, 0.05, 0))
	var manus := _boss("manus", Vector3(200, 0.05, 0))
	var p := _player()
	await _ticks(30)
	for e: EnemyBase in [smasher, manus]:
		for k in ["_wake", "_entrance"]:
			if k in e:
				e.set(k, 0.0)
		e.set("preview", false)
		e.hp.invulnerable = false
	await _on_screen(smasher)
	await _swing(smasher, p, "smash", "_begin_smash", "_do_smash")
	await _swing(manus, p, "sweep", "_begin_sweep", "_do_sweep")
	await _rake(smasher, p)
	for c in [[smasher, "smash", "_begin_smash"], [smasher, "rake", "_begin_rake"], [smasher, "slam", "_begin_slam"],
			[manus, "sweep", "_begin_sweep"], [manus, "slam", "_begin_slam"], [manus, "eruption", "_begin_spike"]]:
		await _emp(c[0], p, c[1], c[2])
	smasher.call("_begin_smash")
	await _ticks(2)
	var lit := _zone() != null # asked now: a freed zone reads as null
	smasher.queue_free()
	await _ticks(4)
	_check("a boss that is gone leaves no zone", lit and _zone() == null)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## The raised claw against the zone, on a player's screen.
func _on_screen(e: EnemyBase) -> void:
	var cam := Camera3D.new()
	cam.fov = FOV
	add_child(cam)
	cam.make_current()
	for d: float in [4.0, 6.0]:
		cam.global_position = Vector3(0, 1.65, -d)
		cam.look_at(Vector3(0, 1.65, 0))
		_clear()
		e.call("_begin_smash")
		for i in 20: # the claw is up; the wind-up itself is held
			e.call("_tick_limbs", 1.0 / 60.0)
		await get_tree().process_frame
		var arm := e.find_child("ArmP", true, false) as MeshInstance3D
		if PartRig.mean(PartRig.body_points(e, arm)).x < 0.0:
			arm = e.find_child("ArmN", true, false) as MeshInstance3D
		var claw := PackedVector3Array()
		for q in PartRig.body_points(e, arm):
			claw.append(e.global_transform * q)
		var z := _zone()
		var lit := PackedVector3Array()
		if z != null:
			for i in 200: # spots all over it
				var a := deg_to_rad(float(e.get("smash_arc_deg")) * (float(i % 20) / 19.0 - 0.5))
				var r := float(e.get("smash_range")) * float(i / 20 + 1) / 10.0
				lit.append(z.global_transform * Vector3(sin(a) * r, 0, -cos(a) * r))
		print("  looking level from %.0f m: %.0f %% of the raised claw on screen, %.0f %% of the zone" % [d, _seen(cam, claw) * 100.0, _seen(cam, lit) * 100.0])
		_check("from %.0f m the smash shows on a level screen" % d, _seen(cam, lit) > 0.1)
		e.set("_smash_windup_t", 0.0)
	cam.queue_free()

func _seen(cam: Camera3D, pts: PackedVector3Array) -> float:
	var n := 0
	var size := get_viewport().get_visible_rect().size
	for w in pts:
		if cam.is_position_behind(w):
			continue
		# the headless window is square: hold the points to 16:9 at the same height
		var s := (cam.unproject_position(w) - size * 0.5) / size.y
		if absf(s.y) <= 0.5 and absf(s.x) <= 0.5 * 16.0 / 9.0:
			n += 1
	return float(n) / maxf(pts.size(), 1.0)

## A frontal swing: the zone against what the blow hurts, all the way round.
func _swing(e: EnemyBase, p: CharacterBody3D, name_: String, begin: String, deal: String) -> void:
	_clear()
	e.rotation.y = 0.0
	p.global_position = e.global_position + Vector3(0, 0, -5)
	e.target = p
	e.call(begin)
	await _ticks(2)
	var z := _zone()
	_check("%s: its zone is on the floor" % name_, z != null and absf(z.global_position.y) < 0.15)
	if z == null:
		return
	var wrong := 0
	var hurt := 0
	var php := p.get_node("Damageable") as Damageable
	for i in 24:
		var a := TAU * i / 24.0 + 0.05
		var r: float = [3.0, 6.0, 8.4, 11.0][i % 4]
		p.global_position = e.global_position + Vector3(sin(a) * r, 0, -cos(a) * r)
		php.current_health = 1e8
		e.call(deal)
		var hit := php.current_health < 1e8
		hurt += int(hit)
		if hit != z.covers(p.global_position) and hit != z.covers(p.global_position, 0.4 if hit else -0.4):
			wrong += 1
	_check("%s: the zone is where it hurts" % name_, wrong == 0 and hurt > 0, "%d of 24 spots wrong, %d hurt" % [wrong, hurt])
	# it tracks: a target off to the side turns the boss, and the zone with it
	p.global_position = e.global_position + Vector3(6, 0, 0)
	await _ticks(8)
	z = _zone()
	var off := 99.0
	if z != null:
		off = rad_to_deg((-z.global_basis.z).angle_to(-e.global_basis.z))
	_check("%s: the zone turns with the boss" % name_, off < 3.0 and absf(e.rotation.y) > 0.05, "%.1f degrees apart, turned %.0f" % [off, rad_to_deg(e.rotation.y)])
	# the bookkeeping: up for the wind-up, gone after it
	_clear()
	e.call(begin)
	var t := 0.0
	while _zone() != null and t < 3.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	var wind: float = float(e.call("_windup", e.get("%s_windup" % name_)))
	_check("%s: the zone stands for the wind-up" % name_, t >= wind - 0.05 and t <= wind + 0.35, "%.2f s, wind-up %.2f s" % [t, wind])
	e.rotation.y = 0.0

## The rake: every spot its lunge catches a player in is inside the lane.
func _rake(e: EnemyBase, p: CharacterBody3D) -> void:
	var php := p.get_node("Damageable") as Damageable
	var home := e.global_position
	var caught := 0
	var wrong := PackedStringArray()
	for at: Vector3 in [Vector3(0, 0, -11), Vector3(2.4, 0, -11), Vector3(-2.4, 0, -11), Vector3(0, 0, -17), Vector3(6, 0, -9), Vector3(0, 0, 6)]:
		_clear()
		e.global_position = home
		e.velocity = Vector3.ZERO
		e.rotation.y = 0.0
		p.global_position = home + Vector3(0, 0, -11) # what it aims at
		e.target = p
		e.set("_rake_cd", 0.0)
		e.call("_begin_rake")
		await _ticks(6)
		var z := _zone()
		if z == null:
			_check("rake: its lane is on the floor", false)
			return
		while float(e.get("_rake_windup_t")) > 0.0:
			await get_tree().physics_frame
		var inside := z.covers(home + at, 0.3)
		php.current_health = 1e8
		p.global_position = home + at # moved the tick it launches
		while float(e.get("_rake_lunge_t")) > 0.0:
			await get_tree().physics_frame
		var hit := php.current_health < 1e8
		caught += int(hit)
		if hit != inside:
			wrong.append("%s %s" % [at, "hit outside it" if hit else "spared inside it"])
		await _ticks(4)
	_check("rake: the lane is where it catches you", wrong.is_empty() and caught >= 3, "%d of 6 caught; %s" % [caught, ", ".join(wrong)])
	e.global_position = home

## An EMP takes the warning with the blow.
func _emp(e: EnemyBase, p: CharacterBody3D, name_: String, begin: String) -> void:
	_clear()
	var who := String(e.get("boss_name"))
	e.set("_harden_t", 0.0) # each case is a rested boss: a stun hardens it against the next (boss_emp_probe)
	e.rotation.y = 0.0
	e.velocity = Vector3.ZERO
	p.global_position = e.global_position + Vector3(0, 0, -12)
	e.target = p
	var before := get_children()
	e.call(begin)
	await _ticks(3)
	var marks: Array[Node] = []
	for c in get_children():
		if not before.has(c) and c is StrikeZone:
			marks.append(c)
	e.emp_disable(0.5)
	await _ticks(4)
	var left := 0
	for m in marks:
		left += int(is_instance_valid(m) and not m.is_queued_for_deletion())
	_check("%s %s: an EMP puts the warning out" % [who, name_], marks.size() > 0 and left == 0, "%d of %d left" % [left, marks.size()])
	await _ticks(60)

func _zone() -> StrikeZone:
	for n in get_tree().get_nodes_in_group("strike_zone"):
		if not n.is_queued_for_deletion():
			return n as StrikeZone
	return null

func _clear() -> void:
	for n in get_tree().get_nodes_in_group("strike_zone"):
		n.free()

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## Idle on the spot: the probe begins every blow itself.
func _boss(scene: String, at: Vector3) -> EnemyBase:
	var e: EnemyBase = (load("res://scenes/enemies/%s.tscn" % scene) as PackedScene).instantiate()
	e.set("preview", true)
	e.position = at
	add_child(e)
	e.set_physics_process(true)
	for cd in ["_smash_cd", "_slam_cd", "_rake_cd", "_sweep_cd", "_grab_cd", "_spike_cd"]:
		if cd in e:
			e.set(cd, 1e6)
	e.set("charge_speed", 0.0)
	return e

func _player() -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.add_to_group("player")
	p.collision_layer = 0 # the lunge is not to be stopped by the body it is tried on
	var hp := Damageable.new()
	hp.name = "Damageable"
	hp.max_health = 1e8
	p.add_child(hp)
	add_child(p)
	hp.current_health = 1e8
	return p

func _floor() -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600, 1, 200)
	cs.shape = box
	sb.add_child(cs)
	add_child(sb)
	sb.global_position = Vector3.DOWN * 0.5
