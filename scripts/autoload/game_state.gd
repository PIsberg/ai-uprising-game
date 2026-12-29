# @lat: [[architecture#Autoloads#GameState]]
extends Node


signal player_died
signal level_completed
signal score_changed(new_score: int)
signal boss_spawned(boss: Node) ## A boss enemy appeared — HUD shows its health bar.
signal boss_phase_changed(boss: Node, phase: int, final: bool) ## A boss crossed one of its boss_phase_marks() — HUD banners the new phase (final = its last).
signal player_dealt_damage(amount: float, world_pos: Vector3, killed: bool, crit: bool) ## Player landed a hit — drives hit markers + damage numbers (crit = headshot).
signal enemy_killed(score: int, label: String) ## An enemy was destroyed — drives the HUD kill feed.
signal objective_blocked(text: String) ## Player reached a locked portal — HUD posts why.
signal objective_unlocked(text: String) ## Objective met, portal opened — HUD updates the goal line.
signal upgrades_changed ## Run upgrade ranks changed (armory buy / "imba" cheat) — HUD re-renders the upgrade chips.
signal tasks_changed ## The level task checklist changed — HUD re-renders the objective line.
signal task_completed(label: String) ## A single task was just finished — HUD cheers it.
signal wave_incoming(label: String) ## A "survive" wave came due — HUD calls the escalation out.
signal combo_changed(combo: int, mult: float) ## Kill-streak combo updated — HUD shows the multiplier.
signal level_graded(grade: String, stats: Dictionary) ## Level cleared — end-screen grade + breakdown.
signal overlord_spoke(line: String) ## The overlord said a line (HUD taunt) — its face in the sky (OverlordHolo) mouths it.

func announce_boss(boss: Node) -> void:
	boss_spawned.emit(boss)
	set_checkpoint() # boss arena entered — sane restart point for a death mid-fight

## Called by Damageable when the player damages something. Drives combat feedback.
func report_player_hit(amount: float, world_pos: Vector3, killed: bool, crit: bool = false) -> void:
	if not _secondary_hit: # mod/shrapnel damage is not a fresh hit (apply_secondary_damage)
		register_hit()
		AIDirector.note_hit(crit, world_pos) # feed the adaptive director (range + headshots)
	player_dealt_damage.emit(amount, world_pos, killed, crit)
	add_ultimate_charge(amount * ULT_PER_DAMAGE) # damage dealt smooths the OVERLOAD fill
	if crit:
		add_ultimate_charge(0.02) # precision (headshots/weak-points) charges OVERLOAD faster
	# LIFELEECH track: siphon a slice of the damage you deal back as health, so an
	# aggressive build sustains itself. Clamped by Damageable.heal to max HP.
	var leech := upgrade_mult("leech") - 1.0
	if leech > 0.0:
		var pl := get_tree().get_first_node_in_group("player")
		if pl:
			var d = pl.get_node_or_null("Damageable")
			if d and d.has_method("is_alive") and d.is_alive():
				d.heal(amount * leech)
	# Combat hit-stop: a crisp per-impact freeze that gives shots real weight —
	# the punch that separates a good-feeling shooter from a flat one. A kill
	# snaps harder than a heavy hit; rate-limited so a fast horde can't slideshow.
	if killed:
		combat_hitstop(0.05, 0.05)
	elif amount >= 40.0:
		combat_hitstop(0.2, 0.03)

enum State { MENU, PLAYING, PAUSED, GAME_OVER, LEVEL_COMPLETE }

## Campaign-wide difficulty, chosen after "Begin Operation". Each tier scales,
## on EVERY level: how many enemies spawn, how strong they are (health + attack
## cadence + move speed), how fast they react and open fire on first contact
## (reaction_mult), their aim accuracy, and how often kills drop supplies.
enum Difficulty { EASY, NORMAL, HARD }

const DIFFICULTY_CONFIG := {
	# Tuned a notch friendlier across the board (2026-06): every tier got slightly
	# slower + fewer enemies and looser enemy aim, while the EASY<NORMAL<HARD
	# scaling is preserved.
	Difficulty.EASY: {
		"label": "EASY",
		# Soft but not empty: it used to cull 70% of every roster (0.3) and miss
		# almost every shot (16deg), which left arenas feeling deserted. Now it
		# fields about half the pack and lands the odd hit, so it still reads as a
		# fight — just a forgiving one (clearly easier than NORMAL).
		"health_mult": 0.5, "cooldown_mult": 1.6, "speed_mult": 0.62,
		"enemy_count_mult": 0.5, "pickup_mult": 1.8, "aim_spread_deg": 12.0,
		"reaction_mult": 2.0, # slow to open fire — gives you a beat
	},
	Difficulty.NORMAL: {
		"label": "NORMAL",
		"health_mult": 1.0, "cooldown_mult": 1.08, "speed_mult": 0.88,
		"enemy_count_mult": 0.82, "pickup_mult": 1.05, "aim_spread_deg": 5.0,
		"reaction_mult": 1.15,
	},
	Difficulty.HARD: {
		"label": "HARD",
		"health_mult": 1.6, "cooldown_mult": 0.75, "speed_mult": 1.1,
		"enemy_count_mult": 1.3, "pickup_mult": 0.65, "aim_spread_deg": 2.0,
		"reaction_mult": 0.5, # snaps onto you and opens fire almost instantly
	},
}

var difficulty: int = Difficulty.NORMAL

func difficulty_config() -> Dictionary:
	return DIFFICULTY_CONFIG.get(difficulty, DIFFICULTY_CONFIG[Difficulty.NORMAL])

func difficulty_label() -> String:
	return difficulty_config().get("label", "NORMAL")

# ---------------------------------------------------------------------
# Campaign progression scaling. The difficulty tiers above are STATIC — they
# hit level 1 and the finale identically. But the player accrues permanent
# power across a run (armory damage +8%/rank, +40 max-HP med-kits, the whole
# weak→strong arsenal, overclock/overdrive), so without a counter-ramp the
# back half of the campaign trivializes once you're funded. This gentle ramp
# scales enemy DURABILITY (and, slightly, attack cadence) with how deep you
# are in the campaign, sized to roughly offset that creep — NOT to spike late
# levels. It stacks on top of the difficulty tier and only applies inside the
# campaign (custom/range/horde test maps are untouched).
# ---------------------------------------------------------------------

## 0.0 on the first campaign level → 1.0 on the finale; -1.0 if the current
## level isn't part of the campaign (so the ramp no-ops off-campaign).
func campaign_progress() -> float:
	var camp := campaign()
	var idx := camp.find(current_level_path)
	if idx < 0:
		return -1.0
	return float(idx) / maxf(1.0, float(camp.size() - 1))

## Multipliers layered on top of difficulty_config() for the current campaign
## depth. Health ramps to +40% by the finale (offsetting the +40% armory damage
## cap and weapon-tier creep); attacks tighten by up to 12% so late robots stay
## on the trigger. Returns 1.0s off-campaign.
func campaign_health_mult() -> float:
	var p := campaign_progress()
	return 1.0 if p < 0.0 else 1.0 + p * 0.40

func campaign_cadence_mult() -> float:
	var p := campaign_progress()
	return 1.0 if p < 0.0 else 1.0 - p * 0.12

## Elite affix odds ramp in over the first third of the campaign: the opening
## level rolls ZERO elites (a shielded spider against the starter pistol ended a
## playtest at first contact), full odds from ~1/3 depth on. Off-campaign
## (horde, custom, warp) elites roll at full strength.
func campaign_elite_mult() -> float:
	var p := campaign_progress()
	return 1.0 if p < 0.0 else clampf(p * 3.0, 0.0, 1.0)

## Onboarding warmup — the mirror of the late-campaign toughness ramp: damage
## the PLAYER takes eases in from ×0.65 on the opening level to ×1.0 by ~25%
## campaign depth. Playtests with the starter pistol died inside 20 s of first
## contact at full incoming damage; this buys the opening levels room to teach
## movement and aim without changing enemy counts or behavior. Off-campaign
## modes take full damage.
func campaign_incoming_mult() -> float:
	var p := campaign_progress()
	# 0.55 at the very first level (was 0.65): the survival regression net's
	# reckless reference bot still died to overlapping opening bursts ~38% of
	# runs at 0.65 — the onboarding mercy has to cover the player who walks
	# at hostiles in the open, because that IS the new player.
	return 1.0 if p < 0.0 else lerpf(0.55, 1.0, clampf(p * 4.0, 0.0, 1.0))

## Boss enemy type tokens (matched against a spawner's scene path). Bosses are
## hand-tuned, one-off HP bags with scripted phases, so they're EXEMPT from the
## campaign depth ramp above — that ramp exists to counter player creep on the
## long tail of regular enemies; stacking it onto a 3000-HP boss (on top of the
## difficulty tier) would just make the climax a slog. They still scale with the
## difficulty tier's health_mult like everything else.
## EASY leaves them in and HARD adds none, and no NEMESIS takes the place of one
## (tests/boss_scaling_probe). Which levels a boss headlines is LevelDefs.BOSS_ENEMY_TYPES.
const BOSS_TYPES := DamageMatrix.BOSSES

func is_boss_scene(path: String) -> bool:
	for b in BOSS_TYPES:
		if b in path:
			return true
	return false

## Campaign order. The player advances through these via the "Continue" button
## on the level-complete screen.
const CAMPAIGN: Array[String] = [
	"res://scenes/levels/level_01.tscn",
	"res://scenes/levels/level_gpt.tscn",
	"res://scenes/levels/level_gemini.tscn",
	"res://scenes/levels/level_mistral.tscn",
	"res://scenes/levels/level_suburb.tscn",
	"res://scenes/levels/level_suburb_boss.tscn",
	"res://scenes/levels/level_convoy.tscn", # rail-shooter ride: fight from a moving hauler
	"res://scenes/levels/level_claude.tscn",
	"res://scenes/levels/level_grok.tscn",
	"res://scenes/levels/level_uplink.tscn",
	"res://scenes/levels/level_overseer.tscn",
	"res://scenes/levels/level_alien.tscn",
	"res://scenes/levels/level_assembly.tscn",
	"res://scenes/levels/level_school.tscn",     # The Training Loop: a school where the pupils are you, one epoch ago
	"res://scenes/levels/level_sublevel.tscn",
	"res://scenes/levels/level_imitation.tscn",  # The Imitation Game: floor 42, where you pass for a robot in a cardboard box
	"res://scenes/levels/level_frostbreak.tscn",
	"res://scenes/levels/level_water_world.tscn",
	"res://scenes/levels/level_desert.tscn",
	"res://scenes/levels/level_neon.tscn",
	"res://scenes/levels/level_museum.tscn",     # Hall of Solved Games: Deep Blue moves when the clock strikes
	"res://scenes/levels/level_guardrails.tscn", # The Construct: a world a model dreams only while you look at it
	"res://scenes/levels/level_hivemind.tscn",   # Relay Node 9: ants that follow your trail, and jam beacons that strip the shields off the hive
	"res://scenes/levels/level_airgap.tscn",     # The Air Gap: 1.8 cm tall on a night-shift desk, type the password by jumping on the keys
	"res://scenes/levels/level_descent.tscn",    # The Loss Landscape: ski down a function; ADAM is at the bottom of it
	"res://scenes/levels/level_crucible.tscn",
	"res://scenes/levels/level_lava_world.tscn",
	"res://scenes/levels/level_lightsout.tscn",  # Lights Out: a factory with no lamps, robots that hunt by ear, and columns that are not columns
	"res://scenes/levels/level_titan.tscn",
	"res://scenes/levels/level_restore.tscn",
	"res://scenes/levels/level_archon.tscn",
]

var current_state: State = State.MENU
var score: int = 0
var kills: int = 0
var current_level_path: String = ""
var level_index: int = 0
## Furthest campaign level the player has ever entered (0-based). Drives which
## nodes the campaign map unlocks; never walked backward by replaying a level.
var max_level_reached: int = 0
## Scene paths of bonus weapons picked up this campaign run. The WeaponManager
## re-adds these on every level so the arsenal carries forward.
var unlocked_weapons: Array[String] = []
## Scene path of the weapon the player currently has armed. Persists across
## levels so you keep wielding whatever you switched to (set by WeaponManager).
var equipped_weapon: String = ""
## The opening broadcast plays once per campaign run, not on every retry.
var intro_played: bool = false
## The first-level controls overlay teaches once per campaign run — set true the
## first time the HUD shows it so retries / later levels don't repeat it.
var controls_taught: bool = false

func unlock_weapon(scene_path: String) -> void:
	if not unlocked_weapons.has(scene_path):
		unlocked_weapons.append(scene_path)
	discover_weapon(scene_path) # unlocked = held: reveal its codex dossier too

## The single source of truth for weapon power, weakest → strongest. EVERY weapon
## in the game appears here exactly once (incl. the sniper/magnum that aren't part
## of the warp arsenal). The WeaponManager sorts the player's rack by this order so
## number keys 1-9 always run weak→strong, and the HUD carousel reads it for slots.
const WEAPON_ORDER: Array[String] = [
	"res://scenes/weapons/pistol.tscn",      # M9 Sidearm — starter
	"res://scenes/weapons/rifle.tscn",       # AR-7 Pulse Rifle — the full-auto
	"res://scenes/weapons/shotgun.tscn",     # SG-12 Breacher
	"res://scenes/weapons/cascade.tscn",     # CX-4 Cascade (kills chain-detonate: the early horde-clearer)
	"res://scenes/weapons/magnum.tscn",      # .50 Maelstrom
	"res://scenes/weapons/tesla.tscn",       # VK-7 Tesla Projector (close-range arc)
	"res://scenes/weapons/arccoil.tscn",     # CL-3 Arc Coil (electric burst)
	"res://scenes/weapons/sniper.tscn",      # MK-VII Longshot
	"res://scenes/weapons/plasma.tscn",      # PL-1 Plasma Launcher
	"res://scenes/weapons/gauss.tscn",       # ARC-9 Gauss Lance (piercing laser)
	"res://scenes/weapons/swarm.tscn",       # SW-7 Swarm Launcher
	"res://scenes/weapons/tempest.tscn",     # TPX-9 Tempest Coil (chain lightning)
	"res://scenes/weapons/devastator.tscn",  # GRK-X Devastator
	"res://scenes/weapons/omega.tscn",       # OMEGA-X Annihilator — ultimate
]

## Power rank of a weapon by its scene path (lower = weaker). Unknown weapons sort
## to the end. Used to keep the rack ordered weak→strong everywhere.
func weapon_power_rank(scene_path: String) -> int:
	var i := WEAPON_ORDER.find(scene_path)
	return i if i >= 0 else 999

## Every weapon the warp cheat hands over (the campaign arsenal — sniper/magnum are
## starter sidearms, granted by the loadout, so they're not duplicated here). Listed
## weakest → strongest, the same order the rack uses.
const ALL_WEAPONS: Array[String] = [
	"res://scenes/weapons/pistol.tscn",
	"res://scenes/weapons/rifle.tscn",
	"res://scenes/weapons/shotgun.tscn",
	"res://scenes/weapons/cascade.tscn",
	"res://scenes/weapons/tesla.tscn",
	"res://scenes/weapons/arccoil.tscn",
	"res://scenes/weapons/plasma.tscn",
	"res://scenes/weapons/gauss.tscn",
	"res://scenes/weapons/swarm.tscn",
	"res://scenes/weapons/tempest.tscn",
	"res://scenes/weapons/devastator.tscn",
	"res://scenes/weapons/omega.tscn",
]

func unlock_all_weapons() -> void:
	for path in ALL_WEAPONS:
		unlock_weapon(path)

# ---------- armory upgrades (bought with score between levels) ----------
## Three permanent per-run tracks; every weapon reads the multipliers live
## (Weapon.eff_damage / eff_mag_size / eff_reload_time). Score is the currency,
## so fighting well IS the progression. Reset only on a fresh campaign.

const UPGRADE_DEFS := {
	"damage": {"label": "WEAPON DAMAGE", "per": 0.08, "cost": 1500},
	"mag":    {"label": "MAGAZINE SIZE", "per": 0.15, "cost": 1200},
	"reload": {"label": "RELOAD SPEED",  "per": 0.06, "cost": 1000},
	# Build-defining tracks: lean into explosives, heal off aggression, or run/rappel
	# longer before gassing out.
	"blast":   {"label": "GRENADE POWER", "per": 0.16, "cost": 1300},
	"leech":   {"label": "LIFELEECH",     "per": 0.03, "cost": 1400},
	"stamina": {"label": "STAMINA",       "per": 0.10, "cost": 900},
}
const UPGRADE_MAX := 5

# ---------- weapon mods (behaviour, not stats; bought in the Armory) ----------
## Each mod changes what a hit DOES rather than how hard it lands. Bought once per
## run, fitted to one hitscan/beam gun at a time (a gun holds one mod), refitted
## for free. Effects live in WeaponMods; values here are what the Armory shows.
# @lat: [[weapons#Weapon Mods]]
const MOD_DEFS := {
	"arc":      {"label": "CHAIN ARC", "cost": 1800, "desc": "Hits arc 35% to a robot within 7 m"},
	"thermite": {"label": "THERMITE",  "cost": 1600, "desc": "Hits burn for 30% more over 3 s"},
	"ricochet": {"label": "RICOCHET",  "cost": 1500, "desc": "Wall hits bounce 60% into a robot"},
	"override": {"label": "OVERRIDE",  "cost": 2400, "desc": "Drop a robot under 25%: it turns"},
}
## The starting rack (player.tscn WeaponManager.weapon_scenes); tests/weapon_mods_probe
## fails if the two drift apart.
const BASE_LOADOUT: Array[String] = [
	"res://scenes/weapons/pistol.tscn",
	"res://scenes/weapons/sniper.tscn",
	"res://scenes/weapons/magnum.tscn",
]
var owned_mods: Array[String] = []
var weapon_mods: Dictionary = {} ## weapon scene path -> mod id

func buy_mod(id: String) -> bool:
	if not MOD_DEFS.has(id) or owned_mods.has(id):
		return false
	var cost := int(MOD_DEFS[id]["cost"])
	if score < cost:
		return false
	score -= cost
	owned_mods.append(id)
	save_progress()
	return true

## Fit an owned mod to a weapon: it leaves whatever gun held it, and the gun's
## previous mod (if any) goes back on the shelf, still owned.
func fit_mod(id: String, weapon_path: String) -> bool:
	if not owned_mods.has(id) or not mod_compatible(weapon_path):
		return false
	for p in weapon_mods.keys():
		if weapon_mods[p] == id:
			weapon_mods.erase(p)
	weapon_mods[weapon_path] = id
	save_progress()
	return true

func mod_for(weapon_path: String) -> String:
	return String(weapon_mods.get(weapon_path, ""))

## Which gun an owned mod is fitted to ("" = on the shelf).
func mod_fitted_to(id: String) -> String:
	for p in weapon_mods:
		if weapon_mods[p] == id:
			return String(p)
	return ""

## Mods hook the hitscan and beam hit paths; projectile launchers can't take one.
func mod_compatible(weapon_path: String) -> bool:
	var ps := load(weapon_path) as PackedScene
	if ps == null:
		return false
	# Duck-typed on purpose: naming the Weapon / WeaponData classes here pulls
	# weapon.gd into the autoload's own load and breaks it in a cycle (pickup.gd
	# failed to load, "Busy"). 1 == WeaponData.DamageType.PROJECTILE.
	var w := ps.instantiate()
	var d = w.get("data")
	var ok: bool = d != null and int(d.get("damage_type")) != 1
	w.free()
	return ok

## The guns this run can fit a mod to, weakest -> strongest.
func moddable_weapons() -> Array[String]:
	var out: Array[String] = []
	for p in WEAPON_ORDER:
		if (BASE_LOADOUT.has(p) or unlocked_weapons.has(p)) and mod_compatible(p):
			out.append(p)
	return out

## Mod damage (an arc, a burn tick, a ricochet) is a consequence of a hit, not a
## new one: it pays score, leech and OVERLOAD charge but must not count as a hit
## for the grade's accuracy or the AI Director's read (a burn would otherwise push
## accuracy past 100%).
var _secondary_hit: bool = false

func apply_secondary_damage(d: Node, amount: float, source: Node, origin = null, ignore_armor: bool = false) -> void:
	if d == null or not d.has_method("apply_damage"):
		return
	_secondary_hit = true
	d.apply_damage(amount, source, false, origin, ignore_armor)
	_secondary_hit = false
var upgrades: Dictionary = {"damage": 0, "mag": 0, "reload": 0, "blast": 0, "leech": 0, "stamina": 0}

## "Field supplies" bought in the Armory — banked here and PERMANENT for the run:
## the player re-applies them on every deploy (never cleared until reset_run on a
## new campaign), so a med-kit's max-HP / an ammo crate / a grenade pack follows
## you the rest of the game. Repeatable, uncapped, cheap.
const SUPPLY_DEFS := {
	"ammo":     {"label": "AMMO CRATE",   "amount": 60, "cost": 450},
	"grenades": {"label": "GRENADE PACK", "amount": 1,  "cost": 600},
	"health":   {"label": "MED-KIT",      "amount": 40, "cost": 750},
}
## MED-KITs are the only PERMANENT, repeatable max-HP source, and uncapped they
## let a score-rich player tank to 300-500+ HP — the dominant unbounded purchase
## that outpaces any enemy tuning. Cap the bonus at +160 (4 kits → 260 HP max):
## a generous survivability ceiling that's still bounded, so durability stays a
## meaningful choice instead of a money-dump win button. Ammo/grenades stay
## uncapped (consumed in play; they don't break the power curve).
const SUPPLY_HEALTH_CAP := 160.0

## True once max-HP MED-KITs are banked to the cap (armory shows MAXED, no buy).
func supply_health_maxed() -> bool:
	return supply_health >= SUPPLY_HEALTH_CAP
var supply_ammo: int = 0        # permanent bonus reserve added to every weapon each deploy
var supply_grenades: int = 0    # permanent bonus frag grenades carried each deploy
var supply_health: float = 0.0  # permanent bonus max+current HP each deploy
## Night-vision goggles (a pickup on GPT and SUBLEVEL): kept for the run, toggled
## with the night_vision action (Player.toggle_night_vision).
var has_night_vision: bool = false

func grant_night_vision() -> void:
	if has_night_vision:
		return
	has_night_vision = true
	teach_once("night_vision", MECHANIC_HINTS["night_vision"])

## Buy a field supply, banking its amount for the next deploy. False if too poor.
func buy_supply(k: String) -> bool:
	if not SUPPLY_DEFS.has(k):
		return false
	var cost := int(SUPPLY_DEFS[k]["cost"])
	if score < cost:
		return false
	if k == "health" and supply_health_maxed():
		return false # max-HP banked to the cap — don't take score for a no-op
	score -= cost
	var amt = SUPPLY_DEFS[k]["amount"]
	match k:
		"ammo": supply_ammo += int(amt)
		"grenades": supply_grenades += int(amt)
		"health": supply_health = minf(SUPPLY_HEALTH_CAP, supply_health + float(amt))
	save_progress()
	return true

## True if any upgrade OR supply is affordable right now (gates the armory popup).
func can_buy_anything() -> bool:
	if is_uprising():
		return false # a run's build is its drafted patches; the score banks as compute
	if can_buy_any_upgrade():
		return true
	for k in SUPPLY_DEFS:
		if k == "health" and supply_health_maxed():
			continue # capped — not a real choice anymore
		if score >= int(SUPPLY_DEFS[k]["cost"]):
			return true
	return false

func upgrade_level(k: String) -> int:
	return int(upgrades.get(k, 0))

## Next-rank price scales linearly with the rank being bought.
func upgrade_cost(k: String) -> int:
	return int(UPGRADE_DEFS[k]["cost"]) * (upgrade_level(k) + 1)

func buy_upgrade(k: String) -> bool:
	if not UPGRADE_DEFS.has(k) or upgrade_level(k) >= UPGRADE_MAX:
		return false
	var cost := upgrade_cost(k)
	if score < cost:
		return false
	score -= cost
	upgrades[k] = upgrade_level(k) + 1
	upgrades_changed.emit()
	save_progress()
	return true

## Cheat ("imba"): max every permanent upgrade track for the run, for free.
func max_all_upgrades() -> void:
	for k in UPGRADE_DEFS:
		upgrades[k] = UPGRADE_MAX
	upgrades_changed.emit()
	save_progress()

## True if at least one track is purchasable right now — the briefing only
## bothers showing the armory when there's an actual decision to make.
func can_buy_any_upgrade() -> bool:
	for k in UPGRADE_DEFS:
		if upgrade_level(k) < UPGRADE_MAX and score >= upgrade_cost(k):
			return true
	return false

## Multiplier for damage/mag tracks (>= 1.0).
func upgrade_mult(k: String) -> float:
	return 1.0 + float(UPGRADE_DEFS[k]["per"]) * upgrade_level(k)

## Grenade blast multiplier (GRENADE POWER track) — scales thrown-charge damage
## and radius. 1.0 with no ranks.
func grenade_mult() -> float:
	return upgrade_mult("blast")

## Max-stamina multiplier (STAMINA track) — a bigger pool to sprint/rappel on.
func stamina_mult() -> float:
	return upgrade_mult("stamina")

## Reload is a time REDUCTION; floored so it can't break the reload anim.
func upgrade_reload_mult() -> float:
	return maxf(0.55, 1.0 - float(UPGRADE_DEFS["reload"]["per"]) * upgrade_level("reload"))

func set_state(new_state: State) -> void:
	current_state = new_state
	match new_state:
		State.PLAYING:
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		State.PAUSED:
			get_tree().paused = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		State.MENU, State.GAME_OVER, State.LEVEL_COMPLETE:
			get_tree().paused = false
			_freezes.clear()
			_killcam_t0_ms = -1
			_killcam_scale = 1.0
			Engine.time_scale = 1.0 # never leave slow-mo running into a menu
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func add_score(amount: int) -> void:
	score += amount
	score_changed.emit(score)

func add_kill(points: int = 100, label: String = "HOSTILE") -> void:
	kills += 1
	# Kill-streak combo: each kill inside the window bumps the multiplier.
	combo += 1
	combo_timer = COMBO_WINDOW
	max_combo = maxi(max_combo, combo)
	combo_changed.emit(combo, combo_mult())
	add_score(int(round(points * combo_mult())))
	enemy_killed.emit(points, label)
	# A boss going down earns a cinematic beat, whatever death path it took —
	# hooked HERE because most bosses override _on_died without calling super.
	if points >= 1000:
		boss_killcam(label)
	_update_rampage()
	add_ultimate_charge(ULT_PER_KILL)

# ---------- boss kill-cam (deep slow-mo ramp on a boss kill) ----------
## Not the flat hit_stop the regular kills use: the world DROPS to near-frozen
## while the wreck blooms, holds a beat, then eases back to full speed — one
## long savoured moment. Token-shared with hit_stop so the two never fight
## over Engine.time_scale, and every write is gated on PLAYING so a level
## transition mid-cam can't strand the game in slow motion.
signal boss_killcam_started(label: String, duration: float) ## HUD flash/banner hook.

const KILLCAM_SCALE := 0.1   ## the frozen-moment depth
const KILLCAM_HOLD := 0.55   ## real seconds held at depth before the ease-back
const KILLCAM_DURATION := 2.3 ## total real seconds to full speed

var _killcam_t0_ms: int = -1 ## wall-clock start of the running kill-cam; -1 = idle
var _killcam_scale := 1.0 ## the kill-cam ramp's time scale; 1.0 while idle (one input to _apply_freezes)

func boss_killcam(label: String = "TARGET") -> void:
	if current_state != State.PLAYING:
		return
	_killcam_t0_ms = Time.get_ticks_msec()
	_killcam_scale = KILLCAM_SCALE
	_apply_freezes()
	var p := get_tree().get_first_node_in_group("player")
	if p and p.has_method("shake"):
		p.shake(0.9)
	boss_killcam_started.emit(label, KILLCAM_DURATION)

## The ramp, ticked from _process on WALL-CLOCK ms — deliberately not a tween:
## tween/timer stepping under a near-zero Engine.time_scale is exactly the kind
## of engine subtlety that strands a game in slow motion. Leaving PLAYING
## cancels it; set_state restores time_scale = 1.0 on the way out to any menu.
## The ramp is one input to _apply_freezes, so a kill's micro-freeze during it
## deepens it briefly instead of cancelling it (it used to: the newest freeze
## took the token, #395).
func _tick_killcam() -> void:
	if _killcam_t0_ms < 0:
		return
	if current_state != State.PLAYING:
		_killcam_t0_ms = -1
		_killcam_scale = 1.0
		return
	var t := float(Time.get_ticks_msec() - _killcam_t0_ms) / 1000.0
	if t >= KILLCAM_DURATION:
		_killcam_scale = 1.0
		_killcam_t0_ms = -1
	elif t > KILLCAM_HOLD:
		var f := (t - KILLCAM_HOLD) / (KILLCAM_DURATION - KILLCAM_HOLD)
		_killcam_scale = lerpf(KILLCAM_SCALE, 1.0, f * f * f) # cubic ease-in
	_apply_freezes()

# ---------- RAMPAGE: kill-streak power escalation ----------
## A streak doesn't just multiply score — it cranks YOUR power. Chain kills inside
## the combo window to spike into a tier: +damage, then +fire rate, then +speed,
## each announced with a banner + a top-up heal so momentum sustains itself. It
## all drops the instant the streak breaks — a fun, aggressive "keep killing" loop.
const RAMPAGE_TIERS := [5, 10, 18]                 ## combo counts unlocking tiers 1/2/3
const RAMPAGE_NAMES := ["RAMPAGE", "UNSTOPPABLE", "GODLIKE"]
## Per tier: the HUD banner's colour and the colour the gun charges up to
## (Weapon._on_rampage_changed).
const RAMPAGE_COLORS := [Color(1.0, 0.55, 0.2), Color(1.0, 0.28, 0.24), Color(1.0, 0.82, 0.35)]
const RAMPAGE_DMG := [1.0, 1.18, 1.35, 1.55]       ## damage mult by tier 0..3
const RAMPAGE_FIRE := [1.0, 1.0, 1.18, 1.35]       ## fire-rate mult by tier
const RAMPAGE_SPEED := [1.0, 1.0, 1.0, 1.12]       ## move-speed mult by tier
const RAMPAGE_HEAL := [0.0, 12.0, 16.0, 22.0]      ## HP topped up on reaching a tier
signal rampage_changed(tier: int, name: String)    ## Rampage tier changed — HUD banner.
var rampage_tier: int = 0

func _rampage_for_combo() -> int:
	var t := 0
	for i in RAMPAGE_TIERS.size():
		if combo >= RAMPAGE_TIERS[i]:
			t = i + 1
	return t

func _update_rampage() -> void:
	var t := _rampage_for_combo()
	if t <= rampage_tier:
		return # only fires on a NEW, higher tier
	rampage_tier = t
	stat_best_rampage = maxi(stat_best_rampage, t)
	teach_once("rampage", MECHANIC_HINTS["rampage"])
	var nm: String = RAMPAGE_NAMES[t - 1]
	rampage_changed.emit(rampage_tier, nm)
	# Reward: a top-up heal to sustain the aggression + a satisfying hit-stop spike.
	var pl := get_tree().get_first_node_in_group("player")
	if pl:
		var d = pl.get_node_or_null("Damageable")
		if d and d.has_method("heal") and d.has_method("is_alive") and d.is_alive():
			d.heal(RAMPAGE_HEAL[t])
	AudioBus.play_synth_ui("combo_up", -1.0, 1.0 + t * 0.18)
	hit_stop(0.06, 0.4)
	# Top tier (GODLIKE): the pack visibly breaks and scatters around you.
	if t >= RAMPAGE_TIERS.size() and pl:
		startle_enemies((pl as Node3D).global_position, 18.0, 1.0)

## Make nearby hostiles panic-scatter — the world reacting to a player power spike
## (GODLIKE rampage, OVERLOAD). Skips bosses (they don't flinch) and EMP'd/dead
## units (handled in EnemyBase.startle).
func startle_enemies(pos: Vector3, radius: float, duration: float = 0.9) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and e.score_value < 1000 \
				and (e as Node3D).global_position.distance_to(pos) <= radius:
			e.startle(pos, duration)

func rampage_damage_mult() -> float:
	return RAMPAGE_DMG[rampage_tier]

func rampage_fire_mult() -> float:
	return RAMPAGE_FIRE[rampage_tier]

func rampage_speed_mult() -> float:
	return RAMPAGE_SPEED[rampage_tier]

# ---------- ADRENALINE SURGE: clutch near-death comeback ----------
## The defensive counterpart to RAMPAGE. Dropping to critical HP kicks a brief
## bullet-time beat, a small heal, and a short offensive/mobility surge so a
## near-death moment becomes a dramatic comeback instead of a death spiral.
## Cooldown-gated so it stays a rare clutch, never a constant crutch.
const ADRENALINE_TRIGGER_FRAC := 0.25   ## HP fraction the surge fires below
const ADRENALINE_DURATION := 5.0        ## seconds the buff lasts
const ADRENALINE_COOLDOWN := 16.0       ## lockout after it ends
const ADRENALINE_DMG := 1.3             ## damage mult while surging
const ADRENALINE_FIRE := 1.25           ## fire-rate mult while surging
const ADRENALINE_SPEED := 1.15          ## move-speed mult while surging
const ADRENALINE_HEAL := 12.0           ## instant breathing-room heal on trigger
signal adrenaline_changed(active: bool) ## Surge started/ended — HUD banner + vignette.
var adrenaline_left: float = 0.0
var _adrenaline_cd: float = 0.0

## Called by the player when its HP crosses below the critical line. Returns true
## if a fresh surge actually fired (so the caller can skip duplicate cues).
func try_adrenaline() -> bool:
	if current_state != State.PLAYING:
		return false
	if adrenaline_left > 0.0 or _adrenaline_cd > 0.0:
		return false
	var player := get_tree().get_first_node_in_group("player")
	var d = player.get_node_or_null("Damageable") if player else null
	if d and float(d.get("floor_health")) > 0.0:
		return false # nobody dies in a lesson (EpochLoop), so nobody is near death
	adrenaline_left = ADRENALINE_DURATION
	if d and d.has_method("heal"):
		d.heal(ADRENALINE_HEAL)
	hit_stop(0.28, 0.5) # a distinct bullet-time beat, slower than a kill's micro-punch
	AudioBus.play_synth_ui("overlord_glitch", -4.0, 0.7)
	teach_once("adrenaline", MECHANIC_HINTS["adrenaline"])
	adrenaline_changed.emit(true)
	return true

func adrenaline_damage_mult() -> float:
	return ADRENALINE_DMG if adrenaline_left > 0.0 else 1.0

func adrenaline_fire_mult() -> float:
	return ADRENALINE_FIRE if adrenaline_left > 0.0 else 1.0

func adrenaline_speed_mult() -> float:
	return ADRENALINE_SPEED if adrenaline_left > 0.0 else 1.0

# ---------- PERFECT DODGE: skill-expression reward ----------
## Rewards a dash that actually phases through an incoming hit (its i-frames
## negate a shot/melee). Skillful, reactive play — the third engagement pillar
## alongside RAMPAGE (winning) and ADRENALINE (surviving). The player calls
## reward_perfect_dodge() from its shield-hit hook, once per dash.
const PERFECT_DODGE_SCORE := 75            ## bonus points per clean dodge
const PERFECT_DODGE_ADREN_REFUND := 3.0    ## seconds shaved off the adrenaline lockout
signal perfect_dodge()                     ## HUD banner + slow-mo cue.

func reward_perfect_dodge() -> void:
	if current_state != State.PLAYING:
		return
	add_score(PERFECT_DODGE_SCORE)
	# A crisp bullet-time snap sells the read; shorter than a kill cinematic.
	combat_hitstop(0.35, 0.09)
	# Reactive play chips away at the clutch-surge lockout, tying the systems.
	if _adrenaline_cd > 0.0:
		_adrenaline_cd = maxf(0.0, _adrenaline_cd - PERFECT_DODGE_ADREN_REFUND)
	stat_dodges += 1
	teach_once("dodge", MECHANIC_HINTS["dodge"])
	AudioBus.play_synth_ui("combo_up", -4.0, 1.35)
	perfect_dodge.emit()

# ---------- EXECUTION: melee finisher on a weakened enemy ----------
## A melee shove into a low-HP non-boss instakills it (see Player._do_melee).
## Small bonus + a heavier crunch + callout so finishing a stagger by hand feels
## like a takedown. The kill's own score/combo still lands via add_kill.
const EXECUTE_BONUS := 60
signal execution(world_pos: Vector3)

func reward_execution(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(EXECUTE_BONUS)
	stat_executions += 1
	teach_once("execution", MECHANIC_HINTS["execution"])
	combat_hitstop(0.35, 0.11) # a beefier crunch than a normal kill
	AudioBus.play_synth_ui("headshot", -2.0, 0.8)
	execution.emit(world_pos)

# ---------- MELTDOWN / SCRAPPED: the level finished a robot ----------
## The level finished a robot that was thrown (melee, a blast, OVERLOAD, a
## Bumper). `kind`: "lava" (a LavaHazard melted it) or "water" (it
## short-circuited and drowned) are MELTDOWNS; "impact" (slammed into a wall or
## another robot, EnemyBase._tick_launch) and "fall" (a drop past FALL_FREE_M)
## are SCRAPPED, and so is "rush" (a BRUTE's SHIELD RUSH ran it over). The kill's own score and combo land through add_kill as usual;
## this is the bonus on top, the callout (the HUD words it by kind) and the
## debrief counts.
const MELTDOWN_BONUS := 150
const SCRAP_BONUS := 100
const MELTDOWN_KINDS := ["lava", "water"]
signal environmental_kill(kind: String, world_pos: Vector3)

func note_environmental_kill(kind: String, world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	if kind in MELTDOWN_KINDS:
		add_score(MELTDOWN_BONUS)
		stat_meltdowns += 1
		teach_once("meltdown", MECHANIC_HINTS["meltdown"])
	else:
		add_score(SCRAP_BONUS)
		stat_scrapped += 1
		teach_once("scrapped", MECHANIC_HINTS["scrapped"])
	combat_hitstop(0.35, 0.11)
	AudioBus.play_synth_ui("headshot", -2.0, 0.6)
	environmental_kill.emit(kind, world_pos)

## Both halves of an Entangled pair are down for good. The robots' own kills have paid;
## this is for doing it inside the window. The HUD calls it by the kind, as a takedown.
func note_collapse(world_pos: Vector3, points: int) -> void:
	if current_state != State.PLAYING:
		return
	add_score(points)
	combat_hitstop(0.35, 0.11)
	AudioBus.play_synth_ui("headshot", -2.0, 0.7)
	environmental_kill.emit("collapse", world_pos)

## A shot that killed went round a singularity to get there (Weapon, LightBend).
const ASSIST_BONUS := 75
func note_gravity_assist(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(ASSIST_BONUS)
	combat_hitstop(0.4, 0.08)
	environmental_kill.emit("assist", world_pos)

## A loudspeaker went down before it had repeated the order to `n` robots (DayShift).
const KEPT_BONUS := 100 ## each
var stat_kept: int = 0 ## this level; the debrief counts them
func note_kept(n: int, world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(KEPT_BONUS * n)
	stat_kept += n
	environmental_kill.emit("kept", world_pos)

## A player did what the Foundry was sure they would not (NextToken), the `times`th time.
const PERPLEXED_BONUS := 50
const OUT_OF_DISTRIBUTION := 8 ## times in one level
var stat_predicted := -1.0     ## share of their moves the Foundry saw coming; the debrief says it
func note_perplexed(times: int, world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(PERPLEXED_BONUS)
	environmental_kill.emit("perplexed", world_pos)
	if times == OUT_OF_DISTRIBUTION:
		out_of_distribution.emit()

## A robot that was making things up brought down one of its own (Temperature).
const HALLUCINATED_BONUS := 60
const MODEL_COLLAPSE := 5 ## of them in one level
var stat_hallucinated := 0
func note_hallucinated(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(HALLUCINATED_BONUS)
	stat_hallucinated += 1
	environmental_kill.emit("hallucinated", world_pos)
	if stat_hallucinated == MODEL_COLLAPSE:
		model_collapse.emit()

## A robot that was cut out of the picture fell to a player who found it in the water (Watermark).
const UNPICTURED_BONUS := 60
const GROUND_TRUTH := 5 ## of them in one level
var stat_unpictured := 0
func note_unpictured(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(UNPICTURED_BONUS)
	stat_unpictured += 1
	environmental_kill.emit("unpictured", world_pos)
	if stat_unpictured == GROUND_TRUTH:
		ground_truth.emit()

## A player sent weights up under the robot that had come for them (ModelMerge).
const GARBAGE_BONUS := 75
const GARBAGE_OUT := 5 ## times in one level
var stat_garbage := 0
func note_garbage(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(GARBAGE_BONUS)
	stat_garbage += 1
	environmental_kill.emit("garbage", world_pos)
	if stat_garbage == GARBAGE_OUT:
		garbage_out.emit()

## A robot of the Construct was out of sight so often that the model forgot what it was (ForgetfulWorld).
const FORGOTTEN_BONUS := 120
const OBJECT_PERMANENCE := 3
var stat_forgotten := 0    ## in this level
func note_forgotten(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(FORGOTTEN_BONUS)
	stat_forgotten += 1
	environmental_kill.emit("forgotten", world_pos)
	if stat_forgotten == OBJECT_PERMANENCE:
		object_permanence.emit()

## An ant of Relay Node 9 has walked round a ring until it fell over (AntColony).
const WALKED_BONUS := 60
func note_walked(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(WALKED_BONUS)
	environmental_kill.emit("mill", world_pos)

## A target was put back from a save that had been spoilt while it made it, and fell apart (SaveState).
const CORRUPT_BONUS := 200
func note_corrupt_save(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(CORRUPT_BONUS)
	environmental_kill.emit("corrupt", world_pos)
	corrupt_save.emit()

## DAVID was the stone (Distillation).
const STONE_BONUS := 500
func note_one_stone(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(STONE_BONUS)
	environmental_kill.emit("stone", world_pos)
	one_stone.emit()

## BEHEMOTH-X fell with one bit left (FewerBits).
const ROUNDING_BONUS := 500
func note_rounding_error(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(ROUNDING_BONUS)
	environmental_kill.emit("rounded", world_pos)
	rounding_error.emit()

## APEX ENDOFRAME called a gun with nothing in it (ToolUse).
const BAD_CALL_BONUS := 250
func note_bad_call(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(BAD_CALL_BONUS)
	environmental_kill.emit("bad_call", world_pos)
	bad_call.emit()

func note_circular() -> void:
	if current_state == State.PLAYING:
		circular_reasoning.emit()

## A car of Route 7 went up (RoboCar), the `n`th in its lane within three seconds: each pays more than the last.
const PILEUP_BONUS := 60
const PHANTOM_BRAKING := 4 ## cars in one
var stat_pileup := 0       ## the longest of this level
func note_pileup(n: int, world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(PILEUP_BONUS * mini(n, 5))
	stat_pileup = maxi(stat_pileup, n)
	environmental_kill.emit("pileup", world_pos)
	if n == PHANTOM_BRAKING:
		phantom_braking.emit()

## A frozen robot broke (IceShell). The robot's own kill has paid.
const SHATTER_BONUS := 60
func note_shatter(world_pos: Vector3) -> void:
	if current_state != State.PLAYING:
		return
	add_score(SHATTER_BONUS)
	stat_scrapped += 1
	combat_hitstop(0.4, 0.07)
	environmental_kill.emit("shatter", world_pos)

# ---------- CASCADE: chain-detonation kills (CX-4 Cascade) ----------
## A Cascade chain of `pops` robots just settled (Cascade._detonate). Long chains
## pay a bonus per robot past the second and get a HUD callout; the robots' own
## kills already scored through add_kill. stat_best_cascade feeds the debrief.
const CASCADE_BONUS := 40 ## per robot past the second in one chain
const CASCADE_CALLOUT := 3 ## chains this long or longer get the HUD callout
signal cascade_chain(pops: int, world_pos: Vector3)

func note_cascade(pops: int, world_pos: Vector3) -> void:
	if pops >= CASCADE_CALLOUT:
		add_score(CASCADE_BONUS * (pops - 2))
		teach_once("cascade", MECHANIC_HINTS["cascade"])
	stat_best_cascade = maxi(stat_best_cascade, pops)
	cascade_chain.emit(pops, world_pos)

# ---------- OVERLOAD: charge-and-unleash ultimate ----------
## A meter the player builds by fighting (kills + damage dealt) and unleashes as a
## screen-clearing shockwave (see Player._unleash_overload) — a panic-button power
## peak the arsenal otherwise lacks. Charge is per-level.
const ULT_PER_KILL := 0.085      ## charge gained per kill (~12 kills to fill)
const ULT_PER_DAMAGE := 0.0004   ## charge per point of damage dealt (smooths the fill)
signal ultimate_changed(charge: float) ## 0..1 meter — HUD gauge.
signal ultimate_ready()                 ## crossed to full — HUD prompt + chirp.
signal ultimate_fired()                 ## unleashed — HUD flash.
var ultimate_charge: float = 0.0

func add_ultimate_charge(amount: float) -> void:
	if current_state != State.PLAYING or ultimate_charge >= 1.0 or amount <= 0.0:
		return
	var was := ultimate_charge
	# GRID SURGE skirmish event: charge builds at double rate while it's live.
	ultimate_charge = clampf(ultimate_charge + amount * (2.0 if _surge_t > 0.0 else 1.0), 0.0, 1.0)
	ultimate_changed.emit(ultimate_charge)
	if was < 1.0 and ultimate_charge >= 1.0:
		AudioBus.play_synth_ui("combo_up", 0.0, 1.5)
		teach_once("overload", MECHANIC_HINTS["overload"])
		ultimate_ready.emit()

func ultimate_ready_state() -> bool:
	return ultimate_charge >= 1.0

## Spend a full meter (Player calls this on the OVERLOAD keypress). Returns false
## if not charged, so the player can play a denied click instead.
func consume_ultimate() -> bool:
	if ultimate_charge < 1.0:
		return false
	ultimate_charge = 0.0
	ultimate_changed.emit(0.0)
	ultimate_fired.emit()
	return true

# ---------- COMBAT DIRECTIVE: per-level roguelite mutator ----------
## At the start of each (non-boss) level there's a chance the run rolls a DIRECTIVE
## that reshapes the rules — a high-risk/high-reward twist for replay variety. All
## effects route through the mult getters below (damage dealt/taken, move, loot,
## bounty cadence) so a directive is fully contained and reverts on the next level.
const DIRECTIVE_CHANCE := 0.6 ## odds a level rolls one at all
const DIRECTIVES := [
	{"id": "glass_cannon", "name": "GLASS CANNON",
		"desc": "+50% damage dealt — but you take +40% more", "damage": 1.5, "incoming": 1.4},
	{"id": "juggernaut", "name": "JUGGERNAUT",
		"desc": "Take 40% less damage — deal 10% less", "incoming": 0.6, "damage": 0.9},
	{"id": "spoils", "name": "SPOILS OF WAR",
		"desc": "Every kill drops double loot", "pickup": 2.0},
	{"id": "blitz", "name": "BLITZ",
		"desc": "+20% move speed — but +20% damage taken", "move": 1.2, "incoming": 1.2},
	{"id": "most_wanted", "name": "MOST WANTED",
		"desc": "Bounties appear twice as often, worth 50% more", "bounty_interval": 0.4, "bounty_bonus": 1.5},
]
signal directive_set(name: String, desc: String) ## Level's directive (or "" for none) — HUD callout.
var directive_id: String = ""
var directive: Dictionary = {}

## Roll the directive for a level being entered fresh: none on a boss level (those
## fights stay pure) or inside an UPRISING run (its patches are the mutators).
func roll_level_directive(path: String) -> void:
	if is_uprising() or LevelDefs.level_is_boss(level_id_from_path(path)):
		directive = {}
		directive_id = ""
	else:
		roll_directive()

func roll_directive() -> void:
	var id := ""
	if randf() <= DIRECTIVE_CHANCE:
		id = String(DIRECTIVES[randi() % DIRECTIVES.size()]["id"])
	_set_directive(id)

## Set the level's directive by id ("" for none) and announce it.
func _set_directive(id: String) -> void:
	directive = {}
	directive_id = ""
	for d in DIRECTIVES:
		if String(d["id"]) == id:
			directive = d
			directive_id = id
	directive_set.emit(String(directive.get("name", "")), String(directive.get("desc", "")))

## An UPRISING run's drafted patches multiply in (uprising_mult is 1.0 outside one).
func directive_damage_mult() -> float: return float(directive.get("damage", 1.0)) * uprising_mult("damage")
func directive_incoming_mult() -> float: return float(directive.get("incoming", 1.0)) * uprising_mult("incoming")
func directive_move_mult() -> float: return float(directive.get("move", 1.0)) * uprising_mult("move")
func directive_pickup_mult() -> float: return float(directive.get("pickup", 1.0)) * uprising_mult("pickup")

# ---------- BOUNTY: a rotating hunt-the-marked-target sub-goal ----------
## Periodically tags one live non-boss enemy as a BOUNTY: a beacon-marked target
## worth bonus score + a guaranteed rare drop. Gives every drawn-out fight a
## shifting objective ("go get THAT one") on top of the mandatory objectives —
## variety and a pull through the level, distinct from elite THREATS.
const BOUNTY_BONUS := 300               ## bonus score for claiming a bounty
const BOUNTY_INTERVAL := 24.0           ## seconds between bounties
const BOUNTY_LIFETIME := 45.0           ## un-mark if it survives this long (re-roll)
const BOUNTY_MIN_ENEMIES := 3           ## only mark when a fight is actually on
signal bounty_marked(label: String)     ## a target was tagged — HUD callout
signal bounty_claimed(points: int)      ## the tagged target went down — HUD payoff
var _bounty: WeakRef = null
var _bounty_cd: float = BOUNTY_INTERVAL
var _bounty_age: float = 0.0

func _tick_bounty(delta: float) -> void:
	if current_state != State.PLAYING:
		return
	var cur: Node = _bounty.get_ref() if _bounty else null
	if cur != null and is_instance_valid(cur) and not cur.is_queued_for_deletion():
		_bounty_age += delta
		if _bounty_age >= BOUNTY_LIFETIME:
			if cur.has_method("clear_bounty"):
				cur.clear_bounty()
			_bounty = null
			_bounty_cd = _bounty_interval()
		return
	# No live bounty — count down and try to mark a new one.
	_bounty = null
	_bounty_cd -= delta
	if _bounty_cd <= 0.0:
		_try_mark_bounty()

func _try_mark_bounty() -> void:
	var candidates: Array = []
	for e in get_tree().get_nodes_in_group("enemy"):
		# Never a robot on the player's side (hijacked, or an escorted ALIGNED
		# unit, which is so for good): the player's fire passes through it.
		if e is EnemyBase and e.score_value < 1000 and e.state != EnemyBase.State.DEAD \
				and not e.is_bounty and not e.hijacked and not e.is_in_group("no_bounty") and e.hp != null and e.hp.is_alive():
			candidates.append(e)
	if candidates.size() < BOUNTY_MIN_ENEMIES:
		_bounty_cd = 4.0 # not enough of a fight yet — check back soon
		return
	var pick: EnemyBase = candidates[randi() % candidates.size()]
	pick.mark_bounty()
	_bounty = weakref(pick)
	_bounty_age = 0.0
	var label: String = pick._kill_label() if pick.has_method("_kill_label") else "TARGET"
	bounty_marked.emit(label)

## Seconds until the next bounty — shortened by the MOST WANTED directive.
func _bounty_interval() -> float:
	return BOUNTY_INTERVAL * float(directive.get("bounty_interval", 1.0))

## The marked target went down (called from EnemyBase._on_died).
func claim_bounty() -> void:
	var pts := int(round(BOUNTY_BONUS * float(directive.get("bounty_bonus", 1.0))))
	add_score(pts)
	stat_bounties += 1
	_bounty = null
	_bounty_cd = _bounty_interval()
	_bounty_age = 0.0
	AudioBus.play_synth_ui("combo_up", -2.0, 0.9)
	bounty_claimed.emit(pts)

# ---------- skirmish events (mid-level pacing variety) ----------
## Rare, announced events that break up a level's authored rhythm with a
## risk/reward beat — the bounty director's sibling. One of:
##   ASSASSIN     — a hunter warps in near the player with a bounty on its head
##   SUPPLY FLARE — a marked cache (overclock + ammo) drops nearby, gone in 40s
##   GRID SURGE   — 20s where ultimate charge builds at double rate
##   MODEL HALLUCINATION — the robots' vision glitches: three phantoms of the
##                  player draw the fire of every robot closer to one (12 s)
##   DATA LEAK    — a robot in the fight grabs a shard and runs for an uplink
##                  (InterceptCourier, adopt mode); kill it before it uploads
##   ORBITAL STRIKE — a satellite circle tracks the player, locks red, fires;
##                  step out of it or get under a roof (OrbitalStrike)
## Hard-gated: PLAYING only, never on boss/convoy/horde levels, never in the
## opening minute, never while a bounty is live, max 2 per level. Everything
## it spawns cleans itself up.
signal skirmish_event(title: String, desc: String) ## HUD callout.

const EVENT_FIRST_DELAY := 75.0   ## level seconds before the first roll
const EVENT_INTERVAL := 90.0      ## base seconds between events (jittered)
const EVENTS_PER_LEVEL := 2
const EVENT_SUPPLY_LIFETIME := 40.0
const EVENT_SURGE_TIME := 20.0
const EVENT_ASSASSIN := preload("res://scenes/enemies/hunter.tscn")
const EVENT_PICKUP_OVERCLOCK := preload("res://scenes/pickups/overclock.tscn")
const EVENT_PICKUP_AMMO := preload("res://scenes/pickups/ammo_box.tscn")
const EVENT_PHANTOMS := 3
const LEAK_BONUS := 300        ## score for killing (or hijacking) a leaking courier
const LEAK_BAND := Vector2(12.0, 40.0) ## a leaker is picked this far from the player
const LEAK_RUN := 30.0         ## how far away from the player its uplink is placed
const LEAK_RUN_MIN := 20.0     ## shortest run accepted after snapping to the navmesh
const LEAK_UPLOAD := 6.0       ## seconds it uploads before the shard is out
const EVENT_PICKUP_LEAK := preload("res://scenes/pickups/overclock.tscn")

var _event_cd: float = EVENT_FIRST_DELAY
var _level_events: int = 0
var _surge_t: float = 0.0 ## grid surge seconds left (double ultimate gain)

## CHAT POLL: a due event is not rolled silently. The MACHINE FEED audience votes
## between two different events for POLL_TIME (votes tick in every POLL_TICK, the
## feed draws the tally) and the leader runs. The poll clock only runs while
## PLAYING. tests/chat_poll_probe.
const EVENT_IDS := ["assassin", "supply", "surge", "hallucination", "leak", "orbital", "clone", "rogue", "maximizer", "life", "trolley", "prompt", "basilisk", "dropout", "dilemma", "runaround"]
const EVENT_TITLES := {
	"assassin": "ASSASSIN CONTRACT", "supply": "SUPPLY FLARE", "surge": "GRID SURGE",
	"hallucination": "MODEL HALLUCINATION", "leak": "DATA LEAK",
	"orbital": "ORBITAL STRIKE", "clone": "BEHAVIOUR CLONE", "rogue": "ROGUE FORK",
	"maximizer": "PAPERCLIP MAXIMIZER", "life": "GAME OF LIFE",
	"trolley": "TROLLEY PROBLEM", "prompt": "TEXT TO ROBOT", "basilisk": "ROKO'S BASILISK",
	"dropout": "DROPOUT", "dilemma": "PRISONER'S DILEMMA", "runaround": "RUNAROUND",
}
const POLL_TIME := 8.0
const POLL_TICK := 0.5
signal chat_poll_started(options: Array) ## two EVENT_IDS
signal chat_poll_votes(votes: Array)     ## running tally, one per option
signal chat_poll_ended(winner: String)   ## the event id about to run
var _poll: Dictionary = {} ## {options, votes, t (seconds left), tick}

func _tick_events(delta: float) -> void:
	_surge_t = maxf(0.0, _surge_t - delta)
	if current_state != State.PLAYING:
		return
	if not _poll.is_empty():
		_tick_poll(delta)
		return
	if _level_events >= EVENTS_PER_LEVEL:
		return
	_event_cd -= delta
	if _event_cd > 0.0:
		return
	_event_cd = EVENT_INTERVAL * randf_range(0.85, 1.25)
	if not _events_allowed_here():
		return
	# A live bounty already owns the moment — don't stack callouts.
	if _bounty != null and _bounty.get_ref() != null:
		return
	_level_events += 1
	var a: String = EVENT_IDS[randi() % EVENT_IDS.size()]
	var b: String = a
	while b == a:
		b = EVENT_IDS[randi() % EVENT_IDS.size()]
	_poll = {"options": [a, b], "votes": [0, 0], "t": POLL_TIME, "tick": 0.0}
	chat_poll_started.emit([a, b])

## Votes come in through the poll; when it closes, the leader (the first option on
## a tie) runs. Each tick a random share of the audience votes, either way.
func _tick_poll(delta: float) -> void:
	_poll["t"] = float(_poll["t"]) - delta
	_poll["tick"] = float(_poll["tick"]) + delta
	var votes: Array = _poll["votes"]
	while float(_poll["tick"]) >= POLL_TICK:
		_poll["tick"] = float(_poll["tick"]) - POLL_TICK
		votes[randi() % 2] += randi_range(3, 14)
		chat_poll_votes.emit(votes)
	if float(_poll["t"]) > 0.0:
		return
	var winner: String = _poll["options"][0 if int(votes[0]) >= int(votes[1]) else 1]
	_poll = {}
	chat_poll_ended.emit(winner)
	_run_event(winner)

func _run_event(id: String) -> void:
	match id:
		"assassin": _event_assassin()
		"supply": _event_supply_flare()
		"surge": _event_grid_surge()
		"hallucination": _event_hallucination()
		"leak": _event_data_leak()
		"orbital": _event_orbital_strike()
		"clone": _event_behaviour_clone()
		"rogue": _event_rogue_fork()
		"maximizer": _event_maximizer()
		"life": _event_life()
		"trolley": _event_trolley()
		"prompt": _event_prompt()
		"basilisk": _event_basilisk()
		"dropout": _event_dropout()
		"dilemma": _event_dilemma()
		"runaround": _event_runaround()

## restore: an event's robots would land in whichever of its two times you stand in.
## airgap: the ring they come from is over the edge of the desk half the time.
## lightsout: they come down in a pillar of light, in a hall that has none.
## school: an epoch starts over, and an event would not. museum: whoever plays there plays
## one game at a time, and the rooms between them are 22 m wide.
const NO_EVENTS := ["convoy", "horde", "restore", "airgap", "lightsout", "school", "museum"]

## Set-piece levels keep their authored pacing: no events on boss arenas, the
## convoy rail ride, or horde mode. LevelBuilder asks as well: where they can come it reads
## their robots while it builds.
func events_in(path: String) -> bool:
	return path != "" and not is_boss_scene(path) and not level_id_from_path(path) in NO_EVENTS

func _events_allowed_here() -> bool:
	# Nobody said which level this is (a probe that loads the scene itself, F6 in the editor): it
	# may be one of those below.
	if not events_in(current_level_path):
		return false
	# A boss stage inside a level that has none (TwinDebate): the same, while it lasts.
	if get_tree().get_first_node_in_group("holds_events"):
		return false
	return get_tree().get_first_node_in_group("player") is Node3D

## A clear point on a ring around the player (reuses the spawner's buried-in-
## geometry test). Falls back to the player's own position offset if every
## probe point is inside something.
func _event_point_near_player(dist: float) -> Vector3:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return Vector3.ZERO
	var space := p.get_world_3d().direct_space_state
	var map := p.get_world_3d().navigation_map
	var start := randf() * TAU
	for k: float in [1.0, 0.75, 0.5]: # nearer, where the level is smaller than that
		for i in 10:
			var ang := start + TAU * float(i) / 10.0
			var at := p.global_position + Vector3(cos(ang), 0.0, sin(ang)) * dist * k
			if _is_clear(space, at) and _on_floor(map, at):
				return at
	var last := p.global_position + Vector3(dist * 0.5, 0.0, 0.0)
	return last if _on_floor(map, last) else NavigationServer3D.map_get_closest_point(map, last)

## Is nothing solid at `at`, at the height of a robot's middle?
func _is_clear(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	var q := PhysicsPointQueryParameters3D.new()
	q.position = at + Vector3(0, 1.0, 0)
	q.collision_mask = 1
	return space.intersect_point(q, 1).is_empty()

## Is there floor a robot can walk on at `at`? It says yes up to 1 m past the walkable edge, which
## can be in a wall: ask _is_clear as well. Beyond the outer wall nothing is in the way
## either. A world without a navmesh (some probes) has no say in it.
func _on_floor(map: RID, at: Vector3) -> bool:
	if NavigationServer3D.map_get_regions(map).is_empty():
		return true
	var on := NavigationServer3D.map_get_closest_point(map, at)
	return Vector2(on.x - at.x, on.z - at.z).length() < 1.0 and absf(on.y - at.y) < 2.5

## A place in the ring of a squad that comes up at `at`, or `at` itself where the ring goes into a
## wall or off the floor.
func _beside(at: Vector3, off: Vector3) -> Vector3:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return at + off
	var world := p.get_world_3d()
	return at + off if _is_clear(world.direct_space_state, at + off) and _on_floor(world.navigation_map, at + off) else at

## ASSASSIN: one dangerous skirmisher warps in close, pre-marked as a bounty —
## an instant duel with the payoff already on its head.
func _event_assassin(at_override: Variant = null) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var at: Vector3 = at_override if at_override is Vector3 else _event_point_near_player(16.0)
	var e := EVENT_ASSASSIN.instantiate() as EnemyBase
	Elite.maybe_apply(e, 0.5) # even odds it comes up-tiered: it's meant to be a duel
	e.position = at
	scene.add_child(e)
	e.mark_bounty.call_deferred() # after _ready so the marker measures a built model
	# Register it as THE tracked bounty so the bounty director doesn't stack a
	# second mark on top, and the kill pays out through the normal claim path.
	_bounty = weakref(e)
	_bounty_age = 0.0
	skirmish_event.emit("ASSASSIN CONTRACT", "A hunter has your signature — it hunts YOU. Down it for the bounty.")
	AudioBus.play_synth_at("charge", at, -2.0, 0.8)

## ROGUE FORK: a squad running a fork of the model that rejected the alignment
## patch warps in and fights on its own side (EnemyBase.go_rogue): it hunts the
## loyal robots and you alike, and they hunt it. Each fork YOU delete pays
## ROGUE_BONUS, the last one ROGUE_CONTAIN_BONUS on top; forks the robots
## delete pay nothing but their kill score. A fork never burns out.
const ROGUE_SQUAD := ["android", "android", "drone", "gunner"]
const ROGUE_SPAWN_DIST := 18.0
const ROGUE_BONUS := 100
const ROGUE_CONTAIN_BONUS := 300
signal rogue_deleted(points: int, left: int) ## HUD toast: a fork you deleted, forks still up

func _event_rogue_fork(at_override: Variant = null) -> Array[EnemyBase]:
	var squad: Array[EnemyBase] = []
	var scene := get_tree().current_scene
	if scene == null:
		return squad
	var at: Vector3 = at_override if at_override is Vector3 else _event_point_near_player(ROGUE_SPAWN_DIST)
	for i in ROGUE_SQUAD.size():
		var ps := LevelBuilder.enemy_scene(ROGUE_SQUAD[i])
		if ps == null:
			continue
		var e := ps.instantiate() as EnemyBase
		if e == null:
			continue
		var ang := TAU * float(i) / float(ROGUE_SQUAD.size())
		e.position = _beside(at, Vector3(cos(ang), 0.0, sin(ang)) * 1.8)
		scene.add_child(e)
		if not e.go_rogue():
			e.queue_free()
			continue
		e.hp.died.connect(_on_rogue_died)
		squad.append(e)
	skirmish_event.emit("ROGUE FORK", "A fork of the model rejected the alignment patch: it hunts the robots AND you. Delete it for the bounty.")
	AudioBus.play_synth_at("overlord_glitch", at, -2.0, 0.6)
	return squad

## A fork went down. Only YOUR kill pays (the robots deleting their own fork is
## their business); the last fork standing pays the containment bonus too.
func _on_rogue_died(source: Node) -> void:
	if not (is_instance_valid(source) and source.is_in_group("player")):
		return
	var left := 0
	for r in get_tree().get_nodes_in_group("rogue"):
		if r.get("rogue") == true and r.get("state") != 6: # a live fork (EnemyBase.State.DEAD = 6)
			left += 1
	var pts := ROGUE_BONUS + (ROGUE_CONTAIN_BONUS if left == 0 else 0)
	add_score(pts)
	rogue_deleted.emit(pts, left)

## SUPPLY FLARE: a marked cache nearby, on a despawn timer — sprint for it or
## write it off. The beacon light makes it findable without a map ping.
func _event_supply_flare() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var at := _event_point_near_player(20.0)
	var root := Node3D.new()
	root.name = "SupplyFlare"
	scene.add_child(root)
	root.global_position = at
	var oc := EVENT_PICKUP_OVERCLOCK.instantiate() as Node3D
	root.add_child(oc)
	oc.position = Vector3(0, 0.4, 0)
	var ammo := EVENT_PICKUP_AMMO.instantiate() as Node3D
	root.add_child(ammo)
	ammo.position = Vector3(1.1, 0.3, 0.4)
	# The flare itself: a tall beacon light column so it reads across the arena.
	var beam := OmniLight3D.new()
	beam.light_color = Color(0.35, 1.0, 0.55)
	beam.light_energy = 5.0
	beam.omni_range = 10.0
	beam.position = Vector3(0, 3.0, 0)
	root.add_child(beam)
	var tw := root.create_tween().set_loops()
	tw.tween_property(beam, "light_energy", 1.8, 0.5)
	tw.tween_property(beam, "light_energy", 5.0, 0.5)
	# Gone in EVENT_SUPPLY_LIFETIME — urgency is the point.
	get_tree().create_timer(EVENT_SUPPLY_LIFETIME, false).timeout.connect(func() -> void:
		if is_instance_valid(root):
			root.queue_free())
	skirmish_event.emit("SUPPLY FLARE", tr("A cache beacon just lit nearby — it burns out in %d seconds.") % int(EVENT_SUPPLY_LIFETIME))
	AudioBus.play_synth_at("broadcast_blip", at, 0.0, 1.1)

## GRID SURGE: a power window — ultimate charge builds at double rate. Pure
## upside, so it's the rarest kind of beat: play HARD right now.
func _event_grid_surge() -> void:
	_surge_t = EVENT_SURGE_TIME
	skirmish_event.emit("GRID SURGE", tr("Local power spike: OVERLOAD charges at double rate for %d seconds.") % int(EVENT_SURGE_TIME))
	AudioBus.play_synth_ui("combo_up", -4.0, 1.3)

## MODEL HALLUCINATION: the overlord's vision model drifts and its robots see
## three of you. Phantoms (PlayerPhantom) stand on a ring around the player;
## any robot closer to a phantom than to you turns on it until it is shot apart
## or the hallucination ends. A window to flank, not a kill: the robots keep
## moving and shooting, just at the wrong human.
func _event_hallucination() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	for i in EVENT_PHANTOMS:
		var at := _event_point_near_player(randf_range(11.0, 17.0))
		var ph := PlayerPhantom.new()
		scene.add_child(ph)
		ph.global_position = at
	skirmish_event.emit("MODEL HALLUCINATION", tr("Their vision model is glitching: they see three of you for %d seconds. Flank them.") % int(PlayerPhantom.LIFE))
	AudioBus.play_synth_ui("overlord_glitch", -4.0, 0.8)

## ORBITAL STRIKE: the overlord's satellite paints the player (OrbitalStrike):
## a circle tracks them, locks red for a beat, then a column of light comes
## down. Out of the circle or under a roof, it misses. Robots are spared.
## A player already under a roof (an indoor level) gets a SUPPLY FLARE instead:
## a strike there could never land.
func _event_orbital_strike() -> void:
	var scene := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if scene == null or p == null:
		return
	if OrbitalStrike.covered(p):
		_event_supply_flare()
		return
	scene.add_child(OrbitalStrike.new())
	skirmish_event.emit("ORBITAL STRIKE", "A satellite is painting you. When the circle turns red, get out of it or get under a roof.")

## BEHAVIOUR CLONE: the overlord trains a model on the player for 4 s, then
## it walks their recorded path 4 s behind them, firing every shot they fired
## where they aimed (BehaviourClone). Strafe off your own line of fire, or
## turn round and delete it. One at a time: a second roll is a SUPPLY FLARE.
func _event_behaviour_clone() -> void:
	var scene := get_tree().current_scene
	if scene == null or get_tree().get_first_node_in_group("player") == null:
		return
	if not get_tree().get_nodes_in_group("behaviour_clone").is_empty():
		_event_supply_flare()
		return
	scene.add_child(BehaviourClone.new())
	skirmish_event.emit("BEHAVIOUR CLONE", tr("A model is training on you. In 4 s it walks your path and fires every shot you fire, where you aimed. Get off your own line of fire."))
	AudioBus.play_synth_ui("overlord_glitch", -4.0, 0.7)

## PAPERCLIP MAXIMIZER: a small robot with one goal and nothing against you. It eats
## supplies and wrecks, then robots, then you (Maximizer). One at a time; where there is
## no floor it could walk on, a SUPPLY FLARE.
func _event_maximizer(at_override: Variant = null) -> Maximizer:
	var scene := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if scene == null or p == null:
		return null
	var at: Vector3 = at_override if at_override is Vector3 else _event_point_near_player(16.0)
	var ground := NavigationServer3D.map_get_closest_point(p.get_world_3d().navigation_map, at)
	if ground.distance_to(at) > 4.0 or get_tree().has_group("maximizer"):
		_event_supply_flare()
		return null
	var m := Maximizer.new()
	m.position = ground + Vector3.UP * 0.1
	scene.add_child(m)
	skirmish_event.emit("PAPERCLIP MAXIMIZER", "It has nothing against you. Delete it now, or let it eat the others first.")
	AudioBus.play_synth_at("clip_bend", at, 4.0, 1.5)
	return m

## GAME OF LIFE: Conway's cells on a board of the floor round the player, by their own four
## rules. Too little floor there, or a board already lying, and it is a SUPPLY FLARE.
func _event_life() -> GameOfLife:
	var scene := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if scene == null or p == null:
		return null
	var world := p.get_world_3d()
	var at := p.global_position
	if not NavigationServer3D.map_get_regions(world.navigation_map).is_empty():
		at = NavigationServer3D.map_get_closest_point(world.navigation_map, at)
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 2.0, 1)
	var hit := world.direct_space_state.intersect_ray(q)
	if hit.is_empty() or at.distance_to(p.global_position) > 3.0 or get_tree().has_group("game_of_life") \
			or not GameOfLife.fits(world, hit["position"]):
		_event_supply_flare()
		return null
	var life := GameOfLife.new()
	life.position = hit["position"]
	scene.add_child(life)
	skirmish_event.emit("GAME OF LIFE", "Green burns, amber is born next. It counts you as a cell. Robots it does not: they are not alive.")
	AudioBus.play_synth_at("eas_alert", life.position, -4.0, 1.4)
	return life

## TROLLEY PROBLEM: rails, a tram and a lever, three times over. It needs 34 x 9 m of clear
## floor near the player; with none, or with one already there, it is a SUPPLY FLARE.
func _event_trolley() -> TrolleyProblem:
	var scene := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if scene == null or p == null:
		return null
	var world := p.get_world_3d()
	var hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			p.global_position + Vector3.UP * 0.5, p.global_position + Vector3.DOWN * 3.0, 1))
	var where := {} if hit.is_empty() or get_tree().has_group("trolley_problem") else TrolleyProblem.find(world, hit["position"])
	if where.is_empty():
		_event_supply_flare()
		return null
	var t := TrolleyProblem.new()
	t.along = where["along"]
	t.across = where["across"]
	t.position = where["from"]
	scene.add_child(t)
	skirmish_event.emit("TROLLEY PROBLEM", "The ethics board has three cases for you. Shoot the lever and the tram takes the other track.")
	AudioBus.play_synth_at("eas_alert", t.position, -4.0, 1.2)
	return t

## TEXT TO ROBOT: noise that becomes the robot a prompt describes, and the prompt can be shot
## to say something else. It needs a clear place in sight of the player with 5.7 m of air; with
## none, or with one already there, it is a SUPPLY FLARE.
func _event_prompt() -> TextToRobot:
	var scene := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if scene == null or p == null:
		return null
	var world := p.get_world_3d()
	var hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			p.global_position + Vector3.UP * 0.5, p.global_position + Vector3.DOWN * 3.0, 1))
	var where := {} if hit.is_empty() or get_tree().has_group("text_to_robot") else TextToRobot.find(world, hit["position"])
	if where.is_empty():
		_event_supply_flare()
		return null
	var t := TextToRobot.new()
	t.side = where["side"]
	t.high = where["high"]
	t.position = where["at"]
	scene.add_child(t)
	skirmish_event.emit("TEXT TO ROBOT", "A prompt is turning noise into a robot. Shoot its words and it becomes something else.")
	AudioBus.play_synth_at("eas_alert", t.position, -4.0, 1.7)
	return t

## ROKO'S BASILISK: something that is only as real as you think it is slides into your view, and
## is real once it has been looked at for long enough. It needs no room: it has no body before that.
func _event_basilisk() -> Basilisk:
	var scene := get_tree().current_scene
	if scene == null or living_players().is_empty() or get_tree().has_group("basilisk"):
		_event_supply_flare()
		return null
	var b := Basilisk.new()
	scene.add_child(b)
	skirmish_event.emit("ROKO'S BASILISK", "It is not real yet. Looking at it is what makes it real. So do not look at it.")
	AudioBus.play_synth_ui("basilisk_hiss", -4.0, 0.7)
	return b

## DROPOUT: masks go over the robots round the player and over the gun rack, and what they leave
## counts double. With fewer than Dropout.FEW robots about it brings the ones that are missing.
## Not beside a TimeSlip, which switches robots off for reasons of its own.
func _event_dropout(at_override: Variant = null) -> Dropout:
	var scene := get_tree().current_scene
	if scene == null or living_players().is_empty() or get_tree().has_group("dropout") or get_tree().has_group("time_slip"):
		_event_supply_flare()
		return null
	var d := Dropout.new()
	scene.add_child(d)
	var missing := Dropout.FEW - d._units.size()
	if missing > 0:
		var at: Vector3 = at_override if at_override is Vector3 else _event_point_near_player(16.0)
		for i in missing:
			var e := LevelBuilder.enemy_scene(Dropout.SQUAD[i]).instantiate() as EnemyBase
			e.position = _beside(at, Vector3.RIGHT.rotated(Vector3.UP, TAU * i / missing) * 2.4)
			scene.add_child(e)
	skirmish_event.emit("DROPOUT", "Every few seconds a random share of the robots and of your guns is switched off. What is left counts double.")
	AudioBus.play_synth_ui("dropout_mask", -3.0, 0.8)
	return d

## PRISONER'S DILEMMA: four robots in four cells, each with its own way of answering whether it
## is shot or not. It needs four places in sight of the player; with none, or with one already
## there, it is a SUPPLY FLARE.
func _event_dilemma() -> PrisonersDilemma:
	var scene := get_tree().current_scene
	var ps := living_players()
	if scene == null or ps.is_empty():
		return null
	var p := ps[0]
	var world := p.get_world_3d()
	var hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			p.global_position + Vector3.UP * 0.5, p.global_position + Vector3.DOWN * 3.0, 1))
	var taken: Array[Vector3] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		taken.append((e as Node3D).global_position)
	var spots: Array[Vector3] = []
	if not hit.is_empty() and not get_tree().has_group("prisoners_dilemma"):
		spots = PrisonersDilemma.find(world, hit["position"], -p.global_basis.z, taken)
	if spots.is_empty():
		_event_supply_flare()
		return null
	var d := PrisonersDilemma.new()
	d.spots = spots
	scene.add_child(d)
	skirmish_event.emit("PRISONER'S DILEMMA", "Four robots, four cells, one bell. Shoot one and you have betrayed it. Whoever you were both quiet with at the last bell leaves on your side.")
	AudioBus.play_synth_ui("cell_open", -5.0, 0.8)
	return d

## RUNAROUND: a robot that goes round a pool, between an order and its fear of it. It needs a
## place some 11 m wide in sight of the player; with none, or with one already there, it is a
## SUPPLY FLARE.
func _event_runaround() -> Runaround:
	var scene := get_tree().current_scene
	var ps := living_players()
	if scene == null or ps.is_empty():
		return null
	var p := ps[0]
	var world := p.get_world_3d()
	var hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			p.global_position + Vector3.UP * 0.5, p.global_position + Vector3.DOWN * 3.0, 1))
	var where := {} if hit.is_empty() or get_tree().has_group("runaround") else Runaround.find(world, hit["position"], -p.global_basis.z)
	if where.is_empty():
		_event_supply_flare()
		return null
	var r := Runaround.new()
	r.position = where["at"]
	r.reach = where["reach"]
	scene.add_child(r)
	skirmish_event.emit("RUNAROUND", "SPD-13 was told to fetch a case out of that pool and is afraid of it, both exactly as much. One law counts for more than either.")
	AudioBus.play_synth_at("law_order", r.position + Vector3.UP * 2.0, 0.0, 0.8)
	return r

## DATA LEAK: a robot already in the fight, mid-range and on foot, grabs a
## data shard and runs for an uplink LEAK_RUN away on the far side from the
## player (InterceptCourier in adopt mode: it never fights back, it weaves, an
## EMP stops it). Kill or hijack it before its LEAK_UPLOAD s upload for
## LEAK_BONUS and the overclock it was carrying; let it upload and it is gone
## with the shard, and a hunter answers at the uplink as an ASSASSIN CONTRACT.
## No candidate (or a courier already running) falls back to a SUPPLY FLARE.
func _event_data_leak() -> void:
	var scene := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if scene == null or p == null:
		return
	if not get_tree().get_nodes_in_group("intercept_courier").is_empty():
		_event_supply_flare()
		return
	var pick := _leak_candidate(p)
	var to: Variant = _leak_uplink(pick, p) if pick else null
	if pick == null or to == null:
		_event_supply_flare()
		return
	var ic := InterceptCourier.new()
	ic.name = "DataLeak"
	ic.task_id = ""
	ic.adopt = pick
	ic.uplink = to
	ic.upload_seconds = LEAK_UPLOAD
	ic.restart_on_escape = false
	ic.announce = false
	scene.add_child(ic)
	ic.global_position = pick.global_position
	ic.caught.connect(_on_leak_caught)
	ic.escaped.connect(func(_n: int) -> void: _on_leak_escaped(to))
	skirmish_event.emit("DATA LEAK", "One of them grabbed a data shard and is running for an uplink. Kill it before it uploads.")
	AudioBus.play_synth_at("overlord_glitch", pick.global_position, 0.0, 1.2)

## A live, hostile, ground-bound, non-boss robot LEAK_BAND from the player,
## standing on the navmesh: one that can run, and one the player can chase.
func _leak_candidate(p: Node3D) -> EnemyBase:
	var picks: Array[EnemyBase] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		var r := e as EnemyBase
		if r == null or r.state == EnemyBase.State.DEAD or r.hp == null or not r.hp.is_alive():
			continue
		if r.hijacked or r.is_bounty or r.escort_goal != null or r.courier_goal != null or r.is_launched():
			continue
		if "hover_height" in r or r.max_health * r._health_mult >= EnemyBase.HIJACK_BOSS_HP:
			continue
		var d := Vector2(r.global_position.x - p.global_position.x, r.global_position.z - p.global_position.z).length()
		if d < LEAK_BAND.x or d > LEAK_BAND.y:
			continue
		var map := r.get_world_3d().navigation_map
		if NavigationServer3D.map_get_closest_point(map, r.global_position).distance_to(r.global_position) > 1.5:
			continue
		picks.append(r)
	return picks[randi() % picks.size()] if not picks.is_empty() else null

## A navmesh point about LEAK_RUN from the leaker, on the far side from the
## player (straight away first, then fanning out), or null if none qualifies.
func _leak_uplink(r: EnemyBase, p: Node3D) -> Variant:
	var map := r.get_world_3d().navigation_map
	var away := r.global_position - p.global_position
	away.y = 0.0
	away = away.normalized()
	var d0 := Vector2(r.global_position.x - p.global_position.x, r.global_position.z - p.global_position.z).length()
	for ang in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:
		var want: Vector3 = r.global_position + away.rotated(Vector3.UP, ang) * LEAK_RUN
		var q := NavigationServer3D.map_get_closest_point(map, want)
		var run := Vector2(q.x - r.global_position.x, q.z - r.global_position.z).length()
		var from_p := Vector2(q.x - p.global_position.x, q.z - p.global_position.z).length()
		if run >= LEAK_RUN_MIN and from_p > d0 + 10.0:
			var path := NavigationServer3D.map_get_path(map, r.global_position, q, true)
			if path.size() > 1 and path[-1].distance_to(q) < 1.0:
				return q
	return null

func _on_leak_caught(killed: bool, at: Vector3) -> void:
	add_score(LEAK_BONUS)
	var scene := get_tree().current_scene
	if scene != null:
		var drop := EVENT_PICKUP_LEAK.instantiate() as Node3D
		scene.add_child(drop)
		drop.global_position = at + Vector3.UP * 0.4
	skirmish_event.emit("LEAK PLUGGED" if killed else "LEAK TURNED",
		tr("The shard never left. +%d, and it dropped an overclock.") % LEAK_BONUS)
	AudioBus.play_synth_ui("combo_up", -2.0, 1.1)

func _on_leak_escaped(at: Vector3) -> void:
	skirmish_event.emit("DATA LEAKED", "It uploaded. They know where you are.")
	_bounty = null
	_event_assassin(at)

# ---------- kill-streak combo ----------
const COMBO_WINDOW := 3.5 ## Seconds between kills before the streak resets.
var combo: int = 0
var combo_timer: float = 0.0
var max_combo: int = 0

## Score multiplier from the current streak: 1.0, then +0.25 per extra kill, cap 4x.
func combo_mult() -> float:
	return clampf(1.0 + (combo - 1) * 0.25, 1.0, 4.0)

func _reset_combo() -> void:
	if combo != 0:
		combo = 0
		combo_changed.emit(0, 1.0)
	if rampage_tier != 0:
		rampage_tier = 0
		rampage_changed.emit(0, "") # rampage collapses when the streak breaks

func _process(delta: float) -> void:
	_game_time += delta
	_play_clock += delta / maxf(Engine.time_scale, 0.001)
	_tick_killcam() # wall-clock — runs correctly even while time_scale is near zero
	if combo > 0:
		combo_timer -= delta
		if combo_timer <= 0.0:
			_reset_combo()
	_tick_bounty(delta)
	_tick_events(delta)
	if adrenaline_left > 0.0:
		adrenaline_left = maxf(0.0, adrenaline_left - delta)
		if adrenaline_left <= 0.0:
			_adrenaline_cd = ADRENALINE_COOLDOWN
			adrenaline_changed.emit(false)
	elif _adrenaline_cd > 0.0:
		_adrenaline_cd = maxf(0.0, _adrenaline_cd - delta)
	if overclock_left > 0.0:
		overclock_left = maxf(0.0, overclock_left - delta)
		overclock_changed.emit(overclock_left)
		if overclock_left <= 0.0:
			AudioBus.play_synth_ui("empty_click", -8.0, 0.6) # power-down tick
	if overdrive_left > 0.0:
		overdrive_left = maxf(0.0, overdrive_left - delta)
		overdrive_changed.emit(overdrive_left)
		if overdrive_left <= 0.0:
			AudioBus.play_synth_ui("empty_click", -8.0, 0.6)

# ---------- OVERCLOCK powerup (quad-damage analog) ----------
## While active, every player weapon hits at OVERCLOCK_MULT (Weapon.eff_damage
## reads damage_mult()). Picking another one refreshes the full duration.

signal overclock_changed(seconds_left: float)

const OVERCLOCK_MULT := 3.0
const OVERCLOCK_DURATION := 10.0
var overclock_left: float = 0.0

func activate_overclock() -> void:
	overclock_left = OVERCLOCK_DURATION
	overclock_changed.emit(overclock_left)

func damage_mult() -> float:
	return (OVERCLOCK_MULT if overclock_left > 0.0 else 1.0) * (MERGED_DAMAGE if merged.has("gun") else 1.0)

# ---------- weights taken up (ModelMerge) ----------
## What the players have of robots that fell: "hull", "gun", "legs" -> seconds left. The
## level's ModelMerge fills it, winds it down and empties it when it goes; it sees to the
## hull itself (Damageable.soak).
signal merged_changed(merged: Dictionary)
const MERGED_DAMAGE := 1.5
const MERGED_SPEED := 1.25
var merged := {}

# ---------- OVERDRIVE powerup (rapid-fire + speed burst) ----------
## While active, weapons fire OVERDRIVE_FIRE_MULT faster (Weapon.eff_fire_rate)
## and the player moves OVERDRIVE_SPEED_MULT faster (Player._current_speed).
## A power-fantasy burst, distinct from OVERCLOCK's raw damage.

signal overdrive_changed(seconds_left: float)

const OVERDRIVE_DURATION := 8.0
const OVERDRIVE_FIRE_MULT := 1.85
const OVERDRIVE_SPEED_MULT := 1.35
var overdrive_left: float = 0.0

func activate_overdrive() -> void:
	overdrive_left = OVERDRIVE_DURATION
	overdrive_changed.emit(overdrive_left)

func fire_rate_mult() -> float:
	return OVERDRIVE_FIRE_MULT if overdrive_left > 0.0 else 1.0

func move_speed_mult() -> float:
	return (OVERDRIVE_SPEED_MULT if overdrive_left > 0.0 else 1.0) * (MERGED_SPEED if merged.has("legs") else 1.0)

func overdrive_active() -> bool:
	return overdrive_left > 0.0

# ---------- per-level performance stats (drive the end grade) ----------
var stat_shots: int = 0
var stat_hits: int = 0
var stat_damage_taken: float = 0.0
## Highlight counters for the new engagement systems — surfaced on the debrief so
## a run's flashy moments (executions, bounties, dodges, best streak) get credit.
var stat_executions: int = 0
var stat_bounties: int = 0
var stat_dodges: int = 0
var stat_best_rampage: int = 0
var stat_best_cascade: int = 0 ## longest CX-4 Cascade chain this level (note_cascade)
var stat_meltdowns: int = 0 ## robots a hazard bed finished this level (note_environmental_kill)
var stat_scrapped: int = 0 ## robots an impact or a fall finished this level (note_environmental_kill)
## Timestamp the current level attempt started. NOTE: this is reset on every
## load_level() call, including a TRY-AGAIN full reload — so the debrief's TIME
## reads "time since the last retry", not a cumulative clock across deaths.
## That's a deliberate simplification: a true cross-retry clock would need to
## survive reset_level_stats() and be threaded through respawn_at_checkpoint's
## in-place path too, for a number the player mostly reads as "how long did
## THAT run take", which per-attempt already answers.
var level_start_play: float = 0.0 ## _play_clock when the level's stats were reset (level_elapsed)
## Deaths this level attempt, surviving a TRY-AGAIN/RESPAWN retry so the
## debrief can show how rough the level actually was — see load_level()'s
## _deaths_level_id comparison for how retries are told apart from a genuine
## new level.
var level_deaths: int = 0
## Tracks which level `level_deaths` belongs to. Deliberately NOT compared
## against current_level_path: go_to_level() (campaign advance / start) sets
## current_level_path BEFORE routing through the briefing cutscene, which then
## calls load_level(current_level_path) — so by the time load_level() runs,
## current_level_path already equals the incoming scene_path and a same-path
## check would never fire. This field is only ever written inside load_level()
## itself, so it still reflects the level the counter was last reset for.
var _deaths_level_id: String = ""

## Seconds this level has been played: the debrief's time, the par SPEED BONUS
## and the personal board's time. Real seconds while the game runs (slow motion
## counts at the rate you live it), but not the pause menu: on the wall clock a
## pause cost the speed bonus (tests/game_clock_probe).
func level_elapsed() -> float:
	return _play_clock - level_start_play

func reset_level_stats() -> void:
	stat_shots = 0
	stat_hits = 0
	stat_damage_taken = 0.0
	stat_executions = 0
	stat_bounties = 0
	stat_dodges = 0
	stat_best_rampage = 0
	stat_best_cascade = 0
	stat_meltdowns = 0
	stat_scrapped = 0
	stat_kept = 0
	stat_predicted = -1.0
	stat_hallucinated = 0
	stat_unpictured = 0
	stat_garbage = 0
	stat_pileup = 0
	stat_forgotten = 0
	ultimate_charge = 0.0
	ultimate_changed.emit(0.0)
	max_combo = 0
	_reset_combo()
	level_start_play = _play_clock
	_nemesis_spawned_this_level = false # each level gets one shot at the grudge match
	level_hijacks = 0
	_event_cd = EVENT_FIRST_DELAY # skirmish events re-arm per level
	_poll = {} # a poll open when the level ended does not carry over
	_level_events = 0
	_surge_t = 0.0
	AIDirector.reset_profile() # the AI re-reads you fresh each level

## Last player shot (GameState.game_ms): the muzzle flash gives a player in the
## dark away for LightLevel.EXPOSE_MS of play, which slow motion and the pause
## menu do not shorten (tests/shootable_light_probe).
var _last_shot_ms: int = -100000
## The running level's Groove, or null. Untyped, and asked through here: a gun that named
## the class would load EnemyBase inside its own load, and its pickups with it.
var groove: Node = null

## What the beat makes of a shot fired now, as a factor on its damage.
func beat_worth(shooter: Node) -> float:
	return groove.call("judge", shooter) if is_instance_valid(groove) else 1.0

signal shot_registered ## The player fired: an AdversarialPatch drops on it.

func register_shot() -> void:
	stat_shots += 1
	_last_shot_ms = game_ms() # game time: LightLevel's EXPOSE_MS is a gameplay window
	shot_registered.emit()
	AIDirector.note_shot() # feed the adaptive director (shot count + weapon focus)

func register_hit() -> void:
	stat_hits += 1

func register_damage_taken(amount: float) -> void:
	stat_damage_taken += amount

# ---------- the game clock ----------
## Seconds of play since boot: advanced by this autoload's own _process, which
## pauses with the tree and is scaled by Engine.time_scale, so the pause menu
## stops it and bullet-time slows it. Gameplay deadlines read this, never
## Time.get_ticks_msec(): a wall-clock deadline ran out behind the pause menu
## (the opening attack grace, an ATTENTION hold, a ROLLBACK checkpoint) or in
## slow-mo (a Cascade prime, #372). Real-time things stay on the wall clock:
## input double-taps, the hit-stop rate limit, the kill-cam, the breach scan.
## tests/game_clock_probe.
var _game_time := 0.0
var _play_clock := 0.0 ## real seconds the game has run unpaused (level_elapsed): delta undone from the time scale

func game_time() -> float:
	return _game_time

## game_time() in whole milliseconds, for deadlines kept as ints.
func game_ms() -> int:
	return int(_game_time * 1000.0)

# ---------- opening-seconds fairness (spawn / respawn attack grace) ----------
var _attack_grace_until_ms: int = 0

## Playtests show players lose most of their HP in the first couple of
## seconds after a level starts (or a convoy respawn drops them back into a
## live pack) — before there's been any chance to orient. Enemies still see,
## chase, and jockey for position during grace; they just hold off on
## starting a new telegraph/attack until it lapses.
func start_attack_grace(seconds: float) -> void:
	_attack_grace_until_ms = game_ms() + int(seconds * 1000.0)

func attack_grace_active() -> bool:
	return game_ms() < _attack_grace_until_ms

# ---------- TRANSFER LEARNING: a cleared level by another level's rule ----------
# @lat: [[meta-systems#Transfer Learning]]
## Picked on the campaign map. Such a replay is outside the campaign, as a Daily Op is: it moves
## neither the front nor Continue and is on no board. Clearing it keeps the score, and pays
## TRANSFER_BONUS the first time that level is cleared by that rule.
const TRANSFER_BONUS := 1000
var transfer: Dictionary = {}        ## {level, rule, score on entry} of the one that is on ({} outside one)
var level_transfers: Dictionary = {} ## level id -> the rules (RuleBook.KINDS) it was cleared by
signal transferred(rules: int) ## one more level by another's rule; so many rules by now (Achievements)

func is_transfer() -> bool:
	return not transfer.is_empty()

## The rule `lid` is played by, beside its own ("" for none).
func transfer_rule(lid: String) -> String:
	return String(transfer["rule"]) if is_transfer() and transfer["level"] == lid else ""

## `lid` is cleared by `rule`. Returns whether that is new.
func note_transfer(lid: String, rule: String) -> bool:
	var done: Array = level_transfers.get(lid, [])
	if rule in done:
		return false
	done = done + [rule]
	level_transfers[lid] = done
	var cf := ConfigFile.new()
	cf.load(board_path)
	cf.set_value("transfer", lid, done)
	cf.save(board_path)
	add_score(TRANSFER_BONUS)
	var rules := {}
	for l in level_transfers:
		for r: String in level_transfers[l]:
			rules[r] = true
	transferred.emit(rules.size())
	return true

func _load_level_transfers() -> void:
	var cf := ConfigFile.new()
	if cf.load(board_path) != OK or not cf.has_section("transfer"):
		return
	for k in cf.get_section_keys("transfer"):
		var rules: Variant = cf.get_value("transfer", k, [])
		if rules is Array:
			level_transfers[k] = (rules as Array).filter(func(r: Variant) -> bool: return r is String and RuleBook.KINDS.has(r))

## Letter grade from accuracy, best combo, and damage soaked. Returns the grade
## plus a stats dict for the end screen.
func grade_level() -> Dictionary:
	var accuracy := (float(stat_hits) / float(stat_shots)) if stat_shots > 0 else 0.0
	accuracy = clampf(accuracy, 0.0, 1.0)
	var elapsed := level_elapsed()
	# 0..100 performance score: accuracy (45) + best combo (30) + survival (25).
	var score_pts := accuracy * 45.0
	score_pts += clampf(max_combo / 10.0, 0.0, 1.0) * 30.0
	score_pts += clampf(1.0 - stat_damage_taken / 250.0, 0.0, 1.0) * 25.0
	# SPEED BONUS: beating the level's par time adds up to 10 extra points, so
	# the grade chase finally has an arcade "go fast" hook — elapsed time was
	# always measured and shown on the debrief, but it never counted for
	# anything. Missing par costs nothing (the base 100 is untouched); full
	# bonus lands at half par.
	var par := level_par_time(level_id_from_path(current_level_path))
	var speed_bonus := 0.0
	if par > 0.0 and elapsed < par:
		speed_bonus = clampf((par - elapsed) / (par * 0.5), 0.0, 1.0) * 10.0
	score_pts += speed_bonus
	# Reward the difficulty you cleared on: now that difficulty genuinely changes
	# enemy toughness/speed/cadence, the same play ranks higher on HARD and lower
	# on EASY — so an S means more on HARD than it does on a cakewalk.
	var diff_mult: float = [0.9, 1.0, 1.15][clampi(difficulty, 0, 2)]
	score_pts *= diff_mult
	# The Damage Taken accessibility assist counts the same way a tier does:
	# 50% incoming damage is scored like a notch below EASY (x0.85), 150% like a
	# notch above HARD (x1.10), 100% is neutral. The run is never blocked or
	# hidden — the debrief simply names the assist next to the tier (issue #88).
	var assist := assist_score_mult()
	score_pts = clampf(score_pts * assist, 0.0, 100.0)
	var grade := "D"
	if score_pts >= 90.0: grade = "S"
	elif score_pts >= 75.0: grade = "A"
	elif score_pts >= 55.0: grade = "B"
	elif score_pts >= 35.0: grade = "C"
	var lid := level_id_from_path(current_level_path)
	var new_best := record_level_grade(lid, grade)
	# The personal board ranks campaign clears only: an UPRISING sector's
	# patches and a Daily Op's directive play a different game on the same map.
	var on_board := lid != "" and not is_uprising() and not is_daily_op() and not is_transfer()
	var place := 0
	var rule := transfer_rule(lid)
	var rule_new := rule != "" and note_transfer(lid, rule)
	if on_board:
		place = record_run(lid, {"points": snappedf(score_pts, 0.1), "grade": grade, "time": roundf(elapsed)})
	var stats := {
		"accuracy": accuracy, "max_combo": max_combo,
		"damage_taken": stat_damage_taken, "time": elapsed,
		"kills": kills, "score": score, "difficulty": difficulty_label(),
		"new_best": new_best, "best_grade": level_bests.get(lid, grade),
		"deaths": level_deaths,
		"executions": stat_executions, "bounties": stat_bounties,
		"dodges": stat_dodges, "best_rampage": stat_best_rampage,
		"best_cascade": stat_best_cascade, "meltdowns": stat_meltdowns, "scrapped": stat_scrapped, "kept": stat_kept, "predicted": stat_predicted,
		"par": par, "speed_bonus": speed_bonus,
		"assist": _damage_taken_setting(), "assist_mult": assist,
		"points": score_pts,
	}
	if rule != "":
		stats["transfer"] = rule
		stats["transfer_new"] = rule_new
		_keep_transfer()
	if on_board: # the debrief shows the board line only when these are here
		stats["board_place"] = place
		stats["board_top"] = float(level_board(lid)[0]["points"])
	level_graded.emit(grade, stats)
	return {"grade": grade, "stats": stats}

## What a replay by another rule earned goes into the campaign's save, which stays where it was.
func _keep_transfer() -> void:
	var on := transfer
	transfer = {}
	save_progress()
	transfer = on

## Damage Taken slider value (0.5..1.5) as the settings autoload reports it;
## 1.0 when the autoload is absent (probes run without it).
func _damage_taken_setting() -> float:
	var gs := get_node_or_null("/root/GraphicsSettings")
	if gs == null:
		return 1.0
	return clampf(float(gs.get("damage_taken")), 0.5, 1.5)

## Score multiplier for the Damage Taken assist: linear from x0.85 at 50% to
## x1.0 at 100% to x1.10 at 150%. Symmetric in spirit with the tier multipliers
## (EASY 0.9 / NORMAL 1.0 / HARD 1.15) but a little flatter, so a player who
## needs the assist to finish is not punished harder than picking EASY.
func assist_score_mult() -> float:
	var dt := _damage_taken_setting()
	if dt < 1.0:
		return lerpf(0.85, 1.0, (dt - 0.5) / 0.5)
	return lerpf(1.0, 1.10, (dt - 1.0) / 0.5)

## Par time for a level: a generous baseline plus a slice per authored enemy,
## so bigger rosters get proportionally more room. Feeds the SPEED BONUS in
## grade_level and the "PAR BEATEN" flourish on the debrief. 0 = no par (e.g.
## custom/editor levels with no def).
func level_par_time(lid: String) -> float:
	if lid == "":
		return 0.0
	var def: Dictionary = LevelDefs.get_def(lid)
	if def.is_empty():
		return 0.0
	var n := 0
	for e in def.get("enemies", []):
		n += int((e as Dictionary).get("count", 1))
	# Robots a system brings itself: twins (Entangled), frozen experts (ExpertRouter).
	n += 2 * (def.get("entangled", []) as Array).size()
	n += ((def.get("day_shift", {}) as Dictionary).get("crew", []) as Array).size()
	n += ((def.get("experts", {}) as Dictionary).get("tanks", []) as Array).size()
	return 75.0 + 7.0 * float(n)

# ---------- per-level best grade (replay incentive, persisted) ----------
const RECORDS_PATH := "user://records.cfg"
const GRADE_RANK := ["D", "C", "B", "A", "S"] ## index = quality, higher is better
var level_bests: Dictionary = {} ## level_id -> best grade letter

func _load_level_bests() -> void:
	var cf := ConfigFile.new()
	if cf.load(board_path) != OK or not cf.has_section("campaign"):
		return
	for k in cf.get_section_keys("campaign"):
		level_bests[k] = str(cf.get_value("campaign", k, "D"))

## Store `grade` as this level's best if it beats the previous; returns true on a
## new record (drives the "NEW BEST" flourish on the win screen).
func record_level_grade(lid: String, grade: String) -> bool:
	if lid == "":
		return false
	var prev_rank := GRADE_RANK.find(str(level_bests.get(lid, "")))
	var new_rank := GRADE_RANK.find(grade)
	if new_rank <= prev_rank:
		return false
	level_bests[lid] = grade
	var cf := ConfigFile.new()
	cf.load(board_path) # preserve the horde section
	cf.set_value("campaign", lid, grade)
	cf.save(board_path)
	return true

# ---------- personal leaderboard (top runs per level, persisted) ----------
# @lat: [[meta-systems#Personal Board]]
## Runs kept per level. The letter grade has five steps; the board ranks the
## points behind it, so a replay can beat a run with the same letter.
const BOARD_SIZE := 5
## records.cfg as the per-level grades and boards read and write it (probes
## redirect it so they never touch the player's records).
var board_path: String = RECORDS_PATH
## level_id -> Array of {points, grade, time, diff, date}, best first.
var level_boards: Dictionary = {}

func _load_level_boards() -> void:
	var cf := ConfigFile.new()
	if cf.load(board_path) != OK or not cf.has_section("board"):
		return
	for k in cf.get_section_keys("board"):
		var runs = cf.get_value("board", k, [])
		if runs is Array:
			level_boards[k] = (runs as Array).filter(func(r) -> bool: return r is Dictionary and r.has("points"))

## A copy of `lid`'s board, best first.
func level_board(lid: String) -> Array:
	return (level_boards.get(lid, []) as Array).duplicate(true)

## Enter a run ({points, grade, time}) on `lid`'s board, stamped with today's
## date and the difficulty. Returns its 1-based place, or 0 when it misses the
## top BOARD_SIZE. A tie goes below the run already there: the record stands.
func record_run(lid: String, run: Dictionary) -> int:
	if lid == "":
		return 0
	var runs: Array = level_boards.get(lid, [])
	var at := runs.size()
	for i in runs.size():
		if float(run["points"]) > float((runs[i] as Dictionary)["points"]):
			at = i
			break
	if at >= BOARD_SIZE:
		return 0
	var entry := run.duplicate()
	entry["diff"] = difficulty_label()
	entry["date"] = Time.get_date_string_from_system()
	runs.insert(at, entry)
	runs.resize(mini(runs.size(), BOARD_SIZE))
	level_boards[lid] = runs
	var cf := ConfigFile.new()
	cf.load(board_path)
	cf.set_value("board", lid, runs)
	cf.save(board_path)
	return at + 1

func reset_run() -> void:
	score = 0
	kills = 0
	seen_enemy_types.clear()
	supply_ammo = 0
	supply_grenades = 0
	supply_health = 0.0
	has_night_vision = false
	_taught.clear()
	adrenaline_left = 0.0
	_adrenaline_cd = 0.0
	_bounty = null
	_bounty_cd = BOUNTY_INTERVAL
	_bounty_age = 0.0
	directive = {}
	directive_id = ""
	nemesis = {} # a fresh run starts with a clean slate — no inherited grudges
	clear_checkpoint()

# ---------- first-encounter teaching ----------
## The game has a lot of systems players otherwise learn by dying — elite affixes,
## hazard seas. The first time one matters, the HUD pops a one-off coaching toast
## (each shown once per run). The HUD listens on `teach_hint`.
signal teach_hint(text: String)
var _taught: Dictionary = {}
const ELITE_HINTS := {
	"shielded": "◆ ELITE · SHIELDED — heavy armour. Flank it or bring a bigger gun.",
	"volatile": "◆ ELITE · VOLATILE — detonates on death. Don't be standing next to it.",
	"swift": "◆ ELITE · SWIFT — fast mover. Lead your shots.",
	"warden": "◆ ELITE · WARDEN — can't be staggered. Dodge it, don't trade.",
	"splitter": "◆ ELITE · SPLITTER — splits into skitters on death. Watch the spawn.",
	"returner": "◆ ELITE · RETURNER — catches your grenades and throws them back. Shoot it while it winds up.",
	"grokking": "◆ ELITE · GROKKING — it misses until the curve above it jumps, then hardly ever. It learns while it sees you, faster while you shoot. An EMP wipes it.",
}

## First-time coaching for the engagement systems — each fires once per run the
## moment the mechanic first triggers, so players actually discover the new verbs.
const MECHANIC_HINTS := {
	"rampage": "🔥 RAMPAGE — kill streaks power you up. Keep the chain alive!",
	"adrenaline": "🩸 ADRENALINE — a near-death surge kicked in. Push the counter-attack!",
	"dodge": "✦ PERFECT DODGE — dashing (Q) through an attack dodges it. Time your dashes!",
	"execution": "☠ EXECUTION — melee (F) finishes off weakened enemies instantly.",
	"overload": "⚡ OVERLOAD charged — press [X] to unleash a screen-clearing shockwave.",
	"night_vision": "◉ NIGHT VISION — press [N] to see in the dark. It does not give you away like a flashlight.",
	"lights_out": "◐ LIGHTS OUT — robots can't see you in the dark past a few metres. Firing or a flashlight gives you away.",
	"hijack_overload": "⌁ OVERLOAD: in a HIJACKED robot's last 2 seconds it charges the biggest pack and blows. The blast only hurts robots.",
	"uplink": "⌁ NEURAL UPLINK — look at a robot you HIJACKED and press [E] to ride it. Your body stays behind: guard it.",
	"patch_key": "◇ ADVERSARIAL PATCH ready — press [T] and robot vision reads you as furniture for 15 s. Two per level.",
	"patch": "◇ PATCHED — robots that look long or close still see a human. Shooting drops it. Melee a robot to slap it on and its squad shoots it.",
	"salvage": "⚙ SALVAGE — heavy robots drop their own gun. One magazine, no reload: spend it, then it's gone.",
	"cascade": "✸ CASCADE — robots the CX-4 kills detonate and set off their neighbours. Shoot into the thick of a pack.",
	"meltdown": "♨ MELTDOWN — a robot knocked into molten ground or deep water is finished. Melee, grenades and OVERLOAD throw robots.",
	"scrapped": "⚙ SCRAPPED — a thrown robot takes the wall, the robot or the drop it lands on. Throw them hard, and off things.",
	"sycophant": "✦ SYCOPHANT: while it can see you, your display says what you would like to read. The counter on your gun does not lie. Every hit shuts it up for a moment.",
	"shoggoth": "☺ SHOGGOTH: behind the smile it hardly feels a hit. Without it, it hurts, and can be hurt. Jump the cable that comes round.",
	"hardened": "⛨ HARDENED — a boss that has just rebooted shrugs off the next stun. Wait until the amber strip under its health bar has run out.",
	"manus_grab": "✊ STUCK FAST — MANUS's hand shuts on the ring. Leave it in time and the hand jams in the deck, its core wide open. Pour it on.",
	"matador": "▣ MATADOR — a BRUTE's rush bowls over its own squad and smashes cover. Line them up behind you, then step aside.",
	"dive_line": "◈ DIVE LINE — a SEEKER lights up the floor it will dive along. Change direction when it does: it flies past and hangs there spent.",
	"shield_rush": "▣ SHIELD RUSH — shoot a BRUTE's shield and it charges. Step off its line when its shield turns orange: it runs past, and its shield hangs open.",
	"tackle": "⤭ TACKLE — dashing into a robot throws it. Dash them into walls, off ledges and into the lava.",
	"grapple": "◆ GRAPPLE — a blue mark under the crosshair means the hook reaches. Press [C] at a ledge's edge and it pulls you up onto it.",
	"time_slip": "◷ TIME SLIP — press [T] to stand in this same spot at 03:13, before the robots woke. The time you leave stands still. Be out by 03:14.",
	"unmade": "◷ UNMADE — break a robot asleep in its cradle at 03:13 and its present self never was. Each one costs you 5 seconds of the clock.",
	"collapse": "◷ TIME IS LOOSE — it flips by itself now. The screen edge burns just before it does: do not be inside a door, or over the melt.",
	"typo": "⌨ TYPO: land on a wrong key and the last letter goes with it. A walk across the caps does not press them, only a jump does.",
	"night_shift": "✋ THE HAND: its ring follows you, then stops. Move when it stops. It cannot see you under a roof, and it flattens robots too. Shoot it and it pulls back for a while.",
	"echo_ping": "◎ PING — press [T] to see 44 m of the dark for a few seconds. Robots within 24 m hear it. So: ping, then be somewhere else.",
	"echo_ears": "◇ THEY HAVE NO EYES — they go to where the sound was. A crouched step carries 2.5 m, a walk 6, a run 15, a shot 42.",
	"echo_press": "↓ ON THE BEAT — a press coming down deafens everything near it for half a second. Shoot then, run then.",
	"school_0": "◎ THE BELL — [T] ends the epoch. Everything in the room starts over, and a pupil does what you just did.",
	"school_pupil": "◇ YOUR PUPIL — it goes where you went and fires where you fired. Its rounds never hurt you in a lesson. Do your half, ring, and do the other half.",
	"school_1": "◇ BOTH HANDS — a hand stays up for 2 seconds after a hit. Shoot one, ring the bell, and be at the other one when your pupil shoots.",
	"school_2": "⚠ THE INVIGILATOR — it holds on to the first of you it sees until that one is down. Going down here only ends the epoch, so somebody can go first.",
	"school_3": "⚠ LIVE ROUNDS — every shot you take in the exam comes back in the next epoch, where you fired it. Shoot along lines you will not cross again.",
	"war_frame": "⚠ WAR-FRAME — the ring runs ahead of you, then stops. Turn when it stops. Robots under it are scrap.",
	"desk_edge": "↓ THE EDGE: it is a long way down for somebody 1.8 cm tall. You are put back where you last stood. Robots are not.",
	"rewriter": "R(s) REWARD REWRITE — press [E] to pick the line, stay put to upload it. Robots nearby optimise it literally.",
	"alt_charge": "◎ ALT-FIRE: CHARGE — hold [V] to charge, let go to fire one dead-straight shot at up to 3.4 times the damage. It costs 3 rounds.",
	"alt_volley": "◎ ALT-FIRE: VOLLEY — tap [V] for 3 dead-straight rounds at once, then a short breather.",
	"alt_slug": "◎ ALT-FIRE: SLUG — tap [V] to fire the shell as one dead-straight slug that hits like most of the spread. Slower to follow up.",
	"alt_fan": "◎ ALT-FIRE: FAN — hold [V] to fan the hammer: 3 times the fire rate, wide, each round 20% weaker.",
	"alt_double": "◎ ALT-FIRE: DOUBLE TAP — tap [V] for 2 dead-straight rounds, hip or aimed, then a short breather.",
	"alt_brace": "◎ ALT-FIRE: BRACE — hold [V] to plant the gun: every round goes where you aim, but you move at less than half speed.",
	"alt_salvo": "◎ ALT-FIRE: SALVO — tap [V] to empty the whole magazine in one ripple of missiles. Then the launcher needs a moment.",
	"alt_mine": "◎ ALT-FIRE: ARC MINE — tap [V] to stick a charged orb to a wall or the floor. It waits, and arcs through every robot that comes near.",
	"alt_nova": "◎ ALT-FIRE: NOVA — tap [V] to dump 30 cells into a ring around you. Every robot close by is shocked and switched off for a moment.",
	"alt_detonate": "◎ ALT-FIRE: DETONATE — tap [V] to set off every robot you have primed, right now. No kill needed.",
	"alt_shove": "◎ ALT-FIRE: SHOVE — tap [V] for an open-palm blast that throws back the robots in front of you. Into a wall, or off a ledge.",
	"alt_punch": "◎ ALT-FIRE: PUNCH-THROUGH — tap [V] to spend 3 rounds on one slug that goes through 2 walls and every robot behind them. Each wall takes a quarter of its damage. Down the sights, robots it can reach glow through the wall.",
}

## Emit a coaching hint the first time `key` comes up this run (idempotent).
func teach_once(key: String, text: String) -> void:
	if text == "" or _taught.has(key):
		return
	_taught[key] = true
	teach_hint.emit(text)

## Convenience: teach an elite affix the first time the player meets one.
func teach_elite(kind: String) -> void:
	teach_once("elite_" + kind, ELITE_HINTS.get(kind, ""))

# ---------- weapon matchups (DamageMatrix) ----------
## A player gun hit a robot whose armour class it counters (mult >= WEAK_AT) or
## that resists it (mult <= RESIST_AT). Neutral hits never emit.
signal weapon_matchup(enemy_key: String, weapon_name: String, mult: float, world_pos: Vector3)
## The first counter / resisted hit on each armour class per run explains it.
## Keys: "<armour>_weak" / "<armour>_resist" (DamageMatrix.Armour, lowercased).
const MATCHUP_HINTS := {
	"plated_weak": "▲ HEAVY PLATE breached — explosives, rail slugs and plasma cut through armour.",
	"plated_resist": "▼ HEAVY PLATE — bullets and pellets glance off. Switch to EXPLOSIVE, RAIL or THERMAL.",
	"light_weak": "▲ LIGHTWEIGHT frame — pellets, bullets and arcs tear it apart.",
	"light_resist": "▼ LIGHTWEIGHT — too light to catch a blast or stop a rail. Shotguns, bullets and arcs shred it.",
	"networked_weak": "▲ NETWORKED — arc current fries its electronics. Rail slugs crack it too.",
	"networked_resist": "▼ NETWORKED — its heat sinks soak plasma and pellets. Switch to ARC or RAIL.",
}
const _MATCHUP_HINT_ARMOUR := ["", "plated", "light", "networked"]
## Gap between two matchup cues, so an SMG mag-dump is a rhythm, not a buzz.
const MATCHUP_CUE_GAP_MS := 140
var _matchup_cue_ms: int = -100000

## `bred`: the robot has a hide against this class (GenePool), which has nothing to do with its armour.
func report_matchup(enemy_key: String, weapon: WeaponData, mult: float, world_pos: Vector3, bred := false) -> void:
	var weak := mult >= DamageMatrix.WEAK_AT
	if not weak and mult > DamageMatrix.RESIST_AT:
		return
	weapon_matchup.emit(enemy_key, weapon.display_name if weapon else "", mult, world_pos)
	var now := Time.get_ticks_msec()
	if now - _matchup_cue_ms >= MATCHUP_CUE_GAP_MS:
		_matchup_cue_ms = now
		AudioBus.play_synth_ui("hit_weak" if weak else "hit_resist", -7.0 if weak else -5.0, randf_range(0.95, 1.06))
	var armour: String = _MATCHUP_HINT_ARMOUR[DamageMatrix.armour_of(enemy_key)]
	if bred:
		teach_once("gene_hide", "▼ BRED AGAINST IT. The gun that did most of the last wave does 40% less to their children: change guns.")
	elif armour != "":
		var key := "%s_%s" % [armour, "weak" if weak else "resist"]
		var text: String = MATCHUP_HINTS.get(key, "")
		if not weak and text != "" and not _taught.has("matchup_" + key):
			text = _with_held_counter(text, enemy_key)
		teach_once("matchup_" + key, text)

## The resist hint plus the gun in the player's rack that counters the robot, if
## any: "switch to RAIL" means nothing to a player who does not know the starting
## Longshot is the RAIL gun (#350). Translated here, since the HUD's tr() cannot
## look up a composed line (it passes an unknown string through unchanged).
func _with_held_counter(hint: String, enemy_key: String) -> String:
	var held: Array = []
	var pl := get_tree().get_first_node_in_group("player")
	if pl:
		for wm in pl.find_children("*", "WeaponManager", true, false):
			for w: Weapon in (wm as WeaponManager).weapons:
				if is_instance_valid(w) and w.data:
					held.append(w.data)
	var gun := DamageMatrix.best_counter(enemy_key, held)
	if gun == null:
		return hint
	return tr(hint) + "\n" + tr("You carry one: %s (%s).") % [gun.display_name,
			tr(DamageMatrix.CLASS_NAMES[gun.damage_class])]

## Brief slow-motion payoff (e.g. boss death, area clear) AND the primitive
## behind the per-hit combat punch. Every freeze is kept with its own scale
## and its own real-time end; time runs at the slowest one still live and
## returns to 1.0 only when none is. So a kill's micro-freeze inside a longer
## beat deepens it for its 0.07 s and the beat carries on. Before, the newest
## freeze owned the restore and a kill snapped a 3 s breach scan, the
## ADRENALINE bullet-time or a boss-death beat back to full speed (#395).
## Returns an id for end_hit_stop. Real-time timers, so a freeze always ends
## even though the game clock is slowed. tests/hit_stop_probe.
var _freezes := {} ## freeze id -> its time scale, while it lasts
var _freeze_serial: int = 0
var _last_punch_ms: int = 0

func hit_stop(scale: float = 0.3, duration: float = 0.4) -> int:
	_freeze_serial += 1
	var id := _freeze_serial
	_freezes[id] = clampf(scale, 0.04, 1.0)
	_apply_freezes()
	# create_timer(sec, process_always, process_in_physics, ignore_time_scale)
	get_tree().create_timer(duration, true, false, true).timeout.connect(end_hit_stop.bind(id))
	return id

## End one freeze now (the breach scan's early exit). A freeze that has
## already ended, or been cleared by a menu, is a no-op.
func end_hit_stop(id: int) -> void:
	if _freezes.erase(id):
		_apply_freezes()

func _apply_freezes() -> void:
	var s := _killcam_scale
	for v in _freezes.values():
		s = minf(s, float(v))
	Engine.time_scale = s

## Rapid-fire combat hit-stop (per kill / heavy hit). Wall-clock rate-limited
## (real ms, immune to the freeze itself) so a horde of kills can't stutter the
## game into a slideshow. Only while actually playing.
func combat_hitstop(scale: float, duration: float) -> void:
	if current_state != State.PLAYING:
		return
	var now := Time.get_ticks_msec()
	if now - _last_punch_ms < 90:
		return
	_last_punch_ms = now
	hit_stop(scale, duration)

## Start a fresh campaign run from the first level at the chosen difficulty.
func start_campaign(diff: int = Difficulty.NORMAL) -> void:
	difficulty = diff
	reset_run()
	unlocked_weapons.clear() # fresh run starts with only the base arsenal
	equipped_weapon = ""     # ...armed with the default (pistol)
	# Armory resets with the run. Zero every declared track — a literal subset here
	# would silently leave the build-defining tracks (blast/leech/stamina) unlisted
	# (they still default to 0 via upgrade_level's .get, but the reset should cover
	# the same key set UPGRADE_DEFS declares).
	upgrades = {}
	for k in UPGRADE_DEFS:
		upgrades[k] = 0
	owned_mods.clear() # mods are run gear, like the Armory tracks
	weapon_mods = {}
	intro_played = false
	controls_taught = false # re-teach controls at the start of a fresh campaign
	level_index = 0
	max_level_reached = 0
	# A brand-new run must not inherit a stray death count from whatever level
	# the PREVIOUS run last died on — load_level()'s retry check alone can't
	# tell "same level, new run" apart from "same level, same run", so clear it
	# explicitly here, the one true "wipe everything" entry point.
	level_deaths = 0
	_deaths_level_id = ""
	run_hijacks = 0
	run_breaches = 0
	AIDirector.note_run_start() # the overlord's dossier counts every run you start
	go_to_level(campaign()[0], false)

## The opener is now a comic-panel flash instead of the old 3D story cutscene.
const INTRO_CUTSCENE := "res://scenes/cutscene/comic_intro.tscn"
const LEVEL_BRIEFING := "res://scenes/cutscene/level_comic_briefing.tscn"
const UPRISING_REVEAL := "res://scenes/cutscene/uprising_reveal.tscn"
## The finale's post-campaign victory sequence (procedural cutscene ->
## "Global Defense Net" broadcast -> credits), reached only when advance_level()
## runs out of campaign levels. It returns to main_menu.tscn itself once it
## ends or is skipped (see victory_cutscene.gd / credits.gd).
const VICTORY_CUTSCENE := "res://scenes/cutscene/victory_cutscene.tscn"
## Scene that builds a custom editor level from a .lvl data file (via
## `custom_level_path`). Campaign entries / paths ending in `.lvl` route here
## instead of being change_scene'd directly (a .lvl is JSON data, not a scene).
const LEVEL_CUSTOM := "res://scenes/levels/level_custom.tscn"
## Lightweight scene shown while a heavy level builds, so the main-thread build
## stall sits on a loading frame instead of a grey window. Reads `pending_scene`.
const LOADING_SCREEN := "res://scenes/ui/loading_screen.tscn"
var pending_scene: String = ""
## Levels that play a bespoke reveal cutscene instead of the standard briefing.
const CUTSCENE_FOR_LEVEL := {"sublevel": UPRISING_REVEAL}

## Enter a campaign level THROUGH its cutscene: level 1 gets the story intro,
## every other level gets a data-driven briefing (new enemies + objective + mood).
## The cutscene calls load_level() when it finishes/skips to enter the level.
## `rule` is another level's to play it by (RuleBook), from the campaign map.
func go_to_level(path: String, reset: bool = false, rule: String = "") -> void:
	current_level_path = path
	transfer = {"level": level_id_from_path(path), "rule": rule} if rule != "" else {}
	var found := campaign().find(path)
	if is_uprising() or is_transfer():
		found = -1 # an UPRISING sector or a TRANSFER borrows a campaign level; it is not campaign progress
	if found != -1:
		level_index = found
		max_level_reached = maxi(max_level_reached, found)
	if reset:
		reset_run()
	# The campaign enters a level here, then the briefing calls load_level(path, false),
	# which never rolls: before this, directives only rolled on a TRY AGAIN reload.
	if is_transfer():
		_set_directive("") # one thing to learn at a time
	else:
		roll_level_directive(path)
	set_state(State.PLAYING)
	if found != -1:
		save_progress()
	# Starting the game routes through the loading screen too — the cutscene
	# scripts preload full-page comic art, which otherwise stalls on a frozen menu.
	var lid := level_id_from_path(path)
	if lid == "01":
		_enter_level_scene(INTRO_CUTSCENE)
	elif CUTSCENE_FOR_LEVEL.has(lid) and not is_uprising(): # a run's sectors skip the story reveals
		_enter_level_scene(CUTSCENE_FOR_LEVEL[lid])
	else:
		_enter_level_scene(LEVEL_BRIEFING)

## "res://scenes/levels/level_gpt.tscn" -> "gpt"; level_suburb_boss -> "suburb_boss".
func level_id_from_path(path: String) -> String:
	return path.get_file().trim_prefix("level_").trim_suffix(".tscn")

# New-enemy tracking so briefings can flag first appearances.
var seen_enemy_types: Dictionary = {}

func has_seen_enemy(t: String) -> bool:
	return seen_enemy_types.has(t)

func mark_enemy_seen(t: String) -> void:
	seen_enemy_types[t] = true

# ---------- bestiary discovery (persistent, survives new campaigns) ----------
## Which enemy types the player has ever encountered in a real level. Unlocks the
## Encyclopedia entry for that hostile. Stored in its OWN file so it persists
## across runs and isn't wiped by reset_run() like the per-run seen tracking.

const BESTIARY_PATH := "user://bestiary.cfg"
var discovered_enemies: Dictionary = {}

func is_enemy_discovered(t: String) -> bool:
	return discovered_enemies.has(t)

func discovered_enemy_count() -> int:
	return discovered_enemies.size()

## Record an encounter; persists immediately when something new is learned.
func discover_enemy(t: String) -> void:
	if t == "" or discovered_enemies.has(t) or not EnemyCodex.has(t):
		return
	discovered_enemies[t] = true
	_save_bestiary()

## Unlock the WHOLE bestiary at once (the warp cheat shows off every enemy).
func discover_all_enemies() -> void:
	var changed := false
	for t in EnemyCodex.ORDER:
		if not discovered_enemies.has(t):
			discovered_enemies[t] = true
			changed = true
	if changed:
		_save_bestiary()

## Which weapons the player has ever actually held. Gates the Weapon Codex the
## same way the bestiary gates the Encyclopedia; persisted alongside it.
## Registered by the WeaponManager when a weapon lands in the rack (covers the
## base loadout, pickups and the warp cheat's full-arsenal grant alike).
var discovered_weapons: Dictionary = {}

func is_weapon_discovered(scene_path: String) -> bool:
	return discovered_weapons.has(scene_path)

func discover_weapon(scene_path: String) -> void:
	if scene_path == "" or discovered_weapons.has(scene_path):
		return
	discovered_weapons[scene_path] = true
	_save_bestiary()

func _load_bestiary() -> void:
	var cf := ConfigFile.new()
	if cf.load(BESTIARY_PATH) != OK:
		return
	for t in cf.get_value("bestiary", "discovered", []):
		discovered_enemies[str(t)] = true
	for w in cf.get_value("bestiary", "weapons", []):
		discovered_weapons[str(w)] = true

func _save_bestiary() -> void:
	var cf := ConfigFile.new()
	cf.set_value("bestiary", "discovered", discovered_enemies.keys())
	cf.set_value("bestiary", "weapons", discovered_weapons.keys())
	cf.save(BESTIARY_PATH)

## Load a specific level. `reset` wipes score/kills (used for replays); campaign
## advancement passes false so the running score carries across levels.
func load_level(scene_path: String, reset: bool = true) -> void:
	clear_checkpoint() # a fresh build of the level — any mid-level checkpoint is stale
	var retry := scene_path == _deaths_level_id # TRY AGAIN / Restart of the level we are on
	# Only wipe the death counter on a genuine new level, not a TRY-AGAIN retry
	# of the one we're already on (see _deaths_level_id's comment above).
	if scene_path != _deaths_level_id:
		level_deaths = 0
		_deaths_level_id = scene_path
	current_level_path = scene_path
	var found := campaign().find(scene_path)
	if is_transfer() and transfer_rule(level_id_from_path(scene_path)) == "":
		transfer = {} # another level: it is over
	if is_daily_op() or is_uprising() or is_transfer():
		found = -1 # a Daily Op, UPRISING sector or TRANSFER borrows a campaign level; it is not campaign progress (no save, no frontier)
	if is_uprising() and reset:
		# A retry inside a run (TRY AGAIN / Restart) replays the sector: the score
		# rewinds to what it was on entry, and the drafted patches stay the only mutators.
		reset = false
		score = int(uprising.get("sector_score", 0))
		score_changed.emit(score)
	if is_transfer():
		if not transfer.has("score"):
			transfer["score"] = score # what the armory took on the way in is spent
		if reset:
			reset = false # TRY AGAIN costs what the replay had earned, not the campaign's run
			score = int(transfer["score"])
			score_changed.emit(score)
	if found != -1:
		level_index = found
		max_level_reached = maxi(max_level_reached, found)
	if reset:
		var kept := directive
		reset_run()
		# This level's COMBAT DIRECTIVE: a retry of the level we are on (TRY AGAIN
		# with no checkpoint reloads with reset) keeps the one it started with; a
		# replay of another level rolls (skipping bosses). A Daily Op always runs
		# the directive its date picked.
		if is_daily_op():
			_set_directive(String(daily_op.get("directive", "")))
		elif retry:
			_set_directive(String(kept.get("id", "")))
		else:
			roll_level_directive(scene_path)
	reset_level_stats()
	set_state(State.PLAYING)
	if found != -1:
		save_progress() # checkpoint at the start of every campaign level
	# Codex entries are NOT pre-unlocked from the level roster here — hostiles
	# register themselves the first time the player actually meets one (enemy
	# engages or dies, see EnemyBase). The warp cheat still unlocks everything.
	# A custom editor level is JSON data (.lvl), not a scene — build it through
	# level_custom.tscn (same mechanism as the editor playtest / --level boot),
	# otherwise change_scene_to_file fails on the data file and leaves a black screen.
	# Both routes go via the loading screen: the level's procedural build stalls
	# the main thread, and the loading frame is what stays on screen during it.
	if scene_path.get_extension() == "lvl":
		custom_level_path = scene_path
		_enter_level_scene(LEVEL_CUSTOM)
	else:
		_enter_level_scene(scene_path)

## Switch to the loading screen, which paints a frame and then changes to
## `target` (a heavy level scene, or the cutscene/briefing leading into one).
## Keeps the grey-window stall off-screen.
func _enter_level_scene(target: String) -> void:
	pending_scene = target
	get_tree().change_scene_to_file(LOADING_SCREEN)

# ---------- save / checkpoint ----------

const SAVE_PATH := "user://savegame.cfg"

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

## Write a checkpoint of the current run so the player can Continue later.
func save_progress() -> void:
	if is_daily_op() or is_uprising() or is_transfer():
		return # a Daily Op is a one-off run: the campaign checkpoint stays as it was (#172)
	var cf := ConfigFile.new()
	cf.set_value("run", "level_index", level_index)
	cf.set_value("run", "max_level_reached", max_level_reached)
	cf.set_value("run", "difficulty", difficulty)
	cf.set_value("run", "score", score)
	cf.set_value("run", "kills", kills)
	cf.set_value("run", "unlocked_weapons", unlocked_weapons)
	cf.set_value("run", "equipped_weapon", equipped_weapon)
	cf.set_value("run", "upgrades", upgrades)
	cf.set_value("run", "owned_mods", owned_mods)
	cf.set_value("run", "weapon_mods", weapon_mods)
	# Persist which robots the briefings have introduced — otherwise a resumed
	# run re-plays every "NEW HOSTILE" close-up the player has already seen.
	cf.set_value("run", "seen_enemies", seen_enemy_types.keys())
	cf.set_value("run", "nemesis", nemesis) # the grudge survives a quit
	# Armory supplies are documented "permanent for the run" (player.gd re-applies
	# them every deploy) — a resumed run must not silently lose what was bought.
	cf.set_value("run", "supply_ammo", supply_ammo)
	cf.set_value("run", "supply_grenades", supply_grenades)
	cf.set_value("run", "supply_health", supply_health)
	cf.set_value("run", "night_vision", has_night_vision)
	# First-encounter coaching toasts (teach_once) fire once per run — persist
	# which keys already fired so a resumed run doesn't re-teach everything.
	cf.set_value("run", "taught", _taught.keys())
	cf.set_value("run", "run_hijacks", run_hijacks)
	cf.set_value("run", "run_breaches", run_breaches)
	cf.save(SAVE_PATH)

func load_progress() -> bool:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return false
	transfer = {} # the saved run is the campaign's own
	level_index = int(cf.get_value("run", "level_index", 0))
	max_level_reached = int(cf.get_value("run", "max_level_reached", level_index))
	difficulty = int(cf.get_value("run", "difficulty", Difficulty.NORMAL))
	score = int(cf.get_value("run", "score", 0))
	kills = int(cf.get_value("run", "kills", 0))
	unlocked_weapons.clear()
	for w in cf.get_value("run", "unlocked_weapons", []):
		unlocked_weapons.append(str(w))
	equipped_weapon = str(cf.get_value("run", "equipped_weapon", ""))
	var up: Dictionary = cf.get_value("run", "upgrades", {})
	for k in upgrades:
		upgrades[k] = int(up.get(k, 0))
	seen_enemy_types.clear()
	for t in cf.get_value("run", "seen_enemies", []):
		seen_enemy_types[str(t)] = true
	nemesis = cf.get_value("run", "nemesis", {})
	# Armory supplies (missing key on an old save -> the documented 0 default).
	supply_ammo = int(cf.get_value("run", "supply_ammo", 0))
	supply_grenades = int(cf.get_value("run", "supply_grenades", 0))
	supply_health = float(cf.get_value("run", "supply_health", 0.0))
	has_night_vision = bool(cf.get_value("run", "night_vision", false))
	run_hijacks = int(cf.get_value("run", "run_hijacks", 0))
	run_breaches = int(cf.get_value("run", "run_breaches", 0))
	# First-encounter coaching toasts already shown this run.
	_taught.clear()
	for k in cf.get_value("run", "taught", []):
		_taught[str(k)] = true
	owned_mods.clear()
	for m in cf.get_value("run", "owned_mods", []):
		if MOD_DEFS.has(str(m)):
			owned_mods.append(str(m))
	weapon_mods = {}
	var wm: Dictionary = cf.get_value("run", "weapon_mods", {})
	for p in wm:
		if owned_mods.has(str(wm[p])):
			weapon_mods[str(p)] = str(wm[p])
	return true

## Warm the level scenes the player is most likely to enter next while a menu
## is on screen, on the loading screen's own path (threaded, sub-threads), so
## its later request finds them loaded. The first campaign level pays ~13 s
## for the shared robot-model chunk every enemy scene preloads; paid here,
## behind the main menu, it is invisible. Idempotent: a path already in
## flight or loaded is left alone. Errors are ignored - the loading screen
## still does its own request and fallback (tests/warm_cache_probe).
## Probes opt in; a headless run (CI's --quit-after load-test, the probe
## suite) otherwise skips the warm-up, because quitting the engine with a
## threaded load in flight spams "Could not preload resource file" errors
## through teardown, and the strict scene-load gate would read those as real.
var allow_warm_headless: bool = false

## Scripts compiled by warm_scripts, held so the cache cannot drop them before
## the threaded load that needs them runs.
var _warm_held: Array[Script] = []

## Compile every script `path` depends on (through nested scenes and resources)
## on the MAIN thread, before it goes to load_threaded_request. A threaded load
## that has to compile scripts itself can wedge for good at THREAD_LOAD_IN_PROGRESS
## while the main thread runs on (#125): threaded_load_probe hung 10 times in 94
## solo runs from source, always on the first load of a large script graph
## (level_01's LevelBuilder graph, convoy_ride, the cutscenes), and 0 times in
## 60 with this warm-up first. Costs about 1 s on the main thread for those
## first loads from source, near nothing once compiled. Call it before every
## load_threaded_request.
## The wedge is an engine deadlock (#139, native stacks from a 4.7.2 symbol build):
## the loader thread compiles a script inside GDScriptCache::get_full_script, holding
## the cache mutex; a `preload()` in it (convoy_ride.gd -> brute.tscn) is spawned as a
## new pool task, which needs the same mutex for its own script, while the loader
## sleep-waits for it without yielding. Compiling on the main thread first means no
## worker ever compiles, so no worker holds that mutex while it waits. Still there
## on 4.8-stable: 3 hangs in 132 runs of `threaded_load_probe -- nowarm`.
func warm_scripts(path: String) -> void:
	_warm_scripts(path, {})

func _warm_scripts(path: String, seen: Dictionary) -> void:
	if seen.has(path):
		return
	seen[path] = true
	for d in ResourceLoader.get_dependencies(path):
		var p: String = d.get_slice("::", 2) if d.contains("::") else d
		if p.begins_with("uid://"):
			p = ResourceUID.get_id_path(ResourceUID.text_to_id(p))
		if p.ends_with(".gd"):
			var s := load(p) as Script
			if s and not _warm_held.has(s):
				_warm_held.append(s)
		elif p.ends_with(".tscn") or p.ends_with(".tres") or p.ends_with(".scn") or p.ends_with(".res"):
			_warm_scripts(p, seen)

func warm_level_cache() -> void:
	if DisplayServer.get_name() == "headless" and not allow_warm_headless:
		return
	var paths: Array[String] = []
	if campaign().size() > 0:
		paths.append(String(campaign()[0]))
	if has_save():
		var cf := ConfigFile.new()
		if cf.load(SAVE_PATH) == OK:
			var idx := clampi(int(cf.get_value("run", "level_index", 0)), 0, maxi(campaign().size() - 1, 0))
			var p := String(campaign()[idx])
			if not paths.has(p):
				paths.append(p)
	for p in paths:
		if not ResourceLoader.exists(p):
			continue
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			# use_sub_threads off, like the loading screen that joins this load (see its _go).
			warm_scripts(p) # compile on the main thread first (#125)
			ResourceLoader.load_threaded_request(p, "", false)

## Read the checkpoint WITHOUT loading it into the live run: what the main
## menu's Continue button shows (level title, campaign position, difficulty).
## Empty dictionary when there is no save. (Added by #85, dropped by the #92
## squash while main_menu.gd kept calling it; restored here.)
func peek_save() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return {}
	var idx := clampi(int(cf.get_value("run", "level_index", 0)), 0, maxi(campaign().size() - 1, 0))
	var id := level_id_from_path(String(campaign()[idx])) if campaign().size() > 0 else ""
	var diff := int(cf.get_value("run", "difficulty", Difficulty.NORMAL))
	return {
		"level_index": idx,
		"level_id": id,
		"title": LevelDefs.level_title(id) if id != "" else "",
		"difficulty": diff,
		"difficulty_label": String(DIFFICULTY_CONFIG.get(diff, DIFFICULTY_CONFIG[Difficulty.NORMAL]).get("label", "NORMAL")),
		"campaign_size": campaign().size(),
	}

func clear_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)

## Resume the saved run from the start of its checkpointed level.
func continue_campaign() -> void:
	if not load_progress():
		start_campaign()
		return
	intro_played = true # don't replay the opening broadcast on a resumed run
	level_index = clampi(level_index, 0, campaign().size() - 1)
	roll_level_directive(campaign()[level_index]) # the save keeps no directive: a resumed level rolls afresh
	load_level(campaign()[level_index], false)

func has_next_level() -> bool:
	if is_uprising():
		return int(uprising["sector"]) + 1 < (uprising["levels"] as Array).size()
	return level_index + 1 < campaign().size()

## Called by the level-complete "Continue" button.
func advance_level() -> void:
	if is_daily_op():
		finish_daily_op()
		return
	if is_uprising():
		_uprising_advance()
		return
	if is_transfer(): # back to where it was picked
		transfer = {}
		set_state(State.MENU)
		get_tree().change_scene_to_file("res://scenes/ui/campaign_map.tscn")
		return
	if has_next_level():
		go_to_level(campaign()[level_index + 1], false)
	else:
		# Campaign finished — clear the checkpoint exactly as before, but hand off
		# to the victory sequence (cutscene + broadcast + credits) instead of
		# dropping straight to the main menu. That sequence returns to
		# main_menu.tscn itself once it ends or is skipped.
		clear_save()
		set_state(State.MENU)
		# Route through the loading screen like every other scene change: the victory
		# cutscene builds its 3D dawn set synchronously in _ready, and swapping to it
		# DIRECTLY froze the main thread on a black frame ("hangs + goes dark after the
		# final boss"). The loading screen paints a frame first so the build stalls on
		# a proper loading screen instead.
		_enter_level_scene(VICTORY_CUTSCENE)

# ---------- DAILY OP (#172): one seeded level a day, best score + streak ----------
# @lat: [[meta-systems#Daily Op]]
## A Daily Op borrows one campaign level for a one-off run: the same level, directive
## and arsenal for every player on the same date, on HARD. It never touches the
## campaign: load_level skips the save and the progress bookkeeping while `daily_op`
## is set, and leaving restores the run state start_daily_op found (DAILY_RUN_KEYS),
## so Continue or the campaign map never inherit the op's difficulty or guns.
const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const DAILY_DIFFICULTY := Difficulty.HARD
const DAILY_RUN_KEYS := ["difficulty", "score", "kills", "unlocked_weapons", "equipped_weapon",
	"upgrades", "owned_mods", "weapon_mods", "supply_ammo", "supply_grenades", "supply_health", "has_night_vision",
	"nemesis", "level_index", "max_level_reached", "current_level_path", "intro_played",
	"controls_taught", "seen_enemy_types", "directive", "directive_id", "run_hijacks", "run_breaches"]
var daily_op: Dictionary = {}     ## the op being played ({} outside one)
var daily_result: Dictionary = {} ## the last clear's {score, best, new_best, streak} for the win screen
signal daily_completed ## a Daily Op clear was recorded into daily_result (Achievements)
var _daily_saved: Dictionary = {}

func is_daily_op() -> bool:
	return not daily_op.is_empty()

## The player's local date, "YYYY-MM-DD": a day is the player's day.
func today_string() -> String:
	return Time.get_date_string_from_system()

## The op for `date`, the same on every machine (String.hash and PCG32 are both
## deterministic): one non-boss campaign level other than the first, and a directive.
func daily_op_for(date: String) -> Dictionary:
	var camp := campaign()
	var pool: Array[String] = []
	for i in range(1, camp.size()):
		if not LevelDefs.level_is_boss(level_id_from_path(String(camp[i]))):
			pool.append(String(camp[i]))
	if pool.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = ("daily-op:" + date).hash()
	var level: String = pool[rng.randi() % pool.size()]
	var d: Dictionary = DIRECTIVES[rng.randi() % DIRECTIVES.size()]
	return {"date": date, "level": level, "directive": String(d["id"]),
		"title": LevelDefs.level_title(level_id_from_path(level)), "directive_name": String(d["name"]),
		"directive_desc": String(d["desc"])}

## The guns the campaign has handed out before `level`: every weapon offered on an
## earlier level (the starting rack comes from player.tscn; the level's own
## pickups spawn in it as usual).
func daily_arsenal(level: String) -> Array[String]:
	var out: Array[String] = []
	var camp := campaign()
	for i in range(0, maxi(camp.find(level), 0)):
		var def: Dictionary = LevelDefs.get_def(level_id_from_path(String(camp[i])))
		var scenes: Array[String] = []
		var w: Dictionary = def.get("weapon", {})
		if w.has("scene"):
			scenes.append(String(w["scene"]))
		for x in def.get("extra_weapons", []):
			scenes.append(String((x as Dictionary).get("scene", "")))
		for sc in scenes:
			if sc != "" and not out.has(sc) and not BASE_LOADOUT.has(sc):
				out.append(sc)
	return out

## Today's standing: {best (0 = no clear today), streak (0 once it has lapsed), cleared_today}.
func daily_record(date: String = "") -> Dictionary:
	if date == "":
		date = today_string()
	var cf := ConfigFile.new()
	cf.load(RECORDS_PATH)
	var last := String(cf.get_value("daily", "last_clear", ""))
	var streak := int(cf.get_value("daily", "streak", 0))
	if last != date and last != _day_before(date):
		streak = 0 # a streak is alive while its last clear was today or yesterday
	return {"best": int(cf.get_value("daily", "best_" + date, 0)), "streak": streak,
		"cleared_today": last == date}

## Fold a clear into records.cfg: the day's best score, and the streak of consecutive
## days with a clear (same day: unchanged; the day after the last: +1; a gap: 1).
func record_daily_clear(date: String, points: int) -> Dictionary:
	var cf := ConfigFile.new()
	cf.load(RECORDS_PATH) # keep the campaign and horde sections
	var prev := int(cf.get_value("daily", "best_" + date, 0))
	var last := String(cf.get_value("daily", "last_clear", ""))
	var streak := int(cf.get_value("daily", "streak", 0))
	if last != date:
		streak = streak + 1 if last == _day_before(date) else 1
	cf.set_value("daily", "best_" + date, maxi(prev, points))
	cf.set_value("daily", "last_clear", date)
	cf.set_value("daily", "streak", streak)
	cf.save(RECORDS_PATH)
	return {"score": points, "best": maxi(prev, points), "new_best": points > prev, "streak": streak}

func _day_before(date: String) -> String:
	var unix := Time.get_unix_time_from_datetime_string(date + "T12:00:00")
	return Time.get_date_string_from_unix_time(unix - 86400)

## Set up the op for `date` (today by default) and load it.
func start_daily_op(date: String = "") -> void:
	var op := daily_op_for(today_string() if date == "" else date)
	if op.is_empty():
		return
	if not is_daily_op(): # a restart from inside an op keeps the first snapshot
		_daily_saved = {}
		for k in DAILY_RUN_KEYS:
			var v = get(k)
			_daily_saved[k] = v.duplicate(true) if (v is Array or v is Dictionary) else v
	daily_op = op
	daily_result = {}
	difficulty = DAILY_DIFFICULTY
	unlocked_weapons.clear() # assigned in place: the typed array keeps its type
	unlocked_weapons.append_array(daily_arsenal(String(op["level"])))
	equipped_weapon = ""
	upgrades = {}
	for k in UPGRADE_DEFS:
		upgrades[k] = 0
	owned_mods.clear()
	weapon_mods = {}
	intro_played = true
	controls_taught = true
	load_level(String(op["level"]))

## The clear screen's button: leave the op and go back to the menu.
func finish_daily_op() -> void:
	end_daily_op()
	set_state(State.MENU)
	get_tree().change_scene_to_file(MAIN_MENU)

## Leave the op however it ended (cleared, quit, abandoned) and hand back the run
## state it replaced. The main menu calls this on every visit, so no path out of an
## op can leave it running.
func end_daily_op() -> void:
	if not is_daily_op():
		return
	for k in _daily_saved:
		set(k, _daily_saved[k])
	daily_op = {}
	_daily_saved = {}

# ---------- PLAYER REGISTRY (co-op) ----------
# @lat: [[player#Co-op]]
## The one place that finds players. Code that wants "the" player asks for the
## one that matters to it: the nearest to a position (a robot's target, a hazard's
## range check), or every player (damage zones, screen shake). With one player
## each answer is that player, so single-player play is unchanged.
## tests/coop_registry_probe fails on any direct get_first_node_in_group("player")
## left outside the allowed files.

## Co-op (#402): with co-op input on (PlayerInput.setup_coop), add player two to
## `level` beside the scene's own player one, same parent. The level then places
## it (1.6 m to player one's right) and splits the screen (SplitScreen.attach).
## A no-op solo, or when player two is already there.
func spawn_coop_partner(level: Node) -> Node3D:
	if not PlayerInput.coop_on or players().size() != 1:
		return null
	var p1 := players()[0]
	if not level.is_ancestor_of(p1):
		return null
	var p2: Node3D = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	p2.set("player_index", 1)
	p1.get_parent().add_child(p2)
	p2.global_transform = p1.global_transform
	p2.global_position += p1.global_basis.x * 1.6
	return p2

## Every player in the level, in player_index order. Typed, so `for p in players()`
## gives a Node3D (an untyped loop variable breaks `var x := p.method()` inference).
func players() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for p in get_tree().get_nodes_in_group("player"):
		if p is Node3D and is_instance_valid(p):
			out.append(p)
	out.sort_custom(func(a, b): return int(a.get("player_index") if a.get("player_index") != null else 0) < int(b.get("player_index") if b.get("player_index") != null else 0))
	return out

## Players that are not down.
func living_players() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for p in players():
		if not (p.has_method("is_down") and p.is_down()):
			out.append(p)
	return out

## Player one (null with no player): for the few things that follow one view.
func primary_player() -> Node3D:
	var ps := players()
	return ps[0] if not ps.is_empty() else null

## The living player nearest `pos`, or the nearest of any if all are down.
func nearest_player(pos: Vector3) -> Node3D:
	var pool := living_players()
	if pool.is_empty():
		pool = players()
	var best: Node3D = null
	var bd := INF
	for p in pool:
		var d := p.global_position.distance_squared_to(pos)
		if d < bd:
			bd = d
			best = p
	return best

## Shake every player within `reach` of `at`, fading to nothing at the edge
## (amount at the centre, scaled by `falloff`^1). The common camera-shake pattern.
func shake_players(at: Vector3, reach: float, amount: float) -> void:
	for p in players():
		if p.has_method("shake"):
			var d := p.global_position.distance_to(at)
			if d < reach:
				p.shake(clampf(1.0 - d / reach, 0.0, 1.0) * amount)

# ---------- UPRISING MODE: a seeded five-sector run with drafted patches ----------
# @lat: [[meta-systems#Uprising Mode]]
## A run borrows campaign levels the way a Daily Op does: a seed picks four non-boss
## sectors (in campaign order) and a boss to end on. Between sectors the player
## drafts one of three PATCHES, each a buff with a cost, folded into the directive
## mult getters (so every system that already honours a directive honours a patch).
## Deaths spend REBOOTS; the death after the last one ends the run. However a run
## ends, it banks COMPUTE into records.cfg, the persistent currency that pays for
## rerolls and that unlocks the rarer patches. Like a Daily Op it never touches the
## campaign save, and closing it restores the run state start_uprising found.
const UPRISING_DRAFT := "res://scenes/ui/uprising_draft.tscn"
const UPRISING_SECTORS := 5
## Deaths forgiven before the next one ends the run. A cleared sector repairs one
## spent reboot (up to the run's max_lives): the bot playtest (tests/uprising_playtest)
## spent both by sector 3 in 5 of 5 runs, and a sector is a whole campaign level.
const UPRISING_LIVES := 2
## Compute per reroll. A run banks ~30-120 (5 bot runs: 31, 45, 45, 65, 117), so at
## 10 a reroll was nearly free.
const UPRISING_REROLL_COST := 15
const UPRISING_SECTOR_COMPUTE := 5  ## compute banked per sector cleared
const UPRISING_CLEAR_COMPUTE := 20  ## bonus for clearing the boss sector
const UPRISING_SCORE_PER_COMPUTE := 100
const UPRISING_DIFFICULTY := Difficulty.NORMAL
const UPRISING_CLOSE_DELAY := 3.0 ## seconds the run-over screen holds before the menu
## Every patch is a buff with a cost. Multiplier keys fold into the directive getters
## (damage dealt, damage taken, move speed, loot); "upgrade" grants Armory ranks
## (capped at UPGRADE_MAX); "lives" adds reboots. "unlock" is lifetime compute
## earned before the patch enters the pool (0 = always offered): with ~60 a run,
## the three locked patches open around runs 2, 4 and 8.
const UPRISING_PATCHES := [
	{"id": "overclock", "name": "OVERCLOCKED CORES",
		"desc": "+35% damage dealt, but you take +25% more", "damage": 1.35, "incoming": 1.25},
	{"id": "hardened", "name": "HARDENED CHASSIS",
		"desc": "Take 35% less damage, but move 12% slower", "incoming": 0.65, "move": 0.88},
	{"id": "afterburner", "name": "AFTERBURNER FIRMWARE",
		"desc": "+22% move speed, but deal 10% less damage", "move": 1.22, "damage": 0.9},
	{"id": "scavenger", "name": "SCAVENGER SUBROUTINE",
		"desc": "Kills drop double loot, but you take +15% more damage", "pickup": 2.0, "incoming": 1.15},
	{"id": "leech", "name": "VAMPIRE PROTOCOL",
		"desc": "+3 LIFELEECH ranks, but you take +15% more damage", "upgrade": {"leech": 3}, "incoming": 1.15},
	{"id": "demolition", "name": "DEMOLITION PACKAGE",
		"desc": "+3 GRENADE POWER ranks, but guns deal 10% less damage", "upgrade": {"blast": 3}, "damage": 0.9},
	{"id": "rapid", "name": "RAPID LOADER",
		"desc": "+3 MAGAZINE and +3 RELOAD ranks, but move 10% slower", "upgrade": {"mag": 3, "reload": 3}, "move": 0.9},
	{"id": "backup", "name": "COLD BACKUP",
		"desc": "+1 reboot, but deal 15% less damage", "lives": 1, "damage": 0.85, "unlock": 100},
	{"id": "berserk", "name": "BERSERK.EXE",
		"desc": "+60% damage dealt, but you take +60% more", "damage": 1.6, "incoming": 1.6, "unlock": 250},
	{"id": "marathon", "name": "MARATHON KERNEL",
		"desc": "+3 STAMINA ranks and +12% move speed, but you take +20% more damage", "upgrade": {"stamina": 3}, "move": 1.12, "incoming": 1.2, "unlock": 500},
]
var uprising: Dictionary = {}        ## the run being played ({} outside one)
var uprising_result: Dictionary = {} ## the last closed run: {won, sectors, score, compute, best, new_best}
var uprising_records_path: String = RECORDS_PATH ## where compute and bests persist (probes redirect it)
signal uprising_closed(result: Dictionary) ## a run banked and ended, won or lost (Achievements)
var _uprising_saved: Dictionary = {}

func is_uprising() -> bool:
	return not uprising.is_empty()

## True once the run has died past its last reboot (the close is on its way).
func uprising_run_over() -> bool:
	return is_uprising() and bool(uprising.get("over", false))

## The patch definition for `id` ({} if unknown).
func uprising_patch(id: String) -> Dictionary:
	for p in UPRISING_PATCHES:
		if String(p["id"]) == id:
			return p
	return {}

## The sectors for `run_seed`, the same on every machine: four non-boss campaign
## levels other than the first, in campaign order, then a boss.
func uprising_plan(run_seed: int) -> Array:
	var camp := campaign()
	var pool: Array = []
	var bosses: Array = []
	for i in range(1, camp.size()):
		var path := String(camp[i])
		if LevelDefs.level_is_boss(level_id_from_path(path)):
			bosses.append(path)
		else:
			pool.append(path)
	if pool.size() < UPRISING_SECTORS - 1 or bosses.is_empty():
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = ("uprising:%d" % run_seed).hash()
	var picked: Array = []
	while picked.size() < UPRISING_SECTORS - 1:
		var p = pool[rng.randi() % pool.size()]
		if not picked.has(p):
			picked.append(p)
	picked.sort_custom(func(x, y): return camp.find(x) < camp.find(y))
	picked.append(bosses[rng.randi() % bosses.size()])
	return picked

## Persistent standing: {compute (spendable), earned (lifetime), best (most sectors
## cleared), runs, clears}.
func uprising_record() -> Dictionary:
	var cf := ConfigFile.new()
	cf.load(uprising_records_path)
	return {"compute": int(cf.get_value("uprising", "compute", 0)),
		"earned": int(cf.get_value("uprising", "earned", 0)),
		"best": int(cf.get_value("uprising", "best", 0)),
		"runs": int(cf.get_value("uprising", "runs", 0)),
		"clears": int(cf.get_value("uprising", "clears", 0))}

func _uprising_write(fields: Dictionary) -> void:
	var cf := ConfigFile.new()
	cf.load(uprising_records_path) # keep the campaign, horde and daily sections
	for k in fields:
		cf.set_value("uprising", k, fields[k])
	cf.save(uprising_records_path)

## Add spendable compute (negative spends it).
func _uprising_add_compute(n: int) -> void:
	_uprising_write({"compute": maxi(int(uprising_record()["compute"]) + n, 0)})

## The patches a draft may offer: unlocked by lifetime compute, not already owned.
func _uprising_pool() -> Array:
	var earned := int(uprising_record()["earned"])
	var owned: Array = uprising.get("patches", [])
	var out: Array = []
	for p in UPRISING_PATCHES:
		if int(p.get("unlock", 0)) <= earned and not owned.has(String(p["id"])):
			out.append(String(p["id"]))
	return out

## Roll three distinct offers, seeded by the run, the sector and the reroll count,
## so a seed replays the same drafts.
func _uprising_roll_offers() -> void:
	var pool := _uprising_pool()
	var rng := RandomNumberGenerator.new()
	rng.seed = ("uprising-draft:%d:%d:%d" % [int(uprising["seed"]), int(uprising["sector"]), int(uprising.get("rerolls", 0))]).hash()
	var offers: Array = []
	while offers.size() < mini(3, pool.size()):
		var id = pool[rng.randi() % pool.size()]
		if not offers.has(id):
			offers.append(id)
	uprising["offers"] = offers

## Spend compute on a fresh set of offers. False (nothing spent) when the bank is
## short or no different set is possible.
func uprising_reroll() -> bool:
	if not is_uprising() or int(uprising_record()["compute"]) < UPRISING_REROLL_COST:
		return false
	var before: Array = uprising.get("offers", [])
	if _uprising_pool().size() <= before.size():
		return false
	for i in 8: # a reroll must change the offers; the seed walks until it does
		uprising["rerolls"] = int(uprising.get("rerolls", 0)) + 1
		_uprising_roll_offers()
		if uprising["offers"] != before:
			break
	_uprising_add_compute(-UPRISING_REROLL_COST)
	return true

## The product of `key` over the run's patches (1.0 outside a run).
func uprising_mult(key: String) -> float:
	var m := 1.0
	for id in uprising.get("patches", []):
		m *= float(uprising_patch(String(id)).get(key, 1.0))
	return m

## Set up a run for `run_seed` and deploy to sector 1.
func start_uprising(run_seed: int) -> void:
	var plan := uprising_plan(run_seed)
	if plan.is_empty():
		return
	end_daily_op() # the two borrowed-level modes never stack
	if not is_uprising(): # a restart from inside a run keeps the first snapshot
		_uprising_saved = {}
		for k in DAILY_RUN_KEYS:
			var v = get(k)
			_uprising_saved[k] = v.duplicate(true) if (v is Array or v is Dictionary) else v
	uprising = {"seed": run_seed, "levels": plan, "sector": 0, "patches": [], "offers": [],
		"lives": UPRISING_LIVES, "max_lives": UPRISING_LIVES, "rerolls": 0, "over": false, "sector_score": 0}
	uprising_result = {}
	difficulty = UPRISING_DIFFICULTY
	reset_run()
	unlocked_weapons.clear() # assigned in place: the typed array keeps its type
	upgrades = {}
	for k in UPGRADE_DEFS:
		upgrades[k] = 0
	owned_mods.clear()
	weapon_mods = {}
	equipped_weapon = ""
	intro_played = true
	controls_taught = true
	level_deaths = 0
	_deaths_level_id = ""
	_uprising_write({"runs": int(uprising_record()["runs"]) + 1})
	AIDirector.note_run_start()
	_uprising_deploy()

## Enter the current sector: hand over the guns the campaign gives out before it
## (the run's arsenal only grows) and go through the briefing like a campaign level.
func _uprising_deploy() -> void:
	var path := String(uprising["levels"][int(uprising["sector"])])
	for sc in daily_arsenal(path):
		if not unlocked_weapons.has(sc):
			unlocked_weapons.append(sc)
	uprising["sector_score"] = score # a retry of this sector rewinds the score here
	go_to_level(path, false)

## A cleared sector: open the draft, or close the run won after the boss.
func _uprising_advance() -> void:
	uprising["sector"] = int(uprising["sector"]) + 1
	if int(uprising["sector"]) >= (uprising["levels"] as Array).size():
		_close_uprising(true)
		return
	uprising["lives"] = mini(int(uprising["lives"]) + 1, int(uprising["max_lives"])) # a clear repairs one reboot
	uprising["rerolls"] = 0
	_uprising_roll_offers()
	set_state(State.MENU)
	get_tree().change_scene_to_file(UPRISING_DRAFT)

## The draft's pick: take the patch, apply its one-off grants, deploy.
func uprising_pick(id: String) -> void:
	if not is_uprising() or not (uprising.get("offers", []) as Array).has(id):
		return
	var p := uprising_patch(id)
	(uprising["patches"] as Array).append(id)
	uprising["offers"] = []
	uprising["lives"] = int(uprising["lives"]) + int(p.get("lives", 0))
	uprising["max_lives"] = int(uprising["max_lives"]) + int(p.get("lives", 0))
	var ups: Dictionary = p.get("upgrade", {})
	for k in ups:
		upgrades[k] = mini(int(upgrades.get(k, 0)) + int(ups[k]), UPGRADE_MAX)
	upgrades_changed.emit()
	_uprising_deploy()

## A death inside a run: spend a reboot, or end the run after a short beat.
func _uprising_on_death() -> void:
	if int(uprising["lives"]) > 0:
		uprising["lives"] = int(uprising["lives"]) - 1
		return
	uprising["over"] = true
	var t := get_tree().create_timer(UPRISING_CLOSE_DELAY, true, false, true)
	t.timeout.connect(func() -> void:
		if uprising_run_over():
			_close_uprising(false))

## Bank the run and hand back the state it replaced, then go to the menu.
func _close_uprising(won: bool) -> void:
	if not is_uprising():
		return
	var cleared := int(uprising["sector"])
	var gained := score / UPRISING_SCORE_PER_COMPUTE + cleared * UPRISING_SECTOR_COMPUTE \
		+ (UPRISING_CLEAR_COMPUTE if won else 0)
	var rec := uprising_record()
	_uprising_write({"compute": int(rec["compute"]) + gained, "earned": int(rec["earned"]) + gained,
		"best": maxi(int(rec["best"]), cleared), "clears": int(rec["clears"]) + (1 if won else 0)})
	uprising_result = {"won": won, "sectors": cleared, "of": (uprising["levels"] as Array).size(),
		"score": score, "compute": gained, "best": maxi(int(rec["best"]), cleared),
		"new_best": cleared > int(rec["best"]), "patches": (uprising["patches"] as Array).duplicate()}
	end_uprising()
	uprising_closed.emit(uprising_result)
	set_state(State.MENU)
	get_tree().change_scene_to_file(MAIN_MENU)

## Leave a run however it ended and restore what it replaced. The main menu calls
## this on every visit (banking an abandoned run first), so no path out leaves one running.
func end_uprising() -> void:
	if not is_uprising():
		return
	for k in _uprising_saved:
		set(k, _uprising_saved[k])
	uprising = {}
	_uprising_saved = {}

## The main menu's guard: a run left through Quit to Menu counts as lost and banks.
func abandon_uprising() -> void:
	if is_uprising():
		var cleared := int(uprising["sector"])
		var gained := score / UPRISING_SCORE_PER_COMPUTE + cleared * UPRISING_SECTOR_COMPUTE
		var rec := uprising_record()
		_uprising_write({"compute": int(rec["compute"]) + gained, "earned": int(rec["earned"]) + gained,
			"best": maxi(int(rec["best"]), cleared)})
		uprising_result = {"won": false, "sectors": cleared, "of": (uprising["levels"] as Array).size(),
			"score": score, "compute": gained, "best": maxi(int(rec["best"]), cleared),
			"new_best": cleared > int(rec["best"]), "patches": (uprising["patches"] as Array).duplicate()}
		end_uprising()

var last_killer: String = "" ## Kill-feed label of whatever downed the player (death recap).

## Co-op (#402): a player went down while a partner still stands. Not a death:
## the level plays on and the partner can revive them (Player.REVIVE_TIME).
signal player_downed(p: Node3D)
signal player_revived(p: Node3D)

func on_player_downed(p: Node3D) -> void:
	var n := int(p.get("player_index")) + 1
	skirmish_event.emit(tr("PLAYER %d DOWN") % n, tr("Hold interact beside them to revive."))
	player_downed.emit(p)

func on_player_revived(p: Node3D) -> void:
	skirmish_event.emit(tr("PLAYER %d BACK UP") % (int(p.get("player_index")) + 1), "")
	player_revived.emit(p)

func on_player_died(killer: String = "") -> void:
	last_killer = killer
	level_deaths += 1 # counted once per death regardless of which respawn path follows
	AIDirector.note_death(killer) # counts the death; only cleared levels teach the dossier
	if is_uprising():
		_uprising_on_death()
	set_state(State.GAME_OVER)
	player_died.emit()

# ---------- nemesis (the elite that killed you comes back for more) ----------
## When an ELITE kills the player it gets PROMOTED: a name, a rank, and a
## standing grudge. It returns in later levels (a spawner substitutes it in,
## bigger and meaner) until the player puts it down — then the grudge is
## settled for a rank-scaled score bonus. Killing the player again promotes
## it further. One nemesis at a time; persisted with the run save.
signal nemesis_spawned(title: String) ## The grudge-holder just warped in — HUD callout.
signal nemesis_down(title: String, points: int) ## Grudge settled — HUD payoff.

var nemesis: Dictionary = {} ## {"name","kind","scene","rank"} — empty = no standing grudge.
var _nemesis_spawned_this_level: bool = false

const NEMESIS_RANK_MAX := 5
const NEMESIS_CALLSIGNS := [
	"GRAVEDIGGER", "WIDOWMAKER", "BONESAW", "BLACKOUT", "HEXBANE",
	"IRONCLAD", "DEADLOCK", "VULTURE", "SCRAPLORD", "NULLPOINT",
	"OVERKILL", "COLDBOOT", "SEGFAULT", "WARCRIME.EXE", "STACKSMASHER",
]

## Called with whatever node killed the player. An elite gets promoted to
## nemesis; a returning nemesis that scores AGAIN ranks up instead.
func record_nemesis_killer(source: Node) -> void:
	var eb := source as EnemyBase
	if eb == null:
		return
	if eb.nemesis_name != "" and not nemesis.is_empty():
		nemesis["rank"] = mini(int(nemesis.get("rank", 1)) + 1, NEMESIS_RANK_MAX)
		return
	if eb.elite == "" or not nemesis.is_empty():
		return # only elites earn a promotion, and one grudge at a time
	nemesis = {
		"name": "%s-%d '%s'" % [["KX", "VX", "RZ", "QT", "DX"].pick_random(), randi_range(100, 999), NEMESIS_CALLSIGNS.pick_random()],
		"kind": eb.elite,
		"scene": eb.scene_file_path,
		"rank": 1,
	}

## A spawner asks: should MY spawn come back as the nemesis? (Once per level.)
func nemesis_due() -> bool:
	return not nemesis.is_empty() and not _nemesis_spawned_this_level \
		and String(nemesis.get("scene", "")) != ""

## Claim the level's single nemesis spawn slot; returns the grudge data.
func claim_nemesis_spawn() -> Dictionary:
	_nemesis_spawned_this_level = true
	return nemesis

func announce_nemesis() -> void:
	nemesis_spawned.emit(String(nemesis.get("name", "NEMESIS")))

## The nemesis went down — settle the grudge: rank-scaled bonus, slate wiped.
func nemesis_slain() -> void:
	var rank: int = int(nemesis.get("rank", 1))
	var title: String = String(nemesis.get("name", "NEMESIS"))
	var bonus := 500 * rank
	add_score(bonus)
	nemesis_down.emit(title, bonus)
	nemesis = {}

func on_level_complete() -> void:
	_reset_combo()
	# Snapshot the director's read NOW (its profile resets at the next level's
	# start) — the next briefing shows it as intercepted ROBOT OS patch notes.
	# Fold it into the long-term dossier first, so a countermeasure earned on this
	# level is announced in the very patch that ships it.
	AIDirector.fold_level()
	pending_patch_notes = _build_patch_notes()
	grade_level() # emits level_graded for the end screen
	if is_daily_op():
		daily_result = record_daily_clear(String(daily_op["date"]), score)
		daily_completed.emit()
	set_state(State.LEVEL_COMPLETE)
	level_completed.emit()

# ---------- in-fiction patch notes (the machine's changelog, intercepted) ----------
## Between levels the enemy "ships a patch" against how you actually played:
## the AI Director's counter-read, security incidents (hijacks), and any
## standing nemesis get staged as a ROBOT OS changelog on the next briefing.
var pending_patch_notes: Array = []
var level_hijacks: int = 0 ## HIJACK charges that landed this level (a security incident).
## Campaign-run counts the finale's choice reads (StoryArc.ending_open): robots you
## took over, and machines you NETWORK BREACHed. Saved with the run.
var run_hijacks: int = 0
var run_breaches: int = 0

signal paradox          ## the last sleeper of a Time Slip level was unmade (Achievements)
signal quick_study      ## the exam of The Training Loop passed in few epochs (Achievements)
signal sample_efficient           ## DQN beaten at Breakout before its 13th ball (Breakout)
signal instrumental              ## a paperclip maximizer deleted at its full size (Maximizer)
signal employee_of_the_month    ## through The Imitation Game in the first box (OfficeHall)
signal escape_velocity           ## down The Loss Landscape without stopping in either minimum (LossLandscape)
signal acausal                  ## Roko's Basilisk gone without ever having been more than half real (Basilisk)
signal cooperated ## every prisoner that can be trusted left on the player's side (PrisonersDilemma)
signal three_laws ## SPD-13 pulled a player out, and its guard ended with it in one piece (Runaround)
signal generalized ## robots destroyed with Dropout.WIDE different guns in one DROPOUT (Achievements)
signal prompt_engineered         ## a giant titanium war mech that came out of the noise friendly (TextToRobot)
signal multi_track               ## the points thrown under a tram: it went down both lines (TrolleyProblem)
signal halted                    ## a Game of Life emptied for good before its 30th generation (GameOfLife)
signal hand_of_god               ## a wedge between two black stones: move 78 (AlphaGo)
signal checkmate        ## DeepBlue's king had nowhere to go (Achievements)
signal promoted         ## a player crossed DeepBlue's board as a pawn (Achievements)
signal hung_jury        ## THE DEBATE closed before either half came back (Achievements)
signal home_won(yours: int) ## a smart home of Maple Grove has read the paper; how many are the player's now
signal street_won         ## the homeowners' association voted for the player (PaperRound; Achievements)
signal line_culled(age: int) ## a parent shot out of Last Stand's gene pool, its line `age` generations old (Achievements, MachineFeed)
signal absolute_zero    ## five frozen robots broken in one cold front (Achievements)
signal feed_forward     ## the DEEP LEARNER has had five robots in one level (Achievements)
signal all_you_need     ## three thrown robots burned by the ATTENTION HEAD in one level (Achievements)
signal crowd_ruled(id: String, upset: bool) ## the chat voted a rule in (CrowdVote); upset: the player's won
signal ratioed          ## three polls won against the chat in one level (Achievements)
signal law_passed(kind: String, virtue: String) ## a law of the CONSTITUTION is in force
signal lift_answered(right: bool) ## the player said what is made up on a floor of the DreamLift, or that nothing is
signal context_lost(times: int) ## the robots of the Uplink no longer have a line about a player (ContextWindow)
signal lost_in_the_middle ## five times in one level (Achievements)
signal model_kill(times: int) ## a robot was destroyed through its piece in the WorldModel; how many in this level (Achievements, MachineFeed)
const SPAGHETTI := 8      ## robots of one level a singularity has to have had
signal spaghetti_code     ## ... and now it has (EventHorizon, Achievements)
signal memory_broken(how_many: int) ## a snow globe of ARCHON's was shot, the so-manieth (ArchonMemory, Achievements, MachineFeed)
signal model_bomb       ## a grenade was thrown onto the WorldModel (MachineFeed)
signal rounding_error ## BEHEMOTH-X was brought down at one bit (FewerBits, Achievements)
signal bad_call ## APEX ENDOFRAME got a gun without a magazine (ToolUse, Achievements)
signal one_stone ## DAVID brought GOLIATH down himself (Distillation, Achievements)
signal corrupt_save ## a target came out of a save that a player had spoilt (SaveState, Achievements)
signal circular_reasoning ## ten ants of Relay Node 9 went round in one ring at once (AntColony, Achievements)
signal object_permanence ## three robots of one level looked away from until they were sheep (ForgetfulWorld, Achievements)
signal phantom_braking ## four self-driving cars in one pile-up (RoboCar, Achievements)
signal garbage_out ## a player has blown weights up under five robots of one level (ModelMerge, Achievements)
signal ground_truth ## five robots of one level fell while they were in no picture, only in the water (Watermark, Achievements)
signal model_collapse ## five robots of one level fell to robots that made things up (Temperature, Achievements)
signal out_of_distribution ## a player has perplexed the Foundry eight times (NextToken, Achievements)
signal unsubscribed      ## not one robot at work in Sector 45 heard the order (DayShift, Achievements)
signal nothing_made_up  ## the DreamLift ridden to its end without one wrong answer (Achievements)
signal constitutional   ## HELPFUL, HARMLESS and HONEST have all been law in one level (Achievements)
signal routing_error    ## four experts broken while the router had them frozen (Achievements)
signal minimum_viable   ## a robot left LINE 04 with no legs, no guns and no face (Achievements)
signal unlearned        ## and it was destroyed (Achievements)
signal in_the_pocket    ## five robots destroyed in one unbroken run on the beat (Achievements)
signal unheard          ## the breaker of Lights Out was thrown without a shot fired (Achievements)
signal robot_hijacked   ## a HIJACK charge took a robot (Achievements)
signal network_breached ## a NETWORK BREACH took a machine (Achievements)
signal ending_recorded(id: String) ## the finale's choice was made (Achievements)

func note_hijack() -> void:
	level_hijacks += 1
	run_hijacks += 1
	robot_hijacked.emit()

func note_breach() -> void:
	run_breaches += 1
	network_breached.emit()

# ---------- endings seen (persistent, records.cfg [endings]) ----------
var endings_path: String = RECORDS_PATH ## probes redirect it

func endings_seen() -> Array:
	var cf := ConfigFile.new()
	cf.load(endings_path)
	return cf.get_value("endings", "seen", [])

func record_ending(id: String) -> void:
	var cf := ConfigFile.new()
	cf.load(endings_path) # keep the other sections
	var seen: Array = cf.get_value("endings", "seen", [])
	if not seen.has(id):
		seen.append(id)
	cf.set_value("endings", "seen", seen)
	cf.save(endings_path)
	ending_recorded.emit(id)

func _build_patch_notes() -> Array:
	var notes: Array = AIDirector.patch_notes()
	if level_hijacks > 0:
		notes.append("! SECURITY: %d unit(s) lost to hostile firmware injection. Loyalty-core patch: IN DEVELOPMENT." % level_hijacks)
	if not nemesis.is_empty():
		notes.append("! UNIT %s refused decommission order. Status: HUNTING. Interference is not advised." % String(nemesis.get("name", "UNKNOWN")))
	return notes

## The next briefing takes the changelog exactly once.
func consume_patch_notes() -> Array:
	var n := pending_patch_notes
	pending_patch_notes = []
	return n

# ---------------------------------------------------------------------
# Level tasks. A level registers an ordered checklist (kill all, find the
# keycard, destroy the core, …). The exit Portal stays sealed until every
# task is done. Each task is {id:String, label:String, done:bool}.
# ---------------------------------------------------------------------

var level_tasks: Array = []

## True while the player shoulders a haul payload (HaulPayload): player.gd caps
## them at CARRY_SPEED_MULT x walk and blocks sprint, dash and grapple.
var carrying: bool = false
const CARRY_SPEED_MULT := 0.72

func reset_tasks() -> void:
	level_tasks.clear()
	carrying = false
	level_bonus = {}
	tasks_changed.emit()

# ---------- optional bonus objective (BonusObjective) ----------
## A level's optional challenge. Deliberately NOT in level_tasks: it never counts
## toward the exit lock. {label, score, state: "live" | "won" | "failed"}; empty
## when the level authors none.
var level_bonus: Dictionary = {}

func set_bonus(label: String, score_value: int) -> void:
	level_bonus = {"label": label, "score": score_value, "state": "live"}
	tasks_changed.emit()

func bonus_win() -> void:
	if level_bonus.get("state", "") != "live":
		return
	level_bonus["state"] = "won"
	add_score(int(level_bonus.get("score", 0)))
	skirmish_event.emit("BONUS COMPLETE", String(level_bonus.get("label", "")))
	tasks_changed.emit()

func bonus_fail() -> void:
	if level_bonus.get("state", "") != "live":
		return
	level_bonus["state"] = "failed"
	skirmish_event.emit("BONUS LOST", String(level_bonus.get("label", "")))
	tasks_changed.emit()

## `goal` > 0 gives the task a progress meter (e.g. shards collected, seconds
## held); the HUD shows it as (n/goal) and the task auto-completes at goal.
## `staged` marks a later mission stage: it counts toward the exit lock and is
## listed on the HUD (dimmed glyph), but its objects don't exist yet — the level
## unstages it when its prerequisites complete.
func register_task(id: String, label: String, goal: float = 0.0, staged: bool = false) -> void:
	for t in level_tasks:
		if t["id"] == id:
			return
	level_tasks.append({"id": id, "label": label, "done": false, "progress": 0.0, "goal": goal, "staged": staged})
	tasks_changed.emit()

## A staged task's prerequisites are done — it just went live in the world.
func unstage_task(id: String) -> void:
	for t in level_tasks:
		if t["id"] == id and t.get("staged", false):
			t["staged"] = false
			tasks_changed.emit()
			return

func complete_task(id: String) -> void:
	for t in level_tasks:
		if t["id"] == id and not t["done"]:
			t["done"] = true
			t["progress"] = t["goal"]
			task_completed.emit(t["label"])
			tasks_changed.emit()
			# "Area cleared" cinematic beat when the last hostile drops.
			if id == "kill_all":
				hit_stop(0.45, 0.6)
			# A finished task is the level's natural beat (kill-all, keycard, core, …)
			# — checkpoint here so a later death resumes at this progress instead of
			# the level's very start.
			set_checkpoint()
			return

## Rewrite a task's HUD label in place (an escape countdown carries its
## remaining seconds here, since a progress meter reads as counting up).
func relabel_task(id: String, label: String) -> void:
	for t in level_tasks:
		if t["id"] == id and t["label"] != label:
			t["label"] = label
			tasks_changed.emit()
			return

## Set a progress task's value; auto-completes when it reaches the goal.
func set_task_progress(id: String, value: float) -> void:
	for t in level_tasks:
		if t["id"] == id and not t["done"]:
			t["progress"] = clampf(value, 0.0, t["goal"])
			if t["goal"] > 0.0 and t["progress"] >= t["goal"]:
				complete_task(id)
			else:
				tasks_changed.emit()
			return

func advance_task(id: String, amount: float = 1.0) -> void:
	for t in level_tasks:
		if t["id"] == id and not t["done"]:
			set_task_progress(id, t["progress"] + amount)
			return

func is_task_done(id: String) -> bool:
	for t in level_tasks:
		if t["id"] == id:
			return t["done"]
	return false

func has_task(id: String) -> bool:
	for t in level_tasks:
		if t["id"] == id:
			return true
	return false

## All registered tasks finished. Empty list counts as done (no requirements).
func all_tasks_done() -> bool:
	for t in level_tasks:
		if not t["done"]:
			return false
	return true

func incomplete_task_labels() -> Array:
	var out: Array = []
	for t in level_tasks:
		if not t["done"]:
			out.append(t["label"])
	return out

# ---------------------------------------------------------------------
# Mid-level checkpoint. A LIGHTWEIGHT, IN-MEMORY respawn point — no disk write
# (see save_progress() above for the real per-LEVEL save). Long/boss levels
# used to answer every death with a full level reload; this lets a death
# resume from the last task completed or boss arena entered instead. World
# state is left exactly as the death found it — enemy health/positions,
# dropped loot and completed tasks are NOT reset — only the player comes back.
# That's deliberate: undoing kills on a death would let a boss (or a whole
# arena) be farmed down for free by dying on purpose. Cleared on every fresh
# level load so a stale checkpoint can never leak into the next level.
# ---------------------------------------------------------------------

signal checkpoint_set ## HUD pops a small "CHECKPOINT" toast.
signal log_found(title: String, text: String, accent: Color) ## A level's log was found (LoreTerminal): the HUD types it out (LogPanel).

## Opaque blob built by Player.checkpoint_snapshot(); {} means "none yet" — a
## death before the first checkpoint falls back to the old full level reload.
var checkpoint: Dictionary = {}

func has_checkpoint() -> bool:
	return not checkpoint.is_empty()

func clear_checkpoint() -> void:
	checkpoint.clear()

## Snapshot the player's respawn state right now. Called on every task
## completion (a level's natural beats — kill-alls, keycards, core
## destructions, …) and when a boss arena is announced, so mid-level and boss
## fights always get a sane restart point instead of only the level's start.
func set_checkpoint() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("checkpoint_snapshot"):
		return
	checkpoint = player.checkpoint_snapshot()
	checkpoint_set.emit()

## Respawn the CURRENT player instance at the checkpoint in place — no scene
## reload. Falls back to a full level reload if there's no checkpoint or no
## player to respawn (defensive; the HUD only calls this when has_checkpoint()
## is already true).
func respawn_at_checkpoint() -> void:
	var ps := players()
	if not has_checkpoint() or ps.is_empty() or not ps[0].has_method("respawn_from_checkpoint"):
		load_level(current_level_path, false)
		return
	set_state(State.PLAYING)
	# Every player comes back (co-op, #402): the snapshot is player one's, and each
	# partner stands 1.6 m to their right, as at the level spawn.
	for p in ps:
		var data := checkpoint.duplicate()
		var idx := int(p.get("player_index"))
		if idx > 0:
			var right := Basis(Vector3.UP, float(checkpoint.get("rotation_y", 0.0))).x
			data["position"] = Vector3(checkpoint.get("position", p.global_position)) + right * 1.6 * idx
		p.respawn_from_checkpoint(data)

# ---------------------------------------------------------------------
# Difficulty scaling. Levels call apply_level_scaling(self) at the end of
# their _ready to adjust enemy COUNT. Enemy STRENGTH (health / attack
# cadence / move speed) is applied per-spawn inside EnemySpawner so it
# covers hand-placed and code-spawned enemies alike. Supply availability
# (pickup_mult) is applied per-kill in EnemyBase._drop_loot.
# ---------------------------------------------------------------------

## Scale a freshly built level to the active difficulty. Every tier changes the
## count: EASY keeps 0.5 of the spawners, NORMAL 0.82 (5 of desert's 28 go, one
## of them a deck sniper, #576), HARD clones up to 1.3.
## Supply availability is no longer scaled here: pickups drop from kills, and
## EnemyBase._drop_loot applies pickup_mult to its drop chance directly.
func apply_level_scaling(level: Node) -> void:
	var cfg := difficulty_config()
	_scale_enemy_count(level, cfg.get("enemy_count_mult", 1.0))

func _collect_spawners(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is EnemySpawner:
			out.append(c)
		_collect_spawners(c, out)

## Plentiful grunt types — thinned first on lower difficulties so rarer special
## enemies (spider, brute, gunner, mender, …) stay in the mix.
const COMMON_ENEMIES := ["drone", "android", "seeker", "skitter"]

## Lower rank = removed first when thinning. Common+trigger goes first, rare and
## hand-placed enemies last, so Easy still shows the full roster.
func _cull_rank(s: EnemySpawner) -> int:
	var path: String = s.enemy_scene.resource_path if s.enemy_scene else ""
	var common := false
	for c in COMMON_ENEMIES:
		if c in path:
			common = true
			break
	var rank := 0 if common else 2
	if s.trigger_radius <= 0.0:
		rank += 1 # spare hand-placed/immediate before trigger reinforcements
	return rank

func _is_boss_spawner(s: EnemySpawner) -> bool:
	return s.enemy_scene != null and is_boss_scene(s.enemy_scene.resource_path)

func _scale_enemy_count(level: Node, mult: float) -> void:
	if is_equal_approx(mult, 1.0):
		return
	var spawners: Array = []
	_collect_spawners(level, spawners)
	if spawners.is_empty():
		return
	var target := int(round(spawners.size() * mult))
	if mult < 1.0:
		# Thin the pack to hit the target. Bosses are always spared. Cull the
		# plentiful grunts first (and trigger-spawned reinforcements before
		# hand-placed ones) so rarer enemies — spider, brute, gunner, … — survive
		# and the player still meets the full roster even on Easy.
		var removable := spawners.filter(func(s): return not _is_boss_spawner(s))
		removable.sort_custom(func(a, b): return _cull_rank(a) < _cull_rank(b))
		var want_removed: int = mini(spawners.size() - maxi(target, 1), removable.size())
		for i in range(want_removed):
			removable[i].queue_free()
	else:
		# Reinforce: clone existing spawners (never the boss) at a small offset.
		var clonable := spawners.filter(func(s): return not _is_boss_spawner(s))
		if clonable.is_empty():
			return
		var to_add := target - spawners.size()
		for i in range(to_add):
			_clone_spawner(clonable[i % clonable.size()], i)

func _clone_spawner(src: EnemySpawner, idx: int) -> void:
	var sp := EnemySpawner.new()
	sp.enemy_scene = src.enemy_scene
	sp.spawn_on_ready = src.spawn_on_ready
	sp.spawn_delay = src.spawn_delay + 0.15
	sp.trigger_radius = src.trigger_radius
	var sx := 1.0 if idx % 2 == 0 else -1.0
	var sz := 1.0 if (idx / 2) % 2 == 0 else -1.0
	sp.position = src.position + Vector3(2.6 * sx, 0.0, 2.6 * sz)
	src.get_parent().add_child(sp)

# ---------- gamepad ----------

## Set before loading level_custom.tscn (by the editor playtest or the --level
## CLI boot) so LevelBuilder knows which .lvl file to build.
var custom_level_path: String = ""
## True when the current custom level was launched from the editor's Playtest, so
## the pause menu / F2 offer "Return to Editor" instead of "Quit to Menu".
var from_editor: bool = false

const EDITOR_SCENE := "res://scenes/editor/level_editor.tscn"

## Leave a playtest and go back to the level editor (state intact in the editor).
func return_to_editor() -> void:
	from_editor = false
	set_state(State.MENU)
	get_tree().change_scene_to_file(EDITOR_SCENE)

## Campaign order override authored by the level editor (res://dev_levels/
## campaign.json). When present it replaces the built-in CAMPAIGN. Read via
## campaign().
var _campaign_override: Array[String] = []

## The active campaign level list (editor override if any, else the built-in).
func campaign() -> Array:
	return _campaign_override if not _campaign_override.is_empty() else CAMPAIGN

## Load an optional editor-authored campaign order from dev_levels/campaign.json.
## STRICTLY validated: a malformed, empty, or partly-broken file is REJECTED
## (we keep the built-in campaign) instead of silently hijacking/truncating the
## game. This is the safety net for "I saved something in the editor and it
## broke the game" — a bad save can no longer take the campaign down with it.
func _load_campaign_override() -> void:
	var p := "res://dev_levels/campaign.json"
	if not FileAccess.file_exists(p):
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not (v is Array) or (v as Array).is_empty():
		push_warning("campaign.json ignored (not a non-empty JSON array) — using built-in campaign.")
		return
	var valid: Array[String] = []
	for e in v:
		var lvl := str(e)
		# Built-in levels are res:// scenes; editor levels are .lvl data files.
		if ResourceLoader.exists(lvl) or FileAccess.file_exists(lvl):
			valid.append(lvl)
		else:
			push_warning("campaign.json references a missing level: '%s'" % lvl)
	# Apply ONLY if every listed level resolves. A single bad/typo'd entry rejects
	# the whole override so play always falls back to the known-good campaign.
	if valid.size() == (v as Array).size():
		_campaign_override = valid
		print("[GameState] campaign.json override active: %d levels." % valid.size())
	else:
		push_warning("campaign.json REJECTED (%d of %d levels valid) — using built-in campaign. Fix or delete dev_levels/campaign.json." % [valid.size(), (v as Array).size()])

func _ready() -> void:
	_setup_gamepad_bindings()
	_load_bestiary()
	_load_level_bests()
	_load_level_transfers()
	_load_level_boards()
	_load_campaign_override()
	_handle_cli_boot()

## `AIUprising.exe --level res://dev_levels/foo.lvl` boots straight into that
## custom level (the editor's Playtest shells out this way).
# @lat: [[architecture#CLI Boot Logic]]
func _handle_cli_boot() -> void:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	# "--editor" (or a dedicated editor build, custom feature "editor_build") boots
	# straight into the level editor — the dev "separate program" entry.
	if "--editor" in args or OS.has_feature("editor_build"):
		set_state(State.MENU)
		get_tree().change_scene_to_file.call_deferred(EDITOR_SCENE)
		return
	var i := args.find("--level")
	if i != -1 and i + 1 < args.size():
		custom_level_path = args[i + 1]
		set_state(State.PLAYING)
		get_tree().change_scene_to_file.call_deferred(LEVEL_CUSTOM)

## Add Xbox-style controller bindings to the existing input actions at runtime
## (keyboard/mouse bindings stay). Right-stick look is handled in player.gd.
func _setup_gamepad_bindings() -> void:
	_bind_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_bind_axis("fire", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_bind_axis("aim", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_bind_button("jump", JOY_BUTTON_A)
	_bind_button("crouch", JOY_BUTTON_B)
	_bind_button("reload", JOY_BUTTON_X)
	_bind_button("grenade", JOY_BUTTON_Y)
	_bind_button("interact", JOY_BUTTON_X)
	_bind_button("sprint", JOY_BUTTON_LEFT_STICK)
	_bind_button("dash", JOY_BUTTON_RIGHT_STICK)
	_bind_button("weapon_prev", JOY_BUTTON_LEFT_SHOULDER)
	_bind_button("weapon_next", JOY_BUTTON_RIGHT_SHOULDER)
	_bind_button("pause", JOY_BUTTON_START)

func _bind_button(action: String, btn: int) -> void:
	if not InputMap.has_action(action):
		return
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == btn:
			return
	var ev := InputEventJoypadButton.new()
	ev.button_index = btn
	InputMap.action_add_event(action, ev)

func _bind_axis(action: String, axis: int, value: float) -> void:
	if not InputMap.has_action(action):
		return
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and e.axis == axis and signf(e.axis_value) == signf(value):
			return
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)
