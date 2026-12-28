extends Node
## The sounds are worked out once, not at every launch (14 s of a core on the dev machine and
## 36 MB held for good). In a store of its own: the first pass makes every stream and leaves a
## file for each; the second makes none, hands back the same samples, rates and loops, and is
## done in a fraction of the time; a song is not held until it is asked for, is the same object
## while somebody holds it, and is let go after; a file cut short, or of another layout, is made
## again and not played; the folders of older versions of the script go, all but the newest, and
## nothing else in there does; and with no store to write to every sound is still there.
##   godot --headless --path . --audio-driver Dummy res://tests/sound_store_probe.tscn

const ROOT := "user://sound_store_probe"
const TIMEOUT_S := 240.0
const SAMPLE := ["ui_hover", "explosion", "heartbeat", "ambience_drone", "music_archon"]

var _ok := true

func _ready() -> void:
	_run.call_deferred()

func _check(good: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if good else "FAIL", what])
	_ok = _ok and good

func _pass_through() -> float:
	SoundSynth._stop_worker()
	var t := Time.get_ticks_msec()
	SoundSynth._ready()
	while not SoundSynth.is_all_ready() and Time.get_ticks_msec() - t < TIMEOUT_S * 1000.0:
		await get_tree().process_frame
	var took := (Time.get_ticks_msec() - t) / 1000.0
	SoundSynth._stop_worker() # and what it does after the last sound
	return took

## Rate, loop and samples of every part, as one string.
func _print_of(s: AudioStream) -> String:
	var parts: Array = [s]
	if s is AudioStreamSynchronized:
		parts = range((s as AudioStreamSynchronized).stream_count).map(func(k: int) -> AudioStream: return (s as AudioStreamSynchronized).get_sync_stream(k))
	var out := PackedStringArray()
	for p: AudioStreamWAV in parts:
		var h := HashingContext.new()
		h.start(HashingContext.HASH_MD5)
		h.update(p.data)
		out.append("%d/%d/%d-%d/%s" % [p.mix_rate, p.loop_mode, p.loop_begin, p.loop_end, h.finish().hex_encode()])
	return ",".join(out)

func _wipe(dir: String) -> void:
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)

func _put(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("x")
	f.close()

func _run() -> void:
	_wipe(ROOT)
	SoundSynth.store_root = ROOT
	# Two older versions' folders, one newer than the other, and something that is none of ours.
	var older := "%s/%s/music_techno.pcm" % [ROOT, "a".repeat(32)]
	var newer := "%s/%s/music_techno.pcm" % [ROOT, "b".repeat(32)]
	_put(older)
	_put(ROOT + "/notes/mine.pcm")
	await get_tree().create_timer(1.2).timeout # modified times are in whole seconds
	_put(newer)

	var first := await _pass_through()
	var all: int = SoundSynth._order.size() - SoundSynth._recorded.size()
	_check(SoundSynth.is_all_ready() and SoundSynth.made == all, "the first launch makes them: %d of %d in %.1f s" % [SoundSynth.made, all, first])
	_check(DirAccess.get_files_at(SoundSynth._store).size() == all, "and leaves a file for each, nothing half written: %d" % DirAccess.get_files_at(SoundSynth._store).size())
	_check(not FileAccess.file_exists(older) and FileAccess.file_exists(newer) and FileAccess.file_exists(ROOT + "/notes/mine.pcm"),
		"the oldest version's folder is gone, the last one's and a stranger's are not")
	var want := {}
	for id: String in SAMPLE:
		want[id] = _print_of(SoundSynth.get_stream(id))

	var second := await _pass_through()
	_check(SoundSynth.made == 0 and SoundSynth.is_all_ready(), "the second launch makes %d, in %.2f s" % [SoundSynth.made, second])
	_check(second < first * 0.25, "in under a quarter of the time")
	var same := SAMPLE.filter(func(id: String) -> bool: return _print_of(SoundSynth.get_stream(id)) == want[id])
	_check(same.size() == SAMPLE.size(), "with the same samples, rates and loops: %s" % ", ".join(same))
	_check(SoundSynth.made == 0, "none of them made for it")

	var held := SoundSynth.streams.keys().filter(func(id: String) -> bool: return id.begins_with("music_"))
	_check(held.is_empty(), "no song is held in memory: %s" % str(held))
	var song: AudioStream = SoundSynth.get_stream("music_lava")
	_check(song is AudioStreamSynchronized and song == SoundSynth.get_stream("music_lava"), "one that plays is not read a second time")
	var ref: WeakRef = weakref(song)
	song = null
	_check(ref.get_ref() == null, "and is let go when nobody holds it")

	# Cut one short, and give one another layout.
	var cut: String = SoundSynth._file("explosion")
	var bytes := FileAccess.get_file_as_bytes(cut)
	var f := FileAccess.open(cut, FileAccess.WRITE)
	f.store_buffer(bytes.slice(0, bytes.size() / 2))
	f.close()
	var odd: String = SoundSynth._file("heartbeat")
	f = FileAccess.open(odd, FileAccess.READ_WRITE)
	f.store_32(7)
	f.close()
	await _pass_through()
	var back: AudioStreamWAV = SoundSynth.get_stream("explosion")
	_check(SoundSynth.made == 2 and back.data.size() == bytes.size() - 20, "half a file and one of another layout are made again: %d, %d bytes" % [SoundSynth.made, back.data.size()])
	_check(FileAccess.get_file_as_bytes(cut).size() == bytes.size(), "and are whole again on the disk")

	# Nowhere to write: a file stands where the folder should be.
	_put(ROOT + "/blocked")
	SoundSynth.store_root = ROOT + "/blocked"
	SoundSynth._stop_worker()
	SoundSynth._ready()
	SoundSynth._stop_worker()
	_check(SoundSynth._store == "" and (SoundSynth.get_stream("ui_hover") as AudioStreamWAV).data.size() > 200 \
		and SoundSynth.get_stream("music_techno") != null and SoundSynth.is_ready("music_techno"), "with nowhere to keep them they are made and held")

	SoundSynth.store_root = SoundSynth.STORE_DIR
	SoundSynth._ready()
	_wipe(ROOT)
	print("RESULT %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)
