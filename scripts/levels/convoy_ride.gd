# @lat: [[levels-acts-1-3#Route 7]]
class_name ConvoyRide
extends Node3D
## The HIGHWAY BREAKOUT ride: a commandeered flatbed hauler that drives itself
## down the highway while the player fights off pursuit from its deck. The
## truck is an AnimatableBody3D (sync_to_physics) so the player rides it like
## a moving platform; waves of flyers and runners spawn around it as it rolls.
##
## The traffic on the road drives itself (RoboCar) and believes the signs over
## it (RoadSign), which a player can shoot into other signs. Two thirds down
## stands a toll plaza (TollGate): the hauler waits in front of it until
## somebody aboard has proved to be human. TRAFFIC says who comes when.

@export var speed: float = 5.5           ## cruise speed, m/s (toward -Z)
@export var start_z: float = 290.0
@export var end_z: float = -290.0
@export var wave_interval: float = 14.0  ## 11 on the old road, which was half as long

## Ranged-leaning on purpose: the deck used to fill up with melee flyers
## perma-hugging the player (a mosh pit, not a chase). Raptor (flying gunner) and
## the ground Gunner (ranged trooper — it needs LOS, not a boarding path) now carry
## most waves; seeker/dog (the true melee/kamikaze pressure) are the exception,
## not the norm. Breaker (melee flyer) keeps its 2 slots — it now peels off
## between hits instead of camping in your face (see EnemyDrone.standoff).
const WAVES: Array = [
	["drone", "drone", "raptor"],
	["raptor", "drone", "gunner"],
	["dog", "gunner", "raptor", "seeker"],
	["raptor", "raptor", "breaker"],
	["gunner", "drone", "raptor", "mender"],
	["seeker", "raptor", "raptor", "brute"],
	["mech", "drone", "raptor", "seeker"],
	["brute", "breaker", "raptor", "drone"],
]
const SCENES := {
	"drone": preload("res://scenes/enemies/drone.tscn"),
	"raptor": preload("res://scenes/enemies/raptor.tscn"),
	"dog": preload("res://scenes/enemies/dog.tscn"),
	"seeker": preload("res://scenes/enemies/seeker.tscn"),
	"breaker": preload("res://scenes/enemies/breaker.tscn"),
	"mender": preload("res://scenes/enemies/mender.tscn"),
	"brute": preload("res://scenes/enemies/brute.tscn"),
	"mech": preload("res://scenes/enemies/mech.tscn"),
	"gunner": preload("res://scenes/enemies/gunner.tscn"),
	"android": preload("res://scenes/enemies/android.tscn"),
	"gunslinger": preload("res://scenes/enemies/gunslinger.tscn"),
}

# --- Set pieces: pursuit gun-trucks, chase swarms, zipline demo platforms ---
## Flyer pack that hounds the truck as it nears each demo platform. Shooting it
## down gun-by-gun is possible but slow — the intended play is to ride the rear
## zip pad to the platform, bait the swarm in (they chase YOU), blow the bomb,
## and zip back aboard.
const SWARM := ["drone", "drone", "drone", "seeker", "seeker", "raptor", "drone", "seeker", "raptor", "drone"]
const PLATFORM_ZS := [170.0, -110.0] ## clear of streetlight posts (z≡-320+28k) and gantries
const SWARM_LEAD := 45.0   ## swarm appears this far before the truck passes its platform
const ZIP_RANGE := 50.0    ## rear pad arms while a live platform is this close
const BOMB_RADIUS := 30.0
const BOMB_DAMAGE := 520.0

# --- The road: gantries with a sign over each outer lane, and who drives under them ---
const SIGN_ZS := [226.0, 142.0, 58.0, -54.0, -138.0, -222.0] ## midway between two lamp posts
const TOLL_Z := 30.0       ## where the hauler's middle stands to be asked
const BEHIND := 45.0       ## m behind the hauler a car turns up
## [the hauler's z, lane, kind, crew]. Each meets the gantry the hauler has just gone under, so
## whoever looked at the signs on the way up to it has had time for them. Several rows for one
## lane at one place are a column.
const TRAFFIC := [
	[250.0, -1, "taxi", ["android"]],
	[166.0, 1, "truck", ["gunner", "android"]],
	[84.0, -1, "taxi", ["dog"]],
	[84.0, 1, "taxi", ["gunslinger"]],
	[-28.0, -1, "truck", ["gunslinger", "gunner"]],
	[-28.0, 1, "taxi", ["dog"]],
	[-112.0, 1, "taxi", ["dog"]],
	[-114.0, -1, "taxi", ["android"]],
	# the rush hour
	[-196.0, -1, "taxi", ["dog"]],
	[-196.0, -1, "taxi", ["android"]],
	[-196.0, -1, "taxi", ["dog"]],
	[-196.0, -1, "taxi", ["gunslinger"]],
	[-198.0, 1, "taxi", ["dog"]],
	[-198.0, 1, "taxi", ["android"]],
]
## While the hauler waits at the toll: one taxi every TOLL_EVERY s, a lane after the other. They
## pass under the gantry 28 m behind it, whose signs are read from the back as well.
const TOLL_EVERY := 11.0
const TOLL_FARES := ["android", "dog", "gunslinger", "android"]
const TOLL_QUEUE := 4      ## cars at most in one lane there
const RUSH_Z := -176.0     ## where the hauler is told of the rush hour, and gets supplies for it
const DECK_HOLDS := 2      ## robots aboard, and a taxi keeps its fare until one of them is gone
const PILE_WITHIN := 3.0   ## s between two crashes of one pile-up
const TEACH_SIGNS := "THE CARS DRIVE THEMSELVES AND BELIEVE THE SIGNS. Shoot a sign over their lane and they read something else: 130, STOP, ROUNDABOUT."
const TEACH_TOLL := "THE TOLL WANTS PROOF THAT YOU ARE HUMAN. Shoot the right squares, then VERIFY. A second shot takes one back."
const TEACH_LIDAR := "A robotaxi brings a robot to your deck. Shoot the spinning lidar on its mast and it pulls over blind."

var _truck: AnimatableBody3D
var _t: float = 0.0
var _wave_t: float = 6.0 # first wave shortly after rollout
var _wave_i: int = 0
var _arrived: bool = false
var _truck_anchor: Node3D          ## return-trip zipline target, rides the tail deck
var _platforms: Array[Dictionary] = []
var _pad_cd: float = 0.0           ## shared zip-pad debounce
var cars: Array[RoboCar] = []
var signs: Array[RoadSign] = []
var toll: TollGate
var _spd := 0.0                    ## m/s the hauler makes
var _traffic_i := 0
var _toll_t := 3.0
var _toll_n := 0
var _rush_told := false
var _piles := {-1: Vector2(0, -99), 1: Vector2(0, -99)} ## lane -> (cars in it, when the last one hit)
var _told := -1.0                  ## metres of the ride the task line knows of

func _ready() -> void:
	_build_truck()
	_build_highway_scenery()
	_paint_road()
	_build_toll()
	_build_bomb_platforms()
	_board_player.call_deferred()

func _build_truck() -> void:
	_truck = AnimatableBody3D.new()
	_truck.sync_to_physics = true
	_truck.collision_layer = 1
	_truck.collision_mask = 0
	add_child(_truck)
	_truck.global_position = Vector3(0, 0, start_z)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.30, 0.33, 0.38)
	metal.metallic = 0.7
	metal.roughness = 0.45
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.14, 0.15, 0.17)
	dark.metallic = 0.5
	dark.roughness = 0.6
	var mk := func(center: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = mat
		mi.mesh = bm
		mi.position = center
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.position = center
		_truck.add_child(mi)
		_truck.add_child(cs)
	# Flatbed deck + low rail ring (keeps the player aboard) + cab up front.
	mk.call(Vector3(0, 1.0, 0), Vector3(5.6, 0.5, 11.0), metal)          # deck
	mk.call(Vector3(0, 1.75, -6.0), Vector3(5.6, 1.0, 1.0), dark)        # front rail/cab back
	mk.call(Vector3(0, 1.6, 5.75), Vector3(5.6, 0.7, 0.5), dark)         # tail rail
	mk.call(Vector3(-3.0, 1.6, 0), Vector3(0.4, 0.7, 12.0), dark)        # left rail
	mk.call(Vector3(3.0, 1.6, 0), Vector3(0.4, 0.7, 12.0), dark)         # right rail
	mk.call(Vector3(0, 2.6, -7.6), Vector3(5.0, 2.6, 2.4), metal)        # cab block
	
	# Cargo cover boxes on the flatbed for cover:
	mk.call(Vector3(-1.7, 1.8, -1.8), Vector3(1.3, 1.1, 1.3), dark)      # front-left cover
	mk.call(Vector3(1.7, 1.9, 2.2), Vector3(1.4, 1.3, 1.4), metal)       # back-right cover
	mk.call(Vector3(0, 1.75, 4.2), Vector3(1.1, 1.0, 1.1), dark)         # back-center cover
	# Roofed nook over the front-left quadrant: EVERY pursuer on this ride is
	# an elevated flyer shooting DOWN, so the low cargo boxes never actually
	# break their line of sight — deck fighters died to open-sky attrition in
	# every playtest. One canopy gives the deck a legitimate LOS shelter
	# (enemy _can_see raycasts hit it); flyers have to dive or flank to get an
	# angle in, which is exactly the duck-out-and-shoot rhythm the ride wants.
	# Underside at 3.38 leaves 2.1 m of headroom over the 1.25 deck.
	mk.call(Vector3(-1.55, 3.45, -2.6), Vector3(2.9, 0.14, 3.6), dark)   # canopy roof
	mk.call(Vector3(-0.25, 2.7, -4.3), Vector3(0.16, 1.4, 0.16), dark)   # front post
	mk.call(Vector3(-0.25, 2.7, -0.9), Vector3(0.16, 1.4, 0.16), dark)   # rear post

	# Zipline rig: the return-trip anchor floats above the tail so an incoming
	# zip drops the player onto the deck, and the rear pad launches outbound
	# rides to the nearest demo platform.
	_truck_anchor = Node3D.new()
	_truck_anchor.name = "ZipAnchor"
	_truck.add_child(_truck_anchor)
	_truck_anchor.position = Vector3(0, 3.2, 2.6) # inboard of the tail so the drop lands mid-deck
	var tpad := _make_pad(_truck, Vector3(0, 1.85, 5.0), Color(0.35, 0.9, 1.0))
	tpad.body_entered.connect(_on_truck_pad)

	# Wheels: six dark cylinders (visual only).
	for wz in [-4.5, 0.0, 4.5]:
		for sx in [-2.6, 2.6]:
			var wheel := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.75
			cm.bottom_radius = 0.75
			cm.height = 0.5
			cm.material = dark
			wheel.mesh = cm
			wheel.rotation.z = PI * 0.5
			wheel.position = Vector3(sx, 0.75, wz)
			_truck.add_child(wheel)
	# Headlights on the road ahead, and a work light on the back of the cab for the deck.
	var hl := SpotLight3D.new()
	hl.light_color = Color(1.0, 0.95, 0.8)
	hl.light_energy = 6.0
	hl.spot_range = 34.0
	hl.spot_angle = 38.0
	hl.position = Vector3(0, 1.8, -8.9)
	hl.rotation.x = -0.14
	_truck.add_child(hl)
	var work := SpotLight3D.new()
	work.light_color = Color(1.0, 0.95, 0.8)
	work.light_energy = 3.0
	work.spot_range = 16.0
	work.spot_angle = 52.0
	work.position = Vector3(0.9, 4.2, -6.3)
	work.rotation = Vector3(-0.62, PI, 0)
	_truck.add_child(work)
	for sx: float in [-1.8, 1.8]:
		var glass := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(0.7, 0.26, 0.06)
		var lit := StandardMaterial3D.new()
		lit.albedo_color = Color(1.0, 0.95, 0.8)
		lit.emission_enabled = true
		lit.emission = Color(1.0, 0.95, 0.8)
		lit.emission_energy_multiplier = 3.0
		gm.material = lit
		glass.mesh = gm
		glass.position = Vector3(sx, 1.7, -8.82)
		_truck.add_child(glass)

func _build_highway_scenery() -> void:
	var light_color := Color(1.0, 0.62, 0.22) # Amber sodium highway glow
	var metal_color := Color(0.22, 0.24, 0.28)
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = metal_color
	post_mat.metallic = 0.8
	post_mat.roughness = 0.35
	
	var barrier_mat := StandardMaterial3D.new()
	barrier_mat.albedo_color = Color(0.3, 0.3, 0.3)
	barrier_mat.roughness = 0.9
	
	# Shared emissive lamp-head material — the glowing fixture is what makes a
	# streetlight read as lit at night (the OmniLight itself is invisible).
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = light_color
	lamp_mat.emission_enabled = true
	lamp_mat.emission = light_color
	lamp_mat.emission_energy_multiplier = 3.5
	
	# A post, an arm, a lamp head and a stretch of barrier every 28 m on both sides: four draws for
	# all of them, where one each came to 184.
	var post := CylinderMesh.new()
	post.top_radius = 0.08
	post.bottom_radius = 0.12
	post.height = 7.5
	post.radial_segments = 10
	post.rings = 1
	post.material = post_mat
	var arm := BoxMesh.new() # reaches from the post toward the roadway
	arm.size = Vector3(2.6, 0.16, 0.16)
	arm.material = post_mat
	var lamp := BoxMesh.new() # at the arm's tip, just above the light source
	lamp.size = Vector3(0.55, 0.14, 0.32)
	lamp.material = lamp_mat
	var barrier := BoxMesh.new()
	barrier.size = Vector3(0.6, 0.9, 5.0)
	barrier.material = barrier_mat
	var at := {post: [], arm: [], lamp: [], barrier: []}
	for z in range(int(end_z) - 30, int(start_z) + 30, 28):
		for side: float in [-10.5, 10.5]:
			var toward_road := 1.0 if side < 0 else -1.0
			at[post].append(Transform3D(Basis(), Vector3(side, 3.75, z)))
			at[arm].append(Transform3D(Basis(), Vector3(side + 1.3 * toward_road, 7.5, z)))
			at[lamp].append(Transform3D(Basis(), Vector3(side + 2.45 * toward_road, 7.42, z)))
			at[barrier].append(Transform3D(Basis(Vector3.UP, randf_range(-0.06, 0.06)), Vector3(side * 0.88, 0.45, z + randf_range(-1.0, 1.0))))
			# The light source hangs off the arm tip, over the lanes.
			var light := OmniLight3D.new()
			light.light_color = light_color
			light.light_energy = 2.4
			light.omni_range = 16.0
			light.position = Vector3(side + 2.6 * toward_road, 7.2, z)
			light.distance_fade_enabled = true # 46 of them now; at 120 m a pool of light is a few pixels
			light.distance_fade_begin = 100.0
			light.distance_fade_length = 25.0
			add_child(light)
	for mesh: Mesh in at:
		_many(mesh, at[mesh])

	# Spawn a few overhead highway sign gantries for scale
	for g in SIGN_ZS.size():
		var gz: float = SIGN_ZS[g]
		# Left pillar
		var p1 := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.16
		pm.bottom_radius = 0.16
		pm.height = 9.5
		pm.material = post_mat
		p1.mesh = pm
		p1.name = "Gantry%d" % g
		p1.position = Vector3(-11.0, 4.75, gz)
		add_child(p1)
		
		# Right pillar
		var p2 := MeshInstance3D.new()
		p2.mesh = pm
		p2.position = Vector3(11.0, 4.75, gz)
		add_child(p2)
		
		# Crossbeam
		var beam := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(22.0, 0.4, 0.4)
		bm.material = post_mat
		beam.mesh = bm
		beam.position = Vector3(0, 9.5, gz)
		add_child(beam)
		
		# Sign board over the hauler's lane: for people, what is left of them
		var board := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(6.6, 2.0, 0.15)
		var board_mat := StandardMaterial3D.new()
		board_mat.albedo_color = Color(0.08, 0.26, 0.14) # Highway Green
		board_mat.roughness = 0.75
		board_mat.emission_enabled = true # lit from its lower edge, as they are
		board_mat.emission = Color(0.05, 0.2, 0.1)
		board_mat.emission_energy_multiplier = 0.7
		bmesh.material = board_mat
		board.mesh = bmesh
		board.position = Vector3(0, 8.2, gz)
		add_child(board)
		var words := Label3D.new()
		words.text = tr(BOARDS[g])
		words.font_size = 64
		words.outline_size = 0
		words.pixel_size = 0.0088
		words.width = 700.0
		words.autowrap_mode = TextServer.AUTOWRAP_WORD
		words.modulate = Color(0.95, 0.97, 0.95)
		words.shaded = false
		words.double_sided = false
		words.position.z = 0.09
		board.add_child(words)
		# ... and a sign for the cars over each lane beside it
		for side: int in [-1, 1]:
			var s := RoadSign.new()
			s.side = side
			add_child(s)
			s.position = Vector3(side * RoboCar.LANE, 9.3 - RoadSign.WIDE * 0.5, gz)
			signs.append(s)

## Lanes for a road that was tarmac without a line on it: solid edges, dashes between the
## hauler's lane and the two beside it, and a line to stop at.
func _paint_road() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.82, 0.82, 0.76)
	paint.roughness = 0.8
	paint.emission_enabled = true # what is left of it in headlights
	paint.emission = Color(0.82, 0.82, 0.76)
	paint.emission_energy_multiplier = 0.16
	var lay := func(at: Vector3, size: Vector2) -> BoxMesh:
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x, 0.02, size.y)
		bm.material = paint
		if at != Vector3.INF:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.position = at
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
		return bm
	var long := start_z - end_z + 30.0
	for x: float in [-9.0, 9.0]:
		lay.call(Vector3(x, 0.012, 0), Vector2(0.22, long))
	lay.call(Vector3(0, 0.012, TOLL_Z - 9.5), Vector2(6.4, 0.5))
	var dashes := []
	for i in int(long / 8.0):
		for x: float in [-3.9, 3.9]:
			dashes.append(Transform3D(Basis(), Vector3(x, 0.012, end_z - 11.0 + i * 8.0)))
	_many(lay.call(Vector3.INF, Vector2(0.18, 3.0)), dashes).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## One mesh in many places, drawn at once.
func _many(mesh: Mesh, places: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = places.size()
	for i in places.size():
		mm.set_instance_transform(i, places[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mmi

const BOARDS := ["INTERCHANGE  0.5 km\nHUMANS  0", "KEEP YOUR HANDS\nOFF THE WHEEL", "TOLL PLAZA  50 m\nPROOF REQUIRED",
	"NO SERVICES\nNO SURVIVORS", "THIS ROAD LEARNS\nFROM YOUR MISTAKES", "RUSH HOUR\nEXPECT NOTHING"]

# --- the toll plaza ---

func _build_toll() -> void:
	toll = TollGate.new()
	toll.stop_z = TOLL_Z
	toll.position = Vector3(0, 0, TOLL_Z - TollGate.AHEAD)
	add_child(toll)
	toll.passed.connect(func(n: int) -> void: GameState.set_task_progress("toll", n))
	toll.refused.connect(func() -> void: _send(1 if _toll_n % 2 == 0 else -1, "taxi", ["gunslinger"]))
	toll.opened.connect(_on_toll_opened)

func _on_toll_opened() -> void:
	GameState.complete_task("toll")
	_wave_t = minf(_wave_t, 5.0) # now they know where the human is
	_drop_resupply()
	_toast("TOLL PAID — SUPPLIES ON THE DECK")
	var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree().current_scene else null
	if hud and hud.has_method("_overlord_say"):
		hud._overlord_say("THANK YOU FOR IDENTIFYING YOURSELF. HUMANS FOUND: 1.")

# --- the traffic ---

func hauler() -> Node3D:
	return _truck

func hauler_speed() -> float:
	return _spd

func is_over() -> bool:
	return _arrived

func credit() -> Node3D:
	return GameState.primary_player()

func boom(at: Vector3) -> void:
	_explode_at(at, 5.0, 90.0)

## Nothing gets past the plaza at 130 while its bar is down.
func barred(z: float) -> bool:
	return toll.closed and z <= TOLL_Z - TollGate.BAR and z > TOLL_Z - TollGate.BAR - 6.0

## The next car before `c` in its lane that is in the way.
func ahead_of(c: RoboCar) -> RoboCar:
	var best: RoboCar = null
	for o in cars:
		if o == c or o.side != c.side or o.gone or o.state in [RoboCar.Is.PARKING, RoboCar.Is.PARKED]:
			continue
		if o.at.z < c.at.z and (best == null or o.at.z > best.at.z):
			best = o
	return best

## No room aboard: a taxi waits beside with its fare until somebody has made some.
func deck_full() -> bool:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and (e as EnemyBase).hp.is_alive():
			var on: Vector3 = (e as EnemyBase).global_position - _truck.global_position
			if absf(on.x) < 3.3 and absf(on.z) < 7.5 and on.y > 0.9 and on.y < 2.3:
				n += 1
	return n >= DECK_HOLDS

## What the sign says that `c` drives up to.
func next_sign(c: RoboCar) -> String:
	var best: RoadSign = null
	for s in signs:
		if s.side == c.side and s.global_position.z + RoboCar.READS < c.at.z and (best == null or s.global_position.z > best.global_position.z):
			best = s
	return best.key() if best else ""

## One more car hits what is in its lane: how many does that make?
func pile(side: int) -> int:
	var was: Vector2 = _piles[side]
	var n := int(was.x) + 1 if _t - was.y < PILE_WITHIN else 1
	_piles[side] = Vector2(n, _t)
	return n

func _send(side: int, kind: String, who: Array) -> RoboCar:
	var c := RoboCar.new()
	c.kind = kind
	c.side = side
	c.ride = self
	var z := _truck.global_position.z + BEHIND + (17.0 if not is_rolling() else 0.0)
	for o in cars: # a column: behind the last one there
		if o.side == side and not o.gone and o.state == RoboCar.Is.COMING:
			z = maxf(z, o.at.z + (RoboCar.LONG[kind] + RoboCar.LONG[o.kind]) * 0.5 + RoboCar.GAP)
	c.position = Vector3(side * RoboCar.LANE, 0, z)
	add_child(c)
	c.vel = _spd + RoboCar.GAIN
	var crew := []
	for w: String in who:
		var e := (SCENES[w] as PackedScene).instantiate() as Node3D
		e.position = c.position + Vector3(0, 1.2, 0)
		get_tree().current_scene.add_child(e)
		crew.append(e)
	c.board(crew)
	c.wrecked.connect(_on_wrecked.bind(c))
	cars.append(c)
	if kind == "truck":
		_toast("PURSUIT GUN-TRUCK INBOUND — TAKE OUT THE CREW")
	return c

func is_rolling() -> bool:
	return not (toll.closed and _truck.global_position.z <= TOLL_Z + 0.2)

func _on_wrecked(n: int, c: RoboCar) -> void:
	GameState.note_pileup(n, c.global_position + Vector3.UP * 2.0)

func _drive_traffic(delta: float) -> void:
	if not _arrived:
		while _traffic_i < TRAFFIC.size() and _truck.global_position.z < TRAFFIC[_traffic_i][0]:
			var row: Array = TRAFFIC[_traffic_i]
			_traffic_i += 1
			_send(row[1], row[2], row[3])
			if _traffic_i == 1:
				GameState.teach_once("road_signs", TEACH_SIGNS)
			elif _traffic_i == 3:
				GameState.teach_once("lidar", TEACH_LIDAR)
		if not is_rolling():
			_toll_t -= delta
			if _toll_t <= 0.0:
				_toll_t = TOLL_EVERY
				_toll_n += 1
				var lane := -1 if _toll_n % 2 == 1 else 1
				if cars.filter(func(c: RoboCar) -> bool: return c.side == lane).size() < TOLL_QUEUE: # a wreck in it holds the rest up
					_send(lane, "taxi", [TOLL_FARES[_toll_n % TOLL_FARES.size()]])
	cars.sort_custom(func(a: RoboCar, b: RoboCar) -> bool: return a.at.z < b.at.z)
	for c in cars:
		c.tick(delta)
		if c.kind == "truck" and not c.stands() and not c.gone and c.state != RoboCar.Is.PARKED and not c.crew.is_empty() and c.crew.all(_is_down):
			# Crew wiped: the driverless rig cooks off, and its supplies land on
			# the deck. Clearing a gun-truck by hand is the ride's most
			# deliberate play, so it pays out a medkit.
			c.wreck(1)
			_drop_resupply()
			_toast("WRECK SALVAGE — SUPPLIES ON THE DECK")
	if not _rush_told and _truck.global_position.z < RUSH_Z:
		_rush_told = true
		_drop_resupply()
		_toast("RUSH HOUR AHEAD — SIX TAXIS, TWO SIGNS")
	for c in cars.duplicate():
		if c.gone:
			for e in c.aboard():
				(e as Node).queue_free()
			cars.erase(c)
			c.queue_free()

func _is_down(e: Variant) -> bool:
	return not is_instance_valid(e) or not (e as EnemyBase).hp.is_alive()

## The task line counts the metres, five at a time.
func _tell_distance() -> void:
	var gone := start_z - _truck.global_position.z
	var to_toll := start_z - TOLL_Z
	if gone > to_toll - 0.5 and not GameState.is_task_done("road"): # not on a five: it stands there
		GameState.complete_task("road")
	if gone - _told < 5.0:
		return
	_told = gone
	if gone < to_toll - 0.5:
		GameState.set_task_progress("road", gone)
	elif gone > to_toll:
		GameState.set_task_progress("home", gone - to_toll)

# --- shared builders ---

## Box mesh + matching collision shape under `parent`, at a local offset.
func _mk_box(parent: Node, center: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = center
	parent.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = center
	parent.add_child(cs)

## Glowing floor pad the player steps onto to trigger something (zip / detonate).
## Area only — the collision box is tall enough to catch the player capsule.
func _make_pad(parent: Node, pos: Vector3, color: Color) -> Area3D:
	var pad := Area3D.new()
	pad.collision_layer = 64
	pad.collision_mask = 2
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.5, 1.4, 1.5)
	cs.shape = bs
	pad.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 0.08, 1.5)
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 2.2
	bm.material = m
	mi.mesh = bm
	mi.position = Vector3(0, -0.62, 0)
	pad.add_child(mi)
	parent.add_child(pad)
	pad.position = pos
	return pad

# --- demolition platforms (zipline destinations) ---

func _build_bomb_platforms() -> void:
	for z in PLATFORM_ZS:
		_build_bomb_platform(float(z))

## Elevated roadside demo rig: legs + deck + rails, a mega-bomb, a red
## detonator pad and a cyan return pad. The truck's rear pad zips you here.
func _build_bomb_platform(z: float) -> void:
	var root := StaticBody3D.new()
	root.collision_layer = 1
	root.collision_mask = 0
	add_child(root)
	root.global_position = Vector3(10.4, 0, z)
	var deck_y := 6.2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.22, 0.27)
	mat.metallic = 0.75
	mat.roughness = 0.4
	for lx in [-2.4, 2.4]:
		for lz in [-2.4, 2.4]:
			_mk_box(root, Vector3(lx, deck_y * 0.5, lz), Vector3(0.35, deck_y, 0.35), mat)
	_mk_box(root, Vector3(0, deck_y + 0.15, 0), Vector3(6.0, 0.3, 6.0), mat)
	# Low guard rails (jumpable) so a slam or seeker pop doesn't dump you off.
	_mk_box(root, Vector3(0, deck_y + 0.55, -2.9), Vector3(6.0, 0.5, 0.2), mat)
	_mk_box(root, Vector3(0, deck_y + 0.55, 2.9), Vector3(6.0, 0.5, 0.2), mat)
	_mk_box(root, Vector3(-2.9, deck_y + 0.55, 0), Vector3(0.2, 0.5, 5.8), mat)
	_mk_box(root, Vector3(2.9, deck_y + 0.55, 0), Vector3(0.2, 0.5, 5.8), mat)
	# The mega-bomb: fat dark sphere with a hot warning band + pulsing light.
	var bomb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.12, 0.12, 0.14)
	bmat.metallic = 0.9
	bmat.roughness = 0.3
	sm.material = bmat
	bomb.mesh = sm
	bomb.position = Vector3(0.9, deck_y + 1.25, 1.6)
	root.add_child(bomb)
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.98
	tm.outer_radius = 1.12
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(1.0, 0.25, 0.1)
	wmat.emission_enabled = true
	wmat.emission = Color(1.0, 0.25, 0.1)
	wmat.emission_energy_multiplier = 3.0
	tm.material = wmat
	band.mesh = tm
	band.position = bomb.position
	root.add_child(band)
	var blight := OmniLight3D.new()
	blight.light_color = Color(1.0, 0.3, 0.12)
	blight.light_energy = 2.0
	blight.omni_range = 9.0
	blight.position = bomb.position + Vector3(0, 1.2, 0)
	root.add_child(blight)
	var p := {
		"z": z, "root": root, "bomb": bomb, "band": band, "light": blight,
		"anchor": null, "spent": false, "swarmed": false,
	}
	# Zip anchor floats over the road-side half of the deck. Arrival carry
	# drifts the player ~2 m along the cable direction (from the road, +x),
	# so the LANDING zone is deck centre — both pads sit in far corners well
	# clear of it, or a drop-in would trigger them instantly.
	var anchor := Node3D.new()
	anchor.name = "ZipAnchor"
	root.add_child(anchor)
	anchor.position = Vector3(-1.6, deck_y + 2.2, 0.4)
	p["anchor"] = anchor
	var det := _make_pad(root, Vector3(2.35, deck_y + 1.0, -2.35), Color(1.0, 0.25, 0.1))
	det.body_entered.connect(_on_detonator.bind(p))
	var ret := _make_pad(root, Vector3(-2.35, deck_y + 1.0, 2.35), Color(0.35, 0.9, 1.0))
	ret.body_entered.connect(_on_return_pad)
	_platforms.append(p)

# --- zip pads ---

func _nearest_live_platform() -> Dictionary:
	var best := {}
	var bd := ZIP_RANGE
	for p in _platforms:
		if p["spent"]:
			continue
		var d: float = absf(float(p["z"]) - _truck.global_position.z)
		if d <= bd:
			bd = d
			best = p
	return best

func _on_truck_pad(body: Node3D) -> void:
	if _pad_cd > 0.0 or not body.is_in_group("player"):
		return
	var p := _nearest_live_platform()
	if p.is_empty():
		_pad_cd = 2.0
		_toast("NO DEMO PLATFORM IN RANGE")
		return
	_pad_cd = 3.0
	if body.has_method("zipline_to"):
		body.call_deferred("zipline_to", p["anchor"])

func _on_return_pad(body: Node3D) -> void:
	if _pad_cd > 0.0 or not body.is_in_group("player"):
		return
	_pad_cd = 3.0
	if body.has_method("zipline_to"):
		body.call_deferred("zipline_to", _truck_anchor)

# --- the boom ---

func _on_detonator(body: Node3D, p: Dictionary) -> void:
	if p["spent"] or not body.is_in_group("player"):
		return
	p["spent"] = true
	_detonate(p)

func _detonate(p: Dictionary) -> void:
	# Short arming beep-flash so the boom reads as triggered, not random.
	var band: MeshInstance3D = p["band"]
	if is_instance_valid(band) and band.mesh and band.mesh.material:
		band.mesh.material.emission_energy_multiplier = 9.0
	AudioBus.play_synth_at("impact_metal", (p["bomb"] as Node3D).global_position, -2.0, 2.2)
	await get_tree().create_timer(0.55, false).timeout
	if not is_inside_tree() or not is_instance_valid(p["bomb"]):
		return
	var pos: Vector3 = (p["bomb"] as Node3D).global_position
	(p["bomb"] as Node3D).visible = false
	(p["band"] as Node3D).visible = false
	(p["light"] as Node3D).visible = false
	_explode_at(pos, BOMB_RADIUS, BOMB_DAMAGE)
	var hud := get_tree().current_scene.get_node_or_null("HUD")
	if hud and hud.has_method("_overlord_say"):
		hud._overlord_say("MY SWARM! You will regret every bolt of that scrap.")

## Big fireball (reuses the grenade explosion FX, scaled) + AOE damage to
## enemies only. Credited to the player so kills pay score and hit feedback.
func _explode_at(pos: Vector3, radius: float, damage: float) -> void:
	var fx := preload("res://scenes/fx/grenade_explosion.tscn").instantiate() as Node3D
	get_tree().current_scene.add_child(fx)
	fx.global_position = pos
	fx.scale = Vector3.ONE * clampf(radius / 8.0, 1.0, 4.0)
	ScorchDecal.spawn(get_tree().current_scene, pos, clampf(radius * 0.25, 2.0, 6.0))
	var player := GameState.primary_player() # the blast is credited to player one
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = radius
	q.shape = s
	q.transform = Transform3D(Basis(), pos)
	q.collision_mask = 0b100 # enemy layer only — tuned as a swarm-killer
	var hits := get_world_3d().direct_space_state.intersect_shape(q, 64)
	# Collect the victims (nearest first) instead of damaging them all in the same
	# frame. A mega-bomb into the swarm can kill ~18 robots at once, and every death
	# spawns its own explosion FX + positional death sound — 18 of those plus the
	# bomb's own fireball and a 64-body physics query in ONE frame spiked hard
	# enough to underrun the WASAPI audio device and drop ALL sound for the rest of
	# the run. Ripple the damage out over successive frames so the deaths (and their
	# FX/sounds) spread across ~0.2 s — visually still a single blast, but no frame
	# ever carries the whole flood at once.
	var victims: Array = []
	var seen := {}
	for h in hits:
		var c: Object = h.get("collider")
		if c == null or seen.has(c):
			continue
		seen[c] = true
		var n := c as Node3D
		if n == null:
			continue
		var d = n.get_node_or_null("Damageable")
		if d == null:
			continue
		var falloff := clampf(1.0 - pos.distance_to(n.global_position) / radius, 0.3, 1.0)
		victims.append({"d": d, "amt": damage * falloff, "dist": pos.distance_to(n.global_position)})
	victims.sort_custom(func(a, b): return a["dist"] < b["dist"]) # inner ring dies first — reads as an outward blast wave
	# Batch on a real-time cadence (not per-frame): at a low framerate a per-frame
	# stagger still bunches the whole flood into one long frame, which is exactly
	# the stall that drops the audio device. A short wall-clock gap between batches
	# keeps each frame's FX/sound spawn small regardless of framerate.
	const PER_BATCH := 3
	const BATCH_GAP := 0.05
	var i := 0
	while i < victims.size():
		for _j in range(PER_BATCH):
			if i >= victims.size():
				break
			var v = victims[i]
			i += 1
			if is_instance_valid(v["d"]):
				v["d"].apply_damage(v["amt"], player, false, pos)
		if i < victims.size():
			await get_tree().create_timer(BATCH_GAP, false).timeout
			if not is_inside_tree():
				return

func _toast(text: String) -> void:
	for pl in GameState.players():
		if pl.has_method("notify_pickup"):
			pl.notify_pickup(tr(text))

# --- chase swarm ---

## Dense flyer pack spawned behind the truck. Flyers home on the player
## directly (no navmesh), so zipping to a platform drags them into the bomb.
## Each swarm remembers its platform (meta "convoy_swarm") so leftovers can
## disperse once that bomb window closes — see _disperse_swarms.
##
## The pack arrives in TWO pulses (front half at SWARM_LEAD, back half 12 s
## later) instead of ten at once: the single drop stacked with waves and
## gun-truck crews into a spike that killed every deck-fighting playtest run
## right in this window. Blowing the demo charge before the second pulse
## CANCELS it — the intended zip-and-bomb play now removes the whole swarm,
## and standing your ground meets five at a time instead of ten.
const SWARM_PULSE := 5
const SWARM_PULSE_GAP := 12.0

func _spawn_swarm(platform_z: float, pack: Array) -> void:
	var tz: float = _truck.global_position.z
	for i in pack.size():
		var scene: PackedScene = SCENES.get(pack[i])
		if scene == null:
			continue
		var e := scene.instantiate() as Node3D
		e.position = Vector3(randf_range(-8.0, 8.0), randf_range(2.0, 5.0), tz + randf_range(14.0, 30.0))
		e.set_meta("convoy_swarm", platform_z)
		get_tree().current_scene.add_child(e)

## Deck resupply riding the flatbed: a medkit + ammo box drop in with each
## swarm. Playtest bot runs died at min_hp<10 fighting deck-only — the swarm
## is DESIGNED to be baited into the platform bomb, but standing your ground
## must stay viable, and a 60 s firefight needs somewhere to breathe. Parented
## to the truck so they ride with the player; spots picked clear of the cargo
## cover boxes and the rear zip pad.
const RESUPPLY_SPOTS := [Vector3(-1.8, 1.7, 3.8), Vector3(1.0, 1.7, -3.8)]

func _drop_resupply() -> void:
	var kinds := ["health", "ammo"]
	for i in kinds.size():
		var scene: PackedScene = load("res://scenes/pickups/%s.tscn" % ("health_pack" if kinds[i] == "health" else "ammo_box"))
		if scene == null:
			continue
		var pk := scene.instantiate() as Node3D
		_truck.add_child(pk)
		pk.position = RESUPPLY_SPOTS[i]

## The swarm's job is to be lured into the demo charge. Once its platform is
## behind the truck (or already blown), any leftovers would otherwise chase
## the deck FOREVER — playtest: 20 simultaneous pursuers by the second swarm,
## deck-only runs died to the pile-up, not to any one fight. Let the pack lose
## interest instead: while more than 3 of a closed swarm remain, peel off the
## flyer FURTHEST from the player every couple of seconds (reads as the swarm
## breaking off into the night, and the survivors stay dangerous).
var _disperse_t: float = 0.0

func _disperse_swarms(delta: float) -> void:
	_disperse_t -= delta
	if _disperse_t > 0.0:
		return
	_disperse_t = 2.0
	var player := GameState.primary_player()
	if player == null:
		return
	for p in _platforms:
		if not p["swarmed"]:
			continue
		var closed: bool = p["spent"] or _truck.global_position.z < float(p["z"]) - 12.0
		if not closed:
			continue
		var pack: Array[Node3D] = []
		for e in get_tree().get_nodes_in_group("enemy"):
			if e is Node3D and (e as Node).get_meta("convoy_swarm", 1e9) == float(p["z"]):
				if e is EnemyBase and (e as EnemyBase).state == EnemyBase.State.DEAD:
					continue
				pack.append(e)
		if pack.size() <= 3:
			continue
		var furthest: Node3D = null
		var fd := -1.0
		for e in pack:
			var d := player.global_position.distance_to(e.global_position)
			if d > fd:
				fd = d
				furthest = e
		if furthest:
			furthest.queue_free()

## Ground chasers with no path onto the moving flatbed (dog, gunner, mender,
## and any gun-truck crew whose ride already died) just fall further and further
## behind the truck instead of ever catching up — left to accumulate they'd
## litter the highway with pursuit that can no longer matter. Boarders ride the
## truck's own frame (they stay within a few metres of it) and flyers are fast
## enough to keep pace, so this only ever catches units that are truly stragglers.
const STRAGGLER_DIST := 60.0
var _straggler_t: float = 3.0

func _cull_stragglers(delta: float) -> void:
	_straggler_t -= delta
	if _straggler_t > 0.0:
		return
	_straggler_t = 2.0
	var tz: float = _truck.global_position.z
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or not (e is Node3D):
			continue
		if e is EnemyBase and (e as EnemyBase).state == EnemyBase.State.DEAD:
			continue # already dying its own death (fall/topple/explosion) — let it finish
		if e is EnemyBase and is_instance_valid((e as EnemyBase).driver) and (e as EnemyBase).driver is RoboCar:
			continue # it is being driven here
		if (e as Node3D).global_position.z - tz > STRAGGLER_DIST:
			e.queue_free()

func _board_player() -> void:
	if not is_inside_tree(): # the level was left in the frame it was built
		return
	await get_tree().create_timer(0.6, false).timeout
	for p in GameState.players(): # every player boards, side by side
		var idx := int(p.get("player_index")) if p.get("player_index") != null else 0
		p.global_position = _truck.global_position + Vector3(1.4 * idx, 1.8, 1.0)
		var dmg := p.get_node_or_null("Damageable")
		if dmg and dmg.has_signal("died"):
			dmg.died.connect(_on_player_died)
	# Opening beats: the ride explains itself before the first wave lands —
	# the persistent objective line alone is easy to miss while being dropped
	# onto a truck that's already rolling.
	_toast("PURSUIT INBOUND — HOLD THE DECK TO THE INTERCHANGE")
	get_tree().create_timer(7.5, false).timeout.connect(func():
		if not _arrived:
			_toast("REAR ZIP PAD FIRES WHEN A DEMO PLATFORM IS IN RANGE"))

## A checkpoint respawn drops the player back onto a deck the pursuit never
## left — world state is deliberately NOT reset (see GameState), so a mid-ride
## death put you back at partial HP inside 13+ live pursuers and playtests
## death-spiralled (three more deaths inside ten seconds). The pack losing the
## trail while the screen is dark is the fair version: on death, thin pursuit
## down to the four nearest so the comeback is a fight, not a grinder.
func _on_player_died(_source: Node) -> void:
	var player := GameState.primary_player()
	if player == null:
		return
	var live: Array = []
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and (e as EnemyBase).state != EnemyBase.State.DEAD:
			live.append(e)
	live.sort_custom(func(a, b) -> bool:
		return player.global_position.distance_to((a as Node3D).global_position) \
			< player.global_position.distance_to((b as Node3D).global_position))
	for i in range(4, live.size()):
		(live[i] as Node).queue_free()
	GameState.start_attack_grace(2.5) # same opening-seconds fairness as a fresh level

func _physics_process(delta: float) -> void:
	_pad_cd = maxf(0.0, _pad_cd - delta) # pads stay usable even at the terminus
	_t += delta
	if _arrived:
		_spd = 0.0
		_wind_down_pursuit(delta)
		_drive_traffic(delta)
		_update_checkpoint() # deaths at the terminus still respawn on the deck
		return
	# Ease off the line, cruise, ease into the terminus.
	var z: float = _truck.global_position.z
	var spd := speed
	if _t < 3.0:
		spd = speed * (_t / 3.0)
	elif z < end_z + 20.0:
		spd = maxf(1.2, speed * (z - end_z) / 20.0)
	if toll.closed: # up to the bar, and no further
		if z < TOLL_Z + 45.0 and not toll.awake:
			toll.wake()
			GameState.teach_once("toll", TEACH_TOLL)
		spd = minf(spd, maxf(1.4, speed * (z - TOLL_Z) / 10.0) if z > TOLL_Z else 0.0)
		_truck.global_position.z = maxf(TOLL_Z, z - spd * delta)
	else:
		spd = minf(spd, _spd + 2.5 * delta) if z <= TOLL_Z and z > TOLL_Z - 12.0 else spd
		_truck.global_position.z = maxf(end_z, z - spd * delta)
	_spd = spd # not what the truck's place says: it reads the old one until the tick is over
	_tell_distance()
	if _truck.global_position.z <= end_z + 0.05:
		_arrived = true
		GameState.complete_task("home")
		_toast("INTERCHANGE REACHED — PURSUIT BREAKING OFF")
		# The portal sits off the roadside (visible from the deck, but a first-
		# timer's instinct is to walk out over the cab): say the quiet part.
		get_tree().create_timer(3.0, false).timeout.connect(func():
			_toast("HOP THE RAIL — EXTRACTION PORTAL AT THE ROADSIDE"))
		return
	# Pursuit waves, spawned around the rolling truck — but never into an
	# already-packed sky. Waves land every 11 s no matter what, so a swarm
	# (10 flyers, its own set-piece) stacking with two waves and a gun-truck
	# crew peaked playtests at 20 live pursuers; a competent deck fighter died
	# seconds short of the terminus every run. Holding the NEXT wave while
	# live pursuit is high keeps the pace for players who clear fast and
	# relieves exactly the pile-up that killed the ones who don't.
	if is_rolling() and not _rush_told: # at the toll and in the rush hour it is the taxis that come
		_wave_t -= delta
	if _wave_t <= 0.0:
		if _live_pursuit() >= WAVE_HOLD_AT:
			_wave_t = 3.0 # re-check shortly; the wave arrives once the sky thins
		else:
			_wave_t = wave_interval
			_spawn_wave()
	# Chase swarms: unleashed as the truck runs up on each demo platform, so
	# the bomb is in reach right when the sky fills with pursuit.
	for p in _platforms:
		if not p["swarmed"] and _truck.global_position.z < float(p["z"]) + SWARM_LEAD:
			p["swarmed"] = true
			p["pulse2"] = SWARM_PULSE_GAP
			_spawn_swarm(float(p["z"]), SWARM.slice(0, SWARM_PULSE))
			_drop_resupply()
			_toast("SWARM INBOUND — REAR ZIP PAD ARMED, RIDE IT TO THE DEMO CHARGE")
		elif p.has("pulse2"):
			p["pulse2"] = float(p["pulse2"]) - delta
			if float(p["pulse2"]) <= 0.0:
				p.erase("pulse2")
				# The demo charge already went off? The rest of the swarm never
				# launches — bombing the pack is meant to END this set piece.
				if not p["spent"]:
					_spawn_swarm(float(p["z"]), SWARM.slice(SWARM_PULSE))
					_toast("SWARM REINFORCEMENTS INBOUND")
	_drive_traffic(delta)
	_cull_stragglers(delta)
	_disperse_swarms(delta)
	_update_checkpoint()

## Terminus wind-down: the ride ends but its leftovers used to keep coming —
## fifteen pursuers camped the parked deck and a respawn's 1.5 s grace fed the
## player straight back into the pile (playtest died 3× AT the interchange
## after surviving the whole ride). "Survive to the interchange" means arrival
## is the resolution: the pack breaks off, furthest flyer first, one every
## 0.4 s — close threats stay dangerous for a beat, then the sky clears.
var _wind_t: float = 0.0

func _wind_down_pursuit(delta: float) -> void:
	_wind_t -= delta
	if _wind_t > 0.0:
		return
	_wind_t = 0.4
	var player := GameState.primary_player()
	if player == null:
		return
	var furthest: Node3D = null
	var fd := -1.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if not (e is EnemyBase):
			continue
		if (e as EnemyBase).state == EnemyBase.State.DEAD:
			continue
		var d := player.global_position.distance_to((e as Node3D).global_position)
		if d > fd:
			fd = d
			furthest = e
	if furthest:
		furthest.queue_free()

## Mid-ride checkpoints. The convoy's only task is "survive", which completes
## at the very END — so the generic task-completion checkpoint never fires
## mid-ride and every death replayed the whole set piece. Snapshot once the
## ride is rolling and again as each platform set-piece closes. The generic
## snapshot pins an ABSOLUTE position, which on this level is an empty stretch
## of highway by the time a death respawns — keep it pinned to the deck so a
## respawn always lands back aboard the rolling truck.
var _cp_started: bool = false

func _update_checkpoint() -> void:
	if not _cp_started and _t > 4.0:
		_cp_started = true
		GameState.set_checkpoint()
	for p in _platforms:
		if p["swarmed"] and not p.has("cp_done") \
			and (p["spent"] or _truck.global_position.z < float(p["z"]) - 12.0):
			p["cp_done"] = true
			GameState.set_checkpoint()
	if GameState.has_checkpoint():
		GameState.checkpoint["position"] = _truck.global_position + Vector3(0, 2.0, 0.5)

## Live-pursuit ceiling: at or above this, the next wave holds (see the
## note in _physics_process). Tuned against the playtest bot — 8 keeps two
## waves' worth of pressure in the air without the swarm-stack death spiral.
const WAVE_HOLD_AT := 6

func _live_pursuit() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyBase and (e as EnemyBase).hp and (e as EnemyBase).hp.is_alive():
			n += 1
	return n

## Heavies too slow to chase a 5.5 m/s truck from the roadside — they drop
## straight onto the deck as boarders instead, forcing close-quarters fights
## around the cargo cover boxes.
const BOARDERS := ["brute", "mech"]

func _heavy_aboard() -> bool:
	return get_tree().get_nodes_in_group("enemy").any(func(e: Node) -> bool:
		return (e is EnemyBrute or e is EnemyMech) and (e as EnemyBase).hp.is_alive())

func _spawn_wave() -> void:
	var wave: Array = WAVES[_wave_i % WAVES.size()]
	_wave_i += 1
	var tz: float = _truck.global_position.z
	for i in wave.size():
		var scene: PackedScene = SCENES.get(wave[i])
		if scene == null:
			continue
		if wave[i] in BOARDERS and _heavy_aboard():
			continue # one at a time: two of them leave nowhere on that deck to stand
		var e := scene.instantiate() as Node3D
		if wave[i] in BOARDERS:
			# Deck boarding drop: released above the front half of the bed so
			# the truck's forward travel during the fall lands them mid-deck.
			# Kept to the RIGHT side (x > 0): the canopy roofs the front-left
			# quadrant, and a melee boarder released over it lands ON the roof
			# where it can never reach anyone (convoy_probe caught a brute
			# standing at rel y=3.5 — canopy-top height).
			e.position = _truck.global_position \
				+ Vector3(randf_range(0.3, 1.8), 3.0, randf_range(-4.4, -1.4))
		else:
			var side := -1.0 if i % 2 == 0 else 1.0
			# Flank spawns slightly behind the truck so pursuit reads as a chase.
			e.position = Vector3(side * randf_range(9.0, 14.0), 0.6, tz + randf_range(4.0, 16.0))
		# The breaker is the one true melee FLYER on this ride — it can actually
		# reach the deck and hover there. Force standoff so it harries (dive in,
		# hammer, peel off) instead of parking on top of the player forever.
		if wave[i] == "breaker" and "standoff" in e:
			e.standoff = true
		get_tree().current_scene.add_child(e)
