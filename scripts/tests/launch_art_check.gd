extends "res://scripts/tests/first_session_input.gd"

func _run() -> void:
	var wide := OS.get_environment("IDLE_ELITE_DESKTOP") == "1"
	OS.set_environment("IDLE_ELITE_DISABLE_ONLINE_REQUESTS", "1")
	OS.set_environment("IDLE_ELITE_DISABLE_SAVE_WRITES", "1")
	AudioServer.set_bus_mute(0, true)
	root.size = Vector2i(1920, 1080) if wide else Vector2i(1080, 1920)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for frame in 600:
		await process_frame
		var boot = game._boot_warmup_runtime()
		if not is_instance_valid(boot.overlay) or not boot.overlay.is_visible_in_tree(): continue
		if frame < 3: continue
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var path := "res://.codex-tmp/desktop-motion/launch-%s.png" % ("desktop" if wide else "mobile")
		var saved := image.get_size() == root.size and image.save_png(path) == OK
		game._app_lifecycle_runtime()._prepare_for_shutdown()
		game.queue_free()
		await process_frame
		quit(0 if saved else 1)
		return
	quit(1)
