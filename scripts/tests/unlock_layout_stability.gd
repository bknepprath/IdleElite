extends "res://scripts/tests/project_resources.gd"

func wait_layout() -> void:
	await settle(0.6)
	for frame in range(300):
		if not game.desktop_layout.rendering and not game._navigation_shell().screen_render_in_progress: break
		await process_frame
	await settle(0.2)

func _run() -> void:
	create_timer(150).timeout.connect(func(): quit(1))
	OS.set_environment("IDLE_ELITE_DESKTOP", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "145")
	AudioServer.set_bus_mute(0, true)
	root.borderless = true
	root.size = Vector2i(1920, 1080)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	while not game.startup_initialized or game._boot_warmup_runtime().active: await process_frame
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._tutorial_overlay_surface()._dismiss_blocking_tip()
	game.auto_unlock_lockpads_enabled = false
	game.desktop_layout.restore_preferences({})
	var tall_barrier := OS.get_environment("IDLE_ELITE_TALL_BARRIER_TEST") == "1"
	var owner := "fight" if tall_barrier else "build"
	var target_id := "tackle-water-trough" if tall_barrier else "repair-small-shack"
	var target_level := 22 if tall_barrier else 5
	var target_key := owner + ":" + target_id
	for skill in game.skills:
		game.skills[skill].xp = SkillState.xp_for_level(target_level)
		SkillState.recalculate_level(game, skill, false)
		for action in game.actions_by_skill[skill]:
			if int(action.unlock) <= target_level: game._activity_unlock_runtime()._mark_action_manually_unlocked(skill, str(action.id))
	for dimensions in [Vector2i(1920,1080), Vector2i(1080,1920)]:
		root.size = dimensions
		game._project_runtime().clear()
		if tall_barrier:
			for definition in game._project_runtime().definitions.values():
				var work := {}
				for step in definition.project.steps: work[str(step.id)] = int(step.target)
				game._project_runtime().work[str(definition.project.id)] = work
		var projects = game._project_runtime()
		projects.work[owner + "-" + target_id] = {projects.CREDIT: projects.FULL - 1}
		game.desktop_layout.rotate_slots("fight" if tall_barrier else "thieving")
		game.selected_skill_id = owner
		await game._navigation_shell()._render_screen()
		await wait_layout()
		if not game.desktop_layout.enabled():
			game._navigation_shell()._select_skill(owner)
			await settle(0.7)
		var panel = await show_project(owner, owner + "-" + target_id)
		check(is_instance_valid(panel), "Project is visible before completion")
		if not is_instance_valid(panel): continue
		await click_without_settle(panel.tap.get_global_rect().get_center())
		check(projects.active_id == owner + "-" + target_id, "Barrier tap starts work")
		var slot: Control = panel.get_parent()
		var slot_id := slot.get_instance_id()
		var original_y := slot.get_global_rect().position.y
		var neighbours := {}
		for child in slot.get_parent().get_children():
			if child is Control and child != slot and child.is_visible_in_tree() and child.get_global_rect().intersects(Rect2(Vector2.ZERO, game.size)):
				# The footer and its spacer must move down when the newly revealed
				# row is inserted. Only existing activity and tier rows stay fixed.
				if child.name in ["PageSwitchModule", "DetailActionsBottomSpacer"]: continue
				neighbours[child.get_instance_id()] = child.get_global_rect()
		var tag := ("unlock-tall-stability-" if tall_barrier else "unlock-stability-") + str(dimensions.x)
		await capture_responsive(tag + "-before")
		var max_jump := 0.0
		var last_y := original_y
		var lost_slot_frames := 0
		var transparent_slot_frames := 0
		var neighbour_changes := 0
		var empty_content_frames := 0
		var fall_frames := 0
		var replayed_frames := 0
		var first_effect := 0
		var last_age := 0.0
		var started := Time.get_ticks_msec()
		var transition_saved := false
		var after_hit := 0.0
		while Time.get_ticks_msec() - started < 15000:
			await process_frame
			await RenderingServer.frame_post_draw
			for id in neighbours:
				var neighbour = instance_from_id(id)
				if not is_instance_valid(neighbour) or not neighbour.is_visible_in_tree() or neighbour.get_global_rect().position.distance_to(neighbours[id].position) > 1.0:
					neighbour_changes += 1
			if not is_instance_valid(slot) or not slot.is_inside_tree():
				lost_slot_frames += 1
			else:
				var y := slot.get_global_rect().position.y
				max_jump = maxf(max_jump, absf(y - last_y))
				last_y = y
				if slot.modulate.a < 0.99: transparent_slot_frames += 1
			var activity_mounted: bool = game.action_cards.has(target_key)
			var debris = _live_debris()
			if is_instance_valid(debris):
				fall_frames += 1
				if first_effect == 0: first_effect = debris.get_instance_id()
				if first_effect != debris.get_instance_id() or debris.elapsed < last_age:
					replayed_frames += 1
				last_age = debris.elapsed
				if not transition_saved and debris.elapsed >= 0.2:
					root.get_texture().get_image().save_png("res://.codex-tmp/desktop-responsive/" + tag + "-transition.png")
					transition_saved = true
			if is_instance_valid(panel):
				if not activity_mounted and (not panel.is_visible_in_tree() or not panel.fracture.cover.visible):
					empty_content_frames += 1
				if panel.reveal_started: panel.sync()
			elif not activity_mounted:
				empty_content_frames += 1
			# A PNG write can take longer than the real-time duration of the effect.
			if game._project_runtime().complete(game._action_data(owner, target_id)):
				after_hit += game.get_process_delta_time()
				if after_hit >= 1.8: break
		projects.pause_barrier()
		await capture_responsive(tag + "-settled")
		check(transition_saved, "Direct work completes barrier")
		check(empty_content_frames == 0, "Cover stays opaque until real activity is ready")
		check(fall_frames >= 2, "Fragments fall over multiple rendered frames")
		check(replayed_frames == 0 and not is_instance_valid(_live_debris()), "Refreshes cannot replay or retain the debris")
		check(not is_instance_valid(panel), "Outgoing cover is removed after the handoff")
		check(lost_slot_frames == 0, "Barrier replacement keeps the existing layout slot")
		check(transparent_slot_frames == 0, "Existing slot never fades out and re-enters")
		check(max_jump <= 1.0, "Completion does not move the watched slot")
		check(neighbour_changes == 0, "Existing neighbouring rows remain visible and stationary")
		if is_instance_valid(slot):
			var edge := slot.get_global_rect().end.y
			for child in slot.get_parent().get_children():
				if not child is Control or child.get_index() <= slot.get_index() or not child.is_visible_in_tree(): continue
				if child.name in ["PageSwitchModule", "DetailActionsBottomSpacer"]:
					check(child.get_global_rect().position.y >= edge - 1.0, "Footer clears the revealed activities")
				edge = maxf(edge, child.get_global_rect().end.y)
		check(game.action_cards.has(target_key), "Activity replaces barrier")
		print("UNLOCK_LAYOUT ", JSON.stringify({"size":str(dimensions),"slot_id":slot_id,"lost_slot_frames":lost_slot_frames,"transparent_slot_frames":transparent_slot_frames,"max_jump":max_jump,"neighbour_changes":neighbour_changes,"empty_content_frames":empty_content_frames,"fall_frames":fall_frames,"replayed_frames":replayed_frames}))
	root.size = Vector2i(1920,1080)
	await settle(1.0)
	var desktop = game.desktop_layout
	desktop.intro_guided = true
	desktop.intro_stage = 3
	desktop.intro_features.clear()
	desktop.apply_intro_ribbon()
	var button_rects := {}
	for key in desktop.ribbon_buttons: button_rects[key] = desktop.ribbon_buttons[key].get_global_rect()
	for key in desktop.INTRO_FEATURE_KEYS:
		desktop.intro_features.append(key)
		desktop.intro_feature_key = key
		desktop.intro_feature_elapsed = 0.0
		for frame in range(45):
			await process_frame
			await RenderingServer.frame_post_draw
			for button_key in button_rects:
				check(desktop.ribbon_buttons[button_key].get_global_rect() == button_rects[button_key], "Feature reveal preserves ribbon button positions")
		check(desktop.ribbon_feature_available(key), "Feature becomes available: " + key)
	print("UNLOCK_LAYOUT_STABILITY failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
