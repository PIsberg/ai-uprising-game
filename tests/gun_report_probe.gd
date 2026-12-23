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
## no quieter than it. No report may clip. A recorded take (AudioStreamRandomizer)
## cannot be read back here and is named as not measured.
##   godot --headless --path . --audio-driver Dummy res://tests/gun_report_probe.tscn

const RATE := 44100.0
const CUT := 200.0 ## Hz
const WINDOW := 0.1 ## s
const SPAN := 0.6 ## s of each report that is measured
const HEAVY := 60.0 ## damage a shot
const SLACK := 1.0 ## dB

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
		var s := AudioBus.synth(d.sound_id + "_fire")
		if not s is AudioStreamWAV:
			print("NOTE %s plays a recorded take: not measured" % d.display_name)
			continue
		var mix := _mix(d, s as AudioStreamWAV)
		var row := {"name": d.display_name, "dmg": d.damage * d.pellets, "all": _loudest(mix), "small": _loudest(_high(_high(mix))), "clip": _clipped(s as AudioStreamWAV)}
		rows.append(row)
		if d.sound_id == "pistol":
			m9 = row
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.dmg < b.dmg)
	_check("the guns are here", rows.size() >= 14 and not m9.is_empty(), "%d measured" % rows.size())
	for r in rows:
		print("  %-22s %4.0f a shot  %6.1f dB, over 200 Hz %6.1f dB" % [r.name, r.dmg, r.all, r.small])
	for r in rows:
		_check("%s does not clip" % r.name, r.clip < 0.001, "%.2f %%" % (r.clip * 100.0))
		if r.dmg >= HEAVY:
			_check("%s is as loud as the M9 on small speakers" % r.name, r.small >= m9.small - SLACK, "%.1f dB from it" % (r.small - m9.small))
			_check("%s is as loud as the M9 on big ones" % r.name, r.all >= m9.all - SLACK, "%.1f dB from it" % (r.all - m9.all))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## The shot as weapon.gd layers it (_play_fire_sound), without the pitch scatter.
func _mix(d: WeaponData, report: AudioStreamWAV) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(int(SPAN * RATE))
	_add(buf, report, -2.0, 0.0)
	if d.fire_thump > 0.0:
		_add(buf, AudioBus.synth("fire_thump") as AudioStreamWAV, lerpf(-16.0, -1.0, d.fire_thump), 0.0)
	if d.action_clack:
		_add(buf, AudioBus.synth("action_clack") as AudioStreamWAV, -13.0, 0.05)
	return buf

func _add(buf: PackedFloat32Array, s: AudioStreamWAV, gain_db: float, at: float) -> void:
	var g := db_to_linear(gain_db) / 32768.0
	var o := int(at * RATE)
	for i in mini(s.data.size() / 2, buf.size() - o):
		buf[o + i] += float(s.data.decode_s16(i * 2)) * g

## Second-order Butterworth high-pass at CUT.
func _high(x: PackedFloat32Array) -> PackedFloat32Array:
	var k := tan(PI * CUT / RATE)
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

func _clipped(s: AudioStreamWAV) -> float:
	var n := s.data.size() / 2
	var c := 0
	for i in n:
		c += int(absi(s.data.decode_s16(i * 2)) >= 32690)
	return float(c) / n
