extends Node3D
## A gun on the floor is a gun (Pickup._show_weapon_model): the real model of all 14 and of the two a
## heavy robot drops, without the arms of whoever would hold it and without their round counter, inside
## the glowing ring and in the middle of it.
##   godot --headless --path . --audio-driver Dummy res://tests/floor_gun_probe.tscn

const RING := 0.55 ## the inside of the Torus_ring of weapon_pickup.tscn
var _fails := 0

func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _ready() -> void:
	var guns: Array = GameState.WEAPON_ORDER.duplicate()
	for key in Salvage.TABLE:
		guns.append(Salvage.TABLE[key]["scene"])
	_check(guns.size() >= 16, "%d guns" % guns.size())
	for path: String in guns:
		await _one(path)
	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit(0 if _fails == 0 else 1)

func _one(path: String) -> void:
	var id := path.get_file().get_basename()
	var it := (load("res://scenes/pickups/weapon_pickup.tscn") as PackedScene).instantiate() as Pickup
	it.weapon_scene = load(path)
	it.set_process(false)
	add_child(it)
	for i in 2:
		await get_tree().process_frame
	var ring := it.get_node("Mesh/Glow") as MeshInstance3D
	var gun := it._mesh.find_children("*", "Weapon", true, false)[0] as Weapon
	var glb: String = Weapon.REAL_MODELS[id]["glb"] if Weapon.REAL_MODELS.has(id) else ""
	var real := glb == ""
	for n in gun.find_children("*", "Node3D", true, false):
		if (n as Node3D).scene_file_path == glb and (n as Node3D).is_visible_in_tree():
			real = true
	_check(real, "%-17s is %s" % [id, glb.get_file()])
	var arms := 0
	var out := 0.0
	var box := AABB()
	var first := true
	# In the ring's own space: it lies in x and z there, and y is through it.
	var to_ring := ring.global_transform.affine_inverse()
	for mi: MeshInstance3D in gun.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		if gun.hands and gun.hands.is_ancestor_of(mi):
			arms += 1
			continue
		var b := (to_ring * mi.global_transform) * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
		for c in 8:
			var p := to_ring * mi.global_transform * mi.mesh.get_aabb().get_endpoint(c)
			out = maxf(out, Vector2(p.x, p.z).length())
	var readout := gun.find_child("AmmoReadout", true, false) as Node3D
	_check(arms == 0 and (readout == null or not readout.visible), "%-17s has nobody's arms on it (%d)" % [id, arms])
	var off := Vector2(box.get_center().x, box.get_center().z).length()
	_check(out < RING and off < 0.03, "%-17s is in the ring, %.2f of %.2f m, and %.2f m from its middle" % [id, out, RING, off])
	_check(maxf(box.size.x, box.size.z) > 0.3 and box.size.x > box.size.y, "%-17s lies along it, %.2f x %.2f x %.2f" % [id, box.size.x, box.size.z, box.size.y])
	it.queue_free()
	await get_tree().process_frame
