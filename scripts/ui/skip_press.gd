class_name SkipPress
## The one answer to "does this press skip the scene?", for everything that ends
## on any key: the comic intro, the level briefing, the cutscene player, the
## victory transmission and the credits. Each used to take every key press there
## is, so Alt+Tab or Alt+Enter ended the scene (#582).

## Keys that are part of a shortcut, or that the system acts on whatever the game does.
const NOT_FOR_US: Array[Key] = [
	KEY_ALT, KEY_CTRL, KEY_SHIFT, KEY_META,
	KEY_CAPSLOCK, KEY_NUMLOCK, KEY_SCROLLLOCK, KEY_PRINT,
	KEY_VOLUMEUP, KEY_VOLUMEDOWN, KEY_VOLUMEMUTE,
	KEY_MEDIAPLAY, KEY_MEDIASTOP, KEY_MEDIANEXT, KEY_MEDIAPREVIOUS,
]

static func is_skip(event: InputEvent) -> bool:
	if not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		# AltGr is Ctrl+Alt on Windows, so what it types does not skip either.
		if k.alt_pressed or k.ctrl_pressed or k.meta_pressed:
			return false
		return k.keycode not in NOT_FOR_US and k.physical_keycode not in NOT_FOR_US
	if event is InputEventMouseButton:
		# The wheel arrives as a button; and a click on the game's window from
		# another one is a way back in, not an answer to the scene.
		return (event as InputEventMouseButton).button_index not in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT,
		] and not GraphicsSettings.window_just_back()
	return event is InputEventJoypadButton
