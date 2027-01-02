extends Control
## On-screen marker over the objective: a diamond + distance when visible, or an
## edge arrow pointing toward it when off-screen / behind the camera.
## What is in group `urgent` (a loudspeaker that counts down) gets a red arrow of its own
## for as long as it is out of the picture, with the words in its meta `urgent`.

@export var color: Color = Color(0.4, 1.0, 0.55, 0.92)
const FONT_SIZE := 15
const URGENT := Color(1.0, 0.32, 0.22, 0.95)
var _font: Font

func _ready() -> void:
	_font = ThemeDB.fallback_font

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for a in urgent_arrows(cam):
		_arrow(a["at"], a["dir"], URGENT)
		_label(a["at"] - a["dir"] * 26.0 + Vector2(0, 26), a["text"], URGENT)
	var objs := get_tree().get_nodes_in_group("objective")
	if objs.is_empty():
		return
	var player := GameState.primary_player() # stage 3 gives each HUD its own player
	# Point at the NEAREST objective, not objs[0]: with several live goals (two
	# pumps, a task plus the exit portal) first-in-group is whichever happened
	# to register first, so the marker could send you across the map while the
	# actual next step sat beside you. Nearest is what a player reads as "the"
	# objective; the radar still plots every blip.
	var obj := objs[0] as Node3D
	if player:
		var best := INF
		for o in objs:
			if o is Node3D:
				var d: float = (o as Node3D).global_position.distance_to(player.global_position)
				if d < best:
					best = d
					obj = o
	if obj == null:
		return
	var wp := obj.global_position + Vector3.UP * 1.6
	var dist := 0.0
	if player:
		dist = player.global_position.distance_to(obj.global_position)
	var p := _placed(cam, wp)
	if p["seen"]:
		_diamond(p["at"], 9.0)
		_label(p["at"] + Vector2(0, 30), marker_text(dist))
	else:
		_arrow(p["at"], p["dir"])
		_label(p["at"] - p["dir"] * 26.0 + Vector2(0, 26), "%dm" % int(dist))

## Where `wp` is drawn: {"seen", "at"}, and out of the picture {"dir"} too, the way the arrow at
## `at` points.
func _placed(cam: Camera3D, wp: Vector3) -> Dictionary:
	var center := size * 0.5
	var behind := cam.is_position_behind(wp)
	# unproject is in viewport-render pixels; scale to this Control's space.
	var vp_size := get_viewport().get_visible_rect().size
	var sp := cam.unproject_position(wp)
	if vp_size.x > 0.0 and vp_size.y > 0.0:
		sp = sp * (size / vp_size)
	if not behind and sp.x >= 0.0 and sp.x <= size.x and sp.y >= 0.0 and sp.y <= size.y:
		return {"seen": true, "at": sp}
	var dir := sp - center
	if behind:
		dir = -dir
	if dir.length() < 1.0:
		dir = Vector2(0, -1)
	dir = dir.normalized()
	return {"seen": false, "at": center + dir * (minf(size.x, size.y) * 0.42), "dir": dir}

func urgent_arrows(cam: Camera3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in get_tree().get_nodes_in_group("urgent"):
		if n is Node3D:
			var p := _placed(cam, (n as Node3D).global_position)
			if not p["seen"]:
				out.append({"at": p["at"], "dir": p["dir"], "text": String(n.get_meta("urgent", ""))})
	return out

func _diamond(p: Vector2, r: float) -> void:
	var pts := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
	draw_colored_polygon(pts, color)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0, 0.6), 1.5)

func _arrow(p: Vector2, dir: Vector2, col := color) -> void:
	var perp := dir.orthogonal()
	draw_colored_polygon(PackedVector2Array([p + dir * 14.0, p - dir * 9.0 + perp * 9.0, p - dir * 9.0 - perp * 9.0]), col)

static func marker_text(dist: float) -> String:
	return "%s  %dm" % [TranslationServer.translate("OBJECTIVE"), int(dist)]

## Where a label with its middle at p goes: as wide as its words are, and on the screen. It had
## 92 px, which is less than OBJECTIVE and a number: the "m" and the second digit were cut off.
func label_box(p: Vector2, text: String) -> Rect2:
	var w := ceilf(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x) + 2.0
	return Rect2(clampf(p.x - w * 0.5, 4.0, maxf(4.0, size.x - w - 4.0)), p.y, w, FONT_SIZE)

func _label(p: Vector2, text: String, col := color) -> void:
	if _font == null:
		return
	var box := label_box(p, text)
	draw_string(_font, box.position, text, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, FONT_SIZE, col)
