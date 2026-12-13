extends Node3D
## Probe (headless, not in the suite: ~8 min): do the snipers and gunners
## posted on vantage decks stay there now that ramps reach the decks (#490)?
## On every level with one, built for real, the player (god mode) stands on the
## floor about 12 m from the post; once the robot has spawned and woken it is
## watched for WATCH seconds. It must not walk down (its feet more than 1 m
## under the deck top). Before the post leash (EnemyBase.POST_LEASH) the desert
## snipers backed away from a player that close (their spacing keeps 0.7 of a
## 34 m preferred range) and walked off their decks in about 6 s.
##   godot --headless --path . --audio-driver Dummy res://tests/deck_post_probe.tscn
##   ... -- levels=desert,uplink   (only those)

const LevelIds := preload("res://tests/level_ids.gd")
const TYPES := ["sniper", "gunner"]
const WATCH := 20.0
const RING := 12.0

var left := 0
var stayed := 0

func _ready() -> void:
	_run.call_deferred()

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _run() -> void:
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("levels="):
			only = a.trim_prefix("levels=").split(",")
	for id: String in LevelIds.all():
		if not only.is_empty() and not only.has(id):
			continue
		var def: Dictionary = LevelDefs.get_def(id)
		var posts: Array = (def.get("enemies", []) as Array).filter(func(e: Dictionary) -> bool:
			return String(e.get("type", "")) in TYPES and (e.get("pos", Vector3.ZERO) as Vector3).y > 1.5)
		if posts.is_empty():
			continue
		await _level(id, posts)
	print("SUMMARY %d of %d deck posts walked down within %.0f s" % [left, left + stayed, WATCH])
	var ok := left == 0 and stayed >= 3
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _level(id: String, posts: Array) -> void:
	var lvl: Node = (load("%s/level_%s.tscn" % [LevelIds.LEVEL_DIR, id]) as PackedScene).instantiate()
	add_child(lvl)
	var player: CharacterBody3D = null
	for i in 150:
		if player == null:
			player = get_tree().get_first_node_in_group("player") as CharacterBody3D
			if player:
				player.set("_god", true)
		await get_tree().physics_frame
	if player == null:
		print("DECK %s: no player" % id)
		LevelIds.unload(lvl)
		return
	var nav_map := (lvl as Node3D).get_world_3d().navigation_map
	for e: Dictionary in posts:
		var post: Vector3 = e["pos"]
		var stand := Vector3.INF
		for k in 24:
			var a := TAU * k / 24.0
			var want := post + Vector3(cos(a), 0.0, sin(a)) * RING
			want.y = 0.0
			var nav := NavigationServer3D.map_get_closest_point(nav_map, want)
			if nav.y < 0.6 and _flat(nav, want) < 1.0:
				stand = nav
				break
		if stand == Vector3.INF:
			print("DECK %s %s at %s: no floor point %.0f m away" % [id, e["type"], post, RING])
			continue
		player.global_position = stand + Vector3.UP * 0.2
		player.velocity = Vector3.ZERO
		# Wait for it to spawn (a trigger may hold it) and wake.
		var bot: Node3D = null
		for i in 360:
			for r in get_tree().get_nodes_in_group("enemy"):
				if r is EnemyBase and _flat((r as Node3D).global_position, post) < EnemyBase.POST_LEASH + 0.5 and (r as Node3D).global_position.y > post.y - 1.0 \
						and r.get_script().resource_path.get_file().contains(String(e["type"])):
					bot = r
					break
			if bot != null:
				break
			player.global_position = stand + Vector3.UP * 0.2
			await get_tree().physics_frame
		if bot == null:
			var near: Array = []
			for r in get_tree().get_nodes_in_group("enemy"):
				if r is Node3D and _flat((r as Node3D).global_position, post) < 15.0:
					near.append("%s at %s" % [(r as Node).get_script().resource_path.get_file(), str((r as Node3D).global_position.snapped(Vector3.ONE * 0.1))])
			var under := NavigationServer3D.map_get_closest_point(nav_map, post)
			print("DECK %s %s at %s: never spawned near its post (navmesh nearest the post %s; robots within 15 m: %s)" % [id, e["type"], post, str(under.snapped(Vector3.ONE * 0.1)), ", ".join(near)])
			continue
		var deck_y: float = bot.global_position.y
		var t := 0.0
		var down_at := -1.0
		var far := 0.0
		while t < WATCH and is_instance_valid(bot):
			player.global_position = stand + Vector3.UP * 0.2 # hold still: the camper on the floor
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			far = maxf(far, _flat(bot.global_position, post))
			if down_at < 0.0 and bot.global_position.y < deck_y - 1.0:
				down_at = t
		if down_at >= 0.0:
			left += 1
		else:
			stayed += 1
		print("DECK %s %s on a %.1f m deck, player 12 m off on the floor: %s, strayed up to %.1f m from its post" % [id, e["type"], deck_y,
			("WALKED DOWN after %.1f s" % down_at) if down_at >= 0.0 else "stayed up %.0f s" % WATCH, far])
	LevelIds.unload(lvl)
	await get_tree().create_timer(0.3).timeout
