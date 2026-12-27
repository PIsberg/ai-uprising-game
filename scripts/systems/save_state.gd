class_name SaveState
# @lat: [[enemies#Targets That Keep a Save]]
extends Node3D
## A high-value target (task type `assassinate`) keeps a save of itself. It stands where the
## target stood when it saved, a still picture of it in light, with a line from the target to it
## and how old it is written over it. Bring the target down while there is one, and it is put back
## there with the health it had then.
##
## Three ways out of that. Shoot the save first. Bring the target down while it has none. Or hurt
## it while it is saving, when it stands still for two seconds: then the save is corrupt, it does
## not know, and what is put back from it falls apart.
##
## It has room for `saves` in all, so whoever never understands any of this wins too, later.
##
## The target cannot die while there is a save (Damageable.floor_health): what brings it down to
## the floor puts it back. A HIJACK is out of this: what burns out on the player's side is gone.
## tests/save_state_probe.

signal saved(spoilt: bool)
signal put_back(spoilt: bool)
signal save_lost

const SAVES := 3               ## in all, with the one it comes with
const SAVE_TIME := [2.8, 2.3, 1.9] ## s it stands still for one: EASY, NORMAL, HARD
const EVERY := 7.0             ## s without a save before it makes the next: what shooting one buys
const AGAIN := 0.6             ## s, when it has just been put back: it has learnt that much. Guns with a
                               ## streak behind them hit for 90 to 250, so later is too late for it
const SPOIL := 0.15            ## of its health, taken while it saves: that save is corrupt
const TOUGH := 80.0            ## health of a save
const GONE_FOR := 0.6          ## s between here and there
const FALLS_APART := 0.9       ## s after it came out of a corrupt one
const SLOW_START := 0.9        ## s before it attacks again
const FRESH := 0.5             ## s before it can be hurt: or the round that is on its way to the save has it
const CHEST := 1.1
const TALLER := 1.5            ## what a robot has on its back stands above its own height: so far up it prints
const NEAR := 34.0             ## m from a player: told once what this is
const GOOD := Color(0.25, 1.0, 0.62)
const BAD := Color(1.0, 0.16, 0.22)
const SKIN := preload("res://shaders/saved_robot.gdshader")
const TEACH := "This one keeps a SAVE of itself and is put back from it. Shoot the save first. Or hurt the robot while it is saving: that save is corrupt."

class Save extends StaticBody3D:
	var hp: Damageable
	var health := 0.0
	var made := 0.0      ## GameState.game_time()
	var spoilt := false
	var skin: ShaderMaterial
	var text: Label3D
	var high := 2.0

var robot: EnemyBase
var room := SAVES              ## saves it can still make
var save: Save = null
var times := 0                 ## it was put back

var _writing: Save = null      ## the one it is making now
var _t := 0.0                  ## s into that
var _hurt := 0.0               ## taken since it began
var _since := 0.0              ## s without a save
var _away := 0.0               ## s until it is put back
var _dying := 0.0              ## s until what came out of a corrupt save falls apart
var _by: Node = null           ## who brought it down
var _fresh := 0.0              ## s until what was put back can be hurt
var _tick := 0
var _high := 2.0               ## m, how tall it is
var _chatter := 0.0
var _line: Tether
var _word: Label3D
var _word_left := 0.0

func _ready() -> void:
	_line = Tether.make(GOOD, GOOD)
	add_child(_line)
	_word = _label(self, 54)
	_word.visible = false
	robot.hp.damaged.connect(_on_hurt)
	robot.hp.died.connect(_on_died)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(robot) or robot.is_queued_for_deletion():
		queue_free()
		return
	_tick += 1
	if _away > 0.0:
		_away -= delta
		if _away <= 0.0:
			_put_back()
		return
	if _dying > 0.0:
		_dying -= delta
		if _dying <= 0.0:
			_fall_apart()
		return
	if _fresh > 0.0:
		_fresh -= delta
		if _fresh <= 0.0:
			robot.hp.invulnerable = false
	if _tick == 12: # it stands on its feet by now
		_begin()
		_finish(false)
	if _writing != null and (robot._emp_t > 0.0 or robot.is_launched() or robot.hijacked or robot.rogue):
		_finish(true) # it was disturbed: no way to know what it wrote
	_floor()
	if _tick < 12 or save != null or _writing != null or room <= 0:
		if save != null or _writing != null:
			_since = 0.0
		return
	_since += delta
	if _since >= EVERY and robot.state not in [EnemyBase.State.IDLE, EnemyBase.State.PATROL] \
			and robot.ice == null and not robot.phased and not robot.base_owns_tick():
		_begin()

## While there is a save it cannot die, unless it is the player's.
func _floor() -> void:
	robot.hp.floor_health = 1.0 if save != null and not robot.hijacked and not robot.rogue else 0.0

func _process(delta: float) -> void:
	if not is_instance_valid(robot):
		return
	_word_left = maxf(0.0, _word_left - delta)
	_word.visible = _writing != null or _word_left > 0.0
	_word.global_position = robot.global_position + Vector3.UP * (_high + 0.95) # over what it thinks
	if _writing != null:
		_word.text = "%s\n%d %%" % [tr("SAVING. DO NOT SWITCH OFF"), int(100.0 * _done())]
		_writing.skin.set_shader_parameter("done", _done() * TALLER)
	var there := save if save != null else null
	if there == null or (Watermark.now != null and Watermark.now.hides(robot)):
		_line.visible = false # it would give away where a robot is that has been cut out of the picture
		return
	_line.span(robot.global_position + Vector3.UP * CHEST, there.global_position + Vector3.UP * CHEST, 0.1 if _away <= 0.0 else 0.3)
	_line.charge(0.45 if _away <= 0.0 else 1.6, 1.0, 0.0)
	var s := int(GameState.game_time() - there.made)
	there.text.text = tr("SAVE CORRUPT") if there.spoilt else \
		"%s\n%d %%" % [tr("SAVED %s AGO") % ("%d:%02d" % [s / 60, s % 60]), int(100.0 * there.health / robot.hp.max_health)]

func _done() -> float:
	return clampf(_t / _takes(), 0.0, 1.0)

static func _takes() -> float:
	return float(SAVE_TIME[clampi(GameState.difficulty, 0, SAVE_TIME.size() - 1)])

# ---------- it saves ----------

func _begin() -> void:
	room -= 1
	_t = 0.0
	_hurt = 0.0
	_chatter = 0.0
	_writing = _make()
	robot.driver = self
	robot._think("save")

## EnemyBase.driver. It stands still for this, and it stands still while what came out of a
## corrupt save finds out.
func drive(e: EnemyBase, delta: float) -> void:
	e._decelerate()
	e.velocity.y = move_toward(e.velocity.y, 0.0, 20.0 * delta)
	e._apply_gravity(delta)
	e.move_and_slide()
	if _writing == null:
		return
	_writing.global_position = e.global_position
	_t += delta
	_chatter -= delta
	if _chatter <= 0.0:
		_chatter = 0.42
		AudioBus.play_synth_at("save_write", e.global_position + Vector3.UP, 0.0, 0.85 + 0.4 * _done())
	if _t >= _takes():
		_finish(false)

func _finish(spoilt: bool) -> void:
	save = _writing
	_writing = null
	if robot.driver == self:
		robot.driver = null
	save.health = robot.hp.current_health
	save.made = GameState.game_time()
	save.spoilt = spoilt
	save.collision_layer = 4 # what a player's shot looks for; nobody bumps into it
	save.text.visible = true
	save.skin.set_shader_parameter("done", 99.0)
	save.skin.set_shader_parameter("foot", save.global_position.y)
	if spoilt:
		save.skin.set_shader_parameter("spoilt", 1.0)
		save.skin.set_shader_parameter("col", BAD)
		save.text.modulate = BAD.lerp(Color.WHITE, 0.35) * 1.3
		_line.paint(BAD, BAD)
	else:
		_line.paint(GOOD, GOOD)
	if _tick > 12:
		AudioBus.play_synth_at("save_corrupt" if spoilt else "save_done", save.global_position + Vector3.UP, 2.0)
	_floor()
	var p := GameState.nearest_player(save.global_position)
	if p != null and p.global_position.distance_to(save.global_position) < NEAR:
		GameState.teach_once("save_state", TEACH)
	saved.emit(spoilt)

func _on_hurt(amount: float, by: Node) -> void:
	if _writing != null:
		_hurt += amount
		if _hurt >= robot.hp.max_health * SPOIL and robot.hp.is_alive():
			_finish(true)
		return
	if save != null and _away <= 0.0 and _dying <= 0.0 and robot.hp.floor_health > 0.0 \
			and robot.hp.current_health <= robot.hp.floor_health + 0.01:
		robot.hp.invulnerable = true # what comes in with the same blast
		_by = by
		_roll_back.call_deferred() # not in the middle of a hit

# ---------- it is put back ----------

func _roll_back() -> void:
	if not is_instance_valid(robot):
		return
	if save == null: # the same blast took it
		_finish_off()
		return
	if robot.ice != null:
		(robot.ice as IceShell).thaw()
	var at := robot.global_position + Vector3.UP
	AudioBus.play_synth_at("tape_rewind", at, 3.0)
	_burst(at, BAD if save.spoilt else GOOD)
	robot._emp_t = 0.0
	robot._launch_t = 0.0
	robot.velocity = Vector3.ZERO
	robot.phase_out()
	_away = GONE_FOR

func _put_back() -> void:
	times += 1
	robot.global_transform = Transform3D(save.global_basis.orthonormalized().scaled(robot.global_basis.get_scale()), save.global_position)
	robot.reset_physics_interpolation()
	robot.phase_in(SLOW_START)
	var spoilt := save.spoilt
	if spoilt:
		_dying = FALLS_APART
		robot.driver = self
		_say("SAVE CORRUPT", BAD, FALLS_APART)
		AudioBus.play_synth_at("save_corrupt", robot.global_position + Vector3.UP, 4.0, 0.8)
	else:
		_fresh = FRESH
		robot.hp.current_health = clampf(save.health, 1.0, robot.hp.max_health)
		robot.hp.health_changed.emit(robot.hp.current_health, robot.hp.max_health)
		_say("RESTORED" if room > 0 else "NO ROOM FOR ANOTHER SAVE", GOOD, 2.5)
		robot._think("rolled_back")
		_burst(robot.global_position + Vector3.UP, GOOD)
	_drop_save()
	_since = EVERY - AGAIN
	put_back.emit(spoilt)

func _fall_apart() -> void:
	robot.driver = null
	GameState.note_corrupt_save(robot.global_position + Vector3.UP)
	_finish_off()

func _finish_off() -> void:
	robot.hp.floor_health = 0.0
	robot.hp.invulnerable = false
	robot.hp.warded_by = null
	robot.hp.current_health = minf(robot.hp.current_health, 1.0) # a shield on it takes its share of what comes now
	robot.hp.apply_damage(robot.hp.max_health + 999.0, _by if is_instance_valid(_by) else null, false, null, true)

func _on_died(_source: Node) -> void:
	if _writing != null:
		_writing.queue_free()
		_writing = null
	if save != null:
		_drop_save()
	_line.visible = false
	set_physics_process(false)
	set_process(false)
	_word.visible = false
	get_tree().create_timer(2.0, false).timeout.connect(queue_free)

# ---------- a save ----------

func _make() -> Save:
	var s := Save.new()
	s.collision_layer = 0 # not before it is done: the robot stands in it
	s.collision_mask = 0
	s.add_to_group("shot_panel") # Damageable: no robot, no hit marker, no OVERLOAD, and it pushes nobody
	for c in robot.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape:
			s.add_child(c.duplicate())
	s.hp = Damageable.new()
	s.hp.name = "Damageable"
	s.hp.max_health = TOUGH
	s.add_child(s.hp)
	s.hp.damaged.connect(_save_hit.bind(s))
	s.hp.died.connect(_save_shot.bind(s))
	s.skin = ShaderMaterial.new()
	s.skin.shader = SKIN
	s.skin.set_shader_parameter("col", GOOD)
	s.high = maxf(1.2, RobotModel.body_top(robot, robot.find_children("*", "MeshInstance3D", true, false)))
	_high = s.high
	s.skin.set_shader_parameter("high", s.high)
	s.skin.set_shader_parameter("foot", robot.global_position.y)
	if robot._visual_root != null:
		var copy := robot._visual_root.duplicate(0) as Node3D # no signals, no groups, no scripts: a picture
		for n in copy.find_children("*", "", true, false):
			if n is AnimationPlayer or n is Light3D or n is CPUParticles3D or n is GPUParticles3D or n is Label3D or n is AudioStreamPlayer3D:
				n.free()
			elif n is GeometryInstance3D:
				var g := n as GeometryInstance3D
				g.material_override = s.skin
				g.material_overlay = null
				g.layers = 1 # also of one that has been cut out of the picture (Watermark)
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.add_child(copy)
	s.text = _label(s, 46)
	s.text.position.y = s.high + 0.45
	s.text.visible = false
	add_child(s)
	s.global_transform = robot.global_transform
	return s

func _save_hit(_amount: float, by: Node, s: Save) -> void:
	s.skin.set_shader_parameter("hurt", 1.0 - s.hp.current_health / TOUGH)
	if by != null and by.is_in_group("player"):
		GameState.register_hit() # no miss: the grade counts accuracy

func _save_shot(_by_whom: Node, s: Save) -> void:
	if s != save:
		return
	if _away > 0.0:
		return # it is on its way out of this one
	AudioBus.play_synth_at("save_gone", s.global_position + Vector3.UP, 3.0)
	_burst(s.global_position + Vector3.UP, BAD if s.spoilt else GOOD)
	_say("SAVE DELETED", BAD, 1.6)
	_drop_save()
	save_lost.emit()

func _drop_save() -> void:
	save.queue_free()
	save = null
	_since = 0.0
	if is_instance_valid(robot) and robot.hp != null:
		_floor()

func _say(word: String, color: Color, seconds: float) -> void:
	_word.text = tr(word)
	_word.modulate = color.lerp(Color.WHITE, 0.35) * 1.3
	_word_left = seconds

func _label(on: Node3D, size: int) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true # behind a wall is where you need to know
	l.font_size = size
	l.pixel_size = 0.0062
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.render_priority = 6 # over the picture it stands on
	l.outline_render_priority = 5
	l.outline_size = 14
	l.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	l.modulate = GOOD.lerp(Color.WHITE, 0.35) * 1.3 # HDR: Label3D takes fog
	on.add_child(l)
	return l

## It goes in small square bits.
func _burst(at: Vector3, color: Color) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 46
	p.lifetime = 0.9
	p.direction = Vector3.UP
	p.spread = 180.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.45, 0.9, 0.45)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 3.4
	p.gravity = Vector3(0, 2.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	var b := BoxMesh.new()
	b.size = Vector3.ONE * 0.075
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	b.material = m
	p.mesh = b
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.finished.connect(p.queue_free)
	add_child(p)
	p.global_position = at
	p.emitting = true

func _exit_tree() -> void:
	if is_instance_valid(robot) and robot.driver == self:
		robot.driver = null
