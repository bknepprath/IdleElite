extends RefCounted

signal changed(project_id: String)
signal barrier_opening(skill_id: String)
# Fixed units fit the existing monotonic project save guard. Old steps are
# read once for credit, never spent or rewritten to simulate an item drop.
const FULL := 1000000
const FINAL_HIT_HOLD := 0.24
const CREDIT := "barrier_progress"
var rules: Dictionary
# Stable across lazy card rebuilds, independent of gameplay reward rolls.
var worker_sides := {}
var side_rng := RandomNumberGenerator.new()

var active_id := ""
var phase := 0.0
var host
var definitions: Dictionary = {}
var target_multipliers: Dictionary = {}
var work: Dictionary = {}
var refresh_queued := false
var pending_barrier_refreshes := {}
var reveal_cache := {}
var reveal_cache_inputs := 0
var reveal_cache_completion_sig := 0
var reveal_cache_valid := false
var _reveal_sync_rebuilds := 0
# Project work exactly as the save file held it. See for_save().
var saved_work_floor: Dictionary = {}
# A tap on a requirement or a resource icon explains it. A second tap on the
# same one within this time goes where it leads. See second_tap().
const DOUBLE_TAP_MSEC := 500
const GO_THERE_HINT := "\nDouble tap to go there"
var last_tap_key := ""
var last_tap_msec := 0

func _init(host_ref) -> void:
	host = host_ref

func worker_on_right(id: String) -> bool:
	return worker_sides.get(id, false)

func configure() -> void:
	definitions.clear()
	target_multipliers.clear()
	reveal_cache_valid = false
	for skill_id in host.actions_by_skill:
		for action in host.actions_by_skill[skill_id]:
			var project: Dictionary = action.get("unlock_project", {})
			if project.is_empty(): continue
			var id := str(project.id)
			definitions[id] = {"skill": str(skill_id), "action": action, "project": project}
			for step in project.steps:
				var resource := str(step.get("resource", ""))
				if step.has("target_multiplier"): target_multipliers[resource] = float(step.target_multiplier)
	if not definitions.has(active_id): pause_barrier()

func invalidate_visibility_cache(skill_id := "") -> void:
	if skill_id.is_empty():
		reveal_cache.clear()
		reveal_cache_valid = false
	else:
		reveal_cache.erase(skill_id)

func clear() -> void:
	pending_barrier_refreshes.clear()
	worker_sides.clear()
	active_id = ""
	phase = 0.0
	work.clear()
	saved_work_floor.clear()
	reveal_cache.clear()
	reveal_cache_valid = false
	refresh_queued = false

func amount(id: String, step_id: String) -> int:
	for step in definitions.get(id, {}).get("project", {}).get("steps", []):
		if str(step.id) == step_id and step.has("production_counter"):
			return _bounded_number(host._production_runtime().state.get(str(step.production_counter), 0), int(step.target))
	return int((work.get(id, {}) as Dictionary).get(step_id, 0))

func complete(action: Dictionary) -> bool:
	var project: Dictionary = action.get("unlock_project", {})
	if project.is_empty(): return true
	if int(work.get(str(project.id), {}).get(CREDIT, 0)) >= FULL: return true
	for step in project.steps:
		if amount(str(project.id), str(step.id)) < int(step.target): return false
	return (project.get("cost", {}) as Dictionary).is_empty() or amount(str(project.id), "materials") == 1

func barrier_cleared(skill_id: String, action: Dictionary) -> bool:
	return complete(action) and preload("res://scripts/progression/wisdom_state.gd").requirement_met(host, skill_id, action)

func refresh_cleared_barrier(skill_id: String, action: Dictionary) -> void:
	if pending_barrier_refreshes.has(skill_id): return
	var hold: SceneTreeTimer = host.get_tree().create_timer(FINAL_HIT_HOLD)
	pending_barrier_refreshes[skill_id] = hold
	await hold.timeout
	# Restoring a different profile cancels the outgoing profile's handoff.
	if pending_barrier_refreshes.get(skill_id) != hold: return
	pending_barrier_refreshes.erase(skill_id)
	if not is_instance_valid(host) or not host.is_inside_tree(): return
	# Desktop starts the break when its column actually refreshes. On mobile,
	# release debris before a shared fishing card can retire its whole stack.
	if not host.desktop_layout.enabled(): barrier_opening.emit(skill_id)
	# The shatter is the unlock animation for an eligible activity. Leaving
	# the lock pending here would put a second padlock over the falling pieces.
	var unlocks = host._activity_unlock_runtime()
	if host.auto_unlock_lockpads_enabled and unlocks._can_unlock_action(skill_id, action) and not unlocks._is_action_unlocked(skill_id, action):
		var action_id := str(action.id)
		if unlocks._finalize_manual_activity_unlock(skill_id, action_id, unlocks._auto_unlock_lockpad_save_reason(skill_id)):
			unlocks.clear_pending_readiness_action(skill_id, action_id)
	await _refresh_project_list(skill_id)
	_queue_refresh()

func _refresh_project_list(skill_id: String) -> void:
	var detail = host._skill_detail_surface()
	if not host.desktop_layout.enabled() and host.current_screen == "skill" and host.selected_skill_id == skill_id:
		if detail._try_refresh_detail_module_order_in_place(): return
	await detail._refresh_visible_skill_detail_action_list(-1, skill_id)

func fraction(action: Dictionary) -> float:
	var project: Dictionary = action.get("unlock_project", {})
	if project.is_empty(): return 1.0
	var credit := amount(str(project.id), CREDIT)
	if credit > 0: return float(credit) / FULL
	var total := 0.0
	var count: int = project.steps.size()
	for step in project.steps:
		total += clampf(float(amount(str(project.id), str(step.id))) / maxf(1.0, float(step.target)), 0.0, 1.0)
	if not (project.get("cost", {}) as Dictionary).is_empty():
		count += 1
		total += amount(str(project.id), "materials")
	return total / maxf(1.0, count)

func pause_barrier() -> void:
	if active_id.is_empty(): return
	var previous := active_id
	active_id = ""
	phase = 0.0
	changed.emit(previous)

func toggle_barrier(id: String) -> void:
	if active_id == id:
		pause_barrier()
		return
	if not definitions.has(id) or complete(definitions[id].action): return
	pause_barrier()
	host._activity_queue_runtime()._stop_activity_queue_runtime()
	if not host.running_action_id.is_empty():
		host._action_runtime()._stop_running_action(host.running_skill_id, host.running_action_id)
	# Choose once for this attempt. Layout, swipes and remounts just read it.
	worker_sides[id] = side_rng.randi_range(0, 1) == 1
	active_id = id
	host._audio_director()._play_activity_tap_sfx()
	changed.emit(id)

func hit_seconds(level: int) -> float:
	return float(rules.base_seconds) / (1.0 + float(rules.speed_per_level) * (level - 1))

func hit_units(action: Dictionary, level: int) -> int:
	var tier := int(action.unlock)
	var hits := float(rules.base_hits) + tier * float(rules.hits_per_tier_level)
	return clampi(roundi(FULL * pow(float(rules.strength_per_level), level - tier) / hits), 1, FULL)

func seconds_left(action: Dictionary, level: int) -> int:
	var hits := ceilf((FULL - roundi(fraction(action) * FULL)) / float(hit_units(action, level)))
	if active_id == str(action.unlock_project.id): hits -= phase
	return maxi(0, ceili(hits * hit_seconds(level)))

# Owned by the game, so scrolling, lazy remounting and extra desktop columns
# can neither pause work nor multiply the number of hits.
func advance_barrier(delta: float) -> void:
	if active_id.is_empty(): return
	if not host.running_action_id.is_empty() or not definitions.has(active_id):
		pause_barrier()
		return
	var id := active_id
	var entry: Dictionary = definitions[id]
	var level := SkillState.host_skill_level(host, str(entry.skill))
	phase += delta / hit_seconds(level)
	if phase < 1.0: return
	var hits := floori(phase)
	phase -= hits
	var credit := mini(FULL, roundi(fraction(entry.action) * FULL) + hits * hit_units(entry.action, level))
	if not work.has(id): work[id] = {}
	work[id][CREDIT] = credit
	if credit == FULL:
		active_id = ""
		phase = 0.0
		_record_clearance(entry.project)
		invalidate_visibility_cache(str(entry.skill))
	host._save_runtime()._mark_save_dirty("barrier")
	changed.emit(id)
	if credit == FULL:
		refresh_cleared_barrier(str(entry.skill), entry.action)

# A finished barrier and the waterwheel recipe share one permanent clearance.
func _record_clearance(project: Dictionary) -> void:
	for step in project.steps:
		if step.has("production_counter"):
			host._production_runtime().state[str(step.production_counter)] = int(step.target)

func second_tap(key: String) -> bool:
	var now := Time.get_ticks_msec()
	var second := key == last_tap_key and now - last_tap_msec <= DOUBLE_TAP_MSEC
	last_tap_key = "" if second else key
	last_tap_msec = now
	return second

func revealed_projects() -> Dictionary:
	# Progression visibility, independent of mounted cards, scrolling or selected skill.
	_sync_reveal_cache()
	var revealed := {}
	for owner in host.actions_by_skill:
		revealed.merge(_cached_revealed_projects_for_skill(str(owner)))
	return revealed

func _revealed_projects_for_skill(owner: String) -> Dictionary:
	var revealed := {}
	for action in host._activity_unlock_runtime()._visible_actions_for_skill(owner):
		var project: Dictionary = action.get("unlock_project", {})
		if not project.is_empty(): revealed[str(project.id)] = true
	return revealed

func _completed_projects_signature() -> int:
	# Only project completion (not intermediate step progress) can change which
	# barriers are revealed. Avoid deep-hashing the full work dictionary per drop.
	var sig := 17
	var bit := 1
	for id in definitions:
		if complete(definitions[id].action):
			sig = sig * 31 + bit
		bit += 1
	return sig

# Working out which projects a skill reveals walks every activity of that skill.
# Keep the answer per skill and invalidate only when visibility inputs or
# completed-project state actually changes.
func _sync_reveal_cache() -> void:
	var inputs := _reveal_inputs_stamp()
	var completion_sig := _completed_projects_signature()
	if reveal_cache_valid and inputs == reveal_cache_inputs and completion_sig == reveal_cache_completion_sig:
		return
	reveal_cache.clear()
	reveal_cache_inputs = inputs
	reveal_cache_completion_sig = completion_sig
	reveal_cache_valid = true
	_reveal_sync_rebuilds += 1

func _cached_revealed_projects_for_skill(owner: String) -> Dictionary:
	if not reveal_cache.has(owner): reveal_cache[owner] = _revealed_projects_for_skill(owner)
	return reveal_cache[owner]

# Everything except project completion that decides whether an activity is visible.
# Uses allocation-free scalar mixing instead of deep-hashing full dictionaries.
func _reveal_inputs_stamp() -> int:
	var stamp := 17
	for skill_id in host.skills:
		stamp = stamp * 31 + SkillState.host_skill_level(host, str(skill_id))
	var unlocks = host._activity_unlock_runtime()
	var manual_unlocks: Dictionary = unlocks.manual_activity_unlocks
	var manual_true := 0
	for raw_key in manual_unlocks:
		if bool(manual_unlocks[raw_key]):
			manual_true += 1
	stamp = stamp * 31 + int(unlocks.manual_unlock_revision)
	stamp = stamp * 31 + manual_unlocks.size()
	stamp = stamp * 31 + manual_true
	# Asking settles the cached verdict, as the first unlock check would.
	stamp = stamp * 31 + (1 if unlocks._manual_activity_unlocks_are_trusted() else 0)
	var wisdom: Dictionary = host.material_runtime.wisdom_by_skill
	for skill_id in host.skills:
		stamp = stamp * 31 + int(wisdom.get(skill_id, 0))
	var bosses: Dictionary = host._fighting_runtime().completed_bosses
	var boss_true := 0
	for boss_id in bosses:
		if bool(bosses[boss_id]):
			boss_true += 1
	stamp = stamp * 31 + bosses.size()
	stamp = stamp * 31 + boss_true
	stamp = stamp * 31 + int(host._production_runtime().state.get("wheel_clearance", 0))
	var active_events: Dictionary = host._temporary_event_runtime().temporary_event_active
	stamp = stamp * 31 + active_events.size()
	for event_key in active_events:
		stamp = stamp * 31 + str(event_key).hash()
	var onboarding = host._onboarding_runtime()
	stamp = stamp * 31 + (1 if onboarding.tutorial_active else 0)
	stamp = stamp * 31 + (1 if onboarding.tutorial_gate_latch_only_until_swipe else 0)
	return stamp

func _queue_refresh() -> void:
	if refresh_queued: return
	refresh_queued = true
	call_deferred("_refresh_ready_projects")

func _refresh_ready_projects() -> void:
	refresh_queued = false
	if not is_instance_valid(host) or not host.is_inside_tree(): return
	var ready := {}
	for entry in definitions.values():
		var skill := str(entry.skill)
		var action: Dictionary = entry.action
		if complete(action) and not host._activity_unlock_runtime()._is_action_unlocked(skill, action) and host._activity_unlock_runtime()._can_unlock_action(skill, action):
			if not ready.has(skill): ready[skill] = []
			ready[skill].append(str(action.id))
	if not ready.is_empty(): host._activity_unlock_runtime()._queue_activity_unlock_readiness("", 0, 0, ready)
	host._update_ui(0.0, true)

func for_save() -> Dictionary:
	# restore() drops steps that no longer exist and caps the rest at today's
	# targets. Writing that back after a content edit (a lowered target, a renamed
	# step) would read as lost progress, and the save guard would then refuse every
	# later save. So never write less than the file already held.
	var saved := work.duplicate(true)
	for id in saved_work_floor:
		if not saved.has(id) or not saved[id] is Dictionary: saved[id] = {}
		for step in saved_work_floor[id]:
			saved[id][step] = maxi(_bounded_number(saved[id].get(step, 0), 1000000), int(saved_work_floor[id][step]))
	return {"version": 3, "work": saved, "target_multipliers": target_multipliers.duplicate()}

# Shows a skill page for a jump to one place on it. The page is opened without
# its usual landing on the latest activity: that landing arrives a frame after
# the page and, when it wins, takes the card the jump wanted off the list.
func _open_page_for_jump(skill_id: String) -> bool:
	var navigation = host._navigation_shell()
	# The message that offered the jump would stay up over the place it lands on.
	navigation._clear_nav_locked_message()
	if host.current_screen != "skill" or host.selected_skill_id != skill_id:
		navigation._select_skill_with_initial_scroll(skill_id, false, -1)
		for frame in range(300):
			await host.get_tree().process_frame
			if not navigation.screen_render_in_progress: break
		# Desktop settles all column contexts on the following deferred frame.
		await host.get_tree().process_frame
	return host.current_screen == "skill" and host.selected_skill_id == skill_id

func open_project(owner: String, id: String) -> void:
	if await _open_page_for_jump(owner):
		host._skill_detail_surface()._scroll_to_project_panel(id)

func restore(data: Dictionary) -> void:
	pending_barrier_refreshes.clear()
	active_id = ""
	phase = 0.0
	work.clear()
	reveal_cache_valid = false
	var raw: Variant = data.get("activity_projects", {})
	var source: Dictionary = raw.get("work", {}) if raw is Dictionary and raw.get("work", {}) is Dictionary else {}
	var saved_multipliers: Dictionary = raw.get("target_multipliers", {}) if raw is Dictionary and raw.get("target_multipliers", {}) is Dictionary else {}
	saved_work_floor = {}
	for loaded_id in source:
		if not source[loaded_id] is Dictionary: continue
		var floor_row := {}
		for loaded_step in source[loaded_id]: floor_row[str(loaded_step)] = _bounded_number(source[loaded_id][loaded_step], 1000000)
		saved_work_floor[str(loaded_id)] = floor_row
	# Preserve event construction credit after content is switched off.
	for old_id in source:
		if str(old_id).begins_with("halloween-") and source[old_id] is Dictionary:
			work[old_id] = {}
			for step in source[old_id]: work[old_id][step] = _bounded_number(source[old_id][step], 1000000)
	for id in definitions:
		var project: Dictionary = definitions[id].project
		var row: Variant = source.get(id, {})
		if not row is Dictionary: continue
		var normalized := {}
		if row.has(CREDIT): normalized[CREDIT] = _bounded_number(row[CREDIT], FULL)
		for step in project.steps:
			normalized[str(step.id)] = _bounded_number(_amount_at_todays_target(row.get(str(step.id), 0), step, saved_multipliers), int(step.target))
		# Retain old paid-material credit for monotonic cloud comparisons. New
		# blockers never consume inventory and no longer require this flag.
		if row.has("materials"): normalized["materials"] = _bounded_number(row.get("materials", 0), 1)
		work[id] = normalized
	# A trusted unlock can survive a missing project row. Restore it before
	# pins, queued work and the current action are checked for access.
	var pre_projects := not data.has("activity_projects")
	var unlocks = host._activity_unlock_runtime()
	for id in definitions:
		var entry: Dictionary = definitions[id]
		var action: Dictionary = entry.action
		if complete(action):
			_record_clearance(entry.project)
			continue
		if str(id).begins_with("halloween-"): continue
		var skill := str(entry.skill)
		var key: String = host._action_key(skill, str(action.id))
		var trusted: bool = unlocks._manual_activity_unlock_flag_is_trusted(skill, str(action.id))
		var built := bool(host.built_modules.get(key, false))
		var mastered := float(host.mastery.get(key, {}).get("xp", 0.0)) > 0.0
		if pre_projects:
			# Only saves predating project work get the old one-level grace.
			var established := int(host.skills.get(skill, {}).get("xp", 0)) > 0
			var near_unlock := established and int(host.skills[skill].get("level", 1)) >= int(action.unlock) - 1
			if not (trusted or built or mastered or near_unlock): continue
			# Preserve legacy counters for older clients.
			if not work.has(id): work[id] = {}
			for step in entry.project.steps: work[id][str(step.id)] = int(step.target)
			if entry.project.has("cost"): work[id]["materials"] = 1
		else:
			var had_access: bool = trusted and data.has("manual_activity_unlocks") and unlocks._action_requirements_met(skill, action)
			if not (had_access or (built and data.has("built_modules")) or (mastered and data.has("mastery"))): continue
			if not work.has(id): work[id] = {}
			work[id][CREDIT] = FULL
		_record_clearance(entry.project)

static func _bounded_number(value: Variant, maximum: int) -> int:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): return 0
	return int(clampf(float(value), 0.0, maximum))

# A requirement for a resource that any activity of a skill gives asks for
# target_multiplier times its listed amount (the catalog keeps both on the step).
# A save written when that number was lower, or before there was one, counted
# against the lower target. Its amount is brought up to today's: what was
# finished stays finished, and what was part done keeps its share. Without this
# a raised multiplier would lock activities the player had already unlocked.
static func _amount_at_todays_target(value: Variant, step: Dictionary, saved_multipliers: Dictionary) -> Variant:
	var multiplier := float(step.get("target_multiplier", 1.0))
	var saved: Variant = saved_multipliers.get(str(step.get("resource", "")), 1.0)
	var saved_multiplier := maxf(1.0, float(saved)) if typeof(saved) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(saved)) else 1.0
	if multiplier <= saved_multiplier or typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
		return value
	var saved_target := maxi(1, roundi(float(step.get("listed_target", step.target)) * saved_multiplier))
	if float(value) >= saved_target:
		return int(step.target)
	return roundi(maxf(0.0, float(value)) * float(step.target) / saved_target)

static func regresses(before: Variant, after: Variant) -> bool:
	if not before is Dictionary: return false
	var prior: Variant = before.get("work", {})
	var next: Variant = after.get("work", {}) if after is Dictionary else {}
	if not prior is Dictionary: return false
	if not next is Dictionary: next = {}
	for id in prior:
		if not prior[id] is Dictionary: continue
		var row: Variant = next.get(id, {})
		if not row is Dictionary: row = {}
		for step in prior[id]:
			if _bounded_number(prior[id][step], 1000000) > _bounded_number(row.get(step, 0), 1000000): return true
	return false

# Select by progression order, never by pin, priority or reversed display order.
func first_barrier(skill_id: String, actions: Array) -> Dictionary:
	var gate := {}
	for action in actions:
		if not action.has("unlock_project") or barrier_cleared(skill_id, action): continue
		if gate.is_empty() or host.activity_data_catalog.activity_action_display_sort_less(action, gate):
			gate = action
	return gate

func before_barrier(skill_id: String, action: Dictionary, gate: Dictionary) -> bool:
	# Never take away an activity a returning player can already use.
	return gate.is_empty() or host.activity_data_catalog.activity_action_display_sort_less(action, gate) or host._activity_unlock_runtime()._is_action_unlocked(skill_id, action)

func decorate_plan(plan: Array, skill_id: String, separation: float) -> Array:
	var candidates := []
	for row in plan:
		var action: Dictionary = row.get("entry", {}).get("action", {})
		if not action.is_empty(): candidates.append(action)
		for id in row.get("method_ids", []):
			candidates.append(host._action_data(skill_id, str(id)))
	var gate := first_barrier(skill_id, candidates)
	if gate.is_empty(): return plan
	var result := []
	var y := 0.0
	for row in plan:
		var action: Dictionary = row.get("entry", {}).get("action", {})
		if not action.is_empty() and not before_barrier(skill_id, action, gate): continue
		match str(row.kind):
			"beta_notice": continue
			"fishing_area":
				if not _keep_visible_methods(row, skill_id, gate): continue
			"fishing_offer":
				var level: int = host._fishing_ui_surface()._fishing_offer_unlock_level(str(row.offer_id))
				if level > host.activity_data_catalog.activity_action_display_sort_level(gate): continue
		row.y = y
		result.append(row)
		y += float(row.height) + separation
	result.append({
		"kind": "project", "entry": {"action": gate, "next_unlock": true},
		"track_id": "project:" + str(gate.unlock_project.id), "y": y,
		"height": preload("res://scripts/ui/project_panel.gd").height_for(gate),
		"mounted": false, "stack_host": null, "placeholder": null, "direct_stack_child": false
	})
	return result

func _keep_visible_methods(row: Dictionary, skill_id: String, gate: Dictionary) -> bool:
	# A single fishing card can straddle a barrier. Keep the earlier tiles and
	# filter the render snapshot without changing the shared area definition.
	var ids: Array = row.method_ids
	var visible := []
	var tiles := []
	var area: Dictionary = row.area_def
	for i in range(ids.size()):
		var action: Dictionary = host._action_data(skill_id, str(ids[i]))
		if action.is_empty() or not before_barrier(skill_id, action, gate): continue
		visible.append(ids[i])
		if area.has("locations"): tiles.append(area.locations[i])
	if visible.is_empty(): return false
	if visible.size() != ids.size():
		row.method_ids = visible
		row.area_def = area.duplicate()
		if area.has("locations"): row.area_def.locations = tiles
		else: row.area_def.methods = visible
	return true
