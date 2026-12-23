extends Node
## Probe: both codexes in every language (#590), and the weapon dossiers' facts.
##   - every robot's description, strengths and weaknesses, and every gun's
##     dossier and class line, read in the chosen language: nothing on the page is
##     the English text;
##   - the longest page of each language still fits its panel on the smallest
##     canvas (1920 x 1080);
##   - a dossier that names an alt-fire names the one the gun has. The Longshot's
##     promised CHARGE for weeks after it got PUNCH-THROUGH.
##   godot --headless --path . --audio-driver Dummy res://tests/codex_i18n_probe.tscn

const ROBOT_ROOM := 1080.0 - 40.0 - 110.0 ## the panel's height on that canvas
const GUN_ROOM := 1080.0 - 120.0 - 96.0

var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	_run.call_deferred()

func _settle() -> void:
	for i in 3:
		await get_tree().process_frame

func _run() -> void:
	var was := TranslationServer.get_locale()
	get_window().size = Vector2i(1920, 1080)
	await _settle()
	_check("the canvas is the smallest one", get_window().get_visible_rect().size == Vector2(1920, 1080), str(get_window().get_visible_rect().size))
	for t: String in EnemyCodex.ORDER:
		GameState.discovered_enemies[t] = true
	for loc: String in ["en", "es", "fr", "de", "pt"]:
		TranslationServer.set_locale(loc)
		await _robots(loc)
		await _guns(loc)
	TranslationServer.set_locale(was)
	_facts()
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _robots(loc: String) -> void:
	var book: Node = (load("res://scenes/ui/encyclopedia.tscn") as PackedScene).instantiate()
	add_child(book)
	await _settle()
	var panel: Control = book.find_children("*", "PanelContainer", true, false)[0]
	var tallest := 0.0
	var tall_one := ""
	var english: Array = []
	var pages: Array = book.get("_pages")
	for i in pages.size():
		for v in (pages[i] as Array).size():
			book.set("_index", i)
			book.set("_variant", v)
			book.call("_refresh")
			for k in 10: # the page steps its type down a frame at a time
				await get_tree().process_frame
			var type: String = pages[i][v]
			var h := panel.get_combined_minimum_size().y
			if h > tallest:
				tallest = h
				tall_one = type
			if loc == "en":
				continue
			var e := EnemyCodex.get_entry(type)
			var desc: Label = book.get("_desc_lbl")
			if desc.atr(desc.text) == e["desc"]:
				english.append(type + " desc")
			for side: Array in [["_strengths_lbl", "strengths"], ["_weaknesses_lbl", "weaknesses"]]:
				var shown: String = (book.get(side[0]) as RichTextLabel).get_parsed_text()
				for line: String in e[side[1]]:
					if shown.contains(line):
						english.append("%s: %s" % [type, line])
	_check("%s: every robot's page fits" % loc, tallest > 200.0 and tallest <= ROBOT_ROOM, "tallest %d of %d px (%s)" % [tallest, ROBOT_ROOM, tall_one])
	if loc != "en":
		_check("%s: no robot's page is English" % loc, english.is_empty(), "%d lines, e.g. %s" % [english.size(), str(english.slice(0, 2))])
	book.free()
	await _settle()

func _guns(loc: String) -> void:
	var book: Control = (load("res://scenes/ui/weapon_codex.tscn") as PackedScene).instantiate()
	for p: String in GameState.WEAPON_ORDER:
		GameState.discovered_weapons[p] = true
	add_child(book)
	await _settle()
	var panel := (book.get("_desc_lbl") as Control).get_parent().get_parent() as Control
	var tallest := 0.0
	var english: Array = []
	var guns: Array = book.get("_weapons")
	for i in guns.size():
		book.call("_select", i)
		await _settle()
		tallest = maxf(tallest, panel.get_combined_minimum_size().y)
		if loc == "en":
			continue
		var desc: Label = book.get("_desc_lbl")
		if desc.atr(desc.text) == (book.get("DOSSIER") as Dictionary)[guns[i]["id"]]:
			english.append(guns[i]["id"])
		var line: String = (book.get("_class_lbl") as Label).text
		if line.contains(" alt") or line.contains("PROJECTILE") and loc != "fr":
			english.append("%s: %s" % [guns[i]["id"], line])
	_check("%s: all %d guns' pages fit" % [loc, guns.size()], guns.size() == GameState.WEAPON_ORDER.size() and tallest > 200.0 and tallest <= GUN_ROOM, "tallest %d of %d px" % [tallest, GUN_ROOM])
	if loc != "en":
		_check("%s: no gun's page is English" % loc, english.is_empty(), "%d, e.g. %s" % [english.size(), str(english.slice(0, 2))])
	book.free()
	await _settle()

func _facts() -> void:
	var book: Control = (load("res://scenes/ui/weapon_codex.tscn") as PackedScene).instantiate()
	add_child(book)
	var wrong: Array = []
	for g: Dictionary in book.get("_weapons"):
		var text: String = (book.get("DOSSIER") as Dictionary)[g["id"]]
		var has: int = (g["data"] as WeaponData).alt_mode
		for mode: int in WeaponData.ALT_TAGS:
			var word: String = (WeaponData.ALT_TAGS[mode] as String).trim_prefix("ALT: ")
			if mode != has and RegEx.create_from_string("\\b%s\\b" % word).search(text) != null:
				wrong.append("%s says %s" % [g["id"], word])
	_check("no dossier names an alt-fire its gun lacks", wrong.is_empty(), str(wrong))
	book.free()
