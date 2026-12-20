extends SceneTree

const SaveRuntime := preload("res://scripts/save_state/save_runtime.gd")
const SaveStateNormalizers := preload("res://scripts/save_state/normalizers.gd")
const Mastery := preload("res://scripts/progression/mastery_state.gd")
const KEY := "fight:push-ups"
var failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func _wait_for_game() -> bool:
	for frame in 2000:
		await process_frame
		if current_scene != null and current_scene.startup_initialized and current_scene.save_restore_complete and not current_scene._boot_warmup_runtime().active:
			return true
	return false

func _run() -> void:
	var isolated := OS.get_environment("IDLE_ELITE_TEST_USER_DATA_DIR").replace("\\", "/").to_lower()
	if isolated.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(isolated + "/") or FileAccess.file_exists(SaveRuntime.SAVE_PATH):
		push_error("Use a fresh isolated test directory")
		quit(1)
		return
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "150")
	OS.set_environment("IDLE_ELITE_BACKGROUND_SAVES", "1")
	var entries := Mastery.restored_from_save({"original":{"xp":2.75}, "alias":{"xp":2.25}}, func(_key): return KEY, 20)
	_check(entries[KEY].xp == 2.75, "Alias merging preserves the larger fractional value")
	for sample in [0.03, 0.1, 12.9]:
		var single := Mastery.restored_from_save({KEY: {"xp": sample, "level": 0}}, func(_key): return KEY, 20)
		_check(is_equal_approx(float(single[KEY].xp), sample), "Mastery restore preserves fractional XP %s" % sample)
		var saved_back := Mastery.for_save(single, func(_key): return KEY, 20)
		_check(is_equal_approx(float(saved_back[KEY].xp), sample), "Mastery for_save preserves fractional XP %s" % sample)
	var alias_merged := SaveStateNormalizers._canonical_mastery_dictionary(
		{"fishing:anchor-the-tiny-boat-dock": {"xp": 0.03, "level": 0}, "fishing:anchor-tiny-boat-dock": {"xp": 0.1, "level": 0}},
		{"anchor-the-tiny-boat-dock": "anchor-tiny-boat-dock"}
	)
	_check(is_equal_approx(float(alias_merged["fishing:anchor-tiny-boat-dock"].xp), 0.1), "Normalizer alias merge preserves larger fractional mastery XP")
	if change_scene_to_file("res://scenes/main.tscn") != OK or not await _wait_for_game():
		push_error("Main scene did not start")
		quit(1)
		return
	var game = current_scene
	var save = game._save_runtime()
	game.mastery[KEY] = {"xp": 0.03, "level": 0}
	game.mastery["fight:kick-mud-off-boot"] = {"xp": 0.1, "level": 0}
	game.mastery["build:stack-bricks"] = {"xp": 12.9, "level": 0}
	game.skills.fight.xp = 7
	var exported_result: Dictionary = save.export_save_result()
	var exported: String = str(exported_result.get("text", ""))
	_check(not exported.is_empty() and str(exported_result.get("error", "")).is_empty() and exported == SaveRuntime.read_text(SaveRuntime.SAVE_PATH), "Export commits and uses current verified save")
	var disk := SaveRuntime.load_dictionary(SaveRuntime.SAVE_PATH)
	_check(disk.skills.fight.xp == 7 and is_equal_approx(float(disk.mastery.get(KEY, {}).get("xp", -1)), 0.03) and is_equal_approx(float(disk.mastery.get("fight:kick-mud-off-boot", {}).get("xp", -1)), 0.1) and is_equal_approx(float(disk.mastery.get("build:stack-bricks", {}).get("xp", -1)), 12.9), "Live progress and fractional mastery (0.03, 0.1, 12.9) captured between autosaves")
	_check(not SaveStateNormalizers.payload_regresses_game_progress(disk, disk.duplicate(true), game.skill_defs), "Preserved fractional mastery passes regression guard")
	var truncated := disk.duplicate(true)
	truncated.mastery[KEY]["xp"] = 0.0
	_check(SaveStateNormalizers.payload_regresses_game_progress(disk, truncated, game.skill_defs), "Truncated fractional mastery triggers regression guard")
	save.save_writes_blocked = true
	_check(not save.import_save_text(exported).is_empty(), "Stale tab cannot restore")
	var blocked_export: Dictionary = save.export_save_result()
	_check(str(blocked_export.get("text", "")) == exported, "Protected profile exports last verified copy without writing")
	save.save_writes_blocked = false
	_check(not save.import_save_text("{invalid").is_empty(), "Invalid import is refused")
	_check(SaveRuntime.read_text(SaveRuntime.SAVE_PATH) == exported, "Rejection preserves original bytes")
	# Test delayed background worker + follow-up coalescing + persistent worker reuse (#3, #15).
	save.background_save_test_delay_msec = 60
	game.skills.fight.xp = 15
	save._mark_save_dirty("timer test")
	save._autosave_if_needed()
	_check(save._background_save_in_flight, "Periodic save starts a worker write")
	save.flush_background_save()
	_check(SaveRuntime.load_dictionary(SaveRuntime.SAVE_PATH).skills.fight.xp == 15, "Periodic save persists XP")
	game.skills.fight.xp = 17
	save.save_game_in_background()
	game.skills.fight.xp = 25
	save.save_game_in_background()
	_check(save._background_save_follow_up and save.save_dirty, "Delayed worker keeps follow-up and dirty flag visible")
	_check(game._app_lifecycle_runtime()._persist_for_lifecycle(true) == 1, "Lifecycle flush succeeds on delayed worker")
	_check(SaveRuntime.load_dictionary(SaveRuntime.SAVE_PATH).skills.fight.xp == 25, "Follow-up reaches disk after delayed worker flush")
	save.background_save_test_delay_msec = 0
	game.skills.fight.xp = 29
	save.save_game_in_background()
	save.flush_background_save()
	_check(save._background_save_worker_starts == 1, "Persistent background save worker thread is reused across saves")
	# Test boot candidate reuse (#14) and recovery candidate export (#8).
	var boot_check: Dictionary = save._boot_save_dictionary()
	var existing_local_count := 0
	for path in save._local_save_paths():
		if FileAccess.file_exists(path): existing_local_count += 1
	_check(SaveRuntime._boot_candidate_read_count == existing_local_count, "Boot reads each existing candidate file once during selection")
	_check(not (boot_check.get("data", {}) as Dictionary).is_empty(), "Boot selects valid save from single-pass candidates")
	# Test restoring older backup (XP 7 over XP 29) blocks outgoing _exit_tree writes (#1).
	var result: String = save.import_save_text(exported)
	_check(result.is_empty(), "Valid older backup is installed")
	if result.is_empty() and await _wait_for_game():
		_check(current_scene.skills.fight.xp == 7, "Outgoing scene cannot overwrite imported older XP")
		_check(is_equal_approx(float(current_scene.mastery.get(KEY, {}).get("xp", -1)), 0.03), "0.03 mastery fraction survives scene reload")
		_check(is_equal_approx(float(current_scene.mastery.get("fight:kick-mud-off-boot", {}).get("xp", -1)), 0.1), "0.1 mastery fraction survives scene reload")
		_check(is_equal_approx(float(current_scene.mastery.get("build:stack-bricks", {}).get("xp", -1)), 12.9), "12.9 mastery fraction survives scene reload")
		_check(SaveRuntime.load_dictionary(SaveRuntime.SAVE_PATH).skills.fight.xp == 7, "Reloaded older save remains on disk")
		_check_early_suspension_save(current_scene)
	else:
		failures.append("Imported profile failed to load")
	if current_scene != null:
		await current_scene._app_lifecycle_runtime().shutdown()
		current_scene.queue_free()
		await process_frame
	print("BACKUP_ROUND_TRIP failures=", failures)
	quit(0 if failures.is_empty() else 1)


func _check_early_suspension_save(game) -> void:
	# A kill before deferred startup rewards must leave exactly the unplayed
	# seconds on disk, even when a background save is the last write to finish.
	var runtime = game._save_runtime()
	var now: int = game._unix_now()
	runtime.pending_post_load_saved_at = now - 1200
	runtime.pending_post_load_until_unix = now - 605
	runtime.suspend_saved_at_unix = now - 600
	for background in [false, true]:
		game.skills.fight.xp += 1
		if background:
			_check(runtime.save_game_in_background(), "Save the pending return on a worker")
			runtime.flush_background_save()
		else:
			_check(runtime.save_game(), "Save the pending return synchronously")
		var disk := SaveRuntime.load_dictionary(SaveRuntime.SAVE_PATH)
		_check(disk.skills.fight.xp == game.skills.fight.xp, "Persist the five seconds of live play")
		_check(runtime._trusted_offline_seconds(disk.saved_at, now) == 1195, "Do not replay the five seconds on restart")
	runtime.pending_post_load_saved_at = -1
	runtime.pending_post_load_until_unix = -1
	runtime.suspend_saved_at_unix = -1
