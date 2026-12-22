extends Node
## Probe: which lights draw contact shadows (Godot 4.8, GraphicsSettings.KEY_SUN).
## The engine's default is every directional light, and each one costs a
## full-screen pass. In every level: at HIGH only the sun of a level that asks for
## them (env "contact_shadows") has them, at MEDIUM nothing does, and a tier
## change in play switches that sun over. Cutscenes and menus: none.
##   godot --headless --path . --audio-driver Dummy res://tests/contact_shadow_probe.tscn

const LevelIds := preload("res://tests/level_ids.gd")

var _fails := 0
var _checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])

func _done() -> void:
	print("%d checks, %d failed" % [_checks, _fails])
	print("RESULT ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit(1 if _fails else 0)

func _ready() -> void:
	_run.call_deferred()

func _on(root: Node) -> Array:
	return root.find_children("*", "DirectionalLight3D", true, false).filter(
			func(l: DirectionalLight3D) -> bool: return l.shadow_contact_shadows_allow)

func _run() -> void:
	_check("the project has them on", bool(ProjectSettings.get_setting("rendering/lights_and_shadows/contact_shadow/enabled")))
	var was := GraphicsSettings.quality
	var with := []
	var wrong := []
	var mute := []
	for id: String in LevelIds.all():
		GraphicsSettings.quality = GraphicsSettings.Quality.HIGH
		var lvl: Node = load("res://scenes/levels/level_%s.tscn" % id).instantiate()
		add_child(lvl)
		await get_tree().process_frame
		var def: Dictionary = LevelDefs.get_def(id)
		var want := bool(def.get("env", {}).get("contact_shadows", false))
		var on := _on(lvl)
		if on.size() != int(want):
			wrong.append("%s has %d, wants %d" % [id, on.size(), int(want)])
		if want:
			with.append(id)
			GraphicsSettings.quality = GraphicsSettings.Quality.MEDIUM
			GraphicsSettings._apply_shadow_quality()
			if not _on(lvl).is_empty():
				mute.append(id)
			GraphicsSettings.quality = GraphicsSettings.Quality.HIGH
			GraphicsSettings._apply_shadow_quality()
			if _on(lvl).size() != 1:
				mute.append(id + " (back)")
		LevelIds.unload(lvl)
		await get_tree().process_frame
	_check("only the sun of a level that asks has them", wrong.is_empty(), "; ".join(PackedStringArray(wrong)))
	_check("the levels where they showed ask: desert, gemini, grok", with.size() == 3 and with.has("desert") and with.has("gemini") and with.has("grok"), "(%d: %s)" % [with.size(), ", ".join(PackedStringArray(with))])
	_check("a tier change in play switches them", mute.is_empty(), ", ".join(PackedStringArray(mute)))
	GraphicsSettings.quality = was
	var bare := []
	for f: String in _scripts("res://scripts"):
		var src := FileAccess.get_file_as_string(f)
		var n := src.count("DirectionalLight3D.new()")
		if n > src.count("shadow_contact_shadows_allow = "):
			bare.append(f.get_file())
	_check("every directional light made in code says whether it has them", bare.is_empty(), ", ".join(PackedStringArray(bare)))
	_done()

func _scripts(dir: String) -> Array:
	var out := []
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir + "/" + d))
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	return out
