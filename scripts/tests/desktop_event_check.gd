extends "res://scripts/tests/desktop_layout_input.gd"

func capture_desktop(label: String) -> void:
	if label != "skills-1920x1080": return
	game.desktop_layout.focus_column(0)
	var events = game._temporary_event_runtime()
	events.temporary_event_active.clear()
	events.temporary_event_next_roll_unix = game._unix_now() + 86400
	game.stamina.fight = 100
	game.skills.fight.xp = preload("res://scripts/progression/skill_state.gd").xp_for_level(20)
	game.skills.fight.level = 20
	for action in game.actions_by_skill.fight:
		game._activity_unlock_runtime()._mark_action_manually_unlocked("fight", str(action.id))
	game._test_state_runtime()._clear_activity_unlock_ceremony_test_state()
	await settle(2)
	for definition in events.event_module_defs:
		if definition.page != "fight": continue
		var id := str(definition.id)
		events.temporary_event_active[id] = {"spawn_level": 1, "expires_unix": game._unix_now() + 2160, "completed": false, "spawned_unix": game._unix_now()}
		events.event_running_action_id = ""
		var previous: String = game.selected_skill_id
		check(previous != "fight", "Event target starts outside the selected column")
		check(game._temporary_event_surface()._animate_temporary_event_entry_if_visible(definition, id), "Insert into visible column")
		check(game.selected_skill_id == previous, "Inserting an event preserves focus")
		await settle(3)
		var entry: Dictionary = game.action_cards.get(game._action_key("fight", id), {})
		check(not entry.is_empty(), "Event appears in secondary column")
		await super.capture_desktop("desktop-offer")
		if not entry.is_empty():
			await click(entry.button.get_global_rect().get_center())
			await settle(1.0)
			check(events.event_running_action_id == id, "Desktop event starts")
			await super.capture_desktop("desktop-active")
		break
	print("DESKTOP_EVENT failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
	await process_frame
