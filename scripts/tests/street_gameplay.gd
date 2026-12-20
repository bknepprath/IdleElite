extends SceneTree

const Street = preload("res://scripts/thieving/street.gd")
const Skills = preload("res://scripts/progression/skill_state.gd")
const Mastery = preload("res://scripts/progression/mastery_state.gd")
const Achievement = preload("res://scripts/achievements/state.gd")
const Saves = preload("res://scripts/save_state/normalizers.gd")
const KEY := "thieving:" + Street.ACTION

var failures: Array[String] = []
var game
var run
var unlocks
var street: Street
var action: Dictionary
var events := 0


func _init() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error(message)


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game.auto_unlock_lockpads_enabled = false
	game.thieving_state.street_changed.connect(func(_event): events += 1)
	run = game._action_runtime()
	unlocks = game._activity_unlock_runtime()
	street = game.thieving_state.street
	action = game._action_data("thieving", Street.ACTION)
	check(not action.is_empty() and action.unlock == 10 and street.rules.work.shop == 5, "Street rules reach the real scene")
	if not action.is_empty():
		_check_old_save()
		_check_round()
		_check_offline()
		_check_jail()
		_check_level_25()
	print("STREET_GAMEPLAY failures=", failures)
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func _skill(level: int) -> void:
	game.skills.thieving = {"xp": Skills.xp_for_level(level), "level": level}
	game.stamina.thieving = Skills.max_stamina(game, "thieving")
	Skills.invalidate_stat_caches(game)


func _save() -> Dictionary:
	return JSON.parse_string(JSON.stringify(game._save_runtime()._save_payload(game._unix_now())))


func _check_old_save() -> void:
	_skill(9)
	check(not unlocks._can_unlock_action("thieving", action), "No access below 10")
	_skill(10)
	check(unlocks._can_unlock_action("thieving", action) and not unlocks._is_action_unlocked("thieving", action), "A new player claims the ordinary level 10 lock")
	var early := _save()
	early.erase("thieving_street")
	game._save_runtime()._load_game_core(early)
	check(not unlocks._is_action_unlocked("thieving", action), "Old players who have not passed Street still claim it")
	_skill(50)
	game.skills.woodcutting = {"xp": Skills.xp_for_level(10), "level": 10}
	unlocks._mark_action_manually_unlocked("thieving", "loot-beehive")
	game.running_skill_id = "thieving"
	game.running_action_id = "loot-beehive"
	var old := _save()
	old.erase("thieving_street")
	street.restore({"clears":7})
	game._save_runtime()._load_game_core(old)
	check(street.clears == 0 and street.target == "sign", "Missing Street data initializes just the new activity")
	check(game.running_action_id == "loot-beehive" and game.skills.thieving.level == 50, "Loading an old player preserves their action and level")
	check(unlocks._is_action_unlocked("thieving", action), "No new lock behind existing progress with automatic unlock off")
	check(not Saves.payload_regresses_game_progress(old, _save(), game.skill_defs), "Migrated profile can save")
	run.clear_running_action()


func _check_round() -> void:
	game.current_screen = "skill"
	game.selected_skill_id = "thieving"
	var state = game.thieving_state
	game.queue_selection_mode = true
	check(not state.tap_street_prop("sign") and game.running_action_id.is_empty(), "Queue editing does not pull or start a prop")
	game.queue_selection_mode = false
	game.running_skill_id = "thieving"
	game.running_action_id = Street.ACTION
	game.mastery.clear()
	Skills.invalidate_stat_caches(game)
	game.material_runtime.set_amount("berries", 10)
	game.material_runtime.set_amount("scrapwood", 0)
	var lens = game._production_runtime().lens
	game.material_runtime.set_amount("lens", 1)
	check(lens.use("thieving"), "Lens works in Street")
	var before := _save()
	run.guaranteed_success_action_completions = 0
	check(state.tap_street_prop("lamp") and street.target == "lamp", "Selected object starts work")
	for i in 2:
		game.action_progress = 0.999
		run._process_action(0.05, false)
	check(street.loose("lamp"), "Two actual live cycles loosen the lamp")
	check(is_equal_approx(float(game.mastery.get(KEY, {}).get("xp", 0)), 2.5), "Two base mastery points become 2.5 with a lens")
	var partial := _save()
	check(not Saves.payload_regresses_game_progress(before, partial, game.skill_defs), "Saving work is allowed")
	street.reset()
	game._save_runtime()._load_game_core(partial)
	check(street.loose("lamp") and state.street_running() and street.target == "lamp", "JSON roundtrip retains the selected loose object and activity")
	var xp: int = game.skills.thieving.xp
	var mastery: Dictionary = game.mastery.duplicate(true)
	var berries: float = game.material_runtime.amount("berries")
	check(state.tap_street_prop("lamp") and street.taken.has("door"), "Choosing lamp before door grants the linked pull")
	check(not state.tap_street_prop("lamp") and game.material_runtime.amount("berries") == berries + 1, "Immediate pull cannot pay twice")
	check(game.skills.thieving.xp == xp and game.mastery == mastery, "A manual pull never creates an extra cycle")
	var taken := _save()
	check(not Saves.payload_regresses_game_progress(partial, taken, game.skill_defs), "Taking the object may erase its work")
	var stale := taken.duplicate(true)
	stale.thieving_street = partial.thieving_street
	check(Saves.payload_regresses_game_progress(taken, stale, game.skill_defs), "An older copy of the round is rejected")
	var ui = game._material_collection_surface()
	ui.berry_mode_enabled = true
	var old_target := street.target
	check(state.tap_street_prop("bush") and street.target == old_target, "Berry mode never steals an item")
	ui.berry_mode_enabled = false
	check(game.material_runtime.berry_prep_matches("thieving", Street.ACTION, Callable(game, "_action_data"), Callable(game, "_action_key")), "Berry selection reached the real wallet")
	street.choose("bush")
	var balance: float = game.material_runtime.amount("berries")
	for i in 2:
		run._grant_offline_action_completion("thieving", Street.ACTION, action)
	check(street.loose("bush") and state.tap_street_prop("bush"), "Boosted object can be pulled by hand")
	check(game.material_runtime.amount("berries") == balance, "Two berries spent and two returned")
	game.material_runtime.berry_prep.clear()
	lens.restore({})


func _check_offline() -> void:
	street.reset()
	game.mastery.clear()
	game.mastery[KEY] = {"level": 8, "xp": Mastery.xp_for_level(8)}
	Skills.invalidate_stat_caches(game)
	var counts := Achievement.tier_medal_counts(game, "thieving", 1)
	check(counts.rank == 1 and counts.step == 8, "Street alone can cover a lap without increasing its price")
	check(run._action_opportunity_pattern_windows("thieving", Street.ACTION).is_empty(), "No invisible timing rail on the Street scene")
	var count := events
	var wood: float = game.material_runtime.amount("scrapwood")
	var berries: float = game.material_runtime.amount("berries")
	var summary: Dictionary = run._apply_offline_active_action(3600.0)
	check(summary.get("handled", false) and int(summary.get("xp", 0)) > 0 and float(summary.get("mastery", 0)) > 0, "Offline skill and medal XP")
	check(street.clears > 0 and summary.get("streets", 0) == street.clears, "One hour away reports actual clears")
	check(game.material_runtime.amount("scrapwood") == wood + 4 * street.clears, "Pay four scrapwood exactly once per clear")
	check(game.material_runtime.amount("berries") >= berries + 3 * street.clears, "Idle route includes at least one linked pull per street")
	check(events == count, "No bursts of missed animation on return")
	print("Street one hour ", summary.get("successes"), " successes, ", street.clears, " clears")
	var after := _save()
	street.reset()
	game._save_runtime()._load_game_core(after)
	check(street.clears == int(summary.get("streets", 0)) and game.thieving_state.street_running(), "Offline progress survives reload")
	run.clear_running_action()


func _check_jail() -> void:
	_skill(12)
	game.mastery.clear()
	Skills.invalidate_stat_caches(game)
	var id := "loot-beehive"
	var honey: Dictionary = game._action_data("thieving", id)
	var wait: int = game._thieving_surface()._thieving_action_jail_seconds(honey)
	check(wait == 8, "Beehive costs at most four base cycles")
	game.running_skill_id = "thieving"
	game.running_action_id = id
	game.action_progress = 0.0
	var cycle: float = run._action_cycle_seconds("thieving", honey)
	var lens = game._production_runtime().lens
	lens.restore({"thieving":30.0})
	run.guaranteed_success_action_completions = run.GUARANTEED_SUCCESS_ACTION_COMPLETIONS
	# Choose a failing first attempt through the real success roll.
	var chance: float = run._success_chance("thieving", honey)
	for n in 1000:
		seed(n)
		if randf() * 100.0 > chance:
			seed(n)
			break
	var result: Dictionary = run._apply_offline_active_action(cycle + 3.25)
	check(result.get("successes") == 0 and result.get("completions") == 1, "Offline miss consumes jail time")
	check(game.running_action_id == "" and game.thieving_state.action_jails.has(id), "Partial jail retained on return")
	if game.thieving_state.action_jails.has(id):
		var jail: Dictionary = game.thieving_state.action_jails[id]
		check(jail.resume_when_free and abs(int(jail.cooldown_until_unix) - game._unix_now() - 5) <= 1, "Remaining wait resumes the correct activity")
		check(is_equal_approx(float(lens.remaining.thieving), 30.0 - cycle), "Waiting never burns a lens")
		var free_at := int(jail.cooldown_until_unix)
		var delay: float = game._thieving_surface()._resume_jailed_action_freed_while_away(free_at - 5, free_at + 3)
		check(is_equal_approx(delay, 5.0) and game.running_action_id == id, "Existing offline resume runs when jail expires")
	lens.restore({})
	run.clear_running_action()


func _check_level_25() -> void:
	_skill(25)
	game.mastery.clear()
	for a: Dictionary in Achievement.mastery_actions_for_skill(game, "thieving"):
		var tier := Achievement.action_tier(game, a)
		if tier > 2: continue
		var level := 3 if tier == 1 else 2
		game.mastery[game._action_key("thieving", a.id)] = {"xp": Mastery.xp_for_level(level), "level": level}
	game.thieving_state.trophies["complimentary_spoon"] = {"stolen":true, "cooldown_until_unix":0}
	Skills.invalidate_stat_caches(game)
	var previous := 100.0
	for id in ["borrow-cookie-permanently", "sneak-past-tip-jar", "pocket-couch-coins", "chameleon-camouflage", "steal-a-penny", "jazz-hands-diversion", "pick-friendly-lock", Street.ACTION]:
		var chance: float = run._success_chance("thieving", game._action_data("thieving", id))
		if id in ["borrow-cookie-permanently", "sneak-past-tip-jar", "pocket-couch-coins"]:
			check(chance == 100.0, "First activities can reach 100% early")
		else:
			check(chance < previous and chance >= 80.0, "Tier 1 retains room to progress at 25 for " + id)
		previous = chance
		print("Level 25 ", id, " ", chance)
