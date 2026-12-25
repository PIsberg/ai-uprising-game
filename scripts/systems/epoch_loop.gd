class_name EpochLoop
# @lat: [[level-system#The Training Loop]]
extends Node3D
## THE TRAINING LOOP: a room you live through again and again, with who you were the
## last times in it. One go is an epoch. It ends when you ring the bell ([T] / d-pad
## left, the ADVERSARIAL PATCH's key, which stands down here), when the clock runs
## out or when you go down, and then everything starts over: doors, targets, robots,
## your health and your rounds. All that is kept is your LifeTape, and next time a
## Pupil lives it beside you.
##
## In a classroom dying is only the end of an epoch (the players' health has a
## floor), so it can be the right thing to do. In a `live` room, the exam, the pupils
## fire at you and dying is dying: you come back to the same epoch.
##
## The stage (SchoolHall) says what a room is and when it is over. tests/epoch_loop_probe.

signal began(room: int, epoch: int)
signal ended(reason: String)          ## "bell", "time", "down" or "answer"
signal passed(room: int)

const ACTION := AdversarialPatch.ACTION ## rebinds and co-op copies come with it
const SHORTEST := 0.75                ## seconds before the bell answers again
const HELP_AFTER := 3.0
const AMBER := Color(1.0, 0.72, 0.2)
const RED := Color(1.0, 0.24, 0.16)

static var now: EpochLoop

class Room:
	var pad := Vector3.ZERO           ## where every epoch but the first begins
	var yaw := 0.0
	var seconds := 45.0
	var keep := 2                     ## epochs remembered; older pupils are let go
	var live := false
	var reset := Callable()           ## puts doors and targets back
	var robots := Callable()          ## func(epoch) -> the def's enemy entries

var rooms: Array[Room] = []
var room := -1
var epoch := 0                        ## in this room, from 1
var total := 0                        ## in the whole school
var clock := 0.0
var pupils: Array[Pupil] = []
var scene_of := Callable()            ## func(type) -> PackedScene, for the robots
var title := Callable()               ## func() -> String, over the bar; the epoch if unset
var _tapes: Array = []                ## one Array[LifeTape] per kept epoch, a tape per player
var _rec := {}                        ## player -> LifeTape
var _kit := {}                        ## player -> checkpoint_snapshot
var _robots: Array[Node] = []
var _numbers: Array[int] = []         ## which epoch each kept entry was
var _again := false
var _hud: SplitClock
var _tick_s := -1

func _enter_tree() -> void:
	now = self

func _exit_tree() -> void:
	if now == self:
		now = null
	_floor_health(0.0)

func _ready() -> void:
	AdversarialPatch.register_action()
	_hud = SplitClock.new()
	add_child(_hud)
	GameState.player_died.connect(func() -> void: _again = room >= 0)

## Lessons are practice: nobody dies in one.
func practice() -> bool:
	return room >= 0 and not rooms[room].live

## Whoever can stand on a plate or be shot at: the players, then the pupils.
func bodies() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for p in GameState.players():
		if p.get("_dead") != true:
			out.append(p as Node3D)
	for q in pupils:
		if is_instance_valid(q) and not q.broken:
			out.append(q)
	return out

# ---------- rooms ----------

func enter(i: int) -> void:
	if room >= 0:
		passed.emit(room)
	_clear()
	room = i
	epoch = 0
	_tapes.clear()
	_numbers.clear()
	_kit.clear()
	for p in GameState.players():
		var k: Dictionary = p.checkpoint_snapshot()
		k["health_frac"] = 1.0
		# School supplies: no room can be too much for the rounds you had left.
		for w in p.weapon_holder.weapons:
			var mag: int = w.eff_mag_size()
			k["ammo"][w.scene_file_path] = {"mag": mag, "reserve": maxi(w.reserve, mag * 3)}
		_kit[p] = k
	_floor_health(0.0 if rooms[i].live else 1.0)
	# The first epoch starts where you came in. A partner who is not there yet is.
	_begin(GameState.players().size() > 1)

## Out of the last room, or out of school.
func leave() -> void:
	if room < 0:
		return
	var was := room
	for i in pupils.size():
		if is_instance_valid(pupils[i]):
			pupils[i].dismiss(i)
	pupils.clear()
	_clear()
	room = -1
	_floor_health(0.0)
	passed.emit(was)

func _floor_health(v: float) -> void:
	for p in GameState.players():
		if p.get("hp") is Damageable:
			(p.get("hp") as Damageable).floor_health = v

func _clear() -> void:
	for q in pupils:
		if is_instance_valid(q):
			q.queue_free()
	pupils.clear()
	for r in _robots:
		if is_instance_valid(r):
			r.queue_free()
	_robots.clear()
	_rec.clear()

# ---------- epochs ----------

func _begin(from_pad: bool = true) -> void:
	_clear()
	epoch += 1
	total += 1
	clock = 0.0
	var r := rooms[room]
	if r.reset.is_valid():
		r.reset.call()
	var i := 0
	for p in GameState.players():
		if from_pad:
			var k: Dictionary = (_kit[p] as Dictionary).duplicate()
			k["position"] = r.pad + Basis(Vector3.UP, r.yaw).x * 1.6 * i
			k["rotation_y"] = r.yaw
			k["head_rotation_x"] = 0.0
			p.respawn_from_checkpoint(k)
		_rec[p] = LifeTape.new()
		_listen(p)
		i += 1
	for e in _tapes.size():
		for t: LifeTape in _tapes[e]:
			var q := Pupil.new()
			q.tape = t
			q.number = _numbers[e]
			q.live = r.live
			add_child(q)
			pupils.append(q)
	if r.robots.is_valid():
		for s: Dictionary in r.robots.call(epoch):
			_send_in(s)
	began.emit(room, epoch)

func ring(reason: String) -> void:
	if room < 0:
		return
	var kept: Array[LifeTape] = []
	for p in _rec.keys():
		if (_rec[p] as LifeTape).ticks() > 0:
			kept.append(_rec[p])
	_tapes.append(kept)
	_numbers.append(epoch)
	while _tapes.size() > rooms[room].keep:
		_tapes.pop_front()
		_numbers.pop_front()
	ended.emit(reason)
	AudioBus.play_synth_ui("school_bell", -7.0)
	_hud.start_wipe(RED if rooms[room].live else AMBER)
	_begin()

func _physics_process(delta: float) -> void:
	if GameState.current_state != GameState.State.PLAYING or room < 0:
		return
	var r := rooms[room]
	if _again: # down in the exam: the same epoch, from the top
		_again = false
		epoch -= 1
		_begin()
		return
	clock += delta
	for q in pupils:
		q.step()
	for p in GameState.players():
		if _rec.has(p):
			(_rec[p] as LifeTape).note(p)
			_listen(p)
	if not r.live:
		for p in GameState.players():
			var hp := p.get("hp") as Damageable
			if hp and hp.current_health <= hp.floor_health + 0.01:
				ring("down")
				return
	if clock >= r.seconds:
		ring("time")
	elif clock > SHORTEST:
		for p in GameState.players():
			if p.get("_dead") != true and _pin(p).just_pressed(ACTION):
				ring("bell")
				return

func _pin(p: Node) -> PlayerInput:
	var pi = p.get("input")
	return pi if pi is PlayerInput else PlayerInput.new()

## Every gun this player holds and every throw goes on the tape.
func _listen(p: Node) -> void:
	var wm = p.get("weapon_holder")
	if wm and wm.current and not wm.current.fired.is_connected(_on_fired):
		wm.current.fired.connect(_on_fired)
	if p.has_signal("threw") and not p.is_connected("threw", _on_threw):
		p.connect("threw", _on_threw)

func _on_fired(w: Weapon) -> void:
	var who := w._active_shooter
	if _rec.has(who):
		(_rec[who] as LifeTape).shot(w)

func _on_threw(who: Node, scene: PackedScene, at: Vector3, vel: Vector3) -> void:
	if _rec.has(who):
		(_rec[who] as LifeTape).thrown(scene, at, vel)

# ---------- robots ----------

## The same robots on the same spots every epoch: what your pupil learned holds.
func _send_in(s: Dictionary) -> void:
	var n := maxi(1, int(s.get("count", 1)))
	for j in n:
		var sp := EnemySpawner.new()
		sp.plain = true
		sp.enemy_scene = scene_of.call(String(s["type"]))
		sp.position = (s["pos"] as Vector3) + Vector3(1.8 * (float(j) - float(n - 1) * 0.5), 0, 0)
		sp.spawned.connect(_on_spawned)
		add_child(sp)
		_robots.append(sp)

func _on_spawned(e: Node3D) -> void:
	var b := e as EnemyBase
	if b == null:
		return
	_robots.append(b)
	# A room can be run as often as you like, so only its first robots pay.
	if epoch > 1:
		b.score_value = mini(b.score_value, 10)
		b.drop_chance = 0.0

# ---------- the clock on the screen ----------

func note(text: String, seconds: float = 2.5) -> void:
	_hud.fit()
	for f in _hud.faces:
		f["hint"].text = text
		f["note"] = seconds

func _process(delta: float) -> void:
	_hud.tick(delta)
	_hud.visible = _hud.visible and room >= 0
	if room < 0:
		return
	var r := rooms[room]
	var left := r.seconds - clock
	var col := RED if r.live else AMBER
	if left < 6.0:
		col = col.lerp(Color.WHITE, 0.5 + 0.5 * sin(left * TAU * 2.0))
	var over: String = title.call() if title.is_valid() else tr("EPOCH %d") % epoch
	for i in _hud.faces.size():
		var f: Dictionary = _hud.faces[i]
		_hud.show_face(i, over, col, left / r.seconds)
		f["note"] = maxf(0.0, float(f["note"]) - delta)
		if f["note"] <= 0.0:
			f["hint"].text = SplitClock.keys(tr("[T] RING THE BELL"), i > 0) if clock > HELP_AFTER else ""
	var s := int(ceil(left))
	if s != _tick_s:
		_tick_s = s
		if s <= 5:
			AudioBus.play_synth_ui("broadcast_blip", -10.0, 1.3)
