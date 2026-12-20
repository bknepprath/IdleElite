extends "res://scripts/tests/action_art_oct22.gd"

func audit_action_art() -> void:
	var retired: Array=["explore-dark-passage","collect-beeswax","make-candles","assemble-lantern"]
	for pair in [["thieving","hide-in-plain-sight"],["build","roof-the-roofless"]]:
		await open_notes_skill(pair[0])
		var card:=await notes_card(pair[1])
		if card.is_empty(): continue
		await align_notes_card(card)
		for entry in game._skill_detail_surface().detail_lazy_plan:
			check(str(entry.get("action",{}).get("id","")) not in retired and str(entry.get("track_id","")) not in retired,"Hidden branch has no entry or reserved slot in the real page")
		for id in retired:
			check(not game.action_cards.has(str(pair[0])+":"+id),"Hidden branch has no mounted action card: "+id)
		await capture(str(pair[0])+"-without-light-branch")
	await open_notes_skill("build")
	var bottles:=await notes_card("shape-bottles")
	await align_notes_card(bottles)
	await click(bottles.production_stage.input_hit.get_global_rect().get_center(),true)
	for frame in 300:
		await process_frame
		if game.selected_skill_id=="build" and game.action_cards.has("build:melt-sand") and not game._navigation_shell().screen_render_in_progress: break
	check(game.selected_skill_id=="build" and game.action_cards.has("build:melt-sand"),"Real Glass ingredient tap reaches Melt Sand instead of the removed activity")
	await settle(.5)
	await capture("glass-source-after-removal")
	var output:=FileAccess.open(capture_dir+"/result.json",FileAccess.WRITE)
	output.store_string(JSON.stringify({"failures":failures}))
	output.close()
	print("RETIRED_LIGHT_BRANCH_CAPTURE failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
