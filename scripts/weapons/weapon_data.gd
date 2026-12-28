# @lat: [[weapons#Weapon Resources]]
class_name WeaponData
extends Resource

enum FireMode { SEMI, AUTO, BURST, BEAM } ## BEAM: continuous ray while held — damage ticks at fire_rate, 1 ammo per tick.
enum DamageType { HITSCAN, PROJECTILE }
## Secondary fire (V / mouse thumb). CHARGE: hold to charge a boosted accurate
## shot (3 ammo). VOLLEY: instant tight 3-round burst (3 ammo). SLUG: collapse
## all pellets into one accurate heavy slug (shotguns). FAN: hold to fan the
## hammer, emptying the cylinder fast and wide (revolvers). DOUBLE: two
## dead-straight rounds (the M9). PUNCH: one slug for 3 rounds that goes through
## walls and every robot on its line (the Longshot). BRACE: a stance, not a
## shot: held, the gun is planted, its cone is pinned tight and the player
## moves slowly (the SIEGE Chaingun). SALVO: one press ripples every round left
## in the magazine, then a long rest (the Swarm Launcher). MINE: the round
## sticks where it lands and goes off when a robot comes near (the Tempest Coil).
## NOVA: a ring discharge around the player that hurts and switches off every
## robot close by (the Tesla Projector). DETONATE: every robot the gun has
## primed goes off now, still standing (the Cascade). SHOVE: an open-palm
## blast that throws back the robots in front of the player (the PALM Cannon).
enum AltMode { NONE, CHARGE, VOLLEY, SLUG, FAN, DOUBLE, PUNCH, BRACE, SALVO, MINE, NOVA, DETONATE, SHOVE }
## What the round does to plating: DamageMatrix.TABLE scales every hit by this
## against the victim's armour class, so each gun is the right tool for some
## robots and the wrong one for others.
enum DamageClass { KINETIC, SHRED, THERMAL, ARC, EXPLOSIVE, RAIL }
## How the gun is reloaded in your hands (Weapon._play_reload_anim): swap a
## mag, thumb in shells, vent and recharge a cell, or load a launcher tube.
enum ReloadStyle { MAG, SHELLS, CELL, TUBE }

@export var display_name: String = "Weapon"
@export var fire_mode: FireMode = FireMode.SEMI
@export var damage_type: DamageType = DamageType.HITSCAN
@export var alt_mode: AltMode = AltMode.NONE

## What the HUD calls each alt mode (its tag by the ammo count, HUD._refresh_alt_tag),
## and the key of its first-time hint in GameState.MECHANIC_HINTS. NONE has neither.
const ALT_TAGS := {
	AltMode.CHARGE: "ALT: CHARGE",
	AltMode.VOLLEY: "ALT: VOLLEY",
	AltMode.SLUG: "ALT: SLUG",
	AltMode.FAN: "ALT: FAN",
	AltMode.DOUBLE: "ALT: DOUBLE TAP",
	AltMode.PUNCH: "ALT: PUNCH-THROUGH",
	AltMode.BRACE: "ALT: BRACE",
	AltMode.SALVO: "ALT: SALVO",
	AltMode.MINE: "ALT: ARC MINE",
	AltMode.NOVA: "ALT: NOVA",
	AltMode.DETONATE: "ALT: DETONATE",
	AltMode.SHOVE: "ALT: SHOVE",
}
const ALT_HINTS := {
	AltMode.CHARGE: "alt_charge",
	AltMode.VOLLEY: "alt_volley",
	AltMode.SLUG: "alt_slug",
	AltMode.FAN: "alt_fan",
	AltMode.DOUBLE: "alt_double",
	AltMode.PUNCH: "alt_punch",
	AltMode.BRACE: "alt_brace",
	AltMode.SALVO: "alt_salvo",
	AltMode.MINE: "alt_mine",
	AltMode.NOVA: "alt_nova",
	AltMode.DETONATE: "alt_detonate",
	AltMode.SHOVE: "alt_shove",
}
@export var damage_class: DamageClass = DamageClass.KINETIC

@export_group("Damage / Fire")
@export var damage: float = 20.0
@export var fire_rate: float = 6.0
@export var burst_count: int = 3
## BURST only: forced gap AFTER a burst finishes, before the next can start.
## Without it the only limit between bursts is the per-shot cooldown
## (1/fire_rate), so a fast trigger finger fires bursts nose-to-tail and the
## weapon's real DPS is its in-burst rate — far above what burst_count implies.
@export var burst_cooldown: float = 0.0
@export var range_m: float = 60.0
@export var spread_deg: float = 1.2
@export var aim_spread_mult: float = 0.35
@export var pellets: int = 1
@export var headshot_mult: float = 2.0
@export var pierce: int = 0 ## Hitscan only: extra enemies the shot punches through (0 = stops at first).

@export_group("Cascade")
## A hit PRIMES the robot (Cascade.prime); if it dies inside Cascade.PRIME_TIME it
## detonates for this much damage over cascade_radius, and every hostile the blast
## kills detonates in turn. 0 = the gun does not cascade.
@export var cascade_damage: float = 0.0
@export var cascade_radius: float = 0.0

@export_group("Effective Range")
## Per-weapon range identity — the heart of "use the right tool for the range".
## Inside [opt_min, opt_max] the weapon does full damage; closer than opt_min it
## scales toward close_mult (0 m), farther than opt_max it scales toward far_mult
## (at range_m). Close shredders set a low far_mult; long-range guns set a low
## close_mult. Heavy/AoE weapons leave range_falloff off and stay range-agnostic.
@export var range_falloff: bool = false ## When false the weapon does flat damage at any range (AoE/heavy).
@export var opt_min: float = 0.0   ## Closest distance still at full damage.
@export var opt_max: float = 60.0  ## Farthest distance still at full damage.
@export var close_mult: float = 1.0 ## Damage multiplier at point-blank (<1 = penalized up close).
@export var far_mult: float = 1.0   ## Damage multiplier out at range_m (<1 = penalized at distance).

@export_group("Accuracy")
## Sustained fire blooms the cone: each shot adds bloom_per_shot (0..1 of the
## way to fully bloomed), decaying at bloom_recovery per second once you let
## off. Fully bloomed spread = spread_deg * bloom_max_mult. ADS bloom is halved
## (a braced gun climbs slower). Single-shot guns leave bloom_per_shot at 0.
@export var bloom_per_shot: float = 0.0
@export var bloom_max_mult: float = 2.2 ## Spread multiplier when fully bloomed.
@export var bloom_recovery: float = 2.4 ## Bloom fraction shed per second at rest.
@export var move_spread_mult: float = 1.5 ## Spread multiplier at full run speed (1 = ignore movement).
@export var air_spread_mult: float = 1.8 ## Extra multiplier while airborne.
@export var first_shot_mult: float = 1.0 ## Spread multiplier on a cold first shot (<1 = marksman reward).
@export var first_shot_delay: float = 0.5 ## Seconds without firing before first-shot accuracy re-arms.

@export_group("Recoil")
@export var recoil_pitch: float = 0.9
@export var recoil_yaw: float = 0.3
@export var recoil_recovery: float = 9.0
## Fraction of each kick the camera settles back from on its own (0 = the old
## permanent climb, 1 = returns fully to the pre-shot aim). The settle speed is
## recoil_recovery.
@export var recoil_return: float = 0.85

@export_group("Kick Feel")
## The gun's own recoil signature in your hands: a velocity impulse per shot that
## WeaponManager's spring settles (the camera kick above is separate). A pistol
## flicks and snaps back, the Breacher shoves into the shoulder and rolls, the
## Longshot lifts and drifts home, the Devastator dips. tests/weapon_feel_probe
## pins that heavy guns kick harder and settle slower than light ones.
@export var kick_back: float = 1.3 ## m/s the gun is shoved back toward you
@export var kick_lift: float = 0.14 ## m/s the gun rises (negative: a shoulder launcher dips)
@export var kick_climb: float = 2.2 ## rad/s the muzzle flips up
@export var kick_roll: float = 0.45 ## rad/s of random roll, either way
@export var kick_roll_bias: float = 0.0 ## rad/s of roll always one way (a torquey round twists the gun)
@export var kick_side: float = 0.22 ## rad/s of random yaw, either way
@export var kick_stiffness: float = 220.0 ## spring snap-back; low reads heavy, the gun drifts home
@export var kick_damping: float = 22.0 ## below 2*sqrt(stiffness) the gun overshoots and wobbles
@export var fov_punch: float = 0.0 ## degrees the view widens for a beat (the blast pushing on you)
@export var fire_thump: float = 0.0 ## 0..1 sub-bass chest thump layered under the report
@export var action_clack: bool = false ## the bolt/slide clacks a beat after the report (cartridge guns)

@export_group("Ammo")
@export var mag_size: int = 18
@export var reserve_max: int = 180
@export var reload_time: float = 1.6
@export var reload_style: ReloadStyle = ReloadStyle.MAG

@export_group("Projectile (when PROJECTILE)")
@export var projectile_scene: PackedScene
@export var projectile_speed: float = 60.0
@export var splash_radius: float = 0.0
@export var splash_damage: float = 0.0

@export_group("Feel")
@export var muzzle_flash_scene: PackedScene
@export var impact_scene: PackedScene
@export var tracer_scene: PackedScene
@export var tracer_color: Color = Color(1.0, 0.85, 0.5) ## Tint + glow of the round's tracer.
@export var muzzle_scale: float = 1.0 ## Size of the muzzle flash — small SMGs ~0.7, heavy cannons ~1.8. Also tints the flash toward tracer_color.
@export var energy_beam_fx: bool = false ## Hitscan only: draw a thick lingering laser beam (muzzle→hit) with end blooms, on top of the tracer. For lasers/railguns.
@export var kill_fx: int = 0 ## How a robot this weapon kills dies (KillFx: 0 classic blast, 1 disintegrate, 2 electrocute, 3 shred, 5 blast apart; 4 decapitate is tagged by the weapon on a killing headshot when this is 0).
@export var rail_trail: bool = false ## Hitscan only: the round leaves a lingering ionization coil round its path (RailTrail). Railguns.
@export var arc_fx: bool = false ## Adds jagged electric arcs to the energy beam (Tesla/Arc weapons). Implies an energy beam.
## This gun's own firing signature on top of the shared FX: a script extending SignatureFx
## (scripts/weapons/fx/), built once per gun by Weapon and called from its firing path. Null = none.
@export var signature_fx: GDScript
@export var fire_sound: AudioStream
@export var reload_sound: AudioStream
@export var empty_sound: AudioStream
@export var sound_id: String = "" ## Fire sound: weapon.gd plays SoundSynth stream "<sound_id>_fire" when fire_sound is null. Reload and empty use the shared "reload" / "empty_click" streams (see Weapon._play_empty / _finish_reload), not per-weapon suffixes.
@export var has_pump_action: bool = false ## If true, viewmodel "Pump" node cycles after each shot
@export var slide_kick: float = 0.025 ## Distance the "Slide" node travels backward on fire
@export var pump_throw: float = 0.09 ## Distance the "Pump" node travels backward when cycling
@export var viewmodel_color: Color = Color(0.6, 0.65, 0.7)

@export_group("ADS Feel")
@export var ads_position_offset: Vector3 = Vector3(-0.25, 0.08, 0.1) ## Offset added to hip WeaponHolder position when aiming
@export var ads_fov: float = 58.0 ## Target Camera FOV when aiming this weapon

