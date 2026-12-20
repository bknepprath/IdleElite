extends "res://scripts/tests/action_art_oct22.gd"

func audit_action_art() -> void:
	AudioServer.set_bus_mute(0, true)
	check(AudioServer.is_bus_mute(0), "Muted preview")
	if OS.get_environment("IDLE_ELITE_DESKTOP") == "1":
		root.size = Vector2i(1920,1080)
		await settle(1.5)
	var nav = game._navigation_shell()
	var desktop: bool = game.desktop_layout.enabled()
	var prefix := "wide" if desktop else "phone"
	var inventory: Button = game.desktop_layout.ribbon_buttons.inventory if desktop else nav.inventory_tab
	var settings: Button = game.desktop_layout.ribbon_buttons.settings if desktop else game.settings_tab
	game.material_runtime.set_amount("berries", 12)
	game.material_runtime.set_amount("softwood", 23)
	game.fishing_runtime.fish_currency = 56.237
	check(inventory.get_global_rect().end.x <= settings.get_global_rect().position.x, "Inventory precedes Settings")
	await click(inventory.get_global_rect().get_center(), not desktop)
	await settle(.9)
	await snapshot(prefix+"-inventory")
	check(game.current_screen == "inventory", "Actual inventory button opens inventory")
	if game.current_screen != "inventory":
		quit(1)
		return
	var grid: GridContainer = game.content_scroll.find_child("InventoryGrid",true,false)
	var labels := {}
	var boxes := {}
	for box in grid.get_children():
		boxes[box.get_meta("mat_id")] = box
		labels[box.get_meta("mat_id")] = instance_from_id(box.get_meta("amount_label_id"))
		var title: Label = instance_from_id(box.get_meta("name_label_id"))
		if box.visible and title.get_theme_font("font").get_string_size(title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,48).x > title.size.x:
			print("OVERFLOW ", title.text, " ", title.size)
	for id in game.material_runtime.material_defs:
		check(labels.has(id) == bool(game.material_runtime.material_defs[id].get("inventory_visible", true)), "Inventory visibility " + id)
		if boxes.has(id):
			check(boxes[id].visible == (game.material_runtime.amount(id) > 0), "Positive balance " + id)
	check(labels.berries.text=="12" and labels.softwood.text=="23" and labels.fish.text=="56.24","Inventory balances")
	check(GameFormatting.fish_balance(0.234) == "0.23" and GameFormatting.fish_balance(0.001) == "<0.01", "Small fish amounts")
	game.material_runtime.set_amount("berries", 0)
	game.fishing_runtime.fish_currency = 0.0
	await settle(.5)
	check(not boxes.berries.visible and not boxes.fish.visible, "Spent items disappear")
	game.fishing_runtime.fish_currency = 0.128
	game.material_runtime.set_amount("berries", 13)
	await settle(.5)
	check(boxes.berries.visible and labels.berries.text=="13" and boxes.fish.visible and labels.fish.text=="0.13","Inventory refresh")
	game.content_scroll.scroll_vertical = 99999
	await settle(.4)
	await snapshot(prefix+"-last")
	await click(settings.get_global_rect().get_center(), not desktop)
	await settle(.9)
	await snapshot(prefix+"-settings")
	if game.current_screen != "settings" or not is_instance_valid(nav.shop_tab):
		quit(1)
		return
	await click(nav.shop_tab.get_global_rect().get_center(),not desktop)
	await settle(.9)
	check(game.current_screen == "shop", "Ad Bonus opens from Settings")
	print("INVENTORY ",prefix," ",labels.size()," failures=",JSON.stringify(failures))
	game._app_lifecycle_runtime()._prepare_for_shutdown()
	quit(0 if failures.is_empty() else 1)

func click(point: Vector2, touch := false) -> void:
	await super.click(point * Vector2(root.size) / game.size, touch)

func snapshot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	print(label, " ", frame.get_size())
	frame.save_png(capture_dir+"/"+label+".png")
