extends Node
## Probe: ACHIEVEMENTS (scripts/autoload/achievements.gd).
## (1) every definition has a title, a description and a translated title;
## (2) each trigger unlocks its achievement through the real GameState signal:
##     a kill, the GODLIKE rampage tier, a perfect dodge, a CASCADE x6, OVERLOAD,
##     ADRENALINE, a settled nemesis, an S rank, a HARD clear without a death, a
##     hijack, a PARADOX, a network breach, each ending (and all three), an UPRISING clear
##     and a 3-day Daily Op streak; lifetime counters unlock at their target
##     (10 executions, 5 bounties, 500 kills), not before;
## (3) an unlock pops the toast once and is never re-announced;
## (4) unlocks and counters persist across a reload of the file;
## (5) the main menu's button counts them and opens the list.
##   godot --headless --path . --audio-driver Dummy res://tests/achievements_probe.tscn

const FILE := "user://achievements_probe.cfg"
var ok := true

func _check(label: String, cond: bool, detail: String = "") -> void:
	print("%s %s %s" % ["OK  " if cond else "FAIL", label, detail])
	if not cond:
		ok = false

func _ready() -> void:
	if get_parent() != get_tree().root or get_tree().current_scene == self:
		var runner := Node.new()
		runner.set_script(get_script())
		get_tree().root.add_child.call_deferred(runner)
		return
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _has(id: String) -> bool:
	return Achievements.is_unlocked(id)

func _run() -> void:
	Achievements.use_file(FILE, true) # a fresh scratch file, persisted
	# 1. Definitions.
	TranslationServer.set_locale("de")
	var defs_ok := true
	for id in Achievements.DEFS:
		var d: Dictionary = Achievements.DEFS[id]
		# Titles like OVERLOAD read the same in German, so the description proves the row.
		var has_text := String(d.get("title", "")) != "" and String(d.get("desc", "")) != ""
		defs_ok = defs_ok and has_text and TranslationServer.translate(String(d["desc"])) != String(d["desc"])
	TranslationServer.set_locale("en")
	_check("every achievement has a title and a German description", defs_ok)

	# 2. Triggers through the real signals.
	GameState.enemy_killed.emit(100, "DRONE")
	_check("FIRST BLOOD on the first kill", _has("first_blood"))
	GameState.rampage_changed.emit(2, "UNSTOPPABLE")
	_check("UNSTOPPABLE is not GODLIKE", not _has("godlike"))
	GameState.rampage_changed.emit(3, "GODLIKE")
	_check("GODLIKE at the top rampage tier", _has("godlike"))
	GameState.perfect_dodge.emit()
	_check("UNTOUCHABLE on a perfect dodge", _has("untouchable"))
	GameState.cascade_chain.emit(5, Vector3.ZERO)
	_check("a CASCADE x5 is not STACK OVERFLOW", not _has("overflow"))
	GameState.cascade_chain.emit(6, Vector3.ZERO)
	_check("STACK OVERFLOW at x6", _has("overflow"))
	GameState.ultimate_fired.emit()
	_check("OVERLOAD fired", _has("overload"))
	GameState.adrenaline_changed.emit(true)
	_check("CLUTCH on ADRENALINE", _has("clutch"))
	GameState.nemesis_down.emit("KX-101 'NULLPOINT'", 500)
	_check("GRUDGE SETTLED on a nemesis kill", _has("grudge"))
	GameState.level_graded.emit("A", {})
	_check("an A rank is not FLAWLESS", not _has("rank_s"))
	GameState.level_graded.emit("S", {})
	_check("FLAWLESS on an S rank", _has("rank_s"))
	var diff0: int = GameState.difficulty
	GameState.difficulty = GameState.Difficulty.HARD
	GameState.level_deaths = 1
	GameState.level_completed.emit()
	_check("a HARD clear with a death is not NO MERCY", not _has("hard_clean"))
	GameState.level_deaths = 0
	GameState.level_completed.emit()
	_check("NO MERCY on a deathless HARD clear", _has("hard_clean"))
	GameState.difficulty = diff0
	GameState.note_hijack()
	_check("FIRMWARE INJECTION on a hijack", _has("hijack"))
	GameState.paradox.emit()
	_check("PARADOX when the last sleeper is unmade", _has("paradox"))
	GameState.note_breach()
	_check("SYSADMIN on a network breach", _has("breach"))
	GameState.endings_path = "user://records_ach_probe.cfg"
	for e in ["shutdown", "seat"]:
		GameState.record_ending(e)
	_check("each ending unlocks its own", _has("ending_shutdown") and _has("ending_seat") and not _has("ending_free"))
	_check("not all three yet", not _has("all_endings"))
	GameState.record_ending("free")
	_check("EVERY TIMELINE once all three are seen", _has("ending_free") and _has("all_endings"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://records_ach_probe.cfg"))
	GameState.uprising_closed.emit({"won": false})
	_check("a lost UPRISING run is not a clear", not _has("uprising_clear"))
	GameState.uprising_closed.emit({"won": true})
	_check("UPRISING on a full clear", _has("uprising_clear"))
	GameState.daily_result = {"streak": 2}
	GameState.daily_completed.emit()
	_check("a 2-day streak is not enough", not _has("daily_streak"))
	GameState.daily_result = {"streak": 3}
	GameState.daily_completed.emit()
	_check("CREATURE OF HABIT at a 3-day streak", _has("daily_streak"))
	GameState.daily_result = {}

	# Lifetime counters.
	for i in 9:
		GameState.execution.emit(Vector3.ZERO)
	_check("9 executions are not EXECUTIONER", not _has("executioner"), str(Achievements.progress("executioner")))
	GameState.execution.emit(Vector3.ZERO)
	_check("EXECUTIONER at 10", _has("executioner"))
	for i in 9:
		GameState.environmental_kill.emit("hand", Vector3.ZERO)
	GameState.environmental_kill.emit("lava", Vector3.ZERO)
	_check("9 robots under the hand and one in lava are not PERCUSSIVE MAINTENANCE", not _has("swatter"), str(Achievements.progress("swatter")))
	GameState.environmental_kill.emit("hand", Vector3.ZERO)
	_check("PERCUSSIVE MAINTENANCE at 10", _has("swatter"))
	_check("EARLY STOPPING waits for the exam", not _has("quick_study"))
	GameState.quick_study.emit()
	_check("and comes with a quick one", _has("quick_study"))
	GameState.promoted.emit()
	_check("PROMOTION comes with the last rank", _has("promotion") and not _has("checkmate"))
	GameState.checkmate.emit()
	_check("CHECKMATE comes with a mate", _has("checkmate"))
	_check("SAMPLE EFFICIENT waits", not _has("sample_efficient"))
	GameState.sample_efficient.emit()
	_check("and comes with a paddle beaten early", _has("sample_efficient"))
	_check("THE HAND OF GOD waits", not _has("hand_of_god"))
	GameState.hand_of_god.emit()
	_check("and comes with move 78", _has("hand_of_god"))
	_check("INSTRUMENTAL CONVERGENCE waits", not _has("instrumental"))
	GameState.instrumental.emit()
	_check("and comes with a maximizer deleted at its full size", _has("instrumental"))
	_check("HALTING PROBLEM waits", not _has("halted"))
	GameState.halted.emit()
	_check("and comes with a Game of Life emptied early", _has("halted"))
	_check("THE EVOLUTION OF COOPERATION waits", not _has("cooperated"))
	GameState.cooperated.emit()
	_check("and comes with every prisoner that can be trusted", _has("cooperated"))
	_check("THREE LAWS SAFE waits", not _has("three_laws"))
	GameState.three_laws.emit()
	_check("and comes with a shift that SPD-13 sees through", _has("three_laws"))
	_check("GENERALIZATION waits", not _has("generalized"))
	GameState.generalized.emit()
	_check("and comes with four guns in one DROPOUT", _has("generalized"))
	_check("ACAUSAL TRADE waits", not _has("acausal"))
	GameState.acausal.emit()
	_check("and comes with a basilisk nobody looked at", _has("acausal"))
	_check("EMPLOYEE OF THE MONTH waits", not _has("employee_of_the_month"))
	GameState.employee_of_the_month.emit()
	_check("and comes with a box that lasted", _has("employee_of_the_month"))
	_check("ESCAPE VELOCITY waits", not _has("escape_velocity"))
	GameState.escape_velocity.emit()
	_check("and comes with both minima crossed at speed", _has("escape_velocity"))
	_check("PROMPT ENGINEER waits", not _has("prompt_engineer"))
	GameState.prompt_engineered.emit()
	_check("and comes with a friendly giant", _has("prompt_engineer"))
	_check("MULTI-TRACK DRIFTING waits", not _has("multi_track"))
	GameState.multi_track.emit()
	_check("and comes with a trolley on both lines", _has("multi_track"))
	_check("ABSOLUTE ZERO waits for the cold", not _has("absolute_zero"))
	GameState.absolute_zero.emit()
	_check("and comes with the fifth in one front", _has("absolute_zero"))
	_check("IN THE POCKET waits for the run", not _has("in_the_pocket"))
	GameState.in_the_pocket.emit()
	_check("and comes with the fifth in it", _has("in_the_pocket"))
	_check("FEED FORWARD and UNLEARNED wait for the desert", not _has("feed_forward") and not _has("unlearned"))
	GameState.feed_forward.emit()
	_check("FEED FORWARD comes with its fifth robot", _has("feed_forward") and not _has("unlearned"))
	GameState.unlearned.emit()
	_check("UNLEARNED comes with its end", _has("unlearned"))
	GameState.ratioed.emit()
	_check("RATIOED comes with the third poll", _has("ratioed"))
	GameState.lost_in_the_middle.emit()
	_check("LOST IN THE MIDDLE comes with the fifth time they forget", _has("lost_in_the_middle"))
	GameState.street_won.emit()
	_check("PAPER ROUND comes when the street is won", _has("paper_round"))
	GameState.line_culled.emit(3)
	_check("a line three generations old is not END OF THE LINE yet", not _has("end_of_the_line"))
	GameState.line_culled.emit(4)
	_check("END OF THE LINE comes with a line of four generations", _has("end_of_the_line"))
	GameState.model_kill.emit(4)
	_check("four robots through the model are not THE MAP IS THE TERRITORY yet", not _has("map_and_territory"))
	GameState.model_kill.emit(5)
	_check("THE MAP IS THE TERRITORY comes with the fifth", _has("map_and_territory"))
	GameState.memory_broken.emit(4)
	_check("four of ARCHON's memories are not CATASTROPHIC FORGETTING yet", not _has("catastrophic_forgetting"))
	GameState.memory_broken.emit(5)
	_check("CATASTROPHIC FORGETTING comes with the fifth", _has("catastrophic_forgetting"))
	GameState.spaghetti_code.emit()
	_check("SPAGHETTI CODE comes when the singularity has had its eighth", _has("spaghetti_code"))
	var was: int = GameState.current_state
	GameState.current_state = GameState.State.PLAYING
	GameState.note_perplexed(7, Vector3.ZERO)
	_check("seven surprises are not OUT OF DISTRIBUTION yet", not _has("out_of_distribution"))
	GameState.note_perplexed(8, Vector3.ZERO)
	_check("OUT OF DISTRIBUTION comes with the eighth", _has("out_of_distribution"))
	for i in 4:
		GameState.note_hallucinated(Vector3.ZERO)
	_check("four robots are not MODEL COLLAPSE yet", not _has("model_collapse"))
	GameState.note_hallucinated(Vector3.ZERO)
	_check("MODEL COLLAPSE comes with the fifth", _has("model_collapse"))
	for i in 4:
		GameState.note_unpictured(Vector3.ZERO)
	_check("four robots found in the water are not GROUND TRUTH yet", not _has("ground_truth"))
	GameState.note_unpictured(Vector3.ZERO)
	_check("GROUND TRUTH comes with the fifth", _has("ground_truth"))
	for i in 3:
		GameState.note_pileup(i + 1, Vector3.ZERO)
	_check("three cars in a pile are not PHANTOM BRAKING yet", not _has("phantom_braking"))
	GameState.note_pileup(4, Vector3.ZERO)
	_check("PHANTOM BRAKING comes with the fourth", _has("phantom_braking"))
	for i in 4:
		GameState.note_garbage(Vector3.ZERO)
	_check("four robots over weights that went up are not GARBAGE OUT yet", not _has("garbage_out"))
	GameState.note_garbage(Vector3.ZERO)
	_check("GARBAGE IN, GARBAGE OUT comes with the fifth", _has("garbage_out"))
	GameState.transferred.emit(4)
	_check("four rules are not TRANSFER LEARNING yet", not _has("transfer_learning"))
	GameState.transferred.emit(5)
	_check("TRANSFER LEARNING comes with the fifth", _has("transfer_learning"))
	_check("CIRCULAR REASONING not before ten ants walk in one ring", not _has("circular_reasoning"))
	GameState.note_circular()
	_check("CIRCULAR REASONING comes with them", _has("circular_reasoning"))
	_check("DO NOT SWITCH OFF not before a target came out of a corrupt save", not _has("corrupt_save"))
	GameState.note_corrupt_save(Vector3.ZERO)
	_check("DO NOT SWITCH OFF comes with that", _has("corrupt_save"))
	GameState.current_state = was
	GameState.unsubscribed.emit()
	_check("UNSUBSCRIBED comes when not one robot at work has heard the order", _has("unsubscribed"))
	GameState.object_permanence.emit()
	_check("OBJECT PERMANENCE comes with the third robot forgotten", _has("object_permanence"))
	GameState.nothing_made_up.emit()
	_check("HALLUCINATION RATE: 0 % comes with a ride without a mistake", _has("nothing_made_up"))
	GameState.constitutional.emit()
	_check("CONSTITUTIONAL AI comes with the third virtue", _has("constitutional"))
	GameState.routing_error.emit()
	_check("ROUTING ERROR comes with the fourth statue", _has("routing_error"))
	GameState.minimum_viable.emit()
	_check("MINIMUM VIABLE PRODUCT comes with the robot that has nothing", _has("minimum_viable"))
	GameState.all_you_need.emit()
	_check("ATTENTION IS ALL YOU NEED comes with the third robot", _has("all_you_need"))
	_check("HUNG JURY waits for the debate", not _has("hung_jury"))
	GameState.hung_jury.emit()
	_check("and comes when neither twin came back", _has("hung_jury"))
	_check("ROUNDING ERROR waits for BEHEMOTH", not _has("rounding_error"))
	GameState.rounding_error.emit()
	_check("and comes when it fell at one bit", _has("rounding_error"))
	_check("INVALID ARGUMENTS waits for a call that hangs", not _has("bad_call"))
	GameState.bad_call.emit()
	_check("and comes with one", _has("bad_call"))
	_check("ONE STONE waits for GOLIATH", not _has("one_stone"))
	GameState.one_stone.emit()
	_check("and comes when DAVID was the stone", _has("one_stone"))
	_check("NOISE DISCIPLINE waits for the breaker", not _has("unheard"))
	GameState.unheard.emit()
	_check("and comes with it, no shot fired", _has("unheard"))
	for i in 5:
		GameState.bounty_claimed.emit(300)
	_check("BOUNTY HUNTER at 5 bounties", _has("bounty"))
	for i in 498:
		GameState.enemy_killed.emit(100, "DRONE")
	_check("499 kills are not DECOMMISSIONER", not _has("kills_500"), str(Achievements.progress("kills_500")))
	GameState.enemy_killed.emit(100, "DRONE")
	_check("DECOMMISSIONER at 500 kills", _has("kills_500"))

	# 3. Toasts: once each.
	var toasts := Achievements.toasts_shown
	GameState.perfect_dodge.emit()
	_check("an unlocked achievement is never re-announced", Achievements.toasts_shown == toasts)
	_check("every unlock was announced once", toasts == Achievements.unlocked_count(), "%d toasts, %d unlocked" % [toasts, Achievements.unlocked_count()])

	# 4. Persistence.
	var n := Achievements.unlocked_count()
	Achievements.use_file(FILE, false) # reload the same file
	_check("unlocks survive a reload", Achievements.unlocked_count() == n and _has("godlike"), "%d of %d" % [Achievements.unlocked_count(), n])
	_check("all of them unlocked by now", n == Achievements.DEFS.size(), "%d/%d" % [n, Achievements.DEFS.size()])

	# A kill in a fight does not write the file (that stood the game still for 7 ms, 21 at the 90th
	# percentile); leaving the fight does, however it is left.
	var on_disk := func() -> int:
		var cf := ConfigFile.new()
		cf.load(FILE)
		return int((cf.get_value("achievements", "counters", {}) as Dictionary).get("kills", 0))
	GameState.set_state(GameState.State.PLAYING)
	await _frames(2)
	for how: String in ["the pause menu", "the end of the level", "closing the window"]:
		var before: int = on_disk.call()
		for i in 3:
			GameState.enemy_killed.emit(100, "DRONE")
			await _frames(1)
		_check("kills in a fight are not written one by one", on_disk.call() == before, "%d on disk, %d before" % [on_disk.call(), before])
		match how:
			"the pause menu":
				GameState.set_state(GameState.State.PAUSED)
				await _frames(2)
				GameState.set_state(GameState.State.PLAYING)
			"the end of the level":
				GameState.set_state(GameState.State.LEVEL_COMPLETE)
				await _frames(2)
				GameState.set_state(GameState.State.PLAYING)
			"closing the window":
				get_tree().root.remove_child(Achievements)
				get_tree().root.add_child(Achievements)
		await _frames(2)
		_check("%s writes them" % how, on_disk.call() == before + 3, "%d on disk, %d before" % [on_disk.call(), before])
	GameState.set_state(GameState.State.MENU)

	# 5. Menu.
	get_tree().change_scene_to_file(GameState.MAIN_MENU)
	await _frames(20)
	var menu: Node = get_tree().current_scene
	var btn := menu.find_child("Achievements", true, false) as Button
	_check("the main menu counts them", btn != null and btn.text.contains("%d/%d" % [n, Achievements.DEFS.size()]), btn.text if btn else "no button")
	if btn:
		btn.pressed.emit()
		await _frames(3)
		var list := menu.find_child("AchievementList", true, false)
		_check("the button opens the list", list != null and list.is_visible_in_tree())

	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
