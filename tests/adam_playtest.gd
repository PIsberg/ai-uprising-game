extends Node3D
## ADAM (AdamBoss) fought by a bot with the real keys and a rifle, in the real level: `dodges`
## waits for it, steps aside at the last moment and shoots while it is open; `stands` shoots
## all the time and does not move; `skis` rounds the bowl in the tuck and shoots when it is
## open. Prints how long each takes, how often it was hit and what share of its shots met an
## open one. Fails if dodging does not save most of the damage, or never wins. (\`skis\` only goes
## round: it is safe there and gets nowhere, which is as it should be.)
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 res://tests/adam_playtest.tscn -- how=dodges tier=1

const LevelIds := preload("res://tests/level_ids.gd")
const GUN := 190.0         ## damage a second while it fires: a rifle in good hands

var _hows: PackedStringArray = ["dodges", "stands", "skis"]
var _tier := 1
var _fails: Array[String] = []

func _ready() -> void:
	seed(4)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("how="):
			_hows = a.substr(4).split(",")
		elif a.begins_with("tier="):
			_tier = int(a.substr(5))
	_run.call_deferred()

func _key(a: String, down: bool) -> void:
	if down and not Input.is_action_pressed(a):
		Input.action_press(a)
	elif not down and Input.is_action_pressed(a):
		Input.action_release(a)

func _run() -> void:
	get_tree().current_scene = self if get_tree().current_scene == null else get_tree().current_scene
	var hurt := {}
	var took := {}
	for how in _hows:
		GameState.difficulty = _tier
		var lvl := (load("res://scenes/levels/level_descent.tscn") as PackedScene).instantiate()
		add_child(lvl)
		GameState.set_state(GameState.State.PLAYING)
		GameState._bounty_cd = 1000.0
		for i in 30:
			await get_tree().physics_frame
		for e in get_tree().get_nodes_in_group("enemy"):
			e.queue_free()
		var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
		var hp := p.get("hp") as Damageable
		hp.max_health = 1.0e5
		hp.current_health = 1.0e5
		var struck := [0]
		hp.damaged.connect(func(_a: float, _s: Node) -> void: struck[0] += 1)
		var land := LossLandscape.now
		land.out = [true, true]
		p.global_position = LossSurface.place(300.0, 0.0, 0.2)
		var t := 0.0
		var open := 0
		var fired := 0
		var marks := []
		var stage := 1
		var side := 1.0
		while t < 240.0 and (land.adam == null or land.adam.hp.current_health > 0.0):
			await get_tree().physics_frame
			t += 1.0 / 60.0
			var a := land.adam
			if a == null or not is_instance_valid(a.robot):
				continue
			if a.stage != stage:
				stage = a.stage
				marks.append("%.0f s" % t)
			open += int(a.is_open)
			var to := a.robot.global_position - p.global_position
			var far := Vector2(to.x, to.z).length()
			var way := Vector3(to.x, 0, to.z).normalized()
			p.rotation.y = lerp_angle(p.rotation.y, atan2(-to.x, -to.z), 0.2)
			var near_ring := a.ph in [AdamBoss.Ph.CROUCH, AdamBoss.Ph.LEAP] and p.global_position.distance_to(a._to) < AdamBoss.BLAST + 1.5
			var coming := not a.is_open and far < 11.0 and a._go.length() > 3.0
			if how == "skis":
				_key("crouch", true)
				var mid := LossSurface.place(LossSurface.LAST.y, 0.0)
				var out := p.global_position - mid
				var round_it := Vector3(-out.z, 0, out.x).normalized() + Vector3(out.x, 0, out.z).normalized() * (0.6 if out.length() < 20.0 else -0.4)
				p.rotation.y = atan2(-round_it.x, -round_it.z)
				_key("move_forward", true)
			elif how == "dodges":
				_key("move_right", (coming or near_ring) and side > 0.0)
				_key("move_left", (coming or near_ring) and side < 0.0)
				_key("sprint", coming or near_ring)
				if not coming and not near_ring and Engine.get_physics_frames() % 90 == 0:
					side = -side
				_key("dash", coming and far < 7.0)
			if how == "stands" or a.is_open:
				fired += 1
				a.robot.hp.apply_damage(GUN / 60.0, p, false, p.global_position)
			for e in get_tree().get_nodes_in_group("enemy"): # and a little for the others
				if e != a.robot and e is EnemyBase and (e as EnemyBase).hp.is_alive() and Engine.get_physics_frames() % 60 == 0 and e.global_position.distance_to(p.global_position) < 20.0:
					(e as EnemyBase).hp.apply_damage(60.0, p, false, p.global_position)
		for k in ["move_right", "move_left", "sprint", "dash", "crouch", "move_forward"]:
			_key(k, false)
		hurt[how] = 1.0e5 - hp.current_health
		took[how] = t
		var done := land.adam != null and land.adam.hp.current_health <= 0.0
		print("%-7s %s after %.0f s (%s), hit %d times for %.0f, open %.0f %% of the time" % [how, "won" if done else "NOT won", t, ", ".join(marks), struck[0], 1.0e5 - hp.current_health, 100.0 * open / maxf(1.0, t * 60.0)])
		if not done and how == "dodges":
			_fails.append("%s does not win" % how)
		LevelIds.unload(lvl)
		for i in 5:
			await get_tree().physics_frame
	if hurt.has("dodges") and hurt.has("stands") and hurt["dodges"] * 1.7 > hurt["stands"]:
		_fails.append("dodging does not help")
	if took.has("dodges") and took.has("stands") and took["dodges"] > took["stands"] * 1.5:
		_fails.append("standing still is quicker by far")
	print("RESULT ", "PASS" if _fails.is_empty() else "FAIL")
	for f in _fails:
		print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
