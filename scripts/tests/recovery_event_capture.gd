extends "res://scripts/tests/action_art_oct22.gd"

func audit_action_art() -> void:
	var events = game._temporary_event_runtime()
	events.temporary_event_active.clear()
	events.temporary_event_next_roll_unix = game._unix_now() + 86400
	game.stamina.fight = 100
	await open_notes_skill("fight")
	var card := await notes_card("fight-chickens")
	await align_notes_card(card)
	await click(card.button.get_global_rect().get_center(), true)
	await settle(0.5)
	var arena = card.blue_guy_chicken_stage
	check(arena.active, "Arena started")
	arena.hero_hp = 0.0
	await settle(0.28)
	check(arena.hero_ko_timer > 0, "Arena knockout")
	await capture("arena-start")
	await settle(1.0)
	await capture("arena-middle")
	await settle(0.9)
	await capture("arena-end")
	for tick in 300:
		if arena.hero_ko_timer <= 0: break
		await process_frame
	await settle(0.15)
	check(arena.hero_ko_timer <= 0, "Arena recovered")
	await capture("arena-recovered")
	game._action_runtime()._stop_running_action("fight", "fight-chickens")
	for definition in events.event_module_defs:
		if definition.page != "fight": continue
		var id := str(definition.id)
		events.temporary_event_active[id] = {"spawn_level": 12, "expires_unix": game._unix_now() + 2160, "completed": false, "spawned_unix": game._unix_now()}
		check(game._temporary_event_surface()._animate_temporary_event_entry_if_visible(definition, id), "Event inserted")
		await settle(1.2)
		var entry := await notes_card(id)
		await align_notes_card(entry)
		await capture("event-offer")
		await click(entry.button.get_global_rect().get_center(), true)
		await settle(1.8)
		await capture("event-active")
		check(events.event_running_action_id == id, "Event started")
		game._action_runtime().guaranteed_success_action_completions = 0
		events.event_action_progress = 0.99999
		await settle(0.4)
		await capture("event-complete")
		check(entry.root.get_node("TimedEventHeader").completed, "Reward visible during exit")
		check(not events.temporary_event_active.has(id), "Event paid and removed")
		break
	print("RECOVERY_EVENT failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
