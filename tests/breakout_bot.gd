extends Node
## Plays Breakout with the real keys: keeps behind the ball, looks at it a moment late, and
## shoots it off centre to send it where it wants it. For tests/breakout_playtest and
## tests/museum_level_probe.

var game: Breakout
var p: CharacterBody3D
var style := "tunnel"   ## plain: always straight; tunnel: digs one column and breaks late
var late := 0.22        ## s from what the ball does to what it does about it
var miss := 0.25        ## m off, as a hand is
var guns := true        ## picks the best gun; else keeps what is in its hand
var rng := RandomNumberGenerator.new()

var _past: Array[Vector3] = []
var _off := Vector3.ZERO
var _off_t := 0.0
var _gun_t := 0.0
var _t := 0.0

func stop() -> void:
	set_physics_process(false)
	for a in ["fire", "reload", "sprint", "move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)

func _exit_tree() -> void:
	stop()

## The column with the fewest bricks left in it, near where the ball is.
func _column() -> float:
	var best := 0
	var most := -INF
	for c in Breakout.COLS:
		var gone := 0
		for r in Breakout.ROWS:
			gone += int(not game.bricks.has(Vector2i(c, r)))
		var v := gone * 10.0 - absf(Breakout.brick_at(Vector2i(c, 0)).x - game.ball.position.x) * 0.3
		if v > most:
			most = v
			best = c
	return Breakout.brick_at(Vector2i(best, 0)).x

func _physics_process(delta: float) -> void:
	Input.action_release("fire")
	if game.done or not game.ball.visible or GameState.current_state != GameState.State.PLAYING:
		return
	_t += delta
	_past.append(game.ball.global_position)
	if _past.size() > maxi(1, int(late * 60.0)):
		_past.pop_front()
	# Where it is now, as far as somebody can tell who saw it a moment ago.
	var seen := _past[0] + (game.ball.v * late if _past.size() > 2 else Vector3.ZERO)
	var b := game.to_local(seen)
	var me := game.to_local(p.global_position)
	var to_x := _column() if style == "tunnel" else b.x
	# Behind it, on the line from where it is to go.
	var want := Vector3(clampf(b.x, -17.0, 17.0), 0, clampf(b.z + 11.0, 2.0, 23.0))
	if style == "tunnel":
		want.x = clampf(b.x + (b.x - to_x) * 0.3, -17.0, 17.0)
	if game.ball.v.z > 0.0 and b.z > me.z - 7.0 and absf(b.x - me.x) < 2.2:
		want.x = me.x + (4.0 if me.x < b.x else -4.0) * (-1.0 if absf(me.x) < 14.0 else 1.0) # out of its way
	var go := want - me
	go.y = 0.0
	var v := p.global_basis.inverse() * (game.global_basis * go.normalized()) if go.length() > 0.7 else Vector3.ZERO
	for k: Array in [["move_right", v.x], ["move_left", -v.x], ["move_back", v.z], ["move_forward", -v.z]]:
		if k[1] > 0.05:
			Input.action_press(k[0], k[1])
		else:
			Input.action_release(k[0])
	# And what it aims at: off to the side of the ball that sends it to `to_x`.
	_off_t -= delta
	if _off_t <= 0.0:
		_off_t = 0.3
		_off = Vector3(rng.randf_range(-miss, miss), rng.randf_range(-miss, miss), 0)
	var side := 0.0
	if style == "tunnel":
		var t := maxf(0.2, (b.z - Breakout.BRICKS) / maxf(6.0, absf(game.ball.v.z)))
		side = clampf((b.x + game.ball.v.x * t - to_x) * 0.12, -0.85, 0.85)
	var at := game.to_global(b + Vector3(side, 0, 0)) + _off
	var cam: Camera3D = p.get("camera")
	var head: Node3D = p.get("head")
	var d := at - cam.global_position
	var yaw := atan2(-d.x, -d.z)
	p.rotation.y = rotate_toward(p.rotation.y, yaw, delta * 7.0)
	head.rotation.x = clampf(rotate_toward(head.rotation.x, atan2(d.y, Vector2(d.x, d.z).length()), delta * 6.0), -1.3, 1.3)
	var wm: Node = p.get("weapon_holder")
	_gun_t -= delta
	if guns and _gun_t <= 0.0:
		_gun_t = 2.0
		for i in range(wm.weapons.size() - 1, -1, -1):
			var w: Weapon = wm.weapons[i]
			if w.data.splash_radius == 0.0 and w.mag + w.reserve > 0 and not (w.data.range_falloff and w.data.opt_max < 14.0):
				if wm.current != w:
					wm._equip(i)
				break
	var need := game.ball.v.z > -14.0 or (style == "tunnel" and absf(side) > 0.3 and b.z > Breakout.LINE)
	if need and absf(angle_difference(p.rotation.y, yaw)) < 0.04 and fposmod(_t, 0.2) > 0.05:
		Input.action_press("fire")
