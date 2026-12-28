extends Node3D
## Probe: Masquerade, Turnstile and AllHands, the rules of floor 42 on an empty floor.
## cones: a robot sees 15 m ahead, not to the side, not behind, not through a partition ·
## tells: each of the eight costs when it is seen and nothing when it is not, and nothing once its
## page is gone · calm: it forgets, faster on a pad, never what a lost box left · acts: a shot and
## a grenade end it, that room fights and the next does not, and no box fits while it does ·
## gone: a robot may be freed while it speaks · bare: without a box a robot notices in half a second · way: a robot on its round lets you by,
## goes back after 3 s, and two on one round never jam · lanes: 400 products have one answer with
## the right last digit, 7 questions one of a robot's; right opens, wrong and late cost · hall:
## 300 agendas hold every kind and keep the room on its places; what fits a line and what not; one
## who obeys leaves with less, one who sits still is out.
##   godot --headless --path . --audio-driver Dummy res://tests/masquerade_probe.tscn [-- only=cones,way]

const PLAYER := preload("res://scenes/player/player.tscn")

var ok := true
var _only: PackedStringArray = []
var p: CharacterBody3D
var m: Masquerade
var why := ""

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5).split(",")
	_run.call_deferred()

func _run() -> void:
	GameState.current_state = GameState.State.PLAYING
	GameState.difficulty = 1
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	p = PLAYER.instantiate()
	add_child(p)
	(p.get("hp") as Damageable).invulnerable = true
	for part: String in ["cones", "tells", "calm", "acts", "gone", "bare", "way", "lanes", "hall"]:
		if _only.is_empty() or _only.has(part):
			await call("_" + part)
			_let_go()
			if is_instance_valid(m):
				m.free()
			for e in get_tree().get_nodes_in_group("enemy") + get_tree().get_nodes_in_group("enemy_phased"):
				if is_instance_valid(e):
					e.free()
			await _ticks(2)
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	b.add_child(cs)
	b.position = at
	add_child(b)
	return b

func _let_go() -> void:
	for a: String in ["move_forward", "sprint", "crouch", "jump", "dash", "aim"]:
		Input.action_release(a)

## An office from z 40 to -40 with one yellow line down the middle, and a hall behind it.
func _open() -> void:
	why = ""
	m = Masquerade.new()
	m.rooms = {"office": Vector2(40, -40), "next": Vector2(-41, -80)}
	m.lines = [[Vector2(0, 40), Vector2(0, -40)]]
	m.pads.assign([Vector3(20, 0, 0)])
	m.boxes.assign([Vector3(30, 0, 30)])
	add_child(m)
	m.blown.connect(func(w: String) -> void: why = w)

func _put(at: Vector3, yaw := 0.0) -> void:
	p.global_position = at + Vector3.UP * 0.02
	p.velocity = Vector3.ZERO
	p.rotation.y = yaw
	m._suspect(p).fresh = true
	await _ticks(3)
	m._suspect(p).fresh = true

func _post(at: Vector3, yaw := 0.0, room := "office") -> Masquerade.Clerk:
	return m.hire("android", room, Masquerade.Job.POST, at, yaw)

func _cones() -> void:
	_open()
	var c := _post(Vector3(0, 0, -10)) # looks south, along +z
	await _ticks(2)
	var got := {}
	for at: Vector3 in [Vector3(0, 0, 0), Vector3(0, 0, 4.4), Vector3(0, 0, 5.6), Vector3(5, 0, 0), Vector3(9, 0, 0), Vector3(0, 0, -16)]:
		await _put(at)
		got[at] = m.sees(c, p)
	_check(got.values() == [true, true, false, true, false, false], "it sees ahead to 15 m, 34 degrees to the side, not behind", str(got.values()))
	var wall := _box(Vector3(0, 0.71, -5), Vector3(11.4, 1.42, 0.12))
	await _put(Vector3(0, 0, 0))
	_check(not m.sees(c, p), "... and not through a partition")
	wall.free()
	var low := _box(Vector3(0, 0.4, -5), Vector3(11.4, 0.8, 0.12))
	await _put(Vector3(0, 0, 0))
	_check(m.sees(c, p), "... but over a desk")
	low.free()

## Does `what` for `s` and says how much more human that was, on the line or off it.
func _cost(what: String, seen: bool) -> float:
	_open()
	_post(Vector3(0 if what != "line" else 6, 0, -9), 0.0 if seen else PI)
	m.wear()
	await _put(Vector3(6, 0, 0) if what == "line" else Vector3.ZERO, PI if what == "run" else PI * 0.5)
	await _ticks(20)
	var had := m.human
	p.set("_dtap_act", "")
	var secs := 1.0
	match what:
		"run":
			Input.action_press("move_forward")
			Input.action_press("sprint")
			await _ticks(20)
			had = m.human
			secs = 0.6
		"jump":
			Input.action_press("jump")
		"sneak":
			Input.action_press("crouch")
		"dash":
			Input.action_press("dash")
			secs = 0.3
		"push":
			p.global_position = Vector3(0, 0.02, -8.2)
		"aim":
			p.rotation.y = 0.0
			await _ticks(40)
			had = m.human
			Input.action_press("aim")
	for i in int(secs * 60):
		if what == "look":
			p.rotation.y += 0.09
		await get_tree().physics_frame
	var cost := m.human - had if m.on else 1.0 - had
	_let_go()
	m.free()
	for e in get_tree().get_nodes_in_group("enemy_phased"):
		e.free()
	await _ticks(2)
	return cost

func _tells() -> void:
	var seen := {}
	var unseen := {}
	for what: String in ["run", "look", "line", "jump", "sneak", "dash", "aim"]:
		seen[what] = snappedf(await _cost(what, true), 0.01)
		unseen[what] = snappedf(await _cost(what, false), 0.01)
	seen["push"] = snappedf(await _cost("push", true), 0.01)
	print("       in a cone: ", seen, "  out of one: ", unseen)
	var all := true
	var none := true
	for what: String in Masquerade.TELLS:
		all = all and seen[what] > 0.06
		none = none and unseen.get(what, 0.0) <= 0.0
	_check(all, "each of the 8 tells costs when somebody sees it")
	_check(none, "... and nothing when nobody does")
	_open()
	_post(Vector3(6, 0, -9))
	m.wear()
	await _put(Vector3(6, 0, 0))
	await _ticks(30)
	var had := m.human
	m.ablate("line")
	await _ticks(60)
	_check(had > 0.05 and m.human < had and m.tell == "", "off the line is no tell once its page is gone", "%.2f -> %.2f" % [had, m.human])

func _calm() -> void:
	_open()
	m.wear()
	await _put(Vector3.ZERO)
	m.human = 0.6
	await _ticks(60)
	var walks := 0.6 - m.human
	await _put(Vector3(20, 0, 0))
	m.human = 0.6
	await _ticks(60)
	var pad := 0.6 - m.human
	_check(walks > 0.02 and pad > walks * 5.0, "it forgets, and much faster on a charging pad", "%.3f/s and %.3f/s" % [walks, pad])
	m.blow("TEST")
	m.wear()
	await _ticks(300)
	_check(m.human == m.base and m.base > 0.0, "but never what a lost box left it", "%.2f" % m.base)
	for i in 9:
		m.blow("TEST")
		m.wear()
	_check(m.base <= Masquerade.BASE_MOST, "... which has an end", "%.2f after 10" % m.base)

func _acts() -> void:
	_open()
	var here := _post(Vector3(0, 0, -12), PI)
	var there := _post(Vector3(0, 0, -60), PI, "next")
	await _put(Vector3.ZERO)
	_check(here.e.is_in_group("enemy_phased") and not here.e.is_in_group("enemy"), "a robot at work is nobody's target")
	m.wear()
	await _ticks(30)
	var gun: Node = p.weapon_holder.current
	gun.emit_signal("fired", gun)
	await _ticks(2)
	_check(not m.on and why == "THAT WAS A GUN" and here.e.is_in_group("enemy") and here.e.driver == null, "a shot ends the act and the room fights", why)
	_check(there.calm and there.e.is_in_group("enemy_phased"), "... and the next room has heard nothing")
	_check(not m.wear(), "no box fits while they know better")
	here.e.hp.apply_damage(99999.0, p)
	await _ticks(2)
	_check(m.wear() and m.human > 0.0, "it does once they are down")
	p.emit_signal("threw", p, null, Vector3.ZERO, Vector3.ZERO)
	_check(m.on, "with nobody in earshot a grenade is nobody's business")
	var more := _post(Vector3(3, 0, -12), PI)
	p.emit_signal("threw", p, null, Vector3.ZERO, Vector3.ZERO)
	_check(not m.on and not more.calm, "with somebody it is")
	more.e.free()
	m.wear()
	more = _post(Vector3(3, 0, -12), PI)
	more.e.hp.apply_damage(1.0, p)
	_check(not m.on and not more.calm, "and so is a hit, whatever it came from")

## Its words hang on the robot, and go with it: they used to be switched off after that, a script
## error, which the suite fails on, that also cost everybody else on the floor a tick.
func _gone() -> void:
	_open()
	var one := _post(Vector3(-6, 0, -4))
	var other := _post(Vector3(6, 0, -4))
	await _ticks(2)
	for c: Masquerade.Clerk in [one, other]:
		m._say(c, "GOOD MEETING.", Color.WHITE, 0.2)
	one.e.queue_free()
	await _ticks(20)
	_check(not is_instance_valid(one.says) and not other.says.visible, "a robot that goes in the middle of a sentence is no trouble to the others")

func _bare() -> void:
	_open()
	var c := _post(Vector3(0, 0, -10), PI)
	await _put(Vector3.ZERO)
	await _ticks(90)
	_check(c.calm, "without a box, behind its back: nothing")
	c.yaw = 0.0
	var t := 0.0
	while c.calm and t < 5.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
	_check(not c.calm and t > Masquerade.NOTICE, "before its eyes: it notices", "%.2f s with the turn" % t)

func _way() -> void:
	_open()
	var way: Array[Vector3] = [Vector3(0, 0, -20), Vector3(0, 0, 20)]
	var a := m.hire("android", "office", Masquerade.Job.ROUNDS, Vector3(0, 0, -9), 0.0, {"way": way, "leg": 1})
	m.wear()
	await _put(Vector3(0, 0, 0))
	var least := 99.0
	var back := 0.0
	for i in 60 * 9:
		await get_tree().physics_frame
		var d := Masquerade._flat(a.e.global_position, p.global_position)
		least = minf(least, d)
		if a.leg == 0 and back == 0.0:
			back = i / 60.0
	var d := Masquerade._flat(a.e.global_position, p.global_position)
	_check(least > 1.3, "a robot on its round stops before you", "%.1f m" % least)
	_check(back > 0.0 and d > 4.0, "... and goes back the way it came", "after %.1f s, %.1f m off" % [back, d])
	_check(m.human == 0.0, "... and none of that is a tell")
	var loop: Array[Vector3] = [Vector3(-10, 0, -20), Vector3(10, 0, -20), Vector3(10, 0, -34), Vector3(-10, 0, -34)]
	var b := m.hire("android", "office", Masquerade.Job.ROUNDS, Vector3(-9, 0, -20), PI * 0.5, {"way": loop, "leg": 1})
	var c := m.hire("android", "office", Masquerade.Job.ROUNDS, Vector3(9, 0, -34), -PI * 0.5, {"way": loop, "leg": 3})
	await _put(Vector3(0, 0, -20))
	await _ticks(60 * 8)
	_check(b.back == c.back and b.back, "two on one round turn back together")
	await _put(Vector3(0, 0, 30))
	var far := 0.0
	var at := b.e.global_position
	for i in 60 * 6:
		await get_tree().physics_frame
		far += Masquerade._flat(b.e.global_position, at)
		at = b.e.global_position
	_check(far > 8.0, "... and nobody jams", "%.1f m in 6 s" % far)

func _lanes() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var bad := 0
	var spots := [0, 0, 0]
	for i in 400:
		var q := Turnstile.product(r)
		var f: PackedStringArray = String(q["ask"]).split(" × ")
		var a := int(f[0])
		var b := int(f[1])
		var ends := 0
		for s: String in q["says"]:
			ends += 1 if int(s) % 10 == ((a % 10) * (b % 10)) % 10 else 0
		if int(q["says"][q["right"]]) != a * b or ends != 1:
			bad += 1
		spots[q["right"]] += 1
	_check(bad == 0, "of 400 products each has one answer that can be right by its last digit")
	_check(spots.min() > 90, "... in any of the three lanes", str(spots))
	_open()
	var t := Turnstile.new()
	t.mask = m
	t.sums = false
	add_child(t)
	m.lines = []
	m.wear()
	var talk := 0
	var row: Dictionary = {}
	for i in 14:
		t.next()
		var one := false
		for l: Array in Turnstile.TALK:
			one = one or (l[0] == t.q["ask"] and l[1] == t.q["says"][t.q["right"]])
		talk += 1 if one else 0
		row[t.q["ask"]] = true
	_check(talk == 14 and row.size() == Turnstile.TALK.size(), "14 questions: all 7 of them, the robot's answer is the right one")
	await _put(Vector3(8, 0, 12))
	t.q = {}
	t.tries = 0
	await _ticks(10)
	_check(t.q.is_empty(), "nobody near, nothing asked")
	await _put(Vector3(8, 0, 5))
	await _ticks(3)
	var wrong: int = (t.q["right"] + 1) % 3
	var first := t.q
	await _put(Vector3(Turnstile.LANES[wrong], 0, 0.7))
	await _ticks(3)
	_check(absf(m.human - Turnstile.COST) < 0.01 and not t.open and t.q != first, "the wrong lane costs and asks the next", "%.2f" % m.human)
	await _ticks(120)
	_check(m.human <= Turnstile.COST, "... but not again for standing there")
	await _put(Vector3(8, 0, 5))
	m.human = 0.0
	t.left = 0.05
	await _ticks(6)
	_check(m.human > Turnstile.LATE - 0.02, "too late costs less", "%.2f" % m.human)
	await _put(Vector3(Turnstile.LANES[t.q["right"]], 0, 0.7))
	await _ticks(40)
	_check(t.open and t._stops[0].disabled, "the right one opens it")
	t.free()

## Every line anybody may say, in every language: two rows at most, and over the heads before it.
func _reads(h: AllHands) -> void:
	var was := TranslationServer.get_locale()
	var bad: Array[String] = []
	var low := INF
	for lang: String in ["en", "es", "fr", "de", "pt"]:
		TranslationServer.set_locale(lang)
		var says: Array[String] = ["%s"]
		for f: Array in AllHands.FAKES:
			says.append(tr(f[1]))
		for s in says:
			for w: String in AllHands.WORDS:
				var line := s % tr(w)
				h._say(line)
				var l := h._what
				var font := l.font if l.font else ThemeDB.fallback_font
				var one := font.get_height(l.font_size)
				var tall := font.get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_CENTER, l.width, l.font_size).y
				var end := l.position.y - (tall + l.line_spacing) * l.pixel_size
				low = minf(low, end)
				if tall > one * 2.1 or end < -0.35 or l.pixel_size < 0.009:
					bad.append("%s %s" % [lang, line])
	TranslationServer.set_locale(was)
	h._idle()
	_check(bad.is_empty(), "every order in 5 languages stands on two rows over the heads", "lowest %.2f m, %s" % [low, bad.slice(0, 4)])

func _hall() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 9
	var off := 0
	var thin := 0
	for i in 300:
		var at := 0
		var real := 0
		var fakes := {}
		for c in AllHands.agenda(r):
			if c["real"]:
				real += 1
				at += 1 if c["do"] == AllHands.Do.RIGHT else (-1 if c["do"] == AllHands.Do.LEFT else 0)
				off += 1 if absi(at) > 1 else 0
			else:
				fakes[c["by"]] = true
		thin += 0 if real == 9 and fakes.has("USER") and fakes.has("SYSTEM") else 1
	_check(off == 0 and thin == 0, "300 agendas: 9 lines of 14 to follow, the rest not, nobody walks off the end")
	var sit := {"do": AllHands.Do.SIT, "real": true}
	var fake := {"do": AllHands.Do.SIT, "real": false}
	var none := {"do": AllHands.Do.NOTHING, "real": true}
	var S := AllHands.Do.SIT
	_check(AllHands.fits(sit, {S: 2.0}, 2.0) and AllHands.fits(sit, {S: 1.5}, 2.0) and AllHands.fits(sit, {S: 2.6}, 2.0), "on the gong, a little before and a little after it is right")
	_check(not AllHands.fits(sit, {S: 1.0}, 2.0) and not AllHands.fits(sit, {}, 2.0) and not AllHands.fits(sit, {S: 2.0, AllHands.Do.JUMP: 2.0}, 2.0), "a second early, not at all, or with a jump on top is not")
	_check(AllHands.fits(fake, {}, 2.0) and not AllHands.fits(fake, {S: 2.0}, 2.0) and AllHands.fits(none, {}, 2.0), "what is no order is left alone")
	for obeys: bool in [true, false]:
		_open()
		m.lines = []
		for i in 4:
			m.hire("android", "office", Masquerade.Job.CROWD, Vector3((i - 1.5) * AllHands.ROOM, 0, -8), PI)
		var h := AllHands.new()
		h.mask = m
		h.screen_at = Vector3(0, 5, -20)
		h.places.assign([Vector3.ZERO])
		h.rng.seed = 3
		add_child(h)
		if obeys:
			_reads(h)
		await _put(Vector3(12, 0, 8))
		await _ticks(5)
		_check(not h.on, "it waits for you to take your place")
		m.wear()
		m.human = 0.3
		await _put(Vector3.ZERO)
		var out := [0]
		h.adjourned.connect(func() -> void: out[0] += 1)
		var last := -1
		var t := 0.0
		while m.on and not h.done and t < 90.0:
			await get_tree().physics_frame
			t += 1.0 / 60.0
			if not obeys or h.i < 0 or h.i == last or h._state != 1 or h.t < h.gong - 0.1:
				continue
			last = h.i
			var c := h.lines[h.i]
			if c["real"]:
				_do(c["do"])
		if obeys:
			_check(h.done and out[0] == 1 and h.wrong == 0 and m.human < 0.05 and not m.acting, "who obeys SYSTEM and nobody else gets out, less human than before", "%d right, %d wrong, %.2f" % [h.right, h.wrong, m.human])
		else:
			_check(not m.on and not h.done and m.calm_in("office") == 0, "who sits it out does not", "%d missed" % h.wrong)
		_let_go()
		h.free()
		m.free()
		for e in get_tree().get_nodes_in_group("enemy") + get_tree().get_nodes_in_group("enemy_phased"):
			if is_instance_valid(e):
				e.free()
		await _ticks(2)

func _do(what: int) -> void:
	match what:
		AllHands.Do.SIT, AllHands.Do.JUMP:
			var key := "crouch" if what == AllHands.Do.SIT else "jump"
			Input.action_press(key)
			await _ticks(12)
			Input.action_release(key)
		AllHands.Do.LEFT, AllHands.Do.RIGHT:
			p.global_position.x += AllHands.ROOM * (1.0 if what == AllHands.Do.RIGHT else -1.0)
