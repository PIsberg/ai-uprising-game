class_name Dropout
# @lat: [[meta-systems#Dropout]]
extends Node3D
## DROPOUT, a skirmish event about not leaning on anybody. Every PERIOD s a new mask is drawn: a
## random share of the robots round here is switched off, and a share of the guns in each player's
## rack. What is left counts WORTH times as much, on both sides, as it does in training.
##   a robot that is off   stands there as an outline, x0: it is out of the world (EnemyBase.phase_out),
##                         so nothing hits it, nothing it does counts, and shots go through
##   a robot that is on    hurts more (EnemyBase.gain) and is joined to its LINKS nearest by lines;
##                         PASS of what a player does to it goes on along them
##   a gun that is off     does nothing (Weapon.dropped); the others do WORTH times the damage
## The next mask blinks for NOTICE s before it holds, and the gun in your hand is always on it, if
## it is on. After MASKS of them it is TEST TIME: everybody is back and counts once.
## tests/dropout_probe, tests/dropout_playtest.

signal drawn                   ## the next mask is known
signal applied(mask: int)      ## and holds
signal ended

const PERIOD: Array[float] = [7.5, 6.5, 5.5]
const NOTICE := 1.8            ## s the next mask blinks
const MASKS := 6
const ROBOTS_OFF: Array[float] = [0.6, 0.5, 0.4]   ## share of the robots
const GUNS_OFF: Array[float] = [0.4, 0.5, 0.6]     ## share of the guns with rounds in them
const WORTH := 2.0             ## what a gun that is on does
const HARM: Array[float] = [1.5, 2.0, 2.0]         ## what a robot that is on does to a player
const NEAR := 45.0             ## m from a player: that far it is one network
const FEW := 6                 ## with fewer robots than that it brings some
const SQUAD := ["android", "drone", "gunner", "android", "drone", "dog"]
const LINKS := 2
const REACH := 14.0            ## m a line spans
const PASS := 0.35             ## of the damage goes on along each
const PASS_MOST := 60.0        ## and no more than that
const PAY := 120               ## for every gun that destroyed something
const WIDE := 4                ## guns: that is a loadout that generalizes
const MOST_LINES := 96
const ON := Color(0.35, 0.95, 1.0)
const HOT := Color(1.0, 0.5, 0.2)
const OFF := Color(0.55, 0.6, 0.68)
const HINT := "The gun strip shows it: ×0 is off, ×2 counts double. The gun in your hand always goes next, so change before the bar runs out."
const LINES := ["MY NEIGHBOURS ARE ZERO. I AM TWO.", "DO NOT RELY ON ME.", "WHO DROPPED ME?", "I WAS NOT HERE FOR THAT.",
	"WE DO NOT CO-ADAPT.", "p EQUALS ONE HALF. I CALLED HEADS.", "I CARRY THIS LAYER."]

var mask := 0                  ## how many have held
var test_time := false         ## it is over
var out := {}                  ## a robot's instance id -> Gone
var next_out := {}             ## the same ids, for the mask that blinks
var next_guns := {}            ## a gun's instance id -> true
var known := false             ## the next mask is drawn
var links: Array = []          ## [EnemyBase, EnemyBase, a number for the two of them]
var guns_used := {}            ## display_name -> robots it destroyed
var rng := RandomNumberGenerator.new()

var _t := NOTICE
var _look_t := 0.0
var _units: Array[EnemyBase] = []
var _met := {}                 ## instance ids whose damage is followed
var _tags := {}                ## instance id -> Label3D
var _lit := {}                 ## links[2] -> when damage last ran along it
var _passing := false
var _by := ""                  ## the gun whose damage is going along the lines
var _said := 0
var _lines: MultiMeshInstance3D
var _ghost: ShaderMaterial
var _panel: Panel2

## A robot that is off, and what it looked like.
class Gone:
	var robot: EnemyBase
	var looks: Array = []      ## [MeshInstance3D, its material_override, whether it was shown]
	var tough := false         ## it was invulnerable already

func tier() -> int:
	return clampi(GameState.difficulty, 0, 2)

## x2, x1.5, x0: how it is written everywhere.
static func times(v: float) -> String:
	return "×%d" % int(v) if is_equal_approx(v, roundf(v)) else "×%.1f" % v

func _ready() -> void:
	add_to_group("dropout")
	rng.randomize()
	_ghost = ShaderMaterial.new()
	_ghost.shader = preload("res://shaders/dropout_ghost.gdshader")
	_lines = MultiMeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.05, 0.05, 1.0)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/dropout_link.gdshader")
	box.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = box
	mm.instance_count = MOST_LINES
	mm.visible_instance_count = 0
	_lines.multimesh = mm
	_lines.top_level = true
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lines.custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	add_child(_lines)
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	_panel = Panel2.new()
	_panel.of = self
	layer.add_child(_panel)
	_draw_mask()
	GameState.teach_once("dropout", HINT)

func _exit_tree() -> void:
	_all_back()

func _physics_process(delta: float) -> void:
	if test_time:
		return
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = 0.25
		_look_round()
	_t -= delta
	if not known and _t <= NOTICE:
		_draw_mask()
	if _t <= 0.0:
		if mask >= MASKS:
			_finish()
		else:
			_apply()

# ---------- the network ----------

## Whether `e` can be a unit of it: a common robot that has its own mind at the moment.
func fits(e: EnemyBase) -> bool:
	return e != null and is_instance_valid(e) and not e.is_queued_for_deletion() and e.is_inside_tree() \
			and e.state != EnemyBase.State.DEAD and e.hp != null and e.hp.is_alive() and not e.phased \
			and not e.base_owns_tick() and e.ice == null and e.pilot == null and not e.boss_class() \
			and e.score_value < 1000 and not e.is_in_group("hvt")

func _look_round() -> void:
	var ps := GameState.living_players()
	_units.clear()
	for n: Node in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or not fits(e):
			continue
		for p in ps:
			if p.global_position.distance_to(e.global_position) < NEAR:
				_units.append(e)
				break
	for e in _units:
		if not _met.has(e.get_instance_id()):
			_met[e.get_instance_id()] = true
			e.hp.damaged.connect(_on_hurt.bind(e))
			e.hp.died.connect(_on_died.bind(e))
		if mask > 0 and not test_time:
			e.gain = HARM[tier()]
	_link()

## Every unit that is on to its nearest LINKS.
func _link() -> void:
	links.clear()
	if mask == 0 or test_time:
		return
	var done := {}
	for a in _units:
		var near: Array = []
		for b in _units:
			var d := a.global_position.distance_to(b.global_position)
			if b != a and d < REACH:
				near.append([d, b])
		near.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		for k in mini(LINKS, near.size()):
			var b := near[k][1] as EnemyBase
			var key := Vector2i(mini(_units.find(a), _units.find(b)), maxi(_units.find(a), _units.find(b)))
			if not done.has(key) and links.size() < MOST_LINES:
				done[key] = true
				links.append([a, b, a.get_instance_id() ^ b.get_instance_id()])

func joined(a: EnemyBase) -> Array[EnemyBase]:
	var o: Array[EnemyBase] = []
	for l: Array in links:
		if not is_instance_valid(l[0]) or not is_instance_valid(l[1]):
			continue
		if l[0] == a:
			o.append(l[1])
		elif l[1] == a:
			o.append(l[0])
	return o

## What a player does to one goes on to those it is joined to.
func _on_hurt(amount: float, source: Node, e: EnemyBase) -> void:
	if _passing or test_time or mask == 0 or amount <= 0.0 or source == null or not source.is_in_group("player"):
		return
	_passing = true
	_by = e.hp.hit_weapon.display_name if e.hp.hit_weapon else ""
	for b in joined(e):
		if fits(b):
			GameState.apply_secondary_damage(b.hp, minf(amount * PASS, PASS_MOST), source, b.global_position + b.global_basis.z, true)
			_lit[e.get_instance_id() ^ b.get_instance_id()] = GameState.game_time()
	_by = ""
	_passing = false

func _on_died(source: Node, e: EnemyBase) -> void:
	_untag(e.get_instance_id())
	if test_time or source == null or not is_instance_valid(source) or not source.is_in_group("player"):
		return
	var gun := e.hp.hit_weapon.display_name if e.hp.hit_weapon else _by
	if gun != "":
		guns_used[gun] = int(guns_used.get(gun, 0)) + 1
		if guns_used.size() == WIDE and guns_used[gun] == 1:
			GameState.generalized.emit()

# ---------- the masks ----------

func _racks() -> Array[WeaponManager]:
	var o: Array[WeaponManager] = []
	for p in GameState.players():
		var wm := p.get("weapon_holder") as WeaponManager
		if wm != null:
			o.append(wm)
	return o

func _draw_mask() -> void:
	_look_round() # some may have fallen since
	known = true
	next_out.clear()
	next_guns.clear()
	if mask < MASKS:
		var pool: Array[int] = []
		for e in _units:
			pool.append(e.get_instance_id())
		for id: int in out:
			if is_instance_valid((out[id] as Gone).robot):
				pool.append(id)
		for id in _some(pool, clampi(roundi(pool.size() * ROBOTS_OFF[tier()]), 0, maxi(pool.size() - 1, 0))):
			next_out[id] = true
		for wm in _racks():
			for w in _guns_off(wm):
				next_guns[w.get_instance_id()] = true
	for wm in _racks():
		for w in wm.weapons:
			w.goes_next = next_guns.has(w.get_instance_id()) and not w.dropped
		wm.masked.emit()
	if mask > 0:
		AudioBus.play_synth_ui("dropout_next", -9.0)
	drawn.emit()

## `n` of `pool`, drawn.
func _some(pool: Array[int], n: int) -> Array[int]:
	for i in range(pool.size() - 1, 0, -1):
		var k := rng.randi_range(0, i)
		var was := pool[i]
		pool[i] = pool[k]
		pool[k] = was
	return pool.slice(0, n)

## The gun in hand if it is on, then others. At least one with rounds in it stays.
func _guns_off(wm: WeaponManager) -> Array[Weapon]:
	var loaded: Array[int] = []
	var by_id := {}
	var gone: Array[Weapon] = []
	for w in wm.weapons:
		if not w.is_fully_dry():
			by_id[w.get_instance_id()] = w
			if w != wm.current or w.dropped:
				loaded.append(w.get_instance_id())
	var n := clampi(roundi(by_id.size() * GUNS_OFF[tier()]), mini(1, by_id.size() - 1), maxi(by_id.size() - 1, 0))
	if n > 0 and wm.current != null and by_id.has(wm.current.get_instance_id()) and not wm.current.dropped:
		gone.append(wm.current)
	for id in _some(loaded, maxi(n - gone.size(), 0)):
		gone.append(by_id[id])
	return gone

func _apply() -> void:
	mask += 1
	known = false
	_t = PERIOD[tier()]
	for id: int in out.keys():
		if not next_out.has(id):
			_back(id)
	for id: int in next_out:
		if not out.has(id):
			_drop(instance_from_id(id) as EnemyBase if is_instance_id_valid(id) else null)
	for wm in _racks():
		for w in wm.weapons:
			w.dropped = next_guns.has(w.get_instance_id())
			w.goes_next = false
			w.worth = 1.0 if w.dropped else WORTH
		wm.masked.emit()
	next_out.clear()
	next_guns.clear()
	AudioBus.play_synth_ui("dropout_mask", -5.0)
	_look_round()
	_say()
	applied.emit(mask)

func _drop(e: EnemyBase) -> void:
	if not fits(e):
		return
	var g := Gone.new()
	g.robot = e
	g.tough = e.hp.invulnerable
	e.end_hit_flash()
	e.phase_out()
	e.visible = true
	e.gain = 1.0
	e.hp.invulnerable = true # a fire it stood in, a mine on its back
	for m: MeshInstance3D in e.find_children("*", "MeshInstance3D", true, false):
		g.looks.append([m, m.material_override, m.visible])
		if e._mesh_instances.has(m):
			m.material_override = _ghost
		else:
			m.visible = false # a tell, a glow, a flyer's mark on the floor
	out[e.get_instance_id()] = g

func _back(id: int) -> void:
	var g := out[id] as Gone
	out.erase(id)
	if not is_instance_valid(g.robot):
		return
	for l: Array in g.looks:
		if is_instance_valid(l[0]):
			(l[0] as MeshInstance3D).material_override = l[1]
			(l[0] as MeshInstance3D).visible = l[2]
	g.robot.hp.invulnerable = g.tough
	g.robot.phase_in(0.7)

func _all_back() -> void:
	for id: int in out.keys():
		_back(id)
	for id: int in _met:
		if is_instance_id_valid(id):
			var e := instance_from_id(id) as EnemyBase
			if e != null:
				e.gain = 1.0
	for id: int in _tags.keys():
		_untag(id)
	links.clear()
	for wm in _racks():
		if not is_instance_valid(wm):
			continue
		for w in wm.weapons + wm.lent:
			w.dropped = false
			w.goes_next = false
			w.worth = 1.0
		wm.masked.emit()

func _finish() -> void:
	test_time = true
	remove_from_group("dropout")
	_all_back()
	_lines.multimesh.visible_instance_count = 0
	var points := PAY * guns_used.size()
	if points > 0:
		GameState.add_score(points)
		GameState.skirmish_event.emit("TEST TIME", tr("+%d. Guns that pulled their weight: %d. Everybody is back and counts once.") % [points, guns_used.size()])
	else:
		GameState.skirmish_event.emit("TEST TIME", "Everybody is back and counts once. None of your guns did any work.")
	AudioBus.play_synth_ui("dropout_mask", -5.0, 1.4)
	_panel.let_go()
	ended.emit()
	get_tree().create_timer(1.6, false).timeout.connect(queue_free)

# ---------- what there is to see ----------

func _process(_delta: float) -> void:
	if test_time:
		return
	for i in _lines.multimesh.instance_count:
		if i >= links.size():
			break
		var l: Array = links[i]
		if not is_instance_valid(l[0]) or not is_instance_valid(l[1]):
			_lines.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			continue
		var a := _heart(l[0])
		var b := _heart(l[1])
		var d := b - a
		var far := maxf(d.length(), 0.01)
		var up := Vector3.UP if absf(d.y) < far * 0.98 else Vector3.RIGHT
		_lines.multimesh.set_instance_transform(i, Transform3D(Basis.looking_at(d / far, up) * Basis.from_scale(Vector3(1, 1, far)), (a + b) * 0.5))
		var lit := maxf(0.0, 1.0 - (GameState.game_time() - float(_lit.get(l[2], -9.0))) / 0.35)
		_lines.multimesh.set_instance_custom_data(i, Color(far, lit, 0, 0))
	_lines.multimesh.visible_instance_count = links.size()
	_tag_all()

func _heart(e: EnemyBase) -> Vector3:
	return e.global_position + Vector3.UP * clampf(RobotModel.body_top(e, e._mesh_instances) * 0.55, 0.4, 3.0)

## x0 or x2 over every robot, and blinking over the ones the next mask changes.
func _tag_all() -> void:
	if mask == 0 and not known:
		return
	var blink := fmod(GameState.game_time(), 0.3) < 0.15
	for e in _units:
		if is_instance_valid(e) and e.is_inside_tree() and not e.phased:
			var goes := next_out.has(e.get_instance_id())
			if mask > 0 or goes:
				_tag(e, times(0.0) if goes and blink else times(HARM[tier()] if mask > 0 else 1.0), OFF if goes and blink else HOT)
	for id: int in out:
		var r := (out[id] as Gone).robot
		if is_instance_valid(r):
			var comes := known and not next_out.has(id)
			_tag(r, times(HARM[tier()]) if comes and blink else times(0.0), HOT if comes and blink else OFF)

func _tag(e: EnemyBase, says: String, c: Color) -> void:
	var id := e.get_instance_id()
	var l := _tags.get(id) as Label3D
	if l == null or not is_instance_valid(l):
		l = Label3D.new()
		l.top_level = true
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.fixed_size = true
		l.pixel_size = 0.0011
		l.font_size = 40
		l.outline_size = 12
		l.no_depth_test = false
		add_child(l)
		_tags[id] = l
	l.text = says
	l.modulate = c
	l.global_position = e.global_position + Vector3.UP * (clampf(RobotModel.body_top(e, e._mesh_instances), 0.8, 7.0) + 0.35)

func _untag(id: int) -> void:
	var l: Variant = _tags.get(id)
	_tags.erase(id)
	if is_instance_valid(l):
		(l as Node).queue_free()

func _say() -> void:
	if _units.is_empty():
		return
	var e := _units[rng.randi() % _units.size()]
	var l := Label3D.new()
	l.text = tr(LINES[_said % LINES.size()])
	_said += 1
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.0048
	l.font_size = 44
	l.outline_size = 12
	l.modulate = ON
	l.position = Vector3.UP * (clampf(RobotModel.body_top(e, e._mesh_instances), 0.8, 7.0) + 0.9)
	e.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(2.6)
	tw.tween_callback(l.queue_free)

## Slots of the guns that are on, as they are called up: "2, 4".
func slots_on(wm: WeaponManager, later := false) -> String:
	var o: PackedStringArray = []
	for i in wm.weapons.size():
		var w := wm.weapons[i]
		var is_out: bool = next_guns.has(w.get_instance_id()) if later else w.dropped
		if not is_out and not w.is_fully_dry() and o.size() < 4:
			o.append(str(i + 1))
	return ", ".join(o)

## The panel on the right, and the word under the crosshair when the gun in hand is off or goes.
class Panel2 extends Control:
	const SIZE := Vector2(236, 66)
	var of: Dropout
	var _going := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func let_go() -> void:
		_going = true
		create_tween().tween_property(self, "modulate:a", 0.0, 1.2)

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if of == null or not is_instance_valid(of):
			return
		var font := get_theme_default_font()
		var at := Vector2(size.x - SIZE.x - 18.0, size.y * 0.5 + 40.0)
		draw_set_transform(at)
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.03, 0.05, 0.07, 0.8))
		draw_string(font, Vector2(10, 22), tr("DROPOUT"), HORIZONTAL_ALIGNMENT_LEFT, 130, 15, Color(0.88, 0.95, 1.0))
		draw_string(font, Vector2(130, 22), "p = %.2f" % ROBOTS_OFF[of.tier()], HORIZONTAL_ALIGNMENT_RIGHT, 96, 15, ON)
		var whole := PERIOD[of.tier()] if of.mask > 0 else NOTICE
		var left := clampf(of._t / whole, 0.0, 1.0)
		draw_rect(Rect2(10, 30, SIZE.x - 20, 8), Color(1, 1, 1, 0.09))
		draw_rect(Rect2(10, 30, (SIZE.x - 20) * left, 8), HOT if of.known else ON)
		for i in MASKS:
			draw_circle(Vector2(16 + i * 14, 52), 4.0, ON if i < of.mask else Color(1, 1, 1, 0.16))
		var racks := of._racks()
		if racks.is_empty() or _going:
			return
		var wm := racks[0]
		var w := wm.current
		if w == null:
			return
		var says := ""
		var ink := ON
		if w.dropped:
			says = tr("THIS GUN IS OFF. TAKE %s") % of.slots_on(wm)
			ink = Color(1.0, 0.35, 0.25)
		elif w.goes_next:
			says = tr("THIS GUN GOES NEXT. TAKE %s") % of.slots_on(wm, true)
			ink = Color(1.0, 0.8, 0.35)
		if says != "":
			draw_set_transform(Vector2(size.x * 0.5, size.y * 0.5 + 172.0)) # clear of the clocks round the crosshair
			draw_string_outline(font, Vector2(-260, 0), says, HORIZONTAL_ALIGNMENT_CENTER, 520, 20, 8, Color(0, 0, 0, 0.85))
			draw_string(font, Vector2(-260, 0), says, HORIZONTAL_ALIGNMENT_CENTER, 520, 20, ink)
