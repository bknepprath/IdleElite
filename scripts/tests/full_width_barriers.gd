extends "res://scripts/tests/desktop_responsive.gd"

func _run() -> void:
	create_timer(260).timeout.connect(func(): quit(1))
	OS.set_environment("IDLE_ELITE_DESKTOP", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "255")
	AudioServer.set_bus_mute(0, true)
	Desktop.fit_startup_window(root)
	await settle(0.15)
	var usable := DisplayServer.screen_get_usable_rect(root.current_screen)
	check(usable.encloses(Rect2i(root.get_position_with_decorations(), root.get_size_with_decorations())), "Actual initial decorated window fits monitor work area")
	print("WINDOW_FIT usable=", usable, " decorated=", Rect2i(root.get_position_with_decorations(), root.get_size_with_decorations()))
	root.borderless = true
	# The corner of the monitor the test was started on: the primary one, at 0,0,
	# unless --position or --screen put the window elsewhere.
	root.position = DisplayServer.screen_get_position(root.current_screen)
	root.size = Vector2i(1920, 1080)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for frame in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active: break
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	game._tutorial_overlay_surface()._dismiss_blocking_tip()
	game._save_runtime().achievement_toast_seen_ids["activity-crit"] = true
	game._save_runtime().achievement_toast_seen_ids["activity-mega-crit"] = true
	game.activity_crit_seen = true
	game.activity_mega_crit_seen = true
	game.desktop_layout.restore_preferences({})
	game.desktop_layout.rotate_slots("fight")
	game.selected_skill_id = "fight"
	await game._navigation_shell()._render_screen()
	await wait_layout()
	var runtime = game._activity_unlock_runtime()
	await review_materials()
	await review_pool()
	print("FULL_WIDTH_BARRIERS failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func show_project(owner := "build", project_id := "build-repair-small-shack"):
	if game.desktop_layout.enabled():
		for index in range(game.desktop_layout.columns.size()):
			if game.desktop_layout.columns[index].skill_id == owner: game.desktop_layout.focus_column(index)
	var detail = game._skill_detail_surface()
	for entry in detail.detail_lazy_plan:
		if str(entry.get("track_id", "")) == "project:" + project_id:
			var target: float = detail._detail_lazy_entry_rect_for_viewport(entry).position.y
			detail.detail_actions_scroll.scroll_to_vertical(int(target), 0.0)
			detail._sync_detail_lazy_visible_cards(true, 30)
			break
	await settle(0.6)
	for item in get_nodes_in_group("activity_project_panels"):
		if item.skill_id == owner and item.project.id == project_id and item.is_visible_in_tree(): return item
	return null


func click_without_settle(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	await process_frame
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)
		await process_frame

func review_materials() -> void:
	# Leave source/target production scenes intact; fixtures only establish access and work.
	var projects = game._project_runtime()
	var runtime = game._activity_unlock_runtime()
	for skill in game.skills:
		game.skills[skill].xp = SkillState.xp_for_level(100)
		SkillState.recalculate_level(game, skill, false)
	for skill in game.skills: game.material_runtime.wisdom_by_skill[skill] = 1000
	game.material_runtime.wisdom_by_skill.fishing = 150
	var examples := [
		["build", "repair-small-shack", "plans"],
		["thieving", "crack-snack-safe", "coins"],
		["woodcutting", "fell-skinny-pine", "trail-marks"],
		["build", "construct-fishing-pier", "plans"],
		["build", "assemble-windmill", "rivets"],
		["build", "raise-guild-hall", "plans"],
		["fight", "defeat-stubborn-tractor", "grit"],
		["fishing", "chum-line", "lures"],
		["build", "build-builder-building", "plans"]]
	for example in examples:
		var owner: String = example[0]
		var aid: String = example[1]
		var action: Dictionary = game._action_data(owner, aid)
		var pid := str(action.unlock_project.id)
		for entry in projects.definitions.values():
			var row := {}
			for step in entry.project.steps: row[str(step.id)] = int(step.target)
			projects.work[str(entry.project.id)] = row
		for skill in game.skills:
			for a in game.actions_by_skill[skill]:
				if int(a.unlock) < int(action.unlock): runtime._mark_action_manually_unlocked(skill, str(a.id))
		projects.work[pid] = {}
		for step in action.unlock_project.steps: projects.work[pid][str(step.id)] = int(step.target * 0.4)
		runtime.manual_activity_unlocks.erase(game._action_key(owner, aid))
		game.built_modules.erase(game._action_key(owner, aid))
		game.selected_skill_id = owner
		game.desktop_layout.rotate_slots(owner)
		await game._navigation_shell()._render_screen()
		await wait_layout()
		var panel = await show_project(owner, pid)
		check(is_instance_valid(panel), "Material example mounts: " + aid)
		if not is_instance_valid(panel):
			print("MISSING_MATERIAL next_locked=", runtime._first_locked_action_id(owner), " plan=", game._skill_detail_surface().detail_lazy_plan.map(func(e): return e.get("track_id", "")))
			continue
		var material: String = panel.barrier_material
		check(panel.fracture.cover.size.x >= panel.fracture.size.x and is_equal_approx(panel.fracture.size.x, panel.size.x), "Cover spans the full panel: " + material)
		await capture_responsive("materials-" + material + "-" + owner)
		check(panel.bar.value > 0 and panel.bar.value < 100.0, "Legacy partial work is visible")
		if material in ["timber", "iron", "silver"]:
			var before_stage: int = panel.damage_state
			for step in action.unlock_project.steps: projects.work[pid][str(step.id)] = int(step.target * 0.72)
			projects.changed.emit(pid)
			await settle(0.12)
			await capture_responsive("materials-" + material + "-cracking")
			check(panel.damage_state > before_stage and not panel.fracture.chips.is_empty(), "Damage emits bounded falling chips")
			await settle(0.75)
			await capture_responsive("materials-" + material + "-settled")
			check(panel.fracture.chips.is_empty() and not panel.fracture.is_processing(), "Chip effect stops and releases state")
		if material in ["timber", "obsidian"]:
			root.size = Vector2i(1080,1920)
			await settle(1.5)
			game._navigation_shell()._select_skill(owner)
			await wait_layout()
			await show_project(owner, pid)
			await capture_responsive("materials-" + material + "-portrait")
			root.size = Vector2i(1920,1080)
			await wait_layout()

func review_wrap_hands() -> void:
	game._navigation_shell()._select_skill("fight")
	await wait_layout()
	await game._skill_detail_surface()._scroll_to_activity_card("wrap-hands", true, true)
	await settle(1)
	await capture_responsive("wrap-hands-revised")

func review_pool() -> void:
	game._save_runtime().reset_data()
	await settle(0.8)
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	game._tutorial_overlay_surface()._dismiss_blocking_tip()
	game.auto_unlock_lockpads_enabled = false
	game.skills.fishing.xp = SkillState.xp_for_level(2)
	game.skills.fishing.level = 2
	game._activity_unlock_runtime()._mark_action_manually_unlocked("fishing", "practice-pool")
	root.size = Vector2i(1920,1080)
	game.desktop_layout.rotate_slots("fishing")
	game.selected_skill_id = "fishing"
	await game._navigation_shell()._render_screen()
	await wait_layout()
	for dimensions in [Vector2i(1920,1080), Vector2i(1080,1920)]:
		root.size = dimensions
		await wait_layout()
		game._navigation_shell()._select_skill("fishing")
		await wait_layout()
		await game._skill_detail_surface()._scroll_to_activity_card("practice-pool", true, true)
		await settle(0.5)
		var card: Dictionary = game.action_cards.get("fishing:practice-pool", {})
		check(not card.is_empty(), "Practice Pool mounted in production scene")
		if card.is_empty(): continue
		check(card.root.find_child("FishingTrainingRewardLabel", true, false) == null, "No redundant No fish label")
		check(card.title.get_theme_font_size("font_size") == preload("res://scripts/ui/activity_card_styles.gd").ACTIVITY_CARD_TITLE_FONT_SIZE, "Practice Pool uses normal activity title size")
		check(game._action_data("fishing", "practice-pool").success == 97, "Practice Pool base accuracy is 97 percent")
		print("POOL_DISPLAY_ACCURACY ", card.success.text)
		await capture_responsive("practice-pool-" + str(dimensions.x))
