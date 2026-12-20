extends SceneTree

# Exercise the same action, save and queue runtimes as the main scene. No player
# save or external service is needed, and the time intervals are simulated.
const Skills = preload("res://scripts/progression/skill_state.gd")
const MELT := "action:build:melt-sand"
const PUSH := "action:fight:push-ups"
var game
var failures: Array[String] = []


func _init() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	call_deferred("_run")


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures.append(reason)
		push_error(reason)


func fresh() -> void:
	if is_instance_valid(game): game.free()
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	for id in game.skills:
		game.skills[id].xp = Skills.xp_for_level(55)
		game.skills[id].level = 55
		game.stamina[id] = 50.0
		game.stamina_bank[id] = 0.0
	game._test_state_runtime()._god_mode_unlock_actions_state()
	game.offline_progress_enabled = true
	game.save_restore_complete = true
	game.startup_initialized = true
	game._save_runtime().pending_post_load_saved_at = -1
	game._ad_bonus_runtime().seconds_remaining = 0.0
	Skills.invalidate_stat_caches(game)
	seed(456789)


func check_queue(built: bool, sand: int, next: bool) -> void:
	fresh()
	var mats = game.material_runtime
	var queue = game._activity_queue_runtime()
	var production = game._production_runtime()
	var kiln: Dictionary = game._action_data("build", "melt-sand")
	if built: game.built_modules["build:melt-sand"] = true
	for pair in [["scrapwood", 12], ["softwood", 6], ["glass", 0], ["sand", sand]]:
		mats.set_amount(pair[0], pair[1])
	var building_xp: int = game.skills.build.xp
	check(queue.add_activity_to_queue(MELT), "An unbuilt kiln may keep its queue position")
	if next: check(queue.add_activity_to_queue(PUSH), "Add the next activity")
	if built and sand > 0:
		check(production.cycle_available(kiln) and mats.amount("sand") == sand, "Checking a kiln does not spend Sand")
		check(production.cycle_ready(kiln) and production.cycle_available(kiln), "A prepaid last batch is runnable")
	check(queue._start_activity_queue_from_key(MELT), "Queue has runnable work")
	for frame in 1800:
		game._action_runtime()._process_action(1.0 / 30.0)
		queue._process_activity_queue_runtime()
	if next:
		check(queue.activity_queue_running and game.running_action_id == "push-ups", "Run the next activity when a queue entry cannot continue")
	else:
		check(not queue.activity_queue_running and game.running_action_id.is_empty(), "End a fully blocked queue")
	check(MELT in queue.get_activity_queue(), "Skipping a blocked entry must not delete it")
	check(mats.amount("glass") == (sand / 2.0 if built else 0.0), "Each funded batch yields one Glass")
	check(mats.amount("scrapwood") == 12 and mats.amount("softwood") == 6, "Rotation cannot buy construction")
	if not built:
		check(not game.built_modules.get("build:melt-sand", false) and game.skills.build.xp == building_xp, "No automatic build or XP")
		game._action_runtime()._start_action("build", "melt-sand", false, false)
		check(game.built_modules.get("build:melt-sand", false) and mats.amount("softwood") == 0, "Explicit construction still works")


func birch_yield(totem_level: int) -> float:
	fresh()
	game._hub_runtime().ensure_module_state("woodcutting_totem").level = totem_level
	var grove = game._grove_runtime()
	var mats = game.material_runtime
	mats.set_amount("softwood", 0)
	grove.rng.seed = 112391
	var state: Dictionary = grove.state("grove-birch")
	state.trees[0].bountiful = false
	state.trees[0].rare = false
	for i in 50:
		state.target = 0
		state.trees[0].phase = "falling"
		game.stamina.woodcutting = 60
		check(grove.harvest("grove-birch"), "Harvest a Birch tree")
	return mats.amount("softwood")


func start_orchard() -> void:
	fresh()
	game._activity_unlock_runtime()._mark_action_manually_unlocked("woodcutting", "prune-orchard-row")
	game.running_skill_id = "woodcutting"
	game.running_action_id = "prune-orchard-row"
	game.action_progress = 0.0
	game.stamina.woodcutting = 0.0
	for item in ["berries", "honey", "bottled-honey", "scrapwood"]:
		game.material_runtime.set_amount(item, 0)


func absence(boost: float, wood: float, split_at := 0) -> Dictionary:
	start_orchard()
	var save = game._save_runtime()
	var passive = game._passive_modules_runtime()
	var now: int = game._unix_now()
	var start := now - 3600
	game._ad_bonus_runtime().seconds_remaining = boost
	Skills.invalidate_stat_caches(game)
	if wood > 0:
		game.material_runtime.set_amount("scrapwood", wood)
		check(passive.start_firepit(start), "Light the Firepit")
	var xp: int = game.skills.woodcutting.xp
	if split_at > 0: save._apply_offline_progress(start, start + split_at)
	var elapsed: int = save._apply_offline_progress(start + split_at, now)
	var production = game._production_runtime()
	check(is_equal_approx(production.offline_advanced, float(elapsed)) and not production.offline_tracking, "Automation advances once per absence")
	check(absf(game._ad_bonus_runtime().seconds_remaining - maxf(0, boost - 3600)) < 0.001, "Charge actual elapsed bonus time")
	return {
		"berries": game.material_runtime.amount("berries"),
		"xp": game.skills.woodcutting.xp - xp,
		"active": passive.firepit_active(now),
		"heat": passive.firepit_stamina_regen_bonus("woodcutting", now),
		"fuel": game.material_runtime.amount("scrapwood"),
	}


func check_clocks() -> void:
	var cold := absence(0, 0)
	var short_fire := absence(0, 2)
	var long_fire := absence(0, 180)
	check(not short_fire.active and is_zero_approx(short_fire.heat) and short_fire.fuel == 0, "A minute of fuel leaves no heat an hour later")
	check(long_fire.active and is_equal_approx(long_fire.heat, 0.60) and absf(long_fire.fuel - 60.0) < 0.11, "Full-hour fire consumes the right fuel and remains lit")
	check(long_fire.berries > short_fire.berries and short_fire.berries >= cold.berries - 1, "Only actual heat accelerates pruning")
	var full := absence(3600, 0)
	var partial := absence(60, 0)
	check(full.berries > partial.berries and full.xp > partial.xp, "One minute of boost cannot last all hour")
	for threshold in [0, 7200, 14400]:
		var whole: Dictionary = partial if threshold == 0 else absence(threshold + 60, 0)
		var split := absence(threshold + 60, 0, 60)
		check(absf(whole.berries - split.berries) <= 1 and absf(whole.xp - split.xp) <= 3, "Match a return at the bonus threshold " + str(threshold))


func check_firepit_end() -> void:
	# The last fuel burns at 60s, exactly as the second heat tier is earned.
	# Direct updates, a single absence and a return during cooling must agree.
	for updates in [[60, 80, 100], [80, 100], [100]]:
		fresh()
		var passive = game._passive_modules_runtime()
		var start: int = game._unix_now() - 100
		game.material_runtime.set_amount("scrapwood", 2.0)
		check(passive.start_firepit(start), "Light two pieces of fuel")
		var xp: int = game.skills.woodcutting.xp
		var previous := start
		for seconds in updates:
			var end: int = start + seconds
			if updates.size() == 3:
				passive.apply_firepit_fuel(end)
			else:
				game._save_runtime()._apply_offline_progress(previous, end)
			previous = end
			check(not passive.firepit_active(end), "No flame after the last fuel is spent")
			check(game.material_runtime.amount("scrapwood") == 0, "Pay for both pieces of fuel")
			check(game.skills.woodcutting.xp - xp == 4, "Award the burn XP once")
			var heat: float = passive.firepit_stamina_regen_bonus("woodcutting", end)
			check(absf(heat - (100 - seconds) * 0.002) < 0.00001, "Warmth fades from the instant fuel runs out at " + str(seconds))


func check_saved_warmth() -> void:
	fresh()
	var passive = game._passive_modules_runtime()
	var rules: Dictionary = game._action_data("woodcutting", "firepit").get("passive", {})
	check(rules.get("buff_targets") == "woodcutting", "Firepit data identifies the affected skill")
	check(rules.get("rate_per_minute") == 60 * passive.FIREPIT_SCRAPWOOD_PER_SECOND, "Catalog and game agree on the fuel cost")
	check(rules.get("cooldown_seconds_per_percent") == passive.FIREPIT_REGEN_DECAY_SECONDS_PER_PERCENT, "Catalog and game agree on cooling")
	var save = game._save_runtime()
	var now: int = game._unix_now()
	var start := now - 45
	var state: Dictionary = passive.ensure_firepit_state(start)
	passive.set_firepit_cooling_from_bonus(state, start, 0.60)
	var payload: Dictionary = save._save_payload(start)
	game.passive_modules.clear()
	save.pending_post_load_saved_at = start
	passive.restore_from_save(payload)
	# Drawing the card before the simulation must not shorten the saved interval.
	passive.firepit_stamina_regen_bonus("woodcutting", now)
	check(game.passive_modules[passive.WOODCUTTING_FIREPIT_MODULE_ID].cooling_started_unix == start, "Keep the saved warmth clock during boot")
	save.pending_post_load_saved_at = -1
	save._apply_offline_progress(start, now)
	check(is_equal_approx(passive.firepit_stamina_regen_bonus("woodcutting", now), 0.51), "Restored maximum warmth loses nine percentage points in 45 seconds")
	check(is_zero_approx(passive.firepit_stamina_regen_bonus("woodcutting", start + 300)), "Even maximum warmth is gone five minutes after shutdown")


func check_suspended_launch() -> void:
	start_orchard()
	var save = game._save_runtime()
	var lifecycle = game._app_lifecycle_runtime()
	var bonus = game._ad_bonus_runtime()
	bonus.seconds_remaining = 18000.0
	var now: int = game._unix_now()
	save.pending_post_load_saved_at = now - 1200
	check(save._unsettled_since(now) == now - 1200, "A pre-play save must retain the launch absence")
	# Simulate five seconds of play before suspending and a forced close before
	# deferred rewards. Relaunch must deduct only 1,195 unplayed seconds.
	save.pending_post_load_until_unix = now - 605
	save.suspend_saved_at_unix = now - 600
	check(save._unsettled_since(now) == now - 1195, "Saving while suspended must not replay live seconds on relaunch")
	check(int(save._save_payload(now).saved_at) == now - 1195, "Cloud saves and account switches must retain the same unplayed time")
	save.pending_post_load_until_unix = now - 600
	save.suspend_saved_at_unix = -1
	lifecycle._save_for_app_suspend()
	lifecycle.suspended_at_unix = now - 600
	save.suspend_saved_at_unix = now - 600
	lifecycle._resume_from_app_suspend()
	save._apply_post_load_simulation()
	check(absf(bonus.seconds_remaining - 16800) < 2, "Suspension overlaps the pending launch interval")
	var earned: int = game.skills.woodcutting.xp
	save._apply_post_load_simulation()
	check(earned == int(game.skills.woodcutting.xp) and save.pending_post_load_saved_at < 0, "A repeated boot callback cannot pay twice")


func check_launch_input() -> void:
	var expected := []
	for mode in ["no input", "switch", "stop", "early tap", "queue", "first tick", "toggle"]:
		start_orchard()
		var save = game._save_runtime()
		var actions = game._action_runtime()
		var now: int = game._unix_now()
		save.pending_post_load_saved_at = now - 1200
		save.pending_post_load_until_unix = now
		save.boot_post_load_simulation_scheduled = mode != "early tap"
		var initial: int = game.skills.woodcutting.xp
		match mode:
			"switch", "early tap":
				check(actions._start_action("fight", "push-ups", false, false), "Start a different activity on launch")
			"stop":
				check(actions._stop_running_action("woodcutting", "prune-orchard-row"), "Stop on launch")
			"queue":
				var queue = game._activity_queue_runtime()
				check(queue.add_activity_to_queue(MELT), "Queue the unbuilt kiln")
				check(not queue._start_activity_queue_from_key(MELT), "A blocked queue cannot run")
			"first tick":
				actions._process_action(0.01)
				check(save.pending_post_load_saved_at < 0, "Settle before the first live tick")
			"toggle":
				game._settings_surface()._toggle_offline_progress_enabled()
		save._apply_post_load_simulation()
		var earned := [game.skills.woodcutting.xp, game.material_runtime.amount("berries"), game.skills.fight.xp]
		if mode == "no input":
			expected = earned
			check(earned[0] > initial and earned[1] > 0, "Orchard produced XP and berries")
		else:
			check(earned == expected, "Keep the saved activity's rewards on " + mode)


func _run() -> void:
	check_queue(false, 2, true)
	check_queue(true, 0, true)
	check_queue(true, 2, true)
	check_queue(true, 8, true)
	check_queue(true, 2, false)
	var normal := birch_yield(0)
	check(normal > 0 and is_equal_approx(birch_yield(4), normal * 1.4), "The level-four Totem increases grove wood once")
	check_clocks()
	check_firepit_end()
	check_saved_warmth()
	check_suspended_launch()
	check_launch_input()
	game.free()
	print("ACTIVITY_TIMING failures=", failures)
	quit(0 if failures.is_empty() else 1)
