class_name ColdFront
# @lat: [[level-system#Cold Fronts]]
extends Node3D
## A wall of ice wind that crosses the level (def key `cold_front`).
##
## Every `every` seconds one is called: for WARN_FOR seconds the snow leans over, the
## wind climbs, and the floor shows where it will not reach, a warm patch in the lee
## of every solid thing. Then it comes across at SPEED, THICK metres deep. What it
## catches in the open freezes solid (IceShell) if it is a robot, and is hurt and
## slowed if it is a player. The rule is one ray: something solid within LEE metres
## upwind, at chest height, or at knee height for whoever crouches.
##
## So it is a hazard to a player who is out of position and a weapon to one who is
## not. The winds come in turn from `winds`, and faster while `rush` runs. The patches
## are measured afresh for every front, so cover that was shot away shelters nobody.

enum Phase { CALM, WARN, BLOW }

const GROUND := preload("res://shaders/wind_lee.gdshader")
const CURTAIN := preload("res://shaders/cold_curtain.gdshader")

const WARN_FOR := 7.0
const SPEED := 16.0      ## m/s, faster than anybody runs
const THICK := 20.0      ## m, so 1.25 s of it at any one spot
const LEE := 9.0         ## m behind a solid that lie in its lee
const CHEST := 1.0
const KNEE := 0.5
const CELL := 1.0        ## m, of the map on the floor
const MAP_IN := 1.5      ## s the map takes to be drawn, downwind
const HOLD := 5.0        ## s a robot stays frozen
const BITE := 7.0        ## a nip to a player in the open, one every NIP seconds
const NIP := 0.25
const BITE_TIER := [0.6, 1.0, 1.3]
const SHIVER := 0.5      ## of their speed left to a player chilled through
const CHILL_IN := 1.0    ## s in the open to that
const WARM_UP := 3.0     ## s back from it
const EDGE := 6.0        ## m past the walls it starts and ends
const DEEP := 5          ## robots broken in one front for ABSOLUTE ZERO
const WARM := Color(1.0, 0.5, 0.07)
const COLD := Color(0.62, 0.86, 1.0)
const TEACH := "COLD FRONT: it freezes what stands in the open, you and them. Get something solid between you and the wind: the warm patches on the floor. Frozen robots take double, and a shove [F] breaks them."

## The one in the running level, or null.
static var now: ColdFront = null

var extent := Vector2(60, 60)
var winds: Array = [Vector3(1, 0, 0), Vector3(-1, 0, 0)] ## which way each one blows
var first := 20.0
var every := 40.0        ## s from one warning to the next
var rush_after := ""     ## task ids: from when this one is done until that one is ...
var rush_until := ""
var rush_every := 17.0   ## ... they come this often

var phase := Phase.CALM
var wind := Vector3.RIGHT
var edge := 0.0          ## m along the wind the front has reached
var fronts := 0
var frozen := 0          ## robots this front has caught
var clock: SplitClock

var _left := 0.0
var _since := 0.0        ## s since the last warning
var _rushed := false
var _broken := 0
var _leaving := false
var _ticks := 0
var _chill := {}         ## player id -> 0..1
var _nip := {}
var _size := Vector2i.ONE
var _img: Image
var _tex: ImageTexture
var _row := 0.0
var _drawn := 0
var _ground: MeshInstance3D
var _gmat: ShaderMaterial
var _wall: Node3D
var _cmat: ShaderMaterial
var _streaks: CPUParticles3D
var _howl: AudioStreamPlayer3D
var _blow := 0.0         ## 0..1 how hard it blows, for what is seen and heard
var _rime := 0.0
var _snow: Node = null
var _snow_g := Vector3.ZERO

## Speed left to `p`, for Player._current_speed.
static func drag_on(p: Node) -> float:
	return lerpf(1.0, SHIVER, now.chill_of(p)) if now != null else 1.0

func chill_of(p: Node) -> float:
	return float(_chill.get(p.get_instance_id(), 0.0))

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null

func _ready() -> void:
	add_to_group("cold_front")
	_left = first
	_size = Vector2i(ceili(extent.x / CELL), ceili(extent.y / CELL))
	_img = Image.create(_size.x, _size.y, false, Image.FORMAT_R8)
	_tex = ImageTexture.create_from_image(_img)
	_build_ground()
	_build_wall()
	clock = SplitClock.new()
	add_child(clock)
	GameState.environmental_kill.connect(_on_kill)

func _on_kill(kind: String, _at: Vector3) -> void:
	if kind != "shatter":
		return
	_broken += 1
	if _broken == DEEP:
		GameState.absolute_zero.emit()

## m from the middle of the level to where a front starts and ends.
func reach() -> float:
	return 0.5 * (absf(wind.x) * extent.x + absf(wind.z) * extent.y) + EDGE

func along(p: Vector3) -> float:
	return (p - global_position).dot(wind)

## Whether the front is on `p` now.
func on(p: Vector3) -> bool:
	var a := along(p)
	return phase == Phase.BLOW and a <= edge and a >= edge - THICK

## Seconds until it is, below 0 once it has got there.
func due(p: Vector3) -> float:
	return (_left if phase == Phase.WARN else 0.0) + (along(p) - edge) / SPEED

## Whether something solid stands between `p` (feet) and the wind.
func lee(p: Vector3, up: float = CHEST) -> bool:
	var from := p + Vector3.UP * up
	var q := PhysicsRayQueryParameters3D.create(from, from - wind * LEE, 1)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func sheltered(p: Node3D) -> bool:
	return lee(p.global_position, KNEE if p.get("_is_crouching") == true else CHEST)

func rushing() -> bool:
	return rush_after != "" and GameState.is_task_done(rush_after) and not GameState.is_task_done(rush_until)

func _physics_process(delta: float) -> void:
	_ticks += 1
	_left -= delta
	_since += delta
	match phase:
		Phase.CALM:
			if rushing() and not _rushed:
				_rushed = true
				_left = minf(_left, 2.0)
			if _left <= 0.0:
				call_front(winds[fronts % winds.size()])
		Phase.WARN:
			_draw_map(delta)
			if _left <= 0.0:
				_let_loose()
		Phase.BLOW:
			edge += SPEED * delta
			_catch_robots()
			if edge - THICK > reach():
				_over()
	for p in GameState.players():
		_catch_player(p, delta)

## Calls one now. Winds are given as the way they blow.
func call_front(to: Vector3) -> void:
	wind = Vector3(to.x, 0.0, to.z).normalized()
	fronts += 1
	phase = Phase.WARN
	_left = WARN_FOR
	_since = 0.0
	edge = -reach()
	_row = 0.0
	_drawn = 0
	_img.fill(Color.BLACK)
	_tex.update(_img)
	_wall.basis = Basis.looking_at(wind, Vector3.UP)
	GameState.skirmish_event.emit("COLD FRONT", "Get something solid between you and the wind.")
	GameState.teach_once("cold_front", TEACH)
	AudioBus.play_synth_ui("eas_alert", -12.0, 0.7)

func _let_loose() -> void:
	phase = Phase.BLOW
	frozen = 0
	_broken = 0
	_streaks.emitting = true
	AudioBus.play_synth_at("thunder", global_position - wind * reach(), 2.0, 0.6)

func _over() -> void:
	phase = Phase.CALM
	_streaks.emitting = false
	_left = maxf(2.0, (rush_every if rushing() else every) - _since)
	if _leaving:
		dismiss()

## No more of them (ArchonMemory). One that blows blows over first, one that is only
## called does not come. It goes when whoever it chilled is warm again.
func dismiss() -> void:
	_leaving = true
	if phase == Phase.BLOW:
		return
	phase = Phase.CALM
	_left = INF
	get_tree().create_timer(WARM_UP + 0.2, false).timeout.connect(queue_free)

## The map: one ray per cell, a strip across the wind at a time, going downwind.
func _draw_map(delta: float) -> void:
	var by_x := absf(wind.x) >= absf(wind.z)
	var rows := _size.x if by_x else _size.y
	var cols := _size.y if by_x else _size.x
	if _drawn >= rows:
		return
	_row += delta * float(rows) / MAP_IN
	var back := (wind.x if by_x else wind.z) < 0.0
	while _drawn < mini(rows, int(_row)):
		var r := rows - 1 - _drawn if back else _drawn
		for c in cols:
			var cell := Vector2i(r, c) if by_x else Vector2i(c, r)
			if lee(cell_at(cell)):
				_img.set_pixelv(cell, Color.WHITE)
		_drawn += 1
	_tex.update(_img)

## The middle of a cell of the map, on the floor.
func cell_at(cell: Vector2i) -> Vector3:
	return global_position + Vector3((cell.x + 0.5) * extent.x / _size.x - extent.x * 0.5, 0.0,
		(cell.y + 0.5) * extent.y / _size.y - extent.y * 0.5)

## The map's word on `p`: 1 sheltered, 0 open.
func mapped(p: Vector3) -> float:
	var u := (p - global_position + Vector3(extent.x, 0, extent.y) * 0.5) / Vector3(extent.x, 1, extent.y)
	return _img.get_pixel(clampi(int(u.x * _size.x), 0, _size.x - 1), clampi(int(u.z * _size.y), 0, _size.y - 1)).r

func _catch_robots() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not (e is EnemyBase) or (e as EnemyBase).ice != null or not on((e as Node3D).global_position):
			continue
		if (_ticks + int(e.get_instance_id() % 4)) % 4 != 0 or lee((e as Node3D).global_position):
			continue
		if IceShell.freeze(e as EnemyBase, HOLD) != null:
			frozen += 1

func _catch_player(p: Node3D, delta: float) -> void:
	var id := p.get_instance_id()
	var hp := p.get("hp") as Damageable
	var c := float(_chill.get(id, 0.0))
	if hp != null and hp.is_alive() and on(p.global_position) and not sheltered(p):
		c = minf(1.0, c + delta / CHILL_IN)
		_nip[id] = float(_nip.get(id, 0.0)) + delta
		if _nip[id] >= NIP:
			_nip[id] -= NIP
			hp.apply_damage(BITE * float(BITE_TIER[clampi(GameState.difficulty, 0, BITE_TIER.size() - 1)]),
				self, false, p.global_position - wind * 4.0, true)
	else:
		_nip[id] = 0.0
		c = maxf(0.0, c - delta / WARM_UP)
	_chill[id] = c
	if p.has_method("set_frost"):
		p.set_frost(c)

func _kill_label() -> String:
	return "COLD FRONT"

# ---------- what is seen and heard ----------

func _build_ground() -> void:
	_gmat = ShaderMaterial.new()
	_gmat.shader = GROUND
	_gmat.set_shader_parameter("lee_map", _tex)
	_gmat.set_shader_parameter("grain", _noise(0.02))
	_gmat.set_shader_parameter("extent", extent)
	_gmat.set_shader_parameter("warm", WARM)
	var pm := PlaneMesh.new()
	pm.size = extent
	_ground = MeshInstance3D.new()
	_ground.mesh = pm
	_ground.material_override = _gmat
	_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ground.position.y = 0.04
	_ground.visible = false
	add_child(_ground)

func _noise(freq: float) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.seed = 7
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.noise = n
	return t

func _build_wall() -> void:
	_wall = Node3D.new()
	_wall.visible = false
	add_child(_wall)
	_cmat = ShaderMaterial.new()
	_cmat.shader = CURTAIN
	_cmat.set_shader_parameter("grain", _noise(0.012))
	var across := maxf(extent.x, extent.y) + 24.0
	for i in 4: # +Z is where it has come from
		var q := QuadMesh.new()
		q.size = Vector2(across, 22.0)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = _cmat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_instance_shader_parameter("shift", float(i) * 0.37)
		mi.set_instance_shader_parameter("body", [1.0, 0.8, 0.6, 0.4][i])
		mi.position = Vector3(0, 10.5, THICK * [0.0, 0.2, 0.5, 0.95][i])
		_wall.add_child(mi)
	_streaks = CPUParticles3D.new()
	_streaks.emitting = false
	_streaks.amount = maxi(40, int(460 * GraphicsSettings.detail_scale()))
	_streaks.lifetime = 0.9
	_streaks.local_coords = false
	_streaks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_streaks.emission_box_extents = Vector3(across * 0.5, 4.0, THICK * 0.6)
	_streaks.position = Vector3(0, 4.0, THICK * 0.5)
	_streaks.direction = Vector3(0, -0.04, -1)
	_streaks.spread = 4.0
	_streaks.initial_velocity_min = 24.0
	_streaks.initial_velocity_max = 36.0
	_streaks.gravity = Vector3.ZERO
	_streaks.particle_flag_align_y = true
	_streaks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 1.1, 0.025)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.94, 0.98, 1.0, 0.55)
	bm.material = sm
	_streaks.mesh = bm
	_wall.add_child(_streaks)
	_howl = AudioStreamPlayer3D.new()
	_howl.bus = "SFX"
	_howl.unit_size = 16.0
	_howl.max_distance = 160.0
	_howl.volume_db = -60.0
	add_child(_howl)

func _process(delta: float) -> void:
	var want := 0.0
	if phase == Phase.WARN:
		want = 0.25 + 0.4 * (1.0 - _left / WARN_FOR)
	elif phase == Phase.BLOW:
		want = 1.0
	_blow = move_toward(_blow, want, delta * (0.8 if want > _blow else 0.5))
	_rime = 1.0 if phase == Phase.BLOW else move_toward(_rime, 0.0, delta * (1.0 if phase == Phase.WARN else 0.09))
	_ground.visible = _blow > 0.0 or _rime > 0.0
	if _ground.visible:
		_gmat.set_shader_parameter("wind", Vector2(wind.x, wind.z))
		_gmat.set_shader_parameter("edge", edge if phase != Phase.CALM else 9999.0)
		_gmat.set_shader_parameter("warn", _blow)
		_gmat.set_shader_parameter("rime", _rime)
		_gmat.set_shader_parameter("mapped", 0.0 if phase == Phase.CALM else 1.0)
	_wall.visible = phase == Phase.BLOW or (phase == Phase.WARN and _left < 2.5)
	_wall.position = wind * edge
	_cmat.set_shader_parameter("body_all", 1.0 if phase == Phase.BLOW else clampf(1.0 - _left / 2.5, 0.0, 1.0))
	_lean_snow()
	_sound()
	_show_clock(delta)

## The level's own flakes go over with the wind: the first sign of which way.
func _lean_snow() -> void:
	if _snow == null:
		_snow = get_parent().get_node_or_null("Weather")
		if _snow == null or not ("gravity" in _snow):
			return
		_snow_g = _snow.get("gravity")
	if is_instance_valid(_snow):
		_snow.set("gravity", _snow_g + wind * 9.0 * _blow)

func _sound() -> void:
	if _blow <= 0.0:
		if _howl.playing:
			_howl.stop()
		return
	if _howl.stream == null:
		_howl.stream = AudioBus.synth("ambience_wind")
	if not _howl.playing:
		_howl.play()
	var p := GameState.primary_player()
	var at := p.global_position if p != null else global_position
	# From the nearest bit of the front, until it is on you.
	_howl.global_position = at + wind * clampf(edge - along(at), -60.0, THICK) + Vector3.UP * 2.0
	_howl.volume_db = lerpf(-22.0, 9.0, _blow)
	_howl.pitch_scale = lerpf(0.7, 1.25, _blow)

func _show_clock(delta: float) -> void:
	clock.tick(delta)
	var all := GameState.players()
	for i in mini(all.size(), clock.faces.size()):
		var f: Dictionary = clock.faces[i]
		var p := all[i] as Node3D
		var t := due(p.global_position)
		f["box"].visible = phase != Phase.CALM and t > -THICK / SPEED
		if not f["box"].visible:
			continue
		var ok := sheltered(p)
		var col := WARM if ok else COLD
		clock.show_face(i, "%.1f" % maxf(0.0, t), col, 1.0 - clampf(t / (WARN_FOR + 3.0), 0.0, 1.0))
		f["hint"].text = tr("IN THE LEE") if ok else tr("IN THE OPEN")
		f["hint"].modulate = col
