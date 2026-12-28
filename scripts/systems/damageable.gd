# @lat: [[enemies#Collisions and Hijacking]]
# @lat: [[weapons#Damage Matchups]]
class_name Damageable
extends Node

signal health_changed(current: float, max: float)
signal damaged(amount: float, source: Node)
signal died(source: Node)

@export var max_health: float = 100.0
@export var armor: float = 0.0
@export var invulnerable: bool = false
## The EnemyAegis currently shielding this owner (null when unwarded). Kept
## apart from `invulnerable`, which other systems set and clear.
var warded_by: Node = null
## Health never drops below this, so above 0 the owner can never die: an
## escorted ALIGNED unit (AlignedEscort) sets 1.0 and goes down for a reboot
## instead. 0 (the default) changes nothing.
var floor_health: float = 0.0
## The share of a hit that gets through: a VERIFIED robot's is half (CrowdVote).
var soak: float = 1.0

var current_health: float
## Kill style (KillFx enum) of the hit being applied right now. A weapon sets it
## around its apply_damage call (KillFx.tag/untag), so the owner's death handler,
## which runs inside that call, knows which weapon finished it. 0 otherwise.
var kill_fx: int = 0
## The gun behind the hit being applied right now, set and cleared with kill_fx
## (KillFx.tag/untag). Null for grenades, hazards, melee and enemy fire. The
## OVERFITTER reads it to learn which weapon is hurting it.
var hit_weapon: WeaponData = null
## DamageMatrix multiplier of the last hit that got through the shield checks
## (1.0 for untagged damage). Tints its damage number and drives the HUD's
## WEAK / RESISTED read.
var matchup: float = 1.0

func _ready() -> void:
	current_health = max_health

## `origin` is WHERE THE DAMAGE PHYSICALLY CAME FROM, when that differs from
## `source`. Splash passes the blast centre: every explosion path credits the
## SHOOTER as source so kills pay score, which meant a directional defence had no
## way to tell a grenade at its back from the thrower standing in front of it.
## Null for hitscan and contact damage, where source's own position is the answer.
## `ignore_armor`: damage that burns through plating (THERMITE ticks). Flat armour
## would otherwise swallow every small tick whole.
## What to call `source` when it hurts `victim`: the death screen's "Taken down by"
## name (player.gd) and Telemetry's damage-by-source key. Robots and hazards name
## themselves through _kill_label(); "" when nothing names it.
static func source_label(source: Node, victim: Node = null) -> String:
	if not is_instance_valid(source):
		return ""
	if source is LavaHazard:
		return "THE FLOOD" if (source as LavaHazard).water else "MOLTEN GROUND"
	if source.has_method("_kill_label"):
		return String(source.call("_kill_label"))
	if victim != null and source == victim:
		return "YOUR OWN BLAST" # grenades and splash credit their shooter
	return ""

func apply_damage(amount: float, source = null, crit: bool = false, origin = null, ignore_armor: bool = false) -> void:
	# A stored shooter (a projectile/explosion's source) can be freed before its
	# hit lands. Passing a freed OR non-Node object to a typed `Node` param crashes
	# Godot at the call itself ("Cannot convert argument from Object to Object" when
	# the `damaged`/`died` signals fan out), so we take `source` untyped and demote
	# anything that isn't a live Node to null here — shielding every caller and the
	# source-typed signals below.
	# ORDER MATTERS: `is_instance_valid` must come FIRST. `and` short-circuits
	# left-to-right, and `is` on an already-freed instance raises "Left operand of
	# 'is' is a previously freed instance" — which aborts apply_damage outright, so
	# the hit deals ZERO damage. Covered by tests/damage_source_probe.
	if not (is_instance_valid(source) and source is Node):
		source = null
	
	# Enemies should not take damage from OTHER enemies' fire. Self-damage stays
	# allowed — kamikaze mechanics (the mauler's overload pop) kill their owner
	# via apply_damage(self) and must keep working. Robots on different SIDES
	# are the exception both ways: loyal (0), the player's hijacked units (1) and
	# a ROGUE FORK (2) all hurt each other (robot civil war is the whole point);
	# only fire from the same side is blocked. Mirrors EnemyBase.side_of,
	# duck-typed here because this script loads before the robots do.
	var victim := get_parent()
	if victim and source and source != victim \
			and victim.is_in_group("enemy") and source.is_in_group("enemy"):
		# A MISLABELED victim (EnemyBase.mislabel) reads as human to its squad,
		# so their fire lands on it too.
		var v_tagged: bool = victim.get("mislabeled_t") != null and float(victim.get("mislabeled_t")) > 0.0
		if _side_of(victim) == _side_of(source) and not v_tagged:
			return
	# Warded by an AEGIS drone: the bubble takes the hit. The drone clears
	# warded_by when its beam breaks or it dies.
	if warded_by != null and is_instance_valid(warded_by) and current_health > 0.0:
		if warded_by.has_method("on_ward_hit"):
			warded_by.on_ward_hit(get_parent(), source)
		return
	if invulnerable or current_health <= 0.0:
		var parent := get_parent()
		if parent and parent.has_method("notify_shield_hit"):
			parent.notify_shield_hit(source)
		return
	# Weapon matchup: the tagged gun's damage class against this robot's armour
	# class (DamageMatrix). Untagged damage (grenades, melee, hazards) stays 1.0.
	var parent := get_parent()
	matchup = DamageMatrix.mult_for(parent, hit_weapon)
	amount *= matchup * soak
	# Owners can intercept/scale incoming damage (e.g. a brute's frontal shield).
	if parent and parent.has_method("modify_incoming_damage"):
		amount = parent.modify_incoming_damage(amount, source, origin)
		if amount <= 0.0:
			return
	var mitigated := maxf(0.0, amount if ignore_armor else amount - armor)
	current_health = maxf(floor_health, current_health - mitigated)
	var killed := current_health <= 0.0
	damaged.emit(mitigated, source)
	health_changed.emit(current_health, max_health)
	# Combat feedback: report player-dealt hits (hit markers + damage numbers).
	var owner_node := get_parent()
	# Breakable cover is scenery: chipping it is not a hit on a robot, so it must not
	# pop hit markers or count toward accuracy (the AI Director reads that number).
	# Nor is a DEEPFAKE's projected copy: it shows its own FAKE tag instead.
	# Nor is a ceiling lamp shot out (ShootableLight), nor a vote (CrowdVote).
	if source and source.is_in_group("player") and owner_node is Node3D \
			and not owner_node.is_in_group("player") and not owner_node.is_in_group("breakable_cover") \
			and not owner_node.is_in_group("shootable_light") and not owner_node.is_in_group("deepfake_decoy") \
			and not owner_node.is_in_group("shot_panel"):
		var pos: Vector3 = (owner_node as Node3D).global_position + Vector3.UP * 1.5
		GameState.report_player_hit(mitigated, pos, killed, crit)
		if hit_weapon != null and owner_node.has_method("codex_key"):
			GameState.report_matchup(owner_node.codex_key(), hit_weapon, matchup, pos,
					owner_node.get("hide_class") == hit_weapon.damage_class)
		_spawn_damage_number(mitigated, pos, killed, crit)
	if killed:
		died.emit(source)


## Which side a robot fights on (EnemyBase.side_of): 0 loyal, 1 hijacked, 2 rogue.
static func _side_of(n: Node) -> int:
	if n.get("rogue") == true:
		return 2
	if n.get("hijacked") == true:
		return 1
	return 0

## Damage-number tints for a counter hit / a resisted hit (DamageMatrix).
const WEAK_TINT := Color(0.35, 1.0, 0.95)
const RESIST_TINT := Color(0.58, 0.6, 0.66)

## Floating world-space damage number that drifts up and fades — anchored at the
## hit point in 3D so it tracks as you move. Heavier hits read bigger; headshots
## are a distinct gold "crit" (with a !) so precision is visibly rewarded. This
## is the single damage-number system (the HUD no longer spawns a second one).
func _spawn_damage_number(amount: float, pos: Vector3, killed: bool, crit: bool = false) -> void:
	if not GraphicsSettings.damage_numbers_enabled:
		return
	if amount < 1.0:
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var lbl := Label3D.new()
	# ▲ the right gun, ▼ the wrong one, as in the matchup hints. The tint alone was
	# lost on every headshot and kill, and to a protanope the cyan is a plain hit's
	# white (CIE76 7, against 50 with full colour vision).
	var mark := "▲" if matchup >= DamageMatrix.WEAK_AT else ("▼" if matchup <= DamageMatrix.RESIST_AT else "")
	lbl.text = mark + str(roundi(amount)) + ("!" if crit else "")
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.fixed_size = true
	lbl.pixel_size = 0.0028 * GraphicsSettings.damage_number_scale # accessibility: Damage Number Size
	lbl.outline_size = 12 if crit else 10
	# Heavier hits read bigger; gold crit > red kill > white->hot-orange by bite.
	var heavy := clampf(amount / 80.0, 0.0, 1.0)
	if crit:
		lbl.modulate = Color(1.0, 0.95, 0.35)
		lbl.font_size = 76
	elif killed:
		lbl.modulate = Color(1.0, 0.3, 0.2)
		lbl.font_size = 56 + int(heavy * 18.0)
	elif matchup >= DamageMatrix.WEAK_AT:
		# The right gun: electric cyan, a size up, so a counter reads at a glance.
		lbl.modulate = WEAK_TINT
		lbl.font_size = 48 + int(heavy * 22.0)
	elif matchup <= DamageMatrix.RESIST_AT:
		# Plating soaked it: dull steel and small, the gun is the wrong tool.
		lbl.modulate = RESIST_TINT
		lbl.font_size = 32 + int(heavy * 14.0)
	else:
		lbl.modulate = Color(1.0, 0.95, 0.9).lerp(Color(1.0, 0.55, 0.3), heavy)
		lbl.font_size = 40 + int(heavy * 22.0)
	scene.add_child(lbl)
	# Scatter so stacked hits don't overlap into an unreadable blob.
	lbl.global_position = pos + Vector3(randf_range(-0.3, 0.3), randf_range(-0.1, 0.2), randf_range(-0.3, 0.3))
	# Spawn with a quick scale-punch so the hit lands with pop — biggest on a crit.
	var punch := 1.6 if crit else (1.35 if killed else 1.18)
	lbl.scale = Vector3.ONE * punch
	var tw := lbl.create_tween()
	tw.tween_property(lbl, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "global_position:y", lbl.global_position.y + 0.9, 0.65).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.65).set_delay(0.15)
	tw.tween_callback(lbl.queue_free)

func heal(amount: float) -> void:
	if current_health <= 0.0:
		return
	current_health = minf(max_health, current_health + amount)
	health_changed.emit(current_health, max_health)

func is_alive() -> bool:
	return current_health > 0.0
