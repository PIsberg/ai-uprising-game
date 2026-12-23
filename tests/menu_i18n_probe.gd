extends Node
## The menus in every language (#590): the Armory fits the screen however long
## its words get, each of its cards reads in the chosen language, and so do the
## campaign map's intel, the loading screen and the controls card.
## Run headless: res://tests/menu_i18n_probe.tscn

var _fails := 0

func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _texts(root: Node) -> String:
	var out: PackedStringArray = []
	for c in root.find_children("*", "Control", true, false):
		if (c is Label or c is Button) and c.is_visible_in_tree():
			out.append((c as Control).atr(c.get("text")))
	return "\n".join(out)

func _settle() -> void:
	for i in 4:
		await get_tree().process_frame

func _ready() -> void:
	print("=== MENU I18N PROBE ===")
	var prev := TranslationServer.get_locale()
	var screen := Vector2(1920, 1080) # the smallest canvas a 16:9 or taller window gets
	GameState.score = 999999
	for loc in ["en", "es", "fr", "de", "pt"]:
		TranslationServer.set_locale(loc)
		var a := Armory.new()
		add_child(a)
		await _settle()
		var panel: Control = a.find_children("*", "PanelContainer", true, false)[0]
		_check(panel.size.x <= screen.x and panel.size.y <= screen.y,
				"%s: the Armory is %d x %d on a %d x %d screen" % [loc, panel.size.x, panel.size.y, screen.x, screen.y])
		var t := _texts(a)
		if loc == "de":
			for w in ["WAFFENKAMMER DES WIDERSTANDS", "[1]  SCHADEN", "MEDIKIT", "KETTENBLITZ", "KAUFEN  450 cr", "+8% pro Rang", "CREDITS  999999"]:
				_check(t.contains(w), "de: the Armory says %s" % w)
			for w in ["BUY", "NEED", "MAXED", "Bigger", "per rank"]:
				_check(not t.contains(w), "de: no English %s is left in it" % w)
		a.queue_free()
		await _settle()
	TranslationServer.set_locale("de")
	var map: Control = load("res://scenes/ui/campaign_map.tscn").instantiate()
	add_child(map)
	await _settle()
	map.call("_set_intel", 0)
	var body: String = (map.get("_intel_body") as Label).text
	_check(body.contains("Status: ▶ AKTUELLES ZIEL") or body.contains("Status: ✓ GESÄUBERT"), "de: the map's intel has the status")
	_check(body.contains("Feinde (") and body.contains("Ziel:\n") and not body.contains("Hostiles"), "de: and the hostiles and the objective")
	map.queue_free()
	var tut: Control = load("res://scripts/ui/key_tutorial.gd").new()
	add_child(tut)
	await _settle()
	var keys := _texts(tut)
	_check(keys.contains("STEUERUNG") and keys.contains("Granate werfen") and not keys.contains("Throw"), "de: the controls card")
	tut.queue_free()
	TranslationServer.set_locale(prev)
	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit(0 if _fails == 0 else 1)
