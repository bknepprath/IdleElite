extends "res://scripts/tests/action_art_oct22.gd"

func audit_action_art() -> void:
	var production=game._production_runtime()
	production.state.wheel_built=false
	for id in game.material_runtime.material_defs: game.material_runtime.set_amount(str(id),1000)
	game.material_runtime.set_amount("spyglass",0)
	game.material_runtime.set_amount("precision-net",0)
	for action in game.actions_by_skill.build:
		if not action.get("build",{}).is_empty(): game.built_modules[game._action_key("build",str(action.id))]=true
	await open_notes_skill("build")
	var checked: Array=[]
	for action in game.actions_by_skill.build:
		if not preload("res://scripts/production/factory_inventory_layout.gd").applies(action): continue
		var id: String=action.id
		var recipe: Dictionary=production.recipe(action)
		if int(recipe.get("limit",0))>0:
			for output in recipe.outputs: game.material_runtime.set_amount(str(output),0)
		var card:=await notes_card(id)
		await align_notes_card(card)
		var stage: Control=card.production_stage
		check(not stage.has_output_options(),"Only the single output exists: "+id)
		await click(stage.output_hit.get_global_rect().get_center(),true)
		game.set_process(false)
		await settle(.4)
		check(game.running_action_id==id,"One output tap starts the actual recipe: "+id)
		check(not is_instance_valid(stage.output_menu),"No one-choice popup is created: "+id)
		check(production.state.escrow.has(id),"Input reservation exists for the running batch")
		var balances: Dictionary=game.material_runtime.wallet.duplicate(true)
		var progress: float=game.action_progress
		await click(stage.output_hit.get_global_rect().get_center(),true)
		check(game.running_action_id==id and game.material_runtime.wallet==balances and game.action_progress==progress,"Repeated taps do not stop, restart or charge the batch again")
		await click(stage.factory_inventory.boxes[stage.output_id].get_global_rect().get_center(),true)
		check(not is_instance_valid(stage.output_menu) and game.material_runtime.wallet==balances,"Output inventory tap follows the same direct-start rule")
		for material_id in stage.factory_inventory.boxes:
			var box: Control = stage.factory_inventory.boxes[material_id]
			var title := instance_from_id(box.get_meta("name_label_id")) as Label
			if id == "mix-fishing-bait" and material_id == stage.output_id:
				check(material_id == "bait" and title.text == "Honeyberry Hook", "Saved bait is shown as a Honeyberry Hook")
				check(card.title.text == "Make Honeyberry Hooks", "Use the hook recipe name in Building")
			var font: Font = title.get_theme_font("font")
			var width := font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x
			check(width <= title.size.x, "Fit complete name %s (%d/%d)" % [title.text, width, title.size.x])
		if id in ["melt-sand","shape-bottles","grind-lens","carve-spyglass-tube","weave-selective-net","mix-fishing-bait"]: await capture(id+"-one-tap")
		checked.append(id)
		game._action_runtime()._stop_running_action("build",id)
		game.set_process(true)
		await settle(.3)
	# A real queue remains reachable when the Waterwheel adds another action.
	production.state.wheel_built=true
	var card:=await notes_card("melt-sand")
	await align_notes_card(card)
	var stage: Control=card.production_stage
	await click(stage.output_hit.get_global_rect().get_center(),true)
	check(stage.has_output_options() and is_instance_valid(stage.output_menu) and stage.output_menu.visible,"Waterwheel queue retains its useful menu")
	await settle(0.4)
	var menu_bounds: Rect2 = stage.output_menu.get_global_rect()
	check(menu_bounds.encloses(stage.output_panel.get_global_rect()), "Queue menu covers the result tile")
	check(menu_bounds.encloses(card.medal.get_global_rect()), "Queue menu covers the result medal")
	await capture("glass-menu")
	var queued: int=production.state.queue.size()
	for control in stage.buttons:
		if control.name == "QueueBatch":
			check(control.caption == "Queue", "Button queues one batch regardless of yield")
			await click(control.get_global_rect().get_center(),true)
	check(production.state.queue.size()==queued+1,"Actual queue button still reserves a crafting job")
	await settle(0.45)
	check(stage.factory_inventory.openness > 0.99 and not stage.output_menu.visible, "Factory stays open for its queued order")
	var old_glass: float = game.material_runtime.amount("glass")
	production.advance_queue(5.0)
	await settle(0.34)
	check(stage.harvest_icon.visible and game.material_runtime.amount("glass")==old_glass+1,"Show the delivered item in the output holder")
	await settle(1.3)
	check(stage.factory_inventory.openness < 0.01, "Release after the item lands")
	check(production.enqueue("melt-sand"), "Can order from elsewhere")
	await settle(0.4)
	check(stage.factory_inventory.openness < 0.01, "Background jobs do not change list height")
	await click(stage.output_hit.get_global_rect().get_center(),true)
	check(stage.output_menu.visible, "Open output menu again")
	await click(Vector2(1040,500),true)
	check(not stage.output_menu.visible,"Useful menu still dismisses outside")
	# Owned equipment still exposes its existing controls.
	production.state.wheel_built=false
	# Stopping the earlier one-tap order leaves its materials reserved.
	# Finish that same order so the owned-tool check starts from a real save state.
	production.complete(game._action_data("build","assemble-spyglass"))
	check(game.material_runtime.amount("spyglass") == 1 and not production.state.escrow.has("assemble-spyglass"), "Finish the reserved Spyglass once")
	card=await notes_card("assemble-spyglass")
	await align_notes_card(card)
	stage=card.production_stage
	await click(stage.output_hit.get_global_rect().get_center(),true)
	var tools: Array=[]
	for control in stage.buttons: tools.append(control.caption)
	check(stage.output_menu.visible and "Scout" in tools and "Hooks" in tools,"Owned equipment keeps its Scout and Hooks controls")
	var lenses: float = game.material_runtime.amount("lens")
	var parts: float = game.material_runtime.amount("wooden-parts")
	var prior_target: String = stage.scout_action()
	await click(stage.output_menu.find_child("Scout", true, false).get_global_rect().get_center(), true)
	await settle(0.2)
	check(stage.scout_action() != prior_target, "Spyglass switches targets")
	await click(Vector2(1040,500),true)
	await settle(0.3)
	await click(card.button.get_global_rect().get_center(), true)
	await settle(0.3)
	check(stage.owned and stage.output_menu.visible and stage.menu_choice.caption == "Fish", "Whole owned card opens the tool")
	check(not production.state.escrow.has("assemble-spyglass") and game.material_runtime.amount("lens") == lenses and game.material_runtime.amount("wooden-parts") == parts, "No second charge")
	var location: String = stage.scout_action()
	await click(stage.menu_choice.get_global_rect().get_center(), true)
	await settle(1.5)
	check(game.selected_skill_id == "fishing" and not game._fishing_ui_surface()._fishing_method_card_for_action("fishing", location).is_empty(), "Fish navigates to the scouted location")
	check(checked.size()==7,"Every current converter was tested with one tap")
	print("PRODUCTION_CONVERTER failures=",JSON.stringify(failures))
	var report:=FileAccess.open(capture_dir+"/result.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"failures":failures,"one_tap_factories":checked}))
	report.close()
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
