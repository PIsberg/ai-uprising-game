extends Node3D
## SYCOPHANT (EnemySycophant, Flattery): wired into the level builder, codex, armour table
## and four levels. While it sees a player their display says full health, a full magazine
## and nobody on the radar, and the real numbers stand behind it: the danger red and the
## gun's own counter go by the truth. The truth shows with a wall between, out of range,
## for MUTE after each hit, under an EMP, hijacked, and when it is dead. It never hurts
## anybody. Talks: low on health, on ammunition, after a kill, when hit.
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/sycophant_probe.tscn

const PLAYER := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")

var _fails: Array[String] = []
var _p: CharacterBody3D
var _hp: Damageable
var _hud: Control
var _s: EnemySycophant

func _check(ok: bool, what: String, more: String = "") -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what, "  " + more if more else "")
	if not ok:
		_fails.append("%s %s" % [what, more])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	await get_tree().process_frame

func _until(what: Callable, s: float) -> bool:
	for i in int(s * 60.0):
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()

func _box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = at
	add_child(body)
	return body

func _hp_text() -> String:
	return (_hud.get("health_label") as Label).text

func _mag_text() -> String:
	return (_hud.get("_ammo_big") as Label).text

func _lies() -> bool:
	return _hp_text().begins_with("100 / 100") and _mag_text() != "2"

func _true() -> bool:
	return _hp_text() == "30 / 100" and _mag_text() == "2"

func _ready() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	print("-- wiring")
	_check(LevelBuilder.ENEMY_SCENES.has("sycophant") and EnemyCodex.ENTRIES.has("sycophant") and EnemyCodex.ORDER.has("sycophant"), "builder and codex know it")
	_check(DamageMatrix.ARMOUR.has("sycophant"), "so does the armour table")
	for id in ["gpt", "desert", "sublevel", "suburb"]:
		var n := (LevelDefs.get_def(id)["enemies"] as Array).filter(func(e: Dictionary) -> bool: return e["type"] == "sycophant").size()
		_check(n >= 1, "one is in " + id)

	_box(Vector3(120, 1, 120), Vector3(0, -0.5, 0))
	_p = PLAYER.instantiate()
	add_child(_p)
	_hp = _p.get("hp")
	GameState.set_state(GameState.State.PLAYING)
	_hud = HUD_SCENE.instantiate()
	add_child(_hud)
	await _frames(20)
	_p.set_physics_process(false)
	_hp.current_health = 30.0
	_hp.health_changed.emit(30.0, _hp.max_health)
	var gun := (_p.get("weapon_holder") as Node).get("current") as Weapon
	gun.mag = 2
	gun.ammo_changed.emit(gun.mag, gun.reserve)
	await _frames(3)
	_check(_true(), "alone, the display is right", "%s, %s" % [_hp_text(), _mag_text()])

	print("-- it sees you")
	_s = (load("res://scenes/enemies/sycophant.tscn") as PackedScene).instantiate()
	_s.position = Vector3(0, 0.1, -9)
	add_child(_s)
	await _until(_lies, 5.0)
	_check(_lies(), "health and magazine are full", "%s, %s" % [_hp_text(), _mag_text()])
	_check(Flattery.by(_p) == _s, "and the radar asks the same thing")
	_check(is_equal_approx(float(_hud.get("_hp_ratio")), 0.3), "the red at the edge goes by the truth")
	_check(gun.mag == 2 and _hp.current_health == 30.0, "nothing is really changed")
	_hp.current_health = 25.0
	_hp.health_changed.emit(25.0, _hp.max_health)
	await _frames(2)
	_check(_lies(), "a new wound is not on the display")
	_hp.current_health = 30.0
	_hp.health_changed.emit(30.0, _hp.max_health)
	await _until(func() -> bool: return _s._said in EnemySycophant.LINES["low"], 8.0)
	_check(_s._said in EnemySycophant.LINES["low"], "it has something to say about how you look", _s._said)

	print("-- the truth")
	_s.set_physics_process(false)
	_s.hp.apply_damage(10.0, _p, false, _p.global_position)
	await _frames(2)
	_check(_true() and _s._said in EnemySycophant.LINES["hurt"], "a hit shuts it up", _s._said)
	_s.set_physics_process(true)
	await _frames(int(EnemySycophant.MUTE * 60.0) - 20)
	_check(_true(), "for a moment")
	await _until(_lies, 2.0)
	_check(_lies(), "and no longer")
	var wall := _box(Vector3(14, 6, 0.4), _s.global_position.lerp(_p.global_position, 0.5) + Vector3.UP * 3.0)
	await _frames(20)
	_check(_true(), "a wall between is as good")
	wall.queue_free()
	await _until(_lies, 4.0)
	_check(_lies(), "without it the praise goes on")
	_s.emp_disable(1.5)
	await _frames(3)
	_check(_true(), "an EMP shuts it up")
	await _until(_lies, 5.0)
	_s.set_physics_process(false)
	_s.global_position = Vector3(0, 0.1, -EnemySycophant.PRAISE_RANGE - 6.0)
	_s._look_about()
	await _frames(3)
	_check(_true(), "too far off it cannot flatter")
	_s.global_position = Vector3(0, 0.1, -9)
	_s._look_about()
	await _frames(3)
	_check(_lies(), "back in range it does")
	_s.set_physics_process(true)
	_s.hijack(30.0, _p, false)
	await _frames(3)
	_check(_true(), "hijacked, it is honest with you")
	_s._cleanup_hijack()

	print("-- harmless")
	var worst := [_hp.max_health]
	_hp.current_health = _hp.max_health
	_hp.damaged.connect(func(_a: float, _b: Node) -> void: worst[0] = 0.0)
	await _frames(480)
	_check(worst[0] > 0.0, "in 8 s it has not touched you")
	_check(_s.global_position.distance_to(_p.global_position) < 16.0, "and it is still there", "%.1f m" % _s.global_position.distance_to(_p.global_position))
	_hp.current_health = 30.0
	_hp.health_changed.emit(30.0, _hp.max_health)
	_s.hp.apply_damage(9999.0, _p, false, _p.global_position)
	await _frames(3)
	_check(Flattery.by(_p) == null and _mag_text() == "2" and _hp_text() == "%d / 100" % int(_hp.current_health) and _hp.current_health < 100.0,
			"dead, it has nothing more to say about your health", _hp_text()) # a kill heals a little

	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
