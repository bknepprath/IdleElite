extends RefCounted

# One manually spent Polished Lens buys training time in one skill. Time
# belongs to that skill, so changing actions, saving or resting does not
# transfer it to another skill. Nothing here can place a factory order.
signal time_changed(skill_id: String, seconds: int)

var host
var rules := {}
var remaining := {}


func _init(owner) -> void:
	host = owner


func seconds_left(skill_id: String) -> int:
	return ceili(float(remaining.get(skill_id, 0.0)))


func multiplier(skill_id: String) -> float:
	return 1.0 + float(rules.medal_xp_bonus) if remaining.has(skill_id) else 1.0


func _can_train(skill_id: String, action: Dictionary) -> bool:
	if not MasteryState.action_has_mastery(host, action): return false
	var id := AchievementState._mastery_action_id_for_action(host, skill_id, action)
	return not id.is_empty() and not MasteryState.is_maxed(host.mastery, host._action_key(skill_id, id), host.MASTERY_MAX_LEVEL)


func has_medals_left(skill_id: String) -> bool:
	for action: Dictionary in host.actions_by_skill.get(skill_id, []):
		if _can_train(skill_id, action): return true
	return false


func use(skill_id: String) -> bool:
	if remaining.has(skill_id) or rules.is_empty() or not has_medals_left(skill_id): return false
	if not host.material_runtime.spend_amount("lens", 1): return false
	remaining[skill_id] = float(rules.training_seconds)
	host._mark_save_dirty("polished lens")
	time_changed.emit(skill_id, seconds_left(skill_id))
	return true


# Called on the actual activity clock, including partial offline cycles.
# The XP calculation is read-only so previews and rate checks cost no time.
func advance(skill_id: String, action: Dictionary, seconds: float) -> void:
	if not remaining.has(skill_id) or seconds <= 0.0 or not is_finite(seconds): return
	if not _can_train(skill_id, action): return
	var previous := seconds_left(skill_id)
	var left := float(remaining[skill_id]) - seconds
	if left <= 0.000001:
		remaining.erase(skill_id)
		host._mark_save_dirty("polished lens expired")
	else:
		remaining[skill_id] = left
	var now := seconds_left(skill_id)
	if previous != now: time_changed.emit(skill_id, now)


func restore(saved: Variant) -> void:
	var old := remaining
	remaining = {}
	if saved is Dictionary and not rules.is_empty():
		for skill in host.actions_by_skill:
			var value: Variant = saved.get(skill)
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): continue
			if value > 0.0 and value <= rules.training_seconds:
				remaining[skill] = float(value)
	for skill in old:
		if not remaining.has(skill): time_changed.emit(skill, 0)
	for skill in remaining:
		time_changed.emit(skill, seconds_left(skill))
