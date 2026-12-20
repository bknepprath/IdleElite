extends RefCounted

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const ButtonPressState = preload("res://scripts/ui/button_press_state.gd")
const ActivityCardStyles = preload("res://scripts/ui/activity_card_styles.gd")
const PassiveModuleStyles = preload("res://scripts/ui/passive_module_styles.gd")
const RewardFeedbackSurface = preload("res://scripts/ui/reward_feedback_surface.gd")
const RoundedTextureRect = preload("res://scripts/ui/rounded_texture_rect.gd")
const BerryFlash = preload("res://scripts/ui/berry_flash.gdshader")
const FactoryInventoryLayout = preload("res://scripts/production/factory_inventory_layout.gd")

const InventoryScroll = preload("res://scripts/ui/mobile_scroll_container.gd")
const RaisedButton = preload("res://scripts/ui/raised_icon_button.gd")
const Lamp = preload("res://scripts/seasonal/xp_lamp.gd")
const LensPicker = preload("res://scripts/ui/medal_lens_picker.gd")
const BERRY_MODE_BORDER_TEXTURE := "res://assets/content/ui/berry-mode-borders-1080p.png"
const MAT_COLLECTION_MODULE_SIZE := Vector2(377, 377)
const MAT_COLLECTION_MODULE_GAP := 14.0
const MAT_COLLECTION_AREA_HEIGHT := 435.0
const MAT_COLLECTION_CONNECTOR_HEIGHT := 37.0
const MAT_COLLECTION_CONNECTOR_TOP_OVERLAP := 1.5
const MAT_COLLECTION_APPEAR_SECONDS := 0.28
const MAT_COLLECTION_FADE_SECONDS := 0.12
const MAT_COLLECTION_FLYER_ARC_SECONDS := 0.68
# Candy is an item like the others, so Trick or Treat gets the same box under it.
# It is counted by the Halloween event and not by the material wallet, so what
# the wallet says about a material is said here for Candy.
const CANDY_BOX_ID := "candy"
const CANDY_BOX := {
	"name": "Candy",
	"icon": "res://assets/content/events/halloween/candy.tres",
	"background": "res://assets/content/ui/mats/mat-bg-wood.png",
	"color": Color("#f08a24")
}

var host
var berry_mode_enabled := false
var berry_mode_overlay: Control
var berry_badge_sync_pending := false
var collection_receipts := {}
var lens_picker: LensPicker


func _init(host_ref) -> void:
	host = host_ref
	host.material_runtime.berry_amount_changed.connect(queue_berry_prep_badge_sync)
	host.material_runtime.item_collected.connect(_on_item_collected)


func _on_item_collected(key: String,item_id: String,amount: float,harvest_count: int) -> void:
	if collection_receipts.is_empty(): call_deferred("_flush_collection_receipts")
	if not collection_receipts.has(key): collection_receipts[key]=[]
	collection_receipts[key].append({"id":item_id,"amount":amount,"harvest_count":harvest_count})


func _flush_collection_receipts() -> void:
	var receipts:=collection_receipts
	collection_receipts={}
	for key in receipts:
		_play_mat_collection_feedback(str(key),receipts[key])


func layout_height_for_action(skill_id: String, action: Dictionary, has_mat_rewards: bool, running_skill_id: String, running_action_id: String) -> float:
	if FactoryInventoryLayout.applies(action):
		return FactoryInventoryLayout.TOTAL_ROOM if running_skill_id==skill_id and running_action_id==str(action.get("id","")) else 0.0
	return ActivityCardStyles.mat_collection_layout_height(skill_id, action, has_mat_rewards, running_skill_id, running_action_id, MAT_COLLECTION_AREA_HEIGHT)


# The boxes under a running activity: one for each material it gives, and one
# for Candy on Trick or Treat.
func item_box_ids(skill_id: String, action: Dictionary) -> Array:
	var ids: Array = []
	for reward in host._action_runtime()._action_mat_reward_defs(action):
		ids.append(str(reward.get("id", "")))
	if bool(action.get("production", {}).get("honey", false)):
		ids.append("bottled-honey")
	if host._halloween_runtime().gives_candy(skill_id, str(action.get("id", ""))):
		ids.append(CANDY_BOX_ID)
	return ids


func has_item_boxes(skill_id: String, action: Dictionary) -> bool:
	var production: Dictionary=action.get("production",{})
	# Medal-tier membership is unrelated to gathering feedback. Converters and
	# arenas already show their inventories and harvests in their own controls.
	if not str(production.get("recipe","")).is_empty(): return false
	if not action.get("grove",{}).is_empty() or not action.get("rockslide",{}).is_empty(): return false
	return not item_box_ids(skill_id, action).is_empty()


func lens_picker_visible() -> bool:
	return is_instance_valid(lens_picker) and not lens_picker.is_queued_for_deletion()


func open_lens(source: Control, skill := "") -> void:
	if lens_picker_visible() or host.material_runtime.amount("lens") < 1: return
	if host.christmas.picker_visible() or host._fighting_runtime().gear.showing(): return
	lens_picker = LensPicker.new()
	host.add_child(lens_picker)
	lens_picker.setup(host, source, skill)


func render_inventory() -> void:
	host._skill_swipe_activity_surface()._clear_skill_swipe_handoff_cover_immediate()
	var scroll := InventoryScroll.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.content_scroll = scroll
	if host.desktop_layout.enabled():
		host.skills_content.add_child(scroll)
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		host._add_centered_skill_column(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 24)
	scroll.add_child(stack)
	stack.add_child(host._label("Inventory", 64, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER))
	var gear = host._fighting_runtime().gear
	var gear_link := RaisedButton.new()
	gear_link.name = "InventoryGear"
	gear_link.custom_minimum_size = Vector2(628, 119)
	gear_link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(gear_link)
	gear_link.setup(host, "Arena Gear", Color("#d74638"), gear.open)
	gear_link.visible = not gear.owned.is_empty()
	var refresh_gear := _refresh_gear_link.bind(gear_link)
	gear.changed.connect(refresh_gear)
	gear_link.tree_exiting.connect(gear.changed.disconnect.bind(refresh_gear), CONNECT_ONE_SHOT)
	_refresh_gear_link(gear_link)
	stack.add_child(Lamp.LampLink.new(host))
	var grid := GridContainer.new()
	grid.name = "InventoryGrid"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 24)
	stack.add_child(grid)
	if host.desktop_layout.enabled():
		scroll.resized.connect(_fit_inventory_columns.bind(scroll, grid))
		_fit_inventory_columns(scroll, grid)
	var items := ["berries", "fish", "scrapwood", "softwood", "hardwood", "ironwood"]
	for id in host.material_runtime.material_defs:
		if not host.material_runtime.material_defs[id].get("inventory_visible", true): continue
		if id not in items: items.append(id)
	items.append(CANDY_BOX_ID)
	var amounts := {}
	for id in items:
		var box := _mat_collection_module(id, "", "", false, true)
		grid.add_child(box)
		amounts[id] = box
	_refresh_inventory(amounts)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 26
	stack.add_child(spacer)
	# This timer leaves the tree with the page. Gathering continues while browsing.
	var refresh := Timer.new()
	refresh.wait_time = .25
	refresh.autostart = true
	refresh.timeout.connect(_refresh_inventory.bind(amounts))
	scroll.add_child(refresh)


func _refresh_gear_link(link: Button) -> void:
	if not is_instance_valid(link) or not link.is_inside_tree(): return
	var gear = host._fighting_runtime().gear
	link.visible = not gear.owned.is_empty()
	if not link.visible: return
	var first: String = gear.owned.keys().front()
	link.picture = gear.picture(first)
	link.caption = "Arena Gear %d/%d" % [gear.owned.size(), gear.items.size()]
	link.marked = not gear.unseen.is_empty()
	link.queue_redraw()


func _fit_inventory_columns(scroll: Control, grid: GridContainer) -> void:
	var spacing := grid.get_theme_constant("h_separation")
	grid.columns = clampi(floori((scroll.size.x - 32 + spacing) / (MAT_COLLECTION_MODULE_SIZE.x + spacing)), 1, 6)


func _refresh_inventory(amounts: Dictionary) -> void:
	for id in amounts:
		var box: Control = amounts[id]
		var count: float
		match id:
			"fish": count = host.fishing_runtime.fish_currency
			CANDY_BOX_ID: count = host._halloween_runtime().candy
			_: count = host.material_runtime.amount(id)
		box.visible = count > 0.0
		if not box.visible: continue
		var label: Label = instance_from_id(box.get_meta("amount_label_id"))
		var value := _box_amount_text(id)
		if label.text != value: label.text = value


func _box_name(box_id: String) -> String:
	if box_id == "fish": return "Fish"
	return str(CANDY_BOX.name) if box_id == CANDY_BOX_ID else host.material_runtime.display_name(box_id)


func _box_icon_path(box_id: String) -> String:
	if box_id == "fish": return "res://assets/content/icons/resources/fish-currency-icon.png"
	return str(CANDY_BOX.icon) if box_id == CANDY_BOX_ID else host.material_runtime.icon_path(box_id)


func _box_background_path(box_id: String) -> String:
	return str(CANDY_BOX.background) if box_id == CANDY_BOX_ID else host.material_runtime.background_path(box_id)


func _box_color(box_id: String) -> Color:
	return CANDY_BOX.color if box_id == CANDY_BOX_ID else host.material_runtime.color(box_id)


# How many the player has, as the box shows it.
func _box_amount_text(box_id: String) -> String:
	if box_id == "fish": return GameFormatting.fish_balance(host.fishing_runtime.fish_currency)
	return host.material_runtime.amount_text_for_host(box_id, float(host._halloween_runtime().candy) if box_id == CANDY_BOX_ID else -1.0, host)


func toggle_berry_mode() -> void:
	set_berry_mode_enabled(not berry_mode_enabled)


func set_berry_mode_enabled(enabled: bool) -> void:
	berry_mode_enabled = enabled
	sync_berry_mode_overlay()
	sync_berry_prep_badges()
	host._reward_feedback_surface()._set_result("Berry mode: tap modules to toggle berry." if berry_mode_enabled else "Berry mode off.")


func toggle_berry_prep_for_action(skill_id: String, action_id: String) -> void:
	var target_key: String = host.material_runtime.berry_prep_target_key(skill_id, action_id, Callable(host, "_action_data"), Callable(host, "_action_key"))
	if target_key.is_empty(): return
	if not host.material_runtime.toggle_berry_prep_target(skill_id, action_id, Callable(host, "_action_data"), Callable(host, "_action_key")):
		host._reward_feedback_surface()._set_result("Berry disabled for %s." % str(host._action_data(skill_id, action_id).get("name", "this module")))
	else:
		host._reward_feedback_surface()._set_result("Berry enabled for %s." % str(host._action_data(skill_id, action_id).get("name", "this module")))
	host._mark_save_dirty("berry mode")
	host.save_game()
	sync_berry_prep_badges()


func berry_mode_card_tap_handled(skill_id: String, action_id: String) -> bool:
	if not berry_mode_enabled: return false
	toggle_berry_prep_for_action(skill_id, action_id)
	return true


func route_berry_mode_leave_button_input(event: InputEvent) -> bool:
	if not berry_mode_enabled: return false
	var button := _berry_mode_leave_button()
	if button == null: return false
	var event_position := _berry_mode_pointer_position(event)
	if event_position == Vector2.INF: return false
	var kind := ButtonPressState.event_kind(event)
	if kind == "press":
		if not button.get_global_rect().grow(24.0).has_point(event_position): return false
		ButtonPressState.begin(button, "berry_leave", event_position)
		host.button_press_runtime.animate_button_depress(button, float(button.get_meta("depress_animation_scale", 0.96)))
		return true
	if kind == "drag":
		ButtonPressState.update_drag(button, "berry_leave", event_position, host.PASSIVE_BUTTON_TAP_RELEASE_SLOP)
		return ButtonPressState.active(button, "berry_leave")
	if kind == "release":
		if not ButtonPressState.active(button, "berry_leave"): return false
		var should_leave := ButtonPressState.finish(button, "berry_leave", event_position, host.PASSIVE_BUTTON_TAP_RELEASE_SLOP, 24.0)
		host.button_press_runtime.animate_button_release(button)
		if should_leave:
			set_berry_mode_enabled(false)
		return true
	return false


func _berry_mode_leave_button() -> Button:
	if not is_instance_valid(berry_mode_overlay): return null
	return berry_mode_overlay.find_child("BerryModeLeaveButton", true, false) as Button


func _berry_mode_pointer_position(event: InputEvent) -> Vector2:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index != MOUSE_BUTTON_LEFT: return Vector2.INF
		return mouse_event.global_position
	if event is InputEventMouseMotion:
		return (event as InputEventMouseMotion).global_position
	if event is InputEventScreenTouch:
		return (event as InputEventScreenTouch).position
	if event is InputEventScreenDrag:
		return (event as InputEventScreenDrag).position
	return Vector2.INF


func attempt_apply_berry_prep(skill_id: String, action_id: String) -> void:
	toggle_berry_mode()


func queue_berry_prep_badge_sync() -> void:
	if berry_badge_sync_pending: return
	berry_badge_sync_pending = true
	call_deferred("_flush_berry_prep_badge_sync")


func _flush_berry_prep_badge_sync() -> void:
	berry_badge_sync_pending = false
	sync_berry_prep_badges()


func sync_berry_prep_badges() -> void:
	if not is_instance_valid(host) or not host.is_inside_tree(): return
	var tree: SceneTree = host.get_tree()
	if tree == null: return
	for raw_button in tree.get_nodes_in_group("berry_prep_buttons"):
		var button := raw_button as Button
		if not is_instance_valid(button): continue
		var label: Label = host._app_lifecycle_runtime().valid_label_ref(instance_from_id(int(button.get_meta("berry_prep_hint_label_id", 0))))
		if label == null: continue
		host._app_lifecycle_runtime().set_label_text_if_changed(label, "")
	for raw_box in tree.get_nodes_in_group("berry_prep_xp_chip_boxes"):
		_sync_berry_prep_xp_chip(raw_box as Control)


func _sync_berry_prep_xp_chip(xp_box: Control) -> void:
	if not is_instance_valid(xp_box): return
	var skill_id := str(xp_box.get_meta("berry_prep_skill_id", ""))
	var action_id := str(xp_box.get_meta("berry_prep_action_id", ""))
	if skill_id.is_empty() or action_id.is_empty(): return
	var selected: bool = host.material_runtime.berry_prep_matches(skill_id, action_id, Callable(host, "_action_data"), Callable(host, "_action_key"))
	var badge := instance_from_id(int(xp_box.get_meta("berry_prep_xp_badge_id", 0))) as Sprite2D
	var stroke := instance_from_id(int(xp_box.get_meta("berry_prep_xp_badge_stroke_id", 0))) as Sprite2D
	var count := xp_box.get_node_or_null("BerryPrepCountAnchor/BerryPrepCount") as Label
	if not selected:
		if is_instance_valid(count):
			count.get_parent().name = "RetiredBerryPrepCount"
			count.get_parent().queue_free()
		if is_instance_valid(badge):
			badge.queue_free()
		if is_instance_valid(stroke):
			stroke.queue_free()
		xp_box.set_meta("berry_prep_xp_badge_id", 0)
		xp_box.set_meta("berry_prep_xp_badge_stroke_id", 0)
		return
	if not is_instance_valid(stroke):
		stroke = Sprite2D.new()
		stroke.name = "BerryPrepXpChipBadgeStroke"
		stroke.modulate = Color.BLACK
		stroke.z_index = 0
		xp_box.add_child(stroke)
		xp_box.set_meta("berry_prep_xp_badge_stroke_id", stroke.get_instance_id())
	if not is_instance_valid(badge):
		badge = Sprite2D.new()
		badge.name = "BerryPrepXpChipBadge"
		badge.texture = host.visual_texture_cache._texture_or_visual_fallback(host.material_runtime.icon_path("berries"))
		badge.z_index = 1
		var flash := ShaderMaterial.new()
		flash.shader = BerryFlash
		badge.material = flash
		xp_box.add_child(badge)
		xp_box.set_meta("berry_prep_xp_badge_id", badge.get_instance_id())
	if not is_instance_valid(count):
		count = host._label("", 48, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		count.name = "BerryPrepCount"
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		count.add_theme_color_override("font_outline_color", host.COLOR_INK)
		count.add_theme_constant_override("outline_size", 8)
		count.z_index = 2
		var count_anchor := Node2D.new()
		count_anchor.name = "BerryPrepCountAnchor"
		xp_box.add_child(count_anchor)
		count_anchor.add_child(count)
	count.text = host.material_runtime.amount_text_for_host("berries")
	var badge_target_size := maxf(96.0, count.get_minimum_size().x + 12.0)
	if badge.texture != null:
		var texture_size: Vector2 = badge.texture.get_size()
		var texture_max: float = maxf(texture_size.x, texture_size.y)
		var badge_scale := 1.0
		if texture_max > 0.0:
			badge_scale = badge_target_size / texture_max
		badge.set_meta("berry_base_scale", Vector2.ONE * badge_scale)
		var feedback := (badge.get_meta("berry_feedback_tween") as Tween) if badge.has_meta("berry_feedback_tween") else null
		if feedback == null or not feedback.is_running():
			badge.scale = Vector2.ONE * badge_scale
		stroke.texture = badge.texture
		stroke.scale = Vector2.ONE * badge_scale * 1.08
	var badge_position := Vector2(xp_box.size.x - 6.0, 5.0)
	if bool(xp_box.get_meta("normal_activity_stat_box", false)):
		var stat_panel := xp_box.get_parent().get_parent() as Control
		badge_position = xp_box.get_global_transform().affine_inverse() * (
			stat_panel.global_position + Vector2(stat_panel.size.x + badge_target_size * 0.5 + 8.0, 48.0)
		)
	badge.position = badge_position
	stroke.position = badge_position
	count.size = Vector2(maxf(badge_target_size, count.get_minimum_size().x), badge_target_size)
	(count.get_parent() as Node2D).position = badge_position
	count.position = -count.size * 0.5 + Vector2(0, 6)


func play_berry_prep_badge_feedback(skill_id: String, action_id: String, consumed: bool, out_of_berries: bool) -> void:
	if not consumed and not out_of_berries: return
	if not is_instance_valid(host) or not host.is_inside_tree(): return
	var tree: SceneTree = host.get_tree()
	if tree == null: return
	for raw_box in tree.get_nodes_in_group("berry_prep_xp_chip_boxes"):
		var xp_box := raw_box as Control
		if xp_box == null or str(xp_box.get_meta("berry_prep_skill_id", "")) != skill_id or str(xp_box.get_meta("berry_prep_action_id", "")) != action_id:
			continue
		var badge := instance_from_id(int(xp_box.get_meta("berry_prep_xp_badge_id", 0))) as Sprite2D
		if not is_instance_valid(badge): continue
		if consumed:
			_play_berry_badge_success(badge)
		elif out_of_berries:
			_play_berry_badge_fail_shake(badge)
	queue_berry_prep_badge_sync()


func _reset_berry_badge_feedback(badge: Sprite2D) -> void:
	var previous := (badge.get_meta("berry_feedback_tween") as Tween) if badge.has_meta("berry_feedback_tween") else null
	if previous != null and previous.is_valid():
		previous.kill()
	badge.rotation = 0.0
	badge.modulate = Color.WHITE
	badge.scale = badge.get_meta("berry_base_scale", badge.scale)
	(badge.material as ShaderMaterial).set_shader_parameter("flash_amount", 0.0)


func _play_berry_badge_success(badge: Sprite2D) -> void:
	if not is_instance_valid(badge): return
	_reset_berry_badge_feedback(badge)
	var flash := badge.material as ShaderMaterial
	flash.set_shader_parameter("flash_amount", 1.0)
	var base_scale := badge.scale
	var tween := badge.create_tween()
	badge.set_meta("berry_feedback_tween", tween)
	tween.set_parallel(true)
	tween.tween_property(badge, "scale", base_scale * 1.12, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(flash, "shader_parameter/flash_amount", 0.0, 0.24).set_delay(0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.chain().tween_property(badge, "scale", base_scale, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _play_berry_badge_fail_shake(badge: Sprite2D) -> void:
	if not is_instance_valid(badge): return
	_reset_berry_badge_feedback(badge)
	badge.modulate = Color("#ff8d8d")
	badge.rotation_degrees = 0.0
	var tween := badge.create_tween()
	badge.set_meta("berry_feedback_tween", tween)
	tween.tween_property(badge, "rotation_degrees", -5.0, 0.05)
	tween.tween_property(badge, "rotation_degrees", 5.0, 0.05)
	tween.tween_property(badge, "rotation_degrees", -4.0, 0.05)
	tween.tween_property(badge, "rotation_degrees", 3.0, 0.05)
	tween.tween_property(badge, "rotation_degrees", 0.0, 0.06)
	tween.parallel().tween_property(badge, "modulate", Color.WHITE, 0.26)


func sync_berry_mode_overlay() -> void:
	if not berry_mode_enabled:
		if is_instance_valid(berry_mode_overlay):
			berry_mode_overlay.queue_free()
		berry_mode_overlay = null
		return
	if is_instance_valid(berry_mode_overlay): return
	berry_mode_overlay = Control.new()
	berry_mode_overlay.name = "BerryModeOverlay"
	berry_mode_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	berry_mode_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	berry_mode_overlay.z_index = 3900
	berry_mode_overlay.z_as_relative = false
	host.add_child(berry_mode_overlay)
	_add_berry_mode_border()
	_add_berry_mode_input_blockers()
	_add_berry_mode_title()
	_add_berry_mode_leave_button()


func _add_berry_mode_border() -> void:
	var texture: Texture2D = host.visual_texture_cache._texture_or_visual_fallback(BERRY_MODE_BORDER_TEXTURE)
	if texture == null: return
	var slide_distance := 960.0
	var top_clip := _add_berry_mode_border_clip("BerryModeBorderTop", texture, 0.0, 0.5, 0.0, 2.0, -slide_distance)
	var bottom_clip := _add_berry_mode_border_clip("BerryModeBorderBottom", texture, 0.5, 1.0, -1.0, 1.0, slide_distance)
	top_clip.set_meta("berry_mode_target_y", -12.0)
	bottom_clip.set_meta("berry_mode_target_y", 0.0)
	var tween: Tween = host.create_tween()
	tween.set_parallel(true)
	for clip in [top_clip, bottom_clip]:
		var target_y := float(clip.get_meta("berry_mode_target_y", 0.0))
		tween.tween_property(clip, "offset_top", target_y, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(clip, "offset_bottom", target_y, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _add_berry_mode_border_clip(name: String, texture: Texture2D, anchor_top: float, anchor_bottom: float, texture_anchor_top: float, texture_anchor_bottom: float, start_offset_y: float) -> Control:
	var clip := Control.new()
	clip.name = name
	clip.anchor_left = 0.0
	clip.anchor_right = 1.0
	clip.anchor_top = anchor_top
	clip.anchor_bottom = anchor_bottom
	UiLayout.offsets(clip, 0.0, start_offset_y, 0.0, start_offset_y)
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	berry_mode_overlay.add_child(clip)

	var border := TextureRect.new()
	border.name = "%sTexture" % name
	border.texture = texture
	border.anchor_left = 0.0
	border.anchor_right = 1.0
	border.anchor_top = texture_anchor_top
	border.anchor_bottom = texture_anchor_bottom
	UiLayout.offsets(border, -21.0, -12.0, 21.0, 12.0)
	border.stretch_mode = TextureRect.STRETCH_SCALE
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(border)
	return clip


func _add_berry_mode_input_blockers() -> void:
	var top_blocker := Control.new()
	top_blocker.name = "BerryModeTopInputBlocker"
	top_blocker.set_anchors_preset(Control.PRESET_TOP_WIDE, true)
	top_blocker.offset_bottom = 310.0
	top_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	berry_mode_overlay.add_child(top_blocker)
	var bottom_blocker := Control.new()
	bottom_blocker.name = "BerryModeBottomInputBlocker"
	bottom_blocker.set_anchors_preset(Control.PRESET_BOTTOM_WIDE, true)
	bottom_blocker.offset_top = -550.0
	bottom_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	berry_mode_overlay.add_child(bottom_blocker)


func _add_berry_mode_title() -> void:
	var plate := PanelContainer.new()
	plate.name = "BerryModeTitlePlate"
	plate.anchor_left = 0.5
	plate.anchor_right = 0.5
	plate.anchor_top = 0.0
	plate.anchor_bottom = 0.0
	UiLayout.offsets(plate, -400.0, 142.0, 400.0, 305.0)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.z_index = 2
	plate.add_theme_stylebox_override("panel", _berry_mode_title_plate_style())
	berry_mode_overlay.add_child(plate)
	var margin := MarginContainer.new()
	UiLayout.padding(margin, 29, 14, 29, 16)
	plate.add_child(margin)
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", -3)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(stack)
	stack.add_child(_berry_mode_title_label("Select activities", 0.0))
	stack.add_child(_berry_mode_title_label("to toggle berries", 0.0))


func _berry_mode_title_plate_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#d21af2")
	style.border_color = host.COLOR_INK
	style.set_border_width_all(7)
	style.set_corner_radius_all(17)
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0, 4)
	return style


func _berry_mode_title_label(text: String, min_width: float) -> Label:
	var title := host._label(text, 64, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER) as Label
	title.custom_minimum_size = Vector2(min_width, 68.0)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_color_override("font_outline_color", host.COLOR_INK)
	title.add_theme_constant_override("outline_size", 26)
	return title


func _add_berry_mode_leave_button() -> void:
	var button := Button.new()
	button.name = "BerryModeLeaveButton"
	button.text = "LEAVE MODE"
	button.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	UiLayout.offsets(button, 125.0, -390.0, -125.0, -237.5)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.z_index = 4
	button.add_theme_font_size_override("font_size", 70)
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_outline_color", host.COLOR_INK)
	button.add_theme_constant_override("outline_size", 23)
	if host.app_bold_font != null:
		button.add_theme_font_override("font", host.app_bold_font)
	button.add_theme_stylebox_override("normal", _berry_mode_leave_button_style(false))
	button.add_theme_stylebox_override("hover", _berry_mode_leave_button_style(false))
	button.add_theme_stylebox_override("pressed", _berry_mode_leave_button_style(true))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	host.button_press_runtime.attach_button_depress_animation(button, 0.96)
	button.pressed.connect(set_berry_mode_enabled.bind(false))
	berry_mode_overlay.add_child(button)


func _berry_mode_leave_button_style(pressed := false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#f2b544").darkened(0.14 if pressed else 0.0)
	style.border_color = host.COLOR_INK
	style.border_width_left = 6
	style.border_width_top = 6
	style.border_width_right = 6
	style.border_width_bottom = 14 if not pressed else 14
	style.set_corner_radius_all(17)
	style.shadow_color = Color(0, 0, 0, 0.38)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 6 if not pressed else 2.5)
	return style


func _build_mat_collection_row(skill_id: String, action: Dictionary, content_width: float) -> Dictionary:
	var box_ids := item_box_ids(skill_id, action)
	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_TOP_WIDE, true)
	root.offset_left = host.ACTION_CARD_POP_GUTTER
	root.offset_right = -host.ACTION_CARD_POP_GUTTER
	root.offset_top = ActivityCardStyles.root_height(false, host.ACTION_CARD_HEIGHT, host.ACTION_CARD_EXPANDED_HEIGHT, host.ACTION_CARD_3D_DEPTH_OFFSET.y) - MAT_COLLECTION_CONNECTOR_TOP_OVERLAP
	root.offset_bottom = root.offset_top + MAT_COLLECTION_AREA_HEIGHT
	root.clip_contents = false
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.modulate.a = 0.0
	root.scale = Vector2(0.94, 0.94)
	root.pivot_offset = Vector2(content_width * 0.5, MAT_COLLECTION_CONNECTOR_HEIGHT + MAT_COLLECTION_MODULE_SIZE.y * 0.5)
	root.z_index = 0

	var modules = {}
	var total_width = float(box_ids.size()) * MAT_COLLECTION_MODULE_SIZE.x + maxf(0.0, float(box_ids.size() - 1)) * MAT_COLLECTION_MODULE_GAP
	var start_x = (content_width - host.ACTION_CARD_POP_GUTTER * 2.0 - total_width) * 0.5
	for index in range(box_ids.size()):
		var mat_id = str(box_ids[index])
		var module_x = start_x + float(index) * (MAT_COLLECTION_MODULE_SIZE.x + MAT_COLLECTION_MODULE_GAP)
		var connector = _mat_collection_connector(_box_color(mat_id).lerp(ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE), 0.28))
		connector.position = Vector2(module_x + MAT_COLLECTION_MODULE_SIZE.x * 0.5 - 3.5, 0.0)
		root.add_child(connector)
		var module = _mat_collection_module(mat_id, skill_id, str(action.get("id", "")))
		module.position = Vector2(module_x, MAT_COLLECTION_CONNECTOR_HEIGHT)
		root.add_child(module)
		modules[mat_id] = module
	return {
		"root": root,
		"modules": modules,
		"visible": false,
		"action_id": str(action.get("id", ""))
	}


func _mat_collection_connector(color: Color) -> Control:
	var line = ColorRect.new()
	line.custom_minimum_size = Vector2(7, MAT_COLLECTION_CONNECTOR_HEIGHT + 5.0)
	line.size = line.custom_minimum_size
	line.color = color.darkened(0.34)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.z_index = 0
	return line


func _sync_mat_collection_row_position(card: Dictionary, visual_card_height: float) -> void:
	var collection = card.get("mat_collection", {}) as Dictionary
	if collection.is_empty(): return
	var root = collection.get("root") as Control
	if not is_instance_valid(root): return
	root.offset_top = maxf(1.0, visual_card_height - MAT_COLLECTION_CONNECTOR_TOP_OVERLAP)
	root.offset_bottom = root.offset_top + MAT_COLLECTION_AREA_HEIGHT


# Use the font's width axis to keep the full material name on one line
# without shrinking the text or changing the shared holder geometry.
func material_label_font(font: Font, text: String, available: float) -> Font:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x <= available: return font
	var narrow := FontVariation.new()
	narrow.base_font = font
	var server := TextServerManager.get_primary_interface()
	var width := server.name_to_tag("wdth")
	var weight := server.name_to_tag("wght")
	narrow.variation_opentype = {width: 84, weight: 400}
	narrow.variation_embolden = 0.15
	if narrow.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x > available:
		narrow.variation_opentype = {width: 75, weight: 500}
		narrow.variation_embolden = 0.35
	if narrow.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x > available:
		narrow.variation_opentype = {width: 75, weight: 300}
		narrow.variation_embolden = 0.6
	return narrow


func _mat_collection_module(mat_id: String, skill_id := "", action_id := "", compact := false, inventory := false) -> Control:
	var panel = Control.new()
	var draw_size := Vector2(280,244) if compact else MAT_COLLECTION_MODULE_SIZE
	panel.custom_minimum_size = draw_size
	panel.size = draw_size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_meta("mat_id", mat_id)
	var background = RoundedTextureRect.new()
	background.texture = host.visual_texture_cache._texture_or_visual_fallback(_box_background_path(mat_id))
	background.radius = 21.0
	background.mask_inset = 0.0
	background.corner_mask_mode = 1
	background.fallback_color = Color.WHITE
	background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.z_index = 0
	panel.add_child(background)
	var chrome = Panel.new()
	chrome.set_anchors_preset(Control.PRESET_FULL_RECT)
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chrome.z_index = 2
	chrome.add_theme_stylebox_override("panel", _mat_collection_module_style(mat_id))
	panel.add_child(chrome)
	var margin = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	UiLayout.padding(margin, 23, 21, 23, 21)
	if compact:
		for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.z_index = 3
	panel.add_child(margin)
	var stack = VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 4 if compact else 11)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(stack)
	var name_label = host._label(_box_name(mat_id), 48, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	name_label.add_theme_color_override("font_outline_color", host.COLOR_INK)
	name_label.add_theme_constant_override("outline_size", 9)
	var font: Font = name_label.get_theme_font("font")
	var available := draw_size.x - (32.0 if compact else 54.0)
	var fitted := material_label_font(font, name_label.text, available)
	if fitted != font: name_label.add_theme_font_override("font", fitted)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(name_label)
	var icon = host.visual_texture_cache._image(_box_icon_path(mat_id), Vector2(80,80) if compact else Vector2(180,180))
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(icon)
	var amount_label = host._label(_box_amount_text(mat_id), 55, Color("#fff3b6"), HORIZONTAL_ALIGNMENT_CENTER)
	amount_label.add_theme_color_override("font_outline_color", host.COLOR_INK)
	amount_label.add_theme_constant_override("outline_size", 12)
	amount_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if inventory and mat_id == "lens":
		UiLayout.padding(margin, 23, 15, 23, 27)
		stack.add_theme_constant_override("separation", 0)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 16)
		stack.add_child(row)
		amount_label.custom_minimum_size.x = 106
		row.add_child(amount_label)
		var use := RaisedButton.new()
		use.name = "InventoryLens"
		use.custom_minimum_size = Vector2(146, 78)
		use.accessibility_name = "Use a polished lens"
		use.setup(host, "Use", Color("#1483bd"), open_lens.bind(use))
		row.add_child(use)
	else:
		stack.add_child(amount_label)
	if mat_id == "honey":
		panel.add_child(_mat_honey_info_button())
	elif mat_id == "berries" and not skill_id.is_empty() and not action_id.is_empty():
		panel.add_child(_mat_berry_info_button())
		panel.add_child(_mat_berry_prep_button(skill_id, action_id))
	panel.set_meta("icon_id", icon.get_instance_id())
	panel.set_meta("name_label_id", name_label.get_instance_id())
	panel.set_meta("amount_label_id", amount_label.get_instance_id())
	return panel


func _mat_honey_info_button() -> Button:
	var button = Button.new()
	button.text = "i"
	button.tooltip_text = ""
	button.custom_minimum_size = Vector2(43, 43)
	button.size = button.custom_minimum_size
	button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	button.position = Vector2(-56.0, 14.0)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.z_index = 32
	button.add_to_group("skill_header_info_buttons")
	button.add_theme_font_size_override("font_size", 29)
	host._skill_detail_surface()._apply_info_symbol_button_text_color(button)
	button.add_theme_stylebox_override("normal", PassiveModuleStyles.round_button(host.COLOR_PANEL, host.COLOR_INK, Callable(host, "_surface_style"), Callable(host, "_theme_outline_color")))
	button.add_theme_stylebox_override("hover", PassiveModuleStyles.round_button(host.COLOR_PANEL.lightened(0.06), host.COLOR_INK, Callable(host, "_surface_style"), Callable(host, "_theme_outline_color")))
	button.add_theme_stylebox_override("pressed", PassiveModuleStyles.round_button(host.COLOR_GOLD.darkened(0.08), host.COLOR_INK, Callable(host, "_surface_style"), Callable(host, "_theme_outline_color")))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if host.app_bold_font != null:
		button.add_theme_font_override("font", host.app_bold_font)
	host.button_press_runtime.attach_button_depress_animation(button, 0.90)
	var popover = _mat_honey_info_popover()
	button.add_child(popover)
	host._passive_firepit_surface()._prewarm_passive_info_popover(popover)
	button.pressed.connect(Callable(host._passive_firepit_surface(), "_toggle_passive_info_popover").bind(popover))
	return button


func _mat_honey_info_popover() -> PanelContainer:
	var popover = PanelContainer.new()
	popover.position = Vector2(-580, 50)
	popover.custom_minimum_size = Vector2(620, 360)
	popover.size = popover.custom_minimum_size
	popover.visible = false
	popover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popover.z_index = 4095
	popover.z_as_relative = false
	popover.add_to_group("skill_header_info_popovers")
	popover.add_theme_stylebox_override("panel", PassiveModuleStyles.popup(host.COLOR_PANEL, host.COLOR_INK, Callable(host, "_surface_style")))
	var margin = MarginContainer.new()
	UiLayout.padding(margin, 14, 11, 14, 11)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popover.add_child(margin)
	var stack = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(stack)
	var title = host._label("Honey Stamina", 60, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(title)
	var body = host._label("Honey doubles stamina regen.\nEach honey consumed lasts 10 seconds.", 52, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(592, 270)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(body)
	return popover


func _mat_berry_info_button() -> Button:
	var button = Button.new()
	button.text = "i"
	button.name = "BerryInformationButton"
	button.add_to_group("feedback_help_buttons")
	button.tooltip_text = ""
	button.custom_minimum_size = Vector2(43, 43)
	button.size = button.custom_minimum_size
	button.position = Vector2(MAT_COLLECTION_MODULE_SIZE.x - 56.0, 14.0)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.z_index = 40
	button.add_to_group("skill_header_info_buttons")
	button.add_theme_font_size_override("font_size", 29)
	host._skill_detail_surface()._apply_info_symbol_button_text_color(button)
	button.add_theme_stylebox_override("normal", PassiveModuleStyles.round_button(host.COLOR_PANEL, host.COLOR_INK, Callable(host, "_surface_style"), Callable(host, "_theme_outline_color")))
	button.add_theme_stylebox_override("hover", PassiveModuleStyles.round_button(host.COLOR_PANEL.lightened(0.06), host.COLOR_INK, Callable(host, "_surface_style"), Callable(host, "_theme_outline_color")))
	button.add_theme_stylebox_override("pressed", PassiveModuleStyles.round_button(host.COLOR_GOLD.darkened(0.08), host.COLOR_INK, Callable(host, "_surface_style"), Callable(host, "_theme_outline_color")))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if host.app_bold_font != null:
		button.add_theme_font_override("font", host.app_bold_font)
	host.button_press_runtime.attach_button_depress_animation(button, 0.90)
	button.pressed.connect(func(): host._skill_detail_surface().show_activity_help_for_control(button, "berries"))
	return button


func _mat_berry_prep_button(skill_id: String, action_id: String) -> Button:
	var button := Button.new()
	button.text = ""
	button.tooltip_text = ""
	button.set_anchors_preset(Control.PRESET_FULL_RECT)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.z_index = 34
	button.add_to_group("berry_prep_buttons")
	button.set_meta("skill_id", skill_id)
	button.set_meta("action_id", action_id)
	button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("hover", _berry_prep_hover_style(false))
	button.add_theme_stylebox_override("pressed", _berry_prep_hover_style(true))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	host.button_press_runtime.attach_button_depress_animation(button, 0.98)

	var hint := _berry_prep_hint_label(host.material_runtime.berry_prep_matches(skill_id, action_id, Callable(host, "_action_data"), Callable(host, "_action_key")))
	button.add_child(hint)
	button.set_meta("berry_prep_hint_label_id", hint.get_instance_id())

	button.pressed.connect(attempt_apply_berry_prep.bind(skill_id, action_id))
	return button


func _berry_prep_hint_label(_prepped: bool) -> Label:
	var node := host._label("", 54, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER) as Label
	node.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	UiLayout.offsets(node, 22.0, -63.0, -22.0, -21.0)
	node.add_theme_color_override("font_outline_color", host.COLOR_INK)
	node.add_theme_constant_override("outline_size", 8)
	node.z_index = 35
	return node


func _berry_prep_hover_style(pressed := false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.25, 0.45, 0.14 if pressed else 0.07)
	style.border_color = Color(1.0, 0.86, 0.50, 0.42 if pressed else 0.28)
	style.set_border_width_all(4 if pressed else 0)
	style.set_corner_radius_all(21)
	return style


func _mat_collection_module_style(mat_id: String) -> StyleBoxFlat:
	var style = UiLayout.panel_style(Color(1, 1, 1, 0.0), host.COLOR_INK, 5, 21)
	style.shadow_color = Color(0, 0, 0, 0.28)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 5)
	return style


func _play_mat_collection_feedback(key: String, awarded_mats: Array, harvest_count := 1) -> void:
	if awarded_mats.is_empty() or not host._reward_feedback_surface()._skill_action_reward_feedback_visible():
		return
	var card = host._reward_feedback_surface()._reward_feedback_card_for_key(key)
	if card.is_empty() or not host._reward_feedback_surface()._activity_reward_card_visible(key,card):
		return
	var art = host._app_lifecycle_runtime().valid_control_ref(card.get("art"))
	if art == null or not art.is_visible_in_tree():
		art = host._app_lifecycle_runtime().valid_control_ref(card.get("art_panel"))
	var collection = card.get("mat_collection", {}) as Dictionary
	if art == null or collection.is_empty(): return
	var modules = collection.get("modules", {}) as Dictionary
	var index = 0
	for raw_reward in awarded_mats:
		if typeof(raw_reward) != TYPE_DICTIONARY: continue
		var reward = raw_reward as Dictionary
		var mat_id = str(reward.get("id", ""))
		var amount = maxf(0.0, float(reward.get("amount", 0.0)))
		if amount <= 0.0001: continue
		var module = modules.get(mat_id) as Control
		if not is_instance_valid(module) or not module.is_visible_in_tree(): continue
		for _harvest in range(clampi(int(reward.get("harvest_count",harvest_count)), 1, 2)):
			var delay_offset := float(_harvest) * 0.30
			# The orchard has its own row-to-basket flight. Keep the shared
			# collection box feedback without sending a second fruit over the HUD.
			if not card.action.get("production", {}).get("orchard", false):
				_spawn_mat_collection_flyer(art, module, mat_id, index, delay_offset)
			_pulse_mat_collection_module(module, index, delay_offset)
			index += 1


func _spawn_mat_collection_flyer(source: Control, target: Control, mat_id: String, index: int, delay_offset := 0.0) -> void:
	if source == null or target == null or not is_instance_valid(source) or not is_instance_valid(target):
		return
	var flyer = TextureRect.new()
	flyer.texture = host.visual_texture_cache._texture_or_visual_fallback(_box_icon_path(mat_id))
	flyer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flyer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	flyer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flyer.add_to_group(RewardFeedbackSurface.REWARD_ICON_FLOAT_GROUP)
	flyer.set_meta("mat_flyer_item_id",mat_id)
	flyer.set_meta("mat_flyer_target_id",target.get_instance_id())
	flyer.z_index = RewardFeedbackSurface.REWARD_FLOAT_Z + 16
	flyer.z_as_relative = false
	flyer.size = Vector2(180, 180)
	flyer.pivot_offset = flyer.size * 0.5
	var source_rect = source.get_global_rect()
	var target_rect = target.get_global_rect()
	var start = source_rect.get_center() - flyer.size * 0.5 + Vector2(randf_range(-17.0, 17.0), randf_range(-13.0, 9.0))
	var end = target_rect.get_center() - flyer.size * 0.5 + Vector2(randf_range(-11.0, 11.0), randf_range(-9.0, 9.0))
	flyer.set_meta("mat_flyer_landing_offset",end+flyer.size*.5-target_rect.get_center())
	var travel = end - start
	var min_arc_x = minf(start.x, end.x)
	var max_arc_x = maxf(start.x, end.x)
	var midpoint = (start + end) * 0.5
	var screen_center_x = host.get_viewport_rect().size.x * 0.5 - flyer.size.x * 0.5
	var center_pull_x = lerpf(midpoint.x, screen_center_x, 0.36)
	var arc_control_x = clampf(center_pull_x + randf_range(-21.0, 21.0), min_arc_x, max_arc_x)
	var arc_lift = maxf(95.0, minf(180.0, travel.length() * randf_range(0.32, 0.48)))
	var arc_control = Vector2(arc_control_x, minf(start.y, end.y) - arc_lift)
	flyer.position = start
	flyer.scale = Vector2(0.62, 0.62)
	flyer.rotation_degrees = randf_range(-12.0, 12.0)
	flyer.modulate = Color(1, 1, 1, 0.0)
	host.add_child(flyer)
	var tween = host.create_tween()
	flyer.set_meta("mat_flyer_tween", tween)
	tween.set_parallel(true)
	var delay = float(index) * 0.055 + delay_offset
	tween.tween_property(flyer, "modulate:a", 1.0, 0.08).set_delay(delay)
	tween.tween_property(flyer, "scale", Vector2(1.08, 1.08), 0.16).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_method(
		Callable(self, "_apply_mat_collection_flyer_arc").bind(flyer.get_instance_id(), start, arc_control, end, flyer.rotation_degrees, flyer.rotation_degrees + randf_range(-34.0, 34.0)),
		0.0,
		1.0,
		MAT_COLLECTION_FLYER_ARC_SECONDS
	).set_delay(delay + 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(flyer, "scale", Vector2(0.34, 0.34), 0.22).set_delay(delay + MAT_COLLECTION_FLYER_ARC_SECONDS * 0.78).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(flyer, "modulate:a", 0.0, 0.14).set_delay(delay + 0.08 + MAT_COLLECTION_FLYER_ARC_SECONDS)
	tween.finished.connect(_finish_mat_collection_flyer_tween.bind(flyer.get_instance_id()))


func _finish_mat_collection_flyer_tween(flyer_id: int) -> void:
	var flyer = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(flyer_id))
	if flyer == null: return
	if flyer.has_meta("mat_flyer_tween"):
		flyer.remove_meta("mat_flyer_tween")
	flyer.queue_free()


func _apply_mat_collection_flyer_arc(progress: float, flyer_id: int, start: Vector2, control: Vector2, end: Vector2, start_rotation: float, end_rotation: float) -> void:
	var flyer = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(flyer_id))
	if flyer == null: return
	var t = clampf(progress, 0.0, 1.0)
	flyer.set_meta("mat_flyer_progress",t)
	var target: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(flyer.get_meta("mat_flyer_target_id",0))))
	if target == null or not target.is_visible_in_tree():
		_finish_mat_collection_flyer_tween(flyer_id)
		return
	end=target.get_global_rect().get_center()-flyer.size*.5+Vector2(flyer.get_meta("mat_flyer_landing_offset",Vector2.ZERO))
	var a = start.lerp(control, t)
	var b = control.lerp(end, t)
	flyer.position = a.lerp(b, t)
	flyer.rotation_degrees = lerpf(start_rotation, end_rotation, t)


func _pulse_mat_collection_module(module: Control, index: int, delay_offset := 0.0) -> void:
	if not is_instance_valid(module): return
	host._app_lifecycle_runtime()._kill_meta_tween(module, "mat_pulse_tween")
	var icon_id = int(module.get_meta("icon_id", 0))
	var icon = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(icon_id))
	if icon == null: return
	module.scale = Vector2.ONE
	icon.pivot_offset = icon.size * 0.5
	icon.scale = Vector2.ONE
	var tween = host.create_tween()
	module.set_meta("mat_pulse_tween", tween)
	var delay = float(index) * 0.055 + delay_offset + 0.08 + MAT_COLLECTION_FLYER_ARC_SECONDS
	tween.tween_property(icon, "scale", Vector2(1.18, 1.18), 0.08).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(icon, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_mat_collection_module_pulse_tween.bind(module.get_instance_id(), icon.get_instance_id()))


func _finish_mat_collection_module_pulse_tween(module_id: int, icon_id: int) -> void:
	var icon = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(icon_id))
	if icon != null:
		icon.scale = Vector2.ONE
	var module = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(module_id))
	if module != null and module.has_meta("mat_pulse_tween"):
		module.remove_meta("mat_pulse_tween")


# The room open under a card for its materials row, 0 to MAT_COLLECTION_AREA_HEIGHT.
# The card's slot is the card plus this room, wherever the card's own height is.
func _apply_mat_room(value: float, card: Dictionary) -> void:
	card["mat_room"] = maxf(0.0, value)
	host._skill_detail_surface()._apply_activity_slot_height(card)


func _clear_mat_collection_height_tween_meta(card_root_id: int) -> void:
	var card_root = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(card_root_id)) if card_root_id != 0 else null
	if card_root != null and card_root.has_meta("mat_collection_height_tween"):
		card_root.remove_meta("mat_collection_height_tween")


func _sync_visible_mat_collection_for_action(skill_id: String, action_id: String, running: bool) -> void:
	var card: Dictionary = host._reward_feedback_surface()._visible_action_feedback_card(skill_id, action_id)
	if card.is_empty(): return
	_sync_mat_collection_card(card, running, false)


# Brings a card's row and its room to whether its activity is running right now.
func settle_mat_collection_card(card: Dictionary) -> void:
	var skill_id := str(card.get("skill_id", ""))
	var action_id := str(card.get("action_id", ""))
	var events = host._temporary_event_runtime()
	var running: bool = (host.running_skill_id == skill_id and host.running_action_id == action_id) or (events.event_running_skill_id == skill_id and events.event_running_action_id == action_id)
	_sync_mat_collection_card(card, running, false)


func _sync_mat_collection_card(card: Dictionary, running: bool, instant := false) -> void:
	var stage=card.get("production_stage")
	if is_instance_valid(stage) and stage.has_method("sync_honey_inventory"):
		stage.sync_honey_inventory(running,instant)
		return
	if is_instance_valid(stage) and stage.has_method("sync_factory_inventory"):
		stage.sync_factory_inventory(running,instant)
	var collection = card.get("mat_collection", {}) as Dictionary
	if collection.is_empty(): return
	if bool(card.get("page_copy_suppresses_collection_modules", false)):
		collection["visible"] = false
		card["mat_collection"] = collection
		var suppressed_root = collection.get("root") as Control
		if is_instance_valid(suppressed_root):
			suppressed_root.modulate.a = 0.0
			suppressed_root.scale = Vector2(0.94, 0.94)
		return
	var card_root = card.get("root") as Control
	var visual_card_height = ActivityCardStyles.root_height(bool(card.get("bonus_expanded", false)), host.ACTION_CARD_HEIGHT, host.ACTION_CARD_EXPANDED_HEIGHT, host.ACTION_CARD_3D_DEPTH_OFFSET.y)
	# The card's own height is whatever the detail surface gave its root: a rest
	# activity or one with a Wisdom requirement is taller than the plain formula
	# above. Working from that formula made this tween and the card's own pull
	# the entry 10 px back and forth for as long as the page was open.
	if is_instance_valid(card_root):
		visual_card_height = card_root.custom_minimum_size.y
	_sync_mat_collection_row_position(card, visual_card_height)
	var seed_layout = not bool(collection.get("layout_initialized", false)) or (running and not bool(collection.get("ever_visible", false)))
	# The room under the card: open while the activity runs. The slot is the card
	# plus this room, so the room opens and closes on its own clock whatever the
	# card's stat panel is doing. When this sized the whole slot from the card's
	# height of the moment, and the panel sized it too, each undid the other.
	var target_room := MAT_COLLECTION_AREA_HEIGHT if running else 0.0
	var room := float(card.get("mat_room", 0.0))
	# This runs every frame while the activity runs and while its bar drains after
	# a stop. A tween already on its way to this room is left alone: restarted
	# each frame it never got past its slow start, and the room stayed open. One
	# on its way to the other state is stopped even when the room has not moved
	# yet, or a stop followed at once by a start still closed the room.
	var room_changing := false
	var heading := -1.0
	if is_instance_valid(card_root) and card_root.has_meta("mat_collection_height_tween"):
		heading = float(card_root.get_meta("mat_collection_height_target", -1.0))
	var heading_there := is_equal_approx(heading, target_room)
	if heading >= 0.0 and (instant or not heading_there):
		# An instant sync shows or hides the row at once, so the room goes with it.
		host._app_lifecycle_runtime()._kill_meta_tween(card_root, "mat_collection_height_tween")
		heading_there = false
	if absf(room - target_room) > 0.5 and not heading_there:
		if instant or seed_layout or card_root == null or not is_instance_valid(card_root):
			_apply_mat_room(target_room, card)
		else:
			room_changing = true
			var height_tween = card_root.create_tween()
			card_root.set_meta("mat_collection_height_tween", height_tween)
			card_root.set_meta("mat_collection_height_target", target_room)
			# The room closes once the row has faded, so the row is never over the
			# activity below while it can still be seen.
			height_tween.tween_method(_apply_mat_room.bind(card), room, target_room, MAT_COLLECTION_APPEAR_SECONDS).set_delay(0.0 if running else MAT_COLLECTION_FADE_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if running else Tween.EASE_IN)
			height_tween.finished.connect(Callable(self, "_clear_mat_collection_height_tween_meta").bind(card_root.get_instance_id()))
	collection["layout_initialized"] = true
	if running:
		collection["ever_visible"] = true
	card["mat_collection"] = collection
	var root = collection.get("root") as Control
	if not is_instance_valid(root): return
	var modules = collection.get("modules", {}) as Dictionary
	for raw_mat_id in modules.keys():
		var mat_id = str(raw_mat_id)
		var module = modules.get(raw_mat_id) as Control
		if not is_instance_valid(module): continue
		var amount_label_id = int(module.get_meta("amount_label_id", 0))
		var amount_label = host._app_lifecycle_runtime().valid_label_ref(instance_from_id(amount_label_id))
		if amount_label != null:
			host._app_lifecycle_runtime().set_label_text_if_changed(amount_label, _box_amount_text(mat_id))
	if bool(collection.get("visible", false)) == running and not instant: return
	collection["visible"] = running
	card["mat_collection"] = collection
	host._app_lifecycle_runtime()._kill_meta_tween(root, "mat_collection_tween")
	if instant:
		root.modulate.a = 1.0 if running else 0.0
		root.scale = Vector2.ONE if running else Vector2(0.94, 0.94)
		return
	var tween = host.create_tween()
	root.set_meta("mat_collection_tween", tween)
	tween.set_parallel(true)
	# The row shows once its room has opened and is gone before the room closes.
	var appear_delay := MAT_COLLECTION_APPEAR_SECONDS if running and room_changing else 0.0
	tween.tween_property(root, "modulate:a", 1.0 if running else 0.0, MAT_COLLECTION_FADE_SECONDS).set_delay(appear_delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if running else Tween.EASE_IN)
	tween.tween_property(root, "scale", Vector2.ONE if running else Vector2(0.94, 0.94), MAT_COLLECTION_FADE_SECONDS).set_delay(appear_delay).set_trans(Tween.TRANS_BACK if running else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if running else Tween.EASE_IN)
	tween.finished.connect(host._app_lifecycle_runtime()._remove_meta_from_instance_id.bind(root.get_instance_id(), "mat_collection_tween"))
