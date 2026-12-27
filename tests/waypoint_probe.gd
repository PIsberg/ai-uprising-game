extends Node
## The marker on the objective (waypoint.gd): its words are the player's language, fit in the
## width they are drawn in, and stay on the screen when the objective is at its edge.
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
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(0 if _fails == 0 else 1)
