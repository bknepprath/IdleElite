extends "res://scripts/tests/action_art_oct22.gd"

func audit_action_art() -> void:
	var production = game._production_runtime()
	var projects = game._project_runtime()
	var current: Dictionary = game._action_data("fight", "fight-the-current")
	var wheel: Dictionary = game._action_data("build", "repair-waterwheel")
	production.restore({"wheel_clearance": 4})
	check(projects.amount("build-repair-waterwheel", "clear-current") == 4, "Existing partial clearance is the blocker progress")
	check(not game._activity_unlock_runtime()._is_action_unlocked("build", wheel), "Manual level unlock cannot bypass unfinished clearance")
	await open_notes_skill("build")
	var panel = await show_waterwheel_requirement()
	check(is_instance_valid(panel), "Repair Waterwheel mounts the existing project barrier")
	if is_instance_valid(panel):
		check(is_equal_approx(panel.bar.value, 50.0), "Half clearance displayed")
		await capture("waterwheel-blocked")
		production.complete(current)
		check(is_equal_approx(projects.fraction(wheel), 0.5), "Fighting awards no barrier items")
		await click(panel.tap.get_global_rect().get_center(), true)
		await settle(0.32)
		check(projects.fraction(wheel) > 0.5, "Direct work advances the saved bar")
		await capture("waterwheel-progress")
		projects.advance_barrier(180.0)
	await settle(1.5)
	check(projects.complete(wheel), "Work clears the requirement")
	for item in get_nodes_in_group("activity_project_panels"):
		check(not (item.project.id == "build-repair-waterwheel" and item.is_visible_in_tree()), "Finished blocker leaves the actual module")
	var wheel_card := await notes_card("repair-waterwheel")
	if not wheel_card.is_empty():
		await align_notes_card(wheel_card)
		await capture("waterwheel-unblocked")
	production.complete(current)
	check(int(production.state.wheel_clearance) == 8, "Further work remains capped")
	var saved: Dictionary = production.for_save()
	production.restore(saved)
	check(projects.complete(wheel), "Completed clearance survives reload")
	production.restore({"wheel_built": true})
	check(projects.complete(wheel), "Existing finished wheels are never relocked")
	production.restore({"wheel_progress": 3})
	check(projects.complete(wheel), "Existing partial repairs retain access")
	projects.clear()
	production.restore({"wheel_clearance": 0})
	check(not projects.complete(wheel), "New saves require the work even with prior manual unlock flags")
	print("WATERWHEEL_REQUIREMENT failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func show_waterwheel_requirement():
	var detail = game._skill_detail_surface()
	for entry in detail.detail_lazy_plan:
		if str(entry.get("track_id", "")) != "project:build-repair-waterwheel": continue
		var target: float = detail._detail_lazy_entry_rect_for_viewport(entry).position.y
		detail.detail_actions_scroll.scroll_to_vertical(int(target), 0.0)
		detail._sync_detail_lazy_visible_cards(true, 30)
		break
	await settle(.6)
	for item in get_nodes_in_group("activity_project_panels"):
		if item.project.id == "build-repair-waterwheel" and item.is_visible_in_tree():
			detail.detail_actions_scroll.scroll_vertical += int(item.get_global_rect().position.y - 455)
			await settle(.4)
			return item
	return null
