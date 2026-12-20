extends SceneTree

const Normalizers := preload("res://scripts/save_state/normalizers.gd")
var failures: Array[String] = []
var game

func _init() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES","1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS","1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE","1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	var gear = game._fighting_runtime().gear
	check(gear.items.size() == 36 and gear.arenas.size() == 9,"Four items per arena")
	var eligible := []
	for action in game.actions_by_skill.fight:
		if game._fighting_runtime().action_uses_diamond_combat_arena(action):
			eligible.append(action.id)
			check(gear.arenas.has(action.id),"Missing drops in "+action.id)
	check(eligible.size() == gear.arenas.size(),"Only arenas have drop tables")
	check(gear.rules.shiny_multiplier == 10 and gear.rules.shiny_plus_multiplier == 10, "Both shiny tiers are ten times rarer")
	var tables := {}
	var type_counts := {}
	for id in gear.arenas:
		var types := []
		var cumulative := 0.0
		var last := 0.0
		var set_keys: Array = gear.arenas[id]
		check(set_keys.size() == 4, "Four drops in "+id)
		for i in range(set_keys.size()):
			var key: String = set_keys[i]
			var odds := float(gear.items[key].odds)
			var slot: String = gear.items[key].slot
			check(not types.has(slot), "Distinct rewards in "+id)
			types.append(slot)
			type_counts[slot] = type_counts.get(slot,0) + 1
			check(odds > last and gear.items[key].rarity == gear.rules.rarities[i],"Rarity order "+key)
			check(gear.items[key].stat == gear.rules.stats[slot] and gear.items[key].bonus > 0, "Valid bonus "+key)
			last = odds
			for rank in [gear.STANDARD, gear.SHINY]:
				var factor := 1.0 if rank == gear.STANDARD else 10.0
				cumulative = _check_interval(gear, id, key, rank, cumulative, 1.0 / (odds * factor))
		# Preserve the original table, including the exact positions of the later drops.
		for key in set_keys:
			var width := 1.0 / (float(gear.items[key].odds) * 100.0)
			cumulative = _check_interval(gear, id, key, gear.SHINY_PLUS, cumulative, width)
		check(cumulative < 1.0 and gear.draw_drop(id,cumulative+0.00001).is_empty(),"Unallocated rolls give nothing")
		types.sort()
		tables[str(types)] = true
	check(tables.size() == gear.arenas.size(), "Every arena has a different combination of equipment types")
	check(type_counts.size() == 7 and type_counts.values().max() < gear.arenas.size(), "No gear type is required in every drop table")
	check(gear.draw_drop("push-ups",0).is_empty() and gear.draw_drop("fight-chickens",1).is_empty(),"No training drops")
	_test_drops(gear)
	_test_shiny_plus(gear)
	var egg := "fight-chickens:shield"
	var goblin := "fight-goblins:shield"
	var cap := "fight-chickens:cap"
	var other_cap := "fight-guys:cap"
	gear.reset()
	check(gear.burst_bonus() == 0, "Unequipped baseline")
	check(gear.auto_equip_new_drops and gear.collect(cap) and gear.equipped.cap == cap and gear.unseen.has(cap), "Default equips even on an old save")
	gear.mark_seen(cap)
	check(gear.collect(other_cap) and gear.equipped.cap == other_cap, "Second hat replaces first")
	gear.toggle(cap)
	check(not gear.collect(other_cap) and gear.equipped.cap == cap, "Duplicate leaves the older hat selected")
	gear.toggle(cap)
	check(not gear.equipped.has("cap") and not gear.collect(cap) and not gear.unseen.has(cap), "Remove remains empty on a duplicate")
	check(gear.collect(goblin, gear.SHINY) and gear.equipped.shield == goblin, "First shiny equips")
	check(gear.colors.has(goblin) and not gear.collect(goblin), "Shiny-first unlocks both appearances")
	gear.set_auto_equip_new_drops(false)
	check(gear.collect("fight-r.o.u.s.es:cap") and not gear.equipped.has("cap"), "Preference preserves an empty slot")
	check(gear.collect("fight-giants:shield") and gear.equipped.shield == goblin, "Preference preserves worn item")
	gear.equip_best()
	check(gear.equipped.shield == "fight-giants:shield" and gear.equipped.cap == other_cap, "Best bonuses across all arenas")
	check(not gear.auto_equip_new_drops and gear.colors.has(goblin), "One-time equip keeps setting and palette")
	gear.toggle(goblin)
	gear.toggle(cap)
	gear.toggle_color(cap)
	check(not gear.colors.has(cap),"Unowned variants cannot be worn")
	gear.toggle("fight-dragons:cap")
	check(gear.equipped.cap == cap,"Unowned pieces cannot be equipped")
	gear.set_auto_equip_new_drops(true)
	_test_stage(gear,goblin)
	gear.set_auto_equip_new_drops(false)
	check(gear.collect(other_cap, gear.SHINY) and gear.equipped.cap == cap and not gear.colors.has(other_cap),"Disabled auto-equip preserves the chosen look")
	var payload: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	check(payload.arena_gear == gear.for_save(), "Player profile contains gear")
	gear.reset()
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(payload))
	game._save_runtime()._load_game_core(parsed)
	check(gear.for_save() == payload.arena_gear and not gear.auto_equip_new_drops,"Equipment, preference, colors and new flags round trip")
	var lost := payload.duplicate(true)
	lost.arena_gear.drop_log[cap].normal -= 1
	check(Normalizers.payload_regresses_game_progress(payload,lost,game.skill_defs),"Reject losing lifetime drops while retaining the item")
	lost.arena_gear.erase("drop_log")
	check(Normalizers.payload_regresses_game_progress(payload,lost,game.skill_defs),"An older client cannot erase the drop log")
	var older := payload.duplicate(true)
	older.arena_gear.owned[goblin] = 1
	check(Normalizers.payload_regresses_game_progress(payload,older,game.skill_defs),"Reject loss of shiny")
	older.arena_gear.owned.erase(cap)
	check(Normalizers.payload_regresses_game_progress(payload,older,game.skill_defs),"Reject loss of gear")
	check(not Normalizers.payload_regresses_game_progress(older,payload,game.skill_defs),"Allow an upgrade")
	older.erase("arena_gear")
	game._save_runtime()._load_game_core(older)
	check(gear.owned.is_empty() and gear.equipped.is_empty() and gear.auto_equip_new_drops,"Existing player starts with their unmodified character")
	var old_set := {"version":1, "owned":{}, "equipped":{"shield":egg,"cap":cap},"colors":{egg:true},"unseen":[egg]}
	for id in gear.arenas:
		for old_slot in ["shield","cap","cape","companion"]:
			old_set.owned[id + ":" + old_slot] = 2
	gear.restore(old_set)
	check(gear.auto_equip_new_drops and gear.equipped == old_set.equipped and gear.owned == old_set.owned,"All original items survive and no item is equipped on load")
	check(gear.drop_log[egg] == {"normal":0,"shiny":1,"shiny_plus":0}, "Old shiny ownership implies one find, never two")
	_check_icon_cells(gear)
	_check_boot_flex(gear)
	_check_ankle_masks()
	check(gear.previous_items().size() == 12 and gear.colors.has(egg) and gear.unseen.has(egg), "Original finds keep their colors and remain accessible")
	check(not Normalizers.payload_regresses_game_progress({"arena_gear":old_set},{"arena_gear":gear.for_save()},[]),"Migration preserves the original item keys")
	gear.toggle(egg)
	gear.toggle(egg)
	check(gear.equipped.get("shield") == egg, "Retired drops can still be worn")
	# Toggling it above acknowledged the find. Load the unread record again.
	gear.restore(old_set)
	gear.open()
	check(gear.showing() and gear.panel._item().key == egg, "Inventory opens the newest previous find")
	gear.panel.equip_button.pressed.emit()
	check(not gear.equipped.has("shield"), "Previous gear can be removed in the panel")
	gear.restore({"owned":{egg:1,cap:0.5,goblin:4,"missing":2}, "equipped":{"cap":egg},"colors":{egg:true},"unseen":[egg,cap,"missing"]})
	check(gear.owned.keys() == [egg] and gear.equipped.is_empty() and gear.colors.is_empty() and gear.unseen.keys() == [egg],"Invalid gear is isolated")
	check(not gear.showing(), "Changing profiles closes the old panel")
	check(gear.drop_log == {egg:{"normal":1,"shiny":0,"shiny_plus":0},"missing":{"normal":0,"shiny":1,"shiny_plus":0}}, "Unknown gear and legacy ownership survive migration")
	gear.restore({"owned":{egg:1,"missing":2},"drop_log":{egg:{"normal":-1,"shiny":"x"},"missing":{"normal":8,"shiny":12},cap:{"normal":7}}})
	check(gear.drop_log == {egg:{"normal":1,"shiny":0,"shiny_plus":0},"missing":{"normal":8,"shiny":12,"shiny_plus":0}}, "Malformed data cannot inflate counters or invent items")
	var carried: Dictionary = gear.for_save()
	check(carried.owned == {egg:1,"missing":2} and not preload("res://scripts/gameplay/arena_gear.gd").regresses({"owned":{"missing":2}},carried),"Catalog gaps retain permanent gear without blocking saves")
	gear.restore({"owned":[],"equipped":1,"colors":"bad","unseen":false})
	check(gear.owned.is_empty() and gear.drop_log.is_empty() and gear.for_save().owned.is_empty(),"Malformed optional sections fail closed without leaking another profile")
	for key in gear.items:
		for rank in [gear.STANDARD, gear.SHINY, gear.SHINY_PLUS]:
			check(gear.collect(key, rank) and gear.owned[key] == rank, "Progress through each color "+key)
	check(gear.owned.size() == 36 and gear.colors.size() == 36 and gear.equipped.size() == 7, "All 108 appearances, one item equipped per type")
	gear.equip_best()
	check(is_equal_approx(gear.bonus("HP"),8.5) and is_equal_approx(gear.bonus("Damage"),7.0) and is_equal_approx(gear.bonus("Speed"),6.5), "Equipment stats combine once per type")
	check(gear.burst_bonus() == 36, "Best companion adds to Power Burst")
	gear.reset()
	gear.collect(other_cap)
	gear.collect(cap)
	check(gear.equipped.cap == other_cap and gear.auto_equip_mode == gear.BEST_IN_SLOT, "A weaker hat never displaces a better one by default")
	check(gear.comparison(cap).delta == -1.5 and gear.comparison(other_cap).is_empty() and gear.comparison(egg).is_empty(), "Compare only known, unworn pieces")
	gear.collect(other_cap, gear.SHINY)
	check(gear.equipped.cap == other_cap and gear.colors.has(other_cap), "A newly discovered shiny counts once")
	_test_modes(gear)
	_test_gear_panel(gear, cap, other_cap)
	print("ARENA_GEAR failures=",failures)
	game.free()
	quit(0 if failures.is_empty() else 1)

func _check_interval(gear, arena: String, key: String, rank: int, start: float, width: float) -> float:
	for relative in [0.00001, 0.5, 0.99999]:
		var result: Dictionary = gear.draw_drop(arena, start + relative * width)
		check(result.get("key") == key and result.get("rank") == rank, "Table bounds %s rank %s" % [key, rank])
	return start + width


func _test_shiny_plus(gear) -> void:
	var cap := "fight-chickens:cap"
	var stronger := "fight-giants:cap"
	gear.restore({"version":3, "owned":{cap:2}, "colors":{cap:true}, "drop_log":{cap:{"normal":7,"shiny":2}}})
	check(gear.colors[cap] == gear.SHINY and gear.drop_log[cap] == {"normal":7,"shiny":2,"shiny_plus":0}, "Migrate the old shiny without awarding a new color")
	gear.reset()
	check(gear.collect(cap, gear.SHINY_PLUS) and gear.equipped.cap == cap, "Shiny+ can be the first drop")
	check(gear.drop_log[cap] == {"normal":0,"shiny":0,"shiny_plus":1}, "Only the rolled appearance counts")
	gear.open("fight-chickens")
	var panel = gear.panel
	check(panel.color_button.caption == "Shiny+" and panel.cells[0].sparkles == 2, "Mark both shiny levels")
	for rank in [gear.STANDARD, gear.SHINY, gear.SHINY_PLUS]:
		panel.color_button.pressed.emit()
		check(panel.color_button.caption == gear.LABELS[rank] and panel.outfit.cap == gear.picture(cap, rank), "Cycle each unlocked color")
		check(gear.bonus("Damage") == 1.0, "Each appearance has the same stats")
	panel.dismiss.pressed.emit()
	gear.collect(stronger)
	check(gear.equipped.cap == stronger, "Best in Slot uses power even after Shiny+")
	gear.set_auto_equip_mode(gear.RAREST)
	gear.equip_best()
	check(gear.equipped.cap == cap, "Rarest uses Shiny+ odds")
	gear.toggle_color(cap)
	for rank in [gear.STANDARD, gear.SHINY, gear.SHINY_PLUS]:
		check(not gear.collect(cap, rank), "All three repeats grant XP after Shiny+")
	check(not gear.colors.has(cap) and not gear.unseen.has(cap), "Repeats preserve chosen color and read state")
	check(gear.repeat_xp(cap, gear.SHINY_PLUS) == 12 and gear.repeat_xp("fight-goblins:gloves", gear.SHINY_PLUS) == 260, "Shiny+ XP uses the real denominator")
	check(gear.drop_log[cap] == {"normal":1,"shiny":1,"shiny_plus":2}, "One count per appearance")
	var saved: Dictionary = gear.for_save()
	gear.restore(JSON.parse_string(JSON.stringify(saved)))
	check(saved == gear.for_save() and gear.picture(cap) == gear.picture(cap, gear.STANDARD), "Remember preferred normal after Shiny+")
	var reduced := saved.duplicate(true)
	reduced.drop_log[cap].shiny_plus -= 1
	check(gear.regresses(saved, reduced), "Protect lifetime Shiny+ counts")
	reduced.owned[cap] = gear.SHINY
	check(gear.regresses(saved, reduced), "Protect permanent Shiny+ ownership")
	gear.restore({"owned":{cap:2, "missing":3}, "colors":{cap:3}, "drop_log":{"missing":{"shiny_plus":4}}})
	check(not gear.colors.has(cap) and gear.for_save().owned.missing == 3 and gear.drop_log.missing.shiny_plus == 4, "Reject locked colors and preserve unlisted Shiny+")
	gear.reset()


func _test_modes(gear) -> void:
	var strong := "fight-giants:cap"
	var rare := "fight-guys:cap"
	var middle := "fight-cave-trolls:cap"
	gear.restore({"owned":{rare:1},"equipped":{"cap":rare},"auto_equip_new_drops":false})
	check(gear.auto_equip_mode == gear.MANUAL, "Older opt-out preserved")
	gear.collect(strong)
	check(gear.equipped.cap == rare and gear.bonus("Damage") == 2.5, "Manual keeps the weaker hat and unworn finds grant no power")
	gear.equip_best()
	check(gear.equipped.cap == strong and gear.auto_equip_mode == gear.MANUAL, "Manual one-time equip")
	gear.cycle_auto_equip_mode()
	check(gear.auto_equip_mode == gear.BEST_IN_SLOT, "Manual cycles to Best in Slot")
	gear.toggle(rare)
	gear.collect(middle)
	check(gear.equipped.cap == rare, "Only a true slot winner can replace a deliberate override")
	gear.equip_best()
	gear.cycle_auto_equip_mode()
	check(gear.equipped.cap == strong and gear.auto_equip_mode == gear.RAREST,"Changing the drop rule leaves the current outfit in place")
	gear.equip_best()
	check(gear.equipped.cap == rare and gear.bonus("Damage") == 2.5,"Rarest uses actual odds, never stacks")
	gear.collect(middle, gear.SHINY)
	check(gear.equipped.cap == middle and gear.bonus("Damage") == 3.5,"A rarer shiny can win by its actual odds")
	gear.toggle_color(middle)
	gear.equip_best()
	check(gear.equipped.cap == middle and not gear.colors.has(middle),"Changing the worn color preserves rarity and appearance")
	var saved: Dictionary = gear.for_save()
	gear.restore(JSON.parse_string(JSON.stringify(saved)))
	check(gear.for_save() == saved and gear.mode_name() == "Rarest", "Mode and choices survive reload")
	gear.cycle_auto_equip_mode()
	gear.set_auto_equip_mode("bad")
	check(gear.auto_equip_mode == gear.MANUAL,"Unknown modes do not enable automatic equipment")
	gear.restore({"auto_equip_mode":"bad","auto_equip_new_drops":true})
	check(gear.auto_equip_mode == gear.BEST_IN_SLOT,"Legacy ON uses stat upgrades")

func _test_drops(gear) -> void:
	const ARENA := "fight-giants"
	# A miss on the last hit, then boots, a miss, a shiny helm and duplicate boots.
	const CLEAR_SEED := 5812
	var expected := RandomNumberGenerator.new()
	gear.reset()
	gear.rng.seed = CLEAR_SEED
	check(gear.on_defeat(ARENA).is_empty() and gear.drop_log.is_empty(), "A missed roll creates neither a record nor XP")
	var first: Array = gear.roll_clear_bonus(ARENA)
	check(first.size() == 4 and first[0].fresh and first[1].is_empty() and first[2].fresh and first[2].rank == gear.SHINY and not first[3].fresh, "Resolve four dice in order")
	check(first[0].xp == 0 and first[2].xp == 0 and first[3].xp == 1, "Only the repeat within the same clear pays XP")
	check(gear.drop_log[first[0].key] == {"normal":2,"shiny":0,"shiny_plus":0} and gear.drop_log[first[2].key] == {"normal":0,"shiny":1,"shiny_plus":0}, "Bonus counts include copies and shiny-first finds")
	gear.reset()
	gear.rng.seed = 80178 # Same sequence, this time with a Shiny+ helm.
	check(gear.on_defeat(ARENA).is_empty(), "No loot on the final hit")
	var bonus: Array = gear.roll_clear_bonus(ARENA)
	check(bonus.size() == 4 and bonus[2].get("rank") == gear.SHINY_PLUS and bonus[2].fresh, "Shiny+ can drop from a clear")
	check(gear.drop_log.get("fight-giants:cap") == {"normal":0,"shiny":0,"shiny_plus":1}, "Count the Shiny+ bonus once")
	gear.reset()
	gear.rng.seed = 117
	expected.seed = 117
	for id in gear.arenas:
		var prior := 0
		for key in gear.arenas[id]:
			var standard: int = gear.repeat_xp(key)
			var shiny: int = gear.repeat_xp(key, gear.SHINY)
			check(standard >= prior and shiny > standard and gear.repeat_xp(key, gear.SHINY_PLUS) > shiny, "Rarer repeats earn more " + key)
			prior = standard
			gear.collect(key)
			gear.collect(key, gear.SHINY)
			gear.collect(key, gear.SHINY_PLUS)
	gear.equip_best()
	var outfit: Dictionary = gear.equipped.duplicate()
	var colors: Dictionary = gear.colors.duplicate()
	gear.unseen.clear()
	var tally: Dictionary = gear.drop_log.duplicate(true)
	for id in gear.arenas:
		for n in range(40):
			var results: Array = gear.roll_clear_bonus(id)
			check(results.size()==4, "Always four independent rolls")
			for result in results:
				var sample: Dictionary = gear.draw_drop(id,expected.randf())
				if sample.is_empty():
					check(result.is_empty(),"Preserve a miss")
					continue
				var color_key: String = gear.LOG_KEYS[sample.rank]
				tally[sample.key][color_key] += 1
				check(sample.key == result.key and sample.rank == result.rank and not result.fresh and result.xp == gear.repeat_xp(sample.key, sample.rank), "Same odds for claimed pieces")
	check(gear.drop_log == tally and gear.rng.state == expected.state, "No rerolls and exactly one count per drop")
	check(gear.equipped == outfit and gear.colors == colors and gear.unseen.is_empty(), "Repeats preserve equipment, colors and read status")
	check(gear.repeat_xp("fight-goblins:shield") == 1 and gear.repeat_xp("fight-goblins:gloves") == 26 and gear.repeat_xp("fight-goblins:gloves", gear.SHINY) == 82,"XP uses actual odds including the shiny multiplier")

	var runtime = game._fighting_runtime()
	var stage := preload("res://scripts/ui/blue_guy_chicken_brawl_stage.gd").new()
	root.add_child(stage)
	stage.size = Vector2(940,568)
	stage.setup_action(game._action_data("fight",ARENA))
	stage.set_meta("combat_action_id",ARENA)
	stage.setup_gear(gear)
	stage.set_active_fight(true)
	stage.set_process(false)
	stage.arena_cleared.connect(runtime._on_arena_cleared.bind(stage))
	var prior_xp := int(game.skills.fight.xp)
	var banked: Dictionary = runtime.arena_completion_xp_progress.duplicate()
	var remainder: float = runtime.fighting_display_xp_remainder
	gear.rng.seed = CLEAR_SEED
	var before: int = gear.rng.state
	runtime._on_arena_enemy_defeated(Vector2.ZERO,stage)
	check(gear.rng.state == before, "An inactive card never rolls")
	game.running_skill_id = "fight"
	game.running_action_id = ARENA
	runtime._on_arena_enemy_defeated(Vector2.ZERO,stage)
	stage._start_end_wave()
	stage.chickens.clear()
	stage.wave_spawn_remaining = 0
	stage._try_complete_end_wave()
	var after: int = gear.rng.state
	stage._try_complete_end_wave()
	var amount := 2 + int(gear.repeat_xp("fight-giants:cap", gear.SHINY))
	check(gear.rng.state == after and stage.clear_rolls.size() == 4, "Each complete final wave pays just once")
	check(int(game.skills.fight.xp) == prior_xp + amount,"Visible clear pays the sum of its actual repeats")
	check(stage.gear_drops.size() == 3, "Queue every repeat separately, including the two matching pieces")
	stage._step_gear_fx(0.7)
	check(stage.gear_drops[0].age == 0.0, "No item uses up its display time behind the bonus dice")
	stage._step_area_clear_restart(stage.AREA_CLEAR_RESTART_DELAY)
	for payout in [1, gear.repeat_xp("fight-giants:cap", gear.SHINY), 1]:
		stage._step_gear_fx(1.3)
		check(stage.gear_drops[0].xp == payout and stage.gear_drops[0].age < stage.REPEAT_DISSOLVE_AT, "See the intact repeat and its own XP together")
		stage._step_gear_fx(1.0)
		check(stage.gear_drops[0].age > stage.REPEAT_DISSOLVE_AT, "Payout stays visible after the repeat dissolves")
		stage._step_gear_fx(0.4)
		check(stage.gear_drops.is_empty() or stage.gear_drops[0].age == 0.0, "Every payout gets its full turn")
	check(stage.gear_drops.is_empty() and int(game.skills.fight.xp) == prior_xp + amount, "Animation never pays twice")
	stage.hide()
	gear.rng.seed = CLEAR_SEED
	for i in 5: runtime._on_arena_enemy_defeated(Vector2.ZERO,stage)
	check(int(game.skills.fight.xp) == prior_xp + 2 * amount and stage.gear_drops.is_empty(), "Hidden enemy rolls award the same XP without stale effects")
	check(runtime.arena_completion_xp_progress == banked and runtime.fighting_display_xp_remainder == remainder, "Repeat XP cannot accelerate medals or spend the hub remainder")
	game.running_skill_id = ""
	game.running_action_id = ""
	stage.free()
	gear.reset()


func _check_boot_flex(gear) -> void:
	const Art := preload("res://scripts/ui/arena_gear_art.gd")
	var boots: Dictionary = gear.items["fight-dragons:boots"]
	for rank in [gear.STANDARD, gear.SHINY, gear.SHINY_PLUS]:
		var texture: Texture2D = gear.picture(boots.key, rank)
		var uv_rect := Rect2(0, 0, 1, 1)
		if texture is AtlasTexture:
			var size: Vector2 = texture.atlas.get_size()
			uv_rect = Rect2(texture.region.position / size, texture.region.size / size)
		for pose in Art.Pose.values():
			for side in 2:
				var striking: bool = pose == Art.Pose.JAB or pose == Art.Pose.UPPERCUT
				var previous := PackedVector2Array()
				for step in (Art.FLEX_STEPS + 1 if striking else 1):
					var mesh := Art._boot_mesh(texture, pose, side, step)
					var arrays := mesh.surface_get_arrays(0)
					var vertices: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
					var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
					var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
					check(uvs[0].is_equal_approx(uv_rect.position) and uvs[-1].is_equal_approx(uv_rect.end), "Boot stays on the selected color and cell")
					if step > 0: check(vertices != previous, "Both boots flex through a strike")
					previous = vertices
					for i in range(0, indices.size(), 3):
						var a := vertices[indices[i]]
						var b := vertices[indices[i + 1]]
						var c := vertices[indices[i + 2]]
						if (b - a).cross(c - a) <= 0.0:
							check(false, "Folded boot in pose %d side %d step %d" % [pose, side, step])
							return


func _check_ankle_masks() -> void:
	const Art := preload("res://scripts/ui/arena_gear_art.gd")
	for pose in Art.Pose.values():
		var box := Rect2(-215, -365.5, 430, 430)
		var region := Rect2(0, 0, 1, 1)
		if pose == Art.Pose.PREVIEW:
			box = Rect2(-148.76, -272.73, 297.522, 297.522)
			region = Rect2(0, 0, 1.0 / 3.0, 0.5)
		var arrays := Art._body_mesh(pose, box, region).surface_get_arrays(0)
		var points: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		check(indices.size() == (points.size() - 2) * 3, "Every pose has a complete body")
		for i in points.size():
			var uv := region.position + (points[i] - box.position) * region.size / box.size
			check(uvs[i].is_equal_approx(uv), "Clipping feet does not stretch a frame")
		for joint in Art.ATTACHMENTS[pose].boots:
			check(not Geometry2D.is_point_in_polygon(Vector2(joint.x, joint.y), points), "Boot covers the original foot in pose " + str(pose))
		if pose == Art.Pose.GUARD:
			check(not Geometry2D.is_point_in_polygon(Vector2(-23, -10), points), "No blue heel beside the raised boot")
		if pose == Art.Pose.BRACE:
			check(Geometry2D.is_point_in_polygon(Vector2(71, -12), points), "Keep the supporting hand on the ground")


func _check_icon_cells(gear) -> void:
	const Art := preload("res://scripts/ui/arena_gear_art.gd")
	var baked := Art.new()
	var sheets := {}
	var cells := {}
	for item in gear.items.values():
		var icon: AtlasTexture = gear.art.texture(item)
		if not sheets.has(item.slot):
			var image := icon.atlas.get_image()
			if image.is_compressed(): image.decompress()
			sheets[item.slot] = image
			cells[item.slot] = []
		var sheet: Image = sheets[item.slot]
		var rect := Rect2i(icon.region)
		check(not cells[item.slot].has(rect), "Distinct gear artwork "+item.key)
		cells[item.slot].append(rect)
		if not Rect2i(Vector2i.ZERO, sheet.get_size()).encloses(rect):
			check(false, "Gear icon outside its sheet "+item.key)
			continue
		# Guard the outer pixel against accidental bits of adjacent equipment.
		var clear := true
		for x in range(rect.position.x, rect.end.x):
			if maxi(sheet.get_pixel(x,rect.position.y).a8, sheet.get_pixel(x,rect.end.y-1).a8) > 32: clear = false
		for y in range(rect.position.y, rect.end.y):
			if maxi(sheet.get_pixel(rect.position.x,y).a8, sheet.get_pixel(rect.end.x-1,y).a8) > 32: clear = false
		check(clear, "Gear icon has art on its edge "+item.key)
		if item.odds > 0:
			var normal := sheet.get_region(rect)
			normal.convert(Image.FORMAT_RGBA8)
			# Compare mip levels made from the individual cell, not from the full atlas.
			normal.generate_mipmaps()
			var source := normal.get_data()
			var previous := source
			for variant in Art.PAGES:
				var picture := baked.mystery(item) if variant == Art.OUTLINES else baked.texture(item, variant)
				check(not baked.icons.has(item.key), "Load baked %s without the source sheet %s" % [variant, item.key])
				var expected: Texture2D = gear.art.make_variant(item, variant)
				check(picture.get_size() == expected.get_size() and picture.get_image().get_data() == expected.get_image().get_data(), "Rebuild %s for %s" % [variant, item.key])
				if variant == Art.OUTLINES:
					_check_outline(picture, item.key)
					continue
				var pixels := picture.get_image().get_data()
				check(pixels.size() == source.size(), "All mip levels "+item.key)
				check(pixels != source and pixels != previous, "Distinct color "+item.key)
				for offset in range(3, mini(source.size(), pixels.size()), 4):
					if pixels[offset] != source[offset]:
						check(false, "Palette changed silhouette "+item.key)
						break
				previous = pixels


func _check_outline(picture: Texture2D, key: String) -> void:
	var gray := picture.get_image()
	check(Rect2i(Vector2i.ZERO, gray.get_size()).grow(-1).encloses(gray.get_used_rect()), "Outline has an unclipped rim " + key)
	var pixels := gray.get_data()
	var dark := false
	var light := false
	for p in range(0, gray.get_width() * gray.get_height() * 4, 4):
		if pixels[p + 3] < 240: continue
		if pixels[p] != pixels[p + 1] or pixels[p] != pixels[p + 2]:
			check(false, "A locked outline must not reveal a color " + key)
			break
		if pixels[p] < 120: dark = true
		if pixels[p] > 180: light = true
	check(dark and light, "The outline separates from the interior " + key)

func _test_gear_panel(gear, cap: String, other_cap: String) -> void:
	gear.reset()
	gear.open("fight-chickens")
	var panel = gear.panel
	check(gear.showing() and panel.is_in_group("modal_overlay"), "Gear protects the underlying activity")
	check(panel.auto_equip_button.disabled and not panel.equip_button.visible, "Empty collection has no equipment actions")
	const Formatting := preload("res://scripts/core/formatting.gd")
	check(Formatting.drop_rate(20400) == "1 in 20,400" and Formatting.drop_rate(0).is_empty(), "Format base odds and skip retired gear")
	check(Formatting.grouped_digits(2040000) == "2,040,000", "The table displays the exact Shiny+ denominator")
	var outlines := {}
	for i in panel.cells.size():
		var cell = panel.cells[i]
		var item: Dictionary = gear.items[panel.pages[panel.page][i]]
		check(cell.picture != null and cell.locked and cell.caption.is_empty(), "Unknown drops show outlines")
		check(cell.picture == gear.art.mystery(item) and cell.picture != gear.art.texture(item), "Both views share a hidden item outline")
		check(not outlines.has(cell.picture), "Each item has its own outline")
		outlines[cell.picture] = true
	check(gear.owned.is_empty() and gear.drop_log.is_empty(), "Showing the rates does not award anything")
	gear.set_auto_equip_new_drops(false)
	gear.collect(cap)
	gear.collect(other_cap)
	gear.collect("fight-goblins:gloves")
	check(not panel.auto_equip_button.disabled and gear.equipped.is_empty(), "A new drop enables Auto Equip without forcing a change")
	check(panel.cells[0].picture == gear.art.texture(gear.items[cap]) and panel.cells[0].caption.is_empty() and not panel.cells[0].locked, "Discovering gear reveals that cell")
	panel.cells[0].pressed.emit()
	panel.equip_button.pressed.emit()
	check(gear.equipped.get("cap") == cap and panel.equip_button.caption == "Remove", "Manual Equip wears an older hat")
	panel.equip_button.pressed.emit()
	check(gear.equipped.is_empty() and panel.equip_button.caption == "Equip", "Remove clears the type")
	panel.auto_equip_button.pressed.emit()
	var best: Dictionary = gear.equipped.duplicate()
	check(best == {"cap":other_cap, "gloves":"fight-goblins:gloves"}, "Auto Equip considers all arenas")
	check(not gear.auto_equip_new_drops, "One-time equip leaves the toggle off")
	panel.auto_equip_button.pressed.emit()
	check(best == gear.equipped, "Pressing Auto Equip twice keeps the outfit")
	# Reopen with multiple arenas available, as after a fight on a new page.
	panel.dismiss.pressed.emit()
	gear.open("fight-chickens")
	panel = gear.panel
	check(panel.pages.size() > 1, "Finds from other arenas enable browsing")
	var original: Dictionary = gear.for_save()
	panel.rates_button.pressed.emit()
	check(panel.rates_button.selected and panel.showing_log and not panel.log_button.selected, "Gear opens Drop Rates directly")
	var rates_page: int = panel.log_page
	panel.next.pressed.emit()
	check(panel.rates_button.selected and panel.log_page != rates_page and gear.for_save() == original, "Browsing per-roll odds preserves the save")
	panel.log_button.pressed.emit()
	check(not panel.rates_button.selected and panel.showing_log and panel.log_page != rates_page, "Compare odds and counts in the same arena")
	panel.gear_tab.pressed.emit()
	check(not panel.showing_log and panel._item().key == cap, "Rates returns to the original selection")
	panel.log_button.pressed.emit()
	check(panel.showing_log and not panel.equip_button.visible and not panel.auto_equip_button.visible and not panel.preview.visible,"Log covers gear controls")
	panel.next.pressed.emit()
	check(gear.for_save() == original and panel._item().key == cap,"Log browsing never equips or acknowledges an item")
	panel.gear_tab.pressed.emit()
	check(not panel.showing_log and panel._item().key == cap and panel.preview.visible,"Return to selection")
	panel.dismiss.pressed.emit()
	check(not gear.showing(), "Close returns to the activity")
	var stage := preload("res://scripts/ui/blue_guy_chicken_brawl_stage.gd").new()
	root.add_child(stage)
	stage.set_process(false)
	stage.set_meta("combat_action_id", "fight-chickens")
	stage.setup_gear(gear)
	check(gear.collect(cap, gear.SHINY) and gear.equipped == best and not gear.colors.has(cap), "Keep the normal appearance while auto-equipping is off")
	stage.show_gear_drop(Vector2.ZERO, {"key":cap, "rank":gear.SHINY})
	check(stage.gear_drops.front().rank == gear.SHINY and stage.gear_drops.front().title == "Shiny Rooster Cap" and stage.gear_drops.front().odds == 120, "The drop celebrates the newly discovered variant")
	check(gear.collect(cap, gear.SHINY_PLUS) and gear.equipped == best and not gear.colors.has(cap), "Manual preserves the outfit after Shiny+")
	stage.show_gear_drop(Vector2.ZERO, {"key":cap, "rank":gear.SHINY_PLUS})
	var plus: Dictionary = stage.gear_drops.back()
	check(plus.title == "Shiny+ Rooster Cap" and plus.odds == 1200 and plus.texture == gear.picture(cap, gear.SHINY_PLUS), "Show the actual prize and odds")
	stage.free()


func _test_stage(gear, shield: String) -> void:
	var stage := preload("res://scripts/ui/blue_guy_chicken_brawl_stage.gd").new()
	stage.arena_shape = "diamond"
	root.add_child(stage)
	stage.set_process(false)
	stage.setup_action(game._action_data("fight","fight-chickens"))
	stage.size = Vector2(940, 568)
	stage.active = true
	var scale := stage._stage_scale()
	var plate := stage._diamond_stats_plate_draw_rect(scale)
	var tip := stage._diamond_arena_points()[2] + stage._diamond_depth_offset(scale)
	check(plate.end.x < stage.size.x * 0.4 and plate.end.y < tip.y, "Stats stay inside the lower-left arena edge")
	check(not stage.try_handle_primary_tap(plate.position + Vector2(175, 48)), "Arena floor above the stats does not fold them")
	check(stage.try_handle_primary_tap(plate.end - Vector2(70, 5)) and stage.diamond_stats_tucked, "Tapping the bottom of the panel folds it")
	var tucked := stage._diamond_stats_plate_draw_rect(scale)
	check(plate.grow(0.01).encloses(tucked) and tucked.size.y < plate.size.y, "Folded corner stays within the original panel")
	check(stage.try_handle_primary_tap(Vector2(tucked.position.x + 24, tucked.end.y - 24)) and not stage.diamond_stats_tucked, "Tapping the folded corner reopens stats")
	# Stopping a fight can park the card without a single additional frame.
	for amount in [1.0, 0.32]:
		stage.active = true
		stage.cover_open_amount = amount
		stage._add_float("+2 XP", Vector2.ZERO, Color.WHITE)
		check(stage.float_labels[0].visible, "XP visible during the fight")
		stage.set_active_fight(false)
		check(stage.cover_open_amount == 0.0 and not stage.is_processing(), "Idle portrait returns before the card sleeps")
		check(not stage.float_labels[0].visible, "No XP label frozen over the idle portrait")
	stage.setup_fighting_level(17)
	var base_hp := stage._hero_max_hp()
	var base_damage := stage._hero_attack_damage_min()
	var base_speed := stage._hero_attack_interval()
	stage.setup_gear(gear, false)
	check(stage._hero_max_hp() > base_hp and stage._hero_attack_damage_min() > base_damage, "Stats affect live combat")
	stage.hero_hp = stage._hero_max_hp()*0.42
	var shiny_hp := stage._hero_max_hp()
	gear.toggle_color(shield)
	check(is_equal_approx(stage._hero_max_hp(),shiny_hp),"No shiny stat bonus")
	for n in range(14): gear.toggle(shield)
	check(is_equal_approx(stage.hero_hp / stage._hero_max_hp(),0.42),"No free heal on equip")
	stage.hero_hp = 0
	gear.toggle(shield)
	check(stage.hero_hp == 0,"Gear cannot revive a knockout")
	gear.toggle(shield)
	var before := stage.burst_multiplier
	gear.collect("fight-chickens:companion")
	gear.collect("fight-chickens:cape")
	check(stage._hero_attack_interval() < base_speed and stage.burst_multiplier > before,"Companion and cape affect only their own stats")
	gear.toggle_color(shield)
	_test_hero_poses(stage)
	stage.free()


func _test_hero_poses(stage) -> void:
	const Pose := preload("res://scripts/ui/arena_gear_art.gd").Pose
	stage._ensure_runtime_assets_loaded()
	check(stage.blue_guy_ko_frames.size() == 6 and not stage.blue_guy_ko_frames.has(null), "Six knockout drawings")
	stage.hero_attack_timer = 0.0
	check(stage._hero_pose() == Pose.GUARD, "Both feet in guard")
	stage.hero_attack_timer = 0.18
	check(stage._hero_pose() == Pose.JAB, "Plant both feet on a jab")
	stage.hero_attack_is_uppercut = true
	check(stage._hero_pose() == Pose.UPPERCUT, "Tuck feet on uppercut")
	var fall := [Pose.KNEEL, Pose.STAGGER, Pose.REEL, Pose.BUCKLE, Pose.BRACE, Pose.DOWN]
	for i in fall.size():
		stage.hero_ko_timer = stage.HERO_KO_DURATION - (i + 0.5) * stage.HERO_KO_FALL_SECONDS / fall.size()
		check(stage._hero_pose() == fall[i], "Knockout interrupts an attack at drawing " + str(i + 1))
	for facing in [-1, 1]:
		stage.hero_ko_timer = 0.0
		stage.hero_pos = stage.HERO_START
		stage._start_hero_toss(stage.hero_pos - Vector2(facing * 0.2, 0))
		check(stage.hero_facing == facing and stage._hero_pose() == Pose.KNEEL, "Launch direction")
		stage._step_hero_toss(0.19)
		check(stage._hero_pose() == Pose.DOWN, "Roll around torso at apex")
		stage._step_hero_toss(0.71)
		check(stage._hero_pose() == Pose.BUCKLE, "Push up after landing")
		stage._step_hero_toss(0.25)
		check(stage._hero_pose() == Pose.GUARD, "Finish throw standing")
	# A fatal pounce freezes the throw clock. The knockout clock must
	# complete the flight, hold the landing and let him stand up only once.
	stage.hero_pos = stage.HERO_START
	stage._start_hero_toss(Vector2(0.25, 0.55))
	for elapsed in [0.19, 0.72, 1.1, 1.9, 2.75]:
		stage.hero_ko_timer = stage.HERO_KO_DURATION - elapsed
		check(stage._hero_pose() == Pose.DOWN, "Stay down until recovery")
		if elapsed > stage.GIANT_TOSS_TRAVEL_SECONDS:
			check(stage._hero_toss_position(stage._hero_toss_elapsed()).is_equal_approx(stage.hero_toss_target), "Lethal throw reaches landing")
	var recovery := [Pose.BRACE, Pose.BUCKLE, Pose.KNEEL, Pose.GUARD]
	for i in recovery.size():
		stage.hero_ko_timer = [0.49, 0.31, 0.14, 0.03][i]
		check(stage._hero_pose() == recovery[i], "One recovery at drawing " + str(i + 1))
