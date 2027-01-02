extends Node
## The marker on the objective (waypoint.gd): its words are the player's language, fit in the
## width they are drawn in, and stay on the screen when the objective is at its edge.
## What is urgent (group `urgent`, a loudspeaker that counts down) gets a red arrow at the side of
## the picture it is off to, with its words, and none while it can be seen.
##   godot --headless --path . --audio-driver Dummy res://tests/waypoint_probe.tscn

const Waypoint := preload("res://scripts/ui/waypoint.gd")
var _fails := 0

func _check(ok: bool, what: String, more := "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", what, more])
	if not ok:
		_fails += 1

func _ready() -> void:
	var w := Waypoint.new()
	add_child(w)
	w.size = Vector2(1600, 900)
	await get_tree().process_frame
	var f := ThemeDB.fallback_font
	var was := TranslationServer.get_locale()
	var words := {}
	for entry in GraphicsSettings.LANGUAGES:
		var loc := String(entry[0])
		TranslationServer.set_locale(loc)
		var tight: Array[String] = []
		for dist: float in [8.0, 88.0, 188.4]:
			var t := Waypoint.marker_text(dist)
			words[t.get_slice("  ", 0)] = true
			_check(t.ends_with("%dm" % int(dist)), "%s: %s" % [loc, t]) if dist == 188.4 else null
			var needs := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, Waypoint.FONT_SIZE).x
			var mid := w.label_box(Vector2(800, 400), t)
			if mid.size.x < needs or absf(mid.get_center().x - 800.0) > 1.0:
				tight.append("%s: %.0f of %.0f px" % [t, mid.size.x, needs])
			for x: float in [0.0, 1600.0]:
				var at := w.label_box(Vector2(x, 400), t)
				if at.position.x < 0.0 or at.end.x > 1600.0:
					tight.append("%s at x %.0f: %s" % [t, x, at])
		_check(tight.is_empty(), "%s: every word of it is drawn, at the edge too" % loc, ", ".join(tight))
	TranslationServer.set_locale(was)
	_check(words.size() >= 4, "it is translated", str(words.keys()))
	_urgent(w)
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(0 if _fails == 0 else 1)

func _urgent(w: Waypoint) -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()
	var horn := Node3D.new()
	add_child(horn)
	horn.add_to_group("urgent")
	horn.set_meta("urgent", "0314 IN 5")
	var full := Rect2(Vector2.ZERO, w.size)
	# where it is, and which way the arrow has to point: x < 0 is left
	for c: Array in [["ahead", Vector3(2, 1, -15), 0.0], ["to the left", Vector3(-15, 3, -2), -1.0], ["to the right", Vector3(15, 3, -2), 1.0],
			["behind to the left", Vector3(-6, 3, 12), -1.0], ["behind to the right", Vector3(6, 3, 12), 1.0]]:
		horn.global_position = c[1]
		var all := w.urgent_arrows(cam)
		if c[2] == 0.0:
			_check(all.is_empty(), "no arrow to what is %s and in the picture" % c[0], str(all))
			continue
		var a: Dictionary = all[0] if all.size() == 1 else {}
		_check(not a.is_empty() and signf(a["dir"].x) == c[2] and full.has_point(a["at"]) and a["text"] == "0314 IN 5",
				"%s: one arrow, that way, on the screen, with its words" % c[0], str(all))
	horn.remove_from_group("urgent")
	_check(w.urgent_arrows(cam).is_empty(), "no longer urgent, no arrow")
	horn.free()
	cam.free()
