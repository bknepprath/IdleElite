extends "res://scripts/tests/first_session_input.gd"
const SkillState = preload("res://scripts/progression/skill_state.gd")
const Stage = preload("res://scripts/ui/blue_guy_chicken_brawl_stage.gd")

func _active_stages() -> Array[Node]:
	var found: Array[Node] = []
	for node in game.find_children("*", "Control", true, false):
		if node.get_script() == Stage and bool(node.get("active")): found.append(node)
	return found


func _start_chickens() -> Control:
	var actions = game._action_runtime()
	if not game.running_action_id.is_empty():
		actions._stop_running_action(game.running_skill_id, game.running_action_id)
	game._navigation_shell()._select_skill("fight")
	await settle(2.0)
	await game._skill_detail_surface()._scroll_to_activity_card("fight-chickens", false)
	await settle(1.0)
	check(actions._start_action("fight", "fight-chickens", true, false), "Chickens must start")
	await settle(1.0)
	var running := _active_stages()
	check(running.size() == 1, "One arena must run, found %d" % running.size())
	return running[0] if running.size() == 1 else null


# Late signals from a stopped arena must not reach the player's state.
func _check_stage_is_silent(stage: Control, reason: String) -> void:
	check(not stage.active and not stage.is_processing(), reason + ": arena must stop at once")
	var xp := int(game.skills.fight.xp)
	var stamina := SkillState.host_stamina_value("fight", game)
	var result: String = game.last_result
	var gear = game._fighting_runtime().gear
	var history: Dictionary = gear.for_save()
	for i in range(200): stage.punch_landed.emit(false)
	stage.knocked_out.emit()
	stage.chicken_killed.emit(5)
	stage.arena_enemy_defeated.emit(Vector2.ZERO)
	stage.arena_cleared.emit()
	check(gear.for_save() == history, reason + ": stopped arena cannot add KC or drops")
	check(int(game.skills.fight.xp) == xp, reason + ": late kill must not award XP")
	check(is_equal_approx(SkillState.host_stamina_value("fight", game), stamina), reason + ": late punches must not spend stamina")
	check(game.last_result == result, reason + ": late knockout must not show a message")


func _check_replaced_fights() -> void:
	var actions = game._action_runtime()
	var stage: Control = await _start_chickens()
	if stage == null: return
	# Pausing the tree still pauses the arena.
	paused = true
	var frozen: float = stage.elapsed_seconds
	await settle(0.5)
	check(is_equal_approx(stage.elapsed_seconds, frozen), "A paused tree must pause the arena")
	paused = false
	# The Fight page stays as it is, like a cached neighbour after a swipe.
	check(actions._start_action("thieving", "borrow-cookie-permanently", false, false), "Thieving must replace the fight")
	_check_stage_is_silent(stage, "Thieving")
	var xp := int(game.skills.fight.xp)
	var stamina := SkillState.host_stamina_value("fight", game)
	await settle(5.0)
	check(_active_stages().is_empty(), "No arena may run during Thieving")
	check(int(game.skills.fight.xp) == xp and SkillState.host_stamina_value("fight", game) >= stamina - 0.001, "Thieving must not drain Fighting")

	stage = await _start_chickens()
	if stage == null: return
	check(actions._start_action("fight", "fight-goblins", false, false), "Goblins must replace Chickens")
	_check_stage_is_silent(stage, "New arena")
	await settle(1.0)
	for node in _active_stages():
		check(str(node.get_meta("combat_action_id", "")) == "fight-goblins", "Only the new arena may run")

	stage = await _start_chickens()
	if stage == null: return
	check(actions._stop_running_action("fight", "fight-chickens"), "The fight must stop")
	_check_stage_is_silent(stage, "Stop")

	# A second swipe discards the page that was keeping the battle alive.
	stage = await _start_chickens()
	if stage == null: return
	for scrolled in [false, true]:
		if scrolled:
			await game._skill_detail_surface()._scroll_to_activity_card("fight-dragons", false)
			await settle(1.0)
		var xp_before := int(game.skills.fight.xp)
		for direction in [1, 1, -1, -1]:
			var previous: String = game.selected_skill_id
			await _swipe_page(direction)
			check(game.selected_skill_id != previous, "A swipe must turn the page")
			check(_active_stages().size() == 1, "Exactly one active fight while browsing")
			check(is_instance_valid(stage) and game._fighting_runtime().active_combat_stage == stage, "Keep the original fight while browsing")
			if game.selected_skill_id == "build": await settle(3.0)
		check(game.selected_skill_id == "fight" and int(game.skills.fight.xp) > xp_before, "Earn Fighting XP across two swipes and back")
		await game._skill_detail_surface()._scroll_to_activity_card("fight-chickens", false, true)
		await settle(1.0)
		var card: Dictionary = game.action_cards.get(game._action_key("fight", "fight-chickens"), {})
		check(is_instance_valid(stage) and stage.is_visible_in_tree() and card.get("blue_guy_chicken_stage") == stage, "Returning must show the same fight")
	await _swipe_page(1)
	await _swipe_page(1)
	actions._stop_running_action("fight", "fight-chickens")
	await settle(0.5)
	check(_active_stages().is_empty() and not is_instance_valid(game._fighting_runtime().active_combat_stage), "Stopping releases the kept arena")


func _swipe_page(direction: int) -> void:
	var start := Vector2(540 + 330 * direction, 1060)
	var finish := Vector2(540 - 330 * direction, 1060)
	var event := InputEventScreenTouch.new()
	event.position = start
	event.pressed = true
	root.push_input(event, true)
	await process_frame
	var previous := start
	for step in range(1, 24):
		var drag := InputEventScreenDrag.new()
		drag.position = start.lerp(finish, float(step) / 23.0)
		drag.relative = drag.position - previous
		drag.velocity = drag.relative * 60.0
		root.push_input(drag, true)
		previous = drag.position
		await process_frame
	event = InputEventScreenTouch.new()
	event.position = finish
	event.pressed = false
	root.push_input(event, true)
	await settle(1.5)


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	root.size = Vector2i(1080, 1920)
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	capture_dir = "res://.codex-tmp/six-minute-audit"
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "0")
	for i in range(1200):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active:
			break
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._test_state_runtime()._god_mode_max_skills_state()
	game._test_state_runtime()._god_mode_unlock_actions_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	game._navigation_shell()._select_skill("fight")
	await settle(2.0)
	for action_id in ["fight-chickens"]:
		await game._skill_detail_surface()._scroll_to_activity_card(action_id, false)
		await settle(1.0)
		var card: Dictionary = game.action_cards.get(game._action_key("fight",action_id),{})
		check(not card.is_empty(), "Combat card must mount: " + action_id)
		if card.is_empty():
			continue
		await capture(action_id+"-idle")
		var button: Control = card.get("button")
		check(button != null, "Combat start button must exist")
		if button == null:
			continue
		var point := button.get_global_rect().get_center()
		point.y = clampf(point.y, 450, 1250)
		await click(point, true)
		await settle(1.0)
		check(game.running_action_id == action_id, "Native combat start failed: " + action_id)
		var stage: Control = card.get("blue_guy_chicken_stage")
		var gear = game._fighting_runtime().gear
		var first_kills := int(gear.kills.get(action_id, 0))
		var xp_before := int(game.skills.fight.xp)
		for sample in range(1):
			await settle(10.0)
			await capture(action_id+"-sample-"+str(sample))
			print("COMBAT ",action_id," sample=",sample," xp_delta=",int(game.skills.fight.xp)-xp_before," active=",stage.get("active")," hp=",stage.get("hero_hp")," wave=",stage.get("wave_index")," enemies=",(stage.get("chickens") as Array).size())
		check(int(game.skills.fight.xp)>xp_before,"Combat must award XP: "+action_id)
		check(int(gear.kills.get(action_id, 0)) > first_kills, "Active arena updates its KC")
		if action_id == "fight-chickens":
			var hidden_xp := int(game.skills.fight.xp)
			var switched := false
			for nav in get_nodes_in_group("page_switch_buttons"):
				if nav.is_visible_in_tree() and str(nav.get_meta("page_switch_owner_skill_id", "")) == "fight" and str(nav.get_meta("page_switch_target_skill_id", "")) == "thieving":
					await click(nav.get_global_rect().get_center(), true)
					switched = true
					break
			check(switched, "Fixed page navigation must accept a native touch")
			await settle(1.0)
			var hidden_kills := int(gear.kills.get(action_id, 0))
			var prior_roll: int = gear.rng.state
			await settle(15.0)
			print("HIDDEN_KILLS ", int(gear.kills.get(action_id, 0)) - hidden_kills)
			check(game.selected_skill_id != "fight" and int(gear.kills.get(action_id, 0)) > hidden_kills and gear.rng.state != prior_roll, "Offscreen arena continues killing and rolling")
			print("COMBAT_HIDDEN xp_delta=", int(game.skills.fight.xp)-hidden_xp, " running=",game.running_action_id)
			check(int(game.skills.fight.xp)>hidden_xp,"Combat must keep progressing after leaving the skill page")
			game._navigation_shell()._select_skill("fight")
			await settle(2.0)
			await game._skill_detail_surface()._scroll_to_activity_card(action_id, false)
			await settle(1.0)
			var resumed: Dictionary = game.action_cards.get(game._action_key("fight",action_id),{})
			check(resumed.get("blue_guy_chicken_stage") == stage,"Returning must reuse the running battle")
			var active_stages := 0
			for node in game.find_children("*", "Control", true, false):
				if node.get_script() == stage.get_script() and bool(node.get("active")):
					active_stages += 1
			check(active_stages == 1,"Only one combat simulation may award rewards")
			game._navigation_shell()._select_skill("woodcutting")
			await settle(2.0)
			await game._skill_detail_surface()._scroll_to_activity_card("gather-fallen-branches", false)
			await settle(1.0)
			var wood_card: Dictionary = game.action_cards[game._action_key("woodcutting","gather-fallen-branches")]
			await click(wood_card.button.get_global_rect().get_center(),true)
			await settle(1.0)
			check(game.running_skill_id == "woodcutting","New activity must replace combat")
			var stopped_xp := int(game.skills.fight.xp)
			var prior_log: Dictionary = gear.for_save()
			await settle(10.0)
			check(gear.for_save() == prior_log, "No KC or drops after starting another activity")
			check(int(game.skills.fight.xp)==stopped_xp,"Stopped background fight must not award XP")
			check(_active_stages().is_empty(), "A replaced fight must leave no arena running")
			await _check_replaced_fights()
	print("ENDGAME failures=",failures)
	await game._app_lifecycle_runtime().shutdown()
	game.queue_free()
	await settle(0.5)
	quit(0 if failures.is_empty() else 1)
