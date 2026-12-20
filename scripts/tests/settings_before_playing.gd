extends "res://scripts/tests/first_session_input.gd"
## A new player can use Settings before the first activity, on an upright phone and on a wide
## tablet. The tutorial used to take every tap on that page. The desktop layout has no Settings
## button until the first round has finished. ios_app.gd checks the same on the iPhone.
## ./run-godot-safe.sh --headless --path . --script res://scripts/tests/settings_before_playing.gd

class FakeGoogle extends RefCounted:
	func sign_in_with_client_id(_client_id: String) -> int:
		return OK

func _run() -> void:
	create_timer(170).timeout.connect(func(): quit(1))
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "160")
	for window in [Vector2i(1080, 1920), Vector2i(1920, 1080)]:
		await _start_new_player(window)
		await _check_settings("%d x %d: " % [window.x, window.y])
		game.queue_free()
		await settle()
	print("settings-before-playing failures=", failures)
	quit(0 if failures.is_empty() else 1)

func _start_new_player(window: Vector2i) -> void:
	root.size = window
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active:
			break
	await settle(1.0)
	if not game._onboarding_runtime().tutorial_active: # The first round has played already.
		game._save_runtime().reset_data()
		await settle(1.0)

func _check_settings(layout: String) -> void:
	var onboarding = game._onboarding_runtime()
	var online = game._online_runtime()
	var account = game._profile_chat_overlay_surface()
	var privacy = game._settings_surface().privacy()
	online.google_auth_plugin = FakeGoogle.new()
	online.google_auth_plugin_connected = true
	online.google_auth_status_message = ""
	check(onboarding.tutorial_active, layout + "A new player starts in the tutorial")
	await _tap(game.settings_tab)
	await settle(0.6)
	await _tap(_button_named("Account"))
	check(account._profile_overlay_visible(), layout + "A new player can open Account")
	await _tap(_button_named("Sign in with Google"))
	check(not online.google_auth_status_message.is_empty(), layout + "The Google button answers")
	await _tap(game.settings_tab)
	check(not account._profile_overlay_visible() and game.current_screen == "settings", layout + "A tap beside Account closes Account, not Settings")
	await _tap(_button_named("Privacy & chat"))
	check(privacy.visible(), layout + "A new player can open Privacy & chat")
	privacy.close()
	await settle()
	await _tap(game.settings_tab)
	await settle(0.6)
	check(game.current_screen == "skill" and onboarding.tutorial_active, layout + "Closing Settings goes back to the tutorial")
	await _tap(game._tutorial_overlay_surface()._tutorial_target_control())
	check(not game.running_action_id.is_empty() and not onboarding.tutorial_active, layout + "The tutorial still starts the first activity")

func _tap(control: Control) -> void:
	if control != null: await click(control.get_global_rect().get_center())

func _button_named(text: String) -> Button:
	for button in game.find_children("*", "Button", true, false):
		if button.text == text and button.is_visible_in_tree(): return button
	check(false, "There is a button called " + text)
	return null
