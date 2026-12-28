# @lat: [[level-system#The Training Loop]]
class_name BoxSet
extends Node3D
## A stage built from boxes in code (DarkHall, SchoolHall, ForgetfulWorld): every drawn box of one
## colour ends up in one mesh per 40 m, and what is solid stands under the
## navigation region, so robots walk round it.

var nav: Node3D
var _batches := {} ## material -> Array of [size, transform]
var _no_shadow := {} ## materials whose boxes the sun shines through (a museum with a glass roof)

static var _mats := {}

static func mat(c: Color, rough: float = 0.7, metallic: float = 0.0, glow: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [c, rough, metallic, glow]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metallic
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = glow
		_mats[key] = m
	return _mats[key]

const WHITE := Color(0.78, 0.8, 0.8)
const FLOOR := Color(0.34, 0.36, 0.38)
const STEEL := Color(0.3, 0.33, 0.37)
const ORANGE := Color(0.95, 0.42, 0.08)
const YELLOW := Color(0.95, 0.76, 0.1)
const DARK := Color(0.1, 0.11, 0.13)

## Drawn only. Every box of one colour ends up in one mesh.
func _draw_box(at: Vector3, size: Vector3, m: Material, turn: Basis = Basis.IDENTITY) -> void:
	if not _batches.has(m):
		_batches[m] = []
	_batches[m].append([size, Transform3D(turn, at)])

## Drawn and solid.
func _solid(at: Vector3, size: Vector3, m: Material, turn: Basis = Basis.IDENTITY) -> StaticBody3D:
	_draw_box(at, size, m, turn)
	return _block(at, size, turn)

func _block(at: Vector3, size: Vector3, turn: Basis = Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.transform = Transform3D(turn, at)
	nav.add_child(body)
	return body

func _flush() -> void:
	for m: Material in _batches:
		# One mesh per 40 m of hall, so the far end is culled when you face away.
		var cells := {}
		for e: Array in _batches[m]:
			var c := int(floor((e[1] as Transform3D).origin.z / 40.0))
			if not cells.has(c):
				cells[c] = SurfaceTool.new()
				(cells[c] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
			var bm := BoxMesh.new()
			bm.size = e[0]
			(cells[c] as SurfaceTool).append_from(bm, 0, e[1])
		for c: int in cells:
			var mi := MeshInstance3D.new()
			mi.mesh = (cells[c] as SurfaceTool).commit()
			mi.material_override = m
			if _no_shadow.has(m):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	_batches.clear()
