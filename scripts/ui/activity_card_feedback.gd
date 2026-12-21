extends RefCounted

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
const ActivityCardBorder = preload("res://scripts/ui/activity_card_border.gd")
const ActivityCardDepth = preload("res://scripts/ui/activity_card_depth.gd")
const ActivityCardStyles = preload("res://scripts/ui/activity_card_styles.gd")
const ActivityUnlockCeremonySurface = preload("res://scripts/ui/activity_unlock_ceremony_surface.gd")
const AchievementPresentation = preload("res://scripts/achievements/presentation.gd")
const CleanProgressBar = preload("res://scripts/ui/clean_progress_bar.gd")
const MasteryState = preload("res://scripts/progression/mastery_state.gd")
const ACTION_CARD_MEDAL_STANDARD_SIZE := Vector2(92.34, 92.34)
const ACTION_CARD_MEDAL_COMPACT_SIZE := Vector2(76, 76)
const ACTION_CARD_MEDAL_CORNER_INSET := Vector2(12, 9)
const MEDAL_AWARD_SCALE := 1.48
const MEDAL_AWARD_TILT := -13.0
const ACTION_CARD_MEDAL_WINGED_SIZES := {
	9: Vector2(165.24, 92.34),
	10: Vector2(145.314, 92.34),
	19: Vector2(163.782, 114.21),
	20: Vector2(163.296, 114.21),
}
class _MedalShineSlash:
	extends Control

	const EDGE_INSET := 1.0

	var shine_color := Color.WHITE
	var progress := 0.0
	var line_width := 14.0

	static func face_rect(slot: Vector2, art: Vector2, rank: int) -> Rect2:
		# Match KEEP_ASPECT_CENTERED. A shield leaves room on either side
		# and a winged medal leaves room above and below in a square slot.
		if art.x <= 0.0 or art.y <= 0.0: return Rect2()
		var fitted := art * minf(slot.x / art.x, slot.y / art.y)
		var shield := rank >= AchievementPresentation.ELITE_MEDAL_FIRST_LEVEL
		var center := (slot - fitted) * 0.5 + fitted * Vector2(0.5, 0.44 if shield else 0.5)
		var fraction := 0.30 if rank >= 19 else (0.35 if shield else 0.40)
		var radius := maxf(0.0, minf(fitted.x, fitted.y) * fraction - EDGE_INSET)
		return Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)

	func set_progress(next_progress: float) -> void:
		progress = clampf(next_progress, 0.0, 1.0)
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		if size.x <= 1.0 or progress <= 0.0 or progress >= 1.0: return
		var center := size * 0.5
		var radius := center.x
		# Start and end with even the widest band fully clear of the face.
		var reach := radius + line_width * 1.6
		var sweep := lerpf(-reach, reach, progress)
		_draw_coin_clipped_band(center, radius, sweep, line_width * 3.2, Color(shine_color.r, shine_color.g, shine_color.b, shine_color.a * 0.16))
		_draw_coin_clipped_band(center, radius, sweep, line_width * 1.85, Color(shine_color.r, shine_color.g, shine_color.b, shine_color.a * 0.42))
		_draw_coin_clipped_band(center, radius, sweep, line_width * 0.58, Color(shine_color.r, shine_color.g, shine_color.b, shine_color.a * 0.92))

	func _draw_coin_clipped_band(center: Vector2, radius: float, sweep: float, width: float, color: Color) -> void:
		var shape := band_polygon(center, radius, sweep, width)
		if shape.size() >= 3: draw_colored_polygon(shape, color)

	# Intersect one diagonal band with the two arcs of the medal face. The
	# single polygon has uniform opacity, including at fractional UI scales.
	static func band_polygon(center: Vector2, radius: float, sweep: float, width: float) -> PackedVector2Array:
		var points := PackedVector2Array()
		var lower := maxf(-radius, sweep - width * 0.5)
		var upper := minf(radius, sweep + width * 0.5)
		if upper - lower < 0.1: return points
		var start := acos(upper / radius)
		var end := acos(lower / radius)
		var steps := maxi(2, ceili((end - start) * 8.0))
		for i in range(steps + 1):
			var angle := lerpf(start, end, float(i) / steps)
			points.append(center + Vector2.from_angle(PI * 0.25 + angle) * radius)
		# Do not add coincident vertices at the tips.
		for i in range(steps, -1, -1):
			if (i == steps and lower == -radius) or (i == 0 and upper == radius): continue
			var angle := lerpf(start, end, float(i) / steps)
			points.append(center + Vector2.from_angle(PI * 0.25 - angle) * radius)
		return points


const MASTERY_BAR_EASE_SECONDS := 0.16
const ACTION_CARD_MEDAL_TAP_SPARKLE_COUNTS := [
	0, # Bronze
	1, # Silver
	2, # Gold
	2, # Platinum
	3, # Sapphire
	3, # Emerald
	4, # Ruby
	4, # Diamond
	5, # Demonic
	5, # Heavenly
	6, # Elite Bronze
	6, # Elite Silver
	7, # Elite Gold
	7, # Elite Platinum
	8, # Elite Sapphire
	8, # Elite Emerald
	9, # Elite Ruby
	10, # Elite Diamond
	15, # Elite Demonic
	20 # Elite Heavenly
]
const ACTION_CARD_MEDAL_TAP_SPARKLE_PALETTES := [
	[Color("#d9852e"), Color("#ffb15c"), Color("#ffd08a")], # Bronze
	[Color("#f4f7ff"), Color("#d5dbe4"), Color("#a9adb7")], # Silver
	[Color("#fff4a8"), Color("#ffd34a"), Color("#ffffff")], # Gold
	[Color("#ffffff"), Color("#e8f7ff"), Color("#c6d6df")], # Platinum
	[Color("#88d8ff"), Color("#3aa0ff"), Color("#0f66ff")], # Sapphire
	[Color("#d2ffd9"), Color("#a9ffbc"), Color("#35d86d"), Color("#1fb655")], # Emerald
	[Color("#ff9aa4"), Color("#e84d4d"), Color("#ff2430")], # Ruby
	[Color("#ffffff"), Color("#bdf3ff"), Color("#8fdcff")], # Diamond
	[Color("#171615"), Color("#3a0507"), Color("#850d12"), Color("#e1121b")], # Demonic
	[Color("#ffffff"), Color("#fff0ba"), Color("#ffe37a")], # Heavenly
	[Color("#ffb15c"), Color("#ffcf92"), Color("#c06d2c"), Color("#fff0ba")], # Elite Bronze
	[Color("#ffffff"), Color("#dce4ef"), Color("#aeb9c8"), Color("#cfefff")], # Elite Silver
	[Color("#fff4a8"), Color("#ffd32f"), Color("#ffffff"), Color("#ffec66")], # Elite Gold
	[Color("#ffffff"), Color("#f1ebe0"), Color("#d9f7ff"), Color("#c5d7e6")], # Elite Platinum
	[Color("#7fd1ff"), Color("#1f82ff"), Color("#35e8ff"), Color("#005eff")], # Elite Sapphire
	[Color("#d2ffd9"), Color("#7dff9b"), Color("#22cc58"), Color("#00a83f")], # Elite Emerald
	[Color("#ff8a94"), Color("#ff2430"), Color("#ff4c6d"), Color("#e01928")], # Elite Ruby
	[Color("#ffffff"), Color("#aeeeff"), Color("#82e7ff"), Color("#d8a8ff")], # Elite Diamond
	[Color("#171615"), Color("#2a0204"), Color("#5a070b"), Color("#9f1017"), Color("#ff2430")], # Elite Demonic
	[Color("#ff3b3b"), Color("#ffd93d"), Color("#48ff6d"), Color("#36e6ff"), Color("#6f7bff"), Color("#ff6bff"), Color("#ff9f1c"), Color("#b8ff2c"), Color("#ff4fd8")] # Elite Heavenly
]
const ACTION_CARD_MEDAL_TAP_EXTRA_SHINE_STEPS := [
	{"level": 8, "delay": 0.30},
	{"level": 15, "delay": 0.52},
	{"level": 20, "delay": 0.72}
]

var host
var depressed_activity_shell_buttons := {}
var action_pop_tweens := {}

func _init(host_ref) -> void:
	host = host_ref


func make_action_card_medal() -> TextureRect:
	var medal := TextureRect.new()
	medal.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	UiLayout.offsets(medal, 0, 0, 95, 95)
	medal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	medal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	medal.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	medal.texture = _action_card_medal_texture_for_level(0)
	medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medal.z_index = host.ACTION_CARD_FACE_BORDER_Z_INDEX + 1
	return medal


func _set_action_card_medal(card: Dictionary, medal: TextureRect, mastery_level: int, instant: bool) -> void:
	if not is_instance_valid(medal): return
	var last_level := int(card.get("last_mastery_level", -1))
	if last_level == mastery_level: return
	var should_animate := not instant and last_level >= 0 and mastery_level > last_level and mastery_level > 0
	var old_texture := medal.texture
	var replacing := should_animate and last_level > 0 and old_texture != null and medal.visible
	_clear_action_card_medal_ceremony(card)
	if should_animate:
		_play_new_medal_ceremony(card, medal, old_texture, replacing, mastery_level)
	else:
		_place_action_card_medal(card, medal, mastery_level)
	card["last_mastery_level"] = mastery_level


func _action_card_medal_texture_for_level(mastery_level: int) -> Texture2D:
	return AchievementPresentation.mastery_medal_visual_texture(mastery_level, host.MASTERY_MAX_LEVEL, Callable(host.visual_texture_cache, "_texture"), Callable(host.visual_texture_cache, "_visual_fallback_texture")) if mastery_level > 0 else host.visual_texture_cache._visual_fallback_texture()


func _action_card_medal_size(mastery_level: int) -> Vector2:
	if ACTION_CARD_MEDAL_WINGED_SIZES.has(mastery_level):
		return ACTION_CARD_MEDAL_WINGED_SIZES[mastery_level] as Vector2
	return ACTION_CARD_MEDAL_STANDARD_SIZE * AchievementPresentation.mastery_medal_display_scale(mastery_level)


func _apply_action_card_medal_layout(card: Dictionary, medal: TextureRect, mastery_level: int) -> Vector2:
	var size := _action_card_medal_size(mastery_level)
	medal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	medal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	medal.size = size
	var destination := -size * 0.5 + ACTION_CARD_MEDAL_CORNER_INSET
	# Both fishing tiles use the same top-left corner. Keep the widest wings
	# and the tap animation inside the 54px scroll margin.
	if card.get("is_fishing_method", false) and is_instance_valid(card.get("art_panel")):
		destination.x = maxf(destination.x, -40.0)
	if card.has("scene_stage") or (card.has("production_stage") and not bool(card.production_stage.regular_layout)):
		medal.size = ACTION_CARD_MEDAL_COMPACT_SIZE
		destination = Vector2(26,108)
	if card.has("street_stage") or card.has("scene_stage"):
		destination = Vector2(28, 18)
	if card.has("slingshot_range_stage"):
		medal.size = ACTION_CARD_MEDAL_COMPACT_SIZE
		destination = Vector2(card.pop.size.x-110,100)
	card["medal_destination"] = destination
	return destination


func _update_action_card_mastery_bar(card: Dictionary, skill_id: String, action_id: String, _delta: float, instant: bool) -> void:
	var mastery_bar := card.get("mastery") as Control
	if not is_instance_valid(mastery_bar): return
	var action: Dictionary = host._action_data(skill_id, action_id)
	if not bool(card.get("mastery_bar_instant_updates", false)):
		var mastery_ring := card.get("mastery_ring") as Control
		var normal_mastery_action_id := str(card.get("mastery_action_id", action_id))
		var normal_mastery_level: int = MasteryState.level(host.mastery, host._action_key(skill_id, normal_mastery_action_id))
		var normal_maxed: bool = normal_mastery_level >= host.MASTERY_MAX_LEVEL
		if is_instance_valid(mastery_ring):
			mastery_ring.visible = not normal_maxed
			if mastery_ring.has_method("show_mastery"):
				var ring_key: String = host._action_key(skill_id, normal_mastery_action_id)
				var ring_progress := 1.0 if normal_maxed else MasteryState.progress_pct(host.mastery, ring_key, host.MASTERY_MAX_LEVEL) / 100.0
				mastery_ring.call("show_mastery", ring_key, normal_mastery_level, ring_progress, not instant)
		mastery_bar.visible = false
		return
	if host._convergence_runtime()._is_convergence_action(action):
		if bool(card.get("mastery_hidden_for_convergence", false)) and not mastery_bar.visible:
			return
		card["mastery_hidden_for_convergence"] = true
		mastery_bar.visible = false
		var medal := card.get("medal") as TextureRect
		if medal != null:
			medal.visible = false
		return
	card.erase("mastery_hidden_for_convergence")
	var mastery_action_id := str(card.get("mastery_action_id", action_id))
	var mastery_level: int = MasteryState.level(host.mastery, host._action_key(skill_id, mastery_action_id))
	var maxed: bool = mastery_level >= host.MASTERY_MAX_LEVEL
	var progress_pct := 100.0 if maxed else MasteryState.progress_pct(host.mastery, host._action_key(skill_id, mastery_action_id), host.MASTERY_MAX_LEVEL)
	var theme_color := ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var refresh_key := "%s|%s|%s|%s|%s|%s" % [
		skill_id,
		mastery_action_id,
		mastery_level,
		GameFormatting.info_chip_number(progress_pct),
		maxed,
		theme_color.to_html(true)
	]
	if not instant and str(card.get("mastery_bar_refresh_key", "")) == refresh_key: return
	card["mastery_bar_refresh_key"] = refresh_key
	if mastery_bar is CleanProgressBar:
		ThemeStyles.apply_mastery_progress_bar_theme(mastery_bar as CleanProgressBar, theme_color, host.COLOR_INK)
	mastery_bar.visible = not maxed
	if maxed:
		_clear_mastery_bar_tween(mastery_bar)
		return
	_set_mastery_bar(mastery_bar, progress_pct, instant or bool(card.get("mastery_bar_instant_updates", false)))


func _set_mastery_bar(mastery_bar: Control, target: float, instant: bool) -> void:
	if not is_instance_valid(mastery_bar): return
	var current_value := 0.0
	if mastery_bar is CleanProgressBar:
		current_value = float((mastery_bar as CleanProgressBar).value)
	else:
		return
	var clamped_target := clampf(target, 0.0, 100.0)
	var previous_target := float(mastery_bar.get_meta("mastery_bar_target", -9999.0))
	var initialized := bool(mastery_bar.get_meta("mastery_bar_initialized", false))
	if instant or not initialized:
		_clear_mastery_bar_tween(mastery_bar)
		mastery_bar.set_meta("mastery_bar_initialized", true)
		mastery_bar.set_meta("mastery_bar_target", clamped_target)
		if absf(current_value - clamped_target) > 0.001:
			mastery_bar.call("set_value", clamped_target)
		return
	if absf(previous_target - clamped_target) <= 0.001: return
	mastery_bar.set_meta("mastery_bar_target", clamped_target)
	_clear_mastery_bar_tween(mastery_bar)
	if absf(current_value - clamped_target) <= 0.01:
		mastery_bar.call("set_value", clamped_target)
		return
	var tween: Tween = host.create_tween()
	mastery_bar.set_meta("mastery_bar_tween", tween)
	var mastery_bar_id := mastery_bar.get_instance_id()
	tween.tween_method(_set_mastery_bar_value_bound.bind(mastery_bar_id), current_value, clamped_target, MASTERY_BAR_EASE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_mastery_bar_tween.bind(mastery_bar_id, clamped_target))


func _set_mastery_bar_value_bound(value: float, mastery_bar_id: int) -> void:
	var mastery_bar: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(mastery_bar_id))
	if mastery_bar == null: return
	mastery_bar.call("set_value", value)


func _finish_mastery_bar_tween(mastery_bar_id: int, clamped_target: float) -> void:
	var callback_mastery_bar: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(mastery_bar_id))
	if callback_mastery_bar == null: return
	callback_mastery_bar.call("set_value", clamped_target)
	if callback_mastery_bar.has_meta("mastery_bar_tween"):
		callback_mastery_bar.remove_meta("mastery_bar_tween")


func _clear_mastery_bar_tween(mastery_bar: Control) -> void:
	host._app_lifecycle_runtime()._kill_meta_tween(mastery_bar, "mastery_bar_tween")


func _place_action_card_medal(card: Dictionary, medal: TextureRect, mastery_level: int) -> void:
	var destination := _apply_action_card_medal_layout(card, medal, mastery_level)
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(medal, mastery_level > 0)
	medal.texture = _action_card_medal_texture_for_level(mastery_level)
	if mastery_level > 0 and medal.texture == null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(medal, false)
		return
	medal.position = destination
	medal.scale = Vector2.ONE
	medal.rotation_degrees = 0.0
	medal.pivot_offset = medal.size * 0.5
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(medal, Color.WHITE)


func _play_action_card_medal_tap_ceremony(card: Dictionary) -> void:
	var medal := card.get("medal") as TextureRect
	if not is_instance_valid(medal) or not medal.visible: return
	var mastery_level := _action_card_visible_medal_level(card)
	if mastery_level <= 0: return
	_clear_action_card_medal_tap_ceremony(card)
	_play_action_card_medal_tap_pop(card, medal)
	_play_action_card_medal_shader_shine(card, medal, mastery_level, 0.04, mastery_level <= 2)
	var sparkle_count := _action_card_medal_tap_sparkle_count(mastery_level)
	var bounds := _medal_local_bounds(medal)
	var start_angle := randf_range(-PI, PI)
	for i in range(sparkle_count):
		_spawn_action_card_medal_sparkle(card, medal, mastery_level, i, sparkle_count, bounds, start_angle)
	for raw_shine_step in ACTION_CARD_MEDAL_TAP_EXTRA_SHINE_STEPS:
		var shine_step := raw_shine_step as Dictionary
		if mastery_level >= int(shine_step.get("level", 0)):
			var shine_delay := float(shine_step.get("delay", 0.30))
			_play_action_card_medal_shader_shine(card, medal, mastery_level, shine_delay, false)


func _play_action_card_medal_tap_pop(card: Dictionary, medal: TextureRect) -> void:
	host._app_lifecycle_runtime()._kill_meta_tween(medal, "medal_tap_pop_tween")
	var destination := _action_card_medal_destination(card, medal)
	medal.position = destination
	medal.scale = Vector2.ONE
	medal.rotation_degrees = 0.0
	medal.pivot_offset = medal.size * 0.5
	var tween: Tween = host.create_tween()
	medal.set_meta("medal_tap_pop_tween", tween)
	tween.tween_property(medal, "scale", Vector2(1.13, 1.13), 0.075).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "rotation_degrees", -3.0, 0.075).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(medal, "scale", Vector2(0.97, 0.97), 0.075).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "rotation_degrees", 2.0, 0.075).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(medal, "scale", Vector2.ONE, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "rotation_degrees", 0.0, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_action_card_medal_tap_pop.bind(medal.get_instance_id()))


func _finish_action_card_medal_tap_pop(medal_id: int) -> void:
	var medal: TextureRect = host._app_lifecycle_runtime().valid_texture_rect_ref(instance_from_id(medal_id))
	if medal == null: return
	medal.scale = Vector2.ONE
	medal.rotation_degrees = 0.0
	if medal.has_meta("medal_tap_pop_tween"):
		medal.remove_meta("medal_tap_pop_tween")


func _action_card_medal_tap_sparkle_count(mastery_level: int) -> int:
	if mastery_level <= 0: return 0
	var index := clampi(mastery_level - 1, 0, ACTION_CARD_MEDAL_TAP_SPARKLE_COUNTS.size() - 1)
	return int(ACTION_CARD_MEDAL_TAP_SPARKLE_COUNTS[index])


func _spawn_action_card_medal_sparkle(card: Dictionary, medal: TextureRect, mastery_level: int, sparkle_index: int, sparkle_count: int, bounds: Rect2, start_angle: float) -> void:
	var parent := medal.get_parent() as Control
	if not is_instance_valid(parent): return
	var tier_ratio := clampf(float(mastery_level - 1) / float(maxi(1, host.MASTERY_MAX_LEVEL - 1)), 0.0, 1.0)
	var star := AchievementPresentation.MedalSparkleStar.new()
	var unit := minf(medal.size.x, medal.size.y)
	var star_size := unit * randf_range(0.24, 0.32 + 0.04 * tier_ratio)
	star.size = Vector2(star_size, star_size)
	star.fill_color = _action_card_medal_sparkle_color(mastery_level, sparkle_index)
	star.outline_color = Color("#171615")
	star.ink_inset = 0.25
	star.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star.z_index = medal.z_index + 4 + sparkle_index
	star.modulate = Color(1, 1, 1, 0)
	star.scale = Vector2(0.22, 0.22)
	star.rotation = randf_range(-0.35, 0.35)
	# Spread successive sparkles around the rim. A top-row award has little
	# room above it, so send those sparkles into the visible part of the row.
	var center := medal.position + medal.size * 0.5
	var wave_ratio := float(sparkle_index) / maxf(1.0, float(sparkle_count - 1))
	var peak_scale := Vector2.ONE * randf_range(0.94, 1.15)
	var reach := medal.size * 0.5 + Vector2.ONE * unit * randf_range(0.35, 0.62 + tier_ratio * 0.33)
	var direction := Vector2.from_angle(start_angle + sparkle_index * 2.3999632)
	var safe := bounds.grow(-star_size * 0.64)
	if safe.has_point(center):
		var end := center + direction * reach
		if end.x < safe.position.x or end.x > safe.end.x: direction.x *= -1.0
		if end.y < safe.position.y or end.y > safe.end.y: direction.y *= -1.0
	var origin := center + direction * medal.size * 0.43 - star.size * 0.5
	var target_position := center + direction * reach - star.size * 0.5
	star.position = origin
	parent.add_child(star)
	var delay := 0.07 + wave_ratio * (0.30 + tier_ratio * 0.15) + randf_range(0.0, 0.035)
	var tween: Tween = host.create_tween()
	_register_action_card_medal_tap_effect(card, star, tween)
	tween.tween_interval(delay)
	tween.tween_property(star, "modulate:a", 1.0, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(star, "scale", peak_scale, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(star, "position", origin.lerp(target_position, 0.56), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(star, "rotation", star.rotation + randf_range(-0.75, 0.75), 0.26).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(star, "position", target_position, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(star, "scale", Vector2(0.18, 0.18), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(star, "modulate:a", 0.0, 0.30).set_delay(0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _play_action_card_medal_shader_shine(card: Dictionary, medal: TextureRect, mastery_level: int, delay: float, tiny := false) -> void:
	if not is_instance_valid(medal) or medal.texture == null: return
	var face := _MedalShineSlash.face_rect(medal.size, medal.texture.get_size(), mastery_level)
	if not face.has_area(): return
	var shine_overlay := _MedalShineSlash.new()
	shine_overlay.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	shine_overlay.position = face.position
	shine_overlay.size = face.size
	shine_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shine_overlay.z_index = 1
	shine_overlay.modulate = Color.WHITE
	var tier_ratio := clampf(float(mastery_level - 1) / float(maxi(1, host.MASTERY_MAX_LEVEL - 1)), 0.0, 1.0)
	shine_overlay.line_width = minf(10.0 if tiny else 13.0 + tier_ratio * 7.0, face.size.x / 3.0)
	shine_overlay.shine_color = Color(1.0, 0.96, 0.76, 0.84 if tiny else 0.96)
	medal.add_child(shine_overlay)
	var duration := 0.34 if tiny else 0.42 + tier_ratio * 0.16
	var tween: Tween = host.create_tween()
	_register_action_card_medal_tap_effect(card, shine_overlay, tween)
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_method(_set_action_card_medal_shader_shine_progress.bind(shine_overlay.get_instance_id()), 0.0, 1.0, duration).set_trans(Tween.TRANS_LINEAR)


func _set_action_card_medal_shader_shine_progress(progress: float, medal_id: int) -> void:
	var shine_overlay := instance_from_id(medal_id) as _MedalShineSlash
	if not is_instance_valid(shine_overlay): return
	shine_overlay.set_progress(progress)


func _restore_action_card_medal_material(medal: TextureRect) -> void:
	if not is_instance_valid(medal): return
	if medal.has_meta("medal_shine_original_material"):
		medal.material = medal.get_meta("medal_shine_original_material") as Material
		medal.remove_meta("medal_shine_original_material")
	else:
		medal.material = null


func _action_card_medal_sparkle_color(mastery_level: int, sparkle_index: int) -> Color:
	var palette := _action_card_medal_sparkle_palette(mastery_level)
	if palette.is_empty(): return Color.WHITE
	return palette[sparkle_index % palette.size()] as Color


func _action_card_medal_sparkle_palette(mastery_level: int) -> Array:
	if mastery_level <= 0: return []
	var index := clampi(mastery_level - 1, 0, ACTION_CARD_MEDAL_TAP_SPARKLE_PALETTES.size() - 1)
	return ACTION_CARD_MEDAL_TAP_SPARKLE_PALETTES[index] as Array


func _register_action_card_medal_tap_effect(card: Dictionary, node: Node, tween: Tween) -> void:
	# Fishing methods can be nested in a row, and desktop focus can move to
	# another column while the effect plays. Keep the exact owner on the node.
	node.set_meta("medal_feedback_owner", card)
	node.set_meta("medal_tap_effect_tween", tween)
	tween.finished.connect(_finish_action_card_medal_tap_effect.bind(node.get_instance_id()))
	var effects := card.get("medal_tap_effects", []) as Array
	effects.append(node)
	card["medal_tap_effects"] = effects
	var tweens := card.get("medal_tap_tweens", []) as Array
	tweens.append(tween)
	card["medal_tap_tweens"] = tweens


func _finish_action_card_medal_tap_effect(effect_id: int) -> void:
	var effect: Node = host._app_lifecycle_runtime().valid_node_ref(instance_from_id(effect_id))
	if effect == null: return
	var card := effect.get_meta("medal_feedback_owner", {}) as Dictionary
	if not card.is_empty():
		var effects := card.get("medal_tap_effects", []) as Array
		var tweens := card.get("medal_tap_tweens", []) as Array
		effects.erase(effect)
		tweens.erase(effect.get_meta("medal_tap_effect_tween"))
		if effects.is_empty(): card.erase("medal_tap_effects")
		if tweens.is_empty(): card.erase("medal_tap_tweens")
	effect.queue_free()


func _clear_action_card_medal_tap_ceremony(card: Dictionary) -> void:
	for raw_tween in card.get("medal_tap_tweens", []) as Array:
		if is_instance_valid(raw_tween) and raw_tween is Tween and raw_tween.is_valid():
			raw_tween.kill()
	card.erase("medal_tap_tweens")
	card.erase("medal_shine_active_count")
	var medal = card.get("medal", null)
	if is_instance_valid(medal):
		_restore_action_card_medal_material(medal)
		if medal.has_meta("medal_tap_effect_tween"):
			medal.remove_meta("medal_tap_effect_tween")
	for raw_effect in card.get("medal_tap_effects", []) as Array:
		if is_instance_valid(raw_effect) and raw_effect is Node and raw_effect != medal:
			raw_effect.queue_free()
	card.erase("medal_tap_effects")


func _medal_local_bounds(medal: TextureRect) -> Rect2:
	var parent := medal.get_parent() as Control
	if parent == null or not medal.is_inside_tree(): return Rect2()
	var to_local := parent.get_global_transform_with_canvas().affine_inverse()
	var bounds := to_local * medal.get_viewport_rect()
	var ancestor := parent
	while ancestor != null:
		if ancestor.clip_contents or ancestor is ScrollContainer:
			var transform := to_local * ancestor.get_global_transform_with_canvas()
			bounds = bounds.intersection(transform * Rect2(Vector2.ZERO, ancestor.size))
		ancestor = ancestor.get_parent() as Control
	return bounds


func _medal_award_offset(medal: TextureRect, destination: Vector2) -> Vector2:
	# The first row can sit directly under the fixed header. Keep the tilted
	# wings in the visible part of the list, including scaled desktop columns.
	var offset := Vector2(61, -96)
	var bounds := _medal_local_bounds(medal)
	var center := destination + medal.size * 0.5
	if not bounds.has_point(center): return offset
	var peak := Transform2D(deg_to_rad(MEDAL_AWARD_TILT), Vector2.ZERO) * Rect2(Vector2.ZERO, medal.size)
	var margin := peak.size * (MEDAL_AWARD_SCALE * 0.5) + Vector2(4, 4)
	if center.y + offset.y < bounds.position.y + margin.y: offset.y = 74.0
	if center.x + offset.x > bounds.end.x - margin.x: offset.x = -offset.x
	return (center + offset).clamp(bounds.position + margin, bounds.end - margin) - center


func _play_new_medal_ceremony(card: Dictionary, medal: TextureRect, old_texture: Texture2D, replacing: bool, mastery_level: int) -> void:
	if replacing:
		_start_replaced_medal_fall(card, medal, old_texture)
	var destination := _apply_action_card_medal_layout(card, medal, mastery_level)
	medal.texture = _action_card_medal_texture_for_level(mastery_level)
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(medal, true)
	var offset := _medal_award_offset(medal, destination)
	medal.position = destination + offset * 0.77
	medal.scale = Vector2(1.34, 1.34)
	medal.rotation_degrees = -7.0
	medal.pivot_offset = medal.size * 0.5
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(medal, Color(1, 1, 1, 0))
	var anticipation_position := destination + offset
	var tween: Tween = host.create_tween()
	card["medal_ceremony_tween"] = tween
	tween.tween_property(medal, "position", anticipation_position, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "scale", Vector2.ONE * MEDAL_AWARD_SCALE, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "rotation_degrees", MEDAL_AWARD_TILT, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "modulate:a", 1.0, 0.12)
	tween.chain().tween_property(medal, "position", destination, 0.48).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "scale", Vector2(0.95, 0.95), 0.48).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "rotation_degrees", 2.0, 0.48).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(medal, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(medal, "rotation_degrees", 0.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	medal.set_meta("medal_feedback_owner", card)
	tween.finished.connect(_finish_new_medal_ceremony.bind(medal.get_instance_id(), destination))


func _finish_new_medal_ceremony(medal_id: int, destination: Vector2) -> void:
	var medal: TextureRect = host._app_lifecycle_runtime().valid_texture_rect_ref(instance_from_id(medal_id))
	if medal == null or medal.is_queued_for_deletion(): return
	var card := medal.get_meta("medal_feedback_owner", {}) as Dictionary
	medal.remove_meta("medal_feedback_owner")
	if card.get("medal") != medal: return
	card.erase("medal_ceremony_tween")
	medal.position = destination
	medal.scale = Vector2.ONE
	medal.rotation_degrees = 0.0
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(medal, Color.WHITE)
	_play_earned_medal_tap_ceremony(card, medal)


func _play_earned_medal_tap_ceremony(card: Dictionary, medal: TextureRect) -> void:
	if card.is_empty() or medal == null or not is_instance_valid(medal) or not medal.is_visible_in_tree():
		return
	var card_medal = card.get("medal", null)
	if card_medal != medal: return
	_play_action_card_medal_tap_ceremony(card)


func _start_replaced_medal_fall(card: Dictionary, medal: TextureRect, old_texture: Texture2D) -> void:
	var parent := medal.get_parent() as Control
	if parent == null or old_texture == null: return
	var origin := medal.position
	var outgoing := TextureRect.new()
	outgoing.texture = old_texture
	outgoing.texture_filter = medal.texture_filter
	outgoing.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	outgoing.expand_mode = medal.expand_mode
	outgoing.stretch_mode = medal.stretch_mode
	outgoing.position = origin
	outgoing.size = medal.size
	outgoing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outgoing.z_index = medal.z_index
	outgoing.pivot_offset = outgoing.size * 0.5
	outgoing.scale = medal.scale
	outgoing.rotation_degrees = medal.rotation_degrees
	outgoing.modulate = medal.modulate
	parent.add_child(outgoing)
	# The previous badge falls behind the newly earned one.
	parent.move_child(outgoing, medal.get_index())
	card["medal_outgoing"] = outgoing
	var tween: Tween = host.create_tween()
	card["medal_outgoing_tween"] = tween
	tween.set_parallel(true)
	tween.tween_property(outgoing, "position", origin + Vector2(-31, 130), 0.60).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(outgoing, "rotation_degrees", -46.0, 0.60).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_property(outgoing, "scale", Vector2(0.76, 0.76), 0.54).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(outgoing, "modulate:a", 0.0, 0.39).set_delay(0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	outgoing.set_meta("medal_feedback_owner", card)
	tween.finished.connect(_finish_replaced_medal_fall.bind(outgoing.get_instance_id()))


func _finish_replaced_medal_fall(outgoing_id: int) -> void:
	var outgoing: Node = host._app_lifecycle_runtime().valid_node_ref(instance_from_id(outgoing_id))
	if outgoing == null: return
	var card := outgoing.get_meta("medal_feedback_owner", {}) as Dictionary
	if card.get("medal_outgoing") == outgoing:
		card.erase("medal_outgoing")
		card.erase("medal_outgoing_tween")
	outgoing.queue_free()


func _clear_action_card_medal_ceremony(card: Dictionary) -> void:
	_clear_action_card_medal_tap_ceremony(card)
	var medal = card.get("medal")
	if is_instance_valid(medal) and medal.has_meta("medal_feedback_owner"):
		medal.remove_meta("medal_feedback_owner")
	var ceremony_tween = card.get("medal_ceremony_tween", null)
	if is_instance_valid(ceremony_tween) and ceremony_tween is Tween and ceremony_tween.is_valid():
		ceremony_tween.kill()
	card.erase("medal_ceremony_tween")
	var outgoing_tween = card.get("medal_outgoing_tween", null)
	if is_instance_valid(outgoing_tween) and outgoing_tween is Tween and outgoing_tween.is_valid():
		outgoing_tween.kill()
	card.erase("medal_outgoing_tween")
	var outgoing = card.get("medal_outgoing", null)
	if is_instance_valid(outgoing) and outgoing is Node:
		outgoing.queue_free()
	card.erase("medal_outgoing")


func _action_card_medal_destination(card: Dictionary, medal: TextureRect) -> Vector2:
	if card.has("medal_destination"):
		return card["medal_destination"] as Vector2
	card["medal_destination"] = medal.position
	return medal.position

# The unlock-resource badge of this card under a tap, or null. Badges sit on the
# art, so without this a tap on one starts the activity.
func _action_card_resource_badge_at_position(card: Dictionary, event_position: Vector2) -> Control:
	var art_panel: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("art_panel"))
	if art_panel == null or not art_panel.is_visible_in_tree(): return null
	for child in art_panel.get_children():
		if child.has_method("accepts_tap_at") and bool(child.call("accepts_tap_at", event_position)):
			return child as Control
	return null


func _action_card_resource_badge_from_positions(card: Dictionary, positions: Array[Vector2]) -> Control:
	for event_position in positions:
		var badge := _action_card_resource_badge_at_position(card, event_position)
		if badge != null: return badge
	return null


# A medal or a resource badge is a tap target of its own on a card: a press on
# one is not a press on the card. Medals open their local bonus details.
func _action_card_corner_press_kind(card: Dictionary, positions: Array[Vector2]) -> String:
	if _action_card_medal_hit_from_positions(card, positions):
		return host.ACTION_CARD_MEDAL_PRESS_KIND
	if _action_card_resource_badge_from_positions(card, positions) != null:
		return host.ACTION_CARD_RESOURCE_PRESS_KIND
	return ""


func _is_action_card_corner_press_kind(kind: String) -> bool:
	return kind == host.ACTION_CARD_MEDAL_PRESS_KIND or kind == host.ACTION_CARD_RESOURCE_PRESS_KIND


func _play_action_card_corner_tap(card: Dictionary, kind: String, positions: Array[Vector2]) -> void:
	if kind == host.ACTION_CARD_MEDAL_PRESS_KIND:
		host._skill_detail_surface()._show_medal_information(str(card.skill_id), str(card.action_id))
		return
	var badge := _action_card_resource_badge_from_positions(card, positions)
	if badge != null:
		badge.call("open_target")


func _action_card_medal_hit_from_positions(card: Dictionary, positions: Array[Vector2]) -> bool:
	for event_position in positions:
		if _action_card_medal_hit_at_position(card, event_position): return true
	return false


func _action_card_medal_hit_at_position(card: Dictionary, event_position: Vector2) -> bool:
	var medal := card.get("medal") as TextureRect
	if not is_instance_valid(medal): return false
	if not medal.visible or not medal.is_visible_in_tree(): return false
	if _action_card_visible_medal_level(card) <= 0: return false
	return medal.get_global_rect().grow(26.0).has_point(event_position)


func _action_card_visible_medal_level(card: Dictionary) -> int:
	if card.is_empty() or bool(card.get("mastery_hidden_for_convergence", false)): return 0
	var skill_id := str(card.get("skill_id", ""))
	var action_id := str(card.get("mastery_action_id", card.get("action_id", "")))
	if skill_id.is_empty() or action_id.is_empty(): return 0
	return clampi(MasteryState.level(host.mastery, host._action_key(skill_id, action_id)), 0, host.MASTERY_MAX_LEVEL)


func _play_activity_preview_fade_in(card: Dictionary) -> void:
	card["fade_in_pending"] = false
	host._skill_detail_surface()._hold_skill_detail_layout_refresh(host.ACTIVITY_PREVIEW_FADE_IN_SECONDS + 0.18)
	var root = host._app_lifecycle_runtime().valid_control_ref(card.get("root"))
	if root == null or root.is_queued_for_deletion(): return
	host._skill_detail_surface()._kill_detail_lazy_reveal_tween(root)
	host._app_lifecycle_runtime()._kill_card_tween(card, "preview_fade_tween")
	var pop = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
	var expand_from_zero = card.has("preview_enter_target_height")
	var smooth_unlock_reveal = bool(card.get("unlock_next_preview_smooth", false))
	var stable_preview_fade = bool(card.get("stable_preview_fade", false))
	var target_height = float(card.get("preview_enter_target_height", root.custom_minimum_size.y))
	var unlock_ceremony_surface = host._activity_unlock_ceremony_surface()
	var entry_target_height = float(card.get("preview_enter_entry_target_height", unlock_ceremony_surface.activity_preview_entry_height(card, root, target_height)))
	var skill_id = str(card.get("skill_id", host.selected_skill_id))
	var action = card.get("action", {}) as Dictionary
	var action_id = str(action.get("id", card.get("action_id", "")))
	var card_key = str(card.get("card_key", host._action_key(skill_id, action_id)))
	var lock_overlay = card.get("lock_overlay", {}) as Dictionary
	var lock_rig = host._app_lifecycle_runtime().state_object_ref(lock_overlay.get("group"))
	var composed_reveal: bool = host.desktop_layout.enabled()
	var show_lock_fade = (
		lock_rig != null
		and not action.is_empty()
		and not host._activity_unlock_runtime()._is_action_unlocked(skill_id, action)
	)
	if host._onboarding_runtime()._should_release_onboarding_first_module_centering_for_preview(skill_id, action):
		host._onboarding_runtime()._release_onboarding_first_module_centering()
	if show_lock_fade:
		host._skill_detail_surface()._set_activity_lock_overlay_active(lock_overlay, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(lock_rig, Color(1, 1, 1, 1 if composed_reveal else 0))
		lock_rig.reset_unlock_drop_animation()
		if lock_rig.has_method("_layout_base"):
			lock_rig.call("_layout_base")
	var scroll_preserve_context = {}
	var skill_detail_surface = host._skill_detail_surface()
	host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(root, true)
	host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(root, Color(1, 1, 1, 1 if composed_reveal else 0))
	if expand_from_zero:
		scroll_preserve_context = skill_detail_surface._detail_scroll_height_change_preserve_context(root)
		host._app_lifecycle_runtime().set_control_minimum_height(root, 0.0)
		unlock_ceremony_surface.set_activity_preview_entry_height(card, root, 0.0)
		root.clip_contents = true
		if not scroll_preserve_context.is_empty():
			skill_detail_surface._apply_detail_scroll_height_change_preserve_context(0.0, scroll_preserve_context)
	if pop != null:
		unlock_ceremony_surface.set_preview_pop_vertical_offset(pop, 0.0 if stable_preview_fade else ActivityUnlockCeremonySurface.NEXT_PREVIEW_SETTLE_OFFSET if smooth_unlock_reveal else 34.0)
	var tween = host.create_tween()
	card["preview_fade_tween"] = tween
	tween.set_parallel(true)
	var root_id = root.get_instance_id()
	if composed_reveal:
		preload("res://scripts/ui/reveal_cover.gd").apply(root, 0.0, host)
	tween.tween_method(
		preload("res://scripts/ui/reveal_cover.gd").apply_safe.bind(root_id, host) if composed_reveal else Callable(host._app_lifecycle_runtime(), "set_canvas_item_alpha_safe").bind(root_id),
		0.0,
		1.0,
		host.ACTIVITY_PREVIEW_FADE_IN_SECONDS
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if show_lock_fade and not composed_reveal:
		var lock_rig_fade_id = lock_rig.get_instance_id()
		tween.tween_method(
			Callable(host._app_lifecycle_runtime(), "set_canvas_item_alpha_safe").bind(lock_rig_fade_id),
			0.0,
			1.0,
			host.ACTIVITY_PREVIEW_FADE_IN_SECONDS
		).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if expand_from_zero:
		tween.tween_method(
			Callable(host._app_lifecycle_runtime(), "set_control_minimum_height_safe").bind(root_id),
			0.0,
			target_height,
			host.ACTIVITY_PREVIEW_FADE_IN_SECONDS
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		if not scroll_preserve_context.is_empty():
			tween.tween_method(
				Callable(skill_detail_surface, "_apply_detail_scroll_height_change_preserve_context").bind(scroll_preserve_context),
				0.0,
				1.0,
				host.ACTIVITY_PREVIEW_FADE_IN_SECONDS
			).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)
		var entry = unlock_ceremony_surface.activity_preview_entry_control(card, root)
		if entry != null:
			var entry_id = entry.get_instance_id()
			tween.tween_method(
				Callable(host._app_lifecycle_runtime(), "set_control_minimum_height_safe").bind(entry_id),
				0.0,
				entry_target_height,
				host.ACTIVITY_PREVIEW_FADE_IN_SECONDS
			).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	if pop != null:
		var start_offset = 0.0 if stable_preview_fade else ActivityUnlockCeremonySurface.NEXT_PREVIEW_SETTLE_OFFSET if smooth_unlock_reveal else 34.0
		var pop_offset_id = pop.get_instance_id()
		tween.tween_method(
			Callable(unlock_ceremony_surface, "set_preview_pop_vertical_offset_safe").bind(pop_offset_id),
			start_offset,
			0.0,
			host.ACTIVITY_PREVIEW_FADE_IN_SECONDS
		).set_trans(Tween.TRANS_QUINT if smooth_unlock_reveal else Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	var pop_id = pop.get_instance_id() if pop != null else 0
	var lock_rig_id = lock_rig.get_instance_id() if lock_rig != null else 0
	tween.finished.connect(Callable(unlock_ceremony_surface, "finish_activity_preview_fade_in").bind(card_key, root_id, pop_id, lock_rig_id, expand_from_zero, target_height, skill_id, action_id))


func _install_activity_button_shell(button: Button, fill: Color, radius: float, gutter: float, depth_offset: Vector2, diagonal_side = "") -> Control:
	if button == null: return null
	var empty = StyleBoxEmpty.new()
	button.add_theme_stylebox_override("normal", empty)
	button.add_theme_stylebox_override("hover", empty)
	button.add_theme_stylebox_override("pressed", empty)
	button.add_theme_stylebox_override("disabled", empty)
	button.add_theme_stylebox_override("focus", empty)

	var depth: Control
	if diagonal_side.is_empty():
		var normal_depth := Panel.new()
		normal_depth.name = "ActivityButtonDepth"
		normal_depth.set_anchors_preset(Control.PRESET_FULL_RECT)
		normal_depth.offset_left = gutter
		normal_depth.offset_right = -gutter
		normal_depth.offset_top = depth_offset.y
		normal_depth.mouse_filter = Control.MOUSE_FILTER_IGNORE
		normal_depth.z_index = 0
		normal_depth.add_theme_stylebox_override("panel", ActivityCardStyles.normal_activity_card_bottom_base(radius, host.COLOR_INK, fill))
		depth = normal_depth
	else:
		var shaped_depth = ActivityCardStyles.prism_connector_overlay(depth_offset, radius, diagonal_side, ActivityCardStyles.ACTION_CARD_STROKE_WIDTH, host.COLOR_INK)
		shaped_depth.name = "ActivityButtonDepth"
		shaped_depth.face_gutter = gutter
		shaped_depth.face_bottom_inset = depth_offset.y
		shaped_depth.side_fill_color = fill.darkened(0.42)
		shaped_depth.bottom_fill_color = shaped_depth.side_fill_color
		shaped_depth.z_index = 0
		depth = shaped_depth
	button.add_child(depth)

	var pop = Control.new()
	pop.name = "ActivityButtonFace"
	pop.set_anchors_preset(Control.PRESET_FULL_RECT, true)
	pop.offset_left = gutter
	pop.offset_right = -gutter
	pop.offset_top = 0.0
	pop.set_meta("activity_button_gutter", gutter)
	pop.set_meta("activity_button_depth_bottom_inset", depth_offset.y)
	pop.offset_bottom = -depth_offset.y
	pop.set_meta("activity_card_depth_node_id", depth.get_instance_id())
	pop.clip_contents = false
	pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pop.z_index = 1
	button.add_child(pop)

	var face: Control
	if diagonal_side.is_empty():
		var panel_face = Panel.new()
		panel_face.add_theme_stylebox_override("panel", ActivityCardStyles.button_face(fill, radius))
		face = panel_face
	else:
		var shaped_face = ActivityCardStyles.page_switch_button_face()
		shaped_face.side = diagonal_side
		shaped_face.fill_color = fill
		shaped_face.ink_color = host.COLOR_INK
		shaped_face.radius = radius
		shaped_face.stroke_width = ActivityCardStyles.ACTION_CARD_STROKE_WIDTH
		shaped_face.draw_stroke = absf(depth_offset.x) <= 0.01
		face = shaped_face
	face.name = "ActivityButtonFaceFill"
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.z_index = 150
	pop.add_child(face)

	var border: Control = null
	if diagonal_side.is_empty():
		var activity_border = ActivityCardBorder.new()
		activity_border.name = "ActivityButtonBorder"
		activity_border.set_anchors_preset(Control.PRESET_FULL_RECT)
		activity_border.radius = radius
		activity_border.border_color = host.COLOR_INK
		activity_border.anti_aliasing = false
		activity_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		activity_border.z_index = host.ACTION_CARD_FACE_BORDER_Z_INDEX
		pop.add_child(activity_border)
		border = activity_border
	button.set_meta("activity_button_pop_id", pop.get_instance_id())
	button.set_meta("activity_button_depth_id", depth.get_instance_id())
	button.set_meta("activity_button_face_id", face.get_instance_id())
	button.set_meta("activity_button_border_id", border.get_instance_id() if border != null else 0)
	button.set_meta("activity_button_radius", radius)
	button.set_meta("activity_button_diagonal_side", diagonal_side)
	button.set_meta("activity_button_depth_offset", depth_offset)
	_set_activity_button_shell_theme(button, fill, false)
	return pop


func _activity_button_target_face_global_rect(button: Button, active: bool) -> Rect2:
	if not is_instance_valid(button): return Rect2()
	var face_rect = button.get_global_rect()
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	if pop != null:
		face_rect = pop.get_global_rect()
		var current_offset = _activity_button_pop_depth_offset(pop)
		var target_offset: Vector2 = host._app_lifecycle_runtime().meta_vector2(button, "activity_button_depth_offset", host.ACTION_CARD_3D_DEPTH_OFFSET) if active else Vector2.ZERO
		face_rect.position += target_offset - current_offset
	return face_rect


func _set_activity_button_shell_theme(button: Button, fill: Color, active := false, animate_state_change := false) -> void:
	if not is_instance_valid(button): return
	var had_active_state = button.has_meta("activity_button_shell_active")
	var previous_active = bool(button.get_meta("activity_button_shell_active", false))
	if (
		host._navigation_shell()._is_module_utility_nav_button(button)
		and button.has_meta("activity_button_hold_nav_press")
		and depressed_activity_shell_buttons.has(button.get_instance_id())
		and button.has_meta("activity_button_hold_nav_target_active")
	):
		var pressed_pending_target_active = bool(button.get_meta("activity_button_hold_nav_target_active", false))
		if pressed_pending_target_active == active:
			button.set_meta("activity_button_shell_fill", fill)
			button.set_meta("activity_button_shell_active", active)
		return
	if button.has_meta("activity_button_hold_nav_press") and not depressed_activity_shell_buttons.has(button.get_instance_id()):
		var early_has_pending_nav_target = button.has_meta("activity_button_hold_nav_target_active")
		var early_pending_target_active = bool(button.get_meta("activity_button_hold_nav_target_active", false))
		if early_has_pending_nav_target and early_pending_target_active != active: return
	button.set_meta("activity_button_shell_fill", fill)
	button.set_meta("activity_button_shell_active", active)
	var outline_color: Color = host.COLOR_INK
	var depth_control: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_depth_id", 0))))
	var depth = depth_control as ActivityCardDepth
	if depth != null:
		depth.back_color = fill.darkened(0.42)
		depth.draw_back_plate_bottom_outline = false
		depth.queue_redraw()
	elif depth_control is Panel:
		var normal_depth := depth_control as Panel
		var depth_radius := float(button.get_meta("activity_button_radius", host.ACTION_CARD_FACE_RADIUS))
		normal_depth.add_theme_stylebox_override("panel", ActivityCardStyles.normal_activity_card_bottom_base(depth_radius, host.COLOR_INK, fill))
	elif ActivityCardStyles.is_page_switch_button_face(depth_control):
		var shaped_depth = depth_control
		shaped_depth.fill_color = fill.darkened(0.42)
		shaped_depth.ink_color = host.COLOR_INK
		shaped_depth.queue_redraw()
	elif ActivityCardStyles.is_prism_connector_overlay(depth_control):
		var prism_depth = depth_control
		prism_depth.side_fill_color = fill.darkened(0.42)
		prism_depth.bottom_fill_color = prism_depth.side_fill_color
		prism_depth.ink_color = host.COLOR_INK
		prism_depth.queue_redraw()
	var face: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_face_id", 0))))
	if face != null:
		var radius: float = host.ACTION_CARD_FACE_RADIUS
		var border = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_border_id", 0)))) as ActivityCardBorder
		if border != null:
			radius = border.radius
		if face is Panel:
			(face as Panel).add_theme_stylebox_override("panel", ActivityCardStyles.button_face(fill, radius))
		elif ActivityCardStyles.is_page_switch_button_face(face):
			var shaped_face = face
			shaped_face.fill_color = fill
			shaped_face.ink_color = outline_color
			shaped_face.queue_redraw()
	var outline = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_border_id", 0)))) as ActivityCardBorder
	if outline != null:
		outline.border_color = outline_color
		outline.queue_redraw()
	var suppress_state_tween = bool(button.get_meta("activity_button_suppress_next_state_tween", false))
	if suppress_state_tween:
		button.remove_meta("activity_button_suppress_next_state_tween")
	var waiting_for_nav_target = false
	if button.has_meta("activity_button_hold_nav_press") and not depressed_activity_shell_buttons.has(button.get_instance_id()):
		var has_pending_nav_target = button.has_meta("activity_button_hold_nav_target_active")
		var pending_target_active = bool(button.get_meta("activity_button_hold_nav_target_active", false))
		waiting_for_nav_target = has_pending_nav_target and pending_target_active != active
		if not has_pending_nav_target or pending_target_active == active:
			button.remove_meta("activity_button_hold_nav_press")
			if has_pending_nav_target:
				button.remove_meta("activity_button_hold_nav_target_active")
	if waiting_for_nav_target: return
	if animate_state_change and had_active_state and previous_active != active and not suppress_state_tween:
		_animate_activity_button_shell_to_state(button)
	elif not animate_state_change or not button.has_meta("activity_button_depth_tween"):
		_snap_activity_button_shell_to_state(button)
	elif suppress_state_tween:
		_snap_activity_button_shell_to_state(button)


func _activity_button_shell_target_offset(button: Button) -> Vector2:
	if not is_instance_valid(button): return Vector2.ZERO
	if bool(button.get_meta("activity_button_shell_active", false)):
		return host._app_lifecycle_runtime().meta_vector2(button, "activity_button_depth_offset", host.ACTION_CARD_3D_DEPTH_OFFSET)
	return Vector2.ZERO


func _snap_activity_button_shell_to_state(button: Button) -> void:
	if not is_instance_valid(button): return
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	if pop == null: return
	_kill_activity_button_shell_tween(button)
	_set_activity_button_pop_depth_offset_bound(_activity_button_shell_target_offset(button), pop.get_instance_id())


func _animate_activity_button_shell_to_state(button: Button) -> void:
	if not is_instance_valid(button): return
	var target_offset = _activity_button_shell_target_offset(button)
	var pressing = target_offset.length_squared() > 0.25
	_animate_activity_button_shell_to(
		button,
		target_offset,
		host.ACTION_CARD_3D_PRESS_SECONDS if pressing else host.ACTION_CARD_3D_RELEASE_SECONDS,
		Tween.TRANS_QUAD if pressing else Tween.TRANS_BACK,
		Tween.EASE_OUT
	)


func _activity_button_arrow(button: Button) -> Control:
	if not is_instance_valid(button): return null
	var direct_arrow := button.get_node_or_null("ActivityButtonArrow") as Control
	if direct_arrow != null: return direct_arrow
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	if pop == null: return null
	return pop.get_node_or_null("ActivityButtonArrow") as Control


func _activity_button_pop_depth_offset(pop: Control) -> Vector2:
	if not is_instance_valid(pop): return Vector2.ZERO
	var gutter = float(pop.get_meta("activity_button_gutter", host.ACTION_CARD_POP_GUTTER))
	return Vector2(pop.offset_left - gutter, pop.offset_top)


func _set_activity_button_pop_depth_offset_bound(offset: Vector2, pop_id: int) -> void:
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(pop_id))
	if pop == null: return
	var gutter = float(pop.get_meta("activity_button_gutter", host.ACTION_CARD_POP_GUTTER))
	var bottom_inset = float(pop.get_meta("activity_button_depth_bottom_inset", host.ACTION_CARD_3D_DEPTH_OFFSET.y))
	UiLayout.offsets(pop, gutter + offset.x, offset.y, -gutter + offset.x, -bottom_inset + offset.y)
	ActivityCardStyles.set_activity_card_depth_face_offset_from_pop(pop, offset, host.ACTION_CARD_POP_GUTTER, bottom_inset)


func _activity_card_pop_depth_offset(pop: Control) -> Vector2:
	if not is_instance_valid(pop): return Vector2.ZERO
	var base_left := float(pop.get_meta("activity_card_base_offset_left", host.ACTION_CARD_POP_GUTTER))
	return Vector2(pop.offset_left - base_left, pop.offset_top)


func _set_activity_card_pop_depth_offset_bound(offset: Vector2, pop_id: int) -> void:
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(pop_id))
	if pop == null: return
	var base_left := float(pop.get_meta("activity_card_base_offset_left", host.ACTION_CARD_POP_GUTTER))
	var base_right := float(pop.get_meta("activity_card_base_offset_right", -host.ACTION_CARD_POP_GUTTER))
	pop.offset_left = base_left + offset.x
	pop.offset_right = base_right + offset.x
	pop.offset_top = offset.y
	pop.offset_bottom = ActivityCardStyles.activity_card_pop_base_bottom_offset(pop) + offset.y
	ActivityCardStyles.set_activity_card_depth_face_offset_from_pop(pop, offset, host.ACTION_CARD_POP_GUTTER, host.ACTION_CARD_3D_DEPTH_OFFSET.y)


func _action_card_supports_3d_press(card: Dictionary) -> bool:
	if card.is_empty(): return false
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
	var depth: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("depth"))
	return pop != null and depth != null


func _action_card_press_offset(card: Dictionary) -> Vector2:
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
	if pop != null and pop.has_meta("activity_card_press_offset"):
		return pop.get_meta("activity_card_press_offset") as Vector2
	return host.ACTION_CARD_3D_PRESS_OFFSET


func _queue_action_card_3d_press(action_key: String) -> void:
	if action_key.is_empty() or not host.action_cards.has(action_key): return
	_cancel_pending_action_card_3d_press()
	host._skill_detail_surface().action_card_press_visual_token += 1
	host._skill_detail_surface().action_card_press_visual_pending_key = action_key
	_apply_action_card_3d_press_after_delay(action_key, host._skill_detail_surface().action_card_press_visual_token)


func _cancel_pending_action_card_3d_press() -> void:
	if host._skill_detail_surface().action_card_press_visual_pending_key.is_empty(): return
	host._skill_detail_surface().action_card_press_visual_token += 1
	host._skill_detail_surface().action_card_press_visual_pending_key = ""


func _apply_action_card_3d_press_after_delay(action_key: String, visual_token: int) -> void:
	if host.ACTION_CARD_3D_PRESS_FEEDBACK_DELAY_SECONDS > 0.0:
		await host.get_tree().create_timer(host.ACTION_CARD_3D_PRESS_FEEDBACK_DELAY_SECONDS).timeout
	if visual_token != host._skill_detail_surface().action_card_press_visual_token: return
	host._skill_detail_surface().action_card_press_visual_pending_key = ""
	if host._skill_detail_surface().action_card_press_key != action_key or host._skill_detail_surface().action_card_press_dragged or not host._skill_detail_surface().action_card_press_stat_kind.is_empty():
		return
	if host._skill_detail_surface()._detail_actions_scroll_suppresses_child_click(): return
	_press_action_card_3d(action_key)


func _press_action_card_3d(action_key: String) -> void:
	if action_key.is_empty() or not host.action_cards.has(action_key): return
	var card := host.action_cards[action_key] as Dictionary
	if not _action_card_supports_3d_press(card): return
	card["card_3d_pressed"] = true
	_animate_action_card_depth_to(card, _action_card_press_offset(card), host.ACTION_CARD_3D_PRESS_SECONDS, Tween.TRANS_QUAD, Tween.EASE_OUT)


func _release_action_card_3d_press(action_key: String) -> void:
	if action_key.is_empty() or not host.action_cards.has(action_key): return
	var card := host.action_cards[action_key] as Dictionary
	if not _action_card_supports_3d_press(card): return
	card["card_3d_pressed"] = false
	_animate_action_card_depth_to(card, Vector2.ZERO, host.ACTION_CARD_3D_RELEASE_SECONDS, Tween.TRANS_BACK, Tween.EASE_OUT)


func _animate_action_card_3d_click(action_key: String) -> void:
	if action_key.is_empty() or not host.action_cards.has(action_key): return
	var card := host.action_cards[action_key] as Dictionary
	if not _action_card_supports_3d_press(card):
		var fallback_pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
		if fallback_pop != null:
			_animate_activity_press_effect(fallback_pop, action_key, 0.982)
		return
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
	if pop == null:
		host._skill_detail_surface()._discard_action_card_key(action_key)
		return
	var current := _activity_card_pop_depth_offset(pop)
	host._app_lifecycle_runtime()._kill_card_tween(card, "depth_press_tween")
	var pop_id := pop.get_instance_id()
	var tween: Tween = host.create_tween()
	card["depth_press_tween"] = tween
	var setter := Callable(self, "_set_activity_card_pop_depth_offset_bound").bind(pop_id)
	var press_offset := _action_card_press_offset(card)
	tween.tween_method(setter, current, press_offset, host.ACTION_CARD_3D_PRESS_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_interval(host.ACTION_CARD_3D_PRESS_HOLD_SECONDS)
	tween.tween_method(setter, press_offset, Vector2.ZERO, host.ACTION_CARD_3D_RELEASE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_action_card_3d_click.bind(action_key, pop_id))


func _pop_activity_button(action_key: String) -> void:
	if not host.action_cards.has(action_key): return
	var card := host.action_cards[action_key] as Dictionary
	if action_key.begins_with("thieving_heist:"):
		var heist_button: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("button"))
		if heist_button != null:
			_animate_activity_press_effect(heist_button, "%s:button" % action_key, 0.965)
		return
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
	if pop != null:
		_animate_action_card_3d_click(action_key)
		return
	if card.get("is_fishing_method"):
		var art_panel: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("art_panel"))
		if art_panel != null:
			_animate_activity_press_effect(art_panel, action_key, 0.982)


func _press_activity_stat_box(action_key: String, stat_kind: String) -> void:
	if not host.action_cards.has(action_key): return
	var card := host.action_cards[action_key] as Dictionary
	var boxes := card.get("stat_boxes", {}) as Dictionary
	var box := boxes.get(stat_kind) as Control
	if box == null: return
	_animate_activity_press_effect(box, "%s:stat:%s" % [action_key, stat_kind], 0.94)


func _animate_activity_press_effect(control: Control, tween_key: String, pressed_scale: float) -> void:
	if not is_instance_valid(control): return
	if action_pop_tweens.has(tween_key):
		host._app_lifecycle_runtime()._kill_tween_value(action_pop_tweens[tween_key])
	control.scale = Vector2.ONE
	control.pivot_offset = control.size * 0.5
	var tween: Tween = host.create_tween()
	action_pop_tweens[tween_key] = tween
	tween.tween_property(control, "scale", Vector2(pressed_scale, pressed_scale), 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_activity_press_effect.bind(tween_key, tween))


func _finish_activity_press_effect(tween_key: String, tween: Tween) -> void:
	if action_pop_tweens.get(tween_key) == tween:
		action_pop_tweens.erase(tween_key)


func _clear_action_pop_tweens() -> void:
	for tween in action_pop_tweens.values():
		host._app_lifecycle_runtime()._kill_tween_value(tween)
	action_pop_tweens.clear()


func _finish_action_card_3d_click(action_key: String, pop_id: int) -> void:
	var card := host.action_cards.get(action_key, {}) as Dictionary
	if not card.is_empty():
		card.erase("depth_press_tween")
	_set_activity_card_pop_depth_offset_bound(Vector2.ZERO, pop_id)


func _animate_action_card_depth_to(card: Dictionary, target_offset: Vector2, seconds: float, transition: Tween.TransitionType, ease_type: Tween.EaseType) -> void:
	if not _action_card_supports_3d_press(card): return
	var pop: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("pop"))
	if pop == null: return
	var pop_id := pop.get_instance_id()
	var current := _activity_card_pop_depth_offset(pop)
	if current.distance_squared_to(target_offset) <= 0.01:
		_set_activity_card_pop_depth_offset_bound(target_offset, pop_id)
		return
	host._app_lifecycle_runtime()._kill_card_tween(card, "depth_press_tween")
	var tween: Tween = host.create_tween()
	card["depth_press_tween"] = tween
	var setter := Callable(self, "_set_activity_card_pop_depth_offset_bound").bind(pop_id)
	tween.tween_method(setter, current, target_offset, seconds).set_trans(transition).set_ease(ease_type)
	tween.finished.connect(_finish_action_card_depth_to.bind(str(card.get("card_key", "")), pop_id, target_offset))


func _finish_action_card_depth_to(card_key: String, pop_id: int, target_offset: Vector2) -> void:
	var card := host.action_cards.get(card_key, {}) as Dictionary
	if not card.is_empty():
		card.erase("depth_press_tween")
	if target_offset == Vector2.ZERO:
		_set_activity_card_pop_depth_offset_bound(Vector2.ZERO, pop_id)


func _attach_activity_button_press_animation(button: Button) -> void:
	if button == null or button.has_meta("activity_button_press_attached"): return
	button.set_meta("activity_button_press_attached", true)
	host.button_press_runtime.attach_default_button_sfx(button)
	var button_id = button.get_instance_id()
	var down_callable = Callable(self, "_press_activity_button_shell_bound").bind(button_id)
	if not button.button_down.is_connected(down_callable):
		button.button_down.connect(down_callable)
	var up_callable = Callable(self, "_release_activity_button_shell_bound").bind(button_id)
	if not button.button_up.is_connected(up_callable):
		button.button_up.connect(up_callable)


func _press_activity_button_shell_bound(button_id: int) -> void:
	var button: Button = host._app_lifecycle_runtime().valid_button_ref(instance_from_id(button_id))
	if button == null or button.disabled: return
	var navigation_shell = host._navigation_shell()
	if navigation_shell._is_module_utility_nav_button(button):
		navigation_shell._prime_module_utility_nav_button_press_state(button)
	if depressed_activity_shell_buttons.has(button_id): return
	depressed_activity_shell_buttons[button_id] = button
	var depth_offset: Vector2 = host._app_lifecycle_runtime().meta_vector2(button, "activity_button_depth_offset", host.ACTION_CARD_3D_DEPTH_OFFSET)
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	if pop != null and _activity_button_pop_depth_offset(pop).distance_squared_to(depth_offset) <= 0.25:
		return
	_animate_activity_button_shell_to(button, depth_offset, host.ACTION_CARD_3D_PRESS_SECONDS, Tween.TRANS_QUAD, Tween.EASE_OUT)


func _release_activity_button_shell_bound(button_id: int, force_visual_release := false) -> void:
	var button: Button = host._app_lifecycle_runtime().valid_button_ref(instance_from_id(button_id))
	if button == null: return
	if not force_visual_release and host._navigation_shell()._page_switch_button_shell_release_preserved(button):
		_hold_activity_button_shell_at_depth(button)
		return
	var was_depressed: bool = depressed_activity_shell_buttons.has(button_id)
	depressed_activity_shell_buttons.erase(button_id)
	var target_offset = Vector2.ZERO
	var target_active = bool(button.get_meta("activity_button_shell_active", false))
	if target_active:
		target_offset = host._app_lifecycle_runtime().meta_vector2(button, "activity_button_depth_offset", host.ACTION_CARD_3D_DEPTH_OFFSET)
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	if bool(button.get_meta("activity_button_hold_nav_press", false)):
		var has_pending_nav_target: bool = button.has_meta("activity_button_hold_nav_target_active")
		var pending_target_active = bool(button.get_meta("activity_button_hold_nav_target_active", false))
		if has_pending_nav_target and pending_target_active == target_active:
			button.remove_meta("activity_button_hold_nav_press")
			button.remove_meta("activity_button_hold_nav_target_active")
		else:
			var depth_offset: Vector2 = host._app_lifecycle_runtime().meta_vector2(button, "activity_button_depth_offset", host.ACTION_CARD_3D_DEPTH_OFFSET)
			_kill_activity_button_shell_tween(button)
			if pop != null:
				_set_activity_button_pop_depth_offset_bound(depth_offset, pop.get_instance_id())
			return
	if not was_depressed and pop != null and _activity_button_pop_depth_offset(pop).distance_squared_to(target_offset) <= 0.25:
		return
	_animate_activity_button_shell_to(button, target_offset, host.ACTION_CARD_3D_RELEASE_SECONDS, Tween.TRANS_BACK, Tween.EASE_OUT)


func has_depressed_activity_shell_button(button_id: int) -> bool:
	return depressed_activity_shell_buttons.has(button_id)


func release_depressed_activity_shell_buttons_if_pointer_left(event: InputEvent) -> void:
	if depressed_activity_shell_buttons.is_empty(): return
	var event_position := Vector2.ZERO
	var has_event_position := false
	if event is InputEventMouseMotion:
		event_position = (event as InputEventMouseMotion).global_position
		has_event_position = true
	elif event is InputEventScreenDrag:
		event_position = (event as InputEventScreenDrag).position
		has_event_position = true
	if not has_event_position: return
	for raw_button in depressed_activity_shell_buttons.values().duplicate():
		if not is_instance_valid(raw_button): continue
		var button := raw_button as Button
		if button == null: continue
		if host._navigation_shell()._page_switch_button_shell_release_preserved(button):
			_hold_activity_button_shell_at_depth(button)
			continue
		if host.button_press_runtime.pointer_inside_button_release_rect(event_position, button):
			continue
		host.button_press_runtime.force_button_unpressed(button)
		_release_activity_button_shell_bound(button.get_instance_id())


func release_all_depressed_activity_shell_buttons() -> void:
	if depressed_activity_shell_buttons.is_empty(): return
	var activity_buttons: Array = depressed_activity_shell_buttons.values()
	depressed_activity_shell_buttons.clear()
	for raw_button in activity_buttons:
		if not is_instance_valid(raw_button): continue
		var button := raw_button as Button
		if button == null: continue
		if host._navigation_shell()._page_switch_button_shell_release_preserved(button):
			_hold_activity_button_shell_at_depth(button)
			continue
		host.button_press_runtime.force_button_unpressed(button)
		_animate_activity_button_shell_to(button, Vector2.ZERO, host.ACTION_CARD_3D_RELEASE_SECONDS, Tween.TRANS_BACK, Tween.EASE_OUT)


func _hold_activity_button_shell_at_depth(button: Button) -> void:
	if not is_instance_valid(button): return
	var button_id = button.get_instance_id()
	depressed_activity_shell_buttons[button_id] = button
	host.button_press_runtime.force_button_unpressed(button)
	var depth_offset: Vector2 = host._app_lifecycle_runtime().meta_vector2(button, "activity_button_depth_offset", host.ACTION_CARD_3D_DEPTH_OFFSET)
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	_kill_activity_button_shell_tween(button)
	if pop != null:
		_set_activity_button_pop_depth_offset_bound(depth_offset, pop.get_instance_id())


func _animate_activity_button_shell_to(button: Button, target_offset: Vector2, seconds: float, transition: Tween.TransitionType, ease_type: Tween.EaseType) -> void:
	if not is_instance_valid(button): return
	var pop = host._app_lifecycle_runtime().valid_control_ref(instance_from_id(int(button.get_meta("activity_button_pop_id", 0)))) as Control
	if pop == null: return
	_kill_activity_button_shell_tween(button)
	var pop_id = pop.get_instance_id()
	var current = _activity_button_pop_depth_offset(pop)
	var tween: Tween = host.create_tween()
	button.set_meta("activity_button_depth_tween", tween)
	var setter = Callable(self, "_set_activity_button_pop_depth_offset_bound").bind(pop_id)
	tween.tween_method(setter, current, target_offset, seconds).set_trans(transition).set_ease(ease_type)
	tween.finished.connect(Callable(self, "_finish_activity_button_shell_tween").bind(button.get_instance_id(), pop_id, target_offset))


func _finish_activity_button_shell_tween(button_id: int, pop_id: int, target_offset: Vector2) -> void:
	var button: Button = host._app_lifecycle_runtime().valid_button_ref(instance_from_id(button_id))
	if button != null and button.has_meta("activity_button_depth_tween"):
		button.remove_meta("activity_button_depth_tween")
	if target_offset == Vector2.ZERO:
		_set_activity_button_pop_depth_offset_bound(Vector2.ZERO, pop_id)


func _kill_activity_button_shell_tween(button: Button) -> void:
	host._app_lifecycle_runtime()._kill_meta_tween(button, "activity_button_depth_tween")
