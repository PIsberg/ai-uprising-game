extends Node
## Prompts name the button the player is using, on a gamepad too (#526).
##
## 1. A saved custom binding from before an action had a pad default (alt-fire
##    on BACK) gets that default back when it loads, unless another action's
##    saved binding took the button.
## 2. Hint text: the leech's "[F]" and the laser fences' "(Ctrl)" (German
##    "(Strg)") follow the live binding on a pad, and stay as written on a
##    keyboard with default keys.
## 3. Sticks and triggers have names (RT, LT, L-STICK).
## 4. The OVERLOAD READY tag and the first-level controls list name pad
##    buttons on a pad.
## 5. The game-over screen retries on A or START as well as SPACE, and its
##    button says (A) on a pad, in German too.
## 6. A PlayStation or Nintendo pad is named by its own labels (#526 item 4):
##    the family comes from the pad's name (Input.get_joy_name); Godot's
##    JOY_BUTTON_A is the bottom button, Sony Cross and Nintendo B.
## Headless, logic only.

const Hud := preload("res://scripts/ui/hud.gd")

var _fails: Array[String] = []

func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		_fails.append(what)

func _has_pad_button(action: String, btn: int) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == btn:
			return true
	return false

func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e

func _ready() -> void:
	var saved: Dictionary = GraphicsSettings.keybind_overrides.duplicate(true)
	var was_pad: bool = Hud.pad_active

	# 1. An alt-fire override saved before the BACK default existed.
	GraphicsSettings.keybind_overrides = {"alt_fire": [_key(KEY_V)]}
	GraphicsSettings.apply_keybinds()
	_check(_has_pad_button("alt_fire", JOY_BUTTON_BACK), "a keyboard-only alt-fire override gets the BACK default back")
	var jb := InputEventJoypadButton.new()
	jb.button_index = JOY_BUTTON_BACK
	GraphicsSettings.keybind_overrides = {"alt_fire": [_key(KEY_V)], "jump": [_key(KEY_SPACE), jb]}
	GraphicsSettings.apply_keybinds()
	_check(not _has_pad_button("alt_fire", JOY_BUTTON_BACK), "not when jump's saved binding took BACK")
	GraphicsSettings.keybind_overrides = {}
	GraphicsSettings.apply_keybinds()

	# 2. Hint tokens.
	Hud.pad_active = false
	_check(Hud.fill_keys("Melee [F] rips it off") == "Melee [F] rips it off", "keyboard: [F] stays [F]")
	_check(Hud.fill_keys("DUCK (Ctrl) under") == "DUCK (Ctrl) under", "keyboard: (Ctrl) stays as written")
	_check(Hud.fill_keys("DUCKE (Strg) dich") == "DUCKE (Strg) dich", "keyboard: German (Strg) stays as written")
	Hud.pad_active = true
	_check(Hud.fill_keys("Melee [F] rips it off") == "Melee [B] rips it off", "pad: [F] names melee's B, got " + Hud.fill_keys("Melee [F] rips it off"))
	_check(Hud.fill_keys("DUCK (Ctrl) under") == "DUCK (B) under", "pad: (Ctrl) names crouch's B, got " + Hud.fill_keys("DUCK (Ctrl) under"))
	_check(Hud.fill_keys("DUCKE (Strg) dich") == "DUCKE (B) dich", "pad: (Strg) names crouch's B")

	# 3. Axes.
	_check(Hud.action_key("fire") == "RT", "pad: fire is RT, got " + Hud.action_key("fire"))
	_check(Hud.action_key("aim") == "LT", "pad: aim is LT, got " + Hud.action_key("aim"))
	_check(Hud.action_key("move_forward") == "L-STICK", "pad: move is L-STICK, got " + Hud.action_key("move_forward"))

	# 4. OVERLOAD tag and the controls list.
	var added_ult := not InputMap.has_action("ultimate")
	if added_ult:
		InputMap.add_action("ultimate")
		InputMap.action_add_event("ultimate", _key(KEY_X))
		var y := InputEventJoypadButton.new()
		y.button_index = JOY_BUTTON_Y
		InputMap.action_add_event("ultimate", y)
	_check(Hud.overload_ready_text() == "OVERLOAD READY  [Y]", "pad: OVERLOAD READY names Y, got " + Hud.overload_ready_text())
	Hud.pad_active = false
	_check(Hud.overload_ready_text() == "OVERLOAD READY  [X]", "keyboard: OVERLOAD READY names X")
	Hud.pad_active = true
	var caps := {}
	for entry in KeyTutorial.ENTRIES:
		caps[entry["desc"]] = KeyTutorial.cap_for(entry, true)
	_check(caps.get("Move") == "L-STICK", "pad controls list: Move on L-STICK, got %s" % caps.get("Move"))
	_check(caps.get("Look around") == "R-STICK", "pad controls list: Look on R-STICK, got %s" % caps.get("Look around"))
	_check(caps.get("Fire weapon") == "RT", "pad controls list: Fire on RT, got %s" % caps.get("Fire weapon"))
	_check(caps.get("Jump") == "A", "pad controls list: Jump on A, got %s" % caps.get("Jump"))
	_check(caps.get("Pause") == "START", "pad controls list: Pause on START, got %s" % caps.get("Pause"))
	_check(KeyTutorial.cap_for(KeyTutorial.ENTRIES[0], false) == "W A S D", "keyboard controls list keeps its caps")
	if added_ult:
		InputMap.erase_action("ultimate")

	# 5. Game over.
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	start.pressed = true
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	var b := InputEventJoypadButton.new()
	b.button_index = JOY_BUTTON_B
	b.pressed = true
	_check(Hud.is_retry_press(a) and Hud.is_retry_press(start) and Hud.is_retry_press(space), "game over: A, START and SPACE retry")
	_check(not Hud.is_retry_press(b), "game over: B does not")
	_check(Hud.restart_label(false) == "TRY AGAIN (A)", "pad: the button says TRY AGAIN (A), got " + Hud.restart_label(false))
	_check(Hud.restart_label(true) == "RESPAWN (A)", "pad: with a checkpoint, RESPAWN (A)")
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("de")
	_check(Hud.restart_label(false) == "NOCHMAL (A)", "pad, German: NOCHMAL (A), got " + Hud.restart_label(false))
	Hud.pad_active = false
	_check(Hud.restart_label(false) == "NOCHMAL (LEERTASTE)", "keyboard, German: NOCHMAL (LEERTASTE)")
	TranslationServer.set_locale(locale)
	_check(Hud.restart_label(false) == TranslationServer.translate("TRY AGAIN (SPACE)"), "keyboard: as translated")

	# 6. The pad's own labels.
	for pair: Array in [["PS4 Controller", "playstation"], ["PS3 Controller", "playstation"], ["Sony DualShock 4", "playstation"],
			["PS5 Controller", "ps5"], ["DualSense Wireless Controller", "ps5"],
			["Nintendo Switch Pro Controller", "nintendo"], ["Joy-Con (L/R)", "nintendo"],
			["Xbox Series X Controller", "xbox"], ["Steam Deck", "xbox"], ["", "xbox"]]:
		_check(Hud.pad_family_of(pair[0]) == pair[1], "%s is a %s pad, got %s" % [pair[0], pair[1], Hud.pad_family_of(pair[0])])
	Hud.pad_active = true
	Hud.pad_family = "playstation"
	_check(Hud.action_key("jump") == "CROSS", "PlayStation: jump is CROSS, got " + Hud.action_key("jump"))
	_check(Hud.fill_keys("Melee [F] rips it off") == "Melee [CIRCLE] rips it off", "PlayStation: [F] names CIRCLE, got " + Hud.fill_keys("Melee [F] rips it off"))
	_check(Hud.action_key("fire") == "R2" and Hud.action_key("aim") == "L2", "PlayStation: fire R2, aim L2, got %s %s" % [Hud.action_key("fire"), Hud.action_key("aim")])
	_check(Hud.action_key("alt_fire") == "SHARE" and Hud.action_key("pause") == "OPTIONS", "PlayStation: alt-fire SHARE, pause OPTIONS, got %s %s" % [Hud.action_key("alt_fire"), Hud.action_key("pause")])
	_check(Hud.restart_label(false) == "TRY AGAIN (CROSS)", "PlayStation: TRY AGAIN (CROSS), got " + Hud.restart_label(false))
	Hud.pad_family = "ps5"
	_check(Hud.action_key("alt_fire") == "CREATE" and Hud.action_key("jump") == "CROSS", "PS5: alt-fire CREATE, got " + Hud.action_key("alt_fire"))
	Hud.pad_family = "nintendo"
	_check(Hud.action_key("jump") == "B" and Hud.fill_keys("[F]") == "[A]", "Nintendo: jump is B, melee A, got %s %s" % [Hud.action_key("jump"), Hud.fill_keys("[F]")])
	_check(Hud.action_key("fire") == "ZR" and Hud.action_key("alt_fire") == "-" and Hud.action_key("pause") == "+", "Nintendo: fire ZR, alt-fire -, pause +, got %s %s %s" % [Hud.action_key("fire"), Hud.action_key("alt_fire"), Hud.action_key("pause")])
	var ncaps := {}
	for entry in KeyTutorial.ENTRIES:
		ncaps[entry["desc"]] = KeyTutorial.cap_for(entry, true)
	_check(ncaps.get("Jump") == "B" and ncaps.get("Fire weapon") == "ZR", "Nintendo controls list: Jump B, Fire ZR, got %s %s" % [ncaps.get("Jump"), ncaps.get("Fire weapon")])
	Hud.pad_family = "xbox"
	_check(Hud.action_key("jump") == "A" and Hud.action_key("fire") == "RT", "Xbox: jump A, fire RT")

	GraphicsSettings.keybind_overrides = saved
	GraphicsSettings.apply_keybinds()
	Hud.pad_active = was_pad
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	get_tree().quit()
