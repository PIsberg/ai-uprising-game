extends Node3D
## Probe: the Longshot's thermal scope (#533). PUNCH-THROUGH goes through two
## walls, and nothing told you what stood behind them. Down the sights, robots
## behind a wall the slug can cross now show as a heat silhouette. The scope sees
## exactly as far as the slug goes:
##   - behind one wall and behind two, yes; behind three, or one thicker than
##     PUNCH_THICK, no; in plain sight, no (there is nothing to add);
##   - not from the hip, not with fewer rounds than a slug costs, not on another
##     gun, not for a robot far off the crosshair;
##   - the silhouette moves with its robot and goes when the robot dies or is
##     freed, and the robot's own nodes are left as they were;
##   - a robot of many pieces (a RONIN is about 100) is lit whole, but a few
##     pieces a frame;
##   - the real player raises it by aiming the real gun.
## Timed in physics frames.
##   godot --headless --path . --audio-driver Dummy res://tests/thermal_scope_probe.tscn

const ANDROID := "res://scenes/enemies/android.tscn"
const LONGSHOT := "res://scenes/weapons/sniper.tscn"
const RIFLE := "res://scenes/weapons/rifle.tscn"

var ok := true
var cam: Camera3D
var gun: Weapon
var scope: ThermalScope

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	b.add_child(cs)
	add_child(b)
	b.global_position = at
	return b

func _android(at: Vector3) -> EnemyBase:
	var e := (load(ANDROID) as PackedScene).instantiate() as EnemyBase
	add_child(e)
	e.global_position = at
	e.set_physics_process(false)
	return e

func _count(n: Node) -> int:
	var c := 1
	for k in n.get_children():
		c += _count(k)
	return c

## Whether the scope shows `e` after a few looks.
func _sees(e: EnemyBase, aiming: bool = true, with: Weapon = null) -> bool:
	for i in 20:
		scope.look(with if with else gun, cam, aiming, 1.0 / 60.0)
		await get_tree().physics_frame
	return scope.shows(e)

func _run() -> void:
	GameState.set_state(GameState.State.PLAYING)
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	cam = Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(0, 1.6, 0)
	cam.look_at(Vector3(0, 1.0, -20))
	gun = (load(LONGSHOT) as PackedScene).instantiate()
	cam.add_child(gun)
	var rifle: Weapon = (load(RIFLE) as PackedScene).instantiate()
	cam.add_child(rifle)
	scope = ThermalScope.new()
	add_child(scope)
	var bot := _android(Vector3(0, 0.05, -20))
	var aside := _android(Vector3(14, 0.05, -20))
	await _frames(20)
	gun.mag = gun.data.mag_size
	_check("a robot in plain sight is left alone", not await _sees(bot))
	var one := _box(Vector3(0, 2, -8), Vector3(40, 4, 0.6))
	await _frames(3)
	var nodes := _count(bot)
	_check("behind one wall it shows", await _sees(bot))
	_check("one far off the crosshair does not", not scope.shows(aside))
	_check("the robot itself is untouched", _count(bot) == nodes)
	_check("not from the hip", not await _sees(bot, false))
	_check("not on a gun that cannot reach it", not await _sees(bot, true, rifle))
	gun.mag = gun.alt_cost() - 1
	_check("not without the rounds for a slug", not await _sees(bot))
	gun.mag = gun.data.mag_size
	var two := _box(Vector3(0, 2, -11), Vector3(40, 4, 0.6))
	await _frames(3)
	_check("behind two walls it shows", await _sees(bot))
	bot.global_position = Vector3(1.5, 0.05, -20)
	await _sees(bot)
	var off := scope.offset_of(bot)
	_check("the silhouette moves with its robot", off >= 0.0 and off < 0.05, "%.3f m off" % off)
	bot.global_position = Vector3(0, 0.05, -20)
	var three := _box(Vector3(0, 2, -14), Vector3(40, 4, 0.6))
	await _frames(3)
	_check("behind three it does not", not await _sees(bot))
	for w: Node in [one, two, three]:
		w.free()
	var thick := _box(Vector3(0, 2, -10), Vector3(40, 4, Weapon.PUNCH_THICK + 0.5))
	await _frames(3)
	_check("nor behind one too thick to cross", not await _sees(bot))
	thick.free()
	_box(Vector3(0, 2, -8), Vector3(40, 4, 0.6))
	await _frames(3)
	await _sees(bot)
	bot.hp.apply_damage(9999.0, null)
	scope.look(gun, cam, true, 1.0 / 60.0)
	_check("a dead robot goes dark", not scope.shows(bot))
	var next := _android(Vector3(0, 0.05, -20))
	await _frames(20)
	var seen := await _sees(next)
	next.free()
	await _frames(3)
	scope.look(gun, cam, true, 1.0 / 60.0)
	_check("a freed one leaves nothing behind", seen and scope.count() == 0, "%d" % scope.count())
	await _many_pieces()
	await _player()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _many_pieces() -> void:
	var ronin := (load("res://scenes/enemies/ronin.tscn") as PackedScene).instantiate() as EnemyBase
	add_child(ronin)
	ronin.global_position = Vector3(0, 0.05, -20)
	ronin.set_physics_process(false)
	await _frames(20)
	var most := 0
	var before := get_tree().get_nodes_in_group("thermal_ghost").size()
	var start := before
	for i in 60:
		scope.look(gun, cam, true, 1.0 / 60.0)
		var now := get_tree().get_nodes_in_group("thermal_ghost").size()
		most = maxi(most, now - before)
		before = now
		await get_tree().physics_frame
	var parts := 0
	for n in ronin.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).mesh and (n as MeshInstance3D).is_visible_in_tree():
			parts += 1
	_check("a robot of many pieces is lit whole", parts > 50 and before - start == parts, "%d of %d" % [before - start, parts])
	_check("a few pieces a frame", most > 0 and most <= 16, "%d at most" % most)
	ronin.free()
	await _frames(3)
	scope.look(gun, cam, true, 1.0 / 60.0)
	await _frames(3)

## Through the player: the real rack, the real aim button.
func _player() -> void:
	cam.queue_free()
	var p := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	add_child(p)
	p.global_position = Vector3(0, 0.1, 0)
	p.set("_god", true)
	var bot := _android(Vector3(0, 0.05, -20))
	await _frames(20)
	var rack := p.find_children("*", "WeaponManager", true, false)[0] as WeaponManager
	rack.add_weapon(load(LONGSHOT) as PackedScene, true)
	for i in rack.weapons.size(): # already owned, it is only topped up
		if rack.weapons[i].scene_file_path == LONGSHOT:
			rack.call("_equip", i)
	await _frames(60)
	var before := get_tree().get_nodes_in_group("thermal_ghost").size()
	Input.action_press("aim")
	await _frames(60)
	var up := get_tree().get_nodes_in_group("thermal_ghost").size()
	Input.action_release("aim")
	await _frames(60)
	var after := get_tree().get_nodes_in_group("thermal_ghost").size()
	_check("the player raises it by aiming", before == 0 and up > 0 and after == 0, "%d, %d, %d; holding %s" % [before, up, after, rack.current.name if rack.current else "nothing"])
	bot.queue_free()
	p.queue_free()
	await _frames(3)
