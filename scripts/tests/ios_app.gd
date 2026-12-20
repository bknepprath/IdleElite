extends "res://scripts/tests/first_session_input.gd"
## The parts of the game that differ on the iPhone, run on a computer.
## ./run-godot-safe.sh --headless --path . --script res://scripts/tests/ios_app.gd

const IosConfig = preload("res://scripts/platform/ios_config.gd")
const IosTextFilter = preload("res://scripts/platform/ios_text_filter.gd")
const ChatState = preload("res://scripts/online/chat_state.gd")
const LeaderboardProfile = preload("res://scripts/leaderboard/profile.gd")
const TOP_INSET := 124
const BOTTOM_INSET := 68
## Older phones refuse a larger texture and draw nothing.
const MAX_TEXTURE_SIDE := 4096

func _run() -> void:
	create_timer(170).timeout.connect(func(): quit(1))
	OS.set_environment(IosConfig.FORCE_ENV, "1")
	OS.set_environment("IDLE_ELITE_SAFE_AREA_INSETS", "%d,%d" % [TOP_INSET, BOTTOM_INSET])
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "120")
	_check_filter()
	_check_texture_sizes()
	await _start_game()
	_check_safe_area()
	await _check_settings()
	await _check_privacy()
	_check_failed_login()
	_check_store_rules()
	await _check_chat_after_reset()
	print("ios-app failures=", failures)
	quit(0 if failures.is_empty() else 1)

func _check_filter() -> void:
	for text in ["shit", "you FUCKING noob", "SHIT!", "xXniggerXx"]:
		check(ChatState.sanitize_message(text, 200, []).contains("*"), "Chat masks " + text)
	for text in ["Dickens grew grapes in Scunthorpe", "class assassin", "cumulative spice raccoon"]:
		check(IosTextFilter.masked(text) == text, "Chat leaves alone: " + text)
	check(LeaderboardProfile.sanitize_display_name("Fuck You", 20).contains("*"), "Usernames are filtered")

func _check_texture_sizes() -> void:
	var preset := ConfigFile.new()
	preset.load("res://export_presets.cfg")
	var excluded := PackedStringArray()
	for section in preset.get_sections():
		if preset.get_value(section, "name", "") == "iOS App Store":
			excluded = str(preset.get_value(section, "exclude_filter", "")).split(",", false)
	check(not excluded.is_empty(), "The iOS App Store preset exists")
	var checked := 0
	for path in _files_under("res://assets"):
		var file := path.trim_prefix("res://")
		if not path.ends_with(".png") or Array(excluded).any(func(filter): return file.matchn(filter.strip_edges())): continue
		var reader := FileAccess.open(path, FileAccess.READ)
		reader.big_endian = true
		reader.seek(16) # PNG header: width, then height.
		var side := maxi(reader.get_32(), reader.get_32())
		var import_settings := ConfigFile.new()
		if import_settings.load(path + ".import") == OK and int(import_settings.get_value("params", "process/size_limit", 0)) > 0:
			side = mini(side, int(import_settings.get_value("params", "process/size_limit", 0)))
		checked += 1
		check(side <= MAX_TEXTURE_SIDE, "%s is %d pixels on one side; older phones stop at %d" % [file, side, MAX_TEXTURE_SIDE])
	check(checked > 300, "Texture sizes were read (%d)" % checked)

func _files_under(folder: String) -> PackedStringArray:
	var files := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		files.append(folder.path_join(file))
	for child in DirAccess.get_directories_at(folder):
		files.append_array(_files_under(folder.path_join(child)))
	return files

func _start_game() -> void:
	root.size = Vector2i(1080, 2340)
	check(ProjectSettings.get_setting("application/run/main_scene.ios", "") == "res://scenes/main_ios.tscn", "The iPhone starts its own scene")
	var shell: Node = load("res://scenes/main_ios.tscn").instantiate()
	root.add_child(shell)
	game = shell.game_viewport.get_child(0)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for i in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active:
			break
	await settle(1.0)
	await _check_settings_before_playing()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	await settle(1.0)

## App Review opens Settings before it plays. The tutorial must not hold its buttons back.
func _check_settings_before_playing() -> void:
	var onboarding = game._onboarding_runtime()
	var account = game._profile_chat_overlay_surface()
	var privacy = game._settings_surface().privacy()
	check(onboarding.tutorial_active, "A new player starts in the tutorial")
	await _tap(game.settings_tab)
	await settle(0.6)
	await _tap(_button_named(game, "Account"))
	check(account._profile_overlay_visible(), "A new player can open Account")
	await _tap(game.settings_tab)
	check(not account._profile_overlay_visible() and game.current_screen == "settings", "A tap beside Account closes Account, not Settings")
	await _tap(_button_named(game, "Privacy & chat"))
	check(privacy.visible(), "A new player can open Privacy & chat")
	privacy.close()
	await settle()
	await _tap(game.settings_tab)
	await settle(0.6)
	check(game.current_screen == "skill" and onboarding.tutorial_active, "Closing Settings goes back to the tutorial")
	await _tap(game._tutorial_overlay_surface()._tutorial_target_control())
	check(not game.running_action_id.is_empty() and not onboarding.tutorial_active, "The tutorial still starts the first activity")
	game.running_skill_id = ""
	game.running_action_id = ""

func _check_safe_area() -> void:
	var shell := get_first_node_in_group(&"ios_shell")
	var area: Rect2 = shell.game_container.get_global_rect()
	var unit: float = shell._canvas_units_per_pixel()
	check(is_equal_approx(area.position.y, ceilf(TOP_INSET * unit)), "The game starts below the camera cutout")
	check(is_equal_approx(area.end.y, shell.size.y - ceilf(BOTTOM_INSET * unit)), "The game ends above the home bar")
	check(game.get_viewport_rect().size.is_equal_approx(area.size), "The game is laid out for the safe area")

## Taps go through the shell, so this also proves that touches land where they should.
func _tap(control: Control) -> void:
	var shell := get_first_node_in_group(&"ios_shell")
	await click(shell.game_container.global_position + control.get_global_rect().get_center())

func _texts(parent: Node) -> PackedStringArray:
	var texts := PackedStringArray()
	for kind in ["Label", "Button"]:
		for control in parent.find_children("*", kind, true, false):
			if control.is_visible_in_tree() and not control.text.is_empty(): texts.append(control.text)
	return texts

func _button_named(parent: Node, text: String) -> Button:
	for button in parent.find_children("*", "Button", true, false):
		if button.text == text and button.is_visible_in_tree(): return button
	check(false, "There is a button called " + text)
	return null

func _check_settings() -> void:
	await _tap(game._navigation_shell().settings_tab if "settings_tab" in game._navigation_shell() else game.settings_tab)
	await settle(0.6)
	check(game.current_screen == "settings", "Settings opens by touch")
	var texts := _texts(game)
	check(texts.has("Privacy & chat"), "Settings offers Privacy & chat")
	check(texts.has("Ad Bonus") == IosConfig.ad_bonus_offered(), "Ad Bonus shows only with an ad unit")
	for text in texts:
		for other in ["Google Play", "Play Store", "Android"]:
			check(not text.contains(other), "Settings does not mention %s: %s" % [other, text])
	check(not game._online_runtime()._google_auth_available(), "No Google sign-in on the iPhone")

func _check_privacy() -> void:
	var online = game._online_runtime()
	var privacy = game._settings_surface().privacy()
	await _tap(_button_named(game, "Privacy & chat"))
	check(privacy.visible(), "Privacy & chat opens by touch")
	online.leaderboard_auth_refresh_token = ""
	await _tap(_button_named(privacy.overlay, "Delete account / data"))
	check("".join(_texts(privacy.overlay)).contains("You have no online account"), "Without an account there is nothing to delete")
	online.leaderboard_auth_refresh_token = "test"
	privacy.show_deletion()
	await settle()
	await _tap(_button_named(privacy.overlay, "Delete my account"))
	check(_texts(privacy.overlay).has("Are you sure?"), "Deleting asks first")
	await _tap(_button_named(privacy.overlay, "Cancel"))
	check(not privacy.visible() and online.leaderboard_auth_refresh_token == "test", "Cancel deletes nothing")
	online.leaderboard_auth_refresh_token = ""

## Reports and usernames need a login first. When it fails the player must hear about it
## and be able to try again.
func _check_failed_login() -> void:
	var online = game._online_runtime()
	online.report_chat_message("message", "Other")
	check(online.chat_send_status_message.begins_with("Report not sent"), "A report without a connection says so")
	check(online.chat_pending_report_after_auth.is_empty(), "A report that failed does not go out later")
	online.chat_pending_report_after_auth = ["message", "Other"]
	online.chat_send_status_message = "Sending report..."
	online._on_leaderboard_auth_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(online.chat_send_status_message.begins_with("Report not sent"), "A report says so when the login fails")
	check(online.chat_pending_report_after_auth.is_empty(), "The failed login drops the report")
	check(online._leaderboard_auth_retry_wait_seconds() > 0, "A failed login has a waiting time")
	online.report_chat_message("message", "Other")
	check(online._leaderboard_auth_retry_wait_seconds() == 0, "Reporting again tries the login at once")
	online.leaderboard_name_claim_in_flight = true
	online._on_leaderboard_auth_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(not online.leaderboard_name_claim_in_flight, "A failed login does not keep the username button busy")

## An iPhone has no Back button, so a chat page without its own would trap the player.
func _check_chat_after_reset() -> void:
	var page = game._profile_chat_overlay_surface()
	await _tap(game.settings_tab)
	await settle(0.6)
	for moment in ["before", "after"]:
		await _tap(page.chat_strip)
		check(page.chat_overlay_visible(), "Chat opens %s a Hard Reset" % moment)
		var back := _button_named(page.chat_overlay, "<")
		if back != null: await _tap(back)
		check(not page.chat_overlay_visible(), "Chat can be left %s a Hard Reset" % moment)
		if moment == "before":
			game._save_runtime().reset_data()
			await settle(2.0)

## Wording that App Review turns down.
func _check_store_rules() -> void:
	var skill_page = game._skill_detail_surface()
	# The sign at the end of each skill once everything is unlocked.
	var board: Control = skill_page._build_beta_notice_board(1000.0)
	for label in board.find_children("*", "Label", true, false):
		check(not label.text.containsn("beta"), "The game does not call itself a beta: " + label.text)
	board.free()
	for i in range(400):
		check(not skill_page._next_detail_pull_tip_text().contains("star"), "No tip asks for a rating")
