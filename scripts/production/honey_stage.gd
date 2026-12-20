extends "res://scripts/production/stage.gd"

const CollectionSurface = preload("res://scripts/ui/material_collection_surface.gd")
const BOX_SIZE := CollectionSurface.MAT_COLLECTION_MODULE_SIZE
const CONNECTOR := CollectionSurface.MAT_COLLECTION_CONNECTOR_HEIGHT
const TOP_ROOM := BOX_SIZE.y + CONNECTOR
const BOTTOM_ROOM := CollectionSurface.MAT_COLLECTION_AREA_HEIGHT
var input_root: Control
var input_box: Control
var bottle_toggle: Button
var use_toggle: Button
var lower_root: Control
var lower_boxes: Dictionary
var input_line: ColorRect
var output_lines: Dictionary = {}
var open_amount := 0.0
var target_open := false
var access := false
var fit_pending := false
var badge_id := ""
var resource_badge: Control

static func attach_honey(owner, record: Dictionary) -> void:
	var stage = load("res://scripts/production/honey_stage.gd").new()
	stage.host = owner
	stage.card = record
	stage.name = "HoneyInventories"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.regular_layout = true
	record.root.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	record.production_stage = stage
	stage.setup_honey()

func setup_honey() -> void:
	var surface = host._material_collection_surface()
	lower_root = card.mat_collection.root
	lower_root.reparent(self)
	lower_root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	lower_boxes = card.mat_collection.modules
	for child in lower_root.get_children():
		if child is ColorRect: child.queue_free()
	for id in lower_boxes:
		output_lines[id] = make_line(lower_root)
	input_root = Control.new()
	input_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(input_root)
	input_box = surface._mat_collection_module("empty-bottle")
	input_root.add_child(input_box)
	var title: Label = instance_from_id(int(input_box.get_meta("name_label_id")))
	title.text = "Bottles"
	input_line = make_line(input_root)
	bottle_toggle = add_inventory_toggle(input_box, "Bottle: Off", func(): host._production_runtime().state.bottling = not host._production_runtime().state.bottling)
	use_toggle = add_inventory_toggle(lower_boxes["bottled-honey"], "Use: Off", func(): host._production_runtime().state.use_bottled_honey = not host._production_runtime().state.use_bottled_honey)
	for toggle in [bottle_toggle, use_toggle]:
		toggle.toggle_mode = true
		for state_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			toggle.add_theme_color_override(state_name, Color("#181817"))
	for child in card.art_panel.get_children():
		if child is Control and child.z_index == 30:
			resource_badge = child
			break
	sync_honey_inventory(host.running_skill_id == card.skill_id and host.running_action_id == card.action_id, true)

func add_inventory_toggle(box: Control, text: String, callback: Callable) -> Button:
	var icon: TextureRect = instance_from_id(int(box.get_meta("icon_id")))
	var amount: Label = instance_from_id(int(box.get_meta("amount_label_id")))
	var stack: VBoxContainer = icon.get_parent()
	# Keep the shared square, artwork size and text styles. Sharing one row
	# between icon and count leaves room for the requested control inside it.
	var inventory_row := HBoxContainer.new()
	inventory_row.alignment = BoxContainer.ALIGNMENT_CENTER
	inventory_row.add_theme_constant_override("separation", 10)
	inventory_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(inventory_row)
	icon.reparent(inventory_row)
	amount.reparent(inventory_row)
	amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amount.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 10)
	var toggle_row := HBoxContainer.new()
	toggle_row.z_index = 310
	stack.add_child(toggle_row)
	var toggle := button(text, callback, toggle_row)
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return toggle

func make_line(parent: Control) -> ColorRect:
	var line := ColorRect.new()
	line.color = host.material_runtime.color("honey").darkened(.35)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.z_index = -1
	parent.add_child(line)
	return line

func sync_honey_inventory(active: bool, instant := false) -> void:
	var next_access: bool = host._production_runtime().bottles_available()
	# Mounting an already unlocked shelf while scrolling must never center it.
	# Only a newly opened, running hive may request a reveal.
	if instant or not active: fit_pending = false
	elif next_access != access: fit_pending = true
	access = next_access
	# The pinned list has its own active shelf. Never expand its duplicate.
	var suppressed := bool(card.get("page_copy_suppresses_collection_modules", false))
	if suppressed:
		open_amount = 0.0
		fit_pending = false
	var next_open := not suppressed and (active or access)
	if not instant and active and next_open and not target_open: fit_pending = true
	target_open = next_open
	if instant: open_amount = 1.0 if target_open else 0.0
	refresh_controls()
	apply_honey_layout()

func _process(delta: float) -> void:
	if not is_instance_valid(host) or not is_instance_valid(card.root): return
	var active: bool = host.running_skill_id == card.skill_id and host.running_action_id == card.action_id
	sync_honey_inventory(active)
	open_amount = move_toward(open_amount, 1.0 if target_open else 0.0, delta/.28)
	apply_honey_layout()
	if fit_pending and open_amount >= .999:
		fit_pending = false
		fit_into_view()

func refresh_controls() -> void:
	var production = host._production_runtime()
	bottle_toggle.text = "Bottle: On" if production.state.bottling else "Bottle: Off"
	use_toggle.text = "Use: On" if production.state.use_bottled_honey else "Use: Off"
	bottle_toggle.set_pressed_no_signal(bool(production.state.bottling))
	use_toggle.set_pressed_no_signal(bool(production.state.use_bottled_honey))
	bottle_toggle.modulate = Color("#a9e996") if production.state.bottling else Color.WHITE
	use_toggle.modulate = Color("#a9e996") if production.state.use_bottled_honey else Color.WHITE
	var surface = host._material_collection_surface()
	for box in [input_box, lower_boxes.honey, lower_boxes["bottled-honey"]]:
		var count: Label = instance_from_id(int(box.get_meta("amount_label_id")))
		count.text = surface._box_amount_text(str(box.get_meta("mat_id")))
	var output_id: String = production.honey_output_id()
	if output_id != badge_id and is_instance_valid(resource_badge):
		badge_id = output_id
		for child in resource_badge.get_children():
			if child is TextureRect: child.texture = tex(output_id)

func apply_honey_layout() -> void:
	var width: float = card.root.size.x
	var top: float = TOP_ROOM * open_amount if access else 0.0
	var bottom: float = BOTTOM_ROOM * open_amount
	card.factory_inventory_top_room = top
	card.mat_room = top + bottom
	card.root.position.y = top
	host._skill_detail_surface()._apply_activity_slot_height(card)
	input_root.position = Vector2((width-BOX_SIZE.x)*.5, -top)
	input_root.visible = access and open_amount > 0
	input_root.modulate.a = open_amount
	input_line.position = Vector2(BOX_SIZE.x*.5-3,BOX_SIZE.y)
	input_line.size = Vector2(6,CONNECTOR)
	lower_root.position = Vector2(0,card.root.custom_minimum_size.y)
	lower_root.size = Vector2(width,bottom)
	lower_root.visible = open_amount > 0
	lower_root.modulate.a = open_amount
	lower_root.scale = Vector2.ONE
	card.mat_collection.visible = target_open
	var gap: float = CollectionSurface.MAT_COLLECTION_MODULE_GAP
	var total: float = BOX_SIZE.x*2+gap if access else BOX_SIZE.x
	var index := 0
	for id in ["honey","bottled-honey"]:
		var box: Control = lower_boxes[id]
		box.visible = access or id == "honey"
		box.position = Vector2((width-total)*.5+index*(BOX_SIZE.x+gap),CONNECTOR)
		var line: ColorRect = output_lines[id]
		line.visible = box.visible
		line.position = Vector2(box.position.x+BOX_SIZE.x*.5-3,0)
		line.size = Vector2(6,CONNECTOR+2)
		index += 1

func fit_into_view() -> void:
	if host.current_screen != "skill" or host.selected_skill_id != card.skill_id: return
	var scroll: MobileScrollContainer = host.detail_actions_scroll
	if not is_instance_valid(scroll) or not scroll.is_ancestor_of(self) or not is_visible_in_tree(): return
	if scroll.drag_tracking or scroll.drag_scrolling or absf(scroll.velocity) > 1.0 or scroll.has_meta("tier_fold"): return
	var top: float = card.root.global_position.y - float(card.factory_inventory_top_room)
	var height: float = card.root.custom_minimum_size.y + float(card.mat_room)
	var minimum: float = scroll.global_position.y + 8
	var maximum: float = host._current_canvas_size().y - host._reward_feedback_surface()._reward_float_reserved_bottom() - 8 - height
	var desired := clampf(top, minimum, maxf(minimum, maximum))
	if absf(top - desired) >= 1.0: scroll.scroll_to_vertical(scroll.scroll_vertical + roundi(top - desired), 0.22)
