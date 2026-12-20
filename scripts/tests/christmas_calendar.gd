extends SceneTree

class Calendar extends "res://scripts/seasonal/christmas.gd":
	var date := 20261212
	var ends_at := 0

	func date_for_unix(unix_time: int) -> int:
		if ends_at > 0: return 20261227 if unix_time < ends_at else 20261228
		return super.date_for_unix(unix_time)

	func today() -> int:
		return date

class HalloweenCalendar extends "res://scripts/seasonal/halloween_runtime.gd":
	var date := 20261030

	func today() -> int:
		return date


var failures: Array[String] = []


func check(ok: bool, reason: String) -> void:
	if not ok and reason not in failures:
		failures.append(reason)
		push_error(reason)


func _init() -> void:
	call_deferred("run")


func run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	var game = load("res://scenes/main.tscn").instantiate()
	var event := Calendar.new()
	game.christmas = event
	var halloween := HalloweenCalendar.new(game)
	game.halloween_runtime = halloween
	root.add_child(game)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	var trick := "thieving:trick-or-treat"
	var doorstep := "halloween-2026-doorstep"
	var projects = game._project_runtime()
	check(not game.actions_by_key.has(trick) and not projects.definitions.has(doorstep), "No early Halloween")
	halloween.date = 20261031
	halloween.sync_expiry()
	halloween.sync_expiry()
	check(game.actions_by_skill.thieving.count(halloween.trick_action) == 1 and projects.definitions.has(doorstep), "Halloween opens once")
	halloween.record_success("thieving", "trick-or-treat", false)
	halloween.date = 20261101
	halloween.sync_expiry()
	halloween.record_success("thieving", "trick-or-treat", false)
	check(not game.actions_by_key.has(trick) and not projects.definitions.has(doorstep), "Halloween ends at midnight")
	check(halloween.candy == 1, "Keep earned candy and stop new rewards")
	check(not halloween.active(20261216) and not halloween.active(20271031), "No Halloween activity in winter or next year")
	var key := "build:" + event.ACTION_ID
	check(not game.actions_by_key.has(key), "No early access")
	event.date = 20261213
	event.sync_expiry(game)
	event.sync_expiry(game)
	check(game.actions_by_key.has(key) and game.actions_by_skill.build.count(event.workshop_action) == 1, "Midnight opening")
	check(not game._activity_unlock_runtime()._is_action_unlocked("build", event.workshop_action), "New player lock")
	var pairs := 0
	for date in range(20261213, 20261228):
		event.date = date
		check(event.start(date) and event.count() == 0 and event.searches == 0, "New day")
		if event.hard != (date % 2 == 0): event.switch_board()
		for difficulty in 2:
			check(event.count() == 0, "Independent boards")
			for i in 15: event.grant_search()
			check(event.searches == event.MAX_SEARCHES, "Search cap")
			check(event.match_pair(-1, 0, date) == 0 and event.match_pair(0, 0, date) == 0 and event.searches == 12, "Ignore invalid taps")
			var miss := 1 if event.cards[0] != event.cards[1] else 2
			check(event.match_pair(0, miss, date) == 0 and event.searches == 11, "Charge a miss once")
			var layout := event.cards.duplicate()
			for i in layout.size():
				if event.solved(i): continue
				event.grant_search()
				var j := event.cards.rfind(event.cards[i])
				check(event.match_pair(i, j, date) == 1, "Match")
				pairs += 1
				var bank := event.searches
				var total := event.count()
				var lamps := event.lamps
				event.restore(JSON.parse_string(JSON.stringify(event.for_save())))
				check(event.start(date) and event.cards == layout and event.count() == total, "Resume after each match")
				check(event.match_pair(i, j, date) == 0 and event.searches == bank and event.lamps == lamps, "No duplicate rewards")
			check(not event.can_train(), "Complete board cannot train")
			event.switch_board()
		check(not event.start(date - 1), "No date rollback")
	check(pairs == 360 and event.lamps == 45, "Whole season payout")
	var payload: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	payload.manual_activity_unlocks[key] = true
	var module_key := "action:" + key
	payload.activity_queue = [module_key]
	game.running_skill_id = "build"
	game.running_action_id = event.ACTION_ID
	game.module_ui_runtime.pinned_order.append(module_key)
	game._activity_queue_runtime().activity_queue = [module_key]
	event.searches = 6
	event.date = 20261228
	event.sync_expiry(game)
	event.sync_expiry(game)
	check(game.running_action_id.is_empty() and event.searches == 0, "Stop training and discard searches")
	check(not game.actions_by_key.has(key) and not game.actions_by_skill.build.has(event.workshop_action), "December 28 removal")
	check(not game.module_ui_runtime.pinned_order.has(module_key), "Remove pin despite leftover lamps")
	check(game._activity_queue_runtime().activity_queue.is_empty(), "Retire queued training")
	check(not game._activity_unlock_runtime()._is_action_unlocked("build", event.workshop_action) and not event.can_train(), "No stale interactions")
	event.restore({})
	game.activity_data_catalog.load_action_data(game)
	check(not game.actions_by_key.has(key), "No expired activity on boot")
	game._save_runtime()._load_game_core(JSON.parse_string(JSON.stringify(payload)))
	game._save_runtime()._apply_post_load_simulation()
	check(event.lamps == 45 and not game.actions_by_key.has(key), "Restore lamps without restoring workshop")
	check(game._activity_unlock_runtime().manual_activity_unlocks.has(key), "Retain workshop unlock")
	check(game._activity_queue_runtime().get_activity_queue().is_empty(), "Restore skips expired training")
	check(event.redeem(game, "missing") == 0 and event.lamps == 45, "Reject invalid skill")
	check(event.redeem(game, "build") == 10 and event.lamps == 44, "Spend after restart")
	event.restore({"day": 20261231, "matched": 0, "lamps": 57})
	event.date = 20271213
	event.sync_expiry(game)
	check(event.lamps == 57 and not game.actions_by_key.has(key), "Keep legacy rewards without reopening next year")
	check_overnight_save(game, event)
	print("CHRISTMAS_CALENDAR failures=", failures)
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func check_overnight_save(game, event: Calendar) -> void:
	var save = game._save_runtime()
	event.restore({})
	event.date = 20261227
	event.start(event.date)
	event.lamps = 2
	event.searches = 8
	game.activity_data_catalog.load_action_data(game)
	var key := "build:" + event.ACTION_ID
	var req := key + ":build:5"
	var skill = preload("res://scripts/progression/skill_state.gd")
	game.skills.build = {"xp":skill.xp_for_level(10), "level":10}
	game.stamina.build = 40.0
	game._activity_unlock_runtime().manual_activity_unlocks[key] = true
	game._activity_unlock_runtime().manual_activity_requirement_unlocks[req] = true
	game.running_skill_id = "build"
	game.running_action_id = event.ACTION_ID
	game.action_progress = 0
	var at: int = game._unix_now() - 300
	var payload: Dictionary = save._save_payload(at)
	var before := int(payload.skills.build.xp)
	event.date = 20261228
	game.activity_data_catalog.load_action_data(game)
	for scenario in [[10, true, 6], [11, true, 8], [0, true, 0], [10, false, 0]]:
		# Each cycle lasts 2.5 seconds. Rewards landing at midnight do not count.
		event.ends_at = at + scenario[0]
		payload.offline_progress_enabled = scenario[1]
		save._load_game_core(JSON.parse_string(JSON.stringify(payload)))
		check(not game.actions_by_key.has(key), "Restore never inserts a retired card")
		game._action_runtime().guaranteed_success_action_completions = 500
		save._apply_post_load_simulation()
		var gained := int(game.skills.build.xp) - before
		check(gained == scenario[2], "XP at cutoff %s (got %d)" % [scenario, gained])
		check(event.searches == 0 and event.lamps == 2 and game.running_action_id.is_empty(), "Offline cutoff keeps lamps and stops training")
		check(not game.actions_by_key.has(key) and not str(game.last_result).contains("Santa"), "Offline return has no holiday card or text")
		var after: Dictionary = save._save_payload(game._unix_now())
		check(after.manual_activity_requirement_unlocks.has(req) and after.manual_activity_unlocks.has(key), "Retain earned unlocks")
		check(not save._save_payload_regresses_progress(payload, after), "No save regression on expiry")
