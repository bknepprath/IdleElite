extends "res://scripts/tests/barrier_work.gd"

func review_pool() -> void:
	# Leave source/target production scenes intact; fixtures only establish access and work.
	var projects = game._project_runtime()
	var runtime = game._activity_unlock_runtime()
	for skill in game.skills:
		game.skills[skill].xp = SkillState.xp_for_level(100)
		SkillState.recalculate_level(game, skill, false)
	for skill in game.skills: game.material_runtime.wisdom_by_skill[skill] = 1000
	game.material_runtime.wisdom_by_skill.fishing = 150
	var examples := [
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
			for step in entry.project.steps:
				# Legacy waterwheel saves store clearance on the production counter.
				if step.has("production_counter"):
					var counter := str(step.production_counter)
					var production = game._production_runtime()
					production.state[counter] = maxi(int(production.state.get(counter, 0)), int(step.target))
				else:
					row[str(step.id)] = int(step.target)
			if not (entry.project.get("cost", {}) as Dictionary).is_empty(): row.materials = 1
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
		await capture_responsive("materials-" + material + "-" + owner)
		check(panel.bar.value > 0 and panel.bar.value < 100.0, "Legacy partial work is visible")
		if material in ["iron", "silver"]:
			var before_stage: int = panel.damage_state
			for step in action.unlock_project.steps: projects.work[pid][str(step.id)] = int(step.target * 0.72)
			projects.changed.emit(pid)
			await settle(0.12)
			await capture_responsive("materials-" + material + "-cracking")
			check(panel.damage_state > before_stage and not panel.fracture.chips.is_empty(), "Damage emits bounded falling chips")
			await settle(0.75)
			await capture_responsive("materials-" + material + "-settled")
			check(panel.fracture.chips.is_empty() and not panel.fracture.is_processing(), "Chip effect stops and releases state")
		if material == "obsidian":
			root.size = Vector2i(1080,1920)
			await settle(1.5)
			game._navigation_shell()._select_skill(owner)
			await wait_layout()
			await show_project(owner, pid)
			await capture_responsive("materials-obsidian-portrait")

func review_wrap_hands() -> void:
	game._navigation_shell()._select_skill("fight")
	await wait_layout()
	await game._skill_detail_surface()._scroll_to_activity_card("wrap-hands", true, true)
	await settle(1)
	await capture_responsive("wrap-hands-revised")
