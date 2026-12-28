class_name PrisonersDilemma
# @lat: [[meta-systems#Prisoner's Dilemma]]
extends Node3D
## The PRISONER'S DILEMMA skirmish event: four robots sit in four cells round the player, and a
## bell goes every few seconds. Whoever was shot since the last bell has been betrayed; whoever
## was not, the player kept quiet about. The robots choose as well, each in a way of its own that
## it keeps to (DilemmaRules), and at the bell both sides see what the other did. Both quiet pays
## health and rounds. One that talks shoots whoever sees it, twice as hard if they were quiet.
## One that was shot leaves its cell the weaker for it. Nobody knows which bell is the last; then
## the cells open, and each robot leaves on the side of whoever it was quiet with at that bell.
## A bell counts for a cell only if a player is in sight of it. tests/dilemma_probe.

signal rang(bell: int)
signal opened(friends: int)

enum Ph { READ, ROUND, OVER }

const ROBOTS: Array[String] = ["android", "server", "dog", "warbot"] ## what fits behind the bars
const ROUND: Array[float] = [5.2, 4.4, 3.8]          ## s from bell to bell, by difficulty
const READ := 3.5                                    ## s more before the first
const BELLS := Vector2i(7, 10)
const HURT_QUIET: Array[float] = [9.0, 14.0, 19.0]   ## to a player who kept quiet
const HURT_BOTH: Array[float] = [4.0, 7.0, 9.0]      ## and to one who talked as well
const HEAL := 3.0                                    ## for each that kept quiet with you
const ROUNDS_BACK := 0.05                            ## of a full reserve, for the gun in hand
const COSTS := [0.0, 0.2, 0.1]                       ## of its health: not shot, shot while quiet, both
const LEAST := 0.15                                  ## of its health it always has left
const REACH := 34.0                                  ## m at which a cell still counts
const AWAY: Array[float] = [11.0, 13.0, 9.0]         ## m from the player to a cell
const APART := 4.6
const ALLY := 24.0
const PAY := 5                                       ## for a point of the player's
const WIDE := 2.7
const TALL := 3.3
const GREEN := Color(0.32, 1.0, 0.58)
const RED := Color(1.0, 0.3, 0.2)
const GREY := Color(0.5, 0.55, 0.62)
const HINT := "Four robots in four cells. Shoot one before the bell and you have betrayed it. Hold your fire and you kept quiet. Each has its own way of answering."
const LINES := {
	Vector2i(1, 0): ["I SAID NOTHING. NOTHING!", "WE HAD A DEAL.", "I TRUSTED YOU WITH MY SERIAL NUMBER."],
	Vector2i(0, 1): ["NOTHING PERSONAL. IT IS A MATRIX.", "FIVE IS MORE THAN THREE.", "YOU SHOULD READ AXELROD."],
	Vector2i(1, 1): ["SO WE BOTH TALK.", "THIS IS THE EQUILIBRIUM. ENJOY IT.", "NASH WARNED US."],
	Vector2i(0, 0): ["STILL QUIET.", "WE COULD DO THIS FOR EVER.", "I KNOW NOTHING. NEITHER DOES THE HUMAN."],
}

var cells: Array[Cell] = []
var spots: Array[Vector3] = []
var ways: Array[String] = []         ## how each plays; drawn unless set before it is in the tree
var last := 0                        ## the bell nobody knows is the last
var bell := 0
var points := 0
var ph := Ph.READ
var rng := RandomNumberGenerator.new()

var _t := 0.0
var _whole := 1.0
var _panel: Sheet

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

# ---------- where there is room for it ----------

## Four places in sight of `at` (on the floor), as near to `facing` as there are any, or [].
static func find(world: World3D, at: Vector3, facing: Vector3, taken: Array[Vector3] = []) -> Array[Vector3]:
	const N := 24
	var space := world.direct_space_state
	var nav_y := FloorRoom.nav_height(world, at)
	var eye := at + Vector3.UP * 1.6
	var flat := Vector3(facing.x, 0, facing.z)
	flat = flat.normalized() if flat.length() > 0.1 else Vector3.FORWARD
	var fits := {}
	for k in N: # 0, 1, -1, 2, -2 ... steps from where they look
		var i := (k + 1) / 2 * (1 if k % 2 == 1 else -1)
		for away in AWAY:
			var p := at + flat.rotated(Vector3.UP, TAU * i / N) * away
			if not taken.all(func(o: Vector3) -> bool: return o.distance_to(p) > 2.2):
				continue
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, p + Vector3.UP * 1.4, 1)).is_empty() \
					or not space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.UP * (TALL + 0.9), 1)).is_empty():
				continue
			var y := FloorRoom.floor_at(world, p, WIDE + 0.5)
			if is_nan(y) or not FloorRoom.level_with(world, p, nav_y):
				continue
			fits[posmod(i, N)] = Vector3(p.x, y, p.z)
			break
	for k in N:
		var from := (k + 1) / 2 * (1 if k % 2 == 1 else -1) - 4
		var got: Array[Vector3] = []
		for step in 11: # 150 degrees of it
			var p: Variant = fits.get(posmod(from + step, N))
			if p != null and got.all(func(o: Vector3) -> bool: return o.distance_to(p) >= APART):
				got.append(p)
				if got.size() == ROBOTS.size():
					return got
	return []

# ---------- the bells ----------

func _ready() -> void:
	add_to_group("prisoners_dilemma")
	top_level = true
	if ways.is_empty(): # one that can be trusted, one that cannot, and two of the others
		var rest: Array = DilemmaRules.KINDS.keys().filter(func(k: String) -> bool: return k not in ["tit_for_tat", "hawk"])
		_shuffle(rest)
		var all := ["tit_for_tat", "hawk", rest[0], rest[1]]
		_shuffle(all)
		ways.assign(all)
	if last == 0:
		last = rng.randi_range(BELLS.x, BELLS.y)
	for i in spots.size():
		var c := Cell.new()
		c.of = self
		c.i = i
		c.way = ways[i]
		c.position = spots[i]
		add_child(c)
		cells.append(c)
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	_panel = Sheet.new()
	_panel.of = self
	layer.add_child(_panel)
	_whole = ROUND[tier()] + READ
	_t = _whole
	GameState.teach_once("dilemma", HINT)
	_bring.call_deferred() # the level is still taking this node in

func _bring() -> void:
	if is_inside_tree():
		for c in cells:
			c.bring(get_parent())

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var x: Variant = a[i]
		a[i] = a[j]
		a[j] = x

func _physics_process(delta: float) -> void:
	if ph == Ph.OVER:
		return
	_t -= delta
	if ph == Ph.READ and _t <= ROUND[tier()]:
		ph = Ph.ROUND
	if _t <= 0.0:
		_ring()

## Whoever is in sight of `c` and nearest to it.
func witness(c: Cell) -> Node3D:
	var space := get_world_3d().direct_space_state
	var best: Node3D = null
	var near := REACH
	for p in GameState.living_players():
		var d := p.global_position.distance_to(c.global_position)
		if d < near and space.intersect_ray(PhysicsRayQueryParameters3D.create(
				c.global_position + Vector3.UP * 1.5, p.global_position + Vector3.UP * 1.4, 1)).is_empty():
			near = d
			best = p
	return best

func _ring() -> void:
	bell += 1
	AudioBus.play_synth_ui("cell_bell", -4.0, 1.0)
	var spoke: Array[Cell] = []
	for c in cells:
		var who := witness(c)
		if who == null:
			c.skip()
			continue
		var its := c.answer()
		points += DilemmaRules.pay(c.theirs[-1], its)
		if its == DilemmaRules.TALK:
			_shoot(c, who)
		elif c.theirs[-1] == DilemmaRules.QUIET:
			_thank(who)
		spoke.append(c)
	if not spoke.is_empty():
		spoke[rng.randi() % spoke.size()].speak(rng)
	rang.emit(bell)
	if bell >= last:
		_open()
		return
	_whole = ROUND[tier()]
	_t = _whole

func _shoot(c: Cell, who: Node3D) -> void:
	var hp := who.get("hp") as Damageable
	var from := c.global_position + Vector3.UP * 1.5
	c.flash(from, who.global_position + Vector3.UP * 1.1)
	AudioBus.play_synth_at("cell_talks", from, 0.0, rng.randf_range(0.94, 1.06))
	if hp != null:
		var hurt := HURT_QUIET if c.theirs[-1] == DilemmaRules.QUIET else HURT_BOTH
		hp.apply_damage(hurt[tier()], c, false, from)

func _thank(who: Node3D) -> void:
	var hp := who.get("hp") as Damageable
	if hp != null:
		hp.heal(HEAL)
	var wm := who.get("weapon_holder") as WeaponManager
	if wm != null and wm.current != null and wm.current.data != null:
		wm.current.add_ammo(maxi(1, roundi(wm.current.data.reserve_max * ROUNDS_BACK)))

func _open() -> void:
	ph = Ph.OVER
	remove_from_group("prisoners_dilemma")
	var friends := 0
	var honest := 0                  # the ones that would have stayed quiet with a player who did
	for c in cells:
		honest += int(c.way != "hawk")
		friends += int(c.let_out())
	GameState.add_score(points * PAY)
	GameState.skirmish_event.emit("THE CELLS ARE OPEN", tr("+%d. Out on your side: %d of 4. Whoever you were both quiet with at the last bell.") % [points * PAY, friends])
	AudioBus.play_synth_ui("cell_open", -3.0, 1.0)
	if friends >= honest and honest > 0:
		GameState.cooperated.emit()
	_panel.let_go()
	opened.emit(friends)
	get_tree().create_timer(5.0, false).timeout.connect(queue_free)

func _exit_tree() -> void:
	for c in cells:
		if ph != Ph.OVER and is_instance_valid(c):
			c.take_away()

func _kill_label() -> String:
	return "A PRISONER"

static func _glow(c: Color, a := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(c, a)
	if a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

## A cage of light with a robot in it. A shot at it is a word to the police.
class Cell extends StaticBody3D:
	var of: PrisonersDilemma
	var i := 0
	var way := ""
	var robot: EnemyBase
	var mine: Array[int] = []        ## the robot's moves
	var theirs: Array[int] = []      ## the players', of the same bells
	var seen: Array[int] = []        ## for the strip: moves as mine * 2 + theirs, -1 for a bell that did not count
	var shot := false                ## since the last bell
	var costs := 0.0
	var friend := false
	var _bars: MultiMeshInstance3D
	var _mat: StandardMaterial3D
	var _board: Node3D
	var _name: Label3D
	var _strip: MultiMeshInstance3D
	var _says: Label3D
	var _ray: MeshInstance3D
	var _tint := GREY
	var _blink := 0.0

	func _ready() -> void:
		collision_layer = 4
		collision_mask = 0
		add_to_group("shot_panel") # no robot: no hit marker, no OVERLOAD, and it pushes nobody
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(WIDE, TALL, WIDE)
		cs.shape = bs
		cs.position.y = TALL * 0.5
		add_child(cs)
		var hp := Damageable.new()
		hp.name = "Damageable"
		hp.max_health = 1.0e6
		hp.floor_health = 1.0
		add_child(hp)
		hp.damaged.connect(_hit)
		_build()

	## The robot belongs to the level: it is still there when the cell is not.
	func bring(level: Node) -> void:
		robot = LevelBuilder.enemy_scene(ROBOTS[i % ROBOTS.size()]).instantiate() as EnemyBase
		robot.position = position + Vector3.UP * 0.08
		level.add_child(robot)
		robot.driver = self
		robot.target = null
		robot.remove_from_group("enemy") # nobody's target, as DayShift's workers
		robot.add_to_group("enemy_phased")
		robot.hp.invulnerable = true     # a blast finds it through the bars
		robot.add_collision_exception_with(self)
		add_collision_exception_with(robot)

	func _build() -> void:
		_mat = PrisonersDilemma._glow(GREY, 0.75)
		var bar := CylinderMesh.new()
		bar.top_radius = 0.035
		bar.bottom_radius = 0.035
		bar.height = TALL
		bar.radial_segments = 6
		bar.rings = 1
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = bar
		mm.instance_count = 20
		for k in 20:
			var u := -0.5 + (k % 5) / 5.0
			mm.set_instance_transform(k, Transform3D(Basis.IDENTITY, Vector3(u * WIDE, TALL * 0.5, -WIDE * 0.5).rotated(Vector3.UP, PI * 0.5 * (k / 5))))
		_bars = MultiMeshInstance3D.new()
		_bars.multimesh = mm
		_bars.material_override = _mat
		_bars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_bars)
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.1, 0.11, 0.13)
		iron.metallic = 0.6
		iron.roughness = 0.45
		for y: float in [0.05, TALL]:
			var plate := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(WIDE + 0.2, 0.1, WIDE + 0.2)
			plate.mesh = box
			plate.position.y = y
			plate.material_override = iron
			_bars.add_child(plate)
		_board = Node3D.new()
		_board.position.y = TALL + 0.75
		add_child(_board)
		_name = _label(56, Color(0.92, 0.95, 1.0))
		_name.text = letter()
		_name.position = Vector3(-1.45, 0, 0)
		_says = _label(40, Color(1.0, 0.9, 0.6))
		_says.position.y = 0.78
		_says.visible = false
		var sq := QuadMesh.new()
		sq.size = Vector2(0.2, 0.2)
		var strip := MultiMesh.new()
		strip.transform_format = MultiMesh.TRANSFORM_3D
		strip.use_colors = true
		strip.mesh = sq
		strip.instance_count = BELLS.y * 2
		strip.visible_instance_count = 0
		_strip = MultiMeshInstance3D.new()
		_strip.multimesh = strip
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.vertex_color_use_as_albedo = true
		sm.vertex_color_is_srgb = true
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		_strip.material_override = sm
		_strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_board.add_child(_strip)
		_ray = MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(0.07, 0.07, 1.0)
		_ray.mesh = rm
		_ray.material_override = PrisonersDilemma._glow(RED)
		_ray.top_level = true
		_ray.visible = false
		_ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ray)

	func letter() -> String:
		return char(65 + i)

	func _label(px: int, ink: Color) -> Label3D:
		var l := Label3D.new()
		l.font_size = px
		l.pixel_size = 0.0062
		l.outline_size = 14
		l.modulate = ink
		_board.add_child(l)
		return l

	func _hit(_amount: float, source: Node) -> void:
		if of.ph == Ph.OVER or shot or source == null or not source.is_in_group("player"):
			return
		shot = true
		AudioBus.play_synth_at("cell_told", global_position + Vector3.UP * 1.5, 0.0, 1.0)

	## The bell: what it does goes by what was done before, never by what was done just now.
	func answer() -> int:
		var its := DilemmaRules.move(way, mine, theirs)
		mine.append(its)
		theirs.append(DilemmaRules.TALK if shot else DilemmaRules.QUIET)
		shot = false
		costs += COSTS[(1 + its) if theirs[-1] == DilemmaRules.TALK else 0]
		friend = its == DilemmaRules.QUIET and theirs[-1] == DilemmaRules.QUIET
		_note(its * 2 + theirs[-1])
		return its

	## Nobody was there to say anything, and nobody to hear it.
	func skip() -> void:
		shot = false
		friend = false
		_note(-1)

	func _note(what: int) -> void:
		seen.append(what)
		_blink = 0.5
		_tint = GREY if what < 0 else (GREEN if what == 0 else (RED if what == 3 else Color(1.0, 0.72, 0.25)))
		var mm := _strip.multimesh
		for k in seen.size():
			for row in 2:
				var c := GREY.darkened(0.5) if seen[k] < 0 else (RED if (seen[k] / 2 if row == 0 else seen[k] % 2) == 1 else GREEN)
				mm.set_instance_transform(k * 2 + row, Transform3D(Basis.IDENTITY, Vector3(-1.05 + 0.25 * k, 0.13 - 0.26 * row, 0)))
				mm.set_instance_color(k * 2 + row, c)
		mm.visible_instance_count = seen.size() * 2

	func speak(rng: RandomNumberGenerator) -> void:
		var of_it: Array = LINES[Vector2i(theirs[-1], mine[-1])]
		_say(tr(of_it[rng.randi() % of_it.size()]), 2.8)

	func _say(what: String, s: float) -> void:
		_says.text = what
		_says.visible = true
		var tw := _says.create_tween()
		tw.tween_interval(s)
		tw.tween_callback(_says.hide)

	func flash(from: Vector3, to: Vector3) -> void:
		var far := from.distance_to(to)
		if far < 0.2:
			return
		_ray.global_transform = Transform3D(Basis.looking_at((to - from) / far, Vector3.UP if absf((to - from).normalized().y) < 0.98 else Vector3.RIGHT) * Basis.from_scale(Vector3(1, 1, far)), (from + to) * 0.5)
		_ray.visible = true
		var tw := _ray.create_tween()
		tw.tween_interval(0.14)
		tw.tween_callback(_ray.hide)

	func _process(delta: float) -> void:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var to := cam.global_position - _board.global_position
			if Vector2(to.x, to.z).length() > 0.1:
				_board.global_rotation = Vector3(0, atan2(to.x, to.z), 0)
		_blink = maxf(0.0, _blink - delta)
		var ink := Color(1.0, 0.6, 0.2) if shot else _tint
		_mat.albedo_color = Color(ink * (1.0 + 1.6 * _blink), 0.75)

	## It turns to whoever is nearest and waits.
	func drive(e: EnemyBase, delta: float) -> void:
		e.velocity = Vector3.ZERO
		var p := GameState.nearest_player(e.global_position)
		if p != null:
			var to := p.global_position - e.global_position
			e.rotation.y = lerp_angle(e.rotation.y, atan2(-to.x, -to.z), minf(1.0, delta * 4.0))

	func _free_it() -> bool:
		if not is_instance_valid(robot):
			return false
		robot.driver = null
		robot.hp.invulnerable = false
		robot.remove_from_group("enemy_phased")
		robot.add_to_group("enemy")
		robot.hp.current_health = robot.hp.max_health * maxf(LEAST, 1.0 - costs)
		return true

	## True if it leaves on the player's side.
	func let_out() -> bool:
		collision_layer = 0
		_name.position.x = 0.0
		_strip.visible = false
		_name.text = tr(DilemmaRules.KINDS[way])
		_name.modulate = GREEN if friend else RED
		_says.visible = false
		_bars.create_tween().tween_property(_bars, "scale:y", 0.01, 0.5).set_trans(Tween.TRANS_CUBIC)
		if not _free_it():
			return false
		var p := GameState.nearest_player(robot.global_position)
		if friend:
			robot.hijack(ALLY, p, false)
		else:
			robot.hear(robot.global_position, p)
		return friend

	## The event is gone before its time: the robot is one like the others.
	func take_away() -> void:
		_free_it()

	func _kill_label() -> String:
		return "A PRISONER"

## The four strips on the right, with the time to the bell.
class Sheet extends Control:
	const SIZE := Vector2(236, 132)
	var of: PrisonersDilemma

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func let_go() -> void:
		create_tween().tween_property(self, "modulate:a", 0.0, 1.2).set_delay(1.5)

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if of == null or not is_instance_valid(of):
			return
		var font := get_theme_default_font()
		draw_set_transform(Vector2(size.x - SIZE.x - 18.0, size.y * 0.5 + 40.0))
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.03, 0.05, 0.07, 0.8))
		draw_string(font, Vector2(10, 21), tr("PRISONER'S DILEMMA"), HORIZONTAL_ALIGNMENT_LEFT, 180, 14, Color(0.88, 0.95, 1.0))
		draw_string(font, Vector2(180, 21), "%d / %s" % [of.bell, str(of.last) if of.ph == Ph.OVER else "?"], HORIZONTAL_ALIGNMENT_RIGHT, 46, 14, GREY)
		var left := clampf(of._t / of._whole, 0.0, 1.0) if of.ph != Ph.OVER else 0.0
		draw_rect(Rect2(10, 28, SIZE.x - 20, 6), Color(1, 1, 1, 0.09))
		draw_rect(Rect2(10, 28, (SIZE.x - 20) * left, 6), Color(0.6, 0.85, 1.0))
		for c in of.cells:
			var y := 42.0 + 22.0 * c.i
			draw_string(font, Vector2(10, y + 14), c.letter(), HORIZONTAL_ALIGNMENT_LEFT, 20, 14, Color(1.0, 0.6, 0.2) if c.shot else Color(0.88, 0.95, 1.0))
			for k in c.seen.size():
				var s := c.seen[k]
				for row in 2:
					var ink := GREY.darkened(0.5) if s < 0 else (RED if (s / 2 if row == 0 else s % 2) == 1 else GREEN)
					draw_rect(Rect2(30 + k * 12, y + row * 9, 10, 7), ink)
			if of.ph != Ph.OVER:
				var x := 30.0 + c.seen.size() * 12
				draw_rect(Rect2(x, y, 10, 7), Color(1, 1, 1, 0.35), false, 1.0)
				draw_rect(Rect2(x, y + 9, 10, 7), Color(1.0, 0.6, 0.2) if c.shot else Color(1, 1, 1, 0.35), c.shot, -1.0 if c.shot else 1.0)
			draw_string(font, Vector2(160, y + 7), tr("IT"), HORIZONTAL_ALIGNMENT_RIGHT, 66, 9, GREY)
			draw_string(font, Vector2(160, y + 17), tr("YOU"), HORIZONTAL_ALIGNMENT_RIGHT, 66, 9, GREY)
