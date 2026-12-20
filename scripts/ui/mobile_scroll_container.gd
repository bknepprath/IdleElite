class_name MobileScrollContainer
extends ScrollContainer

signal vertical_drag_started(pointer_id: int)
signal user_scroll_direction(direction: int)
signal pull_offset_changed(offset_y: float)

const DRAG_DEADZONE := 18.0
const FLICK_SAMPLE_SECONDS := 0.14
const FLICK_MIN_VELOCITY := 90.0
const FLICK_MAX_VELOCITY := 4200.0
const INERTIA_DECAY := 5.4
const PULL_RESISTANCE_MAX := 210.0
const PULL_SNAP_SECONDS := 0.34
const WHEEL_STEP := 220.0
const WHEEL_MAX_IMMEDIATE_DELTA := 36.0
const FLICK_MIN_SAMPLE_SECONDS := 0.075
const FLICK_STOP_SECONDS := 0.075

var drag_tracking := false
var drag_scrolling := false
var drag_start := Vector2.ZERO
var drag_last := Vector2.ZERO
var drag_touch_index := -1
var drag_scroll_position := 0.0
var drag_velocity_samples := []
var velocity := 0.0
var wheel_frame := -1
var wheel_immediate_used := 0.0
var pull_resistance_enabled := false
var pull_raw_offset := 0.0
var pull_offset := 0.0
var pull_anchor_position_y := 0.0
var pull_anchor_position_valid := false
var child_click_suppressed := false
var input_locked_by_activity_lock := false
var max_scroll_override := -1
var retained_scroll_position := 0
var content_scroll_enabled := true
var scroll_tween: Tween
var pull_tween: Tween
var drag_last_apply_frame := -1
var drag_pending_position := Vector2.ZERO
var drag_pending_valid := false
var modal_block_cache_frame := -1
var modal_block_cache_value := false
var max_scroll_cache_frame := -1
var max_scroll_cache_value := 0

func _ready() -> void:
	set_process(false)
	scroll_deadzone = int(DRAG_DEADZONE)

func _notification(what: int) -> void:
	if not is_inside_tree(): return
	var lost_focus := what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT
	if lost_focus or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		_cancel_gesture()

func _stop_drag_motion() -> void:
	drag_tracking = false
	drag_scrolling = false
	drag_touch_index = -1
	velocity = 0.0


func _reset_disabled_scroll() -> void:
	_stop_drag_motion()
	child_click_suppressed = false
	_clear_pending_drag_motion()
	_set_pull_raw_offset(0.0)
	_set_scroll_vertical_float(0.0)


func _cancel_gesture() -> void:
	_stop_drag_motion()
	drag_velocity_samples.clear()
	_clear_pending_drag_motion()
	_snap_pull_offset()
	if child_click_suppressed:
		call_deferred("_clear_child_click_suppression")

func _gui_input(event: InputEvent) -> void:
	if not content_scroll_enabled:
		if event is InputEventMouseButton and (event.button_index == MOUSE_BUTTON_WHEEL_DOWN or event.button_index == MOUSE_BUTTON_WHEEL_UP):
			_set_scroll_vertical_float(0.0)
			accept_event()
		return
	if event is InputEventMouseButton and event.pressed and _handle_wheel(event):
		accept_event()


func _handle_wheel(event: InputEventMouseButton) -> bool:
	if event.button_index != MOUSE_BUTTON_WHEEL_DOWN and event.button_index != MOUSE_BUTTON_WHEEL_UP: return false
	var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
	user_scroll_direction.emit(direction)
	_apply_wheel_step(direction, event.factor)
	return true

func set_pull_resistance_enabled(enabled: bool) -> void:
	pull_resistance_enabled = enabled
	if not enabled:
		_set_pull_raw_offset(0.0)
		_cancel_pull_tween()

func set_input_locked_by_activity_lock(locked: bool) -> void:
	input_locked_by_activity_lock = locked
	if locked:
		_stop_drag_motion()
		child_click_suppressed = false
		_clear_pending_drag_motion()
		_cancel_scroll_tween()
		_cancel_pull_tween()

# When a shorter row replaces the last visible one, keep its top stationary.
# Only the current position is retained. Scrolling back consumes the allowance.
func keep_position_after_row_shrinks() -> void:
	retained_scroll_position = scroll_vertical
	max_scroll_cache_frame = -1

func set_max_scroll_override(next_max_scroll: int) -> void:
	max_scroll_override = next_max_scroll
	max_scroll_cache_frame = -1
	_clamp_to_current_content_height()

func set_scroll_enabled_by_content(enabled: bool) -> void:
	content_scroll_enabled = enabled
	vertical_scroll_mode = (ScrollContainer.SCROLL_MODE_AUTO if bool(get_meta("desktop_scrollbar", false)) else ScrollContainer.SCROLL_MODE_SHOW_NEVER) if enabled else ScrollContainer.SCROLL_MODE_DISABLED
	if not enabled:
		retained_scroll_position = 0
		_stop_drag_motion()
		_cancel_scroll_tween()
		_cancel_pull_tween()
		_set_pull_raw_offset(0.0)
		_set_scroll_vertical_float(0.0)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if not content_scroll_enabled:
		_reset_disabled_scroll()
		return
	if input_locked_by_activity_lock or _modal_blocks_this_scroll():
		_stop_drag_motion()
		_clear_pending_drag_motion()
		_cancel_scroll_tween()
		_snap_pull_offset()
		return
	# One finger owns the drag. Ignore a second finger and the mouse events
	# emulated from the active touch until that finger lifts or cancels.
	if event is InputEventScreenTouch:
		if drag_tracking and drag_touch_index >= 0 and event.index != drag_touch_index: return
		if event.pressed:
			if drag_tracking and drag_touch_index < 0:
				# The emulated press came first. Transfer ownership without
				# replaying any scroll motion the mouse already delivered.
				drag_touch_index = event.index
				drag_last = event.position
				if not drag_scrolling:
					drag_start = event.position
					_reset_drag_velocity_samples(event.position)
			else:
				_begin_drag(event.position, event.index)
		elif not drag_tracking or event.index == drag_touch_index:
			_finish_drag(event.position, event.is_canceled())
		return
	if event is InputEventScreenDrag:
		if drag_tracking and event.index == drag_touch_index:
			_track_drag(event.position)
		return
	if drag_tracking and drag_touch_index >= 0: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_begin_drag(event.global_position, -1)
			else:
				_finish_drag(event.global_position, event.is_canceled())
		elif event.pressed and _contains_global_point(event.global_position) and _handle_wheel(event):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and drag_tracking:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_track_drag(event.global_position)
		else:
			_cancel_gesture()


func _begin_drag(point: Vector2, pointer: int) -> void:
	if not _contains_global_point(point): return
	_cancel_scroll_tween()
	_cancel_pull_tween()
	drag_tracking = true
	drag_scrolling = false
	drag_start = point
	drag_last = point
	drag_touch_index = pointer
	drag_scroll_position = float(scroll_vertical)
	_reset_drag_velocity_samples(point)
	_clear_pending_drag_motion()
	velocity = 0.0


func _track_drag(point: Vector2) -> void:
	var offset := point - drag_start
	if not drag_scrolling and offset.length() >= DRAG_DEADZONE and absf(offset.y) > absf(offset.x) * 1.15:
		drag_scrolling = true
		vertical_drag_started.emit(drag_touch_index)
	if drag_scrolling:
		child_click_suppressed = true
		_apply_or_queue_drag_motion(point)
		get_viewport().set_input_as_handled()


func _finish_drag(point: Vector2, canceled: bool) -> void:
	if drag_tracking:
		if drag_scrolling:
			if canceled:
				velocity = 0.0
			else:
				_apply_pending_drag_motion()
				child_click_suppressed = true
				_apply_release_velocity(point)
				get_viewport().set_input_as_handled()
		drag_tracking = false
		drag_scrolling = false
		drag_touch_index = -1
		_clear_pending_drag_motion()
		_snap_pull_offset()
	if child_click_suppressed:
		call_deferred("_clear_child_click_suppression")

func _process(delta: float) -> void:
	if not content_scroll_enabled:
		_reset_disabled_scroll()
		set_process(false)
		return
	if input_locked_by_activity_lock or _modal_blocks_this_scroll():
		velocity = 0.0
		_clear_pending_drag_motion()
		set_process(false)
		return
	_clamp_to_current_content_height()
	if drag_tracking and drag_scrolling and drag_pending_valid:
		_apply_pending_drag_motion()
	if drag_tracking or absf(pull_offset) > 0.0 or absf(velocity) < 4.0:
		if not drag_tracking and absf(pull_offset) <= 0.0 and absf(velocity) < 4.0:
			velocity = 0.0
			set_process(false)
		return
	var old_scroll := drag_scroll_position
	# A slow mount must not replay several frames of travel in one jump.
	var decay := exp(-INERTIA_DECAY * minf(delta, 1.0 / 30.0))
	_set_scroll_vertical_float(drag_scroll_position + velocity * (1.0 - decay) / INERTIA_DECAY)
	_emit_user_scroll_direction_from_delta(drag_scroll_position - old_scroll)
	velocity *= exp(-INERTIA_DECAY * delta)
	if is_equal_approx(old_scroll, drag_scroll_position): velocity = 0.0
	if absf(velocity) < 4.0:
		velocity = 0.0
		set_process(false)

func _clamp_to_current_content_height() -> void:
	var max_scroll := get_max_scroll_vertical()
	if drag_tracking and absf(pull_raw_offset) > 0.0:
		_pin_scroll_to_active_pull_edge(max_scroll)
		return
	if scroll_vertical <= max_scroll and drag_scroll_position <= float(max_scroll):
		# scroll_vertical is the rounded position. Copy it back only when something
		# else moved the list; copying it every frame threw away the sub-pixel part,
		# so slow drags did not move and flings stopped dead below ~30 px/s.
		if absf(drag_scroll_position - float(scroll_vertical)) > 0.5:
			drag_scroll_position = float(scroll_vertical)
		drag_scroll_position = clampf(drag_scroll_position, 0.0, float(max_scroll))
		return
	velocity = 0.0
	_set_scroll_vertical_float(float(max_scroll))

func _apply_wheel_step(direction: int, factor := 1.0) -> void:
	if not content_scroll_enabled:
		_set_scroll_vertical_float(0.0)
		return
	# High-resolution wheels can send multiple fractional events per notch.
	var weight := minf(factor, 1.0) if factor > 0.0 else 1.0
	_apply_wheel_scroll_delta(float(direction) * WHEEL_STEP * weight)


func _apply_wheel_scroll_delta(scroll_delta: float) -> void:
	if drag_tracking or input_locked_by_activity_lock or absf(scroll_delta) <= 0.01: return
	_cancel_scroll_tween()
	_cancel_pull_tween()
	_set_pull_raw_offset(0.0)
	# A trackpad or browser can deliver an entire batch before the next draw.
	# Give the batch one immediate step. The remainder uses bounded inertia.
	var frame := Engine.get_process_frames()
	if wheel_frame != frame:
		wheel_frame = frame
		wheel_immediate_used = 0.0
	var budget := maxf(0.0, WHEEL_MAX_IMMEDIATE_DELTA - wheel_immediate_used)
	var immediate_delta := clampf(scroll_delta * WHEEL_MAX_IMMEDIATE_DELTA / WHEEL_STEP, -budget, budget)
	wheel_immediate_used += absf(immediate_delta)
	_clamp_to_current_content_height()
	var old_scroll := drag_scroll_position
	_set_scroll_vertical_float(old_scroll + immediate_delta)
	_emit_user_scroll_direction_from_delta(drag_scroll_position - old_scroll)
	var residual_delta := scroll_delta - immediate_delta
	if absf(residual_delta) <= 0.01:
		velocity = 0.0
		return
	# Distance under exponential decay is velocity / decay rate. Do not
	# amplify wheel input or carry momentum across a direction change.
	if velocity * scroll_delta < 0.0: velocity = 0.0
	velocity = clampf(velocity + residual_delta * INERTIA_DECAY, -FLICK_MAX_VELOCITY, FLICK_MAX_VELOCITY)
	if absf(velocity) >= 4.0:
		set_process(true)


func apply_direct_wheel_delta(delta_y: float) -> void:
	if not content_scroll_enabled:
		_set_scroll_vertical_float(0.0)
		return
	if absf(delta_y) <= 0.01: return
	var scroll_delta := clampf(delta_y, -420.0, 420.0)
	_apply_wheel_scroll_delta(scroll_delta)

func _apply_drag_delta(delta_y: float) -> void:
	if pull_resistance_enabled:
		if absf(pull_raw_offset) > 0.0:
			var next_pull_raw_offset := pull_raw_offset + delta_y
			if pull_raw_offset > 0.0 and next_pull_raw_offset < 0.0:
				next_pull_raw_offset = 0.0
			elif pull_raw_offset < 0.0 and next_pull_raw_offset > 0.0:
				next_pull_raw_offset = 0.0
			if absf(next_pull_raw_offset) > 0.0:
				_pin_scroll_to_active_pull_edge()
			_set_pull_raw_offset(next_pull_raw_offset)
			velocity = 0.0
			return
		var max_scroll := float(get_max_scroll_vertical())
		var requested_scroll := drag_scroll_position - delta_y
		if requested_scroll < 0.0:
			_set_scroll_vertical_float(0.0)
			_set_pull_raw_offset(-requested_scroll)
			velocity = 0.0
			return
		if requested_scroll > max_scroll:
			_set_scroll_vertical_float(max_scroll)
			_set_pull_raw_offset(max_scroll - requested_scroll)
			velocity = 0.0
			return
	var old_scroll := drag_scroll_position
	_set_scroll_vertical_float(drag_scroll_position - delta_y)
	_emit_user_scroll_direction_from_delta(drag_scroll_position - old_scroll)
	velocity = 0.0


func handoff_drag_scroll(press_position: Vector2, current_position: Vector2, touch_index := -1, from_header := false) -> void:
	if not is_visible_in_tree() or not content_scroll_enabled: return
	if input_locked_by_activity_lock or _modal_blocks_this_scroll(): return
	# A button in this column's fixed header can hand off before the pointer reaches the list.
	if not from_header and not _contains_global_point(press_position) and not _contains_global_point(current_position): return
	# A child can yield after the list already handled part of this drag.
	if drag_tracking and drag_touch_index >= 0 and drag_touch_index != touch_index: return
	if drag_tracking and drag_scrolling:
		# The child may report its local press a pixel away. Pointer ownership,
		# not equality of two transformed press coordinates, identifies the drag.
		drag_touch_index = touch_index
		_apply_drag_motion_position(current_position)
		get_viewport().set_input_as_handled()
		return
	_cancel_scroll_tween()
	_cancel_pull_tween()
	drag_tracking = true
	drag_scrolling = true
	drag_start = press_position
	drag_last = press_position
	vertical_drag_started.emit(touch_index)
	drag_touch_index = touch_index
	drag_scroll_position = float(scroll_vertical)
	# The control held the press for an unknown time. Only measure motion
	# arriving after the handoff, never time the entire drag as one frame.
	drag_velocity_samples.clear()
	velocity = 0.0
	child_click_suppressed = true
	_clear_pending_drag_motion()
	_apply_drag_motion_position(current_position)
	get_viewport().set_input_as_handled()


func _apply_or_queue_drag_motion(pointer_position: Vector2) -> void:
	var current_frame := Engine.get_process_frames()
	if drag_last_apply_frame == current_frame:
		drag_pending_position = pointer_position
		drag_pending_valid = true
		set_process(true)
		return
	_apply_drag_motion_position(pointer_position)


func _apply_pending_drag_motion() -> void:
	if not drag_pending_valid: return
	var pending_position := drag_pending_position
	drag_pending_valid = false
	_apply_drag_motion_position(pending_position)


func _apply_drag_motion_position(pointer_position: Vector2) -> void:
	drag_last_apply_frame = Engine.get_process_frames()
	drag_pending_valid = false
	var delta_y: float = pointer_position.y - drag_last.y
	_apply_drag_delta(delta_y)
	drag_last = pointer_position
	_record_drag_velocity_sample(pointer_position)


func _clear_pending_drag_motion() -> void:
	drag_pending_valid = false
	drag_pending_position = Vector2.ZERO
	drag_last_apply_frame = -1


func _set_scroll_vertical_float(next_value: float) -> void:
	if not content_scroll_enabled:
		drag_scroll_position = 0.0
		scroll_vertical = 0
		for child in get_children():
			if child is Control:
				var control := child as Control
				control.position.y = 0.0
		return
	drag_scroll_position = clampf(next_value, 0.0, float(get_max_scroll_vertical()))
	scroll_vertical = int(round(drag_scroll_position))

func _pin_scroll_to_active_pull_edge(max_scroll := -1) -> void:
	if max_scroll < 0:
		max_scroll = get_max_scroll_vertical()
	var boundary := 0.0 if pull_raw_offset > 0.0 else float(max_scroll)
	drag_scroll_position = boundary
	scroll_vertical = int(round(boundary))

func _contains_global_point(point: Vector2) -> bool:
	if not is_visible_in_tree() or not Rect2(global_position, size).has_point(point): return false
	# A mounted carousel neighbor must not receive wheel/drag input through a dock.
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is Control and ancestor.clip_contents and not ancestor.get_global_rect().has_point(point): return false
		ancestor = ancestor.get_parent()
	return true

func _reset_drag_velocity_samples(pointer_position: Vector2) -> void:
	drag_velocity_samples.clear()
	_record_drag_velocity_sample(pointer_position)

func _record_drag_velocity_sample(pointer_position: Vector2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	drag_velocity_samples.append({"position": pointer_position, "time": now})
	while drag_velocity_samples.size() > 2 and now - float(drag_velocity_samples[0]["time"]) > FLICK_SAMPLE_SECONDS:
		drag_velocity_samples.pop_front()

func _apply_release_velocity(_pointer_position: Vector2) -> void:
	velocity = 0.0
	if absf(pull_raw_offset) > 0.0 or drag_velocity_samples.size() < 2: return
	# Only actual motion contributes distance. A displaced lift or repeated
	# stationary samples must not relaunch a drag that has come to rest.
	var now := Time.get_ticks_msec() / 1000.0
	var last_y: float = drag_velocity_samples.back().position.y
	var i := drag_velocity_samples.size() - 2
	while i >= 0 and absf(last_y - drag_velocity_samples[i].position.y) < 2.0:
		i -= 1
	if i < 0: return
	var pause := now - float(drag_velocity_samples[i + 1].time)
	if pause >= FLICK_STOP_SECONDS: return
	var oldest: Dictionary = drag_velocity_samples[i]
	var direction := signf(last_y - oldest.position.y)
	# A reversal ends the previous flick. Don't send the list back along it.
	for index in range(i - 1, -1, -1):
		var sample: Dictionary = drag_velocity_samples[index]
		if now - float(sample.time) > FLICK_SAMPLE_SECONDS: break
		if direction * (oldest.position.y - sample.position.y) < -4.0: break
		oldest = sample
	var elapsed := now - float(oldest.time)
	if elapsed < 0.016 or elapsed > FLICK_SAMPLE_SECONDS: return
	var delta_y: float = (last_y - oldest.position.y) * (1.0 - smoothstep(0.035, FLICK_STOP_SECONDS, pause))
	var release_velocity := clampf(-delta_y / maxf(elapsed, FLICK_MIN_SAMPLE_SECONDS), -FLICK_MAX_VELOCITY, FLICK_MAX_VELOCITY)
	velocity = release_velocity if absf(release_velocity) >= FLICK_MIN_VELOCITY else 0.0
	if absf(velocity) >= 4.0:
		set_process(true)

func _modal_blocks_this_scroll() -> bool:
	var current_frame := Engine.get_process_frames()
	if modal_block_cache_frame == current_frame: return modal_block_cache_value
	modal_block_cache_frame = current_frame
	modal_block_cache_value = false
	var tree := get_tree()
	if tree == null: return false
	for node in tree.get_nodes_in_group("modal_overlay"):
		var modal := node as Control
		if modal != null and modal.visible and modal.is_visible_in_tree() and not _is_descendant_of(modal):
			modal_block_cache_value = true
			return true
	return false

func _is_descendant_of(node: Node) -> bool:
	var current: Node = self
	while current != null:
		if current == node: return true
		current = current.get_parent()
	return false

func get_max_scroll_vertical() -> int:
	if not content_scroll_enabled: return 0
	# A second input can arrive before the next frame. Once we scroll back,
	# that portion of the outgoing barrier must no longer be reachable.
	if retained_scroll_position > 0 and scroll_vertical < retained_scroll_position:
		retained_scroll_position = scroll_vertical if max_scroll_override >= 0 and scroll_vertical > max_scroll_override else 0
		max_scroll_cache_frame = -1
	var current_frame := Engine.get_process_frames()
	if max_scroll_cache_frame == current_frame: return max_scroll_cache_value
	var scroll_bar := get_v_scroll_bar()
	var natural_max := 0
	if scroll_bar != null:
		natural_max = maxi(0, int(ceil(scroll_bar.max_value - scroll_bar.page)))
	else:
		var max_scroll: float = 0.0
		for child in get_children():
			if child is Control:
				var control := child as Control
				if not control.visible or control.is_queued_for_deletion(): continue
				max_scroll = maxf(max_scroll, control.position.y + control.size.y)
		natural_max = maxi(0, int(ceil(max_scroll - size.y)))
	if max_scroll_override >= 0:
		max_scroll_cache_value = mini(natural_max, maxi(max_scroll_override, retained_scroll_position))
	else:
		max_scroll_cache_value = natural_max
	max_scroll_cache_frame = current_frame
	return max_scroll_cache_value

func scroll_to_vertical(target: int, duration := 0.26, transition := Tween.TRANS_CUBIC, ease_type := Tween.EASE_OUT) -> void:
	_cancel_scroll_tween()
	velocity = 0.0
	if not content_scroll_enabled:
		_set_scroll_vertical_float(0.0)
		return
	var clamped_target := clampi(target, 0, get_max_scroll_vertical())
	if duration <= 0.0:
		drag_scroll_position = float(clamped_target)
		scroll_vertical = clamped_target
		return
	scroll_tween = create_tween()
	scroll_tween.tween_method(_set_scroll_vertical_float, float(scroll_vertical), float(clamped_target), duration).set_trans(transition).set_ease(ease_type)
	scroll_tween.finished.connect(_finish_scroll_to_vertical.bind(clamped_target))

func _finish_scroll_to_vertical(clamped_target: int) -> void:
	_set_scroll_vertical_float(float(clamped_target))
	scroll_tween = null

func is_child_click_suppressed() -> bool:
	return child_click_suppressed or drag_scrolling or absf(velocity) >= 4.0

func prepare_child_tap() -> void:
	child_click_suppressed = false
	drag_scrolling = false
	velocity = 0.0
	_cancel_scroll_tween()

func _clear_child_click_suppression() -> void:
	child_click_suppressed = false

func _cancel_scroll_tween() -> void:
	if scroll_tween != null and scroll_tween.is_valid():
		scroll_tween.kill()
		drag_scroll_position = float(scroll_vertical)
	scroll_tween = null

func _emit_user_scroll_direction_from_delta(delta: float) -> void:
	if absf(delta) < 0.5: return
	user_scroll_direction.emit(1 if delta > 0.0 else -1)

func _set_pull_raw_offset(next_raw_offset: float) -> void:
	_capture_pull_anchor_position()
	pull_raw_offset = next_raw_offset
	var direction := signf(pull_raw_offset)
	pull_offset = direction * PULL_RESISTANCE_MAX * (1.0 - exp(-absf(pull_raw_offset) / PULL_RESISTANCE_MAX))
	position.y = pull_anchor_position_y + pull_offset
	pull_offset_changed.emit(pull_offset)
	if absf(pull_offset) <= 0.0 and pull_tween == null:
		pull_anchor_position_valid = false

func _snap_pull_offset() -> void:
	if not pull_resistance_enabled and absf(pull_offset) <= 0.0:
		pull_raw_offset = 0.0
		pull_offset = 0.0
		pull_anchor_position_valid = false
		return
	if absf(pull_offset) <= 0.0:
		_set_pull_raw_offset(0.0)
		return
	_cancel_pull_tween()
	velocity = 0.0
	_capture_pull_anchor_position()
	pull_raw_offset = 0.0
	pull_offset_changed.emit(0.0)
	pull_tween = create_tween()
	pull_tween.tween_property(self, "position:y", pull_anchor_position_y, PULL_SNAP_SECONDS).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	pull_tween.finished.connect(_finish_pull_snap)

func _finish_pull_snap() -> void:
	pull_offset = 0.0
	pull_raw_offset = 0.0
	position.y = pull_anchor_position_y
	pull_anchor_position_valid = false
	pull_tween = null

func _cancel_pull_tween() -> void:
	if pull_tween != null and pull_tween.is_valid():
		pull_tween.kill()
		_capture_pull_anchor_position()
		pull_offset = position.y - pull_anchor_position_y
		var pull_pct := clampf(absf(pull_offset) / PULL_RESISTANCE_MAX, 0.0, 0.98)
		pull_raw_offset = signf(pull_offset) * -PULL_RESISTANCE_MAX * log(1.0 - pull_pct)
	pull_tween = null

func _capture_pull_anchor_position() -> void:
	if pull_anchor_position_valid: return
	pull_anchor_position_y = position.y - pull_offset
	pull_anchor_position_valid = true


