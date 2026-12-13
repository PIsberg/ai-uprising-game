extends Node3D
## Probe: what a SW-7 Swarm SALVO does on target (#537). salvo_fire_probe
## counts rounds and times them; #537 asks whether the burst deletes bosses and
## whether the player catches their own splash up close. With the real gun and
## real bosses (AI off, collision on), one press on a full magazine:
##   - into a COLOSSUS and an OVERSEER 12 m away, each where it fights (the
##     OVERSEER's hull 13 m up): it hits, and stays under SALVO_BOSS_CAP of the
##     boss's health (prints the damage and the share). The OVERSEER took 0:
##     homing steered to its origin + 0.6 m, 6.5 m under the hull (#537);
##   - into a wall 1.5 m in front, with a stand-in player (layer 2, Damageable)
##     beside the camera: the stand-in takes nothing.
##   godot --headless --path . --audio-driver Dummy res://tests/salvo_boss_probe.tscn

const GUN := "res://scenes/weapons/swarm.tscn"
const BOSSES := {"COLOSSUS": "res://scenes/enemies/colossus.tscn", "OVERSEER": "res://scenes/enemies/overseer.tscn"}
const SALVO_BOSS_CAP := 0.5 ## one salvo must not take half a boss

var ok := true
var w: Weapon
var cam: Camera3D
var alt := false
var clock := 0.0

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _process(delta: float) -> void:
	clock += delta
	if w == null:
		return
	w.try_alt_fire(alt, delta, cam, null)
	w.try_fire(false, false, cam, null)

func _wait(sec: float) -> void:
	var until := clock + sec
	while clock < until:
		await get_tree().process_frame

func _box(size: Vector3, pos: Vector3, layer: int) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	add_child(b)
	b.global_position = pos
	return b

func _salvo() -> void:
	w._reloading = false
	w._cooldown = 0.0
	w.mag = w.data.mag_size
	alt = true
	await _wait(0.06)
	alt = false
	await _wait(2.5)

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(200, 1, 200), Vector3(0, -0.5, 0), 1)
	cam = Camera3D.new()
	add_child(cam)
	var scene := (load(GUN) as PackedScene).instantiate()
	cam.add_child(scene)
	await get_tree().process_frame
	w = scene as Weapon
	w.reserve = 0
	var x := 0.0
	for boss_name in BOSSES:
		var e := (load(BOSSES[boss_name]) as PackedScene).instantiate() as Node3D
		e.set("disable_mode", CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE)
		e.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(e)
		e.global_position = Vector3(x, 0.05, -12)
		e.process_mode = Node.PROCESS_MODE_INHERIT
		e.set_physics_process(false)
		var hp := e.get_node("Damageable") as Damageable
		await _wait(2.2) # the OVERSEER's portal arrival runs ~1.65 s and turns its AI back on
		e.set_physics_process(false)
		# Skip the entrance (a sky-drop or a portal, invulnerable until it lands),
		# at the height it fights at (the OVERSEER hovers at fly_height).
		var fly: float = float(e.get("fly_height")) if e.get("fly_height") != null else 0.0
		e.global_position = Vector3(x, 0.05 + fly, -12)
		hp.invulnerable = false
		await get_tree().physics_frame
		await get_tree().physics_frame
		var full := hp.current_health
		var aim := e.global_position + Vector3.UP * 1.6
		for c in e.find_children("*", "CollisionShape3D", true, false):
			if (c as CollisionShape3D).get_parent() == e:
				aim = (c as Node3D).global_position
				break
		cam.global_position = Vector3(x, 1.6, 0)
		cam.look_at(aim)
		await _salvo()
		var took := full - hp.current_health
		var share := took / maxf(1.0, full)
		print("  %s: a salvo did %.0f of %.0f (%.0f%%)" % [boss_name, took, full, share * 100.0])
		_check("a salvo hits the %s" % boss_name, took > 0.0, "%.0f" % took)
		_check("and takes under %d%% of it" % int(SALVO_BOSS_CAP * 100.0), share < SALVO_BOSS_CAP, "%.0f%%" % (share * 100.0))
		e.queue_free()
		x += 60.0

	# Up close: the player beside a wall 1.5 m away.
	_box(Vector3(6, 6, 0.5), Vector3(x, 3, -1.75), 1)
	var me := _box(Vector3(0.8, 1.8, 0.8), Vector3(x + 0.6, 0.9, 0.4), 2)
	var mhp := Damageable.new()
	mhp.name = "Damageable"
	mhp.max_health = 100.0
	me.add_child(mhp)
	mhp.current_health = 100.0
	cam.global_position = Vector3(x, 1.6, 0)
	cam.rotation = Vector3.ZERO
	await _wait(0.1)
	await _salvo()
	_check("a salvo into a wall 1.5 m away leaves the player whole", is_equal_approx(mhp.current_health, 100.0), "%.0f of 100" % mhp.current_health)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
