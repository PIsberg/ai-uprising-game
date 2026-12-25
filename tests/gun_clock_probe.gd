extends Node3D
## Probe: the ring round the crosshair (GunClock) tells what the gun is busy with
## (#537, #539, #542, #547). The gun knew when it would fire again and the HUD
## drew none of it: after a SALVO the trigger was dead for 1.25 s unannounced.
## Through the real player, WeaponManager and HUD, with real button presses:
##   - a gun with nothing to wait for shows no ring, nor does an ordinary shot,
##     even on the Longshot (1.1 s between shots);
##   - a reload fills it 0 to 1 in step with the time that is left, and it is gone
##     within 0.3 s of the gun being loaded;
##   - meanwhile the empty magazine does not pulse the crosshair red;
##   - after SLUG, PUNCH, SALVO, MINE, NOVA and SHOVE it runs for the rest,
##     and with fire held the next shot leaves within 0.1 s of it filling up;
##   - a press the gun refuses knocks it; a press on an idle gun does not;
##   - drawing another gun takes the ring with the first one;
##   - a CHARGE fills it as the shot builds, and full is full;
##   - the M9's DOUBLE (0.4 s) is too short to show.
## Red before: there was no ring.
##   godot --headless --path . --audio-driver Dummy res://tests/gun_clock_probe.tscn

const DIR := "res://scenes/weapons/"
## gun, alt mode, rounds loaded, seconds the ring must be up at least
const RESTS := [
	["shotgun", "SLUG", 6, 0.9],
	["sniper", "PUNCH", 5, 1.4],
	["swarm", "SALVO", 3, 1.0],
	["tempest", "MINE", 5, 1.1],
	["tesla", "NOVA", 100, 1.0],
	["salvage_palm", "SHOVE", 16, 0.65],
]

var ok := true
var clock := 0.0
var slowest := 0.0 ## frame since it was last put to 0: nothing here is seen more exactly than that
var hud: Node
var wm: WeaponManager
var ring: Control
var fired_at := -1.0

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _process(delta: float) -> void:
	clock += delta
	slowest = maxf(slowest, delta)

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	var until := clock + sec
	while clock < until:
		await get_tree().process_frame

func _press(action: String) -> void:
	Input.action_press(action)
	await _frames(3)
	Input.action_release(action)

func _draw_gun(id: String, rounds: int) -> Weapon:
	var path := DIR + id + ".tscn"
	if not wm.add_weapon(load(path) as PackedScene):
		for i in wm.weapons.size():
			if wm.weapons[i].scene_file_path == path:
				wm._equip(i)
	await _wait(0.7) # the draw
	var w := wm.current
	w._reloading = false
	w._cooldown = 0.0
	w.mag = rounds
	w.ammo_changed.emit(w.mag, w.reserve)
	await _wait(0.3)
	return w

func _on_fired(_w: Weapon) -> void:
	fired_at = clock

func _run() -> void:
	GameState.reset_run()
	GameState.set_state(GameState.State.PLAYING)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	cs.shape = box
	cs.position.y = -0.5
	body.add_child(cs)
	add_child(body)
	var player: Node3D = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(player)
	player.global_position = Vector3(0, 0.2, 0)
	await _frames(3)
	wm = player.get_node("Head/Camera3D/WeaponHolder") as WeaponManager
	hud = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	add_child(hud)
	await _frames(4)
	ring = hud.find_child("GunClock", true, false) as Control
	_check("the HUD has the ring", ring != null)
	if ring == null:
		print("RESULT FAIL")
		get_tree().quit(1)
		return

	# An idle gun, an ordinary shot.
	var w := await _draw_gun("sniper", 5)
	_check("an idle gun shows nothing", not ring.visible)
	await _press("fire")
	var seen := false
	for i in 20:
		seen = seen or ring.visible
		await get_tree().process_frame
	_check("nor does an ordinary shot on the slowest rifle", w.mag == 4 and not seen, "%d rounds left" % w.mag)

	# A reload.
	w = await _draw_gun("pistol", 0)
	w.reserve = 60
	slowest = 0.0
	w.start_reload()
	var off := 0.0
	var red := 0.0
	var was := -1.0
	var climbs := true
	var top := 0.0
	var t0 := clock
	while w._reloading and clock - t0 < 6.0:
		await get_tree().process_frame
		if not w._reloading or not ring.visible:
			continue
		off = maxf(off, absf(ring.share - (1.0 - w._reload_timer / w._reload_total)))
		climbs = climbs and ring.share >= was
		was = ring.share
		top = maxf(top, was)
		if was > 0.1:
			var c: Color = hud.crosshair.modulate
			red = maxf(red, c.r - c.g)
	var done := clock
	_check("a reload fills it from empty to full", climbs and top > 0.95 - slowest / w._reload_total and off < 0.06, "up to %.2f, %.3f off at most" % [top, off])
	_check("and the crosshair is not red while it does", red < 0.5, "%.2f redder than green" % red)
	while ring.visible and clock - done < 2.0:
		await get_tree().process_frame
	_check("it is gone once the gun is loaded", clock - done < 0.3 and w.mag > 0, "%.2f s after" % (clock - done))

	# The rests: the ring is up until the gun fires again.
	for g in RESTS:
		w = await _draw_gun(g[0], g[2])
		w.reserve = 200
		slowest = 0.0
		await _press("alt_fire")
		t0 = clock
		while w.clock_kind() != Weapon.Clock.REST and clock - t0 < 2.0:
			await get_tree().process_frame
		t0 = clock
		await _frames(1)
		var up := ring.visible
		if w.mag <= 0: # a SALVO leaves nothing to fire
			w.mag = 2
		fired_at = -1.0
		w.fired.connect(_on_fired)
		Input.action_press("fire")
		var knocks := 0
		var full_at := -1.0
		var beam: bool = w.data.fire_mode == WeaponData.FireMode.BEAM
		var before := w.mag
		while clock - t0 < 3.0 and (full_at < 0.0 or fired_at < 0.0):
			await get_tree().process_frame
			if ring._knock > 0.0:
				knocks += 1
			if full_at < 0.0 and w.clock_kind() == Weapon.Clock.NONE:
				full_at = clock
			if beam and fired_at < 0.0 and w.mag < before:
				fired_at = clock
			if w.data.fire_mode == WeaponData.FireMode.SEMI: # a fresh pull each other frame
				if Input.is_action_pressed("fire"):
					Input.action_release("fire")
				else:
					Input.action_press("fire")
		Input.action_release("fire")
		w.fired.disconnect(_on_fired)
		_check("%s: the ring is up for the rest" % g[1], up and full_at - t0 >= g[3] - 2.0 * slowest, "%.2f s" % (full_at - t0))
		_check("%s: the gun fires as it fills up" % g[1], fired_at > 0.0 and absf(fired_at - full_at) < 0.1 + 2.0 * slowest, "%.2f s after" % (fired_at - full_at))
		_check("%s: a refused press knocks it" % g[1], knocks > 0)
		await _wait(0.4)

	# Another gun in hand.
	w = await _draw_gun("sniper", 5)
	await _press("alt_fire")
	await _frames(2)
	var resting := ring.visible
	await _draw_gun("rifle", 30)
	_check("another gun takes no ring over", resting and not ring.visible, "up before: %s" % resting)
	_check("and a press on an idle gun knocks nothing", ring._knock <= 0.0)

	# A CHARGE.
	w = await _draw_gun("plasma", 10)
	Input.action_press("alt_fire")
	await _wait(0.45)
	var half: float = ring.share
	var charging: bool = ring.visible and ring.kind == Weapon.Clock.CHARGE
	await _wait(0.8)
	var full: float = ring.share
	Input.action_release("alt_fire")
	_check("a CHARGE fills it", charging and half > 0.3 and half < 0.7 and full >= 0.999, "%.2f half way, %.2f held" % [half, full])

	# Too short to read.
	w = await _draw_gun("pistol", 12)
	await _press("alt_fire")
	seen = false
	for i in 30:
		seen = seen or ring.visible
		await get_tree().process_frame
	_check("the M9's DOUBLE shows none", w.mag == 10 and not seen, "%d rounds left" % w.mag)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
