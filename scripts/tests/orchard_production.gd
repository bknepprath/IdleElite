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
	game._test_state_runtime()._god_mode_unlock_onboarding_state()
	for skill in game.skills:
		game.skills[skill].xp = preload("res://scripts/progression/skill_state.gd").xp_for_level(99)
		game.skills[skill].level = 99
	var production = game._production_runtime()
	var orchard = production.orchard
	for id in production.automation.recipes:
		game.built_modules["build:"+id] = true
		game._activity_unlock_runtime()._mark_action_manually_unlocked("build",id)
	game._activity_unlock_runtime()._mark_action_manually_unlocked("woodcutting",orchard.ACTION)
	var action: Dictionary = game._action_data("woodcutting",orchard.ACTION)
	var mats = game.material_runtime
	check(orchard.accessible() and action.production.orchard,"Orchard is a normal woodcutting activity")
	check(not orchard.upgrade("hive") and not orchard.upgrade("missing"),"No upgrades without materials")
	for key in orchard.UPGRADE_LIMITS:
		check(orchard.rules.upgrades[key].size() == orchard.UPGRADE_LIMITS[key],"Upgrade cap "+key)
	var actions = game._action_runtime()
	mats.set_amount("berries",0)
	for i in 3:
		actions._award_action_mat_rewards(action,1.0,orchard.SKILL)
	check(orchard.row == 0 and orchard.picked == 3 and mats.amount("berries") == 3,"Start one bush at a time")
	var partial: Dictionary = orchard.for_save()
	var early_save: Dictionary = JSON.parse_string(JSON.stringify(game._save_runtime()._save_payload(game._unix_now())))
	orchard.reset()
	game._save_runtime()._load_game_core(early_save)
	check(orchard.pick_width() == 1 and not orchard.enabled and mats.amount("berries") == 3, "Keep a partial harvest without a picker")
	check(orchard.row == 0 and orchard.picked == 3, "Resume the exact bush")
	for i in 28: actions._award_action_mat_rewards(action,1.0,orchard.SKILL)
	check(orchard.row == 3 and orchard.picked == 7 and mats.amount("berries") == 31,"No bonus before the final bush")
	actions._award_action_mat_rewards(action,1.0,orchard.SKILL)
	check(orchard.row == 0 and orchard.picked == 0 and mats.amount("berries") == 33,"Only the final bush pays the field bonus")
	orchard.restore({"row":2})
	check(orchard.row == 2 and orchard.picked == 0, "Legacy saves retain completed rows")
	for invalid in [-1, 8, 9.5, 0.5, "4", null, true, []]:
		orchard.restore({"row":2,"picked":invalid})
		check(orchard.picked == 0 and orchard.row == 2, "Invalid partial picks never skip a bush")
	orchard.restore(partial)
	mats.set_amount("wooden-parts",48)
	mats.set_amount("empty-bottle",14)
	mats.set_amount("lens",4)
	check(not orchard.upgrade("picker") and mats.amount("lens") == 4,"The picker requires a repaired wheel")
	check(not production.set_target("shape-bottles",10),"No targets without a repaired wheel")
	for i in 3:
		var width := 2 << i
		check(orchard.pick_width(true) == width and orchard.upgrade("basket"),"Basket %d" % (i+1))
		check(orchard.pick_width() == width,"Wider sweep for each basket")
		var remaining: int = 8 - orchard.picked
		var before: float = mats.amount("berries")
		actions._award_action_mat_rewards(action,1.0,orchard.SKILL)
		check(mats.amount("berries") == before + mini(remaining, width), "Finish a partial row without repicking")
	check(orchard.row == 2 and orchard.picked == 0, "Picks 3 + 2 + 3 + 8 finish two rows")
	orchard.row = 0
	mats.set_amount("berries",0)
	check(not orchard.upgrade("basket") and mats.amount("wooden-parts") == 0,"Three basket levels cost 48 parts")
	check(orchard.upgrade("hive") and not orchard.upgrade("hive") and mats.amount("empty-bottle") == 2,"Single paid hive")
	production.state.wheel_built = true
	production.state.wheel_progress = 8
	production.state.wheel_clearance = 8
	check(orchard.upgrade("picker") and mats.amount("lens") == 0 and orchard.enabled,"Automatic picker acquired")
	# The free picker and the active job share a cursor and one field bonus.
	var upgraded: Dictionary = orchard.for_save()
	for level in 4:
		var setup := upgraded.duplicate(true)
		setup.upgrades.basket = level
		setup.row = 3
		setup.picked = 5
		orchard.restore(setup)
		mats.set_amount("berries",0)
		mats.set_amount("honey",0)
		production.advance_queue(float(orchard.rules.passive_seconds))
		var count := mini(3, 1 << level)
		check(orchard.row == (0 if count == 3 else 3) and orchard.picked == (5 + count) % 8, "Partial passive pick at basket level %d" % level)
		for i in 3:
			if orchard.row == 0: break
			actions._award_action_mat_rewards(action,1.0,orchard.SKILL,false)
		check(mats.amount("berries") == 3 + orchard.bonus() and mats.amount("honey") == 1, "Only the last bush pays the shared bonus and honey")
	orchard.restore(upgraded)
	mats.set_amount("berries",0)
	mats.set_amount("honey",0)
	production.state.bottling = true
	for i in 4: actions._award_action_mat_rewards(action,2.0,orchard.SKILL,false)
	check(mats.amount("berries") == 68 and mats.amount("bottled-honey") == 1 and mats.amount("empty-bottle") == 1,"Double rewards do not duplicate the last-row bonus or bottle")
	game.running_action_id = orchard.ACTION
	game.running_skill_id = "woodcutting"
	production.advance_queue(600)
	check(mats.amount("berries") == 68 and orchard.elapsed == 0,"Active pruning suppresses picker")
	game.running_action_id = ""
	game.running_skill_id = ""
	orchard.toggle()
	production.advance_queue(600)
	check(orchard.row == 0 and orchard.elapsed == 0,"Off is respected")
	orchard.toggle()
	mats.set_amount("berries",0)
	var xp: int = game.skills.woodcutting.xp
	var building_xp: int = game.skills.build.xp
	var mastery: Dictionary = game.mastery.duplicate(true)
	production.advance_queue(67)
	check(orchard.row == 1 and is_equal_approx(orchard.elapsed,22.0) and mats.amount("berries") == 8,"Partial passive row")
	check(production.set_target("shape-bottles",10) and production.set_target("melt-sand",10),"Place automatic orders")
	mats.set_amount("glass",0)
	mats.set_amount("sand",80)
	production.advance_queue(2)
	check(production.current_order()=="melt-sand" and mats.amount("sand")==78,"First batch prepaid once")
	var paid: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	var data: Dictionary = JSON.parse_string(JSON.stringify(paid))
	production.reset()
	game._save_runtime()._load_game_core(data)
	check(production.target("shape-bottles")==10 and production.current_order()=="melt-sand" and production.order_progress()==0.4,"Orders and paid progress survive the real loader")
	check(orchard.row == 1 and is_equal_approx(orchard.elapsed,24.0) and orchard.bonus()==4 and orchard.enabled,"Picker, hive and basket survive JSON")
	var stale := paid.duplicate(true)
	for key in ["wheel_progress", "wheel_clearance", "wheel_built"]:
		stale.production[key] = false if key == "wheel_built" else 7
		check(Normalizers.payload_regresses_game_progress(paid,stale,game.skill_defs),"Reject lost "+key)
		stale = paid.duplicate(true)
	stale.production.wheel_progress = 90
	stale.production.wheel_clearance = []
	stale.production.wheel_built = "no"
	check(not Normalizers.payload_regresses_game_progress(stale,paid,game.skill_defs),"Malformed wheel counters must not block their normalized save")
	stale = paid.duplicate(true)
	stale.production.orchard.upgrades.basket = 1
	check(Normalizers.payload_regresses_game_progress(paid,stale,game.skill_defs),"Reject lost upgrade")
	stale = paid.duplicate(true)
	stale.production.orchard.row = 0
	stale.production.targets.clear()
	check(not Normalizers.payload_regresses_game_progress(paid,stale,game.skill_defs),"Harvest rollover and target changes must save")
	production.advance_queue(3)
	check(mats.amount("glass") == 1 and mats.amount("sand") == 78,"Paid job completes once")
	check(production.enqueue("shape-bottles"),"Manual job admitted")
	production.advance_queue(0.1)
	check(production.current_order() == "shape-bottles","Manual priority")
	production.advance_queue(4999.9)
	check(mats.amount("berries")==48 and mats.amount("bottled-honey")==12,"Automatic picking respects stock and existing bottling")
	check(mats.amount("empty-bottle")==10 and mats.amount("glass")==10 and mats.amount("sand")==20,"Glass-to-bottle chain consumes only required supplies")
	check(production.state.queue.is_empty() and production.state.escrow.is_empty(),"No pending reservations at full stock")
	check(xp==game.skills.woodcutting.xp and building_xp==game.skills.build.xp and mastery==game.mastery,"No passive skill XP or mastery")
	_test_orders(production,mats)
	_test_time(production,mats,paid)
	_test_stock_limits(production,mats,paid)
	_test_offline_resume(production,mats,paid)
	_test_load(production,mats,paid)
	print("ORCHARD_PRODUCTION failures=", failures)
	game.free()
	quit(0 if failures.is_empty() else 1)

func _test_orders(p,mats) -> void:
	p.reset()
	p.state.wheel_built = true
	mats.set_amount("wooden-parts",1)
	mats.set_amount("softwood",100)
	check(not p.set_target("make-candles",10) and not p.set_target("made-up",10) and not p.set_target("grind-lens",1),"Respect recipe and target lists")
	check(p.set_target("carve-spyglass-tube",10),"Keep parts")
	p.advance_queue(26.0)
	check(mats.amount("wooden-parts")==11 and mats.amount("softwood")==80,"Stop once a complete batch passes the minimum")
	mats.set_amount("wooden-parts",9)
	p.advance_queue(2)
	check(p.current_order()=="carve-spyglass-tube" and mats.amount("softwood")==76,"Resupply only the used stock")
	check(p.set_target("carve-spyglass-tube",0),"Turn off")
	p.advance_queue(300)
	check(p.state.queue.is_empty() and mats.amount("wooden-parts")==11 and mats.amount("softwood")==76,"Finish paid job then stop")
	mats.set_amount("sand",100)
	mats.set_amount("glass",0)
	for n in 12: check(p.enqueue("melt-sand"),"Queue slot "+str(n))
	check(not p.enqueue("melt-sand") and mats.amount("sand")==76,"Capacity rejects without charging")
	check(p.set_target("grind-lens",10),"Enable downstream recipe")
	p.advance_queue(61.0)
	check(p.current_order()=="grind-lens" and mats.amount("glass")==8,"Manual work completed before automatic work")
	p.advance_queue(20)
	check(mats.amount("lens")==3 and mats.amount("glass")==0,"Stop when materials run out")
	p.reset()
	p.state.wheel_built = true
	mats.set_amount("glass",10)
	mats.set_amount("empty-bottle",9)
	check(p.cycle_ready(game._action_data("build","shape-bottles")),"Reserve direct work")
	p.set_target("shape-bottles",10)
	p.advance_queue(100)
	check(mats.amount("glass")==9 and mats.amount("empty-bottle")==9,"Do not reserve a second batch over a paid activity")
	p.complete(game._action_data("build","shape-bottles"))
	check(mats.amount("empty-bottle")==10,"Direct job paid exactly once")

func _test_time(p,mats,paid: Dictionary) -> void:
	var receipts := []
	p.orchard.harvested.connect(func(r,b,h,a,first,count): receipts.append([r,b,h,a,first,count]))
	var sample := {}
	for live in [true,false]:
		game._save_runtime()._load_game_core(paid.duplicate(true))
		p.state.bottling = false
		mats.set_amount("berries",0)
		mats.set_amount("honey",0)
		mats.set_amount("bait",0)
		mats.set_amount("bottled-honey",0)
		p.orchard.row = 0
		p.orchard.elapsed = 0.0
		p.set_target("mix-fishing-bait",25)
		receipts.clear()
		p.offline_tracking = not live
		p.offline_advanced = 0.0
		if live:
			for i in 4800: p.advance_queue(0.25)
		else:
			p.advance_queue(1200.0)
			check(is_equal_approx(p.offline_advanced,1200.0),"Offline clock charged once")
		p.offline_tracking = false
		check(mats.amount("bait")==18 and mats.amount("honey")==0,"Six orchards supplied six batches")
		check(receipts.size() == (26 if live else 0),"Only active time shows picker receipts")
		var result := [mats.save_wallet(),p.orchard.row,int(round(p.orchard.elapsed)),p.state.targets.duplicate(),p.current_order()]
		if live: sample["result"] = result
		else: check(sample.result == result,"Twenty minutes online and offline match")
	p.set_target("mix-fishing-bait",0)
	mats.set_amount("berries",0)
	mats.set_amount("honey",11)
	mats.set_amount("bottled-honey",1)
	p.advance_queue(5000)
	check(mats.amount("berries")==48 and mats.amount("honey")==11,"Auto stock limits include bottled honey")
	p.advance_queue(5000)
	check(mats.amount("berries")==48,"Full picker never stores excess elapsed time")
	mats.spend_amount("berries",2)
	p.advance_queue(20)
	check(mats.amount("berries")==46,"No catch-up windfall")
	var action: Dictionary = game._action_data("woodcutting","prune-orchard-row")
	p.orchard.row = 3
	game._action_runtime()._award_action_mat_rewards(action,1.0,"woodcutting",false)
	check(mats.amount("berries")==58 and mats.amount("honey")==12,"Active pruning earns full rewards above both passive limits")

func _test_stock_limits(p,mats,paid: Dictionary) -> void:
	var first := {}
	for live in [true, false]:
		game._save_runtime()._load_game_core(paid.duplicate(true))
		p.state.bottling = false
		for id in ["bait", "honey", "bottled-honey", "berries"]:
			mats.set_amount(id, 0)
		p.orchard.row = 0
		p.orchard.elapsed = 0.0
		check(p.set_target("mix-fishing-bait", 50), "Enable the largest bait target")
		p.offline_tracking = not live
		if live:
			for i in 14400: p.advance_queue(0.25)
		else:
			p.advance_queue(3600)
		p.offline_tracking = false
		var result := {"berries":mats.amount("berries"), "honey":mats.amount("honey"), "bait":mats.amount("bait")}
		print("ORCHARD_HOUR live=", live, " ", result)
		check(result.berries == 48 and result.honey == 3 and result.bait == 51, "Full berry storage must not starve the hive or the 50 bait target")
		if live: first = result
		else: check(first == result, "Full-storage chains must match online and offline")
		p.advance_queue(21600)
		check(p.orchard.full() and mats.amount("honey") == 12 and mats.amount("berries") == 48, "Both stocks stop at their limits")
		check(mats.amount("bait") == 51 and p.state.queue.is_empty(), "No extra batch over the requested minimum")
		mats.spend_amount("honey",1)
		check(not p.orchard.full(), "Spending only honey resumes the picker")
		p.advance_queue(179)
		check(mats.amount("honey") == 11 and mats.amount("berries") == 48, "Do not bank time at full stock")
		p.advance_queue(1)
		check(mats.amount("honey") == 12 and p.orchard.full(), "Only a fourth row pays honey")
		p.orchard.upgrades.erase("hive")
		mats.set_amount("honey",0)
		p.advance_queue(3600)
		check(p.orchard.full() and mats.amount("honey") == 0, "No passive honey or extra rows without a hive")

func _test_offline_resume(p,mats,paid: Dictionary) -> void:
	var save = game._save_runtime()
	save._load_game_core(paid.duplicate(true))
	p.state.bottling = false
	p.orchard.row = 0
	p.orchard.elapsed = 0.0
	for id in ["berries","bait","honey","bottled-honey"]: mats.set_amount(id,0)
	p.set_target("mix-fishing-bait",50)
	game.offline_progress_enabled = false
	var unchanged: Dictionary = p.for_save()
	save._apply_offline_progress(game._unix_now()-3600)
	check(unchanged == p.for_save(), "Disabled offline progress freezes paid orders and harvests")
	game.offline_progress_enabled = true
	var elapsed: int = save._apply_offline_progress(game._unix_now()-3610)
	check(mats.amount("bait")==51 and mats.amount("berries")==48 and mats.amount("honey")==3, "Full offline return pays the same batches through the save system")
	check(not p.offline_tracking and is_equal_approx(p.offline_advanced, float(elapsed)), "Returning advances one clock only")
	var resumed: Dictionary = JSON.parse_string(JSON.stringify(save._save_payload(game._unix_now())))
	save._load_game_core(resumed)
	check(p.target("mix-fishing-bait")==50 and mats.amount("bait")==51, "Second load keeps auto targets and delivered stock")
	check(is_equal_approx(p.orchard.elapsed, float(elapsed-3600)), "Second load keeps partial harvest time")
	game.offline_progress_enabled = true
	var capped: int = save._apply_offline_progress(game._unix_now()-3*24*3600)
	check(capped==game._hub_surface()._hub_offline_cap_seconds() and is_equal_approx(p.offline_advanced, float(capped)), "Time away respects the account offline limit")
	check(mats.amount("honey")==12 and mats.amount("berries")==48 and mats.amount("bait")==51, "Long absence stops at stock limits")

func _test_load(p,mats,paid: Dictionary) -> void:
	var corrupt := {"wheel_built":true,"targets":{"melt-sand":10.6,"grind-lens":"50","make-candles":25,"unknown":10},"cursor":-25,
		"orchard":{"enabled":true,"row":25,"picked":7,"elapsed":450,"upgrades":{"picker":-2,"hive":99,"basket":"1"}}}
	p.restore(corrupt)
	check(p.state.targets.is_empty() and p.orchard.row==0 and p.orchard.picked==0 and not p.orchard.enabled and p.orchard.upgrades.is_empty(),"Bad controls cannot manufacture resources")
	var previous := paid.production.duplicate(true) as Dictionary
	previous.erase("targets")
	previous.erase("orchard")
	previous.erase("cursor")
	previous.version = 2
	mats.set_amount("glass",0)
	p.restore(previous)
	check(p.state.targets.is_empty() and not p.orchard.enabled and p.current_order()=="melt-sand","Older profiles keep prepaid jobs with automation disabled")
	p.advance_queue(1000)
	check(mats.amount("glass")==1 and p.state.queue.is_empty(),"Old reservation completes exactly once")
