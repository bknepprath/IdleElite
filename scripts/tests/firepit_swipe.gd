extends "res://scripts/tests/swipe_latency_audit.gd"

func audit_action_art() -> void:
	AudioServer.set_bus_mute(0, true)
	check(AudioServer.is_bus_mute(0), "Muted test")
	game.material_runtime.set_amount("scrapwood", 40.0)
	await open_notes_skill("woodcutting")
	await game._skill_detail_surface()._restore_detail_actions_scroll(400)
	await settle(0.6)
	var card: Dictionary = game.action_cards.get("woodcutting:firepit", {})
	if card.is_empty():
		for candidate in game.action_cards.values():
			if candidate.get("firepit", false): card = candidate
	if card.is_empty():
		check(false, "Firepit card missing")
		write_report()
		return
	print("FIREPIT toggle ", card.toggle.get_global_rect())
	await click(card.toggle.get_global_rect().get_center(), true)
	await settle(2.0)
	check(game._passive_modules_runtime().firepit_active(game._unix_now()), "Fire active")
	# A lit Firepit needs room for Scrapwood after leaving the screen.
	var surface = game._skill_detail_surface()
	var row: Dictionary = surface._detail_lazy_entry_for_track_id("firepit")
	var start_y: int = surface.detail_actions_scroll.scroll_vertical
	await surface._restore_detail_actions_scroll(start_y + 2800)
	await settle(0.9)
	check(not row.get("mounted", false), "Firepit left the visible list")
	await surface._restore_detail_actions_scroll(start_y)
	await settle(1.0)
	card = game.action_cards.get("woodcutting:firepit", {})
	if card.is_empty():
		check(false, "Firepit must return after scrolling")
		write_report()
		return
	var slot: Control = card.entry
	var next: Control = slot.get_parent().get_child(slot.get_index() + 1)
	var bottom: float = card.root.get_global_rect().end.y
	check(card.toggle.is_visible_in_tree() and card.toggle.can_process(), "Firepit controls returned")
	check(card.scrapwood_module.visible and slot.get_global_rect().end.y >= bottom, "Lit Firepit fits its row")
	check(next.get_global_rect().position.y >= bottom, "Next activity clears the Firepit")
	game._passive_firepit_surface()._animate_firepit_scrapwood_to_fire(1)
	await settle(0.17)
	check(card.firepit_entry_root.has_node("FirepitFuelFlight"), "Fuel stays inside the Firepit")
	game._passive_firepit_surface()._float_firepit_xp_reward_from_fire(0, card.firepit_entry_root.get_instance_id())
	var has_xp := false
	for child in card.firepit_entry_root.get_children():
		if child.has_meta("routine_xp"): has_xp = true
	check(has_xp, "Firepit XP stays inside its card")
	var mode := "headless" if DisplayServer.get_name() == "headless" else "visual"
	await swipe_measure(1, mode)
	for index in 2:
		await settle(0.8)
		await swipe_measure(-1, mode)
	check(game._passive_modules_runtime().firepit_active(game._unix_now()), "Fire keeps burning after navigation")
	write_report()
