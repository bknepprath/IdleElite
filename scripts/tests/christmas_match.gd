extends "res://scripts/tests/ham_feedback_capture.gd"

class WorkshopCalendar extends "res://scripts/seasonal/christmas.gd":
	var test_date := 20261213

	func today() -> int:
		return test_date


func click(point: Vector2, touch := false) -> void:
	for down in [true, false]:
		if touch:
			var finger := InputEventScreenTouch.new()
			finger.position = point
			finger.pressed = down
			root.push_input(finger, true)
		else:
			var mouse := InputEventMouseButton.new()
			mouse.position = point
			mouse.global_position = point
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = down
			root.push_input(mouse, true)
		await settle(0.06)
	await settle(0.3)


func check_wrapping(board) -> void:
	var colors := {}
	for tile in board.tiles:
		if tile.visible: colors[tile.get_child(0).paper] = true
	check(colors.size() == 5, "All five skill colors are present")
	var columns := 6 if board.puzzle.hard else 4
	var card: Dictionary = game.action_cards["build:" + board.puzzle.ACTION_ID]
	var backdrop: Control = card.bg
	var bounds: Rect2 = board.get_global_rect()
	check(backdrop.get_global_rect().is_equal_approx(bounds), "Cabinet covers the workshop")
	check(card.bg.aspect_mode == preload("res://scripts/ui/rounded_texture_rect.gd").ASPECT_HORIZONTAL_SLICE, "Stretch the middle without side bars")
	check(card.success.get_global_rect().end.x < bounds.end.x - 16, "Success stat fits the workshop")
	var shelf: Rect2 = board.shelves.get_global_rect()
	check(is_equal_approx(shelf.get_center().x, bounds.get_center().x), "Shelves stay centered")
	for i: int in board.puzzle.cards.size():
		var gift: Rect2 = board.tiles[i].get_global_rect()
		var left := shelf.position.x + shelf.size.x * (i % columns) / columns
		check(absf(gift.position.x - left) < 1.0 and absf(gift.size.x - shelf.size.x / columns) < 1.0, "Gift %d covers its part of the shelf" % i)


func verify_rebox(board, mode: String) -> void:
	check(board.second >= 0, "Mismatch on " + mode)
	if board.second < 0: return
	var a = board.tiles[board.first].get_child(0)
	var b = board.tiles[board.second].get_child(0)
	var paper = [a.paper, b.paper]
	await settle(0.35)
	await capture(mode + "-miss")
	while board.second >= 0: await process_frame
	check(a.returning_toy != null and b.returning_toy != null, "Both toys return")
	while a.age < 0.15: await process_frame
	await capture(mode + "-closing")
	await settle(0.45)
	check(board.first == -1 and a.returning_toy == null and b.returning_toy == null and a.icon == board.icons[0] and b.icon == board.icons[0], "Miss resets")
	check([a.paper, b.paper] == paper, "Wrapping survives a miss")
	await capture(mode + "-closed")


func verify_saved_lamps(lamp: Button, view: String) -> void:
	var event = game.christmas
	var in_building := view == "building"
	if not is_instance_valid(lamp) or not lamp.is_visible_in_tree():
		check(false, view + " must offer saved lamps")
		return
	var scroll = game._skill_detail_surface().detail_actions_scroll if in_building else game.content_scroll
	var start: int = scroll.scroll_vertical
	await capture(view + "-lamps")
	for skill in ["fight", "fishing"]:
		var before: int = game.skills[skill].xp
		while game._input_routing_shell()._modal_blocks_background_input(): await process_frame
		await click(lamp.get_global_rect().get_center(), true)
		var choice = game.find_child("Lamp_" + skill, true, false)
		if not is_instance_valid(choice):
			check(false, view + " must open the lamp picker")
			return
		check(not game.has_node(^"LampReward"), "Opening a lamp clears the previous XP burst")
		if skill == "fight": await capture(view + "-picker")
		check(absf(choice.get_global_rect().get_center().x - lamp.get_global_rect().get_center().x) < 1.0, "Picker stays in column")
		if in_building and skill == "fight":
			await double_click(choice.get_global_rect().get_center())
			check(game.running_action_id.is_empty(), "No activity starts underneath a rapid second click")
		else:
			await click(choice.get_global_rect().get_center(), true)
		check(game.skills[skill].xp == before + 150, "Redeem after event " + skill)
		check(event.lamps == (1 if skill == "fight" else 0), "Spend once per choice")
		await capture(view + ("-award" if skill == "fight" else "-final-award"))
		if skill == "fishing": await settle(1.2)
		if in_building:
			check(game.current_screen == "skill" and game.selected_skill_id == "build", "Claim stays in Building")
		check(is_instance_valid(scroll) and scroll.scroll_vertical == start, "Keep the same scroll position in " + view)
	check(not lamp.is_visible_in_tree() and event.lamps == 0, "Hide empty lamp row in " + view)
	await capture(view + "-spent")


func _run() -> void:
	create_timer(145).timeout.connect(func(): quit(1))
	OS.set_environment("IDLE_ELITE_DESKTOP", "0")
	ProjectSettings.set_setting("application/config/itch_browser", false)
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "170")
	AudioServer.set_bus_mute(0, true)
	capture_dir = OS.get_environment("IDLE_ELITE_ART_AUDIT_OUTPUT")
	if capture_dir.is_empty(): capture_dir = "res://outputs/verification/christmas"
	DirAccess.make_dir_recursive_absolute(capture_dir)
	root.borderless = true
	root.position = Vector2i.ZERO
	root.size = Vector2i(1080,1920)
	root.content_scale_size = Vector2i(1080,1920)
	game = load("res://scenes/main.tscn").instantiate()
	game.christmas = WorkshopCalendar.new()
	root.add_child(game)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for _frame in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active:
			break
	check(game.startup_initialized,"Production main scene must boot")
	game._audio_director().music_muted = true
	game._audio_director().sfx_muted = true
	game._audio_director()._apply_audio_bus_volumes()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	for skill in game.skill_defs:
		game.skills[skill.id] = {"xp":SkillState.xp_for_level(15),"level":15}
		for action in game.actions_by_skill[skill.id]:
			game._activity_unlock_runtime()._mark_action_manually_unlocked(skill.id,str(action.id))
			if MasteryState.action_has_mastery(game,action):
				game.mastery[str(skill.id)+":"+str(action.id)] = {"xp":MasteryState.xp_for_level(3),"level":3}
	game._test_state_runtime()._clear_activity_unlock_ceremony_test_state()
	game.activity_crit_seen = true
	game.activity_mega_crit_seen = true
	AchievementState.mark_completed_seen_ids(AchievementState.milestones(game,false),game._save_runtime().achievement_toast_seen_ids,[])
	game._achievement_toast_surface().achievement_toast_queue.clear()
	game._achievement_toast_surface().achievement_toast_queue_ids.clear()
	game._halloween_runtime().launch_greeting_claimed = true
	game._halloween_runtime().dismiss_launch_greeting()
	game._tutorial_overlay_surface()._dismiss_blocking_tip()
	game.desktop_layout.restore_preferences({})
	game.current_screen = "menu"
	game._navigation_shell()._render_screen()
	await settle(1.2)
	var build_tile: Control = game.skill_cards.build.button
	game.content_scroll.scroll_vertical += int(build_tile.get_global_rect().get_center().y - 950)
	await settle(0.6)
	await click(build_tile.get_global_rect().get_center(), true)
	await settle(1.2)
	check(game.current_screen == "skill" and game.selected_skill_id == "build", "Open Building from menu")

	check(AudioServer.is_bus_mute(0) or game._audio_director().music_muted and game._audio_director().sfx_muted, "Muted")
	var event = game.christmas
	check(event.first_day == 20261213 and event.last_day == 20261227, "Event schedule")
	check(not event.start(20261212) and not event.start(20261228), "Outside season")
	await game._skill_detail_surface()._scroll_to_activity_card(event.ACTION_ID, true, true)
	await settle(1.4)
	var board = game.find_child("ChristmasWorkshop", true, false)
	if not is_instance_valid(board) or not board.is_visible_in_tree():
		push_error("Board missing on " + game.current_screen)
		quit(1)
		return
	var inventory = game._halloween_runtime()
	inventory.candy = 0
	inventory.ever_earned = false
	inventory.auto_by_skill.clear()
	check(board.size.x <= 984 and board.get_global_rect().end.y < 1700, "Board fits phone")
	check(board.tiles.size() == 12, "Normal play only creates the twelve active gifts")
	print("Board bounds ", board.get_global_rect())
	check(board.mode_label.text == "Normal", "Mode names the visible normal board")
	check_wrapping(board)
	await capture("start")
	if not board.tiles[0].is_visible_in_tree():
		push_error("Workshop gifts are hidden")
		quit(1)
		return
	var xp: int = game.skills.build.xp
	await click(board.tiles[0].get_global_rect().get_center())
	check(game.running_action_id == event.ACTION_ID, "Gift tap starts Building")
	await capture("waiting")
	while board.first < 0: await process_frame
	await settle(0.30)
	await capture("opening")
	await settle(0.58)
	check(game.skills.build.xp > xp and event.searches > 0 and board.first == 0, "Training awards XP and reveals selected gift")
	var xp_popup = game.find_child("ActivityXpText", true, false)
	check(is_instance_valid(xp_popup) and xp_popup.get_child(0).text.ends_with(" XP") and xp_popup.get_global_rect().intersects(game._skill_detail_surface().detail_xp_bar.get_global_rect()), "XP is labeled over the XP bar")
	await capture("training")
	game._action_runtime()._stop_running_action("build", event.ACTION_ID, true)
	check(game.running_action_id.is_empty() and event.searches > 0, "Idle with a banked search")
	var miss: int = 1 if event.cards[1] != event.cards[0] else 2
	await click(board.tiles[0].get_global_rect().get_center())
	await click(board.tiles[miss].get_global_rect().get_center())
	check(game.running_action_id == event.ACTION_ID, "Banked search restarts packing")
	check(board.second == miss and inventory.candy == 0, "Miss reveals both without a reward")
	await verify_rebox(board, "normal")
	for i in 12:
		if event.solved(i): continue
		while event.searches == 0: await settle(0.1)
		if board.get_global_rect().position.y < 405 or board.get_global_rect().position.y > 460:
			await game._skill_detail_surface()._scroll_to_activity_card(event.ACTION_ID, true, true)
			await settle(0.5)
		var other: int = event.cards.rfind(event.cards[i])
		await click(board.tiles[i].get_global_rect().get_center(), true)
		check(board.first == i, "First gift registered " + str(i))
		if event.count() == 2: await capture("before-match")
		if event.count() == 5: await capture("last-pair")
		await click(board.tiles[other].get_global_rect().get_center(), true)
		check(event.solved(i), "Pair registered")
		if not event.solved(i): break
		check(event.match_pair(i, other, event.today()) == 0, "No duplicate")
		if event.count() == 3:
			check(board.candy.visible and board.status.text.ends_with("+1"), "Matches show one candy")
			await capture("pairs")
			await settle(0.36)
			await capture("collected")
			var order = event.cards.duplicate()
			var payload: Dictionary = game._save_runtime()._save_payload(game._unix_now())
			check(payload.halloween_2026.candy == 3, "Candy saved alongside matches")
			event.restore(JSON.parse_string(JSON.stringify(payload.christmas_2026)))
			event.start(event.today())
			check(order == event.cards and event.count() == 3, "Partial save survives reload")
		if event.count() == 6: await capture("lamp-earned")
	check(inventory.candy == 6 and event.earned == 6 and event.lamps == 1 and inventory.ever_earned, "Full payout")
	check(game.running_action_id != event.ACTION_ID, "Finished board stops training")
	check(not game._action_runtime()._start_action("build", event.ACTION_ID), "No stamina use on completed board")
	await settle(1.2)
	check(not board.candy.visible, "No running candy tally")
	await capture("complete")
	event.restore(event.for_save())
	event.start(event.today())
	check(event.lamps == 1, "Lamp saved")
	if event.lamps != 1:
		quit(1)
		return
	await click(board.lamp.get_global_rect().get_center(), true)
	await settle(0.2)
	await capture("lamp")
	var cancel = game.find_child("CancelLamp", true, false)
	await click(cancel.get_global_rect().get_center(), true)
	check(event.lamps == 1 and not event.picker_visible(), "Cancel keeps the lamp")
	# Simulated frames can advance faster than the tap-through guard on fast PCs.
	while game._input_routing_shell()._modal_blocks_background_input(): await process_frame
	await click(board.lamp.get_global_rect().get_center(), true)
	var pick = game.find_child("Lamp_woodcutting", true, false)
	if not is_instance_valid(pick):
		push_error("No lamp picker")
		quit(1)
		return
	var old: int = game.skills.woodcutting.xp
	await click(pick.get_global_rect().get_center())
	check(game.skills.woodcutting.xp == old + 150 and event.lamps == 0, "Chosen skill receives lamp")
	check(event.redeem(game, "fight") == 0, "Lamp cannot be spent twice")
	var reward := game.find_child("LampReward", true, false) as CanvasLayer
	check(is_instance_valid(reward), "Lamp burst appears")
	if is_instance_valid(reward):
		var burst := reward.get_child(0) as Control
		check(absf(burst.position.x - board.get_global_rect().get_center().x) < 1.0, "Lamp burst centers over the Workshop")
	await capture("awarded")
	await settle(1.2)
	check(game.find_child("LampReward", true, false) == null, "Lamp burst clears")
	check(board.next_board.visible and board.next_label.text == "Play Hard" and not board.stats.visible, "Spent shelf offers the remaining board")
	await capture("award-settled")
	for button in get_nodes_in_group("auto_eat_candy_toggle"):
		if button.skill_id != "build" or not button.is_visible_in_tree(): continue
		await click(button.get_global_rect().get_center(), true)
		check(inventory.candy == 5 and inventory.auto_by_skill.get("build", false), "Candy toggle consumes reward")
		await capture("auto-candy")
		await click(button.get_global_rect().get_center(), true)
		check(not inventory.auto_by_skill.get("build", false), "Candy toggle can be turned off")
		break
	check(inventory.candy == 5, "Candy control available in Building")
	await click(board.next_board.get_global_rect().get_center(), true)
	check(event.hard and event.cards.size() == 36, "Switch to hard")
	if event.hard:
		await settle(0.4)
		check(board.tiles.size() == 36 and board.tiles[35].visible, "Hard board shows all gifts")
		check(board.mode_label.text == "Hard", "Mode names the visible hard board")
		check_wrapping(board)
		await capture("hard")
		event.searches = 0
		await click(board.tiles[0].get_global_rect().get_center(), true)
		check(game.running_action_id == event.ACTION_ID, "Training restarts on Hard")
		while board.first < 0: await process_frame
		await settle(0.6)
		event.searches = 12
		await settle(0.1)
		await capture("hard-bank")
		var wrong := 1 if event.cards[1] != event.cards[0] else 2
		await click(board.tiles[wrong].get_global_rect().get_center(), true)
		await verify_rebox(board, "hard")
		await click(board.tiles[0].get_global_rect().get_center(), true)
		await click(board.tiles[event.cards.rfind(event.cards[0])].get_global_rect().get_center(), true)
		check(event.count() == 1, "Hard pair")
		await settle(0.5)
		var save = event.for_save()
		event.restore(JSON.parse_string(JSON.stringify(save)))
		check(event.hard and event.count() == 1, "Hard reload")
		await click(board.mode.get_global_rect().get_center(), true)
		check(not event.hard and event.count() == 6, "Normal preserved")
		await click(board.mode.get_global_rect().get_center(), true)
		check(event.hard and event.count() == 1, "Hard preserved")
		for i in 36:
			if event.solved(i): continue
			if board.get_global_rect().position.y < 405 or board.get_global_rect().position.y > 460:
				await game._skill_detail_surface()._scroll_to_activity_card(event.ACTION_ID, true, true)
				await settle(0.5)
			event.searches = 12
			await click(board.tiles[i].get_global_rect().get_center(), true)
			await click(board.tiles[event.cards.rfind(event.cards[i])].get_global_rect().get_center(), true)
		print("Hard rewards ", event.count(), " ", event.earned, " ", inventory.candy, " ", event.lamps)
		check(event.lamps == 2 and event.count() == 18 and event.earned == 18 and inventory.candy == 23, "Hard completion")
		check(game.running_action_id != event.ACTION_ID, "Hard completion stops training")
		await settle(0.6)
		await capture("hard-complete")
		await click(board.mode.get_global_rect().get_center(), true)
		check(not event.hard and event.count() == 6, "Return from hard completion")
		event.lamps = 0
		await process_frame
		await process_frame
		check(event.other_complete() and board.finished.visible and not board.stats.visible and not board.next_board.visible, "Both daily boards show a clear end")
	check(inventory.eat("woodcutting", false) >= 10 and inventory.candy == 22, "Candy is usable")
	event.restore(event.for_save())
	event.start(event.today())
	check(event.count() == 6, "Completed board survives reload")
	var snapshot := event.for_save() as Dictionary
	event.restore({})
	event.test_date = 20261213
	event.start(20261213)
	event.searches = 1
	event.match_pair(0, event.cards.rfind(event.cards[0]), 20261213)
	check(event.start(20261214) and event.count() == 0 and not event.start(20261213), "Rollover")
	var seen := {}
	for date in range(event.day, event.last_day + 1):
		event.start(date)
		board._daily_art(date)
		var daily := {}
		var seasonal := 0
		for id in event.cards:
			var art: Texture2D = board.icons[id]
			if daily.has(art): continue
			check(art != null and not art.resource_path.contains("blue-guy"), "No fighter sprites in gifts")
			daily[art] = true
			if art in board.holiday_icons: seasonal += 1
			elif art != null: seen[art] = true
		check(daily.size() == 6 and seasonal == 2, "Daily artwork mix " + str(date))
	check(seen.size() == 15, "All Idle Elite gifts rotate into play")
	event.restore(snapshot)
	event.lamps = 2
	event.test_date = 20261227
	event.start(event.test_date)
	var saved: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	await settle(1.2)
	var detail = game._skill_detail_surface()
	var link := detail.skill_swipe_page.find_child("BuildingLamp", true, false) as Button
	check(not is_instance_valid(link) or not link.is_visible_in_tree(), "No duplicate lamp button during Workshop")
	await capture("last-day")
	await click(board.lamp.get_global_rect().get_center(), true)
	check(event.picker_visible(), "Open a lamp just before midnight")
	var picker_at_midnight = event.picker
	event.test_date = 20261228
	await settle(1.6)
	check(event.picker_visible() and event.picker == picker_at_midnight and event.lamps == 2, "Keep open lamp choice at midnight")
	if event.picker_visible():
		await capture("midnight-picker")
		await click(game.find_child("CancelLamp", true, false).get_global_rect().get_center(), true)
	check(not event.picker_visible() and event.lamps == 2, "Cancel preserves both lamps after midnight")
	check(not is_instance_valid(board) or not board.is_visible_in_tree(), "Open Workshop vanishes at midnight")
	check(game._action_data("build", event.ACTION_ID).is_empty(), "No Workshop after midnight")
	await verify_saved_lamps(detail.skill_swipe_page.find_child("BuildingLamp", true, false), "building")
	game.selected_skill_id = "fight"
	game._navigation_shell()._render_screen()
	await settle(0.9)
	await game._skill_detail_surface()._scroll_to_activity_card("fight-chickens", true, true)
	await settle(0.8)
	var key: String = game._action_key("fight", "fight-chickens")
	if not game.action_cards.has(key):
		push_error("Combat card missing: " + str(game.action_cards.keys()))
		quit(1)
		return
	var card: Dictionary = game.action_cards[key]
	await click(card.button.get_global_rect().get_center(), true)
	var arena = card.blue_guy_chicken_stage
	await settle(1.5)
	check(game.running_action_id == "fight-chickens", "Combat starts")
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and arena.hero_attack_timer > 0: await process_frame
	await capture("combat")
	while Time.get_ticks_msec() < deadline and (arena.hero_attack_is_uppercut or arena.hero_attack_timer < 0.16): await process_frame
	await capture("punch")
	await settle(0.38)
	await capture("guard")
	game._action_runtime()._stop_running_action("fight", "fight-chickens")
	event.restore({})
	game.activity_data_catalog.load_action_data(game)
	check(game._action_data("build", event.ACTION_ID).is_empty(), "No Workshop on December 28")
	game._save_runtime()._load_game_core(JSON.parse_string(JSON.stringify(saved)))
	game._save_runtime()._apply_post_load_simulation()
	check(event.lamps == 2, "Both lamps restored after the season")
	game.selected_skill_id = "build"
	game._navigation_shell()._render_screen()
	await settle(1.2)
	check(game.find_child("ChristmasWorkshop", true, false) == null, "No retired Workshop on reload")
	check(not game._action_runtime()._start_action("build", event.ACTION_ID), "Expired activity blocked")
	var tab: Button = game._navigation_shell().inventory_tab
	await click(tab.get_global_rect().get_center(), true)
	await settle(.8)
	await verify_saved_lamps(game.content_scroll.find_child("InventoryLamp", true, false), "inventory")
	event.sync_expiry(game)
	check(game.running_action_id != event.ACTION_ID and game._action_data("build", event.ACTION_ID).is_empty(), "Expired workshop retires")
	check(inventory.candy == 22, "Candy survives expiry")
	print("Christmas checks ", failures)
	await game._app_lifecycle_runtime().shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
