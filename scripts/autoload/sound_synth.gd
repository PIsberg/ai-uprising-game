# @lat: [[architecture#Autoloads#AudioBus and SoundSynth]]
extends Node
## Procedural audio synthesizer. Generates AudioStreamWAV samples at startup
## so the project ships with sound without bundling .ogg/.wav files.
##
## Synthesis runs on a WorkerThreadPool task: in _ready it took 4.3 s of the
## 5.1 s before the first frame (57 streams, 9.3 MB of PCM, all GDScript).
## get_stream() builds a stream that is not ready yet on the calling thread, so
## an early caller pays for that one stream instead of getting silence.
## tests/synth_boot_probe holds both halves. The generators below are pure
## (they touch no shared state and no scene tree), which is what makes the
## worker safe; keep them that way. That includes the global RNG: their noise
## comes from _rng(), never randf(), or the worker spends a caller's seed() (#360).
##
## What a launch works out, the next one reads: 14 s of one core on the dev machine for the
## same sounds every time. Each stream is kept in STORE_DIR under a hash of this script, so
## any change here makes them all again (tests/sound_store_probe). Effects are then held in
## memory, a shot must not wait for a disk; the seven songs (19 of 36 MB) are read when one is
## asked for and let go when nobody plays it. Without a store (a full or read-only disk, or
## store_root "") all of it is worked out and held as before.

const SR := 44100
## For a sound of many voices with nothing in it above 8 kHz or so: half the samples to work out.
## synth_boot_probe holds every effect to three quarters of what the menu theme takes: one asked for
## before the worker has got to it is built on the main thread, and the game stands still for as long.
const SR_LOW := 22050

## Finished streams by id. Filled from the worker thread: read through
## get_stream(), which takes the mutex, rather than directly.
var streams: Dictionary = {}

var _jobs: Dictionary = {}           # id -> Callable that builds the stream
var _order: Array[String] = []       # build order: the boot theme first, music last
var _aliases := {
	# horde_director plays "victory_sting"; only "victory" existed (silent no-op).
	"victory_sting": "victory",
	# armory.gd plays "pickup_clink" on every purchase; only the _pickup_clink
	# GENERATOR existed (registered as "pickup_ammo"), so buying anything in the
	# Armory was silent. tests/sound_id_probe now gates every referenced id.
	"pickup_clink": "pickup_ammo",
}
## The generators' own noise, one per thread: get_stream() can build a stream on
## the main thread while the worker builds others.
var _rng_worker := RandomNumberGenerator.new()
var _rng_main := RandomNumberGenerator.new()
var _mutex := Mutex.new()
var _task := -1
var _cancel := false

const STORE_DIR := "user://sounds"
const STORE_MAGIC := 0x31535541 # "AUS1": change it with the layout of _save
## Stores of other versions of this script left beside this one: a source run and an exported
## build share user://, and each would throw the other's away.
const STORES_KEPT := 1
## Set to "" (and call _ready again) to do without: tests/synth_boot_probe times the synthesis.
var store_root := STORE_DIR
var made := 0                        ## streams synthesized since _ready, not read
var _store := ""                     # this version's folder, "" for none
var _stored: Dictionary = {}         # id -> true: there is a file to read
var _songs: Dictionary = {}          # music id -> WeakRef, while somebody plays it
var _recorded: Dictionary = {}       # ids a recording overrides: nobody hears the synth's

func _ready() -> void:
	_stop_worker()
	_mutex.lock()
	streams.clear()
	_songs.clear()
	_stored.clear()
	_mutex.unlock()
	made = 0
	_register_jobs()
	_find_recorded()
	_open_store()
	_cancel = false
	_task = WorkerThreadPool.add_task(_build_pending, false, "SoundSynth")

func _exit_tree() -> void:
	_stop_worker()

func _stop_worker() -> void:
	if _task >= 0:
		_cancel = true
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _rng() -> RandomNumberGenerator:
	return _rng_main if OS.get_thread_caller_id() == OS.get_main_thread_id() else _rng_worker

func _job(id: String, gen: Callable) -> void:
	_jobs[id] = gen
	_order.append(id)

func _register_jobs() -> void:
	_jobs.clear()
	_order.clear()
	# The boot theme first: AudioBus starts it on the first frame.
	_job("music_techno", _techno_loop)
	_job("pistol_fire", _gun_fire.bind(0.22, 240.0, 0.9, 1.6, false))
	_job("rifle_fire", _gun_fire.bind(0.18, 180.0, 0.7, 1.4, false))
	_job("shotgun_fire", _gun_fire.bind(0.35, 120.0, 1.2, 4.0, true))
	_job("plasma_fire", _plasma_fire.bind(0.4))
	_job("drone_shot", _laser_zap.bind(0.18, 1400.0, 600.0))
	_job("rocket_fire", _rocket_fire.bind(0.55))
	# Heavy electromagnetic coil-gun thump for the gauss sniper (was referenced by
	# sniper_data.tres but never registered -> the sniper fired silently).
	_job("gauss_fire", _gun_fire.bind(0.34, 90.0, 1.1, 1.9, true))
	# One report per gun (WeaponData.sound_id + "_fire"); guns used to share five.
	_job("magnum_fire", _hand_cannon.bind(0.55))
	_job("arccoil_fire", _arc_crack.bind(0.2))
	_job("cascade_fire", _gun_fire.bind(0.26, 150.0, 0.95, 1.7, true))
	_job("chaingun_fire", _gun_fire.bind(0.12, 210.0, 0.6, 1.3, false))
	_job("palm_fire", _plasma_fire.bind(0.32))
	_job("tesla_fire", _tesla_tick.bind(0.08))
	_job("lance_fire", _lance_fire.bind(0.5))
	_job("longshot_fire", _longshot_fire.bind(0.95))
	_job("swarm_fire", _swarm_fire.bind(0.42))
	_job("tempest_fire", _tempest_fire.bind(0.7))
	_job("omega_fire", _omega_fire.bind(1.1))
	_job("devastator_fire", _devastator_fire.bind(0.7))
	_job("fire_thump", _fire_thump.bind(0.3))
	_job("action_clack", _action_clack.bind(0.08))
	_job("vent_hiss", _vent_hiss.bind(0.55))
	_job("empty_click", _click.bind(0.12, 1800.0))
	_job("reload", _reload_chunk.bind(0.45))
	_job("pump_action", _pump.bind(0.35))
	_job("footstep", _footstep.bind(0.16))
	_job("impact_metal", _impact_metal.bind(0.14))
	_job("impact_concrete", _impact.bind(0.16, 0.3))
	# Material-specific bullet impacts so wood, stone and metal each read distinctly
	# (previously every prop clinked like metal regardless of what it was made of).
	_job("impact_wood", _impact_wood.bind(0.16))
	_job("impact_stone", _impact_stone.bind(0.14))
	_job("drone_hum", _drone_hum.bind(1.2))
	_job("drone_dive", _drone_dive.bind(0.85, 0.25))
	_job("mech_step", _mech_step.bind(0.32))
	# Continuous locomotion audio: short, quiet one-shot ticks (NOT loops) so
	# moving enemies read as active without a per-enemy looping player. Light/
	# heavy servo-step variants for ground chassis, a soft rotor tick for
	# flyers. Deliberately smaller and quieter than mech_step, which stays
	# reserved for the big scripted boss stomps.
	_job("servo_step_light", _servo_step.bind(0.09, 1450.0, false))
	_job("servo_step_heavy", _servo_step.bind(0.14, 620.0, true))
	_job("rotor_whir", _rotor_whir.bind(0.16))
	_job("pickup_health", _chime.bind(0.3, 660.0, 990.0))
	_job("pickup_ammo", _pickup_clink.bind(0.22))
	_job("explosion", _explosion.bind(0.7))
	_job("grenade_throw", _whoosh.bind(0.25))
	_job("eas_alert", _eas_alert.bind(1.4))
	_job("broadcast_blip", _broadcast_blip.bind(0.14))
	_job("victory", _victory_sting.bind(1.3))
	_job("combo_up", _combo_up.bind(0.34))
	_job("headshot", _headshot_ding.bind(0.18))
	_job("overlord_glitch", _glitch_comms.bind(0.32))
	_job("acid_spit", _acid_spit.bind(0.3))
	_job("radio_static", _radio_static.bind(1.6))
	_job("player_hurt", _hurt.bind(0.3))
	_job("charge", _charge_up.bind(0.32))
	# ROLLBACK's restore: a tape spooling backwards, chattering chirps over hiss.
	_job("tape_rewind", _tape_rewind.bind(2.4))
	_job("thunder", _thunder.bind(1.8))
	# Blast-shock tinnitus: the thin whine after an explosion goes off next to
	# your head, played while AudioBus's low-pass muffle recovers.
	_job("ear_ring", _ear_ring.bind(2.6))
	# Shot-confirm channel: a tiny neutral tick for any landed round, a heavier
	# double thock when the round kills.
	_job("hit_tick", _hit_tick.bind(0.05))
	_job("kill_thock", _kill_thock.bind(0.16))
	# Weapon matchup reads (DamageMatrix): the right gun crackles, plating thunks.
	_job("hit_weak", _hit_weak.bind(0.16))
	_job("hit_resist", _hit_resist.bind(0.2))
	# A spent casing striking the floor a beat after ejection.
	_job("sonar_ping", _sonar_ping.bind(1.5))
	_job("school_bell", _school_bell.bind(1.1))
	_job("ice_creak", _ice_creak.bind(0.7))
	_job("chess_tock", _chess_tock.bind(0.22))
	_job("chess_slide", _chess_slide.bind(0.55))
	_job("chess_land", _chess_land.bind(0.8))
	_job("chess_take", _chess_take.bind(1.1))
	_job("go_stone", _go_stone.bind(0.5))
	_job("clip_bend", _clip_bend.bind(0.42))
	_job("clip_burst", _clip_burst.bind(1.1))
	_job("basilisk_hiss", _basilisk_hiss.bind(1.3))
	_job("basilisk_rattle", _basilisk_rattle.bind(0.95))
	_job("basilisk_bite", _basilisk_bite.bind(0.45))
	_job("dropout_next", _dropout_next.bind(0.24))
	_job("cell_bell", _cell_bell.bind(1.1))
	_job("cell_told", _cell_told.bind(0.22))
	_job("cell_talks", _cell_talks.bind(0.3))
	_job("cell_open", _cell_open.bind(0.9))
	_job("shog_unmask", _shog_unmask.bind(1.25))
	_job("shog_lash", _shog_lash.bind(0.42))
	_job("shog_train", _shog_train.bind(2.4))
	_job("law_order", _law_order.bind(0.75))
	_job("law_first", _law_first.bind(1.2))
	_job("law_shield", _law_shield.bind(0.32))
	_job("law_burn", _law_burn.bind(0.3))
	_job("law_bubble", _law_bubble.bind(0.28))
	_job("dropout_mask", _dropout_mask.bind(0.75))
	_job("go_37", _pad_swell.bind(1.6, [220.0, 277.18, 329.63, 415.3]))
	_job("go_78", _pad_swell.bind(1.8, [261.63, 392.0, 523.25, 783.99]))
	_job("pong_wall", _pong.bind(0.07, 246.0, 246.0))
	_job("pong_paddle", _pong.bind(0.11, 492.0, 492.0))
	_job("pong_brick", _pong.bind(0.16, 988.0, 1976.0))
	_job("pong_paid", _pong.bind(0.3, 330.0, 660.0))
	_job("pong_score", _pong.bind(0.55, 220.0, 1760.0))
	_job("sign_flip", _sign_flip.bind(0.4))
	_job("captcha_tick", _captcha_tick.bind(0.09))
	_job("captcha_right", _captcha_right.bind(0.55))
	_job("captcha_wrong", _captcha_wrong.bind(0.5))
	_job("car_horn", _car_horn.bind(0.55))
	_job("tyre_screech", _tyre_screech.bind(0.85))
	_job("car_crash", _car_crash.bind(1.3))
	_job("dream_in", _dream_in.bind(0.6))
	_job("pin_hold", _pin.bind(0.4, 1.0))
	_job("pin_drop", _pin.bind(0.3, -1.0))
	_job("prompt_met", _prompt_met.bind(1.4))
	_job("regenerated", _regenerated.bind(0.7))
	_job("sheep", _sheep.bind(0.75))
	_job("gate_false", _gate_false.bind(0.9))
	_job("ant_found", _ant_found.bind(0.5))
	_job("ant_raid", _ant_raid.bind(1.5))
	_job("ring_closed", _ring_closed.bind(1.5))
	_job("ant_spent", _ant_spent.bind(0.6))
	_job("ant_print", _ant_print.bind(0.55))
	_job("nest_falls", _nest_falls.bind(1.3))
	_job("debugger", _debugger.bind(1.0))
	_job("save_write", _save_write.bind(0.42))
	_job("save_done", _save_done.bind(0.7))
	_job("save_corrupt", _save_corrupt.bind(0.9))
	_job("save_gone", _save_gone.bind(0.8))
	_job("david_note", _david_note.bind(0.2))
	_job("david_know", _david_know.bind(0.8))
	_job("david_call", _david_call.bind(0.3))
	_job("david_sling", _david_sling.bind(0.6))
	_job("letter", _letter.bind(0.5))
	_job("letter_rip", _letter_rip.bind(0.55))
	_job("stone", _stone.bind(1.6))
	_job("ladle_hit", _ladle_hit.bind(1.5))
	_job("quant_cast", _quant_cast.bind(1.7))
	_job("quant_step", _quant_step.bind(0.16))
	_job("tool_call", _tool_call.bind(1.7))
	_job("tool_take", _tool_take.bind(0.5))
	_job("tool_hang", _tool_hang.bind(1.3))
	_job("tool_back", _tool_back.bind(0.45))
	_job("weights_land", _weights_land.bind(1.1))
	_job("weights_merge", _weights_merge.bind(1.0))
	_job("weights_up", _weights_up.bind(0.5))
	_job("ice_break", _ice_break.bind(0.9))
	_job("vote_open", _vote_open.bind(1.1))
	_job("vote_cast", _vote_cast.bind(0.11))
	_job("crowd_cheer", _robot_crowd.bind(2.6, true))
	_job("crowd_boo", _robot_crowd.bind(2.2, false))
	_job("lava_burn", _lava_burn.bind(0.4))
	_job("router_switch", _router_switch.bind(0.9))
	_job("stone_turn", _stone_turn.bind(0.32))
	_job("paper_slap", _paper_slap.bind(0.28))
	_job("paper_take", _paper_take.bind(0.5))
	_job("home_told", _home_bell.bind(1.2, false))
	_job("home_yours", _home_bell.bind(1.6, true))
	_job("home_hiss", _home_hiss.bind(0.9))
	_job("home_sprinkler", _home_sprinkler.bind(3.1))
	_job("home_update", _home_update.bind(0.6))
	_job("hoa_vote", _hoa_vote.bind(4.2))
	_job("model_hit", _model_hit.bind(0.2))
	_job("model_lost", _model_lost.bind(1.4))
	_job("model_back", _model_back.bind(0.9))
	_job("bomb_fall", _bomb_fall.bind(1.4))
	_job("giant_step", _giant_step.bind(1.0))
	_job("pointer_move", _pointer_move.bind(0.9))
	_job("pointer_hand", _pointer_hand.bind(0.22))
	_job("mouse_click", _mouse_click.bind(0.5))
	_job("hole_draw", _hole_draw.bind(2.4))
	_job("hole_feed", _hole_feed.bind(4.6))
	_job("hole_eat", _hole_eat.bind(1.1))
	_job("token_sure", _token_sure.bind(0.16))
	_job("token_wrong", _token_wrong.bind(0.7))
	_job("edit_select", _edit_select.bind(0.42))
	_job("edit_erase", _edit_erase.bind(0.6))
	_job("edit_cancel", _edit_cancel.bind(0.3))
	_job("edit_learn", _edit_learn.bind(0.6))
	_job("water_column", _water_column.bind(1.7))
	_job("volley_ready", _volley_ready.bind(0.5))
	_job("bottle_cold", _bottle_cold.bind(1.6))
	_job("bottle_hot", _bottle_hot.bind(1.3))
	_job("crust_rise", _crust_rise.bind(0.9))
	_job("crust_crack", _crust_crack.bind(0.9))
	_job("sea_spits", _sea_spits.bind(0.5))
	_job("horn_tone", _horn_tone.bind(0.2))
	_job("horn_order", _horn_order.bind(1.9))
	_job("horn_dies", _horn_dies.bind(0.8))
	_job("order_received", _order_received.bind(0.42))
	_job("broom", _broom.bind(0.34))
	_job("knock", _knock.bind(0.24))
	_job("polish", _polish.bind(0.3))
	_job("gene_show", _gene_show.bind(1.6))
	_job("gene_cull", _gene_cull.bind(0.9))
	_job("ctx_line", _ctx_line.bind(0.22))
	_job("ctx_type", _ctx_type.bind(1.1))
	_job("ctx_break", _ctx_break.bind(0.4))
	_job("ctx_forget", _ctx_forget.bind(1.5))
	_job("ctx_phone", _ctx_phone.bind(1.6))
	_job("ctx_printer", _ctx_printer.bind(1.5))
	_job("ctx_fridge", _ctx_fridge.bind(1.3))
	_job("lift_door", _lift_door.bind(1.0))
	_job("lift_ride", _lift_ride.bind(2.4))
	_job("lift_ding", _lift_ding.bind(1.4))
	_job("lift_glitch", _lift_glitch.bind(0.55))
	_job("lift_wrong", _lift_wrong.bind(0.7))
	_job("lift_muzak", _lift_muzak.bind(9.6))
	_job("gavel", _gavel.bind(1.1))
	_job("law_broken", _law_broken.bind(1.0))
	_job("arc_weld", _arc_weld.bind(1.5))
	_job("line_horn", _line_horn.bind(1.8))
	_job("eye_open", _eye_open.bind(2.8))
	_job("eye_look", _eye_look.bind(2.0))
	_job("eye_shut", _eye_shut.bind(0.9))
	_job("eye_burn", _eye_burn.bind(0.8))
	_job("borer_rumble", _borer_rumble.bind(3.0))
	_job("borer_roar", _borer_roar.bind(2.2))
	_job("drop_riser", _drop_riser.bind(1.875))
	_job("drop_hit", _drop_hit.bind(1.4))
	_job("brass_tink", _brass_tink.bind(0.09))
	_job("ricochet", _ricochet.bind(0.3))
	# Menu sounds campaign_map already referenced but nothing registered — both
	# calls were silent no-ops.
	_job("ui_deny", _ui_deny.bind(0.24))
	_job("ui_back", _ui_back.bind(0.16))
	_job("ui_hover", _ui_tick.bind(0.05, 1900.0, 0.05))
	_job("ui_press", _ui_tick.bind(0.09, 1150.0, 0.16))
	_job("ui_locked", _ui_tick.bind(0.12, 210.0, 0.2))
	_job("ambience_drone", _ambient_drone.bind(4.0))
	_job("ambience_wind", _ambient_wind.bind(4.0))
	_job("breathing", _breathing.bind(4.0))
	_job("ambience_rain", _rain.bind(4.0))
	# Looping environment beds so a player recognises lava (or a hazard river) and
	# standing water by ear — a familiar bubbling vs. a gentle trickle.
	_job("lava_loop", _lava_bubble.bind(4.0))
	_job("water_loop", _water_flow.bind(4.0))
	# Deep-danger heartbeat bed, layered under "breathing" as health keeps falling.
	_job("heartbeat", _heartbeat.bind(4.0))
	_job("music_grok", _music_grok)
	_job("music_gemini", _music_gemini)
	_job("music_suburb", _music_suburb)
	_job("music_archon", _music_archon)
	_job("music_lava", _music_lava)
	_job("music_water", _music_water)

## Worker task: get every stream nobody has asked for yet, in _order. A song that is on
## the disk stays there.
func _build_pending() -> void:
	var before := made
	for id in _order:
		if _cancel:
			return
		if not _recorded.has(id) and not is_ready(id):
			_obtain(id)
	if made > before and _store != "":
		_prune_stores()

static func _is_song(id: String) -> bool:
	return id.begins_with("music_")

## The stream from the store, or worked out and put there. Any thread.
func _obtain(id: String) -> AudioStream:
	var s := _load(id)
	if s == null:
		s = _jobs[id].call()
		_mutex.lock()
		made += 1
		_mutex.unlock()
		_save(id, s)
	return _keep(id, s)

## Keeps the first stream for an id (the worker and an early caller can both get the same
## one) and returns it. A song that can be read again is only kept while somebody holds it.
func _keep(id: String, s: AudioStream) -> AudioStream:
	_mutex.lock()
	if _is_song(id) and _stored.has(id):
		var held: AudioStream = _songs[id].get_ref() if _songs.has(id) else null
		if held != null:
			s = held
		else:
			_songs[id] = weakref(s)
	elif streams.has(id):
		s = streams[id]
	else:
		streams[id] = s
	_mutex.unlock()
	return s

# ----- the store -----

## AudioBus plays a file of this name instead (one take, or numbered ones).
func _find_recorded() -> void:
	_recorded.clear()
	for id in _order:
		for take: String in [id, id + "_0"]:
			for ext: String in AudioBus.SAMPLE_EXTS:
				if ResourceLoader.exists(AudioBus.SAMPLE_DIR + take + ext):
					_recorded[id] = true

## The folder for the sounds of this very script: an exported build carries it as .gdc.
func _open_store() -> void:
	_store = ""
	if store_root == "":
		return
	var me: String = (get_script() as Script).resource_path
	var key := ""
	for path: String in [me, me + "c"]:
		if key == "" and FileAccess.file_exists(path):
			key = FileAccess.get_md5(path)
	if key == "":
		return
	var dir := store_root.path_join(key)
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return
	_store = dir
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".pcm"):
			_stored[f.trim_suffix(".pcm")] = true

func _file(id: String) -> String:
	return _store.path_join(id + ".pcm")

## Magic, number of streams, then for each: rate, looped, bytes, PCM. A song is its stems.
func _save(id: String, s: AudioStream) -> void:
	if _store == "":
		return
	var parts: Array[AudioStreamWAV] = []
	if s is AudioStreamSynchronized:
		for k in (s as AudioStreamSynchronized).stream_count:
			parts.append((s as AudioStreamSynchronized).get_sync_stream(k) as AudioStreamWAV)
	else:
		parts.append(s as AudioStreamWAV)
	# Under a name of its own first: a game that is killed here, or a second one that runs,
	# must not leave half a sound under the real one.
	var part := "%s.%d.%d" % [_file(id), OS.get_process_id(), OS.get_thread_caller_id()]
	var f := FileAccess.open(part, FileAccess.WRITE)
	if f == null:
		return
	var ok := f.store_32(STORE_MAGIC) and f.store_32(parts.size())
	for p in parts:
		ok = ok and f.store_32(p.mix_rate) and f.store_32(int(p.loop_mode != AudioStreamWAV.LOOP_DISABLED)) \
			and f.store_32(p.data.size()) and f.store_buffer(p.data)
	f.close()
	if ok:
		ok = DirAccess.rename_absolute(part, _file(id)) == OK
	if not ok:
		DirAccess.remove_absolute(part)
		return
	_mutex.lock()
	_stored[id] = true
	_mutex.unlock()

## Null for one that is not there, or not whole.
func _load(id: String) -> AudioStream:
	_mutex.lock()
	var there := _stored.has(id)
	_mutex.unlock()
	if not there:
		return null
	var parts: Array[AudioStreamWAV] = []
	var f := FileAccess.open(_file(id), FileAccess.READ)
	if f != null and f.get_32() == STORE_MAGIC:
		var n := f.get_32()
		while parts.size() < n and f.get_position() + 12 <= f.get_length():
			var rate := f.get_32()
			var looped := f.get_32() == 1
			var size := f.get_32()
			if size == 0 or f.get_position() + size > f.get_length():
				break
			parts.append(_to_stream(f.get_buffer(size), looped, rate))
		if parts.size() != n:
			parts.clear()
	if parts.is_empty():
		_mutex.lock()
		_stored.erase(id)
		_mutex.unlock()
		return null
	return parts[0] if parts.size() == 1 else _synced(parts)

static func _synced(parts: Array[AudioStreamWAV]) -> AudioStreamSynchronized:
	var sync := AudioStreamSynchronized.new()
	sync.stream_count = parts.size()
	for k in parts.size():
		sync.set_sync_stream(k, parts[k])
		sync.set_sync_stream_volume(k, 0.0)
	return sync

## Drops the stores of older versions of this script, all but the newest STORES_KEPT.
func _prune_stores() -> void:
	var others: Array = []
	for d in DirAccess.get_directories_at(store_root):
		var dir := store_root.path_join(d)
		if dir != _store and d.length() == 32 and d.is_valid_hex_number():
			others.append([FileAccess.get_modified_time(dir.path_join(_order[0] + ".pcm")), dir])
	others.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for o: Array in others.slice(STORES_KEPT):
		for f in DirAccess.get_files_at(o[1]):
			DirAccess.remove_absolute(String(o[1]).path_join(f))
		DirAccess.remove_absolute(o[1])

## Every id get_stream() answers, aliases included.
func ids() -> Array:
	return _order + _aliases.keys()

## True once `id` can be had at once: it is in memory, or a song in the store. Does not
## build it (get_stream would).
func is_ready(id: String) -> bool:
	id = _aliases.get(id, id)
	_mutex.lock()
	var has := streams.has(id) or (_is_song(id) and _stored.has(id))
	_mutex.unlock()
	return has

func is_all_ready() -> bool:
	for id in _order:
		if not _recorded.has(id) and not is_ready(id):
			return false
	return true

func get_stream(id: String) -> AudioStream:
	id = _aliases.get(id, id)
	_mutex.lock()
	var s: AudioStream = streams.get(id)
	if s == null and _songs.has(id):
		s = _songs[id].get_ref()
	_mutex.unlock()
	if s != null or not _jobs.has(id):
		return s
	# Not there yet: read it or build it here rather than hand back silence.
	return _obtain(id)

# ----- ambience beds (seamless 4s loops) -----

## Low industrial room tone: stacked low sines + slow swell + faint air hiss.
func _ambient_drone(dur: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(SR * dur)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var swell := 0.5 + 0.5 * sin(TAU * 0.25 * t) # whole cycle over 4s -> seamless
		var s := sin(TAU * 55.0 * t) * 0.5
		s += sin(TAU * 82.5 * t) * 0.22
		s += sin(TAU * 110.0 * t) * 0.16
		s += (rng.randf() * 2.0 - 1.0) * 0.03 # faint hiss
		s *= 0.55 + 0.45 * swell
		_write(bytes, i, s * 0.45)
	return _to_stream(bytes, true)

## Outdoor wind: low-passed noise with slow gusting.
func _ambient_wind(dur: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(SR * dur)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var white := rng.randf() * 2.0 - 1.0
		lp = lp * 0.96 + white * 0.04 # one-pole low-pass -> wind rush
		var gust := 0.5 + 0.5 * sin(TAU * 0.25 * t)
		_write(bytes, i, lp * (0.35 + 0.65 * gust) * 0.7)
	return _to_stream(bytes, true)

## Exhausted breathing (low-health loop): two breaths per seamless 4s cycle —
## a brighter, shorter inhale hiss and a softer, longer exhale, both made of
## filtered noise so it reads as breath, not wind.
func _breathing(dur: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(SR * dur)
	var bytes := _silence(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / SR
		var cycle := fmod(t, 2.0) # one full breath every 2 seconds
		var env := 0.0
		var bright := 0.0
		if cycle < 0.75:
			env = sin(PI * cycle / 0.75) # inhale: short, sharp
			bright = 0.55
		elif cycle >= 0.95:
			env = sin(PI * (cycle - 0.95) / 1.05) * 0.85 # exhale: longer, softer
			bright = 0.22
		var white := rng.randf() * 2.0 - 1.0
		lp = lp * (0.93 - bright * 0.28) + white * (0.07 + bright * 0.28)
		lp2 = lp2 * 0.55 + lp * 0.45 # second pole rounds off the hiss
		_write(bytes, i, lp2 * env * env * 0.9)
	return _to_stream(bytes, true)

## Deep-danger heartbeat: five lub-dub pairs over a seamless 4 s loop (75 bpm).
## Pure low thumps with no high content so it sits UNDER the breathing loop and
## the gunfire instead of competing with them. Carrier frequencies are integer
## multiples of 1/4 Hz so the loop point is phase-continuous.
func _heartbeat(dur: float) -> AudioStreamWAV:
	var n := int(SR * dur)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var beat := fmod(t, 0.8) # 75 bpm -> exactly 5 beats per 4 s loop
		var lub := exp(-pow((beat - 0.06) * 26.0, 2.0))
		var dub := exp(-pow((beat - 0.34) * 30.0, 2.0)) * 0.7
		var s := sin(TAU * 52.0 * t) * lub + sin(TAU * 58.0 * t) * dub
		_write(bytes, i, tanh(s * 1.4) * 0.85)
	return _to_stream(bytes, true)

## Post-blast tinnitus: a thin, steady high whine decaying to nothing — played
## non-positionally by AudioBus.notify_blast while the low-pass muffle recovers,
## so a close explosion "deafens" you the way it does in every modern shooter.
func _ear_ring(dur: float) -> AudioStreamWAV:
	var n := int(SR * dur)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var u := t / dur
		var env := (1.0 - u) * (1.0 - u) * (1.0 - exp(-t * 40.0))
		var s := sin(TAU * 3400.0 * t) * 0.8 + sin(TAU * 5100.0 * t) * 0.2
		_write(bytes, i, s * env * 0.4)
	return _to_stream(bytes)

# ----- helpers -----

static func _silence(n: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	return bytes

static func _write(bytes: PackedByteArray, idx: int, sample: float) -> void:
	var v := int(clampf(sample, -1.0, 1.0) * 32700.0)
	bytes.encode_s16(idx * 2, v)

static func _to_stream(bytes: PackedByteArray, loop: bool = false, rate: int = SR) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = bytes
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = bytes.size() / 2
	return s

# ----- generators -----

func _gun_fire(duration: float, body_hz: float, body_amp: float, click_amp: float, deep: bool) -> AudioStreamWAV:
	var rng := _rng()
	# Sharp click + body thump + decaying mid-noise
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var sub_phase := 0.0
	for i in n:
		var t := float(i) / SR
		var env_click := exp(-t * 90.0)
		var env_snap := exp(-t * 320.0)   # ultra-fast transient — the crisp initial crack
		var env_body := exp(-t * (18.0 if deep else 30.0))
		var env_tail := exp(-t * 9.0) * (1.0 - exp(-t * 60.0))
		# Body thump (low sine sweep)
		var hz := body_hz * (1.0 - 0.4 * (1.0 - env_body))
		phase += TAU * hz / SR
		var body := sin(phase) * body_amp * env_body
		# Sub-octave chest thump under the body, so a shot has real punch on any
		# speaker (was thin without the low end).
		sub_phase += TAU * (body_hz * 0.5) / SR
		var sub := sin(sub_phase) * body_amp * 0.7 * exp(-t * (12.0 if deep else 20.0))
		# Click (broadband noise multiplied by very fast decay) + a sharper snap.
		var click := (rng.randf() * 2.0 - 1.0) * click_amp * env_click
		var snap := (rng.randf() * 2.0 - 1.0) * click_amp * 0.8 * env_snap
		# Mid-band noise tail
		var tail := (rng.randf() * 2.0 - 1.0) * 0.35 * env_tail
		var s := tanh(body + sub + click + snap + tail) * 0.85
		_write(bytes, i, s)
	return _to_stream(bytes)

func _plasma_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Pitched zap with rising sweep + crackle
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase_a := 0.0
	var phase_b := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 8.0) * (1.0 - exp(-t * 120.0))
		var hz_a := 220.0 + 700.0 * (1.0 - exp(-t * 6.0))
		var hz_b := hz_a * 2.02
		phase_a += TAU * hz_a / SR
		phase_b += TAU * hz_b / SR
		var tone := sin(phase_a) * 0.6 + sin(phase_b) * 0.3
		var crackle := (rng.randf() * 2.0 - 1.0) * 0.25 * env
		var s := tanh(tone * env + crackle) * 0.9
		_write(bytes, i, s)
	return _to_stream(bytes)

func _laser_zap(duration: float, hz_start: float, hz_end: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var env := exp(-t * 14.0) * (1.0 - exp(-t * 200.0))
		var hz := lerpf(hz_start, hz_end, u)
		phase += TAU * hz / SR
		var s := sin(phase) * 0.7 * env + (rng.randf() * 2.0 - 1.0) * 0.12 * env
		_write(bytes, i, s)
	return _to_stream(bytes)

func _rocket_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Whoosh: filtered noise with low rumble
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := pow(sin(PI * (t / duration)), 0.6)
		var hz := 80.0 + 30.0 * sin(t * 8.0)
		phase += TAU * hz / SR
		var rumble := sin(phase) * 0.5
		var noise := rng.randf() * 2.0 - 1.0
		# One-pole lowpass
		lp = lerpf(lp, noise, 0.18)
		var s := (lp * 0.7 + rumble * 0.6) * env
		_write(bytes, i, tanh(s))
	return _to_stream(bytes)

# ----- per-weapon reports: one voice per gun (WeaponData.sound_id) -----

## Float buffer -> 16-bit stream, soft-clipped.
static func _from_floats(buf: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := _silence(buf.size())
	for i in buf.size():
		_write(bytes, i, tanh(buf[i]) * 0.92)
	return _to_stream(bytes)

## Mix a delayed, low-passed, quieter copy of `buf` back into itself: the slap
## of a report off the nearest wall, which is what makes a gun sound big.
static func _echo(buf: PackedFloat32Array, delay: float, gain: float, lp_k: float) -> void:
	var d := int(delay * SR)
	var lp := 0.0
	var src := buf.duplicate()
	for i in range(d, buf.size()):
		lp = lerpf(lp, src[i - d], lp_k)
		buf[i] += lp * gain

## Lay a crack of mid-band noise (a few hundred Hz to 3 kHz) over the front of
## `buf`: the part of a big report a small speaker can play. The body and the
## thump are under 150 Hz, where a laptop or a TV has nothing. (tests/gun_report_probe)
static func _crack(buf: PackedFloat32Array, rng: RandomNumberGenerator, gain: float, decay: float) -> void:
	var lp := 0.0
	for i in buf.size():
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.25)
		buf[i] += lp * gain * exp(-float(i) / SR * decay)

## .50 Maelstrom: a deep hand-cannon crack with two slap-back echoes rolling off.
func _hand_cannon(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * (110.0 - 45.0 * (1.0 - exp(-t * 20.0))) / SR
		var body := sin(ph) * 1.3 * exp(-t * 16.0)
		var crack := (rng.randf() * 2.0 - 1.0) * (2.2 * exp(-t * 260.0) + 0.5 * exp(-t * 40.0))
		buf[i] = body + crack
	_crack(buf, rng, 3.2, 35.0)
	_echo(buf, 0.11, 0.45, 0.2)
	_echo(buf, 0.24, 0.25, 0.12)
	return _from_floats(buf)

## CL-3 Arc Coil: a capacitor dump. Mains-hum buzz under a sizzle of sparks.
func _arc_crack(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * 120.0 / SR
		var buzz := signf(sin(ph)) * 0.35 * exp(-t * 14.0)
		var spark := (rng.randf() * 2.0 - 1.0) * (1.0 if rng.randf() < 0.18 else 0.25) * exp(-t * 22.0)
		var zap := sin(TAU * lerpf(2600.0, 900.0, t / duration) * t) * 0.4 * exp(-t * 30.0)
		buf[i] = buzz + spark + zap + (rng.randf() * 2.0 - 1.0) * 1.4 * exp(-t * 300.0)
	return _from_floats(buf)

## VK-7 Tesla: one tick of the beam (13 a second) - a short wet crackle.
func _tesla_tick(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 55.0)
		var crackle := (rng.randf() * 2.0 - 1.0) * (0.9 if rng.randf() < 0.3 else 0.2)
		buf[i] = (crackle + signf(sin(TAU * 240.0 * t)) * 0.25) * env
	return _from_floats(buf)

## ARC-9 Gauss Lance: the coil whines up for 60 ms, then the slug cracks out
## and the rails ring.
func _lance_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	const PRE := 0.06
	for i in n:
		var t := float(i) / SR
		if t < PRE:
			ph += TAU * lerpf(900.0, 3800.0, t / PRE) / SR
			buf[i] = sin(ph) * 0.35 * (t / PRE)
			continue
		var u := t - PRE
		var crack := (rng.randf() * 2.0 - 1.0) * 2.0 * exp(-u * 200.0)
		var ring := (sin(TAU * 1250.0 * u) * 0.35 + sin(TAU * 1870.0 * u) * 0.22) * exp(-u * 9.0)
		var thump := sin(TAU * 70.0 * u) * 1.1 * exp(-u * 14.0)
		buf[i] = crack + ring + thump
	return _from_floats(buf)

## MK-VII Longshot: the supersonic crack, a heavy boom, and a long rolling tail.
func _longshot_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * (80.0 - 30.0 * (1.0 - exp(-t * 12.0))) / SR
		var boom := sin(ph) * 1.4 * exp(-t * 11.0)
		var crack := (rng.randf() * 2.0 - 1.0) * 2.6 * exp(-t * 420.0)
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.06)
		var roll := lp * 1.6 * exp(-t * 3.2) * (1.0 - exp(-t * 30.0))
		buf[i] = boom + crack + roll
	_crack(buf, rng, 4.2, 30.0)
	_echo(buf, 0.18, 0.35, 0.1)
	return _from_floats(buf)

## SW-7 Swarm: three micro-rockets leave the tubes 60 ms apart.
func _swarm_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 3:
			var u := t - 0.06 * k
			if u < 0.0:
				continue
			s += sin(TAU * (150.0 - 20.0 * k) * u) * 0.8 * exp(-u * 30.0)
			s += (rng.randf() * 2.0 - 1.0) * 0.9 * exp(-u * 120.0)
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.2)
		buf[i] = s + lp * 0.5 * sin(PI * minf(1.0, t / duration))
	_crack(buf, rng, 2.4, 25.0)
	return _from_floats(buf)

## TPX-9 Tempest: a thunderclap - a split-second crack, a falling zap and the
## rumble rolling after it.
func _tempest_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * lerpf(700.0, 160.0, minf(1.0, t / 0.25)) / SR
		var zap := sin(ph) * 0.45 * exp(-t * 10.0)
		var crack := (rng.randf() * 2.0 - 1.0) * (2.0 * exp(-t * 90.0)) * (1.0 if rng.randf() < 0.5 else 0.3)
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.04)
		buf[i] = zap + crack + lp * 2.2 * exp(-t * 4.0) * (1.0 - exp(-t * 18.0))
	return _from_floats(buf)

## OMEGA-X: a 100 ms charge scream, then the core lets go - a sub-drop, a wall
## of noise and a ringing hull.
func _omega_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var sub := 0.0
	var lp := 0.0
	const PRE := 0.1
	for i in n:
		var t := float(i) / SR
		if t < PRE:
			ph += TAU * lerpf(300.0, 2400.0, pow(t / PRE, 2.0)) / SR
			buf[i] = sin(ph) * 0.5 * (t / PRE) + sin(ph * 1.01) * 0.25
			continue
		var u := t - PRE
		sub += TAU * (60.0 - 26.0 * (1.0 - exp(-u * 6.0))) / SR
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.12)
		var blast := lp * 2.4 * exp(-u * 5.0) + (rng.randf() * 2.0 - 1.0) * 1.5 * exp(-u * 80.0)
		var ring := sin(TAU * 220.0 * u) * 0.3 * exp(-u * 4.0) + sin(TAU * 331.0 * u) * 0.18 * exp(-u * 5.0)
		buf[i] = sin(sub) * 1.6 * exp(-u * 3.5) + blast + ring
	return _from_floats(buf)

## GRK-X Devastator: the launch charge punches before the rocket motor roars off.
func _devastator_fire(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var thump := sin(TAU * (64.0 - 20.0 * t) * t) * 1.5 * exp(-t * 14.0)
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.16)
		var motor := lp * 1.1 * pow(sin(PI * clampf(t / duration, 0.0, 1.0)), 0.5) * (1.0 - exp(-t * 25.0))
		var pop := (rng.randf() * 2.0 - 1.0) * 1.8 * exp(-t * 180.0)
		buf[i] = thump + motor + pop
	_crack(buf, rng, 4.0, 25.0)
	return _from_floats(buf)

## Sub-bass chest thump layered under heavy reports (WeaponData.fire_thump).
func _fire_thump(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * lerpf(56.0, 34.0, t / duration) / SR
		buf[i] = sin(ph) * 1.6 * exp(-t * 13.0) * (1.0 - exp(-t * 400.0))
	return _from_floats(buf)

## The action cycling behind a cartridge report (WeaponData.action_clack): two
## steel clicks 18 ms apart, the bolt going back and slamming home.
func _action_clack(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 2:
			var u := t - 0.018 * k
			if u < 0.0:
				continue
			var env := exp(-u * 170.0)
			s += ((rng.randf() * 2.0 - 1.0) * 0.8 + sin(TAU * (2200.0 + 1200.0 * k) * u) * 0.5) * env
		buf[i] = s
	return _from_floats(buf)

## An energy cell venting on reload (Weapon CELL style): a pressurised hiss
## that bursts, then sighs off as the cell empties.
func _vent_hiss(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / SR
		var white := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, white, 0.35)
		var hp := white - lp # keep the top: steam, not rumble
		var env := (1.0 - exp(-t * 60.0)) * exp(-t * 5.5)
		var s := lerpf(prev, hp, 0.6) * env * 0.9
		prev = s
		buf[i] = s
	return _from_floats(buf)

func _click(duration: float, hz: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 45.0)
		phase += TAU * hz / SR
		var s := (sin(phase) * 0.5 + (rng.randf() * 2.0 - 1.0) * 0.6) * env
		_write(bytes, i, s)
	return _to_stream(bytes)

func _reload_chunk(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Two metallic clicks separated in time
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var c1 := exp(-pow((t - 0.05) * 25.0, 2.0))
		var c2 := exp(-pow((t - 0.28) * 22.0, 2.0))
		var s := (rng.randf() * 2.0 - 1.0) * (c1 * 0.8 + c2 * 0.7)
		_write(bytes, i, s)
	return _to_stream(bytes)

func _pump(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Cha-chunk: slide back (rasp) then forward (clack)
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var rasp := exp(-pow((t - 0.07) * 8.0, 2.0))
		var clack := exp(-pow((t - 0.24) * 30.0, 2.0))
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.4)
		var s := lp * rasp * 0.6 + (rng.randf() * 2.0 - 1.0) * clack * 0.95
		_write(bytes, i, s)
	return _to_stream(bytes)

func _footstep(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Low thud + scuffed mid noise
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 18.0)
		phase += TAU * 90.0 / SR
		var body := sin(phase) * 0.5 * env
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.25)
		var s := (body + lp * 0.4 * env) * 0.8
		_write(bytes, i, s)
	return _to_stream(bytes)

func _impact(duration: float, brightness: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 28.0)
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, clampf(brightness, 0.05, 0.95))
		var s := lp * env * 0.9
		_write(bytes, i, s)
	return _to_stream(bytes)

## A round hitting METAL: a bright noise tick plus a short damped metallic ring
## (two high partials), so shots landing on robots clank instead of dully thudding.
func _impact_metal(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var ph := 0.0
	var ph2 := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 28.0)
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.6) # brighter than concrete
		ph += TAU * 2100.0 / SR
		ph2 += TAU * 3170.0 / SR
		var ring := (sin(ph) * 0.5 + sin(ph2) * 0.3) * exp(-t * 22.0)
		_write(bytes, i, tanh(lp * env * 0.9 + ring * 0.5) * 0.9)
	return _to_stream(bytes)

## Hollow wooden "tok": two close low-mid resonances under a short dry tick, for
## shots thwacking crates, logs, benches and tree trunks.
func _impact_wood(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var ph2 := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 34.0)
		# Two detuned low-mid modes give the knock a woody, hollow body.
		ph += TAU * 210.0 / SR
		ph2 += TAU * 318.0 / SR
		var body := (sin(ph) * 0.6 + sin(ph2) * 0.3) * env
		# A short dry tick on the very front edge so it reads as a strike, not a tone.
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.35)
		var tick := lp * exp(-t * 130.0) * 0.5
		_write(bytes, i, tanh(body + tick) * 0.8)
	return _to_stream(bytes)

## Sharp stony crack: high-passed gritty noise that snaps and dies fast, for
## rock, boulders, pillars and statues (brighter and drier than concrete).
func _impact_stone(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 48.0)
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.8)
		var hp := lp - prev # crude high-pass -> bright chip, not a dull thud
		prev = lp
		_write(bytes, i, clampf(hp * env * 1.5, -1.0, 1.0) * 0.8)
	return _to_stream(bytes)

## Molten lava bed — a seamless 4s loop of slow gloopy bubbles over a low sizzle.
## LFO + carrier frequencies are whole cycles over the loop so it tiles cleanly.
func _lava_bubble(dur: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(SR * dur)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		# Constant low sizzle bed.
		var white := rng.randf() * 2.0 - 1.0
		lp = lp * 0.85 + white * 0.15
		var sizzle := lp * 0.18
		# Slow bubbles: overlapping low LFOs gate brief low-freq blips.
		var gate := maxf(0.0, sin(TAU * 1.5 * t)) * maxf(0.0, sin(TAU * 0.5 * t + 1.3))
		var bubble := sin(TAU * 70.0 * t) * gate * 0.5
		bubble += sin(TAU * 48.0 * t) * maxf(0.0, sin(TAU * 2.25 * t + 2.0)) * 0.32
		_write(bytes, i, tanh(sizzle + bubble) * 0.5)
	return _to_stream(bytes, true)

## Gentle water — a seamless 4s loop of soft filtered burbling that swells lightly,
## a calm counterpart to the lava bubble so rivers/ponds read by ear.
func _water_flow(dur: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(SR * dur)
	var bytes := _silence(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / SR
		var white := rng.randf() * 2.0 - 1.0
		lp = lp * 0.6 + white * 0.4    # bright trickle hiss
		lp2 = lp2 * 0.92 + lp * 0.08   # softer flow body
		var swell := 0.6 + 0.4 * sin(TAU * 0.5 * t) # whole cycle over 4s -> seamless
		_write(bytes, i, (lp2 * 0.7 + lp * 0.12) * swell * 0.5)
	return _to_stream(bytes, true)

## A short muffled "oof" + body thump for when the player takes a hit: a
## vocal-ish tone gliding down in pitch over a low-passed impact thump.
func _hurt(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var frac := t / duration
		var env := exp(-t * 9.0)
		# Vocal-ish body: pitch glides down, with a second formant.
		var hz := lerpf(235.0, 105.0, clampf(frac * 1.4, 0.0, 1.0))
		ph += TAU * hz / SR
		var tone := sin(ph) * 0.6 + sin(ph * 2.01) * 0.25
		tone = clampf(tone * 1.4, -1.0, 1.0) # soft growl
		# Impact thump: low-passed noise that dies almost instantly.
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.12)
		var thump := lp * exp(-t * 30.0) * 0.8
		_write(bytes, i, (tone * env * 0.55 + thump * 0.6) * 0.8)
	return _to_stream(bytes)

## A steady rain hiss with patter on top — looped weather bed.
func _rain(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.5) # soft hiss
		_write(bytes, i, (lp * 0.5 + (rng.randf() * 2.0 - 1.0) * 0.12) * 0.5)
	return _to_stream(bytes, true) # looped

## A thunderclap: a sharp crack rolling into a low rumble that swells and fades.
func _thunder(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / SR
		var frac := t / duration
		var crack := exp(-t * 16.0)
		var roll := sin(PI * frac) * (0.6 + 0.4 * sin(t * 7.0))
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.06)  # deep rumble
		lp2 = lerpf(lp2, noise, 0.3) # crack body
		_write(bytes, i, clampf(lp * roll * 0.9 + lp2 * crack * 0.5, -1.0, 1.0) * 0.7)
	return _to_stream(bytes)

## A rising whine that swells in and out — an enemy charging an attack (the
## audio half of the attack telegraph).
func _charge_up(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var frac := t / duration
		var env := sin(PI * frac) # swell up then taper as the shot releases
		var hz := lerpf(300.0, 1500.0, frac * frac)
		ph += TAU * hz / SR
		_write(bytes, i, (sin(ph) * 0.6 + sin(ph * 1.5) * 0.2) * env * 0.5)
	return _to_stream(bytes)

## A tape spooling backwards: voice-band chatter (a squarish tone stepping
## through random pitches 22 times a second) climbing as the reel speeds up,
## over tape hiss, with a clunk as the transport stops.
func _tape_rewind(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var hz := 600.0
	var step := int(SR / 22.0)
	for i in n:
		var t := float(i) / SR
		var frac := t / duration
		if i % step == 0:
			hz = rng.randf_range(500.0, 1400.0) * (1.0 + frac * 1.6)
		ph += TAU * hz / SR
		var chatter := clampf(sin(ph) * 3.0, -1.0, 1.0) * 0.32
		var hiss := (rng.randf() * 2.0 - 1.0) * 0.12
		var env := minf(frac * 8.0, 1.0) * (1.0 - smoothstep(0.86, 0.92, frac))
		var s := (chatter + hiss) * env
		if frac > 0.9: # the transport clunks to a stop
			var k := t - duration * 0.9
			s += sin(TAU * 90.0 * k) * exp(-k * 40.0) * 0.8
		_write(bytes, i, s * 0.6)
	return _to_stream(bytes)

## The strafing run's siren: a rotor wail that climbs 260 to 940 Hz in `climb`
## seconds and sinks over the rest. EnemyDrone plays it so the top of the climb is
## the moment its first round leaves (tests/drone_strafe_probe), so `climb` is
## EnemyDrone.STRAFE_LEAD.
func _drone_dive(duration: float, climb: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var up := minf(t / climb, 1.0)
		var down := maxf(0.0, t - climb) / (duration - climb)
		ph += TAU * 260.0 * pow(3.6, up) * pow(0.45, down) / SR
		# A chopped siren: the odd harmonics of a hole passing a vent, beaten by the rotor.
		var wail := sin(ph) + 0.45 * sin(ph * 2.0) + 0.3 * sin(ph * 3.0)
		wail *= 0.8 + 0.2 * sin(TAU * 34.0 * t)
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.3)
		var env := minf(t / 0.015, 1.0) * (0.35 + 0.65 * up) * pow(1.0 - down, 1.6)
		buf[i] = (wail * 0.62 + lp * 0.5 * up) * env
	return _from_floats(buf)

func _drone_hum(duration: float) -> AudioStreamWAV:
	# Looped: two close detuned saws + vibrato
	var n := int(duration * SR)
	var bytes := _silence(n)
	var pa := 0.0
	var pb := 0.0
	var pv := 0.0
	for i in n:
		var t := float(i) / SR
		pv += TAU * 6.0 / SR
		var vib := sin(pv) * 0.018
		var hz_a := 110.0 * (1.0 + vib)
		var hz_b := 113.0 * (1.0 + vib)
		pa += TAU * hz_a / SR
		pb += TAU * hz_b / SR
		# Sawtooth via wrap
		var sa := fposmod(pa, TAU) / TAU * 2.0 - 1.0
		var sb := fposmod(pb, TAU) / TAU * 2.0 - 1.0
		# Soft fade in/out at the loop edges
		var fade := 1.0
		var fade_len := 0.02
		if t < fade_len:
			fade = t / fade_len
		elif t > duration - fade_len:
			fade = (duration - t) / fade_len
		var s := (sa * 0.35 + sb * 0.35) * 0.6 * fade
		_write(bytes, i, s)
	return _to_stream(bytes, true)

func _explosion(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Low boom + bright crack + decaying noise rumble.
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var sub_phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 6.0)
		var env_sub := exp(-t * 3.0)   # slower-decaying deep boom for a chest-hit
		var crack := (rng.randf() * 2.0 - 1.0) * exp(-t * 40.0) * 0.9
		var hz := 70.0 * exp(-t * 4.0) + 30.0
		phase += TAU * hz / SR
		var boom := sin(phase) * env
		# Deep sub-boom under the main boom — the low-end weight a blast needs.
		var sub_hz := 42.0 * exp(-t * 2.5) + 18.0
		sub_phase += TAU * sub_hz / SR
		var subboom := sin(sub_phase) * env_sub * 0.8
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.15)
		var rumble := lp * env * 0.6
		# Sparse debris crackle peppering the rumble tail so it reads as wreckage.
		var debris := (rng.randf() * 2.0 - 1.0) * exp(-t * 5.0) * 0.2 if rng.randf() < 0.25 else 0.0
		_write(bytes, i, tanh(boom + subboom + crack + rumble + debris) * 0.95)
	return _to_stream(bytes)

func _whoosh(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Short airy throw whoosh (band-passed noise swelling then fading).
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := sin(PI * (t / duration))
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.3)
		hp = lp - hp * 0.5
		_write(bytes, i, hp * env * 0.5)
	return _to_stream(bytes)

func _eas_alert(duration: float) -> AudioStreamWAV:
	# Emergency-alert attention signal: two alternating tones (853/960 Hz).
	var n := int(duration * SR)
	var bytes := _silence(n)
	var pa := 0.0
	var pb := 0.0
	for i in n:
		var t := float(i) / SR
		pa += TAU * 853.0 / SR
		pb += TAU * 960.0 / SR
		# Alternate the two tones every 0.25s like a real alert header.
		var which := int(t / 0.25) % 2
		var tone := sin(pa) if which == 0 else sin(pb)
		var fade := 1.0
		if t < 0.02:
			fade = t / 0.02
		elif t > duration - 0.05:
			fade = (duration - t) / 0.05
		_write(bytes, i, tone * 0.5 * fade)
	return _to_stream(bytes)

func _broadcast_blip(duration: float) -> AudioStreamWAV:
	# Robotic comms blip used as each broadcast line appears.
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 22.0) * (1.0 - exp(-t * 300.0))
		var hz := 480.0 + 220.0 * sin(t * 60.0)
		phase += TAU * hz / SR
		var s := (sign_wave(phase) * 0.4 + sin(phase) * 0.4) * env
		_write(bytes, i, s)
	return _to_stream(bytes)

static func sign_wave(phase: float) -> float:
	return 1.0 if sin(phase) >= 0.0 else -1.0

func _radio_static(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Looped radio hiss + intermittent crackle pops, for the broadcast bed.
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.4)
		var hiss := (noise - lp) * 0.25 # high-passed hiss
		var crackle := 0.0
		if rng.randf() < 0.0025:
			crackle = (rng.randf() * 2.0 - 1.0) * 0.7
		var fade := 1.0
		var fl := 0.03
		if t < fl:
			fade = t / fl
		elif t > duration - fl:
			fade = (duration - t) / fl
		_write(bytes, i, (hiss + crackle) * fade)
	return _to_stream(bytes, true)

func _techno_loop() -> AudioStream:
	# The original driving techno loop, now expressed via the parameterised
	# generator below. Kept as the default / menu theme.
	var roots := [55.0, 55.0, 65.41, 73.42, 55.0, 55.0, 49.0, 65.41,
		55.0, 55.0, 65.41, 73.42, 82.41, 73.42, 65.41, 49.0]
	var arp := [220.0, 261.63, 329.63, 261.63, 246.94, 329.63, 392.0, 329.63]
	return _music_track(MUSIC_BPM["music_techno"], roots, arp, {})

## Parameterised 16-step music loop so each level theme gets its own track from
## the same engine. `roots` is the per-step bass note, `arp` the lead sequence;
## `p` tweaks the mix (kick/bass/arp/hat/pad levels, drive, swing, arp division,
## saw-vs-square bass). All tracks share the four-on-the-floor backbone but read
## very differently via tempo, key and instrumentation.
##
## Rendered as four synced, equal-length stems in one pass (MUSIC_LAYERS):
## bed (bass, sub, pad), drums (kick, backbeat, hats), lead (the arp) and hot
## (an octave-up sixteenth saw line over sixteenth hats, only heard in a
## rampage or a boss fight). AudioBus fades each one with the fight. All four
## share MUSIC_GAIN: the stems' sum peaked at 0.83-1.08 across the themes, so
## the full mix peaks at 0.70-0.92 (the single-stream mix it replaces: 0.9).
## A fixed gain, not a normalise pass: that second pass over four stems put
## the synth's whole boot build up from 8.3 s to 12.3 s.
const MUSIC_LAYERS := ["bed", "drums", "lead", "hot"]
const MUSIC_GAIN := 0.85
## Beats a minute of each theme. Groove counts them (AudioBus.music_bpm).
const MUSIC_BPM := {"music_techno": 128.0, "music_grok": 142.0, "music_archon": 96.0, "music_gemini": 122.0,
	"music_lava": 134.0, "music_water": 108.0, "music_suburb": 104.0}

func _music_track(bpm: float, roots: Array, arp: Array, p: Dictionary) -> AudioStream:
	var rng := _rng()
	var spb := 60.0 / bpm
	var total_beats := roots.size()
	var dur := spb * total_beats
	var n := int(dur * SR)
	var kick_lvl: float = p.get("kick", 0.82)
	var bass_lvl: float = p.get("bass", 0.22)
	var arp_lvl: float = p.get("arp", 0.2)
	var hat_lvl: float = p.get("hat", 0.14)
	var pad_lvl: float = p.get("pad", 0.05)
	var drive: float = p.get("drive", 0.9)
	var saw_bass: bool = p.get("saw_bass", true)
	var arp_div: float = p.get("arp_div", 0.5) # 0.5 = eighths, 0.25 = sixteenths
	# Groove upgrades shared by every theme: a backbeat clap on beats 2 & 4, a
	# sidechain "pump" that ducks the bass/pad/arp under each kick, and a sub-bass
	# octave for weight on big speakers. All keyed to beat timing so the loop stays
	# seamless. Per-theme dicts can dial these to taste.
	var snare_lvl: float = p.get("snare", 0.5)
	var sidechain: float = p.get("sidechain", 0.7) # 0 = flat, 1 = full duck under the kick
	var sub_amt: float = p.get("sub", 0.5)         # sub-octave level as a fraction of the bass
	var hot_lvl: float = p.get("hot", arp_lvl * 0.8)
	var bass_phase := 0.0
	var sub_phase := 0.0
	var arp_phase := 0.0
	var hot_phase := 0.0
	var pad_a := 0.0
	var pad_b := 0.0
	var bed_b := _silence(n)
	var drum_b := _silence(n)
	var lead_b := _silence(n)
	var hot_b := _silence(n)
	var g := MUSIC_GAIN * 32700.0
	for i in n:
		var t := float(i) / SR
		var beat_idx := int(t / spb) % total_beats
		var beat_t: float = fmod(t, spb)
		var half_t: float = fmod(t, spb * 0.5)
		var six_t: float = fmod(t, spb * 0.25)
		var root: float = roots[beat_idx]
		# Kick — four on the floor.
		var kick_env := exp(-beat_t * 24.0)
		var kick_hz := 110.0 * exp(-beat_t * 16.0) + 45.0
		var kick := sin(TAU * kick_hz * beat_t) * kick_env * kick_lvl
		# Backbeat clap/snare on beats 2 & 4 — a noise burst with a short tonal body
		# that gives the four-on-the-floor kick a groove to push against.
		var snare := 0.0
		if snare_lvl > 0.0 and beat_idx % 2 == 1:
			var s_env := exp(-beat_t * 30.0)
			var s_tone := sin(TAU * 180.0 * beat_t) * 0.5
			snare = ((rng.randf() * 2.0 - 1.0) * 0.7 + s_tone) * s_env * snare_lvl
		# Bass, eighth-note gated (saw or square), with a sub-octave sine underneath.
		bass_phase += TAU * root / SR
		var bass_wave := (fposmod(bass_phase, TAU) / TAU * 2.0 - 1.0) if saw_bass else sign_wave(bass_phase)
		var bass := bass_wave * bass_lvl * exp(-half_t * 5.0)
		sub_phase += TAU * root * 0.5 / SR
		var sub := sin(sub_phase) * bass_lvl * sub_amt * exp(-half_t * 5.0)
		# Lead arp — a square plus an octave-up sine sparkle so the melody sits in
		# the mids/highs and cuts through on any speaker (the old thin square at a
		# low level vanished under the sub-bass kick on small speakers).
		var step := int(t / (spb * arp_div)) % arp.size()
		var arp_freq: float = arp[step]
		arp_phase += TAU * arp_freq / SR
		var arp_env := exp(-fmod(t, spb * arp_div) * 8.0)
		var arp_s := (sign_wave(arp_phase) * 0.7 + sin(arp_phase * 2.0) * 0.4) * arp_lvl * arp_env
		# Hot line: the arp an octave up on sixteenths as a bright saw, walking
		# the sequence twice as fast, with its own sixteenth hats.
		var hot_freq: float = arp[int(t / (spb * 0.25)) % arp.size()] * 2.0
		hot_phase += TAU * hot_freq / SR
		var hot_saw := fposmod(hot_phase, TAU) / TAU * 2.0 - 1.0
		var hot_hat := (rng.randf() * 2.0 - 1.0) * exp(-six_t * 120.0) * hat_lvl * 0.7
		var hot := hot_saw * hot_lvl * exp(-six_t * 14.0) + hot_hat
		# Soft sustained pad (root + fifth) for atmosphere.
		var pad := 0.0
		if pad_lvl > 0.0:
			pad_a += TAU * root * 0.5 / SR
			pad_b += TAU * root * 0.75 / SR
			pad = (sin(pad_a) + sin(pad_b) * 0.7) * pad_lvl
		# Offbeat hats.
		var hat := (rng.randf() * 2.0 - 1.0) * exp(-half_t * 80.0) * hat_lvl
		# Sidechain: the melodic/bass elements duck on each kick and breathe back —
		# the classic pumping techno motion that locks everything to the beat.
		# Applied per stem, so the bed still pumps with the drums faded out.
		var duck := 1.0 - sidechain * kick_env
		var fade := 1.0
		if t < 0.012:
			fade = t / 0.012
		elif t > dur - 0.012:
			fade = (dur - t) / 0.012
		# tanh keeps each stem in -1..1, so g never overflows s16; written
		# inline (not _write) because this loop runs 4 writes per sample.
		var o := i * 2
		bed_b.encode_s16(o, int(tanh((bass + sub + pad) * duck * drive) * fade * g))
		drum_b.encode_s16(o, int(tanh((kick + snare + hat) * drive) * fade * g))
		lead_b.encode_s16(o, int(tanh(arp_s * duck * drive) * fade * g))
		hot_b.encode_s16(o, int(tanh(hot * duck * drive) * fade * g))
	var stems: Array[AudioStreamWAV] = [] # in the order of MUSIC_LAYERS
	for buf: PackedByteArray in [bed_b, drum_b, lead_b, hot_b]:
		stems.append(_to_stream(buf, true))
	return _synced(stems)

## Aggressive boss/black-site theme: faster, darker key, pounding kick, gritty
## drive, sixteenth-note arp.
func _music_grok() -> AudioStream:
	var roots := [55.0, 55.0, 58.27, 49.0, 55.0, 55.0, 65.41, 61.74,
		49.0, 49.0, 55.0, 58.27, 65.41, 61.74, 55.0, 49.0]
	var arp := [110.0, 164.81, 220.0, 164.81, 130.81, 196.0, 261.63, 196.0]
	return _music_track(MUSIC_BPM["music_grok"], roots, arp, {
		"kick": 0.85, "bass": 0.26, "arp": 0.18, "hat": 0.15,
		"drive": 1.15, "pad": 0.06, "arp_div": 0.25,
		"snare": 0.6, "sidechain": 0.82, # hard pump + sharp backbeat for aggression
	})

## ARCHON finale theme: slow, crushing and dread-laden — sub-bass roots, a
## pounding kick, a big dark pad and a sparse, cold minor arp. The sound of one
## mind running everything.
func _music_archon() -> AudioStream:
	var roots := [36.71, 36.71, 43.65, 49.0, 36.71, 36.71, 41.2, 38.89,
		32.7, 32.7, 38.89, 43.65, 49.0, 43.65, 41.2, 36.71]
	var arp := [146.83, 220.0, 293.66, 220.0, 174.61, 233.08, 293.66, 233.08]
	return _music_track(MUSIC_BPM["music_archon"], roots, arp, {
		"kick": 0.9, "bass": 0.3, "arp": 0.15, "hat": 0.13,
		"drive": 1.2, "pad": 0.13, "arp_div": 0.25,
		"snare": 0.42, "sidechain": 0.85, "sub": 0.7, # slow, crushing, deep-pumping
	})

## Airy, brighter Gemini theme: relaxed tempo, square bass, lush pad, melodic arp.
func _music_gemini() -> AudioStream:
	var roots := [65.41, 65.41, 82.41, 98.0, 73.42, 73.42, 87.31, 98.0,
		65.41, 65.41, 82.41, 110.0, 98.0, 87.31, 82.41, 73.42]
	var arp := [261.63, 329.63, 392.0, 493.88, 392.0, 329.63, 440.0, 329.63]
	return _music_track(MUSIC_BPM["music_gemini"], roots, arp, {
		"kick": 0.68, "bass": 0.16, "arp": 0.22, "hat": 0.12,
		"drive": 0.8, "pad": 0.1, "saw_bass": false,
		"snare": 0.38, "sidechain": 0.5, # light, airy groove — gentle pump
	})

## Vulcan Forge theme: fast, hot and pounding — a hard-pumping foundry drive for
## the molten-sea catwalks. Dark minor key, sixteenth arp, heavy sub.
func _music_lava() -> AudioStream:
	var roots := [55.0, 55.0, 58.27, 49.0, 55.0, 55.0, 65.41, 61.74,
		49.0, 49.0, 55.0, 58.27, 65.41, 61.74, 55.0, 49.0]
	var arp := [110.0, 164.81, 220.0, 164.81, 130.81, 196.0, 261.63, 196.0]
	return _music_track(MUSIC_BPM["music_lava"], roots, arp, {
		"kick": 0.86, "bass": 0.26, "arp": 0.16, "hat": 0.14,
		"drive": 1.18, "pad": 0.08, "arp_div": 0.25,
		"snare": 0.55, "sidechain": 0.84, "sub": 0.7,
	})

## Tidecore Basin theme: slow, deep and flowing — a lush, brooding pad over a soft
## square bass for the flooded-reactor gantries. Gentle pump, airy.
func _music_water() -> AudioStream:
	var roots := [49.0, 49.0, 55.0, 65.41, 49.0, 49.0, 58.27, 55.0,
		43.65, 43.65, 49.0, 55.0, 58.27, 55.0, 49.0, 43.65]
	var arp := [196.0, 233.08, 293.66, 233.08, 174.61, 220.0, 293.66, 220.0]
	return _music_track(MUSIC_BPM["music_water"], roots, arp, {
		"kick": 0.7, "bass": 0.16, "arp": 0.18, "hat": 0.1,
		"drive": 0.82, "pad": 0.14, "saw_bass": false,
		"snare": 0.34, "sidechain": 0.55, "sub": 0.6,
	})

## Brooding dusk-suburb theme: slow, sparse, heavy on the pad, light percussion.
func _music_suburb() -> AudioStream:
	var roots := [49.0, 49.0, 55.0, 65.41, 49.0, 49.0, 58.27, 55.0,
		43.65, 43.65, 49.0, 55.0, 58.27, 55.0, 49.0, 43.65]
	var arp := [196.0, 233.08, 293.66, 233.08, 174.61, 220.0, 293.66, 220.0]
	return _music_track(MUSIC_BPM["music_suburb"], roots, arp, {
		"kick": 0.78, "bass": 0.18, "arp": 0.14, "hat": 0.08,
		"drive": 0.85, "pad": 0.11,
		"snare": 0.3, "sidechain": 0.62, # sparse backbeat, brooding pump
	})

func _victory_sting(duration: float) -> AudioStreamWAV:
	# A short triumphant fanfare: a rising major triad (C-E-G-C) whose notes
	# enter in quick succession and ring out together. Played on level clear.
	var n := int(duration * SR)
	var bytes := _silence(n)
	var notes := [523.25, 659.25, 783.99, 1046.5] # C5 E5 G5 C6
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in notes.size():
			var onset := float(k) * 0.08
			if t >= onset:
				var lt := t - onset
				var ph := TAU * float(notes[k]) * lt
				var env := exp(-lt * 2.0) * (1.0 - exp(-lt * 60.0))
				var saw := fposmod(ph, TAU) / TAU * 2.0 - 1.0
				s += (saw * 0.5 + sin(ph) * 0.5) * env * 0.22
		var spark := sin(TAU * 1568.0 * t) * exp(-t * 3.0) * 0.05
		_write(bytes, i, tanh((s + spark) * 1.1))
	return _to_stream(bytes)

## Rising chiptune arpeggio for crossing a kill-streak milestone — three quick
## notes climbing (E5 → B5 → E6) with a square-wave bite and a spark on top.
func _combo_up(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var notes := [659.25, 987.77, 1318.5]
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in notes.size():
			var onset := float(k) * 0.06
			if t >= onset:
				var lt := t - onset
				var ph := TAU * float(notes[k]) * lt
				var env := exp(-lt * 7.0) * (1.0 - exp(-lt * 80.0))
				var sq := 1.0 if sin(ph) >= 0.0 else -1.0
				s += (sq * 0.32 + sin(ph) * 0.5) * env * 0.3
		var spark := sin(TAU * 2637.0 * t) * exp(-t * 5.0) * 0.06
		_write(bytes, i, tanh((s + spark) * 1.1))
	return _to_stream(bytes)

## Glitchy digital comms sting for the rogue-AI overlord taunts: a stuttered,
## bit-crushed square tone that slides down, smeared with a little static — the
## sound of something inhuman keying the channel.
func _glitch_comms(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var env := (1.0 - exp(-t * 80.0)) * exp(-t * 6.0)
		# Choppy gate: ~50 stutter slices/sec, every third muted.
		var step := int(t * 50.0)
		var gate := 0.0 if step % 3 == 0 else 1.0
		# Descending square, then quantized hard (bit-crush bite).
		var hz := 880.0 - 560.0 * (t / duration)
		var sq: float = sign_wave(TAU * hz * t)
		var crushed: float = round(sq * 3.0) / 3.0
		var noise := (rng.randf() * 2.0 - 1.0) * 0.12
		_write(bytes, i, tanh((crushed * 0.32 + noise) * gate * env * 1.3))
	return _to_stream(bytes)

## Wet alien acid-spit: a gurgly FM tone sliding downward under a splattery noise
## transient — an organic "ptew" that reads apart from the metal weapons.
func _acid_spit(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 9.0) * (1.0 - exp(-t * 70.0))
		var hz: float = 520.0 - 300.0 * (t / duration)
		var fm: float = sin(TAU * hz * t + sin(TAU * 48.0 * t) * 2.2) # gurgle
		var splat: float = (rng.randf() * 2.0 - 1.0) * 0.45 * exp(-t * 22.0)
		_write(bytes, i, tanh((fm * 0.5 + splat) * env * 1.25))
	return _to_stream(bytes)

## Crisp headshot ding: a high, detuned bell ping with a fast click transient.
func _headshot_ding(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 24.0)
		var s := sin(TAU * 2100.0 * t) * 0.5 + sin(TAU * 3150.0 * t) * 0.3
		s += (rng.randf() * 2.0 - 1.0) * exp(-t * 120.0) * 0.4
		_write(bytes, i, tanh(s * env * 1.2))
	return _to_stream(bytes)

func _chime(duration: float, hz_lo: float, hz_hi: float) -> AudioStreamWAV:
	# Rising two-tone pickup chime (low note hands off to a higher one).
	var n := int(duration * SR)
	var bytes := _silence(n)
	var pa := 0.0
	var pb := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		pa += TAU * hz_lo / SR
		pb += TAU * hz_hi / SR
		var env_lo := exp(-t * 9.0) * clampf(1.0 - u * 1.6, 0.0, 1.0)
		var env_hi := exp(-maxf(0.0, t - 0.1) * 7.0) * clampf((u - 0.25) * 2.0, 0.0, 1.0)
		var s := sin(pa) * 0.4 * env_lo + sin(pb) * 0.45 * env_hi
		_write(bytes, i, tanh(s))
	return _to_stream(bytes)

func _pickup_clink(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	# Bright metallic double-clink for ammo.
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / SR
		var c1 := exp(-pow((t - 0.02) * 40.0, 2.0))
		var c2 := exp(-pow((t - 0.11) * 38.0, 2.0))
		phase += TAU * 2200.0 / SR
		var ring := sin(phase) * 0.3
		var s := (rng.randf() * 2.0 - 1.0) * (c1 * 0.7 + c2 * 0.6) + ring * (c1 + c2)
		_write(bytes, i, tanh(s))
	return _to_stream(bytes)

## Hit-confirm tick: a tiny dry snap for a landed round. Deliberately neutral,
## quiet and SHORT — under full-auto it has to read as a texture confirming
## contact, not a melody fighting the gunfire.
func _hit_tick(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 160.0)
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.6)
		var s := lp * env + sin(TAU * 2600.0 * t) * env * 0.35
		_write(bytes, i, tanh(s * 1.1) * 0.8)
	return _to_stream(bytes)

## Counter hit: a rising two-step electric chirp over a bright crack, so the
## right gun for this robot sounds like it is tearing something open.
func _hit_weak(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var f := 1900.0 if t < 0.05 else 2850.0
		ph += TAU * f / SR
		var env := exp(-fmod(t, 0.05) * 60.0) * exp(-t * 9.0)
		var crack := (rng.randf() * 2.0 - 1.0) * exp(-t * 140.0) * 0.6
		var s := signf(sin(ph)) * 0.3 * env + sin(ph * 1.5) * 0.25 * env + crack
		_write(bytes, i, tanh(s * 1.4) * 0.7)
	return _to_stream(bytes)

## Resisted hit: a dull low "tunk" with a short ricochet whine falling off it,
## plating shrugging the round off. Deliberately duller than impact_metal.
func _hit_resist(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var body := sin(TAU * 210.0 * t) * exp(-t * 34.0)
		ph += TAU * lerpf(3400.0, 1500.0, t / duration) / SR
		var whine := sin(ph) * exp(-t * 26.0) * 0.18
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.25)
		var thud := lp * exp(-t * 90.0) * 0.5
		_write(bytes, i, tanh((body + whine + thud) * 1.3) * 0.75)
	return _to_stream(bytes)

## Kill-confirm thock: a heavier low knock through the same crosshair channel
## as hit_tick, so a kill lands with unmistakably more weight than a graze.
func _kill_thock(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var body := sin(TAU * 150.0 * t) * exp(-t * 30.0)
		var knock := sin(TAU * 820.0 * t) * exp(-t * 55.0) * 0.5
		var snap := (rng.randf() * 2.0 - 1.0) * exp(-t * 200.0) * 0.5
		_write(bytes, i, tanh((body + knock + snap) * 1.5) * 0.9)
	return _to_stream(bytes)

## A spent casing striking the floor: one tiny bright ping with a fast noise
## transient. The caller randomises pitch so a burst scatters into a tinkle.
func _school_bell(duration: float) -> AudioStreamWAV:
	# A clapper between two gongs, 21 strokes a second, and the gongs ringing on after it.
	var n := int(duration * SR)
	var bytes := _silence(n)
	var stop := duration * 0.62
	for i in n:
		var t := float(i) / SR
		var last := minf(t, stop)
		var since := t - floorf(last * 21.0) / 21.0
		var gong := int(floorf(last * 21.0)) % 2
		var f := 1870.0 if gong == 0 else 2210.0
		var ring := sin(TAU * f * t) + 0.55 * sin(TAU * f * 2.74 * t) + 0.3 * sin(TAU * f * 4.1 * t)
		var env := 0.45 * exp(-since * 9.0) + 0.55 * exp(-since * 60.0)
		_write(bytes, i, tanh(ring * env * 0.9) * 0.5 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## The lever of a chess clock: wood on brass, and the case it sits in.
func _chess_tock(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := (sin(TAU * 640.0 * t) + 0.6 * sin(TAU * 1510.0 * t)) * exp(-t * 55.0)
		s += sin(TAU * 214.0 * t) * exp(-t * 26.0) * 0.7 + rng.randf_range(-1.0, 1.0) * exp(-t * 260.0) * 0.8
		_write(bytes, i, tanh(s * 1.2) * 0.6 * minf(1.0, (duration - t) * 40.0))
	return _to_stream(bytes)

## Four tons of stone pushed over a stone floor.
func _chess_slide(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		var u := t / duration
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.16
		var s := low * 2.6 * (0.6 + 0.4 * sin(TAU * 57.0 * t)) + sin(TAU * 44.0 * t) * 0.35
		_write(bytes, i, tanh(s) * 0.6 * smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.75, 1.0, u)))
	return _to_stream(bytes, false, SR_LOW)

## And set down.
func _chess_land(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR_LOW
		var s := sin(TAU * (52.0 * t + 1.6 * (1.0 - exp(-t * 26.0)))) * exp(-t * 7.0)
		s += (sin(TAU * 388.0 * t) + 0.5 * sin(TAU * 910.0 * t)) * exp(-t * 34.0) * 0.55 + rng.randf_range(-1.0, 1.0) * exp(-t * 90.0) * 0.6
		_write(bytes, i, tanh(s * 1.5) * 0.7 * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes, false, SR_LOW)

## A piece comes apart: the crack, then splinters over the squares.
func _chess_take(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var tick := 0.0
	var pitch := 2400.0
	for i in n:
		var t := float(i) / SR
		if rng.randf() < 130.0 * exp(-t * 3.4) / SR:
			tick = rng.randf_range(0.3, 1.0)
			pitch = rng.randf_range(1300.0, 4300.0)
		tick *= exp(-1.0 / (SR * 0.007))
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 24.0) + sin(TAU * 71.0 * t) * exp(-t * 9.0) * 0.9
		s += sin(TAU * pitch * t) * tick * 0.5
		_write(bytes, i, tanh(s * 1.3) * 0.65 * minf(1.0, (duration - t) * 6.0))
	return _to_stream(bytes)

## Wire bent three times: a creak that rises, and a tick at the end of each.
func _clip_bend(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var k := fmod(t, duration / 3.0)
		var f := 900.0 + 1500.0 * k / (duration / 3.0)
		var s := sin(TAU * f * k) * 0.35 * sin(PI * k / (duration / 3.0)) + sin(TAU * 4100.0 * k) * exp(-k * 160.0)
		_write(bytes, i, tanh(s) * 0.5 * minf(1.0, (duration - t) * 30.0))
	return _to_stream(bytes)

## Breath through a mouth that is nearly closed, as a word begins (Basilisk).
func _basilisk_hiss(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var hp := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var white := rng.randf() * 2.0 - 1.0
		lp += (white - lp) * (0.62 - 0.3 * u)
		hp += (lp - hp) * 0.14
		band = (lp - hp) * (0.75 + 0.25 * sin(TAU * (23.0 - 9.0 * u) * t))
		var env := pow(sin(PI * pow(u, 0.6)), 1.4)
		_write(bytes, i, tanh((band * 1.5 + 0.12 * sin(TAU * 58.0 * t)) * env) * 0.6)
	return _to_stream(bytes)

## A bell in a corridor: five partials that are not in tune, and the first one twice.
func _cell_bell(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: float in [0.0, 0.13]:
			if t >= k:
				var u := t - k
				s += (sin(TAU * 620.0 * u) * exp(-u * 4.5) + 0.6 * sin(TAU * 1488.0 * u) * exp(-u * 8.0)
						+ 0.4 * sin(TAU * 2356.0 * u) * exp(-u * 13.0) + 0.3 * sin(TAU * 311.0 * u) * exp(-u * 3.4)) * minf(1.0, u * 900.0)
		_write(bytes, i, tanh(s * 0.7) * 0.5)
	return _to_stream(bytes)

## A shot against the bars.
func _cell_told(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := sin(TAU * 1720.0 * t) * exp(-t * 26.0) + 0.7 * sin(TAU * 2890.0 * t) * exp(-t * 40.0) + (rng.randf() - 0.5) * exp(-t * 160.0)
		_write(bytes, i, tanh(s) * 0.45)
	return _to_stream(bytes)

## One of them talks: a crack and a falling tone.
func _cell_talks(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * (1500.0 * exp(-t * 11.0) + 160.0) / SR
		var s := sin(ph) * exp(-t * 9.0) + (rng.randf() * 2.0 - 1.0) * exp(-t * 48.0) * 0.9
		_write(bytes, i, tanh(s * 1.4) * 0.55)
	return _to_stream(bytes)

## Everything it has read, all at once: a choir that slides apart, over a growl.
func _shog_unmask(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := [0.0, 0.0, 0.0, 0.0, 0.0]
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var k := t / duration
		var s := 0.0
		for v in 5:
			var f: float = [196.0, 207.0, 293.0, 311.0, 587.0][v] * (1.0 + (float(v) - 2.0) * 0.22 * k * k) * (1.0 + 0.02 * sin(TAU * (5.0 + v) * t))
			ph[v] = fmod(ph[v] + f / SR, 1.0)
			s += (ph[v] * 2.0 - 1.0) * 0.2
		lp += (s - lp) * (0.12 + 0.3 * k)
		var growl := sin(TAU * 47.0 * t) * (0.6 + 0.4 * sin(TAU * 23.0 * t))
		var env := minf(1.0, t * 14.0) * pow(1.0 - k, 0.8)
		_write(bytes, i, tanh((lp * 1.5 + growl * 0.6 + (rng.randf() - 0.5) * 0.5 * exp(-t * 18.0)) * 1.4) * env * 0.6)
	return _to_stream(bytes)

## A cable that comes down flat on a floor.
func _shog_lash(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * 0.2
		var crack := (w - lp) * exp(-t * 55.0)
		var thump := sin(TAU * (92.0 - 80.0 * t) * t) * exp(-t * 11.0)
		var buzz := signf(sin(TAU * 61.0 * t)) * 0.25 * exp(-t * 14.0)
		_write(bytes, i, tanh(crack * 1.5 + thump * 1.3 + buzz + lp * exp(-t * 16.0)) * 0.62)
	return _to_stream(bytes)

## Good. Good. Very good: three friendly notes, and each is a little flat.
func _shog_train(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 4:
			var at := t - k * duration * 0.22
			if at > 0.0:
				var f: float = [523.25, 659.25, 783.99, 1046.5][k] * (1.0 - 0.012 * k)
				s += (sin(TAU * f * at) + 0.35 * sin(TAU * f * 2.01 * at)) * exp(-at * 4.2) * minf(1.0, at * 200.0)
		_write(bytes, i, tanh(s * 0.8) * 0.4 * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## An order through a horn: three syllables of a voice without words, all of it through the nose.
func _law_order(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var k := int(t / duration * 3.0)
		var u := fmod(t, duration / 3.0)
		ph += TAU * ([172.0, 205.0, 148.0][mini(k, 2)] * (1.0 - 0.12 * u)) / SR
		var env := minf(1.0, u * 70.0) * clampf((duration / 3.0 - u) * 24.0, 0.0, 1.0)
		var s := 0.0
		for h in range(1, 12): # a mouth: two formants over a buzz, another vowel each time
			var f := h * 172.0
			var a := exp(-pow((f - [720.0, 480.0, 610.0][mini(k, 2)]) / 210.0, 2.0)) + 0.7 * exp(-pow((f - [1240.0, 1750.0, 980.0][mini(k, 2)]) / 260.0, 2.0))
			s += sin(ph * h) * a
		_write(bytes, i, tanh(s * 1.5) * env * 0.5)
	return _to_stream(bytes)

## The First Law: a fifth, then the octave, bright and in no hurry to go.
func _law_first(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for note: Vector2 in [Vector2(0.0, 392.0), Vector2(0.09, 587.3), Vector2(0.18, 784.0)]:
			var u := t - note.x
			if u >= 0.0:
				s += (sin(TAU * note.y * u) + 0.35 * sin(TAU * note.y * 2.0 * u) * exp(-u * 5.0) + 0.2 * sin(TAU * note.y * 3.01 * u) * exp(-u * 9.0)) * exp(-u * 3.2) * minf(1.0, u * 300.0)
		_write(bytes, i, tanh(s * 0.6) * 0.5)
	return _to_stream(bytes)

## A hit that met somebody else: a plate, struck once.
func _law_shield(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := sin(TAU * 523.0 * t) * exp(-t * 15.0) + 0.6 * sin(TAU * 1391.0 * t) * exp(-t * 24.0) \
				+ 0.5 * sin(TAU * 118.0 * t) * exp(-t * 20.0) + (rng.randf() - 0.5) * 1.4 * exp(-t * 120.0)
		_write(bytes, i, tanh(s) * 0.5)
	return _to_stream(bytes)

## What the pool does to a boot.
func _law_burn(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * 0.35
		var env := minf(1.0, t * 60.0) * exp(-t * 9.0)
		_write(bytes, i, tanh((w - lp) * 1.3 + (1.0 if rng.randf() < 0.004 else 0.0) * w * 3.0) * env * 0.42)
	return _to_stream(bytes)

## A bubble that comes up through something thick.
func _law_bubble(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * (95.0 + 420.0 * pow(t / duration, 2.2)) / SR
		_write(bytes, i, sin(ph) * sin(PI * minf(1.0, t / duration)) * exp(-t * 4.0) * 0.6)
	return _to_stream(bytes)

## A bolt, and a heavy door that runs along its rail.
func _cell_open(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var s := (sin(TAU * 190.0 * t) + 0.5 * sin(TAU * 747.0 * t)) * exp(-t * 28.0)
		lp += ((rng.randf() * 2.0 - 1.0) - lp) * 0.12
		if t > 0.12 and t < duration - 0.12:
			s += lp * (1.1 + 0.4 * sin(TAU * 17.0 * t))
		var u := t - (duration - 0.12)
		if u > 0.0:
			s += (sin(TAU * 92.0 * u) + 0.4 * (rng.randf() - 0.5)) * exp(-u * 34.0) * 1.3
		_write(bytes, i, tanh(s) * 0.55)
	return _to_stream(bytes)

## Two relays pull in: something is about to be switched.
func _dropout_next(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: float in [0.0, 0.11]:
			if t >= k:
				var u := t - k
				s += (sin(TAU * 1900.0 * u) * exp(-u * 190.0) + 0.7 * sin(TAU * 420.0 * u) * exp(-u * 60.0))
		_write(bytes, i, tanh(s) * 0.5)
	return _to_stream(bytes)

## A row of relays, and a chord that half of its notes fall out of.
func _dropout_mask(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for k in 7:
		var at := int((0.012 + 0.034 * k + rng.randf() * 0.012) * SR)
		var f := 900.0 + rng.randf() * 1100.0
		for i in int(0.05 * SR):
			if at + i < n:
				var u := float(i) / SR
				mix[at + i] += (sin(TAU * f * u) * 0.6 + (rng.randf() - 0.5) * 0.8) * exp(-u * 130.0)
	var notes: Array[float] = [110.0, 164.8, 220.0, 277.2, 329.6, 440.0]
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in notes.size():
			var stays := 1.0 if k % 2 == 0 else exp(-maxf(0.0, t - 0.09) * 26.0)
			s += sin(TAU * notes[k] * t) * stays / (1.0 + k * 0.35)
		_write(bytes, i, tanh(mix[i] * 0.8 + s * 0.34 * minf(1.0, t * 60.0) * pow(1.0 - t / duration, 1.6)) * 0.6)
	return _to_stream(bytes)

## Dry clicks, closer and closer together: about to strike.
func _basilisk_rattle(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var t0 := 0.0
	while t0 < duration - 0.03:
		var u := t0 / duration
		var at := int(t0 * SR)
		var f := lerpf(1500.0, 2700.0, u)
		for i in int(0.022 * SR):
			if at + i < n:
				mix[at + i] += (sin(TAU * f * i / SR) * 0.6 + (rng.randf() - 0.5) * 0.9) * exp(-i / (SR * 0.0045)) * lerpf(0.45, 1.0, u)
		t0 += lerpf(0.062, 0.02, u)
	for i in n:
		_write(bytes, i, tanh(mix[i] * 1.3) * 0.62)
	return _to_stream(bytes)

## A jaw that shuts.
func _basilisk_bite(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var snap := (rng.randf() * 2.0 - 1.0) * exp(-t * 60.0) + sin(TAU * 1900.0 * t) * exp(-t * 90.0) * 0.7
		var thud := sin(TAU * (96.0 - 70.0 * t) * t) * exp(-t * 11.0)
		_write(bytes, i, tanh(snap * 0.9 + thud * 1.1) * 0.68)
	return _to_stream(bytes)

## A drawer of paperclips on a stone floor.
func _clip_burst(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for k in 70:
		var at := int(pow(rng.randf(), 1.8) * (duration - 0.12) * SR)
		var f := rng.randf_range(2600.0, 7200.0)
		var a := rng.randf_range(0.12, 0.4)
		for i in int(0.09 * SR):
			if at + i < n:
				mix[at + i] += sin(TAU * f * i / SR) * exp(-i / (SR * 0.014)) * a
	for i in n:
		_write(bytes, i, tanh(mix[i]) * 0.6)
	return _to_stream(bytes)

## Slate on a board of hollow wood: the clack, and the board under it.
func _go_stone(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := (sin(TAU * 1180.0 * t) + 0.7 * sin(TAU * 2630.0 * t)) * exp(-t * 70.0)
		s += (sin(TAU * 146.0 * t) + 0.5 * sin(TAU * 221.0 * t)) * exp(-t * 13.0) * 0.9 + rng.randf_range(-1.0, 1.0) * exp(-t * 320.0)
		_write(bytes, i, tanh(s * 1.2) * 0.65 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## A chord that opens: one voice after the other.
func _pad_swell(duration: float, notes: Array) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in notes.size():
			var t0: float = k * 0.11
			if t > t0:
				s += (sin(TAU * notes[k] * t) + 0.35 * sin(TAU * notes[k] * 2.003 * t)) * (1.0 - exp(-(t - t0) * 9.0)) * exp(-(t - t0) * 2.1)
		_write(bytes, i, tanh(s * 0.42) * 0.6 * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## One square wave and nothing else, from a pitch to a pitch in steps of a semitone: what a
## machine of 1976 had (Breakout).
func _pong(duration: float, from: float, to: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var steps := 12.0 * log(to / from) / log(2.0)
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		phase += from * pow(2.0, floorf(u * steps) / 12.0) / SR
		var s := 1.0 if fmod(phase, 1.0) < 0.5 else -1.0
		_write(bytes, i, s * 0.34 * (1.0 - u * 0.5) * minf(1.0, t * 900.0) * minf(1.0, (duration - t) * 160.0))
	return _to_stream(bytes)

func _ice_creak(duration: float) -> AudioStreamWAV:
	# Water going solid: ticks that crowd together as it closes, over a groan going up.
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var tick := 0.0
	var pitch := 3000.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		if rng.randf() < lerpf(20.0, 170.0, u * u) / SR:
			tick = 1.0
			pitch = rng.randf_range(2200.0, 5200.0)
		tick *= exp(-1.0 / (SR * 0.004))
		var groan := sin(TAU * (90.0 * t + 70.0 * t * t)) * sin(TAU * 31.0 * t)
		_write(bytes, i, (tick * sin(TAU * pitch * t) * 0.55 + groan * 0.22 * (1.0 - u)) * minf(1.0, (duration - t) * 14.0))
	return _to_stream(bytes)

## A stone lid the size of a moon going up: rock dragging, and under it a chord of
## glass voices that slides into tune as it opens.
func _eye_open(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	var ph := [0.0, 0.0, 0.0, 0.0]
	for i in n:
		var t := float(i) / SR_LOW
		var u := t / duration
		low += ((rng.randf() * 2.0 - 1.0) - low) * 0.04
		var drag := low * (0.5 + 0.5 * sin(TAU * 7.0 * t + 3.0 * sin(TAU * 1.3 * t))) * 3.2 * (1.0 - u * 0.6)
		var choir := 0.0
		for k in 4:
			var f: float = float([146.8, 220.0, 311.1, 440.0][k]) * lerpf(float([0.8, 1.13, 0.9, 1.08][k]), 1.0, smoothstep(0.0, 0.85, u))
			ph[k] += TAU * f / SR_LOW
			choir += sin(ph[k] + 0.4 * sin(ph[k] * 2.0)) * 0.2
		_write(bytes, i, tanh(drag * 0.5 + choir * u * u * 1.3) * 0.75 * minf(1.0, t * 6.0) * minf(1.0, (duration - t) * 9.0))
	return _to_stream(bytes, false, SR_LOW)

## It looks: the same chord held, beating. A loop, so every voice has whole periods in it.
func _eye_look(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for f: float in [147.0, 147.5, 220.0, 311.0, 440.0, 441.0]:
			s += sin(TAU * f * t) * 0.15
		_write(bytes, i, s * (0.72 + 0.28 * sin(TAU * 4.0 * t)) * 0.7)
	return _to_stream(bytes, true)

## The lid comes down.
func _eye_shut(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		low += ((rng.randf() * 2.0 - 1.0) - low) * 0.05
		var thud := sin(TAU * (58.0 * t - 14.0 * t * t)) * exp(-maxf(0.0, t - 0.22) * 7.0) * smoothstep(0.16, 0.24, t)
		_write(bytes, i, tanh(low * 2.2 * exp(-t * 5.0) + thud * 1.2) * 0.75 * minf(1.0, (duration - t) * 10.0))
	return _to_stream(bytes)

## A beam comes down on somebody: a crack, and what it hit frying.
func _eye_burn(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var hiss := 0.0
	for i in n:
		var t := float(i) / SR
		var white := rng.randf() * 2.0 - 1.0
		hiss += (white - hiss) * 0.4
		var crack := white * exp(-t * 60.0)
		var fall := sin(TAU * (1900.0 * t * exp(-t * 3.0))) * exp(-t * 7.0)
		var fry := (white - hiss) * exp(-t * 4.5) * (0.5 + 0.5 * signf(sin(TAU * 47.0 * t)))
		_write(bytes, i, tanh(crack * 1.4 + fall * 0.8 + fry * 0.5) * 0.7 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## A stadium's three notes up: the screen has a question.
func _vote_open(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var k := mini(int(t / 0.17), 2)
		var f: float = [392.0, 523.25, 783.99][k]
		var u := t - k * 0.17
		var reed := 0.0
		for h in 6:
			reed += sin(TAU * f * (h + 1) * t) / float(h + 1)
		_write(bytes, i, tanh(reed * 0.8) * 0.4 * minf(1.0, u * 90.0) * exp(-u * (9.0 if k < 2 else 3.6)) * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## One vote counted.
func _vote_cast(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var f := 1240.0 if t < 0.03 else 1660.0
		_write(bytes, i, (sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.0 * t)) * 0.42 * minf(1.0, t * 900.0) * exp(-t * 34.0))
	return _to_stream(bytes)

## Forty robots in a stand: square voices, each a little off the next, all going up when
## it is their rule and all down when it is not, over the hiss of the hall.
func _robot_crowd(duration: float, cheer: bool) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for v in 26:
		var hz := rng.randf_range(150.0, 520.0) / SR_LOW
		var from := int(rng.randf_range(0.0, 0.5) * SR_LOW)
		var shake := rng.randf_range(3.0, 8.5) * TAU
		var turn := rng.randf() * TAU
		var ph := 0.0
		var step := 0.0
		var loud := 0.0
		for i in range(from, n):
			if (i - from) % 64 == 0: # a voice slides slower than that
				var own := float(i - from) / SR_LOW
				var bend := (1.0 + 0.55 * (1.0 - exp(-own * 3.0))) if cheer else (1.15 - 0.45 * minf(1.0, own * 0.9))
				step = hz * bend * (1.0 + 0.035 * sin(shake * float(i) / SR_LOW + turn))
				loud = minf(1.0, own * 9.0) / 9.0
			ph += step
			if ph >= 1.0:
				ph -= 1.0
			buf[i] += loud if ph < 0.38 else -0.61 * loud
	var bytes := _silence(n)
	var low := 0.0
	var hiss := 0.0
	# One pole at half the rate: the share that gives the same corner.
	var follow := 0.54 if cheer else 0.3
	for i in n:
		var u := float(i) / n
		low += (buf[i] - low) * follow
		var white := rng.randf() * 2.0 - 1.0
		hiss += (white - hiss) * 0.58
		var env := minf(1.0, u * 9.0) * pow(1.0 - u, 1.1)
		_write(bytes, i, tanh(low * 0.9 + (white - hiss) * (0.42 if cheer else 0.17)) * 0.62 * env)
	return _to_stream(bytes, false, SR_LOW)

## A boot sole on something it should not be on.
func _lava_burn(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var slow := 0.0
	for i in n:
		var t := float(i) / SR
		var white := rng.randf() * 2.0 - 1.0
		slow += (white - slow) * 0.5
		var spit := 1.0 if rng.randf() > 0.996 else 0.0
		_write(bytes, i, ((white - slow) * 0.55 * exp(-t * 9.0) + spit * 0.5 * exp(-t * 5.0)) * minf(1.0, t * 300.0))
	return _to_stream(bytes)

## An old exchange looking for a line: relays clattering faster and faster, then two
## notes when it has one.
func _router_switch(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var next := 0.0
	var since := 9.0
	var pitch := 900.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		if u < 0.72 and t >= next:
			next = t + lerpf(0.09, 0.028, u / 0.72)
			since = 0.0
			pitch = 700.0 + 900.0 * rng.randf()
		var click := sin(TAU * pitch * since) * exp(-since * 160.0) + (rng.randf() * 2.0 - 1.0) * exp(-since * 420.0)
		since += 1.0 / SR
		var at := t - duration * 0.74
		var found := 0.0
		if at > 0.0:
			found = sin(TAU * (587.3 if at < 0.09 else 880.0) * t) * exp(-fmod(at, 0.09 if at < 0.09 else 1.0) * 14.0)
		_write(bytes, i, tanh(click * 0.9 + found * 0.8) * 0.6 * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## A slab of stone turned over: a short grind that ends in a knock.
func _stone_turn(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		low += ((rng.randf() * 2.0 - 1.0) - low) * 0.12
		var grind := low * 2.4 * (0.55 + 0.45 * sin(TAU * 38.0 * t)) * smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.55, 0.62, u))
		var at := t - duration * 0.6
		var knock := 0.0
		if at > 0.0:
			knock = (sin(TAU * 170.0 * at) + 0.6 * sin(TAU * 410.0 * at)) * exp(-at * 42.0)
		_write(bytes, i, tanh(grind + knock) * 0.6)
	return _to_stream(bytes)

## Lift doors: a motor, two leaves on their rail, and the clap where they meet.
func _lift_door(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		low += ((rng.randf() * 2.0 - 1.0) - low) * 0.2
		var run := smoothstep(0.0, 0.1, u) * (1.0 - smoothstep(0.58, 0.66, u))
		var s := (low * 0.7 + sin(TAU * (84.0 + 22.0 * u) * t) * 0.22) * run
		var at := t - duration * 0.63
		if at > 0.0:
			s += (sin(TAU * 118.0 * at) + 0.5 * sin(TAU * 317.0 * at) + low) * exp(-at * 22.0) * 0.8
		_write(bytes, i, tanh(s) * 0.6)
	return _to_stream(bytes)

## The cab under way: the hum of the winch through the floor, and the joints of the rail.
func _lift_ride(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		low += ((rng.randf() * 2.0 - 1.0) - low) * 0.05
		var gain := smoothstep(0.0, 0.16, u) * (1.0 - smoothstep(0.8, 1.0, u))
		var hum := sin(TAU * 47.0 * t) * 0.5 + sin(TAU * 94.0 * t) * 0.24 + sin(TAU * 141.5 * t) * 0.1 + low * 1.3
		var beat := fmod(t, 0.41)
		_write(bytes, i, tanh(hum * gain + sin(TAU * 73.0 * beat) * exp(-beat * 40.0) * 0.5 * gain) * 0.55)
	return _to_stream(bytes)

## The bell of a lift that has arrived: two notes going down.
func _lift_ding(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 2:
			var at := t - k * 0.24
			if at > 0.0:
				var f: float = [880.0, 698.46][k]
				s += (sin(TAU * f * at) + 0.35 * sin(TAU * f * 2.76 * at) * exp(-at * 9.0)) * exp(-at * 3.6)
		_write(bytes, i, tanh(s * 0.7) * 0.42 * minf(1.0, (duration - t) * 10.0))
	return _to_stream(bytes)

## A rolled newspaper lands on wood.
func _paper_slap(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var w := rng.randf_range(-1.0, 1.0)
		low += (w - low) * 0.25
		var s := low * exp(-t * 55.0) * 1.3 + w * 0.25 * exp(-t * 140.0)
		s += sin(TAU * 140.0 * t) * 0.5 * exp(-t * 38.0)
		s += w * 0.08 * exp(-t * 14.0) * (0.5 + 0.5 * sin(TAU * 31.0 * t)) # it settles
		_write(bytes, i, s * (1.0 - smoothstep(0.8, 1.0, t / duration)))
	return _to_stream(bytes)

## A bundle taken out of the box: paper on paper, twice.
func _paper_take(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var w := rng.randf_range(-1.0, 1.0)
		low += (w - low) * 0.5
		var rub := exp(-pow((t - 0.09) / 0.05, 2.0)) + 0.8 * exp(-pow((t - 0.27) / 0.07, 2.0))
		_write(bytes, i, (w - low) * rub * 0.5 * (1.0 - smoothstep(0.85, 1.0, t / duration)))
	return _to_stream(bytes)

## The doorbell. Ding-dong, a third down as they all do, when the house is yours; when it has
## told on you the second bell is the wrong note, and slightly out of tune.
func _home_bell(duration: float, yours: bool) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var notes := [659.3, 523.3] if yours else [622.3, 440.0 * 0.985]
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 2:
			var at := t - k * 0.42
			if at < 0.0:
				continue
			var f: float = notes[k]
			s += (sin(TAU * f * at) + 0.4 * sin(TAU * f * 2.76 * at) * exp(-at * 6.0) + 0.2 * sin(TAU * f * 5.4 * at) * exp(-at * 14.0)) * exp(-at * 3.2) * 0.36
		_write(bytes, i, s * (1.0 - smoothstep(0.8, 1.0, t / duration)))
	return _to_stream(bytes)

## The heads come up and the pipes fill.
func _home_hiss(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var w := rng.randf_range(-1.0, 1.0)
		low += (w - low) * lerpf(0.05, 0.6, u)
		var s := low * 0.5 * smoothstep(0.0, 0.9, u)
		s += sin(TAU * 900.0 * t) * 0.3 * exp(-t * 90.0) # click
		_write(bytes, i, s * (1.0 - smoothstep(0.93, 1.0, u)))
	return _to_stream(bytes)

## A lawn sprinkler, tsk tsk tsk, with the mains in it.
func _home_sprinkler(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	var crack := 0.0
	for i in n:
		var t := float(i) / SR
		var w := rng.randf_range(-1.0, 1.0)
		low += (w - low) * 0.45
		var beat := fmod(t * 7.0, 1.0)
		var s := (w - low) * 0.4 * exp(-beat * 5.0) + low * 0.12
		if rng.randf() < 0.0009:
			crack = 1.0
		crack *= 0.994
		var hum := signf(sin(TAU * 100.0 * t)) * 0.12 + signf(sin(TAU * 50.0 * t)) * 0.08
		s += hum * (0.6 + 0.4 * sin(TAU * 13.0 * t)) + w * crack * 0.4
		_write(bytes, i, s * smoothstep(0.0, 0.03, t) * (1.0 - smoothstep(0.92, 1.0, t / duration)))
	return _to_stream(bytes)

## Something is being installed: two blips up.
func _home_update(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 3:
			var at := t - k * 0.13
			if at >= 0.0 and at < 0.1:
				s += signf(sin(TAU * [440.0, 554.4, 740.0][k] * at)) * 0.2 * (1.0 - at / 0.1)
		_write(bytes, i, s)
	return _to_stream(bytes)

## Every doorbell in the street, one after the other, and then all of them.
func _hoa_vote(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var bells: Array = [] # when, hz, gain
	for k in 10:
		bells.append([k * 0.17, [523.3, 587.3, 659.3, 784.0, 880.0][k % 5] * (1.0 + float(k / 5)) * rng.randf_range(0.996, 1.004), 0.2])
	for f: float in [261.6, 392.0, 523.3, 659.3, 1046.5]:
		bells.append([1.95, f, 0.26])
	for b: Array in bells:
		var from := int(float(b[0]) * SR_LOW)
		for part: Array in [[1.0, 1.0, 2.6, 2.2], [2.76, 0.3, 9.6, 0.6]]: # times hz, gain, decay, s of it to hear
			# A ringing bell as a filter that has been struck: two products a sample and no sine.
			var w: float = TAU * b[1] * part[0] / SR_LOW
			var r := exp(-float(part[2]) / SR_LOW)
			var a := 2.0 * r * cos(w)
			var c := -r * r
			var y1: float = 0.0
			var y0: float = b[2] * part[1] * r * sin(w)
			for i in range(from + 1, mini(n, from + int(float(part[3]) * SR_LOW))):
				buf[i] += y0
				var y := a * y0 + c * y1
				y1 = y0
				y0 = y
	var bytes := _silence(n)
	for i in n:
		_write(bytes, i, buf[i] * 0.8 * (1.0 - smoothstep(0.8, 1.0, float(i) / n)))
	return _to_stream(bytes, false, SR_LOW)

## A piece on the OVERSEER's table is hit: a small thing on glass, and an echo of it far off.
func _model_hit(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := sin(TAU * 2350.0 * t) * 0.35 * exp(-t * 60.0) + sin(TAU * 3910.0 * t) * 0.2 * exp(-t * 90.0)
		var at := t - 0.05
		if at > 0.0:
			s += sin(TAU * (90.0 * at + 6.0 * (1.0 - exp(-at * 40.0)))) * 0.55 * exp(-at * 22.0)
		_write(bytes, i, s * (1.0 - smoothstep(0.85, 1.0, t / duration)))
	return _to_stream(bytes)

## The model and the world have come apart: one note that cannot keep to its pitch, in pieces.
func _model_lost(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var phase := 0.0
	var bend := 1.0
	var on := 1.0
	for i in n:
		var t := float(i) / SR_LOW
		if i % 1300 == 0:
			bend = rng.randf_range(0.7, 1.3)
			on = 0.0 if rng.randf() < 0.3 else 1.0
		phase += 330.0 * exp(-t * 1.3) * bend / SR_LOW
		var s := (fmod(phase, 1.0) * 2.0 - 1.0) * 0.2 + sin(TAU * phase * 0.5) * 0.3
		_write(bytes, i, s * on * (1.0 - smoothstep(0.7, 1.0, t / duration)))
	return _to_stream(bytes, false, SR_LOW)

## And they agree again: two notes that slide into one.
func _model_back(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var a := 0.0
	var b := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		var apart := exp(-t * 7.0)
		a += TAU * 523.3 * (1.0 + 0.5 * apart) / SR_LOW
		b += TAU * 523.3 * (1.0 - 0.4 * apart) / SR_LOW
		_write(bytes, i, (sin(a) + sin(b)) * 0.2 * exp(-t * 2.4) * smoothstep(0.0, 0.02, t) * (1.0 - smoothstep(0.8, 1.0, t / duration)))
	return _to_stream(bytes, false, SR_LOW)

## Something very large comes down from very high: the whistle, and the air in front of it.
func _bomb_fall(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var phase := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		var u := t / duration
		phase += TAU * lerpf(1250.0, 310.0, u * u) / SR_LOW
		low += (rng.randf_range(-1.0, 1.0) - low) * lerpf(0.05, 0.25, u)
		var s := sin(phase + 0.6 * sin(phase * 0.5)) * 0.22 * smoothstep(0.0, 0.15, u) + low * 1.1 * u * u
		_write(bytes, i, s * (1.0 - smoothstep(0.96, 1.0, u)))
	return _to_stream(bytes, false, SR_LOW)

## A boot of 40 m of somebody.
func _giant_step(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.06
		var s := sin(TAU * (38.0 * t + 2.2 * (1.0 - exp(-t * 18.0)))) * 0.85 * exp(-t * 6.0)
		s += low * 2.4 * exp(-t * 4.5) * smoothstep(0.0, 0.01, t)
		_write(bytes, i, tanh(s * 1.4) * 0.7 * (1.0 - smoothstep(0.8, 1.0, t / duration)))
	return _to_stream(bytes, false, SR_LOW)

## A singularity draws breath: everything in the room is on its way there, and rising.
func _hole_draw(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		var u := t / duration
		low += (rng.randf_range(-1.0, 1.0) - low) * lerpf(0.02, 0.32, u * u)
		ph += TAU * lerpf(34.0, 96.0, u * u) / SR_LOW
		var s := low * 1.3 * u * u + sin(ph + 0.8 * sin(ph * 0.5)) * 0.6 * smoothstep(0.0, 0.4, u)
		_write(bytes, i, tanh(s * 1.5) * 0.72 * (1.0 - smoothstep(0.97, 1.0, u)))
	return _to_stream(bytes, false, SR_LOW)

## It feeds: a floor of sub with a slow beat in it, and wind going one way.
func _hole_feed(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	var wind := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		var u := t / duration
		var r := rng.randf_range(-1.0, 1.0)
		low += (r - low) * 0.03
		wind += (r - wind) * (0.16 + 0.08 * sin(TAU * 0.7 * t))
		var s := sin(TAU * 41.0 * t + 1.6 * sin(TAU * 5.5 * t)) * 0.7 + sin(TAU * 61.5 * t) * 0.25
		s += low * 1.6 + wind * 0.4 * (0.6 + 0.4 * sin(TAU * 2.75 * t))
		_write(bytes, i, tanh(s * 1.3) * 0.7 * smoothstep(0.0, 0.05, u) * (1.0 - smoothstep(0.8, 1.0, u)))
	return _to_stream(bytes, false, SR_LOW)

## Something goes over the edge: long, thin, and down.
func _hole_eat(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * lerpf(920.0, 38.0, 1.0 - pow(1.0 - u, 2.4)) / SR
		var s := sin(ph + 1.4 * sin(ph * 1.5) * (1.0 - u)) * 0.6 * smoothstep(0.0, 0.03, u)
		s += sin(TAU * 44.0 * t) * 0.8 * smoothstep(0.55, 0.7, u)
		_write(bytes, i, tanh(s * 1.4) * 0.66 * (1.0 - smoothstep(0.8, 1.0, u)))
	return _to_stream(bytes)

## The forge in the cold: half a second of the same note from every robot, and then they fire.
func _volley_ready(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var s := sin(TAU * 620.0 * t) * 0.5 + sin(TAU * 623.5 * t) * 0.4 + sin(TAU * 1240.0 * t) * 0.2 * u
		_write(bytes, i, s * u * u * 0.7 * (1.0 - smoothstep(0.94, 1.0, u)))
	return _to_stream(bytes)

## A selection is drawn: a click, dashes ticking by, and a click.
func _edit_select(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 7:
			var at := t - 0.05 * k
			if at >= 0.0:
				s += sin(TAU * (1500.0 + 260.0 * k) * at) * exp(-at * 190.0) * (0.8 if k in [0, 6] else 0.35)
		s += rng.randf_range(-1.0, 1.0) * exp(-t * 260.0) * 0.5
		_write(bytes, i, s * 0.6)
	return _to_stream(bytes)

## A soft brush goes over something twice, and it is not there.
func _edit_erase(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var r := rng.randf_range(-1.0, 1.0)
		lp += (r - lp) * lerpf(0.5, 0.12, u)
		low += (lp - low) * 0.06
		var stroke := pow(absf(sin(PI * u * 2.0)), 0.7) * (1.0 - u * 0.5)
		_write(bytes, i, ((lp - low) * 1.3 * stroke + sin(TAU * (520.0 - 380.0 * u) * t) * 0.16 * (1.0 - u)) * 0.9)
	return _to_stream(bytes)

## Undone: two notes back up.
func _edit_cancel(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := sin(TAU * 392.0 * t) * exp(-t * 26.0)
		if t > 0.09:
			s += sin(TAU * 784.0 * t) * exp(-(t - 0.09) * 18.0)
		_write(bytes, i, s * 0.55 * (1.0 - smoothstep(0.85, 1.0, t / duration)))
	return _to_stream(bytes)

## The model is pleased with what it was told: a chime, a third too cheerful.
func _edit_learn(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 3:
			var at := t - 0.075 * k
			if at >= 0.0:
				var f: float = [1046.5, 1318.5, 1568.0][k]
				s += (sin(TAU * f * at) + 0.3 * sin(TAU * f * 2.01 * at)) * exp(-at * 9.0)
		_write(bytes, i, s * 0.3 * (1.0 - smoothstep(0.9, 1.0, t / duration)))
	return _to_stream(bytes)

## A blast under water: a thud, the water going up, and all of it coming down again.
func _water_column(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var deep := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var r := rng.randf_range(-1.0, 1.0)
		lp += (r - lp) * (0.12 + 0.5 * smoothstep(0.0, 0.25, u) * (1.0 - u))
		deep += (r - deep) * 0.02
		var up := exp(-t * 5.0) * smoothstep(0.0, 0.04, t)
		var down := smoothstep(0.35, 0.55, u) * (1.0 - smoothstep(0.62, 1.0, u))
		_write(bytes, i, (sin(TAU * (58.0 - 22.0 * u) * t) * exp(-t * 7.0) + deep * 4.0 * exp(-t * 4.0) + lp * (up * 1.1 + down * 0.8)) * 0.8)
	return _to_stream(bytes)

## A cryo bottle bursts: a crack of glass, then a long breath out.
func _bottle_cold(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var hp := 0.0
	var last := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var r := rng.randf_range(-1.0, 1.0)
		hp = 0.86 * (hp + r - last)
		last = r
		var s := r * exp(-t * 38.0) + hp * 0.7 * smoothstep(0.0, 0.05, t) * pow(1.0 - u, 1.6)
		for k in 5: # splinters
			var at := t - 0.05 - 0.07 * k
			if at > 0.0:
				s += sin(TAU * (2300.0 + 610.0 * k) * at) * exp(-at * 34.0) * 0.16
		_write(bytes, i, tanh(s * 1.2) * 0.7)
	return _to_stream(bytes)

## A gas bottle goes up: a thump, and a flame that finds air.
func _bottle_hot(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * lerpf(120.0, 34.0, sqrt(u)) / SR
		lp += (rng.randf_range(-1.0, 1.0) - lp) * lerpf(0.4, 0.05, u)
		var s := sin(ph) * exp(-t * 5.0) + lp * 1.9 * smoothstep(0.02, 0.18, t) * pow(1.0 - u, 1.4)
		_write(bytes, i, tanh(s * 1.8) * 0.72)
	return _to_stream(bytes)

## Stone comes up out of the sea: a low grind that ends in a knock.
func _crust_rise(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.07
		var grit := lp * (0.6 + 0.4 * signf(sin(TAU * lerpf(26.0, 48.0, u) * t)))
		var b := t - 0.7 * duration
		var s := grit * 2.6 * smoothstep(0.0, 0.1, u) * (1.0 - smoothstep(0.65, 0.78, u))
		if b > 0.0:
			s += sin(TAU * 74.0 * b) * exp(-b * 20.0) + rng.randf_range(-1.0, 1.0) * exp(-b * 60.0) * 0.4
		_write(bytes, i, tanh(s * 1.4) * 0.66)
	return _to_stream(bytes)

## A plate is about to go: cracks run through it, closer and closer together.
func _crust_crack(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var next := 0.0
	var hit := -1.0
	var f := 900.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		if t >= next:
			hit = t
			f = rng.randf_range(500.0, 1700.0)
			next = t + lerpf(0.2, 0.035, u) * rng.randf_range(0.7, 1.3)
		var a := t - hit
		var s := (rng.randf_range(-1.0, 1.0) * 0.8 + sin(TAU * f * a) * 0.5) * exp(-a * 90.0) * lerpf(0.5, 1.0, u)
		s += rng.randf_range(-1.0, 1.0) * 0.07 * u
		_write(bytes, i, tanh(s * 1.4) * 0.66 * (1.0 - smoothstep(0.96, 1.0, u)))
	return _to_stream(bytes)

## The sea throws something: a thick bubble, and what comes out of it.
func _sea_spits(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * lerpf(70.0, 330.0, pow(u, 1.6)) / SR
		var s := sin(ph) * sin(PI * minf(u * 1.5, 1.0)) + rng.randf_range(-1.0, 1.0) * 0.3 * smoothstep(0.3, 0.45, u) * (1.0 - u)
		_write(bytes, i, tanh(s * 1.5) * 0.62)
	return _to_stream(bytes)

## The Foundry is sure: a key goes down and stays down.
func _token_sure(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 420.0) * 0.7
		s += sin(TAU * 1480.0 * t) * exp(-t * 46.0) * 0.4 + sin(TAU * 2220.0 * t) * exp(-t * 60.0) * 0.2
		_write(bytes, i, s * 0.6)
	return _to_stream(bytes)

## ... and wrong: the carriage of a typewriter tears back, and the line is struck out.
func _token_wrong(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var band := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * lerpf(1900.0, 160.0, pow(minf(u * 2.2, 1.0), 0.6)) / SR
		var r := rng.randf_range(-1.0, 1.0)
		var f := lerpf(3800.0, 500.0, minf(u * 2.0, 1.0)) * 6.28 / SR
		low += band * f
		band += (r - low - band * 0.5) * f
		var s := band * 0.5 * (1.0 - smoothstep(0.4, 0.55, u)) + signf(sin(ph)) * 0.22 * (1.0 - smoothstep(0.42, 0.5, u))
		var b := t - 0.45 * duration # the bell at the end of the line
		if b > 0.0:
			s += (sin(TAU * 2637.0 * b) * 0.45 + sin(TAU * 5274.0 * b + 0.4) * 0.16) * exp(-b * 11.0)
		_write(bytes, i, tanh(s * 1.5) * 0.7)
	return _to_stream(bytes)

## A loudspeaker clears its throat: two notes a fourth apart, through a cone the size of a hat.
func _horn_tone(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var f := 660.0 if u < 0.5 else 880.0
		var s := signf(sin(TAU * f * t)) * 0.35 + sin(TAU * f * 2.0 * t) * 0.3
		_write(bytes, i, tanh(s * 2.0) * 0.5 * smoothstep(0.0, 0.04, u) * (1.0 - smoothstep(0.86, 1.0, u)))
	return _to_stream(bytes)

## The order, over a loudspeaker: a voice with every word knocked out of it but the rhythm.
func _horn_order(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	# Syllables: [from, to, pitch, how open the mouth is], in shares of the whole.
	var say := [[0.0, 0.07, 1.0, 0.3], [0.09, 0.16, 1.12, 0.8], [0.18, 0.25, 0.94, 0.5], [0.31, 0.4, 1.2, 0.9],
		[0.42, 0.49, 0.9, 0.35], [0.55, 0.62, 1.0, 0.6], [0.64, 0.7, 1.0, 0.8], [0.72, 0.78, 0.96, 0.4], [0.81, 0.97, 0.78, 0.9]]
	var ph := 0.0
	var low := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var s := 0.0
		for y: Array in say:
			if u >= y[0] and u < y[1]:
				var k: float = (u - y[0]) / (y[1] - y[0])
				ph += TAU * 122.0 * float(y[2]) * (1.04 - 0.1 * k) / SR
				var buzz := fposmod(ph / TAU, 1.0) * 2.0 - 1.0
				var open: float = y[3]
				# One formant that moves with the mouth: a two-pole band of the buzz.
				var f := lerpf(480.0, 1500.0, open) * (1.0 + 0.25 * sin(PI * k))
				low += band * f * 6.28 / SR
				band += (buzz - low - band * 0.35) * f * 6.28 / SR
				s = (band * 0.75 + buzz * 0.16) * sin(PI * clampf(k * 1.05, 0.0, 1.0))
				break
		s += rng.randf_range(-0.05, 0.05)
		_write(bytes, i, tanh(s * 2.6) * 0.72 * (1.0 - smoothstep(0.97, 1.0, u)))
	return _to_stream(bytes)

## ... and is shot: a crack, and the note it was on running down.
func _horn_dies(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * lerpf(700.0, 40.0, sqrt(u)) / SR
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 26.0) + signf(sin(ph)) * 0.4 * (1.0 - u)
		s += rng.randf_range(-1.0, 1.0) * 0.25 * (1.0 if sin(TAU * 13.0 * t) > 0.8 else 0.0) * (1.0 - u)
		_write(bytes, i, tanh(s * 1.7) * 0.66 * (1.0 - smoothstep(0.8, 1.0, u)))
	return _to_stream(bytes)

## A robot understands: two notes that go down where its greeting went up.
func _order_received(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var f := 520.0 if u < 0.42 else 311.0
		var s := sin(TAU * f * t) * 0.6 + sin(TAU * f * 1.5 * t + 2.0 * sin(TAU * 31.0 * t)) * 0.35
		var gate := smoothstep(0.0, 0.03, u) * (1.0 - smoothstep(0.34, 0.41, u)) + smoothstep(0.42, 0.46, u) * (1.0 - smoothstep(0.75, 1.0, u))
		_write(bytes, i, tanh(s * 1.6) * 0.6 * gate)
	return _to_stream(bytes)

## One stroke of a broom over wet asphalt.
func _broom(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var u := float(i) / n
		var r := rng.randf_range(-1.0, 1.0)
		low += (r - low) * 0.25
		var s := (r - low) * (0.6 + 0.4 * rng.randf()) * pow(sin(PI * u), 1.6)
		_write(bytes, i, s * 0.5)
	return _to_stream(bytes, false, SR_LOW)

## Knuckles of steel on a door.
func _knock(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR_LOW
		var s := sin(TAU * 176.0 * t) * exp(-t * 34.0) + sin(TAU * 402.0 * t) * 0.5 * exp(-t * 52.0)
		s += rng.randf_range(-1.0, 1.0) * 0.5 * exp(-t * 180.0)
		_write(bytes, i, tanh(s * 1.5) * 0.75)
	return _to_stream(bytes, false, SR_LOW)

## A sponge on a car door.
func _polish(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * (1250.0 + 420.0 * sin(PI * u) + 60.0 * sin(TAU * 47.0 * t)) / SR
		_write(bytes, i, sin(ph + 0.9 * sin(ph * 2.0)) * 0.34 * pow(sin(PI * u), 2.0))
	return _to_stream(bytes)

## A pointer the size of a house slides in over the roofs.
func _pointer_move(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR_LOW)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR_LOW
		var u := t / duration
		var hill := sin(PI * u)
		low += (rng.randf_range(-1.0, 1.0) - low) * (0.04 + 0.16 * hill)
		_write(bytes, i, (low * 1.5 + sin(TAU * (70.0 * t + 18.0 * t * t)) * 0.25) * hill)
	return _to_stream(bytes, false, SR_LOW)

## It has found something to click on.
func _pointer_hand(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var f := 740.0 if t < 0.08 else 1108.7
		var at := t if t < 0.08 else t - 0.08
		_write(bytes, i, (signf(sin(TAU * f * t)) * 0.12 + sin(TAU * f * t) * 0.25) * exp(-at * 22.0) * (1.0 - smoothstep(0.85, 1.0, t / duration)))
	return _to_stream(bytes)

## A mouse button, if the mouse were a building: down, and up again.
func _mouse_click(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var w := rng.randf_range(-1.0, 1.0)
		low += (w - low) * 0.3
		var s := low * exp(-t * 60.0) * 1.2 + sin(TAU * 62.0 * t) * 0.7 * exp(-t * 11.0) + sin(TAU * 1700.0 * t) * 0.35 * exp(-t * 120.0)
		var at := t - 0.17
		if at > 0.0:
			s += low * exp(-at * 90.0) * 0.8 + sin(TAU * 2300.0 * at) * 0.25 * exp(-at * 150.0)
		_write(bytes, i, tanh(s) * 0.8 * (1.0 - smoothstep(0.85, 1.0, t / duration)))
	return _to_stream(bytes)

## Three of them come up out of the floor as light: three notes, each on top of the last.
func _gene_show(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 3:
			var at := t - k * 0.22
			if at < 0.0:
				continue
			var f: float = [174.6, 261.6, 392.0][k]
			var grow := smoothstep(0.0, 0.35, at)
			s += (sin(TAU * f * at) + 0.35 * sin(TAU * f * 2.003 * at) + 0.15 * sin(TAU * f * 5.01 * at) * exp(-at * 4.0)) * grow * 0.24
		s *= 0.85 + 0.15 * sin(TAU * 7.0 * t)
		_write(bytes, i, s * (1.0 - smoothstep(0.7, 1.0, t / duration)))
	return _to_stream(bytes)

## The Construct: a piece of world comes out of the noise, grain by grain, and is in tune by the end.
func _dream_in(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var grain := 0.0
	var tone := 0.0
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		var made := t / duration
		if i % 420 == 0: # a new grain: a wild one at first, then ever nearer to the chord
			var want: float = [392.0, 587.3, 784.0][rng.randi() % 3]
			grain = lerpf(rng.randf_range(300.0, 2600.0), want, minf(1.0, made * 1.5))
			tone = 1.0
		a += TAU * grain / SR
		tone *= 0.9965
		var s := sin(a) * tone * 0.5 + rng.randf_range(-1.0, 1.0) * 0.22 * (1.0 - made) * (1.0 - made)
		_write(bytes, i, s * minf(1.0, t * 40.0) * minf(1.0, (duration - t) * 6.0) * 0.7)
	return _to_stream(bytes)

## A pin goes in (up) or comes out (down).
func _pin(duration: float, way: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		a += TAU * (560.0 + way * 260.0 * minf(1.0, t * 14.0)) / SR
		var s := (sin(a) + 0.35 * sin(a * 3.0)) * exp(-t * 11.0) * 0.55 + sin(TAU * 92.0 * t) * exp(-t * 34.0) * 0.8
		_write(bytes, i, s * minf(1.0, t * 900.0) * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## What was asked for is there: an open chord that somebody spreads.
func _prompt_met(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 293.7), Vector2(0.07, 440.0), Vector2(0.14, 587.3), Vector2(0.21, 740.0), Vector2(0.3, 1174.7)]:
			var u := t - k.x
			if u >= 0.0:
				s += (sin(TAU * k.y * u) + 0.25 * sin(TAU * k.y * 2.0 * u)) * exp(-u * 3.4) * minf(1.0, u * 120.0)
		_write(bytes, i, tanh(s * 0.45) * 0.6 * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## A wreck, played backwards till it is whole.
func _regenerated(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		var m := t / duration
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.05 + 0.4 * m)
		a += TAU * lerpf(70.0, 340.0, m * m) / SR
		var s := (low * 1.4 + tanh(sin(a) * 2.0) * 0.5) * pow(m, 2.2)
		_write(bytes, i, tanh(s * 1.3) * 0.7 * minf(1.0, (duration - t) * 60.0))
	return _to_stream(bytes)

## Baa.
func _sheep(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	var f1 := 0.0
	var f2 := 0.0
	var v1 := 0.0
	var v2 := 0.0
	for i in n:
		var t := float(i) / SR
		var shake := sin(TAU * 8.5 * t)
		a += TAU * (212.0 - 34.0 * t / duration + 9.0 * shake) / SR
		var src := fposmod(a / TAU, 1.0) * 2.0 - 1.0
		var open := minf(1.0, maxf(0.0, t - 0.05) * 12.0) # b, then the a
		for band in 2: # two resonances, as a throat has them
			var w := TAU * (lerpf(320.0, 780.0, open) if band == 0 else lerpf(900.0, 1650.0, open)) / SR
			if band == 0:
				v1 += w * (src - f1 - 0.16 * v1)
				f1 += w * v1
			else:
				v2 += w * (src - f2 - 0.12 * v2)
				f2 += w * v2
		var s := (v1 * 0.5 + v2 * 0.35) * (0.72 + 0.28 * shake)
		_write(bytes, i, tanh(s * 0.5) * 0.7 * minf(1.0, t * 40.0) * minf(1.0, (duration - t) * 7.0))
	return _to_stream(bytes)

## A gate that was not one: the chord of the real one, falling apart.
func _gate_false(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := [0.0, 0.0, 0.0]
	for i in n:
		var t := float(i) / SR
		var m := t / duration
		var s := 0.0
		for k in 3:
			var f: float = [293.7, 440.0, 587.3][k] * (1.0 - m * [0.45, 0.6, 0.3][k])
			phase[k] += TAU * f / SR
			s += signf(sin(phase[k])) * 0.2
		s += rng.randf_range(-1.0, 1.0) * m * 0.7
		_write(bytes, i, tanh(s) * 0.6 * exp(-t * 2.4) * minf(1.0, t * 200.0) * minf(1.0, (duration - t) * 10.0))
	return _to_stream(bytes)

## Relay Node 9: a scout has smelled something, and rubs its legs together faster and faster.
func _ant_found(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var saw := 0.0
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		var m := t / duration
		saw += lerpf(26.0, 64.0, m) / SR
		var tooth := 1.0 - fposmod(saw, 1.0)
		a += TAU * (1900.0 + 900.0 * m + 260.0 * tooth) / SR
		_write(bytes, i, sin(a) * tooth * tooth * 0.6 * minf(1.0, t * 60.0) * minf(1.0, (duration - t) * 14.0))
	return _to_stream(bytes)

## A nest comes out: a drum under more and more small steel feet.
func _ant_raid(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var tick := 0.0
	var pitch := 3000.0
	var since := 0.0
	for i in n:
		var t := float(i) / SR
		var m := t / duration
		since += 1.0 / SR
		if rng.randf() < lerpf(14.0, 95.0, m) / SR:
			tick = rng.randf_range(0.4, 1.0)
			pitch = rng.randf_range(2100.0, 5200.0)
			since = 0.0
		var s := tick * sin(TAU * pitch * since) * exp(-since * 260.0) * 0.55
		var beat := fposmod(t, 0.25)
		s += sin(TAU * (118.0 * beat - 90.0 * beat * beat)) * exp(-beat * 16.0) * (0.35 + 0.4 * m)
		_write(bytes, i, tanh(s * 1.2) * 0.75 * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## A ring closes: five notes that climb and are back where they began, twice.
func _ring_closed(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var step := duration / 12.0
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 10:
			var u := t - k * step
			if u < 0.0:
				break
			# Each note is there in two octaves, the upper one fading as it climbs: no top, no bottom.
			var up := float(k % 5) / 5.0
			var f := 330.0 * pow(2.0, up)
			s += (sin(TAU * f * u) * (1.0 - 0.5 * up) + sin(TAU * f * 0.5 * u) * (0.2 + 0.5 * up)) * exp(-u * 6.5) * minf(1.0, u * 200.0)
		_write(bytes, i, tanh(s * 0.6) * 0.62 * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## An ant has had enough: down goes the motor, and a tin lid settles on the floor.
func _ant_spent(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		a += TAU * lerpf(740.0, 130.0, minf(1.0, t / 0.26)) / SR
		var s := tanh(sin(a) * 2.2) * 0.35 * (1.0 - smoothstep(0.22, 0.28, t))
		var u := t - 0.28
		if u > 0.0: # quicker and quicker, as a lid does
			var spin := fposmod(u * (9.0 + 38.0 * u), 1.0)
			s += sin(TAU * 1650.0 * u) * exp(-spin * 7.0) * exp(-u * 8.0) * 0.6
		_write(bytes, i, s * minf(1.0, t * 200.0) * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## A printer makes one more: three runs of a stepper motor and the plop of what comes off it.
func _ant_print(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		var run := int(t / 0.13)
		var s := 0.0
		if run < 3:
			var f: float = [311.0, 466.0, 392.0][run]
			a += f / SR
			s = (signf(sin(TAU * a)) * 0.22 + sin(TAU * a * 4.0) * 0.1) * minf(1.0, fposmod(t, 0.13) * 300.0) * minf(1.0, (0.13 - fposmod(t, 0.13)) * 120.0)
		else:
			var u := t - 0.39
			s = sin(TAU * (520.0 * u - 900.0 * u * u)) * exp(-u * 26.0) * 0.7
		_write(bytes, i, s * minf(1.0, (duration - t) * 30.0))
	return _to_stream(bytes)

## An empty nest goes down: a heap of printed shells under its own weight.
func _nest_falls(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var crack := 0.0
	var tone := 700.0
	var a := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var m := t / duration
		if rng.randf() < 70.0 * (1.0 - m) / SR:
			crack = rng.randf_range(0.4, 1.0)
			tone = rng.randf_range(380.0, 1500.0) * (1.0 - 0.5 * m)
		crack *= 0.9975
		a += TAU * tone / SR
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.06)
		var s := (sin(a) * 0.35 + rng.randf_range(-1.0, 1.0) * 0.35) * crack + low * 1.6 * exp(-t * 3.0)
		s += sin(TAU * (74.0 * t - 14.0 * t * t)) * exp(-t * 4.0) * 0.6
		_write(bytes, i, tanh(s) * 0.7 * minf(1.0, t * 300.0) * minf(1.0, (duration - t) * 6.0))
	return _to_stream(bytes)

## Somebody opens a debugger: two notes, and the same two again a step further.
func _debugger(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 523.3), Vector2(0.12, 784.0), Vector2(0.36, 587.3), Vector2(0.48, 880.0)]:
			var u := t - k.x
			if u >= 0.0:
				s += tanh(sin(TAU * k.y * u) * 1.8) * exp(-u * 9.0) * minf(1.0, u * 300.0)
		s = s * 0.3 + sin(TAU * 98.0 * t) * 0.12 * minf(1.0, t * 6.0)
		_write(bytes, i, s * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## DAVID (Distillation) is a small speaker: a sine and a little of its octave, nothing under 400 Hz.
func _small_voice(u: float, hz: float, fall: float) -> float:
	if u < 0.0:
		return 0.0
	return (sin(TAU * hz * u) + 0.25 * sin(TAU * hz * 2.0 * u)) * exp(-u * fall) * minf(1.0, u * 250.0)

## He writes something down: one short note that turns up at the end.
func _david_note(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		_write(bytes, i, _small_voice(t, 880.0 + 500.0 * t, 14.0) * 0.4 * minf(1.0, (duration - t) * 25.0))
	return _to_stream(bytes)

## He knows it: up a chord, one step for each move there is.
func _david_know(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 587.3), Vector2(0.09, 740.0), Vector2(0.18, 880.0), Vector2(0.27, 1174.7)]:
			s += _small_voice(t - k.x, k.y, 5.0)
		_write(bytes, i, s * 0.26 * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## Look out: the same high note twice, close together.
func _david_call(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := tanh(2.2 * (_small_voice(t, 1480.0, 16.0) + _small_voice(t - 0.12, 1480.0, 12.0)))
		_write(bytes, i, s * 0.42 * minf(1.0, (duration - t) * 25.0))
	return _to_stream(bytes)

## A rubber band is drawn, creaks, and lets go.
func _david_sling(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		if t < 0.22: # drawn
			a += TAU * (180.0 + 900.0 * t) / SR
			s = signf(sin(a)) * 0.07 * t / 0.22 + rng.randf_range(-0.05, 0.05)
		else:
			var u := t - 0.22
			s = sin(TAU * (240.0 * u + 26.0 * exp(-u * 9.0) * sin(TAU * 31.0 * u) / 31.0)) * exp(-u * 9.0) * 0.6
			s += rng.randf_range(-1.0, 1.0) * exp(-u * 60.0) * 0.5
		_write(bytes, i, s * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## Paper under two rotors: a flutter at 24 beats a second over a small whine.
func _letter(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.22)
		var beat := pow(maxf(0.0, sin(TAU * 24.0 * t)), 3.0)
		var s := low * beat * 0.9 + sin(TAU * 310.0 * t + 2.0 * sin(TAU * 48.0 * t)) * 0.09
		_write(bytes, i, s * minf(1.0, t * 14.0) * minf(1.0, (duration - t) * 9.0))
	return _to_stream(bytes)

## The letter in two halves, and the halves in more.
func _letter_rip(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var was := 0.0
	for i in n:
		var t := float(i) / SR
		var x := rng.randf_range(-1.0, 1.0)
		var high := x - was # no body, only fibre
		was = x
		var tear := 0.55 + 0.45 * signf(sin(TAU * (38.0 + 60.0 * t) * t))
		_write(bytes, i, high * tear * 0.42 * exp(-t * 4.5) * minf(1.0, t * 200.0) * minf(1.0, (duration - t) * 10.0))
	return _to_stream(bytes)

## A shot against a bucket of molten iron: a bell with something thick in it.
func _ladle_hit(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 70.0) * 0.5
		for k: Vector3 in [Vector3(208.0, 2.6, 0.3), Vector3(431.0, 3.6, 0.22), Vector3(587.0, 5.0, 0.16), Vector3(1013.0, 8.0, 0.1)]:
			s += sin(TAU * k.x * t + 0.5 * sin(TAU * 5.5 * t)) * exp(-t * k.y) * k.z
		_write(bytes, i, s * minf(1.0, t * 900.0) * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## Something heavy melts and sets again, coarser: a hiss that falls, held for longer and longer
## between two samples, and the clank of the cubes at the end.
func _quant_cast(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var held := 0.0
	var next := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		if i >= next:
			next = i + 1.0 + 46.0 * t * t # fewer samples as it goes
			low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.55 - 0.25 * t)
			held = low * 0.55 + sin(TAU * (92.0 - 34.0 * t) * t) * 0.5
			held = roundf(held * lerpf(24.0, 3.0, minf(1.0, t / 1.2))) / lerpf(24.0, 3.0, minf(1.0, t / 1.2))
		var s := held * minf(1.0, t * 14.0) * 0.6
		for hit: float in [1.12, 1.21, 1.29, 1.36]:
			if t > hit:
				s += sin(TAU * (300.0 + 90.0 * hit) * (t - hit)) * exp(-(t - hit) * 34.0) * 0.35
		_write(bytes, i, s * minf(1.0, (duration - t) * 7.0))
	return _to_stream(bytes)

## A magnet that finds your gun: a hum that climbs an octave and a half and beats faster and faster.
func _tool_call(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	var b := 0.0
	var beat := 0.0
	for i in n:
		var u := float(i) / n
		var f := 74.0 * pow(2.0, 1.5 * u)
		a += TAU * f / SR
		b += TAU * f * 2.01 / SR
		beat += TAU * lerpf(5.0, 24.0, u * u) / SR
		var s := (sin(a) * 0.5 + sin(b + 1.4 * sin(a)) * 0.32) * (0.6 + 0.4 * sin(beat))
		_write(bytes, i, s * minf(1.0, u * 9.0) * (0.45 + 0.55 * u) * minf(1.0, (1.0 - u) * 30.0))
	return _to_stream(bytes)

## And has it: steel on steel, and the click of something that locks.
func _tool_take(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 90.0) * 0.7
		for k: Vector3 in [Vector3(1170.0, 16.0, 0.3), Vector3(1823.0, 21.0, 0.22), Vector3(2710.0, 28.0, 0.14)]:
			s += sin(TAU * k.x * t) * exp(-t * k.y) * k.z
		if t > 0.13:
			s += rng.randf_range(-1.0, 1.0) * exp(-(t - 0.13) * 200.0) * 0.5 + sin(TAU * 640.0 * (t - 0.13)) * exp(-(t - 0.13) * 40.0) * 0.3
		_write(bytes, i, s * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## It waits for an answer that does not come: two falling tones, and a fan that runs down.
func _tool_hang(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var fan := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 466.0), Vector2(0.19, 311.0)]:
			if t > k.x:
				s += signf(sin(TAU * k.y * (t - k.x))) * exp(-(t - k.x) * 11.0) * 0.26
		fan += TAU * 210.0 * exp(-t * 1.9) / SR
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.2)
		s += (sin(fan) * 0.3 + low * 0.5 * absf(sin(fan * 0.5))) * exp(-t * 1.6)
		_write(bytes, i, s * minf(1.0, t * 200.0) * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## A gun slaps back into its holster.
func _tool_back(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 60.0) * 0.45 + sin(TAU * 170.0 * t) * exp(-t * 26.0) * 0.5
		if t > 0.09:
			s += sin(TAU * 880.0 * (t - 0.09)) * exp(-(t - 0.09) * 18.0) * 0.22 + sin(TAU * 1320.0 * (t - 0.09)) * exp(-(t - 0.09) * 22.0) * 0.14
		_write(bytes, i, s * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## It snaps round: a relay the size of a door.
func _quant_step(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := signf(sin(TAU * 118.0 * t)) * exp(-t * 32.0) * 0.4 + rng.randf_range(-1.0, 1.0) * exp(-t * 110.0) * 0.55
		_write(bytes, i, s * minf(1.0, (duration - t) * 30.0))
	return _to_stream(bytes)

## Four gigabytes against a forehead: a small hard knock, and then all of the giant rings.
func _stone(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := rng.randf_range(-1.0, 1.0) * exp(-t * 90.0) * 0.8 + sin(TAU * 1850.0 * t) * exp(-t * 40.0) * 0.5
		for k: Vector2 in [Vector2(61.0, 2.2), Vector2(97.0, 2.8), Vector2(163.0, 3.4), Vector2(271.0, 4.2)]:
			s += sin(TAU * k.x * t) * exp(-t * k.y) * 0.34 * minf(1.0, t * 90.0)
		_write(bytes, i, tanh(s * 1.3) * 0.75 * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## A target writes itself down (SaveState): an old disk's head, four seeks and a hum under them.
func _save_write(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := sin(TAU * 118.0 * t) * 0.10
		for k: Vector2 in [Vector2(0.0, 1650.0), Vector2(0.09, 1240.0), Vector2(0.16, 1980.0), Vector2(0.29, 1420.0)]:
			var u := t - k.x
			if u >= 0.0:
				s += (sin(TAU * k.y * u) * 0.5 + rng.randf_range(-0.5, 0.5)) * exp(-u * 95.0) * 0.8
		_write(bytes, i, s * minf(1.0, (duration - t) * 30.0))
	return _to_stream(bytes)

## Written: two clean notes up, the second one stays.
func _save_done(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 659.3), Vector2(0.11, 987.8)]:
			var u := t - k.x
			if u >= 0.0:
				s += (sin(TAU * k.y * u) + 0.3 * sin(TAU * k.y * 2.0 * u)) * exp(-u * 6.0) * minf(1.0, u * 300.0)
		_write(bytes, i, s * 0.36 * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## Written wrong: the same two notes, held in eight steps, the second one flat and stuck.
func _save_corrupt(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var u := t if t < 0.2 else 0.2 + fposmod(t - 0.2, 0.07) # it hangs
		var f := 659.3 if u < 0.11 else 911.0
		var s := roundf((sin(TAU * f * u) + 0.6 * sin(TAU * f * 1.49 * u)) * 4.0) / 4.0
		_write(bytes, i, s * 0.30 * exp(-t * 2.2) * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## Deleted: a pane of glass goes, and what was on it runs down the scale.
func _save_gone(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	for i in n:
		var t := float(i) / SR
		var step_f := 1760.0 * pow(2.0, -floorf(t * 16.0) / 5.0)
		a += TAU * step_f / SR
		var s := signf(sin(a)) * 0.16 * exp(-t * 3.2)
		s += rng.randf_range(-1.0, 1.0) * exp(-t * 38.0) * 0.55
		s += (sin(TAU * 3120.0 * t) + sin(TAU * 4470.0 * t)) * exp(-t * 17.0) * 0.16
		_write(bytes, i, s * minf(1.0, (duration - t) * 10.0))
	return _to_stream(bytes)

## The road: a sheet of metal takes a round, and somebody changes their mind about it.
func _sign_flip(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := (sin(TAU * 1340.0 * t) + 0.6 * sin(TAU * 2110.0 * t)) * exp(-t * 26.0) * 0.4 + rng.randf_range(-1.0, 1.0) * exp(-t * 160.0) * 0.6
		var u := t - 0.12
		if u >= 0.0:
			s += signf(sin(TAU * (620.0 if u < 0.08 else 930.0) * u)) * 0.16 * minf(1.0, (duration - t) * 9.0)
		_write(bytes, i, s * 0.7)
	return _to_stream(bytes)

## A box is ticked.
func _captcha_tick(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		_write(bytes, i, (sin(TAU * 1180.0 * t) + 0.4 * sin(TAU * 2360.0 * t)) * exp(-t * 60.0) * minf(1.0, t * 1500.0) * 0.6)
	return _to_stream(bytes)

## Human: two notes up, as a till has it.
func _captcha_right(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 784.0), Vector2(0.13, 1174.7)]:
			var u := t - k.x
			if u >= 0.0:
				s += (sin(TAU * k.y * u) + 0.3 * sin(TAU * k.y * 2.0 * u)) * exp(-u * 8.0) * minf(1.0, u * 400.0)
		_write(bytes, i, s * 0.4 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## Not human: the same till, shut in your face.
func _captcha_wrong(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var on := 1.0 if t < 0.16 or (t > 0.22 and t < 0.46) else 0.0
		_write(bytes, i, (signf(sin(TAU * 196.0 * t)) + signf(sin(TAU * 185.0 * t))) * 0.24 * on * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## A polite car: two notes a third apart, short.
func _car_horn(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for f: float in [392.0, 494.0]:
			s += sin(TAU * f * t) + 0.55 * sin(TAU * f * 2.0 * t) + 0.4 * sin(TAU * f * 3.0 * t) + 0.2 * sin(TAU * f * 5.0 * t)
		var gate := 1.0 if t < 0.16 or t > 0.24 else 0.0
		_write(bytes, i, tanh(s * 0.5) * 0.55 * gate * minf(1.0, t * 90.0) * minf(1.0, (duration - t) * 24.0))
	return _to_stream(bytes)

## Four tyres that were not asked.
func _tyre_screech(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var a := 0.0
	var b := 0.0
	var wob := 0.0
	for i in n:
		var t := float(i) / SR
		wob = lerpf(wob, rng.randf_range(-1.0, 1.0), 0.01)
		var f := lerpf(1180.0, 760.0, t / duration) * (1.0 + wob * 0.35)
		a += TAU * f / SR
		b += TAU * f * 1.34 / SR
		var s := (tanh(sin(a) * 3.0) * 0.5 + tanh(sin(b) * 2.0) * 0.32) * (0.75 + 0.5 * wob) + rng.randf_range(-1.0, 1.0) * 0.16
		_write(bytes, i, s * 0.5 * minf(1.0, t * 30.0) * minf(1.0, (duration - t) * 5.0))
	return _to_stream(bytes)

## Sheet metal, then glass, then what is still rolling.
func _car_crash(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	var glass := PackedVector2Array()
	for k in 7:
		glass.append(Vector2(rng.randf_range(0.08, 0.7), rng.randf_range(2600.0, 5200.0)))
	for i in n:
		var t := float(i) / SR
		var r := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, r, 0.09)
		var s := low * 3.2 * exp(-t * 9.0) + r * 0.55 * exp(-t * 26.0) + sin(TAU * (74.0 - 26.0 * t) * t) * exp(-t * 7.0) * 0.9
		s += (sin(TAU * 310.0 * t) + sin(TAU * 437.0 * t) + sin(TAU * 688.0 * t)) * exp(-t * 12.0) * 0.2
		for g in glass:
			var u := t - g.x
			if u >= 0.0 and u < 0.2:
				s += sin(TAU * g.y * u) * exp(-u * 34.0) * 0.16
		_write(bytes, i, tanh(s * 1.2) * 0.8 * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## A casting on a stone floor: a struck bar that rings out of tune with itself, bounces
## twice and hisses where it lies.
func _weights_land(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k: Vector2 in [Vector2(0.0, 1.0), Vector2(0.17, 0.45), Vector2(0.27, 0.22)]:
			var u := t - k.x
			if u >= 0.0:
				s += k.y * (sin(TAU * 412.0 * u) * exp(-u * 7.0) + 0.6 * sin(TAU * 1097.0 * u) * exp(-u * 11.0)
						+ 0.4 * sin(TAU * 2263.0 * u) * exp(-u * 18.0) + rng.randf_range(-1.0, 1.0) * exp(-u * 130.0))
		s = s * 0.36 + rng.randf_range(-1.0, 1.0) * 0.07 * smoothstep(0.2, 0.4, t) * exp(-t * 2.0)
		_write(bytes, i, s * minf(1.0, (duration - t) * 14.0))
	return _to_stream(bytes)

## Two machines that become one: two notes a fifth apart slide onto a third between them,
## through a growl, and lock with a clank.
func _weights_merge(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lo := 0.0
	var hi := 0.0
	for i in n:
		var t := float(i) / SR
		var u := smoothstep(0.0, 0.62, t)
		lo += TAU * lerpf(98.0, 123.5, u) / SR
		hi += TAU * lerpf(147.0, 123.5, u) / SR
		var s := (signf(sin(lo)) + signf(sin(hi))) * 0.16 * minf(1.0, t * 20.0)
		s *= 0.75 + 0.25 * sin(TAU * lerpf(24.0, 0.0, u) * t)
		var c := t - 0.62
		if c >= 0.0:
			s = s * exp(-c * 5.0) + sin(TAU * 247.0 * c) * exp(-c * 9.0) * 0.4 \
					+ sin(TAU * 740.0 * c) * exp(-c * 16.0) * 0.24 + rng.randf_range(-1.0, 1.0) * exp(-c * 90.0) * 0.4
		_write(bytes, i, tanh(s * 1.3) * 0.7 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## The same for a player: up, bright, and shut like a buckle.
func _weights_up(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		ph += TAU * lerpf(330.0, 990.0, smoothstep(0.0, 0.2, t)) / SR
		var s := (sin(ph) + 0.4 * sin(ph * 2.0)) * 0.34 * minf(1.0, t * 60.0) * exp(-maxf(0.0, t - 0.2) * 12.0)
		var c := t - 0.2
		if c >= 0.0:
			s += rng.randf_range(-1.0, 1.0) * exp(-c * 160.0) * 0.4 + sin(TAU * 1480.0 * c) * exp(-c * 26.0) * 0.22
		_write(bytes, i, s * minf(1.0, (duration - t) * 20.0))
	return _to_stream(bytes)

## One is out: the same light let go of, down and torn up on the way.
func _gene_cull(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var hold := 0.0
	for i in n:
		var t := float(i) / SR
		phase += TAU * (520.0 * exp(-t * 3.4) + 40.0) / SR
		if i % 90 == 0:
			hold = rng.randf_range(-1.0, 1.0)
		var s := sin(phase) * 0.5 * exp(-t * 2.2)
		s += hold * 0.34 * exp(-t * 5.0)
		s += rng.randf_range(-1.0, 1.0) * 0.5 * exp(-t * 60.0)
		_write(bytes, i, s * (1.0 - smoothstep(0.8, 1.0, t / duration)))
	return _to_stream(bytes)

## A line drops into place: a soft knock with a note in it.
func _ctx_line(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := sin(TAU * (520.0 * t + 6.0 * (1.0 - exp(-t * 60.0)))) * exp(-t * 26.0)
		s += 0.4 * sin(TAU * 1040.0 * t) * exp(-t * 44.0)
		_write(bytes, i, s * 0.4 * (1.0 - smoothstep(0.75, 1.0, t / duration)))
	return _to_stream(bytes)

## Somebody types, fast and with two fingers.
func _ctx_type(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var next := 0.0
	var hit := -1.0
	var tone := 1800.0
	for i in n:
		var t := float(i) / SR
		if t >= next and t < duration - 0.12:
			hit = t
			next = t + rng.randf_range(0.055, 0.13)
			tone = rng.randf_range(1500.0, 2600.0)
		var a := t - hit if hit >= 0.0 else 1.0
		var s := ((rng.randf() * 2.0 - 1.0) * 0.6 + sin(TAU * tone * a) * 0.5) * exp(-a * 210.0)
		_write(bytes, i, s * 0.5)
	return _to_stream(bytes)

## The line it was typing falls apart.
func _ctx_break(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var f := lerpf(1300.0, 160.0, sqrt(t / duration))
		var s := signf(sin(TAU * f * t)) * 0.3 + (rng.randf() * 2.0 - 1.0) * 0.3 * exp(-t * 12.0)
		_write(bytes, i, s * 0.45 * (1.0 - t / duration))
	return _to_stream(bytes)

## They forget: a chord that lets go of its notes one at a time, the highest first.
func _ctx_forget(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 4:
			var f: float = [261.63, 329.63, 392.0, 523.25][k]
			var ends := duration * (1.0 - 0.2 * k)
			var slide := 1.0 - 0.12 * smoothstep(ends * 0.5, ends, t)
			s += sin(TAU * f * slide * t) * (1.0 - smoothstep(ends * 0.45, ends, t))
		_write(bytes, i, s * 0.13 * minf(1.0, t * 30.0))
	return _to_stream(bytes)

## An old telephone: two hammers on two bells, twice.
func _ctx_phone(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var u := fmod(t, 0.8)
		var on := smoothstep(0.0, 0.01, u) * (1.0 - smoothstep(0.42, 0.62, u))
		var beat := 0.55 + 0.45 * signf(sin(TAU * 21.0 * t))
		var s := sin(TAU * 1385.0 * t) * beat + sin(TAU * 1720.0 * t) * (1.1 - beat) + 0.3 * sin(TAU * 3470.0 * t)
		_write(bytes, i, s * on * 0.28)
	return _to_stream(bytes)

## The printer has a try at it: the head goes there and back, and it grinds to a stop.
func _ctx_printer(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := fmod(t, 0.36) / 0.36
		var f := 420.0 + 260.0 * (1.0 - absf(u * 2.0 - 1.0)) + (120.0 if int(t / 0.36) % 2 else 0.0)
		var noise := rng.randf() * 2.0 - 1.0
		low += (noise - low) * 0.25
		var s := signf(sin(TAU * f * t)) * 0.22 * (1.0 - smoothstep(0.8, 1.0, u)) + low * 0.5
		if t > duration * 0.72: # jammed
			s = signf(sin(TAU * 58.0 * t)) * 0.4 + low * 0.7
		_write(bytes, i, s * 0.5 * (1.0 - smoothstep(0.9, 1.0, t / duration)))
	return _to_stream(bytes)

## The fridge would like its door shut: three notes, politely, over its compressor.
func _ctx_fridge(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var k := mini(2, int(t / 0.3))
		var at := t - k * 0.3
		var f: float = [783.99, 987.77, 1174.66][k]
		var s := (sin(TAU * f * t) + 0.2 * sin(TAU * f * 3.0 * t)) * exp(-at * (7.0 if k < 2 else 3.5)) * minf(1.0, at * 200.0)
		s += 0.25 * sin(TAU * 52.0 * t) + 0.12 * sin(TAU * 104.0 * t)
		_write(bytes, i, s * 0.42 * (1.0 - smoothstep(0.85, 1.0, t / duration)))
	return _to_stream(bytes)

## A picture that does not hold: the same few milliseconds over and over, each time from
## somewhere else.
func _lift_glitch(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var f := 300.0
	var step := 0
	for i in n:
		var t := float(i) / SR
		var k := int(t / 0.045)
		if k != step:
			step = k
			f = rng.randf_range(180.0, 2600.0)
		var u := fmod(t, 0.045) / 0.045
		var s := signf(sin(TAU * f * t)) * 0.45 + (rng.randf() * 2.0 - 1.0) * 0.3
		s = roundf(s * 5.0) / 5.0 if step % 3 != 2 else 0.0
		_write(bytes, i, s * (1.0 - u * 0.4) * 0.42 * (1.0 - smoothstep(0.7, 1.0, t / duration)))
	return _to_stream(bytes)

## Wrong: a rubber stamp comes down, and a buzzer.
func _lift_wrong(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var stamp := (sin(TAU * 92.0 * t) * 1.2 + (rng.randf() * 2.0 - 1.0) * 0.5) * exp(-t * 26.0)
		var buzz := (signf(sin(TAU * 116.5 * t)) + signf(sin(TAU * 123.5 * t))) * 0.2 * smoothstep(0.1, 0.14, t) * (1.0 - smoothstep(0.42, 0.5, t))
		_write(bytes, i, tanh(stamp + buzz) * 0.6)
	return _to_stream(bytes)

## Lift music: eight bars of a bossa nova on a cheap electric piano, that loop.
func _lift_muzak(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR_LOW)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var beat := duration / 16.0
	# Two bars a chord: IImaj7, ii7, V7, Imaj7, as lift music has it.
	var chords := [[349.23, 440.0, 523.25, 659.26], [293.66, 349.23, 440.0, 523.25], [392.0, 493.88, 587.33, 698.46], [261.63, 329.63, 392.0, 493.88]]
	var roots := [87.31, 73.42, 98.0, 65.41]
	var tune := [659.26, 0.0, 783.99, 659.26, 587.33, 0.0, 523.25, 587.33, 698.46, 0.0, 659.26, 587.33, 493.88, 0.0, 523.25, 0.0]
	var notes: Array = [] # [where it starts (each of them), hz, gain, decay]: a chord is struck three times
	for c in 4:
		for f: float in chords[c]:
			notes.append([[c * 4.0 * beat, (c * 4 + 1.5) * beat, (c * 4 + 3.5) * beat], f, 0.07, 4.5])
		notes.append([[c * 4.0 * beat], roots[c], 0.34, 3.2])
		notes.append([[(c * 4 + 2) * beat], roots[c] * 1.5, 0.34, 3.2])
	for b in 16:
		if tune[b] > 0.0:
			notes.append([[(b + (0.5 if b % 3 == 2 else 0.0)) * beat], tune[b], 0.13, 2.6])
	for note: Array in notes:
		var from := PackedInt32Array()
		for at: float in note[0]:
			from.append(int(at * SR_LOW))
		var f: float = note[1]
		var gain: float = note[2]
		var decay: float = note[3]
		for j in int(1.1 * SR_LOW):
			var t := float(j) / SR_LOW
			var env := minf(1.0, t * 220.0) * exp(-t * decay) * (1.0 - smoothstep(0.9, 1.1, t)) * gain
			var v := sin(TAU * f * t) * env
			if t < 0.38: # the strike; after that it is under 1% of what the note began with
				v = (sin(TAU * f * t + 0.9 * exp(-t * 8.0) * sin(TAU * f * 2.0 * t)) + 0.2 * sin(TAU * f * 3.0 * t) * exp(-t * 12.0)) * env
			for k in from:
				buf[(k + j) % n] += v # over the seam: the last note rings into the first bar
	var bytes := _silence(n)
	for i in n:
		_write(bytes, i, tanh(buf[i] * 1.2) * 0.7)
	return _to_stream(bytes, true, SR_LOW)

## A gavel on its block, twice, in a large room.
func _gavel(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var hall := PackedFloat32Array()
	hall.resize(int(SR * 0.083))
	for i in n:
		var t := float(i) / SR
		var dry := 0.0
		for at: float in [0.0, 0.21]:
			var s := t - at
			if s >= 0.0:
				dry += (sin(TAU * 236.0 * s) * exp(-s * 34.0) + 0.7 * sin(TAU * 688.0 * s) * exp(-s * 60.0)
						+ (rng.randf() * 2.0 - 1.0) * exp(-s * 240.0) * 0.8)
		var h := hall[i % hall.size()]
		hall[i % hall.size()] = dry * 0.5 + h * 0.62
		_write(bytes, i, tanh(dry * 0.9 + h * 0.55) * 0.62 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

## Stone that cracks across, over a horn a half-tone off itself.
func _law_broken(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var crack := 0.0
		for at: float in [0.0, 0.05, 0.13]:
			if t >= at:
				crack += (rng.randf() * 2.0 - 1.0) * exp(-(t - at) * 46.0) * 0.8
		var horn := (signf(sin(TAU * 155.6 * t)) + signf(sin(TAU * 164.8 * t))) * 0.22 * smoothstep(0.1, 0.18, t) * exp(-t * 2.4)
		_write(bytes, i, tanh(crack + horn) * 0.6 * minf(1.0, (duration - t) * 14.0))
	return _to_stream(bytes)

## An electric arc: a 100 Hz buzz that tears and catches, over frying.
func _arc_weld(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var gate := 0.0
	var want := 1.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		if i % 900 == 0:
			want = 1.0 if rng.randf() < 0.72 else 0.08
		gate = lerpf(gate, want, 0.02)
		var white := rng.randf() * 2.0 - 1.0
		low += (white - low) * 0.25
		var buzz := signf(sin(TAU * 100.0 * t)) * 0.35 + signf(sin(TAU * 203.0 * t)) * 0.18
		var out := (buzz * (0.6 + 0.4 * white) + (white - low) * 0.5) * gate
		_write(bytes, i, tanh(out * 1.2) * 0.5 * minf(1.0, t * 30.0) * minf(1.0, (duration - t) * 8.0))
	return _to_stream(bytes)

## The plant's klaxon: two rough notes a fourth apart, twice.
func _line_horn(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var ph2 := 0.0
	for i in n:
		var t := float(i) / SR
		var beat := fmod(t, duration * 0.5) / (duration * 0.5)
		var f := 233.0 if beat < 0.45 else 311.0
		ph += TAU * f / SR
		ph2 += TAU * f * 1.012 / SR
		var env := smoothstep(0.0, 0.05, beat) * (1.0 - smoothstep(0.85, 0.98, beat))
		var saw := (fmod(ph, TAU) / PI - 1.0) * 0.5 + (fmod(ph2, TAU) / PI - 1.0) * 0.5
		_write(bytes, i, tanh((saw + 0.3 * sin(ph * 0.5)) * 1.6) * 0.55 * env)
	return _to_stream(bytes)

## Something the size of a train under sand: a 34 Hz grind, teeth going round at 6 Hz,
## and gravel. Loops: every part of it has whole periods in `duration`.
func _borer_rumble(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var low := 0.0
	var grit := 0.0
	for i in n:
		var t := float(i) / SR
		var white := rng.randf() * 2.0 - 1.0
		low += (white - low) * 0.012
		grit += (white - grit) * 0.16
		var teeth := pow(0.5 + 0.5 * sin(TAU * 6.0 * t), 3.0)
		var s := sin(TAU * 34.0 * t + 0.8 * sin(TAU * 6.0 * t)) * 0.34 + low * 3.4 + grit * teeth * 0.42
		var seam := minf(1.0, minf(t, duration - t) / 0.02) # the noise has no period of its own
		_write(bytes, i, s * lerpf(0.55, 1.0, seam) * 0.8)
	return _to_stream(bytes, true)

## It comes up: ground tearing, then a mouth of metal howling two notes down.
func _borer_roar(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var white := rng.randf() * 2.0 - 1.0
		low += (white - low) * lerpf(0.3, 0.05, u)
		phase += TAU * (62.0 + 46.0 * sin(PI * minf(1.0, u * 1.6)) + 5.0 * sin(TAU * 11.0 * t)) / SR
		var howl := tanh(3.0 * (sin(phase) + 0.6 * sin(phase * 1.51) + 0.35 * sin(phase * 2.98)))
		var s := low * 1.3 * exp(-t * 2.4) + howl * 0.42 * smoothstep(0.04, 0.3, t) * (1.0 - smoothstep(0.55, 1.0, u)) \
			+ sin(TAU * 41.0 * t) * exp(-t * 3.0) * 0.6
		_write(bytes, i, s * 0.8)
	return _to_stream(bytes)

## Four beats at 128 BPM of noise and a saw climbing two octaves, with a snare roll that
## doubles on the third: the break before THE DROP (Groove).
func _drop_riser(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		phase += TAU * 110.0 * pow(2.0, u * 2.0) / SR
		var saw := fposmod(phase, TAU) / TAU * 2.0 - 1.0
		var white := rng.randf() * 2.0 - 1.0
		low += (white - low) * lerpf(0.04, 0.75, u * u) # the noise opens up
		var gap := duration / (8.0 if u < 0.5 else 16.0)
		var roll := white * exp(-fmod(t, gap) * 34.0)
		var s := (low * 0.5 + saw * 0.22 + roll * 0.35) * (0.12 + 0.88 * u * u)
		_write(bytes, i, s * minf(1.0, (duration - t) / 0.02))
	return _to_stream(bytes)

## The drop itself: a sub falling from 95 to 34 Hz under a crash.
func _drop_hit(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	var last := 0.0
	for i in n:
		var t := float(i) / SR
		phase += TAU * (34.0 + 61.0 * exp(-t * 9.0)) / SR
		var white := rng.randf() * 2.0 - 1.0
		var crash := (white - last) * exp(-t * 4.5) * 0.28
		last = white
		var s := sin(phase) * exp(-t * 2.6) * 0.8 + crash + white * exp(-t * 90.0) * 0.4
		_write(bytes, i, s * minf(1.0, (duration - t) / 0.05))
	return _to_stream(bytes)

func _ice_break(duration: float) -> AudioStreamWAV:
	# One hard crack, then plates of it ringing out of tune and falling for a while.
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var rings: Array = []
	for k in 14:
		rings.append([rng.randf_range(0.0, 0.34) * (0.0 if k < 5 else 1.0), rng.randf_range(1700.0, 7200.0),
			rng.randf_range(9.0, 26.0), rng.randf_range(0.10, 0.26)])
	for i in n:
		var t := float(i) / SR
		var s := (rng.randf() * 2.0 - 1.0) * exp(-t * 55.0) * 0.8 + sin(TAU * 140.0 * t) * exp(-t * 30.0) * 0.5
		for r in rings:
			var at: float = t - float(r[0])
			if at > 0.0:
				s += sin(TAU * float(r[1]) * at) * exp(-at * float(r[2])) * float(r[3])
		_write(bytes, i, tanh(s * 1.1) * 0.7 * minf(1.0, (duration - t) * 12.0))
	return _to_stream(bytes)

func _sonar_ping(duration: float) -> AudioStreamWAV:
	# A clean falling chirp, then the room handing it back four times, each darker.
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var s := 0.0
		for k in 5:
			var at: float = t - float([0.0, 0.17, 0.31, 0.52, 0.8][k])
			if at < 0.0:
				continue
			var f: float = lerpf(1480.0, 1240.0, clampf(at * 8.0, 0.0, 1.0)) * (1.0 - 0.012 * k)
			var env := (1.0 - exp(-at * 700.0)) * exp(-at * (9.0 + 2.0 * k))
			s += (sin(TAU * f * at) + 0.18 * sin(TAU * f * 2.0 * at)) * env * pow(0.42, k)
		_write(bytes, i, tanh(s * 1.1) * 0.55)
	return _to_stream(bytes)

func _brass_tink(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 90.0)
		var s := sin(TAU * 4200.0 * t) * 0.5 + sin(TAU * 6300.0 * t) * 0.25
		s += (rng.randf() * 2.0 - 1.0) * exp(-t * 300.0) * 0.5
		_write(bytes, i, tanh(s * env * 1.3) * 0.6)
	return _to_stream(bytes)

## A round skipping off a hard surface: a sharp click, then a whine that falls
## from 3.2 kHz to 700 Hz as the streak flies off (the M9's ricochet, SidearmFx).
func _ricochet(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		var f := lerpf(3200.0, 700.0, pow(u, 0.6))
		phase += TAU * f / SR
		var whine := sin(phase) * (1.0 - u) * (1.0 - u) * 0.55
		whine += sin(phase * 2.01) * (1.0 - u) * 0.15
		var click := (rng.randf() * 2.0 - 1.0) * exp(-t * 400.0) * 0.8
		_write(bytes, i, tanh((whine + click) * 1.3) * 0.6)
	return _to_stream(bytes)

## Locked/denied action: a flat low double-buzz — unmistakably "no". Smooth
## sine-hump gates on each buzz so the hard edges don't click.
func _ui_deny(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var g1 := sin(PI * clampf(t / 0.09, 0.0, 1.0))
		var g2 := sin(PI * clampf((t - 0.13) / 0.09, 0.0, 1.0))
		var buzz := sin(TAU * 190.0 * t) * 0.5 + sin(TAU * 380.0 * t) * 0.2
		_write(bytes, i, tanh(buzz * (g1 + g2) * 1.4) * 0.6)
	return _to_stream(bytes)

## The menu ticks AudioBus puts in the default theme (hover, press, locked).
## Theme sounds have no volume of their own, so the level is in the sample.
func _ui_tick(duration: float, hz: float, gain: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * 4.5 / duration) * (1.0 - exp(-t * 900.0))
		_write(bytes, i, (sin(TAU * hz * t) + 0.35 * sin(TAU * hz * 2.7 * t)) * env * gain)
	return _to_stream(bytes)

## Back/cancel: a soft descending blip — the falling counterpart of the rising
## navigation chirps, so "leaving" sounds like the opposite of "entering".
func _ui_back(duration: float) -> AudioStreamWAV:
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var u := t / duration
		ph += TAU * lerpf(880.0, 470.0, u) / SR
		var env := exp(-t * 18.0) * (1.0 - exp(-t * 300.0))
		_write(bytes, i, sin(ph) * env * 0.5)
	return _to_stream(bytes)

## Short, quiet mechanical footfall/servo tick for enemy locomotion (the
## continuous-movement audio budget in enemy_base.gd) — a light tonal click for
## small/fast chassis, a duller lower-pitched thump for heavy ones. Both stay
## well under mech_step's volume/length since this fires every stride, on
## multiple enemies, rather than as a one-off boss beat.
func _servo_step(duration: float, hz: float, heavy: bool) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var ph := 0.0
	var lp := 0.0
	var ring_decay: float = 26.0 if heavy else 55.0
	var tick_decay: float = 70.0 if heavy else 130.0
	var ring_amp: float = 0.4 if heavy else 0.22
	var tick_amp: float = 0.5 if heavy else 0.35
	var out_amp: float = 0.55 if heavy else 0.4
	for i in n:
		var t := float(i) / SR
		var env := exp(-t * ring_decay)
		ph += TAU * hz / SR
		var ring := sin(ph) * ring_amp * env
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.5)
		var tick := lp * exp(-t * tick_decay) * tick_amp
		_write(bytes, i, tanh(ring + tick) * out_amp)
	return _to_stream(bytes)

## Soft rotor/servo hum tick for flying enemies' locomotion audio: a brief
## filtered blade-whoosh with a faint tonal thrum underneath, swelling in and
## fading out with no hard edges (it's a repeating tick, not a sustained loop).
func _rotor_whir(duration: float) -> AudioStreamWAV:
	var rng := _rng()
	var n := int(duration * SR)
	var bytes := _silence(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var env := sin(PI * (t / duration))
		var noise := rng.randf() * 2.0 - 1.0
		lp = lerpf(lp, noise, 0.22)
		ph += TAU * 210.0 / SR
		var thrum := sin(ph) * 0.25
		_write(bytes, i, (lp * 0.5 + thrum) * env * 0.32)
	return _to_stream(bytes)

func _mech_step(duration: float) -> AudioStreamWAV:
	# Heavy boom + metallic ring
	var n := int(duration * SR)
	var bytes := _silence(n)
	var phase_low := 0.0
	var phase_ring := 0.0
	for i in n:
		var t := float(i) / SR
		var env_boom := exp(-t * 14.0)
		var env_ring := exp(-t * 7.0) * (1.0 - exp(-t * 80.0))
		phase_low += TAU * 60.0 / SR
		phase_ring += TAU * 420.0 / SR
		var boom := sin(phase_low) * env_boom
		var ring := sin(phase_ring) * 0.35 * env_ring
		var s := tanh(boom + ring) * 0.95
		_write(bytes, i, s)
	return _to_stream(bytes)
