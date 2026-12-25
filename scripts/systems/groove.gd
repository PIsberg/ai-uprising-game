class_name Groove
# @lat: [[level-system#On the Beat]]
extends Node3D
## A level that runs on its own music (def key `groove`).
##
## `beats` is where the song is, in beats. Robots attack only on a beat of theirs
## (cue): the heavy ones on the one, the middling on the two and the four, the light
## ones on any, so a crowd's fire is a rhythm you can learn. A shot of the player's
## within WINDOW of a beat hits harder, and harder for every one in a row (judge).
##
## Every `phrase` beats the drums drop out for `rest` beats and the robots stop
## fighting and dance. On the last of those they turn round to you, and on the next,
## THE DROP, everything that has you in its sights fires at once. BeatRing draws all of
## it round the crosshair, so none of it needs ears.
##
## The clock counts game time and leans on the song (_follow), so it stands behind the
## pause menu, and AudioBus slows the record in bullet-time to keep the two together.

signal rested    ## the drums are out
signal dropped   ## and back in

const FLOOR := preload("res://shaders/groove_floor.gdshader")

const WINDOW := [0.11, 0.095, 0.085] ## s either side of a beat that count as on it
const MULT := 1.5        ## times the damage, on the beat
const MULT_STEP := 0.25  ## more for each one in a row
const RUN_MOST := 5      ## and no more after this many
const HEAVY := 1.7       ## s of cooldown: from here a robot plays the one
const LIGHT := 1.0       ## s: up to here it plays every beat
const DROP_OPEN := 0.1   ## s after the drop in which everybody may
const HOLD := 0.01       ## s of cooldown a robot is given while it waits for its beat
const POCKET := 5        ## robots in one run for IN THE POCKET
const LEAN := 5.0        ## 1/s, how hard the clock is pulled to the song
const LOST := 0.4        ## beats off: it jumps to it instead
const TEACH := "THE GROOVE: they fire on the beat, and so should you. A shot as the ring closes on your crosshair hits harder, and harder for each one in a row."
const TEACH_REST := "BREAK: they dance for four beats. Then THE DROP: everything that sees you fires at once. Be behind something."

## The one in the running level, or null.
static var now: Groove = null

var bpm := 128.0
var phrase := 32         ## beats from one drop to the next ...
var rest := 4            ## ... the last of which are the break
var extent := Vector2(60, 60)
var follow := true       ## the song leads
var song: Callable = AudioBus.music_time ## seconds into it, or -1 (a probe has its own)

var beats := 0.0
var resting := false
var drops := 0

var _step := 0.0         ## beats this tick took
var _runs := {}          ## shooter id -> {run, beat, hot, kills}
var _dancers: Array = [] ## of WeakRef
var _yaw := {}           ## robot id -> the way it faced when the drums went
var _rings: Array[BeatRing] = []
var _layer: CanvasLayer
var _mat: ShaderMaterial
var _sfx: AudioStreamPlayer
var _drop_glow := 0.0
var _open_t := 0.0       ## s left in which a robot free to attack does, whatever it plays

func _enter_tree() -> void:
	now = self
	GameState.groove = self
	AudioBus.beat_mix = AudioBus.Mix.GROOVE

func _exit_tree() -> void:
	if now == self:
		now = null
		GameState.groove = null
		AudioBus.beat_mix = AudioBus.Mix.OWN
		AudioBus.record_speed = 1.0

## The music is only music again (ArchonMemory).
func dismiss() -> void:
	queue_free()

func _ready() -> void:
	process_physics_priority = -20 # the beat is counted before anybody asks for it
	GameState.player_dealt_damage.connect(_on_hit)
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = "SFX"
	add_child(_sfx)
	var pm := PlaneMesh.new()
	pm.size = extent
	_mat = ShaderMaterial.new()
	_mat.shader = FLOOR
	var mi := MeshInstance3D.new()
	mi.name = "Record"
	mi.mesh = pm
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.022
	add_child(mi)

## Game seconds a beat takes now: the song speeds up a little in a fight.
func spb() -> float:
	return 60.0 / (bpm * AudioBus.music_pitch())

## Beats left until the drop.
func to_drop() -> float:
	return phrase - fposmod(beats, float(phrase))

func _physics_process(delta: float) -> void:
	AudioBus.record_speed = clampf(Engine.time_scale, 0.25, 1.0)
	var before := beats
	beats += delta / spb()
	if follow:
		_follow(delta)
	_step = beats - before
	var out := to_drop() <= float(rest)
	if out and not resting:
		_start_rest()
	elif resting and not out:
		_drop()
	if resting:
		_gather()
	# Both rules are told before they are needed: the break a good six seconds ahead.
	if beats > 8.0:
		GameState.teach_once("groove", TEACH)
	if beats > float(phrase) * 0.5 and to_drop() < float(rest) + 13.0:
		GameState.teach_once("groove_rest", TEACH_REST)
	_drop_glow = move_toward(_drop_glow, 0.0, delta / 1.6)
	_open_t = maxf(0.0, _open_t - delta)

func _follow(delta: float) -> void:
	var at := float(song.call())
	if at < 0.0:
		return
	# Within its bar: the song is a loop, and a bar of it is as good as another.
	var off := wrapf(at * bpm / 60.0 - beats, -2.0, 2.0)
	if absf(off) > LOST:
		beats += fposmod(off, 4.0) # the pause menu let the song run on
	else:
		beats += off * minf(1.0, LEAN * delta)

func _process(_delta: float) -> void:
	var flash := GraphicsSettings.flash_intensity
	_mat.set_shader_parameter("beats", beats)
	_mat.set_shader_parameter("resting", 1.0 if resting else 0.0)
	_mat.set_shader_parameter("dropped", _drop_glow)
	_mat.set_shader_parameter("strength", 0.45 + 0.55 * flash)
	_fit_rings()
	_layer.visible = GameState.current_state == GameState.State.PLAYING
	var ps := GameState.players()
	for i in mini(_rings.size(), ps.size()):
		var r: Dictionary = _runs.get(ps[i].get_instance_id(), {})
		_rings[i].show_beat(self, int(r.get("run", 0)), float(r.get("hot", -INF)))

func _fit_rings() -> void:
	var n := maxi(1, GameState.players().size())
	if _rings.size() == n:
		return
	for r in _rings:
		r.queue_free()
	_rings.clear()
	for i in n:
		var r := BeatRing.new()
		r.place((float(i) + 0.5) / float(n))
		_layer.add_child(r)
		_rings.append(r)

# ---------- the robots ----------

## What is left of a robot's cooldown: all of it, or a sliver for as long as the beat
## it plays is not there. Its wind-up is allowed for: the shot is what lands on it.
func cue(e: EnemyBase, left: float) -> float:
	if left > 0.0:
		return left
	if resting:
		return HOLD
	if _open_t > 0.0:
		return 0.0 # the drop is everybody's
	var at := beats + e.wind_up() / spb()
	var every := part(e)
	var off := 1.0 if every == 2 else 0.0
	return 0.0 if floorf((at - off) / every) > floorf((at - _step - off) / every) else HOLD

## Which beats a robot plays: every 4th, the two and the four, or all of them.
static func part(e: EnemyBase) -> int:
	return 4 if e.attack_cooldown >= HEAVY else (1 if e.attack_cooldown <= LIGHT else 2)

func _start_rest() -> void:
	resting = true
	AudioBus.beat_mix = AudioBus.Mix.REST
	_play("drop_riser", -9.0)
	rested.emit()

func _drop() -> void:
	resting = false
	drops += 1
	_open_t = DROP_OPEN
	_drop_glow = 1.0
	AudioBus.beat_mix = AudioBus.Mix.GROOVE
	_play("drop_hit", -5.0)
	for w: WeakRef in _dancers:
		var e := w.get_ref() as EnemyBase
		if e and e.driver == self:
			e.driver = null
			e._attack_timer = 0.0
			if e.state == EnemyBase.State.ATTACK and e.wind_up() > 0.0 and is_equal_approx(e.wind_up(), e.telegraph_time):
				e._telegraphing = true # it wound up in the last beat of the dance
				e._tele_timer = 0.0
	_dancers.clear()
	_yaw.clear()
	dropped.emit()

func _play(id: String, db: float) -> void:
	_sfx.stream = AudioBus.synth(id)
	_sfx.volume_db = db
	_sfx.pitch_scale = AudioBus.music_pitch()
	_sfx.play()

## Everybody who is free to dance does. A courier has somewhere to be.
func _gather() -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as EnemyBase
		if e == null or e.driver != null or e.state == EnemyBase.State.DEAD or e.base_owns_tick():
			continue
		e.driver = self
		_dancers.append(weakref(e))
		_yaw[e.get_instance_id()] = e.rotation.y

## EnemyBase.driver: a turn to each side on the beat, then round to whoever is there.
func drive(e: EnemyBase, delta: float) -> void:
	e.velocity.x = move_toward(e.velocity.x, 0.0, 20.0 * delta)
	e.velocity.z = move_toward(e.velocity.z, 0.0, 20.0 * delta)
	var left := to_drop()
	if left > 1.0:
		var side := 1.0 if int(ceilf(left)) % 2 == 0 else -1.0
		e.rotation.y = lerp_angle(e.rotation.y, float(_yaw.get(e.get_instance_id(), 0.0)) + side * 0.7, minf(1.0, 12.0 * delta))
	else:
		if is_instance_valid(e.target) and e.state != EnemyBase.State.IDLE and e.state != EnemyBase.State.PATROL:
			var to: Vector3 = e.target.global_position - e.global_position
			to.y = 0.0
			if to.length() > 0.1:
				e._face_dir(to.normalized(), delta)
			if left + _step > 1.0 and e.state == EnemyBase.State.ATTACK:
				e._begin_telegraph(spb())
	e._apply_gravity(delta)
	e.move_and_slide()

## How far a robot's model leans and lifts with the beat (RobotModel): the whole of it
## in the break, a good deal in one that has not seen you, a nod in a fight.
func sway(e: Node) -> Vector2:
	var on := absf(sin(PI * beats))
	var side := cos(PI * beats)
	var big := 0.25
	if e.get("driver") == self:
		big = 1.0
	elif int(e.get("state")) <= EnemyBase.State.PATROL:
		big = 0.6
	return Vector2(side * 0.16, on * 0.22) * big

# ---------- the players ----------

## Seconds from the nearest beat.
func off_beat() -> float:
	return absf(beats - roundf(beats)) * spb()

## What a shot fired now is worth. Keeps the run: one step for each beat hit, and
## nothing left of it after a shot off the beat.
func judge(shooter: Node) -> float:
	if shooter == null:
		return 1.0
	var r: Dictionary = _runs.get_or_add(shooter.get_instance_id(), {"run": 0, "beat": -1, "hot": -INF, "kills": 0})
	if off_beat() > WINDOW[clampi(GameState.difficulty, 0, 2)]:
		r["run"] = 0
		r["kills"] = 0
		return 1.0
	var beat := int(roundf(beats))
	if beat != int(r["beat"]):
		r["beat"] = beat
		r["run"] = int(r["run"]) + 1
	r["hot"] = beats
	return MULT + MULT_STEP * (mini(int(r["run"]), RUN_MOST) - 1)

## The robots that fell inside a run.
func _on_hit(_amount: float, _at: Vector3, killed: bool, _crit: bool) -> void:
	if not killed:
		return
	for id in _runs:
		var r: Dictionary = _runs[id]
		if int(r["run"]) > 0:
			r["kills"] = int(r["kills"]) + 1
			if int(r["kills"]) == POCKET:
				GameState.in_the_pocket.emit()
