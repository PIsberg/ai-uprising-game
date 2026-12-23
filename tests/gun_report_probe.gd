extends Node
## Probe: a heavy gun is not quieter than the starter pistol on small speakers
## (#350: "by ear, the new gun reports"). What a laptop or a TV plays starts at
## about 200 Hz, and the heavy reports had put their weight below it: there the
## MK-VII Longshot, 145 damage a round, was 4.8 dB quieter than the M9, the Swarm
## Launcher 3.3, the .50 Maelstrom 2.5, the Devastator 1.6 and the Breacher 1.2.
##
## Each gun's report as _play_fire_sound mixes it (report, sub thump, action) is
## high-passed at 200 Hz and its loudest 100 ms measured. A gun that does 60 or
## more a shot must come within 1 dB of the M9 there, and over the whole band be
## no quieter than it. No report may clip. Every take of a recorded report is
## measured, by mixing its own playback, and the quietest one counts.
##
## A cartridge gun also has a crack (#163): a real shot has 35 to 73 % of its
## energy between 400 and 2,000 Hz, and the synthesized ones had 2 to 8 % there,
## a thump under a hiss. Each of the six must have CRACK of it, in every take.
##   godot --headless --path . --audio-driver Dummy res://tests/gun_report_probe.tscn

const RATE := 44100.0
const CUT := 200.0 ## Hz
const WINDOW := 0.1 ## s
const SPAN := 0.6 ## s of each report that is measured
const HEAVY := 60.0 ## damage a shot
const SLACK := 1.0 ## dB
const CRACK := 0.15 ## of a report's energy, 400 to 2,000 Hz
const CARTRIDGE := ["pistol", "rifle", "shotgun", "magnum", "longshot", "chaingun"]

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var rows: Array = []
	var m9 := {}
	for f in DirAccess.get_files_at("res://assets/weapons"):
		if not f.trim_suffix(".remap").ends_with("_data.tres"):
			continue
		var d := load("res://assets/weapons/" + f.trim_suffix(".remap")) as WeaponData
		var row := {"name": d.display_name, "id": d.sound_id, "dmg": d.damage * d.pellets, "takes": 0, "all": INF, "small": INF, "clip": 0.0, "crack": INF}
		for take: PackedFloat32Array in _takes(AudioBus.synth(d.sound_id + "_fire")):
			var mix := _mix(d, take)
			row.takes += 1
			row.all = minf(row.all, _loudest(mix))
			row.small = minf(row.small, _loudest(_high(_high(mix, CUT), CUT)))
			row.clip = maxf(row.clip, _clipped(take))
			row.crack = minf(row.crack, _crack(take))
		rows.append(row)
		if d.sound_id == "pistol":
			m9 = row
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.dmg < b.dmg)
	_check("the guns are here", rows.size() >= 14 and not m9.is_empty(), "%d measured" % rows.size())
	for r in rows:
		print("  %-22s %4.0f a shot  %d take(s)  %6.1f dB, over 200 Hz %6.1f dB, crack %2.0f %%" % [r.name, r.dmg, r.takes, r.all, r.small, r.crack * 100.0])
	for r in rows:
		if r.id in CARTRIDGE:
			_check("%s cracks" % r.name, r.crack >= CRACK, "%.0f %% of it in 400 to 2,000 Hz" % (r.crack * 100.0))
		_check("%s does not clip" % r.name, r.clip < 0.001, "%.2f %%" % (r.clip * 100.0))
		if r.dmg >= HEAVY:
			_check("%s is as loud as the M9 on small speakers" % r.name, r.small >= m9.small - SLACK, "%.1f dB from it" % (r.small - m9.small))
			_check("%s is as loud as the M9 on big ones" % r.name, r.all >= m9.all - SLACK, "%.1f dB from it" % (r.all - m9.all))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## The shot as weapon.gd layers it (_play_fire_sound), without the pitch scatter.
func _mix(d: WeaponData, report: PackedFloat32Array) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(int(SPAN * RATE))
	_add(buf, report, -2.0, 0.0)
	if d.fire_thump > 0.0:
		_add(buf, _samples(AudioBus.synth("fire_thump")), lerpf(-16.0, -1.0, d.fire_thump), 0.0)
	if d.action_clack:
		_add(buf, _samples(AudioBus.synth("action_clack")), -13.0, 0.05)
	return buf

func _add(buf: PackedFloat32Array, x: PackedFloat32Array, gain_db: float, at: float) -> void:
	var g := db_to_linear(gain_db)
	var o := int(at * RATE)
	for i in mini(x.size(), buf.size() - o):
		buf[o + i] += x[i] * g

## Every take of a report as samples: one for a synthesized stream.
func _takes(s: AudioStream) -> Array:
	var r := s as AudioStreamRandomizer
	if r == null:
		return [_samples(s)]
	var out := []
	for i in r.streams_count:
		out.append(_samples(r.get_stream(i)))
	return out

func _samples(s: AudioStream) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var wav := s as AudioStreamWAV
	if wav and wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo:
		out.resize(wav.data.size() / 2)
		for i in out.size():
			out[i] = wav.data.decode_s16(i * 2) / 32768.0
		return out
	var p := s.instantiate_playback()
	p.start()
	# At the mixer's own rate: a playback resamples to it.
	var rate := RATE / AudioServer.get_mix_rate()
	for v in p.mix_audio(rate, int(s.get_length() * RATE)):
		out.append((v.x + v.y) * 0.5)
	return out

## The share of a report's energy between 400 and 2,000 Hz.
func _crack(x: PackedFloat32Array) -> float:
	var all := 0.0
	for v in x:
		all += v * v
	var over := _energy(_high(_high(x, 400.0), 400.0)) - _energy(_high(_high(x, 2000.0), 2000.0))
	return over / maxf(all, 1e-9)

func _energy(x: PackedFloat32Array) -> float:
	var e := 0.0
	for v in x:
		e += v * v
	return e

## Second-order Butterworth high-pass.
func _high(x: PackedFloat32Array, cut: float) -> PackedFloat32Array:
	var k := tan(PI * cut / RATE)
	var n := 1.0 / (1.0 + sqrt(2.0) * k + k * k)
	var a1 := 2.0 * (k * k - 1.0) * n
	var a2 := (1.0 - sqrt(2.0) * k + k * k) * n
	var out := PackedFloat32Array()
	out.resize(x.size())
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in x.size():
		var y := n * (x[i] - 2.0 * x1 + x2) - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x[i]
		y2 = y1
		y1 = y
		out[i] = y
	return out

## dB of the loudest WINDOW.
func _loudest(x: PackedFloat32Array) -> float:
	var w := int(WINDOW * RATE)
	var sum := 0.0
	var best := 0.0
	for i in x.size():
		sum += x[i] * x[i]
		if i >= w:
			sum -= x[i - w] * x[i - w]
		best = maxf(best, sum)
	return linear_to_db(sqrt(best / w))

func _clipped(x: PackedFloat32Array) -> float:
	var c := 0
	for v in x:
		c += int(absf(v) >= 0.9976)
	return float(c) / x.size()
