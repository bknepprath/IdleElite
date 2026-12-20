extends RefCounted

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const MobileScrollContainer = preload("res://scripts/ui/mobile_scroll_container.gd")
const ModuleUiRuntime = preload("res://scripts/module_ui/runtime.gd")
const PaperButtonStyles = preload("res://scripts/ui/paper_button_styles.gd")
const ProfileChatOverlaySurface = preload("res://scripts/ui/profile_chat_overlay_surface.gd")
const QUEUE_SET_BUTTON_COLOR := Color("#47b7d8")
const QUEUE_CLEAR_BUTTON_COLOR := Color("#d75545")
const MODULE_UTILITY_BUTTON_RADIUS := 18
const MODULE_UTILITY_BUTTON_MARGIN := 9
const MODULE_UTILITY_BUTTON_HOVER_LIGHTEN := 0.06

var host
var queue_selection_banner: Control

func _init(host_ref) -> void:
	host = host_ref


func _render_activity_queue_page() -> void:
	var content_width = host._skill_content_width()
	var frame = Control.new()
	frame.name = "ActivityQueueFrame"
	frame.clip_contents = false
	host._skill_swipe_activity_surface()._apply_skill_column_layout(frame, content_width, 0.0)
	host.skills_content.add_child(frame)

	var page = VBoxContainer.new()
	page.name = "ActivityQueuePage"
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.offset_bottom = -host._navigation_shell()._skills_content_bottom_inset_for_screen() - MODULE_UTILITY_BUTTON_MARGIN
	page.custom_minimum_size.x = content_width
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 0)
	frame.add_child(page)

	page.add_child(host._navigation_shell()._activity_queue_active_shelf(content_width))
	var divider = Control.new()
	divider.name = "ActivityQueueShelfDivider"
	divider.custom_minimum_size = Vector2(content_width, host.SKILL_DETAIL_ACTIONS_DIVIDER_HEIGHT)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(divider)

	var actions_clip = Control.new()
	actions_clip.name = "ActivityQueueActionsClip"
	actions_clip.custom_minimum_size.x = content_width
	actions_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions_clip.clip_contents = true
	page.add_child(actions_clip)

	host.content_scroll = host._input_routing_shell().activity_scroll()
	host.content_scroll.name = "ActivityQueueActionsScroll"
	host.content_scroll.gui_input.connect(Callable(host._navigation_shell(), "_on_pinned_activities_action_scroll_input"))
	actions_clip.add_child(host.content_scroll)

	var stack = VBoxContainer.new()
	stack.custom_minimum_size.x = content_width
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 0)
	host.content_scroll.add_child(stack)

	var shelf_clearance = Control.new()
	shelf_clearance.name = "ActivityQueueShelfClearance"
	shelf_clearance.custom_minimum_size = Vector2(content_width, host.SKILL_DETAIL_ACTIONS_TOP_SPACER_HEIGHT)
	shelf_clearance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(shelf_clearance)
	var shelf = VBoxContainer.new()
	shelf.name = "ActivityQueueShelf"
	shelf.custom_minimum_size = Vector2(content_width, 0)
	shelf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shelf.add_theme_constant_override("separation", 17)
	shelf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var queue_index = 0
	for raw_key in host._activity_queue_runtime().get_activity_queue():
		var module_key = ModuleUiRuntime.normalize(raw_key)
		if module_key.is_empty(): continue
		var module_root = host._navigation_shell()._build_queue_activities_module(module_key, content_width)
		if module_root == null: continue
		module_root.set_meta("module_ui_pinned_page_copy", true)
		module_root.set_meta("module_ui_key", module_key)
		shelf.add_child(module_root)
		queue_index += 1
	if shelf.get_child_count() <= 0:
		shelf.queue_free()
	else:
		stack.add_child(shelf)
	var queue_has_items = host._activity_queue_runtime().get_activity_queue().size() > 0
	var queue_button_label = "Adjust Queue" if queue_has_items else "Set Queue"
	stack.add_child(_activity_queue_list_button(content_width, "ActivityQueueSetQueueButton", queue_button_label, QUEUE_SET_BUTTON_COLOR))
	if queue_has_items:
		stack.add_child(_activity_queue_list_button(content_width, "ActivityQueueClearQueueButton", "Clear Queue", QUEUE_CLEAR_BUTTON_COLOR))
	else:
		stack.add_child(_activity_queue_empty_description(content_width))
	var bottom_spacer = Control.new()
	bottom_spacer.name = "ActivityQueueBottomSpacer"
	bottom_spacer.custom_minimum_size = Vector2(0, host._navigation_shell()._skills_content_bottom_inset_for_screen() + 190.0)
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(bottom_spacer)
	host._navigation_shell()._add_pinned_active_shelf_shadow_overlay()


func _activity_queue_list_button(content_width: float, node_name: String, label_text: String, fill: Color) -> Control:
	var holder := MarginContainer.new()
	holder.name = "ActivityQueueListButtonRow"
	holder.custom_minimum_size = Vector2(content_width, 210)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiLayout.padding(holder, 110, 19, 110, 19)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var button := Button.new()
	button.name = node_name
	button.text = label_text
	button.custom_minimum_size = Vector2(0, 172)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.clip_contents = false
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.add_theme_font_override("font", host.app_bold_font)
	button.add_theme_color_override("font_outline_color", host.COLOR_INK)
	button.add_theme_constant_override("outline_size", 16)
	button.add_theme_font_size_override("font_size", 60)
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_stylebox_override("normal", _module_utility_button_style(fill, false, false))
	button.add_theme_stylebox_override("hover", _module_utility_button_style(fill.lightened(MODULE_UTILITY_BUTTON_HOVER_LIGHTEN), false, false))
	button.add_theme_stylebox_override("pressed", _module_utility_button_style(fill, true, false))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if node_name == "ActivityQueueSetQueueButton":
		button.pressed.connect(_on_activity_queue_set_pressed)
	elif node_name == "ActivityQueueClearQueueButton":
		button.pressed.connect(_on_activity_queue_clear_pressed)
	holder.add_child(button)
	return holder


func _module_utility_button_style(fill: Color, pressed := false, active := false) -> StyleBox:
	return PaperButtonStyles.chunky_activity_button_style(fill, MODULE_UTILITY_BUTTON_RADIUS, MODULE_UTILITY_BUTTON_MARGIN, pressed, active, host.paper_button_style_textures, host.COLOR_INK, host.COLOR_BLUE, Callable(host.visual_texture_cache, "_can_create_image_textures"), Callable(host.visual_texture_cache, "_create_image_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture"))


func _activity_queue_empty_description(content_width: float) -> Control:
	var holder := MarginContainer.new()
	holder.name = "ActivityQueueEmptyDescription"
	holder.custom_minimum_size = Vector2(content_width, 235)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiLayout.padding(holder, 24, 9, 24, 18)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label: Label = host._label(
		"Tap Set Queue to pick activities.\nStart any activity in the queue.\nLow stamina starts the next one.",
		52,
		host.COLOR_INK,
		HORIZONTAL_ALIGNMENT_CENTER
	)
	label.name = "ActivityQueueEmptyDescriptionLabel"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.add_theme_constant_override("line_spacing", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(label)
	return holder


func _on_activity_queue_set_pressed() -> void:
	_enter_queue_selection_mode()


func _on_activity_queue_clear_pressed() -> void:
	host._activity_queue_runtime().set_activity_queue([])


func _toggle_activity_queue_entry(module_key: String) -> bool:
	var normalized_key: String = ModuleUiRuntime.normalize(module_key)
	if normalized_key.is_empty(): return false
	if host._activity_queue_runtime().is_activity_queued(normalized_key):
		return host._activity_queue_runtime().remove_activity_from_queue(normalized_key)
	return host._activity_queue_runtime().add_activity_to_queue(normalized_key)


func _activity_queue_module_key_for_card(card: Dictionary) -> String:
	if card.is_empty(): return ""
	var card_key := str(card.get("card_key", ""))
	if card_key.begins_with("pinned_page:"):
		var pinned_key: String = ModuleUiRuntime.normalize(card_key.substr("pinned_page:".length()))
		if not pinned_key.is_empty(): return pinned_key
	if card_key.begins_with("queue_page:"):
		var queue_key: String = ModuleUiRuntime.normalize(card_key.substr("queue_page:".length()))
		if not queue_key.is_empty(): return queue_key
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop", null))
	if pop != null:
		var pop_key: String = ModuleUiRuntime.normalize(pop.get_meta("module_ui_key", ""))
		if not pop_key.is_empty(): return pop_key
	if bool(card.get("is_fishing_area", false)):
		var area_def := card.get("area_def", {}) as Dictionary
		if not area_def.is_empty():
			return ModuleUiRuntime.fishing_area(host.fishing_runtime.area_module_key(str(card.get("skill_id", "fishing")), area_def))
	var skill_id := str(card.get("skill_id", ""))
	var action_id := str(card.get("action_id", ""))
	if not skill_id.is_empty() and not action_id.is_empty():
		return ModuleUiRuntime.action(skill_id, action_id, host.FISHING_ACTION_ID_ALIASES)
	return ""


func _queue_selection_toggle_from_card(card: Dictionary) -> bool:
	var module_key := _activity_queue_module_key_for_card(card)
	if module_key.is_empty(): return false
	if not _toggle_activity_queue_entry(module_key): return false
	host.button_press_runtime.play_default_button_sfx()
	return true


func _enter_queue_selection_mode() -> void:
	host.queue_selection_mode = true
	host._navigation_shell().skills_utility_return_screen = "queue"
	host._navigation_shell().skills_utility_return_skill_id = host.selected_skill_id
	if host.current_screen == "queue" or host.current_screen == "pinned":
		host._navigation_shell()._clear_top_level_nav_lock()
		host.current_screen = "menu"
		host._navigation_shell()._render_screen()
	elif host.current_screen == "skill":
		_refresh_activity_queue_visuals()
	elif host.skills_content != null and is_instance_valid(host.skills_content):
		host._navigation_shell()._render_screen()
	_sync_queue_selection_banner()
	_refresh_activity_queue_visuals()


func _finish_queue_selection_mode() -> void:
	host.queue_selection_mode = false
	_sync_queue_selection_banner()
	host._skill_swipe_activity_surface()._begin_direct_skill_nav_cover()
	host.current_screen = "queue"
	host._navigation_shell()._render_screen()


func _sync_queue_selection_banner() -> void:
	if not host.queue_selection_mode:
		if is_instance_valid(queue_selection_banner):
			queue_selection_banner.queue_free()
		queue_selection_banner = null
		return
	if is_instance_valid(queue_selection_banner): return
	var banner := PanelContainer.new()
	banner.name = "QueueSelectionBanner"
	banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	UiLayout.offsets(banner, 11.0, 11.0, -11.0, 71.0)
	banner.z_index = ProfileChatOverlaySurface.CHAT_UI_Z + 120
	banner.z_as_relative = false
	banner.mouse_filter = Control.MOUSE_FILTER_STOP
	banner.add_theme_stylebox_override("panel", _module_utility_button_style(QUEUE_SET_BUTTON_COLOR, false, true))
	host.add_child(banner)
	queue_selection_banner = banner

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 21)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(row)
	var title: Label = host._label("QUEUE SELECTION MODE", 48, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title)
	var done := Button.new()
	done.name = "FinishQueueSelectionButton"
	done.text = "Done"
	done.custom_minimum_size = Vector2(200, 60)
	done.add_theme_font_size_override("font_size", 52)
	done.pressed.connect(_finish_queue_selection_mode)
	row.add_child(done)


func _refresh_activity_queue_visuals() -> void:
	_sync_queue_overlays_for_visible_cards()
	if host.current_screen == "queue" and not host._navigation_shell().screen_render_in_progress:
		host._navigation_shell()._render_screen()


func _add_activity_queue_number_overlay(overlay_host: Control, number: int, module_key: String) -> void:
	if not is_instance_valid(overlay_host) or number <= 0: return
	var overlay := PanelContainer.new()
	overlay.name = "ActivityQueueNumberOverlay"
	overlay.anchor_left = 0.5
	overlay.anchor_right = 0.5
	overlay.anchor_top = 0.5
	overlay.anchor_bottom = 0.5
	UiLayout.offsets(overlay, -44.0, -44.0, 44.0, 44.0)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 260
	overlay.add_theme_stylebox_override("panel", _activity_queue_overlay_style())
	overlay_host.add_child(overlay)
	var label: Label = host._label(str(number), 54, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color.WHITE)
	label.add_theme_constant_override("outline_size", 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(label)
	overlay.set_meta("activity_queue_overlay_key", module_key)
	overlay.set_meta("activity_queue_overlay_number", number)


func _activity_queue_overlay_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.WHITE
	style.border_color = host.COLOR_INK
	style.set_border_width_all(5)
	style.corner_radius_top_left = 499.5
	style.corner_radius_top_right = 499.5
	style.corner_radius_bottom_left = 499.5
	style.corner_radius_bottom_right = 499.5
	return style


func _sync_queue_overlays_for_visible_cards() -> void:
	for raw_card in host.action_cards.values():
		if typeof(raw_card) != TYPE_DICTIONARY: continue
		var card := raw_card as Dictionary
		var overlay_host := _activity_queue_overlay_host_for_card(card)
		if overlay_host == null: continue
		var module_key := _activity_queue_module_key_for_card(card)
		if module_key.is_empty(): continue
		_sync_activity_queue_overlay_for_host(overlay_host, module_key)


func _activity_queue_overlay_host_for_card(card: Dictionary) -> Control:
	if card.is_empty(): return null
	if bool(card.get("is_fishing_area", false)):
		var area_host: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("queue_overlay_host", null))
		if area_host != null: return area_host
	return host._app_lifecycle_runtime().valid_control_ref(card.get("pop", null))


func _sync_activity_queue_overlay_for_host(overlay_host: Control, module_key: String) -> void:
	if not is_instance_valid(overlay_host): return
	var existing_overlays: Array[Control] = []
	for child in overlay_host.get_children():
		var control := child as Control
		if control != null and control.name == "ActivityQueueNumberOverlay":
			existing_overlays.append(control)
	var queue_index: int = host._activity_queue_runtime().get_queue_index(module_key)
	if not host.queue_selection_mode or queue_index < 0:
		for overlay in existing_overlays:
			overlay.queue_free()
		return
	var desired_number: int = queue_index + 1
	var kept_overlay: Control = null
	for overlay in existing_overlays:
		var overlay_key: String = ModuleUiRuntime.normalize(overlay.get_meta("activity_queue_overlay_key", ""))
		var overlay_number := int(overlay.get_meta("activity_queue_overlay_number", -1))
		if kept_overlay == null and overlay_key == module_key and overlay_number == desired_number:
			kept_overlay = overlay
		else:
			overlay.queue_free()
	if kept_overlay != null: return
	_add_activity_queue_number_overlay(overlay_host, desired_number, module_key)
