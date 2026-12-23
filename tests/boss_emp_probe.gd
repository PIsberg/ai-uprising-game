extends Node3D
## Probe: a boss cannot be held switched off (#542, #369). Every stun in the game
## goes through EnemyBase.emp_disable, which took any number of them back to back.
## The Tesla's NOVA switches a robot off for 1.5 s and rests 1.2 s, so a player who
## kept tapping it never let a boss act. A boss-class robot (HIJACK_BOSS_HP) now
## hardens when it reboots: for EMP_HARDEN times as long as it was out, another
## stun does nothing. So it is out a third of the time at most.
##   - the real Tesla, tapped whenever it can fire for 24 s, reload included, holds
##     a real BEHEMOTH-X for no more than a third of it, and an android as before;
##   - a second stun while it is out counts from when it went down: it cannot stack;
##   - a hardened boss shrugs a stun off, says so once, and can be stunned again
##     when the hardening has run out;
##   - ordinary robots never harden;
##   - its sparks cover the whole body, however tall;
##   - the boss bar shows it: a cyan strip that empties while the boss is out, an
##     amber one while it is hardened, nothing otherwise.
##   godot --headless --path . --audio-driver Dummy res://tests/boss_emp_probe.tscn

const GUN := "res://scenes/weapons/tesla.tscn"
const BOSS := "res://scenes/enemies/smasher.tscn"
const ANDROID := "res://scenes/enemies/android.tscn"
const HOLD := 24.0

var ok := true
var w: Weapon
var cam: Camera3D
var tapping := false
var _down := false
var watched: Array[EnemyBase] = []
var out := {}
var clock := 0.0

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _physics_process(delta: float) -> void:
	clock += delta
	for e in watched:
		if is_instance_valid(e) and e._emp_t > 0.0:
			out[e] = float(out.get(e, 0.0)) + delta
	if w == null or not tapping:
		return
	_down = not _down
	w.try_alt_fire(_down, delta, cam, null)
	if w.mag < Weapon.NOVA_COST and not w._reloading:
		w.reserve = 270
		w.start_reload()

func _wait(sec: float) -> void:
	var until := clock + sec
	while clock < until:
		await get_tree().physics_frame

func _robot(scene: String, at: Vector3) -> EnemyBase:
	var e: EnemyBase = (load(scene) as PackedScene).instantiate()
	e.position = at
	add_child(e)
	for i in 6:
		await get_tree().physics_frame
	for k in ["_wake", "_entrance"]:
		if k in e:
			e.set(k, 0.0)
	e.hp.invulnerable = false
	e.hp.max_health = 1000000.0
	e.hp.current_health = 1000000.0
	return e

func _run() -> void:
	seed(7)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(80, 1, 80)
	cs.shape = sh
	floor_body.add_child(cs)
	add_child(floor_body)
	floor_body.position.y = -0.5
	cam = Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 1.6, 0)
	var boss := await _robot(BOSS, Vector3(0, 0.1, -5))
	var android := await _robot(ANDROID, Vector3(4, 0.1, 2))
	await _lock(boss, android)
	await _rule(boss, android)
	await _strip(boss)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _lock(boss: EnemyBase, android: EnemyBase) -> void:
	w = (load(GUN) as PackedScene).instantiate()
	cam.add_child(w)
	await _wait(0.3)
	watched = [boss, android]
	tapping = true
	await _wait(HOLD)
	tapping = false
	var b := float(out.get(boss, 0.0)) / HOLD
	var a := float(out.get(android, 0.0)) / HOLD
	# The outage running when the clock stops has not been paid for yet: 1.5 s of 24.
	_check("NOVA on repeat holds a boss a third of the time at most", b > 0.1 and b <= 1.0 / 3.0 + 1.5 / HOLD, "out %.0f%% of %.0f s" % [b * 100.0, HOLD])
	_check("and an android as much as it did", a > 0.6, "out %.0f%%" % (a * 100.0))
	w.queue_free()
	w = null
	watched = []

func _settle(boss: EnemyBase) -> void:
	await _wait(0.1)
	while boss._emp_t > 0.0 or float(boss.get("_harden_t")) > 0.0:
		await get_tree().physics_frame

func _rule(boss: EnemyBase, android: EnemyBase) -> void:
	if not "_harden_t" in boss:
		_check("a boss hardens", false, "no such thing")
		return
	await _settle(boss)
	boss.emp_disable(1.0)
	_check("a rested boss goes down", boss._emp_t > 0.9, "%.2f" % boss._emp_t)
	var top := RobotModel.body_top(boss, boss._mesh_instances)
	var sparks := boss.get_node_or_null("EmpSparks") as CPUParticles3D
	_check("and crackles all over, not at the ankles", sparks != null and sparks.position.y + sparks.emission_box_extents.y > top * 0.85,
		"%.1f m tall, sparks to %.1f m" % [top, sparks.position.y + sparks.emission_box_extents.y if sparks else 0.0])
	await _wait(0.6)
	boss.emp_disable(1.0)
	_check("a second stun counts from when it went down", boss._emp_t < 0.5, "%.2f s left" % boss._emp_t)
	boss.emp_disable(1.5)
	_check("a longer one runs to its own length", absf(boss._emp_t - 0.9) < 0.1, "%.2f s left" % boss._emp_t)
	while boss._emp_t > 0.0:
		await get_tree().physics_frame
	await get_tree().physics_frame
	var want := 1.5 * EnemyBase.EMP_HARDEN
	_check("it reboots hardened, for twice as long as it was out", absf(boss._harden_t - want) < 0.15, "%.2f of %.2f s" % [boss._harden_t, want])
	var hints: Array[String] = []
	var note := func(t: String) -> void: hints.append(t)
	GameState.teach_hint.connect(note)
	GameState._taught.erase("hardened") # the lock above has shown it already
	for i in 5:
		boss.emp_disable(4.5)
	_check("a stun on a hardened boss does nothing", boss._emp_t <= 0.0, "%.2f" % boss._emp_t)
	_check("and the player is told why, once", hints.size() == 1 and "HARDENED" in hints[0], str(hints))
	GameState.teach_hint.disconnect(note)
	await _settle(boss)
	boss.emp_disable(1.0)
	_check("once that has run out it goes down again", boss._emp_t > 0.9, "%.2f" % boss._emp_t)
	android.emp_disable(0.3)
	await _wait(0.5)
	android.emp_disable(0.3)
	_check("an android never hardens", android._emp_t > 0.2 and android._harden_t <= 0.0, "%.2f" % android._emp_t)

func _strip(boss: EnemyBase) -> void:
	if not "_harden_t" in boss:
		return
	await _settle(boss)
	var hud: Node = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	add_child(hud)
	await _wait(0.1)
	hud.call("_on_boss_spawned", boss)
	await _wait(0.1)
	var s: Control = hud.find_child("BossStunStrip", true, false)
	_check("the boss bar carries the strip", s != null)
	if s == null:
		return
	_check("nothing on it at rest", s.share() == 0.0, s.word())
	boss.emp_disable(1.0)
	await _wait(0.5)
	_check("out: the strip empties", absf(s.share() - 0.5) < 0.12 and s.word() == "OFFLINE", "%s %.2f" % [s.word(), s.share()])
	await _wait(0.6)
	var first: float = s.share()
	_check("rebooted: it says HARDENED", s.word() == "HARDENED" and first > 0.8, "%s %.2f" % [s.word(), first])
	await _wait(1.0)
	_check("and runs down", s.share() < first - 0.3, "%.2f" % s.share())
	await _settle(boss)
	await _wait(0.1)
	_check("then it is gone", s.share() == 0.0)
