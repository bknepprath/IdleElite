extends "res://scripts/tests/full_width_barriers.gd"

func check_no_tap_labels(panel: Control, owner: String) -> void:
	for label in panel.find_children("*", "Label", true, false):
		check(not label.text.to_lower().begins_with("tap to"), "No tap labels on " + owner)


func review_materials() -> void:
	var projects = game._project_runtime()
	var runtime = game._activity_unlock_runtime()
	var action: Dictionary = game._action_data("build", "repair-small-shack")
	var pid := str(action.unlock_project.id)
	check(not runtime._has_cross_skill_lock("build", action), "Repair Small Shack pays Woodcutting XP but blocks the next Building lock")
	check(runtime._has_cross_skill_lock("build", game._action_data("build", "study-blueprint")), "Actual multi-skill level gates stay independent")
	var rat: Dictionary = game._action_data("fishing", "fight-rat-king")
	check(rat.seconds == 11 and rat.mastery_xp_per_completion == 1, "Rat King medal cadence")
	check(rat.xp_rewards.fishing == 6 and rat.xp_rewards.fight == 27, "Rat King XP split")
	var actions = game._action_runtime()
	var old_rat := rat.duplicate(true)
	old_rat.seconds = 12
	actions.invalidate_stat_cache()
	var old_cycle: float = actions._action_cycle_seconds("fishing", old_rat)
	actions.invalidate_stat_cache()
	var cycle: float = actions._action_cycle_seconds("fishing", rat)
	check(absf(old_cycle / cycle - 1.09) < 0.01, "Rat King runtime medal speed")
	print("RAT KING ", old_cycle, " -> ", cycle)
	var legacy := {}
	for step in action.unlock_project.steps:
		legacy[str(step.id)] = floori(step.target * 0.5)
	projects.restore({"activity_projects":{"work":{pid:legacy}, "target_multipliers":projects.target_multipliers}})
	for definition in projects.definitions.values():
		var label: String = definition.action.name
		var font: Font = game.app_bold_font
		var rows := font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, 604, 60)
		check(rows.y <= 2 * font.get_height(60) + 2, "Two-line title: " + label)
	var before: float = projects.fraction(action)
	for skill in game.actions_by_skill:
		for entry in game.actions_by_skill[skill]:
			check(not entry.has("unlock_drop") and not entry.has("skill_unlock_drop") and not entry.has("seasonal_unlock_drop"), "No barrier loot")
	game._action_runtime()._grant_offline_action_completion("build", "patch-fence", game._action_data("build", "patch-fence"))
	check(is_equal_approx(before, projects.fraction(action)), "Ordinary activities never clear a barrier")
	check(before > 0 and before < 1, "Old partial credit")
	check(projects.hit_seconds(30) < projects.hit_seconds(10) and projects.hit_units(action, 30) > projects.hit_units(action, 10), "Both speed and strength grow")
	projects.toggle_barrier(pid)
	projects.advance_barrier(1.2)
	projects.pause_barrier()
	var after: float = projects.fraction(action)
	var saved: Dictionary = projects.for_save()
	projects.restore({"activity_projects":saved})
	check(after > before and is_equal_approx(after, projects.fraction(action)) and not projects.regresses(saved, projects.for_save()), "Save round trip")
	game._audio_director().music_muted = true
	game._audio_director().sfx_muted = true
	game._audio_director()._apply_audio_bus_volumes()
	AudioServer.set_bus_mute(0, true)
	check(AudioServer.is_bus_mute(0), "Preview muted")
	var expected_sides := RandomNumberGenerator.new()
	expected_sides.seed = 123
	projects.side_rng.seed = expected_sides.seed
	var sides := {}
	for attempt in 12:
		projects.toggle_barrier(pid)
		var right := expected_sides.randi_range(0, 1) == 1
		sides[right] = true
		check(projects.active_id == pid and projects.worker_on_right(pid) == right, "Draw a new side on every start")
		projects.pause_barrier()
		check(projects.worker_on_right(pid) == right and projects.side_rng.state == expected_sides.state, "Reading and pausing do not reroll")
	check(sides.size() == 2, "Both sides possible")
	for example in [["build", "repair-small-shack", 7], ["woodcutting","fell-skinny-pine",15], ["fight","outmuscle-angry-wheelbarrow",9], ["thieving","crack-snack-safe",22], ["fishing","chum-line",65]]:
		var owner: String = example[0]
		var aid: String = example[1]
		action = game._action_data(owner, aid)
		pid = str(action.unlock_project.id)
		var rolled: bool = projects.worker_on_right(pid)
		check(projects.worker_on_right(pid) == rolled, "Remount keeps the same worker side")
		for skill in game.skills:
			game.skills[skill].xp = SkillState.xp_for_level(example[2] if skill == owner else 100)
			SkillState.recalculate_level(game, skill, false)
			game.material_runtime.wisdom_by_skill[skill] = 1000
		for entry in projects.definitions.values():
			projects.work[str(entry.project.id)] = {projects.CREDIT:projects.FULL}
		for a in game.actions_by_skill[owner]:
			if int(a.unlock) < int(action.unlock): runtime._mark_action_manually_unlocked(owner, str(a.id))
		projects.work[pid] = {}
		runtime.manual_activity_unlocks.erase(game._action_key(owner, aid))
		game.built_modules.erase(game._action_key(owner, aid))
		root.size = Vector2i(1920,1080) if owner == "thieving" else Vector2i(1080,1920)
		if owner == "fishing": game.fishing_runtime.fish_currency = 856.237
		game.selected_skill_id = owner
		game.desktop_layout.rotate_slots(owner)
		await game._navigation_shell()._render_screen()
		await settle(1.1)
		var plan: Array = game._skill_detail_surface().detail_lazy_plan
		check(not plan.is_empty() and plan.back().track_id == "project:" + pid, "Barrier ends " + owner)
		for row in plan:
			check(not row.get("method_ids", []).has(aid), "Hidden fishing method " + aid)
			check(row.kind != "project" or row == plan.back(), "Only first barrier " + owner)
		var panel = await show_project(owner, pid)
		check(is_instance_valid(panel), "Mounted " + owner)
		if not is_instance_valid(panel):
			print("PLAN ", game._skill_detail_surface().detail_lazy_plan.map(func(e): return e.track_id))
			continue
		if owner == "thieving":
			var scroll = game._skill_detail_surface().detail_actions_scroll
			scroll.scroll_to_vertical(scroll.scroll_vertical + 420, 0.0)
			await settle(0.4)
		check((panel.worker.scale.x < 0) == projects.worker_on_right(pid), "Worker faces the barrier")
		for element in [panel.fracture, panel.title, panel.bar]:
			check(is_equal_approx(element.get_rect().get_center().x, panel.size.x * 0.5), "Centered barrier " + owner)
		var ground: float = panel.worker.position.y + 199.0 * panel.worker.scale.y
		check(ground > panel.fracture.position.y + panel.size.y * 0.5 and ground < panel.size.y, "Worker stands on foreground ground line")
		if owner == "fishing":
			check(panel.hint.visible, "Long jobs suggest training")
		check(panel.percentage.text == "0%", "Percentage only " + owner)
		var worker = panel.worker
		check(not worker.visible and worker.self_modulate.a == 0.0, "Idle barrier has no worker " + owner)
		check(panel.tap.get_rect().is_equal_approx(Rect2(Vector2.ZERO, panel.size)), "Whole barrier remains tappable " + owner)
		check_no_tap_labels(panel, owner)
		var wood := owner == "woodcutting"
		if DisplayServer.get_name() != "headless":
			var expected := Vector2(600,600) if wood else Vector2(1800,1200)
			check(worker.sheet != null and worker.sheet.get_size() == expected, "Worker sheet " + owner)
		# Confirm the pre-contact pose and the rebound both survive at high skill.
		for level in range(1, 100):
			var interval: float = projects.hit_seconds(level)
			var poses := {}
			for tick in range(ceili(interval * 30.0)):
				var age := tick / 30.0
				poses[worker._pose(age / interval, age)] = true
			check(poses.size() == (4 if wood else 6), "Full loop %s at %d" % [owner, level])
			check(worker._pose(0.98, interval * 0.98) != worker._pose(0.02, interval * 0.02), "Contact " + owner)
		print("PANEL ", owner, " ", panel.get_global_rect(), " ", panel.percentage.text)
		await capture_responsive("barrier-" + owner + "-before")
		await click_without_settle(panel.tap.get_global_rect().get_center())
		await settle(0.08)
		check(projects.active_id == pid, "Tap starts " + owner)
		if projects.active_id != pid: continue
		check_no_tap_labels(panel, owner)
		check(worker.visible and worker.self_modulate.a > 0.0 and worker.self_modulate.a < 1.0, "Worker fades in " + owner)
		var side := 1.0 if projects.worker_on_right(pid) else -1.0
		check(-worker.scale.x * worker.slide * side > 0, "Enters from assigned side " + owner)
		await capture_responsive("barrier-" + owner + "-entering")
		for frame in range(240):
			if projects.phase >= 0.74 or projects.fraction(action) > 0: break
			await process_frame
		check(worker.slide == 0.0 and worker.self_modulate.a == 1.0, "Reaches work position " + owner)
		await capture_responsive("barrier-" + owner + "-windup")
		for frame in range(240):
			if projects.fraction(action) > 0: break
			await process_frame
		await capture_responsive("barrier-" + owner + "-hit")
		await settle(0.30)
		await capture_responsive("barrier-" + owner + "-settled")
		await click_without_settle(panel.tap.get_global_rect().get_center())
		await settle(0.08)
		check(projects.active_id.is_empty(), "Pause " + owner)
		var paused_credit: float = projects.fraction(action)
		check(worker.visible and worker.self_modulate.a > 0.0 and worker.self_modulate.a < 1.0, "Worker fades out " + owner)
		check(-worker.scale.x * worker.slide * side > 0, "Leaves to assigned side " + owner)
		await capture_responsive("barrier-" + owner + "-leaving")
		await settle(0.22)
		check(not worker.visible and worker.self_modulate.a == 0.0, "Paused barrier has no worker " + owner)
		check(paused_credit > 0 and projects.fraction(action) == paused_credit, "Paused progress retained " + owner)
		check_no_tap_labels(panel, owner)
		await capture_responsive("barrier-" + owner + "-paused")
		check(panel.percentage.text.ends_with("%") and not panel.percentage.text.contains(":"), "No countdown " + owner)
		if owner == "build":
			var point: Vector2 = panel.tap.get_global_rect().get_center()
			await click_without_settle(point)
			await settle(0.28)
			await click_without_settle(point)
			await settle(0.06)
			var retreat: float = worker.presence
			await click_without_settle(point)
			check(retreat > 0.0 and retreat < 1.0 and worker.visible, "Restart during exit without disappearing")
			await settle(0.34)
			check(panel.on_right == projects.worker_on_right(pid), "React to a new side during exit")
			check(projects.active_id == pid and worker.presence == 1.0, "Quick restart finishes in place")
			await click_without_settle(point)
			await settle(0.3)
			check(not worker.visible and projects.fraction(action) == paused_credit, "Interrupted swings give no extra credit")
			for percent in [50, 99]:
				projects.work[pid][projects.CREDIT] = roundi(projects.FULL * percent / 100.0)
				panel.sync()
				await process_frame
				check(panel.percentage.text == "%d%%" % floori(panel.bar.value), "Percentage tracks fill")
				if panel.fill_motion.is_running(): await panel.fill_motion.finished
				check(panel.percentage.text == "%d%%" % percent, "Percentage settles with fill")
				# CleanProgressBar skips updates smaller than 0.001 percentage points.
				check(absf(panel.bar.value - percent) <= 0.001, "Fill reaches %d%%" % percent)
				await capture_responsive("barrier-build-%d" % percent)
		projects.work[pid][projects.CREDIT] = projects.FULL - 1
		# Check both user preferences and an under-level Fishing barrier.
		game.auto_unlock_lockpads_enabled = owner != "woodcutting"
		var barrier_bounds: Rect2 = panel.get_global_rect()
		projects.toggle_barrier(pid)
		projects.advance_barrier(2.0)
		check(projects.complete(action) and projects.active_id.is_empty(), "Clear " + owner)
		await settle(0.43)
		var expect_open: bool = game.auto_unlock_lockpads_enabled and runtime._can_unlock_action(owner, action)
		check(runtime._is_action_unlocked(owner, action) == expect_open, "Ready immediately, respecting auto unlock and requirements " + owner)
		check(not runtime.pending_readiness_action_ids(owner).has(aid) or not expect_open, "No duplicate lock ceremony " + owner)
		var debris = _live_debris()
		check(is_instance_valid(debris), "Fragments escape the card and its scroll mask " + owner)
		if is_instance_valid(debris):
			check(debris.pieces.size() == 15, "Complete break " + owner)
			for i in range(6):
				var shard = debris.pieces[i].node
				check(not Geometry2D.triangulate_polygon(shard.rim).is_empty(), "Solid outline %s %d" % [owner, i])
				check(not Geometry2D.triangulate_polygon(shard.points).is_empty(), "Intact face %s %d" % [owner, i])
		await settle(0.27)
		if is_instance_valid(debris):
			var falling = debris.pieces[3]
			check(falling.node.global_position.y > barrier_bounds.end.y, "Falls past the bottom of the card " + owner)
			check(falling.node.position.y > falling.start.y + falling.velocity.y * debris.elapsed, "Gravity " + owner)
		else:
			check(false, "Fragments survive the activity handoff " + owner)
		if owner == "build": await capture_responsive("barrier-build-reveal")
		await settle(0.56)
		if owner == "build": await capture_responsive("barrier-build-open")
		check(not is_instance_valid(_live_debris()), "Fragments are freed after landing " + owner)
		check(not is_instance_valid(panel) or panel.handoff_started, "Reveal " + owner)

func _live_debris():
	for child in game.get_children():
		if child.get_script() == preload("res://scripts/ui/project_break.gd"):
			return child
	return null

func review_pool() -> void:
	pass
