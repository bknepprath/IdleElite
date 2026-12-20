extends SceneTree

const Skills = preload("res://scripts/progression/skill_state.gd")
const Normalizers = preload("res://scripts/save_state/normalizers.gd")

var game
var p
var net
var mats
var hauls := []
var batches := []
var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error(label)


func _run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_HEADLESS_BOOT_SMOKE", "1")
	AudioServer.set_bus_mute(0, true)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	game._test_state_runtime()._god_mode_unlock_actions_state()
	p = game._production_runtime()
	net = p.river_net
	mats = game.material_runtime
	for skill in game.skills:
		game.skills[skill] = {"xp": Skills.xp_for_level(99), "level": 99}
	for id in p.automation.recipes:
		game.built_modules["build:" + id] = true
		game._activity_unlock_runtime()._mark_action_manually_unlocked("build", id)
	net.hauled.connect(func(items): hauls.append(items))
	p.order_completed.connect(func(id): batches.append(id))
	_costs_and_pause()
	_caps_and_storage()
	_fishing_priority()
	_linked_orders()
	_hive()
	_full_bottle_storage()
	_full_chain()
	_save_guards()
	_hook_compatibility()
	print("RIVER_NET failures=", failures)
	await game._app_lifecycle_runtime().shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func _fresh(tier := 0) -> void:
	p.reset()
	for id in mats.material_defs: mats.set_amount(id, 0)
	hauls.clear()
	batches.clear()
	p.state.wheel_built = true
	p.state.wheel_clearance = 8
	p.state.wheel_progress = 8
	net.level = tier
	if tier > 0: net.toggle()


func _costs_and_pause() -> void:
	_fresh()
	mats.set_amount("wooden-parts", 4)
	mats.set_amount("lens", 2)
	p.state.wheel_built = false
	check(not net.upgrade(), "Cannot bypass repair")
	p.state.wheel_built = true
	mats.set_amount("lens", 1)
	check(not net.upgrade() and mats.amount("wooden-parts") == 4, "No partial debit")
	mats.set_amount("lens", 2)
	check(net.upgrade() and net.level == 1 and not net.enabled, "First purchase requires deliberate activation")
	check(mats.amount("lens") == 0 and mats.amount("wooden-parts") == 0, "Both upgrade costs paid once")
	mats.set_amount("bait", 1)
	p.advance_queue(900)
	check(mats.amount("bait") == 1 and net.elapsed == 0, "No bait spent or time banked while off")
	net.toggle()
	p.advance_queue(30)
	check(net.progress() == 0.5 and p.next_queue_seconds() == 30, "Net alone advances on wall time")
	net.toggle()
	p.advance_queue(300)
	net.toggle()
	mats.spend_amount("bait", 1)
	p.advance_queue(180)
	check(net.elapsed == 30 and hauls.is_empty(), "An angler can take the last bait without getting a free haul")
	mats.set_amount("bait", 5)
	mats.set_amount("wooden-parts", 36)
	mats.set_amount("lens", 12)
	check(net.upgrade() and net.enabled and net.progress() == 0.5 and net.elapsed == 22.5, "Upgrade preserves fractional progress")
	check(net.upgrade() and not net.upgrade() and net.elapsed == 15 and net.next_upgrade().is_empty(), "Third level caps upgrades")
	p.advance_queue(14.9)
	check(hauls.is_empty(), "No early payout")
	p.advance_queue(0.1)
	check(mats.amount("bait") == 4 and mats.amount("sand") == 6 and mats.amount("softwood") == 3 and hauls.size() == 1, "One bait per delivery")


func _caps_and_storage() -> void:
	_fresh(1)
	mats.set_amount("sand", 124)
	mats.set_amount("softwood", 23)
	mats.set_amount("bait", 4)
	p.advance_queue(9000)
	check(hauls == [{"softwood": 1}] and net.full(), "One full shelf never blocks the other")
	check(mats.amount("sand") == 124 and mats.amount("bait") == 3 and net.elapsed == 0, "No stock destroyed or time banked at capacity")
	mats.spend_amount("sand", 101)
	p.advance_queue(59.99)
	check(mats.amount("sand") == 23, "Full storage cannot bank haul time")
	p.advance_queue(0.01)
	check(mats.amount("sand") == 24 and mats.amount("softwood") == 24 and mats.amount("bait") == 2, "Final partial catch fits")
	_fresh(3)
	mats.set_amount("bait", 200)
	p.advance_queue(86400)
	check(mats.amount("sand") == 96 and mats.amount("softwood") == 96 and mats.amount("bait") == 168, "A full day cannot overdraw bait")


func _fishing_priority() -> void:
	_fresh(1)
	mats.set_amount("spyglass", 1)
	mats.set_amount("bait", 4)
	p.toggle_bait("river-bend")
	game.running_skill_id = "fishing"
	game.running_action_id = "river-bend"
	p.advance_queue(180.0)
	check(mats.amount("bait") == 3 and hauls.size() == 1, "The net leaves one batch for an active baited Fishing spot")
	p.fishing_success("river-bend")
	check(mats.amount("bait") == 2 and mats.amount("pearl-scale") == 1, "The player can spend reserved bait")
	game.running_skill_id = ""
	game.running_action_id = ""
	p.advance_queue(60.0)
	check(mats.amount("bait") == 1 and hauls.size() == 2, "Stopping Fishing immediately returns preference to the net")


func _linked_orders() -> void:
	_fresh()
	mats.set_amount("sand", 8)
	p.set_target("grind-lens", 10)
	p.advance_queue(100)
	check(mats.amount("sand") == 8, "Old targets alone do not spend extra inputs")
	net.level = 1
	net.toggle()
	mats.set_amount("berries", 1)
	mats.set_amount("honey", 1)
	check(p.enqueue("mix-fishing-bait"), "Manual work before linked recipe")
	p.advance_queue(3.6)
	check(batches == ["mix-fishing-bait"] and mats.amount("bait") == 3, "Manual batch finishes first")
	p.advance_queue(25)
	check(mats.amount("lens") == 1 and mats.amount("sand") == 0 and mats.amount("glass") == 0, "Lens order smelts exactly four missing panes")
	check(p.target("melt-sand") == 0 and p.target("grind-lens") == 10, "Linked jobs never rewrite Keep settings")
	p.set_target("grind-lens", 0)
	p.advance_queue(96)
	check(mats.amount("sand") == 4 and mats.amount("softwood") == 2 and mats.amount("lens") == 1, "Turning Keep off halts conversion")
	_fresh(2)
	game.built_modules.erase("build:melt-sand")
	mats.set_amount("sand", 24)
	p.set_target("shape-bottles", 10)
	p.advance_queue(130)
	check(mats.amount("sand") == 24 and mats.amount("empty-bottle") == 0, "A linked order cannot bypass an unbuilt kiln")
	game.built_modules["build:melt-sand"] = true
	_fresh(1)
	mats.set_amount("bait", 20)
	for id in ["shape-bottles", "grind-lens", "carve-spyglass-tube"]: p.set_target(id, 50)
	p.advance_queue(136)
	check(mats.amount("empty-bottle") == 1 and mats.amount("glass") == 1, "Keep glass for a lens after the first bottle")
	p.restore(JSON.parse_string(JSON.stringify(p.for_save())))
	p.advance_queue(186)
	check(mats.amount("lens") == 1 and mats.amount("empty-bottle") == 1, "Lens completes within five hauls despite a 50-bottle order")
	p.advance_queue(60)
	check(mats.amount("empty-bottle") == 2, "Bottles get the next pane after a lens")
	p.set_target("grind-lens", 0)
	p.advance_queue(60)
	check(mats.amount("empty-bottle") == 3, "Cancelled lens orders no longer hold a pane")


func _hive() -> void:
	_fresh()
	var orchard = p.orchard
	mats.set_amount("empty-bottle", 84)
	p.state.wheel_built = false
	check(orchard.upgrade("hive") and not orchard.upgrade("hive"), "Only the first hive works before wheel repair")
	p.state.wheel_built = true
	check(orchard.upgrade("hive") and orchard.upgrade("hive") and not orchard.upgrade("hive"), "All three hive levels reachable")
	var upgraded: Dictionary = JSON.parse_string(JSON.stringify(p.for_save()))
	check(upgraded.orchard.upgrades.hive == 1 and upgraded.orchard.hive_level == 3, "Old clients can still read an owned hive")
	var basic := upgraded.duplicate(true)
	basic.orchard.erase("hive_level")
	check(p.permanent_progress_regresses(upgraded, basic) and not p.permanent_progress_regresses(basic, upgraded), "Protect advanced hives across saves")
	for wrong in [0, -1, 4, "3", false, 2.5, [], INF, NAN]:
		basic.orchard.hive_level = wrong
		p.restore(basic)
		check(orchard.upgrades.hive == 1, "Bad extension preserves the base hive")
	basic.orchard.hive_level = 3
	basic.orchard.upgrades.erase("hive")
	p.restore(basic)
	check(not orchard.upgrades.has("hive"), "An extension alone cannot create a hive")
	p.restore(upgraded)
	check(orchard.upgrades.hive == 3, "The paid hive level survives a JSON round trip")
	check(mats.amount("empty-bottle") == 0, "Hive price charged once at each level")
	orchard.upgrades.basket = 3
	orchard.row = 3
	mats.set_amount("empty-bottle", 1)
	p.state.bottling = true
	var harvest: Dictionary = orchard.harvest(1, false, false)
	check(harvest.get("bottled-honey", 0) == 1 and harvest.get("honey", 0) == 2, "Split loose and bottled honey receipts")
	mats.set_amount("honey", 10)
	orchard.row = 3
	orchard.harvest(1, true, false)
	check(mats.amount("honey") == 11 and mats.amount("bottled-honey") == 1, "Multiple honey never exceeds shared cap")
	_fresh(2)
	orchard.upgrades = {"hive": 3, "basket": 3}
	orchard.row = 3
	mats.set_amount("empty-bottle", 3)
	mats.set_amount("bait", 8)
	p.state.bottling = true
	p.set_target("mix-fishing-bait", 10)
	net.toggle()
	orchard.harvest(1, true, false)
	check(not net.enabled and mats.amount("honey") == 1 and mats.amount("bottled-honey") == 2 and mats.amount("empty-bottle") == 1, "Bait order keeps one fresh honey even with the net paused")


func _full_bottle_storage() -> void:
	for bottle in [false, true]:
		_fresh()
		var orchard = p.orchard
		orchard.upgrades = {"picker": 1, "basket": 3, "hive": 3}
		orchard.enabled = true
		p.state.bottling = bottle
		mats.set_amount("berries", 48)
		mats.set_amount("bottled-honey", 12)
		mats.set_amount("empty-bottle", 10)
		check(orchard.full(), "With no orders a full hive rests")
		p.set_target("mix-fishing-bait", 10)
		p.advance_queue(180.0)
		check(p.current_order() == "mix-fishing-bait" and mats.amount("berries") == 47, "The next field pays the mixer with a fresh honey and one berry")
		check(mats.amount("honey") == 0 and mats.amount("bottled-honey") == 12, "Sealed stock stays intact without exceeding the honey cap")
		p.restore(JSON.parse_string(JSON.stringify(p.for_save())))
		p.advance_queue(820.0)
		check(mats.amount("bait") == 12 and orchard.full(), "A direct batch survives a save and production stops when the order is met")
		check(mats.amount("empty-bottle") == 10 and mats.amount("bottled-honey") == 12 and mats.amount("honey") == 0, "Full shelves neither create nor open bottles")


func _automated() -> void:
	_fresh(1)
	p.orchard.upgrades = {"hive": 1, "basket": 3, "picker": 1}
	p.orchard.enabled = true
	for id in ["mix-fishing-bait", "shape-bottles", "grind-lens", "carve-spyglass-tube"]:
		check(p.set_target(id, 10), "Set " + id)


func _snapshot() -> Array:
	return [mats.save_wallet(), p.orchard.row, roundi(1000 * p.orchard.elapsed), roundi(1000 * net.elapsed), p.state.targets.duplicate(), p.current_order(), roundi(1000 * p.order_progress()), p.state.cursor]


func _full_chain() -> void:
	_automated()
	var xp: Dictionary = game.skills.duplicate(true)
	var mastery: Dictionary = game.mastery.duplicate(true)
	p.advance_queue(180)
	check(mats.amount("honey") == 1 and mats.amount("bait") == 0 and net.elapsed == 0, "First field cannot retroactively feed the net")
	p.advance_queue(3.6)
	check(mats.amount("bait") == 3 and net.elapsed == 0, "First bait ready after mixing")
	p.advance_queue(59.99)
	check(mats.amount("sand") == 0, "No early sand in a new chain")
	p.advance_queue(0.01)
	check(mats.amount("sand") == 2 and mats.amount("softwood") == 1 and mats.amount("bait") == 2, "Orchard fed the first net haul")
	_automated()
	for i in 14400: p.advance_queue(0.25)
	var live := _snapshot()
	print("RIVER_HOUR ", live, " hauls=", hauls.size(), " batches=", batches.size())
	for id in ["lens", "empty-bottle", "wooden-parts"]:
		check(mats.amount(id) > 0, "Self-fed output " + id)
	check(mats.amount("wooden-parts") >= 4 and mats.amount("lens") >= 2, "Enough to build another net from no starting materials")
	check(not batches.is_empty() and not hauls.is_empty(), "Live deliveries are visible")
	_automated()
	p.offline_tracking = true
	p.offline_advanced = 0
	p.advance_queue(3600)
	p.offline_tracking = false
	check(live == _snapshot(), "An hour away matches 14,400 live updates")
	check(p.offline_advanced == 3600 and hauls.is_empty() and batches.is_empty(), "No double time or replayed effects")
	check(xp == game.skills and mastery == game.mastery, "No passive skill or medal XP")
	var save = game._save_runtime()
	_automated()
	var initial: Dictionary = save._save_payload(game._unix_now())
	game.offline_progress_enabled = false
	save._apply_offline_progress(game._unix_now() - 3600)
	check(net.elapsed == 0 and mats.amount("berries") == 0, "Offline toggle respected")
	save._load_game_core(initial)
	game.offline_progress_enabled = true
	save._apply_offline_progress(game._unix_now() - 3600)
	check(mats.amount("empty-bottle") >= 10 and mats.amount("lens") >= 8, "Real absence pipeline advances the chain")
	var resumed: Dictionary = save._save_payload(game._unix_now())
	save._load_game_core(JSON.parse_string(JSON.stringify(resumed)))
	check(mats.amount("empty-bottle") >= 10 and p.target("mix-fishing-bait") == 10, "Finished stock and targets persist")


func _hook_compatibility() -> void:
	_fresh()
	for id in ["spyglass", "berries", "honey"]: mats.set_amount(id, 1)
	mats.set_amount("bait", 6)
	p.toggle_bait("river-bend")
	check(p.enqueue("mix-fishing-bait"), "Old recipe ID still queues a batch")
	p.set_target("mix-fishing-bait", 25)
	p.advance_queue(1.0)
	var key := "build:mix-fishing-bait"
	game.mastery[key] = {"level": 2, "xp": MasteryState.xp_for_level(2)}
	var save = game._save_runtime()
	var profile: Dictionary = JSON.parse_string(JSON.stringify(save._save_payload(game._unix_now())))
	profile.production.erase("river_net")
	profile.production.erase("medal_lens")
	profile.production.erase("last_glass_order")
	save._load_game_core(profile)
	check(mats.display_name("bait") == "Honeyberry Hook" and mats.amount("bait") == 6, "Legacy bait appears as Honeyberry Hooks")
	check(p.bait_active("river-bend") and p.target("mix-fishing-bait") == 25, "Hook locations and Keep choices survive")
	check(MasteryState.level(game.mastery, key) == 2, "Hook mastery survives the rename")
	check(p.current_order() == "mix-fishing-bait", "Prepaid hook batch survives")
	p.advance_queue(2.61)
	check(mats.amount("bait") == 9 and mats.amount("berries") == 0 and mats.amount("honey") == 0, "Finish the original batch once at the usual price")


func _save_guards() -> void:
	_fresh(2)
	mats.set_amount("bait", 1)
	mats.set_amount("sand", 2)
	p.enqueue("melt-sand")
	p.advance_queue(2.25)
	var save = game._save_runtime()
	var paid: Dictionary = JSON.parse_string(JSON.stringify(save._save_payload(game._unix_now())))
	save._load_game_core(paid.duplicate(true))
	check(net.level == 2 and net.enabled and net.elapsed == 2.25 and p.order_progress() == 0.45, "Real loader restores net and prepaid job")
	p.advance_queue(42.75)
	check(mats.amount("glass") == 1 and mats.amount("sand") == 4 and mats.amount("bait") == 0, "Paid jobs and saved elapsed time settle exactly once")
	var stale := paid.duplicate(true)
	stale.production.river_net.level = 1
	check(Normalizers.payload_regresses_game_progress(paid, stale, game.skill_defs), "Do not overwrite a permanent upgrade")
	var legacy: Dictionary = paid.production.duplicate(true)
	legacy.erase("river_net")
	p.restore(legacy)
	check(net.level == 0 and not net.enabled and p.current_order() == "melt-sand", "Old profiles preserve their queue with net off")
	for level in [null, -1, 0, 1.2, 4, "2", {}, true, NAN, INF]:
		var invalid := {"wheel_built": true, "river_net": {"level": level, "enabled": true, "elapsed": 45}}
		p.restore(invalid)
		check(net.level == 0 and not net.enabled and not p.permanent_progress_regresses(invalid, legacy), "Invalid level cannot grant items or block a future save")
	p.restore({"wheel_built": true, "river_net": {"level": 3, "enabled": "on", "elapsed": 30}})
	check(net.level == 3 and not net.enabled and net.elapsed == 0, "Bad timers or switches cannot pay out")
	p.restore({"wheel_built": false, "river_net": {"level": 2, "enabled": true, "elapsed": 4}})
	check(net.level == 0 and not net.enabled, "No working net without a wheel")
