extends CanvasLayer

const SkillTheme = preload("res://scripts/ui/theme_styles.gd")
const Symbols = preload("res://scripts/ui/skill_icon_badge.gd")
const CANCEL_COLOR := Color("#64748b")
var host
var stack: VBoxContainer
var buttons: Dictionary = {}
var origin: Vector2
var blocker := Control.new()
var shade := ColorRect.new()
var scroll := ScrollContainer.new()
var closing := false
var column_skill := ""
var reward_name := ""


static func raised_button(game, fill: Color) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var styles = game.activity_queue_surface
	var up = styles._module_utility_button_style(fill)
	var down = styles._module_utility_button_style(fill, true)
	button.add_theme_stylebox_override("normal", up)
	button.add_theme_stylebox_override("hover", up)
	# Reuse the baked pressed face. Drawing a new shade per skill stalls the first open.
	button.add_theme_stylebox_override("disabled", down)
	button.add_theme_stylebox_override("pressed", down)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	game.button_press_runtime.attach_button_depress_animation(button, 0.972)
	return button


static func outlined(game, text: String, pixels: int) -> Label:
	var label: Label = game._label(text, pixels, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color("#171615"))
	label.add_theme_constant_override("outline_size", 18)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func face(button: Button, inset: int) -> HBoxContainer:
	var padding := MarginContainer.new()
	padding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(padding)
	padding.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	padding.add_theme_constant_override("margin_left", inset)
	padding.add_theme_constant_override("margin_right", inset)
	padding.add_theme_constant_override("margin_bottom", 16)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(row)
	return row


static func image_icon(game, path: String, side: int) -> TextureRect:
	var icon: TextureRect = game.visual_texture_cache._image(path, Vector2(side,side))
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return icon


# Keep both the choice and its reward over the column that opened it.
func begin(game, source: Control, skill: String, panel_name: String, effect_name: String) -> void:
	column_skill = skill
	reward_name = effect_name
	host = game
	var previous: Node = host.get_node_or_null(NodePath(reward_name))
	if previous: previous.queue_free()
	# The source can disappear as soon as the last item is consumed.
	var canvas: Vector2 = host.get_viewport_rect().size
	origin = (source.get_global_transform_with_canvas() * (source.size * 0.5)) / canvas
	origin.y = clampf(origin.y, 0.37, 0.60)
	layer = host.BOOT_WARMUP_LAYER - 1
	name = panel_name
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)
	blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.04, 0.035, 0.06, 0.84)
	blocker.add_child(shade)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	blocker.add_child(scroll)
	set_process(host.desktop_layout.available() and host.current_screen == "skill")
	if is_processing():
		_position_column()
	else:
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Fade only the backdrop so text from the activity never shows through a skill button.
	shade.modulate.a = 0.0
	create_tween().tween_property(shade, "modulate:a", 1.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	stack = VBoxContainer.new()
	stack.custom_minimum_size.x = minf(944, host.get_viewport_rect().size.x - 72)
	stack.add_theme_constant_override("separation", 24)
	center.add_child(stack)


func add_skill(skill: Dictionary, label: String, prefix: String, height: int) -> Button:
	var id := str(skill.id)
	var color := SkillTheme.skill_theme_color(id, host.COLOR_BLUE)
	var button := raised_button(host, color)
	button.name = prefix + id
	button.custom_minimum_size.y = height
	stack.add_child(button)
	var row := face(button, 36)
	row.add_child(image_icon(host, Symbols.icon_path(id), 164))
	var title := outlined(host, str(skill.name), 64)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var xp := outlined(host, label, 60)
	row.add_child(xp)
	buttons[id] = xp
	return button


func add_cancel(button_name: String) -> void:
	var cancel := raised_button(host, CANCEL_COLOR)
	cancel.name = button_name
	cancel.custom_minimum_size = Vector2(470, 148)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	face(cancel, 24).add_child(outlined(host, "Cancel", 62))
	cancel.pressed.connect(close)
	stack.add_child(cancel)


# The desktop may reflow from three columns to one with a choice open.
func _process(_delta: float) -> void:
	_position_column()


func _position_column() -> void:
	var desktop = host.desktop_layout
	if desktop.rendering: return
	var canvas: Vector2 = host.get_viewport_rect().size
	var bounds := Rect2(Vector2.ZERO, canvas)
	if desktop.enabled():
		for column in desktop.columns:
			if column.skill_id != column_skill or not is_instance_valid(column.page): continue
			bounds = column.page.get_global_rect().grow_individual(desktop.GAP * 0.5, 0, desktop.GAP * 0.5, 0)
			bounds.position.y = 0
			bounds.size.y = canvas.y - desktop.RIBBON_HEIGHT
			break
	if scroll.get_rect().is_equal_approx(bounds): return
	scroll.position = bounds.position
	scroll.size = bounds.size
	origin.x = bounds.get_center().x / canvas.x
	if bounds.position.x < desktop.EDGE: bounds = bounds.expand(Vector2.ZERO)
	if canvas.x - bounds.end.x < desktop.EDGE: bounds = bounds.expand(Vector2(canvas.x, 0))
	shade.position = bounds.position
	shade.size = bounds.size


func close() -> void:
	if closing: return
	closing = true
	host._input_routing_shell()._block_background_input_briefly(180)
	scroll.hide()
	var fade := create_tween()
	fade.tween_property(shade, "modulate:a", 0.0, 0.13)
	fade.tween_callback(queue_free)


func show_reward(id: String, text: String, pixels: int, plate := false) -> void:
	var layer_fx := CanvasLayer.new()
	layer_fx.name = reward_name
	layer_fx.layer = layer
	host.add_child(layer_fx)
	var reward := RewardBurst.new()
	reward.origin = origin
	# Some item buttons are beside the edge of a card. Keep the full reward,
	# including its skill icon, centered over the chooser's column.
	reward.origin.x = scroll.get_rect().get_center().x / host.get_viewport_rect().size.x
	reward.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer_fx.add_child(reward)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 22)
	reward.add_child(row)
	row.add_child(image_icon(host, Symbols.icon_path(id), 132))
	var label := outlined(host, text, pixels)
	label.add_theme_color_override("font_color", Color("#ffdd49"))
	label.add_theme_constant_override("outline_size", 17 if plate else 26)
	row.add_child(label)
	row.size = row.get_combined_minimum_size()
	row.position = -row.size * 0.5
	if plate:
		reward.plate = StyleBoxFlat.new()
		reward.plate.bg_color = Color("#153850")
		reward.plate.border_color = Color("#141414")
		reward.plate.set_corner_radius_all(88)
		reward.plate.set_border_width_all(10)
		reward.plate_rect = row.get_rect().grow_individual(38, 19, 48, 19)
	reward.animate(0.0)
	var motion := reward.create_tween()
	motion.tween_method(reward.animate, 0.0, 1.0, 1.32)
	motion.tween_callback(layer_fx.queue_free)


class RewardBurst extends Control:
	var progress := 0.0
	var origin: Vector2
	var plate: StyleBoxFlat
	var plate_rect: Rect2

	func animate(t: float) -> void:
		progress = t
		position = get_viewport_rect().size * origin
		position.y += 96.0 - 218.0 * (1.0 - pow(1.0 - t, 3.0))
		var pop := clampf(t / 0.26, 0.0, 1.0)
		scale = Vector2.ONE * (0.55 + 0.45 * pop + 0.34 * sin(PI * pop))
		modulate.a = 1.0 - smoothstep(0.72, 1.0, t)
		queue_redraw()

	func _draw() -> void:
		var travel := 1.0 - pow(1.0 - progress, 4.0)
		for i in 16:
			var angle := TAU * i / 16.0 + 0.14
			var point := Vector2(cos(angle) * 366, sin(angle) * 210) * travel
			point.y += 106.0 * progress * progress
			var radius := (26.0 if i % 2 == 0 else 16.0) * sin(PI * sqrt(progress))
			if radius < 2.0: continue
			draw_set_transform(point, angle + progress * 2.5)
			var star := PackedVector2Array()
			for j in 8:
				star.append(Vector2.from_angle(TAU * j / 8.0) * radius * (1.0 if j % 2 == 0 else 0.42))
			draw_colored_polygon(star, Color("#ffdb31") if i % 3 else Color.WHITE)
			star.append(star[0])
			draw_polyline(star, Color("#171615"), minf(6.0, radius * 0.32), true)
		if plate:
			draw_set_transform(Vector2.ZERO)
			draw_style_box(plate, plate_rect)
