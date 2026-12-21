extends "res://scripts/tests/first_session_input.gd"
## No skill page shows more than two plain activities in a row, and every living scene is
## complete: pictures, words and prices that fit. docs/living-scenes.md explains the rule.
## ./run-godot-safe.sh --headless --path . --script res://scripts/tests/scene_rule.gd

const SceneStage = preload("res://scripts/scenes/scene_stage.gd")
const LONGEST := 2
# Players are still learning the card, so the first three levels may show three.
const LEARNING_LEVEL := 3
const NEW_TOP_LEVEL := 82
# Somebody who just arrived and bought nothing still finishes a goal within this time.
const LONGEST_GOAL_MINUTES := 35.0
# One of three upgrade buttons on the narrowest card, without its border.
const BUTTON_ROOM := 278.0

# A script error stops a check without a failure. This count notices it.
var checked := 0

func _run() -> void:
	create_timer(170).timeout.connect(func(): quit(1))
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "160")
	root.size = Vector2i(1080, 1920)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active: break
	check(game.startup_initialized, "The game starts")
	_unlock_everything()
	for skill: String in game.actions_by_skill: _check_page(skill)
	check(checked == game.actions_by_skill.size(), "Every page was checked to its end")
	checked = 0
	for key: String in game._scene_runtime().scenes: _check_scene(game._scene_runtime().scenes[key])
	check(checked == game._scene_runtime().scenes.size() and checked > 60, "Every scene was checked to its end")
	checked = 0
	for key: String in game._scene_runtime().scenes: _check_goals(game._scene_runtime().scenes[key])
	check(checked == game._scene_runtime().scenes.size(), "Every goal was checked to its end")
	checked = 0
	for key: String in game._scene_runtime().scenes: _check_while_away(game._scene_runtime().scenes[key])
	check(checked == game._scene_runtime().scenes.size(), "Every scene was checked while away")
	print("SCENE_RULE scenes=", checked, " failures=", JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)

func _unlock_everything() -> void:
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	for skill: String in game.skills:
		game.skills[skill].xp = SkillState.xp_for_level(99)
		game.skills[skill].level = 99
	for definition: Dictionary in game._project_runtime().definitions.values():
		var work := {}
		for step: Dictionary in definition.project.steps: work[str(step.id)] = int(step.target)
		game._project_runtime().work[str(definition.project.id)] = work
	for skill: String in game.actions_by_skill:
		for action: Dictionary in game.actions_by_skill[skill]:
			game._activity_unlock_runtime()._mark_action_manually_unlocked(skill, str(action.id))
			if not action.get("build", {}).is_empty(): game.built_modules[game._action_key(skill, str(action.id))] = true
	SkillState.invalidate_stat_caches(game)

func _check_page(skill: String) -> void:
	var plan: Array = game._skill_detail_surface()._detail_lazy_plan_and_signature_for_skill(skill).plan
	var run: Array[String] = []
	var levels: Array[int] = []
	var seen := 0
	var top := 0
	for row: Dictionary in plan:
		if row.kind not in ["action", "passive", "fishing_area"]: continue
		var name := ""
		var plain := true
		var level := 99
		if row.kind == "fishing_area":
			name = str(row.area_def.get("name", row.track_id))
		else:
			var action: Dictionary = row.entry.action if row.has("entry") else game._action_data(skill, str(row.track_id))
			if action.has("seasonal_event") or game._is_event_action(action): continue
			name = str(action.get("name", row.track_id))
			level = int(action.get("unlock", 1))
			plain = row.kind == "action" and not action.has("combat") and str(action.get("presentation", {}).get("stage", "")).is_empty()
			if level >= NEW_TOP_LEVEL: top += 1
		seen += 1
		if not plain:
			run.clear()
			levels.clear()
			continue
		run.append(name)
		levels.append(level)
		var allowed := LONGEST + (1 if levels.max() <= LEARNING_LEVEL else 0)
		check(run.size() <= allowed, "%s shows %d plain activities in a row: %s" % [skill, run.size(), ", ".join(run)])
	check(seen > 30 or skill == "fishing" and seen > 20, "%s page is complete, it lists %d activities" % [skill, seen])
	check(top >= 5, "%s offers at least five activities from level %d on, it has %d" % [skill, NEW_TOP_LEVEL, top])
	print("SCENE_RULE ", skill, " activities=", seen, " from level ", NEW_TOP_LEVEL, "=", top)
	checked += 1

func _check_scene(scene) -> void:
	var action: Dictionary = game._action_data(scene.skill, scene.id)
	var stage = load("res://scripts/scenes/stages/%s.gd" % scene.kind).new()
	stage.host = game
	stage.scene = scene
	stage.card = {"action": action}
	for path: String in SceneStage.texture_paths(action) + [str(action.art), str(action.bg)]:
		check(ResourceLoader.exists(path), "%s finds its picture %s" % [scene.id, path])
	check(stage.text_width(str(action.name), 48) <= 710.0, "%s fits between medal and help" % scene.id)
	check(scene.mode == "rest" or scene.tally_text(1) != "" and scene.tally_text(2) != "", "%s can say what happened while away" % scene.id)
	for entry: Dictionary in scene.rules.upgrades:
		# Rest places draw their furniture instead of its name.
		var row: bool = stage.shows_upgrade_row()
		check(not row or stage.text_width(entry.name) <= BUTTON_ROOM, "%s: %s fits its button" % [scene.id, entry.name])
		check(SceneStage.EFFECTS.has(entry.effect), "%s: %s has a known effect" % [scene.id, entry.name])
		var shown_xp := 0
		for level in entry.costs.size() + 1:
			scene.levels[entry.id] = level
			var price: Dictionary = scene.cost(entry.id)
			var width: float = stage.text_width(stage.upgrade_value(entry)) + 22.0 + stage.text_width(str(price.get("amount", "Max"))) + (66.0 if not price.is_empty() else 0.0)
			check(not row or width <= BUTTON_ROOM, "%s: value and price of %s level %d fit" % [scene.id, entry.name, level])
			check(price.is_empty() or game.material_runtime.has_definition(price.id), "%s: %s costs a real material" % [scene.id, entry.name])
			if entry.effect != "xp": continue
			SkillState.invalidate_stat_caches(game)
			var xp := int(game._action_runtime()._effective_xp_reward_map(action, scene.skill)[scene.skill])
			check(level == 0 or xp > shown_xp, "%s: level %d of %s shows on the card, %d XP after %d" % [scene.id, level, entry.name, xp, shown_xp])
			shown_xp = xp
		scene.levels.erase(entry.id)
	for amounts: Dictionary in [scene.rules.payout] + scene.rules.finds.map(func(find): return find.payout) + scene.rules.timelines.map(func(tree): return tree.payout):
		for item: String in amounts: check(item == "fish" or game.material_runtime.has_definition(item), "%s pays a real material: %s" % [scene.id, item])
	stage.free()
	checked += 1

# A goal has to stay within reach without any upgrade, both the first one and the
# hardest one. The XP bonus belongs to exactly the success that finishes something.
func _check_goals(scene) -> void:
	checked += 1
	if scene.mode == "rest": return
	var action: Dictionary = game._action_data(scene.skill, scene.id)
	var dice := RandomNumberGenerator.new()
	for grown: int in [0, 1000]:
		scene.reset()
		dice.seed = 7
		var tries := 0
		var goals := 0
		var wrong := 0
		while goals < 40 and tries < 20_000:
			tries += 1
			scene.rounds = grown
			scene.tick(float(action.seconds))
			var bonus: float = scene.next_bonus()
			var event: Dictionary = scene.advance(dice.randf() * 100.0 < float(action.success))
			if (event.success and bonus > 1.0) != (event.done or event.has("felled")): wrong += 1
			if event.done: goals += 1
		var minutes := float(action.seconds) * tries / maxi(1, goals) / 60.0
		check(goals > 0 and minutes <= LONGEST_GOAL_MINUTES, "%s: a goal takes %.0f minutes after %d rounds" % [scene.id, minutes, grown])
		check(wrong == 0, "%s: the bonus misses the finish %d times" % [scene.id, wrong])
	scene.reset()

# Hits and misses count the same while the game is closed.
func _check_while_away(scene) -> void:
	checked += 1
	var action: Dictionary = game._action_data(scene.skill, scene.id)
	var twin = scene.get_script().new()
	twin.configure(scene.skill, scene.id, action.scene)
	scene.reset()
	seed(7)
	var misses := 0
	var learned := 0
	game.mastery.erase(game._action_key(scene.skill, scene.id))
	for i in 80:
		var result: Dictionary = game._action_runtime()._grant_offline_action_completion(scene.skill, scene.id, action, true)
		twin.advance(result.success)
		if not result.success: misses += 1
		if not result.success and float(result.mastery) > 0.0: learned += 1
		if scene.for_save() == twin.for_save(): continue
		check(false, "%s: run %d while away ends differently, %s instead of %s" % [scene.id, i, scene.for_save(), twin.for_save()])
		break
	check(misses > 0 or float(action.success) >= 95.0, "%s missed at least once" % scene.id)
	# Fishing with a roll for fish never pays for a miss, live or away.
	var teaches: bool = MasteryState.action_has_mastery(game, action) and not game._action_runtime()._fishing_attempt_applies(scene.skill, action)
	check(misses == 0 or teaches == (learned > 0), "%s: %d of %d misses while away earn medal progress" % [scene.id, learned, misses])
	scene.reset()
