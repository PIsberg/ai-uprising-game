extends Node
## Every tr("...") literal in scripts/ must resolve in EVERY shipped locale.
## Scans the .gd sources at runtime for tr("literal") calls, then asks the
## TranslationServer (the imported .translation resources — the ground truth the
## build actually ships, not the CSV) for each key in each locale. A key with no
## message in a locale would fall back to English on that player's screen.
## Guards itself against a broken scan: it must find a healthy number of keys
## or the pass would be vacuous.
##   godot --headless --path . --audio-driver Dummy res://tests/i18n_coverage_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")
const MIN_KEYS := 60 ## fewer than this and the scanner itself is broken
## What stays as it is: names, what machines print for each other, arcade words.
const ENGLISH := ["AI UPRISING", "DAVID-1B\n", "GROK", "tool_call: %s (%d)", "HERALD", "LINE 04\n", "OCCUPIED ZONE", "◎ HEADSHOT!",
	"ADDING NOISE  t=%d", "DENOISING  step %d/%d", "ROUTER > EXPERT %d: %s\ngate p=0.%02d", "ROUTER COLLAPSED\nfalling back to dense",
	"\nloss NaN", "\nloss 0.0001", "\n[%s%s] loss %.2f", "<< REWIND  -00:%05.2f", "HUMAN? p=%.2f", "PATCHED v2.%d.%d",
	"REWARD MODEL PATCHED v%d.%d", "outbox_0313.eml     %d%%", "%d FPS", "[color=#%s]%s[/color]: %s", "SPD-13"]
var _fail: Array[String] = []

func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fail.append(label)

func _scan_dir(path: String, out: Array[String]) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if d.current_is_dir():
			if not name.begins_with("."):
				_scan_dir(path.path_join(name), out)
		elif name.ends_with(".gd"):
			out.append(path.path_join(name))
		name = d.get_next()
	d.list_dir_end()

## Text a script puts on a label or draws. A label translates a plain text by itself, if there is a
## row for it; one put together with % or drawn by hand it does not, so that has to go through tr().
func _labels(files: Array[String]) -> void:
	var puts := RegEx.create_from_string("\\.(?:tooltip_)?text \\+?= |draw_string\\(")
	var done := RegEx.create_from_string("(?:\\btr|translate)\\(\\s*\"[^\"]*\"\\s*\\)")
	var not_text := RegEx.create_from_string("(?:get\\(|has\\(|\\[|== |!= |begins_with\\(|contains\\()&?\"[^\"]*\"")
	var said := RegEx.create_from_string("\"((?:[^\"\\\\]|\\\\.)*)\"(\\s*%)?")
	var word := RegEx.create_from_string("\\p{L}{3,}")
	var de := TranslationServer.get_translation_object("de")
	var seen := 0
	var raw: Array[String] = []
	for f in files:
		if f.contains("/editor/"):
			continue
		var n := 0
		for line in FileAccess.get_file_as_string(f).split("\n"):
			n += 1
			var at := puts.search(line)
			if at == null:
				continue
			seen += 1
			var rest := not_text.sub(done.sub(line.substr(at.get_end()).get_slice(" # ", 0), "X", true), "X", true)
			for m in said.search_all(rest):
				var t := m.get_string(1).c_unescape()
				if word.search(t) == null or ENGLISH.has(t):
					continue
				if m.get_string(2) != "" or String(de.get_message(t)).is_empty():
					raw.append("%s:%d  %s" % [f.trim_prefix("res://scripts/"), n, m.get_string(1)])
	for r in raw:
		print("    English in every language: ", r)
	_check(seen > 300 and raw.is_empty(), "no label says something no language can translate (%d of %d places)" % [raw.size(), seen])

## The logs a level's terminals read out (def key `lore`): the panel shows title and text through
## tr(), and no script has them as a literal. What is painted on a wall (`sign`, `slogans`,
## `holograms`) stays in English on purpose.
func _logs(locales: Array) -> void:
	var said := {}
	for id: String in LevelIds.all():
		for l: Dictionary in LevelDefs.get_def(id).get("lore", []):
			for key: String in ["title", "text"]:
				if String(l.get(key, "")) != "":
					said[l[key]] = id
	var missing: Array[String] = []
	for loc: String in locales:
		if loc == "en":
			continue
		var o := TranslationServer.get_translation_object(loc)
		for s: String in said:
			if String(o.get_message(s)).is_empty():
				missing.append("%s: %s (%s)" % [loc, s.left(50), said[s]])
	for m in missing:
		print("    log missing in ", m)
	_check(said.size() >= 60 and missing.is_empty(), "every log a terminal reads is in every language (%d texts, %d missing)" % [said.size(), missing.size()])

func _ready() -> void:
	var files: Array[String] = []
	_scan_dir("res://scripts", files)
	var rx := RegEx.new()
	# tr("literal") with a string literal as the sole argument.
	rx.compile("\\btr\\(\\s*\"([^\"]*)\"\\s*\\)")
	var keys: Dictionary = {} # key -> first file that uses it
	for f in files:
		var text := FileAccess.get_file_as_string(f)
		for m in rx.search_all(text):
			var k := m.get_string(1)
			if not keys.has(k):
				keys[k] = f
	print("scanned %d scripts, %d distinct tr() literals" % [files.size(), keys.size()])
	_check(keys.size() >= MIN_KEYS, "scanner found at least %d keys (%d)" % [MIN_KEYS, keys.size()])

	var locales: Array = []
	for entry in GraphicsSettings.LANGUAGES:
		locales.append(String(entry[0]))
	_check(locales.size() >= 5, "at least 5 shipped locales (%d)" % locales.size())
	for loc in locales:
		var tr_obj := TranslationServer.get_translation_object(loc)
		if tr_obj == null:
			_check(false, "locale %s has an imported translation" % loc)
			continue
		var missing: Array[String] = []
		for k in keys:
			if String(tr_obj.get_message(k)).is_empty():
				missing.append(k)
		missing.sort()
		for k in missing:
			print("    %s: missing  %s   (%s)" % [loc, k, String(keys[k]).trim_prefix("res://scripts/")])
		_check(missing.is_empty(), "locale %s translates every tr() literal (%d missing)" % [loc, missing.size()])

	_labels(files)
	_logs(locales)
	print("RESULT ", "FAIL" if _fail.size() > 0 else "PASS")
	get_tree().quit()
