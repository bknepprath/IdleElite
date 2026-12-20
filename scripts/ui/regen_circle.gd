extends Control

const PassiveModulesRuntime = preload("res://scripts/gameplay/passive_modules_runtime.gd")
const SkillState = preload("res://scripts/progression/skill_state.gd")
const ThemeStyles = preload("res://scripts/ui/theme_styles.gd")

const PAPER_BUTTON_OUTLINE_WIDTH := 9.0
const REGEN_FADE_SECONDS := 0.15
const STAMINA_GAUGE_POP_SCALE := Vector2(1.018, 1.018)
const STAMINA_GAUGE_SETTLE_SCALE := Vector2(0.997, 0.997)

const VALUE_EPSILON := 0.0015
const RING_ARC_SEGMENTS := 40
const REGEN_ARC_SEGMENTS := 128
const BEVEL_ARC_SEGMENTS := 32
const LIQUID_FILL_ROWS := 42
const FULL_LIQUID_FILL_ROWS := 48
const SURFACE_OVAL_ROWS := 14
const CENTER_NUMBER_STROKE_SCALE := 36.0
const CENTER_NUMBER_STROKE_MIN := 13
const CENTER_DENOMINATOR_Y_OFFSET := 150.0
const DENOMINATOR_SYMBOL_PATH := "res://assets/content/ui/infochip-symbol-stamina-outlined.png"
# Symbol box height relative to the denominator font; the bolt fills ~80% of its box.
const DENOMINATOR_SYMBOL_SCALE := 0.95
const DENOMINATOR_SYMBOL_GAP := 2.0
const LIQUID_EDGE_INSET_SCALE := 2.4
const LIQUID_EDGE_SEAL_WIDTH_SCALE := 4.8
const THEME_COLOR_EASE_SPEED := 7.5
const THEME_COLOR_EPSILON := 0.002
const FIREPIT_WARMTH_COLOR := Color("#ff8f2b")

var value := 0.0
var target_value := 0.0
# Only the height of the liquid is eased. The readout uses the live balance.
var displayed_current := 0.0
var target_current := 0.0
var current := 0
var maximum := 1
var show_decimal := true
var dark_mode := false
var theme_color := Color("#36b8e8")
var target_theme_color := Color("#36b8e8")
var regen_ring_color := Color("#36b8e8")
var target_regen_ring_color := Color("#36b8e8")
var firepit_warmth := 0.0
var theme_color_initialized := false
var value_initialized := false
var stamina_initialized := false
var intro_fill_lock := false
var reset_remaining := 0.0
var _skill := ""
var _bank: Dictionary
var _stamina: Dictionary
var readout_font: Font
static var compact_readout: Font
static var denominator_symbol: Texture2D
static var candy_swirl: Texture2D
var candy_overfilled := false
var _glass_bowl_texture: ImageTexture
var _glass_bowl_cached_size := Vector2.ZERO
var _pop_tween: Tween

func _ready() -> void:
	readout_font = ThemeStyles.readout_font()
	set_process(false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_invalidate_glass_bowl_cache()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree():
		if not is_visible_in_tree():
			set_process(false)
		elif not _skill.is_empty():
			_read_stamina(maximum, true, true)
			_ensure_animation_process()

func sync_for_skill(host, skill_id: String, instant := false) -> void:
	if not is_instance_valid(self) or not is_inside_tree(): return
	var bind := skill_id != _skill or not is_same(_bank, host.stamina_bank) or not is_same(_stamina, host.stamina)
	var sleeping := not is_processing()
	_skill = skill_id
	_stamina = host.stamina
	_bank = host.stamina_bank
	_read_stamina(SkillState.max_stamina(host, skill_id), instant, bind or not is_visible_in_tree())
	# A full, idle gauge only rejoins the process list on the next frame.
	# Start the handoff now so the following frame already advances the fade.
	if sleeping and value != target_value and _advance_ring(0.0):
		queue_redraw()
	set_dark_mode(host.dark_mode_enabled)
	var skill_color := ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	if not theme_color_initialized or not target_theme_color.is_equal_approx(skill_color):
		set_theme_color(skill_color)
	set_regen_ring_color(host.material_runtime.color("honey") if host._action_runtime().player_has_stamina_honey() else skill_color, instant)
	set_firepit_warmth(host._passive_modules_runtime().firepit_stamina_regen_bonus(skill_id, host._unix_now()) / (PassiveModulesRuntime.FIREPIT_STAMINA_REGEN_PER_TIER * float(PassiveModulesRuntime.FIREPIT_MAX_HEAT_TIER)))
	set_show_decimal(host.show_stamina_decimal)

func _invalidate_glass_bowl_cache() -> void:
	_glass_bowl_texture = null
	_glass_bowl_cached_size = Vector2.ZERO

func play_pop() -> void:
	clear_pop_tween()
	pivot_offset = size * 0.5
	scale = Vector2.ONE
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "scale", STAMINA_GAUGE_POP_SCALE, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pop_tween.tween_property(self, "scale", STAMINA_GAUGE_SETTLE_SCALE, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_pop_tween.tween_property(self, "scale", Vector2.ONE, 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop_tween.finished.connect(_finish_stamina_gauge_pop_tween)

func clear_pop_tween() -> void:
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	scale = Vector2.ONE
	_pop_tween = null

func play_fail_shake() -> void:
	var tween_meta_key := "stamina_eat_fail_tween"
	var rest_position_meta_key := "stamina_eat_fail_rest_position"
	var rest_rotation_meta_key := "stamina_eat_fail_rest_rotation"
	var base_position := position
	if has_meta(rest_position_meta_key):
		var raw_position = get_meta(rest_position_meta_key)
		if raw_position is Vector2:
			base_position = raw_position
	else:
		set_meta(rest_position_meta_key, base_position)
	var base_rotation := rotation
	if has_meta(rest_rotation_meta_key):
		base_rotation = float(get_meta(rest_rotation_meta_key))
	else:
		set_meta(rest_rotation_meta_key, base_rotation)
	_kill_meta_tween(tween_meta_key)
	pivot_offset = size * 0.5
	position = base_position
	rotation = base_rotation
	modulate = Color(1.0, 1.0, 1.0, modulate.a)
	var direction := -1.0 if randf() < 0.5 else 1.0
	var tween := create_tween()
	set_meta(tween_meta_key, tween)
	tween.set_parallel(true)
	tween.tween_method(_apply_stamina_fail_shake_frame.bind(base_position, base_rotation, direction), 0.0, 1.0, 0.36).set_trans(Tween.TRANS_LINEAR)
	tween.finished.connect(_finish_stamina_fail_shake.bind(base_position, base_rotation, tween_meta_key, rest_position_meta_key, rest_rotation_meta_key))

func _apply_stamina_fail_shake_frame(progress: float, base_position: Vector2, base_rotation: float, direction: float) -> void:
	var remaining := 1.0 - progress
	var wave := sin(progress * PI * 7.0) * remaining * direction
	position = base_position + Vector2(wave * 7.0, absf(wave) * 1.5)
	rotation = base_rotation + wave * 0.035

func _finish_stamina_fail_shake(base_position: Vector2, base_rotation: float, tween_meta_key: String, rest_position_meta_key: String, rest_rotation_meta_key: String) -> void:
	position = base_position
	rotation = base_rotation
	modulate = Color(1.0, 1.0, 1.0, modulate.a)
	if has_meta(tween_meta_key):
		remove_meta(tween_meta_key)
	if has_meta(rest_position_meta_key):
		remove_meta(rest_position_meta_key)
	if has_meta(rest_rotation_meta_key):
		remove_meta(rest_rotation_meta_key)

func _finish_stamina_gauge_pop_tween() -> void:
	_pop_tween = null

func _kill_meta_tween(meta_name: String) -> void:
	if not has_meta(meta_name): return
	var tween := get_meta(meta_name) as Tween
	if tween != null and tween.is_valid():
		tween.kill()
	remove_meta(meta_name)

func _read_stamina(capacity: int, instant: bool, bind: bool) -> void:
	# The game advances the bank every frame. Sample that same clock here,
	# independently of the slower refresh for labels and colors.
	var amount := SkillState.stamina_with_capacity(_stamina, _skill, capacity)
	var full := amount >= float(capacity) - 0.0001
	var fraction := 1.0 if full else clampf(float(_bank.get(_skill, 0.0)) / SkillState.STAMINA_REGEN_SECONDS, 0.0, 1.0)
	# Candy can leave less than one extra point after a fractional cost.
	# Keep its fill until the actual balance returns to the cap.
	if candy_overfilled != (amount > capacity):
		candy_overfilled = amount > capacity
		queue_redraw()
	if full: amount = maxf(capacity, floorf(amount))
	if bind or instant or amount != target_current or capacity != maximum:
		# A routine label refresh must not cut an in-progress fill short.
		var snap_liquid := bind or (instant and (full or capacity != maximum))
		set_stamina(floori(amount), capacity, snap_liquid, amount - floorf(amount))
	_set_regen_target(fraction, bind)

func set_value(next_value: float, instant := false) -> void:
	# A direct value has no live bank until sync_for_skill binds one again.
	_skill = ""
	_set_regen_target(clampf(next_value, 0.0, 1.0), instant)

func _set_regen_target(fraction: float, snap: bool) -> void:
	target_value = fraction
	if snap or not value_initialized:
		value_initialized = true
		reset_remaining = 0.0
		value = target_value
		queue_redraw()
	if value != target_value or (not _skill.is_empty() and target_value < 1.0):
		_ensure_animation_process()

func _ensure_animation_process() -> void:
	if intro_fill_lock or not is_visible_in_tree(): return
	if not is_processing():
		set_process(true)

func _maybe_sleep_animation_process() -> void:
	if reset_remaining > 0.0 or value != target_value: return
	if not _skill.is_empty() and target_value < 1.0: return
	if absf(displayed_current - target_current) > 0.01: return
	if _color_delta(theme_color, target_theme_color) > THEME_COLOR_EPSILON: return
	if _color_delta(regen_ring_color, target_regen_ring_color) > THEME_COLOR_EPSILON: return
	set_process(false)

func _completed_ring_opacity() -> float:
	return smoothstep(0.0, REGEN_FADE_SECONDS, reset_remaining)

func _process(delta: float) -> void:
	if not _skill.is_empty():
		_read_stamina(maximum, false, false)
	var ring_changed := _advance_ring(delta)
	var eased_current := _ease_to(displayed_current, target_current, 17.5, delta)
	if absf(eased_current - target_current) <= 0.01:
		eased_current = target_current
	var color_changed := _update_theme_color(delta)
	if ring_changed or eased_current != displayed_current or color_changed:
		displayed_current = eased_current
		queue_redraw()
	_maybe_sleep_animation_process()

func _advance_ring(delta: float) -> bool:
	var fading := reset_remaining > 0.0
	if target_value >= 1.0:
		reset_remaining = 0.0
	elif value - target_value > 0.5:
		# Only the finished lap fades. The new stroke is already moving from
		# twelve o'clock, including any fraction earned on the crossing frame.
		reset_remaining = REGEN_FADE_SECONDS
	elif fading:
		reset_remaining = maxf(0.0, reset_remaining - delta)
	var changed := fading or target_value != value
	value = target_value
	return changed

func _ease_to(from: float, to: float, speed: float, delta: float) -> float:
	if delta <= 0.0: return from
	return lerpf(from, to, 1.0 - exp(-speed * delta))

func _ease_color_to(from: Color, to: Color, speed: float, delta: float) -> Color:
	var weight := 1.0 - exp(-speed * maxf(0.0, delta))
	return from.lerp(to, weight)

func _color_delta(a: Color, b: Color) -> float:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), maxf(absf(a.b - b.b), absf(a.a - b.a)))

func _update_theme_color(delta: float) -> bool:
	var changed := false
	if _color_delta(theme_color, target_theme_color) <= THEME_COLOR_EPSILON:
		if _color_delta(theme_color, target_theme_color) > 0.0:
			theme_color = target_theme_color
			changed = true
	else:
		var next_color := _ease_color_to(theme_color, target_theme_color, THEME_COLOR_EASE_SPEED, delta)
		changed = _color_delta(theme_color, next_color) > 0.0001
		theme_color = next_color
	if _color_delta(regen_ring_color, target_regen_ring_color) <= THEME_COLOR_EPSILON:
		if _color_delta(regen_ring_color, target_regen_ring_color) > 0.0:
			regen_ring_color = target_regen_ring_color
			changed = true
	else:
		var next_ring_color := _ease_color_to(regen_ring_color, target_regen_ring_color, THEME_COLOR_EASE_SPEED, delta)
		changed = changed or _color_delta(regen_ring_color, next_ring_color) > 0.0001
		regen_ring_color = next_ring_color
	return changed

func set_theme_color(next_color: Color, instant := false) -> void:
	if theme_color_initialized and target_theme_color.is_equal_approx(next_color) and target_regen_ring_color.is_equal_approx(next_color) and (not instant or (theme_color.is_equal_approx(next_color) and regen_ring_color.is_equal_approx(next_color))):
		return
	target_theme_color = next_color
	target_regen_ring_color = next_color
	if instant or not theme_color_initialized:
		theme_color = next_color
		regen_ring_color = next_color
		theme_color_initialized = true
		queue_redraw()
		_maybe_sleep_animation_process()
		return
	theme_color_initialized = true
	queue_redraw()
	_ensure_animation_process()

func set_regen_ring_color(next_color: Color, instant := false) -> void:
	if theme_color_initialized and target_regen_ring_color.is_equal_approx(next_color) and (not instant or regen_ring_color.is_equal_approx(next_color)):
		return
	target_regen_ring_color = next_color
	if instant or not theme_color_initialized:
		regen_ring_color = next_color
		queue_redraw()
		_maybe_sleep_animation_process()
		return
	queue_redraw()
	_ensure_animation_process()

func set_firepit_warmth(next_warmth: float) -> void:
	var clamped_warmth := clampf(next_warmth, 0.0, 1.0)
	if absf(firepit_warmth - clamped_warmth) <= 0.002: return
	firepit_warmth = clamped_warmth
	queue_redraw()

func set_show_decimal(enabled: bool) -> void:
	if show_decimal == enabled: return
	show_decimal = enabled
	queue_redraw()

func set_dark_mode(enabled: bool) -> void:
	if dark_mode == enabled: return
	dark_mode = enabled
	queue_redraw()

func set_stamina(next_current: int, next_maximum: int, instant := false, regen_fraction := 0.0) -> void:
	var next_current_clamped := maxi(0, next_current)
	var next_maximum_clamped := maxi(1, next_maximum)
	var next_target_current := clampf(float(next_current_clamped) + clampf(regen_fraction, 0.0, 1.0), 0.0, float(next_maximum_clamped) + 15.0)
	if (
		stamina_initialized
		and current == next_current_clamped
		and maximum == next_maximum_clamped
		and target_current == next_target_current
		and (not instant or absf(displayed_current - next_target_current) <= 0.01)
	):
		if not instant and absf(displayed_current - target_current) > 0.01:
			_ensure_animation_process()
		else:
			_maybe_sleep_animation_process()
		return
	current = next_current_clamped
	maximum = next_maximum_clamped
	target_current = next_target_current
	if instant or not stamina_initialized:
		displayed_current = target_current
		stamina_initialized = true
	queue_redraw()
	_ensure_animation_process()

func _draw() -> void:
	var center := size * 0.5
	var draw_scale := minf(size.x, size.y) / 552.0
	var outer_radius := minf(size.x, size.y) * 0.5
	var gauge_stroke := PAPER_BUTTON_OUTLINE_WIDTH * draw_scale
	var ring_width := 30.0 * draw_scale
	var ring_radius := outer_radius - ring_width * 0.5
	var ring_inner_radius := ring_radius - ring_width * 0.5
	var inner_radius := ring_inner_radius - gauge_stroke
	if reset_remaining > 0.0:
		_draw_regen_progress_arc(center, ring_radius, 1.0, ring_width, _completed_ring_opacity())
	if value > 0.0:
		_draw_regen_progress_arc(center, ring_radius, value, ring_width)
	_draw_inner_fill(center, inner_radius, draw_scale)
	_draw_inner_bevel(center, inner_radius, draw_scale)
	_draw_liquid_edge_seal(center, inner_radius, draw_scale)
	draw_arc(center, inner_radius + gauge_stroke * 0.5, -PI * 0.5, PI * 1.5, RING_ARC_SEGMENTS, Color("#171615"), gauge_stroke, true)
	_draw_center_text(center)

func _draw_regen_progress_arc(center: Vector2, radius: float, visible_value: float, width: float, opacity := 1.0) -> void:
	var start_angle := -PI * 0.5
	var sweep := TAU * clampf(visible_value, 0.0, 1.0)
	var segments := maxi(1, ceili(visible_value * REGEN_ARC_SEGMENTS))
	if firepit_warmth <= 0.002 or visible_value <= 0.20:
		# A subpixel arc can fall between pixel centers. Paint its coverage
		# on the first pixel until the sweep can be rasterized directly.
		var ink := regen_ring_color
		ink.a *= opacity
		var length := radius * sweep
		if length < 1.0:
			sweep = 1.0 / maxf(radius, 1.0)
			ink.a *= length
		draw_arc(center, radius, start_angle, start_angle + sweep, segments + 1, ink, width, true)
		return
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for segment in range(segments + 1):
		var angle := start_angle + sweep * float(segment) / float(segments)
		points.append(center + Vector2.from_angle(angle) * radius)
		var ink := _firepit_regen_ring_color(angle)
		ink.a *= opacity
		colors.append(ink)
	draw_polyline_colors(points, colors, width, true)

func _firepit_regen_ring_color(angle: float) -> Color:
	var visual_warmth := lerpf(0.82, 1.0, firepit_warmth)
	var lower_strength := smoothstep(-0.08, 0.42, sin(angle))
	var warmth := FIREPIT_WARMTH_COLOR.lerp(Color("#ffd27a"), 0.10 * (1.0 - lower_strength))
	return regen_ring_color.lerp(warmth, clampf(lower_strength * visual_warmth, 0.0, 1.0))

func _draw_inner_fill(center: Vector2, radius: float, draw_scale: float) -> void:
	var pct := clampf(displayed_current / float(maximum), 0.0, 1.0)
	if pct <= VALUE_EPSILON: return
	var fill_radius := maxf(1.0, radius - LIQUID_EDGE_INSET_SCALE * draw_scale)
	if candy_overfilled:
		if candy_swirl == null: candy_swirl = load("res://assets/content/events/halloween/swirl.tres")
		var points := PackedVector2Array()
		var uvs := PackedVector2Array()
		var atlas := candy_swirl as AtlasTexture
		# Authored source rectangle; circular geometry clips the generated fill.
		for index in range(64):
			var direction := Vector2.from_angle(TAU * float(index) / 64.0)
			points.append(center + direction * fill_radius)
			uvs.append((atlas.region.get_center() + direction * atlas.region.size * 0.5) / atlas.atlas.get_size())
		draw_polygon(points, PackedColorArray([Color.WHITE]), uvs, atlas.atlas)
		return
	if pct >= 0.995:
		_draw_full_liquid_sphere(center, fill_radius)
		return
	var fill_top := center.y + fill_radius - fill_radius * 2.0 * pct
	var fill_bottom := center.y + fill_radius
	var top_color := theme_color.lerp(Color.BLACK, 0.03)
	var bottom_color := theme_color.lerp(Color.BLACK, 0.26)
	var surface_half_width := sqrt(maxf(0.0, fill_radius * fill_radius - pow(fill_top - center.y, 2.0))) * 0.97
	var surface_curve_depth := clampf(fill_radius * 0.075, 4.0, 9.5)
	var surface_height := surface_curve_depth * smoothstep(0.0, 1.0, displayed_current) * (1.0 - smoothstep(0.94, 0.99, pct))
	_draw_liquid_segment(center, fill_radius, fill_top, fill_bottom, top_color, bottom_color)
	if surface_height > 0.5:
		_draw_liquid_surface_oval(center, fill_radius, fill_top, surface_half_width, surface_height, draw_scale)

func _draw_full_liquid_sphere(center: Vector2, radius: float) -> void:
	if radius <= 1.0: return
	var top_color := theme_color.lerp(Color.BLACK, 0.03)
	var bottom_color := theme_color.lerp(Color.BLACK, 0.28)
	var rows := maxi(8, FULL_LIQUID_FILL_ROWS)
	var row_width := maxf(1.0, (radius * 2.0) / float(rows) + 1.25)
	for i in range(rows + 1):
		var y := lerpf(center.y - radius, center.y + radius, float(i) / float(rows))
		var dy := y - center.y
		var chord := sqrt(maxf(0.0, radius * radius - dy * dy))
		var depth := clampf((dy / radius + 1.0) * 0.5, 0.0, 1.0)
		var fill_color := top_color.lerp(bottom_color, depth)
		draw_line(Vector2(center.x - chord, y), Vector2(center.x + chord, y), fill_color, row_width, true)

func _draw_liquid_segment(center: Vector2, radius: float, fill_top: float, fill_bottom: float, top_color: Color, bottom_color: Color) -> void:
	if radius <= 1.0 or fill_bottom <= fill_top: return
	var rows := maxi(8, LIQUID_FILL_ROWS)
	var row_width := maxf(1.0, (fill_bottom - fill_top) / float(rows) + 1.25)
	for i in range(rows + 1):
		var depth := float(i) / float(rows)
		var y := lerpf(fill_top, fill_bottom, depth)
		var dy := y - center.y
		var chord := sqrt(maxf(0.0, radius * radius - dy * dy))
		if chord <= 0.5: continue
		var fill_color := top_color.lerp(bottom_color, depth * 0.78)
		draw_line(Vector2(center.x - chord, y), Vector2(center.x + chord, y), fill_color, row_width, true)
		var edge_shadow := Color(0.03, 0.02, 0.03, 0.12 * depth)
		draw_line(Vector2(center.x - chord, y), Vector2(center.x - chord * 0.76, y), edge_shadow, row_width, true)
		draw_line(Vector2(center.x + chord * 0.76, y), Vector2(center.x + chord, y), edge_shadow, row_width, true)

func _draw_liquid_surface_oval(center: Vector2, radius: float, y_center: float, half_width: float, half_height: float, _draw_scale: float) -> void:
	if radius <= 1.0 or half_width <= 0.5 or half_height <= 0.5: return
	var oval_center := Vector2(center.x, y_center)
	var surface_color := theme_color.lerp(Color.WHITE, 0.16)
	var rim_shadow := theme_color.lerp(Color.BLACK, 0.18)
	rim_shadow.a = 0.18
	var rows := maxi(4, SURFACE_OVAL_ROWS)
	var row_width := maxf(1.0, (half_height * 2.0) / float(rows) + 1.0)
	for i in range(rows + 1):
		var y := lerpf(oval_center.y - half_height, oval_center.y + half_height, float(i) / float(rows))
		var normalized := (y - oval_center.y) / maxf(1.0, half_height)
		var ellipse_half := half_width * sqrt(maxf(0.0, 1.0 - normalized * normalized))
		var circle_half := sqrt(maxf(0.0, radius * radius - pow(y - center.y, 2.0)))
		var half := minf(ellipse_half, circle_half)
		if half <= 0.5: continue
		var row_color := surface_color
		if normalized < -0.42:
			var rim_t := clampf((-0.42 - normalized) / 0.58, 0.0, 1.0)
			row_color = surface_color.lerp(rim_shadow, rim_t * 0.28)
		draw_line(Vector2(oval_center.x - half, y), Vector2(oval_center.x + half, y), row_color, row_width, true)

func _draw_inner_bevel(center: Vector2, radius: float, draw_scale: float) -> void:
	var bevel_radius := radius - 8.0 * draw_scale
	draw_arc(center, bevel_radius, PI * 0.12, PI * 0.88, BEVEL_ARC_SEGMENTS, Color(0.05, 0.04, 0.03, 0.14), maxf(4.0, 8.0 * draw_scale), true)
	draw_arc(center, bevel_radius - 5.0 * draw_scale, PI * 0.18, PI * 0.82, BEVEL_ARC_SEGMENTS, Color(0.05, 0.04, 0.03, 0.07), maxf(3.0, 5.0 * draw_scale), true)
	draw_arc(center, bevel_radius, PI * 1.12, PI * 1.88, BEVEL_ARC_SEGMENTS, Color(1, 1, 1, 0.13), maxf(2.0, 3.5 * draw_scale), true)

func _draw_liquid_edge_seal(center: Vector2, radius: float, draw_scale: float) -> void:
	var seal_width := LIQUID_EDGE_SEAL_WIDTH_SCALE * draw_scale
	var seal_radius := radius - seal_width * 0.50 + 0.6 * draw_scale
	if seal_radius <= 1.0 or seal_width <= 0.5: return
	draw_arc(center, seal_radius, -PI * 0.5, PI * 1.5, RING_ARC_SEGMENTS, Color("#171615"), seal_width, true)

func _draw_center_text(center: Vector2) -> void:
	var font := readout_font if readout_font != null else ThemeDB.fallback_font
	var min_size := minf(size.x, size.y)
	var draw_scale := min_size / 552.0
	var max_text_width := min_size * 0.72
	var number_parts := _stamina_display_number_parts()
	var current_text := str(number_parts.get("main", str(clampi(current, 0, maximum))))
	var decimal_text := str(number_parts.get("suffix", ""))
	var current_font := font
	if min_size < 190.0 and not decimal_text.is_empty():
		if not compact_readout: compact_readout = ThemeStyles.readout_font(true)
		current_font = compact_readout
		max_text_width = min_size * 0.62
	var large := ThemeStyles.fit_font_size(current_font, current_text, maxi(64, int(min_size * 0.34)), 48, max_text_width)
	var small_text := str(maximum)
	var small := ThemeStyles.fit_font_size(font, small_text, maxi(48, int(min_size * 0.13)), 48, max_text_width)
	var current_center_y := center.y - 22.0 * draw_scale
	var divider_y := center.y + 91.0 * draw_scale
	var max_center_y := center.y + CENTER_DENOMINATOR_Y_OFFSET * draw_scale
	# The menu keeps a full-size denominator in a smaller gauge.
	if min_size < 230.0:
		current_center_y = center.y - 24
		divider_y = center.y + 6
		max_center_y = center.y + 31
	var current_stroke := maxi(CENTER_NUMBER_STROKE_MIN, int(round(CENTER_NUMBER_STROKE_SCALE * draw_scale)))
	ThemeStyles.draw_gauge_number(self, current_font, current_text, decimal_text, Vector2(center.x, current_center_y), large, Color.WHITE, current_stroke, max_text_width)
	_draw_center_divider(center, divider_y, 106.0 * draw_scale, draw_scale)
	_draw_denominator_with_symbol(font, small_text, Vector2(center.x, max_center_y), small, draw_scale)

# Max stamina with a small bolt after it, centred together, so the fraction reads as stamina.
func _draw_denominator_with_symbol(font: Font, text: String, center: Vector2, font_size: int, draw_scale: float) -> void:
	if denominator_symbol == null and ResourceLoader.exists(DENOMINATOR_SYMBOL_PATH):
		denominator_symbol = load(DENOMINATOR_SYMBOL_PATH) as Texture2D
	if denominator_symbol == null:
		ThemeStyles.draw_gauge_number(self, font, text, "", center, font_size, Color.WHITE, 10)
		return
	var symbol_size := float(font_size) * DENOMINATOR_SYMBOL_SCALE
	if minf(size.x, size.y) < 190.0: symbol_size = 36.0
	var gap := DENOMINATOR_SYMBOL_GAP * draw_scale
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var left := center.x - (text_width + gap + symbol_size) * 0.5
	ThemeStyles.draw_gauge_number(self, font, text, "", Vector2(left + text_width * 0.5, center.y), font_size, Color.WHITE, 10)
	draw_texture_rect(denominator_symbol, Rect2(Vector2(left + text_width + gap, center.y - symbol_size * 0.5), Vector2(symbol_size, symbol_size)), false)

func _readout_denominator_color() -> Color:
	return Color.WHITE if dark_mode else Color(0, 0, 0, 0.8)

func _stamina_display_number_parts() -> Dictionary:
	var display_value := clampf(target_current, 0.0, float(maximum) + 15.0)
	var shown_current := clampi(int(floor(display_value)), 0, maximum + 15)
	if not show_decimal:
		return {"main": str(shown_current), "suffix": ""}
	if shown_current >= maximum:
		return {"main": str(shown_current), "suffix": ""}
	var decimal_digit := clampi(int(floor((display_value - float(shown_current)) * 10.0 + 0.0001)), 0, 9)
	return {
		"main": str(shown_current),
		"suffix": ".%d" % decimal_digit
	}


func _draw_center_divider(center: Vector2, y: float, width: float, draw_scale: float) -> void:
	var start := Vector2(center.x - width * 0.5, y)
	var finish := Vector2(center.x + width * 0.5, y)
	var line_width := maxf(2.0, 4.5 * draw_scale)
	var line_color := _readout_denominator_color()
	draw_line(start, finish, line_color, line_width, true)
	draw_circle(start, line_width * 0.5, line_color)
	draw_circle(finish, line_width * 0.5, line_color)
