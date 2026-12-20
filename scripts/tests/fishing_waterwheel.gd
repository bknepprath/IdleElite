extends "res://scripts/tests/first_session_input.gd"


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	root.size = Vector2i(1080, 1920)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for frame in 1200:
		await process_frame
		if game.startup_initialized and game.save_restore_complete and not game._boot_warmup_runtime().active:
			break
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._test_state_runtime()._god_mode_max_skills_state()
	game._test_state_runtime()._god_mode_unlock_actions_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	game._navigation_shell()._select_skill("fishing")
	await settle(1.25)
	game.built_modules["build:melt-sand"] = true
	var wheel = game._production_runtime()
	wheel.state.wheel_built = true
	wheel.state.wheel_progress = 8
	wheel.state.wheel_clearance = 8
	game.material_runtime.set_amount("sand", 8)
	game.material_runtime.set_amount("glass", 0)
	game._activity_unlock_runtime()._finalize_manual_activity_unlock("fishing", "rocks", "test")
	await game._skill_detail_surface()._scroll_to_activity_card("rocks", false, true)
	await settle(0.8)
	var card: Dictionary = game._fishing_ui_surface()._fishing_method_card_for_action("fishing", "rocks")
	check(is_instance_valid(card.get("method_image_hit_control")), "Rocks must be mounted")
	if is_instance_valid(card.get("method_image_hit_control")):
		await check_hold(card.method_image_hit_control, wheel)
	await game._app_lifecycle_runtime().shutdown()
	game.queue_free()
	await process_frame
	print("FISHING_WATERWHEEL failures=", failures)
	quit(0 if failures.is_empty() else 1)


func check_hold(button: Control, wheel) -> void:
	await click(button.get_global_rect().get_center(), true)
	check(game.running_action_id == "rocks", "Start Rocks")
	check(wheel.enqueue("melt-sand"), "Prepay the first Waterwheel order")
	var bounds: Rect2 = game._skill_detail_surface().detail_actions_scroll.get_global_rect()
	var touch := InputEventScreenTouch.new()
	touch.position = Vector2(bounds.position.x + 20, bounds.get_center().y)
	touch.pressed = true
	root.push_input(touch, true)
	check(game._fishing_ui_surface()._fishing_detail_should_defer_action_process_for_scroll(), "Hold the Fishing list")
	# Drive the same frame loop with fixed deltas. No wall-clock delay or
	# machine-dependent race between lifting the finger and stopping Rocks.
	for frame in 180: game._process(1.0 / 30.0)
	check(game.deferred_action_process_seconds >= 5.99, "Fishing itself is deferred")
	check(game.material_runtime.amount("glass") == 1, "The first order finishes during the hold")
	check(wheel.enqueue("melt-sand"), "Prepay a second Waterwheel order")
	touch = touch.duplicate()
	touch.pressed = false
	root.push_input(touch, true)
	game._process(0.1)
	check(game.deferred_action_process_seconds < 5.99, "Fishing begins to catch up")
	check(is_equal_approx(wheel.order_progress(), 0.1 / game._action_data("build", "melt-sand").seconds), "Fishing catch-up never advances the wheel twice")
	await click(button.get_global_rect().get_center(), true)
	check(game.running_action_id.is_empty(), "Tap Rocks to stop")
	check(game.material_runtime.amount("glass") == 1, "Stopping Fishing preserves completed Glass")
	check(wheel.order_progress() > 0.0 and wheel.order_progress() < 0.5, "The second order keeps only its own progress")
