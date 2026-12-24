class_name EnemyDrone
extends EnemyBase

@export var hover_height: float = 2.5
@export var hover_amplitude: float = 0.3
@export var hover_freq: float = 2.0
@export var strafe_speed: float = 2.5

@export_group("Attack")
@export var projectile_scene: PackedScene
@export var projectile_speed: float = 35.0
@export var projectile_damage: float = 10.0

## Melee flyer variants (the hammer-swinging BREAKER) set this true when spawned
## somewhere a perma-hug reads badly (e.g. the convoy deck): after landing an
## attack the flyer is forced into a hard peel-off instead of camping
## preferred_range forever, so it reads as a hit-and-run pass rather than a
## permanent chest-to-chest hover. Off by default — the ranged drone/raptor family
## never sets it, since standing at preferred_range IS their intended behavior.
@export var standoff: bool = false
var _standoff_retreat_t: float = 0.0

## STRAFING RUN (the plain drone only, see _tick_run): what its dive is for.
## The eye flares and lays its laser for STRAFE_LEAD, then STRAFE_SHOTS rounds stitch a row across
## the floor at the target, the first STRAFE_SHORT short and the last on it, so
## the row can be read and stepped out of. It fires nothing else while diving.
## Covered by tests/drone_strafe_probe.
const STRAFE_SHOTS := 3
const STRAFE_LEAD := 0.25 ## s of flared eye before the first round
const STRAFE_GAP := 0.18 ## s between rounds

## The eye's warning before the first round on this tier, stretched with the
## robot's reaction time like the BRUTE's tell (#482 #485): EASY 0.4 s, NORMAL
## 0.29 s, HARD 0.21 s (never under 0.85 of STRAFE_LEAD). Three rounds after the
## longest lead still fit inside the 0.85 s dive.
func strafe_lead() -> float:
	return STRAFE_LEAD * clampf(_reaction_mult, 0.85, 1.6)
## A pack's runs at one target start at least this far apart (s). The timers are
## random and nothing kept two or six rows from being laid at once (#485). Six
## drones still get every dive they had: a drone dives about every 4.4 s.
const STRAFE_STAGGER := 0.5
static var _next_run := {} ## target instance id -> game time another run may start
const STRAFE_SHORT := 4.0 ## m short of the target the first round lands
var _strafing := false ## true on the plain drone; its subclasses keep their own attacks
var _run_left := 0
var _run_t := 0.0
var _laser: AimLaser = null
var _siren: AudioStreamPlayer3D = null ## the run's own sound, riding on the drone (made on its first run)

var _hover_phase: float = 0.0
var _strafe_dir: float = 1.0
var _strafe_change_timer: float = 0.0
var _diving: bool = false
var _dive_timer: float = 2.0
var _dive_time: float = 0.0
var _hum_player: AudioStreamPlayer3D
var _dying: bool = false        ## True while plummeting after death.
var _fall_time: float = 0.0


@onready var _eye_light: OmniLight3D = $Eye/EyeLight

func _ready() -> void:
	super._ready()
	max_health = 40.0
	move_speed = 6.6
	sight_range = 38.0
	attack_range = 20.0
	preferred_range = 11.0
	attack_cooldown = 0.45
	score_value = 75
	hp.max_health = max_health
	hp.current_health = max_health
	_hover_phase = randf() * TAU
	# By script, not by class: WHIRLWIND, SHARK, BREAKER and the rest extend this
	# one and keep their own attacks.
	_strafing = (get_script() as Script).resource_path.ends_with("enemy_drone.gd")
	_setup_hum()
	_make_exhaust()

## The faint streak its thruster draws as it swoops; nothing while it hovers.
func _make_exhaust() -> void:
	MotionTrail.behind(self, Color(1.0, 0.45, 0.2, 0.4), 0.16, 0.4, Vector3(0, -0.15, 0))


func _process(_delta: float) -> void:
	if state == State.DEAD:
		return
	if _eye_light:
		# Steady throb, plus a bright spike from firing recoil.
		_eye_light.light_energy = 0.8 + sin(_hover_phase * 3.0) * 0.4 + recoil * 1.5 				+ (3.5 if _diving and _run_left > 0 else 0.0) # the strafing run's tell


func _setup_hum() -> void:
	_hum_player = AudioStreamPlayer3D.new()
	_hum_player.stream = AudioBus.synth("drone_hum")
	_hum_player.volume_db = -10.0
	_hum_player.unit_size = 4.0
	_hum_player.max_distance = 35.0
	_hum_player.pitch_scale = randf_range(0.92, 1.1)
	_hum_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(_hum_player)
	if _hum_player.stream:
		_hum_player.play()

func _apply_gravity(_delta: float) -> void:
	pass # drones float

func pilot_flies() -> bool:
	return true # a NeuralUplink pilot climbs and dives on jump/crouch

func _move_toward(dest: Vector3, delta: float) -> void:
	_hover_phase += delta * hover_freq
	var desired_y := dest.y + hover_height + sin(_hover_phase) * hover_amplitude
	if target:
		desired_y = target.global_position.y + hover_height + sin(_hover_phase) * hover_amplitude
	var to := dest - global_position
	to.y = 0
	var dir := to.normalized() if to.length() > 0.01 else Vector3.ZERO
	velocity.x = move_toward(velocity.x, dir.x * move_speed, 12.0 * delta)
	velocity.z = move_toward(velocity.z, dir.z * move_speed, 12.0 * delta)
	velocity.y = move_toward(velocity.y, (desired_y - global_position.y) * 4.0, 30.0 * delta)
	_face_dir(dir, delta * 0.8)

## Claims the next strafing run at this target; false while another drone's has
## just begun. A drone that does not strafe dives when it likes.
func _run_free() -> bool:
	if not _strafing or target == null:
		return true
	var id := target.get_instance_id()
	var now := GameState.game_time()
	var free_at: float = _next_run.get(id, -INF)
	# A run much further off than the stagger is a clock that started over. Not
	# "more than the stagger": (now + 0.5) - now rounds to a hair over 0.5 on some
	# ticks, and two drones went at once.
	if now < free_at and free_at - now < STRAFE_STAGGER * 2.0:
		return false
	_next_run[id] = now + STRAFE_STAGGER
	return true

## Periodic diving swoop cycle: every few seconds, commit to an ~0.85s dive.
func _update_dive(delta: float) -> void:
	_dive_timer -= delta
	if not _diving and _dive_timer <= 0.0 and _run_free():
		_diving = true
		_dive_time = 0.85
		if _strafing:
			_run_left = STRAFE_SHOTS
			_run_t = strafe_lead()
		else:
			AudioBus.play_synth_at("drone_hum", global_position, 2.0, 1.6)
	if _diving:
		_dive_time -= delta
		if _dive_time <= 0.0:
			_diving = false
			_dive_timer = randf_range(2.5, 4.5)
			if _strafing:
				_run_left = 0
				_hush()
				_attack_timer = attack_interval() # a beat after the run before it plinks again

func _state_attack(delta: float) -> void:
	if target == null or not _can_see(target):
		set_state(State.CHASE)
		return
	_face_target(delta)
	_strafe_change_timer -= delta
	if _strafe_change_timer <= 0.0:
		_strafe_change_timer = randf_range(1.0, 2.5)
		_strafe_dir = -_strafe_dir
	_update_dive(delta)
	# Strafe + maintain preferred range (or bear straight in while diving)
	var to_target := target.global_position - global_position
	to_target.y = 0
	var dist := to_target.length()
	var forward_pull: float = 0.0
	if standoff and _standoff_retreat_t > 0.0:
		_standoff_retreat_t -= delta
		forward_pull = -1.4  # forced peel-off after landing a hit — a pass, not a perma-hug
	elif dist > preferred_range * 1.1:
		forward_pull = 1.0
	elif dist < preferred_range * 0.85:
		forward_pull = -1.0
	var strafe := strafe_speed
	var fly_height := hover_height
	if _diving:
		forward_pull = 1.6           # commit to the rush
		strafe *= 0.3
		fly_height = 1.1             # swoop down to the player's level
	var right := to_target.normalized().cross(Vector3.UP)
	var rush := move_speed * (1.5 if _diving else 0.7)
	var move_dir := (right * _strafe_dir * strafe + to_target.normalized() * forward_pull * rush)
	velocity.x = move_toward(velocity.x, move_dir.x, 18.0 * delta)
	velocity.z = move_toward(velocity.z, move_dir.z, 18.0 * delta)
	_hover_phase += delta * hover_freq
	var desired_y := target.global_position.y + fly_height + sin(_hover_phase) * hover_amplitude
	velocity.y = move_toward(velocity.y, (desired_y - global_position.y) * 5.0, 30.0 * delta)
	if _strafing and _diving:
		_tick_run(delta)
	elif _attack_timer <= 0.0 and not GameState.attack_grace_active():
		_perform_attack()
		_attack_timer = attack_interval()
		if standoff:
			_standoff_retreat_t = randf_range(1.3, 2.0)

func _physics_process(delta: float) -> void:
	if _dying:
		_fall_dead(delta)
		return
	super._physics_process(delta)

## A killed drone loses lift and tumbles to the ground, then bursts on impact
## instead of tipping over in mid-air.
func _fall_dead(delta: float) -> void:
	velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	velocity.x = move_toward(velocity.x, 0.0, 5.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 5.0 * delta)
	# Erratic tumble as it plummets.
	rotation.x += delta * 5.5
	rotation.z += delta * 7.5
	move_and_slide()
	_fall_time += delta
	if is_on_floor() or _fall_time > 4.0:
		_explode_on_impact()

## Beefier flyer variants (e.g. fishbot) set this so they leave a supply drop
## like ground specials do — basic recon drones stay loot-free (they're plentiful).
## The drop is landed safely on a walkway by _drop_loot's hazard relocation.
@export var drops_loot: bool = false

func _on_died(_source: Node) -> void:
	if _dying:
		return
	_dying = true
	set_state(State.DEAD)
	GameState.add_kill(score_value, _kill_label())
	if drops_loot:
		_drop_loot()
	# Stop colliding with the player / shots, but keep hitting the world so it lands.
	collision_layer = 0
	collision_mask = 1
	if _hum_player and is_instance_valid(_hum_player):
		_hum_player.stop()
	_hush()
	## Disintegrated: burns away in the air, no fall. Electrocuted: hangs and
	## spasms, then loses lift as usual. Otherwise it tumbles down and bursts.
	var style := _kill_style()
	if style == KillFx.NONE or style == KillFx.DECAPITATE: # all head: nothing to sever
		_start_fall()
		return
	_prep_kill_fx()
	if style == KillFx.BLAST: # a rocket: it blows up where it is, no fall
		_start_fall()
		_fall_time = INF
		return
	if style == KillFx.SHRED: # knocked out of the air along the shot
		_start_fall()
		_shred_kick(_source)
		return
	_dying = false # hold position: no fall while the style plays
	set_physics_process(false)
	if style == KillFx.DISINTEGRATE:
		collision_mask = 0
		if _damaged_emitter and is_instance_valid(_damaged_emitter):
			_damaged_emitter.queue_free()
		KillFx.disintegrate(self)
	else:
		KillFx.electrocute(self, _start_fall)

## Loses lift: a dying lurch and a trailing smoke plume on the way down.
func _start_fall() -> void:
	_dying = true
	set_physics_process(true)
	velocity += Vector3(randf_range(-2.0, 2.0), 1.5, randf_range(-2.0, 2.0))
	if _damaged_emitter == null or not is_instance_valid(_damaged_emitter):
		_damaged_emitter = DAMAGED_FX.instantiate()
		add_child(_damaged_emitter)

func _explode_on_impact() -> void:
	if not _dying:
		return
	_dying = false
	var fx := EXPLOSION.instantiate()
	get_parent().add_child(fx)
	(fx as Node3D).global_position = global_position
	AudioBus.play_synth_at("explosion", global_position, 0.0, 1.1)
	queue_free()

func _perform_attack() -> void:
	if target == null:
		return
	_fire_at(target.global_position + Vector3.UP * 0.8, true)

## The dive's rounds: one every STRAFE_GAP after STRAFE_LEAD, walking a row
## across the floor from STRAFE_SHORT short of the target (on the drone's side)
## onto the target itself.
func _tick_run(delta: float) -> void:
	if _run_left <= 0 or target == null or GameState.attack_grace_active():
		return
	_run_t -= delta
	var k := STRAFE_SHOTS - _run_left
	if _run_t > 0.0:
		if k == 0 and (_siren == null or not _siren.playing):
			_wail()
		if muzzle:
			if _laser == null:
				_laser = AimLaser.on(self)
			var soon := 1.0 - clampf(_run_t / STRAFE_GAP, 0.0, 1.0)
			_laser.aim(muzzle.global_position, _row_point(maxf(0.0, k - 1.0 + soon)), soon)
		return
	_run_t += STRAFE_GAP
	_run_left -= 1
	_fire_at(_row_point(k), _run_left == 0)

## Sounds the dive's siren so its climb ends as the first round leaves, whatever
## the tier's warning and however much of it is left (a run an EMP cut into). It
## rides on the drone, so a run from behind is heard coming from behind (#485).
func _wail() -> void:
	if AudioBus.suppress_world_sfx:
		return
	if _siren == null:
		_siren = AudioStreamPlayer3D.new()
		_siren.stream = AudioBus.synth("drone_dive")
		_siren.volume_db = 1.0
		_siren.unit_size = 5.0
		_siren.max_distance = 60.0
		_siren.bus = "SFXReverb"
		add_child(_siren)
	if _siren.stream == null:
		return
	_siren.pitch_scale = STRAFE_LEAD / strafe_lead()
	_siren.play(maxf(0.0, STRAFE_LEAD - _run_t * _siren.pitch_scale))

func _hush() -> void:
	if _siren:
		_siren.stop()

func _drop_moves() -> void:
	super._drop_moves()
	_hush()

## Where round `k` of the run aims, 0 the first: on the floor short of the
## target, the last at its chest. The laser asks for the points between them.
func _row_point(k: float) -> Vector3:
	var back := global_position - target.global_position
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	var last := float(STRAFE_SHOTS - 1)
	return target.global_position + back * STRAFE_SHORT * (1.0 - k / last) \
			+ Vector3.UP * 0.8 * clampf(k - (last - 1.0), 0.0, 1.0)

## One round from the muzzle at `aim`; `scatter` applies the difficulty's inaccuracy.
func _fire_at(aim: Vector3, scatter: bool) -> void:
	if muzzle == null or projectile_scene == null:
		return
	_bark_attack()
	recoil = 1.0
	_muzzle_flash()
	var proj := projectile_scene.instantiate()
	get_tree().current_scene.add_child(proj)
	proj.global_position = muzzle.global_position
	var dir := (aim - muzzle.global_position).normalized()
	if scatter:
		dir = scatter_aim(dir) # difficulty-driven inaccuracy
	if proj.has_method("launch"):
		proj.launch(dir * projectile_speed, self, projectile_damage, 0.0, 0.0)
	AudioBus.play_synth_at("drone_shot", muzzle.global_position, -4.0, randf_range(0.95, 1.05))

## Shoots on the tick its cooldown ends: no wind-up of the base's (Groove).
func wind_up() -> float:
	return 0.0
