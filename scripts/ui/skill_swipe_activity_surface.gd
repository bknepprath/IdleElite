extends RefCounted

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const ActivityCardStyles = preload("res://scripts/ui/activity_card_styles.gd")
const BuildableModules = preload("res://scripts/gameplay/buildable_modules.gd")
const CleanProgressBar = preload("res://scripts/ui/clean_progress_bar.gd")
const FishCircle = preload("res://scripts/ui/fish_circle.gd")
const MobileScrollContainer = preload("res://scripts/ui/mobile_scroll_container.gd")
const MasteryState = preload("res://scripts/progression/mastery_state.gd")
const RegenCircle = preload("res://scripts/ui/regen_circle.gd")
const SkillIconBadge = preload("res://scripts/ui/skill_icon_badge.gd")
const SkillAdjacentPages = preload("res://scripts/ui/skill_adjacent_pages.gd")
const SkillState = preload("res://scripts/progression/skill_state.gd")
const SKILL_SWIPE_SHELF_BACKGROUND_FADE_OUT_SECONDS := 0.18
const SKILL_SWIPE_SHELF_BACKGROUND_FADE_IN_SECONDS := 0.24

var host
var skill_swipe_tracking := false
var skill_swipe_horizontal := false
var skill_swipe_start := Vector2.ZERO
var skill_swipe_last := Vector2.ZERO
var skill_swipe_touch_index := -1
var skill_swipe_tween: Tween
var skill_swipe_frame: Control
var skill_swipe_page: Control
var skill_swipe_animating := false
var skill_swipe_animation_mode := ""
# Target of an in-flight commit settle, kept separately because preview pages
# no longer exist and a touch during the settle must still finish navigation.
var skill_swipe_settle_offset := 0
var skill_swipe_settle_target_x := 0.0
var skill_swipe_drag_base_x := 0.0
var skill_swipe_drag_offset_x := 0.0
var skill_swipe_gap_render_offset_x := 0.0
var skill_swipe_child_click_suppressed := false
var skill_swipe_button_suppressed_until_msec := 0
var skill_swipe_handoff_cover: Control
var skill_nav_cover_layer: CanvasLayer
var skill_swipe_cover_fade_tween: Tween
var skill_detail_refresh_cover_active := false
var direct_skill_nav_cover_active := false
var skill_swipe_outgoing_cover_active := false
var skill_swipe_rebuild_cover_active := false
var skill_swipe_queued_offset := 0
var skill_swipe_pending_full_finalize := false
var skill_swipe_pending_preview_state := {}
var skill_swipe_defer_initial_lazy_mount := false
var skill_swipe_lazy_finalize_token := 0
var skill_swipe_finalize_schedule_token := 0
var skill_swipe_finalized_lazy_mount_pending := false
var skill_swipe_finalize_ready_process_frame := -1
var skill_swipe_finalize_target_skill_id := ""
var skill_swipe_pending_resume_scroll_skill_id := ""
var real_card_cache_by_skill = {}
var skill_swipe_real_card_prewarm_token := 0
var preview_pages = {}
var preview_states = {}
var preview_module_reveal_token = 0
var light_preview_card_style_cache = {}
var adjacent_skill_pages: SkillAdjacentPages
var adjacent_swap_hold_position := false

func _init(host_ref) -> void:
	host = host_ref


func _adjacent_pages() -> SkillAdjacentPages:
	if adjacent_skill_pages == null:
		adjacent_skill_pages = SkillAdjacentPages.new(host)
	return adjacent_skill_pages

var selected_skill_id: String:
	get: return host.selected_skill_id
	set(value): host.selected_skill_id = str(value)
var current_screen: String:
	get: return host.current_screen
	set(value): host.current_screen = str(value)
var skills_page: Control:
	get: return host.skills_page
var skills_content: Control:
	get: return host.skills_content
var skill_defs: Array:
	get: return host.skill_defs
var button_press_runtime:
	get: return host.button_press_runtime
var module_ui_runtime:
	get: return host.module_ui_runtime
var module_ui_pin_refresh_cover_requested: bool:
	get: return host.module_ui_pin_refresh_cover_requested
var module_ui_pending_pin_scroll_anchor: Dictionary:
	get: return host.module_ui_pending_pin_scroll_anchor
var action_cards: Dictionary:
	get: return host.action_cards
var action_card_keys: Array:
	get: return host.action_card_keys
var action_card_press_key: String:
	get: return host._skill_detail_surface().action_card_press_key
	set(value): host._skill_detail_surface().action_card_press_key = str(value)
var action_card_press_stat_kind: String:
	get: return host._skill_detail_surface().action_card_press_stat_kind
	set(value): host._skill_detail_surface().action_card_press_stat_kind = str(value)
var action_card_press_dragged: bool:
	get: return host._skill_detail_surface().action_card_press_dragged
	set(value): host._skill_detail_surface().action_card_press_dragged = bool(value)
var detail_xp_label: Label:
	get: return host._skill_detail_surface().detail_xp_label
	set(value): host._skill_detail_surface().detail_xp_label = value
var detail_xp_bar: CleanProgressBar:
	get: return host._skill_detail_surface().detail_xp_bar
	set(value): host._skill_detail_surface().detail_xp_bar = value
var detail_regen_circle: RegenCircle:
	get: return host._skill_detail_surface().detail_regen_circle
	set(value): host._skill_detail_surface().detail_regen_circle = value
var detail_regen_circle_host: Control:
	get: return host._skill_detail_surface().detail_regen_circle_host
	set(value): host._skill_detail_surface().detail_regen_circle_host = value
var detail_regen_circle_fade_group: Node2D:
	get: return host._skill_detail_surface().detail_regen_circle_fade_group
	set(value): host._skill_detail_surface().detail_regen_circle_fade_group = value
var detail_fish_circle: FishCircle:
	get: return host._skill_detail_surface().detail_fish_circle
	set(value): host._skill_detail_surface().detail_fish_circle = value
var detail_auto_eat_fish_button: TextureButton:
	get: return host._skill_detail_surface().detail_auto_eat_fish_button
	set(value): host._skill_detail_surface().detail_auto_eat_fish_button = value
var detail_header_body: Control:
	get: return host._skill_detail_surface().detail_header_body
	set(value): host._skill_detail_surface().detail_header_body = value
var detail_actions_scroll: MobileScrollContainer:
	get: return host._skill_detail_surface().detail_actions_scroll
	set(value): host._skill_detail_surface().detail_actions_scroll = value
var detail_action_card_nodes: Dictionary:
	get: return host._skill_detail_surface().detail_action_card_nodes
var content_scroll:
	get: return host.content_scroll
var dark_mode_enabled: bool:
	get: return host.dark_mode_enabled


func _skill_swipe_activity_surface():
	return self


func _skill_detail_surface():
	return host._skill_detail_surface()


func _set_skill_swipe_control_alpha(control: Control, alpha: float) -> void:
	if not is_instance_valid(control): return
	var next_modulate := control.modulate
	next_modulate.a = clampf(alpha, 0.0, 1.0)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(control, next_modulate)

func _valid_control_ref(value) -> Control:
	return host._app_lifecycle_runtime().valid_control_ref(value)


func _skill_content_width() -> float:
	return host._skill_content_width()

func _current_canvas_size() -> Vector2:
	return host._current_canvas_size()

func _skill_index(skill_id: String) -> int:
	return host._skill_index(skill_id)

func _action_key(skill_id: String, action_id: String) -> String:
	return host._action_key(skill_id, action_id)

var main_process_frame_index: int:
	get: return host.main_process_frame_index


func _apply_skill_swipe_drag_offset(drag_x: float) -> void:
	if host.desktop_layout.enabled(): return
	skill_swipe_drag_offset_x = drag_x
	if not is_instance_valid(skill_swipe_frame): return
	var content_width: float = host._skill_swipe_frame_content_width()
	if skill_swipe_frame.custom_minimum_size.x > 1.0:
		content_width = skill_swipe_frame.custom_minimum_size.x
	# A horizontal drag translates the strip. Avoid resizing its entire subtree
	# by changing the two edges separately on each input and tween step.
	if (skill_swipe_frame.anchor_left == 0.0 and skill_swipe_frame.anchor_right == 0.0
		and skill_swipe_frame.anchor_top == 0.0 and skill_swipe_frame.anchor_bottom == 1.0
		and skill_swipe_frame.offset_top == 0.0 and skill_swipe_frame.offset_bottom == 0.0
		and is_equal_approx(skill_swipe_frame.size.x, content_width)):
		skill_swipe_frame.position.x = (host._skill_column_host_width() - content_width) * 0.5 + drag_x
	else:
		_apply_skill_column_layout(skill_swipe_frame, content_width, drag_x)
	_set_skill_swipe_control_alpha(skill_swipe_page, 1.0)

func _skill_swipe_navigation_blocks_detail_refresh() -> bool:
	return skill_swipe_animating or skill_swipe_pending_full_finalize


func _apply_skill_column_layout(frame: Control, frame_width: float, offset_x: float) -> void:
	frame.set_anchors_preset(Control.PRESET_LEFT_WIDE, true)
	frame.offset_top = 0.0
	frame.offset_bottom = 0.0
	frame.position = Vector2.ZERO
	frame.custom_minimum_size.x = frame_width
	var left: float = (host._skill_column_host_width() - frame_width) * 0.5 + offset_x
	frame.offset_left = left
	frame.offset_right = left + frame_width

func _normalize_skill_detail_page_layout(page: Control = null) -> void:
	if host.desktop_layout.enabled(): return
	_apply_skill_swipe_drag_offset(0.0)
	var target_page := page
	if not is_instance_valid(target_page):
		target_page = skill_swipe_page
	if is_instance_valid(target_page):
		target_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		UiLayout.offsets(target_page, 0.0, 0.0, 0.0, 0.0)
		target_page.position = Vector2.ZERO


func _request_swipe_resume_scroll() -> void:
	skill_swipe_pending_resume_scroll_skill_id = selected_skill_id


func _apply_pending_swipe_resume_scroll(expected_skill_id: String = "") -> void:
	var target_skill_id := expected_skill_id if not expected_skill_id.is_empty() else skill_swipe_pending_resume_scroll_skill_id
	if target_skill_id.is_empty() or skill_swipe_pending_resume_scroll_skill_id != target_skill_id:
		return
	if host.current_screen != "skill" or host.selected_skill_id != target_skill_id: return
	if _skill_detail_surface().detail_actions_scroll == null or not is_instance_valid(_skill_detail_surface().detail_actions_scroll):
		# Deferred calls run until the queue is empty. Re-queuing at once would spin
		# here forever and starve the frame that builds the scroll, so wait for it.
		await host.get_tree().process_frame
		if is_instance_valid(host) and host.is_inside_tree():
			_apply_pending_swipe_resume_scroll(target_skill_id)
		return
	skill_swipe_pending_resume_scroll_skill_id = ""
	await host._skill_detail_surface()._scroll_to_latest_unlocked_activity(false)

func _reset_skill_swipe_entry_positions() -> void:
	_normalize_skill_detail_page_layout()

func _ensure_skill_swipe_frame_centered() -> void:
	if host.desktop_layout.enabled(): return
	if not is_instance_valid(skill_swipe_frame): return
	if skill_swipe_tracking or skill_swipe_animating:
		_apply_skill_swipe_drag_offset(skill_swipe_drag_offset_x)
		return
	_apply_skill_swipe_drag_offset(0.0)


func _begin_skill_swipe_tracking(pointer_position: Vector2, touch_index: int) -> void:
	if host.desktop_layout.enabled(): return
	_skill_detail_surface()._cancel_detail_lazy_settle_warm_mount()
	if not _skill_swipe_animation_blocks_input():
		_interrupt_skill_swipe_animation_for_input()
	skill_swipe_tracking = true
	skill_swipe_horizontal = false
	skill_swipe_start = pointer_position
	skill_swipe_last = pointer_position
	skill_swipe_drag_base_x = _current_skill_swipe_page_x()
	skill_swipe_touch_index = touch_index


func _route_skill_swipe_button_input(event: InputEvent, source: Control = null) -> bool:
	if host.desktop_layout.enabled(): return false
	if current_screen != "skill": return false
	if host._navigation_shell()._event_points_inside_bottom_nav(event, source):
		_cancel_skill_swipe_feedback(false)
		_skill_detail_surface().action_card_press_key = ""
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mouse_event := event as InputEventMouseButton
		var event_position: Vector2 = host._input_routing_shell()._global_event_position(mouse_event.position, mouse_event.global_position, source)
		if mouse_event.pressed:
			_begin_skill_swipe_tracking(event_position, -1)
		elif skill_swipe_tracking:
			_finish_skill_swipe(event_position)
		return true
	if event is InputEventMouseMotion and skill_swipe_tracking:
		var motion_event := event as InputEventMouseMotion
		_update_skill_swipe_feedback(host._input_routing_shell()._global_event_position(motion_event.position, motion_event.global_position, source))
		return true
	if event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		var event_position: Vector2 = host._input_routing_shell()._global_event_position(touch_event.position, touch_event.position, source)
		if touch_event.pressed:
			_begin_skill_swipe_tracking(event_position, touch_event.index)
		elif skill_swipe_tracking and touch_event.index == skill_swipe_touch_index:
			_finish_skill_swipe(event_position)
		return true
	if event is InputEventScreenDrag and skill_swipe_tracking:
		var drag_event := event as InputEventScreenDrag
		if drag_event.index == skill_swipe_touch_index:
			_update_skill_swipe_feedback(host._input_routing_shell()._global_event_position(drag_event.position, drag_event.position, source))
			return true
	return false


func _update_skill_swipe_feedback(pointer_position: Vector2) -> void:
	skill_swipe_last = pointer_position
	var delta := pointer_position - skill_swipe_start
	var abs_x := absf(delta.x)
	var abs_y := absf(delta.y)
	if _skill_swipe_animation_blocks_input():
		if not skill_swipe_horizontal:
			if abs_y >= host.SKILL_SWIPE_FEEDBACK_DEADZONE and abs_y > abs_x * 1.15:
				skill_swipe_tracking = false
				skill_swipe_touch_index = -1
				return
			if abs_x < 6.0: return
			if abs_x < abs_y * 1.25: return
			skill_swipe_horizontal = true
		if skill_swipe_horizontal:
			_suppress_skill_swipe_action_click()
		return
	if not skill_swipe_horizontal:
		if abs_y >= host.SKILL_SWIPE_FEEDBACK_DEADZONE and abs_y > abs_x * 1.15:
			skill_swipe_tracking = false
			skill_swipe_touch_index = -1
			return
		if abs_x < 6.0: return
		if abs_x < abs_y * 1.25: return
		skill_swipe_horizontal = true
		_adjacent_pages().clear_drag_refresh_state()
		_prepare_adjacent_pages_for_drag(-signi(delta.x))
		if not _adjacent_pages().enabled():
			_skill_detail_surface()._queue_skill_detail_and_swipe_texture_prewarm(selected_skill_id)
		return
	if skill_swipe_horizontal:
		_suppress_skill_swipe_action_click()
	var target := _skill_swipe_visual_target()
	if target == null: return
	var page_direction := 1.0 if delta.x > 0.0 else -1.0
	var page_visual_distance := _skill_swipe_visual_distance(abs_x)
	var next_drag_x := skill_swipe_drag_base_x + page_direction * page_visual_distance
	var incoming_offset := -1 if next_drag_x > 1.0 else (1 if next_drag_x < -1.0 else 0)
	if incoming_offset != 0:
		var adjacent := _adjacent_pages()
		if adjacent.enabled() and (incoming_offset != adjacent.preferred_offset or not adjacent.drag_refreshed_offsets.has(incoming_offset)):
			_prepare_adjacent_pages_for_drag(incoming_offset)
	_apply_skill_swipe_drag_offset(next_drag_x)
	host._navigation_shell()._sync_skill_page_switch_modules_for_drag(abs_x)
	host._navigation_shell()._sync_skill_swipe_module_utility_row_for_drag(abs_x)


func _skill_swipe_visual_target() -> Control:
	if is_instance_valid(skill_swipe_frame): return skill_swipe_frame
	return null


func _skill_swipe_visual_distance(abs_x: float) -> float:
	return clampf(abs_x, 0.0, _skill_swipe_page_span())


func _skill_swipe_page_span() -> float:
	if _adjacent_pages().enabled():
		return _adjacent_pages().stride()
	var active_width := _skill_content_width()
	return active_width + host.SKILL_SWIPE_PAGE_GAP


func _current_skill_swipe_page_x() -> float:
	return skill_swipe_drag_offset_x


func _kill_skill_swipe_tween() -> void:
	if skill_swipe_tween != null and skill_swipe_tween.is_valid():
		skill_swipe_tween.kill()
	skill_swipe_tween = null
	skill_swipe_animating = false
	skill_swipe_animation_mode = ""


func _clear_queued_skill_swipe_navigation() -> void:
	skill_swipe_queued_offset = 0


func _skill_swipe_animation_blocks_input() -> bool:
	return skill_swipe_pending_full_finalize or (
		skill_swipe_animating
		and (skill_swipe_animation_mode == "entry" or skill_swipe_animation_mode == "cancel")
	)


func _interrupt_skill_swipe_animation_for_input() -> void:
	if not skill_swipe_animating: return
	if _skill_swipe_animation_blocks_input(): return
	var mode := skill_swipe_animation_mode
	if mode == "settle" and skill_swipe_settle_offset != 0:
		# Finish the committed swipe instead of freezing the page part-way; a
		# frozen page turned the next small touch into a snap back.
		var offset := skill_swipe_settle_offset
		var target_x := skill_swipe_settle_target_x
		_kill_skill_swipe_tween()
		adjacent_swap_hold_position = true
		_finish_skill_swipe_commit_tween(offset, target_x)
		adjacent_swap_hold_position = false
		return
	_kill_skill_swipe_tween()


func _clear_skill_swipe_handoff_cover() -> void:
	if host._navigation_shell()._page_switch_scroll_cover_active() and host._navigation_shell()._page_switch_render_cover_transition_waiting():
		return
	var was_page_switch_cover: bool = host._navigation_shell()._page_switch_scroll_cover_active()
	if not module_ui_pending_pin_scroll_anchor.is_empty():
		if (
			skill_detail_refresh_cover_active
			and skill_swipe_handoff_cover != null
			and is_instance_valid(skill_swipe_handoff_cover)
		):
			return
	_kill_skill_swipe_cover_fade_tween()
	if is_instance_valid(skill_swipe_handoff_cover):
		skill_swipe_handoff_cover.queue_free()
	skill_swipe_handoff_cover = null
	skill_detail_refresh_cover_active = false
	direct_skill_nav_cover_active = false
	skill_swipe_outgoing_cover_active = false
	skill_swipe_rebuild_cover_active = false
	host._navigation_shell()._clear_page_switch_render_cover_transition_state()
	if was_page_switch_cover:
		host._navigation_shell()._release_page_switch_transition_button()


func _clear_skill_swipe_handoff_cover_immediate() -> void:
	if host._navigation_shell()._page_switch_scroll_cover_active() and host._navigation_shell()._page_switch_render_cover_transition_waiting():
		return
	var was_page_switch_cover: bool = host._navigation_shell()._page_switch_scroll_cover_active()
	if not module_ui_pending_pin_scroll_anchor.is_empty():
		if (
			skill_detail_refresh_cover_active
			and skill_swipe_handoff_cover != null
			and is_instance_valid(skill_swipe_handoff_cover)
		):
			return
	_kill_skill_swipe_cover_fade_tween()
	if is_instance_valid(skill_swipe_handoff_cover):
		skill_swipe_handoff_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(skill_swipe_handoff_cover, false)
		skill_swipe_handoff_cover.free()
	skill_swipe_handoff_cover = null
	skill_detail_refresh_cover_active = false
	direct_skill_nav_cover_active = false
	skill_swipe_outgoing_cover_active = false
	skill_swipe_rebuild_cover_active = false
	host._navigation_shell()._clear_page_switch_render_cover_transition_state()
	if was_page_switch_cover:
		host._navigation_shell()._release_page_switch_transition_button()


func _kill_skill_swipe_cover_fade_tween() -> void:
	if skill_swipe_cover_fade_tween != null and skill_swipe_cover_fade_tween.is_valid():
		skill_swipe_cover_fade_tween.kill()
	skill_swipe_cover_fade_tween = null


func _force_skill_swipe_cover_opaque_cream() -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover): return
	_kill_skill_swipe_cover_fade_tween()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
	cover.set_meta("swipe_cream_transition_cover", true)
	skill_swipe_outgoing_cover_active = true


func _hold_skill_swipe_cover_for_pending_finalize() -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover): return
	_force_skill_swipe_cover_opaque_cream()
	_kill_skill_swipe_cover_fade_tween()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
	skill_swipe_outgoing_cover_active = true
	skill_swipe_rebuild_cover_active = false


func _maybe_release_ready_skill_swipe_cover() -> void:
	if current_screen != "skill" or skill_swipe_pending_full_finalize: return
	if skill_swipe_cover_fade_tween != null and skill_swipe_cover_fade_tween.is_valid(): return
	if not _skill_swipe_handoff_cover_is_opaque_cream_transition(): return
	if _skill_detail_surface().detail_lazy_plan.is_empty() or action_cards.is_empty(): return
	_skill_detail_surface()._sync_detail_actions_scroll_limit()
	if not _skill_detail_ready_to_reveal_under_cover(): return
	skill_swipe_outgoing_cover_active = true
	_fade_clear_skill_swipe_cover(host.SKILL_SWIPE_REBUILD_COVER_FADE_SECONDS)


func _cancel_skill_swipe_finalize_for_navigation() -> void:
	skill_swipe_pending_full_finalize = false
	skill_swipe_pending_preview_state = {}
	skill_swipe_animating = false
	skill_swipe_animation_mode = ""


func _begin_skill_detail_refresh_cover() -> void:
	if _skill_swipe_navigation_blocks_detail_refresh(): return
	if (
		skill_detail_refresh_cover_active
		and skill_swipe_handoff_cover != null
		and is_instance_valid(skill_swipe_handoff_cover)
	):
		return
	_clear_skill_swipe_handoff_cover()
	if not is_instance_valid(skills_page): return
	var opaque_pin_refresh := module_ui_pin_refresh_cover_requested or not module_ui_pending_pin_scroll_anchor.is_empty()
	var old_page := skill_swipe_frame
	if not is_instance_valid(old_page):
		if is_instance_valid(skills_content) and skills_content.get_child_count() > 0:
			old_page = skills_content.get_child(0) as Control
	if not opaque_pin_refresh and (old_page == null or not is_instance_valid(old_page)): return
	var cover := Control.new()
	host._navigation_shell()._apply_skill_page_cover_bounds(cover, true)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.z_index = 0
	cover.z_as_relative = false
	cover.clip_contents = true
	_ensure_skill_nav_cover_layer().add_child(cover)

	var backing := ColorRect.new()
	backing.color = host._theme_paper_color()
	backing.set_anchors_preset(Control.PRESET_FULL_RECT)
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backing.z_index = -1
	cover.add_child(backing)
	if opaque_pin_refresh:
		cover.set_meta("module_pin_refresh_opaque_cover", true)
		skill_swipe_handoff_cover = cover
		skill_detail_refresh_cover_active = true
		return

	var holder := Control.new()
	holder.position = old_page.global_position
	holder.size = old_page.size
	holder.custom_minimum_size = old_page.size
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(holder)
	old_page.reparent(holder)
	old_page.z_index = 0
	_skill_detail_surface()._add_skill_detail_shadow_overlay_to(cover, host.SKILLS_PAGE_TOP_PAD + _skill_detail_surface()._skill_detail_shadow_top_y(), _skill_detail_surface().detail_shelf_shadow_alpha)
	skill_swipe_handoff_cover = cover
	skill_detail_refresh_cover_active = true


func _begin_direct_skill_nav_cover() -> void:
	if _skill_swipe_handoff_cover_is_opaque_cream_transition():
		direct_skill_nav_cover_active = true
		return
	_clear_skill_swipe_handoff_cover_immediate()
	var cover := Control.new()
	host._navigation_shell()._apply_skill_page_cover_bounds(cover, true)
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	cover.z_index = 0
	cover.z_as_relative = false
	cover.clip_contents = true
	cover.modulate = Color(1.0, 1.0, 1.0, 0.0)
	cover.set_meta("swipe_cream_transition_cover", true)
	cover.set_meta("direct_skill_nav_cover", true)
	cover.set_meta("direct_skill_nav_cover_started_msec", Time.get_ticks_msec())
	_ensure_skill_nav_cover_layer().add_child(cover)

	var backing := ColorRect.new()
	backing.color = host._theme_paper_color()
	backing.set_anchors_preset(Control.PRESET_FULL_RECT)
	backing.mouse_filter = Control.MOUSE_FILTER_STOP
	cover.add_child(backing)

	skill_swipe_handoff_cover = cover
	direct_skill_nav_cover_active = true
	_start_skill_nav_cover_fade_in(cover)


func _ensure_skill_nav_cover_layer() -> CanvasLayer:
	if not is_instance_valid(skill_nav_cover_layer):
		skill_nav_cover_layer = CanvasLayer.new()
		skill_nav_cover_layer.name = "SkillNavCoverLayer"
		skill_nav_cover_layer.layer = host.SKILL_NAV_COVER_CANVAS_LAYER
		host.add_child(skill_nav_cover_layer)
	return skill_nav_cover_layer


func _start_skill_nav_cover_fade_in(cover: Control) -> void:
	if not is_instance_valid(cover): return
	_kill_skill_swipe_cover_fade_tween()
	skill_swipe_cover_fade_tween = host.create_tween()
	skill_swipe_cover_fade_tween.tween_property(
		cover,
		"modulate:a",
		1.0,
		host.DIRECT_SKILL_NAV_COVER_FADE_IN_SECONDS
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	skill_swipe_cover_fade_tween.tween_callback(_finish_skill_nav_cover_fade_in.bind(cover.get_instance_id()))


func _finish_skill_nav_cover_fade_in(cover_id: int) -> void:
	if skill_swipe_cover_fade_tween != null and not skill_swipe_cover_fade_tween.is_valid():
		skill_swipe_cover_fade_tween = null
	var cover := _active_skill_swipe_cover_ref(cover_id)
	if cover == null: return
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)


func _fade_clear_direct_skill_nav_cover() -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover) or not bool(cover.get_meta("direct_skill_nav_cover", false)):
		_clear_skill_swipe_handoff_cover_immediate()
		return
	if bool(cover.get_meta("direct_skill_nav_cover_release_pending", false)): return
	var started_msec := int(cover.get_meta("direct_skill_nav_cover_started_msec", Time.get_ticks_msec()))
	var elapsed_seconds := float(maxi(0, Time.get_ticks_msec() - started_msec)) / 1000.0
	var remaining_seconds: float = host.DIRECT_SKILL_NAV_COVER_MIN_SECONDS - elapsed_seconds
	if remaining_seconds > 0.0:
		cover.set_meta("direct_skill_nav_cover_release_pending", true)
		call_deferred("_fade_clear_direct_skill_nav_cover_after_delay", remaining_seconds)
		return
	_fade_clear_skill_swipe_cover(host.DIRECT_SKILL_NAV_COVER_FADE_SECONDS)


func _fade_clear_direct_skill_nav_cover_after_delay(delay_seconds: float) -> void:
	await host.get_tree().create_timer(maxf(0.01, delay_seconds), true, false, true).timeout
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover) or not bool(cover.get_meta("direct_skill_nav_cover", false)):
		return
	cover.remove_meta("direct_skill_nav_cover_release_pending")
	_fade_clear_direct_skill_nav_cover()


func _begin_skill_swipe_outgoing_cover() -> Control:
	_clear_skill_swipe_handoff_cover()
	if skills_page == null or skill_swipe_frame == null or not is_instance_valid(skill_swipe_frame):
		return null

	var cover := Control.new()
	host._navigation_shell()._apply_skill_page_cover_bounds(cover, true)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.z_index = 0
	cover.z_as_relative = false
	cover.clip_contents = true
	cover.modulate = Color.WHITE
	cover.set_meta("swipe_cream_transition_cover", true)
	if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_COVER") == "1":
		print("SWIPE_COVER_TRACE begin_outgoing selected=%s alpha=%.3f ready=%s placeholders=%s" % [
			selected_skill_id,
			cover.modulate.a,
			str(_skill_detail_ready_to_reveal_under_cover() if current_screen == "skill" else true),
			str(_skill_detail_has_visible_lazy_placeholders() if current_screen == "skill" else false)
		])
	_ensure_skill_nav_cover_layer().add_child(cover)

	var backing := ColorRect.new()
	backing.color = host._theme_paper_color()
	backing.set_anchors_preset(Control.PRESET_FULL_RECT)
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(backing)

	var holder := Control.new()
	var holder_size: Vector2 = skill_swipe_frame.size
	if holder_size.x <= 1.0:
		holder_size.x = _skill_content_width()
	if holder_size.y <= 1.0:
		holder_size.y = _current_canvas_size().y
	holder.position = skill_swipe_frame.global_position
	holder.size = holder_size
	holder.custom_minimum_size = holder_size
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.modulate = Color.WHITE
	cover.add_child(holder)
	skill_swipe_frame.reparent(holder)
	skill_swipe_frame.position = Vector2.ZERO
	skill_swipe_frame.z_index = 0
	cover.set_meta("swipe_outgoing_page_holder_id", holder.get_instance_id())

	skill_swipe_handoff_cover = cover
	skill_swipe_outgoing_cover_active = true
	return cover


func _skill_swipe_handoff_cover_is_cream_transition() -> bool:
	return (
		skill_swipe_handoff_cover != null
		and is_instance_valid(skill_swipe_handoff_cover)
		and bool(skill_swipe_handoff_cover.get_meta("swipe_cream_transition_cover", false))
	)


func _skill_swipe_handoff_cover_is_opaque_cream_transition() -> bool:
	return (
		_skill_swipe_handoff_cover_is_cream_transition()
		and skill_swipe_handoff_cover.visible
		and skill_swipe_handoff_cover.modulate.a >= 0.92
	)


func _clear_skill_swipe_content_under_cover() -> void:
	if not is_instance_valid(skills_content): return
	if (
		skill_swipe_frame != null
		and is_instance_valid(skill_swipe_frame)
		and not _skill_swipe_handoff_cover_is_opaque_cream_transition()
	):
		host._app_lifecycle_runtime()._kill_transient_tweens_in_subtree(skill_swipe_frame)
	while skills_content.get_child_count() > 0:
		var child := skills_content.get_child(0)
		skills_content.remove_child(child)
		child.queue_free()
	skill_swipe_frame = null
	skill_swipe_page = null
	host._navigation_shell()._reset_page_control_refs()


func _begin_skill_swipe_rebuild_cover() -> void:
	if is_instance_valid(skill_swipe_handoff_cover):
		_force_skill_swipe_cover_opaque_cream()
		skill_swipe_outgoing_cover_active = false
		skill_swipe_rebuild_cover_active = true
		return
	_clear_skill_swipe_handoff_cover_immediate()
	if not is_instance_valid(skills_page): return
	var cover := Control.new()
	host._navigation_shell()._apply_skill_page_cover_bounds(cover, true)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.z_index = 0
	cover.z_as_relative = false
	cover.clip_contents = true
	cover.modulate = Color.WHITE
	cover.set_meta("swipe_cream_transition_cover", true)
	_ensure_skill_nav_cover_layer().add_child(cover)

	var backing := ColorRect.new()
	backing.color = host._theme_paper_color()
	backing.set_anchors_preset(Control.PRESET_FULL_RECT)
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(backing)

	skill_swipe_handoff_cover = cover
	skill_swipe_rebuild_cover_active = true


func _active_skill_swipe_cover_ref(cover_id: int) -> Control:
	var cover := _valid_control_ref(instance_from_id(cover_id))
	if cover == null or cover != skill_swipe_handoff_cover: return null
	return cover


func _fade_clear_skill_swipe_rebuild_cover() -> void:
	if not skill_swipe_rebuild_cover_active and not skill_swipe_outgoing_cover_active: return
	_fade_clear_skill_swipe_cover(host.SKILL_SWIPE_REBUILD_COVER_FADE_SECONDS)


func _fade_clear_skill_swipe_cover(seconds: float) -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover):
		_clear_skill_swipe_handoff_cover_immediate()
		return
	if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_COVER") == "1":
		print("SWIPE_COVER_TRACE fade_clear screen=%s selected=%s pending=%s alpha=%.3f ready=%s placeholders=%s" % [
			current_screen,
			selected_skill_id,
			str(skill_swipe_pending_full_finalize),
			cover.modulate.a,
			str(_skill_detail_ready_to_reveal_under_cover() if current_screen == "skill" else true),
			str(_skill_detail_has_visible_lazy_placeholders() if current_screen == "skill" else false)
		])
	if skill_swipe_pending_full_finalize:
		_hold_skill_swipe_cover_for_pending_finalize()
		return
	if current_screen == "skill" and skill_swipe_defer_initial_lazy_mount and not host._navigation_shell()._page_switch_scroll_cover_active():
		_force_skill_swipe_cover_opaque_cream()
		call_deferred("_fade_clear_skill_swipe_cover_after_layout_frame", seconds)
		return
	if current_screen == "skill" and not bool(cover.get_meta("swipe_cover_layout_frame_seen", false)):
		_kill_skill_swipe_cover_fade_tween()
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
		cover.set_meta("swipe_cover_layout_frame_seen", true)
		call_deferred("_fade_clear_skill_swipe_cover_after_layout_frame", seconds)
		return
	if current_screen == "skill" and not host._navigation_shell()._page_switch_scroll_cover_active() and not _skill_detail_ready_to_reveal_under_cover():
		_hold_skill_swipe_cover_until_detail_ready(seconds, 0)
		return
	if current_screen == "pinned" and not bool(cover.get_meta("pinned_cover_layout_frame_seen", false)):
		_kill_skill_swipe_cover_fade_tween()
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
		cover.set_meta("pinned_cover_layout_frame_seen", true)
		call_deferred("_fade_clear_skill_swipe_cover_after_layout_frame", seconds)
		return
	if current_screen == "pinned" and not _pinned_page_ready_to_reveal_under_cover():
		_hold_skill_swipe_cover_until_pinned_ready(seconds, 0)
		return
	if current_screen == "skill" and host._navigation_shell()._page_switch_scroll_cover_active():
		_force_skill_detail_reveal_mount_under_cover()
	_start_skill_swipe_cover_fade(seconds)


func _fade_clear_skill_swipe_cover_after_layout_frame(seconds: float) -> void:
	await host.get_tree().process_frame
	await host.get_tree().create_timer(1.0 / 120.0, true, false, true).timeout
	_fade_clear_skill_swipe_cover(seconds)


func _start_skill_swipe_cover_fade(seconds: float) -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover):
		_clear_skill_swipe_handoff_cover_immediate()
		return
	if current_screen == "skill" and skill_swipe_defer_initial_lazy_mount and not host._navigation_shell()._page_switch_scroll_cover_active():
		_force_skill_swipe_cover_opaque_cream()
		call_deferred("_fade_clear_skill_swipe_cover_after_layout_frame", seconds)
		return
	if current_screen == "skill" and not host._navigation_shell()._page_switch_scroll_cover_active() and not _skill_detail_ready_to_reveal_under_cover():
		_hold_skill_swipe_cover_until_detail_ready(seconds, 0)
		return
	if current_screen == "pinned" and not _pinned_page_ready_to_reveal_under_cover():
		_hold_skill_swipe_cover_until_pinned_ready(seconds, 0)
		return
	if current_screen == "skill" and host._navigation_shell()._page_switch_scroll_cover_active():
		_force_skill_detail_reveal_mount_under_cover()
	if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_COVER") == "1":
		print("SWIPE_COVER_TRACE start_fade selected=%s alpha=%.3f ready=%s placeholders=%s" % [
			selected_skill_id,
			cover.modulate.a,
			str(_skill_detail_ready_to_reveal_under_cover() if current_screen == "skill" else true),
			str(_skill_detail_has_visible_lazy_placeholders() if current_screen == "skill" else false)
	])
	_kill_skill_swipe_cover_fade_tween()
	var cover_id := cover.get_instance_id()
	skill_swipe_cover_fade_tween = host.create_tween()
	skill_swipe_cover_fade_tween.tween_method(
		_apply_skill_swipe_cover_fade_alpha.bind(cover_id, seconds),
		cover.modulate.a,
		0.0,
		maxf(0.01, seconds)
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	skill_swipe_cover_fade_tween.tween_callback(_finish_skill_swipe_rebuild_cover_fade.bind(cover_id))


func _apply_skill_swipe_cover_fade_alpha(alpha: float, cover_id: int, seconds: float) -> void:
	var cover := _active_skill_swipe_cover_ref(cover_id)
	if cover == null: return
	if current_screen == "skill" and skill_swipe_defer_initial_lazy_mount and not host._navigation_shell()._page_switch_scroll_cover_active():
		_force_skill_swipe_cover_opaque_cream()
		if not bool(cover.get_meta("swipe_cover_fade_cancel_requested", false)):
			cover.set_meta("swipe_cover_fade_cancel_requested", true)
			call_deferred("_cancel_skill_swipe_cover_fade_until_ready", cover_id, seconds)
		return
	if current_screen == "skill" and not host._navigation_shell()._page_switch_scroll_cover_active() and not _skill_detail_ready_to_reveal_under_cover():
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
		if not bool(cover.get_meta("swipe_cover_fade_cancel_requested", false)):
			cover.set_meta("swipe_cover_fade_cancel_requested", true)
			call_deferred("_cancel_skill_swipe_cover_fade_until_ready", cover_id, seconds)
		return
	if current_screen == "pinned" and not _pinned_page_ready_to_reveal_under_cover():
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
		if not bool(cover.get_meta("pinned_cover_fade_cancel_requested", false)):
			cover.set_meta("pinned_cover_fade_cancel_requested", true)
			call_deferred("_cancel_skill_swipe_cover_fade_until_pinned_ready", cover_id, seconds)
		return
	host._app_lifecycle_runtime().set_canvas_item_alpha_if_changed(cover, alpha)


func _cancel_skill_swipe_cover_fade_until_ready(cover_id: int, seconds: float) -> void:
	var cover := _active_skill_swipe_cover_ref(cover_id)
	if cover == null: return
	if not bool(cover.get_meta("swipe_cover_fade_cancel_requested", false)): return
	cover.remove_meta("swipe_cover_fade_cancel_requested")
	_kill_skill_swipe_cover_fade_tween()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
	skill_swipe_outgoing_cover_active = true
	_hold_skill_swipe_cover_until_detail_ready(seconds, 0)


func _hold_skill_swipe_cover_until_detail_ready(seconds: float, attempts: int) -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover):
		_clear_skill_swipe_handoff_cover_immediate()
		return
	_kill_skill_swipe_cover_fade_tween()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
	skill_swipe_outgoing_cover_active = true
	if not _skill_detail_ready_to_reveal_under_cover():
		_force_skill_detail_reveal_mount_under_cover()
	if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_COVER") == "1":
		print("SWIPE_COVER_TRACE hold_ready selected=%s attempts=%s alpha=%.3f ready=%s placeholders=%s" % [
			selected_skill_id,
			str(attempts),
			cover.modulate.a,
			str(_skill_detail_ready_to_reveal_under_cover()),
			str(_skill_detail_has_visible_lazy_placeholders())
		])
	if _skill_detail_ready_to_reveal_under_cover():
		_start_skill_swipe_cover_fade(seconds)
		return
	if attempts >= 18:
		host._skill_detail_surface()._repair_blank_detail_lazy_stack()
		_force_skill_detail_reveal_mount_under_cover()
		# Never hold the player behind a blank cover indefinitely; after ~0.5 s
		# reveal whatever has mounted rather than looking frozen.
		if _skill_detail_ready_to_reveal_under_cover() or attempts >= 30:
			_start_skill_swipe_cover_fade(seconds)
			return
	call_deferred("_hold_skill_swipe_cover_until_detail_ready_after_frame", seconds, attempts + 1)


func _hold_skill_swipe_cover_until_detail_ready_after_frame(seconds: float, attempts: int) -> void:
	await host.get_tree().process_frame
	await host.get_tree().create_timer(1.0 / 120.0, true, false, true).timeout
	_hold_skill_swipe_cover_until_detail_ready(seconds, attempts)


func _pinned_page_ready_to_reveal_under_cover() -> bool:
	if current_screen != "pinned": return true
	if not is_instance_valid(content_scroll) or not content_scroll.is_inside_tree():
		return false
	if not is_instance_valid(skills_content) or not skills_content.is_inside_tree():
		return false
	if host._skill_detail_surface()._find_named_control_descendant(skills_content, "PinnedActivitiesPage") == null:
		return false
	if host._skill_detail_surface()._find_named_control_descendant(skills_content, "PinnedActivitiesActiveShelf") == null:
		return false
	return true


func _cancel_skill_swipe_cover_fade_until_pinned_ready(cover_id: int, seconds: float) -> void:
	var cover := _active_skill_swipe_cover_ref(cover_id)
	if cover == null: return
	if not bool(cover.get_meta("pinned_cover_fade_cancel_requested", false)): return
	cover.remove_meta("pinned_cover_fade_cancel_requested")
	_kill_skill_swipe_cover_fade_tween()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
	skill_swipe_outgoing_cover_active = true
	_hold_skill_swipe_cover_until_pinned_ready(seconds, 0)


func _hold_skill_swipe_cover_until_pinned_ready(seconds: float, attempts: int) -> void:
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover):
		_clear_skill_swipe_handoff_cover_immediate()
		return
	_kill_skill_swipe_cover_fade_tween()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(cover, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(cover, Color.WHITE)
	skill_swipe_outgoing_cover_active = true
	if _pinned_page_ready_to_reveal_under_cover() or attempts >= 18:
		_start_skill_swipe_cover_fade(seconds)
		return
	call_deferred("_hold_skill_swipe_cover_until_pinned_ready_after_frame", seconds, attempts + 1)


func _hold_skill_swipe_cover_until_pinned_ready_after_frame(seconds: float, attempts: int) -> void:
	await host.get_tree().process_frame
	await host.get_tree().create_timer(1.0 / 120.0, true, false, true).timeout
	_hold_skill_swipe_cover_until_pinned_ready(seconds, attempts)


func _finish_skill_swipe_rebuild_cover_fade(cover_id: int) -> void:
	skill_swipe_cover_fade_tween = null
	if skill_swipe_pending_full_finalize:
		_hold_skill_swipe_cover_for_pending_finalize()
		return
	var cover := _active_skill_swipe_cover_ref(cover_id)
	if cover == null:
		if not is_instance_valid(skill_swipe_handoff_cover):
			skill_swipe_handoff_cover = null
		skill_swipe_rebuild_cover_active = false
		return
	if skill_swipe_handoff_cover == cover:
		_clear_skill_swipe_handoff_cover_immediate()


func reset_swipe_tracking() -> void:
	skill_swipe_tracking = false
	skill_swipe_horizontal = false
	skill_swipe_touch_index = -1


func _cancel_skill_swipe_feedback(animated := true) -> void:
	reset_swipe_tracking()
	skill_swipe_drag_base_x = 0.0
	if host.desktop_layout.enabled():
		_kill_skill_swipe_tween()
		return
	if not is_instance_valid(skill_swipe_frame):
		_skill_swipe_activity_surface()._clear_skill_swipe_preview()
		return
	_kill_skill_swipe_tween()
	if animated and absf(skill_swipe_drag_offset_x) > 1.0:
		skill_swipe_animating = true
		skill_swipe_animation_mode = "cancel"
		host._navigation_shell()._fade_skill_page_switch_modules(true, host.SKILL_SWIPE_PAGE_SWITCH_FADE_IN_SECONDS)
		host._navigation_shell()._fade_skill_swipe_module_utility_row(true, host.SKILL_SWIPE_MODULE_UTILITY_FADE_IN_SECONDS)
		_skill_swipe_activity_surface()._fade_skill_shelf_backgrounds(true)
		skill_swipe_tween = host.create_tween()
		skill_swipe_tween.set_parallel(true)
		var start_drag := skill_swipe_drag_offset_x
		skill_swipe_tween.tween_method(_apply_skill_swipe_drag_offset, start_drag, 0.0, host.SKILL_SWIPE_CANCEL_SECONDS).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		skill_swipe_tween.finished.connect(_finish_skill_swipe_cancel_tween)
	else:
		_apply_skill_swipe_drag_offset(0.0)
		host._navigation_shell()._fade_skill_page_switch_modules(true, host.SKILL_SWIPE_PAGE_SWITCH_FADE_IN_SECONDS)
		host._navigation_shell()._fade_skill_swipe_module_utility_row(true, host.SKILL_SWIPE_MODULE_UTILITY_FADE_IN_SECONDS)
		_skill_swipe_activity_surface()._fade_skill_shelf_backgrounds(true)


func _finish_skill_swipe(end_position: Vector2) -> void:
	var delta: Vector2 = end_position - skill_swipe_start
	skill_swipe_tracking = false
	skill_swipe_touch_index = -1
	skill_swipe_drag_base_x = 0.0
	if absf(delta.x) < host.SKILL_SWIPE_THRESHOLD or absf(delta.x) < absf(delta.y) * 1.35:
		if _skill_swipe_animation_blocks_input():
			if skill_swipe_child_click_suppressed:
				call_deferred("_clear_skill_swipe_action_click_suppression")
			return
		_cancel_skill_swipe_feedback(true)
		if skill_swipe_child_click_suppressed:
			call_deferred("_clear_skill_swipe_action_click_suppression")
		return
	if _skill_swipe_animation_blocks_input():
		_queue_skill_swipe_navigation(1 if delta.x < 0.0 else -1)
		_suppress_skill_swipe_action_click()
		if skill_swipe_child_click_suppressed:
			call_deferred("_clear_skill_swipe_action_click_suppression")
		return
	_update_skill_swipe_feedback(end_position)
	var offset := 1 if delta.x < 0.0 else -1
	if not host._onboarding_runtime()._swipe_offset_accessible(offset):
		_cancel_skill_swipe_feedback(true)
		if skill_swipe_child_click_suppressed:
			call_deferred("_clear_skill_swipe_action_click_suppression")
		return
	_commit_skill_swipe(offset)
	if skill_swipe_child_click_suppressed:
		call_deferred("_clear_skill_swipe_action_click_suppression")


func _suppress_skill_swipe_action_click() -> void:
	skill_swipe_child_click_suppressed = true
	host._passive_firepit_surface()._invalidate_passive_button_tap()
	skill_swipe_button_suppressed_until_msec = Time.get_ticks_msec() + host.SKILL_SWIPE_BUTTON_SUPPRESS_MSEC
	host.get_viewport().set_input_as_handled()


func _clear_skill_swipe_action_click_suppression() -> void:
	skill_swipe_child_click_suppressed = false


func _clear_skill_swipe_button_suppression() -> void:
	skill_swipe_child_click_suppressed = false
	skill_swipe_button_suppressed_until_msec = 0


func _skill_swipe_suppresses_button_action() -> bool:
	return skill_swipe_child_click_suppressed or Time.get_ticks_msec() < skill_swipe_button_suppressed_until_msec


func _collapse_expanded_activity_modules() -> void:
	_skill_detail_surface()._clear_activity_stat_popup()
	host._passive_firepit_surface()._clear_passive_button_press()
	for raw_card in action_cards.values():
		var card := raw_card as Dictionary
		var info_popover := card.get("info_popover") as Control
		if is_instance_valid(info_popover):
			host._passive_firepit_surface()._schedule_passive_info_popover_dismiss(info_popover)
		var root := card.get("root") as Control
		if is_instance_valid(root) and card.has("bonus_panel"):
			_skill_detail_surface()._set_activity_card_expanded(card, root, false, true)
			card.erase("bonus_displayed_stat_kind")
			card.erase("bonus_pending_stat_kind")


func _commit_skill_swipe(offset: int) -> void:
	skill_swipe_horizontal = false
	_adjacent_pages().clear_drag_refresh_state()
	if offset != 0 and not _adjacent_pages().has_page(offset):
		host._navigation_shell()._fade_skill_page_switch_modules(false, host.SKILL_SWIPE_PAGE_SWITCH_FADE_OUT_SECONDS)
		host._navigation_shell()._fade_skill_swipe_module_utility_row(false, host.SKILL_SWIPE_MODULE_UTILITY_FADE_OUT_SECONDS)
		_skill_swipe_activity_surface()._fade_skill_shelf_backgrounds(false)
	var entry_x := signi(offset) * _skill_swipe_page_span()
	entry_x = skill_swipe_drag_offset_x
	var animate_commit_release := absf(entry_x) > 1.0 and absf(entry_x) < absf(_skill_swipe_commit_release_target_x(offset)) - 1.0
	var outgoing_skill_id := selected_skill_id
	if offset != 0 and outgoing_skill_id == "fishing" and host._fishing_ui_surface().is_fishing_tool_wallet_open():
		host._fishing_ui_surface()._clear_fishing_tool_circle_menu()
	if offset != 0 and outgoing_skill_id == host.TUTORIAL_STARTER_SKILL_ID:
		host._onboarding_runtime()._clear_tutorial_gate_latch_only_after_skill_swipe(false)
	host._onboarding_runtime()._complete_passive_module_tip_page_visit(outgoing_skill_id)
	host._onboarding_runtime()._complete_silver_opportunity_tip_page_visit(outgoing_skill_id)
	if animate_commit_release:
		_animate_skill_swipe_commit_release(offset, entry_x)
	else:
		_navigate_skill_page(offset, entry_x)
	action_card_press_key = ""
	action_card_press_stat_kind = ""
	action_card_press_dragged = false
	host._passive_firepit_surface()._clear_passive_button_press()
	module_ui_runtime.clear_module_pin_press()
	_clear_skill_swipe_button_suppression()


func _animate_skill_swipe_commit_release(offset: int, start_x: float) -> void:
	if offset == 0 or skill_swipe_frame == null or not is_instance_valid(skill_swipe_frame):
		_navigate_skill_page(offset, start_x)
		return
	_kill_skill_swipe_tween()
	skill_swipe_animating = true
	skill_swipe_animation_mode = "settle"
	var swipe_surface = _skill_swipe_activity_surface()
	var target_x := _skill_swipe_commit_release_target_x(offset)
	skill_swipe_settle_offset = offset
	skill_swipe_settle_target_x = target_x
	var remaining_ratio := clampf(absf(target_x - start_x) / maxf(1.0, _skill_swipe_commit_release_span()), 0.0, 1.0)
	var settle_seconds := clampf(host.SKILL_SWIPE_SETTLE_SECONDS * remaining_ratio, 0.08, host.SKILL_SWIPE_SETTLE_SECONDS)
	skill_swipe_tween = host.create_tween()
	skill_swipe_tween.tween_method(
		Callable(swipe_surface, "_apply_skill_swipe_commit_release_offset").bind(offset),
		start_x,
		target_x,
		settle_seconds
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	skill_swipe_tween.finished.connect(_finish_skill_swipe_commit_tween.bind(offset, target_x))


func _skill_swipe_commit_release_span() -> float:
	return _skill_swipe_page_span()


func _finish_skill_swipe_cancel_tween() -> void:
	skill_swipe_animating = false
	skill_swipe_animation_mode = ""
	_adjacent_pages().clear_drag_refresh_state()
	_apply_skill_swipe_drag_offset(0.0)


func _finish_skill_swipe_commit_tween(offset: int, target_x: float) -> void:
	skill_swipe_settle_offset = 0
	skill_swipe_animating = false
	skill_swipe_animation_mode = ""
	_navigate_skill_page(offset, target_x)


func _skill_swipe_commit_release_target_x(offset: int) -> float:
	return -float(signi(offset)) * _skill_swipe_commit_release_span()


func _queue_skill_swipe_navigation(offset: int) -> void:
	if offset == 0: return
	skill_swipe_queued_offset += offset


func _consume_queued_skill_swipe_navigation() -> bool:
	if skill_swipe_queued_offset == 0 or current_screen != "skill": return false
	var offset := skill_swipe_queued_offset
	skill_swipe_queued_offset = 0
	var skill_count := skill_defs.size()
	if skill_count <= 0: return false
	offset = offset % skill_count
	if offset == 0: return false
	if not host._onboarding_runtime()._swipe_offset_accessible(offset): return false
	if _adjacent_pages().enabled() and _adjacent_pages().has_page(offset):
		_navigate_skill_page(offset, skill_swipe_drag_offset_x)
		return true
	_force_skill_swipe_cover_opaque_cream()
	_skill_swipe_activity_surface()._ensure_skill_swipe_preview_page_cached(offset)
	_navigate_skill_page(offset, signi(offset) * _skill_swipe_page_span())
	return true


func _mount_swipe_preview_as_skill_detail(preview_page: Control, preview_state: Dictionary) -> void:
	var skill_id := str(preview_state.get("skill_id", selected_skill_id))
	host._settings_surface()._clear_settings_page_control_refs()
	host._navigation_shell()._reset_page_control_refs()
	var frame := Control.new()
	skill_swipe_frame = frame
	frame.clip_contents = false
	var frame_width := _skill_content_width()
	_apply_skill_column_layout(frame, frame_width, skill_swipe_gap_render_offset_x)
	skills_content.add_child(frame)
	skill_swipe_page = preview_page
	if preview_page.get_parent() != null:
		preview_page.reparent(frame)
	else:
		frame.add_child(preview_page)
	_normalize_skill_detail_page_layout(preview_page)
	preview_page.z_index = 20
	preview_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_xp_label = preview_state.get("xp_label") as Label
	detail_xp_bar = preview_state.get("xp_bar") as CleanProgressBar
	detail_regen_circle = preview_state.get("regen_circle") as RegenCircle
	detail_fish_circle = preview_state.get("fish_circle") as FishCircle
	detail_auto_eat_fish_button = preview_state.get("auto_eat_fish_button") as TextureButton
	detail_header_body = preview_state.get("header_body") as Control
	_ensure_promoted_swipe_header_gauge(preview_page, preview_state, skill_id)
	var preview_scroll := preview_state.get("actions_scroll") as MobileScrollContainer
	if is_instance_valid(preview_scroll):
		_skill_detail_surface()._ensure_skill_detail_actions_clip_wrapper(preview_page, preview_scroll, frame_width)
		detail_actions_scroll = preview_scroll
		preview_scroll.visible = true
		preview_scroll.modulate = Color.WHITE
	_skill_swipe_activity_surface()._show_mounted_swipe_preview_modules(preview_page, preview_state)
	_wire_mounted_swipe_preview_detail(preview_state)
	_skill_detail_surface()._add_skill_detail_shadow_overlay(_skill_detail_surface()._skill_detail_shadow_top_y())
	if bool(preview_state.get("proxy_handoff", false)) and not (preview_state.get("action_cards", []) as Array).is_empty():
		_skill_detail_surface().detail_lazy_plan.clear()
		_skill_detail_surface().detail_lazy_last_scroll = -1.0
		_skill_detail_surface().detail_lazy_mounted_this_frame = false
		_promote_swipe_preview_to_interactive(preview_state)
		skill_swipe_pending_full_finalize = false
		skill_swipe_pending_preview_state = {}
		_skill_detail_surface()._schedule_proxy_skill_detail_full_refresh(skill_id)
		_consume_queued_skill_swipe_navigation()
		return
	skill_swipe_pending_full_finalize = true
	skill_swipe_pending_preview_state = preview_state
	_hold_skill_swipe_cover_for_pending_finalize()


func _wire_mounted_swipe_preview_detail(_preview_state: Dictionary) -> void:
	_skill_detail_surface().detail_lazy_stack = _skill_detail_surface()._detail_actions_stack() as VBoxContainer
	_skill_detail_surface().detail_rendered_action_ids.clear()
	detail_action_card_nodes.clear()
	if is_instance_valid(skill_swipe_page):
		skill_swipe_page.mouse_filter = Control.MOUSE_FILTER_PASS
	if is_instance_valid(skill_swipe_frame):
		skill_swipe_frame.mouse_filter = Control.MOUSE_FILTER_PASS
	if is_instance_valid(detail_actions_scroll):
		detail_actions_scroll.mouse_filter = Control.MOUSE_FILTER_PASS


func _ensure_promoted_swipe_header_gauge(preview_page: Control, preview_state: Dictionary, skill_id: String) -> void:
	if not is_instance_valid(preview_page): return
	var gauge_parent := _swipe_preview_header_gauge_parent(preview_state, preview_page)
	if not is_instance_valid(gauge_parent): return
	if host._fishing_rework_active_for_skill(skill_id):
		if is_instance_valid(detail_fish_circle):
			preview_state["fish_circle"] = detail_fish_circle
			return
		_clear_swipe_preview_header_gauge_slot(gauge_parent)
		detail_regen_circle = null
		detail_regen_circle_host = null
		detail_regen_circle_fade_group = null
		detail_auto_eat_fish_button = null
		host._skill_detail_surface()._attach_fish_gauge(gauge_parent, skill_id)
		preview_state["fish_circle"] = detail_fish_circle
		return
	if is_instance_valid(detail_regen_circle):
		var existing_toggle := preview_state.get("auto_eat_fish_button") as TextureButton
		if is_instance_valid(existing_toggle):
			detail_auto_eat_fish_button = existing_toggle
			detail_auto_eat_fish_button.set_meta("auto_eat_skill_id", skill_id)
			preview_state["regen_circle"] = detail_regen_circle
			host._fishing_ui_surface()._sync_auto_eat_fish_toggle_button(detail_auto_eat_fish_button)
			return
	_clear_swipe_preview_header_gauge_slot(gauge_parent)
	detail_fish_circle = null
	host._skill_detail_surface()._attach_stamina_gauge(gauge_parent, skill_id)
	preview_state["regen_circle"] = detail_regen_circle
	preview_state["regen_circle_host"] = detail_regen_circle_host
	preview_state["regen_circle_fade_group"] = detail_regen_circle_fade_group
	preview_state["auto_eat_fish_button"] = detail_auto_eat_fish_button
	detail_regen_circle.sync_for_skill(host, skill_id, true)


func _swipe_preview_header_gauge_parent(preview_state: Dictionary, preview_page: Control) -> Control:
	var regen_circle := preview_state.get("regen_circle") as Control
	if is_instance_valid(regen_circle):
		return regen_circle.get_parent() as Control
	var fish_circle := preview_state.get("fish_circle") as Control
	if is_instance_valid(fish_circle):
		return fish_circle.get_parent() as Control
	var header_body := preview_state.get("header_body") as Control
	if not is_instance_valid(header_body):
		header_body = _find_swipe_preview_header_body(preview_page)
	if not is_instance_valid(header_body): return null
	var row := _find_first_descendant_of_class(header_body, "HBoxContainer") as HBoxContainer
	if not is_instance_valid(row) or row.get_child_count() <= 0: return null
	return row


func _find_swipe_preview_header_body(preview_page: Control) -> Control:
	if not is_instance_valid(preview_page) or preview_page.get_child_count() <= 0: return null
	var header := preview_page.get_child(0) as Control
	if not is_instance_valid(header) or header.get_child_count() <= 0: return null
	return header.get_child(0) as Control


func _find_first_descendant_of_class(root: Control, target_class_name: String) -> Control:
	if not is_instance_valid(root): return null
	for child in root.get_children():
		var control := child as Control
		if control == null: continue
		if control.get_class() == target_class_name: return control
		var nested := _find_first_descendant_of_class(control, target_class_name)
		if nested != null: return nested
	return null


func _clear_swipe_preview_header_gauge_slot(gauge_parent: Control) -> void:
	if not is_instance_valid(gauge_parent): return
	for child in gauge_parent.get_children():
		if child is Control and bool((child as Control).size_flags_horizontal & Control.SIZE_EXPAND):
			continue
		gauge_parent.remove_child(child)
		child.queue_free()


func _schedule_swipe_preview_finalize_after_navigation() -> void:
	if not skill_swipe_pending_full_finalize: return
	_freeze_pending_swipe_preview_stack_under_cover()
	skill_swipe_finalize_schedule_token += 1
	skill_swipe_finalize_target_skill_id = selected_skill_id
	skill_swipe_finalize_ready_process_frame = main_process_frame_index + maxi(1, host.SKILL_SWIPE_FINALIZE_SETTLE_FRAMES)
	if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_FINALIZE") == "1":
		print("SWIPE_FINALIZE_TRACE schedule frame=%s ready=%s target=%s pending=%s anim=%s tracking=%s" % [
			str(main_process_frame_index),
			str(skill_swipe_finalize_ready_process_frame),
			skill_swipe_finalize_target_skill_id,
			str(skill_swipe_pending_full_finalize),
			str(skill_swipe_animating),
			str(skill_swipe_tracking)
		])


func _freeze_pending_swipe_preview_stack_under_cover() -> void:
	if not is_instance_valid(skill_swipe_handoff_cover): return
	var preview_page := skill_swipe_page
	if not is_instance_valid(preview_page): return
	var stack := _skill_swipe_activity_surface()._find_skill_preview_stack(preview_page) as Control
	if not is_instance_valid(stack): return
	stack.visible = false
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process_pending_swipe_preview_finalize() -> void:
	if not skill_swipe_pending_full_finalize:
		skill_swipe_finalize_ready_process_frame = -1
		skill_swipe_finalize_target_skill_id = ""
		return
	if skill_swipe_finalize_ready_process_frame < 0: return
	if current_screen != "skill" or selected_skill_id != skill_swipe_finalize_target_skill_id:
		if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_FINALIZE") == "1":
			print("SWIPE_FINALIZE_TRACE cancel=mismatch frame=%s screen=%s selected=%s target=%s" % [
				str(main_process_frame_index),
				current_screen,
				selected_skill_id,
				skill_swipe_finalize_target_skill_id
			])
		skill_swipe_finalize_ready_process_frame = -1
		skill_swipe_finalize_target_skill_id = ""
		return
	if skill_swipe_tracking:
		if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_FINALIZE") == "1":
			print("SWIPE_FINALIZE_TRACE wait=tracking frame=%s ready=%s target=%s anim=%s tracking=%s" % [
				str(main_process_frame_index),
				str(skill_swipe_finalize_ready_process_frame),
				skill_swipe_finalize_target_skill_id,
				str(skill_swipe_animating),
				str(skill_swipe_tracking)
			])
		skill_swipe_finalize_ready_process_frame = main_process_frame_index + maxi(1, host.SKILL_SWIPE_FINALIZE_SETTLE_FRAMES)
		return
	if main_process_frame_index < skill_swipe_finalize_ready_process_frame:
		if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_FINALIZE") == "1":
			print("SWIPE_FINALIZE_TRACE wait=settle frame=%s ready=%s target=%s" % [
				str(main_process_frame_index),
				str(skill_swipe_finalize_ready_process_frame),
				skill_swipe_finalize_target_skill_id
			])
		return
	var target_skill_id := skill_swipe_finalize_target_skill_id
	if OS.get_environment("IDLE_ELITE_TRACE_SWIPE_FINALIZE") == "1":
		print("SWIPE_FINALIZE_TRACE finalize frame=%s target=%s" % [str(main_process_frame_index), target_skill_id])
	skill_swipe_finalize_ready_process_frame = -1
	skill_swipe_finalize_target_skill_id = ""
	_finalize_swipe_preview_to_full_detail(target_skill_id)


func _preview_actions_scroll_vertical(preview_state: Dictionary) -> int:
	var scroll := preview_state.get("actions_scroll") as ScrollContainer
	if not is_instance_valid(scroll): return -1
	return scroll.scroll_vertical


func _incoming_swipe_preview_usable(incoming_preview: Dictionary) -> bool:
	var preview_page := incoming_preview.get("page") as Control
	var preview_state := incoming_preview.get("state", {}) as Dictionary
	if not is_instance_valid(preview_page): return false
	var scroll := preview_state.get("actions_scroll") as Control
	if not is_instance_valid(scroll):
		scroll = _skill_swipe_activity_surface()._find_skill_preview_actions_scroll(preview_page)
	if not is_instance_valid(scroll): return false
	var cards := preview_state.get("action_cards", []) as Array
	if not cards.is_empty(): return true
	# Light preview cards are only a visual handoff. Promoting them to the live
	# page makes the modules appear briefly, then disappear when finalize swaps
	# them for real lazy slots.
	return _skill_swipe_handoff_cover_is_opaque_cream_transition()


func _skill_detail_stack_has_visible_modules(stack: Control) -> bool:
	if not is_instance_valid(stack): return false
	for child in stack.get_children():
		var control := child as Control
		if _skill_detail_surface()._detail_stack_child_is_module_content(control): return true
	return false


func _skill_detail_visible_module_stats() -> Dictionary:
	var stats := {
		"scroll_area": 0.0,
		"visible_modules": 0,
		"visible_module_area": 0.0,
		"action_stat_boxes": 0,
		"visible_action_stat_boxes": 0,
		"fishing_method_tiles": 0,
		"visible_fishing_method_tiles": 0,
		"freshly_mounted_modules": 0,
	}
	if not is_instance_valid(detail_actions_scroll): return stats
	if not detail_actions_scroll.visible or not detail_actions_scroll.is_visible_in_tree():
		return stats
	var scroll_rect := detail_actions_scroll.get_global_rect()
	stats["scroll_area"] = maxf(0.0, scroll_rect.size.x) * maxf(0.0, scroll_rect.size.y)
	if scroll_rect.size.x <= 1.0 or scroll_rect.size.y <= 1.0: return stats
	var visible_rect := Rect2(Vector2.ZERO, _current_canvas_size())
	var viewport_rect := scroll_rect.intersection(visible_rect)
	if viewport_rect.size.x <= 1.0 or viewport_rect.size.y <= 1.0: return stats
	var stack := _skill_detail_surface()._detail_actions_stack() as Control
	if not is_instance_valid(stack): return stats
	for raw_child in stack.get_children():
		var child := raw_child as Control
		if child == null or not _skill_detail_surface()._detail_stack_child_is_module_content(child):
			continue
		var intersection := child.get_global_rect().intersection(viewport_rect)
		var area := maxf(0.0, intersection.size.x) * maxf(0.0, intersection.size.y)
		if area <= 1.0: continue
		stats["visible_modules"] = int(stats["visible_modules"]) + 1
		stats["visible_module_area"] = float(stats["visible_module_area"]) + area
		if not _detail_lazy_visible_module_mount_frames_settled(child):
			stats["freshly_mounted_modules"] = int(stats["freshly_mounted_modules"]) + 1
		var stat_boxes := _action_stat_box_visibility_stats(child, viewport_rect)
		stats["action_stat_boxes"] = int(stats["action_stat_boxes"]) + int(stat_boxes.get("total", 0))
		stats["visible_action_stat_boxes"] = int(stats["visible_action_stat_boxes"]) + int(stat_boxes.get("visible", 0))
		var fishing_tiles := _marked_control_visibility_stats(child, viewport_rect, "fishing_area_method_ready_marker")
		stats["fishing_method_tiles"] = int(stats["fishing_method_tiles"]) + int(fishing_tiles.get("total", 0))
		stats["visible_fishing_method_tiles"] = int(stats["visible_fishing_method_tiles"]) + int(fishing_tiles.get("visible", 0))
	return stats


func _mark_detail_lazy_module_mounted(control: Control) -> void:
	if not is_instance_valid(control): return
	control.set_meta("detail_lazy_mounted_process_frame", Engine.get_process_frames())


func _detail_lazy_visible_module_mount_frames_settled(control: Control) -> bool:
	return _detail_lazy_control_mount_frames_settled(control, Engine.get_process_frames())


func _detail_lazy_control_mount_frames_settled(control: Control, current_process_frame: int) -> bool:
	if not is_instance_valid(control): return true
	if control.has_meta("detail_lazy_mounted_process_frame"):
		var mounted_process_frame := int(control.get_meta("detail_lazy_mounted_process_frame"))
		if current_process_frame - mounted_process_frame < 2: return false
	for raw_child in control.get_children():
		var child := raw_child as Control
		if child != null and not _detail_lazy_control_mount_frames_settled(child, current_process_frame):
			return false
	return true


func _marked_control_visibility_stats(control: Control, viewport_rect: Rect2, marker_name: String) -> Dictionary:
	var stats := {"total": 0, "visible": 0}
	_collect_marked_control_visibility_stats(control, viewport_rect, marker_name, stats)
	return stats


func _collect_marked_control_visibility_stats(control: Control, viewport_rect: Rect2, marker_name: String, stats: Dictionary) -> void:
	if not is_instance_valid(control): return
	if bool(control.get_meta(marker_name, false)):
		stats["total"] = int(stats.get("total", 0)) + 1
		if _control_rect_intersects_viewport(control, viewport_rect):
			stats["visible"] = int(stats.get("visible", 0)) + 1
	for raw_child in control.get_children():
		var child := raw_child as Control
		if child != null:
			_collect_marked_control_visibility_stats(child, viewport_rect, marker_name, stats)


func _action_stat_box_visibility_stats(control: Control, viewport_rect: Rect2) -> Dictionary:
	var stats := {"total": 0, "visible": 0}
	_collect_action_stat_box_visibility_stats(control, viewport_rect, stats)
	return stats


func _collect_action_stat_box_visibility_stats(control: Control, viewport_rect: Rect2, stats: Dictionary) -> void:
	if not is_instance_valid(control): return
	if bool(control.get_meta("action_stat_box", false)):
		stats["total"] = int(stats.get("total", 0)) + 1
		if _control_rect_intersects_viewport(control, viewport_rect):
			stats["visible"] = int(stats.get("visible", 0)) + 1
	for raw_child in control.get_children():
		var child := raw_child as Control
		if child != null:
			_collect_action_stat_box_visibility_stats(child, viewport_rect, stats)


func _skill_detail_stack_is_presentable(stack: Control) -> bool:
	if not is_instance_valid(stack): return false
	if not stack.visible or not stack.is_visible_in_tree() or stack.modulate.a <= 0.01:
		return false
	return _skill_detail_stack_has_visible_modules(stack)


func _control_rect_intersects_viewport(control: Control, viewport_rect: Rect2) -> bool:
	if not is_instance_valid(control): return false
	if not control.visible or control.is_queued_for_deletion() or control.modulate.a <= 0.01:
		return false
	var rect := control.get_global_rect()
	if rect.size.x <= 1.0 or rect.size.y <= 1.0: return false
	return rect.intersects(viewport_rect)


func _control_tree_has_lazy_placeholder(control: Control) -> bool:
	if not is_instance_valid(control): return false
	if bool(control.get_meta("detail_lazy_placeholder", false)): return true
	for raw_child in control.get_children():
		var child := raw_child as Control
		if child != null and _control_tree_has_lazy_placeholder(child): return true
	return false


func _skill_detail_has_visible_lazy_placeholders() -> bool:
	if not is_instance_valid(detail_actions_scroll): return false
	var stack := _skill_detail_surface()._detail_actions_stack() as Control
	if not is_instance_valid(stack): return false
	var viewport_rect := detail_actions_scroll.get_global_rect()
	for raw_child in stack.get_children():
		var child := raw_child as Control
		if child == null: continue
		if child.name == "DetailActionsTopSpacer" or child.name == "DetailActionsBottomSpacer":
			continue
		if _control_rect_intersects_viewport(child, viewport_rect) and _control_tree_has_lazy_placeholder(child):
			return true
	return false


func _skill_detail_ready_to_reveal_under_cover() -> bool:
	if _skill_swipe_cover_reveal_blocked_by_animation(): return false
	var stack := _skill_detail_surface()._detail_actions_stack() as Control
	if not _skill_detail_stack_is_presentable(stack): return false
	var stats := _skill_detail_visible_module_stats()
	if float(stats.get("scroll_area", 0.0)) < 100000.0: return false
	if int(stats.get("visible_modules", 0)) <= 0: return false
	if float(stats.get("visible_module_area", 0.0)) < 50000.0: return false
	if int(stats.get("freshly_mounted_modules", 0)) > 0: return false
	var action_stat_box_count := int(stats.get("action_stat_boxes", 0))
	if action_stat_box_count > 0:
		var visible_stat_box_count := int(stats.get("visible_action_stat_boxes", 0))
		if visible_stat_box_count < mini(2, action_stat_box_count): return false
	var fishing_tile_count := int(stats.get("fishing_method_tiles", 0))
	if fishing_tile_count > 0 and int(stats.get("visible_fishing_method_tiles", 0)) <= 0:
		return false
	return not _skill_detail_has_visible_lazy_placeholders()


func _skill_swipe_cover_reveal_blocked_by_animation() -> bool:
	if current_screen != "skill" or not skill_swipe_animating or skill_swipe_animation_mode.is_empty():
		return false
	var cover := skill_swipe_handoff_cover
	if (
		cover != null
		and is_instance_valid(cover)
		and skill_swipe_animation_mode == "entry"
		and bool(cover.get_meta("swipe_gap_entry_reveal_allowed", false))
	):
		return false
	return true


func _force_skill_detail_reveal_mount_under_cover() -> void:
	if current_screen != "skill": return
	if is_instance_valid(detail_actions_scroll):
		var stats := _skill_detail_visible_module_stats()
		if (
			float(stats.get("scroll_area", 0.0)) >= 100000.0
			and int(stats.get("visible_modules", 0)) <= 0
		):
			detail_actions_scroll.drag_scroll_position = 0.0
			detail_actions_scroll.scroll_vertical = 0
	if _skill_detail_surface().detail_lazy_plan.size() > 0:
		var cover := skill_swipe_handoff_cover
		var throttle_by_frame := _skill_swipe_handoff_cover_is_opaque_cream_transition()
		var process_frame := Engine.get_process_frames()
		if (
			throttle_by_frame
			and cover != null
			and is_instance_valid(cover)
			and int(cover.get_meta("swipe_cover_last_lazy_mount_process_frame", -1)) == process_frame
		):
			_skill_detail_surface()._sync_detail_actions_scroll_limit()
			_ensure_finalized_skill_detail_presentable(selected_skill_id)
			return
		var mounted: int = _skill_detail_surface()._sync_detail_lazy_visible_cards(true, _skill_detail_surface().DETAIL_LAZY_MOUNT_BUDGET_PER_FRAME)
		if mounted <= 0 and not _skill_detail_stack_is_presentable(_skill_detail_surface()._detail_actions_stack() as Control):
			mounted = _skill_detail_surface()._sync_detail_lazy_next_cards(true, _skill_detail_surface().DETAIL_LAZY_MOUNT_BUDGET_PER_FRAME)
		if throttle_by_frame and mounted > 0 and cover != null and is_instance_valid(cover):
			cover.set_meta("swipe_cover_last_lazy_mount_process_frame", process_frame)
	_skill_detail_surface()._sync_detail_actions_scroll_limit()
	_ensure_finalized_skill_detail_presentable(selected_skill_id)


func _ensure_finalized_skill_detail_presentable(target_skill_id: String) -> bool:
	if current_screen != "skill" or selected_skill_id != target_skill_id: return false
	if is_instance_valid(skill_swipe_page):
		skill_swipe_page.visible = true
		skill_swipe_page.modulate = Color.WHITE
	if is_instance_valid(detail_actions_scroll):
		detail_actions_scroll.visible = true
		detail_actions_scroll.modulate = Color.WHITE
	var stack := _skill_detail_surface()._detail_actions_stack() as VBoxContainer
	if is_instance_valid(stack):
		stack.visible = true
		stack.modulate = Color.WHITE
		_skill_detail_surface().detail_lazy_stack = stack
	if _skill_detail_stack_is_presentable(stack): return true
	if host._skill_detail_surface()._repair_blank_detail_lazy_stack():
		stack = _skill_detail_surface()._detail_actions_stack() as VBoxContainer
		if is_instance_valid(stack):
			stack.visible = true
			stack.modulate = Color.WHITE
		return _skill_detail_stack_is_presentable(stack)
	return false


func _discard_incoming_swipe_preview(incoming_preview: Dictionary) -> void:
	var preview_state := incoming_preview.get("state", {}) as Dictionary
	var skill_id := str(preview_state.get("skill_id", ""))
	_skill_swipe_activity_surface()._move_swipe_preview_real_card_cache_to_global(preview_state)
	_skill_swipe_activity_surface()._free_swipe_preview_real_card_cache(preview_state)
	for raw_card in preview_state.get("action_cards", []) as Array:
		var card := raw_card as Dictionary
		if card.is_empty(): continue
		var heist_id := str(card.get("heist_id", ""))
		if not heist_id.is_empty():
			host._skill_detail_surface()._discard_action_card_key(host._thieving_surface()._thieving_heist_card_key(heist_id))
			continue
		var action := card.get("action", {}) as Dictionary
		var action_id := str(action.get("id", ""))
		if not skill_id.is_empty() and not action_id.is_empty():
			host._skill_detail_surface()._discard_action_card_key(_action_key(skill_id, action_id))
	if skill_id == "thieving":
		for key in action_cards.keys():
			if str(key).begins_with("thieving_heist:"):
				host._skill_detail_surface()._discard_action_card_key(str(key))
	var preview_page := incoming_preview.get("page") as Control
	if is_instance_valid(preview_page):
		preview_page.queue_free()


func _should_promote_incoming_swipe_preview(skill_id: String) -> bool:
	return not skill_id.is_empty()


func _prepare_full_rendered_swipe_target_for_cover_clear(target_skill_id: String) -> void:
	if current_screen != "skill" or selected_skill_id != target_skill_id: return
	if _skill_detail_surface().detail_lazy_plan.is_empty() or _skill_detail_surface().detail_lazy_stack == null or not is_instance_valid(_skill_detail_surface().detail_lazy_stack):
		return
	_ensure_finalized_skill_detail_presentable(target_skill_id)


func _rebuild_skill_detail_after_preview(restore_detail_scroll := -1) -> void:
	if skills_content == null: return
	var target_skill_id := selected_skill_id
	var target_key: String = host._navigation_shell()._skill_detail_cache_key(target_skill_id)
	skill_swipe_pending_full_finalize = false
	skill_swipe_pending_preview_state = {}
	skill_swipe_finalize_ready_process_frame = -1
	skill_swipe_finalize_target_skill_id = ""
	skill_swipe_lazy_finalize_token += 1
	skill_swipe_finalized_lazy_mount_pending = false
	call_deferred("_rebuild_skill_detail_after_preview_deferred", restore_detail_scroll, target_skill_id, target_key)


func _rebuild_skill_detail_after_preview_deferred(restore_detail_scroll: int, target_skill_id: String, target_key: String) -> void:
	if current_screen != "skill" or selected_skill_id != target_skill_id or skills_content == null:
		return
	host._app_lifecycle_runtime()._kill_transient_tweens_in_subtree(skills_content)
	_skill_swipe_activity_surface()._clear_skill_swipe_preview()
	skill_swipe_frame = null
	skill_swipe_page = null
	host._navigation_shell()._reset_page_control_refs()
	host._navigation_shell()._clear_skills_content_orphans()
	await _skill_detail_surface()._render_skill_detail(false, restore_detail_scroll)
	if current_screen != "skill" or selected_skill_id != target_skill_id: return
	_normalize_skill_detail_page_layout()
	host._navigation_shell()._finish_render_screen_transition(target_key)
	_fade_clear_skill_swipe_rebuild_cover()
	call_deferred("_apply_pending_swipe_resume_scroll", target_skill_id)


func _skill_swipe_install_target_page(target_key: String, incoming_preview: Dictionary = {}):
	_skill_detail_surface()._cancel_detail_lazy_settle_warm_mount()
	skill_swipe_finalize_schedule_token += 1
	skill_swipe_finalize_ready_process_frame = -1
	skill_swipe_finalize_target_skill_id = ""
	skill_swipe_pending_full_finalize = false
	skill_swipe_pending_preview_state = {}
	skill_swipe_finalized_lazy_mount_pending = false
	_skill_detail_surface()._hold_skill_detail_layout_refresh_after_navigation()
	host._clear_page_transient_input_state()
	host._navigation_shell()._prepare_skills_page_transition(target_key)
	skill_swipe_drag_offset_x = skill_swipe_gap_render_offset_x
	if (
		not incoming_preview.is_empty()
		and _incoming_swipe_preview_usable(incoming_preview)
		and _should_promote_incoming_swipe_preview(selected_skill_id)
	):
		var preview_page := incoming_preview.get("page") as Control
		var preview_state := incoming_preview.get("state", {}) as Dictionary
		host._settings_surface()._clear_settings_page_control_refs()
		host._app_lifecycle_runtime()._kill_transient_tweens_in_subtree(skills_content)
		_skill_swipe_activity_surface()._clear_skill_swipe_preview()
		skill_swipe_frame = null
		skill_swipe_page = null
		host._navigation_shell()._reset_page_control_refs()
		host._navigation_shell()._clear_skills_content_orphans()
		_mount_swipe_preview_as_skill_detail(preview_page, preview_state)
		_promote_swipe_preview_to_interactive(preview_state)
		host._navigation_shell()._finish_render_screen_transition(target_key)
		return
	if not incoming_preview.is_empty():
		_discard_incoming_swipe_preview(incoming_preview)
	host._settings_surface()._clear_settings_page_control_refs()
	host._app_lifecycle_runtime()._kill_transient_tweens_in_subtree(skills_content)
	host._navigation_shell()._apply_skills_content_layout_for_screen()
	_skill_swipe_activity_surface()._clear_skill_swipe_preview()
	skill_swipe_frame = null
	skill_swipe_page = null
	host._navigation_shell()._reset_page_control_refs()
	host._navigation_shell()._clear_skills_content_orphans()
	var defer_initial_mount := _skill_swipe_handoff_cover_is_opaque_cream_transition()
	var target_skill_id := selected_skill_id
	skill_swipe_defer_initial_lazy_mount = defer_initial_mount
	await _skill_detail_surface()._render_skill_detail(false, -1)
	if defer_initial_mount:
		await host.get_tree().process_frame
		if current_screen != "skill" or selected_skill_id != target_skill_id:
			# Left set, this flag holds back background work until the next swipe.
			skill_swipe_defer_initial_lazy_mount = false
			return
	_normalize_skill_detail_page_layout()
	if defer_initial_mount:
		_force_skill_detail_reveal_mount_under_cover()
	else:
		_prepare_full_rendered_swipe_target_for_cover_clear(selected_skill_id)
	host._navigation_shell()._finish_render_screen_transition(target_key)
	skill_swipe_defer_initial_lazy_mount = false


func _complete_skill_swipe_navigation() -> void:
	_request_swipe_resume_scroll()
	skill_swipe_animating = false
	skill_swipe_animation_mode = ""
	skill_swipe_drag_offset_x = 0.0
	_reset_skill_swipe_entry_positions()
	_ensure_skill_swipe_frame_centered()
	if is_instance_valid(skill_swipe_handoff_cover):
		if skill_swipe_pending_full_finalize:
			skill_swipe_outgoing_cover_active = true
		else:
			_fade_clear_skill_swipe_cover(host.SKILL_SWIPE_REBUILD_COVER_FADE_SECONDS)
	if current_screen == "skill":
		host._navigation_shell()._fade_skill_page_switch_modules(true, host.SKILL_SWIPE_PAGE_SWITCH_FADE_IN_SECONDS)
		host._navigation_shell()._fade_skill_swipe_module_utility_row(true, host.SKILL_SWIPE_MODULE_UTILITY_FADE_IN_SECONDS)
		_skill_swipe_activity_surface()._fade_skill_shelf_backgrounds(true)
		_skill_detail_surface().call_deferred("_queue_detail_lazy_settle_warm_mount", selected_skill_id)
		_schedule_swipe_preview_finalize_after_navigation()
		if not skill_swipe_pending_full_finalize:
			call_deferred("_apply_pending_swipe_resume_scroll", selected_skill_id)
			call_deferred("_consume_queued_skill_swipe_navigation")
		if selected_skill_id != host.TUTORIAL_STARTER_SKILL_ID:
			host._tutorial_overlay_surface()._fade_tip_group("skill_swipe_tip_notes", false, true)
			host._onboarding_runtime()._mark_skill_swipe_tip_seen()


func _skill_detail_ready_for_gap_entry() -> bool:
	var stack := _skill_detail_surface()._detail_actions_stack() as Control
	if not _skill_detail_stack_is_presentable(stack): return false
	return not _skill_detail_has_visible_lazy_placeholders()


func _wait_for_skill_swipe_gap_entry_ready(target_skill_id: String) -> void:
	if target_skill_id.is_empty(): return
	for _i in range(host.SKILL_SWIPE_GAP_READY_WAIT_FRAMES):
		if current_screen != "skill" or selected_skill_id != target_skill_id: return
		_force_skill_detail_reveal_mount_under_cover()
		if _skill_detail_ready_for_gap_entry(): return
		await host.get_tree().process_frame
	if current_screen == "skill" and selected_skill_id == target_skill_id:
		_force_skill_detail_reveal_mount_under_cover()


func _begin_skill_swipe_incoming_entry(start_x: float) -> void:
	_kill_skill_swipe_tween()
	skill_swipe_animating = true
	skill_swipe_animation_mode = "entry"
	_apply_skill_swipe_drag_offset(start_x)
	skill_swipe_tween = host.create_tween()
	skill_swipe_tween.tween_method(
		_apply_skill_swipe_drag_offset,
		start_x,
		0.0,
		host.SKILL_SWIPE_SETTLE_SECONDS
	).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	skill_swipe_tween.finished.connect(_complete_skill_swipe_navigation)


func _finalize_swipe_preview_to_full_detail(target_skill_id := "") -> void:
	if not skill_swipe_pending_full_finalize: return
	if not target_skill_id.is_empty() and selected_skill_id != target_skill_id: return
	skill_swipe_finalize_ready_process_frame = -1
	skill_swipe_finalize_target_skill_id = ""
	var preview_state := skill_swipe_pending_preview_state
	skill_swipe_pending_preview_state = {}
	var preserve_scroll := _preview_actions_scroll_vertical(preview_state)
	_skill_detail_surface()._hold_skill_detail_layout_refresh_after_navigation()
	skill_swipe_lazy_finalize_token += 1
	var token := skill_swipe_lazy_finalize_token
	_skill_detail_surface().call_deferred("_finalize_swipe_preview_to_lazy_detail", preview_state, preserve_scroll, selected_skill_id, token)


func _promote_swipe_preview_to_interactive(preview_state: Dictionary) -> void:
	var skill_id := str(preview_state.get("skill_id", selected_skill_id))
	if host._fishing_rework_active_for_skill(skill_id):
		_promote_fishing_swipe_preview(preview_state)
	else:
		for raw_card in preview_state.get("action_cards", []) as Array:
			var card := raw_card as Dictionary
			if card.is_empty(): continue
			var heist_id := str(card.get("heist_id", ""))
			if not heist_id.is_empty():
				_promote_heist_swipe_preview_card(card, heist_id)
				continue
			if bool(card.get("passive", false)):
				_promote_passive_swipe_preview_card(card, skill_id)
				continue
			var action := card.get("action", {}) as Dictionary
			var action_id := str(action.get("id", card.get("action_id", "")))
			if action.is_empty() or action_id.is_empty(): continue
			_promote_action_swipe_preview_card(card, skill_id, action_id, action)
	if is_instance_valid(detail_header_body):
		host._tutorial_overlay_surface()._apply_onboarding_fight_header_visibility()
	if is_instance_valid(detail_actions_scroll):
		var actions_clip: Control = _skill_detail_surface()._ensure_skill_detail_actions_clip_wrapper(skill_swipe_page, detail_actions_scroll, _skill_content_width())
		if not is_instance_valid(actions_clip):
			actions_clip = detail_actions_scroll.get_parent() as Control
		if is_instance_valid(actions_clip):
			_skill_detail_surface()._build_detail_jump_arrows(actions_clip)
	if is_instance_valid(skill_swipe_page):
		skill_swipe_page.mouse_filter = Control.MOUSE_FILTER_PASS


func _promote_action_swipe_preview_card(card: Dictionary, skill_id: String, action_id: String, action: Dictionary) -> void:
	if bool(card.get("swipe_promoted", false)): return
	card["swipe_promoted"] = true
	var card_root := card.get("root") as Control
	var pop_card := card.get("pop") as Control
	if is_instance_valid(card_root):
		card_root.mouse_filter = Control.MOUSE_FILTER_PASS
	if is_instance_valid(pop_card):
		pop_card.mouse_filter = Control.MOUSE_FILTER_PASS
	_attach_swipe_preview_activity_button(card, skill_id, action_id, pop_card)
	card["action_id"] = action_id
	card["action"] = action
	card["preview_only"] = false
	host._skill_detail_surface()._register_action_card(_action_key(skill_id, action_id), card)
	if not bool(card.get("swipe_proxy", false)):
		host._skill_detail_surface()._detail_lazy_finalize_action_card(card, skill_id, action, action_id)
	detail_action_card_nodes[action_id] = card_root
	if not _skill_detail_surface().detail_rendered_action_ids.has(action_id):
		_skill_detail_surface().detail_rendered_action_ids.append(action_id)


func _promote_heist_swipe_preview_card(card: Dictionary, heist_id: String) -> void:
	if bool(card.get("swipe_promoted", false)): return
	card["swipe_promoted"] = true
	card["preview_only"] = false
	host._skill_detail_surface()._register_action_card(host._thieving_surface()._thieving_heist_card_key(heist_id), card)
	var heist_root := card.get("root") as Control
	if is_instance_valid(heist_root):
		heist_root.mouse_filter = Control.MOUSE_FILTER_PASS
		var button := card.get("button") as Button
		if is_instance_valid(button):
			button.mouse_filter = Control.MOUSE_FILTER_STOP
		detail_action_card_nodes["heist:%s" % heist_id] = heist_root
	var track_id := "heist:%s" % heist_id
	if not _skill_detail_surface().detail_rendered_action_ids.has(track_id):
		_skill_detail_surface().detail_rendered_action_ids.append(track_id)


func _attach_swipe_preview_activity_button(card: Dictionary, skill_id: String, action_id: String, pop_card: Control) -> void:
	# Passive modules own their controls; a full-card activity button intercepts them.
	if bool(card.get("passive", false)): return
	if card.get("button") != null:
		var existing := card.get("button") as Button
		if is_instance_valid(existing):
			existing.mouse_filter = Control.MOUSE_FILTER_STOP
		return
	var button := Button.new()
	button.text = ""
	button.focus_mode = Control.FOCUS_NONE
	button.flat = true
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.set_anchors_preset(Control.PRESET_FULL_RECT)
	button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.z_index = 218
	button.gui_input.connect(_skill_swipe_activity_surface()._on_action_card_input.bind(skill_id, action_id, button))
	pop_card.add_child(button)
	card["button"] = button


func _promote_passive_swipe_preview_card(card: Dictionary, skill_id: String) -> void:
	if bool(card.get("swipe_promoted", false)): return
	card["swipe_promoted"] = true
	var action := card.get("action", {}) as Dictionary
	var module_id := str(action.get("id", ""))
	if module_id.is_empty(): return
	var card_root := card.get("root") as Control
	var pop_card := card.get("pop") as Control
	if is_instance_valid(card_root):
		card_root.clip_contents = false
		card_root.mouse_filter = Control.MOUSE_FILTER_PASS
	if is_instance_valid(pop_card):
		pop_card.mouse_filter = Control.MOUSE_FILTER_PASS
	var loot := card.get("loot") as Control
	if is_instance_valid(loot):
		loot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var collect_button := card.get("button") as Button
	var firepit_toggle := card.get("toggle") as Button
	if bool(card.get("firepit", false)) and firepit_toggle != null and is_instance_valid(firepit_toggle):
		host._passive_firepit_surface()._connect_firepit_toggle_button(firepit_toggle, module_id)
	if is_instance_valid(collect_button):
		collect_button.mouse_filter = Control.MOUSE_FILTER_STOP
		collect_button.gui_input.connect(host._passive_firepit_surface()._on_passive_module_button_input.bind("collect", module_id, "", null, collect_button))
		collect_button.pressed.connect(host._passive_firepit_surface()._on_passive_collect_pressed.bind(module_id))
	var info_button := card.get("info_button") as Button
	if is_instance_valid(info_button):
		info_button.mouse_filter = Control.MOUSE_FILTER_STOP
		var info_popover := card.get("info_popover") as Control
		if info_popover != null:
			info_button.gui_input.connect(host._passive_firepit_surface()._on_passive_module_button_input.bind("info", module_id, "", info_popover, info_button))
			info_button.pressed.connect(Callable(host._passive_firepit_surface(), "_toggle_passive_info_popover").bind(info_popover))
	var plank_button := card.get("plank") as Button
	if is_instance_valid(plank_button):
		plank_button.mouse_filter = Control.MOUSE_FILTER_STOP
		plank_button.gui_input.connect(host._passive_firepit_surface()._on_passive_module_button_input.bind("plank", module_id, "", null, plank_button))
		plank_button.pressed.connect(host._passive_firepit_surface()._on_passive_plank_pressed.bind(module_id))
	var upgrade_buttons := card.get("upgrade_buttons", {}) as Dictionary
	for stat_type in upgrade_buttons.keys():
		var upgrade := upgrade_buttons.get(stat_type) as Button
		if not is_instance_valid(upgrade): continue
		upgrade.mouse_filter = Control.MOUSE_FILTER_STOP
		upgrade.gui_input.connect(host._passive_firepit_surface()._on_passive_module_button_input.bind("upgrade", module_id, stat_type, null, upgrade))
		upgrade.pressed.connect(host._passive_firepit_surface()._on_passive_upgrade_pressed.bind(module_id, stat_type))
	card["preview_only"] = false
	host._skill_detail_surface()._register_action_card(_action_key(skill_id, module_id), card)
	if not bool(card.get("swipe_proxy", false)):
		host._passive_firepit_surface()._update_passive_card_static_state(card, skill_id, action, host._activity_unlock_runtime()._is_action_unlocked(skill_id, action))
	detail_action_card_nodes[module_id] = card_root
	if not _skill_detail_surface().detail_rendered_action_ids.has(module_id):
		_skill_detail_surface().detail_rendered_action_ids.append(module_id)


func _promote_fishing_swipe_preview(preview_state: Dictionary) -> void:
	var skill_id := "fishing"
	for raw_card in preview_state.get("action_cards", []) as Array:
		var card := raw_card as Dictionary
		if card.is_empty(): continue
		var action := card.get("action", {}) as Dictionary
		var action_id := str(action.get("id", card.get("action_id", "")))
		if bool(card.get("passive", false)) or host._passive_modules_runtime().is_passive_action(action):
			_promote_passive_swipe_preview_card(card, skill_id)
			continue
		if action.is_empty() or action_id.is_empty(): continue
		_promote_action_swipe_preview_card(card, skill_id, action_id, action)
	_skill_detail_surface().detail_rendered_action_ids = host._fishing_ui_surface()._fishing_detail_render_signature()


func _navigate_skill_page(offset: int, entry_x := 0.0) -> void:
	if not host._onboarding_runtime()._swipe_offset_accessible(offset): return
	if offset != 0 and _adjacent_pages().enabled() and _adjacent_pages().has_page(offset):
		_navigate_adjacent_skill_page(offset)
		return
	var current_index := _skill_index(selected_skill_id)
	if current_index < 0: return
	var skill_count := skill_defs.size()
	if skill_count <= 0: return
	host._action_runtime()._cancel_stamina_gauge_boost_for_navigation()
	_collapse_expanded_activity_modules()
	var next_index := (current_index + offset) % skill_count
	if next_index < 0:
		next_index += skill_count
	var next_skill_id := str(skill_defs[next_index]["id"])
	var use_outgoing_animation := absf(entry_x) > 1.0
	var gap_entry_x := float(signi(offset)) * _skill_swipe_page_span() if use_outgoing_animation else 0.0
	var incoming_preview := {}
	if offset != 0:
		incoming_preview = _skill_swipe_activity_surface()._extract_incoming_swipe_preview(offset)
	if offset != 0 and selected_skill_id == host.TUTORIAL_STARTER_SKILL_ID:
		host._onboarding_runtime()._clear_tutorial_gate_latch_only_after_skill_swipe(false)
	var transition_cover := _begin_skill_swipe_outgoing_cover() if use_outgoing_animation else null
	if use_outgoing_animation:
		skill_swipe_animating = true
		skill_swipe_animation_mode = "entry"
		_clear_skill_swipe_content_under_cover()
	selected_skill_id = next_skill_id
	current_screen = "skill"
	var target_key: String = host._navigation_shell()._skill_detail_cache_key(next_skill_id)
	skill_swipe_gap_render_offset_x = gap_entry_x
	await _skill_swipe_install_target_page(target_key, incoming_preview)
	if use_outgoing_animation:
		_apply_skill_swipe_drag_offset(gap_entry_x)
		if is_instance_valid(transition_cover):
			transition_cover.set_meta("swipe_gap_entry_reveal_allowed", true)
	skill_swipe_gap_render_offset_x = 0.0
	host._update_ui(0.0, true)
	if use_outgoing_animation:
		await _wait_for_skill_swipe_gap_entry_ready(next_skill_id)
		_begin_skill_swipe_incoming_entry(gap_entry_x)
		call_deferred("_release_skill_swipe_gap_cover_when_ready", next_skill_id)
	else:
		_reset_skill_swipe_entry_positions()
		_complete_skill_swipe_navigation()


func _release_skill_swipe_gap_cover_when_ready(target_skill_id: String) -> void:
	await _wait_for_skill_swipe_gap_entry_ready(target_skill_id)
	if current_screen != "skill" or selected_skill_id != target_skill_id: return
	var cover := skill_swipe_handoff_cover
	if not is_instance_valid(cover): return
	if not bool(cover.get_meta("swipe_gap_entry_reveal_allowed", false)): return
	_fade_clear_skill_swipe_cover(host.SKILL_SWIPE_REBUILD_COVER_FADE_SECONDS)


func _prepare_adjacent_pages_for_drag(offset := 0) -> void:
	var adjacent := _adjacent_pages()
	if not adjacent.enabled(): return
	if offset != 0:
		adjacent.preferred_offset = offset
	for target_offset in ([offset] if offset != 0 else SkillAdjacentPages.OFFSETS):
		if adjacent.has_page(target_offset) and not adjacent.page_ready(target_offset):
			adjacent.prepare_page_for_drag(target_offset)
	adjacent.refresh_for_drag(offset)


## Swipe commit onto an already-built neighbour: the frame keeps its on-screen
## position, the neighbour becomes the current page without a re-render, and no
## cover, chrome fade or resume scroll runs.
func _navigate_adjacent_skill_page(offset: int) -> void:
	var adjacent := _adjacent_pages()
	adjacent.finish_page_now(offset)
	host._action_runtime()._cancel_stamina_gauge_boost_for_navigation()
	_collapse_expanded_activity_modules()
	_kill_skill_swipe_tween()
	_cancel_skill_swipe_finalize_for_navigation()
	skill_swipe_pending_resume_scroll_skill_id = ""
	var outgoing_skill_id := selected_skill_id
	if outgoing_skill_id == host.TUTORIAL_STARTER_SKILL_ID:
		host._onboarding_runtime()._clear_tutorial_gate_latch_only_after_skill_swipe(false)
	host._reward_feedback_surface()._clear_skill_reward_floats()
	_skill_detail_surface()._cancel_detail_lazy_settle_warm_mount()
	var landed_x: float = adjacent.swap_to(offset, skill_swipe_drag_offset_x)
	current_screen = "skill"
	host._navigation_shell().last_rendered_screen_key = host._navigation_shell()._skill_detail_cache_key(selected_skill_id)
	_skill_detail_surface()._hold_skill_detail_layout_refresh_after_navigation()
	host._clear_page_transient_input_state()
	host._navigation_shell()._set_skill_page_switch_modules_alpha(1.0)
	host._navigation_shell()._fade_skill_swipe_module_utility_row(true, 0.0)
	_fade_skill_shelf_backgrounds(true, 0.0)
	skill_swipe_settle_offset = 0
	if absf(landed_x) <= 1.0:
		_apply_skill_swipe_drag_offset(0.0)
	elif adjacent_swap_hold_position:
		# A finger caught the page mid-settle: it stays where it is and the new
		# drag (or its release) moves it from there.
		_apply_skill_swipe_drag_offset(landed_x)
	else:
		_apply_skill_swipe_drag_offset(landed_x)
		skill_swipe_animating = true
		skill_swipe_animation_mode = "settle"
		var settle_seconds := clampf(host.SKILL_SWIPE_SETTLE_SECONDS * clampf(absf(landed_x) / maxf(1.0, adjacent.stride()), 0.0, 1.0), 0.08, host.SKILL_SWIPE_SETTLE_SECONDS)
		skill_swipe_tween = host.create_tween()
		skill_swipe_tween.tween_method(_apply_skill_swipe_drag_offset, landed_x, 0.0, settle_seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		skill_swipe_tween.finished.connect(_finish_adjacent_skill_swipe_settle)
	host._update_ui(0.0, true)
	Callable(_skill_detail_surface(), "_sync_detail_actions_scroll_limit_deferred").call_deferred()
	_skill_detail_surface().call_deferred("_queue_detail_lazy_settle_warm_mount", selected_skill_id)
	if selected_skill_id != host.TUTORIAL_STARTER_SKILL_ID:
		host._tutorial_overlay_surface()._fade_tip_group("skill_swipe_tip_notes", false, true)
		host._onboarding_runtime()._mark_skill_swipe_tip_seen()
	adjacent.schedule_build()
	if not skill_swipe_animating:
		call_deferred("_consume_queued_skill_swipe_navigation")


func _finish_adjacent_skill_swipe_settle() -> void:
	skill_swipe_tween = null
	skill_swipe_animating = false
	skill_swipe_animation_mode = ""
	_apply_skill_swipe_drag_offset(0.0)
	call_deferred("_consume_queued_skill_swipe_navigation")


func _current_skill_shelf_backgrounds() -> Array:
	var root_node: Node = skill_swipe_page if is_instance_valid(skill_swipe_page) else host.skills_content
	if not is_instance_valid(root_node): return []
	return root_node.find_children("SkillDetailFullBleedShelfBackground", "Control", true, false)


func _skill_swipe_shelf_background_should_start_hidden() -> bool:
	return (
		(
			host.current_screen == "skill"
			and skill_swipe_animating
			and skill_swipe_animation_mode == "entry"
		)
		or host._onboarding_runtime()._tutorial_starter_only_detail_active(host.selected_skill_id)
	)

func _set_skill_shelf_background_alpha(background: Control, alpha: float) -> void:
	if not is_instance_valid(background): return
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(background, alpha > 0.001)
	var next_modulate := background.modulate
	next_modulate.a = clampf(alpha, 0.0, 1.0)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(background, next_modulate)

func _set_skill_shelf_background_alpha_by_id(background_id: int, alpha: float) -> void:
	_set_skill_shelf_background_alpha(host._app_lifecycle_runtime().valid_control_ref(instance_from_id(background_id)), alpha)

func _fade_skill_shelf_backgrounds(visible: bool, seconds := -1.0) -> void:
	if host.desktop_layout.enabled(): return
	if seconds < 0.0:
		seconds = SKILL_SWIPE_SHELF_BACKGROUND_FADE_IN_SECONDS if visible else SKILL_SWIPE_SHELF_BACKGROUND_FADE_OUT_SECONDS
	for raw_background in _current_skill_shelf_backgrounds():
		var background := raw_background as Control
		if not is_instance_valid(background): continue
		host._app_lifecycle_runtime()._kill_meta_tween(background, "skill_swipe_shelf_background_fade_tween")
		var target_alpha := 1.0 if visible else 0.0
		if seconds <= 0.001:
			_set_skill_shelf_background_alpha(background, target_alpha)
			continue
		var tween: Tween = host.create_tween()
		background.set_meta("skill_swipe_shelf_background_fade_tween", tween)
		var background_id := background.get_instance_id()
		tween.tween_method(
			func(alpha: float) -> void:
				_set_skill_shelf_background_alpha_by_id(background_id, alpha),
			background.modulate.a,
			target_alpha,
			seconds
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tween.tween_callback(_finish_skill_shelf_background_fade.bind(background_id))

func _finish_skill_shelf_background_fade(background_id: int) -> void:
	var background: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(background_id))
	if background != null and background.has_meta("skill_swipe_shelf_background_fade_tween"):
		background.remove_meta("skill_swipe_shelf_background_fade_tween")


func _preview_control(value) -> Control:
	if value == null: return null
	if typeof(value) != TYPE_OBJECT or not is_instance_valid(value): return null
	if value is Control:
		return value as Control
	return null

func _find_skill_preview_actions_scroll(preview_page: Control) -> Control:
	if not is_instance_valid(preview_page): return null
	var nested := _find_skill_preview_actions_scroll_in(preview_page)
	if nested != null: return nested
	return null

func _find_skill_preview_actions_scroll_in(control: Control) -> Control:
	if not is_instance_valid(control): return null
	for child in control.get_children():
		if child is ScrollContainer:
			return child as Control
	for child in control.get_children():
		var child_control := child as Control
		if child_control == null: continue
		var nested := _find_skill_preview_actions_scroll_in(child_control)
		if nested != null: return nested
	return null

func _find_skill_preview_stack(preview_page: Control) -> Control:
	var scroll := _find_skill_preview_actions_scroll(preview_page)
	if scroll == null or scroll.get_child_count() <= 0: return null
	return scroll.get_child(0) as Control

func _show_mounted_swipe_preview_modules(preview_page: Control, preview_state: Dictionary) -> void:
	_cancel_skill_swipe_preview_modules_reveal(preview_state)
	var modules_root := preview_state.get("modules_root") as Control
	if is_instance_valid(modules_root):
		modules_root.visible = true
		modules_root.modulate = Color.WHITE
	_cancel_skill_swipe_preview_modules_reveal(preview_state)
	if not is_instance_valid(modules_root):
		modules_root = preview_state.get("actions_scroll") as Control
	if not is_instance_valid(modules_root):
		modules_root = _find_skill_preview_actions_scroll(preview_page)
	if is_instance_valid(modules_root):
		modules_root.visible = true
		modules_root.modulate = Color(1, 1, 1, 1)
	if is_instance_valid(preview_page):
		preview_page.visible = true
		preview_page.modulate = Color.WHITE

func _clear_light_preview_style_cache() -> void:
	light_preview_card_style_cache.clear()

func _update_skill_swipe_preview_state(state: Dictionary, delta: float, instant: bool, update_cards := true) -> void:
	if state == null: return
	var page = state.get("page") as Control
	if not is_instance_valid(page): return
	if not bool(state.get("prewarmed", false)):
		_sync_skill_swipe_preview_scroll_state(state)
	var skill_id = str(state.get("skill_id", ""))
	if skill_id.is_empty(): return
	var xp = SkillState.xp_progress(host.skills, skill_id, SkillState.host_skill_level(host, skill_id))
	var xp_label = state.get("xp_label") as Label
	if xp_label != null:
		xp_label.text = SkillState.level_xp_text(host.skills, skill_id, SkillState.host_skill_level(host, skill_id))
	var xp_bar = state.get("xp_bar") as CleanProgressBar
	if xp_bar != null:
		ThemeStyles.apply_xp_progress_bar_theme(xp_bar, ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE), host.COLOR_INK)
		ThemeStyles.set_progress_bar_value(xp_bar, float(xp["pct"]), delta, instant)
	var fish_circle = state.get("fish_circle")
	if fish_circle != null:
		host._fishing_ui_surface()._set_fish_circle_for_skill(fish_circle, skill_id, instant)
	var regen_circle = state.get("regen_circle")
	if regen_circle != null:
		regen_circle.sync_for_skill(host, skill_id, instant)
	if not update_cards: return
	var preview_cards = state.get("action_cards", []) as Array
	for card in preview_cards:
		var action_card = card as Dictionary
		if action_card == null: continue
		var action = action_card.get("action", {}) as Dictionary
		var action_id = str(action.get("id", ""))
		if action_id.is_empty(): continue
		var unlocked = host._activity_unlock_runtime()._is_action_unlocked(skill_id, action)
		if host._passive_modules_runtime().is_passive_action(action):
			host._passive_firepit_surface()._update_passive_card_static_state(action_card, skill_id, action, unlocked)
			continue
		var running = host.running_skill_id == skill_id and host.running_action_id == action_id
		host._fighting_runtime().sync_blue_guy_chicken_brawl_stage_active(action_card, skill_id, action_id, running)
		host.activity_card_surface._update_action_card_static_state(action_card, skill_id, action, unlocked)
		if MasteryState.action_has_mastery(host, action):
			var medal = action_card.get("medal") as TextureRect
			var mastery_level = MasteryState.level(host.mastery, host._action_key(skill_id, action_id))
			host.activity_card_feedback._set_action_card_medal(action_card, medal, mastery_level, instant)
			host.activity_card_feedback._update_action_card_mastery_bar(action_card, skill_id, action_id, delta, instant)
		host.activity_card_surface._sync_action_art_animation_state(action_card, running)
		host.activity_card_surface._update_action_card_run_feedback(action_card, skill_id, running, delta, instant)

func _sync_skill_swipe_preview_scroll_state(state: Dictionary) -> void:
	var preview_scroll = state.get("actions_scroll") as ScrollContainer
	if not is_instance_valid(preview_scroll): return
	var scroll_value = float(host._skill_detail_surface().detail_actions_scroll.scroll_vertical) if host._skill_detail_surface().detail_actions_scroll != null and is_instance_valid(host._skill_detail_surface().detail_actions_scroll) else 0.0
	var scroll_bar = preview_scroll.get_v_scroll_bar()
	if scroll_bar != null:
		scroll_value = clampf(scroll_value, 0.0, maxf(0.0, scroll_bar.max_value - scroll_bar.page))
	preview_scroll.scroll_vertical = int(round(scroll_value))

func _action_cards_hidden_by_transition_cover() -> bool:
	if not (skill_swipe_pending_full_finalize or skill_swipe_rebuild_cover_active or skill_swipe_defer_initial_lazy_mount or skill_swipe_outgoing_cover_active):
		return false
	if not is_instance_valid(skill_swipe_handoff_cover): return false
	return skill_swipe_handoff_cover.visible and skill_swipe_handoff_cover.modulate.a >= 0.92


func _on_action_card_input(event: InputEvent, skill_id: String, action_id: String, source: Control) -> void:
	# Fishing receives GUI events directly, including Godot's emulated copy of a
	# physical pointer event. The copy must not arm a second release-to-stop tap.
	if skill_id == "fishing" and event.device == InputEvent.DEVICE_ID_EMULATION: return
	var card = host.activity_card_surface._action_card_for_input_source(skill_id, action_id, source)
	if card.is_empty(): return
	var key = str(card.get("card_key", host._action_key(skill_id, action_id)))
	var action = host._action_data(skill_id, action_id)
	if action.is_empty(): return
	var unlocked = host._activity_unlock_runtime()._is_action_unlocked(skill_id, action)
	# A module that still has to be built takes the tap at any level.
	var needs_building: bool = host._input_routing_shell()._action_needs_building(skill_id, action)
	if not needs_building and (not unlocked or host._skill_detail_surface()._action_info_chips_blocked_by_lock(card)):
		return
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		var pointer_index = event.index if event is InputEventScreenTouch else -1
		var event_positions = host._input_routing_shell()._action_card_event_positions(event, source)
		if not host._input_routing_shell()._positions_inside_detail_actions_viewport(event_positions):
			if not event.pressed and host._skill_detail_surface().action_card_press_key == key:
				host._skill_detail_surface().action_card_press_key = ""
				host._skill_detail_surface().action_card_press_stat_kind = ""
				host._skill_detail_surface().action_card_press_dragged = false
				host.activity_card_feedback._release_action_card_3d_press(key)
			return
		if event.pressed:
			var stat_kind = host._skill_detail_surface()._activity_stat_kind_from_positions(card, event_positions)
			if stat_kind.is_empty():
				stat_kind = host.activity_card_feedback._action_card_corner_press_kind(card, event_positions)
			# Fishing's native scroll route bypasses the global card press handler.
			# Standard activity cards still need the same opportunity hit/miss checks.
			if skill_id == "fishing" and host.current_screen == "skill" and not host.queue_selection_mode:
				var press_position: Vector2 = host._input_routing_shell()._first_event_position(event_positions)
				var runtime = host._action_runtime()
				if runtime._try_action_opportunity_click(skill_id, action_id, press_position) or (stat_kind.is_empty() and runtime._miss_action_opportunity_click(skill_id, action_id, press_position)):
					# Do not arm the release-to-toggle path for this same gesture.
					host._skill_detail_surface().action_card_press_key = ""
					host._skill_detail_surface().action_card_press_stat_kind = ""
					host._skill_detail_surface().action_card_press_dragged = false
					_cancel_skill_swipe_feedback(false)
					host.get_viewport().set_input_as_handled()
					return
			if not stat_kind.is_empty() and not host.activity_card_feedback._is_action_card_corner_press_kind(stat_kind):
				host._skill_detail_surface()._begin_activity_stat_hold(card, skill_id, action_id, stat_kind, host._input_routing_shell()._first_event_position(event_positions), pointer_index)
				host.get_viewport().set_input_as_handled()
				return
			if host.activity_card_feedback._is_action_card_corner_press_kind(stat_kind):
				_route_skill_swipe_button_input(event, source)
				host._skill_detail_surface().begin_card_press(key,
					host._input_routing_shell()._first_event_position(event_positions), stat_kind, pointer_index)
				host.get_viewport().set_input_as_handled()
				return
			host._skill_detail_surface().begin_card_press(key,
				host._input_routing_shell()._first_event_position(event_positions), "", pointer_index)
			host.activity_card_feedback._queue_action_card_3d_press(key)
			_route_skill_swipe_button_input(event, source)
			host.get_viewport().set_input_as_handled()
		elif host._skill_detail_surface().action_card_press_key == key and not _skill_swipe_suppresses_button_action():
			var stat_kind = host._skill_detail_surface().action_card_press_stat_kind
			var close_to_press = host._input_routing_shell()._event_positions_close_to_press(event_positions)
			if not stat_kind.is_empty():
				close_to_press = host._skill_detail_surface()._event_positions_inside_activity_stat_box(card, stat_kind, event_positions)
			host._skill_detail_surface().action_card_press_key = ""
			host._skill_detail_surface().action_card_press_stat_kind = ""
			host.activity_card_feedback._release_action_card_3d_press(key)
			if close_to_press and not host._skill_detail_surface().action_card_press_dragged:
				if BuildableModules.is_buildable(action) and not BuildableModules.is_built(host.built_modules, skill_id, action, Callable(host, "_action_key")):
					host._action_runtime()._start_action_from_card_tap(skill_id, action_id, key)
					_cancel_skill_swipe_feedback(false)
				elif host.activity_card_feedback._is_action_card_corner_press_kind(stat_kind):
					host.activity_card_feedback._play_action_card_corner_tap(card, stat_kind, event_positions)
				else:
					host._action_runtime()._start_action_from_card_tap(skill_id, action_id, key)
					_cancel_skill_swipe_feedback(false)
			host._skill_detail_surface().action_card_press_dragged = false
			host.get_viewport().set_input_as_handled()
		elif host._skill_detail_surface().action_card_press_key == key:
			host._skill_detail_surface().action_card_press_key = ""
			host._skill_detail_surface().action_card_press_stat_kind = ""
			host._skill_detail_surface().action_card_press_dragged = false
			host.activity_card_feedback._release_action_card_3d_press(key)
			if skill_swipe_tracking:
				_route_skill_swipe_button_input(event, source)
			host.get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion or event is InputEventScreenDrag:
		if skill_swipe_tracking:
			_route_skill_swipe_button_input(event, source)
			host.get_viewport().set_input_as_handled()


func _build_skill_swipe_preview_page(skill_id: String, offset = 0) -> Control:
	var content_width = host._skill_content_width()
	var actions_width = content_width
	var state = {
		"skill_id": skill_id,
		"action_cards": [],
		"prewarmed": false,
		"proxy_handoff": true,
	}
	var page = VBoxContainer.new()
	state["page"] = page
	page.set_meta("skill_swipe_preview_state", state)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.custom_minimum_size.x = actions_width
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 0)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.z_index = 10

	var header = PanelContainer.new()
	header.custom_minimum_size = Vector2(0, host.SKILL_DETAIL_HEADER_HEIGHT)
	header.custom_minimum_size.x = content_width
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_stylebox_override("panel", host._skill_detail_surface()._skill_detail_shelf_style(skill_id, false))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(header)

	var header_body = Control.new()
	header_body.set_anchors_preset(Control.PRESET_FULL_RECT)
	header_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_body)
	host._skill_detail_surface()._add_skill_detail_shelf_background(header_body, skill_id, content_width)
	state["header_body"] = header_body

	var xp = SkillState.xp_progress(host.skills, skill_id, SkillState.host_skill_level(host, skill_id))
	var light_margin = MarginContainer.new()
	light_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	UiLayout.padding(light_margin, 33, 44, 23, host.SKILL_DETAIL_HEADER_MARGIN_BOTTOM)
	light_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_body.add_child(light_margin)

	var light_row = HBoxContainer.new()
	light_row.add_theme_constant_override("separation", 33)
	light_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	light_margin.add_child(light_row)

	var light_left = HBoxContainer.new()
	light_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	light_left.alignment = BoxContainer.ALIGNMENT_CENTER
	light_left.add_theme_constant_override("separation", host.SKILL_DETAIL_LEFT_SEPARATION)
	light_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	light_row.add_child(light_left)

	light_left.add_child(SkillIconBadge.detail_icon(host, skill_id))

	var light_stack = VBoxContainer.new()
	light_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	light_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	light_stack.add_theme_constant_override("separation", host.SKILL_DETAIL_TEXT_SEPARATION)
	light_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	light_left.add_child(light_stack)
	light_stack.add_child(host._label(SkillState.skill_name(host.skill_defs, skill_id), SkillState.skill_detail_title_font_size(skill_id, host.SKILL_DETAIL_TITLE_FONT_SIZE, host.SKILL_DETAIL_WOODCUTTING_TITLE_FONT_SIZE, host.SKILL_DETAIL_FISHING_TITLE_FONT_SIZE), host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT))
	var light_xp_label = host._label(SkillState.level_xp_text(host.skills, skill_id, SkillState.host_skill_level(host, skill_id)), host.SKILL_DETAIL_XP_FONT_SIZE, host.COLOR_INK, HORIZONTAL_ALIGNMENT_LEFT)
	light_stack.add_child(light_xp_label)
	state["xp_label"] = light_xp_label
	var light_xp_bar = ThemeStyles.skill_detail_xp_bar(skill_id, float(xp["pct"]), host.COLOR_BLUE, host.COLOR_INK, host.SKILL_DETAIL_XP_BAR_HEIGHT, host.SKILL_DETAIL_XP_BAR_WIDTH)
	light_stack.add_child(light_xp_bar)
	state["xp_bar"] = light_xp_bar
	light_row.add_child(_skill_swipe_light_preview_header_circle(skill_id))

	_skill_detail_surface().add_actions_divider(page, skill_id, content_width)

	var actions_clip = Control.new()
	actions_clip.name = "DetailActionsClip"
	actions_clip.custom_minimum_size.x = actions_width
	actions_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions_clip.clip_contents = true
	actions_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(actions_clip)

	var preview_scroll = host._input_routing_shell().activity_scroll()
	preview_scroll.custom_minimum_size.x = actions_width
	preview_scroll.offset_top = 0.0 if host._fishing_rework_active_for_skill(skill_id) else -9.0
	preview_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions_clip.add_child(preview_scroll)
	state["actions_scroll"] = preview_scroll
	state["modules_root"] = preview_scroll

	var preview_stack = VBoxContainer.new()
	preview_stack.custom_minimum_size.x = actions_width
	preview_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_stack.add_theme_constant_override("separation", 28)
	preview_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_scroll.add_child(preview_stack)

	var top_spacer = Control.new()
	top_spacer.name = "DetailActionsTopSpacer"
	top_spacer.custom_minimum_size = Vector2(0, host.SKILL_DETAIL_ACTIONS_TOP_SPACER_HEIGHT)
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stack.add_child(top_spacer)

	_render_light_skill_swipe_preview_entries(preview_stack, skill_id, content_width, actions_width, state)
	var scroll_bottom_spacer = Control.new()
	scroll_bottom_spacer.name = "DetailActionsBottomSpacer"
	scroll_bottom_spacer.custom_minimum_size = Vector2.ZERO
	scroll_bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stack.add_child(scroll_bottom_spacer)
	if offset != 0:
		preview_states[offset] = state
	_sync_skill_swipe_preview_scroll_state(state)
	_update_skill_swipe_preview_state(state, 0.0, true)
	return page

func _clear_skill_swipe_preview() -> void:
	preview_module_reveal_token += 1
	for raw_state in preview_states.values():
		_free_swipe_preview_real_card_cache(raw_state as Dictionary)
	for preview in preview_pages.values():
		var cached_page = _preview_control(preview)
		if cached_page == null: continue
		cached_page.queue_free()
	preview_pages.clear()
	preview_states.clear()

func _skill_swipe_preview_rest_x(offset: int) -> float:
	var direction := signi(offset)
	if direction == 0: return 0.0
	if direction > 0:
		return host._skill_swipe_frame_content_width(host.selected_skill_id) + host.SKILL_SWIPE_PAGE_GAP
	var preview_skill_id := _skill_id_for_swipe_offset(offset)
	var preview_width: float = host._skill_swipe_frame_content_width(preview_skill_id) if not preview_skill_id.is_empty() else host._skill_swipe_frame_content_width(host.selected_skill_id)
	return -(preview_width + host.SKILL_SWIPE_PAGE_GAP)

func _extract_incoming_swipe_preview(offset: int) -> Dictionary:
	if offset == 0 or skill_swipe_frame == null or not is_instance_valid(skill_swipe_frame):
		return {}
	var expected_id = _skill_id_for_swipe_offset(offset)
	if expected_id.is_empty(): return {}
	var incoming_page: Control = null
	if preview_pages.has(offset):
		incoming_page = _preview_control(preview_pages[offset])
	if not is_instance_valid(incoming_page): return {}
	var state = preview_states.get(offset, {}) as Dictionary
	if state == null or state.is_empty():
		state = {
			"skill_id": expected_id,
			"page": incoming_page,
			"action_cards": [],
			"prewarmed": false,
		}
		var scroll = _find_skill_preview_actions_scroll(incoming_page)
		state["actions_scroll"] = scroll
		state["modules_root"] = scroll
	if state != null and str(state.get("skill_id", "")) != expected_id: return {}
	var preview_parent = incoming_page.get_parent()
	if preview_parent != null:
		preview_parent.remove_child(incoming_page)
	preview_pages.erase(offset)
	preview_states.erase(offset)
	return {
		"page": incoming_page,
		"state": state if state != null else {}
	}

func _free_swipe_preview_real_card_cache(preview_state: Dictionary) -> void:
	if preview_state.is_empty(): return
	var cache = preview_state.get("real_card_cache", {}) as Dictionary
	if cache == null or cache.is_empty():
		preview_state.erase("real_card_cache")
		return
	for raw_cached in cache.values():
		var cached = raw_cached as Dictionary
		var root = host._app_lifecycle_runtime().valid_control_ref(cached.get("root"))
		if root == null or root.is_queued_for_deletion(): continue
		if root.get_parent() != null:
			root.queue_free()
		else:
			root.free()
	cache.clear()
	preview_state.erase("real_card_cache")

func _move_swipe_preview_real_card_cache_to_global(preview_state: Dictionary) -> void:
	if preview_state.is_empty(): return
	var skill_id = str(preview_state.get("skill_id", ""))
	var cache = preview_state.get("real_card_cache", {}) as Dictionary
	if skill_id.is_empty() or cache == null or cache.is_empty(): return
	var global_cache = real_card_cache_by_skill.get(skill_id, {}) as Dictionary
	if global_cache == null:
		global_cache = {}
	for raw_key in cache.keys():
		var cached = cache.get(raw_key, {}) as Dictionary
		if cached.is_empty(): continue
		var track_id = str(cached.get("track_id", raw_key))
		if track_id.is_empty(): continue
		if global_cache.has(track_id):
			var duplicate_root = host._app_lifecycle_runtime().valid_control_ref(cached.get("root"))
			if duplicate_root != null and not duplicate_root.is_queued_for_deletion():
				if duplicate_root.get_parent() != null:
					duplicate_root.queue_free()
				else:
					duplicate_root.free()
			continue
		global_cache[track_id] = cached
	cache.clear()
	preview_state.erase("real_card_cache")
	if not global_cache.is_empty():
		real_card_cache_by_skill[skill_id] = global_cache

func _build_swipe_preview_real_card_cache_entry(skill_id: String, entry_data: Dictionary, content_width: float, actions_width: float) -> Dictionary:
	if skill_id.is_empty() or host._fishing_rework_active_for_skill(skill_id): return {}
	if str(entry_data.get("kind", "")) == "thieving_heist": return {}
	var action = entry_data.get("action", {}) as Dictionary
	var action_id = str(action.get("id", ""))
	if action.is_empty() or action_id.is_empty(): return {}
	var root: Control = null
	var card = {}
	if host._passive_modules_runtime().is_passive_action(action):
		var passive_built = host._passive_firepit_surface()._build_passive_module_card(skill_id, action, content_width, true)
		root = passive_built.get("root") as Control
		card = passive_built.get("card", {}) as Dictionary
	else:
		var built = host._skill_detail_surface()._build_detail_interactive_action_card(skill_id, action, content_width, actions_width)
		root = built.get("card_root") as Control
		card = built.get("card", {}) as Dictionary
	if not is_instance_valid(root) or card.is_empty():
		if is_instance_valid(root):
			root.free()
		return {}
	root.visible = false
	root.modulate = Color.WHITE
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return {
		"track_id": action_id,
		"root": root,
		"card": card,
	}


func _free_swipe_real_card_cache_dictionary(cache: Dictionary) -> void:
	if cache == null or cache.is_empty(): return
	for raw_cached in cache.values():
		var cached = raw_cached as Dictionary
		var root = host._app_lifecycle_runtime().valid_control_ref(cached.get("root"))
		if root == null or root.is_queued_for_deletion(): continue
		if root.get_parent() != null:
			root.queue_free()
		else:
			root.free()
	cache.clear()

func _free_global_swipe_real_card_cache() -> void:
	for raw_cache in real_card_cache_by_skill.values():
		_free_swipe_real_card_cache_dictionary(raw_cache as Dictionary)
	real_card_cache_by_skill.clear()

func _prune_global_swipe_real_card_cache_for_skills(allowed_skill_ids: Dictionary) -> void:
	for raw_skill_id in real_card_cache_by_skill.keys().duplicate():
		var skill_id = str(raw_skill_id)
		if allowed_skill_ids.has(skill_id): continue
		var cache = real_card_cache_by_skill.get(skill_id, {}) as Dictionary
		_free_swipe_real_card_cache_dictionary(cache)
		real_card_cache_by_skill.erase(skill_id)

func _skill_swipe_real_card_prewarm_can_continue(source_skill_id: String, token: int) -> bool:
	return (
		is_instance_valid(host) and not host.shutdown_cleanup_started
		and token == skill_swipe_real_card_prewarm_token
		and current_screen == "skill"
		and selected_skill_id == source_skill_id
		and not skill_swipe_tracking
		and not skill_swipe_animating
		and not skill_swipe_pending_full_finalize
		and not skill_swipe_defer_initial_lazy_mount
		and not _skill_swipe_handoff_cover_is_cream_transition()
	)

func _queue_skill_swipe_real_card_cache_prewarm(source_skill_id: String) -> void:
	skill_swipe_real_card_prewarm_token += 1
	if source_skill_id.is_empty() or current_screen != "skill" or selected_skill_id != source_skill_id:
		return
	if _adjacent_pages().enabled():
		# The real neighbour pages replace the light-preview card cache.
		_free_global_swipe_real_card_cache()
		return
	var token := skill_swipe_real_card_prewarm_token
	call_deferred("_prewarm_global_swipe_real_card_cache_for_neighbors_idle", source_skill_id, token)

func _prewarm_global_swipe_real_card_cache_for_skill_idle(skill_id: String, source_skill_id: String, token: int) -> void:
	if skill_id.is_empty() or host._fishing_rework_active_for_skill(skill_id): return
	var cache = real_card_cache_by_skill.get(skill_id, {}) as Dictionary
	if cache == null:
		cache = {}
	real_card_cache_by_skill[skill_id] = cache
	var content_width = host._skill_content_width()
	var actions_width = content_width
	var built_count = cache.size()
	for entry in host._skill_detail_surface()._visible_detail_entries_for_skill(skill_id):
		if built_count >= host.SKILL_SWIPE_REAL_CARD_PREWARM_COUNT: break
		if not _skill_swipe_real_card_prewarm_can_continue(source_skill_id, token): return
		var entry_data = entry as Dictionary
		if str(entry_data.get("kind", "")) == "thieving_heist": continue
		var action = entry_data.get("action", {}) as Dictionary
		var action_id = str(action.get("id", ""))
		if action_id.is_empty() or cache.has(action_id): continue
		await host.get_tree().process_frame
		if not _skill_swipe_real_card_prewarm_can_continue(source_skill_id, token): return
		# The lazy plan may have consumed this cache while we waited for a frame.
		if not is_same(cache, real_card_cache_by_skill.get(skill_id)): return
		if cache.has(action_id): continue
		var cached = _build_swipe_preview_real_card_cache_entry(skill_id, entry_data, content_width, actions_width)
		if cached.is_empty(): continue
		if not _skill_swipe_real_card_prewarm_can_continue(source_skill_id, token):
			_free_swipe_real_card_cache_dictionary({"stale": cached})
			return
		cache[str(cached.get("track_id", action_id))] = cached
		built_count += 1

func _prewarm_global_swipe_real_card_cache_for_neighbors_idle(source_skill_id: String, token: int) -> void:
	if not _skill_swipe_real_card_prewarm_can_continue(source_skill_id, token): return
	var allowed = {source_skill_id: true}
	for offset in [-1, 1]:
		if not host._onboarding_runtime()._swipe_offset_accessible(offset): continue
		var neighbor_skill_id = _skill_id_for_swipe_offset(offset)
		if not neighbor_skill_id.is_empty():
			allowed[neighbor_skill_id] = true
	_prune_global_swipe_real_card_cache_for_skills(allowed)
	await _prewarm_global_swipe_real_card_cache_for_skill_idle(source_skill_id, source_skill_id, token)
	for raw_skill_id in allowed.keys():
		var skill_id = str(raw_skill_id)
		if skill_id == source_skill_id: continue
		if not _skill_swipe_real_card_prewarm_can_continue(source_skill_id, token): return
		await _prewarm_global_swipe_real_card_cache_for_skill_idle(skill_id, source_skill_id, token)

func _apply_global_swipe_real_card_cache_to_lazy_plan(skill_id: String) -> void:
	if skill_id.is_empty() or host._skill_detail_surface().detail_lazy_plan.is_empty(): return
	var cache = real_card_cache_by_skill.get(skill_id, {}) as Dictionary
	if cache == null or cache.is_empty(): return
	for raw_lazy_entry in host._skill_detail_surface().detail_lazy_plan:
		var lazy_entry = raw_lazy_entry as Dictionary
		var track_id = str(lazy_entry.get("track_id", ""))
		if track_id.is_empty() or not cache.has(track_id) or lazy_entry.has("cached_root"):
			continue
		var cached = cache.get(track_id, {}) as Dictionary
		var root = host._app_lifecycle_runtime().valid_control_ref(cached.get("root"))
		var card = cached.get("card", {}) as Dictionary
		if root == null or root.is_queued_for_deletion() or card.is_empty(): continue
		host._skill_detail_surface()._park_detail_lazy_cached_root(root)
		lazy_entry["cached_root"] = root
		lazy_entry["cached_card"] = card
		cache.erase(track_id)
	if cache.is_empty():
		real_card_cache_by_skill.erase(skill_id)

func _apply_swipe_preview_real_card_cache_to_lazy_plan(preview_state: Dictionary) -> void:
	if preview_state.is_empty() or host._skill_detail_surface().detail_lazy_plan.is_empty():
		return
	var cache = preview_state.get("real_card_cache", {}) as Dictionary
	if cache == null or cache.is_empty():
		preview_state.erase("real_card_cache")
		return
	for raw_lazy_entry in host._skill_detail_surface().detail_lazy_plan:
		var lazy_entry = raw_lazy_entry as Dictionary
		var track_id = str(lazy_entry.get("track_id", ""))
		if track_id.is_empty() or not cache.has(track_id) or lazy_entry.has("cached_root"): continue
		var cached = cache.get(track_id, {}) as Dictionary
		var root = host._app_lifecycle_runtime().valid_control_ref(cached.get("root"))
		var card = cached.get("card", {}) as Dictionary
		if root == null or root.is_queued_for_deletion() or card.is_empty(): continue
		host._skill_detail_surface()._park_detail_lazy_cached_root(root)
		lazy_entry["cached_root"] = root
		lazy_entry["cached_card"] = card
		cache.erase(track_id)
	_free_swipe_preview_real_card_cache({"real_card_cache": cache})
	preview_state.erase("real_card_cache")

func _ensure_skill_swipe_preview_page_cached(offset: int) -> Control:
	if not is_instance_valid(skill_swipe_frame): return null
	var cached_page = _preview_control(preview_pages.get(offset))
	if cached_page != null: return cached_page
	preview_pages.erase(offset)
	var next_skill_id = _skill_id_for_swipe_offset(offset)
	if next_skill_id.is_empty(): return null
	cached_page = _build_skill_swipe_preview_page(next_skill_id, offset)
	cached_page.position.x = _skill_swipe_preview_rest_x(offset)
	cached_page.visible = false
	skill_swipe_frame.add_child(cached_page)
	preview_pages[offset] = cached_page
	return cached_page

func _skill_id_for_swipe_offset(offset: int) -> String:
	return _skill_id_for_swipe_offset_from(host.selected_skill_id, offset)

func _skill_id_for_swipe_offset_from(base_skill_id: String, offset: int) -> String:
	var current_index: int = host._skill_index(base_skill_id)
	if current_index < 0 or host.skill_defs.is_empty(): return ""
	var next_index: int = (current_index + offset) % host.skill_defs.size()
	if next_index < 0:
		next_index += host.skill_defs.size()
	return str(host.skill_defs[next_index]["id"])

func _skill_page_neighbor_ids(skill_id: String) -> Dictionary:
	if skill_id.is_empty() or host.skill_defs.size() < 2: return {}
	return {
		"previous": _skill_id_for_swipe_offset_from(skill_id, -1),
		"next": _skill_id_for_swipe_offset_from(skill_id, 1)
	}

func _skill_swipe_preview_entry_height(entry_data: Dictionary) -> float:
	if entry_data.get("barrier", false):
		return preload("res://scripts/ui/project_panel.gd").height_for(entry_data.action)
	if str(entry_data.get("kind", "")) == "beta_notice":
		return host._skill_detail_surface().BETA_NOTICE_HEIGHT
	if str(entry_data.get("kind", "")) == "thieving_heist":
		return host._thieving_surface().card_height()
	var action = entry_data.get("action", {}) as Dictionary
	if host._passive_modules_runtime().is_passive_action(action):
		return float(host.PASSIVE_MODULE_CARD_HEIGHT)
	return ActivityCardStyles.root_height_for_action(action, false, false, host.ACTION_CARD_HEIGHT, host.ACTION_CARD_EXPANDED_HEIGHT, host.COMBAT_DIAMOND_ARENA_CARD_HEIGHT, ActivityCardStyles.NORMAL_ACTIVITY_CARD_DEPTH_OFFSET.y, host)

func _skill_swipe_preview_scroll_y() -> float:
	if host._skill_detail_surface().detail_actions_scroll != null and is_instance_valid(host._skill_detail_surface().detail_actions_scroll):
		return float(host._skill_detail_surface().detail_actions_scroll.scroll_vertical)
	return 0.0

func _skill_swipe_preview_viewport_height() -> float:
	if host._skill_detail_surface().detail_actions_scroll != null and is_instance_valid(host._skill_detail_surface().detail_actions_scroll):
		var viewport_height = host._skill_detail_surface().detail_actions_scroll.size.y
		if viewport_height <= 1.0:
			viewport_height = host._skill_detail_surface().detail_actions_scroll.custom_minimum_size.y
		if viewport_height > 1.0: return viewport_height
	return host._skill_detail_surface()._detail_lazy_viewport_height()

func _skill_swipe_preview_should_build_entry(entry_y: float, entry_height: float, preview_index: int) -> bool:
	var scroll_y = _skill_swipe_preview_scroll_y()
	if preview_index < host._skill_detail_surface().DETAIL_LAZY_INITIAL_FORCE_MOUNT_COUNT and scroll_y <= host._skill_detail_surface().DETAIL_LAZY_VIEWPORT_BUFFER_PX:
		return true
	var view_top = scroll_y - host._skill_detail_surface().DETAIL_LAZY_VIEWPORT_BUFFER_PX
	var view_bottom = scroll_y + _skill_swipe_preview_viewport_height() + host._skill_detail_surface().DETAIL_LAZY_VIEWPORT_BUFFER_PX
	var content_y = float(host.SKILL_DETAIL_ACTIONS_TOP_SPACER_HEIGHT) + entry_y
	var content_bottom = content_y + entry_height
	return content_bottom >= view_top and content_y <= view_bottom

func _add_skill_swipe_preview_placeholder(stack: VBoxContainer, width: float, height: float) -> void:
	if not is_instance_valid(stack) or height <= 1.0: return
	var spacer = Control.new()
	spacer.name = "SwipePreviewSpacer"
	spacer.custom_minimum_size = Vector2(width, height)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.set_meta("skill_swipe_preview_placeholder", true)
	stack.add_child(spacer)

func _flush_skill_swipe_preview_placeholder(stack: VBoxContainer, width: float, pending_height: float) -> float:
	_add_skill_swipe_preview_placeholder(stack, width, pending_height)
	return 0.0

func _skill_swipe_light_preview_card_title(skill_id: String, entry_data: Dictionary) -> String:
	if str(entry_data.get("kind", "")) == "thieving_heist":
		var heist = entry_data.get("heist", {}) as Dictionary
		return str(heist.get("name", "Heist"))
	var action = entry_data.get("action", {}) as Dictionary
	if action.is_empty():
		return SkillState.skill_name(host.skill_defs, skill_id)
	return str(action.get("name", SkillState.skill_name(host.skill_defs, skill_id)))

func _skill_swipe_light_preview_card_style(skill_id: String) -> StyleBoxFlat:
	var key = skill_id
	if light_preview_card_style_cache.has(key):
		return light_preview_card_style_cache[key] as StyleBoxFlat
	var theme = ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var style = StyleBoxFlat.new()
	style.bg_color = theme.darkened(0.06)
	style.border_color = Color(host.COLOR_INK.r, host.COLOR_INK.g, host.COLOR_INK.b, 0.72)
	style.set_border_width_all(2.5)
	style.set_corner_radius_all(23)
	light_preview_card_style_cache[key] = style
	return style

func _skill_swipe_light_preview_card(skill_id: String, entry_data: Dictionary, content_width: float) -> Dictionary:
	if entry_data.get("barrier", false):
		var panel := preload("res://scripts/ui/project_panel.gd").new()
		panel.setup(host, skill_id, entry_data.action, content_width, true)
		return {"root": panel, "card": {}}
	if str(entry_data.get("kind", "")) == "beta_notice":
		return {"root": host._skill_detail_surface()._build_beta_notice_board(content_width), "card": {}}
	var height = _skill_swipe_preview_entry_height(entry_data)
	var root = _skill_swipe_light_preview_simple_card(skill_id, entry_data, content_width, height)
	var card = {}
	if str(entry_data.get("kind", "")) == "thieving_heist":
		var heist = entry_data.get("heist", {}) as Dictionary
		var heist_id = str(heist.get("id", ""))
		if not heist_id.is_empty():
			card = {
				"root": root,
				"pop": root,
				"heist_id": heist_id,
				"preview_only": true,
				"swipe_proxy": true,
			}
		return {"root": root, "card": card}
	var action = entry_data.get("action", {}) as Dictionary
	var action_id = str(action.get("id", ""))
	if not action_id.is_empty():
		card = {
			"root": root,
			"pop": root,
			"action": action,
			"action_id": action_id,
			"skill_id": skill_id,
			"passive": host._passive_modules_runtime().is_passive_action(action),
			"preview_only": true,
			"swipe_proxy": true,
		}
	return {"root": root, "card": card}

func _skill_swipe_light_preview_simple_card(skill_id: String, entry_data: Dictionary, content_width: float, height: float) -> Control:
	var root = Control.new()
	root.set_meta("skill_swipe_light_preview_card", true)
	root.custom_minimum_size = Vector2(content_width, height)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel = Panel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	UiLayout.offsets(panel, host.ACTION_CARD_POP_GUTTER, 0.0, -host.ACTION_CARD_POP_GUTTER, 0.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _skill_swipe_light_preview_card_style(skill_id))
	root.add_child(panel)

	var title = host._label(_skill_swipe_light_preview_card_title(skill_id, entry_data), 60, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	title.add_theme_color_override("font_outline_color", host.COLOR_INK)
	title.add_theme_constant_override("outline_size", 8)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.position = Vector2(27, 23)
	title.size = Vector2(maxf(1.0, content_width - host.ACTION_CARD_POP_GUTTER * 2.0 - 54.0), 60)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(title)
	return root

func _skill_swipe_light_preview_header_circle_style(skill_id: String) -> StyleBoxFlat:
	var key = "header:%s" % skill_id
	if light_preview_card_style_cache.has(key):
		return light_preview_card_style_cache[key] as StyleBoxFlat
	var theme = ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var style = UiLayout.panel_style(theme.darkened(0.02), host.COLOR_INK, 6, 110)
	style.shadow_color = theme.darkened(0.48)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 5)
	light_preview_card_style_cache[key] = style
	return style

func _skill_swipe_light_preview_header_circle(skill_id: String) -> PanelContainer:
	var circle = PanelContainer.new()
	circle.custom_minimum_size = Vector2(215, 215)
	circle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	circle.add_theme_stylebox_override("panel", _skill_swipe_light_preview_header_circle_style(skill_id))
	var stack = VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", -4)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	circle.add_child(stack)
	var maximum = maxi(1, SkillState.max_stamina(host, skill_id))
	var current_value = clampi(int(round(float(host.stamina.get(skill_id, maximum)))), 0, maximum)
	var current_label = host._label(str(current_value), 62, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	current_label.add_theme_color_override("font_outline_color", host.COLOR_INK)
	current_label.add_theme_constant_override("outline_size", 8)
	current_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(current_label)
	var divider = ColorRect.new()
	divider.custom_minimum_size = Vector2(75, 4)
	divider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.color = host.COLOR_INK
	stack.add_child(divider)
	var max_label = host._label(str(maximum), 58, Color("#171615"), HORIZONTAL_ALIGNMENT_CENTER)
	max_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(max_label)
	return circle

func _render_light_skill_swipe_preview_entries(stack: VBoxContainer, skill_id: String, content_width: float, actions_width: float, state: Dictionary) -> void:
	var entries = host._skill_detail_surface()._visible_detail_entries_for_skill(skill_id) if skill_id == "thieving" else host._skill_detail_surface()._visible_detail_entries_for_skill(skill_id)
	if entries.is_empty():
		_add_skill_swipe_preview_placeholder(stack, actions_width, ActivityCardStyles.root_height(false, host.ACTION_CARD_HEIGHT, host.ACTION_CARD_EXPANDED_HEIGHT, host.ACTION_CARD_3D_DEPTH_OFFSET.y))
		return
	var preview_entry_y = 0.0
	var preview_index = 0
	var built_count = 0
	var max_preview_cards = host.SKILL_SWIPE_HIDDEN_PREVIEW_MAX_CARDS
	var pending_placeholder_height = 0.0
	for entry in entries:
		var entry_data = entry as Dictionary
		var entry_height = _skill_swipe_preview_entry_height(entry_data)
		var should_build = (
			built_count < max_preview_cards
			and _skill_swipe_preview_should_build_entry(preview_entry_y, entry_height, preview_index)
		)
		if not should_build:
			pending_placeholder_height += (
				entry_height
				if pending_placeholder_height <= 1.0
				else host._skill_detail_surface().DETAIL_LAZY_STACK_SEPARATION + entry_height
			)
			preview_entry_y += entry_height + host._skill_detail_surface().DETAIL_LAZY_STACK_SEPARATION
			preview_index += 1
			continue
		pending_placeholder_height = _flush_skill_swipe_preview_placeholder(stack, actions_width, pending_placeholder_height)
		var card_result = _skill_swipe_light_preview_card(skill_id, entry_data, content_width)
		var card_root = card_result.get("root") as Control
		if card_root != null:
			stack.add_child(card_root)
		var card = card_result.get("card", {}) as Dictionary
		if not card.is_empty():
			(state["action_cards"] as Array).append(card)
		built_count += 1
		preview_entry_y += entry_height + host._skill_detail_surface().DETAIL_LAZY_STACK_SEPARATION
		preview_index += 1
	pending_placeholder_height = _flush_skill_swipe_preview_placeholder(stack, actions_width, pending_placeholder_height)

func _cancel_skill_swipe_preview_modules_reveal(preview_state: Dictionary) -> void:
	preview_module_reveal_token += 1
	host._app_lifecycle_runtime()._kill_card_tween(preview_state, "reveal_tween")


func _apply_skill_swipe_commit_release_offset(current_x: float, _offset: int) -> void:
	_apply_skill_swipe_drag_offset(current_x)
