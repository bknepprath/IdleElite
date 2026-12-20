extends SceneTree

var failures: Array[String]=[]
const RETIRED := [["thieving","explore-dark-passage"],["thieving","collect-beeswax"],["build","make-candles"],["build","assemble-lantern"]]

func _init() -> void: call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok: failures.append(message); push_error(message)

func run() -> void:
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES","1")
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS","1")
	AudioServer.set_bus_mute(0,true)
	var game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.activity_data_catalog.load_action_data(game)
	game._save_runtime()._init_state()
	var production=game._production_runtime()
	var mats=game.material_runtime
	for pair in RETIRED: check(game._action_data(pair[0],pair[1]).is_empty(),"Hidden activity is absent from runtime lookup: "+str(pair[1]))
	var payload: Dictionary=game._save_runtime()._save_payload(game._unix_now())
	var clean_profile := payload.duplicate(true)
	payload.manual_activity_unlocks["build:make-candles"] = true
	payload.manual_activity_requirement_unlocks["thieving:collect-beeswax:woodcutting:10"] = true
	payload.running_skill_id="thieving"
	payload.running_action_id="explore-dark-passage"
	payload.action_progress=.7
	payload.mastery["thieving:explore-dark-passage"]={"xp":20,"level":2}
	payload.mats={"candle":7,"lantern":1,"beeswax":4,"glass":11,"hardwood":6,"wooden-parts":5,"scrapwood":9,"sand":4}
	payload.production={"version":2,"wheel_built":true,"wheel_clearance":8,"wheel_progress":8,"light_charges":2,"next_job":90,
		"escrow":{"explore-dark-passage":{"candle":1},"assemble-lantern":{"glass":3,"hardwood":1,"wooden-parts":1},"make-candles":{"beeswax":2,"scrapwood":1},"queue:88":{"beeswax":2,"scrapwood":1},"queue:89":{"sand":2}},
		"queue":[{"id":"make-candles","key":"queue:88","elapsed":2},{"id":"make-candles","key":"queue:88","elapsed":2},{"id":"melt-sand","key":"queue:89","elapsed":2}]}
	game._save_runtime()._load_game_core(payload)
	check(game.running_skill_id.is_empty() and game.running_action_id.is_empty(),"A saved Dark Passage run stops cleanly")
	check(not game.mastery.has("thieving:explore-dark-passage"),"Disabled mastery stays out of playable activities")
	check(mats.amount("candle")==8 and mats.amount("lantern")==1,"Verified prepaid Dark Passage candle escrow is refunded once while owned lantern stays untouched")
	check(mats.amount("glass")==14 and mats.amount("hardwood")==7 and mats.amount("wooden-parts")==6,"Verified prepaid Lantern escrow inputs are refunded once")
	check(mats.amount("beeswax")==8 and mats.amount("scrapwood")==11,"Verified prepaid Candle direct and deduplicated queue escrow inputs are refunded once")
	check(production.state.queue.size()==1 and production.state.queue[0].id=="melt-sand" and production.state.queue[0].elapsed==2,"Active production queue jobs retain their paid work")
	check(not production.supports_queue("make-candles") and not production.enqueue("make-candles"),"Removed Candle recipe cannot be queued")
	for id in ["explore-dark-passage","make-candles","assemble-lantern"]:
		var stale: Dictionary={"id":id,"production":{"recipe":id}}
		check(not production.cycle_ready(stale) and production.finished(stale),"A stale removed recipe is unavailable: "+id)
		var before: Dictionary=mats.save_wallet().duplicate(true)
		production.complete(stale)
		check(mats.save_wallet()==before,"Stale completion cannot create or consume items: "+id)
	production.advance_queue(10)
	check(mats.amount("glass")==15 and production.state.queue.is_empty(),"The remaining queued Glass batch finishes once")
	var next: Dictionary=game._save_runtime()._save_payload(game._unix_now())
	check(next.manual_activity_unlocks.get("build:make-candles", false), "Retain disabled unlock credit")
	check(next.manual_activity_requirement_unlocks.get("thieving:collect-beeswax:woodcutting:10", false), "Retain partial unlock credit")
	check(next.mastery.get("thieving:explore-dark-passage", {}) == payload.mastery["thieving:explore-dark-passage"], "Keep historical mastery on disk")
	var guards = preload("res://scripts/save_state/normalizers.gd")
	check(not guards.payload_regresses_game_progress(payload, next, game.skill_defs), "Upgrading this profile permits saving")
	var lost := next.duplicate(true)
	lost.manual_activity_unlocks.erase("build:make-candles")
	check(guards.payload_regresses_game_progress(next, lost, game.skill_defs), "Dropping the saved credit is still rejected")
	var before: Dictionary=mats.save_wallet().duplicate(true)
	game._save_runtime()._load_game_core(next)
	check(mats.save_wallet()==before and production.state.escrow.is_empty(),"Refunded retired escrow stays cleared on reload and never double-refunds")
	production.restore({"escrow":{"explore-dark-passage":{"candle":999},"assemble-lantern":{"glass":3,"hardwood":1}},"queue":[{"id":"make-candles","key":"queue:99","elapsed":2}]})
	check(mats.save_wallet()==before and production.state.escrow.is_empty() and production.state.queue.is_empty(),"Malformed or unescrowed retired work is rejected without creating items")
	var glass_before: float = mats.amount("glass")
	var hardwood_before: float = mats.amount("hardwood")
	production.restore({"escrow":{"assemble-lantern":{"glass":3,"hardwood":2}}})
	check(mats.amount("glass")==glass_before+3 and mats.amount("hardwood")==hardwood_before+2 and production.state.escrow.is_empty(),"Historical prototype Assemble Lantern escrow refunds its exact original inputs once")
	game._save_runtime()._load_game_core(clean_profile)
	var switched: Dictionary = game._save_runtime()._save_payload(game._unix_now())
	check(not switched.manual_activity_unlocks.has("build:make-candles") and not switched.mastery.has("thieving:explore-dark-passage"), "A different profile cannot inherit retired progress")
	print("RETIRED_LIGHT_BRANCH failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
