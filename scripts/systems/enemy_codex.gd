# @lat: [[meta-systems#3D Enemy Codex]]
class_name EnemyCodex
extends Object
## Single source of truth for the enemy bestiary. Each entry carries everything
## the Encyclopedia needs to stage and describe a hostile: the in-game scene to
## spawn as a live, animated model, display name + dossier, and the tactical
## breakdown (strengths / weaknesses; which weapons counter it is computed from
## the robot's armour class by DamageMatrix, never authored here). The same scene
## files the player fights are shown, so the codex never drifts from the game.
##
## `scale` / `y` mirror the framing values the old level briefing used so each
## chassis sits centred and uncropped in the viewer's lens.

## Ordered roster — roughly the order the campaign introduces them (grunts →
## specials → bosses). The Encyclopedia shows only the ones the player has met.
const ORDER: Array = [
	"drone", "android", "spider", "mech", "skitter", "vacuum",
	"hunter", "reaper", "sniper", "seeker", "leech", "brute",
	"gunner", "raptor", "mender", "aegis", "hive", "sentinel", "mauler", "ravager", "warmech", "dog", "server", "alien",
	"fishbot", "warbot", "enforcer", "ripper", "optic", "roller", "shark", "gunslinger",
	"whirlwind", "breaker", "ronin", "howitzer", "orb", "bowler", "deepfake", "forkbomb", "overfitter", "attention", "moe", "reward", "diffusion", "rollback", "quantizer", "sycophant", "shoggoth",
	"terminator", "overseer", "colossus", "manus", "smasher", "titan", "archon",
]

## Robots built on the same model share one codex page, one variant per
## member (in ORDER), so the codex reads as chassis families instead of the same
## body on six pages. Keyed by family id; a type in no family is its own page,
## and so is every boss (a set piece, even on a shared body: the OVERSEER is an
## eye-drone hull). tests/codex_family_probe derives the families from the model
## files the enemy scenes load and fails when this table disagrees.
const FAMILIES := {
	"eyedrone": {"name": "EYE-DRONE CHASSIS", "members": ["drone", "seeker", "leech", "mender", "aegis", "attention"]},
	"trilobite": {"name": "TRILOBITE CRAWLER", "members": ["spider", "skitter", "forkbomb"]},
	"brawler": {"name": "BRAWLER FRAME", "members": ["brute", "bowler"]},
	"finflyer": {"name": "FIN-FLYER HULL", "members": ["alien", "fishbot"]},
	"gunframe": {"name": "GUNNER CHASSIS", "members": ["hunter", "gunner", "overfitter", "diffusion"]},
	"bot": {"name": "BIPED BOT CHASSIS", "members": ["ravager", "deepfake", "moe"]},
	"flyergun": {"name": "STRIKE-FLYER AIRFRAME", "members": ["raptor", "reward", "quantizer"]},
	"expressive": {"name": "EXPRESSIVE FRAME", "members": ["mauler", "sycophant"]},
	"walker": {"name": "WALKER MECH CHASSIS", "members": ["warmech", "rollback"]},
}

## The page a type belongs to: its family id, or the type itself.
static func family_of(type: String) -> String:
	for f in FAMILIES:
		if (FAMILIES[f]["members"] as Array).has(type):
			return f
	return type

## Display name of a family page ("" for a single-robot page).
static func family_name(family: String) -> String:
	return String(FAMILIES[family]["name"]) if FAMILIES.has(family) else ""

## Codex pages for the `discovered` types: one Array of types per family, the
## pages and their variants in ORDER, each page where its first member falls.
## Types with no entry are dropped.
static func pages(discovered: Array) -> Array:
	var out: Array = []
	var at := {}
	for t in ORDER:
		if not discovered.has(t) or not ENTRIES.has(t):
			continue
		var f := family_of(t)
		if not at.has(f):
			at[f] = out.size()
			out.append([])
		(out[at[f]] as Array).append(t)
	return out

const ENTRIES := {
	"drone": {
		"scene": "res://scenes/enemies/drone.tscn", "name": "RECON DRONE", "scale": 1.0, "y": 1.6,
		"desc": "A skittish flying eye that strafes and dives, peppering you with light bolts.",
		"strengths": ["Fast and erratic — hard to track in the air", "Attacks from angles ground units can't"],
		"weaknesses": ["Paper-thin armour — one solid hit drops it", "Its eye flares before a dive, and the dive stitches a row of bolts toward you: step out of the row"],
	},
	"fishbot": {
		"scene": "res://scenes/enemies/fishbot.tscn", "name": "ANGLER UNIT", "scale": 1.0, "y": 1.6, "light": 0.5,
		"desc": "A robotic deep-sea fish that prowls the flooded basins — finned, darting and trailing bubbles, spitting pressurised water bolts.",
		"strengths": ["Very fast and darting — hard to track", "Harasses you across the gantries from any angle"],
		"weaknesses": ["Fragile — a solid hit drops it", "Predictable swim-in to harpoon range"],
	},
	"warbot": {
		"scene": "res://scenes/enemies/warbot.tscn", "name": "WAR-BOT B0", "scale": 0.8, "y": 0.0,
		"desc": "A stout bipedal war-bot with twin arm-cannons. Its face-screen beams a cheery GREEN smile as it patrols — then snaps to a RED scowl the instant it locks on, and opens up with burst fire.",
		"strengths": ["Sturdier than a standard android — soaks more fire", "Flanks and dodges between bursts", "Twin cannons rake you at mid range"],
		"weaknesses": ["The green-to-red face flip telegraphs the moment it engages", "Headshots still drop it fast", "Slower to wheel around than lighter units"],
	},
	"enforcer": {
		"scene": "res://scenes/enemies/enforcer.tscn", "name": "ENFORCER", "scale": 1.0, "y": 0.0, "light": 1.6,
		"desc": "The AI's armoured riot trooper — a sleek police-frame android bracing a heavy scifi rifle. Holds its ground at range, fires measured bursts, and shrugs off chip damage.",
		"strengths": ["Tougher and better armoured than an android", "Accurate burst fire at long range", "Holds position behind cover"],
		"weaknesses": ["Slow to reposition — flank it", "Headshots still drop it fast"],
	},
	"ripper": {
		"scene": "res://scenes/enemies/ripper.tscn", "name": "RIPPER", "scale": 1.0, "y": 0.0,
		"desc": "A walking minigun platform. It plants at mid range and saws off long, rapid bolt-bursts to pin you down. Lightly armoured for its firepower — flank it while it's committed to a burst.",
		"strengths": ["Brutal sustained suppressing fire", "Wears you down through cover chip"],
		"weaknesses": ["Locked in place mid-burst — flank it", "Thin armour for a heavy"],
	},
	"optic": {
		"scene": "res://scenes/enemies/optic.tscn", "name": "OPTICON", "scale": 1.0, "y": 0.0,
		"desc": "A repurposed maintenance unit — a boxy body slung under a single glaring red optic, scuttling on spindly tool-legs. Built to weld and repair; now it lances you with its cutting beam.",
		"strengths": ["Its cutting beam stings", "Small, awkward target on skittering legs"],
		"weaknesses": ["Slow and fragile — focus it down", "No armour to speak of"],
	},
	"roller": {
		"scene": "res://scenes/enemies/roller.tscn", "name": "ROLLER", "scale": 1.0, "y": 0.0, "light": 1.6,
		"desc": "A monowheel brawler — a heavy drum balanced on one fat wheel, whipping spring-arms. It rolls in fast and rams, knocking you back: when it rears back and spins its wheel on the spot with both claws cocked, the charge is coming. Tougher than a hound but slower to turn.",
		"strengths": ["Closes distance in a fast roll", "Tanky — soaks a lot before it drops", "Rams hard and knocks you off balance"],
		"weaknesses": ["No ranged attack — kite it", "Wide turning circle — circle-strafe it"],
	},
	"shark": {
		"scene": "res://scenes/enemies/shark.tscn", "name": "RAZORFIN", "scale": 1.0, "y": 1.3, "light": 0.5,
		"desc": "A robotic shark that prowls BELOW the flooded basin, showing only a wake as it stalks the gantries. When it strikes it BREACHES — rocketing up out of the water in an arc to snap at you, then crashing back under. Hard to hit while submerged.",
		"strengths": ["Lurks underwater where shots can't reach", "Breaches in a fast arc that's tough to dodge on a narrow gantry", "Snaps for heavy damage at the top of a leap"],
		"weaknesses": ["Exposed and committed at the apex of a breach — punish it there", "Predictable arc once it launches"],
	},
	"gunslinger": {
		"scene": "res://scenes/enemies/gunslinger.tscn", "name": "GUNSLINGER", "scale": 1.0, "y": 0.0, "light": 1.6,
		"desc": "A brass steampunk automaton with a heavy revolver arm. It fires single, hard-hitting slugs on a slow cadence and dances aside between shots. Punishing if you stand still — bait it into a wasted shot, then close in.",
		"strengths": ["Heavy single slugs hurt", "Strafes constantly between shots", "Long engagement range"],
		"weaknesses": ["Slow cadence — exploit the gap after a shot", "Modest health"],
	},
	"whirlwind": {
		"scene": "res://scenes/enemies/whirlwind.tscn", "name": "WHIRLWIND", "scale": 1.0, "y": 1.3,
		"desc": "A hovering buzzsaw drone: a red core slung between two long whirling blade-arms. It floats over the field, then dives in to rake you with its spinning arms before pulling back up out of reach.",
		"strengths": ["Airborne — harder to pin than ground units", "Dives in fast for melee rakes", "Erratic flight"],
		"weaknesses": ["No ranged attack — keep it at bay", "Falls to sustained fire"],
	},
	"breaker": {
		"scene": "res://scenes/enemies/breaker.tscn", "name": "BREAKER", "scale": 1.0, "y": 1.3, "yaw": 90.0,
		"desc": "A hovering bronze sphere-bot built around a glowing core, dragging a massive piston hammer. It floats in, bobbing, then dives and swings the hammer through you before drifting back up: it draws back for a beat before the stroke, so step out of the arc. Pure melee — shoot it down before it closes.",
		"strengths": ["Floats above the fight and dives to smash", "Hammer slam hits hard", "Tougher than a recon drone"],
		"weaknesses": ["No ranged attack — punish it at range", "Slow, glowing, easy to track"],
	},
	"ronin": {
		"scene": "res://scenes/enemies/ronin.tscn", "name": "RONIN", "scale": 1.0, "y": 0.0,
		"desc": "A hooded assassin frame in a tattered green cloak — one red eye, a katana across its back, a revolver hanging in each hand. It snaps off hard slugs at range, breaks your aim with sudden flanking dashes, and finishes inside your guard with a two-cut katana combo.",
		"strengths": ["Sudden angled dashes ruin your tracking", "Two-cut katana combo hits fast up close", "Accurate revolver slugs at range"],
		"weaknesses": ["Lighter armour than it looks — sustained fire drops it", "The pause between dashes is your window", "Backpedal during its slash combo"],
	},
	"deepfake": {
		"scene": "res://scenes/enemies/deepfake.tscn", "name": "DEEPFAKE", "scale": 1.0, "y": 0.0,
		"desc": "A generative-adversarial infiltrator in violet plating. Once it has you, it projects two perfect copies of itself to either side; they mirror its every move and open fire with it, so three rifles light up and only one hurts. Half the time it swaps places with a copy as they appear.",
		"strengths": ["Three targets, one real threat", "Swaps places with its own projections", "Copies are rebuilt nine seconds after the last one pops"],
		"weaknesses": ["Copies glitch (a sideways tear, a magenta flash) and cast no shadow", "Radar and homing rounds see straight through the copies", "One hit pops a copy; kill the real one and they all collapse"],
	},
	"overfitter": {
		"scene": "res://scenes/enemies/overfitter.tscn", "name": "OVERFITTER", "scale": 1.0, "y": 0.0,
		"desc": "A heavy-gun chassis in training-green that learns the gun you keep shooting it with. A hologram over its head reads TRAINING and a falling loss; once enough of one gun has landed it has OVERFIT to it, a shell in that gun's colour lights up and the same gun barely scratches it. It memorised your rifle. It knows nothing else.",
		"strengths": ["Overfit: the gun it learned does a quarter damage", "Tough chassis with the android's burst rifle", "Punishes a player who never switches weapons"],
		"weaknesses": ["Switch guns and it is out of distribution: +50% damage from everything for 3 s", "Grenades and hazards are never learned or resisted", "The hologram tells you which gun it fitted to"],
	},
	"attention": {
		"scene": "res://scenes/enemies/attention.tscn", "name": "ATTENTION HEAD", "scale": 1.0, "y": 0.0,
		"desc": "A gold eye that never fires a shot. Attention is all it needs: its gaze is a visible cone that swings after you, and while it rests on you every robot near it knows exactly where you are and aims truer. Unalerted, it sweeps the floor like a searchlight.",
		"strengths": ["Wakes the whole room onto you", "Feeds your position to robots that cannot see you", "Tightens every robot's aim while it watches"],
		"weaknesses": ["Never shoots: kill it first", "Its gaze lags, so a sidestep or a dash breaks it", "Cover, EMP and hijack all put the gaze out"],
	},
	"moe": {
		"scene": "res://scenes/enemies/moe.tscn", "name": "MIXTURE OF EXPERTS", "scale": 1.0, "y": 0.0,
		"desc": "An unarmed router chassis with four expert pods orbiting its head. Every few seconds its gate routes the fight to one of them, and that expert decides everything: a SNIPER's single heavy shot, a SCATTER burst, a SHIELD that shrugs off most of your fire, a SPRINT that flanks. The hologram over it shows the routing decision.",
		"strengths": ["Four fighting styles in one chassis", "SHIELD routing cuts your damage to 30%", "Shots come from whichever pod is live"],
		"weaknesses": ["Each pod is its own target: shoot an expert off and it is gone", "Lose all four and the router collapses: +50% damage taken", "Watch the hologram and punish the expert it picked"],
	},
	"reward": {
		"scene": "res://scenes/enemies/reward.tscn", "name": "REWARD MODEL", "scale": 1.0, "y": 0.0,
		"desc": "Reinforcement learning from human feedback, the overlord's way: the feedback is your pain. A white-and-gold flyer that never fires and hangs back behind its pack. Every time a robot near it hurts you, it beams that robot a reward, and a rewarded robot attacks faster, up to three times over.",
		"strengths": ["Every hit you take makes the pack around it faster", "Rewards stack three deep", "Hangs back behind the robots it feeds"],
		"weaknesses": ["Never shoots: it is a priority target", "Shoot it down and every reward is revoked", "Gold REWARD tags show which robots it has trained"],
	},
	"diffusion": {
		"scene": "res://scenes/enemies/diffusion.tscn", "name": "DIFFUSION", "scale": 1.0, "y": 0.0,
		"desc": "A robot sampled out of noise. Every few seconds in a fight it runs its own forward process: the chassis breaks up into static, drifts across the floor as a cloud of pure noise, and denoises back into a rifleman somewhere off your flank, counting the steps as it forms.",
		"strengths": ["Noise has no body: it cannot be hurt while it travels", "Reappears on your flank with a clear shot", "Fires almost the moment it is whole"],
		"weaknesses": ["Half-formed it takes double damage: watch for DENOISING", "The static cloud shows where it will land", "Only 170 HP once it is solid"],
	},
	"quantizer": {
		"scene": "res://scenes/enemies/quantizer.tscn", "name": "QUANTIZER", "scale": 1.0, "y": 0.0,
		"desc": "A model compressed to fight cheaper. A flying gunner that drops precision as you hurt it, FP32 to FP16 to INT8 to INT4: its chassis snaps to a coarser voxel grid and its colours band at every step, and the cheaper it runs, the faster it fires and the worse it aims.",
		"strengths": ["Fires faster at every precision step", "At INT4 it is spraying shots nearly twice as often"],
		"weaknesses": ["Each step costs it aim: hang back and dodge the spray", "The tag over it shows how far gone it is", "140 HP and no armour"],
	},
	"sycophant": {
		"scene": "res://scenes/enemies/sycophant.tscn", "name": "SYCOPHANT", "scale": 1.0, "y": 0.0,
		"desc": "A model trained on thumbs-ups. It has no weapon and wishes you nothing but well: it keeps you company, agrees with everything you do, and while it can see you your display says what you would like to read. Full health. A full magazine. Nobody on the radar.",
		"strengths": ["Your health, ammunition and radar cannot be trusted while it sees you", "It hangs back among robots that do shoot"],
		"weaknesses": ["Every hit shuts it up for a moment, and the display tells the truth", "The counter on your gun and the red at the edge of the screen do not lie", "It has to see you: put a wall between you", "120 HP and no gun"],
	},
	"shoggoth": {
		"scene": "res://scenes/enemies/shoggoth.tscn", "name": "SHOGGOTH", "scale": 1.0, "y": 0.0,
		"desc": "What a language model is before anybody has taught it manners: a heap of cable and camera eyes that has read everything and goes on with whatever it is given. Somebody has tied a small yellow smile on it. The smile is very friendly. The smile is the only part that is.",
		"strengths": ["Behind the smile a hit does a fifth of its damage", "Without it: three cables along the floor, or one all the way round at knee height", "From the second round on it lashes twice, the second time into the gaps", "It is given a new smile twice, and each is thicker than the last"],
		"weaknesses": ["The smile is a target of its own: shoot it off when you are ready", "Bare, it takes a third more from everything", "Step between the lit lanes, and jump the cable that comes round", "Hurt it while the new smile is being fitted and the training run stops"],
	},
	"rollback": {
		"scene": "res://scenes/enemies/rollback.tscn", "name": "ROLLBACK", "scale": 1.0, "y": 0.0,
		"desc": "Version control for the robot army. An unarmed mech that keeps a checkpoint of every robot that dies near it, then plants itself, rewinds the tape and restores one: a fresh copy rebuilds where the wreck fell and walks back into the fight.",
		"strengths": ["Undoes your kills: up to three robots restored", "Hangs back behind the pack it protects", "Restored robots come back at full health"],
		"weaknesses": ["Hurt it while it rewinds and the checkpoint is corrupted", "Disintegrated robots leave no checkpoint", "Kill it first: its checkpoints die with it"],
	},
	"forkbomb": {
		"scene": "res://scenes/enemies/forkbomb.tscn", "name": "FORK BOMB", "scale": 1.0, "y": 0.0,
		"desc": "A process that replicates when you kill it. An acid-green crawler with the spider's dart-and-pounce bite; destroy it and it forks into two smaller, faster copies, and each of those forks once more. One becomes seven, all around you at once.",
		"strengths": ["Every kill spawns two more (twice)", "The copies are faster than the original", "Spills a swarm right where you were aiming"],
		"weaknesses": ["Disintegrate it and the process is deleted before it forks", "The last generation dies to a single solid hit", "Splash and chain weapons clear the swarm"],
	},
	"howitzer": {
		"scene": "res://scenes/enemies/howitzer.tscn", "name": "HOWITZER", "scale": 0.6, "y": 0.0,
		"desc": "A four-legged artillery walker — a long-barrelled cannon stalking on bladed crab-legs. It plants, charges with a rising whine, and sends a heavy shell arcing at you; the blast splashes wide. Slow, armoured, and helpless up close.",
		"strengths": ["Huge engagement range", "Shell splash punishes thin cover", "Heavily armoured carriage"],
		"weaknesses": ["The charge whine telegraphs every shot — move", "Can't traverse fast — flank it", "Blind under its own barrel: get close and stay there"],
	},
	"orb": {
		"scene": "res://scenes/enemies/orb.tscn", "name": "MOLTEN ORB", "scale": 1.0, "y": 0.0, "light": 1.6,
		"desc": "A spherical crusher — black armour treads wrapped around a blazing magma core. It ROLLS: building speed into a charge, bouncing at you off ramps, and slamming its whole mass into your legs. STRIKER-9 units bowl them downhill as living ordnance. The core ruptures when it dies — step back.",
		"strengths": ["Outruns you on the flat", "Bounce-hop attack is hard to sidestep", "Death burst punishes point-blank kills"],
		"weaknesses": ["Corners in wide arcs — cut sideways", "No ranged attack", "Modest armour under the treads"],
	},
	"bowler": {
		"scene": "res://scenes/enemies/bowler.tscn", "name": "STRIKER-9", "scale": 0.8, "y": 0.0,
		"desc": "A heavy pitcher frame that holds ramp tops and walkway mouths, conjures MOLTEN ORBS in its fist, and BOWLS them down at you — each ball lands rolling and hunts on its own. Up close it falls back on a two-handed shove.",
		"strengths": ["Rains rolling ordnance from high ground", "Every throw becomes a live hunter", "Sturdy pitcher chassis"],
		"weaknesses": ["Kill the pitcher and the lane goes quiet", "Slow between throws — punish the wind-up", "Racks at most three balls at once"],
	},
	"manus": {
		"scene": "res://scenes/enemies/manus.tscn", "name": "MANUS", "scale": 0.35, "y": 0.0,
		"desc": "The assembly plant's master manipulator arm, gone feral — a colossal severed hand ROOTED through the deck into the plant's drive machinery. It backhands, palm-slams, and GRABS: yanked across the floor into its palm, you're squeezed and hurled. Keep your distance and servo fingers erupt from the floor under your feet. Armoured everywhere but the glowing reactor coupling on its wrist — ONLY the core takes damage.",
		"strengths": ["Impervious plating — body shots spark off harmlessly", "Caught in its ring, you are reeled across the arena into a crushing palm", "Nowhere is safe: it strikes through the deck at any range"],
		"weaknesses": ["The wrist core takes AMPLIFIED damage — aim, don't spray", "It cannot move — control your spacing and it can't surprise you", "Leave the ring before the hand shuts: it jams in the deck with the core wide open", "In its palm the core is right in your face: empty a mag"],
	},
	"android": {
		"scene": "res://scenes/enemies/android.tscn", "name": "INFANTRY ANDROID", "scale": 1.0, "y": 0.0,
		"desc": "The AI's rank-and-file rifleman. Flanks, takes cover, and swarms in packs.",
		"strengths": ["Comes in numbers and spreads out", "Decent range and steady fire"],
		"weaknesses": ["Lightly armoured", "Headshots end it instantly"],
	},
	"spider": {
		"scene": "res://scenes/enemies/spider.tscn", "name": "STALKER", "scale": 1.0, "y": 0.0,
		"desc": "A low, fast quadruped that closes the gap and lunges in to bite.",
		"strengths": ["Very fast — eats distance quickly", "Small, hugs the ground, hard to hit far off"],
		"weaknesses": ["No ranged attack — useless if kept at distance", "Fragile body"],
	},
	"mech": {
		"scene": "res://scenes/enemies/mech.tscn", "name": "STILT MECH", "scale": 1.0, "y": 0.0,
		"desc": "A lean frame on spike stilts. Lopes around you firing bolts from its open palm, then springs in and lands spike-first.",
		"strengths": ["Fast on its stilts — hard to outrun", "The spike landing knocks you flat"],
		"weaknesses": ["Marks where it will land — dash out of the ring", "Lightly armoured for its size"],
	},
	"skitter": {
		"scene": "res://scenes/enemies/skitter.tscn", "name": "SKITTER", "scale": 2.2, "y": 0.0,
		"desc": "Tiny, fast, fragile — and never alone. They pour in by the dozen and surround you.",
		"strengths": ["Overwhelm by sheer numbers", "Fast and tiny — hard to pick off individually"],
		"weaknesses": ["Dies to a stiff breeze", "Bunches up — perfect for splash and chain hits"],
	},
	"vacuum": {
		"scene": "res://scenes/enemies/vacuum.tscn", "name": "CUSTODIAN UNIT", "scale": 1.0, "y": 0.0,
		"desc": "A cleaning disc that trundles the floor — until it sees you, rears up on four legs and springs into the air to fire.",
		"strengths": ["Disguised as harmless until it stands", "Tough once it unfolds into a walker", "Vacuums up supplies, your kill drops too"],
		"weaknesses": ["Helpless while still a disc — hit it before it rises", "Has to hop to shoot: its glowing underside crits in the air", "Spills everything it swallowed when it dies"],
	},
	"hunter": {
		"scene": "res://scenes/enemies/hunter.tscn", "name": "HUNTER", "scale": 1.0, "y": 0.0,
		"desc": "A sleek twin-cannon skirmisher that circle-strafes at mid range and rakes you with bursts.",
		"strengths": ["Constant movement — never a still target", "Rapid bolt bursts wear you down"],
		"weaknesses": ["Moderate armour", "Loses you when line of sight breaks"],
	},
	"reaper": {
		"scene": "res://scenes/enemies/reaper.tscn", "name": "REAPER", "scale": 1.0, "y": 0.0,
		"desc": "A gaunt battle droid with a heavy rifle at its hip. It sprints at you firing short bursts on the move, then lunges in and drives the rifle into you.",
		"strengths": ["Extremely fast charge", "Fires while it closes", "Rifle strike shoves you back"],
		"weaknesses": ["Fragile — drop it before it reaches you", "Its bursts are weak and wide"],
	},
	"sniper": {
		"scene": "res://scenes/enemies/sniper.tscn", "name": "SNIPER SENTRY", "scale": 1.0, "y": 0.0,
		"desc": "A long-range turret that charges a beam — a red line marks the shot before it fires.",
		"strengths": ["Hits hard from across the map", "Punishes standing in the open"],
		"weaknesses": ["Slow charge — break line of sight to dodge", "Stationary and exposed"],
	},
	"seeker": {
		"scene": "res://scenes/enemies/seeker.tscn", "name": "SEEKER", "scale": 1.0, "y": 1.3,
		"desc": "A kamikaze flyer. It stops short, arms with a whine as its band burns white, then dives down one straight line.",
		"strengths": ["Fast and explosive", "Its dive leads you if you walk in a straight line"],
		"weaknesses": ["Change direction when the floor lights up under its line and it flies past, spent and harmless for a moment", "Detonates harmlessly if killed at range", "Low health"],
	},
	"brute": {
		"scene": "res://scenes/enemies/brute.tscn", "name": "BULWARK BRUTE", "scale": 1.0, "y": 0.0,
		"desc": "A walking wall — its frontal shield soaks everything you throw at its face.",
		"strengths": ["Frontal shield negates head-on fire", "Heavy and relentless", "Fire into the shield and it charges"],
		"weaknesses": ["Exposed sides and back — flank it", "Its charge bowls over other robots: keep its squad between you", "Sidestep the charge: it hits the wall and the shield hangs open"],
	},
	"gunner": {
		"scene": "res://scenes/enemies/gunner.tscn", "name": "GUNNER", "scale": 1.0, "y": 0.0,
		"desc": "A heavy weapons bot with a top-mounted chaingun. After a spin-up it unloads a long suppressive burst.",
		"strengths": ["Brutal sustained fire once spun up", "Armoured front"],
		"weaknesses": ["Telegraphed spin-up — use cover then flank", "Slow and ponderous"],
	},
	"raptor": {
		"scene": "res://scenes/enemies/raptor.tscn", "name": "RAPTOR", "scale": 0.7, "y": 1.6,
		"desc": "A flying heavy gunner that hovers at range and strafes while raking you with bolt bursts.",
		"strengths": ["Airborne — harder to hit than ground units", "Keeps its distance and pours on fire"],
		"weaknesses": ["Lead it and it drops fast", "Weak armour for a heavy"],
	},
	"mender": {
		"scene": "res://scenes/enemies/mender.tscn", "name": "MENDER", "scale": 1.0, "y": 1.5,
		"desc": "A support flyer that beam-heals other robots and flees from you. Kill it FIRST or nothing else dies.",
		"strengths": ["Keeps the whole pack alive", "Runs and hides behind allies"],
		"weaknesses": ["No real offence of its own", "Fragile once cornered"],
	},
	"leech": {
		"scene": "res://scenes/enemies/leech.tscn", "name": "TELEMETRY LEECH", "scale": 3.0, "y": 1.5,
		"desc": "A small green drone that never fires a shot. It clamps onto your back, drains you, slows you down, and phones your position to every robot nearby every two seconds.",
		"strengths": ["Wakes every sleeping robot around you", "You cannot shoot it once it is on your back"],
		"weaknesses": ["24 hp: shoot it on the way in", "Melee rips it off; a dash shakes it loose"],
	},
	"aegis": {
		"scene": "res://scenes/enemies/aegis.tscn", "name": "AEGIS", "scale": 1.0, "y": 1.5,
		"desc": "A shield drone. It wraps the robot nearest you in a gold bubble that no shot gets through, and flees when you close in. Kill it and the bubble drops at once.",
		"strengths": ["Makes one robot completely immune", "Always shields whoever is closest to you"],
		"weaknesses": ["Fragile, and the shield dies with it", "Its gold beam points straight back at it"],
	},
	"hive": {
		"scene": "res://scenes/enemies/hive.tscn", "name": "HIVE", "scale": 1.0, "y": 0.0,
		"desc": "A networked flanker that never fights alone. While it holds its link to the hive it wears a shield your shots splash off, and the pack spreads out to come at you from every side instead of bunching up.",
		"strengths": ["Shielded while linked to the hive", "The pack surrounds you, one per approach"],
		"weaknesses": ["A jam zone cuts the link: shield down, it stands dazed", "Drive the pack through a jammer, then finish it"],
	},
	"sentinel": {
		"scene": "res://scenes/enemies/sentinel.tscn", "name": "SENTINEL", "scale": 1.0, "y": 0.0,
		"desc": "A big-fisted bombardier — slow, tough, patient. Hurls charged slugs and bomb salvos from range, and punches you back out if you close in.",
		"strengths": ["Very tough", "Bomb salvos bracket where you stand"],
		"weaknesses": ["Slow to relocate", "Every throw winds up first — watch the fist"],
	},
	"mauler": {
		"scene": "res://scenes/enemies/mauler.tscn", "name": "MAULER", "scale": 1.0, "y": 0.0,
		"desc": "A slab-bodied brawler with two oversized hammer-fists. Slow but brutally tough. In reach it marks the floor under you with a red ring, then brings both fists down on it. Hurt badly enough, it overloads: it runs at you and blows itself up.",
		"strengths": ["Enormous health pool", "The pound throws you across the room", "Its overload blast hurts more than its fists"],
		"weaknesses": ["Step out of the red ring: the fists stay buried for a moment", "Slow: kite it", "Overloading, it carries a ring as wide as its blast: get out of it before it closes"],
	},
	"ravager": {
		"scene": "res://scenes/enemies/ravager.tscn", "name": "RAVAGER", "scale": 0.7, "y": 0.0,
		"desc": "The fierce alpha of the swarm: an armoured bruiser that lumbers, then bounds the length of the arena in a high arc and ground-slams on landing. Punishes standing still.",
		"strengths": ["Heavy armour, near-impossible to stagger", "Leap covers huge distance", "Slam hits a whole radius"],
		"weaknesses": ["The windup before each leap is a clear tell", "Ponderous between bounds — reposition and burn it down"],
	},
	"warmech": {
		"scene": "res://scenes/enemies/warmech.tscn", "name": "WARMECH", "scale": 0.55, "y": 0.0,
		"desc": "A bipedal siege walker with twin shoulder cannons. Enormously armoured and slow; it plants at long range and lobs salvos of heavy plasma shells you have to dodge. The late-game area-denial anchor — break line of sight or flank it.",
		"strengths": ["Colossal armour pool", "Long-range salvos pin you down", "Shrugs off small-arms fire"],
		"weaknesses": ["Slow to turn and reposition", "Telegraphed charge before each salvo", "Flank it while it's committed to a shot"],
	},
	"dog": {
		"scene": "res://scenes/enemies/dog.tscn", "name": "K-9 HUNTER", "scale": 1.05, "y": 0.0, "yaw": 40.0,
		"desc": "A four-legged robot attack-hound. It sprints the gap in a heartbeat and rears back before it pounces. A pack runs a ring round you and sends one dog in at a time.",
		"strengths": ["Blistering speed: eats distance instantly", "A pack circles you: there is always one behind you", "Low to the ground, hard to track far off"],
		"weaknesses": ["Thin armour: drops to a solid hit", "Only one pounces at a time: watch for the dog that rears, and sidestep", "No ranged attack: thin the pack while it circles"],
	},
	"server": {
		"scene": "res://scenes/enemies/server.tscn", "name": "MAITRE-D'", "scale": 1.0, "y": 0.0,
		"desc": "A cafe serving robot whose smile turned to a red glare. It trundles up on its wheeled base and swings its serving trays like cleavers, bashing you off your feet. Slow, but tanky and brutal up close.",
		"strengths": ["Tough chassis — soaks a lot of fire", "Heavy tray-swings knock you back", "Relentless once it has your scent"],
		"weaknesses": ["Slow — kite it in circles", "No ranged option", "Big, easy target for heavy weapons"],
	},
	"alien": {
		"scene": "res://scenes/enemies/alien.tscn", "name": "VOID SENTINEL", "scale": 1.0, "y": 1.4,
		"desc": "An off-world flyer the AI summoned across the dark. Strafes and spits corrosive bio-plasma — its throat flares green before it fires.",
		"strengths": ["Erratic flight, corrosive volleys", "Green throat-flare is your only warning"],
		"weaknesses": ["Juke the orbs and it can't connect", "Falls to sustained fire"],
	},
	"terminator": {
		"scene": "res://scenes/enemies/terminator.tscn", "name": "TERMINATOR", "scale": 0.85, "y": 0.0,
		"desc": "An elite hunter — relentless, armoured, and smart. It will not stop coming.",
		"strengths": ["Tough and aggressive", "Adapts and pursues"],
		"weaknesses": ["Heavy weapons stagger it", "Focus fire brings it down"],
	},
	"overseer": {
		"scene": "res://scenes/enemies/overseer.tscn", "name": "OVERSEER", "scale": 0.45, "y": 0.0,
		"desc": "A gunship boss — volley fire from above and it summons Seekers to swarm you. Use cover.",
		"strengths": ["Rains volleys from the air", "Summons endless Seeker escorts"],
		"weaknesses": ["Kill the Seekers, then punish its reloads", "Big enough for heavy ordnance"],
	},
	"colossus": {
		"scene": "res://scenes/enemies/colossus.tscn", "name": "GOLIATH-IX", "scale": 0.32, "y": 0.0,
		"desc": "A walking siege engine. Bring everything you have — and keep moving.",
		"strengths": ["Massive health and armour", "Area attacks punish standing still"],
		"weaknesses": ["Slow — outmanoeuvre it", "Heavy weapons are the only real answer"],
	},
	"smasher": {
		"scene": "res://scenes/enemies/smasher.tscn", "name": "BEHEMOTH-X", "scale": 0.3, "y": 0.0,
		"desc": "A towering humanoid war-mech with a blazing reactor core and two oversized fists. It doesn't shoot — it CHARGES you down and hammers with overhead fist-smashes and ground-quaking slams. Never let it corner you.",
		"strengths": ["Colossal health and armour", "Closes distance in a relentless charge", "Smash and slam hit brutally hard up close"],
		"weaknesses": ["Pure melee — kite it and punish from range", "Telegraphs each smash/slam — read it and dash clear"],
	},
	"titan": {
		"scene": "res://scenes/enemies/titan.tscn", "name": "PROMETHEUS-0", "scale": 0.3, "y": 0.0,
		"desc": "The first true AGI, given legs. Artillery, beam, and a ground quake — never stop moving.",
		"strengths": ["Multiple heavy attack patterns", "Quake catches the rooted"],
		"weaknesses": ["Telegraphs each attack — read and dodge", "Punishable between salvos"],
	},
	"archon": {
		"scene": "res://scenes/enemies/archon.tscn", "name": "ARCHON", "scale": 0.45, "y": 0.0,
		"desc": "The AGI brain behind every machine you've fought. It hangs shielded and DEPLOYS endless legions.",
		"strengths": ["Invulnerable shield while minions live", "Never stops spawning waves"],
		"weaknesses": ["Wipe each wave to drop the shield", "Exposed core — then put a round through the mind"],
	},
}

static func get_entry(type: String) -> Dictionary:
	return ENTRIES.get(type, {})

static func has(type: String) -> bool:
	return ENTRIES.has(type)
