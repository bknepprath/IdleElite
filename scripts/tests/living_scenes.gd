extends "res://scripts/tests/brian_notes_oct22.gd"
## Plays every living scene on its own card in the real game: opens it from its skill page,
## taps, misses, buys, finishes goals with and without somebody looking, goes to jail,
## works while away and survives a save.
## ./run-godot-safe.sh --headless --path . --script res://scripts/tests/living_scenes.gd
## LIVING_SCENES=skill:id,... plays only some of them.

# Drawing code cannot fail a check by itself. Every script error lands here instead.
class ScriptErrors extends Logger:
	var found: Array[String] = []
	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _notify: bool, kind: int, _traces: Array) -> void:
		if kind == ERROR_TYPE_SCRIPT: found.append("%s:%d %s %s" % [file, line, code, rationale])
	func _log_message(_message: String, _error: bool) -> void: pass

const SceneStage = preload("res://scripts/scenes/scene_stage.gd")
const ActionRuntime = preload("res://scripts/gameplay/action_runtime.gd")
# Kinds that celebrate a finished goal long enough for the next success to come first.
const CELEBRATES := ["bag", "bar", "builders", "burrow", "cap", "duel", "firewood", "forest", "forms", "level100", "lineup", "maze", "praise", "sneak", "span", "stealui", "tower", "wave", "windwood"]
# Clocks of single movements. From this age on nothing of the movement is left.
const CLOCKS := ["ages", "kick", "breach", "grown", "short_cut"]
const OVER := 5.0
# What a movement was about. Stages keep it, but draw it only while its clock runs.
const PAST := ["inside", "show_find", "show_new", "show_from", "show_fish", "dig_since", "landed", "batch", "new_from", "titles", "line", "rude", "speaker", "speaker_fish", "drop_from", "drop_count", "tend_slot", "from_step", "felled", "vanished", "scare"]

var script_errors := ScriptErrors.new()
var scenes
var played := 0

func _run() -> void:
	create_timer(2700).timeout.connect(func(): print("LIVING_SCENES ran out of time"); quit(1))
	OS.add_logger(script_errors)
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS", "2600")
	AudioServer.set_bus_mute(0, true)
	root.size = Vector2i(1080, 1920)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in range(1600):
		await settle(0.02)
		if game.startup_initialized and not game._boot_warmup_runtime().active: break
	check(game.startup_initialized, "The game starts")
	AudioServer.set_bus_mute(0, true)
	scenes = game._scene_runtime()
	_open_everything()
	await settle(0.6)
	var wanted := OS.get_environment("LIVING_SCENES").split(",", false)
	var count := 0
	for key: String in scenes.scenes:
		if not wanted.is_empty() and key not in wanted: continue
		count += 1
		await _play(scenes.scenes[key])
		if not script_errors.found.is_empty():
			check(false, "%s: %s" % [key, script_errors.found[0]])
			script_errors.found.clear()
	check(played == count and count > 0, "Every scene was played to its end, %d of %d" % [played, count])
	_check_fishing_locks()
	_check_boost_tip()
	_check_saving()
	_check_existing_player()
	check(script_errors.found.is_empty(), "No script errors: %s" % [script_errors.found])
	print("LIVING_SCENES played=", played, " failures=", JSON.stringify(failures))
	OS.remove_logger(script_errors)
	await game._app_lifecycle_runtime().shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _open_everything() -> void:
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._tutorial_overlay_surface()._update_tutorial_overlay()
	game._tutorial_overlay_surface()._dismiss_blocking_tip()
	game.auto_unlock_lockpads_enabled = false
	game.activity_crit_seen = true
	game.activity_mega_crit_seen = true
	for skill: String in game.skills:
		game.skills[skill].xp = SkillState.xp_for_level(99)
		game.skills[skill].level = 99
		for action: Dictionary in game.actions_by_skill[skill]:
			game._activity_unlock_runtime()._mark_action_manually_unlocked(skill, str(action.id))
	for definition: Dictionary in game._project_runtime().definitions.values():
		var work := {}
		for step: Dictionary in definition.project.steps: work[str(step.id)] = int(step.target)
		game._project_runtime().work[str(definition.project.id)] = work
	for tool in ["net_collected", "rod_collected", "reinforced_rod_collected", "star_rod_collected", "boat_built", "mirror_collected"]: game.fishing_runtime.set(tool, true)
	game._save_runtime().fishing_help_seen = true
	game._test_state_runtime()._clear_activity_unlock_ceremony_test_state()
	AchievementState.mark_completed_seen_ids(AchievementState.milestones(game, false), game._save_runtime().achievement_toast_seen_ids, [])
	game._achievement_toast_surface().achievement_toast_queue.clear()
	SkillState.invalidate_stat_caches(game)
	game.current_screen = "menu"
	game._navigation_shell()._render_screen()

func _amounts() -> Dictionary:
	var all := {}
	for id: String in game.material_runtime.material_defs: all[id] = game.material_runtime.amount(id)
	return all

func _middle(control: Control) -> Vector2:
	return control.get_global_rect().get_center()

func _play(scene) -> void:
	var id: String = scene.id
	var skill: String = scene.skill
	scene.reset()
	for material: String in game.material_runtime.material_defs: game.material_runtime.set_amount(material, 500)
	game.stamina[skill] = 100.0
	if game.selected_skill_id != skill or game.current_screen != "skill": await open_notes_skill(skill)
	# The list takes far away cards off again, so go there first and wait for the card.
	game._skill_detail_surface()._scroll_to_list_entry(id, false)
	var card := {}
	for i in range(60):
		await settle(0.05)
		card = game.action_cards.get(game._action_key(skill, id), {})
		if i > 5 and is_instance_valid(card.get("root")): break
	check(is_instance_valid(card.get("root")), id + " is on its page")
	if not is_instance_valid(card.get("root")): return
	await align_notes_card(card)
	var stage: Control = card.get("scene_stage")
	check(is_instance_valid(stage) and stage.on_screen() and stage.playable(), id + " shows its scene")
	if not is_instance_valid(stage): return
	check(not stage.textures.is_empty(), id + " draws its pictures")
	await _check_taps(scene, stage)
	await _check_buying(scene, stage)
	_check_xp(scene, stage)
	await _check_goal(scene, card.action)
	await _check_unseen(scene, stage)
	_check_show(scene, stage)
	check(game.running_action_id == id, id + " keeps running through all of it")
	if scene.has_tap(): scene.tap(lerpf(scene.rules.tap_from, scene.rules.tap_to, 0.5))
	game._action_runtime()._stop_running_action(skill, id)
	await settle(0.12)
	check(not scene.tapped and not scene.tap_spent, id + " forgets a tap when somebody stops")
	await _check_covered(scene, stage)
	_check_away(scene, card.action)
	await process_frame
	played += 1

# The first tap starts the activity, the next ones play the scene.
func _check_taps(scene, stage: Control) -> void:
	var place := stage.get_global_rect()
	# Between the header and everything a kind can be tapped on. Rest places: on the hero.
	await click(Vector2(place.get_center().x, place.position.y + (520 if scene.kind == "bar" else (430 if scene.mode == "rest" else 225))), true)
	check(game.running_action_id == scene.id, "A tap on the card starts " + scene.id)
	if scene.has_tap():
		var target: Button
		for name: String in stage.buttons:
			if name not in stage.STATS and stage.buttons[name].is_visible_in_tree(): target = stage.buttons[name]
		check(target != null, scene.id + " has something to tap")
		if target == null: return
		game.action_progress = 0.02
		await click(_middle(target), true)
		check(not scene.tapped and scene.tap_spent, scene.id + " tells a tap that came too early")
		scene.tap_spent = false
		game.action_progress = lerpf(scene.rules.tap_from, scene.rules.tap_to, 0.1)
		await click(_middle(target), true)
		check(scene.tapped, scene.id + " rewards a tap at the right moment")
		var before: float = scene.step
		scenes.complete(scene.skill, stage.card.action, true, true)
		check(scene.step - before > 1.5 or scene.finished() > 0, scene.id + " moves twice as far after it")
	var spots := []
	for name: String in stage.buttons:
		if (name.begins_with("spot") or name.begins_with("slot") or name.begins_with("time") and name != "time") and stage.buttons[name].is_visible_in_tree(): spots.append(name)
	if spots.is_empty():
		check(scene.mode not in ["search", "stock", "timelines"], scene.id + " offers its places")
		return
	var pick: String = spots[spots.size() / 2]
	await click(_middle(stage.buttons[pick]), true)
	check(scene.choice == int(pick.substr(4)), "%s takes the tapped place %s, not %d" % [scene.id, pick, scene.choice])
	check(game.running_action_id == scene.id, scene.id + " keeps running while a place is chosen")

func _check_buying(scene, stage: Control) -> void:
	for index: int in scene.rules.upgrades.size():
		var entry: Dictionary = scene.rules.upgrades[index]
		var button: Button = stage.upgrade_widgets[index].button if stage.shows_upgrade_row() else stage.buttons[entry.id]
		var price: Dictionary = scene.cost(entry.id)
		var before: float = game.material_runtime.amount(price.id)
		game.action_progress = 0.0 # No payout in between.
		if scene.mode == "rest":
			# An outline that nobody can pay leaves the tap to the card.
			game.material_runtime.set_amount(price.id, 0)
			stage._sync_controls()
			check(not button.is_visible_in_tree(), "%s offers %s to nobody without materials" % [scene.id, entry.name])
			game.material_runtime.set_amount(price.id, before)
			stage._sync_controls()
		await click(_middle(button), true)
		check(scene.level(entry.id) == 1, "%s sells %s for one tap" % [scene.id, entry.name])
		check(is_equal_approx(before - game.material_runtime.amount(price.id), price.amount), "%s takes %d %s for %s" % [scene.id, price.amount, price.id, entry.name])
	# Nothing to pay with, nothing to buy.
	var last: Dictionary = scene.rules.upgrades.back()
	if scene.cost(last.id).is_empty(): return
	game.material_runtime.set_amount(scene.cost(last.id).id, 0)
	check(not scenes.buy(scene.skill, scene.id, last.id) and scene.level(last.id) == 1, scene.id + " gives nothing away")

# A success pays the number on the card, and what somebody built up is part of it. No
# cached number has to be thrown away for that: eight hours away grow thousands of times.
func _check_xp(scene, stage: Control) -> void:
	if scene.mode == "rest": return
	var action: Dictionary = stage.card.action
	var runtime = game._action_runtime()
	var skill: String = scene.skill
	var kept: Dictionary = scene.for_save()
	var fresh := 0
	var texts := []
	for grown: bool in [false, true]:
		scene.reset()
		if grown:
			for entry: Dictionary in scene.rules.upgrades: scene.levels[entry.id] = entry.costs.size()
			if scene.mode == "climb": scene.step = float(scene.rules.mark) * 9.0 + 1.0
			else: scene.rounds = 25
		var shown := int(runtime._effective_xp_reward_map(action, skill)[skill])
		var paid: Dictionary = runtime._fishing_completion_xp_reward_map(action, skill) if runtime._fishing_attempt_applies(skill, action) else runtime._completion_xp_reward_map(action, skill, false, false, false, false)
		check(int(paid[skill]) == maxi(1, roundi(shown * scene.next_bonus())), "%s pays what its card shows: %d for %d" % [scene.id, paid[skill], shown])
		if not grown: fresh = shown
		else: check(shown > fresh, "%s grows from %d to %d XP" % [scene.id, fresh, shown])
		var panel: Array = game._skill_detail_surface()._activity_xp_bonus_lines_for_rewards(skill, action)
		check(panel.any(func(line): return str(line).begins_with("Your progress here")) == grown, "%s explains its XP: %s" % [scene.id, panel])
		game._update_ui(0.0, false)
		texts.append(stage._stat_text("xp"))
	check(texts[0] != texts[1], "%s shows its growth on the card: %s" % [scene.id, texts])
	scene.restore(kept)
	game._update_ui(0.0, false)

func _check_goal(scene, action: Dictionary) -> void:
	scenes.complete(scene.skill, action, false, true)
	await settle(0.05)
	var before: int = scene.finished()
	var owned := _amounts()
	var food: float = game.fishing_runtime.fish_currency
	for i in 400:
		if scene.finished() > before: break
		if scene.mode == "stock": scene.tick(scene.fill_seconds() * 0.4)
		scenes.complete(scene.skill, action, i % 7 != 6, true)
		if i % 3 == 0: await process_frame
	check(scene.finished() > before, scene.id + " reaches its goal")
	await settle(0.25)
	if scene.mode == "rest":
		check(scene.comfort > 0 and scenes.rest_stamina(scene, action) > float(action.recovery.stamina), scene.id + " becomes cosier")
		return
	var earned: float = game.fishing_runtime.fish_currency - food
	for id: String in owned: earned += game.material_runtime.amount(id) - owned[id]
	check(earned > 0.0, scene.id + " pays for the goal")

# Everything of its own that a stage draws from at any time.
func _picture(stage: Control) -> Dictionary:
	var shared := {}
	var base: Script = SceneStage
	for property: Dictionary in base.get_script_property_list(): shared[property.name] = true
	var shown := {}
	for property: Dictionary in stage.get_script().get_script_property_list():
		if not property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE or shared.has(property.name) or property.name in PAST: continue
		var value: Variant = stage.get(property.name)
		shown[property.name] = value.duplicate(true) if value is Array or value is Dictionary else value
	return shown

func _alike(name: String, a: Variant, b: Variant) -> bool:
	if name.ends_with("_age") or name in CLOCKS:
		if a is Dictionary: return a.values().all(func(age): return age >= OVER) and b.values().all(func(age): return age >= OVER)
		return a >= OVER and b >= OVER
	if a is float or a is int: return absf(a - b) <= maxf(0.02, absf(b) * 0.01)
	if a is Vector2: return a.distance_to(b) < 2.0
	return str(a) == str(b)

# What a card opened right now would draw differently. Nothing, if the picture is up to date.
func _outdated(stage: Control) -> Array:
	var shown := _picture(stage)
	var record: Dictionary = stage.card.duplicate()
	var margin := Control.new()
	SceneStage.attach(game, record, {"margin": margin})
	var fresh := _picture(record.scene_stage)
	record.scene_stage.free()
	margin.free()
	return shown.keys().filter(func(name): return not _alike(name, shown[name], fresh[name])).map(func(name): return "%s is %s and should be %s" % [name, shown[name], fresh[name]])

# One finished goal, without a frame in between.
func _finish_goal(scene, action: Dictionary, feedback: bool) -> void:
	var before: int = scene.finished()
	for i in 400:
		if scene.finished() > before: return
		if scene.mode == "stock": scenes._tick(scene.fill_seconds() * 0.4, feedback)
		scenes.complete(scene.skill, action, true, feedback)

# What happened while the card was out of sight, or without a word from time away,
# is there at the next glance.
func _check_unseen(scene, stage: Control) -> void:
	for hidden: bool in [false, true]:
		game.action_progress = 0.0
		stage.visible = not hidden
		for i in 2: await process_frame
		_finish_goal(scene, stage.card.action, hidden)
		scenes.complete(scene.skill, stage.card.action, true, hidden)
		stage.visible = true
		for i in 2: await process_frame
		var wrong := _outdated(stage)
		check(wrong.is_empty(), "%s is up to date after it %s: %s" % [scene.id, "was out of sight" if hidden else "worked in silence", ", ".join(wrong)])

# The next success can come while a finished goal is still being shown. It counts at
# once, the show runs to its end, and then the picture has caught up.
func _check_show(scene, stage: Control) -> void:
	var action: Dictionary = stage.card.action
	game.action_progress = 0.0
	_finish_goal(scene, action, true)
	if scene.kind in CELEBRATES:
		check(stage.finale(), scene.id + " shows what it finished")
		if scene.step + scene.gain() < scene.need():
			var shown := str(_picture(stage))
			var before: String = str(scene.for_save())
			scenes.complete(scene.skill, action, true, true)
			check(str(_picture(stage)) == shown, scene.id + " lets its show run to the end")
			check(str(scene.for_save()) != before, scene.id + " counts the next success at once")
	else:
		scenes.complete(scene.skill, action, true, true)
	for i in 200: stage._process(0.05)
	var wrong := _outdated(stage)
	check(wrong.is_empty(), "%s catches up after its show: %s" % [scene.id, ", ".join(wrong)])

func _takes_taps(stage: Control) -> bool:
	return stage.find_children("*", "Button", true, false).any(func(button): return button.is_in_group("production_controls") and button.is_visible_in_tree())

# The queue or bars cover the card. They get every tap, wherever the scene has a button.
func _check_covered(scene, stage: Control) -> void:
	check(_takes_taps(stage), scene.id + " can be tapped")
	game.queue_selection_mode = true
	stage._sync_controls()
	check(not _takes_taps(stage), scene.id + " leaves its taps to the queue")
	game.queue_selection_mode = false
	stage._sync_controls()
	check(_takes_taps(stage), scene.id + " can be tapped again")
	if scene.skill != "thieving": return
	var places := {"a number": _middle(stage.buttons.xp)}
	for name: String in stage.buttons:
		if name not in stage.STATS and stage.buttons[name].is_visible_in_tree(): places["the scene"] = _middle(stage.buttons[name])
	if stage.shows_upgrade_row(): places["an upgrade"] = _middle(stage.upgrade_widgets[1].button)
	var jail = game._thieving_surface()
	jail._jail_thieving_action(scene.id, false, 500)
	await settle(0.1)
	for name: String in places:
		var until := int(game.thieving_state.action_jails[scene.id].cooldown_until_unix)
		await click(places[name], true)
		check(until - int(game.thieving_state.action_jails[scene.id].cooldown_until_unix) == 1, "%s: a tap on %s shortens the time in jail" % [scene.id, name])
		await settle(0.1)
	jail._clear_thieving_action_jail(scene.id, false)
	await settle(0.1)
	check(stage.playable() and game.running_action_id.is_empty(), scene.id + " is free again")

# Eight hours away earn by the same rules and tell what happened. The longest goals need more than one.
func _check_away(scene, action: Dictionary) -> void:
	game.running_skill_id = scene.skill
	game.running_action_id = scene.id
	game.action_progress = 0.0
	game.stamina[scene.skill] = 60.0
	var before: int = scene.finished()
	var xp := int(game.skills[scene.skill].xp)
	var cleared: int = game._action_runtime().stat_cache_version
	var result: Dictionary = game._action_runtime()._apply_offline_active_action(28800.0, game._unix_now() - 28800)
	game._action_runtime().clear_running_action()
	cleared = game._action_runtime().stat_cache_version - cleared
	check(cleared < 100, "%s throws away what others worked out %d times" % [scene.id, cleared])
	check(result.handled and int(result.completions) > 0, scene.id + " works while away")
	check(int(game.skills[scene.skill].xp) > xp or int(result.xp) > 0 or scene.mode == "rest", scene.id + " earns XP while away")
	if scene.mode == "rest":
		check(str(result.scene).is_empty(), scene.id + " rests quietly")
		return
	check(scene.finished() > before, scene.id + " finishes something in eight hours away")
	check(str(result.scene) == scene.tally_text(scene.finished() - before), "%s says: %s" % [scene.id, result.scene])
	print("LIVING_SCENES away ", scene.id, ": ", result.completions, " runs, ", result.scene, ", ", result.xp, " XP")

# The page follows the levels. An area that still waits for its tool shows its own
# lock and hides no card behind it whose level is reached.
func _check_fishing_locks() -> void:
	var unlocks = game._activity_unlock_runtime()
	var list: Array = game.actions_by_skill.fishing
	for index in range(1, list.size()): check(int(list[index].unlock) >= int(list[index - 1].unlock), "%s does not come before %s" % [list[index].id, list[index - 1].id])
	var kept: Dictionary = unlocks.manual_activity_unlocks.duplicate()
	var level: Dictionary = game.skills.fishing.duplicate()
	for action: Dictionary in list:
		if int(action.unlock) > 75: unlocks.manual_activity_unlocks.erase(game._action_key("fishing", action.id))
	var cards := list.filter(func(action): return int(action.unlock) > 75 and str(action.get("kind", "")) == "fishing_training")
	check(cards.size() == 6, "Six cards wait at the end of Fishing, not %d" % cards.size())
	for reached: int in [99, 90, 80]:
		game.skills.fishing.xp = SkillState.xp_for_level(reached)
		game.skills.fishing.level = reached
		var shown: Array = unlocks._visible_actions_for_skill("fishing").map(func(action): return action.id)
		for action: Dictionary in cards:
			if int(action.unlock) <= reached: check(action.id in shown, "Level %d finds the lock of %s" % [reached, action.id])
		check(cards.filter(func(action): return int(action.unlock) > reached and action.id in shown).size() <= 1, "Level %d sees one step ahead" % reached)
	unlocks.manual_activity_unlocks.assign(kept)
	game.skills.fishing.merge(level, true)

# The boost tip explains the zone on a plain card. A scene has none.
func _check_boost_tip() -> void:
	var tips = game._onboarding_runtime()
	var medals: Dictionary = game.mastery.duplicate(true)
	var level: int = ActionRuntime.ACTION_OPPORTUNITY_MIN_MEDAL_LEVEL
	var scene_key := "woodcutting:split-firewood"
	var plain: Dictionary = game.actions_by_skill.woodcutting.filter(func(action): return not action.has("scene"))[0]
	tips.silver_opportunity_tip_seen = false
	game.mastery.clear()
	game.mastery[scene_key] = {"xp": MasteryState.xp_for_level(level), "level": level}
	for saved: String in ["", scene_key]:
		tips.silver_opportunity_tip_action_key = saved
		tips._ensure_silver_opportunity_tip_anchor()
		check(tips.silver_opportunity_tip_action_key.is_empty(), "The boost tip skips a scene%s" % ("" if saved.is_empty() else " that an older version picked"))
	tips.silver_opportunity_tip_action_key = ""
	tips._register_silver_opportunity_tip_anchor("woodcutting", "split-firewood", 0, level)
	check(tips.silver_opportunity_tip_action_key.is_empty(), "A silver medal on a scene does not call the boost tip")
	game.mastery[game._action_key("woodcutting", plain.id)] = {"xp": MasteryState.xp_for_level(level), "level": level}
	tips._ensure_silver_opportunity_tip_anchor()
	check(tips.silver_opportunity_tip_action_key == game._action_key("woodcutting", plain.id), "The boost tip goes to " + plain.id)
	tips.silver_opportunity_tip_seen = true
	game.mastery.assign(medals)

# A second may pass while a save loads. Slots that fill and comfort that fades move with it.
func _same_save(a: Dictionary, b: Dictionary) -> bool:
	for name: String in ["stock", "comfort_age"]:
		var one := PackedFloat64Array(a.get(name, []) if name == "stock" else [a.get(name, 0.0)])
		var two := PackedFloat64Array(b.get(name, []) if name == "stock" else [b.get(name, 0.0)])
		if one.size() != two.size(): return false
		for index in one.size():
			if absf(one[index] - two[index]) > 12.0: return false
		a.erase(name)
		b.erase(name)
	return JSON.stringify(a, "", true) == JSON.stringify(b, "", true)

func _check_saving() -> void:
	var save = game._save_runtime()
	var written: Dictionary = JSON.parse_string(JSON.stringify(save._save_payload(game._unix_now())))
	var before: Dictionary = scenes.for_save()
	check(JSON.stringify(before).length() > 500 or played < 10, "The save holds the scenes")
	save._load_game_core(written)
	var after: Dictionary = scenes.for_save()
	check(before.keys().all(func(key): return after.has(key)) and before.size() == after.size(), "Loading a save brings every scene back")
	for key: String in before:
		if key != "version": check(_same_save(before[key].duplicate(true), after.get(key, {}).duplicate(true)), "%s comes back as %s, not as %s" % [key, JSON.stringify(after.get(key), "", true, true), JSON.stringify(before[key], "", true, true)])
	var stale := written.duplicate(true)
	stale.erase("scenes")
	check(save._save_payload_regresses_progress(written, stale), "A save without scenes cannot replace one with them")
	check(not save._save_payload_regresses_progress(stale, written), "Scenes can be added to an older save")
	written.scenes["fight:scene-from-the-future"] = {"rounds": 7}
	save._load_game_core(written)
	check(scenes.for_save().get("fight:scene-from-the-future", {}).get("rounds") == 7, "A scene this version does not know stays in the save")

# Everything new that sits below an older activity. Somebody who was further finds
# it open, everybody else finds its lock.
const ADDED := {
	"fight": ["barn-dojo", "headbutt-a-grumpy-ram", "climb-the-endless-stairs", "out-stare-the-ancient-tortoise", "beat-your-own-shadow"],
	"thieving": ["thieves-hideout"],
	"build": ["tiny-town"],
	"woodcutting": ["sugar-maples"],
	"fishing": ["crab-pots", "fill-the-aquarium", "drifting-bottles", "dive-below-the-map", "arm-wrestle-the-kraken", "net-a-falling-star"],
}

func _check_existing_player() -> void:
	var save = game._save_runtime()
	var unlocks = game._activity_unlock_runtime()
	var old: Dictionary = JSON.parse_string(JSON.stringify(save._save_payload(game._unix_now())))
	old.erase("scenes")
	for skill: String in ADDED:
		for id: String in ADDED[skill]: old.manual_activity_unlocks.erase(game._action_key(skill, id))
	save._load_game_core(old.duplicate(true))
	for skill: String in ADDED:
		for id: String in ADDED[skill]: check(unlocks._is_action_unlocked(skill, game._action_data(skill, id)), id + " is open for somebody who was already further")
	for skill: String in ADDED:
		var level := int(game._action_data(skill, ADDED[skill][0]).unlock)
		for action: Dictionary in game.actions_by_skill[skill]:
			if int(action.get("unlock", 1)) > level: old.manual_activity_unlocks.erase(game._action_key(skill, str(action.id)))
	save._load_game_core(old)
	for skill: String in ADDED:
		for id: String in ADDED[skill]: check(not unlocks._is_action_unlocked(skill, game._action_data(skill, id)), id + " keeps its lock for somebody who just got there")
