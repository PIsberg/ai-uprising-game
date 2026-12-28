# @lat: [[enemies#Head Tracking]]
class_name RobotModel
extends Node3D
## Drives an imported (glTF/FBX) animated robot model for an EnemyBase parent.
## Sits on the "Model" wrapper node (so EnemyBase's flinch/stagger nudges still
## work) with the imported scene instanced underneath. Reads the parent's state,
## velocity and recoil each tick, so enemy scripts don't have to drive
## animations themselves:
##   - blends Idle <-> Walk by ground speed (walk anim speed scales with it)
##   - fires the attack clip on the recoil spike every weapon discharge causes
##   - plays the hit-reaction clip while the parent is staggered
##   - freezes the pose on death so the topple reads as a dead wreck
## Quaternius FBX mechs import with no texture; `texture` rebuilds their
## material. `tint` recolors textured glTF models (e.g. the red seeker).

@export var texture: Texture2D ## Albedo for FBX imports that lose their texture.
@export var tint: Color = Color.WHITE ## Multiplies the model's albedo (variant recolor).
@export var menace_glow: float = 1.0 ## Scales the red damage-blink flare (0 disables).
@export var menace_color: Color = Color(1.0, 0.16, 0.1)
## Optional glowing optic: a bright emissive iris mounted at each EyeLight. It
## reads as a live machine, but on most models the solid sphere looked like a
## stray "orange ball" floating on the chassis, so it's OFF by default now —
## the EyeLight still casts its coloured glow. Opt a specific enemy back in by
## setting eye_glow > 0 on its RobotModel. Scan-pulses gently; fades on death.
@export var eye_glow: float = 0.0
@export var eye_energy: float = 5.5 ## Base emission of the optic iris.
@export var eye_radius: float = 0.0 ## Iris radius; 0 = auto from model size.
@export var anim_idle: String = "Idle"
@export var anim_walk: String = "Walk" ## Empty for hovering enemies with no gait.
@export var anim_attack: String = "" ## Played as a one-shot on each weapon discharge.
@export var anim_stagger: String = "" ## Hit-reaction clip while the parent is staggered.
@export var walk_speed_scale: float = 1.4 ## Walk clip speed at full ground speed.
## Run clip for bursts past the walk (a sprint, a scoot): played instead of the
## walk at `run_speed` m/s and up, its rate scaled to the ground speed, so the
## legs keep up instead of the walk cycle skating. Empty = walk at any speed.
@export var anim_run: String = ""
@export var run_speed: float = 0.0
@export var lean_max: float = 0.14 ## Max forward/back lean (radians) from movement.
@export var bank_max: float = 0.22 ## Max roll into lateral movement (radians). Flyers auto-bank harder.
## Auto-fit: when > 0, the imported mesh is scaled at runtime so its height is
## this many metres and stood on the floor (feet at y=0), regardless of the
## model's authored scale/pivot. Lets enemy scenes drop in any model without
## hand-tuning a transform. 0 = use the Mesh node's authored transform as-is.
@export var fit_height: float = 0.0
@export var fit_yaw_deg: float = 0.0 ## Yaw applied after fitting (180 if the model faces +Z).
@export var fit_ground: bool = true ## Stand feet on the floor; false = center vertically (flyers).
## Bolt-on parts that ride the rig's bones and are moved by the enemy's script
## (BodyKit). Not for a fitted model (`fit_height`): the parts are modelled
## against the authored transform.
@export var kit: PackedScene
@export var hide_bones: PackedStringArray = [] ## Stock parts to fold away (BoneHideModifier).

var body_kit: BodyKit ## `kit` once mounted, null without one.

var _anim: AnimationPlayer
var _parent: EnemyBase
var _prev_recoil: float = 0.0
var _menace_light: OmniLight3D
var _glow_mats: Array[Material] = []
## Lamps built into the model (an emissive material in the GLB: the HOWITZER's
## optics, the REAPER's eye slits, the GUNSLINGER's furnace): kept lit as
## authored, never tinted or used for the flare, and faded with the wreck.
var _lamp_mats: Array[BaseMaterial3D] = []
var _blink_tween: Tween
var _eye_mats: Array[StandardMaterial3D] = [] ## Always-on optic irises (scan-pulse, death-fade).
var _eye_tween: Tween
# Velocity-driven lean/bank applied to the imported mesh (composed under its
# base flip/scale so it never fights EnemyBase's flinch on the Model node).
var _mesh: Node3D
var _mesh_base: Transform3D
var _lean_pitch: float = 0.0
var _lean_roll: float = 0.0
var _no_gait := false ## no walk clip: banks like an aircraft while airborne
const FLYER_BANK := 2.6 ## bank_max multiplier for an airborne model without a gait
const FLYER_LEAN := 1.5 ## lean_max multiplier, likewise
# Head tracking (skinned rigs with a head bone): the eased (pitch, yaw) look the
# HeadTrackModifier turns into bone poses. Null on rigid models.
var _look_mod: HeadTrackModifier
var _look := Vector2.ZERO
var _arm_w := 0.0 # eased gun-arm aim weight (HeadTrackModifier.arm_weight)
const LOOK_RATE := 6.0 ## Ease toward a target (1/s).
const LOOK_RELAX := 2.5 ## Ease back to rest once there is nothing to watch.

func _ready() -> void:
	add_to_group("robot_models")
	_parent = get_parent() as EnemyBase
	_anim = find_child("AnimationPlayer", true, false) as AnimationPlayer
	_hide_stock_parts()
	if kit and _parent:
		body_kit = BodyKit.mount(self, _parent, kit, _anim, anim_idle)
	_apply_materials()
	if fit_height <= 0.0:
		_build_menace_glow() # fitted models build it once fitted (_apply_fit)
	_build_eye_optics()
	# The imported model node we lean/bank (the direct child holding the rig).
	for c in get_children():
		if c is Node3D and not (c is AnimationPlayer):
			_mesh = c
			_mesh_base = (c as Node3D).transform
			break
	# Auto-fit: size + stand the model at runtime. Deferred so any rig's bones have
	# posed (skinned meshes need their posed bounds, not the rest-frame transform).
	if fit_height > 0.0 and _mesh:
		_mesh.visible = false
		_apply_fit.call_deferred()
	elif _mesh:
		# Already sized in the .tscn: no refit, but still clamp the (skinned) cull
		# AABBs so the model frustum-culls instead of always drawing.
		_clamp_after_pose.call_deferred()
	_build_head_track()
	# A model with no walk gait may be a flyer, but many are static meshes on
	# the ground (DOG, RONIN, HOWITZER, SERVER...): _apply_lean banks it like
	# an aircraft only while its body is off the floor (#276).
	_no_gait = anim_walk == ""
	if _anim == null:
		if _mesh == null:
			set_physics_process(false) # nothing to drive
		return
	for n in [anim_idle, anim_walk, anim_run]:
		if n != "" and _anim.has_animation(n):
			_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	if _anim.has_animation(anim_idle):
		_anim.play(anim_idle)

func _hide_stock_parts() -> void:
	var sk := find_child("Skeleton3D", true, false) as Skeleton3D
	if hide_bones.is_empty() or sk == null:
		return
	var h := BoneHideModifier.new()
	h.name = "HideStock"
	h.bones = hide_bones
	sk.add_child(h)

## Scale the imported mesh so it stands `fit_height` metres tall, centred on
## x/z, feet on the floor (or vertically centred for flyers), then yaw it. The
## fitted transform becomes the lean/bank base so movement tilt composes on top.
func _apply_fit() -> void:
	if _mesh == null:
		return
	_mesh.transform = Transform3D.IDENTITY
	# Skinned models report a misleading rest-pose mesh AABB — measure the POSED
	# skeleton instead (after the idle clip has had a few frames to pose it).
	var skel := _mesh.find_child("Skeleton3D", true, false) as Skeleton3D
	var ab := AABB()
	var first := true
	if skel and skel.get_bone_count() > 0:
		for i in 3:
			await get_tree().process_frame
		if not is_instance_valid(_mesh):
			return
		var inv_s := _mesh.global_transform.affine_inverse()
		for b in skel.get_bone_count():
			var p: Vector3 = inv_s * (skel.global_transform * skel.get_bone_global_pose(b)).origin
			if first:
				ab = AABB(p, Vector3.ZERO); first = false
			else:
				ab = ab.expand(p)
		ab = ab.grow(ab.size.length() * 0.06) # bones sit inside the mesh skin
	else:
		var meshes: Array[MeshInstance3D] = _collect_meshes(_mesh)
		var inv := _mesh.global_transform.affine_inverse()
		for mi in meshes:
			if mi.mesh == null:
				continue
			var part: AABB = inv * (mi.global_transform * mi.mesh.get_aabb())
			if first:
				ab = part; first = false
			else:
				ab = ab.merge(part)
	if first:
		_mesh.visible = true
		_build_menace_glow()
		return
	var h := ab.size.y
	if h > 0.0001:
		var s := fit_height / h
		var c := ab.get_center()
		# Centre the chassis on x/z (feet on the floor for ground units). The centre
		# offset must be carried through the SAME scale+yaw basis, or the recentring
		# won't cancel: a model with an off-origin pivot (e.g. Sketchfab exports nest
		# a big translate) yawed 180° would otherwise land ~2*offset away.
		var basis := Basis.from_euler(Vector3(0, deg_to_rad(fit_yaw_deg), 0)).scaled(Vector3(s, s, s))
		var rc := basis * c # scaled + yawed centre
		var oy := -ab.position.y * s if fit_ground else -rc.y
		_mesh.transform = Transform3D(basis, Vector3(-rc.x, oy, -rc.z))
	_mesh_base = _mesh.transform
	# Now that the real posed bounds are known, pin each sub-mesh's culling box to
	# the model (see _clamp_cull_aabbs). `ab` is in pre-fit _mesh-local space.
	var parent := _mesh.get_parent() as Node3D
	if parent:
		_clamp_cull_aabbs(parent.global_transform * (_mesh.transform * ab))
	_mesh.visible = true
	# Sized off the fitted model: measured before the fit, the flare sat at the
	# unscaled import's height (3.2 m clamp on the ronin's 2.35 m frame).
	_build_menace_glow()

## Shift the fitted model so `point` (in this node's frame) lands on the
## body's axis, `y` up. The fit centres the model's BOX, which hangs a robot
## that is mostly blade held out to one side (the WHIRLWIND: a core with two
## long blades in one fist) a metre off its collision sphere; a rig that
## swings the blades about that fist calls this once, before it takes its
## parts, so the core sits on the body and the lean composes on the shifted
## base. The culling boxes are in each mesh's own frame, so they follow.
func recentre(point: Vector3, y: float) -> void:
	if _mesh == null:
		return
	_mesh.transform.origin -= Vector3(point.x, point.y - y, point.z)
	_mesh_base = _mesh.transform

## Pin every sub-mesh's culling AABB to the model's real bounds. Imported skinned
## meshes carry a huge counter-scale in their instance transform (the rig scales
## verts back down), so their world AABB spans hundreds of metres and they NEVER
## frustum-cull — they keep drawing and casting sun-shadows off-screen / behind
## the camera. `world_box` is the model's true world-space extent; each sub-mesh's
## custom_aabb is set to that box expressed in the mesh's own local space.
func _clamp_cull_aabbs(world_box: AABB) -> void:
	if _mesh == null or not is_instance_valid(_mesh) or world_box.size == Vector3.ZERO:
		return
	world_box = world_box.grow(maxf(0.6, world_box.size.length() * 0.1)) # margin for wide anims
	for mi in _collect_meshes(_mesh):
		mi.custom_aabb = mi.global_transform.affine_inverse() * world_box

## Non-fit models (already sized in their .tscn) skip _apply_fit, so clamp their
## cull AABBs here once the idle clip has posed the rig. Measures the posed
## skeleton in WORLD space (bone origins, grown to skin), or falls back to the
## static mesh AABBs when there's no rig.
func _clamp_after_pose() -> void:
	if _mesh == null or not is_instance_valid(_mesh):
		return
	for i in 3:
		if not is_inside_tree(): # taken out of the level before it was posed
			return
		await get_tree().process_frame
	if not is_instance_valid(_mesh) or not is_inside_tree():
		return
	var skel := _mesh.find_child("Skeleton3D", true, false) as Skeleton3D
	var ab := AABB()
	var first := true
	if skel and skel.get_bone_count() > 0:
		for b in skel.get_bone_count():
			var p: Vector3 = (skel.global_transform * skel.get_bone_global_pose(b)).origin
			if first:
				ab = AABB(p, Vector3.ZERO); first = false
			else:
				ab = ab.expand(p)
		ab = ab.grow(maxf(0.4, ab.size.length() * 0.1)) # bones sit inside the skin
	else:
		for mi in _collect_meshes(_mesh):
			if mi.mesh == null:
				continue
			var w: AABB = mi.global_transform * mi.mesh.get_aabb()
			# Skip a mesh whose own world AABB is already absurd (the skinned-scale
			# case) — a bone rig would've been used; here we just have static parts.
			if first:
				ab = w; first = false
			else:
				ab = ab.merge(w)
	if not first:
		_clamp_cull_aabbs(ab)

## Manual override hook for enemy specials (e.g. the sniper's charge-up).
func play_named(anim_name: String, blend: float = 0.2) -> void:
	if _anim and _anim.has_animation(anim_name):
		_anim.play(anim_name, blend)

var _hold_clip: String = ""
## Game seconds left on the held clip, counted down per physics tick: a
## wall-clock deadline expired during a frame stall (an on-demand synth sound
## right after the clip started), cutting the clip with no game time passing.
var _hold_left: float = 0.0

## Play a clip once and keep idle/walk off it for its length at `speed`
## (play_named's clip is taken back by locomotion on the next physics tick).
## `from` starts it that many clip seconds in (the RAVAGER plays its Jump
## clip's crouch through the wind-up, then the rest from the take-off).
func play_oneshot(anim_name: String, blend: float = 0.12, speed: float = 1.0, from: float = 0.0) -> void:
	if _anim == null or not _anim.has_animation(anim_name):
		return
	_anim.speed_scale = 1.0
	_anim.play(anim_name, blend, speed)
	if from > 0.0:
		_anim.seek(from, true)
	_hold_clip = anim_name
	_hold_left = maxf(_anim.get_animation(anim_name).length - from, 0.0) / maxf(speed, 0.01)

## Let locomotion take the held clip back on the next physics tick (the
## SPIDER lands out of its Hanging clip, stops looking when it moves again).
func release_hold() -> void:
	_hold_clip = ""
	_hold_left = 0.0

## Play a one-shot and stay on its last frame until release_hold: a pose the
## clip ends in (the MENDER's Charging ends on a narrowed iris, held through
## the beam). A finished non-looping clip keeps its last pose; the hold is
## then recognised by the player's assigned clip, since the current one is
## cleared when it stops.
func hold_pose(anim_name: String, blend: float = 0.12) -> void:
	play_oneshot(anim_name, blend)
	if _hold_clip == anim_name:
		_hold_left = INF

## play_oneshot stretched (or squeezed) so the clip (from `from` on) lasts
## `seconds`: a 0.33 s crouch clip played over a 1.3 s charge, a jump clip
## over the whole leap.
func play_oneshot_over(anim_name: String, seconds: float, blend: float = 0.12, from: float = 0.0) -> void:
	if _anim == null or not _anim.has_animation(anim_name):
		return
	var left := maxf(_anim.get_animation(anim_name).length - from, 0.01)
	play_oneshot(anim_name, blend, left / maxf(seconds, 0.05), from)

func update_advanced_materials() -> void:
	_glow_mats.clear()
	_lamp_mats.clear()
	for mi in _collect_meshes(self):
		mi.material_override = null
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				mi.set_surface_override_material(s, null)
	_apply_materials()
	if body_kit:
		body_kit.forget_lamps()

func _apply_materials() -> void:
	var use_triplanar := bool(GraphicsSettings.get("robot_triplanar_enabled"))
	# Nothing to restyle: the imported materials stand, but lamps still register
	# so they fade with the wreck.
	var restyle := not (texture == null and tint == Color.WHITE and menace_glow <= 0.0 and not use_triplanar)
	
	for mi in _collect_meshes(self):
		if texture != null:
			if use_triplanar:
				var sm := ShaderMaterial.new()
				sm.shader = preload("res://shaders/damaged_robot.gdshader")
				sm.set_shader_parameter("albedo_color", tint)
				sm.set_shader_parameter("albedo_tex", texture)
				sm.set_shader_parameter("metallic", 0.25)
				sm.set_shader_parameter("roughness", 0.65)
				sm.set_shader_parameter("menace_color", menace_color)
				sm.set_shader_parameter("menace_blink", 0.0)
				_glow_mats.append(sm)
				mi.material_override = sm
			else:
				var mat := StandardMaterial3D.new()
				mat.albedo_texture = texture
				mat.albedo_color = tint
				mat.metallic = 0.25
				mat.roughness = 0.65
				_add_readability_rim(mat)
				_add_menace_emission(mat, texture)
				mi.material_override = mat
		elif mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				var m := mi.mesh.surface_get_material(s)
				if m is BaseMaterial3D and _is_lamp(m):
					# A lamp the model was built with. The flare below would set
					# its emission to the flare colour at zero energy, and the
					# triplanar shader has no emission at all: either way it went
					# dark (tests/authored_glow_probe). A copy, so the death fade
					# leaves the imported resource alone.
					var lamp := m.duplicate() as BaseMaterial3D
					_lamp_mats.append(lamp)
					mi.set_surface_override_material(s, lamp)
				elif m is BaseMaterial3D and restyle:
					if use_triplanar:
						var sm := ShaderMaterial.new()
						sm.shader = preload("res://shaders/damaged_robot.gdshader")
						sm.set_shader_parameter("albedo_color", m.albedo_color * tint)
						sm.set_shader_parameter("albedo_tex", m.albedo_texture)
						sm.set_shader_parameter("metallic", m.metallic)
						sm.set_shader_parameter("roughness", m.roughness)
						if m.normal_enabled and m.normal_texture != null:
							sm.set_shader_parameter("use_normal_map", true)
							sm.set_shader_parameter("normal_tex", m.normal_texture)
							sm.set_shader_parameter("normal_scale", m.normal_scale)
						sm.set_shader_parameter("menace_color", menace_color)
						sm.set_shader_parameter("menace_blink", 0.0)
						_glow_mats.append(sm)
						mi.set_surface_override_material(s, sm)
					else:
						var dup := m.duplicate() as BaseMaterial3D
						dup.albedo_color = dup.albedo_color * tint
						_add_readability_rim(dup)
						_add_menace_emission(dup, dup.albedo_texture)
						mi.set_surface_override_material(s, dup)

## An imported material that is a lamp: emission on, with energy, a colour
## that is not black and no emission map. A flat emissive colour marks a part
## as a light (an optic, a reactor core); an emission map on a downloaded model
## lights panels across the whole skin, and the roster's look was tuned with
## those dark, so they stay on the flare path. Checked in gpt (#566, A/B in one
## process): keeping the imported material on the five robots with emission maps
## (ENFORCER, TERMINATOR, WHIRLWIND, OPTIC, ORB) adds two knee glints on the
## ENFORCER and a redder OPTIC lens, and loses the triplanar shading and the
## readability rim, so the ENFORCER reads darker. The ORB's chevrons are in its
## colour map and glow either way.
static func _is_lamp(m: BaseMaterial3D) -> bool:
	return m.emission_enabled and m.emission_energy_multiplier > 0.0 		and m.emission.get_luminance() > 0.05 and m.emission_texture == null

## Robots read as neutral machines until hit: the red emission channel is
## prepared on every material here but stays dark — `damage_blink()` flares it.
## The albedo doubles as the emission mask, so panel highlights flare while
## recesses stay dark instead of the whole body glowing like a toy.
## A subtle physical rim so an enemy's silhouette catches scene light and reads
## as a threat against any background (the StandardMaterial3D tiers; the triplanar
## shader does the same via RIM). Neutral — it's edge readability, not a glow.
func _add_readability_rim(mat: BaseMaterial3D) -> void:
	mat.rim_enabled = true
	mat.rim = 0.32
	mat.rim_tint = 0.25

func _add_menace_emission(mat: BaseMaterial3D, mask: Texture2D) -> void:
	if menace_glow <= 0.0:
		return
	mat.emission_enabled = true
	mat.emission = menace_color
	mat.emission_texture = mask # null is fine: a flat, fainter flare tint
	mat.emission_energy_multiplier = 0.0
	_glow_mats.append(mat)

## A core light for the damage flare — dark until hit, sized off the model's
## silhouette so it sits mid-torso on any chassis.
func _build_menace_glow() -> void:
	if menace_glow <= 0.0:
		return
	# Measured against the enemy body's collision (the parent) when there is
	# one: the bloat check needs it, and the light sits over the body's feet.
	var body := get_parent() as Node3D if get_parent() is CollisionObject3D else self
	var top := RobotModel.body_top(body, _collect_meshes(self)) + (body.global_position.y - global_position.y)
	_menace_light = OmniLight3D.new()
	_menace_light.light_color = menace_color
	_menace_light.light_energy = 0.0
	_menace_light.omni_range = 6.0
	_menace_light.shadow_enabled = false
	_menace_light.position = Vector3(0, clampf(top * 0.55, 0.8, 3.2), 0)
	# Hidden until a hit flares it: even a zero-energy omni is a live light the
	# clustered renderer carries — ~1 per enemy adds up on busy levels.
	_menace_light.visible = false
	add_child(_menace_light)

## Mounts a bright emissive iris at every EyeLight so the optic visibly glows in
## normal play (the EyeLight only lit the surroundings before). Colour follows
## the light, so each enemy keeps its identity (red sentries, green mender). The
## irises scan-pulse in sync and drain on death via _extinguish().
func _build_eye_optics() -> void:
	if eye_glow <= 0.0:
		return
	var root := get_parent()
	if root == null:
		return
	var r := eye_radius
	if r <= 0.0:
		var span := 0.6
		for mi in _collect_meshes(self):
			if mi.mesh:
				var ab: AABB = mi.mesh.get_aabb()
				span = maxf(span, maxf(ab.size.x, ab.size.y))
		r = clampf(span * 0.06, 0.05, 0.16)
	# Below HIGH the OmniLight pool each optic throws on surroundings is culled
	# (one live light per enemy is real clustering cost); the emissive iris —
	# the part you actually see — stays on every tier.
	var gs := get_node_or_null("/root/GraphicsSettings")
	var keep_light_pools: bool = gs == null or not gs.has_method("tier") \
			or gs.tier() >= 2
	for light in _find_eye_lights(root):
		var col: Color = light.light_color
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = eye_energy * eye_glow
		var iris := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 12
		sm.rings = 6
		sm.material = mat
		iris.mesh = sm
		iris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Sibling of the light (NOT a child): hiding the light must not hide
		# the iris. Same parent transform, so it still tracks the optic.
		iris.transform = light.transform
		light.get_parent().add_child(iris)
		if not keep_light_pools:
			light.visible = false
		_eye_mats.append(mat)
	if _eye_mats.is_empty():
		return
	_eye_tween = create_tween().set_loops()
	_eye_tween.tween_method(_set_eye_pulse, 0.78, 1.12, 1.3) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_eye_tween.tween_method(_set_eye_pulse, 1.12, 0.78, 1.3) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

## Its optics in another colour (a robot that is not in the fight, DayShift); transparent
## gives them their own back.
func tint_eyes(tint: Color) -> void:
	for m in _eye_mats:
		if not m.has_meta("own"):
			m.set_meta("own", m.emission)
		var c: Color = m.get_meta("own") if tint.a == 0.0 else tint
		m.emission = c
		m.albedo_color = c

func _set_eye_pulse(f: float) -> void:
	for m in _eye_mats:
		m.emission_energy_multiplier = eye_energy * eye_glow * f

func _find_eye_lights(n: Node) -> Array[OmniLight3D]:
	var out: Array[OmniLight3D] = []
	for c in n.get_children():
		if c is OmniLight3D and c.name == "EyeLight":
			out.append(c)
		out.append_array(_find_eye_lights(c))
	return out

## Red damage blink: the ember sheen and core light flare up on a hit and die
## back down — pain you can read at a glance, without a constant red tint.
func damage_blink() -> void:
	if menace_glow <= 0.0:
		return
	if _blink_tween and _blink_tween.is_valid():
		_blink_tween.kill()
	
	for m in _glow_mats:
		if m is ShaderMaterial:
			m.set_shader_parameter("menace_blink", 2.4 * menace_glow)
		else:
			m.emission_energy_multiplier = 2.4 * menace_glow
			
	if _menace_light:
		_menace_light.visible = true
		_menace_light.light_energy = 3.0 * menace_glow

	_blink_tween = create_tween().set_parallel(true)
	for m in _glow_mats:
		if m is ShaderMaterial:
			_blink_tween.tween_method(
				func(v: float): m.set_shader_parameter("menace_blink", v),
				2.4 * menace_glow, 0.0, 0.28)
		else:
			_blink_tween.tween_property(m, "emission_energy_multiplier", 0.0, 0.28)
			
	if _menace_light:
		_blink_tween.tween_property(_menace_light, "light_energy", 0.0, 0.28)
		_blink_tween.chain().tween_callback(func(): _menace_light.visible = false)

## Cuts the red damage flare at once instead of letting it fade over 0.28 s.
## KillFx's electrocution calls it: an HDR red flare under the blue shock skin
## reads purple.
func quench_glow() -> void:
	if _blink_tween and _blink_tween.is_valid():
		_blink_tween.kill()
	for m in _glow_mats:
		if m is ShaderMaterial:
			m.set_shader_parameter("menace_blink", 0.0)
		else:
			m.emission_energy_multiplier = 0.0
	if _menace_light:
		_menace_light.light_energy = 0.0
		_menace_light.visible = false

## Power-down on death: the core light dies and the ember sheen drains so the
## topple reads as a dark wreck, not a still-live machine.
func _extinguish() -> void:
	if body_kit:
		body_kit.douse()
	if _eye_tween and _eye_tween.is_valid():
		_eye_tween.kill()
	for em in _eye_mats:
		create_tween().tween_property(em, "emission_energy_multiplier", 0.0, 0.8)
	for lm in _lamp_mats:
		create_tween().tween_property(lm, "emission_energy_multiplier", 0.0, 0.8)
	if _menace_light:
		var mt := create_tween()
		mt.tween_property(_menace_light, "light_energy", 0.0, 0.7)
		mt.tween_callback(func(): _menace_light.visible = false)
	for m in _glow_mats:
		if m is ShaderMaterial:
			create_tween().tween_method(
				func(v: float): m.set_shader_parameter("menace_blink", v),
				float(m.get_shader_parameter("menace_blink")), 0.0, 0.9)
		else:
			create_tween().tween_property(m, "emission_energy_multiplier", 0.0, 0.9)

## Mount a HeadTrackModifier on the rig's skeleton when it has a head bone.
func _build_head_track() -> void:
	if _mesh == null or _parent == null:
		return
	var sk := _mesh.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null or HeadTrackModifier.chain_for(sk).is_empty():
		return
	_mount_track(sk)

func _mount_track(sk: Skeleton3D) -> void:
	_look_mod = HeadTrackModifier.new()
	_look_mod.name = "HeadTrack"
	_look_mod.body = _parent
	_look_mod.active = false
	_look_mod._chain = HeadTrackModifier.chain_for(sk)
	sk.add_child(_look_mod)

## The muzzle rides bone `tip` (EnemyBase.muzzle_on_bone): follow its rendered
## pose and, when `aim`, swing that gun or arm onto the target while fighting.
## Mounts the modifier on head-less rigs (the SNIPER's twin guns) too.
func add_gun(sk: Skeleton3D, tip: int, offset: Vector3, aim: bool) -> void:
	if sk == null or tip < 0:
		return
	if _look_mod == null:
		_mount_track(sk)
	_look_mod.add_gun(tip, offset, aim)

## Where a robot looks at its target: a player's eyes, a robot's chest.
static func aim_height(t: Node3D) -> float:
	if t.is_in_group("player"):
		return 1.5
	return 1.0 if t is CharacterBody3D else 0.0

## Ease the look toward the target while the robot is fighting (alert, chasing,
## attacking, not EMP'd or jailbroken), back to rest otherwise. The head turns
## ahead of the body, which only yaws at turn_speed and never pitches.
func _update_look(delta: float) -> void:
	if _look_mod == null:
		return
	var want := Vector2.ZERO
	var rate := LOOK_RELAX
	var arm_want := 0.0
	var t := _parent.target
	if is_instance_valid(t) and _parent._emp_t <= 0.0 and _parent.state in [
			EnemyBase.State.ALERT, EnemyBase.State.CHASE, EnemyBase.State.ATTACK]:
		_look_mod.aim_point = t.global_position + Vector3.UP * aim_height(t)
		arm_want = 1.0
		var sk := _look_mod.get_skeleton()
		var idx: int = _look_mod._chain[-1]["idx"] if not _look_mod._chain.is_empty() else -1
		var eye := _parent.global_position + Vector3.UP * 1.2
		if sk and idx >= 0:
			eye = (sk.global_transform * sk.get_bone_global_pose(idx)).origin
		var to := _parent.global_transform.basis.orthonormalized().inverse() \
			* (t.global_position + Vector3.UP * aim_height(t) - eye)
		if to.length_squared() > 0.01:
			var yaw := clampf(atan2(-to.x, -to.z), -deg_to_rad(HeadTrackModifier.MAX_YAW_DEG),
				deg_to_rad(HeadTrackModifier.MAX_YAW_DEG))
			var pitch := clampf(atan2(to.y, Vector2(to.x, to.z).length()),
				-deg_to_rad(HeadTrackModifier.MAX_PITCH_DOWN_DEG), deg_to_rad(HeadTrackModifier.MAX_PITCH_UP_DEG))
			want = Vector2(pitch, yaw)
			rate = LOOK_RATE
	_look = _look.lerp(want, 1.0 - exp(-rate * delta))
	var resting := want == Vector2.ZERO and _look.length() < 0.003
	if resting:
		_look = Vector2.ZERO
	if _look_mod.has_arms():
		_arm_w = lerpf(_arm_w, arm_want, 1.0 - exp(-(LOOK_RATE if arm_want > 0.0 else LOOK_RELAX) * delta))
		if arm_want == 0.0 and _arm_w < 0.003:
			_arm_w = 0.0
		resting = resting and _arm_w == 0.0
	_look_mod.look = _look
	_look_mod.arm_weight = _arm_w
	_look_mod.active = not resting

## Bank/lean the chassis into its movement: tilt forward when advancing, roll
## into lateral motion. Flyers bank hard (aircraft), walkers lean subtly — sells
## momentum and makes the whole roster read as alive instead of sliding.
func _apply_lean(delta: float) -> void:
	if _mesh == null or _parent == null:
		return
	var lv := _parent.global_transform.basis.inverse() * _parent.velocity
	var spd := maxf(_parent.move_speed, 1.0)
	var fwd := clampf(-lv.z / spd, -1.0, 1.0) # +1 advancing (forward is -Z)
	var lat := clampf(lv.x / spd, -1.0, 1.0)  # +1 strafing right
	var t := clampf(8.0 * delta, 0.0, 1.0)
	var air := _no_gait and not _parent.is_on_floor()
	_lean_pitch = lerpf(_lean_pitch, fwd * lean_max * (FLYER_LEAN if air else 1.0), t)
	# Battle-damage list: a mauled machine sits off-true (grows with the
	# parent's damage_heat), so "nearly wrecked" reads at a glance even between
	# hits — and a listing chassis mid-frenzy-charge sells the desperation.
	var list := 0.0
	if "damage_heat" in _parent:
		list = _parent.damage_heat * 0.09
	_lean_roll = lerpf(_lean_roll, -lat * bank_max * (FLYER_BANK if air else 1.0) + list, t)
	var sway := Groove.now.sway(_parent) if Groove.now != null else Vector2.ZERO # lean, lift
	_mesh.transform = Transform3D(
		_mesh_base.basis * Basis.from_euler(Vector3(_lean_pitch, 0.0, _lean_roll + sway.x)),
		_mesh_base.origin + Vector3.UP * sway.y)

## Height of a robot's top above `body`'s feet, from the AABBs of `meshes`.
## Several skinned Quaternius GLBs (gunner, hunter, raptor, ravager, hive,
## deepfake, warmech, overfitter) report a bind-pose AABB 50-230x the body, which
## floated weak cores, damage flares and <think> traces in mid-air. A top more
## than BLOAT_LIMIT x the top of `body`'s collision shapes is one of those, and
## the collision top stands in for it. Legit models reach 2.65x (the shark
## swims above its hitbox). tests/body_top_probe.
const BLOAT_LIMIT := 3.0
static func body_top(body: Node3D, meshes: Array) -> float:
	var top := 0.0
	for m in meshes:
		if not is_instance_valid(m):
			continue # casting a freed mesh raises before any later validity check could run
		var mi := m as MeshInstance3D
		if mi and mi.mesh:
			var box: AABB = mi.global_transform * mi.mesh.get_aabb()
			top = maxf(top, box.end.y - body.global_position.y)
	var col := 0.0
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape:
			var cb: AABB = (c as CollisionShape3D).global_transform * (c as CollisionShape3D).shape.get_debug_mesh().get_aabb()
			col = maxf(col, cb.end.y - body.global_position.y)
	if col > 0.0 and top > col * BLOAT_LIMIT:
		return col
	return top

func _collect_meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_collect_meshes(c))
	return out

func _physics_process(delta: float) -> void:
	if _parent == null:
		return
	if _parent.hp:
		var hr := clampf(_parent.hp.current_health / maxf(_parent.hp.max_health, 1.0), 0.0, 1.0)
		for m in _glow_mats:
			if m is ShaderMaterial:
				m.set_shader_parameter("health_ratio", hr)
				
	if _parent.state == EnemyBase.State.DEAD:
		if _anim:
			_anim.pause()
		_extinguish()
		if _look_mod:
			_look_mod.active = false
		set_physics_process(false)
		return
	_apply_lean(delta)
	_update_look(delta)
	if _anim == null:
		return
	# Weapon discharge -> attack one-shot (recoil spikes to 1 on every shot).
	# A special clip held by play_oneshot (a rake, a charge, a leap) outranks
	# the routine per-shot attack clip; a stagger still interrupts it.
	_hold_left = maxf(0.0, _hold_left - delta)
	var holding := _hold_clip != "" and _hold_left > 0.0 and (_anim.current_animation == _hold_clip \
		or (is_inf(_hold_left) and _anim.assigned_animation == _hold_clip))
	if anim_attack != "" and not holding and _parent.recoil > 0.9 and _prev_recoil <= 0.9 \
			and _anim.has_animation(anim_attack):
		_anim.play(anim_attack, 0.12)
	_prev_recoil = _parent.recoil
	# Staggered -> hit-reaction clip.
	if anim_stagger != "" and _parent.state == EnemyBase.State.STAGGER \
			and _anim.current_animation != anim_stagger and _anim.has_animation(anim_stagger):
		_anim.play(anim_stagger, 0.1)
	# Let one-shots (attack/stagger) finish before locomotion takes back over.
	if _anim.is_playing() and (_anim.current_animation == anim_attack
			or _anim.current_animation == anim_stagger):
		return
	if holding:
		return
	# Locomotion: idle <-> walk by ground speed.
	var speed := Vector2(_parent.velocity.x, _parent.velocity.z).length()
	var norm := clampf(speed / maxf(_parent.move_speed, 0.01), 0.0, 1.0)
	if anim_run != "" and run_speed > 0.0 and speed >= run_speed and _anim.has_animation(anim_run):
		if _anim.current_animation != anim_run:
			_anim.play(anim_run, 0.2)
		_anim.speed_scale = clampf(speed / run_speed, 0.8, 1.8)
	elif norm > 0.15 and anim_walk != "" and _anim.has_animation(anim_walk):
		if _anim.current_animation != anim_walk:
			_anim.play(anim_walk, 0.25)
		_anim.speed_scale = lerpf(0.8, walk_speed_scale, norm)
	elif _anim.has_animation(anim_idle):
		if _anim.current_animation != anim_idle:
			_anim.play(anim_idle, 0.3)
		_anim.speed_scale = 1.0

## How much room a robot takes up in the world as it stands now (the codex and GeneShow frame it by this).
static func world_box(bot: Node3D) -> AABB:
	# Skinned meshes render via their Skeleton3D bones, NOT the MeshInstance3D's
	# own transform. Several re-exported (Blender-forked) models bake a huge
	# scale into the mesh instance that the skin cancels out, so
	# `global_transform * mesh.get_aabb()` reports a bogus 600-unit box and the
	# framer backs the camera off until the bot is a speck. When a skeleton is
	# present, measure the real posed extent from its bone positions instead.
	var skels := bot.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		var skel := skels[0] as Skeleton3D
		if skel.get_bone_count() > 0:
			var b := AABB()
			var bfirst := true
			for i in skel.get_bone_count():
				var p: Vector3 = (skel.global_transform * skel.get_bone_global_pose(i)).origin
				if bfirst:
					b = AABB(p, Vector3.ZERO); bfirst = false
				else:
					b = b.expand(p)
			# Bones mark joints, not the skin surface — pad so heads/limbs/blades
			# aren't cropped, and floor the bottom at the dais.
			b = b.grow(0.4)
			b.position.y = maxf(b.position.y, 0.0)
			return b

	var merged := AABB()
	var first := true
	for mi in bot.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh:
			var a: AABB = m.global_transform * m.mesh.get_aabb()
			merged = a if first else merged.merge(a)
			first = false
	if first:
		return AABB(Vector3(-0.6, 0, -0.6), Vector3(1.2, 2.0, 1.2))
	return merged
