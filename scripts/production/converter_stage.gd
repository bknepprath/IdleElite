extends "res://scripts/production/stage.gd"

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const RaisedButton := preload("res://scripts/ui/raised_icon_button.gd")
const BLUE := Color("#387cc3")
const GREEN := Color("#61b338")
const GOLD := Color("#e89a26")
const FLYER_BOX := Vector2(96, 96)
const ITEM_ICON := Rect2(38, 10, 124, 124)
var input_panel: Panel
var output_panel: Control
var input_icon: TextureRect
var input_count: Label
var output_count: Label
var input_hit: Button
var output_hit: Button
var output_menu: PanelContainer
var stat_strip: HBoxContainer
var flying_input: TextureRect
var flying_output: TextureRect
var harvest_icon: TextureRect
var harvest_age := 10.0
var input_id := ""
var output_id := ""
var transfer_active := false
var menu_choice: Button
var output_icon: TextureRect
var input_items: Array[Dictionary] = []
var scout_target_label: Label
var factory_inventory: Control
var output_menu_configuration := ""
var watched_order := ""
var tool_button: RaisedButton
var owned := false
var has_limit := false

func setup_converter(body: Dictionary) -> void:
	regular_layout = true
	(body.margin as Control).hide()
	output_panel = card.art_panel
	output_panel.reparent(self)
	output_panel.custom_minimum_size = Vector2(200, 200)
	output_panel.size = Vector2(200, 200)
	output_panel.z_index = 1
	card.art.hide()
	output_icon = image_control(ITEM_ICON.size)
	output_icon.position = ITEM_ICON.position
	output_icon.z_index = 3
	output_panel.add_child(output_icon)
	card["art_replaced"]=true
	card["reward_art"]=output_icon
	input_panel = Panel.new()
	input_panel.size = Vector2(200, 200)
	input_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	input_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(input_panel)
	var frame := output_panel.get_node_or_null("ActionArtRaisedFace")
	if frame != null: input_panel.add_child(frame.duplicate())
	input_icon = image_control(ITEM_ICON.size)
	input_icon.position = ITEM_ICON.position
	input_icon.z_index = 2
	input_panel.add_child(input_icon)
	input_count = label("", 52)
	output_count = label("", 52)
	for count in [input_count, output_count]:
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	make_quantity_badge(input_count,input_panel)
	make_quantity_badge(output_count,output_panel)
	stat_strip = HBoxContainer.new()
	stat_strip.name = "ProductionTimeAndXP"
	stat_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_strip.add_theme_constant_override("separation", 14)
	stat_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stat_strip)
	for kind in ["xp", "time"]:
		var box: Control = card.stat_boxes[kind]
		box.reparent(stat_strip)
		box.custom_minimum_size = Vector2.ZERO
		box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		card[kind].add_theme_font_size_override("font_size", 52)
		var symbol: Control = box.get_meta("normal_activity_stat_symbol", null)
		if symbol != null: preload("res://scripts/ui/activity_header_stats.gd").fit_symbol(symbol,52)
	input_hit = item_button("ProductionInput", func(): open_material_source(input_id))
	output_hit = item_button("ProductionOutput", toggle_output_menu)
	var recipe: Dictionary = host._production_runtime().recipe(card.action)
	has_limit = int(recipe.get("limit", 0)) == 1
	var inputs: Dictionary = recipe.get("inputs",{})
	if inputs.size()>1:
		input_icon.hide()
		input_count.hide()
		quantity_badge(input_count).hide()
		input_hit.hide()
		input_panel.size.x = 300
		for id in inputs:
			var icon := image_control(Vector2(86,100))
			icon.z_index=2
			icon.texture = tex(str(id))
			input_panel.add_child(icon)
			var count := label(str(int(inputs[id])),52)
			count.z_index=3
			count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			make_quantity_badge(count,input_panel)
			var hit := item_button("Ingredient"+str(id),func(): open_material_source(str(id)))
			input_items.append({"id":str(id),"icon":icon,"count":count,"hit":hit})
	var all_hits: Array=[input_hit,output_hit]
	for item in input_items: all_hits.append(item.hit)
	for item in all_hits:
		item.disabled = bool(card.get("preview_only", false))
		if item.disabled:
			item.mouse_filter = Control.MOUSE_FILTER_IGNORE
			item.remove_from_group("production_controls")
	for index in range(3):
		var flyer := image_control(FLYER_BOX)
		flyer.z_index = 500
		flyer.visible = false
		add_child(flyer)
		if index == 0: flying_input = flyer
		elif index == 1: flying_output = flyer
		else: harvest_icon = flyer
	host._production_runtime().recipe_completed.connect(_on_recipe_completed)
	if preload("res://scripts/production/factory_inventory_layout.gd").applies(card.action):
		factory_inventory=preload("res://scripts/production/factory_inventory_layout.gd").new()
		card.root.add_child(factory_inventory)
		factory_inventory.setup(self)
	refresh_controls()
	layout_controls()

func image_control(draw_box: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size = draw_box
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return picture

func make_quantity_badge(count: Label, parent: Control) -> void:
	var plate := PanelContainer.new()
	plate.name = "RecipeQuantity"
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.z_index = 6
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.set_corner_radius_all(12)
	UiLayout.content_margins(style, 10, 2, 10, 2)
	plate.add_theme_stylebox_override("panel",style)
	parent.add_child(plate)
	count.add_theme_font_size_override("font_size",48)
	count.add_theme_constant_override("outline_size",14)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.set_meta("quantity_badge_id",plate.get_instance_id())
	plate.add_child(count)

func quantity_badge(count: Label) -> PanelContainer:
	return instance_from_id(int(count.get_meta("quantity_badge_id"))) as PanelContainer

func layout_quantity_badge(count: Label, bounds: Rect2) -> void:
	var plate := quantity_badge(count)
	plate.size = Vector2(maxf(64,count.get_minimum_size().x+20),70)
	plate.position = Vector2(bounds.get_center().x - plate.size.x * 0.5, bounds.end.y - plate.size.y - 8)

func item_button(node_name: String, callback: Callable) -> Button:
	var hit := Button.new()
	hit.name = node_name
	hit.flat = true
	hit.size = Vector2(200, 200)
	hit.add_to_group("production_controls")
	host._apply_empty_button_style(hit)
	allow_keyboard_activation(hit)
	hit.pressed.connect(func():
		if consume_activation(hit): callback.call()
	)
	add_child(hit)
	return hit

func refresh_controls() -> void:
	card.art.hide()
	var definition: Dictionary = host._production_runtime().recipe(card.action)
	var inputs: Dictionary = definition.get("inputs", {})
	var outputs: Dictionary = definition.get("outputs", {})
	if inputs.is_empty() or outputs.is_empty(): return
	input_id = str(inputs.keys()[0])
	output_id = str(outputs.keys()[0])
	if has_limit:
		_sync_tool(host.material_runtime.amount(output_id) >= 1)
		if owned: return
	input_icon.texture = tex(input_id)
	output_icon.texture = tex(output_id)
	input_count.text = str(int(inputs[input_id]))
	output_count.text = str(int(outputs[output_id]))
	input_count.modulate = Color.WHITE if host._production_runtime().available_inputs(inputs) or host._production_runtime().state.escrow.has(str(card.action_id)) else Color("#ffb29c")
	for item in input_items:
		item.count.modulate = Color.WHITE if host.material_runtime.amount(item.id)>=float(inputs[item.id]) or host._production_runtime().state.escrow.has(str(card.action_id)) else Color("#ffb29c")
	if is_instance_valid(factory_inventory): factory_inventory.refresh()

# Once assembled, this card controls a permanent tool. Only the original
# recipe can reserve ingredients. Keep both paths in the same scroll slot.
func _sync_tool(ready_to_use: bool) -> void:
	if ready_to_use != owned:
		owned = ready_to_use
		close_output_menu()
		input_panel.visible = not owned
		for item in input_items: item.hit.visible = not owned
		stat_strip.visible = not owned
		quantity_badge(output_count).visible = not owned
		card["tool_ready"] = owned
		card.title.text = host.material_runtime.display_name(output_id) if owned else str(card.action.name)
		if owned: card.title.add_theme_font_size_override("font_size", 60)
		else: card.title.remove_theme_font_size_override("font_size")
		output_icon.texture = tex(output_id)
		output_icon.position = Vector2(12, 12) if owned else ITEM_ICON.position
		output_icon.size = Vector2(176, 176) if owned else ITEM_ICON.size
		if owned and not is_instance_valid(tool_button):
			tool_button = RaisedButton.new()
			tool_button.name = "UseFishingTool"
			tool_button.setup(host, "Scout" if output_id == "spyglass" else "Net settings", GREEN, toggle_output_menu, true)
			tool_button.font_size = 60
			tool_button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			tool_button.disabled = output_hit.disabled
			tool_button.focus_mode = Control.FOCUS_ALL
			allow_keyboard_activation(tool_button)
			add_child(tool_button)
		if is_instance_valid(tool_button): tool_button.visible = owned
	if not owned: return
	var scout := output_id == "spyglass"
	var location := scout_action() if scout else ""
	var detail := str(host._action_data("fishing", location).get("name", location)) if scout else ("On" if host._production_runtime().state.selective_net else "Off")
	if tool_button.detail != detail:
		tool_button.detail = detail
		tool_button.face_color = GREEN if scout or host._production_runtime().state.selective_net else BLUE
		tool_button.detail_picture = tex(host._production_runtime().scouting_target(location)) if scout else null
		tool_button.accessibility_name = "Use %s, %s" % [host.material_runtime.display_name(output_id), detail]
		tool_button.queue_redraw()

func open_owned_tool() -> bool:
	if not has_limit or output_hit.disabled or not is_visible_in_tree(): return false
	if not host._production_runtime().finished(card.action): return false
	refresh_controls()
	toggle_output_menu()
	return true

func _option(row: Container, id: String, title: String, color: Color, callback: Callable) -> RaisedButton:
	var option := RaisedButton.new()
	option.name = id
	option.setup(host, title, color, _use_option.bind(callback), true)
	# The two-row menu covers the result tile and its corner medal. Leave
	# room for the location and equipment controls on the taller bait menu.
	var height := 104 if not (output_has_queue() and output_has_equipment()) else 92
	if id in ["Scout", "Bait"]: height = 88
	option.custom_minimum_size = Vector2(176 if owned else 208, height)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.font_size = 48
	option.focus_mode = Control.FOCUS_ALL
	allow_keyboard_activation(option)
	row.add_child(option)
	buttons.append(option)
	return option

func _use_option(callback: Callable) -> void:
	if not host._activity_unlock_runtime()._is_action_unlocked(str(card.skill_id), card.action): return
	callback.call()
	host._action_runtime().invalidate_stat_cache()
	refresh_equipment_controls()

func _queue_recipe() -> void:
	close_output_menu()
	var key := queue_batch(str(card.action_id))
	if not key.is_empty(): watched_order = key

# Keep the boxes open through delivery only when the order started here.
# Automatic restocks and orders placed elsewhere must not move the list.
func _show_inventory(active: bool) -> bool:
	if has_limit and harvest_age < 0.95: return true
	if owned: return false
	if not watched_order.is_empty():
		if host._production_runtime().state.escrow.has(watched_order) or harvest_age < 0.95: return true
		watched_order = ""
	return active or (is_instance_valid(output_menu) and output_menu.visible)

func refresh_equipment_controls() -> void:
	if not is_instance_valid(output_menu) or not output_menu.visible: return
	var production = host._production_runtime()
	var recipe_id := str(card.action_id)
	for raw in buttons:
		var control := raw as RaisedButton
		if not control: continue
		match control.name:
			"QueueBatch":
				control.disabled = production.queue_full()
				control.caption = "Full" if control.disabled else ("Queue" if production.available_inputs(production.rules.recipes[recipe_id].inputs) else "Find")
			"WheelOrders":
				var n: int = production.target(recipe_id)
				control.caption = "Auto %d" % n if n else "Auto"
				control.face_color = GREEN if n else BLUE
			"Scout", "Bait":
				control.disabled = host.material_runtime.amount("spyglass") < 1
				control.selected = control.name == "Bait" and production.state.bait_locations.get(scout_action(), false)
			"Select":
				control.disabled = host.material_runtime.amount("precision-net") < 1
				control.caption = "Turn off" if production.state.selective_net else "Turn on"
				control.face_color = Color("#c54956") if production.state.selective_net else GREEN
			_: continue
		control.queue_redraw()
	if is_instance_valid(scout_target_label):
		var target := scout_action()
		scout_target_label.text = str(host._action_data("fishing", target).get("name", target))
		if owned and is_instance_valid(menu_choice):
			var icon := tex(production.scouting_target(target))
			if menu_choice.picture != icon:
				menu_choice.picture = icon
				menu_choice.queue_redraw()

func layout_controls() -> void:
	if not is_instance_valid(input_panel): return
	if is_instance_valid(factory_inventory):
		factory_inventory.layout()
		return
	_layout_recipe_boxes()

func _layout_recipe_boxes() -> void:
	if owned:
		output_panel.position = Vector2(78, 106)
		output_hit.position = output_panel.position
		tool_button.position = Vector2(346, 96)
		tool_button.size = Vector2(size.x - 423, 179)
		if is_instance_valid(output_menu):
			output_menu.position = Vector2(size.x - 417, 47)
		return
	input_panel.position = Vector2(38, 118)
	output_panel.position = Vector2(size.x-238, 118)
	input_hit.position = input_panel.position
	for index in input_items.size():
		var item: Dictionary = input_items[index]
		var offset := (300.0-input_items.size()*96.0)*.5+index*96.0
		item.icon.position = Vector2(offset+5,30)
		layout_quantity_badge(item.count, Rect2(offset, 0, 96, 200))
		item.hit.position = input_panel.position+Vector2(offset,0)
		item.hit.size = Vector2(96,200)
	output_hit.position = output_panel.position
	layout_quantity_badge(input_count, Rect2(Vector2.ZERO, input_panel.size))
	layout_quantity_badge(output_count, Rect2(Vector2.ZERO, output_panel.size))
	stat_strip.size = stat_strip.get_combined_minimum_size()
	# The mission paper occupies the upper-right corner, even when a job
	# is assigned after this recipe was already mounted.
	stat_strip.position = Vector2(size.x - 112.0 - stat_strip.size.x, 10)
	if is_instance_valid(card.medal):
		if card.medal.get_parent()!=output_panel: card.medal.reparent(output_panel)
		card.medal.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		card.medal.size=Vector2(76,76)
		card.medal.position=Vector2(-38,-38)
		card.medal_destination=card.medal.position
	if is_instance_valid(output_menu):
		output_menu.position = Vector2(size.x - 514, 78)

func output_has_queue() -> bool:
	return bool(host._production_runtime().state.wheel_built) and host._production_runtime().supports_queue(str(card.action_id))

func output_has_equipment() -> bool:
	if str(card.action_id) in ["assemble-spyglass","mix-fishing-bait"]:
		return host.material_runtime.amount("spyglass")>=1
	return str(card.action_id)=="weave-selective-net" and host.material_runtime.amount("precision-net")>=1

func has_output_options() -> bool:
	return output_has_queue() or output_has_equipment()

func toggle_output_menu() -> void:
	if has_limit: refresh_controls()
	if not has_output_options():
		select_output()
		return
	if is_instance_valid(output_menu) and output_menu.visible:
		close_output_menu()
		return
	var configuration:=str(output_has_queue())+":"+str(output_has_equipment())
	if is_instance_valid(output_menu) and configuration!=output_menu_configuration:
		for index in range(buttons.size()-1,-1,-1):
			if not is_instance_valid(buttons[index]) or output_menu.is_ancestor_of(buttons[index]): buttons.remove_at(index)
		remove_child(output_menu)
		output_menu.queue_free()
		output_menu=null
		scout_target_label = null
	if not is_instance_valid(output_menu):
		output_menu_configuration=configuration
		output_menu = PanelContainer.new()
		output_menu.name = "ProductionOutputMenu"
		output_menu.z_index = 1000
		output_menu.z_as_relative = false
		output_menu.mouse_filter = Control.MOUSE_FILTER_STOP
		output_menu.add_to_group("production_output_menus")
		output_menu.set_meta("converter", self)
		var frame: StyleBoxFlat = host._surface_style(Color("#fff2d8"), 27, 14, true)
		frame.set_border_width_all(7)
		frame.border_color = Color("#171615")
		output_menu.add_theme_stylebox_override("panel", frame)
		add_child(output_menu)
		var stack := VBoxContainer.new()
		stack.custom_minimum_size.x = 366 if owned else 454
		stack.add_theme_constant_override("separation", 5)
		output_menu.add_child(stack)
		menu_choice = null
		if not owned or output_id == "spyglass":
			var caption := "Fish" if owned else str(host.material_runtime.display_name(output_id))
			var choice := _option(stack, "ProductionOutputChoice", caption, GREEN, _fish_at_target if owned else select_output)
			choice.picture = tex(output_id)
			choice.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			choice.font = host._material_collection_surface().material_label_font(choice.font, caption, stack.custom_minimum_size.x - 110)
			menu_choice = choice
		if output_has_queue():
			var queue_row := HBoxContainer.new()
			stack.add_child(queue_row)
			queue_row.add_theme_constant_override("separation", 10)
			_option(queue_row, "QueueBatch", "Queue", GOLD, _queue_recipe)
			_option(queue_row, "WheelOrders", "Auto", BLUE, _open_wheel)
		if output_has_equipment() and str(card.action_id) in ["assemble-spyglass","mix-fishing-bait"]:
			scout_target_label = host._label("", 52, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
			scout_target_label.custom_minimum_size = Vector2(stack.custom_minimum_size.x, 60)
			scout_target_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			scout_target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			stack.add_child(scout_target_label)
			var equipment := HBoxContainer.new()
			equipment.add_theme_constant_override("separation", 10)
			stack.add_child(equipment)
			_option(equipment, "Scout", "Scout", BLUE, scout_next)
			_option(equipment, "Bait", "Hooks", Color("#c54956"), toggle_scout_bait)
		elif output_has_equipment() and str(card.action_id) == "weave-selective-net":
			for line in ["Net + hook", "2x materials"]:
				var explanation: Label = host._label(line, 52, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
				explanation.mouse_filter = Control.MOUSE_FILTER_IGNORE
				stack.add_child(explanation)
			_option(stack, "Select", "Turn on", GREEN, toggle_selective_net)
	if owned: tool_button.hide()
	output_menu.show()
	refresh_equipment_controls()
	layout_controls()

func _fish_at_target() -> void:
	close_output_menu()
	host._production_runtime().navigate_to_action("fishing", scout_action())

func _open_wheel() -> void:
	close_output_menu()
	host._production_runtime().open_wheel(str(card.action_id))

func toggle_selective_net() -> void:
	if host.material_runtime.amount("precision-net")<1: return
	host._production_runtime().state.selective_net = not host._production_runtime().state.selective_net
	host._mark_save_dirty("selective net")
	refresh_controls()
	close_output_menu()

func close_output_menu() -> void:
	if is_instance_valid(output_menu): output_menu.hide()
	if is_instance_valid(tool_button): tool_button.visible = owned

func select_output() -> void:
	close_output_menu()
	if host.running_skill_id != str(card.skill_id) or host.running_action_id != str(card.action_id):
		host._action_runtime()._start_action_from_card_tap(str(card.skill_id), str(card.action_id))

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	if is_instance_valid(output_menu) and output_menu.visible and host._input_routing_shell()._any_modal_overlay_visible(): close_output_menu()
	running = host.running_skill_id == str(card.skill_id) and host.running_action_id == str(card.action_id)
	if is_instance_valid(factory_inventory): factory_inventory.advance(delta, _show_inventory(running))
	var turning: bool = host._production_runtime().current_order() == str(card.action_id)
	phase = float(host.action_progress) if running else (host._production_runtime().order_progress() if turning else 0.0)
	if is_instance_valid(factory_inventory):
		factory_inventory.draw_cycle(phase,running or turning)
	elif (running or turning) and phase >= 0.65:
		transfer_active = true
		_draw_transfer(clampf((phase-0.65)/0.35, 0.0, 1.0))
	elif transfer_active:
		transfer_active = false
		flying_input.hide()
		flying_output.hide()
	if harvest_age < 0.95:
		harvest_age += delta
		var t := clampf(harvest_age/0.95, 0.0, 1.0)
		if is_instance_valid(factory_inventory): factory_inventory.draw_harvest(t)
		else:
			var rise := 56.0*(1.0-pow(1.0-t, 3.0))
			harvest_icon.position = output_panel.position+output_panel.size*0.5-FLYER_BOX*0.5-Vector2(0, rise)
			harvest_icon.modulate.a = 1.0-smoothstep(0.3, 1.0, t)
			harvest_icon.visible = t < 1.0
	status_elapsed += delta
	if status_elapsed > 0.15:
		status_elapsed = 0.0
		refresh_controls()
		layout_controls()
		refresh_equipment_controls()

func _draw_transfer(t: float) -> void:
	if is_instance_valid(factory_inventory):
		factory_inventory.draw_transfer(t)
		return
	var start := input_panel.position+input_panel.size*0.5
	var finish := output_panel.position+output_panel.size*0.5
	var middle := (start+finish)*0.5-Vector2(0, 120)
	var point := start*(1-t)*(1-t)+middle*2.0*(1-t)*t+finish*t*t
	var morph := smoothstep(0.55, 0.85, t)
	flying_input.texture = tex(input_id)
	flying_output.texture = tex(output_id)
	for flyer in [flying_input, flying_output]:
		flyer.position = point-FLYER_BOX*0.5
		flyer.pivot_offset = FLYER_BOX*0.5
		flyer.rotation = sin(t*PI)*0.25
		flyer.show()
	flying_input.modulate.a = 1.0-morph
	flying_output.modulate.a = morph

func _on_recipe_completed(action_id: String, _outputs: Dictionary) -> void:
	if action_id != str(card.action_id) or not is_visible_in_tree(): return
	if not watched_order.is_empty() and not host._production_runtime().state.escrow.has(watched_order):
		if not card.get("preview_only", false) and get_viewport_rect().has_point(get_global_rect().get_center()):
			host._audio_director().play_production_delivery()
	transfer_active = false
	flying_input.hide()
	flying_output.hide()
	harvest_age = 0.0
	harvest_icon.texture = tex(output_id)
	harvest_icon.modulate.a = 1.0
	harvest_icon.show()

func _draw() -> void:
	pass

func sync_factory_inventory(active: bool,instant: bool) -> void:
	if is_instance_valid(factory_inventory): factory_inventory.sync(_show_inventory(active), instant)
