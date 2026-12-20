extends "res://scripts/tests/grove_nearest_tree.gd"

func audit_action_art() -> void:
	var runtime = game._grove_runtime()
	runtime.reset()
	await open_notes_skill("woodcutting")
	var card := await notes_card("grove-birch")
	if card.is_empty():
		quit(1)
		return
	await align_notes_card(card)
	var stage: Control = card.grove_stage
	var s: Dictionary = runtime.state("grove-birch")
	for i in s.trees.size():
		var tree: Dictionary = s.trees[i]
		tree.x = 370.0 + 160*i
		tree.y = .9
		tree.phase = "standing" if i < 2 else "stump"
		tree.rare = false
		tree.bountiful = false
		tree.source_id = "grove-birch"
	game.stamina.woodcutting = 100
	await click(stage.get_global_transform_with_canvas()*stage.world_point(450,.8), true)
	check(game.running_action_id=="grove-birch","Grove tap starts woodcutting")
	set_next_roll(runtime,true)
	for frame in 600:
		await RenderingServer.frame_post_draw
		if s.swings > 0:
			var image := root.get_texture().get_image()
			check(image.get_size()==Vector2i(1080,1920),"Raw grove capture")
			image.save_png(capture_dir+"/birch-strike.png")
			break
	check(s.swings > 0 and s.trees[0].chops > 0, "Chops the left tree from the midpoint")
	await settle(1.5)
	check(runtime.felled > 0, "Harvest credited")
	print("MIDPOINT swings=",s.swings," harvested=",runtime.felled," failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)
