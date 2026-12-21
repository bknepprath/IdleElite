extends SceneTree

const Achievement = preload("res://scripts/achievements/state.gd")
const Mastery = preload("res://scripts/progression/mastery_state.gd")
const Skills = preload("res://scripts/progression/skill_state.gd")
const Fishing = preload("res://scripts/fishing/state.gd")
var game
var failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._test_state_runtime()._god_mode_unlock_actions_state()
	var prices: Dictionary = game.activity_data_catalog.tier_medals.medals_per_rank
	var tested := 0
	for id: String in game.actions_by_skill:
		var actions := Achievement.playable_actions_for_medal_buffs(game, id)
		# Two more banners follow it, but it still pays like a last one.
		var former_last := int(game.activity_data_catalog.tier_medals.former_last_tier.get(id, 0))
		for tier in range(1, prices[id].size() + 1):
			var group := actions.filter(func(a): return Achievement.action_tier(game, a) == tier)
			var step := int(prices[id][tier - 1])
			var label := "%s T%d" % [id, tier]
			check(group.size() >= step and step > 0, label + " must be completable on ordinary activities")
			if group.size() < step: continue
			var target := tier if tier == former_last else mini(prices[id].size(), tier + 1)
			var totals := [0, 0, 0]
			var last_step := 500
			for level in range(0, game.MASTERY_MAX_LEVEL + 1):
				game.mastery.clear()
				for a in group.slice(0, step):
					_set_level(id, a, level)
				Skills.invalidate_stat_caches(game)
				var row := Achievement.tier_medal_counts(game, id, tier)
				check(row.earned == level * step and row.possible == step * 20 and row.rank == level, label + " cumulative medals")
				check(row.target == target, label + " supports an existing tier")
				var next := level % 3 if level < 20 else -1
				check(row.next_perk == next, label + " preview highlights only the next stat")
				check(row.lap == (step if level == 20 else 0), label + " complete then reset each lap except the last")
				if level > 3:
					var index := (level - 1) % 3
					var increase := int(row.extra_bp[index]) - int(totals[index])
					check(increase > 0 and increase < last_step, label + " taper next-tier support every rank")
					if level == 10: check(increase == 15, label + " rank 10 adds 0.15")
					if level == 20: check(increase == 1, label + " rank 20 still adds 0.01")
					last_step = increase
					totals[index] += increase
				check(row.extra_bp == totals, label + " each rank improves just its own perk")
				var values := {"food" if id == "fishing" else "stamina":0.06 + totals[1] / 10000.0, "time":0.05 + totals[2] / 10000.0}
				var mastery := maxi(0, level - 3) * 0.01
				var accuracy := 12.0 + float(totals[0]) / 100.0
				if tier == target:
					values.mastery = 0.05 + totals[0] / 10000.0
					if level > 0: mastery += values.mastery
					check(Achievement.tier_support_bonus(game, id, target, "accuracy") == 0, label + " preserves late accuracy headroom")
					if tier == former_last:
						check(is_equal_approx(Achievement.tier_support_bonus(game, id, tier + 1, "accuracy"), accuracy if level > 0 else 0.0), label + " also supports the banner after it")
						var timed_event := {"id": "test-event", "kind": "event_activity", "unlock": 95, "sort_unlock": 95}
						check(is_equal_approx(Achievement.activity_tier_accuracy_bonus(game, id, timed_event), accuracy if level > 0 else 0.0), label + " still supports timed events above both")
					if id == "fight" and tier == former_last:
						for arena in ["fight-vampires", "fight-dragons"]:
							var enemy: Dictionary = game._action_data(id, arena)
							check(not enemy.is_empty() and is_equal_approx(Achievement.activity_tier_accuracy_bonus(game, id, enemy), accuracy if level > 0 else 0.0), arena + " keeps next-tier benefit")
				else:
					values.accuracy = accuracy
				check(is_equal_approx(Achievement.tier_mastery_bonus(game, id), mastery), label + " skill-wide medal XP")
				var goals := Achievement.tier_support_goals(game, id, tier)
				check(goals.size() == 3, label + " three base benefits")
				for goal in goals:
					var active: bool = level >= goal.medal_level
					check(goal.up_next == (goal.medal_level == next + 1), label + " preview agrees with actual rotation")
					check(goal.completed == active and goal.possible == goal.medal_level * step, label + " goal display")
					var value := Achievement.tier_support_bonus(game, id, target, goal.stat)
					check(is_equal_approx(goal.amount, values[goal.stat]), label + " display tracks small increments")
					check(values.has(goal.stat) and is_equal_approx(value, values[goal.stat] if active else 0.0), label + " gameplay agrees with goal")
				tested += 1
			check(totals == [480, 334, 226], label + " all 17 upgrades are distributed as 6, 6 and 5")
			if step > 1:
				game.mastery.clear()
				_set_level(id, group[0], step - 1)
				Skills.invalidate_stat_caches(game)
				var short := Achievement.tier_medal_counts(game, id, tier)
				check(short.rank == 0 and short.lap == step - 1, label + " one short")
				_set_level(id, group[0], step)
				Skills.invalidate_stat_caches(game)
				check(Achievement.tier_medal_counts(game, id, tier).rank == 1, label + " higher medals cover missing ones")
	_test_live_changes()
	_test_custom_timers()
	print("Tier rank cases ", tested)
	print("TIER_SUPPORT_GOALS failures=", failures)
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _set_level(skill: String, action: Dictionary, level: int) -> void:
	var id := Achievement._mastery_action_id_for_action(game, skill, action)
	game.mastery[game._action_key(skill, id)] = {"xp":Mastery.xp_for_level(level), "level":level}

func _test_live_changes() -> void:
	game.mastery.clear()
	Skills.invalidate_stat_caches(game)
	for id in ["assemble-spyglass", "weave-selective-net", "repair-waterwheel"]:
		var project: Dictionary = game._action_data("build", id)
		check(not project.is_empty() and not Mastery.action_has_mastery(game, project), id + " has no unattainable medals")
		check(Mastery.reward_for_action(game, "build", id, project) == 0, "One-time construction does not award partial medals")
	for id in ["gather-sand", "melt-sand", "shape-bottles", "grind-lens", "carve-spyglass-tube", "mix-fishing-bait"]:
		var producer: Dictionary = game._action_data("build", id)
		var tier := Achievement.action_tier(game, producer)
		var before := Achievement.tier_medal_counts(game, "build", tier)
		Mastery.add_host_xp(game, "build", id, Mastery.xp_for_level(3))
		var after := Achievement.tier_medal_counts(game, "build", tier)
		check(after.earned == before.earned + 3 and after.possible == before.possible, id + " adds three medals to its banner without moving the target")
	var second := Achievement.tier_medal_counts(game, "build", 2)
	check(second.rank == 3 and second.earned == 12, "Four repeatable Tier 2 recipes alone activate the three rewards")
	game.mastery.clear()
	for id in ["stack-bricks", "hammer-nails", "saw-planks", "gather-sand"]:
		_set_level("build", game._action_data("build", id), 2)
	Skills.invalidate_stat_caches(game)
	var row := Achievement.tier_medal_counts(game, "build", 1)
	check(row.earned == 8 and row.rank == 1, "Four Silvers including a producer earn Bronze")
	_set_level("build", game._action_data("build", "repair-waterwheel"), 1)
	for id in ["stack-bricks", "hammer-nails", "saw-planks", "gather-sand"]:
		_set_level("build", game._action_data("build", id), 8)
	Skills.invalidate_stat_caches(game)
	var a: Dictionary = game._action_data("build", "install-door-that-mostly-opens")
	var gain := Mastery.reward_for_action(game,"build",a.id,a)
	check(is_equal_approx(gain, Mastery.xp_reward(a) * 1.01), "Platinum changes actual mastery XP")
	check(is_equal_approx(game._action_runtime()._offline_mastery_reward("build",a.id,a), gain * 0.3), "Offline mastery respects Platinum")
	var loaded := Mastery.restored_from_save(JSON.parse_string(JSON.stringify(game.mastery)), func(k):return k, 20)
	game.mastery = loaded
	Skills.invalidate_stat_caches(game)
	check(Achievement.tier_medal_counts(game,"build",1).rank == 4, "Prior mastery save grants Platinum without a migration")
	game.mastery.clear()
	var first: Dictionary = game._action_data("fishing","shallows")
	_set_level("fishing",first,7)
	Skills.invalidate_stat_caches(game)
	check(Achievement.tier_medal_counts(game, "fishing",1).rank == 1, "Seven Fishing medals")
	Mastery.add_host_xp(game,"fishing","shallows",Mastery.xp_for_level(8) - Mastery.xp_for_level(7))
	check(Achievement.tier_medal_counts(game, "fishing",1).rank == 2, "New rank invalidates cached tier")
	check(is_equal_approx(game._production_runtime().fishing_food_multiplier("rapids"),1.06), "Silver gives food in Fishing")
	_set_level("fishing",first,16)
	Skills.invalidate_stat_caches(game)
	check(is_equal_approx(Fishing.mastery_reward(game,"fishing","rocks"),1.01), "Fishing also benefits from Platinum")
	check(is_equal_approx(Fishing.net_mastery_reward(game,"fishing","rocks",false),1.01 * Fishing.FISHING_NET_FILL_MASTERY_MULT), "Net fill scales once")
	game.mastery.clear()
	_set_level("fight",game._action_data("fight","fight-chickens"),20)
	Skills.invalidate_stat_caches(game)
	check(Achievement.tier_medal_counts(game,"fight",1).earned == 0, "Old arena records do not inflate the banner")


func _test_custom_timers() -> void:
	game.mastery.clear()
	Skills.invalidate_stat_caches(game)
	var grove = game._grove_runtime()
	var slide = game._rockslide_runtime()
	var tree := {"chops":1}
	var chance: float = grove.felling_chance("grove-pine", tree)
	var pine: float = grove.swing_seconds("grove-pine")
	var birch: float = grove.swing_seconds("grove-birch")
	var shot: float = slide.shot_interval()
	var upgraded: float = slide.shot_interval_at_level(4)
	for rank in range(1, 7):
		for skill in ["woodcutting", "fight"]:
			var left: int = game.activity_data_catalog.tier_medals.medals_per_rank[skill][0]
			for a in Achievement.playable_actions_for_medal_buffs(game, skill):
				if Achievement.action_tier(game, a) != 1: continue
				_set_level(skill, a, rank)
				left -= 1
				if left == 0: break
		Skills.invalidate_stat_caches(game)
		var speed := 1.0 if rank < 3 else (0.95 if rank < 6 else 0.9325)
		check(is_equal_approx(grove.swing_seconds("grove-birch"), birch), "No bonus leaks back to Birch")
		check(is_equal_approx(grove.felling_chance("grove-pine", tree), chance * (1.12 if rank < 4 else 1.155)), "Only success ranks change felling odds")
		check(is_equal_approx(grove.swing_seconds("grove-pine"), pine * speed), "Grove animation and hits share the improved timer")
		check(is_equal_approx(slide.shot_interval(), shot * speed), "Rockslide timer uses the same rank")
		check(is_equal_approx(slide.shot_interval_at_level(4), upgraded * speed), "Rockslide speed preview includes the bonus")
