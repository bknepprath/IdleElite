extends SceneTree

const SaveRuntime := preload("res://scripts/save_state/save_runtime.gd")
var failures: Array[String] = []
var game
var projects

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.activity_data_catalog.load_action_data(game)
	var saves = game._save_runtime()
	saves._init_state()
	projects = game._project_runtime()
	_check_balance()
	_check_rat()
	var payload: Dictionary = saves._save_payload(game._unix_now())
	for owner in game.skills:
		payload.skills[owner].xp = SkillState.xp_for_level(99)
	payload["manual_activity_unlocks"] = {"build:repair-small-shack": true}
	payload["activity_projects"] = {"version": 2, "work": {}, "target_multipliers": {"grit": 3, "clues": 3}}
	payload.mats["scrapwood"] = 321
	payload.mats["lantern"] = 1
	payload["production"]["wheel_clearance"] = 4
	var legacy: Dictionary = payload.activity_projects.work
	legacy["retired-project"] = {"old-step": 54}
	legacy["halloween-2026-doorstep"] = {"webs": 7}
	var partial: Dictionary = game._action_data("thieving", "crack-snack-safe")
	var partial_id := str(partial.unlock_project.id)
	var missing: Dictionary = game._action_data("build", "repair-small-shack")
	var wheel: Dictionary = game._action_data("build", "repair-waterwheel")
	for id in projects.definitions:
		if id == missing.unlock_project.id or id == wheel.unlock_project.id: continue
		var row := {}
		for step in projects.definitions[id].project.steps:
			row[str(step.id)] = int(step.target) if id != partial_id else floori(step.target * 0.5)
		row["obsolete-counter"] = 97
		legacy[id] = row
	# Exercise the real save envelope and its backup guard without touching any profile.
	var folder := OS.get_environment("IDLE_ELITE_TEST_USER_DATA_DIR")
	if folder.is_empty():
		check(false, "An isolated test directory is required")
	else:
		DirAccess.make_dir_recursive_absolute(folder)
		var path := folder.path_join("barrier-round-trip.json")
		check(SaveRuntime.write_payload_atomically(payload, path, path + ".tmp", path + ".bak"), "Write legacy payload")
		saves._load_game_core(SaveRuntime.load_dictionary_result(path).data)
		check(projects.complete(missing), "Previously unlocked activity with a missing row stays accessible")
		check(game._activity_unlock_runtime()._is_action_unlocked("build", missing), "Manual unlock survives")
		check(is_equal_approx(projects.fraction(wheel), 0.5), "Waterwheel half credit")
		var before: float = projects.fraction(partial)
		check(before > 0.4 and before <= 0.5, "Preserve partial Thieving credit")
		for id in projects.definitions:
			if id != partial_id and id != wheel.unlock_project.id and id != missing.unlock_project.id:
				check(projects.complete(projects.definitions[id].action), "Completed barrier " + str(id))
		projects.toggle_barrier(partial_id)
		projects.advance_barrier(projects.hit_seconds(99) * 1.01)
		var after: float = projects.fraction(partial)
		check(after > before, "New work advances legacy fraction")
		var updated: Dictionary = saves._save_payload(game._unix_now())
		check(not saves._save_payload_regresses_progress(payload, updated), "Migration passes save guard")
		check(not projects.regresses(payload.activity_projects, updated.activity_projects), "Legacy counters survive")
		check(updated.activity_projects.work["halloween-2026-doorstep"].webs >= 7, "Keep inactive event credit")
		check(updated.activity_projects.work["retired-project"]["old-step"] == 54, "Keep retired rows")
		check(updated.mats.get("scrapwood") == 321 and updated.mats.get("lantern") == 1, "Keep production inventory")
		check(SaveRuntime.write_payload_atomically(updated, path, path + ".tmp", path + ".bak"), "Resave barrier progress")
		saves._load_game_core(SaveRuntime.load_dictionary_result(path).data)
		check(projects.active_id.is_empty() and is_equal_approx(projects.fraction(partial), after), "Pause and preserve on reload")
		check(projects.complete(missing), "Grandfathered grant persists")
		check(saves._save_payload_regresses_progress(updated, payload), "Cannot replace new work with earlier progress")
		projects.restore({"activity_projects":{"version":2,"work":{}}})
		check(not projects.complete(partial), "High level alone does not grant a missing v2 barrier")
		var sparse := payload.duplicate(true)
		sparse.activity_projects.work = {}
		sparse.manual_activity_unlocks["build:repair-small-shack"] = false
		saves._load_game_core(sparse)
		check(not projects.complete(missing), "An unset flag is not proof of prior access")
		sparse.manual_activity_unlocks["build:repair-small-shack"] = true
		sparse.skills.build.xp = 0
		saves._load_game_core(sparse)
		check(not projects.complete(missing), "Out-of-level manual flag does not clear a barrier")
		sparse.skills.build.xp = SkillState.xp_for_level(99)
		sparse.manual_activity_unlocks = {}
		sparse.mastery["build:repair-small-shack"] = {"xp": 7, "level": 1}
		saves._load_game_core(sparse)
		check(projects.complete(missing), "Existing mastery protects past access")
	print("BARRIER_COMPAT failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _check_balance() -> void:
	check(projects.definitions.size() >= 34, "Expected the full set of barriers")
	for id in projects.definitions:
		var action: Dictionary = projects.definitions[id].action
		var level := int(action.unlock)
		var last := 2147483647
		for skill_level in range(1, 101):
			var seconds: int = projects.seconds_left(action, skill_level)
			check(seconds > 0 and seconds <= last, "Training never slows " + str(id))
			last = seconds
		var intended: int = projects.seconds_left(action, level)
		check(intended <= int(projects.rules.training_hint_seconds), "Long wait at intended level for " + str(id))
		print("BALANCE ", id, " ", level, " ", projects.seconds_left(action, maxi(1,level-5)), " ", intended, " ", projects.seconds_left(action, level+5))

func _check_rat() -> void:
	var rat: Dictionary = game._action_data("fishing","fight-rat-king")
	var old := rat.duplicate(true)
	old.seconds = 12
	var actions = game._action_runtime()
	actions.invalidate_stat_cache()
	var prior: float = actions._action_cycle_seconds("fishing", old)
	actions.invalidate_stat_cache()
	var current: float = actions._action_cycle_seconds("fishing", rat)
	var xp := MasteryState.reward_for_action(game, "fishing", "fight-rat-king", rat)
	check(xp == 1.0 and absf(prior/current - 1.10) <= 0.015, "Rat King mastery rate")
	print("RAT ", prior, " -> ", current, " max mastery ", MasteryState.xp_for_level(game.MASTERY_MAX_LEVEL), " XP per completion ", xp)
