extends Control
## Shown for a beat before a heavy level scene loads. The procedural level build
## stalls the main thread inside the level's _ready (geometry, navmesh, GI), and
## Godot keeps displaying the LAST rendered frame until the new scene draws — so
## without this the player stares at a grey window. We paint a proper loading
## frame first, render it, THEN trigger the heavy change_scene: the build now
## freezes on this screen instead of on grey.
##
## GameState.pending_scene holds the real target (the level .tscn, or
## level_custom.tscn for .lvl data levels). Routed here by GameState.load_level.

const TIPS := [
	"Headshots drop most infantry units instantly.",
	"Dash (Q) has brief invincibility — time it through fire.",
	"Menders heal the whole pack. Kill them first.",
	"Flank Bulwark Brutes — their front shield eats everything.",
	"Reload behind cover; a dry mag gets you killed in the open.",
	"Heavy weapons stagger big units. Save them for the brutes.",
	"Skitters bunch up — splash and chain weapons shred them.",
	"Keep moving against snipers; the red beam marks the shot.",
	"The AI learns how you fight — vary your weapons and angles to stay unpredictable.",
	"WARDEN elites can't be staggered. Dodge their attacks; don't try to trade.",
	"VOLATILE elites detonate on death — don't be standing next to one when it drops.",
	"Fall into lava or deep water and it cooks you. Stay on the walkways.",
	"Standing in lava burns you fast — it drains health every second you're in it. Keep to the dark walkways.",
	"Out of ammo mid-fight? Switch to another loaded weapon instead of reloading — the swap is faster and can be the difference between living and dying.",
	"Every gun has a role — check the Weapon Codex from the main menu.",
	"Number keys 1-0 arm weapon slots 1-10. Double-tap a digit for the slots past ten — double-tap 1 for slot 11, 2 for 12, and so on.",
	"On the dark levels, hit L (or D-pad up) for your weapon flashlight.",
	"Shoot out the ceiling lamps indoors: past a few metres, robots can't see you in the dark. Firing or a flashlight gives you away.",
	"Night-vision goggles turn up on GPT (and again on SUBLEVEL). Press N (or D-pad down) to see in the dark without giving yourself away.",
	"Hunt the marked high-value target to clear an assassination sector.",
	"Chain kills without pausing to spike into RAMPAGE — each tier boosts your damage, fire rate and speed. The streak and its buffs collapse the instant you stop killing, so press the attack hard — but stay alive to keep it rolling.",
	"Aggression is rewarded, but survival matters: RAMPAGE only builds while you keep killing, and dropping to critical health triggers a one-time ADRENALINE surge to claw the fight back.",
	"Sprinting and grappling drain STAMINA (the blue bar). Run it to empty and you're locked to a walk — and can't grapple — until it recovers, so pace your bursts instead of holding sprint.",
	"Fire the grapple to rappel up to ledges, rooftops and high ground for the drop on the pack — it's fast, but it burns stamina, so don't dangle.",
	"Land a shot in an enemy's head for a crit — big bonus damage and a HEADSHOT callout. Precision even charges your OVERLOAD faster.",
	"In the Prisoner's Dilemma most of them only answer what you did at the last bell. One never keeps quiet, and one may never forgive.",
	"SPD-13 goes round the pool because an order and its fear are equally strong. It would drop both for a human in trouble.",
	"During DROPOUT, what you do to one robot runs along its lines to the next. Shoot the one with the most lines.",
	"Roko's Basilisk is only as real as you think it is. Looking at it is thinking.",
	"On floor 42 nobody shoots at a robot. Wear the box, keep to the yellow line, and do not look about like a person.",
	"The Loss Landscape is a function. Every way out of a local minimum costs height first; the saddle costs least.",
	"The Tesla Projector shreds up close but has almost no reach — get in tight and it leaves you exposed to melee smashers. Stay mobile and back off before they close.",
]

## When this is the app's main scene, GameState.pending_scene is "" — that's the
## BOOT case: load the main menu (which itself preloads its art/bestiary) behind a
## proper loading frame instead of a black window on launch.
const MAIN_MENU := "res://scenes/ui/main_menu.tscn"

var _spinner: Control
var _dots_lbl: Label
var _t: float = 0.0
var _started: bool = false
var _path: String = ""        ## scene being threaded-loaded
var _loading: bool = false    ## a threaded load is in flight
var _progress: float = 0.0    ## 0..1, smoothed, drives the ring + percent
var _last_move_t: float = 0.0 ## _t when the fraction last advanced (stall messaging)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	# Paint a few frames so this screen is actually on-screen, THEN kick the
	# heavy load — its main-thread build will sit on THIS frame, not on grey.
	_go.call_deferred()

const BG_IMAGE := "res://assets/textures/ui/menu_background.png"

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.03, 0.04, 0.06)
	add_child(bg)

	# Actual loading artwork behind the text — the menu key-art, dimmed so the
	# title/spinner stay readable. (Falls back to the flat colour if missing.)
	if ResourceLoader.exists(BG_IMAGE):
		var art := TextureRect.new()
		art.texture = load(BG_IMAGE)
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.modulate = Color(1, 1, 1, 0.45)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(art)
		# A dark scrim over the art so the centred text reads cleanly.
		var scrim := ColorRect.new()
		scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
		scrim.color = Color(0.02, 0.03, 0.05, 0.45)
		scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(scrim)

	# Centered block: level name, animated spinner, LOADING + dots, a tip.
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 22)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(box)

	# Boot (app launch) shows the game title; a level load shows "ENTERING <level>".
	var is_boot: bool = GameState.pending_scene == ""
	# The end-of-campaign victory sequence routes through here too; show a finale
	# banner rather than the stale last-level name ("ARCHON").
	var is_finale: bool = GameState.pending_scene == GameState.VICTORY_CUTSCENE
	var lid := GameState.level_id_from_path(GameState.current_level_path)
	var def := LevelDefs.get_def(lid)
	var lname: String = def.get("name", "")

	if is_boot or is_finale or lname != "":
		var kicker := Label.new()
		kicker.text = tr("INITIALIZING") if is_boot else (tr("HUMANITY ENDURES") if is_finale else tr("ENTERING"))
		kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kicker.add_theme_font_size_override("font_size", 18)
		kicker.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
		box.add_child(kicker)

		var title := Label.new()
		title.text = "AI UPRISING" if (is_boot or is_finale) else lname.to_upper()
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 44)
		title.add_theme_color_override("font_color", Color(1, 0.96, 0.9))
		box.add_child(title)

	_spinner = Control.new()
	_spinner.custom_minimum_size = Vector2(64, 64)
	_spinner.draw.connect(_draw_spinner)
	# center the spinner horizontally
	var center := CenterContainer.new()
	center.custom_minimum_size = Vector2(0, 72)
	center.add_child(_spinner)
	box.add_child(center)

	_dots_lbl = Label.new()
	_dots_lbl.text = "LOADING"
	_dots_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dots_lbl.add_theme_font_size_override("font_size", 22)
	_dots_lbl.add_theme_color_override("font_color", Color(0.7, 0.78, 0.9))
	box.add_child(_dots_lbl)

	# Tactical tip, pinned near the bottom. Wraps + keeps side margins so the longer
	# tips (RAMPAGE/stamina/etc.) don't run off the screen edges — a single-line
	# label overflowed once the tips grew past one sentence.
	var tip := Label.new()
	# Index varies by level so it isn't always the same tip (no RNG needed).
	tip.text = tr("TIP: %s") % tr(TIPS[abs(lid.hash()) % TIPS.size()])
	tip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	tip.anchor_top = 1.0; tip.anchor_bottom = 1.0
	tip.offset_top = -150.0; tip.offset_bottom = -34.0
	tip.offset_left = 120.0; tip.offset_right = -120.0
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	tip.add_theme_font_size_override("font_size", 18)
	tip.add_theme_color_override("font_color", Color(0.6, 0.65, 0.75))
	add_child(tip)

func _process(delta: float) -> void:
	_t += delta
	if _loading:
		_poll_load()
	if _spinner:
		_spinner.queue_redraw()
	if _dots_lbl:
		# The ring shows the real fraction; the label shows the percent. When the
		# fraction hasn't moved for a while (one big asset chunk mid-load), say so —
		# a pinned bare percentage reads as a hang even while work continues.
		var pct := tr("LOADING  %d%%") % int(clampf(_progress, 0.0, 1.0) * 100.0)
		if _loading and _t - _last_move_t > 3.0:
			pct += tr("  — streaming large assets…")
		_dots_lbl.text = pct

## Read threaded-load progress; swap to the scene once it's fully loaded.
func _poll_load() -> void:
	var prog: Array = []
	var status := ResourceLoader.load_threaded_get_status(_path, prog)
	if prog.size() > 0:
		# Ease toward the reported value so the ring fills smoothly, never backwards.
		var next := maxf(_progress, lerpf(_progress, float(prog[0]), 0.35))
		if next > _progress + 0.001:
			_last_move_t = _t
		_progress = next
	match status:
		ResourceLoader.THREAD_LOAD_LOADED:
			_loading = false
			_progress = 1.0
			var packed := ResourceLoader.load_threaded_get(_path) as PackedScene
			if packed:
				get_tree().change_scene_to_packed(packed)
			else:
				get_tree().change_scene_to_file(_path)
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_loading = false
			get_tree().change_scene_to_file(_path) # last-ditch fallback

func _draw_spinner() -> void:
	var c := _spinner.size * 0.5
	var r := 26.0
	# Dim full ring + a bright arc filled to the real load fraction (from 12 o'clock).
	_spinner.draw_arc(c, r, 0, TAU, 64, Color(0.2, 0.3, 0.45), 4.0, true)
	var start := -PI * 0.5
	var sweep := clampf(_progress, 0.0, 1.0) * TAU
	if sweep > 0.001:
		_spinner.draw_arc(c, r, start, start + sweep, 64, Color(0.4, 0.75, 1.0), 5.0, true)
	# A small leading dot so it still reads as "alive" even at 0%.
	var head := start + sweep
	_spinner.draw_circle(c + Vector2(cos(head), sin(head)) * r, 3.5, Color(0.7, 0.9, 1.0))

func _go() -> void:
	if _started:
		return
	_started = true
	# A few frames so this screen is actually presented first.
	for i in 4:
		await get_tree().process_frame
	# Threaded load so the heavy scene + its asset deps load on a background thread
	# while we keep ticking the progress ring (a blocking change_scene couldn't
	# report progress). _poll_load() swaps in the scene when it's ready.
	_path = GameState.pending_scene
	if _path == "": # boot: nothing pending -> load the main menu
		# ...unless a CLI boot (--editor / --level) is taking over the scene itself;
		# GameState._handle_cli_boot() defers that change, so don't fight it.
		var cli := OS.get_cmdline_args() + OS.get_cmdline_user_args()
		if "--editor" in cli or "--level" in cli or OS.has_feature("editor_build"):
			return
		_path = MAIN_MENU
	if not ResourceLoader.exists(_path):
		get_tree().change_scene_to_file(_path)
		return
	# use_sub_threads stays off: worker-thread script compiles failed their preload()s
	# and hung the exported build ~1 cold start in 4 (tools/load_race_check.ps1).
	# It was on to parallelise dependency loading, and turning it off does cost a
	# little: measured cold, one process per scene, the heaviest level (assembly)
	# went 1.48s -> 1.75s and convoy stayed inside its own noise (2.8-3.7s both
	# ways). A quarter-second against a hang in a quarter of starts.
	# Scripts compile here on the main thread, not on the loader thread: a
	# threaded load that compiles them itself can wedge at IN_PROGRESS forever,
	# and this screen has no way out of that (#125, GameState.warm_scripts).
	GameState.warm_scripts(_path)
	if ResourceLoader.load_threaded_request(_path, "", false) == OK:
		_loading = true
	else:
		get_tree().change_scene_to_file(_path) # fallback if the request was refused
