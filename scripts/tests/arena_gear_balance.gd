extends "res://scripts/tests/fight_xp_rate_audit.gd"

# The arena emits one roll per eligible kill and four on a full clear.
# XP notices include summoned bats and cannot be used as a kill counter.
func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	var game := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	var gear := preload("res://scripts/gameplay/arena_gear.gd").new(null)
	gear.configure(game._fighting_runtime().gear.rules)
	if OS.get_environment("IDLE_ELITE_ARENA_PACE") == "1":
		_print_offline_pace(game, gear)
		game.free()
		quit(0)
		return
	for index in range(FIGHT_IDS.size()):
		var id: String = FIGHT_IDS[index]
		var action: Dictionary = game._action_data("fight", id)
		var unlock := int(action.unlock)
		for level in [unlock, mini(99, unlock + 5)]:
			gear.reset()
			var base := _sample(action, level, gear)
			# Earlier drops remain useful when a later arena omits that type.
			# Sample the best non-legendary finds from every previous arena.
			for previous_index in range(index):
				for key in gear.arenas[FIGHT_IDS[previous_index]].slice(0, 3):
					gear.collect(key)
			gear.equip_best()
			var typical := _sample(action, level, gear) if index else base
			# The full collection includes this arena and all earlier drops.
			for source_index in range(index + 1):
				for key in gear.arenas[FIGHT_IDS[source_index]]:
					gear.collect(key)
			gear.equip_best()
			var full := _sample(action, level, gear)
			print("GEAR|%s|%d|%.1f|%.1f|%.1f|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f" % [
				id, level, base.xp, typical.xp, full.xp,
				base.kills, typical.kills, full.kills, base.ko, typical.ko, full.ko])
			if level > unlock:
				_check_drop_pace(gear, id, typical)
				check(full.kills > 0 and typical.kills > 0, "No loot available from " + id)
				check(full.xp >= base.xp * 0.8, "Equipping a set should not hinder XP in " + id)
	game.free()
	print("gear-balance-ok" if failures.is_empty() else "gear-balance-failed")
	quit(0 if failures.is_empty() else 1)

# The sharpest increases in combat strength happen in the first five levels.
# Report the two endpoints for each sample without writing to the database.
func _print_offline_pace(game, gear) -> void:
	var profiles := {}
	for id in FIGHT_IDS:
		var action: Dictionary = game._action_data("fight", id)
		var unlock := int(action.unlock)
		var levels := range(unlock, mini(100, unlock + 6))
		for extra in [ceili((unlock + 99) * 0.5), 99]:
			if not levels.has(extra): levels.append(extra)
		levels.sort()
		var rows := []
		var last := [0, 0, 0, 0, 0]
		for level in levels:
			gear.reset()
			var bare := _sample(action, level, gear)
			for keys in gear.arenas.values():
				for key in keys: gear.collect(key)
			gear.equip_best()
			var full := _sample(action, level, gear)
			# Smooth out sampling noise so upgrades cannot reduce offline rolls.
			var kills := maxi(last[1], roundi(bare.kills))
			var clears := maxi(last[2], roundi(bare.clears))
			last = [level, kills, clears, maxi(kills, maxi(last[3], roundi(full.kills))), maxi(clears, maxi(last[4], roundi(full.clears)))]
			rows.append(last)
		profiles[id] = rows
		print("PACE ", id, " ", rows)
	print("OFFLINE_PACE ", JSON.stringify(profiles))


func _sample(action: Dictionary, level: int, gear) -> Dictionary:
	var stage := Stage.new()
	root.add_child(stage)
	stage.set_process(false)
	stage.arena_shape = "diamond"
	stage.setup_action(action)
	stage.setup_fighting_level(level)
	stage.setup_gear(gear, false)
	stage.chicken_killed.connect(_on_xp)
	var kills := [0]
	stage.arena_enemy_defeated.connect(func(_point): kills[0] += 1)
	var result := _measure(stage, action)
	stage.free()
	var hours := float(SAMPLES) * sample_seconds / 3600.0
	return {"xp":result.xp / hours, "kills":kills[0] / hours, "ko":result.ko / hours, "clears":result.clears / hours}


func _check_drop_pace(gear, id: String, sample: Dictionary) -> void:
	# Count the defeats in failed runs as well as the four extra rolls on
	# every completed one. Faster players keep all the extra opportunities.
	var rolls: float = sample.kills + sample.clears * int(gear.rules.clear_bonus_rolls)
	if rolls <= 0.0:
		check(false, "No equipment rolls in " + id)
		return
	var waits := PackedFloat64Array()
	for key in gear.arenas[id]:
		waits.append(3600.0 * float(gear.items[key].odds) / rolls)
	print("DROP_PACE|%s|kills/h=%.2f|clears/h=%.2f|rolls/h=%.2f|seconds=%s" % [id, sample.kills, sample.clears, rolls, str(waits)])
	# Use a band for randomized waves, integer odds and low-volume bosses.
	# Even the most generous common drop should leave room for misses.
	var targets := [maxf(20.0, 7200.0 / rolls), 200.0, 1500.0, 9000.0]
	for i in waits.size():
		var ratio: float = waits[i] / targets[i]
		check(ratio >= 0.60 and ratio <= 1.55, "%s %s equipment pace outside band: %.1fs" % [id, gear.rules.rarities[i], waits[i]])
