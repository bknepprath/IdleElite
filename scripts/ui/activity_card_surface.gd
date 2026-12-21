extends RefCounted

const RecoveryModules = preload("res://scripts/gameplay/recovery_modules.gd")
const ActivityCardBorder = preload("res://scripts/ui/activity_card_border.gd")
const ActivityCardStyles = preload("res://scripts/ui/activity_card_styles.gd")
const ActivityProgressRail = preload("res://scripts/ui/activity_progress_rail.gd")
const AchievementState = preload("res://scripts/achievements/state.gd")
const ConvergenceRuntime = preload("res://scripts/gameplay/convergence_runtime.gd")
const ConvergenceMultiProgressBar = preload("res://scripts/ui/convergence_multi_progress_bar.gd")
const ModuleUiRuntime = preload("res://scripts/module_ui/runtime.gd")
const MasteryState = preload("res://scripts/progression/mastery_state.gd")
const ACTION_PROGRESS_TURNOVER_DRAIN_SECONDS := 0.20
const ACTION_PROGRESS_TURNOVER_EMPTY_SECONDS := 0.02
const ACTION_PROGRESS_TURNOVER_RECOVER_SECONDS := 0.18
const ACTION_PROGRESS_TURNOVER_SECONDS := ACTION_PROGRESS_TURNOVER_DRAIN_SECONDS + ACTION_PROGRESS_TURNOVER_EMPTY_SECONDS + ACTION_PROGRESS_TURNOVER_RECOVER_SECONDS

const DESKTOP_STATIC_CARD_BUDGET_USEC := 1800

var host
var action_art_last_running_key := ""
var pending_static_card_keys := {}

func _init(host_ref) -> void:
	host = host_ref


func _sync_action_art_animation_state(card: Dictionary, running: bool) -> void:
	var art: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("art"))
	if not is_instance_valid(art) or not art.has_method("set_playing"): return
	art.call("set_playing", running)


func _sync_action_art_animations_for_running_state(force := false) -> void:
	var running_key: String = host._action_key(host.running_skill_id, host.running_action_id) if not host.running_skill_id.is_empty() and not host.running_action_id.is_empty() else ""
	var temporary_events = host._temporary_event_runtime()
	var event_key: String = host._action_key(temporary_events.event_running_skill_id, temporary_events.event_running_action_id) if not temporary_events.event_running_skill_id.is_empty() and not temporary_events.event_running_action_id.is_empty() else ""
	var active_key: String = "%s|%s" % [running_key, event_key]
	if not force and active_key == action_art_last_running_key: return
	action_art_last_running_key = active_key
	for raw_key in host.action_card_keys:
		var key := str(raw_key)
		if not host.action_cards.has(key): continue
		var card := host.action_cards[key] as Dictionary
		if card.is_empty(): continue
		var skill_id := str(card.get("skill_id", ""))
		var action_id := str(card.get("action_id", ""))
		var running_here: bool = (
			(not running_key.is_empty() and skill_id == host.running_skill_id and action_id == host.running_action_id)
			or (not event_key.is_empty() and skill_id == temporary_events.event_running_skill_id and action_id == temporary_events.event_running_action_id)
		)
		_sync_action_art_animation_state(card, running_here)


func _update_action_card_run_feedback(card: Dictionary, skill_id: String, running: bool, delta: float, instant: bool, progress_override := -1.0) -> void:
	_sync_action_art_animation_state(card, running)
	var card_progress := clampf(progress_override if progress_override >= 0.0 else host.action_progress, 0.0, 1.0)
	var art: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("art"))
	if is_instance_valid(art) and art.has_method("set_action_progress"):
		art.call("set_action_progress", card_progress)
	if host._fishing_rework_active_for_skill(skill_id) and card.get("is_fishing_method"):
		return
	if host._fishing_rework_active_for_skill(skill_id):
		var fluid_strip := card.get("fluid_strip") as Control
		if fluid_strip != null:
			if fluid_strip.has_method("set_running"):
				fluid_strip.call("set_running", running)
			if running and fluid_strip.has_method("set_attempt_progress"):
				fluid_strip.call("set_attempt_progress", card_progress)
			if card.get("is_fishing_area"):
				var water_strip_host := card.get("water_strip_host") as Control
				if water_strip_host != null:
					var strip_visible := running
					if fluid_strip != null and fluid_strip.has_method("is_animating_visible"):
						strip_visible = strip_visible or bool(fluid_strip.call("is_animating_visible"))
					host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(water_strip_host, strip_visible)
					card["fluid_exiting"] = (not running) and strip_visible
					card["fluid_was_running"] = running
			return
	var action_id_for_card := str(card.get("action_id", ""))
	var action_for_card: Dictionary = host._action_data(skill_id, action_id_for_card)
	if host._convergence_runtime()._is_convergence_action(action_for_card):
		var convergence_progress := card.get("convergence_progress") as ConvergenceMultiProgressBar
		if convergence_progress != null:
			var values: Array = host._convergence_runtime()._convergence_segment_progress(action_for_card, card_progress if running else 0.0)
			var colors := []
			for raw_skill_id in host._convergence_runtime()._convergence_skill_order(action_for_card):
				colors.append(ThemeStyles.skill_theme_color(str(raw_skill_id), host.COLOR_BLUE))
			host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(convergence_progress, host._convergence_runtime()._convergence_is_built(action_id_for_card))
			convergence_progress.set_bar_pattern(host._convergence_runtime()._convergence_bar_pattern(action_for_card))
			convergence_progress.set_segments(values, colors)
		return
	var progress_rail := card.get("progress") as ActivityProgressRail
	if progress_rail != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(progress_rail, not card.has("production_stage") or bool(card.production_stage.regular_layout))
		ThemeStyles.sync_action_card_progress_rail_theme(card, progress_rail, skill_id, action_for_card, Callable(host._activity_unlock_runtime(), "_action_unlock_requirements"), host.COLOR_BLUE, host.COLOR_INK)
		var action_id := str(card.get("action_id", ""))
		var opportunity_windows: Array[Vector2] = []
		var opportunity_active := false
		var opportunity_visible := false
		if running and not action_id.is_empty():
			opportunity_windows = host._action_runtime()._action_opportunity_pattern_windows(skill_id, action_id)
			opportunity_active = host._action_runtime()._action_opportunity_active(skill_id, action_id)
			opportunity_visible = true
		progress_rail.set_opportunity_windows(opportunity_windows, opportunity_active, opportunity_visible, host._action_runtime().action_opportunity_missed)
		var canceled_progress: float = 0.0 if running else host._action_runtime()._canceled_action_progress(skill_id, action_id)
		var progress_target: float = (card_progress if running else canceled_progress) * 100.0
		var progress_instant := instant
		var previous_progress := float(card.get("last_running_progress", card_progress))
		var progress_speed := float(card.get("last_running_progress_speed", 0.0))
		# Resume, rerender and immediate stat refreshes supersede any old cycle's
		# drain. Otherwise it keeps pulling the newly restored live bar backwards.
		if instant:
			card.erase("progress_turnover_elapsed")
			card.erase("progress_turnover_start")
		if running and not instant and card_progress + 0.001 < previous_progress:
			card["progress_turnover_elapsed"] = 0.0
			card["progress_turnover_start"] = progress_rail.value
		if running:
			if delta > 0.0 and card_progress > previous_progress:
				progress_speed = (card_progress - previous_progress) * 100.0 / delta
				card["last_running_progress_speed"] = progress_speed
			card["last_running_progress"] = card_progress
		else:
			card.erase("last_running_progress")
			card.erase("last_running_progress_speed")
			card.erase("progress_turnover_elapsed")
			card.erase("progress_turnover_start")
		if not running and (canceled_progress > 0.0 or bool(card.get("progress_draining", false))):
			if not bool(card.get("progress_draining", false)):
				card["cancel_visual_scale"] = minf(1.0, progress_rail.value / maxf(progress_target, 0.001))
			progress_target *= float(card.get("cancel_visual_scale", 1.0))
			card["progress_draining"] = canceled_progress > 0.0
			progress_instant = true
		elif running:
			card.erase("progress_draining")
			card.erase("cancel_visual_scale")
		if action_id == "repair-waterwheel" and host._production_runtime().state.wheel_built:
			progress_rail.set_value(host._production_runtime().order_progress() * 100.0)
		elif card.get("tool_ready", false):
			progress_rail.set_value(100.0)
		elif card.has("progress_turnover_elapsed"):
			var turnover_elapsed := float(card["progress_turnover_elapsed"]) + maxf(0.0, delta)
			var step_delta := minf(maxf(0.0, delta), 0.1)
			var follower_weight := 1.0 - exp(-progress_rail.easing_speed * step_delta)
			var handoff_lag := progress_speed * step_delta / follower_weight if follower_weight > 0.0001 else 0.0
			card["progress_turnover_elapsed"] = turnover_elapsed
			progress_rail.set_value(_action_progress_turnover_value(turnover_elapsed, progress_target, float(card.get("progress_turnover_start", progress_rail.value)), progress_speed, handoff_lag))
			if turnover_elapsed >= ACTION_PROGRESS_TURNOVER_SECONDS:
				card.erase("progress_turnover_elapsed")
				card.erase("progress_turnover_start")
		else:
			ThemeStyles.set_progress_bar_value(progress_rail, progress_target, delta, progress_instant)
		host._material_collection_surface()._sync_mat_collection_card(card, running, instant)


func _action_progress_turnover_value(elapsed: float, live_target: float, start_value: float, live_speed: float, handoff_lag: float) -> float:
	var empty_start := ACTION_PROGRESS_TURNOVER_DRAIN_SECONDS
	var recover_start := empty_start + ACTION_PROGRESS_TURNOVER_EMPTY_SECONDS
	if elapsed < empty_start:
		var drain_progress := clampf(elapsed / ACTION_PROGRESS_TURNOVER_DRAIN_SECONDS, 0.0, 1.0)
		return lerpf(start_value, 0.0, smoothstep(0.0, 1.0, drain_progress))
	if elapsed < recover_start: return 0.0
	var recover_progress := clampf((elapsed - recover_start) / ACTION_PROGRESS_TURNOVER_RECOVER_SECONDS, 0.0, 1.0)
	var recover_progress_squared := recover_progress * recover_progress
	var recover_progress_cubed := recover_progress_squared * recover_progress
	var handoff_value := maxf(0.0, live_target - handoff_lag)
	var handoff_tangent := live_speed * ACTION_PROGRESS_TURNOVER_RECOVER_SECONDS
	return clampf((-2.0 * recover_progress_cubed + 3.0 * recover_progress_squared) * handoff_value + (recover_progress_cubed - recover_progress_squared) * handoff_tangent, 0.0, live_target)


func _refresh_visible_action_cards(delta: float, instant: bool, static_refresh: bool, skill_frame_refresh: bool, passive_card_progress_refresh: bool) -> bool:
	if host.current_screen != "skill" and host.current_screen != "pinned" and host.current_screen != "queue" and host.current_screen != "menu":
		return true
	if host._skill_detail_surface().detail_lazy_mounted_this_frame and not instant:
		return false
	if host._skill_swipe_activity_surface()._action_cards_hidden_by_transition_cover(): return false
	if skill_frame_refresh:
		host._activity_unlock_ceremony_surface().apply_pending_readiness()
	if static_refresh and host.current_screen == "skill" and not host.boot_detail_render_in_progress and host.selected_skill_id == "thieving":
		host._thieving_surface()._cleanup_stale_thieving_heist_cards()
	if not skill_frame_refresh and pending_static_card_keys.is_empty() and not host._fishing_ui_surface().rate_preview_needs_frame():
		return false
	var stagger_static: bool = host.desktop_layout.enabled() and not instant
	if static_refresh and stagger_static:
		for card_key in host.action_card_keys: pending_static_card_keys[str(card_key)] = true
	var static_budget_started := Time.get_ticks_usec()
	var temporary_events: Object = host._temporary_event_runtime()
	for raw_key in host.action_card_keys:
		var key := str(raw_key)
		if not host.action_cards.has(key):
			pending_static_card_keys.erase(key)
			continue
		var card: Dictionary = host.action_cards[key]
		var card_root: Control = host._app_lifecycle_runtime().valid_control_ref(card.get("root", null))
		if card_root == null:
			host._skill_detail_surface()._discard_action_card_key(key)
			continue
		if host.desktop_layout.enabled() and not card_root.is_visible_in_tree():
			pending_static_card_keys.erase(key)
			continue
		var card_static_refresh: bool = static_refresh
		if stagger_static:
			card_static_refresh = pending_static_card_keys.has(key) and Time.get_ticks_usec() - static_budget_started < DESKTOP_STATIC_CARD_BUDGET_USEC
		if card_static_refresh: pending_static_card_keys.erase(key)
		var skill_id := str(card.get("skill_id", ""))
		if host.current_screen == "skill" and not host._skill_swipe_activity_surface()._adjacent_pages().card_update_allowed(skill_id):
			continue
		var action_id := str(card.get("action_id", ""))
		if skill_id.is_empty() or action_id.is_empty():
			var separator := key.find(":")
			if separator > 0:
				if skill_id.is_empty():
					skill_id = key.substr(0, separator)
				if action_id.is_empty() and not key.begins_with("thieving_heist:"):
					action_id = key.substr(separator + 1)
		if card.get("heist_id") != null:
			if card_static_refresh:
				host._thieving_surface()._update_thieving_heist_card(card, delta, instant)
			continue
		if card.get("is_fishing_area"):
			var area_running: bool = (
				host.running_skill_id == skill_id
				and host._fishing_ui_surface()._fishing_area_card_owns_action(card, host.running_action_id)
			)
			if bool(card.get("fluid_was_running", false)) and not area_running:
				card["fluid_exiting"] = true
			var area_camera_returning: bool = host._fishing_ui_surface()._fishing_area_has_active_camera_return(card)
			if not card_static_refresh and not area_running and not bool(card.get("fluid_exiting", false)) and not area_camera_returning and not host._fishing_ui_surface().area_has_rate_preview(card):
				continue
			host._fishing_ui_surface()._update_fishing_area_module(card, skill_id, area_running, delta, instant, card_static_refresh)
			continue
		if card.get("is_fishing_method"):
			action_id = str(card.get("action_id", action_id))
			var method_running: bool = host.running_skill_id == skill_id and host.running_action_id == action_id
			if card.get("is_fishing_location"):
				method_running = (
					method_running
					and str(host.fishing_runtime.selected_locations.get(str(card.get("area_id", "")), "")) == str(card.get("location_id", ""))
				)
			if float(card.get("active_camera_zoom", 0.0)) > 1.0 and bool(card.get("active_camera_was_running", false)) and not method_running:
				card["active_camera_returning"] = true
			if not card_static_refresh and not method_running and not bool(card.get("active_camera_returning", false)):
				continue
			host._fishing_ui_surface()._update_fishing_method_slot(card, skill_id, action_id, {}, false, method_running, delta, instant)
			continue
		var event_running: bool = temporary_events.event_running_skill_id == skill_id and temporary_events.event_running_action_id == action_id
		var running: bool = (host.running_skill_id == skill_id and host.running_action_id == action_id) or event_running
		var running_progress: float = temporary_events.event_action_progress if event_running else host.action_progress
		if not running and not card_static_refresh and not instant and not bool(card.get("progress_draining", false)):
			if host.canceled_action_progress_by_key.is_empty() or host._action_runtime()._canceled_action_progress(skill_id, action_id) <= 0.0:
				continue
		if not running and not card_static_refresh and (host._skill_swipe_activity_surface().skill_swipe_tracking or host._skill_swipe_activity_surface().skill_swipe_animating):
			continue
		var action: Dictionary = host._action_data(skill_id, action_id)
		# The timed event leaves the catalog before its reward animation finishes.
		if action.is_empty() and card_root.has_node("TimedEventHeader"): continue
		host._fighting_runtime().sync_blue_guy_chicken_brawl_stage_active(card, skill_id, action_id, running)
		host._fighting_runtime().sync_rooster_punch_out_stage_active(card, skill_id, action_id, running)
		if bool(card.get("swipe_proxy", false)): continue
		var passive: bool = host._passive_modules_runtime().is_passive_action(action)
		var unlocked: bool = (card_static_refresh or passive) and host._activity_unlock_runtime()._is_action_unlocked(skill_id, action)
		if passive:
			if card_static_refresh:
				host._passive_firepit_surface()._update_passive_card_static_state(card, skill_id, action, unlocked)
			elif passive_card_progress_refresh:
				host._passive_firepit_surface()._update_passive_card_progress(card, action, unlocked, instant)
			continue
		if card_static_refresh:
			if not card.has("xp") or not card.has("stamina") or not card.has("time") or not card.has("success"):
				host._skill_detail_surface()._discard_action_card_key(key)
				continue
			_update_action_card_static_state(card, skill_id, action, unlocked)
			host._skill_detail_surface()._sync_activity_stat_popup(card, skill_id, action, unlocked, delta, instant)
			var status := card.get("status") as Label
			if status != null:
				host._app_lifecycle_runtime().set_label_text_if_changed(status, "")
			if MasteryState.action_has_mastery(host, action):
				var medal := card.get("medal") as TextureRect
				var mastery_level := MasteryState.level(host.mastery, host._action_key(skill_id, action_id))
				host.activity_card_feedback._set_action_card_medal(card, medal, mastery_level, instant)
				host.activity_card_feedback._update_action_card_mastery_bar(card, skill_id, action_id, delta, instant)
		elif running and MasteryState.action_has_mastery(host, action):
			host.activity_card_feedback._update_action_card_mastery_bar(card, skill_id, action_id, delta, instant)
		if skill_id == "thieving":
			host._thieving_surface()._sync_thieving_action_jail_overlay(card, action_id)
		_update_action_card_run_feedback(card, skill_id, running, delta, instant, running_progress)
	return true


func _action_card_static_refresh_key(skill_id: String, action: Dictionary, unlocked: bool, ceremony_active: bool) -> String:
	if host._convergence_runtime()._is_convergence_action(action): return ""
	return "%s|%s|%s|%s|%s|%s" % [
		host._action_runtime()._action_stat_value_cache_key("static", skill_id, action),
		unlocked,
		ceremony_active,
		hash(action.get("xp_rewards", {})),
		ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE).to_html(true),
		host._scene_runtime().growth(skill_id, str(action.get("id", "")))
	]


func _sync_xp_reward_chips(xp_box: Control, xp_label: Label) -> void:
	if not is_instance_valid(xp_box) or xp_label == null or not is_instance_valid(xp_label):
		return
	xp_label.visible = true
	if xp_box.has_meta("xp_reward_chip_grid"):
		var existing = xp_box.get_meta("xp_reward_chip_grid")
		if existing is GridContainer and is_instance_valid(existing):
			(existing as GridContainer).queue_free()
		xp_box.remove_meta("xp_reward_chip_grid")
	xp_box.set_meta("xp_reward_chip_key", "")


func _action_stat_chip_buffed(skill_id: String, action: Dictionary, stat_kind: String) -> bool:
	match stat_kind:
		"xp":
			var base_rewards: Dictionary = host._action_runtime()._base_xp_reward_map(action, skill_id)
			var effective_rewards: Dictionary = host._action_runtime()._effective_xp_reward_map(action, skill_id)
			for raw_skill_id in base_rewards.keys():
				var reward_skill_id := str(raw_skill_id)
				if int(effective_rewards.get(reward_skill_id, 0)) > int(base_rewards.get(raw_skill_id, 0)):
					return true
			return false
		"stamina":
			var base_stamina := float(maxi(1, int(action.get("stamina", 1))))
			return host._action_runtime()._effective_stamina(skill_id, action) + 0.0001 < base_stamina
		"time":
			return _action_stat_time_chip_buffed(skill_id, action)
		"success":
			return host._action_runtime()._success_chance(skill_id, action) > _base_success_chance_for_chip(skill_id, action) + 0.001
	return false


func _action_shows_stamina_stat(skill_id: String, action: Dictionary) -> bool:
	if bool(action.get("presentation", {}).get("building", false)): return false
	return not host._convergence_runtime()._is_convergence_action(action) and not host._action_runtime()._is_fishing_event_action(skill_id, action) and not (host._fishing_rework_active_for_skill(skill_id) and not host._is_event_action(action))


func _action_stamina_stat_text(skill_id: String, action: Dictionary) -> String:
	if not _action_shows_stamina_stat(skill_id, action): return ""
	if action.has("scene") and RecoveryModules.has_recovery(action):
		return "+%s" % GameFormatting.info_chip_number(float(host._scene_runtime().rest_action(skill_id, action).recovery.stamina))
	var stamina_value: float = host._action_runtime()._effective_stamina(skill_id, action)
	if stamina_value < -0.0001:
		return "+%s" % GameFormatting.info_chip_number(absf(stamina_value))
	return "%s" % GameFormatting.info_chip_number(stamina_value)


func _action_stat_time_chip_buffed(skill_id: String, action: Dictionary) -> bool:
	if host._fishing_rework_active_for_skill(skill_id) and not FishingState.is_xp_training(action):
		return AchievementState.activity_medal_time_reduction(host, skill_id, action) > 0.0 or AchievementState.activity_tier_time_reduction(host, skill_id, action) > 0.0 or host._hub_runtime().mission_bonus_applies(skill_id, action)
	return (
		AchievementState.global_reward_bonus(host, "speed_mult", skill_id) > 0.0
		or host._ad_bonus_runtime().speed_multiplier() > 0.0
		or AchievementState.activity_medal_time_reduction(host, skill_id, action) > 0.0
		or AchievementState.activity_tier_time_reduction(host, skill_id, action) > 0.0
		or host._hub_runtime().mission_bonus_applies(skill_id, action)
	)


func _base_success_chance_for_chip(skill_id: String, action: Dictionary) -> float:
	var nominal := clampf(float(action.get("success", 90.0)), 5.0, 100.0)
	if host._fishing_rework_active_for_skill(skill_id) and not FishingState.is_xp_training(action):
		nominal = clampf(host.fishing_runtime.attempt_success_chance(host, str(action.get("id", ""))), 5.0, 100.0)
	return nominal


func _action_card_for_input_source(skill_id: String, action_id: String, source: Control) -> Dictionary:
	if is_instance_valid(source):
		for raw_card in host.action_cards.values():
			var candidate := raw_card as Dictionary
			if candidate.is_empty(): continue
			if str(candidate.get("skill_id", "")) != skill_id or str(candidate.get("action_id", "")) != action_id:
				continue
			var candidate_button := candidate.get("button", null) as Control
			if candidate_button == source: return candidate
			var candidate_pop := candidate.get("pop", null) as Control
			if candidate_pop == source: return candidate
			if is_instance_valid(candidate_pop) and candidate_pop.is_ancestor_of(source):
				return candidate
	var key: String = host._action_key(skill_id, action_id)
	return host.action_cards.get(key, {}) as Dictionary


func _update_action_card_static_state(card: Dictionary, skill_id: String, action: Dictionary, unlocked: bool) -> void:
	if is_instance_valid(card.get("build_overlay")):
		host._skill_detail_surface().sync_build_price(card, action)
	host._skill_detail_surface()._sync_module_action_zones_for_card(card, ModuleUiRuntime.action_for_record(skill_id, action, host.FISHING_ACTION_ID_ALIASES))
	var xp_label = card.get("xp") as Label
	var stamina_label = card.get("stamina") as Label
	var time_value_label = card.get("time") as Label
	var success_label = card.get("success") as Label
	if (
		xp_label == null or not is_instance_valid(xp_label)
		or stamina_label == null or not is_instance_valid(stamina_label)
		or time_value_label == null or not is_instance_valid(time_value_label)
		or success_label == null or not is_instance_valid(success_label)
	):
		return
	var ceremony_active = bool(card.get("unlock_ceremony_pending", false)) or bool(card.get("unlock_ceremony_active", false)) or bool(card.get("wisdom_unlock_active", false))
	var action_id = str(action.get("id", card.get("action_id", "")))
	var lock_blocks_button = (not unlocked) or ceremony_active or bool(card.get("unlock_ready_pending", false)) or host._activity_unlock_runtime()._action_has_pending_unlock_readiness(action_id)
	var button = card.get("button") as Button
	if button != null:
		host._app_lifecycle_runtime().set_base_button_disabled_if_changed(button, lock_blocks_button)
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(button, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(button, Color(1, 1, 1, 0))
	var static_refresh_key = _action_card_static_refresh_key(skill_id, action, unlocked, ceremony_active)
	if not static_refresh_key.is_empty() and str(card.get("action_card_static_refresh_key", "")) == static_refresh_key:
		# The key includes stat invalidation, tools, mission and hub state. Reuse
		# the existing chip text until those inputs change.
		host._skill_detail_surface()._sync_activity_lock_overlay(card, action, unlocked)
		ActivityCardStyles.sync_activity_card_title_layer(card, unlocked, host.MODULE_TITLE_OVER_PIN_Z_INDEX)
		host._activity_unlock_ceremony_surface().sync_locked_preview_presence(card, skill_id, action)
		return
	var xp_reward_parts = host._action_runtime()._action_xp_reward_parts_for_display(skill_id, action)
	var xp_text = "+%s" % GameFormatting.info_chip_number(float(host._action_runtime()._action_xp_reward_total(xp_reward_parts)))
	var show_stamina_stat = _action_shows_stamina_stat(skill_id, action)
	var stamina_text = _action_stamina_stat_text(skill_id, action)
	var time_label = "TIME"
	var time_text = "%ss" % GameFormatting.info_chip_number(host._action_runtime()._action_cycle_seconds(skill_id, action))
	var success_text = "%s%%" % GameFormatting.info_chip_number(host._action_runtime()._success_chance(skill_id, action))
	if host._convergence_runtime()._is_convergence_action(action):
		var module_id = str(action.get("id", ConvergenceRuntime.CONVERGENCE_DEFAULT_MODULE_ID))
		xp_text = "+%s ALL" % GameFormatting.info_chip_number(float(host._convergence_runtime()._convergence_current_xp(module_id)))
		stamina_text = ""
		time_label = "CYCLE"
		time_text = "%ss" % GameFormatting.info_chip_number(host._convergence_runtime()._convergence_total_cycle_seconds(action))
		success_text = ""
	if not static_refresh_key.is_empty():
		card["action_card_static_refresh_key"] = static_refresh_key
	var previous_stat_texts := {
		"xp": str(card.get("last_xp_text", "")),
		"stamina": str(card.get("last_stamina_text", "")),
		"time": str(card.get("last_time_text", "")),
		"success": str(card.get("last_success_text", "")),
	}
	var had_previous_stat_text := card.has("last_xp_text")
	var stat_boxes = card.get("stat_boxes", {}) as Dictionary
	var previous_buff_states := {}
	for stat_kind in ["xp", "stamina", "time", "success"]:
		var previous_box := stat_boxes.get(stat_kind) as Control
		previous_buff_states[stat_kind] = previous_box != null and bool(previous_box.get_meta("stat_box_buffed", false))
	host._app_lifecycle_runtime().set_label_text_if_changed(xp_label, xp_text)
	card["last_xp_text"] = xp_text
	host._app_lifecycle_runtime().set_label_text_if_changed(stamina_label, stamina_text)
	card["last_stamina_text"] = stamina_text
	host._app_lifecycle_runtime().set_label_text_if_changed(time_value_label, time_text)
	card["last_time_text"] = time_text
	host._app_lifecycle_runtime().set_label_text_if_changed(success_label, success_text)
	card["last_success_text"] = success_text
	host._skill_detail_surface()._sync_action_stat_chip_title(xp_label, "XP")
	host._skill_detail_surface()._sync_action_stat_chip_title(stamina_label, "STAM" if show_stamina_stat else "")
	host._skill_detail_surface()._sync_action_stat_chip_title(time_value_label, time_label)
	host._skill_detail_surface()._sync_action_stat_chip_title(success_label, "" if host._convergence_runtime()._is_convergence_action(action) else "RATE")
	var stat_theme_color = ThemeStyles.skill_theme_color(skill_id, host.COLOR_BLUE)
	var current_buff_states := {
		"xp": _action_stat_chip_buffed(skill_id, action, "xp"),
		"stamina": _action_stat_chip_buffed(skill_id, action, "stamina"),
		"time": _action_stat_chip_buffed(skill_id, action, "time"),
		"success": _action_stat_chip_buffed(skill_id, action, "success"),
	}
	_sync_xp_reward_chips(stat_boxes.get("xp") as Control, xp_label)
	host._skill_detail_surface()._sync_normal_activity_stat_text(card, show_stamina_stat, time_label)
	host._skill_detail_surface()._sync_action_stat_chip_label_style(xp_label, bool(current_buff_states["xp"]), stat_theme_color, stat_boxes.get("xp") as Control)
	host._skill_detail_surface()._sync_action_stat_chip_label_style(stamina_label, bool(current_buff_states["stamina"]), stat_theme_color, stat_boxes.get("stamina") as Control)
	host._skill_detail_surface()._sync_action_stat_chip_label_style(time_value_label, bool(current_buff_states["time"]), stat_theme_color, stat_boxes.get("time") as Control)
	host._skill_detail_surface()._sync_action_stat_chip_label_style(success_label, bool(current_buff_states["success"]), stat_theme_color, stat_boxes.get("success") as Control)
	if had_previous_stat_text:
		var current_stat_texts := {"xp": xp_text, "stamina": stamina_text, "time": time_text, "success": success_text}
		for stat_kind in ["xp", "stamina", "time", "success"]:
			var was_buffed := bool(previous_buff_states[stat_kind])
			var is_buffed := bool(current_buff_states[stat_kind])
			if (was_buffed or is_buffed) and str(previous_stat_texts[stat_kind]) != str(current_stat_texts[stat_kind]):
				host._skill_detail_surface()._wiggle_normal_activity_stat_symbol(stat_boxes.get(stat_kind) as Control)
	var stamina_box = stat_boxes.get("stamina") as Control
	if host._convergence_runtime()._is_convergence_action(action) or bool(action.get("presentation", {}).get("building", false)):
		if stamina_box != null:
			stamina_box.visible = false
		var success_box = stat_boxes.get("success") as Control
		if success_box != null:
			success_box.visible = false
	elif host._action_runtime()._is_fishing_event_action(skill_id, action):
		if stamina_box != null:
			stamina_box.visible = false
	elif not show_stamina_stat:
		if stamina_box != null:
			stamina_box.visible = false
	elif stamina_box != null:
		stamina_box.visible = true
	host._hub_surface()._sync_hub_mission_badge(card, skill_id, action, unlocked)
	host._skill_detail_surface()._sync_activity_lock_overlay(card, action, unlocked)
	if host._convergence_runtime()._is_convergence_action(action):
		host._skill_detail_surface()._sync_convergence_card_static_state(card, action, unlocked)
	ActivityCardStyles.sync_activity_card_title_layer(card, unlocked, host.MODULE_TITLE_OVER_PIN_Z_INDEX)
	var shade = card.get("shade") as Panel
	if shade == null and ((not unlocked) or ceremony_active):
		shade = ActivityCardStyles.ensure_activity_card_shade(card, 0.20)
	if shade != null:
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(shade, (not unlocked) or ceremony_active)
		if not unlocked:
			host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(shade, Color.WHITE)
		elif not ceremony_active:
			host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(shade, Color(1, 1, 1, 0))
	if card.get("last_unlocked", null) == unlocked: return
	if button != null:
		host._app_lifecycle_runtime().set_base_button_disabled_if_changed(button, lock_blocks_button)
		host._app_lifecycle_runtime().set_canvas_item_visible_if_changed(button, true)
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(button, Color(1, 1, 1, 0))
	var bg = card.get("bg") as CanvasItem
	if bg != null:
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(bg, Color.WHITE)
	var art_panel = card.get("art_panel") as CanvasItem
	if art_panel != null:
		host._app_lifecycle_runtime().set_canvas_item_modulate_if_changed(art_panel, Color.WHITE)
	var border = card.get("border") as ActivityCardBorder
	if border != null:
		if str(card.get("passive_border_state", "")) != "default":
			card["passive_border_state"] = "default"
			border.border_color = host.COLOR_INK
			border.border_width = ActivityCardStyles.ACTION_CARD_STROKE_WIDTH
			border.queue_redraw()
	card["last_unlocked"] = unlocked
	if host._convergence_runtime()._is_convergence_action(action):
		host._skill_detail_surface()._sync_convergence_card_static_state(card, action, unlocked)
	host._activity_unlock_ceremony_surface().sync_locked_preview_presence(card, skill_id, action)
