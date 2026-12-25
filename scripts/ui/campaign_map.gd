# @lat: [[meta-systems#Campaign Map]]
extends Control
## Campaign map: a holographic tactical screen of the whole campaign as a winding
## chain of nodes — a strike route across rogue-AI territory. Cleared sectors glow
## green, the next objective pulses cyan, locked sectors stay dark, and boss
## sectors are flagged red with a skull and the boss's name. Click any reached
## sector to drop in.
##
## Background grid + connecting route + boss rings are painted in _draw (under the
## node buttons, which are children). Reached via the main menu.

const GRID := 56.0
const NODE_R := 30.0
const COL_BG := Color(0.035, 0.05, 0.08)
const COL_GRID := Color(0.16, 0.5, 0.6, 0.10)
const COL_DONE := Color(0.35, 1.0, 0.55)
const COL_NOW := Color(0.35, 0.85, 1.0)
const COL_LOCK := Color(0.30, 0.34, 0.40)
const COL_BOSS := Color(1.0, 0.32, 0.26)

var _nodes: Array = []        # [{idx, id, path, title, boss, chapter, pos, btn}]
var _frontier: int = 0        # furthest unlocked campaign index
var _time: float = 0.0
var _act_labels: Array = []   # one header Label per chapter
var _hover_idx: int = -1      # node the mouse is over (-1 = none)
var _sel: int = 0             # keyboard/controller cursor (persistent)
var _ping_t: float = 0.0      # 0..1 expanding-ring animation when a node is hovered
var _intel: PanelContainer    # right-hand "sector intel" readout
var _intel_title: Label
var _intel_act: Label
var _intel_body: Label
var _motes: Array = []   # drifting holographic dust [{p, v, r, a}]
# TRANSFER LEARNING: another level's rule to play the cleared sector by (RuleBook).
var _rule := ""               # the one picked for the sector the intel shows ("" = its own only)
var _rule_for: int = -1       # that sector
var _rule_box: VBoxContainer
var _rule_row: HFlowContainer
var _rule_text: Label
var _rule_go: Button

## Per-act accent colours for the route bands + act headers.
const ACT_COLORS := [Color(0.45, 0.8, 1.0), Color(0.7, 0.95, 0.45),
	Color(1.0, 0.72, 0.4), Color(1.0, 0.4, 0.55), Color(0.7, 0.6, 1.0)]

func _act_color(ci: int) -> Color:
	return ACT_COLORS[ci % ACT_COLORS.size()] if ci >= 0 else Color(0.4, 0.5, 0.6)

func _campaign() -> Array:
	return GameState.campaign()

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Reflect the saved run so the map shows real progress and launching a sector
	# continues that run (arsenal, score, upgrades intact).
	if GameState.has_save():
		GameState.load_progress()
	_frontier = clampi(GameState.max_level_reached, 0, _campaign().size() - 1)
	_build()
	_init_motes()
	resized.connect(_relayout)
	_relayout.call_deferred()
	# Start the keyboard cursor on the current objective and brief it.
	_sel = _frontier
	_set_intel.call_deferred(_sel)

func _build() -> void:
	# Title.
	var title := Label.new()
	title.text = "CAMPAIGN MAP — OPERATION BLACKOUT"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.7, 0.95, 1.0))
	title.position = Vector2(60, 36)
	add_child(title)
	var sub := Label.new()
	sub.text = "Trace the uprising to its source. Red sectors are guarded by a boss.   ◂ ▸ / D-pad: select · Enter / A: deploy · Esc: back"
	sub.add_theme_color_override("font_color", Color(0.55, 0.7, 0.8))
	sub.position = Vector2(62, 80)
	add_child(sub)

	# One node per campaign level.
	for i in _campaign().size():
		var path: String = _campaign()[i]
		var id := GameState.level_id_from_path(path)
		var d := {
			"idx": i, "id": id, "path": path,
			"title": LevelDefs.level_title(id),
			"boss": LevelDefs.level_is_boss(id),
			"chapter": LevelDefs.chapter_index_of(id),
			"hazard": LevelDefs.level_hazard(id),
			"pos": Vector2.ZERO, "btn": null,
		}
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.toggle_mode = false
		btn.pressed.connect(_on_node_pressed.bind(i))
		btn.mouse_entered.connect(_hover_node.bind(i))
		btn.mouse_exited.connect(_unhover_node.bind(i))
		add_child(btn)
		d["btn"] = btn
		# Name + boss caption under the node.
		var lbl := Label.new()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 13)
		btn.set_meta("label", lbl)
		add_child(lbl)
		_nodes.append(d)

	# Act / chapter header labels (positioned in _relayout above each act's start).
	for ci in LevelDefs.CHAPTERS.size():
		var al := Label.new()
		al.text = tr(LevelDefs.chapter_name(ci))
		al.add_theme_font_size_override("font_size", 16)
		al.add_theme_color_override("font_color", _act_color(ci))
		al.visible = false
		add_child(al)
		_act_labels.append(al)

	# Back button.
	var back := Button.new()
	back.text = "◀  BACK"
	back.custom_minimum_size = Vector2(160, 44)
	back.focus_mode = Control.FOCUS_NONE  # never swallow Enter from the cursor deploy
	back.pressed.connect(_on_back)
	back.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	back.position = Vector2(60, -64)
	back.name = "BackBtn"
	add_child(back)

	_build_intel()

## Right-hand holographic readout: hover any sector to pull its intel — hostiles,
## objective, your best rank — turning the map into a tactical briefing you read,
## not just a row of buttons.
func _build_intel() -> void:
	_intel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.1, 0.14, 0.82)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.3, 0.7, 0.85, 0.7)
	sb.set_content_margin_all(16)
	_intel.add_theme_stylebox_override("panel", sb)
	_intel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_intel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_intel.add_child(vb)
	_intel_title = Label.new()
	_intel_title.add_theme_font_size_override("font_size", 22)
	_intel_title.add_theme_color_override("font_color", Color(0.7, 0.95, 1.0))
	_intel_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_intel_title)
	_intel_act = Label.new()
	_intel_act.add_theme_font_size_override("font_size", 13)
	vb.add_child(_intel_act)
	var sep := HSeparator.new()
	vb.add_child(sep)
	_build_rules(vb)
	_intel_body = Label.new()
	_intel_body.add_theme_font_size_override("font_size", 14)
	_intel_body.add_theme_color_override("font_color", Color(0.78, 0.9, 0.96))
	_intel_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_intel_body)
	_set_intel(-1)

## TRANSFER LEARNING: a cleared sector can be played again by another level's rule. A button for
## each it takes, what the picked one does, and a way in for whoever holds a mouse.
func _build_rules(into: VBoxContainer) -> void:
	_rule_box = VBoxContainer.new()
	_rule_box.name = "Rules"
	_rule_box.add_theme_constant_override("separation", 5)
	into.add_child(_rule_box)
	var head := Label.new()
	head.text = "TRANSFER LEARNING: play it by another level's rule  [T] / (Y)"
	head.add_theme_font_size_override("font_size", 13)
	head.add_theme_color_override("font_color", Color(1.0, 0.82, 0.38))
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rule_box.add_child(head)
	_rule_row = HFlowContainer.new()
	_rule_box.add_child(_rule_row)
	_rule_text = Label.new()
	_rule_text.add_theme_font_size_override("font_size", 13)
	_rule_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rule_box.add_child(_rule_text)
	_rule_go = Button.new()
	_rule_go.text = "DEPLOY  ▸"
	_rule_go.focus_mode = Control.FOCUS_NONE
	_rule_go.pressed.connect(func() -> void: _on_node_pressed(_rule_for))
	_rule_box.add_child(_rule_go)
	_rule_box.add_child(HSeparator.new())

## The rules sector i can be played by: none until it is cleared.
func rules_of(i: int) -> Array:
	if i < 0 or i >= _nodes.size():
		return []
	var id: String = _nodes[i]["id"]
	var cleared: bool = i < _frontier or (i == _frontier and GameState.level_bests.has(id))
	return RuleBook.takes(id) if cleared else []

func _show_rules(i: int) -> void:
	if i != _rule_for:
		_rule = ""
		_rule_for = i
	var rules := rules_of(i)
	_rule_box.visible = not rules.is_empty()
	for b in _rule_row.get_children():
		_rule_row.remove_child(b)
		b.queue_free()
	if rules.is_empty():
		return
	var done: Array = GameState.level_transfers.get(_nodes[i]["id"], [])
	for kind: String in rules:
		var b := Button.new()
		b.name = kind
		b.toggle_mode = true
		b.button_pressed = kind == _rule
		b.focus_mode = Control.FOCUS_NONE
		b.text = ("✓ " if kind in done else "") + tr(RuleBook.KINDS[kind]["level"])
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.add_theme_font_size_override("font_size", 13)
		var col: Color = RuleBook.KINDS[kind]["color"]
		b.add_theme_color_override("font_color", col.lightened(0.35))
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.pressed.connect(func() -> void: _pick_rule("" if _rule == kind else kind))
		_rule_row.add_child(b)
	_rule_text.visible = _rule != ""
	_rule_go.visible = _rule != ""
	if _rule != "":
		_rule_text.text = tr(RuleBook.lent_text(_rule)) + ("" if _rule in done else "  " + tr("+%d the first time.") % GameState.TRANSFER_BONUS)

func _pick_rule(kind: String) -> void:
	_rule = kind
	_show_rules(_rule_for)

## The next of them, and after the last the sector's own again.
func _next_rule() -> void:
	var rules := rules_of(_rule_for)
	if rules.is_empty():
		AudioBus.play_synth_ui("ui_deny", -6.0)
		return
	var at := rules.find(_rule) + 1
	_pick_rule(rules[at] if at < rules.size() else "")
	AudioBus.play_synth_ui("broadcast_blip", -14.0, 1.7)

## Snake the nodes across the screen and size/colour each by its state.
func _relayout() -> void:
	var sz := size
	if sz.x < 100.0:
		sz = get_viewport_rect().size
	var cols := 5
	var rows := int(ceil(float(_nodes.size()) / float(cols)))
	# Reserve a right-hand strip for the intel panel (when the screen is wide
	# enough); the serpentine route packs into the space that's left.
	var intel_w := 320.0 if sz.x > 1100.0 else 0.0
	var left := 150.0
	var right := sz.x - 150.0 - intel_w
	var top := 190.0
	var bottom := sz.y - 150.0
	if _intel:
		if intel_w > 0.0:
			_intel.visible = true
			_intel.position = Vector2(sz.x - intel_w - 20.0, top)
			_intel.size = Vector2(intel_w, bottom - top)
		else:
			_intel.visible = false
	var col_step := (right - left) / float(cols - 1)
	var row_step := (bottom - top) / float(maxi(rows - 1, 1))
	for d in _nodes:
		var i: int = d["idx"]
		var row := i / cols
		var col := i % cols
		if row % 2 == 1:
			col = cols - 1 - col   # serpentine
		var pos := Vector2(left + col * col_step, top + row * row_step)
		d["pos"] = pos
		var r := NODE_R * (1.35 if d["boss"] else 1.0)
		var btn: Button = d["btn"]
		btn.size = Vector2(r * 2, r * 2)
		btn.position = pos - Vector2(r, r)
		btn.disabled = i > _frontier
		_style_node(d)
		var lbl: Label = btn.get_meta("label")
		lbl.size = Vector2(220, 40)
		lbl.position = pos + Vector2(-110, r + 6)
		var locked: bool = i > _frontier
		# Boss sectors are flagged even while classified — you can see the threat
		# ahead, just not the sector's name.
		var name_txt: String = tr("█ CLASSIFIED") if locked else "%d. %s" % [i + 1, d["title"]]
		if d["boss"]:
			name_txt += "\n☠ " + tr("BOSS")
		# Hazard tag as TEXT (not just the colour ring) so the warning reads for
		# colourblind players too.
		var hz: Dictionary = d["hazard"]
		if not locked and hz.get("hazard", false):
			name_txt += "\n⚠ " + tr(String(hz["tag"]))
		# Show your best rank on cleared sectors — the S-rank chase, visible.
		if not locked:
			var best: String = str(GameState.level_bests.get(d["id"], ""))
			if best != "":
				name_txt += "   ★ %s" % best
		lbl.text = name_txt
		lbl.add_theme_color_override("font_color",
			COL_BOSS if d["boss"] else (COL_LOCK if locked else Color(0.82, 0.92, 1.0)))
	_layout_act_headers()
	queue_redraw()

## Place each act header above the first node of that act.
func _layout_act_headers() -> void:
	for ci in _act_labels.size():
		var al: Label = _act_labels[ci]
		var first = null
		for d in _nodes:
			if d["chapter"] == ci:
				first = d
				break
		if first == null:
			al.visible = false
			continue
		al.visible = true
		al.size = Vector2(260, 24)
		al.position = (first["pos"] as Vector2) + Vector2(-40, -NODE_R - 30.0)

## Colour a node's button by progress state.
func _style_node(d: Dictionary) -> void:
	var i: int = d["idx"]
	var btn: Button = d["btn"]
	var locked: bool = i > _frontier
	var base: Color
	if d["boss"]:
		base = COL_BOSS          # bosses are red whether cleared, current, or locked
	elif locked:
		base = COL_LOCK
	elif i < _frontier:
		base = COL_DONE
	else:
		base = COL_NOW
	var r := btn.size.x * 0.5
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(base.r, base.g, base.b, 0.18 if locked else 0.30)
		sb.set_corner_radius_all(int(r))
		sb.set_border_width_all(3)
		sb.border_color = base if state != "hover" else base.lightened(0.3)
		if state == "hover":
			sb.bg_color = Color(base.r, base.g, base.b, 0.5)
		btn.add_theme_stylebox_override(state, sb)
	btn.add_theme_color_override("font_color", Color(1, 1, 1))
	btn.add_theme_font_size_override("font_size", 20 if d["boss"] else 18)
	# Boss glyph always shows; other locked sectors hide their number behind a lock.
	btn.text = "☠" if d["boss"] else ("🔒" if locked else str(i + 1))

## Seed a field of slow holographic dust motes that drift up the screen — ambient
## motion so the map reads as a live tactical display, not a static diagram.
func _init_motes() -> void:
	var vp := get_viewport_rect().size
	_motes.clear()
	for i in 64:
		_motes.append({
			"p": Vector2(randf() * vp.x, randf() * vp.y),
			"v": Vector2(randf_range(-5.0, 5.0), randf_range(-26.0, -9.0)), # drift upward
			"r": randf_range(0.7, 2.1),
			"a": randf_range(0.05, 0.22),
		})

func _update_motes(delta: float) -> void:
	var vp := size if size.x > 100.0 else get_viewport_rect().size
	for m in _motes:
		m["p"] += m["v"] * delta
		if m["p"].y < -4.0:
			m["p"] = Vector2(randf() * vp.x, vp.y + 4.0) # wrap to the bottom
		if m["p"].x < -4.0:
			m["p"].x = vp.x + 4.0
		elif m["p"].x > vp.x + 4.0:
			m["p"].x = -4.0

func _process(delta: float) -> void:
	_time += delta
	_update_motes(delta)
	_ping_t = minf(1.0, _ping_t + delta * 2.2)
	# Pulse the current objective so the eye lands on "play next".
	if _frontier < _nodes.size():
		var d: Dictionary = _nodes[_frontier]
		var btn: Button = d["btn"]
		if is_instance_valid(btn):
			btn.modulate = Color(1, 1, 1, 0.7 + 0.3 * sin(_time * 4.0))
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COL_BG)
	# Faint tech grid.
	var x := 0.0
	while x < size.x:
		draw_line(Vector2(x, 0), Vector2(x, size.y), COL_GRID, 1.0)
		x += GRID
	var y := 0.0
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), COL_GRID, 1.0)
		y += GRID
	# Drifting holographic dust — ambient motion behind the route.
	for m in _motes:
		draw_circle(m["p"], m["r"], Color(0.45, 0.8, 1.0, m["a"]))
	# Route between consecutive sectors, coloured by progress.
	for i in range(1, _nodes.size()):
		var a: Vector2 = _nodes[i - 1]["pos"]
		var b: Vector2 = _nodes[i]["pos"]
		var reached: bool = i <= _frontier
		# Route is banded by act colour (so chapters read at a glance), dimmed when
		# the sector is still locked.
		var col := _act_color(_nodes[i]["chapter"])
		col.a = 0.85 if reached else 0.3
		# Glow underlay + crisp line; reached segments flow with a dashed pulse.
		draw_line(a, b, Color(col.r, col.g, col.b, col.a * 0.25), 9.0)
		draw_line(a, b, col, 3.0)
		if reached:
			var t: float = fmod(_time * 0.35 + i * 0.13, 1.0)
			draw_circle(a.lerp(b, t), 4.0, COL_DONE)
	# Boss sectors get a pulsing warning ring.
	for d in _nodes:
		if not d["boss"]:
			continue
		var locked: bool = d["idx"] > _frontier
		var rr := NODE_R * 1.35 + 8.0 + (2.0 * sin(_time * 3.0) if not locked else 0.0)
		draw_arc(d["pos"], rr, 0.0, TAU, 40, Color(COL_BOSS.r, COL_BOSS.g, COL_BOSS.b, 0.4 if locked else 0.75), 2.0)
	# Hazard sectors (lava / water) get a pulsing themed warning ring + chevrons, so
	# the dangerous terrain reads at a glance on the route.
	for d in _nodes:
		var hz: Dictionary = d["hazard"]
		if not hz.get("hazard", false):
			continue
		var locked: bool = d["idx"] > _frontier
		var hc: Color = hz["color"]
		var br := NODE_R * (1.35 if d["boss"] else 1.0)
		var rr := br + 5.0 + (1.6 * sin(_time * 2.4 + d["idx"]) if not locked else 0.0)
		draw_arc(d["pos"], rr, 0.0, TAU, 32, Color(hc.r, hc.g, hc.b, 0.45 if locked else 0.8), 2.0)
		# Four little warning chevrons spinning slowly around the ring.
		if not locked:
			for q in 4:
				var a0 := _time * 0.8 + q * (TAU / 4.0)
				draw_arc(d["pos"], rr + 4.0, a0 - 0.18, a0 + 0.18, 6, Color(hc.r, hc.g, hc.b, 0.9), 2.5)

	# A light under each cleared sector for every rule it takes: lit when it was cleared by it.
	for d in _nodes:
		var rules := rules_of(d["idx"])
		var won: Array = GameState.level_transfers.get(d["id"], [])
		for k in rules.size():
			var r2 := NODE_R * (1.35 if d["boss"] else 1.0) + 2.0
			var a1 := PI * 0.5 + (k - (rules.size() - 1) * 0.5) * -0.34
			var at: Vector2 = d["pos"] + Vector2(cos(a1), sin(a1)) * r2
			var c: Color = RuleBook.KINDS[rules[k]]["color"]
			draw_circle(at, 5.0, COL_BG)
			if rules[k] in won:
				draw_circle(at, 4.0, c)
			else:
				draw_arc(at, 3.5, 0.0, TAU, 12, Color(c.r, c.g, c.b, 0.55), 1.2)

	# --- hologram juice ---
	# A scanline band sweeping down the screen (CRT/holo read).
	var sy := fmod(_time * 95.0, size.y + 160.0) - 80.0
	draw_rect(Rect2(0, sy - 34, size.x, 68), Color(0.3, 0.7, 0.95, 0.025))
	draw_line(Vector2(0, sy), Vector2(size.x, sy), Color(0.45, 0.85, 1.0, 0.10), 2.0)
	# "Deploy ready" rotating corner brackets around the current objective.
	if _frontier < _nodes.size():
		var fp: Vector2 = _nodes[_frontier]["pos"]
		var fr := NODE_R * (1.35 if _nodes[_frontier]["boss"] else 1.0) + 12.0
		for q in 4:
			var b0 := _time * 1.4 + q * (TAU / 4.0)
			draw_arc(fp, fr, b0 + 0.12, b0 + 0.62, 8, Color(0.45, 0.95, 1.0, 0.85), 3.0)
	# Expanding ping ring + intel connector on the ACTIVE sector (mouse or cursor).
	var act := _active()
	if act >= 0 and act < _nodes.size():
		var hp: Vector2 = _nodes[act]["pos"]
		var hr := lerpf(NODE_R * 1.1, NODE_R * 2.7, _ping_t)
		draw_arc(hp, hr, 0.0, TAU, 36, Color(0.55, 0.92, 1.0, (1.0 - _ping_t) * 0.6), 2.0)
		if _intel and _intel.visible:
			draw_line(hp, Vector2(_intel.position.x, hp.y), Color(0.4, 0.8, 0.95, 0.25), 1.5)
	# Steady selection reticle (corner brackets) on the keyboard/controller cursor.
	if _sel >= 0 and _sel < _nodes.size():
		var sp: Vector2 = _nodes[_sel]["pos"]
		var sr := NODE_R * (1.35 if _nodes[_sel]["boss"] else 1.0) + 9.0
		var col := Color(0.95, 1.0, 1.0, 0.9)
		for q in 4:
			var c0 := q * (TAU / 4.0) + PI / 4.0
			draw_arc(sp, sr, c0 - 0.32, c0 + 0.32, 8, col, 2.5)

func _hover_node(i: int) -> void:
	_hover_idx = i
	_sel = i                 # keep the keyboard cursor in step with the mouse
	_ping_t = 0.0
	_set_intel(i) # the hover tick is the theme's

func _unhover_node(i: int) -> void:
	if _hover_idx == i:
		_hover_idx = -1
		_set_intel(_sel)     # fall back to the keyboard selection, not blank

## The sector currently driving the intel/ping — mouse hover wins, else the cursor.
func _active() -> int:
	return _hover_idx if _hover_idx >= 0 else _sel

## Keyboard + controller navigation: arrows / D-pad move the cursor along the
## strike route, Enter / A deploys, Esc / B backs out.
func _unhandled_input(event: InputEvent) -> void:
	# Mark handled BEFORE acting: _on_back / deploy change the scene, which frees
	# this node — touching get_viewport() afterward then crashes on a null viewport.
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()
	elif _asks_rule(event):
		get_viewport().set_input_as_handled()
		_next_rule()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_on_node_pressed(_sel)
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("ui_down"):
		get_viewport().set_input_as_handled()
		_move_sel(1)
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_up"):
		get_viewport().set_input_as_handled()
		_move_sel(-1)

func _asks_rule(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_T
	return event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_Y

func _move_sel(d: int) -> void:
	if _nodes.is_empty():
		return
	_sel = clampi(_sel + d, 0, _nodes.size() - 1)
	_hover_idx = -1          # keyboard takes the wheel from the mouse
	_ping_t = 0.0
	_set_intel(_sel)
	AudioBus.play_synth_ui("broadcast_blip", -14.0, 1.5)

## Fill the intel panel for sector i (or the idle prompt when i == -1).
func _set_intel(i: int) -> void:
	if _intel_title == null:
		return
	_show_rules(i)
	if i < 0 or i >= _nodes.size():
		_intel_title.text = "SECTOR INTEL"
		_intel_act.text = ""
		_intel_body.text = "%s\n\n%s" % [tr("Hover a sector to pull its threat assessment."), tr("Click any reached sector to deploy. Red sectors are boss-held.")]
		return
	var d: Dictionary = _nodes[i]
	var locked: bool = i > _frontier
	var ci: int = d["chapter"]
	_intel_act.text = LevelDefs.chapter_name(ci)
	_intel_act.add_theme_color_override("font_color", _act_color(ci))
	if locked:
		_intel_title.text = "█ CLASSIFIED"
		_intel_title.add_theme_color_override("font_color", COL_LOCK)
		var threat := "\n" + tr("☠ BOSS-HELD SECTOR") if d["boss"] else ""
		if (d["hazard"] as Dictionary).get("hazard", false):
			threat += "\n" + tr("⚠ HAZARDOUS TERRAIN DETECTED")
		_intel_body.text = "%s%s\n\n%s" % [tr("Status: 🔒 LOCKED"), threat, tr("Threat assessment classified. Push the front line here to reveal hostiles and objective.")]
		return
	_intel_title.text = "%d. %s" % [i + 1, d["title"]]
	_intel_title.add_theme_color_override("font_color", COL_BOSS if d["boss"] else Color(0.7, 0.95, 1.0))
	var def: Dictionary = LevelDefs.get_def(d["id"])
	var status: String = tr("▶ CURRENT OBJECTIVE") if i == _frontier else tr("✓ CLEARED")
	var lines := tr("Status: %s") % status
	if d["boss"]:
		lines += "\n" + tr("☠ BOSS SECTOR")
	var hz: Dictionary = d["hazard"]
	if hz.get("hazard", false):
		lines += "\n" + tr("⚠ TERRAIN: %s") % tr(hz["label"])
	var obj: String = String(def.get("objective", ""))
	if obj != "":
		lines += "\n\n%s:\n%s" % [tr("Objective"), tr(obj)]
	var n_total := 0
	for e in def.get("enemies", []):
		n_total += int((e as Dictionary).get("count", 1))
	lines += "\n\n" + tr("Hostiles (%d):") % n_total + "\n" + _hostiles_of(d["id"])
	var best: String = str(GameState.level_bests.get(d["id"], ""))
	lines += "\n\n" + tr("Best rank: %s") % ("★ %s" % best if best != "" else "—")
	lines += board_text(GameState.level_board(d["id"]))
	_intel_body.text = lines

## The sector's personal board (GameState.record_run) under the best rank:
## "#1  91  S  HARD  02:34" per run, best first; "" when no run is on it.
static func board_text(board: Array) -> String:
	if board.is_empty():
		return ""
	var out := "\n" + TranslationServer.translate("Your top runs:")
	for i in board.size():
		var r: Dictionary = board[i]
		var t := int(r.get("time", 0.0))
		out += "\n  #%d  %d  %s  %s  %02d:%02d" % [i + 1, roundi(float(r.get("points", 0.0))),
				str(r.get("grade", "")), TranslationServer.translate(str(r.get("diff", ""))), t / 60, t % 60]
	return out

## A readable hostile roster for a sector: unique enemy types → codex names.
func _hostiles_of(id: String) -> String:
	var def: Dictionary = LevelDefs.get_def(id)
	var seen := {}
	var names: Array = []
	for e in def.get("enemies", []):
		var t := String((e as Dictionary).get("type", ""))
		if t == "" or seen.has(t):
			continue
		seen[t] = true
		names.append(String(EnemyCodex.get_entry(t).get("name", t.to_upper())) if EnemyCodex.has(t) else t.to_upper())
	if names.is_empty():
		return tr("No hostile signatures.")
	if names.size() > 8:
		names = names.slice(0, 8)
		names.append("…")
	return ", ".join(names)

func _on_node_pressed(i: int) -> void:
	if i > _frontier:
		AudioBus.play_synth_ui("ui_deny", -6.0)
		return
	AudioBus.play_synth_ui("pickup_health", -6.0, 1.4)
	GameState.go_to_level(_campaign()[i], false, _rule if i == _rule_for else "")

func _on_back() -> void:
	AudioBus.play_synth_ui("ui_back", -8.0)
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
