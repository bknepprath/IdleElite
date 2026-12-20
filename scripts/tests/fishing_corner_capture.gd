extends "res://scripts/tests/action_art_oct22.gd"

func audit_action_art() -> void:
	if game._halloween_runtime().greeting_visible():
		await click(Vector2(540, 950), true)
		await settle(0.4)
	check(AudioServer.is_bus_mute(0), "Fishing preview muted after startup")
	var projects = game._project_runtime()
	for entry in projects.definitions.values():
		projects.work[str(entry.project.id)] = {projects.CREDIT: projects.FULL}
	for id in preload("res://scripts/fishing/state.gd").LOCATION_ACTIONS.values():
		var rank := 3 if id == "rocks" else 20
		game.mastery[game._action_key("fishing", id)] = {"xp": MasteryState.xp_for_level(rank), "level": rank}
	game.fishing_runtime.select_location_tool("river-bend", "net")
	game.fishing_runtime.select_location_tool("rapids", "star_rod")
	await open_notes_skill("fishing")
	await check_location_medals()
	var method: Dictionary = await show_location("river-bend", "")
	await settle(0.6)
	await capture("river-corners")
	var fishing = game._fishing_ui_surface()
	for action_id in ["river-bend", "rapids"]:
		var location: Dictionary = fishing._fishing_method_card_for_action("fishing", action_id)
		var square: Rect2 = location.art_panel.get_global_rect()
		var tool: Rect2 = location.tool_selector.get_global_rect()
		# The compact 312px layout overhangs into the inter-card gap. Check
		# both the visible icon and the larger input target against the next row.
		var below: Dictionary = fishing._fishing_area_card_for_action("fishing", "drain-gate")
		var next_top: float = below.pop.global_position.y
		check(next_top - location.tool_selector_icon.get_global_rect().end.y >= 14.0, "Tool art clears the next card by 14px: " + action_id)
		check(tool.end.y < next_top, "Tool target clears the next card: " + action_id)
		for next_method in below.method_slots.values():
			check(not tool.grow(14).intersects(next_method.medal.get_global_rect()), "Tool target clears next medal: " + action_id)
		check(tool.get_center().distance_to(square.end) < 1, "Tool occupies bottom-right: " + action_id)
		for badge in location.art_panel.find_children("*", "Control", true, false):
			if badge.has_method("accepts_tap_at") and badge.is_visible_in_tree():
				check(badge.get_global_rect().has_point(Vector2(square.end.x, square.position.y)), "Resource occupies top-right: " + action_id)
				check(not tool.intersects(badge.get_global_rect().grow(14)), "Resource and tool taps remain separate")
	await click(method.tool_selector.get_global_rect().get_center(), true)
	await settle(0.35)
	check(fishing.is_fishing_tool_wallet_open(), "Bottom-right tool opens wallet through real input")
	check(fishing.fishing_tool_wallet_popup.get_global_rect().has_point(method.tool_selector.get_global_rect().get_center()), "Wallet follows relocated selector")
	check(not fishing.fishing_tool_wallet_popup.get_global_rect().intersects(method.rate_panel.get_global_rect()), "Raised rate estimates clear the tool wallet")
	await capture("river-tool-wallet")
	await click(Vector2(540, 805), true)
	await settle(0.3)
	check(not fishing.is_fishing_tool_wallet_open(), "Outside tap closes wallet")
	method = await show_location("river-bend", "river-before-start")
	print("CORNERS_START rect=", method.method_image_hit_control.get_global_rect())
	await click(method.method_image_hit_control.get_global_rect().get_center(), true)
	await settle(0.8)
	check(game.running_action_id == "river-bend", "Action remains independently clickable")
	await capture("river-active")
	game._action_runtime()._stop_running_action("fishing", "river-bend")
	await show_location("tunnel-pool", "sewer-corners")
	var report := FileAccess.open(capture_dir + "/result.json", FileAccess.WRITE)
	report.store_string(JSON.stringify({"failures": failures}))
	report.close()
	print("FISHING_CORNERS failures=", JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func check_location_medals() -> void:
	var fishing = game._fishing_ui_surface()
	var locations := preload("res://scripts/fishing/state.gd").LOCATION_ACTIONS.values()
	var seen := {}
	var checked_ranks := 0
	for id in locations:
		if seen.has(id): continue
		await show_location(id, "")
		var area: Dictionary = fishing._fishing_area_card_for_action("fishing", id)
		if area.is_empty(): continue
		var title: Label = area.area_title
		var width := title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x
		var title_edge := title.get_global_rect().get_center().x + (width + title.get_theme_constant("outline_size")) * 0.5
		for key in area.method_slots:
			var tile: Dictionary = area.method_slots[key]
			var corner: Vector2 = tile.art_panel.global_position
			var saved_rank: int = tile.last_mastery_level
			check(tile.medal.get_global_rect().has_point(corner), "Initial medal covers top-left: " + key)
			# Exercise the real placement routine on both mounted columns. Restore
			# the original rank before the next frame, input test or screenshot.
			for rank in range(1, game.MASTERY_MAX_LEVEL + 1):
				game.activity_card_feedback._set_action_card_medal(tile, tile.medal, rank, true)
				var medal: Rect2 = tile.medal.get_global_rect()
				var sample := "%s rank %d" % [key, rank]
				check(tile.medal.is_visible_in_tree() and medal.has_point(corner), "Medal covers top-left: " + sample)
				check(medal.position.x >= game.detail_actions_scroll.global_position.x, "Wings clear scroll edge: " + sample)
				if corner.x > title.get_global_rect().get_center().x:
					check(medal.position.x - title_edge >= 8.0, "Medal clears area heading: " + sample)
				checked_ranks += 1
			game.activity_card_feedback._set_action_card_medal(tile, tile.medal, saved_rank, true)
			seen[key] = true
		if area.method_slots.has("rocks"): await capture("rocks-corners")
		if area.method_slots.has("reflection"): await capture("space-corners")
	check(seen.size() == locations.size(), "Every fishing location was checked")
	check(checked_ranks == locations.size() * game.MASTERY_MAX_LEVEL, "All medal ranks checked once per location")
	print("FISHING_MEDALS locations=", seen.size(), " samples=", checked_ranks)
	var rocks := await show_location("rocks", "")
	if rocks.is_empty(): return
	await click(rocks.medal.get_global_rect().get_center(), true)
	check(game.running_action_id.is_empty(), "Tapping the Rocks medal does not start fishing")
	await click(rocks.art_panel.get_global_rect().get_center(), true)
	await settle(0.7)
	check(game.running_action_id == "rocks", "The Rocks tile starts fishing")
	await capture("rocks-before-award")
	var key: String = game._action_key("fishing", "rocks")
	MasteryState.add_host_xp(game, "fishing", "rocks", MasteryState.xp_for_level(9) - game.mastery[key].xp)
	await settle(0.15)
	var wings: Rect2 = rocks.medal.get_global_transform() * Rect2(Vector2.ZERO, rocks.medal.size)
	check(rocks.medal.scale.x > 1.3, "New Rocks medal is in flight")
	check(game.detail_actions_scroll.get_global_rect().encloses(wings), "Rocks award clears the Fishing header")
	await capture("rocks-award")
	await settle(0.22)
	await capture("rocks-landing")
	await settle(1.23)
	check(rocks.last_mastery_level == 9 and rocks.medal.get_global_rect().has_point(rocks.art_panel.global_position), "Wings land on the same Rocks corner")
	await capture("rocks-winged")
	game._action_runtime()._stop_running_action("fishing", "rocks")
