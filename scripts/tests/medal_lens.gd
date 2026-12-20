extends SceneTree

var game
var lens
var mats
var run
var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._test_state_runtime()._god_mode_unlock_actions_state()
	for skill in game.skills:
		game.skills[skill] = {"level": 99, "xp": SkillState.xp_for_level(99)}
	lens = game._production_runtime().lens
	mats = game.material_runtime
	run = game._action_runtime()
	_choice()
	_clock_and_saves()
	_offline()
	print("MEDAL_LENS failures=", failures)
	await game._app_lifecycle_runtime().shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func _choice() -> void:
	mats.set_amount("lens", 0)
	check(not lens.use("fight"), "No lens, no boost")
	mats.set_amount("lens", 6)
	check(not lens.use("unlisted") and mats.amount("lens") == 6, "No charge for an invalid skill")
	game.mastery.clear()
	SkillState.invalidate_stat_caches(game)
	for id: String in game.actions_by_skill:
		check(lens.use(id), "Every skill can use a lens " + id)
		check(not lens.use(id), "A double tap cannot spend two lenses " + id)
		check(lens.seconds_left(id) == 900, "Fifteen minutes of training " + id)
		check(is_equal_approx(MasteryState.reward_multiplier(game, id), 1.25), "Correct multiplier " + id)
	check(mats.amount("lens") == 1, "Five manual spends")
	lens.restore({})
	for action in AchievementState.mastery_actions_for_skill(game, "build"):
		var id := AchievementState._mastery_action_id_for_action(game, "build", action)
		game.mastery["build:" + id] = {"level": 20, "xp": MasteryState.xp_for_level(20)}
	check(not lens.use("build") and mats.amount("lens") == 1, "An entirely maxed skill cannot waste a lens")
	game.mastery.clear()
	SkillState.invalidate_stat_caches(game)


func _clock_and_saves() -> void:
	mats.set_amount("lens", 3)
	var bricks: Dictionary = game._action_data("build", "stack-bricks")
	var xp: int = run._effective_xp(bricks, "build", false)
	var base := MasteryState.reward_for_action(game, "build", "stack-bricks", bricks)
	check(lens.use("build"), "First activation")
	check(is_equal_approx(MasteryState.reward_for_action(game, "build", "stack-bricks", bricks), base * 1.25), "Medal XP scales once")
	check(run._effective_xp(bricks, "build", false) == xp, "Ordinary skill XP is unchanged")
	check(is_equal_approx(FishingState.mastery_reward(game, "fishing", "rocks"), 1.0), "No cross-skill bleed")
	check(lens.use("fishing"), "Second independent skill")
	check(is_equal_approx(FishingState.net_mastery_reward(game, "fishing", "rocks", false), 0.125), "Fishing partial nets scale once")
	check(is_equal_approx(run._offline_fishing_mastery_reward("fishing", "rocks", true), 0.125 * 0.30), "Offline partial nets preserve fractions")
	check(lens.seconds_left("build") == 900, "Reward queries consume no time")
	lens.advance("thieving", game._action_data("thieving", "steal-a-penny"), 60.0)
	lens.advance("build", {}, 60.0)
	for id in ["assemble-spyglass", "weave-selective-net", "repair-waterwheel"]:
		lens.advance("build", game._action_data("build", id), 60.0)
	game._production_runtime().advance_queue(60.0)
	check(lens.seconds_left("build") == 900, "Other skills, empty actions and passive production pause the boost")
	game.running_skill_id = "build"
	game.running_action_id = "stack-bricks"
	game.action_progress = 0.0
	run._process_action(0.375)
	check(is_equal_approx(lens.remaining.build, 899.625), "Live partial training uses real seconds")
	check(lens.remaining.fishing == 900.0, "Inactive skill keeps its full time")
	run.clear_running_action()
	run._process_action(0.5)
	check(is_equal_approx(lens.remaining.build, 899.625), "Stopped training holds the timer")
	var save = game._save_runtime()
	var payload: Dictionary = JSON.parse_string(JSON.stringify(save._save_payload(game._unix_now())))
	lens.restore({})
	save._load_game_core(payload)
	check(is_equal_approx(float(lens.remaining.get("build", 0)), 899.625) and lens.seconds_left("fishing") == 900, "Full JSON save restores both sub-second clocks")
	check(mats.amount("lens") == 1, "Reload never charges or refunds a lens")
	game.mastery["build:stack-bricks"] = {"xp": MasteryState.xp_for_level(20), "level": 20}
	lens.advance("build", bricks, 100)
	check(is_equal_approx(lens.remaining.build, 899.625), "Maxed activities cannot spend time")
	lens.restore({"fight": NAN, "fishing": -20, "build": 901, "fake": 300, "thieving": true, "woodcutting": "1"})
	check(lens.remaining.is_empty(), "Invalid clocks cannot generate boosts")
	game._production_runtime().restore({})
	check(lens.remaining.is_empty() and mats.amount("lens") == 1, "Old saves default to no boost and retain lenses")


func _offline() -> void:
	game.mastery.clear()
	SkillState.invalidate_stat_caches(game)
	var action: Dictionary = game._action_data("build", "stack-bricks")
	var duration: float = run._action_cycle_seconds("build", action)
	game.stamina.build = 100
	game.action_progress = 0.0
	lens.restore({"build": duration * 1.5, "fishing": 31.0})
	var normal: float = MasteryState.xp_reward(action) * 0.30
	var result: Dictionary = run._play_offline_active_action("build", "stack-bricks", action, 2.1 * duration, false)
	check(result.completions == 2 and is_equal_approx(result.mastery, normal * 2.25), "Only the first offline completion receives the boost")
	check(lens.seconds_left("build") == 0 and lens.seconds_left("fishing") == 31, "The active clock expires once while away")
	check(lens.use("build") and mats.amount("lens") == 0, "Expired boost requires one newly chosen lens")
	game.action_progress = 0.0
	mats.set_amount("glass", 0)
	run._play_offline_active_action("build", "shape-bottles", game._action_data("build", "shape-bottles"), 30.0, false)
	check(lens.seconds_left("build") == 900, "Waiting for an ingredient consumes no training time")
	lens.advance("build", action, 920.0)
	check(lens.seconds_left("build") == 0 and lens.multiplier("build") == 1.0, "No auto-renewal")
