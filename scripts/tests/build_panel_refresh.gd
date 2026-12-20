extends "res://scripts/tests/desktop_responsive.gd"

func _process(delta: float) -> bool:
	# A focus or layout change can reapply the game's saved mix.
	if not AudioServer.is_bus_mute(0): AudioServer.set_bus_mute(0, true)
	return super._process(delta)

func _run() -> void:
	create_timer(180).timeout.connect(func(): quit(1))
	OS.set_environment("IDLE_ELITE_DESKTOP", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "175")
	AudioServer.set_bus_mute(0, true)
	Desktop.fit_startup_window(root)
	await settle(0.15)
	var usable := DisplayServer.screen_get_usable_rect(root.current_screen)
	check(usable.encloses(Rect2i(root.get_position_with_decorations(), root.get_size_with_decorations())), "Actual initial decorated window fits monitor work area")
	print("WINDOW_FIT usable=", usable, " decorated=", Rect2i(root.get_position_with_decorations(), root.get_size_with_decorations()))
	root.borderless = true
	root.position = DisplayServer.screen_get_position(root.current_screen)
	root.size = Vector2i(1920, 1080)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for frame in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active: break
	game._audio_director().music_muted = true
	game._audio_director().sfx_muted = true
	game._audio_director()._apply_audio_bus_volumes()
	AudioServer.set_bus_mute(0, true)
	check(AudioServer.is_bus_mute(0), "Build preview muted after startup")
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	# First-time players bypass the stat hit test that used to swallow Build.
	game._action_runtime().activity_start_count = 12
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
	for skill in game.skills:
		game.skills[skill].xp = SkillState.xp_for_level(9)
		SkillState.recalculate_level(game, skill, false)
		game.stamina[skill] = 5.0
		for action in game.actions_by_skill[skill]:
			if int(action.unlock) <= 9: game._activity_unlock_runtime()._mark_action_manually_unlocked(skill, str(action.id))
	for entry in game._project_runtime().definitions.values():
		if int(entry.action.unlock) <= 9:
			var row := {}
			for step in entry.project.steps: row[str(step.id)] = int(step.target)
			if entry.project.has("cost"): row.materials = 1
			game._project_runtime().work[str(entry.project.id)] = row
	game.desktop_layout.rotate_slots("fight")
	game.selected_skill_id = "fight"
	await game._navigation_shell()._render_screen()
	await wait_layout()
	game.built_modules.erase("fight:duel-fence-post")
	game.built_modules.erase("build:melt-sand")
	game.material_runtime.set_amount("scrapwood", 0)
	await game._navigation_shell()._render_screen()
	await wait_layout()
	await show_build()
	await capture_responsive("build-panel-desktop-unaffordable")
	var card: Dictionary = game.action_cards["fight:duel-fence-post"]
	check(not card.stat_row.is_visible_in_tree(), "Boards cover the stat buttons")
	await physical_press(card.build_button_panel.get_global_rect().get_center(), 0.06)
	await settle(0.4)
	check(not game.built_modules.get("fight:duel-fence-post", false), "Insufficient materials never builds")
	check(is_instance_valid(card.get("build_shortage")) and card.build_shortage.text == "Need 3 Scrapwood", "Build explains missing materials on the card")
	game.material_runtime.set_amount("scrapwood", 3)
	await settle(0.9)
	check(card.build_can_afford and is_instance_valid(card.get("build_shortage")) and not card.build_shortage.visible, "Getting enough wood updates the button without a page change")
	await show_build()
	await capture_responsive("build-panel-desktop-ready")
	root.size = Vector2i(1080,1920)
	await settle(1.2)
	game._navigation_shell()._select_skill("fight")
	await settle(1.2)
	await show_build()
	await capture_responsive("build-panel-portrait-ready")
	await check_melt_sand()
	game.material_runtime.set_amount("scrapwood", 3)
	game._navigation_shell()._select_skill("fight")
	await settle(1.2)
	root.size = Vector2i(1920,1080)
	await wait_layout()
	await show_build()
	card = game.action_cards["fight:duel-fence-post"]
	var xp: int = game.skills.build.xp
	var fight_xp: int = game.skills.fight.xp
	await build_click_with_transition(card.build_button_panel.get_global_rect().get_center())
	await settle(0.8)
	check(game.built_modules.get("fight:duel-fence-post", false), "Build click persists built state")
	check(game.material_runtime.amount("scrapwood") == 0.0, "Build spends exactly three scrapwood")
	check(game.skills.build.xp == xp + 60, "Build grants expected Building XP once")
	check(game.skills.fight.xp == fight_xp, "Build does not grant Fighting XP")
	check(game.running_action_id == "", "Build click does not start training")
	await show_build()
	await capture_responsive("build-panel-built")
	card = game.action_cards["fight:duel-fence-post"]
	check(not is_instance_valid(card.get("build_overlay")), "Finished module removes construction overlay")
	check(card.stat_row.is_visible_in_tree(), "Finished module restores stat controls")
	await physical_press(card.art_panel.get_global_rect().get_center(), 0.05)
	await settle(0.3)
	check(game.running_action_id == "duel-fence-post", "Built module starts via normal activity UI")
	check(game.material_runtime.amount("scrapwood") == 0.0, "Starting built module never charges again")
	print("BUILD_PANEL_REFRESH failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func check_melt_sand() -> void:
	game.material_runtime.set_amount("scrapwood", 11.5)
	game.material_runtime.set_amount("softwood", 6)
	game.material_runtime.set_amount("sand", 20)
	game._navigation_shell()._select_skill("build")
	await settle(1.2)
	await game._skill_detail_surface()._scroll_to_activity_card("melt-sand", false, true)
	await settle(0.8)
	var key := "build:melt-sand"
	var card: Dictionary = game.action_cards.get(key, {})
	check(is_instance_valid(card.get("build_button_panel")), "Melt Sand construction card mounted")
	if not is_instance_valid(card.get("build_button_panel")): return
	check(not card.production_stage.is_visible_in_tree(), "Boards cover Gather Sand shortcut")
	# This side of the button used to pass through to Gather Sand.
	var button: Rect2 = card.build_button_panel.get_global_rect()
	var point := Vector2(button.position.x + 44, button.get_center().y)
	var xp: int = game.skills.build.xp
	await click(point, true)
	check(is_instance_valid(card.get("build_shortage")) and card.build_shortage.text == "Need 0.5 Scrapwood", "Show only the shortage")
	check(game.material_runtime.amount("softwood") == 6 and game.material_runtime.amount("scrapwood") == 11.5 and game.skills.build.xp == xp, "Short payment spends nothing")
	await capture_responsive("melt-sand-short")
	game.material_runtime.set_amount("scrapwood", 12)
	game.material_runtime.set_amount("softwood", 5.5)
	await click(point, true)
	check(card.build_shortage.text == "Need 1 Softwood", "A partial log never reads as zero missing")
	check(game.material_runtime.amount("scrapwood") == 12, "Checking the second material does not consume the first")
	game.material_runtime.set_amount("softwood", 6)
	await settle(0.9)
	check(card.build_can_afford, "Melt Sand becomes affordable")
	var start := InputEventScreenTouch.new()
	start.position = point
	start.pressed = true
	root.push_input(start, true)
	await settle(0.05)
	var interrupted := InputEventScreenTouch.new()
	interrupted.position = point
	interrupted.canceled = true
	root.push_input(interrupted, true)
	await settle(0.15)
	check(game._skill_detail_surface().action_card_press_key.is_empty(), "Cancellation releases the Build press")
	check(not game.built_modules.get(key, false) and game.material_runtime.amount("scrapwood") == 12 and game.material_runtime.amount("softwood") == 6, "Cancelled Build spends nothing")
	# A scroll starting on the button must not spend the materials.
	root.push_input(start.duplicate(), true)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(0, -60)
	drag.position = point + drag.relative
	root.push_input(drag, true)
	var release := InputEventScreenTouch.new()
	release.position = drag.position
	root.push_input(release, true)
	await settle(0.4)
	check(not game.built_modules.get(key, false) and game.material_runtime.amount("scrapwood") == 12, "Dragging on Build never buys it")
	point = card.build_button_panel.get_global_rect().get_center()
	await capture_responsive("melt-sand-ready")
	for tap in range(2):
		for down in [true, false]:
			var event := InputEventScreenTouch.new()
			event.position = point
			event.pressed = down
			root.push_input(event, true)
			if down and tap == 0:
				var motion := InputEventMouseMotion.new()
				motion.global_position = point + Vector2(300, 0)
				motion.position = motion.global_position
				root.push_input(motion, true)
				var other := InputEventScreenTouch.new()
				other.index = 1
				other.position = point
				root.push_input(other, true)
				check(not game.built_modules.get(key, false), "A second finger cannot buy on release")
			await settle(0.05)
		if tap == 0:
			check(game.built_modules.get(key, false), "Mouse movement cannot cancel a finger tap on Build")
			check(card.production_stage.is_visible_in_tree() and not card.production_stage.input_hit.is_visible_in_tree(), "Revealing furnace ignores ingredient taps")
	await settle(0.8)
	check(game.built_modules.get(key, false) and game.skills.build.xp == xp + 480, "Double-tap builds the furnace once")
	check(game.material_runtime.amount("softwood") == 0 and game.material_runtime.amount("scrapwood") == 0, "Furnace charges both costs once")
	check(game.running_action_id.is_empty(), "Second tap during the reveal does not start production")
	card = game.action_cards.get(key, {})
	check(is_instance_valid(card.get("production_stage")) and card.production_stage.input_hit.is_visible_in_tree(), "Built furnace restores production controls")
	await capture_responsive("melt-sand-built")

func show_build() -> void:
	for index in range(game.desktop_layout.columns.size()):
		if game.desktop_layout.columns[index].skill_id == "fight": game.desktop_layout.focus_column(index); break
	await game._skill_detail_surface()._scroll_to_activity_card("duel-fence-post", true, true)
	await settle(0.7)
	check(game.action_cards.has("fight:duel-fence-post"), "Production construction card mounted")

func build_click_with_transition(point: Vector2) -> void:
	for down in [true, false]:
		var state_event := InputEventMouseButton.new()
		state_event.position = Vector2(-100, -100)
		state_event.global_position = state_event.position
		state_event.button_index = MOUSE_BUTTON_LEFT
		state_event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		state_event.pressed = down
		Input.parse_input_event(state_event)
		var event := state_event.duplicate() as InputEventMouseButton
		event.position = point
		event.global_position = point
		root.push_input(event, true)
		await settle(0.04 if down else 0.1)
	await capture_responsive("build-panel-transition")
