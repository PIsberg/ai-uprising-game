# @lat: [[level-system#Time Slip]]
class_name SleeperCradle
extends StaticBody3D
## A robot asleep in its cradle at 03:13, one minute before it woke. It is the same
## robot as the one that holds this room NOW: `spawner` puts that one there. Break
## the sleeper and its present self never was (TimeSlip.unmake): not yet awake, its
## spawner goes; already fighting, it comes apart the moment you are back.
## Belongs to 03:13 (claimed by LevelBuilder), so it cannot be touched from NOW.
## tests/time_slip_probe.

signal broken(cradle: SleeperCradle)

const HEALTH := 110.0
const SLEEP := Color(0.25, 1.0, 0.45)

var enemy_scene: PackedScene
var spawner: EnemySpawner
var slip: TimeSlip
var robot: Node = null       ## the present self, once it has spawned
var is_broken: bool = false
var hp: Damageable
var sleeper: Node3D
var _light: OmniLight3D
var _t: float = 0.0

func _ready() -> void:
	collision_layer = 1 | 4 # world for rounds, enemy so melee and the ultimate reach it
	collision_mask = 0
	add_to_group("sleeper_cradle")
	add_to_group("surf_metal")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.3, 2.2, 1.3)
	cs.shape = bs
	cs.position.y = 1.1
	add_child(cs)
	hp = Damageable.new()
	hp.name = "Damageable"
	hp.max_health = HEALTH
	add_child(hp)
	hp.died.connect(_on_broken)
	if spawner:
		spawner.spawned.connect(func(e: Node3D) -> void: robot = e)
	_dock()
	_light = OmniLight3D.new()
	_light.light_color = SLEEP
	_light.light_energy = 1.1
	_light.omni_range = 3.2
	_light.position = Vector3(0, 2.2, -0.9)
	add_child(_light)

## The chassis itself, idle: no AI, no collision, out of every enemy count.
func _dock() -> void:
	if enemy_scene == null:
		return
	sleeper = enemy_scene.instantiate() as Node3D
	if "preview" in sleeper:
		sleeper.set("preview", true)
	add_child(sleeper)
	sleeper.remove_from_group("enemy")
	sleeper.set_physics_process(false)
	sleeper.set_process(false)
	if sleeper.has_method("doze"):
		sleeper.call("doze")
	for c in [sleeper] + sleeper.find_children("*", "CollisionObject3D", true, false):
		if c is CollisionObject3D:
			(c as CollisionObject3D).collision_layer = 0
			(c as CollisionObject3D).collision_mask = 0
	for l in sleeper.find_children("*", "Light3D", true, false):
		(l as Light3D).light_color = SLEEP
		(l as Light3D).light_energy = minf((l as Light3D).light_energy, 0.8)
	for p in sleeper.find_children("*", "GPUParticles3D", true, false) + sleeper.find_children("*", "CPUParticles3D", true, false):
		p.set("emitting", false)

func _process(delta: float) -> void:
	if is_broken:
		return
	_t += delta
	_light.light_energy = 0.8 + 0.5 * sin(_t * 1.6) # breathing

func _on_broken(_source: Node) -> void:
	if is_broken:
		return
	is_broken = true
	collision_layer = 0
	_light.light_color = Color(1.0, 0.25, 0.15)
	_light.light_energy = 0.7
	AudioBus.play_synth_at("overlord_glitch", global_position + Vector3.UP, 0.0, 1.3)
	if is_instance_valid(sleeper):
		KillFx.disintegrate(sleeper) # frees it when it has burnt away
	if slip:
		slip.unmake(spawner, robot if is_instance_valid(robot) else null)
	broken.emit(self)
