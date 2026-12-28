# @lat: [[enemies#Archetype Roster]]
class_name EnemyBrute
extends EnemyBase
## A heavy, slow shielded brute. Its big frontal slab soaks ~90% of damage from
## the front, so you have to flank it — shoot its sides or back. Closes in and
## slams in melee. Reads its shield clearly so the counterplay is obvious.

@export var slam_damage: float = 30.0
@export var block_factor: float = 0.1 ## Fraction of frontal damage that gets through.
@export var front_cone_dot: float = 0.4 ## How wide the shielded front arc is.
@export var windup_time: float = 0.5 ## Telegraphed coil before the slam (stretched by tier_tell) — your window to step round it.

## SHIELD RUSH: fire into the shield and the brute comes for you. RUSH_PROVOKE of
## damage blocked on the slab (about a second of fire, or three heavy hits; it
## forgets RUSH_FORGET of it a second once you have held fire for PROVOKE_HOLD),
## which a white level climbing the slab shows (_show_heat), makes it
## plant for RUSH_TELL, turning to face you at its own slow turn speed, then run
## the line it is facing at RUSH_SPEED for up to RUSH_TIME. Stand still and you
## are bashed. Step aside and it runs past: into a wall it is stunned for
## RUSH_STUN, onto open floor it stumbles for RUSH_MISS_OPEN, and either way the
## shield hangs open (no block at all) until it recovers. The first tell of a
## run aimed at the player toasts the counter (MECHANIC_HINTS "shield_rush").
## The tier reaches it through the robot's own multipliers (rush_tell,
## rush_speed, rush_cooldown): EASY gets a 1.12 s tell, an 8.9 m/s run and
## 11.2 s between rushes, NORMAL 0.81 s, 10.3 m/s and 7.6 s, HARD 0.6 s,
## 11.6 m/s and 5.3 s. The bash's damage is the same on every tier, like every
## other attack's.
## It keeps its footing:
## the run stops (as a miss) RUSH_LOOK short of a drop, of the navmesh's edge
## (how lava and water are carved) or of a hazard bed. Covered by
## tests/brute_rush_probe.
## MATADOR: the run does not care whose side is on its line. A robot in the way
## is bowled off it (_bowl, scrap physics as in EnemyBase.launch), and cover or a
## barrel at its end goes to pieces (_smash). Where you stand when it charges is
## what aims it. Covered by tests/brute_bowl_probe.
enum Rush { NONE, TELL, RUSH, OPEN }
## Blocked damage that sets it off: about a second of fire from a light gun. A
## single hit counts for a third of it at most (PROVOKE_HIT, over PROVOKE_BEAT
## seconds, so a shell's pellets are one hit), so a heavy gun needs three. It was
## 45 with no such limit: one shell or one Maelstrom round (#482).
const RUSH_PROVOKE := 90.0
const PROVOKE_HIT := 30.0
const PROVOKE_BEAT := 0.1
const PROVOKE_HOLD := 1.5 ## seconds after the last hit before it starts to forget
const RUSH_FORGET := 30.0 ## provocation lost per second after that
const RUSH_MIN := 5.0 ## metres: nearer than this it slams instead
const RUSH_MAX := 22.0
const RUSH_TELL := 0.7
const RUSH_SPEED := 11.0
const RUSH_TIME := 1.3
const RUSH_DAMAGE := 22.0
const RUSH_REACH := 1.9 ## metres from its centre the bash connects
const RUSH_STUN := 2.4 ## open after hitting a wall
const RUSH_MISS_OPEN := 1.1 ## open after running out of floor time
const RUSH_COOLDOWN := 7.0
const RUSH_OPEN_YAW := 1.2 ## rad the shield arm hangs aside while open
const RUSH_LOOK := 1.3 ## metres ahead its footing is checked while it runs
const RUSH_DROP := 0.7 ## a floor further below its feet than this is an edge
const BOWL_RADIUS := 1.0 ## metres round a point BOWL_AHEAD of it that the run clears
const BOWL_AHEAD := 0.8
const BOWL_SIDE := 0.75 ## share of the run's speed a bowled robot leaves the line with
const BOWL_LIFT := 5.0 ## m/s up
var rush: Rush = Rush.NONE
var _rush_t := 0.0 ## seconds left in the current phase
var _rush_cd := 0.0
var _rush_dir := Vector3.ZERO
var _provoked := 0.0 ## 0 .. RUSH_PROVOKE
var _provoke_beat := 0.0 ## seconds left of the beat the last hit opened
var _provoke_in_beat := 0.0 ## counted in that beat so far
var _provoke_hold := 0.0

## The tell stretches with the tier's reaction time (clamped: never under 0.85
## of RUSH_TELL, so HARD still shows it; never over 1.6).
func rush_tell() -> float:
	return RUSH_TELL * clampf(_reaction_mult, 0.85, 1.6)

## The run takes half of the robot's speed scaling: EASY robots walk at 0.62,
## and a rush at the full 11 m/s was the one thing on that tier at full pace.
func rush_speed() -> float:
	return RUSH_SPEED * lerpf(1.0, clampf(_speed_mult, 0.6, 1.2), 0.5)

func rush_cooldown() -> float:
	return RUSH_COOLDOWN * clampf(_cooldown_mult, 0.75, 1.6)

## True while a dodged rush has left the shield hanging aside: nothing is blocked.
func shield_open() -> bool:
	return rush == Rush.OPEN

var _shield_mat: Material
var _rim_mat: StandardMaterial3D ## the glowing sheet over the slab, on both paths
## The shield says what it is about to do in colour: blue at rest and under fire
## (a blocked round flares it to full, so the flare alone told nothing apart),
## orange from the start of a tell to the blow, dark while it hangs open.
const SHIELD_CALM := Color(0.3, 0.7, 1.0)
const SHIELD_COMING := Color(1.0, 0.4, 0.05)
var _shield_look := SHIELD_CALM
var _block_cd: float = 0.0
var _windup: float = 0.0

## Ridden (#343): a ground pound all round it, not the generic frontal slam:
## every loyal robot within PILOT_POUND_RADIUS takes the slam and is thrown back.
const PILOT_POUND_RADIUS := 6.0
func pilot_cooldown() -> float:
	return 1.1

func pilot_signature(_aim: Vector3) -> void:
	recoil = 1.0
	var dmg := PILOT_DPS * pilot_cooldown() * PILOT_SLAM_MULT
	for eb in pilot_foes():
		var to := eb.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > PILOT_POUND_RADIUS:
			continue
		eb.hp.apply_damage(dmg * clampf(1.2 - d / PILOT_POUND_RADIUS, 0.4, 1.0), pilot_credit())
		eb.velocity += (to / maxf(d, 0.01)) * 8.0 + Vector3.UP * 4.0
	spawn_shockwave_ring(PILOT_POUND_RADIUS, Color(1.0, 0.55, 0.2), global_position, false)
	AudioBus.play_synth_at("explosion", global_position, 0.0, 0.5)

func _ready() -> void:
	add_to_group("shield_enemies")
	_build_shield()
	super._ready()
	max_health = 200.0 # the shield already soaks 90% frontal — raw HP stays modest so flanking pays off fast
	move_speed = 2.0 # lumbering — slow enough that you can circle out and flank it
	turn_speed = 1.8 # turns slowly — circle to its unshielded sides/back to flank it
	sight_range = 40.0
	sight_angle_deg = 200.0
	attack_range = 3.2
	preferred_range = 2.2
	attack_cooldown = 1.7
	attack_lunge_speed = 9.0 # heaves its bulk forward into the slam
	score_value = 320
	stagger_threshold = 100000.0 # immovable
	flinch_knockback = 0.0
	hp.max_health = max_health
	hp.current_health = max_health
	hp.armor = 3.0

## The chassis itself is the imported "Mike" heavy mech ($Model in the scene);
## only the gameplay-critical frontal shield slab + glowing rim are code-built,
## bolted to the body so the protected arc reads at a glance.
## Metres to its right the slab hangs. It was 0.62, beside the body that takes the
## hits: 10 of 15 shots aimed at the slab went past the robot (#482).
const SHIELD_X := 0.18
func _build_shield() -> void:
	var rig := Node3D.new()
	rig.name = "ShieldRig"
	add_child(rig)
	# A tower shield HELD IN THE RIGHT HAND (the brute's +X side), angled across the
	# front of the body — while the LEFT arm stays free to slam. A little offset
	# and tilted so it reads as carried, not a centred barn-door wall.
	var shield := MeshInstance3D.new()
	shield.name = "ShieldSlab"
	var shm := BeveledBoxMesh.new()
	shm.size = Vector3(1.15, 1.6, 0.14)
	shm.bevel = 0.04
	shield.mesh = shm
	shield.position = Vector3(SHIELD_X, 1.2, -0.74)
	shield.rotation_degrees = Vector3(0, -15, -6) # canted like a shield braced on the forearm
	rig.add_child(shield)

	# Solid metal backing plate: always-visible physical shield behind the energy
	# face, so the carried shield reads even where the fancy shader washes out.
	var plate := MeshInstance3D.new()
	plate.name = "ShieldPlate"
	var pm := BeveledBoxMesh.new()
	pm.size = Vector3(1.15, 1.6, 0.06)
	pm.bevel = 0.03
	plate.mesh = pm
	plate.position = Vector3(SHIELD_X - 0.02, 1.2, -0.68)
	plate.rotation_degrees = Vector3(0, -15, -6)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.16, 0.18, 0.22)
	pmat.metallic = 0.85
	pmat.roughness = 0.35
	plate.material_override = pmat
	rig.add_child(plate)

	# Glowing shield rim so the protected face reads at a glance.
	var rim := MeshInstance3D.new()
	rim.name = "ShieldRim"
	var rm := BoxMesh.new()
	rm.size = Vector3(1.25, 1.7, 0.05)
	rim.mesh = rm
	rim.position = Vector3(SHIELD_X + 0.03, 1.2, -0.79)
	rim.rotation_degrees = Vector3(0, -15, -6)
	rig.add_child(rim)
	
	_apply_shield_material()

func _apply_shield_material() -> void:
	var shield := get_node_or_null("ShieldRig/ShieldSlab") as MeshInstance3D
	var rim := get_node_or_null("ShieldRig/ShieldRim") as MeshInstance3D
	if shield == null or rim == null:
		return
	
	# The glowing energy sheet reads in BOTH paths — the fresnel hex face alone
	# was near-invisible head-on, which read as "the brute lost its shield".
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(0.3, 0.7, 1.0, 0.4)
	rmat.emission_enabled = true
	rmat.emission = Color(0.35, 0.75, 1.0)
	rmat.emission_energy_multiplier = 2.5
	rim.material_override = rmat
	rim.visible = true
	_rim_mat = rmat
	_shield_look = SHIELD_CALM

	var use_shader := bool(GraphicsSettings.get("robot_triplanar_enabled"))
	if use_shader:
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://shaders/shield.gdshader")
		sm.set_shader_parameter("shield_color", Color(0.3, 0.7, 1.0))
		sm.set_shader_parameter("pattern_scale", 6.0)
		sm.set_shader_parameter("fresnel_power", 3.5)
		sm.set_shader_parameter("grid_intensity", 0.45)
		_shield_mat = sm
		shield.material_override = sm
	else:
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.18, 0.2, 0.24)
		smat.metallic = 0.8
		smat.roughness = 0.3
		shield.material_override = smat
		_shield_mat = rmat

## Colour the shield for what the brute is up to, when that changes.
func _tick_shield_look() -> void:
	var want := SHIELD_CALM
	if rush == Rush.OPEN:
		want = SHIELD_CALM * 0.12
	elif _windup > 0.0 or rush != Rush.NONE:
		want = SHIELD_COMING
	if want == _shield_look or _rim_mat == null:
		return
	_shield_look = want
	_rim_mat.albedo_color = Color(want.r, want.g, want.b, 0.4)
	_rim_mat.emission = Color(want.r, want.g, want.b) if want != SHIELD_CALM else Color(0.35, 0.75, 1.0)
	if _shield_mat is ShaderMaterial:
		_shield_mat.set_shader_parameter("shield_color", Color(want.r, want.g, want.b))

func update_shield_settings() -> void:
	_apply_shield_material()

var _next_ripple_idx := 0

func notify_shield_hit(source: Node) -> void:
	if not (_shield_mat is ShaderMaterial):
		return
	if source is Node3D:
		var shield := get_node_or_null("ShieldRig/ShieldSlab") as MeshInstance3D
		if shield:
			var local_pos: Vector3 = shield.global_transform.affine_inverse() * (source as Node3D).global_position
			var param_pos := "hit_pos_" + str(_next_ripple_idx)
			var param_time := "hit_time_" + str(_next_ripple_idx)
			_shield_mat.set_shader_parameter(param_pos, local_pos)
			_shield_mat.set_shader_parameter(param_time, Time.get_ticks_msec() / 1000.0)
			_next_ripple_idx = (_next_ripple_idx + 1) % 3

## Frontal shield: damage hitting the front arc is mostly absorbed. Flank it.
func modify_incoming_damage(amount: float, source: Node, origin = null) -> float:
	# Judge the shield by where the damage actually came FROM. For splash that is
	# the blast centre (`origin`); for a bullet it is the shooter. Using `source`
	# for both meant a grenade landing behind this brute was still blocked 90%
	# because the thrower stood in front — which quietly deleted the entire point
	# of flanking a shield. See tests/blast_direction_probe.
	var from: Vector3
	if origin is Vector3:
		from = origin
	elif source is Node3D:
		from = (source as Node3D).global_position
	else:
		return amount
	var to := from - global_position
	to.y = 0.0
	if to.length() <= 0.1:
		return amount
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.normalized().dot(to.normalized()) > front_cone_dot:
		if shield_open():
			return amount # the slab hangs aside: the front is as soft as the back
		if source is CharacterBody3D: # a light or a hot floor is nobody to charge at
			_provoke(amount)
		_shield_spark()
		notify_shield_hit(source)
		return amount * block_factor
	return amount

## A hit on the raised shield heats it, up to RUSH_PROVOKE.
func _provoke(amount: float) -> void:
	if _provoke_beat <= 0.0:
		_provoke_beat = PROVOKE_BEAT
		_provoke_in_beat = 0.0
	var add := minf(amount, PROVOKE_HIT - _provoke_in_beat)
	_provoke_in_beat += add
	_provoked = minf(RUSH_PROVOKE, _provoked + add)
	_provoke_hold = PROVOKE_HOLD

func _cool_provocation(delta: float) -> void:
	_provoke_beat -= delta
	_provoke_hold = maxf(0.0, _provoke_hold - delta)
	if _provoke_hold <= 0.0:
		_provoked = maxf(0.0, _provoked - RUSH_FORGET * delta)
	_show_heat(_provoked / RUSH_PROVOKE)

## The heat, drawn on the slab: a white-hot level that climbs from its foot to
## its top edge as it nears a rush, gone once it rushes. White, because orange is the tell's own
## colour (SHIELD_COMING) and says "now".
var _heat: MeshInstance3D = null
func _show_heat(share: float) -> void:
	if rush != Rush.NONE:
		share = 0.0 # it has said its piece: over the orange the white only washed it out
	if _heat == null:
		if share <= 0.0:
			return
		var rim := get_node_or_null("ShieldRig/ShieldRim") as MeshInstance3D
		if rim == null:
			return
		_heat = MeshInstance3D.new()
		_heat.name = "ShieldHeat"
		var bm := BoxMesh.new()
		bm.size = HEAT_SIZE
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(1.0, 0.95, 0.85, 0.5)
		bm.material = m
		_heat.mesh = bm
		_heat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rim.get_parent().add_child(_heat)
		_heat.transform = rim.transform
	_heat.visible = share > 0.0 and state != State.DEAD
	if _heat.visible:
		_heat.scale.y = maxf(share, 0.02)
		var rim := _heat.get_parent().get_node("ShieldRim") as Node3D
		_heat.position = rim.position + rim.basis * Vector3(0, -0.5 * HEAT_SIZE.y * (1.0 - share), -0.04)
const HEAT_SIZE := Vector3(1.19, 1.62, 0.03)

func _shield_spark() -> void:
	if _block_cd > 0.0:
		return
	_block_cd = 0.08
	if _shield_mat:
		if _shield_mat is ShaderMaterial:
			_shield_mat.set_shader_parameter("grid_intensity", 1.0)
		else:
			_shield_mat.emission_energy_multiplier = 9.0
	if has_node("/root/AudioBus"):
		# The clang climbs with the heat: 0.7 cold, 1.15 about to rush.
		AudioBus.play_synth_at("impact_metal", global_position - global_transform.basis.z * 0.7, -2.0, 0.7 + 0.45 * _provoked / RUSH_PROVOKE)

func _physics_process(delta: float) -> void:
	_ease_shield_arm(delta)
	if state != State.DEAD and _tick_rush(delta):
		_tick_shield_look()
		return
	if base_owns_tick(): # EMP'd, thrown, hijacked: the slam wind-up in flight is lost
		_windup = 0.0
	if state != State.DEAD:
		_tick_shield_look()
	# Mid-windup: the brute is committed to the coil — hold ground with the
	# shield turned orange as the tell, then slam when it expires. It does NOT
	# track you during this window, so stepping round it beats it.
	if _windup > 0.0 and state != State.DEAD:
		_windup -= delta
		_decelerate()
		_apply_gravity(delta)
		move_and_slide()
		if _shield_mat:
			if _shield_mat is ShaderMaterial:
				_shield_mat.set_shader_parameter("grid_intensity", 0.9)
			else:
				_shield_mat.emission_energy_multiplier = 7.0
		if _windup <= 0.0:
			_slam()
		return
	super._physics_process(delta)
	if _block_cd > 0.0:
		_block_cd = maxf(0.0, _block_cd - delta)
	elif _shield_mat:
		if _shield_mat is ShaderMaterial:
			var cur: float = _shield_mat.get_shader_parameter("grid_intensity")
			_shield_mat.set_shader_parameter("grid_intensity", move_toward(cur, 0.45, delta * 3.0))
		else:
			_shield_mat.emission_energy_multiplier = move_toward(_shield_mat.emission_energy_multiplier, 2.5, delta * 18.0)

## The base calls this when in range and off cooldown — but the brute doesn't
## hit instantly: it coils first (the tell) and the slam lands when the windup
## expires. A small backward lean + a growl sells the wind-up.
func _perform_attack() -> void:
	if target == null or _windup > 0.0:
		return
	if global_position.distance_to(target.global_position) <= attack_range:
		_windup = tier_tell(windup_time)
		AudioBus.play_synth_at("mech_step", global_position, 0.0, 0.55) # low growl tell
		# Rock back onto its heels — the coil before the spring.
		var back := (global_position - target.global_position)
		back.y = 0.0
		if back.length() > 0.05:
			velocity += back.normalized() * 2.5

## The committed strike: fires even if you've stepped out of range or round to
## its back (that's the dodge payoff). Heaves forward, slams, and knocks the
## player back.
func _slam() -> void:
	if target == null:
		return
	var to := target.global_position - global_position
	var ahead := Vector3(to.x, 0.0, to.z).dot(-global_transform.basis.z) >= 0.0
	if ahead and to.length() <= attack_range * 1.3:
		var d = target.get_node_or_null("Damageable")
		if d:
			d.apply_damage(slam_damage, self)
		if target is CharacterBody3D:
			to.y = 0.0
			(target as CharacterBody3D).velocity += to.normalized() * 8.0 + Vector3.UP * 2.0
	_attack_lunge() # heave forward into the slam (sets recoil -> slam clip)
	AudioBus.play_synth_at("mech_step", global_position, 2.0, 0.6)

## True when nothing else has the body: an EMP, a hijack, a throw and the other
## takeovers in EnemyBase._physics_process all cancel a rush.
func _rush_free() -> bool:
	return not base_owns_tick() and state != State.STAGGER

## Drives the SHIELD RUSH. Returns true on a tick it moved the body itself.
func _tick_rush(delta: float) -> bool:
	_rush_cd = maxf(0.0, _rush_cd - delta)
	_cool_provocation(delta)
	if not _rush_free():
		if rush != Rush.NONE:
			_end_rush()
		return false
	match rush:
		Rush.NONE:
			if _provoked >= RUSH_PROVOKE and _rush_cd <= 0.0 and _windup <= 0.0 and is_instance_valid(target) 					and (state == State.CHASE or state == State.ATTACK):
				var d := global_position.distance_to(target.global_position)
				if d >= RUSH_MIN and d <= RUSH_MAX and _can_see(target):
					rush = Rush.TELL
					_rush_t = rush_tell()
					# The glow and the growl say something is coming, not what to
					# do about it: the first one aimed at the player says so.
					if target.is_in_group("player"):
						GameState.teach_once("shield_rush", GameState.MECHANIC_HINTS["shield_rush"])
					AudioBus.play_synth_at("mech_step", global_position, 3.0, 0.45) # a lower, longer growl than the slam's
			return false
		Rush.TELL:
			_rush_t -= delta
			_decelerate()
			if is_instance_valid(target):
				_face_target(delta)
			_apply_gravity(delta)
			move_and_slide()
			_set_shield_glow(1.0, 9.0)
			if _rush_t <= 0.0:
				# The line is where it faces NOW: it turns slowly, so a late step
				# aside is off the line.
				_rush_dir = -global_transform.basis.z
				_rush_dir.y = 0.0
				_rush_dir = _rush_dir.normalized()
				if not _rush_footing():
					_end_rush() # nowhere to run: it stays behind its shield
					return true
				rush = Rush.RUSH
				_rush_t = RUSH_TIME
				_bowled.clear()
				AudioBus.play_synth_at("mech_step", global_position, 4.0, 0.8)
			return true
		Rush.RUSH:
			_rush_t -= delta
			velocity.x = _rush_dir.x * rush_speed()
			velocity.z = _rush_dir.z * rush_speed()
			_apply_gravity(delta)
			move_and_slide()
			_set_shield_glow(1.0, 9.0)
			_bowl()
			if is_instance_valid(target):
				var to := target.global_position - global_position
				to.y = 0.0
				if to.length() <= RUSH_REACH and to.normalized().dot(_rush_dir) > 0.2:
					_bash()
					_end_rush()
					return true
			if is_on_wall() and get_wall_normal().dot(_rush_dir) < -0.5:
				_hang_open(RUSH_STUN)
				_smash()
				spawn_shockwave_ring(2.2, Color(1.0, 0.6, 0.25), global_position, false)
				AudioBus.play_synth_at("impact_metal", global_position, 4.0, 0.5)
				AudioBus.play_synth_at("explosion", global_position, -6.0, 1.3)
			elif _rush_t <= 0.0 or not _rush_footing():
				_hang_open(RUSH_MISS_OPEN)
			return true
		Rush.OPEN:
			_rush_t -= delta
			_decelerate()
			_apply_gravity(delta)
			move_and_slide()
			_set_shield_glow(0.05, 0.4)
			if _rush_t <= 0.0:
				_end_rush()
			return true
	return false

## Bowl over every robot the run reaches: thrown up and off to the side of the
## line it stood on, for what a robot thrown into it at this speed would take.
## Once each a run. Flyers and bosses are left alone, as by every other throw.
func _bowl() -> void:
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = BOWL_RADIUS
	q.shape = s
	q.transform = Transform3D(Basis(), global_position + _rush_dir * BOWL_AHEAD + Vector3.UP * 0.9)
	q.collision_mask = 4 # enemies
	q.exclude = [get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var other := hit["collider"] as EnemyBase
		if other == null or _bowled.has(other) or not other.hp.is_alive() \
				or "hover_height" in other or other.score_value >= BlastPush.BOSS_SCORE:
			continue
		var off := other.global_position - global_position
		off.y = 0.0
		var along := off.dot(_rush_dir)
		if along <= 0.0:
			continue # already past it
		_bowled.append(other)
		var side := off - _rush_dir * along
		if side.length() < 0.1: # dead centre: either way will do
			side = _rush_dir.cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
		var speed := rush_speed()
		other.launch(_rush_dir * speed * 0.5 + side.normalized() * speed * BOWL_SIDE + Vector3.UP * BOWL_LIFT, 1.0)
		other._play_hit_flash()
		var at := other.global_position + Vector3.UP
		spawn_shockwave_ring(1.6, SHIELD_COMING, other.global_position, false)
		AudioBus.play_synth_at("impact_metal", at, 3.0, 0.7)
		GameState.shake_players(at, 14.0, 0.35)
		GameState.teach_once("matador", GameState.MECHANIC_HINTS["matador"])
		other.hp.apply_damage(speed * IMPACT_DMG_PER_MS * 0.6, null)
		if not other.hp.is_alive():
			GameState.note_environmental_kill("rush", at)

## It ran into something: cover comes down and a barrel goes off, on whoever is
## behind it. Not on the player: the rush is what they were warned of.
func _smash() -> void:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var prop := c.get_collider() as Node
		if absf(c.get_normal().y) >= 0.5 or prop == null or not prop.is_in_group("destructible"):
			continue
		var d := prop.get_node_or_null("Damageable") as Damageable
		if d == null or not d.is_alive():
			continue
		if prop is BreakableCover:
			(prop as BreakableCover).spare_players = true
		d.apply_damage(INF, null)
		return

## Is there ground to run on RUSH_LOOK metres along the rush line? A wall there
## counts as ground (it is about to hit it, which is the point). Otherwise the
## floor must be within RUSH_DROP below its feet, on the navmesh when the level
## has one, and outside every hazard bed.
func _rush_footing() -> bool:
	var space := get_world_3d().direct_space_state
	var chest := global_position + Vector3.UP * 0.9
	var ahead := PhysicsRayQueryParameters3D.create(chest, chest + _rush_dir * RUSH_LOOK, 1)
	ahead.exclude = [get_rid()]
	if not space.intersect_ray(ahead).is_empty():
		return true
	var p := global_position + _rush_dir * RUSH_LOOK
	var down := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.9, p + Vector3.DOWN * RUSH_DROP, 1)
	down.exclude = [get_rid()]
	var hit := space.intersect_ray(down)
	if hit.is_empty():
		return false
	var floor_at: Vector3 = hit.position
	var map := get_world_3d().navigation_map
	if map.is_valid() and not NavigationServer3D.map_get_regions(map).is_empty():
		var on_nav := NavigationServer3D.map_get_closest_point(map, floor_at)
		if Vector2(on_nav.x - floor_at.x, on_nav.z - floor_at.z).length() > 0.6:
			return false
	return not _pos_in_hazard(floor_at)

## The rush connected: the slab hits like a door.
func _bash() -> void:
	var d := target.get_node_or_null("Damageable")
	if d:
		d.apply_damage(RUSH_DAMAGE, self)
	if target is CharacterBody3D:
		(target as CharacterBody3D).velocity += _rush_dir * 11.0 + Vector3.UP * 3.0
	recoil = 1.0
	AudioBus.play_synth_at("impact_metal", global_position + _rush_dir, 3.0, 0.6)
	AudioBus.play_synth_at("mech_step", global_position, 2.0, 0.6)

func _hang_open(seconds: float) -> void:
	rush = Rush.OPEN
	_rush_t = seconds
	velocity.x = 0.0
	velocity.z = 0.0
	var rig := get_node_or_null("ShieldRig") as Node3D
	if rig:
		rig.rotation.y = -RUSH_OPEN_YAW # thrown out to its right, off the front

func _end_rush() -> void:
	rush = Rush.NONE
	_rush_cd = rush_cooldown()
	_provoked = 0.0

## The shield arm swings back across the front once it is no longer open.
func _ease_shield_arm(delta: float) -> void:
	if rush == Rush.OPEN:
		return
	var rig := get_node_or_null("ShieldRig") as Node3D
	if rig and rig.rotation.y != 0.0:
		rig.rotation.y = move_toward(rig.rotation.y, 0.0, delta * 7.0)

func _set_shield_glow(grid: float, emission: float) -> void:
	if _shield_mat is ShaderMaterial:
		_shield_mat.set_shader_parameter("grid_intensity", grid)
	elif _shield_mat:
		_shield_mat.emission_energy_multiplier = emission

## The slam lands a wind-up of its own after the eye flare (Groove).
func wind_up() -> float:
	return super.wind_up() + tier_tell(windup_time)
