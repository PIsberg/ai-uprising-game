class_name Pickup
extends Area3D

## SALVAGE: a gun a heavy robot dropped (Salvage.drop_at), armed for one magazine.
enum Kind { HEALTH, AMMO, WEAPON, OVERCLOCK, OVERDRIVE, NIGHT_VISION, SALVAGE }

@export var kind: Kind = Kind.HEALTH
@export var amount: int = 25
@export var weapon_scene: PackedScene ## Used when kind == WEAPON or SALVAGE.

var _taken: bool = false
var _bob_phase: float = 0.0
@onready var _mesh: Node3D = get_node_or_null("Mesh")
@onready var _light: OmniLight3D = get_node_or_null("Light")
var _mesh_home_y: float = 0.0
var _light_base: float = 0.0

func _ready() -> void:
	collision_layer = 32
	collision_mask = 2
	add_to_group("pickup")
	# Goggles already owned this run: nothing to pick up.
	if kind == Kind.NIGHT_VISION and GameState.has_night_vision:
		queue_free()
		return
	body_entered.connect(_on_body_entered)
	_bob_phase = randf() * TAU
	if _mesh:
		_mesh_home_y = _mesh.position.y
	if _light:
		_light_base = _light.light_energy
	if (kind == Kind.WEAPON or kind == Kind.SALVAGE) and weapon_scene:
		_show_weapon_model()
	_add_blob_shadow()

## A soft dark disc under the pickup. Floating items otherwise read as pasted
## onto the floor — this grounds them for almost nothing.
func _add_blob_shadow() -> void:
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.32
	cm.bottom_radius = 0.32
	cm.height = 0.01
	cm.radial_segments = 14
	cm.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0, 0, 0, 0.4)
	cm.material = mat
	disc.mesh = cm
	disc.position = Vector3(0, 0.025, 0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(disc)

## Weapon pickups display the ACTUAL gun hovering inside the glow ring instead
## of the placeholder box: the real weapon scene is instanced (its _ready swaps
## in the imported model), turned side-on so its profile fills the ring, and
## auto-fitted from the same length table the viewmodel uses.
func _show_weapon_model() -> void:
	if _mesh == null or not _mesh is MeshInstance3D:
		return
	(_mesh as MeshInstance3D).mesh = null # drop the placeholder; the ring is a child and stays
	var inst := weapon_scene.instantiate() as Node3D
	# Display only: no heat/cooldown ticking, and tween-driven anims stay off.
	inst.process_mode = Node.PROCESS_MODE_DISABLED
	_mesh.add_child(inst)
	var vm := inst.get_node_or_null("Viewmodel") as Node3D
	if vm:
		vm.position = Vector3.ZERO # undo the first-person framing offset
	# Side-on inside the ring; fitted so long rifles don't poke through it.
	var key := weapon_scene.resource_path.get_file().get_basename()
	var cfg: Dictionary = Weapon.REAL_MODELS.get(key, {})
	var glen: float = cfg.get("len", 0.6)
	var s := minf(1.0, 0.7 / glen)
	inst.rotation.y = PI * 0.5
	inst.scale = Vector3.ONE * s
	# The fitted model spans z in [0.18 - len, 0.18] (rear parked at 0.18), so
	# shift the gun so its midpoint sits at the ring centre.
	var center := Vector3(0, 0.0, 0.18 - glen * 0.5)
	inst.position = -(Basis(Vector3.UP, inst.rotation.y) * center) * s

func _process(delta: float) -> void:
	rotate_y(delta * 1.2)
	_bob_phase += delta * 2.0
	if _mesh:
		_mesh.position.y = _mesh_home_y + sin(_bob_phase) * 0.12
	if _light:
		_light.light_energy = _light_base + sin(_bob_phase * 1.5) * _light_base * 0.3
	_magnet(delta)

const MAGNET_RANGE := 3.4
const MAGNET_KINDS: Array[Kind] = [Kind.HEALTH, Kind.AMMO]

## Supply magnetism: health/ammo drops drift to a nearby player instead of
## demanding a pixel-perfect walk-over mid-firefight. Only combat drops chase —
## weapon racks and powerups are deliberate placements and stay put. Health
## won't chase a full-health player (collection would refuse it and the pack
## would ride their heels forever).
func _magnet(delta: float) -> void:
	if _taken or kind not in MAGNET_KINDS:
		return
	# The nearest player who can use it (health skips a player at full health).
	var p: Node3D = null
	var best := INF
	for c in GameState.living_players():
		if kind == Kind.HEALTH:
			var d = c.get_node_or_null("Damageable")
			if d == null or d.current_health >= d.max_health:
				continue
		var dd := (c as Node3D).global_position.distance_to(global_position)
		if dd < best:
			best = dd
			p = c
	if p == null:
		return
	var to: Vector3 = p.global_position + Vector3.UP * 0.8 - global_position
	var dist := to.length()
	if dist > MAGNET_RANGE or dist < 0.05:
		return
	var speed := lerpf(9.0, 2.5, dist / MAGNET_RANGE) # snappier the closer it gets
	global_position += to / dist * speed * delta

func _on_body_entered(body: Node) -> void:
	if _taken or not body.is_in_group("player"):
		return
	match kind:
		Kind.HEALTH:
			var d := body.get_node_or_null("Damageable")
			if d == null or d.current_health >= d.max_health:
				return # don't waste a full-health pickup
			d.heal(amount)
			if body.has_method("notify_pickup"):
				body.notify_pickup(tr("+%d HEALTH") % amount)
			AudioBus.play_synth_at("pickup_health", global_position, -2.0)
		Kind.AMMO:
			var wm := body.get_node_or_null("Head/Camera3D/WeaponHolder")
			if wm:
				# Top up every weapon's reserve, not just the equipped one, and those a robot has (ToolUse).
				for w in wm.weapons + wm.lent:
					if w and w.has_method("add_ammo"):
						w.add_ammo(amount)
			var got_grenade := false
			var got_vortex := false
			var got_emp := false
			if body.has_method("add_grenade"):
				body.add_grenade(1, 0)   # 0 = Player.GrenadeType.FRAG (plain int avoids a class-load cycle)
				got_grenade = true
				# A vortex charge turns up now and then — rare enough to stay a treat.
				if randf() < 0.3:
					body.add_grenade(1, 1)   # 1 = Player.GrenadeType.VORTEX
					got_vortex = true
				# EMP is the strongest crowd-control but had NO restock path (fixed 2
				# per run) while frags renew freely. Give it a rare trickle so it stays
				# precious but isn't strictly finite. add_grenade clamps to the carry max.
				elif randf() < 0.12:
					body.add_grenade(1, 2)   # 2 = Player.GrenadeType.EMP
					got_emp = true
			if body.has_method("notify_pickup"):
				var extra := ""
				if got_vortex: extra = " · +1 VORTEX"
				elif got_emp: extra = " · +1 EMP"
				elif got_grenade: extra = " · +1 " + tr("GRENADE")
				body.notify_pickup(tr("+%d AMMO") % amount + extra)
			AudioBus.play_synth_at("pickup_ammo", global_position, -2.0)
		Kind.WEAPON:
			if weapon_scene == null:
				return
			var wm := body.get_node_or_null("Head/Camera3D/WeaponHolder")
			if wm and wm.has_method("add_weapon"):
				wm.add_weapon(weapon_scene, true) # equip the shiny new gun
				GameState.unlock_weapon(weapon_scene.resource_path)
			AudioBus.play_synth_at("pickup_health", global_position, 0.0, 0.7)
		Kind.SALVAGE:
			var wm := body.get_node_or_null("Head/Camera3D/WeaponHolder")
			if weapon_scene == null or wm == null or not wm.has_method("take_salvage"):
				return
			var sw: Weapon = wm.take_salvage(weapon_scene)
			if sw and body.has_method("notify_pickup"):
				body.notify_pickup("%s %s · %d" % [tr("SALVAGED"), sw.data.display_name, sw.mag])
			AudioBus.play_synth_at("reload", global_position, 0.0, 0.8)
			GameState.teach_once("salvage", GameState.MECHANIC_HINTS["salvage"])
		Kind.OVERCLOCK:
			GameState.activate_overclock()
			if body.has_method("notify_pickup"):
				body.notify_pickup(tr("⚡ OVERCLOCK — ×%d DAMAGE") % int(GameState.OVERCLOCK_MULT))
			# Triumphant sting: this is a run-the-table moment.
			AudioBus.play_synth_ui("victory", -8.0, 1.4)
		Kind.NIGHT_VISION:
			GameState.grant_night_vision()
			if body.has_method("notify_pickup"):
				body.notify_pickup(tr("◉ NIGHT VISION — [N]"))
			AudioBus.play_synth_ui("combo_up", -6.0, 0.8)
		Kind.OVERDRIVE:
			GameState.activate_overdrive()
			if body.has_method("notify_pickup"):
				body.notify_pickup(tr("🗲 OVERDRIVE — RAPID FIRE + SPEED"))
			AudioBus.play_synth_ui("combo_up", -6.0, 1.2)
	_taken = true
	_collect_pop(_light.light_color if _light else Color(0.6, 0.9, 1.0))
	queue_free()

## A quick expanding ring at the grab point so collecting reads as an event, not
## just a silent vanish. Parented to the level (not the pickup) so it outlives
## the queue_free; tinted to the pickup's own glow.
func _collect_pop(col: Color) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.18; tm.outer_radius = 0.3; tm.rings = 18; tm.ring_segments = 6
	ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r, col.g, col.b, 0.85)
	m.emission_enabled = true; m.emission = col; m.emission_energy_multiplier = 3.0
	ring.material_override = m
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ring)
	ring.global_position = global_position
	ring.rotation.x = PI * 0.5
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3.ONE * 3.2, 0.3).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw.chain().tween_callback(ring.queue_free)
