# @lat: [[levels-act-5#Watermark]]
class_name WaterMirror
extends Node3D
## What the water shows of the robots over it. Every mesh of a robot that is `add`ed is drawn
## once more, upside down (shaders/water_mirror.gdshader), and only where water.gdshader has
## drawn: the water writes 5 into the stencil and this reads it. So there is no second camera,
## and split screen gets it for nothing. The second drawing is no node: nothing that walks a
## robot's meshes (its flash, its hit boxes, the way it dies) finds it.

const SHADER := preload("res://shaders/water_mirror.gdshader")
const REACH := 46.0 ## m from a player at which a robot is still drawn in the water

class Twin:
	var of: Node3D
	var meshes: Array[MeshInstance3D] = []
	var rids: Array[RID] = []
	var truth := 0.0
	var on := true

var level := 0.1 ## m, where the surface is
var images: Dictionary = {} ## robot's id: Twin
var _skins: Dictionary = {} ## material: its watery one

func _exit_tree() -> void:
	for id: int in images.keys():
		_free_image(images[id])
	images.clear()

func has(of: Node3D) -> bool:
	return images.has(of.get_instance_id())

func add(of: Node3D) -> void:
	if has(of):
		return
	var im := Twin.new()
	im.of = of
	var world := get_world_3d().scenario
	for n in of.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var rid := RenderingServer.instance_create2(mi.mesh.get_rid(), world)
		RenderingServer.instance_geometry_set_cast_shadows_setting(rid, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		RenderingServer.instance_set_extra_visibility_margin(rid, 16.0) # it is drawn elsewhere than it stands
		var skin := mi.get_skin_reference()
		if skin != null:
			RenderingServer.instance_attach_skeleton(rid, skin.get_skeleton())
		for i in mi.mesh.get_surface_count():
			RenderingServer.instance_set_surface_override_material(rid, i, _watery(mi.get_active_material(i)).get_rid())
		im.meshes.append(mi)
		im.rids.append(rid)
	images[of.get_instance_id()] = im
	of.tree_exiting.connect(drop.bind(of.get_instance_id()), CONNECT_ONE_SHOT)

func drop(id: int) -> void:
	if images.has(id):
		_free_image(images[id])
		images.erase(id)

## 1: it stands in the water only, and burns brighter there for it.
func mark(of: Node3D, truth: float) -> void:
	if has(of):
		(images[of.get_instance_id()] as Twin).truth = truth

func _free_image(im: Twin) -> void:
	for rid in im.rids:
		RenderingServer.free_rid(rid)

func _process(_delta: float) -> void:
	var eyes := get_tree().get_nodes_in_group("player")
	for id: int in images:
		var im: Twin = images[id]
		if not is_instance_valid(im.of):
			continue
		var near := im.of.is_visible_in_tree() and eyes.any(func(p: Node) -> bool:
			return (p as Node3D).global_position.distance_to(im.of.global_position) < REACH)
		if not near and not im.on:
			continue
		im.on = near
		for i in im.rids.size():
			var mi := im.meshes[i]
			var seen := near and is_instance_valid(mi) and mi.is_visible_in_tree()
			RenderingServer.instance_set_visible(im.rids[i], seen)
			if seen:
				RenderingServer.instance_set_transform(im.rids[i], mi.global_transform)
				RenderingServer.instance_geometry_set_shader_parameter(im.rids[i], &"level", level)
				RenderingServer.instance_geometry_set_shader_parameter(im.rids[i], &"truth", im.truth)

func _watery(from: Material) -> ShaderMaterial:
	if _skins.has(from):
		return _skins[from]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.render_priority = 100
	var worn := from as ShaderMaterial # a robot's own skin (damaged_robot.gdshader), or one like it
	if worn != null:
		var col: Variant = worn.get_shader_parameter("albedo_color")
		if col is Color:
			m.set_shader_parameter("colour", col)
		var tex: Variant = worn.get_shader_parameter("albedo_tex")
		if tex is Texture2D:
			m.set_shader_parameter("skin", tex)
	var b := from as BaseMaterial3D
	if b != null:
		m.set_shader_parameter("colour", b.albedo_color)
		if b.albedo_texture != null:
			m.set_shader_parameter("skin", b.albedo_texture)
		if b.emission_enabled:
			m.set_shader_parameter("glow_colour", b.emission)
			m.set_shader_parameter("glow_by", clampf(b.emission_energy_multiplier, 0.0, 1.2))
			if b.emission_texture != null:
				m.set_shader_parameter("glow", b.emission_texture)
	_skins[from] = m
	return m
