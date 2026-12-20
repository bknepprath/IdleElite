extends SceneTree

const AppLifecycleRuntime = preload("res://scripts/app/lifecycle_runtime.gd")
const SaveRuntime = preload("res://scripts/save_state/save_runtime.gd")
const FishingState = preload("res://scripts/fishing/state.gd")
const SkillState = preload("res://scripts/progression/skill_state.gd")
const SkillAdjacentPages = preload("res://scripts/ui/skill_adjacent_pages.gd")
const MobileScrollContainer = preload("res://scripts/ui/mobile_scroll_container.gd")

class FakeLifecycleHost extends RefCounted:
	var save_restore_complete := true
	var save_writes_blocked := false
	var save_dirty := false
	var save_revision := 1
	var suspend_saved_at_unix := -1
	var running_skill_id := "fight"
	var running_action_id := "push-ups"
	var action_progress := 0.1
	var last_passive_process_unix := 100
	var startup_initialized := true
	var shutdown_cleanup_started := false
	var audio_director = null
	var online_runtime = null
	var desktop_layout = null
	var save_calls := 0
	var now_unix := 1000
	var queued_follow_up := false

	func is_node_ready() -> bool:
		return true

	func _unix_now() -> int:
		return now_unix

	func _save_runtime():
		return self

	func flush_background_save() -> void:
		if queued_follow_up:
			queued_follow_up = false
			save_dirty = true

	func save_game_now(_refresh_recent_backup := false) -> bool:
		save_calls += 1
		save_revision += 1
		save_dirty = false
		return true


class FakeChristmasCalendar extends "res://scripts/seasonal/christmas.gd":
	var sim_today := 20261215
	var tz_offset := 0

	func today() -> int:
		return sim_today

	func date_for_unix(unix_time: int) -> int:
		var d := Time.get_date_dict_from_unix_time(unix_time + tz_offset)
		return int(d.year) * 10000 + int(d.month) * 100 + int(d.day)


var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	AudioServer.set_bus_mute(0, true)

	_test_finding_2_lifecycle_dedup()
	_test_finding_18_mobile_scroll_owner()

	var game = load("res://scenes/main.tscn").instantiate()
	var calendar := FakeChristmasCalendar.new()
	game.christmas = calendar
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()

	_test_findings_6_7_fishing_batches(game)
	_test_finding_13_fishing_preview_cache(game)
	_test_findings_9_16_offline_projects_and_cache(game)
	_test_finding_10_christmas_offline_calendar(game, calendar)
	_test_findings_11_12_17_adjacent_pages(game)

	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	print("REVIEW_18_REGRESSIONS failures=", JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)


func _test_finding_2_lifecycle_dedup() -> void:
	var host := FakeLifecycleHost.new()
	var lifecycle := AppLifecycleRuntime.new(host)
	# Focus loss saves once; same-frame repeat deduplicates.
	_check(lifecycle._persist_for_lifecycle(false) == 1 and host.save_calls == 1, "#2 initial focus-loss save runs")
	_check(lifecycle._persist_for_lifecycle(false) == 1 and host.save_calls == 1, "#2 identical rapid focus-loss deduplicates")
	# Gameplay advances after focus loss -> next focus loss or direct shutdown MUST save.
	host.action_progress = 0.65
	_check(lifecycle._persist_for_lifecycle(false) == 1 and host.save_calls == 2, "#2 live progress invalidates focus-loss dedup")
	# Direct shutdown right after focus loss must NEVER be suppressed by focus-loss debounce.
	_check(lifecycle._persist_for_lifecycle(true) == 1 and host.save_calls == 3, "#2 direct shutdown bypasses focus-loss debounce")
	# Entering a suspension episode invalidates prior focus-loss save even if within debounce window.
	lifecycle.current_suspension_token += 1
	lifecycle.suspended_at_unix = 2000
	_check(lifecycle._persist_for_lifecycle(false) == 1 and host.save_calls == 4, "#2 suspension episode saves even after recent focus-loss")
	# Duplicate hide/close notification in the SAME suspension episode deduplicates when clean.
	_check(lifecycle._persist_for_lifecycle(true) == 1 and host.save_calls == 4, "#2 same-suspension shutdown deduplicates when state unchanged")
	# Queued follow-up or revision advance during suspension forces another save.
	host.queued_follow_up = true
	_check(lifecycle._persist_for_lifecycle(true) == 1 and host.save_calls == 5, "#2 queued follow-up bypasses suspension dedup")
	host.save_revision += 1
	_check(lifecycle._persist_for_lifecycle(true) == 1 and host.save_calls == 6, "#2 background save revision advance invalidates dedup")


func _test_findings_6_7_fishing_batches(game) -> void:
	var fish = game.fishing_runtime
	fish.reset()
	fish.net_collected = true
	fish.boat_built = true
	fish.rod_collected = true
	# Fill net across two different locations + bait on one location (#6).
	var low_id := "shallows"
	var high_id := "river-bend"
	var low_val := FishingState.tool_food_value_for_catches("net", low_id, 1)
	var high_val := FishingState.tool_food_value_for_catches("net", high_id, 1)
	fish.set_equipped_tool("net")
	var first_food := low_val * 5.0
	var r1: Dictionary = fish.record_batch_success("net", 5, 10, FishingState.FISHING_NET_HAUL_THRESHOLD, 0.74, first_food)
	_check(int(r1.haul_count) == 0 and fish.net_stored_fish == 5 and is_equal_approx(fish.net_stored_food, first_food), "#6 net preserves partial earned food")
	# Switch tools to boat, fill partial boat batch, switch to line and back (#7).
	fish.set_equipped_tool("boat")
	_check(fish.net_stored_fish == 5 and is_equal_approx(fish.net_stored_food, first_food), "#7 switching net -> boat preserves partial net batch")
	var boat_food := FishingState.tool_food_value_for_catches("boat", high_id, 50)
	fish.record_batch_success("boat", 50, 20, FishingState.FISHING_BOAT_HAUL_THRESHOLD, 0.74, boat_food)
	fish.set_equipped_tool("line")
	_check(fish.net_stored_fish == 5 and fish.boat_stored_fish == 50, "#7 switching to rod preserves both net and boat partial batches")
	# Save/load round-trip preserves independent batches and earned food (#6, #7).
	var saved: Dictionary = fish.save_payload(
		FishingState.FISHING_NET_HAUL_THRESHOLD,
		FishingState.FISHING_BOAT_HAUL_THRESHOLD,
		Callable(fish, "tool_is_unlocked"),
		Callable(fish, "area_metadata_loaded"),
		Callable(fish, "location_id_valid").bind(FishingState.FISHING_LOCATION_DEFS)
	)
	fish.reset()
	fish.restore_from_save(
		saved,
		FishingState.FISHING_NET_HAUL_THRESHOLD,
		FishingState.FISHING_BOAT_HAUL_THRESHOLD,
		Callable(fish, "tool_is_unlocked"),
		Callable(fish, "area_metadata_loaded"),
		Callable(fish, "location_id_valid").bind(FishingState.FISHING_LOCATION_DEFS)
	)
	_check(fish.equipped_tool_id == "line" and fish.net_stored_fish == 5 and is_equal_approx(fish.net_stored_food, first_food) and fish.boat_stored_fish == 50 and is_equal_approx(fish.boat_stored_food, boat_food), "#6/#7 save/load preserves independent owned tool batches and earned food while another tool is equipped")
	# Complete net haul at high-value location with 0.5x bait multiplier -> must sum exact earned food, not reprice all 10 at high_id.
	fish.set_equipped_tool("net")
	var second_food := high_val * 5.0 * 0.5
	var r2: Dictionary = fish.record_batch_success("net", 5, 10, FishingState.FISHING_NET_HAUL_THRESHOLD, 0.74, second_food)
	_check(int(r2.haul_count) == 10 and int(r2.unpriced_fish) == 0 and is_equal_approx(float(r2.haul_food), first_food + second_food), "#6 mixed-location + bait haul preserves exact earned food")
	# Legacy save migration: stored_fish present without stored_food prices unpriced legacy fish safely.
	var legacy_saved := saved.duplicate(true)
	legacy_saved.erase("fishing_net_stored_food")
	legacy_saved.erase("fishing_net_stored_food_fish")
	legacy_saved["fishing_net_stored_fish"] = 7
	fish.restore_from_save(
		legacy_saved,
		FishingState.FISHING_NET_HAUL_THRESHOLD,
		FishingState.FISHING_BOAT_HAUL_THRESHOLD,
		Callable(fish, "tool_is_unlocked"),
		Callable(fish, "area_metadata_loaded"),
		Callable(fish, "location_id_valid").bind(FishingState.FISHING_LOCATION_DEFS)
	)
	_check(fish.net_stored_fish == 7 and fish.net_stored_food_fish == 0, "#6 legacy batch migrates with unpriced count preserved")
	var r3: Dictionary = fish.record_batch_success("net", 3, 5, FishingState.FISHING_NET_HAUL_THRESHOLD, 0.74, high_val * 3.0)
	_check(int(r3.haul_count) == 10 and int(r3.unpriced_fish) == 7 and is_equal_approx(float(r3.haul_food), high_val * 3.0), "#6 legacy batch prices only the 7 unpriced legacy fish at haul")


func _test_finding_13_fishing_preview_cache(game) -> void:
	var fish = game.fishing_runtime
	var action_rt = game._action_runtime()
	fish.net_collected = true
	fish.rod_collected = true
	fish.boat_built = true
	fish.set_equipped_tool("hands")
	var fight_action: Dictionary = game._action_data("fight", "push-ups")
	var fish_action: Dictionary = game._action_data("fishing", "shallows")
	action_rt._action_cycle_seconds("fight", fight_action)
	var flushes_before: int = action_rt.action_stat_value_cache_flushes
	var cache_before: int = action_rt.action_stat_value_cache.size()
	for tool_id in ["hands", "net", "line", "boat"]:
		fish.select_location_tool("shallows", tool_id)
		var rates: Dictionary = fish.expected_rates_for_area(game, fish_action, "fishing")
		_check(rates.has("food_per_min") and rates.has("xp_per_min"), "#13 preview returns valid rates for %s" % tool_id)
		_check(fish.equipped_tool_id == "hands", "#13 preview never mutates equipped_tool_id")
	_check(action_rt.action_stat_value_cache_flushes == flushes_before, "#13 multi-tool previews cause zero global action stat cache flushes")
	_check(action_rt.action_stat_value_cache.size() >= cache_before, "#13 non-fishing cached stats remain intact after fishing tool previews")


func _test_findings_9_16_offline_projects_and_cache(game) -> void:
	var projects = game._project_runtime()
	var action_rt = game._action_runtime()
	game._save_runtime()._init_state()
	game.auto_unlock_lockpads_enabled = true
	# Find a skill with a level-gated project barrier revealed only after leveling up.
	var starter: Dictionary = game._action_data("fight", "push-ups")
	game.skills["fight"]["xp"] = SkillState.xp_for_level(2) - 5
	SkillState.recalculate_level(game, "fight", false)
	var revealed_lvl1: Dictionary = projects.revealed_projects()
	var builds_before: int = projects._reveal_sync_rebuilds
	for _i in range(5):
		projects.revealed_projects()
	_check(projects._reveal_sync_rebuilds == builds_before, "#16 unchanged visibility reuses the reveal cache")
	var unrevealed_before: Array[String] = []
	for id in projects.definitions:
		if str(projects.definitions[id].skill) == "fight" and not revealed_lvl1.has(id):
			unrevealed_before.append(str(id))
	_check(not unrevealed_before.is_empty(), "#9 test fixture has unrevealed higher-level fight projects")
	# Simulate short offline run where level does NOT cross into higher project unlock: unrevealed projects stay at 0.
	game.running_skill_id = "fight"
	game.running_action_id = "push-ups"
	game.stamina["fight"] = 100.0
	action_rt._play_offline_active_action("fight", "push-ups", starter, 20.0, false, 1000)
	for id in unrevealed_before:
		var total_work := 0
		for step_val in (projects.work.get(id, {}) as Dictionary).values():
			total_work += int(step_val)
		if not projects.revealed_projects().has(id):
			_check(total_work == 0, "#9 unrevealed project %s receives zero offline credit" % id)


func _test_finding_10_christmas_offline_calendar(game, calendar: FakeChristmasCalendar) -> void:
	var action_rt = game._action_runtime()
	var key := "build:" + calendar.ACTION_ID
	calendar.sim_today = 20261215
	calendar.restore({})
	game.activity_data_catalog.load_action_data(game)
	calendar.sync_expiry(game)
	game._activity_unlock_runtime().manual_activity_unlocks[key] = true
	var workshop: Dictionary = game._action_data("build", calendar.ACTION_ID)
	_check(not workshop.is_empty(), "#10 workshop action loaded during Christmas season")
	# Scenario A: Offline from Dec 15 23:59:30 -> Dec 16 00:00:30 (60s across midnight).
	calendar.start(20261215)
	calendar.searches = 10
	calendar.sim_today = 20261216
	game.running_skill_id = "build"
	game.running_action_id = calendar.ACTION_ID
	game.stamina["build"] = 100.0
	var dec15_235930 := Time.get_unix_time_from_datetime_string("2026-12-15T23:59:30")
	var midnight_res: Dictionary = action_rt._play_offline_active_action("build", calendar.ACTION_ID, workshop, 60.0, false, dec15_235930)
	_check(calendar.day == 20261216, "#10 midnight offline run advances board to Dec 16")
	_check(int(midnight_res.completions) > 0, "#10 midnight offline run grants completions")
	# Thirty seconds at 2.5 seconds per search can fill the new day's bank.
	_check(calendar.searches == calendar.MAX_SEARCHES, "#10 a full half-minute refills the daily bank")
	# A shorter absence allows one completion after midnight, exposing carryover.
	calendar.restore({})
	calendar.start(20261215)
	calendar.searches = 10
	game.action_progress = 0.0
	game.stamina["build"] = 100.0
	var short_run: Dictionary = action_rt._play_offline_active_action("build", calendar.ACTION_ID, workshop, 3.0, false, dec15_235930 + 29)
	_check(int(short_run.completions) == 1 and calendar.day == 20261216 and calendar.searches == 1, "#10 only the new day's search is available")
	_check(calendar.offline_date_override == 0, "#10 simulation releases its calendar override")
	# A return on Dec 28 must preserve pre-midnight XP without reviving the Workshop.
	calendar.restore({})
	calendar.start(20261227)
	calendar.lamps = 2
	calendar.searches = 5
	calendar.sim_today = 20261228
	var build_xp_before := int(game.skills["build"]["xp"])
	game.running_skill_id = "build"
	game.running_action_id = calendar.ACTION_ID
	game.stamina["build"] = 100.0
	var dec27_235900 := Time.get_unix_time_from_datetime_string("2026-12-27T23:59:00")
	var expiry_res: Dictionary = action_rt._play_offline_active_action("build", calendar.ACTION_ID, workshop, 360.0, false, dec27_235900)
	_check(int(game.skills["build"]["xp"]) > build_xp_before and int(expiry_res.completions) > 0, "#10 pre-expiry XP is preserved")
	_check(game.running_action_id.is_empty(), "#10 Workshop stops at Dec 28 expiry")
	_check(calendar.lamps == 2 and calendar.searches == 0, "#10 lamps preserved and expired searches cleared")
	calendar.sync_expiry(game)
	_check(not game.actions_by_key.has(key), "#10 unspent lamps do not reopen the Workshop")


func _test_findings_11_12_17_adjacent_pages(game) -> void:
	var adjacent = SkillAdjacentPages.new(game)
	# #17: freshness_key changes on Wisdom and project completion changes.
	var key_before: int = adjacent.freshness_key("fight")
	game.material_runtime.wisdom_by_skill["fight"] = int(game.material_runtime.wisdom_by_skill.get("fight", 0)) + 1
	var key_after_wisdom: int = adjacent.freshness_key("fight")
	_check(key_after_wisdom != key_before, "#17 freshness_key invalidates immediately on Wisdom change")
	# #12: card_update_allowed restricts targeted refresh to the incoming skill only.
	adjacent.pages[1] = {"skill_id": "woodcutting", "ready": true}
	adjacent.pages[-1] = {"skill_id": "fight", "ready": true}
	adjacent.refresh_only_skill_id = "woodcutting"
	_check(adjacent.card_update_allowed("woodcutting") and not adjacent.card_update_allowed("fight"), "#12 targeted drag refresh restricts card updates to incoming neighbour only")
	adjacent.refresh_only_skill_id = ""
	# #11: DRAG_PREPARE_MOUNT_BUDGET is strictly bounded.
	_check(SkillAdjacentPages.DRAG_PREPARE_MOUNT_BUDGET > 0 and SkillAdjacentPages.DRAG_PREPARE_MOUNT_BUDGET <= 4, "#11 drag prepare mount budget is bounded")
	adjacent.reset()


func _test_finding_18_mobile_scroll_owner() -> void:
	var scroll := MobileScrollContainer.new()
	scroll.size = Vector2(400, 600)
	var content := Control.new()
	content.custom_minimum_size = Vector2(400, 2000)
	scroll.add_child(content)
	root.add_child(scroll)
	scroll.set_max_scroll_override(1400)

	# 1) Native ScreenTouch(0) followed by emulated MouseButton(down/up) must NOT reset or terminate finger 0.
	var t0_down := InputEventScreenTouch.new()
	t0_down.index = 0
	t0_down.position = Vector2(200, 300)
	t0_down.pressed = true
	scroll._input(t0_down)
	_check(scroll.drag_tracking and scroll.drag_touch_index == 0, "#18 finger 0 acquires drag ownership")

	var emu_down := InputEventMouseButton.new()
	emu_down.button_index = MOUSE_BUTTON_LEFT
	emu_down.global_position = Vector2(200, 300)
	emu_down.position = Vector2(200, 300)
	emu_down.pressed = true
	scroll._input(emu_down)
	_check(scroll.drag_tracking and scroll.drag_touch_index == 0, "#18 emulated mouse press does not steal or reset finger 0 ownership")

	var t0_drag := InputEventScreenDrag.new()
	t0_drag.index = 0
	t0_drag.position = Vector2(200, 240)
	scroll._input(t0_drag)
	_check(scroll.drag_scrolling and scroll.drag_touch_index == 0, "#18 finger 0 enters drag_scrolling")

	# Second finger + emulated mouse release must NOT terminate finger 0.
	var t1_down := InputEventScreenTouch.new()
	t1_down.index = 1
	t1_down.position = Vector2(220, 400)
	t1_down.pressed = true
	scroll._input(t1_down)
	var emu_up := InputEventMouseButton.new()
	emu_up.button_index = MOUSE_BUTTON_LEFT
	emu_up.global_position = Vector2(220, 400)
	emu_up.position = Vector2(220, 400)
	emu_up.pressed = false
	scroll._input(emu_up)
	_check(scroll.drag_tracking and scroll.drag_scrolling and scroll.drag_touch_index == 0, "#18 multi-touch and emulated mouse release do not terminate finger 0")

	# Touch cancellation resets cleanly without fling velocity.
	var t0_cancel := InputEventScreenTouch.new()
	t0_cancel.index = 0
	t0_cancel.position = Vector2(200, 220)
	t0_cancel.pressed = false
	t0_cancel.canceled = true
	scroll._input(t0_cancel)
	_check(not scroll.drag_tracking and not scroll.drag_scrolling and scroll.drag_touch_index == -1 and is_zero_approx(scroll.velocity), "#18 canceled touch ends cleanly with zero fling velocity")

	# 2) Emulated MouseButton(down) BEFORE ScreenTouch(0) promotes cleanly to finger 0.
	scroll._input(emu_down)
	_check(scroll.drag_tracking and scroll.drag_touch_index == -1, "#18 mouse press starts mouse tracking")
	scroll._input(t0_down)
	_check(scroll.drag_tracking and scroll.drag_touch_index == 0, "#18 subsequent ScreenTouch promotes ownership to finger 0")
	var t0_up := InputEventScreenTouch.new()
	t0_up.index = 0
	t0_up.position = Vector2(200, 300)
	t0_up.pressed = false
	scroll._input(t0_up)
	_check(not scroll.drag_tracking and scroll.drag_touch_index == -1, "#18 owner finger release ends drag")

	# 3) Desktop wheel still scrolls when not owned by a native finger.
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.global_position = Vector2(200, 300)
	wheel.position = Vector2(200, 300)
	wheel.pressed = true
	var before_scroll := scroll.scroll_vertical
	scroll._input(wheel)
	_check(scroll.scroll_vertical > before_scroll or scroll.velocity > 0.0, "#18 desktop wheel continues to scroll normally")

	scroll.queue_free()
