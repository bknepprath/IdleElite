extends RefCounted

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const AchievementPresentation = preload("res://scripts/achievements/presentation.gd")
const AchievementState = preload("res://scripts/achievements/state.gd")
const MasteryState = preload("res://scripts/progression/mastery_state.gd")
const ActionRuntime = preload("res://scripts/gameplay/action_runtime.gd")
const LeaderboardPresentation = preload("res://scripts/leaderboard/presentation.gd")
const InputRoutingShell = preload("res://scripts/ui/input_routing_shell.gd")
const NavigationShell = preload("res://scripts/ui/navigation_shell.gd")
const MobileScrollContainer = preload("res://scripts/ui/mobile_scroll_container.gd")
const PassiveModuleStyles = preload("res://scripts/ui/passive_module_styles.gd")
const SkillIconBadge = preload("res://scripts/ui/skill_icon_badge.gd")
const CleanProgressBar = preload("res://scripts/ui/clean_progress_bar.gd")
const RaisedIconButton = preload("res://scripts/ui/raised_icon_button.gd")
const ActionArtUi = preload("res://scripts/ui/action_art_ui.gd")
# Fixed framing for still illustrations with wide transparent margins.
const HOME_ART_ZOOM := {
	"shoplift-from-money": 1.64, "sneak-past-tip-jar": 1.52,
	"pick-friendly-lock": 1.42, "swap-broom-price-tags": 1.40,
	"rob-the-tiny-bank-desk": 1.36, "steal-fortune-password": 1.36,
	"saw-planks": 1.42, "snap-a-twig-with-purpose": 1.36,
	"steal-a-penny": 1.30, "steal-mannequin-wallet": 1.30,
	"stack-bricks": 1.30, "hammer-nails": 1.26,
	"build-elite-tower": 1.28, "renovate-the-horizon": 1.28,
	"split-firewood": 1.28, "borrow-cookie-permanently": 1.26,
}
const HOME_COLUMN_WIDTH := 956
const HOME_COLUMN_GAP := 112
const IDLE_ELITE_LOGO_TEXTURE := "res://assets/content/logo/idle-elite-logo-cutout.png"
const OFFLINE_SUMMARY_MODAL_WIDTH := 960.0
const OFFLINE_SUMMARY_HIGHLIGHT_ROW_HEIGHT := 100.0
const OFFLINE_SUMMARY_MAX_HIGHLIGHTS := 4
const OFFLINE_SUMMARY_MODAL_VIEWPORT_MARGIN := Vector2(32, 40)
const ACHIEVEMENTS_MODAL_SIZE := Vector2(940, 1500)
const ACHIEVEMENTS_MODAL_VIEWPORT_MARGIN := Vector2(32, 40)
const ACHIEVEMENTS_MODAL_SCROLL_HEIGHT := 1090.0
const GLOBAL_BUFFS_MODAL_MIN_HEIGHT := 500.0
const GLOBAL_BUFFS_MODAL_BASE_HEIGHT := 266.0
const GLOBAL_BUFFS_MODAL_ROW_HEIGHT := 142.0
const GLOBAL_BUFFS_MODAL_MAX_HEIGHT := 1370.0
const GLOBAL_BUFFS_MODAL_SCROLL_CHROME := 238.0

class AchievementMedalSlotStrip:
	extends Control

	const BODY := 112.0
	const STEP := BODY * 0.72
	const RISE := 12.0
	const ZOOM := 1.16
	const GAP := 14.0
	# Control moves both offsets when translated. Keep their difference exact so
	# a 112 px TextureRect never draws at 111 px after a fractional tween step.
	const SUBPIXEL := Vector2(1.0 / 256.0, 1.0 / 256.0)
	var medal_icons: Array[TextureRect] = []
	var rest := PackedVector2Array()
	var rows: Array[Vector2i] = []
	var selected := -1
	var selected_center: Vector2
	var motion: Tween
	var pitch: float
	var row_step: float
	var radius: float

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED: _layout_icons()

	func _layout_icons() -> void:
		var count := medal_icons.size()
		visible = count > 0
		if not visible:
			if motion != null: motion.kill()
			selected = -1
			rest.clear()
			rows.clear()
			return
		var width := size.x if size.x > 0.0 else float(HOME_COLUMN_WIDTH)
		var tallest := 0.0
		var wing_count := 0
		radius = 0.0
		for icon in medal_icons:
			var rank := int(icon.get_meta("achievement_medal_level"))
			if AchievementPresentation.WINGED_MEDAL_DISPLAY_SCALES.has(rank): wing_count += 1
			var extent := BODY * AchievementPresentation.mastery_medal_display_scale(rank)
			var source: Vector2 = AchievementPresentation.MASTERY_MEDAL_FRAMES[rank - 1].region.size
			icon.size = Vector2(extent, extent * minf(1.0, source.y / source.x)).snapped(SUBPIXEL)
			icon.pivot_offset = icon.size * 0.5
			tallest = maxf(tallest, icon.size.y)
			radius = maxf(radius, icon.size.x * 0.5)

		# Stagger even rows. A short final row stays centered on the stack.
		var row_count := ceili(count / (8.0 if wing_count > 0 else 11.0))
		# Keep rows close but leave room for a lifted medal two rows down.
		row_step = tallest * 0.60
		if row_count >= 3:
			row_step = maxf(row_step, (tallest * (ZOOM + 1.0) * 0.5 + RISE + 8.0) * 0.5)
		var columns := ceili(float(count) / row_count)
		var stagger := BODY * 0.13 if row_count > 1 and count % row_count == 0 else 0.0
		var spacing := lerpf(STEP, BODY * 0.84, float(wing_count) / count)
		pitch = minf(spacing, (width - 2.0 * (radius + stagger + 2.0)) / maxi(1, columns - 1))
		rest.resize(count)
		rows.clear()
		var first := 0
		for row in row_count:
			var n := ceili(float(count - first) / (row_count - row))
			rows.append(Vector2i(first, first + n))
			var mid := width * 0.5 + (-stagger if row % 2 == 0 else stagger)
			var y := 26.0 + tallest * 0.5 + row * row_step
			for j in n:
				rest[first + j] = Vector2(mid + pitch * (j - (n - 1) * 0.5), y)
			first += n
		custom_minimum_size.y = ceilf(tallest + row_step * (row_count - 1) + 36.0)
		if selected >= count: selected = -1
		_arrange(false)

	# Open the stack around the touched column. Keep the ends inside the
	# separator width even for a row full of winged medals.
	func _open_space(points: PackedVector2Array) -> void:
		var center := rest[selected]
		var half := medal_icons[selected].size.x * ZOOM * 0.5
		var clearance := half + GAP + radius
		var fraction := 0.5
		for row in rows:
			if selected >= row.x and selected < row.y:
				fraction = float(selected - row.x) / maxi(1, row.y - row.x - 1)
				break
		var left := 0
		var right := 0
		var splits := PackedInt32Array()
		for row in rows:
			var active := selected >= row.x and selected < row.y
			var split := selected if active else row.x + roundi((row.y - row.x) * fraction)
			splits.append(split)
			if absf(rest[row.x].y - center.y) > row_step + 1.0: continue
			left = maxi(left, split - row.x)
			right = maxi(right, row.y - split - int(active))
		var inner_span := size.x - 2.0 * (radius + clearance + 2.0)
		var min_step := minf(BODY * 0.46, inner_span / maxi(1, left + right - 2))
		var from_left := radius + 2.0 + clearance + (left - 1) * min_step if left else half + 2.0
		var from_right := radius + 2.0 + clearance + (right - 1) * min_step if right else half + 2.0
		var axis := clampf(center.x, from_left, size.x - from_right)
		for i in rows.size():
			var row := rows[i]
			if absf(rest[row.x].y - center.y) > row_step + 1.0: continue
			var split := splits[i]
			_space_side(points, split - 1, split - row.x, -1, axis, clearance)
			if row.x <= selected and selected < row.y: split += 1
			_space_side(points, split, row.y - split, 1, axis, clearance)
		selected_center = Vector2(axis, center.y - RISE)
		points[selected] = selected_center

	func _space_side(points: PackedVector2Array, near: int, count: int, direction: int, axis: float, clearance: float) -> void:
		if count <= 0: return
		var edge := (axis if direction < 0 else size.x - axis) - radius - 2.0
		# Only the rim beside the selection needs clearance. A wing on
		# the far side of the pile should not widen a gap between coins.
		var start := maxf(clearance - radius + medal_icons[near].size.x * 0.5, (rest[near].x - axis) * direction)
		var step := minf(pitch, (edge - start) / maxi(1, count - 1))
		for i in count:
			points[near + i * direction].x = axis + direction * (start + i * step)

	func select(icon: TextureRect) -> void:
		var index := medal_icons.find(icon) if icon != null else -1
		if index == selected: return
		selected = index
		_arrange(true)

	func _arrange(animate: bool) -> void:
		if motion != null: motion.kill()
		var points := rest.duplicate()
		if selected >= 0: _open_space(points)
		if animate:
			motion = create_tween().set_parallel()
			motion.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		for i in medal_icons.size():
			var icon := medal_icons[i]
			var target := (points[i] - icon.pivot_offset).snapped(SUBPIXEL)
			var zoom := Vector2.ONE * (ZOOM if i == selected else 1.0)
			if not animate:
				icon.position = target
				icon.scale = zoom
				icon.z_index = int(i == selected)
				continue
			# Let the overlapping rims slide over each other in their original
			# order. Switching layers after the pile closes causes a visible pop.
			icon.z_index = 0
			if icon.position != target:
				motion.tween_method(_place_icon.bind(icon), icon.position, target, 0.22 if selected >= 0 else 0.18)
			if not icon.scale.is_equal_approx(zoom):
				var pulse := motion.tween_property(icon, "scale", zoom, 0.23 if i == selected else 0.14)
				if i == selected: pulse.set_trans(Tween.TRANS_BACK)
		if animate: motion.chain().tween_callback(_restack)

	func _place_icon(at: Vector2, icon: TextureRect) -> void:
		icon.position = at.snapped(SUBPIXEL)

	func _restack() -> void:
		for i in medal_icons.size(): medal_icons[i].z_index = int(i == selected)

	func icon_at(point: Vector2) -> TextureRect:
		# Each center stays tappable in a dense pile. In the shared rim of
		# two medals, prefer the face drawn on top, never the back one's wing.
		var nearest: TextureRect
		var front: TextureRect
		var best := INF
		for icon in medal_icons:
			var box := icon.get_global_rect()
			if not box.grow(14.0).has_point(point): continue
			var distance := point.distance_squared_to(box.get_center())
			if distance < best:
				best = distance
				nearest = icon
			var face := BODY * 0.45 * icon.scale.x
			if distance <= face * face and (front == null or icon.z_index >= front.z_index):
				front = icon
		return nearest if best <= 21.0 * 21.0 or front == null else front


var host
var home_page_built := false
var home_scroll: MobileScrollContainer
var home_achievement_refresh_token := 0
var home_achievements_build_token := 0
var offline_summary_overlay: Control
var offline_summary_panel_frame: Control
var offline_summary_panel: PanelContainer
var offline_summary_stack: VBoxContainer
var offline_summary_close_button: Button
var offline_summary_close_pending := false
var offline_summary_fit_pending := false
var achievements_overlay: Control
var achievements_panel_frame: Control
var achievements_panel: PanelContainer
var achievements_scroll: ScrollContainer
var achievements_list_stack: VBoxContainer
var achievements_tab_buttons := {}
var achievements_hide_completed: Button
var achievements_modal_tab := "achievements"
var achievements_rebuild_signature := ""
var achievements_rebuild_token := 0
var achievements_layout_token := -1
var achievement_total_label: Label
var achievement_elite_label: Label
var achievement_total_bar: CleanProgressBar
var achievement_buff_label: Label
var achievement_total_level_label: Label
var achievement_best_card: MarginContainer
var achievement_best_art: ActionArtUi.ActionArtTextureRect
var achievement_best_name_label: Label
var achievement_best_medal: TextureRect
var achievement_skill_count_labels := {}
var achievement_skill_bars := {}
var achievement_skill_level_labels := {}
var achievement_skill_xp_labels := {}
var achievement_skill_tier_name_labels := {}
var achievement_skill_tier_count_labels := {}
var achievement_skill_tier_bars := {}
var achievement_medal_slot_strips := {}
var achievement_medal_slot_icons := {}
var focused_strip: AchievementMedalSlotStrip
var medal_popover: PanelContainer
var medal_reveal: Tween
var held_medal: TextureRect
var medal_pointer := -1
var medal_press_start: Vector2

func _init(host_ref) -> void:
	host = host_ref


func reset_home_scroll_ref() -> void:
	home_scroll = null


func invalidate_home_page() -> void:
	home_page_built = false


func offline_summary_visible() -> bool:
	return offline_summary_overlay != null and offline_summary_overlay.visible


func hide_offline_summary_immediate() -> void:
	if offline_summary_overlay != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(offline_summary_overlay, false)
	offline_summary_close_pending = false


func is_overlay_visible() -> bool:
	return achievements_overlay != null and achievements_overlay.visible


func hide_overlay_without_sfx() -> void:
	if achievements_overlay != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(achievements_overlay, false)


func global_buff_anchor() -> Label:
	return achievement_buff_label


func ensure_home_page(home_page: Control) -> void:
	if home_page_built or home_page == null: return
	home_page_built = true
	build_home_page(home_page)
	call_deferred("_prewarm_achievements_overlay")


func build_home_page(home_page: Control) -> void:
	home_page_built = true
	_cancel_medal_interaction()
	invalidate_home_achievement_build()
	achievement_skill_count_labels.clear()
	achievement_skill_bars.clear()
	achievement_skill_level_labels.clear()
	achievement_skill_xp_labels.clear()
	achievement_skill_tier_name_labels.clear()
	achievement_skill_tier_count_labels.clear()
	achievement_skill_tier_bars.clear()
	achievement_medal_slot_strips.clear()
	achievement_medal_slot_icons.clear()
	achievement_total_label = null
	achievement_elite_label = null
	achievement_total_bar = null
	achievement_buff_label = null
	achievement_total_level_label = null
	achievement_best_card = null
	achievement_best_art = null
	achievement_best_name_label = null
	achievement_best_medal = null
	host.hero_message = null
	var scroll := MobileScrollContainer.new()
	home_scroll = scroll
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	home_page.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(margin)
	var layout := GridContainer.new()
	layout.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_theme_constant_override("h_separation", HOME_COLUMN_GAP)
	layout.add_theme_constant_override("v_separation", 32)
	margin.add_child(layout)
	_build_achievements(layout)
	scroll.get_v_scroll_bar().value_changed.connect(_home_scroll_changed)
	scroll.visibility_changed.connect(_cancel_medal_interaction)
	scroll.resized.connect(_cancel_medal_interaction)
	scroll.resized.connect(_fit_home_columns.bind(scroll, layout, margin))
	_fit_home_columns(scroll, layout, margin)


func _fit_home_columns(scroll: Control, layout: GridContainer, margin: MarginContainer) -> void:
	var wide_width: int = 2 * (HOME_COLUMN_WIDTH + host.PAGE_PAD) + HOME_COLUMN_GAP
	var wide := scroll.size.x >= wide_width
	layout.columns = 2 if wide else 1
	UiLayout.padding(margin, host.PAGE_PAD, 52, host.PAGE_PAD, 52 if wide else NavigationShell.BOTTOM_NAV_SAFE_PAD + 146)
	layout.custom_minimum_size.y = maxf(0.0, scroll.size.y - 104.0) if wide else 0.0
	layout.queue_sort()


func _position_home_overview(overview: Control) -> void:
	var layout := overview.get_parent() as GridContainer
	if layout.columns == 1: return
	# On a wide screen the entire overview fits beside the scrolling medals.
	var inset := maxf(0.0, (home_scroll.size.y - overview.size.y) * 0.5 - 52.0)
	overview.position.y = roundf(inset + home_scroll.scroll_vertical)


func scroll_home_to_top() -> void:
	if not is_instance_valid(home_scroll): return
	home_scroll.drag_scroll_position = 0.0
	home_scroll.scroll_vertical = 0


func invalidate_home_achievement_build() -> void:
	home_achievements_build_token += 1


func _ensure_offline_summary_overlay() -> void:
	if host._app_lifecycle_runtime().lazy_overlay_built("offline_summary"): return
	host._app_lifecycle_runtime().mark_lazy_overlay_built("offline_summary")
	_build_offline_summary_overlay()

func _build_offline_summary_overlay() -> void:
	offline_summary_overlay = ColorRect.new()
	(offline_summary_overlay as ColorRect).color = Color(0, 0, 0, 0.46)
	offline_summary_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	offline_summary_overlay.z_index = host.MODAL_OVERLAY_Z
	offline_summary_overlay.z_as_relative = false
	offline_summary_overlay.visible = false
	offline_summary_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	offline_summary_overlay.add_to_group("modal_overlay")
	offline_summary_overlay.gui_input.connect(_on_offline_summary_overlay_gui_input)
	host.add_child(offline_summary_overlay)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	offline_summary_overlay.add_child(center)
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(OFFLINE_SUMMARY_MODAL_WIDTH, 0)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(frame)
	offline_summary_panel_frame = frame
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(OFFLINE_SUMMARY_MODAL_WIDTH, 0)
	panel.add_theme_stylebox_override("panel", host._surface_style(host.COLOR_PANEL, host.CARD_RADIUS, 18, true))
	frame.add_child(panel)
	offline_summary_panel = panel
	panel.minimum_size_changed.connect(_queue_offline_summary_fit)
	if not host.resized.is_connected(_queue_offline_summary_fit):
		host.resized.connect(_queue_offline_summary_fit)
	offline_summary_close_button = host._menu_button("X")
	offline_summary_close_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	UiLayout.offsets(offline_summary_close_button, -116, 12, -12, 91)
	offline_summary_close_button.focus_mode = Control.FOCUS_NONE
	offline_summary_close_button.z_index = 20
	offline_summary_close_button.pressed.connect(_close_offline_summary_overlay)
	frame.add_child(offline_summary_close_button)
	var outer := MarginContainer.new()
	UiLayout.padding(outer, 18, 18, 18, 18)
	panel.add_child(outer)
	offline_summary_stack = VBoxContainer.new()
	offline_summary_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	offline_summary_stack.add_theme_constant_override("separation", 8)
	outer.add_child(offline_summary_stack)

func _on_offline_summary_overlay_gui_input(event: InputEvent) -> void:
	var panel = offline_summary_panel if offline_summary_panel != null and is_instance_valid(offline_summary_panel) else offline_summary_panel_frame
	if InputRoutingShell.event_is_outside_panel_press(event, panel):
		_close_offline_summary_overlay()

func _close_offline_summary_overlay() -> void:
	host._input_routing_shell()._block_background_input_briefly()
	host.get_viewport().set_input_as_handled()
	if offline_summary_overlay != null and not offline_summary_overlay.visible:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(offline_summary_overlay, false)
		offline_summary_close_pending = false
		return
	if offline_summary_close_pending: return
	offline_summary_close_pending = true
	call_deferred("_finish_close_offline_summary_overlay")

func _finish_close_offline_summary_overlay() -> void:
	offline_summary_close_pending = false
	if offline_summary_overlay != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(offline_summary_overlay, false)
	host.button_press_runtime.play_default_button_sfx()
	host._achievement_toast_surface().play_pending_offline_summary_toasts()

func _queue_offline_summary_fit() -> void:
	if offline_summary_fit_pending: return
	offline_summary_fit_pending = true
	call_deferred("_fit_offline_summary_modal")

func _fit_offline_summary_modal() -> void:
	offline_summary_fit_pending = false
	if not is_instance_valid(offline_summary_panel): return
	# Wrapped labels can change their minimum height after their first layout.
	# Fit the measured panel, never a guessed height that its children can exceed.
	offline_summary_panel.reset_size()
	var modal_size := offline_summary_panel.size
	var fitted_scale = host._fit_scale_to_canvas(modal_size, OFFLINE_SUMMARY_MODAL_VIEWPORT_MARGIN)
	var fitted_frame_size = modal_size * fitted_scale
	if offline_summary_panel_frame != null:
		offline_summary_panel_frame.custom_minimum_size = fitted_frame_size
		offline_summary_panel_frame.size = fitted_frame_size
		offline_summary_panel_frame.reset_size()
		offline_summary_panel_frame.update_minimum_size()
	offline_summary_panel.position = Vector2.ZERO
	offline_summary_panel.scale = Vector2(fitted_scale, fitted_scale)

func _maybe_show_offline_summary(offline_seconds: float, active_result: Dictionary) -> void:
	# Brief real interruptions still earn progress without opening a modal.
	if offline_seconds < 60.0:
		host._achievement_toast_surface().show_offline_summary_toasts(_offline_summary_achievements(active_result))
		return
	_ensure_offline_summary_overlay()
	if offline_summary_overlay == null or not bool(active_result.get("handled", false)): return
	var achievements := _offline_summary_achievements(active_result)
	var has_progress := int(active_result.get("completions", 0)) > 0
	var arena: Dictionary = active_result.get("arena", {})
	has_progress = has_progress or int(arena.get("kills", 0)) > 0 or int(arena.get("drops", 0)) > 0
	has_progress = has_progress or int(active_result.get("xp", 0)) > 0
	has_progress = has_progress or int(active_result.get("new_skill_level", 1)) > int(active_result.get("old_skill_level", 1))
	has_progress = has_progress or int(active_result.get("new_mastery_level", 0)) > int(active_result.get("old_mastery_level", 0))
	has_progress = has_progress or not (active_result.get("unlocked_actions", []) as Array).is_empty()
	if not has_progress:
		host._achievement_toast_surface().show_offline_summary_toasts(achievements)
		return
	host._achievement_toast_surface().pending_offline_summary_achievements = achievements
	_rebuild_offline_summary_overlay(offline_seconds, active_result)
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(offline_summary_overlay, true)

func _rebuild_offline_summary_overlay(offline_seconds: float, active_result: Dictionary) -> void:
	if offline_summary_stack == null: return
	host._clear(offline_summary_stack)
	var highlights := _offline_summary_highlights(active_result)
	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 12)
	offline_summary_stack.add_child(header)
	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 1)
	header.add_child(title_stack)
	var title = host._label("Welcome Back", 62, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	title_stack.add_child(title)
	var subtitle = host._label("Away for %s" % GameFormatting.duration(offline_seconds).trim_suffix(" 0m"), 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	title_stack.add_child(subtitle)
	var close_space := Control.new()
	close_space.custom_minimum_size = Vector2(92, 0)
	header.add_child(close_space)

	offline_summary_stack.add_child(_offline_summary_activity_card(active_result))

	var stat_row := HBoxContainer.new()
	stat_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_row.add_theme_constant_override("separation", 14)
	offline_summary_stack.add_child(stat_row)
	stat_row.add_child(_offline_summary_stat_card("XP Earned", "+%s" % GameFormatting.compact_number(float(active_result.get("xp", 0))), Color("#35d86d"), host.PROGRESS_STAR_ICON_TEXTURE))
	stat_row.add_child(_offline_summary_stat_card("Offline Rate", "%s%% speed" % int(round(ActionRuntime.OFFLINE_XP_MULT * 100.0)), Color("#f4bf35"), host.TOTAL_LEVEL_BARGRAPH_TEXTURE))
	if not highlights.is_empty():
		for highlight in highlights:
			offline_summary_stack.add_child(_offline_summary_highlight_row(highlight as Dictionary))

	var done = host._menu_button("Continue")
	done.custom_minimum_size = Vector2(0, 80)
	done.focus_mode = Control.FOCUS_NONE
	done.pressed.connect(_close_offline_summary_overlay)
	offline_summary_stack.add_child(done)
	_queue_offline_summary_fit()


func _offline_summary_highlights(active_result: Dictionary) -> Array:
	var highlights: Array = []
	var skill_id := str(active_result.get("skill_id", ""))
	var accent := ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var old_skill_level := int(active_result.get("old_skill_level", 1))
	var new_skill_level := int(active_result.get("new_skill_level", old_skill_level))
	if new_skill_level > old_skill_level:
		highlights.append({
			"icon": SkillIconBadge.icon_path(skill_id),
			"title": "%s Level" % str(active_result.get("skill_name", "Skill")),
			"value": "Lv %s -> %s" % [old_skill_level, new_skill_level],
			"accent": accent,
		})
	var old_global_level := int(active_result.get("old_global_level", 1))
	var new_global_level := int(active_result.get("new_global_level", old_global_level))
	if new_global_level > old_global_level:
		highlights.append({
			"icon": host.TOTAL_LEVEL_BARGRAPH_TEXTURE,
			"title": "Total Level",
			"value": "Lv %s -> %s" % [old_global_level, new_global_level],
			"accent": Color("#f4bf35"),
		})
	var old_mastery_level := int(active_result.get("old_mastery_level", 0))
	var new_mastery_level := int(active_result.get("new_mastery_level", old_mastery_level))
	if new_mastery_level > old_mastery_level:
		highlights.append({
			"icon": str(active_result.get("action_art", "")),
			"title": "Activity Mastery",
			"value": "+%s medals" % (new_mastery_level - old_mastery_level),
			"accent": accent,
		})
	var unlocked_actions := active_result.get("unlocked_actions", []) as Array
	if not unlocked_actions.is_empty():
		var first_unlock := unlocked_actions[0] as Dictionary
		highlights.append({
			"icon": str(first_unlock.get("art", "")),
			"title": "Activities Unlocked",
			"value": "%s new" % unlocked_actions.size(),
			"accent": accent,
		})
	if highlights.size() > OFFLINE_SUMMARY_MAX_HIGHLIGHTS:
		highlights.resize(OFFLINE_SUMMARY_MAX_HIGHLIGHTS)
	return highlights


func _offline_summary_highlight_row(highlight: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, OFFLINE_SUMMARY_HIGHLIGHT_ROW_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _offline_summary_info_style())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	row.add_child(host.visual_texture_cache._image(str(highlight.get("icon", "")), Vector2(50, 50)))
	var title_label: Label = host._label(str(highlight.get("title", "")), 48, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT) as Label
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(title_label)
	var value_label: Label = host._label(str(highlight.get("value", "")), 48, highlight.get("accent", host.COLOR_BLUE) as Color, HORIZONTAL_ALIGNMENT_RIGHT) as Label
	value_label.custom_minimum_size.x = 220
	value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(value_label)
	return card

func _offline_summary_activity_card(active_result: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 220)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _offline_summary_info_style())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 19)
	card.add_child(row)
	var art_frame := PanelContainer.new()
	art_frame.custom_minimum_size = Vector2(139, 139)
	art_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art_frame.add_theme_stylebox_override("panel", host.ActivityCardStyles.featured_art(Callable(host, "_surface_style"), host.COLOR_LINE))
	row.add_child(art_frame)
	art_frame.add_child(host.visual_texture_cache._image(str(active_result.get("action_art", "")), Vector2(120, 120)))
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 5)
	row.add_child(copy)
	var arena: Dictionary = active_result.get("arena", {})
	if arena.is_empty():
		copy.add_child(host._label(str(active_result.get("skill_name", "Skill")), 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	var action_name_label = host._label(str(active_result.get("action_name", "Activity")), 60, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	action_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(action_name_label)
	var result_text := "%s / %s runs successful" % [GameFormatting.compact_number(float(active_result.get("successes", 0))), GameFormatting.compact_number(float(active_result.get("completions", 0)))]
	var streets := int(active_result.get("streets", 0))
	if streets > 0:
		result_text = "%s %s stolen" % [GameFormatting.grouped_digits(streets), "street" if streets == 1 else "streets"]
	if not str(active_result.get("scene", "")).is_empty(): result_text += "\n" + str(active_result.scene)
	if not arena.is_empty():
		# Keep the drop count and its new-item count together even at the offline cap.
		result_text = "+%s KC\n%s %s" % [GameFormatting.grouped_digits(arena.kills), GameFormatting.grouped_digits(arena.drops), "drop" if arena.drops == 1 else "drops"]
		if arena.new > 0: result_text += " (%d new)" % arena.new
	var detail = host._label(result_text, 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(detail)
	return card

func _offline_summary_info_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = host._surface_style(Color("#fffdf8"), 14, 9, false)
	style.border_color = Color(0, 0, 0, 0)
	style.set_border_width_all(0)
	style.shadow_color = Color(0, 0, 0, 0)
	style.shadow_size = 0
	style.shadow_offset = Vector2.ZERO
	return style

func _offline_summary_stat_card(title: String, value: String, accent: Color, icon_path: String) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 210)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _offline_summary_stat_style(accent))
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 4)
	card.add_child(stack)
	stack.add_child(host.visual_texture_cache._image(icon_path, Vector2(50, 50)))
	var value_label = host._label(value, 60, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
	value_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(value_label)
	var title_label = host._label(title, 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(title_label)
	return card

func _offline_summary_stat_style(accent: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = host._surface_style(Color("#fffdf8"), 16, 11, false)
	style.border_color = Color(accent.r, accent.g, accent.b, 0.34)
	style.set_border_width_all(4)
	style.shadow_color = Color(0, 0, 0, 0)
	style.shadow_size = 0
	style.shadow_offset = Vector2.ZERO
	return style

func _offline_summary_achievements(active_result: Dictionary) -> Array:
	var achievements := active_result.get("achievements", []) as Array
	var compact := []
	var index_by_chain := {}
	for raw_achievement in achievements:
		var achievement := raw_achievement as Dictionary
		var id := str(achievement.get("id", ""))
		var chain_key := str(achievement.get("chain_key", id))
		if chain_key.is_empty():
			chain_key = id
		if chain_key.is_empty(): continue
		if index_by_chain.has(chain_key):
			compact[int(index_by_chain[chain_key])] = achievement
		else:
			index_by_chain[chain_key] = compact.size()
			compact.append(achievement)
	return compact

func _home_link_button(title: String, path: String, callback: Callable) -> Button:
	var button := RaisedIconButton.new()
	button.setup(host, title, host.COLOR_BLUE, callback)
	button.font_size = 50
	button.custom_minimum_size = Vector2(0, 128)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.picture = host.visual_texture_cache._texture(path)
	return button


func _outlined_home_label(title: String, pixels: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label: Label = host._label(title, pixels, color, align)
	label.add_theme_color_override("font_outline_color", host.COLOR_INK)
	label.add_theme_constant_override("outline_size", 14 if pixels >= 60 else 12)
	return label


func _build_achievements(layout: GridContainer) -> void:
	var overview := VBoxContainer.new()
	overview.custom_minimum_size.x = HOME_COLUMN_WIDTH
	overview.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	overview.add_theme_constant_override("separation", 32)
	layout.add_child(overview)
	layout.sort_children.connect(_position_home_overview.bind(overview))
	home_scroll.get_v_scroll_bar().value_changed.connect(_position_home_overview.bind(overview).unbind(1))
	var logo: TextureRect = host.visual_texture_cache._image(IDLE_ELITE_LOGO_TEXTURE, Vector2(818, 202))
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	overview.add_child(logo)

	var links := HBoxContainer.new()
	links.add_theme_constant_override("separation", 20)
	overview.add_child(links)
	links.add_child(_home_link_button("Achievements", host.PROGRESS_STAR_ICON_TEXTURE, _open_achievements_overlay))
	links.add_child(_home_link_button("Leaderboard", LeaderboardPresentation.ICON, host.leaderboard_presentation._show_leaderboard))

	achievement_best_card = MarginContainer.new()
	achievement_best_card.visible = false
	overview.add_child(achievement_best_card)
	var best := VBoxContainer.new()
	best.add_theme_constant_override("separation", 6)
	achievement_best_card.add_child(best)
	best.add_child(_outlined_home_label("Most impressive activity", 60, Color("#ffdb4c")))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	best.add_child(row)
	achievement_best_art = _home_activity_art(252)
	row.add_child(achievement_best_art)
	achievement_best_name_label = host._label("", 60, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
	achievement_best_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	achievement_best_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(achievement_best_name_label)
	achievement_best_medal = host.visual_texture_cache._image_from_texture(null, Vector2(146, 146))
	achievement_best_medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(achievement_best_medal)

	var total := HBoxContainer.new()
	total.alignment = BoxContainer.ALIGNMENT_CENTER
	total.add_theme_constant_override("separation", 20)
	overview.add_child(total)
	total.add_child(host.visual_texture_cache._image(host.TOTAL_LEVEL_BARGRAPH_TEXTURE, Vector2(98, 98)))
	achievement_total_level_label = host._label("", 68, host.COLOR_INK, HORIZONTAL_ALIGNMENT_CENTER)
	total.add_child(achievement_total_level_label)

	var skills := VBoxContainer.new()
	skills.custom_minimum_size.x = HOME_COLUMN_WIDTH
	skills.add_theme_constant_override("separation", 30)
	skills.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_child(skills)
	home_achievements_build_token += 1
	call_deferred("_build_home_achievement_skill_sections", skills, home_achievements_build_token)


func _build_home_achievement_skill_sections(stack: VBoxContainer, token: int) -> void:
	await host.get_tree().process_frame
	if token != home_achievements_build_token or stack == null or not is_instance_valid(stack):
		return
	for def in host.skill_defs:
		if token != home_achievements_build_token or stack == null or not is_instance_valid(stack):
			return
		var skill_id = str(def["id"])
		stack.add_child(_achievement_skill_section(skill_id))
		await host.get_tree().process_frame

	_queue_home_achievement_refresh()

func _achievement_skill_section(skill_id: String) -> Control:
	var skill_stack := VBoxContainer.new()
	skill_stack.add_theme_constant_override("separation", 14)
	var header := PanelContainer.new()
	var accent := ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var style := UiLayout.panel_style(accent, host.COLOR_INK, 8, 28)
	UiLayout.content_margins(style, 24, 15, 32, 17)
	header.add_theme_stylebox_override("panel", style)
	skill_stack.add_child(header)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	header.add_child(row)
	var icon := SkillIconBadge.symbol_control(host, skill_id)
	icon.custom_minimum_size = Vector2(126, 126)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var stats := VBoxContainer.new()
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_theme_constant_override("separation", 0)
	row.add_child(stats)
	stats.add_child(_outlined_home_label(SkillState.skill_name(host.skill_defs, skill_id), 60, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	var xp_label := _outlined_home_label("", 52, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	stats.add_child(xp_label)
	achievement_skill_xp_labels[skill_id] = xp_label
	var level_label := _outlined_home_label("", 64, Color("#ffdf52"))
	row.add_child(level_label)
	achievement_skill_level_labels[skill_id] = level_label
	_update_home_skill_labels(skill_id)

	var strip := AchievementMedalSlotStrip.new()
	strip.mouse_filter = Control.MOUSE_FILTER_PASS
	skill_stack.add_child(strip)
	achievement_medal_slot_strips[skill_id] = strip
	achievement_medal_slot_icons[skill_id] = [strip.medal_icons]
	_update_achievement_medal_slots(skill_id, AchievementState.mastery_actions_for_skill(host, skill_id))
	return skill_stack


func _update_home_skill_labels(skill_id: String) -> void:
	if not achievement_skill_level_labels.has(skill_id): return
	var level_label := achievement_skill_level_labels[skill_id] as Label
	var xp_label := achievement_skill_xp_labels[skill_id] as Label
	level_label.text = "Lv %s" % SkillState.host_skill_level(host, skill_id)
	xp_label.text = "%s lifetime XP" % GameFormatting.compact_number(float(host.skills.get(skill_id, {}).get("xp", 0)))


func _update_achievements_ui(delta: float, instant: bool) -> void:
	if achievement_elite_label == null and achievement_total_bar == null and achievement_total_level_label == null:
		return
	var totals: Dictionary = AchievementState.elite_completion_counts(host)
	var total_earned := int(totals["earned"])
	var total_possible := int(totals["possible"])
	for def in host.skill_defs:
		var skill_id := str(def["id"])
		_update_home_skill_labels(skill_id)
		_update_achievement_medal_slots(skill_id, AchievementState.mastery_actions_for_skill(host, skill_id))
	if achievement_elite_label != null:
		var elite_pct := 0.0 if total_possible <= 0 else float(total_earned) / float(total_possible) * 100.0
		achievement_elite_label.text = "%s%% Elite" % int(round(elite_pct))
	if achievement_total_level_label != null:
		achievement_total_level_label.text = "Total Lv %s" % SkillState.global_level(host.skills)
	if achievement_buff_label != null:
		achievement_buff_label.text = AchievementState.global_medal_buff_lines(host)
	if achievement_total_bar != null:
		var total_pct := 0.0 if total_possible <= 0 else float(total_earned) / float(total_possible) * 100.0
		ThemeStyles.set_progress_bar_value(achievement_total_bar, total_pct, delta, instant)
	_update_most_impressive_activity()

func _home_activity_art(pixels: int) -> ActionArtUi.ActionArtTextureRect:
	var art := ActionArtUi.ActionArtTextureRect.new()
	art.custom_minimum_size = Vector2(pixels, pixels)
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return art


func _set_home_activity_art(art: ActionArtUi.ActionArtTextureRect, skill_id: String, action_id: String, path: String) -> void:
	# Location paintings fill a stage. The catch is the matching free-standing icon.
	if action_id == "fight-rat-king":
		path = "res://assets/content/combo/fishing/actions/rat-king-portrait.png"
	elif skill_id == "fishing" and path.contains("/fishing/locations/"):
		path = FishingState.catch_texture_path(host._action_data(skill_id, action_id))
	if art.get_meta("home_art_path", "") == path and art.texture != null: return
	art.set_meta("home_art_path", path)
	art.texture = host.visual_texture_cache._texture_or_visual_fallback(path)
	art.radius = 0.0
	if HOME_ART_ZOOM.has(action_id):
		art.set_art_framing({"zoom": HOME_ART_ZOOM[action_id]})
	else:
		art.set_mask_material_enabled(false)


func _update_most_impressive_activity() -> void:
	if achievement_best_name_label == null: return
	var best: Dictionary = AchievementState.most_impressive_activity(host)
	achievement_best_card.visible = not best.is_empty()
	if best.is_empty():
		achievement_best_name_label.text = ""
		return
	var level := int(best.level)
	achievement_best_name_label.text = str(best.name)
	_set_home_activity_art(achievement_best_art, str(best.skill_id), str(best.action_id), str(best.art))
	achievement_best_medal.texture = AchievementPresentation.mastery_medal_visual_texture(level, host.MASTERY_MAX_LEVEL, Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture"))
	achievement_best_medal.set_meta("achievement_skill_id", str(best.skill_id))
	achievement_best_medal.set_meta("achievement_action_id", str(best.action_id))
	achievement_best_medal.set_meta("achievement_action_name", str(best.name))
	achievement_best_medal.set_meta("achievement_action_art", str(best.art))
	achievement_best_medal.set_meta("achievement_medal_level", level)


func _queue_home_achievement_refresh() -> void:
	home_achievement_refresh_token += 1
	call_deferred("_refresh_home_achievements_incremental", home_achievement_refresh_token)

func _refresh_home_achievements_incremental(token: int) -> void:
	if token != home_achievement_refresh_token or host.current_screen != "home" or host._input_routing_shell()._any_modal_overlay_visible():
		return
	var totals: Dictionary = AchievementState.elite_completion_counts(host)
	var total_earned := int(totals["earned"])
	var total_possible := int(totals["possible"])
	if achievement_elite_label != null:
		var elite_pct := 0.0 if total_possible <= 0 else float(total_earned) / float(total_possible) * 100.0
		achievement_elite_label.text = "%s%% Elite" % int(round(elite_pct))
	if achievement_total_level_label != null:
		achievement_total_level_label.text = "Total Lv %s" % SkillState.global_level(host.skills)
	if achievement_buff_label != null:
		achievement_buff_label.text = AchievementState.global_medal_buff_lines(host)
	if achievement_total_bar != null:
		var total_pct := 0.0 if total_possible <= 0 else float(total_earned) / float(total_possible) * 100.0
		ThemeStyles.set_progress_bar_value(achievement_total_bar, total_pct, 0.0, true)
	_update_most_impressive_activity()
	await host.get_tree().process_frame
	for def in host.skill_defs:
		if token != home_achievement_refresh_token or host.current_screen != "home" or host._input_routing_shell()._any_modal_overlay_visible():
			return
		var skill_id := str(def["id"])
		_update_home_skill_labels(skill_id)
		_update_achievement_medal_slots(skill_id, AchievementState.mastery_actions_for_skill(host, skill_id))
		await host.get_tree().process_frame

func _update_achievement_medal_slots(skill_id: String, actions: Array) -> void:
	var strip := achievement_medal_slot_strips.get(skill_id) as AchievementMedalSlotStrip
	if not is_instance_valid(strip): return
	var entries := _earned_achievement_medal_entries(skill_id, actions)
	var icons := strip.medal_icons
	var changed := icons.size() != entries.size()
	while icons.size() > entries.size():
		var extra: TextureRect = icons.pop_back()
		extra.hide()
		extra.queue_free()
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		if i >= icons.size():
			var added: TextureRect = host.visual_texture_cache._image_from_texture(null, Vector2.ZERO)
			added.mouse_filter = Control.MOUSE_FILTER_IGNORE
			added.set_meta("achievement_skill_id", skill_id)
			icons.append(added)
			strip.add_child(added)
		var icon := icons[i]
		if icon.get_meta("achievement_action_id", "") == entry.action_id and icon.get_meta("achievement_medal_level", 0) == entry.level:
			continue
		changed = true
		icon.set_meta("achievement_action_id", entry.action_id)
		icon.set_meta("achievement_action_name", str(entry.action.get("name", "")))
		icon.set_meta("achievement_action_art", str(entry.action.get("art", "")))
		icon.set_meta("achievement_medal_level", entry.level)
		icon.texture = AchievementPresentation.mastery_medal_visual_texture(entry.level, host.MASTERY_MAX_LEVEL, Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture"))
	if changed:
		if is_instance_valid(held_medal) and held_medal.get_parent() == strip:
			held_medal = null
		if strip == focused_strip:
			# The list may have gained or lost an icon. Rebuild its positions
			# before any animation can use the new indices.
			_hide_achievement_medal_popovers(strip)
			strip.selected = -1
		strip._layout_icons()
	elif icons.is_empty():
		strip.hide()


func _earned_achievement_medal_entries(skill_id: String, actions: Array) -> Array:
	var medal_entries := []
	for action in actions:
		var action_def := action as Dictionary
		var action_id := str(action_def.get("id", ""))
		var mastery_level: int = MasteryState.level(host.mastery, host._action_key(skill_id, action_id))
		if mastery_level <= 0: continue
		medal_entries.append({
			"action": action_def,
			"action_id": action_id,
			"level": mastery_level
		})
	return medal_entries

func _visible_home_rect() -> Rect2:
	var visible := home_scroll.get_global_rect()
	var chat := host._profile_chat_overlay_surface().chat_strip as Control
	if is_instance_valid(chat) and chat.is_visible_in_tree():
		visible.end.y = minf(visible.end.y, chat.global_position.y)
	return visible


func _home_scroll_changed(_amount: float) -> void:
	# A short reveal may be moving the tapped medal out from under chat.
	# Dragging, the wheel and navigation all interrupt that scroll.
	if medal_reveal != null and home_scroll.scroll_tween == medal_reveal: return
	_cancel_medal_interaction()


func _reveal_medal(anchor: Rect2, panel_height: float, bounds: Rect2) -> int:
	if focused_strip == null: return 0
	var top := anchor.position.y - panel_height - 14.0
	var offset := floori(minf(0.0, top - bounds.position.y))
	if offset == 0:
		var icon := focused_strip.medal_icons[focused_strip.selected]
		var bottom := anchor.position.y + focused_strip.selected_center.y + icon.size.y * AchievementMedalSlotStrip.ZOOM * 0.5
		offset = ceili(maxf(0.0, bottom - bounds.end.y))
	var current := home_scroll.scroll_vertical
	var target := clampi(current + offset, 0, home_scroll.get_max_scroll_vertical())
	if target != current:
		home_scroll.scroll_to_vertical(target, 0.18)
		medal_reveal = home_scroll.scroll_tween
	return target - current


func _medal_at(point: Vector2) -> TextureRect:
	if not _visible_home_rect().has_point(point): return null
	if is_instance_valid(medal_popover) and medal_popover.get_global_rect().has_point(point): return null
	if is_instance_valid(achievement_best_medal) and achievement_best_medal.is_visible_in_tree() and achievement_best_medal.get_global_rect().grow(18.0).has_point(point):
		return achievement_best_medal
	for strip: AchievementMedalSlotStrip in achievement_medal_slot_strips.values():
		if not is_instance_valid(strip) or not strip.is_visible_in_tree(): continue
		if strip.get_global_rect().grow(14.0).has_point(point):
			var icon := strip.icon_at(point)
			if icon != null: return icon
	return null


func _route_achievement_medal_press(event: InputEvent) -> bool:
	if host.current_screen != "home" or not is_instance_valid(home_scroll): return false
	if not (event is InputEventScreenTouch or event is InputEventMouseButton): return false
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT: return false
	if host._input_routing_shell()._any_modal_overlay_visible(): return false
	var pointer: int = event.index if event is InputEventScreenTouch else -1
	var point: Vector2 = event.position if event is InputEventScreenTouch else event.global_position
	if event.pressed:
		# One desktop click can emit a simulated touch followed by a mouse
		# press. Consume the duplicate before it can dismiss a live selection.
		if is_instance_valid(held_medal) and medal_pointer >= 0 and pointer != medal_pointer and home_scroll.drag_touch_index == medal_pointer:
			return true
		held_medal = _medal_at(point)
		medal_pointer = pointer
		medal_press_start = point
		return held_medal != null
	# Select on release. Native scrolling cancels the pending tap.
	if not is_instance_valid(held_medal) or pointer != medal_pointer: return false
	var icon := held_medal
	held_medal = null
	if event.is_canceled() or point.distance_to(medal_press_start) > MobileScrollContainer.DRAG_DEADZONE or home_scroll.child_click_suppressed:
		return false
	if not icon.is_visible_in_tree() or icon.is_queued_for_deletion(): return false
	if icon == achievement_best_medal:
		if is_instance_valid(medal_popover) and focused_strip == null:
			_hide_achievement_medal_popovers()
		else:
			_show_achievement_medal_popover(achievement_best_card, icon, str(icon.get_meta("achievement_skill_id")))
	else:
		var strip := icon.get_parent() as AchievementMedalSlotStrip
		if strip == null: return false
		if strip.selected == strip.medal_icons.find(icon):
			_hide_achievement_medal_popovers()
		else:
			_show_achievement_medal_popover(strip, icon, str(icon.get_meta("achievement_skill_id")))
	return true


func _show_achievement_medal_popover(strip: Control, icon: TextureRect, skill_id: String) -> void:
	var switching := strip == focused_strip and is_instance_valid(medal_popover) and medal_popover.visible
	_hide_achievement_medal_popovers(strip)
	focused_strip = strip as AchievementMedalSlotStrip
	if focused_strip != null: focused_strip.select(icon)
	var popover := _achievement_medal_popover(
		str(icon.get_meta("achievement_action_id", "")),
		str(icon.get_meta("achievement_action_name", "")),
		str(icon.get_meta("achievement_action_art", "")),
		int(icon.get_meta("achievement_medal_level", 0)),
		skill_id
	)
	medal_popover = popover
	var popover_parent := _achievement_medal_popover_parent(strip)
	popover_parent.add_child(popover)
	var popover_size := popover.get_combined_minimum_size()
	popover.set_anchors_preset(Control.PRESET_TOP_LEFT)
	popover.size = popover_size
	var anchor := icon.get_global_rect()
	if focused_strip != null:
		anchor = focused_strip.get_global_rect()
	elif icon == achievement_best_medal:
		var row := icon.get_parent() as Control
		anchor.position.y = row.global_position.y
		anchor.size.y = row.size.y
	var parent_rect := popover_parent.get_global_rect()
	var bounds := _visible_home_rect().intersection(parent_rect).grow(-24.0)
	var pan := _reveal_medal(anchor, popover_size.y, bounds)
	anchor.position.y -= pan
	# Align with the colored bar, even at the two ends of a row. On desktop
	# the other column must remain available while reading a medal.
	var origin := Vector2(strip.global_position.x, anchor.position.y - popover_size.y - 14.0)
	if origin.y < bounds.position.y:
		origin.y = anchor.end.y + 18.0
	popover.position = origin.clamp(bounds.position, (bounds.end - popover_size).max(bounds.position)) - parent_rect.position
	# Keep the details in place while switching. Otherwise the skill
	# summary flashes between consecutive medals.
	if switching and pan == 0: return
	popover.pivot_offset = Vector2(0.0, popover_size.y if origin.y < anchor.position.y else 0.0)
	popover.scale = Vector2(1.0, 0.98)
	popover.hide()
	var tween := popover.create_tween()
	popover.set_meta("achievement_medal_popover_tween", tween)
	if focused_strip != null: tween.tween_interval(0.16 if pan != 0 else 0.065)
	tween.tween_callback(popover.show)
	tween.tween_property(popover, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _achievement_medal_popover_parent(strip: Control) -> Control:
	var visible_home_page := host._app_lifecycle_runtime().valid_control_ref(host.home_page) as Control
	if host.current_screen == "home" and visible_home_page != null and visible_home_page.is_visible_in_tree():
		return visible_home_page
	var visible_skills_content := host._app_lifecycle_runtime().valid_control_ref(host.skills_content) as Control
	if visible_skills_content != null and visible_skills_content.is_visible_in_tree():
		return visible_skills_content
	if is_instance_valid(strip): return strip
	return host

func _achievement_medal_popover(action_id: String, action_name: String, art_path: String, medal_level: int, skill_id: String) -> PanelContainer:
	var popover := PanelContainer.new()
	popover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popover.z_index = 4095
	popover.add_to_group("achievement_medal_popovers")
	var accent := ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var style := UiLayout.panel_style(accent, host.COLOR_INK, 8, 28)
	UiLayout.content_margins(style, 24, 15, 32, 17)
	popover.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	popover.add_child(row)
	var art := _home_activity_art(136)
	_set_home_activity_art(art, skill_id, action_id, art_path)
	row.add_child(art)
	var labels := VBoxContainer.new()
	labels.custom_minimum_size.x = HOME_COLUMN_WIDTH - art.custom_minimum_size.x - 20.0 - 24.0 - 32.0
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.add_theme_constant_override("separation", 0)
	row.add_child(labels)
	var title := _outlined_home_label(action_name if not action_name.is_empty() else SkillState.skill_name(host.skill_defs, skill_id), 60, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	# Size text at its final width before the popover's first layout pass.
	title.custom_minimum_size.x = labels.custom_minimum_size.x
	title.size.x = title.custom_minimum_size.x
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	labels.add_child(title)
	var rank := HBoxContainer.new()
	rank.alignment = BoxContainer.ALIGNMENT_BEGIN
	rank.add_theme_constant_override("separation", 14)
	labels.add_child(rank)
	var texture := AchievementPresentation.mastery_medal_visual_texture(medal_level, host.MASTERY_MAX_LEVEL, Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture"))
	rank.add_child(host.visual_texture_cache._image_from_texture(texture, Vector2(62, 62)))
	var medal_name: String = MasteryState.medal_name(medal_level) if medal_level > 0 else "Medal"
	var medal_text := _outlined_home_label("%s medal" % medal_name, 52, Color("#ffdc56"))
	var max_text_width := labels.custom_minimum_size.x - 76.0
	if medal_text.get_combined_minimum_size().x > max_text_width:
		medal_text.custom_minimum_size.x = max_text_width
		medal_text.size.x = max_text_width
		medal_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rank.add_child(medal_text)
	return popover

func _route_achievement_medal_popover_dismiss(event: InputEvent) -> bool:
	if not is_instance_valid(medal_popover): return false
	if not host._input_routing_shell()._is_primary_press_event(event): return false
	_hide_achievement_medal_popovers()
	return true


func _cancel_medal_interaction() -> void:
	held_medal = null
	if is_instance_valid(medal_popover): _hide_achievement_medal_popovers()


func _hide_achievement_medal_popovers(keep_strip: Control = null) -> void:
	if is_instance_valid(focused_strip) and focused_strip != keep_strip:
		focused_strip.select(null)
	focused_strip = null
	if medal_reveal != null and is_instance_valid(home_scroll) and home_scroll.scroll_tween == medal_reveal:
		home_scroll.scroll_to_vertical(home_scroll.scroll_vertical, 0.0)
	medal_reveal = null
	if not is_instance_valid(medal_popover): return
	host._app_lifecycle_runtime()._kill_meta_tween(medal_popover, "achievement_medal_popover_tween")
	medal_popover.hide()
	medal_popover.queue_free()
	medal_popover = null

func _prewarm_achievements_overlay() -> void:
	if host.home_page == null or not is_instance_valid(host.home_page): return
	_ensure_achievements_overlay()
	call_deferred("_rebuild_achievements_overlay")

func _ensure_achievements_overlay() -> void:
	if host._app_lifecycle_runtime().lazy_overlay_built("achievements"): return
	host._app_lifecycle_runtime().mark_lazy_overlay_built("achievements")
	_build_achievements_overlay()

func _on_achievements_overlay_gui_input(event: InputEvent) -> void:
	var panel: Control = achievements_panel if achievements_panel != null and is_instance_valid(achievements_panel) else achievements_panel_frame
	if InputRoutingShell.event_is_outside_panel_press(event, panel):
		_hide_achievement_medal_popovers()
		_close_achievements_overlay()

func _open_achievements_overlay() -> void:
	achievements_modal_tab = "achievements"
	home_achievement_refresh_token += 1
	host.button_press_runtime.play_default_button_sfx()
	_ensure_achievements_overlay()
	if achievements_overlay == null: return
	host._reward_feedback_surface()._clear_skill_reward_floats()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(achievements_overlay, true)
	call_deferred("_rebuild_achievements_overlay")

func _close_achievements_overlay() -> void:
	if achievements_overlay != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(achievements_overlay, false)
	host.button_press_runtime.play_default_button_sfx()

func _build_achievements_overlay() -> void:
	achievements_overlay = ColorRect.new()
	achievements_overlay.color = Color(0, 0, 0, 0.42)
	achievements_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	achievements_overlay.z_index = host.MODAL_OVERLAY_Z
	achievements_overlay.z_as_relative = false
	achievements_overlay.visible = false
	achievements_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	achievements_overlay.add_to_group("modal_overlay")
	achievements_overlay.gui_input.connect(_on_achievements_overlay_gui_input)
	host.add_child(achievements_overlay)
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	achievements_overlay.add_child(center)
	var frame = Control.new()
	frame.custom_minimum_size = ACHIEVEMENTS_MODAL_SIZE
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(frame)
	achievements_panel_frame = frame
	var panel = PanelContainer.new()
	panel.custom_minimum_size = ACHIEVEMENTS_MODAL_SIZE
	panel.add_theme_stylebox_override("panel", _achievement_panel_style())
	frame.add_child(panel)
	achievements_panel = panel
	var outer = MarginContainer.new()
	UiLayout.padding(outer, 14, 14, 14, 14)
	panel.add_child(outer)
	var stack = VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 14)
	outer.add_child(stack)

	stack.add_child(_achievement_tabs())

	achievements_hide_completed = _completed_filter()
	stack.add_child(achievements_hide_completed)

	var scroll = MobileScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, ACHIEVEMENTS_MODAL_SCROLL_HEIGHT)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	stack.add_child(scroll)
	achievements_scroll = scroll
	achievements_list_stack = VBoxContainer.new()
	achievements_list_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	achievements_list_stack.add_theme_constant_override("separation", 14)
	scroll.add_child(achievements_list_stack)
	achievements_list_stack.minimum_size_changed.connect(_fit_visible_achievement_list, CONNECT_DEFERRED)

func _render_achievements_page() -> void:
	achievements_panel_frame = null
	achievements_panel = null
	achievements_scroll = null
	achievements_list_stack = null
	host.content_scroll = MobileScrollContainer.new()
	host.content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	host.content_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	host.content_scroll.set_pull_resistance_enabled(true)
	host._add_centered_skill_column(host.content_scroll)
	var stack = VBoxContainer.new()
	stack.custom_minimum_size.x = host._skill_content_width()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 18)
	host.content_scroll.add_child(stack)
	var top_spacer = Control.new()
	top_spacer.custom_minimum_size = Vector2(0, 46)
	stack.add_child(top_spacer)

	stack.add_child(_achievement_tabs())

	achievements_hide_completed = _completed_filter()
	stack.add_child(achievements_hide_completed)

	achievements_list_stack = VBoxContainer.new()
	achievements_list_stack.custom_minimum_size.x = host._skill_content_width()
	achievements_list_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	achievements_list_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	achievements_list_stack.add_theme_constant_override("separation", 14)
	stack.add_child(achievements_list_stack)
	var bottom_spacer = Control.new()
	bottom_spacer.custom_minimum_size = Vector2(0, 110)
	stack.add_child(bottom_spacer)
	call_deferred("_rebuild_achievements_overlay")

func _completed_filter() -> Button:
	var button := Button.new()
	button.text = "Show completed achievements"
	button.toggle_mode = true
	button.custom_minimum_size.y = 88
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var padding := StyleBoxEmpty.new()
	padding.content_margin_left = 78
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, padding)
	button.add_theme_font_size_override("font_size", 48)
	if host.app_bold_font != null:
		button.add_theme_font_override("font", host.app_bold_font)
	button.draw.connect(_draw_completed_filter.bind(button))
	host.button_press_runtime.attach_default_button_sfx(button)
	button.toggled.connect(_on_achievements_hide_completed_toggled)
	return button


func _draw_completed_filter(button: Button) -> void:
	var center := Vector2(30, button.size.y * 0.5)
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(12)
	box.set_border_width_all(5)
	box.border_color = Color("#171615")
	box.bg_color = Color("#43ce69") if button.button_pressed else Color.WHITE
	button.draw_style_box(box, Rect2(center - Vector2(29, 29), Vector2(58, 58)))
	if button.button_pressed:
		button.draw_polyline(PackedVector2Array([center + Vector2(-14, -1), center + Vector2(-4, 10), center + Vector2(15, -12)]), box.border_color, 8, true)


func _achievement_panel_style() -> StyleBoxFlat:
	var paper: Color = host.COLOR_DARK_PAPER if host.dark_mode_enabled else host.COLOR_PANEL
	var style: StyleBoxFlat = host._surface_style(paper, 36, 22, true)
	style.set_border_width_all(8)
	style.border_color = host.COLOR_INK
	return style


func _achievement_tabs() -> HBoxContainer:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 16)
	achievements_tab_buttons.clear()
	for key in ["achievements", "buffs"]:
		var title := "Achievements" if key == "achievements" else "Global Buffs"
		var button := RaisedIconButton.new()
		button.setup(host, title, host.COLOR_BLUE, _set_achievements_modal_tab.bind(key))
		button.custom_minimum_size = Vector2(0, 118)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(button)
		achievements_tab_buttons[key] = button
	return tabs


func _set_achievements_modal_tab(tab: String) -> void:
	achievements_modal_tab = tab
	_rebuild_achievements_overlay()
	host.button_press_runtime.play_default_button_sfx()

func _on_achievements_hide_completed_toggled(_pressed: bool) -> void:
	_rebuild_achievements_overlay()

func _achievements_current_signature() -> String:
	var show_completed = achievements_hide_completed != null and achievements_hide_completed.button_pressed
	return "%s:%s:%s:%s:%s:%s:%s" % [
		achievements_modal_tab + ("-dark" if host.dark_mode_enabled else "-light"),
		show_completed,
		SkillState.global_level(host.skills),
		host.mastery.size(),
		host.activity_crit_seen,
		host.activity_mega_crit_seen,
		AchievementState.global_medal_buff_lines(host)
	]

func _rebuild_achievements_overlay(force = false) -> void:
	if achievements_list_stack == null: return
	var signature = _achievements_current_signature()
	if not force and achievements_rebuild_signature == signature and achievements_list_stack.get_child_count() > 0:
		# A prewarmed list gets its final wrapping width on first display.
		_fit_visible_achievement_list()
		return
	achievements_rebuild_signature = signature
	achievements_rebuild_token += 1
	var token = achievements_rebuild_token
	host._clear(achievements_list_stack)
	var active_buffs = AchievementState.active_global_buffs(host) if achievements_modal_tab == "buffs" else []
	if is_instance_valid(achievements_panel):
		achievements_panel.add_theme_stylebox_override("panel", _achievement_panel_style())
	if is_instance_valid(achievements_hide_completed):
		for color in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			achievements_hide_completed.add_theme_color_override(color, host.COLOR_DARK_INK if host.dark_mode_enabled else host.COLOR_INK)
	for key in achievements_tab_buttons.keys():
		var button := achievements_tab_buttons[key] as RaisedIconButton
		button.face_color = host.COLOR_BLUE if key == achievements_modal_tab else Color("#778295")
		button.queue_redraw()
	if achievements_hide_completed != null:
		achievements_hide_completed.visible = achievements_modal_tab == "achievements"
	if achievements_modal_tab == "buffs":
		call_deferred("_rebuild_global_buffs_tab_deferred", active_buffs, token)
	else:
		achievements_list_stack.add_child(host._label("Loading achievements...", 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		call_deferred("_rebuild_achievement_log_tab_deferred", token)
	_apply_achievements_modal_layout(active_buffs.size())

func _apply_achievements_modal_layout(buff_count: int) -> void:
	if achievements_panel == null or achievements_scroll == null: return
	var modal_size = ACHIEVEMENTS_MODAL_SIZE
	var scroll_height = ACHIEVEMENTS_MODAL_SCROLL_HEIGHT
	if achievements_modal_tab != "buffs":
		achievements_scroll.custom_minimum_size = Vector2(0, scroll_height)
		_fit_achievements_modal(modal_size)
		return
	var visible_rows = maxi(1, buff_count)
	var modal_height = clampf(
		GLOBAL_BUFFS_MODAL_BASE_HEIGHT + float(visible_rows) * GLOBAL_BUFFS_MODAL_ROW_HEIGHT,
		GLOBAL_BUFFS_MODAL_MIN_HEIGHT,
		GLOBAL_BUFFS_MODAL_MAX_HEIGHT
	)
	modal_size = Vector2(ACHIEVEMENTS_MODAL_SIZE.x, modal_height)
	scroll_height = maxf(224.0, modal_height - GLOBAL_BUFFS_MODAL_SCROLL_CHROME)
	achievements_scroll.custom_minimum_size = Vector2(0, scroll_height)
	_fit_achievements_modal(modal_size)

func _fit_achievements_modal(modal_size: Vector2) -> void:
	var fitted_scale = host._fit_scale_to_canvas(modal_size, ACHIEVEMENTS_MODAL_VIEWPORT_MARGIN)
	var fitted_frame_size = modal_size * fitted_scale
	if achievements_panel_frame != null:
		achievements_panel_frame.custom_minimum_size = fitted_frame_size
		achievements_panel_frame.size = fitted_frame_size
		achievements_panel_frame.reset_size()
		achievements_panel_frame.update_minimum_size()
	achievements_panel.custom_minimum_size = modal_size
	achievements_panel.size = modal_size
	achievements_panel.position = Vector2.ZERO
	achievements_panel.scale = Vector2(fitted_scale, fitted_scale)
	achievements_panel.reset_size()
	achievements_panel.update_minimum_size()

func _achievements_rebuild_current(token: int) -> bool:
	return (
		token == achievements_rebuild_token
		and achievements_list_stack != null
		and is_instance_valid(achievements_list_stack)
	)

func _rebuild_achievement_log_tab_deferred(token: int) -> void:
	if not _achievements_rebuild_current(token): return
	host._clear(achievements_list_stack)
	await host.get_tree().process_frame
	if not _achievements_rebuild_current(token): return
	var hide_completed = achievements_hide_completed != null and not achievements_hide_completed.button_pressed
	var any_visible = false
	var cards_since_yield = 0
	for achievement in AchievementState.visible_host_milestones(host, hide_completed):
		if not _achievements_rebuild_current(token): return
		any_visible = true
		achievements_list_stack.add_child(_achievement_log_card(achievement))
		cards_since_yield += 1
		if cards_since_yield >= 4:
			cards_since_yield = 0
			await host.get_tree().process_frame
	if not _achievements_rebuild_current(token): return
	if not any_visible:
		achievements_list_stack.add_child(host._label("Everything visible here is complete.", 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	_fit_achievement_list_when_ready(token)


func _fit_achievement_list_when_ready(token: int) -> void:
	if not _achievements_rebuild_current(token): return
	achievements_layout_token = token
	call_deferred("_fit_visible_achievement_list")


func _fit_visible_achievement_list() -> void:
	if not _achievements_rebuild_current(achievements_layout_token): return
	if not is_instance_valid(achievements_panel) or not achievements_panel.is_visible_in_tree(): return
	if not is_instance_valid(achievements_scroll): return
	var chrome := achievements_panel.get_minimum_size().y - achievements_scroll.custom_minimum_size.y
	var limit := ACHIEVEMENTS_MODAL_SIZE.y - chrome
	var content := achievements_list_stack.get_combined_minimum_size().y
	var height := clampf(content + 8.0, 164.0, limit)
	if is_equal_approx(achievements_panel.custom_minimum_size.y, height + chrome) and is_equal_approx(achievements_scroll.custom_minimum_size.y, height): return
	achievements_scroll.custom_minimum_size.y = height
	_fit_achievements_modal(Vector2(ACHIEVEMENTS_MODAL_SIZE.x, height + chrome))


func _rebuild_global_buffs_tab_deferred(buffs: Array, token: int) -> void:
	if not _achievements_rebuild_current(token): return
	host._clear(achievements_list_stack)
	await host.get_tree().process_frame
	if not _achievements_rebuild_current(token): return
	if buffs.is_empty():
		achievements_list_stack.add_child(host._label("No global buffs earned yet.", 60, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		var empty_detail: Label = host._label("Earn your first Bronze medal on any activity to unlock the first account buff.", 52, host.COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		empty_detail.custom_minimum_size = Vector2(0, 180)
		empty_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		achievements_list_stack.add_child(empty_detail)
		_fit_achievement_list_when_ready(token)
		return
	var rows_since_yield := 0
	for buff in buffs:
		if not _achievements_rebuild_current(token): return
		achievements_list_stack.add_child(_global_buff_list_row(buff))
		rows_since_yield += 1
		if rows_since_yield >= 6:
			rows_since_yield = 0
			await host.get_tree().process_frame

	_fit_achievement_list_when_ready(token)


func _achievement_row_style(completed := false) -> StyleBoxFlat:
	var fill := Color("#fff6df") if not completed else Color("#eeffeb")
	if host.dark_mode_enabled: fill = host.COLOR_DARK_PANEL
	var style := UiLayout.panel_style(fill, host.COLOR_INK, 6, 24)
	UiLayout.content_margins(style, 22, 18, 22, 18)
	return style


func _global_buff_list_row(buff: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = 126
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _achievement_row_style())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	card.add_child(row)
	var path := "res://assets/content/ui/infochip-symbol-%s-outlined.png" % buff.icon
	if buff.icon == "crit": path = AchievementPresentation.CRIT_ART
	if buff.icon == "firepit": path = SkillIconBadge.icon_path("woodcutting")
	var icon: TextureRect = host.visual_texture_cache._image(path, Vector2(100, 90))
	icon.texture = preload("res://scripts/ui/activity_header_stats.gd").compact_texture(icon.texture)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var title: String = "Experience" if buff.icon == "xp" else buff.name
	var label: Label = host._label(title.left(1).to_upper() + title.substr(1), 52, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	row.add_child(_outlined_home_label(str(buff.amount), 60, Color("#ffdc56"), HORIZONTAL_ALIGNMENT_RIGHT))
	return card

func _achievement_art(achievement: Dictionary) -> Control:
	var art = Control.new()
	art.custom_minimum_size = Vector2(94, 76)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	match str(achievement.get("kind", "")):
		"skill_level":
			var skill_id = str(achievement.get("skill_id", ""))
			_add_achievement_art_image(art, host.visual_texture_cache._texture(SkillIconBadge.icon_path(skill_id)), Vector2(3, -3.5), Vector2(83, 83), 1)
		"action_medal":
			_add_achievement_art_image(art, host.visual_texture_cache._texture(str(achievement.get("art", ""))), Vector2(0, 3), Vector2(66, 66), 1)
			_add_achievement_art_image(art, AchievementPresentation.mastery_medal_visual_texture(int(achievement.get("medal_level", 1)), host.MASTERY_MAX_LEVEL, Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture")), Vector2(48, 29), Vector2(43, 43), 2)
		"total_level":
			art.custom_minimum_size = Vector2(136, 136)
			_add_achievement_art_image(art, host.visual_texture_cache._texture(AchievementPresentation.TOTAL_LEVEL_ART), Vector2.ZERO, art.custom_minimum_size, 1)
		"tier_count":
			var tier := int(achievement.get("tier", achievement.get("medal_level", 1)))
			var medal := AchievementPresentation.mastery_medal_visual_texture(tier, host.MASTERY_MAX_LEVEL, Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture"))
			art.custom_minimum_size = Vector2(136, 136)
			_add_achievement_art_image(art, medal, Vector2.ZERO, art.custom_minimum_size, 1)
		"cumulative_medals":
			art.custom_minimum_size = Vector2(136, 136)
			_add_achievement_art_image(art, host.visual_texture_cache._texture(AchievementPresentation.CUMULATIVE_MEDALS_ART), Vector2.ZERO, art.custom_minimum_size, 1)
		"activity_crit":
			art.custom_minimum_size = Vector2(118, 90)
			_add_achievement_art_image(art, host.visual_texture_cache._texture(AchievementPresentation.CRIT_ART), Vector2(0, 2), Vector2(118, 88), 1)
		_:
			_add_achievement_art_image(art, host.visual_texture_cache._texture(AchievementPresentation.CREDIT_ART), Vector2(6, 0), Vector2(77, 72), 1)
	return art

func _add_achievement_art_image(parent: Control, texture: Texture2D, image_position: Vector2, image_size: Vector2, image_z_index: int) -> void:
	var image = host.visual_texture_cache._image_from_texture(texture, image_size)
	image.position = image_position
	image.size = image_size
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	image.z_index = image_z_index
	parent.add_child(image)

func _achievement_log_card(achievement: Dictionary, show_progress = true) -> Control:
	var completed := bool(achievement.get("completed", false))
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _achievement_row_style(completed))
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 16)
	card.add_child(stack)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	stack.add_child(row)
	var icon := _achievement_art(achievement)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 6)
	row.add_child(copy)
	var title_label: Label = host._label(str(achievement.get("title", "")), 60, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(title_label)
	var numeric_goal: bool = achievement.get("kind") in ["total_level", "tier_count", "cumulative_medals"]
	if not numeric_goal or not show_progress:
		var goal: Label = host._label(str(achievement.get("subtitle", "")), 52, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
		goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		copy.add_child(goal)
	var reward := str(achievement.get("reward", "")).trim_prefix("Reward: ")
	var reward_label := _outlined_home_label(reward, 52, Color("#ffdf52"), HORIZONTAL_ALIGNMENT_LEFT)
	reward_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(reward_label)
	if show_progress:
		var target := maxi(1, int(achievement.get("target", 1)))
		var current := clampi(int(achievement.get("current", 0)), 0, target)
		var fill := Color("#60c84f") if completed else Color(str(achievement.get("accent", "#f4bf35")))
		var bar := ThemeStyles.progress_bar(fill, 78, AchievementPresentation.progress_pct(achievement))
		bar.border_width = 7
		bar.border_color = host.COLOR_INK
		bar.track_color = Color("#393543")
		stack.add_child(bar)
		var count := _outlined_home_label("%d / %d" % [current, target], 52, Color.WHITE)
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(count)
	return card
