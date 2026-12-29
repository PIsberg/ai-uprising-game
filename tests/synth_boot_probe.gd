extends Node
## SoundSynth must not hold up boot. It synthesizes every sound in GDScript
## (57 streams, 9.3 MB of PCM); done in its autoload _ready that took 4.3 s of
## the 5.1 s before the first frame on the dev machine, a blank window on every
## launch. Generation now runs on a worker thread, and get_stream() builds any
## stream that is not ready yet on the spot, so no caller ever gets silence.
##
## Checks: re-running SoundSynth._ready() returns within READY_BUDGET_MS; right
## after it, every stream id resolves to non-empty PCM; the background pass
## finishes; the menu theme AudioBus starts at boot is playing; and a full
## background pass leaves the global RNG where it was. The generators drew
## their noise from it on the worker thread, so any seed() a caller set (the
## changelog clip seeds at its mark, #360) was spent in the background. And no sound effect
## takes more than three quarters of the time the menu theme does: a level that asks for one
## the worker has not reached builds it on the main thread and stands still for as long, and
## quitting waits for the one in hand (five took 14 s between them, now 2).
##   godot --headless --path . --audio-driver Dummy res://tests/synth_boot_probe.tscn

const READY_BUDGET_MS := 1000.0
const FINISH_TIMEOUT_S := 30.0
const EFFECT_SHARE := 0.75 ## of the menu theme's time, in the same process

var _ok := true

func _ready() -> void:
	_run.call_deferred()

func _ids() -> Array:
	if SoundSynth.has_method("ids"):
		return SoundSynth.ids()
	return SoundSynth.streams.keys()

func _all_ready() -> bool:
	if SoundSynth.has_method("is_all_ready"):
		return SoundSynth.is_all_ready()
	return true

func _run() -> void:
	# Not with the worker in the middle of a sound: _ready waits for that one to end, and the first
	# is a whole song. At boot there is none yet.
	SoundSynth._stop_worker()
	# And with nothing read from an earlier launch's store: this is about making them.
	SoundSynth.store_root = ""
	var t0 := Time.get_ticks_usec()
	SoundSynth._ready()
	var ready_ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("SoundSynth._ready: %.0f ms (budget %.0f)" % [ready_ms, READY_BUDGET_MS])
	if ready_ms > READY_BUDGET_MS:
		_bad("SoundSynth._ready blocked for %.0f ms" % ready_ms)

	var ids := _ids()
	if ids.size() < 50:
		_bad("only %d stream ids registered" % ids.size())
	var t1 := Time.get_ticks_usec()
	var empty := 0
	for id in ids:
		var s = SoundSynth.get_stream(id)
		if not _has_pcm(s):
			empty += 1
			print("BAD  %s: no stream right after boot" % id)
	print("all %d ids resolved in %.0f ms (on-demand where not ready yet)" % [ids.size(), (Time.get_ticks_usec() - t1) / 1000.0])
	if empty > 0:
		_bad("%d ids had no stream" % empty)

	var waited := 0.0
	while not _all_ready() and waited < FINISH_TIMEOUT_S:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if not _all_ready():
		_bad("background synthesis not finished after %.0f s" % FINISH_TIMEOUT_S)

	# AudioBus starts the theme once the worker has built it (it polls on a
	# short timer instead of building it on the main thread), so give it a moment.
	var music: AudioStreamPlayer = AudioBus.get("_music")
	var playing := false
	waited = 0.0
	while waited < 5.0:
		playing = music != null and music.stream != null and music.playing
		if playing:
			break
		await get_tree().process_frame
		waited += get_process_delta_time()
	print("menu music: id=%s playing=%s" % [AudioBus.get("_current_music_id"), playing])
	if not playing:
		_bad("the boot theme is not playing")

	# A whole background pass with nothing else running: the global stream must
	# be untouched, so the next draw is the seed's first draw.
	seed(360)
	var want := randi()
	seed(360)
	SoundSynth._ready()
	waited = 0.0
	while not _all_ready() and waited < FINISH_TIMEOUT_S:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var got := randi()
	print("global RNG after a synth pass: got=%d want=%d" % [got, want])
	if got != want:
		_bad("synthesis drew from the global RNG (a caller's seed() is spent in the background)")

	var theme := _cost("music_techno", 2)
	var worst := ""
	var most := 0.0
	for id: String in ids:
		if id.begins_with("music_") or not SoundSynth._jobs.has(id): # the menu's own, or a recording
			continue
		var ms := _cost(id, 1)
		if ms > theme * EFFECT_SHARE: # the machine may have been busy: both again, side by side
			ms = _cost(id, 3)
			theme = maxf(theme, _cost("music_techno", 2))
		if ms > theme * EFFECT_SHARE:
			_bad("%s takes %.0f ms to make, the menu theme %.0f" % [id, ms, theme])
		if ms > most:
			most = ms
			worst = id
	print("dearest effect: %s, %.0f ms (menu theme %.0f)" % [worst, most, theme])

	print("RESULT %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)

## ms to make one from nothing, the best of `tries`.
func _cost(id: String, tries: int) -> float:
	var best := INF
	for i in tries:
		var t := Time.get_ticks_usec()
		(SoundSynth._jobs[id] as Callable).call()
		best = minf(best, (Time.get_ticks_usec() - t) / 1000.0)
	return best

## Non-empty PCM: a WAV, or a music theme's synced WAV stems (AudioBus layers them).
func _has_pcm(s) -> bool:
	if s is AudioStreamSynchronized:
		var sync := s as AudioStreamSynchronized
		if sync.stream_count == 0:
			return false
		for k in sync.stream_count:
			if not _has_pcm(sync.get_sync_stream(k)):
				return false
		return true
	return s is AudioStreamWAV and (s as AudioStreamWAV).data.size() >= 200

func _bad(msg: String) -> void:
	_ok = false
	print("BAD  " + msg)
